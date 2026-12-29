module JNRStair
  # Looks straight up from every step for whatever is there: a beam, a floor, a ceiling, or the stair itself.
  module Headroom
    USUAL = 2000.0
    LIMITS = [1000.0, 5000.0].freeze
    LIFT = 30.0 # mm above a step, so that the step itself is not found

    module_function

    def limit() v = Sketchup.read_default('JNR_Stair', 'headroom', USUAL).to_f; v.between?(*LIMITS) ? v : USUAL end
    def limit=(mm) Sketchup.write_default('JNR_Stair', 'headroom', [[mm.to_f, LIMITS[0]].max, LIMITS[1]].min) end

    # A stair can stand inside another group. Nil when it is in the model more than once.
    def place(model, group)
      tr = JNRRailing::Ground.world(model, group)
      tr && Builder.frame(tr.origin, tr.xaxis)
    end

    def layout_of(model, group)
      spec = Store.spec(group)
      type = Store.type_of(model, group, spec)
      [Kernel.layout(Kernel.rebalance(spec, type), type), type, spec]
    end

    # => { :spots => [{ at:, hit:, free: mm, name:, by: }, ...] for every place that has something above it, :pieces => number }
    # Only the least free place of each step is kept.
    def look(model, group)
      raise 'Close the group you are in first. Then everything above the stair can be seen.' if model.active_path
      tr = place(model, group)
      raise 'This stair is in a component that is used more than once. Check one that stands by itself.' unless tr
      lay, = layout_of(model, group)
      list = Treads.list(lay)
      spots = list.map do |t|
        Treads.spots(t).map do |p|
          at = Builder.pt(*p).transform(tr)
          hit, path = above(model, at)
          hit && { at: at, hit: hit, free: ((hit.z - at.z).to_f / MM).round(1), name: t[:name], by: by(path, group), poly: t[:poly].map { |q| Builder.pt(q[0], q[1], Treads.height(t, q)).transform(tr) } }
        end.compact.min_by { |s| s[:free] }
      end.compact
      { spots: spots, pieces: list.length }
    end

    # The first real thing above a point. Railings, hidden things and flat people that turn to the camera do not count.
    def above(model, at)
      up = Geom::Vector3d.new(0, 0, 1)
      from = at.offset(up, LIFT * MM)
      20.times do
        hit = model.raytest([from, up], true)
        return nil if hit.nil?
        return hit if hit[1].last.is_a?(Sketchup::Face) && hit[1].none? { |e| JNRRailing::Store.railing?(e) || turning?(e) }
        from = hit[0].offset(up, 0.02)
      end
      nil
    end

    def turning?(e)
      e.is_a?(Sketchup::ComponentInstance) && e.definition.respond_to?(:behavior) && e.definition.behavior.always_face_camera?
    end

    def by(path, group)
      path.include?(group) ? 'the stair itself' : LastStep.named(path).sub('a floor that is already there', 'something without a name')
    end

    def low(found, least = limit) found[:spots].select { |s| s[:free] < least - 0.5 }.sort_by { |s| s[:free] } end

    # In one or two sentences, with what to do about it.
    def say(found, least = limit)
      worst = found[:spots].min_by { |s| s[:free] }
      return 'Nothing is above this stair, so there is enough headroom.' unless worst
      few = low(found, least)
      return "Enough headroom everywhere. The lowest place has #{worst[:free].round} mm, above #{worst[:name]}." if few.empty?
      "Too low above #{few.length} place#{'s' if few.length > 1}. The worst has #{worst[:free].round} mm, above #{worst[:name]}, because of #{worst[:by]}. #{advice(worst, least)}"
    end

    def advice(worst, least = limit)
      miss = (least - worst[:free]).round
      return "It needs #{miss} mm more. Use fewer steps in the lower run, or a thinner slab." if worst[:by] == 'the stair itself'
      "It needs #{miss} mm more. Cut or lengthen the opening above, raise what is there, or move the stair."
    end
  end

  # What the tools of this group have in common.
  module Finishing
    PINK = [207, 0, 114].freeze unless const_defined?(:PINK, false)
    RED = [214, 32, 32].freeze unless const_defined?(:RED, false)

    def activate
      JNRStair.tool = self
      update
      status
      Sketchup.active_model.active_view.invalidate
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
      update
      status
      Sketchup.active_model.active_view.invalidate
    end

    def update() end

    def status
      Sketchup.status_text = JNRStairRailing::Units.text([hint, keys].compact.join('  |  '))
      label, value = box
      Sketchup.vcb_label = label
      Sketchup.vcb_value = value ? (value * MM).to_l.to_s : ''
      return if hint == @told
      @told = hint
      Panel.refresh
    end

    def enableVCB?() true end

    def onUserText(text, view)
      take(text.to_l.to_f / MM)
      refresh
    rescue ArgumentError
      UI.beep
      status
    ensure
      view.invalidate
    end

    # The stair can be gone or changed at any time, by an undo or in the panel.
    def gone?() !Store.stair?(@group) end
    def stamp() JNRRailing::Builder.stamp(@group) end

    def close(view = Sketchup.active_model.active_view) view.model.select_tool(nil) end
    def onCancel(reason, view) close(view) unless reason == 2 end
    def panel_action(name) name == 't_finish' ? onReturn(Sketchup.active_model.active_view) : close end
    def onReturn(_view) end
    def panel_state() { 'title' => title, 'text' => hint, 'draws' => false, 'finish' => finish?, 'back' => false, 'placed' => 0 } end
    def finish?() false end

    def getExtents
      b = Geom::BoundingBox.new
      p = points
      b.add(p) if p.any?
      b
    end

    def draw_lines(view, pts, rgb, wide = 3)
      return if pts.empty?
      view.line_width = wide
      view.line_stipple = ''
      view.drawing_color = Sketchup::Color.new(*rgb)
      view.draw(GL_LINES, pts)
    end

    def ring(pts) pts.each_index.flat_map { |i| [pts[i - 1], pts[i]] } end
  end

  # Shows in red where one would hit one's head.
  class HeadTool
    include Finishing

    def initialize(group) @group = group end

    def update
      return if gone?
      @seen = stamp
      @found = Headroom.look(@group.model, @group)
      @problem = nil
    rescue RuntimeError => e
      @found = { spots: [], pieces: 0 }
      @problem = e.message
    end

    def title() 'Headroom' end
    def box() ['Lowest allowed', Headroom.limit] end
    def hint() @problem || "#{Headroom.say(@found)} Checked for #{Headroom.limit.round} mm." end
    def keys() 'Type another height to check for   Enter = check again   Esc = done' end
    def take(mm) Headroom.limit = mm end
    def points() @found[:spots].flat_map { |s| s[:poly] + [s[:hit]] } end

    def onReturn(_view) gone? ? close : refresh end

    def settings_bar
      [{ id: 'yes', kind: :yes, tip: 'Done', set: -> { close } },
       { id: 'head', kind: :length, label: 'Lowest allowed', value: "#{Headroom.limit.round(1)} mm", tip: 'Places lower than this are red', set: ->(v) { Headroom.limit = v } }]
    end

    def onMouseMove(_f, _x, _y, view)
      return close(view) if gone?
      refresh if stamp != @seen
    end

    def draw(view)
      return if gone?
      few = Headroom.low(@found)
      return if few.empty?
      view.drawing_color = Sketchup::Color.new(*RED, 90)
      few.each { |s| view.draw(GL_POLYGON, s[:poly]) }
      draw_lines(view, few.flat_map { |s| [s[:at], s[:hit]] + ring(s[:poly]) }, RED)
      few.first(12).each { |s| p = view.screen_coords(s[:hit]); view.draw_text(Geom::Point3d.new(p.x + 6, p.y, 0), JNRStairRailing::Units.text("#{s[:free].round} mm")) }
    end
  end
  HeadTool.send(:prepend, Native::Coached)
end
