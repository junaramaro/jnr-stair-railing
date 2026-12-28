module JNRRailing
  # Reads a railing type from parts the user modelled: rails, posts, balusters and panels of one straight, level
  # piece. In millimetres, with no SketchUp calls.
  # A part is { key:, at: [x, y, z], faces: [[loop, ...], ...], mat:, name:, whole: }. Parts with the same key have the
  # same faces, each moved by its own 'at', so a hundred equal balusters are read once.
  # Inside, u runs along the railing, v goes to the outside and z is up.
  module Parts
    NEAR = 5.0 # mm that counts as touching
    MOST = 12  # shapes in a baluster pattern

    module_function

    def dot(a, b) a[0] * b[0] + a[1] * b[1] end

    # view: the way the user looks, in plan. The side that is seen is the outside.
    # => { type:, shapes: { ref => profile }, comps: { ref => [part, ...] }, found: [text], notes: [text], left: count, dir: }
    # Every shape and comp in the type is a ref, to be given a real name by whoever saves it.
    def read(parts, view)
      raise 'Select the parts of one piece of railing first: its rails, its posts, and its balusters or a panel.' if parts.empty?
      dir = direction(parts, view)
      seen = {}
      sort(parts.map { |q| measure(q, dir, seen) }, dir)
    end

    # ---------- measuring ----------

    # The way the railing runs: that of the longest level edge there is.
    def direction(parts, view)
      level = steep = nil
      parts.uniq { |q| q[:key] }.each do |q|
        q[:faces].each { |f| f.each { |l| l.each_index { |i|
          d = 3.times.map { |k| l[i][k] - l[i - 1][k] }
          flat = Math.hypot(d[0], d[1])
          if d[2].abs <= flat * 0.02 then level = [flat, d] if level.nil? || flat > level[0]
          elsif d[2].abs < flat * 3 then steep = [flat, d] if steep.nil? || flat > steep[0]
          end
        } } }
      end
      raise 'These parts slope. Model the piece level, as on a floor. On a stair the railing follows the slope by itself.' if steep && steep[0] > 300 && steep[0] > (level ? level[0] : 0) * 1.5
      raise 'No rail was found. Select at least one straight, level rail, longer than 300 mm, together with the posts and balusters.' if level.nil? || level[0] < 300
      d = level[1][0, 2].map { |x| x / level[0] }
      # Seen from the outside, a railing runs from left to right.
      dot([d[1], -d[0]], view) > 0 ? d.map { |x| -x } : d
    end

    def measure(q, dir, cache)
      m = cache[q[:key]] ||= shape_of(q[:faces].map { |f| f.map { |l| l.map { |x, y, z| [x * dir[0] + y * dir[1], x * dir[1] - y * dir[0], z] } } })
      u = dot(q[:at], dir)
      v = q[:at][0] * dir[1] - q[:at][1] * dir[0]
      m.merge(part: q, shift: [u, v, q[:at][2]], lo: [m[:lo][0] + u, m[:lo][1] + v, m[:lo][2] + q[:at][2]], hi: [m[:hi][0] + u, m[:hi][1] + v, m[:hi][2] + q[:at][2]])
    end

    # The size of a part, what it can be, and its outline when it is the same all along.
    def shape_of(faces)
      pts = faces.flat_map { |f| f.flat_map { |l| l } }
      lo = 3.times.map { |k| pts.map { |p| p[k] }.min }
      hi = 3.times.map { |k| pts.map { |p| p[k] }.max }
      s = 3.times.map { |k| hi[k] - lo[k] }
      kind = if s[0] > 3 * [s[1], s[2]].max then :rail
             elsif s[2] > 2.5 * [s[0], s[1]].max then :upright
             elsif s[1] < [s[0], s[2]].min * 0.3 && [s[0], s[2]].min > 100 then :panel
             else :small
             end
      out = { lo: lo, hi: hi, size: s, kind: kind, turned: kind == :rail ? s[1] > 60 && !along?(faces) : kind == :small && s[1] > 300 && s[1] > 3 * [s[0], s[2]].max }
      cut = { rail: 0, upright: 2, panel: 0 }[kind]
      return out unless cut
      loops = [0.23, 0.5, 0.77].map { |t| slice(faces, cut, lo[cut] + s[cut] * t + 0.0137) }
      mid = loops[1]
      out[:loop] = mid && widest(mid)
      out[:plain] = loops.all? { |l| l && l.any? && single?(l) } && same?(loops, lo, hi, cut)
      if kind == :panel && out[:plain]
        b = Profile.box(out[:loop])
        out[:plain] = false if Profile.area(out[:loop]).abs < (b[2] - b[0]) * (b[3] - b[1]) * 0.98
      end
      out
    end

    # Whether the long edges of a rail go along the railing, as those of a curved or crooked one do not.
    def along?(faces)
      faces.none? { |f| f.any? { |l| l.each_index.any? { |i| a, b = l[i - 1], l[i]; (b[1] - a[1]).abs > 60 && (b[0] - a[0]).abs > (b[1] - a[1]).abs } } }
    end

    def widest(loops) loops.max_by { |l| Profile.area(l).abs } end

    # One bar, and not several beside each other. What lies inside it is a hollow.
    def single?(loops)
      o = Profile.box(widest(loops))
      loops.all? { |l| b = Profile.box(l); b[0] >= o[0] - 0.1 && b[1] >= o[1] - 0.1 && b[2] <= o[2] + 0.1 && b[3] <= o[3] + 0.1 }
    end

    # The same outline at three places, which is also as wide as the whole part is anywhere.
    def same?(loops, lo, hi, cut)
      all = loops.map { |l| widest(l) }
      a = Profile.area(all[1]).abs
      return false if a < 1
      ks = cut == 0 ? [1, 2] : [1, 0]
      want = ks.map { |k| lo[k] } + ks.map { |k| hi[k] }
      all.all? { |l| (Profile.area(l).abs - a).abs < a * 0.01 && Profile.box(l).zip(want).all? { |x, y| (x - y).abs < 0.6 } } && all.combination(2).all? { |x, y| fits?(x, y) }
    end

    # Every corner of one outline lies on the other one, so a twisted bar is not taken for a straight one.
    def fits?(a, b)
      a.all? { |p| b.each_index.any? { |i| on?(p, b[i - 1], b[i]) } }
    end

    def on?(p, a, b)
      dx, dy = b[0] - a[0], b[1] - a[1]
      n = dx * dx + dy * dy
      t = n < 1e-9 ? 0.0 : [[((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / n, 0.0].max, 1.0].min
      Math.hypot(p[0] - a[0] - dx * t, p[1] - a[1] - dy * t) < 0.6
    end

    # The outlines where a plane across one axis cuts the part: across the railing for a rail ([v, z]), level for an
    # upright ([v, u]). Nil when they do not close, as with loose faces.
    def slice(faces, k, at)
      take = k == 0 ? [1, 2] : [1, 0]
      cuts = faces.flat_map do |f|
        hits = f.flat_map { |l| l.each_index.map { |i|
          a, b = l[i - 1], l[i]
          next if (a[k] - at) * (b[k] - at) >= 0
          t = (at - a[k]) / (b[k] - a[k])
          take.map { |j| a[j] + (b[j] - a[j]) * t }
        }.compact }
        next [] if hits.length < 2
        far = hits.max_by { |p| Math.hypot(p[0] - hits[0][0], p[1] - hits[0][1]) }
        way = [far[0] - hits[0][0], far[1] - hits[0][1]]
        hits.sort_by { |p| dot(p, way) }.each_slice(2).select { |s| s.length == 2 && Math.hypot(s[1][0] - s[0][0], s[1][1] - s[0][1]) > 0.02 }
      end
      close(cuts)
    end

    def close(cuts)
      left = cuts.dup
      out = []
      until left.empty?
        ring = left.shift.dup
        until Math.hypot(ring[-1][0] - ring[0][0], ring[-1][1] - ring[0][1]) < 0.05 && ring.length > 2
          i = left.index { |s| s.any? { |p| Math.hypot(p[0] - ring[-1][0], p[1] - ring[-1][1]) < 0.05 } }
          return nil unless i
          a, b = left.delete_at(i)
          ring << (Math.hypot(a[0] - ring[-1][0], a[1] - ring[-1][1]) < 0.05 ? b : a)
        end
        ring.pop
        out << ring if ring.length > 2
      end
      out
    end

    # ---------- what is what ----------

    def mid(q, k) (q[:lo][k] + q[:hi][k]) / 2 end

    def mean(l) l.inject(0.0, :+) / l.length end

    def sort(list, dir)
      raise 'These parts go round a corner, or a rail is curved. Select one straight piece. At corners the railing makes its own joints.' if list.any? { |q| q[:turned] }
      notes = []
      ups = list.select { |q| q[:kind] == :upright }
      extra, rest = list.select { |q| q[:kind] == :small }.partition { |q| home(q, ups) }
      extra.each { |q| (home(q, ups)[:with] ||= []) << q }
      rails = list.select { |q| q[:kind] == :rail }
      raise 'No rail was found. Select at least one straight, level rail, together with the posts and balusters.' if rails.empty?
      posts, others, bars = uprights(ups)
      whole = posts + others.flat_map { |x| x }
      posts, mids = ends_and_middle([posts] + others, notes) if others.any?
      floor = (whole.any? ? whole : ups.any? ? ups : list).map { |q| ([q] + (q[:with] || [])).map { |x| x[:lo][2] }.min }.min
      if posts.empty?
        ground = floor > 1 && floor <= 500
        notes << "There are no posts, so heights are measured from #{ground ? 'the ground of the model' : 'the lowest point'}."
        floor = 0.0 if ground
      end
      made = { shapes: {}, comps: {} }
      sets = rail_sets(rails, floor, made, notes)
      centre = posts.any? ? mean(posts.map { |q| mid(q, 1) }) : sets[0][:v]
      type = { 'rails' => sets.map { |s| { 'shape' => s[:ref], 'h' => s[:h].round(1), 'off' => tidy(s[:v] - centre), 'n' => s[:n], 'step' => s[:step].round(1), 'mat' => s[:mat].to_s } }, 'corner' => 'mitre' }
      type['post'] = post_part(posts, mids || [], whole, sets, floor, made, notes)
      type.merge!(past(posts, whole, rails, type['post']['up'].to_f > 0))
      type['bal'] = bar_part(bars, whole, sets, floor, made, notes)
      type['fill'] = fill_part(list.select { |q| q[:kind] == :panel }, whole, sets, floor, made, notes)
      odd = (sets.any? { |s| (s[:v] - centre).abs > 1 } || sets.any? { |s| lopsided?(made[:shapes][s[:ref]]) })
      notes << 'Its two sides differ. The side you look at now became the outside.' if odd
      notes << "#{rest.length} other part#{'s were' if rest.length > 1}#{' was' if rest.length == 1} left out, as #{rest.length > 1 ? 'they are' : 'it is'} no rail, post, baluster or panel." if rest.any?
      made.merge(type: type, notes: notes, dir: dir, left: rest.length, count: { rails: sets.map { |s| s[:n] }.inject(:+), posts: whole.length, bars: bars.length, panels: list.count { |q| q[:kind] == :panel } })
    end

    # In tenths, and never less, or there would be one more than the user had.
    def up(v) v - v.round(1) > 0.001 ? (v.round(1) + 0.1).round(1) : v.round(1) end

    def tidy(v) v.abs < 0.6 ? 0.0 : v.round(1) end

    # A cap, a base plate or a ball belongs to the post or baluster that it is on.
    def home(q, ups)
      return nil if q[:size][0] > 400 || q[:size][1] > 400
      ups.select { |p| (0..1).all? { |k| mid(q, k).between?(p[:lo][k] - 1, p[:hi][k] + 1) } && q[:lo][2] < p[:hi][2] + 50 && q[:hi][2] > p[:lo][2] - 50 }.min_by { |p| (mid(p, 0) - mid(q, 0)).abs }
    end

    # Equal ones together: the same thickness, about the same height, and as many things on them.
    def kinds(ups)
      ups.sort_by { |q| q[:lo][0] }.each_with_object([]) do |q, out|
        s = out.find { |l| a = l[0]; (0..1).all? { |k| (a[:size][k] - q[:size][k]).abs < 2 } && (a[:size][2] - q[:size][2]).abs < 15 && (a[:with] || []).length == (q[:with] || []).length && a[:plain] == q[:plain] }
        s ? s << q : out << [q]
      end
    end

    # The space between those of one kind.
    def apart(l) l.length < 2 ? 1e9 : (mid(l[-1], 0) - mid(l[0], 0)) / (l.length - 1) end

    def thick(l) l[0][:size][0] * l[0][:size][1] end

    # => [the posts, other kinds of posts, the balusters]
    def uprights(ups)
      sets = kinds(ups).sort_by { |l| [-thick(l), -l[0][:size][2]] }
      return [[], [], []] if sets.empty?
      if sets.length == 1
        l = sets[0]
        return l.length <= 2 || apart(l) > 400 ? [l, [], []] : [[], [], l]
      end
      a, b = sets
      clear = thick(a) > thick(b) * 1.3 || a[0][:size][2] > b[0][:size][2] + 30 || (apart(a) > 400 && apart(a) > apart(b) * 2)
      return [[], [], ups.sort_by { |q| q[:lo][0] }] unless clear && (a.length <= 2 || apart(a) > 400)
      # Others that stand far apart are posts too: when they go down further than the balusters, or there are none.
      far, bars = sets.drop(1).partition { |l| apart(l) > 400 }
      foot = bars.flatten.map { |q| q[:lo][2] }.min
      others, more = far.partition { |l| foot.nil? || l.map { |q| q[:lo][2] }.min < foot - 10 || thick(l) > bars.map { |x| thick(x) }.max * 2 }
      [a, others, (bars + more).flatten.sort_by { |q| q[:lo][0] }]
    end

    # Of several kinds of posts: the one at both ends, and the one in between. => [posts, posts in between]
    def ends_and_middle(sets, notes)
      all = sets.flat_map { |x| x }.sort_by { |q| q[:lo][0] }
      kind = lambda { |q| sets.index { |l| l.any? { |x| x.equal?(q) } } }
      inner = all[1..-2].map(&kind).uniq
      return [sets[kind[all[0]]], sets[inner[0]]] if kind[all[0]] == kind[all[-1]] && inner.length == 1
      notes << 'The posts differ in a way a type can not hold. It has one kind for the ends and corners, and one for those in between.'
      first = sets[kind[all[0]]]
      rest = sets.reject { |l| l.equal?(first) }.max_by(&:length)
      [first, rest]
    end

    # ---------- rails ----------

    # Equal rails at equal distances are one rail that is repeated. The highest comes first, as it is the handrail.
    def rail_sets(rails, floor, made, notes)
      rows = rails.each_with_object([]) do |q, out|
        s = out.find { |l| a = l[0]; (a[:hi][2] - q[:hi][2]).abs < 2 && (mid(a, 1) - mid(q, 1)).abs < 2 && (1..2).all? { |k| (a[:size][k] - q[:size][k]).abs < 1 } }
        s ? s << q : out << [q]
      end
      rows = rows.map do |l|
        q = l.max_by { |x| x[:size][0] }
        raise 'A rail is not a closed shape, so its outline could not be read. Make each rail one solid group and try again.' unless q[:loop]
        notes << 'A rail is not the same all along. Its outline in the middle was used.' unless q[:plain] || notes.any? { |n| n =~ /all along/ }
        b = Profile.box(q[:loop])
        { ref: outline(made, q[:loop], 'Rail'), h: b[3] + q[:shift][2] - floor, v: (b[0] + b[2]) / 2 + q[:shift][1], mat: common(l), n: 1, step: 120.0 }
      end
      out = []
      rows.group_by { |r| [r[:ref], r[:v].round, r[:mat]] }.each_value do |same|
        same = same.sort_by { |r| r[:h] }
        until same.empty?
          run = same.take(1)
          same.drop(1).each { |r| run.length == 1 || (r[:h] - run[-1][:h] - (run[1][:h] - run[0][:h])).abs < 1 ? run << r : break }
          run = run.take(1) if run.length < 3 || run[1][:h] - run[0][:h] < 10
          out << run[0].merge(n: run.length, step: run.length > 1 ? (run[-1][:h] - run[0][:h]) / (run.length - 1) : 120.0)
          same = same.drop(run.length)
        end
      end
      out = out.sort_by { |r| -top(r) }
      raise "There are #{out.length} different rails, more than a type can hold. Leave some out." if out.length > 30
      raise 'The highest rail is lower than 100 mm. Select the posts together with the rails, so that heights are measured from the floor.' if top(out[0]) < 100
      out
    end

    def top(r) r[:h] + (r[:n] - 1) * r[:step] end

    def common(l) l.map { |q| q[:part][:mat].to_s }.group_by { |m| m }.max_by { |_, x| x.length }[0] end

    # A profile for this outline. The same outline is one profile.
    def outline(made, loop, word)
      pr = Profile.clean('pts' => loop)
      ref = made[:shapes].keys.find { |k| alike?(made[:shapes][k], pr) }
      return ref if ref
      ref = "#{word}|#{made[:shapes].length}"
      made[:shapes][ref] = pr
      ref
    end

    def alike?(a, b)
      a['pts'].length.between?(b['pts'].length - 1, b['pts'].length + 1) && Profile.size(a).zip(Profile.size(b)).all? { |x, y| (x - y).abs < 0.4 } && fits?(a['pts'], b['pts']) && fits?(b['pts'], a['pts'])
    end

    def round?(pr)
      w, h = Profile.size(pr)
      pr['pts'].length > 7 && (w - h).abs < w * 0.06 && pr['pts'].all? { |x, y| (Math.hypot(x - w / 2, y - h / 2) - w / 2).abs < w * 0.05 }
    end

    def lopsided?(pr)
      w, = Profile.size(pr)
      !fits?(pr['pts'], pr['pts'].map { |x, y| [w - x, y] })
    end

    # What people call it.
    def label(pr, word)
      w, h = Profile.size(pr).map { |x| (x * 2).round / 2.0 }.map { |x| x == x.to_i ? x.to_i : x }
      return "#{word} round #{w}" if round?(pr)
      w == h ? "#{word} square #{w}" : "#{word} #{w} x #{h}"
    end

    # ---------- posts, balusters and panels ----------

    # A plain bar is a profile. Anything else, or with a cap or base on it, becomes a component.
    def piece(made, q, word)
      return { 'shape' => outline(made, q[:loop], word) } if q[:plain] && (q[:with] || []).empty? && q[:size].first(2).max <= Profile::SIZE[1]
      ref = "#{word}|c#{made[:comps].length}"
      made[:comps][ref] = [q] + (q[:with] || [])
      { 'comp' => ref }
    end

    def post_part(posts, mids, whole, sets, floor, made, notes)
      return { 'shape' => '', 'comp' => '', 'ends' => false, 'first' => false, 'last' => false, 'max' => 0.0 } if posts.empty?
      q = posts[0]
      p = piece(made, q, 'Post')
      us = whole.map { |x| mid(x, 0) }.sort
      far = us.each_cons(2).map { |a, b| b - a }.max
      notes << 'There is only one post, so they stand up to 1500 mm apart. Change that under Type, Posts.' unless far
      rise = lambda { |x| v = ([x] + (x[:with] || [])).map { |y| y[:hi][2] }.max - floor - top(sets[0]); v > 1 ? v.round(1) : 0.0 }
      other = {}
      if mids.any?
        m = piece(made, mids[0], 'Post')
        other = { 'mid_shape' => m['shape'] || '', 'mid_comp' => m['comp'] || '', 'mid_up' => rise[mids[0]] }
      end
      { 'shape' => p['shape'] || '', 'comp' => p['comp'] || '', 'ends' => true, 'first' => true, 'last' => true, 'corners' => true, 'slopes' => true, 'max' => far ? up(far) : 1500.0,
        'up' => rise[q], 'mat' => common(posts) }.merge(other)
    end

    # How far the handrail goes past the first and the last post: from the side of a post under it, or from the middle of one
    # that it runs through.
    def past(posts, whole, rails, through)
      return {} if posts.empty?
      us = whole.map { |x| mid(x, 0) }
      crown = rails.map { |q| q[:hi][2] }.max
      high = rails.select { |q| crown - q[:hi][2] < 2 }
      half = posts[0][:size][0] / 2
      long = [us.min - high.map { |q| q[:lo][0] }.min, high.map { |q| q[:hi][0] }.max - us.max].map { |x| x > half + 5 ? [(x - (through ? 0 : half)).round(1), 1000.0].min : 0.0 }
      { 'ext' => long[0], 'ext_end' => long[1] }
    end

    def bar_part(bars, whole, sets, floor, made, notes)
      return { 'mode' => 'none' } if bars.empty?
      refs = {}.compare_by_identity # a part holds all its faces, too much to hash
      row = bars.map { |q| refs[kind_of(q, refs, made)] }
      n = (1..MOST).find { |k| row.each_index.all? { |i| row[i] == row[i % k] } }
      if n.nil?
        n = 1
        row = [row.group_by { |r| r }.max_by { |_, l| l.length }[0]]
        notes << 'The balusters differ without a pattern that repeats. The most common one was used.'
      end
      us = bars.map { |q| mid(q, 0) }
      stops = whole.map { |q| mid(q, 0) }.sort
      stops = [us[0]] + stops if stops.empty? || us[0] < stops[0]
      stops += [us[-1]] if us[-1] > stops[-1]
      bays = stops.each_cons(2).map { |a, b| [a, *us.select { |u| u > a + 1 && u < b - 1 }, b] }.select { |l| l.length > 2 }
      bays = [us] if bays.empty? && us.length > 1
      gaps = bays.map { |l| (l[-1] - l[0]) / (l.length - 1) }
      space = gaps.max || 120.0
      notes << 'The balusters are not evenly spaced. In the type they are.' if bays.any? { |l| s = (l[-1] - l[0]) / (l.length - 1); l.each_cons(2).any? { |a, b| (b - a - s).abs > [s * 0.25, 15].max } }
      feet, heads = [bars.map { |q| q[:lo][2] }, bars.map { |q| q[:hi][2] }].map { |l| l.sort[l.length / 2] - floor }
      tall = lambda { |s| Profile.size(made[:shapes][s[:ref]])[1] }
      low = sets.index { |s| feet.between?(s[:h] - tall[s] - NEAR, s[:h] + NEAR) }
      high = sets.index { |s| heads.between?(top(s) - tall[s] - NEAR, top(s) + NEAR) }
      out = { 'mode' => 'space', 'space' => up(space), 'parts' => row.first(n), 'mat' => common(bars) }
      if low then out.merge!('on' => (low + 1).to_s, 'lo' => 0.0)
      else out.merge!('on' => 'floor', 'lo' => tidy(feet))
      end
      if high then out.merge!('to' => high.zero? ? 'top' : (high + 1).to_s, 'hi' => 0.0)
      else out.merge!('to' => 'top', 'hi' => tidy(heads - top(sets[0]) + tall[sets[0]]))
      end
      out['on'] = 'floor' if low && low == high
      out
    end

    def kind_of(q, refs, made)
      key = refs.keys.find { |a| (0..2).all? { |k| (a[:size][k] - q[:size][k]).abs < (k == 2 ? 15 : 1) } && (a[:with] || []).length == (q[:with] || []).length && a[:plain] == q[:plain] && (q[:plain] ? fits?(moved(a), moved(q)) : a[:part][:key] == q[:part][:key] || a[:part][:name] == q[:part][:name]) }
      return key if key
      refs[q] = piece(made, q, 'Bar')
      q
    end

    # An outline with its own corner at zero, to compare two at different places.
    def moved(q) b = Profile.box(q[:loop]); q[:loop].map { |x, y| [x - b[0], y - b[1]] } end

    def fill_part(panels, whole, sets, floor, made, notes)
      return { 'kind' => 'none' } if panels.empty?
      l = panels.group_by { |q| [q[:plain], *q[:size].map { |x| (x / 5).round }] }.values.max_by(&:length)
      q = l[0]
      notes << 'There are different panels. The most common one was used.' if l.length < panels.length
      us = whole.map { |x| mid(x, 0) }
      # The gap is measured from the side of a post, for a panel that has a post on that side.
      thick = whole.empty? ? 0.0 : whole[0][:size].first(2).max / 2
      gaps = panels.flat_map { |x| [us.select { |u| u < x[:lo][0] }.map { |u| x[:lo][0] - u }.min, us.select { |u| u > x[:hi][0] }.map { |u| u - x[:hi][0] }.min] }.compact.map { |g| g - thick }
      inner = us.empty? ? [] : us.sort.each_cons(2).map { |a, b| panels.count { |x| mid(x, 0).between?(a, b) } }
      notes << 'A type has one panel between two posts. Several beside each other become one.' if inner.any? { |c| c > 1 } || (us.empty? && panels.length > 1)
      out = { 't' => [q[:size][1].round(1), 2.0].max, 'gap' => [gaps.min.to_f, 0.0].max.round(1), 'low' => [q[:lo][2] - floor, 0.0].max.round(1), 'high' => [top(sets[0]) - q[:hi][2] + floor, 0.0].max.round(1), 'mat' => common(l) }
      return out.merge('kind' => 'panel') if q[:plain]
      made[:comps]["Panel|c#{made[:comps].length}"] = [q]
      out.merge('kind' => 'comp', 'comp' => made[:comps].keys.last)
    end

    # What was found, in a few words.
    def told(found)
      c, t = found[:count], found[:type]
      n = lambda { |k, w| "#{k} #{w}#{'s' unless k == 1}" }
      out = [n[c[:rails], 'rail']]
      out << (c[:posts] > 0 ? "#{n[c[:posts], 'post']}#{", #{t['post']['max'].round(1).to_s.sub(/\.0\z/, '')} mm apart at most" if c[:posts] > 1}" : 'no posts')
      out << "#{n[c[:bars], 'baluster']}, #{t['bal']['space'].round(1).to_s.sub(/\.0\z/, '')} mm apart at most" if c[:bars] > 0
      out << n[c[:panels], 'panel'] if c[:panels] > 0
      out
    end
  end
end
