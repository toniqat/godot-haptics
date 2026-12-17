@tool
extends EditorPlugin

## Godot Android plugin v2 (Godot 4.2+). Enabling this addon in
## Project Settings > Plugins is what puts the Haptics AAR into Android
## exports; there is no per-preset checkbox as with v1 (.gdap) plugins.
## Exports must use the Gradle build (Android preset > Gradle Build).

const PLUGIN_NAME := "Haptics"

var _export_plugin: AndroidExportPlugin


func _enter_tree() -> void:
	_export_plugin = AndroidExportPlugin.new()
	add_export_plugin(_export_plugin)


func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null


class AndroidExportPlugin extends EditorExportPlugin:
	func _get_name() -> String:
		return PLUGIN_NAME

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	# Paths are relative to res://addons/. One release AAR serves debug and
	# release exports: the plugin has no debug-only behaviour.
	func _get_android_libraries(platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		return PackedStringArray([PLUGIN_NAME + "/bin/" + PLUGIN_NAME + "-release.aar"])
