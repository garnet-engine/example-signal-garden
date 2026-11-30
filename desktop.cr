# Desktop build of Signal Garden (Metal: the pulse shader is Metal Shading
# Language). Drag on the stage, or use WASD / arrows / the left stick, to fly.
require "garnet-engine/desktop"
require "garnet-text-system"
require "./console"
require "./smoke"

alias Garden = Garnet::Examples::SignalGarden

smoke = ARGV.includes?("--smoke")
world = Garnet::World.new(fixed_seconds: Garden::STEP, max_fixed_steps: 5)
world.add_plugins(
  Garnet::DefaultPlugins.new(
    project_dir: __DIR__,
    title: "Signal Garden",
    width: 390,
    height: 760,
    clear_color: Garden::CLEAR,
    capture_from_env: !smoke,
  )
)
world.add_plugin(Garden::Station.new)
world.add_plugin(Garden::Console.new(Garnet::Text.system_family))
world.add_plugin(Garden::Smoke.new(ENV["GARNET_CAPTURE_DIR"]?)) if smoke
world.run
