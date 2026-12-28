module JNRStair
  # Stairs put together from treads, risers, landing plates and supports, in steel or wood. All in mm,
  # without SketchUp calls. The supports are swept the same way as rails, so corners are mitred.
  #   stringer: beside the steps, which end against it    carriage: under the steps, with a bracket each
  # Everything stays inside the width of the stair, so railings, landings and checks are the same.
  module Assembled
    SUPPORTS = %w[none stringer carriage].freeze
    FLOOR = 1e-4

    module_function

    def on?(type) type['build'] == 'assembled' && type['form'] != 'ramp' end

    def rail() JNRRailing::Kernel end

    # Sizes that belong together. prof: the outline of a support from the library, or nil for a plate.
    def sizes(lay, type, prof = nil)
      out = prof ? Profile.placed(prof, 'tc', 0, 0)[0] : nil
      wide, high = out ? Profile.size(prof) : [type['sup_t'], type['sup_h']]
      out ||= [[-wide / 2, -high], [wide / 2, -high], [wide / 2, 0.0], [-wide / 2, 0.0]]
      rt = type['riser_on'] ? type['riser_t'] : 0.0
      { wide: wide, high: high, out: out, plate: prof.nil?, rt: rt, back: type['nosing'] + rt, tt: type['tread_t'], lt: landing_t(type),
        k: lay['riser'] / lay['going'], r: lay['riser'], g: lay['going'], up: type['sup_up'],
        left: type['sup_left'], right: type['sup_right'], behind: type['riser_join'] == 'behind' && type['riser_on'],
        in: { 1 => type['sup_in_left'], -1 => type['sup_in_right'] }, foot: FLOOR - type['sup_down'], top: type['sup_top'] == 'level' ? lay['height'] : nil }
    end

    def landing_t(type) type['land_kind'] == 'slab' ? type['landing_t'] : type['tread_t'] end

    # How far the lowest part hangs below the line over the nosings, measured upright.
    def hang(lay, type, prof = nil)
      s = sizes(lay, type, prof)
      deep = s[:high] * Math.sqrt(1 + s[:k]**2)
      list = [s[:r] + s[:tt] + s[:back] * s[:k]]
      list << deep - s[:up] if [s[:left], s[:right]].include?('stringer')
      list << s[:r] + s[:tt] + s[:back] * s[:k] + deep if [s[:left], s[:right]].include?('carriage') || type['sup_mid'].to_i > 0
      list.max
    end

    # The same below the top of a landing, at its supports.
    def under_landing(type)
      sides = [type['sup_left'], type['sup_right']]
      list = [landing_t(type)]
      list << type['sup_h'] - type['sup_up'] if sides.include?('stringer')
      list << type['sup_h'] + landing_t(type) if sides.include?('carriage') || type['sup_mid'].to_i > 0
      list.max
    end

    # => { :plates  => [[name, outline, top, thickness, material], ...]
    #      :solids  => [[name, faces, material, lines to hide, length], ...]
    #      :pieces  => [[name, side outline [along, up], width, material, whether its base is hidden, [[place, way], ...]], ...] }
    def parts(lay, type, prof = nil)
      s = sizes(lay, type, prof)
      out = { plates: [], solids: [], pieces: [] }
      steps(out, lay, type, s)
      out[:plates] << ['First step', first(lay, s), 0.0, s[:tt], 'mat_tread'] if lay['first']
      lay['landings'].each_index { |i| out[:plates] << [lay['landings'][i]['last'] ? 'Last step' : "Landing #{i + 1}", outline(lay, s, i, true), lay['landings'][i]['z'], s[:lt], type['land_kind'] == 'slab' ? 'mat_struct' : 'mat_tread'] }
      [['Left', 1, s[:left]], ['Right', -1, s[:right]]].each do |name, side, kind|
        next if kind == 'none'
        legs(side_items(lay, s, side, kind)).each_with_index { |l, i| support(out, lay, type, s, "#{name} #{kind} #{i + 1}", l, kind) }
      end
      middle(lay, type, s).each_with_index { |l, i| support(out, lay, type, s, "Middle support #{i + 1}", l, 'carriage') }
      out[:pieces] = out[:pieces].group_by { |p| p[0, 5] }.map { |k, l| k + [l.map { |p| p[5] }] }
      out
    end

    # The step at the lower floor. Beside the stringers it stops, between them it goes on to the riser.
    def first(lay, s)
      q = lay['runs'][0]
      a, b = span(lay, s, q)
      w = q['w'] / 2
      l = lay['first']['len']
      n = s[:back] - s[:rt]
      Kernel.tidy([[-l, w], [0, w], [0, b], [n, b], [n, a], [0, a], [0, -w], [-l, -w]].map { |u, v| spot(q, u, v) })
    end

    # From where to where the steps go across a run, counted from its middle to the left.
    def span(lay, s, q = nil)
      half = (q ? q['w'] : lay['width']) / 2
      [-half + (s[:right] == 'stringer' ? s[:wide] : 0), half - (s[:left] == 'stringer' ? s[:wide] : 0)]
    end

    # How much of each edge a stringer takes, for a railing to keep clear of: [left, right].
    def beside(lay, type, prof = nil)
      a, b = span(lay, sizes(lay, type, prof))
      [lay['width'] / 2 - b, a + lay['width'] / 2].map { |v| v.round(3) }
    end

    def spot(q, u, v) Kernel.add(Kernel.add(q['s'], q['d'], u), Kernel.left(q['d']), v) end

    # ---------- treads and risers ----------

    def steps(out, lay, type, s)
      a = b = wide = nil
      put = lambda do |name, q, u, z, shape, mat|
        out[:pieces] << [name, shape.map { |p| p.map { |c| c.round(3) } }, wide, mat, false, [spot(q, u, (a + b) / 2) + [z], q['d']]]
      end
      lay['runs'].each_with_index do |q, i|
        n = q['n']
        up = lay['landings'][i]
        a, b = span(lay, s, q)
        wide = (b - a).round(3)
        raise 'There is no room between the stringers. Make the stair wider or the stringers thinner.' if wide < 100
        treads = n - 1
        treads.times do |j|
          stop = (j + 1) * s[:g] + s[:back] - (s[:behind] ? s[:rt] : 0.0)
          stop = q['len'] if j == treads - 1 && (up.nil? || s[:lt] > s[:r] - 0.5)
          long = stop - j * s[:g]
          put['Tread', q, j * s[:g], q['z0'] + (j + 1) * s[:r], [[0, 0], [long, 0], [long, -s[:tt]], [0, -s[:tt]]], 'mat_tread']
        end
        next if s[:rt] < 0.1
        n.times do |j|
          next if j >= treads && up.nil?
          high = s[:r] - (j < treads ? s[:tt] : s[:lt])
          next if high < 1
          low = s[:behind] && j > 0 ? -s[:tt] : 0 # it covers the end of the tread below it
          put['Riser', q, j * s[:g] + type['nosing'], q['z0'] + j * s[:r], [[0, low], [s[:rt], low], [s[:rt], high], [0, high]], 'mat_riser']
        end
      end
    end

    # ---------- landings ----------

    # The outline of a landing between its supports. plate: only stringers take room from it, and it
    # reaches under the first riser of the next run.
    def outline(lay, s, i, plate)
      a, b = lay['runs'][i], lay['runs'][i + 1]
      ends = [[1, s[:left]], [-1, s[:right]]].map do |side, kind|
        inset = kind == 'none' || (plate && kind != 'stringer') ? 0.0 : s[:wide]
        from = Kernel.add(a['e'], Kernel.left(a['d']), side * (a['w'] / 2 - inset))
        to = Kernel.add(b['s'], Kernel.left(b['d']), side * (b['w'] / 2 - inset))
        list = path(lay, side, inset)
        mine = list.select do |c|
          t = c[:s]
          c[:k] == :flat && (t['land'] == i || (t['run'] == i && c[:u] > 0.5) || (t['run'] == i + 1 && c[:u] < 0.5))
        end
        [from] + mine.flat_map { |c| [c[:p], c[:q]] } + [to]
      end
      tip = plate && s[:rt] > 0 ? [ends[0], ends[1]].map { |l| Kernel.add(l[-1], b['d'], s[:back]) } : []
      loop = Kernel.tidy((ends[0] + tip + ends[1].reverse).each_with_object([]) { |p, o| o << p if o.empty? || Math.hypot(*Kernel.sub(p, o[-1])) > 0.05 })
      loop.length > 2 && !Profile.crossed?(loop) ? loop : lay['landings'][i]['poly']
    end

    # One side of the stair as pieces, moved in by inset. Heights are those of the nosings and landings.
    def path(lay, side, inset)
      segs = []
      corner = lambda { |p, r, k| Kernel.add(p, Kernel.left(r['d']), k * r['w'] / 2) }
      k = lay['riser'] / lay['going']
      lay['runs'].each_with_index do |q, i|
        z = q['z0'] + lay['riser']
        if q['len'] > 0.01
          segs << { 'a' => corner[q['s'], q, side] + [z], 'b' => corner[q['e'], q, side] + [z + q['len'] * k], 'k' => 'run', 'run' => i, 'z0' => q['z0'] }
        end
        l = lay['landings'][i]
        b = lay['runs'][i + 1]
        next unless l && b
        walk = rail.edge_walk(l['poly'], corner[q['e'], q, side], corner[q['e'], q, -side], corner[b['s'], b, side])
        walk.each_cons(2) { |p, r| segs << { 'a' => p + [l['z']], 'b' => r + [l['z']], 'k' => 'flat', 'land' => i } if Math.hypot(*Kernel.sub(r, p)) > 0.5 }
      end
      segs.empty? ? [] : rail.pieces(segs, -side * inset, false)
    end

    # ---------- supports ----------

    # What a support passes, piece by piece: { :p, :q, :d, :len, :run or :land }
    # Round an inside corner stringers meet on the mitre. Carriages stop at it, as steps lie there.
    def side_items(lay, s, side, kind)
      inset = kind == 'carriage' ? [s[:in][side], [lay['runs'].map { |q| q['w'] }.min / 2 - s[:wide] - 20, 0].max].min : 0.0
      path(lay, side, s[:wide] / 2 + inset).map do |c|
        t = c[:s]
        if kind == 'carriage'
          from, to = [c[:u], 0.0].max, [c[:u] + c[:len], t[:len]].min
          next if to - from < 1
          c = c.merge(p: Kernel.add(c[:p], c[:d], from - c[:u]), q: Kernel.add(c[:p], c[:d], to - c[:u]), len: to - from, u: from)
        end
        item = { p: c[:p], q: c[:q], d: c[:d], len: c[:len] }
        next item.merge(land: t['land']) if t['land']
        # Where a run was made longer round a corner, that part belongs to the landing.
        c[:k] == :run ? item.merge(run: t['run'], u: c[:u]) : item.merge(land: c[:u] > 0.5 ? t['run'] : t['run'] - 1)
      end.compact.reject { |c| c[:land] && c[:land] < 0 }
    end

    # Straight stretches: { :items, :n0, :n1 (how its ends are cut, seen from above), :trim0, :trim1 }
    def legs(items)
      out = []
      items.each do |c|
        l = out[-1]
        e = l && l[:items][-1]
        near = e && Math.hypot(*Kernel.sub(c[:p], e[:q])) < 1
        same = near && Kernel.dot(c[:d], e[:d]) > 0.99999
        if same then l[:items] << c
        else
          n = near && Kernel.dot(c[:d], e[:d]) > -0.9 ? Kernel.add(e[:d], c[:d]) + [0.0] : nil
          l[:n1] = n if n
          out << { items: [c], n0: n }
        end
      end
      out
    end

    # Supports under the middle. Under a landing they go on to its far side, or to the one they meet.
    def middle(lay, type, s)
      m = type['sup_mid'].to_i
      return [] if m < 1
      runs = lay['runs']
      out = []
      m.times do |c|
        share = (c + 1.0) / (m + 1) - 0.5
        items = nil
        runs.each_with_index do |q, i|
          v = q['w'] * share
          next if q['len'] < 0.01 && lay['landings'][i].nil?
          items ||= back(lay, s, i, v, m)
          items << { p: spot(q, 0, v), q: spot(q, q['len'], v), d: q['d'], len: q['len'], run: i, u: 0.0 } if q['len'] > 0.01
          b = runs[i + 1]
          if b
            a, z = spot(q, q['len'], v), spot(b, 0, b['w'] * share)
            t = Kernel.sub(z, a)
            far = Kernel.dot(t, q['d'])
            if Kernel.dot(q['d'], b['d']) > 0.99999 && Kernel.cross(q['d'], t).abs < 1 && far > 1
              items << { p: a, q: z, d: q['d'], len: far, land: i }
              next
            end
            far = reach(outline(lay, s, i, false), a, q['d'])
            items << { p: a, q: Kernel.add(a, q['d'], far), d: q['d'], len: far, land: i } if far > 1
          end
          cut = items[0][:cut]
          out << { items: items, n0: cut }
          items = nil
        end
      end
      out.reject { |l| l[:items].empty? }
    end

    # The part of a middle support under the landing before run i.
    def back(lay, s, i, v, m)
      return [] if i.zero?
      q, e = lay['runs'][i], lay['runs'][i - 1]
      a = spot(q, 0, v)
      way = q['d'].map(&:-@)
      far = reach(outline(lay, s, i - 1, false), a, way)
      cut = nil
      x = Kernel.cross(way, e['d'])
      if x.abs > 0.05
        m.times do |c|
          p = spot(e, e['len'], e['w'] * ((c + 1.0) / (m + 1) - 0.5))
          t = Kernel.cross(Kernel.sub(p, a), e['d']) / x - s[:wide] / 2 / x.abs
          along = Kernel.dot(Kernel.sub(Kernel.add(a, way, t), p), e['d'])
          next unless t < far && along > -s[:wide] && along < reach(outline(lay, s, i - 1, false), p, e['d']) + 1
          far = t
          cut = Kernel.left(e['d']) + [0.0]
        end
      end
      far > 1 ? [{ p: Kernel.add(a, way, far), q: a, d: q['d'], len: far, land: i - 1, cut: cut }] : []
    end

    # How far a place in or on an outline is from its other side.
    def reach(poly, p, d)
      list = poly.each_index.map do |i|
        a, v = poly[i - 1], Kernel.sub(poly[i], poly[i - 1])
        x = Kernel.cross(d, v)
        next if x.abs < 1e-6
        w = Kernel.sub(a, p)
        t = Kernel.cross(w, v) / x
        k = Kernel.cross(w, d) / x
        t if t > 1 && k > -1e-6 && k < 1 + 1e-6
      end.compact
      list.min || 0.0
    end

    # Makes one support, and the brackets on it. Its top runs along the steps and level along landings.
    def support(out, lay, type, s, name, leg, kind)
      items = leg[:items]
      low = kind == 'carriage'
      at = 0.0
      lines = items.map do |c|
        from = at
        at += c[:len]
        if c[:run]
          q = lay['runs'][c[:run]]
          zero = q['z0'] + s[:r] + (low ? -s[:r] - s[:tt] - s[:back] * s[:k] : s[:up])
          { u0: from - c[:u], z: zero, k: s[:k], from: from, to: at, run: c[:run] }
        else { u0: from, z: lay['landings'][c[:land]]['z'] + (low ? -s[:lt] : s[:up]), k: 0.0, from: from, to: at }
        end
      end
      lines = lines.each_with_object([]) { |l, o| o.any? && l[:k].zero? && o[-1][:k].zero? && (l[:z] - o[-1][:z]).abs < 0.01 ? o[-1][:to] = l[:to] : o << l }
      high = lambda { |l, u| l[:z] + (u - l[:u0]) * l[:k] }
      cross = lambda { |a, b| (a[:k] - b[:k]).abs > 1e-9 ? (b[:z] - b[:u0] * b[:k] - a[:z] + a[:u0] * a[:k]) / (a[:k] - b[:k]) : nil }
      # Under a landing it stays below, up to the edge. Under a thick slab it steps up there.
      edge = lambda { |a, b| low && a[:k].zero? && b[:run] ? b[:u0] + (s[:rt] > 0 ? s[:back] : 0.0) : -1e9 }
      # A landing too short to run level on: the two slopes stop halfway.
      (1..lines.length - 2).to_a.reverse_each do |n|
        a, b, c = lines[n - 1, 3]
        next unless (x = cross[a, b]) && (y = cross[b, c]) && x > [y, edge[b, c]].max - 1
        a[:to] = (b[:from] + b[:to]) / 2
        lines.delete_at(n)
      end
      # A bend needs some room before the end, or the lower side of the support would fold.
      room = s[:high] * Math.tan(Math.atan(s[:k]) / 2) + 1
      last = at - room - (leg[:n1] ? s[:wide] / 2 : 0.0)
      first = leg[:n0] ? s[:wide] / 2 + 1 : 0.01
      # Stretches between places where the height jumps, each with the points of its top.
      now = lines[0]
      pts = [[0.0, high[now, 0.0]]]
      sets = []
      lines.drop(1).each do |b|
        u = cross[now, b]
        next if u && u >= last
        stop = edge[now, b]
        if u.nil? || (u < stop - 0.5 && stop > pts[-1][0] + 1 && stop < at - 1)
          w = u.nil? ? [now[:to], pts[-1][0] + 1].max : stop
          sets << pts + [[w, high[now, w]]]
          pts = [[w, high[b, w]]]
        elsif u <= pts[-1][0] + 0.01 || (sets.empty? && pts.length == 1 && u < first) then pts[-1] = [pts[-1][0], high[b, pts[-1][0]]]
        else pts << [u, high[b, u]]
        end
        now = b
      end
      sets << pts + [[at, high[now, at]]]
      p0, d = items[0][:p], items[0][:d]
      place = lambda { |u| Kernel.add(p0, d, u) }
      sets.each_with_index do |list, i|
        line = { 'pts' => list.map { |u, z| place[u] + [z] }, 'closed' => false, 'off' => 0.0, 'n0' => i.zero? ? leg[:n0] : nil, 'n1' => i == sets.length - 1 ? leg[:n1] : nil }
        faces = above(sweep(line, s[:out]), s[:foot])
        faces = above(faces.map { |f| f.reverse.map { |p| [p[0], p[1], -p[2]] } }, -s[:top]).map { |f| f.reverse.map { |p| [p[0], p[1], -p[2]] } } if s[:top] && faces.any?
        faces = weld(faces)
        next if faces.empty?
        long = list.each_cons(2).map { |a, b| Math.hypot(b[0] - a[0], b[1] - a[1]) }.inject(0, :+)
        hide = []
        brackets(out, lay, s, name, lines, [leg[:n0] ? s[:wide] / 2 : 0.0, at - (leg[:n1] ? s[:wide] / 2 : 0.0)], place, d, hide) if low && i.zero?
        out[:solids] << [sets.length > 1 ? "#{name} part #{i + 1}" : name, faces, 'mat_sup', hide, long]
      end
    end

    # The filling between a support and each step on it. hide: lines under a plate's own brackets.
    def brackets(out, lay, s, _name, lines, range, place, d, hide)
      lines.select { |l| l[:run] }.each do |l|
        q = lay['runs'][l[:run]]
        up = lay['landings'][l[:run]]
        treads = q['n'] - 1
        top_line = lambda { |u| l[:z] + (u - l[:u0]) * l[:k] }
        q['n'].times do |j|
          next if j >= treads && up.nil?
          top = q['z0'] + (j + 1) * s[:r] - (j < treads ? s[:tt] : s[:lt])
          a = l[:u0] + j * s[:g] + s[:back]
          b = l[:u0] + (top - l[:z]) / l[:k]
          from, to = [a, range[0]].max, [b, range[1]].min
          next if to - from < 5
          shape = [[from, top_line[from]], [from, top], [to, top]]
          shape << [to, top_line[to]] if top - top_line[to] > 0.05
          next if shape.any? { |p| p[1] < FLOOR }
          out[:pieces] << ['Bracket', shape.map { |u, z| [(u - from).round(2) + 0.0, (z - top).round(2) + 0.0] }, s[:wide].round(3), 'mat_sup', s[:plate], [place[from] + [top], d]]
          next unless s[:plate]
          [1, -1].each { |e| hide << [[from, top_line[from]], [to, top_line[to]]].map { |u, z| Kernel.add(place[u], Kernel.left(d), e * s[:wide] / 2) + [z] } }
        end
      end
    end

    # ---------- solids ----------

    # The outside of a shape swept along a line, as flat faces that look out.
    def sweep(line, outline)
      rings = rail.rings(line, outline)
      n = outline.length
      faces = rings.each_cons(2).flat_map { |a, b| n.times.map { |j| k = (j + 1) % n; [a[j], b[j], b[k], a[k]] } }
      faces << rings[0].dup << rings[-1].reverse
      outward(faces)
    end

    def outward(faces)
      c = faces[0][0]
      v = faces.map do |f|
        (1..f.length - 2).map do |i|
          a, b, d = [f[0], f[i], f[i + 1]].map { |p| 3.times.map { |k| p[k] - c[k] } }
          a[0] * (b[1] * d[2] - b[2] * d[1]) - a[1] * (b[0] * d[2] - b[2] * d[0]) + a[2] * (b[0] * d[1] - b[1] * d[0])
        end.inject(0.0, :+)
      end.inject(:+)
      v < 0 ? faces.map(&:reverse) : faces
    end

    # The part of a solid above a level, closed again there.
    def above(faces, level)
      return faces if faces.all? { |f| f.all? { |p| p[2] > level } }
      cuts = []
      out = faces.flat_map { |f| upper(f, level, cuts) }
      out + rings_of(cuts).map(&:reverse)
    end

    # Corners that nearly fall together become one, as SketchUp would make them.
    def weld(faces)
      known = []
      faces.map do |f|
        ring = f.map { |p| known.find { |q| 3.times.all? { |i| (p[i] - q[i]).abs < 0.05 } } || (known << p && p) }
        ring = ring.each_index.reject { |i| ring[i].equal?(ring[i - 1]) }.map { |i| ring[i] }
        ring.length > 2 ? ring : nil
      end.compact
    end

    # The parts of one face above a level. The new edges are added to cuts, in the order they run.
    def upper(f, level, cuts)
      over = f.map { |p| p[2] > level }
      return [f] if over.all?
      return [] if over.none?
      start = f.each_index.find { |i| !over[i - 1] && over[i] }
      f, over = f.rotate(start), over.rotate(start)
      chains = []
      f.each_with_index do |b, i|
        a = f[i - 1]
        if over[i] != over[i - 1]
          t = (level - a[2]) / (b[2] - a[2])
          x = [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, level]
          over[i] ? chains << [x] : chains[-1] << x
        end
        chains[-1] << b if over[i]
      end
      # Entries and exits in the order they lie along the cut belong together two by two.
      ends = chains.each_with_index.flat_map { |c, k| [[c[0], k, :in], [c[-1], k, :out]] }
      far = ends.map(&:first).combination(2).max_by { |p, q| Math.hypot(p[0] - q[0], p[1] - q[1]) }
      way = Kernel.sub(far[1], far[0])
      mate = {}
      ends.sort_by { |p, _, _| Kernel.dot(p, way) }.each_slice(2) { |p, q| mate[p[1, 2]] = q[1, 2]; mate[q[1, 2]] = p[1, 2] }
      left = chains.each_index.to_a
      loops = []
      until left.empty?
        k = first = left[0]
        ring = []
        loop do
          left.delete(k)
          ring.concat(chains[k])
          to = mate[[k, :out]]
          cuts << [chains[k][-1], chains[to[0]][0]]
          k = to[0]
          break if k == first || !left.include?(k)
        end
        loops << ring
      end
      loops
    end

    # Loops made of edges that follow each other.
    def rings_of(edges)
      edges = edges.reject { |a, b| Math.hypot(a[0] - b[0], a[1] - b[1]) < 1e-4 }
      out = []
      until edges.empty?
        ring = edges.shift.dup
        while (i = edges.index { |a, _| Math.hypot(a[0] - ring[-1][0], a[1] - ring[-1][1]) < 1e-2 })
          b = edges.delete_at(i)[1]
          break if Math.hypot(b[0] - ring[0][0], b[1] - ring[0][1]) < 1e-2
          ring << b
        end
        out << ring if ring.length > 2
      end
      out
    end

    # ---------- parts list ----------

    # => [[part, length, width, thickness or height, count], ...]
    def cut_list(lay, type, prof = nil)
      p = parts(lay, type, prof)
      rows = p[:pieces].map do |name, shape, wide, _, _, places|
        u, z = shape.transpose.map { |c| c.max - c.min }
        size = { 'Tread' => [wide, u, z], 'Riser' => [wide, z, u] }[name] || [u, z, wide]
        [name, *size.map { |c| c.round(1) }, places.length]
      end
      rows += p[:plates].map do |name, poly, _, t, _|
        a, b = poly.transpose.map { |c| c.max - c.min }
        [name, a.round(1), b.round(1), t.round(1), 1]
      end
      s = sizes(lay, type, prof)
      rows + p[:solids].map { |name, _, _, _, long| [name, long.round(1), s[:high].round(1), s[:wide].round(1), 1] }
    end
  end
end
