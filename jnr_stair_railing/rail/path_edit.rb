module JNRRailing
  # Changing where a railing goes, the way SketchUp users expect. Double-click it: the railing makes
  # room for its line. Draw, move and erase lines with SketchUp's own tools, and click outside:
  # the railing is built along what is there now. On a stair or ramp the line lies flat, at the height
  # of the upper floor, over a dashed drawing of the stair, as in Revit. Only its place in plan counts:
  # the heights always come from the steps, landings and floors under it. What was not moved keeps its place
  # on the stair exactly. Where a path passes over itself in plan, as on a stair that turns back over its own
  # start, the part above lies a little higher, joined by a short upright line.
  module PathEdit
    KEY = 'editing'.freeze
    FLAT = 'flat'.freeze # beside KEY: the height of a flat line
    LIFT = 500.0 # how much higher a part lies that passes over an earlier part, mm

    module_function

    def by_hand(group)
      @hand = group.persistent_id
      open(group)
    end

    def open(group)
      model = group.model
      model.select_tool(nil)
      model.active_path = (model.active_path || []) + [group]
    end

    def editing?(g) !g.get_attribute(DICT, KEY).nil? end
    def by_hand?(g) g.persistent_id == @hand end

    # Runs shortly after every change. True while a railing is open, so that nothing else starts.
    def watch(model)
      path = model.active_path || []
      now = path.last
      @hand = nil if @hand && !(now && now.persistent_id == @hand)
      Store.railings(model).each { |g| finish(model, g) if editing?(g) && !path.include?(g) }
      return false unless path.any? { |e| Store.railing?(e) || Store.stair?(e) }
      enter(model, now) if Store.railing?(now) && !editing?(now) && @hand.nil?
      true
    end

    # ---------- the line of a railing ----------

    # => [[point, point, ...], ...] in the railing's own axes, one list for every unbroken part.
    def lines(model, g, spec)
      src = spec['source']
      skip = spec['skip'] || []
      if src['kind'] == 'path'
        pts = src['pts'].map { |p| p.map(&:to_f) }
        pts += [pts[0]] if src['closed']
        off = lambda { |i| skip.include?(i) }
      else
        host = host_of(model, g, spec)
        path = marks(host, src, skip, TopEnd.more(host, spec, Store.type_of(model, g, spec)))
        pts = path.map { |a| p, pos = Trace.place(host, a); p + [height(host, p, pos)] }
        off = lambda { |i| path[i]['x'] }
      end
      out = [[pts[0]]]
      pts.each_cons(2).each_with_index do |(_, b), i|
        off.call(i) ? out << [b] : out[-1] << b
      end
      out.map { |l| l.each_with_object([]) { |p, k| k << p if k.empty? || Kernel.len(Kernel.sub(p, k[-1])) > 0.5 } }.select { |l| l.length > 1 }
    end

    def host_of(model, g, spec)
      stair = Store.host(model, g, spec)
      stair ? JSON.parse(stair.get_attribute(STAIR, 'host')) : spec['source']['copy']
    end

    # The same line as it is drawn to be changed, and the height it lies at, or nil when it is not flat.
    def sketch(model, g, spec)
      return [lines(model, g, spec), nil] if spec['source']['kind'] == 'path'
      host = host_of(model, g, spec)
      z = level(host)
      path = marks(host, spec['source'], spec['skip'] || [], TopEnd.more(host, spec, Store.type_of(model, g, spec)))
      pts = path.map { |a| Trace.place(host, a)[0] }
      gone = path.map { |a| a['x'] ? true : false }
      zs = heights(pts, gone, z)
      out = [[]]
      zs.each_with_index do |h, i|
        next (out << [] unless out[-1].empty?) if gone[i]
        out[-1] << pts[i] + [h] << pts[i + 1] + [h]
      end
      [out.map { |l| l.each_with_object([]) { |p, k| k << p if k.empty? || Kernel.len(Kernel.sub(p, k[-1])) > 0.5 } }.select { |l| l.length > 1 }, z]
    end

    # The height each part of a flat line lies at. All the same, until a part would touch or cross an earlier one:
    # from there on it lies higher.
    def heights(pts, gone, z)
      now = []
      up = 0
      pts.each_cons(2).each_with_index.map do |(a, b), i|
        unless gone[i] || Kernel.len(Kernel.sub(b, a)) < 1
          hit = now.any? do |c, d, k|
            next Kernel.dot(Kernel.unit(Kernel.sub(b, a)), Kernel.unit(Kernel.sub(d, c))) < -0.9999 if k == now[-1][2] && !gone[k...i].any?
            near?(a, b, c, d)
          end
          if hit
            up += 1
            now = []
          end
          now << [a, b, i]
        end
        z + up * LIFT
      end
    end

    # The height of the upper floor, over the whole stair.
    def level(host) Trace.parts(host).flat_map { |q| [q['z']].concat(q['step'] ? q['step']['z'] : []).concat(q['k'] && q['u'] ? [q['z'] + q['k'] * q['u'][1]] : []) }.compact.map(&:to_f).max.round(3) end

    def near?(a, b, c, d)
      return true if [[a, c, d], [b, c, d], [c, a, b], [d, a, b]].any? { |p, *e| Trace.beside(p, e) < 1 }
      side = lambda { |p, q, x| Kernel.cross2(Kernel.sub(q, p), Kernel.sub(x, p)) }
      side[a, b, c] * side[a, b, d] < 0 && side[c, d, a] * side[c, d, b] < 0
    end

    # The stair seen from above, as pairs of points: the front of every step and the edges. Each part of the
    # stair lies as high as the line that goes over it.
    def outline(host, z, over = {})
      Trace.parts(host).reject { |q| q['u'] && q['u'].any? { |v| v.abs > 1e5 } }.flat_map do |q|
        h = over[over.keys.min_by { |k| (k - q['pos']).abs }] || z
        list = if q['poly'] then q['poly'].each_with_index.map { |b, i| [q['poly'][i - 1], b] }
        else
          a, b = q['u']
          w = q['w']
          at = lambda { |u, v| Trace.spot(q['o'], q['d'], u, v) }
          n = q['kind'] == 'run' ? (0..((b - a) / q['g'] + 0.01).floor).map { |i| a + i * q['g'] } : []
          [w, -w].map { |v| [at[a, v], at[b, v]] } + (n + [a, b]).uniq { |u| u.round }.map { |u| [at[u, w], at[u, -w]] }
        end
        list.map { |a, b| [a[0, 2] + [h], b[0, 2] + [h]] }
      end.uniq
    end

    # How high the line lies over each part of the stair: { place of the part in walking order => height }
    def above(model, g, spec, host, z)
      path = marks(host, spec['source'], spec['skip'] || [], TopEnd.more(host, spec, Store.type_of(model, g, spec))).map { |a| Trace.place(host, a) + [a['x'] ? true : false] }
      zs = heights(path.map(&:first), path.map(&:last), z)
      out = {}
      zs.each_with_index { |h, i| (path[i][1]..path[i + 1][1]).each { |k| out[k] ||= h } }
      out
    end

    def marks(host, src, skip, more = 0.0)
      on = lambda { |list| list.select { |a| Trace.place(host, a) } }
      path = src['path'] ? on[src['path']] : []
      # When the runs it stood on are gone, or only a gap is left, the whole side of the stair is there to start from.
      some = path.each_cons(2).any? { |a, b| !a['x'] && Kernel.len(Kernel.sub(Trace.place(host, a)[0], Trace.place(host, b)[0])) > 1 }
      some ? path : on[Trace.nodes(host, src['side'], src['path'] ? [] : skip, more)]
    end

    def height(host, p, pos)
      q = Trace.parts(host).select { |x| x['pos'] == pos }.min_by { |x| Trace.away(x, p[0, 2]) }
      q ? Trace.height(q, p[0, 2]) : 0.0
    end

    # The stair part a point belongs to: under it, and nearest in height where parts are above
    # each other.
    def where(host, p)
      flat = p[0, 2]
      Trace.parts(host).min_by { |q| [Trace.away(q, flat).round(1), (Trace.height(q, flat) - p[2]).abs] }['pos']
    end

    # ---------- open and close ----------

    def enter(model, g)
      if g.definition.instances.length > 1
        model.close_active
        Builder.operation(model, 'Make unique') { g.make_unique; true }
        model.active_path = (model.active_path || []) + [g]
      end
      spec = Store.spec(g)
      list, z = sketch(model, g, spec)
      t = model.edit_transform # inside an open group everything is in the axes of the model
      done = Builder.operation(model, 'Edit railing path', true) do
        g.entities.to_a.each { |e| e.hidden = true }
        list.each { |l| g.entities.add_edges(l.map { |p| Builder.pt(p).transform(t) }) }
        g.set_attribute(DICT, KEY, JSON.generate(sorted(list)))
        z ? g.set_attribute(DICT, FLAT, z) : g.delete_attribute(DICT, FLAT)
        guide(g, host = host_of(model, g, spec), z, t, above(model, g, spec, host, z)) if z
        true
      end
      return @hand = g.persistent_id unless done # never tried again and again
      flat = z ? ' It lies flat, over a dashed drawing of the stair. Heights come from the stair by themselves.' : ''
      flat += ' Where it passes over itself, the upper part lies higher, joined by a short upright line. Leave that one as it is.' if z && list.flatten(1).map { |p| p[2].round }.uniq.length > 1
      Native.teach(z ? 'path_flat' : 'path', "This is the line of #{g.name}.#{flat} Change it with Line, Move and Eraser: erase a part to leave a gap. Click outside when you are done, and the railing is built along it.")
      Panel.refresh # it was drawn when the group opened, before the line was there
    end

    # Whether the open line lies at more than one height.
    def over?(g) !g.get_attribute(DICT, FLAT).nil? && JSON.parse(g.get_attribute(DICT, KEY)).flatten(1).map { |p| p[2].round }.uniq.length > 1 end

    # Dashed guides to snap to, right beside the line. They never count as part of it, and moving or erasing
    # them does no harm.
    def guide(g, host, z, t, over = {})
      outline(host, z, over).each do |a, b|
        next if Kernel.len(Kernel.sub(b, a)) < 1
        c = g.entities.add_cline(*[a, b].map { |p| Builder.pt(p).transform(t) })
        c.stipple = '-' if c.respond_to?(:stipple=)
      end
    end

    def sorted(list) list.flat_map { |l| l.each_cons(2).map { |a, b| [a, b].map { |p| p.map { |v| v.to_f.round(1) } }.sort } }.sort end

    def restore(g)
      loose = [Sketchup::Face, Sketchup::Edge, Sketchup::ConstructionLine].flat_map { |c| g.entities.grep(c) }
      g.entities.erase_entities(loose) unless loose.empty?
      g.entities.to_a.each { |e| e.hidden = false if e.hidden? }
      g.delete_attribute(DICT, KEY)
      g.delete_attribute(DICT, FLAT)
    end

    def finish(model, g)
      JNRStairRailing::Focus.done(model)
      spec = Store.spec(g)
      z = g.get_attribute(DICT, FLAT)
      edges = g.entities.grep(Sketchup::Edge)
      found = nil
      why = begin
        found = LineLink.lines(edges)
        edges.any? { |e| [e.start, e.end].any? { |v| v.edges.length > 2 } } ? 'lines cross or branch somewhere, and a railing follows one line.' : nil
      end
      list = found.map { |l| p = l[:pts].map { |q| LineLink.mm(q) }; { pts: p, closed: l[:closed] } }
      was = JSON.parse(g.get_attribute(DICT, KEY))
      like = lambda do |l9|
        now = sorted(l9.map { |l| l[:closed] ? l[:pts] + [l[:pts][0]] : l[:pts] })
        was.length == now.length && was.zip(now).all? { |a, b| a.flatten.zip(b.flatten).all? { |x, y| (x - y).abs < 0.3 } }
      end
      same = like[list]
      if z && !same
        list = flatten(list, z, was.flatten(1).map { |p| p[2] }.uniq)
        same = like[list]
      end
      Builder.operation(model, 'Edit railing path', true) do
        restore(g)
        begin
          unless same
            raise 'no line was left. To remove the railing, select it and press Delete.' if list.empty?
            raise why if why
            type = Store.type_of(model, g, spec)
            new, moved = loosen(spec, renew(model, g, spec, list, z), model, g)
            before = Builder.lay(model, g, spec, type)[0]['list'].map { |c| c[:seg] }.compact.max
            after = Builder.lay(model, g, new, type)[0]['list'].map { |c| c[:seg] }.compact.max # raises before anything is touched
            lost = before != after && ((spec['cuts'] || []) + (spec['joins'] || [])).any?
            new = new.merge('cuts' => [], 'joins' => []) if lost
            free = spec['source']['line']
            Builder.build(g, new, type)
            past = new['source']['path'] && Trace.past(host_of(model, g, new), new['source']['path'])
            said = [free && 'It is no longer tied to the drawn line it was made from.', lost && 'Its split and joined rails were put back.', moved && 'The end you moved is no longer trimmed.', past].select { |x| x }
            Panel.say(["#{g.name} follows its new line.", *said].join(' ')) if said.any?
          end
        rescue RuntimeError => e
          Panel.say("#{g.name} stays as it was: #{e.message.sub(/\A./, &:downcase)} Press Ctrl+Z to go back to your line.")
        end
        true
      end
      model.selection.clear
      model.selection.add(g) if g.valid?
      Panel.refresh
    end

    # ---------- from drawn lines to settings ----------

    # list: [{ pts:, closed: }, ...] in the railing's own axes. Several lines leave gaps between them.
    # Drawn pieces in plan. Pieces that meet in plan are one line, whatever height they were drawn at. Each point
    # goes to the nearest of the heights the line lay at, which tells what it is over where the line crosses itself.
    def flatten(list, z, at = [z])
      far = lambda { |a, b| Kernel.len(Kernel.sub(a[0, 2], b[0, 2])) }
      list = list.map do |l|
        p = l[:pts].map { |q| q[0, 2] + [at.min_by { |h| (h - q[2]).abs }] }.each_with_object([]) { |q, o| o << q if o.empty? || far[q, o[-1]] > 0.5 }
        p.pop if l[:closed] && p.length > 1 && far[p[0], p[-1]] <= 0.5
        { pts: p, closed: l[:closed] && p.length > 2 }
      end.select { |l| l[:pts].length > 1 }
      loop do
        pair = list.permutation(2).find { |a, b| !a[:closed] && !b[:closed] && far[a[:pts][-1], b[:pts][0]] < 1 } ||
               list.combination(2).find { |a, b| !a[:closed] && !b[:closed] && [0, -1].any? { |k| far[a[:pts][k], b[:pts][k]] < 1 } }
        break unless pair
        a, b = pair
        p = far[a[:pts][-1], b[:pts][0]] < 1 ? a[:pts] + b[:pts].drop(1) : far[a[:pts][-1], b[:pts][-1]] < 1 ? a[:pts] + b[:pts].reverse.drop(1) : a[:pts].reverse + b[:pts].drop(1)
        list = list.reject { |l| l.equal?(a) || l.equal?(b) } << { pts: p, closed: false }
      end
      list
    end

    # The stair part a new point of a flat line belongs to. Of the parts under it, the one that comes next to its
    # neighbours along the old line. Past an end of the stair it stays on the floor there.
    # legs: how high each part of that line lies.
    def under(host, q, line, old, legs)
      parts = Trace.parts(host)
      flat = q[0, 2]
      first, last = parts.map { |x| x['pos'] }.minmax
      own = lambda { |k| Trace.place(host, old[k])[1] }
      pos = old.each_index.map(&own)
      # Where the line crosses itself, only the part that lies as high as the point counts.
      high = legs.min_by { |h| (h - q[2]).abs }
      i = (0...line.length - 1).select { |k| legs[k] == high }.min_by { |k| Trace.beside(flat, [line[k][0, 2], line[k + 1][0, 2]]).round(1) }
      span = [pos[i], pos[i + 1]].minmax
      tip = [[0, 1, first, first + 1], [-1, -2, last, last - 1]].find do |k, n, _, near|
        a, b = line[k][0, 2], line[n][0, 2]
        (pos[k] - near).abs <= 1 && Kernel.dot(Kernel.sub(flat, a), Kernel.sub(a, b)) > 0 && (legs.uniq.length > 1 || (Trace.beside(flat, line.map { |p| p[0, 2] }) - Kernel.len(Kernel.sub(flat, a))).abs < 1) && high == legs[k] && parts.select { |x| !(x['u'] && x['u'].any? { |v| v.abs > 1e5 }) && (x['pos'] - pos[k]).abs <= 1 }.all? { |x| Trace.away(x, flat) > 1 }
      end
      return tip[2] if tip
      parts.min_by { |x| [Trace.away(x, flat).round(0), x['pos'] < span[0] ? span[0] - x['pos'] : x['pos'] > span[1] ? x['pos'] - span[1] : 0, x['k'] ? 0 : 1] }['pos']
    end

    # The stair part of every new point of one line, and nil for those that were there before. What is drawn on from
    # the top stays on the upper floor, also when it comes back beside or over the stair. The same at the bottom.
    def parts_of(host, p, line, old, first, last, legs)
      known = p.map { |q| same_point(line, q, legs) }
      out = p.each_with_index.map { |q, i| known[i] ? nil : under(host, q, line, old, legs) }
      low, top = Trace.parts(host).map { |x| x['pos'] }.minmax
      at = lambda { |k| Trace.place(host, old[k])[1] }
      n = p.length
      # From the old end on. Where that was moved, from the first point that is past the stair.
      if last && at[-1] >= top - 1
        up = known.rindex(line.length - 1) || ((known.rindex { |x| x } || -1) + 1...n).find { |i| out[i] == top }
      end
      if first && at[0] <= low + 1
        down = known.index(0) || (0...(known.index { |x| x } || n)).to_a.reverse.find { |i| out[i] == low }
      end
      out.each_with_index.map { |x, i| x && up && i > up ? top : x && down && i < down ? low : x }
    end

    # Which point of the old line this is, or nil. legs: how high its parts lie, for a flat line.
    def same_point(line, q, legs = nil)
      return line.index { |o| 3.times.all? { |c| (o[c] - q[c]).abs < 0.6 } } unless legs
      list = line.each_index.select { |i| 2.times.all? { |c| (line[i][c] - q[c]).abs < 0.6 } }
      list.min_by { |i| [i > 0 ? legs[i - 1] : nil, legs[i]].compact.map { |h| (h - q[2]).abs }.min }
    end

    def renew(model, g, spec, list, z = nil)
      src = spec['source'].reject { |k, _| k == 'line' }
      host = src['kind'] == 'path' ? nil : host_of(model, g, spec)
      old = host ? marks(host, src, spec['skip'] || [], TopEnd.more(host, spec, Store.type_of(model, g, spec))) : nil
      line = host ? old.map { |a| p, pos = Trace.place(host, a); p + [z || height(host, p, pos)] } : src['pts'].map { |p| p.map(&:to_f) }
      legs = z && heights(line.map { |p| p[0, 2] }, old.map { |a| a['x'] ? true : false }, z)
      # The same with the short upright lines, to see how far along it something is.
      way = legs ? legs.each_with_index.flat_map { |h, i| [line[i][0, 2] + [h], line[i + 1][0, 2] + [h]] } : line
      if list.length == 1 && list[0][:closed]
        raise 'a railing on a stair can not go round in a closed line.' if host
        pts = list[0][:pts]
        pts = pts.reverse if src['closed'] && Kernel.area(pts.map { |p| p[0, 2] }) * Kernel.area(line.map { |p| p[0, 2] }) < 0
        return spec.merge('skip' => [], 'source' => src.merge('pts' => pts, 'closed' => true))
      end
      list = list.map { |l| l[:closed] ? l[:pts] + [l[:pts][0]] : l[:pts] }
      # Each part runs the way the railing did, and they come in the same order.
      list = list.map { |p| along(way, p[0]) > along(way, p[-1]) ? p.reverse : p }.sort_by { |p| along(way, p[0]) }
      return spec.merge('skip' => gaps(list), 'source' => src.merge('pts' => list.flatten(1), 'closed' => false)) unless host
      path = list.each_with_index.flat_map do |p, k|
        p = straight(p, line, legs)
        on = z && parts_of(host, p, line, old, k.zero?, k == list.length - 1, legs)
        p.each_with_index.map do |q, i|
          n = same_point(line, q, legs)
          pos = n ? nil : z ? on[i] : where(host, q)
          a = n ? old[n].reject { |c, _| c == 'x' } : Trace.anchor(host, q[0, 2], pos, pos)
          i == p.length - 1 && k < list.length - 1 ? a.merge('x' => true) : a
        end
      end
      # Opened and closed again, or put back on the edge: it is an ordinary railing on that side.
      bare = spec.merge('source' => src.reject { |k, _| k == 'path' })
      return bare.merge('skip' => []) if host['steps'] && src['path'] && TopEnd.more(host, bare, Store.type_of(model, g, spec)).zero? && Carry.edge?(host, src['side'], path)
      # The path has its own end now.
      spec.reject { |k, _| k == 'onto' }.merge('skip' => [], 'source' => src.merge('path' => path))
    end

    # An end that was trimmed to a place would stay there, whatever happens to the line. Who moves that end of
    # the line means the new place, so the trim of that end is let go. => [record, whether one was let go]
    def loosen(spec, new, model, g)
      return [new, false] if spec['ends'].nil? || new['source']['closed']
      tips = [spec, new].map { |s| l = lines(model, g, s); [l[0][0], l[-1][-1]] }
      gone = %w[a b].each_with_index.select { |q, i| (spec['ends'][q] || {})['plane'] && Kernel.len(Kernel.sub(tips[0][i], tips[1][i])) > 1 }.map(&:first)
      gone.empty? ? [new, false] : [new.merge('ends' => new['ends'].reject { |q, _| gone.include?(q) }), true]
    end

    # The parts to leave out, between one line and the next.
    def gaps(list)
      n = 0
      list[0...-1].map { |p| (n += p.length) - 1 }
    end

    # Without points in the middle of a straight part, unless they were there before.
    def straight(p, line, legs = nil)
      out = p.dup
      flat = lambda { |l| legs ? l.map { |q| q[0, 2] + [0.0] } : l }
      i = 1
      while i < out.length - 1
        a, b, c = flat[out[i - 1, 3]]
        u, v = Kernel.unit(Kernel.sub(b, a)), Kernel.unit(Kernel.sub(c, b))
        Kernel.dot(u, v) > 0.999999 && flat[line].none? { |o| Kernel.len(Kernel.sub(o, b)) < 0.6 } ? out.delete_at(i) : i += 1
      end
      out
    end

    # How far along the old line a point is.
    def along(line, p)
      sum = 0.0
      best = nil
      line.each_cons(2) do |a, b|
        v = Kernel.sub(b, a)
        l = Kernel.len(v)
        next if l < 1e-6
        t = Kernel.dot(Kernel.sub(p, a), v) / (l * l)
        # Before the start and after the end count too.
        lo = a.equal?(line[0]) ? t : [t, 0.0].max
        hi = b.equal?(line[-1]) ? lo : [lo, 1.0].min
        d = Kernel.len(Kernel.sub(p, Kernel.add(a, v, hi)))
        best = [d, sum + hi * l] if best.nil? || d < best[0] - 1e-6
        sum += l
      end
      best ? best[1] : 0.0
    end

    # ---------- Scale and Flip on a railing ----------

    def scaled(model)
      list = Store.railings(model).select { |g| odd?(g.transformation) }
      return if list.empty?
      Builder.operation(model, 'Scale railing', true) do
        list.each do |g|
          spec = Store.spec(g)
          t = g.transformation
          if spec['source']['kind'] == 'path'
            s = [t.xscale, t.yscale, t.zscale].map(&:abs)
            back = ((t.xaxis * t.yaxis) % t.zaxis) < 0 && t.zaxis.z > 0
            s[1] = -s[1] if back
            src = spec['source'].reject { |k, _| k == 'line' }
            spec = spec.merge('source' => src.merge('pts' => src['pts'].map { |p| p.zip(s).map { |a, b| a * b } }, 'flip' => back ? !src['flip'] : src['flip']))
          end
          begin
            Builder.build(g, spec, Store.type_of(model, g, spec))
          rescue RuntimeError => e
            Builder.build(g, Store.spec(g), Store.type_of(model, g, Store.spec(g)))
            Panel.say("#{g.name} keeps its size: #{e.message}")
          end
        end
        true
      end
      Panel.refresh
    end

    def odd?(t) [t.xscale, t.yscale, t.zscale].any? { |s| (s.abs - 1).abs > 0.001 } || ((t.xaxis * t.yaxis) % t.zaxis) < 0 end

    # ---------- a stair that is deleted ----------

    # Asks once whether its railings should go too. Only for a stair that was here a moment ago.
    def orphans(model)
      @alive ||= {}
      # With one part of each, to tell a stair that was exploded from one that was deleted.
      homes = Store.groups(model).select { |g| Store.stair?(g) }.map { |g| [g.persistent_id.to_s, (x = g.entities.grep(Sketchup::Group).first) && x.persistent_id] }.to_h
      gone = (@alive[model.object_id] || {}).select { |id, part| !homes.key?(id) && !(part && model.find_entity_by_persistent_id(part)) }.keys
      @alive[model.object_id] = homes
      return if gone.empty?
      list = Store.railings(model).select { |g| s = Store.spec(g); s['source']['kind'] == 'stair' && gone.include?(s['source']['stair'].to_s) && g.get_attribute(DICT, 'left').nil? && Store.host(model, g, s).nil? }
      return if list.empty? || @asking
      @asking = true
      yes = UI.messagebox("The stair is gone. Delete #{list.length > 1 ? "its #{list.length} railings" : 'its railing'} too?", MB_YESNO) == IDYES
      if yes
        Builder.operation(model, 'Delete railings', true) do
          list.select(&:valid?).each { |g| g.locked = false if g.locked?; g.erase! }
          true
        end
      end
      Panel.refresh
    ensure
      @asking = false
    end
  end
end
