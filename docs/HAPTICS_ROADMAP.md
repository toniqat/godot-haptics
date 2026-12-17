# Haptics roadmap

Plan for taking this fork from "mobile haptics" to "haptics on every platform Godot ships to": iOS, Android and
desktop (Windows, macOS, Linux) with a gamepad connected. Written 2026-12-17 against `main` at `75cf71c`, updated
the same day after sections 2, 3, 5 and 6 were implemented (status in section 9).

**Supported engines.** Godot 4.5+ for everything. The mobile plugins also still build for 3.x and 4.0 - 4.4 (Android
v1 below 4.2, v2 from 4.2; iOS `.gdip` for all), and desktop pad rumble works on older 4.x only where the engine's
own joypad driver supports it.

## 1. Where the fork stands

Forked from [kyoz/godot-haptics](https://github.com/kyoz/godot-haptics) at `9ee831f` (support: godot 4.7). Commits
on top:

| Commit | What |
|---|---|
| `52753af` | The full native feedback surface on both platforms (the real change, see below) |
| `60bc794` | Upstream funding links dropped |
| `75cf71c` | CI builds only the versions named in `BUILD_VERSIONS` (default 4.5), curl instead of wget, action versions bumped |
| `dd7ed22` | Section 2: WARNING waveform gaps, CI / `build.env` default versions 4.5 and 4.7 |
| `98011a1` | Section 3: desktop / pad rumble in the Godot 4 autoload |
| `6e7edf6` | Section 5: Android plugin v2 for 4.2+, v1 kept below; example project on 4.5 |
| `e4d02ce` | Section 6: CoreHaptics (AHAP, accurate `is_supported()`) on iOS 13+, Android `waveform()` |
| `801316b` | Section 6: trigger rumble (HapticsTriggers GDExtension + engine PR draft) |
| `1fc125a` | Section 6: DualSense adaptive triggers (extension + autoload), `set_pad_pattern()` for tuning |
| `7ee834f` | Section 7 tooling: example Tuner and Checklist tabs, `docs/hardware-results` |

### Feature surface

| | Upstream | This fork |
|---|---|---|
| Impact | `light` / `medium` / `heavy` | + `soft` / `rigid` (iOS 13+, nearest fixed style below) |
| Intensity | none | `impact(style, intensity)`, 0..1 |
| Selection tick | none | `selection()`: `UISelectionFeedbackGenerator`; Android `EFFECT_TICK` on API 29+ |
| Notification | none | `notify_success` / `notify_warning` / `notify_error` (Android waveforms from Capacitor) |
| Capability | none | `is_supported()`; Android also `has_amplitude_control()` |
| Warm up | none | `prepare()` (iOS; no-op on Android) |

### Quality changes

- iOS: generators are cached and pre-warmed. Upstream allocated one per call, which threw the warm-up away and made
  the first haptic of a session late. Every call runs on the main thread.
- Android: one `play()` funnel for every waveform; amplitude scaling never turns an audible pulse into silence;
  nothing runs without a vibrator.
- GDScript: a high-level `play(Kind)` layer that absorbs the `enabled` toggle, the platform check and a
  `Input.vibrate_handheld` fallback when the plugin is missing. Self-initialising (`_ready`), `init()` idempotent.

## 2. Known issues (fix first)

All done (`dd7ed22`, `98011a1`, `6e7edf6`, `e4d02ce`); kept for the record.

| # | Issue | Where | Fix |
|---|---|---|---|
| 1 | `WARNING` waveform has no gaps: every amplitude is 255, so the 40 / 50 ms rests also vibrate and the three pulses become one ~230 ms buzz (copied as is from Capacitor) | `HapticsNotificationType.java` | Amplitudes `{0, 255, 0, 255, 0, 255}` |
| 2 | Android plugin is the v1 format (`.gdap`, `org.godotengine.plugin.v1`), deprecated since Godot 4.2 | `android/` | Migrate to v2 (section 5) |
| 3 | CI default `BUILD_VERSIONS` is 4.5, the consuming project runs 4.7 | `.github/workflows/release.yml` | Default to the version actually shipped |
| 4 | `build.env` defaults (`DEFAULT_*_TEMPLATE`) still 3.5.2 | `build.env` | Align with the CI default |
| 5 | iOS `is_supported()` is a heuristic (any iPhone = true, including ones without a Taptic Engine) | `haptics.mm` | Document only; the accurate query needs CoreHaptics (section 6) |
| 6 | The wrapper states "every call is a silent no-op on desktop" | `autoload/godot_4/Haptics.gd` | Replaced by the desktop backend (section 3) |

## 3. Desktop gamepad rumble (main work)

Done in `98011a1` as designed below; trigger values per step were added later (section 6).

### Why no native code is needed

Godot already has `Input.start_joy_vibration(device, weak, strong, duration)` and `Input.stop_joy_vibration(device)`.
Since Godot 4.5 joypads on Windows, macOS and Linux go through SDL3, so Xbox, DualShock 4, DualSense and Switch Pro
rumble work from the engine alone. Before 4.5 desktop rumble was uneven (Windows: XInput pads only). The desktop
backend is therefore GDScript only, in `autoload/godot_4/Haptics.gd`, and needs Godot 4.5+. The Godot 3 wrapper stays
mobile only.

### Design

**Backends.** Replace the `_mobile` early return with a router:

```
play(kind)
  -> not enabled: return
  -> _route():
       PAD     -> _pad_play(kind)      # Input.start_joy_vibration
       MOBILE  -> plugin / vibrate_handheld fallback (unchanged)
       NONE    -> return
```

`_route()` picks by the last input device: a joypad event last = PAD (also on a phone with a pad connected), a touch
/ key / mouse event last = MOBILE on iOS / Android, NONE on desktop. Tracked in `_input()` (`InputEventJoypadButton`,
`InputEventJoypadMotion` past a dead zone, `InputEventScreenTouch`, key, mouse).

**Target pad.** The device id of the last joypad event. `Input.joy_connection_changed` drops a disconnected pad
and stops its rumble. Option: `rumble_all_pads` for local multiplayer menus.

**Kind patterns.** A pad rumble is (weak 0..1, strong 0..1, ms). Multi-pulse kinds are a list of steps, a step
with both motors at 0 being a rest. Starting values (tune on hardware):

| Kind | Steps (weak, strong, ms) |
|---|---|
| SELECT | (0.25, 0.0, 25) |
| LIGHT | (0.4, 0.0, 40) |
| MEDIUM | (0.5, 0.3, 60) |
| HEAVY | (0.6, 0.9, 110) |
| SOFT | (0.35, 0.15, 90) |
| RIGID | (0.0, 0.8, 35) |
| SUCCESS | (0.5, 0.2, 50), rest 70, (0.3, 0.0, 40) |
| WARNING | (0.6, 0.3, 50), rest 60, (0.6, 0.3, 50), rest 60, (0.6, 0.3, 50) |
| ERROR | (0.3, 0.3, 40), rest 50, (0.4, 1.0, 120) |

**Sequencer.** `start_joy_vibration` plays one pulse, so multi-step kinds need a small sequencer: one running
sequence per pad, driven by `_process` time (not `SceneTreeTimer`, so a new call cancels cleanly). A new `play()`
on the same pad replaces the running sequence. Rests call `stop_joy_vibration`.

**Low-level gameplay API.** `Kind` is UI-shaped. Combat feel (hit taken, parry, heavy landing) needs direct control:

```gdscript
func rumble(weak: float, strong: float, ms: int) -> void   # one pulse, routed like play()
func rumble_steps(steps: Array) -> void                    # custom sequence, same format as the table
func stop() -> void                                        # stop every pad
```

On mobile `rumble()` maps to the plugin's `impact(style, intensity)`, style picked by the dominant motor and length.

**Settings.** `enabled` (exists), `pad_intensity` 0..1 (multiplies both motors), and the caller persists both.

**Safety.**
- Stop every pad on `NOTIFICATION_APPLICATION_FOCUS_OUT`, on `NOTIFICATION_PAUSED` when the autoload does not
  process while paused, and on `_exit_tree`.
- Never pass duration 0 (infinite in Godot); clamp to at least 1 ms and at most a cap (2 s).
- `is_supported()` on desktop = a pad is connected. Godot 4.5 has no "this pad has motors" query; engines with
  `Input.has_joy_vibration` are asked, so a pad without motors does not count there.

### Size

About 150 - 250 lines of GDScript, one to two days. The cost is the hardware pass (section 7).

## 4. Godot 3

Out of scope for desktop: no SDL3 there, rumble on Windows is XInput only. Keep the Godot 3 wrapper in step with the
mobile API changes and the section 2 fixes only.

## 5. Android plugin v2 migration

Done in `6e7edf6`. As built: one manifest per format (`android/app/src/v1|v2`), picked with `-PgodotPluginApi`; the
v2 AAR compiles against `org.godotengine:godot:4.2.0.stable` from Maven Central, so one
`android-plugin-v2-godot-4.2+.zip` (an `addons/Haptics` editor addon) serves every 4.2+ version; 3.x / 4.0 / 4.1 keep
the per-version v1 zips.

1. Manifest meta-data prefix `org.godotengine.plugin.v1` -> `org.godotengine.plugin.v2`.
2. Delete `Haptics.gdap`; package as a v2 plugin (an `EditorExportPlugin` addon that ships the AAR), per the Godot
   4.2+ Android plugin docs.
3. The constructor already uses `getActivity()`, which v2 requires.
4. Update `scripts/android/*` and the README install steps. v2 targets Godot 4.2+, so 3.x / 4.0 / 4.1 keep a v1
   build or are dropped from `build.env`.

## 6. Beyond the engine API (optional, large)

Only if a game needs them; each is weeks, not days.

Status: CoreHaptics done (`e4d02ce`): weak-linked by compiling for iOS 10 and leaving it out of the `.gdip`, with
`play_ahap()` and body `rumble_steps()` as AHAP. Trigger rumble done twice over (`801316b`): the
[HapticsTriggers GDExtension](../gdextension) (Windows WGI, macOS GameController; Linux impossible without HIDAPI)
and a [draft engine patch](engine-pr) the autoload will prefer once merged; the patch builds on `master` and passes
the class reference check (Windows, see its README). DualSense adaptive triggers done (`1fc125a`) in the same
extension: SDL's HIDAPI PS5 driver, switched on at first use, sends trigger-only effect reports next to the engine's
SDL; resistance, weapon and vibration helpers in the autoload. DualSense HD haptics (audio-driven) not started.

| Feature | Why the engine is not enough | Route |
|---|---|---|
| Trigger rumble (Xbox impulse triggers, DualSense) | SDL3 has `SDL_RumbleGamepadTriggers`; Godot does not expose it | GDExtension linking SDL3, or an engine PR |
| DualSense adaptive triggers | Not in SDL's portable API | `SDL_SendGamepadEffect` through the PS5 HIDAPI driver in the extension (done) |
| DualSense HD haptics | Driven by the pad's audio channel, not by reports | Platform audio routing; not planned |
| Custom iOS waveforms (AHAP), accurate `is_supported()` | Needs CoreHaptics | Weak-link `CoreHaptics.framework` (a strong link crashes at launch on iOS 12). As built: compiled for iOS 10 so every reference is weak, and kept **out** of the `.gdip`, which would list it as required |

## 7. Test matrix

| Platform | Pads | Connection |
|---|---|---|
| Windows | Xbox (Series / One), DualSense, DualShock 4, Switch Pro | USB, Bluetooth |
| macOS | DualSense, Xbox, Switch Pro | USB, Bluetooth |
| Linux | Xbox, DualSense | USB, Bluetooth |
| Android | phone body; a pad over Bluetooth | |
| iOS | phone body; a pad over Bluetooth | |

Check per cell: every `Kind` is felt and distinct, multi-pulse kinds keep their rests, a new call cancels the old one,
focus loss stops rumble, unplugging mid-rumble is clean.

Known risks to confirm: DualSense over Bluetooth has reduced features in some stacks; Steam Input (when on) presents
pads as XInput, so rumble goes through Steam; `start_joy_vibration` for a pad on Android / iOS was not verified.

Added by section 5 / 6. Checked headless on Godot 4.5 (Windows): the scripts compile, the example runs, the
extension loads and starts SDL, and step / AHAP conversion is right. Nothing has run on a device or with a pad yet:

| Area | Check |
|---|---|
| Android v2 | 4.5 and 4.7 export with the addon enabled; plugin found (`Engine.has_singleton("Haptics")`); `VIBRATE` merged |
| iOS CoreHaptics | iOS 12 device launches (weak link); iOS 13+ `play_ahap`, body `rumble_steps` timing; background / foreground restarts the engine |
| HapticsTriggers, Windows | Xbox Series over USB and Bluetooth: triggers, triggers + motors together, Godot input unaffected (no RawInput loss), two identical pads map to the right devices |
| HapticsTriggers, macOS | Same, plus the duplicate Objective-C class warning stays harmless |
| CI | First tagged build of the v2 zip, the iOS lib with CoreHaptics, the extension on `windows-latest` / `macos-latest` |
| DualSense adaptive triggers | USB and Bluetooth, Windows and macOS: resistance / weapon / vibration felt, main rumble still plays and does not clear them, off / stop / focus loss release them, lightbar and player lights after the first effect |
| Engine patch | Xbox Series with the patched editor (`docs/engine-pr`): triggers alone, with the main motors, focus loss |

Tooling: the example project's **Checklist** tab runs these checks and saves a Markdown report (keep them in
[hardware-results](hardware-results)); the **Tuner** tab edits `_PAD_PATTERNS` live and exports the result. Hardware
on hand: Xbox pad on Windows, Android and iOS phones; no DualSense yet.

## 8. Not haptics, for reference

Pad gyro, accelerometer, LED and touchpad are input features already in the engine (Godot 4.7: `Input.has_joy_motion_sensors`,
`set_joy_motion_sensors_enabled`, `get_joy_gyroscope`, `get_joy_accelerometer`, `get_joy_gravity`, manual calibration,
`set_joy_light`; 4.8 adds automatic calibration and the touchpad API). Windows, macOS, Linux and iOS; not Android.
Nothing to add to this plugin. If a shared "pad features" helper is wanted later, it can reuse the last-pad tracking
from section 3.

## 9. Order

1. ~~Section 2 fixes (WARNING waveform, CI / build.env versions).~~ Done.
2. ~~Section 3 desktop backend + low-level API, README "Desktop" section, the example project gets a pad test screen.~~
   Done.
3. Section 7 hardware pass, pattern tuning. **Next**: tooling is in place (Checklist / Tuner tabs), start with the
   Xbox pad on Windows and the phones, then paste the tuned `_PAD_PATTERNS`.
4. ~~Section 5 Android v2 migration.~~ Done.
5. Section 6: CoreHaptics, trigger rumble and DualSense adaptive triggers done; the engine patch builds. Submit it
   after the Xbox pass (mind Godot's AI disclosure rule, see `docs/engine-pr`). DualSense needs a pad to verify.

## Sources

- [Godot docs: Controllers, gamepads, and joysticks](https://docs.godotengine.org/en/latest/tutorials/inputs/controllers_gamepads_joysticks.html) (SDL3 since 4.5, `start_joy_vibration`)
- [Godot docs 4.7: Controller features](https://docs.godotengine.org/en/4.7/tutorials/inputs/controller_features.html), [4.8](https://docs.godotengine.org/en/4.8/tutorials/inputs/controller_features.html)
- [Godot docs 4.4: Android plugins](https://docs.godotengine.org/en/4.4/tutorials/platform/android/android_plugin.html) (v1 deprecated, v2 migration)
- [SDL3: SDL_RumbleGamepad](https://wiki.libsdl.org/SDL3/SDL_RumbleGamepad), [SDL_RumbleJoystickTriggers](https://dyn.manpages.debian.org/unstable/libsdl3-doc/SDL_RumbleJoystickTriggers.3.en.html)
