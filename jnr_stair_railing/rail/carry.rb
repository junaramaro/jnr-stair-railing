module JNRRailing
  # The user's own railing line on a stair made of outlines, such as a winding stair, goes along when that stair
  # changes. Every point is kept by how far it is along the edge of the stair, from corner to corner, and how far
  # off that edge. Where the line followed the edge, it follows the new edge. Millimetres, no SketchUp calls.
  module Carry
    K = Kernel
    CORNER = Math.cos(25 * Math::PI / 180)

    module_function

    def path(path, was, now)
      old, new = [was, now].map { |h| edges(h) }
      spots = path.map { |a| a['at'] ? find(was, old, a['at'].map(&:to_f), a['i'].to_i).merge(x: a['x'] ? true : false) : nil }
      return path if spots.any?(&:nil?)
      along = spots.each_cons(2).map { |a, b| a[:side] == b[:side] && on?(a) && on?(b) && (K.len(K.sub(b[:p], a[:p])) - (b[:s] - a[:s]).abs).abs < 1 }
      # A bend of the old edge goes. The new edge has its own.
      keep = spots.each_index.reject { |i| i > 0 && along[i - 1] && along[i] && spots[i - 1][:x] == spots[i][:x] }
      list = keep.each_with_index.flat_map do |i, n|
        a = spots[i]
        s = moved(a[:s], old[a[:side]], new[a[:side]])
        here = [[place(new[a[:side]], s, a[:off]), a[:side], s, a[:x]]]
        j = keep[n + 1]
        next here unless j && (i...j).all? { |k| along[k] }
        to = moved(spots[j][:s], old[a[:side]], new[a[:side]])
        lo, hi = [s, to].minmax
        between = new[a[:side]][:at].select { |v| v > lo + 1 && v < hi - 1 }
        between.reverse! if to < s
        here + between.map { |v| [place(new[a[:side]], v, [0.0, 0.0]), a[:side], v, a[:x]] }
      end
      list = Trace.thin(now, list.map { |p, side, s, x| anchor(now, new[side], p, s).merge(x ? { 'x' => true } : {}) })
      raise 'Nothing of its line is left on the stair.' if list.length < 2
      list
    end

    # True when a line is nothing but the edge of the stair, so that it needs no points of its own.
    def edge?(host, side, path)
      return false if path.any? { |a| a['x'] || a['at'].nil? }
      a, b = [path, Trace.nodes(host, side)].map { |l| Trace.thin(host, l.map(&:dup)).map { |q| q['at'].map(&:to_f) } }
      a.length == b.length && a.zip(b).all? { |p, q| K.len(K.sub(p, q)) < 0.6 }
    end

    # Where the line follows the edge round a corner, it has the even heights of that edge: see Shape.even.
    def level(host, legs, segs)
      return segs unless host['sides'].any? { |_, l| l.any? { |q| q[5] } }
      all = edges(host)
      on = legs.map do |l|
        a, b = [[l['a'], l['at'][0]], [l['b'], l['at'][1]]].map { |p, i| find(host, all, p, i) }
        a[:side] == b[:side] && on?(a) && on?(b) && b[:s] > a[:s] && (K.len(K.sub(l['b'], l['a'])) - (b[:s] - a[:s])).abs < 1 ? [a, b] : nil
      end
      segs.map do |s|
        a, b = on[s['leg']]
        next s unless a && s['k'] == 'tread'
        d = K.unit(K.sub(b[:p], a[:p]))
        u, v = %w[a b].map { |k| [[a[:s] + K.dot(K.sub(s[k][0, 2], a[:p]), d), a[:s]].max, b[:s]].min }
        q = all[a[:side]][:floors].find { |x, y, _| (u + v) / 2 >= x && (u + v) / 2 <= y }
        next s unless q && q[3]
        lo, hi = all[a[:side]][:floors].select { |x| x[3] && x[3][0] == q[3][0] }.values_at(0, -1)
        # Both ends of the straight part are at their corners, however far in the railing stands.
        z = lambda { |t| lo[4] + (hi[5] - lo[4]) * (t - lo[0]) / [hi[1] - lo[0], 1e-6].max }
        s.merge('a' => s['a'][0, 2] + [z[u]], 'b' => s['b'][0, 2] + [z[v]], 'round' => q[3])
      end.each_with_index.map { |s, i| s['round'] ? tie(all[on[s['leg']][0][:side]][:floors], on[s['leg']], segs, s, i) : s }
    end

    # The first and last piece of a straight part take the heights of its ends.
    def tie(floors, leg, segs, s, i)
      same = floors.select { |x| x[3] && x[3][0] == s['round'][0] }
      inside = lambda { |k| segs[k] && k >= 0 && segs[k]['leg'] == s['leg'] && segs[k]['k'] == 'tread' }
      first = !inside[i - 1] && (leg[0][:s] - same[0][0]).abs < 1
      last = !inside[i + 1] && (leg[1][:s] - same[-1][1]).abs < 1
      s = s.merge('a' => s['a'][0, 2] + [same[0][4]]) if first
      last ? s.merge('b' => s['b'][0, 2] + [same[-1][5]]) : s
    end

    def on?(a) K.len(a[:off]) < 1 end

    # Both edges: their points, how far along each is, and which of them are corners.
    def edges(host)
      host['sides'].reject { |_, l| l.empty? }.map do |side, l|
        pts = [l[0][0]] + l.map { |q| q[1] }
        pts = pts.map { |p| p.map(&:to_f) }.each_with_object([]) { |p, o| o << p if o.empty? || K.len(K.sub(p, o[-1])) > 0.01 }
        at = [0.0]
        pts.each_cons(2) { |a, b| at << at[-1] + K.len(K.sub(b, a)) }
        way = pts.each_cons(2).map { |a, b| K.unit(K.sub(b, a)) }
        turns = (1...pts.length - 1).select { |i| K.dot(way[i - 1], way[i]) < CORNER }.map { |i| at[i] }
        z = [0.0]
        l.each { |q| z << z[-1] + K.len(K.sub(q[1], q[0])) }
        [side, { pts: pts, at: at, way: way, corners: [0.0] + turns + [at[-1]], floors: l.each_with_index.map { |q, i| [z[i], z[i + 1], q[4] || q[2], q[5], q[2], q[3]] } }]
      end.to_h
    end

    # The nearest place on an edge. i: the step it is on, as a spiral can pass over itself. Before the first and
    # after the last step is the floor, where the edge goes on straight.
    def find(host, edges, p, on)
      n = host['steps'].length
      out = on < 0 || on >= n
      edges.flat_map do |side, e|
        e[:way].each_with_index.map do |d, i|
          v = K.sub(p, e[:pts][i])
          u = K.dot(v, d)
          l = e[:at][i + 1] - e[:at][i]
          t = [[u, out && i.zero? ? u : 0.0].max, out && i == e[:way].length - 1 ? [u, l].max : l].min
          r = K.sub(v, d.map { |c| c * t })
          { side: side, s: e[:at][i] + t, off: [K.dot(r, d), K.dot(r, K.left(d))], p: p, far: K.len(r).round(3), step: step(host, e, e[:at][i] + l / 2) }
        end
      end.min_by { |q| [(q[:step] - [[on, 0].max, n - 1].min).abs > 1 ? 1 : 0, q[:far]] }
    end

    def moved(s, a, b)
      la, lb = a[:at][-1], b[:at][-1]
      return s if s < 0
      return lb + s - la if s > la
      return s * lb / la unless a[:corners].length == b[:corners].length
      k = (0...a[:corners].length - 1).find { |i| s <= a[:corners][i + 1] + 1e-6 } || a[:corners].length - 2
      lo, hi = a[:corners][k, 2]
      from, to = b[:corners][k, 2]
      from + (to - from) * (s - lo) / [hi - lo, 1e-6].max
    end

    def place(e, s, off)
      i = (0...e[:way].length).find { |k| s <= e[:at][k + 1] + 1e-6 } || e[:way].length - 1
      d = e[:way][i]
      K.add(K.add(K.add(e[:pts][i], d, s - e[:at][i]), d, off[0]), K.left(d), off[1])
    end

    # The step it is on is the one beside that place of the edge, also where a spiral passes over itself.
    def anchor(host, e, p, s)
      n = host['steps'].length
      return Trace.anchor(host, p, -1, -1) if s < -0.5
      return Trace.anchor(host, p, n, n) if s > e[:at][-1] + 0.5
      i = step(host, e, s)
      Trace.anchor(host, p, i - 1, i + 1)
    end

    def step(host, e, s)
      z = (e[:floors].find { |a, b, _| s >= a - 1e-6 && s <= b + 1e-6 } || e[:floors][-1])[2]
      host['steps'].each_index.min_by { |k| (host['steps'][k]['z'][0] - z).abs }
    end
  end
end
