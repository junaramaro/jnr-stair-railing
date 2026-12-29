module JNRStair
  # The walls under a stair, in the model. They remember their stair and are made again when it changes.
  # On the group: 'walls' => { 'stair', 'self', and what Under.clean knows }.
  module Walls
    KEY = 'walls'.freeze unless const_defined?(:KEY, false)

    module_function

    def walls?(e) e.is_a?(Sketchup::Group) && e.valid? && !e.get_attribute(DICT, KEY).nil? end
    def all(model) Store.groups(model).select { |g| walls?(g) } end
    def spec(g) JSON.parse(g.get_attribute(DICT, KEY)) end
    def host(model, g) JNRRailing::Store.host(model, g, 'source' => spec(g)) end
    def of(model, stair) all(model).find { |g| g.parent == stair.parent && host(model, g) == stair } end

    def draft
      raw = Sketchup.read_default('JNR_Stair', 'under', nil)
      Under.clean(raw ? JSON.parse(raw) : {}).reject { |k, _| %w[off at].include?(k) }
    rescue JSON::ParserError
      Under.clean({})
    end

    def draft=(set) Sketchup.write_default('JNR_Stair', 'under', JSON.generate(Under.clean(set).select { |k, _| Under::START.key?(k) })) end

    # Makes them, or makes them again in the same group. Call inside an operation.
    def build(model, stair, set, g = nil)
      lay, type = Headroom.layout_of(model, stair)
      list = Under.walls(lay, type, set)
      raise 'Every side is left out, so there is no wall to make. Click a side to put it back.' if list.empty?
      if g.nil?
        g = JNRStairRailing.new_group(stair.parent.entities)
        g.name = "Walls under #{stair.name}"
        g.layer = model.layers['JNR-Walls'] || model.layers.add('JNR-Walls')
      end
      locked = g.locked?
      g.locked = false if locked
      g.make_unique
      g.entities.clear!
      g.transformation = Builder.frame_of(stair)
      list.each_with_index do |w, i|
        one = JNRStairRailing.new_group(g.entities)
        one.name = "Wall #{i + 1}#{', with the door opening' if w[:door]}"
        ShapeBuild.fill(one.entities, w[:faces])
        BuildUp.curves(one.entities, 0.45) if w[:curved]
      end
      g.set_attribute(DICT, KEY, JSON.generate(Under.clean(set).merge('stair' => stair.persistent_id.to_s, 'self' => g.persistent_id.to_s)))
      g.set_attribute(DICT, 'seen', JNRRailing::Builder.stamp(stair))
      g.locked = true if locked
      g
    end

    # Walls whose stair was changed or moved.
    def late(model)
      all(model).map { |g| s = host(model, g); s && !OpenEdit.editing?(s) && g.get_attribute(DICT, 'seen') != JNRRailing::Builder.stamp(s) ? [g, s] : nil }.compact
    end

    def follow(model)
      return if model.active_path
      list = late(model)
      return if list.empty?
      Builder.operation(model, 'Walls follow their stair', true) do
        list.each do |g, s|
          begin
            build(model, s, spec(g), g)
          rescue RuntimeError
            # Nothing is open under it any more, as with a solid stair. They stay until the user removes them.
            g.set_attribute(DICT, 'seen', JNRRailing::Builder.stamp(s))
          end
        end
        true
      end
    end
  end

  # Shows the open sides under a stair. A click leaves a side out or puts it back, Enter makes the walls.
  class WallTool
    include Finishing
    GREY = [150, 150, 150].freeze unless const_defined?(:GREY, false)
    CLOSE = 14 # pixels

    def initialize(group) @group = group end

    def update
      return if gone?
      @seen = stamp
      model = @group.model
      @walls = Walls.of(model, @group)
      @set ||= @walls ? Under.clean(Walls.spec(@walls)) : Under.clean(Walls.draft)
      lay, type = Headroom.layout_of(model, @group)
      @tr = Headroom.place(model, @group) || Builder.frame_of(@group)
      @sides = Under.sides(lay, type).map { |s| s.merge(:pts => outline(s)) }
      @set['off'] &= @sides.map { |s| s[:key] }
      made = Under.walls(lay, type, @set)
      @door = made.any? { |w| w[:door] }
      @lines = made.flat_map { |w| ring(w[:faces][0].map { |p| Builder.pt(*p).transform(@tr) }) }
      @problem = @sides.empty? ? 'There is no open space under this one. Its underside is solid down to the floor.' : nil
    end

    def outline(s)
      s[:pieces].flat_map { |e| [[e[:a], 0.0], [e[:b], 0.0], [e[:b], 0.0], [e[:b], e[:zb]], [e[:b], e[:zb]], [e[:a], e[:za]], [e[:a], e[:za]], [e[:a], 0.0]] }.map { |p, z| Builder.pt(p[0], p[1], z).transform(@tr) }
    end

    def title() 'Walls under the stair' end
    def box() ['Wall thickness', @set && @set['t']] end
    def finish?() @problem.nil? end
    def points() @sides.to_a.flat_map { |s| s[:pts] } end

    def hint
      return @problem if @problem
      return "Click to #{@set['off'].include?(@hot[:key]) ? 'put a wall on this side' : 'leave this side open'}." if @hot
      door = !@set['door'] ? 'no door' : @door ? "a door opening of #{@set['dw'].round} x #{@set['dh'].round} mm" : 'no door, as there is no place high enough for one'
      "Press Enter to make the pink walls, #{@set['t'].round} mm thick, with #{door}. Click a side to leave it open."
    end

    def keys() "Tab = #{@set && @set['door'] ? 'without a door' : 'with a door'}   Type a thickness, or a door as 900x2100   Esc = stop" end

    def onUserText(text, view)
      if text =~ /\A\s*(.+?)\s*[x;*]\s*(.+?)\s*\z/i
        a, b = [$1, $2].map { |t| t.to_l.to_f / MM }
        @set = Under.clean(@set.merge('door' => true, 'dw' => a, 'dh' => b))
        refresh
      else super
      end
    rescue ArgumentError
      UI.beep
      status
    end

    def settings_bar
      return [{ id: 'no', kind: :no, tip: 'Stop', set: -> { close } }] if @set.nil? || @problem
      door = @set['door'] ? 'yes' : 'no'
      [{ id: 'yes', kind: :yes, tip: 'Make the pink walls (Enter)', set: -> { make(Sketchup.active_model.active_view) } }, { id: 'no', kind: :no, tip: 'Stop', set: -> { close } },
       { id: 't', kind: :length, label: 'Wall thickness', value: "#{@set['t'].round(1)} mm", tip: 'Thickness of all walls', set: ->(v) { @set = Under.clean(@set.merge('t' => v)) } },
       { id: 'door', kind: :next, label: 'Door', now: door, value: door == 'yes' ? 'Yes' : 'No', options: [%w[yes Yes], %w[no No]], tip: 'An opening for a door, where there is enough height (Tab)', set: ->(v) { @set = @set.merge('door' => v == 'yes') } }]
    end

    def take(mm) @set = Under.clean(@set.merge('t' => mm)) end

    def onMouseMove(_f, x, y, view)
      return close(view) if gone?
      refresh if stamp != @seen
      hot = @sides.map { |s| [distance(view, s, x, y), s] }.min_by(&:first)
      hot = hot && hot[0] < CLOSE ? hot[1] : nil
      return if hot.equal?(@hot)
      @hot = hot
      status
      view.invalidate
    end

    # From the cursor to the nearest line of a side, on the screen.
    def distance(view, s, x, y)
      s[:pts].each_slice(2).map do |a, b|
        p, q = [a, b].map { |c| view.screen_coords(c) }
        v = [q.x - p.x, q.y - p.y]
        n = v[0]**2 + v[1]**2
        t = n < 1e-6 ? 0.0 : [[((x - p.x) * v[0] + (y - p.y) * v[1]) / n, 0.0].max, 1.0].min
        Math.hypot(p.x + v[0] * t - x, p.y + v[1] * t - y)
      end.min || 1e9
    end

    def onLButtonDown(_f, x, y, view)
      onMouseMove(0, x, y, view)
      return unless @hot
      key = @hot[:key]
      off = @set['off']
      @set = @set.merge('off' => off.include?(key) ? off - [key] : off + [key])
      refresh
    end

    def onKeyDown(key, repeat, _f, _view)
      return unless key == KEY[:tab] && repeat < 2
      @set = @set.merge('door' => !@set['door'])
      refresh
      true
    end

    def onReturn(view) make(view) end

    def make(view)
      return close(view) if gone?
      return UI.beep if @problem
      model = view.model
      old = @walls && @walls.valid? ? @walls : nil
      g = Builder.operation(model, old ? 'Change walls under stair' : 'Walls under stair') { Walls.build(model, @group, @set, old) }
      return unless g
      Walls.draft = @set
      close(view)
      model.selection.clear
      model.selection.add(g)
      Panel.say("#{g.name} #{old ? 'changed' : 'made'}. They follow the stair when it changes. To change them, use the command again.")
    end

    def draw(view)
      return if gone?
      off, on = @sides.partition { |s| @set['off'].include?(s[:key]) }
      draw_lines(view, off.flat_map { |s| s[:pts] }, GREY, 1)
      draw_lines(view, on.any? ? @lines : [], PINK, 2)
      draw_lines(view, @hot[:pts], PINK, 4) if @hot
    end
  end
  WallTool.send(:prepend, Native::Coached)
end
