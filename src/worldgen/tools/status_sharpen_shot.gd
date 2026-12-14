extends SceneTree

# Pictures of the status strip's Sharpening symbol (Dave 14 Dec 2026: "there should be an icon on the left panel") for the Lane A look check:
# needs a renderer (not --headless). Over a plain day-coloured background at 1280x720, the strip as the game builds it (status_icons.gd,
# data/ui/status_strip.json) shows Sharpening at 37% beside a low-water symbol. Saved as user://status_sharpen_full.png and a 4x crop of the
# strip, user://status_sharpen_zoom.png; the paths are printed.
#   godot --path . --script res://src/worldgen/tools/status_sharpen_shot.gd

const StatusIcons := preload("res://src/client/status_icons.gd")


func _init() -> void:
	root.size = Vector2i(1280, 720)
	var back: ColorRect = ColorRect.new()
	back.color = Color(0.42, 0.55, 0.38)   # about the colour of a grassy day scene
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(back)
	var strip = StatusIcons.new()
	root.add_child(strip)
	strip.add("sharpen", func() -> Dictionary: return {"value": "37%", "vars": {"n": 37, "tool": "bronze axe", "where": "on your whetstone"}})
	strip.add("thirst", func() -> Dictionary: return {"value": "8%", "tone": 1, "vars": {"n": 8}})
	strip.tick(0.0, true)
	_run.call_deferred(strip)


func _run(strip) -> void:
	for _i in 3:
		await process_frame

	var image: Image = root.get_texture().get_image()
	var path: String = "user://status_sharpen_full.png"
	image.save_png(path)
	print("status_sharpen_shot: ", ProjectSettings.globalize_path(path), " shown ", str(strip.shown()), " hover: ", strip.tip_of("sharpen"))
	var area: Rect2i = Rect2i(Vector2i(strip.global_position) - Vector2i(8, 24), Vector2i(strip.size) + Vector2i(16, 32)).intersection(Rect2i(Vector2i.ZERO, image.get_size()))

	if area.size.x > 0 and area.size.y > 0:
		var zoom: Image = image.get_region(area)
		zoom.resize(area.size.x * 4, area.size.y * 4, Image.INTERPOLATE_NEAREST)
		path = "user://status_sharpen_zoom.png"
		zoom.save_png(path)
		print("status_sharpen_shot: ", ProjectSettings.globalize_path(path))

	quit(0)
