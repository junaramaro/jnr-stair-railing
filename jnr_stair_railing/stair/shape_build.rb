module JNRStair
  # Builds the parts of a stair made from faces.
  module ShapeBuild
    module_function

    # Called by Builder.build for a stair with a 'shape'. Makes the parts inside the group.
    def parts(ents, pool, kept, lay, type, mats, nosing)
      # The loose steps of a steel or wood winding stair are of one material all round.
      mats = mats.merge('mat_struct' => mats['mat_tread'], 'mat_riser' => mats['mat_tread'], 'post' => Builder.material(ents.model, type, 'mat_sup')) if lay['wound'] && Kernel.built?(type)
      made = lay['wound'] && Kernel.built?(type) ? wound(lay, type, Store.shape(ents.model, type, 'sup_np')) : { solids: Shape.solids(lay), more: [] }
      made[:solids].each do |name, faces, risers|
        g = Builder.part(ents, pool, kept, name)
        fill(g.entities, faces)
        paint(g.entities, mats, risers)
      end
      made[:more].each do |name, faces, mat|
        g = Builder.part(ents, pool, kept, name)
        fill(g.entities, faces)
        g.entities.grep(Sketchup::Face).each { |f| f.material = mats[mat] }
      end
      column(Builder.part(ents, pool, kept, 'Column'), lay['column'], mats) if lay['column']
      trims(lay, type, nosing).each do |name, solid, mat|
        g = Builder.part(ents, pool, kept, name)
        SlabBuild.sweep(g.entities, solid, mats[mat] || mats['mat_struct'])
      end
    end

    # Which sides of a winding stair have a stringer. Round a post the steps are held by the post.
    def held(lay, type)
      inner = lay['spec']['wind']['way'] == 'right' ? 'right' : 'left'
      %w[left right].select { |k| type["sup_#{k}"] == 'stringer' && !(lay['column'] && k == inner) }
    end

    # The steps of a steel or wood winding stair, between its stringers, and what else there is.
    # => { :solids => as Shape.solids, :more => [[name, faces, material], ...] }
    def wound(lay, type, prof)
      spec = lay['spec']
      s = Assembled.sizes(lay, type, prof)
      on = held(lay, type)
      take = %w[left right].map { |k| on.include?(k) ? s[:wide] : 0.0 }
      inner = on.empty? ? lay : Shape.layout(Wind.inside(spec, type, *take), type)
      more = on.map do |k|
        half = %w[left right].map { |q| q == k ? s[:wide] / 2 : 0.0 }
        line = Shape.layout(Wind.inside(spec, type, *half), type)['shape'].each_with_index.flat_map do |t, i|
          side = k == 'left' ? t[:left].reverse : t[:right]
          z = (i + 1) * lay['riser']
          Shape.slide(side, z, z + lay['riser'])
        end
        pts = line.each_with_object([]) { |p, o| o << p[0, 2] + [p[2] + s[:up]] if o.empty? || Shape.dist(p, o[-1]) > 1 }
        faces = upright(pts, s[:out], Math.sqrt(1 + s[:k]**2)).flat_map { |f| flat?(f) ? [f] : [f.first(3), [f[0], f[2], f[3]]] }
        faces = Assembled.above(faces, s[:foot])
        turned = lambda { |list| list.map { |f| f.reverse.map { |p| [p[0], p[1], -p[2]] } } }
        faces = turned[Assembled.above(turned[faces], -s[:top])] if s[:top] && faces.any?
        ["#{k.capitalize} stringer", Assembled.weld(faces), 'post']
      end
      more += closed(inner, s) if s[:rt] > 0
      { solids: Shape.solids(inner), more: more.reject { |m| m[1].empty? } }
    end

    # A section carried along a line that bends in plan and climbs at the same time, always standing upright. Cut
    # square to the slope, as straight ones are, it would fold over itself where the line is short and steep.
    # tall: how much higher it is upright than square to the slope of the stair.
    def upright(pts, out, tall)
      flat = pts.map { |p| p[0, 2] }
      dirs = flat.each_cons(2).map { |a, b| v = Kernel.sub(b, a); n = Math.hypot(*v); [v[0] / n, v[1] / n] }
      rings = pts.each_index.map do |i|
        a, b = Kernel.left(dirs[[i - 1, 0].max]), Kernel.left(dirs[[i, dirs.length - 1].min])
        c = [1 + Kernel.dot(a, b), 0.2].max
        out.map { |x, y| Kernel.add(flat[i], [(a[0] + b[0]) / c, (a[1] + b[1]) / c], -x) + [pts[i][2] + y * tall] }
      end
      n = out.length
      faces = rings.each_cons(2).flat_map { |a, b| n.times.map { |j| k = (j + 1) % n; [a[j], b[j], b[k], a[k]] } }
      Assembled.outward(faces << rings[0].dup << rings[-1].reverse)
    end

    # A side of something that winds is often a little twisted. SketchUp needs two triangles for that.
    def flat?(f)
      return true unless f.length == 4
      a, b, c = (1..3).map { |i| 3.times.map { |k| f[i][k] - f[0][k] } }
      n = [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
      long = Math.sqrt(n.map { |v| v * v }.inject(:+))
      long > 1e-9 && (3.times.map { |k| n[k] * c[k] }.inject(:+) / long).abs < 0.005
    end

    # A plate under the front of every step, behind the end of the step below it.
    def closed(lay, s)
      lay['shape'].each_with_index.map do |t, i|
        a, b = t[:in][0], t[:in][-1]
        v = Kernel.sub(b, a)
        n = Math.hypot(*v)
        d = [-v[1] / n * s[:rt], v[0] / n * s[:rt]]
        base = [a, b, Kernel.add(b, d), Kernel.add(a, d)].map { |p| p[0, 2] }
        low, top = [[i * s[:r] - s[:tt], 0.0].max, (i + 1) * s[:r] - s[:tt]]
        sides = base.each_index.map { |k| p, q = base[k - 1], base[k]; [p + [low], q + [low], q + [top], p + [top]] }
        ["Riser #{i + 1}", Assembled.outward([base.map { |p| p + [low] }.reverse, base.map { |p| p + [top] }] + sides), 'mat_riser']
      end
    end

    # The round post in the middle of a spiral.
    def column(g, c, mats)
      n = 32
      face = g.entities.add_face((0...n).map { |i| t = 2 * Math::PI * i / n; Builder.pt(c['at'][0] + c['r'] * Math.cos(t), c['at'][1] + c['r'] * Math.sin(t), 0) })
      face.pushpull(face.normal.z > 0 ? c['h'] * MM : -c['h'] * MM)
      g.entities.grep(Sketchup::Edge).each { |e| e.soft = e.smooth = true if e.faces.length == 2 && e.faces.all? { |f| f.normal.z.abs < 0.1 } }
      g.entities.grep(Sketchup::Face).each { |f| f.material = mats['post'] || mats['mat_struct'] }
    end

    # Small faces go in as one mesh. Larger flat ones are added on the edges that are there then.
    def fill(ents, faces)
      small, large = faces.partition { |f| f.length < 5 && f.map { |p| [p[0], p[1]] }.uniq.length < 5 && convex?(f) }
      mesh = Geom::PolygonMesh.new(small.length * 4, small.length)
      small.each { |f| mesh.add_polygon(*f.map { |p| mesh.add_point(Builder.pt(*p)) }) }
      ents.fill_from_mesh(mesh, true, 0) if small.any?
      large.each { |f| Builder.cap(ents, f) }
      ents.grep(Sketchup::Edge).each do |e|
        next unless e.faces.length == 2
        # Lines inside a flat or gently curved side are only there because of how it is made.
        e.soft = e.smooth = true if e.faces[0].normal.angle_between(e.faces[1].normal) < 0.42
      end
    end

    def convex?(f)
      n = f.each_index.inject([0.0, 0.0, 0.0]) { |s, k| a, b = f[k - 1], f[k]; [s[0] + (a[1] - b[1]) * (a[2] + b[2]), s[1] + (a[2] - b[2]) * (a[0] + b[0]), s[2] + (a[0] - b[0]) * (a[1] + b[1])] }
      f.length < 4 || f.each_index.all? do |i|
        a, b, c = f[i - 2], f[i - 1], f[i]
        u, v = [[a, b], [b, c]].map { |p, q| 3.times.map { |k| q[k] - p[k] } }
        x = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]]
        3.times.map { |k| x[k] * n[k] }.inject(:+) >= -1e-3
      end
    end

    def paint(ents, mats, risers)
      key = lambda { |p| p.map { |v| (v / 2.0).round } }
      front = risers.map { |f| key[3.times.map { |k| f.map { |p| p[k] }.minmax.inject(:+) / 2 }] }
      ents.grep(Sketchup::Face).each do |f|
        n = f.normal
        c = f.bounds.center
        name = if n.z > 0.7 then 'mat_tread'
               elsif n.z.abs < 0.1 && front.any? && front.include?(key[[c.x, c.y, c.z].map { |v| v.to_f / MM }]) then 'mat_riser'
               else 'mat_struct'
               end
        f.material = mats[name]
      end
    end

    # Nosings along the front of every step, and kerbs along the sides of a ramp.
    def trims(lay, type, nosing)
      out = []
      list = lay['shape']
      if nosing && !lay['ramp']
        sec = Profile.placed(nosing, type['np_anchor'], type['np_x'], type['np_y'])
        list.each_with_index { |s, i| out.concat(swept("Nosing #{i + 1}", s[:in].map { |p| p + [s[:top][0]] }, sec, 'mat_nosing')) }
      end
      if lay['ramp']
        w = [type['kerb_w'], lay['width'] * 0.4].min
        h = type['kerb_h']
        sec = [[[-w, 0.0], [0.0, 0.0], [0.0, h], [-w, h]]]
        { 'right' => type['kerb_right'], 'left' => type['kerb_left'] }.each do |k, on|
          next unless on
          line = list.each_index.map { |i| s = list[k == 'right' ? i : -1 - i]; a, b = s[:top]; Shape.slide(s[k.to_sym], *(k == 'right' ? [a, b] : [b, a])) }.flatten(1)
          line = line.each_with_index.reject { |p, i| i > 0 && Shape.dist(p, line[i - 1]) < 1 }.map(&:first)
          out.concat(swept("Kerb #{k}", line, sec, 'mat_struct')) if line.length > 1
        end
      end
      out
    end

    # A profile along a line, or nothing where it does not fit.
    def swept(name, line, sec, mat)
      picks = line.each_cons(2).map { |a, b| [a, b, 1] }
      list = Slab.paths(picks).flat_map { |p| Slab.solids(p, sec) }
      list.each_with_index.map { |s, i| [list.length > 1 ? "#{name} part #{i + 1}" : name, s, mat] }
    rescue RuntimeError
      []
    end

    # New outlines for a stair. It keeps its direction, its landings and how it is made.
    def renew(spec, polys, ramp)
      old = spec['shape']['steps']
      a, b = Shape.middle(old[0]['p']), Shape.middle(old[-1]['p'])
      new = Shape.from(polys, ramp, keep: old)
      list = new['steps']
      p, q = Shape.middle(list[0]['p']), Shape.middle(list[-1]['p'])
      list.reverse! if Shape.dist(p, a) + Shape.dist(q, b) > Shape.dist(p, b) + Shape.dist(q, a)
      # Changed by hand, it no longer follows the numbers of a winding stair.
      spec.reject { |k, _| k == 'wind' }.merge('shape' => spec['shape'].merge('steps' => list))
    end
  end
end
