module JNRRailing
  # A railing on a drawn line stands beside that line, where the surface can be lower, higher or sloping.
  # Its posts, and balusters that stand on the floor, are set on what is really there, looking straight
  # down. A stair is known exactly, so railings on stairs do not need this. The user can also pick a face,
  # at any distance. Then the posts over it are made longer or shorter to stand on it. In a railing's record
  # 'ground' => false keeps the posts at the line, or a hash holds the face: 'plane', 'loop' (its outline
  # in plan), 'face' and 'fpath', in the railing's own axes.
  module Ground
    UP = 250.0    # looks from this far above the line, mm
    DOWN = 500.0  # and no further down than this: anything lower is another floor
    MOST = 400    # balusters, to stay quick in heavy models

    module_function

    def on?(spec, type) spec['source']['kind'] == 'path' && spec['ground'] != false && type['drop'].to_f <= 0 end
    def picked(spec) spec['ground'].is_a?(Hash) && spec['ground']['plane'] ? spec['ground'] : nil end

    def fit(model, group, spec, type, layout, sizes, host = nil)
      face = picked(spec)
      look = on?(spec, type) && model.respond_to?(:raytest) && model.active_path.nil?
      tr = look ? world(model, group) : nil
      return layout unless tr || face
      steps = face && host ? Trace.parts(host).reject { |q| q['u'] && q['u'].any? { |v| v.abs > 1e5 } } : []
      layout['stood'] = 0
      down = DOWN + [spec['lift'].to_f + type['lift'].to_f, 0].max
      feet = layout['posts'].map { |v| [v, Kernel.post_size(type, sizes, v['mid'])] }
      bars = type['bal']['on'] == 'floor' && layout['bars'].length <= MOST ? layout['bars'] : []
      feet += bars.map { |v| [v, sizes[(p = type['bal']['parts'][v['part']])['shape'] || p['comp']], p['comp']] }
      feet.each do |v, size, whole|
        size ||= [40.0, 40.0]
        if face && Trace.outside(face['loop'], v['p']) < 1
          # What stands on the stair itself stays there.
          next if steps.any? { |q| Trace.away(q, v['p']) < 1 }
          layout['stood'] += 1
          z0, m = on_plane(face['plane'], v, size)
        elsif tr then z0, m = foot(v, size) { |x, y, z| below(model, group, tr, [x, y, z + UP], UP + down) }
        else next
        end
        next if z0.nil? || v['z1'] - z0 < 50
        v['z0'] = z0 - (whole ? m.abs * size[0] / 2 : 0.0)
        v['m0'] = whole ? 0.0 : m
      end
      layout
    end

    # A line has no inside of its own. The railing goes to the side that has a floor at the height of the line:
    # on the platform, not beside it. Returns the record, turned to the other side when that one is better.
    def best_side(model, spec, type, tr)
      return spec unless model.respond_to?(:raytest) && type['offset'].abs > 0.1 && !spec['source']['center']
      other = spec.merge('source' => spec['source'].merge('flip' => !spec['source']['flip']))
      a, b = [spec, other].map { |s| floor_under(model, s, type, tr) }
      b > a + 0.02 ? other : spec
    end

    # 1 when there is a floor right at the line all along that side, 0 when there is none at all.
    def floor_under(model, spec, type, tr)
      src = spec['source']
      off = (type['offset'] + spec['aside'].to_f) * (src['flip'] ? -1 : 1)
      list = Kernel.pieces(Kernel.drawn_path(src['pts'], src['closed']), off, src['closed'] ? true : false)
      return 0.0 if list.empty?
      step = [(list.length / 20.0).ceil, 1].max
      found = list.each_slice(step).map(&:first).flat_map do |c|
        [0.2, 0.5, 0.8].map do |t|
          z = Kernel.line_at(c, c[:len] * t)
          h = below(model, nil, tr, Kernel.spot(c, c[:len] * t) + [z + UP], UP + DOWN)
          h ? 1 - (h - z).abs / 1000 : 0.0
        end
      end
      found.inject(:+) / found.length
    rescue RuntimeError
      0.0 # too tight a corner for that side
    end

    # The same on a picked face.
    # way: -1 for a foot, 1 for a top. It goes in a little where the face falls across it.
    def on_plane(plane, v, size, way = -1)
      o, n = plane
      z = o[2] - (n[0] * (v['p'][0] - o[0]) + n[1] * (v['p'][1] - o[1])) / n[2]
      across = (-n[0] * v['d'][1] + n[1] * v['d'][0]) / n[2]
      [z + way * across.abs * size[0] / 2, -(n[0] * v['d'][0] + n[1] * v['d'][1]) / n[2]]
    end

    # A face to stand on, for the record.
    def record(face, where, group, why = 'nothing can stand on it')
      pl = Ends.local(Ends.plane(face, where), group.transformation)
      raise "That face is upright, so #{why}." if pl[1][2].abs < 0.2
      back = group.transformation.inverse
      { 'plane' => pl, 'loop' => face.outer_loop.vertices.map { |v| Ends.mm(v.position.transform(where).transform(back))[0, 2] } }
    end

    # The record with the picked face where it is now, or nil when nothing moved.
    def news(model, g, spec)
      face = picked(spec)
      now = face && moved(model, g, face)
      now ? spec.merge('ground' => now) : nil
    end

    # A picked face where it is now, or nil when it did not move.
    def moved(model, g, face)
      f, where = Ends.found(model, g.parent, face)
      return nil unless f
      now = record(f, where, g).merge('face' => face['face'], 'fpath' => face['fpath'])
      flat = lambda { |r| (r['plane'].flatten + r['loop'].flatten).map(&:to_f) }
      a, b = flat[face], flat[now]
      a.length == b.length && a.zip(b).all? { |x, y| (x - y).abs < 0.05 } ? nil : now
    rescue RuntimeError
      nil
    end

    # Where a foot of this size stands: [height in its middle, slope along the railing]. It goes in a little
    # where the surface also falls across it, so that it leaves no gap. Asks for the height at a place.
    def foot(v, size)
      z = v['z0']
      at = lambda { |across, along| [v['p'][0] + v['d'][0] * along - v['d'][1] * across, v['p'][1] + v['d'][1] * along + v['d'][0] * across, z] }
      mid = yield(*at[0.0, 0.0])
      return nil if mid.nil?
      w, l = size[0] * 0.48, size[1] * 0.48
      # A corner that finds something much lower or higher is past an edge, and does not count.
      near = [w, l].max * 1.2 + 5
      four = [[-w, -l], [w, -l], [-w, l], [w, l]].map { |x, y| (h = yield(*at[x, y])) && (h - mid).abs <= near ? [y, h] : nil }.compact
      back, front = four.partition { |y, _| y < 0 }.map { |s| s.empty? ? nil : s.map(&:last).inject(:+) / s.length }
      m = back && front ? (front - back) / (2 * l) : front ? (front - mid) / l : back ? (mid - back) / l : 0.0
      [([[0.0, mid]] + four).map { |y, h| h - m * y }.min, m]
    end

    # The height, in the railing's own axes, of the first thing under a place that is no railing.
    def below(model, group, tr, p, reach)
      from = Builder.pt(p).transform(tr)
      dir = Geom::Vector3d.new(0, 0, -1)
      left = reach * MM
      12.times do
        hit = model.raytest([from, dir], true)
        return nil if hit.nil?
        left -= from.distance(hit[0])
        return nil if left < 0
        return hit[0].transform(tr.inverse).z / MM unless hit[1].any? { |e| e == group || Store.railing?(e) }
        from = hit[0].offset(dir, 0.01)
      end
      nil
    end

    # The railing's place in the model, also inside other groups. Nil when it is there more than once.
    def world(model, group)
      tr = group.transformation
      home = group.parent
      20.times do
        return tr if home == model
        one = home.respond_to?(:instances) ? home.instances : []
        return nil unless one.length == 1
        tr = one[0].transformation * tr
        home = one[0].parent
      end
      nil
    end
  end
end
