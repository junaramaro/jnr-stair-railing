module JNRStair
  # Places a spiral stair, or one with winders: click the start, then the way the first step goes.
  # Shape and size come from the panel, and can be changed there at any time afterwards.
  class WindTool
    NAMES = { 'spiral' => 'Spiral', 'L' => 'One corner', 'U' => 'Two corners' }.freeze

    def activate
      JNRStair.tool = self
      @ip = Sketchup::InputPoint.new
      again
      Panel.show unless JNRStairRailing::Bar.on?
      status
    end

    def deactivate(view)
      JNRStair.tool = nil if JNRStair.tool.equal?(self)
      Panel.refresh
      view.invalidate
    end

    def suspend(view) view.invalidate end

    def resume(view)
      status
      view.invalidate
    end

    def again
      @origin = @dir = @lock = @lay = @why = nil
    end

    def draft() d = JNRStair.draft(Sketchup.active_model); d['wind'] = Wind.clean(d['wind']); d end

    def settings
      model = Sketchup.active_model
      d = draft
      type = Store.types(model)[d['type']]
      h = d['top'] - d['base']
      [{ 'type' => d['type'], 'height' => h, 'align' => 'center', 'width' => d['width'], 'going' => d['going'] > 0 ? d['going'] : Kernel.calc_going(type, h), 'last' => d['last'], 'first' => d['first'], 'wind' => d['wind'], 'runs' => [] }, type]
    end

    def refresh
      work_out
      status
      Sketchup.active_model.active_view.invalidate
    end

    def work_out
      @lay = @parts = @why = nil
      at = @origin || (@ip.valid? && @ip.position)
      return unless at
      s, type = settings
      @spec = Kernel.rebalance(s, type)
      @lay = Kernel.layout(@spec, type)
      @why, @note = Shape.trouble(@lay)
      @tr = Builder.frame(at, @dir || X_AXIS)
      @parts = Preview.parts(@lay, type, @tr, nil)
    rescue RuntimeError => e
      @why = e.message
    end

    def onMouseMove(_f, x, y, view)
      @origin ? @ip.pick(view, x, y, Sketchup::InputPoint.new(@origin)) : @ip.pick(view, x, y)
      aim(view, x, y) if @origin
      view.tooltip = @ip.tooltip if @ip.valid?
      refresh
    end

    # The first step goes the way of the pointer, seen from above, and along an axis when it is near one.
    def aim(view, x, y)
      return @dir = @lock if @lock
      p = @ip.valid? && (@ip.vertex || @ip.edge) ? @ip.position : Geom.intersect_line_plane(view.pickray(x, y), [@origin, Z_AXIS])
      v = p && Geom::Vector3d.new(p.x - @origin.x, p.y - @origin.y, 0)
      return unless v && v.length > 1 * MM
      a = [X_AXIS, Y_AXIS, X_AXIS.reverse, Y_AXIS.reverse].find { |q| v.angle_between(q) < 0.06 }
      @dir = a || v.normalize
    end

    def onLButtonDown(_f, x, y, view)
      onMouseMove(0, x, y, view)
      unless @origin
        return UI.beep unless @ip.valid?
        d = draft
        @origin = @ip.position
        if d['from_click']
          h = d['top'] - d['base']
          d['base'] = @origin.z.to_f / MM
          d['top'] = d['base'] + h unless d['fixed']
        else @origin = Geom::Point3d.new(@origin.x, @origin.y, d['base'] * MM)
        end
        return refresh
      end
      make(view)
    end

    def make(view)
      work_out
      return UI.beep if @why || @lay.nil? || @origin.nil?
      model = view.model
      type = settings[1]
      spec, tr = @spec, @tr
      done = Builder.operation(model, 'Draw stair') do
        Store.save_types(model, Store.types(model)) unless model.get_attribute(DICT, 'types')
        Builder.create(model, spec, type, tr)
      end
      return unless done
      JNRStair.draft(model)['fixed'] = false
      model.selection.clear
      model.selection.add(done)
      model.select_tool(nil)
      Panel.say("#{done.name} is ready. Change its numbers in the panel at any time.")
      Panel.refresh
    end

    def onReturn(view) make(view) if @origin end
    def enableVCB?() true end

    # Before the first click a number is the height. After it, 270d is how far a spiral turns.
    def onUserText(text, _view)
      d = draft
      if text =~ /\A\s*([\d.,]+)\s*(d|deg|°)\s*\z/i then d['wind'] = Wind.clean(d['wind'].merge('turn' => $1.tr(',', '.').to_f))
      else
        h = text.to_l.to_f / MM
        return UI.beep if h < 100 || h > 100_000
        d['top'] = d['base'] + h
      end
      refresh
      Panel.refresh
    rescue ArgumentError
      UI.beep
    end

    def onKeyDown(key, repeat, _f, view)
      return if repeat > 1
      case key
      when KEY[:tab] then d = draft; d['wind'] = d['wind'].merge('way' => d['wind']['way'] == 'left' ? 'right' : 'left')
      when KEY[:right] then @lock = @lock ? nil : X_AXIS
      when KEY[:left] then @lock = @lock ? nil : Y_AXIS
      when KEY[:up] then @lock = nil
      when CONSTRAIN_MODIFIER_KEY then @lock = @lock ? nil : @dir
      when KEY[:back] then again
      else return
      end
      @dir = @lock if @lock
      refresh
      Panel.refresh
      view.invalidate
      true
    end

    def onCancel(reason, view)
      return if reason == 2
      @origin ? again : view.model.select_tool(nil)
      refresh
    end

    def hint
      return @why if @why
      w = draft['wind']
      @origin ? "Click the way the first step goes. #{NAMES[w['kind']]}, turning #{w['way']}." : "Click where the stair starts. #{NAMES[w['kind']]}, turning #{w['way']}."
    end

    def keys_text
      @origin ? 'Tab = turn the other way   Arrows = lock   type 270d = how far it turns   Esc = back' : 'Tab = turn the other way   type a height   Right-click = choose a shape   Esc = stop'
    end

    def settings_bar
      model = Sketchup.active_model
      d = draft
      type = settings[1]
      w = d['wind']
      ways = { 'left' => 'Left', 'right' => 'Right' }
      width = d['width'] > 0 ? d['width'] : type['width']
      [{ id: 'no', kind: :no, tip: 'Stop', set: -> { model.select_tool(nil) } }, JNRStair.shape_item(w['kind']), JNRStair.type_item(model, d, Store.types(model)),
       { id: 'way', kind: :next, label: 'Turns', now: w['way'], value: ways[w['way']], options: ways.to_a, tip: 'Which way it turns, going up (Tab)', set: ->(v) { Panel.act('wind', 'key' => 'way', 'value' => v) } },
       { id: 'width', kind: :length, label: 'Width', value: "#{width.round(1)} mm", tip: 'Width of the steps. Type 0 for the width of the type', set: ->(v) { a, b = Kernel::LIMITS['width']; d['width'] = v < 1 ? 0.0 : [[v, a].max, b].min.to_f } },
       JNRStair.height_item(d, type)]
    end

    def getMenu(menu)
      NAMES.each { |k, n| menu.add_item(n) { d = draft; d['wind'] = d['wind'].merge('kind' => k); refresh; Panel.refresh } }
      menu.add_separator
      menu.add_item('Turn the other way') { d = draft; d['wind'] = d['wind'].merge('way' => d['wind']['way'] == 'left' ? 'right' : 'left'); refresh; Panel.refresh }
      menu.add_item('Cancel') { Sketchup.active_model.select_tool(nil) }
      true
    end

    def panel_state() { 'title' => 'Placing a winding stair', 'text' => hint, 'draws' => false, 'finish' => false, 'back' => !@origin.nil?, 'placed' => 0, 'wind' => true } end

    def panel_action(name)
      return Sketchup.active_model.select_tool(nil) unless name == 't_back'
      again
      refresh
    end

    def status()
      Sketchup.status_text = JNRStairRailing::Units.text("#{hint}   #{keys_text}")
      Sketchup.vcb_label = @origin ? 'Turn' : 'Height'
    end

    def getExtents
      b = Geom::BoundingBox.new
      b.add(@parts[0] + @parts[1]) if @parts && @parts[0].any?
      b
    end

    def draw(view)
      @ip.draw(view) if @ip.valid?
      return unless @parts
      tris, lines, = @parts
      color = @why ? [200, 40, 30] : DrawTool::PINK
      view.drawing_color = Sketchup::Color.new(*color, 60)
      view.draw(GL_TRIANGLES, tris) if tris.any?
      return if lines.empty?
      view.line_width = 1
      view.line_stipple = ''
      view.drawing_color = Sketchup::Color.new(*color)
      view.draw(GL_LINES, lines)
    end
  end
  WindTool.send(:prepend, Native::Coached)
end
