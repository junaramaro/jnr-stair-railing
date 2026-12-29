module JNRRailing
  # An opening in a railing, between two points. With a gate in it, if wanted.
  module Gap
    ROOM = 15.0   # between a gate and the post beside it
    FLOOR = 30.0  # under a gate
    WIDE = 300.0  # the narrowest gate

    module_function

    # All the places of a railing: { pts:, at: distance to every point, long: }, in its own axes.
    def ways(lines)
      lines.map do |l|
        at = [0.0]
        l.each_cons(2) { |a, b| at << at[-1] + Kernel.len(Kernel.sub(b, a)) }
        { pts: l, at: at, long: at[-1], round: l.length > 3 && Kernel.len(Kernel.sub(l[0], l[-1])) < 0.6 }
      end
    end

    # The point so far along a line, and the part it is on.
    def spot(way, t)
      t = [[t, 0.0].max, way[:long]].min
      i = (0..way[:pts].length - 2).find { |k| t <= way[:at][k + 1] + 1e-6 } || way[:pts].length - 2
      a, b = way[:pts][i], way[:pts][i + 1]
      n = way[:at][i + 1] - way[:at][i]
      [Kernel.add(a, Kernel.sub(b, a), n < 1e-6 ? 0.0 : (t - way[:at][i]) / n), i]
    end

    # The lines that stay when a piece of one of them goes. What is too short to be a railing goes too.
    def without(lines, nth, from, to)
      way = ways(lines)[nth]
      a, i = spot(way, from)
      b, j = spot(way, to)
      left = way[:pts][0..i] + [a]
      right = [b] + way[:pts][(j + 1)..-1]
      parts = way[:round] ? [right + left.drop(1)] : [left, right]
      parts = parts.map { |p| p.each_with_object([]) { |q, o| o << q if o.empty? || Kernel.len(Kernel.sub(q, o[-1])) > 0.6 } }
      parts = parts.select { |p| p.length > 1 && p.each_cons(2).map { |u, v| Kernel.len(Kernel.sub(v, u)) }.inject(:+) > 60 }
      lines.each_with_index.flat_map { |l, k| k == nth ? parts : [l] }
    end

    # Whether a gate can hang there: on one straight, level part.
    def level?(way, from, to)
      a, i = spot(way, from)
      b, = spot(way, to)
      mid = way[:pts][i + 1..-1].zip(way[:at][i + 1..-1]).select { |_, t| t > from + 0.5 && t < to - 0.5 }.map(&:first)
      return false if (a[2] - b[2]).abs > 1
      d = Kernel.unit(Kernel.sub(b, a))
      mid.all? { |p| (p[2] - a[2]).abs < 1 && Kernel.dot(Kernel.unit(Kernel.sub(p, a)), d) > 0.99999 }
    end

    # The gate has the look of its railing: the same rails and filling, between two posts of its own.
    def gate_type(type)
      t = JSON.parse(JSON.generate(type))
      t = t.merge('ext' => 0.0, 'ext_end' => 0.0, 'tip_a' => 'straight', 'tip_b' => 'straight', 'drop' => 0.0)
      t['rails'].each { |r| r['h'] = [r['h'] - FLOOR, 20.0].max }
      post = t['post']
      shape = post['shape'].to_s.empty? ? 'Post square 50' : post['shape']
      t['post'] = post.merge('shape' => shape, 'comp' => '', 'mid_shape' => '', 'mid_comp' => '', 'ends' => true, 'first' => true, 'last' => true, 'corners' => false, 'slopes' => false, 'max' => 0.0, 'stand' => 'land')
      t['bal']['mode'] = 'space' if t['bal']['mode'] == 'tread'
      t['wall'] = { 'fix' => false }
      Kernel.clean_type(t)
    end

    # Takes the piece out, and hangs the gate. One undo step.
    def make(model, g, nth, from, to, gate)
      spec = Store.spec(g)
      type = Store.type_of(model, g, spec)
      lines = PathEdit.lines(model, g, spec)
      way = ways(lines)[nth]
      rest = without(lines, nth, from, to)
      raise 'Nothing would be left of this railing. To remove it, select it and press Delete.' if rest.empty?
      raise 'A gate needs a level, straight place. Press Tab for an opening without a gate.' if gate && !level?(way, from, to)
      # Whatever is wrong is found before anything is touched.
      room(model, type, way, from, to) if gate
      new, moved = PathEdit.loosen(spec, PathEdit.renew(model, g, spec, rest.map { |p| { pts: p, closed: false } }), model, g)
      before, after = [spec, new].map { |s| Builder.lay(model, g, s, type)[0]['list'].map { |c| c[:seg] }.compact.max }
      lost = before != after && ((spec['cuts'] || []) + (spec['joins'] || [])).any?
      new = new.merge('cuts' => [], 'joins' => []) if lost
      done = Builder.operation(model, gate ? 'Gate in railing' : 'Opening in railing') do
        Builder.build(g, new, type)
        hang(model, g, spec, type, way, from, to) if gate
        true
      end
      done && [spec['source']['line'] && 'It is no longer tied to the drawn line it was made from.', lost && 'Its split and joined rails were put back.', moved && 'The end you moved is no longer trimmed.'].select { |x| x }
    end

    # How far a gate stays from both ends of the opening, and how wide it is.
    def room(model, type, way, from, to, own = gate_type(type))
      half = lambda { |t| (Kernel.post_size(Store.drawn(model, t), Store.sizes(model, t)) || [0.0, 0.0])[1] / 2 }
      off = ROOM + half[type] + half[own]
      wide = Kernel.len(Kernel.sub(spot(way, to)[0], spot(way, from)[0])) - 2 * off
      raise "That is too narrow for a gate. It needs #{(WIDE + 2 * off).ceil} mm. Press Tab for an opening without a gate." if wide < WIDE
      [off, wide]
    end

    def hang(model, g, spec, type, way, from, to)
      a, = spot(way, from)
      d = Kernel.unit(Kernel.sub(spot(way, to)[0], a))
      name, own = known(model, spec['type'], gate_type(type))
      off, wide = room(model, type, way, from, to, own)
      src = spec['source']
      flip = src['kind'] == 'stair' ? src['side'] == 'left' : src['flip'] ? true : false
      s = { 'type' => name, 'skip' => [], 'ground' => false, 'lift' => spec['lift'].to_f + FLOOR, 'aside' => spec['aside'].to_f,
            'source' => { 'kind' => 'path', 'pts' => [[0.0, 0.0, 0.0], Kernel.add([0.0] * 3, d, wide)], 'closed' => false, 'flip' => flip }.merge(src['center'] ? { 'center' => true } : {}) }
      tr = Builder.upright(g.transformation)
      at = Geom::Transformation.axes(Builder.pt(Kernel.add(a, d, off)).transform(tr), tr.xaxis, tr.yaxis, tr.zaxis)
      gate = Builder.create(model, s, own, at)
      gate.name = "#{g.name} gate"
      gate
    end

    # The gate type of this railing type, made the first time only.
    def known(model, base, own)
      types = Store.types(model)
      name = "#{base.sub(/ gate\z/, '')} gate"
      return [name, types[name]] if types[name]
      Store.save_types(model, types.merge(name => own))
      [name, Store.types(model)[name]]
    end
  end

  # Two clicks on a railing: where the opening starts and where it ends.
  class GapTool
    include Told
    CLOSE = 40 # pixels

    def initialize(group, gate = true)
      @group = group
      @gate = gate
    end

    def activate
      JNRRailing.tool = self
      @ip = Sketchup::InputPoint.new
      @wide = 900.0
      update
      status
      Sketchup.active_model.active_view.invalidate
    end

    def update
      @problem = @from = @hot = nil
      return Sketchup.active_model.select_tool(nil) unless Store.railing?(@group)
      @raw = now
      @ways = Gap.ways(PathEdit.lines(@group.model, @group, Store.spec(@group)))
    rescue RuntimeError => e
      @ways = []
      @problem = e.message
    end

    def now() [@group.get_attribute(DICT, 'spec'), @group.transformation.to_a] end
    def stale?() !Store.railing?(@group) || @raw != now end
    def panel_state() state(@gate ? 'Gate in a railing' : 'Opening in a railing') end

    def hint
      return @problem if @problem
      what = @gate ? 'gate' : 'opening'
      return "Click where the #{what} ends, or type its width. #{"It is #{span.round} mm wide now." if span > 1}".strip if @from
      "#{"#{@done} " if @done}Click on the railing where the #{what} should start."
    end

    def keys_text() "Tab = #{@gate ? 'only an opening' : 'with a gate'}   Esc = #{@from ? 'start again' : 'done'}" end
    def span() @from && @hot ? (@hot[1] - @from[1]).abs : 0.0 end

    def onMouseMove(_f, x, y, view)
      update if stale?
      return unless Store.railing?(@group)
      @hot = find(view, x, y)
      Sketchup.vcb_label = 'Width'
      Sketchup.vcb_value = @from ? (span * MM).to_l.to_s : ''
      status
      view.invalidate
    end

    # The place on the railing's line nearest to the cursor: [line, distance along it]. A corner or an edge of
    # something is taken as it is, and so is the end of a part.
    def find(view, x, y)
      tr = @group.transformation
      ray = view.pickray(x, y)
      @ip.pick(view, x, y)
      hit = @ip.valid? && (@ip.vertex || @ip.edge) && @ip.instance_path.to_a.none? { |e| e == @group }
      best = @ways.each_with_index.flat_map do |w, n|
        next [] if @from && @from[0] != n
        w[:pts].each_cons(2).each_with_index.map do |(a, b), i|
          p, q = [a, b].map { |c| Builder.pt(c).transform(tr) }
          v = q - p
          next if v.length < 0.01
          on = hit ? @ip.position.project_to_line([p, v]) : Geom.closest_points([p, v], ray)[0]
          t = [[(on - p).dot(v.normalize).to_f, 0.0].max, v.length.to_f].min
          c = p.offset(v, t)
          s = view.screen_coords(c)
          # The rail is above the line, so what is over it counts as well.
          up = view.screen_coords(c.offset(Z_AXIS, 900 * MM))
          [away(s, up, x, y), [n, w[:at][i] + t / MM]]
        end.compact
      end.min_by(&:first)
      return unless best && (best[0] < CLOSE || @from)
      n, t = best[1]
      t = [0.0, @ways[n][:long]].find { |e| (e - t).abs < 30 } || t
      [n, hit ? t : (t / 10).round * 10.0 > @ways[n][:long] ? t : (t / 10).round * 10.0]
    end

    def away(p, q, x, y)
      v = [q.x - p.x, q.y - p.y]
      k = v[0]**2 + v[1]**2
      t = k < 1e-6 ? 0.0 : [[((x - p.x) * v[0] + (y - p.y) * v[1]) / k, 0.0].max, 1.0].min
      Math.hypot(p.x + v[0] * t - x, p.y + v[1] * t - y)
    end

    def onLButtonDown(_f, x, y, view)
      onMouseMove(0, x, y, view)
      return unless @hot
      @problem = nil
      @from ? finish(@hot[1]) : @from = @hot
      status
      view.invalidate
    end

    def settings_bar
      model = Sketchup.active_model
      kind = @gate ? 'gate' : 'gap'
      [{ id: 'yes', kind: :yes, tip: 'Done', set: -> { model.select_tool(nil) } },
       { id: 'gate', kind: :next, label: 'Make', now: kind, value: @gate ? 'Gate' : 'Only an opening', options: [%w[gate Gate], ['gap', 'Only an opening']], tip: 'A gate needs a straight, level place (Tab)', set: ->(v) { @gate = v == 'gate'; @problem = nil } },
       @from ? { id: 'wide', kind: :length, label: 'Width', value: "#{span.round} mm", tip: 'Type the width instead of a second click', set: ->(v) { typed(v) } } : nil]
    end

    # The bar asks for this after every change. The first click stays.
    def refresh
      update if stale?
      status
      Sketchup.active_model.active_view.invalidate
    end

    def enableVCB?() true end

    def onUserText(text, view)
      typed(text.to_l.to_f / MM)
      status
      view.invalidate
    rescue ArgumentError
      UI.beep
    end

    def typed(w)
      return UI.beep unless @from && w > 1
      way = @ways[@from[0]]
      back = @hot && @hot[1] < @from[1]
      to = @from[1] + (back ? -w : w)
      # Where there is no room that way, it goes the other way.
      to = @from[1] + (back ? w : -w) unless to.between?(-0.5, way[:long] + 0.5)
      return @problem = 'This railing is not that long from here.' unless to.between?(-0.5, way[:long] + 0.5)
      finish(to)
    end

    def finish(to)
      a, b = [@from[1], to].sort
      return if b - a < 20
      name = @group.name
      gate = @gate
      said = Gap.make(@group.model, @group, @from[0], a, b, gate)
      update
      return unless said
      @done = gate ? 'The gate is in.' : 'The opening is there.'
      Panel.say([gate ? "#{name} has a gate now. It is a railing of its own: delete it to keep only the opening, or move and turn it to show it open." : "#{name} has an opening now. The panel can bring the piece back.", *said].join(' '))
    rescue RuntimeError => e
      @problem = e.message
      @from = nil
    end

    def onKeyDown(key, repeat, _f, view)
      return unless key == KEY[:tab] && repeat < 2
      @gate = !@gate
      @problem = nil
      status
      view.invalidate
      true
    end

    def onCancel(reason, view)
      return if reason == 2
      return view.model.select_tool(nil) unless @from
      @from = @problem = nil
      status
      view.invalidate
    end

    def points
      return [] unless @hot && @ways[@hot[0]]
      way = @ways[@hot[0]]
      ts = @from ? [@from[1], @hot[1]].sort : [@hot[1]]
      mid = @from ? way[:at].select { |t| t > ts[0] && t < ts[1] } : []
      (ts[0, 1] + mid + ts[1, 1].to_a).map { |t| Gap.spot(way, t)[0] }
    end

    def getExtents
      b = Geom::BoundingBox.new
      points.each { |p| b.add([0, 1000].map { |z| Builder.pt([p[0], p[1], p[2] + z]).transform(@group.transformation) }) } if Store.railing?(@group)
      b
    end

    def draw(view)
      return unless Store.railing?(@group)
      low = points.map { |p| Builder.pt(p).transform(@group.transformation) }
      high = low.map { |p| p.offset(Z_AXIS, 1000 * MM) }
      return if low.empty?
      draw_lines(view, [low[0], high[0]] + (low.length > 1 ? [low[-1], high[-1]] : []) + low.each_cons(2).to_a.flatten + high.each_cons(2).to_a.flatten)
    end
  end
  GapTool.send(:prepend, Native::Coached)

  # Draws a handrail with brackets, and leaves the type for the next railing as it was.
  class WallRailTool < RailTool
    def activate
      model = Sketchup.active_model
      @before = JNRRailing.draft(model)['type']
      @own = JNRRailing.wall_type(model)
      JNRRailing.draft(model)['type'] = @own
      super
    end

    def deactivate(view)
      d = JNRRailing.draft(view.model)
      d['type'] = @before if d['type'] == @own && Store.types(view.model).key?(@before)
      super
    end

    def types_in_bar?() false end
    def sides() %w[left right] end # in the middle of its line it would be inside the wall
    def panel_state() state('Handrail on a wall', @pts.length > 1, @pts.any?) end

    def hint
      return super if @pts.any?
      return @mode == 'both' ? 'Click to put a handrail on the wall on both sides.' : "Click to put a handrail on the wall on this side (#{@side})." if @stair
      'Move over a stair or ramp and click the side that is against a wall. Or click points along the wall, at the height of the floor.'
    end
  end
end
