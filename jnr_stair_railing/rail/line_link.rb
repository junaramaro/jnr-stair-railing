module JNRRailing
  # Railings along drawn lines. Finds the lines in a selection, and keeps a railing on its line
  # when that is moved, bent, made longer or divided later.
  module LineLink
    module_function

    # Every separate line in some edges, as { pts:, closed:, edges: }. Where three or more meet,
    # each branch is a line of its own.
    def lines(edges)
      at = Hash.new { |h, k| h[k] = [] }
      same = JNRRailing.twins(edges)
      tip = lambda { |v| same.fetch(v, v) }
      edges.each { |e| [e.start, e.end].each { |v| at[tip[v]] << e } }
      left = edges.dup
      out = []
      walk = lambda do |v, e|
        first = v
        list = [v]
        used = []
        while e
          used << e
          left.delete(e)
          v = tip[tip[e.start] == v ? e.end : e.start]
          list << v
          break if v == first || at[v].length != 2
          e = at[v].find { |x| left.include?(x) }
        end
        closed = list.length > 3 && list[0] == list[-1]
        list.pop if closed
        out << { pts: list.map(&:position), closed: closed, edges: used }
      end
      at.each_key { |v| at[v].each { |e| walk.call(v, e) if left.include?(e) } if at[v].length != 2 }
      walk.call(tip[left[0].start], left[0]) until left.empty?
      out
    end

    # The edges to follow in a selection: the lines, or the outline of the faces taken together.
    def chosen(list)
      faces = list.grep(Sketchup::Face)
      return list.grep(Sketchup::Edge) if faces.empty?
      count = Hash.new(0)
      faces.each { |f| f.outer_loop.edges.each { |e| count[e] += 1 } }
      count.select { |_, n| n == 1 }.keys
    end

    def mm(p) p.to_a.first(3).map { |v| (v.to_f / MM).round(3) } end

    def link(line) { 'ids' => line[:edges].map(&:persistent_id), 'seen' => line[:pts].map { |p| mm(p) }, 'closed' => line[:closed] } end

    # Where the line of a railing is now. => a line, :same, or nil when it is gone.
    def now(model, g, src)
      l = src['line']
      return nil if src['self'] != g.persistent_id.to_s # a copy stands on its own
      home = g.parent
      edges = l['ids'].map { |id| model.find_entity_by_persistent_id(id) }
      seen = l['seen'] + (l['closed'] ? [l['seen'][0]] : [])
      real = edges.select { |e| e.is_a?(Sketchup::Edge) && e.valid? && e.parent == home }
      # A line that was trimmed can come back as another one. What is left of it lies where it was.
      edges = real.length == edges.length ? real : (real + left_of(home, seen)).uniq
      return nil if edges.empty?
      # An edge that was divided is only part of what it was. The rest lies on the old line.
      loop do
        more = edges.flat_map { |e| [e.start, e.end] }.uniq.flat_map(&:edges).uniq.select { |e| !edges.include?(e) && over?(e, seen) }
        break if more.empty?
        edges += more
      end
      found = lines(edges)
      return nil unless found.length == 1
      line = found[0]
      pts = line[:pts].map { |p| mm(p) }
      return nil if line[:closed] != l['closed']
      if line[:closed]
        i = pts.each_index.min_by { |k| Kernel.len(Kernel.sub(pts[k], seen[0])) }
        pts = pts.rotate(i)
        pts = [pts[0]] + pts[1..-1].reverse if pts.length == l['seen'].length && far(pts, l['seen']) > far([pts[0]] + pts[1..-1].reverse, l['seen'])
      elsif Kernel.len(Kernel.sub(pts[0], seen[0])) + Kernel.len(Kernel.sub(pts[-1], seen[-1])) > Kernel.len(Kernel.sub(pts[0], seen[-1])) + Kernel.len(Kernel.sub(pts[-1], seen[0]))
        pts.reverse!
      end
      return :same if pts.length == l['seen'].length && far(pts, l['seen']) < 0.05
      { pts: pts, link: { 'ids' => edges.map(&:persistent_id), 'seen' => pts, 'closed' => line[:closed] } }
    end

    # Whether an edge lies on the old line.
    def over?(e, seen)
      a, b = mm(e.start.position), mm(e.end.position)
      m = 3.times.map { |k| (a[k] + b[k]) / 2 }
      [a, b, m].all? { |p| seen.each_cons(2).any? { |x, y| on?(p, x, y) } }
    end

    # With the rest of a curve that was drawn again and made longer.
    def left_of(home, seen)
      home.entities.grep(Sketchup::Edge).select { |e| over?(e, seen) }.flat_map { |e| e.curve ? e.curve.edges : [e] }.uniq
    end

    def far(a, b) a.zip(b).map { |p, q| Kernel.len(Kernel.sub(p, q)) }.max end

    def on?(p, a, b)
      v = Kernel.sub(b, a)
      n = Kernel.dot(v, v)
      return false if n < 1e-6
      t = Kernel.dot(Kernel.sub(p, a), v) / n
      t > -1e-4 && t < 1.0001 && Kernel.len(Kernel.sub(p, Kernel.add(a, v, t))) < 1
    end

    def follow(model)
      return if model.active_path || Ends.asking?
      late = Store.railings(model).map do |g|
        s = Store.spec(g)
        next unless s['source']['line']
        n = now(model, g, s['source'])
        n == :same ? nil : [g, s, n]
      end.compact
      return if late.empty?
      go = Ends.ask(late.select { |_, _, n| n }.map(&:first))
      Builder.operation(model, 'Update railings on lines', true) do
        late.each do |g, s, n|
          src = s['source']
          begin
            raise 'its line is gone, so it stays where it is.' if n.nil?
            raise 'you kept your own changes, so it no longer follows its line.' if !go && Ends.touched?(g)
            inv = Builder.upright(g.transformation).inverse
            pts = n[:pts].map { |p| q = Builder.pt(p).transform(inv); [q.x, q.y, q.z].map { |v| (v.to_f / MM).round(4) } }
            same = pts.length == src['pts'].length
            new = s.merge('source' => src.merge('pts' => pts, 'line' => n[:link])).merge(same ? {} : { 'skip' => [], 'cuts' => [], 'joins' => [] })
            Builder.build(g, new, Store.type_of(model, g, new))
          rescue StandardError => e
            JNRRailing.log(e) unless e.is_a?(RuntimeError)
            copy = src['self'] != g.persistent_id.to_s
            g.set_attribute(DICT, 'spec', JSON.generate(s.merge('source' => src.reject { |k, _| k == 'line' })))
            Panel.say("#{g.name}: #{e.message}") unless copy
          end
        end
        true
      end
      Panel.refresh
    end
  end
end
