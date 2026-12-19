extends ScrollContainer

## Pad pattern tuner. Pick a pattern table (ERM or LINEAR, see
## Haptics.Actuator) and a Kind, edit its steps with the sliders, feel it, then
## Apply (live for this run, saved to user://) and Export (GDScript for
## _PAD_PATTERNS and _PAD_PATTERNS_LINEAR in autoload/godot_4/Haptics.gd, copied
## to the clipboard and written to user://). The table starts as the one the
## connected pad uses; steps always play on that pad, whatever table is picked.
##
## Driven by a pad: d-pad up / down moves between controls, left / right moves
## a slider, A / Cross presses. Feedback goes to the pad that pressed last.

const SAVE_PATH := "user://haptics_pad_patterns.json"
const EXPORT_PATH := "user://haptics_pad_patterns.gd"

var _kind := 0
# The pattern table being edited: a Haptics.Actuator value.
var _actuator := 0
# The steps being edited: [weak, strong, ms, left, right], a rest being a step
# with every motor at 0. Normalised to this one shape so the editor has no
# special cases; exported back in the short forms.
var _steps: Array = []
var _kind_picker: OptionButton
var _actuator_picker: OptionButton
var _steps_box: VBoxContainer
var _play_on_change: CheckButton
var _status: Label


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	add_child(box)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)

	_actuator = Haptics.get_pad_actuator()
	_actuator_picker = OptionButton.new()
	for actuator_name in Haptics.Actuator.keys():
		_actuator_picker.add_item("Table: %s" % actuator_name, Haptics.Actuator[actuator_name])
	_actuator_picker.select(_actuator_picker.get_item_index(_actuator))
	_actuator_picker.item_selected.connect(func(index):
		_actuator = _actuator_picker.get_item_id(index)
		_load_kind(_kind))
	box.add_child(_actuator_picker)

	_kind_picker = OptionButton.new()
	for kind_name in Haptics.Kind.keys():
		_kind_picker.add_item(kind_name.capitalize(), Haptics.Kind[kind_name])
	_kind_picker.item_selected.connect(func(index): _load_kind(_kind_picker.get_item_id(index)))
	box.add_child(_kind_picker)

	var actions := HFlowContainer.new()
	box.add_child(actions)
	_button(actions, "Play", _play)
	_button(actions, "Play default", func(): Haptics.rumble_steps(Haptics.get_pad_pattern(_kind, true, _actuator)))
	_button(actions, "Add pulse", func(): _add_step([0.4, 0.2, 50, 0.0, 0.0]))
	_button(actions, "Add rest", func(): _add_step([0.0, 0.0, 60, 0.0, 0.0]))
	_button(actions, "Reset kind", func():
		Haptics.reset_pad_patterns(_kind, _actuator)
		_load_kind(_kind))
	_play_on_change = CheckButton.new()
	_play_on_change.text = "Play on change"
	_play_on_change.button_pressed = true
	actions.add_child(_play_on_change)

	_steps_box = VBoxContainer.new()
	_steps_box.add_theme_constant_override("separation", 4)
	box.add_child(_steps_box)

	var save := HFlowContainer.new()
	box.add_child(save)
	_button(save, "Apply", _apply)
	_button(save, "Export all", _export)
	_button(save, "Reset all", func():
		Haptics.reset_pad_patterns()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
		_load_kind(_kind)
		_status.text = "Back to the built-in patterns; saved tuning deleted.")

	_load_saved()
	_load_kind(Haptics.Kind.SELECT)


func _load_kind(kind: int) -> void:
	_kind = kind
	_kind_picker.select(_kind_picker.get_item_index(kind))
	_steps = []
	for step in Haptics.get_pad_pattern(kind, false, _actuator):
		_steps.append(_full_step(step))
	_rebuild()


func _full_step(step: Variant) -> Array:
	if step is int or step is float:
		return [0.0, 0.0, int(step), 0.0, 0.0]
	if step.size() == 3:
		return [float(step[0]), float(step[1]), int(step[2]), 0.0, 0.0]
	return [float(step[0]), float(step[1]), int(step[2]), float(step[3]), float(step[4])]


# The shortest step form: a rest as its ms, no trigger values when both are 0.
static func _short_step(step: Array) -> Variant:
	var weak := snappedf(step[0], 0.01)
	var strong := snappedf(step[1], 0.01)
	var left := snappedf(step[3], 0.01)
	var right := snappedf(step[4], 0.01)
	if weak == 0.0 and strong == 0.0 and left == 0.0 and right == 0.0:
		return int(step[2])
	if left == 0.0 and right == 0.0:
		return [weak, strong, int(step[2])]
	return [weak, strong, int(step[2]), left, right]


func _short_steps() -> Array:
	return _steps.map(_short_step)


func _rebuild() -> void:
	for child in _steps_box.get_children():
		child.queue_free()
	for i in _steps.size():
		_step_editor(i)
	_update_status()


func _step_editor(i: int) -> void:
	var step: Array = _steps[i]
	var panel := PanelContainer.new()
	var rows := VBoxContainer.new()
	panel.add_child(rows)
	_steps_box.add_child(panel)

	var header := HBoxContainer.new()
	rows.add_child(header)
	var title := Label.new()
	title.text = "Step %d" % (i + 1)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_button(header, "Up", func(): _move(i, -1))
	_button(header, "Down", func(): _move(i, 1))
	_button(header, "Remove", func():
		_steps.remove_at(i)
		_rebuild())

	var fields := [["weak", 0, 0.0, 1.0, 0.01], ["strong", 1, 0.0, 1.0, 0.01], ["ms", 2, 1, 500, 1],
		["left trigger", 3, 0.0, 1.0, 0.01], ["right trigger", 4, 0.0, 1.0, 0.01]]
	for field in fields:
		var index: int = field[1]
		_slider(rows, field[0], field[2], field[3], field[4], step[index], func(v):
			_steps[i][index] = int(v) if index == 2 else v
			_update_status()
			if _play_on_change.button_pressed:
				_play())


func _move(i: int, by: int) -> void:
	var j := i + by
	if j < 0 or j >= _steps.size():
		return
	var tmp: Array = _steps[i]
	_steps[i] = _steps[j]
	_steps[j] = tmp
	_rebuild()


func _add_step(step: Array) -> void:
	_steps.append(step)
	_rebuild()


func _play() -> void:
	if not _steps.is_empty():
		Haptics.rumble_steps(_short_steps())


func _apply() -> void:
	if _steps.is_empty():
		_status.text = "A pattern needs at least one step."
		return
	Haptics.set_pad_pattern(_kind, _short_steps(), _actuator)
	_save()
	_status.text = "Applied %s (%s) for this run and saved to %s." % [Haptics.Kind.keys()[_kind], Haptics.Actuator.keys()[_actuator], ProjectSettings.globalize_path(SAVE_PATH)]


func _save() -> void:
	# {"ERM": {kind: steps}, "LINEAR": {kind: steps}}
	var data := {}
	for actuator_name in Haptics.Actuator.keys():
		var table := {}
		for kind_name in Haptics.Kind.keys():
			table[kind_name] = Haptics.get_pad_pattern(Haptics.Kind[kind_name], false, Haptics.Actuator[actuator_name])
		data[actuator_name] = table
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data, "\t"))


func _load_saved() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if not data is Dictionary:
		return
	for key in data:
		if Haptics.Actuator.has(key) and data[key] is Dictionary:
			_load_table(data[key], Haptics.Actuator[key])
		elif Haptics.Kind.has(key):
			# A file saved before there were two tables: {kind: steps}, tuned
			# on a spinning-motor pad.
			_load_table({key: data[key]}, Haptics.Actuator.ERM)


func _load_table(data: Dictionary, actuator: int) -> void:
	for kind_name in data:
		if not Haptics.Kind.has(kind_name) or not data[kind_name] is Array:
			continue
		# JSON numbers come back as floats; ms must stay whole.
		var steps := []
		for step in data[kind_name]:
			if step is Array and step.size() >= 3:
				var copy: Array = step.duplicate()
				copy[2] = int(copy[2])
				steps.append(copy)
			elif step is float or step is int:
				steps.append(int(step))
		Haptics.set_pad_pattern(Haptics.Kind[kind_name], steps, actuator)


# The live patterns as the _PAD_PATTERNS and _PAD_PATTERNS_LINEAR constants,
# ready to paste over the ones in autoload/godot_4/Haptics.gd.
func _export() -> void:
	var lines := []
	for actuator_name in Haptics.Actuator.keys():
		var actuator: int = Haptics.Actuator[actuator_name]
		lines.append("const %s := {" % ("_PAD_PATTERNS_LINEAR" if actuator == Haptics.Actuator.LINEAR else "_PAD_PATTERNS"))
		for kind_name in Haptics.Kind.keys():
			var steps: Array = Haptics.get_pad_pattern(Haptics.Kind[kind_name], false, actuator).map(func(step): return _short_step(_full_step(step)))
			lines.append("\tKind.%s: %s," % [kind_name, _format_steps(steps)])
		lines.append("}")
		lines.append("")
	var text := "\n".join(lines)
	DisplayServer.clipboard_set(text)
	var file := FileAccess.open(EXPORT_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string("# Tuned on %s, pad: %s\n%s" % [OS.get_name(), Input.get_joy_name(maxi(Haptics.get_pad(), 0)), text])
	print(text)
	_status.text = "Exported every Kind to the clipboard and %s." % ProjectSettings.globalize_path(EXPORT_PATH)


static func _format_steps(steps: Array) -> String:
	var parts := []
	for step in steps:
		if step is int:
			parts.append(str(step))
		else:
			parts.append("[%s]" % ", ".join(step.map(func(v): return str(v) if v is int else _num(v))))
	return "[%s]" % ", ".join(parts)


static func _num(v: float) -> String:
	var text := "%.2f" % v
	text = text.rstrip("0")
	return text + "0" if text.ends_with(".") else text


func _update_status() -> void:
	var total := 0
	for step in _steps:
		total += int(step[2])
	_status.text = "%s (%s table): %d step(s), %d ms. Route: %s, pad: %s (uses %s).\nSteps: %s" % [
		Haptics.Kind.keys()[_kind], Haptics.Actuator.keys()[_actuator], _steps.size(), total,
		["NONE", "PAD", "BODY"][Haptics.route()],
		Input.get_joy_name(Haptics.get_pad()) if Haptics.get_pad() >= 0 else "none",
		Haptics.Actuator.keys()[Haptics.get_pad_actuator()],
		_format_steps(_short_steps()),
	]


func _button(parent: Control, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	parent.add_child(button)


func _slider(parent: Control, text: String, lo: float, hi: float, step: float, value: float, changed: Callable) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.custom_minimum_size.x = 170
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.value = value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.text = "%s %s" % [text, snappedf(value, step)]
	slider.value_changed.connect(func(v):
		label.text = "%s %s" % [text, snappedf(v, step)]
		changed.call(v))
	row.add_child(slider)
	parent.add_child(row)
