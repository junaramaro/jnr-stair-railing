module JNRStair
  # Puts an assembled stair in the model. The maths is in Assembled.
  module BuildUp
    module_function

    # Called by Builder.build. => from where to where the steps go across, for nosing strips.
    def parts(ents, pool, kept, lay, type, mats, prof)
      made = Assembled.parts(lay, type, prof)
      concrete = nil
      mat = lambda { |k| mats[k] || (concrete ||= Builder.material(ents.model, type, k)) }
      made[:plates].each do |name, outline, z, t, m|
        g = Builder.part(ents, pool, kept, name)
        face = g.entities.add_face(outline.map { |x, y| Builder.pt(x, y, z) })
        face.pushpull(face.normal.z > 0 ? -t * MM : t * MM)
        curves(g.entities, 0.42) if outline.length > 8
        g.entities.grep(Sketchup::Face).each { |f| f.material = mat[m] }
      end
      made[:solids].each do |name, faces, m, hide, _|
        g = Builder.part(ents, pool, kept, name)
        faces.each { |f| Builder.cap(g.entities, f) }
        g.entities.grep(Sketchup::Face).each { |f| f.material = mat[m] }
        curves(g.entities, 0.42)
        Seams.apply(g.entities, hide) unless hide.empty?
      end
      made[:pieces].each do |name, shape, wide, m, flush, places|
        d = piece(ents.model, name, shape, wide, mat[m], flush)
        places.each do |at, way|
          l = Kernel.left(way)
          ents.add_instance(d, Geom::Transformation.axes(Builder.pt(*at), Geom::Vector3d.new(way[0], way[1], 0), Geom::Vector3d.new(l[0], l[1], 0), Z_AXIS))
        end
      end
      s = Assembled.sizes(lay, type, prof)
      lambda { |q| Assembled.span(lay, s, q) }
    end

    # Equal treads, risers and brackets share one component, modelled at its true size.
    def piece(model, name, shape, wide, mat, flush)
      key = JSON.generate([name, shape, wide, mat.name, flush])
      defs = model.definitions
      found = defs.find { |d| d.get_attribute(DICT, 'piece') == key }
      return found if found
      d = defs.find { |x| x.get_attribute(DICT, 'piece') && x.instances.empty? } || defs.add(name)
      d.entities.clear!
      d.set_attribute(DICT, 'piece', key)
      size = shape.transpose.map { |c| (c.max - c.min).round }
      Builder.title(d, "#{name} #{wide.round} x #{name == 'Riser' ? size[1] : size[0]}")
      e = d.entities
      f = e.add_face(shape.map { |u, z| Builder.pt(u, -wide / 2, z) })
      f.pushpull(f.normal.y > 0 ? wide * MM : -wide * MM)
      e.grep(Sketchup::Face).each { |x| x.material = mat }
      # A bracket on a plate of its own width makes one flat side with it.
      Seams.apply(e, [-wide / 2, wide / 2].map { |y| [shape[0], shape[-1]].map { |u, z| [u, y, z] } }) if flush && shape.length == 3
      d
    end

    def curves(ents, most)
      ents.grep(Sketchup::Edge).each do |e|
        e.soft = e.smooth = true if e.faces.length == 2 && e.faces[0].normal.angle_between(e.faces[1].normal) < most
      end
    end
  end
end
