extends Control

# Auto-update (Dave 11 Dec 2026: players "want the game to say there is an update please wait.... then have the game download it,
# install it and launch itself"). The first page of a stamped Windows client-only build, once per launch (launcher.gd _client_pages):
# asks the testers' site for /latest.json (tools/make_testplayers_site.ps1 writes it). A newer build: download its zip, check its SHA-256,
# unzip it with Windows' own tar.exe, start the installer silently into this game's folder (the folder the player chose) with /relaunch=1
# (deploy/client/dynasty.iss starts the game again after a silent install that asks it), and quit. Anything else, or any failure: on to
# the title page as before; the join screen still names an old build.
# After the restart into the newer build: a window with the site's whole update history (/history.json, tools/make_history_page.py),
# the name of who reported each item first in column 1 (Dave 11 Dec 2026: "so they get invested looking for their contributions"). Once.
# Models pack (Dave 15 Dec 2026: models out of the installer, "have our game download it"; players never unzip anything): the 3D models
# are in Dynasty_models.pck beside Dynasty.exe, not in the installer (Inno Setup's single-file limit is 2 GB). When latest.json names this
# build's pack and its SHA-256 differs from the note beside the game, this page downloads it, checks it and puts it in place; the launcher
# mounts it before any other page (mount_models). Without it the game still runs with the built looks (model_files.gd).
# shortcut: the site is the official server's host over https (client_config.json "official"); revisit if the site moves off that host.

const BuildStamp := preload("res://src/shared/build_stamp.gd")
const ServerList := preload("res://src/client/server_list.gd")
const CHECK_TIMEOUT_S := 8.0
const DOWNLOAD_TIMEOUT_S := 3600.0   # a stalled download ends in the failure line, not in a page that waits for ever
const DIR := "user://update"
const FROM_NOTE := "user://update_from.json"   # {"from": build}: written just before the installer starts; read once after the restart
const MODELS := "Dynasty_models.pck"           # beside Dynasty.exe (tools/make_release.ps1 makes it, make_testplayers_site.ps1 puts it on the site)
const MODELS_NOTE := "Dynasty_models.sha256"   # the SHA-256 of the pack in place, so an update with the same models downloads nothing

var _label: Label
var _http: HTTPRequest
var _site: String = ""
var _what: String = ""   # what is being downloaded, for the progress line
var _head: String = "An update is available. Please wait..."   # the progress line's first line


# The site's base URL from the official server "host:port" ("" when there is none).
static func site_url(official: String) -> String:
	var host: String = official.strip_edges().get_slice(":", 0)
	return "https://" + host if host != "" else ""


# latest.json text -> {"build", "zip", "sha256"} when it names a build newer than mine with a zip and hash; else {}.
static func newer(text: String, mine: int) -> Dictionary:
	var parsed: Variant = JSON.parse_string(text)

	if mine <= 0 or not parsed is Dictionary:
		return {}

	var row: Dictionary = parsed
	var build: Variant = row.get("build")
	var zip: String = str(row.get("zip", ""))
	var sha: String = str(row.get("sha256", "")).to_lower()

	if not (build is float or build is int) or int(build) <= mine or not zip.begins_with("/") or not zip.ends_with(".zip") or ".." in zip:
		return {}

	if sha.length() != 64 or not sha.is_valid_hex_number():
		return {}

	return {"build": int(build), "zip": zip, "sha256": sha}


# latest.json text -> {"pck", "sha256"} for the models pack of my own build; {} when it names none, or names another build.
static func models_pack(text: String, mine: int) -> Dictionary:
	var parsed: Variant = JSON.parse_string(text)

	if mine <= 0 or not parsed is Dictionary:
		return {}

	var row: Dictionary = parsed
	var build: Variant = row.get("build")
	var pck: String = str(row.get("models", ""))
	var sha: String = str(row.get("models_sha256", "")).to_lower()

	if not (build is float or build is int) or int(build) != mine or not pck.begins_with("/") or not pck.ends_with(".pck") or ".." in pck:
		return {}

	if sha.length() != 64 or not sha.is_valid_hex_number():
		return {}

	return {"pck": pck, "sha256": sha}


# Mounts the models pack beside the game, once a run. False when there is none: an editor run, the server, a pack not downloaded yet.
static func mount_models() -> bool:
	if Engine.has_meta("models_mounted"):
		return true

	var path: String = OS.get_executable_path().get_base_dir().path_join(MODELS)
	var whole: bool = FileAccess.get_file_as_string(path.get_base_dir().path_join(MODELS_NOTE)).strip_edges().length() == 64   # the note is written only after the hash check

	if OS.has_feature("editor") or not whole or not FileAccess.file_exists(path) or not ProjectSettings.load_resource_pack(path, false):
		return false

	Engine.set_meta("models_mounted", true)   # replace_files false: the game's own pack wins on any file both hold
	print("Models pack mounted: ", path)
	return true


# history.json text -> its builds, newest first, each {"build", "date", "note", "new_features", "fixes", "ideas"}; [] when it is not that.
static func history_builds(text: String) -> Array:
	var parsed: Variant = JSON.parse_string(text)

	if not parsed is Dictionary or not (parsed as Dictionary).get("builds") is Array:
		return []

	var out: Array = []

	for row: Variant in (parsed as Dictionary)["builds"]:
		if row is Dictionary and ((row as Dictionary).get("fixes") is Array or (row as Dictionary).get("ideas") is Array or (row as Dictionary).get("new_features") is Array):
			out.append(row)

	return out


# The installer's arguments: silent with its progress window shown (QA #154: with /VERYSILENT nothing showed between the game closing and
# starting again, and players thought it had stopped), into this game's folder, then start the game again.
static func installer_args(game_dir: String) -> PackedStringArray:
	return PackedStringArray(["/SILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/DIR=" + game_dir.replace("/", "\\"), "/relaunch=1"])


# Only a stamped Windows release build with an official server checks; an editor run, a test run or another OS never does.
static func should_check() -> bool:
	return OS.get_name() == "Windows" and BuildStamp.stamped_build() > 0 and not AppConfig.has_flag("test") and site_url(ServerList.official()) != ""


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var back := ColorRect.new()
	back.color = Color(0.06, 0.05, 0.04)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 28)
	add_child(_label)
	_http = HTTPRequest.new()
	add_child(_http)
	_run.call_deferred()


func _run() -> void:
	_site = site_url(ServerList.official())
	_clear_dir()
	await _history_after_update()
	_http.timeout = CHECK_TIMEOUT_S
	_label.text = ""

	if _http.request(_site + "/latest.json") != OK:
		_carry_on("no request")
		return

	var got: Array = await _http.request_completed

	if int(got[0]) != HTTPRequest.RESULT_SUCCESS or int(got[1]) != 200:
		_carry_on("latest.json result %d, code %d" % [int(got[0]), int(got[1])])
		return

	var mine: int = BuildStamp.stamped_build()
	var text: String = (got[3] as PackedByteArray).get_string_from_utf8()
	var latest: Dictionary = newer(text, mine)

	if latest.is_empty():
		var why: String = await _models(models_pack(text, mine))

		if why != "":
			_fail(why)
		else:
			_carry_on("no newer build than %d" % mine)

		return

	_label.text = "An update is available. Please wait..."
	var zip_path: String = ProjectSettings.globalize_path(DIR).path_join(str(latest["zip"]).get_file())
	_http.timeout = DOWNLOAD_TIMEOUT_S
	_http.download_file = zip_path
	_http.download_chunk_size = 1 << 20   # 64 KB a frame (the default) is about 4 MB/s at 60 fps; a 1 MB read takes the line speed

	if _http.request(_site + str(latest["zip"])) != OK:
		_fail("the download did not start")
		return

	_what = "Downloading build %d" % int(latest["build"])
	got = await _http.request_completed
	_what = ""

	if int(got[0]) != HTTPRequest.RESULT_SUCCESS or int(got[1]) != 200:
		_fail("download result %d, code %d" % [int(got[0]), int(got[1])])
		return

	_label.text = "An update is available. Please wait...\nChecking the download"
	var digest: String = await _sha256(zip_path)

	if digest != str(latest["sha256"]):
		_fail("the download is damaged")
		return

	_label.text = "An update is available. Please wait...\nUnpacking"
	var unzip := Thread.new()
	unzip.start(_unzip.bind(zip_path))

	while unzip.is_alive():
		await get_tree().create_timer(0.25).timeout

	var code: int = unzip.wait_to_finish()
	DirAccess.remove_absolute(zip_path)
	var setup: String = _find_setup()

	if code != 0 or setup == "":
		_fail("unpacking failed (tar exit %d)" % code)
		return

	_label.text = "An update is available. Please wait...\nInstalling build %d. The game closes, the installer shows its progress, and then the game starts again by itself. This can take a minute." % int(latest["build"])
	await get_tree().create_timer(1.0).timeout
	var note: FileAccess = FileAccess.open(FROM_NOTE, FileAccess.WRITE)

	if note != null:
		note.store_string(JSON.stringify({"from": mine}))
		note.close()

	var pid: int = OS.create_process(setup, installer_args(OS.get_executable_path().get_base_dir()))

	if pid <= 0:
		_fail("the installer did not start")
		return

	print("Update: installer started (process %d) for build %d; quitting" % [pid, int(latest["build"])])
	get_tree().quit()   # the installer also closes this game if it is still running (dynasty.iss CloseApplications)


# Downloads this build's models pack when the one beside the game is missing or different. Returns "" or what went wrong.
func _models(pack: Dictionary) -> String:
	var dir: String = OS.get_executable_path().get_base_dir()
	var path: String = dir.path_join(MODELS)
	var note: String = dir.path_join(MODELS_NOTE)

	if pack.is_empty() or (FileAccess.file_exists(path) and FileAccess.get_file_as_string(note).strip_edges() == pack["sha256"]):
		return ""

	# Straight into its place, no rename (Dave 17 Dec 2026, build 13643: "could not be put in the folder" when Windows refused the rename).
	# No note until the hash is right: mount_models skips a pack without its note, and the next start downloads again.
	DirAccess.remove_absolute(note)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path + ".part")   # left by build 13643
	_head = "Downloading the game models. Please wait..."
	_label.text = _head
	_http.timeout = DOWNLOAD_TIMEOUT_S
	_http.download_file = path
	_http.download_chunk_size = 1 << 20

	if _http.request(_site + str(pack["pck"])) != OK:
		return "the models download did not start"

	_what = "Downloading"
	var got: Array = await _http.request_completed
	_what = ""
	var why: String = ""

	if int(got[0]) != HTTPRequest.RESULT_SUCCESS or int(got[1]) != 200:
		why = "models download result %d, code %d" % [int(got[0]), int(got[1])]
	else:
		_label.text = _head + "\nChecking the download"
		var digest: String = await _sha256(path)

		if digest != pack["sha256"]:
			why = "the models download is damaged"
		else:
			var file: FileAccess = FileAccess.open(note, FileAccess.WRITE)

			if file == null:
				why = "the models note could not be written in the game folder"
			else:
				file.store_string(str(pack["sha256"]))
				file.close()

	if why != "":
		DirAccess.remove_absolute(path)

	return why


# The first start after an update: the history window, closed by its button. Nothing shows when the site cannot be read.
func _history_after_update() -> void:
	if not FileAccess.file_exists(FROM_NOTE):
		return

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FROM_NOTE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FROM_NOTE))   # once only, whatever happens next

	if not parsed is Dictionary or BuildStamp.stamped_build() <= int((parsed as Dictionary).get("from", 0)):
		return

	_http.timeout = CHECK_TIMEOUT_S

	if _http.request(_site + "/history.json") != OK:
		return

	var got: Array = await _http.request_completed
	var builds: Array = history_builds((got[3] as PackedByteArray).get_string_from_utf8()) if int(got[1]) == 200 else []

	if builds.is_empty():
		return

	var close: Button = history_window(self, builds, "The game is updated to build %d. Thank you for every report!\nUpdate history - the first column is who reported it first (*Dev is the team)." % BuildStamp.stamped_build(), ALL_PARTS)
	await close.pressed
	close.get_meta("window").queue_free()


# The parts of a build the windows show: [history key, heading, word before the how]. new_features rows are plain lines.
const FEATURE_PARTS := [["new_features", "New features to try", ""], ["ideas", "Ideas put in", "How"]]
const FIX_PARTS := [["fixes", "Bug fixes", "Fix"]]
const ALL_PARTS := [["new_features", "New features to try", ""], ["fixes", "Bug fixes", "Fix"], ["ideas", "Ideas put in", "How"]]


# A centred window over `parent`: title, the builds in a scroll box (name | what - fix/how), and a Close button. Returns the button; its
# "window" meta is the node to free. Also Esc > Settings > Features list / Bug Fixes (game_menu.gd, Dave 11 Dec 2026), with `parts` picking
# what each shows. A build "next" (the build being played before its history file is renamed) shows as this build.
static func history_window(parent: Control, builds: Array, title: String, parts: Array) -> Button:
	var holder := ColorRect.new()
	holder.color = Color(0.06, 0.05, 0.04, 0.97)
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(holder)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 80
	panel.offset_top = 50
	panel.offset_right = -80
	panel.offset_bottom = -50
	holder.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	box.add_child(_text(title, 24, Color(1.0, 0.86, 0.55)))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	for row: Variant in builds:
		var build: Dictionary = row
		var number: String = str(build.get("build", "")).trim_suffix(".0")

		if number == "next":
			number = str(BuildStamp.stamped_build()) if BuildStamp.stamped_build() > 0 else "being tested"

		var header: Label = _text("Build %s   %s" % [number, str(build.get("date", ""))], 26, Color(1.0, 0.86, 0.55))
		list.add_child(header)

		if str(build.get("note", "")) != "":
			list.add_child(_text(str(build["note"]), 18, Color(0.75, 0.75, 0.75)))

		var shown: int = 0

		for part: Array in parts:
			var rows: Array = build.get(part[0], []) if build.get(part[0]) is Array else []

			if rows.is_empty():
				continue

			shown += 1
			list.add_child(_text(str(part[1]), 21, Color(0.9, 0.6, 0.5)))
			var grid := GridContainer.new()
			grid.columns = 2
			grid.add_theme_constant_override("h_separation", 24)
			grid.add_theme_constant_override("v_separation", 6)
			list.add_child(grid)

			for item: Variant in rows:
				var by: String = str((item as Dictionary).get("by", "")) if item is Dictionary else ""
				var words: String = str(item) if item is String else ""

				if item is Dictionary:
					words = "%s - %s: %s" % [str((item as Dictionary).get("what", "")), str(part[2]), str((item as Dictionary).get("how", ""))]

				if words == "":
					continue

				var name_label: Label = _text(by, 19, Color(1.0, 0.86, 0.55))
				name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
				grid.add_child(name_label)
				var what: Label = _text(words, 19, Color(0.95, 0.95, 0.92))
				what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				grid.add_child(what)

		if shown == 0:
			list.add_child(_text("None in this build.", 18, Color(0.75, 0.75, 0.75)))

	var close := Button.new()
	close.text = "Close"
	close.custom_minimum_size = Vector2(180, 44)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.add_theme_font_size_override("font_size", 22)
	box.add_child(close)
	close.set_meta("window", holder)
	close.grab_focus.call_deferred()
	return close


static func _text(words: String, font_size: int, colour: Color) -> Label:
	var label := Label.new()
	label.text = words
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", colour)
	return label


func _process(_delta: float) -> void:
	if _what != "" and _http.get_body_size() > 0:
		_label.text = "%s\n%s: %d%%" % [_head, _what, int(100.0 * _http.get_downloaded_bytes() / _http.get_body_size())]


# The file's SHA-256 in lower-case hex, read 4 MB at a time with a frame between reads.
func _sha256(path: String) -> String:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)

	if file == null:
		return ""

	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)

	while file.get_position() < file.get_length():
		ctx.update(file.get_buffer(4 << 20))
		await get_tree().process_frame

	file.close()   # Windows keeps a file open for reading from being moved or deleted
	return ctx.finish().hex_encode()


# Runs in a thread: Windows' own tar.exe (Windows 10 1803 and later) unpacks the zip beside it. Returns tar's exit code.
func _unzip(zip_path: String) -> int:
	var tar: String = OS.get_environment("SystemRoot").path_join("System32/tar.exe")
	return OS.execute(tar, PackedStringArray(["-xf", zip_path, "-C", zip_path.get_base_dir()]))


func _find_setup() -> String:
	var dir: String = ProjectSettings.globalize_path(DIR)

	for file_name in DirAccess.get_files_at(dir):
		if file_name.begins_with("DynastySetup-") and file_name.ends_with(".exe"):
			return dir.path_join(file_name)

	return ""


func _carry_on(why: String) -> void:
	print("Update: ", why, "; on to the title page")
	_clear_dir()
	Engine.set_meta("update_checked", true)
	get_tree().change_scene_to_file("res://scenes/launcher.tscn")


func _fail(why: String) -> void:
	push_warning("Update: " + why)
	_label.text = "The update did not work (%s).\nThe game tries again at the next start." % why
	await get_tree().create_timer(6.0).timeout
	_carry_on("update failed")


func _clear_dir() -> void:
	var dir: String = ProjectSettings.globalize_path(DIR)
	DirAccess.make_dir_recursive_absolute(dir)

	for file_name in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(file_name))
