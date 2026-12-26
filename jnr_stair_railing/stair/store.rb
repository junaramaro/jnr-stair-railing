require 'json'

module JNRStair
  DICT = 'JNR_Stair'.freeze unless const_defined?(:DICT, false)
  MM = 1 / 25.4 unless const_defined?(:MM, false)

  # Types live in the model; each stair keeps its own settings on its group.
  module Store
    module_function

    def types(model)
      raw = model.get_attribute(DICT, 'types')
      return @types.dup if @types && @raw == raw # parsed once, not on every mouse move
      h = raw ? JSON.parse(raw) : Kernel::STARTERS
      h = Kernel::STARTERS if !h.is_a?(Hash) || h.empty?
      @raw = raw
      @types = h.each_with_object({}) { |(k, v), o| o[k] = Kernel.clean_type(v).freeze }
      @types.dup
    rescue JSON::ParserError
      Kernel::STARTERS.each_with_object({}) { |(k, v), o| o[k] = Kernel.clean_type(v) }
    end

    def save_types(model, h)
      model.set_attribute(DICT, 'types', JSON.generate(h))
    end

    def profiles(model)
      raw = model.get_attribute(DICT, 'profiles')
      return Profile.starters.dup if raw.nil?
      return @profiles.dup if @profiles && @praw == raw
      h = JSON.parse(raw).each_with_object(Profile.starters.dup) { |(k, v), o| o[k] = Profile.clean(v) rescue nil }.compact
      @praw = raw
      @profiles = h
      h.dup
    rescue JSON::ParserError
      Profile.starters.dup
    end

    def save_profiles(model, h)
      model.set_attribute(DICT, 'profiles', JSON.generate(h))
    end

    # Where a type names a profile, and where a stair keeps its own copy of it.
    SHAPES = { 'np' => 'profile_copy', 'ge_np' => 'edge_copy', 'sup_np' => 'support_copy' }.freeze unless const_defined?(:SHAPES, false)

    # The nosing or ground edge profile for a type. A pasted stair brings its own copy.
    def shape(model, type, key, group = nil)
      return nil if type[key].empty?
      profiles(model)[type[key]] || (group && (raw = group.get_attribute(DICT, SHAPES[key])) && Profile.clean(JSON.parse(raw)))
    rescue StandardError
      nil
    end

    def nosing(model, type, group = nil) shape(model, type, 'np', group) end

    def stair?(e)
      e.is_a?(Sketchup::Group) && e.valid? && !e.get_attribute(DICT, 'spec').nil?
    end

    def spec(group)
      JSON.parse(group.get_attribute(DICT, 'spec'))
    end

    # The type a stair uses. A pasted stair may bring a type this model lacks.
    def type_of(model, group, spec)
      types(model)[spec['type']] || Kernel.clean_type(JSON.parse(group.get_attribute(DICT, 'type_copy') || '{}'))
    end

    def groups(model) model.definitions.flat_map { |d| d.group? ? d.instances.to_a : [] } end

    def stairs(model)
      groups(model).select { |g| stair?(g) }
    end

    def selected(model)
      list = model.selection.to_a
      return list.first if list.length == 1 && stair?(list.first)
      (model.active_path || []).reverse.find { |e| stair?(e) }
    end

    # Levels from the JNRAMRSU BIM panel, when this model has them: [[name, mm], ...]
    def levels(model)
      raw = model.get_attribute('SweepcraftBIM', 'project')
      return [] unless raw
      JSON.parse(raw)['levels'].map { |l| [l['name'].to_s, l['elev'].to_f] }.sort_by(&:last)
    rescue StandardError
      []
    end

    def next_mark(model, code = 'ST')
      used = stairs(model).map { |g| g.name[/\A#{code}-(\d+)/, 1].to_i }
      format("#{code}-%02d", (used.max || 0) + 1)
    end
  end
end
