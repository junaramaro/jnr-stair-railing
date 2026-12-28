module JNRStair
  # Works on one piece of a slab edge: trim or extend an end, split, join, give a piece its own
  # settings, or release it. Everything is stored in the slab edge, so updates keep it.
  class PieceTool
    MODES = { 'trim' => 'Trim or extend', 'split' => 'Split', 'join' => 'Join', 'piece' => 'One piece', 'release' => 'Release a piece' }.freeze
    CLOSE = 20.0 # a cut this near an end, in mm, goes to the end

    LONGEST = 100_000.0 # mm, in case a plain number is meant in other units than the model's

    attr_reader :mode, :chosen

    # 200 mm in the model's own units, so that nobody types millimetres into a model in metres.
    def self.sample() (200 * MM).to_l.to_s.sub(/\A~\s*/, '') end

    def initialize(mode)
      @mode = MODES.key?(mode) ? mode : 'trim'
    end

    def activate
      @ip = Sketchup::InputPoint.new
      @hit = @end = @chosen = @problem = @told = @key = nil
      JNRStair.tool = self
      status
    end

    def deactivate(view)
      JNRStair.tool = nil if JNRStair.tool.equal?(self)
      Panel.refresh
      view.invalidate
    end

    def suspend(view) view.invalidate end

    def resume(view)
      status
      view.invalidate
    end

    def refresh
      forget
      Sketchup.active_model.active_view.invalidate
    end

    # The slab edge the panel should show.
    def group
      g = (@chosen || @end || {})[:group]
      SlabBuild.edge?(g) ? g : SlabBuild.selected(Sketchup.active_model)
    end

    def hint
      return @problem if @problem
      case @mode
      when 'trim'
        if @end then "Click a face to end on, or type how much longer, such as #{PieceTool.sample}. A minus sign makes it shorter."
        elsif @hit then 'Click to trim or extend this end.'
        else 'Move over the end of a piece.'
        end
      when 'split' then @hit ? 'Click to cut here, or type how far from the marked end.' : 'Move over a piece where it should be cut.'
      when 'join' then @hit ? 'Click to join this piece with the one at the marked end.' : 'Move over a piece, near the end to join.'
      when 'piece'
        if @chosen then 'Set the profile or material of this piece in the panel. Click another to change that one.'
        else 'Click the piece that should have its own profile or material.'
        end
      else @hit ? 'Click to make this an ordinary group. It will no longer follow or update.' : 'Move over the piece to release.'
      end
    end

    def keys
      return 'Backspace = remove the trim   Esc = choose another end' if @end
      'Esc = done'
    end

    def status
      Sketchup.status_text = JNRStairRailing::Units.text("#{hint}  |  #{keys}")
      Sketchup.vcb_label = @mode == 'split' ? 'From end' : 'Longer by'
      return if hint == @told
      @told = hint
      Panel.refresh
    end

    def panel_state
      { 'title' => MODES[@mode], 'text' => hint, 'draws' => true, 'finish' => false, 'back' => !@end.nil?, 'placed' => 1, 'slab' => true, 'piece' => true }
    end

    def panel_action(name)
      model = Sketchup.active_model
      name == 't_back' ? clear_trim(model) : model.select_tool(nil)
    end

    # ---------- what is under the cursor ----------

    def pieces(g)
      raw = [g.get_attribute(DICT, SlabBuild::KEY), g.transformation.to_a]
      return @list if @raw == raw
      @raw = raw
      picks = SlabBuild.world(g)
      @list = [picks, SlabBuild.shapes(g.model, Slab.clean(SlabBuild.spec(g)), picks, [0, 0, 0], g)]
    end

    def look(view, x, y)
      @ip.pick(view, x, y)
      path = @ip.instance_path
      return nil unless path
      path = path.to_a.select { |e| e.respond_to?(:definition) }
      i = path.index { |e| SlabBuild.edge?(e) }
      return nil unless i
      g = path[i]
      ids = path[i + 1] && JSON.parse(path[i + 1].get_attribute(DICT, 'piece') || '[]')
      picks, list = pieces(g)
      solid = list.find { |s| s[:ids] == ids }
      return nil unless solid
      at = SlabBuild.mm(@ip.position)
      # The end nearer the cursor. A closed loop has none.
      side = solid[:closed] ? nil : [0, -1].min_by { |k| far(at, solid[:rings][k][0]) }
      { group: g, piece: path[i + 1], solid: solid, at: at, side: side, end: side && (side.zero? ? solid[:from] : solid[:to]), meets: side && (side.zero? ? solid[:before] : solid[:after]), picks: picks }
    end

    def far(a, b) Math.sqrt(3.times.map { |i| (a[i] - b[i])**2 }.inject(:+)) end

    def face_at(view, x, y)
      @ip.pick(view, x, y)
      f = @ip.face
      path = @ip.instance_path
      return nil unless f && path
      path = path.to_a.select { |e| e.respond_to?(:definition) }
      SlabBuild.face_plane(view.model, f, SlabTool.standing(view.model, @ip, f, path), path.reject { |g| (view.model.active_path || []).include?(g) })
    end

    # ---------- mouse and keys ----------

    def onMouseMove(_f, x, y, view)
      if @end
        plane = face_at(view, x, y)
        key = plane && [plane['plane']]
        return if key == @key
        @key = key
        @ghost = plane && preview(plane)
      else
        hit = look(view, x, y)
        key = hit && [hit[:group], hit[:solid][:ids], hit[:side], @mode == 'split' ? hit[:at].map(&:round) : 0]
        return if key == @key
        @key = key
        @hit = hit
        @problem = nil if hit
      end
      status
      view.invalidate
    end

    def preview(plane)
      picks = trimmed(plane)
      s = Slab.clean(SlabBuild.spec(@end[:group]))
      @problem = nil
      SlabBuild.shapes(@end[:group].model, s, picks, [0, 0, 0], @end[:group]).find { |x| x[:ids].include?(@end[:end][0]) }
    rescue RuntimeError => e
      @problem = e.message
      nil
    end

    def trimmed(what)
      SlabBuild.set_end(SlabBuild.world(@end[:group]), *@end[:end]) { |e| e.reject { |k, _| %w[by plane face fpath fseen].include?(k) }.merge(what) }
    end

    def onLButtonDown(_f, x, y, view)
      @key = nil
      onMouseMove(0, x, y, view)
      model = view.model
      if @end
        plane = face_at(view, x, y)
        return UI.beep if plane.nil?
        return apply(model, trimmed(plane), 'Trim or extend')
      end
      return UI.beep unless @hit
      send("do_#{@mode}", model)
      view.invalidate
    end

    def do_trim(_model)
      return trouble('A closed loop has no ends. Split it first.') unless @hit[:end]
      @end = @hit
      @ghost = nil
      status
    end

    def do_split(model) split(model, @hit[:at]) end

    def split(model, at)
      picks = @hit[:picks]
      id = @hit[:solid][:ids].min_by { |i| SlabBuild.gap(at, *picks[i]['w']) }
      a, b = picks[id]['w']
      n = far(a, b)
      f = n < 0.01 ? 0 : 3.times.map { |i| (at[i] - a[i]) * (b[i] - a[i]) }.inject(:+) / (n * n)
      list = if f * n < CLOSE then cut_joint(picks, id, 'a')
             elsif (1 - f) * n < CLOSE then cut_joint(picks, id, 'b')
             else picks[0...id] + SlabBuild.halves(picks[id], f) + picks[id + 1..-1]
             end
      return trouble('That is too close to the end of the piece.') unless list
      apply(model, list, 'Split')
    end

    # A cut where two picked edges already meet, inside one piece.
    def cut_joint(picks, id, q)
      s = @hit[:solid]
      return nil if !s[:closed] && [s[:from], s[:to]].include?([id, q])
      SlabBuild.set_end(picks, id, q) { |e| e.reject { |k, _| k == 'join' }.merge('cut' => true) }
    end

    def do_join(model)
      return trouble('This is one closed loop already.') unless @hit[:end]
      return trouble('No other piece of this slab edge meets this end.') unless @hit[:meets]
      _, list = pieces(@hit[:group])
      other = list.find { |s| s[:ids].include?(@hit[:meets][0]) }
      own = @hit[:picks][@hit[:solid][:ids][0]]['own']
      return trouble('A released piece can not be joined.') if (@hit[:picks][@hit[:meets][0]]['own'] || {})['free']
      picks = @hit[:picks]
      [@hit[:end], @hit[:meets]].each { |i, q| picks = SlabBuild.set_end(picks, i, q) { |_| { 'join' => true } } }
      picks = picks.each_with_index.map { |k, i| !other[:ids].include?(i) ? k : own ? k.merge('own' => own) : k.reject { |q, _| q == 'own' } }
      n = list.length
      g = @hit[:group]
      apply(model, picks, 'Join')
      @problem = 'A level and a sloping piece stay two, so that both keep their shape.' if @problem.nil? && SlabBuild.edge?(g) && pieces(g)[1].length == n && n > 1
      status
    end

    def do_piece(_model)
      @chosen = @hit
      status
      Panel.refresh
    end

    def do_release(model)
      g = @hit[:group]
      piece = @hit[:piece]
      Builder.operation(model, 'Release a piece') { SlabBuild.release(g, piece); true }
      forget
      status
      Panel.refresh
    end

    # The own settings of the chosen piece, from the panel.
    def own
      return nil unless @chosen && SlabBuild.edge?(@chosen[:group])
      k = SlabBuild.spec(@chosen[:group])['picks'][@chosen[:solid][:ids][0]]
      k ? (k['own'] || {}) : nil
    end

    def set_own(model, key, value)
      return unless own && %w[profile mat].include?(key)
      ids = @chosen[:solid][:ids]
      list = SlabBuild.world(@chosen[:group]).each_with_index.map do |k, i|
        next k unless ids.include?(i)
        o = (k['own'] || {}).merge(key => value.to_s).reject { |_, v| v == '' }
        o.empty? ? k.reject { |q, _| q == 'own' } : k.merge('own' => o)
      end
      keep = @chosen
      apply(model, list, 'One piece')
      @chosen = keep if SlabBuild.edge?(keep[:group])
    end

    def apply(model, picks, title)
      g = (@end || @hit || @chosen)[:group]
      ok = SlabBuild.change(g, title, picks: picks)
      forget
      status
      Panel.refresh
      model.active_view.invalidate
      ok
    end

    def forget
      @hit = @end = @ghost = @key = @raw = nil
      @chosen = nil unless @chosen && SlabBuild.edge?(@chosen[:group])
    end

    def trouble(text)
      @problem = text
      UI.beep
      status
    end

    def clear_trim(model)
      return UI.beep unless @end
      apply(model, trimmed({}), 'Remove trim')
    end

    def onUserText(text, view)
      v = text.to_l.to_f / MM
      return trouble("#{(v * MM).to_l} is too long. Type a length such as #{PieceTool.sample}.") if v.abs > LONGEST
      if @mode == 'trim' && @end then apply(view.model, trimmed('by' => v), 'Trim or extend')
      elsif @mode == 'split' && @hit && @hit[:end]
        id, q = @hit[:end]
        a, b = @hit[:picks][id]['w']
        a, b = b, a if q == 'b'
        n = far(a, b)
        return trouble("That edge is #{n.round} mm long.") unless v > 0 && v < n
        split(view.model, Slab.on(a, b, v / n))
      else UI.beep
      end
    rescue ArgumentError
      UI.beep
    end

    def enableVCB?() %w[trim split].include?(@mode) end

    def onKeyDown(key, _r, _f, view)
      return false unless key == KEY[:back] && @end
      clear_trim(view.model)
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
      MODES.each { |k, v| menu.add_item(v) { Sketchup.active_model.select_tool(PieceTool.new(k)) } }
      menu.add_item('Done') { Sketchup.active_model.select_tool(nil) }
    end

    # ---------- drawing ----------

    def ring(points, loops)
      Slab.split(points, loops).flat_map { |l| l.each_index.flat_map { |i| [l[i - 1], l[i]] } }.map { |p| Builder.pt(*p) }
    end

    def frame(solid)
      rings = solid[:rings] + (solid[:closed] ? [solid[:rings][0]] : [])
      ring(rings[0], solid[:loops]) + ring(rings[-1], solid[:loops]) + rings.each_cons(2).flat_map { |a, b| a.zip(b).flatten(1) }.map { |p| Builder.pt(*p) }
    end

    def shown
      h = @end || @hit || @chosen
      h ? frame(@ghost || h[:solid]) : []
    end

    def getExtents
      b = Geom::BoundingBox.new
      b.add(shown) if shown.any?
      b
    end

    def draw(view)
      lines = shown
      return if lines.empty?
      view.line_stipple = ''
      view.drawing_color = Sketchup::Color.new(*DrawTool::PINK)
      view.line_width = 2
      view.draw(GL_LINES, lines)
      h = @end || @hit
      return unless h && h[:side] && %w[trim split join].include?(@mode)
      view.line_width = 6
      view.draw(GL_LINES, ring((@ghost || h[:solid])[:rings][h[:side]], h[:solid][:loops]))
    end
  end

  PieceTool.send(:prepend, Native::Coached)
end
