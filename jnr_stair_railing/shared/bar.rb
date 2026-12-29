module JNRStairRailing
  # A row of settings for the command in use, drawn in the view itself. So the keyboard stays with the drawing.
  # A tool that has a method settings_bar gets one. It lists:
  #   { id:, label:, value:, kind:, tip:, set: }
  #   kind :next   a click takes the next of options, [[key, text], ...]; now: the key in use
  #        :pick   a click opens that list
  #        :length a click, then a typed length; set gets mm
  #        :count  a click, then a typed whole number
  #        :yes :no :press   buttons: the green check, the red cross, and one with words
  # Sizes are in logical pixels and are multiplied by the display scale where SketchUp needs that.
  class Bar
    HIGH = 26
    GAP = 4
    EDGE = 14
    GRIP = 14
    PINK = [207, 0, 114].freeze
    INK = [30, 30, 30].freeze
    GREY = [95, 95, 95].freeze
    LINE = [150, 150, 150].freeze
    BACK = [252, 252, 252].freeze
    HOT = [225, 234, 248].freeze
    OFF = [175, 175, 175].freeze
    KEYS = 'JNR_Stair'.freeze

    class << self
      def on?() Sketchup.read_default(KEYS, 'bar', true) ? true : false end
      def on=(yes) Sketchup.write_default(KEYS, 'bar', yes ? true : false) end

      # Where the user left it, or nil for the usual corner.
      def place
        return @place if defined?(@place)
        x = Sketchup.read_default(KEYS, 'bar_x', nil)
        y = Sketchup.read_default(KEYS, 'bar_y', nil)
        @place = x && y ? [x.to_f, y.to_f] : nil
      end

      def place=(at)
        @place = at
        %w[bar_x bar_y].each_with_index { |k, i| Sketchup.write_default(KEYS, k, at && at[i].round(1)) }
      end

      def scale() Sketchup.version.to_i >= 25 || !UI.respond_to?(:scale_factor) ? 1.0 : UI.scale_factor.to_f end
    end

    attr_reader :entry, :boxes, :bottom

    def initialize(tool)
      @tool = tool
      @boxes = []
      @widths = {}
    end

    def open?() !@open.nil? end
    def items() @tool.settings_bar.compact end

    # ---------- where everything is ----------

    # Rows from the left, as many as the view needs. => boxes [[x, y, w, h, item, option or nil], ...]
    def lay(view)
      s = Bar.scale
      list = items
      @entry = nil unless @entry && list.any? { |i| i[:id] == @entry }
      @open = nil unless @open && list.any? { |i| i[:id] == @open }
      room = view.vpwidth - 2 * EDGE * s
      sizes = list.map { |i| [width(view, i) * s, room].min }
      rows = [[]]
      x = GRIP * s
      list.zip(sizes) do |i, w|
        if x + w > room && rows[-1].any?
          rows << []
          x = GRIP * s
        end
        rows[-1] << [x, w, i]
        x += w + GAP * s
      end
      wide = rows.flatten(1).map { |a, w, _| a + w }.max || 0
      high = rows.length * (HIGH + GAP) * s
      at = Bar.place || [EDGE * s, EDGE * s]
      ox = [[at[0], view.vpwidth - wide - 4 * s].min, 4 * s].max
      oy = [[at[1], view.vpheight - high - 4 * s].min, 4 * s].max
      @at = [ox, oy]
      @grip = [ox, oy, GRIP * s - 3 * s, HIGH * s]
      @boxes = rows.each_with_index.flat_map { |r, n| r.map { |a, w, i| [ox + a, oy + n * (HIGH + GAP) * s, w, HIGH * s, i, nil] } }
      @bottom = oy + high
      @boxes += options(view, s) if @open
      @boxes
    end

    # The open list: under its box, or above it when there is no room, in as many columns as it needs.
    def options(view, s)
      x, y, _, h, item, = @boxes.find { |b| b[4][:id] == @open }
      list = item[:options]
      w = [list.map { |_, t| wide(view, t, 12, false) }.max + 34, 90].max * s
      under = view.vpheight - y - h - 8 * s
      over = y - 8 * s
      down = under >= over || list.length * HIGH * s <= under
      per = [((down ? under : over) / (HIGH * s)).floor, 1].max
      cols = (list.length / per.to_f).ceil
      left = [[x, view.vpwidth - cols * w - 4 * s].min, 4 * s].max
      rows = [per, list.length].min
      top = down ? y + h + 2 * s : y - rows * HIGH * s - 2 * s
      list.each_with_index.map { |o, i| [left + (i / per) * w, top + (i % per) * HIGH * s, w, HIGH * s, item, o] }
    end

    def width(view, i)
      case i[:kind]
      when :yes, :no then 32
      when :press then wide(view, i[:label], 12, true) + 20
      else wide(view, "#{i[:label]} ", 11, false) + wide(view, shown(i), 12, true) + 20 + (i[:kind] == :pick ? 12 : 0)
      end
    end

    def shown(i) i[:id] == @entry ? 'type it, then Enter' : Units.text(i[:value].to_s.sub(/\.0(?= mm)/, '')) end

    def wide(view, text, px, bold)
      @widths.clear if @widths.length > 400
      @widths[[text, px, bold]] ||= view.text_bounds(ORIGIN, text, Bar.font(px, bold)).width.to_f / Bar.scale
    end

    # :size means points on Windows and pixels on a Mac. SketchUp 2025 added one that means the same on both.
    def self.font(px, bold)
      win = Sketchup.platform == :platform_win
      base = { font: win ? 'Segoe UI' : 'Helvetica Neue', bold: bold }
      return base.merge(pixel_size: px) if Sketchup.version.to_i >= 25
      base.merge(size: win ? (px * 0.75).round : px)
    end

    def hit(x, y) @boxes.reverse.find { |b| x.between?(b[0], b[0] + b[2]) && y.between?(b[1], b[1] + b[3]) } end
    def grip?(x, y) @grip && x.between?(@grip[0], @grip[0] + @grip[2]) && y.between?(@grip[1], @grip[1] + @grip[3]) end

    # ---------- the mouse ----------

    # True when the pointer is the bar's, so that the tool leaves it alone.
    def move(x, y, view)
      if @drag
        Bar.place = [x - @drag[0], y - @drag[1]]
        view.invalidate
        return true
      end
      now = hit(x, y)
      grip = now.nil? && grip?(x, y)
      changed = now != @hot || grip != @on_grip
      @hot = now
      @on_grip = grip
      view.invalidate if changed
      return false unless now || grip
      view.tooltip = Units.text(grip ? 'Drag to move this bar' : now[5] ? '' : now[4][:tip].to_s)
      true
    end

    def down(x, y, view)
      lay(view)
      if (b = hit(x, y))
        press(b, view)
      elsif grip?(x, y) then @drag = [x - @at[0], y - @at[1]]
      elsif @open then @open = nil # a click beside an open list only closes it
      else
        stop
        return false
      end
      view.invalidate
      @held = true
    end

    # Whether the button went down on the bar.
    def up
      was = @held
      @held = @drag = nil
      was
    end

    def press(box, view)
      item, option = box[4], box[5]
      return UI.beep if item[:off]
      open = @open
      @open = nil
      stop
      if option then change(item, option[0], view)
      elsif %i[yes no press].include?(item[:kind]) then item[:set].call
      elsif item[:kind] == :next
        keys = item[:options].map(&:first)
        change(item, keys[(keys.index(item[:now]).to_i + 1) % keys.length], view)
      elsif item[:kind] == :pick then @open = item[:id] unless open == item[:id]
      else
        @entry = item[:id]
        label
      end
    end

    # ---------- typed values ----------

    def label
      i = @entry && items.find { |x| x[:id] == @entry }
      return unless i
      Sketchup.vcb_label = i[:label]
      Sketchup.vcb_value = ''
    end

    def stop
      was = @entry
      @entry = nil
      was
    end

    def type(text, view)
      item = items.find { |i| i[:id] == @entry }
      return stop unless item
      value = item[:kind] == :count ? Integer(text.strip, 10) : text.to_l.to_f * 25.4
      stop
      change(item, value, view)
    rescue ArgumentError
      UI.beep
      label
    end

    def change(item, value, view)
      item[:set].call(value)
      # Another shape is another tool.
      @tool.refresh if [JNRStair.tool, JNRRailing.tool].include?(@tool) && @tool.respond_to?(:refresh)
      Window.refresh
      view.invalidate
    end

    # ---------- the picture ----------

    def draw(view)
      s = Bar.scale
      lay(view)
      gx, gy, gw, gh = @grip
      view.drawing_color = Sketchup::Color.new(*(@on_grip ? PINK : [120, 120, 120]))
      [0.3, 0.5, 0.7].each { |k| [0.3, 0.7].each { |j| square(view, gx + gw * j, gy + gh * k, 1.3 * s) } }
      @boxes.each { |b| one(view, b, s) }
    end

    def one(view, b, s)
      x, y, w, h, item, option = b
      typing = option.nil? && (item[:id] == @entry || item[:id] == @open)
      hot = @hot && @hot[4][:id] == item[:id] && @hot[5] == option && !item[:off]
      # Filled shapes only: SketchUp 2020 does not show every line that is drawn on the screen.
      edge = typing ? 2 * s : 1
      view.drawing_color = Sketchup::Color.new(*(typing ? PINK : LINE))
      box(view, x, y, w, h)
      view.drawing_color = Sketchup::Color.new(*(hot ? HOT : BACK))
      box(view, x + edge, y + edge, w - 2 * edge, h - 2 * edge)
      return words(view, x + 10 * s, y, h, option[1], 12, option[0] == item[:now], option[0] == item[:now] ? PINK : INK) if option
      case item[:kind]
      when :yes then stroke(view, x, y, w, h, s, [[-7, 0], [-2, 5], [7, -6]], item[:off] ? OFF : [34, 130, 52])
      when :no
        stroke(view, x, y, w, h, s, [[-5, -5], [5, 5]], [196, 40, 32])
        stroke(view, x, y, w, h, s, [[5, -5], [-5, 5]], [196, 40, 32])
      when :press then words(view, x + 10 * s, y, h, item[:label], 12, true, item[:off] ? OFF : INK)
      else
        words(view, x + 9 * s, y, h, item[:label], 11, false, GREY)
        words(view, x + 9 * s + wide(view, "#{item[:label]} ", 11, false) * s + 2 * s, y, h, shown(item), 12, true, typing ? PINK : INK)
        return unless item[:kind] == :pick
        t = [[-4, -2], [4, -2], [0, 3]].map { |u, v| Geom::Point3d.new(x + w - 10 * s + u * s, y + h / 2 + v * s, 0) }
        view.drawing_color = Sketchup::Color.new(*GREY)
        view.draw2d(GL_TRIANGLES, t)
      end
    end

    def box(view, x, y, w, h)
      view.draw2d(GL_QUADS, [[x, y], [x + w, y], [x + w, y + h], [x, y + h]].map { |p| Geom::Point3d.new(p[0], p[1], 0) })
    end

    # A thick line, as one filled shape for each piece.
    def stroke(view, x, y, w, h, s, pts, rgb)
      view.drawing_color = Sketchup::Color.new(*rgb)
      half = 1.4 * s
      pts.map { |u, v| [x + w / 2 + u * s, y + h / 2 + v * s] }.each_cons(2) do |a, b|
        l = Math.hypot(b[0] - a[0], b[1] - a[1])
        u, v = (b[0] - a[0]) / l * half, (b[1] - a[1]) / l * half
        q = [[a[0] - u - v, a[1] - v + u], [b[0] + u - v, b[1] + v + u], [b[0] + u + v, b[1] + v - u], [a[0] - u + v, a[1] - v - u]]
        view.draw2d(GL_QUADS, q.map { |c| Geom::Point3d.new(c[0], c[1], 0) })
      end
    end

    def square(view, x, y, r)
      view.draw2d(GL_QUADS, [[-r, -r], [r, -r], [r, r], [-r, r]].map { |u, v| Geom::Point3d.new(x + u, y + v, 0) })
    end

    def words(view, x, y, h, text, px, bold, rgb)
      return if text.to_s.empty?
      f = Bar.font(px, bold)
      high = view.text_bounds(ORIGIN, text, f).height.to_f
      view.draw_text(Geom::Point3d.new(x, y + (h - high) / 2, 0), text, f.merge(color: Sketchup::Color.new(*rgb)))
    end
  end
end
