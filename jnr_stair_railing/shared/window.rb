require 'json'

module JNRStairRailing
  ROOT = File.dirname(File.dirname(__FILE__)).dup.force_encoding('UTF-8').freeze unless const_defined?(:ROOT, false)

  # The one panel. It has a page for stairs and one for railings, and shows the page of whatever is
  # selected, open or being drawn. The switch at the top shows the other page until that changes.
  module Window
    module_function

    def sides
      list = {}
      list['stair'] = JNRStair if defined?(JNRStair::Panel)
      list['rail'] = JNRRailing if defined?(JNRRailing::Panel)
      list
    end

    def page
      @page = sides.keys.first unless sides.key?(@page)
      @page
    end

    def close
      @dialog.close if open?
    end

    def show(name = nil)
      return Update.remind if Update.waiting? # the panel's file is new already, and what runs is not
      @page = name if name
      @seen = subject # so that the page asked for is the one that opens
      if open?
        @dialog.bring_to_front
        return refresh
      end
      @dialog = UI::HtmlDialog.new(dialog_title: Native::TITLE, preferences_key: 'JNR_Stair_Railing_Panel', scrollable: true,
                                   resizable: true, width: 370, height: 780, min_width: 310, min_height: 360,
                                   style: UI::HtmlDialog::STYLE_UTILITY)
      @dialog.set_file(File.join(ROOT, 'panel.html'))
      @dialog.add_action_callback('act') do |_ctx, side, name_, data|
        act(side.to_s, name_.to_s, data)
        refresh
      end
      @dialog.show
    end

    # Whether the panel shows every setting, or what most people need. Kept for this computer.
    def all?() Sketchup.read_default('JNR_Stair', 'panel_all', false) == true end

    def all=(on)
      Sketchup.write_default('JNR_Stair', 'panel_all', on == true)
    end

    # The Profiles tab, on the page that is in use.
    def profiles
      now = subject
      sides[now ? now[0] : page]::Panel.show('profiles')
    end

    def act(side, name, data)
      return Native.help if side == 'window' && name == 'help'
      return @page = data.to_s if side == 'window' && name == 'page' && sides.key?(data.to_s)
      return self.all = data if side == 'window' && name == 'all'
      mod = sides[side == 'window' ? page : side]
      return unless mod && Sketchup.active_model
      begin
        next_ = { 'pack' => lambda { |m| Pack.make(m) }, 'ifc' => lambda { |m| Ifc.save(m) }, 'list' => lambda { |m| Notes.save_list(m) } }[name] if side == 'window'
        return next_.call(Sketchup.active_model) if next_
        mod::Panel.act(name, data)
      rescue StandardError => e
        mod.report(e)
      end
    end

    def open?() !@dialog.nil? && @dialog.visible? end

    # What the user is busy with: [page, what], or nil when it is neither a stair nor a railing.
    def subject
      model = Sketchup.active_model
      return nil unless model
      busy = sides.find { |_, m| m.tool }
      return [busy[0], busy[1].tool.object_id] if busy
      sides.each { |name, m| (g = m::Panel.inside(model)) && (return [name, g.persistent_id]) }
      sides.each do |name, m|
        g = m::Panel.target(model) || m::Panel.picks(model)[0] || (name == 'stair' && m::SlabBuild.selected(model))
        return [name, g.persistent_id] if g
      end
      nil
    end

    def follow
      now = subject
      return if now == @seen
      @seen = now
      @page = now[0] if now
    end

    def refresh
      return if @waiting || !open?
      @waiting = true
      UI.start_timer(0.05, false) do
        @waiting = false
        begin
          # There is no model while SketchUp closes, and on a Mac also when every window is closed.
          if open? && Sketchup.active_model
            follow
            data = JSON.generate(sides[page]::Panel.state.merge('units' => Units.now, 'all' => all?)).gsub('</', '<\/').gsub("\u2028", ' ').gsub("\u2029", ' ')
            @dialog.execute_script("page(#{page.to_json},#{data})")
          end
        rescue StandardError => e
          sides[page].log(e)
        end
      end
    end

    # In the panel when it is open, otherwise as a small message of SketchUp's own.
    def say(text)
      open? ? @toast = text : Native.notify(text)
      nil
    end

    def take_toast
      text = @toast
      @toast = nil
      text
    end
  end
end
