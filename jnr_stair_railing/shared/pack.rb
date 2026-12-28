module JNRStairRailing
  # A stair and its railings as one component. Inside they stay what they are, so they can still be changed.
  module Pack
    module_function

    # Everything that belongs to what is selected: the stair, its other storeys, and the railings on them.
    def together(model, list)
      stairs = list.select { |e| JNRStair::Store.stair?(e) }
      stairs += list.select { |e| JNRRailing::Store.railing?(e) }.map { |r| JNRRailing::Store.host(model, r, JNRRailing::Store.spec(r)) if JNRRailing::Store.spec(r)['source']['kind'] == 'stair' }.compact
      stairs = stairs.uniq.flat_map { |s| JNRStair::Storeys.stack(model, s) }.uniq
      rails = JNRRailing::Store.railings(model).select { |r| (s = JNRRailing::Store.spec(r))['source']['kind'] == 'stair' && stairs.include?(JNRRailing::Store.host(model, r, s)) }
      (list.select { |e| ours?(e) } + stairs + rails).uniq
    end

    def ours?(e) JNRStair::Store.stair?(e) || JNRRailing::Store.railing?(e) || JNRStair::SlabBuild.edge?(e) end

    def make(model)
      list = together(model, model.selection.to_a)
      return Window.say('Select a stair, ramp or railing first.') if list.empty?
      home = model.active_entities
      return Window.say('They are not all in the group that is open now. Close it, or open the one they are in, and try again.') unless list.all? { |e| e.parent == (home.respond_to?(:parent) ? home.parent : model) }
      first = list.find { |e| JNRStair::Store.stair?(e) } || list[0]
      c = JNRStair::Builder.operation(model, 'Make one component') do
        locked = list.select(&:locked?)
        locked.each { |e| e.locked = false }
        g = JNRStairRailing.wrap(home, list)
        c = g.to_component
        c.definition.name = model.definitions.unique_name(first.name)
        c.name = first.name
        locked.each { |e| e.locked = true if e.valid? }
        c
      end
      return unless c
      model.selection.clear
      model.selection.add(c)
      Window.say("#{first.name} is one component now. To change it, double-click it, and then double-click the stair inside.")
      c
    end

    # What of ours is inside a component or group that was clicked.
    def inside(e)
      return [] unless e.respond_to?(:definition) && !ours?(e)
      e.definition.entities.to_a.select { |x| ours?(x) }
    end
  end
end
