# iPhone entry point. Link engine/native/ios/host.m and text-system/native/system_font.c.
# `--smoke` runs a scripted session through App::Capture and saves the last
# frame as Documents/frame-00090.png.
require "garnet-engine/ios"
require "garnet-text-system"
require "./console"
require "./smoke"

alias Garden = Garnet::Examples::SignalGarden

world = Garnet::World.new(fixed_seconds: Garden::STEP, max_fixed_steps: 5)
world.add_plugins(
  Garnet::DefaultPlugins.new(
    project_dir: __DIR__,
    clear_color: Garden::CLEAR,
  )
)
world.add_plugin(Garden::Station.new)
world.add_plugin(Garden::Console.new(Garnet::Text::SystemFont.family))
if ARGV.includes?("--smoke")
  world.add_plugin(Garden::Smoke.new(File.join(ENV["HOME"], "Documents")))
end
world.run
