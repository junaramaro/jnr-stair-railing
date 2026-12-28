module JNRRailing
  # A railing path on a stair that the user has changed. It is a line in plan, laid over the stair
  # so that it follows every slope, step and landing. All in millimetres, with no SketchUp calls.
  #
  # Each point is kept by the part of the stair it is on, so it stays in place when the stair gets
  # wider, longer or turns:
  #   { 'r' => run, 'e' => 'a', 'b' or 'm', 'u' => along, 's' => 'l', 'r' or 'c', 'v' => across }
  #     along: mm from the start (a) or end (b) of the run, or steps from its start (m)
  #     across: mm from its left or right edge or its centre line
  #   { 'c' => run, 'k' => corner, 'n' => corners, 't' => turn }  a corner of the landing before
  #     that run, for as long as the stair turns the same way there
  # 'f' => 'top' or 'low' puts the point on the upper or lower floor, also where that is beside or over the
  # stair, as along the opening of a stairwell.
  # 'x' => true leaves out the part that starts at this point.
  module Trace
    K = Kernel
    SNAP = 60.0

    module_function

    # Parts of the stair in the order one walks them. 'pos' is the place in that order.
    def parts(host)
      return shaped(host) if host['steps']
      r = host['riser'].to_f
      g = host['going'].to_f
      ramp = host['form'] == 'ramp'
      runs = host['runs']
      out = []
      runs.each_with_index do |q, i|
        d = q['dir'].map(&:to_f)
        s = q['start'].map(&:to_f)
        n = q['risers'].to_i
        z0 = q['z'].to_f
        z1 = z0 + n * r
        body = (n - 1) * g
        full = K.len(K.sub(q['left'][1][0, 2], q['left'][0][0, 2]))
        base = { 'o' => s, 'd' => d, 'w' => K.wide(host, q), 'run' => q['id'] || i }
        out << base.merge('pos' => -1, 'kind' => 'flat', 'u' => [-1e6, 0.0], 'z' => z0) if i.zero?
        if ramp then out << base.merge('pos' => 2 * i, 'kind' => 'ramp', 'u' => [0.0, full], 'z' => z0, 'k' => full > 0.01 ? (z1 - z0) / full : 0.0, 'len' => full)
        else
          out << base.merge('pos' => 2 * i, 'kind' => 'run', 'u' => [0.0, body], 'z' => z0 + r, 'k' => r / g, 'z0' => z0, 'r' => r, 'g' => g, 'n' => n, 'len' => full) if n > 1
          out << base.merge('pos' => 2 * i, 'kind' => 'flat', 'u' => [body, full], 'z' => z1, 'len' => full) if full > body + 1
        end
        ld = host['landings'][i]
        if i < runs.length - 1 && ld
          out << { 'pos' => 2 * i + 1, 'kind' => 'flat', 'poly' => ld['outline'].map { |p| p.map(&:to_f) }, 'z' => z1, 'before' => runs[i + 1]['id'] || i + 1 }
        elsif i == runs.length - 1
          out << base.merge('pos' => 2 * i + 1, 'kind' => 'flat', 'u' => [full, 1e6], 'z' => z1)
        end
      end
      out
    end

    # A stair made from faces: every step by its outline, and the floor before and after it.
    def shaped(host)
      @parts ||= {}
      return @parts[:list] if @parts[:host].equal?(host)
      list = host['steps'].each_with_index.map { |s, i| { 'pos' => i, 'kind' => 'shape', 'poly' => s['poly'], 'z' => s['z'][0], 'step' => s, 'g' => host['going'].to_f, 'ramp' => host['ramp'], 'k' => 1 } }
      gate = lambda do |c, pos, u, z|
        a, b = c[0], c[-1]
        v = K.sub(b, a)
        d = K.left(K.unit(v))
        { 'pos' => pos, 'kind' => 'flat', 'o' => K.add(a, v, 0.5), 'd' => d, 'w' => K.len(v) / 2, 'u' => u, 'z' => z }
      end
      s, e = host['steps'][0], host['steps'][-1]
      # The front runs with the way up on its left, the back the other way round.
      list << gate.call(s['in'], -1, [-1e6, 0.0], host['ramp'] ? s['z'][0] : 0.0)
      list << gate.call(e['out'].reverse, host['steps'].length, [0.0, 1e6], host['ramp'] ? e['z'][1] : e['z'][0] + e['up'])
      @parts = { host: host, list: list }
      list
    end

    def beside(p, chain)
      chain.each_cons(2).map do |a, b|
        v = K.sub(b, a)
        t = [[K.dot(K.sub(p, a), v) / [K.dot(v, v), 1e-9].max, 0.0].max, 1.0].min
        K.len(K.sub(p, K.add(a, v, t)))
      end.min || K.len(K.sub(p, chain[0]))
    end

    # Along and across, in the plan of a run.
    def local(part, p)
      v = K.sub(p, part['o'])
      [K.dot(v, part['d']), K.dot(v, K.left(part['d']))]
    end

    def spot(o, d, u, v) K.add(K.add(o, d, u), K.left(d), v) end

    # How far a place in plan is from a part. Zero on it.
    def away(part, p)
      if part['poly'] then outside(part['poly'], p)
      else
        u, v = local(part, p)
        a, b = part['u']
        Math.hypot([a - u, u - b, 0.0].max, [v.abs - part['w'], 0.0].max)
      end
    end

    def outside(poly, p)
      inside = false
      near = poly.each_with_index.map do |b, i|
        a = poly[i - 1]
        inside = !inside if (a[1] > p[1]) != (b[1] > p[1]) && p[0] < (b[0] - a[0]) * (p[1] - a[1]) / (b[1] - a[1]) + a[0]
        v = K.sub(b, a)
        t = [[K.dot(K.sub(p, a), v) / [K.dot(v, v), 1e-9].max, 0.0].max, 1.0].min
        K.len(K.sub(p, K.add(a, v, t)))
      end.min
      inside ? 0.0 : near
    end

    # The part under a place, among those from lo to hi in walking order.
    def under(parts, p, lo = -9, hi = 9999)
      parts.select { |q| q['pos'] >= lo && q['pos'] <= hi }.min_by { |q| away(q, p) }
    end

    # ---------- points ----------

    def number(host, i) host['runs'][i]['id'] || i end
    def index(host, id) host['runs'].each_index.find { |i| number(host, i) == id } end

    # Which way the stair turns before run i, in eighths of a circle.
    def bend(host, i)
      a, b = host['runs'][i - 1]['dir'].map(&:to_f), host['runs'][i]['dir'].map(&:to_f)
      k = (Math.atan2(K.cross2(a, b), K.dot(a, b)) / (Math::PI / 4)).round
      k == -4 ? 4 : k
    end

    # Keeps a place in plan by the stair part it is on.
    def anchor(host, p, lo = -9, hi = 9999)
      return { 'at' => p.map { |v| v.to_f.round(3) }, 'i' => (under(parts(host), p, lo, hi) || under(parts(host), p))['pos'] } if host['steps']
      list = parts(host)
      q = under(list, p, lo, hi) || under(list, p)
      if q['poly']
        k = q['poly'].each_index.min_by { |i| K.len(K.sub(q['poly'][i], p)) }
        return { 'c' => q['before'], 'k' => k, 'n' => q['poly'].length, 't' => bend(host, (q['pos'] + 1) / 2) } if K.len(K.sub(q['poly'][k], p)) < 1
        i = (q['pos'] - 1) / 2
        # Which of the two runs it is closer to.
        a, b = host['runs'][i], host['runs'][i + 1]
        far = K.len(K.sub(b['start'].map(&:to_f), p)) < K.len(K.sub(last(a), p))
        return frame(host, far ? i + 1 : i, p, far ? 'a' : 'b')
      end
      i = [(q['pos'] / 2.0).floor, 0].max
      # Asked for the floor itself, and not simply past the end of the stair: that has to be remembered.
      if lo == hi && floor?(q)
        top = q['pos'] > 0
        a = frame(host, i, p, top ? 'b' : 'a')
        return (top ? a['u'] > 0.5 : a['u'] < -0.5) ? a : a.merge('f' => top ? 'top' : 'low')
      end
      frame(host, i, p)
    end

    def floor?(q) q['u'] && q['u'].any? { |v| v.abs > 1e5 } ? true : false end

    def last(q) K.add(q['start'].map(&:to_f), q['dir'].map(&:to_f), K.len(K.sub(q['left'][1][0, 2], q['left'][0][0, 2]))) end

    def frame(host, i, p, e = nil)
      q = host['runs'][i]
      g = [host['going'].to_f, 1.0].max
      w = K.wide(host, q)
      u, v = local({ 'o' => q['start'].map(&:to_f), 'd' => q['dir'].map(&:to_f) }, p)
      full = K.len(K.sub(q['left'][1][0, 2], q['left'][0][0, 2]))
      close = [g * 1.5, 420.0].max
      e ||= u < close && u <= full / 2 ? 'a' : full - u < close ? 'b' : 'm'
      s = v.abs < w / 3 ? 'c' : v > 0 ? 'l' : 'r'
      { 'r' => number(host, i), 'e' => e, 'u' => (e == 'a' ? u : e == 'b' ? u - full : u / g).round(6), 's' => s, 'v' => (v - { 'l' => w, 'r' => -w, 'c' => 0.0 }[s]).round(3) }
    end

    # => [place in plan, its position in walking order], or nil when that part is gone.
    def place(host, a)
      return host['steps'] && a['i'] <= host['steps'].length ? [a['at'].map(&:to_f), a['i']] : nil if a['at']
      return nil if host['steps']
      if a['c']
        i = index(host, a['c'])
        ld = i && i > 0 && host['landings'][i - 1]
        return nil unless ld && ld['outline'].length == a['n'] && bend(host, i) == a['t']
        return [ld['outline'][a['k']].map(&:to_f), 2 * i - 1]
      end
      i = index(host, a['r'])
      return nil unless i
      q = host['runs'][i]
      w = K.wide(host, q)
      full = K.len(K.sub(q['left'][1][0, 2], q['left'][0][0, 2]))
      u = case a['e']
          when 'a' then a['u']
          when 'b' then full + a['u']
          else [a['u'] * host['going'].to_f, full].min
          end
      v = a['v'] + { 'l' => w, 'r' => -w, 'c' => 0.0 }[a['s']].to_f
      return [spot(q['start'].map(&:to_f), q['dir'].map(&:to_f), u, v), a['f'] == 'top' ? 2 * i + 1 : 2 * i - 1] if a['f']
      [spot(q['start'].map(&:to_f), q['dir'].map(&:to_f), u, v), u < -0.5 ? 2 * i - 1 : u > full + 0.5 ? 2 * i + 1 : 2 * i]
    end

    # A word of warning when a path goes on beyond the stair, where there may be no floor. Nil when it does not.
    def past(host, path)
      list = parts(host)
      first, last = list.map { |q| q['pos'] }.minmax
      own = list.reject { |q| q['u'] && q['u'].any? { |v| v.abs > 1e5 } }
      out = path.map { |a| place(host, a) }.compact.select { |p, _| own.map { |q| away(q, p) }.min > 150 }
      return if out.empty? || own.empty?
      top = out.any? { |_, pos| pos >= last }
      low = out.any? { |_, pos| pos <= first }
      where = top && low ? 'both floors' : top ? 'the upper floor' : low ? 'the lower floor' : 'the nearest step or landing'
      "It goes on past the stair, level with #{where}. Without a floor there its posts hang in the air: erase that part of the line to end it at the stair."
    end

    # The path a railing has before anyone changes it: the edge of the stair.
    def nodes(host, side, skip = [], more = 0.0)
      segs = K.stair_path(host, side, more)
      return [] if segs.empty?
      out = segs.each_with_index.map do |s, i|
        a = mark(host, s['a'], s['z0'] || s['a'][2])
        skip.include?(i) ? a.merge('x' => true) : a
      end
      out << mark(host, segs[-1]['b'], segs[-1]['b'][2])
      host['steps'] ? thin(host, out) : out
    end

    # Without the points in the middle of a straight part.
    def thin(host, path)
      i = 1
      while i < path.length - 1
        a, b, c = path[i - 1, 3].map { |x| place(host, x)[0] }
        same = (path[i - 1]['x'] ? true : false) == (path[i]['x'] ? true : false)
        same && K.dot(K.unit(K.sub(b, a)), K.unit(K.sub(c, b))) > 0.99999 ? path.delete_at(i) : i += 1
      end
      path
    end

    # A point of that edge belongs to the part at its own height.
    def mark(host, p, _z)
      best = parts(host).select { |q| away(q, K.plan(p)) < 1 }
      return anchor(host, K.plan(p)) if best.empty?
      q = best.min_by { |x| [(height(x, K.plan(p)) - p[2]).abs.round(1), x['poly'] ? 1 : 0] }
      anchor(host, K.plan(p), q['pos'], q['pos'])
    end

    def height(part, p)
      if part['step']
        s = part['step']
        a, b = beside(p, s['in']), beside(p, s['out'])
        t = a + b < 1e-6 ? 0.0 : a / (a + b)
        return s['z'][0] + (s['z'][1] - s['z'][0]) * t if part['ramp']
        t = [1 - b / part['g'], 0.0].max if s['land']
        return s['z'][0] + s['up'] * t
      end
      return part['z'] unless part['k']
      u = [[local(part, p)[0], part['u'][0]].max, part['u'][1]].min
      part['z'] + u * part['k']
    end

    # ---------- the line over the stair ----------

    # Straight parts of the path in plan. Points on stair parts that are gone are passed over.
    def legs(host, path)
      list = path.map { |a| (q = place(host, a)) && [q[0], q[1], a['x']] }.compact
      list = list.each_with_object([]) { |q, o| o << q if o.empty? || K.len(K.sub(q[0], o[-1][0])) > 1 }
      raise 'The parts of the stair its path was on are gone. Put the path back on the edge of the stair.' if list.length < 2
      list.each_cons(2).map { |a, b| { 'a' => a[0], 'b' => b[0], 'at' => [a[1], b[1]].minmax, 'x' => a[2] ? true : false } }
    end

    # Moves the path sideways and lays it over the stair. => parts for Kernel.layout.
    # A part that can not be walked raises, unless loose is given: then it is left out and named there.
    def drape(host, legs, off, loose = nil)
      way = lambda { |a, b| K.dot(K.unit(K.sub(a['b'], a['a'])), K.unit(K.sub(b['b'], b['a']))) }
      legs.each_cons(2) { |a, b| raise 'The path turns back on itself.' if way[a, b] < -0.98 && !a['x'] && !b['x'] }
      list = parts(host)
      # Over an opening nothing is built, so what is on both sides of it has no corner there.
      moved = legs.slice_when { |a, b| (a['x'] || b['x']) && way[a, b] < -0.7 }.flat_map do |some|
        K.pieces(some.map { |l| { 'a' => l['a'] + [0.0], 'b' => l['b'] + [0.0], 'k' => 'line', 'from' => l } }, off, false)
      end
      raise 'The path is too short for this offset.' if moved.empty?
      out = moved.flat_map do |m|
        leg = m[:s]['from']
        # Along a floor it stays on that floor, whatever part of the stair is nearer.
        room = leg['at'][0] == leg['at'][1] && list.any? { |q| q['pos'] == leg['at'][0] && floor?(q) } ? 0 : 1
        over(list, m[:p], m[:q], leg['at'][0] - room, leg['at'][1] + room).map { |s| s.merge('skip' => leg['x'], 'leg' => legs.index { |l| l.equal?(leg) }, 'laid' => true) }
      end
      out = Carry.level(host, legs, out) if host['steps']
      step = [host['riser'].to_f * 1.6, 60.0].max
      out.each_cons(2) do |a, b|
        next if a['skip'] || b['skip'] || b['round'] && a['round'] || (b['a'][2] - a['b'][2]).abs <= step
        why = 'The path would jump from one run to another there. Take it round by the landing.'
        raise why unless loose
        loose[b['leg']] = why
      end
      out
    end

    # One straight line, divided where it goes from one part of the stair to the next.
    def over(parts, p, q, lo, hi)
      list = parts.select { |x| x['pos'] >= lo && x['pos'] <= hi }
      list = parts if list.empty?
      v = K.sub(q, p)
      len = K.len(v)
      d = K.unit(v)
      at = lambda { |t| K.add(p, d, t) }
      # A run beside the line wins over a landing or floor just as near.
      on = lambda { |t| c = at[t]; list.each_index.min_by { |i| [away(list[i], c).round(4), list[i]['k'] ? 0 : 1] } }
      return crossed(list, p, v, len, d, at) if list.any? { |x| x['step'] }
      n = [(len / 100.0).ceil, 4].max
      marks = [0.0]
      kinds = []
      t0 = len * 1e-4
      k0 = on[t0]
      (1..n).each do |i|
        t1 = i == n ? len * (1 - 1e-4) : len * i / n
        k1 = on[t1]
        while k1 != k0
          a, b = t0, t1
          45.times { m = (a + b) / 2; on[m] == k0 ? a = m : b = m; break if b - a < 1e-5 }
          marks << b
          kinds << k0
          t0 = b + 1e-4
          k0 = on[[t0, t1].min]
          break if t0 >= t1
        end
        t0 = t1
        k0 = k1
      end
      kinds << k0
      marks << len
      segs = kinds.each_with_index.map { |k, i| [k, marks[i], marks[i + 1]] }
      # Slivers of a millimetre or two at a joint belong to their neighbour.
      segs = segs.each_with_object([]) do |s, o|
        if o.any? && (s[2] - s[1] < 2 || s[0] == o[-1][0]) then o[-1][2] = s[2]
        elsif o.any? && o[-1][2] - o[-1][1] < 2 then o[-1] = [s[0], o[-1][1], s[2]]
        else o << s
        end
      end
      segs.map { |k, a, b| piece(list[k], at[a], at[b], d, b - a) }
    end

    # The same over a stair made from faces, divided at every outline the line crosses.
    def crossed(list, p, v, len, d, at)
      cuts = [0.0, len]
      list.each do |x|
        lines = x['poly'] ? x['poly'].each_with_index.map { |b, i| [x['poly'][i - 1], b] } : [[spot(x['o'], x['d'], 0, x['w']), spot(x['o'], x['d'], 0, -x['w'])]]
        lines.each do |a, b|
          e = K.sub(b, a)
          k = K.cross2(d, e)
          next if k.abs < 1e-9
          t = K.cross2(K.sub(a, p), e) / k
          s = K.cross2(K.sub(a, p), d) / k
          cuts << t if t > 1 && t < len - 1 && s > -0.01 && s < 1.01
        end
        cuts << len - x['g'] if x['step'] && x['step']['land'] && len > x['g'] * 1.2 && beside(at[len], x['step']['out']) < 1 && away(x, at[len - x['g']]) < 1
      end
      _ = v
      cuts = cuts.sort.each_with_object([]) { |t, o| o << t if o.empty? || t - o[-1] > 1 }
      cuts[-1] = len
      cuts.each_cons(2).map { |a, b| piece(under(list, at[(a + b) / 2]), at[a], at[b], d, b - a) }
    end

    def piece(part, a, b, d, len)
      za, zb = height(part, a), height(part, b)
      s = { 'a' => a + [za], 'b' => b + [zb], 'k' => 'flat' }
      return (za - zb).abs < 0.01 ? s : s.merge(part['ramp'] ? { 'k' => 'line' } : { 'k' => 'tread', 'floor' => part['z'] }) if part['step']
      return s unless part['k']
      return s.merge('k' => 'ramp', 'z0' => za) if part['kind'] == 'ramp'
      u = local(part, a)[0]
      c = K.dot(d, part['d'])
      s = s.merge('g' => part['g'], 'r' => part['r'], 'z0' => part['z0'], 'n' => part['n'], 'u0' => u)
      _ = len
      c > 0.99999 ? s.merge('k' => 'run', 'no' => part['pos'] / 2) : s.merge('k' => 'step', 'du' => c)
    end

    # ---------- changing it ----------

    # A place near an edge, the centre line, an end, a corner or in line with a neighbour goes there.
    # => [place, what it was put on or nil]
    def snap(host, p, beside = [], lo = -9, hi = 9999)
      list = parts(host)
      if host['steps']
        c = host['steps'].flat_map { |s| [s['in'][0], s['in'][-1], s['out'][0], s['out'][-1]] }.min_by { |x| K.len(K.sub(x, p)) }
        return [c, 'corner of a step'] if K.len(K.sub(c, p)) < SNAP / 2
        near = host['sides'].flat_map { |k, l| l.map { |a, b| v = K.sub(b, a); t = [[K.dot(K.sub(p, a), v) / [K.dot(v, v), 1e-9].max, 0.0].max, 1.0].min; [K.add(a, v, t), k] } }.min_by { |x, _| K.len(K.sub(x, p)) }
        return near && K.len(K.sub(near[0], p)) < SNAP ? [near[0], "#{near[1]} edge"] : [p, nil]
      end
      c = list.select { |x| x['poly'] && x['pos'] >= lo && x['pos'] <= hi }.flat_map { |x| x['poly'] }.min_by { |x| K.len(K.sub(x, p)) }
      return [c, 'corner of the landing'] if c && K.len(K.sub(c, p)) < SNAP
      q = under(list, p, lo, hi)
      return [p, nil] unless q
      i = q['poly'] ? (q['pos'] - 1) / 2 : [(q['pos'] / 2.0).floor, 0].max
      run = host['runs'][i]
      o = run['start'].map(&:to_f)
      d = run['dir'].map(&:to_f)
      w = K.wide(host, run)
      full = K.len(K.sub(run['left'][1][0, 2], run['left'][0][0, 2]))
      u, v = local({ 'o' => o, 'd' => d }, p)
      near = beside.map { |b| local({ 'o' => o, 'd' => d }, b) }
      across = [[w, 'left edge'], [-w, 'right edge'], [0.0, 'centre line']] + near.map { |b| [b[1], 'in line'] }
      along = [[0.0, 'first step'], [full, 'top of the run']] + near.map { |b| [b[0], 'square'] }
      a = across.map { |x, t| [(x - v).abs, x, t] }.min_by(&:first)
      b = along.map { |x, t| [(x - u).abs, x, t] }.min_by(&:first)
      v = a[1] if a[0] < SNAP
      u = b[1] if b[0] < SNAP
      said = [a[0] < SNAP ? a[2] : nil, b[0] < SNAP ? b[2] : nil].compact.uniq
      [spot(o, d, u, v), said.empty? ? nil : said.join(', ')]
    end

    # When two stairs became one, the upper one's runs got new numbers. was, now: the stairs before
    # and after. Where the steps simply carried on, its first run is now the end of a longer one.
    def renumber(path, map, was, now)
      path.map do |a|
        key = a['c'] ? 'c' : 'r'
        id = map.fetch(a[key].to_s, a[key])
        b = a.merge(key => id)
        i, j = index(was, a[key]), index(now, id)
        more = i && j && key == 'r' ? now['runs'][j]['risers'].to_i - was['runs'][i]['risers'].to_i : 0
        next b unless more > 0 && b['e'] != 'b'
        b.merge('e' => 'm', 'u' => (b['e'] == 'a' ? b['u'] / now['going'].to_f : b['u']) + more)
      end
    end

    # A landing was put in or taken out, so runs were divided or joined. Points stay where they were.
    def adopt(path, was, now)
      if now['steps'] || was['steps']
        return path unless now['steps']
        return path if was['steps'] && was['steps'].map { |s| s['poly'] } == now['steps'].map { |s| s['poly'] }
        return was['steps'] ? Carry.path(path, was, now) : path.map { |a| a['at'] ? anchor(now, a['at'].map(&:to_f)).merge(a['x'] ? { 'x' => true } : {}) : a }
      end
      old = was['runs'].each_index.map { |i| number(was, i) }
      new = now['runs'].each_index.map { |i| number(now, i) }
      (new - old).each do |id|
        i = new.index(id)
        path = divided(path, new[i - 1], id, now['runs'][i - 1]['risers'].to_i) if i > 0 && old.include?(new[i - 1])
      end
      (old - new).each do |id|
        i = old.index(id)
        before = old[0...i].reverse.find { |k| new.include?(k) }
        path = joined(path, before, id, was['runs'][i - 1]['risers'].to_i) if before
      end
      path
    end

    def divided(path, id, fresh, n)
      out = []
      path.each do |a|
        far = a['r'] == id && (a['e'] == 'b' || (a['e'] == 'm' && a['u'] > n - 1))
        b = far ? a.merge('r' => fresh).merge(a['e'] == 'm' ? { 'u' => [a['u'] - n, 0.0].max } : {}) : a
        z = out[-1]
        # Along the run in one line: it goes along the new landing too.
        if far && z && z['r'] == id && z['s'] == a['s'] && (z['v'] - a['v']).abs < 1
          edge = { 'u' => 0.0, 's' => a['s'], 'v' => a['v'] }.merge(z['x'] ? { 'x' => true } : {})
          out << edge.merge('r' => id, 'e' => 'b') << edge.merge('r' => fresh, 'e' => 'a')
        end
        out << b
      end
      out
    end

    def joined(path, id, gone, n)
      path.map do |a|
        if a['r'] == id && a['e'] == 'b' && path.any? { |b| b['r'] == gone } then nil
        elsif a['r'] == gone && a['e'] == 'a' && path.any? { |b| b['r'] == id } then nil
        elsif a['r'] == gone && a['e'] != 'b' then a.merge('r' => id, 'e' => 'm', 'u' => n + (a['e'] == 'm' ? a['u'] : 0.0))
        elsif a['r'] == gone then a.merge('r' => id)
        else a
        end
      end.compact
    end

    # The part of a path that is on some of the runs.
    def only(path, runs) path.select { |a| runs.include?(a['c'] || a['r']) } end
  end
end
