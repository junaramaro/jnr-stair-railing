module JNRRailing
  # Changing where a railing goes, the way SketchUp users expect. Double-click it: the railing makes
  # room for its line. Draw, move and erase lines with SketchUp's own tools, and click outside:
  # the railing is built along what is there now. On a stair the line is read in plan and laid
  # over the steps again, so it needs no care for heights.
  module PathEdit
    KEY = 'editing'.freeze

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
        path = marks(host, src, skip)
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

    def marks(host, src, skip)
      on = lambda { |list| list.select { |a| Trace.place(host, a) } }
      path = src['path'] ? on[src['path']] : []
      # When the runs it stood on are gone, the whole side of the stair is there to start from.
      path.length > 1 ? path : on[Trace.nodes(host, src['side'], src['path'] ? [] : skip)]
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
      list = lines(model, g, spec)
      t = model.edit_transform # inside an open group everything is in the axes of the model
      done = Builder.operation(model, 'Edit railing path', true) do
        g.entities.to_a.each { |e| e.hidden = true }
        list.each { |l| g.entities.add_edges(l.map { |p| Builder.pt(p).transform(t) }) }
        g.set_attribute(DICT, KEY, JSON.generate(sorted(list)))
        true
      end
      return @hand = g.persistent_id unless done # never tried again and again
      Native.teach('path', "This is the line of #{g.name}. Change it with Line, Move and Eraser: erase a part to leave a gap. Click outside when you are done, and the railing is built along it.")
    end

    def sorted(list) list.flat_map { |l| l.each_cons(2).map { |a, b| [a, b].map { |p| p.map { |v| v.to_f.round(1) } }.sort } }.sort end

    def restore(g)
      loose = g.entities.grep(Sketchup::Face) + g.entities.grep(Sketchup::Edge)
      g.entities.erase_entities(loose) unless loose.empty?
      g.entities.to_a.each { |e| e.hidden = false if e.hidden? }
      g.delete_attribute(DICT, KEY)
    end

    def finish(model, g)
      spec = Store.spec(g)
      edges = g.entities.grep(Sketchup::Edge)
      found = nil
      why = begin
        found = LineLink.lines(edges)
        edges.any? { |e| [e.start, e.end].any? { |v| v.edges.length > 2 } } ? 'lines cross or branch somewhere, and a railing follows one line.' : nil
      end
      list = found.map { |l| p = l[:pts].map { |q| LineLink.mm(q) }; { pts: p, closed: l[:closed] } }
      was = JSON.parse(g.get_attribute(DICT, KEY))
      now = sorted(list.map { |l| l[:closed] ? l[:pts] + [l[:pts][0]] : l[:pts] })
      same = was.length == now.length && was.zip(now).all? { |a, b| a.flatten.zip(b.flatten).all? { |x, y| (x - y).abs < 0.3 } }
      Builder.operation(model, 'Edit railing path', true) do
        restore(g)
        begin
          unless same
            raise 'no line was left. To remove the railing, select it and press Delete.' if list.empty?
            raise why if why
            type = Store.type_of(model, g, spec)
            new, moved = loosen(spec, renew(model, g, spec, list), model, g)
            before = Builder.lay(model, g, spec, type)[0]['list'].map { |c| c[:seg] }.max
            after = Builder.lay(model, g, new, type)[0]['list'].map { |c| c[:seg] }.max # raises before anything is touched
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
    def renew(model, g, spec, list)
      src = spec['source'].reject { |k, _| k == 'line' }
      host = src['kind'] == 'path' ? nil : host_of(model, g, spec)
      old = host ? marks(host, src, spec['skip'] || []) : nil
      line = host ? old.map { |a| p, pos = Trace.place(host, a); p + [height(host, p, pos)] } : src['pts'].map { |p| p.map(&:to_f) }
      if list.length == 1 && list[0][:closed]
        raise 'a railing on a stair can not go round in a closed line.' if host
        pts = list[0][:pts]
        pts = pts.reverse if src['closed'] && Kernel.area(pts.map { |p| p[0, 2] }) * Kernel.area(line.map { |p| p[0, 2] }) < 0
        return spec.merge('skip' => [], 'source' => src.merge('pts' => pts, 'closed' => true))
      end
      list = list.map { |l| l[:closed] ? l[:pts] + [l[:pts][0]] : l[:pts] }
      # Each part runs the way the railing did, and they come in the same order.
      list = list.map { |p| along(line, p[0]) > along(line, p[-1]) ? p.reverse : p }.sort_by { |p| along(line, p[0]) }
      return spec.merge('skip' => gaps(list), 'source' => src.merge('pts' => list.flatten(1), 'closed' => false)) unless host
      path = list.each_with_index.flat_map do |p, k|
        p = straight(p, line)
        p.each_with_index.map do |q, i|
          n = line.index { |o| 3.times.all? { |c| (o[c] - q[c]).abs < 0.6 } }
          pos = n ? nil : where(host, q)
          a = n ? old[n].reject { |c, _| c == 'x' } : Trace.anchor(host, q[0, 2], pos, pos)
          i == p.length - 1 && k < list.length - 1 ? a.merge('x' => true) : a
        end
      end
      spec.merge('skip' => [], 'source' => src.merge('path' => path))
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
    def straight(p, line)
      out = p.dup
      i = 1
      while i < out.length - 1
        a, b, c = out[i - 1, 3]
        u, v = Kernel.unit(Kernel.sub(b, a)), Kernel.unit(Kernel.sub(c, b))
        Kernel.dot(u, v) > 0.999999 && line.none? { |o| Kernel.len(Kernel.sub(o, b)) < 0.6 } ? out.delete_at(i) : i += 1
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
