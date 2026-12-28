module JNRRailing
  # Where a railing on a stair ends at the top: on the last step, as the stair does, or one step further, level on
  # the upper floor. The type says which with 'top', and 'onto' => true or false in a railing's own record goes before that. A stair that makes its last step itself has that
  # level part already. A path that was changed by hand holds its own end, so there the end of the path moves.
  module TopEnd
    K = Kernel
    RAMP = 300.0 # a ramp has no steps to measure by

    module_function

    def step(host) host['ramp'] || host['form'] == 'ramp' ? RAMP : host['going'].to_f end

    # True for a stair that goes on level with the upper floor by itself.
    def own?(host)
      return false if host['ramp'] || host['form'] == 'ramp'
      return host['steps'][-1]['up'].to_f.abs < 0.5 if host['steps']
      q = host['runs'][-1]
      K.len(K.sub(q['left'][1][0, 2], q['left'][0][0, 2])) > (q['risers'].to_i - 1) * host['going'].to_f + 1
    end

    def on?(spec, type) spec['onto'].nil? ? type['top'] == 'floor' : spec['onto'] ? true : false end

    # How far the railing goes on past the edge of the stair, in mm.
    def more(host, spec, type) on?(spec, type) && spec['source']['path'].nil? && !own?(host) ? step(host) : 0.0 end

    # The end of the edge of the stair, and the way it goes there, in plan.
    def tip(host, side)
      s = K.stair_path(host, side)[-1]
      [s['b'][0, 2], K.unit(K.sub(s['b'][0, 2], s['a'][0, 2]))]
    end

    # 'step', 'floor', 'own' when the stair itself goes on level, or nil when the user drew another end.
    def state(host, spec, type)
      src = spec['source']
      return own?(host) ? 'own' : on?(spec, type) ? 'floor' : 'step' unless src['path']
      a = src['path'][-1]
      at = a && Trace.place(host, a)
      return unless at
      t, d = tip(host, src['side'])
      v = K.sub(at[0], t)
      return unless K.cross2(d, v).abs < 1
      u = K.dot(v, d)
      u.abs < 1 ? own?(host) ? 'own' : 'step' : (u - step(host)).abs < 1 && !own?(host) ? 'floor' : nil
    end

    # The record with the other end. What the type says needs no record.
    def put(host, spec, on, type)
      src = spec['source']
      return ((type['top'] == 'floor') == on ? spec.reject { |k, _| k == 'onto' } : spec.merge('onto' => on)) unless src['path']
      now = state(host, spec, type)
      return spec if now.nil? || now == 'own' || (now == 'floor') == on
      t, d = tip(host, src['side'])
      top = Trace.parts(host).map { |q| q['pos'] }.max
      a = on ? Trace.anchor(host, K.add(t, d, step(host)), top, top) : Trace.anchor(host, t, top - 1, top - 1)
      path = src['path']
      before = Trace.place(host, path[-2])[0]
      last = Trace.place(host, path[-1])[0]
      # Straight on, the end moves. Round a corner there is one point more.
      along = K.dot(K.unit(K.sub(last, before)), d) > 0.9999
      path = on && !along ? path + [a] : path[0..-2] + [a]
      path = path[0..-2] if !on && path.length > 2 && K.len(K.sub(Trace.place(host, path[-2])[0], t)) < 1
      spec.reject { |k, _| k == 'onto' }.merge('source' => src.merge('path' => path))
    end
  end
end
