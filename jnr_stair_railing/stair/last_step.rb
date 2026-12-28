module JNRStair
  # The step at the height of the upper floor, for the user: switched on or off for one stair, with its own
  # thickness and length, and a click on a floor to copy how thick that is. The maths is in Kernel.tail.
  # In a stair's record: 'last' => { 'on' => true or false, 't' => mm, 'len' => mm }.
  module LastStep
    LEVEL = 0.9 # a face that looks up or down at least this much is the top or underside of a floor

    module_function

    # What the panel shows, or nil where it means nothing.
    def state(model, g, spec, type)
      return if Kernel.ramp?(type)
      on = Kernel.last?(spec, type)
      tail = Kernel.tail(spec.merge('last' => (spec['last'] || {}).merge('on' => true)), type)
      own = spec['last'] || {}
      { 'on' => on, 't' => tail['t'].round(1), 'len' => tail['len'].round(1), 'own_t' => own['t'].to_f > 0, 'own_len' => own['len'].to_f > 0, 'thick' => !Kernel.built?(type), 'sizes' => spec['shape'].nil?,
        'hit' => on && g && @hit && @hit[0] == g.persistent_id ? @hit[1] : nil }
    end

    # key: 'last' for the switch, 'last_t' or 'last_len' for a size. Nil goes back to the usual size.
    def set(model, g, key, value)
      spec = g ? Store.spec(g) : { 'last' => JNRStair.draft(model)['last'] }
      type = g ? Store.type_of(model, g, spec) : Store.types(model)[JNRStair.draft(model)['type']]
      return if Kernel.ramp?(type)
      own = spec['last'] || { 'on' => Kernel.last?(spec, type) }
      if key == 'last' then own = own.merge('on' => value ? true : false)
      else
        k = key.sub('last_', '')
        num = Float(value) rescue nil
        own = num ? own.merge(k => [[num, Kernel::LAST[key][0]].max, Kernel::LAST[key][1]].min.to_f) : own.reject { |x, _| x == k }
      end
      return if own == spec['last']
      return JNRStair.draft(model)['last'] = own unless g
      @hit = nil
      Panel.edit(model, g, 'Last step') { |s| s.merge('last' => own) } || return
      look(model, g)
    end

    # The same for a step at the lower floor. Off unless asked for.
    def first_state(g, spec, type)
      return if Kernel.ramp?(type)
      own = spec['first'] || {}
      head = Kernel.head(spec.merge('first' => own.merge('on' => true)), type)
      { 'on' => own['on'] == true, 't' => head['t'].round(1), 'len' => head['len'].round(1), 'own_t' => own['t'].to_f > 0, 'own_len' => own['len'].to_f > 0, 'thick' => !Kernel.built?(type) }
    end

    def set_first(model, g, key, value)
      spec = g ? Store.spec(g) : { 'first' => JNRStair.draft(model)['first'] }
      own = spec['first'] || {}
      if key == 'first' then own = own.merge('on' => value ? true : false)
      else
        k = key.sub('first_', '')
        num = Float(value) rescue nil
        own = num ? own.merge(k => [[num, Kernel::FIRST[key][0]].max, Kernel::FIRST[key][1]].min.to_f) : own.reject { |x, _| x == k }
      end
      return if own == spec['first']
      g ? Panel.edit(model, g, 'First step') { |s| s.merge('first' => own) } : JNRStair.draft(model)['first'] = own
    end

    # Notices when the step is made where a floor already is. Two at one place would flicker and count double.
    def look(model, g)
      name = nil
      Builder.operation(model, 'Last step', true) { name = floor_in(model, g); true } if model.respond_to?(:raytest) && model.active_path.nil?
      @hit = name && [g.persistent_id, name]
      Panel.say("The last step is in the same place as #{name}. Switch it off if the floor should be the last step.") if name
    end

    # What is already there, by name, or nil. Looks up from the middle of the step, with the stair out of sight.
    def floor_in(model, g)
      spec = Store.spec(g)
      type = Store.type_of(model, g, spec)
      lay = Kernel.layout(Kernel.rebalance(spec, type), type)
      l = lay['last']
      tr = l && JNRRailing::Ground.world(model, g)
      return unless tr
      q = lay['runs'].last
      mine = [g] + JNRRailing::Store.railings(model).select { |r| JNRRailing::Store.host(model, r, JNRRailing::Store.spec(r)) == g }
      mine = mine.reject(&:hidden?)
      up = Geom::Vector3d.new(0, 0, 1)
      mine.each { |x| x.hidden = true }
      found = [[0.25, -0.3], [0.25, 0.3], [0.5, 0.0], [0.75, -0.3], [0.75, 0.3]].map do |u, v|
        p = Kernel.add(Kernel.add(q['e'], q['d'], l['depth'] * u), Kernel.left(q['d']), q['w'] * v)
        from = Builder.pt(p[0], p[1], l['z'] - l['t'] / 2).transform(tr)
        hit = model.raytest([from, up], true)
        next unless hit && from.distance(hit[0]) <= (l['t'] / 2 + 30) * MM && hit[1].last.is_a?(Sketchup::Face)
        next unless normal(hit[1])[2].abs > LEVEL
        named(hit[1])
      end.compact
      found.length > 1 ? found[0] : nil
    ensure
      (mine || []).each { |x| x.hidden = false if x.valid? }
    end

    def named(path)
      e = path.reverse.find { |x| !x.is_a?(Sketchup::Face) }
      n = e && (e.name.to_s.empty? && e.respond_to?(:definition) ? e.definition.name.to_s : e.name.to_s)
      n.nil? || n.empty? || n =~ /\AGroup#?\d*\z/ ? 'a floor that is already there' : n
    end

    # The way the face at the end of a pick looks, in the model.
    def normal(path)
      where = path[0..-2].inject(Geom::Transformation.new) { |a, x| a * x.transformation }
      JNRRailing::Ends.normal(path.last, where).to_a.map(&:to_f)
    end

    # How thick the floor under a click is, in mm. ray: from the eye to the click. Its top, its underside and its
    # edge all work. Raises in plain words when it can not be told.
    def thickness(model, ray)
      hit = model.raytest(ray, true)
      raise 'There is nothing there. Click the floor.' unless hit && hit[1].last.is_a?(Sketchup::Face)
      raise 'That is a stair or railing. Click the floor.' if hit[1].any? { |e| Store.stair?(e) || JNRRailing::Store.railing?(e) }
      z = normal(hit[1])[2].abs
      if z > LEVEL
        way = Geom::Vector3d.new(0, 0, ray[1].z < 0 ? -1 : 1)
        from = hit[0].offset(way, 1 * MM)
        far = nil
        8.times do
          far = model.raytest([from, way], true)
          break if far.nil? || (far[1].last.is_a?(Sketchup::Face) && normal(far[1])[2].abs > LEVEL)
          from = far[0].offset(way, 0.1 * MM)
          far = nil
        end
        raise 'That is one flat face without a thickness. Type the thickness instead.' if far.nil?
        t = hit[0].distance(far[0]).to_f / MM
      elsif z < 0.1
        where = hit[1][0..-2].inject(Geom::Transformation.new) { |a, x| a * x.transformation }
        lo, hi = hit[1].last.outer_loop.vertices.map { |v| v.position.transform(where).z.to_f }.minmax
        t = (hi - lo) / MM
      else raise 'That face slopes. Click the top or the edge of a level floor.'
      end
      a, b = Kernel::LAST['last_t']
      raise "That is #{t.round} mm thick. The last step can be #{a} to #{b} mm. Click the floor itself, or type the thickness." if t < a - 0.5 || t > b + 0.5
      t.round(1)
    end
  end

  # Click a floor, and the last step gets its thickness.
  class FloorTool
    def initialize(group) @group = group end

    def activate
      JNRStair.tool = self
      Sketchup.status_text = JNRStairRailing::Units.text(hint)
      Panel.refresh
    end

    def deactivate(view)
      JNRStair.tool = nil if JNRStair.tool.equal?(self)
      Panel.refresh
      view.invalidate
    end

    def refresh() end
    def hint() "#{@miss ? "#{@miss} " : ''}Click the top or the edge of your floor. The last step gets the same thickness.".sub(/(Click the floor\.|Click the floor itself, or type the thickness\.|Click the top or the edge of a level floor\.) Click/, 'Click') end
    def keys() 'Esc = stop' end
    def panel_state() { 'title' => 'Matching a floor', 'text' => hint, 'draws' => false, 'finish' => false, 'back' => false, 'placed' => 0 } end
    def panel_action(_name) Sketchup.active_model.select_tool(nil) end
    def onCancel(reason, view) view.model.select_tool(nil) unless reason == 2 end
    def onMouseMove(_f, _x, _y, view) view.invalidate end
    def getExtents() Geom::BoundingBox.new end
    def draw(_view) end

    def onLButtonDown(_f, x, y, view)
      t = LastStep.thickness(view.model, view.pickray(x, y))
      g = @group && @group.valid? ? @group : nil
      view.model.select_tool(nil)
      view.model.selection.clear if g
      view.model.selection.add(g) if g
      LastStep.set(view.model, g, 'last_t', t)
      Panel.say("The last step is #{t.round} mm thick now, like the floor you clicked.")
      Panel.refresh
    rescue RuntimeError => e
      @miss = e.message
      Panel.refresh
      view.invalidate
    end
  end
  FloorTool.send(:prepend, Native::Coached)
end
