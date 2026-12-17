#pragma once

#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>

#include <unordered_map>

struct SDL_Gamepad;

namespace godot {

// Trigger rumble (the motors in the triggers of Xbox One / Series pads) for
// desktop Godot, which has no API for it. Registered as the engine singleton
// "HapticsTriggers"; the Haptics autoload drives it.
//
// It runs a second SDL3 instance next to the engine's own, restricted to the
// backends that can share a controller with it (see README.md). Godot device
// ids are mapped to this instance's gamepads by vendor / product id, serial
// number when both sides know it, and connection order.
//
// SDL stops a timed effect in its update step, so call update() every frame
// while trigger rumble may be playing. Main thread only.
class HapticsTriggers : public Object {
	GDCLASS(HapticsTriggers, Object);

public:
	static HapticsTriggers *get_singleton();

	HapticsTriggers();
	~HapticsTriggers();

	// SDL came up. False where it could not initialise.
	bool is_available();
	// The pad has trigger motors this instance can drive.
	bool has_trigger_rumble(int p_device);
	// All four motors at once, each 0..1, for p_ms (1..65535) milliseconds.
	// Replaces the effect playing now. For a pad handled here, send the main
	// motors through this too, not Input.start_joy_vibration: on Windows each
	// backend writes the whole vibration state, so two writers would cancel
	// each other's motors.
	bool rumble(int p_device, float p_weak, float p_strong, float p_left, float p_right, int p_ms);
	void stop(int p_device);
	void stop_all();
	// Hotplug detection and effect expiry.
	void update();
	// What this instance sees, for test screens and bug reports.
	Array get_gamepads();

	void shutdown();

protected:
	static void _bind_methods();

private:
	static HapticsTriggers *singleton;

	bool init_tried = false;
	bool initialized = false;
	// SDL instance id -> open gamepad.
	std::unordered_map<uint32_t, SDL_Gamepad *> open_pads;

	bool ensure_init();
	SDL_Gamepad *open(uint32_t p_id);
	SDL_Gamepad *gamepad_for_device(int p_device);
	void close_missing();
};

} // namespace godot
