module JNRStair
  # What happens when someone double-clicks a stair, a ramp or a slab edge, as SketchUp users do.
  # A stair opens with its handles, an unfinished one goes on where it stopped, a slab edge lets one
  # click edges. One that is made from faces opens on those faces, to be changed with SketchUp's
  # own tools, and is built again when the group is closed. Scale and Flip change its real size.
  module OpenEdit
    KEY = 'editing'.freeze
    LIFT = 10.0 # mm, so that the faces do not flicker through the drawing they were made from
    SELECT = 21022 # SketchUp's Select tool

    module_function

    # Opened on purpose to change the parts by hand: leave it alone until it is closed.
    def by_hand(group)
      @hand = group.persistent_id
      open(group)
    end

    def by_hand?(g) g.persistent_id == @hand end

    # The faces of a winding stair, for whoever wants to change them by hand.
    def open_faces(group)
      @faces = group.persistent_id
      open(group)
    end

    def open(group)
      model = group.model
      model.select_tool(nil)
      model.active_path = (model.active_path || []) + [group]
    end

    def editing?(g) !g.get_attribute(DICT, KEY).nil? end

    def last(model) (model.active_path || []).last end

    # Runs shortly after every change.
    def watch(model)
      now = last(model)
      @hand = nil if @hand && !(now && now.persistent_id == @hand)
      Store.stairs(model).each { |g| finish(model, g) if editing?(g) && !(model.active_path || []).include?(g) }
      return if now.nil? || @hand
      if Store.stair?(now)
        remember(now) if editing?(now)
        spec = Store.spec(now)
        return instead(model, now) { JNRStair.start_edit } if spec['wind'] && !editing?(now) && @faces != now.persistent_id
        return enter(model, now, spec) || true if spec['shape'] && !editing?(now)
        return true if spec['shape'] || editing?(now)
        instead(model, now) { spec['complete'] ? JNRStair.start_edit : JNRStair.start_continue }
      elsif SlabBuild.edge?(now)
        instead(model, now) { JNRStair.start_slab(model) }
      end
    end

    # Out of the group again, and into the tool for it. Only after a double-click with Select: a tool
    # of someone else's that opened the group is never taken away.
    def instead(model, g)
      return @hand = g.persistent_id unless model.tools.active_tool_id == SELECT
      model.close_active
      model.selection.clear
      model.selection.add(g)
      yield
      true
    end

    # Opening and closing are steps of their own for SketchUp. Undo goes past them.
    def skip_step(model, redo_)
      g = last(model)
      return if g.nil? || by_hand?(g) || !(SlabBuild.edge?(g) || (Store.stair?(g) && Store.spec(g)['shape'].nil? && !editing?(g)))
      redo_ ? Sketchup.send_action('editRedo:') : Sketchup.undo
    end

    # ---------- a stair made from faces ----------

    def enter(model, g, spec)
      if g.definition.instances.length > 1
        # Copies share their inside. This one becomes its own first.
        model.close_active
        Builder.operation(model, 'Make unique') { g.make_unique; true }
        model.active_path = (model.active_path || []) + [g]
      end
      t = model.edit_transform
      done = Builder.operation(model, 'Edit faces', true) do
        g.entities.to_a.each { |e| e.hidden = true }
        faces = spec['shape']['steps'].map { |s| g.entities.add_face(s['p'].map { |x, y| Builder.pt(x, y, LIFT).transform(t) }) }
        faces.compact.each { |f| f.reverse! if f.normal.z < 0 }
        g.set_attribute(DICT, KEY, 'faces')
        remember(g, true)
        true
      end
      return @hand = g.persistent_id unless done # never tried again and again
      Native.teach('faces', "These are the steps of #{g.name}, seen from above. Change them with Line, Move and Eraser. Click outside when you are done, and the #{Plan.word(Store.type_of(model, g, spec))} is built again.")
      Panel.refresh # it was drawn when the group opened, before the faces were there
      nil
    end

    # One landing of a stair as a flat face, to be changed like any other face. The runs stay in sight.
    def landing(g, i)
      model = g.model
      if g.definition.instances.length > 1
        Builder.operation(model, 'Make unique') { g.make_unique; true }
      end
      spec = Store.spec(g)
      l = Kernel.layout(spec, Store.type_of(model, g, spec))['landings'][i]
      return unless l
      @hand = g.persistent_id # what opening it would start by itself
      open(g)
      @hand = nil
      t = model.edit_transform
      done = Builder.operation(model, "Change a landing's outline", true) do
        g.entities.grep(Sketchup::Group).each { |e| e.hidden = true if e.name =~ /\A(Landing|Ground edge landing|Kerb landing) #{i + 1}\b/ }
        f = g.entities.add_face(l['poly'].map { |x, y| Builder.pt(x, y, l['z']).transform(t) })
        f.reverse! if f.normal.z < 0
        g.set_attribute(DICT, KEY, "landing #{i}")
        remember(g, true)
        true
      end
      return model.close_active unless done
      Native.teach('landing', 'This is the landing, seen from above. Change its outline with Line, Arc, Move and Eraser. Keep the two edges where the runs meet it. Click outside when you are done.')
      Panel.refresh
    end

    def finish_landing(model, g, i)
      spec = Store.spec(g)
      type = Store.type_of(model, g, spec)
      faces = drawn(g)
      Builder.operation(model, "Change a landing's outline", true) do
        lists = begin
          outlines(g, faces)
        rescue RuntimeError
          []
        end
        holes = faces.any? { |f| f.loops.length > 1 }
        now = lists.map { |l| l.map { |v| [v.position.x, v.position.y].map { |c| c.to_f / MM } } }
        restore(g)
        begin
          raise 'its outline is gone.' if now.empty?
          raise 'draw one closed outline, without lines across it.' if now.length > 1
          raise 'a landing can not have a hole in it.' if holes
          new = Plan.outline(spec, type, i, now[0])
          if new != spec
            Builder.build(g, new, type)
            Panel.say('The landing has its new outline.')
          end
        rescue RuntimeError => e
          Panel.say("The landing stays as it was: #{e.message} Press Ctrl+Z to go back to your outline.")
        end
        true
      end
      model.selection.clear
      model.selection.add(g) if g.valid?
      Panel.refresh
    end

    def drawn(g) g.entities.grep(Sketchup::Face) end

    # Remembers the lines of the open faces that are really lines. One that SketchUp adds because a
    # face had to fold is never seen with flat faces beside it.
    def remember(g, all = false)
      @lines ||= {}
      # Kept after closing too, because an undo opens the group again.
      seen = (@lines[g.persistent_id] ||= {})
      g.entities.grep(Sketchup::Edge).each { |e| seen[e.persistent_id] = true if all || !folded?(e) }
    end

    def folded?(e)
      f = e.faces
      f.length == 2 && f[0].normal.angle_between(f[1].normal) > 0.0001
    end

    # The corners of every step. When something is moved up or down, SketchUp folds a face along a
    # new line. In plan that is still one step, so the pieces are taken together.
    def outlines(g, faces)
      seen = (@lines || {})[g.persistent_id]
      folds = seen.nil? ? [] : g.entities.grep(Sketchup::Edge).select { |e| !seen[e.persistent_id] && folded?(e) && e.faces.any? { |f| f.vertices.length == 3 } }
      return faces.map { |f| f.outer_loop.vertices } if folds.empty?
      left = faces.dup
      out = []
      until left.empty?
        part = [left.shift]
        part.each do |f|
          folds.each do |e|
            next unless e.faces.include?(f)
            other = e.faces.find { |x| x != f }
            part << other if left.delete(other)
          end
        end
        out << (part.length == 1 ? part[0].outer_loop.vertices : around(part))
      end
      out
    end

    # The outline of faces that belong together: the edges that only one of them has, in order.
    def around(part)
      rim = part.flat_map(&:edges).group_by(&:itself).select { |_, l| l.length == 1 }.keys
      line = [rim[0].start, rim[0].end]
      rest = rim.drop(1)
      while (e = rest.find { |x| x.used_by?(line[-1]) })
        rest.delete(e)
        v = e.other_vertex(line[-1])
        break if v == line[0]
        line << v
      end
      raise 'a step does not have one clear outline.' unless rest.empty?
      line
    end

    def finish(model, g)
      JNRStairRailing::Focus.done(model)
      return finish_landing(model, g, g.get_attribute(DICT, KEY)[/\d+/].to_i) if g.get_attribute(DICT, KEY) =~ /\Alanding/
      spec = Store.spec(g)
      type = Store.type_of(model, g, spec)
      faces = drawn(g)
      holes = faces.any? { |f| f.loops.length > 1 }
      unclear = nil
      list = begin
        outlines(g, faces)
      rescue RuntimeError => e
        unclear = e.message
        faces.map { |f| f.outer_loop.vertices }
      end
      now = list.map { |l| l.map { |v| [v.position.x, v.position.y].map { |c| (c.to_f / MM).round(2) } } }
      Builder.operation(model, 'Edit faces', true) do
        restore(g)
        begin
          raise 'no faces were left.' if now.empty?
          raise 'a step has a hole in it.' if holes
          raise unclear if unclear
          new = now.length == spec['shape']['steps'].length && same?(now, spec['shape']['steps'].map { |s| s['p'] }) ? nil : ShapeBuild.renew(spec, now, Kernel.ramp?(type))
          if new
            why, warn = Shape.trouble(Kernel.layout(new, type))
            raise why if why
            Builder.build(g, new, type)
            Panel.say(["#{g.name} is built from the new faces.", warn].compact.join(' '))
          end
        rescue RuntimeError => e
          Panel.say("#{g.name} stays as it was: #{e.message.sub(/\A./, &:downcase)} Press Ctrl+Z to go back to your faces.")
        end
        true
      end
      model.selection.clear
      model.selection.add(g) if g.valid?
      Panel.refresh
    end

    def same?(a, b)
      key = lambda { |l| l.map { |p| p.map { |q| q.map { |v| v.to_f.round(0) } }.sort }.sort }
      key[a] == key[b]
    end

    def restore(g)
      loose = g.entities.grep(Sketchup::Face) + g.entities.grep(Sketchup::Edge)
      g.entities.erase_entities(loose) unless loose.empty?
      g.entities.to_a.each { |e| e.hidden = false if e.hidden? }
      g.delete_attribute(DICT, KEY)
    end

    # ---------- Scale and Flip ----------

    def scaled(model)
      return if model.active_path && model.active_path.any? { |e| Store.stair?(e) }
      list = Store.stairs(model).select { |g| odd?(g.transformation) }
      return if list.empty?
      Builder.operation(model, 'Scale stair', true) do
        list.each do |g|
          spec = Store.spec(g)
          type = Store.type_of(model, g, spec)
          begin
            Builder.build(g, sized(spec, type, g.transformation), type)
          rescue RuntimeError => e
            Builder.build(g, spec, type)
            Panel.say("#{g.name} keeps its size: #{e.message}")
          end
        end
        true
      end
      Panel.refresh
    end

    def odd?(t)
      [t.xscale, t.yscale, t.zscale].any? { |s| (s.abs - 1).abs > 0.001 } || turned?(t)
    end

    def turned?(t) ((t.xaxis * t.yaxis) % t.zaxis) < 0 end

    # The settings that give the size it was pulled to. Steps are worked out again, never stretched.
    def sized(spec, type, t)
      sx, sy, sz = [t.xscale, t.yscale, t.zscale].map(&:abs)
      back = turned?(t) && t.zaxis.z > 0
      out = spec.merge('height' => [spec['height'] * sz, Panel.lowest(type)].max.round(2))
      if spec['wind']
        k = (sx + sy) / 2
        w = spec['wind'].merge('way' => back ? { 'left' => 'right', 'right' => 'left' }[spec['wind']['way']] : spec['wind']['way'])
        return out.merge('wind' => w) if (k - 1).abs < 0.001
        w = w.merge('inner' => (w['inner'].to_f * k).round(1))
        lim = Kernel::LIMITS
        fit = lambda { |v, r| [[v * k, r[0]].max, r[1]].min.round(1) }
        return out.merge('wind' => w, 'width' => fit.call(Wind.width(spec, type), lim['width']), 'going' => fit.call(Kernel.going_of(spec, type), lim['going']))
      end
      if spec['shape']
        steps = spec['shape']['steps'].map { |s| p = s['p'].map { |x, y| [x * sx, y * sy * (back ? -1 : 1)] }; s.merge('p' => back ? p.reverse : p) }
        return out.merge('shape' => spec['shape'].merge('steps' => steps))
      end
      lim = Kernel::LIMITS
      out['width'] = [[Kernel.width_of(spec, type) * sy, lim['width'][0]].max, lim['width'][1]].min.round(1) if (sy - 1).abs > 0.001
      if (sx - 1).abs > 0.001 || (sy - 1).abs > 0.001
        # Runs with a width of their own go along. A landing with an outline of its own gets its usual shape.
        out['runs'] = spec['runs'].map { |r| r = r.reject { |k, _| k == 'outline' }; r['w'] ? r.merge('w' => [[r['w'] * sy, lim['width'][0]].max, lim['width'][1]].min.round(1)) : r }
      end
      if (sx - 1).abs > 0.001 && !Kernel.ramp?(type)
        # Pulled longer: as many steps as the height needs, each one deeper.
        n = Kernel.steps(spec, type)[0].to_f
        m = Kernel.solve(type, out['height'])[0].to_f
        g = Kernel.going_of(spec, type) * sx * (n - 1) / [m - 1, 1].max
        out['going'] = [[g, lim['going'][0]].max, lim['going'][1]].min.round(1)
      end
      return out unless back
      out['align'] = { 'left' => 'right', 'right' => 'left' }[spec['align']] || spec['align']
      out.merge('runs' => out['runs'].map { |r| r = r.merge('outline' => r['outline'].map { |x, y| [x, -y] }.reverse) if r['outline']; r.merge('turn' => -r['turn'].to_f).merge(r['offset'] ? { 'offset' => [r['offset'][0], -r['offset'][1]] } : {}) })
    end
  end
end
