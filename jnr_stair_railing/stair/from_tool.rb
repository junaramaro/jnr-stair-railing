module JNRStair
  # Makes a stair or ramp from what is drawn: a line, or one face for each step.
  class FromTool
    include Reshape

    def initialize(form, picked = [])
      @form = form
      @faces = picked.grep(Sketchup::Face)
      @edges = @faces.any? ? [] : picked.grep(Sketchup::Edge)
      @lands = {}
    end

    def activate
      @back = false
      @fit = nil
      JNRStair.tool = self
      renew
      status
      Sketchup.active_model.active_view.invalidate
    end

    # The panel changed the type, a height or the width.
    def refresh
      renew
      status
      Sketchup.active_model.active_view.invalidate
    end

    def word() @form == 'ramp' ? 'ramp' : 'stair' end

    # ---------- text ----------

    def hint
      return "#{@refused} Nothing is made until this is solved." if @refused
      return "Click the line or the faces to make a #{word} from. Double-click takes everything that is joined." if @faces.empty? && @edges.empty?
      [about, @notes].flatten.compact.reject(&:empty?).join(' ') + ' Press Enter to make it, or Tab when it goes up the wrong way.'
    end

    def about
      l = @lay
      return '' unless l
      if l['ramp'] then "1 in #{(l['shape'] ? l['slope'] : l['going'] / l['riser']).round(1).to_s.sub(/\.0\z/, '')}, rising #{l['height'].round} mm."
      else "#{l['count']} steps of #{l['riser'].round(1).to_s.sub(/\.0\z/, '')} mm, #{l['going'].round} mm deep."
      end
    end

    def keys
      return 'Esc = done' if @faces.empty? && @edges.empty?
      "Enter = make   Type a height   Tab = other way up#{'   Click a face = landing or not' if @lay && @lay['shape']}   Esc = choose again"
    end

    def panel_state
      { 'title' => "#{word.capitalize} from a drawing", 'text' => hint, 'draws' => true, 'finish' => !@result.nil?, 'back' => @faces.any? || @edges.any?, 'placed' => 1, 'edit' => 'from',
        'from' => { 'turn' => !@result.nil? || !@refused.nil?, 'fits' => @fits, 'fit' => @fit_now, 'line' => @edges.any? } }
    end

    def panel_action(name)
      case name
      when 't_finish' then make(Sketchup.active_model.active_view)
      when 't_back' then start_again
      else Sketchup.active_model.select_tool(nil)
      end
    end

    def start_again
      @faces = []
      @edges = []
      @lands = {}
      refresh
    end

    def option(name)
      name == 'fit' ? @fit = !@fit_now : @back = !@back
      refresh
    end

    # ---------- working it out ----------

    def settings
      model = Sketchup.active_model
      d = JNRStair.draft(model)
      type = Store.types(model)[d['type']]
      @form = type['form']
      [{ 'type' => d['type'], 'height' => d['top'] - d['base'], 'align' => d['align'], 'width' => d['width'], 'going' => d['going'] > 0 ? d['going'] : Kernel.calc_going(type, d['top'] - d['base']), 'last' => d['last'], 'first' => d['first'] }, type]
    end

    def renew
      hide
      @result = @refused = @notes = nil
      @fits = @fit_now = false
      @faces.select!(&:valid?)
      @edges.select!(&:valid?)
      return if @faces.empty? && @edges.empty?
      base, type = settings
      raise "Give it a height first: the top is #{base['height'].round} mm above the bottom." if base['height'] < Panel.lowest(type)
      @faces.any? ? from_faces(base, type) : from_line(base, type)
      show(@result['spec'], type, @result['tr'])
      return unless @why
      @refused = @why
      @result = nil
    rescue RuntimeError => e
      hide
      @result = nil
      @refused = e.message
    end

    def mm(p) p.to_a.first(3).map { |v| v.to_f / MM } end

    # Selected lines in order, from the lower end.
    def chain
      ends = Hash.new { |h, k| h[k] = [] }
      @edges.each { |e| [e.start, e.end].each { |v| ends[v] << e } }
      raise 'The lines meet three or more at one point. Use one line without branches.' if ends.values.any? { |l| l.length > 2 }
      v = ends.keys.find { |k| ends[k].length == 1 }
      raise 'The lines make a closed shape. Leave one out, to show where to start and stop.' unless v
      out = [v]
      left = @edges.dup
      while (e = left.find { |x| x.start == v || x.end == v })
        left.delete(e)
        v = e.start == v ? e.end : e.start
        out << v
      end
      raise 'The lines are not joined up. Use one continuous line.' if left.any?
      out.map { |x| mm(x.position) }
    end

    def from_line(base, type)
      pts = chain
      rise = pts[-1][2] - pts[0][2]
      pts.reverse! if rise < -1
      rise = rise.abs
      # A line that already climbs says how high it goes.
      base = base.merge('height' => rise) if rise >= Panel.lowest(type)
      @notes = rise >= Panel.lowest(type) ? ["Height #{rise.round} mm, from the line."] : []
      pts.reverse! if @back && rise < 1
      line(pts, base, type, pts.map(&:last).min)
    end

    def line(pts, base, type, z)
      r = Along.make(pts, base, type, @fit)
      @fits = r['fits']
      @fit_now = r['fit']
      @notes = (@notes || []) + r['notes']
      tr = Builder.frame(Builder.pt(*r['origin'], z), Geom::Vector3d.new(*r['dir'], 0))
      @result = { 'spec' => r['spec'].merge('complete' => true), 'tr' => tr }
    end

    def from_faces(base, type)
      raise 'A face has a hole in it. Each step has to be a whole face.' if @faces.any? { |f| f.loops.length > 1 }
      polys = @faces.map { |f| f.outer_loop.vertices.map { |v| mm(v.position) } }
      z = polys.flatten(1).map(&:last).min
      ramp = Kernel.ramp?(type)
      if polys.length == 1 && !ramp
        got = Along.rectangle(Shape.clean(polys)[0])
        raise 'One face is one step. Draw a face for every step, or use a rectangle for a straight stair.' unless got
        pts, wide = got
        @notes = ["One rectangle, so it is divided into steps. Width #{wide.round} mm."]
        return line(@back ? pts.reverse : pts, base.merge('width' => wide, 'align' => 'center'), type, z)
      end
      shape = Shape.from(polys, ramp, back: @back)
      # A click on a face turned it into a landing, or back into a step.
      @spots = shape['steps'].map { |s| s['p'] }
      shape['steps'].each { |s| m = key(Shape.middle(s['p'])); s['land'] = @lands[m] if @lands.key?(m) }
      ring = Shape.walk(shape['steps'])[0]
      o = ring[:from]
      d = Kernel.sub(ring[:in][-1], ring[:in][0])
      d = Kernel.left(d).map { |v| v / Shape.len(d) }
      see = lambda { |p| v = Kernel.sub(p, o); [Kernel.dot(v, d), Kernel.dot(v, Kernel.left(d))].map { |x| x.round(3) } }
      shape['steps'].each { |s| s['p'] = s['p'].map(&see) }
      spec = Kernel.rebalance(base.reject { |k, _| %w[width going].include?(k) }.merge('width' => 0, 'going' => 0, 'shape' => shape), type)
      @notes = []
      @result = { 'spec' => spec, 'tr' => Builder.frame(Builder.pt(*o, z), Geom::Vector3d.new(*d, 0)) }
    end

    def key(p) p.map { |v| (v / 5).round } end

    # ---------- mouse and keys ----------

    def pick(view, x, y)
      ph = view.pick_helper
      ph.do_pick(x, y)
      # Only what lies in the group that is open now, as its place is known.
      list = (0...ph.count).map { |i| [ph.leaf_at(i), (ph.path_at(i) || []).length] }
      open = (view.model.active_path || []).length
      list = list.select { |e, n| n <= open + 1 && (e.is_a?(Sketchup::Face) || e.is_a?(Sketchup::Edge)) }.map(&:first)
      list.find { |e| e.is_a?(Sketchup::Edge) && @faces.empty? } || list.find { |e| e.is_a?(Sketchup::Face) && @edges.empty? } || list.first
    end

    def onMouseMove(_f, x, y, view)
      @xy = [x, y]
      @hot = pick(view, x, y)
      status
      view.invalidate
    end

    def onLButtonDown(_f, x, y, view)
      e = pick(view, x, y)
      return UI.beep unless e
      if e.is_a?(Sketchup::Face)
        @edges = []
        if @faces.include?(e) then flip_landing(e)
        else @faces << e
        end
      else
        @faces = []
        @edges.include?(e) ? @edges.delete(e) : @edges << e
      end
      refresh
    end

    def flip_landing(face)
      return unless @result && @lay && @lay['shape']
      m = Shape.middle(Shape.clean([face.outer_loop.vertices.map { |v| mm(v.position) }])[0])
      i = @spots.index { |s| Shape.dist(Shape.middle(s), m) < 5 }
      return unless i
      @lands[key(Shape.middle(@spots[i]))] = !@result['spec']['shape']['steps'][i]['land']
    end

    def onLButtonDoubleClick(_f, x, y, view)
      e = pick(view, x, y)
      return unless e
      all = e.all_connected
      if e.is_a?(Sketchup::Face) then @faces = all.grep(Sketchup::Face).select { |f| f.normal.z.abs > 0.01 }
      else @edges = all.grep(Sketchup::Edge)
      end
      @lands = {}
      refresh
    end

    def onReturn(view) make(view) end

    def enableVCB?() true end

    # A number is the height to go up.
    def onUserText(text, _view)
      h = text.to_l.to_f / MM
      return UI.beep if h < 10 || h > 100_000
      d = JNRStair.draft(Sketchup.active_model)
      d['top'] = d['base'] + h
      d['fixed'] = false
      Panel.refresh
      refresh
    rescue ArgumentError
      UI.beep
    end

    def onKeyDown(k, repeat, _f, _view)
      return unless repeat <= 1 && k == KEY[:tab]
      option('turn')
      true
    end

    def onCancel(reason, view)
      return if reason == 2
      @faces.any? || @edges.any? ? start_again : view.model.select_tool(nil)
    end

    def getMenu(menu)
      if @result
        menu.add_item('Make') { make(Sketchup.active_model.active_view) }
        menu.add_item('Other way up') { option('turn') }
        menu.add_item(@fit_now ? 'Keep the step of the type' : 'Fit the steps to the line') { option('fit') } if @fits
      end
      menu.add_item('Cancel') { Sketchup.active_model.select_tool(nil) }
      true
    end

    def make(view)
      renew # what it is made from may have changed
      unless @result
        UI.beep
        return status
      end
      model = view.model
      type = settings[1]
      r = @result
      note = @warn
      g = Builder.operation(model, "Make #{word} from drawing") do
        Store.save_types(model, Store.types(model)) unless model.get_attribute(DICT, 'types')
        Builder.create(model, r['spec'], type, r['tr'])
      end
      return refresh unless g
      Panel.say(["#{g.name} is made. Your drawing is still there.", note].compact.join(' '))
      model.selection.clear
      model.selection.add(g)
      model.select_tool(nil)
      Panel.refresh
    end

    # ---------- display ----------

    def getExtents
      b = Geom::BoundingBox.new
      b.add(@view_parts[1]) if @view_parts && @view_parts[1].any?
      (@faces + @edges).each { |e| e.valid? && b.add(e.bounds.min, e.bounds.max) }
      b
    end

    def draw(view)
      paint(view, @view_parts, DrawTool::PINK) if @view_parts
      marks = (@faces + @edges + [@hot]).compact.uniq.select(&:valid?).flat_map { |e| (e.is_a?(Sketchup::Edge) ? [e] : e.edges).flat_map { |x| [x.start.position, x.end.position] } }
      if marks.any?
        view.line_width = 3
        view.line_stipple = ''
        view.drawing_color = Sketchup::Color.new(*(@refused ? RED : DrawTool::PINK))
        view.draw(GL_LINES, marks)
      end
      note(view, @refused ? @refused.gsub(/(.{1,60})(\s+|\z)/, "\\1\n").strip : about, !@refused.nil?) if @refused || @result
    end
  end

  FromTool.send(:prepend, Native::Coached)
end
