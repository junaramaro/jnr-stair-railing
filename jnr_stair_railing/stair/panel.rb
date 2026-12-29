module JNRStair
  module Panel
    extend JNRStairRailing::Types
    KIND = { word: 'stair', all: :stairs, dict: DICT }.freeze unless const_defined?(:KIND, false)

    module_function

    def store() Store end
    def side() JNRStair end
    def builder() Builder end
    def operation(*args, &work) Builder.operation(*args, &work) end

    # Stairs and railings share one window. This is the 'stair' page of it.
    def show(tab = nil)
      @tab = tab if tab
      JNRStairRailing::Window.show('stair')
    end

    def open?() JNRStairRailing::Window.open? end
    def refresh() JNRStairRailing::Window.refresh end

    # The stair being edited stays the one shown, even when nothing is selected.
    def target(model)
      return JNRStair.tool.group if JNRStair.tool.is_a?(EditTool) && Store.stair?(JNRStair.tool.group)
      Store.selected(model)
    end

    def pictured(model, t)
      prof = Kernel.built?(t) && !t['sup_np'].to_s.empty? ? Store.shape(model, t, 'sup_np') : nil
      [slim(t), Picture.solids(t, prof)]
    end

    def state
      model = Sketchup.active_model
      types = Store.types(model)
      g = target(model)
      list = picks(model)
      if g
        spec = Store.spec(g)
        type = Store.type_of(model, g, spec)
        base = g.transformation.origin.z.to_f / MM
        top = base + spec['height']
      else
        d = JNRStair.draft(model)
        type = list.any? && !mixed?(model) ? current_type(model) : types[d['type']]
        base = d['base']
        top = d['top']
        spec = { 'type' => current(model), 'height' => top - base, 'align' => d['align'], 'width' => d['width'],
                 'going' => d['going'] > 0 ? d['going'] : Kernel.calc_going(type, top - base), 'last' => d['last'], 'first' => d['first'], 'cut' => d['cut'], 'runs' => [], 'complete' => false }
        own = JNRStair.own_steps(d, type)
        spec['steps'] = own if own
        spec['flight'] = d['flight'] unless d['flight'].nil?
        spec = Kernel.rebalance(spec.merge('wind' => Wind.clean(d['wind'])), type) if JNRStair.tool.is_a?(WindTool) && !Kernel.ramp?(type)
      end
      lay = Kernel.layout(spec, type)
      off = [spec['off_b'].to_f, spec['off_t'].to_f]
      code = JNRStair.code
      shape = spec['shape']
      checks = Codes.check(code, shape && lay['ramp'] ? type.merge('slope' => lay['slope']) : type, lay)
      ge = Store.shape(model, type, 'ge_np', g)
      note = lay['short'] > 0.05 ? "At exactly #{lay['riser'].round(1)} mm the stair stops #{lay['short'].round(1)} mm below the top." : ''
      note = notes(lay, Kernel.rested(type, spec), note) if g
      tight = Edges.fit(lay, type, ge && ge['pts'])
      { 'many' => list.length > 1 ? list.length : 0, 'mixed' => mixed?(model), 'name_next' => take_name_next, 'slab' => slab_state(model), 'types' => types.keys, 'type_name' => spec['type'], 'type' => type, 'known' => types.key?(spec['type']),
        'users' => Store.stairs(model).count { |s| Store.spec(s)['type'] == spec['type'] },
        'profiles' => profile_list(model), 'tab' => take_tab, 'lib_type' => library_state('types', spec['type'], bundle(model, type)),
        'lib_types' => Library.read('types').keys.sort_by(&:downcase), 'ready' => Kernel::STARTERS.keys - types.keys,
        'sup_lost' => !type['sup_np'].empty? && Store.shape(model, type, 'sup_np', g).nil?,
        'codes' => Codes::LIST.map { |k, v| [k, v['name']] }, 'materials' => model.materials.map(&:name).sort,
        'levels' => Store.levels(model), 'selected' => g ? (g.name.empty? ? 'Stair' : g.name) : nil,
        'base' => (base - off[0]).round(3), 'top' => (top - off[1]).round(3), 'off' => g ? off : nil, 'storeys' => list.length > 1 ? nil : Storeys.state(model, g), 'notes' => JNRStairRailing::Notes.state(g), 'first' => list.length > 1 ? nil : LastStep.first_state(g, spec, type), 'any' => !g.nil? || list.any?, 'parts' => !g.nil? && parts?(spec, type), 'cut' => list.length > 1 || shape || Kernel.ramp?(type) ? nil : spec['cut'] == true,
        'rest' => shape || spec['wind'] || !(Kernel.ramp?(type) || type['flight'] > 0 || spec['flight']) ? nil : { 'v' => Kernel.rested(type, spec)['flight'].round(1), 'own' => !spec['flight'].nil? },
        'run_w' => lay['runs'].map { |q| q['w'].round(1) }, 'run_own' => spec['runs'].map { |r| r['w'].to_f > 0 }, 'outlines' => lay['landings'].map { |l| l['own'] }, 'align' => spec['align'] || 'center', 'width_used' => lay['width'].round(1), 'width_from' => spec['width'].to_f > 0 ? 'own' : 'type',
        'going_used' => lay['going'].round(1), 'going_from' => going_from(spec, type), 'limits' => Kernel::LIMITS.merge(Kernel::LAST).merge(Kernel::FIRST).merge('off_b' => [-2000, 2000], 'off_t' => [-2000, 2000]), 'last' => list.length > 1 ? nil : LastStep.state(model, g, spec, type),
        'inside' => (x = inside(model)) && (OpenEdit.editing?(x) ? (x.get_attribute(DICT, OpenEdit::KEY) =~ /\Alanding/ ? 'landing' : 'faces') : 'hand'), 'focus' => focus_on(model) ? JNRStairRailing::Focus.state(model) : nil, 'low' => lowest(type), 'edge_fit' => tight.round(3), 'ge_lost' => !type['ge_np'].empty? && ge.nil?, 'air' => (lay['runs'] + lay['landings']).any? { |x| x['over'] },
        'np_lost' => !type['np'].empty? && Store.nosing(model, type).nil?,
        'wind' => wind_state(spec, type, lay), 'edit' => tool_state && tool_state['edit'], 'shape' => shape && { 'body' => shape['body'], 'plan' => (g ? OpenEdit.editing?(g) : false), 'n' => shape['steps'].length, 'slope' => lay['slope'] && lay['slope'].round(1) }, 'drawn' => model.selection.to_a.any? { |e| e.is_a?(Sketchup::Edge) || e.is_a?(Sketchup::Face) }, 'pair' => model.selection.to_a.count { |e| Store.stair?(e) } == 2,
        'gallery' => gallery(model), 'risers' => shape || spec['wind'] || (range = Kernel.step_range(type, spec['height'])).nil? ? nil : { 'range' => range, 'own' => !spec['steps'].nil? && lay['count'] == spec['steps']['n'] },
        'show_profile' => (n = @show_profile; @show_profile = nil; n), 'tool' => tool_state, 'toast' => take_toast,
        'from_click' => JNRStair.draft(model)['from_click'], 'runs' => spec['runs'].map { |r| r['n'] },
        'run_len' => lay['runs'].map { |r| r['len'].round }, 'run_rise' => lay['runs'].map { |r| (r['z1'] - r['z0']).round },
        'forms' => types.map { |k, t| [k, t['form']] }.to_h, 'count' => lay['count'], 'placed' => lay['placed'], 'riser' => lay['riser'].round(1), 'checks' => checks, 'code' => code, 'note' => note }
    end

    # The numbers of a winding stair, and what comes out of them.
    def wind_state(spec, type, lay)
      w = spec['wind']
      return unless w
      n = Wind.treads(spec, type)
      Wind.clean(w).merge('is' => Wind.sizes(Wind.clean(w), Wind.width(spec, type), Kernel.going_of(spec, type), n).map { |k, v| [k, v.round(1)] }.to_h, 'n' => n, 'going' => Kernel.going_of(spec, type).round(1), 'limits' => Wind::LIMITS, 'warn' => Shape.trouble(lay).compact.first)
    end

    def set_wind(model, key, value)
      g = target(model)
      return unless Wind::START.key?(key)
      if g
        return unless Store.spec(g)['wind']
        edit(model, g, 'Winding stair') { |s| s.merge('wind' => Wind.clean(s['wind'].merge(key => value))) }
      else
        d = JNRStair.draft(model)
        old = d['wind']
        d['wind'] = Wind.clean((old || {}).merge(key => value))
        s, t = JNRStair.tool.settings if JNRStair.tool.is_a?(WindTool)
        begin
          Kernel.rebalance(s, t) if s
        rescue RuntimeError => e
          d['wind'] = old
          say(e.message)
        end
      end
    end

    # Things worth knowing about the selected stair that are not mistakes.
    def notes(lay, type, note)
      return note if lay['shape']
      return "One riser reaches the top, so there is nothing to build." if lay['runs'].all? { |q| q['len'] < 0.01 } && lay['landings'].empty?
      if type['flight'] > 0 && (i = lay['runs'].index { |q| q['n'] > 1 && q['z1'] - q['z0'] > type['flight'] + 0.5 })
        note = "Run #{i + 1} rises more than #{type['flight'].round} mm, where this type wants a landing. #{note}"
      end
      note
    end

    # Smallest height. Ramps can be as low as a door threshold.
    def lowest(type) Kernel.ramp?(type) ? 10 : 100 end

    def take_tab
      t = @tab
      @tab = nil
      t
    end

    # Shapes are sent only when they have changed, to keep each refresh small.
    def profile_list(model)
      types = Store.types(model)
      lib = Library.read('profiles')
      mine = Store.profiles(model)
      edges = SlabBuild.all(model).flat_map { |g| SlabBuild.shapes_used(g) }
      rows = mine.map do |k, v|
        w, h = Profile.size(v)
        { 'name' => k, 'pts' => v['pts'], 'holes' => v['holes'] || [], 'w' => w.round(1), 'h' => h.round(1),
          'types' => types.count { |_, t| Store::SHAPES.keys.any? { |q| t[q] == k } }, 'edges' => edges.count { |e| e == k }, 'saved' => lib[k] == v ? 'yes' : lib.key?(k) ? 'changed' : 'no' }
      end
      rest = lib.reject { |k, _| mine.key?(k) }.map { |k, v| (c = Profile.clean(v)) && { 'name' => k, 'pts' => c['pts'], 'holes' => c['holes'], 'lib' => true } rescue nil }.compact
      text = JSON.generate([rows, rest])
      return nil if text == @sent
      @sent = text
      { 'model' => rows, 'library' => rest }
    end

    # A type together with the profile it needs, ready for the library or a file.
    def bundle(model, type)
      Store::SHAPES.keys.each_with_object(type.dup) { |k, t| (pr = Store.shape(model, type, k)) && t["#{k}_data"] = pr }
    end

    def library_state(kind, name, data)
      l = Library.read(kind)
      !l.key?(name) ? 'no' : l[name] == JSON.parse(JSON.generate(data)) ? 'yes' : 'changed'
    end

    # Where a stair's run depth comes from: the type, the comfort rule, or its own value.
    def going_from(spec, type)
      g = spec['going'].to_f
      return 'type' unless g > 0
      (g - Kernel.calc_going(type, spec['height'])).abs < 0.05 ? 'rule' : 'own'
    end

    def inside(model)
      (model.active_path || []).find { |e| Store.stair?(e) || SlabBuild.edge?(e) }
    end

    # Rebuilding a stair while it is open for editing would lose the user's place.
    def leave(model)
      g = inside(model)
      50.times { break unless inside(model) && model.close_active }
      OpenEdit.finish(model, g) if g && g.valid? && OpenEdit.editing?(g) && !inside(model)
    end

    def tool_state
      t = JNRStair.tool
      t && t.panel_state
    end

    # In the window when it is open, otherwise as a small message of SketchUp's own.
    def say(text) JNRStairRailing::Window.say(text) end
    def take_toast() JNRStairRailing::Window.take_toast end

    # ---------- changes ----------

    def act(name, data)
      model = Sketchup.active_model
      case name
      when 'gallery' then self.gallery = data
      when 'finish' then JNRStair.finish(data.to_s)
      when 'use_type' then use_type(model, data.to_s)
      when 'type' then set_type(model, { data['key'].to_s => data['value'] }, data['for'])
      when 'rule' then set_type(model, data)
      when 'code' then JNRStair.code = data.to_s
      when 'ready' then @sent = nil
      when 'keep_type' then keep_type(model)
      when 'add_type' then add_type(model, data.to_s)
      when 'drop_type' then drop('types', data.to_s)
      when 'pr_new' then pick_profile(model, nil)
      when 'pr_update' then pick_profile(model, data.to_s)
      when 'pr_edit' then edit_profile(model, data['name'].to_s, data)
      when 'pr_rename' then rename_profile(model, data['name'].to_s, data['to'].to_s)
      when 'pr_copy' then add_profile(model, "#{data} copy", Store.profiles(model).fetch(data.to_s))
      when 'pr_delete' then delete_profile(model, data.to_s)
      when 'pr_keep' then keep_profile(model, data.to_s)
      when 'pr_add' then add_profile(model, data.to_s, Profile.clean(Library.read('profiles').fetch(data.to_s)))
      when 'pr_drop' then drop('profiles', data.to_s)
      when 'pr_place' then place_profile(model, data.to_s)
      when 'pr_use' then use_profile(model, data.to_s)
      when 'ge_use' then use_profile(model, data.to_s, 'ge_np')
      when 'sup_use' then use_profile(model, data.to_s, 'sup_np')
      when 'list' then save_list(model)
      when 'reset' then reset(model, data.to_s)
      when 'leave' then leave(model)
      when 't_finish', 't_back', 't_cancel' then JNRStair.tool.panel_action(name) if JNRStair.tool
      when 'new' then new_type(model, data.to_s)
      when 'rename' then data.is_a?(Hash) ? rename_type(model, data['name'].to_s, data['for']) : rename_type(model, data.to_s)
      when 'delete' then delete_type(model)
      when 'set' then set_instance(data['key'].to_s, data['value'])
      when 'run' then move_riser(model, data['i'].to_i, data['by'].to_i)
      when 'draw' then data.to_s == 'wind' ? JNRStair.start_wind : JNRStair.start_draw(data.to_s == 'ramp' ? 'ramp' : 'stair')
      when 'continue' then JNRStair.start_continue
      when 'back' then JNRStair.start_back
      when 'railing' then (g = target(model)) && JNRRailing.add_to_stair(model, g, %w[left right])
      when 'edit' then JNRStair.start_edit(data.to_s)
      when 'combine' then JNRStair.start_combine
      when 'from' then JNRStair.tool.is_a?(FromTool) && data ? JNRStair.tool.option(data.to_s) : JNRStair.start_from
      when 'alone', 'above' then focus(model, name)
      when 'plan' then OpenEdit.editing?(target(model)) ? model.close_active : JNRStair.start_edit
      when 'help' then Native.help
      when 'body' then set_body(model, data.to_s)
      when 'slab' then JNRStair.start_slab(model)
      when 'slab_set' then set_slab(model, data['key'].to_s, data['value'])
      when 'slab_all' then slab_erase(model)
      when 'slab_find' then slab_find(model)
      when 'slab_op' then start_piece(model, data.to_s)
      when 'slab_own' then JNRStair.tool.set_own(model, data['key'].to_s, own_profile(model, data)) if JNRStair.tool.is_a?(PieceTool)
      when 'slab_join' then join_all(model)
      when 'wind' then set_wind(model, data['key'].to_s, data['value'])
      when 'run_w' then set_run_width(model, data['i'].to_i, data['value'])
      when 'usual' then (g = target(model)) && Store.spec(g)['runs'][data.to_i + 1] && edit(model, g, 'Usual landing') { |s| Plan.outline(s, Store.type_of(model, g, s), data.to_i, nil) }
      when 'storeys' then (g = target(model)) ? Storeys.set(model, g, data) : say('Nothing is selected any more. Select the stair and type it again.')
      when 'storey_own' then (g = target(model)) && Storeys.own_height(model, g, data ? true : false)
      when 'storey_free' then (g = target(model)) && Storeys.free(model, g)
      when 'note' then JNRStairRailing::Notes.set(target(model), data['key'].to_s, data['value'])
      when 'match_floor' then (g = target(model); leave(model); model.select_tool(FloorTool.new(g)))
      when 'pick' then model.select_tool(ElevationTool.new(data.to_s == 'top' ? 'top' : 'base'))
      when 'save' then export(model)
      when 'load' then import(model)
      end
      JNRStair.tool.refresh if JNRStair.tool && !%w[finish edit combine from plan t_finish t_back].include?(name)
    end

    # The stair whose shape is being changed right now, by its handles or by its faces.
    def focus_on(model)
      return JNRStair.tool.group if JNRStair.tool.is_a?(EditTool) && Store.stair?(JNRStair.tool.group)
      x = inside(model)
      x && OpenEdit.editing?(x) ? x : nil
    end

    # What helps to see it: the rest out of the way, or a view from straight above.
    def focus(model, name)
      g = focus_on(model)
      return unless g
      if name == 'alone' then JNRStairRailing::Focus.alone(model, [g] + JNRRailing::Store.railings(model).select { |r| r.parent == g.parent && JNRRailing::Store.host(model, r, JNRRailing::Store.spec(r)) == g })
      elsif model.active_path then JNRStairRailing::Focus.above(model, JNRStairRailing::Focus.drawn(g))
      else
        tr = JNRRailing::Ground.world(model, g) || g.transformation
        b = JSON.parse(g.get_attribute(DICT, 'host'))
        pts = (b['steps'] ? b['steps'].flat_map { |s| s['poly'].map { |p| p + [s['z'][1]] } } : b['runs'].flat_map { |q| q['left'] + q['right'] } + b['landings'].flat_map { |l| l['outline'].map { |p| p[0, 2] + [l['z']] } })
        JNRStairRailing::Focus.above(model, pts.map { |p| Builder.pt(*p).transform(tr) })
      end
      model.active_view.invalidate
    end

    # ---------- slab edges ----------

    def slab_tool() JNRStair.tool.is_a?(SlabTool) ? JNRStair.tool : nil end
    def piece_tool() JNRStair.tool.is_a?(PieceTool) ? JNRStair.tool : nil end
    def slab_target(model) (t = slab_tool || piece_tool) ? t.group : SlabBuild.selected(model) end

    def start_piece(model, mode)
      leave(model)
      show unless open?
      model.select_tool(PieceTool.new(mode))
    end

    def several(model) model.selection.to_a.select { |e| SlabBuild.edge?(e) } end

    def join_all(model)
      list = several(model)
      return say('Select two or more slab edges first.') if list.length < 2
      return unless SlabBuild.merge(list)
      model.selection.clear
      model.selection.add(list[0])
      say("Joined into #{list[0].name}.")
    end

    # A library profile chosen for one piece is copied into the model first.
    def own_profile(model, data)
      v = data['value'].to_s
      return v if data['key'] != 'profile' || v.empty? || Store.profiles(model).key?(v)
      pr = Library.read('profiles')[v]
      return '' unless pr
      add_profile(model, v, Profile.clean(pr))
      @show_profile
    end

    # What the panel shows while a slab edge is selected or being picked.
    def slab_state(model)
      g = slab_target(model)
      many = several(model).length
      return nil unless g || slab_tool || piece_tool || many > 1
      s = Slab.clean(g ? SlabBuild.spec(g) : SlabBuild.draft(model))
      { 'name' => g && g.name, 's' => s.reject { |k, _| %w[picks self].include?(k) }, 'count' => g ? SlabBuild.spec(g)['picks'].length : 0, 'pieces' => g ? g.entities.grep(Sketchup::Group).length : 0,
        'length' => g ? SlabBuild.length(g).round : 0, 'lost' => !Store.profiles(model).key?(s['profile']), 'limits' => Slab::LIMITS, 'picking' => !slab_tool.nil?, 'loose' => g ? SlabBuild.lost(g) : 0, 'many' => many,
        'op' => piece_tool && piece_tool.mode, 'own' => piece_tool && piece_tool.own }
    end

    # Changes the slab edge being worked on. The next new one starts with the same settings.
    def set_slab(model, key, value)
      return unless Slab::DEFAULTS.key?(key)
      g = slab_target(model)
      s = Slab.clean(g ? SlabBuild.spec(g) : SlabBuild.draft(model))
      if key == 'profile' && !Store.profiles(model).key?(value.to_s)
        pr = Library.read('profiles')[value.to_s]
        return say('That profile is no longer there.') unless pr
        add_profile(model, value.to_s, Profile.clean(pr))
        value = @show_profile
      end
      value = !s[key] if %w[flip upside].include?(key) && value.nil?
      new = Slab.clean(s.merge(key => value))
      return if new == s
      leave(model) if g
      ok = g ? SlabBuild.change(g, 'Edit slab edge', settings: new) : true
      SlabBuild.draft(model).replace(new.reject { |k, _| %w[picks self].include?(k) }) if ok
    end

    def slab_find(model)
      return say('Close the group you are editing first.') if model.active_path
      g = slab_target(model)
      return unless g
      found, left = SlabBuild.find_again(g)
      say([found > 0 ? "Found #{found} edge#{'s' if found > 1}." : 'No edge found at the same place.', left > 0 ? "#{left} still missing. Use Add or remove edges to pick #{left > 1 ? 'them' : 'it'}." : nil].compact.join(' '))
    end

    def slab_erase(model)
      g = slab_target(model)
      g && SlabBuild.change(g, 'Delete slab edge', picks: []) && say("Slab edge deleted. Ctrl+Z in SketchUp brings it back.")
      slab_tool.start_another if slab_tool
    end

    def edit(model, group, title)
      leave(model)
      done = Builder.operation(model, title) do
        spec = yield Store.spec(group)
        Builder.build(group, spec, Store.type_of(model, group, spec))
      end
      say("#{Kernel.ramp?(Store.type_of(model, group, Store.spec(group))) ? 'Ramp' : 'Stair'} updated. Ctrl+Z in SketchUp undoes it.") if done
      done
    end

    # One undo step for the type and every stair that uses it.
    # meant: the type a value was typed for. It goes there, even when something else was selected meanwhile.
    def set_type(model, changes, meant = nil)
      return unless changes.is_a?(Hash) && changes.keys.all? { |k| Kernel::TYPE_DEFAULTS.key?(k) }
      return say('These have different types. Give them one type first, or select one of them.') if mixed?(model)
      types = Store.types(model)
      name = types.key?(meant) ? meant : current(model)
      old = types[name] || current_type(model)
      new = Kernel.clean_type(old.merge(changes))
      return if new == old && types.key?(name)
      leave(model)
      count = 0
      done = Builder.operation(model, 'Edit stair type') do
        Store.save_types(model, types.merge(name => new))
        jobs = []
        Store.stairs(model).each do |s|
          spec = Store.spec(s)
          next unless spec['type'] == name
          if Kernel.ramp?(new) && spec['complete'] && spec['shape'].nil? && spec['runs'].all? { |q| q['turn'].to_f.zero? } && %w[slope flight].any? { |k| changes.key?(k) }
            spec = spec.merge('runs' => Kernel.fill([], Kernel.rested(new, spec), spec['height'])) # a straight ramp gets its landings afresh
          end
          jobs << [s, spec, new]
        end
        count = jobs.length
        Builder.build_all(jobs)
        true
      end
      say(count.zero? ? 'Type updated.' : "Updated #{count} #{Kernel.ramp?(new) ? 'ramp' : 'stair'}#{'s' if count > 1}. Ctrl+Z in SketchUp undoes it.") if done
    end

    # Gives up a stair's own width or run depth. With the comfort rule on, run depth is worked out again.
    def reset(model, key)
      g = target(model)
      return LastStep.set(model, g, key, nil) if Kernel::LAST.key?(key)
      return LastStep.set_first(model, g, key, nil) if Kernel::FIRST.key?(key)
      if key == 'steps'
        return JNRStair.draft(model)['steps'] = nil unless g
        return edit(model, g, 'Number of risers') { |s| s.reject { |k, _| k == 'steps' } }
      end
      if key == 'flight'
        return JNRStair.draft(model)['flight'] = nil unless g
        return edit(model, g, 'Landing after a rise') { |s| Kernel.rest_at(s, Store.type_of(model, g, s), nil) }
      end
      return unless %w[width going].include?(key)
      if g
        edit(model, g, 'Use type size') do |s|
          s.merge(key => key == 'going' ? Kernel.calc_going(Store.type_of(model, g, s), s['height']) : 0)
        end
      else
        JNRStair.draft(model)[key] = 0.0
      end
    end

    # ---------- library ----------

    def keep_type(model)
      name = current(model)
      type = Store.types(model)[name] || current_type(model)
      Library.put('types', name, JSON.parse(JSON.generate(bundle(model, type))))
      say("Saved to your library: #{name}")
    end

    # Copies a library type, and the profile it uses, into this model.
    # The parts of a steel or wood stair, for ordering and cutting.
    def save_list(model)
      g = target(model)
      return unless g
      spec = Store.spec(g)
      type = Store.type_of(model, g, spec)
      return say('Only stairs of steel or wood parts, or of loose treads, have a parts list.') unless parts?(spec, type)
      path = UI.savepanel('Save parts list', nil, "#{g.name} parts.csv")
      return unless path
      lay = Kernel.layout(Kernel.rebalance(spec, type), type)
      prof = Store.shape(model, type, 'sup_np', g)
      rows = spec['shape'] ? ShapeBuild.cut_list(lay, type, prof) : Assembled.cut_list(Kernel.whole(lay), type, prof)
      q = lambda { |v| "\"#{v.to_s.gsub('"', '""')}\"" }
      # The mark at the start lets Excel read accents correctly.
      File.write(path, "\uFEFFStair,Type,Part,Length mm,Width or depth mm,Thickness mm,Count\r\n" + rows.map { |r| ([q[g.name], q[spec['type']], q[r[0]]] + r[1..-1]).join(',') }.join("\r\n") + "\r\n", encoding: 'UTF-8')
      say('Parts list saved. Supports are measured along their top, before cutting angles.')
    end

    # Whether it is put together from pieces that can be ordered.
    def parts?(spec, type)
      return false if Kernel.ramp?(type)
      spec['shape'] ? spec['shape']['body'] == 'treads' : Kernel.built?(type)
    end

    def add_type(model, wish)
      data = Library.read('types')[wish] || Kernel::STARTERS[wish]
      return say('That type is no longer in your library.') unless data
      types = Store.types(model)
      name = wish
      Builder.operation(model, 'Add stair type') { name = merge_type(model, types, wish, data); Store.save_types(model, types); true } && use_type(model, name)
      say("Added to this model: #{name}")
    end

    # Adds a bundled type without touching a different one of the same name.
    def merge_type(model, types, wish, data)
      type = Kernel.clean_type(data.reject { |k, _| k =~ /_data\z/ })
      Store::SHAPES.each_key do |k|
        next unless data["#{k}_data"]
        prs = Store.profiles(model)
        pr = Profile.clean(data["#{k}_data"])
        pname = prs[type[k]] == pr ? type[k] : free_name(prs, type[k])
        Store.save_profiles(model, prs.merge(pname => pr))
        type = type.merge(k => pname)
      end
      name = types[wish] == type ? wish : free_name(types, wish)
      types[name] = type
      name
    end

    def drop(kind, name)
      Library.delete(kind, name)
      say("Removed from your library: #{name}")
    end

    # ---------- profiles ----------

    def used_by(model, name)
      Store.types(model).select { |_, t| Store::SHAPES.keys.any? { |k| t[k] == name } }.keys.map { |k| "the type #{k}" } +
        SlabBuild.all(model).select { |g| SlabBuild.uses?(g, name) }.map { |g| "slab edge #{g.name}" }
    end

    # Saves the profiles, then rebuilds only the stairs that use the changed one.
    def write_profiles(model, title, all, changed = nil)
      leave(model) if changed
      late = changed ? SlabBuild.all(model).select { |g| SlabBuild.uses?(g, changed) } : []
      hand = SlabBuild.ask(late)
      return unless hand
      Builder.operation(model, title) do
        Store.save_profiles(model, all)
        if changed
          types = Store.types(model)
          jobs = Store.stairs(model).map { |g| [g, s = Store.spec(g), types[s['type']]] }
          late.each { |g| w = SlabBuild.world(g); (h = hand.find { |q, _| q == g }) && w = SlabBuild.free(g, h[1], w); SlabBuild.build(g, Slab.clean(SlabBuild.spec(g)), w) }
          Builder.build_all(jobs.select { |_, _, t| t && Store::SHAPES.keys.any? { |k| t[k] == changed } })
        end
        true
      end
    end

    def pick_profile(model, name)
      take = lambda do |pr|
        if name && Store.profiles(model).key?(name)
          write_profiles(model, 'Replace profile shape', Store.profiles(model).merge(name => pr), name) && say("New shape for #{name}")
        else
          w, h = Profile.size(pr).map(&:round)
          add_profile(model, "Profile #{w} x #{h}", pr)
        end
        @tab = 'profiles'
        refresh
      end
      hit = JNRStair.outline_in(model.selection)
      if hit
        begin
          take.call(JNRStair.capture(*hit))
        rescue RuntimeError => e
          say(e.message)
        end
      else
        model.select_tool(FaceTool.new(&take))
      end
    end

    def add_profile(model, wish, pr)
      all = Store.profiles(model)
      name = all[wish] == pr ? wish : free_name(all, wish)
      write_profiles(model, 'Add profile', all.merge(name => pr)) && say("Profile ready: #{name}")
      @show_profile = name
    end

    def use_profile(model, name, key = 'np')
      if !name.empty? && !Store.profiles(model).key?(name)
        pr = Library.read('profiles')[name]
        return say('That profile is no longer there.') unless pr
        add_profile(model, name, Profile.clean(pr))
        name = @show_profile
      end
      set_type(model, key => name)
    end

    def edit_profile(model, name, data)
      all = Store.profiles(model)
      pr = all[name]
      return unless pr
      new = case data['do']
            when 'flip' then Profile.flip(pr)
            when 'turn' then Profile.turn(pr)
            when 'size' then Profile.resize(pr, Float(data['w']), Float(data['h']))
            end
      write_profiles(model, 'Edit profile', all.merge(name => new), name) if new
    end

    def rename_profile(model, old, wish)
      all = Store.profiles(model)
      return if wish.strip.empty? || wish.strip == old || !all.key?(old)
      name = free_name(all, wish)
      Builder.operation(model, 'Rename profile') do
        SlabBuild.all(model).each { |g| SlabBuild.uses?(g, old) && SlabBuild.rename(g, old, name) }
        d = SlabBuild.draft(model)
        d['profile'] = name if d['profile'] == old
        Store.save_profiles(model, all.map { |k, v| [k == old ? name : k, v] }.to_h)
        Store.save_types(model, Store.types(model).map { |k, t| [k, Store::SHAPES.keys.inject(t) { |a, q| a[q] == old ? a.merge(q => name) : a }] }.to_h)
        true
      end
      @show_profile = name
    end

    def delete_profile(model, name)
      return say('Built-in profiles always stay in the list.') if Profile.starters[name] == Store.profiles(model)[name]
      use = used_by(model, name)
      return say("Used by #{use.first}, so it was not deleted.") if use.any?
      write_profiles(model, 'Delete profile', Store.profiles(model).reject { |k, _| k == name })
    end

    def keep_profile(model, name)
      pr = Store.profiles(model)[name]
      return unless pr
      Library.put('profiles', name, pr)
      say("Saved to your library: #{name}")
    end

    # Puts the outline in the model as a plain face, so it can be redrawn with SketchUp's own tools.
    def place_profile(model, name)
      pr = Store.profiles(model)[name]
      return unless pr
      Builder.operation(model, 'Place profile outline') do
        g = JNRStairRailing.new_group(model.active_entities)
        g.name = "Profile #{name}"
        g.entities.add_face(pr['pts'].map { |x, y| Builder.pt(x, 0, y) })
        (pr['holes'] || []).each { |h| (f = g.entities.add_face(h.map { |x, y| Builder.pt(x, 0, y) })) && f.erase! }
        c = model.active_view.camera.target
        g.transformation = Geom::Transformation.new([c.x, c.y, [c.z, 0].max])
        model.selection.clear
        model.selection.add(g)
        true
      end
      say('Outline placed. Double-click it and change its lines with any tool. Then select it and choose Replace with a face.')
    end

    def free_name(types, wish)
      base = wish.strip.empty? ? 'Stair type' : wish.strip[0, 80]
      name = base
      i = 2
      while types.key?(name)
        name = "#{base} (#{i})"
        i += 1
      end
      name
    end

    def set_instance(key, value)
      model = Sketchup.active_model
      g = target(model)
      d = JNRStair.draft(model)
      num = Float(value) rescue nil
      case key
      when 'from_click' then d['from_click'] = value ? true : false
      when 'last', 'last_t', 'last_len' then LastStep.set(model, g, key, value) unless picks(model).length > 1
      when 'cut' then set_cut(model, g, value ? true : false)
      when 'first', 'first_t', 'first_len' then LastStep.set_first(model, g, key, value) unless picks(model).length > 1
      when 'align'
        return unless DrawTool::ALIGN.include?(value)
        g ? edit(model, g, 'Stair draw line') { |s| s.merge('align' => value) } : d['align'] = value
      when 'width', 'going'
        return if num.nil? || (key == 'going' && Kernel.ramp?(Store.types(model)[current(model)] || {}))
        a, b = Kernel::LIMITS[key]
        num = [[num, a].max, b].min.to_f
        g ? edit(model, g, "Stair #{key == 'width' ? 'width' : 'run depth'}") { |s| s.merge(key => num) } : d[key] = num
      when 'steps'
        return if num.nil?
        s = g ? Store.spec(g) : { 'height' => d['top'] - d['base'] }
        type = g ? Store.type_of(model, g, s) : Store.types(model)[d['type']]
        return if s['shape'] || s['wind']
        bad = JNRStair.steps_trouble(type, s['height'], num.round)
        return say(bad) || refresh if bad
        g ? edit(model, g, 'Number of risers') { |x| x.merge('steps' => { 'n' => num.round, 'h' => x['height'] }) } : d['steps'] = num.round
      when 'flight'
        return if num.nil?
        s = g ? Store.spec(g) : {}
        return if s['shape'] || s['wind']
        num = [[num, 0].max, Kernel::LIMITS['flight'][1]].min.to_f
        g ? edit(model, g, 'Landing after a rise') { |x| Kernel.rest_at(x, Store.type_of(model, g, x), num) } : d['flight'] = num
      when 'off_b', 'off_t'
        return if g.nil? || num.nil?
        num = [[num, -2000.0].max, 2000.0].min
        s = Store.spec(g)
        by = num - s[key].to_f
        high = s['height'] + (key == 'off_t' ? by : -by)
        return say('Then the top would not be above the bottom.') if high < lowest(Store.type_of(model, g, s))
        edit(model, g, 'Floor finish') do |x|
          g.transform!(Geom::Transformation.new([0, 0, by * MM])) if key == 'off_b'
          x.merge('height' => high, key => num)
        end
      when 'base', 'top'
        return if num.nil? || num.abs > 1e7
        # With a floor finish the height that is typed is the one below it.
        num += Store.spec(g)[key == 'base' ? 'off_b' : 'off_t'].to_f if g
        base = g ? g.transformation.origin.z.to_f / MM : d['base']
        top = g ? base + Store.spec(g)['height'] : d['top']
        key == 'base' ? base = num : top = num
        low = lowest(g ? Store.type_of(model, g, Store.spec(g)) : Store.types(model)[d['type']])
        if top - base < low || top - base > 100_000
          say("The top must be at least #{low} mm above the bottom.")
        elsif g
          edit(model, g, 'Stair elevation') do |s|
            o = g.transformation.origin
            g.transform!(Geom::Transformation.new([0, 0, base * MM - o.z])) if key == 'base'
            s.merge('height' => top - base)
          end
        else
          d['base'] = base
          d['top'] = top
          # A bottom that is set stays, whatever is clicked. So does a top.
          key == 'base' ? d['from_click'] = false : d['fixed'] = true
        end
      end
      refresh
      JNRStair.tool.refresh if JNRStair.tool
    end

    # How a stair made from faces is built: on a slab, or as loose treads.
    def set_body(model, body)
      g = target(model)
      return unless g && Shape::BODIES.include?(body) && Store.spec(g)['shape']
      edit(model, g, 'Stair body') { |s| s.merge('shape' => s['shape'].merge('body' => body)) }
    end

    # Moves one riser between a run and its neighbour, so the total stays the same.
    # The slanted double line that shows in a plan where the stair is cut.
    def set_cut(model, g, on)
      return JNRStair.draft(model)['cut'] = on unless g
      edit(model, g, 'Cut line') { |s| on ? s.merge('cut' => true) : s.reject { |k, _| k == 'cut' } }
    end

    # Nothing: as wide as the stair again.
    def set_run_width(model, i, value)
      g = target(model)
      return unless g && i >= 0 && Store.spec(g)['runs'][i] && Store.spec(g)['shape'].nil?
      num = Float(value) rescue nil
      edit(model, g, 'Run width') do |s|
        runs = s['runs'].map(&:dup)
        num ? runs[i]['w'] = [[num, Kernel::LIMITS['width'][0]].max, Kernel::LIMITS['width'][1]].min.to_f : runs[i].delete('w')
        new = s.merge('runs' => runs)
        why, = Plan.trouble(Kernel.layout(new, t = Store.type_of(model, g, s)), t)
        raise why if why
        new
      end
    end

    def move_riser(model, i, by)
      g = target(model)
      return unless g && by.abs == 1 && i >= 0 && Store.spec(g)['runs'][i] && Store.spec(g)['shape'].nil?
      edit(model, g, 'Move riser') do |s|
        runs = s['runs'].map(&:dup)
        n, = Kernel.steps(s, Store.type_of(model, g, s))
        free = n - runs.map { |r| r['n'] }.inject(0, :+)
        j = runs[i + 1] ? i + 1 : i - 1
        other = j >= 0 ? runs[j] : nil
        if !s['complete'] && (by < 0 || free > 0) then runs[i]['n'] += by
        elsif other && other['n'] - by >= 1
          runs[i]['n'] += by
          other['n'] -= by
        end
        next s if runs.any? { |r| r['n'] < 1 }
        s.merge('runs' => runs)
      end
    end

    def export(model)
      path = UI.savepanel('Save stair types', nil, 'JNR stair types.json')
      return unless path
      File.write(path, JSON.pretty_generate('jnr_stair_types' => Store.types(model).map { |k, t| [k, bundle(model, t)] }.to_h), encoding: 'UTF-8')
    end

    def import(model)
      path = UI.openpanel('Load stair types', nil, 'Stair types|*.json||')
      return unless path
      found = JSON.parse(File.read(path, encoding: 'UTF-8'))['jnr_stair_types']
      raise 'This file holds no stair types.' unless found.is_a?(Hash)
      types = Store.types(model)
      Builder.operation(model, 'Load stair types') do
        found.each { |k, v| merge_type(model, types, k.to_s, v) }
        Store.save_types(model, types)
        true
      end && say("Loaded #{found.length} type#{'s' if found.length > 1}.")
    end
  end
end
