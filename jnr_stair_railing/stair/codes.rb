module JNRStair
  # Reference only: compares a stair with published dimension limits (mm).
  # Nothing here limits what can be drawn or edited.
  module Codes
    IN = 25.4
    # RMI National Building Code 2021 (based on IBC 2018), sections 1011.2 to 1011.8.
    RMI = { 'riser_max' => 7 * IN, 'riser_min' => 4 * IN, 'going_min' => 11 * IN, 'width_min' => 44 * IN,
            'flight_max' => 144 * IN, 'landing_cap' => 48 * IN }.freeze
    # PD 1096 (Philippines), section 1207(e).
    PH = { 'riser_max' => 200.0, 'going_min' => 250.0, 'width_min' => 1100.0, 'flight_max' => 3600.0,
           'landing_cap' => 1200.0 }.freeze

    LIST = {
      'rmi_public' => RMI.merge('name' => 'RMI NBC 2021 / IBC: 50 people or more'),
      'rmi_small' => RMI.merge('name' => 'RMI NBC 2021 / IBC: under 50 people', 'width_min' => 36 * IN),
      'rmi_home' => RMI.merge('name' => 'RMI NBC 2021 / IBC: inside a home', 'width_min' => 36 * IN,
                              'riser_max' => 7.75 * IN, 'going_min' => 10 * IN, 'nosing_under' => 11 * IN,
                              'nosing' => [0.75 * IN, 1.25 * IN]),
      'ph_public' => PH.merge('name' => 'Philippines PD 1096: over 50 people'),
      'ph_small' => PH.merge('name' => 'Philippines PD 1096: 50 people or fewer', 'width_min' => 900.0),
      'ph_home' => PH.merge('name' => 'Philippines PD 1096: private, under 10 people', 'width_min' => 750.0),
      'none' => { 'name' => 'None' }
    }.freeze
    TOL = 0.05

    module_function

    # The narrowest place.
    def narrow(lay) (lay['runs'].map { |q| q['w'] } + (lay['runs'].empty? ? [lay['width']] : [])).min end

    def get(id)
      LIST[id] || LIST['none']
    end

    # Ramps: RMI NBC 2021 / IBC sections 1012.2 to 1012.6.
    def ramp(id, c, type, lay)
      return [['info', 'No ramp figures are included for this code.']] unless id.start_with?('rmi')
      out = []
      f = lambda { |v| v.round.to_s }
      out << ['bad', "Slope 1 in #{f[type['slope']]} is steeper than 1 in 12."] if type['slope'] < 12 - 1e-6
      out << ['bad', "Width #{f[narrow(lay)]} mm is under 914 mm, before handrails."] if narrow(lay) < 914
      lay['runs'].each_with_index { |q, i| h = q['z1'] - q['z0']; out << ['bad', "Run #{i + 1} rises #{f[h]} mm without a landing. The limit is 762 mm."] if h > 762.5 }
      lay['landings'].each_with_index { |l, i| out << ['bad', "Landing #{i + 1} is #{f[l['depth']]} mm long. It needs 1525 mm."] if l['depth'] < 1524 }
      if lay['height'] > 152.5
        out << ['info', 'It rises more than 152 mm, so it needs handrails on both sides.']
        kerbs = type['kerb_left'] && type['kerb_right'] && type['kerb_h'] >= 101.5
        out << ['info', 'Each side needs edge protection, such as a kerb at least 102 mm high.'] unless kerbs
      end
      out
    end

    # Returns [[level, text], ...] where level is 'bad' or 'info'.
    def check(id, type, lay)
      c = get(id)
      out = []
      f = lambda { |v| v.round(1).to_s.sub(/\.0\z/, '') }
      bad = lambda { |t| out << ['bad', t] }
      r = lay['riser']
      g = lay['going']
      w = narrow(lay)
      return ramp(id, c, type, lay) if lay['ramp']
      if c['riser_max']
        bad.call("Riser #{f[r]} mm is over the #{f[c['riser_max']]} mm maximum.") if r > c['riser_max'] + TOL
        bad.call("Riser #{f[r]} mm is under the #{f[c['riser_min']]} mm minimum.") if c['riser_min'] && r < c['riser_min'] - TOL
        bad.call("Run depth #{f[g]} mm is under the #{f[c['going_min']]} mm minimum.") if g < c['going_min'] - TOL
        bad.call("Width #{f[w]} mm is under the #{f[c['width_min']]} mm minimum, before handrails.") if w < c['width_min'] - TOL
        lay['runs'].each_with_index do |q, i|
          h = q['z1'] - q['z0']
          bad.call("Run #{i + 1} rises #{f[h]} mm without a landing. The limit is #{f[c['flight_max']]} mm.") if h > c['flight_max'] + TOL
        end
        if id.start_with?('rmi') && Kernel.built?(type) && !type['riser_on'] && r - type['tread_t'] > 4 * IN + TOL
          bad.call("The open risers leave #{f[r - type['tread_t']]} mm. A 102 mm ball must not pass, so use closed risers or thicker treads.")
        end
        need = [w, c['landing_cap']].min
        lay['landings'].each_with_index do |l, i|
          bad.call("Landing #{i + 1} is #{f[l['depth']]} mm deep. It needs #{f[need]} mm.") if l['depth'] < need - TOL
        end
        if c['nosing_under'] && g < c['nosing_under'] - TOL
          n = type['nosing'].to_f
          a, b = c['nosing']
          bad.call("Run depth under #{f[c['nosing_under']]} mm needs a nosing of #{f[a]} to #{f[b]} mm.") if n < a - TOL || n > b + TOL
        end
      end
      k = Kernel.rule(type, r, g)
      if k < type['calc_min'] - TOL || k > type['calc_max'] + TOL
        out << ['info', "The calculation rule gives #{f[k]}. Its range is #{f[type['calc_min']]} to #{f[type['calc_max']]}."]
      end
      out
    end
  end
end
