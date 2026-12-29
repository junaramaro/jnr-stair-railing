module JNRStair
  KEY = { left: VK_LEFT, up: VK_UP, right: VK_RIGHT, down: VK_DOWN, tab: 9, back: 8 }.freeze unless const_defined?(:KEY, false)

  # Draws a new stair run by run, or continues an unfinished one.
  class DrawTool
    PINK = [207, 0, 114].freeze
    ALIGN = %w[center left right].freeze

    # again: draw this stair from its first run once more. It stays as it is until that run is placed.
    def initialize(group = nil, again = false)
      @group = group
      @again = again
    end

    def activate
      @ip = Sketchup::InputPoint.new
      again = @again
      reset
      if @group
        @was = Store.spec(@group)['runs']
        @again = again
        @runs = again ? [] : @was
        @tr = Builder.frame_of(@group)
        @origin = @tr.origin
      end
      JNRStair.tool = self
      update
      Sketchup.active_model.active_view.invalidate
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

    def reset
      @runs = []
      @origin = nil
      @tr = nil
      @ghost = nil
      @lock = nil
      @hold = nil
      @free = false
      @offset = nil
      @cursor = nil
      @key = nil
      @told = nil
      @topping = false
      @again = false
      @was = nil
    end

    # Called when the panel changes the type or elevations.
    def refresh
      update
      Sketchup.active_model.active_view.invalidate
    end

    def settings
      if @group && !@group.valid?
        @group = nil
        reset
      end
      model = Sketchup.active_model
      if @group
        s = Store.spec(@group)
        rest(s, Store.type_of(model, @group, s), nil)
      else
        d = JNRStair.draft(model)
        type = Store.types(model)[d['type']]
        h = d['top'] - d['base']
        own = JNRStair.own_steps(d, type)
        rest({ 'type' => d['type'], 'height' => h, 'align' => d['align'], 'width' => d['width'],
          'going' => d['going'] > 0 ? d['going'] : Kernel.calc_going(type, h, own && h / own['n']), 'last' => d['last'], 'first' => d['first'] }.merge(d['cut'] ? { 'cut' => true } : {}).merge(own ? { 'steps' => own } : {}), type, d['flight'])
      end
    end

    # The rise between landings of this one. With Automatic landing on No there is none the plugin makes by itself.
    def rest(s, type, own)
      own = 0.0 if the_bar && JNRStair.draft(Sketchup.active_model)['free'] && type['flight'] > 0
      s = s.merge('flight' => own) unless own.nil?
      [s, Kernel.rested(type, s)]
    end

    def spec(extra = [])
      settings[0].merge('runs' => @runs + extra, 'complete' => false)
    end

    # ---------- input ----------

    def onMouseMove(_flags, x, y, view)
      catch_up
      @ip.pick(view, x, y)
      @xy = [x, y]
      @cursor = cursor(view, x, y)
      @snap = nil
      line_up(view) if starting? && @cursor
      update
      view.tooltip = @topping ? "Top at #{@ip.position.z.to_l}" : @ip.tooltip if @ip.valid?
      view.invalidate
    end

    # Real corners and edges win; otherwise the point on the level being drawn.
    def cursor(view, x, y)
      return @ip.position if @origin.nil? || @topping
      z = level
      if @ip.valid? && (@ip.vertex || @ip.edge) && !beside_level?(z)
        p = @ip.position
        return Geom::Point3d.new(p.x, p.y, z)
      end
      hit = Geom.intersect_line_plane(view.pickray(x, y), [Geom::Point3d.new(0, 0, z), Z_AXIS])
      hit && (hit - view.camera.eye).dot(view.camera.direction) > 0 ? hit : nil
    end

    # The many edges of the steps and undersides of other stairs, above or below the point that is drawn, would
    # make the pointer jump. Only those at the height of this landing count.
    def beside_level?(z)
      return false if (@ip.position.z - z).abs * 25.4 < 1
      path = @ip.respond_to?(:instance_path) && @ip.instance_path
      path ? path.to_a.any? { |e| Store.stair?(e) || JNRRailing::Store.railing?(e) } : false
    end

    # The next click says where a run starts.
    def starting?() @free && @offset.nil? && @runs.any? && !@topping end

    # Places in line with the run before, seen from its end: how far on, and how far to the side.
    def lines_up(q, w, gap)
      wa = q['w']
      [[[0.0, 'beside its end'], [w / 2, 'square with its end']],
       [[0.0, 'straight on'], [wa / 2, 'at its side'], [-wa / 2, 'at its side'], [wa + gap, 'next to it'], [-wa - gap, 'next to it']]]
    end

    # Takes the start of a run to such a place when it is near one on the screen.
    def line_up(view)
      s, type = settings
      lay = Kernel.layout(s.merge('runs' => @runs), type)
      q = lay['runs'].last
      p = @cursor.transform(@tr.inverse)
      v = Kernel.sub([p.x / MM, p.y / MM], q['e'])
      at = [Kernel.dot(v, q['d']), Kernel.dot(v, Kernel.left(q['d']))]
      near = view.pixels_to_model(14, @cursor).to_f / MM
      hit = lines_up(q, lay['width'], type['gap']).each_with_index.map do |list, i|
        best = list.min_by { |x, _| (x - at[i]).abs }
        (best[0] - at[i]).abs <= near ? best : nil
      end
      now = at.each_with_index.map { |x, i| hit[i] ? hit[i][0] : x }
      place = lambda { |a, b| c = Kernel.add(Kernel.add(q['e'], q['d'], a), Kernel.left(q['d']), b); Builder.pt(c[0], c[1], q['z1']).transform(@tr) }
      @cursor = place[*now]
      far = 3 * q['w']
      guides = [hit[0] && [place[now[0], now[1] - far], place[now[0], now[1] + far]], hit[1] && [place[now[0] - far, now[1]], place[now[0] + far, now[1]]]].compact
      @snap = { at: now, names: hit.compact.map(&:last), lines: guides, end: [place[0.0, -q['w'] / 2], place[0.0, q['w'] / 2]] }
    end

    def level
      s, t = settings
      _, r, = Kernel.steps(s, t)
      @origin.z + @runs.map { |q| q['n'] }.inject(0, :+) * r * MM
    end

    # An undo, a redo or the panel can change the stair while it is being continued. Then it is read again.
    def catch_up
      return unless @group
      unless Store.stair?(@group)
        @group = nil
        return reset
      end
      s = Store.spec(@group)
      return if s['runs'] == @was
      made = @group
      if s['complete']
        @group = nil
        reset
        @made = made
      else
        @was = @runs = s['runs']
        @again = false
        @tr = Builder.frame_of(@group)
        @origin = @tr.origin
      end
    end

    def update
      catch_up
      @ghost = nil
      if @cursor && @origin && !@topping
        @runs.empty? ? aim_first : aim_next
      end
      s, type = settings
      # Most mouse moves do not add or drop a step, so the preview is kept.
      key = [@runs, @ghost, s, type, @tr && @tr.to_a]
      return status if key == @key
      @key = key
      @view_parts = nil
      @corners = nil
      if @tr && (@runs.any? || @ghost)
        lay = Kernel.layout(spec(@ghost ? [@ghost] : []), type)
        n = @runs.length
        @lay = lay
        @view_parts = [@group ? nil : Preview.parts(lay, type, @tr, 0...n), @ghost ? Preview.parts(lay, type, @tr, n..n) : nil]
        box = Geom::BoundingBox.new
        @view_parts.compact.each { |p| box.add(p[1]) if p[1].any? }
        @corners = (0..7).map { |i| box.corner(i) } unless box.empty?
      end
      status
    end

    def aim_first
      v = @cursor - @origin
      v.z = 0
      return if v.length < 1 * MM
      d = direction(v)
      aside = the_bar ? JNRStair.draft(Sketchup.active_model)['shift'].to_f : 0.0 # nothing works unseen
      aside = 0.0 if @group # it goes on from where it is
      l = Geom::Vector3d.new(-d.y, d.x, 0)
      @tr = Builder.frame(aside.abs < 0.01 ? @origin : @origin.offset(l, aside * MM), d)
      _, type = settings
      @ghost = Kernel.aim(spec, type, [(v % d) / MM, 0.0])
    end

    # Locks and gentle snapping to the drawing axes for the first run.
    def direction(v)
      return @hold if @hold
      if @lock
        return (v % @lock) < 0 ? @lock.reverse : @lock
      end
      axes = axis_pair
      cand = axes + axes.map(&:reverse)
      best = cand.min_by { |a| a.angle_between(v) }
      best.angle_between(v) < 7.degrees ? best : v.normalize
    end

    def axis_pair
      a = Sketchup.active_model.axes
      [a.xaxis, a.yaxis].map { |v| flat(v) || X_AXIS }
    end

    def flat(v)
      f = Geom::Vector3d.new(v.x, v.y, 0)
      f.length < 1e-3 ? nil : f.normalize
    end

    def aim_next
      s, type = settings
      p = @cursor.transform(@tr.inverse)
      pt = [p.x / MM, p.y / MM]
      lay = Kernel.layout(s.merge('runs' => @runs), type)
      last = lay['runs'].last
      left_over = lay['count'] - lay['placed']
      return if left_over < 1
      if @free && @offset.nil?
        return # waiting for the start point of a freely placed run
      end
      if @offset
        start = Kernel.add(Kernel.add(last['e'], last['d'], @offset[0]), Kernel.left(last['d']), @offset[1])
        v = Kernel.sub(pt, start)
        return if v.map(&:abs).max < 1
        want = wanted(v)
        a = want ? Kernel.angle(last['d'], want) : Kernel.angle(last['d'], v)
        near = (a / 45.0).round * 45.0
        a = near if want.nil? && (a - near).abs < 7
        d = Kernel.rot(last['d'], a)
        @ghost = { 'n' => Kernel.steps_for(Kernel.dot(v, d), lay, left_over, type), 'turn' => a, 'offset' => @offset }
      else
        mid = Kernel.add(last['e'], last['d'], lay['depth'] / 2)
        @ghost = Kernel.aim(s.merge('runs' => @runs), type, pt, wanted(Kernel.sub(pt, mid)))
      end
    end

    # The locked or held direction in the stair's own frame.
    def wanted(v)
      w = @hold || @lock
      return nil unless w
      l = w.transform(@tr.inverse)
      d = [l.x, l.y]
      @hold.nil? && Kernel.dot(d, v) < 0 ? [-d[0], -d[1]] : d
    end

    def onLButtonDown(_flags, x, y, view)
      onMouseMove(0, x, y, view)
      return @ip.valid? && top_at(view) if @topping
      if @origin.nil?
        return unless @ip.valid?
        p = @ip.position
        d = JNRStair.draft(view.model)
        return unless start_at(click_height, d)
        @origin = Geom::Point3d.new(p.x, p.y, d['base'] * MM)
        update
      elsif @free && @offset.nil? && @runs.any?
        set_offset
        update
      elsif @ghost
        place(@ghost)
      end
      view.invalidate
    end

    # A double-click uses every riser that is left.
    def onLButtonDoubleClick(flags, x, y, view)
      if @runs.empty?
        # Two quick clicks: the second one still ends the first run.
        onLButtonDown(flags, x, y, view) if @origin
        return
      end
      finish_all
    end

    # Next to nothing drawn, SketchUp can place a click in the air, as in a front view. That is the ground.
    def click_height
      loose = @ip.vertex.nil? && @ip.edge.nil? && @ip.face.nil? && @ip.degrees_of_freedom > 2
      loose ? 0.0 : @ip.position.z.to_f / MM
    end

    # The stair starts at the height of the click. Its top stays when that was set, otherwise it
    # goes up as much as before.
    def start_at(z, d)
      return true unless d['from_click']
      z = z.round(3)
      up = d['top'] - (d['fixed'] ? z : d['base'])
      if up < (low = Panel.lowest(settings[1]))
        UI.beep
        Panel.say("The top is set at #{(d['top'] * MM).to_l}, and this point is at #{(z * MM).to_l}. Click at least #{(low * MM).to_l} below the top, or type a height first.")
        return false
      end
      d['base'] = z
      d['top'] = z + up
      Panel.refresh
      true
    end

    # Ctrl, then a click on the upper floor: the stair ends at that height.
    def top_at(view)
      d = JNRStair.draft(view.model)
      z = click_height.round(3)
      low = Panel.lowest(settings[1])
      # Before the start is known, the panel's bottom only counts when it was set there.
      floor = @origin ? @origin.z.to_f / MM : d['from_click'] ? nil : d['base']
      if floor && z - floor < low
        UI.beep
        return Panel.say("That is not high enough. The stair starts at #{(floor * MM).to_l}, so click at least #{(low * MM).to_l} above that.")
      end
      d['top'] = z
      d['base'] = z - low if floor.nil? && z - d['base'] < low # only until the start is clicked
      d['fixed'] = true
      @topping = false
      Panel.refresh
      update
      view.invalidate
    end

    def set_offset
      return unless @cursor
      s, type = settings
      last = Kernel.layout(s.merge('runs' => @runs), type)['runs'].last
      p = @cursor.transform(@tr.inverse)
      v = Kernel.sub([p.x / MM, p.y / MM], last['e'])
      @offset = [Kernel.dot(v, last['d']), Kernel.dot(v, Kernel.left(last['d']))]
    end

    def remaining
      s, type = settings
      Kernel.steps(s, type)[0] - @runs.map { |q| q['n'] }.inject(0, :+)
    end

    def place(run)
      @runs += [run]
      @lock = nil
      @hold = nil
      @free = the_bar && JNRStair.draft(Sketchup.active_model)['free'] ? true : false
      @offset = nil
      @ghost = nil
      remaining <= 0 ? commit(Sketchup.active_model.active_view) : update
    end

    def onReturn(view) commit(view) end

    def commit(view)
      return if @runs.empty?
      model = view.model
      s, type = settings
      data = s.merge('runs' => @runs, 'complete' => remaining <= 0)
      group = @group
      tr = @tr
      done = Builder.operation(model, group ? 'Continue stair' : 'Draw stair') do
        Store.save_types(model, Store.types(model)) unless model.get_attribute(DICT, 'types')
        next Builder.create(model, data, type, tr) unless group
        locked = group.locked?
        group.locked = false if locked
        group.transformation = tr if @again
        Builder.build(group, data, type)
        group.locked = true if locked
        group
      end
      return unless done
      @group = nil
      reset
      @made = done
      JNRStair.draft(model)['fixed'] = false # the next one goes up as much, from where it starts
      model.selection.clear
      model.selection.add(done)
      Panel.refresh
      update
      view.invalidate
    end

    # ---------- keys ----------

    def onKeyDown(key, repeat, _flags, view)
      return if repeat > 1
      case key
      when KEY[:right], KEY[:left]
        a = axis_pair[key == KEY[:right] ? 0 : 1]
        @lock = @lock && @lock.parallel?(a) ? nil : a
      when KEY[:up] then @lock = nil
      when KEY[:down] then lock_to_edge
      when CONSTRAIN_MODIFIER_KEY then hold_direction
      when COPY_MODIFIER_KEY
        if @runs.empty? && @group.nil? then @topping = !@topping
        elsif @runs.any?
          @free = !@free
          @offset = nil
        end
      when KEY[:tab]
        unless @group
          d = JNRStair.draft(view.model)
          d['align'] = ALIGN[(ALIGN.index(d['align']).to_i + 1) % 3]
          Panel.refresh
        end
      when KEY[:back] then step_back
      else return
      end
      update
      view.invalidate
      true
    end

    def onKeyUp(key, _repeat, _flags, view)
      return unless key == CONSTRAIN_MODIFIER_KEY
      @hold = nil
      update
      view.invalidate
    end

    def lock_to_edge
      e = @ip.edge
      v = e && e.line[1].transform(@ip.transformation)
      f = v && flat(v)
      if f.nil?
        @lock = nil
      elsif @lock && @lock.parallel?(f)
        @lock = Z_AXIS * f
      else
        @lock = f
      end
    end

    def hold_direction
      return unless @ghost && @tr
      d = @lay['runs'].last['d']
      @hold = Geom::Vector3d.new(d[0], d[1], 0).transform(@tr)
    end

    def step_back
      if @offset || @free
        @offset = nil
        @free = false
      elsif @group && @runs == @was && @runs.any? then take_back(@group)
      elsif @runs.any? then @runs = @runs[0..-2]
      elsif @origin && !@group then reset
      elsif back_to? then take_back(@made)
      end
    end

    # The stair that was just finished, as long as nothing new was started.
    def back_to?() !@topping && @origin.nil? && @group.nil? && Store.stair?(@made) end

    def take_back(group)
      JNRStair.take_back(group)
    end

    # Esc steps back; with nothing drawn it leaves the tool.
    def onCancel(reason, view)
      return if reason == 2 # an undo in the model is not a request to drop runs
      if @topping
        @topping = false
        update
        view.invalidate
      elsif @origin.nil? || @group
        view.model.select_tool(nil)
      else
        step_back
        update
        view.invalidate
      end
    end

    # ---------- typed values ----------

    def enableVCB?
      true
    end

    # 9r = risers, +2.4e = elevation, anything else = length
    def onUserText(text, view)
      return height_typed(text) if (@origin.nil? || @topping) && @group.nil?
      run = @ghost
      if run.nil?
        UI.beep
        return
      end
      s, type = settings
      _, r, = Kernel.steps(s, type)
      t = text.strip
      n = if t =~ /\A(\d+)\s*r\z/i then $1.to_i
          elsif t =~ /\A[+]?(.+)e\z/i then ((($1.to_l.to_f - level) / MM) / r + 0.5).floor
          else (t.to_l.to_f / MM / Kernel.going_of(s, type) + 0.5).floor + (ramp? ? 0 : 1)
          end
      if n < 1
        UI.beep
        return
      end
      place(run.merge('n' => [n, remaining].min))
      view.invalidate
    rescue ArgumentError
      UI.beep
    end

    # Before the first click a number is the height to go up.
    def height_typed(text)
      h = text.to_l.to_f / MM
      d = JNRStair.draft(Sketchup.active_model)
      low = Panel.lowest(settings[1])
      if h < low || h > 100_000
        UI.beep
        return Panel.say("The height has to be at least #{(low * MM).to_l}.")
      end
      d['top'] = d['base'] + h
      d['fixed'] = false
      @topping = false
      Panel.refresh
      refresh
    rescue ArgumentError
      UI.beep
    end

    def pen?() true end

    # ---------- display ----------

    def hint
      return "Click a point on the upper floor. The #{ramp? ? 'ramp' : 'stair'} ends at that height." if @topping
      n = remaining if @origin
      if @origin.nil?
        s, t = settings
        c, r, = Kernel.steps(s, t)
        d = JNRStair.draft(Sketchup.active_model)
        word = ramp? ? 'ramp' : 'stair'
        steps = ramp? ? ", at 1 in #{t['slope'].round(1).to_s.sub(/\.0\z/, '')}" : " in #{c} steps of #{r.round(1).to_s.sub(/\.0\z/, '')} mm"
        start = d['from_click'] ? "Click where the #{word} starts." : "Click where the #{word} starts. Its bottom is set at #{(d['base'] * MM).to_l}."
        # With a set top, the steps are only known once the start is clicked.
        d['fixed'] && d['from_click'] ? "#{start} It ends at the height #{(d['top'] * MM).to_l}." : "#{start} It goes up #{(s['height'] * MM).to_l}#{steps}."
      elsif @free && @offset.nil? then 'Click where the middle of the next run starts. Near the last run it snaps in line.'
      elsif @runs.empty? then "Click where the first run ends. #{amount(n)} to place.#{" #{@group.name} stays as it is until then." if @group}"
      else "Click where the next run ends. #{amount(n)} left. Double-click #{ramp? ? 'finishes it' : 'uses them all'}."
      end
    end

    # Shown first in the status bar, so a forgotten lock is easy to spot.
    def lock_text
      return 'DIRECTION HELD (Shift)' if @hold
      return nil unless @lock
      a = axis_pair
      name = @lock.parallel?(a[0]) ? 'RED' : @lock.parallel?(a[1]) ? 'GREEN' : 'EDGE'
      "LOCKED TO #{name} (Up arrow = free)"
    end

    def keys_text
      if @origin.nil? then @group ? nil : @topping ? 'Ctrl = back   or type a height   Esc = stop' : "Type a height + Enter   Ctrl = click the upper floor instead   Tab = the line you draw is its #{{ 'center' => 'middle', 'left' => 'left edge', 'right' => 'right edge' }[settings[0]['align']]}   Right-click = choose a type   #{'Backspace = take back the last run   ' if back_to?}Esc = stop"
      elsif @topping then 'Ctrl = back   or type a height'
      elsif @runs.empty? then "#{'Ctrl = click the upper floor   ' unless @group}Arrows = lock   Shift = hold   type #{ramp? ? 'a length' : '9r = nine risers'}   Esc = #{@group ? 'stop' : 'back'}"
      else "Enter = finish   Backspace = step back   #{starting? ? 'Ctrl = automatic landing' : 'Arrows = lock   Shift = hold   Ctrl = place start freely'}"
      end
    end

    # The bar on the screen: what Revit has in its options bar for a stair.
    def settings_bar
      model = Sketchup.active_model
      d = JNRStair.draft(model)
      s, type = settings
      types = Store.types(model)
      lay = [{ id: 'yes', kind: :yes, off: @runs.empty?, tip: 'Finish here (Enter)', set: -> { commit(model.active_view) } },
             { id: 'no', kind: :no, tip: 'Stop, without what is not finished', set: -> { model.select_tool(nil) } }]
      auto = d['free'] ? 'no' : 'yes'
      landing = { id: 'free', label: 'Automatic landing', now: auto, value: auto.capitalize, options: [%w[yes Yes], %w[no No]], kind: :next,
                  tip: 'Yes: a landing joins the runs. No: none is made by itself, and you click where each run starts', set: ->(v) { d['free'] = v == 'no'; @free = d['free'] && @runs.any?; @offset = nil } }
      return lay + [landing] if @group
      lay << JNRStair.type_item(model, d, types)
      if @runs.empty?
        words = { 'center' => 'Centre', 'left' => 'Left edge', 'right' => 'Right edge' }
        lay << { id: 'align', kind: :next, label: 'Line', now: d['align'], value: words[d['align']], options: words.to_a, tip: 'Which part of the stair the line you draw is (Tab)', set: ->(v) { d['align'] = v } }
        lay << { id: 'shift', kind: :length, label: 'Offset', value: "#{d['shift'].to_f.round(1)} mm", tip: 'How far the stair is to the left of the line you draw. Minus is to the right', set: ->(v) { d['shift'] = [[v, -5000.0].max, 5000.0].min } }
      end
      w = Kernel.layout(s.merge('runs' => []), type)['width']
      lay << { id: 'width', kind: :length, label: 'Width', value: "#{w.round(1)} mm", tip: 'Width of the runs. Type 0 for the width of the type', set: ->(v) { a, b = Kernel::LIMITS['width']; d['width'] = v < 1 ? 0.0 : [[v, a].max, b].min.to_f } }
      lay << JNRStair.height_item(d, type)
      # Only where there is such a rule, and not when all landings are left to the person who draws.
      type['flight'] > 0 || (Kernel.ramp?(type) && !d['free']) ? lay + [landing, JNRStair.rest_item(d, Store.types(model)[d['type']])] : lay + [landing]
    end

    # Right-click menu while drawing.
    def getMenu(menu)
      if @origin.nil? && @group.nil?
        model = Sketchup.active_model
        d = JNRStair.draft(model)
        types = Store.types(model)
        Native.type_menu(menu, types.keys.select { |k| types[k]['form'] == types[d['type']]['form'] }, d['type']) { |n| d['type'] = n; d['width'] = d['going'] = 0.0; d['flight'] = nil; Panel.refresh; refresh }
        menu.add_item('End at a height I click') { @topping = true; refresh }
        menu.add_item('Sizes and heights') { Panel.show }
        menu.add_item('Help') { Native.help('draw') }
        menu.add_separator
      end
      menu.add_item(ramp? ? 'Finish the ramp straight on' : 'Use all remaining risers') { finish_all } if @runs.any? && remaining > 0
      menu.add_item('Finish here') { commit(Sketchup.active_model.active_view) } if @runs.any?
      menu.add_item(@group && @runs == @was || back_to? ? 'Take back the last run' : 'Step back') { panel_action('t_back') } if panel_state['back']
      menu.add_separator
      { 'Lock to red axis' => 0, 'Lock to green axis' => 1 }.each do |t, i|
        menu.add_item(t) do
          @lock = axis_pair[i]
          refresh
        end
      end
      if @lock
        menu.add_item('Release lock') do
          @lock = nil
          refresh
        end
      end
      menu.add_separator
      menu.add_item('Cancel') { panel_action('t_cancel') }
      true
    end

    def finish_all
      s, type = settings
      drawn = @runs.length
      @runs = Kernel.fill(@runs, type, s['height'], s['steps'])
      more = @runs.length - drawn
      commit(Sketchup.active_model.active_view)
      return unless more > 0 && drawn > 0
      Panel.say("#{more == 1 ? 'A landing was' : "#{more} landings were"} added, as there is one after every #{type['flight'].round} mm up. To go on without, change Landing after a rise of in the panel to 0.")
    end

    def ramp?
      Kernel.ramp?(settings[1])
    end

    # Risers for a stair, length for a ramp.
    def amount(n)
      return "#{n} riser#{'s' if n != 1}" unless ramp?
      s, type = settings
      "#{(n * Kernel.going_of(s, type) * MM).to_l} of ramp"
    end

    # What the panel shows while drawing, with buttons for people who do not know the keys.
    def panel_state
      { 'title' => "#{@group ? 'Continuing' : 'Drawing'} a #{ramp? ? 'ramp' : 'stair'}", 'text' => hint, 'draws' => true, 'finish' => @runs.any?,
        'back' => back_to? || (!@origin.nil? && !(@group && @runs.empty?)), 'placed' => @runs.map { |q| q['n'] }.inject(0, :+) }
    end

    def panel_action(name)
      model = Sketchup.active_model
      case name
      when 't_finish' then commit(model.active_view)
      when 't_back'
        step_back
        refresh
      else model.select_tool(nil)
      end
    end

    def status
      text = hint
      Sketchup.status_text = JNRStairRailing::Units.text([lock_text, text, keys_text].compact.join('  |  '))
      if text != @told
        @told = text
        Panel.refresh
      end
      Sketchup.vcb_label = @origin.nil? && @group.nil? ? 'Height' : ramp? ? 'Length or +0.5e' : 'Length, 9r or +2.4e'
      q = @ghost && @lay && @lay['runs'].last
      Sketchup.vcb_value = q ? (q['len'] * MM).to_l.to_s : @origin.nil? && @group.nil? ? (settings[0]['height'] * MM).to_l.to_s : ''
    end

    def getExtents
      b = Geom::BoundingBox.new
      b.add(@origin) if @origin
      b.add(@corners) if @corners
      b.add(@ip.position) if @ip && @ip.valid?
      b
    end

    def draw(view)
      placed, ghost = @view_parts
      paint(view, placed, [120, 120, 115], 110) if placed
      paint(view, ghost, PINK, 80) if ghost
      if @origin.nil? || @cursor.nil? || (@free && @offset.nil?)
        @ip.draw(view) if @ip && @ip.valid?
      end
      if @origin && @ghost && (w = @hold || @lock)
        view.line_width = 2
        a = axis_pair
        view.drawing_color = if w.parallel?(a[0]) then 'red' elsif w.parallel?(a[1]) then Sketchup::Color.new(0, 140, 0) else Sketchup::Color.new(*PINK) end
        q = @lay['runs'].last
        e = Builder.pt(q['s'][0], q['s'][1], q['z0']).transform(@tr)
        view.draw(GL_LINES, [e.offset(w, -5000 * MM), e.offset(w, 9000 * MM)])
      end
      draw_start(view) if @snap && @xy && starting?
      hud(view) if @ghost && @lay && @xy
    end

    def paint(view, parts, rgb, alpha)
      tris, lines, labels = parts
      view.drawing_color = Sketchup::Color.new(*rgb, alpha)
      view.draw(GL_TRIANGLES, tris) if tris.any?
      return if lines.empty?
      view.line_width = 1
      view.line_stipple = ''
      view.drawing_color = Sketchup::Color.new(*rgb)
      view.draw(GL_LINES, lines)
      labels.each { |p, t| view.draw_text(view.screen_coords(p), t, size: 9, bold: true) }
    end

    # Where the next run would start: lines when it is in line with the last run, and how far away it is.
    def draw_start(view)
      strip(view, *@snap[:end], 4)
      view.draw_points([@cursor], 10, 2, Sketchup::Color.new(*PINK))
      # Dashes, each a piece of the guide.
      @snap[:lines].each do |a, b|
        way = b - a
        20.times { |i| strip(view, a.offset(way, way.length * i / 20.0), a.offset(way, way.length * (i + 0.6) / 20.0), 2) }
      end
      on, side = @snap[:at]
      far = "#{(on * MM).to_l} on, #{(side.abs * MM).to_l} to the #{side >= 0 ? 'left' : 'right'}"
      tag(view, [@snap[:names].any? ? @snap[:names].join(', ').capitalize : 'Start of the next run', far])
    end

    # A line on the screen as a thin filled shape, which every version shows.
    def strip(view, a, b, wide)
      a, b = view.screen_coords(a), view.screen_coords(b)
      l = Math.hypot(b.x - a.x, b.y - a.y)
      return if l < 0.5 || l > 20_000
      u, v = (b.y - a.y) / l * wide / 2, (a.x - b.x) / l * wide / 2
      view.drawing_color = Sketchup::Color.new(*PINK)
      view.draw2d(GL_QUADS, [[a.x + u, a.y + v], [b.x + u, b.y + v], [b.x - u, b.y - v], [a.x - u, a.y - v]].map { |x, y| Geom::Point3d.new(x, y, 0) })
    end

    def tag(view, rows)
      x, y = @xy[0] + 22, @xy[1] + 18
      w = rows.map { |t| view.text_bounds(ORIGIN, t, size: 10, bold: true).width }.max + 14
      view.drawing_color = Sketchup::Color.new(*PINK)
      view.draw2d(GL_QUADS, [[x - 6, y - 4], [x - 6 + w, y - 4], [x - 6 + w, y + rows.length * 18], [x - 6, y + rows.length * 18]].map { |a| Geom::Point3d.new(a[0], a[1], 0) })
      view.draw_text(Geom::Point3d.new(x, y, 0), rows.join("\n"), size: 10, bold: true, color: 'white')
    end

    def hud(view)
      q = @lay['runs'].last
      left_over = @lay['count'] - @lay['placed']
      z = (@origin.z + q['z1'] * MM).to_l
      text = ramp? ? "#{(q['len'] * MM).to_l} long, #{(left_over * @lay['going'] * MM).to_l} to go\ntop of run #{z}" : "#{q['n']} riser#{'s' if q['n'] != 1}, #{left_over} to go\ntop of run #{z}"
      _, type = settings
      due = left_over > 0 && type['flight'] > 0 && q['n'] >= Kernel.longest(type, @lay['riser'], @lay['count'])
      text += "\na landing is due here" if due
      x = @xy[0] + 22
      y = @xy[1] + 18
      view.drawing_color = Sketchup::Color.new(*PINK)
      view.draw2d(GL_QUADS, [[x - 6, y - 4], [x + 180, y - 4], [x + 180, y + (due ? 54 : 36)], [x - 6, y + (due ? 54 : 36)]].map { |a| Geom::Point3d.new(a[0], a[1], 0) })
      view.draw_text(Geom::Point3d.new(x, y, 0), text, size: 10, bold: true, color: 'white')
    end
  end

  # Click a drawn face to turn it into a profile. Works inside groups and components.
  class FaceTool
    def initialize(&done)
      @done = done
    end

    def activate
      JNRStair.tool = self
      Sketchup.status_text = JNRStairRailing::Units.text(hint)
      Panel.refresh
    end

    def deactivate(view)
      JNRStair.tool = nil if JNRStair.tool.equal?(self)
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
      JNRStair.outline_at(view, x, y)
    end

    def onMouseMove(_f, x, y, view)
      hit = pick(view, x, y)
      return if hit == @hit
      @hit = hit
      @lines = hit ? JNRStair.outline_lines(hit) : nil
      view.invalidate
    end

    def onLButtonDown(_f, x, y, view)
      hit = pick(view, x, y)
      @problem = nil
      if hit.nil? then @problem = 'There is no outline here. Click a flat face, or a line of a closed shape.'
      else
        begin
          pr = JNRStair.capture(*hit)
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
      view.drawing_color = Sketchup::Color.new(*DrawTool::PINK)
      view.draw(GL_LINES, @lines)
    end
  end

  # First click sets the base, second click sets the top.
  class ElevationTool
    def initialize(only = nil)
      @step = only || 'base'
      @only = only
    end

    def activate
      @ip = Sketchup::InputPoint.new
      JNRStair.tool = self
      status
    end

    def deactivate(view)
      JNRStair.tool = nil if JNRStair.tool.equal?(self)
      Panel.refresh
      view.invalidate
    end

    def refresh() end

    def hint
      "Click a point at the #{@step == 'base' ? 'bottom' : 'top'} of the stair."
    end

    def panel_state
      { 'title' => 'Picking a height', 'text' => hint, 'draws' => false, 'finish' => false, 'back' => false, 'placed' => 0 }
    end

    def panel_action(_name)
      Sketchup.active_model.select_tool(nil)
    end

    def status
      Sketchup.status_text = JNRStairRailing::Units.text("#{hint}  |  or type a height and press Enter")
      Sketchup.vcb_label = @step == 'base' ? 'Bottom height' : 'Top height'
      Sketchup.vcb_value = ''
      Panel.refresh
    end

    def onMouseMove(_f, x, y, view)
      @ip.pick(view, x, y)
      view.tooltip = "#{@step == 'base' ? 'Bottom' : 'Top'}: #{@ip.position.z.to_l}" if @ip.valid?
      view.invalidate
    end

    def onLButtonDown(_f, x, y, view)
      @ip.pick(view, x, y)
      return unless @ip.valid?
      take(@ip.position.z.to_f / MM, view)
    end

    def enableVCB?
      true
    end

    # A height can be typed instead of clicked.
    def onUserText(text, view)
      take(text.to_l.to_f / MM, view)
    rescue ArgumentError
      UI.beep
    end

    def take(height, view)
      Panel.set_instance(@step, height)
      if @only || @step == 'top' then view.model.select_tool(nil)
      else
        @step = 'top'
        status
      end
    end

    def getExtents
      Geom::BoundingBox.new.add(@ip.valid? ? @ip.position : ORIGIN)
    end

    def draw(view)
      @ip.draw(view) if @ip.valid?
    end
  end

  [DrawTool, FaceTool, ElevationTool].each { |k| k.send(:prepend, Native::Coached) }
end
