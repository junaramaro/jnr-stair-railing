module JNRStair
  # A cross-section drawn by the user, in millimetres. x runs to the front,
  # y is up, and the lower back corner of its box is at 0, 0. No SketchUp calls here.
  # { 'pts' => [[x, y], ...], 'holes' => [[[x, y], ...], ...], 'v' => 1 }
  module Profile
    MAX_POINTS = 48
    SIZE = [1.0, 2000.0].freeze
    ANCHORS = %w[tb tc tf mb mc mf bb bc bf].freeze # top/middle/bottom, back/centre/front

    module_function

    def arc(cx, cy, r, from, to, n)
      (0..n).map { |i| a = (from + (to - from) * i / n.to_f) * Math::PI / 180; [cx + r * Math.cos(a), cy + r * Math.sin(a)] }
    end

    STARTER_SHAPES = {
      'Nosing bullnose 40 x 30' => lambda { [[0, 0]] + arc(25, 15, 15, -90, 90, 10) + [[0, 30]] },
      'Nosing square 40 x 30' => lambda { [[0, 0], [40, 0], [40, 30], [0, 30]] },
      'Nosing bevel 40 x 30' => lambda { [[0, 0], [25, 0], [40, 15], [40, 30], [0, 30]] },
      'Nosing metal L 50 x 30' => lambda { [[0, 27], [47, 27], [47, 0], [50, 0], [50, 30], [0, 30]] },
      'Ground edge 350 x 300' => lambda { [[150, 0], [350, 0], [350, 300], [0, 300]] },
      'Kerb 105 x 100' => lambda { [[0, 0], [100, 0], [100, 105], [0, 105]] },
      'Rail round 42' => lambda { arc(21, 21, 21, 0, 345, 23) },
      'Rail handrail 60 x 50' => lambda { [[10, 0], [50, 0], [50, 15]] + arc(45, 35, 15, 0, 90, 5) + arc(15, 35, 15, 90, 180, 5) + [[10, 15]] },
      'Channel 250 x 80' => lambda { [[0, 0], [80, 0], [80, 12], [10, 12], [10, 238], [80, 238], [80, 250], [0, 250]] },
      'Tube 200 x 100' => lambda { [[0, 0], [100, 0], [100, 200], [0, 200]] },
      'Beam I 200 x 100' => lambda { [[0, 0], [100, 0], [100, 9], [53, 9], [53, 191], [100, 191], [100, 200], [0, 200], [0, 191], [47, 191], [47, 9], [0, 9]] },
      'Rail flat bar 50 x 10' => lambda { [[0, 0], [10, 0], [10, 50], [0, 50]] }
    }.freeze

    def starters
      @starters ||= STARTER_SHAPES.map { |k, f| [k, clean('pts' => f.call)] }.to_h
    end

    def area(p)
      p.each_with_index.map { |b, i| a = p[i - 1]; a[0] * b[1] - a[1] * b[0] }.inject(0.0, :+) / 2
    end

    def box(p)
      xs = p.map(&:first)
      ys = p.map(&:last)
      [xs.min, ys.min, xs.max, ys.max]
    end

    def size(pr)
      b = box(pr['pts'])
      [b[2] - b[0], b[3] - b[1]]
    end

    # Checks and tidies a profile. Raises a message that can be shown to the user.
    def clean(h)
      raise 'This is not a profile.' unless h.is_a?(Hash) && h['pts'].is_a?(Array)
      loops = [h['pts']] + (h['holes'].is_a?(Array) ? h['holes'] : [])
      loops = loops.map do |l|
        l.map do |q|
          v = [Float(q[0]), Float(q[1])]
          raise 'The profile has a bad point.' if v.any? { |c| c.nan? || c.infinite? }
          v
        end
      end
      b = box(loops[0]) if loops[0].length > 2
      raise 'The profile needs at least three corners.' unless b
      w = b[2] - b[0]
      t = b[3] - b[1]
      raise 'The profile is too thin to use.' if [w, t].min < SIZE[0]
      raise "The profile is #{(([w, t].max) / 1000).round(1)} m across. Draw it at its real size, up to 2 m." if [w, t].max > SIZE[1]
      loops = loops.map { |l| simplify(l.map { |x, y| [x - b[0], y - b[1]] }) }
      raise 'The profile has no area.' if loops[0].length < 3 || area(loops[0]).abs < 1
      raise 'The profile crosses itself.' if crossed?(loops[0])
      out = loops[0]
      out = out.reverse if area(out) < 0
      holes = loops[1..-1].select { |l| l.length > 2 && area(l).abs >= 1 }.map { |l| area(l) > 0 ? l.reverse : l }
      r = lambda { |l| l.map { |x, y| [x.round(3), y.round(3)] } }
      h.merge('pts' => r[out], 'holes' => holes.map(&r), 'v' => h['v'] || 1)
    end

    def dist(p, a, b)
      dx = b[0] - a[0]
      dy = b[1] - a[1]
      n = Math.hypot(dx, dy)
      return Math.hypot(p[0] - a[0], p[1] - a[1]) if n < 1e-9
      ((p[0] - a[0]) * dy - (p[1] - a[1]) * dx).abs / n
    end

    def thin(l, tol)
      return l if l.length < 3
      i = (1..l.length - 2).max_by { |k| dist(l[k], l[0], l[-1]) }
      return [l[0], l[-1]] if dist(l[i], l[0], l[-1]) <= tol
      thin(l[0..i], tol)[0..-2] + thin(l[i..-1], tol)
    end

    # Fewer points means a lighter model. Corners stay; long curves get slightly coarser.
    def simplify(l)
      l = l.each_with_object([]) { |q, o| o << q if o.empty? || Math.hypot(q[0] - o[-1][0], q[1] - o[-1][1]) > 0.1 }
      l.pop if l.length > 1 && Math.hypot(l[0][0] - l[-1][0], l[0][1] - l[-1][1]) <= 0.1
      return l if l.length < 4
      far = (0...l.length).max_by { |k| Math.hypot(l[k][0] - l[0][0], l[k][1] - l[0][1]) }
      tol = 0.02
      loop do
        out = thin(l[0..far], tol)[0..-2] + thin(l[far..-1] + [l[0]], tol)[0..-2]
        # The starting point itself may lie on a straight side.
        out.shift if out.length > 3 && dist(out[0], out[-1], out[1]) <= 0.02
        return out if out.length <= MAX_POINTS
        tol *= 1.6
      end
    end

    def crossed?(p)
      n = p.length
      o = lambda { |a, b, c| (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]) }
      (0...n).any? do |i|
        a = p[i]
        b = p[(i + 1) % n]
        (i + 2...n).any? do |j|
          next false if i.zero? && j == n - 1
          c = p[j]
          d = p[(j + 1) % n]
          o[a, b, c] * o[a, b, d] < -1e-6 && o[c, d, a] * o[c, d, b] < -1e-6
        end
      end
    end

    def change(pr)
      clean(pr.merge('pts' => pr['pts'].map { |q| yield(*q) }, 'holes' => (pr['holes'] || []).map { |l| l.map { |q| yield(*q) } }))
    end

    def flip(pr) change(pr) { |x, y| [-x, y] } end
    def turn(pr) change(pr) { |x, y| [-y, x] } end

    def resize(pr, w, h)
      a, b = size(pr)
      change(pr) { |x, y| [x * w / a, y * h / b] }
    end

    # Outline moved so that the chosen point of its box sits at ox, oy.
    def placed(pr, anchor, ox, oy)
      w, h = size(pr)
      a = ANCHORS.include?(anchor) ? anchor : 'tb'
      dx = { 'b' => 0, 'c' => w / 2, 'f' => w }[a[1]]
      dy = { 't' => h, 'm' => h / 2, 'b' => 0 }[a[0]]
      [pr['pts'], *(pr['holes'] || [])].map { |l| l.map { |x, y| [x - dx + ox, y - dy + oy] } }
    end
  end
end
