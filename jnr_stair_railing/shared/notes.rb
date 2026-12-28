module JNRStairRailing
  # What someone wants to write down about one stair or railing: its status, code, cost and a comment. It never
  # changes the shape. Kept with plain names, so that SketchUp's own report can list it too.
  module Notes
    DICT = 'JNR_Notes'.freeze
    KEYS = { 'status' => 'Status', 'code' => 'Code', 'cost' => 'Cost', 'text' => 'Comments' }.freeze
    STATUS = ['New', 'Existing', 'To be removed'].freeze

    module_function

    def of(g) KEYS.map { |k, n| [k, g.get_attribute(DICT, n).to_s] }.to_h end

    # What the panel shows. Only for one thing at a time.
    def state(g) g ? of(g).merge('list' => STATUS) : nil end

    def set(g, key, value)
      name = KEYS[key]
      return unless g && name
      text = value.to_s.gsub(/\s+/, ' ').strip[0, 500]
      return if text == g.get_attribute(DICT, name).to_s
      locked = g.locked?
      done = JNRStair::Builder.operation(g.model, 'Notes') do
        g.locked = false if locked
        text.empty? ? g.delete_attribute(DICT, name) : g.set_attribute(DICT, name, text)
        g.locked = true if locked
        true
      end
      Window.say("Saved with #{g.name}.") if done
    end

    HEAD = ['Name', 'What', 'Type', 'Height mm', 'Length mm', 'Width mm', 'Risers', 'Riser mm', 'Run depth mm', 'Bottom mm', 'Top mm',
            'Concrete m3', 'Formwork m2', 'Rail m', 'Posts', 'Balusters', 'Panels'].freeze

    # One row for every stair, ramp and railing in the model.
    def rows(model)
      num = lambda { |v| (v * 10).round / 10.0 }
      stairs = JNRStair::Store.stairs(model).sort_by(&:name).map do |g|
        spec = JNRStair::Store.spec(g)
        type = JNRStair::Store.type_of(model, g, spec)
        lay = JNRStair::Kernel.layout(JNRStair::Kernel.rebalance(spec, type), type)
        ramp = lay['ramp']
        base = g.transformation.origin.z.to_f * 25.4
        steps = ramp ? ['', '', ''] : [lay['count'], num[lay['riser']], num[lay['going']]]
        long = ramp ? num[lay['runs'].map { |q| q['len'] }.inject(0.0, :+)] : ''
        [g, [ramp ? 'Ramp' : 'Stair', spec['type'], num[spec['height']], long, num[lay['width']]] + steps + [num[base], num[base + spec['height']]] + made(lay, type)]
      end
      rails = JNRRailing::Store.railings(model).sort_by(&:name).map do |g|
        n = JSON.parse(g.get_attribute(JNRRailing::DICT, 'counts') || '{}')
        long = n['length'].to_i
        rail = Report.parts(model, g).select { |r| r[0] =~ /\ARail,/ }.map { |r| r[1] * r[3] }.inject(0.0, :+)
        [g, ['Railing', JNRRailing::Store.spec(g)['type'], '', long, '', '', '', '', '', '', '', '', (rail / 1000).round(2), n['posts'].to_i, n['bars'].to_i, n['panels'].to_i]]
      end
      (stairs + rails).map { |g, r| [g.name] + r + KEYS.keys.map { |k| of(g)[k] } }
    end

    # What a stair is made of. A stair of steel or wood has a parts list of its own.
    def made(lay, type)
      a = JNRStair::Treads.amounts(lay, type)
      a ? [a['concrete'].round(2), a['form'].round(1), '', '', '', ''] : [''] * 6
    end

    def save_list(model)
      list = rows(model)
      return Window.say('There is no stair, ramp or railing in this model yet.') if list.empty?
      path = UI.savepanel('Save a list of all stairs and railings', nil, 'Stairs and railings.csv')
      return unless path
      path += '.csv' unless path =~ /\.csv\z/i
      cell = lambda { |v| v.is_a?(Numeric) ? v.to_s : "\"#{v.to_s.gsub('"', '""')}\"" }
      # The mark at the start lets Excel read accents correctly.
      File.write(path, "\uFEFF" + ([HEAD + KEYS.values] + list).map { |r| r.map(&cell).join(',') }.join("\r\n") + "\r\n", encoding: 'UTF-8')
      Window.say("Saved a list of #{list.length}. It opens in Excel.")
    end
  end
end
