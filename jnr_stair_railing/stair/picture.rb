module JNRStair
  # A type as the panel shows it: a short stair of that type, made by the same code as the real one. In mm.
  module Picture
    RISERS = 6
    WOOD = /timber|wood|oak|pine|teak|walnut/i.freeze

    module_function

    # => [[what it is made of, [[[x, y, z], ...], ...]], ...] or nil when that type can not be drawn
    def solids(type, prof = nil)
      key = [type, prof].hash
      @known ||= {}
      @known.clear if @known.length > 200
      return @known[key] if @known.key?(key)
      @known[key] = make(type, prof)
    rescue StandardError
      @known[key] = nil
    end

    def make(type, prof)
      ramp = type['form'] == 'ramp'
      type = type.merge('width' => [type['width'], ramp ? 1000.0 : 900.0].min)
      n = RISERS
      if ramp
        high = 2600.0 / type['slope']
        one = Kernel.layout(spec(high, 1), type)
        n = one['count']
      else
        high = n * type['riser']
      end
      lay = Kernel.whole(Kernel.layout(spec(high, n), type))
      list = Kernel.built?(type) ? built(lay, type, prof) : [['st', slab(Kernel.profile(lay, 0, type), lay['runs'][0])]]
      list.map { |k, faces| [k, faces.map { |f| f.map { |p| p.map { |v| v.round } } }] }
    end

    def spec(high, n) { 'height' => high, 'align' => 'center', 'width' => 0, 'runs' => [{ 'n' => n, 'turn' => 0.0 }] } end
    def look(type, key) type[key].to_s =~ WOOD ? 'wd' : 'mt' end

    def slab(side, q)
      l = Kernel.left(q['d'])
      at = lambda { |u, v, z| Kernel.add(Kernel.add(q['s'], q['d'], u), l, v) + [z] }
      prism(side.map { |u, z| at[u, -q['w'] / 2, z] }, side.map { |u, z| at[u, q['w'] / 2, z] })
    end

    def built(lay, type, prof)
      made = Assembled.parts(lay, type, prof)
      out = made[:plates].map { |_, poly, z, t, m| [look(type, m), prism(poly.map { |x, y| [x, y, z - t] }, poly.map { |x, y| [x, y, z] })] }
      out += made[:solids].map { |_, faces, m, _| [look(type, m), faces] }
      out + made[:pieces].flat_map do |_, shape, wide, m, _, places|
        places.map do |at, way|
          l = Kernel.left(way)
          a, b = [-1, 1].map { |k| shape.map { |u, z| Kernel.add(Kernel.add(at, way, u), l, k * wide / 2) + [at[2] + z] } }
          [look(type, m), prism(a, b)]
        end
      end
    end

    def prism(a, b) [a, b.reverse] + a.each_index.map { |i| [a[i], a[i - 1], b[i - 1], b[i]] } end
  end
end
