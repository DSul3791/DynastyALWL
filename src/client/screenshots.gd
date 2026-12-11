extends RefCounted
# F12 takes three screenshots 750 ms apart into the player's Pictures folder (Dave 11 Dec 2026, QA #131, R-UI-SCREENSHOTS):
# Dynasty_screenshot_<date time stamp>_01.png, _02, _03. One burst at a time.
# Shift+F12 (Dave 11 Dec 2026, R-UI-SCREENSHOTS): one shot with the diagnostic text on the screen (the HUD line and the debug details), saved
# the same way and put on the clipboard, then the screen goes back as it was.
const SHOTS := 3
const GAP_S := 0.75

static var _busy: bool = false


# Takes the burst from `node`'s viewport; `said` (text) -> void tells the player where they went. Returns at once (the shots follow).
static func burst(node: Node, said: Callable = Callable()) -> void:
	if _busy or node == null or not node.is_inside_tree():
		return

	_busy = true
	var folder: String = OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)

	if folder == "":
		folder = OS.get_user_data_dir()

	var stamp: String = Time.get_datetime_string_from_system().replace("T", "_").replace(":", "-")
	var saved: int = 0

	for k in SHOTS:
		await RenderingServer.frame_post_draw

		if not is_instance_valid(node) or not node.is_inside_tree():
			break   # the scene was freed mid-burst (quit to the menu): stop, and free the key again below

		var image: Image = node.get_viewport().get_texture().get_image()

		if image != null and image.save_png(folder.path_join("Dynasty_screenshot_%s_%02d.png" % [stamp, k + 1])) == OK:
			saved += 1

		if k < SHOTS - 1:
			await (Engine.get_main_loop() as SceneTree).create_timer(GAP_S).timeout   # the tree outlives the scene, so the wait never errors

	_busy = false

	if said.is_valid() and is_instance_valid(node):
		said.call("Saved %d screenshots to %s" % [saved, folder] if saved > 0 else "The screenshots could not be saved")


# One diagnostic shot from `client` (terrain_client: `hud` Label, `debug_hud`): both shown for the shot, then put back. The image goes to the
# clipboard where this Godot can do that (DisplayServer.clipboard_set_image), else the diagnostic text and the file path do.
static func diagnostic(client: Node, said: Callable = Callable()) -> void:
	if _busy or client == null or not client.is_inside_tree():
		return

	_busy = true
	var hud: Label = client.get("hud")
	var details = client.get("debug_hud")
	var hud_was: bool = hud.visible
	var details_was: bool = bool(details.enabled)
	hud.visible = true
	details.enabled = true
	await client.get_tree().process_frame   # _process writes the HUD text with the details in it
	await client.get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path: String = ""
	var text: String = ""

	if is_instance_valid(client) and client.is_inside_tree():
		text = hud.text
		var folder: String = OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)

		if folder == "":
			folder = OS.get_user_data_dir()

		var image: Image = client.get_viewport().get_texture().get_image()
		var file: String = folder.path_join("Dynasty_screenshot_%s_01.png" % Time.get_datetime_string_from_system().replace("T", "_").replace(":", "-"))

		if image != null and image.save_png(file) == OK:
			path = file

		DisplayServer.clipboard_set("%s\n%s" % [path if path != "" else "(not saved)", text])   # the text first: the helper replaces it with the picture when it works

		if path != "":
			_image_to_clipboard(path)

		hud.visible = hud_was
		details.enabled = details_was

	_busy = false

	if said.is_valid():
		said.call("Screen shot saved to Pictures and the Clipboard. Please submit it to Dev." if path != "" else "The screenshot could not be saved")


# Puts the saved PNG on the system clipboard as a picture (Dave 11 Dec 2026: "it needs to get the picture"). Godot 4 can only put text there, so a
# small hidden helper does it: PowerShell on Windows, osascript on macOS, xclip or wl-copy on Linux. When no helper starts, the text put there first stays.
static func _image_to_clipboard(path: String) -> void:
	var inner: String = path

	for q in ["'", "\u2018", "\u2019", "\u201a", "\u201b"]:
		inner = inner.replace(q, q + q)   # PowerShell single quotes (it also reads the curly ones as quotes): a quote inside is doubled

	var quoted: String = "'" + inner + "'"
	match OS.get_name():
		"Windows":
			OS.create_process("powershell.exe", ["-NoProfile", "-STA", "-WindowStyle", "Hidden", "-Command",
				"Add-Type -AssemblyName System.Windows.Forms,System.Drawing; $i = [System.Drawing.Image]::FromFile(%s); [System.Windows.Forms.Clipboard]::SetImage($i); $i.Dispose()" % quoted])
		"macOS":
			OS.create_process("osascript", ["-e", "set the clipboard to (read (POSIX file \"%s\") as «class PNGf»)" % path.replace("\\", "\\\\").replace("\"", "")])
		"Linux", "FreeBSD":
			var sh_path: String = "'" + path.replace("'", "'\\''") + "'"
			var copy: String = "wl-copy --type image/png < %s 2>/dev/null || xclip -selection clipboard -t image/png -i %s" if OS.has_environment("WAYLAND_DISPLAY") else "xclip -selection clipboard -t image/png -i %s 2>/dev/null || wl-copy --type image/png < %s"
			OS.create_process("sh", ["-c", copy % [sh_path, sh_path]])
