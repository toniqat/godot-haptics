extends ScrollContainer

## Hardware checklist from docs/HAPTICS_ROADMAP.md section 4. Each check has
## the buttons that exercise it and a result; Save writes a Markdown report
## (environment, pads, results, notes) to user:// and the clipboard. Copy the
## file to docs/hardware-results/ to keep it with the repository.

enum Result { UNTESTED, PASS, FAIL, NA }
const RESULT_TEXT := ["untested", "pass", "FAIL", "n/a"]

var _rows := []   # [{"id", "title", "result": OptionButton, "notes": LineEdit}]
var _env: Label
var _last_input: Label
var _status: Label


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	add_child(box)

	_env = Label.new()
	_env.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_env)
	_last_input = Label.new()
	box.add_child(_last_input)

	var mobile := OS.get_name() in ["iOS", "Android"]
	var all_kinds := func(): _play_all_kinds()

	_heading(box, "Pad")
	_check(box, "kinds_felt", "Every Kind is felt on the pad", [["Play all kinds", all_kinds]])
	_check(box, "kinds_distinct", "The Kinds feel distinct from each other", [["Play all kinds", all_kinds]])
	_check(box, "rests", "Multi-pulse kinds keep their rests (Success: 2 pulses, Warning: 3, Error: 2)", [
		["Success", func(): Haptics.play(Haptics.Kind.SUCCESS)],
		["Warning", func(): Haptics.play(Haptics.Kind.WARNING)],
		["Error", func(): Haptics.play(Haptics.Kind.ERROR)]])
	_check(box, "cancel", "A new call cancels the old one: the long buzz stops at the tap", [
		["Long buzz, tap at 0.4 s", func():
			Haptics.rumble(0.3, 0.8, 2000)
			await get_tree().create_timer(0.4).timeout
			Haptics.play(Haptics.Kind.LIGHT)]])
	_check(box, "focus", "Focus loss stops rumble: start, then Alt-Tab (or home button) within 2 s", [
		["2 s rumble", func(): Haptics.rumble(0.3, 0.6, 2000)]])
	_check(box, "unplug", "Unplugging mid-rumble is clean: no error, the other pad (if any) takes over", [
		["2 s rumble", func(): Haptics.rumble(0.3, 0.6, 2000)]])
	_check(box, "intensity", "pad_intensity scales (1.0, then 0.5, then 0: silent)", [
		["Heavy at 1.0 / 0.5 / 0", func(): _intensity_sweep()]])
	_check(box, "disabled", "enabled = false silences every call", [
		["Heavy while disabled", func():
			Haptics.enabled = false
			Haptics.play(Haptics.Kind.HEAVY)
			Haptics.enabled = true]])
	_check(box, "two_pads", "Two identical pads: feedback goes to the pad that pressed last", [
		["Medium", func(): Haptics.play(Haptics.Kind.MEDIUM)]])

	_heading(box, "Trigger rumble (Xbox One / Series)")
	_check(box, "triggers", "Triggers alone: right kick, then both for 1 s", [
		["Right kick", func(): Haptics.rumble_triggers(0.0, 1.0, 120)],
		["Both 1 s", func(): Haptics.rumble_triggers(0.6, 0.6, 1000)]])
	_check(box, "triggers_motors", "Triggers plus main motors in one step: both play", [
		["Recoil", func(): Haptics.rumble_steps([[0.3, 0.6, 300, 0.0, 1.0]])]])
	_check(box, "input_ok", "Godot input still works with the extension loaded (sticks, buttons, triggers update the line above)", [])

	_heading(box, "DualSense adaptive triggers")
	_check(box, "ds_resistance", "Resistance from the middle of R2", [
		["Resistance", func(): Haptics.set_trigger_resistance(Haptics.Trigger.RIGHT, 0.4, 0.8)]])
	_check(box, "ds_weapon", "Weapon: R2 pushes back, then snaps", [
		["Weapon", func(): Haptics.set_trigger_weapon(Haptics.Trigger.RIGHT, 0.3, 0.6, 1.0)]])
	_check(box, "ds_vibration", "Vibration on both triggers", [
		["Vibration", func(): Haptics.set_trigger_vibration(Haptics.Trigger.BOTH, 0.0, 0.8, 40)]])
	_check(box, "ds_rumble", "Main rumble still plays while a trigger effect is on, and does not clear it", [
		["Heavy", func(): Haptics.play(Haptics.Kind.HEAVY)]])
	_check(box, "ds_release", "Off / Stop / focus loss release the triggers", [
		["Off", func(): Haptics.set_trigger_off()],
		["Stop", func(): Haptics.stop()]])
	_check(box, "ds_lights", "Lightbar and player lights after the first trigger effect (note any change)", [])

	_heading(box, "DualSense HD haptics (USB)")
	_check(box, "hd_found", "The pad's haptic audio device is found (Detect prints it; Bluetooth: none is a pass)", [
		["Detect", func():
			var ext = Engine.get_singleton("HapticsTriggers") if Engine.has_singleton("HapticsTriggers") else null
			print("[Checklist] has_hd_haptics: ", Haptics.has_hd_haptics(), ", devices: ", ext.get_hd_devices() if ext and ext.has_method("get_hd_devices") else [])]])
	_check(box, "hd_kinds", "With HD on, every Kind plays on the actuators and nothing is heard from the speakers", [
		["HD on", func(): Haptics.pad_hd_haptics = true],
		["Play all kinds", all_kinds],
		["HD off", func(): Haptics.pad_hd_haptics = false]])
	_check(box, "hd_release", "Stop / focus loss silence the actuators", [
		["Long buzz", func():
			Haptics.pad_hd_haptics = true
			Haptics.rumble(0.3, 0.8, 2000)],
		["Stop", func(): Haptics.stop()]])

	if mobile:
		_heading(box, "Phone body (touch the buttons)")
		_check(box, "body_kinds", "Every Kind is felt on the body", [["Play all kinds", all_kinds]])
		_check(box, "body_steps", "rumble_steps timing on the body (heartbeat)", [
			["Heartbeat", func(): Haptics.rumble_steps([[0.0, 0.7, 60], 90, [0.0, 0.4, 50], 500, [0.0, 0.7, 60], 90, [0.0, 0.4, 50]])]])
		_check(box, "body_ahap", "iOS 13+: play_ahap plays (false on older iOS and Android is a pass)", [
			["AHAP tap", func(): _status.text = "play_ahap returned %s" % Haptics.play_ahap(
				{"Version": 1.0, "Pattern": [{"Event": {"Time": 0.0, "EventType": "HapticTransient", "EventParameters": [
					{"ParameterID": "HapticIntensity", "ParameterValue": 1.0}]}}]})]])
		_check(box, "body_resume", "After background / foreground, feedback still works", [
			["Medium", func(): Haptics.play(Haptics.Kind.MEDIUM)]])
		_check(box, "body_pad", "A Bluetooth pad connected to the phone rumbles when it pressed last", [
			["Medium", func(): Haptics.play(Haptics.Kind.MEDIUM)]])

	_heading(box, "Report")
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)
	var save := Button.new()
	save.text = "Save report"
	save.pressed.connect(_save)
	box.add_child(save)


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		_env.text = _environment_text()


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed:
		_last_input.text = "Last pad input: device %d button %d" % [event.device, event.button_index]
	elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.3:
		_last_input.text = "Last pad input: device %d axis %d = %.2f" % [event.device, event.axis, event.axis_value]


func _play_all_kinds() -> void:
	for kind_name in Haptics.Kind.keys():
		_status.text = "Playing %s" % kind_name.capitalize()
		Haptics.play(Haptics.Kind[kind_name])
		await get_tree().create_timer(0.8).timeout
	_status.text = "Played every Kind."


func _intensity_sweep() -> void:
	var before := Haptics.pad_intensity
	for level in [1.0, 0.5, 0.0]:
		_status.text = "pad_intensity %s" % level
		Haptics.pad_intensity = level
		Haptics.play(Haptics.Kind.HEAVY)
		await get_tree().create_timer(0.8).timeout
	Haptics.pad_intensity = before
	_status.text = "pad_intensity back to %s" % before


func _heading(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = "\n" + text
	parent.add_child(label)


func _check(parent: Control, id: String, title: String, actions: Array) -> void:
	var panel := PanelContainer.new()
	var rows := VBoxContainer.new()
	panel.add_child(rows)
	parent.add_child(panel)

	var label := Label.new()
	label.text = title
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(label)

	var line := HFlowContainer.new()
	rows.add_child(line)
	for action in actions:
		var button := Button.new()
		button.text = action[0]
		button.pressed.connect(action[1])
		line.add_child(button)
	var result := OptionButton.new()
	for text in RESULT_TEXT:
		result.add_item(text)
	line.add_child(result)

	var notes := LineEdit.new()
	notes.placeholder_text = "notes"
	rows.add_child(notes)
	_rows.append({"id": id, "title": title, "result": result, "notes": notes})


func _environment_text() -> String:
	var pad := Haptics.get_pad()
	var lines := [
		"OS: %s %s, Godot %s" % [OS.get_name(), OS.get_version(), Engine.get_version_info().string],
		"Route: %s, pad: %s" % [["NONE", "PAD", "BODY"][Haptics.route()], _pad_text(pad)],
		"Supported: %s, plugin: %s, CoreHaptics: %s" % [Haptics.is_supported(), Haptics.has_plugin(), Haptics.has_core_haptics()],
		"Trigger rumble: %s, engine API: %s, extension: %s" % [Haptics.has_trigger_rumble(),
			Input.has_method("start_joy_trigger_vibration"), Engine.has_singleton("HapticsTriggers")],
	]
	return "\n".join(lines)


func _pad_text(device: int) -> String:
	if device < 0:
		return "none"
	return "%d %s" % [device, Input.get_joy_name(device)]


func _save() -> void:
	var now := Time.get_datetime_dict_from_system()
	var stamp := "%04d%02d%02d-%02d%02d" % [now.year, now.month, now.day, now.hour, now.minute]
	var md := ["# Haptics hardware check, %s, %s" % [OS.get_name(), stamp], ""]
	md.append("## Environment")
	md.append("")
	md.append("```")
	md.append(_environment_text())
	md.append("```")
	md.append("")
	md.append("## Pads")
	md.append("")
	for device in Input.get_connected_joypads():
		var vibration := "?"
		if Input.has_method("has_joy_vibration"):
			vibration = str(Input.call("has_joy_vibration", device))
		md.append("- %s, guid `%s`, motors: %s, info: `%s`" % [_pad_text(device), Input.get_joy_guid(device), vibration, Input.get_joy_info(device)])
	if Engine.has_singleton("HapticsTriggers"):
		md.append("- HapticsTriggers sees: `%s`" % [Engine.get_singleton("HapticsTriggers").get_gamepads()])
	md.append("")
	md.append("## Results")
	md.append("")
	md.append("| Check | Result | Notes |")
	md.append("|---|---|---|")
	for row in _rows:
		md.append("| %s | %s | %s |" % [row.title, RESULT_TEXT[row.result.selected], row.notes.text.replace("|", "/")])
	var text := "\n".join(md) + "\n"
	var path := "user://haptics_report_%s_%s.md" % [OS.get_name().to_lower(), stamp]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_status.text = "Could not write %s: %s" % [path, error_string(FileAccess.get_open_error())]
		return
	file.store_string(text)
	DisplayServer.clipboard_set(text)
	_status.text = "Saved %s (also on the clipboard). Copy it to docs/hardware-results/." % ProjectSettings.globalize_path(path)
