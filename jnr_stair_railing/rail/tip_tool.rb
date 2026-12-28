module JNRRailing
  # Handles at both ends of a handrail. Dragging one makes the handrail go further past its post, or not at all.
  # It changes the same numbers as the panel does.
  class TipTool
    include Told
    ENDS = %w[a b].freeze
    CLOSE = 16 # pixels
    ROUND = 10.0 # mm, when it is dragged freely
    WAYS = { 'none' => 'stops at the post', 'straight' => 'goes on straight', 'down' => 'turns down', 'post' => 'returns to the post' }.freeze

    def initialize(group) @group = group end

    def activate
      JNRRailing.tool = self
      @ip = Sketchup::InputPoint.new
      update
      status
      Sketchup.active_model.active_view.invalidate
    end

    def update
      @hot = @drag = @ghost = @value = @problem = nil
      return Sketchup.active_model.select_tool(nil) unless Store.railing?(@group)
      @spec = Store.spec(@group)
      @type = Store.type_of(@group.model, @group, @spec)
      @raw = [@group.get_attribute(DICT, 'spec'), @group.transformation.to_a]
      @handles = handles
    rescue RuntimeError => e
      @handles = []
      @problem = e.message
    end

    # Where the handrail would end without going on, which way it goes there, and where it ends now.
    def handles
      lay, = Builder.lay(@group.model, @group, @spec, @type)
      list = lay['list'].reject { |c| c[:skip] }
      top = @type['rails'][0]
      high = top['h'] + (top['n'] - 1) * top['step']
      ENDS.map do |q|
        next if (@spec['ends'] || {})[q]
        c = q == 'a' ? list.first : list.last
        d = q == 'a' ? c[:d].map(&:-@) : c[:d]
        p, z = q == 'a' ? [c[:p], c[:za]] : [c[:q], c[:zb]]
        long = Panel.past_of(@spec, @type, q)
        { end: q, from: p + [z + high], way: d + [0.0], long: long, at: Kernel.add(p + [z + high], d + [0.0], long) }
      end.compact
    end

    def stair?() @spec['source']['kind'] == 'stair' end
    def name(q) stair? ? { 'a' => 'bottom', 'b' => 'top' }[q] : { 'a' => 'start', 'b' => 'end' }[q] end
    def size(v) (v * MM).to_l.to_s end

    def hint
      return @problem if @problem
      return "Click how far the handrail should go on at the #{name(@drag[:end])}, or type it. 0 stops it at the post." if @drag
      return 'Both ends of this railing were trimmed by hand. Remove the trims in the panel first.' if @handles.nil? || @handles.empty?
      @hot ? "Drag this end, at the #{name(@hot[:end])}. It #{WAYS[Panel.tip_of(@spec, @type, @hot[:end])]} now." : 'Drag a handle to make the handrail longer or shorter there.'
    end

    def keys_text() @drag ? 'Esc = leave as it was' : @hot ? 'Tab = change how it ends   Esc = done' : 'Ctrl+Z = undo   Esc = done' end
    def panel_state() state('Ends of the handrail') end

    def point(p) Builder.pt(p).transform(@group.transformation) end

    def stale?() !Store.railing?(@group) || @raw != [@group.get_attribute(DICT, 'spec'), @group.transformation.to_a] end

    def onMouseMove(_f, x, y, view)
      update if stale?
      return unless Store.railing?(@group)
      @xy = [x, y]
      @drag ? pull(view, x, y) : @hot = find(view, x, y)
      status
      view.invalidate
    end

    def find(view, x, y)
      near = (@handles || []).map { |h| s = view.screen_coords(point(h[:at])); [Math.hypot(s.x - x, s.y - y), h] }.min_by(&:first)
      near && near[0] < CLOSE ? near[1] : nil
    end

    # The place on the line of the handrail nearest to the cursor. A corner or edge of something is taken as it is.
    def pull(view, x, y)
      line = [point(@drag[:from]), point(Kernel.add(@drag[:from], @drag[:way], 1000.0)) - point(@drag[:from])]
      @ip.pick(view, x, y)
      hit = @ip.valid? && (@ip.vertex || @ip.edge) && @ip.instance_path.to_a.none? { |e| e == @group }
      p = hit ? @ip.position.project_to_line(line) : Geom.closest_points(line, view.pickray(x, y))[0]
      v = (p - line[0]).dot(line[1].normalize).to_f / MM
      set(hit ? v : (v / ROUND).round * ROUND)
    end

    def set(v)
      most = Kernel::LIMITS['ext']
      v = [[v, most[0]].max, most[1]].min.to_f
      return if v == @value
      @value = v
      @problem = nil
      @new = Panel.with_tip(@spec, @type, @drag[:end], v)
      lay, = Builder.lay(@group.model, @group, @new, @type)
      @ghost = lines_of(lay, @group.transformation) + lay['drops'].select { |d| d['rail'].zero? }.flat_map { |d| d['pts'].map { |q| point(q) } }
    rescue RuntimeError => e
      @ghost = @new = nil
      @problem = e.message
    end

    def onLButtonDown(_f, x, y, view)
      onMouseMove(0, x, y, view)
      return finish if @drag
      return unless @hot
      @drag = @hot
      @down = [x, y]
      @value = @new = nil
      status
      view.invalidate
    end

    # Press, move and let go works as well as two clicks.
    def onLButtonUp(_f, x, y, view)
      return unless @drag && @down
      far = (x - @down[0]).abs + (y - @down[1]).abs
      @down = nil
      return if far < 10
      onMouseMove(0, x, y, view)
      finish
    end

    def finish
      new = @new
      return UI.beep if new.nil? && @problem
      save(new, 'Handrail end') if new && new != @spec
      update
      status
      Panel.refresh
      Sketchup.active_model.active_view.invalidate
    end

    def save(new, title)
      return unless Ends.ask([@group])
      done = Builder.operation(@group.model, title) { Builder.build(@group, new, @type) }
      Panel.say('Railing updated. Ctrl+Z in SketchUp undoes it.') if done
    end

    def enableVCB?() true end

    def onUserText(text, _view)
      return UI.beep unless @drag
      set(text.to_l.to_f / MM)
      finish
    rescue ArgumentError
      UI.beep
    end

    # The next way to end, for the end under the cursor.
    def onKeyDown(key, repeat, _f, view)
      return unless key == KEY[:tab] && repeat <= 1 && !@drag && @hot
      q = @hot[:end]
      ways = WAYS.keys
      way = ways[(ways.index(Panel.tip_of(@spec, @type, q)) + 1) % ways.length]
      long = Panel.past_of(@spec, @type, q)
      save(way == 'none' ? Panel.with_tip(@spec, @type, q, 0.0) : Panel.with_tip(@spec, @type, q, long.zero? ? Panel::TIP : long, way), 'Handrail end')
      update
      @hot = (@handles || []).find { |h| h[:end] == q }
      status
      Panel.refresh
      view.invalidate
      true
    end

    def onCancel(reason, view)
      return update if reason == 2
      return view.model.select_tool(nil) unless @drag
      update
      status
      view.invalidate
    end

    def getMenu(menu)
      (@handles || []).each do |h|
        sub = menu.add_submenu("At the #{name(h[:end])}")
        WAYS.each { |k, v| sub.add_item("It #{v}") { Panel.act('shift', 'key' => "tip_#{h[:end]}", 'value' => k); Panel.refresh } }
      end
      menu.add_item('Done') { Sketchup.active_model.select_tool(nil) }
      true
    end

    def getExtents
      b = Geom::BoundingBox.new
      b.add((@handles || []).map { |h| point(h[:at]) } + (@ghost || [])) if Store.railing?(@group) && (@handles || []).any?
      b
    end

    def draw(view)
      return unless Store.railing?(@group)
      draw_lines(view, @ghost, 3) if @drag
      dark = Sketchup::Color.new(26, 26, 26)
      unless @drag
        (@handles || []).each do |h|
          on = h.equal?(@hot)
          view.draw_points([point(h[:at])], on ? 20 : 14, 2, on ? dark : Sketchup::Color.new(*PINK))
          s = view.screen_coords(point(h[:at]))
          plate(view, s.x + 14, s.y - 10, "Handrail at the #{name(h[:end])}", on)
        end
      end
      plate(view, @xy[0] + 20, @xy[1] + 16, @value.zero? ? 'Stops at the post' : "Goes on #{size(@value)}", true) if @drag && @value && @xy
    end

    def plate(view, x, y, text, on)
      w = text.length * 7 + 12
      view.drawing_color = on ? Sketchup::Color.new(26, 26, 26) : Sketchup::Color.new(255, 255, 255, 235)
      view.draw2d(GL_QUADS, [[x, y], [x + w, y], [x + w, y + 20], [x, y + 20]].map { |a, b| Geom::Point3d.new(a, b, 0) })
      view.draw_text(Geom::Point3d.new(x + 6, y + 2, 0), text, size: 10, bold: true, color: on ? 'white' : Sketchup::Color.new(26, 26, 26))
    end
  end

  TipTool.send(:prepend, Native::Coached)
end
