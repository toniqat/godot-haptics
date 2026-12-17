#pragma once

#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>

#include <unordered_map>

struct SDL_Gamepad;

namespace godot {

// Trigger rumble (the motors in the triggers of Xbox One / Series pads) and
// DualSense adaptive triggers for desktop Godot, which has no API for either. Registered as the engine singleton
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
	// DualSense adaptive triggers. Off until enabled: enabling turns on SDL's
	// HIDAPI PS5 driver in this instance, which opens the DualSense next to the
	// engine's own SDL (see README.md). Can be switched at any time.
	void set_dualsense_enabled(bool p_enabled);
	bool is_dualsense_enabled() const;
	// The pad is a DualSense (or Edge) this instance can send trigger effects to.
	bool has_adaptive_triggers(int p_device);
	// Raw 11-byte DualSense trigger effect blocks (mode byte first). An empty
	// array leaves that trigger as it is. The effect stays until replaced:
	// send mode 0x05 (off) to release a trigger.
	bool set_trigger_effect(int p_device, const PackedByteArray &p_left, const PackedByteArray &p_right);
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
	bool dualsense = false;
	// SDL instance id -> open gamepad.
	std::unordered_map<uint32_t, SDL_Gamepad *> open_pads;

	bool ensure_init();
	SDL_Gamepad *open(uint32_t p_id);
	// Sony pads are matched only when p_sony is true, so that trigger rumble
	// queries never open a DualSense here.
	SDL_Gamepad *gamepad_for_device(int p_device, bool p_sony = false);
	void close_missing();
	// Mode 0x05 (off) on both triggers of a DualSense.
	void send_trigger_off(SDL_Gamepad *p_pad);
};

} // namespace godot
