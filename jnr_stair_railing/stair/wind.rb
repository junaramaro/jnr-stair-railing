module JNRStair
  # Spiral stairs and winders from a few numbers. They become outlines, one for each step, and from there on
  # they are the same as a stair made from faces. Millimetres, no SketchUp calls.
  #
  # In a stair's settings: 'wind' => { 'kind' => 'spiral', 'L' or 'U', 'way' => 'left' or 'right',
  # 'inner' => mm of room at the inside, 'turn' => degrees or 0, 'winders' => steps in each corner,
  # 'before' => straight steps before the first corner or -1, 'between' => straight steps between two corners,
  # 'column' => true or false }. 0 and -1 mean: worked out here.
  module Wind
    K = Kernel
    KINDS = %w[spiral L U].freeze
    LIMITS = { 'inner' => [50, 5000], 'turn' => [0, 1800], 'winders' => [2, 6], 'before' => [-1, 100], 'between' => [0, 50] }.freeze
    START = { 'kind' => 'spiral', 'way' => 'left', 'inner' => 100.0, 'turn' => 0.0, 'winders' => 3, 'before' => -1, 'between' => 0, 'column' => true }.freeze
    ARC = 9.0 # degrees between the corners of a round edge

    module_function

    def clean(h)
      w = START.merge((h || {}).select { |k, _| START.key?(k) })
      LIMITS.each { |k, (a, b)| v = Float(w[k]) rescue START[k]; w[k] = [[v, a].max, b].min }
      %w[winders before between].each { |k| w[k] = w[k].round }
      %w[inner turn].each { |k| w[k] = w[k].to_f }
      w['kind'] = 'spiral' unless KINDS.include?(w['kind'])
      w['way'] = 'left' unless w['way'] == 'right'
      w['column'] = w['column'] ? true : false
      w
    end

    # How many steps can be stood on: the floor is the last one, unless the stair makes that itself.
    def treads(spec, type) K.solve(type.merge('mode' => 'fit'), spec['height'])[0] - (K.last?(spec, type) ? 0 : 1) end

    def width(spec, type) spec['width'].to_f > 0 ? spec['width'].to_f : type['width'] end

    # The settings with new outlines. Nothing for other stairs.
    def fresh(spec, type)
      return spec unless spec['wind']
      w = clean(spec['wind'])
      list = steps(w, width(spec, type), K.going_of(spec, type), treads(spec, type))
      spec.merge('wind' => w, 'shape' => (spec['shape'] || {}).merge('body' => K.built?(type) ? 'treads' : 'slab', 'steps' => list))
    end

    def steps(w, wide, going, n, turn = 0.0)
      w = w.merge('turn' => turn) if turn > 0
      raise 'Too low for a winding stair. It needs at least two steps.' if n < 2
      raise "That is #{n} steps. The most for one stair is #{Shape::MOST}." if n > Shape::MOST
      polys = w['kind'] == 'spiral' ? spiral(w, wide, going, n) : corners(w, wide, going, n)
      polys = polys.map { |p| p.map { |x, y| [x, -y] } } if w['way'] == 'right'
      list = Shape.clean(polys).map { |p| { 'p' => p, 'land' => false } }
      # The first front and the last back are known here, and need no guessing: an outline goes along the outside
      # first, and then back along the inside.
      a, b = polys[0], polys[-1]
      list[0]['in'] = [a[0], a[-1]]
      list[-1]['out'] = [b[b.length / 2 - 1], b[b.length / 2]]
      list
    end

    # The same steps, narrower on the left and on the right, all at their own place. For the steps between stringers,
    # and for the middle of a stringer itself.
    def inside(spec, type, left, right)
      w = spec['wind']
      wide = width(spec, type) - left - right
      raise 'There is no room between the stringers. Make the stair wider or the stringers thinner.' if wide < 100
      near, far = w['way'] == 'right' ? [right, left] : [left, right]
      list = steps(w.merge('inner' => w['inner'] + near), wide, K.going_of(spec, type), treads(spec, type), turn(spec, type))
      by = (far - near) / 2 * (w['way'] == 'right' ? -1 : 1)
      spec.merge('shape' => spec['shape'].merge('steps' => list.map { |s| s.merge(%w[p in out].select { |k| s[k] }.map { |k| [k, s[k].map { |x, y| [x, y + by] }] }.to_h) }))
    end

    # How far a spiral turns, when that is left to the run depth.
    def turn(spec, type)
      return 0.0 unless spec['wind']['kind'] == 'spiral'
      sizes(spec['wind'], width(spec, type), K.going_of(spec, type), treads(spec, type))['turn']
    end

    # What was worked out, for the panel: how far it turns, and the steps before, in and after the corners.
    def sizes(w, wide, going, n)
      if w['kind'] == 'spiral'
        mid = w['inner'] + wide / 2
        turn = w['turn'] > 0 ? w['turn'] : [n * going / mid * 180 / Math::PI, LIMITS['turn'][1]].min
        return { 'turn' => turn, 'going' => turn * Math::PI / 180 * mid / n, 'narrow' => turn * Math::PI / 180 * w['inner'] / n, 'across' => 2 * (w['inner'] + wide) }
      end
      bends = w['kind'] == 'U' ? 2 : 1
      k = bends * w['winders'] + (bends - 1) * w['between']
      raise "#{n} steps are too few for this: the corner#{'s' if bends > 1} alone take#{'s' if bends == 1} #{k}. Make the stair higher, or use fewer steps in the corner#{'s' if bends > 1}." if k > n
      before = w['before'] < 0 ? (n - k) / 2 : [w['before'], n - k].min
      { 'before' => before, 'after' => n - k - before, 'narrow' => w['inner'] * Math.tan(Math::PI / 2 / w['winders']), 'gap' => 2 * w['inner'] + w['between'] * going }
    end

    # The way it goes at the start is +x, and the middle of the first riser is at the origin. It turns left.
    def spiral(w, wide, going, n)
      a = sizes(w, wide, going, n)['turn'] * Math::PI / 180 / n
      raise 'It turns too fast. Make it turn less, or give it more room at the inside.' if a > Math::PI / 2
      r = [w['inner'], w['inner'] + wide]
      c = [0.0, r[0] + wide / 2]
      cut = [(a * 180 / Math::PI / ARC).ceil, 1].max
      at = lambda { |rad, t| [c[0] + rad * Math.sin(t), c[1] - rad * Math.cos(t)] }
      Array.new(n) do |i|
        t = (0..cut).map { |k| (i + k.to_f / cut) * a }
        t.map { |x| at[r[1], x] } + t.reverse.map { |x| at[r[0], x] }
      end
    end

    # Straight steps with corners between them. The steps of a corner fan out from a point just outside the
    # inside corner, so that none of them comes to a sharp end.
    def corners(w, wide, going, n)
      s = sizes(w, wide, going, n)
      e = w['inner']
      pos, d = [0.0, 0.0], [1.0, 0.0]
      out = []
      straight = lambda do |k|
        k.times do
          l = K.left(d)
          a, b = pos, K.add(pos, d, going)
          out << [K.add(a, l, -wide / 2), K.add(b, l, -wide / 2), K.add(b, l, wide / 2), K.add(a, l, wide / 2)]
          pos = b
        end
      end
      bend = lambda do
        l = K.left(d)
        hub = K.add(pos, l, wide / 2 + e)
        at = lambda { |a, b, m| K.add(K.add(hub, l, -a * m), d, b * m) } # a: across the stair, b: along it
        ray = lambda { |t| c, z = Math.cos(t), Math.sin(t); m = [c, z].max; [c / m, z / m] }
        k = w['winders']
        k.times do |i|
          t = [i, i + 1].map { |j| Math::PI / 2 * j / k }
          line = [ray[t[0]]]
          line << [1.0, 1.0] if t[0] < Math::PI / 4 - 1e-6 && t[1] > Math::PI / 4 + 1e-6
          line << ray[t[1]]
          out << line.map { |a, b| at[a, b, e + wide] } + line.reverse.map { |a, b| at[a, b, e] }
        end
        pos = K.add(hub, d, e + wide / 2)
        d = l
      end
      straight.call(s['before'])
      bend.call
      if w['kind'] == 'U'
        straight.call(w['between'])
        bend.call
      end
      straight.call(s['after'])
      out
    end

    # The round post in the middle of a spiral: its place, radius and height, or nil.
    def column(spec, lay, type)
      w = spec['wind']
      return unless w && w['kind'] == 'spiral' && w['column']
      { 'at' => [0.0, (w['inner'] + width(spec, type) / 2) * (w['way'] == 'right' ? -1 : 1)], 'r' => w['inner'], 'h' => lay['height'] }
    end
  end
end
