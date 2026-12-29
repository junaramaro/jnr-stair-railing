module JNRRailing
  module Panel
    extend JNRStairRailing::Types
    KIND = { word: 'railing', all: :railings, dict: DICT }.freeze unless const_defined?(:KIND, false)

    module_function

    def store() Store end
    def side() JNRRailing end
    def builder() Builder end
    def operation(*args, &work) Builder.operation(*args, &work) end

    # Stairs and railings share one window. This is the 'rail' page of it.
    def show(tab = nil)
      @tab = tab if tab
      JNRStairRailing::Window.show('rail')
    end

    def open?() JNRStairRailing::Window.open? end
    def refresh() JNRStairRailing::Window.refresh end

    def take_tab
      t = @tab
      @tab = nil
      t
    end

    def library_state(kind, name, data)
      l = Library.read(kind)
      !l.key?(name) ? 'no' : l[name] == JSON.parse(JSON.generate(data)) ? 'yes' : 'changed'
    end

    def tool_state
      t = JNRRailing.tool
      t && t.panel_state
    end

    # In the window when it is open, otherwise as a small message of SketchUp's own.
    def say(text) JNRStairRailing::Window.say(text) end
    def take_toast() JNRStairRailing::Window.take_toast end

    def drop(kind, name)
      Library.delete(kind, name)
      say("Removed from your library: #{name}")
    end

    def target(model) Store.selected(model) end

    def inside(model) (model.active_path || []).find { |e| Store.railing?(e) } end

    def leave(model)
      g = inside(model)
      50.times { break unless inside(model) && model.close_active }
      PathEdit.finish(model, g) if g && g.valid? && PathEdit.editing?(g) && !inside(model)
    end

    def state
      model = Sketchup.active_model
      types = Store.types(model)
      g = target(model)
      spec = g ? Store.spec(g) : JNRRailing.draft(model)
      list = picks(model)
      # Several together: the page shows their type, and what is set goes to all of them.
      spec = spec.merge('type' => current(model)) if g.nil? && list.any?
      type = g || list.any? && !mixed?(model) ? current_type(model) : types[spec['type']]
      src = spec['source'] || {}
      { 'many' => list.length > 1 ? list.length : 0, 'mixed' => mixed?(model), 'name_next' => take_name_next,
        'types' => types.keys, 'type_name' => spec['type'], 'type' => type.reject { |k, _| k == 'shapes' }, 'known' => types.key?(spec['type']),
        'users' => Store.railings(model).count { |r| Store.spec(r)['type'] == spec['type'] }, 'limits' => Kernel::LIMITS,
        'materials' => (model.materials.map(&:name) + [Builder::COLOR, Builder::TIMBER, Builder::GLASS].map(&:first)).uniq.sort, 'lib_types' => Library.read('types').keys.sort_by(&:downcase),
        'lib_type' => library_state('types', spec['type'], type), 'profiles' => profile_list(model), 'tab' => take_tab,
        'gallery' => gallery(model), 'ready' => Kernel::STARTERS.keys - types.keys,
        'show_profile' => (n = @show_profile; @show_profile = nil; n), 'inside' => (x = inside(model)) && (PathEdit.editing?(x) ? 'path' : 'hand'), 'focus' => x && PathEdit.editing?(x) ? JNRStairRailing::Focus.state(model) : nil, 'over' => x && PathEdit.over?(x), 'flat' => x && !x.get_attribute(DICT, PathEdit::FLAT).nil?, 'tool' => tool_state, 'toast' => take_toast,
        'selected' => g ? (g.name.empty? ? 'Railing' : g.name) : nil, 'on_stair' => src['kind'] == 'stair', 'line_side' => src['kind'] == 'path' ? side_of(src) : nil, 'skip' => (spec['skip'] || []).any? || !src['path'].nil?, 'changed' => !src['path'].nil?,
        'notes' => JNRStairRailing::Notes.state(g), 'any' => !g.nil? || list.any?, 'where' => g ? place(model, g, spec) : '', 'lift' => spec['lift'].to_f.round(3), 'aside' => spec['aside'].to_f.round(3), 'trimmed' => !g.nil? && Ends.any?(spec), 'over_a' => ((spec['over'] || {})['a'] || type['ext']).to_f, 'over_b' => ((spec['over'] || {})['b'] || type['ext_end']).to_f,
        'lost' => Store.lost(model, type), 'post_w' => (d = Store.post_part(model, type)) ? (d.bounds.width.to_f / MM).round(1) : nil,
        'post_a' => end_post(spec, type, 'a'), 'post_b' => end_post(spec, type, 'b'), 'post_c' => end_post(spec, type, 'c'), 'ground' => spec['ground'] != false, 'picked' => !Ground.picked(spec).nil?, 'reached' => !Reach.picked(spec).nil?, 'unlike' => unlike(model, g),
        'on_ramp' => src['kind'] == 'stair' && g && (r = PathEdit.host_of(model, g, spec)) && (r['ramp'] || r['form'] == 'ramp') ? true : false, 'top_end' => src['kind'] == 'stair' && g && (h = PathEdit.host_of(model, g, spec)) ? TopEnd.state(h, spec, type) : nil, 'top_own' => !spec['onto'].nil?, 'tip_a' => tip_of(spec, type, 'a'), 'tip_b' => tip_of(spec, type, 'b'), 'own' => own?(spec), 'tips' => JNRRailing.tool.is_a?(TipTool), 'cut_ends' => (spec['ends'] || {}).keys, 'posts_move' => spec['posts_move'] == true, 'open' => !g.nil? && !src['closed'], 'op' => JNRRailing.tool.is_a?(EndTool) ? JNRRailing.tool.mode : nil, 'counts' => g ? JSON.parse(g.get_attribute(DICT, 'counts') || '{}') : {} }
    end

    def place(model, g, spec)
      src = spec['source']
      return "#{src['closed'] ? 'Around a closed line' : 'Along a drawn line'}#{', and follows it' if src['line']}" unless src['kind'] == 'stair'
      s = Store.host(model, g, spec)
      s ? "On #{s.name.empty? ? 'a stair' : s.name}, #{src['side']} side" : 'Its stair was deleted, so it stays as it was'
    end

    def profile_list(model)
      types = Store.types(model)
      lib = Library.read('profiles')
      mine = Store.profiles(model)
      rows = mine.map do |k, v|
        w, h = Profile.size(v)
        { 'name' => k, 'pts' => v['pts'], 'holes' => [], 'w' => w.round(1), 'h' => h.round(1),
          'types' => types.count { |_, t| Store.shape_names(t).include?(k) }, 'saved' => lib[k] == v ? 'yes' : lib.key?(k) ? 'changed' : 'no' }
      end
      rest = lib.reject { |k, _| mine.key?(k) }.map do |k, v|
        begin
          c = Profile.clean(v)
          w, h = Profile.size(c)
          { 'name' => k, 'pts' => c['pts'], 'holes' => [], 'w' => w.round(1), 'h' => h.round(1), 'lib' => true }
        rescue StandardError
          nil
        end
      end.compact
      text = JSON.generate([rows, rest])
      return nil if text == @sent
      @sent = text
      { 'model' => rows, 'library' => rest }
    end

    # ---------- changes ----------

    def act(name, data)
      model = Sketchup.active_model
      case name
      when 'ready' then @sent = nil
      when 'draw' then JNRRailing.start_draw
      when 'path' then JNRRailing.start_path
      when 'alone', 'above' then focus(model, name)
      when 'help' then Native.help
      when 'note' then JNRStairRailing::Notes.set(target(model), data['key'].to_s, data['value'])
      when 'flip' then flip(model)
      when 'line_side' then line_side(model, data.to_s)
      when 'match' then match(model)
      when 'tips' then JNRRailing.start_tips
      when 'own_type' then own_type(model)
      when 'from_parts' then JNRRailing.start_parts
      when 'like_type' then like_type(model, data)
      when 'shift' then shift(model, data['key'].to_s, data['value'])
      when 'ends' then start_ends(model, data.to_s)
      when 'posts_move' then (g = target(model)) && edit(model, g, data ? 'Posts move with the end' : 'Posts stay in place') { |s| data ? s.merge('posts_move' => true) : s.reject { |k, _| k == 'posts_move' } }
      when 'ends_off' then (g = target(model)) && edit(model, g, 'Remove trims and cuts') { |s| Ends.bare(s) }
      when 'restore' then (g = target(model)) && edit(model, g, 'Put railing path back') { |s| Ends.bare(s).merge('skip' => [], 'source' => s['source'].reject { |k, _| k == 'path' }) }
      when 't_finish', 't_back', 't_cancel' then JNRRailing.tool.panel_action(name) if JNRRailing.tool
      when 'leave' then leave(model)
      when 'gallery' then self.gallery = data
      when 'gap' then JNRRailing.start_gap
      when 'use_type' then use_type(model, data.to_s)
      when 'type' then change_type(model, data['for']) { |t| put(model, t, data['path'], data['value']) }
      when 'rail_add' then change_type(model) { |t| add_rail(t) }
      when 'rail_drop' then change_type(model) { |t| Kernel.drop_rail(t, data.to_i) }
      when 'part_add' then change_type(model) { |t| t['bal']['parts'] << t['bal']['parts'].last.dup }
      when 'part_drop' then change_type(model) { |t| t['bal']['parts'].length > 1 && t['bal']['parts'].delete_at(data.to_i) }
      when 'comp' then pick_component(model, data)
      when 'new' then new_type(model, data.to_s)
      when 'rename' then data.is_a?(Hash) ? rename_type(model, data['name'].to_s, data['for']) : rename_type(model, data.to_s)
      when 'delete' then delete_type(model)
      when 'keep_type' then keep_type(model)
      when 'add_type' then add_type(model, data.to_s)
      when 'drop_type' then drop('types', data.to_s)
      when 'save' then export(model)
      when 'load' then import(model)
      when 'list' then save_list(model)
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
      end
      JNRRailing.tool.refresh if JNRRailing.tool && name != 'path'
    end

    # Moves one whole railing up, down or sideways from its stair, slab or line. With none
    # selected it sets where the next one goes.
    def shift(model, key, value)
      v = Float(value) rescue nil
      return say('Select one railing for this.') if picks(model).length > 1
      return past(model, key[-1], v) if %w[over_a over_b].include?(key)
      return tip(model, key[-1], value.to_s) if %w[tip_a tip_b].include?(key)
      return on_surface(model, value ? true : false) if key == 'ground'
      return let_go_top(model) if key == 'ceil'
      return top_end(model, value ? true : false) if key == 'onto'
      return post_at(model, key[-1], value ? true : false) if %w[post_a post_b post_c].include?(key)
      most = %w[lift aside].include?(key) && Kernel::LIMITS[key]
      return unless most && v && v >= most[0] && v <= most[1]
      g = target(model)
      return JNRRailing.draft(model)[key] = v unless g
      edit(model, g, key == 'lift' ? 'Railing height offset' : 'Railing side offset') { |s| s.merge(key => v) }
    end

    POSTS = { 'a' => ['first', 'first post'], 'b' => ['last', 'last post'], 'c' => ['corners', 'posts at corners and landings'] }.freeze unless const_defined?(:POSTS, false)

    def on_surface(model, on)
      g = target(model)
      g && edit(model, g, on ? 'Posts down to the surface' : 'Posts at the line') { |s| on ? s.reject { |k, _| k == 'ground' } : s.merge('ground' => false) }
    end

    # Ends on the last step, or on the upper floor.
    def top_end(model, on)
      g = target(model)
      return unless g
      host = PathEdit.host_of(model, g, Store.spec(g))
      return if host.nil? || TopEnd.put(host, s = Store.spec(g), on, type = Store.type_of(model, g, s)) == s
      edit(model, g, on ? 'Railing ends on the floor' : 'Railing ends on the last step') { |x| TopEnd.put(host, x, on, type) }
    end

    # What helps to see the line that is being changed.
    def focus(model, name)
      g = inside(model)
      return unless g && PathEdit.editing?(g)
      name == 'alone' ? JNRStairRailing::Focus.alone(model) : JNRStairRailing::Focus.above(model, JNRStairRailing::Focus.drawn(g))
      model.active_view.invalidate
    end

    def let_go_top(model)
      g = target(model)
      g && edit(model, g, 'Balusters as in the type') { |s| Reach.without(s) }
    end

    # A type with the balusters as long as they reach now, for this railing.
    def reached_type(model, g, spec, type, offer)
      return false unless Ends.ask([g])
      done = operation(model, 'Balusters up to a face') { Reach.apply(model, g, spec, type, offer) || true }
      return false unless done
      @name_next = true unless offer[:known]
      say("#{offer[:known] ? 'Type' : 'New type'}: #{offer[:name]}. #{named([g])} uses it now. Its Top offset for balusters is #{offer[:type]['bal']['hi'].round} mm.")
      true
    end

    def type_post(type, q) q == 'c' ? Kernel.turns?(type) : type['post'][POSTS[q][0]] end

    def end_post(spec, type, q) ((spec['posts'] || {}).fetch(q) { type_post(type, q) }) && posts?(type) end

    def posts?(type) !(type['post']['shape'].empty? && type['post']['comp'].empty?) end

    # A post at the start (a), end (b) or corners and landings (c) of one railing, or none. What the type says means: follow it.
    def post_at(model, q, on)
      g = target(model)
      return unless g
      type = Store.type_of(model, g, Store.spec(g))
      return say('This type has no posts. Choose a shape for them under Type, Posts.') unless posts?(type)
      edit(model, g, "#{on ? 'Add' : 'Remove'} #{POSTS[q][1]}") do |s|
        o = (s['posts'] || {}).reject { |k, _| k == q }
        o[q] = on unless type_post(type, q) == on
        o.empty? ? s.reject { |k, _| k == 'posts' } : s.merge('posts' => o)
      end
    end

    def may_redraw?(list) Ends.ask(list) end

    TIP = 300.0 # mm, for a handrail that had no length past its post yet

    # How the handrail ends: 'none' stops it at the post, the others are in Kernel::TIPS.
    def tip_of(spec, type, q)
      long = ((spec['over'] || {})[q] || type[q == 'a' ? 'ext' : 'ext_end']).to_f
      long < 0.01 ? 'none' : (spec['tip'] || {})[q] || type["tip_#{q}"]
    end

    def tip(model, q, way)
      g = target(model)
      return unless g && (way == 'none' || Kernel::TIPS.include?(way))
      type = Store.type_of(model, g, Store.spec(g))
      edit(model, g, 'Handrail end') { |s| with_tip(s, type, q, way == 'none' ? 0.0 : [past_of(s, type, q), 0.0].max.zero? ? TIP : past_of(s, type, q), way == 'none' ? nil : way) }
    end

    def past_of(spec, type, q) ((spec['over'] || {})[q] || type[q == 'a' ? 'ext' : 'ext_end']).to_f end

    # A railing's record with this length and shape at one end. What the type says anyway is left out. way: nil keeps it.
    def with_tip(spec, type, q, long, way = nil)
      own = { 'over' => long && (long - type[q == 'a' ? 'ext' : 'ext_end'].to_f).abs > 0.001 ? long : nil }
      own['tip'] = way == type["tip_#{q}"] ? nil : way if way
      own.inject(spec) do |s, (k, v)|
        h = (s[k] || {}).reject { |x, _| x == q }
        h[q] = v unless v.nil?
        h.empty? ? s.reject { |x, _| x == k } : s.merge(k => h)
      end
    end

    OWN = %w[over tip posts onto lift aside].freeze unless const_defined?(:OWN, false)

    # Whether this railing differs from its type in anything a type can hold.
    def own?(spec) OWN.any? { |k| v = spec[k]; !(v.nil? || v == {} || v == 0) } end

    # Back to what the type says, for one thing or for all of them.
    def like_type(model, key)
      g = target(model)
      return unless g
      edit(model, g, 'As in the type') do |s|
        next OWN.inject(s) { |x, k| x.reject { |y, _| y == k } } if key.nil? || key == 'all'
        name, q = key.to_s.split('_')
        next s.reject { |k, _| k == name } unless q
        # The length of the handrail and the way it ends are one thing for whoever looks at it.
        (name == 'over' ? %w[over tip] : [{ 'post' => 'posts' }.fetch(name, name)]).inject(s) do |x, k|
          h = (x[k] || {}).reject { |y, _| y == q }
          h.empty? ? x.reject { |y, _| y == k } : x.merge(k => h)
        end
      end
    end

    # The type as this one railing is now.
    def as_built(type, spec)
      t = JSON.parse(JSON.generate(type))
      over, tip, posts = %w[over tip posts].map { |k| spec[k] || {} }
      { 'a' => %w[ext tip_a first], 'b' => %w[ext_end tip_b last] }.each do |q, (long, way, post)|
        t[long] = over[q].to_f if over.key?(q)
        t[way] = tip[q] if tip.key?(q)
        t['post'][post] = posts[q] if posts.key?(q)
      end
      t['post'] = t['post'].merge('corners' => posts['c'], 'slopes' => posts['c'] && t['post']['slopes']) if posts.key?('c')
      t['lift'] = t['lift'].to_f + spec['lift'].to_f
      t['offset'] = (spec['source']['center'] ? 0.0 : t['offset'].to_f) + spec['aside'].to_f
      t['top'] = spec['onto'] ? 'floor' : 'step' unless spec['onto'].nil?
      Kernel.clean_type(t)
    end

    # Makes a type of one railing with its own changes. It looks the same afterwards, and others can use the type.
    def own_type(model)
      g = target(model)
      return say('Select one railing first. Its own changes become part of the new type.') unless g
      spec = Store.spec(g)
      return new_type(model) unless own?(spec)
      return unless Ends.ask([g])
      types = Store.types(model)
      name = next_name(types, spec['type'])
      type = as_built(Store.type_of(model, g, spec), spec)
      leave(model)
      done = operation(model, 'New type from a railing') do
        Store.save_types(model, types.merge(name => type))
        bare = OWN.inject(spec) { |s, k| s.reject { |x, _| x == k } }
        Builder.build(g, bare.merge('type' => name, 'source' => bare['source'].reject { |k, _| k == 'center' }), type)
        true
      end
      return unless done
      @name_next = true
      say("New type: #{name}. It holds the changes of #{named([g])}, and can be chosen for any railing.")
    end

    # How far the top rail of one railing goes past its start (a) or end (b). The number of the type means: follow it.
    def past(model, q, v)
      g = target(model)
      most = Kernel::LIMITS['ext']
      return unless g && v && v >= most[0] && v <= most[1]
      type = Store.type_of(model, g, Store.spec(g))
      edit(model, g, 'Top rail past the post') do |s|
        o = (s['over'] || {}).reject { |k, _| k == q }
        o[q] = v unless (type[q == 'a' ? 'ext' : 'ext_end'].to_f - v).abs < 0.001
        o.empty? ? s.reject { |k, _| k == 'over' } : s.merge('over' => o)
      end
    end

    def start_ends(model, mode)
      leave(model)
      model.select_tool(EndTool.new(mode))
    end

    def edit(model, group, title)
      leave(model)
      return unless Ends.ask([group])
      done = Builder.operation(model, title) do
        spec = yield Store.spec(group)
        Builder.build(group, spec, Store.type_of(model, group, spec))
      end
      say('Railing updated. Ctrl+Z in SketchUp undoes it.') if done
      done
    end

    # The railing on the other side of the same stair.
    def mate(model, g)
      s = Store.spec(g)
      return nil unless s['source']['kind'] == 'stair' && s['source']['path'].nil?
      stair = Store.host(model, g, s)
      stair && Store.railings(model).find { |r| r != g && (x = Store.spec(r))['source']['kind'] == 'stair' && x['source']['path'].nil? && x['source']['side'] != s['source']['side'] && Store.host(model, r, x) == stair }
    end

    SAME = %w[type lift aside over tip posts onto].freeze unless const_defined?(:SAME, false)

    # Its name when it is set another way than this one, or nil.
    def unlike(model, g)
      m = g && mate(model, g)
      return nil unless m
      a, b = [g, m].map { |r| s = Store.spec(r); SAME.map { |k| v = s[k]; v.nil? || v == 0 || v == {} ? nil : v } }
      a == b ? nil : (m.name.empty? ? 'the other side' : m.name)
    end

    # Type, offsets and posts as on the other side. How each is trimmed or cut stays its own.
    def match(model)
      g = target(model)
      m = g && mate(model, g)
      return say('There is no railing on the other side of this stair.') unless m
      from = Store.spec(m)
      done = edit(model, g, 'Match the other side') { |s| s.reject { |k, _| SAME.include?(k) }.merge(from.select { |k, _| SAME.include?(k) }) }
      say("This railing has the type, offsets and posts of #{m.name.empty? ? 'the other side' : m.name} now.") if done
    end

    def flip(model)
      g = target(model)
      return unless g
      src = Store.spec(g)['source']
      if src['kind'] == 'stair'
        other = src['side'] == 'left' ? 'right' : 'left'
        host = Store.host(model, g, Store.spec(g))
        busy = Store.railings(model).any? { |r| r != g && (s = Store.spec(r))['source']['side'] == other && s['source']['path'].nil? && host && Store.host(model, r, s) == host }
        return say('The other side already has a railing.') if busy
        edit(model, g, 'Switch railing side') { |s| Ends.bare(s).merge('skip' => [], 'source' => src.reject { |k, _| k == 'path' }.merge('side' => other)) }
      else
        line_side(model, src['flip'] ? 'left' : 'right')
      end
    end

    def on_side(side) { 'flip' => side == 'right' || side == true }.merge(side == 'center' ? { 'center' => true } : {}) end
    def side_of(src) src['center'] ? 'center' : src['flip'] ? 'right' : 'left' end

    # Which side of its line a railing stands on, or on the middle of it.
    def line_side(model, side)
      g = target(model)
      return unless g && RailTool::SIDES.key?(side)
      src = Store.spec(g)['source']
      return if src['kind'] == 'stair' || side_of(src) == side
      edit(model, g, 'Side of the line') { |s| s.merge('source' => src.reject { |k, _| k == 'center' }.merge(on_side(side))) }
    end

    # Changes a copy of the type, then rebuilds everything that uses it in one undo step.
    # meant: the type a value was typed for. It goes there, even when something else was selected meanwhile.
    def change_type(model, meant = nil)
      types = Store.types(model)
      return say('These railings have different types. Give them one type first, or select one of them.') if mixed?(model)
      name = types.key?(meant) ? meant : current(model)
      old = types[name] || current_type(model)
      new = JSON.parse(JSON.generate(old))
      yield new
      new = Kernel.clean_type(new)
      return if new == old && types.key?(name)
      leave(model)
      rebuild(model, 'Edit railing type', types.merge(name => new)) { |s| s['type'] == name }
    end

    def rebuild(model, title, types, join = false)
      n = 0
      return unless Ends.ask(Store.railings(model).select { |r| yield(Store.spec(r)) })
      done = Builder.operation(model, title, join) do
        Store.save_types(model, types)
        fresh = Store.types(model)
        jobs = Store.railings(model).map { |r| [r, s = Store.spec(r), fresh[s['type']]] }.select { |_, s, t| t && yield(s) }
        n = jobs.length
        Builder.build_all(jobs)
        true
      end
      say(n.zero? ? 'Type updated.' : "Updated #{n} railing#{'s' if n > 1}. Ctrl+Z in SketchUp undoes it.") if done
      done
    end

    # Library shapes are copied into the model the moment they are chosen.
    def put(model, t, path, value)
      key = path.last
      if key == 'shape' || path[1] == 'parts'
        name = value.is_a?(Hash) ? value['shape'] : value
        if !name.to_s.empty? && !Store.profiles(model).key?(name) && (pr = Library.read('profiles')[name])
          Store.save_profiles(model, Store.profiles(model).merge(name => Profile.clean(pr)))
        end
      end
      %w[first last].each { |k| t['post'][k] = value ? true : false } if path == %w[post ends]
      spot = path[0..-2].inject(t) { |o, k| o.is_a?(Array) || o.is_a?(Hash) ? o[k] : nil }
      return unless (spot.is_a?(Hash) && spot.key?(key)) || (spot.is_a?(Array) && key.is_a?(Integer) && spot[key])
      spot[key] = value
      # A shape takes the place of a component.
      t['post']['comp'] = '' if path == %w[post shape]
      t['post']['mid_comp'] = '' if path == %w[post mid_shape]
    end

    def add_rail(t)
      last = t['rails'].last
      low = t['rails'].map { |r| r['h'] }.min
      t['rails'] << Kernel::RAIL.merge('shape' => last['shape'], 'h' => [(low / 2).round(-1), 100].max.to_f, 'mat' => last['mat'])
    end

    def holds_ours?(d, deep = 0)
      deep < 6 && d.entities.to_a.any? { |e| FromParts.box?(e) && (FromParts.ours?(e) || holds_ours?(e.definition, deep + 1)) }
    end

    def pick_component(model, data)
      model.select_tool(PartTool.new do |d|
        next say('That component holds a stair or railing, so it can not be a part of one. Click another.') if holds_ours?(d)
        change_type(model) do |t|
          if data['where'] == 'fill' then t['fill'] = t['fill'].merge('kind' => 'comp', 'comp' => d.name)
          elsif data['where'] == 'post' then t['post'] = t['post'].merge('comp' => d.name)
          elsif data['where'] == 'mid' then t['post'] = t['post'].merge('mid_comp' => d.name)
          elsif t['bal']['parts'][data['i'].to_i] then t['bal']['parts'][data['i'].to_i] = { 'comp' => d.name }
          end
        end
      end)
    end

    # ---------- library and files ----------

    # The user's components are saved beside the type as .skp files.
    def comp_names(t) Store.comp_names(t) end

    # Components that a type needs and that are gone from the model are taken from the user's library, if they are there.
    def fetch(model, type)
      Store.lost(model, type).each do |n|
        next unless File.exist?(comp_file(n))
        d = model.definitions.load(comp_file(n))
        Store.know(d, n) if d
      end
    end

    def comp_file(name) File.join(Library.dir, 'components', "#{name.gsub(/[^\p{L}\p{N} ._-]/, '_')}.skp") end

    def keep_type(model)
      name = current(model)
      Store.save_types(model, Store.types(model)) unless model.get_attribute(DICT, 'types')
      type = Store.types(model)[name] || current_type(model)
      missed = comp_names(type).reject do |n|
        d = Store.component(model, n)
        FileUtils.mkdir_p(File.dirname(comp_file(n)))
        d && d.save_as(comp_file(n))
      end
      Library.put('types', name, JSON.parse(JSON.generate(type)))
      say(missed.empty? ? "Saved to your library: #{name}" : "Saved, but not its component #{missed.first}.")
    end

    def add_type(model, wish)
      data = Library.read('types')[wish] || Kernel::STARTERS[wish]
      return say('That type is no longer in your library.') unless data
      types = Store.types(model)
      name = wish
      ok = Builder.operation(model, 'Add railing type') { name = merge_type(model, types, wish, data); Store.save_types(model, types); true }
      return unless ok
      use_type(model, name)
      say("Added to this model: #{name}")
    end

    # Brings a type and its shapes in, without touching different ones of the same name.
    def merge_type(model, types, wish, data)
      type = Kernel.clean_type(data)
      (type['shapes'] || {}).each do |n, v|
        prs = Store.profiles(model)
        pr = Profile.clean(v)
        next if prs[n] == pr
        to = free_name(prs, n)
        Store.save_profiles(model, prs.merge(to => pr))
        swap(type, n, to) unless to == n
      end
      fetch(model, type)
      same = types[wish] && types[wish].reject { |k, _| k == 'shapes' } == type.reject { |k, _| k == 'shapes' }
      name = same ? wish : free_name(types, wish)
      types[name] = type
      name
    end

    def swap(t, old, new)
      t['rails'].each { |r| r['shape'] = new if r['shape'] == old }
      t['bal']['parts'].each { |p| p['shape'] = new if p['shape'] == old }
      %w[shape mid_shape].each { |k| t['post'][k] = new if t['post'][k] == old }
      t
    end

    def export(model)
      path = UI.savepanel('Save railing types', nil, 'JNR railing types.json')
      return unless path
      Store.save_types(model, Store.types(model))
      File.write(path, JSON.pretty_generate('jnr_railing_types' => Store.types(model)), encoding: 'UTF-8')
      say('Saved. Components are not part of the file.') if Store.types(model).values.any? { |t| comp_names(t).any? }
    end

    def import(model)
      path = UI.openpanel('Load railing types', nil, 'Railing types|*.json||')
      return unless path
      found = JSON.parse(File.read(path, encoding: 'UTF-8'))['jnr_railing_types']
      raise 'This file holds no railing types.' unless found.is_a?(Hash)
      types = Store.types(model)
      ok = Builder.operation(model, 'Load railing types') { found.each { |k, v| merge_type(model, types, k.to_s, v) }; Store.save_types(model, types); true }
      say("Loaded #{found.length} type#{'s' if found.length > 1}.") if ok
    end

    # A spreadsheet of every rail, post, baluster and panel to cut.
    def save_list(model)
      g = target(model)
      all = g ? [g] : Store.railings(model)
      return say('There are no railings to list.') if all.empty?
      path = UI.savepanel('Save parts list', nil, "#{g ? g.name : 'All railings'} parts.csv")
      return unless path
      q = lambda { |v| "\"#{v.to_s.gsub('"', '""')}\"" }
      rows = all.flat_map { |r| Builder.cut_list(model, r).map { |part, long, tall, n| [q[r.name], q[Store.spec(r)['type']], q[part], long, tall, n].join(',') } }
      # The mark at the start lets Excel read accents correctly.
      File.write(path, "\uFEFFRailing,Type,Part,Length mm,Height mm,Count\r\n" + rows.join("\r\n") + "\r\n", encoding: 'UTF-8')
      say('Parts list saved. Rail lengths are along the top, before cutting angles.')
    end

    # ---------- profiles, shared with JNR Stair ----------

    def used_by(model, name)
      own = Store.types(model).select { |_, t| Store.shape_names(t).include?(name) }.keys
      raw = model.get_attribute(STAIR, 'types')
      own + (raw ? JSON.parse(raw).select { |_, t| %w[np ge_np sup_np].any? { |k| t[k] == name } }.keys : [])
    rescue JSON::ParserError
      own
    end

    def write_profiles(model, title, all, changed = nil)
      leave(model) if changed
      ok = Builder.operation(model, title) do
        Store.save_profiles(model, all)
        true
      end
      return ok unless ok && changed && Store.types(model).any? { |_, t| Store.shape_names(t).include?(changed) }
      types = Store.types(model)
      rebuild(model, title, types, true) { |s| types[s['type']] && Store.shape_names(types[s['type']]).include?(changed) }
    end

    def rename_profile(model, old, wish)
      all = Store.profiles(model)
      return if wish.strip.empty? || wish.strip == old || !all.key?(old)
      return say('A stair type uses this name. Duplicate the profile instead.') if (used_by(model, old) - Store.types(model).keys).any?
      name = free_name(all, wish)
      Builder.operation(model, 'Rename profile') do
        Store.save_profiles(model, all.map { |k, v| [k == old ? name : k, v] }.to_h)
        Store.save_types(model, Store.types(model).map { |k, t| [k, swap(JSON.parse(JSON.generate(t)), old, name)] }.to_h) if model.get_attribute(DICT, 'types')
        true
      end
      @show_profile = name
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
      hit = JNRRailing.outline_in(model.selection)
      if hit
        begin
          take.call(JNRRailing.capture(*hit))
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

    def delete_profile(model, name)
      return say('Built-in profiles always stay in the list.') if Profile.starters[name] == Store.profiles(model)[name]
      use = used_by(model, name)
      return say("Used by the railing type #{use.first}, so it was not deleted.") if use.any?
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
        g.entities.add_face(pr['pts'].map { |x, y| Builder.pt([x, 0, y]) })
        (pr['holes'] || []).each { |h| (f = g.entities.add_face(h.map { |x, y| Builder.pt([x, 0, y]) })) && f.erase! }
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

  end
end
