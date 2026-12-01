require "garnet-engine"
require "garnet-ecs/gameplay"
require "garnet-model-gltf"
require "garnet-model-scene"
require "garnet-vector"
require "./shaders/pulse"

module Garnet::Examples::SignalGarden
  include Garnet::Prelude
  alias G = Garnet::Graphics
  alias S = Garnet::Scene::Components
  alias M = Garnet::Math

  CLEAR = Color.new(0.015, 0.035, 0.065, 1)
  INK   = Color.new(0.033_f32, 0.085_f32, 0.13_f32, 1_f32)
  CYAN  = Color.new(0.11_f32, 0.85_f32, 0.83_f32, 1_f32)
  AMBER = Color.new(0.95, 0.46, 0.12, 1)
  WHITE = G::TextureRegion.new(G::Drawing.white)

  STEP    = 1_f32 / 60
  SIGNALS = {Vec3.new(1.8, 0, 1.45), Vec3.new(-2.1, 0, -0.55), Vec3.new(0.5, 0, -2.05)}
  HOME    = Vec3.new(0, 0, 1.45)
  PULSE   = 0.58_f32 # seconds a pulse lasts

  # Survey progress and console options.
  class Survey
    property score = 0
    property pulse_time = 0_f32
    property? perspective = true
    property? beacon = true
  end

  # Analog steering from a drag on the stage, X right and Z toward the viewer.
  class Steering
    property x = 0_f32
    property z = 0_f32
  end

  # Camera aspect ratio resource synced by Console (or offscreen extraction).
  class CameraAspect
    property value : Float32 = 1_f32
  end

  # Skinned rover animation player and clips stored as a world resource.
  class RoverRig
    getter player : Model::Player
    getter idle : Model::Clip
    getter cruise : Model::Clip

    def initialize(@player, @idle, @cruise)
    end
  end

  # The rover's simulated state; its visuals bob around it.
  struct Rover < Component
    getter position : Vec3
    getter yaw : Float32
    getter target_yaw : Float32
    getter? moving : Bool

    def initialize(@position = HOME, @yaw = 0_f32, @target_yaw = 0_f32, @moving = false)
    end
  end

  struct Signal < Component
    getter index : Int32

    def initialize(@index)
    end
  end

  struct StationRoot < Component
  end

  struct StationCamera < Component
  end

  struct Guide < Component
  end

  struct ArchDisplay < Component
  end

  struct PulseRing < Component
  end

  # Requests, emitted by the HUD (or anything else).
  record Pulse
  record ToggleProjection
  record ToggleBeacon
  record Reset
  # Emitted when a signal is recovered.
  record Recovered, score : Int32

  # Pure ECS field station plugin: one 3D hierarchy with a skinned glTF rover,
  # procedural and instanced geometry, a billboard companion, a captured 2D
  # display and three collectible signals.
  class Station
    include Plugin

    private PULSE_MATERIAL = G::Fragment3D.new(Shaders::Pulse::PULSE_FRAGMENT, Shaders::Pulse::PulseParameters)
    private PULSE_MESH     = Model::Geometry.revolve([Vec2.new(0.83, 0), Vec2.new(1.0, 0)], sides: 32)
    private PANEL_MATERIAL = G::Material3D.new(unlit: true, alpha: :cutout)

    def build(world : World) : Nil
      world.resource(Survey) { Survey.new }
      world.resource(Steering) { Steering.new }
      world.resource(CameraAspect) { CameraAspect.new }

      # A 3D root: 2D cameras skip it; the stage shows it through View3D.
      root = world.spawn(Name.new("station"), StationRoot.new, S::Scene3DRoot.new)
      world.spawn(Name.new("camera"), StationCamera.new, parent: root)
      shadow = world.spawn(S::Camera3D.orthographic(11_f32),
        S::Transform3D.new(M::Mat4.look_at(Vec3.new(-4, 8, 3), Vec3.new, Vec3.new(0, 1, 0)).inverse_affine_3d?.not_nil!),
        parent: root)
      root << S::ShadowView3D.new(shadow, G::RenderTarget.new(192, 192), strength: 0.58_f32)
      root << S::Outline3D.new(G::Outline3D.new(CYAN, 1.3_f32))
      Station.apply_environment(world, root)
      build_deck(world, root)

      world.add_plugin(Model::Scene::Plugin.new(phase: :update)) unless world.plugin?(Model::Scene::Plugin)
      pilot = world.spawn(Name.new("rover"), Rover.new, S::Highlight3D.new, parent: root)
      drone, idle, cruise = rover
      player = drone.instantiate
      player.play(idle, loop: true)
      world.add_resource(RoverRig.new(player, idle, cruise))
      pilot << Model::Scene::Animator.new(player)

      world.spawn(Name.new("guide"), Guide.new, S::Billboard3D.new(upright: true),
        G::Components::Sprite.new(guide_sprite, width: 0.54_f32, height: 0.54_f32), parent: root)
      world.spawn(Name.new("display"), ArchDisplay.new,
        S::Plane2D.new(G::RenderTarget.new(128, 64), 1.85_f32, 0.93_f32, PANEL_MATERIAL),
        S::Transform3D.new(position: Vec3.new(-0.99, 1.62, -2.65)), parent: root)
      world.spawn(Name.new("pulse"), PulseRing.new, S::Visibility.new(false), parent: root)

      Station.redraw_display(world)
      Station.aim(world, 1_f32)

      world.schedule.add(:fixed_update, name: "station.requests") { |w, _| requests(w) }
      world.schedule.add(:fixed_update, 10, name: "station.rover") { |w, _| drive(w) }
      world.schedule.add(:update, name: "station.visuals") { |w, _| animate(w) }
    end

    def self.first_entity(world : World, marker : T.class) : Entity? forall T
      found : Entity? = nil
      world.query(marker) do |entity, _|
        found = entity
        break
      end
      found
    end

    # Aims the station camera for a view of *aspect* (width / height).
    def self.aim(world : World, aspect : Float32) : Nil
      world.resource(CameraAspect).value = aspect
      camera = first_entity(world, StationCamera) || return
      survey = world.resource(Survey)
      vertical = 7.7_f32 / {aspect, 1_f32}.min
      camera << (survey.perspective? ? S::Camera3D.perspective(2_f32 * ::Math.atan(vertical / 19_f32)) : S::Camera3D.orthographic(vertical))
      eye = Vec3.new(0, 6.5, 7.4)
      camera << S::Transform3D.new(M::Mat4.look_at(eye, Vec3.new(0, 0.42, 0), Vec3.new(0, 1, 0)).inverse_affine_3d?.not_nil!)
    end

    # Extracts the station using `Scene::Plugin` (for tests and offscreen use).
    def self.extract_frame(world : World, width : Int32, height : Int32) : G::Frame3D
      aim(world, width.to_f32 / height)
      root = first_entity(world, StationRoot).not_nil!
      camera = first_entity(world, StationCamera).not_nil!
      Garnet::Scene::Transforms.propagate(world)
      world.plugin(Garnet::Scene::Plugin).scene.extract_3d(root, camera, G::RenderTarget.new(width, height), clear: CLEAR)
    end

    # A top-down navigation view using the simulation's world positions.
    def self.radar(world : World) : G::Drawing
      score = world.resource(Survey).score
      position = first_entity(world, Rover).try(&.[Rover].position) || HOME
      G::Drawing.record do |canvas|
        canvas.draw(RADAR_BACKGROUND)
        SIGNALS.each_with_index do |point, index|
          next if index < score
          x, y = radar_point(point)
          color = index == score ? AMBER : CYAN.lerp(INK, 0.48_f32)
          canvas.save do
            canvas.translate(x, y)
            canvas.fill(RADAR_SIGNAL, color)
          end
        end
        x, y = radar_point(position)
        canvas.translate(x, y)
        canvas.fill(RADAR_ROVER, Color::WHITE)
      end
    end

    def self.apply_environment(world : World, root : Entity? = nil) : Nil
      target = root || first_entity(world, StationRoot) || return
      lights = [
        G::Light3D.directional(Vec3.new(-4, 8, 3), color: Color.new(0.68_f32, 0.82_f32, 1_f32, 1_f32), intensity: 0.76_f32),
      ]
      lights << G::Light3D.point(Vec3.new(0, 1.7, -2.25), 5_f32, AMBER, 1.2_f32) if world.resource(Survey).beacon?
      target << S::Environment3D.new(G::Environment3D.new(lights: lights,
        fog: G::Fog3D.new(CLEAR, 0.033_f32), ground_fog: G::Fog3D.new(INK, 0.024_f32, 0_f32, 0.65_f32)))
    end

    def self.redraw_display(world : World) : Nil
      display = first_entity(world, ArchDisplay) || return
      survey = world.resource(Survey)
      display << G::Components::Picture.new(G::Drawing.record do |canvas|
        canvas.fill(Vector::Path.build { |p| p.round_rect(0, 0, 128, 64, 7) }, INK)
        canvas.fill(Vector::Path.build { |p| p.rect(12, 10, 104, 4) }, survey.beacon? ? CYAN : AMBER)
        3.times do |index|
          color = index < survey.score ? CYAN : (index == survey.score ? AMBER : CLEAR)
          canvas.fill(Vector::Path.build { |p| p.round_rect(12 + index * 36, 23, 29, 29, 4) }, color)
        end
      end)
    end

    private def requests(world : World) : Nil
      survey = world.resource(Survey)
      survey.pulse_time = world.events(Pulse).empty? ? {survey.pulse_time - STEP, 0_f32}.max : PULSE
      unless world.events(ToggleProjection).empty?
        survey.perspective = !survey.perspective?
        Station.aim(world, world.resource(CameraAspect).value)
      end
      unless world.events(ToggleBeacon).empty?
        survey.beacon = !survey.beacon?
        Station.apply_environment(world)
        Station.redraw_display(world)
      end
      reset(world) unless world.events(Reset).empty?
    end

    # Moves the rover from steering (or the `:move` action) and collects signals.
    private def drive(world : World) : Nil
      pilot = Station.first_entity(world, Rover) || return
      survey = world.resource(Survey)
      steering = world.resource(Steering)
      rig = world.resource(RoverRig)
      x, z = world.resource(Actions).vec2(:move)
      x, z = steering.x, steering.z if x == 0 && z == 0
      rover = pilot[Rover]
      moving = x.abs + z.abs > 0.015_f32
      if moving != rover.moving?
        rig.player.play(moving ? rig.cruise : rig.idle, loop: true, fade: 140.milliseconds)
      end
      target_yaw = moving ? ::Math.atan2(x, z).to_f32 : rover.target_yaw
      yaw = rover.yaw + ::Math.atan2(::Math.sin(target_yaw - rover.yaw), ::Math.cos(target_yaw - rover.yaw)).to_f32 * 0.20_f32
      proposed = rover.position + Vec3.new(x * STEP * 2.35, 0, z * STEP * 2.35)
      position = Vec3.new(proposed.x.clamp(-2.65_f32, 2.65_f32), 0_f32, proposed.z.clamp(-2.3_f32, 2.35_f32))
      pilot << Rover.new(position, yaw, target_yaw, moving)
      if target = SIGNALS[survey.score]?
        reach = survey.pulse_time > 0 ? 1.08_f32 : 0.48_f32
        delta = position - target
        if delta.dot(delta) <= reach * reach
          world.query(Signal, Mut(S::Visibility)) do |_, signal, visibility|
            visibility.value = S::Visibility.new(false) if signal.index == survey.score
          end
          survey.score += 1
          world.emit(Recovered.new(survey.score))
          Station.redraw_display(world)
        end
      end
    end

    private def reset(world : World) : Nil
      survey = world.resource(Survey)
      survey.score = 0
      survey.pulse_time = 0_f32
      steering = world.resource(Steering)
      steering.x = steering.z = 0_f32
      if pilot = Station.first_entity(world, Rover)
        pilot << Rover.new
      end
      world.query(Mut(S::Visibility), has: {Signal}) { |_, visibility| visibility.value = S::Visibility.new(true) }
      Station.redraw_display(world)
    end

    # Bobbing, spinning and the pulse ring, on game time.
    private def animate(world : World) : Nil
      pilot = Station.first_entity(world, Rover) || return
      time = world.game_time.elapsed.total_seconds.to_f32
      survey = world.resource(Survey)
      rover = pilot[Rover]
      wave = ::Math.sin(time * 4_f32)
      pilot << S::Transform3D.new(position: rover.position + Vec3.new(0, 0.43 + wave * 0.055, 0),
        orientation: Quaternion.axis_angle(Vec3.new(0, 1, 0), rover.yaw))
      if guide = Station.first_entity(world, Guide)
        guide << S::Transform3D.new(position: rover.position + Vec3.new(-0.75, 1.02 + wave * 0.11, 0.1))
      end
      if pulse_ring = Station.first_entity(world, PulseRing)
        pulse_ring << S::Visibility.new(survey.pulse_time > 0)
        if survey.pulse_time > 0
          visible = survey.pulse_time / PULSE
          radius = 0.36_f32 + (1_f32 - visible) * 0.8_f32
          parameters = Shaders::Pulse::PulseParameters.new
          parameters.remaining = visible
          pulse_ring << S::MeshDrawable3D.new(PULSE_MESH, G::Material3D.new(tint: CYAN,
            alpha: :blend, unlit: true, program: PULSE_MATERIAL, parameters: G::ShaderParameters.new(parameters), casts_shadow: false))
          pulse_ring << S::Transform3D.new(M::Mat4.identity.translate(rover.position.x, 0.065_f32, rover.position.z).scale(radius, 1_f32, radius))
        end
      end
      world.query(Signal, Mut(S::Transform3D)) do |_, signal, transform|
        height = 0.43_f32 + ::Math.sin(time * 3_f32 + signal.index) * 0.10_f32
        p = SIGNALS[signal.index]
        transform.value = S::Transform3D.new(M::Mat4.identity.translate(p.x, height, p.z).rotate_y(time * 1.4_f32))
      end
    end

    private RADAR_BACKGROUND = G::Drawing.record do |canvas|
      canvas.fill(Vector::Path.build { |p| p.round_rect(0, 0, 96, 74, 8) }, INK)
      [24, 48, 72].each do |x|
        canvas.fill(Vector::Path.build { |p| p.rect(x, 8, 1, 58) }, CLEAR)
      end
      [21, 37, 53].each do |y|
        canvas.fill(Vector::Path.build { |p| p.rect(8, y, 80, 1) }, CLEAR)
      end
    end
    private RADAR_SIGNAL = Vector::Path.build { |p| p.circle(0, 0, 3.8_f32) }
    private RADAR_ROVER  = Vector::Path.build { |p| p.circle(0, 0, 3.1_f32) }

    private def self.radar_point(point : Vec3) : Tuple(Float32, Float32)
      {48_f32 + point.x * 13_f32, 37_f32 + point.z * 11.5_f32}
    end

    private def build_deck(world : World, root : Entity) : Nil
      base = Model::Geometry.revolve([Vec2.new(0.01, -0.44), Vec2.new(4.15, -0.40),
                                      Vec2.new(4.5, -0.18), Vec2.new(4.44, 0)], sides: 16)
      add(world, root, base, INK)
      floor = G::Mesh3D.new(G::Mesh3D::PLANE.positions, G::Mesh3D::PLANE.indices, uvs: G::Mesh3D::PLANE.uvs)
      tiles = Bytes.new(32 * 32 * 4) do |i|
        cell, channel = i.divmod(4)
        x, y = cell % 32, cell // 32
        edge = x % 8 == 0 || y % 8 == 0
        channels = edge ? {22_u8, 55_u8, 80_u8, 255_u8} : {11_u8, 28_u8, 45_u8, 255_u8}
        channels[channel]
      end
      tile_map = G::Texture.new(G::Image.new(32, 32, tiles, color_space: G::ColorSpace::Linear))
      world.spawn(S::MeshDrawable3D.new(floor, G::Material3D.new(texture: tile_map, sampler: G::Sampler3D.new(filter: :nearest))),
        S::Transform3D.new(M::Mat4.identity.translate(-3.18_f32, 0.015_f32, 2.94_f32).rotate_x(::Math::PI.to_f32 / 2).scale(6.36_f32, 5.88_f32, 1_f32)),
        parent: root)

      post = Model::Geometry.revolve([Vec2.new(0.18, 0), Vec2.new(0.15, 0.12),
                                      Vec2.new(0.08, 0.76), Vec2.new(0.18, 0.88), Vec2.new(0, 0.9)], sides: 8)
      group = Model::Builder.new
      [-3.03_f32, 3.03_f32].each do |x|
        [-2.65_f32, -1.36_f32, -0.05_f32, 1.26_f32, 2.57_f32].each do |z|
          group.place(post, G::Material3D.new(tint: CYAN), transform: M::Mat4.identity.translate(x, 0_f32, z))
        end
      end
      world.spawn(S::Drawables3D.new(group.finish.pose.draws), parent: root)
      arch = Model::Geometry.tube([Vec3.new(-1.25, 0, -2.75), Vec3.new(-1.25, 1.6, -2.75),
                                   Vec3.new(-0.85, 1.92, -2.75), Vec3.new(0.85, 1.92, -2.75),
                                   Vec3.new(1.25, 1.6, -2.75), Vec3.new(1.25, 0, -2.75)], 0.09_f32, sides: 8, caps: true)
      add(world, root, arch, AMBER)
      crystal = Model::Geometry.revolve([Vec2.new(0, -0.24), Vec2.new(0.23, 0),
                                         Vec2.new(0, 0.43)], sides: 6)
      SIGNALS.each_with_index do |point, index|
        signal = add(world, root, crystal, index.even? ? AMBER : CYAN, unlit: true)
        signal << Signal.new(index)
        signal << S::Visibility.new(true)
        signal << S::Transform3D.new(position: point)
        mark = add(world, root, Model::Geometry.revolve([Vec2.new(0.41, 0.04), Vec2.new(0.46, 0.04)], sides: 16),
          index.even? ? AMBER : CYAN, unlit: true)
        mark << S::Transform3D.new(position: point)
      end
    end

    private def add(world : World, root : Entity, mesh : G::Mesh3D, color : Color, *, unlit = false) : Entity
      world.spawn(S::MeshDrawable3D.new(mesh, G::Material3D.new(tint: color, unlit: unlit)), parent: root)
    end

    private def guide_sprite : G::TextureRegion
      pattern = ["....yy....", "...yyyy...", "..ytwwty..", ".yttwwtty.", "yyttttttyy", ".yyttttyy.", "...yyyy...", "....yy...."]
      pixels = Bytes.new(10 * pattern.size * 4) do |i|
        pixel, channel = i.divmod(4)
        case pattern[pixel // 10][pixel % 10]
        when 'y' then {235_u8, 128_u8, 42_u8, 255_u8}[channel]
        when 't' then {45_u8, 181_u8, 171_u8, 255_u8}[channel]
        when 'w' then 255_u8
        else          0_u8
        end
      end
      G::TextureRegion.new(G::Texture.new(G::Image.new(10, pattern.size, pixels)))
    end

    private def rover : Tuple(Model::Asset, Model::Clip, Model::Clip)
      asset = Garnet::GLTF.load(Content::MemorySource.new(ROVER_GLTF.to_slice))
      t = [0.seconds, 0.4.seconds, 0.8.seconds]
      idle = Model::Clip.new("Idle", [
        Model::Channel.translation(1, t, [Vec3.new, Vec3.new(0, 0.08, 0), Vec3.new]),
        Model::Channel.weights(0, t, [0_f32, 0.65_f32, 0_f32], 1),
      ])
      cruise = Model::Clip.new("Cruise", [Model::Channel.rotation(1, t, [Quaternion.new,
                                                                         Quaternion.axis_angle(Vec3.new(0, 0, 1), 0.34_f32), Quaternion.new])])
      {asset, idle, cruise}
    end

    # Original low-poly scout silhouette with a single animated upper joint.
    private ROVER_GLTF = begin
      data = IO::Memory.new
      [
        -0.56_f32, -0.12_f32, 0.37_f32, 0.56_f32, -0.12_f32, 0.37_f32,
        0_f32, -0.1_f32, -0.56_f32, 0_f32, 0.38_f32, 0.02_f32,
      ].each { |n| data.write_bytes(n, IO::ByteFormat::LittleEndian) }
      data.write(Bytes.new(16))
      data.write(Bytes[255, 0, 0, 0, 255, 0, 0, 0, 255, 0, 0, 0, 255, 0, 0, 0])
      data.write(Bytes[0, 1, 3, 1, 2, 3, 2, 0, 3, 0, 2, 1])
      [0_f32, 0_f32, 0_f32, 0_f32, 0_f32, 0_f32, 0_f32, 0_f32, 0_f32,
       0_f32, 0.16_f32, 0_f32].each { |n| data.write_bytes(n, IO::ByteFormat::LittleEndian) }
      <<-JSON
        {"asset":{"version":"2.0"},"buffers":[{"byteLength":140,"uri":"data:application/octet-stream;base64,#{Base64.strict_encode(data.to_slice)}"}],
        "bufferViews":[{"buffer":0,"byteLength":48},{"buffer":0,"byteOffset":48,"byteLength":16},{"buffer":0,"byteOffset":64,"byteLength":16},{"buffer":0,"byteOffset":80,"byteLength":12},{"buffer":0,"byteOffset":92,"byteLength":48}],
        "accessors":[{"bufferView":0,"count":4,"componentType":5126,"type":"VEC3"},{"bufferView":1,"count":4,"componentType":5121,"type":"VEC4"},{"bufferView":2,"count":4,"componentType":5121,"normalized":true,"type":"VEC4"},{"bufferView":3,"count":12,"componentType":5121,"type":"SCALAR"},{"bufferView":4,"count":4,"componentType":5126,"type":"VEC3"}],
        "materials":[{"doubleSided":true,"pbrMetallicRoughness":{"baseColorFactor":[0.11,0.85,0.83,1]}}],
        "meshes":[{"name":"Scout","primitives":[{"attributes":{"POSITION":0,"JOINTS_0":1,"WEIGHTS_0":2},"indices":3,"material":0,"targets":[{"POSITION":4}]}]}],
        "nodes":[{"mesh":0,"skin":0,"children":[1]},{"name":"flight"}],"skins":[{"joints":[1]}]}
        JSON
    end
  end
end
