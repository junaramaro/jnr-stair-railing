module JNRRailing
  # Trims or extends the ends of a railing, cuts or joins its rails, and picks a face for its posts to stand on or its balusters to end at. What is chosen is kept in
  # the railing, so it stays when the stair, the path or the type changes.
  class EndTool
    include Told
    MODES = { 'trim' => 'Trim or extend', 'split' => 'Split rails', 'join' => 'Join rails', 'stand' => 'Stand on a face', 'reach' => 'Balusters up to a face' }.freeze
    FIELD = { 'stand' => 'ground', 'reach' => 'ceil' }.freeze # where a picked face is kept
    CLOSE = 20.0 # a cut this near a corner, in mm, goes to the corner

    LONGEST = 100_000.0 # mm, in case a plain number is meant in other units than the model's

    attr_reader :mode

    # 200 mm in the model's own units, so that nobody types millimetres into a model in metres.
    def self.sample() (200 * MM).to_l.to_s.sub(/\A~\s*/, '') end

    def initialize(mode)
      @mode = MODES.key?(mode) ? mode : 'trim'
    end

    def activate
      @ip = Sketchup::InputPoint.new
      forget
      choose
      JNRRailing.tool = self
      status
    end

    # A mode that takes one face for the whole railing, and not for an end.
    def whole?() FIELD.key?(@mode) end

    # For a face: the railing that is selected is the one meant, so only the face is left to click.
    def choose
      g = whole? && Store.selected(Sketchup.active_model)
      take({ group: g, plan: plan(g), end: :face, id: :face, spot: [] }) if g
    end

    def take(h)
      return @problem = 'This type has no balusters. Choose a layout for them under Type, Balusters.' if @mode == 'reach' && h[:plan][:type]['bal']['mode'] == 'none'
      @end = h
    end

    def refresh
      forget
      choose
      Sketchup.active_model.active_view.invalidate
    end

    def forget
      @hit = @end = @ghost = @key = @raw = @problem = nil
    end

    def group
      g = (@end || {})[:group]
      Store.railing?(g) ? g : nil
    end

    def hint
      return @problem if @problem
      case @mode
      when 'trim'
        if @end then "Click a face to end on, or type how much longer the rails should be, such as #{EndTool.sample}. A minus sign makes the railing shorter."
        else @hit ? 'Click to trim or extend this end.' : 'Move over a railing, near the end to change.'
        end
      when 'stand' then @end ? 'Click the face the posts should stand on. They get longer or shorter to reach it.' : @hit ? 'Click to choose this railing.' : 'Move over a railing.'
      when 'reach' then @end ? 'Click the face the balusters should end at, such as the underside of a beam or ceiling.' : @hit ? 'Click to choose this railing.' : 'Move over a railing.'
      when 'split' then @hit ? 'Click to cut the rails here.' : 'Move over a railing where the rails should be cut.'
      else @hit ? 'Click to join the rails here.' : 'Move over a railing, near the joint to remove.'
      end
    end

    def keys_text
      return 'Backspace = let go of the face   Esc = done' if @end && whole?
      @end ? 'Backspace = remove the trim   Esc = choose another end' : 'Esc = done'
    end
    def panel_state() state(MODES[@mode], false, !@end.nil?).merge('undo' => whole? ? 'Let go of the face' : 'Remove trim') end

    def panel_action(name)
      name == 't_back' ? clear_trim : Sketchup.active_model.select_tool(nil)
    end

    # The layout of a railing, worked out once for each version of it.
    def plan(g)
      raw = [g.get_attribute(DICT, 'spec'), g.transformation.to_a]
      return @plan if @raw == raw
      @raw = raw
      spec = Store.spec(g)
      type = Store.type_of(g.model, g, spec)
      lay, = Builder.lay(g.model, g, spec, type)
      @plan = { spec: spec, type: type, lay: lay, closed: spec['source']['closed'] ? true : false }
    end

    def look(view, x, y)
      g = group_at(view, x, y) { |e| Store.railing?(e) }
      return nil unless g
      @ip.pick(view, x, y)
      p = plan(g)
      at = Kernel.plan(Ends.mm(@ip.position.transform(g.transformation.inverse)))
      list = p[:lay]['list'].reject { |c| c[:skip] }
      c = list.min_by { |q| away(at, q[:p], q[:q]) }
      base = { group: g, plan: p }
      send("look_#{@mode}", base, at, list, c)
    rescue RuntimeError => e
      @problem = e.message
      nil
    end

    def away(p, a, b)
      v = Kernel.sub(b, a)
      n = Kernel.dot(v, v)
      t = n < 1 ? 0 : [[Kernel.dot(Kernel.sub(p, a), v) / n, 0].max, 1].min
      Kernel.len(Kernel.sub(p, Kernel.add(a, v, t)))
    end

    def look_trim(h, at, list, _c)
      return h.merge(end: nil, spot: [], id: :loop) if h[:plan][:closed]
      ends = { 'a' => list.first[:p], 'b' => list.last[:q] }
      q = ends.min_by { |_, p| Kernel.len(Kernel.sub(p, at)) }[0]
      h.merge(end: q, id: q, spot: [ends[q], q == 'a' ? list.first[:za] : list.last[:zb]])
    end

    def look_stand(h, _at, _list, _c) h.merge(end: :face, id: :face, spot: []) end
    alias look_reach look_stand

    def look_split(h, at, _list, c)
      return nil unless c[:seg] # not in a part that a trim added
      s = c[:s]
      u = Kernel.dot(Kernel.sub(at, s[:o]), s[:d])
      long = s[:ub] - s[:ua]
      f = [[(u - s[:ua]) / long, 0].max, 1].min
      f = f * long < CLOSE ? 0.0 : (1 - f) * long < CLOSE ? 1.0 : f.round(5)
      p = Kernel.add(s[:o], s[:d], s[:ua] + long * f)
      h.merge(cut: [c[:seg], f], id: [c[:seg], (f * long / 10).round], spot: [p, Kernel.line_at(c, [[Kernel.dot(Kernel.sub(p, c[:p]), c[:d]), 0].max, c[:len]].min)])
    end

    def look_join(h, at, list, _c)
      spec = h[:plan][:spec]
      joints = Kernel.spots(list, spec['cuts']).each_with_index.map { |p, i| [p, [:cut, i]] }
      firsts = list.select { |c| c[:seg] }.group_by { |c| c[:seg] }.map { |i, l| [l[0][:p], [:corner, i]] }
      firsts.shift unless h[:plan][:closed]
      # A cut on a corner is taken off together with the corner.
      best = (joints + firsts).min_by { |p, _| Kernel.len(Kernel.sub(p, at)) }
      return nil unless best
      c = list.min_by { |q| away(best[0], q[:p], q[:q]) }
      h.merge(joint: best, id: best[1], spot: [best[0], Kernel.line_at(c, [[Kernel.dot(Kernel.sub(best[0], c[:p]), c[:d]), 0].max, c[:len]].min)])
    end

    # The face under the cursor as an end, or nil.
    def face_at(view, x, y)
      @ip.pick(view, x, y)
      f = @ip.face
      path = @ip.instance_path
      return nil unless f && path
      open = view.model.active_path || []
      path = path.to_a.select { |e| e.respond_to?(:definition) }.reject { |g| open.include?(g) }
      raise 'That is the railing itself. Pick a face of something else.' if whole? && path.include?(@end[:group])
      e = whole? ? Ground.record(f, @ip.transformation, @end[:group], @mode == 'stand' ? 'nothing can stand on it' : 'nothing can end at it') : { 'plane' => Ends.local(Ends.plane(f, @ip.transformation), @end[:group].transformation) }
      open.empty? ? e.merge('face' => f.persistent_id, 'fpath' => path.map(&:persistent_id)) : e
    rescue RuntimeError => x
      @problem = x.message
      nil
    end

    def onMouseMove(_f, x, y, view)
      if @end
        e = face_at(view, x, y)
        key = e && e['plane']
        return if key == @key
        @key = key
        @ghost = e && preview(e)
      else
        hit = look(view, x, y)
        key = hit && [hit[:group], hit[:id]]
        return if key == @key
        @key = key
        @hit = hit
        @problem = nil if hit
      end
      status
      view.invalidate
    end

    def with_end(e)
      s = @end[:plan][:spec]
      return e ? s.merge(FIELD[@mode] => e) : s.reject { |k, _| k == FIELD[@mode] } if whole?
      ends = (s['ends'] || {}).reject { |k, _| k == @end[:end] }
      s.merge('ends' => e ? ends.merge(@end[:end] => e) : ends)
    end

    def preview(e)
      @problem = nil
      g = @end[:group]
      lay, = Builder.lay(g.model, g, with_end(e), @end[:plan][:type])
      raise 'No post is over or under that face.' if @mode == 'stand' && lay['stood'].to_i.zero?
      raise 'No baluster is under that face.' if @mode == 'reach' && lay['reached'].to_i.zero?
      lines_of(lay, g.transformation)
    rescue RuntimeError => x
      @problem = x.message
      nil
    end

    def onLButtonDown(_f, x, y, view)
      @key = nil
      onMouseMove(0, x, y, view)
      if @end
        e = face_at(view, x, y)
        return UI.beep unless e && (!whole? || preview(e))
        return save(with_end(e), 'Trim or extend railing') unless whole?
        done = @mode == 'reach' ? reach_to(e) : save(with_end(e), 'Stand on a face')
        view.model.select_tool(nil) if done
        return
      end
      return UI.beep unless @hit
      send("do_#{@mode}")
      view.invalidate
    end

    def do_trim
      return trouble('A closed railing has no ends.') unless @hit[:end]
      @end = @hit
      @ghost = nil
      status
    end

    def do_stand
      take(@hit)
      status
    end
    alias do_reach do_stand

    # One height for all of them can be a type. On a slope it belongs to this railing.
    def reach_to(e)
      g, spec, type = @end[:group], with_end(e), @end[:plan][:type]
      offer = Reach.offer(g.model, g, spec, type)
      return Panel.reached_type(g.model, g, spec, type, offer) if offer && Reach.ask(offer)
      done = save(spec, 'Balusters up to a face')
      Panel.say("The balusters end at that face, and follow it when it moves.#{' Their tops are not all at one height above the rail, so this stays with this railing.' unless offer}") if done
      done
    end

    def do_split
      s = @hit[:plan][:spec]
      seg = @hit[:cut][0]
      joins = (s['joins'] || []) - [@hit[:cut][1].zero? ? seg : @hit[:cut][1] == 1.0 ? seg + 1 : nil]
      save(s.merge('cuts' => ((s['cuts'] || []) + [@hit[:cut]]).uniq, 'joins' => joins), 'Split rails')
    end

    def do_join
      s = @hit[:plan][:spec]
      point = @hit[:joint][0]
      list = @hit[:plan][:lay]['list']
      cuts = (s['cuts'] || []).reject { |c| (p = Kernel.spots(list, [c])[0]) && Kernel.len(Kernel.sub(p, point)) < 1 }
      corner = list.select { |c| c[:seg] }.group_by { |c| c[:seg] }.find { |_, l| Kernel.len(Kernel.sub(l[0][:p], point)) < 1 }
      joins = ((s['joins'] || []) + [corner && corner[0]]).compact.uniq
      g = @hit[:group]
      n = @hit[:plan][:lay]['rails'].length
      return unless save(s.merge('cuts' => cuts, 'joins' => joins), 'Join rails')
      trouble('Rails that meet on a slope stay in two pieces, so that both stay straight.') if plan(g)[:lay]['rails'].length == n && n > 1
    end

    def save(spec, title)
      g = (@end || @hit)[:group]
      model = g.model
      return false unless Ends.ask([g])
      ok = Builder.operation(model, title) { Builder.build(g, spec, Store.type_of(model, g, spec)) }
      forget
      status
      Panel.refresh
      model.active_view.invalidate
      ok ? true : false
    end

    def clear_trim
      return UI.beep unless @end
      save(with_end(nil), whole? ? 'Let go of a face' : 'Remove trim')
    end

    def trouble(text)
      @problem = text
      UI.beep
      status
      Panel.refresh
    end

    def onUserText(text, _view)
      return UI.beep unless @end && @mode == 'trim'
      v = text.to_l.to_f / MM
      return trouble("#{(v * MM).to_l} is too long. Type a length such as #{EndTool.sample}.") if v.abs > LONGEST
      save(with_end('by' => v), 'Trim or extend railing')
    rescue ArgumentError
      UI.beep
    end

    def enableVCB?() @mode == 'trim' end

    def onKeyDown(key, _r, _f, _view)
      return false unless key == KEY[:back] && @end
      clear_trim
      true
    end

    # Reason 2 is an undo. What was found before it may be gone.
    def onCancel(reason, view)
      return forget if reason == 2
      if @end
        forget
        status
      else view.model.select_tool(nil)
      end
      view.invalidate
    end

    def getMenu(menu)
      MODES.each { |k, v| menu.add_item(v) { Sketchup.active_model.select_tool(EndTool.new(k)) } }
      menu.add_item('Done') { Sketchup.active_model.select_tool(nil) }
    end

    # An upright line where the click will act.
    def mark
      h = @end || @hit
      return [] unless h && h[:spot].any? && h[:group].valid?
      top = h[:plan][:type]['rails'].map { |r| r['h'] + (r['n'] - 1) * r['step'] }.max || 900.0
      p, z = h[:spot]
      [0, top + 150].map { |k| Builder.pt([p[0], p[1], z + k]).transform(h[:group].transformation) }
    end

    def getExtents
      b = Geom::BoundingBox.new
      l = mark + (@ghost || [])
      b.add(l) if l.any?
      b
    end

    def draw(view)
      draw_lines(view, @ghost, 2)
      draw_lines(view, mark, 6)
    end
  end

  EndTool.send(:prepend, Native::Coached)
end
