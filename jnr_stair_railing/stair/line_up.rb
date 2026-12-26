module JNRStair
  # Lining up one edge of a run or landing with a wall, a line or a guide, like Align in Revit.
  # The maths is in Plan. This finds the edge and the reference under the cursor.
  module LineUp
    FLAT = 0.02 # a face or line steeper or flatter than this has no direction in plan

    module_function

    # Every edge that can be moved: { :kind, :i, :p, :m (outward), :a, :b (ends in model space), :name }
    def edges(lay, tr)
      out = []
      put = lambda do |h, a, b|
        out << h.merge(p: a[0, 2], a: Builder.pt(*a).transform(tr), b: Builder.pt(*b).transform(tr)) if Math.hypot(a[0] - b[0], a[1] - b[1]) > 1
      end
      half = lay['width'] / 2
      up = lay['ramp'] ? 0.0 : lay['riser']
      runs = lay['runs']
      runs.each_with_index do |q, i|
        l = Kernel.left(q['d'])
        at = lambda { |p, k, z| Kernel.add(p, l, k * half) + [z] }
        [1, -1].each { |k| put[{ kind: :run, i: i, m: l.map { |x| x * k }, name: 'side' }, at[q['s'], k, q['z0'] + up], at[q['e'], k, q['z1']]] }
        put[{ kind: :run, i: i, m: q['d'].map(&:-@), name: 'start' }, at[q['s'], 1, q['z0']], at[q['s'], -1, q['z0']]]
        put[{ kind: :run, i: i, m: q['d'], name: 'end' }, at[q['e'], 1, q['z1']], at[q['e'], -1, q['z1']]]
      end
      lay['landings'].each_with_index do |g, i|
        poly = g['poly']
        poly.each_with_index do |b, j|
          a = poly[j - 1]
          v = Kernel.sub(b, a)
          n = Math.hypot(*v)
          next if n < 1
          m = Kernel.left(v).map { |x| x / n }
          m = m.map(&:-@) if poly.map { |p| Kernel.dot(Kernel.sub(p, a), m) }.max > 1
          next if poly.map { |p| Kernel.dot(Kernel.sub(p, a), m) }.max > 1 # an inside edge
          # Where a run meets the landing, the edge is the run's.
          next if [[runs[i]['e'], runs[i]['d']], [runs[i + 1]['s'], runs[i + 1]['d']]].any? { |p, d| [a, b].all? { |c| Kernel.dot(Kernel.sub(c, p), d).abs < 1 } }
          put[{ kind: :landing, i: i, m: m, name: 'edge' }, a + [g['z']], b + [g['z']]]
        end
      end
      out
    end

    # How far a place on the screen is from a line in the model.
    def far(view, a, b, x, y)
      eye, way = view.camera.eye, view.camera.direction
      return 1e9 unless [a, b].all? { |p| (p - eye).dot(way) > 0 }
      s, t = [a, b].map { |p| c = view.screen_coords(p); [c.x.to_f, c.y.to_f] }
      v = Kernel.sub(t, s)
      n = Kernel.dot(v, v)
      k = n < 1e-9 ? 0 : [[Kernel.dot(Kernel.sub([x, y], s), v) / n, 0].max, 1].min
      Math.hypot(*Kernel.sub([x, y], Kernel.add(s, v, k)))
    end

    def nearest(view, list, x, y)
      best = list.map { |h| [far(view, h[:a], h[:b], x, y), h] }.min_by(&:first)
      best && best[0] < EditTool::CLOSE ? best[1] : nil
    end

    # What is under the cursor outside the stair => { :at, :dir (nil for a corner or an upright
    # line), :plane (faces only), :show }, a text that says why it is no use, or nil.
    def reference(view, ip, group, x, y)
      ip.pick(view, x, y)
      return guide(view, x, y) unless ip.valid? && (ip.edge || ip.face || ip.vertex)
      mine = ip.instance_path.to_a.any? { |e| e == group || (e.is_a?(Sketchup::Group) && e.get_attribute('JNR_Railing', 'spec')) }
      return guide(view, x, y) if mine
      t = ip.transformation
      if ip.edge
        a, b = [ip.edge.start, ip.edge.end].map { |v| v.position.transform(t) }
        line(a, b)
      elsif ip.face
        u, v = ip.face.normal.axes.first(2).map { |q| q.transform(t) }
        n = (u * v).normalize
        return 'That face is level. Click a wall, or a line.' if Math.hypot(n.x, n.y) < FLAT
        d = Math.hypot(n.x, n.y)
        { at: ip.position, dir: [-n.y / d, n.x / d], plane: n, show: nil }
      else { at: ip.position, dir: nil, show: nil }
      end
    end

    # True when a reference runs the same way as the edge, or is a corner.
    def along?(ref, edge)
      v = edge[:b] - edge[:a]
      ref[:dir].nil? || Kernel.cross(ref[:dir], [v.x.to_f, v.y.to_f]).abs < 0.002 * Math.hypot(v.x, v.y)
    end

    def guide(view, x, y)
      ph = view.pick_helper
      ph.do_pick(x, y)
      i = (0...ph.count).find { |k| ph.leaf_at(k).is_a?(Sketchup::ConstructionLine) }
      return unless i
      g, t = ph.leaf_at(i), ph.transformation_at(i)
      a = g.position.transform(t)
      line(a, a.offset(g.direction.transform(t), 1000 / 25.4))
    end

    def line(a, b)
      v = b - a
      n = v.length.to_f
      return if n < 1e-6
      d = Math.hypot(v.x, v.y)
      { at: a, dir: d / n < FLAT ? nil : [v.x / d, v.y / d], show: [a, b] }
    end

    # The reference in the stair's own plan, at the height of the edge: [place, direction or nil]
    def flatten(ref, edge, tr)
      at = ref[:at]
      if ref[:plane]
        n = ref[:plane]
        k = Math.hypot(n.x, n.y)
        s = -(edge[:a].z - at.z).to_f * n.z / (k * k)
        at = Geom::Point3d.new(at.x + n.x * s, at.y + n.y * s, edge[:a].z)
      end
      back = tr.inverse
      p = at.transform(back)
      d = ref[:dir] && Geom::Vector3d.new(ref[:dir][0], ref[:dir][1], 0).transform(back)
      [[p.x.to_f / MM, p.y.to_f / MM], d && [d.x.to_f, d.y.to_f]]
    end
  end
end
