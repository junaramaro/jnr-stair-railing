module JNRStair
  # Builds the parts of a stair made from faces.
  module ShapeBuild
    module_function

    # Called by Builder.build for a stair with a 'shape'. Makes the parts inside the group.
    def parts(ents, pool, kept, lay, type, mats, nosing)
      Shape.solids(lay).each do |name, faces, risers|
        g = Builder.part(ents, pool, kept, name)
        fill(g.entities, faces)
        paint(g.entities, mats, risers)
      end
      trims(lay, type, nosing).each do |name, solid, mat|
        g = Builder.part(ents, pool, kept, name)
        SlabBuild.sweep(g.entities, solid, mats[mat] || mats['mat_struct'])
      end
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
      spec.merge('shape' => spec['shape'].merge('steps' => list))
    end
  end
end
