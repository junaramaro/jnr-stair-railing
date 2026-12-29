require 'sketchup.rb'
require 'json'

module JNRRailing
  ROOT = File.dirname(__FILE__).dup.force_encoding('UTF-8').freeze unless const_defined?(:ROOT, false)
  %w[native bar library window common focus update types notes ifc pack].each { |f| require File.join(File.dirname(ROOT), 'shared', "#{f}.rb") }
  Native = JNRStairRailing::Native unless const_defined?(:Native, false)
  PickTool = JNRStairRailing::PickTool unless const_defined?(:PickTool, false)
  %w[kernel trace carry profile library store ends top_end ground reach builder line_link path_edit tools end_tool tip_tool gap_tool panel parts from_parts].each { |f| require File.join(ROOT, "#{f}.rb") }

  class << self
    include JNRStairRailing::Common
    attr_accessor :tool

    def title() 'JNR Railing' end

    def draft(model)
      @drafts ||= {}
      d = (@drafts[model.object_id] ||= {})
      types = Store.types(model)
      JNRStairRailing::Types.keep(d, types)
    end

    # The offsets the next railing starts with.
    def draft_more(model) draft(model).select { |k, v| %w[lift aside].include?(k) && !v.zero? } end

    def draft_type(model) Store.types(model)[draft(model)['type']] end

    def keep_types(model)
      Store.save_types(model, Store.types(model)) unless model.get_attribute(DICT, 'types')
    end

    # Round the post of a spiral stair there is nothing to fall off.
    def open_sides(stair, sides)
      wind = JNRStair::Store.spec(stair)['wind']
      sides.length > 1 && wind && wind['kind'] == 'spiral' && wind['column'] ? [wind['way'] == 'right' ? 'left' : 'right'] : sides
    end

    # Railings on a stair. Call inside an operation.
    def put_on(model, stair, sides)
      name = draft(model)['type']
      type = draft_type(model)
      keep_types(model)
      open_sides(stair, sides).map do |s|
        spec = { 'type' => name, 'skip' => [], 'source' => { 'kind' => 'stair', 'stair' => stair.persistent_id.to_s, 'side' => s } }.merge(draft_more(model))
        Builder.create(model, spec, type, Builder.upright(stair.transformation))
      end
    end

    def add_to_stair(model, stair, sides)
      sides = open_sides(stair, sides)
      # One whose path was changed may stand anywhere on the stair, so it does not take up a side.
      taken = Store.railings(model).select { |g| (s = Store.spec(g)['source'])['kind'] == 'stair' && s['path'].nil? && Store.host(model, g, Store.spec(g)) == stair }.map { |g| [Store.spec(g)['source']['side'], g] }.to_h
      # A second railing on the same side would hide inside the first, and the one there may
      # have been changed on purpose, so it is left alone.
      if (sides - taken.keys).empty?
        Panel.say("#{sides.length > 1 ? 'Both sides have' : 'This side has'} a railing already. Select it to change its type.")
        return Panel.refresh
      end
      done = Builder.operation(model, 'Add railing') { put_on(model, stair, sides - taken.keys) }
      Panel.say((sides & taken.keys).any? ? 'Railing added to the empty side. The other one was not changed.' : 'Railing added. It follows the stair when the stair changes.') if done
      Panel.refresh
      done
    end

    # side: left, center or right of the line, seen along it
    def add_on_line(model, pts, closed, side = 'left')
      o = pts[0]
      spec = line_spec(model, pts, closed, side)
      g = Builder.operation(model, 'Add railing') do
        keep_types(model)
        Builder.create(model, spec, draft_type(model), Geom::Transformation.new(o))
      end
      if g
        model.selection.clear
        model.selection.add(g)
        Panel.say('Railing added.')
      end
      Panel.refresh
      g
    end

    # A railing on every line in the selection, or round the faces in it, in one undo step.
    def add_on_lines(model, list)
      lines = LineLink.lines(LineLink.chosen(list))
      return if lines.empty?
      raise "That is #{lines.length} separate lines. Select at most 200 at a time." if lines.length > 200
      why = nil
      made = Builder.operation(model, 'Add railing') do
        keep_types(model)
        out = lines.map do |l|
          begin
            at = Geom::Transformation.new(l[:pts][0])
            spec = Ground.best_side(model, line_spec(model, l[:pts], l[:closed], 'left', LineLink.link(l)), draft_type(model), at)
            Builder.create(model, spec, draft_type(model), at)
          rescue RuntimeError => e
            raise if lines.length == 1
            why = e.message
            nil
          end
        end.compact
        raise why if out.empty?
        # A line it could not be made on leaves an empty group behind.
        Store.groups(model).each { |g| g.erase! if g.name =~ /\ARL-\d+\z/ && g.valid? && !Store.railing?(g) && g.parent == out[0].parent }
        out
      end
      if made
        model.selection.clear
        made.each { |g| model.selection.add(g) }
        n = lines.length - made.length
        Panel.say("#{made.length > 1 ? "#{made.length} railings" : 'Railing'} added. #{made.length > 1 ? 'They follow their lines' : 'It follows the line'} when you change #{made.length > 1 ? 'them' : 'it'}.#{" #{n} line#{'s' if n > 1} left out: #{why}" if n > 0}")
      end
      Panel.refresh
      made
    end

    def line_spec(model, pts, closed, side, link = nil)
      o = pts[0]
      list = pts.map { |p| [p.x - o.x, p.y - o.y, p.z - o.z].map { |v| (v.to_f / MM).round(4) } }
      src = { 'kind' => 'path', 'pts' => list, 'closed' => closed }.merge(Panel.on_side(side))
      src['line'] = link if link
      { 'type' => draft(model)['type'], 'skip' => [], 'source' => src }.merge(draft_more(model))
    end

    def start_draw
      model = Sketchup.active_model
      Native.greet
      Panel.leave(model)
      stairs = model.selection.to_a.select { |e| Store.stair?(e) }
      if stairs.length == 1 && model.selection.to_a.length == 1
        add_to_stair(model, stairs[0], %w[left right])
      elsif model.selection.any? { |e| e.is_a?(Sketchup::Edge) || e.is_a?(Sketchup::Face) }
        add_on_lines(model, model.selection.to_a)
      else
        model.selection.clear
        model.select_tool(RailTool.new)
      end
    end

    # Works on the selected railing, or lets one click it first.
    def with_railing(text, &work)
      model = Sketchup.active_model
      g = Store.selected(model)
      return work.call(g) if g
      model.select_tool(PickTool.new(text, lambda { |e| Store.railing?(e) }, JNRRailing, &work))
    end

    # The same as a double-click on the railing. Pressed again, it finishes.
    def start_path
      model = Sketchup.active_model
      return Panel.leave(model) if (model.active_path || []).any? { |e| PathEdit.editing?(e) }
      with_railing('Click the railing to change. A double-click with the Select tool does the same.') { |g| PathEdit.open(g) }
    end

    # Handles at both ends of the handrail, to make it longer or shorter there.
    def start_tips
      with_railing('Click the railing whose handrail should get longer or shorter.') do |g|
        Panel.leave(g.model)
        next Panel.say('This railing goes round in a closed line, so its handrail has no ends.') if Store.spec(g)['source']['closed']
        g.model.select_tool(TipTool.new(g))
      end
    end

    # An opening between two points, with a gate in it or not.
    def start_gap(gate = true)
      with_railing("Click the railing that should get #{gate ? 'a gate' : 'an opening'}.") do |g|
        Panel.leave(g.model)
        g.model.select_tool(GapTool.new(g, gate))
      end
    end

    # A handrail held by brackets. Lines that are selected are used at once.
    def start_wall
      model = Sketchup.active_model
      Panel.leave(model)
      return model.select_tool(WallRailTool.new) unless model.selection.any? { |e| e.is_a?(Sketchup::Edge) }
      d = draft(model)
      was = d['type']
      d['type'] = wall_type(model)
      add_on_lines(model, model.selection.to_a)
    ensure
      d['type'] = was if d && was && Store.types(model).key?(was)
    end

    # The first type that has brackets. A model without one gets the ready-made one.
    def wall_type(model)
      types = Store.types(model)
      name = types.keys.find { |k| types[k]['wall']['fix'] }
      return name if name
      name, data = Kernel::STARTERS.find { |_, v| v['wall'] }
      name = Panel.next_name(types, name) if types.key?(name)
      Builder.operation(model, 'Add wall handrail type') { Store.save_types(model, types.merge(name => Kernel.clean_type(data))) || true }
      name
    end

    # A type from parts the user modelled.
    def start_parts
      Panel.leave(Sketchup.active_model) if Panel.inside(Sketchup.active_model)
      made = FromParts.make(Sketchup.active_model)
      Panel.refresh
      made
    rescue StandardError => e
      report(e)
    end

    # Makes every stair and railing again as this version would. One undo step. Rails changed by hand,
    # what is open, and railings that have lost their stair are left alone.
    def rebuild_all(model = Sketchup.active_model)
      Panel.leave(model)
      stairs = Store.groups(model).select { |g| Store.stair?(g) }
      all = Store.railings(model)
      return Panel.say('There are no stairs or railings in this model.') || Panel.refresh if stairs.empty? && all.empty?
      list = all.reject { |g| PathEdit.editing?(g) || Ends.touched?(g) }
      bad = 0
      guard = lambda do |g, work|
        begin
          work.call
        rescue StandardError => e
          log(e) unless e.is_a?(RuntimeError)
          bad += 1
        end
      end
      @busy = true # the railings are done here, in the same step
      done = Builder.operation(model, 'Rebuild stairs and railings') do
        JNRStair.rebuild(stairs)
        carry(model, list, guard)
        jobs = list.map { |g| [g, s = Store.spec(g), Store.type_of(model, g, s)] }
        jobs = jobs.select { |g, s, _| ok = false; guard.call(g, lambda { Builder.path(model, g, s); ok = true }); ok }
        Builder.build_all(jobs, guard)
        # The ones left alone need no update, as their stairs are the same as before.
        (all - list).each { |g| s = Store.spec(g); (h = Store.host(model, g, s)) && g.set_attribute(DICT, 'seen', Builder.stamp(h)) }
        true
      end
      return unless done
      left = all.length - list.length + bad
      made = all.length - left
      count = lambda { |n, w| "#{n} #{w}#{'s' unless n == 1}" }
      Panel.say("#{count[stairs.length, 'stair']} and #{count[made, 'railing']} rebuilt.#{" #{count[left, 'railing']} left as #{left == 1 ? 'it was' : 'they were'}, because of changes by hand or a missing stair." if left > 0}")
      Panel.refresh
    ensure
      @busy = false
    end

    # Railings whose stair was rebuilt or moved are brought up to date in the same undo step.
    def follow(model)
      return if @busy || Ends.asking? || model.get_attribute(DICT, 'types').nil? # nothing to do in models without railings
      @busy = true
      join_up(model)
      late = Store.railings(model).select do |g|
        s = Store.spec(g)
        next false unless s['source']['kind'] == 'stair'
        stair = Store.host(model, g, s)
        stair && Builder.stamp(stair) != g.get_attribute(DICT, 'seen')
      end
      return follow_faces(model) if late.empty?
      mine = late.select { |g| Ends.touched?(g) && !same_stair?(model, g) }
      mine = [] if Ends.ask(mine)
      Panel.leave(model)
      Builder.operation(model, 'Update railings', true) do
        # The ones to leave alone, with the user's own changes, until their stair changes again.
        mine.each { |g| g.set_attribute(DICT, 'seen', Builder.stamp(Store.host(model, g, Store.spec(g)))) }
        late -= mine
        # A stair that was only moved or copied needs no rebuilding, just the new place.
        late = late.reject { |g| Builder.shift(model, g) }
        guard = lambda do |g, work|
          begin
            work.call
          rescue StandardError => e
            log(e) unless e.is_a?(RuntimeError)
            s = Store.spec(g)
            # One impossible railing must not stop the others. Try again after the next change.
            g.set_attribute(DICT, 'seen', Builder.stamp(Store.host(model, g, s)))
            Panel.say("#{g.name} could not follow its stair: #{e.message}")
          end
        end
        carry(model, late, guard)
        # One whose path has nothing left to stand on is kept as it is, before any are compared.
        late = late.select { |g| ok = false; guard.call(g, lambda { Builder.path(model, g, Store.spec(g)); ok = true }); ok }
        jobs = late.map { |g| [g, s = Store.spec(g), Store.type_of(model, g, s)] }
        Builder.build_all(jobs, guard)
        true
      end
      follow_faces(model)
      Panel.refresh
    ensure
      @busy = false if @busy
    end

    # Lines of the user's own go along with their stair. The stair they are for now is kept with them, or the next
    # change would move them twice.
    def carry(model, list, guard)
      list.each do |g|
        s = Store.spec(g)
        next unless s['source']['path'] && s['source']['copy'] && (stair = Store.host(model, g, s))
        guard.call(g, lambda do
          host = JSON.parse(stair.get_attribute(STAIR, 'host'))
          path = Trace.adopt(s['source']['path'], s['source']['copy'], host)
          src = s['source'].merge('path' => path, 'copy' => host)
          # Nothing but the edge of the stair: it needs no line of its own.
          bare = src.reject { |k, _| k == 'path' }
          src = bare if host['steps'] && TopEnd.more(host, s.merge('source' => bare), Store.type_of(model, g, s)).zero? && Carry.edge?(host, src['side'], path)
          g.set_attribute(DICT, 'spec', JSON.generate(s.merge('source' => src))) unless src['path'] == s['source']['path']
        end)
      end
    end

    # When JNR Stair made one stair of two, the railings of the upper one move over to it. Where the
    # lower stair has a railing on that side already, that one goes on to the new top instead.
    def join_up(model)
      homes = Store.groups(model).select { |g| Store.stair?(g) && g.get_attribute(STAIR, 'absorbed') }
      return if homes.empty?
      moves = homes.flat_map { |h| JSON.parse(h.get_attribute(STAIR, 'absorbed')).map { |x| [x['stair'].to_s, [h, x['map']]] } }.to_h
      all = Store.railings(model).select { |g| Store.spec(g)['source']['kind'] == 'stair' }
      late = all.select { |g| s = Store.spec(g)['source']; moves.key?(s['stair'].to_s) && model.find_entity_by_persistent_id(s['stair'].to_i).nil? && g.get_attribute(DICT, 'left').nil? }
      # A trim at the old top would now cut the railing off half way.
      tops = all.select { |g| s = Store.spec(g); Ends.without(s, 'b') != s && s['source']['path'].nil? && homes.include?(h = Store.host(model, g, s)) && longer?(s['source']['copy'], h) }
      return if late.empty? && tops.empty?
      Builder.operation(model, 'Join railings', true) do
        tops.each { |g| s = Store.spec(g); g.set_attribute(DICT, 'spec', JSON.generate(Ends.without(s, 'b'))) }
        late.each do |g|
          s = Store.spec(g)
          src = s['source']
          home, map = moves[src['stair'].to_s]
          side = all.select { |x| x != g && x.valid? && !late.include?(x) && (y = Store.spec(x)['source'])['side'] == src['side'] && Store.host(model, x, Store.spec(x)) == home }
          if side.any? { |x| Store.spec(x)['source']['path'].nil? } && src['path'].nil?
            if Ends.touched?(g)
              g.set_attribute(DICT, 'left', true)
              Panel.say("#{g.name} was changed by hand, so it was left as it is.")
            else
              g.locked = false if g.locked?
              g.erase!
            end
            next
          end
          host = JSON.parse(home.get_attribute(STAIR, 'host'))
          path = if src['path'] then Trace.renumber(src['path'], map, src['copy'], host)
                 elsif side.any? then Trace.only(Trace.nodes(host, src['side']), map.values)
                 end
          path = nil if path && path.length < 2
          new = src.merge('stair' => home.persistent_id.to_s, 'self' => g.persistent_id.to_s).reject { |k, _| k == 'path' }
          new = new.merge('path' => path) if path
          s = Ends.without(s, 'a') if path.nil?
          g.set_attribute(DICT, 'spec', JSON.generate(s.merge('source' => new, 'skip' => [], 'cuts' => [], 'joins' => [], 'ends' => s['ends'] || {})))
          g.set_attribute(DICT, 'seen', '') # so that it is redrawn next
        end
        true
      end
    end

    def longer?(copy, home)
      now = JSON.parse(home.get_attribute(STAIR, 'host'))['runs'].last
      copy && now && copy['runs'].any? && (copy['runs'].last['id'] || copy['runs'].length - 1) != (now['id'] || -1)
    end

    # A stair that only moved takes its railing along without redrawing it.
    def same_stair?(model, g)
      s = Store.spec(g)
      stair = Store.host(model, g, s)
      stair && JSON.parse(stair.get_attribute(STAIR, 'host')) == s['source']['copy']
    end

    # Railings trimmed to a face end on it again when that face, or the railing, has moved.
    def follow_faces(model)
      return if model.active_path # places can not be compared while a group is open
      late = Store.railings(model).map do |g|
        s = Store.spec(g)
        n = Ends.news(model, g, s) || s
        n = Ground.news(model, g, n) || n
        n = Reach.news(model, g, n) || n
        n.equal?(s) ? nil : [g, n]
      end.compact
      return if late.empty?
      loose = lambda { |e| e.reject { |k, _| %w[face fpath].include?(k) } }
      free = lambda do |s|
        s = s.merge('ends' => s['ends'].map { |q, e| [q, loose[e]] }.to_h) if s['ends']
        s = s.merge('ground' => loose[s['ground']]) if Ground.picked(s)
        Reach.picked(s) ? s.merge('ceil' => loose[s['ceil']]) : s
      end
      go = Ends.ask(late.map(&:first))
      Builder.operation(model, 'Update railing ends', true) do
        late.each do |g, s|
          begin
            raise 'You kept your own changes, so it no longer follows that face.' if !go && Ends.touched?(g)
            Builder.build(g, s, Store.type_of(model, g, s))
          rescue RuntimeError => e
            # Stop following a face it can not end on, or this would be tried after every change.
            g.set_attribute(DICT, 'spec', JSON.generate(free[Store.spec(g)]))
            Panel.say("#{g.name}: #{e.message}")
          end
        end
        true
      end
      Panel.refresh
    end

    # A copied railing keeps its name, so give the newer one the next free number.
    def renumber(model)
      seen = {}
      twins = Store.railings(model).sort_by(&:persistent_id).select do |g|
        next false unless g.name =~ /\A(RL)-\d+\z/
        seen[g.name] ? true : (seen[g.name] = true) && false
      end
      return if twins.empty?
      Builder.operation(model, 'Number copies', true) do
        twins.each { |g| g.name = (n = Store.railings(model).map { |x| x.name[/\ARL-(\d+)/, 1].to_i }.max; format('RL-%02d', n + 1)) }
        true
      end
      Panel.refresh
    end

    # Keeps JNR Align & Distribute from moving parts inside a railing, which the next
    # rebuild would put back. Only uses Align's public calls, and does nothing without it.
    def join_align
      align = defined?(JNR::AlignDistribute::API_VERSION) ? JNR::AlignDistribute : nil
      return unless align && align.respond_to?(:guard)
      align.guard('JNR Railing') { |entity, _move| part_reason(entity) }
    rescue StandardError => e
      log(e)
    end

    def part_reason(entity)
      home = entity.parent
      while home.is_a?(Sketchup::ComponentDefinition)
        owner = home.instances.find { |i| Store.railing?(i) }
        return if owner && PathEdit.editing?(owner) && !entity.is_a?(Sketchup::Group) # its line is there to be moved
        return "is part of #{owner.name}. Close that group and move the whole railing instead." if owner
        home = home.instances.empty? ? nil : home.instances[0].parent
      end
      nil
    end

    def undone() @undone = true end

    def later(model)
      join_align # Align may have been turned on or reloaded since
      return if @waiting
      @waiting = true
      @undone = false
      UI.start_timer(0.1, false) do
        @waiting = false
        next if @undone # after an undo, change nothing
        begin
          if model.valid? && model.get_attribute(DICT, 'types')
            next if PathEdit.watch(model)
            PathEdit.scaled(model)
            follow(model)
            PathEdit.orphans(model)
            LineLink.follow(model)
            renumber(model)
          end
        rescue StandardError => e
          log(e)
        end
      end
    end

    def watch(model)
      model.selection.add_observer(@sel_watch ||= SelectionWatch.new)
      model.add_observer(@model_watch ||= ModelWatch.new)
      later(model) # a model saved while a railing was open is put right
      Panel.refresh
    end

    # The right-click menu. What a double-click does comes first.
    def context(m, model)
      list = model.selection.to_a
      if (model.active_path || []).any? { |x| PathEdit.editing?(x) }
        m.add_item('Done, build the railing along this line') { Panel.leave(model) }
        now = JNRStairRailing::Focus.state(model)
        m.add_item(now['alone'] ? 'Show everything else' : 'Hide everything else') { Panel.act('alone', nil); Panel.refresh }
        m.add_item(now['above'] ? 'Back to the view before' : 'View from above') { Panel.act('above', nil); Panel.refresh }
      elsif (g = Store.selected(model))
        m.add_item('Edit railing path') { start_path }
        if Store.spec(g)['source']['kind'] == 'stair' then m.add_item('Switch to the other side') { Panel.act('flip', nil) }
        else
          sub = m.add_submenu('Side of the line')
          now = Panel.side_of(Store.spec(g)['source'])
          RailTool::SIDES.each { |k, t| i = sub.add_item(t) { Panel.act('line_side', k) }; sub.set_validation_proc(i) { k == now ? MF_CHECKED : MF_UNCHECKED } if sub.respond_to?(:set_validation_proc) }
        end
        Native.type_menu(m, Store.types(model).keys, Store.spec(g)['type']) { |n| Panel.use_type(model, n) }
        m.add_item('Drag the ends of the handrail') { start_tips }
        m.add_item('Add a gate or opening') { start_gap }
        m.add_item('Save this railing as a new type') { Panel.act('own_type', nil) }
        sub = m.add_submenu('Rails')
        EndTool::MODES.each { |k, v| sub.add_item(v) { Panel.start_ends(model, k) } }
        m.add_item('Railing sizes and materials') { Panel.show }
        m.add_item('Open to change by hand') { PathEdit.by_hand(g) }
      elsif list.length == 1 && Store.stair?(list[0])
        m.add_item('Add railing to both sides') { add_to_stair(model, list[0], %w[left right]) }
        m.add_item('Handrail on a wall') { start_wall }
      elsif list.any? && list.all? { |x| x.is_a?(Sketchup::Edge) || x.is_a?(Sketchup::Face) }
        m.add_item('Put a railing on this') { start_draw }
      elsif FromParts.like?(list)
        m.add_item('Make a railing type from these parts') { start_parts }
      end
    rescue StandardError => x
      log(x)
    end
  end

  class SelectionWatch < Sketchup::SelectionObserver
    def onSelectionBulkChange(_s) Panel.refresh end
    def onSelectionCleared(_s) Panel.refresh end
    def onSelectionAdded(_s, _e) Panel.refresh end
    def onSelectionRemoved(_s, _e) Panel.refresh end
  end

  class ModelWatch < Sketchup::ModelObserver
    def onTransactionCommit(m) JNRRailing.later(m) end
    def onTransactionUndo(_m) JNRRailing.undone; Panel.refresh end
    def onTransactionRedo(_m) JNRRailing.undone; Panel.refresh end
    def onActivePathChanged(m)
      JNRRailing.later(m) # faces changed inside a group can be followed once it is closed
      Panel.refresh
    end
  end
end
