module JNRStair
  # Two parts of a stair that touch, such as a run and its landing, can make one flat surface together.
  # The line between them is hidden then. The parts stay separate, whole solids.
  module Seams
    SAME = 0.99995 # how nearly two faces have to look the same way
    NEAR = 0.05    # mm

    module_function

    # Hides the lines in all of these groups, which are parts of one stair.
    def hide(groups)
      parts = groups.map { |g| edges(g.entities) }
      find(parts).each_with_index { |spans, i| apply(groups[i].entities, spans) unless spans.empty? }
    end

    # Every line between two faces, in mm: { :a, :b, :faces => [[way it looks, material], ...] }
    def edges(ents)
      ents.grep(Sketchup::Edge).map do |e|
        next if e.soft? || e.faces.length != 2
        a, b = [e.start, e.end].map { |v| v.position.to_a.map { |c| c.to_f / MM } }
        { a: a, b: b, faces: e.faces.map { |f| [f.normal.to_a.map(&:to_f), f.material && f.material.name] } }
      end.compact
    end

    # => for each part, the pieces of its lines to hide: [[from, to], ...]
    def find(parts)
      out = parts.map { [] }
      boxes = parts.map { |l| box(l.flat_map { |e| [e[:a], e[:b]] }) }
      parts.each_index do |i|
        (i + 1...parts.length).each do |j|
          next unless boxes[i] && boxes[j] && meet?(boxes[i], boxes[j])
          one = parts[i].select { |e| meet?(box([e[:a], e[:b]]), boxes[j]) }
          two = parts[j].select { |e| meet?(box([e[:a], e[:b]]), boxes[i]) }
          one.each do |e|
            two.each do |f|
              span = flush?(e, f) && shared(e, f)
              next unless span
              out[i] << span
              out[j] << span
            end
          end
        end
      end
      out
    end

    def box(pts) pts.empty? ? nil : pts.transpose.map(&:minmax) end
    def meet?(a, b) a.zip(b).all? { |p, q| p[0] <= q[1] + NEAR && q[0] <= p[1] + NEAR } end
    def dot(a, b) a[0] * b[0] + a[1] * b[1] + a[2] * b[2] end
    def sub(a, b) [a[0] - b[0], a[1] - b[1], a[2] - b[2]] end

    # True when one face of each touches the other's, and the other two go on as one, in one material.
    def flush?(e, f)
      [[0, 1], [1, 0]].any? do |t, s|
        [[0, 1], [1, 0]].any? do |u, v|
          e[:faces][s][1] == f[:faces][v][1] && dot(e[:faces][s][0], f[:faces][v][0]) > SAME && dot(e[:faces][t][0], f[:faces][u][0]) < -SAME
        end
      end
    end

    # The piece that two lines have in common, or nil.
    def shared(e, f)
      a, v = e[:a], sub(e[:b], e[:a])
      n = Math.sqrt(dot(v, v))
      return if n < 0.5
      v = v.map { |c| c / n }
      t = [f[:a], f[:b]].map do |p|
        w = sub(p, a)
        k = dot(w, v)
        return nil if sub(w, v.map { |c| c * k }).any? { |c| c.abs > NEAR }
        k
      end.minmax
      from, to = [t[0], 0.0].max, [t[1], n].min
      to - from < 0.5 ? nil : [from, to].map { |k| 3.times.map { |i| a[i] + v[i] * k } }
    end

    # Divides the lines where a hidden piece begins or ends, then hides those pieces.
    def apply(ents, spans)
      ends = spans.flatten(1)
      list = ents.grep(Sketchup::Edge).reject(&:soft?)
      until list.empty?
        e = list.pop
        a, b = [e.start, e.end].map { |v| v.position.to_a.map { |c| c.to_f / MM } }
        cut = ends.find { |p| within?(p, a, b, 0.5) }
        next list.push(e, e.split(Builder.pt(*cut))) if cut
        mid = 3.times.map { |i| (a[i] + b[i]) / 2 }
        e.hidden = true if spans.any? { |p, q| within?(mid, p, q, 0.0) }
      end
    end

    # True for a place on the line from a to b, and at least this far from both ends.
    def within?(p, a, b, room)
      v = sub(b, a)
      n = Math.sqrt(dot(v, v))
      return false if n < 1e-6
      w = sub(p, a)
      k = dot(w, v) / n
      k > room && k < n - room && 3.times.all? { |i| (w[i] - v[i] / n * k).abs < NEAR * 2 }
    end
  end
end
