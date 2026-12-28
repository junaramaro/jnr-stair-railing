module JNRStair
  # Ground edges under the slab and kerbs on top of it. Each one is a closed solid:
  # a cross-section carried along an edge, in millimetres. No SketchUp calls here.
  # A cross-section is a list of [inset from the edge, depth below the line it follows].
  module Edges
    SHARE = 0.45 # no edge takes more than this part of a run or its width

    module_function

    def any?(type)
      ground?(type) || kerb?(type)
    end

    def ground?(type) %w[thick flat].include?(type['under']) && Kernel::ENDS.any? { |k| type[k] } end
    def kerb?(type) Kernel.ramp?(type) && (type['kerb_left'] || type['kerb_right']) end

    # shape: outline of a drawn profile, front to the outside, or nil for the typed sizes.
    def section(type, shape = nil)
      if shape
        w = shape.map(&:first).max
        h = shape.map(&:last).max
        return shape.map { |x, y| [(w - x).to_f, (h - y).to_f] }
      end
      w, d, s = %w[ge_w ge_d ge_s].map { |k| type[k] }
      [[0.0, 0.0], [0.0, d], [w, d]] + [[w + s, 0.0]]
    end

    # How much narrower the edges must be here, 1.0 when they fit as they are.
    def fit(lay, type, shape = nil)
      return 1.0 unless ground?(type) && lay['shape'].nil?
      room = [lay['runs'].map { |q| q['w'] }.min || lay['width']]
      room << lay['depth'] if lay['landings'].any?
      runs = lay['runs'].reject { |q| q['end'] }
      body = runs.select { |q| q['len'] > 0.01 }
      room << lay['runs'].first['len'] if type['ge_bottom'] && lay['runs'].first && lay['runs'].first['len'] > 0.01
      room << runs.last['len'] if type['ge_top'] && body.include?(runs.last)
      # The last step can be shorter than a landing.
      lay['landings'].each { |l| room << l['depth'] / SHARE * 0.9 if l['last'] && (type['ge_left'] || type['ge_right']) }
      [room.min * SHARE / section(type, shape).map(&:first).max, 1.0].min
    end

    # => [[name, rings], ...]
    def solids(lay, type, shape = nil)
      return [] if lay['shape'] # its trims are made in ShapeBuild
      out = []
      if ground?(type)
        k = fit(lay, type, shape)
        sec = section(type, shape).map { |x, y| [x * k, y] }
        lay['runs'].each_index { |i| out.concat(run_edges(lay, type, i, sec)) }
        lay['landings'].each_with_index do |l, i|
          next if l['over']
          sides(type, 'ge').each { |s, word| add(out, "Ground edge landing #{i + 1} #{word}", landing(lay, i, s, sec, l['z'] - l['t'], reach(lay, type, i))) }
        end
      end
      if kerb?(type)
        w = [type['kerb_w'], (lay['runs'].map { |q| q['w'] }.min || lay['width']) * 0.4].min
        sec = [[0.0, 0.0], [0.0, -type['kerb_h']], [w, -type['kerb_h']], [w, 0.0]]
        sides(type, 'kerb').each do |s, word|
          lay['runs'].each_with_index do |q, i|
            rings = [[0.0, q['z0']], [q['len'], q['z1']]].map { |u, z| ring(lay, q, s, sec) { |_| [u, z] } }
            add(out, "Kerb run #{i + 1} #{word}", rings)
          end
          lay['landings'].each_with_index { |l, i| add(out, "Kerb landing #{i + 1} #{word}", landing(lay, i, s, sec, l['z'], 0.0)) }
        end
      end
      out
    end

    def add(out, name, rings) out << [name, rings] if rings end

    def sides(type, key)
      [[1, 'left'], [-1, 'right']].select { |_, word| type["#{key}_#{word}"] }
    end

    def ring(lay, q, s, sec)
      l = Kernel.left(q['d'])
      sec.map do |x, y|
        u, z = yield(y)
        Kernel.add(Kernel.add(q['s'], q['d'], u), l, s * (q['w'] / 2 - x)) + [z - y]
      end
    end

    # The bottom of a run's outline from u0 on, as [[u, z], ...]
    def underside(pts, u0)
      us = pts.map { |p| p[0] }.select { |u| u > u0 + 0.01 }.sort
      us = us.each_with_object([u0]) { |u, o| o << u if u - o[-1] > 0.01 }
      low = lambda do |u, a, b|
        pts.each_with_index.map do |p, i|
          o = pts[i - 1]
          next if (p[0] - o[0]).abs < 1e-6 || u < [p[0], o[0]].min || u > [p[0], o[0]].max
          line = lambda { |v| o[1] + (p[1] - o[1]) * (v - o[0]) / (p[0] - o[0]) }
          [line.call(u), line.call(a), line.call(b)]
        end.compact.min_by(&:first)
      end
      out = []
      us.each_cons(2) do |a, b|
        hit = low.call((a + b) / 2, a, b)
        break if hit.nil?
        if out.empty? then out << [a, hit[1]]
        elsif (out[-1][1] - hit[1]).abs > 0.5 then break
        end
        # Two pieces in one line become one.
        if out.length > 1 && (slope(out[-2], out[-1]) - (hit[2] - hit[1]) / (b - a)).abs < 1e-6 then out[-1] = [b, hit[2]]
        else out << [b, hit[2]]
        end
      end
      out
    end

    def slope(a, b) (b[1] - a[1]) / (b[0] - a[0]) end

    # How far a run's slab carries on under the landing above it.
    def reach(lay, type, i)
      q = lay['runs'][i]
      pts = Kernel.profile(lay, i, type)
      return 0.0 if pts.nil? || q['under'] == 'flat'
      r = pts.map(&:first).max - q['len']
      r > 0.5 ? r : 0.0
    end

    def run_edges(lay, type, i, sec)
      q = lay['runs'][i]
      return [] if q['len'] < 0.01 || q['over']
      first = i.zero?
      last = i == lay['runs'].count { |r| !r['end'] } - 1
      line = underside(Kernel.profile(lay, i, type), first && !lay['ramp'] ? type['nosing'] : 0.0)
      return [] if line.length < 2
      a = sec.select { |_, y| y < 1.0 }.map(&:first).max # where the edge meets the slab
      d = sec.map(&:last).max
      b = sec.select { |_, y| y > d - 1.0 }.map(&:first).max # inner side of its foot
      wide = sec.map(&:first).max
      out = []
      from = to = nil
      u0, z0 = line.first
      u1, z1 = line.last
      if first && type['ge_bottom'] && line[1][0] - u0 > wide + 1
        m = slope(line[0], line[1])
        rings = [1, -1].map { |s| end_ring(lay, q, s, sec) { |x, y| [u0 + x, y < 1e-6 ? z0 + m * x : z0 - y] } }
        out << ['Ground edge bottom', rings]
        from = lambda { |y| u = u0 + a + (b - a) * [y / (d + m * b), 1.0].min; [u, z0 + m * (u - u0)] }
      end
      if last && type['ge_top'] && u1 - line[-2][0] > wide + 1
        m = slope(line[-2], line[-1])
        low = z1 - m * wide
        rings = [1, -1].map { |s| end_ring(lay, q, s, sec) { |x, y| [u1 - x, y < 1e-6 ? z1 - m * x : low - y] } }
        out << ['Ground edge top', rings]
        to = lambda { |y| t = [[(y + m * (wide - a)) / (d + m * (a - b)), 0.0].max, 1.0].min; t = y / (d + m * (a - b)) if (wide - a).abs < 1e-6; u = u1 - a + (a - b) * t; [u, z1 - m * (u1 - u)] }
      end
      sides(type, 'ge').each do |s, word|
        stops = line.map { |p| lambda { |_| p } }
        stops[0] = from if from
        stops[-1] = to if to
        out << ["Ground edge run #{i + 1} #{word}", stops.map { |f| ring(lay, q, s, sec) { |y| f.call(y) } }]
      end
      out
    end

    def end_ring(lay, q, s, sec)
      l = Kernel.left(q['d'])
      sec.map do |x, y|
        u, z = yield(x, y)
        Kernel.add(Kernel.add(q['s'], q['d'], u), l, s * q['w'] / 2) + [z]
      end
    end

    # Along the open side of a landing, from one run to the next, mitred at the corners.
    # skip: length already taken by the slab of the run below.
    def landing(lay, i, s, sec, z, skip)
      a, b = lay['runs'][i, 2]
      p1, r1 = [s, -s].map { |k| Kernel.add(a['e'], Kernel.left(a['d']), k * a['w'] / 2) }
      p2, r2 = [s, -s].map { |k| Kernel.add(b['s'], Kernel.left(b['d']), k * b['w'] / 2) }
      path = walk(lay['landings'][i]['poly'], p1, p2, [r1, r2])
      return nil if path.nil? || path.length < 2
      dirs = path.each_cons(2).map { |p, q| v = Kernel.sub(q, p); n = Math.hypot(*v); [v[0] / n, v[1] / n] }
      if skip > 0 && Kernel.dot(dirs[0], a['d']) > 0.999
        long = Math.hypot(*Kernel.sub(path[1], path[0]))
        return nil if long < skip + 1 && path.length == 2
        path[0] = Kernel.add(path[0], dirs[0], skip) if long > skip + sec.map(&:first).max + 1 || (path.length == 2 && long > skip + 1)
      end
      inward = dirs.map { |d| [d[1] * s, -d[0] * s] }
      mitre = path.each_index.map do |k|
        m, n = [inward[[k - 1, 0].max], inward[[k, inward.length - 1].min]]
        c = 1 + Kernel.dot(m, n)
        return nil if c < 0.05
        [(m[0] + n[0]) / c, (m[1] + n[1]) / c]
      end
      wide = sec.map(&:first).max
      k = 1.0
      # Short sides get a narrower edge instead of one that folds over itself.
      6.times do
        inner = path.each_with_index.map { |p, j| Kernel.add(p, mitre[j], wide * k) }
        break if inner.each_cons(2).each_with_index.all? { |(p, q), j| Kernel.dot(Kernel.sub(q, p), dirs[j]) > 1.0 }
        k *= 0.5
        return nil if k < 0.05
      end
      path.each_with_index.map { |p, j| sec.map { |x, y| Kernel.add(p, mitre[j], x * k) + [z - y] } }
    end

    # The part of an outline from a to b that does not pass the points in shun.
    def walk(poly, a, b, shun)
      return nil if near?(a, b)
      ring = poly.dup
      [a, b].each do |p|
        next if ring.any? { |q| near?(p, q) }
        j = ring.each_index.find { |k| on?(p, ring[k - 1], ring[k]) }
        return nil unless j
        ring.insert(j, p)
      end
      n = ring.length
      i, j = [a, b].map { |p| ring.index { |q| near?(p, q) } }
      ways = [1, -1].map { |step| list = [ring[i]]; k = i; (k = (k + step) % n; list << ring[k]) until k == j; list }
      clean = ways.find { |l| l.each_cons(2).none? { |p, q| shun.any? { |c| !near?(c, a) && !near?(c, b) && (near?(c, p) || near?(c, q) || on?(c, p, q)) } } }
      clean && straighten(clean)
    end

    def straighten(list)
      list.each_with_index.reject do |p, k|
        next false if k.zero? || k == list.length - 1
        u = Kernel.sub(p, list[k - 1])
        v = Kernel.sub(list[k + 1], p)
        Kernel.cross(u, v).abs < 1e-3 * Math.hypot(*u) * Math.hypot(*v) && Kernel.dot(u, v) > 0
      end.map(&:first)
    end

    def near?(a, b) (a[0] - b[0]).abs < 0.5 && (a[1] - b[1]).abs < 0.5 end

    def on?(p, a, b)
      v = Kernel.sub(b, a)
      n = Math.hypot(*v)
      return false if n < 0.5
      t = Kernel.dot(Kernel.sub(p, a), v) / n
      t > -0.5 && t < n + 0.5 && (Kernel.cross(v, Kernel.sub(p, a)) / n).abs < 0.5
    end

    # Faces of the solid between the rings, all facing out.
    def faces(rings)
      n = rings[0].length
      list = rings.each_cons(2).flat_map { |a, b| (0...n).map { |j| k = (j + 1) % n; [a[j], b[j], b[k], a[k]] } }
      list = [rings[0], rings[-1].reverse] + list
      volume(list) < 0 ? list.map(&:reverse) : list
    end

    def volume(list)
      list.map do |f|
        (1..f.length - 2).map do |i|
          a, b, c = f[0], f[i], f[i + 1]
          a[0] * (b[1] * c[2] - b[2] * c[1]) - a[1] * (b[0] * c[2] - b[2] * c[0]) + a[2] * (b[0] * c[1] - b[1] * c[0])
        end.inject(0.0, :+)
      end.inject(0.0, :+) / 6
    end
  end
end
