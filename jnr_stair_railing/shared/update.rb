require 'zlib'

module JNRStairRailing
  # Installs a newer version from an .rbz file. The file is read completely first, so that a wrong,
  # damaged or older one is found before anything is replaced. SketchUp itself does the installing.
  module Update
    LOADER = 'jnr_stair_railing.rb'.freeze
    OURS = %r{\A(jnr_stair_railing\.rb|jnr_stair\.rb|jnr_railing\.rb|jnr_stair_railing(/[\w .-]+)*/?)\z}.freeze
    NAME = 'JNR Stair and Railing'.freeze
    MOST = 50_000_000 # bytes, far more than this extension will ever be

    module_function

    # True from a finished update until the restart. The files are new then, and what runs is old.
    def waiting?() !@done.nil? end

    def remind
      UI.messagebox("Version #{@done} is installed.\n\nSave your model, close all SketchUp windows and open SketchUp again to use it.")
      nil
    end

    def ask
      return remind if waiting?
      path = UI.openpanel("Choose the new #{NAME} file", folder, 'SketchUp extension|*.rbz||')
      path && install(path)
    end

    # Where the last one was, or else the downloads.
    def folder
      last = Sketchup.read_default('JNR_Stair_Railing', 'update_folder', '').to_s
      home = (ENV['USERPROFILE'] || ENV['HOME']).to_s.dup.force_encoding('UTF-8').tr('\\', '/')
      [last, "#{home}/Downloads"].find { |d| !d.empty? && File.directory?(d) }
    end

    def install(path)
      new = begin
        version_in(path)
      rescue RuntimeError, SystemCallError, Zlib::Error => e
        why = e.is_a?(RuntimeError) ? e.message : 'It can not be read. It may be damaged or still downloading.'
        UI.messagebox("#{File.basename(path)} was not installed.\n\n#{why}\n\nNothing was changed.")
        return nil
      end
      order = compare(new, VERSION)
      if order <= 0
        text = order.zero? ? "You already have version #{VERSION}. Install it again?" : "This file is older. It has version #{new}, and you have #{VERSION}. Go back to the older one?"
        return nil unless UI.messagebox(text, MB_YESNO) == IDYES
      end
      Sketchup.write_default('JNR_Stair_Railing', 'update_folder', File.dirname(path).tr('\\', '/'))
      Sketchup.install_from_archive(path)
      @done = new
      Window.close
      remind
      true
    rescue Interrupt # the user said no to SketchUp's own question
      nil
    rescue StandardError => e
      UI.messagebox("SketchUp could not install it.\n\n#{e.message}\n\nTry Extensions > Extension Manager > Install Extension instead.")
      nil
    end

    def compare(a, b)
      x, y = [a, b].map { |v| v.split('.').map(&:to_i) }
      n = [x.length, y.length].max
      (x + [0] * (n - x.length)) <=> (y + [0] * (n - y.length))
    end

    # The version in the file. Raises when it is not a whole copy of this extension.
    def version_in(path)
      files = read(path)
      raise "This is another extension, not #{NAME}." unless files.key?(LOADER)
      odd = files.keys.reject { |n| n =~ OURS && !n.split('/').include?('..') }
      raise "It has files that do not belong to #{NAME}, such as #{odd[0]}." if odd.any?
      raise 'Parts of the extension are missing in it.' unless %w[main.rb commands.rb panel.html].all? { |f| files.key?("jnr_stair_railing/#{f}") }
      files[LOADER][/^\s*VERSION = '(\d+(?:\.\d+)+)'/, 1] || raise('It does not say which version it is.')
    end

    # An .rbz is a zip. => { name => contents }, each one checked against its own sum.
    def read(path)
      raise 'It is too large to be this extension.' if File.size(path) > MOST
      data = File.binread(path)
      at = data.rindex("PK\x05\x06".b)
      raise 'It is not a SketchUp extension, or it is damaged or still downloading.' unless at && data.bytesize >= at + 22
      count, _size, pos = data[at + 10, 10].unpack('vVV')
      out = {}
      whole = 0
      count.times do
        raise 'It is damaged. Download it again.' unless data[pos, 4] == "PK\x01\x02".b && data.bytesize >= pos + 46
        way, sum, packed, full, n, extra, note = data[pos + 10, 2].unpack('v') + data[pos + 16, 12].unpack('VVV') + data[pos + 28, 6].unpack('vvv')
        start = data[pos + 42, 4].unpack('V')[0]
        name = data[pos + 46, n].to_s.force_encoding('UTF-8')
        raise 'It is damaged. Download it again.' unless name.valid_encoding?
        name = name.tr('\\', '/')
        pos += 46 + n + extra + note
        whole += full
        raise 'It is too large to be this extension.' if whole > MOST
        next if name.end_with?('/')
        raise 'It is damaged. Download it again.' unless data[start, 4] == "PK\x03\x04".b && data.bytesize >= start + 30
        body = data[start + 30 + data[start + 26, 4].unpack('vv').inject(:+), packed].to_s
        text = way.zero? ? body : unpack(body)
        raise 'It is damaged. Download it again.' unless text.bytesize == full && Zlib.crc32(text) == sum
        out[name] = text
      end
      out
    end

    def unpack(body)
      z = Zlib::Inflate.new(-Zlib::MAX_WBITS)
      z.inflate(body)
    ensure
      z.close if z
    end
  end
end
