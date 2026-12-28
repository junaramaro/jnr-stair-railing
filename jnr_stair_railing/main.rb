require 'sketchup.rb'

module JNRStairRailing
  HOME = File.dirname(__FILE__).dup.force_encoding('UTF-8').freeze unless const_defined?(:HOME, false)

  # Before 2.0.0 these were two extensions. When one of those is running, starting this one too would
  # do everything twice, so it waits for the restart that leaves the old ones out.
  OLD = [[:JNRStair, 'JNR Stair'], [:JNRRailing, 'JNR Railing']].select do |name, _|
    next false unless Object.const_defined?(name)
    m = Object.const_get(name)
    m.const_defined?(:ROOT, false) && !m::ROOT.start_with?(HOME)
  end.map(&:last).freeze unless const_defined?(:OLD, false)

  if OLD.any?
    unless file_loaded?(__FILE__)
      UI.start_timer(1, false) do
        UI.messagebox("JNR Stair and Railing is installed.\n\nRestart SketchUp to start using it. It takes the place of #{OLD.join(' and ')}, and your stairs, railings and saved types stay as they are.\n\nIf you see this again after a restart, remove #{OLD.join(' and ')} in Extensions > Extension Manager.")
      end
      file_loaded(__FILE__)
    end
  else
    require File.join(HOME, 'stair', 'main.rb')
    require File.join(HOME, 'rail', 'main.rb')
    require File.join(HOME, 'shared', 'report.rb')
    require File.join(HOME, 'commands.rb')
  end
end
