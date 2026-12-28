module JNRStairRailing
  # Everything is worked out in millimetres. What people read is in the units of their model (Window > Model Info >
  # Units). The panel does the same for its own texts, see JNRunits in panel.html.
  module Units
    NAMES = { 0 => 'in', 1 => 'ft', 2 => 'mm', 3 => 'cm', 4 => 'm', 5 => 'ft' }.freeze
    SIZE = { 'mm' => 1.0, 'cm' => 10.0, 'm' => 1000.0, 'in' => 25.4, 'ft' => 304.8 }.freeze
    PLACES = { 'mm' => 1, 'cm' => 2, 'm' => 4, 'in' => 3, 'ft' => 3 }.freeze
    NUMBER = '-?\d+(?:\.\d+)?'.freeze

    module_function

    # 'arch' stands for feet, inches and fractions.
    def now
      o = Sketchup.active_model && Sketchup.active_model.options['UnitsOptions']
      return 'mm' unless o
      return 'arch' if [1, 3].include?(o['LengthFormat'])
      return 'ft' if o['LengthFormat'] == 2
      NAMES[o['LengthUnit']] || 'mm'
    rescue StandardError
      'mm'
    end

    def show(mm, unit = now)
      return fraction(mm) if unit == 'arch'
      v = (mm / SIZE[unit]).round(PLACES[unit])
      v = v.to_i if v == v.to_i
      "#{v}#{{ 'in' => '"', 'ft' => "'" }[unit] || " #{unit}"}"
    end

    def fraction(mm)
      n = (mm.abs / 25.4 * 16).round
      sign = mm < 0 && n > 0 ? '-' : ''
      feet, n = n.divmod(192)
      inch, n = n.divmod(16)
      d = 16
      while n > 0 && n.even?
        n /= 2
        d /= 2
      end
      rest = [inch > 0 || n.zero? ? inch.to_s : nil, n > 0 ? "#{n}/#{d}" : nil].compact.join(' ')
      return "#{sign}#{rest}\"" if feet.zero?
      inch.zero? && n.zero? ? "#{sign}#{feet}'" : "#{sign}#{feet}' #{rest}\""
    end

    # A sentence with sizes in mm, for people.
    def text(s)
      unit = now
      return s if unit == 'mm' || s.nil?
      out = s.to_s.gsub(/(#{NUMBER}) (x|to) (#{NUMBER}) mm\b/) { "#{show($1.to_f, unit)} #{$2} #{show($3.to_f, unit)}" }
      out = out.gsub(/(#{NUMBER}) mm\b/) { show($1.to_f, unit) }
      %w[in ft arch].include?(unit) ? out.gsub(/(#{NUMBER}) m\b/) { show($1.to_f * 1000, unit) } : out
    end
  end
end
