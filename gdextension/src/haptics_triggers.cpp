#include "haptics_triggers.h"

#include <godot_cpp/classes/input.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/typed_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <SDL3/SDL.h>

#include <algorithm>
#include <cmath>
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

constexpr int SONY_VENDOR = 0x054C;
// DualSense trigger effect blocks: 11 bytes each, at these offsets of SDL's
// DS5EffectsState_t (SDL_hidapi_ps5.c), which SDL_SendGamepadEffect takes.
constexpr int DS5_EFFECT_SIZE = 47;
constexpr int DS5_RIGHT_TRIGGER = 10;
constexpr int DS5_LEFT_TRIGGER = 21;
constexpr int DS5_TRIGGER_BYTES = 11;
constexpr uint8_t DS5_ENABLE_RIGHT_TRIGGER = 0x04;
constexpr uint8_t DS5_ENABLE_LEFT_TRIGGER = 0x08;

// DualSense and DualSense Edge.
constexpr int DS5_PRODUCT = 0x0CE6;
constexpr int DS5_EDGE_PRODUCT = 0x0DF2;

bool is_dualsense(const PadKey &p_key) {
	return p_key.vendor == SONY_VENDOR && (p_key.product == DS5_PRODUCT || p_key.product == DS5_EDGE_PRODUCT);
}

// HD haptics: the DualSense's USB audio device has four channels, the last two
// drive the left and right actuators.
constexpr int HD_CHANNELS = 4;
constexpr int HD_LEFT = 2;
constexpr int HD_RIGHT = 3;
constexpr int HD_RATE = 48000;
// hd_rumble(): what the two classic motors become. The actuators respond
// best roughly between 80 and 300 Hz.
constexpr float HD_STRONG_HZ = 100.0f;
constexpr float HD_WEAK_HZ = 200.0f;
// Linear fade at both ends of a tone, so it does not click.
constexpr int HD_FADE_FRAMES = HD_RATE / 200; // 5 ms
constexpr int HD_MAX_MS = 2000;

bool looks_like_dualsense_audio(const char *p_name) {
	return p_name != nullptr && (SDL_strcasestr(p_name, "dualsense") != nullptr || SDL_strcasestr(p_name, "wireless controller") != nullptr);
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
	ClassDB::bind_method(D_METHOD("set_dualsense_enabled", "enabled"), &HapticsTriggers::set_dualsense_enabled);
	ClassDB::bind_method(D_METHOD("is_dualsense_enabled"), &HapticsTriggers::is_dualsense_enabled);
	ClassDB::bind_method(D_METHOD("has_adaptive_triggers", "device"), &HapticsTriggers::has_adaptive_triggers);
	ClassDB::bind_method(D_METHOD("set_trigger_effect", "device", "left", "right"), &HapticsTriggers::set_trigger_effect);
	ClassDB::bind_method(D_METHOD("has_hd_haptics", "device"), &HapticsTriggers::has_hd_haptics);
	ClassDB::bind_method(D_METHOD("hd_rumble", "device", "weak", "strong", "ms"), &HapticsTriggers::hd_rumble);
	ClassDB::bind_method(D_METHOD("hd_play", "device", "left", "right", "sample_rate"), &HapticsTriggers::hd_play);
	ClassDB::bind_method(D_METHOD("hd_stop", "device"), &HapticsTriggers::hd_stop);
	ClassDB::bind_method(D_METHOD("update"), &HapticsTriggers::update);
	ClassDB::bind_method(D_METHOD("get_gamepads"), &HapticsTriggers::get_gamepads);
	ClassDB::bind_method(D_METHOD("get_hd_devices"), &HapticsTriggers::get_hd_devices);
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
	//   HIDAPI: writes HID output reports. Off, except the PS5 driver once
	//     DualSense adaptive triggers are enabled (set_dualsense_enabled).
	//   DirectInput / XInput / IOKit: no trigger motors, nothing to gain.
	// Left: Windows.Gaming.Input on Windows, GameController (MFi) on macOS,
	// the two backends that drive trigger motors without exclusive access.
	SDL_SetHint(SDL_HINT_JOYSTICK_RAWINPUT, "0");
	SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI, "0");
	// The PS5 driver repaints the lightbar and player lights for its player
	// index when it starts effects. Left at SDL's defaults, which match what
	// the engine's SDL shows for the first pad (turning the player LED hint off
	// here would switch the lights off instead).
	SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_PS5, dualsense ? "1" : "0");
	SDL_SetHint(SDL_HINT_JOYSTICK_DIRECTINPUT, "0");
	SDL_SetHint(SDL_HINT_XINPUT_ENABLED, "0");
	SDL_SetHint(SDL_HINT_JOYSTICK_IOKIT, "0");
	SDL_SetHint(SDL_HINT_JOYSTICK_WGI, "1");
	SDL_SetHint(SDL_HINT_JOYSTICK_MFI, "1");
#if defined(SDL_PLATFORM_LINUX)
	// Linux has no backend that drives trigger motors without HIDAPI. SDL's
	// HIDAPI Xbox One driver reaches Bluetooth Xbox One / Series pads through
	// hidraw, which several processes can open at once; it needs read / write
	// access to /dev/hidraw* (a udev rule, see README.md). USB pads speak GIP
	// to the kernel's xpad driver and stay with the engine: reaching them would
	// take libusb and detaching xpad, which is not built in. The pads this
	// driver opens get their main motors from here too (one writer per pad).
	SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_XBOX, "1");
	SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_XBOX_ONE, "1");
	SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_XBOX_360, "0");
	SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_XBOX_360_WIRELESS, "0");
#endif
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
	for (auto &entry : hd_streams) {
		SDL_DestroyAudioStream(entry.second);
	}
	hd_streams.clear();
	if (audio_ready) {
		SDL_QuitSubSystem(SDL_INIT_AUDIO);
		audio_ready = false;
	}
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
SDL_Gamepad *HapticsTriggers::gamepad_for_device(int p_device, bool p_sony) {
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
	if ((key.vendor == SONY_VENDOR) != p_sony) {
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
	if (dualsense) {
		SDL_Gamepad *sony = gamepad_for_device(p_device, true);
		if (sony != nullptr && SDL_GetGamepadType(sony) == SDL_GAMEPAD_TYPE_PS5) {
			send_trigger_off(sony);
		}
	}
	hd_stop(p_device);
}

void HapticsTriggers::stop_all() {
	if (!initialized) {
		return;
	}
	for (auto &entry : open_pads) {
		if (SDL_GetGamepadType(entry.second) == SDL_GAMEPAD_TYPE_PS5) {
			// Main motors belong to the engine on a DualSense; release only
			// the triggers set here.
			send_trigger_off(entry.second);
			continue;
		}
		SDL_RumbleGamepad(entry.second, 0, 0, 0);
		SDL_RumbleGamepadTriggers(entry.second, 0, 0, 0);
	}
	hd_stop_all();
}

void HapticsTriggers::set_dualsense_enabled(bool p_enabled) {
	if (dualsense == p_enabled) {
		return;
	}
	if (initialized && !p_enabled) {
		// Release every trigger before the driver lets go of the pad.
		for (auto &entry : open_pads) {
			if (SDL_GetGamepadType(entry.second) == SDL_GAMEPAD_TYPE_PS5) {
				send_trigger_off(entry.second);
			}
		}
	}
	dualsense = p_enabled;
	if (initialized) {
		// SDL re-runs driver selection on its next update.
		SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_PS5, p_enabled ? "1" : "0");
		SDL_UpdateGamepads();
		close_missing();
	}
}

bool HapticsTriggers::is_dualsense_enabled() const {
	return dualsense;
}

bool HapticsTriggers::has_adaptive_triggers(int p_device) {
	if (!dualsense) {
		return false;
	}
	SDL_Gamepad *pad = gamepad_for_device(p_device, true);
	return pad != nullptr && SDL_GetGamepadType(pad) == SDL_GAMEPAD_TYPE_PS5;
}

bool HapticsTriggers::set_trigger_effect(int p_device, const PackedByteArray &p_left, const PackedByteArray &p_right) {
	if (!dualsense) {
		return false;
	}
	SDL_Gamepad *pad = gamepad_for_device(p_device, true);
	if (pad == nullptr || SDL_GetGamepadType(pad) != SDL_GAMEPAD_TYPE_PS5) {
		return false;
	}
	if ((!p_left.is_empty() && p_left.size() != DS5_TRIGGER_BYTES) || (!p_right.is_empty() && p_right.size() != DS5_TRIGGER_BYTES)) {
		UtilityFunctions::push_warning("[HapticsTriggers] A trigger effect is 11 bytes, or empty to leave the trigger as it is.");
		return false;
	}
	uint8_t effect[DS5_EFFECT_SIZE] = {};
	// Only the trigger bits: every other field is left to the engine's SDL.
	if (!p_right.is_empty()) {
		effect[0] |= DS5_ENABLE_RIGHT_TRIGGER;
		std::copy(p_right.ptr(), p_right.ptr() + DS5_TRIGGER_BYTES, effect + DS5_RIGHT_TRIGGER);
	}
	if (!p_left.is_empty()) {
		effect[0] |= DS5_ENABLE_LEFT_TRIGGER;
		std::copy(p_left.ptr(), p_left.ptr() + DS5_TRIGGER_BYTES, effect + DS5_LEFT_TRIGGER);
	}
	if (effect[0] == 0) {
		return true;
	}
	return SDL_SendGamepadEffect(pad, effect, sizeof(effect));
}

void HapticsTriggers::send_trigger_off(SDL_Gamepad *p_pad) {
	uint8_t effect[DS5_EFFECT_SIZE] = {};
	effect[0] = DS5_ENABLE_RIGHT_TRIGGER | DS5_ENABLE_LEFT_TRIGGER;
	effect[DS5_RIGHT_TRIGGER] = 0x05;
	effect[DS5_LEFT_TRIGGER] = 0x05;
	SDL_SendGamepadEffect(p_pad, effect, sizeof(effect));
}

void HapticsTriggers::update() {
	if (!initialized) {
		return;
	}
	SDL_UpdateGamepads();
	close_missing();
	hd_close_missing();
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
			entry["adaptive_triggers"] = SDL_GetGamepadType(pad) == SDL_GAMEPAD_TYPE_PS5;
		}
		out.push_back(entry);
	}
	SDL_free(ids);
	return out;
}

// --- DualSense HD haptics -----------------------------------------------------

// Lazy and separate from the gamepad init: a project that never uses HD
// haptics never opens an audio device here.
bool HapticsTriggers::ensure_audio() {
	if (audio_tried) {
		return audio_ready;
	}
	audio_tried = true;
	if (!ensure_init()) {
		return false;
	}
	if (!SDL_InitSubSystem(SDL_INIT_AUDIO)) {
		UtilityFunctions::print_verbose("[HapticsTriggers] SDL audio init failed: ", SDL_GetError());
		return false;
	}
	// Nothing pumps this instance's event queue.
	SDL_SetEventEnabled(SDL_EVENT_AUDIO_DEVICE_ADDED, false);
	SDL_SetEventEnabled(SDL_EVENT_AUDIO_DEVICE_REMOVED, false);
	SDL_SetEventEnabled(SDL_EVENT_AUDIO_DEVICE_FORMAT_CHANGED, false);
	audio_ready = true;
	UtilityFunctions::print_verbose("[HapticsTriggers] SDL audio up: ", SDL_GetCurrentAudioDriver());
	return true;
}

uint32_t HapticsTriggers::hd_device_for(int p_device) {
	if (p_device < 0 || !ensure_audio()) {
		return 0;
	}
	// Which DualSense this is, in connection order.
	TypedArray<int> connected = Input::get_singleton()->get_connected_joypads();
	std::vector<int> devices;
	for (int i = 0; i < connected.size(); i++) {
		devices.push_back((int)connected[i]);
	}
	if (std::find(devices.begin(), devices.end(), p_device) == devices.end() || !is_dualsense(godot_key(p_device))) {
		return 0;
	}
	std::sort(devices.begin(), devices.end());
	int nth = -1;
	int index = 0;
	for (int device : devices) {
		if (!is_dualsense(godot_key(device))) {
			continue;
		}
		if (device == p_device) {
			nth = index;
			break;
		}
		index++;
	}
	if (nth < 0) {
		return 0;
	}

	// Output devices that can be a DualSense's haptics: the right name and at
	// least four channels (a DualShock 4 or a Bluetooth pad has fewer).
	int count = 0;
	SDL_AudioDeviceID *ids = SDL_GetAudioPlaybackDevices(&count);
	std::vector<SDL_AudioDeviceID> candidates;
	for (int i = 0; i < count; i++) {
		if (!looks_like_dualsense_audio(SDL_GetAudioDeviceName(ids[i]))) {
			continue;
		}
		SDL_AudioSpec spec;
		int frames = 0;
		if (SDL_GetAudioDeviceFormat(ids[i], &spec, &frames) && spec.channels >= HD_CHANNELS) {
			candidates.push_back(ids[i]);
		}
	}
	SDL_free(ids);
	std::sort(candidates.begin(), candidates.end());
	// With one DualSense on USB and one on Bluetooth, only one has an audio
	// device and the order can pair them wrongly. One pad is the usual case.
	if (nth >= (int)candidates.size()) {
		return 0;
	}
	return candidates[nth];
}

SDL_AudioStream *HapticsTriggers::hd_stream(int p_device) {
	const uint32_t devid = hd_device_for(p_device);
	if (devid == 0) {
		return nullptr;
	}
	auto found = hd_streams.find(devid);
	if (found != hd_streams.end()) {
		return found->second;
	}
	const SDL_AudioSpec spec = { SDL_AUDIO_F32, HD_CHANNELS, HD_RATE };
	SDL_AudioStream *stream = SDL_OpenAudioDeviceStream(devid, &spec, nullptr, nullptr);
	if (stream == nullptr) {
		UtilityFunctions::print_verbose("[HapticsTriggers] Could not open the DualSense audio device: ", SDL_GetError());
		return nullptr;
	}
	SDL_ResumeAudioStreamDevice(stream);
	hd_streams[devid] = stream;
	return stream;
}

void HapticsTriggers::hd_close_missing() {
	if (hd_streams.empty()) {
		return;
	}
	int count = 0;
	SDL_AudioDeviceID *ids = SDL_GetAudioPlaybackDevices(&count);
	std::vector<SDL_AudioDeviceID> present(ids, ids + count);
	SDL_free(ids);
	for (auto it = hd_streams.begin(); it != hd_streams.end();) {
		if (std::find(present.begin(), present.end(), it->first) == present.end()) {
			SDL_DestroyAudioStream(it->second);
			it = hd_streams.erase(it);
		} else {
			++it;
		}
	}
}

bool HapticsTriggers::has_hd_haptics(int p_device) {
	return hd_device_for(p_device) != 0;
}

bool HapticsTriggers::hd_rumble(int p_device, float p_weak, float p_strong, int p_ms) {
	const float weak = std::clamp(p_weak, 0.0f, 1.0f);
	const float strong = std::clamp(p_strong, 0.0f, 1.0f);
	if (weak <= 0.0f && strong <= 0.0f) {
		hd_stop(p_device);
		return true;
	}
	const int frames = HD_RATE * std::clamp(p_ms, 1, HD_MAX_MS) / 1000;
	// Both motors at full strength must not clip.
	const float scale = 1.0f / std::max(1.0f, weak + strong);
	PackedFloat32Array tone;
	tone.resize(frames);
	float *out = tone.ptrw();
	const float tau = 6.28318530718f;
	for (int i = 0; i < frames; i++) {
		const float t = (float)i / HD_RATE;
		float v = (strong * std::sin(tau * HD_STRONG_HZ * t) + weak * std::sin(tau * HD_WEAK_HZ * t)) * scale;
		const int edge = std::min(i, frames - 1 - i);
		if (edge < HD_FADE_FRAMES) {
			v *= (float)edge / HD_FADE_FRAMES;
		}
		out[i] = v;
	}
	return hd_play(p_device, tone, tone, HD_RATE);
}

bool HapticsTriggers::hd_play(int p_device, const PackedFloat32Array &p_left, const PackedFloat32Array &p_right, int p_sample_rate) {
	SDL_AudioStream *stream = hd_stream(p_device);
	if (stream == nullptr) {
		return false;
	}
	const int64_t frames = std::max(p_left.size(), p_right.size());
	SDL_ClearAudioStream(stream);
	if (frames == 0) {
		return true;
	}
	const SDL_AudioSpec src = { SDL_AUDIO_F32, HD_CHANNELS, std::clamp(p_sample_rate, 8000, 192000) };
	SDL_SetAudioStreamFormat(stream, &src, nullptr);
	std::vector<float> data((size_t)frames * HD_CHANNELS, 0.0f);
	const float *left = p_left.ptr();
	const float *right = p_right.ptr();
	for (int64_t i = 0; i < frames; i++) {
		if (i < p_left.size()) {
			data[i * HD_CHANNELS + HD_LEFT] = std::clamp(left[i], -1.0f, 1.0f);
		}
		if (i < p_right.size()) {
			data[i * HD_CHANNELS + HD_RIGHT] = std::clamp(right[i], -1.0f, 1.0f);
		}
	}
	if (!SDL_PutAudioStreamData(stream, data.data(), (int)(data.size() * sizeof(float)))) {
		UtilityFunctions::print_verbose("[HapticsTriggers] HD haptics write failed: ", SDL_GetError());
		return false;
	}
	return true;
}

void HapticsTriggers::hd_stop(int p_device) {
	if (!audio_ready || hd_streams.empty()) {
		return;
	}
	const uint32_t devid = hd_device_for(p_device);
	auto found = hd_streams.find(devid);
	if (found != hd_streams.end()) {
		SDL_ClearAudioStream(found->second);
	}
}

void HapticsTriggers::hd_stop_all() {
	for (auto &entry : hd_streams) {
		SDL_ClearAudioStream(entry.second);
	}
}

Array HapticsTriggers::get_hd_devices() {
	Array out;
	if (!ensure_audio()) {
		return out;
	}
	int count = 0;
	SDL_AudioDeviceID *ids = SDL_GetAudioPlaybackDevices(&count);
	for (int i = 0; i < count; i++) {
		const char *name = SDL_GetAudioDeviceName(ids[i]);
		if (!looks_like_dualsense_audio(name)) {
			continue;
		}
		Dictionary entry;
		entry["audio_id"] = (int64_t)ids[i];
		entry["name"] = String::utf8(name);
		SDL_AudioSpec spec;
		int frames = 0;
		if (SDL_GetAudioDeviceFormat(ids[i], &spec, &frames)) {
			entry["channels"] = spec.channels;
			entry["rate"] = spec.freq;
		}
		out.push_back(entry);
	}
	SDL_free(ids);
	return out;
}
