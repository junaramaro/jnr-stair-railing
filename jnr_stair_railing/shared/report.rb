module JNRStairRailing
  # One page about a stair or ramp: what is right, what to look at and what to do about it, and how much material is
  # in it. It only reads the model and changes nothing.
  module Report
    BALL = 100.0  # many rules want no wider gap in a railing, and some allow a little more on a stair
    WIDE = 111.0
    HAND = 850.0  # a lower handrail is mentioned
    FALL = 600.0  # a side higher than this without a railing is mentioned
    NARROW = 750.0
    S = JNRStair
    R = JNRRailing

    module_function

    # => { name:, type:, kind:, rows: [[good?, what, text, advice], ...], codes: [name, [text, ...]] or nil,
    #      amounts: [[what, number, unit], ...] }
    def data(model, g)
      lay, type, spec = S::Headroom.layout_of(model, g)
      rails = S::Storeys.rails(model, g)
      rows = steps(lay, type, spec) + width(lay) + head(model, g) + railings(model, g, lay, rails)
      { name: g.name, type: spec['type'], kind: lay['ramp'] ? 'ramp' : 'stair', rows: rows, codes: codes(lay, type), amounts: amounts(model, g, lay, type, spec, rails) }
    end

    def f(v) v.round(1).to_s.sub(/\.0\z/, '') end

    def steps(lay, type, spec)
      out = []
      if !spec['shape'] && lay['placed'] < lay['count']
        out << [false, 'Unfinished', "#{lay['placed']} of #{lay['count']} steps are drawn.", 'Right-click it and choose Continue this stair, or Take back the last run.']
      end
      if lay['ramp']
        list = lay['runs'].select { |q| q['len'] > 1 && q['z1'] > q['z0'] }
        one = lay['slope'] || (list.any? ? list.map { |q| q['len'] / (q['z1'] - q['z0']) }.min : 0)
        ok = one >= type['slope'] - 0.05
        out << [ok, 'Slope', "1 in #{f(one)}. This type asks for 1 in #{f(type['slope'])}.", ok ? nil : 'Make the ramp longer, or lower the height in the panel.']
      else
        k = S::Kernel.rule(type, lay['riser'], lay['going'])
        ok = k.between?(type['calc_min'] - 0.6, type['calc_max'] + 0.6)
        out << [true, 'Steps', "#{lay['count']} risers of #{f(lay['riser'])} mm, all the same. Each step is #{f(lay['going'])} mm deep.", nil]
        deep = k > type['calc_max']
        out << [ok, 'Comfort', "Two risers and one step together are #{f(k)} mm. Comfortable is #{f(type['calc_min'])} to #{f(type['calc_max'])} mm.",
                ok ? nil : deep ? 'Use one more riser, or a smaller run depth, in the panel.' : 'Use one riser less, or a larger run depth, in the panel.']
      end
      high = S::Kernel.rested(type, spec)['flight'].to_f
      if high > 0 && (q = lay['runs'].max_by { |r| r['z1'] - r['z0'] }) && q['z1'] - q['z0'] > high + 0.5
        out << [false, 'Landings', "One run rises #{f(q['z1'] - q['z0'])} mm without a landing. This type wants one every #{f(high)} mm.", 'Right-click it and choose Add a landing.']
      end
      out
    end

    def width(lay)
      list = lay['shape'] ? [lay['width']] : lay['runs'].map { |q| q['w'] }
      w = list.min
      ok = w >= NARROW
      [[ok, 'Width', "#{f(w)} mm#{' at the narrowest run' if list.max - w > 1}, before handrails.", ok ? nil : 'That is narrow for carrying things or passing each other. Make it wider in the panel.']]
    end

    def head(model, g)
      found = S::Headroom.look(model, g)
      low = S::Headroom.low(found)
      text = S::Headroom.say(found)
      return [[true, 'Headroom', text, nil]] if low.empty?
      a = S::Headroom.advice(low[0])
      [[false, 'Headroom', text.sub(" #{a}", ''), "#{a} Use Check headroom to see where."]]
    rescue RuntimeError => e
      [[nil, 'Headroom', 'Not checked.', e.message]]
    end

    def railings(model, _g, lay, rails)
      out = []
      sides = rails.map { |r| R::Store.spec(r)['source']['side'] }.uniq
      bare = lay['height'] >= FALL ? %w[left right] - sides : []
      if bare.length == 2 then out << [false, 'Railing', 'There is no railing on this one.', 'Select it and click Draw railing. A side against a wall can have a handrail on the wall.']
      elsif bare.length == 1 then out << [nil, 'Railing', "Only on the #{sides[0]} side, going up.", 'That is fine when the other side is against a wall. A wide stair is safer with a handrail there too.']
      end
      rails.each do |r|
        type = R::Store.type_of(model, r, R::Store.spec(r))
        n = JSON.parse(r.get_attribute(R::DICT, 'counts') || '{}')
        top = type['rails'].map { |x| x['h'] + (x['n'] - 1) * x['step'] }.max.to_f + R::Store.spec(r)['lift'].to_f + type['lift'].to_f
        gap = n['gap'].to_f
        out << [top >= HAND, "#{r.name}, height", "The top is #{f(top)} mm above the steps.", top >= HAND ? nil : 'Most handrails are 850 to 1000 mm high. Change the height of the top rail in the panel.']
        next if type['wall']['fix']
        if gap > 0
          ok = gap <= BALL + 0.5 ? true : gap <= WIDE + 0.5 ? nil : false
          out << [ok, "#{r.name}, gaps", "The widest gap is #{f(gap)} mm.", ok ? nil : ok.nil? ? 'Many rules ask for 100 mm at most. Choose a smaller spacing for the balusters if yours does.' : 'A small child could get through. Choose a smaller spacing for the balusters.']
        elsif n['bars'].to_i.zero? && n['panels'].to_i.zero? && type['rails'].map { |x| x['n'] }.inject(0, :+) < 4
          out << [nil, "#{r.name}, gaps", 'It has no balusters or panels.', 'Where children come, add balusters, panels or more rails in the panel.']
        end
      end
      out
    end

    # What the code behind the "?" says. It stays behind a "?" here as well, and counts for nothing.
    def codes(lay, type)
      id = S.code
      return if id == 'none'
      list = S::Codes.check(id, lay['shape'] && lay['ramp'] ? type.merge('slope' => lay['slope']) : type, lay)
      [S::Codes::LIST[id]['name'], list.select { |k, _| k == 'bad' }.map(&:last)]
    end

    def amounts(model, g, lay, type, spec, rails)
      out = []
      if (a = S::Treads.amounts(lay, type))
        out << ['Concrete', a['concrete'].round(2), 'm3'] << ['Formwork', a['form'].round(1), 'm2']
      else
        prof = S::Store.shape(model, type, 'sup_np', g)
        list = spec['shape'] ? S::ShapeBuild.cut_list(lay, type, prof) : S::Assembled.cut_list(S::Kernel.whole(lay), type, prof)
        list.group_by { |r| r[0] }.each do |name, l|
          n = l.map { |r| r[4].to_i }.inject(0, :+)
          out << [name, n, n == 1 ? 'piece' : 'pieces'] << ["#{name}, together", (l.map { |r| r[1].to_f * r[4].to_i }.inject(0.0, :+) / 1000).round(2), 'm']
        end
      end
      out + rail_amounts(model, rails)
    end

    # A railing that could not follow its stair stays as it was, and so does what it counted then.
    def parts(model, r)
      R::Builder.cut_list(model, r)
    rescue RuntimeError
      n = JSON.parse(r.get_attribute(R::DICT, 'counts') || '{}')
      [['Rail, all together', n['length'].to_i, nil, 1], ['Post', 0, nil, n['posts'].to_i], ['Baluster', 0, nil, n['bars'].to_i], ['Panel', 0, nil, n['panels'].to_i]].reject { |x| x[3].zero? }
    end

    def rail_amounts(model, rails)
      rows = rails.flat_map { |r| parts(model, r) }
      long, rest = rows.partition { |r| r[0] =~ /\ARail/ }
      long = long.reject { |r| r[0] =~ /joint/ }.group_by { |r| r[0] }.map { |n, l| [n, (l.map { |r| r[1] * r[3] }.inject(0.0, :+) / 1000).round(2), 'm'] }
      few = rest.group_by { |r| r[0].sub(/, (both ends |bottom |top )?cut.*\z/, '').sub(/, sloped.*\z/, '') }.map { |n, l| k = l.map { |r| r[3] }.inject(0, :+); [n, k, k == 1 ? 'piece' : 'pieces'] }
      long + few
    end

    # ---------- the page ----------

    def safe(t) Units.text(t.to_s).gsub('&', '&amp;').gsub('<', '&lt;').gsub('>', '&gt;').gsub('"', '&quot;') end
    MARK = { true => ['ok', 'OK'], false => ['no', 'Look at this'], nil => ['so', 'Good to know'] }.freeze
    UNIT = { 'm3' => 'm&sup3;', 'm2' => 'm&sup2;' }.freeze

    def body(list)
      list.map do |d|
        bad = d[:rows].count { |r| r[0] == false }
        "<article><h1>#{safe(d[:name])}</h1><p class=\"t\">#{safe(d[:type])}</p><p class=\"sum #{bad.zero? ? 'ok' : 'no'}\">#{bad.zero? ? 'Everything that was checked is OK.' : "#{bad} thing#{'s' if bad > 1} to look at."}</p><table>" +
          d[:rows].map { |ok, what, text, tip| c, w = MARK[ok]; "<tr><td><span class=\"m #{c}\">#{w}</span></td><th>#{safe(what)}</th><td>#{safe(text)}#{"<p class=\"tip\">#{safe(tip)}</p>" if tip}</td></tr>" }.join +
          "</table>#{code(d[:codes])}<h2>Material</h2><table class=\"a\">" +
          d[:amounts].map { |n, v, u| "<tr><th>#{safe(n)}</th><td class=\"n\">#{v}</td><td>#{UNIT[u] || u}</td></tr>" }.join +
          '</table></article>'
      end.join
    end

    def code(c)
      return '' unless c
      "<details><summary title=\"Compare with a building code\">?</summary><p><b>#{safe(c[0])}</b></p>#{c[1].empty? ? '<p>Nothing to mention.</p>' : "<ul>#{c[1].map { |x| "<li>#{safe(x)}</li>" }.join}</ul>"}</details>"
    end

    STYLE = 'details{margin-top:10px;color:#444}summary{cursor:pointer;display:inline-block;width:22px;height:22px;line-height:20px;text-align:center;border:1px solid #8a8a90;border-radius:11px;list-style:none}summary::-webkit-details-marker{display:none}' \
            'body{font:14px/1.45 "Segoe UI",Arial,sans-serif;margin:0;padding:20px 24px 70px;color:#1d1d1f;background:#fff}article{max-width:720px;margin:0 auto 36px;page-break-after:always}article:last-of-type{page-break-after:auto}' \
            'h1{font-size:22px;margin:0}h2{font-size:15px;margin:22px 0 6px}.t{margin:0 0 10px;color:#555}.sum{padding:8px 12px;border-left:4px solid;margin:0 0 12px;font-weight:600}.sum.ok{border-color:#1a7f37;background:#eef8f0}.sum.no{border-color:#c4320a;background:#fdf1ec}' \
            'table{border-collapse:collapse;width:100%}td,th{text-align:left;vertical-align:top;padding:7px 10px 7px 0;border-top:1px solid #e3e3e6}th{font-weight:600;width:130px}.a th{width:auto;font-weight:400}.n{text-align:right;font-variant-numeric:tabular-nums}' \
            '.m{display:inline-block;white-space:nowrap;font-size:12px;font-weight:600;padding:2px 8px;border-radius:9px}.m.ok{color:#125c28;background:#dff3e4}.m.no{color:#8f2406;background:#fbe0d5}.m.so{color:#444;background:#ececef}.tip{margin:3px 0 0;color:#444}.foot{max-width:720px;margin:0 auto;color:#666;font-size:12px}' \
            'nav{position:fixed;left:0;right:0;bottom:0;padding:10px 24px;background:#f4f4f6;border-top:1px solid #d8d8dc}button{font:inherit;padding:6px 14px;margin-right:8px;border:1px solid #8a8a90;border-radius:6px;background:#fff;cursor:pointer}button:focus{outline:3px solid #cf0072;outline-offset:1px}@media print{nav{display:none}body{padding:0}}'.freeze
    FOOT = '<p class="foot">Concrete is that of the stair itself, without waste. Formwork is the risers, the sides and the underside. This page checks sizes, not strength. An engineer and your local rules have the last word.</p>'.freeze

    def page(list, buttons)
      nav = buttons ? '<nav><button onclick="sketchup.act(\'page\')">Print, or save as a page</button><button onclick="sketchup.act(\'list\')">Save the amounts for Excel</button><button onclick="sketchup.act(\'again\')">Check again</button></nav>' : ''
      "<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\"><title>Stair check</title><style>#{STYLE}</style></head><body>#{body(list)}#{FOOT}#{nav}</body></html>"
    end

    # ---------- in SketchUp ----------

    def start
      model = Sketchup.active_model
      list = model.selection.to_a.select { |e| S::Store.stair?(e) }
      return show(list) if list.any?
      S.with_stair('Click the stair or ramp to check.') { |g| show([g]) }
    end

    def show(list)
      @list = list
      html = page(gather, true)
      unless @dialog && @dialog.visible?
        @dialog = UI::HtmlDialog.new(dialog_title: 'Stair check', preferences_key: 'JNR_Stair_Report', scrollable: true, resizable: true, width: 760, height: 720, style: UI::HtmlDialog::STYLE_DIALOG)
        @dialog.add_action_callback('act') { |_, name| act(name.to_s) }
        @dialog.set_html(html)
        @dialog.show
        return
      end
      @dialog.set_html(html)
      @dialog.bring_to_front
    end

    def gather
      @list = @list.select { |g| S::Store.stair?(g) }
      raise 'That stair is gone. Select another one and use Stair check again.' if @list.empty?
      @list.map { |g| data(g.model, g) }
    end

    def act(name)
      case name
      when 'again' then show(@list)
      when 'page' then save_page
      when 'list' then save_list
      end
    rescue RuntimeError => e
      Window.say(e.message)
    rescue StandardError => e
      S.report(e)
    end

    def save_page
      path = UI.savepanel('Save the stair check as a page', nil, "#{@list[0].name} check.html")
      return unless path
      path += '.html' unless path =~ /\.html?\z/i
      File.write(path, page(gather, false), encoding: 'UTF-8')
      UI.openURL("file:///#{path.tr('\\', '/').gsub('%', '%25').gsub(' ', '%20').gsub('#', '%23')}")
      Window.say('Saved, and opened in your browser. Print it from there with Ctrl+P.')
    end

    def save_list
      path = UI.savepanel('Save the amounts', nil, "#{@list[0].name} amounts.csv")
      return unless path
      path += '.csv' unless path =~ /\.csv\z/i
      q = lambda { |v| v.is_a?(Numeric) ? v.to_s : "\"#{v.to_s.gsub('"', '""')}\"" }
      rows = gather.flat_map { |d| d[:amounts].map { |a| [d[:name], d[:type]] + a } }
      File.write(path, "\uFEFF" + ([%w[Name Type What Amount Unit]] + rows).map { |r| r.map(&q).join(',') }.join("\r\n") + "\r\n", encoding: 'UTF-8')
      Window.say('The amounts are saved. The file opens in Excel.')
    end
  end
end
