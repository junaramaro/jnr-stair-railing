module JNRStair
  # A stair or ramp that follows a drawn line: a run on every straight part and a landing at every
  # corner. Millimetres, no SketchUp calls.
  module Along
    K = Kernel
    CLOSE = [0.85, 1.25].freeze # how far a step may be from the type's to fit the line by itself

    module_function

    # pts: the line in plan, from the bottom up. base: the settings to use, without runs.
    # fit: true to make the steps fit the line, false to keep the type's step, nil to choose.
    # => { 'spec', 'origin' => [x, y], 'dir' => [x, y], 'fits' => can it fit, 'fit' => does it, 'notes' => [...] }
    def make(pts, base, type, fit = nil)
      line = tidy(pts)
      raise 'The line is too short.' if line.length < 2
      base = base.merge('complete' => true)
      dirs = line.each_cons(2).map { |a, b| u = K.sub(b, a); l = Math.hypot(*u); [u[0] / l, u[1] / l] }
      turns = dirs.each_cons(2).map { |a, b| K.angle(a, b) }
      raise 'The line turns back on itself.' if turns.any? { |t| t.abs > 150 }
      raise 'The line has a curve. Draw one face for each step instead, and use From drawing on those.' if turns.each_cons(2).any? { |a, b| a.abs < 25 && b.abs < 25 && a * b > 0 }
      w = K.width_of(base, type)
      depth = K.landing_depth(type, w)
      shift = { 'left' => -w / 2, 'right' => w / 2 }[base['align']] || 0.0
      legs = divide(aside(line, dirs, shift), turns, w, depth, type, base)
      ramp = K.ramp?(type)
      own = K.going_of(base, type)
      count, = K.solve(type, base['height'])
      best = ramp ? nil : fitting(legs, base, type, count, depth)
      can = !best.nil?
      fit = can && best >= own * CLOSE[0] && best <= own * CLOSE[1] if fit.nil?
      fit &&= can
      g = fit ? best : own
      base = base.merge('going' => g.round(3)) unless ramp || (g - type['going']).abs < 0.05
      g = K.going_of(base, type)
      list, left = place(legs, base, type, g, count, depth)
      raise 'The line is too short for one step.' if list.empty?
      notes = []
      last = list[-1]
      if left > 0
        limit = K.longest(type, K.solve(type, base['height'])[1], count)
        k = [limit - last[:n], left].min
        last[:n] += k
        left -= k
        more = []
        while left > 0
          k = [limit, left].min
          more << { 'n' => k, 'turn' => 0.0 }
          left -= k
        end
        ends = last[:at] + long(last[:n], g, ramp) + more.map { |x| depth + long(x['n'], g, ramp) }.inject(0.0, :+) + ((tail = K.tail(base, type)) ? tail['len'] : 0)
        notes << "The line is too short: the #{Plan.word(type)} goes on #{size(ends - legs[last[:leg]][:len])} past its end."
      else
        rest = legs.last[:len] - (last[:leg] == legs.length - 1 ? last[:at] + long(last[:n], g, ramp) : 0) + (last[:leg] + 1...legs.length - 1).map { |i| legs[i][:len] }.inject(0.0, :+)
        notes << "It ends #{size(rest)} before the end of the line." if rest > [g, 50.0].max * 1.05
      end
      if ramp && notes.any? && list.length
        run = legs.map { |x| x[:len] }.inject(:+) - depth * [(base['height'] / type['flight'] - 1e-6).floor, 0].max * (type['flight'] > 0 ? 1 : 0)
        notes << "To fit the line it would be 1 in #{(run / base['height']).round(1)}." if run / base['height'] >= 2
      end
      spec = build(list, base, type, dirs[0], legs)
      spec = spec.merge('runs' => spec['runs'] + more) if more && more.any?
      spec = K.rebalance(spec, type)
      lay = K.layout(spec, type)
      why, warn = Plan.trouble(lay, type)
      raise why if why
      { 'spec' => spec, 'origin' => line[0], 'dir' => dirs[0], 'fits' => can, 'fit' => fit ? true : false, 'notes' => notes + [warn].compact, 'going' => lay['going'] }
    end

    def size(mm) mm >= 1000 ? "#{(mm / 1000).round(2)} m" : "#{mm.round} mm" end
    def long(n, g, ramp) (ramp ? n : n - 1) * g end

    # Without repeated points and points on a straight part.
    def tidy(pts)
      out = pts.map { |p| p[0, 2].map(&:to_f) }.each_with_object([]) { |p, o| o << p if o.empty? || Math.hypot(*K.sub(p, o[-1])) > 1 }
      i = 1
      while i < out.length - 1
        a, b, c = out[i - 1, 3]
        v = K.sub(c, a)
        off = K.cross(v, K.sub(b, a)).abs / [Math.hypot(*v), 1e-9].max
        off < 1 && K.dot(K.sub(b, a), K.sub(c, b)) > 0 ? out.delete_at(i) : i += 1
      end
      out
    end

    # The line moved sideways, so that it can be an edge of the stair instead of its middle.
    def aside(line, dirs, by)
      return line if by.abs < 0.01
      line.each_with_index.map do |p, i|
        a = dirs[[i - 1, 0].max]
        b = dirs[[i, dirs.length - 1].min]
        q = K.add(p, K.left(b), by)
        (i.zero? || i == line.length - 1 ? nil : K.meet(K.add(p, K.left(a), by), a, q, b)) || q
      end
    end

    # The room for steps on each straight part, between the landings at its ends. A short part
    # between two corners belongs to one landing.
    def divide(line, turns, w, depth, type, base)
      took = turns.map { |t| h = Math.tan(t.abs * Math::PI / 360); w * h / 2 + [(depth - w * h) / 2, 0.0].max }
      step = K.ramp?(type) ? K::RAMP_UNIT : K.going_of(base, type)
      n = line.length - 1
      legs = (0...n).map do |i|
        a, b = line[i], line[i + 1]
        v = K.sub(b, a)
        l = Math.hypot(*v)
        d = v.map { |x| x / l }
        s = i.zero? ? 0.0 : took[i - 1]
        e = i == n - 1 ? 0.0 : took[i]
        { from: K.add(a, d, s), d: d, len: l - s - e }
      end
      legs.each_with_index do |x, i|
        next if x[:len] >= step * 0.6
        raise "The #{i.zero? ? 'first' : 'last'} part of the line is too short for a step and a landing." if i.zero? || i == n - 1
        x[:none] = true
      end
      legs.reject { |x| x[:none] }
    end

    # Fills the parts one after the other. => [runs, steps left over]
    def place(legs, base, type, g, count, depth)
      ramp = K.ramp?(type)
      r = K.solve(type, base['height'])[1]
      left = count
      out = []
      legs.each_with_index do |x, i|
        at = 0.0
        while left > 0
          most = ((x[:len] - at) / g + 1e-4).floor
          n = [most + (ramp ? 0 : 1), K.longest(type, r, count), left].min
          n -= 1 if n == left && n > most && K.last?(base, type) # its last step needs room too
          break if n < 1 || (n == 1 && !ramp && at > 0)
          out << { leg: i, at: at, n: n }
          left -= n
          at += long(n, g, ramp) + depth
          break if type['flight'] <= 0 || at + g > x[:len]
        end
      end
      [out, left]
    end

    # The deepest step with which every step has a place on the line.
    def fitting(legs, base, type, count, depth)
      lo, hi = K::LIMITS['going'].map(&:to_f)
      ok = lambda { |g| place(legs, base, type, g, count, depth)[1].zero? }
      return nil unless ok[lo]
      return hi if ok[hi]
      50.times { m = (lo + hi) / 2; ok[m] ? lo = m : hi = m }
      lo >= K::LIMITS['going'][0] ? (lo - 0.001).floor(2) : nil
    end

    # Runs that start exactly where they are on the line.
    def build(list, base, type, dir, legs)
      see = lambda { |v| [K.dot(v, dir), K.dot(v, K.left(dir))] }
      o = legs[0][:from]
      runs = []
      list.each_with_index do |q, i|
        x = legs[q[:leg]]
        if i.zero?
          runs << { 'n' => q[:n], 'turn' => 0.0 }
          next
        end
        lay = K.layout(base.merge('runs' => runs), type)
        e = lay['runs'].last
        shift = lay['runs'].first['s']
        s = K.add(see[K.sub(K.add(x[:from], x[:d], q[:at]), o)], shift)
        turn = K.angle(e['d'], see[x[:d]])
        turn = turn.round.to_f if (turn - turn.round).abs < 0.02
        turn = 180.0 * (Plan.part(s, e['e'], e['d'])[1] < 0 ? -1 : 1) if turn.abs > 179.9
        run = { 'n' => q[:n], 'turn' => turn }
        usual, = Plan.start_of(base.merge('runs' => runs + [run]), type, i)
        off = Plan.part(s, e['e'], e['d'])
        run['offset'] = off.map { |v| v.round(2) } if Math.hypot(*K.sub(usual, s)) > 1
        runs << run
      end
      base.merge('runs' => runs)
    end

    # A plain rectangle is one straight run along its longer side. => [line, width] or nil
    def rectangle(poly)
      return nil unless poly.length == 4
      e = poly.each_with_index.map { |b, i| K.sub(b, poly[i - 1]) }
      return nil if e.each_with_index.any? { |v, i| (K.dot(v, e[i - 1]) / Math.hypot(*v) / Math.hypot(*e[i - 1])).abs > 0.005 }
      i = Math.hypot(*e[1]) >= Math.hypot(*e[0]) ? 1 : 0
      m = lambda { |a, b| Shape.mid(a, b) }
      # Edge i goes from corner i - 1 to corner i.
      [[m[poly[i - 1], poly[i - 2]], m[poly[i], poly[(i + 1) % 4]]], Math.hypot(*e[i - 1])]
    end
  end
end
