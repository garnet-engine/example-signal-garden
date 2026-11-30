require "spec"
require "garnet-engine"
require "garnet-engine/default_plugins"
require "garnet-text-harfbuzz"
require "harfbuzz/testing"
require "../smoke"

alias Garden = Garnet::Examples::SignalGarden

private def garden(tape : Garnet::Input::Tape? = nil) : Garnet::World
  world = Garnet::World.new(fixed_seconds: Garden::STEP, max_fixed_steps: 5)
  world.add_resource(Garnet::Scene::Screen.new(390, 760, 1))
  world.add_plugins(Garnet::DefaultPlugins.headless(project_dir: File.expand_path("..", __DIR__)))
  world.add_plugin(Garden::Station.new)
  world.plugin(Garnet::Input::Plugin).replay(tape) if tape
  world
end

# Flies right with the left stick for *frames* frames.
private def fly_right(frames : Int32) : Garnet::Input::Tape
  Garnet::Input::Tape.build(&.stick(0, move_x: 1).wait(frames))
end

describe Garden::Station do
  it "extracts world geometry together with a billboard and a captured 2D display" do
    world = garden
    world.frame(Garden::STEP)
    frame = Garden::Station.extract_frame(world, 320, 360)
    frame.any?(&.surface).should be_true
    frame.any?(&.skin).should be_true
    frame.shadow.should_not be_nil
    frame.outline.should_not be_nil
  ensure
    world.try &.close
  end

  it "moves on fixed ticks, acquires a signal, and changes camera projection" do
    world = garden(fly_right(90))
    world.frame(Garden::STEP)
    original = Garden::Station.extract_frame(world, 320, 360).view_projection
    90.times { world.frame(Garden::STEP) }
    world.resource(Garden::Survey).score.should eq(1)
    world.emit(Garden::ToggleProjection.new)
    world.frame(Garden::STEP)
    Garden::Station.extract_frame(world, 320, 360).view_projection.should_not eq(original)
    world.emit(Garden::Reset.new)
    world.frame(Garden::STEP)
    world.resource(Garden::Survey).score.should eq(0)
  ensure
    world.try &.close
  end

  it "shows a pulse as translucent geometry and can disable the beacon light" do
    world = garden
    world.frame(Garden::STEP)
    blended = Garden::Station.extract_frame(world, 320, 360).count(&.material.alpha.blend?)
    world.emit(Garden::Pulse.new)
    world.frame(Garden::STEP)
    Garden::Station.extract_frame(world, 320, 360).count(&.material.alpha.blend?).should eq(blended + 1)
    world.emit(Garden::ToggleBeacon.new)
    world.frame(Garden::STEP)
    Garden::Station.extract_frame(world, 320, 360).environment.lights.size.should eq(1)
  ensure
    world.try &.close
  end

  it "publishes the pilot pose on elapsed time and composes movement with its station parent" do
    world = garden(fly_right(10))
    pilot = Garden::Station.extract_frame(world, 320, 360).find(&.skin).not_nil!
    initial = pilot.skin.not_nil!.packed_matrices
    # Half a fixed tick advances idle animation before the first movement tick.
    world.frame(Garden::STEP / 2)
    idle = Garden::Station.extract_frame(world, 320, 360).find(&.skin).not_nil!
    idle.transform[0, 3].should eq(pilot.transform[0, 3])
    idle.skin.not_nil!.packed_matrices[13].should be_close(0.08 * (1.0 / 120) / 0.4, 0.00001)
    pilot.skin.not_nil!.packed_matrices.should eq(initial)
    world.frame(Garden::STEP / 2)
    moved = Garden::Station.extract_frame(world, 320, 360).find(&.skin).not_nil!
    moved.transform[0, 3].should be_close(2.35 / 60, 0.00001)
    root = Garden::Station.first_entity(world, Garden::StationRoot).not_nil!
    root << Garnet::Scene::Components::Transform3D.new(position: Garnet::Math::Vec3.new(1, 0, 0))
    nested = Garden::Station.extract_frame(world, 320, 360).find(&.skin).not_nil!
    nested.transform[0, 3].should be_close(1 + moved.transform[0, 3], 0.00001)
    nested.skin.not_nil!.packed_matrices.should eq(moved.skin.not_nil!.packed_matrices)
  ensure
    world.try &.close
  end
end

describe Garden::Console do
  it "plays the scripted phone session: drag, camera, pulse and the settings dialog" do
    world = garden
    world.add_plugin(Garnet::App::Rendering.new)
    font = Garnet::Text::HarfBuzzFont.load(Garnet::Content::FileSource.new(HarfBuzz::Testing::SANS))
    world.add_plugin(Garden::Console.new(Garnet::Text::FontFamily.new([font.as(Garnet::Text::Font)])))
    world.add_plugin(Garden::Smoke.new)
    world.driver = Garnet::HeadlessDriver.new(frames: Garden::Smoke::FRAMES + 10, seconds: Garden::STEP)
    world.run # raises unless the session passes
    world.resource(Garden::Smoke::State).saw_settings?.should be_true
  end
end
