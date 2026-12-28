# Checks the rules in rules.md that a computer can check. It reads files only and changes nothing.
#
#   In a terminal:          ruby check_rules.rb [folder with jnr_stair_railing.rb]
#   In SketchUp's console:  load 'C:/path/to/check_rules.rb'      (checks the installed plugin)
module JNRStairRailingRules
  # Newer than Ruby 2.5, which SketchUp 2020 has.
  NEW_RUBY = { '.filter_map' => /\.filter_map\b/, '.tally' => /\.tally\b/, 'to_h with a block' => /\.to_h\s*(\{|do\b)/, '.then' => /\.then\s*(\{|do\b)/, 'numbered block argument' => /[\s(\[]_[1-9]\b/,
               'method without end' => /\bdef [\w.?!]+(\([^)]*\))?\s+=\s/, 'endless range' => /\[[^\[\]]*\d\.\.\]/, '.sum on Hash#except' => /\.except\(/, '.union / .difference' => /\.(union|difference|intersection)\(/,
               'argument forwarding' => /\(\.\.\.\)/, 'return or next as a value' => /[^=!<>~]=\s[^=~].*[?:]\s*(return|next|break)\b(?![^{]*\})/, 'hash shorthand' => /\{\s*\w+:\s*[,}]/ }.freeze
  # Newer than Chrome 64, which SketchUp 2020 has.
  NEW_WEB = { 'optional chaining' => /[\w)\]}]\?\.[a-z(\[]/i, 'nullish' => /\?\?/, 'replaceAll' => /\.replaceAll\(/, '.flat' => /\.flat(Map)?\(/, '.at' => /\.at\(-?\d/, 'fromEntries' => /fromEntries/, 'css clamp, min, max' => /[:\s](clamp|min|max)\(/,
              'css inset' => /[{;]inset:/, 'css :is, :where, :has' => /:(is|where|has)\(/, 'aspect-ratio' => /aspect-ratio/, 'flex' => /display:\s*flex/ }.freeze

  module_function

  def run(root)
    @bad = []
    @ok = 0
    home = File.join(root, 'jnr_stair_railing')
    return puts("No jnr_stair_railing folder in #{root}.") unless File.directory?(home)
    @code = Dir.glob([File.join(root, 'jnr_*.rb'), File.join(home, '**', '*.rb')]).select { |f| f.start_with?(home) || %w[jnr_stair_railing.rb jnr_stair.rb jnr_railing.rb].include?(File.basename(f)) }.reject { |f| File.basename(f) == 'check_rules.rb' }.map { |f| [f.sub("#{root}/", ''), File.read(f, encoding: 'UTF-8')] }.to_h
    @web = Dir.glob(File.join(home, '*.html')).map { |f| [File.basename(f), File.read(f, encoding: 'UTF-8')] }.to_h
    @rules = File.exist?(f = File.join(home, 'rules.md')) ? File.read(f, encoding: 'UTF-8') : ''
    checks(home)
    @bad.each { |b| puts "  FAILED #{b}" }
    puts "JNR Stair and Railing #{@version}: #{@ok} checks passed, #{@bad.length} failed."
    @bad.empty?
  end

  def check(rule, text, wrong)
    wrong = Array(wrong).reject { |w| w.nil? || w == false }
    wrong.empty? ? @ok += 1 : @bad << "#{rule} #{text}: #{wrong.first(6).join(', ')}"
  end

  # Lines of code, without comments.
  def lines(files = @code)
    files.flat_map { |f, t| t.lines.each_with_index.map { |l, i| [f, i + 1, l.sub(/(^|\s)#(?!\{).*$/, '')] } }
  end

  def where(pattern, files = @code, &skip)
    lines(files).select { |f, _, l| l =~ pattern && !(skip && skip.call(f, l)) }.map { |f, n, _| "#{f}:#{n}" }
  end

  def checks(home)
    loader = @code['jnr_stair_railing.rb'].to_s
    @version = loader[/VERSION = '([\d.]+)'/, 1]
    # ---- foolproof ----
    check 'F5', 'explanations end with a full stop', where(/\braise '[^']*[^.'?]'/)
    check 'F6', 'every tool stays open at an undo (onCancel, reason 2)', @code.flat_map { |f, t| t.split(/^  class /).drop(1).select { |c| c.include?('def onCancel') && c !~ /(reason|why|r)\s*==\s*2/ }.map { |c| "#{f} #{c[/\w+/]}" } }
    check 'F7', 'every command has its pictures', @code.values.join.scan(/command\('[^']+', '(\w+)'/).flatten.uniq.flat_map { |i| %w[24 32].map { |s| "#{i}_#{s}.png" } }.reject { |i| File.exist?(File.join(home, 'icons', i)) }
    check 'F8', 'the older separate extensions are replaced', %w[jnr_stair.rb jnr_railing.rb].select { |f| @code[f].nil? || @code[f].lines.any? { |l| l.strip != '' && !l.start_with?('#') } }
    # ---- future-proof ----
    NEW_RUBY.each { |n, p| check 'P1', "works in Ruby 2.5: no #{n}", where(p) }
    NEW_WEB.each { |n, p| check 'P2', "works in Chrome 64: no #{n}", where(p, @web.map { |f, t| [f, t.gsub(/data:image[^"]+/, '')] }.to_h) }
    check 'P3', 'nothing is loaded from the internet', @web.select { |_, t| t =~ /(src|href)="https?:|url\(\s*['"]?https?:|@import/ }.keys + where(%r{Net::HTTP|open-uri|URI\.open|Sketchup::Http})
    check 'P4', 'no commands to the computer and no eval', where(/\b(system|exec|spawn)\(|`[^`]+`|%x|\b(instance_|class_|module_)?eval\b/)
    check 'P5', 'every file is readable Ruby', @code.select { |f, t| broken?(f, t) }.keys
    # ---- together with other extensions ----
    check 'S20', 'only our own modules', where(/^module (?!JNRStairRailing\b|JNRStair\b|JNRRailing\b)/)
    check 'S20', 'no globals', where(/(?<![\\#'"\w])\$[a-z_]\w*/)
    check 'S20', 'no change to SketchUp or Ruby classes', where(/^\s*class (String|Array|Hash|Numeric|Float|Integer|Object|Length|Sketchup::\w+|Geom::\w+)\s*$/)
    check 'S8', 'updates join the step before, never the next one', where(/start_operation\(\s*[^,]+,\s*[^,]+,\s*true/)
    check 'S12', 'steps are opened in one place on each side', where(/\.start_operation\b/) { |f, _| f =~ %r{/(stair|rail)/builder\.rb\z} }
    check 'S11', 'undo is only pressed to pass an opened group', where(/Sketchup\.undo|editUndo:/) { |f, _| f.end_with?('stair/open_edit.rb') }
    check 'S9', 'observers only pass the word on', @code.flat_map { |f, t| t.scan(/^  class (\w+Watch)\b.*?^  end/m).empty? ? [] : t.split(/^  class /).drop(1).select { |c| c =~ /\A\w+Watch\b/ && c =~ /start_operation|set_attribute|erase|add_group|select_tool/ }.map { |c| "#{f} #{c[/\w+/]}" } }
    check 'S13', 'settings are only written to our own dictionaries', where(/set_attribute\(\s*['"](?!JNR_Stair|JNR_Railing|JNR_Notes)/)
    check 'S22', "only Align's api.rb is used", lines.select { |_, _, l| l =~ /AlignDistribute(::|\.)(?!API_VERSION)/ }.map { |f, n, _| "#{f}:#{n}" }
    # ---- what others rely on ----
    all = @code.values.join
    check 'C1', 'names that are saved in models are still there', ["'JNR_Stair'", "'JNR_Railing'", "'spec'", "'host'", "'edge'", "'part'", "'absorbed'", "'JNR-Stairs'", "'JNR-Railings'", "'JNR-Slab edges'", 'module JNRStair', 'module JNRRailing', 'def host(model, group, spec)'].reject { |n| all.include?(n) || (n.start_with?('def host') && @code.find { |f, _| f.end_with?('rail/store.rb') }.to_a[1].to_s =~ /def host\(/) || all.include?(n.tr("'", '"')) }
    side = lambda { |d| @code.select { |f, _| f.include?("/#{d}/") }.values.join }
    need = { 'stair' => %w[stair? spec type_of layout rebalance build leave lowest], 'rail' => %w[railing? spec type_of host lay build ask leave] }
    check 'C2', 'what Align uses of ours is still there', need.flat_map { |d, l| l.reject { |m| side[d] =~ /def #{Regexp.escape(m)}[ (]/ }.map { |m| "#{d} #{m}" } } + (side['stair'].include?('LIMITS =') ? [] : ['LIMITS'])
    slab = %w[world spec shapes set_end build ask free].reject { |m| @code.find { |f, _| f.end_with?('stair/slab_build.rb') }.to_a[1].to_s =~ /def #{m}[ (]/ }
    rail = { 'store' => %w[spec type_of], 'builder' => %w[lay build pt(p)], 'ends' => %w[ask], 'reach' => ['with(group, spec, face, where, path)', 'offer(model, g, spec, type)', 'ask(offer)', 'apply(model, g, spec, type, offer = nil)'] }.flat_map { |n, l| l.reject { |m| @code.find { |f, _| f.end_with?("rail/#{n}.rb") }.to_a[1].to_s.include?("def #{m}") }.map { |m| "#{n} #{m}" } }
    check 'C3', 'what Trim & Extend uses of ours is still there', slab.map { |m| "SlabBuild #{m}" } + rail
    check 'F10', 'new groups are made in one place, which checks them', where(/\.add_group\b/) { |f, _| f.end_with?('shared/common.rb') }
    # ---- one of everything ----
    check 'K1', 'profiles work the same on both sides', profile_of('stair') == profile_of('rail') ? nil : 'stair/profile.rb and rail/profile.rb differ outside their starting shapes'
    check 'K2', 'no name is used twice on one page of the panel', panel_names
    check 'K3', 'rules.md and the help are for this version', [("rules.md says #{@rules[/Version checked: ([\d.]+)/, 1].inspect}" unless @rules.include?("Version checked: #{@version}")), ('help.html' unless @web['help.html'].to_s.include?("Version #{@version}"))]
    check 'K4', 'the help names every command', unnamed
  end

  # Commands on the toolbar and the menu that the help does not mention.
  def unnamed
    text = @code.find { |f, _| f.end_with?('commands.rb') }.to_a.last.to_s
    names = text.scan(/(?:command|add_item)\('([^']+)'/).flatten + text.scan(/=> '([A-Z][a-z]+ [a-z][^']+)'/).flatten +
            @code.find { |f, _| f.end_with?('stair/main.rb') }.to_a.last.to_s.scan(/=> \['([A-Z][^']+)', '/).flatten
    return 'no commands found' if names.length < 20
    names.uniq.reject { |n| @web['help.html'].to_s.include?(n) }
  end

  def broken?(file, text)
    return false unless defined?(RubyVM::InstructionSequence)
    RubyVM::InstructionSequence.compile(text, file)
    false
  rescue SyntaxError
    true
  end

  def profile_of(side)
    t = @code["jnr_stair_railing/#{side}/profile.rb"].to_s
    t.lines.reject { |l| l =~ /^module |^\s*'[^']+' => lambda|^\s*#/ }.map(&:strip).reject(&:empty?)
  end

  def panel_names
    t = @web['panel.html'].to_s
    pages = t.scan(%r{<script id="h_(\w+)" type="text/html">(.*?)</script>}m)
    outer = t.gsub(%r{<script.*?</script>}m, '').scan(/\bid="([^"]+)"/).flatten
    return 'the two pages are missing' unless pages.length == 2
    pages.flat_map { |n, h| ids = h.scan(/\bid="([^"]+)"/).flatten + outer; ids.select { |i| ids.count(i) > 1 }.uniq.map { |i| "#{n}: #{i}" } }
  end
end

here = File.dirname(__FILE__)
root = !defined?(Sketchup) && ARGV[0] ? ARGV[0] : [here, File.dirname(here)].find { |d| File.exist?(File.join(d, 'jnr_stair_railing.rb')) }
root ||= Sketchup.find_support_file('Plugins') if defined?(Sketchup)
root ? JNRStairRailingRules.run(root.dup.force_encoding('UTF-8').tr('\\', '/')) : puts('Say in which folder jnr_stair_railing.rb is.')
