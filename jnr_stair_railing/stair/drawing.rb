module JNRStair
  # A flat drawing of one stair, from above and from the side, with its sizes. Beside the stair, on the floor,
  # ready for LayOut. Made again in the same place when the command is used again.
  module Drawing
    KEY = 'drawing'.freeze unless const_defined?(:KEY, false)
    SIDE = 550.0 # from a drawing to its sizes
    GAP = 1000.0 # between the stair and the drawing, and between its two parts

    module_function

    # ---------- lines, with no SketchUp calls ----------

    # => { :lines => [[[x, y], [x, y]], ...], :sizes => [[from, to, way, distance, text or nil], ...], :box => [[x, y], [x, y]] }
    def plan(lay)
      list = Treads.list(lay)
      edges = {}
      put = lambda { |a, b| k = [a, b].map { |p| p.map { |v| (v * 2).round } }.sort; edges[k] ||= [a, b] unless k[0] == k[1] }
      list.each do |t|
        t[:poly].each_index do |i|
          a, b = t[:poly][i - 1], t[:poly][i]
          d = Kernel.sub(b, a)
          along = lay['ramp'] && t[:name] =~ /\Aramp/ && (Kernel.dot(d, t[:d]).abs < 0.01 * Math.hypot(*d)) && inner?(list, t, a, b)
          put[a, b] unless along
        end
      end
      { lines: edges.values, sizes: plan_sizes(lay), box: box(list.flat_map { |t| t[:poly] }) }
    end

    # A ramp is looked at in pieces. The lines between them are not there.
    def inner?(list, t, a, b)
      m = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2]
      list.any? { |q| !q.equal?(t) && q[:name] == t[:name] && Flat.on_line?(m, q[:poly]) }
    end

    def plan_sizes(lay)
      return [] if lay['shape']
      lay['runs'].select { |q| q['len'] > 1 }.each_with_index.flat_map do |q, i|
        l = Kernel.left(q['d']).map { |v| -v }
        a, b = [q['s'], q['e']].map { |p| Kernel.add(p, l, q['w'] / 2) }
        n = q['n'] - 1
        text = lay['ramp'] || n < 2 ? nil : [n, lay['going']]
        out = [[a, b, l, SIDE, text]]
        c = Kernel.add(q['s'], l, -q['w'] / 2)
        out << [c, a, q['d'].map { |v| -v }, SIDE, nil] if i.zero? || (q['w'] - lay['runs'][i - 1]['w']).abs > 1
        out
      end
    end

    # The side view, unfolded: every run after the other, as if the stair went straight on.
    def section(lay, type)
      return shaped(lay) if lay['shape']
      lay = Kernel.whole(lay)
      type = Under.bodied(lay, type)
      cut = []
      sizes = []
      x = 0.0
      lay['runs'].each_with_index do |q, i|
        q['under'] = 'cut' if type['build'] == 'assembled' && q['under'].nil?
        if (pts = Kernel.profile(lay, i, type))
          cut << pts.map { |u, z| [x + u, z] }
          sizes << [[x, 0.0], [x + q['len'], 0.0], [0.0, -1.0], SIDE, lay['ramp'] || q['n'] < 3 ? nil : [q['n'] - 1, lay['going']]]
        end
        x += q['len']
        l = lay['landings'][i]
        next unless l
        # Its front leans back like the risers below it.
        lean = lay['ramp'] || l['depth'] < 2 * type['nosing'] ? 0.0 : type['nosing']
        front = lean > 0.1 ? [[x + lean, l['z'] - l['t']], [x + lean, l['z'] - lay['riser']]] : [[x, l['z'] - l['t']]]
        cut << [[x, l['z']], [x + l['depth'], l['z']], [x + l['depth'], l['z'] - l['t']]] + front
        sizes << [[x, 0.0], [x + l['depth'], 0.0], [0.0, -1.0], SIDE, nil]
        x += l['depth']
      end
      # Runs and landings are one body, so there are no lines between them.
      lines = Flat.outline(cut).flat_map { |p| p.each_index.map { |k| [p[k - 1], p[k]] } }
      done(lay, lines, sizes, x)
    end

    def shaped(lay)
      x = 0.0
      z = 0.0
      lines = []
      lay['shape'].each do |s|
        d = [s[:depth], 1.0].max
        a, b = [x, s[:top][0]], [x + d, s[:top][1]]
        lines << [[x, z], a] if (a[1] - z).abs > 0.5
        lines << [a, b] << [[x, [s[:low][0], 0.0].max], [x + d, [s[:low][1], 0.0].max]]
        z = b[1]
        x += d
      end
      lines << [[x, [lay['shape'][-1][:low][1], 0.0].max], [x, z]]
      done(lay, lines, [[[0.0, 0.0], [x, 0.0], [0.0, -1.0], SIDE, nil]], x)
    end

    def done(lay, lines, sizes, x)
      sizes << [[x, 0.0], [x, lay['height']], [1.0, 0.0], 1100.0, lay['ramp'] ? nil : [lay['count'], lay['riser']]]
      top = lines.flatten(1).map(&:last).max
      # The last riser goes up to the floor above.
      lines << [[x, top], [x, lay['height']]] if lay['height'] - top > 1
      lines << [[x, lay['height']], [x + 300.0, lay['height']]] << [[-300.0, 0.0], [x + 300.0, 0.0]]
      { lines: lines, sizes: sizes, box: box(lines.flatten(1)) }
    end

    def box(pts) [0, 1].map { |k| pts.map { |p| p[k] }.min }.zip([0, 1].map { |k| pts.map { |p| p[k] }.max }).transpose end

    # ---------- in the model ----------

    def drawing?(e) e.is_a?(Sketchup::Group) && e.valid? && !e.get_attribute(DICT, KEY).nil? end

    def of(model, stair) Store.groups(model).find { |g| drawing?(g) && g.parent == stair.parent && g.get_attribute(DICT, KEY) == stair.persistent_id.to_s } end

    def make(stair)
      model = stair.model
      lay, type = Headroom.layout_of(model, stair)
      raise 'Finish this stair first. Then it can be drawn.' if lay['placed'] < lay['count'] && lay['shape'].nil?
      parts = [['Plan', plan(lay)], ['Section', section(lay, type)]]
      old = of(model, stair)
      g = Builder.operation(model, old ? 'Draw the stair again' : 'Plan and section drawing') { build(model, stair, parts, old) }
      return unless g
      model.selection.clear
      model.selection.add(g)
      Panel.say("#{g.name} is #{old ? 'drawn again in the same place' : 'on the floor beside the stair'}. Look at it from above, or put it in LayOut. When the stair changes, use the command again.")
      g
    end

    def build(model, stair, parts, g)
      if g.nil?
        g = JNRStairRailing.new_group(stair.parent.entities)
        g.entities.add_cpoint(ORIGIN)
        f = Builder.frame_of(stair)
        # Beside the stair, on the right of where it starts, clear of all of it.
        b = parts[0][1][:box]
        g.transformation = f * Geom::Transformation.new([0.0, (b[0][1] - b[1][1] - GAP - 1200) * MM, 0.0])
      end
      locked = g.locked?
      g.locked = false if locked
      g.make_unique
      g.entities.clear!
      g.entities.add_cpoint(ORIGIN)
      g.name = "#{stair.name} drawing"
      g.layer = model.layers['JNR-Drawings'] || model.layers.add('JNR-Drawings')
      y = 0.0
      parts.each_with_index do |(name, d), i|
        one = JNRStairRailing.new_group(g.entities)
        one.name = name
        y -= d[:box][1][1] - parts[0][1][:box][0][1] + GAP + 3 * SIDE if i > 0
        # Lines first, at the place itself, so that sizes can hold on to them.
        at = lambda { |p| Builder.pt(p[0], p[1] + y, 0) }
        lines(one.entities, d[:lines], at)
        d[:sizes].each { |s| size(one.entities, s, at) }
        t = d[:box]
        one.entities.add_text("#{stair.name} #{name.downcase}", at[[t[0][0], t[1][1] + SIDE + 350]]) if one.entities.respond_to?(:add_text)
      end
      marks = g.entities.grep(Sketchup::ConstructionPoint)
      g.entities.erase_entities(marks) if marks.any?
      g.set_attribute(DICT, KEY, stair.persistent_id.to_s)
      g.locked = true if locked
      g
    end

    def lines(ents, list, at)
      list.each { |a, b| p, q = at[a], at[b]; ents.add_edges(p, q) if p.distance(q) > 0.01 }
    end

    # A size with what it is made of, such as 9 x 280 = 2520.
    def size(ents, s, at)
      a, b, way, far, parts = s
      p, q = at[a], at[b]
      return if p.distance(q) < 1 * MM || !ents.respond_to?(:add_dimension_linear)
      off = Geom::Vector3d.new(way[0] * far * MM, way[1] * far * MM, 0)
      d = ents.add_dimension_linear(p, q, off)
      d.text = "#{parts[0]} x #{JNRStairRailing::Units.text("#{parts[1].round(1)} mm")} = <>" if parts && d
    end
  end
end
