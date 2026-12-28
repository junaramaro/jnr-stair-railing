module JNRStair
  module Builder
    COLORS = { 'mat_tread' => ['JNR Stair tread', [214, 210, 201]], 'mat_riser' => ['JNR Stair riser', [214, 210, 201]],
               'mat_struct' => ['JNR Stair concrete', [186, 182, 173]], 'mat_nosing' => ['JNR Stair nosing', [92, 90, 86]],
               'mat_sup' => ['JNR Stair steel', [70, 74, 79]] }.freeze
    TIMBER = ['JNR Stair timber', [176, 126, 78]].freeze

    module_function

    def pt(x, y, z)
      Geom::Point3d.new(x * MM, y * MM, z * MM)
    end

    # Upright frame at an origin, looking along dir.
    def frame(origin, dir)
      x = Geom::Vector3d.new(dir.x, dir.y, 0)
      x = X_AXIS if x.length < 1e-6
      x = x.normalize
      Geom::Transformation.axes(origin, x, Z_AXIS * x, Z_AXIS)
    end

    # A stair's own frame with any scaling, tilt or mirroring removed.
    def frame_of(group)
      t = group.transformation
      frame(t.origin, t.xaxis)
    end

    def side(q, u, k, width)
      l = Kernel.left(q['d'])
      Kernel.add(Kernel.add(q['s'], q['d'], u), l, k * width / 2)
    end

    def material(model, type, key)
      name = type[key].to_s
      found = name.empty? ? nil : model.materials[name]
      return found if found
      name, rgb = name == TIMBER[0] ? TIMBER : COLORS[key]
      model.materials[name] || model.materials.add(name).tap { |m| m.color = Sketchup::Color.new(*rgb) }
    end

    # Rebuilds many stairs. Copies that still share one definition are built once
    # and stay shared. list: [[group, spec, type], ...]
    def build_all(list)
      list = list.group_by { |_, s, t| [s, t] }.values.flat_map do |alike|
        first = alike[0][0]
        alike.map { |g, s, t| [g.definition == first.definition ? g : link(g, first), s, t] }
      end
      list.group_by { |g, _, _| g.definition }.each_value do |same|
        alike = same.map { |_, s, t| [s, t] }.uniq.length == 1
        if alike && same.length > 1 && same.length == same[0][0].definition.instances.length
          build(*same[0], same.map(&:first))
        else same.each { |x| build(*x) }
        end
      end
    end

    # Replaces a group with another instance of an identical one, so both share their
    # geometry. Its name, place, tag, material and stored settings are kept.
    def link(twin, first)
      model = twin.model
      picked = model.selection.to_a.include?(twin)
      g = twin.parent.entities.add_instance(first.definition, frame_of(twin))
      unless g.is_a?(Sketchup::Group)
        g.erase!
        return twin
      end
      g.name = twin.name
      g.layer = twin.layer
      g.material = twin.material
      g.hidden = twin.hidden?
      (twin.attribute_dictionaries || []).each { |d| d.each_pair { |k, v| g.set_attribute(d.name, k, v) } }
      twin.locked = false if (locked = twin.locked?)
      twin.erase!
      g.locked = true if locked
      model.selection.add(g) if picked
      g
    end

    # Fills the group from its settings. Call inside an operation.
    # shared: every copy to update along with it, when they use one definition.
    def build(group, spec, type, shared = [group])
      model = group.model
      group.make_unique if shared.length == 1
      locked = shared.select(&:locked?)
      locked.each { |g| g.locked = false }
      spec = Kernel.rebalance(spec, type)
      # From now on this stair says for itself whether it makes its last step, whatever happens to the type.
      unless spec['last'] || Kernel.ramp?(type)
        was = group.get_attribute(DICT, 'type_copy')
        spec = spec.merge('last' => { 'on' => Kernel.last?({}, was ? Kernel.clean_type(JSON.parse(was)) : type) })
      end
      plain = Kernel.layout(spec, type)
      lay = Kernel.whole(plain)
      shared.each { |g| g.transformation = frame_of(g) }
      ents = group.entities
      old = ents.grep(Sketchup::Group)
      strips = ents.grep(Sketchup::ComponentInstance).reject { |c| c.definition.get_attribute(DICT, 'piece') }
      other = ents.to_a - old - strips
      ents.erase_entities(other) unless other.empty?
      built = Kernel.built?(type) && !lay['shape']
      pool = old.each_with_object({}) { |g, h| h[g.name] ||= g }
      kept = []
      mats = (COLORS.keys - (type['np'].empty? ? ['mat_nosing'] : []) - (built ? ['mat_struct'] : ['mat_sup'])).each_with_object({}) { |k, h| h[k] = material(model, type, k) }
      sup = built ? Store.shape(model, type, 'sup_np', group) : nil
      across = built ? BuildUp.parts(ents, pool, kept, lay, type, mats, sup) : nil
      (built ? [] : lay['runs']).each_with_index do |q, i|
        prof = Kernel.profile(lay, i, type)
        next unless prof
        g = part(ents, pool, kept, "Run #{i + 1}")
        w = q['w']
        face = g.entities.add_face(prof.map { |u, z| pt(*side(q, u, 1, w), z) })
        l = Kernel.left(q['d'])
        out = Geom::Vector3d.new(l[0], l[1], 0)
        face.pushpull((face.normal % out) > 0 ? -w * MM : w * MM)
        paint(g, mats, Geom::Vector3d.new(q['d'][0], q['d'][1], 0))
      end
      (built ? [] : lay['landings']).each_with_index do |ld, i|
        g = part(ents, pool, kept, ld['last'] ? 'Last step' : "Landing #{i + 1}")
        face = g.entities.add_face(Kernel.landing_plan(lay, i, type).map { |x, y| pt(x, y, ld['z']) })
        face.pushpull(face.normal.z > 0 ? -ld['t'] * MM : ld['t'] * MM)
        BuildUp.curves(g.entities, 0.42) if ld['own'] == 'yes' # no lines across a curved side
        paint(g, mats, nil)
      end
      if lay['first'] && !built
        g = part(ents, pool, kept, 'First step')
        face = g.entities.add_face(lay['first']['poly'].map { |x, y| pt(x, y, 0) })
        face.pushpull(face.normal.z > 0 ? -lay['first']['t'] * MM : lay['first']['t'] * MM)
        paint(g, mats, nil)
      end
      if spec['cut'] && (lines = Kernel.cut_line(lay)).any?
        g = part(ents, pool, kept, 'Cut line')
        g.layer = model.layers['JNR-Stair cut lines'] || model.layers.add('JNR-Stair cut lines')
        lines.each { |l| g.entities.add_edges(l.map { |x, y, z| pt(x, y, z) }) }
      end
      pr = Store.nosing(model, type, group)
      ShapeBuild.parts(ents, pool, kept, lay, type, mats, pr) if lay['shape']
      ge = Store.shape(model, type, 'ge_np', group)
      (built ? [] : Edges.solids(lay, type, ge && ge['pts'])).each do |name, rings|
        g = part(ents, pool, kept, name)
        sweep(g.entities, rings, lay['shape'])
        paint(g, mats, nil, name.start_with?('Ground'))
      end
      ents.erase_entities(old - kept) unless (old - kept).empty?
      # A single riser has nothing to model. The point keeps the stair from vanishing.
      ents.add_cpoint(ORIGIN) if kept.empty? && ents.grep(Sketchup::ComponentInstance).empty?
      Seams.hide(kept) unless built # its parts really are separate pieces
      add_nosings(ents, strips, lay, type, pr, mats['mat_nosing'], across)
      data = { 'schema' => 1, 'spec' => JSON.generate(spec), 'type_copy' => JSON.generate(type), 'host' => JSON.generate(Kernel.host(plain).merge(built ? { 'beside' => Assembled.beside(lay, type, sup) } : {})) }
      shared.each do |g|
        { 'np' => pr, 'ge_np' => ge, 'sup_np' => sup }.each { |k, v| v ? g.set_attribute(DICT, Store::SHAPES[k], JSON.generate(v)) : g.delete_attribute(DICT, Store::SHAPES[k]) }
        data.each { |k, v| g.set_attribute(DICT, k, v) }
        g.set_attribute(DICT, 'rev', g.get_attribute(DICT, 'rev').to_i + 1)
      end
      group.definition.description = "JNR #{lay['ramp'] ? 'Ramp' : 'Stair'}, type #{spec['type']}"
      JNRStairRailing::Ifc.stair(group, lay['ramp'])
      locked.each { |g| g.locked = true }
      plain
    end

    # Reuses the part's group from last time. Making new ones on every edit would
    # leave old definitions behind and slowly make the file heavier.
    def part(ents, pool, kept, name)
      g = pool[name]
      if g
        g.make_unique
        g.locked = false if g.locked?
        g.transformation = Geom::Transformation.new
        g.entities.clear!
      else
        g = JNRStairRailing.new_group(ents)
        g.name = name
      end
      kept << g
      g
    end

    # One strip is modelled once and repeated, however many steps there are.
    # across: gives from where to where the steps of a run go, counted from its middle. Nil is the whole width.
    def add_nosings(ents, strips, lay, type, pr, mat, across = nil)
      spots = pr ? Kernel.nosings(lay) : []
      if spots.empty?
        ents.erase_entities(strips) unless strips.empty?
        return
      end
      loops = Profile.placed(pr, type['np_anchor'], type['np_x'], type['np_y'])
      # Along the open sides too, where asked. A stringer closes its side.
      sides = %w[left right].map { |k| type["nos_#{k}"] && !(across && type["sup_#{k}"] == 'stringer') }
      # At a landing the strip only runs along the front, as the next run may start right beside it.
      groups = spots.group_by { |i, u, _| q = lay['runs'][i]; round = sides.any? && u < q['len'] - 1; a, b = across ? across.call(lay['runs'][i]) : [-q['w'] / 2, q['w'] / 2]; [a, b - a, round] }
      # With more than one kind, each has a strip of its own.
      if groups.length > 1 && strips.any?
        ents.erase_entities(strips)
        strips = []
      end
      groups.each do |(from, w, round), list|
        key = JSON.generate([loops, w, type['mat_nosing']] + (round ? [sides, lay['going']] : []))
        d = strip_for(ents, strips, key) do |x|
          round ? strip_round(x.entities, loops, w, mat, sides, lay['going']) : strip(x.entities, loops, w, mat)
          title(x, "#{type['np'] =~ /nosing/i ? '' : 'Nosing '}#{type['np']}, #{w.round} long")
        end
        list.each_with_index do |(i, u, z), n|
          q = lay['runs'][i]
          l = Kernel.left(q['d'])
          a = Kernel.add(side(q, u, 0, w), l, from)
          tr = Geom::Transformation.axes(pt(a[0], a[1], z), Geom::Vector3d.new(l[0], l[1], 0), Geom::Vector3d.new(-q['d'][0], -q['d'][1], 0), Z_AXIS)
          s = strips[n]
          if s
            s.definition = d unless s.definition == d
            s.transformation = tr
          else
            ents.add_instance(d, tr)
          end
        end
        extra = strips[list.length..-1] || []
        ents.erase_entities(extra) unless extra.empty?
        strips = []
      end
    end

    # The component for a strip: the one that is there, one made before, or a new one that the block fills.
    def strip_for(ents, strips, key)
      defs = ents.model.definitions
      d = strips.any? ? strips.first.definition : nil
      return d if d && d.get_attribute(DICT, 'strip') == key
      own = d && d.instances.length == strips.length
      found = defs.find { |x| x.get_attribute(DICT, 'strip') == key && x.instances.any? }
      return found if found
      d = defs.find { |x| x.get_attribute(DICT, 'strip') && x.instances.empty? } || defs.add('Nosing') unless own
      d.entities.clear!
      yield d
      d.set_attribute(DICT, 'strip', key)
      d
    end

    # A strip along the front that goes on along the sides, mitred at the corners.
    def strip_round(ents, loops, w, mat, sides, deep)
      line = [[0.0, 0.0]]
      line << [0.0, -deep] if sides[1]
      line.unshift([w, 0.0])
      line.unshift([w, -deep]) if sides[0]
      made = ShapeBuild.swept('Nosing', line.map { |p| p + [0.0] }, loops, 'mat_nosing')
      return strip(ents, loops, w, mat) if made.empty?
      made.each { |_, solid, _| SlabBuild.sweep(ents, solid, mat) }
    end

    # A readable name for the Outliner and parts lists.
    def title(defn, name)
      return if defn.name.sub(/#\d+\z/, '') == name
      defn.name = defn.model.definitions.unique_name(name)
    end

    def strip(ents, loops, width, mat)
      face = ents.add_face(loops[0].map { |x, y| pt(0, x, y) })
      loops[1..-1].each do |h|
        inner = ents.add_face(h.map { |x, y| pt(0, x, y) })
        inner.erase! if inner && inner.valid?
      end
      face = ents.grep(Sketchup::Face).max_by(&:area)
      face.pushpull(face.normal.x > 0 ? width * MM : -width * MM)
      ents.grep(Sketchup::Face).each { |f| f.material = mat }
      # Hide the small lines along curved fronts.
      ents.grep(Sketchup::Edge).each do |e|
        next unless e.faces.length == 2 && e.line[1].x.abs > 0.99
        e.soft = e.smooth = true if e.faces[0].normal.angle_between(e.faces[1].normal) < 0.6
      end
    end

    # Flat faces between the rings, then a cap on each end.
    # curved: hide the lines across it where it only turns a little.
    def sweep(ents, rings, curved = false)
      faces = Edges.faces(rings)
      n = rings[0].length
      mesh = Geom::PolygonMesh.new(rings.length * n, faces.length)
      faces.drop(2).each { |f| mesh.add_polygon(*f.map { |p| mesh.add_point(pt(*p)) }) }
      ents.fill_from_mesh(mesh, true, 0)
      faces.first(2).each { |f| cap(ents, f) }
      return unless curved
      ents.grep(Sketchup::Edge).each do |e|
        e.soft = e.smooth = true if e.faces.length == 2 && e.faces[0].normal.angle_between(e.faces[1].normal) < 0.42
      end
    end

    # An end face, turned to face out.
    def cap(ents, f)
      cap = ents.add_face(f.map { |p| pt(*p) })
      return unless cap
      want = f.each_index.map { |i| a, b = f[i - 1], f[i]; [(a[1] - b[1]) * (a[2] + b[2]), (a[2] - b[2]) * (a[0] + b[0]), (a[0] - b[0]) * (a[1] + b[1])] }
      want = [0, 1, 2].map { |k| want.map { |v| v[k] }.inject(:+) }
      cap.reverse! if cap.normal.x * want[0] + cap.normal.y * want[1] + cap.normal.z * want[2] < 0
    end

    def paint(g, mats, dir, buried = false)
      g.entities.grep(Sketchup::Face).each do |f|
        n = f.normal
        key = if buried then 'mat_struct'
              elsif n.z > 0.7 then 'mat_tread'
              elsif dir && (n % dir) < -0.5 && n.z.abs < 0.5 then 'mat_riser'
              else 'mat_struct'
              end
        f.material = mats[key]
      end
    end

    def create(model, spec, type, tr)
      mark = Store.next_mark(model, Kernel.ramp?(type) ? 'RP' : 'ST')
      g = JNRStairRailing.new_group(model.active_entities)
      g.entities.add_cpoint(ORIGIN) # an empty group would be removed
      g.name = mark
      g.layer = model.layers['JNR-Stairs'] || model.layers.add('JNR-Stairs')
      g.transformation = tr
      build(g, spec, type)
      g
    end

    # Runs the block as one undo step. Any failure leaves the model as it was.
    def operation(model, name, join = false)
      join ? model.start_operation(name, true, false, true) : model.start_operation(name, true)
      result = yield
      model.commit_operation
      result
    rescue StandardError => e
      # Cancelling a step that was joined to the one before would cancel that one as well, and
      # take back what the user just did. So it is closed as it is.
      join ? model.commit_operation : model.abort_operation
      join ? JNRStair.log(e) : JNRStair.report(e)
      nil
    end
  end
end
