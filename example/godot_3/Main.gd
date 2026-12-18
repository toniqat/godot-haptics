extends Node

# Light / Medium / Heavy come from the scene; the rest of the Kinds, a raw
# rumble sequence and a status line are added here so a pad can test
# everything. Pad: d-pad / stick to move, A to press. The press that activates
# a button also routes feedback to that pad.

onready var _vbox: VBoxContainer = $CanvasLayer/Center/VBox
var _status: Label


func _ready():
	Haptics.init()
	for kind in ["SELECT", "SOFT", "RIGID", "SUCCESS", "WARNING", "ERROR"]:
		_add_button(kind.capitalize(), "_on_kind_pressed", [Haptics.Kind[kind]])
	_add_button("Rumble steps", "_on_rumble_pressed", [])
	_add_button("Stop", "_on_stop_pressed", [])
	_status = Label.new()
	_vbox.add_child(_status)
	$CanvasLayer/Center/VBox/LightBtn.grab_focus()


func _process(_delta):
	var names = ["none", "pad", "body"]
	_status.text = "route: %s, pad: %d, supported: %s" % [names[Haptics.route()], Haptics.get_pad(), Haptics.is_supported()]


func _add_button(text: String, method: String, binds: Array) -> void:
	var b := Button.new()
	b.text = text
	b.connect("pressed", self, method, binds)
	_vbox.add_child(b)


func _on_LightBtn_pressed():
	Haptics.light()


func _on_MediumBtn_pressed():
	Haptics.medium()


func _on_HeavyBtn_pressed():
	Haptics.heavy()


func _on_kind_pressed(kind: int) -> void:
	Haptics.play(kind)


func _on_rumble_pressed() -> void:
	Haptics.rumble_steps([[0.3, 0.3, 40], 50, [0.4, 1.0, 120]])


func _on_stop_pressed() -> void:
	Haptics.stop()
