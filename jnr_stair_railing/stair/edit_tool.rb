module JNRStair
  # What Edit and Combine share: telling the panel and status bar, and the see-through result.
  module Reshape
    RED = [184, 15, 15].freeze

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

    def enableVCB?() true end

    def status
      Sketchup.status_text = JNRStairRailing::Units.text("#{hint}  |  #{keys}")
      return if hint == @told
      @told = hint
      Panel.refresh
    end

    def nice(text, type) Kernel.ramp?(type) ? text.gsub('stair', 'ramp') : text end

    # Works out the shape once for each new result, however often the mouse moves.
    def show(spec, type, tr)
      key = [spec, type, tr.to_a]
      return if key == @shown
      @shown = key
      lay = Kernel.layout(spec, type)
      @why, @warn = lay['shape'] ? Shape.trouble(lay) : Plan.trouble(lay, type)
      @view_parts = Preview.parts(lay, type, tr, 0...lay['runs'].length)
      @lay = lay
    end

    def hide
      @shown = @view_parts = @why = @warn = @lay = nil
    end

    def paint(view, parts, rgb)
      tris, lines, labels = parts
      view.drawing_color = Sketchup::Color.new(*rgb, 70)
      view.draw(GL_TRIANGLES, tris) if tris.any?
      return if lines.empty?
      view.line_width = 1
      view.line_stipple = ''
      view.drawing_color = Sketchup::Color.new(*rgb)
      view.draw(GL_LINES, lines)
      labels.each { |p, t| view.draw_text(view.screen_coords(p), t, size: 9, bold: true) }
    end

    # A short text beside the cursor. Red when it can not be done.
    def note(view, text, bad)
      return unless @xy && text && !text.empty?
      text = JNRStairRailing::Units.text(text)
      rows = text.split("\n")
      wide = rows.map(&:length).max * 7 + 14
      # Kept inside the window.
      x = [[@xy[0] + 22, view.vpwidth - wide - 6].min, 8].max
      y = [[@xy[1] + 18, view.vpheight - 17 * rows.length - 6].min, 6].max
      view.drawing_color = Sketchup::Color.new(*(bad ? RED : DrawTool::PINK))
      view.draw2d(GL_QUADS, [[x - 6, y - 4], [x + wide, y - 4], [x + wide, y + 17 * rows.length], [x - 6, y + 17 * rows.length]].map { |a| Geom::Point3d.new(a[0], a[1], 0) })
      view.draw_text(Geom::Point3d.new(x, y, 0), text, size: 10, bold: true, color: 'white')
    end

    # Where the line of sight meets a level, in front of the camera.
    def level_point(view, x, y, z)
      hit = Geom.intersect_line_plane(view.pickray(x, y), [Geom::Point3d.new(0, 0, z), Z_AXIS])
      hit && (hit - view.camera.eye).dot(view.camera.direction) > 0 ? hit : nil
    end
  end

  # Changes the shape of a finished stair: drag runs and turns, add or remove landings.
  class EditTool
    include Reshape
    MODES = { 'drag' => 'Drag', 'line' => 'Line up an edge', 'add' => 'Add landing', 'remove' => 'Remove landing', 'outline' => "Change a landing's outline" }.freeze
    CLOSE = 14 # pixels
    FAR = 50_000 # how far the dashed line goes, mm

    attr_reader :group, :mode

    # Leaving it puts back whatever was out of sight.
    def deactivate(view)
      super
      JNRStairRailing::Focus.done(view.model)
    end

    def initialize(group, mode = 'drag')
      @group = group
      @mode = MODES.key?(mode) ? mode : 'drag'
    end

    def activate
      @ip = Sketchup::InputPoint.new
      JNRStair.tool = self
      update
      status
      Sketchup.active_model.active_view.invalidate
    end

    def mode=(name)
      return unless MODES.key?(name)
      @mode = name
      drop
      update
      status
    end

    def refresh
      drop
      update
      Sketchup.active_model.active_view.invalidate
    end

    def drop
      @drag = @hot = @ghost = @problem = @hold = @line = @ref = @ref_key = @move = @along = @lock = @way = nil
      hide
    end

    # Reads the stair again. It may have been changed in the panel, undone or deleted.
    def update
      return Sketchup.active_model.select_tool(nil) unless Store.stair?(@group)
      @spec = Store.spec(@group)
      @type = Store.type_of(@group.model, @group, @spec)
      @tr = Builder.frame_of(@group)
      @now = Kernel.layout(@spec, @type)
      @handles = @mode == 'drag' ? handles : []
      @own = Preview.parts(@now, @type, @tr, 0...@now['runs'].length)[1]
      @edges = @mode == 'line' ? LineUp.edges(@now, @tr) : []
    end

    def stale?
      return true unless Store.stair?(@group)
      return false if @spec == Store.spec(@group) && @tr.to_a == Builder.frame_of(@group).to_a
      true
    end

    def point(p, z) Builder.pt(p[0], p[1], z).transform(@tr) end

    # A triangle at the end of each run, and a square on each run after the first.
    def handles
      runs = @now['runs']
      full = @spec['complete'] && runs.length == 1
      runs.each_with_index.flat_map do |q, i|
        out = []
        out << { kind: :end, i: i, at: point(q['e'], q['z1']) } unless full || (i.zero? && i == runs.length - 1 && @spec['complete'])
        out << { kind: :mid, i: i, at: point(Kernel.add(q['s'], q['d'], q['len'] / 2), (q['z0'] + q['z1']) / 2) } if i > 0 && q['len'] > 300
        out
      end
    end

    # ---------- text ----------

    def hint
      return @problem if @problem
      text = case @mode
             when 'line'
               if @line.nil? then @hot ? "Click to line up this #{@hot[:kind] == :landing ? 'landing edge' : "#{@hot[:name]} of run #{@hot[:i] + 1}"}." : 'Click the edge of a run or landing that should move.'
               elsif @ghost then "Click to line it up.#{' The rest moves along.' if @along}"
               else 'Now click the wall, line or guide it should line up with.'
               end
             when 'add' then @hot ? 'Click to put a landing here. The rest of the stair moves along.' : 'Move over a run, to the step where the landing should come.'
             when 'remove'
               if @now['runs'].length < 2 then 'This stair has no landings.'
               else @hot ? 'Click to remove this landing. Its two runs become one straight run.' : 'Move over the landing to remove.'
               end
             when 'outline'
               if @now['runs'].length < 2 then 'This stair has no landings.'
               else @hot ? 'Click to change the outline of this landing.' : 'Move over the landing to change.'
               end
             else
               if @drag then @drag[:kind] == :end ? 'Click where this run should end. Move sideways to turn it.' : 'Click where this run should go. The landing is reshaped.'
               elsif @handles.empty? then 'This stair is one straight run. Add a landing first, then you can turn or move what comes after it.'
               else 'Drag a triangle to make a run longer, shorter or turn it. Drag a square to move a run.'
               end
             end
      nice(text, @type)
    end

    def keys
      return [lock_text, 'Arrows = lock   Shift = hold the direction   Esc = leave as it was', @drag[:kind] == :end ? 'or type 9r, 90d or a length' : 'or type a distance'].compact.join('   ') if @drag
      return @line ? 'Esc = choose another edge' : 'Tab = drag   Ctrl+Z = undo   Esc = done' if @mode == 'line'
      return 'Tab = line up with a wall or line   Ctrl+Z = undo   Esc = done' if @mode == 'drag'
      'Ctrl+Z = undo   Esc = done'
    end

    def panel_state
      { 'title' => nice('Editing the stair', @type), 'text' => hint, 'draws' => false, 'finish' => false, 'back' => false, 'placed' => 1, 'edit' => @mode }
    end

    def panel_action(_name) Sketchup.active_model.select_tool(nil) end

    # ---------- mouse ----------

    def onMouseMove(_f, x, y, view)
      refresh if stale? && Store.stair?(@group)
      return unless Store.stair?(@group)
      @xy = [x, y]
      if @drag then pull(view, x, y)
      elsif @line then aim(view, x, y)
      else
        hot = find(view, x, y)
        if hot != @hot
          @hot = hot
          @problem = nil
          try
        end
      end
      status
      view.invalidate
    end

    def find(view, x, y)
      case @mode
      when 'drag'
        q = Geom::Point3d.new(x, y, 0)
        near = @handles.map { |h| s = view.screen_coords(h[:at]); [Geom::Point3d.new(s.x, s.y, 0).distance(q).to_f, h] }.min_by(&:first)
        near && near[0] < CLOSE ? near[1] : nil
      when 'line' then LineUp.nearest(view, @edges, x, y)
      when 'add' then step_at(view, x, y)
      else landing_at(view, x, y)
      end
    end

    def ray(view, x, y)
      t = @tr.inverse
      p, v = view.pickray(x, y)
      [p.transform(t), v.transform(t)]
    end

    def step_at(view, x, y)
      p, v = ray(view, x, y)
      k = @now['riser'] / @now['going']
      hits = @now['runs'].each_with_index.map do |q, i|
        next if q['n'] < 2 || q['len'] < 0.01
        z = q['z0'] + (@now['ramp'] ? 0 : @now['riser'])
        n = Geom::Vector3d.new(-q['d'][0] * k, -q['d'][1] * k, 1)
        at = Geom.intersect_line_plane([p, v], [Builder.pt(q['s'][0], q['s'][1], z), n])
        next unless at && (at - p).dot(v) > 0
        r = Kernel.sub([at.x / MM, at.y / MM], q['s'])
        u = Kernel.dot(r, q['d'])
        next if u < 0 || u > q['len'] || Kernel.dot(r, Kernel.left(q['d'])).abs > q['w'] / 2
        n = (u / @now['going']).floor + 1
        [at.distance(p), { kind: :step, i: i, k: [[n, 1].max, q['n'] - 1].min }]
      end.compact
      hits.empty? ? nil : hits.min_by(&:first)[1]
    end

    def landing_at(view, x, y)
      p, v = ray(view, x, y)
      hits = @now['landings'].each_with_index.map do |l, i|
        at = Geom.intersect_line_plane([p, v], [Builder.pt(0, 0, l['z']), Z_AXIS])
        next unless at && (at - p).dot(v) > 0
        c = [at.x / MM, at.y / MM]
        next unless Kernel.fan(l['poly']).any? { |t| s = 3.times.map { |j| Kernel.cross(Kernel.sub(t[j], t[j - 1]), Kernel.sub(c, t[j - 1])) }; s.all? { |a| a >= 0 } || s.all? { |a| a <= 0 } }
        [at.distance(p), { kind: :landing, i: i }]
      end.compact
      hits.empty? ? nil : hits.min_by(&:first)[1]
    end

    # Shows what a click would do.
    def try
      hide
      @ghost = nil
      return if @hot.nil? || %w[drag line outline].include?(@mode)
      @ghost = @mode == 'add' ? Plan.split(@spec, @type, @hot[:i], @hot[:k]) : Plan.merge(@spec, @hot[:i])
      show(@ghost, @type, @tr)
    rescue RuntimeError => e
      @problem = e.message
    end

    # Shows the chosen edge on the line or wall under the cursor. The stair's own edges will do too.
    def aim(view, x, y)
      ref = LineUp.reference(view, @ip, @group, x, y)
      own = nil
      # A guide that runs the right way wins from something close to it that does not.
      if ref.is_a?(Hash) && !LineUp.along?(ref, @line) && (g = LineUp.guide(view, x, y)) && LineUp.along?(g, @line) then ref = g end
      if ref.nil? && (own = LineUp.nearest(view, @edges - [@line], x, y))
        ref = LineUp.line(own[:a], own[:b])
      end
      at, dir = LineUp.flatten(ref, @line, @tr) if ref.is_a?(Hash)
      # Worked out once for each line or wall, however far the mouse goes along it.
      key = at ? [Kernel.dot(at, @line[:m]).round(2), dir && dir.map { |c| c.round(5) }, own.nil?] : ref
      return if key && key == @ref_key
      @ref_key = key
      @ref = ref.is_a?(Hash) ? ref : nil
      @problem = ref.is_a?(String) ? ref : nil
      @ghost = @move = @along = nil
      hide
      return unless @ref
      @ghost, move, @along = Plan.line_up(@spec, @type, @line, at, dir, !own.nil?)
      @move = Geom::Vector3d.new(move[0] * MM, move[1] * MM, 0).transform(@tr) if move.any? { |c| c.abs > 0.001 }
      show(@ghost, @type, @move ? Geom::Transformation.new(@move.to_a) * @tr : @tr)
    rescue RuntimeError => e
      @problem = e.message
    end

    # A corner or edge elsewhere in the model wins. Those of the stair and its railings do not, as
    # they move along.
    def cursor(view, x, y)
      z = @drag[:at].z
      @ip.pick(view, x, y)
      if @ip.valid? && (@ip.vertex || @ip.edge) && @ip.instance_path.to_a.none? { |e| e == @group || (e.is_a?(Sketchup::Group) && e.get_attribute('JNR_Railing', 'spec')) }
        p = @ip.position
        return Geom::Point3d.new(p.x, p.y, z)
      end
      level_point(view, x, y, z)
    end

    def pull(view, x, y)
      p = cursor(view, x, y)
      return unless p
      q = p.transform(@tr.inverse)
      pt = [q.x / MM, q.y / MM]
      i = @drag[:i]
      from = [@drag[:from].x / MM, @drag[:from].y / MM]
      way = @hold || (@lock && local(@lock))
      if @drag[:kind] == :end
        # A run goes either way along a locked direction, whichever the cursor is nearer to.
        s = @now['runs'][i]['s']
        way = way.map(&:-@) if way && !@hold && Kernel.dot(Kernel.sub(pt, s), way) < 0
        new = Plan.aim(@spec, @type, i, pt, way)
      else
        @way = Kernel.sub(pt, from) unless way
        pt = Kernel.add(from, way, Kernel.dot(Kernel.sub(pt, from), way)) if way
        to = Kernel.sub(pt, Kernel.sub(from, @now['runs'][i]['s']))
        new = way ? Plan.place(@spec, @type, i, to) : Plan.shift(@spec, @type, i, to)
      end
      return if new == @ghost
      @ghost = new
      show(new, @type, @tr)
    end

    def onLButtonDown(_f, x, y, view)
      return unless Store.stair?(@group)
      if @drag
        onMouseMove(0, x, y, view)
        return finish(view)
      end
      onMouseMove(0, x, y, view)
      return (@ghost ? finish(view) : UI.beep) if @line
      return unless @hot
      if @mode == 'outline'
        g, i = @group, @hot[:i]
        view.model.select_tool(nil)
        return OpenEdit.landing(g, i)
      end
      if @mode == 'line'
        @line = @hot
        @hot = @problem = @ref_key = nil
        status
        return view.invalidate
      end
      if @mode == 'drag'
        @drag = @hot
        @drag = @drag.merge(from: @drag[:at].transform(@tr.inverse))
        @down = [x, y]
        @problem = nil
        status
        view.invalidate
      else finish(view)
      end
    end

    # Press, move and let go works as well as two clicks.
    def onLButtonUp(_f, x, y, view)
      return unless @drag && @down
      far = (x - @down[0]).abs + (y - @down[1]).abs
      @down = nil
      return if far < 10
      onMouseMove(0, x, y, view)
      finish(view)
    end

    def finish(view)
      new = @ghost
      why = @why
      warn = @warn
      move = @move
      title = @mode == 'line' ? 'Line up edge' : @mode == 'add' ? 'Add landing' : @mode == 'remove' ? 'Remove landing' : 'Change run'
      drop
      if new.nil? || (new == @spec && !move) then @problem = nil
      elsif why then @problem = "#{why} Nothing was changed."
      else
        kept = @problem
        done = Builder.operation(@group.model, nice(title, @type)) do
          @group.transform!(Geom::Transformation.new(move.to_a)) if move
          Builder.build(@group, new, @type)
        end
        @problem = kept
        Panel.say([nice('Stair updated. Ctrl+Z in SketchUp undoes it.', @type), warn].compact.join(' ')) if done
      end
      update
      status
      Panel.refresh
      view.invalidate
    end

    # ---------- keys and typed values ----------

    def onKeyDown(key, repeat, _f, view)
      if key == 9 && repeat <= 1 && !@drag && %w[drag line].include?(@mode)
        self.mode = @mode == 'drag' ? 'line' : 'drag'
        view.invalidate
        return true
      end
      return unless repeat <= 1 && @drag
      if key == CONSTRAIN_MODIFIER_KEY
        if @drag[:kind] == :end then @hold = (@lay || @now)['runs'][@drag[:i]]['d']
        elsif @way && (n = Math.hypot(*@way)) > 1 then @hold = @way.map { |c| c / n }
        end
      elsif [VK_LEFT, VK_RIGHT, VK_UP, VK_DOWN].include?(key) then lock(key, view)
      else return
      end
      pull(view, *@xy) if @xy
      status
      view.invalidate
      true
    end

    # Right = red, left = green, down = like the edge or wall under the cursor, up = free.
    # The same key again lets go, as in SketchUp.
    def lock(key, view)
      @problem = nil
      return @lock = nil if key == VK_UP
      if @drag[:kind] == :end && @drag[:i].zero?
        @problem = nice('The first run sets the direction of the whole stair, so only its length can change here.', @type)
        return UI.beep
      end
      a = view.model.axes
      v = if key == VK_DOWN
            ref = @xy && LineUp.reference(view, @ip, @group, *@xy)
            ref.is_a?(Hash) && ref[:dir] ? Geom::Vector3d.new(ref[:dir][0], ref[:dir][1], 0) : nil
          else key == VK_RIGHT ? a.xaxis : a.yaxis
          end
      v &&= Geom::Vector3d.new(v.x, v.y, 0)
      if v.nil? || v.length < 0.001
        @problem = 'Point at an edge, wall or guide first, then press Down.'
        return UI.beep
      end
      v = v.normalize
      @lock = @lock && @lock.parallel?(v) ? nil : v
      @named = { VK_RIGHT => 'RED', VK_LEFT => 'GREEN' }[key] || 'EDGE'
    end

    def lock_text() @hold ? 'DIRECTION HELD (Shift)' : @lock ? "LOCKED TO #{@named} (Up arrow = free)" : nil end

    # A direction of the model, in the stair's own plan.
    def local(v)
      q = v.transform(@tr.inverse)
      [q.x.to_f, q.y.to_f]
    end

    def onKeyUp(key, _r, _f, view)
      return unless key == CONSTRAIN_MODIFIER_KEY
      @hold = nil
      pull(view, *@xy) if @drag && @xy
      status
      view.invalidate
    end

    # 9r = steps, 90d = turn, anything else = a length
    def onUserText(text, view)
      return UI.beep unless @drag
      i = @drag[:i]
      t = text.strip
      lay = @lay || @now
      new = if @drag[:kind] == :end
              if t =~ /\A(\d+)\s*r\z/i then sized(@ghost || @spec, i, $1.to_i)
              elsif t =~ /\A([-+]?[\d.,]+)\s*(d|deg|°)\z/i then Plan.turn(@ghost || @spec, @type, i, $1.tr(',', '.').to_f)
              else sized(@ghost || @spec, i, Plan.steps(t.to_l.to_f / MM, @now))
              end
            else
              a = @now['runs'][i]['s']
              v = Kernel.sub(lay['runs'][i]['s'], a)
              far = Math.hypot(*v)
              v = far < 1 ? @now['runs'][i - 1]['d'] : v.map { |c| c / far }
              to = Kernel.add(a, v, t.to_l.to_f / MM)
              @lock || @hold ? Plan.place(@spec, @type, i, to) : Plan.shift(@spec, @type, i, to)
            end
      @ghost = new
      show(new, @type, @tr)
      finish(view)
    rescue ArgumentError
      UI.beep
    rescue RuntimeError => e
      @problem = e.message
      status
      view.invalidate
    end

    def sized(spec, i, n)
      raise "The last run takes what the others leave. Change the run before it." if i == spec['runs'].length - 1 && spec['complete']
      Plan.stretch(spec, @type, i, n)
    end

    def onCancel(reason, view)
      return if reason == 2 # an undo: the stair is read again at the next move
      if @drag || @line
        drop
        update
        status
        view.invalidate
      else view.model.select_tool(nil)
      end
    end

    # Right-click menu, for people who do not use the panel.
    def getMenu(menu)
      MODES.each { |k, v| menu.add_item(v) { self.mode = k } unless k == @mode }
      menu.add_separator
      menu.add_item('Done') { Sketchup.active_model.select_tool(nil) }
      true
    end

    # ---------- display ----------

    def getExtents
      b = Geom::BoundingBox.new
      b.add(@handles.map { |h| h[:at] }) if @handles && @handles.any?
      b.add(@ref[:show]) if @ref && @ref[:show]
      b.add(@view_parts[1]) if @view_parts && @view_parts[1].any?
      b.add(@group.bounds.min, @group.bounds.max) if Store.stair?(@group) && !@group.bounds.empty?
      b
    end

    def draw(view)
      return unless Store.stair?(@group)
      stand_out(view) unless @mode == 'line'
      paint(view, @view_parts, @why ? RED : DrawTool::PINK) if @view_parts
      draw_edges(view) if @mode == 'line'
      draw_way(view) if @drag && (@hold || @lock)
      unless @drag
        { end: 7, mid: 2 }.each do |kind, style|
          pts = (@handles || []).select { |h| h[:kind] == kind && !h.equal?(@hot) }.map { |h| h[:at] }
          view.draw_points(pts, 14, style, Sketchup::Color.new(*DrawTool::PINK)) if pts.any?
        end
        view.draw_points([@hot[:at]], 20, @hot[:kind] == :end ? 7 : 2, Sketchup::Color.new(26, 26, 26)) if @hot && @hot[:at]
      end
      note(view, about, !@why.nil?) if @ghost && @lay
    end

    # The rest of the model goes pale, and this stair keeps clear lines. Lining up needs the rest, so not there.
    def stand_out(view)
      JNRStairRailing::Focus.veil(view) unless JNRStairRailing::Focus.away?(view.model)
      return if @own.nil? || @own.empty?
      view.line_width = 2
      view.line_stipple = ''
      view.drawing_color = Sketchup::Color.new(26, 26, 26)
      view.draw2d(GL_LINES, @own.map { |p| s = view.screen_coords(p); Geom::Point3d.new(s.x, s.y, 0) })
    end

    # A dashed line the way it is held, in the color of the axis.
    def draw_way(view)
      q = (@lay || @now)['runs'][@drag[:i]]
      v = @hold || local(@lock)
      at = @drag[:kind] == :end ? q['s'] : [@drag[:from].x / MM, @drag[:from].y / MM]
      view.line_width = 2
      view.line_stipple = '-'
      view.drawing_color = @hold ? Sketchup::Color.new(26, 26, 26) : { 'RED' => 'red', 'GREEN' => 'green' }[@named] || Sketchup::Color.new(*DrawTool::PINK)
      view.draw(GL_LINES, [-FAR, FAR].map { |k| point(Kernel.add(at, v, k), q['z0']) })
      view.line_stipple = ''
    end

    def draw_edges(view)
      view.line_stipple = ''
      view.drawing_color = Sketchup::Color.new(*DrawTool::PINK)
      view.line_width = 2
      rest = @line ? [] : (@edges || []) - [@hot]
      rest.each { |h| view.draw2d(GL_LINES, flat(view, h)) }
      view.line_width = 6
      view.drawing_color = Sketchup::Color.new(26, 26, 26)
      pick = @line || @hot
      view.draw2d(GL_LINES, flat(view, pick)) if pick
      return unless @ref && @ref[:show]
      view.line_width = 3
      view.drawing_color = Sketchup::Color.new(*DrawTool::PINK)
      view.draw(GL_LINES, @ref[:show])
    end

    # On top of everything, so that an edge behind a railing can be seen too.
    def flat(view, h) [h[:a], h[:b]].map { |p| s = view.screen_coords(p); Geom::Point3d.new(s.x, s.y, 0) } end

    # The steps in each run, or what is in the way.
    def about
      return @why if @why
      if @lay['ramp'] then text = @lay['runs'].map { |q| (q['len'] * MM).to_l.to_s }.join(' + ')
      else text = "#{@lay['runs'].map { |q| q['n'] }.join(' + ')} steps"
      end
      i = @drag ? @drag[:i] : 0
      text += ", turn #{@ghost['runs'][i]['turn'].to_f.round(1).to_s.sub(/\.0\z/, '')}\u00B0" if i > 0
      [text, @warn].compact.join("\n")
    end
  end

  # Two stairs that meet at one height become one stair.
  class CombineTool
    include Reshape

    def initialize(chosen = [])
      @first, @second = chosen
      @unsorted = !@second.nil? # SketchUp does not tell which one was selected first
    end

    def activate
      JNRStair.tool = self
      try
      status
      Sketchup.active_model.active_view.invalidate
    end

    def refresh
      @first = nil unless Store.stair?(@first)
      @second = nil unless Store.stair?(@second)
      try
      status
      Sketchup.active_model.active_view.invalidate
    end

    def hint
      if @first.nil? then 'Click the first stair or ramp.'
      elsif @second.nil? then @problem || "Click the stair or ramp to join to #{@first.name}. The lower one goes first."
      elsif @refused || @why then "#{@refused || @why} Move or change one of them, or click another one."
      else "Click to make them one.#{" #{@result['notes'].join(' ')}" if @result && @result['notes'].any?}"
      end
    end

    def keys
      return 'Esc = done' unless @first
      other = @result && (@result['ways'] - [@result['how']])[0]
      tab = { 'top' => 'keep the top where it is', 'whole' => 'keep all its steps and move it' }[other]
      [("Tab = #{tab}" if tab), ('Enter = combine' if @result), 'Esc = choose again'].compact.join('   ')
    end

    # The heights do not match, and there are two ways to deal with that.
    def onKeyDown(key, repeat, _f, view)
      return unless key == 9 && repeat <= 1 && @result && @result['ways'].length > 1
      @how = (@result['ways'] - [@result['how']])[0]
      try
      status
      view.invalidate
      true
    end

    def panel_state
      { 'title' => 'Combining two stairs', 'text' => hint, 'draws' => true, 'finish' => !@result.nil?, 'back' => !@first.nil?, 'placed' => 1, 'edit' => 'combine' }
    end

    def panel_action(name)
      case name
      when 't_finish' then commit(Sketchup.active_model.active_view)
      when 't_back' then step_back(Sketchup.active_model.active_view)
      else Sketchup.active_model.select_tool(nil)
      end
    end

    def stair_at(view, x, y)
      ph = view.pick_helper
      ph.do_pick(x, y)
      (0...ph.count).each { |i| (ph.path_at(i) || []).each { |e| return e if Store.stair?(e) } }
      nil
    end

    def data(g)
      spec = Store.spec(g)
      t = Builder.frame_of(g)
      { 'name' => g.name.empty? ? 'The stair' : g.name, 'spec' => spec, 'type' => Store.type_of(g.model, g, spec),
        'at' => t.origin.to_a.map { |v| v.to_f / MM }, 'dir' => [t.xaxis.x.to_f, t.xaxis.y.to_f] }
    end

    def try
      hide
      @result = @refused = nil
      return unless @first && @second
      raise 'They are in different groups. Move them into the same one.' unless @first.parent == @second.parent
      shaped = [@first, @second].find { |g| Store.spec(g)['shape'] }
      raise "#{shaped.name} is a winding stair, and those can not be combined. Draw it run by run with Draw stair instead." if shaped && Store.spec(shaped)['wind']
      raise "#{shaped.name} is made from faces, so it can not be combined. Draw all the steps as faces and make one from those." if shaped
      a, b = data(@first), data(@second)
      sort(a, b)
      a, b = data(@first), data(@second)
      @result = Plan.combine(a, b, @how)
      low = [@first, @second][@result['low']]
      show(@result['spec'], Store.type_of(low.model, low, Store.spec(low)), Builder.frame_of(low))
    rescue RuntimeError => e
      @result = nil
      @refused = e.message
    end

    # On the same level either one can be the lower one. The first one clicked is, when that works.
    # Of two that were selected together, the pair of ends that are nearest decides.
    def sort(a, b)
      return if @how || (a['at'][2] - b['at'][2]).abs > Plan::LEVEL
      far = [[a, b], [b, a]].map do |x|
        begin
          Plan.combine(*x)['far']
        rescue RuntimeError
          nil
        end
      end
      return unless far[1] && (far[0].nil? || (@unsorted && far[1] < far[0]))
      @first, @second = @second, @first
    end

    def onMouseMove(_f, x, y, view)
      @xy = [x, y]
      refresh if (@first && !Store.stair?(@first)) || (@second && !Store.stair?(@second))
      g = stair_at(view, x, y)
      if @first.nil? then @hot = g
      elsif g != @first && g && g != @second
        @second = g
        @unsorted = false
        @how = nil
        @problem = nil
        try
      end
      status
      view.invalidate
    end

    def onLButtonDown(_f, x, y, view)
      onMouseMove(0, x, y, view)
      g = stair_at(view, x, y)
      if @first.nil?
        g ? @first = g : UI.beep
        @problem = nil
      elsif g.nil? || g == @first then UI.beep
      else return commit(view)
      end
      status
      view.invalidate
    end

    def onReturn(view) commit(view) end

    def commit(view)
      return UI.beep unless @result
      # Either one may have changed since it was shown.
      try
      return status unless @result
      model = view.model
      low, up = @result['low'].zero? ? [@first, @second] : [@second, @first]
      result = @result
      name = up.name
      type = Store.type_of(model, low, Store.spec(low))
      done = Builder.operation(model, 'Combine stairs') do
        old = JSON.parse(low.get_attribute(DICT, 'absorbed') || '[]')
        Builder.build(low, result['spec'], type)
        # Lets railings on the upper stair move over to this one.
        low.set_attribute(DICT, 'absorbed', JSON.generate(old + [{ 'stair' => up.persistent_id.to_s, 'map' => result['map'] }]))
        up.locked = false if up.locked?
        up.erase!
        true
      end
      return refresh unless done
      Panel.say(["#{name} is now part of #{low.name}. Ctrl+Z in SketchUp undoes it.", result['notes'], @warn].flatten.compact.join(' '))
      @first = @second = nil
      hide
      model.selection.clear
      model.selection.add(low)
      model.select_tool(nil)
      Panel.refresh
    end

    def step_back(view)
      @second ? @second = nil : @first = nil
      try
      status
      view.invalidate
    end

    def onCancel(reason, view)
      return if reason == 2
      @first ? step_back(view) : view.model.select_tool(nil)
    end

    def getExtents
      b = Geom::BoundingBox.new
      b.add(@view_parts[1]) if @view_parts && @view_parts[1].any?
      [@first, @second, @hot].each { |g| b.add(g.bounds.min, g.bounds.max) if Store.stair?(g) && !g.bounds.empty? }
      b
    end

    def frame(view, g)
      return unless Store.stair?(g) && !g.bounds.empty?
      c = (0..7).map { |i| g.bounds.corner(i) }
      view.line_width = 2
      view.line_stipple = ''
      view.drawing_color = Sketchup::Color.new(*DrawTool::PINK)
      view.draw(GL_LINES, [0, 1, 1, 3, 3, 2, 2, 0, 4, 5, 5, 7, 7, 6, 6, 4, 0, 4, 1, 5, 2, 6, 3, 7].map { |i| c[i] })
    end

    def draw(view)
      paint(view, @view_parts, @why ? RED : DrawTool::PINK) if @view_parts && @result
      frame(view, @first || @hot)
      frame(view, @second) if @second && !@result
      text = @refused || (@result && "#{@lay['ramp'] ? 'One ramp' : "#{@lay['runs'].map { |q| q['n'] }.join(' + ')} steps"}#{"\n#{@warn}" if @warn}")
      note(view, text && text.gsub(/(.{1,60})(\s+|\z)/, "\\1\n").strip, !@refused.nil?)
    end
  end

  [EditTool, CombineTool].each { |k| k.send(:prepend, Native::Coached) }
end
