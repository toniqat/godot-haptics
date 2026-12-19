@tool
extends EditorPlugin

## Godot Android plugin v2 (Godot 4.2+). Enabling this addon in
## Project Settings > Plugins is what puts the Haptics AAR into Android
## exports; there is no per-preset checkbox as with v1 (.gdap) plugins.
## Exports must use the Gradle build (Android preset > Gradle Build).
##
## Enabling it also registers the `Haptics` autoload (Haptics.gd in this folder,
## which releases ship here) unless the project already has one, and adds the
## opt-in silent auto update (updater.gd, project setting `haptics/auto_update`).

const PLUGIN_NAME := "Haptics"
const AUTOLOAD_PATH := "res://addons/Haptics/Haptics.gd"
const Updater := preload("updater.gd")

var _export_plugin: AndroidExportPlugin
var _updater: Node


func _enter_tree() -> void:
	_export_plugin = AndroidExportPlugin.new()
	add_export_plugin(_export_plugin)
	_updater = Updater.new()
	add_child(_updater)


func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null
	_updater.queue_free()
	_updater = null


# An autoload the project already has (a copy of the script elsewhere) is left
# alone, and so is not auto updated.
func _enable_plugin() -> void:
	if not ProjectSettings.has_setting("autoload/" + PLUGIN_NAME) and FileAccess.file_exists(AUTOLOAD_PATH):
		add_autoload_singleton(PLUGIN_NAME, AUTOLOAD_PATH)


func _disable_plugin() -> void:
	if str(ProjectSettings.get_setting("autoload/" + PLUGIN_NAME, "")).trim_prefix("*") == AUTOLOAD_PATH:
		remove_autoload_singleton(PLUGIN_NAME)


class AndroidExportPlugin extends EditorExportPlugin:
	func _get_name() -> String:
		return PLUGIN_NAME

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	# Paths are relative to res://addons/. One release AAR serves debug and
	# release exports: the plugin has no debug-only behaviour.
	func _get_android_libraries(platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		return PackedStringArray([PLUGIN_NAME + "/bin/" + PLUGIN_NAME + "-release.aar"])
