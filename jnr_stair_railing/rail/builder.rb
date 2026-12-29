module JNRRailing
  # Rails are one light mesh each. Posts, balusters and panels of the same size are
  # one component, modelled at true size and repeated.
  module Builder
    COLOR = ['JNR Railing metal', [62, 66, 71]].freeze
    TIMBER = ['JNR Railing timber', [168, 116, 68]].freeze
    GLASS = ['JNR Railing glass', [150, 195, 220]].freeze

    module_function

    def pt(p) Geom::Point3d.new(p[0] * MM, p[1] * MM, p[2] * MM) end

    def upright(tr)
      x = Geom::Vector3d.new(tr.xaxis.x, tr.xaxis.y, 0)
      x = x.length < 1e-6 ? X_AXIS : x.normalize
      Geom::Transformation.axes(tr.origin, x, Z_AXIS * x, Z_AXIS)
    end

    # Path, closed?, and which way the offset goes. All in the railing's own axes.
    def path(model, group, spec, type = nil)
      src = spec['source']
      if src['kind'] == 'stair'
        stair = Store.host(model, group, spec)
        host = stair ? JSON.parse(stair.get_attribute(STAIR, 'host')) : src['copy']
        raise 'The stair for this railing is missing.' unless host
        segs = src['path'] ? Trace.legs(host, src['path']) : Kernel.stair_path(host, src['side'], TopEnd.more(host, spec, type || Store.type_of(model, group, spec)))
        return [segs, false, src['side'] == 'left' ? -1 : 1, stair, host]
      end
      [Kernel.drawn_path(src['pts'], src['closed']), src['closed'] ? true : false, src['flip'] ? -1 : 1, nil, nil]
    end

    # On the middle of its line a railing has no offset of the type. Its own one still counts.
    def on_line(type, src) src['center'] ? type.merge('offset' => 0.0) : type end

    def lay(model, group, spec, type)
      type = on_line(Store.drawn(model, type), spec['source'])
      segs, closed, sign, stair, host = path(model, group, spec, type)
      segs = Trace.drape(host, segs, (type['offset'] + spec['aside'].to_f) * sign) if spec['source']['path']
      sizes = Store.sizes(model, type)
      more = Ends.more(spec)
      more['firm'] = Kernel.uneven(host, type['offset'] + spec['aside'].to_f) if host
      out = Kernel.layout(segs, closed, sign, type, sizes, spec['skip'] || [], more)
      out = Ground.fit(model, group, spec, type, out, sizes, host)
      Kernel.whole_posts(out, type, sizes) if type['post']['shape'] == Store::POST
      Kernel.whole_posts(out, type, sizes, true) if type['post']['mid_shape'] == Store::MID
      [Reach.fit(spec, type, out, sizes), stair, host, sign]
    end

    # Rebuilds many railings. Copies that share one definition, on identical stairs,
    # are built once and stay shared. list: [[group, spec, type], ...]
    # guard, if given, is called with each group and the work to do for it.
    def build_all(list, guard = nil)
      list = link_twins(list) unless guard
      run = lambda { |g, work| guard ? guard.call(g, work) : work.call }
      list.group_by { |g, _, _| g.definition }.each_value do |same|
        alike = same.map { |g, s, t| likeness(g, s, t) }.uniq.length == 1
        if alike && same.length > 1 && same.length == same[0][0].definition.instances.length
          run.call(same[0][0], lambda { build(*same[0], same.map { |g, x, _| [g, x] }) })
        else same.each { |x| run.call(x[0], lambda { build(*x) }) }
        end
      end
    end

    # Railings that are the same in this can be the same component. One that stands on the surface below it is
    # like no other, as that surface can differ.
    def likeness(g, s, t) [path(g.model, g, s)[0..2], s['source']['center'], s['skip'] || [], Ends.more(s), t, Ground.on?(s, t) || Ground.picked(s) || Reach.picked(s) ? g.persistent_id : nil] end

    # Identical railings on identical stairs share one definition from here on.
    def link_twins(list)
      list.group_by { |g, s, t| likeness(g, s, t) }.values.flat_map do |alike|
        first = alike[0][0]
        alike.map { |g, s, t| [g.definition == first.definition ? g : link(g, first), s, t] }
      end
    end

    # Replaces a group with another instance of an identical one, so both share their
    # geometry. Its name, place, tag, material and stored settings are kept.
    def link(twin, first)
      model = twin.model
      picked = model.selection.to_a.include?(twin)
      g = twin.parent.entities.add_instance(first.definition, upright(twin.transformation))
      unless g.is_a?(Sketchup::Group)
        g.erase!
        return twin
      end
      g.name = twin.name
      g.layer = twin.layer
      g.material = twin.material
      g.hidden = twin.hidden?
      (twin.attribute_dictionaries || []).each { |d| d.each_pair { |k, v| g.set_attribute(d.name, k, v) } }
      twin.locked = false if (locked = twin.locked?)
      twin.erase!
      g.locked = true if locked
      model.selection.add(g) if picked
      g
    end

    # shared: [[group, spec], ...] for every copy to update along with it.
    def build(group, spec, type, shared = nil)
      model = group.model
      Panel.fetch(model, type)
      group.make_unique unless shared
      shared ||= [[group, spec]]
      layout, _stair, _host, sign = lay(model, group, spec, type)
      hosts = shared.map { |g, x| path(model, g, x)[3, 2] }
      shared.each_with_index { |(g, _), i| g.transformation = upright(hosts[i][0] ? hosts[i][0].transformation : g.transformation) }
      Store.comp_names(type).each { |n| (d = Store.component(model, n)) && Store.know(d, n) }
      ents = group.entities
      olds = ents.grep(Sketchup::ComponentInstance)
      pool = ents.grep(Sketchup::Group).each_with_object({}) { |g, h| h[g.name] ||= g }
      other = ents.to_a - olds - pool.values
      ents.erase_entities(other) unless other.empty?
      ents.erase_entities(olds) unless olds.empty?
      # Our parts by size, and those nobody uses now, which can be modelled again.
      ready = {}
      free = []
      model.definitions.each { |d| (k = d.get_attribute(DICT, 'part')) && (d.instances.empty? ? free << d : ready[k] = d) }
      own = [ready, free]
      kept = []
      in_pieces = type['corner'] != 'one' || (spec['cuts'] || []).any?
      type['rails'].each_with_index do |r, i|
        shape = Store.shape(model, type, r['shape'])
        lines = layout['rails'].select { |l| l['rail'] == i }
        next if shape.nil? || lines.empty?
        mat = material(model, r['mat'])
        out = Profile.placed(shape, 'tc', 0, 0)[0]
        out = out.map { |x, y| [-x, y] }.reverse if sign < 0 # the front faces away from the stair
        # In pieces, every rail piece is a group of its own.
        sets = in_pieces ? lines.map { |l| [l] } : [lines]
        sets.each_with_index do |set, k|
          g = part(ents, pool, kept, "Rail #{i + 1}#{" piece #{k + 1}" if in_pieces}")
          g.material = mat
          set.each { |l| sweep(g.entities, l, out) }
          g.set_attribute(DICT, 'sign', JSON.generate(Ends.sign(g)))
        end
        # Upright joints touch the rails they join, so they are kept apart to leave every part solid.
        layout['drops'].select { |d| d['rail'] == i }.each_with_index do |d, k|
          g = part(ents, pool, kept, "Rail #{i + 1} joint #{k + 1}")
          g.material = mat
          sweep(g.entities, d, out)
          g.set_attribute(DICT, 'sign', JSON.generate(Ends.sign(g)))
        end
      end
      gone = pool.values - kept
      ents.erase_entities(gone) unless gone.empty?
      layout['posts'].partition { |v| !v['mid'] }.each do |some|
        next if some.empty?
        mid = some[0]['mid']
        mat = material(model, type['post']['mat'])
        name = type['post'][mid ? 'mid_shape' : 'shape']
        if (d = Store.post_part(model, type, mid)) then comps(ents, some, d, mat, type['post']['mat'])
        elsif (post = Store.shape(model, type, name)) then bars(ents, own, some, post, mat, named('Post', name))
        end
      end
      type['bal']['parts'].each_with_index do |pa, i|
        list = layout['bars'].select { |b| b['part'] == i }
        next if list.empty?
        mat = material(model, type['bal']['mat'])
        if pa['comp'] then comps(ents, list, Store.component(model, pa['comp']), mat, type['bal']['mat'])
        else (s = Store.shape(model, type, pa['shape'])) && bars(ents, own, list, s, mat, named('Baluster', pa['shape']))
        end
      end
      panels(model, ents, own, layout['panels'], type)
      brackets(model, ents, own, layout['brackets'], type)
      counts = JSON.generate('length' => layout['length'].round, 'posts' => layout['posts'].length, 'bars' => layout['bars'].length, 'panels' => layout['panels'].length, 'brackets' => (layout['brackets'] || []).length, 'gap' => layout['gap'].round,
                             'tight' => layout['tight'], 'push' => push(layout, hosts[0][1], spec, Store.drawn(model, type), Store.sizes(model, type)))
      shared.each_with_index do |(g, x), i|
        stair, host = hosts[i]
        x = x.merge('source' => x['source'].merge('self' => g.persistent_id.to_s)) if x['source']['line']
        x = x.merge('source' => x['source'].merge('copy' => host, 'stair' => stair.persistent_id.to_s, 'self' => g.persistent_id.to_s)) if stair
        { 'schema' => 1, 'spec' => JSON.generate(x), 'type_copy' => JSON.generate(type), 'seen' => stamp(stair),
          'rev' => g.get_attribute(DICT, 'rev').to_i + 1, 'counts' => counts }.each { |k, v| g.set_attribute(DICT, k, v) }
      end
      group.definition.description = "JNR Railing, type #{spec['type']}"
      JNRStairRailing::Ifc.railing(group)
      layout
    end

    # Moves a railing with its stair when the stair itself is the same as before.
    def shift(model, group)
      spec = Store.spec(group)
      stair = Store.host(model, group, spec)
      return false unless stair && JSON.parse(stair.get_attribute(STAIR, 'host')) == spec['source']['copy']
      group.transformation = upright(stair.transformation)
      spec = spec.merge('source' => spec['source'].merge('stair' => stair.persistent_id.to_s, 'self' => group.persistent_id.to_s))
      group.set_attribute(DICT, 'spec', JSON.generate(spec))
      group.set_attribute(DICT, 'seen', stamp(stair))
      true
    end

    # Changes whenever the stair is rebuilt or moved.
    def stamp(stair)
      return '' unless stair
      "#{stair.get_attribute(STAIR, 'rev')}|#{stair.transformation.to_a.map { |v| v.to_f.round(3) }.join(',')}"
    end

    def part(ents, pool, kept, name)
      g = pool[name]
      if g
        g.make_unique
        g.locked = false if g.locked?
        g.transformation = Geom::Transformation.new
        g.entities.clear!
      else
        g = JNRStairRailing.new_group(ents)
        g.name = name
      end
      kept << g
      g
    end

    # How far the railing should move in for its posts to stand clear. A path of the user's own is left alone.
    def push(layout, host, spec, type, sizes)
      return 0 if host.nil? || spec['source']['path']
      Kernel.short_of_room(layout, host, spec['source']['side'], type, sizes, Ends.more(spec))
    end

    def material(model, name, base = COLOR)
      found = name.to_s.empty? ? nil : model.materials[name]
      return found if found
      base = [COLOR, TIMBER, GLASS].find { |b| b[0] == name } || base
      model.materials[base[0]] || model.materials.add(base[0]).tap do |m|
        m.color = Sketchup::Color.new(*base[1])
        m.alpha = 0.35 if base.equal?(GLASS)
      end
    end

    # One mesh for the whole rail. Lines along curved profiles, and across curves, are hidden.
    def sweep(ents, line, outline)
      raw = Kernel.rings(line, outline)
      if Kernel.inside_out?(raw, line['closed'])
        outline = outline.reverse
        raw = raw.map(&:reverse)
      end
      soft = Kernel.soft_edges(outline)
      round = Kernel.soft_rings(line)
      rings = raw.map { |r| r.map { |p| pt(p) } }
      n = outline.length
      mesh = Geom::PolygonMesh.new(rings.length * n, rings.length * n)
      ids = rings.map { |r| r.map { |p| mesh.add_point(p) } }
      (line['closed'] ? rings.length : rings.length - 1).times do |i|
        a = ids[i]
        b = ids[(i + 1) % rings.length]
        from, to = round[i] ? -1 : 1, round[(i + 1) % rings.length] ? -1 : 1
        # A negative number hides the edge that starts at that point.
        n.times do |j|
          k = (j + 1) % n
          if level?(raw[i][j], raw[(i + 1) % rings.length][j], raw[(i + 1) % rings.length][k], raw[i][k])
            mesh.add_polygon(soft[j] ? -a[j] : a[j], b[j] * to, soft[k] ? -b[k] : b[k], a[k] * from)
          else
            # On a rising curve the side of a rail twists a little, so it takes two triangles.
            mesh.add_polygon(soft[j] ? -a[j] : a[j], b[j] * to, -b[k])
            mesh.add_polygon(-a[j], soft[k] ? -b[k] : b[k], a[k] * from)
          end
        end
      end
      look = Geom::PolygonMesh::SOFTEN_BASED_ON_INDEX | Geom::PolygonMesh::SMOOTH_SOFT_EDGES
      # fill_from_mesh only draws in an empty group, and rails in one piece share theirs.
      ents.length.zero? ? ents.fill_from_mesh(mesh, true, look) : ents.add_faces_from_mesh(mesh, look)
      return if line['closed']
      [[rings[0], raw[1][0], raw[0][0]], [rings[-1], raw[-2][0], raw[-1][0]]].each do |r, from, to|
        f = ents.add_face(r)
        next unless f
        v = Kernel.sub(to, from)
        f.reverse! if f.normal.x * v[0] + f.normal.y * v[1] + f.normal.z * v[2] < 0
      end
    end

    # True when four points lie in one plane, near enough for SketchUp.
    def level?(a, b, c, d)
      u, v, w = [b, c, d].map { |p| Kernel.sub(p, a) }
      n = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]]
      l = Kernel.len(n)
      l < 1e-6 || (Kernel.dot(n, w) / l).abs < 0.015
    end

    def named(what, shape)
      shape =~ /\A(post|bar|baluster)/i ? shape.sub(/\Abar/i, 'Baluster') : "#{what} #{shape}"
    end

    # The component for a part of this exact size, made only if there is none yet.
    def part_def(model, own, key, name)
      ready, free = own
      return [ready[key], false] if ready[key]
      d = free.shift
      if d
        d.entities.clear!
        d.name = model.definitions.unique_name(name) unless d.name.sub(/#\d+\z/, '') == name
      else d = model.definitions.add(name)
      end
      d.set_attribute(DICT, 'part', key)
      ready[key] = d
      [d, true]
    end

    # Upright bars. Equal ones share one component, so tools that measure components read the real
    # length. An end can be cut at a slope, given as its rise for each mm along the railing.
    def bars(ents, own, list, shape, mat, name)
      return if list.empty?
      loops = Profile.placed(shape, 'mc', 0, 0)
      list.group_by { |b| [(b['z1'] - b['z0']).round(2), *[b['m0'], b['m1']].map { |m| m.is_a?(Array) ? [m[0].round(2), m[1].round(5), m[2].round(5)] : m.to_f.round(5) + 0.0 }] }.each do |cut, same|
        long, m0, m1 = cut
        flat = m0 == 0 && m1 == 0
        d, fresh = part_def(ents.model, own, JSON.generate([loops, flat ? long : cut, mat.name]), "#{name}, #{long.round} long#{', cut to the slope' unless flat}")
        if fresh
          e = d.entities
          if flat
            f = e.add_face(loops[0].map { |x, y| pt([x, y, 0]) })
            f.pushpull(f.normal.z > 0 ? long * MM : -long * MM)
          else sloped(e, loops[0], long, m0, m1)
          end
          e.grep(Sketchup::Face).each { |x| x.material = mat } # once here is far quicker than on every copy
          e.grep(Sketchup::Edge).each { |x| x.soft = x.smooth = true if x.faces.length == 2 && x.line[1].z.abs > 0.99 && x.faces[0].normal.angle_between(x.faces[1].normal) < 0.65 }
        end
        same.each do |b|
          v = b['d']
          ents.add_instance(d, matrix([v[1], -v[0], 0], [v[0], v[1], 0], [0, 0, 1], pt([b['p'][0], b['p'][1], b['z0']])))
        end
      end
    end

    # An upright bar with its ends cut to slopes. The sides stay flat, as they are upright.
    def sloped(ents, loop, long, m0, m1)
      loop = loop.reverse if Profile.area(loop) < 0
      # A bend right beside a corner goes through that corner, or there would be a sliver.
      m0, m1 = [m0, m1].map { |m| m.is_a?(Array) ? [loop.map { |q| q[1] }.push(m[0]).select { |y| (y - m[0]).abs < 0.1 }.first] + m[1, 2] : m }
      n = loop.length
      mesh = Geom::PolygonMesh.new(n * 2, n + 2)
      low = lambda { |p| pt([p[0], p[1], Kernel.cut_at(m0, p[1])]) }
      high = lambda { |p| pt([p[0], p[1], long + Kernel.cut_at(m1, p[1])]) }
      n.times do |i|
        p, q = loop[i], loop[(i + 1) % n]
        # A side that a bend runs over has a corner there.
        a, b = [m0, m1].map { |m| m.is_a?(Array) && (p[1] - m[0]) * (q[1] - m[0]) < -1e-6 ? [[p[0] + (q[0] - p[0]) * (m[0] - p[1]) / (q[1] - p[1]), m[0]]] : [] }
        mesh.add_polygon(*(([p] + a + [q]).map(&low) + ([q] + b + [p]).map(&high)).map { |v| mesh.add_point(v) })
      end
      ents.fill_from_mesh(mesh, true, 0)
      # Many corners in one slope are not exactly flat for a mesh, so the ends are drawn as faces.
      [[m0, low, -1], [m1, high, 1]].each do |m, z, up|
        parts = m.is_a?(Array) ? [[0.0, 1.0], [0.0, -1.0]].map { |v| Kernel.clip_flat(loop, m[0], v[1]) } : [loop]
        parts.each do |ring|
          next if ring.length < 3
          f = ents.add_face(ring.map(&z))
          f.reverse! if f && f.normal.z * up < 0
        end
      end
    end

    def matrix(x, y, z, o)
      Geom::Transformation.new([x[0], x[1], x[2], 0.0, y[0], y[1], y[2], 0.0, z[0], z[1], z[2], 0.0, o.x.to_f, o.y.to_f, o.z.to_f, 1.0])
    end

    # The user's own component, stretched in height only.
    def comps(ents, list, d, mat, mat_name)
      return unless d
      b = d.bounds
      h = b.depth.to_f
      raise 'That component has no height.' if h < 0.01
      c = Geom::Transformation.new([-b.center.x, -b.center.y, -b.min.z])
      list.each do |r|
        o = pt([r['p'][0], r['p'][1], r['z0']])
        s = (r['z1'] - r['z0']) * MM / h
        i = ents.add_instance(d, matrix([r['d'][0], r['d'][1], 0], [-r['d'][1], r['d'][0], 0], [0, 0, s], o) * c)
        i.material = mat unless mat_name.to_s.empty?
      end
    end

    # A bent flat bar from the wall to under the rail. All of them are one component.
    def brackets(model, ents, own, list, type)
      return if list.nil? || list.empty?
      mat = material(model, type['wall']['mat'])
      far = list[0]['far']
      d, fresh = part_def(model, own, JSON.generate(['bracket', far.round(1), mat.name]), "Wall bracket, #{far.round} from the wall")
      if fresh
        side = [[-6, 1], [-6, -66], [far - 6, -66], [far - 6, -100], [far, -100], [far, -20], [far - 6, -20], [far - 6, -54], [6, -54], [6, 1]]
        face = d.entities.add_face(side.map { |y, z| pt([-15.0, y.to_f, z.to_f]) })
        face.pushpull(face.normal.x > 0 ? 30.0 * MM : -30.0 * MM)
        d.entities.grep(Sketchup::Face).each { |x| x.material = mat }
      end
      list.each do |r|
        w = r['to']
        ents.add_instance(d, matrix([w[1], -w[0], 0], [w[0], w[1], 0], [0, 0, 1], pt(r['p'])))
      end
    end

    # Flat panels, cut to the slope. Equal ones share one component.
    def panels(model, ents, own, list, type)
      f = type['fill']
      return if list.empty?
      return comp_panels(model, ents, list, f) if f['kind'] == 'comp'
      glass = material(model, f['mat'], GLASS)
      list.group_by { |r| v = Kernel.sub(r['b'], r['a']); [Math.hypot(v[0], v[1]).round(1), v[2].round(1), r['h'].round(1)] }.each do |(wide, rise, tall), same|
        d, fresh = part_def(model, own, JSON.generate(['panel', wide, rise, tall, f['t'], glass.name]), "Panel #{wide.round} x #{tall.round}#{rise.abs < 0.5 ? '' : ', sloped'}")
        if fresh
          y = -f['t'] / 2
          face = d.entities.add_face([[0, y, 0], [wide, y, rise], [wide, y, rise + tall], [0, y, tall]].map { |p| pt(p) })
          face.pushpull(face.normal.y > 0 ? f['t'] * MM : -f['t'] * MM)
          d.entities.grep(Sketchup::Face).each { |x| x.material = glass }
        end
        same.each do |r|
          v = r['d']
          ents.add_instance(d, matrix([v[0], v[1], 0], [-v[1], v[0], 0], [0, 0, 1], pt(r['a'])))
        end
      end
    end

    # The user's own component, stretched to each bay and leaning with the slope.
    def comp_panels(model, ents, list, f)
      d = Store.component(model, f['comp'])
      return unless d
      b = d.bounds
      raise 'That panel component is flat or empty.' if b.width < 0.01 || b.depth < 0.01
      fit = Geom::Transformation.new([-b.min.x, -b.center.y, -b.min.z])
      mat = f['mat'].empty? ? nil : material(model, f['mat'])
      list.each do |r|
        v = Kernel.sub(r['b'], r['a']).map { |c| c * MM / b.width.to_f }
        l = Kernel.left(r['d'])
        i = ents.add_instance(d, matrix(v, [l[0], l[1], 0], [0, 0, r['h'] * MM / b.depth.to_f], pt(r['a'])) * fit)
        i.material = mat if mat
      end
    end

    # Every piece to cut, as [part, length, height, count]. Lengths in mm.
    def cut_list(model, group)
      spec = Store.spec(group)
      type = Store.type_of(model, group, spec)
      layout, = lay(model, group, spec, type)
      rows = []
      layout['rails'].each do |l|
        pts = l['closed'] ? l['pts'] + [l['pts'][0]] : l['pts']
        pts.each_cons(2) { |a, b| rows << ["Rail, #{type['rails'][l['rail']]['shape']}", Kernel.len(Kernel.sub(b, a)).round, nil] }
      end
      layout['drops'].each { |d| rows << ["Rail joint, #{type['rails'][d['rail']]['shape']}", (d['z1'] - d['z0']).round, nil] }
      layout['posts'].each { |p| m = p['mid'] ? 'mid_' : ''; rows << [(Store.post_part(model, type, p['mid']) ? type['post']["#{m}comp"] : named('Post', type['post']["#{m}shape"])) + cut_text(p), (p['z1'] - p['z0']).round, nil] }
      layout['bars'].each { |b| pa = type['bal']['parts'][b['part']]; rows << [(pa['comp'] || named('Baluster', pa['shape'])) + cut_text(b), (b['z1'] - b['z0']).round, nil] }
      (layout['brackets'] || []).each { |b| rows << ['Wall bracket', b['far'].round, nil] }
      layout['panels'].each { |p| v = Kernel.sub(p['b'], p['a']); rows << [v[2].abs < 0.5 ? 'Panel' : "Panel, sloped #{(Math.atan2(v[2].abs, Math.hypot(v[0], v[1])) * 180 / Math::PI).round(1)} degrees", Math.hypot(v[0], v[1]).round, p['h'].round] }
      rows.group_by { |r| r }.map { |r, l| r + [l.length] }.sort_by { |r| [r[0], -r[1]] }
    end

    # For the parts list. The length is that of its middle.
    def cut_text(b)
      return ', cut to fit a bend' if [b['m0'], b['m1']].any? { |m| m.is_a?(Array) }
      list = [['bottom', b['m0']], ['top', b['m1']]].select { |_, m| m.to_f.abs > 0.001 }.map { |n, m| [n, (Math.atan(m.abs) * 180 / Math::PI).round(1)] }
      return '' if list.empty?
      list.length == 2 && list[0][1] == list[1][1] ? ", both ends cut at #{list[0][1]} degrees" : list.map { |n, a| ", #{n} cut at #{a} degrees" }.join
    end

    def create(model, spec, type, tr)
      g = JNRStairRailing.new_group(model.active_entities)
      g.entities.add_cpoint(ORIGIN)
      used = Store.railings(model).map { |x| x.name[/\ARL-(\d+)/, 1].to_i }.max || 0
      g.name = format('RL-%02d', used + 1)
      g.layer = model.layers['JNR-Railings'] || model.layers.add('JNR-Railings')
      g.transformation = tr
      build(g, spec, type)
      g
    end

    def operation(model, name, join = false)
      join ? model.start_operation(name, true, false, true) : model.start_operation(name, true)
      result = yield
      model.commit_operation
      result
    rescue StandardError => e
      # Cancelling a step that was joined to the one before would cancel that one as well, and
      # take back what the user just did. So it is closed as it is.
      join ? model.commit_operation : model.abort_operation
      join ? JNRRailing.log(e) : JNRRailing.report(e)
      nil
    end
  end
end
