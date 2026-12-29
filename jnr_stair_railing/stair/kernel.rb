module JNRStair
  # Pure stair geometry in millimetres. The first run starts at the origin and
  # goes along +x; z = 0 is the base. No SketchUp calls here.
  module Kernel
    TYPE_DEFAULTS = {
      'mode' => 'fit', 'riser' => 175.0, 'going' => 280.0, 'width' => 1200.0, 'waist' => 150.0,
      'landing_t' => 150.0, 'landing_depth' => 0.0, 'gap' => 100.0, 'nosing' => 25.0, 'top_tread' => false,
      'calc' => false, 'calc_r' => 2.0, 'calc_g' => 1.0, 'calc_target' => 630.0, 'calc_min' => 550.0, 'calc_max' => 700.0,
      'calc_round' => 5.0, 'mat_tread' => '', 'mat_riser' => '', 'mat_struct' => '', 'mat_nosing' => '',
      'form' => 'stair', 'slope' => 12.0, 'flight' => 0.0,
      'np' => '', 'np_anchor' => 'tb', 'np_x' => 0.0, 'np_y' => 0.0,
      'under' => 'cut', 'toe' => 0.0,
      'ge_bottom' => false, 'ge_top' => false, 'ge_left' => false, 'ge_right' => false,
      'ge_np' => '', 'ge_d' => 300.0, 'ge_w' => 200.0, 'ge_s' => 150.0,
      'kerb_left' => false, 'kerb_right' => false, 'kerb_h' => 105.0, 'kerb_w' => 100.0,
      'build' => 'concrete', 'tread_t' => 40.0, 'riser_on' => false, 'riser_t' => 12.0, 'land_kind' => 'plate',
      'sup_left' => 'stringer', 'sup_right' => 'stringer', 'sup_mid' => 0.0, 'sup_np' => '', 'sup_t' => 12.0, 'sup_h' => 300.0, 'sup_up' => 40.0, 'mat_sup' => '',
      'land_same' => false, 'riser_form' => 'slanted', 'lip' => 40.0, 'riser_join' => 'on', 'nos_left' => false, 'nos_right' => false,
      'sup_top' => 'upright', 'sup_down' => 0.0, 'sup_in_left' => 0.0, 'sup_in_right' => 0.0
    }.freeze
    LAST = { 'last_t' => [50, 1000], 'last_len' => [100, 20_000] }.freeze # the last step at floor level
    FIRST = { 'first_t' => [50, 1000], 'first_len' => [100, 20_000] }.freeze # a step at the level of the lower floor
    LIMITS = { 'riser' => [50, 400], 'going' => [100, 1000], 'width' => [300, 20_000], 'waist' => [50, 1000],
               'landing_t' => [50, 1000], 'landing_depth' => [0, 20_000], 'gap' => [0, 20_000], 'nosing' => [0, 60],
               'calc_r' => [0.1, 10], 'calc_g' => [0.1, 10], 'calc_target' => [100, 10_000], 'calc_min' => [0, 10_000],
               'calc_max' => [0, 10_000], 'calc_round' => [0, 50],
               'slope' => [2, 100], 'flight' => [0, 20_000], 'np_x' => [-500, 500], 'np_y' => [-500, 500],
               'toe' => [0, 1000], 'ge_d' => [50, 2000], 'ge_w' => [50, 2000], 'ge_s' => [0, 1000],
               'kerb_h' => [20, 500], 'kerb_w' => [30, 500],
               'tread_t' => [3, 200], 'riser_t' => [1, 100], 'sup_mid' => [0, 5], 'sup_t' => [3, 500], 'sup_h' => [50, 1000], 'sup_up' => [-300, 500],
               'lip' => [5, 300], 'sup_down' => [0, 1000], 'sup_in_left' => [0, 5000], 'sup_in_right' => [0, 5000] }.freeze
    # What is under the slab. cut: stops at the floor. thick: same thickness to the very end,
    # so it runs on below the floor. flat: solid down to one level. step: the underside has steps too.
    UNDER = %w[cut thick flat step].freeze
    ENDS = %w[ge_bottom ge_top ge_left ge_right].freeze
    RAMP_UNIT = 100.0 # a ramp is measured in short pieces of about this length
    STARTERS = {
      'Concrete public 175 x 280' => {},
      'Concrete home 190 x 255' => { 'riser' => 190.0, 'going' => 255.0, 'width' => 1000.0 },
      'Steel plate stringers 175 x 280' => { 'build' => 'assembled', 'tread_t' => 30.0, 'sup_t' => 12.0, 'sup_h' => 300.0 },
      'Timber closed 180 x 270' => { 'build' => 'assembled', 'riser' => 180.0, 'going' => 270.0, 'width' => 1000.0, 'nosing' => 20.0, 'tread_t' => 32.0, 'riser_on' => true, 'riser_t' => 18.0, 'sup_t' => 40.0, 'sup_h' => 300.0,
                                     'mat_tread' => 'JNR Stair timber', 'mat_riser' => 'JNR Stair timber', 'mat_sup' => 'JNR Stair timber' },
      'Steel central beam 175 x 280' => { 'build' => 'assembled', 'tread_t' => 50.0, 'sup_left' => 'none', 'sup_right' => 'none', 'sup_mid' => 1.0, 'sup_np' => 'Tube 200 x 100', 'mat_tread' => 'JNR Stair timber' },
      'Ramp 1 in 12' => { 'form' => 'ramp', 'slope' => 12.0, 'width' => 1500.0, 'landing_depth' => 1525.0, 'flight' => 760.0, 'nosing' => 0.0, 'under' => 'thick' }
    }.freeze

    module_function

    def clean_type(h)
      # Settings written by a newer version are kept, not dropped.
      t = TYPE_DEFAULTS.merge((h || {}).reject { |k, _| k == 'code' })
      LIMITS.each do |k, (a, b)|
        v = Float(t[k]) rescue TYPE_DEFAULTS[k]
        v = TYPE_DEFAULTS[k] if v.nan? || v.infinite?
        t[k] = [[v, a].max, b].min.to_f
      end
      t['form'] = 'stair' unless t['form'] == 'ramp'
      t['mode'] = 'fit' unless t['mode'] == 'exact'
      t['under'] = 'cut' unless UNDER.include?(t['under'])
      (%w[top_tread calc kerb_left kerb_right riser_on land_same nos_left nos_right] + ENDS).each { |k| t[k] = t[k] ? true : false }
      t['calc_min'], t['calc_max'] = [t['calc_min'], t['calc_max']].sort
      %w[mat_tread mat_riser mat_struct mat_nosing np np_anchor ge_np sup_np mat_sup].each { |k| t[k] = t[k].to_s }
      t['build'] = 'concrete' unless t['build'] == 'assembled'
      t['land_kind'] = 'plate' unless t['land_kind'] == 'slab'
      %w[sup_left sup_right].each { |k| t[k] = 'none' unless %w[none stringer carriage].include?(t[k]) }
      t['sup_mid'] = t['sup_mid'].round.to_f
      t['riser_form'] = 'slanted' unless t['riser_form'] == 'straight'
      t['riser_join'] = 'on' unless t['riser_join'] == 'behind'
      t['sup_top'] = 'upright' unless t['sup_top'] == 'level'
      t['landing_t'] = t['waist'] if t['land_same']
      t['under'] = 'cut' if t['under'] == 'step' && t['form'] == 'ramp'
      t['nosing'] = [t['nosing'], t['going'] / 3].min
      t
    end

    # A ramp is laid out like a stair of many tiny steps, then built as one slope.
    def ramp?(type) type['form'] == 'ramp' end

    # Put together from treads and supports, instead of one piece of concrete.
    def built?(type) type['build'] == 'assembled' && !ramp?(type) end

    # => [riser count, riser height, shortfall below the top]
    def solve(type, height)
      h = [height.to_f, 1.0].max
      if ramp?(type)
        n = [(h * type['slope'] / RAMP_UNIT).ceil, 1].max
        return [n, h / n, 0.0]
      end
      m = type['riser']
      if type['mode'] == 'exact'
        n = [(h / m + 1e-6).floor, 1].max
        [n, m, h - n * m]
      else
        n = [(h / m - 1e-6).ceil, 1].max
        [n, h / n, 0.0]
      end
    end

    # The same for a stair, which can keep its own number of steps: a combined stair has its landing at
    # the height where the two met. That number holds until the height or the riser rule changes.
    def steps(spec, type)
      k = spec['steps']
      h = spec['height'].to_f
      if k && !ramp?(type) && type['mode'] != 'exact' && (k['h'].to_f - h).abs < 0.5 && k['n'].to_i > 0 && h / k['n'].to_i <= type['riser'] + 0.5
        return [k['n'].to_i, h / k['n'].to_i, 0.0]
      end
      solve(type, h)
    end

    # The fewest and most risers a stair of this type can have for a height, or nil when the type sets the riser itself.
    def step_range(type, height)
      return nil if ramp?(type) || type['mode'] == 'exact'
      low = [(height / (type['riser'] + 0.5) - 1e-6).ceil, 2].max
      [low, [(height / 80.0).floor, low].max]
    end

    # Run depth from the rule a x riser + b x depth = target, never under the type's minimum.
    def calc_going(type, height, riser = nil)
      return 0.0 if ramp?(type) || !type['calc']
      r = riser || solve(type, height)[1]
      g = (type['calc_target'] - type['calc_r'] * r) / type['calc_g']
      step = type['calc_round']
      g = (g / step).round * step if step > 0
      [[g, type['going']].max, LIMITS['going'][1].to_f].min
    end

    def going_of(spec, type)
      return solve(type, spec['height'])[1] * type['slope'] if ramp?(type)
      g = spec['going'].to_f
      g > 0 ? [[g, LIMITS['going'][0]].max, LIMITS['going'][1]].min.to_f : type['going']
    end

    # Whether the stair makes its last step itself, level with the upper floor. Off: the floor is the last step.
    # Every stair says so for itself. The type only says how a new one starts.
    def last?(spec, type)
      return false if ramp?(type)
      own = spec['last']
      own.is_a?(Hash) ? own['on'] == true : type['top_tread']
    end

    # That step: { 't' => how thick, 'len' => how far it goes in from the edge of the floor }, or nil.
    # What was not set: as thick as a landing, and as long as any other step.
    def tail(spec, type)
      return unless last?(spec, type)
      own = spec['last'] || {}
      at = lambda { |k, lim, other| v = own[k].to_f; v > 0 ? [[v, LAST[lim][0]].max, LAST[lim][1]].min.to_f : other }
      { 't' => built?(type) ? Assembled.landing_t(type) : at.call('t', 'last_t', type['landing_t']), 'len' => at.call('len', 'last_len', going_of(spec, type)) }
    end

    # The same at the bottom: a stair can start with a step to stand on, level with the lower floor. Only when asked.
    def head(spec, type)
      own = spec['first']
      return if ramp?(type) || !own.is_a?(Hash) || own['on'] != true
      at = lambda { |k, lim, other| v = own[k].to_f; v > 0 ? [[v, FIRST[lim][0]].max, FIRST[lim][1]].min.to_f : other }
      { 't' => built?(type) ? type['tread_t'] : at.call('t', 'first_t', type['landing_t']), 'len' => at.call('len', 'first_len', going_of(spec, type)) }
    end

    # The same stair with that step as one more landing, and an empty run after it. So it is made, joined to the
    # steps and given its edges in the same way as any landing.
    def whole(lay)
      l = lay['last']
      return lay unless l
      q = lay['runs'].last
      z = q['z1']
      lay.merge('runs' => lay['runs'] + [{ 'id' => nil, 's' => add(q['e'], q['d'], l['depth']), 'e' => add(q['e'], q['d'], l['depth']), 'd' => q['d'], 'w' => q['w'], 'n' => 0, 'first' => q['first'] + q['n'],
                                          'z0' => z, 'z1' => z, 'len' => 0.0, 'under' => q['under'], 'end' => true }],
                'landings' => lay['landings'] + [l], 'last' => nil)
    end

    def rule(type, riser, going)
      type['calc_r'] * riser + type['calc_g'] * going
    end

    def add(a, b, k = 1.0) [a[0] + b[0] * k, a[1] + b[1] * k] end
    def sub(a, b) [a[0] - b[0], a[1] - b[1]] end
    def dot(a, b) a[0] * b[0] + a[1] * b[1] end
    def cross(a, b) a[0] * b[1] - a[1] * b[0] end
    def left(d) [-d[1], d[0]] end
    def rot(d, deg)
      a = deg * Math::PI / 180
      c = Math.cos(a)
      s = Math.sin(a)
      v = [d[0] * c - d[1] * s, d[0] * s + d[1] * c]
      v.map { |x| (x - x.round).abs < 1e-12 ? x.round.to_f : x }
    end

    def meet(p, d, q, e)
      k = cross(d, e)
      return nil if k.abs < 1e-6
      add(p, d, cross(sub(q, p), e) / k)
    end

    def u_turn?(turn) turn.to_f.abs >= 179.9 end

    def landing_depth(type, width)
      type['landing_depth'] > 0 ? type['landing_depth'] : width
    end

    # Where the next run starts, and the landing outline between the two runs.
    # e, d: end centre and direction of the previous run. Outline starts at a
    # point from which the whole outline is visible.
    # w: how wide the stair is. wa, wb: the same for the two runs, where they have a width of their own.
    def turn_from(e, d, run, w, depth, type, wa = w, wb = w)
      turn = run['turn'].to_f
      depth = run['depth'].to_f if run['depth'] # this landing was lined up with something
      l = left(d)
      if run['offset']
        f, s = run['offset']
        st = add(add(e, d, f.to_f), l, s.to_f)
        d2 = rot(d, turn)
        l2 = left(d2)
        if (poly = squared(e, d, st, d2, depth, turn, wa, wb))
          reach = poly.map { |p| sub(p, e) }.select { |p| dot(p, l).abs < wa / 2 + 1 }.map { |p| dot(p, d) }.max || depth
          return [st, d2, poly, [[reach, 0.0].max, depth].min]
        end
        pts = [1, -1].flat_map do |k|
          a = add(e, l, k * wa / 2)
          b = add(st, l2, k * wb / 2)
          [a, add(a, d, depth), b, add(b, d2, -depth)]
        end
        poly = hull(pts)
        # Close together, that would reach into one of the runs, so it is cut to fit between them.
        if [[e, [-d[0], -d[1]], wa], [st, d2, wb]].any? { |p, v, x| fan(poly).any? { |t| strip(p, v, x).any? { |y| overlap?(t, y) } } }
          poly = stretched(e, d, st, d2, w, depth, turn, type, wa, wb) || between(e, d, st, d2, wa, depth, turn, wb) || poly
        end
        reach = poly.map { |p| sub(p, e) }.select { |p| dot(p, l).abs < wa / 2 + 1 }.map { |p| dot(p, d) }.max || depth
        return [st, d2, poly, [[reach, 0.0].max, depth].min]
      end
      if u_turn?(turn)
        sg = turn > 0 ? 1 : -1
        st = add(e, l, sg * ((wa + wb) / 2 + type['gap']))
        a = add(e, l, -sg * wa / 2)
        b = add(st, l, sg * wb / 2)
        pts = [a, add(a, d, depth), add(b, d, depth), b]
        return [st, [-d[0], -d[1]], tidy(pts), depth]
      end
      sg = turn >= 0 ? 1 : -1
      d2 = rot(d, turn)
      l2 = left(d2)
      half = Math.tan(turn.abs * Math::PI / 360)
      if turn.abs < 2 && (wa - wb).abs > 0.01
        # Straight on, wider or narrower: both in the middle.
        st = add(e, d, depth)
        return [st, d2, tidy([add(e, l, wa / 2), add(e, l, -wa / 2), add(st, l2, -wb / 2), add(st, l2, wb / 2)]), depth]
      end
      ex = [(depth - w * half) / 2, 0.0].max
      p1 = add(e, l, sg * wa / 2)
      q1 = add(e, l, -sg * wa / 2)
      piv = add(p1, d, ex)
      p2 = add(piv, d2, ex)
      st = add(p2, l2, -sg * wb / 2)
      q2 = add(p2, l2, -sg * wb)
      c = meet(q1, d, q2, d2)
      outer = if c.nil? then []
              elsif [wa, wb].max * half > depth && turn.abs > 90.5 then [add(q1, d, depth), add(q2, d2, -depth)]
              else [c]
              end
      poly = tidy([piv, p1, q1] + outer + [q2, p2])
      [st, d2, poly, wa == wb ? [w * half + 2 * ex, depth].min : ahead(poly, e, d, wa)]
    end

    # The landing between two runs that stand apart, with the sides of both carried on until they meet, so it has
    # no slanted corners. Nil when they stand too close for that, or at an unusual angle.
    def squared(e, d, st, d2, depth, turn, wa, wb)
      f, s = dot(sub(st, e), d), dot(sub(st, e), left(d))
      if turn.abs >= 179.9 then return s.abs >= (wa + wb) / 2 - 0.5 ? turned(between(e, d, st, d2, wa, depth, turn, wb)) : nil
      elsif turn.abs < 0.1
        return nil if f < depth - 0.5
        lo, hi = [-wa / 2, s - wb / 2].min, [wa / 2, s + wb / 2].max
        return tidy([[0.0, lo], [f, lo], [f, hi], [0.0, hi]].map { |x, y| add(add(e, d, x), left(d), y) })
      end
      return nil if turn.abs < 30 || turn.abs > 120
      sg = turn >= 0 ? 1 : -1
      l, l2 = left(d), left(d2)
      a, b = add(e, l, sg * wa / 2), add(st, l2, sg * wb / 2)
      u, v = add(e, l, -sg * wa / 2), add(st, l2, -sg * wb / 2)
      inner, outer = meet(a, d, b, d2), meet(u, d, v, d2)
      return nil if [[inner, a, d], [b, inner, d2], [outer, u, d], [v, outer, d2]].any? { |x, y, w| dot(sub(x, y), w) < -0.5 }
      return nil if dot(sub(outer, u), d) < depth - 0.5 || dot(sub(v, outer), d2) < depth - 0.5
      turned(tidy([inner, a, u, outer, v, b]))
    end

    # The same outline, always anticlockwise, from the same corner.
    def turned(poly)
      poly.each_index.map { |i| cross(poly[i - 1], poly[i]) }.inject(0.0, :+) < 0 ? poly.reverse.rotate(-1) : poly
    end

    # How far a run can go on over a landing before any part of its width leaves it.
    def ahead(poly, e, d, w)
      [-0.5, 0.0, 0.5].map { |k| Assembled.reach(poly, add(add(e, left(d), k * (w - 2)), d, 0.5), d) + 0.5 }.min
    end

    # The own outline of a landing, kept as places seen from the end of the run below it. Nil when it no longer
    # meets both runs, or goes over one of them: the landing has its usual shape then.
    def own_outline(q, e, d, st, d2, wa, wb)
      l = left(d)
      poly = tidy(q['outline'].map { |x, y| add(add(e, d, x.to_f), l, y.to_f) })
      return if poly.length < 3 || poly.length > 200
      return unless [[e, l, wa], [st, left(d2), wb]].all? { |p, n, w| [1, -1].all? { |k| c = add(p, n, k * w / 2); poly.each_index.any? { |i| beside?(c, poly[i - 1], poly[i]) } } }
      area = poly.each_index.map { |i| cross(poly[i - 1], poly[i]) }.inject(:+)
      poly = poly.reverse if area < 0
      tris = fan(poly)
      over = [[e, [-d[0], -d[1]], wa], [st, d2, wb]].any? { |p, v, w| strip(p, v, w).any? { |a| tris.any? { |b| overlap?(a, b) } } }
      over || Profile.crossed?(poly) ? nil : poly
    rescue RuntimeError
      nil
    end

    def beside?(p, a, b)
      v = sub(b, a)
      n = dot(v, v)
      return false if n < 1e-6
      t = [[dot(sub(p, a), v) / n, 0].max, 1].min
      sub(p, add(a, v, t)).map(&:abs).max < 1
    end

    def strip(p, v, w) run_plan({ 's' => p, 'e' => add(p, v, w), 'd' => v }, w) end

    # The usual landing for this turn, made longer towards each run. Nil when it would get shorter.
    def stretched(e, d, st, d2, w, depth, turn, type, wa = w, wb = w)
      return nil if turn.abs < 2 || turn.abs > 178
      s0, = turn_from(e, d, { 'turn' => turn }, w, depth, type, wa, wb)
      v = sub(st, s0)
      k = cross(d, d2)
      x = cross(v, d2) / k
      y = cross(d, v) / k
      return nil if x < -0.5 || y < -0.5
      _, _, poly = turn_from(add(e, d, x), d, { 'turn' => turn }, w, depth, type, wa, wb)
      l, l2 = left(d), left(d2)
      far = [[add(e, d, x), l, d, -x], [st, l2, d2, 0.0]]
      # Its corners at the two runs, moved out to where the runs really are.
      poly = poly.map do |p|
        a, n, way, _ = far[0]
        b = add(s0, d, x)
        if [wa / 2, -wa / 2].any? { |h| sub(p, add(a, n, h)).map(&:abs).max < 0.5 } then add(p, way, -x)
        elsif [wb / 2, -wb / 2].any? { |h| sub(p, add(b, l2, h)).map(&:abs).max < 0.5 } then add(p, d2, y)
        else p
        end
      end
      # The inside corner may have been one of them.
      sg = turn >= 0 ? 1 : -1
      inner = meet(add(e, l, sg * wa / 2), d, add(st, l2, sg * wb / 2), d2)
      i = inner && poly.index { |p| sub(p, add(e, l, sg * wa / 2)).map(&:abs).max < 0.5 }
      return tidy(poly) unless i && poly.none? { |p| sub(p, inner).map(&:abs).max < 0.5 }
      tidy([inner] + poly.rotate(i))
    end

    # A landing between two runs whose ends are closer than the landing is deep, or not level
    # with each other. Nil when nothing sensible fits.
    def between(e, d, st, d2, w, depth, turn, wb = w)
      l = left(d)
      at = lambda { |x, y| add(add(e, d, x), l, y) }
      if turn.abs >= 170
        f, s = dot(sub(st, e), d), dot(sub(st, e), l)
        g = s >= 0 ? 1 : -1
        far = [f, 0.0].max + depth
        inner, near = g * w / 2, s - g * wb / 2
        # Starts at the inside corner, from which all of it can be seen.
        inside = f > 0 ? at[f, inner] : at[0, near]
        pts = [inside, at[0, inner], at[0, -inner], at[far, -inner], at[far, s + g * wb / 2], at[f, s + g * wb / 2], at[f, near]]
        return tidy(pts)
      end
      l2 = left(d2)
      pts = [1, -1].flat_map { |k| a, b = k * w / 2, k * wb / 2; [add(e, l, a), add(add(e, l, a), d, depth), add(st, l2, b), add(add(st, l2, b), d2, -depth)] }
      poly = clip(clip(hull(pts), e, d), st, [-d2[0], -d2[1]])
      poly.length < 3 ? nil : tidy(poly)
    end

    # The part of a convex outline on the side of a line through p that v points to.
    def clip(poly, p, v)
      poly.each_with_index.flat_map do |b, i|
        a = poly[i - 1]
        x, y = dot(sub(a, p), v), dot(sub(b, p), v)
        out = []
        out << add(a, sub(b, a), x / (x - y)) if (x > 1e-6 && y < -1e-6) || (x < -1e-6 && y > 1e-6)
        out << b if y >= -1e-6
        out
      end
    end

    # Drops repeated points, in-line points and zero-width spikes, keeping the first real corner first.
    def tidy(pts)
      out = pts.dup
      loop do
        n = out.length
        i = (0...n).find do |k|
          a = out[k - 1]
          b = out[k]
          c = out[(k + 1) % n]
          sub(b, a).map(&:abs).max < 0.01 || cross(sub(b, a), sub(c, b)).abs < 0.5
        end
        break unless i && n > 3
        out.delete_at(i)
      end
      out
    end

    def hull(pts)
      s = pts.map { |p| [p[0].round(4), p[1].round(4)] }.uniq.sort
      half = lambda do |list|
        list.each_with_object([]) do |p, h|
          h.pop while h.length > 1 && cross(sub(h[-1], h[-2]), sub(p, h[-1])) <= 1e-6
          h << p
        end
      end
      half.call(s)[0..-2] + half.call(s.reverse)[0..-2]
    end

    def width_of(spec, type)
      w = spec['width'].to_f
      w > 0 ? [w, LIMITS['width'][0].to_f].max : type['width']
    end

    # The type with the rise after which this stair or ramp gets a landing, when it has its own. 0 is never.
    def rested(type, spec) spec['flight'].nil? ? type : type.merge('flight' => [spec['flight'].to_f, 0.0].max) end

    # Gives a stair or ramp another rise between landings (nil is that of its type). Landings that were only there
    # because of the old one go away, and long runs are divided. Landings somebody drew stay.
    def rest_at(spec, type, rise)
      full = longest(rested(type, spec), steps(spec, type)[1], 1_000_000)
      runs = spec['runs'].map(&:dup).each_with_object([]) do |q, out|
        plain = q['turn'].to_f.zero? && (q.keys - %w[n turn id]).empty?
        if out.any? && plain && out[-1]['last'] == full then out[-1].merge!('n' => out[-1]['n'] + q['n'], 'last' => q['n'])
        else out << q.merge('last' => q['n'])
        end
      end
      spec = rise.nil? ? spec.reject { |k, _| k == 'flight' } : spec.merge('flight' => rise.to_f)
      most = longest(rested(type, spec), steps(spec, type)[1], 1_000_000)
      runs = runs.map { |q| q.reject { |k, _| k == 'last' } }.flat_map do |q|
        parts = [q.merge('n' => [q['n'], most].min)]
        left = q['n'] - parts[0]['n']
        while left > 0
          parts << { 'n' => [left, most].min, 'turn' => 0.0 }
          left -= parts[-1]['n']
        end
        parts
      end
      spec.merge('runs' => number(runs))
    end

    # Keeps the run list in step with the number of risers now needed.
    def rebalance(spec, type)
      type = rested(type, spec)
      spec = Wind.fresh(spec, type) if spec['wind'] && !ramp?(type)
      return Shape.settle(spec, type) if spec['shape']
      n, r, = steps(spec, type)
      runs = spec['runs'].map(&:dup)
      runs.each { |r| r['n'] = [r['n'].to_i, 1].max }
      placed = runs.map { |r| r['n'] }.inject(0, :+)
      runs = extend_runs(runs, type, n, n - placed, r) if spec['complete'] && placed < n && runs.any?
      while (over = runs.map { |r| r['n'] }.inject(0, :+) - n) > 0
        if runs.last['n'] > over then runs.last['n'] -= over
        elsif runs.length > 1 then runs.pop
        else runs.last['n'] = n
        end
      end
      placed = runs.map { |r| r['n'] }.inject(0, :+)
      spec.merge('runs' => number(runs), 'complete' => placed == n)
    end

    # Runs that were added get numbers nobody had, once the others have theirs. See Plan.ids.
    def number(runs)
      return runs if runs.none? { |r| r['id'] } || runs.all? { |r| r['id'] }
      top = runs.map { |r| r['id'].to_i }.max
      runs.map { |r| r['id'] ? r : r.merge('id' => top += 1) }
    end

    # Extra steps go in the last run, then the others, then new straight runs, so that no
    # run grows past the rise that needs a landing.
    def extend_runs(runs, type, n, extra, riser)
      limit = longest(type, riser, n)
      runs.reverse_each do |q|
        k = type['flight'] > 0 ? [[limit - q['n'], extra].min, 0].max : extra
        q['n'] += k
        extra -= k
      end
      while extra > 0
        k = [limit, extra].min
        runs << { 'n' => k, 'turn' => 0.0 }
        extra -= k
      end
      runs
    end

    def layout(spec, type)
      return Shape.layout(spec, type) if spec['shape']
      count, r, short = steps(spec, type)
      w = width_of(spec, type)
      g = going_of(spec, type)
      depth = landing_depth(type, w)
      shift = { 'left' => -w / 2, 'right' => w / 2 }[spec['align']] || 0.0
      own = lambda { |q| v = q['w'].to_f; v > 0 ? [[v, LIMITS['width'][0]].max, LIMITS['width'][1]].min.to_f : w }
      e = [0.0, shift]
      d = [1.0, 0.0]
      k = 0
      runs = []
      lands = []
      spec['runs'].each_with_index do |q, i|
        z = k * r
        if i > 0
          wa = runs.last['w']
          st, d2, poly, dep = turn_from(e, d, q, w, depth, type, wa, own.call(q))
          if q['outline']
            mine = own_outline(q, e, d, st, d2, wa, own.call(q))
            poly, dep = mine, ahead(mine, e, d, wa) if mine
          end
          lands << { 'poly' => poly, 'z' => z, 't' => built?(type) ? Assembled.landing_t(type) : type['landing_t'], 'depth' => dep }.merge(q['outline'] ? { 'own' => mine ? 'yes' : 'lost' } : {})
        else
          st = e
          d2 = d
        end
        n = q['n'].to_i
        len = (ramp?(type) ? n : n - 1) * g
        runs << { 'id' => q['id'] || i, 's' => st, 'd' => d2, 'w' => own.call(q), 'n' => n, 'first' => k, 'z0' => z, 'z1' => z + n * r, 'len' => len,
                  'e' => add(st, d2, len) }
        k += n
        e = runs.last['e']
        d = d2
      end
      # A one-riser run has no body, so the landing above it closes the riser.
      runs.each_with_index { |q, i| lands[i]['t'] += r if q['len'] < 0.01 && lands[i] } unless built?(type)
      zb = -(type['under'] == 'flat' ? type['toe'] : 0.0)
      ground(runs, lands, built?(type) ? 'cut' : type['under'], zb)
      last = k >= count && runs.any? && tail(spec, type)
      if last
        q = runs.last
        one = q['len'] < 0.01 && !built?(type) ? r : 0.0 # it closes the only riser of that run too
        poly = [[0, 1], [0, -1], [last['len'], -1], [last['len'], 1]].map { |u, s| add(add(q['e'], q['d'], u), left(q['d']), s * q['w'] / 2) }
        last = { 'poly' => poly, 'z' => q['z1'], 't' => [last['t'] + one, q['z1']].min, 'depth' => last['len'], 'last' => true, 'under' => 'cut' }
      end
      first = runs.any? && head(spec, type)
      if first
        q = runs[0]
        first = first.merge('poly' => [[0, 1], [1, 1], [1, -1], [0, -1]].map { |u, s| add(add(q['s'], q['d'], u * (first['len'] + type['nosing']) - first['len']), left(q['d']), s * q['w'] / 2) })
      end
      { 'first' => first || nil, 'last' => last || nil, 'zb' => zb, 'ramp' => ramp?(type), 'count' => count, 'placed' => k, 'riser' => r, 'going' => g, 'width' => w, 'short' => short,
        'runs' => runs, 'landings' => lands, 'height' => spec['height'].to_f, 'depth' => depth }
    end

    # Decides what is under each run and landing. A part that passes over a lower one can not
    # be solid to the ground, so it keeps the normal slab.
    def ground(runs, lands, under, zb)
      done = []
      runs.each_with_index do |q, i|
        q['under'] = under
        next if under == 'cut' || under == 'step'
        parts = [[q, q['len'] < 0.01 ? [] : run_plan(q, q['w'])]]
        parts << [lands[i], fan(lands[i]['poly'])] if lands[i]
        parts.each do |part, tris|
          part['over'] = tris.any? { |a| done.any? { |b| overlap?(a, b) } }
          part['under'] = part['over'] ? 'thick' : under
          done.concat(tris)
        end
      end
      lands.each do |l|
        if l['under'] == 'flat' then l['t'] = l['z'] - zb
        elsif under == 'cut' || under == 'step' then l['t'] = [l['t'], l['z']].min # never below the base
        end
      end
    end

    def run_plan(q, w)
      l = left(q['d'])
      a, b = [q['s'], q['e']].map { |p| [add(p, l, w / 2), add(p, l, -w / 2)] }
      [[a[0], a[1], b[1]], [a[0], b[1], b[0]]]
    end

    # Triangles that cover an outline. All of ours can be seen from their first corner. One that was drawn may not.
    def fan(poly)
      list = (1..poly.length - 2).map { |k| [poly[0], poly[k], poly[k + 1]] }
      return list if poly.length < 5
      ways = list.map { |a, b, c| cross(sub(b, a), sub(c, a)) }
      return list if ways.min > -1 || ways.max < 1
      Shape.ears(ways.inject(:+) > 0 ? poly : poly.reverse)
    rescue StandardError
      list
    end

    # True when two triangles share more than a touching edge.
    def overlap?(a, b, tol = 5.0)
      [a, b].each do |t|
        3.times do |i|
          e = sub(t[i], t[i - 1])
          n = Math.hypot(*e)
          next if n < 1e-6
          x = [-e[1] / n, e[0] / n]
          p = a.map { |q| dot(q, x) }
          r = b.map { |q| dot(q, x) }
          return false if [p.max, r.max].min - [p.min, r.min].max < tol
        end
      end
      true
    end

    # How far a run goes in under its landing, so that its last riser is one whole face that leans like
    # the others. The landing makes room for it. Nil where the landing is too narrow there, as in a
    # sharp turn: the last riser is upright then.
    def tongue(lay, i, type)
      q = lay['runs'][i]
      up = lay['landings'][i]
      return if up.nil? || lay['ramp'] || q['len'] < 0.01
      deep = type['nosing'] + 50.0
      l = left(q['d'])
      box = [[0, 1], [deep, 1], [deep, -1], [0, -1]].map { |u, k| add(add(q['e'], q['d'], u), l, k * q['w'] / 2) }
      box.all? { |p| holds?(up['poly'], p) } && holds?(up['poly'], add(q['e'], q['d'], deep / 2)) ? deep : nil
    end

    # True for a place in an outline or on its edge.
    def holds?(poly, p)
      near = poly.each_with_index.any? do |b, i|
        a = poly[i - 1]
        v = sub(b, a)
        n = dot(v, v)
        next false if n < 1e-6
        t = [[dot(sub(p, a), v) / n, 0].max, 1].min
        sub(p, add(a, v, t)).map(&:abs).max < 0.5
      end
      near || poly.each_with_index.count { |b, i| a = poly[i - 1]; (a[1] > p[1]) != (b[1] > p[1]) && p[0] < (b[0] - a[0]) * (p[1] - a[1]) / (b[1] - a[1]) + a[0] }.odd?
    end

    # The outline of a landing without the part its lower run goes into.
    def landing_plan(lay, i, type)
      poly = lay['landings'][i]['poly']
      deep = tongue(lay, i, type)
      return poly unless deep
      q = lay['runs'][i]
      l = left(q['d'])
      ends = [1, -1].map { |k| add(q['e'], l, k * q['w'] / 2) }
      same = lambda { |a, b| sub(a, b).map(&:abs).max < 0.5 }
      # Walked round the outline, the front is the edge that both ends of the run are on.
      at = poly.each_index.find do |k|
        a, b = poly[k - 1], poly[k]
        v = sub(b, a)
        n = Math.hypot(*v)
        n > 1 && ends.all? { |p| t = dot(sub(p, a), v) / n; t > -0.5 && t < n + 0.5 && (cross(v, sub(p, a)) / n).abs < 0.5 }
      end
      return poly unless at
      a, b = poly[at - 1], poly[at]
      p, r = ends.sort_by { |c| dot(sub(c, a), sub(b, a)) }
      cut = [p, add(p, q['d'], deep), add(r, q['d'], deep), r]
      cut.shift if same[p, a]
      cut.pop if same[r, b]
      rest = poly.rotate(at) # from b round to a
      rest = rest.drop(1) if same[r, b]
      rest = rest[0..-2] if same[p, a]
      tidy(cut + rest)
    end

    # Side outline of a run as [distance along the run, z], or nil when it has no body.
    def profile(lay, i, type)
      q = lay['runs'][i]
      return nil if q['len'] < 0.01
      r = lay['riser']
      g = lay['going']
      nos = type['nosing']
      z0 = q['z0']
      z1 = q['z1']
      len = q['len']
      up = lay['landings'][i]
      deep = tongue(lay, i, type)
      slope = r / g
      drop = type['waist'] * Math.sqrt(1 + slope * slope)
      sof = lambda { |u| z0 + (u - nos) * slope - drop }
      at = lambda { |z| nos + (z - z0 + drop) / slope }

      if lay['ramp']
        nos = 0.0
        pts = [[0.0, z0], [len, z1]]
        pts << [len, z1] if up # stands in for the last riser below
      else
        pts = [[nos, z0]]
      end
      (lay['ramp'] ? 0 : q['n']).times do |j|
        last = j == q['n'] - 1
        # An upright riser under a front edge that sticks out.
        if type['riser_form'] == 'straight' && pts.last[0] - j * g > 0.5
          under = z0 + (j + 1) * r - [type['lip'], r * 0.9].min
          pts << [pts.last[0], under] << [j * g, under]
        end
        pts << [j * g, z0 + (j + 1) * r]
        next if last
        lip = nos
        # The last riser of a run leans only where the run has room for it. See tongue.
        lip = deep ? nos : 0 if j == q['n'] - 2
        pts << [(j + 1) * g + lip, z0 + (j + 1) * r]
      end
      if deep then pts << [len + deep, z1]
      elsif up
        pts.pop # the landing's own edge is the last riser, and the run fills what is open below it
      end
      if q['under'] == 'flat'
        pts << [up ? pts.last[0] : len, lay['zb']]
        pts << [i.zero? ? nos : 0.0, lay['zb']]
        pts << [0.0, z0] unless i.zero?
        return tidy(pts)
      end
      floor = i.zero? ? z0 : z0 - lay['landings'][i - 1]['t']
      if q['under'] == 'step'
        # As thick behind every riser as it is under every step.
        t = type['waist']
        x = pts.last[0]
        far = up ? len + up['depth'] / (up['last'] ? 2 : 1) : x
        saw = (0...q['n'] - 1).map { |j| [j * g + nos + t, z0 + (j + 1) * r - t] } # where each part of the underside starts
        ends = [len + nos + t, far].min
        if up && z1 - up['t'] > saw.last[1] + 0.5 && ends > x + 0.5 then pts << [x, z1 - up['t']] << [ends, z1 - up['t']]
        else ends = x
        end
        saw.reverse_each do |u, z|
          next if u > ends - 0.01 && !u.equal?(saw[0][0])
          v = [z, floor].max
          pts << [ends, v]
          pts << [ends = [u, ends].min, v]
        end
        pts << [ends, floor] if ends > (i.zero? ? nos : 0.0) + 0.5
        pts << [i.zero? ? nos : 0.0, floor]
        pts << [0.0, z0] unless i.zero?
        return tidy(pts)
      end
      if q['under'] == 'thick'
        floor = -1e9 if i.zero?
        sof = lambda { |u| [z0 + (u - nos) * slope - drop, floor].max }
      end
      if up
        x = pts.last[0]
        zb = z1 - up['t']
        if at.call(zb) > x
          far = [at.call(zb), len + up['depth']].min
          pts << [x, zb] << [far, zb]
          # Too short for the slab to run out under it. A last step still ends at its own thickness, as it meets a floor
          # there: its underside goes up to that from the last riser on.
          pts << [far, sof.call(far)] if far < at.call(zb) - 0.5 && !up['last']
        end
        pts << [x, [sof.call(x), q['under'] == 'cut' ? z0 : floor].max] unless at.call(zb) > x
      else
        pts << [len, [sof.call(len), i.zero? && q['under'] == 'cut' ? z0 : -1e9].max]
      end
      u = at.call(floor)
      if u > nos
        pts << [u, floor] if u < pts.last[0]
        pts << [pts.last[0], floor] if u >= pts.last[0] && pts.last[1] > floor
        pts << [0.0, floor] << [0.0, z0] unless i.zero?
      else
        s = q['under'] == 'thick' && i.zero? ? nos : 0.0 # a stair's first riser leans, its slab does not
        pts << [s, sof.call(s)] << [s, z0]
      end
      tidy(pts)
    end

    CUT = 1200.0 # a plan is cut at about this height

    # Two slanted lines with a small zigzag, over the run that passes the height a plan is cut at. They lie just
    # above the highest step under them, so that they show from above. A low stair is cut half way.
    def cut_line(lay)
      return [] if lay['shape'] || lay['ramp']
      high = [CUT, lay['height'] / 2].min
      q = lay['runs'].find { |r| r['len'] > 1 && r['z1'] >= high } || lay['runs'].select { |r| r['len'] > 1 }.last
      return [] unless q
      w = q['w']
      gap = [lay['going'] * 0.35, 90.0].min
      lean = [w * 0.35, q['len'] - gap].min
      return [] if lean < 50
      mid = [[(high - q['z0']) / lay['riser'] * lay['going'], (lean + gap) / 2].max, q['len'] - (lean + gap) / 2].min
      z = q['z0'] + (((mid + (lean + gap) / 2) / lay['going']).floor + 1) * lay['riser'] + 2
      z = [z, q['z1'] + 2].min
      l = left(q['d'])
      at = lambda { |u, v| p = add(add(q['s'], q['d'], u), l, v); [p[0], p[1], z] }
      tick = [w * 0.05, 50.0].min
      [-gap / 2, gap / 2].map do |o|
        on = lambda { |t| at[mid + o + lean * (t - 0.5), w * (t - 0.5)] }
        side = lambda { |t, k| at[mid + o + lean * (t - 0.5) + k * tick, w * (t - 0.5) - k * tick] }
        [on[0.0], on[0.45], side[0.48, 1], side[0.52, -1], on[0.55], on[1.0]]
      end
    end

    # Tread edges that carry a nosing, as [run index, distance along the run, z].
    # The very last riser belongs to the floor above, unless the stair makes that step itself.
    def nosings(lay)
      return [] if lay['ramp']
      lay['runs'].each_with_index.flat_map do |q, i|
        n = q['n']
        n -= 1 if n > 0 && lay['landings'][i].nil?
        (0...n).map { |j| [i, j * lay['going'], q['z0'] + (j + 1) * lay['riser']] }
      end
    end

    # Data a railing needs: nosing lines on both sides, tread by tread.
    def host(lay)
      return Shape.host(lay) if lay['shape']
      w = lay['width']
      runs = lay['runs'].map do |q|
        l = left(q['d'])
        side = lambda do |s|
          a = add(q['s'], l, s * q['w'] / 2)
          b = add(q['e'], l, s * q['w'] / 2)
          b = add(b, q['d'], lay['last']['depth']) if lay['last'] && q.equal?(lay['runs'].last)
          [[a[0], a[1], q['z0'] + (lay['ramp'] ? 0 : lay['riser'])], [b[0], b[1], q['z1']]].map { |p| p.map { |v| v.round(3) } }
        end
        { 'id' => q['id'], 'left' => side[1], 'right' => side[-1], 'risers' => q['n'], 'first' => q['first'] + 1,
          'dir' => q['d'], 'start' => q['s'], 'z' => q['z0'] }.merge((q['w'] - w).abs > 0.01 ? { 'w' => q['w'] } : {})
      end
      { 'form' => lay['ramp'] ? 'ramp' : 'stair', 'riser' => lay['riser'], 'going' => lay['going'], 'width' => w, 'runs' => runs,
        'landings' => lay['landings'].map { |l| { 'outline' => l['poly'], 'z' => l['z'] } } }
    end

    # What the next run would be if it were aimed at pt.
    # want: world-free direction [x, y] to force, or nil to follow the cursor.
    def aim(spec, type, pt, want = nil, tol = 7.0)
      type = rested(type, spec)
      lay = layout(spec, type)
      left_over = lay['count'] - lay['placed']
      return nil if left_over < 1
      q = lay['runs'].last
      if q.nil?
        return { 'n' => steps_for(pt[0], lay, left_over, type), 'turn' => 0.0 }
      end
      e = q['e']
      d = q['d']
      v = sub(pt, add(e, d, lay['depth'] / 2))
      side = cross(d, sub(pt, e)) >= 0 ? 1 : -1
      if want
        turn = angle(d, want)
        turn = 180.0 * side if turn.abs > 150
      else
        turn = v.map(&:abs).max < 1 ? 0.0 : angle(d, v)
        if turn.abs > 150 || (dot(sub(pt, e), d) < 0 && turn.abs > 110)
          turn = 180.0 * side
        else
          near = (turn / 45.0).round * 45.0
          turn = (turn - near).abs <= (near.abs % 90 == 0 ? tol * 2.5 : tol) ? near : turn.round.to_f
        end
      end
      turn = 180.0 * side if turn.abs > 150
      run = { 'n' => 1, 'turn' => turn }
      st, d2 = turn_from(e, d, run, lay['width'], lay['depth'], type, q['w'])
      run['n'] = steps_for(dot(sub(pt, st), d2), lay, left_over, type)
      run
    end

    def steps_for(length, lay, left_over, type)
      [[(length / lay['going'] + 0.5).floor + (lay['ramp'] ? 0 : 1), 1].max, longest(type, lay['riser'], left_over)].min
    end

    # Most steps allowed in one run before a landing is due.
    def longest(type, riser, left_over)
      return left_over unless type['flight'] > 0
      [[(type['flight'] / riser + 1e-6).floor, 1].max, left_over].min
    end

    # Straight runs that use up what is left, with landings where they are due.
    def fill(runs, type, height, own = nil)
      n, r, = steps({ 'height' => height, 'steps' => own }, type)
      left_over = n - runs.map { |q| q['n'] }.inject(0, :+)
      out = runs.map(&:dup)
      if out.any? && left_over > 0
        room = type['flight'] > 0 ? [longest(type, r, n) - out[-1]['n'], 0].max : left_over
        k = [room, left_over].min
        out[-1]['n'] += k
        left_over -= k
      end
      while left_over > 0
        k = longest(type, r, left_over)
        out << { 'n' => k, 'turn' => 0.0 }
        left_over -= k
      end
      out
    end

    def angle(a, b)
      Math.atan2(cross(a, b), dot(a, b)) * 180 / Math::PI
    end
  end
end
