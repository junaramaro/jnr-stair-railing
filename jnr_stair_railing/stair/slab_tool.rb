module JNRStair
  # Click edges to give them the profile, click again to take it off. Each click is
  # built at once and is one undo step, so there is nothing to lose by leaving.
  class SlabTool
    def initialize(group = nil, first = [])
      @group = group
      @first = first
    end

    def activate
      @ip = Sketchup::InputPoint.new
      @hit = @problem = @told = nil
      JNRStair.tool = self
      start_with(@first) if @first.any?
      @first = []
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

    def refresh
      @ghost = nil
      Sketchup.active_model.active_view.invalidate
    end

    # The slab edge being worked on. An undo may have removed it.
    def group
      @group = nil unless SlabBuild.edge?(@group)
      @group
    end

    # Edges and faces that were selected before the tool was started.
    def start_with(list)
      model = Sketchup.active_model
      edges = list.flat_map { |e| e.is_a?(Sketchup::Face) ? e.outer_loop.edges : [e] }.uniq
      add(model, edges.map { |e| SlabBuild.pick(model, e, Geom::Transformation.new, []) })
    end

    def hint
      return @problem if @problem
      case @hit && @hit[:kind]
      when :own then 'Click to take the slab edge off this edge.'
      when :other then "This edge belongs to #{@hit[:group].name}. Click to work on that one."
      when :edge then "Click to #{group ? 'add this edge' : 'start a slab edge here'}."
      when :face then "Click to #{@hit[:off] ? 'clear' : 'use'} all #{@hit[:picks].length} edges around this face."
      else group ? "#{group.name}: move over the next edge, or a face for all its edges." : 'Move over an edge, or a face for all its edges.'
      end
    end

    def status
      Sketchup.status_text = JNRStairRailing::Units.text("#{hint}  |  Tab = other side   Enter = start another   Backspace = take off the last edge   Esc = done")
      return if hint == @told
      @told = hint
      Panel.refresh
    end

    def panel_state
      { 'title' => group ? "Slab edge #{group.name}" : 'New slab edge', 'text' => hint, 'draws' => true, 'finish' => !group.nil?, 'back' => !group.nil?,
        'placed' => 1, 'slab' => true }
    end

    def panel_action(name)
      model = Sketchup.active_model
      case name
      when 't_finish' then start_another
      when 't_back' then step_back(model)
      else model.select_tool(nil)
      end
    end

    def start_another
      @group = nil
      @hit = @ghost = nil
      status
    end

    # Takes off the edge that was added last.
    def step_back(model)
      return UI.beep unless group
      SlabBuild.change(group, 'Remove edge', picks: SlabBuild.world(group)[0..-2])
      after(model)
    end

    # ---------- what is under the cursor ----------

    def look(view, x, y)
      @ip.pick(view, x, y)
      path = @ip.instance_path
      return nil unless path
      model = view.model
      path = path.to_a.select { |e| e.respond_to?(:definition) }
      done = path.find { |e| SlabBuild.edge?(e) }
      return on_slab(done, @ip.position) if done
      edge = @ip.edge
      edge = nil if edge && (edge.soft? || edge.hidden?)
      where = SlabTool.standing(model, @ip, edge || @ip.face, path)
      if edge
        k = SlabBuild.pick(model, edge, where, path)
        old = mine(k)
        return { kind: old ? :own : :edge, picks: [k], off: !old.nil? }
      end
      face = @ip.face
      return nil unless face && SlabBuild.normal(face, where).z.abs > 0.3
      ks = face.outer_loop.edges.map { |e| SlabBuild.pick(model, e, where, path) }.reject { |k| Slab.upright?(*k['w']) }
      ks.empty? ? nil : { kind: :face, picks: ks, off: ks.all? { |k| mine(k) } }
    end

    # The transformation that puts what was hit under the cursor. Inside an open group
    # SketchUp may count places from the model or from that group, so the fitting one is used.
    def self.standing(model, ip, e, path)
      t = ip.transformation
      return t if e.nil? || model.active_path.nil?
      inner = path.reject { |g| model.active_path.include?(g) }.inject(Geom::Transformation.new) { |a, g| a * g.transformation }
      p = ip.position
      off = lambda do |x|
        if e.is_a?(Sketchup::Edge)
          SlabBuild.gap(SlabBuild.mm(p), *[e.start, e.end].map { |v| SlabBuild.mm(v.position.transform(x)) })
        else (SlabBuild.normal(e, x) % (p - e.outer_loop.edges[0].start.position.transform(x))).abs
        end
      end
      [t, inner, model.edit_transform * inner].min_by { |x| off.call(x).round(3) }
    end

    # Over a finished slab edge: the nearest of its picked edges.
    def on_slab(g, at)
      return { kind: :other, group: g, picks: SlabBuild.world(g) } unless g == group
      p = SlabBuild.mm(at)
      k = SlabBuild.world(g).min_by { |q| SlabBuild.gap(p, *q['w']) }
      { kind: :own, picks: [k], off: true }
    end

    # The pick this slab edge already has for the same edge.
    def mine(k)
      group && SlabBuild.world(group).find { |q| SlabBuild.covers?(k, q) }
    end

    # ---------- mouse and keys ----------

    def onMouseMove(_f, x, y, view)
      @at = [x, y]
      hit = look(view, x, y)
      key = hit && [hit[:kind], hit[:picks].map { |k| k['w'] }]
      return if key == @key
      @key = key
      @hit = hit
      @ghost = nil
      @problem = nil if hit
      ghost(view.model) if hit # may find that the profile does not fit here
      status
      view.invalidate
    end

    def onLButtonDown(_f, x, y, view)
      @key = nil
      onMouseMove(0, x, y, view)
      @problem = nil
      return UI.beep if @hit.nil?
      if @hit[:kind] == :other
        @group = @hit[:group]
        view.model.selection.clear
        view.model.selection.add(@group)
      elsif @hit[:off]
        list = @hit[:picks]
        SlabBuild.change(group, 'Remove edge', picks: SlabBuild.world(group).reject { |q| list.any? { |k| SlabBuild.covers?(k, q) } })
      else add(view.model, @hit[:picks].reject { |k| mine(k) })
      end
      after(view.model)
    end

    def add(model, picks)
      if group then SlabBuild.change(group, 'Add edge', picks: SlabBuild.world(group) + picks)
      else
        s = SlabBuild.draft(model)
        g = Builder.operation(model, 'Slab edge') { SlabBuild.create(model, s, picks) }
        @group = g if g
        model.selection.clear
        model.selection.add(g) if g
      end
    end

    def after(model)
      @hit = @ghost = @key = nil
      model.selection.clear if group.nil?
      status
      Panel.refresh
      model.active_view.invalidate
    end

    def onKeyDown(key, _r, _f, view)
      case key
      when KEY[:tab]
        Panel.set_slab(view.model, 'flip', nil)
        @ghost = nil
        view.invalidate
      when KEY[:back] then step_back(view.model)
      else return false
      end
      true
    end

    def onReturn(view)
      start_another
      view.invalidate
    end

    # Reason 2 is an undo, which is how a click is taken back.
    def onCancel(reason, view)
      return @hit = @ghost = @key = nil if reason == 2
      view.model.select_tool(nil)
    end

    def getMenu(menu)
      menu.add_item('Other side') { onKeyDown(KEY[:tab], 1, 0, Sketchup.active_model.active_view) }
      menu.add_item('Start another slab edge') { start_another }
      menu.add_item('Done') { Sketchup.active_model.select_tool(nil) }
    end

    # ---------- drawing ----------

    # What a click would build, as lines.
    def ghost(model)
      @ghost ||= begin
        s = group ? Slab.clean(SlabBuild.spec(group)) : SlabBuild.draft(model)
        pr = SlabBuild.profile(model, s, group)
        if pr.nil? || @hit[:off] || !%i[edge face].include?(@hit[:kind]) then []
        else
          sec = Slab.section(pr, s)
          Slab.paths(@hit[:picks].map { |k| [*k['w'], k['s'], k['o']] }).flat_map { |p| Slab.solids(p, sec, s['corners']) }.flat_map do |x|
            rings = x[:rings] + (x[:closed] ? [x[:rings][0]] : [])
            around = rings.flat_map { |r| Slab.split(r, x[:loops]).flat_map { |l| l.each_index.flat_map { |i| [l[i - 1], l[i]] } } }
            along = rings.each_cons(2).flat_map { |a, b| a.zip(b).flatten(1) }
            (around + along).map { |p| Builder.pt(*p) }
          end
        end
      rescue RuntimeError => e
        @problem = e.message
        []
      end
    end

    def picked
      @hit ? @hit[:picks].flat_map { |k| k['w'].map { |p| Builder.pt(*p) } } : []
    end

    def getExtents
      b = Geom::BoundingBox.new
      b.add(picked) if picked.any?
      b.add(@ghost) if @ghost && @ghost.any?
      b
    end

    def draw(view)
      return unless @hit
      view.line_stipple = ''
      lines = ghost(view.model)
      if lines.any?
        view.line_width = 1
        view.drawing_color = Sketchup::Color.new(*DrawTool::PINK)
        view.draw(GL_LINES, lines)
      end
      view.line_width = 5
      grey = @hit[:off]
      view.drawing_color = grey ? Sketchup::Color.new(120, 120, 120) : Sketchup::Color.new(*DrawTool::PINK)
      view.draw(GL_LINES, picked)
    end
  end

  SlabTool.send(:prepend, Native::Coached)
end
