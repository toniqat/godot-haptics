# Engine PR draft: `Input.start_joy_trigger_vibration`

A draft patch for [godotengine/godot](https://github.com/godotengine/godot) that
exposes the trigger motors SDL3 already drives, so that the
[HapticsTriggers GDExtension](../../gdextension) is no longer needed. Not
submitted. The Haptics autoload already detects the API
(`Input.has_method("start_joy_trigger_vibration")`) and prefers it over the
extension, so nothing changes here when it lands.

- Patch: [`0001-input-trigger-rumble.patch`](0001-input-trigger-rumble.patch)
- Base: `master` at `d7d1032` (2026-12-16), SDL 3.4.20
- Size: 5 files, +91 lines. Not compiled or tested yet.

## API

```gdscript
Input.has_joy_trigger_vibration(device: int) -> bool
Input.start_joy_trigger_vibration(device: int, left_magnitude: float, right_magnitude: float, duration: float = 0)
Input.stop_joy_trigger_vibration(device: int)
```

Named after the existing `has_joy_vibration` / `start_joy_vibration` /
`stop_joy_vibration`; same ranges (0..1), same duration rule (seconds, 0 = as
long as possible, about 65 s), independent of the main motors.

## Changes

| File | Change |
|---|---|
| `core/input/input.h` | `JoypadFeatures::has_joy_trigger_vibration()` / `start_joy_trigger_vibration()`, a `has_trigger_vibration` flag on `Joypad`, the three `Input` methods |
| `core/input/input.cpp` | Bindings; the methods validate and call the joypad's features, like `set_joy_light`; `_update_joypad_features` sets the flag; focus loss with `ignore_joypad_on_unfocused_application` stops trigger rumble too |
| `drivers/sdl/joypad_sdl.h/.cpp` | Reads `SDL_PROP_JOYSTICK_CAP_TRIGGER_RUMBLE_BOOLEAN` on connect; `start_joy_trigger_vibration` calls `SDL_RumbleJoystickTriggers` |
| `doc/classes/Input.xml` | The three methods |

## Design notes for the PR description

- **Direct call, not the timestamp poll.** The main motors go through
  `joy_vibration` + a timestamp that `JoypadSDL::process_events` polls. Trigger
  rumble follows the newer `JoypadFeatures` path (as `set_joy_light` does) and
  calls the driver at once. SDL ends the effect itself in
  `SDL_UpdateJoysticks`, which the driver already pumps.
- **No `get_joy_trigger_vibration_*` getters.** The main-motor getters exist
  mostly for the old polling design. Can be added if reviewers want parity.
- **Platforms.** SDL reports trigger motors for Xbox One / Series pads: on
  Windows through Windows.Gaming.Input or the HIDAPI Xbox driver, on macOS
  through GameController, on Linux only through HIDAPI. Android and iOS do not
  use the SDL driver; `has_joy_trigger_vibration` stays false there.

## Before submitting

1. Rebase on current `master`, build (`scons platform=windows` / `macos` /
   `linuxbsd`), run `doc/tools/make_rst.py` and the class reference check.
2. Test on an Xbox Series pad over USB and Bluetooth on Windows and macOS:
   triggers alone, triggers plus main motors at once (both must play), stop,
   focus loss.
3. Open a proposal on godot-proposals first if maintainers ask for one.
