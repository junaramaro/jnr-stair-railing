module JNRStairRailing
  # The toolbar, the menu, the right-click menu and the start.
  class << self
    def title() Native::TITLE end

    def model() Sketchup.active_model end

    def ours?(e) JNRStair::Store.stair?(e) || JNRStair::SlabBuild.edge?(e) || JNRRailing::Store.railing?(e) end

    # One button to change whatever is selected. The same as a double-click. Pressed again, it finishes.
    def edit
      open = (model.active_path || []).find { |e| JNRRailing::PathEdit.editing?(e) || JNRStair::OpenEdit.editing?(e) }
      return (JNRRailing::Store.railing?(open) ? JNRRailing : JNRStair)::Panel.leave(model) if open
      g = model.selection.length == 1 ? model.selection.to_a[0] : nil
      return edit_this(g) if g && ours?(g)
      return edit_inside(g) if g && Pack.inside(g).any?
      model.select_tool(PickTool.new('Click the stair, ramp, railing or slab edge to change. A double-click with the Select tool does the same.',
                                     lambda { |e| ours?(e) }, JNRStair) { |e| edit_this(e) })
    end

    # A component made of a stair and its railings: opens it, and goes on with the stair in it.
    def edit_inside(c)
      list = Pack.inside(c)
      model.active_path = (model.active_path || []) + [c]
      g = list.find { |e| JNRStair::Store.stair?(e) } || list[0]
      model.selection.clear
      model.selection.add(g)
      edit_this(g)
    end

    def edit_this(g)
      if JNRRailing::Store.railing?(g) then JNRRailing.start_path
      elsif JNRStair::Store.stair?(g) then JNRStair.start_edit
      else JNRStair.start_slab
      end
    end

    # The right-click menu. What a double-click does comes first.
    def context(menu, m = model)
      path = m.active_path || []
      return JNRRailing.context(menu, m) if path.any? { |e| JNRRailing::PathEdit.editing?(e) }
      JNRStair.context(menu, m)
      JNRRailing.context(menu, m) unless path.any? { |e| JNRStair::OpenEdit.editing?(e) }
    end

    # An error on the stair side is reported by the stair side, and so on.
    def command(name, icon, tip, owner, &block)
      c = UI::Command.new(name) do
        begin
          block.call
        rescue StandardError => e
          owner.report(e)
        end
      end
      c.tooltip = name
      c.status_bar_text = tip
      c.small_icon = File.join(HOME, 'icons', "#{icon}_24.png")
      c.large_icon = File.join(HOME, 'icons', "#{icon}_32.png")
      c
    end

    def watch(m)
      JNRStair.watch(m)
      JNRRailing.watch(m)
    end

    def join_align
      JNRStair.join_align
      JNRRailing.join_align
    end

    def build_menus
      s = JNRStair
      r = JNRRailing
      stair = command('Draw stair', 'draw', 'Click where it starts and where each run ends. With lines or faces selected, the stair is made from those.', s) { s.start_draw('stair') }
      ramp = command('Draw ramp', 'ramp', 'Click where it starts and where each part ends. With lines or faces selected, the ramp is made from those.', s) { s.start_draw('ramp') }
      wind = command('Winding stair', 'wind', 'A spiral stair, or a stair with winders in its corners. Click where it starts and which way it goes.', s) { s.start_wind }
      rail = command('Draw railing', 'rail', 'Click a stair or ramp, or draw point by point. With lines or a face selected, the railing follows those.', r) { r.start_draw }
      slab = command('Slab edge', 'slab', 'Click the edges that should carry a profile, on a stair, ramp, slab or line.', s) { s.start_slab }
      change = command('Edit', 'edit', 'Change the selected stair, ramp, railing or slab edge. The same as a double-click on it.', s) { edit }
      panel = command('Panel', 'panel', 'Sizes, heights, types and materials of what is selected.', s) { Window.show(Window.subject && Window.subject[0]) }
      help = command('Help', 'help', 'How the tools work, with pictures.', s) { Native.help }

      bar = UI::Toolbar.new(title)
      [stair, wind, ramp, rail, slab, nil, change, panel, nil, help].each { |c| c ? bar.add_item(c) : bar.add_separator }

      menu = UI.menu('Plugins').add_submenu(title)
      [stair, wind, ramp, rail, slab].each { |c| menu.add_item(c) }
      menu.add_item(command('Stair or ramp from a drawing', 'from', 'Make a stair or ramp from a line, or from one face for each step.', s) { s.start_from })
      menu.add_separator
      menu.add_item(change)
      menu.add_item(command('Take back the last run', 'continue', 'Takes the last run off a stair or ramp, also a finished one, and goes on drawing from there.', s) { s.start_back })
      menu.add_item(command('Continue an unfinished stair', 'continue', 'Goes on drawing where a stair or ramp stopped.', s) { s.start_continue })
      menu.add_item(command('Combine two stairs', 'combine', 'Make one stair of two. The lower one goes first.', s) { s.start_combine })
      menu.add_separator
      ends = menu.add_submenu('Check and finish')
      s::FINISH.each { |k, v| ends.add_item(command(v[0], 'panel', v[1], s) { s.finish(k) }) }
      # What is used less often is one step further away.
      more = menu.add_submenu('More for railings')
      more.add_item(command('Handrail on a wall', 'rail', 'A handrail with brackets and no posts, along a stair, a ramp or a line.', r) { r.start_wall })
      more.add_item(command('Add a gate or opening', 'rail', 'Click two points on a railing. It gets a post on both sides, and a gate if you want.', r) { r.start_gap })
      more.add_item(command('Match railing type', 'pick', 'Copy one railing type onto other railings.', r) { model.select_tool(r::MatchTool.new) })
      more.add_item(command('Railing type from selected parts', 'rail', 'Reads the rails, posts, balusters and panels you modelled, and makes a railing type of them.', r) { r.start_parts })
      more.add_item(command('Drag the ends of a handrail', 'pick', 'Makes the handrail go on past its first and last post, or not.', r) { r.start_tips })
      { 'trim' => 'Trim or extend rails', 'split' => 'Split rails', 'join' => 'Join rails', 'stand' => 'Stand on a face', 'reach' => 'Balusters up to a face' }.each { |k, v| more.add_item(v) { r::Panel.start_ends(model, k) } }
      share = menu.add_submenu('Save and share')
      share.add_item(command('Make one component', 'panel', 'Puts a stair and its railings in one component. Inside, both can still be changed.', s) { Pack.make(model) })
      share.add_item(command('Save IFC file', 'panel', 'For Revit and other programs. Stairs, ramps and railings keep what they are.', s) { Ifc.save(model) })
      share.add_item(command('Save a list of all stairs and railings', 'panel', 'With their sizes, status, codes and costs, for Excel.', s) { Notes.save_list(model) })
      own = menu.add_submenu('Set up and repair')
      own.add_item(command('Profiles', 'profile', 'Make your own nosing, rail, post and slab edge shapes from drawn faces.', s) { Window.profiles })
      own.add_item('Pick bottom and top heights') { s.start_elevations }
      tips = own.add_item('Show tips on the screen') { Native.tips = !Native.tips?; model.active_view.invalidate }
      own.set_validation_proc(tips) { Native.tips? ? MF_CHECKED : MF_UNCHECKED } if own.respond_to?(:set_validation_proc)
      strip = own.add_item('Show the settings bar while drawing') { Bar.on = !Bar.on?; model.active_view.invalidate }
      own.set_validation_proc(strip) { Bar.on? ? MF_CHECKED : MF_UNCHECKED } if own.respond_to?(:set_validation_proc)
      own.add_item('Put the settings bar back in its corner') { Bar.place = nil; model.active_view.invalidate }
      own.add_item('Update from file') { Update.ask }
      menu.add_separator
      menu.add_item(panel)
      menu.add_item(command('Rebuild stairs and railings', 'rail', 'Makes them all again with this version, for the cleaner lines and joints of newer versions.', r) { r.rebuild_all })
      menu.add_item(help)

      bar.restore
      bar.show if bar.get_last_state == TB_NEVER_SHOWN
      UI.add_context_menu_handler { |m| context(m) }
    end
  end

  class AppWatch < Sketchup::AppObserver
    def onNewModel(model) JNRStairRailing.watch(model) end
    def onOpenModel(model) JNRStairRailing.watch(model) end
    def expectsStartupModelNotifications() true end
  end

  unless file_loaded?(__FILE__)
    build_menus
    Sketchup.add_observer(@app_watch = AppWatch.new)
    watch(Sketchup.active_model) if Sketchup.active_model
    UI.start_timer(1, false) { join_align } # once every extension has loaded
    file_loaded(__FILE__)
  end
end
