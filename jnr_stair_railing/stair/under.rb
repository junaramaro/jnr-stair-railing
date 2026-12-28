module JNRStair
  # Walls that close the space under a stair or ramp: where they go, how high they are, and where a door fits.
  # In mm, in the stair's own axes, with no SketchUp calls.
  module Under
    SAME = 40.0  # undersides that differ less than this need no wall in between
    LOW = 60.0   # no wall under what is lower than this
    BEND = 25.0  # degrees. What bends less than this is one side
    SHARP = 140.0 # degrees. Walls that come back more sharply than this are not cut to fit each other
    START = { 't' => 100.0, 'door' => true, 'dw' => 800.0, 'dh' => 2000.0 }.freeze
    LIMITS = { 't' => [10, 400], 'dw' => [400, 3000], 'dh' => [500, 4000] }.freeze

    module_function

    def clean(h)
      h = {} unless h.is_a?(Hash)
      out = START.map { |k, v| x = LIMITS[k] ? (Float(h[k]) rescue v) : h.key?(k) ? h[k] == true : v; [k, LIMITS[k] ? [[x, LIMITS[k][0]].max, LIMITS[k][1]].min.to_f : x] }.to_h
      out.merge('off' => (h['off'].is_a?(Array) ? h['off'] : []).map(&:to_s).uniq, 'at' => h['at'] && h['at'].to_s)
    end

    # The thickness a stair of steel or wood has from below, so that it can be treated as a slab.
    def bodied(lay, type)
      return type unless Kernel.built?(type) && lay['shape'].nil?
      deep = Assembled.hang(lay, type) - lay['riser']
      type.merge('waist' => [deep / Math.sqrt(1 + (lay['riser'] / lay['going'])**2), 20.0].max, 'under' => 'cut')
    end

    # Every part, as { poly:, low: how high its underside is at a point, key:, marks: points where that changes }
    def parts(lay, type)
      return shaped(lay) if lay['shape']
      type = bodied(lay, type)
      lay = Kernel.whole(lay)
      built = Kernel.built?(type) ? Assembled.under_landing(type) : 0.0
      out = []
      lay['runs'].each_with_index do |q, i|
        q = q.merge('under' => 'cut') if Kernel.built?(type)
        if (pts = Kernel.profile(lay, i, type))
          us = pts.map(&:first)
          far = [us.max, q['len']].max
          at = lambda { |p| Kernel.dot(Kernel.sub(p, q['s']), q['d']) }
          front = i.zero? ? (pts.select { |_, z| z < 0.5 }.map(&:first).min || 0.0) + 0.02 : -1e9 # the first riser leans over the floor
          low = lambda { |p| lowest(pts, [at[p], front].max) }
          marks = pts.select { |u, z| z < lowest(pts, u - 0.1) + 1 || z < lowest(pts, u + 0.1) + 1 }.map(&:first).uniq.map { |u| [q['s'], q['d'], u] }
          out << { poly: Treads.strip(q, 0.0, q['len']), low: low, key: "r#{q['id']}", marks: marks }
          out << { poly: Treads.strip(q, q['len'], far), low: low, marks: marks, more: true } if far > q['len'] + 1
        end
        l = lay['landings'][i]
        next unless l
        z = l['z'] - [l['t'], built].max
        poly = Flat.area(l['poly']) < 0 ? l['poly'].reverse : l['poly']
        out << { poly: poly, low: lambda { |_| z }, key: l['last'] ? 'last' : "l#{q['id']}", marks: [] }
      end
      out
    end

    # The underside of a side view at some place along it.
    def lowest(pts, u)
      u = [[u, pts.map(&:first).min + 0.01].max, pts.map(&:first).max - 0.01].min
      pts.each_with_index.map do |b, i|
        a = pts[i - 1]
        next if (a[0] > u) == (b[0] > u)
        a[1] + (b[1] - a[1]) * (u - a[0]) / (b[0] - a[0])
      end.compact.min || 0.0
    end

    def shaped(lay)
      Treads.shaped(lay).each_with_index.map do |t, i|
        s = lay['shape'][i]
        a, b = [s[:in], s[:out]].map { |c| [c[0][0, 2], c[-1][0, 2]] }
        off = lambda { |l, p| v = Kernel.sub(l[1], l[0]); n = Math.hypot(*v); n < 1 ? Shape.dist(l[0], p) : (Kernel.cross(v, Kernel.sub(p, l[0])) / n).abs }
        low = lambda { |p| x, y = off[a, p], off[b, p]; s[:low][0] + (s[:low][1] - s[:low][0]) * x / [x + y, 1e-6].max }
        { poly: t[:poly], low: low, key: "s#{i}", marks: [] }
      end
    end

    # The sides that are open, each a line of straight pieces with the stair on its left:
    # [{ key:, pieces: [{ a:, b:, za:, zb: }, ...] }, ...]
    def sides(lay, type)
      list = parts(lay, type)
      at = lambda { |p| list.select { |q| Flat.inside?(p, q[:poly]) }.map { |q| q[:low][p] }.min }
      open = list.reject { |q| q[:more] }.flat_map { |q| q[:poly].each_index.flat_map { |i| edge(list, at, q[:poly][i - 1], q[:poly][i], "#{q[:key]}.#{i}") } }
      twice = {}
      open = open.reject { |e| k = [e[:a], e[:b]].map { |p| p.map(&:round) }; twice[k] || (twice[k] = true) && false }
      chains(open).map { |c| { key: c[0][:key], pieces: c } }
    end

    # The parts of one edge that need a wall.
    def edge(list, at, a, b, key)
      v = Kernel.sub(b, a)
      n = Math.hypot(*v)
      return [] if n < 1
      d = v.map { |x| x / n }
      l = Kernel.left(d)
      cuts = [0.0, n]
      list.each do |q|
        q[:marks].each { |s, w, u| k = Kernel.dot(d, w); cuts << (u - Kernel.dot(Kernel.sub(a, s), w)) / k if k.abs > 0.01 }
        q[:poly].each_index do |i|
          c, e = q[:poly][i - 1], q[:poly][i]
          [c, e].each { |p| w = Kernel.sub(p, a); cuts << Kernel.dot(w, d) if Kernel.cross(d, w).abs < 3 }
          t = Flat.cut(a, v, n, c, e)
          cuts << t if t
        end
      end
      cuts = cuts.select { |t| t > -0.01 && t < n + 0.01 }.sort
      cuts = cuts.each_with_object([]) { |t, o| o << t if o.empty? || t - o[-1] > 0.5 }
      cuts[-1] = n if n - cuts[-1] < 0.6
      cuts.each_cons(2).flat_map do |s, e|
        eps = [0.4, (e - s) / 4].min
        look = lambda { |t, k| at[Kernel.add(Kernel.add(a, d, t), l, k)] }
        in0, in1 = look[s + eps, 0.1], look[e - eps, 0.1]
        next [] unless in0 && in1
        m0, m1 = look[(s + e) / 2, 2.0], look[(s + e) / 2, -2.0]
        next [] if m0.nil? || m1 && m1 > m0 - SAME
        k = (in1 - in0) / (e - s - 2 * eps)
        piece(a, d, s, e, in0 - k * eps, in1 + k * eps, key)
      end
    end

    # Cut off where it comes down to the floor.
    def piece(a, d, s, e, z0, z1, key)
      return [] if [z0, z1].max < LOW
      if [z0, z1].min < 0
        t = s + (e - s) * -z0 / (z1 - z0)
        z0 < 0 ? (s, z0 = t, 0.0) : (e, z1 = t, 0.0)
      end
      return [] if e - s < 1
      [{ a: Kernel.add(a, d, s), b: Kernel.add(a, d, e), za: z0, zb: z1, key: key }]
    end

    def unit(v) n = Math.hypot(*v); v.map { |x| x / n } end
    def way(e) unit(Kernel.sub(e[:b], e[:a])) end
    def turn(e, f) v, w = way(e), way(f); Math.atan2(Kernel.cross(v, w), Kernel.dot(v, w)) * 180 / Math::PI end
    def meet?(p, q) (p[0] - q[0]).abs < 1.5 && (p[1] - q[1]).abs < 1.5 end

    # Pieces that go on from each other, without a real corner, are one side.
    def chains(open)
      after = lambda { |e| open.select { |f| !f.equal?(e) && meet?(e[:b], f[:a]) }.min_by { |f| turn(e, f).abs } }
      follows = {}
      open.each { |e| f = after[e]; follows[f.object_id] = e if f && turn(e, f).abs < BEND && follows[f.object_id].nil? }
      nxt = {}
      open.each { |f| e = follows[f.object_id]; nxt[e.object_id] = f if e }
      seen = {}
      heads = open.reject { |e| follows[e.object_id] } + open
      heads.map do |e|
        c = []
        while e && !seen[e.object_id]
          seen[e.object_id] = true
          c << e
          e = nxt[e.object_id]
        end
        c
      end.reject(&:empty?)
    end

    # The walls themselves: [{ side:, faces: [[[x, y, z], ...], ...], long:, high:, door: }, ...]. Faces look outwards.
    def walls(lay, type, set)
      set = clean(set)
      all = sides(lay, type)
      use = all.reject { |s| set['off'].include?(s[:key]) }
      rows = use.flat_map { |s| straights(s) }
      door = set['door'] && place(rows, set)
      flat = use.flat_map { |s| s[:pieces] }
      tops = rows.map { |r| line(r)[2] }
      ways = rows.map do |r|
        # How far the inner face starts and ends from the outer one, so that walls meet in a mitre.
        first, last = r[:list][0], r[:list][-1]
        prev = flat.find { |f| meet?(f[:b], first[:a]) && turn(f, first).abs > 0.5 && turn(f, first).abs < SHARP }
        nxt = flat.find { |f| meet?(last[:b], f[:a]) && turn(last, f).abs > 0.5 && turn(last, f).abs < SHARP }
        s, e = [prev && turn(prev, first), nxt && turn(last, nxt)].map { |x| x ? set['t'] * Math.tan(x * Math::PI / 360) : 0.0 }
        hole = door && door[0].equal?(r) ? door[1] : nil
        [s, e, hole]
      end
      # What is too short for a wall is left out, and nothing goes on from there.
      real = rows.each_index.map { |i| !body(rows[i], set, *ways[i]).nil? }
      out = rows.each_with_index.map do |r, i|
        s, e, hole = ways[i]
        near = [[i - 1, i], [i, i + 1]].map do |a, b|
          p, q = rows[a], rows[b]
          a >= 0 && q && real[a] && real[b] && p[:key] == q[:key] && meet?(p[:list][-1][:b], q[:list][0][:a]) && (tops[a][-1][1] - tops[b][0][1]).abs < 0.6 &&
            [p, q].none? { |x| door && door[0].equal?(x) } && tops[a][-1][1]
        end
        made = body(r, set, s, e, hole, near)
        made && made.merge(on: near[0])
      end
      # What bends without a real corner is one curved wall.
      out.compact.each_with_object([]) do |w, l|
        next l << w unless w[:on] && l.any? && l[-1][:side] == w[:side]
        l[-1] = l[-1].merge(faces: l[-1][:faces] + w[:faces], long: l[-1][:long] + w[:long], high: [l[-1][:high], w[:high]].max, curved: true)
      end
    end

    # Pieces in one straight line.
    def straights(side)
      out = []
      side[:pieces].each { |e| out.any? && turn(out[-1][-1], e).abs < 0.5 ? out[-1] << e : out << [e] }
      out.map { |l| { key: side[:key], list: l } }
    end

    # Its upper line, as [distance, height].
    def line(r)
      o = r[:list][0][:a]
      d = unit(Kernel.sub(r[:list][-1][:b], o))
      pts = r[:list].flat_map { |e| [[e[:a], e[:za]], [e[:b], e[:zb]]] }.map { |p, z| [Kernel.dot(Kernel.sub(p, o), d), z] }
      out = []
      pts.each { |p| out << p unless out.any? && (p[0] - out[-1][0]).abs < 0.6 && (p[1] - out[-1][1]).abs < 0.6 }
      i = 1
      while i < out.length - 1
        a, b, c = out[i - 1, 3]
        k = c[0] - a[0] < 0.01 ? nil : a[1] + (c[1] - a[1]) * (b[0] - a[0]) / (c[0] - a[0])
        k && (k - b[1]).abs < 0.1 && b[0] > a[0] + 0.01 ? out.delete_at(i) : i += 1
      end
      [o, d, out]
    end

    # Where a door fits: in the side that was pointed at, or else where there is most room above it.
    def place(rows, set)
      wide = set['dw']
      least = set['dh'] + 50
      room = rows.map do |r|
        _, _, top = line(r)
        free = spans(top, least).select { |a, b| b - a >= wide + 2 * edge_of(set) }
        next if free.empty?
        a, b = free.max_by { |x, y| y - x }
        high_first = top[0][1] > top[-1][1]
        x = high_first ? a + edge_of(set) : b - edge_of(set) - wide
        [r, [x, x + wide, set['dh']], b - a]
      end.compact
      own = set['at'] && room.select { |r| r[0][:key] == set['at'] }
      (own && own.any? ? own : room).max_by { |x| x[2] }
    end

    def edge_of(set) set['t'] + 50.0 end # what stays of the wall beside a door

    # The parts of a line that are at least so high.
    def spans(top, least)
      out = []
      top.each_cons(2) do |(u, z), (v, w)|
        next if v - u < 0.01 || [z, w].max < least
        a = z >= least ? u : u + (v - u) * (least - z) / (w - z)
        b = w >= least ? v : u + (v - u) * (least - z) / (w - z)
        out.any? && (out[-1][1] - a).abs < 0.7 ? out[-1][1] = b : out << [a, b]
      end
      out
    end

    # One wall as a closed solid.
    # near: the height at which it goes on in the same wall, before and after, or false. There it has no end.
    def body(r, set, s, e, hole, near = [false, false])
      o, d, top = line(r)
      long = top[-1][0]
      return if long - [s, 0].max - [e, 0].max < 5
      # What is nearer to a corner than the wall is thick would fold over itself.
      a, mid = top[1...-1].partition { |u, _| u <= [s, 0].max + 2 }
      b, mid = mid.partition { |u, _| u >= long - [e, 0].max - 2 }
      # A step in the underside so near to a corner is left out, on the low side of it.
      a = a.each_cons(2).any? { |p, q| (p[0] - q[0]).abs < 0.6 } ? a : []
      b = b.each_cons(2).any? { |p, q| (p[0] - q[0]).abs < 0.6 } ? b : []
      top = [[0.0, (a.map(&:last) + [top[0][1]]).min]] + mid + [[long, (b.map(&:last) + [top[-1][1]]).min]]
      base = hole ? [[hole[0], 0.0], [hole[0], hole[2]], [hole[1], hole[2]], [hole[1], 0.0]] : []
      ring = [[0.0, 0.0]] + base + [[long, 0.0]] + top.reverse # counter-clockwise from outside, looking at the stair
      n = top.length
      k = lambda { |p, q, u| (q[0] - p[0]).abs < 0.01 ? p[1] : p[1] + (q[1] - p[1]) * (u - p[0]) / (q[0] - p[0]) }
      inner = ring.map(&:dup)
      inner[0][0] = s
      inner[base.length + 1][0] = long - e
      ring[-1] = [0.0, near[0]] if near[0]
      inner[-1] = [s, near[0] || k[top[0], top[1], s]]
      inner[-n] = [long - e, near[1] ? top[-1][1] : k[top[-1], top[-2], long - e]]
      return if [inner[-1], inner[-n]].any? { |q| q[1] < -0.01 } && (s != 0 || e != 0) && top.map(&:last).min > 1
      l = Kernel.left(d)
      put = lambda { |q, i| p = Kernel.add(Kernel.add(o, d, q[0]), l, i * set['t']); [p[0], p[1], [q[1], 0.0].max] }
      a, b = ring.map { |q| put[q, 0] }, inner.map { |q| put[q, 1] }
      ends = [near[0] && 0, near[1] && base.length + 2]
      faces = [a, b.reverse] + a.each_index.reject { |i| ends.include?(i) }.flat_map do |i|
        q = [a[i - 1], b[i - 1], b[i], a[i]]
        near.any? && i > base.length + 2 ? [q[0, 3], [q[0], q[2], q[3]]] : [q]
      end
      faces = faces.map { |f| f.each_with_index.reject { |p, i| f[i - 1].zip(p).all? { |x, y| (x - y).abs < 0.02 } }.map(&:first) }.select { |f| f.length > 2 }
      { side: r[:key], faces: faces, long: long, high: top.map(&:last).max, door: !hole.nil? }
    end
  end
end
