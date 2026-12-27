module JNRStairRailing
  # While something is being changed: everything else out of the way, and a view from straight above. Both go back
  # to how they were when the user is done, whichever way that is.
  # In an open group SketchUp fades the rest by itself, and has a setting to leave it out. The handles of a stair
  # work without opening it, so there the rest is hidden for a while and shown again.
  module Focus
    REST = 'InactiveHidden'.freeze
    AWAY = 'away'.freeze # on the model: the ids of what is hidden, so that a file saved meanwhile is put right
    DICT = 'JNR_StairRailing'.freeze

    module_function

    def mine(model) (@was ||= {})[model.object_id] ||= {} end
    def options(model) model.respond_to?(:rendering_options) ? model.rendering_options : {} end

    # What the panel shows.
    def state(model) { 'alone' => alone?(model), 'above' => !mine(model)[:camera].nil? } end

    def alone?(model) model.active_path ? options(model)[REST] == true : away?(model) end
    # Something is still out of sight, or the view is still from above.
    def pending?(model) away?(model) || mine(model).any? end
    def away?(model) !model.get_attribute(DICT, AWAY).to_s.empty? end

    # keep: what stays in sight when no group is open.
    def alone(model, keep = [])
      return away?(model) ? back(model) : hide(model, keep) unless model.active_path
      o = options(model)
      was = mine(model)
      was[:rest] = o[REST] == true unless was.key?(:rest)
      o[REST] = o[REST] != true
    end

    def hide(model, keep)
      return if keep.empty?
      list = keep[0].parent.entities.to_a.select { |e| !keep.include?(e) && e.respond_to?(:hidden?) && !e.hidden? }
      return if list.empty?
      mine(model)[:list] = list
      JNRStair::Builder.operation(model, 'Hide everything else') do
        list.each { |e| e.hidden = true }
        model.set_attribute(DICT, AWAY, JSON.generate(list.map(&:persistent_id)))
        true
      end
    end

    # Joined to the step before, so that Ctrl+Z goes back over a real change.
    def back(model)
      return unless away?(model)
      list = mine(model).delete(:list)
      list = JSON.parse(model.get_attribute(DICT, AWAY)).map { |id| model.find_entity_by_persistent_id(id) } if list.nil? || list.any? { |e| !e.valid? }
      JNRStair::Builder.operation(model, 'Show everything', true) do
        list.each { |e| e.hidden = false if e && e.valid? && e.hidden? }
        model.set_attribute(DICT, AWAY, '') # SketchUp 2020 does not take it off a model
        true
      end
    end

    # pts: points in the model that have to be in sight.
    def above(model, pts)
      view = model.active_view
      was = mine(model)
      return look_back(model) if was[:camera]
      return if pts.empty?
      c = view.camera
      x, y, z = %i[x y z].map { |k| pts.map { |p| p.send(k).to_f }.minmax }
      mid = [x, y].map { |a, b| (a + b) / 2 }
      high = [y[1] - y[0], (x[1] - x[0]) * view.vpheight / [view.vpwidth, 1].max, 40.0].max * 1.3
      was[:camera] = [c.eye, c.target, c.up, c.perspective?, c.perspective? ? c.fov : c.height]
      top = Sketchup::Camera.new(Geom::Point3d.new(mid[0], mid[1], z[1] + 4000), Geom::Point3d.new(mid[0], mid[1], z[1]), Geom::Vector3d.new(0, 1, 0), false)
      top.height = high
      view.camera = top
    end

    def look_back(model)
      eye, target, up, deep, size = mine(model).delete(:camera)
      return unless eye
      c = Sketchup::Camera.new(eye, target, up, deep)
      deep ? c.fov = size : c.height = size
      model.active_view.camera = c
    end

    # Everything as it was before.
    def done(model)
      was = mine(model)
      options(model)[REST] = was[:rest] if was.key?(:rest)
      was.delete(:rest)
      back(model)
      look_back(model)
    end

    # The points of what is drawn in an open group. SketchUp gives those in the model, not in the group.
    def drawn(g)
      g.entities.grep(Sketchup::Edge).flat_map { |e| [e.start.position, e.end.position] } +
        g.entities.grep(Sketchup::ConstructionLine).flat_map { |c| [c.start, c.end] }.compact
    end

    # A light veil over the whole view. What is drawn after it stands out.
    def veil(view)
      w, h = view.vpwidth, view.vpheight
      view.drawing_color = Sketchup::Color.new(255, 255, 255, 120)
      view.draw2d(GL_QUADS, [[0, 0], [w, 0], [w, h], [0, h]].map { |x, y| Geom::Point3d.new(x, y, 0) })
    end
  end
end
