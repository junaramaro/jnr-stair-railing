module JNRRailing
  # Trimmed ends, cuts and joints of a railing, and the check for changes made by hand.
  # In a railing's record: 'ends' => { 'a' => end, 'b' => end }, where an end is { 'by' => mm } or
  # { 'plane' => [point, way it faces] } in the railing's own axes, with 'face' and 'fpath' (ids, from
  # the outside in) when it should follow a face. 'cuts' and 'joins' are explained in Kernel.layout.
  module Ends
    module_function

    def more(spec)
      h = %w[ends cuts joins].map { |k| [k, spec[k]] }.reject { |_, v| v.nil? || v.empty? }.to_h
      %w[lift aside].each { |k| h[k] = spec[k].to_f unless spec[k].to_f.zero? }
      h['posts_move'] = true if spec['posts_move']
      h['posts'] = spec['posts'] if spec['posts'].is_a?(Hash) && spec['posts'].any?
      h['tip'] = spec['tip'] if spec['tip'].is_a?(Hash) && spec['tip'].any?
      h['over'] = spec['over'] if spec['over'].is_a?(Hash) && spec['over'].any?
      h
    end

    def any?(spec) !more(spec.merge('lift' => 0, 'aside' => 0, 'over' => nil, 'tip' => nil, 'posts' => nil)).empty? end

    # A railing whose start (a) or end (b) goes somewhere else: what was set for that end is forgotten.
    def without(spec, q)
      %w[ends over tip posts].select { |k| (spec[k] || {}).key?(q) }.inject(spec) { |s, k| s.merge(k => s[k].reject { |x, _| x == q }) }
    end

    # Taking them all off.
    def bare(spec) spec.reject { |k, _| %w[ends cuts joins].include?(k) } end

    def mm(p) p.to_a.first(3).map { |v| v.to_f / MM } end

    # Right even in a stretched group.
    def normal(face, where)
      u, v = face.normal.axes
      (u.transform(where) * v.transform(where)).normalize
    end

    # A face as a plane in the model, in mm.
    def plane(face, where)
      [mm(face.outer_loop.edges[0].start.position.transform(where)), normal(face, where).to_a.map(&:to_f)]
    end

    def local(pl, tr)
      t = tr.inverse
      [mm(Builder.pt(pl[0]).transform(t)), Geom::Vector3d.new(*pl[1]).transform(t).to_a.map(&:to_f)]
    end

    def global(pl, tr)
      [mm(Builder.pt(pl[0]).transform(tr)), Geom::Vector3d.new(*pl[1]).transform(tr).to_a.map(&:to_f)]
    end

    def find(model, home, e)
      f, where = found(model, home, e)
      f && plane(f, where)
    end

    # A face that was picked, and where it is now.
    def found(model, home, e)
      f = e['face'] && model.find_entity_by_persistent_id(e['face'])
      return nil unless f.is_a?(Sketchup::Face) && f.valid?
      hosts = e['fpath'].map { |id| model.find_entity_by_persistent_id(id) }
      return nil unless hosts.all? { |g| g && g.valid? && g.respond_to?(:transformation) }
      inside = [home] + hosts.map(&:definition)
      return nil unless (hosts + [f]).each_with_index.all? { |x, i| x.parent == inside[i] }
      [f, hosts.inject(Geom::Transformation.new) { |a, g| a * g.transformation }]
    end

    # The record with its ends moved to where their faces are now, or nil when nothing moved.
    def news(model, g, spec)
      return nil if spec['ends'].nil?
      moved = false
      ends = spec['ends'].map do |q, e|
        now = find(model, g.parent, e)
        was = e['plane'] && global(e['plane'], g.transformation)
        next [q, e] if now.nil? || (Kernel.dot(now[1], was[1]).abs > 0.999999 && Kernel.dot(now[1], Kernel.sub(was[0], now[0])).abs < 0.05)
        moved = true
        [q, e.merge('plane' => local(now, g.transformation))]
      end.to_h
      moved ? spec.merge('ends' => ends) : nil
    end

    # Enough to tell whether someone changed a rail by hand.
    def sign(g)
      f = g.entities.grep(Sketchup::Face)
      at = g.transformation.origin
      b = g.definition.bounds
      box = b.empty? ? [] : [b.min, b.max].flat_map { |p| p.to_a.map(&:to_f) }
      [f.length, f.map { |x| x.area.to_f }.inject(0.0, :+), at.x.to_f, at.y.to_f, at.z.to_f] + box
    end

    def touched?(group)
      group.entities.grep(Sketchup::Group).any? do |g|
        raw = g.get_attribute(DICT, 'sign')
        next false unless raw
        was = JSON.parse(raw)
        now = sign(g)
        was.length != now.length || was.zip(now).any? { |a, b| (a - b).abs > 0.002 + a.abs * 1e-6 }
      end
    end

    # Redrawing a rail loses what was changed in it by hand, so ask first. True to go on.
    def ask(groups)
      list = groups.select { |g| touched?(g) }
      return true if list.empty?
      names = list.map(&:name).first(3).join(', ')
      @asking = true # updates wait while the question is open
      UI.messagebox("#{names} #{list.length == 1 ? 'has' : 'have'} rails you changed by hand.\n\nRedraw and lose those changes? Choose No to leave everything as it is.", MB_YESNO) == IDYES
    ensure
      @asking = false
    end

    def asking?() @asking ? true : false end
  end
end
