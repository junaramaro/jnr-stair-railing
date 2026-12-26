module JNRRailing
  # Balusters that end at a face the user picked, such as a beam or a sloping ceiling. It is the other end
  # of what Ground does for the feet, and it is kept in the railing in the same way: 'ceil' => { 'plane',
  # 'loop', 'face', 'fpath' }. The rails and posts stay as they are. Where all balusters end up the same
  # length higher than the type says, that is just another Top offset, so it can be a type.
  module Reach
    SHORT = 50.0 # mm that is left of a baluster at least

    module_function

    def picked(spec) spec['ceil'].is_a?(Hash) && spec['ceil']['plane'] ? spec['ceil'] : nil end
    def without(spec) spec.reject { |k, _| k == 'ceil' } end

    def size(type, sizes, v)
      part = type['bal']['parts'][v['part']]
      [sizes[part['shape'] || part['comp']] || [16.0, 16.0], part['comp'], part['comp'] ? 0 : 1]
    end

    def fit(spec, type, layout, sizes)
      face = picked(spec)
      return layout unless face
      layout['reached'] = 0
      layout['bars'].each do |v|
        next if Trace.outside(face['loop'], v['p']) >= 1
        s, whole, along = size(type, sizes, v)
        z1, m = Ground.on_plane(face['plane'], v, s, 1)
        half = s[along] / 2
        lean = [-half, half].map { |t| Kernel.cut_at(v['m0'], t) - m * t }.max
        next if z1 - v['z0'] - lean < SHORT
        v['z1'] = z1 + (whole ? m.abs * half : 0.0)
        v['m1'] = whole ? 0.0 : m
        layout['reached'] += 1
      end
      layout
    end

    # The record with the picked face where it is now, or nil when nothing moved.
    def news(model, g, spec)
      face = picked(spec)
      now = face && Ground.moved(model, g, face)
      now ? spec.merge('ceil' => now) : nil
    end

    # A railing's record with this face for its balusters. path: the groups around the face from the outside in,
    # or nil when it should not follow the face, as inside an open group.
    def with(group, spec, face, where, path)
      e = Ground.record(face, where, group, 'nothing can end at it')
      e = e.merge('face' => face.persistent_id, 'fpath' => path.map(&:persistent_id)) if path
      spec.merge('ceil' => e)
    end

    # When it can be a type: { type:, name:, known: } where known means that the model has that type already.
    def offer(model, g, spec, type)
      new = as_type(model, g, spec, type)
      return nil unless new
      types = Store.types(model)
      same = types.find { |_, t| Kernel.clean_type(t).reject { |k, _| k == 'shapes' } == new.reject { |k, _| k == 'shapes' } }
      { type: new, name: same ? same[0] : Panel.next_name(types, spec['type']), known: !same.nil? }
    end

    def ask(offer)
      first = offer[:known] ? "Use the type \"#{offer[:name]}\", which has this height already?" : "Save it as the new type \"#{offer[:name]}\"?"
      yes = offer[:known] ? 'Yes = this railing gets that type.' : 'Yes = a new type, that other railings can use too.'
      UI.messagebox("All balusters get the same top, so this can be a type.\n\n#{first}\n\n#{yes}\nNo = only this railing. It follows the face when that moves.", MB_YESNO) == IDYES
    end

    # Draws it, in an undo step that is open. offer: from above, when the user said yes to a type.
    def apply(model, g, spec, type, offer = nil)
      return Builder.build(g, spec, type) unless offer
      Store.save_types(model, Store.types(model).merge(offer[:name] => offer[:type])) unless offer[:known]
      Builder.build(g, without(spec).merge('type' => offer[:name]), offer[:type])
    end

    # The type that gives this railing the same balusters without the face, or nil when no type can.
    def as_type(model, g, spec, type)
      want, = Builder.lay(model, g, spec, type)
      return nil if want['bars'].empty? || want['reached'] != want['bars'].length
      hi = type['bal']['hi']
      3.times do
        try = Kernel.clean_type(type.merge('bal' => type['bal'].merge('hi' => hi.round(3))))
        got, = Builder.lay(model, g, without(spec), try)
        return nil unless got['bars'].length == want['bars'].length
        sizes = Store.sizes(model, type)
        off = want['bars'].zip(got['bars']).flat_map do |a, b|
          s, _, along = size(type, sizes, a)
          [-1, 1].map { |e| t = e * s[along] / 2; a['z1'] + Kernel.cut_at(a['m1'], t) - b['z1'] - Kernel.cut_at(b['m1'], t) }
        end
        return (hi - type['bal']['hi']).abs < 0.5 ? nil : try if off.map(&:abs).max < 0.5
        return nil if off.max - off.min > 1
        hi += (off.max + off.min) / 2
        return nil unless hi.between?(*Kernel::LIMITS['hi'])
      end
      nil
    end
  end
end
