module JNRStair
  # Where people walk on a stair or ramp, piece by piece, and what follows from it: the headroom, the opening it needs
  # in a floor, and how much material is in it. In mm, in the stair's own axes, with no SketchUp calls.
  module Treads
    PIECE = 500.0 # a ramp is looked at in pieces of about this length
    INSET = 60.0  # how far from its edges a step is measured, so that the nosing above does not count

    module_function

    # => [{ poly:, z: [height at its start, height at its end], d: way up, name: }, ...], from below
    def list(lay)
      return shaped(lay) if lay['shape']
      g = lay['going']
      lay = Kernel.whole(lay)
      out = []
      lay['runs'].each_with_index do |q, i|
        if lay['ramp']
          n = [(q['len'] / PIECE).ceil, 1].max
          n.times { |j| out << { poly: strip(q, q['len'] * j / n, q['len'] * (j + 1) / n), z: [j, j + 1].map { |k| q['z0'] + (q['z1'] - q['z0']) * k / n }, d: q['d'], name: "ramp #{i + 1}" } } if q['len'] > 1
        else
          (q['n'] - 1).times { |j| out << { poly: strip(q, j * g, (j + 1) * g), z: [q['z0'] + (j + 1) * lay['riser']] * 2, d: q['d'], name: "step #{q['first'] + j + 1}" } }
        end
        l = lay['landings'][i]
        out << { poly: Flat.area(l['poly']) < 0 ? l['poly'].reverse : l['poly'], z: [l['z']] * 2, d: q['d'], name: l['last'] ? 'the last step' : "landing #{i + 1}" } if l
      end
      out
    end

    def shaped(lay)
      lay['shape'].each_with_index.map do |s, i|
        ring = (s[:in] + s[:right][1..-1] + s[:out][1..-1] + s[:left][1..-1])[0..-2].map { |p| p[0, 2] }
        ring = ring.each_with_index.reject { |p, k| Shape.dist(p, ring[k - 1]) < 0.01 }.map(&:first)
        ring = ring.reverse if Flat.area(ring) < 0
        a, b = [s[:in], s[:out]].map { |c| Shape.half_way(c) }
        v = Kernel.sub(b, a)
        n = [Math.hypot(*v), 1e-9].max
        { poly: ring, z: s[:top], d: v.map { |x| x / n }, name: "#{lay['ramp'] ? 'part' : s[:land] ? 'landing at step' : 'step'} #{i + 1}" }
      end
    end

    def strip(q, a, b)
      l = Kernel.left(q['d'])
      [[a, -1], [b, -1], [b, 1], [a, 1]].map { |u, k| Kernel.add(Kernel.add(q['s'], q['d'], u), l, k * q['w'] / 2) }
    end

    def centre(poly)
      a = Flat.area(poly)
      return poly.transpose.map { |c| c.inject(:+) / c.length } if a.abs < 1
      s = poly.each_index.map { |i| p, q = poly[i - 1], poly[i]; k = Kernel.cross(p, q); [(p[0] + q[0]) * k, (p[1] + q[1]) * k] }
      s.transpose.map { |c| c.inject(:+) / 6 / a }
    end

    # The height of a piece at some point. Only a ramp has two heights.
    def height(t, p)
      return t[:z][0] if (t[:z][1] - t[:z][0]).abs < 0.01
      u = t[:poly].map { |q| Kernel.dot(q, t[:d]) }
      x = (Kernel.dot(p, t[:d]) - u.min) / [u.max - u.min, 1e-6].max
      t[:z][0] + (t[:z][1] - t[:z][0]) * [[x, 0.0].max, 1.0].min
    end

    # Where to look up from: the middle, and near every corner. => [[x, y, z], ...]
    def spots(t)
      c = centre(t[:poly])
      list = Flat.inside?(c, t[:poly]) ? [c] : []
      t[:poly].each do |p|
        v = Kernel.sub(c, p)
        n = Math.hypot(*v)
        q = n < INSET * 1.6 ? nil : Kernel.add(p, v, INSET * 1.5 / n)
        list << q if q && Flat.inside?(q, t[:poly])
      end
      list = [c] if list.empty?
      list.map { |p| [p[0], p[1], height(t, p)] }
    end

    # The hole a floor needs, so that nobody hits their head: over every piece from which its underside is too close.
    # under, top: the underside and the top of that floor. side: room to add on both sides.
    def opening(lay, under, top, head, side = 0.0)
      pieces = list(lay).select { |t| z = t[:z].max; z > under - head + 0.5 && t[:z].min < top - 0.5 }
      return [] if pieces.empty?
      wide = pieces.map { |t| t[:poly] }
      wide += pieces.flat_map { |t| l = Kernel.left(t[:d]); [1, -1].map { |k| hull_of(t[:poly], l, k * side) } } if side > 0.1
      wide += strips(pieces)
      # Never larger than it has to be, but without a hole in the middle: nothing would hold that part of the floor.
      Flat.outline(wide).select { |p| Flat.area(p) > 0 }
    end

    STRIP = 400.0 # a piece of floor narrower than this, between two runs, is not worth keeping

    # The narrow places between parts that lie side by side.
    def strips(pieces)
      pieces.combination(2).map do |a, b|
        next if Kernel.cross(a[:d], b[:d]).abs > 0.01
        l = Kernel.left(a[:d])
        us, vs = [a[:d], l].map { |w| [a, b].map { |t| t[:poly].map { |p| Kernel.dot(p, w) }.minmax } }
        u0, u1 = us.map(&:first).max, us.map(&:last).min
        v0, v1 = vs.map(&:last).min, vs.map(&:first).max
        next if u1 - u0 < 1 || v1 - v0 < 0.5 || v1 - v0 > STRIP
        [[u0, v0], [u1, v0], [u1, v1], [u0, v1]].map { |u, v| Kernel.add([a[:d][0] * u, a[:d][1] * u], l, v) }
      end.compact
    end

    def hull_of(poly, l, k) Kernel.hull(poly + poly.map { |p| Kernel.add(p, l, k) }) end

    # ---------- what is in it ----------

    # Concrete in m3, formwork in m2 and the number of steps. Nil for a stair of steel or wood.
    def amounts(lay, type)
      return nil if Kernel.built?(type)
      return shaped_amounts(lay) if lay['shape']
      w = Kernel.whole(lay)
      body = form = 0.0
      w['runs'].each_with_index do |q, i|
        next unless (p = Kernel.profile(w, i, type))
        a = Flat.area(p).abs
        body += a * q['w']
        # Risers, both sides, and the underside where it does not lie on the ground.
        form += 2 * a + (lay['ramp'] ? 0 : q['n'] * lay['riser'] * q['w'])
        p.each_index { |k| b, c = p[k - 1], p[k]; form += Math.hypot(*Kernel.sub(c, b)) * q['w'] if below?(p, b, c) && [b[1], c[1]].max > w['zb'] + 1 && (c[0] - b[0]).abs > 1 }
      end
      w['landings'].each_with_index do |l, i|
        poly = Kernel.landing_plan(w, i, type)
        a = Flat.area(poly).abs
        body += a * l['t']
        form += a if l['z'] - l['t'] > w['zb'] + 1
        form += poly.each_index.map { |k| Math.hypot(*Kernel.sub(poly[k], poly[k - 1])) }.inject(:+) * l['t']
      end
      if (f = w['first'])
        a = Flat.area(f['poly']).abs
        body += a * f['t']
      end
      { 'concrete' => body / 1e9, 'form' => form / 1e6 }
    end

    # Whether the body lies above this side of a profile.
    def below?(p, b, c)
      m = [(b[0] + c[0]) / 2, (b[1] + c[1]) / 2]
      Flat.inside?([m[0], m[1] + 0.5], p) && !Flat.inside?([m[0], m[1] - 0.5], p)
    end

    def shaped_amounts(lay)
      faces = Shape.solids(lay).flat_map { |s| s[1] }
      v = down = 0.0
      faces.each do |f|
        (1..f.length - 2).each do |k|
          a, b, c = f[0], f[k], f[k + 1]
          n = [(b[1] - a[1]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[1] - a[1]), (b[2] - a[2]) * (c[0] - a[0]) - (b[0] - a[0]) * (c[2] - a[2]), (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])]
          v += (a[0] * n[0] + a[1] * n[1] + a[2] * n[2]) / 6
          size = Math.sqrt(n.map { |x| x * x }.inject(:+)) / 2
          next if size < 1e-6 || n[2] / size / 2 > 0.7 # the top needs none
          down += size unless [a, b, c].all? { |q| q[2] <= lay['zb'] + 1 }
        end
      end
      { 'concrete' => v.abs / 1e9, 'form' => down / 1e6 }
    end
  end
end
