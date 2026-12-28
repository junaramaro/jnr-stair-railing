module JNRStair
  # Builds the parts of a stair made from faces.
  module ShapeBuild
    module_function

    # Called by Builder.build for a stair with a 'shape'. Makes the parts inside the group.
    def parts(ents, pool, kept, lay, type, mats, nosing)
      # The loose steps of a steel or wood winding stair are of one material all round.
      mats = mats.merge('mat_struct' => mats['mat_tread'], 'mat_riser' => mats['mat_tread'], 'post' => Builder.material(ents.model, type, 'mat_sup')) if lay['wound'] && Kernel.built?(type)
      made = lay['wound'] && Kernel.built?(type) ? wound(lay, type, Store.shape(ents.model, type, 'sup_np')) : { solids: Shape.solids(lay), more: [], steps: lay }
      made[:solids].each do |name, faces, risers|
        g = Builder.part(ents, pool, kept, name)
        fill(g.entities, faces)
        paint(g.entities, mats, risers)
      end
      made[:more].each do |name, faces, mat|
        g = Builder.part(ents, pool, kept, name)
        fill(g.entities, faces)
        g.entities.grep(Sketchup::Face).each { |f| f.material = mats[mat] }
        hide_joint(g.entities, name)
      end
      column(Builder.part(ents, pool, kept, 'Column'), lay['column'], mats) if lay['column']
      trims(made[:steps], type, nosing, made[:more].any? ? held(lay, type) : []).each do |name, solid, mat|
        g = Builder.part(ents, pool, kept, name)
        SlabBuild.sweep(g.entities, solid, mats[mat] || mats['mat_struct'])
      end
    end

    # A bracket stands on its beam and is as wide, so together they look like one plate. The lines between them go.
    def hide_joint(ents, name)
      return unless name =~ /bracket|carriage|Middle/
      way = name =~ /bracket/ ? -1 : 1
      ents.grep(Sketchup::Edge).each do |e|
        next unless e.faces.length == 2
        z = e.faces.map { |f| f.normal.z * way }
        e.hidden = true if z.max > 0.3 && z.max < 0.9999 && z.min.abs < 0.05
      end
    end

    # Which sides of a winding stair have a stringer. Round a post the steps are held by the post.
    def held(lay, type)
      inner = lay['spec']['wind']['way'] == 'right' ? 'right' : 'left'
      %w[left right].select { |k| type["sup_#{k}"] == 'stringer' && !(lay['column'] && k == inner) }
    end

    # The steps of a steel or wood winding stair, between its stringers, and what else there is.
    # => { :solids => as Shape.solids, :more => [[name, faces, material, length], ...], :steps => the steps as they are made }
    def wound(lay, type, prof)
      spec = lay['spec']
      s = Assembled.sizes(lay, type, prof)
      on = held(lay, type)
      take = %w[left right].map { |k| on.include?(k) ? s[:wide] : 0.0 }
      inner = on.empty? ? lay : Shape.layout(Wind.inside(spec, type, *take), type)
      more = on.map do |k|
        half = %w[left right].map { |q| q == k ? s[:wide] / 2 : 0.0 }
        pts = joined(along(Shape.layout(Wind.inside(spec, type, *half), type), k, lay['riser']).flatten(1), s[:up])
        ["#{k.capitalize} stringer", trimmed(upright(pts, s[:out], Math.sqrt(1 + s[:k]**2)), s), 'post', length(pts)]
      end
      more += beams(lay, type, s)
      more += closed(inner, s) if s[:rt] > 0
      { solids: Shape.solids(inner), more: more.reject { |m| m[1].empty? }, steps: inner }
    end

    # One side of every step as a list of points, climbing from the front of the step to that of the next.
    def along(lay, side, rise)
      lay['shape'].each_with_index.map { |t, i| Shape.slide(side == 'left' ? t[:left].reverse : t[:right], (i + 1) * rise, (i + 2) * rise) }
    end

    def joined(line, up) line.each_with_object([]) { |p, o| o << p[0, 2] + [p[2] + up] if o.empty? || Shape.dist(p, o[-1]) > 1 } end
    def length(pts) pts.each_cons(2).map { |a, b| Math.sqrt(3.times.map { |k| (b[k] - a[k])**2 }.inject(:+)) }.inject(0.0, :+) end

    # Flat faces, cut off at the floors.
    def trimmed(faces, s)
      faces = faces.flat_map { |f| flat?(f) ? [f] : [f.first(3), [f[0], f[2], f[3]]] }
      faces = Assembled.above(faces, s[:foot])
      turned = lambda { |list| list.map { |f| f.reverse.map { |p| [p[0], p[1], -p[2]] } } }
      faces = turned[Assembled.above(turned[faces], -s[:top])] if s[:top] && faces.any?
      Assembled.weld(faces)
    end

    # Carriages and middle beams: under the steps, with a wedge below every step to carry it.
    def beams(lay, type, s)
      spec = lay['spec']
      wide = Wind.width(spec, type)
      inner = spec['wind']['way'] == 'right' ? 'right' : 'left'
      most = [wide / 2 - s[:wide], 0.0].max
      list = %w[left right].select { |k| type["sup_#{k}"] == 'carriage' && !(lay['column'] && k == inner) }.map do |k|
        ["#{k.capitalize} carriage", k, [type["sup_in_#{k}"], most].min + s[:wide] / 2]
      end
      m = type['sup_mid'].to_i
      m.times do |c|
        x = wide * (c + 1.0) / (m + 1)
        list << ["Middle support #{c + 1}", x <= wide / 2 ? 'left' : 'right', [x, wide - x].min]
      end
      list.flat_map do |name, side, inset|
        cut = side == 'left' ? [inset, 0.0] : [0.0, inset]
        steps = along(Shape.layout(Wind.inside(spec, type, *cut), type), side, lay['riser'])
        pts = joined(steps.flatten(1), -s[:r] - s[:tt])
        beam = [name, trimmed(upright(pts, s[:out], Math.sqrt(1 + s[:k]**2)), s), 'post', length(pts)]
        [beam] + steps.each_with_index.map { |line, i| ["#{name} bracket #{i + 1}", wedge(line, (i + 1) * s[:r] - s[:tt], s), 'post', nil] }
      end
    end

    # What fills the room between a beam and the step above it, down to where only a sliver is left.
    def wedge(line, top, s)
      line = joined(line, -s[:r] - s[:tt])
      return [] if line.length < 2
      stop = top - 4.0
      line = line.each_cons(2).flat_map do |a, b|
        next [] if a[2] >= stop
        b = 3.times.map { |k| a[k] + (b[k] - a[k]) * (stop - a[2]) / (b[2] - a[2]) } if b[2] > stop
        [a, b]
      end
      line = joined(line, 0.0)
      return [] if line.length < 2
      w = s[:wide] / 2
      flat = line.map { |p| p[0, 2] }
      way = flat.each_cons(2).map { |a, b| v = Kernel.sub(b, a); n = Math.hypot(*v); [v[0] / n, v[1] / n] }
      rings = line.each_index.map do |i|
        a, b = Kernel.left(way[[i - 1, 0].max]), Kernel.left(way[[i, way.length - 1].min])
        c = [1 + Kernel.dot(a, b), 0.2].max
        n = [(a[0] + b[0]) / c, (a[1] + b[1]) / c]
        [[w, line[i][2]], [-w, line[i][2]], [-w, top], [w, top]].map { |x, z| Kernel.add(flat[i], n, x) + [z] }
      end
      faces = rings.each_cons(2).flat_map { |a, b| 4.times.map { |j| k = (j + 1) % 4; [a[j], b[j], b[k], a[k]] } }
      trimmed(Assembled.outward(faces << rings[0].dup << rings[-1].reverse), s.merge(top: nil, foot: Assembled::FLOOR))
    end

    # Every piece to order, for a winding stair or loose steps: [name, length, width or depth, thickness, count].
    # A step that is not a rectangle counts with the size of the board it is cut from.
    def cut_list(lay, type, prof = nil)
      built = lay['wound'] && Kernel.built?(type)
      made = built ? wound(lay, type, prof) : { more: [], steps: lay }
      s = built ? Assembled.sizes(lay, type, prof) : nil
      rows = made[:steps]['shape'].map do |t|
        a, b = t[:in][0], t[:in][-1]
        v = Kernel.sub(b, a)
        n = Math.hypot(*v)
        d = [v[0] / n, v[1] / n]
        all = (t[:in] + t[:out] + t[:left] + t[:right]).map { |p| w = Kernel.sub(p, a); [Kernel.dot(w, d), Kernel.cross(d, w)] }
        long, deep = all.transpose.map { |c| c.max - c.min }
        [all.length > 0 && (long * deep - Shape.area(t[:in] + t[:right].drop(1) + t[:out].drop(1) + t[:left].drop(1)).abs) > long * deep * 0.02 ? 'Tread, cut to shape' : 'Tread', long.round, deep.round, (t[:top][0] - t[:low][0]).round(1)]
      end
      more = made[:more].map do |name, faces, _, long|
        next [name, long.round, s[:high].round(1), s[:wide].round(1)] if long
        size = faces.flatten(1).transpose.map { |c| c.max - c.min }
        name =~ /\ARiser/ ? ['Riser', Math.hypot(size[0], size[1]).round, size[2].round(1), s[:rt].round(1)] : ['Bracket', Math.hypot(size[0], size[1]).round, size[2].round(1), s[:wide].round(1)]
      end
      c = lay['column']
      more << ['Post in the middle', c['h'].round, (c['r'] * 2).round(1), (c['r'] * 2).round(1)] if c
      (rows + more).group_by { |r| r }.map { |r, l| r + [l.length] }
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
        a, b = e.faces.map(&:normal)
        turn = a.angle_between(b)
        # Underneath, and on a ramp that turns, the lines across are hidden however much it turns there. Where it
        # goes over into something level, the line is real.
        if a.z * b.z > 0.0025 && [a, b].all? { |n| n.z.abs > 0.05 && n.z.abs < 0.9999 }
          e.soft = e.smooth = true
        elsif turn < 0.42 then e.soft = e.smooth = true
        end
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
    # closed: the sides with a stringer, where no nosing goes round.
    def trims(lay, type, nosing, closed = [])
      out = []
      list = lay['shape']
      if nosing && !lay['ramp']
        sec = Profile.placed(nosing, type['np_anchor'], type['np_x'], type['np_y'])
        round = %w[left right].map { |k| type["nos_#{k}"] && !closed.include?(k) }
        list.each_with_index do |s, i|
          front = s[:in]
          line = front
          line = s[:left][0..-2] + line if round[0] && !s[:land]
          line += s[:right].drop(1) if round[1] && !s[:land]
          put = lambda { |l| swept("Nosing #{i + 1}", l.map { |p| p[0, 2] + [s[:top][0]] }, sec, 'mat_nosing') }
          # Where it can not go round, as at a very narrow end, it stays along the front.
          got = line.equal?(front) ? [] : put[line]
          out.concat(got.empty? ? put[front] : got)
        end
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
