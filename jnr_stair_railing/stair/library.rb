module JNRStair
  module Library
    FILES = { 'types' => 'stair_types.json', 'profiles' => 'profiles.json' }.freeze unless const_defined?(:FILES, false)
    extend JNRStairRailing::Library
  end
end
