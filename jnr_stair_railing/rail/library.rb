module JNRRailing
  module Library
    FILES = { 'types' => 'railing_types.json', 'profiles' => 'profiles.json' }.freeze unless const_defined?(:FILES, false)
    extend JNRStairRailing::Library
  end
end
