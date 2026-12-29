module JNRStair
  # The hole a stair needs in the floor above it: where that floor would be too low over a step, and no larger.
  module Opening
    LEVEL = 0.999
    THICK = 1500.0 # no floor is thicker

    module_function

    def side() [[Sketchup.read_default('JNR_Stair', 'opening_side', 0.0).to_f, 0.0].max, 1000.0].min end
    def side=(mm) Sketchup.write_default('JNR_Stair', 'opening_side', [[mm.to_f, 0.0].max, 1000.0].min) end

    # What was pointed at. path: groups and components from the outside in, and the face last.
    # => { face:, ents:, tr:, top: mm, under: mm, name:, other: the face on the far side or nil }
    def floor(path)
      face = path.last
      raise 'There is no floor here. Point at the floor above the stair.' unless face.is_a?(Sketchup::Face)
      raise 'That is a stair or railing. Point at the floor above the stair.' if path.any? { |e| Store.stair?(e) || JNRRailing::Store.railing?(e) }
      tr = path[0..-2].inject(Geom::Transformation.new) { |a, e| a * e.transformation }
      raise 'That face is not level. Point at the top or the underside of the floor.' unless JNRRailing::Ends.normal(face, tr).z.abs > LEVEL
      z = height(face, tr)
      far = partner(face, tr, z)
      zs = [z, far ? height(far, tr) : z]
      { face: face, ents: path[-2] ? path[-2].definition.entities : face.parent.entities, tr: tr, top: zs.max / MM, under: zs.min / MM, name: LastStep.named(path).sub('a floor that is already there', 'the floor'), other: far, path: path }
    end

    def height(face, tr) face.vertices[0].position.transform(tr).z.to_f end

    # The face on the other side of the same slab.
    def partner(face, tr, z)
      n = JNRRailing::Ends.normal(face, tr).z
      p = spot(face)
      near = face.all_connected.select { |f| f.is_a?(Sketchup::Face) && f != face && JNRRailing::Ends.normal(f, tr).z.abs > LEVEL }
      near = near.map { |f| [height(f, tr) - z, f] }.select { |d, _| d.abs > 1 * MM && d.abs < THICK * MM }
      # Normally the slab is behind the face. A slab that is inside out is looked at the other way round.
      a, b = near.partition { |d, _| (d > 0) != (n > 0) }
      [a, b].each do |list|
        hit = list.sort_by { |d, _| d.abs }.find { |_, f| on?(f, p.project_to_plane(f.plane)) }
        return hit[1] if hit
      end
      nil
    end

    def on?(face, p)
      [Sketchup::Face::PointInside, Sketchup::Face::PointOnEdge, Sketchup::Face::PointOnVertex].include?(face.classify_point(p))
    end

    # A point well inside a face.
    def spot(face)
      m = face.mesh(0)
      best = m.polygons.map { |q| q.map { |i| m.point_at(i.abs) } }.max_by { |a, b, c| ((b - a) * (c - a)).length }
      a, b, c = best
      Geom::Point3d.new((a.x + b.x + c.x) / 3, (a.y + b.y + c.y) / 3, (a.z + b.z + c.z) / 3)
    end

    # The outlines to cut, in the stair's own axes. floor: from Opening.floor, frame: the stair's place in the model.
    def loops(lay, frame, floor, least = Headroom.limit, room = side)
      base = frame.origin.z.to_f / MM
      top, under = floor[:top] - base, floor[:under] - base
      raise 'That floor is lower than the start of the stair. Point at the floor it goes up to.' if top < 1
      want = Treads.opening(lay, under, top, least, room)
      raise "The stair stays more than #{least.round} mm below that floor, so it needs no opening there." if want.empty?
      back = frame.inverse * floor[:tr]
      flat = lambda { |l| l.vertices.map { |v| p = v.position.transform(back); [p.x.to_f / MM, p.y.to_f / MM] } }
      has = [floor[:face], floor[:other]].compact.map { |f| f.loops.map { |l| flat[l] } }
      # In the floor means inside its outline, and not in a hole that is there already.
      inside = lambda { |p| want.any? { |q| Flat.inside?(p, q) } && has.all? { |ls| within?(p, ls) } }
      out = Flat.where(has.flatten(1) + want, &inside)
      raise 'There is no floor over the stair here, or the opening is there already.' if out.empty?
      rest = has.map { |ls| Flat.where(ls + want) { |p| within?(p, ls) && want.none? { |q| Flat.inside?(p, q) } } }
      { loops: out.map { |l| sides(l, has[0]) }, rest: rest }
    end

    def within?(p, rings) rings.count { |q| Flat.inside?(p, q) }.odd? end

    # An outline as [[point, whether the side that ends there lies on an edge of the floor], ...], with one side for
    # every straight part.
    def sides(l, rings)
      list = l.each_index.map { |i| a, b = l[i - 1], l[i]; m = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2]; [b, rings.any? { |r| Flat.on_line?(m, r) }] }
      loop do
        i = list.each_index.find do |k|
          a, b, c = list[k - 1], list[k], list[(k + 1) % list.length]
          v, w = Kernel.sub(b[0], a[0]), Kernel.sub(c[0], b[0])
          b[1] == c[1] && Kernel.dot(v, w) > 0 && Kernel.cross(v, w).abs < 0.05 * [Math.hypot(*v), Math.hypot(*w), 1.0].max
        end
        return list if i.nil? || list.length < 4
        list.delete_at(i)
      end
    end

    # Makes the hole. Call inside an operation.
    def cut(floor, frame, found)
      ents, tr = floor[:ents], floor[:tr]
      back = tr.inverse
      levels = [floor[:top], floor[:under]].uniq
      put = lambda { |p, z| q = Builder.pt(p[0], p[1], 0).transform(frame); Geom::Point3d.new(q.x, q.y, z * MM).transform(back) }
      home = frame.inverse * tr
      mid = lambda { |f| p = spot(f).transform(home); [p.x.to_f / MM, p.y.to_f / MM] }
      look = [floor[:face].material, floor[:face].back_material]
      made = found[:loops].flat_map do |l|
        rings = levels.map { |z| l.map { |p, _| put[p, z] } }
        rings.flat_map { |r| ents.add_edges(*r, r[0]).to_a } + (rings[1] ? rings[0].zip(rings[1]).map { |a, b| ents.add_line(a, b) } : [])
      end.compact.uniq
      # An opening at the edge of the floor does not divide its faces, so there they are made again without it.
      if found[:loops].any? { |l| l.any? { |_, open| open } }
        [floor[:face], floor[:other]].compact.zip(found[:rest]) { |f, rest| again(ents, f, rest, put, height(f, tr) / MM, tr) }
      else
        within(ents, found[:loops], levels, put, tr, mid)
      end
      walls(ents, found[:loops], levels, put, look) if levels.length > 1
      # SketchUp can close a ring of lines by itself.
      left = inside_it(ents, found[:loops], levels, tr, mid)
      ents.erase_entities(left) if left.any?
      loose = made.select { |e| e.valid? && e.faces.empty? }
      ents.erase_entities(loose) if loose.any?
      true
    end

    # A hole in the middle. Lines alone do not divide a face from Ruby, but a face laid on it does. Loops that go
    # round to the right are holes that were there already.
    def within(ents, loops, levels, put, tr, mid)
      wide = loops.map { |l| l.map(&:first) }.select { |l| Flat.area(l) > 0 }
      wide.each { |l| levels.each { |z| ents.add_face(l.map { |p| put[p, z] }) } }
      gone = inside_it(ents, loops, levels, tr, mid)
      raise 'SketchUp could not divide that floor, so nothing was changed. Check that its outline is closed, and that it is a group of its own.' if gone.length < levels.length
      ents.erase_entities(gone)
    end

    # The level faces in the opening, and any over a hole inside it that a new face closed.
    def inside_it(ents, loops, levels, tr, mid)
      wide = loops.map { |l| l.map(&:first) }.select { |l| Flat.area(l) > 0 }
      level = ents.grep(Sketchup::Face).select { |f| JNRRailing::Ends.normal(f, tr).z.abs > LEVEL && levels.any? { |z| (height(f, tr) - z * MM).abs < 0.5 * MM } }
      level.select { |f| m = mid[f]; wide.any? { |l| Flat.inside?(m, l) } }
    end

    # What stays of one face, with the same look.
    def again(ents, face, rest, put, z, tr)
      up = JNRRailing::Ends.normal(face, tr).z
      look = [face.material, face.back_material, face.layer]
      ents.erase_entities([face])
      holes, parts = rest.partition { |l| Flat.area(l) < 0 }
      made = parts.map { |l| ents.add_face(l.map { |p| put[p, z] }) }
      holes.each { |l| h = ents.add_face(l.reverse.map { |p| put[p, z] }); ents.erase_entities([h]) if h && h.valid? }
      made.each do |f|
        raise 'SketchUp could not make that floor again, so nothing was changed.' unless f && f.valid?
        f.reverse! if (JNRRailing::Ends.normal(f, tr).z > 0) != (up > 0)
        f.material, f.back_material, f.layer = look
      end
    end

    # The sides of the hole. On an edge of the floor there was a side already, and there it opens.
    def walls(ents, loops, levels, put, look)
      loops.each do |l|
        l.each_index do |i|
          a, (b, open) = l[i - 1][0], l[i]
          m = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2]
          quad = [put[a, levels[0]], put[b, levels[0]], put[b, levels[1]], put[a, levels[1]]]
          c = put[m, (levels[0] + levels[1]) / 2]
          n = (quad[1] - quad[0]) * (quad[2] - quad[0])
          f = ents.add_face(quad)
          f = ents.grep(Sketchup::Face).find { |x| x.normal.parallel?(n) && on?(x, c) } unless f && f.valid?
          next unless f
          if open
            ents.erase_entities([f])
            next
          end
          # It looks into the hole, which is on the left of the line.
          hole = put[Kernel.add(m, Kernel.left(Kernel.sub(b, a))), levels[0]] - put[m, levels[0]]
          f.reverse! if f.normal.dot(hole) < 0
          f.material, f.back_material = look
        end
      end
    end

    # What stands in the way of changing a floor, or nil.
    def trouble(floor)
      return 'This floor is locked. Unlock it first with a right-click.' if floor[:path][0..-2].any? { |e| e.respond_to?(:locked?) && e.locked? }
      n = floor[:path][0..-2].map { |e| e.definition.instances.length }.max.to_i
      "This floor is in the model #{n} times, and all of them would get the hole. Right-click it, choose Make Unique, and try again." if n > 1
    end
  end

  # Point at the floor above a stair and click.
  class OpeningTool
    include Finishing

    def initialize(group) @group = group end

    def update
      return if gone?
      @seen = stamp
      @frame = Headroom.place(@group.model, @group)
      @lay, = Headroom.layout_of(@group.model, @group)
      look_at(@path) if @path
    end

    def title() 'Opening in the floor' end
    def box() ['Extra room at the sides', Opening.side] end
    def points() @lines || [] end
    def take(mm) Opening.side = mm end

    def settings_bar
      [{ id: 'yes', kind: :yes, tip: 'Done', set: -> { close } },
       { id: 'head', kind: :length, label: 'Headroom', value: "#{Headroom.limit.round(1)} mm", tip: 'Room above every step. More makes the opening longer', set: ->(v) { Headroom.limit = v } },
       { id: 'side', kind: :length, label: 'Extra at the sides', value: "#{Opening.side.round(1)} mm", tip: 'Room between the stair and the floor, on both sides', set: ->(v) { Opening.side = v } }]
    end
    def keys() 'Type a number for more room at both sides   Esc = done' end

    def hint
      return @problem if @problem
      return "Click to cut this opening in #{@floor[:name]}. The headroom under it becomes #{Headroom.limit.round} mm." if @floor
      @done || 'Point at the floor or slab above the stair. The opening it needs is shown there.'
    end

    def look_at(path)
      @floor = @found = @lines = @problem = nil
      raise 'This stair is in a component that is used more than once. Work on one that stands by itself.' unless @frame
      floor = Opening.floor(path)
      @found = Opening.loops(@lay, @frame, floor)
      @problem = Opening.trouble(floor)
      @floor = floor unless @problem
      @lines = @found[:loops].flat_map { |l| [floor[:top], floor[:under]].uniq.flat_map { |z| ring(l.map { |p, _| q = Builder.pt(p[0], p[1], 0).transform(@frame); Geom::Point3d.new(q.x, q.y, z * MM) }) } }
    rescue RuntimeError => e
      @problem = e.message
    end

    def onMouseMove(_f, x, y, view)
      return close(view) if gone?
      hit = view.model.raytest(view.pickray(x, y), true)
      path = hit && hit[1]
      return if path == @path && stamp == @seen && (path.nil? || path.last.valid?)
      @path = path
      stamp == @seen ? (path ? look_at(path) : @floor = @lines = @problem = nil) : update
      status
      view.invalidate
    end

    def onLButtonDown(_f, x, y, view)
      @path = nil
      onMouseMove(0, x, y, view)
      return UI.beep unless @floor
      floor, found, frame = @floor, @found, @frame
      done = Builder.operation(view.model, 'Cut the floor opening') { Opening.cut(floor, frame, found) }
      @path = @floor = @lines = @problem = nil
      if done
        @done = 'The opening is cut. Point at another layer, such as a ceiling, to cut that as well. Ctrl+Z undoes it.'
        Panel.say("The opening is cut in #{floor[:name]}. When the stair changes, use this command again for the rest.")
      end
      status
      view.invalidate
    end

    def draw(view) draw_lines(view, @lines || [], @floor ? PINK : RED) end
  end
  OpeningTool.send(:prepend, Native::Coached)
end
