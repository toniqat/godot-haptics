extends Node

## Test screen for every Haptics path. Press the buttons with a pad (d-pad and
## A / Cross) to feel pad rumble; tap them on a phone to feel the phone body.
## On desktop a mouse click routes nowhere, by design: the label says so.
##
## Tabs: Test (this screen), Tuner (pad pattern tuning, screens/tuner.gd) and
## Checklist (the hardware pass with a saved report, screens/checklist.gd).
## Switch tabs with the pad's shoulder buttons.

const Tuner := preload("res://screens/tuner.gd")
const Checklist := preload("res://screens/checklist.gd")

var _status: Label
var _weak: HSlider
var _strong: HSlider
var _ms: HSlider
var _flash := ""
var _tabs: TabContainer
var _ds_start: HSlider
var _ds_end: HSlider
var _ds_strength: HSlider
var _ds_frequency: HSlider

# A continuous buzz whose intensity ramps up over 0.4 s, then a sharp tap.
const _AHAP_RISE := {
	"Version": 1.0,
	"Pattern": [
		{"Event": {"Time": 0.0, "EventType": "HapticContinuous", "EventDuration": 0.4,
			"EventParameters": [
				{"ParameterID": "HapticIntensity", "ParameterValue": 1.0},
				{"ParameterID": "HapticSharpness", "ParameterValue": 0.3},
			]}},
		{"ParameterCurve": {"ParameterID": "HapticIntensityControl", "Time": 0.0,
			"ParameterCurveControlPoints": [
				{"Time": 0.0, "ParameterValue": 0.2},
				{"Time": 0.4, "ParameterValue": 1.0},
			]}},
		{"Event": {"Time": 0.5, "EventType": "HapticTransient",
			"EventParameters": [
				{"ParameterID": "HapticIntensity", "ParameterValue": 1.0},
				{"ParameterID": "HapticSharpness", "ParameterValue": 1.0},
			]}},
	],
}


func _ready() -> void:
	_tabs = TabContainer.new()
	_tabs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	$CanvasLayer.add_child(_tabs)

	var scroll := ScrollContainer.new()
	scroll.name = "Test"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(scroll)
	var tuner := Tuner.new()
	tuner.name = "Tuner"
	_tabs.add_child(tuner)
	var checklist := Checklist.new()
	checklist.name = "Checklist"
	_tabs.add_child(checklist)

	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	scroll.add_child(box)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)

	_section(box, "play(Kind)")
	for kind_name in Haptics.Kind.keys():
		var kind: int = Haptics.Kind[kind_name]
		_button(box, kind_name.capitalize(), func(): Haptics.play(kind))

	_section(box, "rumble(weak, strong, ms)")
	_weak = _slider(box, "Weak", 0.0, 1.0, 0.01, 0.5)
	_strong = _slider(box, "Strong", 0.0, 1.0, 0.01, 0.5)
	_ms = _slider(box, "ms", 10, 1000, 10, 150)
	_button(box, "Rumble", func(): Haptics.rumble(_weak.value, _strong.value, int(_ms.value)))
	_button(box, "Custom steps (heartbeat)", func():
		Haptics.rumble_steps([[0.0, 0.7, 60], 90, [0.0, 0.4, 50], 500, [0.0, 0.7, 60], 90, [0.0, 0.4, 50]]))
	_button(box, "Long rumble then Stop (2 s cap)", func(): Haptics.rumble(0.3, 0.6, 5000))
	_button(box, "Stop", func(): Haptics.stop())

	_section(box, "Trigger rumble (Xbox One / Series)")
	_button(box, "Right trigger kick", func(): Haptics.rumble_triggers(0.0, 1.0, 120))
	_button(box, "Both triggers, 1 s", func(): Haptics.rumble_triggers(0.6, 0.6, 1000))
	_button(box, "Recoil: body + right trigger", func():
		Haptics.rumble_steps([[0.2, 0.5, 60, 0.0, 1.0], 40, [0.0, 0.2, 40, 0.0, 0.4]]))
	_button(box, "Print what HapticsTriggers sees", func():
		if Engine.has_singleton("HapticsTriggers"):
			print(Engine.get_singleton("HapticsTriggers").get_gamepads())
		else:
			print("HapticsTriggers extension not loaded"))

	_section(box, "DualSense adaptive triggers (HapticsTriggers extension)")
	_ds_start = _slider(box, "start", 0.0, 1.0, 0.05, 0.3)
	_ds_end = _slider(box, "end (weapon)", 0.0, 1.0, 0.05, 0.6)
	_ds_strength = _slider(box, "strength / amp", 0.0, 1.0, 0.05, 0.8)
	_ds_frequency = _slider(box, "frequency Hz", 1, 255, 1, 40)
	for side in [["R2", Haptics.Trigger.RIGHT], ["L2", Haptics.Trigger.LEFT]]:
		var t: int = side[1]
		_button(box, "%s resistance" % side[0], func(): Haptics.set_trigger_resistance(t, _ds_start.value, _ds_strength.value))
		_button(box, "%s weapon" % side[0], func(): Haptics.set_trigger_weapon(t, _ds_start.value, _ds_end.value, _ds_strength.value))
		_button(box, "%s vibration" % side[0], func(): Haptics.set_trigger_vibration(t, _ds_start.value, _ds_strength.value, int(_ds_frequency.value)))
	_button(box, "Triggers off", func(): Haptics.set_trigger_off())
	# Not polled in _process: the first query switches on the extension's
	# DualSense support.
	_button(box, "Has adaptive triggers?", func():
		_flash = "has_adaptive_triggers: %s" % Haptics.has_adaptive_triggers())

	_section(box, "play_ahap (iOS 13+ phone body)")
	_button(box, "AHAP: rising buzz then tap", func():
		if not Haptics.play_ahap(_AHAP_RISE):
			_flash = "play_ahap returned false (no CoreHaptics, or not routed to the body)")

	_section(box, "Settings")
	var intensity := _slider(box, "pad_intensity", 0.0, 1.0, 0.05, Haptics.pad_intensity)
	intensity.value_changed.connect(func(v): Haptics.pad_intensity = v)
	_check(box, "enabled", Haptics.enabled, func(on): Haptics.enabled = on)
	_check(box, "rumble_all_pads", Haptics.rumble_all_pads, func(on): Haptics.rumble_all_pads = on)

	# Focus the first button so a pad can drive the screen from the start.
	for child in box.get_children():
		if child is Button:
			child.grab_focus()
			break


# Shoulder buttons switch tabs, so the whole app works from a pad.
func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed:
		var by := 0
		if event.button_index == JOY_BUTTON_LEFT_SHOULDER:
			by = -1
		elif event.button_index == JOY_BUTTON_RIGHT_SHOULDER:
			by = 1
		if by != 0:
			_tabs.current_tab = wrapi(_tabs.current_tab + by, 0, _tabs.get_tab_count())
			_focus_first(_tabs.get_current_tab_control())
			get_viewport().set_input_as_handled()


func _focus_first(root: Node) -> void:
	for child in root.find_children("*", "BaseButton", true, false):
		if child.is_visible_in_tree():
			child.grab_focus()
			return


func _process(_delta: float) -> void:
	if not _status.is_visible_in_tree():
		return
	var pad := Haptics.get_pad()
	var pad_text := "none"
	if pad >= 0:
		pad_text = "%d (%s)" % [pad, Input.get_joy_name(pad)]
	var route_text: String = ["NONE (use a pad to press the buttons)", "PAD", "BODY"][Haptics.route()]
	_status.text = "OS: %s\nRoute: %s\nPad: %s\nConnected pads: %s\nSupported: %s, plugin: %s, CoreHaptics: %s\nTrigger rumble: %s (extension: %s)\n%s" % [
		OS.get_name(), route_text, pad_text, Input.get_connected_joypads(),
		Haptics.is_supported(), Haptics.has_plugin(), Haptics.has_core_haptics(),
		Haptics.has_trigger_rumble(), Engine.has_singleton("HapticsTriggers"), _flash,
	]


func _section(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = "\n" + text
	parent.add_child(label)


func _button(parent: Control, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	parent.add_child(button)


func _slider(parent: Control, text: String, lo: float, hi: float, step: float, value: float) -> HSlider:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.custom_minimum_size.x = 140
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.value = value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(func(v): label.text = "%s %s" % [text, snappedf(v, step)])
	label.text = "%s %s" % [text, value]
	row.add_child(slider)
	parent.add_child(row)
	return slider


func _check(parent: Control, text: String, on: bool, action: Callable) -> void:
	var check := CheckButton.new()
	check.text = text
	check.button_pressed = on
	check.toggled.connect(action)
	parent.add_child(check)
