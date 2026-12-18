extends Node

## Haptic feedback for iOS, Android and gamepads on every platform.
##
## Two layers, use whichever fits:
##
##   Haptics.play(Haptics.Kind.SELECT)   # high level: one call, any platform
##   Haptics.selection()                 # low level: maps 1:1 to the native API
##
## The high-level layer is the one to reach for in game code: it absorbs the
## `enabled` toggle, the device routing and the no-plugin fallback, so call
## sites never branch. Drop to the low-level layer when you want an iOS style
## that has no cross-platform meaning (soft / rigid), a custom intensity, or raw
## motor control for gameplay (rumble / rumble_steps).
##
## Routing follows the last input device. A joypad event last sends feedback to
## that pad (also on a phone with a pad connected); a touch, key or mouse event
## last sends it to the phone body on iOS / Android and nowhere on desktop.
## Until the first input arrives, desktop uses the first connected pad.
##
## Desktop pad rumble needs Godot 4.5+ (SDL3 joypads). On older 4.x it works
## only where the engine's own joypad driver supports rumble. Trigger rumble
## (Xbox impulse triggers) needs the optional HapticsTriggers GDExtension, or an
## engine with Input.start_joy_trigger_vibration; DualSense adaptive triggers
## and HD haptics need the extension. Calls with nowhere to go are silent
## no-ops, so you never need to guard.

# Mirrors HapticsImpactStyle in ios/plugin/haptics/haptics.h and
# HapticsImpactType.fromStyle on Android. Same int, either platform.
const STYLE_LIGHT := 0
const STYLE_MEDIUM := 1
const STYLE_HEAVY := 2
const STYLE_SOFT := 3
const STYLE_RIGID := 4

## What happened, rather than how hard to buzz. Prefer this over the styles.
enum Kind {
	SELECT,   ## a value changed under the finger: tab, filter, snapped tile
	LIGHT,    ## a small confirmed action: button, toggle, card picked up
	MEDIUM,   ## a committed action: confirm, drop, lock in
	HEAVY,    ## a heavy world event: kill, structure destroyed, impact
	SOFT,     ## a soft, diffuse landing (iOS 13+; approximated elsewhere)
	RIGID,    ## a hard, crisp stop (iOS 13+; approximated elsewhere)
	SUCCESS,  ## an outcome resolved in the player's favour
	WARNING,  ## an outcome that needs attention
	ERROR,    ## a rejected action or a loss
}

## Where feedback goes right now. See route().
enum Route { NONE, PAD, BODY }

## Which DualSense trigger an adaptive trigger effect goes to.
enum Trigger { LEFT = 1, RIGHT = 2, BOTH = 3 }

## Turn this off from a settings screen and persist it yourself. The OS-level
## haptics switch is not readable from Godot, so this is the only toggle the
## player has inside the game. Turning it off stops what is playing and
## releases adaptive triggers.
var enabled: bool = true:
	set(value):
		enabled = value
		if not value and is_inside_tree():
			stop()

## Multiplies both pad motors, 0..1. Persist it yourself. The phone body is not
## affected: its strength is the platform's own.
var pad_intensity: float = 1.0:
	set(value):
		pad_intensity = clampf(value, 0.0, 1.0)

## Rumble every connected pad instead of only the last one used. For local
## multiplayer menus where any player may be holding the active pad.
var rumble_all_pads: bool = false

## Experimental. On a DualSense connected over USB, play pad patterns on its HD
## actuators (through the pad's audio device, HapticsTriggers extension) instead
## of the rumble emulation. Off by default: the first use opens an audio device.
var pad_hd_haptics: bool = false:
	set(value):
		pad_hd_haptics = value
		_hd_pads.clear()

# Pad steps are [weak 0..1, strong 0..1, ms] or, with the trigger motors,
# [weak, strong, ms, left_trigger, right_trigger]; a bare number is a rest of
# that many ms. Untuned starting values (roadmap section 4), to be tuned on
# hardware (the example project's Tuner tab). set_pad_pattern() overrides them
# at run time.
const _PAD_PATTERNS := {
	Kind.SELECT: [[0.25, 0.0, 25]],
	Kind.LIGHT: [[0.4, 0.0, 40]],
	Kind.MEDIUM: [[0.5, 0.3, 60]],
	Kind.HEAVY: [[0.6, 0.9, 110]],
	Kind.SOFT: [[0.35, 0.15, 90]],
	Kind.RIGID: [[0.0, 0.8, 35]],
	Kind.SUCCESS: [[0.5, 0.2, 50], 70, [0.3, 0.0, 40]],
	Kind.WARNING: [[0.6, 0.3, 50], 60, [0.6, 0.3, 50], 60, [0.6, 0.3, 50]],
	Kind.ERROR: [[0.3, 0.3, 40], 50, [0.4, 1.0, 120]],
}

# duration_ms / amplitude for the Input.vibrate_handheld fallback used when the
# native plugin is missing. Crude by design: this exists so a build without the
# plugin still feels like something, not so it can pass for the real thing.
const _FALLBACK := {
	Kind.SELECT: [10, 0.20],
	Kind.LIGHT: [20, 0.35],
	Kind.MEDIUM: [35, 0.60],
	Kind.HEAVY: [55, 1.00],
	Kind.SOFT: [45, 0.30],
	Kind.RIGID: [15, 1.00],
	Kind.SUCCESS: [60, 0.70],
	Kind.WARNING: [80, 0.80],
	Kind.ERROR: [110, 1.00],
}

# Godot treats a vibration duration of 0 as infinite. Never send it, and cap a
# single pulse so a bad argument cannot leave a pad buzzing.
const _MIN_MS := 1
const _MAX_MS := 2000

# Stick and trigger travel needed before a motion event counts as "the player
# is using this pad". Drifting sticks sit well below it.
const _AXIS_DEADZONE := 0.3
# Mouse travel, in pixels per event, that counts as "the player moved the mouse".
# Keeps a bumped desk from pulling feedback away from the pad.
const _MOUSE_THRESHOLD := 4.0

# Sequencer target for the phone body. Pad device ids are 0 and up.
const _BODY := -1

# Body pulses shorter than this become one CoreHaptics tap (HapticTransient)
# instead of a sustained buzz: a continuous event this short reads as mush.
const _TRANSIENT_MS := 20

# DualSense trigger effect modes (the first byte of an 11-byte block).
const _DS5_OFF := 0x05
const _DS5_FEEDBACK := 0x21
const _DS5_WEAPON := 0x25
const _DS5_VIBRATION := 0x26

enum _Source { NONE, PAD, OTHER }

var _plugin: Object = null
var _mobile: bool = false
var _android: bool = false
# CoreHaptics custom patterns available (iOS 13+, Taptic Engine, plugin new
# enough to have them).
var _ahap: bool = false
# A native body pattern (AHAP or Android waveform) may still be playing, so
# stop() has something to cancel.
var _body_pattern: bool = false
# Trigger rumble. The engine drives it itself when it has
# Input.start_joy_trigger_vibration (docs/engine-pr); otherwise the
# HapticsTriggers GDExtension does, for the pads it can match.
var _engine_triggers: bool = false
var _ext: Object = null
# Kind -> steps, the live pad patterns. Starts as a copy of _PAD_PATTERNS.
var _pad_patterns: Dictionary = _PAD_PATTERNS.duplicate(true)
# device -> bool: every motor of this pad goes through the extension.
var _ext_pads := {}
# device -> bool: pad patterns go to this pad's HD actuators (pad_hd_haptics).
var _hd_pads := {}
var _warned: bool = false
var _focused: bool = true
var _source: int = _Source.NONE
var _pad: int = -1
# target -> {"steps": Array, "i": int, "left": float seconds}
var _sequences := {}


func _ready() -> void:
	# Pause menus want feedback too, and a running sequence must still reach
	# its end (or be stopped) when the tree pauses.
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	init()


func _exit_tree() -> void:
	stop()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			_focused = false
			stop()
		NOTIFICATION_APPLICATION_FOCUS_IN:
			_focused = true
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_PAUSED:
			# NOTIFICATION_PAUSED only arrives if a project overrides the
			# process mode set in _ready.
			stop()


## Idempotent. Called automatically; exposed for projects that add the autoload
## after startup or reload it.
func init() -> void:
	var os_name := OS.get_name()
	_mobile = os_name == "iOS" or os_name == "Android"
	_android = os_name == "Android"
	if _mobile and _plugin == null and Engine.has_singleton("Haptics"):
		_plugin = Engine.get_singleton("Haptics")
	_ahap = (os_name == "iOS" and _plugin != null
		and _plugin.has_method("has_core_haptics") and _plugin.has_core_haptics())
	_engine_triggers = Input.has_method("start_joy_trigger_vibration")
	# Not touched until a pad needs it, so a project that never rumbles never
	# starts the extension's SDL. Kept even when the engine drives trigger
	# rumble itself: DualSense adaptive triggers still need it.
	if not _mobile and _ext == null and Engine.has_singleton("HapticsTriggers"):
		_ext = Engine.get_singleton("HapticsTriggers")
	if _pad < 0:
		var pads := Input.get_connected_joypads()
		if not pads.is_empty():
			_pad = pads[0]


# --- capability ---------------------------------------------------------------

## True when something can produce feedback: the native plugin reports a
## vibrator, or a pad is connected. Godot cannot tell whether a pad has motors,
## so a connected pad counts. Use it to decide whether to *show* a haptics
## setting, not to guard calls: calls are already safe.
func is_supported() -> bool:
	if _plugin != null and _plugin.is_supported():
		return true
	for device in Input.get_connected_joypads():
		# Engines with Input.has_joy_vibration can tell a pad without motors.
		if not Input.has_method("has_joy_vibration") or Input.call("has_joy_vibration", device):
			return true
	return false


## True when the pad (default: the one feedback goes to) has motors in its
## triggers that this autoload can drive. See rumble_triggers().
func has_trigger_rumble(device: int = -1) -> bool:
	var target := _pad if device < 0 else device
	if target < 0:
		return false
	if _engine_triggers:
		return Input.call("has_joy_trigger_vibration", target)
	return _uses_ext(target)


## True when the pad (default: the one feedback goes to) is a DualSense whose
## adaptive triggers set_trigger_*() can drive. Needs the HapticsTriggers
## extension; the first call (or the first set_trigger_*()) switches on its
## DualSense support, so call it only in a game that uses adaptive triggers.
func has_adaptive_triggers(device: int = -1) -> bool:
	var target := _pad if device < 0 else device
	if target < 0 or not _enable_dualsense():
		return false
	return _ext.has_adaptive_triggers(target)


## True when the pad (default: the one feedback goes to) is a DualSense on USB
## whose HD actuators the HapticsTriggers extension can drive. Opens SDL's
## audio subsystem in the extension on first call. Experimental.
func has_hd_haptics(device: int = -1) -> bool:
	var target := _pad if device < 0 else device
	if target < 0 or _ext == null or not _ext.has_method("has_hd_haptics"):
		return false
	return _ext.has_hd_haptics(target)


## True when the native plugin is loaded at all, whatever the hardware reports.
func has_plugin() -> bool:
	return _plugin != null


## True when play_ahap() can play: iOS 13+ on hardware with a Taptic Engine.
func has_core_haptics() -> bool:
	return _ahap


## Device id of the pad feedback goes to, or -1 when none is connected.
func get_pad() -> int:
	return _pad


## Where the next play() / rumble() would go. A Route value.
func route() -> int:
	var pad_active := _source == _Source.PAD or (_source == _Source.NONE and not _mobile)
	if pad_active and _pad >= 0:
		return Route.PAD
	if _mobile:
		return Route.BODY
	return Route.NONE


## Warms the Taptic Engine so the next feedback lands without latency. Worth
## calling a beat ahead (on screen open or on finger-down) because the first
## haptic of a session is otherwise noticeably late. No-op on Android and pads.
func prepare() -> void:
	if _plugin != null:
		_plugin.prepare()


# --- high level ---------------------------------------------------------------

## The call game code should use.
func play(kind: int) -> void:
	if not enabled:
		return
	match route():
		Route.PAD:
			_pad_play(_pad_patterns.get(kind, _pad_patterns[Kind.MEDIUM]), 1.0)
		Route.BODY:
			_body_play(kind)


# --- low level ----------------------------------------------------------------

## intensity is 0..1. Values below 1.0 need iOS 13+ / Android 8+; older
## versions fall back to the nearest fixed-strength effect. On a pad it scales
## the style's pattern.
func impact(style: int, intensity: float = 1.0) -> void:
	if not enabled:
		return
	match route():
		Route.PAD:
			_pad_play(_pad_patterns[_kind_for_style(style)], intensity)
		Route.BODY:
			if _plugin == null:
				_fallback(_kind_for_style(style))
			else:
				_plugin.impact(style, intensity)


func light() -> void:
	play(Kind.LIGHT)


func medium() -> void:
	play(Kind.MEDIUM)


func heavy() -> void:
	play(Kind.HEAVY)


func soft() -> void:
	play(Kind.SOFT)


func rigid() -> void:
	play(Kind.RIGID)


func selection() -> void:
	play(Kind.SELECT)


func notify_success() -> void:
	play(Kind.SUCCESS)


func notify_warning() -> void:
	play(Kind.WARNING)


func notify_error() -> void:
	play(Kind.ERROR)


## One pulse: weak (high-frequency) and strong (low-frequency) motor 0..1, for
## ms milliseconds (1..2000). Routed like play(). On a phone it becomes one
## impact, its style picked from the dominant motor and the length.
func rumble(weak: float, strong: float, ms: int) -> void:
	rumble_steps([[weak, strong, ms]])


## The motors in the triggers (Xbox One / Series impulse triggers), 0..1 each,
## for ms milliseconds. Routed like play(); a no-op where there are none (see
## has_trigger_rumble()). Replaces whatever is playing on the pad, main motors
## included: combine both in one rumble_steps() step instead.
func rumble_triggers(left: float, right: float, ms: int) -> void:
	if route() == Route.PAD:
		rumble_steps([[0.0, 0.0, ms, left, right]])


## A custom sequence: each step is [weak, strong, ms] or
## [weak, strong, ms, left_trigger, right_trigger], and a bare number (or a step
## with every motor at 0) is a rest of that many ms. Trigger values are ignored
## where there are no trigger motors. Replaces whatever is playing on the same
## target.
##
##   Haptics.rumble_steps([[0.3, 0.3, 40], 50, [0.4, 1.0, 120]])
##   Haptics.rumble_steps([[0.0, 0.2, 80, 0.0, 1.0]])   # right trigger kick
func rumble_steps(steps: Array) -> void:
	if not enabled:
		return
	match route():
		Route.PAD:
			_pad_play(steps, 1.0)
		Route.BODY:
			_body_steps(_normalise(steps, 1.0))


## Plays a Core Haptics pattern on the phone body (iOS 13+). pattern is an
## AHAP Dictionary, AHAP JSON text, or a res:// / user:// path to an .ahap
## file (add "*.ahap" to the export preset's non-resource filter). Returns
## false, doing nothing, when the feedback would not go to the phone body or
## CoreHaptics is unavailable; fall back to play() or rumble_steps() then.
## Replaces the pattern playing now.
func play_ahap(pattern: Variant) -> bool:
	if not enabled or not _ahap or route() != Route.BODY:
		return false
	var json := ""
	if pattern is Dictionary:
		json = JSON.stringify(pattern)
	elif pattern is String and (pattern.begins_with("res://") or pattern.begins_with("user://")):
		json = FileAccess.get_file_as_string(pattern)
		if json.is_empty():
			push_warning("[Haptics] Could not read AHAP file %s (%s)" % [pattern, error_string(FileAccess.get_open_error())])
			return false
	elif pattern is String:
		json = pattern
	else:
		push_warning("[Haptics] play_ahap expects a Dictionary, JSON text or a file path.")
		return false
	return _play_native_body(func(): return _plugin.play_ahap(json))


# --- DualSense adaptive triggers ---------------------------------------------
#
# Positions and strengths are 0..1 over the trigger's travel; the controller
# has 10 zones and 8 strength steps, so values snap to those. An effect stays
# until replaced or released: stop(), focus loss, pause, exit and
# `enabled = false` release every trigger set here (re-apply the effect after
# focus returns). Routed like play() (pad
# only); a no-op on anything but a DualSense with the extension loaded.

## Resistance from `start` to the end of travel, `strength` 0..1 (0 releases).
## A bow string, a stiff switch, a brake.
func set_trigger_resistance(side: int, start: float, strength: float) -> void:
	_trigger_effect(side, _ds5_feedback(start, strength))


## A section of resistance that gives way, like a gun's trigger break: it
## pushes back from `start` to `end` (0..1, at least one zone apart), then snaps.
func set_trigger_weapon(side: int, start: float, end: float, strength: float) -> void:
	_trigger_effect(side, _ds5_weapon(start, end, strength))


## The trigger buzzes from `start` to the end of travel: `amplitude` 0..1,
## `frequency` in Hz (1..255). An engine, a machine gun.
func set_trigger_vibration(side: int, start: float, amplitude: float, frequency: int) -> void:
	_trigger_effect(side, _ds5_vibration(start, amplitude, frequency))


## Releases the trigger(s): no resistance, no vibration.
func set_trigger_off(side: int = Trigger.BOTH) -> void:
	_trigger_effect(side, _ds5_off())


## An 11-byte DualSense trigger effect block, mode byte first, for effects the
## helpers above do not cover.
func set_trigger_effect_raw(side: int, block: PackedByteArray) -> void:
	if block.size() != 11:
		push_warning("[Haptics] A DualSense trigger effect is 11 bytes.")
		return
	_trigger_effect(side, block)


# --- DualSense HD haptics -------------------------------------------------------

## Plays a 16-bit or 8-bit PCM AudioStreamWAV on the DualSense's HD actuators:
## left channel to the left actuator, right to the right (mono goes to both).
## Haptic signals sit roughly between 40 and 300 Hz. Routed like play() (pad
## only); returns false, doing nothing, without a DualSense on USB and the
## extension. Replaces what the actuators play. Experimental.
func play_hd_haptics(stream: AudioStreamWAV, device: int = -1) -> bool:
	var target := _pad if device < 0 else device
	if not enabled or not _focused or route() != Route.PAD or not has_hd_haptics(target):
		return false
	var channels := _wav_to_floats(stream)
	if channels.is_empty():
		return false
	_sequences.erase(target)
	return _ext.hd_play(target, channels[0], channels[1], stream.mix_rate)


# --- pattern tuning ------------------------------------------------------------

## The pad steps play(kind) uses now, as a copy; with built_in, the shipped
## ones whatever set_pad_pattern() did.
func get_pad_pattern(kind: int, built_in: bool = false) -> Array:
	var patterns := _PAD_PATTERNS if built_in else _pad_patterns
	return patterns.get(kind, patterns[Kind.MEDIUM]).duplicate(true)


## Replaces the pad steps of one Kind (same step format as rumble_steps()).
## For tuning, or for a game that wants its own feel. Not persisted.
func set_pad_pattern(kind: int, steps: Array) -> void:
	if not _PAD_PATTERNS.has(kind):
		push_warning("[Haptics] Unknown Kind %s." % kind)
		return
	if _normalise(steps, 1.0).is_empty():
		push_warning("[Haptics] Ignoring an empty pattern for Kind %s." % kind)
		return
	_pad_patterns[kind] = steps.duplicate(true)


## Back to the built-in pad patterns: one Kind, or all with the default -1.
func reset_pad_patterns(kind: int = -1) -> void:
	if kind < 0:
		_pad_patterns = _PAD_PATTERNS.duplicate(true)
	elif _PAD_PATTERNS.has(kind):
		_pad_patterns[kind] = _PAD_PATTERNS[kind].duplicate(true)


## Stops every pad and drops every running sequence, and releases adaptive
## triggers. Called on focus loss, pause and exit; call it yourself on a scene
## change mid-rumble.
func stop() -> void:
	_sequences.clear()
	set_process(false)
	if _body_pattern and _plugin != null:
		_plugin.stop_patterns()
	_body_pattern = false
	if _ext != null:
		# Also releases every DualSense trigger the extension set.
		_ext.stop_all()
	for device in Input.get_connected_joypads():
		if _engine_triggers:
			Input.call("stop_joy_trigger_vibration", device)
	for device in Input.get_connected_joypads():
		Input.stop_joy_vibration(device)


# --- input tracking -----------------------------------------------------------

func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		if event.pressed:
			_use_pad(event.device)
	elif event is InputEventJoypadMotion:
		if absf(event.axis_value) >= _AXIS_DEADZONE:
			_use_pad(event.device)
	elif event is InputEventKey:
		if event.pressed and not event.echo:
			_source = _Source.OTHER
	elif event is InputEventMouseButton or event is InputEventScreenTouch:
		if event.pressed:
			_source = _Source.OTHER
	elif event is InputEventScreenDrag:
		_source = _Source.OTHER
	elif event is InputEventMouseMotion:
		if event.relative.length() >= _MOUSE_THRESHOLD:
			_source = _Source.OTHER


func _use_pad(device: int) -> void:
	_source = _Source.PAD
	_pad = device


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	_ext_pads.erase(device)
	_hd_pads.erase(device)
	if connected:
		if _pad < 0:
			_pad = device
		return
	_sequences.erase(device)
	Input.stop_joy_vibration(device)
	if _pad == device:
		_pad = -1
		for other in Input.get_connected_joypads():
			if other != device:
				_pad = other
				break


# --- sequencer ----------------------------------------------------------------

func _pad_play(steps: Array, scale: float) -> void:
	if not _focused:
		return
	var normalised := _normalise(steps, scale)
	if rumble_all_pads:
		for device in Input.get_connected_joypads():
			_start_sequence(device, normalised)
	elif _pad >= 0:
		_start_sequence(_pad, normalised)


# Turns the public step format into [weak, strong, ms, left, right], clamped
# and scaled. Malformed steps are skipped with a warning rather than raising.
func _normalise(steps: Array, scale: float) -> Array:
	var out := []
	var s := clampf(scale, 0.0, 1.0)
	for step in steps:
		if step is int or step is float:
			out.append([0.0, 0.0, clampi(int(step), _MIN_MS, _MAX_MS), 0.0, 0.0])
		elif step is Array and (step.size() == 3 or step.size() == 5):
			var triggers: bool = step.size() == 5
			out.append([
				clampf(float(step[0]), 0.0, 1.0) * s,
				clampf(float(step[1]), 0.0, 1.0) * s,
				clampi(int(step[2]), _MIN_MS, _MAX_MS),
				clampf(float(step[3]), 0.0, 1.0) * s if triggers else 0.0,
				clampf(float(step[4]), 0.0, 1.0) * s if triggers else 0.0,
			])
		else:
			push_warning("[Haptics] Skipping malformed step %s: expected [weak, strong, ms], [weak, strong, ms, left, right] or a rest in ms." % [step])
	return out


# One running sequence per target; a new one replaces the old. Driven by
# _process rather than timers so that replacing it is a dictionary write.
func _start_sequence(target: int, steps: Array) -> void:
	if steps.is_empty():
		return
	_sequences[target] = {"steps": steps, "i": 0, "left": steps[0][2] / 1000.0}
	_apply_step(target, steps[0])
	set_process(true)


func _process(delta: float) -> void:
	if _ext != null:
		_ext.update()
	for target in _sequences.keys():
		var seq: Dictionary = _sequences[target]
		var steps: Array = seq["steps"]
		seq["left"] -= delta
		var advanced := false
		while seq["left"] <= 0.0 and seq["i"] < steps.size():
			seq["i"] += 1
			if seq["i"] < steps.size():
				seq["left"] += steps[seq["i"]][2] / 1000.0
				advanced = true
		if seq["i"] >= steps.size():
			# The last pulse carries its own duration, so nothing to stop,
			# except on the extension, whose SDL ends effects only when
			# updated, which stops with this sequence.
			_sequences.erase(target)
			if target != _BODY and _uses_ext(target):
				_ext.stop(target)
		elif advanced:
			_apply_step(target, steps[seq["i"]])
	if _sequences.is_empty():
		set_process(false)


func _apply_step(target: int, step: Array) -> void:
	var weak: float = step[0]
	var strong: float = step[1]
	var ms: int = step[2]
	if target == _BODY:
		if weak > 0.0 or strong > 0.0:
			_body_pulse(weak, strong, ms)
		return
	weak *= pad_intensity
	strong *= pad_intensity
	var left: float = step[3] * pad_intensity
	var right: float = step[4] * pad_intensity
	if _uses_hd(target):
		# A rest is a tone at zero, which stops the actuators.
		_ext.hd_rumble(target, weak, strong, ms)
		return
	if _uses_ext(target):
		if weak <= 0.0 and strong <= 0.0 and left <= 0.0 and right <= 0.0:
			_ext.stop(target)
		else:
			_ext.rumble(target, weak, strong, left, right, ms)
		return
	if weak <= 0.0 and strong <= 0.0:
		Input.stop_joy_vibration(target)
	else:
		Input.start_joy_vibration(target, weak, strong, ms / 1000.0)
	if _engine_triggers and Input.call("has_joy_trigger_vibration", target):
		if left <= 0.0 and right <= 0.0:
			Input.call("stop_joy_trigger_vibration", target)
		else:
			Input.call("start_joy_trigger_vibration", target, left, right, ms / 1000.0)


# True when this pad's motors go through the HapticsTriggers extension: it has
# trigger motors there and the engine cannot drive them. Cached per pad until
# it reconnects.
func _uses_ext(device: int) -> bool:
	if _ext == null or _engine_triggers or device < 0:
		return false
	if not _ext_pads.has(device):
		_ext_pads[device] = _ext.is_available() and _ext.has_trigger_rumble(device)
	return _ext_pads[device]


# True when pad_hd_haptics is on and this pad has HD actuators. Cached per pad
# until it reconnects or the setting changes.
func _uses_hd(device: int) -> bool:
	if not pad_hd_haptics or device < 0:
		return false
	if not _hd_pads.has(device):
		_hd_pads[device] = has_hd_haptics(device)
	return _hd_pads[device]


# [left, right] PackedFloat32Arrays from 8 / 16-bit PCM, or [] for compressed
# formats.
static func _wav_to_floats(stream: AudioStreamWAV) -> Array:
	if stream == null:
		return []
	var data := stream.data
	var stereo := stream.stereo
	var left := PackedFloat32Array()
	var right := PackedFloat32Array()
	match stream.format:
		AudioStreamWAV.FORMAT_16_BITS:
			var frames := data.size() / (4 if stereo else 2)
			left.resize(frames)
			right.resize(frames)
			for i in frames:
				if stereo:
					left[i] = data.decode_s16(i * 4) / 32768.0
					right[i] = data.decode_s16(i * 4 + 2) / 32768.0
				else:
					left[i] = data.decode_s16(i * 2) / 32768.0
					right[i] = left[i]
		AudioStreamWAV.FORMAT_8_BITS:
			var frames := data.size() / (2 if stereo else 1)
			left.resize(frames)
			right.resize(frames)
			for i in frames:
				if stereo:
					left[i] = data.decode_s8(i * 2) / 128.0
					right[i] = data.decode_s8(i * 2 + 1) / 128.0
				else:
					left[i] = data.decode_s8(i) / 128.0
					right[i] = left[i]
		_:
			push_warning("[Haptics] HD haptics need an uncompressed (8 or 16-bit PCM) AudioStreamWAV: set the import compression to Disabled.")
			return []
	return [left, right]


# --- DualSense ------------------------------------------------------------------

# Switches on the extension's DualSense support. An extension older than the
# autoload lacks it: false.
func _enable_dualsense() -> bool:
	if _ext == null or not _ext.has_method("set_dualsense_enabled"):
		return false
	if not _ext.is_dualsense_enabled():
		_ext.set_dualsense_enabled(true)
	return true


func _trigger_effect(side: int, block: PackedByteArray) -> void:
	if not enabled or not _focused or route() != Route.PAD or not _enable_dualsense():
		return
	var left := block if side & Trigger.LEFT else PackedByteArray()
	var right := block if side & Trigger.RIGHT else PackedByteArray()
	var devices: Array = Input.get_connected_joypads() if rumble_all_pads else [_pad]
	for device in devices:
		_ext.set_trigger_effect(device, left, right)


# Effect blocks, as the DualSense firmware takes them (layout as reverse
# engineered by the community, e.g. Nielk1's TriggerEffectGenerator).
static func _ds5_off() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(11)
	b[0] = _DS5_OFF
	return b


# 0..1 of travel -> zone 0..9.
static func _ds5_zone(position: float) -> int:
	return clampi(roundi(clampf(position, 0.0, 1.0) * 9.0), 0, 9)


# 0..1 -> 0..8, 0 meaning off.
static func _ds5_level(value: float) -> int:
	return clampi(roundi(clampf(value, 0.0, 1.0) * 8.0), 0, 8)


# Mode byte, the 10-bit active-zone mask, then a 3-bit value per active zone.
static func _ds5_zoned(mode: int, start_zone: int, level: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(11)
	var active := 0
	var values := 0
	for zone in range(start_zone, 10):
		active |= 1 << zone
		values |= ((level - 1) & 0x07) << (3 * zone)
	b[0] = mode
	b[1] = active & 0xFF
	b[2] = (active >> 8) & 0xFF
	for i in 4:
		b[3 + i] = (values >> (8 * i)) & 0xFF
	return b


static func _ds5_feedback(start: float, strength: float) -> PackedByteArray:
	var level := _ds5_level(strength)
	if level == 0:
		return _ds5_off()
	return _ds5_zoned(_DS5_FEEDBACK, _ds5_zone(start), level)


static func _ds5_weapon(start: float, end: float, strength: float) -> PackedByteArray:
	var level := _ds5_level(strength)
	if level == 0:
		return _ds5_off()
	# The firmware wants start in zones 2..7 and end after it, up to 8.
	var s := clampi(_ds5_zone(start), 2, 7)
	var e := clampi(_ds5_zone(end), s + 1, 8)
	var zones := (1 << s) | (1 << e)
	var b := PackedByteArray()
	b.resize(11)
	b[0] = _DS5_WEAPON
	b[1] = zones & 0xFF
	b[2] = (zones >> 8) & 0xFF
	b[3] = level - 1
	return b


static func _ds5_vibration(start: float, amplitude: float, frequency: int) -> PackedByteArray:
	var level := _ds5_level(amplitude)
	if level == 0 or frequency <= 0:
		return _ds5_off()
	var b := _ds5_zoned(_DS5_VIBRATION, _ds5_zone(start), level)
	b[9] = clampi(frequency, 1, 255)
	return b


# --- phone body ---------------------------------------------------------------

# A whole sequence on the phone body. A native pattern keeps the timing exact
# (CoreHaptics on iOS 13+, one vibrator waveform on Android); otherwise the
# frame-driven sequencer approximates each pulse with an impact.
func _body_steps(steps: Array) -> void:
	if steps.is_empty():
		return
	if _plugin != null and _focused:
		if _ahap:
			var json := JSON.stringify(_steps_to_ahap(steps))
			if _play_native_body(func(): return _plugin.play_ahap(json)):
				return
		elif _android:
			var timings := PackedInt32Array()
			var amplitudes := PackedInt32Array()
			for step in steps:
				var level: float = maxf(step[0], step[1])
				timings.append(step[2])
				amplitudes.append(0 if level <= 0.0 else clampi(roundi(level * 255.0), 1, 255))
			if _play_native_body(func(): return _plugin.waveform(timings, amplitudes)):
				return
	_start_sequence(_BODY, steps)


# Runs a native pattern call. The frame-driven body sequence it replaces is
# dropped. A plugin older than the autoload lacks the method and returns
# null, which counts as failure.
func _play_native_body(native: Callable) -> bool:
	var ok: Variant = native.call()
	if ok == true:
		_sequences.erase(_BODY)
		_body_pattern = true
		return true
	return false


# Steps to an AHAP document. A pad's weak motor is the high-frequency one, so
# weak-dominant pulses get high sharpness and strong-dominant ones low.
static func _steps_to_ahap(steps: Array) -> Dictionary:
	var events := []
	var t := 0.0
	for step in steps:
		var weak: float = step[0]
		var strong: float = step[1]
		var ms: int = step[2]
		var level := maxf(weak, strong)
		if level > 0.0:
			var event := {
				"Time": t,
				"EventParameters": [
					{"ParameterID": "HapticIntensity", "ParameterValue": level},
					{"ParameterID": "HapticSharpness", "ParameterValue": 0.5 + 0.5 * (weak - strong) / (weak + strong)},
				],
			}
			if ms < _TRANSIENT_MS:
				event["EventType"] = "HapticTransient"
			else:
				event["EventType"] = "HapticContinuous"
				event["EventDuration"] = ms / 1000.0
			events.append({"Event": event})
		t += ms / 1000.0
	return {"Version": 1.0, "Pattern": events}


func _body_play(kind: int) -> void:
	if _plugin == null:
		_fallback(kind)
		return
	match kind:
		Kind.SELECT: _plugin.selection()
		Kind.LIGHT: _plugin.light()
		Kind.MEDIUM: _plugin.medium()
		Kind.HEAVY: _plugin.heavy()
		Kind.SOFT: _plugin.soft()
		Kind.RIGID: _plugin.rigid()
		Kind.SUCCESS: _plugin.notify_success()
		Kind.WARNING: _plugin.notify_warning()
		Kind.ERROR: _plugin.notify_error()
		_: _plugin.medium()


# A phone has one actuator and fixed impact shapes, so a motor pair maps to the
# nearest style: strong-dominant is heavy or rigid, weak-dominant is soft or
# light, balanced is medium. Long pulses pick the fuller style of each pair.
func _body_pulse(weak: float, strong: float, ms: int) -> void:
	var intensity := maxf(weak, strong)
	if _plugin == null:
		_warn_missing_plugin()
		Input.vibrate_handheld(ms, intensity)
		return
	var style := STYLE_MEDIUM
	if strong - weak > 0.15:
		style = STYLE_HEAVY if ms >= 80 else STYLE_RIGID
	elif weak - strong > 0.15:
		style = STYLE_SOFT if ms >= 80 else STYLE_LIGHT
	_plugin.impact(style, intensity)


func _kind_for_style(style: int) -> int:
	match style:
		STYLE_LIGHT: return Kind.LIGHT
		STYLE_HEAVY: return Kind.HEAVY
		STYLE_SOFT: return Kind.SOFT
		STYLE_RIGID: return Kind.RIGID
		_: return Kind.MEDIUM


func _fallback(kind: int) -> void:
	_warn_missing_plugin()
	var f: Array = _FALLBACK.get(kind, _FALLBACK[Kind.MEDIUM])
	Input.vibrate_handheld(f[0], f[1])


func _warn_missing_plugin() -> void:
	if not _warned:
		_warned = true
		push_warning("[Haptics] Plugin not found, falling back to Input.vibrate_handheld(). Enable the Haptics plugin in the export preset.")
