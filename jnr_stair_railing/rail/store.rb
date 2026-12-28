require 'json'

module JNRRailing
  DICT = 'JNR_Railing'.freeze unless const_defined?(:DICT, false)
  STAIR = 'JNR_Stair'.freeze unless const_defined?(:STAIR, false) # read only, except the shared profiles
  MM = 1 / 25.4 unless const_defined?(:MM, false)

  module Store
    module_function

    def types(model)
      raw = model.get_attribute(DICT, 'types')
      return @types.dup if @types && @raw == raw
      h = raw ? JSON.parse(raw) : Kernel::STARTERS
      h = Kernel::STARTERS if !h.is_a?(Hash) || h.empty?
      @raw = raw
      @types = h.map { |k, v| [k, Kernel.clean_type(v)] }.to_h
      @types.dup
    rescue JSON::ParserError
      Kernel::STARTERS.map { |k, v| [k, Kernel.clean_type(v)] }.to_h
    end

    # Each type carries a copy of the profiles it uses, so it still works in
    # another model, or after a profile was deleted.
    def save_types(model, h)
      prs = profiles(model)
      h = h.map do |k, t|
        own = t['shapes'] || {}
        [k, t.merge('shapes' => shape_names(t).map { |n| [n, prs[n] || own[n]] }.reject { |_, v| v.nil? }.to_h)]
      end.to_h
      model.set_attribute(DICT, 'types', JSON.generate(h))
    end

    def shape_names(t)
      (t['rails'].map { |r| r['shape'] } + t['bal']['parts'].map { |p| p['shape'] } + [t['post']['shape'], t['post']['mid_shape']]).compact.reject(&:empty?).uniq
    end

    # Profiles made in the model with either plugin, plus the built-in ones.
    def profiles(model)
      raw = model.get_attribute(STAIR, 'profiles')
      return @prs.dup if @prs && @praw == raw
      mine = raw ? JSON.parse(raw) : {}
      out = Profile.starters.dup
      mine.each { |k, v| begin; out[k] = Profile.clean(v); rescue StandardError; next; end }
      @praw = raw
      @prs = out
      out.dup
    rescue JSON::ParserError
      Profile.starters.dup
    end

    def save_profiles(model, h)
      model.set_attribute(STAIR, 'profiles', JSON.generate(h))
    end

    def shape(model, type, name)
      return nil if name.nil? || name.empty?
      s = profiles(model)[name] || (type['shapes'] || {})[name]
      s && Profile.clean(s)
    end

    def railing?(e)
      e.is_a?(Sketchup::Group) && e.valid? && !e.get_attribute(DICT, 'spec').nil?
    end

    def stair?(e)
      e.is_a?(Sketchup::Group) && e.valid? && !e.get_attribute(STAIR, 'host').nil?
    end

    def spec(g) JSON.parse(g.get_attribute(DICT, 'spec')) end

    def type_of(model, g, spec)
      types(model)[spec['type']] || Kernel.clean_type(JSON.parse(g.get_attribute(DICT, 'type_copy') || '{}'))
    end

    def groups(model)
      model.definitions.flat_map { |d| d.group? ? d.instances.to_a : [] }
    end

    def railings(model) groups(model).select { |g| railing?(g) } end

    def selected(model)
      list = model.selection.to_a
      return list.first if list.length == 1 && railing?(list.first)
      (model.active_path || []).reverse.find { |e| railing?(e) }
    end

    # The stair a railing belongs to. It remembers its stair, wherever either one is moved.
    # A copy has a new id of its own, so it takes the stair standing at the same spot.
    def host(model, g, spec)
      id = spec['source']['stair']
      e = id && model.respond_to?(:find_entity_by_persistent_id) ? model.find_entity_by_persistent_id(id.to_i) : nil
      return e if stair?(e) && spec['source']['self'] == g.persistent_id.to_s
      at = g.transformation.origin
      near = groups(model).select { |s| stair?(s) && s.transformation.origin.distance(at) < 0.05 }
      return near.first if near.length == 1
      near.find { |s| s == e } || (stair?(e) ? e : near.first)
    end

    # By its name, or by the name it had when a type first used it, as the user may rename a component.
    def component(model, name)
      return nil if name.to_s.empty?
      model.definitions[name] || model.definitions.find { |d| known_as(d).include?(name) }
    end

    def known_as(d) d.get_attribute(DICT, 'known_as').to_s.split("\n") end

    def know(d, name) known_as(d).include?(name) || d.set_attribute(DICT, 'known_as', (known_as(d) + [name]).join("\n")) end

    # The components of the user's own in a type.
    def comp_names(t)
      (t['bal']['parts'].map { |p| p['comp'] } + [t['fill']['kind'] == 'comp' ? t['fill']['comp'] : nil, t['post']['comp'], t['post']['mid_comp']]).compact.reject(&:empty?).uniq
    end

    # Those that are no longer in the model, as after Purge unused.
    def lost(model, type) comp_names(type).reject { |n| component(model, n) } end

    # The component of the user's own that the posts are, when it is in the model.
    def post_part(model, type, mid = false) component(model, type['post'][mid ? 'mid_comp' : 'comp']) end

    # The type as it is built: posts that are a component are a box of that size for everything that is worked out.
    POST = '(post component)'.freeze unless const_defined?(:POST, false)
    MID = '(post in between component)'.freeze unless const_defined?(:MID, false)

    def drawn(model, type)
      own = {}
      own['shape'] = POST if post_part(model, type)
      own['mid_shape'] = MID if post_part(model, type, true)
      own.empty? ? type : type.merge('post' => type['post'].merge(own))
    end

    # Width and height of every part, for spacing and rail heights.
    def sizes(model, type)
      h = shape_names(type).map { |n| (p = shape(model, type, n)) && [n, Profile.size(p) + [Profile.placed(p, 'tc', 0, 0)[0]]] }.compact.to_h
      (type['bal']['parts'].map { |p| p['comp'] } + [type['fill']['comp']]).compact.each do |n|
        d = component(model, n)
        h[n] = [d.bounds.width.to_f / MM, d.bounds.height.to_f / MM] if d
      end
      { POST => false, MID => true }.each do |n, mid|
        next unless (d = post_part(model, type, mid))
        w, l = d.bounds.height.to_f / MM, d.bounds.width.to_f / MM
        h[n] = [w, l, [[-w / 2, -l], [w / 2, -l], [w / 2, 0.0], [-w / 2, 0.0]]]
      end
      h
    end
  end
end
