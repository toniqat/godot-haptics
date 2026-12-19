@tool
extends Node
## Silent auto update from GitHub Releases. Editor only, a child of the Haptics EditorPlugin.
##
## Off until the project setting `haptics/auto_update` is ticked. When on, 5 seconds after the
## editor starts it reads the latest release of REPO and, when that is newer than plugin.cfg's
## version, downloads and installs it without asking: one line in the Output panel, no dialog, no
## restart. Scripts and the AAR are used from then on, a loaded library from the next editor start.
##
## What it replaces (release assets made by .github/workflows/release.yml):
##   res://addons/Haptics/           always, from `haptics-<version>.zip`
##   res://addons/HapticsTriggers/   only when the folder exists, from the same zip
##   res://ios/plugins/haptics/      only when the folder exists and the release has
##                                   `ios-template-<editor version>.zip`
## Files a release no longer has are deleted from those folders. An autoload script copied
## elsewhere is not touched: point the autoload at res://addons/Haptics/Haptics.gd.
##
## The check is throttled together with the other toniqat plugins (Cine Sequencer): see "Shared
## throttle" below. Network failures say nothing (print_verbose), a failed install warns once.

const REPO := "toniqat/godot-haptics"
const API_LATEST := "https://api.github.com/repos/" + REPO + "/releases/latest"
const SETTING := "haptics/auto_update"
const ADDON_DIR := "res://addons/Haptics/"
const TRIGGERS_DIR := "res://addons/HapticsTriggers/"
const IOS_DIR := "res://ios/plugins/haptics/"
const ADDON_PREFIX := "addons/Haptics/"
const TRIGGERS_PREFIX := "addons/HapticsTriggers/"
const IOS_PREFIX := "haptics/"
## Seconds after editor start before the check, so it never slows the start.
const START_DELAY := 5.0

# --- Shared throttle ---------------------------------------------------------------------------------
# One file in the editor data folder, shared by every project and every toniqat plugin. Keep these
# rules the same in each plugin's updater (godot-sequencer: addons/cine_sequencer/editor/updater.gd).
#   [round] opened    unix time a plugin last found its check due
#   [<REPO>] checked  unix time of this plugin's last answered check
#   [<REPO>] ...      the answer, cached for the starts that skip the request
# A plugin asks GitHub when its own check is older than CHECK_INTERVAL, or when another plugin
# opened a round in this editor start (after this process started): the requests then go out
# together, and nothing is asked again for CHECK_INTERVAL.
const STATE_FILE := "toniqat_update_check.cfg"
const CHECK_INTERVAL := 6 * 3600

var _due := false
var _busy := false


func _ready() -> void:
	if not ProjectSettings.has_setting(SETTING):
		ProjectSettings.set_setting(SETTING, false)
	ProjectSettings.set_initial_value(SETTING, false)
	ProjectSettings.add_property_info({"name": SETTING, "type": TYPE_BOOL})
	ProjectSettings.set_as_basic(SETTING, true)
	# Not in command line exports and imports.
	if not bool(ProjectSettings.get_setting(SETTING, false)) or DisplayServer.get_name() == "headless":
		return
	for dir in [ADDON_DIR, TRIGGERS_DIR, IOS_DIR]:
		remove_old(ProjectSettings.globalize_path(dir))
	var now := int(Time.get_unix_time_from_system())
	var state := _load_state()
	_due = is_due(state, REPO, now)
	if _due:
		# Before the delay: plugins that are not due see the round whatever the load order.
		state.set_value("round", "opened", now)
		_save_state(state)
	get_tree().create_timer(START_DELAY).timeout.connect(run)


static func is_due(state: ConfigFile, id: String, now: int) -> bool:
	var age := now - int(state.get_value(id, "checked", 0))
	return age < 0 or age >= CHECK_INTERVAL


## True when a round was opened since this editor started (`started`: unix time, see _started()).
static func round_open(state: ConfigFile, started: int) -> bool:
	return int(state.get_value("round", "opened", 0)) >= started


## Unix time this process started, a second early for the rounding.
static func _started() -> int:
	return int(Time.get_unix_time_from_system() - Time.get_ticks_msec() / 1000.0) - 1


static func _state_path() -> String:
	return EditorInterface.get_editor_paths().get_data_dir().path_join(STATE_FILE)


static func _load_state() -> ConfigFile:
	var state := ConfigFile.new()
	state.load(_state_path())
	return state


## Loads again before writing: another plugin may have saved since.
static func _save_state(changes: ConfigFile) -> void:
	var state := _load_state()
	for section in changes.get_sections():
		for key in changes.get_section_keys(section):
			state.set_value(section, key, changes.get_value(section, key))
	state.save(_state_path())


# --- Check and install -------------------------------------------------------------------------------

static func current_version() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(ADDON_DIR + "plugin.cfg") != OK:
		return "0.0.0"
	return str(cfg.get_value("plugin", "version", "0.0.0"))


## -1, 0 or 1 like a <=> b. "v" prefix and a "-suffix" are ignored, missing parts count as 0.
static func compare_versions(a: String, b: String) -> int:
	var pa := a.trim_prefix("v").get_slice("-", 0).split(".")
	var pb := b.trim_prefix("v").get_slice("-", 0).split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return -1 if x < y else 1
	return 0


## The iOS asset built for this editor: "ios-template-4.5.zip", "ios-template-4.5.2.zip".
static func ios_asset_name(info: Dictionary) -> String:
	var v := "%d.%d" % [int(info.get("major", 0)), int(info.get("minor", 0))]
	if int(info.get("patch", 0)) > 0:
		v += ".%d" % int(info.get("patch", 0))
	return "ios-template-%s.zip" % v


## Tag and {asset name: download url} of a releases/latest answer. Tag "" when it is not one.
static func parse_release(body: String) -> Dictionary:
	# Not JSON.parse_string: that one prints an error for a body that is not JSON.
	var json := JSON.new()
	var data: Variant = json.data if json.parse(body) == OK else null
	if not data is Dictionary:
		return {"tag": "", "assets": {}}
	var assets := {}
	var listed: Variant = data.get("assets", [])
	if listed is Array:
		for asset in listed:
			if asset is Dictionary:
				assets[str(asset.get("name", ""))] = str(asset.get("browser_download_url", ""))
	return {"tag": str(data.get("tag_name", "")), "assets": assets}


## Check (or use the cached answer), then install when the release is newer.
func run() -> void:
	if _busy:
		return
	_busy = true
	await _run()
	_busy = false


func _run() -> void:
	var now := int(Time.get_unix_time_from_system())
	var state := _load_state()
	var settings := EditorInterface.get_editor_settings()
	if _due or round_open(state, _started()):
		var res := await _request(API_LATEST, "")
		if not res.is_empty():
			var rel := parse_release((res.body as PackedByteArray).get_string_from_utf8())
			if str(rel.tag) != "":
				var changes := ConfigFile.new()
				changes.set_value(REPO, "checked", now)
				changes.set_value(REPO, "tag", rel.tag)
				changes.set_value(REPO, "assets", rel.assets)
				_save_state(changes)
				state = _load_state()
				# A fresh answer: a release that failed to install may be tried again.
				settings.set_project_metadata("haptics", "update_failed", "")
	var tag := str(state.get_value(REPO, "tag", ""))
	var assets: Variant = state.get_value(REPO, "assets", {})
	if tag == "" or not assets is Dictionary or compare_versions(tag, current_version()) <= 0:
		return
	if str(settings.get_project_metadata("haptics", "update_failed", "")) == tag:
		return
	var err := await _install(tag.trim_prefix("v"), assets)
	if err == "":
		print("[Haptics] updated to %s (a loaded library is replaced at the next editor start)" % tag.trim_prefix("v"))
	else:
		settings.set_project_metadata("haptics", "update_failed", tag)
		push_warning("[Haptics] auto update to %s failed: %s. Tried again after the next update check." % [
				tag.trim_prefix("v"), err])


## Downloads what this project uses, then replaces the folders. "" on success, else the error.
func _install(version: String, assets: Dictionary) -> String:
	var url := str(assets.get("haptics-%s.zip" % version, ""))
	if url == "":
		return "the release has no haptics-%s.zip" % version
	var tmp := EditorInterface.get_editor_paths().get_cache_dir()
	var main_zip := tmp.path_join("haptics_update.zip")
	var ios_zip := ""
	if (await _request(url, main_zip)).is_empty():
		return "download failed"
	var ios_root := ProjectSettings.globalize_path(IOS_DIR)
	if DirAccess.dir_exists_absolute(ios_root):
		var ios_name := ios_asset_name(Engine.get_version_info())
		var ios_url := str(assets.get(ios_name, ""))
		if ios_url == "":
			print_verbose("[Haptics] the release has no ", ios_name, ": iOS plugin left as it is")
		else:
			ios_zip = tmp.path_join("haptics_update_ios.zip")
			if (await _request(ios_url, ios_zip)).is_empty():
				DirAccess.remove_absolute(main_zip)
				return "download failed (" + ios_name + ")"
	var err := apply(main_zip, ios_zip, ProjectSettings.globalize_path(ADDON_DIR),
			ProjectSettings.globalize_path(TRIGGERS_DIR), ios_root)
	DirAccess.remove_absolute(main_zip)
	if ios_zip != "":
		DirAccess.remove_absolute(ios_zip)
	return err


## Replaces the folders (absolute paths) from the downloaded zips. triggers_root is skipped when it
## does not exist, the iOS folder when ios_zip is "". Both zips are checked before anything is
## written, and plugin.cfg (the installed version) is written last: an update that stops half way
## is installed again. "" on success, else the error.
static func apply(main_zip: String, ios_zip: String, addon_root: String, triggers_root: String,
		ios_root: String) -> String:
	var zip := ZIPReader.new()
	if zip.open(main_zip) != OK:
		return "cannot open the zip"
	var files := zip.get_files()
	zip.close()
	if not files.has(ADDON_PREFIX + "plugin.cfg"):
		return "no " + ADDON_PREFIX + "plugin.cfg in the zip"
	if ios_zip != "":
		if zip.open(ios_zip) != OK:
			return "cannot open the iOS zip"
		var ios_files := zip.get_files()
		zip.close()
		if not ios_files.has(IOS_PREFIX + "haptics.gdip"):
			return "no " + IOS_PREFIX + "haptics.gdip in the iOS zip"
	var err := ""
	if DirAccess.dir_exists_absolute(triggers_root):
		err = extract(main_zip, TRIGGERS_PREFIX, triggers_root, "")
	if err == "" and ios_zip != "":
		err = extract(ios_zip, IOS_PREFIX, ios_root, "")
	if err == "":
		err = extract(main_zip, ADDON_PREFIX, addon_root, "plugin.cfg")
	return err


## Writes the zip entries under prefix into root (an absolute folder) and deletes the files of root
## the zip no longer has. Kept: `<file>.uid` / `<file>.import` of a file the zip has, and `.old`
## files (see write_file). `last` (a path relative to root) is written after everything else. A zip
## with no entry under prefix changes nothing. "" on success, else the error.
static func extract(zip_path: String, prefix: String, root: String, last: String) -> String:
	var zip := ZIPReader.new()
	if zip.open(zip_path) != OK:
		return "cannot open the zip"
	var files := {}
	for f in zip.get_files():
		if f.begins_with(prefix) and not f.ends_with("/"):
			files[f.trim_prefix(prefix)] = true
	if files.is_empty():
		zip.close()
		return "no " + prefix + " in the zip"
	var order: Array = files.keys()
	if files.has(last):
		order.erase(last)
		order.append(last)
	for rel: String in order:
		var path := root.path_join(rel)
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		if not write_file(path, zip.read_file(prefix + rel)):
			zip.close()
			return "cannot write " + rel
	zip.close()
	for rel in _list_files(root, ""):
		if files.has(rel) or rel.ends_with(".old"):
			continue
		if (rel.ends_with(".uid") or rel.ends_with(".import")) and files.has(rel.get_basename()):
			continue
		DirAccess.remove_absolute(root.path_join(rel))
	return ""


## Writes data to path. A file that cannot be overwritten (a library the editor has loaded, on
## Windows) is renamed to `<name>.old` first: a loaded file can be renamed, and remove_old() deletes
## it at a later editor start.
static func write_file(path: String, data: PackedByteArray) -> bool:
	if _store(path, data):
		return true
	var old := path + ".old"
	DirAccess.remove_absolute(old)
	if DirAccess.rename_absolute(path, old) != OK:
		return false
	if _store(path, data):
		return true
	DirAccess.rename_absolute(old, path)
	return false


static func _store(path: String, data: PackedByteArray) -> bool:
	var fa := FileAccess.open(path, FileAccess.WRITE)
	if fa == null:
		return false
	fa.store_buffer(data)
	fa.close()
	# Read back: with the editor's safe save the swap happens in close(), which reports nothing.
	return FileAccess.get_file_as_bytes(path) == data


## Deletes the `.old` files write_file() left under root. One still loaded stays for a later start.
static func remove_old(root: String) -> void:
	for rel in _list_files(root, ""):
		if rel.ends_with(".old"):
			DirAccess.remove_absolute(root.path_join(rel))


static func _list_files(root: String, sub: String) -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(root.path_join(sub))
	if d == null:
		return out
	for f in d.get_files():
		out.append(sub.path_join(f) if sub != "" else f)
	for dir in d.get_directories():
		out.append_array(_list_files(root, sub.path_join(dir) if sub != "" else dir))
	return out


## GET with an HTTPRequest child. Returns {code, body} or {} on failure. download_file: write the
## body there instead.
func _request(url: String, download_file: String) -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = 30.0 if download_file == "" else 300.0
	if download_file != "":
		req.download_file = download_file
	add_child(req)
	var headers := PackedStringArray(["User-Agent: godot-haptics-updater",
			"Accept: application/vnd.github+json" if download_file == "" else "Accept: application/octet-stream"])
	if req.request(url, headers) != OK:
		req.queue_free()
		return {}
	var r: Array = await req.request_completed
	req.queue_free()
	if r[0] != HTTPRequest.RESULT_SUCCESS or r[1] != 200:
		print_verbose("[Haptics] request failed: ", url, " result ", r[0], " code ", r[1])
		return {}
	return {"code": r[1], "body": r[3]}
