module JNRStair
  # Changes to the runs of a stair, and joining two stairs. All in millimetres, with no SketchUp
  # calls. Each one returns new settings, or raises a RuntimeError that says why it can not be done.
  module Plan
    NEAR = 60.0   # how close to its usual place a run has to be to go back to it
    LEVEL = 10.0  # how far apart two heights may be and still count as the same
    HEAD = 2000.0 # less room than this above a lower part is mentioned
    FAR = 20_000.0
    REACH = 1000.0 # up to this far apart, the steps take up the difference by themselves

    module_function

    # Every run gets a number of its own, so that railings know it again when others come or go.
    def ids(runs)
      return runs.map(&:dup) if runs.all? { |r| r['id'] }
      runs.any? { |r| r['id'] } ? Kernel.number(runs).map(&:dup) : runs.each_with_index.map { |r, i| r.merge('id' => i) }
    end

    def fresh(runs) runs.map { |r| r['id'].to_i }.max.to_i + 1 end

    def word(type) Kernel.ramp?(type) ? 'ramp' : 'stair' end

    # Gives run i a number of steps. The runs after it make up for it, so the height stays the same.
    def stretch(spec, type, i, n)
      runs = ids(spec['runs'])
      n = [[n.to_i, 1].max, room(spec, type, i)].min
      if i == runs.length - 1
        return spec if spec['complete']
        runs[i]['n'] = n
        return Kernel.rebalance(spec.merge('runs' => runs), type)
      end
      more = n - runs[i]['n']
      runs[i]['n'] = n
      if more < 0 then runs[i + 1]['n'] -= more
      else
        runs[i + 1..-1].each do |r|
          k = [more, r['n'] - 1].min
          r['n'] -= k
          more -= k
        end
      end
      spec.merge('runs' => runs)
    end

    # The most steps run i can have.
    def room(spec, type, i)
      type = Kernel.rested(type, spec)
      runs = spec['runs']
      total, r, = Kernel.steps(spec, type)
      left = total - runs.map { |x| x['n'] }.inject(0, :+)
      after = runs[i + 1..-1]
      most = runs[i]['n'] + (after.empty? ? left : after.map { |x| x['n'] - 1 }.inject(0, :+))
      # A run that is already longer than the type wants may stay so.
      [[most, Kernel.longest(type, r, most)].min, 1].max
    end

    # Where run i starts, in the stair's own plan, and the end and direction of the run before it.
    def start_of(spec, type, i)
      lay = Kernel.layout(spec.merge('runs' => spec['runs'][0..i]), type)
      before = i > 0 ? lay['runs'][i - 1] : nil
      [lay['runs'][i]['s'], before && before['e'], before ? before['d'] : [1.0, 0.0], lay]
    end

    # Points the end of run i at a place in plan: its length, and its turn when it is not the first.
    # want: a direction to keep to, or nil to follow the point.
    def aim(spec, type, i, pt, want = nil)
      runs = ids(spec['runs'])
      last = i == runs.length - 1 && spec['complete']
      st, e, d, lay = start_of(spec, type, i)
      if i.zero?
        return spec if last
        n = steps(Kernel.dot(Kernel.sub(pt, st), d), lay)
        return stretch(spec, type, 0, n)
      end
      if runs[i]['offset']
        v = Kernel.sub(pt, st)
        turn = want ? Kernel.angle(d, want) : snap(Kernel.angle(d, v))
        turn = runs[i]['turn'] if v.map(&:abs).max < 1
        n = steps(Kernel.dot(v, Kernel.rot(d, turn)), lay)
      else
        q = Kernel.aim(spec.merge('runs' => runs[0...i], 'complete' => false), type, pt, want)
        return spec unless q
        turn = q['turn']
        probe = spec.merge('runs' => runs[0...i] + [runs[i].merge('turn' => turn)])
        st, = start_of(probe, type, i)
        n = steps(Kernel.dot(Kernel.sub(pt, st), Kernel.rot(d, turn)), lay)
      end
      _ = e
      runs[i] = runs[i].merge('turn' => turn)
      spec = spec.merge('runs' => runs)
      last ? spec : stretch(spec, type, i, n)
    end

    def steps(length, lay) [(length / lay['going'] + 0.5).floor + (lay['ramp'] ? 0 : 1), 1].max end

    def snap(a)
      near = (a / 45.0).round * 45.0
      a = (a - near).abs < 7 ? near : a.round.to_f
      a <= -180 ? 180.0 : a
    end

    def turn(spec, type, i, deg)
      raise "The first run sets the direction of the whole #{word(type)}. Use SketchUp's Rotate for that." if i.zero?
      runs = ids(spec['runs'])
      deg = ((deg.to_f + 180) % 360) - 180
      deg = 180.0 * (runs[i]['turn'].to_f < 0 ? -1 : 1) if deg.abs > 179.9
      runs[i] = runs[i].merge('turn' => deg)
      spec.merge('runs' => runs)
    end

    # Moves run i, with the runs after it, to start at a place in plan. The landing is reshaped.
    # Close to where it would normally be, it goes back there.
    def shift(spec, type, i, to)
      raise "Use SketchUp's Move for the whole #{word(type)}." if i.zero?
      runs = ids(spec['runs'])
      _, e, d, lay = start_of(spec, type, i)
      bare = runs[i].reject { |k, _| k == 'offset' }
      usual, = start_of(spec.merge('runs' => runs[0...i] + [bare]), type, i)
      mine = part(to, e, d)
      auto = part(usual, e, d)
      w = lay['width']
      # Level with the run before it, or right beside it.
      more = bare['turn'].to_f.abs > 170 ? [[auto[0]], [w, -w, w + type['gap'], -w - type['gap']]] : bare['turn'].to_f.abs < 10 ? [[], [0.0]] : [[], []]
      mine = 2.times.map { |k| ([auto[k]] + more[k]).find { |x| (x - mine[k]).abs < NEAR } || mine[k].round(1) }
      runs[i] = 2.times.all? { |k| (mine[k] - auto[k]).abs < 0.05 } ? bare : bare.merge('offset' => mine)
      spec.merge('runs' => runs)
    end

    # Puts run i exactly at a place in plan. A drag goes back to the usual place when it is close.
    def place(spec, type, i, to)
      runs = ids(spec['runs'])
      _, e, d, = start_of(spec.merge('runs' => runs), type, i)
      bare = runs[i].reject { |k, _| k == 'offset' }
      usual, = start_of(spec.merge('runs' => runs[0...i] + [bare]), type, i)
      runs[i] = Kernel.sub(usual, to).map(&:abs).max < 0.05 ? bare : bare.merge('offset' => part(to, e, d).map { |x| x.round(3) })
      spec.merge('runs' => runs)
    end

    # Moves one edge of a run or landing, at p and facing m, onto a line through at.
    # Only that run or landing moves. The rest goes along when it would not fit otherwise.
    # edge: { :kind => :run or :landing, :i, :p, :m }, dir: direction of the line, or nil for a corner.
    # => [new settings, how far the whole stair has to move in plan, true when the rest went along]
    def line_up(spec, type, edge, at, dir = nil, alone = false)
      m, i = edge[:m], edge[:i]
      if dir
        off = Math.asin([Kernel.dot(dir, m).abs, 1.0].min) * 180 / Math::PI
        raise "They are not parallel, but #{off.round(1)}\u00B0 apart. Turn the run first." if off > 0.1
      end
      s = Kernel.dot(Kernel.sub(at, edge[:p]), m)
      raise "That is #{(s.abs / 1000).round} m away." if s.abs > FAR
      return [spec, [0.0, 0.0], false] if s.abs < 0.05
      v = m.map { |x| x * s }
      ways = if edge[:kind] == :run then [[i, true], [i, false]]
             else
               list = [[i + 1, true], [i + 1, false]]
               spec['runs'][i + 1]['turn'].to_f.abs >= 170 ? [[:depth, true]] + list : list + [[:depth, true]]
             end
      ways += [[i, true], [i, false]] if edge[:kind] == :landing
      ways = ways.select(&:last) if alone
      why = nil
      ways.each do |who, stay|
        new, move = who == :depth ? [deeper(spec, type, i, s), [0.0, 0.0]] : slide(spec, type, who, v, stay)
        next unless new
        lay = Kernel.layout(new, type)
        next unless (reach(lay, edge, move) - s).abs < 0.5
        bad, = trouble(lay, type)
        return [new, move, !stay] unless bad
        why ||= bad
      end
      raise why || (edge[:kind] == :landing ? 'This edge of the landing goes with its runs. Line up the side of a run instead.' : 'The run can not get there.')
    end

    # Moves run i by v. With stay, the run after it keeps its place.
    def slide(spec, type, i, v, stay)
      starts = Kernel.layout(spec, type)['runs'].map { |q| q['s'] }
      new, move = i.zero? ? [spec, v] : [place(spec, type, i, Kernel.add(starts[i], v)), [0.0, 0.0]]
      new = place(new, type, i + 1, Kernel.sub(starts[i + 1], move)) if stay && starts[i + 1]
      [new, move]
    end

    # Gives the landing after run i an outline of its own. Nil: its usual one again.
    def outline(spec, type, i, poly)
      runs = ids(spec['runs'])
      runs[i + 1] = runs[i + 1].reject { |k, _| k == 'outline' }
      usual = spec.merge('runs' => runs)
      return usual if poly.nil?
      lay = Kernel.layout(usual, type)
      q = lay['runs'][i]
      same = lambda { |a, b| a.length == b.length && a.all? { |p| b.any? { |o| Kernel.sub(p, o).map(&:abs).max < 0.5 } } }
      poly = Kernel.tidy(poly)
      return (spec['runs'][i + 1]['outline'] ? usual : spec) if same[poly, Kernel.tidy(lay['landings'][i]['poly'])]
      runs[i + 1] = runs[i + 1].merge('outline' => poly.map { |p| part(p, q['e'], q['d']).map { |v| v.round(2) } })
      new = spec.merge('runs' => runs)
      lay = Kernel.layout(new, type)
      raise 'it has to touch the whole width of both runs, and stay clear of their steps.' unless lay['landings'][i]['own'] == 'yes'
      why, = trouble(lay, type)
      raise why.sub(/\A./, &:downcase) if why
      new
    end

    # Gives the landing after run i a depth of its own.
    def deeper(spec, type, i, s)
      runs = ids(spec['runs'])
      now = runs[i + 1]['depth'] || Kernel.landing_depth(type, Kernel.width_of(spec, type))
      return if now + s < 100
      runs[i + 1] = runs[i + 1].merge('depth' => (now + s).round(3))
      spec.merge('runs' => runs)
    end

    # How far the edge has come, measured the way it faces.
    def reach(lay, edge, move)
      q = lay['runs'][edge[:i]]
      pts = if edge[:kind] == :landing then lay['landings'][edge[:i]]['poly']
            else [q['s'], q['e']].flat_map { |p| [1, -1].map { |k| Kernel.add(p, Kernel.left(q['d']), k * q['w'] / 2) } }
            end
      pts.map { |p| Kernel.dot(Kernel.sub(Kernel.add(p, move), edge[:p]), edge[:m]) }.max
    end

    def part(p, e, d)
      v = Kernel.sub(p, e)
      [Kernel.dot(v, d), Kernel.dot(v, Kernel.left(d))]
    end

    # Puts a landing in run i, after its first k steps. The rest goes straight on from there.
    def split(spec, type, i, k)
      runs = ids(spec['runs'])
      n = runs[i]['n']
      raise "This run is too short to divide." if n < 2
      raise 'Choose a step between the first and the last.' unless k >= 1 && k < n
      runs[i] = runs[i].merge('n' => k)
      runs.insert(i + 1, { 'n' => n - k, 'turn' => 0.0, 'id' => fresh(runs) }.merge(runs[i]['w'] ? { 'w' => runs[i]['w'] } : {}))
      _ = type
      spec.merge('runs' => runs)
    end

    # Takes out the landing after run i, so that two runs become one.
    def merge(spec, i)
      runs = ids(spec['runs'])
      raise 'There is no landing to remove.' unless runs[i + 1]
      runs[i] = runs[i].merge('n' => runs[i]['n'] + runs[i + 1]['n'])
      runs.delete_at(i + 1)
      spec.merge('runs' => runs)
    end

    # ---------- joining two stairs ----------

    # a, b: { 'name', 'spec', 'type', 'at' => [x, y, z], 'dir' => [x, y] }, both in one set of axes. The
    # lower one goes first, or a when they start at the same height.
    # The heights need not match. how says what gives way:
    #   'top'   the top stays where it is, and the steps take up the difference
    #   'whole' the upper stair keeps its own height and is moved up or down onto the lower one
    # => { 'low' => 0 or 1, 'spec', 'map' => { run of the upper one => its new number }, 'notes' => [...],
    #      'how' => the one used, 'ways' => the ones that can be chosen }
    def combine(a, b, how = nil)
      low = a['at'][2] <= b['at'][2] + LEVEL ? 0 : 1
      a, b = b, a if low == 1
      ta, tb = a['type'], b['type']
      raise 'A stair and a ramp can not become one. Join two of the same kind.' unless Kernel.ramp?(ta) == Kernel.ramp?(tb)
      sa, sb = reached(a), b['spec']
      ways = meetings(a, sa, b)
      how = ways.key?(how) ? how : ways.keys[0]
      way = ways[how]
      sa, total, notes = way.values_at(:spec, :total, :notes)
      notes = notes.dup
      ra, rb = ids(sa['runs']), ids(sb['runs'])
      id = fresh(ra)
      map = {}
      rb = rb.map { |r| map[r['id'].to_s] = id; id += 1; r.merge('id' => id - 1) }
      la = Kernel.layout(sa.merge('runs' => ra), ta)
      wa = la['width']
      last = la['runs'].last
      # The upper stair's first run, seen from the lower stair.
      d = a['dir']
      see = lambda { |p| v = Kernel.sub(p, a['at'][0, 2]); [Kernel.dot(v, d), Kernel.dot(v, Kernel.left(d))] }
      lb = Kernel.layout(sb, tb)
      first = lb['runs'].first
      o = Kernel.add(Kernel.add(b['at'][0, 2], b['dir'], first['s'][0]), Kernel.left(b['dir']), first['s'][1])
      off = part(see[o], last['e'], last['d'])
      facing = [Kernel.dot(b['dir'], d), Kernel.dot(b['dir'], Kernel.left(d))]
      turn = Kernel.angle(last['d'], facing)
      turn = turn.round.to_f if (turn - turn.round).abs < 0.05
      turn = 180.0 * (off[1] < 0 ? -1 : 1) if turn.abs > 179.9
      raise "They are #{(Math.hypot(*off) / 1000).round(1)} m apart, too far for one landing." if Math.hypot(*off) > FAR
      # Straight on from the last step, or too close for a landing: the steps simply carry on.
      on = turn.abs < 0.5 && off[1].abs < 20 && off[0] > -20 && (off[0] < 250 || (off[0] - (la['ramp'] ? 0 : la['going'])).abs < 20)
      count = split_steps(ta, sa['height'], total, ra, rb, sb['complete'])
      na = ra.map { |r| r['n'] }.inject(0, :+)
      if on
        gap = (la['ramp'] ? 0 : la['going']) - off[0]
        notes << "#{b['name']} moves #{gap.abs.round} mm, so that the steps carry on." if gap.abs > 20
        ra[-1] = ra[-1].merge('n' => ra[-1]['n'] + rb[0]['n'])
        map[(sb['runs'][0]['id'] || 0).to_s] = ra[-1]['id']
        runs = ra + rb.drop(1)
      else
        raise "There is no room for a landing. Move them apart by #{(250 - off[0]).round} mm or more." if turn.abs < 10 && off[0] < 250 && off[1].abs < wa
        runs = ra + [rb[0].reject { |k, _| k == 'offset' }.merge('turn' => turn)] + rb.drop(1)
      end
      spec = sa.merge('height' => total, 'runs' => runs, 'complete' => sb['complete']).reject { |k, _| k == 'steps' }
      # The upper stair is the one that ends at a floor.
      spec = spec.merge('last' => sb['last'] || { 'on' => Kernel.last?(sb, tb) }) unless la['ramp']
      spec['steps'] = { 'n' => count, 'h' => total } if count != Kernel.solve(ta, total)[0]
      spec = Kernel.rebalance(spec, ta)
      unless on || spec['runs'].length <= ra.length
        put = place(spec, ta, ra.length, see[o])
        spec = put unless close?(put, ta, ra.length)
      end
      lay = Kernel.layout(spec, ta)
      why, = trouble(lay, ta)
      raise why if why
      notes << "Type: #{sa['type']}." if sa['type'] != sb['type']
      notes << "Width: #{wa.round} mm throughout." if (lb['width'] - wa).abs > 0.5
      unless la['ramp']
        notes << "Run depth: #{lay['going'].round} mm throughout." if (lb['going'] - lay['going']).abs > 0.5
        was = [la['riser'], lb['riser']]
        notes << "#{lay['count']} steps of #{lay['riser'].round(1)} mm." if sb['complete'] && was.any? { |r| (r - lay['riser']).abs > 0.1 }
        moved = na * lay['riser'] - sa['height']
        notes << "The landing is #{moved.abs.round} mm #{moved > 0 ? 'higher' : 'lower'}. If a floor meets it there, keep two stairs." if !on && moved.abs > 1
      end
      notes << 'Nothing moves.' if how == 'top' && ways.length > 1 && notes.length == 1 && gap_free?(lay, la)
      { 'low' => low, 'spec' => spec, 'map' => map, 'notes' => notes, 'how' => how, 'ways' => ways.keys, 'far' => Math.hypot(*off) }
    end

    # True when the steps of the lower stair are where they were.
    def gap_free?(lay, la) (lay['riser'] - la['riser']).abs < 0.1 && (lay['going'] - la['going']).abs < 0.5 end

    # The lower stair as far as it is built. An unfinished one ends at its last step.
    def reached(a)
      s = a['spec']
      return s if s['complete']
      raise "#{a['name']} has no steps yet." if s['runs'].empty?
      lay = Kernel.layout(s, a['type'])
      n = lay['placed']
      s.merge('height' => n * lay['riser'], 'complete' => true, 'steps' => { 'n' => n, 'h' => n * lay['riser'] })
    end

    # How the two can meet, the best one first: { how => { :spec of the lower one, :total height, :notes } }
    def meetings(a, sa, b)
      floor = a['at'][2]
      top = floor + sa['height']
      high = b['spec']['height']
      gap = b['at'][2] - top
      mm = lambda { |v| "#{v.abs.round} mm" }
      whole = lambda do |g|
        { spec: sa, total: sa['height'] + high, notes: g.abs <= LEVEL ? [] : ["#{b['name']} moves #{g > 0 ? 'down' : 'up'} #{mm[g]} onto the top of #{a['name']}."] }
      end
      return { 'whole' => whole[gap].merge(total: b['at'][2] + high - floor) } if gap.abs <= LEVEL
      step = short(sa, a['type'])
      # The top step looks like the end of a stair, so that is where people click.
      if step && (floor + step['height'] - b['at'][2]).abs <= [LEVEL, 20.0].max
        return { 'top' => { spec: step, total: b['at'][2] + high - floor, notes: ["#{b['name']} starts on the last step of #{a['name']}."] }, 'whole' => whole[gap] }
      end
      keep = { spec: sa, total: b['at'][2] + high - floor, notes: ["The steps take up the #{mm[gap]} between them. The top stays where it is."] }
      # Only a small difference can be taken up. With more, the upper stair would be left too low or too high.
      gap.abs > REACH || high + gap < high / 2 ? { 'whole' => whole[gap] } : { 'top' => keep, 'whole' => whole[gap] }
    end

    # The lower stair without its last riser, so that it ends on its last step. Nil without one.
    def short(sa, type)
      lay = Kernel.layout(sa, type)
      return if lay['ramp'] || Kernel.last?(sa, type) || lay['count'] < 3
      runs = ids(sa['runs'])
      if runs[-1]['n'] > 1 then runs[-1] = runs[-1].merge('n' => runs[-1]['n'] - 1)
      elsif runs.length > 1 then runs.pop
      else return
      end
      n = lay['placed'] - 1
      sa.merge('height' => n * lay['riser'], 'runs' => runs, 'steps' => { 'n' => n, 'h' => n * lay['riser'] })
    end

    # Divides the steps so that the landing stays as near as can be to where the two met, with one
    # riser height for all of them. Changes ra and rb. => the number of steps
    def split_steps(type, meet, total, ra, rb, complete)
      sum = lambda { |l| l.map { |r| r['n'] }.inject(0, :+) }
      na, nb = sum[ra], sum[rb]
      least, = Kernel.solve(type, total)
      list = Kernel.ramp?(type) || type['mode'] == 'exact' ? [least] : (least..least + 3).to_a | ([na + nb].select { |n| n >= least })
      n, low = list.map do |k|
        r = Kernel.ramp?(type) || type['mode'] != 'exact' ? total / k : type['riser']
        x = [[(meet / r).round, ra.length].max, [k - rb.length, ra.length].max].min
        [k, x, (x * r - meet).abs + 5 * (k - na - nb).abs]
      end.min_by { |k| k[2] }
      even = lambda do |runs, more|
        runs.each_index.to_a.reverse_each do |i|
          k = [more, 1 - runs[i]['n']].max
          runs[i] = runs[i].merge('n' => runs[i]['n'] + k)
          more -= k
          break if more.zero?
        end
      end
      even[ra, low - na]
      even[rb, n - low - nb] if complete
      n
    end

    # True when run i stands where it would by itself, so it need not remember a place.
    def close?(spec, type, i)
      bare = spec['runs'][i].reject { |k, _| k == 'offset' }
      a, = start_of(spec, type, i)
      b, = start_of(spec.merge('runs' => spec['runs'][0...i] + [bare]), type, i)
      Kernel.sub(a, b).map(&:abs).max < 20
    end

    # ---------- checks ----------

    # => [what makes this shape impossible or nil, a warning or nil]
    def trouble(lay, type)
      runs = lay['runs']
      flat = runs.map { |q| q['len'] < 0.01 ? [] : Kernel.run_plan(q, q['w']) }
      lands = lay['landings'].map { |l| Kernel.fan(l['poly']) }
      hit = lambda { |a, b| a.any? { |x| b.any? { |y| Kernel.overlap?(x, y) } } }
      lands.each_with_index do |l, i|
        return ["Run #{i + 2} would run through run #{i + 1}.", nil] if hit[flat[i], flat[i + 1]]
        return ["There is no room for the landing between run #{i + 1} and run #{i + 2}.", nil] if hit[l, flat[i]] || hit[l, flat[i + 1]]
        poly = lay['landings'][i]['poly']
        a, b = runs[i], runs[i + 1]
        edge = [[a['e'], a['d'], a['w']], [b['s'], b['d'], b['w']]].flat_map { |p, d, w| [1, -1].map { |k| Kernel.add(p, Kernel.left(d), k * w / 2) } }
        return ["The landing would not reach both run #{i + 1} and run #{i + 2}.", nil] unless edge.all? { |p| touches?(poly, p) }
      end
      tight = nil
      parts = solids(lay, type, flat, lands)
      parts.each_with_index do |b, j|
        parts.first([j - 1, 0].max).each_with_index do |a, i|
          next if i.even? && j == i + 2 # neighbouring runs were checked above
          free = clearance(a, b) or next
          return ["#{b['name']} would hit #{a['name'].sub(/\A./, &:downcase)}.", nil] if free < 0
          tight = [free, a, b] if tight.nil? || free < tight[0]
        end
      end
      [nil, tight && tight[0] < HEAD ? "Only #{tight[0].round} mm of headroom above #{tight[1]['name'].sub(/\A./, &:downcase)}." : nil]
    end

    def touches?(poly, p)
      poly.each_with_index.any? do |b, i|
        a = poly[i - 1]
        v = Kernel.sub(b, a)
        n = Kernel.dot(v, v)
        next false if n < 1e-6
        t = [[Kernel.dot(Kernel.sub(p, a), v) / n, 0].max, 1].min
        Kernel.sub(p, Kernel.add(a, v, t)).map(&:abs).max < 2
      end
    end

    # Each part with the heights of its top and its underside at a place in plan.
    def solids(lay, type, flat, lands)
      k = lay['riser'] / lay['going']
      built = Kernel.built?(type)
      drop = if built then Assembled.hang(lay, type) - lay['riser']
             elsif type['under'] == 'step' then type['waist'] + (type['nosing'] + type['waist']) * k
             else type['waist'] * Math.sqrt(1 + k * k)
             end
      under = built ? Assembled.under_landing(type) : 0.0
      lay['runs'].each_with_index.flat_map do |q, i|
        up = lambda { |p| Kernel.dot(Kernel.sub(p, q['s']), q['d']) * k }
        nos = lay['ramp'] ? 0.0 : lay['riser']
        out = [{ 'name' => "Run #{i + 1}", 'tris' => flat[i], 'top' => lambda { |p| q['z0'] + nos + up[p] }, 'low' => lambda { |p| q['z0'] + up[p] - drop } }]
        l = lay['landings'][i]
        out << { 'name' => "Landing #{i + 1}", 'tris' => lands[i], 'top' => lambda { |_| l['z'] }, 'low' => lambda { |_| l['z'] - [l['t'], under].max } } if l
        out
      end
    end

    # Least room between a lower part and one above it, or nil when they are not above each other.
    def clearance(a, b)
      a['tris'].flat_map do |s|
        b['tris'].map do |t|
          next unless Kernel.overlap?(s, t)
          poly = t
          turn = Kernel.cross(Kernel.sub(s[1], s[0]), Kernel.sub(s[2], s[0])) >= 0 ? 1 : -1
          3.times do |i|
            v = Kernel.left(Kernel.sub(s[i], s[i - 1]))
            poly = Kernel.clip(poly, s[i - 1], v.map { |x| x * turn })
          end
          poly.map { |p| b['low'][p] - a['top'][p] }.min
        end
      end.compact.min
    end
  end
end
