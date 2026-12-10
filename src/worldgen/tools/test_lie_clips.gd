extends SceneTree

# QA #98 (TINY, build 12155): lying down, the body stayed standing while it moved at the crawl. Every player body the creator offers must hold the clips
# lying plays (avatar_driver.gd: "prone" still, "crawl" and "crawl_back" moving, "lie" at rest); a body without them never leaves its standing clip.
# Needs the model files (Lane A).
#   godot --headless --path . --script res://src/worldgen/tools/test_lie_clips.gd
const Body := preload("res://src/client/character/dynasty_body.gd")
const BodyModels := preload("res://src/client/character/body_models.gd")

var _fails: int = 0


func _init() -> void:
	var seen: int = 0

	for id in BodyModels.ids():
		var row: Dictionary = BodyModels.MODELS.get(id, {})

		if bool(row.get("retired", false)) or bool(row.get("npc", false)) or not Body.available(str(id)):
			print("skip ", id)
			continue

		var body: Node3D = Body.new(str(id))
		root.add_child(body)
		await process_frame
		var player: AnimationPlayer = body.animation_player
		var missing: Array = ["prone", "crawl", "crawl_back", "lie"].filter(func(c): return player == null or not player.has_animation(c))
		seen += 1

		if not missing.is_empty() or str(body.model) != str(id):
			_fails += 1
			print("FAIL %s (wears %s) lacks %s" % [id, body.model, str(missing)])
		else:
			print("ok   %s" % id)

		body.free()

	if seen == 0:
		_fails += 1
		print("FAIL no body model available (the model files are missing)")

	print("lie clips: %d bodies, %d failures" % [seen, _fails])
	quit(1 if _fails > 0 else 0)
