require "garnet-ui/plugin"
require "./station"

module Garnet::Examples::SignalGarden
  # Marker components for Console UI nodes adopted into the World.
  struct ConsoleStage < Component
  end

  struct ConsoleView < Component
  end

  struct ConsoleRadar < Component
  end

  struct ConsoleStatus < Component
  end

  # Reactive UI and viewport state for the field console, stored as a World resource.
  class ConsoleState
    alias SS = Garnet::Signals

    getter settings = SS::State(Bool).new(false)
    getter progress = SS::State(Float32).new(0_f32)
    getter beacon = SS::State(Bool).new(true)
    getter dark = SS::State(Bool).new(true)
    property drag : Tuple(Float32, Float32)? = nil
    property target : Tuple(Int32, Int32)? = nil
    property projection : Bool = true
    property last_dark : Bool = true

    def stop(world : World) : Nil
      @drag = nil
      steering = world.resource(Steering)
      steering.x = steering.z = 0_f32
    end

    def steer(world : World, point : Tuple(Float32, Float32)?) : Nil
      if (start = @drag) && point
        steering = world.resource(Steering)
        steering.x = ((point[0] - start[0]) / 50_f32).clamp(-1_f32, 1_f32)
        steering.z = ((point[1] - start[1]) / 50_f32).clamp(-1_f32, 1_f32)
      end
    end
  end

  # Pure ECS field console plugin: header and progress, the stage showing the
  # station through `View3D` (drag on it to fly), the radar, the toolbar, toasts
  # and the settings dialog. Buttons emit the station's request events directly.
  class Console
    include Plugin
    alias SS = Garnet::Signals

    DARK_THEME = UI::Theme.dark.with_colors({
      :background => CLEAR,
      :surface    => INK,
      :primary    => CYAN,
      :accent     => Color.new(0.10_f32, 0.20_f32, 0.27_f32, 1_f32),
    })

    def initialize(@family : Garnet::Text::FontFamily)
    end

    def build(world : World) : Nil
      world.require_plugin(Station)
      state = world.resource(ConsoleState) { ConsoleState.new }
      root = build_layout(world, state)
      world.add_plugin(UI::Plugin.new(root, DARK_THEME))
      world.adopt(root)

      world.schedule.add(:update, 50, name: "console.status") { |w, _| sync_status(w) }
      world.schedule.add(:post_update, Scene::TRANSFORM_ORDER - 50, name: "console.view") { |w, _| frame_view(w) }
    end

    private def sync_status(world : World) : Nil
      state = world.resource(ConsoleState)
      survey = world.resource(Survey)
      ui_root = world.resource(UI::Root)

      if state.beacon.get != survey.beacon?
        world.emit(ToggleBeacon.new)
      end
      if state.dark.get != state.last_dark
        state.last_dark = state.dark.get
        ui_root.theme = state.last_dark ? DARK_THEME : UI::Theme.light
      end

      world.events(Recovered) do |recovered|
        notice = UI::Widgets.toast(ui_root.entity, label(recovered.score == 3 ? "Garden online" : "Signal recovered", 14), duration: 2.seconds)
        notice << S::Transform.new(y: -61_f32)
      end

      score = survey.score
      if state.progress.get != score / 3_f32
        state.progress.set(score / 3_f32)
        text = score == 3 ? "All signals recovered" : (score == 0 ? "Recover the three lost signals" : "Signals recovered   #{score} / 3")
        world.query(ConsoleStatus) do |entity, _|
          entity << UI::Caption.new(label(text, 13))
        end
      end
    end

    # Sizes the 3D view to the stage, aims the camera and updates the radar.
    private def frame_view(world : World) : Nil
      frame = world.plugin?(UI::Plugin).try(&.frame) || return
      stage = Station.first_entity(world, ConsoleStage) || return
      view = Station.first_entity(world, ConsoleView) || return
      radar = Station.first_entity(world, ConsoleRadar) || return
      station_root = Station.first_entity(world, StationRoot) || return
      station_camera = Station.first_entity(world, StationCamera) || return

      state = world.resource(ConsoleState)
      survey = world.resource(Survey)
      box = frame.box(stage)
      return unless box.width > 4 && box.height > 4
      width, height = box.width.round.to_i, box.height.round.to_i
      if state.target != {width, height} || state.projection != survey.perspective?
        state.target = {width, height}
        state.projection = survey.perspective?
        Station.aim(world, width.to_f32 / height)
        view << S::View3D.new(station_root, station_camera, G::RenderTarget.new(width, height), CLEAR)
        view << S::Affine.new(Mat4.identity.scale(box.width / width, box.height / height))
      end
      radar << UI::Picture.new((!state.settings.get && box.width >= 150 && box.height >= 100) ? Station.radar(world) : nil)
    end

    private def build_layout(world : World, state : ConsoleState) : Entity
      root = UI::Widgets.panel(style(Layout::Style.new(padding: 12_f32, gap: 9_f32)))
      root << UI::BoxStyle.new(fill: :background)

      header = UI::Widgets.panel(style(Layout::Style.new(gap: 2_f32, shrink: 0_f32)))
      header << theme_label("FIELD STATION", 11, :primary)
      header << theme_label("Signal Garden", 28)
      status_label = theme_label("Recover the three lost signals", 13, :muted)
      status_label << ConsoleStatus.new
      header << status_label
      header << UI::Widgets.progress(state.progress, label: "Signals recovered", height: 5_f32)
      root << header

      stage = UI::Widgets.panel(UI::Style.new(layout: Layout::Style.new(grow: 1_f32, basis: Layout::Length.points(0_f32)), clip: true))
      stage << ConsoleStage.new
      stage << UI::BoxStyle.new(fill: :surface, radius: 16_f32)
      stage << UI::Interactive.new(UI::Interaction.new(focusable: false))
      view = UI::Widgets.panel(style(Layout::Style.new(absolute: true)))
      view << ConsoleView.new
      stage << view
      radar = UI::Widgets.picture(style: style(Layout::Style.new(absolute: true, x: 12, y: 12, width: 96, height: 74)))
      radar << ConsoleRadar.new
      stage << radar
      root << stage
      wire_stage_drag(stage)

      root << theme_label("Drag in the garden to fly. Tap Pulse near a signal.", 12, :muted)
      toolbar = UI::Widgets.toolbar(style(Layout::Style.new(direction: :row, gap: 7_f32, shrink: 0_f32)))
      toolbar << action(world, "Pulse", "pulse", primary: true) { |w| w.emit(Pulse.new) }
      toolbar << action(world, "Camera", "camera") { |w| w.emit(ToggleProjection.new) }
      toolbar << action(world, "Settings", "settings") do |w|
        s = w.resource(ConsoleState)
        s.stop(w)
        s.settings.set(true)
      end
      root << toolbar

      dialog = UI::Widgets.dialog(root, state.settings, 280_f32, 224_f32, label: "Station settings")
      dialog << theme_label("  Station settings", 21)
      switches = UI::Widgets.panel(style(Layout::Style.new(gap: 5_f32, padding: 10_f32)))
      switches << UI::Widgets.switch(state.beacon, label("Beacon light", 14))
      switches << UI::Widgets.checkbox(state.dark, label("Dark console", 14))
      switches.children.each { |child| child << UI::Foreground.new(:foreground) }
      dialog << switches
      actions = UI::Widgets.toolbar(style(Layout::Style.new(direction: :row, gap: 6_f32, padding: 10_f32)))
      actions << action(world, "Reset", "reset") do |w|
        w.emit(Reset.new)
        w.resource(ConsoleState).settings.set(false)
      end
      actions << action(world, "Done", "done", primary: true) do |w|
        w.resource(ConsoleState).settings.set(false)
      end
      dialog << actions
      root
    end

    # A drag that begins on the stage steers the rover until it ends.
    private def wire_stage_drag(stage : Entity) : Nil
      interaction = stage[UI::Interactive].state
      interaction.on(:pointer_down) { |event| event.world.resource(ConsoleState).drag = event.local_position }
      interaction.on(:pointer_move) { |event| event.world.resource(ConsoleState).steer(event.world, event.local_position) }
      {UI::EventKind::PointerUp, UI::EventKind::PointerCancel}.each do |kind|
        interaction.on(kind) { |event| event.world.resource(ConsoleState).stop(event.world) }
      end
    end

    private def style(layout : Layout::Style) : UI::Style
      UI::Style.new(layout: layout)
    end

    private def label(text : String, size : Number) : UI::Label
      UI::Label.new(text, @family, size.to_f32)
    end

    private def theme_label(text : String, size : Number, color = :foreground) : Entity
      node = UI::Widgets.label(label(text, size))
      node << UI::Foreground.new(color)
      node
    end

    private def action(world : World, text : String, id : String, *, primary = false, &callback : World ->) : Entity
      layout = Layout::Style.new(grow: 1_f32, basis: Layout::Length.points(0_f32), height: Layout::Length.points(44_f32), padding: 7_f32)
      node = UI::Widgets.button(label(text, 14), style(layout))
      interaction = node[UI::Interactive].state
      node << UI::Semantics.new(:button, text, test_id: id)
      node << UI::Foreground.new(primary ? :background : :foreground)
      scope = UI::Scope.new
      node << UI::Retained.new(scope)
      styles = SS::Computed(UI::BoxStyle).new do
        UI::BoxStyle.new(fill: primary ? :primary : :accent, radius: interaction.pressed.get ? 5_f32 : 11_f32,
          border: UI::Border.new(1_f32, :border), opacity: interaction.pressed.get ? 0.72_f32 : 1_f32)
      end
      UI::Transitions.box(scope, node, styles, 110.milliseconds) { world.resource(UI::Root).theme }
      interaction.on(:click) { |event| event.defer { callback.call(event.world) } }
      node
    end
  end
end
