extends SceneTree

# Pictures of the hurt haze (R-COMBAT-HIT-FELT; hurt_haze.gd) for the Lane A look check: needs a renderer (not --headless). Over a plain
# day-coloured background, five shots at 1280x720: health 100 (nothing), 70, 40 and 10 with no blow, and health 70 with a fresh blow from
# the left. Saved as user://hurt_haze_<name>.png; the paths are printed.
#   godot --path . --script res://src/worldgen/tools/hurt_haze_shot.gd

const HazeScript := preload("res://src/client/hurt_haze.gd")

const SHOTS := [["full", 100.0, 0.0, Vector2.ZERO], ["h70", 70.0, 0.0, Vector2.ZERO], ["h40", 40.0, 0.0, Vector2.ZERO],
		["h10", 10.0, 0.0, Vector2.ZERO], ["h70_blow_left", 70.0, 1.0, Vector2(-1.0, 0.0)], ["h100_nip_behind", 100.0, 0.5, Vector2(0.0, 1.0)]]


func _init() -> void:
	root.size = Vector2i(1280, 720)
	var back: ColorRect = ColorRect.new()
	back.color = Color(0.42, 0.55, 0.38)   # about the colour of a grassy day scene
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(back)
	var layer: CanvasLayer = CanvasLayer.new()
	root.add_child(layer)
	var haze = HazeScript.new()
	root.add_child(haze)
	haze.setup(layer)
	_run.call_deferred(haze)


func _run(haze) -> void:
	for shot in SHOTS:
		haze.set_health(float(shot[1]), 100.0)
		haze.haze = HazeScript.haze_for(float(shot[1]), 100.0)   # no easing for a still
		haze.pulse_left = 0.0

		if float(shot[2]) > 0.0:
			haze.pulse(float(shot[2]), shot[3])

		for _i in 3:
			await process_frame

		var path: String = "user://hurt_haze_%s.png" % str(shot[0])
		root.get_texture().get_image().save_png(path)
		print("hurt_haze_shot: ", ProjectSettings.globalize_path(path))

	quit(0)
