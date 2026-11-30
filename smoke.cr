require "./console"

module Garnet::Examples::SignalGarden
  # Scripted session through App::Capture: drag on the stage to fly onto the
  # first signal, tap Camera, Pulse, Settings and Done, then check the
  # survey, the console and (when a presenter exists) the rendered colours.
  #
  # The session also runs on phones of any size (see `ios.cr`), so rather
  # than a tape of fixed positions, this plugin aims its touches at the
  # laid-out controls and feeds them to `Input::Devices` at chosen frames.
  class Smoke
    include Plugin

    FRAMES = 90

    class State
      property frame = 0
      property? touched = false
      property? saw_pulse = false
      property? saw_settings = false
    end

    def initialize(@directory : String? = nil)
    end

    def build(world : World) : Nil
      world.resource(State) { State.new }
      capture = world.add_plugin(App::Capture.new(frames: FRAMES, directory: @directory, shots: [FRAMES]))
      world.schedule.add(:input, Int32::MIN, name: "signal.smoke.touches") { |w, _| script(w) }
      world.schedule.add(:update, 100, name: "signal.smoke.watch") do |w, _|
        smoke = w.resource(State)
        console = w.resource(ConsoleState)
        ui_frame = w.plugin?(UI::Plugin).try(&.frame)
        smoke.saw_pulse = true if w.resource(Survey).pulse_time > 0
        smoke.saw_settings = true if console.settings.get && !!ui_frame.try(&.find(role: :dialog).size.==(1))
      end
      capture.on_finish { |w| verify(w, capture) }
    end

    private def script(world : World) : Nil
      smoke = world.resource(State)
      smoke.frame += 1
      frame = world.plugin?(UI::Plugin).try(&.frame) || return
      stage = Station.first_entity(world, ConsoleStage) || return
      devices = world.resource(Input::Devices)
      box = frame.box(stage)
      x, y = box.x + box.width * 0.35_f32, box.y + box.height * 0.55_f32
      case smoke.frame
      when 2
        devices.touch(1_u64, :begin, x, y)
        devices.touch(1_u64, :move, x + 58_f32, y)
        smoke.touched = true
      when 62
        devices.touch(1_u64, :end, x + 58_f32, y)
        tap(devices, frame, "camera")
      when 64 then tap(devices, frame, "pulse")
      when 70 then tap(devices, frame, "settings")
      when 78 then tap(devices, frame, "done")
      end
    end

    private def tap(devices : Input::Devices, frame : UI::Frame, id : String) : Nil
      node = frame.accessibility.find { |item| item.test_id == id } || raise "No #{id} control"
      rect = node.bounds
      x, y = rect.x + rect.width / 2, rect.y + rect.height / 2
      devices.touch(2_u64, :begin, x, y)
      devices.touch(2_u64, :end, x, y)
    end

    private def verify(world : World, capture : App::Capture) : Nil
      smoke = world.resource(State)
      console = world.resource(ConsoleState)
      survey = world.resource(Survey)
      frame = world.plugin?(UI::Plugin).try(&.frame)
      progress = !!frame.try(&.find(role: :progress_bar, label: "Signals recovered").size.==(1))
      played = smoke.touched? && smoke.saw_settings? && smoke.saw_pulse? && survey.score == 1 && !survey.perspective? && !console.settings.get && progress
      rendered = true
      if image = world.resource?(App::Presenter).try(&.readback)
        cyan = amber = false
        image.pixels.each_slice(4, reuse: true) do |px|
          r, g, b = px
          cyan ||= r < 140 && g > 165 && b > 145
          amber ||= r > 160 && g > 80 && g < r && b < 120
        end
        rendered = cyan && amber
      end
      STDERR.puts "GARNET_SIGNAL_COMPLETE frames=#{capture.count} play=#{played} rendered=#{rendered} " \
                  "touched=#{smoke.touched?} pulse=#{smoke.saw_pulse?} settings=#{smoke.saw_settings?} score=#{survey.score} " \
                  "perspective=#{survey.perspective?} progress=#{progress} shots=#{capture.written.join(',')}"
      raise "Signal Garden smoke failed" unless played && rendered
    end
  end
end
