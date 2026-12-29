module JNRRailing
  PINK = [207, 0, 114].freeze unless const_defined?(:PINK, false)
  KEY = { left: VK_LEFT, up: VK_UP, right: VK_RIGHT, down: VK_DOWN, tab: 9, back: 8 }.freeze unless const_defined?(:KEY, false)

  # What every tool shares: telling the panel and status bar what to do next.
  module Told
    def deactivate(view)
      JNRRailing.tool = nil if JNRRailing.tool.equal?(self)
      Panel.refresh
      view.invalidate
    end

    def suspend(view) view.invalidate end

    def resume(view)
      status
      view.invalidate
    end

    def refresh
      update
      Sketchup.active_model.active_view.invalidate
    end

    def update() end

    def status
      text = hint
      Sketchup.status_text = JNRStairRailing::Units.text([lock_text, text, keys_text].compact.join('  |  '))
      return if text == @told
      @told = text
      Panel.refresh
    end

    def lock_text() nil end
    def keys_text() nil end

    def panel_action(_name)
      Sketchup.active_model.select_tool(nil)
    end

    def state(title, finish = false, back = false)
      { 'title' => title, 'text' => hint, 'finish' => finish, 'back' => back }
    end

    # The stair, ramp or railing under the cursor, if it sits in the open context.
    def group_at(view, x, y)
      ph = view.pick_helper
      ph.do_pick(x, y)
      (0...ph.count).each do |i|
        (ph.path_at(i) || []).each { |e| return e if yield(e) }
      end
      nil
    end

    def lines_of(layout, tr)
      layout['rails'].select { |l| l['rail'].zero? }.flat_map do |l|
        pts = l['pts'].map { |p| Builder.pt(p).transform(tr) }
        pts += [pts[0]] if l['closed']
        pts.each_cons(2).to_a.flatten
      end + layout['posts'].flat_map { |q| [q['z0'], q['z1']].map { |z| Builder.pt([q['p'][0], q['p'][1], z]).transform(tr) } }
    end

    def draw_lines(view, pts, width = 3, rgb = PINK)
      return if pts.nil? || pts.empty?
      view.line_width = width
      view.line_stipple = ''
      view.drawing_color = Sketchup::Color.new(*rgb)
      view.draw(GL_LINES, pts)
    end
  end

  # Click a drawn face to turn it into a profile. Works inside groups and components.
  class FaceTool
    def initialize(&done)
      @done = done
    end

    def activate
      JNRRailing.tool = self
      Sketchup.status_text = JNRStairRailing::Units.text(hint)
      Panel.refresh
    end

    def deactivate(view)
      JNRRailing.tool = nil if JNRRailing.tool.equal?(self)
      Panel.refresh
      view.invalidate
    end

    def refresh() end

    def hint
      @problem || 'Click a flat face or a closed outline, drawn at its real size.'
    end

    def panel_state
      { 'title' => 'Picking a profile', 'text' => hint, 'draws' => false, 'finish' => false, 'back' => false, 'placed' => 0 }
    end

    def panel_action(_name)
      Sketchup.active_model.select_tool(nil)
    end

    def pick(view, x, y)
      JNRRailing.outline_at(view, x, y)
    end

    def onMouseMove(_f, x, y, view)
      hit = pick(view, x, y)
      return if hit == @hit
      @hit = hit
      @lines = hit ? JNRRailing.outline_lines(hit) : nil
      view.invalidate
    end

    def onLButtonDown(_f, x, y, view)
      hit = pick(view, x, y)
      @problem = nil
      if hit.nil? then @problem = 'There is no outline here. Click a flat face, or a line of a closed shape.'
      else
        begin
          pr = JNRRailing.capture(*hit)
          view.model.select_tool(nil)
          @done.call(pr)
        rescue StandardError => e
          @problem = e.message
        end
      end
      Panel.refresh
    end

    def getExtents
      b = Geom::BoundingBox.new
      b.add(@lines) if @lines
      b
    end

    def draw(view)
      return unless @lines
      view.line_width = 3
      view.drawing_color = Sketchup::Color.new(*PINK)
      view.draw(GL_LINES, @lines)
    end
  end

  # Over a stair or ramp it offers its sides. Anywhere else it draws like the Line tool.
  class RailTool
    include Told
    SIDES = { 'left' => 'Left', 'center' => 'Centre', 'right' => 'Right' }.freeze

    def activate
      @ip = Sketchup::InputPoint.new
      @pts = []
      @mode = 'near'
      JNRRailing.tool = self
      status
    end

    def hint
      if @pts.any? then "Click the next point. #{@pts.length > 2 ? 'Click the first point to close the shape.' : ''}".strip
      elsif @stair then @mode == 'both' ? 'Click to add railings to both sides.' : "Click to add a railing to this side (#{@side})."
      else 'Move over a stair or ramp and click, or click points anywhere to draw a line.'
      end
    end

    def keys_text
      if @pts.any? then "Enter = finish   Tab = side of the line (#{SIDES[line_side].downcase})   Backspace = step back   Arrows = lock   Shift = hold   or type a length"
      elsif @stair then "Tab = #{@mode == 'both' ? 'one side' : 'both sides'}   Right-click = choose a type"
      else "Tab = side of the line (#{SIDES[line_side].downcase})   Type: #{JNRRailing.draft(Sketchup.active_model)['type']}   Right-click = choose a type   Esc = stop"
      end
    end

    def lock_text
      return 'DIRECTION HELD (Shift)' if @hold
      return nil unless @lock
      "LOCKED TO #{{ 0 => 'RED', 1 => 'GREEN', 2 => 'BLUE' }[@lock]} (Down arrow = free)"
    end

    def panel_state() state('Drawing a railing', @pts.length > 1, @pts.any?) end

    # Where a railing on a line stands, seen along the line as it is drawn. The choice stays for the next one.
    def sides() SIDES.keys end

    def line_side
      s = JNRRailing.draft(Sketchup.active_model)['line_side']
      sides.include?(s) ? s : sides[0]
    end

    def line_side=(side) JNRRailing.draft(Sketchup.active_model)['line_side'] = side end

    # The preview is made again after a change in the bar.
    def refresh
      @key = nil
      status
      Sketchup.active_model.active_view.invalidate
    end

    def settings_bar
      model = Sketchup.active_model
      d = JNRRailing.draft(model)
      types = Store.types(model)
      a, b = Kernel::LIMITS['aside']
      over = @pts.empty? && @stair ? true : false
      [{ id: 'yes', kind: :yes, off: @pts.length < 2, tip: 'Finish the line (Enter)', set: -> { finish(model.active_view) } }, { id: 'no', kind: :no, tip: 'Stop', set: -> { model.select_tool(nil) } },
       types_in_bar? ? { id: 'type', kind: :pick, label: 'Type', now: d['type'], value: d['type'], options: types.keys.map { |k| [k, k] }, tip: 'The panel has pictures of all types', set: ->(v) { d['type'] = v } } : nil,
       @pts.any? ? nil : { id: 'mode', kind: :next, label: 'On a stair', now: @mode, value: @mode == 'both' ? 'Both sides' : 'One side', options: [['near', 'One side'], ['both', 'Both sides']], tip: "One side: the side you point at#{' (Tab)' if over}", set: ->(v) { @mode = v } },
       { id: 'side', kind: :next, label: 'Side of the line', now: line_side, value: SIDES[line_side], options: sides.map { |k| [k, SIDES[k]] }, tip: "Where the railing stands on a line you draw, seen in the direction you draw#{' (Tab)' unless over}", set: ->(v) { self.line_side = v } },
       { id: 'aside', kind: :length, label: 'Offset', value: "#{d['aside'].to_f.round(1)} mm", tip: 'Further in from the edge or line. Minus is out', set: ->(v) { d['aside'] = [[v, a].max, b].min.to_f } }]
    end

    def types_in_bar?() true end

    def panel_action(name)
      v = Sketchup.active_model.active_view
      case name
      when 't_finish' then finish(v)
      when 't_back' then step_back(v)
      else v.model.select_tool(nil)
      end
    end

    def onMouseMove(_f, x, y, view)
      if @pts.empty?
        @stair = group_at(view, x, y) { |e| Store.stair?(e) }
        @lines = nil
        if @stair
          aim(view, x, y)
          status
          view.invalidate
          return
        end
      end
      @pts.empty? ? @ip.pick(view, x, y) : @ip.pick(view, x, y, last_ip)
      @end = @ip.valid? ? held(@ip.position) : nil
      Sketchup.vcb_label = 'Length'
      Sketchup.vcb_value = @pts.any? && @end ? @pts[-1].distance(@end).to_l.to_s : ''
      view.tooltip = @ip.tooltip if @ip.valid?
      status
      view.invalidate
    end

    def last_ip() Sketchup::InputPoint.new(@pts[-1]) end

    # Which side is closer to the cursor, with a preview of the rail there.
    def aim(view, x, y)
      host = JSON.parse(@stair.get_attribute(STAIR, 'host'))
      tr = Builder.upright(@stair.transformation)
      ray = view.pickray(x, y)
      best = %w[left right].map do |s|
        segs = Kernel.stair_path(host, s)
        d = segs.map { |g| near(ray, Builder.pt(g['a']).transform(tr), Builder.pt(g['b']).transform(tr)) }.min
        [d || 1e9, s]
      end.min
      @side = best[1]
      type = JNRRailing.draft_type(view.model)
      key = [@stair, @stair.get_attribute(STAIR, 'rev'), @side, @mode, type, more = JNRRailing.draft_more(view.model)]
      if key != @key
        @key = key
        sizes = Store.sizes(view.model, type)
        type = Store.drawn(view.model, type)
        @preview = (@mode == 'both' ? %w[left right] : [@side]).flat_map do |s|
          segs = Kernel.stair_path(host, s)
          segs.empty? ? [] : lines_of(Kernel.layout(segs, false, s == 'left' ? -1 : 1, type, sizes, [], more), tr)
        end
      end
      @lines = @preview
    rescue RuntimeError
      @lines = nil
    end

    # Distance from the line of sight to the middle of a path part.
    def near(ray, a, b)
      [0.1, 0.3, 0.5, 0.7, 0.9].map { |t| Geom::Point3d.new(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t).distance_to_line(ray) }.min
    end

    def axes
      a = Sketchup.active_model.axes
      [a.xaxis, a.yaxis, a.zaxis]
    end

    def held(p)
      return p if @pts.empty?
      v = @hold || (@lock && axes[@lock])
      return p unless v
      p.project_to_line([@pts[-1], v])
    end

    def onLButtonDown(f, x, y, view)
      onMouseMove(f, x, y, view)
      if @stair && @pts.empty?
        done = JNRRailing.add_to_stair(view.model, @stair, @mode == 'both' ? %w[left right] : [@side])
        view.model.selection.clear
        done.each { |g| view.model.selection.add(g) } if done
        @key = nil
      elsif @end
        if @pts.length > 2 && @end.distance(@pts[0]) < 0.4 then return finish(view, true)
        elsif @pts.any? && @end.distance(@pts[-1]) < 0.04 then return
        end
        @pts << @end
        @lock = nil
        status
      end
      view.invalidate
    end

    def onLButtonDoubleClick(_f, _x, _y, view)
      finish(view) if @pts.length > 1
    end

    def onReturn(view) finish(view) end

    def finish(view, closed = false)
      return if @pts.length < 2
      pts = @pts
      @pts = []
      @lock = @hold = nil
      JNRRailing.add_on_line(view.model, pts, closed, line_side)
      status
      view.invalidate
    end

    def step_back(view)
      @pts.pop
      status
      view.invalidate
    end

    def onKeyDown(key, repeat, _f, view)
      return if repeat > 1
      case key
      when KEY[:tab]
        if @pts.any? || !@stair then self.line_side = sides[(sides.index(line_side) + 1) % sides.length]
        else @mode = @mode == 'both' ? 'near' : 'both'
        end
        @key = nil
      when KEY[:back] then @pts.pop
      when KEY[:right], KEY[:left], KEY[:up]
        a = { KEY[:right] => 0, KEY[:left] => 1, KEY[:up] => 2 }[key]
        @lock = @lock == a ? nil : a
      when KEY[:down] then @lock = nil
      when CONSTRAIN_MODIFIER_KEY
        v = @pts.any? && @end ? @end - @pts[-1] : nil
        @hold = v if v && v.length > 0.04
      else return
      end
      status
      view.invalidate
      true
    end

    def onKeyUp(key, _r, _f, view)
      return unless key == CONSTRAIN_MODIFIER_KEY
      @hold = nil
      status
      view.invalidate
    end

    def onCancel(reason, view)
      return if reason == 2
      @pts.any? ? step_back(view) : view.model.select_tool(nil)
    end

    def enableVCB?() true end

    def onUserText(text, view)
      return UI.beep unless @pts.any? && @end && @end.distance(@pts[-1]) > 0.01
      @pts << @pts[-1].offset(@end - @pts[-1], text.to_l)
      status
      view.invalidate
    rescue ArgumentError
      UI.beep
    end

    def getMenu(menu)
      if @pts.empty?
        model = Sketchup.active_model
        Native.type_menu(menu, Store.types(model).keys, JNRRailing.draft(model)['type']) { |n| Panel.use_type(model, n); refresh }
        menu.add_item('Sizes and offsets') { Panel.show }
        menu.add_item('Help') { Native.help('railing') }
      end
      menu.add_item('Finish here') { finish(Sketchup.active_model.active_view) } if @pts.length > 1
      menu.add_item('Close the shape') { finish(Sketchup.active_model.active_view, true) } if @pts.length > 2
      menu.add_item('Step back') { step_back(Sketchup.active_model.active_view) } if @pts.any?
      menu.add_item('Cancel') { Sketchup.active_model.select_tool(nil) }
      true
    end

    def getExtents
      b = Geom::BoundingBox.new
      b.add(@lines) if @lines && @lines.any?
      b.add(@pts) if @pts.any?
      b.add(@end) if @end
      b
    end

    def draw(view)
      draw_lines(view, @lines)
      return if @stair && @pts.empty?
      @ip.draw(view) if @ip.valid?
      return if @pts.empty?
      line = @pts + (@end ? [@end] : [])
      draw_lines(view, line.each_cons(2).to_a.flatten)
      draw_lines(view, rails_at(view.model, line))
    end

    # Where the rails will be, with the offsets, so nothing jumps when it is finished.
    def rails_at(model, line)
      side = line_side
      type = Builder.on_line(Store.drawn(model, JNRRailing.draft_type(model)), 'center' => side == 'center')
      key = [line.map(&:to_a), side, type, more = JNRRailing.draft_more(model)]
      return @rails if key == @rails_key
      @rails_key = key
      o = line[0]
      pts = line.each_with_object([]) { |p, l| l << p if l.empty? || p.distance(l[-1]) > 0.04 }.map { |p| [p.x - o.x, p.y - o.y, p.z - o.z].map { |v| v.to_f / MM } }
      bare = type.merge('bal' => type['bal'].merge('mode' => 'none'), 'post' => type['post'].merge('max' => 0.0), 'fill' => type['fill'].merge('kind' => 'none'))
      @rails = pts.length < 2 ? [] : lines_of(Kernel.layout(Kernel.drawn_path(pts, false), false, side == 'right' ? -1 : 1, bare, Store.sizes(model, type), [], more), Geom::Transformation.new(o))
    rescue RuntimeError
      @rails = []
    end
  end

  # Click a component to use it as a baluster or panel.
  class PartTool
    include Told

    def initialize(&done)
      @done = done
    end

    def activate
      JNRRailing.tool = self
      status
    end

    def hint() @problem || 'Click the component to use. Its red axis should run along the railing.' end
    def panel_state() state('Picking a component') end

    def onLButtonDown(_f, x, y, view)
      hit = group_at(view, x, y) { |e| e.is_a?(Sketchup::ComponentInstance) && e.definition.get_attribute(DICT, 'part').nil? }
      if hit
        view.model.select_tool(nil)
        @done.call(hit.definition)
      else
        @problem = 'That is not a component. Turn the group into a component first, then click it.'
        status
      end
    end

    def onCancel(reason, view) view.model.select_tool(nil) unless reason == 2 end # 2 is an undo
    def getExtents() Geom::BoundingBox.new end
    def draw(_view) end
  end

  # Pick up one railing's type, then click others to give it to them.
  class MatchTool
    include Told

    def activate
      JNRRailing.tool = self
      g = Store.selected(Sketchup.active_model)
      @type = g && Store.spec(g)['type']
      status
    end

    def hint
      @type ? "Click railings to make them \"#{@type}\"." : 'Click the railing to copy from.'
    end

    def panel_state() state('Matching a type') end

    def onLButtonDown(_f, x, y, view)
      g = group_at(view, x, y) { |e| Store.railing?(e) }
      return UI.beep unless g
      if @type.nil? then @type = Store.spec(g)['type']
      else Panel.edit(view.model, g, 'Match railing type') { |s| s.merge('type' => @type) }
      end
      status
    end

    def onCancel(reason, view) view.model.select_tool(nil) unless reason == 2 end # 2 is an undo
    def getExtents() Geom::BoundingBox.new end
    def draw(_view) end
  end

  [FaceTool, RailTool, PartTool, MatchTool].each { |k| k.send(:prepend, Native::Coached) }
end
