extends Node

## Haptic feedback for iOS, Android and gamepads.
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
## Godot 3 variant of autoload/godot_4/Haptics.gd, kept in step with it. Pad
## rumble goes through Godot 3's own joypad drivers: XInput pads on Windows
## (Xbox; other pads through Steam Input or a wrapper), evdev force feedback on
## Linux, force feedback capable pads on macOS. No trigger rumble and no
## DualSense adaptive triggers (they need a GDExtension, Godot 4 only). The
## fallback has no amplitude: Godot 3's Input.vibrate_handheld takes none.
## Calls with nowhere to go are silent no-ops, so you never need to guard.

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

## The kind of vibration hardware in a pad, which picks the pattern table
## play() uses. See get_pad_actuator().
enum Actuator {
	ERM,     ## spinning motors: Xbox, DualShock 4, most third-party pads. The default
	LINEAR,  ## linear / voice-coil actuators: DualSense, Switch, Steam Deck
}

## Turn this off from a settings screen and persist it yourself. The OS-level
## haptics switch is not readable from Godot, so this is the only toggle the
## player has inside the game. Turning it off stops what is playing.
var enabled: bool = true setget set_enabled

## Multiplies both pad motors, 0..1. Persist it yourself. The phone body is not
## affected: its strength is the platform's own.
var pad_intensity: float = 1.0 setget set_pad_intensity

## Rumble every connected pad instead of only the last one used. For local
## multiplayer menus where any player may be holding the active pad.
var rumble_all_pads: bool = false

## Forces one pattern table for every pad: an Actuator value, or -1 to detect
## it per pad. For a pad the detection gets wrong: a third-party pad in Switch
## mode has spinning motors but reports as a Switch Pro Controller.
var pad_actuator: int = -1

# Pad steps are [weak 0..1, strong 0..1, ms]; a bare number is a rest of that
# many ms. Same values as the Godot 4 autoload: tune them there (the Godot 4
# example's Tuner tab) and copy them here. set_pad_pattern() overrides them at
# run time.
# These are the Actuator.ERM patterns, the default for any pad.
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

# The same Kinds for Actuator.LINEAR pads. Linear and voice-coil actuators
# start and stop within a few ms and have no spin-up, so pulses are shorter
# and a little stronger than the spinning-motor ones; they play through the
# pad's own two-channel rumble emulation, like every pattern here. Untuned:
# no such pad on hand (experimental).
const _PAD_PATTERNS_LINEAR := {
	Kind.SELECT: [[0.5, 0.0, 12]],
	Kind.LIGHT: [[0.6, 0.0, 20]],
	Kind.MEDIUM: [[0.6, 0.5, 35]],
	Kind.HEAVY: [[0.7, 1.0, 80]],
	Kind.SOFT: [[0.0, 0.5, 70]],
	Kind.RIGID: [[1.0, 0.0, 15]],
	Kind.SUCCESS: [[0.6, 0.3, 30], 60, [0.5, 0.0, 25]],
	Kind.WARNING: [[0.7, 0.4, 35], 60, [0.7, 0.4, 35], 60, [0.7, 0.4, 35]],
	Kind.ERROR: [[0.4, 0.4, 30], 50, [0.5, 1.0, 90]],
}

# USB ids behind get_pad_actuator().
const _VENDOR_SONY := 0x054C
const _VENDOR_NINTENDO := 0x057E
const _VENDOR_VALVE := 0x28DE
# DualSense, DualSense Edge. Every other Sony pad (DualShock 3 / 4) is ERM.
const _LINEAR_SONY := [0x0CE6, 0x0DF2]
# Joy-Con (L), Joy-Con (R), Pro Controller, Charging Grip; Switch 2: Joy-Con 2
# (R), Joy-Con 2 (L), Pro Controller. Other Nintendo ids (GameCube adapter) are
# ERM.
const _LINEAR_NINTENDO := [0x2006, 0x2007, 0x2009, 0x200E, 0x2066, 0x2067, 0x2069]
# Steam's virtual pad: the real pad behind it is unknown, so ERM. Every other
# Valve pad (Steam Deck, Steam Controller) is linear.
const _VALVE_VIRTUAL := 0x11FF
# Lower-case name fragments, for platforms that hide the USB ids (iOS, Android).
const _LINEAR_NAMES := ["dualsense", "ps5 controller", "joy-con", "switch pro controller", "steam deck", "steam controller"]

# duration_ms / amplitude for the Input.vibrate_handheld fallback used when the
# native plugin is missing. Crude by design: this exists so a build without the
# plugin still feels like something, not so it can pass for the real thing.
# Godot 3 ignores the amplitude.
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
const _MOUSE_THRESHOLD := 4.0

# Sequencer target for the phone body. Pad device ids are 0 and up.
const _BODY := -1

# Body pulses shorter than this become one CoreHaptics tap (HapticTransient).
const _TRANSIENT_MS := 20

# MainLoop.NOTIFICATION_APP_PAUSED, spelled as a number so the script also
# parses on 3.x versions without the constant.
const _NOTIFICATION_APP_PAUSED := 1015

enum _Source { NONE, PAD, OTHER }

var _plugin: Object = null
var _mobile: bool = false
var _android: bool = false
var _ahap: bool = false
var _body_pattern: bool = false
# Actuator -> Kind -> steps, the live pad patterns. Start as copies of the
# built-in tables.
var _pad_patterns: Dictionary = {
	Actuator.ERM: _PAD_PATTERNS.duplicate(true),
	Actuator.LINEAR: _PAD_PATTERNS_LINEAR.duplicate(true),
}
# device -> Actuator, detected once per connection.
var _actuators: Dictionary = {}
var _warned: bool = false
var _focused: bool = true
var _source: int = _Source.NONE
var _pad: int = -1
# target -> {"steps": Array, "i": int, "left": float seconds}
var _sequences := {}


func _ready() -> void:
	# Pause menus want feedback too, and a running sequence must still reach
	# its end (or be stopped) when the tree pauses.
	pause_mode = Node.PAUSE_MODE_PROCESS
	set_process(false)
	var err: int = Input.connect("joy_connection_changed", self, "_on_joy_connection_changed")
	if err != OK and err != ERR_INVALID_PARAMETER:
		push_warning("[Haptics] Could not watch joypad connections (%s)." % err)
	init()


func _exit_tree() -> void:
	stop()


func _notification(what: int) -> void:
	match what:
		MainLoop.NOTIFICATION_WM_FOCUS_OUT:
			_focused = false
			stop()
		MainLoop.NOTIFICATION_WM_FOCUS_IN:
			_focused = true
		_NOTIFICATION_APP_PAUSED, NOTIFICATION_PAUSED:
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
	if _pad < 0:
		var pads := Input.get_connected_joypads()
		if not pads.empty():
			_pad = pads[0]


func set_enabled(value: bool) -> void:
	enabled = value
	if not value and is_inside_tree():
		stop()


func set_pad_intensity(value: float) -> void:
	pad_intensity = clamp(value, 0.0, 1.0)


# --- capability ---------------------------------------------------------------

## True when something can produce feedback: the native plugin reports a
## vibrator, or a pad is connected. Godot 3 cannot tell whether a pad has
## motors, so a connected pad counts. Use it to decide whether to *show* a
## haptics setting, not to guard calls: calls are already safe.
func is_supported() -> bool:
	if _plugin != null and _plugin.is_supported():
		return true
	return not Input.get_connected_joypads().empty()


## True when the plugin is loaded at all, whatever the hardware reports.
func has_plugin() -> bool:
	return _plugin != null


## True on iOS 13+ hardware with a Taptic Engine: play_ahap() can play.
func has_core_haptics() -> bool:
	return _ahap


## The Actuator type of the pad (default: the one feedback goes to), which
## decides the pattern table play() uses on it. Detected from the pad's USB
## ids, or its name where the platform hides them; pad_actuator overrides it.
## A pad behind Steam Input or another XInput wrapper reports as an Xbox pad
## (ERM), and so does a third-party pad in Switch mode report as LINEAR.
func get_pad_actuator(device: int = -1) -> int:
	if pad_actuator == Actuator.ERM or pad_actuator == Actuator.LINEAR:
		return pad_actuator
	var target: int = _pad if device < 0 else device
	if target < 0:
		return Actuator.ERM
	if not _actuators.has(target):
		_actuators[target] = _detect_actuator(target)
	return _actuators[target]


## Device id of the pad feedback goes to, or -1 when none is connected.
func get_pad() -> int:
	return _pad


## Where the next play() / rumble() would go. A Route value.
func route() -> int:
	var pad_active: bool = _source == _Source.PAD or (_source == _Source.NONE and not _mobile)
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
			_pad_play_kind(kind, 1.0)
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
			_pad_play_kind(_kind_for_style(style), intensity)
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


## A custom sequence: each step is [weak, strong, ms], and a bare number (or a
## step with both motors at 0) is a rest of that many ms. Replaces whatever is
## playing on the same target. Five-value steps (Godot 4 trigger motors) are
## accepted and their trigger values ignored.
##
##   Haptics.rumble_steps([[0.3, 0.3, 40], 50, [0.4, 1.0, 120]])
func rumble_steps(steps: Array) -> void:
	if not enabled:
		return
	match route():
		Route.PAD:
			_pad_play(steps, 1.0)
		Route.BODY:
			_body_steps(_normalise(steps, 1.0))


## Plays a Core Haptics pattern on the phone body (iOS 13+). pattern is an AHAP
## Dictionary, AHAP JSON text, or a res:// / user:// path to an .ahap file.
## Returns false, doing nothing, when the feedback would not go to the phone
## body or CoreHaptics is unavailable; fall back to play() then.
func play_ahap(pattern) -> bool:
	if not enabled or not _ahap or route() != Route.BODY:
		return false
	var json := ""
	if pattern is Dictionary:
		json = to_json(pattern)
	elif pattern is String and (pattern.begins_with("res://") or pattern.begins_with("user://")):
		var f := File.new()
		if f.open(pattern, File.READ) != OK:
			push_warning("[Haptics] Could not read AHAP file %s" % pattern)
			return false
		json = f.get_as_text()
		f.close()
	elif pattern is String:
		json = pattern
	else:
		push_warning("[Haptics] play_ahap expects a Dictionary, JSON text or a file path.")
		return false
	return _body_native_result(_plugin.play_ahap(json))


## Android only: segment i lasts timings[i] ms at amplitudes[i] (0..255,
## 0 = gap). Returns false when there is no plugin or no vibrator.
func waveform(timings: PoolIntArray, amplitudes: PoolIntArray) -> bool:
	if not enabled or _plugin == null or not _android:
		return false
	return _body_native_result(_plugin.waveform(timings, amplitudes))


## Cancels a pattern started by play_ahap() or waveform().
func stop_patterns() -> void:
	if _plugin != null:
		_plugin.stop_patterns()
	_body_pattern = false


# --- pattern tuning ------------------------------------------------------------

## The pad steps play(kind) uses now, as a copy; with built_in, the shipped
## ones whatever set_pad_pattern() did. actuator picks the pattern table (an
## Actuator value); the default -1 is the table of the pad feedback goes to.
func get_pad_pattern(kind: int, built_in: bool = false, actuator: int = -1) -> Array:
	var table: int = get_pad_actuator() if actuator < 0 else _tables(actuator)[0]
	var patterns: Dictionary = _built_in(table) if built_in else _pad_patterns[table]
	return patterns.get(kind, patterns[Kind.MEDIUM]).duplicate(true)


## Replaces the pad steps of one Kind (same step format as rumble_steps()).
## For tuning, or for a game that wants its own feel. Not persisted. actuator
## limits it to one pattern table (an Actuator value); the default -1 sets
## both, so the game's pattern plays on every pad.
func set_pad_pattern(kind: int, steps: Array, actuator: int = -1) -> void:
	if not _PAD_PATTERNS.has(kind):
		push_warning("[Haptics] Unknown Kind %s." % kind)
		return
	if _normalise(steps, 1.0).empty():
		push_warning("[Haptics] Ignoring an empty pattern for Kind %s." % kind)
		return
	for table in _tables(actuator):
		_pad_patterns[table][kind] = steps.duplicate(true)


## Back to the built-in pad patterns: one Kind, or all with the default -1;
## one pattern table (an Actuator value), or both with the default -1.
func reset_pad_patterns(kind: int = -1, actuator: int = -1) -> void:
	for table in _tables(actuator):
		if kind < 0:
			_pad_patterns[table] = _built_in(table).duplicate(true)
		elif _PAD_PATTERNS.has(kind):
			_pad_patterns[table][kind] = _built_in(table)[kind].duplicate(true)


## Stops every pad and drops every running sequence. Called on focus loss,
## pause and exit; call it yourself on a scene change mid-rumble.
func stop() -> void:
	_sequences.clear()
	set_process(false)
	if _body_pattern and _plugin != null:
		_plugin.stop_patterns()
	_body_pattern = false
	for device in Input.get_connected_joypads():
		Input.stop_joy_vibration(device)


# --- input tracking -----------------------------------------------------------

func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		if event.pressed:
			_use_pad(event.device)
	elif event is InputEventJoypadMotion:
		if abs(event.axis_value) >= _AXIS_DEADZONE:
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
	_actuators.erase(device)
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


# --- actuator detection ---------------------------------------------------------

func _detect_actuator(device: int) -> int:
	return _classify(_usb_ids(device), Input.get_joy_name(device))


# The Actuator type for a pad's [vendor, product] and name.
func _classify(ids: Array, pad_name: String) -> int:
	if ids[0] == _VENDOR_SONY:
		return Actuator.LINEAR if ids[1] in _LINEAR_SONY else Actuator.ERM
	if ids[0] == _VENDOR_NINTENDO:
		return Actuator.LINEAR if ids[1] in _LINEAR_NINTENDO else Actuator.ERM
	if ids[0] == _VENDOR_VALVE:
		return Actuator.ERM if ids[1] == _VALVE_VIRTUAL else Actuator.LINEAR
	var lower: String = pad_name.to_lower()
	for part in _LINEAR_NAMES:
		if part in lower:
			return Actuator.LINEAR
	return Actuator.ERM


# [vendor, product] of a pad, [0, 0] when the platform does not give them.
# Read from the GUID (SDL layout: vendor in bytes 4 - 5, product in bytes
# 8 - 9, little-endian).
func _usb_ids(device: int) -> Array:
	return _guid_ids(Input.get_joy_guid(device))


func _guid_ids(guid: String) -> Array:
	if guid.length() == 32 and guid.is_valid_hex_number():
		return [("0x" + guid.substr(10, 2) + guid.substr(8, 2)).hex_to_int(),
			("0x" + guid.substr(18, 2) + guid.substr(16, 2)).hex_to_int()]
	return [0, 0]

# The built-in pattern table of an Actuator type.
func _built_in(actuator: int) -> Dictionary:
	return _PAD_PATTERNS_LINEAR if actuator == Actuator.LINEAR else _PAD_PATTERNS


# The pattern tables an `actuator` argument names: both for -1.
func _tables(actuator: int) -> Array:
	if actuator < 0:
		return [Actuator.ERM, Actuator.LINEAR]
	return [Actuator.LINEAR if actuator == Actuator.LINEAR else Actuator.ERM]


# --- sequencer ----------------------------------------------------------------

# Plays a Kind on the pad(s) feedback goes to, each with the pattern table of
# its own actuator type.
func _pad_play_kind(kind: int, scale: float) -> void:
	if not _focused:
		return
	var devices: Array = Input.get_connected_joypads() if rumble_all_pads else [_pad]
	for device in devices:
		if device < 0:
			continue
		var patterns: Dictionary = _pad_patterns[get_pad_actuator(device)]
		_start_sequence(device, _normalise(patterns.get(kind, patterns[Kind.MEDIUM]), scale))


func _pad_play(steps: Array, scale: float) -> void:
	if not _focused:
		return
	var normalised := _normalise(steps, scale)
	if rumble_all_pads:
		for device in Input.get_connected_joypads():
			_start_sequence(device, normalised)
	elif _pad >= 0:
		_start_sequence(_pad, normalised)


# Turns the public step format into [weak, strong, ms], clamped and scaled.
# Malformed steps are skipped with a warning rather than raising.
func _normalise(steps: Array, scale: float) -> Array:
	var out := []
	var s: float = clamp(scale, 0.0, 1.0)
	for step in steps:
		if typeof(step) == TYPE_INT or typeof(step) == TYPE_REAL:
			out.append([0.0, 0.0, int(clamp(int(step), _MIN_MS, _MAX_MS))])
		elif step is Array and (step.size() == 3 or step.size() == 5):
			out.append([
				clamp(float(step[0]), 0.0, 1.0) * s,
				clamp(float(step[1]), 0.0, 1.0) * s,
				int(clamp(int(step[2]), _MIN_MS, _MAX_MS)),
			])
		else:
			push_warning("[Haptics] Skipping malformed step %s: expected [weak, strong, ms] or a rest in ms." % [step])
	return out


# One running sequence per target; a new one replaces the old. Driven by
# _process rather than timers so that replacing it is a dictionary write.
func _start_sequence(target: int, steps: Array) -> void:
	if steps.empty():
		return
	_sequences[target] = {"steps": steps, "i": 0, "left": steps[0][2] / 1000.0}
	_apply_step(target, steps[0])
	set_process(true)


func _process(delta: float) -> void:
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
			# The last pulse carries its own duration: nothing to stop.
			_sequences.erase(target)
		elif advanced:
			_apply_step(target, steps[seq["i"]])
	if _sequences.empty():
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
	if weak <= 0.0 and strong <= 0.0:
		Input.stop_joy_vibration(target)
	else:
		Input.start_joy_vibration(target, weak, strong, ms / 1000.0)


# --- phone body ---------------------------------------------------------------

# A whole sequence on the phone body. A native pattern keeps the timing exact
# (CoreHaptics on iOS 13+, one vibrator waveform on Android); otherwise the
# frame-driven sequencer approximates each pulse with an impact.
func _body_steps(steps: Array) -> void:
	if steps.empty():
		return
	if _plugin != null and _focused:
		if _ahap:
			if _body_native_result(_plugin.play_ahap(to_json(_steps_to_ahap(steps)))):
				return
		elif _android and _plugin.has_method("waveform"):
			var timings := PoolIntArray()
			var amplitudes := PoolIntArray()
			for step in steps:
				var level: float = max(step[0], step[1])
				timings.append(step[2])
				amplitudes.append(0 if level <= 0.0 else int(clamp(round(level * 255.0), 1, 255)))
			if _body_native_result(_plugin.waveform(timings, amplitudes)):
				return
	_start_sequence(_BODY, steps)


# A native pattern call's result. On success the frame-driven body sequence it
# replaces is dropped.
func _body_native_result(ok) -> bool:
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
		var level: float = max(weak, strong)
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
	var intensity: float = max(weak, strong)
	if _plugin == null:
		_warn_missing_plugin()
		Input.vibrate_handheld(ms)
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
	Input.vibrate_handheld(f[0])


func _warn_missing_plugin() -> void:
	if not _warned:
		_warned = true
		push_warning("[Haptics] Plugin not found, falling back to Input.vibrate_handheld(). Enable the Haptics plugin in the export preset.")
