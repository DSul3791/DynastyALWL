extends RefCounted
# F12 takes three screenshots 750 ms apart into the player's Pictures folder (Dave 11 Dec 2026, QA #131, R-UI-SCREENSHOTS):
# Dynasty_screenshot_<date time stamp>_01.png, _02, _03. One burst at a time.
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
