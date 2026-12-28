module JNRStair
  # Changes a winding stair by dragging, the same way as EditTool does for other stairs. Every handle changes one of
  # its numbers, so the panel always shows the same as the model.
  class WindEdit < EditTool
    NAMES = { turn: 'Turn', first: 'Steps before the corner', between: 'Steps between the corners', after: 'Steps after the corner', width: 'Width', inner: 'Room inside' }.freeze
    HINTS = { turn: 'Click how far it should turn, or type 270d.', first: 'Click where the corner should start, or type how many steps come before it.',
              between: 'Click where the second corner should start, or type how many steps come between them.', after: 'Click where the stair should end, or type how many steps come after the corner.',
              width: 'Click how wide the stair should be, or type it.', inner: 'Click how much room the inside should have, or type it.' }.freeze
    STEPS = %i[first between after].freeze
    ROUND = 10.0 # mm, for a width that is dragged freely
    CLICK = 15.0 # degrees, for a turn that is dragged freely

    def initialize(group) super(group, 'drag') end

    def mode=(_name) end

    def handles
      w = @w = Wind.clean(@spec['wind'])
      @wide = Wind.width(@spec, @type)
      @going = Kernel.going_of(@spec, @type)
      @n = Wind.treads(@spec, @type)
      @is = Wind.sizes(w, @wide, @going, @n)
      @side = w['way'] == 'right' ? -1 : 1
      r = @now['riser']
      room = @wide / 2 + w['inner']
      list = @now['shape']
      out = [[:width, [0.0, -@side * @wide / 2], r]]
      if w['kind'] == 'spiral'
        @hub = [0.0, @side * room]
        out << [:inner, @hub, r] << [:turn, list[-1][:to], list[-1][:top][0]]
      else
        k = @is['before']
        free = k + @is['after'] + w['between']
        @hub = [k * @going, @side * room]
        out << [:inner, @hub, r * (k + 1)]
        out << [:first, [k * @going, 0.0], r * (k + 1)] if free > 0
        out << [:between, [@hub[0] + room, @side * (room + w['between'] * @going)], r * (k + w['winders'] + w['between'] + 1)] if w['kind'] == 'U' && free > 0
        out << [:after, list[-1][:to], list[-1][:top][0]] if free > 0
      end
      out.map { |kind, p, z| { kind: kind, i: 0, at: point(p, z), p: p } }
    end

    # ---------- text ----------

    def hint
      return @problem if @problem
      return HINTS[@drag[:kind]] if @drag
      @hot ? "Drag to change: #{NAMES[@hot[:kind]].downcase}." : 'Drag a handle to change the turn, the corners, the width or the room inside.'
    end

    def keys() @drag ? 'Or type a number   Esc = leave as it was' : 'Tab = turn the other way   Ctrl+Z = undo   Esc = done' end

    def panel_state() super.merge('title' => 'Editing the winding stair') end

    # What it becomes, or what is in the way.
    def about
      return @why if @why
      s, w = @ghost, @ghost['wind']
      text = case @drag && @drag[:kind]
             when :width then "Width #{size(Wind.width(s, @type))}"
             when :inner then "Room inside #{size(w['inner'])}"
             when :turn then "Turns #{Wind.sizes(w, Wind.width(s, @type), Kernel.going_of(s, @type), @n)['turn'].round(1).to_s.sub(/\.0\z/, '')}\u00B0"
             else
               i = Wind.sizes(w, Wind.width(s, @type), Kernel.going_of(s, @type), @n)
               ([i['before'], "#{w['winders']} turning"] + (w['kind'] == 'U' ? [w['between'], "#{w['winders']} turning"] : []) + [i['after']]).join(' + ') + ' steps' if w['kind'] != 'spiral'
             end
      [text, @warn].compact.join("\n")
    end

    def size(v) (v * MM).to_l.to_s end

    # ---------- changing ----------

    # A corner or edge elsewhere in the model is taken as it is. Otherwise the size is rounded.
    def pull(view, x, y)
      p = cursor(view, x, y)
      return unless p
      free = p.distance(level_point(view, x, y, @drag[:at].z) || p) < 0.001
      q = p.transform(@tr.inverse)
      set(value([q.x / MM, q.y / MM], free))
    rescue RuntimeError => e
      hide
      @ghost = nil
      @problem = e.message
    end

    # The number that puts the handle here.
    def value(p, free)
      d = Kernel.sub(p, @drag[:p])
      near = lambda { |v| free ? (v / ROUND).round * ROUND : v }
      case @drag[:kind]
      when :width then near[@wide - d[1] * @side]
      when :inner then near[@w['inner'] + d[1] * @side]
      when :first then (p[0] / @going).round
      when :between then @w['between'] + (d[1] * @side / @going).round
      when :after
        # With two corners the end comes back, so a step moved from one side to the other counts twice.
        @is['after'] + (@w['kind'] == 'U' ? -d[0] / @going / 2 : d[1] * @side / @going).round
      else
        v = Kernel.sub(p, @hub)
        raise 'Go a little further from the middle.' if Math.hypot(*v) < 10
        a = Math.atan2(v[1] * @side, v[0]) * 180 / Math::PI + 90
        # The nearest of all the times round, so that it can go round more than once.
        was = @last || @is['turn']
        a += 360.0 * ((was - a) / 360).round
        @last = a
        free ? (a / CLICK).round * CLICK : a
      end
    end

    # Shows the stair with this number.
    def set(v)
      kind = @drag[:kind]
      return if @ghost && v == @value
      @value = v
      @problem = nil
      s = @spec
      bends = @w['kind'] == 'U' ? 2 : 1
      free = @n - bends * @w['winders']
      new = case kind
            when :width then s.merge('width' => limit(v, Kernel::LIMITS['width']))
            when :inner then with('inner' => limit(v, Wind::LIMITS['inner']))
            when :turn then with('turn' => limit(v, [CLICK, Wind::LIMITS['turn'][1]]))
            when :first then with('before' => limit(v, [0, free - @w['between']]))
            when :between then with('before' => [@is['before'], free].min, 'between' => limit(v, [0, [free - @is['before'], Wind::LIMITS['between'][1]].min]))
            else with('before' => free - @w['between'] - limit(v, [0, free - @w['between']]))
            end
      # The inside edge stays where it is when the width changes.
      by = kind == :width ? (new['width'] - @wide) / 2 * -@side : 0.0
      @move = by.abs > 0.001 ? Geom::Vector3d.new(0, by * MM, 0).transform(@tr) : nil
      @ghost = Kernel.rebalance(new, @type)
      show(@ghost, @type, @move ? Geom::Transformation.new(@move.to_a) * @tr : @tr)
    end

    def with(h) @spec.merge('wind' => Wind.clean(@w.merge(h))) end

    def limit(v, range) [[v, range[0]].max, range[1]].min end

    def drop
      super
      @last = @value = nil
    end

    def onLButtonDown(f, x, y, view)
      super
      @last = @value = nil if @drag && @ghost.nil?
    end

    def onKeyDown(key, repeat, _f, view)
      return unless key == KEY[:tab] && repeat <= 1 && !@drag
      flip
      view.invalidate
      true
    end

    def onKeyUp(_key, _r, _f, _view) end

    def flip
      @ghost = Kernel.rebalance(with('way' => @w['way'] == 'left' ? 'right' : 'left'), @type)
      show(@ghost, @type, @tr)
      finish(Sketchup.active_model.active_view)
    rescue RuntimeError => e
      drop
      @problem = e.message
      status
    end

    # A size, a number of steps or an angle, whichever fits the handle.
    def onUserText(text, view)
      return UI.beep unless @drag
      t = text.strip
      v = if STEPS.include?(@drag[:kind]) then Integer(t[/\A(\d+)\s*r?\z/i, 1] || raise(ArgumentError))
          elsif @drag[:kind] == :turn then Float((t[/\A([\d.,]+)\s*(d|deg|°)?\z/i, 1] || raise(ArgumentError)).tr(',', '.'))
          else t.to_l.to_f / MM
          end
      set(v)
      finish(view)
    rescue ArgumentError
      UI.beep
    rescue RuntimeError => e
      @problem = e.message
      status
      view.invalidate
    end

    def getMenu(menu)
      menu.add_item('Turn the other way') { flip }
      menu.add_item('Edit the faces') { g = @group; Sketchup.active_model.select_tool(nil); OpenEdit.open_faces(g) }
      menu.add_separator
      menu.add_item('Done') { Sketchup.active_model.select_tool(nil) }
      true
    end

    # ---------- display ----------

    # Every handle says what it changes.
    def draw(view)
      return unless Store.stair?(@group)
      stand_out(view)
      paint(view, @view_parts, @why ? RED : DrawTool::PINK) if @view_parts
      unless @drag
        dark = Sketchup::Color.new(26, 26, 26)
        (@handles || []).each do |h|
          on = h.equal?(@hot)
          view.draw_points([h[:at]], on ? 20 : 14, STEPS.include?(h[:kind]) || h[:kind] == :turn ? 7 : 2, on ? dark : Sketchup::Color.new(*DrawTool::PINK))
          s = view.screen_coords(h[:at])
          label(view, s.x + 14, s.y - 10, NAMES[h[:kind]], on)
        end
      end
      note(view, about, !@why.nil?) if @drag && @ghost && @lay
    end

    # On a plate of its own, so that it can be read in front of anything.
    def label(view, x, y, text, on)
      w = text.length * 7 + 12
      view.drawing_color = on ? Sketchup::Color.new(26, 26, 26) : Sketchup::Color.new(255, 255, 255, 235)
      view.draw2d(GL_QUADS, [[x, y], [x + w, y], [x + w, y + 20], [x, y + 20]].map { |a, b| Geom::Point3d.new(a, b, 0) })
      view.draw_text(Geom::Point3d.new(x + 6, y + 2, 0), text, size: 10, bold: true, color: on ? 'white' : Sketchup::Color.new(26, 26, 26))
    end
  end
  WindEdit.send(:prepend, Native::Coached)
end
