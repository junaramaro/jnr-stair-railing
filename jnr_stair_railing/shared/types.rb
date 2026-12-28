module JNRStairRailing
  # Making, naming, choosing and deleting types. The same for stairs and railings, so that both pages
  # behave alike. Used by both Panels, which say what they work on in KIND:
  #   word, all (their objects in a model), draft (the settings of the next one)
  module Types
    # Every type one can choose, for the pictures: [[heading, [[name, type], ...], whether it has to be added first], ...]
    def gallery(model)
      return unless @gallery
      mine = store.types(model)
      lib = library_types.reject { |k, _| mine.key?(k) }
      ready = kernel::STARTERS.reject { |k, _| mine.key?(k) || lib.key?(k) }
      [['In this model', mine, false], ['My library', lib, true], ['Ready-made', ready, true]].map do |head, list, add|
        [head, list.map { |k, v| [k, *pictured(model, kernel.clean_type(v))] }, add]
      end
    end

    # A page can add what its pictures need.
    def pictured(_model, t) [slim(t)] end
    def slim(t) t.reject { |k, _| k == 'shapes' || k =~ /_data\z/ } end

    def library_types
      side::Library.read('types').select { |_, v| v.is_a?(Hash) }
    end

    def kernel() side::Kernel end
    def gallery=(on) @gallery = on ? true : false end

    # What the type buttons work on: the one shown, or all that are selected together.
    def picks(model)
      g = target(model)
      return [g] if g
      list = model.selection.to_a.select { |e| store.public_send("#{self::KIND[:word]}?", e) }
      list.length > 1 ? list : []
    end

    # The type shown on the page. Several selected ones of different types show none of them as theirs.
    def current(model)
      names = picks(model).map { |g| store.spec(g)['type'] }.uniq
      names.length == 1 ? names[0] : side.draft(model)['type']
    end

    def mixed?(model) picks(model).map { |g| store.spec(g)['type'] }.uniq.length > 1 end

    # The current type as it is, also when a pasted stair or railing brought it and the model has no such type.
    def current_type(model)
      g = picks(model)[0]
      g ? store.type_of(model, g, store.spec(g)) : store.types(model)[current(model)]
    end

    # Capital letters alone do not make another name.
    def taken?(types, name) types.keys.any? { |k| k.casecmp(name).zero? } end

    def tidy_name(text) text.to_s.gsub(/\s+/, ' ').strip[0, 80].strip end

    # A free name with a number behind it. Copies of copies do not pile up endings.
    def next_name(types, from)
      base = tidy_name(from)
      base = base.sub(/ (\(\d+\)|copy|\((ST|RP|RL)-\d+\))\z/i, '') while base =~ / (\(\d+\)|copy|\((ST|RP|RL)-\d+\))\z/i
      base = "#{self::KIND[:word].capitalize} type" if base.empty?
      i = 2
      i += 1 while taken?(types, "#{base} (#{i})")
      "#{base} (#{i})"
    end

    # A copy of the current type. What is selected uses the copy from then on, or else the next one drawn.
    # wish: a name the user typed, or empty.
    def new_type(model, wish = '')
      return say('These have different types. Give them one type first, or select one of them.') if mixed?(model)
      old = current(model)
      types = store.types(model)
      wish = tidy_name(wish)
      return say("There is already a type called #{wish}. Type another name.") if !wish.empty? && taken?(types, wish)
      name = wish.empty? ? next_name(types, old) : wish
      list = picks(model)
      leave(model) unless list.empty?
      copy = JSON.parse(JSON.generate(current_type(model)))
      done = operation(model, "New #{self::KIND[:word]} type") do
        store.save_types(model, types.merge(name => copy))
        # It is the same type under another name, so nothing has to be drawn again.
        list.each { |g| give(g, name) }
        true
      end
      return unless done
      side.draft(model)['type'] = name if list.empty?
      @name_next = true
      rest = store.public_send(self::KIND[:all], model).count { |g| store.spec(g)['type'] == old }
      who = list.empty? ? "The next #{self::KIND[:word]} uses it." : "#{named(list)} #{list.length > 1 ? 'use' : 'uses'} it now."
      say("New type: #{name}. #{who}#{" #{rest} other#{'s' if rest > 1} still #{rest > 1 ? 'use' : 'uses'} #{old}." if rest > 0}")
    end

    def give(g, name) g.set_attribute(self::KIND[:dict], 'spec', JSON.generate(store.spec(g).merge('type' => name))) end

    def named(list) list.length > 2 ? "#{list.length} #{self::KIND[:word]}s" : list.map { |g| g.name.empty? ? "This #{self::KIND[:word]}" : g.name }.join(' and ') end

    # meant: the type the name was typed for, when something else was selected meanwhile.
    def rename_type(model, wish, meant = nil)
      return say('These have different types. Select one of them to rename its type.') if mixed?(model)
      types = store.types(model)
      old = types.key?(meant) ? meant : current(model)
      name = tidy_name(wish)
      return say('A type needs a name.') if name.empty?
      return if name == old
      return say("There is already a type called #{name}. Type another name.") if taken?(types.reject { |k, _| k == old }, name)
      # A type that came along with a pasted one is taken into the model on the way.
      types[old] = current_type(model) unless types.key?(old)
      done = operation(model, "Rename #{self::KIND[:word]} type") do
        store.save_types(model, types.map { |k, v| [k == old ? name : k, v] }.to_h)
        store.public_send(self::KIND[:all], model).each { |g| give(g, name) if store.spec(g)['type'] == old }
        true
      end
      return unless done
      d = side.draft(model)
      d['type'] = name if d['type'] == old || d['past'].last == old
      say("Renamed to #{name}.")
    end

    def delete_type(model)
      types = store.types(model)
      name = current(model)
      used = store.public_send(self::KIND[:all], model).count { |g| store.spec(g)['type'] == name }
      if used > 0 then say('This type is in use, so it was not deleted.')
      elsif types.length < 2 then say("A model needs at least one #{self::KIND[:word]} type.")
      elsif operation(model, "Delete #{self::KIND[:word]} type") { store.save_types(model, types.reject { |k, _| k == name }) || true }
        say("Deleted #{name}. The next #{self::KIND[:word]} uses #{side.draft(model)['type']}.")
      end
    end

    def use_type(model, name)
      return unless store.types(model).key?(name)
      list = picks(model)
      return side.draft(model).merge!('type' => name).delete('last') if list.empty?
      return edit(model, list[0], "Change #{self::KIND[:word]} type") { |s| s.merge('type' => name) } if list.length == 1
      leave(model)
      return unless may_redraw?(list)
      type = store.types(model)[name]
      done = operation(model, "Change #{self::KIND[:word]} type") do
        builder.build_all(list.map { |g| [g, store.spec(g).merge('type' => name), type] })
        true
      end
      say("#{list.length} #{self::KIND[:word]}s use #{name} now. Ctrl+Z in SketchUp undoes it.") if done
    end

    def may_redraw?(_list) true end

    def name_next!() @name_next = true end

    # Asked for once after a new type was made, so that its name can be typed right away.
    def take_name_next
      x = @name_next
      @name_next = false
      x ? true : false
    end

    # The type of the next one drawn. After an undo or a deletion it goes back to the one before.
    def self.keep(draft, types)
      past = (draft['past'] ||= [])
      past.pop until past.empty? || types.key?(past.last)
      draft['type'] = past.last || types.keys.first unless types.key?(draft['type'])
      past.delete(draft['type'])
      past << draft['type']
      past.shift if past.length > 20
      draft
    end
  end
end
