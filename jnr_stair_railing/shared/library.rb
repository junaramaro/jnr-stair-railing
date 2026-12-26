require 'json'
require 'fileutils'

module JNRStairRailing
  # The user's own types and profiles, shared by all models. Kept outside the
  # plugin folder, so updating or removing the plugin does not delete them.
  # Stair types and railing types each have a file. Profiles are shared.
  module Library
    def dir
      base = ENV['APPDATA'] || File.join(ENV['HOME'] || Dir.pwd, 'Library', 'Application Support')
      File.join(base.dup.force_encoding('UTF-8'), 'JNR', 'Library')
    end

    def path(kind)
      File.join(dir, self::FILES.fetch(kind))
    end

    def read(kind)
      f = path(kind)
      return {} unless File.exist?(f)
      stamp = [File.mtime(f), File.size(f)]
      @cache ||= {}
      return @cache[kind][1].dup if @cache[kind] && @cache[kind][0] == stamp
      data = JSON.parse(File.read(f, encoding: 'UTF-8'))
      items = data.is_a?(Hash) && data['items'].is_a?(Hash) ? data['items'] : raise(JSON::ParserError, 'no items')
      @cache[kind] = [stamp, items]
      items.dup
    rescue JSON::ParserError
      # A damaged file is set aside, never overwritten.
      File.rename(f, "#{f}.damaged-#{Time.now.to_i}")
      {}
    end

    # Reads again before writing, so two open SketchUp windows do not undo each other.
    def change(kind)
      FileUtils.mkdir_p(dir)
      items = read(kind)
      result = yield(items)
      f = path(kind)
      tmp = "#{f}.#{Process.pid}.tmp"
      File.write(tmp, JSON.pretty_generate('app' => 'JNR', 'version' => 1, 'items' => items), encoding: 'UTF-8')
      File.rename(tmp, f)
      result
    end

    def put(kind, name, data)
      change(kind) { |i| i[name] = data }
    end

    def delete(kind, name)
      change(kind) { |i| i.delete(name) }
    end
  end
end
