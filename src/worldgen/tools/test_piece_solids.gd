extends SceneTree

# A placed piece a player must walk round is solid on the client (physical world audit round 5, 23 Nov 2026): the Workbench and Grindstone are
# "blocks_walk" on the server but had no solid, and chests, the chopping block, the tool rack, the vice and the bellows were walked through.
# inventory_view _add_missing_solid gives such a model one box of its drawn size inside its footprint; pieces that hang on something keep none.
#   godot --headless --path . --script res://src/worldgen/tools/test_piece_solids.gd

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


# The solid boxes of a model in its own space, merged; null when it has none.
func solid_box(node: Node, xf: Transform3D = Transform3D.IDENTITY) -> Variant:
	var here: Transform3D = xf * ((node as Node3D).transform if node is Node3D else Transform3D.IDENTITY)
	var found: Variant = null

	if node is CollisionShape3D and (node as CollisionShape3D).shape is BoxShape3D:
		var size: Vector3 = ((node as CollisionShape3D).shape as BoxShape3D).size
		found = here * AABB(-size * 0.5, size)

	for child in node.get_children():
		var sub: Variant = solid_box(child, here)

		if sub != null:
			found = sub if found == null else (found as AABB).merge(sub)

	return found


func _init() -> void:
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))
	var view = load("res://src/client/inventory_view.gd").new()
	var bare: PackedStringArray = PackedStringArray()

	for kind in cfg["structures"]:
		var def: Dictionary = cfg["structures"][kind]

		if not def.has("state") or not bool(def.get("blocks_walk", false)):
			continue

		var model: Node3D = view._model_for_state(int(def["state"]), {})

		if model != null and not view._has_solid(model):
			bare.append(kind)

		if model != null:
			model.free()

	check(bare.is_empty(), "every piece that blocks the way on the server is solid on the client (%s)" % ", ".join(bare))

	for kind in ["workbench", "grindstone", "chest", "small_chest", "fine_chest", "plank_chest", "chopping_block", "tool_rack", "vice", "bellows"]:
		var def: Dictionary = cfg["structures"][kind]
		var model: Node3D = view._model_for_state(int(def["state"]), {})
		var box: Variant = solid_box(model)
		var fits: bool = box != null

		if fits:
			var b: AABB = box
			fits = b.size.x <= float(def["footprint_x"]) + 0.01 and b.size.z <= float(def["footprint_z"]) + 0.01 and b.size.y > 0.3 and b.position.y >= -0.01   # solid_box carries the model's own scale

		check(fits, "%s: solid, inside its footprint (%s)" % [kind, str(box)])
		model.free()

	for kind in ["clay_pipe_run", "iron_pipe", "iron_tap", "copper_tap_open"]:   # no look of their own (drawn as the fallback chopping block): walk-over still
		var piece: Node3D = view._model_for_state(int(cfg["structures"][kind]["state"]), {})
		check(piece == null or not view._has_solid(piece), "%s: a pipe or tap gets no box" % kind)

		if piece != null:
			piece.free()

	# Things block where they are drawn, and their footprint is that size (coordinator 23 Nov 2026): the rock pile's stones, the Saw mill's wheel,
	# the quenching trough, the bookcase and the apothecary cabinet.
	for kind in ["rock_pile", "quenching_trough", "bookcase", "apothecary_cabinet", "saw_mill"]:
		var def: Dictionary = cfg["structures"][kind]
		var model: Node3D = view._model_for_state(int(def["state"]), {})
		var drawn: AABB = view._bounds_in(model, model)
		var box: Variant = solid_box(model)
		var wide: float = maxf(-drawn.position.x, drawn.end.x) * 2.0
		var deep: float = maxf(-drawn.position.z, drawn.end.z) * 2.0
		var covers: bool = box != null and (box as AABB).position.x <= drawn.position.x + 0.05 and (box as AABB).end.x >= drawn.end.x - 0.05 and (box as AABB).position.z <= drawn.position.z + 0.05 and (box as AABB).end.z >= drawn.end.z - 0.05
		check(covers, "%s: solid across its drawn %.2f x %.2f m (%s)" % [kind, drawn.size.x, drawn.size.z, str(box)])

		if kind != "saw_mill":   # the mill's wheel stands over the water past its footprint on purpose (needs_running_water): its footprint stays
			check(float(def["footprint_x"]) >= wide - 0.06 and float(def["footprint_z"]) >= deep - 0.06, "%s: its footprint %.2f x %.2f holds the drawn %.2f x %.2f" % [kind, float(def["footprint_x"]), float(def["footprint_z"]), wide, deep])

		model.free()

	# And every other station or piece of furniture: its solid stays inside its footprint, so nothing placed beside it is packed into it. Left out on
	# purpose: the Saw mill (its wheel stands over running water past the footprint, needs_running_water), the fireplace (drawn from its back wall
	# forward, the footprint centred on its spot) and the carts (they are pulled, not placed against things); docs/TODO.md Piece 0d.
	var wider: PackedStringArray = PackedStringArray()

	for kind in cfg["structures"]:
		var def: Dictionary = cfg["structures"][kind]

		if not def.has("state") or bool(def.get("piece", false)) or str(def.get("attach_to", "")) != "" or kind in ["saw_mill", "fireplace", "handcart", "small_log_sled", "log_sleigh", "small_wagon"]:
			continue

		var model: Node3D = view._model_for_state(int(def["state"]), {})

		if model == null:
			continue

		var box: Variant = solid_box(model)
		model.free()

		if box == null:
			continue

		var b: AABB = box

		if maxf(-b.position.x, b.end.x) * 2.0 > float(def.get("footprint_x", 0.0)) + 0.06 or maxf(-b.position.z, b.end.z) * 2.0 > float(def.get("footprint_z", 0.0)) + 0.06:
			wider.append("%s (solid %s, footprint %s x %s)" % [kind, str(b.size.snapped(Vector3.ONE * 0.01)), str(def.get("footprint_x")), str(def.get("footprint_z"))])

	check(wider.is_empty(), "every station's solid stands inside its footprint (%s)" % ", ".join(wider))

	var crane: Node3D = view._model_for_state(int(cfg["structures"]["fireplace_cooking_crane"]["state"]), {})
	check(not view._has_solid(crane), "a piece that hangs in a fireplace gets no box (it would fill the hearth)")
	crane.free()

	# The fireplace's own chimney (Dave 18 Dec 2026) is drawn on its look (on the model too: it is added after ModelFiles.dress), reaches
	# PieceLook.FIREPLACE_CHIMNEY_TOP_M, and adds no collision: the solid stays the 2.4 m hearth box, so roofs and players pass the stack.
	var hearth: Node3D = view._model_for_state(int(cfg["structures"]["fireplace"]["state"]), {})
	var hearth_box: Variant = solid_box(hearth)
	var drawn_top: float = view._bounds_in(hearth, hearth).end.y
	check(hearth.get_node_or_null("Chimney") != null and drawn_top >= 8.5, "the fireplace draws its chimney up to %.1f m" % drawn_top)
	check(hearth_box != null and (hearth_box as AABB).end.y <= 2.5, "the chimney adds no collision (solid top %.2f m)" % ((hearth_box as AABB).end.y if hearth_box != null else -1.0))
	hearth.free()
	view.free()
	print("piece solids test: %d failures" % failures)
	quit(1 if failures > 0 else 0)
