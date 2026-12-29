require 'sketchup.rb'
require 'json'

module JNRStair
  ROOT = File.dirname(__FILE__).dup.force_encoding('UTF-8').freeze unless const_defined?(:ROOT, false)
  %w[units native bar library window common focus update types notes ifc pack].each { |f| require File.join(File.dirname(ROOT), 'shared', "#{f}.rb") }
  Native = JNRStairRailing::Native unless const_defined?(:Native, false)
  PickTool = JNRStairRailing::PickTool unless const_defined?(:PickTool, false)
  %w[kernel shape wind plan flat treads along edges slab codes profile library store seams assembled build_up builder slab_build shape_build preview tools line_up edit_tool from_tool wind_tool wind_edit last_step storeys slab_tool piece_tool open_edit under picture headroom opening walls drawing panel].each { |f| require File.join(ROOT, "#{f}.rb") }

  # The same list in the menu and with a right-click: name and what it does.
  FINISH = {
    'report' => ['Stair check', 'One page: the steps, width, headroom and railings, each OK or not, with what to do. And the amounts of material.'],
    'head' => ['Check headroom', 'Shows in red where a beam, floor or ceiling is too low above a step.'],
    'opening' => ['Cut the floor opening', 'Makes the hole in the floor above, as large as the headroom needs.'],
    'walls' => ['Close the space under the stair', 'Walls below the stair, with an opening for a door.'],
    'drawing' => ['Plan and section drawing', 'A flat drawing beside the stair, with its sizes, ready for LayOut.']
  }.freeze unless const_defined?(:FINISH, false)


  class << self
    include JNRStairRailing::Common
    attr_accessor :tool

    def title() 'JNR Stair' end

    # Settings for the next stair, kept per open model.
    # What the next stair will be. 'from_click': it starts at the height one clicks. 'fixed': its top
    # was pointed at or typed as a height in the model, so the start does not move it.
    def draft(model)
      @drafts ||= {}
      types = Store.types(model)
      d = (@drafts[model.object_id] ||= { 'base' => 0.0, 'top' => 3000.0, 'align' => 'center', 'from_click' => true, 'fixed' => false, 'width' => 0.0, 'going' => 0.0 })
      JNRStairRailing::Types.keep(d, types)
    end

    # The number of risers that was asked for, as a stair keeps it. Nil when it does not fit this height and type.
    def own_steps(d, type)
      h = d['top'] - d['base']
      a, b = Kernel.step_range(type, h)
      a && d['steps'].to_i.between?(a, b) ? { 'n' => d['steps'].to_i, 'h' => h } : nil
    end

    # What is wrong with a number of risers, or nil.
    def steps_trouble(type, height, n)
      a, b = Kernel.step_range(type, height)
      return "This type makes every riser #{type['riser'].round(1)} mm high, so the height sets how many there are." unless a
      return if n.between?(a, b)
      return "That is too few. Risers of this type are at most #{type['riser'].round(1)} mm high, so it needs #{a} or more." if n < a
      "That is too many. The steps would be lower than 80 mm. Use #{b} at most."
    end

    # The code shown behind the "?" button. A personal preference, not stair data.
    def code
      id = Sketchup.read_default('JNR_Stair', 'code', 'rmi_public')
      Codes::LIST.key?(id) ? id : 'none'
    end

    def code=(id)
      Sketchup.write_default('JNR_Stair', 'code', id) if Codes::LIST.key?(id)
    end

    # Picks a stair or ramp type to match the button, without changing any existing type.
    def use_form(model, form)
      types = Store.types(model)
      d = draft(model)
      return if types[d['type']]['form'] == form
      @last ||= {}
      @heights ||= {}
      @heights[types[d['type']]['form']] = d['top'] - d['base']
      name = types.key?(@last[form]) && types[@last[form]]['form'] == form ? @last[form] : types.keys.find { |k| types[k]['form'] == form }
      unless name
        name, data = Kernel::STARTERS.find { |_, v| (v['form'] || 'stair') == form }
        name = Panel.free_name(types, name)
        Builder.operation(model, "Add #{form} type") { Store.save_types(model, types.merge(name => Kernel.clean_type(data))) || true }
      end
      @last[types[d['type']]['form']] = d['type']
      d['type'] = name
      d['flight'] = nil
      d['width'] = d['going'] = 0.0
      # Each form keeps its own usual height.
      d['top'] = d['base'] + (@heights[form] || (form == 'ramp' ? 500.0 : 3000.0))
      d['fixed'] = false
    end

    # Lines or faces that are selected are used at once. Otherwise one draws freely.
    def start_draw(form = nil)
      Native.greet
      return start_from(form) if form && Sketchup.active_model.selection.any? { |e| e.is_a?(Sketchup::Edge) || e.is_a?(Sketchup::Face) }
      Panel.leave(Sketchup.active_model)
      Sketchup.active_model.selection.clear
      use_form(Sketchup.active_model, form) if form
      Sketchup.active_model.select_tool(DrawTool.new)
    end

    # A spiral stair, or one with winders.
    def start_wind
      model = Sketchup.active_model
      Native.greet
      Panel.leave(model)
      model.selection.clear
      use_form(model, 'stair')
      model.select_tool(WindTool.new)
    end

    # A stair or ramp from a drawn line, or from one face for each step.
    def start_from(form = nil)
      model = Sketchup.active_model
      Panel.leave(model)
      picked = model.selection.to_a.select { |e| e.is_a?(Sketchup::Edge) || e.is_a?(Sketchup::Face) }
      form ||= Store.types(model)[draft(model)['type']]['form']
      model.selection.clear # so that the panel shows the settings of the new one
      use_form(model, form)
      model.select_tool(FromTool.new(form, picked))
    end

    # Works on the selected stair, or lets one click it first.
    def with_stair(text, &work)
      model = Sketchup.active_model
      g = Store.selected(model)
      return work.call(g) if g
      model.select_tool(PickTool.new(text, lambda { |e| Store.stair?(e) }, JNRStair, &work))
    end

    def start_continue
      with_stair('Click the unfinished stair or ramp to go on with.') do |g|
        next Panel.say("#{g.name} reaches its top already. To go higher, raise its top in the panel, or pull it up with Scale.") || Panel.refresh if Store.spec(g)['complete']
        Panel.leave(g.model)
        g.model.select_tool(DrawTool.new(g))
      end
    end

    # Takes the last run off a stair or ramp, finished or not, and goes on drawing from there. With one run left, that
    # run is drawn again.
    def start_back
      with_stair('Click the stair or ramp to take the last run off.') { |g| Panel.leave(g.model); take_back(g) }
    end

    def take_back(g)
      model = g.model
      spec = Store.spec(g)
      if spec['shape']
        Panel.say(spec['wind'] ? 'A winding stair has no separate runs to take back. Double-click it and drag its handles.' : 'This one was made from faces. Double-click it, and change the faces.')
        return Panel.refresh
      end
      return model.select_tool(DrawTool.new(g, true)) if spec['runs'].length < 2
      done = Builder.operation(model, 'Take back last run') do
        Builder.build(g, spec.merge('runs' => spec['runs'][0..-2], 'complete' => false), Store.type_of(model, g, spec))
        true
      end
      return unless done
      model.selection.clear
      model.selection.add(g)
      model.select_tool(DrawTool.new(g))
      Panel.say('The last run is off. Click where the next run ends. Ctrl+Z brings it back.')
      Panel.refresh
    end

    # Continues the selected slab edge, or starts one, with any selected edges and faces.
    def start_slab(model = Sketchup.active_model)
      Panel.leave(model)
      group = SlabBuild.selected(model)
      first = group ? [] : model.selection.to_a.select { |e| e.is_a?(Sketchup::Edge) || e.is_a?(Sketchup::Face) }
      model.select_tool(SlabTool.new(group, first))
    end

    # Dragging runs and turns, or adding and removing landings. The same as a double-click.
    def start_edit(mode = 'drag')
      with_stair('Click the stair or ramp to change. A double-click with the Select tool does the same.') do |g|
        model = g.model
        spec = Store.spec(g)
        if spec['wind'] && mode == 'drag' && !OpenEdit.editing?(g)
          Panel.leave(model)
          Panel.show
          next model.select_tool(WindEdit.new(g))
        end
        next (OpenEdit.open_faces(g) unless OpenEdit.editing?(g)) if spec['shape']
        next start_continue if !spec['complete'] && mode == 'drag' && !(tool.is_a?(EditTool) && tool.group == g)
        Panel.leave(model)
        next tool.mode = mode if tool.is_a?(EditTool) && tool.group == g
        model.select_tool(EditTool.new(g, mode))
      end
    end

    # ---------- check and finish ----------

    def finish(key)
      case key
      when 'report' then JNRStairRailing::Report.start
      when 'head' then start_head
      when 'opening' then start_opening
      when 'walls' then start_walls
      when 'drawing' then start_drawing
      end
    rescue StandardError => e
      report(e)
    end

    def start_head() with_stair('Click the stair or ramp to check the headroom of.') { |g| finishing(g, HeadTool) } end
    def start_opening() with_stair('Click the stair or ramp that needs an opening in the floor above it.') { |g| finishing(g, OpeningTool) } end

    def start_walls
      model = Sketchup.active_model
      w = model.selection.to_a.select { |e| Walls.walls?(e) }[0]
      s = w && Walls.host(model, w)
      return finishing(s, WallTool) if s
      with_stair('Click the stair or ramp whose space underneath should be closed.') { |g| finishing(g, WallTool) }
    end

    def start_drawing() with_stair('Click the stair or ramp to draw a plan and section of.') { |g| Panel.leave(g.model); Drawing.make(g) } end

    # These look at the model as a whole, so nothing stays open.
    def finishing(g, tool)
      model = g.model
      Panel.leave(model)
      50.times { break unless model.active_path && model.close_active }
      model.select_tool(tool.new(g))
    end

    # ---------- the bar on the screen, for what more than one tool has ----------

    def shape_item(now)
      names = WindTool::NAMES
      { id: 'shape', kind: :pick, label: 'Shape', now: now, value: names[now], options: names.to_a, tip: 'A spiral, or steps that turn one corner or two', set: lambda { |v|
        d = draft(Sketchup.active_model)
        d['wind'] = Wind.clean((d['wind'] || {}).merge('kind' => v))
      } }
    end

    def type_item(_model, d, types)
      form = types[d['type']]['form']
      list = types.keys.select { |k| types[k]['form'] == form }
      { id: 'type', kind: :pick, label: 'Type', now: d['type'], value: d['type'], options: list.map { |k| [k, k] }, tip: 'What it is made of and how. The panel has pictures of all types', set: lambda { |v|
        next if v == d['type']
        d['type'] = v
        d['width'] = d['going'] = 0.0
        d.delete('last')
        d['steps'] = d['flight'] = nil
      } }
    end

    def height_item(d, type)
      { id: 'height', kind: :length, label: 'Height', value: "#{(d['top'] - d['base']).round(1)} mm", tip: 'From the bottom to the top', set: lambda { |v|
        low = Panel.lowest(type)
        next (UI.beep; Panel.say("The height has to be at least #{low} mm.")) if v < low || v > 100_000
        d['top'] = d['base'] + v
        d['fixed'] = false
      } }
    end

    # After how much rise the plugin makes a landing by itself.
    def rest_item(d, type)
      v = Kernel.rested(type, d)['flight']
      { id: 'rest', kind: :length, label: 'Landing after', value: v > 0 ? "#{v.round(1)} mm up" : 'Never', tip: 'A landing is made each time it has gone up this much. Type 0 for never', set: lambda { |x|
        d['flight'] = [[x, 0.0].max, Kernel::LIMITS['flight'][1]].min.to_f
      } }
    end

    # Makes these stairs again, inside a step that is open already.
    def rebuild(groups)
      groups.reject { |g| OpenEdit.editing?(g) }.group_by(&:definition).each_value do |same|
        alike = same.map { |g| Store.spec(g) }.uniq.length == 1 && same.length == same[0].definition.instances.length
        (alike ? [same] : same.map { |g| [g] }).each { |l| s = Store.spec(l[0]); Builder.build(l[0], s, Store.type_of(l[0].model, l[0], s), l) }
      end
    end

    # Two stairs that meet at one height become one.
    def start_combine
      model = Sketchup.active_model
      Panel.leave(model)
      model.select_tool(CombineTool.new(model.selection.to_a.select { |e| Store.stair?(e) }.first(2)))
    end

    def start_elevations
      Sketchup.active_model.select_tool(ElevationTool.new)
    end

    # A copied stair keeps its name, so give the newer one the next free number.
    def renumber(model)
      seen = {}
      twins = (Store.stairs(model) + SlabBuild.all(model)).sort_by(&:persistent_id).select do |g|
        next false unless g.name =~ /\A(ST|RP|SE)-\d+\z/
        seen[g.name] ? true : (seen[g.name] = true) && false
      end
      return if twins.empty?
      Builder.operation(model, 'Number copies', true) do
        twins.each { |g| g.name = SlabBuild.edge?(g) ? SlabBuild.next_mark(model) : Store.next_mark(model, g.name[0, 2]) }
        true
      end
      Panel.refresh
    end

    # Keeps JNR Align & Distribute from moving parts inside a stair, which the next
    # rebuild would put back. Only uses Align's public calls, and does nothing without it.
    def join_align
      align = defined?(JNR::AlignDistribute::API_VERSION) ? JNR::AlignDistribute : nil
      return unless align && align.respond_to?(:guard)
      align.guard('JNR Stair') { |entity, _move| part_reason(entity) }
    rescue StandardError => e
      log(e)
    end

    def part_reason(entity)
      home = entity.parent
      while home.is_a?(Sketchup::ComponentDefinition)
        owner = home.instances.find { |i| Store.stair?(i) || SlabBuild.edge?(i) }
        return if owner && OpenEdit.editing?(owner) && !entity.is_a?(Sketchup::Group) # its faces are there to be moved
        return "is part of #{owner.name}. Close that group and move all of it instead." if owner
        home = home.instances.empty? ? nil : home.instances[0].parent
      end
      nil
    end

    # Observers must not change the model themselves, so this runs just after.
    def undone() @undone = true end

    def later(model)
      join_align # Align may have been turned on or reloaded since
      return if @waiting || (model.get_attribute(DICT, 'types').nil? && model.get_attribute(DICT, 'edges').nil?)
      @waiting = true
      @undone = false
      UI.start_timer(0.15, false) do
        @waiting = false
        next if @undone # after an undo, change nothing
        begin
          if model.valid?
            in_sight(model)
            next if OpenEdit.watch(model) == true
            OpenEdit.scaled(model)
            renumber(model)
            Storeys.follow(model)
            SlabBuild.follow(model)
            Walls.follow(model)
          end
        rescue StandardError => e
          log(e)
        end
      end
    end

    # Nothing stays hidden, and the view does not stay from above, once nobody is changing anything. An undo can
    # bring back a moment when the rest was hidden.
    def in_sight(model)
      JNRStairRailing::Focus.done(model) if model.active_path.nil? && !tool.is_a?(EditTool) && JNRStairRailing::Focus.pending?(model)
    end

    # An undo can end inside a group that only opened to start a tool. Then it goes one further.
    def after_undo(model, redo_ = false)
      undone
      UI.start_timer(0.02, false) do
        next unless model.valid?
        OpenEdit.skip_step(model, redo_)
        in_sight(model)
      end
      Panel.refresh
    end

    def watch(model)
      model.selection.add_observer(@sel_observer ||= SelectionWatch.new)
      model.add_observer(@model_observer ||= ModelWatch.new)
      later(model) # a model saved while a stair was open is put right
      Panel.refresh
    end

    # The right-click menu. What a double-click does comes first.
    def context(m, model)
      list = model.selection.to_a
      g = Store.selected(model)
      e = SlabBuild.selected(model)
      if (model.active_path || []).any? { |x| OpenEdit.editing?(x) } && list.none? { |x| x.is_a?(Sketchup::Group) }
        m.add_item('Done, build it from these faces') { model.close_active }
        now = JNRStairRailing::Focus.state(model)
        m.add_item(now['alone'] ? 'Show everything else' : 'Hide everything else') { Panel.act('alone', nil); Panel.refresh }
        m.add_item(now['above'] ? 'Back to the view before' : 'View from above') { Panel.act('above', nil); Panel.refresh }
      elsif e
        m.add_item('Add or remove edges') { start_slab }
        sub = m.add_submenu('Slab edge pieces')
        PieceTool::MODES.each { |k, v| sub.add_item(v) { Panel.start_piece(model, k) } }
        m.add_item('Slab edge sizes and profile') { Panel.show }
        m.add_item('Open to change by hand') { OpenEdit.by_hand(e) }
      elsif list.length > 1 && list.all? { |x| SlabBuild.edge?(x) }
        m.add_item('Join these slab edges') { Panel.join_all(model) }
      elsif list.length == 2 && list.all? { |x| Store.stair?(x) }
        m.add_item('Combine these stairs') { start_combine }
      elsif list.any? && list.all? { |x| x.is_a?(Sketchup::Edge) || x.is_a?(Sketchup::Face) }
        m.add_item('Make a stair from this') { start_from('stair') }
        m.add_item('Make a ramp from this') { start_from('ramp') }
        m.add_item('Put a slab edge on this') { start_slab }
      elsif list.length == 1 && Walls.walls?(list[0])
        m.add_item('Change the walls under this stair') { start_walls }
      elsif g
        spec = Store.spec(g)
        ramp = Kernel.ramp?(Store.type_of(model, g, spec))
        word = ramp ? 'ramp' : 'stair'
        m.add_item('Edit shape of this winding stair') { start_edit } if spec['wind']
        m.add_item(spec['shape'] ? "Edit the faces of this #{word}" : spec['complete'] ? "Edit shape of this #{word}" : "Continue this #{word}") { start_edit(spec['wind'] ? 'faces' : 'drag') }
        unless spec['shape']
          m.add_item(spec['runs'].length > 1 ? 'Take back the last run' : "Draw this #{word} again from its start") { start_back }
          m.add_item('Add a landing') { start_edit('add') }
          sub = m.add_submenu('More changes')
          sub.add_item('Remove a landing') { start_edit('remove') } if spec['runs'].length > 1
          sub.add_item("Change a landing's outline") { start_edit('outline') } if spec['runs'].length > 1
          sub.add_item('Line up an edge with a wall or line') { start_edit('line') }
          sub.add_item('Combine with another') { start_combine }
        end
        sub = m.add_submenu('Check and finish')
        JNRStair::FINISH.each { |k, v| sub.add_item(v[0]) { finish(k) } }
        types = Store.types(model).select { |_, t| t['form'] == (ramp ? 'ramp' : 'stair') }.keys
        Native.type_menu(m, types, spec['type']) { |n| Panel.use_type(model, n) }
        m.add_item("#{word.capitalize} sizes and heights") { Panel.show }
        m.add_item('Open to change by hand') { OpenEdit.by_hand(g) }
        m.add_item('Make one component') { JNRStairRailing::Pack.make(model) }
      end
    rescue StandardError => x
      log(x)
    end
  end

  class SelectionWatch < Sketchup::SelectionObserver
    def onSelectionBulkChange(_s) Panel.refresh end
    def onSelectionCleared(_s) Panel.refresh end
    def onSelectionAdded(_s, _e) Panel.refresh end
    def onSelectionRemoved(_s, _e) Panel.refresh end
  end

  class ModelWatch < Sketchup::ModelObserver
    def onTransactionCommit(m) JNRStair.later(m) end
    def onTransactionUndo(m) JNRStair.after_undo(m) end
    def onTransactionRedo(m) JNRStair.after_undo(m, true) end
    def onActivePathChanged(m)
      JNRStair.later(m) # edges changed inside a group can be followed once it is closed
      Panel.refresh
    end
  end
end
