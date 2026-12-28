module JNRStair
  # Stairs and ramps made from drawn faces: one face for each step, or for each part of a ramp.
  # This allows curves, winders and any other outline. Millimetres, no SketchUp calls.
  #
  # In a stair's settings: 'shape' => { 'steps' => [{ 'p' => [[x, y], ...], 'land' => true or false }, ...],
  # 'body' => 'slab' or 'treads' }, from the bottom up. Outlines go anticlockwise.
  module Shape
    K = Kernel
    WELD = 1.0    # corners this near are the same corner
    TOUCH = 20.0  # shortest shared edge that counts as a way up
    BODIES = %w[slab treads].freeze
    MOST = 300
    HEAD = 2000.0

    module_function

    def len(v) Math.hypot(v[0], v[1]) end
    def dist(a, b) Math.hypot(a[0] - b[0], a[1] - b[1]) end
    def area(p) p.each_index.map { |i| K.cross(p[i - 1], p[i]) }.inject(0.0, :+) / 2 end
    def mid(a, b) [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2] end

    # Outlines with matching corners, anticlockwise, without repeated or in-line points.
    def clean(polys)
      raise "That is #{polys.length} faces. The most for one stair is #{MOST}." if polys.length > MOST
      seen = Hash.new { |h, k| h[k] = [] }
      weld = lambda do |p|
        k = p.map { |v| (v / 10).floor }
        near = (-1..1).flat_map { |x| (-1..1).flat_map { |y| seen.key?([k[0] + x, k[1] + y]) ? seen[[k[0] + x, k[1] + y]] : [] } }.find { |q| dist(p, q) < WELD }
        next near if near
        q = p.map { |v| v.to_f.round(3) }
        seen[k] << q
        q
      end
      polys.each_with_index.map do |p, n|
        pts = p.map { |q| weld.call(q[0, 2]) }
        pts = pts.each_with_index.reject { |q, i| q.equal?(pts[i - 1]) || q == pts[i - 1] }.map(&:first)
        loop do
          i = pts.each_index.find do |k|
            a, b, c = pts[k - 1], pts[k], pts[(k + 1) % pts.length]
            v = K.sub(c, a)
            len(v) < 1e-6 || (K.cross(v, K.sub(b, a)).abs / len(v) < 0.2 && K.dot(K.sub(b, a), v) > 0 && K.dot(K.sub(c, b), v) > 0)
          end
          break if i.nil? || pts.length <= 3
          pts.delete_at(i)
        end
        s = pts.length < 3 ? 0.0 : area(pts)
        raise "Face #{n + 1} is too small, or stands upright. Every step has to be a flat face seen from above." if s.abs < 2000
        s < 0 ? pts.reverse : pts
      end
    end

    # What two outlines share, as chains of points in the direction of the first. Longest first.
    def contact(a, b)
      return [] if a.map(&:first).max < b.map(&:first).min - 1 || b.map(&:first).max < a.map(&:first).min - 1 ||
                   a.map(&:last).max < b.map(&:last).min - 1 || b.map(&:last).max < a.map(&:last).min - 1
      parts = []
      a.each_with_index do |q, i|
        p = a[i - 1]
        v = K.sub(q, p)
        l = len(v)
        next if l < 1e-6
        b.each_with_index do |s, j|
          r = b[j - 1]
          # The other outline runs the other way along it.
          next if K.dot(K.sub(s, r), v) >= 0
          next if [r, s].any? { |x| (K.cross(v, K.sub(x, p)) / l).abs > WELD }
          t = [s, r].map { |x| K.dot(K.sub(x, p), v) / l }
          lo = t[0] < 0.5 ? [0.0, p] : [t[0], s]
          hi = t[1] > l - 0.5 ? [l, q] : [t[1], r]
          parts << [lo[1], hi[1], hi[0] - lo[0]] if hi[0] - lo[0] > 0.5
        end
      end
      chains = []
      until parts.empty?
        c = parts.shift
        pts = [c[0], c[1]]
        n = c[2]
        while (k = parts.index { |x| dist(x[0], pts[-1]) < 0.01 }) do x = parts.delete_at(k); pts << x[1]; n += x[2] end
        while (k = parts.index { |x| dist(x[1], pts[0]) < 0.01 }) do x = parts.delete_at(k); pts.unshift(x[0]); n += x[2] end
        chains << [n, pts]
      end
      chains.select { |n, _| n > TOUCH }.sort_by { |n, _| -n }
    end

    def middle(p)
      s = area(p)
      return p[0] if s.abs < 1e-9
      x = y = 0.0
      p.each_with_index { |b, i| a = p[i - 1]; k = K.cross(a, b); x += (a[0] + b[0]) * k; y += (a[1] + b[1]) * k }
      [x / 6 / s, y / 6 / s]
    end

    # The way up through all the faces: the one with the least turning. Two flights side by side
    # touch along their sides too, so touching alone does not tell.
    def order(polys, first = nil)
      n = polys.length
      return [0] if n == 1
      near = Array.new(n) { [] }
      n.times { |i| (i + 1...n).each { |j| next if contact(polys[i], polys[j]).empty?; near[i] << j; near[j] << i } }
      alone = near.index(&:empty?)
      raise "One face does not touch the others along an edge, near #{spot(polys[alone])}." if alone
      c = polys.map { |p| middle(p) }
      ends = near.each_index.select { |i| near[i].length == 1 }
      raise 'The faces branch into more than two ends. Leave out the ones that are not on the way up.' if ends.length > 2
      starts = first ? [first] : ends.empty? ? near.each_index.to_a : ends
      best = nil
      budget = 60_000
      starts.each do |s|
        near[s].each do |t|
          # Straightest way first, going back when it gets stuck.
          stack = [[[s, t], 0.0]]
          tries = 0
          until stack.empty? || tries > 3000 || budget < 0
            path, cost = stack.pop
            tries += 1
            budget -= 1
            next if best && cost >= best[1] - 1e-6
            if path.length == n
              best = [path, cost]
              next
            end
            u = K.sub(c[path[-1]], c[path[-2]])
            go = near[path[-1]].reject { |k| path.include?(k) }.map { |k| [k, K.angle(u, K.sub(c[k], c[path[-1]])).abs] }
            go.sort_by { |_, a| -a }.each { |k, a| stack << [path + [k], cost + a] }
          end
        end
      end
      raise 'The faces do not make one way up. Each step has to touch the next along an edge, with none left out.' unless best
      best[0]
    end

    def spot(p) middle(p).map { |v| "#{(v / 1000).round(2)} m" }.join(', ') end

    # From drawn outlines to the settings of a stair. keep: earlier steps, whose landings are kept.
    def from(polys, ramp, first: nil, back: false, keep: nil)
      list = clean(polys)
      way = order(list, first)
      way = way.reverse if back
      steps = way.map { |i| { 'p' => list[i], 'land' => false } }
      rings = walk(steps)
      usual = median(rings.map { |r| r[:depth] })
      steps.each_with_index do |s, i|
        old = keep && keep.find { |k| inside?(k['p'], middle(s['p'])) }
        s['land'] = if old then old['land'] ? true : false
                    elsif ramp then rings[i][:turn] > 30
                    else steps.length > 2 && landing?(rings[i], usual)
                    end
      end
      { 'steps' => steps, 'body' => 'slab' }
    end

    # Deep for a step. A winder is deep in the middle too, but comes to a point on one side.
    def landing?(r, usual)
      r[:depth] > usual * 1.7 && (r[:turn] > 75 || [long(r[:left]), long(r[:right])].min > usual * 0.5)
    end

    def median(l) s = l.sort; s.empty? ? 0.0 : s[s.length / 2] end

    def inside?(poly, p)
      poly.each_with_index.inject(false) do |on, (b, i)|
        a = poly[i - 1]
        (a[1] > p[1]) != (b[1] > p[1]) && p[0] < (b[0] - a[0]) * (p[1] - a[1]) / (b[1] - a[1]) + a[0] ? !on : on
      end
    end

    # ---------- each step with its front, back and sides ----------

    # => [{ in: chain, right: chain, out: chain, left: chain, depth:, wide:, turn: }, ...]
    # The chains go round anticlockwise and share their end points.
    def walk(steps)
      joints = steps.each_cons(2).map do |a, b|
        c = contact(a['p'], b['p'])
        raise 'Two steps that follow each other no longer touch.' if c.empty?
        c[0][1]
      end
      steps.each_with_index.map do |s, i|
        p = s['p']
        out = joints[i] if i < joints.length
        inn = joints[i - 1].reverse if i > 0
        inn ||= known(p, s['in']) || (out ? far_edge(p, out) : p[0, 2])
        out ||= known(p, s['out']) || far_edge(p, inn)
        ring(p, inn, out)
      end
    end

    # An edge of the outline between two places, the way the outline runs, or nil.
    def known(p, ends)
      return unless ends
      p.each_index.map { |i| [p[i - 1], p[i]] }.find { |a, b| ends.permutation.any? { |c, d| dist(a, c) < 0.5 && dist(b, d) < 0.5 } }
    end

    # The edge across from a chain: the one half way round the rest of the outline, together with
    # its neighbours when it is a curve.
    def far_edge(p, chain)
      pts = put_in(p, chain)
      i = pts.index { |q| dist(q, chain[-1]) < 0.01 }
      rest = pts.rotate(i)
      rest = rest[0..rest.index { |q| dist(q, chain[0]) < 0.01 }]
      raise 'A step needs an edge to come from and another to go to.' if rest.length < 3
      total = rest.each_cons(2).map { |a, b| dist(a, b) }
      half = total.inject(:+) / 2
      sum = 0.0
      k = total.index { |l| (sum += l) >= half - 0.01 }
      # On a corner exactly, or on a short side, the longest one wins.
      k = total.each_index.max_by { |j| total[j] } if total[k] < long(chain) * 0.35 || (sum - half).abs < 0.02
      bend = lambda { |a, b, c| K.angle(K.sub(b, a), K.sub(c, b)).abs }
      a = b = k
      a -= 1 while a > 0 && total.length - (b - a) > 2 && bend[rest[a - 1], rest[a], rest[a + 1]] < 25
      b += 1 while b < total.length - 1 && total.length - (b - a) > 2 && bend[rest[b], rest[b + 1], rest[b + 2]] < 25
      rest[a..b + 1]
    end

    # The outline with the points of a chain on it.
    def put_in(p, chain)
      out = p.dup
      chain.each do |c|
        next if out.any? { |q| dist(q, c) < 0.01 }
        i = out.each_index.find do |k|
          a, b = out[k - 1], out[k]
          v = K.sub(b, a)
          l = len(v)
          t = K.dot(K.sub(c, a), v) / (l * l)
          l > 0.01 && t > 0 && t < 1 && (K.cross(v, K.sub(c, a)) / l).abs < WELD * 1.5
        end
        raise 'Two steps that follow each other no longer touch.' unless i
        out.insert(i, c)
      end
      out
    end

    def ring(p, inn, out)
      pts = put_in(put_in(p, inn), out)
      at = lambda { |c| pts.index { |q| dist(q, c) < 0.01 } }
      pts = pts.rotate(at[inn[0]])
      n = pts.length
      i, a, b = at[inn[-1]], at[out[0]], at[out[-1]]
      b = n if b.zero?
      raise 'A step is entered and left on the same edge.' unless i <= a && a < b && b <= n
      loop_ = pts + [pts[0]]
      r = { in: loop_[0..i], right: loop_[i..a], out: loop_[a..b], left: loop_[b..n] }
      ma, mb = half_way(r[:in]), half_way(r[:out])
      d1, d2 = K.sub(r[:in][-1], r[:in][0]), K.sub(r[:out][0], r[:out][-1])
      r.merge(depth: dist(ma, mb), wide: [long(r[:in]), long(r[:out])].min, turn: K.angle(d1, d2).abs, from: ma, to: mb)
    end

    def long(c) c.each_cons(2).map { |a, b| dist(a, b) }.inject(0.0, :+) end

    def half_way(c)
      l = long(c) / 2
      c.each_cons(2) do |a, b|
        k = dist(a, b)
        return K.add(a, K.sub(b, a), k < 1e-9 ? 0 : l / k) if l <= k + 1e-9
        l -= k
      end
      c[-1]
    end

    # ---------- heights ----------

    # 'runs' says how many steps there are, for whatever only counts them.
    def settle(spec, type)
      n = spec['shape']['steps'].length
      spec.merge('complete' => true, 'runs' => [{ 'n' => K.ramp?(type) || K.last?(spec, type) ? n : n + 1, 'turn' => 0.0 }])
    end

    def layout(spec, type)
      steps = spec['shape']['steps']
      ramp = K.ramp?(type)
      h = [spec['height'].to_f, 1.0].max
      rings = walk(steps)
      n = steps.length
      wide = median(rings.map { |r| r[:wide] })
      under = type['under']
      zb = -(under == 'flat' ? type['toe'] : 0.0)
      if ramp
        run = rings.each_with_index.map { |r, i| steps[i]['land'] ? 0.0 : r[:depth] }.inject(0.0, :+)
        raise 'Every face is marked as a landing, so nothing slopes. Click one to make it slope.' if run < 1
        raise "That is steeper than 1 in 2: #{(run / 1000).round(2)} m of ramp for a height of #{h.round} mm." if run / h < 2
        r, count, g = h, n, run
        tilt = h / run
      else
        count = K.last?(spec, type) ? n : n + 1
        r = h / count
        lo, hi = K::LIMITS['riser']
        raise "#{n} face#{'s' if n > 1} for a height of #{h.round} mm makes steps #{r.round} mm high. Draw one face for each step, or use a line instead." if r > hi
        raise "#{n} faces for a height of #{h.round} mm makes steps only #{r.round} mm high. Check the height." if r < lo
        flat = rings.each_with_index.reject { |_, i| steps[i]['land'] }.map { |x, _| x[:depth] }
        g = [median(flat.empty? ? rings.map { |x| x[:depth] } : flat), 1.0].max
        tilt = r / g
      end
      drop = type['waist'] * Math.sqrt(1 + tilt * tilt)
      z = 0.0
      low = -drop
      body = spec['shape']['body'] == 'treads' && !ramp ? 'treads' : 'slab'
      list = rings.each_with_index.map do |q, i|
        land = steps[i]['land']
        if ramp
          a = z
          z += q[:depth] * tilt unless land
          s = [a, z].map { |t| under == 'flat' ? [zb, t - 10].min : under == 'cut' ? [[t - drop, 0.0].max, t - 10].min : t - drop }
          top = [a, z]
        else
          top = [(i + 1) * r] * 2
          a = low
          low = (i + 1) * r - drop unless land
          a = low = [i * r - type['waist'] + (land ? r : 0), 0.0].max if under == 'step' # flat under every step
          s = [a, low].map { |t| under == 'flat' ? zb : under == 'cut' ? [t, 0.0].max : t }
          s = [top[0] - (spec['wind'] && K.built?(type) ? type['tread_t'] : type['waist'])] * 2 if body == 'treads'
        end
        q.merge(top: top, low: s, land: land, up: ramp ? 0.0 : (i == n - 1 && K.last?(spec, type) ? 0.0 : r))
      end
      { 'spec' => spec['wind'] && spec, 'wound' => !spec['wind'].nil?, 'first' => first_step(spec, type, rings[0][:in]), 'column' => (Wind.column(spec, { 'height' => h }, type) if spec['wind']), 'shape' => list, 'body' => body, 'zb' => zb, 'ramp' => ramp, 'count' => count, 'placed' => count, 'riser' => ramp ? h / n : r, 'going' => ramp ? run / n : g,
        'width' => wide, 'short' => 0.0, 'runs' => [], 'landings' => [], 'height' => h, 'depth' => wide, 'slope' => ramp ? run / h : nil }
    end

    # The step at the level of the lower floor, in front of the first riser.
    def first_step(spec, type, front)
      h = K.head(spec, type)
      return unless h
      v = K.sub(front[-1], front[0])
      n = Math.hypot(*v)
      back = [v[1] / n * h['len'], -v[0] / n * h['len']]
      h.merge('poly' => front.map { |p| p[0, 2] } + [K.add(front[-1], back), K.add(front[0], back)])
    end

    # ---------- solids ----------

    # Steps between landings make one solid, and so does each landing.
    def parts(lay)
      list = lay['shape']
      return list.each_index.map { |i| ["Step #{i + 1}", [i]] } if lay['body'] == 'treads'
      groups = []
      list.each_with_index { |s, i| groups.empty? || s[:land] || list[i - 1][:land] ? groups << [i] : groups[-1] << i }
      run = land = 0
      groups.map { |g| list[g[0]][:land] ? ["Landing #{land += 1}", g] : ["Run #{run += 1}", g] }
    end

    # => [[name, faces, risers], ...]. Faces look outwards and meet edge to edge.
    def solids(lay)
      list = lay['shape']
      parts(lay).map do |name, ids|
        faces = []
        risers = []
        across = %i[top low].map { |w| [w, ids.map { |i| ruled(list[i], list[i][w]) ? twist(list[i], list[i][w]) : 1 }.max] }.to_h
        ids.each_with_index do |i, k|
          s = list[i]
          top = ruled(s, s[:top])
          low = ruled(s, s[:low])
          on = lambda { |w| [k.positive? && meets?(list[i - 1], s, w), k < ids.length - 1 && meets?(s, list[i + 1], w)] }
          faces.concat(top ? strips(s, s[:top], top, across[:top], on[:top]) : skin(heights(s, s[:top])))
          faces.concat((low ? strips(s, s[:low], low, across[:low], on[:low]) : skin(heights(s, s[:low]))).map(&:reverse))
          if top || low
            sides(faces, s, top || [], low || [])
          else
            %i[right left].each do |w|
              a, b = w == :right ? [0, 1] : [1, 0]
              wall(faces, s[w], s[:low][a], s[:low][b], s[:top][a], s[:top][b])
            end
          end
          z = k.zero? ? s[:low][0] : list[i - 1][:top][1]
          n = faces.length
          wall(faces, s[:in], z, z, s[:top][0], s[:top][0])
          risers.concat(faces[n..-1]) unless lay['ramp']
          under = k.zero? ? z : list[i - 1][:low][1]
          # Where the underside goes up or down in a step of its own.
          wall(faces, list[i - 1][:out], under, under, s[:low][0], s[:low][0]) if s[:low][0] > under + 0.01
          wall(faces, s[:in], s[:low][0], s[:low][0], under, under) if s[:low][0] < under - 0.01
          wall(faces, s[:out], s[:low][1], s[:low][1], s[:top][1], s[:top][1]) if k == ids.length - 1
        end
        [name, stitch(faces), risers]
      end
    end

    TURN = 8.0 * Math::PI / 180 # a twisted surface is divided at least this finely

    # Under a step that turns, the surface is twisted: level from side to side everywhere, but not flat. It is made
    # of narrow strips across, that turn with the step. => how far along the sides they are divided, or nil when
    # the surface is flat, or a side is too short for it.
    def ruled(s, zs)
      return if (zs[0] - zs[1]).abs < 0.01 || s[:in].length != 2 || s[:out].length != 2 || [s[:left], s[:right]].any? { |c| long(c) < 1 }
      a, b = [s[:in], s[:out].reverse].map { |l| K.sub(l[1], l[0]) }
      turn = Math.atan2(K.cross(a, b).abs, K.dot(a, b))
      bent = [s[:left], s[:right]].any? { |c| c.length > 2 }
      return if turn < 1e-4 && !bent
      ends = [s[:right], s[:left].reverse].map { |c| shares(c) }
      return if ends.any? { |l| l.each_cons(2).any? { |t, u| u - t < 2 * SNAP } }
      cuts = ends.flatten.sort.each_with_object([]) { |t, o| o << t if o.empty? || t - o[-1] > SNAP }
      cuts[-1] = 1.0
      n = [(turn / TURN).ceil, 1].max
      cuts.each_cons(2).flat_map { |t, u| m = [((u - t) * n - 0.01).ceil, 1].max; m.times.map { |k| t + (u - t) * k / m } } + [1.0]
    end

    SNAP = 0.004 # corners of the two sides this close to each other, as a share of their length, make one line across

    # How far along a line each of its corners is, from 0 to 1.
    def shares(c)
      l = long(c)
      sum = 0.0
      [0.0] + c.each_cons(2).map { |p, q| (sum += dist(p, q)) / l }.tap { |o| o[-1] = 1.0 }
    end

    # Where strips divided like this meet a side: [share, place, which corner of the side it is or nil].
    def spots(c, cuts)
      at = shares(c)
      cuts.map do |t|
        k = at.each_index.min_by { |i| (at[i] - t).abs }
        next [t, c[k], k] if (at[k] - t).abs <= SNAP + 1e-9
        i = (0...at.length - 1).find { |x| t < at[x + 1] }
        [t, K.add(c[i], K.sub(c[i + 1], c[i]), (t - at[i]) / (at[i + 1] - at[i])), nil]
      end
    end

    # Near the middle of a turn the surface is much steeper than at the outside. => in how many pieces a strip is
    # divided from side to side, so that it goes from one to the other little by little.
    def twist(s, zs)
      a, b = [s[:left], s[:right]].map { |c| Math.atan((zs[1] - zs[0]).abs / long(c)) }
      [[((a - b).abs / STEEP).ceil, 1].max, 5].min
    end

    STEEP = 10.0 * Math::PI / 180

    # Does the twisted surface of one step go on into the next, along the same line?
    def meets?(a, b, w)
      ruled(a, a[w]) && ruled(b, b[w]) && (a[w][1] - b[w][0]).abs < 0.01 &&
        a[:out].reverse.zip(b[:in]).all? { |p, q| dist(p, q) < 0.01 }
    end

    # The strips themselves, seen from above. on: does the surface go on before it and after it?
    def strips(s, zs, cuts, wide = 1, on = [false, false])
      left, right = [s[:left].reverse, s[:right]].map { |c| spots(c, cuts).map { |t, p, _| p + [zs[0] + (zs[1] - zs[0]) * t] } }
      last = cuts.length - 1
      rows = left.zip(right).each_with_index.map do |(l, r), i|
        # A line that a flat or upright face stands against stays in one piece.
        n = (i.zero? && !on[0]) || (i == last && !on[1]) ? 1 : wide
        (0..n).map { |k| k.zero? ? l : k == n ? r : 3.times.map { |x| l[x] + (r[x] - l[x]) * k / n } }
      end
      rows.each_cons(2).flat_map { |a, b| between(a, b) }
    end

    # Triangles between two lines, each with its own number of points, from left to right.
    def between(a, b)
      i = j = 0
      out = []
      while i < a.length - 1 || j < b.length - 1
        # The shorter of the two ways to go on lies closest to the real surface.
        first = if i == a.length - 1 then false
                elsif j == b.length - 1 then true
                elsif a.length == b.length && i != j then i < j
                elsif a.length == b.length then dist(a[i + 1], b[j]) < dist(a[i], b[j + 1])
                else (i + 1.0) / (a.length - 1) <= (j + 1.0) / (b.length - 1)
                end
        out << (first ? [a[i], a[i + 1], b[j]] : [a[i], b[j + 1], b[j]])
        first ? i += 1 : j += 1
      end
      out
    end

    # The sides under and over such strips: one face for each straight piece, with a corner wherever a strip ends.
    def sides(faces, s, top, low)
      { right: s[:right], left: s[:left].reverse }.each do |w, c|
        at = shares(c)
        line = lambda do |cuts, zs, k|
          z = lambda { |t| [zs[0] + (zs[1] - zs[0]) * t] }
          next [c[k] + z[at[k]], c[k + 1] + z[at[k + 1]]] if cuts.empty?
          all = spots(c, cuts)
          all[all.index { |x| x[2] == k }..all.index { |x| x[2] == k + 1 }].map { |t, p, _| p + z[t] }
        end
        (0...c.length - 1).each do |k|
          f = line[low, s[:low], k] + line[top, s[:top], k].reverse
          f = f.each_with_index.reject { |p, i| q = f[i - 1]; dist(p, q) < 0.01 && (p[2] - q[2]).abs < 0.02 }.map(&:first)
          faces << (w == :right ? f : f.reverse) if f.length > 2
        end
      end
    end

    # The outline of a step with a height at each point. zs: at the front and at the back.
    def heights(s, zs)
      a, b = zs
      up = slide(s[:right], a, b)
      down = slide(s[:left], b, a)
      # Where a side has no length its two heights stand above each other.
      ring = s[:in].map { |p| p + [a] } + (up.length > 1 ? up[1..-2] : []) + s[:out].map { |p| p + [b] } + (down.length > 1 ? down[1..-2] : [])
      ring.each_with_index.reject { |p, i| q = ring[i - 1]; dist(p, q) < 0.01 && (p[2] - q[2]).abs < 0.01 }.map(&:first)
    end

    def slide(c, a, b)
      l = long(c)
      sum = 0.0
      c.each_with_index.map do |p, i|
        sum += dist(c[i - 1], p) if i > 0
        p + [l < 1e-6 ? a : a + (b - a) * sum / l]
      end
    end

    def wall(faces, chain, la, lb, ta, tb)
      low = slide(chain, la, lb)
      top = slide(chain, ta, tb)
      low.each_index.drop(1).each do |i|
        f = [low[i - 1], low[i], top[i], top[i - 1]]
        f = f.each_with_index.reject { |p, k| q = f[k - 1]; dist(p, q) < 0.01 && (p[2] - q[2]).abs < 0.02 }.map(&:first)
        faces << f if f.length > 2
      end
    end

    # A closed outline in space covered with faces. One face when it is flat.
    def skin(ring)
      faces = []
      pts = ring.dup
      # Two points above each other: a piece of upright face, then the outline goes on from one.
      while pts.length > 3 && (i = pts.each_index.find { |k| dist(pts[k], pts[k - 1]) < 0.01 })
        faces << [pts[i - 2], pts[i - 1], pts[i]]
        pts.delete_at(i.zero? ? pts.length - 1 : i - 1)
      end
      n = pts.each_index.inject([0.0, 0.0, 0.0]) { |s, k| a, b = pts[k - 1], pts[k]; [s[0] + (a[1] - b[1]) * (a[2] + b[2]), s[1] + (a[2] - b[2]) * (a[0] + b[0]), s[2] + (a[0] - b[0]) * (a[1] + b[1])] }
      l = Math.sqrt(n.map { |v| v * v }.inject(:+))
      flat = l > 1e-9 && pts.all? { |p| (3.times.map { |k| (p[k] - pts[0][k]) * n[k] }.inject(:+) / l).abs < 0.005 }
      flat ? faces << pts : faces.concat(ears(pts))
      faces
    end

    # Triangles that cover an outline seen from above.
    def ears(pts)
      left = pts.dup
      out = []
      while left.length > 3
        n = left.length
        best = nil
        n.times do |i|
          a, b, c = left[i - 1], left[i], left[(i + 1) % n]
          k = K.cross(K.sub(b, a), K.sub(c, b))
          next if k <= 1e-6
          next if left.any? { |p| !p.equal?(a) && !p.equal?(b) && !p.equal?(c) && holds?(a, b, c, p) }
          # Even triangles rather than long thin ones.
          q = k / (dist(a, b)**2 + dist(b, c)**2 + dist(c, a)**2)
          best = [q, i] if best.nil? || q > best[0]
        end
        raise 'The outline of a step crosses itself.' unless best
        i = best[1]
        out << [left[i - 1], left[i], left[(i + 1) % n]]
        left.delete_at(i)
      end
      out << left
    end

    def holds?(a, b, c, p)
      [[a, b], [b, c], [c, a]].all? { |s, t| K.cross(K.sub(t, s), K.sub(p, s)) >= -1e-6 }
    end

    # Puts a corner in every upright edge where another face has one, so that all edges match.
    def stitch(faces)
      key = lambda { |p| [p[0].round(2), p[1].round(2)] }
      up = Hash.new { |h, k| h[k] = [] }
      faces.each { |f| f.each { |p| up[key[p]] << p } }
      up.each_value { |l| l.sort_by!(&:last) }
      faces.map do |f|
        f.each_with_index.flat_map do |b, i|
          a = f[i - 1]
          next [b] unless key[a] == key[b]
          lo, hi = [a[2], b[2]].minmax
          more = up[key[a]].select { |p| p[2] > lo + 0.02 && p[2] < hi - 0.02 }.map(&:last).each_with_object([]) { |z, o| o << z if o.empty? || z - o[-1] > 0.02 }
          more.reverse! if b[2] < a[2]
          more.map { |z| [b[0], b[1], z] } + [b]
        end
      end
    end

    # ---------- checks and what others need ----------

    # => [what is wrong or nil, a warning or nil]
    def trouble(lay)
      list = lay['shape'].map do |s|
        ring = (s[:in] + s[:right][1..-1] + s[:out][1..-1] + s[:left][1..-1])[0..-2]
        ring = ring.each_with_index.reject { |p, i| dist(p, ring[i - 1]) < 0.01 }.map(&:first)
        { tris: ears(ring.map(&:dup)), box: ring.transpose.map(&:minmax), top: s[:top].max, low: s[:low].min }
      end
      tight = nil
      list.each_with_index do |b, j|
        list.first([j, 0].max).each_with_index do |a, i|
          next if 2.times.any? { |k| a[:box][k][1] < b[:box][k][0] + 5 || b[:box][k][1] < a[:box][k][0] + 5 }
          next unless a[:tris].any? { |s| b[:tris].any? { |t| K.overlap?(s, t) } }
          free = b[:low] - a[:top]
          return ["Step #{j + 1} would hit step #{i + 1} below it.", nil] if free < 0
          tight = [free, i] if tight.nil? || free < tight[0]
        end
      end
      [nil, tight && tight[0] < HEAD ? "Only #{tight[0].round} mm of headroom above step #{tight[1] + 1}." : nil]
    end

    BEND = Math.cos(25 * Math::PI / 180) # less than this is part of a curve, more is a corner

    # Where steps turn, a rail goes straight from corner to corner instead of bending at every step. It is never
    # lower than the steps ask for. Changes the heights in the list.
    def even(list, turns, rise, going)
      way = lambda { |q| v = K.sub(q[1], q[0]); l = [dist(q[0], q[1]), 1e-9].max; [v[0] / l, v[1] / l] }
      list.each_index.slice_when { |i, j| turns[i] != turns[j] }.select { |ids| turns[ids[0]] }.each do |ids|
        legs = ids.slice_when { |i, j| K.dot(way[list[i]], way[list[j]]) < BEND }.to_a
        next if legs.length < 2
        long = legs.map { |leg| leg.map { |i| dist(list[i][0], list[i][1]) } }
        total = long.flatten.inject(:+)
        if list[ids[-1]][3] - list[ids[0]][2] > total * 1.2 && total < going * 4
          newels(list, legs, long, rise / going)
        else
          straight(list, legs, long, rise)
        end
      end
    end

    # The outside of the turn.
    def straight(list, legs, long, rise)
      from = list[legs[0][0]][2]
      legs.each_with_index do |leg, n|
        sum = 0.0
        at = long[n].map { |v| sum += v }
        zs = leg.map { |i| list[i][3] }
        # A corner goes up a little when a straight rail would pass too low over a step on its way there.
        to = n == legs.length - 1 ? zs[-1] : [zs[-1], *leg.each_index.map { |k| from + (zs[k] - from) * sum / at[k] }].max
        to = zs[-1] if to - zs[-1] > rise / 2
        line = at.map { |v| from + (to - from) * v / sum }
        fits = line.zip(zs).all? { |a, b| a > b - 0.5 && a < b + rise * 0.75 }
        leg.each_with_index do |i, k|
          list[i][2] = (k.zero? ? from : list[leg[k - 1]][3]).round(3)
          list[i][3] = (fits ? line[k] : k == leg.length - 1 ? to : zs[k]).round(3)
          list[i][5] = [leg[0], 'line'] if fits
        end
        from = to
      end
    end

    # The inside of a tight turn: the rail keeps the slope of the stair up to a post in the corner, and goes on
    # from it higher up.
    def newels(list, legs, long, slope)
      legs.each_with_index do |leg, n|
        l = long[n].inject(:+)
        a, b = list[leg[0]][2], list[leg[-1]][3]
        z = n.zero? ? a : n == legs.length - 1 ? b - l * slope : (a + b - l * slope) / 2
        leg.each_with_index do |i, k|
          list[i][2] = z.round(3)
          z += long[n][k] * slope
          list[i][3] = z.round(3)
          list[i][5] = [leg[0], n.zero? ? 'first' : n == legs.length - 1 ? 'last' : 'mid', slope.round(6)]
        end
      end
    end

    # For railings: both edges as [from, to, height at from, height at to, surface or nil, straight part or nil], going up,
    # and every step with its front and back.
    def host(lay)
      g = lay['going']
      sides = { 'left' => [], 'right' => [] }
      turns = { 'left' => [], 'right' => [] } # which pieces belong to a step that turns
      rnd = lambda { |p| p.map { |v| v.round(3) } }
      steps = lay['shape'].map do |s|
        a, b = s[:top]
        { 'left' => s[:left].reverse, 'right' => s[:right] }.each do |k, c|
          l = long(c)
          next if l < 0.5
          if lay['ramp']
            pts = slide(c, a, b)
            pts.each_cons(2) { |p, q| sides[k] << [rnd[p[0, 2]], rnd[q[0, 2]], p[2].round(3), q[2].round(3), nil] }
            next
          end
          # On a landing the line stays level until the last step's length.
          flat = s[:land] ? [l - g, 0.0].max : 0.0
          sum = 0.0
          at = lambda { |u| a + (u <= flat ? 0.0 : s[:up] * (u - flat) / (l - flat)) }
          c.each_cons(2) do |p, q|
            k2 = dist(p, q)
            cuts = [sum, sum + k2]
            cuts.insert(1, flat) if flat > sum + 1 && flat < sum + k2 - 1
            cuts.each_cons(2) { |u, v| sides[k] << [rnd[K.add(p, K.sub(q, p), (u - sum) / k2)], rnd[K.add(p, K.sub(q, p), (v - sum) / k2)], at[u].round(3), at[v].round(3), a.round(3)] }
            sum += k2
          end
          turns[k].concat([!s[:land] && (l > g * 1.3 || l < g * 0.7)] * (sides[k].length - turns[k].length))
        end
        poly = (s[:in] + s[:right][1..-1] + s[:out][1..-1] + s[:left][1..-1])[0..-2]
        { 'poly' => poly.map(&rnd), 'z' => [a.round(3), b.round(3)], 'up' => s[:up].round(3), 'in' => s[:in].map(&rnd), 'out' => s[:out].map(&rnd), 'land' => s[:land] }
      end
      sides.each { |k, l| even(l, turns[k], lay['riser'], g) } unless lay['ramp']
      { 'form' => 'shape', 'ramp' => lay['ramp'], 'riser' => lay['riser'], 'going' => g, 'width' => lay['width'], 'runs' => [], 'landings' => [], 'sides' => sides, 'steps' => steps }
    end
  end
end
