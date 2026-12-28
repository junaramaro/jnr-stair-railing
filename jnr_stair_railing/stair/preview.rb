module JNRStair
  # Light geometry for the see-through stair: [triangles, line segments, tread labels]
  module Preview
    module_function

    # A stair made from faces: its solids, the tops outlined, and a number on every few steps.
    def shape(lay, tr)
      at = lambda { |p| Builder.pt(*p).transform(tr) }
      tris = Shape.solids(lay).flat_map do |_, faces, _|
        faces.flat_map do |f|
          up = f.map { |p| p[0, 2] }.uniq.length > 2 && Shape.area(f) > 1
          list = f.length > 4 && up ? Shape.ears(f.map(&:dup)) : (1..f.length - 2).map { |k| [f[0], f[k], f[k + 1]] }
          list.flatten(1).map(&at)
        end
      end
      lines = first(lay, at)
      labels = []
      n = lay['shape'].length
      lay['shape'].each_with_index do |s, i|
        top = Shape.heights(s, s[:top]).map(&at)
        top.each_with_index { |a, k| lines << top[k - 1] << a }
        low = s[:in].map { |p| at[p + [i.zero? ? s[:low][0] : s[:top][0] - s[:up]]] }
        lines << low[0] << top[0] unless low[0] == top[0]
        labels << [at[Shape.mid(s[:from], s[:to]) + [(s[:top][0] + s[:top][1]) / 2]], s[:land] ? 'landing' : (i + 1).to_s] if n < 40 || s[:land] || (i % 5).zero? || i == n - 1
      end
      [tris, lines, labels]
    end

    # The step at the lower floor, as lines.
    def first(lay, at)
      return [] unless lay['first']
      l = lay['first']
      [0.0, -l['t']].flat_map { |z| p = l['poly'].map { |c| at[c + [z]] }; p.each_index.flat_map { |i| [p[i - 1], p[i]] } }
    end

    def parts(lay, type, tr, range)
      tris = []
      fan = lambda { |*p| (1..p.length - 2).each { |k| tris << p[0] << p[k] << p[k + 1] } }
      lines = []
      labels = []
      put = lambda { |a, z| Builder.pt(a[0], a[1], z).transform(tr) }
      loop_lines = lambda { |p| p.each_with_index { |a, i| lines << p[i - 1] << a } }
      return shape(lay, tr) if lay['shape']
      lines.concat(first(lay, lambda { |p| put[p, p[2]] }))
      n = lay['runs'].length
      lay = Kernel.whole(lay)
      range = range.first..range.max + 1 if lay['runs'].length > n && range.max == n - 1
      range.each do |i|
        q = lay['runs'][i]
        next unless q
        w = q['w']
        if i > 0
          ld = lay['landings'][i - 1]
          up = ld['poly'].map { |a| put[a, ld['z']] }
          dn = ld['poly'].map { |a| put[a, ld['z'] - ld['t']] }
          fan[*up]
          up.each_index { |k| fan[up[k - 1], up[k], dn[k], dn[k - 1]] }
          loop_lines[up]
          loop_lines[dn]
        end
        r = lay['riser']
        g = lay['going']
        built = Kernel.built?(type)
        deep = built ? Assembled.hang(lay, type) - r : type['waist'] * 1.2
        prof = Kernel.profile(lay, i, built ? type.merge('waist' => [deep / Math.sqrt(1 + (r / g)**2), 50.0].max) : type)
        [1, -1].each { |s| loop_lines[prof.map { |u, z| put[Builder.side(q, u, s, w), z] }] } if prof
        if lay['ramp']
          a, b = [0, q['len']].map { |u| [1, -1].map { |s| Builder.side(q, u, s, w) } }
          fan[put[a[0], q['z0']], put[a[1], q['z0']], put[b[1], q['z1']], put[b[0], q['z1']]]
          lines << put[a[0], q['z0']] << put[a[1], q['z0']] << put[b[0], q['z1']] << put[b[1], q['z1']]
          next
        end
        q['n'].times do |k|
          z = q['z0'] + k * r
          a = [1, -1].map { |s| Builder.side(q, k * g, s, w) }
          fan[put[a[0], z], put[a[1], z], put[a[1], z + r], put[a[0], z + r]]
          lines << put[a[0], z + r] << put[a[1], z + r]
          c = Builder.side(q, k * g, 0, w)
          labels << [put[c, z + r], (q['first'] + k + 1).to_s] if k.zero? || k == q['n'] - 1
          next if k == q['n'] - 1
          b = [1, -1].map { |s| Builder.side(q, (k + 1) * g, s, w) }
          fan[put[a[0], z + r], put[a[1], z + r], put[b[1], z + r], put[b[0], z + r]]
          next unless prof
          low = [k * g, (k + 1) * g].map { |u| [z - deep + (u - k * g) / g * r, q['first'].zero? ? 0 : -1e9].max }
          2.times { |s| fan[put[a[s], z + r], put[b[s], z + r], put[b[s], low[1]], put[a[s], low[0]]] }
        end
      end
      [tris, lines, labels]
    end
  end
end
