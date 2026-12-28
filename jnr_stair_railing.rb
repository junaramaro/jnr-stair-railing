# JNR Stair and Railing for SketchUp 2020 and later.
require 'sketchup.rb'
require 'extensions.rb'

module JNRStairRailing
  VERSION = '2.17.1'.freeze unless const_defined?(:VERSION, false)
  unless file_loaded?(__FILE__)
    dir = __dir__.dup
    dir.force_encoding('UTF-8') if dir.respond_to?(:force_encoding)
    ext = SketchupExtension.new('JNR Stair and Railing', File.join(dir, 'jnr_stair_railing', 'main'))
    ext.description = 'Stairs, ramps, railings and slab edges with types you can edit, that follow each other when they change.'
    ext.version = VERSION
    ext.creator = 'JNR'
    ext.copyright = '2026 JNR'
    Sketchup.register_extension(ext, true)
    file_loaded(__FILE__)
  end
end
