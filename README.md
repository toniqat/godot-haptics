<h1 align="center">
  <br>
  <img src="./icon.png" alt="Godot Native Haptics" width=512>
  <br>
  Godot Native Haptics
  <br>
</h1>

<h4 align="center">Godot plugin for native haptics on iOS and Android. Godot 3 &amp; 4.</h4>

> **Fork of [kyoz/godot-haptics](https://github.com/kyoz/godot-haptics)** (MIT © Kyoz).
> Upstream exposes three effects — `light` / `medium` / `heavy`, all
> `UIImpactFeedbackGenerator` on iOS. This fork adds the rest of the platform
> feedback surface: **selection ticks, success / warning / error notifications,
> the soft and rigid impact styles, variable intensity, and `prepare()`** — plus
> a GDScript wrapper with a high-level `play(Kind)` API, an `enabled` toggle and
> a `Input.vibrate_handheld` fallback.

<p align="center">
  <a href="#about">About</a> •
  <a href="#installation">Installation</a> •
  <a href="#usage">Usage</a> •
  <a href="#api">API</a> •
  <a href="#platform-notes">Platform notes</a> •
  <a href="#contribute">Contribute</a>
</p>

# About

Godot's built-in `Input.vibrate_handheld()` produces one undifferentiated buzz.
What a mobile UI actually wants is the platform's own feedback vocabulary — the
crisp tick when a value changes under your finger, the double-tap that means
"that worked", the hard knock of a heavy impact. On iOS those come from
`UIFeedbackGenerator`; on Android from tuned `VibrationEffect` waveforms.
This plugin exposes both behind one API.

**iOS is UIKit-only by design.** Everything here lives in UIKit, which the app
already links, so the plugin adds no framework dependency and cannot fail to
load on an older iOS. Custom AHAP waveforms would require
`CoreHaptics.framework` to be weak-linked through the `.gdip`; that is
deliberately out of scope for now.

# Installation

## iOS

Download the iOS plugin from the releases page (match your Godot version) and
extract it to `your_project/ios/plugins`, then enable `Haptics` in the iOS
export preset.

## Android

Download the Android plugin (match your Godot version), extract it to
`your_project/android/plugins`, enable `Haptics` in the Android export preset,
and enable the `Vibrate` permission.

*Note:* Android requires [gradle build](https://docs.godotengine.org/en/stable/tutorials/export/android_gradle_build.html) to use plugins.

## Autoload

Copy the [autoload script](./autoload) for your Godot version into your project
and register it as an autoload named `Haptics`. It self-initialises in `_ready()`;
`init()` remains available and idempotent if you prefer to control when plugins
come up.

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

Warm the engine a beat before you expect feedback — the first haptic of a
session is otherwise noticeably late:

```gdscript
Haptics.prepare()
```

Let the player turn it off:

```gdscript
Haptics.enabled = false
```

Every call is a silent no-op on desktop, so you never need to guard.

For more detail, see [examples](./example/).

# API

## High level

```gdscript
enum Kind { SELECT, LIGHT, MEDIUM, HEAVY, SOFT, RIGID, SUCCESS, WARNING, ERROR }

void play(kind: int)      # the call game code should use
var  enabled: bool        # player-facing toggle (persist it yourself)
```

## Low level

```gdscript
# impact — UIImpactFeedbackGenerator / tuned waveforms
void light()                                  # small, light elements colliding
void medium()                                 # moderately sized elements
void heavy()                                  # large, heavy elements
void soft()                                   # soft and diffuse    (iOS 13+)
void rigid()                                  # hard and crisp      (iOS 13+)
void impact(style: int, intensity: float)     # intensity 0..1      (iOS 13+ / Android 8+)

# selection — UISelectionFeedbackGenerator / EFFECT_TICK
void selection()

# notification — UINotificationFeedbackGenerator / tuned waveforms
void notify_success()
void notify_warning()
void notify_error()

# capability
bool is_supported()            # device can produce haptics
bool has_plugin()              # native plugin is loaded at all
void prepare()                 # warm the Taptic Engine (no-op on Android)
```

Style constants (`STYLE_LIGHT` … `STYLE_RIGID`) are plain ints shared by both
platforms, so one number selects a `UIImpactFeedbackStyle` on iOS and a
waveform on Android.

# Platform notes

**iOS.** `soft`, `rigid` and `impact()` intensity need iOS 13; on older
versions they degrade to the nearest fixed-strength style rather than going
silent. Generators are cached and pre-warmed, which is what makes `prepare()`
meaningful — allocating a fresh generator per call (as upstream did) throws
away the warm-up every time. All calls are marshalled to the main thread.
`is_supported()` is a heuristic: UIKit exposes no public "does this device have
a Taptic Engine" query, and the accurate one (`CHHapticEngine`) would drag in
CoreHaptics. Calls on hardware without a Taptic Engine are silent no-ops, so
use `is_supported()` to decide whether to *offer* a haptics setting, not to
gate calls.

**Android.** Amplitude control needs API 26; `selection()` uses the platform's
own `EFFECT_TICK` on API 29+ and a hand-rolled waveform below that. Impact and
notification waveforms are adapted from
[Capacitor's haptics plugin](https://github.com/ionic-team/capacitor-plugins).
`prepare()` is a no-op — nothing to warm.

**Fallback.** With the autoload installed but the native plugin missing, calls
fall back to `Input.vibrate_handheld()` and warn once. That exists so a
misconfigured build still feels like something, not so it can pass for the real
thing.

# Contribute

Build and release are automated — see [DEVELOP.md](./DEVELOP.md).
Push a tag and CI builds both platforms on their own runners.

# License

MIT © [Kyoz](mailto:banminkyoz@gmail.com) — original work.
Fork modifications under the same license.
