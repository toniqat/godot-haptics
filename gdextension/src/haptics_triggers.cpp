#include "haptics_triggers.h"

#include <godot_cpp/classes/input.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/typed_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <SDL3/SDL.h>

#include <algorithm>
#include <vector>

using namespace godot;

HapticsTriggers *HapticsTriggers::singleton = nullptr;

namespace {

struct PadKey {
	int vendor = 0;
	int product = 0;
	String serial;
};

PadKey godot_key(int p_device) {
	Dictionary info = Input::get_singleton()->get_joy_info(p_device);
	PadKey key;
	key.vendor = String(info.get("vendor_id", "0")).to_int();
	key.product = String(info.get("product_id", "0")).to_int();
	key.serial = String(info.get("serial_number", ""));
	return key;
}

bool same_model(const PadKey &p_a, const PadKey &p_b) {
	return p_a.vendor == p_b.vendor && p_a.product == p_b.product;
}

Uint16 to_u16(float p_value) {
	float clamped = std::clamp(p_value, 0.0f, 1.0f);
	return (Uint16)(clamped * 0xFFFF);
}

} // namespace

HapticsTriggers *HapticsTriggers::get_singleton() {
	return singleton;
}

HapticsTriggers::HapticsTriggers() {
	singleton = this;
}

HapticsTriggers::~HapticsTriggers() {
	shutdown();
	if (singleton == this) {
		singleton = nullptr;
	}
}

void HapticsTriggers::_bind_methods() {
	ClassDB::bind_method(D_METHOD("is_available"), &HapticsTriggers::is_available);
	ClassDB::bind_method(D_METHOD("has_trigger_rumble", "device"), &HapticsTriggers::has_trigger_rumble);
	ClassDB::bind_method(D_METHOD("rumble", "device", "weak", "strong", "left_trigger", "right_trigger", "ms"), &HapticsTriggers::rumble);
	ClassDB::bind_method(D_METHOD("stop", "device"), &HapticsTriggers::stop);
	ClassDB::bind_method(D_METHOD("stop_all"), &HapticsTriggers::stop_all);
	ClassDB::bind_method(D_METHOD("update"), &HapticsTriggers::update);
	ClassDB::bind_method(D_METHOD("get_gamepads"), &HapticsTriggers::get_gamepads);
}

// Lazy, so that a project that never asks for trigger rumble never starts a
// second SDL.
bool HapticsTriggers::ensure_init() {
	if (init_tried) {
		return initialized;
	}
	init_tried = true;

	// Only backends that can share a controller with the engine's own SDL.
	//   RawInput: RegisterRawInputDevices is per process and per usage, so a
	//     second registration would take raw input away from the engine.
	//   HIDAPI: writes HID output reports (also left out of the build).
	//   DirectInput / XInput / IOKit: no trigger motors, nothing to gain.
	// Left: Windows.Gaming.Input on Windows, GameController (MFi) on macOS,
	// the two backends that drive trigger motors without exclusive access.
	SDL_SetHint(SDL_HINT_JOYSTICK_RAWINPUT, "0");
	SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI, "0");
	SDL_SetHint(SDL_HINT_JOYSTICK_DIRECTINPUT, "0");
	SDL_SetHint(SDL_HINT_XINPUT_ENABLED, "0");
	SDL_SetHint(SDL_HINT_JOYSTICK_IOKIT, "0");
	SDL_SetHint(SDL_HINT_JOYSTICK_WGI, "1");
	SDL_SetHint(SDL_HINT_JOYSTICK_MFI, "1");
	// No helper thread: everything here runs on the main thread, on demand.
	SDL_SetHint(SDL_HINT_JOYSTICK_THREAD, "0");
	SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1");
	SDL_SetHint(SDL_HINT_NO_SIGNAL_HANDLERS, "1");

	if (!SDL_InitSubSystem(SDL_INIT_GAMEPAD)) {
		UtilityFunctions::print_verbose("[HapticsTriggers] SDL init failed: ", SDL_GetError());
		return false;
	}
	// Input comes from the engine. Nothing reads this instance's event queue,
	// so do not fill it.
	SDL_SetJoystickEventsEnabled(false);
	SDL_SetGamepadEventsEnabled(false);
	initialized = true;
	UtilityFunctions::print_verbose("[HapticsTriggers] SDL ", SDL_GetRevision(), " up");
	return true;
}

void HapticsTriggers::shutdown() {
	if (!initialized) {
		return;
	}
	stop_all();
	for (auto &entry : open_pads) {
		SDL_CloseGamepad(entry.second);
	}
	open_pads.clear();
	SDL_QuitSubSystem(SDL_INIT_GAMEPAD);
	SDL_Quit();
	initialized = false;
}

SDL_Gamepad *HapticsTriggers::open(uint32_t p_id) {
	auto found = open_pads.find(p_id);
	if (found != open_pads.end()) {
		return found->second;
	}
	SDL_Gamepad *pad = SDL_OpenGamepad(p_id);
	if (pad != nullptr) {
		open_pads[p_id] = pad;
	}
	return pad;
}

void HapticsTriggers::close_missing() {
	for (auto it = open_pads.begin(); it != open_pads.end();) {
		if (!SDL_GamepadConnected(it->second)) {
			SDL_CloseGamepad(it->second);
			it = open_pads.erase(it);
		} else {
			++it;
		}
	}
}

// Godot device id -> this instance's gamepad. The two SDLs number devices
// independently, so match on what both can see: vendor / product id, the
// serial number when both know it, then connection order among identical
// pads (device ids and SDL instance ids both grow with connection order).
SDL_Gamepad *HapticsTriggers::gamepad_for_device(int p_device) {
	if (!ensure_init() || p_device < 0) {
		return nullptr;
	}

	TypedArray<int> connected = Input::get_singleton()->get_connected_joypads();
	std::vector<int> devices;
	for (int i = 0; i < connected.size(); i++) {
		devices.push_back((int)connected[i]);
	}
	if (std::find(devices.begin(), devices.end(), p_device) == devices.end()) {
		return nullptr;
	}
	std::sort(devices.begin(), devices.end());

	const PadKey key = godot_key(p_device);
	if (key.vendor == 0 && key.product == 0) {
		return nullptr;
	}
	int nth = 0;
	for (int device : devices) {
		if (device == p_device) {
			break;
		}
		if (same_model(godot_key(device), key)) {
			nth++;
		}
	}

	SDL_UpdateGamepads();
	close_missing();

	int count = 0;
	SDL_JoystickID *ids = SDL_GetGamepads(&count);
	std::vector<SDL_JoystickID> candidates;
	for (int i = 0; i < count; i++) {
		if (SDL_GetGamepadVendorForID(ids[i]) == key.vendor && SDL_GetGamepadProductForID(ids[i]) == key.product) {
			candidates.push_back(ids[i]);
		}
	}
	SDL_free(ids);
	std::sort(candidates.begin(), candidates.end());

	if (!key.serial.is_empty()) {
		for (SDL_JoystickID id : candidates) {
			SDL_Gamepad *pad = open(id);
			const char *serial = pad ? SDL_GetGamepadSerial(pad) : nullptr;
			if (serial != nullptr && key.serial == String::utf8(serial)) {
				return pad;
			}
		}
	}
	if (nth >= (int)candidates.size()) {
		return nullptr;
	}
	return open(candidates[nth]);
}

bool HapticsTriggers::is_available() {
	return ensure_init();
}

bool HapticsTriggers::has_trigger_rumble(int p_device) {
	SDL_Gamepad *pad = gamepad_for_device(p_device);
	if (pad == nullptr) {
		return false;
	}
	return SDL_GetBooleanProperty(SDL_GetGamepadProperties(pad), SDL_PROP_GAMEPAD_CAP_TRIGGER_RUMBLE_BOOLEAN, false);
}

bool HapticsTriggers::rumble(int p_device, float p_weak, float p_strong, float p_left, float p_right, int p_ms) {
	SDL_Gamepad *pad = gamepad_for_device(p_device);
	if (pad == nullptr) {
		return false;
	}
	// 0 means "stop" to SDL, not "forever" as in Godot: never send it for an
	// effect that should play.
	const Uint32 ms = (Uint32)std::clamp(p_ms, 1, 0xFFFF);
	// SDL takes the low-frequency (strong) motor first.
	bool ok = SDL_RumbleGamepad(pad, to_u16(p_strong), to_u16(p_weak), ms);
	ok = SDL_RumbleGamepadTriggers(pad, to_u16(p_left), to_u16(p_right), ms) && ok;
	return ok;
}

void HapticsTriggers::stop(int p_device) {
	if (!initialized) {
		return;
	}
	SDL_Gamepad *pad = gamepad_for_device(p_device);
	if (pad != nullptr) {
		SDL_RumbleGamepad(pad, 0, 0, 0);
		SDL_RumbleGamepadTriggers(pad, 0, 0, 0);
	}
}

void HapticsTriggers::stop_all() {
	if (!initialized) {
		return;
	}
	for (auto &entry : open_pads) {
		SDL_RumbleGamepad(entry.second, 0, 0, 0);
		SDL_RumbleGamepadTriggers(entry.second, 0, 0, 0);
	}
}

void HapticsTriggers::update() {
	if (!initialized) {
		return;
	}
	SDL_UpdateGamepads();
	close_missing();
}

Array HapticsTriggers::get_gamepads() {
	Array out;
	if (!ensure_init()) {
		return out;
	}
	SDL_UpdateGamepads();
	int count = 0;
	SDL_JoystickID *ids = SDL_GetGamepads(&count);
	for (int i = 0; i < count; i++) {
		Dictionary entry;
		entry["sdl_id"] = (int64_t)ids[i];
		const char *name = SDL_GetGamepadNameForID(ids[i]);
		entry["name"] = name ? String::utf8(name) : String();
		entry["vendor_id"] = (int64_t)SDL_GetGamepadVendorForID(ids[i]);
		entry["product_id"] = (int64_t)SDL_GetGamepadProductForID(ids[i]);
		SDL_Gamepad *pad = open(ids[i]);
		if (pad != nullptr) {
			const char *serial = SDL_GetGamepadSerial(pad);
			entry["serial_number"] = serial ? String::utf8(serial) : String();
			SDL_PropertiesID props = SDL_GetGamepadProperties(pad);
			entry["rumble"] = SDL_GetBooleanProperty(props, SDL_PROP_GAMEPAD_CAP_RUMBLE_BOOLEAN, false);
			entry["trigger_rumble"] = SDL_GetBooleanProperty(props, SDL_PROP_GAMEPAD_CAP_TRIGGER_RUMBLE_BOOLEAN, false);
		}
		out.push_back(entry);
	}
	SDL_free(ids);
	return out;
}
