require 'digest'

module JNRStairRailing
  # Tells other programs what things are: SketchUp's own classification, with the names of IFC. It is set by
  # itself whenever the model knows the IFC names, and Save IFC file loads those when they are not there.
  module Ifc
    SCHEMA = 'IFC 2x3'.freeze
    PARTS = [[/\ARun /, 'IfcStairFlight', 'IfcRampFlight'], [/\A(Landing|Last step|First step|Step )/, 'IfcSlab', 'IfcSlab'],
             [/\A(Column|Left|Right|Middle)/, 'IfcMember', 'IfcMember']].freeze

    module_function

    def known?(model) model.respond_to?(:classifications) && !model.classifications[SCHEMA].nil? end

    def set(definition, type)
      return if definition.get_attribute('AppliedSchemaTypes', SCHEMA) == type
      definition.add_classification(SCHEMA, type)
    end

    # SketchUp 2020 calls everything 'Object' in the file, unless the name is in the IFC data too.
    def name(g, text, about = nil)
      type = g.definition.get_attribute('AppliedSchemaTypes', SCHEMA)
      return if type.nil? || text.to_s.empty? || !g.definition.respond_to?(:set_classification_value)
      g.definition.set_classification_value([SCHEMA, type, 'Name', 'IfcLabel'], text)
      g.definition.set_classification_value([SCHEMA, type, 'Description', 'IfcText'], about) unless about.to_s.empty?
    rescue StandardError => e
      JNRStair.log(e) # the file is still good without it
    end

    def names(g, type)
      note = Notes.of(g)
      name(g, g.name, [type, note['status'], note['code'], note['text']].reject { |t| t.to_s.empty? }.join(', '))
      g.entities.grep(Sketchup::Group).each { |x| name(x, x.name) }
    end

    # Called when a stair or ramp was built, inside that step.
    def stair(group, ramp)
      return unless known?(group.model)
      set(group.definition, ramp ? 'IfcRamp' : 'IfcStair')
      group.entities.grep(Sketchup::Group).each { |g| (hit = PARTS.find { |p, _, _| g.name =~ p }) && set(g.definition, hit[ramp ? 2 : 1]) }
    rescue StandardError => e
      JNRStair.log(e) # never a reason not to build the stair
    end

    def railing(group)
      set(group.definition, 'IfcRailing') if known?(group.model)
    rescue StandardError => e
      JNRRailing.log(e)
    end

    def edge(group)
      set(group.definition, 'IfcSlab') if known?(group.model)
    rescue StandardError => e
      JNRStair.log(e)
    end

    def all(model)
      JNRStair::Store.stairs(model).each { |g| s = JNRStair::Store.spec(g); stair(g, JNRStair::Kernel.ramp?(JNRStair::Store.type_of(model, g, s))); names(g, s['type']) }
      JNRRailing::Store.railings(model).each { |g| railing(g); names(g, JNRRailing::Store.spec(g)['type']) }
      JNRStair::SlabBuild.all(model).each { |g| edge(g) }
    end

    # The file with the IFC names comes with SketchUp Pro.
    def file
      list = [Sketchup.find_support_file("#{SCHEMA}.skc", 'Classifications'), Sketchup.find_support_file("#{SCHEMA}.skc", 'ShippedClassifications')]
      exe = Sketchup.find_support_file('Resources') # .../SketchUp 2020/Resources, or .../SketchUp/Resources
      list << File.join(File.dirname(exe), 'ShippedClassifications', "#{SCHEMA}.skc") if exe
      list.compact.find { |f| File.exist?(f) }
    end

    def load(model)
      return true if known?(model)
      path = model.respond_to?(:classifications) && file
      path && model.classifications.load_schema(path)
      known?(model)
    end

    # Everything in the model that has an IFC type goes along, not only ours.
    def types(model)
      (%w[IfcStair IfcStairFlight IfcRamp IfcRampFlight IfcRailing IfcSlab IfcMember] + model.definitions.map { |d| d.get_attribute('AppliedSchemaTypes', SCHEMA) }.compact).uniq
    end

    def save(model)
      n = JNRStair::Store.stairs(model).length
      r = JNRRailing::Store.railings(model).length
      return Window.say('There is no stair, ramp or railing in this model yet.') if n + r < 1
      return Window.say('Only SketchUp Pro can save IFC files.') if Sketchup.respond_to?(:is_pro?) && !Sketchup.is_pro?
      return Window.say('Close the group you are editing first.') if model.active_path
      ready = JNRStair::Builder.operation(model, 'IFC types') { load(model) && (all(model) || true) }
      return Window.say('This SketchUp has no list of IFC types, so it can not save an IFC file. Open Model Info, Classifications, and import IFC 2x3 first.') unless ready
      name = model.title.to_s.empty? ? 'Stairs' : model.title
      path = UI.savepanel('Save IFC file', nil, "#{name}.ifc")
      return unless path
      path += '.ifc' unless path =~ /\.ifc\z/i
      ok = model.export(path, show_summary: false, hidden_geometry: false, doublesided_faces: false, ifc_mapped_items: false, ifc_types: types(model))
      mend(path) if ok
      Window.say(ok ? "IFC file saved with #{[count(n, 'stair or ramp', 'stairs and ramps'), count(r, 'railing', 'railings')].compact.join(' and ')}." : 'SketchUp could not save the IFC file. Check that the folder can be written to and the file is not open elsewhere.')
    end

    BLANK = "'0000000000000000000000'".freeze

    # SketchUp 2020 gives every part the same id and the name 'Object', and leaves the runs outside their stair.
    # Other programs then skip parts or mix them up. Here each gets an id of its own, the same one every time, and
    # its name, and the parts go into their stair. Files of newer versions have all that and are left alone.
    def mend(path)
      text = File.binread(path)
      return unless text.include?(BLANK)
      new = mended(text)
      File.binwrite(path, new) if new
    rescue StandardError => e
      JNRStair.log(e) # then the file stays as SketchUp made it
    end

    def mended(text)
      value = text.scan(/^#(\d+) = IFCPROPERTYSINGLEVALUE\('Ifc(?:Label|Text)', \$, IFC(LABEL|TEXT)\('((?:[^']|'')*)'\)/n).map { |id, kind, v| [id, [kind, v]] }.to_h
      sets = text.scan(/^#(\d+) = IFCPROPERTYSET\('[^']*', #\d+, '(Name|Description)', \$, \(#(\d+)/n).map { |id, what, v| [id, [what, value[v] && value[v][1]]] }.to_h
      said = Hash.new { |h, k| h[k] = {} }
      text.scan(/^#\d+ = IFCRELDEFINESBYPROPERTIES\('[^']*', #\d+, \$, \$, \(#(\d+)\), #(\d+)\)/n) { |of, set| what, v = sets[set]; said[of][what] = v if v }
      used = Hash.new(0)
      kinds = {}
      home = homes(text, said)
      out = text.gsub(/^#(\d+) = (IFC\w+)\(#{BLANK}, (#\d+), '((?:[^']|'')*)', '((?:[^']|'')*)'/n) do
        id, kind, owner, name, about = $1, $2, $3, $4, $5
        name = said[id]['Name'] || name
        name = "#{said[home[id]]['Name']} #{name}" if home[id]
        about = said[id]['Description'] || (about == 'Description of Object' ? nil : about)
        kinds[id] = [kind, name]
        n = used[[kind, name]] += 1
        "##{id} = #{kind}('#{guid("#{kind}|#{name}|#{n}")}', #{owner}, '#{name}', #{about ? "'#{about}'" : '$'}"
      end
      gather(typed(bare(out)), kinds, home)
    end

    # A stair has no faces of its own, only its parts have. The empty shape that is written for it is not allowed.
    def bare(text)
      gone = text.scan(/^#(\d+) = IFCCLOSEDSHELL\(\(\s*\)\)/n).map(&:first)
      return text if gone.empty?
      holds = /\A#(\d+) = IFC(?:FACETEDBREP|SHAPEREPRESENTATION|PRODUCTDEFINITIONSHAPE|STYLEDITEM)\(/n
      list = text.lines
      list = list.reject { |l| gone.include?(l[/\A#(\d+) = IFCCLOSEDSHELL/n, 1]) }
      3.times do
        ref = /#(?:#{gone.join('|')})(?!\d)/n
        list = list.reject { |l| l =~ holds && (id = $1) && l.sub(/\A#\d+/n, '') =~ ref && (gone << id) }
      end
      ref = /#(?:#{gone.join('|')})(?!\d)/n
      list.map { |l| l =~ /\A#\d+ = IFC(?:STAIR|RAMP|RAILING|SLAB|MEMBER)/n ? l.gsub(ref, '$') : l }.join
    end

    # The kind of stair has to be filled in, if only to say that nobody did.
    def typed(text) text.gsub(/^(#\d+ = IFC(?:STAIR|RAMP)\(.*, )\$\);/n) { "#{$1}.NOTDEFINED.);" } end

    # Which stair each part is in: { part => stair }. Two storeys can share the same part, so its name does not
    # tell. The order does: the parts of a stair are written right before it.
    def homes(text, said)
      out = {}
      mine = []
      text.scan(/^#(\d+) = (IFC\w+)\(#{BLANK}/n) do |id, kind|
        name = said[id]['Name'].to_s
        if %w[IFCSTAIR IFCRAMP].include?(kind)
          mine.each { |k| out[k] = id } unless name.empty?
          mine = []
        elsif PARTS.any? { |p, _, _| name =~ p } then mine << id
        else mine = []
        end
      end
      out
    end

    # The parts of a stair belong to the stair, and not straight to the storey.
    def gather(text, kinds, home)
      last = text.scan(/^#(\d+) = /n).map { |m| m[0].to_i }.max
      owner = text[/^#(\d+) = IFCOWNERHISTORY/n, 1]
      return text unless last && owner && home.any?
      more = home.keys.group_by { |k| home[k] }.map do |id, own|
        "##{last += 1} = IFCRELAGGREGATES('#{guid("parts|#{kinds[id][1]}|#{id}")}', ##{owner}, $, $, ##{id}, (#{own.map { |k| "##{k}" }.join(', ')}));"
      end
      text = text.gsub(/^(#\d+ = IFCRELCONTAINEDINSPATIALSTRUCTURE\([^(]*\()([^)]*)(\))/n) do
        a, list, b = $1, $2, $3
        a + list.split(',').map(&:strip).reject { |k| home.key?(k.delete('#')) }.join(', ') + b
      end
      at = text.rindex('ENDSEC;')
      text[0...at] + more.join("\r\n") + "\r\n" + text[at..-1]
    end

    # An id as IFC writes it, always the same for the same text.
    def guid(text)
      set = [*'0'..'9', *'A'..'Z', *'a'..'z', '_', '$']
      n = Digest::MD5.hexdigest(text).to_i(16)
      Array.new(22) { |i| set[(n >> (6 * (21 - i))) & 63] }.join
    end

    def count(n, one, many) n.zero? ? nil : "#{n} #{n == 1 ? one : many}" end
  end
end
