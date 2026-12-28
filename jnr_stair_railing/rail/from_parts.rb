module JNRRailing
  # Makes a railing type from parts the user modelled and selected. Reads them, lets Parts say what they are, and
  # saves the profiles, components and type. The parts themselves are not changed.
  module FromParts
    FACES = 20_000 # faces in one part, more would take long on a slow computer
    MANY = 600     # parts
    HOW = 'Model one straight, level piece of railing, with its rails, posts, and balusters or a panel. Select all of it, and choose this again.'.freeze

    module_function

    def ours?(e) Store.railing?(e) || Store.stair?(e) || JNRStair::SlabBuild.edge?(e) end
    def box?(e) e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance) end

    # Whether a selection looks like the parts of a railing, for the right-click menu. Quick, as it looks at sizes only.
    def like?(list)
      return false if list.empty? || list.length > MANY || list.any? { |e| !box?(e) || ours?(e) }
      list = inner(list[0]).select { |e| box?(e) } if list.length == 1
      return false if list.length < 2 || list.any? { |e| ours?(e) }
      s = list.map { |e| b = e.bounds; [Math.hypot(b.width.to_f, b.height.to_f), b.depth.to_f] }
      s.any? { |w, h| w > 12 && w > h * 3 } && s.any? { |w, h| h > 12 && (h > w * 2 || w > 12) }
    end

    def inner(e) e.definition.entities.to_a.reject { |x| x.respond_to?(:hidden?) && x.hidden? } end

    def make(model)
      list = model.selection.to_a
      return example(model) if list.empty?
      return Panel.say('This is a JNR railing already. To make a type of it, press Save as new type in the panel.') if list.length == 1 && Store.railing?(list[0])
      raise 'A stair, ramp or railing of this plugin is selected too. Select only the parts you modelled yourself.' if list.any? { |e| ours?(e) }
      parts = gather(list)
      look = model.active_view.camera.direction
      found = Parts.read(parts, [look.x, look.y])
      name = Panel.free_name(Store.types(model), 'Railing from parts')
      done = Builder.operation(model, 'Railing type from parts') { save(model, found, name) }
      return unless done
      Panel.name_next!
      JNRRailing.draft(model)['type'] = name
      model.selection.clear
      Panel.refresh
      ask(found, name) ? JNRRailing.start_draw : Panel.show
      name
    end

    # For whoever has nothing modelled yet: a simple piece to change. All balusters are one component, and so are the
    # posts, so changing one changes all.
    def example(model)
      yes = UI.messagebox("To make a railing type of your own, model one straight, level piece of railing and select it: its posts, rails, and balusters or a panel.\n\nPut a simple example in the model to start from?\n\nChange its parts as you like. All posts are one component, and so are all balusters. Then select all of it and choose this again.", MB_YESNO) == IDYES
      return unless yes
      at = spot(model)
      made = Builder.operation(model, 'Example railing') do
        mat = Builder.material(model, Builder::TIMBER[0])
        post, bar = [['Example post', 90.0, 1000.0], ['Example baluster', 35.0, 740.0]].map { |n, w, h| d = model.definitions.add(model.definitions.unique_name(n)); block(d.entities, -w / 2, -w / 2, w, w, h); d }
        put = lambda { |d, x, z| i = model.active_entities.add_instance(d, at * Geom::Transformation.new(Builder.pt([x, 0.0, z]))); i.material = mat; i }
        list = [0.0, 1200.0].map { |x| put[post, x, 0.0] } + (1..9).map { |k| put[bar, k * 120.0, 120.0] }
        list + [[60.0, 40.0, 860.0], [40.0, 30.0, 90.0]].map do |w, h, z|
          g = JNRStairRailing.new_group(model.active_entities)
          block(g.entities, 0.0, -w / 2, 1200.0, w, h)
          g.transformation = at * Geom::Transformation.new(Builder.pt([0.0, 0.0, z]))
          g.material = mat
          g
        end
      end
      return unless made
      model.selection.clear
      made.each { |e| model.selection.add(e) }
      Panel.say('Here is an example, and it is selected. Change its parts, or choose Railing type from selected parts right away.')
      nil
    end

    # Beside what is in the model already, on its ground.
    def spot(model)
      b = model.respond_to?(:bounds) ? model.bounds : nil
      Geom::Transformation.new(b.nil? || b.empty? || model.active_path ? ORIGIN : Geom::Point3d.new(b.min.x, b.min.y - 1500 * MM, 0))
    end

    def block(ents, x, y, a, b, c)
      f = ents.add_face([[x, y], [x + a, y], [x + a, y + b], [x, y + b]].map { |q| Builder.pt([q[0], q[1], 0.0]) })
      f.pushpull(f.normal.z > 0 ? c * MM : -c * MM)
    end

    def ask(found, name)
      text = "New railing type: #{name}\n\nMade from #{Parts.told(found).join('; ')}."
      text += "\n\nGood to know:\n#{found[:notes].map { |n| "- #{n}" }.join("\n")}" if found[:notes].any?
      UI.messagebox(JNRStairRailing::Units.text("#{text}\n\nYour own parts were not changed. The panel shows the type, and there you can change anything.\n\nDraw a railing with it now?"), MB_YESNO) == IDYES
    end

    # ---------- reading ----------

    # Groups are opened, and components stay whole, as a baluster or post is often one. A single thing that holds
    # everything is always opened.
    def gather(list)
      from = Geom::Transformation.new
      8.times do
        break unless list.length == 1 && box?(list[0]) && inner(list[0]).any? { |x| box?(x) }
        from *= list[0].transformation
        list = inner(list[0])
      end
      @seen = {}
      @count = 0
      out = []
      collect(list, from, out, nil, 0)
      raise HOW if out.empty?
      out
    ensure
      @seen = nil
    end

    def collect(list, tr, out, mat, deep)
      raise 'A stair, ramp or railing of this plugin is among the parts. Take it out of the group first.' if list.any? { |e| ours?(e) }
      loose = list.select { |e| e.is_a?(Sketchup::Face) && !e.hidden? }
      islands(loose).each { |fs| add(out, tr, fs, mat) } if loose.any?
      list.select { |e| box?(e) && !(e.respond_to?(:hidden?) && e.hidden?) }.each do |e|
        at = tr * e.transformation
        paint = e.material ? e.material.name : mat
        kids = inner(e)
        if e.is_a?(Sketchup::Group) && deep < 8 && !upright?(e) then collect(kids, at, out, paint, deep + 1)
        else whole(out, at, e, paint)
        end
      end
    end

    # A group that is one thin upright thing, such as a post with its cap and base.
    def upright?(e)
      b = e.bounds
      return false unless inner(e).any? { |x| box?(x) }
      b.depth.to_f > 3 * [b.width.to_f, b.height.to_f].max
    end

    # Faces that hang together, so parts that were drawn loose are told apart.
    def islands(faces)
      home = {}
      faces.each { |f| f.edges.each { |e| (home[e.persistent_id] ||= []) << f } }
      left = faces.map { |f| [f.persistent_id, f] }.to_h
      out = []
      until left.empty?
        todo = [left.shift[1]]
        set = []
        while (f = todo.pop)
          set << f
          f.edges.each { |e| home[e.persistent_id].each { |x| (y = left.delete(x.persistent_id)) && todo << y } }
        end
        out << set
      end
      out
    end

    def add(out, tr, faces, mat)
      many(faces.length)
      own = faces.map { |f| f.material && f.material.name }.compact.group_by { |n| n }.max_by { |_, l| l.length }
      out << { key: "loose #{out.length}", at: [0.0, 0.0, 0.0], faces: faces.map { |f| loops(f, tr) }, mat: own ? own[0] : mat, src: [faces, tr] }
    end

    # Equal ones that are turned the same way have the same faces, each at its own place.
    def whole(out, tr, e, mat)
      o = ORIGIN.transform(tr)
      key = [e.definition, sides(tr).flatten.map { |v| v.round(4) }]
      got = @seen[key] ||= begin
        turn = Geom::Transformation.new([-o.x.to_f, -o.y.to_f, -o.z.to_f]) * tr
        paint = []
        faces = deep_faces(e.definition.entities, turn, paint, 0)
        [faces, paint.group_by { |n| n }.max_by { |_, l| l.length }]
      end
      return if got[0].empty?
      out << { key: key, at: [o.x, o.y, o.z].map { |v| v.to_f / MM }, faces: got[0], mat: mat || (got[1] && got[1][0]), name: e.name.to_s.empty? ? e.definition.name.sub(/#\d+\z/, '') : e.name, src: [e, tr] }
      raise "That is more than #{MANY} parts. Select one straight piece, between two or three posts." if out.length > MANY
    end

    # Where the three axes of a thing point, with their lengths when it was scaled.
    def sides(tr)
      o = ORIGIN.transform(tr)
      [[1, 0, 0], [0, 1, 0], [0, 0, 1]].map { |p| q = Geom::Point3d.new(*p).transform(tr); [q.x - o.x, q.y - o.y, q.z - o.z].map(&:to_f) }
    end

    def many(n)
      @count += n
      raise 'These parts have too many faces to read. Select fewer of them, or simpler ones.' if @count > FACES * 3
    end

    def deep_faces(ents, tr, paint, deep)
      out = ents.grep(Sketchup::Face).map { |f| paint << f.material.name if f.material; loops(f, tr) }
      many(out.length)
      return out if deep > 8
      (ents.grep(Sketchup::Group) + ents.grep(Sketchup::ComponentInstance)).each { |g| out.concat(deep_faces(g.definition.entities, tr * g.transformation, paint, deep + 1)) unless g.hidden? }
      out
    end

    def loops(f, tr) f.loops.map { |l| l.vertices.map { |v| p = v.position.transform(tr); [p.x, p.y, p.z].map { |c| c.to_f / MM } } } end

    # ---------- saving ----------

    # Names for the profiles and components, and the type that uses them. Tried out on a short line before it is kept.
    def save(model, found, name)
      JNRRailing.keep_types(model)
      real = {}
      all = Store.profiles(model)
      found[:shapes].each do |ref, pr|
        word = ref[/\A\w+/]
        # One that is there already, unless its name says that it is something else.
        same = all.keys.find { |k| Parts.alike?(all[k], pr) && (k.start_with?(word) || k !~ /\A(Rail|Post|Bar|Cable)\b/ || (word == 'Rail' && k.start_with?('Cable'))) }
        unless same
          same = Panel.free_name(all, Parts.label(pr, word))
          all[same] = pr
        end
        real[ref] = same
      end
      Store.save_profiles(model, all.reject { |k, v| Profile.starters[k] == v })
      found[:comps].each { |ref, list| real[ref] = component(model, list, found[:dir], "#{ref[/\A\w+/].sub('Bar', 'Baluster')} from parts") }
      swap = lambda { |h| h.map { |k, v| [k, %w[shape comp mid_shape mid_comp].include?(k) ? real[v] || v : v] }.to_h }
      t = found[:type]
      t = t.merge('rails' => t['rails'].map(&swap), 'post' => swap[t['post']], 'fill' => swap[t['fill']])
      t['bal'] = t['bal'].merge('parts' => t['bal']['parts'].map(&swap)) if t['bal']['parts']
      # Rails without a colour get that of a type, so components of the user's own without one get it too.
      { 'post' => t['post']['comp'].to_s + t['post']['mid_comp'].to_s, 'bal' => (t['bal']['parts'] || []).any? { |q| q['comp'] } }.each { |k, own| t[k] = t[k].merge('mat' => Builder::COLOR[0]) if own && own != '' && t[k]['mat'].to_s.empty? }
      # If such a component is ever deleted, there is still a plain post.
      %w[comp mid_comp].zip(%w[shape mid_shape]).each { |c, s| (n = t['post'][c].to_s) != '' && t['post'][s] = Store.component(model, n).bounds.width.to_f / MM > 70 ? 'Post timber 90' : 'Post square 50' }
      type = Kernel.clean_type(t)
      try(model, type)
      Store.save_types(model, Store.types(model).merge(name => type))
      true
    end

    def try(model, type)
      long = [type['post']['max'] * 1.5, 2000.0].max
      Kernel.layout(Kernel.drawn_path([[0.0, 0.0, 0.0], [long, 0.0, 0.0]], false), false, 1, Store.drawn(model, type), Store.sizes(model, type))
    end

    # The user's own component when it stands straight with its red axis along the railing. Anything else is put
    # in a new one, turned that way.
    def component(model, list, dir, wish)
      e, tr = list[0][:part][:src]
      if list.length == 1 && e.is_a?(Sketchup::ComponentInstance) && e.definition.get_attribute(DICT, 'part').nil?
        want = [[dir[0], dir[1], 0.0], [-dir[1], dir[0], 0.0], [0.0, 0.0, 1.0]]
        return e.definition.name if sides(tr).flatten.zip(want.flatten).all? { |a, b| (a - b).abs < 0.001 }
      end
      d = model.definitions.add(model.definitions.unique_name(wish))
      back = Geom::Transformation.axes(ORIGIN, Geom::Vector3d.new(dir[0], dir[1], 0), Geom::Vector3d.new(-dir[1], dir[0], 0), Geom::Vector3d.new(0, 0, 1)).inverse
      u, v, z = list[0][:lo]
      at = Builder.pt([u * dir[0] + v * dir[1], u * dir[1] - v * dir[0], z])
      back *= Geom::Transformation.new([-at.x.to_f, -at.y.to_f, -at.z.to_f])
      list.each { |q| copy(d.entities, q[:part], back) }
      raise 'A post or baluster could not be copied. Make it a component yourself, and choose it in the panel.' if d.bounds.empty?
      d.name
    end

    def copy(ents, part, back)
      e, tr = part[:src]
      if e.is_a?(Array)
        e.each do |f|
          rings = f.loops.sort_by { |l| l.outer? ? 0 : 1 }.map { |l| l.vertices.map { |v| v.position.transform(tr).transform(back) } }
          face = ents.add_face(rings[0])
          next unless face
          face.material = f.material
          rings.drop(1).each { |r| (h = ents.add_face(r)) && h.erase! }
        end
        return
      end
      i = ents.add_instance(e.definition, back * tr)
      i.material = e.material
      # Its parts are taken out of their groups, as SketchUp measures a turned group too large.
      todo = [i]
      200.times { break if todo.empty?; todo.concat((todo.pop.explode || []).select { |x| box?(x) }) }
    end
  end
end
