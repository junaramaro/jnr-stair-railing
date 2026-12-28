module JNRStairRailing
  # Once in SketchUp 2027, right after much was erased, a new group came back as something else.
  # That one is taken away again and another is asked for.
  def self.new_group(ents)
    odd = []
    20.times do
      g = ents.add_group
      unless g.is_a?(Sketchup::Group)
        odd << g
        next
      end
      ents.erase_entities(odd) unless odd.empty?
      return g
    end
    raise 'SketchUp could not make a new group. Save your model, restart SketchUp and try again.'
  end

  # What is there already, together in one new group.
  def self.wrap(ents, list)
    g = ents.add_group(list)
    raise 'SketchUp could not put these in one group.' unless g.is_a?(Sketchup::Group) && list.all?(&:valid?)
    g
  end

  # What the stair side and the railing side do in the same way.
  module Common
    def log(error)
      puts "#{title}: #{error.class}: #{error.message}\n  #{(error.backtrace || []).first(6).join("\n  ")}"
    end

    def report(error)
      log(error)
      # Our own explanations are only told. A popup is for the unexpected.
      if error.instance_of?(RuntimeError)
        UI.beep
        Window.say("Nothing was changed. #{error.message}")
        return Window.refresh
      end
      UI.messagebox("#{Native::TITLE} could not do that. The model was not changed.\n\n#{Units.text(error.message)}")
    end

    # What can be read as a profile among the things under the cursor: a face, or else lines that no
    # face fills yet, as after two lines were trimmed to a corner. => [face or edge, where it is], or nil.
    def outline_at(view, x, y)
      ph = view.pick_helper
      under = lambda { |kind, *near| ph.do_pick(x, y, *near); (0...ph.count).map { |i| [ph.leaf_at(i), ph.transformation_at(i)] }.find { |e, _| e.is_a?(kind) && (kind == Sketchup::Face || e.faces.empty?) } }
      # A line is thin, so it counts from ten pixels away.
      under.call(Sketchup::Face) || under.call(Sketchup::Edge, 10)
    end

    # The same for what is selected: one face, or an outline that was placed from the panel.
    def outline_in(selection)
      faces = selection.grep(Sketchup::Face)
      return [faces[0], Geom::Transformation.new] if faces.length == 1
      g = selection.length == 1 && selection.first
      return nil unless g.is_a?(Sketchup::Group) && g.name.start_with?('Profile ')
      inside = g.entities.to_a
      return nil unless inside.all? { |e| e.is_a?(Sketchup::Face) || e.is_a?(Sketchup::Edge) }
      faces = inside.grep(Sketchup::Face)
      leaf = faces.length == 1 ? faces[0] : faces.empty? && inside.first
      leaf ? [leaf, g.transformation] : nil
    end

    def outline_lines(hit)
      e, tr = hit
      if e.is_a?(Sketchup::Edge)
        list = begin
          rings(e)
        rescue RuntimeError
          nil # not closed: only what hangs together is shown
        end
        return [list[0], *list[1]].flat_map { |l| l.each_index.flat_map { |i| [l[i - 1], l[i]] } }.map { |p| p.transform(tr) } if list
      end
      (e.is_a?(Sketchup::Face) ? e.edges : e.all_connected.grep(Sketchup::Edge)).flat_map { |x| [x.start.position.transform(tr), x.end.position.transform(tr)] }
    end

    # Ends of lines that lie on each other but are two points to SketchUp, as after a corner was made by
    # trimming. => { point => the one it belongs with }
    def twins(edges)
      count = Hash.new(0)
      edges.each { |e| [e.start, e.end].each { |v| count[v] += 1 } }
      tips = count.select { |_, n| n == 1 }.keys.sort_by { |v| v.position.x.to_f }
      out = {}
      tips.each_with_index do |v, i|
        next if out[v]
        mate = tips[i + 1..-1].take_while { |w| w.position.x.to_f - v.position.x.to_f < 0.02 }.find { |w| out[w].nil? && w.position.distance(v.position).to_f < 0.02 }
        out[v], out[mate] = v, v if mate
      end
      out
    end

    # The corners of the closed line that an edge is part of, in order, or nil when it is open or branches.
    def ring(edge, at, same)
      row = [same.fetch(edge.start, edge.start)]
      e = edge
      loop do
        v = [e.start, e.end].map { |w| same.fetch(w, w) }.find { |w| w != row[-1] }
        return nil if v.nil? || at[v].length != 2 || row.length > 5000
        return row if v == row[0]
        row << v
        e = at[v].find { |x| x != e }
      end
    end

    # Lines that no face fills: the closed line that was picked, with the closed lines inside it as holes.
    # Only reads. => [corners, [corners of a hole, ...]]
    def rings(edge)
      rest = edge.parent.entities.grep(Sketchup::Edge).select { |e| e.faces.empty? }
      same = twins(rest)
      at = Hash.new { |h, k| h[k] = [] }
      rest.each { |e| [e.start, e.end].each { |v| at[same.fetch(v, v)] << e } }
      own = ring(edge, at, same)
      raise 'These lines are not closed yet. Make their ends meet first, without crossings.' unless own && own.length > 2
      done = own.map { |v| [v, true] }.to_h
      all = [own]
      rest.each do |e|
        first = same.fetch(e.start, e.start)
        next if done[first]
        found = ring(e, at, same)
        (found || [first]).each { |v| done[v] = true }
        all << found if found && found.length > 2
      end
      all = all.map { |l| l.map(&:position) }
      o = all[0][0]
      n = all[0].each_with_index.inject(Geom::Vector3d.new(0, 0, 0)) { |t, (p, i)| t + ((p - o) * (all[0][i - 1] - o)) }
      raise 'That shape is too small to use.' if n.length < 1e-9
      n = n.normalize
      flat = lambda { |l| l.all? { |p| ((p - o) % n).abs < 0.002 } }
      raise 'These lines are not flat. Draw the shape on one flat plane.' unless flat[all[0]]
      all = all.select(&flat)
      drop = n.to_a.map(&:abs).each_with_index.max[1]
      seen = lambda { |p| q = p.to_a; q.delete_at(drop); q.map(&:to_f) }
      within = lambda { |l, big| !l.equal?(big) && l.all? { |p| around?(seen[p], big.map(&seen)) } }
      outer = all.find { |l| within[all[0], l] && all.none? { |k| within[l, k] } } || all[0]
      [outer, all.select { |l| within[l, outer] }]
    end

    def around?(p, poly)
      poly.each_index.count do |i|
        a, b = poly[i - 1], poly[i]
        (a[1] > p[1]) != (b[1] > p[1]) && p[0] < (b[0] - a[0]) * (p[1] - a[1]) / (b[1] - a[1]) + a[0]
      end.odd?
    end

    # Reads a face as a profile. An upright face keeps its up direction; one drawn
    # flat on the ground uses the green axis as up.
    def capture(face, tr)
      mm = 1 / 25.4
      outer, holes = face.is_a?(Sketchup::Edge) ? rings(face) : [face.outer_loop.vertices.map(&:position), face.loops.reject(&:outer?).map { |l| l.vertices.map(&:position) }]
      pts = outer.map { |p| p.transform(tr) }
      n = (pts[1] - pts[0]) * (pts[2] - pts[0])
      k = 3
      while n.length < 1e-6 && k < pts.length
        n = (pts[1] - pts[0]) * (pts[k] - pts[0])
        k += 1
      end
      raise 'That face is too small to use.' if n.length < 1e-9
      n = n.normalize
      up = n.z.abs > 0.99 ? Y_AXIS : Z_AXIS
      right = (up * n).normalize
      right = right.reverse if right.x < -1e-6 || (right.x.abs <= 1e-6 && right.y < 0)
      v = n.z.abs > 0.99 ? up : (right * n).normalize
      v = v.reverse if (v % up) < 0
      to2 = lambda { |ps| ps.map { |q| d = q - pts[0]; [(d % right) / mm, (d % v) / mm] } }
      holes = holes.map { |l| to2[l.map { |p| p.transform(tr) }] }
      self::Profile.clean('pts' => to2[pts], 'holes' => holes)
    end
  end
end
