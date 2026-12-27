module JNRStair
  # Slab edges in the model. Each one is a group that remembers which edges were picked,
  # so it can be changed later and follows them when they move.
  # Its record: Slab::DEFAULTS plus 'self' and 'picks', a list of
  #   'a', 'b'  the two ends in the group's own axes, mm
  #   's'       the open side there; 'o' the ways an upright edge faces, instead
  #   'seen'    where the picked edge was when last looked up
  #   'es'      the open side in the picked edge's own group
  #   'host', 'name'  an edge of a stair, by name             'path', 'edge'  any other edge, by id
  #   'part'    [from, to] when it is only part of the edge, after a split
  #   'ends'    { 'a' => end, 'b' => end }: 'cut', 'join', 'by' (mm), or 'plane' [point, way it faces],
  #             with 'face' and 'fpath' to find that face again and 'fseen' where it was
  #   'own'     { 'profile', 'mat' } of this piece alone, and 'free' => true once it is released
  # 'seen' and 'path' are counted from the group that holds the slab edge, or from the model.
  # While being worked on a pick also has 'w', where its ends should go.
  module SlabBuild
    KEY = 'edge'.freeze unless const_defined?(:KEY, false)
    TAG = 'JNR-Slab edges'.freeze unless const_defined?(:TAG, false)

    module_function

    def edge?(e)
      e.is_a?(Sketchup::Group) && e.valid? && !e.get_attribute(DICT, KEY).nil?
    end

    def spec(g) JSON.parse(g.get_attribute(DICT, KEY)) end

    def all(model)
      model.definitions.flat_map { |d| d.group? ? d.instances.to_a : [] }.select { |g| edge?(g) }
    end

    def selected(model)
      list = model.selection.to_a
      list.length == 1 && edge?(list.first) ? list.first : nil
    end

    # Settings for the next slab edge, the same as the last one made.
    def draft(model)
      @drafts ||= {}
      @drafts[model.object_id] ||= Slab.clean('corners' => 'mitre')
    end

    def profile(model, s, group = nil)
      Store.profiles(model)[s['profile']] || (group && (raw = group.get_attribute(DICT, 'edge_copy')) && Profile.clean(JSON.parse(raw)))
    rescue StandardError
      nil
    end

    def mm(p) p.to_a.first(3).map { |v| v.to_f / MM } end

    # A picked edge: its ends, which side is open, and how to find it again.
    # path: the groups around it, outermost first. where: its transformation.
    def pick(model, edge, where, path)
      a, b = [edge.start, edge.end].map { |v| v.position.transform(where) }
      w = [mm(a), mm(b)]
      open = model.active_path || []
      back = open.empty? ? nil : model.edit_transform.inverse
      h = { 'w' => w, 'seen' => back ? [a, b].map { |p| mm(p.transform(back)) } : w, 's' => open_side(edge, where, a, b) }
      h['o'] = outs(edge, where) if Slab.upright?(*w)
      path = path.reject { |g| open.include?(g) }
      host = path.first
      if host && Store.stair?(host)
        inv = host.transformation.inverse
        found = Slab.name_of(lines(model, host), *[a, b].map { |p| mm(p.transform(inv)) })
        return h.merge('host' => host.persistent_id, 'name' => found, 'es' => h['s'] * mirror(host.transformation)) if found
      end
      h.merge('edge' => edge.persistent_id, 'path' => path.map(&:persistent_id), 'es' => h['s'] * mirror(where))
    end

    def mirror(t) (t.xaxis * t.yaxis) % t.zaxis < 0 ? -1 : 1 end

    # The ways the upright faces beside an upright edge look, in plan.
    def outs(edge, where)
      edge.faces.map { |f| normal(f, where) }.select { |n| n.z.abs < 0.3 }.first(2).map do |n|
        v = Geom::Vector3d.new(n.x, n.y, 0).normalize
        [v.x, v.y]
      end
    end

    # 1 when the open side, away from the slab, is on the right from a to b.
    def open_side(edge, where, a, b)
      return 1 if Slab.upright?(mm(a), mm(b))
      right = Geom::Vector3d.new(b.y - a.y, a.x - b.x, 0).normalize
      flat = edge.faces.map { |f| [f, normal(f, where)] }.sort_by { |_, n| -n.z.abs }
      face, n = flat.first
      return 1 unless face
      # Against an upright face alone, the open side is the side it faces.
      return (n % right) < 0 ? -1 : 1 if n.z.abs < 0.1
      mid = Geom::Point3d.new((a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2)
      down = -(n.x * right.x + n.y * right.y) / n.z
      out = Geom::Vector3d.new(right.x, right.y, down).normalize
      spot = lambda { |k| face.classify_point(mid.offset(out, k).transform(where.inverse)) }
      in_right = spot.call(0.02) == Sketchup::Face::PointInside
      in_left = spot.call(-0.02) == Sketchup::Face::PointInside
      in_right && !in_left ? -1 : 1
    end

    # Right even in a stretched group.
    def normal(face, where)
      u, v = face.normal.axes
      (u.transform(where) * v.transform(where)).normalize
    end

    def lines(model, stair)
      s = Store.spec(stair)
      t = Store.type_of(model, stair, s)
      Slab.lines(Kernel.whole(Kernel.layout(Kernel.rebalance(s, t), t)), t)
    end

    # Where a picked edge is now, as { 'w', 's', 'o' }, or nil when it is gone.
    # home: the model, or the group that holds the slab edge.
    def find(model, home, k, cache = {})
      side = k['es'] || k['s'] * (k['m'] || 1) # before 0.7 the two were kept apart
      if k['name']
        g = model.find_entity_by_persistent_id(k['host'])
        return nil unless Store.stair?(g) && g.parent == home
        name, t0, t1 = k['name']
        l = (cache[g] ||= lines(model, g)).assoc(name)
        return nil unless l
        t = g.transformation
        out = { 'w' => [t0, t1].map { |x| mm(Builder.pt(*Slab.on(l[1], l[2], x)).transform(t)) }, 's' => side * mirror(t) }
        out['o'] = l[3].map { |x, y| v = Geom::Vector3d.new(x, y, 0).transform(t); [v.x, v.y] } if l[3]
        out
      elsif k['edge']
        e = model.find_entity_by_persistent_id(k['edge'])
        return nil unless e.is_a?(Sketchup::Edge) && e.valid?
        hosts = k['path'].map { |id| model.find_entity_by_persistent_id(id) }
        return nil unless hosts.all? { |g| g && g.valid? && g.respond_to?(:transformation) }
        # Still the same nesting, from the outside down to the edge.
        inside = [home] + hosts.map(&:definition)
        return nil unless (hosts + [e]).each_with_index.all? { |x, i| x.parent == inside[i] }
        t = hosts.inject(Geom::Transformation.new) { |a, g| a * g.transformation }
        ends = [e.start, e.end].map { |v| mm(v.position.transform(t)) }
        ends = k['part'].map { |x| Slab.on(*ends, x) } if k['part']
        out = { 'w' => ends, 's' => side * mirror(t) }
        out['o'] = outs(e, t) if k['o']
        out
      end
    end

    # The picks as they stand now, in the space the group stands in.
    def world(group)
      t = group.transformation
      m = mirror(t)
      spec(group)['picks'].map do |k|
        k = k.merge('w' => %w[a b].map { |q| mm(Builder.pt(*k[q]).transform(t)) }, 's' => k['s'] * m)
        k['o'] = k['o'].map { |x, y| v = Geom::Vector3d.new(x, y, 0).transform(t); [v.x, v.y] } if k['o']
        planes(k) { |p, n| [mm(Builder.pt(*p).transform(t)), Geom::Vector3d.new(*n).transform(t).normalize.to_a.map(&:to_f)] }
      end
    end

    # A pick with the planes at its ends changed by the block.
    def planes(k)
      return k unless k['ends']
      k.merge('ends' => k['ends'].map { |q, e| [q, e['plane'] ? e.merge('plane' => yield(*e['plane'])) : e] }.to_h)
    end

    # A face to trim or extend to: [point, way it faces], and how to find it again.
    def face_plane(model, face, where, path)
      p = face.outer_loop.edges[0].start.position.transform(where)
      n = normal(face, where)
      e = { 'plane' => [mm(p), n.to_a.map(&:to_f)] }
      return e if model.active_path
      e.merge('face' => face.persistent_id, 'fpath' => path.map(&:persistent_id), 'fseen' => e['plane'])
    end

    # Where that face is now, or nil.
    def find_face(model, home, e)
      return nil unless e['face']
      f = model.find_entity_by_persistent_id(e['face'])
      return nil unless f.is_a?(Sketchup::Face) && f.valid?
      hosts = e['fpath'].map { |id| model.find_entity_by_persistent_id(id) }
      return nil unless hosts.all? { |g| g && g.valid? && g.respond_to?(:transformation) }
      inside = [home] + hosts.map(&:definition)
      return nil unless (hosts + [f]).each_with_index.all? { |x, i| x.parent == inside[i] }
      t = hosts.inject(Geom::Transformation.new) { |a, g| a * g.transformation }
      [mm(f.outer_loop.edges[0].start.position.transform(t)), normal(f, t).to_a.map(&:to_f)]
    end

    # The same plane, wherever its point lies on it.
    def same_plane?(a, b)
      Kernel3.dot(a[1], b[1]).abs > 0.999999 && Kernel3.dot(a[1], Kernel3.sub(b[0], a[0])).abs < 0.05
    end

    # Three numbers at a time.
    module Kernel3
      module_function

      def dot(a, b) a[0] * b[0] + a[1] * b[1] + a[2] * b[2] end
      def sub(a, b) [a[0] - b[0], a[1] - b[1], a[2] - b[2]] end
    end

    # Searches for an edge at the same place, or at least along the same line, with SketchUp
    # edges found inside groups too. => a new pick, or nil
    def locate(model, home, w, loose = false)
      p, q = w.map { |c| Builder.pt(*c) }
      best = nil
      seek(home.entities, Geom::Transformation.new, p, q, []) do |edge, t, path|
        a, b = [edge.start, edge.end].map { |v| mm(v.position.transform(t)) }
        if Slab.same?([a, b], w) then return pick(model, edge, t, path)
        elsif loose && (n = shared(a, b, *w)) > 1 && (best.nil? || n > best[0]) then best = [n, edge, t, path]
        end
      end
      return nil unless best
      hit = pick(model, *best[1..-1])
      # An edge made anew can run the other way. Its ends and sides must not trade places.
      Slab.same?(hit['w'], w) && !Slab.near?(hit['w'][0], w[0], Slab.near?(w[0], w[1], 2) ? 0.01 : 1.0) ? portion(hit, [1.0, 0.0], w) : hit
    end

    # A picked edge cut down to the part between two shares of it.
    def portion(hit, part, at)
      back = part[0] > part[1] ? -1 : 1
      hit = hit.merge('w' => at, 'seen' => at, 's' => hit['s'] * back, 'es' => hit['es'] * back)
      return hit.merge('part' => part) unless hit['name']
      n, x, y = hit['name']
      hit.merge('name' => [n, x + (y - x) * part[0], x + (y - x) * part[1]])
    end

    # Every edge in the groups that reach both points.
    # A piece of a split side: the edge it lies on, and which part of it.
    def locate_part(model, home, k, at)
      p, q = at.map { |c| Builder.pt(*c) }
      best = nil
      seek(home.entities, Geom::Transformation.new, p, q, []) do |edge, t, path|
        a, b = [edge.start, edge.end].map { |v| mm(v.position.transform(t)) }
        v = 3.times.map { |i| b[i] - a[i] }
        n = v.map { |x| x * x }.inject(:+)
        next if n < 1
        part = at.map { |c| 3.times.map { |i| (c[i] - a[i]) * v[i] }.inject(:+) / n }
        next unless part.all? { |x| x > -1e-4 && x < 1.0001 } && 2.times.all? { |i| Slab.near?(at[i], Slab.on(a, b, part[i]), 0.5) }
        # Several edges can lie on one line, so take the one divided most like before.
        off = [part, part.reverse.map { |x| 1 - x }].map { |x| (x[0] - k['part'][0]).abs + (x[1] - k['part'][1]).abs }.min
        best = [off, edge, t, path, part] if best.nil? || off < best[0]
      end
      best && portion(pick(model, *best[1..3]), best[4], at)
    end

    def seek(ents, t, p, q, path, &found)
      back = t.inverse
      a, b = [p, q].map { |c| c.transform(back) }
      ents.grep(Sketchup::Edge).each { |e| found.call(e, t, path) unless e.soft? || e.hidden? }
      return if path.length > 7
      (ents.grep(Sketchup::Group) + ents.grep(Sketchup::ComponentInstance)).each do |g|
        next if edge?(g) || g.hidden?
        box = Geom::BoundingBox.new.add(g.bounds.min, g.bounds.max)
        next unless [a, b].any? { |c| reach?(box, c) }
        seek(g.definition.entities, t * g.transformation, p, q, path + [g], &found)
      end
    end

    def reach?(box, c)
      lo, hi = [box.min, box.max].map { |x| x.to_a.map(&:to_f) }
      c.to_a.each_with_index.all? { |v, i| v.to_f > lo[i] - 0.05 && v.to_f < hi[i] + 0.05 }
    end

    # How much two edges share, in mm, when they lie in one line.
    def shared(a, b, p, q)
      v = 3.times.map { |i| q[i] - p[i] }
      n = v.map { |x| x * x }.inject(:+)
      return 0 if n < 1
      t = [a, b].map { |c| 3.times.map { |i| (c[i] - p[i]) * v[i] }.inject(:+) / n }
      return 0 unless [a, b].zip(t).all? { |c, k| Slab.near?(c, Slab.on(p, q, k), 1.0) }
      ([t.max, 1].min - [t.min, 0].max) * Math.sqrt(n)
    end

    # How many picks have no edge to follow.
    def lost(group)
      return 0 if group.model.active_path # places can not be compared while a group is open
      cache = {}
      spec(group)['picks'].count { |k| find(group.model, group.parent, k, cache).nil? }
    end

    # Links the lost ones to edges at the same place. => [found, still lost]
    def find_again(group)
      model = group.model
      found = 0
      cache = {}
      picks = world(group).map do |k|
        next k if find(model, group.parent, k, cache)
        hit = (k['part'] && locate_part(model, group.parent, k, k['w'])) || locate(model, group.parent, k['w'], true)
        next k unless hit
        found += 1
        k.reject { |q, _| q == 'part' }.merge(hit)
      end
      change(group, 'Find edges again', picks: picks) if found > 0
      [found, group.valid? ? lost(group) : 0]
    end

    # What Slab needs to know about one pick.
    def extra(k, i, o = [0, 0, 0])
      h = { id: i }
      own = k['own'] || {}
      h[:own] = JSON.generate([own['profile'], own['mat'], own['free']]) unless own.empty?
      (k['ends'] || {}).each do |q, e|
        x = {}
        x[:cut] = true if e['cut']
        x[:join] = true if e['join']
        x[:by] = e['by'] if e['by']
        x[:p], x[:n] = [Kernel3.sub(e['plane'][0], o), e['plane'][1]] if e['plane']
        h[q.to_sym] = x
      end
      h
    end

    # The solids for these picks, counted from o.
    def shapes(model, s, picks, o = [0, 0, 0], group = nil)
      pr = profile(model, s, group)
      raise 'The profile for this slab edge is missing. Choose another one.' unless pr
      secs = { nil => Slab.section(pr, s) }
      list = picks.each_with_index.map do |k, i|
        x = extra(k, i, o)
        if x[:own] && !secs[x[:own]]
          mine = k['own']['profile'] && profile(model, { 'profile' => k['own']['profile'] })
          secs[x[:own]] = mine ? Slab.section(mine, s) : secs[nil]
        end
        [*k['w'].map { |q| Kernel3.sub(q, o) }, k['s'], k['o'], x]
      end
      Slab.paths(list).flat_map { |p| Slab.solids(p, secs, s['corners']) }
    end

    # Enough to tell whether someone changed a piece by hand.
    def sign(g)
      f = g.entities.grep(Sketchup::Face)
      at = g.transformation.origin
      b = g.definition.bounds
      box = b.empty? ? [] : [b.min, b.max].flat_map { |p| p.to_a.map(&:to_f) }
      [f.length, f.map { |x| x.area.to_f }.inject(0.0, :+), at.x.to_f, at.y.to_f, at.z.to_f] + box
    end

    # The pieces of a slab edge that are not as they were built.
    def touched(group)
      group.entities.grep(Sketchup::Group).select do |g|
        raw = g.get_attribute(DICT, 'sign')
        next false unless raw
        was = JSON.parse(raw)
        now = sign(g)
        was.length != now.length || was.zip(now).any? { |a, b| (a - b).abs > 0.002 + a.abs * 1e-6 }
      end
    end

    # Pieces changed by hand would be lost when they are redrawn, so ask first.
    # => false to stop, or the ones to keep.
    def ask(groups)
      list = groups.map { |g| [g, touched(g)] }.reject { |_, t| t.empty? }
      return [] if list.empty?
      n = list.map { |_, t| t.length }.inject(:+)
      names = list.map { |g, _| g.name }.first(3).join(', ')
      text = "#{names} #{n == 1 ? 'has a piece' : "have #{n} pieces"} you changed by hand.\n\nYes: keep #{n == 1 ? 'it' : 'them'}, as #{n == 1 ? 'an ordinary group' : 'ordinary groups'} that no longer updates.\nNo: redraw, and lose those changes.\nCancel: change nothing."
      @asking = true # updates wait while the question is open
      case UI.messagebox(text, MB_YESNOCANCEL)
      when IDYES then list
      when IDNO then []
      else false
      end
    ensure
      @asking = false
    end

    # Turns pieces into ordinary groups beside the slab edge. Their picks stay, marked free, so
    # that the neighbours keep their mitres. Call inside an operation. => the new picks
    def free(group, pieces, picks)
      ids = pieces.flat_map { |g| JSON.parse(g.get_attribute(DICT, 'piece') || '[]') }
      pieces.each do |g|
        n = group.parent.entities.add_instance(g.definition, group.transformation * g.transformation)
        n.name = "#{group.name} piece"
        n.layer = group.layer
        %w[piece sign].each { |k| n.delete_attribute(DICT, k) }
        g.erase!
      end
      picks.each_with_index.map { |k, i| ids.include?(i) ? k.merge('own' => (k['own'] || {}).merge('free' => true)) : k }
    end

    def release(group, piece)
      list = free(group, [piece], world(group))
      if list.all? { |k| k['own'] && k['own']['free'] } then group.erase!
      else build(group, Slab.clean(spec(group)), list)
      end
    end

    # Fills the group. picks have 'w' set. Call inside an operation.
    def build(group, s, picks)
      model = group.model
      pr = profile(model, s, group)
      locked = group.locked?
      group.locked = false if locked
      raise 'There is no edge left to carry it.' if picks.empty?
      o = picks[0]['w'][0]
      parts = shapes(model, s, picks, o, group).reject { |x| x[:ids].any? { |i| picks[i]['own'] && picks[i]['own']['free'] } }
      group.make_unique
      group.transformation = Geom::Transformation.new(Builder.pt(*o))
      ents = group.entities
      pool = ents.grep(Sketchup::Group).each_with_object({}) { |g, h| h[g.name] ||= g }
      other = ents.to_a - pool.values
      ents.erase_entities(other) unless other.empty?
      kept = []
      usual = Builder.material(model, { 'mat_struct' => '' }, 'mat_struct')
      parts.each_with_index do |x, i|
        name = (picks[x[:ids][0]]['own'] || {})['mat'] || s['mat']
        g = Builder.part(ents, pool, kept, "Edge #{i + 1}")
        sweep(g.entities, x, (!name.to_s.empty? && model.materials[name]) || usual)
        g.set_attribute(DICT, 'piece', JSON.generate(x[:ids]))
        g.set_attribute(DICT, 'sign', JSON.generate(sign(g)))
      end
      gone = pool.values - kept
      ents.erase_entities(gone) unless gone.empty?
      saved = picks.map do |k|
        a, b = k['w'].map { |q| 3.times.map { |i| (q[i] - o[i]).round(4) } }
        k = planes(k) { |p, n| [3.times.map { |i| (p[i] - o[i]).round(4) }, n] }
        k.reject { |q, _| q == 'w' || q == 'm' }.merge('a' => a, 'b' => b)
      end
      group.set_attribute(DICT, KEY, JSON.generate(s.merge('self' => group.persistent_id, 'picks' => saved)))
      group.set_attribute(DICT, 'edge_copy', JSON.generate(pr))
      group.definition.description = "JNR Slab edge, profile #{s['profile']}"
      group.locked = true if locked
      group
    end

    def sweep(ents, solid, mat)
      sides, caps = Slab.faces(solid)
      mesh = Geom::PolygonMesh.new(sides.length * 2, sides.length)
      sides.each { |f| mesh.add_polygon(*f.map { |p| mesh.add_point(Builder.pt(*p)) }) }
      ents.fill_from_mesh(mesh, true, 0)
      caps.each do |outline, *holes|
        Builder.cap(ents, outline)
        # A face drawn inside another cuts it. Taking it out leaves the hole.
        holes.each { |h| (f = ents.add_face(h.map { |p| Builder.pt(*p) })) && f.erase! }
      end
      ents.grep(Sketchup::Face).each { |f| f.material = mat }
      # Hide the small lines along curves.
      ents.grep(Sketchup::Edge).each do |e|
        e.soft = e.smooth = true if e.faces.length == 2 && e.faces[0].normal.angle_between(e.faces[1].normal) < 0.5
      end
    end

    def next_mark(model)
      format('SE-%02d', (all(model).map { |x| x.name[/\ASE-(\d+)/, 1].to_i }.max || 0) + 1)
    end

    def create(model, s, picks)
      g = JNRStairRailing.new_group(model.active_entities)
      g.entities.add_cpoint(ORIGIN)
      g.name = next_mark(model)
      g.layer = model.layers[TAG] || model.layers.add(TAG)
      build(g, s, picks)
      model.set_attribute(DICT, 'edges', true) # tells the observers there is something to follow
      g
    end

    # Changes settings or picks as one undo step. No picks left means no slab edge left.
    def change(group, title, settings: nil, picks: nil)
      model = group.model
      hand = ask([group])
      return false unless hand
      Builder.operation(model, title) do
        s = settings || Slab.clean(spec(group))
        list = picks || world(group)
        hand.each { |g, t| list = free(g, t, list) }
        if list.empty? || list.all? { |k| k['own'] && k['own']['free'] } then group.erase!
        else build(group, s, list)
        end
        true
      end
    end

    def length(group)
      spec(group)['picks'].reject { |k| k['own'] && k['own']['free'] }.map { |k| Math.sqrt(3.times.map { |i| (k['a'][i] - k['b'][i])**2 }.inject(:+)) }.inject(0.0, :+)
    end

    # Brings slab edges up to date with the edges they were picked on. Waits while a group is
    # open, since places are counted differently then. Runs from a timer, joined to the last step.
    def follow(model)
      return if @asking || model.active_path || model.get_attribute(DICT, 'edges').nil?
      cache = {}
      late = all(model).map { |g| (n = news(model, g, cache)) && [g, n] }.compact
      return if late.empty?
      hand = ask(late.map(&:first))
      Builder.operation(model, 'Update slab edges', true) do
        late.each do |g, picks|
          begin
            raise 'Nothing was changed, as you asked.' if !hand && touched(g).any?
            mine = (hand || []).find { |q, _| q == g }
            picks = free(g, mine[1], picks) if mine
            build(g, Slab.clean(spec(g)), picks)
          rescue RuntimeError => e
            # Keep the shape it has, and do not try again until the edges move once more.
            saved = spec(g)['picks'].each_with_index.map { |k, i| k.merge('seen' => picks[i]['seen']).merge(k['ends'] ? { 'ends' => k['ends'].map { |q, e| [q, e['fseen'] ? e.merge('fseen' => picks[i]['ends'][q]['fseen']) : e] }.to_h } : {}) }
            g.set_attribute(DICT, KEY, JSON.generate(spec(g).merge('self' => g.persistent_id, 'picks' => saved)))
            Panel.say("#{g.name} could not follow: #{e.message}")
          end
        end
        true
      end
      Panel.refresh
    end

    # The new picks when any edge has moved, or nil.
    def news(model, g, cache)
      s = spec(g)
      copy = s['self'] != g.persistent_id
      here = world(g)
      moved = copy
      @sought ||= {}
      here = here.map do |k|
        next k if copy || k['ends'].nil?
        k.merge('ends' => k['ends'].map do |q, e|
          now = find_face(model, g.parent, e)
          next [q, e] if now.nil? || same_plane?(now, e['fseen'])
          moved = true
          [q, e.merge('plane' => now, 'fseen' => now)]
        end.to_h)
      end
      out = here.each_with_index.map do |k, i|
        now = copy ? nil : find(model, g.parent, k, cache)
        if now.nil?
          # Its edge was copied, or made anew when a copied group was edited. Look once.
          next k if !copy && (k['edge'].nil? || @sought[[g.persistent_id, i, k['edge']]])
          @sought[[g.persistent_id, i, k['edge']]] = true unless copy
          at = copy ? k['w'] : k['seen']
          hit = (copy && twin(model, g.parent, k, cache)) || (k['part'] ? locate_part(model, g.parent, k, at) : locate(model, g.parent, at))
          k = planes(k) { |*x| x }.merge(k['ends'] ? { 'ends' => k['ends'].map { |q, e| [q, e.reject { |y, _| %w[face fpath fseen].include?(y) }] }.to_h } : {}) if copy
          next bare(k) if hit.nil? && copy
          next k unless hit
          moved = true
          next k.merge(hit)
        end
        next k if 2.times.all? { |q| Slab.near?(now['w'][q], k['seen'][q], 0.05) }
        moved = true
        k.merge(now).merge('seen' => now['w'], 'es' => k['es'] || k['s'] * (k['m'] || 1))
      end
      moved ? out : nil
    end

    # The same named edge on another stair, standing at the same place.
    def twin(model, home, k, cache)
      return nil unless k['name']
      Store.stairs(model).select { |g| g.parent == home }.each do |g|
        now = find(model, home, k.merge('host' => g.persistent_id), cache)
        return k.merge('host' => g.persistent_id, 'seen' => now['w']) if now && Slab.same?(now['w'], k['w'])
      end
      nil
    end

    # Cuts a pick in two at a share of its length. => [first, second]
    def halves(k, f)
      mid = Slab.on(*k['w'], f)
      # Remembers which share of the picked edge each half is.
      share = lambda do |from, to|
        if k['name'] then n, x, y = k['name']; { 'name' => [n, x + (y - x) * from, x + (y - x) * to] }
        elsif k['edge'] then x, y = k['part'] || [0.0, 1.0]; { 'part' => [x + (y - x) * from, x + (y - x) * to] }
        else {}
        end
      end
      e = k['ends'] || {}
      seen = Slab.on(*k['seen'], f)
      [k.merge(share.call(0.0, f)).merge('w' => [k['w'][0], mid], 'seen' => [k['seen'][0], seen], 'ends' => { 'a' => e['a'] || {}, 'b' => { 'cut' => true } }),
       k.merge(share.call(f, 1.0)).merge('w' => [mid, k['w'][1]], 'seen' => [seen, k['seen'][1]], 'ends' => { 'a' => { 'cut' => true }, 'b' => e['b'] || {} })]
    end

    # Changes one end of one pick. The block gets what is there and returns what should be.
    def set_end(picks, id, q)
      picks.each_with_index.map { |k, i| i == id ? k.merge('ends' => (k['ends'] || {}).merge(q => yield((k['ends'] || {})[q] || {}))) : k }
    end

    def shapes_used(g)
      s = spec(g)
      ([s['profile']] + s['picks'].map { |k| (k['own'] || {})['profile'] }).compact.uniq
    end

    def uses?(g, name) shapes_used(g).include?(name) end

    def rename(g, old, name)
      s = spec(g)
      s['profile'] = name if s['profile'] == old
      s['picks'].each { |k| k['own']['profile'] = name if k['own'] && k['own']['profile'] == old }
      g.set_attribute(DICT, KEY, JSON.generate(s))
    end

    # Whether a pick is the edge k, or a part of it left by a split.
    def covers?(k, pick)
      Slab.same?(k['w'], pick['w']) || (pick['w'].all? { |p| gap(p, *k['w']) < Slab::NEAR } && !Slab.near?(*pick['w']))
    end

    # From a point to a line between two others.
    def gap(p, a, b)
      v = Kernel3.sub(b, a)
      n = Kernel3.dot(v, v)
      t = n < 1 ? 0 : [[Kernel3.dot(Kernel3.sub(p, a), v) / n, 0].max, 1].min
      q = Kernel3.sub(p, Slab.on(a, b, t))
      Math.sqrt(Kernel3.dot(q, q))
    end

    # Several slab edges become the first one. Where their profiles differ, each keeps its own.
    def merge(list)
      model = list[0].model
      hand = ask(list)
      return false unless hand
      Builder.operation(model, 'Join slab edges') do
        s = Slab.clean(spec(list[0]))
        picks = list.flat_map do |g|
          q = Slab.clean(spec(g))
          mine = %w[profile mat].select { |k| q[k] != s[k] }.map { |k| [k, q[k]] }.to_h
          w = world(g)
          (h = hand.find { |x, _| x == g }) && w = free(g, h[1], w)
          w.map { |k| mine.empty? ? k : k.merge('own' => mine.merge(k['own'] || {})) }
        end
        list.drop(1).each(&:erase!)
        build(list[0], s, picks)
        true
      end
    end

    def bare(k)
      k.reject { |q, _| %w[host name edge path es part].include?(q) }.merge('seen' => k['w'])
    end
  end
end
