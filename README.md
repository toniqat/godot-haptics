<h1 align="center">
  <br>
  <img src="./icon.png" alt="Godot Native Haptics" width=512>
  <br>
  Godot Native Haptics
  <br>
</h1>

<h4 align="center">Godot plugin for native haptics on iOS and Android, and gamepad rumble on every platform. Godot 3 &amp; 4.</h4>

> **Fork of [kyoz/godot-haptics](https://github.com/kyoz/godot-haptics)** (MIT © Kyoz).
> Upstream exposes three effects - `light` / `medium` / `heavy`, all
> `UIImpactFeedbackGenerator` on iOS. This fork adds the rest of the platform
> feedback surface: **selection ticks, success / warning / error notifications,
> the soft and rigid impact styles, variable intensity, and `prepare()`** - plus
> a GDScript wrapper with a high-level `play(Kind)` API, an `enabled` toggle and
> a `Input.vibrate_handheld` fallback.

<p align="center">
  <a href="#about">About</a> •
  <a href="#installation">Installation</a> •
  <a href="#auto-update">Auto update</a> •
  <a href="#usage">Usage</a> •
  <a href="#api">API</a> •
  <a href="#gamepads-and-desktop">Gamepads</a> •
  <a href="#platform-notes">Platform notes</a> •
  <a href="#contribute">Contribute</a>
</p>

# About

Godot's built-in `Input.vibrate_handheld()` produces one undifferentiated buzz.
What a mobile UI actually wants is the platform's own feedback vocabulary - the
crisp tick when a value changes under your finger, the double-tap that means
"that worked", the hard knock of a heavy impact. On iOS those come from
`UIFeedbackGenerator`; on Android from tuned `VibrationEffect` waveforms.
This plugin exposes both behind one API.

**iOS.** The fixed effects are UIKit, which the app already links. Custom
patterns (AHAP) and the accurate capability check use CoreHaptics on iOS 13+.
CoreHaptics is weak-linked, so the plugin still loads on older iOS, where those
calls report `false` and do nothing.

# Installation

## iOS

Download the iOS plugin from the releases page (match your Godot version) and
extract it to `your_project/ios/plugins`, then enable `Haptics` in the iOS
export preset.

## Godot 4.2+: the addon

Download `haptics-<version>.zip` from the releases page and extract it at your
project root. You get `res://addons/Haptics/` (editor plugin, the `Haptics`
autoload script, the Android AAR) and `res://addons/HapticsTriggers/` (optional
desktop trigger rumble, see [Gamepads](#gamepads-and-desktop); delete the folder
if you do not want it). Enable `Haptics` in *Project Settings > Plugins*. That:

- registers the `Haptics` autoload (`res://addons/Haptics/Haptics.gd`), unless
  the project already has an autoload of that name;
- puts the AAR into Android exports. There is no checkbox in the export preset,
  and one zip works on every 4.2+ version;
- adds the opt-in [auto update](#auto-update).

## Android

**Godot 4.2+ (plugin v2).** The addon above is all there is to install.

**Godot 3.x, 4.0, 4.1 (plugin v1).** Download `android-template-<version>.zip`
for your exact Godot version, extract it to `your_project/android/plugins`,
and enable `Haptics` in the Android export preset.

Either way, enable *Gradle Build* in the Android export preset (plugins need
it, see [Gradle builds](https://docs.godotengine.org/en/stable/tutorials/export/android_gradle_build.html)).
The `VIBRATE` permission comes from the plugin's manifest, so you do not have
to tick it yourself.

## Autoload

With the Godot 4.2+ addon the autoload is registered for you. Otherwise (Godot 3,
4.0, 4.1, or a project without the addon) copy the [autoload script](./autoload)
for your Godot version into your project and register it as an autoload named
`Haptics`. It self-initialises in `_ready()`; `init()` remains available and
idempotent if you prefer to control when plugins come up.

## Auto update

Godot 4.2+, with the addon enabled. Off by default: tick
*Project Settings > Haptics > Auto Update* (`haptics/auto_update`) and restart
the editor.

When on, 5 seconds after the editor starts the plugin reads the latest GitHub
release of this repository. If it is newer than the installed version
(`res://addons/Haptics/plugin.cfg`), it downloads and installs it without
asking: one line in the Output panel, no dialog, no editor restart.

| Folder | Updated |
|---|---|
| `res://addons/Haptics/` | always |
| `res://addons/HapticsTriggers/` | when the folder exists |
| `res://ios/plugins/haptics/` | when the folder exists and the release has a build for the editor's Godot version |

Good to know:

- The folders are replaced: files a release no longer has are deleted, local
  edits in them are lost.
- Scripts and the AAR are used right away, a library the editor has loaded
  (HapticsTriggers) from the next editor start.
- An autoload script you copied elsewhere is not updated. Point the autoload at
  `res://addons/Haptics/Haptics.gd` instead.
- Android plugin v1 (`android/plugins`, Godot below 4.2) is not updated.
- Network failures are silent. A failed install warns once and is tried again
  after the next check.
- GitHub is asked at most once every 6 hours per machine, and at the same
  editor start as the other toniqat plugins (Cine Sequencer); the starts in
  between use the cached answer. Nothing runs in command line (`--headless`)
  exports.

# Usage

Two layers. Reach for the high-level one in game code:

```gdscript
Haptics.play(Haptics.Kind.SELECT)    # a value changed under the finger
Haptics.play(Haptics.Kind.MEDIUM)    # a committed action
Haptics.play(Haptics.Kind.SUCCESS)   # an outcome in the player's favour
```

It absorbs the `enabled` toggle, the platform check and the missing-plugin
fallback, so call sites never branch. Drop to the low-level layer when you want
an iOS style with no cross-platform meaning, or a custom intensity:

```gdscript
Haptics.selection()
Haptics.rigid()
Haptics.impact(Haptics.STYLE_HEAVY, 0.4)   # intensity 0..1
```

Warm the engine a beat before you expect feedback - the first haptic of a
session is otherwise noticeably late:

```gdscript
Haptics.prepare()
```

Let the player turn it off:

```gdscript
Haptics.enabled = false
```

On desktop, and on a phone with a pad in the player's hands, the same calls
rumble the gamepad instead (see [Gamepads](#gamepads-and-desktop)).
Calls with nowhere to go are silent no-ops, so you never need to guard.

For gameplay feel (hit taken, parry, heavy landing) drive the motors directly:

```gdscript
Haptics.rumble(0.4, 1.0, 120)                               # weak, strong 0..1, ms
Haptics.rumble_steps([[0.3, 0.3, 40], 50, [0.4, 1.0, 120]]) # a bare number is a rest
Haptics.stop()
```

For more detail, see [examples](./example/).

# API

## High level

```gdscript
enum Kind { SELECT, LIGHT, MEDIUM, HEAVY, SOFT, RIGID, SUCCESS, WARNING, ERROR }

void play(kind: int)          # the call game code should use
var  enabled: bool            # player-facing toggle (persist it yourself)

var  pad_intensity: float     # 0..1, scales both pad motors (persist it yourself)
var  rumble_all_pads: bool    # rumble every connected pad, not just the last used
var  pad_hd_haptics: bool     # Godot 4: DualSense on USB plays patterns on its HD actuators (experimental)
```

## Low level

```gdscript
# impact - UIImpactFeedbackGenerator / tuned waveforms
void light()                                  # small, light elements colliding
void medium()                                 # moderately sized elements
void heavy()                                  # large, heavy elements
void soft()                                   # soft and diffuse    (iOS 13+)
void rigid()                                  # hard and crisp      (iOS 13+)
void impact(style: int, intensity: float)     # intensity 0..1      (iOS 13+ / Android 8+)

# selection - UISelectionFeedbackGenerator / EFFECT_TICK
void selection()

# notification - UINotificationFeedbackGenerator / tuned waveforms
void notify_success()
void notify_warning()
void notify_error()

# custom patterns
bool has_core_haptics()                            # iOS 13+ with a Taptic Engine
bool play_ahap(pattern)                            # AHAP Dictionary, JSON text or res:// path (iOS 13+)
bool waveform(timings: PackedInt32Array,           # Android: ms per segment,
              amplitudes: PackedInt32Array)        #   amplitude 0..255 (0 = gap); native plugin call
void stop_patterns()                               # native plugin call; stop() also does this

# capability
bool is_supported()            # device can produce haptics
bool has_plugin()              # native plugin is loaded at all
void prepare()                 # warm the Taptic Engine (no-op on Android)

# gamepad / raw motors (trigger rumble: Godot 4 only)
void rumble(weak: float, strong: float, ms: int)   # one pulse, routed like play()
void rumble_steps(steps: Array)                    # [[weak, strong, ms(, left, right)], rest_ms, ...]
void rumble_triggers(left: float, right: float, ms: int)  # trigger motors (HapticsTriggers extension)
bool has_trigger_rumble(device: int = -1)          # the pad has trigger motors we can drive
void stop()                                        # stop every pad, drop sequences, release triggers
int  route()                                       # Route.NONE / PAD / BODY
int  get_pad()                                     # device id of the target pad, -1 if none

# DualSense adaptive triggers (Godot 4, HapticsTriggers extension)
enum Trigger { LEFT, RIGHT, BOTH }
bool has_adaptive_triggers(device: int = -1)
void set_trigger_resistance(side, start: float, strength: float)
void set_trigger_weapon(side, start: float, end: float, strength: float)
void set_trigger_vibration(side, start: float, amplitude: float, frequency: int)
void set_trigger_off(side = Trigger.BOTH)
void set_trigger_effect_raw(side, block: PackedByteArray)   # 11-byte firmware block

# DualSense HD haptics (Godot 4, HapticsTriggers extension, USB, experimental)
bool has_hd_haptics(device: int = -1)
bool play_hd_haptics(stream: AudioStreamWAV, device: int = -1)   # 8 / 16-bit PCM

# pad pattern tables: one per actuator type
enum Actuator { ERM, LINEAR }                      # spinning motors / linear and voice-coil actuators
int  get_pad_actuator(device: int = -1)            # the table play() uses on this pad
var  pad_actuator: int = -1                        # force one table for every pad; -1: detect per pad

# pad pattern tuning (actuator -1: get reads the current pad's table, set / reset touch both)
Array get_pad_pattern(kind: int, built_in: bool = false, actuator: int = -1)
void  set_pad_pattern(kind: int, steps: Array, actuator: int = -1)   # same step format as rumble_steps()
void  reset_pad_patterns(kind: int = -1, actuator: int = -1)         # -1: every Kind
```

On a phone, `rumble()` and `rumble_steps()` play natively as one pattern, so
their timing does not depend on the frame rate: an AHAP pattern on iOS 13+
(intensity = the stronger motor, sharpness high for weak-dominant pulses, low
for strong-dominant ones, pulses under 20 ms become taps) and one vibrator
waveform on Android (amplitude = the stronger motor). Without either, each
pulse becomes one `impact()`: strong-dominant is heavy or rigid, weak-dominant
is soft or light, balanced is medium, and pulses of 80 ms or more pick the
fuller style of each pair.

`play_ahap()` is for hand-made Core Haptics patterns. It returns `false` and
does nothing unless the feedback would go to the phone body and CoreHaptics is
there, so fall back yourself:

```gdscript
if not Haptics.play_ahap("res://haptics/heartbeat.ahap"):
    Haptics.play(Haptics.Kind.HEAVY)
```

`.ahap` files are not resources: add `*.ahap` to the export preset's
*Filters to export non-resource files*.

The autoload and the native plugin ship together. An autoload newer than the
plugin falls back to the per-pulse path where it can, but on Android an older
plugin logs a "method not found" error for `waveform`.

Style constants (`STYLE_LIGHT` … `STYLE_RIGID`) are plain ints shared by both
platforms, so one number selects a `UIImpactFeedbackStyle` on iOS and a
waveform on Android.

# Gamepads and desktop

Best on **Godot 4.5+**: since 4.5 joypads on Windows, macOS and Linux go
through SDL3, so Xbox, DualShock 4, DualSense and Switch Pro rumble work from
the engine alone (`Input.start_joy_vibration`). No native plugin is involved;
nothing to install beyond the autoload. Godot 3 has the same pad API with
fewer pads, see [below](#godot-3).

**Routing.** Feedback goes to whatever the player last touched. A joypad button
or a stick / trigger past a dead zone selects that pad. A key, mouse click,
mouse movement or touch selects the phone body on iOS / Android and nothing on
desktop. Until the first input, desktop uses the first connected pad.
`route()` reports the current choice. Tracking runs in the autoload's
`_input()`, so a node that marks every event handled in its own `_input()`
hides those events from it.

**Patterns.** Each `Kind` is a short sequence of `(weak, strong, ms)` pulses
and rests (`_PAD_PATTERNS` in the autoload); multi-pulse kinds such as
`WARNING` keep their gaps. A new call on the same pad replaces the running
sequence. Steps advance on frames, so timings are quantised to the frame time
(about 16 ms at 60 fps). The values are starting points to tune on hardware:
the example project's **Tuner** tab edits them live and exports new tables,
and `set_pad_pattern()` lets a game swap in its own.

**Capability groups.** Everything starts from the common denominator: two
motor values and a duration, which every pad and every platform can play.
`play()` and the styles use only that, so a `Kind` feels alike on any pad.
Pads are then grouped by what they add, never by model:

| Group | Pads | What it changes | Check |
|---|---|---|---|
| Baseline, spinning motors (`Actuator.ERM`) | Xbox, DualShock 4, most third-party pads, anything behind Steam Input | `_PAD_PATTERNS`, the default table | |
| Linear / voice-coil actuators (`Actuator.LINEAR`) | DualSense, DualSense Edge, Switch Pro, Joy-Con, Switch 2 pads, Steam Deck, Steam Controller | `_PAD_PATTERNS_LINEAR`: shorter, slightly stronger pulses, since these actuators start and stop within a few ms | `get_pad_actuator()` |
| Trigger motors | Xbox One / Series / Elite, "for Xbox" licensed pads | `rumble_triggers()` and the trigger values of a step; explicit calls only, no `Kind` uses them | `has_trigger_rumble()` |
| Adaptive triggers | DualSense, DualSense Edge | `set_trigger_*()`; explicit calls only | `has_adaptive_triggers()` |
| HD haptics | DualSense on USB | `pad_hd_haptics`, `play_hd_haptics()` | `has_hd_haptics()` |

The actuator type is read from the pad's USB vendor / product id (its name on
platforms that hide the ids), once per connection. Two cases it cannot see: a
pad behind Steam Input or another XInput wrapper reports as an Xbox pad and
gets the ERM table, and a third-party pad in Switch mode reports as a Switch
Pro Controller and gets the LINEAR table although its motors spin. Set
`pad_actuator` (for example from a settings screen) to force one table. The
LINEAR table is untuned: no such pad was on hand (experimental).

**Safety.** Every pad stops on focus loss, on app pause and when the autoload
leaves the tree. A pulse is clamped to 1 ms .. 2 s (Godot reads 0 as infinite).
The autoload processes while the tree is paused, so pause menus keep feedback.
A disconnected pad is dropped and the next connected one takes over.

**Capability.** `is_supported()` is true when a pad is connected. On engines
with `Input.has_joy_vibration` a pad without motors does not count; on older
ones it does.

**Trigger rumble.** The motors in the triggers of Xbox One / Series pads:

```gdscript
Haptics.rumble_triggers(0.0, 1.0, 120)                  # left, right 0..1, ms
Haptics.rumble_steps([[0.2, 0.5, 60, 0.0, 1.0], 40])    # [weak, strong, ms, left, right]
Haptics.has_trigger_rumble()
```

Godot has no API for them, so this needs the optional
[HapticsTriggers GDExtension](./gdextension) (Windows and macOS; Linux for
Bluetooth pads with hidraw access, experimental; copy it to
`res://addons/HapticsTriggers/`). Without it, trigger values are ignored. An
engine with `Input.start_joy_trigger_vibration` is used instead when present
(a reference draft of that API is in [docs/engine-pr](./docs/engine-pr); it is
not being submitted upstream).

**DualSense adaptive triggers (experimental).** Resistance, a weapon-style
break and trigger vibration, through the same extension:

```gdscript
Haptics.set_trigger_weapon(Haptics.Trigger.RIGHT, 0.3, 0.6, 1.0)   # start, end, strength
Haptics.set_trigger_resistance(Haptics.Trigger.LEFT, 0.0, 0.5)    # start, strength
Haptics.set_trigger_vibration(Haptics.Trigger.BOTH, 0.2, 0.8, 40) # start, amplitude, Hz
Haptics.set_trigger_off()
```

Positions and strengths are 0..1 of the trigger's travel and snap to the
controller's 10 zones and 8 strength steps. An effect stays until replaced:
`stop()`, focus loss, pause, exit and `enabled = false` release it, so set it
again when focus returns. The first `has_adaptive_triggers()` or
`set_trigger_*()` call switches on the extension's DualSense driver; a game
that never calls them never opens a DualSense from the extension.
Experimental: built, but not yet checked on a DualSense.

**DualSense HD haptics (experimental).** Over USB the DualSense's voice-coil
actuators are driven like speakers, through the pad's own audio device. The
extension opens that device only (never the game's output) when asked:

```gdscript
Haptics.pad_hd_haptics = true                            # every Kind and rumble_steps() on the actuators
Haptics.play_hd_haptics(preload("res://haptics/thud.wav"))   # a hand-made signal, left / right channels
```

With `pad_hd_haptics` each pulse becomes a tone (strong motor about 100 Hz,
weak about 200 Hz) instead of the pad's rumble emulation. `play_hd_haptics()`
takes an uncompressed WAV (import with compression *Disabled*). Over
Bluetooth, or without the extension, both fall back to normal rumble /
return `false`. Not yet checked on a DualSense.

**Hardware pass.** The example project's **Checklist** tab walks the checks of
[roadmap section 4](./docs/HAPTICS_ROADMAP.md#4-hardware-pass) and saves a
Markdown report; keep reports in [docs/hardware-results](./docs/hardware-results).

## Godot 3

The Godot 3 autoload has the same routing, patterns, sequencer, safety stops
and pad API (`rumble()`, `rumble_steps()`, `stop()`, `pad_intensity`,
`rumble_all_pads`, `get_pad_pattern()` / `set_pad_pattern()`, the two pattern
tables and `get_pad_actuator()` / `pad_actuator`). Godot 3 has no
SDL3, so what rumbles depends on its own joypad drivers:

| | Rumbles | Does not |
|---|---|---|
| Windows | XInput pads (Xbox 360 / One / Series) | DualShock, DualSense, Switch Pro (unless Steam Input or a wrapper presents them as XInput) |
| Linux | Pads whose kernel driver supports force feedback (evdev `FF_RUMBLE`: `xpad`, `hid-sony`, `hid-nintendo`) | |
| macOS | Pads with a force feedback driver (IOKit) | Most pads: Apple's GameController pads are not force feedback devices to Godot 3 |

No trigger rumble, no adaptive triggers (no GDExtension in Godot 3).
`is_supported()` counts any connected pad. Not yet checked on hardware: the
Xbox pad on Windows is in the next pass; Linux and macOS stay experimental.

# Platform notes

**iOS.** `soft`, `rigid` and `impact()` intensity need iOS 13; on older
versions they degrade to the nearest fixed-strength style rather than going
silent. Generators are cached and pre-warmed, which is what makes `prepare()`
meaningful - allocating a fresh generator per call (as upstream did) throws
away the warm-up every time. All calls are marshalled to the main thread.
`is_supported()` is accurate on iOS 13+ (`CHHapticEngine` hardware
capabilities); below that it is a heuristic (any iPhone). Calls on hardware
without a Taptic Engine are silent no-ops, so use `is_supported()` to decide
whether to *offer* a haptics setting, not to gate calls.

CoreHaptics is weak-linked without any export setting: the plugin is compiled
for iOS 10, so every CoreHaptics reference is weak, and the linker then loads
the framework as optional. Do not list `CoreHaptics.framework` in the `.gdip`:
that adds it to Xcode as a required framework and the app would fail to launch
on iOS 12. One engine is shared by the app; iOS stops it in the background and
the next pattern restarts it.

**Android.** Amplitude control needs API 26; `selection()` uses the platform's
own `EFFECT_TICK` on API 29+ and a hand-rolled waveform below that. Impact and
notification waveforms are adapted from
[Capacitor's haptics plugin](https://github.com/ionic-team/capacitor-plugins).
`prepare()` is a no-op - nothing to warm.

**Fallback.** With the autoload installed but the native plugin missing, calls
fall back to `Input.vibrate_handheld()` and warn once. That exists so a
misconfigured build still feels like something, not so it can pass for the real
thing.

# Contribute

Build and release are automated - see [DEVELOP.md](./DEVELOP.md).
Push a tag and CI builds both platforms on their own runners.

# License

MIT © [Kyoz](mailto:banminkyoz@gmail.com) - original work.
Fork modifications under the same license.
