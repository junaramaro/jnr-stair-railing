module JNRStairRailing
  # What makes the tools feel like SketchUp's own: messages without a panel, a tip on the screen,
  # cursors, and picking what to work on. The same file is in JNR Stair and JNR Railing.
  module Native
    TITLE = 'JNR Stair and Railing'.freeze unless const_defined?(:TITLE, false)
    KEYS = 'JNR_Stair'.freeze unless const_defined?(:KEYS, false)
    # Confirmations of something one can see happen need no message.
    PLAIN = /\A\S*( \S+)? ?updated\b[^.]*\. Ctrl\+Z in SketchUp undoes it\.\z/i.freeze unless const_defined?(:PLAIN, false)

    module_function

    # A small message in the corner, for when the panel is closed.
    def notify(text, keep = false)
      return if text.to_s.empty? || text =~ PLAIN
      @ext ||= Sketchup.extensions.find { |e| e.name == TITLE }
      # A new message takes the place of the last one.
      @note.dismiss if @note && @note.respond_to?(:dismiss) rescue nil
      text = Units.text(text)
      note = UI::Notification.new(@ext, text)
      note.show
      @note = keep ? nil : note # and it stays reachable, or Ruby would clear it away
      @kept = note if keep
    rescue StandardError
      Sketchup.status_text = text
    end

    def tips?() Sketchup.read_default(KEYS, 'tips', true) ? true : false end
    def tips=(on) Sketchup.write_default(KEYS, 'tips', on ? true : false) end

    # The first time only, says where the help is.
    def greet
      return if Sketchup.read_default(KEYS, 'greeted', false)
      Sketchup.write_default(KEYS, 'greeted', true)
      notify("New here? Extensions > #{TITLE} > Help shows how it works in five minutes. The black box on the screen always says what to do next.", true)
    end

    # An explanation that is only needed the first few times. After that the status bar has it.
    def teach(key, text)
      n = Sketchup.read_default(KEYS, "told_#{key}", 0).to_i
      Sketchup.status_text = Units.text(text)
      return if n >= 5
      Sketchup.write_default(KEYS, "told_#{key}", n + 1)
      notify(text)
    end

    def wrap(text, n) text.to_s.gsub(/(.{1,#{n}})(\s+|\z)/, "\\1\n").strip.split("\n") end

    # The keys, each kept together with what it does.
    def wrap_keys(text, n)
      text.to_s.split(/ {3,}/).each_with_object([]) do |k, out|
        out.any? && out[-1].length + 4 + k.length <= n ? out[-1] += "    #{k}" : out << k
      end.flat_map { |l| l.length > n ? wrap(l, n) : [l] }
    end

    # What to do next, always in the same corner of the view, with the keys under it. Under the bar, when there is one.
    def coach(view, main, keys, bar = nil)
      return if main.to_s.empty? || !tips?
      s = Bar.scale
      wide = [[(view.vpwidth / s - 60) / 7, 40].max, 92].min
      main, keys = [main, keys].map { |t| Units.text(t) }
      rows = wrap(main, wide).map { |t| [t, true] } + wrap_keys(keys, wide).map { |t| [t, false] }
      w = rows.map { |t, b| view.text_bounds(ORIGIN, t, size: b ? 10 : 9, bold: b).width }.max + 26 * s
      h = (rows.length * 18 + 14) * s
      x, y = 14 * s, 14 * s
      if bar
        x = [[bar.boxes.map(&:first).min.to_f, view.vpwidth - w - 4].min, 4].max
        y = bar.bottom + 2 * s
        y = [bar.boxes.map { |b| b[1] }.min.to_f - h - 6 * s, 4].max if y + h > view.vpheight - 4
      end
      view.drawing_color = Sketchup::Color.new(26, 26, 26, 225)
      view.draw2d(GL_QUADS, [[x, y], [x + w, y], [x + w, y + h], [x, y + h]].map { |a| Geom::Point3d.new(a[0], a[1], 0) })
      view.drawing_color = Sketchup::Color.new(207, 0, 114)
      view.draw2d(GL_QUADS, [[x, y], [x + 4 * s, y], [x + 4 * s, y + h], [x, y + h]].map { |a| Geom::Point3d.new(a[0], a[1], 0) })
      rows.each_with_index { |(t, b), i| view.draw_text(Geom::Point3d.new(x + 14 * s, y + (7 + i * 18) * s, 0), t, size: b ? 10 : 9, bold: b, color: b ? 'white' : Sketchup::Color.new(205, 205, 205)) }
    end

    def cursor(name)
      @cursors ||= {}
      @cursors[name] ||= UI.create_cursor(File.join(ROOT, 'icons', "cursor_#{name}.png"), name == 'draw' ? 2 : 4, name == 'draw' ? 29 : 3)
    end

    # A list of types in the right-click menu, so that one does not need the panel to choose.
    def type_menu(menu, names, now)
      sub = menu.add_submenu("Type: #{now}")
      names.each { |n| i = sub.add_item(n) { yield n }; sub.set_validation_proc(i) { n == now ? MF_CHECKED : MF_UNCHECKED } if sub.respond_to?(:set_validation_proc) }
    end

    def help(part = nil)
      f = File.join(ROOT, 'help.html')
      if @help && @help.visible? then @help.bring_to_front
      else
        @help = UI::HtmlDialog.new(dialog_title: "#{TITLE} help", preferences_key: "#{KEYS}_Help", scrollable: true, resizable: true, width: 940, height: 760, style: UI::HtmlDialog::STYLE_DIALOG)
        @help.set_file(f)
        @help.show
      end
      return unless part
      UI.start_timer(0.4, false) { @help.execute_script("location.hash='#{part}'") if @help && @help.visible? }
    end

    # Put in front of a tool: draws its hint, keys and bar, and gives it a cursor. What happens on the bar does not
    # reach the tool.
    module Coached
      def draw(view)
        super
        b = the_bar
        # An open list has the room to itself.
        Native.coach(view, b && b.open? ? nil : hint, respond_to?(:keys) ? keys : respond_to?(:keys_text) ? keys_text : nil, b && b.lay(view).any? ? b : nil)
        b.draw(view) if b # last, so that an open list lies over the hint
      end

      def the_bar
        return unless respond_to?(:settings_bar) && Bar.on?
        @the_bar ||= Bar.new(self)
      end

      def onMouseMove(flags, x, y, view)
        b = the_bar
        return if b && b.move(x, y, view)
        super if defined?(super)
        b.label if b && b.entry
      end

      def onLButtonDown(flags, x, y, view)
        b = the_bar
        return if b && b.down(x, y, view)
        super if defined?(super)
      end

      # The second of two quick clicks on the bar is a click like the first.
      def onLButtonDoubleClick(flags, x, y, view)
        b = the_bar
        return if b && b.down(x, y, view)
        super if defined?(super)
      end

      def onLButtonUp(flags, x, y, view)
        b = the_bar
        return if b && b.up
        super if defined?(super)
      end

      def enableVCB?() the_bar || (defined?(super) && super) ? true : false end

      def onUserText(text, view)
        b = the_bar
        return b.type(text, view) if b && b.entry
        defined?(super) ? super : UI.beep
      end

      def onReturn(view)
        b = the_bar
        return view.invalidate if b && b.stop
        super if defined?(super)
      end

      # Esc first leaves the setting that was clicked.
      def onCancel(reason, view)
        b = the_bar
        return view.invalidate if b && reason != 2 && b.stop
        super if defined?(super)
      end

      def onSetCursor
        UI.set_cursor(Native.cursor(respond_to?(:pen?) && pen? ? 'draw' : 'pick'))
        true
      end
    end
  end

  # Clicks the thing to work on, when nothing was selected first.
  class PickTool
    # owner is JNRStair or JNRRailing: whose tool this is while it runs.
    def initialize(text, test, owner, &done)
      @text = text
      @owner = owner
      @test = test
      @done = done
    end

    def activate
      @owner.tool = self
      Sketchup.status_text = Units.text(@text)
      Window.refresh
      Sketchup.active_model.active_view.invalidate
    end

    def deactivate(view)
      @owner.tool = nil if @owner.tool.equal?(self)
      Window.refresh
      view.invalidate
    end

    def refresh() end
    def hint() @miss ? "That is not it. #{@text}" : @text end
    def keys() 'Esc = done' end
    def panel_state() { 'title' => 'Choose', 'text' => hint, 'draws' => false, 'finish' => false, 'back' => false, 'placed' => 0 } end
    def panel_action(_name) Sketchup.active_model.select_tool(nil) end

    def at(view, x, y)
      ph = view.pick_helper
      ph.do_pick(x, y)
      (0...ph.count).each { |i| (ph.path_at(i) || []).each { |e| return e if @test.call(e) } }
      nil
    end

    def onMouseMove(_f, x, y, view)
      hot = at(view, x, y)
      return if hot == @hot
      @hot = hot
      view.invalidate
    end

    def onLButtonDown(_f, x, y, view)
      g = at(view, x, y)
      @miss = g.nil?
      return view.invalidate unless g
      view.model.selection.clear
      view.model.selection.add(g)
      view.model.select_tool(nil)
      @done.call(g)
    end

    def onCancel(reason, view) view.model.select_tool(nil) unless reason == 2 end

    def getExtents
      b = Geom::BoundingBox.new
      b.add(@hot.bounds.min, @hot.bounds.max) if @hot && @hot.valid?
      b
    end

    def draw(view)
      return unless @hot && @hot.valid? && !@hot.bounds.empty?
      c = (0..7).map { |i| @hot.bounds.corner(i) }
      view.line_width = 2
      view.line_stipple = ''
      view.drawing_color = Sketchup::Color.new(207, 0, 114)
      view.draw(GL_LINES, [0, 1, 1, 3, 3, 2, 2, 0, 4, 5, 5, 7, 7, 6, 6, 4, 0, 4, 1, 5, 2, 6, 3, 7].map { |i| c[i] })
    end
  end
  PickTool.send(:prepend, Native::Coached)
end
