# HapticsTriggers (GDExtension)

Trigger rumble for desktop Godot 4.5+: the motors in the triggers of Xbox One
and Xbox Series pads. The engine drives the two main motors
(`Input.start_joy_vibration`) but has no API for the trigger motors, although
its SDL3 does (`SDL_RumbleGamepadTriggers`). This extension fills that gap until
the engine gets one (see [`docs/engine-pr`](../docs/engine-pr)).

Optional. Without it the Haptics autoload works as before and
`rumble_triggers()` is a no-op.

## Files

| Path | What |
|---|---|
| `CMakeLists.txt` | Build. Fetches SDL3 (`release-3.4.20`, the version the engine vendors) and godot-cpp (`godot-4.5-stable`) |
| `src/haptics_triggers.*` | The `HapticsTriggers` class, registered as an engine singleton |
| `src/register_types.cpp` | Entry point `haptics_triggers_library_init` |
| `addon/HapticsTriggers/` | What a project copies to `res://addons/HapticsTriggers/`; the build writes the library into its `bin/` (gitignored) |

## Build

Needs CMake 3.24+, Python 3 (godot-cpp generates its bindings) and a C++17
compiler (MSVC 2022+ on Windows, Xcode on macOS).

```sh
cmake -S gdextension -B gdextension/build -DCMAKE_BUILD_TYPE=Release
cmake --build gdextension/build --config Release --parallel
```

The library lands in `gdextension/addon/HapticsTriggers/bin/`. CI builds Windows
and macOS (universal) on every tag (`build-triggers` in
`.github/workflows/release.yml`).

## Install

Copy `addon/HapticsTriggers/` (with `bin/`) to `res://addons/HapticsTriggers/`.
No plugin to enable: Godot loads `.gdextension` files on its own, and the Haptics
autoload finds the `HapticsTriggers` singleton.

## Use

Through the autoload:

```gdscript
Haptics.rumble_triggers(0.0, 1.0, 120)                 # left, right 0..1, ms
Haptics.rumble_steps([[0.2, 0.5, 60, 0.0, 1.0], 40])   # [weak, strong, ms, left, right]
Haptics.has_trigger_rumble()                           # the active pad has trigger motors
```

The singleton directly (normally not needed):

```gdscript
var t = Engine.get_singleton("HapticsTriggers")
t.is_available()                     # SDL came up
t.has_trigger_rumble(device)
t.rumble(device, weak, strong, left, right, ms)
t.stop(device); t.stop_all()
t.update()                           # every frame while rumbling (the autoload does it)
t.get_gamepads()                     # what this instance sees, for bug reports
```

## Two SDLs in one process

The engine already runs SDL3 for joypads. This extension starts a second,
statically linked SDL3 and keeps the two out of each other's way:

| Backend | Here | Why |
|---|---|---|
| Windows.Gaming.Input | on | Drives trigger motors, shared access |
| GameController (MFi, macOS) | on | Drives trigger motors, shared access |
| RawInput | off | `RegisterRawInputDevices` is per process: a second registration would take raw input away from the engine |
| HIDAPI | off, and not compiled in | Writes HID output reports; two writers clobber each other's state |
| DirectInput, XInput, IOKit | off | No trigger motors |

The extension never reads input (its event queue is disabled) and only starts
SDL the first time a pad is asked about.

**One writer per pad.** Windows.Gaming.Input sends the whole vibration state
(both motors and both triggers) on every change. For a pad this extension
handles, the autoload therefore sends the main motors through it too, never
through `Input.start_joy_vibration`, so the engine and the extension never
overwrite each other.

**Matching pads.** The two SDLs number devices independently. A Godot device
is matched to one of this instance's gamepads by vendor and product id
(`Input.get_joy_info`), then by serial number when both know it, then by
connection order among identical pads.

**macOS.** Both SDL copies define the same Objective-C classes; the runtime
logs "Class ... is implemented in both" and uses one of them. That is harmless
only while both copies are the same SDL version, which is why the SDL tag
follows the engine's. When the engine updates SDL, bump `HAPTICS_SDL_TAG`.
Experimental until checked on hardware.

**Linux.** No backend there can drive trigger motors without HIDAPI, so
`has_trigger_rumble()` is false. Not shipped.

## Platform support

| | Xbox One / Series over USB | over Bluetooth | Other pads |
|---|---|---|---|
| Windows 10+ | yes (WGI) | yes (WGI) | see below |
| macOS 11+ | yes (GameController) | yes | no trigger motors |
| Linux | no | no | no |

On Windows, Windows.Gaming.Input cannot say whether a pad has trigger motors,
so SDL reports them for every pad WGI treats as a gamepad (Xbox 360 included).
`has_trigger_rumble()` is then true, the trigger values do nothing, and the
main motors simply go through the extension, which drives them correctly.

Built and export-checked on Windows (MSVC, one exported symbol). Unverified on
hardware (roadmap section 7).
