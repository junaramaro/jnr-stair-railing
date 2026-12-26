module JNRStair
  # The shape of a slab edge: a profile carried along picked edges, mitred at the corners.
  # Millimetres, no SketchUp calls here.
  # A pick is [a, b, side, outs]: two ends, and 1 when the open side is on the right going from
  # a to b. An upright edge has no right or left, so outs lists the ways its faces look, as [x, y].
  # A fifth item may say more: { id:, own:, a: end, b: end }. own names a section of its own.
  # An end is { cut: true } for a cut there, { join: true } to stay in one piece round a corner,
  # { by: mm } to make it longer or shorter, or { p:, n: } to end on a plane.
  module Slab
    DEFAULTS = { 'profile' => 'Ground edge 350 x 300', 'anchor' => 'tf', 'x' => 0.0, 'y' => 0.0, 'angle' => 0.0,
                 'flip' => false, 'upside' => false, 'mat' => '', 'corners' => 'one' }.freeze
    # How pieces meet: one: carried round. mitre: a piece each side, cut on the mitre. square: butted.
    CORNERS = %w[one mitre square].freeze
    CURVE = 25.0 # a turn up to this many degrees is part of a curve, and is never cut
    LIMITS = { 'x' => [-5000, 5000], 'y' => [-5000, 5000], 'angle' => [-360, 360] }.freeze
    NEAR = 0.5
    FLAT = 5.0 # an edge shorter than this in plan is upright

    module_function

    def clean(h)
      s = DEFAULTS.merge(h || {})
      LIMITS.each do |k, (a, b)|
        v = Float(s[k]) rescue DEFAULTS[k]
        v = DEFAULTS[k] unless v.finite?
        s[k] = [[v, a].max, b].min.to_f
      end
      s['anchor'] = DEFAULTS['anchor'] unless Profile::ANCHORS.include?(s['anchor'])
      s['corners'] = 'one' unless CORNERS.include?(s['corners'])
      %w[flip upside].each { |k| s[k] = s[k] ? true : false }
      %w[profile mat].each { |k| s[k] = s[k].to_s }
      s
    end

    # The profile as [towards the open side, up] from the picked edge: its outline, then any holes.
    def section(pr, s)
      c, d = [Math.cos(s['angle'] * Math::PI / 180), Math.sin(s['angle'] * Math::PI / 180)]
      Profile.placed(pr, s['anchor'], 0, 0).map do |loop|
        loop.map do |x, y|
          x = -x if s['flip']
          y = -y if s['upside']
          [x * c - y * d + s['x'], x * d + y * c + s['y']]
        end
      end
    end

    def upright?(a, b) Math.hypot(b[0] - a[0], b[1] - a[1]) < FLAT end
    def near?(a, b, tol = NEAR) 3.times.all? { |i| (a[i] - b[i]).abs < tol } end
    def same?(p, q) (near?(p[0], q[0]) && near?(p[1], q[1])) || (near?(p[0], q[1]) && near?(p[1], q[0])) end

    # Joins touching picks that face the same way. => [{ segs:, pts:, closed: }, ...]
    # Each part of a path knows its ends :a and :b, plan direction :d, open side :o, slope :m,
    # and :up, 1 or -1 when it is upright. An upright part keeps the open side of the level one
    # it meets, so that the profile turns the corner like a picture frame.
    def paths(picks)
      flat, upright = picks.partition { |a, b| !upright?(a, b) }
      left = trim(flat.map { |a, b, s, _, more| s < 0 ? [b, a, turned(more)] : [a, b, more || {}] }).map { |a, b, more| level(a, b, more) }
      left += stand(upright, left)
      out = []
      until left.empty?
        first = left.find { |s| left.none? { |t| !t.equal?(s) && joins?(t, s) } } || left.first
        left.delete_if { |s| s.equal?(first) }
        segs = [first]
        while (n = left.select { |t| joins?(segs[-1], t) }.max_by { |t| turn(segs[-1], t) })
          left.delete_if { |t| t.equal?(n) }
          segs << n
        end
        closed = segs.length > 2 && joins?(segs[-1], segs[0])
        segs = straighten(segs, closed)
        out << { segs: segs, pts: segs.map { |s| s[:a] } + (closed ? [] : [segs[-1][:b]]), closed: closed }
      end
      out
    end

    # The same extras seen from the other end. :way tells which end of the pick comes first.
    def turned(more)
      m = more || {}
      m.merge(a: m[:b], b: m[:a], way: -1)
    end

    def level(a, b, more = {})
      d = plan(a, b)
      { a: a, b: b, d: d, o: [d[1], -d[0]], m: rise(a, b), up: 0 }.merge(extras(more))
    end

    def tall(a, b, o, more = {})
      { a: a, b: [a[0], a[1], b[2]], d: [-o[1], o[0]], o: o, m: 0.0, up: b[2] > a[2] ? 1 : -1 }.merge(extras(more))
    end

    def extras(m)
      w = m[:way] || 1
      { ea: m[:a] || {}, eb: m[:b] || {}, own: m[:own], ids: [m[:id]], from: [m[:id], w > 0 ? 'a' : 'b'], to: [m[:id], w > 0 ? 'b' : 'a'] }
    end

    def alike?(o, q) Kernel.dot(o, q) > 0.999 end

    # Gives every upright edge a direction and an open side, from what it touches if it can.
    def stand(list, done)
      left = list.map { |a, b, _, outs, more| [a, b, (outs || []).map { |o| n = Math.hypot(*o); [o[0] / n, o[1] / n] }, more || {}] }
      out = []
      loop do
        hit = nil
        left.each do |k|
          a, b, outs, more = k
          (done + out).each do |s|
            next unless outs.empty? || outs.any? { |o| alike?(o, s[:o]) }
            made = if near?(a, s[:b]) then tall(a, b, s[:o], more)
                   elsif near?(b, s[:b]) then tall(b, a, s[:o], turned(more))
                   elsif near?(b, s[:a]) then tall(a, b, s[:o], more)
                   elsif near?(a, s[:a]) then tall(b, a, s[:o], turned(more))
                   end
            next if made.nil? || (s[:up] != 0 && s[:up] != made[:up])
            break hit = [k, made]
          end
          break if hit
        end
        if hit.nil? && left.any?
          # On its own: flush with one face and standing on the other.
          a, b, outs, more = left.first
          s = tall(a, b, outs[0] || [1.0, 0.0], more)
          s = tall(b, a, s[:o], turned(more)) if outs[1] && Kernel.dot(s[:d], outs[1]) * s[:up] < 0
          hit = [left.first, s]
        end
        break unless hit
        left.delete_if { |k| k.equal?(hit[0]) }
        out << hit[1]
      end
      out
    end

    def joins?(s, t)
      return false unless near?(s[:b], t[:a])
      return true if s[:up].zero? && t[:up].zero?
      alike?(s[:o], t[:o]) && (s[:up].zero? || t[:up].zero? || s[:up] == t[:up])
    end

    # Where several edges touch, the one that turns least comes next.
    def turn(s, t)
      return 1.0 if s[:up] != 0 && t[:up] != 0
      s[:up].zero? && t[:up].zero? ? Kernel.dot(s[:d], t[:d]) : 0.0
    end

    # Two parts in one line become one.
    def straighten(segs, closed)
      out = segs.each_with_object([]) do |s, o|
        if o.any? && inline?(o[-1], s) then o[-1] = o[-1].merge(b: s[:b], eb: s[:eb], ids: o[-1][:ids] + s[:ids], to: s[:to])
        else o << s
        end
      end
      if closed && out.length > 3 && inline?(out[-1], out[0])
        out[0] = out[0].merge(a: out[-1][:a], ea: out[-1][:ea], ids: out[-1][:ids] + out[0][:ids], from: out[-1][:from])
        out.pop
      end
      out
    end

    # True where the profile must stop between two touching parts.
    def broken?(s, t)
      [s[:eb], t[:ea]].any? { |e| e[:cut] || e[:by] || e[:n] } || s[:own] != t[:own]
    end

    def inline?(s, t)
      !broken?(s, t) && s[:up] == t[:up] && alike?(s[:o], t[:o]) && Kernel.cross(s[:d], t[:d]).abs < 1e-4 && (s[:m] - t[:m]).abs < 1e-4
    end

    # Where one edge ends part way along another in the same line, as a sloping slab does
    # under a landing, the second starts there. Otherwise the two would overlap.
    def trim(segs)
      segs = segs.map(&:dup)
      segs.permutation(2) do |s, t|
        next unless Kernel.dot(plan(s[0], s[1]), plan(t[0], t[1])) > 0.9999
        [[s, 1, t, 0], [t, 0, s, 1]].each do |from, i, to, j|
          p = from[i]
          next if near?(p, to[0]) || near?(p, to[1]) || !between?(p, to)
          to[j] = p if between?(to[j], from) || (rise(s[0], s[1]) - rise(t[0], t[1])).abs > 1e-4
        end
      end
      segs.reject { |a, b| upright?(a, b) }
    end

    def between?(p, seg)
      a, b = seg[0], seg[1]
      v = 3.times.map { |i| b[i] - a[i] }
      n = v.map { |x| x * x }.inject(:+)
      t = 3.times.map { |i| (p[i] - a[i]) * v[i] }.inject(:+) / n
      t > 0 && t < 1 && near?(p, on(a, b, t))
    end

    def plan(a, b)
      v = [b[0] - a[0], b[1] - a[1]]
      n = Math.hypot(*v)
      [v[0] / n, v[1] / n]
    end

    def rise(a, b) (b[2] - a[2]) / Math.hypot(b[0] - a[0], b[1] - a[1]) end

    # => [{ rings:, loops:, closed:, own:, ids:, from:, to:, before:, after: }, ...], each one a
    # sealed solid. They meet at mitres.
    # loops: how many points of each ring belong to the outline, then to each hole.
    # ids: the picks in this piece. from, to: [pick, end] at its two ends. before, after: the pick
    # it meets there, or nil.
    # sections: one section, or a list of them by the name in :own, with nil for the usual one.
    # A corner between a level and a sloping edge always gets two parts, each cut on the mitre.
    def solids(path, sections, corners = 'one')
      segs, closed = path.values_at(:segs, :closed)
      sections = { nil => sections } if sections.is_a?(Array)
      flat = sections.map { |k, v| [k, v.flatten(1)] }.to_h
      sec = lambda { |s| flat[s[:own]] || flat[nil] }
      count = segs.length
      ends = segs.each_index.map do |i|
        t = segs[i + 1] || (closed ? segs[0] : nil)
        t ? joint(segs[i], t, sec, corners) : [finish(segs[i], sec[segs[i]], segs[i][:b], segs[i][:eb], 1), nil, true]
      end
      starts = segs.each_index.map { |i| i.zero? && !closed ? finish(segs[0], sec[segs[0]], segs[0][:a], segs[0][:ea], -1) : ends[i - 1][1] }
      segs.each_with_index do |s, i|
        go = direction(s)
        next if starts[i].zip(ends[i][0]).all? { |a, b| 3.times.map { |k| (b[k] - a[k]) * go[k] }.inject(:+) > 0.5 }
        long = Math.sqrt(3.times.map { |k| (s[:b][k] - s[:a][k])**2 }.inject(:+))
        raise 'Nothing would be left of that piece.' if [s[:ea], s[:eb]].any? { |e| e[:by] || e[:n] }
        raise "The profile is too wide for an edge #{long.round} mm long. Use a smaller profile, or leave that edge out."
      end
      breaks = ends.each_index.select { |i| ends[i][2] }
      size = lambda { |s| (sections[s[:own]] || sections[nil]).map(&:length) }
      if breaks.empty?
        return [{ rings: starts, loops: size[segs[0]], closed: true, own: segs[0][:own], ids: segs.flat_map { |s| s[:ids] } }]
      end
      order = closed ? (0...count).map { |k| (breaks.last + 1 + k) % count } : (0...count).to_a
      order.slice_when { |i, _| ends[i][2] }.map do |list|
        a, b = segs[list[0]], segs[list[-1]]
        i, j = list[0], list[-1]
        prev = i > 0 || closed ? segs[i - 1] : nil
        nxt = segs[j + 1] || (closed ? segs[0] : nil)
        { rings: [starts[i]] + list.map { |k| ends[k][0] }, loops: size[a], closed: false, own: a[:own], ids: list.flat_map { |k| segs[k][:ids] },
          from: a[:from], to: b[:to], before: prev && prev[:to], after: nxt && nxt[:from] }
      end
    end

    # Which way a part runs, for one millimetre in plan, or straight up or down.
    def direction(s) s[:up].zero? ? s[:d] + [s[:m]] : [0.0, 0.0, s[:up].to_f] end

    # Square end of one part at a point.
    def plain(s, sec, p)
      o, d, k = s.values_at(:o, :d, :up)
      sec.map { |x, y| k.zero? ? [p[0] + o[0] * x, p[1] + o[1] * x, p[2] + y] : [p[0] + o[0] * x - k * d[0] * y, p[1] + o[1] * x - k * d[1] * y, p[2]] }
    end

    def along(p, s, by)
      g = direction(s)
      n = Math.sqrt(g.map { |v| v * v }.inject(:+))
      3.times.map { |i| p[i] + g[i] * by / n }
    end

    # A free end: square, longer or shorter, or cut by a plane. side: 1 at :b, -1 at :a.
    def finish(s, sec, p, e, side)
      return plain(s, sec, along(p, s, e[:by] * side)) if e[:by]
      ring = plain(s, sec, p)
      return ring unless e[:n]
      g = direction(s)
      k = 3.times.map { |i| e[:n][i] * g[i] }.inject(:+)
      raise 'That face runs along the piece, so it can not end there.' if k.abs < 0.1 * Math.sqrt(g.map { |v| v * v }.inject(:+))
      ring.map do |q|
        t = 3.times.map { |i| (e[:p][i] - q[i]) * e[:n][i] }.inject(:+) / k
        3.times.map { |i| q[i] + g[i] * t }
      end
    end

    # Where two parts meet: [end of s, start of t, is it a break]
    def joint(s, t, sec, corners)
      p = s[:b]
      a, b = sec[s], sec[t]
      split = broken?(s, t)
      turn = Math.acos([[s[:up].zero? && t[:up].zero? ? Kernel.dot(s[:d], t[:d]) : (s[:up] != 0 && t[:up] != 0 ? 1.0 : 0.0), 1.0].min, -1.0].max) * 180 / Math::PI
      corner = corners != 'one' && turn > CURVE && !s[:eb][:join] && !t[:ea][:join]
      c = 1 + Kernel.dot(s[:o], t[:o])
      if s[:up] != 0 && t[:up] != 0 then x = [plain(s, a, p), plain(t, b, p), split]
      elsif s[:up] != 0 || t[:up] != 0
        flat, k = s[:up].zero? ? [s, t[:up]] : [t, s[:up]]
        o, d, m = flat.values_at(:o, :d, :m)
        x = [a, b].map { |q| q.map { |u, v| [p[0] + o[0] * u - k * d[0] * v, p[1] + o[1] * u - k * d[1] * v, p[2] + v * (1 - k * m)] } } + [split || corner]
      elsif c < 0.1 then x = [plain(s, a, p), plain(t, b, p), true] # folds back on itself
      elsif corners == 'square' && corner && (turn - 90).abs < 1 && s[:m].abs < 1e-4 && t[:m].abs < 1e-4
        # The first piece runs over the end of the second one.
        x = [plain(s, a, along(p, s, b.map { |u, _| u * Kernel.dot(t[:o], s[:d]) }.max)), plain(t, b, along(p, t, a.map { |u, _| u * Kernel.dot(s[:o], t[:d]) }.max)), true]
      else
        v = [(s[:o][0] + t[:o][0]) / c, (s[:o][1] + t[:o][1]) / c]
        k, l = [s, t].map { |q| q[:m] * Kernel.dot(v, q[:d]) }
        wide = (a + b).map { |u, _| u.abs }.max
        x = [[a, k], [b, l]].map { |q, h| q.map { |u, w| [p[0] + v[0] * u, p[1] + v[1] * u, p[2] + h * u + w] } } + [split || corner || (k - l).abs * wide > 0.01]
      end
      x[0] = finish(s, a, p, s[:eb], 1) if s[:eb][:by] || s[:eb][:n]
      x[1] = finish(t, b, p, t[:ea], -1) if t[:ea][:by] || t[:ea][:n]
      x
    end

    # A ring as separate loops.
    def split(ring, loops)
      at = 0
      loops.map { |n| at += n; ring[at - n, n] }
    end

    # [sides, caps] all facing out. A cap is its outline followed by any holes.
    def faces(solid)
      rings = solid[:rings].map { |r| split(r, solid[:loops]) }
      rings += [rings[0]] if solid[:closed]
      sides = rings.each_cons(2).flat_map do |a, b|
        a.zip(b).flat_map { |p, q| n = p.length; (0...n).map { |j| k = (j + 1) % n; [p[j], q[j], q[k], p[k]] } }
      end
      caps = solid[:closed] ? [] : [rings[0], rings[-1].map(&:reverse)]
      return [sides, caps] if Edges.volume(sides + caps.flatten(1)) > 0
      [sides.map(&:reverse), caps.map { |c| c.map(&:reverse) }]
    end

    # The edges of a stair that keep their name when it is rebuilt: [[name, a, b], ...]
    # in the stair's own axes, and for upright ones which ways they face.
    def lines(lay, type)
      out = []
      w = lay['width'] / 2
      lay['runs'].each_with_index do |q, i|
        pts = Kernel.profile(lay, i, type)
        next unless pts
        at = lambda { |u, s, z| Kernel.add(Kernel.add(q['s'], q['d'], u), Kernel.left(q['d']), s * w) + [z] }
        low = Edges.underside(pts, i.zero? && !lay['ramp'] ? type['nosing'] : 0.0)
        far = pts.select { |u, _| (u - q['len']).abs < 1 }.map(&:last).max
        [[1, 'left'], [-1, 'right']].each do |s, word|
          low.each_cons(2).each_with_index { |(a, b), j| out << ["run #{i} low #{word} #{j}", at.call(a[0], s, a[1]), at.call(b[0], s, b[1])] }
          out << ["run #{i} top #{word}", at.call(0, s, q['z0']), at.call(q['len'], s, q['z1'])] if lay['ramp']
        end
        across = lambda { |name, u, z| out << ["run #{i} #{name}", at.call(u, 1, z), at.call(u, -1, z)] }
        across.call('start low', *low.first) if low.any?
        across.call('start top', low.first ? low.first[0] : 0.0, q['z0'])
        across.call('end low', *low.last) if low.any?
        across.call('end top', q['len'], far) if far
        next if low.empty?
        back = q['d'].map { |v| -v }
        [[1, 'left'], [-1, 'right']].each do |s, word|
          o = Kernel.left(q['d']).map { |v| v * s }
          u, z = low.first
          out << ["run #{i} start up #{word}", at.call(u, s, z), at.call(u, s, q['z0']), [o, back]] if (q['z0'] - z).abs > 1
          u, z = low.last
          out << ["run #{i} end up #{word}", at.call(u, s, z), at.call(u, s, far), [o, q['d']]] if far && (far - z).abs > 1 && (u - q['len']).abs < 1
        end
      end
      lay['landings'].each_with_index do |l, i|
        n = l['poly'].length
        turn = l['poly'].each_index.map { |j| Kernel.cross(l['poly'][j - 1], l['poly'][j]) }.inject(:+) > 0 ? 1 : -1
        out_of = lambda { |p, q| d = plan(p, q); [d[1] * turn, -d[0] * turn] }
        l['poly'].each_with_index do |b, j|
          a = l['poly'][j - 1]
          c = l['poly'][(j + 1) % n]
          out << ["landing #{i} up #{j}", b + [l['z'] - l['t']], b + [l['z']], [out_of.call(a, b), out_of.call(b, c)]]
          out << ["landing #{i} top #{j}", a + [l['z']], b + [l['z']]] << ["landing #{i} low #{j}", a + [l['z'] - l['t']], b + [l['z'] - l['t']]]
        end
      end
      out
    end

    # Which named line an edge lies on, as [name, share along it at a, share at b].
    def name_of(list, a, b)
      list.each do |name, p, q|
        v = 3.times.map { |i| q[i] - p[i] }
        n = v.map { |x| x * x }.inject(:+)
        next if n < 1
        t = [a, b].map { |c| 3.times.map { |i| (c[i] - p[i]) * v[i] }.inject(:+) / n }
        fits = [a, b].zip(t).all? { |c, k| k > -0.01 && k < 1.01 && near?(c, on(p, q, k), 1.0) }
        return [name, *t.map { |k| k.round(6) }] if fits && (t[0] - t[1]).abs > 0.01
      end
      nil
    end

    def on(p, q, k) 3.times.map { |i| p[i] + (q[i] - p[i]) * k } end
  end
end
