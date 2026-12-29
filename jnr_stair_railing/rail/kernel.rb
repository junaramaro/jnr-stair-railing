module JNRRailing
  # Railing layout in millimetres, with no SketchUp calls.
  # A path is a list of straight parts, each with a line to follow (the nosing
  # line on a stair) and the surface to stand on (treads, landing or floor).
  module Kernel
    module_function

    RAIL = { 'shape' => 'Rail round 42', 'h' => 900.0, 'off' => 0.0, 'n' => 1, 'step' => 120.0, 'mat' => '' }.freeze
    TYPE = {
      'v' => 1, 'offset' => 60.0, 'drop' => 0.0, 'ext' => 0.0, 'join' => 'auto', 'corner' => 'one',
      'tip_a' => 'straight', 'tip_b' => 'straight', 'tip_down' => 150.0, 'lift' => 0.0, 'top' => 'step',
      'rails' => [RAIL],
      'bal' => { 'mode' => 'none', 'count' => 2, 'space' => 120.0, 'on' => 'floor', 'lo' => 0.0, 'to' => 'top', 'hi' => 0.0, 'parts' => [{ 'shape' => 'Bar round 16' }], 'mat' => '' },
      'post' => { 'shape' => 'Post round 48', 'comp' => '', 'mid_shape' => '', 'mid_comp' => '', 'mid_up' => 0.0, 'ends' => true, 'corners' => true, 'slopes' => true, 'max' => 1500.0, 'up' => 0.0, 'stand' => 'land', 'mat' => '' },
      'fill' => { 'kind' => 'none', 't' => 10.0, 'gap' => 40.0, 'low' => 80.0, 'high' => 60.0, 'comp' => '', 'mat' => '' },
      'wall' => { 'fix' => false, 'max' => 1000.0, 'mat' => '' } # brackets that hold the top rail to the wall its line is on
    }.freeze
    LIMITS = { 'offset' => [-500, 2000], 'drop' => [0, 2000], 'ext' => [0, 1000], 'ext_end' => [0, 1000], 'tip_down' => [80, 1000], 'h' => [20, 3000], 'off' => [-500, 500], 'n' => [1, 40],
               'step' => [10, 1000], 'count' => [1, 8], 'space' => [30, 5000], 'max' => [0, 10_000], 'up' => [-500, 1000], 'mid_up' => [-500, 1000], 't' => [2, 200],
               'gap' => [0, 500], 'low' => [0, 2000], 'high' => [0, 2000], 'lo' => [-2000, 2000], 'hi' => [-2000, 2000], 'lift' => [-10_000, 10_000], 'aside' => [-2000, 2000] }.freeze
    RAILS = (1..30).map(&:to_s).freeze # a rail by its place in the list, counted from 1
    TIPS = %w[straight down post].freeze # how the handrail ends past its last post
    CHOICE = { 'tip_a' => TIPS, 'tip_b' => TIPS, 'top' => %w[step floor], 'join' => %w[auto vertical], 'corner' => %w[one mitre square], 'mode' => %w[none tread space], 'on' => %w[floor rail] + RAILS, 'to' => %w[top] + RAILS, 'kind' => %w[none panel comp], 'stand' => %w[land step edge] }.freeze
    SHORT = 450.0 # two posts closer than this at the top of a stair stand in each other's way
    MAX_PARTS = 5000
    CURVE = 25.0 # a turn up to this many degrees is part of a curve, and is never cut

    STARTERS = {
      'Timber balusters 900' => { 'corner' => 'mitre', 'offset' => 70.0, 'rails' => [{ 'shape' => 'Rail handrail 60 x 50', 'h' => 900.0, 'mat' => 'JNR Railing timber' }, { 'shape' => 'Bar timber 35', 'h' => 110.0, 'mat' => 'JNR Railing timber' }],
                                  'bal' => { 'mode' => 'tread', 'count' => 2, 'space' => 125.0, 'on' => 'rail', 'parts' => [{ 'shape' => 'Bar timber 35' }], 'mat' => 'JNR Railing timber' },
                                  'post' => { 'shape' => 'Post timber 90', 'max' => 0.0, 'up' => 60.0, 'mat' => 'JNR Railing timber' } },
      'Steel posts and cables 950' => { 'corner' => 'mitre', 'ext' => 300.0, 'rails' => [{ 'shape' => 'Rail round 42', 'h' => 950.0 }, { 'shape' => 'Cable 8', 'h' => 120.0, 'n' => 7, 'step' => 110.0 }],
                                        'post' => { 'shape' => 'Post round 48', 'max' => 1200.0 } },
      'Glass panels 1000' => { 'corner' => 'mitre', 'rails' => [{ 'shape' => 'Rail square 40', 'h' => 1000.0 }], 'post' => { 'shape' => 'Post square 50', 'max' => 1200.0 },
                               'fill' => { 'kind' => 'panel' } },
      'Flat bar 900' => { 'corner' => 'mitre', 'rails' => [{ 'shape' => 'Rail flat bar 50 x 10', 'h' => 900.0 }, { 'shape' => 'Rail flat bar 50 x 10', 'h' => 130.0 }],
                          'bal' => { 'mode' => 'space', 'space' => 110.0, 'on' => 'rail', 'parts' => [{ 'shape' => 'Bar square 16' }] },
                          'post' => { 'shape' => 'Post square 50', 'max' => 0.0 } },
      'Wall handrail 900' => { 'offset' => 75.0, 'rails' => [{ 'shape' => 'Rail round 42', 'h' => 900.0 }], 'post' => { 'shape' => '' }, 'wall' => { 'fix' => true, 'max' => 1000.0 } }
    }.freeze

    # ---------- types ----------

    def tidy_value(key, v, default)
      if CHOICE[key] then CHOICE[key].include?(v) ? v : default
      elsif LIMITS[key]
        f = Float(v) rescue default.to_f
        f = default.to_f if f.nan? || f.infinite?
        f = [[f, LIMITS[key][0]].max, LIMITS[key][1]].min
        default.is_a?(Integer) ? f.round : f.to_f
      elsif default == true || default == false then v ? true : false
      elsif default.is_a?(String) then v.to_s
      else v
      end
    end

    def tidy_part(h, base)
      h = {} unless h.is_a?(Hash)
      base.merge(h).map { |k, v| [k, base.key?(k) ? tidy_value(k, v, base[k]) : v] }.to_h
    end

    # Fills gaps, limits sizes and keeps settings written by newer versions.
    def clean_type(h)
      h = {} unless h.is_a?(Hash)
      t = TYPE.merge(h)
      %w[offset drop ext join corner tip_a tip_b tip_down lift top].each { |k| t[k] = tidy_value(k, t[k], TYPE[k]) }
      # Before 2.8 both ends had one number.
      t['ext_end'] = tidy_value('ext_end', h.key?('ext_end') ? h['ext_end'] : t['ext'], 0.0)
      t['rails'] = (t['rails'].is_a?(Array) ? t['rails'] : []).first(30).map { |r| tidy_part(r, RAIL) }
      %w[bal post fill wall].each { |k| t[k] = tidy_part(h[k], TYPE[k]) }
      # Before 2.9 both ends had one switch.
      own = h['post'].is_a?(Hash) ? h['post'] : {}
      %w[first last].each { |k| t['post'][k] = own.key?(k) ? (own[k] ? true : false) : t['post']['ends'] }
      parts = t['bal']['parts']
      parts = (parts.is_a?(Array) ? parts : []).select { |p| p.is_a?(Hash) && (p['shape'] || p['comp']) }.first(12)
      t['bal']['parts'] = parts.empty? ? TYPE['bal']['parts'] : parts
      t
    end

    # Balusters that end at a rail keep to that rail when another one is taken away.
    def drop_rail(t, i)
      return if t['rails'].length < 2 || !t['rails'][i]
      t['rails'].delete_at(i)
      { 'on' => 'rail', 'to' => 'top' }.each do |k, other|
        n = t['bal'][k].to_i - 1
        next if n < 0
        t['bal'][k] = n == i ? other : (n > i ? n : n + 1).to_s
      end
    end

    # ---------- posts ----------

    # The posts in between can be another kind than those at ends, corners and slopes. Without one they are all alike.
    def mids?(type) !type['post']['mid_shape'].empty? && !type['post']['shape'].empty? end

    # The size of a post: [across, along, outline]. mid: whether it is one in between.
    def post_size(type, sizes, mid = false) sizes[type['post'][mid && mids?(type) ? 'mid_shape' : 'shape']] end

    # How far a post rises above the top rail. 0 ends it under that rail.
    def post_up(type, mid = false) type['post'][mid && mids?(type) ? 'mid_up' : 'up'] end

    # ---------- vectors ----------

    def add(a, b, k = 1.0) a.zip(b).map { |x, y| x + y * k } end
    def sub(a, b) a.zip(b).map { |x, y| x - y } end
    def dot(a, b) a.zip(b).map { |x, y| x * y }.inject(0.0, :+) end
    def len(a) Math.sqrt(dot(a, a)) end
    def unit(a) l = len(a); l < 1e-9 ? a : a.map { |x| x / l } end
    def cross2(a, b) a[0] * b[1] - a[1] * b[0] end
    def left(d) [-d[1], d[0]] end
    def plan(p) p[0, 2] end

    # ---------- paths ----------

    # One side of a stair, from the record JNR Stair keeps on each stair.
    # more: how far it goes on past the top, level with the upper floor. See TopEnd.
    def stair_path(host, side, more = 0.0)
      segs = stair_edge(host, side)
      return segs unless more > 0 && segs.any?
      a = segs[-1]['b']
      d = unit(sub(plan(a), plan(segs[-1]['a'])))
      segs + [{ 'a' => a, 'b' => add(plan(a), d, more) + [a[2]], 'k' => 'flat' }.merge(segs[-1]['shape'] ? { 'shape' => true } : {})]
    end

    # Half of the width of a run.
    def wide(host, run) (run['w'] || host['width']).to_f / 2 end

    def stair_edge(host, side)
      # A stair made from faces brings both its edges with it.
      if host['sides']
        return host['sides'][side].map do |a, b, za, zb, floor, leg|
          k = (za - zb).abs < 0.01 ? 'flat' : floor ? 'tread' : 'line'
          { 'a' => a + [za], 'b' => b + [zb], 'k' => k }.merge(k == 'tread' ? { 'floor' => floor } : {}).merge('shape' => true).merge(leg ? { 'round' => leg } : {})
        end
      end
      s = side == 'left' ? 1 : -1
      g = host['going'].to_f
      r = host['riser'].to_f
      segs = []
      corner = lambda { |c, d, k, q| add(c, left(d), k * wide(host, q)) }
      host['runs'].each_with_index do |q, i|
        d = q['dir'].map(&:to_f)
        n = q['risers'].to_i
        st = q['start'].map(&:to_f)
        z0 = q['z'].to_f
        z1 = z0 + n * r
        a = corner[st, d, s, q]
        ramp = host['form'] == 'ramp'
        full = q['left'] ? len(sub(q['left'][1][0, 2], q['left'][0][0, 2])) : (n - 1) * g
        b = add(a, d, (n - 1) * g)
        segs << { 'a' => a + [z0 + r], 'b' => b + [z1], 'k' => 'run', 'g' => g, 'r' => r, 'z0' => z0, 'n' => n, 'no' => i } if n > 1 && !ramp
        segs << { 'a' => a + [z0], 'b' => add(a, d, full) + [z1], 'k' => 'ramp', 'z0' => z0 } if ramp
        e = add(st, d, full)
        if !ramp && full > (n - 1) * g + 1
          b2 = corner[e, d, s, q]
          segs << { 'a' => b + [z1], 'b' => b2 + [z1], 'k' => 'flat' }
        end
        nx = host['runs'][i + 1]
        ld = host['landings'][i]
        next unless nx && ld
        d2 = nx['dir'].map(&:to_f)
        s2 = nx['start'].map(&:to_f)
        walk = edge_walk(ld['outline'], corner[e, d, s, q], corner[e, d, -s, q], corner[s2, d2, s, nx])
        walk.each_cons(2) { |p, q2| segs << { 'a' => p + [z1], 'b' => q2 + [z1], 'k' => 'flat' } if len(sub(q2, p)) > 0.5 }
      end
      crossings(segs, s)
    end

    # Where the edge turns straight back on itself, as between two runs without a gap, the railing still has
    # to cross from one to the other.
    def crossings(segs, s)
      way = lambda { |q| unit(sub(plan(q['b']), plan(q['a']))) }
      segs.each_with_index.flat_map do |a, i|
        b = segs[i + 1]
        next [a] unless b && len(sub(plan(a['b']), plan(b['a']))) < 1 && dot(way[a], way[b]) < -0.99
        n = left(way[a])
        z = [a['b'][2]]
        [a, { 'a' => add(plan(a['b']), n, -0.3 * s) + z, 'b' => add(plan(a['b']), n, 0.3 * s) + z, 'k' => 'flat', 'turn' => true }]
      end
    end

    # Follows a landing's edge from one run to the next, on the open side.
    def edge_walk(outline, from, other, to)
      pts = outline.map { |p| p.map(&:to_f) }
      return [from, to] if len(sub(from, to)) < 1
      [from, other, to].each do |c|
        next if pts.any? { |p| len(sub(p, c)) < 1 }
        i = (0...pts.length).find do |k|
          a = pts[k]
          e = sub(pts[(k + 1) % pts.length], a)
          t = dot(sub(c, a), e) / [dot(e, e), 1e-9].max
          t > 0 && t < 1 && (cross2(e, sub(c, a)) / len(e)).abs < 1
        end
        return [from, to] unless i
        pts.insert(i + 1, c)
      end
      at = lambda { |c| pts.index { |p| len(sub(p, c)) < 1 } }
      f = at[from]
      t = at[to]
      o = at[other]
      n = pts.length
      ways = [1, -1].map { |k| (0..n).map { |j| pts[(f + j * k) % n] }.take(((t - f) * k) % n + 1) }
      clear = ways.reject { |way| way.any? { |p| len(sub(p, pts[o])) < 1 } }
      (clear.empty? ? ways : clear).min_by { |way| way.each_cons(2).map { |a, b| len(sub(b, a)) }.inject(0, :+) }
    end

    # A drawn line, slab edge or slope. pts are [x, y, z].
    def drawn_path(pts, closed)
      list = closed ? pts + [pts[0]] : pts
      list.each_cons(2).select { |a, b| len(sub(plan(b), plan(a))) > 1 }.map { |a, b| { 'a' => a, 'b' => b, 'k' => 'line' } }
    end

    # Moves the path sideways (o > 0 is left) and splits it into level and sloping pieces.
    def pieces(segs, o, closed)
      whole = area(segs.map { |s| plan(s['a']) })
      segs = segs.map(&:dup)
      loop do
        return [] if segs.empty?
        segs.each do |s|
          v = sub(plan(s['b']), plan(s['a']))
          s[:len] = len(v)
          s[:d] = unit(v)
          s[:o] = add(plan(s['a']), left(s[:d]), o)
          s[:ua] = 0.0
          s[:ub] = s[:len]
        end
        pairs = segs.each_cons(2).to_a
        pairs << [segs[-1], segs[0]] if closed && segs.length > 2
        pairs.each do |a, b|
          k = cross2(a[:d], b[:d])
          next if k.abs < 1e-3 || o.abs < 0.01
          t = cross2(sub(b[:o], a[:o]), b[:d]) / k
          p = add(a[:o], a[:d], t)
          a[:ub] = t
          b[:ua] = dot(sub(p, b[:o]), b[:d])
        end
        gone = segs.find { |s| s[:ub] - s[:ua] < 1 }
        break unless gone && segs.length > 1
        i = segs.index { |s| s.equal?(gone) }
        # On the inside of a curve its neighbours share the height it had to climb.
        if gone['shape'] && i > 0 && segs[i + 1]
          z = (segs[i - 1]['b'][2] + segs[i + 1]['a'][2]) / 2
          segs[i - 1]['b'] = segs[i - 1]['b'][0, 2] + [z]
          segs[i + 1]['a'] = segs[i + 1]['a'][0, 2] + [z]
        end
        segs.delete_at(i)
      end
      # Moved in too far, a closed shape would turn inside out.
      if closed && o.abs > 0.01 && whole.abs > 1 && (segs.length < 3 || area(segs.map { |s| add(s[:o], s[:d], s[:ua]) }) * whole <= 0)
        raise 'The offset is too large for this closed shape.'
      end
      # The short way across between two runs counts with the part before it, so saved places keep their number.
      i = -1
      even(segs.flat_map { |s| cut(s, s['turn'] && i >= 0 ? i : i += 1) })
    end

    # Round the corner of a winding stair a rail goes straight from post to post. It stands in from the edge, where
    # the parts have other lengths, so its heights are divided again here. See Shape.even for 'round'.
    def even(list)
      legs(list).each do |leg|
        _, way, slope = leg[0][:s]['round']
        l = leg.map { |c| c[:len] }.inject(:+)
        a, b = leg[0][:za], leg[-1][:zb]
        next if l < 1
        a, b = case way
               when 'first' then [a, a + l * slope]
               when 'last' then [b - l * slope, b]
               when 'mid' then [(a + b - l * slope) / 2, (a + b + l * slope) / 2]
               else [a, b]
               end
        slope_evenly(leg, a, b)
      end
      list
    end

    def legs(list) list.chunk_while { |a, b| a[:s]['round'] && b[:s]['round'] && a[:s]['round'][0] == b[:s]['round'][0] }.select { |l| l[0][:s]['round'] } end

    def slope_evenly(leg, a, b)
      l = leg.map { |c| c[:len] }.inject(:+)
      s = 0.0
      leg.each { |c| c[:za] = a + (b - a) * s / l; s += c[:len]; c[:zb] = a + (b - a) * s / l }
    end

    def area(pts) pts.each_index.map { |i| cross2(pts[i - 1], pts[i]) }.inject(0.0, :+) / 2 end

    def cut(s, i)
      at = lambda { |u| add(s[:o], s[:d], u) }
      mk = lambda { |u, v, za, zb, k| { p: at[u], q: at[v], za: za, zb: zb, k: k, d: s[:d], len: v - u, u: u + s['u0'].to_f, s: s, seg: i } }
      z = lambda { |u| s['a'][2] + (s['b'][2] - s['a'][2]) * u / s[:len] }
      ua = s[:ua]
      ub = s[:ub]
      return [mk[ua, ub, s['a'][2], s['b'][2], s['k'] == 'line' ? :line : %w[step tread].include?(s['k']) ? s['k'].to_sym : :flat]] unless %w[run ramp].include?(s['k'])
      out = []
      l = s[:len]
      out << mk[ua, [0, ub].min, s['z0'], s['z0'], :flat] if ua < -0.5
      a = [ua, 0.0].max
      b = [ub, l].min
      out << mk[a, b, z[a], z[b], s['k'] == 'ramp' ? :line : :run] if b - a > 0.5
      out << mk[[l, ua].max, ub, s['b'][2], s['b'][2], :flat] if ub > l + 0.5
      out
    end

    # Runs after a landing where the railing can slope up to the run on one side of the stair, but has no room for
    # it on the other, as on the inside of a corner. There both sides change height in the post, so that they match.
    # off: how far the railing is in from the edge.
    def uneven(host, off)
      return [] if host['sides'] || host['form'] == 'ramp'
      room = { 'left' => -1, 'right' => 1 }.map do |side, sign|
        list = pieces(stair_path(host, side), off * sign, false)
        list.each_cons(2).select { |_, n| n[:k] == :run && n[:s]['no'].to_i > 0 }.map { |c, n| [n[:s]['no'], c[:k] == :flat && dot(c[:d], n[:d]) > 0.999 && c[:len] >= n[:s]['g'] * 0.6] }.to_h
      end
      (room[0].keys & room[1].keys).select { |i| room[0][i] != room[1][i] }
    end

    # Whether a post on the landing covers the place where the rails change height.
    def covered?(type, sizes, seg, off)
      post = type['post']
      return false if post['shape'].empty? || !post['slopes'] || post['stand'] != 'land'
      w, l = sizes[post['shape']] || [0.0, 0.0]
      wide = type['rails'].all? { |r| r['off'].abs < 1 || r['off'].abs + (sizes[r['shape']] || [40.0])[0] / 2 <= w / 2 + 1 }
      back = [off.abs, l / 2].max
      tall = type['rails'].map { |r| (sizes[r['shape']] || [0, 40.0])[1] }.max || 0.0
      wide && back <= [w * 1.6, 120.0].max && seg['r'] * (1 - back / seg['g']) > tall + 6
    end

    # Where the next run starts one riser up, slopes the last part of the landing
    # so the rail stays in one piece. Without room for that, a short upright joins them.
    # cut: the size of the largest rail when its cuts show, to keep the corner before it level.
    # firm: runs that the rails go up to in a post.
    def ease(list, how, cut = nil, firm = [])
      return list unless how == 'auto'
      list.each_with_index.flat_map do |c, i|
        n = list[i + 1]
        jump = n ? n[:za] - c[:zb] : 0
        next [c] if n && n[:k] == :run && firm.include?(n[:s]['no'])
        next [c] unless n && jump > 1 && c[:k] == :flat && (n[:k] == :run || (n[:k] == :step && n[:s]['du'] > 0.5)) && dot(c[:d], n[:d]) > 0.999 && !n[:skip] && !c[:skip]
        g = n[:s]['g'] / (n[:s]['du'] || 1)
        lead = cut && i > 0 && !list[i - 1][:skip] ? corner_room(list[i - 1], c, (n[:za] - c[:zb]) / g, *cut) : 0.0
        m = [g, c[:len] - lead].min
        next [c] if m < g * (lead > 0 ? 0.5 : 0.6)
        ramp = c.merge(p: add(c[:q], c[:d], -m), za: c[:zb], zb: n[:za], len: m, k: :ramp, base: c[:zb])
        c[:len] - m > 1 ? [c.merge(q: ramp[:p], len: c[:len] - m), ramp] : [ramp]
      end
    end

    # The same for a line that goes down the stair: the first part of the landing slopes.
    def ease_down(list, how, cut = nil)
      return list unless how == 'auto'
      list.each_with_index.flat_map do |c, i|
        b = i.zero? ? nil : list[i - 1]
        next [c] unless b && b[:k] == :step && b[:s]['du'] < -0.5 && c[:k] == :flat && b[:zb] - c[:za] > 1 && dot(c[:d], b[:d]) > 0.999 && !b[:skip] && !c[:skip]
        g = b[:s]['g'] / -b[:s]['du']
        n = list[i + 1]
        lead = cut && n && !n[:skip] ? corner_room(c, n, (b[:zb] - c[:za]) / g, *cut) : 0.0
        m = [g, c[:len] - lead].min
        next [c] if m < g * (lead > 0 ? 0.5 : 0.6)
        ramp = c.merge(q: add(c[:p], c[:d], m), za: b[:zb], len: m, k: :ramp, base: c[:za])
        c[:len] - m > 1 ? [ramp, c.merge(p: ramp[:q], len: c[:len] - m, u: c[:u] + m)] : [ramp]
      end
    end

    def rail_size(type, sizes)
      type['rails'].map { |r| (sizes[r['shape']] || [40.0, 40.0]).first(2) }.transpose.map(&:max)
    end

    # How much level rail the cuts at a corner need, when a slope this steep starts after it. 0 without a corner.
    def corner_room(a, b, steep, wide, tall)
      turn = dot(a[:d], b[:d])
      return 0.0 if turn > Math.cos(CURVE * Math::PI / 180) || turn < -0.95
      wide / 2 * Math.sqrt((1 - turn) / (1 + turn)) + tall * Math.tan(Math.atan(steep.abs) / 2) + 2
    end

    # On the inside of a turn the level part between a flight and the corner can be shorter than the cuts in the
    # rail. The flight's rail then becomes level a little earlier, or starts a little later.
    def level_corners(list, wide, tall)
      out = list.dup
      i = 1
      while i < out.length
        a, b = out[i - 1], out[i]
        need = a[:skip] || b[:skip] || (a[:zb] - b[:za]).abs > 1 && b[:k] != :run ? 0.0 : corner_room(a, b, 0.0, wide, tall)
        if need > 0
          # Before the corner: [flight, level part].
          run = a[:k] == :run ? a : a[:k] == :flat && i > 1 && out[i - 2][:k] == :run && dot(out[i - 2][:d], a[:d]) > 0.9999 && (out[i - 2][:zb] - a[:za]).abs < 1 ? out[i - 2] : nil
          if run && !run[:skip]
            by = need + tall * Math.tan(Math.atan((run[:zb] - run[:za]) / run[:len]) / 2) - (run.equal?(a) ? 0.0 : a[:len])
            if by > 0 && by < run[:len] / 3
              k = out.index { |q| q.equal?(run) }
              t = run[:len] - by
              out[k, 1] = [run.merge(q: spot(run, t), len: t), run.merge(p: spot(run, t), za: run[:zb], len: by, k: :ramp, base: floor_at(run, run[:len] - 0.01), u: run[:u] + t)]
              i += 1
            end
          end
          # After it: the same for a flight that starts a step higher.
          z = out[i - 1][:zb]
          b = out[i]
          run = b[:k] == :run ? b : b[:k] == :flat && out[i + 1] && out[i + 1][:k] == :run && dot(out[i + 1][:d], b[:d]) > 0.9999 ? out[i + 1] : nil
          if run && !run[:skip] && run[:za] - z > 1
            by = need - (run.equal?(b) ? 0.0 : b[:len])
            if by > 0 && by < run[:len] / 3
              k = out.index { |q| q.equal?(run) }
              out[k, 1] = [run.merge(q: spot(run, by), za: z, zb: z, len: by, k: :ramp, base: floor_at(run, 0.01)), run.merge(p: spot(run, by), za: line_at(run, by), len: run[:len] - by, u: run[:u] + by)]
            end
          end
        end
        i += 1
      end
      out
    end

    # Two rails that turn a corner while one of them slopes can not be cut to the same outline, as only one of them is
    # tilted. So a sloping rail is level right at the corner, just as long as the cuts need, and slopes from there.
    # What is under it stays as it was. Where one goes up as steeply as the other goes down the cut fits already.
    def level_turns(ch, closed, type, sizes)
      wide = type['rails'].map { |r| (sizes[r['shape']] || [40.0])[0] + 2 * r['off'].abs }.max
      return ch if wide.nil?
      tall = rail_size(type, sizes)[1]
      pitched = lambda { |c| c[:len] < 0.01 ? 0.0 : (c[:zb] - c[:za]) / c[:len] }
      need = ch.map { [0.0, 0.0] }
      pairs = ch.each_index.each_cons(2).to_a
      pairs << [ch.length - 1, 0] if closed && ch.length > 2
      pairs.each do |i, j|
        a, b = ch[i], ch[j]
        next if (a[:zb] - b[:za]).abs > 1 || (pitched[a] + pitched[b]).abs < 1e-4
        need[i][1] = corner_room(a, b, pitched[a], wide, tall) if pitched[a].abs > 1e-4
        need[j][0] = corner_room(a, b, pitched[b], wide, tall) if pitched[b].abs > 1e-4
      end
      out = ch.each_with_index.flat_map do |c, i|
        from, to = need[i]
        next [c] if from + to < 0.01 || from + to > c[:len] * 0.6
        part = lambda do |x, y, za, zb|
          c.merge(p: spot(c, x), q: spot(c, y), za: za, zb: zb, len: y - x, u: c[:u] + x, s0: c[:s0] + x).merge(c[:k] == :line ? { under: [floor_at(c, x), floor_at(c, y)] } : {})
        end
        far = c[:len] - to
        list = [from > 0 && part[0.0, from, c[:za], c[:za]], part[from, far, c[:za], c[:zb]], to > 0 && part[far, c[:len], c[:zb], c[:zb]]].select { |x| x }
        list[1..-1].each { |x| x.delete(:post) }
        list
      end
      # What is left between two corners of a winding stair is one straight slope again.
      flat = lambda { |c| (c[:zb] - c[:za]).abs < 0.01 }
      legs(out).each do |leg|
        leg = leg.drop_while(&flat).reverse.drop_while(&flat).reverse
        slope_evenly(leg, leg[0][:za], leg[-1][:zb]) if leg.length > 1
      end
      out
    end

    # Height of the surface under a point t along a piece.
    def floor_at(c, t)
      case c[:k]
      when :flat then c[:za]
      when :tread then c[:s]['floor']
      when :ramp then c[:base]
      when :line then (c[:under] || [c[:za], c[:zb]]).reduce { |a, b| a + (b - a) * t / c[:len] }
      else
        s = c[:s]
        # A line that crosses a run at an angle passes over its steps more slowly, or down them.
        u = c[:k] == :step ? s['u0'] + (c[:u] - s['u0'] + t) * s['du'] : c[:u] + t
        k = [[(u / s['g'] + 1e-6).floor, 0].max, s['n'] - 2].min
        s['z0'] + (k + 1) * s['r']
      end
    end

    def line_at(c, t) c[:za] + (c[:zb] - c[:za]) * t / c[:len] end
    def spot(c, t) add(c[:p], c[:d], t) end

    # ---------- layout ----------

    # spec: 'segs', 'closed', 'side' (which way the offset goes), 'skip' (parts left out)
    # sizes: { shape name => [width, height, outline around its top centre] }
    # more: 'ends' => { 'a' => end, 'b' => end } to trim or extend, where an end is { 'by' => mm } or
    # { 'plane' => [point, way it faces] }, and 'cuts' => [[part of the path, share of it], ...],
    # 'joins' => [part, ...] for the cuts and joints in the rails, 'lift' => mm to raise it all
    # and 'aside' => mm to move it further in from its line. 'over' => { 'a' => mm, 'b' => mm } is how far
    # the top rail of this one railing goes past its start and end, instead of what the type says. 'posts' =>
    # { 'a' => true or false, 'b' => ..., 'c' => ... } is whether it has a post there, and at its corners and landings.
    def layout(segs, closed, sign, type, sizes, skip = [], more = {})
      own = more['posts'] || {}
      if own.key?('c') && own['c'] != turns?(type)
        type = type.merge('post' => type['post'].merge('corners' => own['c'], 'slopes' => own['c'] && type['post']['slopes']))
      end
      # A path laid over a stair by Trace has its offset already.
      off = segs.any? { |s| s['laid'] } ? 0.0 : (type['offset'] + more['aside'].to_f) * sign
      segs = lift(segs, more['lift'].to_f + type['lift'].to_f)
      list = pieces(segs, off, closed)
      raise 'The path is too short for this railing.' if list.empty?
      pins = closed ? nil : pins(segs, sign, type, sizes, skip, more)
      marks = { cuts: spots(list, more['cuts']), joins: (more['joins'] || []).map { |i| c = list.find { |x| x[:seg] == i }; c && c[:p] }.compact }
      ends = closed ? {} : (more['ends'] || {})
      list = shorten(list, ends, type)
      # What was added by a length is in the line now, so the rails need not go on any further.
      reached = ends.map { |q, e| [q, e['by'] ? e.merge('by' => [e['by'], 0].min) : e] }.to_h
      list.each { |c| c[:skip] = true if skip.include?(c[:seg]) || c[:s]['skip'] }
      # Without posts at the corners the cuts in the rails show, so they get a short level part there.
      cut = type['post']['corners'] && !type['post']['shape'].empty? || closed ? nil : rail_size(type, sizes)
      inset = (type['offset'] + more['aside'].to_f).abs
      firm = (more['firm'] || []).select { |i| (c = list.find { |x| x[:k] == :run && x[:s]['no'] == i }) && covered?(type, sizes, c[:s], inset) }
      list = ease_down(ease(list, type['join'], cut, firm), type['join'], cut)
      list = level_corners(list, *cut) if cut
      closed &&= list.none? { |c| c[:skip] }
      chains = chain(list, closed)
      out = { 'back' => inset, 'rails' => [], 'drops' => [], 'posts' => [], 'bars' => [], 'panels' => [], 'gap' => 0.0, 'length' => 0.0, 'list' => list, 'tight' => 0 }
      raise 'Every part of this railing has been removed. Restore at least one.' if chains.empty?
      # Posts first, as rails can end in them.
      free = clear_of_stair?(segs, type, sizes, more)
      later = []
      posted = [['a', 'first'], ['b', 'last']].map { |q, k| own.key?(q) ? own[q] : type['post'].fetch(k, type['post']['ends']) }
      over = more['over'] || {}
      past = [over['a'] || type['ext'], over['b'] || type['ext_end'] || type['ext']].map(&:to_f)
      tips = closed ? {} : tips(type, more, past, posted, ends, sizes)
      %w[a b].each_with_index { |q, i| past[i] = [past[i], tips[q][:least]].max if tips[q] }
      before = chains
      chains = chains.each_with_index.map { |ch, i| stand(out, ch, closed, type, sizes, free, [i.zero? && ends['a'], i == chains.length - 1 && ends['b']], later,
                                                       [i.zero? ? posted[0] : posted.any?, i == chains.length - 1 ? posted[1] : posted.any?],
                                                       [i.zero? && !ends['a'] ? past[0] : 0.0, i == chains.length - 1 && !ends['b'] ? past[1] : 0.0], pins) }
      swap = before.zip(chains).map { |a, b| [a[0].object_id, b] }.to_h
      inner = before.flat_map { |a| a.drop(1) }.map { |c| [c.object_id, true] }.to_h
      out['list'] = list.reject { |c| inner[c.object_id] }.flat_map { |c| swap[c.object_id] || [c] }
      type['rails'].each_with_index do |r, i|
        r['n'].times do |k|
          # Only the highest one turns down. One of the same kind under it would be in the way, so it stops at the post.
          high = k == r['n'] - 1
          rail(out, chains, closed, past.each_with_index.map { |v, q| high || !tips[%w[a b][q]] ? v : 0.0 }, r, i, r['h'] + k * r['step'], sign, (sizes[r['shape']] || [40.0, 40.0]), reached, i.zero? && high ? tips : {})
        end
      end
      out['rails'] = out['rails'].flat_map { |l| divide(l, marks, type['corner'], (sizes[type['rails'][l['rail']]['shape']] || [40.0, 40.0])[0] / 2) }
      out['posts'].partition { |v| !v['mid'] }.each do |some|
        next if some.empty?
        out['rails'] = out['rails'].flat_map { |l| part_in_posts(l, some, post_size(type, sizes, some[0]['mid']), sizes[type['rails'][l['rail']]['shape']]) }
      end
      later.each(&:call)
      # With a rail almost on the floor there is no room for a post under it.
      out['posts'].reject! do |v|
        half = (post_size(type, sizes, v['mid']) || [40.0, 40.0])[1] / 2
        v['z1'] - v['z0'] - [v['m0'], v['m1']].map { |m| (m.is_a?(Array) ? m[1] : m.to_f).abs * half }.inject(:+) < 1
      end
      out['brackets'] = brackets(chains, type, sizes, inset, (type['offset'] + more['aside'].to_f) * sign > 0 ? -1 : 1, pins)
      (out['pins'] || {})['brackets'] = out['brackets'].map { |v| [v['p'].first(2), v['line']] }
      out['rails'] = out['rails'].flat_map { |l| smoothed(l, sizes[type['rails'][l['rail']]['shape']] || [40.0, 40.0]) }
      n = out['posts'].length + out['bars'].length + out['panels'].length + out['brackets'].length
      raise "This railing would need #{n} pieces. Use a wider spacing or a shorter path." if n > MAX_PARTS
      out
    end

    # The brackets of before that are still on this stretch, and new ones in a part that was added.
    def fixed(ch, pins, long, space)
      ch.inject(0.0) { |s, c| c[:s0] = s; s + c[:len] }
      out = pins['brackets'].map { |p, z| along(ch, p, z) }.compact.sort
      added(ch, pins, long).each do |from, to|
        way = to > from ? 1 : -1
        x = (out.min_by { |v| (v - from).abs } || from) + way * space
        while (to - x) * way > 0
          out << x if (x - from) * way > 0
          x += way * space
        end
      end
      out.sort
    end

    BRACKET = 20.0 # a rail nearer to the wall than this has no room for brackets

    # The brackets under the top rail, evenly spread: { 'p' => under the rail, 'd' => along it, 'to' => towards the wall }
    def brackets(chains, type, sizes, far, side, pins = nil)
      return [] unless type['wall']['fix'] && far >= BRACKET
      top = type['rails'].max_by { |r| r['h'] + (r['n'] - 1) * r['step'] }
      return [] unless top
      _, tall = sizes[top['shape']] || [40.0, 40.0]
      h = top['h'] + (top['n'] - 1) * top['step']
      space = [type['wall']['max'], 200.0].max
      chains.flat_map do |ch|
        long = ch.map { |c| c[:len] }.inject(0.0, :+)
        from = [250.0, long / 4].min
        n = [((long - 2 * from) / space - 0.001).ceil, 1].max
        spots = (0..n).map { |i| from + (long - 2 * from) * i / n }
        spots = fixed(ch, pins, long, space) if pins
        spots.map do |t|
          c = ch.find { |x| t <= x[:len] + 1e-6 || (t -= x[:len]) && false } || ch.last
          t = [t, c[:len]].min
          k = c[:len] < 1e-6 ? 0.0 : (c[:zb] - c[:za]) / c[:len]
          l = left(c[:d])
          { 'p' => spot(c, t) + [line_at(c, t) + h - tall * Math.sqrt(1 + k * k)], 'd' => c[:d], 'to' => [l[0] * side, l[1] * side], 'far' => far, 'line' => line_at(c, t) }
        end
      end
    end

    # How each end of the handrail goes down: { 'a' => { way:, down:, least: } }. least: how far past the post it has
    # to go for that. Without a post there is nothing to go back to, so it only turns down.
    def tips(type, more, past, posted, ends, sizes)
      _, tall = sizes[(type['rails'][0] || {})['shape']] || [40.0, 40.0]
      post = type['post']['shape'].empty? ? 0.0 : (sizes[type['post']['shape']] || [40.0, 40.0])[1]
      %w[a b].each_with_index.map do |q, i|
        way = (more['tip'] || {})[q] || type["tip_#{q}"]
        next if way == 'straight' || past[i] < 0.01 || ends[q]
        way = 'down' if post.zero? || !posted[i]
        [q, { way: way, down: [type['tip_down'], tall * 2 + 20].max, least: post / 2 + tall * 2 + 10 }]
      end.compact.to_h
    end

    # The pieces of a handrail end that turns down: an upright one, and one back to the post. The top line of the rail
    # is on the outside of both bends, so on the way back the rail is upside down ('roll'), or a handrail that is not
    # the same above and below would not fit at the lower bend. e: the end of the rail, d: the way it goes there, home: the place of the post.
    def turn_down(out, e, d, home, tip, index, off, tall)
      low = add(e, [0.0, 0.0, -1.0], tip[:down])
      back = tip[:way] == 'post'
      out['drops'] << { 'rail' => index, 'p' => plan(e), 'z0' => low[2], 'z1' => e[2], 'd' => d, 'off' => off, 'pts' => [e, low], 'way' => d,
                        'n0' => unit([d[0], d[1], -1.0]), 'n1' => back ? unit([-d[0], -d[1], -1.0]) : nil, 'closed' => false }
      out['length'] += tip[:down]
      return unless back
      # A post that was moved to stand on the step is not right at the end of the line. The rail goes to its middle.
      post = out['posts'].map { |v| v['p'] }.min_by { |v| len(sub(v, home)) }
      home = add(home, d, dot(sub(post, home), d)) if post && len(sub(post, home)) < 200
      to = home + [low[2]]
      long = len(sub(to, low))
      out['drops'] << { 'rail' => index, 'p' => home, 'z0' => 0.0, 'z1' => long, 'd' => [-d[0], -d[1]], 'off' => off, 'pts' => [low, to], 'roll' => d,
                        'n0' => unit([-d[0], -d[1], -1.0]), 'n1' => nil, 'closed' => false }
      out['length'] += long
    end

    # Whether a type has posts at corners or at landings, which often stand at the same place.
    def turns?(type) type['post']['corners'] || type['post']['slopes'] ? true : false end

    def lift(segs, by)
      return segs if by.abs < 0.001
      up = lambda { |p| [p[0], p[1], p[2] + by] }
      segs.map { |s| s.merge('a' => up[s['a']], 'b' => up[s['b']]).merge(s['z0'] ? { 'z0' => s['z0'] + by } : {}).merge(s['floor'] ? { 'floor' => s['floor'] + by } : {}) }
    end

    # Cuts given as [part of the path, share of its length], as points in plan.
    def spots(list, cuts)
      (cuts || []).map do |i, f|
        c = list.find { |x| x[:seg] == i }
        next unless c
        s = c[:s]
        u = s[:ua] + (s[:ub] - s[:ua]) * f
        add(s[:o], s[:d], u)
      end.compact
    end

    # Takes off what a trim leaves out, so that posts, balusters and panels end there too.
    # A railing on a drawn line that is taken on to a face goes there as a whole. On a stair, or by a typed
    # length, only the rails go on, as there may be no floor there.
    def shorten(list, ends, type)
      top = type['rails'].map { |r| r['h'] }.max || 900.0
      list = list.map(&:dup)
      %w[a b].each do |q|
        e = ends[q]
        next unless e
        loop do
          c = q == 'b' ? list[-1] : list[0]
          raise 'Nothing would be left of this railing.' if c.nil?
          t = reach(c, q, e, top)
          if q == 'b' ? t > c[:len] : t < 0
            if c[:s]['k'] == 'line'
              q == 'b' ? c.merge!(q: spot(c, t), zb: line_at(c, t), len: t) : c.merge!(p: spot(c, t), za: line_at(c, t), len: c[:len] - t, u: c[:u] + t)
            elsif (q == 'b' ? t - c[:len] : -t) > 1 then q == 'b' ? list.push(go_on(c, q, t)) : list.unshift(go_on(c, q, t))
            end
            break
          end
          if q == 'b'
            break if t >= c[:len] - 0.01
            if t > 1
              c.merge!(q: spot(c, t), zb: line_at(c, t), len: t)
              break
            end
            e = { 'by' => e['by'] + c[:len] } if e['by']
            list.pop
          else
            break if t <= 0.01
            if c[:len] - t > 1
              c.merge!(p: spot(c, t), za: line_at(c, t), len: c[:len] - t, u: c[:u] + t)
              break
            end
            e = { 'by' => e['by'] + c[:len] } if e['by']
            list.shift
          end
        end
      end
      list
    end

    # Past the end of a stair a railing goes on as a line of its own, the way it went. Under it is the floor at that end.
    def go_on(c, q, t)
      at = q == 'b' ? c[:len] : t
      long = q == 'b' ? t - c[:len] : -t
      m = c[:len] < 0.01 ? 0.0 : (c[:zb] - c[:za]) / c[:len]
      p = add(c[:p], c[:d], at)
      za = c[:za] + m * at
      low = q == 'b' ? c[:zb] : c[:k] == :run ? c[:s]['z0'] : floor_at(c, 0.01)
      { p: p, q: add(p, c[:d], long), za: za, zb: za + m * long, under: [low, low], k: :line, d: c[:d], len: long, u: 0.0, seg: nil,
        s: { 'k' => 'line', 'added' => true }.merge(c[:s]['laid'] ? { 'laid' => c[:s]['laid'] } : {}) }
    end

    # How far along a piece its end comes, counted from its start.
    def reach(c, q, e, top)
      return q == 'b' ? c[:len] + e['by'] : -e['by'] if e['by']
      return q == 'b' ? c[:len] : 0.0 unless e['plane']
      p, n = e['plane']
      m = c[:len] < 0.01 ? 0.0 : (c[:zb] - c[:za]) / c[:len]
      k = n[0] * c[:d][0] + n[1] * c[:d][1] + n[2] * m
      raise 'That face runs along the railing, so it can not end there.' if k.abs < 0.1 * Math.sqrt(1 + m * m)
      dot(n, sub(p, c[:p] + [c[:za] + top])) / k
    end

    # Where the posts and balusters are without the trims: trimming or making it longer leaves them there. nil when
    # nothing is trimmed, or when they should move with the end ('posts_move').
    def pins(segs, sign, type, sizes, skip, more)
      return if (more['ends'] || {}).empty? || more['posts_move']
      layout(segs, false, sign, type, sizes, skip, more.reject { |k, _| k == 'ends' })['pins']
    rescue RuntimeError
      nil
    end

    # How far along these pieces a place is, or nil when it is not on them. z: the height of the line there, as a
    # spiral passes the same place more than once.
    def along(ch, p, z)
      ch.each do |c|
        v = sub(p, c[:p])
        t = dot(v, c[:d])
        next if t < -0.5 || t > c[:len] + 0.5 || dot(v, left(c[:d])).abs > 1
        t = [[t, 0.0].max, c[:len]].min
        return c[:s0] + t if (line_at(c, t) - z).abs < 100
      end
      nil
    end

    # The parts of this stretch that were not there before: [where the old end was, the new end].
    def added(ch, pins, total)
      a, b = pins['tips'].map { |p, z| along(ch, p, z) }.values_at(0, -1)
      [[a, 0.0], [b, total]].select { |from, to| from && (to - from).abs > 1 }
    end

    # The posts of before that are still on this stretch. A part that was added gets one each time the distance
    # between posts is reached, counted from the last one, so making it longer again does not move them.
    def pinned(ch, pins, post, total, find)
      kept = pins['posts'].map { |q| (x = along(ch, q[:p], q[:z])) && [x, q[:rank], q[:top], q[:floor], q[:kind], nil, x] }.compact.sort_by(&:first)
      return kept unless post['max'] > 0 && !post['shape'].empty?
      added(ch, pins, total).each do |from, to|
        near = kept.map(&:first).min_by { |x| (x - from).abs }
        way = to > from ? 1 : -1
        x = (near || from) + way * post['max']
        while (to - x) * way > 0
          if (x - from) * way > 0
            c = find[x]
            kept << [x, 1, line_at(c, x - c[:s0]), floor_at(c, x - c[:s0]), :max, nil, x]
          end
          x += way * post['max']
        end
      end
      kept.sort_by(&:first)
    end

    # Cuts one rail at its corners and wherever the user asked, each cut on the mitre.
    def divide(l, marks, corner, half)
      pts = l['pts']
      n = pts.length
      cl = l['closed']
      same = lambda { |p, q| len(sub(plan(p), q)) < 1 }
      # Asked-for cuts inside a straight part become points of their own.
      marks[:cuts].each do |c|
        next if pts.any? { |p| same.call(p, c) }
        i = (0...(cl ? n : n - 1)).find do |k|
          a, b = plan(pts[k]), plan(pts[(k + 1) % n])
          v = sub(b, a)
          t = dot(sub(c, a), v) / [dot(v, v), 1e-9].max
          t > 0 && t < 1 && len(sub(add(a, v, t), c)) < 1
        end
        next unless i
        a, b = pts[i], pts[(i + 1) % n]
        t = len(sub(c, plan(a))) / len(sub(plan(b), plan(a)))
        pts = pts[0..i] + [add(a, sub(b, a), t)] + pts[i + 1..-1]
        n += 1
      end
      way = lambda { |i| unit(sub(pts[(i + 1) % n], pts[i])) }
      cut_at = (0...n).select do |i|
        next false if !cl && (i.zero? || i == n - 1)
        next true if marks[:cuts].any? { |c| same.call(pts[i], c) }
        next false if corner == 'one' || marks[:joins].any? { |c| same.call(pts[i], c) }
        dot(unit(plan(way[i - 1])), unit(plan(way[i]))) < Math.cos(CURVE * Math::PI / 180)
      end
      return [l.merge('pts' => pts)] if cut_at.empty?
      order = cl ? cut_at + [cut_at[0] + n] : [0] + cut_at + [n - 1]
      # A square end moves along its rail. Where that rail is too short for it, the corner stays a mitre.
      room = lambda do |i|
        next false unless corner == 'square'
        back, on = square_shift(way[(i - 1) % n], way[i % n], l['off'], half)
        next false unless back
        [[(i - 1) % n, -back], [i % n, on]].all? { |k, less| less < len(sub(pts[(k + 1) % n], pts[k])) / ([k, (k + 1) % n].all? { |q| cut_at.include?(q) } ? 2 : 1) - 1 }
      end
      order.each_cons(2).map do |i, j|
        run = (i..j).map { |k| pts[k % n] }
        x = l.merge('pts' => run, 'closed' => false)
        x['n0'] = meeting(way[(i - 1) % n], way[i % n]) if cl || i > 0
        x['n1'] = meeting(way[(j - 1) % n], way[j % n]) if cl || j < n - 1
        square(x, 0, way[(i - 1) % n], way[i % n], l['off'], half) if (cl || i > 0) && room[i]
        square(x, -1, way[(j - 1) % n], way[j % n], l['off'], half) if (cl || j < n - 1) && room[j]
        x
      end
    end

    # The way a cut between two directions faces.
    def meeting(a, b)
      m = add(a, b)
      len(m) < 0.4 ? nil : m
    end

    # At a level right angle the first rail runs over the end of the next one. => how far the end of the first and the
    # start of the next move along, or nil where it is no such corner.
    def square_shift(a, b, off, half)
      return if a[2].abs > 1e-4 || b[2].abs > 1e-4 || dot(a, b).abs > 0.02
      right = lambda { |d| [d[1], -d[0], 0.0] }
      band = [off - half, off + half]
      [band.map { |u| u * dot(right[b], a) }.max, band.map { |u| u * dot(right[a], b) }.max]
    end

    def square(x, k, a, b, off, half)
      back, on = square_shift(a, b, off, half)
      if k.zero?
        x['pts'] = [add(x['pts'][0], b, on)] + x['pts'][1..-1]
        x['n0'] = b
      else
        x['pts'] = x['pts'][0..-2] + [add(x['pts'][-1], a, back)]
        x['n1'] = a
      end
    end

    def chain(list, _closed)
      list.each_with_object([[]]) { |c, a| c[:skip] ? a << [] : a[-1] << c }.reject(&:empty?)
    end

    # Splits a rail wherever one straight extrusion cannot turn cleanly into the next.
    def rail(out, chains, closed, past, r, index, h, sign, size, ends = {}, tips = {})
      wide_, tall = size
      chains.each_with_index do |ch, nth|
        first = nth.zero? ? ends['a'] : nil
        final = nth == chains.length - 1 ? ends['b'] : nil
        lines = []
        cur = []
        up = lambda { |p, z| p + [z + h] }
        ch.each_with_index do |c, i|
          prev = i.zero? ? nil : ch[i - 1]
          if prev
            jump = c[:za] - prev[:zb]
            turn = dot(prev[:d], c[:d]) < 0.9999
            sloped = (prev[:zb] - prev[:za]).abs > 0.5 || (c[:zb] - c[:za]).abs > 0.5
            if jump.abs > 1
              lines << { 'pts' => cur } unless lines[-1] && lines[-1]['pts'].equal?(cur)
              if (post = c[:post])
                # Both rails end in the post. One that lies on top of it goes on to its far side.
                a = unit(sub(cur[-1], cur[-2]))
                b = unit(sub(up[c[:q], c[:zb]], up[c[:p], c[:za]]))
                # One that is wider than the post stops at its face.
                wide = wide_ > post[:w] + 2
                on, back = [[cur[-1][2], :on], [c[:za] + h, :back]].map do |z, k|
                  z > post[:top] ? [post[k], 0.0].max : wide ? [post[k] - post[:l] + 1, 0.0].min : 0.0
                end
                cur[-1] = add(cur[-1], a, on / len(plan(a))) if on > 0 || len(plan(sub(cur[-1], cur[-2]))) > tall - on
                cur = []
                cur << add(up[c[:p], c[:za]], b, -back / len(plan(b))) if back > 0 || c[:len] > tall - back
              else
                j = joint(cur, c, h, size, lines[-1]['n0'])
                out['drops'] << { 'rail' => index, 'p' => c[:p], 'z0' => [prev[:zb], c[:za]].min + h, 'z1' => [prev[:zb], c[:za]].max + h, 'd' => c[:d], 'off' => r['off'] * sign }.merge(j)
                lines[-1]['n1'] = j['n0'] if j['n0']
                cur = []
                lines << { 'n0' => j['n1'] } if j['n1']
              end
            elsif turn && (sloped ? dot(prev[:d], c[:d]) < Math.cos(CURVE * Math::PI / 180) : dot(prev[:d], c[:d]) < -0.9)
              a = unit(sub(cur[-1], cur[-2]))
              b = unit(sub(up[c[:q], c[:zb]], up[c[:p], c[:za]]))
              m = add(a, b)
              m = nil if len(m) < 0.4
              lines[-1] && lines[-1]['pts'].equal?(cur) ? lines[-1]['n1'] = m : lines << { 'pts' => cur, 'n1' => m }
              cur = []
              lines << { 'n0' => m }
            end
          end
          cur << up[c[:p], c[:za]] if cur.empty?
          cur << up[c[:q], c[:zb]]
          if lines[-1] && !lines[-1]['pts'] then lines[-1]['pts'] = cur end
        end
        lines << { 'pts' => cur } unless lines.any? { |l| l['pts'].equal?(cur) }
        lines = lines.reject { |l| l['pts'].length < 2 }
        whole = closed && lines.length == 1
        [[0, ch[0][:cap_a]], [-1, ch[-1][:cap_b]]].each do |k, cap|
          pts = lines[k]['pts']
          next if cap.nil? || pts.length < 2 || pts[k][2] <= cap[0] + 0.01
          v = sub(pts[k], pts[k.zero? ? 1 : -2])
          pts[k] = add(pts[k], v, cap[1] / len(plan(v)))
        end
        if index.zero? && past.max > 0 && !closed
          a = lines[0]['pts']
          b = lines[-1]['pts']
          a.unshift(add(plan(a[0]), ch[0][:d], -past[0]) + [a[0][2]]) unless first || nth > 0 || past[0] < 0.01
          b.push(add(plan(b[-1]), ch[-1][:d], past[1]) + [b[-1][2]]) unless final || nth < chains.length - 1 || past[1] < 0.01
          [['a', 0, a, 'n0', first || nth > 0], ['b', -1, b, 'n1', final || nth < chains.length - 1]].each do |q, k, l, n, held|
            next if held || tips[q].nil?
            d = k.zero? ? ch[0][:d].map(&:-@) : ch[-1][:d]
            turn_down(out, l[k], d, plan(l[k.zero? ? 1 : -2]), tips[q], index, r['off'] * sign * (k.zero? ? -1 : 1), tall)
            lines[k][n] = unit([d[0], d[1], -1.0])
          end
        end
        stop(lines[0], 0, first) if first && lines.any?
        stop(lines[-1], -1, final) if final && lines.any?
        laid = ch.any? { |c| c[:s]['laid'] }
        lines.each do |l|
          pts = straight(l['pts'])
          pts = smooth(pts) if laid
          next if pts.length < 2
          pts.pop if whole && len(sub(pts[0], pts[-1])) < 1
          out['length'] += (whole ? pts + [pts[0]] : pts).each_cons(2).map { |a, b| len(sub(b, a)) }.inject(0, :+)
          out['rails'] << { 'rail' => index, 'pts' => pts, 'closed' => whole, 'n0' => l['n0'], 'n1' => l['n1'], 'off' => r['off'] * sign }
        end
      end
    end

    # The upright piece between two rail heights has the profile of the rail and turns with it: up, and level
    # or sloped again, cut to fit at both bends. Where there is no room to turn it stands
    # between them with square ends.
    # n0: how the rail before it is cut at its other end.
    def joint(cur, c, h, size, n0 = nil)
      wide, tall = size
      foot = cur[-1]
      head = c[:p] + [c[:za] + h]
      rise = head[2] - foot[2]
      a = sub(foot, cur[-2])
      b = sub(c[:q] + [c[:zb] + h], head)
      down = [[foot[2], head[2]].min - tall, [foot[2], head[2]].max]
      mid = add(c[:p], unit(plan(b)), -tall / 2)
      plain = { 'pts' => down.map { |z| mid + [z] }, 'way' => unit(plan(b)), 'n0' => nil, 'n1' => nil, 'closed' => false }
      a, b = unit(a), unit(b)
      way = unit(plan(a))
      v = [0.0, 0.0, rise <=> 0]
      straight = dot(way, unit(plan(b))) > 0.9999
      line = { 'pts' => [foot, head], 'way' => way, 'n0' => unit(add(a, v)), 'n1' => straight ? unit(add(v, b)) : nil, 'closed' => false }
      # The inside of both bends has to leave something of the upright.
      # So do the rails on both sides, each with the cut at its other end.
      last = cur.last(3)
      before = { 'pts' => last, 'n0' => last.length < 3 && cur.length < 3 ? n0 : nil, 'n1' => line['n0'], 'closed' => false }
      after = { 'pts' => [head, add(head, b, [len(sub(c[:q] + [c[:zb] + h], head)) - wide / 2, 1].max)], 'n0' => line['n1'], 'n1' => nil, 'closed' => false }
      [line, before, after].all? { |l| whole?(l, wide, tall) } ? line : plain
    end

    # True when something is left of the last part of a line on every side, between the cuts at its ends.
    def whole?(line, wide, tall)
      box = [[-wide / 2, 0.0], [wide / 2, 0.0], [wide / 2, -tall], [-wide / 2, -tall]]
      d = unit(sub(line['pts'][-1], line['pts'][-2]))
      rings(line.merge('off' => 0.0, 'whole' => true), box).last(2).reduce { |a, b| a.zip(b).all? { |p, q| dot(sub(q, p), d) > 1 } }
    end

    # Ends a rail on a plane, or makes it longer. What is trimmed off the path is gone already.
    def stop(l, k, e)
      pts = l['pts']
      return if pts.length < 2
      p, inner = k.zero? ? [pts[0], pts[1]] : [pts[-1], pts[-2]]
      d = unit(sub(p, inner))
      if e['by']
        q = add(p, d, [e['by'], 0].max)
      elsif e['plane']
        n = e['plane'][1]
        m = dot(n, d)
        raise 'That face runs along the railing, so it can not end there.' if m.abs < 0.1
        q = add(p, d, dot(n, sub(e['plane'][0], p)) / m)
        raise 'Nothing would be left of the last rail piece.' if dot(sub(q, inner), d) < 1
        l[k.zero? ? 'n0' : 'n1'] = n
      else return
      end
      l['pts'] = k.zero? ? [q] + pts[1..-1] : pts[0..-2] + [q]
    end

    # Drops repeated points and points on a straight line.
    def straight(pts)
      out = pts.each_with_object([]) { |p, o| o << p if o.empty? || len(sub(p, o[-1])) > 0.5 }
      i = 1
      while i < out.length - 1
        if dot(unit(sub(out[i], out[i - 1])), unit(sub(out[i + 1], out[i]))) > 0.9999999 then out.delete_at(i)
        else i += 1
        end
      end
      out
    end

    # A path of the user's own can bend just before a step or landing starts. A bend that close to
    # another one would fold the rail, so it is taken out when the rail hardly moves for it.
    def smooth(pts)
      # Beside a corner in plan the rail has to stay level, or its sides would twist.
      bend = lambda { |k| k > 0 && k < pts.length - 1 && dot(unit(sub(plan(pts[k]), plan(pts[k - 1]))), unit(sub(plan(pts[k + 1]), plan(pts[k])))) < 0.99999 }
      i = 1
      while i < pts.length - 1
        a, p, b = pts[i - 1], pts[i], pts[i + 1]
        v = sub(b, a)
        t = dot(sub(p, a), v) / [dot(v, v), 1e-9].max
        close = [len(sub(p, a)), len(sub(b, p))].min < 60
        if close && [i - 1, i, i + 1].none?(&bend) && len(sub(p, add(a, v, t))) < 15 then pts.delete_at(i)
        else i += 1
        end
      end
      pts
    end

    # A railing fixed to the outside of a stair has nothing under it to run into.
    def clear_of_stair?(segs, type, sizes, more)
      w = [false, true].map { |m| (post_size(type, sizes, m) || [0.0, 0.0])[0] }.max
      segs.none? { |s| s['laid'] } && type['offset'] + more['aside'].to_f <= -w / 2
    end

    # How much further in the railing has to go for its posts, and balusters on the floor, to stand clear of
    # a stringer beside the steps and of the steps round a corner. 0 when they fit. host: the stair's record.
    def short_of_room(layout, host, side, type, sizes, more)
      return 0.0 if type['post']['stand'] == 'edge'
      half = [type['post']['shape'], type['post']['mid_shape'], *(type['bal']['mode'] != 'none' && type['bal']['on'] == 'floor' ? type['bal']['parts'].map { |p| p['shape'] } : [])]
             .map { |n| sizes[n] ? sizes[n].first(2).max / 2 : 0.0 }.max
      at = type['offset'] + more['aside'].to_f
      wall = ((host || {})['beside'] || [0.0, 0.0])[side == 'left' ? 0 : 1].to_f
      return 0.0 if half.zero? || at <= -half || (wall.zero? && layout['tight'].zero?)
      [(wall + half - at).ceil, 0].max.to_f
    end

    # Where the floor along a stretch steps up or down, and where a slope begins: what stands there has to
    # keep to one side. A stretch on a stair also ends at such a place. Lines in the open have none.
    def edges(ch)
      hosted = lambda { |c| c[:s]['k'] != 'line' }
      out = []
      ch.each_with_index do |c, i|
        prev = i.zero? ? nil : ch[i - 1]
        if prev.nil? then out << 0.0 if hosted[c]
        elsif hosted[c] && ((floor_at(prev, prev[:len]) - floor_at(c, 0.0)).abs > 0.5 || (prev[:k] == :line) != (c[:k] == :line)) then out << c[:s0]
        end
        next unless %i[run step].include?(c[:k])
        s = c[:s]
        du = c[:k] == :step ? s['du'] : 1.0
        next if du.abs < 1e-6
        from = c[:k] == :step ? s['u0'] - c[:u] : -c[:u]
        base = c[:k] == :step ? s['u0'] : 0.0
        (1..s['n'] - 2).each do |k|
          t = from + (k * s['g'] - base) / du
          out << c[:s0] + t if t > 0.01 && t < c[:len] - 0.01
        end
      end
      last = ch[-1]
      out << last[:s0] + last[:len] if hosted[last]
      out.sort.each_with_object([]) { |x, o| o << x if o.empty? || x - o[-1] > 0.5 }
    end

    # On a curve the front of a step is not square to the railing. How much room that takes for this width.
    def skew(ch, w)
      least = Math.cos(CURVE * Math::PI / 180)
      turns = ch.each_cons(2).map { |a, b| dot(a[:d], b[:d]) }.select { |v| v < 0.99999 && v > least }
      turns.empty? ? 0.0 : w / 2 * Math.tan(Math.acos(turns.min))
    end

    # The nearest place to x where something this wide stands on one surface only. Nil when there is none
    # nearby. better: gives the surface to choose, by its height, when two are equally near.
    def clear(ch, brim, x, half, better = nil)
      return x if brim.none? { |e| (e - x).abs < half - 0.01 }
      ends = [-Float::INFINITY] + brim + [Float::INFINITY]
      first, last = 0.0, ch[-1][:s0] + ch[-1][:len]
      spots = ends.each_cons(2).map do |a, b|
        next if b - a < half * 2 - 0.01 || b < first + 0.01 || a > last - 0.01
        y = [[x, a + half].max, b - half].min
        [y, (y - x).abs] if (y - x).abs < half * 2 + 0.01
      end.compact
      return if spots.empty?
      near = spots.map(&:last).min
      spots = spots.select { |q| q[1] < near + (better ? half * 0.5 + 0.01 : 0.01) }
      (better ? spots.min_by { |y, _| better[y] } : spots.first)[0]
    end

    # The highest and lowest floor under something this wide.
    def under(ch, x, half)
      ch.select { |c| c[:s0] < x + half - 0.01 && c[:s0] + c[:len] > x - half + 0.01 }.flat_map do |c|
        t0, t1 = [x - half - c[:s0] + 0.01, 0.0].max, [x + half - c[:s0] - 0.01, c[:len]].min
        [t0, (t0 + t1) / 2, t1].map { |t| floor_at(c, [[t, 0.0].max, c[:len]].min) }
      end.minmax
    end

    # Posts, balusters and infill along one unbroken stretch.
    # free: beside the stair, not on it. held: ends the user trimmed or made longer.
    def stand(out, ch, closed, type, sizes, free = false, held = [], later = [], posted = nil, past = [0.0, 0.0], pins = nil)
      post = type['post']
      size = lambda { |s| (sizes[s] || [40.0, 40.0]).first(2).max }
      ps = post['shape'].empty? ? 0.0 : size[post['shape']]
      two = mids?(type)
      wide = lambda { |q| two && q[1] == 1 ? size[post['mid_shape']] : ps }
      s = 0.0
      ch.each do |c|
        c[:s0] = s
        s += c[:len]
      end
      total = s
      find = lambda { |x| ch.find { |c| x <= c[:s0] + c[:len] + 1e-6 } || ch[-1] }
      brim = free ? [] : edges(ch)
      move = !free && post['stand'] != 'edge'
      marks = [] # [distance, rank, line height, floor]
      ch.each_with_index do |c, i|
        prev = i.zero? ? (closed ? ch[-1] : nil) : ch[i - 1]
        fl = floor_at(c, 0.01)
        if prev.nil? then marks << [c[:s0], 3, c[:za], c[:k] == :run ? c[:s]['z0'] + (((c[:u]) / c[:s]['g']).floor) * c[:s]['r'] : fl, :first]
        else
          low = [fl, floor_at(prev, prev[:len] - 0.01)].min
          hi = [prev[:zb], c[:za]].max
          if dot(prev[:d], c[:d]) < (c[:s]['shape'] ? 0.9 : 0.94) then marks << [c[:s0], 4, hi, low, :corners]
          elsif %i[run line step tread].include?(prev[:k]) != %i[run line step tread].include?(c[:k]) then marks << [c[:s0], 2, hi, low, :slopes]
          # On a drawn line all parts are alike, so there it is where level becomes a real slope.
          elsif c[:s]['k'] == 'line' && prev[:s]['k'] == 'line' && !c[:s]['shape'] && [pitch(prev), pitch(c)].min < 0.01 && [pitch(prev), pitch(c)].max > 0.05 then marks << [c[:s0], 2, hi, low, :slopes]
          end
        end
      end
      marks << [total, 3, ch[-1][:zb], floor_at(ch[-1], ch[-1][:len] - 0.01), :last] unless closed
      posted ||= [post.fetch('first', post['ends']), post.fetch('last', post['ends'])]
      want = { first: posted[0], last: posted[1], corners: post['corners'], slopes: post['slopes'] }
      real = marks.select { |m| want[m[4]] && ps > 0 }
      near = [ps * 1.6, 120.0].max
      # Close neighbours become one post, tall enough for both.
      kept = []
      took = {} # places without a post of their own, and the post that stands for them
      real.each do |m|
        k = kept[-1]
        # Two corners get a post each as soon as both fit.
        if k && m[0] - k[0] < (m[1] == 4 && k[1] == 4 ? ps + 20 : near)
          best = m[1] > k[1] ? m : k
          took[(best.equal?(m) ? k : m)[0]] = best[0]
          kept[-1] = [best[0], best[1], [m[2], k[2]].max, [m[3], k[3]].min, best[4], true]
        else kept << m
        end
      end
      # A short level part at the top takes one post, at its end, not one on each side of it.
      kept.delete_at(-2) if kept.length > 1 && kept[-1][4] == :last && kept[-2][4] == :slopes && kept[-1][0] - kept[-2][0] < SHORT && ch[-1][:s]['k'] == 'flat' && ch[-1][:zb] >= ch[0][:za]
      if ps > 0 && post['max'] > 0
        # Between where the posts will really stand, which is the same on both sides of a stair.
        fixed = move ? steady({ 'tight' => 0, 'back' => out['back'] }, ch, kept, brim, type, sizes, find, marks.select { |m| m[4] == :corners }.map(&:first))[0] : kept
        bounds = (fixed.map(&:first) + [0.0, total]).uniq.sort
        bounds.each_cons(2) do |a, b|
          n = ((b - a) / post['max'] - 1e-6).ceil
          (1...n).each do |j|
            x = a + (b - a) * j / n
            next if x - a < near || b - x < near
            c = find[x]
            kept << [x, 1, line_at(c, x - c[:s0]), floor_at(c, x - c[:s0]), :max]
          end
        end
      end
      kept.sort_by!(&:first)
      went = {}
      if pins
        kept = pinned(ch, pins, post, total, find)
        went = { 0.0 => held[0] || !pins['moved'][0] || kept.empty? ? nil : kept[0][0], total => held[1] || !pins['moved'][1] || kept.empty? ? nil : kept[-1][0] }.reject { |_, v| v.nil? }
      else
        kept, went = steady(out, ch, kept, brim, type, sizes, find, marks.select { |m| m[4] == :corners }.map(&:first)) if move
        by_the_wall(ch, kept, went, held, total, sizes[post['shape']], find) if ps > 0 && !closed
      end
      note = out['pins'] ||= { 'posts' => [], 'bars' => [], 'tips' => [], 'moved' => [went.key?(0.0), false] }
      note['moved'][1] = went.key?(total)
      kept.each { |q| c = find[q[0]]; note['posts'] << { p: spot(c, q[0] - c[:s0]), z: line_at(c, q[0] - c[:s0]), rank: q[1], top: q[2], floor: q[3], kind: q[4] } }
      note['tips'] << [ch[0][:p], ch[0][:za]] << [ch[-1][:q], ch[-1][:zb]]
      stops = ([0.0, total] + marks.map { |m| took[m[0]] || m[0] }).map { |x| went[x] || x } + kept.map(&:first)
      # What would end inside a post, or right beside it, ends at the post.
      stops = stops.uniq.sort.reject { |x| (move || went.any?) && kept.any? { |q| (q[0] - x).abs > 1e-6 && (q[0] - x).abs < wide[q] / 2 + 1 } }
      top = type['rails'].map { |r| r['h'] + (r['n'] - 1) * r['step'] }.max || 900.0
      tr = type['rails'].max_by { |r| r['h'] + (r['n'] - 1) * r['step'] }
      half = tr ? (sizes[tr['shape']] || [0, 40.0])[1] / 2 : 0.0
      heads = kept.map { |q| (u = post_up(type, q[1] == 1)).abs < 0.01 ? -half : u }
      kept.each_with_index do |(x, rank, z, fl), i|
        c = find[x]
        up = heads[i]
        mid = two && rank == 1
        # On a ramp it is cut to the slope. Where the slope changes it goes in a little instead.
        sides = [c, find[x - 1]]
        m = sides.map { |q| q[:k] == :line ? (q[:zb] - q[:za]) / q[:len] : 0.0 }
        same = (m[0] - m[1]).abs < 1e-6 && dot(*sides.map { |q| q[:d] }) > 0.9999
        fl -= (post_size(type, sizes, mid) || [0, 0.0])[1] / 2 * m.map(&:abs).max unless same
        out['posts'] << { 'p' => spot(c, x - c[:s0]), 'z0' => fl - type['drop'], 'z1' => z + top + up, 'm0' => same ? m[0] : 0.0, 'm1' => 0.0, 'd' => c[:d] }.merge(mid ? { 'mid' => true } : {})
      end
      ch = meet(out, ch, kept, type, sizes, heads.map { |h| top + h }) if ps > 0
      ch = level_turns(ch, closed, type, sizes)
      crown_posts(out, ch, kept, type, sizes, top - half, closed ? [0.0, 0.0] : past) if ps > 0 && kept.any? && tr
      # A post right at the end of the line: a rail on top of it has to cover all of it.
      unless closed || kept.empty? || ps.zero?
        far = (sizes[post['shape']] || [0, 0.0])[1] / 2
        made = out['posts'].last(kept.length)
        # The same where the user made it shorter, as the post stands at the new end.
        ours = held.map { |e| !e || !e['by'].nil? }
        ch[0][:cap_a] = [made[0]['z1'], far] if ours[0] && kept[0][0].abs < 0.01
        ch[-1][:cap_b] = [made[-1]['z1'], far] if ours[1] && (kept[-1][0] - total).abs < 0.01
      end
      later << lambda { tuck(out, ch, kept, went, closed, held) }
      bars(out, ch, type, sizes, kept, stops, find, top - half, ps, brim, pins)
      panels(out, ch, type, sizes, kept, stops, top, ps)
      ch
    end

    # Posts that are the user's own component can not be cut to a slope. Such a post goes into the rail or the floor
    # as far as it takes to leave no gap, but never out of the other side of the rail. mid: for the ones in between.
    def whole_posts(out, type, sizes, mid = false)
      l = (post_size(type, sizes, mid) || [0, 40.0])[1] / 2
      tall = type['rails'].map { |r| (sizes[r['shape']] || [0, 40.0])[1] }.max || 0.0
      out['posts'].each do |v|
        next unless (v['mid'] ? true : false) == mid
        low, high = [v['m0'], v['m1']].map { |m| [-l, l].map { |y| cut_at(m, y) } }
        v['z0'] += low.min
        v['z1'] += [high.max, high.min + tall - 0.5].min if high.max - high.min > 1e-6
        v['m0'] = v['m1'] = 0.0
      end
      out
    end

    # Where the rails step up or down beside a post that is wide enough to cover them, they end in it, each
    # at its own height. The sloping rail goes on along its slope to get there. Returns the stretch with
    # that part changed. heads: how far each post reaches above the line.
    def meet(out, ch, kept, type, sizes, heads)
      w, l = sizes[type['post']['shape']] || [0.0, 0.0]
      posts = out['posts'].last(kept.length)
      stems = []
      if type['rails'].all? { |r| r['off'].abs < 1 || r['off'].abs + (sizes[r['shape']] || [40.0])[0] / 2 <= w / 2 + 1 }
        tall = type['rails'].map { |r| (sizes[r['shape']] || [0, 40.0])[1] }.max || 0.0
        ch.each_cons(2).select { |a, c| (c[:za] - a[:zb]).abs > 1 }.each do |a, c|
          at = c[:s0]
          rise = c[:za] > a[:zb]
          k = kept.each_index.min_by { |i| (kept[i][0] - at).abs }
          next unless k
          x = kept[k][0]
          far = (x - at).abs
          w, l = post_size(type, sizes, kept[k][1] == 1) || [0.0, 0.0]
          if far < l / 2 then stem = c # right in the post
          else
            next if (x < at) != rise || far > [w * 1.6, 120.0].max + l / 2
            ch, stem = reach_post(ch, a, c, x, rise, tall)
            next unless stem
          end
          stem[:post] = { back: stem[:s0] - x + l / 2, on: x + l / 2 - stem[:s0], w: w, l: l }
          stems << [stem, k]
        end
      end
      # A post reaches the highest rail that is really at that post, not one further on.
      kept.each_index { |k| posts[k]['z1'] = crest(ch, kept[k][0], (post_size(type, sizes, kept[k][1] == 1) || [0, 0.0])[1] / 2) + heads[k] }
      stems.each { |stem, k| stem[:post][:top] = posts[k]['z1'] }
      ch
    end

    # The highest line at a place, counting a step in it that is within reach.
    def crest(ch, x, half)
      at = ch.select { |c| x > c[:s0] - 0.01 && x < c[:s0] + c[:len] + 0.01 }.map { |c| line_at(c, x - c[:s0]) }
      ch.each_cons(2) { |a, c| at.push(a[:zb], c[:za]) if (c[:za] - a[:zb]).abs > 1 && (c[:s0] - x).abs < half - 0.01 }
      at.max || line_at(ch[-1], ch[-1][:len])
    end

    # A post under the top rail ends on its underside and is cut to its slope, the same as a baluster.
    def crown_posts(out, ch, kept, type, sizes, top, past)
      tall = lambda { |r| (sizes[r['shape']] || [40.0, 40.0])[1] }
      crown = lambda { |r| r['h'] + (r['n'] - 1) * r['step'] }
      high = type['rails'].max_by(&crown)
      line = with_ends(ch, kept, past, (sizes[type['post']['shape']] || [0, 0.0])[1] / 2)
      out['posts'].last(kept.length).each_with_index do |v, i|
        mid = kept[i][1] == 1
        next unless post_up(type, mid).abs < 0.01
        x = kept[i][0]
        c = line.find { |q| x <= q[:s0] + q[:len] + 1e-6 } || line[-1]
        v['z1'], v['m1'] = flush(line, c, x, { 'shape' => type['post'][mid && mids?(type) ? 'mid_shape' : 'shape'] }, nil, sizes, tall, nil, high, crown, top, type)[1]
      end
      ch.each { |c| c[:post] && (k = kept.each_index.min_by { |i| (kept[i][0] - c[:s0]).abs }) && c[:post][:top] = out['posts'].last(kept.length)[k]['z1'] }
    end

    # The line of the top rail with the level parts past its ends, which the posts there meet as well.
    def with_ends(ch, kept, past, half)
      out = ch.map(&:dup)
      a, b = out[0], out[-1]
      if past[0] > 0
        if kept[0][0].abs < 0.01
          a.merge!(p: spot(a, -half), za: line_at(a, -half), len: a[:len] + half, s0: -half, u: a[:u] - half)
        end
        out.unshift(a.merge(p: spot(a, -past[0]), q: a[:p], zb: a[:za], len: past[0], s0: a[:s0] - past[0], k: :flat))
      end
      if past[1] > 0
        if (kept[-1][0] - ch[-1][:s0] - ch[-1][:len]).abs < 0.01
          b.merge!(q: spot(b, b[:len] + half), zb: line_at(b, b[:len] + half), len: b[:len] + half)
        end
        out << b.merge(p: b[:q], q: spot(b, b[:len] + past[1]), za: b[:zb], len: past[1], s0: b[:s0] + b[:len], k: :flat)
      end
      out
    end

    # The level part between a step in the rails and the post becomes the end of the sloping rail.
    def reach_post(ch, a, c, x, rise, tall)
      from, to = [x, c[:s0]].minmax
      lean = rise ? c : a
      part = ch.select { |q| q[:s0] < to - 0.01 && q[:s0] + q[:len] > from + 0.01 }
      return [ch, nil] unless part.all? { |q| %i[flat ramp].include?(q[:k]) && (q[:zb] - q[:za]).abs < 0.01 && dot(q[:d], lean[:d]) > 0.9999 }
      m = (lean[:zb] - lean[:za]) / lean[:len]
      low = rise ? a[:zb] : c[:za]
      tip = (rise ? c[:za] : a[:zb]) - m.abs * (to - from)
      return [ch, nil] if tip - low < tall + 5
      first, last = part[0], part[-1]
      mid = first.merge(p: spot(first, from - first[:s0]), q: spot(last, to - last[:s0]), k: :ramp, base: low, len: to - from, s0: from,
                        u: first[:u] + from - first[:s0], za: rise ? tip : a[:zb], zb: rise ? c[:za] : tip)
      out = []
      out << first.merge(q: mid[:p], len: from - first[:s0]) if from - first[:s0] > 0.01
      out << mid
      out << last.merge(p: mid[:q], len: last[:s0] + last[:len] - to, s0: to, u: last[:u] + to - last[:s0]) if last[:s0] + last[:len] - to > 0.01
      i = ch.index { |q| q.equal?(first) }
      ch = ch[0...i] + out + ch[i + part.length..-1]
      [ch, rise ? mid : ch[ch.index { |q| q.equal?(mid) } + 1]]
    end

    # Puts every post on one surface: a landing, or one step. A post on a corner stays there, as the rail
    # bends over it. Returns the posts and where the moved ones went.
    def steady(out, ch, kept, brim, type, sizes, find, bends = [])
      went = {}
      level = lambda { |y| c = find[y]; floor_at(c, y - c[:s0]) }
      # On the landing, or on the step below it. In the middle of a flight the nearest step is best.
      choose = lambda { |y| type['post']['stand'] == 'step' ? level[y] : %i[flat ramp].include?(find[y][:k]) ? -1e9 : -level[y] }
      list = kept.map do |q|
        w, l = post_size(type, sizes, q[1] == 1) || [0.0, 40.0]
        half = l / 2
        room = half + skew(ch, w)
        better = q[1] == 2 ? choose : nil
        # As far back from a step as the railing is from the edge. That is where the post on the other side stands, if
        # that is on a corner.
        far = better && type['post']['stand'] == 'land' && out['back'].to_f.between?(room, [w * 1.6, 120.0].max) ? out['back'] : room
        x = q[1] == 4 ? q[0] : far > room && clear(ch, brim, q[0], far, better) || clear(ch, brim, q[0], room, better) || clear(ch, brim, q[0], half, better) || q[0]
        # Too close to a corner it would stick out past the bend, so it goes on the corner.
        x = bends.find { |e| (e - x).abs < half - 0.01 } || x
        tight = brim.any? { |e| (e - x).abs < half - 0.01 }
        went[q[0]] = x if (x - q[0]).abs > 1e-6
        c = find[x]
        z = [line_at(c, x - c[:s0]), q[5] ? q[2] : -1e9].max
        # Without room for it, the surface under its middle counts, so that it never hangs in the air.
        fl = [x - 0.02, x + 0.02].map { |y| level[[[y, 0.0].max, ch[-1][:s0] + ch[-1][:len]].min] }.max
        out['tight'] += 1 if tight && under(ch, x, half)[1] > fl + 0.5
        [x, q[1], z, fl, q[4], q[5], q[0]]
      end
      # Two that came too close become one.
      list = list.sort_by(&:first).each_with_object([]) do |q, o|
        if o[-1] && q[0] - o[-1][0] < [q, o[-1]].map { |v| (post_size(type, sizes, v[1] == 1) || [0, 40.0])[1] }.inject(:+) / 2
          a, b = q[1] > o[-1][1] ? [q, o[-1]] : [o[-1], q]
          [a, b].each { |v| went[v[6]] = a[0] }
          o[-1] = a[0, 2] + [[a[2], b[2]].max] + a[3..-1]
        else o << q
        end
      end
      [list, went]
    end

    # The post at an end that stops at a face stands in front of that face, and touches it.
    def by_the_wall(ch, kept, went, held, total, size, find)
      w, l = size || [0.0, 0.0]
      [[held[0], ch[0], :first, 0.0, 1], [held[1], ch[-1], :last, total, -1]].each do |e, c, what, at, way|
        q = e && e['plane'] && kept.find { |k| k[4] == what }
        next unless q
        n = e['plane'][1]
        ahead = (n[0] * c[:d][0] + n[1] * c[:d][1]).abs
        next if ahead < 0.1
        x = at + way * (l / 2 + w / 2 * (n[0] * c[:d][1] - n[1] * c[:d][0]).abs / ahead)
        next if (q[0] - at).abs >= (x - at).abs || (x - at).abs > c[:len] / 2 || kept.any? { |k| !k.equal?(q) && (k[0] - x).abs < l }
        c = find[x]
        q[0], q[2], q[3] = x, line_at(c, x - c[:s0]), floor_at(c, x - c[:s0])
        went[at] = x
      end
    end

    # Where the last post moved in and stands taller than a rail, that rail ends in the post, not beyond it.
    def tuck(out, ch, kept, went, closed, held)
      return if closed || kept.empty?
      [[0, 0.0, kept[0], held[0]], [-1, ch[-1][:s0] + ch[-1][:len], kept[-1], held[1]]].each do |k, x, q, own|
        next if own || went[x].nil? || (went[x] - q[0]).abs > 1e-6
        c = ch[k]
        by = (q[0] - x).abs
        tip = k.zero? ? c[:p] : c[:q]
        next if by > c[:len] - 1
        top = out['posts'].find { |v| len(sub(v['p'], spot(c, q[0] - c[:s0]))) < 0.01 }
        out['rails'].each do |l|
          pts = l['pts']
          a, b = k.zero? ? [pts[0], pts[1]] : [pts[-1], pts[-2]]
          next if l['closed'] || len(sub(plan(a), tip)) > 0.5
          run = len(sub(plan(b), plan(a)))
          next if run < by + 1 || top.nil? || a[2] + (b[2] - a[2]) * by / run > top['z1'] - 0.01
          l['pts'] = pts.dup
          l['pts'][k] = add(a, sub(b, a), by / run)
          out['length'] -= len(sub(b, a)) * by / run
        end
      end
    end

    # How steep a piece is: its rise for each mm along it.
    def pitch(c) c[:len] < 0.01 ? 0.0 : ((c[:zb] - c[:za]) / c[:len]).abs end

    def bars(out, ch, type, sizes, posts, stops, find, top, ps, brim = [], pins = nil)
      b = type['bal']
      return if b['mode'] == 'none'
      thick = lambda { |q| q[1] == 1 && mids?(type) ? post_size(type, sizes, true).first(2).max : ps }
      tall = lambda { |r| (sizes[r['shape']] || [40.0, 40.0])[1] }
      crown = lambda { |r| r['h'] + (r['n'] - 1) * r['step'] }
      named = lambda { |v| v.to_i > 0 ? type['rails'][v.to_i - 1] : nil }
      upper = type['rails'].max_by(&crown)
      low = named[b['on']]
      low ||= type['rails'].min_by { |r| r['h'] } if b['on'] != 'floor' && type['rails'].length + type['rails'].map { |r| r['n'] }.max > 2
      high = named[b['to']]
      head = crown[high || upper]
      top = head - tall[high] / 2 if high
      # Its size along the railing. A shape is drawn across it, a component along it.
      long = lambda { |p| s = sizes[p['shape'] || p['comp']] || [16.0, 16.0]; p['comp'] ? s[0] : s[1] }
      bw = b['parts'].map { |p| (sizes[p['shape'] || p['comp']] || [16.0, 16.0]).first(2).max }.max
      xs = []
      ch.each do |c|
        next unless b['mode'] == 'tread' && c[:k] == :run
        s = c[:s]
        (0..s['n'] - 2).each { |k| b['count'].times { |j| u = (k + (j + 0.5) / b['count']) * s['g'] - c[:u]; xs << c[:s0] + u if u > 0 && u < c[:len] } }
      end
      treads = xs.sort
      stops.each_cons(2) do |x0, x1|
        c = find[(x0 + x1) / 2]
        next if x1 - x0 < 1 || (b['mode'] == 'tread' && c[:k] == :run)
        # Beside a run it goes on to the first baluster on a tread. One more at the edge of the run would crowd it.
        free = [x0, x1].map { |x| posts.none? { |q| (q[0] - x).abs < 1 } }
        lo = free[0] && treads.reverse.find { |x| x < x0 + 1 }
        hi = free[1] && treads.find { |x| x > x1 - 1 }
        lo, hi = [lo, hi].zip([x0, x1]).map { |x, e| x if x && (e - x).abs <= b['space'] * 2 && stops.none? { |t| t > [x, e].min + 1 && t < [x, e].max - 1 } }
        if lo || hi
          x0, x1 = lo || x0, hi || x1
          # What counts is the opening, and a post is wider than a baluster.
          slim = free.map { |f| f ? 0.0 : [(ps - bw) / 2, 0.0].max }
          n = [((x1 - x0 - slim.inject(:+)) / b['space'] - 1e-6).ceil, 1].max
          step = (x1 - x0 - slim.inject(:+)) / n
          (1...n).each { |j| xs << x0 + slim[0] + step * j }
          xs << x0 if free[0] && !lo
          xs << x1 if free[1] && !hi
          next
        end
        # Spaced from where the end balusters really go, so no gap is wider than asked for.
        x0, x1 = [x0, x1].map { |x| posts.any? { |q| (q[0] - x).abs < 1 } ? x : settle(ch, x, bw / 2) }
        next if x1 - x0 < 1
        n = ((x1 - x0) / b['space'] - 1e-6).ceil
        # Room for one that has to make way for a step in the middle.
        step = ch.each_cons(2).any? { |p, q| (q[:za] - p[:zb]).abs > 1 && q[:s0] > x0 + 1 && q[:s0] < x1 - 1 }
        n = ((x1 - x0) / [b['space'] - bw / 2, 1].max).ceil if step
        # On the floor each of them may have to make way for a step.
        n = ((x1 - x0) / [b['space'] - bw, 1].max).ceil if low.nil? && brim.any? { |e| e > x0 + 1 && e < x1 - 1 }
        n = [n, 1].max
        raise 'The baluster spacing is too small for this length.' if n > MAX_PARTS
        (1...n).each { |j| xs << x0 + (x1 - x0) * j / n }
        # Ends without a post still need a baluster, or the gap would double.
        [x0, x1].each { |x| xs << x if posts.none? { |q| (q[0] - x).abs < 1 } }
      end
      xs = xs.map { |x| settle(ch, x, bw / 2) }
      unless low
        room = bw / 2 + skew(ch, bw)
        xs = xs.map { |x| clear(ch, brim, x, room) || clear(ch, brim, x, bw / 2) || x }
      end
      xs = xs.sort.each_with_object([]) { |x, o| o << x if o.empty? || x - o[-1] > bw * 0.8 }
      xs = xs.reject { |x| posts.any? { |q| (q[0] - x).abs < (thick[q] + bw) / 2 } }
      # One that would nearly touch a post stands in the middle between that post and what comes next.
      xs.each_with_index do |x, i|
        q = posts.find { |v| (v[0] - x).abs < (thick[v] + bw) / 2 + 18 }
        nxt = q && (q[0] < x ? [xs[i + 1], posts.map(&:first).find { |v| v > x }].compact.min : [i.zero? ? nil : xs[i - 1], posts.map(&:first).reverse.find { |v| v < x }].compact.max)
        next unless nxt
        y = (q[0] + nxt) / 2
        next if (nxt - q[0]).abs < thick[q] + bw * 2 || (low.nil? && clear(ch, brim, y, bw / 2) != y)
        # Not over a bend in the rails, where it could not be cut to fit.
        xs[i] = y if ch.none? { |c| [c[:s0], c[:s0] + c[:len]].any? { |e| (e - y).abs < bw } }
      end
      xs, shift = stay(ch, pins, apart(type), bw, posts, thick) if pins
      xs.each { |x| c = find[x]; out['pins']['bars'] << [spot(c, x - c[:s0]), line_at(c, x - c[:s0])] }
      # The widest opening there really is, between everything that ended up standing here.
      all = xs.each_with_index.map { |x, i| [x, long[b['parts'][(i + shift.to_i) % b['parts'].length]] / 2] }
      all += posts.map { |q| [q[0], (post_size(type, sizes, q[1] == 1) || [0, ps])[1] / 2] }
      all.sort.each_cons(2) { |p, q| out['gap'] = [out['gap'], q[0] - q[1] - p[0] - p[1]].max }
      xs.each_with_index do |x, i|
        c = find[x]
        part = b['parts'][(i + shift.to_i) % b['parts'].length]
        foot, head_ = part['comp'] ? inside(c, x - c[:s0], long[part], tall, low, high || upper, crown, top, type) : flush(ch, c, x, part, b, sizes, tall, low, high || upper, crown, top, type)
        z0, m0 = foot
        z1, m1 = head_
        z0 += b['lo']
        z1 += b['hi']
        lean = [-1, 1].map { |e| cut_at(m0, e * long[part] / 2) - cut_at(m1, e * long[part] / 2) }.push(0.0).max
        out['bars'] << { 'part' => (i + shift.to_i) % b['parts'].length, 'p' => spot(c, x - c[:s0]), 'z0' => z0, 'z1' => z1, 'm0' => m0, 'm1' => m1, 'd' => c[:d] } if z1 - z0 - lean > 1
      end
    end

    # Ends of a baluster cut to fit: [[height, slope of the cut] below, the same above]. It stops on the
    # surface of the rail or floor and follows its slope, so nothing sticks out or runs through.
    def flush(ch, c, x, part, b, sizes, tall, low, high, crown, top, type)
      w, l = sizes[part['shape']] || [16.0, 16.0]
      t = x - c[:s0]
      m = (c[:zb] - c[:za]) / c[:len]
      # The surface of a rail above or below its line, straight under or over this baluster.
      skin = lambda do |r, side, slope|
        y = r && surface(sizes[r['shape']], tall[r], -r['off'] - w / 2, -r['off'] + w / 2, side)
        y && y * Math.sqrt(1 + slope * slope)
      end
      drop = [type['drop'], 0].max
      under = lambda { |slope| (y = skin[high, :under, slope]) ? crown[high] + y : [top, crown[high] - tall[high] / 2].min }
      over = lambda { |slope| low['h'] + (skin[low, :over, slope] || -tall[low] / 2) }
      slope = lambda { |q| q[:len] < 0.01 ? 0.0 : (q[:zb] - q[:za]) / q[:len] }
      head_ = fitted(ch, c, x, l, w, 1, outline_round?(sizes[part['shape']]), lambda { |q| under[slope[q]] })
      foot = if low then fitted(ch, c, x, l, w, -1, outline_round?(sizes[part['shape']]), lambda { |q| over[slope[q]] })
             elsif %i[line flat].include?(c[:k]) then fitted(ch, c, x, l, w, -1, outline_round?(sizes[part['shape']]), lambda { |q| %i[line flat].include?(q[:k]) ? -drop : nil })
             end
      head_ ||= dug(ch, c, x, l, :max) { |q, v| line_at(q, v) + under[slope[q]] }
      foot ||= if !low && !%i[line flat].include?(c[:k]) then [floor_at(c, t) - drop, 0.0]
               else dug(ch, c, x, l, :min) { |q, v| low ? line_at(q, v) + over[slope[q]] : floor_at(q, v) - drop }
               end
      [foot, head_]
    end

    # The cut for one end: [height in the middle, slope], or [height, [where it bends, slope before,
    # slope after]] on a place where the surface bends. Nil where no such cut fits, as on a corner.
    # above: how far the surface is above the line of a piece.
    # w: how wide the baluster is across the railing. way: 1 for its top, -1 for its foot.
    def fitted(ch, c, x, l, w, way, whole, above)
      i = ch.index { |q| q.equal?(c) }
      m = lambda { |q| (q[:zb] - q[:za]) / q[:len] }
      at = lambda { |q, u| line_at(q, u - q[:s0]) + above[q] }
      return if c[:len] < 0.01 || above[c].nil?
      mine = c
      bend = nil
      dig = 0.0
      [[ch[i - 1], c, i > 0], [c, ch[i + 1], !ch[i + 1].nil?]].each do |a, b, on|
        next unless on
        other = a.equal?(c) ? b : a
        edge = b[:s0]
        turn = dot(a[:d], b[:d])
        round = turn < 0.99999 && turn > Math.cos(CURVE * Math::PI / 180)
        # A rail that climbs round a curve is a little twisted between its bends.
        dig = [dig, w / 2 * Math.sqrt(1 - turn * turn) * m[c].abs].max if round
        close = other.equal?(a) ? x - l / 2 < edge + 60 : x + l / 2 > edge - 60
        next unless close
        over = other.equal?(a) ? x - l / 2 < edge - 0.01 : x + l / 2 > edge + 0.01
        if round && other[:len] > 0.01 && above[other] && (a[:zb] - b[:za]).abs < 0.01
          # On a curve the rail turns under it as well, so it goes in a little on its wide side.
          next unless over
          dig = [dig, (w / 2 * Math.sqrt(1 - turn * turn) + 1) * [m[a].abs, m[b].abs].max + (above[a] - above[b]).abs].max
          next if (m[a] - m[b]).abs < 1e-6
          return if bend || !whole
          bend = [edge - x, m[a], m[b], a, b]
          next
        end
        if other[:len] < 0.01 || above[other].nil? || turn < 0.99999 || (a[:zb] - b[:za]).abs > 0.01
          return if over
          next
        end
        next if (m[a] - m[b]).abs < 1e-6
        # Where the two surfaces really cross. Under a rail that is not right below the bend of its line.
        k = edge + (above[b] - above[a]) / (m[a] - m[b])
        next if a.equal?(c) ? x + l / 2 <= k + 0.01 : x - l / 2 >= k - 0.01
        if a.equal?(c) ? x - l / 2 >= k - 0.01 : x + l / 2 <= k + 0.01 then mine = other
        else
          return if bend || !whole
          bend = [k - x, m[a], m[b], a, b]
        end
      end
      return [at[mine, x] + dig * way, m[mine]] unless bend
      [at[bend[0] > 0 ? bend[3] : bend[4], x] + dig * way, bend[0, 3]]
    end

    # For a corner or a step in the line: straight, and just far enough in to leave no gap.
    def dug(ch, c, x, l, pick)
      list = ch.select { |q| q.equal?(c) || (q[:s0] < x + l / 2 && q[:s0] + q[:len] > x - l / 2) }
      z = list.flat_map { |q| [[x - l / 2, q[:s0]].max, [x + l / 2, q[:s0] + q[:len]].min].map { |u| yield(q, [[u - q[:s0], 0].max, q[:len]].min) } }
      [z.send(pick), 0.0]
    end

    # True for a shape without dents, which can be cut in two by a line.
    def outline_round?(size)
      out = size && size[2]
      return true unless out
      turns = out.each_index.map { |i| cross2(sub(out[i - 1], out[i - 2]), sub(out[i], out[i - 1])) }
      turns.all? { |v| v > -1e-6 } || turns.all? { |v| v < 1e-6 }
    end

    # The part of an outline before (way -1) or after (way 1) a line across it.
    def clip_flat(loop, k, way)
      loop.each_index.flat_map do |i|
        p, q = loop[i - 1], loop[i]
        a, b = (p[1] - k) * way, (q[1] - k) * way
        out = []
        out << [p[0] + (q[0] - p[0]) * a / (a - b), k] if a * b < -1e-6
        out << q if b > -1e-6
        out
      end
    end

    # Height of a cut at a place along it, from its middle.
    def cut_at(m, y)
      return y * m.to_f unless m.is_a?(Array)
      k, a, b = m
      h = lambda { |u| u < k ? (u - k) * a : (u - k) * b }
      h[y] - h[0.0]
    end

    # A component of the user's own can not be cut. It goes into the rails, far enough to leave no gap.
    def inside(c, t, l, tall, low, high, crown, top, type)
      z = line_at(c, t)
      steep = pitch(c)
      tilt = l / 2 * steep
      deep = low ? tall[low] * Math.sqrt(1 + steep * steep) : 0.0
      z0 = if low then z + low['h'] - [tilt + 5, [deep - tilt - 0.5, deep / 2].max].min
           else floor_at(c, t) - (c[:k] == :line ? tilt : 0) - [type['drop'], 0].max
           end
      [[z0, 0.0], [z + [top, crown[high] - tall[high] / 2, crown[high] - tilt - 0.5].min, 0.0]]
    end

    # The height of a shape's skin between two places across it, from its top: the highest place of its
    # underside, or the lowest of its upper side, so that what ends there leaves no gap. A shape without
    # an outline counts as a box. Nil where the shape is not above or below that part at all.
    def surface(size, tall, x0, x1, side)
      size ||= [40.0, tall]
      out = size[2] || [[-size[0] / 2, -tall], [size[0] / 2, -tall], [size[0] / 2, 0.0], [-size[0] / 2, 0.0]]
      xs = out.map { |p| p[0] }
      a, b = [x0, xs.min].max, [x1, xs.max].min
      return if b - a < 1
      ends = ([a + 0.01, b - 0.01] + xs.select { |x| x > a + 0.01 && x < b - 0.01 }).map do |x|
        out.each_index.map { |i| p, q = out[i - 1], out[i]; [p, q] }.select { |p, q| [p[0], q[0]].min <= x && [p[0], q[0]].max >= x && (p[0] - q[0]).abs > 1e-9 }
           .map { |p, q| p[1] + (q[1] - p[1]) * (x - p[0]) / (q[0] - p[0]) }
      end.reject(&:empty?)
      side == :under ? ends.map(&:min).max : ends.map(&:max).min
    end

    # Keeps a baluster whole: inside the ends, and on one side of a place where the rail steps up.
    def settle(ch, x, half)
      ch.each_with_index do |c, i|
        prev = i.zero? ? nil : ch[i - 1]
        s = c[:s0]
        if prev.nil? then x = s + half if x < s + half && c[:len] > half * 2
        elsif (c[:za] - prev[:zb]).abs > 1 && (x - s).abs < half
          x = prev[:len] > half * 2 ? s - half : s + half
        end
      end
      last = ch[-1]
      far = last[:s0] + last[:len]
      x > far - half && last[:len] > half * 2 ? far - half : x
    end

    # How far apart balusters go in a part that is added: a whole number of them fits between two posts, so they
    # are already right when the next post comes.
    def apart(type)
      space, max = type['bal']['space'], type['post']['shape'].empty? ? 0 : type['post']['max']
      max > space ? max / (max / space - 1e-6).ceil : space
    end

    # The balusters of before stay, and only a part that was added to a line gets new ones. Also says which one of
    # the pattern the first is, so that a pattern goes on as it was.
    def stay(ch, pins, space, bw, posts, thick)
      total = ch[-1][:s0] + ch[-1][:len]
      old = pins['bars'].each_with_index.map { |(p, z), i| (x = along(ch, p, z)) && x > bw / 2 && x < total - bw / 2 ? [x, i] : nil }.compact.sort_by(&:first)
      more = []
      added(ch, pins, total).each do |from, to|
        way = to > from ? 1 : -1
        near = posts.map(&:first).min_by { |x| (x - from).abs }
        near = [near, old.map(&:first).min_by { |x| (x - from).abs }].compact.max_by { |x| x * way } || from
        steps = ([near] + posts.map(&:first).select { |x| (x - near) * way > 1 } + [to]).sort_by { |x| x * way }
        steps.each_cons(2) do |x0, x1|
          full = (x1 - to).abs > 1e-6
          long = (x1 - x0).abs
          n = (long / space - 1e-6).ceil
          step = full ? long / n : space
          (1...n).each { |k| more << x0 + way * step * k }
        end
      end
      more = more.select { |x| x > bw / 2 && x < total - bw / 2 }
      all = (more + old.map(&:first)).sort.reject { |x| posts.any? { |q| (q[0] - x).abs < (thick[q] + bw) / 2 } }
      first = old.find { |x, _| all.include?(x) }
      [all, first ? first[1] - all.index(first[0]) : 0]
    end

    def panels(out, ch, type, sizes, posts, stops, top, ps)
      f = type['fill']
      return if f['kind'] == 'none'
      side = lambda { |x| (q = posts.find { |v| (v[0] - x).abs < 1 }) ? (q[1] == 1 && mids?(type) ? post_size(type, sizes, true).first(2).max : ps) / 2 : 0 }
      stops.each_cons(2) do |x0, x1|
        a = x0 + f['gap'] + side[x0]
        b = x1 - f['gap'] - side[x1]
        next if b - a < 40 || top - f['high'] - f['low'] < 20
        ch.each do |c|
          t0 = [a - c[:s0], 0].max
          t1 = [b - c[:s0], c[:len]].min
          next if t1 - t0 < 30
          pt = lambda { |t| spot(c, t) + [line_at(c, t) + f['low'] - (type['drop'] > 0 ? type['drop'] : 0)] }
          out['panels'] << { 'a' => pt[t0], 'b' => pt[t1], 'h' => top - f['high'] - f['low'] + (type['drop'] > 0 ? type['drop'] : 0), 'd' => c[:d] }
        end
      end
    end

    # ---------- sweeping a profile along a rail ----------

    # Rings of points, one per path point. Neighbouring rings join into flat faces.
    # outline: [x to the right, y up] around the top centre of the rail.
    def rings(line, outline)
      pts = line['pts']
      n = pts.length
      cl = line['closed']
      dirs = (0...n).map { |i| i == n - 1 ? (cl ? unit(sub(pts[0], pts[-1])) : nil) : unit(sub(pts[i + 1], pts[i])) }
      dirs[-1] ||= dirs[-2]
      out = (0...n).map do |i|
        a = i.zero? ? (cl ? dirs[-1] : dirs[0]) : dirs[i - 1]
        b = i == n - 1 && !cl ? a : dirs[i]
        m = if i.zero? && !cl then line['n0'] || [a[0], a[1], 0.0]
            elsif i == n - 1 && !cl then line['n1'] || [a[0], a[1], 0.0]
            else add(a, b)
            end
        t = i.zero? && !cl ? b : a
        m = t if len(m) < 1e-6 || dot(unit(t), unit(m)).abs < 0.05
        m = unit(m)
        h = line['roll'] || (t[0].abs + t[1].abs < 1e-6 && line['way'] ? line['way'] : unit([t[0], t[1]]))
        s = [h[1], -h[0], 0.0]
        u = [s[1] * t[2] - s[2] * t[1], s[2] * t[0] - s[0] * t[2], s[0] * t[1] - s[1] * t[0]]
        outline.map do |x, y|
          v = add(s.map { |c| c * (x + line['off']) }, u, y)
          add(add(pts[i], v), t, -dot(v, m) / dot(t, m))
        end
      end
      unfold(line, outline, dirs, out)
    end

    # The point of a mitre can be wider than the post it is in, and would show on the outside. There the rails
    # end square in the middle of the post, which covers both ends. Where it can not, the mitre stays.
    def part_in_posts(line, posts, post, size)
      return [line] if post.nil? || posts.empty?
      size ||= [40.0, 40.0]
      pts, n, cl = line['pts'], line['pts'].length, line['closed']
      cut = (0...n).select do |i|
        ends = !cl && (i.zero? || i == n - 1)
        next false if ends && line[i.zero? ? 'n0' : 'n1'].nil?
        v = posts.find { |q| len(sub(q['p'], plan(pts[i]))) < 1 && pts[i][2] < q['z1'] - 0.01 }
        next false unless v
        way = [[i - 1, i], [i, i + 1]].select { |a, b| cl || (a >= 0 && b < n) }.map { |a, b| sub(pts[b % n], pts[a % n]) }
        next false if !ends && dot(unit(plan(way[0])), unit(plan(way[1]))) > 0.9999
        square = way.flat_map { |w| across_end(pts[i], w, size, line['off']) }
        !in_post?(rings(line.merge('whole' => true), box_of(size))[i], v, post) && in_post?(square, v, post)
      end
      return [line] if cut.empty?
      line = line.merge('n0' => nil) if !cl && cut.include?(0)
      line = line.merge('n1' => nil) if !cl && cut.include?(n - 1)
      inner = cl ? cut : cut - [0, n - 1]
      return [line] if inner.empty?
      stops = cl ? inner + [inner[0] + n] : [0] + inner + [n - 1]
      stops.each_cons(2).map do |a, b|
        line.merge('pts' => (a..b).map { |k| pts[k % n] }, 'closed' => false, 'n0' => !cl && a.zero? ? line['n0'] : nil, 'n1' => !cl && b == n - 1 ? line['n1'] : nil)
      end
    end

    def box_of(size) [[-size[0] / 2, 0.0], [size[0] / 2, 0.0], [size[0] / 2, -size[1]], [-size[0] / 2, -size[1]]] end

    # Both sides, in plan, of a rail that ends square at a place.
    def across_end(p, way, size, off)
      d = unit(plan(way))
      [-1, 1].map { |e| add(plan(p), [d[1], -d[0]], off + e * size[0] / 2) }
    end

    def in_post?(points, v, post)
      shape = post[2]
      points.all? do |q|
        w = sub(plan(q), v['p'])
        x, y = w[0] * v['d'][1] - w[1] * v['d'][0], dot(w, v['d'])
        next x.abs <= post[0] / 2 + 0.3 && y.abs <= post[1] / 2 + 0.3 unless shape
        # Outlines are kept from their top centre.
        c = [x, y - post[1] / 2]
        side = shape.each_index.map { |i| a, b = shape[i - 1], shape[i]; e = sub(b, a); len(e) < 1e-6 ? 0.0 : cross2(e, sub(c, a)) / len(e) }
        side.all? { |k| k > -0.3 } || side.all? { |k| k < 0.3 }
      end
    end

    # A part shorter than the cuts at its ends would turn inside out. First the end is cut square, and when
    # that is not enough the bend goes, so that the sliver becomes part of its neighbour.
    def smoothed(line, size)
      return [line] if line['closed']
      box = [[-size[0] / 2, 0.0], [size[0] / 2, 0.0], [size[0] / 2, -size[1]], [-size[0] / 2, -size[1]]]
      loop do
        pts = line['pts']
        r = rings(line.merge('whole' => true), box)
        i = (0..pts.length - 2).find { |k| d = unit(sub(pts[k + 1], pts[k])); r[k].zip(r[k + 1]).any? { |p, q| dot(sub(q, p), d) < 0.01 } }
        return [line] if i.nil?
        if i.zero? && line['n0'] then line = line.merge('n0' => nil)
        elsif i == pts.length - 2 && line['n1'] then line = line.merge('n1' => nil)
        elsif pts.length < 3 then return [line]
        else
          # Of the two bends beside it, the one that changes the rail the least.
          k = [i, i + 1].select { |q| q > 0 && q < pts.length - 1 }
                        .min_by { |q| v = unit(sub(pts[q + 1], pts[q - 1])); w = sub(pts[q], pts[q - 1]); len(sub(w, add([0.0, 0.0, 0.0], v, dot(w, v)))) }
          pts = pts[0...k] + pts[k + 1..-1]
          line = line.merge('pts' => pts)
          # A sloping rail can not turn a corner in one piece, so there it becomes two that meet.
          j = [k - 1, k].find do |q|
            next if q < 1 || q > pts.length - 2
            a, b = sub(pts[q], pts[q - 1]), sub(pts[q + 1], pts[q])
            (a[2].abs > 0.01 || b[2].abs > 0.01) && dot(unit(plan(a)), unit(plan(b))) < Math.cos(CURVE * Math::PI / 180)
          end
          next unless j
          m = meeting(unit(sub(pts[j], pts[j - 1])), unit(sub(pts[j + 1], pts[j])))
          return smoothed(line.merge('pts' => pts[0..j], 'n1' => m), size) + smoothed(line.merge('pts' => pts[j..-1], 'n0' => m), size)
        end
      end
    end

    # An end part shorter than its mitre would turn inside out. It gets a square cut instead.
    def unfold(line, outline, dirs, out)
      return out if line['closed'] || line['whole'] || (line['n0'].nil? && line['n1'].nil?)
      back = lambda { |i| out[i].zip(out[i + 1]).any? { |p, q| dot(sub(q, p), dirs[i]) < -0.01 } }
      if line['n0'] && back[0] then rings(line.merge('n0' => nil), outline)
      elsif line['n1'] && back[out.length - 2] then rings(line.merge('n1' => nil), outline)
      else out
      end
    end

    # True when faces a[j], b[j], b[j+1], a[j+1] would look inwards.
    def inside_out?(rings, _closed)
      a = rings[0]
      n = a.length
      t = unit(sub(rings[1][0], a[0]))
      c = a.inject([0.0, 0.0, 0.0]) { |x, y| add(x, y) }.map { |v| v / n }
      sum = 0.0
      n.times do |j|
        u = sub(a[j], c)
        v = sub(a[(j + 1) % n], c)
        w = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]]
        sum += dot(w, t)
      end
      sum > 0
    end

    # Points of a rail that are part of a curve, where the line across it should be hidden. A step
    # that starts between two of them bends the rail a little as well, and is hidden with them.
    def soft_rings(line)
      pts, cl = line['pts'], line['closed']
      n = pts.length
      least = Math.cos(CURVE * Math::PI / 180)
      bends = (0...n).map do |i|
        next if !cl && (i.zero? || i == n - 1)
        a, b = sub(pts[i], pts[i - 1]), sub(pts[(i + 1) % n], pts[i])
        next :sharp if dot(unit(a), unit(b)) < least
        next :none if dot(unit(a), unit(b)) > 0.99999 # it goes straight on here
        k = dot(unit(plan(a)), unit(plan(b)))
        k < least ? :sharp : k < 0.999999 ? :curve : :straight
      end
      (0...n).map { |i| %i[curve none].include?(bends[i]) || (bends[i] == :straight && [bends[i - 1], bends[(i + 1) % n]].all? { |x| %i[curve none].include?(x) }) }
    end

    # Corners of a curved profile, where the line along the rail should be hidden.
    def soft_edges(outline)
      n = outline.length
      (0...n).map do |i|
        a = unit(sub(outline[i], outline[i - 1]))
        b = unit(sub(outline[(i + 1) % n], outline[i]))
        dot(a, b) > 0.8
      end
    end
  end
end
