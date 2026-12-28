module JNRStair
  # Outlines in plan, put together from other outlines. In mm, with no SketchUp calls.
  module Flat
    NEAR = 0.05 # points closer than this are one point
    SIDE = 0.3  # how far beside a line one looks whether something is there

    module_function

    def area(p) p.each_index.map { |i| Kernel.cross(p[i - 1], p[i]) }.inject(0.0, :+) / 2 end

    def inside?(p, poly)
      hit = false
      poly.each_with_index do |b, i|
        a = poly[i - 1]
        next if (a[1] > p[1]) == (b[1] > p[1])
        hit = !hit if p[0] < (b[0] - a[0]) * (p[1] - a[1]) / (b[1] - a[1]) + a[0]
      end
      hit
    end

    # The border of the place where the block says yes, made of parts of the edges of these outlines.
    # => [[a, b], ...], each with the inside on its left.
    # Lines that run very close to each other can be read in two ways. Then it is done again, a little finer or coarser.
    def border(polys, &test)
      [[NEAR, SIDE], [0.01, 0.05], [0.2, 1.0], [0.002, 0.01], [0.5, 2.0]].each do |near, side|
        out = pieces(polys, near, side, &test)
        ends = Hash.new(0)
        out.each { |a, b| ends[a.object_id] += 1; ends[b.object_id] -= 1 }
        return out if ends.values.all?(&:zero?)
      end
      pieces(polys, NEAR, SIDE, &test)
    end

    def pieces(polys, near, side)
      known = Hash.new { |h, k| h[k] = [] }
      snap = lambda do |p|
        k = p.map { |v| (v / near).round }
        one = [-1, 0, 1].product([-1, 0, 1]).flat_map { |x, y| known.fetch([k[0] + x, k[1] + y], []) }.find { |q| Math.hypot(q[0] - p[0], q[1] - p[1]) < near }
        one || (known[k] << p; p)
      end
      edges = polys.flat_map { |p| p.each_index.map { |i| [snap[p[i - 1]], snap[p[i]]] } }.reject { |a, b| a.equal?(b) }.uniq { |e| e.map(&:object_id).sort }
      edges.each_with_index { |(a, b), i| v = Kernel.sub(b, a); n = Math.hypot(*v); edges.each_with_index { |(c, d), j| (t = cut(a, v, n, c, d)) && snap[Kernel.add(a, v, t / n)] if j > i } }
      # Every line is divided at every point on it, so that all of them see the same points.
      dots = known.values.flatten(1)
      seen = {}
      edges.flat_map do |a, b|
        v = Kernel.sub(b, a)
        n = Math.hypot(*v)
        at = [[0.0, a], [n, b]] + dots.map { |q| w = Kernel.sub(q, a); t = Kernel.dot(v, w) / n; [t, q] if t > 0 && t < n && (Kernel.cross(v, w) / n).abs < near && !q.equal?(a) && !q.equal?(b) }.compact
        at.sort_by(&:first).map(&:last).each_cons(2).map do |p, q|
          next if p.equal?(q) || seen[k = [p.object_id, q.object_id].sort]
          seen[k] = true
          m = [(p[0] + q[0]) / 2, (p[1] + q[1]) / 2]
          l = [-v[1] / n * side, v[0] / n * side]
          left, right = yield(Kernel.add(m, l)), yield(Kernel.sub(m, l))
          left == right ? nil : left ? [p, q] : [q, p]
        end.compact
      end
    end

    # How far along a line another one crosses it.
    def cut(a, v, n, c, d)
      x, y = [c, d].map { |p| Kernel.cross(v, Kernel.sub(p, a)) / n }
      return if (x > 0) == (y > 0) || (x - y).abs < 1e-9
      t = Kernel.dot(v, Kernel.sub(Kernel.add(c, Kernel.sub(d, c), x / (x - y)), a)) / n
      t if t > 0 && t < n
    end

    # Closed lines from those pieces. The outside goes round to the left, a hole to the right.
    def loops(pieces)
      from = Hash.new { |h, k| h[k] = [] }
      pieces.each { |e| from[e[0].object_id] << e }
      out = []
      until (list = from.values.find(&:any?)).nil?
        e = list.shift
        ring = [e]
        until ring[-1][1].equal?(ring[0][0])
          v = Kernel.sub(ring[-1][1], ring[-1][0])
          open = from[ring[-1][1].object_id]
          return out if open.empty?
          # Where lines touch in a point, the sharpest turn to the left keeps two places apart.
          nxt = open.max_by { |_, q| w = Kernel.sub(q, ring[-1][1]); Math.atan2(Kernel.cross(v, w), Kernel.dot(v, w)) }
          open.delete_at(open.index { |x| x.equal?(nxt) })
          ring << nxt
        end
        out << ring
      end
      out
    end

    # The outline of all of these together. Without tiny ones.
    def outline(polys, least = 100.0)
      loops(border(polys) { |p| polys.any? { |q| inside?(p, q) } }).map { |l| straight(l.map(&:first)) }.select { |p| p.length > 2 && area(p).abs > least }
    end

    # What two sets of outlines have in common.
    def common(a, b, least = 100.0)
      loops(border(a + b) { |p| a.any? { |q| inside?(p, q) } && b.any? { |q| inside?(p, q) } }).map { |l| straight(l.map(&:first)) }.select { |p| p.length > 2 && area(p).abs > least }
    end

    # The outlines of the place where the block says yes, with every point where one of these lines meets another.
    def where(polys, least = 100.0, &test)
      loops(border(polys, &test)).map { |l| l.map(&:first) }.select { |p| p.length > 2 && area(p).abs > least }
    end

    # Whether a point lies on the line of an outline.
    def on_line?(p, poly, near = 0.5)
      poly.each_index.any? do |i|
        a, b = poly[i - 1], poly[i]
        v = Kernel.sub(b, a)
        n = Math.hypot(*v)
        next false if n < 1e-6
        t = Kernel.dot(v, Kernel.sub(p, a)) / n
        t > -near && t < n + near && (Kernel.cross(v, Kernel.sub(p, a)) / n).abs < near
      end
    end

    # Without points in the middle of a straight part.
    def straight(p)
      p = p.dup
      loop do
        i = p.each_index.find { |k| a, b, c = p[k - 1], p[k], p[(k + 1) % p.length]; v, w = Kernel.sub(b, a), Kernel.sub(c, b); Kernel.dot(v, w) > 0 && Kernel.cross(v, w).abs < 0.02 * [Math.hypot(*v), Math.hypot(*w), 1.0].max }
        return p if i.nil? || p.length < 4
        p.delete_at(i)
      end
    end
  end
end
