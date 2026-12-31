extends SceneTree

# Stairs 2x2 (Dave 31 Dec 2026, "we need a 2x2 stairs"; /mnt/project-files/design/STAIRS_2X2_PLAN.md): each tier with Stairs has a Stairs 2x2, 2 m wide,
# 2 m deep and 2 m up, built from its blueprint, costing what the tier's 4 m Stairs cost (the same tread area), drawn by its look with eight solid steps.
# Its top end snaps to a landing 2 m up (a ceiling cell on Pillar 2 m), and a second flight on that landing snaps to the storey's ceiling edge.
#   godot --headless --path . --script res://src/worldgen/tools/test_stairs_2x2.gd

const Rules := preload("res://src/shared/placement_rules.gd")
const LookTable := preload("res://src/client/look_table.gd")
const PieceLook := preload("res://src/client/piece_look.gd")

const TIERS := [["stairs_wood", "Refined"], ["log_stairs", "Rustic"], ["stone_stairs", "Sturdy"], ["brick_stairs", "Superior"], ["engineered_stairs", "Engineered"], ["fortified_stairs", "Fortified"]]

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _solids(node: Node) -> Array:
	var out: Array = []

	for child in node.get_children():
		if child is CollisionObject3D:
			out.append(child)
		out.append_array(_solids(child))

	return out


func _init() -> void:
	var blueprints: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json"))["blueprints"]
	var structures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]
	var items: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/items.json"))["items"]
	var n: int = 0

	for t in TIERS:
		var whole: String = str(t[0])
		var id: String = whole + "_2x2"
		check(blueprints.has(id) and structures.has(id) and items.has(id), "%s: a blueprint, a structure and an item" % id)

		if not (blueprints.has(id) and structures.has(id) and items.has(id)):
			continue

		var bp: Dictionary = blueprints[id]
		var def: Dictionary = structures[id]
		check(str(bp["name"]) == "%s - Stairs 2x2" % t[1] and str(items[id]["name"]) == str(bp["name"]) and str(bp["structure"]) == id and str(bp["category"]) == str(blueprints[whole]["category"]), "%s: named %s - Stairs 2x2, beside the tier's Stairs" % [id, t[1]])
		check(int(bp["number"]) == 519 + n and int(items[id]["number"]) == 1836 + n and int(def["state"]) == 647 + n, "%s: numbers %d, %d and %d" % [id, 519 + n, 1836 + n, 647 + n])
		check(JSON.stringify(bp["cost"]) == JSON.stringify(blueprints[whole]["cost"]) and int(bp["hammer"]) == int(blueprints[whole]["hammer"]), "%s: costs what %s costs (8 treads of 2 m = 16 of 1 m)" % [id, str(blueprints[whole]["name"])])
		check(bool(def["floor_grid"]) and float(def["footprint_x"]) == 2.0 and float(def["footprint_z"]) == 2.0 and float(def["height_m"]) == 2.0 and str(def["kit"]) == id and str(def["item"]) == id, "%s: a stairs 2 m wide, 2 m deep, 2 m up" % id)
		check(LookTable.has_look(str(def["look"])), "%s: its look '%s' is in the look table" % [id, str(def["look"])])
		n += 1

	check(n == 6, "six tiers have a Stairs 2x2 (%d)" % n)

	# The looks: eight solid steps across the 2 m; the 4 m flights keep sixteen 1 m steps.
	for kind in ["log", "stone", "brick", "concrete"]:
		var wide: Node3D = PieceLook.tier_stairs(kind, 2.0, 8)
		check(_solids(wide).size() == 8, "tier_stairs %s 2x2: eight solid steps (%d)" % [kind, _solids(wide).size()])
		var old: Node3D = PieceLook.tier_stairs(kind)
		check(_solids(old).size() == 16, "tier_stairs %s: the 4 m flight keeps sixteen steps (%d)" % [kind, _solids(old).size()])
		wide.free()
		old.free()

	var plank: Node3D = PieceLook.stairs(2.0, 8)
	check(_solids(plank).size() == 8, "Refined stairs 2x2: eight solid steps (%d)" % _solids(plank).size())
	plank.free()

	# The snap (R-BUILD-STAIR-TOP): from the ground the top end meets the edge of a ceiling cell 2 m up (on Pillar 2 m); the flight is 2 m wide, so it
	# fills the cell's edge (x on the cell's middle).
	var cfg: Dictionary = Rules.load_config()
	var ceiling: int = int(cfg["structures"]["floor_section"]["state"])
	var landing: Array = [{"pos": Vector3(400.0, 12.3, 397.0), "state": ceiling, "yaw": 0.0}]
	var up: Array = Rules.snap(cfg, "log_stairs_2x2", Vector3(400.3, 10.0, 399.4), 0, landing)
	check(int(up[1]) == 0 and (up[0] as Vector3).is_equal_approx(Vector3(400.0, 10.0, 399.0)), "from the ground the top end meets the landing's edge 2 m up (%s)" % str(up))
	var again: Array = Rules.snap(cfg, "log_stairs_2x2", up[0], int(up[1]), landing)
	check((again[0] as Vector3).is_equal_approx(up[0]) and int(again[1]) == int(up[1]), "and it stays when snapped again (%s)" % str(again))
	var full: Array = Rules.snap(cfg, "log_stairs_2x2", Vector3(400.3, 10.0, 399.4), 0, [{"pos": Vector3(400.0, 14.3, 397.0), "state": ceiling, "yaw": 0.0}])
	check(not (full[0] as Vector3).is_equal_approx(Vector3(400.0, 10.0, 399.0)), "a ceiling a full storey up is no landing for a 2 m flight (%s)" % str(full))

	# An L-turned stair (a landing of two ceiling cells): the first flight's top meets cell A; on cell B a second flight, turned a quarter, has its foot at
	# A's side (the player steps off A onto its first step) and its top on the edge of the storey's ceiling 2 m higher. One cell alone is no landing to turn on:
	# the second flight would fill it.
	var turned: Array = [landing[0], {"pos": Vector3(402.0, 12.3, 397.0), "state": ceiling, "yaw": 0.0}, {"pos": Vector3(404.0, 14.3, 397.0), "state": ceiling, "yaw": 0.0}]
	var top_y: float = 12.3 + Rules.CEILING_TOP_M
	var second: Array = Rules.snap(cfg, "log_stairs_2x2", Vector3(401.8, top_y, 397.3), 270, turned)
	check(bool(second[2]) and int(second[1]) == 270 and (second[0] as Vector3).is_equal_approx(Vector3(402.0, top_y, 397.0)), "a second flight on landing cell B climbs to the upper ceiling's edge (%s)" % str(second))

	# A landing on Pillar 2 m at its corners (ceiling_on_pillars): the 2 m flight's corners touch the two pillars on its edge; that is no clash.
	# A pillar whose middle stands inside the flight still is.
	var pillar: int = int(cfg["structures"]["log_pillar_2m"]["state"])
	var on_pillars: Array = landing + [{"pos": Vector3(399.0, 10.3, 398.0), "state": pillar, "yaw": 0.0}, {"pos": Vector3(401.0, 10.3, 398.0), "state": pillar, "yaw": 0.0}]
	check(Rules.blocked(cfg, "log_stairs_2x2", Vector3(400.0, 10.3, 399.0), on_pillars) == "", "a flight up to a landing on corner pillars is free (%s)" % Rules.blocked(cfg, "log_stairs_2x2", Vector3(400.0, 10.3, 399.0), on_pillars))
	check(Rules.blocked(cfg, "log_stairs_2x2", Vector3(400.0, 10.3, 399.0), [{"pos": Vector3(400.0, 10.3, 399.0), "state": pillar, "yaw": 0.0}]) == "overlap", "a pillar in the middle of the flight still blocks it")
	var flight: Array = [{"pos": Vector3(400.0, 10.3, 399.0), "state": int(cfg["structures"]["log_stairs_2x2"]["state"]), "yaw": 0.0}]
	check(Rules.blocked(cfg, "log_pillar_2m", Vector3(401.0, 10.3, 398.0), flight) == "", "a pillar put at a standing flight's corner is free (%s)" % Rules.blocked(cfg, "log_pillar_2m", Vector3(401.0, 10.3, 398.0), flight))
	check(Rules.blocked(cfg, "log_pillar_2m", Vector3(400.0, 10.3, 399.0), flight) == "overlap", "a pillar put in a standing flight's middle is blocked")

	print("stairs 2x2: %d failures" % failures)
	quit(1 if failures > 0 else 0)
