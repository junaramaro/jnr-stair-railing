module JNRStair
  # The same stair on several storeys, with its railings. Each storey starts where the one below ends. They stay
  # alike: what is changed on one is changed on all, in the same undo step.
  # A storey can have a height of its own: that is not taken over from the others, and not passed on to them.
  # On every one of them: 'storey' => { 'id', 'level', 'self', 'at' (its place when they were last alike), 'sig', 'own' }.
  module Storeys
    KEY = 'storey'.freeze
    MOST = 60

    module_function

    def of(g) raw = g.get_attribute(DICT, KEY); raw && JSON.parse(raw) end

    # Every storey of a stair, the lowest first. Only itself when it has no others.
    def stack(model, g)
      own = Store.stair?(g) && of(g)
      return [g] unless own
      list = Store.stairs(model).select { |s| s.parent == g.parent && (o = of(s)) && o['id'] == own['id'] }
      list.sort_by { |s| of(s)['level'] }
    end

    def home(g) g.parent.respond_to?(:entityID) ? g.parent.entityID : 0 end

    def state(model, g)
      return unless g && Store.spec(g)['complete']
      list = stack(model, g)
      { 'n' => list.length, 'here' => list.index(g) + 1, 'most' => MOST, 'own' => own?(g), 'height' => Store.spec(g)['height'].round(1) }
    end

    def rails(model, g)
      JNRRailing::Store.railings(model).select { |r| (s = JNRRailing::Store.spec(r))['source']['kind'] == 'stair' && r.parent == g.parent && JNRRailing::Store.host(model, r, s) == g }
    end

    # Everything that has to be alike.
    def sig(model, g)
      bare = lambda { |r| s = JNRRailing::Store.spec(r); s.merge('source' => s['source'].reject { |k, _| %w[stair self copy].include?(k) }) }
      text = JSON.generate([Store.spec(g), g.get_attribute(DICT, 'type_copy'), rails(model, g).map { |r| JSON.generate([bare[r], r.get_attribute(JNRRailing::DICT, 'type_copy')]) }.sort])
      text.each_byte.inject(5381) { |h, b| (h * 33 + b) & 0xffffffffffff }.to_s
    end

    # The same without what a height of its own changes: the number of steps in each run.
    def bare_sig(model, g)
      s = Store.spec(g)
      JSON.generate([s.reject { |k, _| %w[height steps runs shape].include?(k) }, s['runs'].map { |r| r.reject { |k, _| k == 'n' } }, g.get_attribute(DICT, 'type_copy'),
                     rails(model, g).map { |r| x = JNRRailing::Store.spec(r); JSON.generate([x.merge('source' => x['source'].reject { |k, _| %w[stair self copy].include?(k) }), r.get_attribute(JNRRailing::DICT, 'type_copy')]) }.sort])
    end

    def at(g)
      t = g.transformation
      o = t.origin
      [o.x, o.y, o.z].map { |v| (v.to_f / MM).round(1) } + [t.xaxis.x, t.xaxis.y].map { |v| v.to_f.round(4) }
    end

    def own?(g) (of(g) || {})['own'] == true end

    # late: its railings are made again after this. What that changes is no change by the user.
    def note(model, g, id, level, own = own?(g), late = false)
      g.set_attribute(DICT, KEY, JSON.generate('id' => id, 'level' => level, 'own' => own, 'late' => late, 'self' => g.persistent_id, 'at' => at(g), 'sig' => sig(model, g)))
    end

    # As many storeys as asked, counted from the lowest one.
    def set(model, g, n)
      n = [[n.to_i, 1].max, MOST].min
      list = stack(model, g)
      return if n == list.length
      raise 'Finish this stair first. Then it can go on for more storeys.' unless Store.spec(g)['complete']
      Panel.leave(model)
      first = list[0]
      done = Builder.operation(model, n > list.length ? 'Add storeys' : 'Remove storeys') do
        own = of(first)
        id = own ? own['id'] : first.persistent_id.to_s
        low = own ? own['level'] : 0
        list.drop(n).each { |s| remove(model, s) }
        list = list.first(n)
        top = of(list[-1])
        level = top ? top['level'] : low
        like = list.find { |s| !own?(s) } || first
        while list.length < n
          level += 1
          list << copy(model, like, (list[-1].transformation.origin.z.to_f - like.transformation.origin.z.to_f) / MM + Store.spec(list[-1])['height'])
          note(model, list[-1], id, level, false)
        end
        if n == 1 then first.delete_attribute(DICT, KEY)
        else list.each_with_index { |s, i| o = of(s); note(model, s, id, o ? o['level'] : low + i) }
        end
        true
      end
      return unless done
      unless model.selection.to_a.any? { |e| e.valid? && Store.stair?(e) }
        model.selection.clear
        model.selection.add(first)
      end
      Panel.say(n == 1 ? 'One storey again.' : "#{n} storeys. What you change on one changes on all of them.")
    end

    def lift(g, up) Geom::Transformation.new([0, 0, up * MM]) * Builder.frame_of(g) end

    # The same stair so much higher, with its railings.
    def copy(model, first, up)
      s = again(first, lift(first, up))
      s.name = Store.next_mark(model, first.name[/\A(ST|RP)/] || 'ST')
      copy_rails(model, first, s)
      s
    end

    # Another one of a group, sharing its geometry, with the same records.
    def again(g, tr)
      new = g.parent.entities.add_instance(g.definition, tr)
      raise 'SketchUp could not copy the stair. Save your model, restart SketchUp and try again.' unless new.is_a?(Sketchup::Group)
      new.layer = g.layer
      new.material = g.material
      (g.attribute_dictionaries || []).each { |d| d.each_pair { |k, v| new.set_attribute(d.name, k, v) } }
      new.delete_attribute(DICT, KEY)
      new
    end

    # late: the stair is not the same, so the railings have to be made again.
    def copy_rails(model, from, to, late = false)
      dict = JNRRailing::DICT
      rails(model, from).each do |r|
        new = again(r, JNRRailing::Builder.upright(to.transformation))
        spec = JNRRailing::Store.spec(r)
        new.set_attribute(dict, 'spec', JSON.generate(spec.merge('source' => spec['source'].merge('stair' => to.persistent_id.to_s, 'self' => new.persistent_id.to_s))))
        new.set_attribute(dict, 'seen', !late && r.get_attribute(dict, 'seen') == JNRRailing::Builder.stamp(from) ? JNRRailing::Builder.stamp(to) : '')
        used = JNRRailing::Store.railings(model).map { |x| x.name[/\ARL-(\d+)/, 1].to_i }.max || 0
        new.name = format('RL-%02d', used + 1)
      end
    end

    def remove(model, g)
      (rails(model, g) + [g]).each do |e|
        e.locked = false if e.locked?
        e.erase!
      end
    end

    # Whether this one has a height of its own.
    def own_height(model, g, on)
      return unless of(g) && own?(g) != on
      other = (stack(model, g) - [g]).find { |s| !own?(s) }
      return Panel.say('At least one storey has the height of the others.') if on && other.nil?
      done = Builder.operation(model, 'Storey height') do
        note(model, g, of(g)['id'], of(g)['level'], on)
        # Back with the others: their height again. What is above it follows.
        Builder.build(g, s = Store.spec(g).merge('height' => Store.spec(other)['height']), Store.type_of(model, g, s)) unless on || other.nil?
        true
      end
      Panel.say(on ? "#{g.name} has its own height now. Change its Top, and the storeys above move along." : "#{g.name} is as high as the others again.") if done
    end

    # This one goes its own way from now on.
    def free(model, g)
      return unless of(g)
      rest = stack(model, g) - [g]
      done = Builder.operation(model, 'Separate storey') do
        g.delete_attribute(DICT, KEY)
        rest[0].delete_attribute(DICT, KEY) if rest.length == 1
        true
      end
      Panel.say("#{g.name} is on its own now. The other storeys no longer change with it.") if done
    end

    # Runs shortly after every change, joined to it: makes all storeys like the one that was changed.
    def follow(model)
      return if @busy
      begin
        @busy = true
        catch_up(model)
      ensure
        @busy = false
      end
    end

    def catch_up(model)
      return if model.active_path || Store.stairs(model).none? { |g| of(g) }
      JNRRailing.follow(model) # the railings of the changed one come first
      list = Store.stairs(model).select { |g| of(g) }
      copies(model, list)
      list.select { |g| g.valid? && of(g) }.group_by { |g| [home(g), of(g)['id']] }.each_value do |same|
        same = same.sort_by { |g| of(g)['level'] }
        now = same.map { |g| [g, of(g), sig(model, g), at(g)] }
        if same.length < 2
          Builder.operation(model, 'Storeys', true) { same[0].delete_attribute(DICT, KEY); true }
          next
        end
        fresh = now.select { |_, o, _, _| o['late'] }
        if fresh.any?
          Builder.operation(model, 'Storeys', true) { fresh.each { |g, o, _, _| note(model, g, o['id'], o['level'], o['own'] == true) }; true }
          now = same.map { |g| [g, of(g), sig(model, g), at(g)] }
        end
        late = now.select { |_, o, s, a| o['sig'] != s || o['at'] != a }
        next if late.empty?
        # Everything changed in the same way, as when all were moved together or a type was changed.
        alike = same.none? { |g| own?(g) } && now.map { |x| x[2] }.uniq.length == 1 && now.all? { |g, o, _, a| a.zip(place(now[0], o['level'], Store.spec(g)['height'])).all? { |p, q| (p - q).abs < 0.15 } }
        lead = late.min_by { |_, o, s, _| [o['sig'] == s ? 1 : 0, o['level']] }
        Builder.operation(model, 'Update storeys', true) do
          alike ? same.each { |g| note(model, g, of(g)['id'], of(g)['level']) } : spread(model, lead, now)
          true
        end
      end
    end

    def place(from, level, rise)
      _, o, _, a = from
      [a[0], a[1], (a[2] + (level - o['level']) * rise).round(1), a[3], a[4]]
    end

    # Puts the others in line with the one that was changed.
    def spread(model, lead, now)
      g, o, sig, = lead
      high = Store.spec(g)['height']
      # The height the others share: that of the changed one, unless it has its own.
      other = now.map(&:first).find { |s| s != g && !own?(s) }
      usual = own?(g) && other ? Store.spec(other)['height'] : high
      tall = now.map { |s, own, _, _| [own['level'], s == g ? high : own['own'] ? Store.spec(s)['height'] : usual] }.to_h
      up = lambda { |level| a, b = [level, o['level']].minmax; (a...b).map { |k| tall[k] || usual }.inject(0.0, :+) * (level < o['level'] ? -1 : 1) }
      out = [[g, o['level'], o['own'] == true]]
      now.each do |s, own, theirs, _|
        next if s == g
        other_height = false
        tr = lift(g, up[own['level']])
        mine = tall[own['level']]
        # Its own height moves with nothing else to do, when only heights and places changed.
        if theirs == sig || (own['own'] || o['own']) && bare_sig(model, s) == bare_sig(model, g) && (Store.spec(s)['height'] - mine).abs < 0.01 then s.transformation = tr
          rails(model, s).each { |r| JNRRailing::Builder.shift(model, r) }
        else
          name, notes, picked = s.name, JNRStairRailing::Notes.of(s), model.selection.to_a.include?(s)
          locked = s.locked?
          remove(model, s)
          s = again(g, tr)
          s.name = name
          JNRStairRailing::Notes::KEYS.each { |k, n| notes[k].empty? ? s.delete_attribute(JNRStairRailing::Notes::DICT, n) : s.set_attribute(JNRStairRailing::Notes::DICT, n, notes[k]) }
          other_height = (mine - high).abs > 0.01
          begin
            Builder.build(s, Store.spec(s).merge('height' => mine), Store.type_of(model, s, Store.spec(s))) if other_height
          rescue RuntimeError => e
            other_height = false
            own = own.merge('own' => false)
            tall[own['level']] = high
            Panel.say("#{name} is as high as the others now, because its own height is not possible: #{e.message}")
          end
          copy_rails(model, g, s, other_height)
          s.locked = true if locked
          model.selection.add(s) if picked
        end
        out << [s, own['level'], own['own'] == true, other_height]
      end
      out.each { |s, level, own, late| note(model, s, o['id'], level, own, late) }
      Panel.refresh
    end

    # A copy the user made. A whole set stays a set of its own, and a single one stands on its own.
    def copies(model, list)
      twins = list.group_by { |g| [home(g), of(g)['id'], of(g)['level']] }.values.select { |l| l.length > 1 }
      return if twins.empty?
      new = twins.flat_map { |l| keep = l.find { |g| of(g)['self'] == g.persistent_id } || l[0]; l - [keep] }
      Builder.operation(model, 'Storeys', true) do
        new.group_by { |g| [of(g)['id'], at(g)[0, 2]] }.each_value do |set|
          if set.length < 2 then set[0].delete_attribute(DICT, KEY)
          else set.each { |g| note(model, g, set[0].persistent_id.to_s, of(g)['level']) }
          end
        end
        true
      end
    end
  end
end
