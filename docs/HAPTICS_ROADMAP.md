# Haptics roadmap

Plan for taking this fork from "mobile haptics" to "haptics on every platform Godot ships to": iOS, Android and
desktop (Windows, macOS, Linux) with a gamepad connected. First written 2026-12-17, compressed on 2026-12-18 after an
interview on what is left: finished work is summarised in section 1 and documented where it lives (README, DEVELOP,
[gdextension/README](../gdextension/README.md)).

**Supported engines.** Godot 4.5+ for everything. The mobile plugins also still build for 3.x and 4.0 - 4.4 (Android
v1 below 4.2, v2 from 4.2; iOS `.gdip` for all). Desktop pad rumble on Godot 3 is planned (section 5).

## 1. Done

Forked from [kyoz/godot-haptics](https://github.com/kyoz/godot-haptics) at `9ee831f`.

| Area | What | Commits | Documented in |
|---|---|---|---|
| Mobile feedback surface | soft / rigid, intensity, selection, notifications, `is_supported()`, `prepare()`, cached generators, `play(Kind)` layer | `52753af` | README "Usage", "API" |
| Known issues | WARNING waveform gaps, CI / `build.env` default versions 4.5 and 4.7 | `dd7ed22` | |
| Desktop pad rumble | Router (last input device), per-pad sequencer, `rumble()` / `rumble_steps()` / `stop()`, safety stops, `pad_intensity` | `98011a1` | README "Gamepads and desktop" |
| Android plugin v2 | v2 editor addon for 4.2+, v1 kept below, built against Maven `godot:4.2.0.stable` | `6e7edf6` | DEVELOP "Workflow" |
| CoreHaptics | AHAP (`play_ahap()`), body `rumble_steps()` as AHAP, accurate `is_supported()`, weak link; Android `waveform()` | `e4d02ce` | README "Platform notes" |
| Trigger rumble | HapticsTriggers GDExtension (Windows WGI, macOS GameController) | `801316b` | gdextension/README |
| DualSense adaptive triggers | SDL's HIDAPI PS5 driver in the extension, helpers in the autoload, `set_pad_pattern()` | `1fc125a` | gdextension/README "DualSense" |
| Test tooling | Example **Tuner** and **Checklist** tabs, `docs/hardware-results` | `7ee834f` | [hardware-results](hardware-results/README.md) |
| Capability groups | Two pad pattern tables by actuator type (`Actuator.ERM` default, `Actuator.LINEAR`), detected per pad; Godot 4 and 3 | 2026-12-19 | README "Capability groups", section 8 below |

## 2. Decisions (2026-12-18)

| Topic | Decision |
|---|---|
| Next step | Test builds for the hardware pass, then the pass itself, then the new scope below |
| Test builds | All in GitHub Actions: Windows exe, Android debug APK, iOS **unsigned** IPA installed by sideloading (Sideloadly / AltStore with a free Apple ID, reinstall every 7 days) |
| Engine patch (`docs/engine-pr`) | **Not submitted.** Kept as a reference draft; the GDExtension is the shipped route. The autoload keeps preferring the engine API if Godot ever adds one |
| DualSense (adaptive triggers, HD haptics) | Shipped, labelled **experimental** until checked on a pad. No DualSense on hand |
| New scope | Godot 3 desktop rumble, Linux trigger rumble, DualSense HD haptics: all implemented, marked experimental where no hardware can check them (no Linux machine, no DualSense) |

## 3. Test builds (next)

A workflow separate from `release.yml`, run by hand (`workflow_dispatch`), that exports the example project
(`example/godot_4`) on Godot 4.5 and uploads one artifact per platform:

| Platform | Runner | Steps | Artifact |
|---|---|---|---|
| Windows | `windows-latest` | Build HapticsTriggers, copy into `addons/HapticsTriggers/bin`, export a new "Windows Desktop" preset headless | `haptics-example-windows.zip` (exe + pck + dll) |
| Android | `ubuntu-latest` | Build the v2 AAR into `addons/Haptics/bin`, install the Android build template, generate a debug keystore, export the Android preset as a debug APK (Gradle build) | `haptics-example.apk` |
| iOS | `macos-latest` | Build the iOS plugin into `example/godot_4/ios/plugins`, export the Xcode project, `xcodebuild archive` with signing off, pack `Payload/*.app` into an IPA | `haptics-example-unsigned.ipa` |

Notes:
- The Android preset exports an AAB today (`gradle_build/export_format=1`); the test build needs an APK
  (`export_format=0`), set on the command line or in a second preset.
- The iOS preset's Team ID is a placeholder. An unsigned export still needs a value Godot accepts; signing happens
  in the sideloading tool.
- Export templates for 4.5 are downloaded in the job (and cached).

## 4. Hardware pass

Every remaining check, as a tick list in run order: [CHECKLIST.md](CHECKLIST.md).

Run the **Checklist** tab on each cell, save reports to [hardware-results](hardware-results), tune `_PAD_PATTERNS`
with the **Tuner** tab and paste the result into the autoload. Hardware on hand: Xbox pad on Windows, Android and iOS
phones.

| Platform | Pads | Connection |
|---|---|---|
| Windows | Xbox (Series / One), DualSense, DualShock 4, Switch Pro | USB, Bluetooth |
| macOS | DualSense, Xbox, Switch Pro | USB, Bluetooth |
| Linux | Xbox, DualSense | USB, Bluetooth |
| Android | phone body; a pad over Bluetooth | |
| iOS | phone body; a pad over Bluetooth | |

Per cell: every `Kind` is felt and distinct, multi-pulse kinds keep their rests, a new call cancels the old one, focus
loss stops rumble, unplugging mid-rumble is clean.

| Area | Check |
|---|---|
| Android v2 | Plugin found (`Engine.has_singleton("Haptics")`), `VIBRATE` merged, every Kind and `waveform()` felt |
| iOS CoreHaptics | iOS 13+ `play_ahap`, body `rumble_steps` timing, background / foreground restarts the engine; iOS 12 launches if a device exists |
| HapticsTriggers, Windows | Xbox Series over USB and Bluetooth: triggers, triggers + motors together, Godot input unaffected, two identical pads map to the right devices |
| Pad on a phone | `start_joy_vibration` for a Bluetooth pad on Android / iOS (not verified yet) |
| Godot 3 desktop | Xbox pad on Windows with the Godot 3 example (section 5) |
| Untestable here | macOS, Linux, every DualSense check: stay experimental |

Known risks: DualSense over Bluetooth has reduced features in some stacks; Steam Input (when on) presents pads as
XInput, so rumble goes through Steam.

## 5. Godot 3 desktop rumble

Implemented (2026-12-18); runs on Godot 3.6 (headless smoke test), not yet run with a pad. The Godot 3 example gets every Kind, a rumble sequence
and a route / pad status line.

Port the Godot 4 pad backend (router, sequencer, `rumble()` / `rumble_steps()` / `stop()`, safety stops,
`pad_intensity`, `rumble_all_pads`) to `autoload/godot_3/Haptics.gd` with Godot 3 syntax. No trigger rumble, no
adaptive triggers (no GDExtension there).

What the engine gives on Godot 3: `Input.start_joy_vibration` drives XInput pads on Windows (Xbox; DualShock /
DualSense only through Steam Input or DS4Windows), evdev force feedback on Linux, and the IOKit force feedback API on
macOS (pads with a force feedback driver only). The README states that matrix instead of "mobile only". Checked with
the Xbox pad on Windows; Linux and macOS experimental.

## 6. Linux trigger rumble

Implemented (2026-12-18) as designed: SDL's HIDAPI Xbox One driver on Linux only, `ubuntu-latest` in `build-triggers`.
Not built on Linux locally yet (first CI run) and not run on a Linux machine.

The extension runs no HIDAPI driver for Xbox pads, so Linux has no trigger rumble. Route:

- **Bluetooth** (Xbox One S / Series): the pad is a HID device (`hid-microsoft` or `xpadneo`), so SDL's HIDAPI Xbox
  One driver can reach it through hidraw. Enable that driver on Linux only, for trigger rumble only, and send the main
  motors of that pad through the extension too (one writer per pad, as with WGI on Windows).
- **USB**: the pad speaks GIP, not HID; the kernel `xpad` driver owns it and HIDAPI needs libusb plus detaching
  `xpad`, which would take the pad away from the engine. Not done.
- **Permissions**: hidraw nodes are root-only unless a udev rule grants access (Steam installs one). Without access
  `has_trigger_rumble()` stays false; the gdextension README gives the rule.
- CI: add `ubuntu-latest` to `build-triggers` (`linux.x86_64`), with `libudev-dev`.

Experimental: no Linux machine to check it.

## 7. DualSense HD haptics

Implemented (2026-12-18) as designed, with `pad_hd_haptics` (off by default) routing the sequencer's steps to
`hd_rumble()`. Built on Windows (WASAPI), checked headless without a pad (no device found, calls return false, WAV
conversion right); Checklist has an HD section.

The DualSense's voice-coil actuators are driven by audio: over USB the pad is a 4-channel 48 kHz audio device and
channels 3 and 4 go to the left and right actuators. Bluetooth uses a proprietary encoding: **USB only**.

Design, in the HapticsTriggers extension:
- Turn on the SDL audio subsystem in the extension's static SDL (WASAPI, CoreAudio, PulseAudio / PipeWire behind one
  API). The engine's own audio is untouched; the game keeps its normal output device.
- Find the pad's audio device by name ("Wireless Controller" / "DualSense"), open it as 4 channels, write silence
  to channels 1 and 2 and the haptic signal to 3 and 4.
- API: `play_hd(device, AudioStreamWAV or PackedFloat32Array left, right)`, `stop_hd(device)`, `has_hd_haptics()`.
  The autoload adds `play_hd_haptics(stream)` and renders `rumble_steps()` as a low-frequency signal (around
  100 - 200 Hz) when the target pad is a DualSense over USB, so every Kind can use the actuators.
- Matching the audio device to a joypad: by order among DualSenses on USB, as the extension already does for
  identical pads; with one pad (the usual case) there is nothing to match.

Experimental: no DualSense to check it.

## 8. Capability groups (2026-12-19)

Rule: the default is the common denominator (two motor values and a duration, every pad, every platform); anything
more is a group of pads that share a capability, never a per-model branch. Decisions from the interview:

| Topic | Decision |
|---|---|
| `Kind` patterns | Grip motors only. No `Kind` drives trigger motors; triggers stay explicit calls |
| Xbox trigger motors vs DualSense adaptive triggers | Kept apart: `rumble_triggers()` for the first, `set_trigger_vibration()` for the second. Not merged into one call |
| Actuator type | Two pattern tables: ERM (default) and LINEAR (DualSense, Switch family, Steam Deck / Controller), picked per pad from USB ids, name as fallback, `pad_actuator` to override |

Pads that stand out from the baseline, from a survey of vendor docs and teardowns:

| Pad | Why | Group here |
|---|---|---|
| DualSense / DualSense Edge | Two voice-coil actuators driven as audio, adaptive triggers | LINEAR, adaptive triggers, HD haptics (USB) |
| Switch Pro, Joy-Con, Switch 2 pads | LRAs driven by frequency + amplitude (HD Rumble); a single Joy-Con has one actuator | LINEAR, through SDL's two-channel emulation |
| Steam Deck, Steam Controller (2026) | LRAs only (trackpads; the 2026 pad adds two in the grips), reached through Steam Input | LINEAR when seen directly; behind Steam Input the pad looks like an Xbox pad: ERM |
| GameSir Nova HD Rumble | Voice-coil actuators | Not detected (ids unknown): ERM unless `pad_actuator` is set |
| Third-party pads in Switch mode | Spinning motors behind a Switch Pro id | Detected as LINEAR; `pad_actuator` overrides |

Not done: native HD Rumble (frequency control) for the Switch family, which SDL's rumble API does not expose. The
LINEAR table is untuned (no such pad on hand).

## 9. Not haptics, for reference

Pad gyro, accelerometer, LED and touchpad are input features already in the engine (Godot 4.7: motion sensors,
`set_joy_light`; 4.8 adds automatic calibration and the touchpad API). Nothing to add to this plugin.

## 10. Order

Nothing is left to implement; what remains is verification, tracked in [CHECKLIST.md](CHECKLIST.md).

1. ~~Compress this roadmap, record the decisions.~~ Done.
2. ~~Test builds workflow (section 3).~~ Written; Windows and iOS Xcode export checked locally, first CI run pending.
3. Hardware pass with the Xbox pad and both phones, pattern tuning (section 4).
4. ~~Godot 3 desktop rumble (section 5).~~ Implemented; check on the Xbox pad in the same pass.
5. ~~Linux trigger rumble (section 6).~~ Implemented; first Linux build in CI pending.
6. ~~DualSense HD haptics (section 7).~~ Implemented; needs a DualSense.
7. ~~Capability groups (section 8).~~ Implemented; headless test on 4.5 and 4.7 (the Godot 3 port was not run: no 3.x binary on this machine), the LINEAR table needs a pad to tune.

## Sources

- [Godot docs: Controllers, gamepads, and joysticks](https://docs.godotengine.org/en/latest/tutorials/inputs/controllers_gamepads_joysticks.html) (SDL3 since 4.5, `start_joy_vibration`)
- [Godot docs 4.7: Controller features](https://docs.godotengine.org/en/4.7/tutorials/inputs/controller_features.html)
- [Godot docs 4.4: Android plugins](https://docs.godotengine.org/en/4.4/tutorials/platform/android/android_plugin.html)
- [SDL3: SDL_RumbleGamepad](https://wiki.libsdl.org/SDL3/SDL_RumbleGamepad), [SDL_RumbleJoystickTriggers](https://dyn.manpages.debian.org/unstable/libsdl3-doc/SDL_RumbleJoystickTriggers.3.en.html)
