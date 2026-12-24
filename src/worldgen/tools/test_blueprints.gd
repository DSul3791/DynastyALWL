extends SceneTree

# Hammer blueprints (data/items/blueprints.json, ACT_PLACE_BLUEPRINT): placing sets down a site and takes nothing; a hammer hit on the site
# takes the materials out of the pack (Dave 18 Nov 2026), no kit item, and a piece takes down into its materials. Old kits still place. Kit recipes are retired, not removed.
#   godot --headless --path . --script res://src/worldgen/tools/test_blueprints.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const PlacementRules := preload("res://src/shared/placement_rules.gd")
const CraftHand := preload("res://src/worldgen/tools/craft_hand.gd")   # the hand slot a craft holds its tool in (protocol 126)
const HeldTool := preload("res://src/worldgen/tools/held_tool.gd")
const LookTable := preload("res://src/client/look_table.gd")

var failures: int = 0
var items


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _give(peer: int, id: String, count: int) -> void:
	items.action(peer, Net.ACT_ADMIN_GIVE, items.table.number_of(id), 0, count, Vector3.ZERO)


func _have(peer: int, id: String) -> int:
	return items.inventory_of(peer).count_of(items.table.number_of(id))


func _clear(peer: int) -> void:
	var inv = items.inventory_of(peer)

	for slot in range(inv.slot_count):
		inv.numbers[slot] = 0
		inv.counts[slot] = 0
		inv.wear[slot] = 0


func _ids_standing(kind: String) -> Array:
	var found: Array = []

	for id in items._items:
		if items._items[id].has("struct") and str(items._items[id]["struct"]["kind"]) == kind:
			found.append(id)

	return found


# The Fortified - Gate (Kathleen's shut and open looks, #989): it needs a metal hammer (tier 3, as every Fortified piece), E opens and shuts it
# like the Palisade gate, and shut it stops animals (structures.json "blocks_walk" on the shut twin; the server grid forgets it open and takes
# it back when it shuts). The Palisade gate does the same.
func _fortified_gate_checks(live: Dictionary) -> void:
	var gate_bp: Dictionary = live["fortified_gate"]
	check(int(gate_bp.get("hammer", 1)) == 3 and int(live["log_palisade_gate"].get("hammer", 1)) == 1, "the Fortified gate needs a metal hammer (tier 3), the Palisade gate any hammer")
	var notices: Array = []
	items.send_notice = func(_p, text): notices.append(str(text))
	var spot: Vector3 = Vector3(260.0, 10.0, 262.0)
	items.report_position(1, Vector3(260.0, 10.0, 260.0))
	_clear(1)
	_give(1, "stone_hammer", 1)

	for need in gate_bp["cost"]:
		_give(1, str(need[0]), int(need[1]))

	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(gate_bp["number"]), 0, 0, spot)
	check(_ids_standing("fortified_gate").is_empty() and _have(1, "concrete") == 6, "a stone hammer cannot build the Fortified gate, and nothing is taken")
	check(notices.size() > 0 and str(notices[-1]).contains("a bronze hammer or better"), "it says which hammers can (%s)" % (str(notices[-1]) if notices.size() > 0 else "nothing said"))
	_give(1, "iron_hammer", 1)
	check(items.inventory_of(1).numbers.find(items.table.number_of("stone_hammer")) < items.inventory_of(1).numbers.find(items.table.number_of("iron_hammer")), "the stone hammer sits before the iron one on the hotbar")
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(gate_bp["number"]), 0, 0, spot)
	HeldTool.hit_site(items, HeldTool.site_of(items, "fortified_gate"))   # placing sets down a site; the hammer hit fills it
	var gates: Array = _ids_standing("fortified_gate")
	check(gates.size() == 1 and not items._items[gates[0]]["struct"].has("site") and _have(1, "concrete") == 0 and _have(1, "iron_band") == 0, "with an iron hammer on the hotbar (behind a stone one) the Fortified gate is placed, and a hammer hit fills it: it stands and its materials are taken")
	items.send_notice = Callable()

	if gates.size() != 1:
		return

	_gate_swings(gates[0], "fortified_gate", spot)
	var palisade_spot: Vector3 = Vector3(266.0, 10.0, 262.0)
	items.report_position(1, palisade_spot + Vector3(0.0, 0.0, -1.5))   # within the 6 m place reach (the swings left the player by the Fortified gate)
	items.place_piece(1, "log_palisade_gate_kit", palisade_spot)
	var palisades: Array = _ids_standing("log_palisade_gate")
	check(palisades.size() == 1, "a Palisade gate stands")

	if palisades.size() == 1:
		_gate_swings(palisades[0], "log_palisade_gate", palisade_spot)


# E opens the gate at `spot` (yaw 0: it runs along x) and shuts it again; a wolf's stride through it is stopped only while it is shut.
func _gate_swings(gate_id: int, kind: String, spot: Vector3) -> void:
	var through: Callable = func() -> bool: return items.structure_blocks_step(spot.x, spot.z - 1.0, spot.x, spot.z + 1.0, 0.3)
	items.report_position(1, spot + Vector3(0.0, 0.0, -1.5))
	check(through.call(), "%s: shut, it stops an animal" % kind)
	items.action(1, Net.ACT_USE_STRUCT, gate_id, 0, 0, Vector3.ZERO)
	check(str(items._items[gate_id]["struct"]["kind"]) == kind + "_open", "%s: E opens it" % kind)
	check(not through.call(), "%s: open, an animal walks through" % kind)
	OS.delay_msec(450)
	items.action(1, Net.ACT_USE_STRUCT, gate_id, 0, 0, Vector3.ZERO)
	check(str(items._items[gate_id]["struct"]["kind"]) == kind, "%s: E shuts it again" % kind)
	check(through.call(), "%s: shut again, it stops an animal again" % kind)
	OS.delay_msec(450)


# BUGLIST-002: a door is its own hammer blueprint costing exactly the approved recipe (master catalog s3.0); a double costs twice a single, an arched door the same as its rectangular twin; a doorway is an empty frame with no door, use or toggle.
func _cost_key(cost: Array) -> String:
	return ",".join(cost.map(func(c): return "%s:%d" % [str(c[0]), int(c[1])]))


func _scaled(cost: Array, mult: int) -> Array:
	return cost.map(func(c): return [str(c[0]), int(c[1]) * mult])


# `cost` times n / d, each amount rounded up (newWallPlan.md section 6: whole-number maths, 42 x 5/3 is 70).
func _up(cost: Array, n: int, d: int) -> Array:
	return cost.map(func(c): return [str(c[0]), maxi(ceili(float(int(c[1]) * n) / float(d)), 1)])


func _door_data_checks(live: Dictionary) -> void:
	var structures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]
	var door_cost: Dictionary = {"crude": [["stick", 50], ["twine", 100]], "rustic": [["lumber", 5]], "refined": [["hardwood_board", 6], ["iron_ingot", 1]],
		"sturdy": [["lumber", 6], ["iron_ingot", 2]], "superior": [["hardwood_board", 12], ["iron_ingot", 2], ["steel_ingot", 1]],
		"engineered": [["lumber", 12], ["iron_ingot", 4]], "fortified": [["iron_ingot", 10], ["steel_ingot", 10]]}
	var wall: Dictionary = {"crude": "thatch_wall", "rustic": "log_wall", "refined": "wall_section", "sturdy": "stone_wall", "superior": "brick_wall", "engineered": "engineered_wall", "fortified": "fortified_wall"}   # Dave 13 Nov 2026: an empty doorway frame costs the same as a wall (its tier's); a double frame fills two wall cells
	var prefix: Dictionary = {"crude": "thatch", "rustic": "log", "refined": "wood", "sturdy": "stone", "superior": "brick", "engineered": "engineered", "fortified": "fortified"}
	var single: Dictionary = {"crude": "thatch_doorway", "rustic": "log_doorway", "refined": "doorway_section", "sturdy": "stone_doorway", "superior": "brick_doorway", "engineered": "engineered_doorway", "fortified": "fortified_doorway"}
	var door_ops: Dictionary = {"": ["single", 1, 1.0], "double_": ["double", 2, 2.0], "arched_": ["single_arched", 1, 1.0], "double_arched_": ["double_arched", 2, 2.0]}
	var doors: int = 0
	for tier in door_cost:
		var hammer: int = 3 if tier == "fortified" else 1
		for op in door_ops:
			var kind: String = "%s_%sdoor" % [tier, op]
			var opening: String = str(door_ops[op][0])
			doors += 1
			check(live.has(kind) and _cost_key(live[kind]["cost"]) == _cost_key(_scaled(door_cost[tier], int(door_ops[op][1]))), "%s: costs exactly the approved door recipe (x%d)" % [kind, int(door_ops[op][1])])
			check(live.has(kind) and int(live[kind]["hammer"]) == hammer and str(live[kind]["station"]) == "" and bool(live[kind]["known"]) and str(live[kind]["category"]) == "Walls and doors", "%s: hammer %d, no station, known, Walls and doors" % [kind, hammer])
			var shut: Dictionary = structures.get(kind, {})
			var open: Dictionary = structures.get(kind + "_open", {})
			check(str(shut.get("piece_kind", "")) == "door" and str(shut.get("attach_to", "")) == "doorway" and str(shut.get("opening", "")) == opening and str(shut.get("use", "")) == "door" and str(shut.get("toggle", "")) == kind + "_open" and bool(shut.get("blocks_walk", false)) and not shut.has("variant_group"), "%s: a shut door that attaches to a %s doorway and opens with E" % [kind, opening])
			check(str(open.get("piece_kind", "")) == "door" and str(open.get("opening", "")) == opening and str(open.get("toggle", "")) == kind and not open.has("blocks_walk") and not open.has("variant_group") and int(open.get("state", 0)) == int(shut.get("state", -9)) + 1 and str(open.get("item", "")) == kind, "%s_open: the open twin, walkable, same item" % kind)
			check(is_equal_approx(float(shut.get("footprint_x", 0.0)), float(door_ops[op][2])) and is_equal_approx(float(shut.get("footprint_z", 0.0)), 0.1), "%s: leaf as wide as its opening, 0.1 m deep" % kind)
		var frames: Dictionary = {"single": single[tier], "double": "double_doorway" if tier == "refined" else prefix[tier] + "_double_doorway",
			"single_arched": prefix[tier] + "_arched_doorway", "double_arched": prefix[tier] + "_double_arched_doorway"}
		for opening in frames:
			var fk: String = str(frames[opening])
			var mult: int = 2 if opening.begins_with("double") else 1
			check(live.has(fk) and _cost_key(live[fk]["cost"]) == _cost_key(_up(_scaled(live[wall[tier]]["cost_was"], mult), 5, 3)), "%s: frame costs its tier's old wall x%d, then 5/3 for the 4 m storey (newWallPlan.md section 6)" % [fk, mult])
			var frow: Dictionary = structures.get(fk, {})
			check(str(frow.get("opening", "")) == opening and not frow.has("use") and not frow.has("toggle") and not frow.has("blocks_walk") and not frow.has("use_pace_ms") and str(frow.get("piece_kind", "")) == "wall", "%s: an empty %s frame (no door, no use)" % [fk, opening])
			check(live.has(fk) and int(live[fk]["hammer"]) == hammer and str(live[fk]["station"]) == "", "%s: hammer as its tier's doorway, no station" % fk)
	check(doors == 28, "28 doors")
	check(not live.has("iron_doorway") and not live.has("steel_doorway") and not structures.has("iron_doorway") and not structures.has("steel_doorway"), "no Iron or Steel doorway (Dave 13 Nov 2026: there is no Iron or Steel tier)")
	var retired_states: Array = [28, 82, 84, 86, 140, 141, 142, 143, 144, 214, 224]
	var legacy: Array = []
	for kind in structures:
		var row: Variant = structures[kind]
		if typeof(row) != TYPE_DICTIONARY:
			continue
		check(not retired_states.has(int(row.get("state", -1))), "%s: state is not one of the retired door twin or metal doorway states" % kind)
		legacy.append_array(row.get("legacy_kinds", []))
	for twin in ["door_open", "log_doorway_open", "stone_doorway_open", "brick_doorway_open", "double_doorway_open", "iron_doorway", "iron_doorway_open", "steel_doorway", "steel_doorway_open", "engineered_doorway_open", "fortified_doorway_open", "thatch_doorway_open"]:
		check(not structures.has(twin) and legacy.has(twin), "%s: no row any more, a saved one loads as a standard-tier empty frame (legacy_kinds)" % twin)


# newWallPlan.md PR 1 (Dave 13 Dec 2026, D1 and D2: "a 2x2 wall", "a 2x1 wall", every tier): each tier has a Wall 2x2 (2 m tall) and a Wall 2x1 (1 m tall) next to its
# wall, its numbers in order, a look, and its cost in proportion to the tier wall's area (2.4 m high): 5/6 and 5/12, rounded up per material.
func _wall_size_checks(live: Dictionary) -> void:
	var structures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]
	var items_data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/items.json"))["items"]
	var tiers: Array = [["thatch", "thatch_wall", "Crude"], ["log", "log_wall", "Rustic"], ["wooden", "wall_section", "Refined"], ["stone", "stone_wall", "Sturdy"], ["brick", "brick_wall", "Superior"], ["engineered", "engineered_wall", "Engineered"], ["fortified", "fortified_wall", "Fortified"]]
	var n: int = 0

	for t in tiers:
		for size in [[2, 2.0, 5, 6], [1, 1.0, 5, 12]]:
			var id: String = "%s_wall_2x%d" % [t[0], size[0]]
			check(live.has(id) and structures.has(id) and items_data.has(id), "%s: a blueprint, a structure and an item" % id)

			if not (live.has(id) and structures.has(id) and items_data.has(id)):
				continue

			var row: Dictionary = live[id]
			var def: Dictionary = structures[id]
			var whole: Dictionary = live[str(t[1])]
			check(str(row["name"]) == "%s - Wall 2x%d" % [t[2], size[0]] and int(row["number"]) == 430 + n and int(items_data[id]["number"]) == 1698 + n and int(def["state"]) == 555 + n, "%s: named %s - Wall 2x%d, numbers %d, %d and %d" % [id, t[2], size[0], 430 + n, 1698 + n, 555 + n])
			check(str(def["piece_kind"]) == "wall" and float(def["height_m"]) == float(size[1]) and float(def["footprint_x"]) == 2.0 and str(def["kit"]) == id and LookTable.has_look(str(def["look"])), "%s: a 2 m wide wall %.0f m tall with a look" % [id, float(size[1])])
			check(int(row["hammer"]) == int(whole["hammer"]), "%s: the hammer its tier's wall needs" % id)
			var want: Array = _up(whole["cost_was"], int(size[2]), int(size[3]))   # from the wall's cost before the 4 m storey (cost_was), never from its new one
			check(_cost_key(row["cost"]) == _cost_key(want), "%s: costs the tier's old wall in proportion to its area, rounded up (%s, wanted %s)" % [id, JSON.stringify(row["cost"]), JSON.stringify(want)])
			n += 1

	check(n == 14, "seven tiers, two sizes (%d)" % n)


# newWallPlan.md PR 2 (Dave 13 Dec 2026, D2, D7, D8, D12): every wall, doorway, window, pillar and stair is one storey (4.0 m; the stair 4.0 m long too), at 5/3 of
# its old cost (`cost_was` keeps the old one, and `height_m_was` and `footprint_z_was` the old sizes for the saved-world step); the Wall, Window and Pillar are
# named for their size; Window 2x2, Pillar 2 m and Pillar 1 m are new for the seven tiers (numbers in order: items 1712 to 1732, blueprints 444 to 464, states 569 to 589).
func _wall_4m_checks(live: Dictionary) -> void:
	var structures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]
	var items_data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/items.json"))["items"]
	var tiers: Array = [["thatch", "Crude", "thatch_wall", "thatch_window", "thatch_pillar", ""], ["log", "Rustic", "log_wall", "log_window", "log_pillar", "log_stairs"], ["wooden", "Refined", "wall_section", "window_section", "wooden_pillar", "stairs_wood"],
		["stone", "Sturdy", "stone_wall", "stone_window", "stone_pillar", "stone_stairs"], ["brick", "Superior", "brick_wall", "brick_window", "brick_pillar", "brick_stairs"], ["engineered", "Engineered", "engineered_wall", "engineered_window", "engineered_pillar", "engineered_stairs"],
		["fortified", "Fortified", "fortified_wall", "fortified_window", "fortified_pillar", "fortified_stairs"]]
	var grown: int = 0
	var n: int = 0

	for t in tiers:
		var kinds: Array = [str(t[2]), str(t[3]), str(t[4])]

		for k in structures:
			if str(structures[k].get("piece_kind", "")) == "wall" and str(structures[k].get("opening", "")) != "" and str(structures[k].get("attach_to", "")) == "" and str(structures[k].get("opening", "")) != "barn" and (str(k).begins_with(str(t[0]) + "_") or (t[0] == "wooden" and (str(k) in ["doorway_section", "double_doorway"] or str(k).begins_with("wood_")))):
				kinds.append(str(k))   # the four doorway frames of the tier

		if str(t[5]) != "":
			kinds.append(str(t[5]))

		for k in kinds:
			var def: Dictionary = structures[k]
			var row: Dictionary = live[k]
			grown += 1
			check(float(def.get("height_m", 0.0)) == 4.0 and def.has("height_m_was"), "%s: 4.0 m tall, the old height kept as height_m_was" % k)
			check(row.has("cost_was") and _cost_key(row["cost"]) == _cost_key(_up(row["cost_was"], 5, 3)), "%s: costs 5/3 of its old cost, rounded up (%s from %s)" % [k, JSON.stringify(row["cost"]), JSON.stringify(row.get("cost_was", []))])

			if k.contains("stairs") or k == "stairs_wood":
				check(float(def["footprint_z"]) == 4.0 and float(def["footprint_z_was"]) == 2.4, "%s: a 4.0 m stair, 2.4 m before" % k)

		check(str(live[str(t[2])]["name"]) == "%s - Wall 2x4" % t[1] and str(live[str(t[3])]["name"]) == "%s - Window 2x4" % t[1] and str(live[str(t[4])]["name"]) == "%s - Pillar 4 m" % t[1], "%s: Wall 2x4, Window 2x4 and Pillar 4 m in the hammer's list (Q3, Q4 of the plan)" % t[1])
		check(str(items_data[str(t[2])]["name"]) == str(live[str(t[2])]["name"]) and str(items_data[str(t[4])]["name"]) == str(live[str(t[4])]["name"]), "%s: the items carry the hammer's names" % t[1])

		for piece in [["window_2x2", "Window 2x2", 2.0, 5, 6, 3], ["pillar_2m", "Pillar 2 m", 2.0, 5, 6, 4], ["pillar_1m", "Pillar 1 m", 1.0, 5, 12, 4]]:
			var id: String = "%s_%s" % [t[0], piece[0]]
			var src: Dictionary = live[str(t[int(piece[5])])]
			var order: int = ["window_2x2", "pillar_2m", "pillar_1m"].find(piece[0]) + 3 * n
			check(live.has(id) and structures.has(id) and items_data.has(id), "%s: a blueprint, a structure and an item" % id)

			if not (live.has(id) and structures.has(id) and items_data.has(id)):
				continue

			check(str(live[id]["name"]) == "%s - %s" % [t[1], piece[1]] and int(live[id]["number"]) == 444 + order and int(items_data[id]["number"]) == 1712 + order and int(structures[id]["state"]) == 569 + order, "%s: named %s - %s, numbers %d, %d and %d" % [id, t[1], piece[1], 444 + order, 1712 + order, 569 + order])
			check(float(structures[id]["height_m"]) == float(piece[2]) and LookTable.has_look(str(structures[id]["look"])) and str(structures[id]["kit"]) == id and not live[id].has("recipe"), "%s: %.0f m tall, a look, no kit" % [id, float(piece[2])])
			check(_cost_key(live[id]["cost"]) == _cost_key(_up(src["cost_was"], int(piece[3]), int(piece[4]))) and int(live[id]["hammer"]) == int(src["hammer"]) and str(live[id]["category"]) == str(src["category"]), "%s: costs %d/%d of the tier's old piece, its hammer and its page" % [id, int(piece[3]), int(piece[4])])

		# the gables take their share of the tier's old wall (newWallPlan.md section 6)
		var gable: String = "%s_gable" % t[0]
		check(_cost_key(live[gable]["cost"]) == _cost_key(_up(live[str(t[2])]["cost_was"], 5, 12)) and _cost_key(live[gable + "_65"]["cost"]) == _cost_key(_up(live[str(t[2])]["cost_was"], 5, 24)) and live[gable].has("cost_was"), "%s: Gable 45 costs 5/12 and Gable 65 5/24 of the tier's old wall, rounded up" % t[1])
		n += 1

	check(grown == 7 * 3 + 28 + 6, "seven walls, windows and pillars, 28 doorway frames and six stairs grew to 4 m (%d)" % grown)
<<<<<<< HEAD
	check(items_data.size() > 0 and int(JSON.parse_string(FileAccess.get_file_as_string("res://data/items/items.json"))["next_number"]) == 1834 and int(JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json"))["next_number"]) == 519, "next numbers: item 1834, blueprint 519")
=======
	check(items_data.size() > 0 and int(JSON.parse_string(FileAccess.get_file_as_string("res://data/items/items.json"))["next_number"]) == 1833 and int(JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json"))["next_number"]) == 518, "next numbers: item 1833, blueprint 518")
>>>>>>> df3fc04dfa (Food picks: hazelnut butter from roasted nuts at the quern, butter at the food table, baked apples from any apple, juice without water, berry tart)


func _init() -> void:
	var dir: String = "user://test_blueprints"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "blueprintkey1")
	items.report_position(1, Vector3(200.0, 10.0, 200.0))
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json"))
	var recipes: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/recipes.json"))["recipes"]
	var live: Dictionary = {}
	var numbers: Dictionary = {}

	# Data: each live blueprint costs what its retired kit recipe did, the recipe is retired, the number is its own.
	for id in parsed["blueprints"]:
		var row: Dictionary = parsed["blueprints"][id]
		check(not numbers.has(int(row["number"])) and int(row["number"]) < int(parsed["next_number"]), "%s: blueprint number is its own and below next_number" % id)
		numbers[int(row["number"])] = true

		if bool(row.get("retired", false)):   # the rough bed: made in the pack, placed from the pack (Dave 4 Nov 2026)
			continue

		live[id] = row
		check(items._structures.has(str(row["structure"])), "%s: names a structure" % id)

		if not row.has("recipe"):   # the clay hearth and the oven never had a kit recipe
			continue

		var recipe: Dictionary = recipes[str(row["recipe"])]
		check(bool(recipe.get("retired", false)), "%s: kit recipe %d is retired, not removed" % [id, int(recipe["number"])])
		if id != "feather_bed" and id != "canopy_bed" and not id in ["blacksmithy", "saw_mill", "plank_chest", "bench", "chair", "table", "stone_forge"]:   # the two beds used to take the bed below them as a kit; now they list its raw materials. The Smithy and Sawmill (phase 2b, master s2.7, s4 item 6) and the graded furniture rows (phase 3, master s3.5, test_furniture_grades) are re-costed by Mission 001; the Primitive smithy (stone_forge) by GOALS-REPAIR R2 (no Hide, master s2.7 item 2)
			var tier_recosted: bool = ["Rustic - ", "Refined - ", "Sturdy - ", "Superior - "].any(func(p): return str(row["name"]).begins_with(p))   # QA #84 (Dave 8 Dec 2026): tier pieces have their own materials now
			check(tier_recosted or JSON.stringify(row.get("cost_was", row["cost"])) == JSON.stringify(recipe["needs"]), "%s: cost (cost_was where a wall update raised it) equals the retired kit recipe" % id)
		# A retired kit recipe can never be learned (the recipe table skips it), so a blueprint marked unknown could never be built (fireplace, Dino S-place 2 Nov).
		check(bool(row.get("known", true)) or bool(row.get("locked", false)), "%s: known (or locked), since its kit recipe is retired and cannot be learned" % id)

	check(live.size() == 430 and live.has("clan_map") and live.has("head_mount") and live.has("fish_mount") and live.has("window_shutters_2x2") and live.has("sales_stall") and live.has("log_barn_doorway") and live.has("rustic_barn_door") and live.has("stone_triangle_roof") and live.has("fortified_triangle_roof_65") and live.has("log_triangle_foundation") and live.has("fortified_triangle_ceiling") and live.has("log_beam_12m") and live.has("log_upright_beam_2m") and live.has("log_steps") and live.has("large_bowl") and live.has("copper_pipe_plan") and live.has("copper_tap_plan") and live.has("metal_window_2x4") and live.has("metal_window_2x2") and live.has("glass_ceiling") and live.has("glass_roof") and live.has("glass_roof_65") and live.has("wooden_beehive") and live.has("window_shutters") and live.has("log_raft") and live.has("outrigged_canoe") and live.has("sap_tap") and live.has("spinning_wheel") and live.has("horse_log_sleigh") and live.has("crude_log_bridge") and live.has("rustic_log_bridge_5") and live.has("refined_board_bridge_10") and live.has("sturdy_stone_bridge_20") and live.has("thatch_gable") and live.has("fortified_gable_65") and live.has("log_sleigh") and live.has("thatch_roof_valley") and live.has("fortified_roof_valley_65") and live.has("tent") and live.has("mine_shaft") and live.has("rabbit_cage") and live.has("iron_bird_cage") and live.has("food_bowl") and live.has("crude_chicken_coop") and live.has("fortified_chicken_coop") and live.has("campfire") and not bool(live["chest"]["known"]) and bool(live["chest"]["locked"]) and not live.has("crude_chest") and live.has("wicker_basket") and not live.has("wooden_hand_pump") and not live.has("iron_hand_pump") and not live.has("iron_deep_well_pump") and live.has("grill") and live.has("cooking_pot") and live.has("griddle") and live.has("quern") and live.has("small_log_sled") and live.has("small_wagon") and live.has("sawbuck") and live.has("small_garden_plot") and live.has("large_garden_plot") and not live.has("thatch_garden_plot") and not live.has("stone_garden_plot") and not live.has("brick_garden_plot") and not live.has("wooden_pipe") and not live.has("wooden_pipe_elbow") and not live.has("wooden_pipe_tee") and not live.has("iron_pipe") and not live.has("iron_tap") and live.has("fortified_roof_corner") and live.has("primitive_well") and live.has("advanced_well") and live.has("fortified_window") and live.has("fortified_floor") and live.has("fortified_stairs") and live.has("fortified_fence") and live.has("engineered_fence") and live.has("engineered_gate") and live.has("medium_resource_bin") and live.has("large_resource_bin") and live.has("fortified_roof") and live.has("fortified_roof_65") and live.has("log_roof_65") and live.has("roof_section_65") and live.has("stone_roof_65") and live.has("brick_roof_65") and live.has("engineered_roof_65") and live.has("advanced_smithy") and live.has("improved_smelter") and live.has("thatch_roof_65") and live.has("handcart") and live.has("food_preparation_table") and live.has("fireplace_cooking_crane") and live.has("warehouse_desk") and live.has("large_wooden_chest") and live.has("grindstone") and live.has("leatherworking_table") and live.has("tailors_table") and live.has("loom") and live.has("mixer") and live.has("engineered_wall") and live.has("fortified_wall_top") and live.has("log_bench") and live.has("log_table") and live.has("log_double_bench") and live.has("log_backed_bench") and live.has("carving_station") and not live.has("log_shelf") and live.has("wooden_crate") and live.has("iron_chest") and live.has("preserving_jar") and live.has("root_cellar") and not live.has("iron_anvil") and not live.has("clay_bloomery") and live.has("smelter") and live.has("large_forge") and live.has("master_forge") and live.has("bellows") and live.has("quenching_trough") and live.has("storage_jar") and live.has("kiln") and live.has("oil_press") and live.has("raised_cistern") and live.has("stone_well") and live.has("wooden_torch_post") and live.has("iron_brazier") and live.has("double_doorway") and live.has("wooden_railing") and live.has("stone_workbench") and live.has("wooden_barrel") and live.has("stone_pillar") and live.has("brick_roof_corner") and live.has("log_foundation") and live.has("brick_window") and live.has("thatch_fence") and live.has("iron_gate") and not live.has("rough_bed") and live.has("log_wall") and live.has("stone_wall") and live.has("brick_roof") and live.has("fireplace") and live.has("log_workbench") and live.has("stone_forge") and live.has("blacksmithy") and live.has("saw_mill") and not live.has("woodworking_table") and live.has("clay_hearth") and live.has("oven") and live.has("vice"), "every placed piece is a blueprint except the pack-made rough bed and the pipes, taps and drip heads laid from the hand; the Campfire is both, made in the pack or built with the hammer (%d: 396 with the eight Rustic Beam and Post rows, Dave 19 Dec 2026; 388 with the Rustic - Steps, Dave 19 Dec 2026; 387 with the Large bowl and the plan-only Copper pipe run and Copper tap rows, Dave 19 Dec 2026; 384 with the Glass roof 45 and 65, Dave 18 Dec 2026; 382 with the Metal window 2x4, Metal window 2x2 and Glass ceiling, Dave 18 Dec 2026; 379 with the Wooden beehive, Dave 18 Dec 2026; 378 with the Window shutters, QA #173 18 Dec 2026; 356 with the 14 Wall 2x2 and Wall 2x1 pieces, newWallPlan PR 1, 14 Dec 2026; 342 with the Outrigged Canoe, Dave 13 Dec 2026; 341 with the Log raft, Dave 13 Dec 2026; 340 with the Sap tap, coordinator 13 Dec 2026; 339 with the Spinning wheel, TODO W3 13 Dec 2026; 338 with the Horse log sleigh, Dave 10 Dec 2026; 337 with the three hammer Log piles retired again, Dave 10 Dec 2026; 340 with the three Log piles, QA #123 9 Dec 2026; 297 with the Mine shaft, Dave 4 Dec 2026; 296 with the Rabbit cage and three Bird cages, Dave 4 Dec 2026; 292 with the Food bowl, Dave 2 Dec 2026; 291 with the seven Chicken coops, Dave 2 Dec 2026; 284 with the Campfire, Dave 26 Nov 2026 \"campfire both\"; 283 with the Storage barrel, Dave 22 Nov 2026; 282 without the Crude - Chest, with the Wicker - Chest hidden and locked, Dave 21 Nov 2026; 283 with the Small chest, Dave 21 Nov 2026; 282 after Dave retired the three pumps 20 Nov 2026, PLUMBING_DESIGN s10; 285 after the 19 Nov 2026 pipe rework retired the three wooden pipe blueprints, PLUMBING_DESIGN s9; 291 with the Small log sled and Small wagon, TREE_WOOD_TOOLS_DESIGN.md W-14; 283 with the Log bench, Log table, Double bench, Backed bench and Wood carving station of the 15 Nov 2026 knife list, TREE_WOOD_TOOLS_DESIGN.md W-6..W-9; 278 with the Sawbuck of TREE_WOOD_TOOLS_DESIGN.md W-4; 277 with the three gardening plot sizes for the four tier plots, Dave 14 Nov 2026)" % live.size())

	# Dave 10 Nov 2026 (docs/design/buildables_plan.md): no hammer blueprint needs a workbench near.
	_door_data_checks(live)
	_wall_size_checks(live)
	_wall_4m_checks(live)
	# QA #121 (Dave 9 Dec 2026, R-BUILD-TIER-MATERIALS): each tier keeps to its own materials; the Rustic (log cabin) pieces take planks and nails, no hardwood boards.
	check(live.keys().filter(func(k): return str(k).begins_with("log_") and str(live[k].get("name", "")).begins_with("Rustic - ") and JSON.stringify(live[k]["cost"]).contains("hardwood_board")).is_empty(), "no Rustic piece needs hardwood boards")
	# B4 (coordinator 14 Dec 2026, reading Dave's QA #84 list of 8 Dec, R-BUILD-TIER-MATERIALS): every Refined piece takes Copper nails or better, never another nail key, thatch or twine.
	check(live.values().filter(func(r): return str(r.get("name", "")).begins_with("Refined - ") and ["\"bronze_nails\"", "\"nails\"", "\"steel_nails\"", "\"thatch\"", "\"twine\""].any(func(k): return JSON.stringify([r["cost"], r.get("per_m", []), r.get("support_per_m", [])]).contains(k))).is_empty(), "every Refined piece (and a Refined bridge by the metre) takes Copper nails or better, and no thatch or twine")
	check(JSON.stringify(live["log_floor"]["cost"]) == JSON.stringify([["lumber", 12.0], ["copper_nails", 42.0]]), "the Rustic ceiling takes two logs' worth of boards, 12 Planks, and about 42 Copper nails (Dave 9 Dec 2026)")
	check(live.values().all(func(r): return str(r.get("station", "")) != "workbench"), "no hammer blueprint needs a workbench")

	# Place: a hammer, the station near at its level, every material; a short pack takes nothing. No row names a station any more, so
	# the test gives the crate one to check the rule still holds for a row that does.
	var table_bp: Dictionary = live["wooden_crate"]
	items._blueprints[int(table_bp["number"])]["station"] = "workbench"
	items._blueprints[int(table_bp["number"])]["station_level"] = 1
	var spot: Vector3 = Vector3(200.0, 10.0, 205.0)
	items.report_position(1, Vector3(200.0, 10.0, 204.0))
	_clear(1)
	var before: int = items.world_item_count()
	_give(1, "lumber", 5)
	_give(1, "nails", 8)
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(table_bp["number"]), 0, 0, spot)
	check(items.world_item_count() == before and _have(1, "lumber") == 5, "no hammer: nothing placed, nothing taken")
	_give(1, "stone_hammer", 1)
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(table_bp["number"]), 0, 0, spot)
	check(items.world_item_count() == before and _have(1, "lumber") == 5, "no workbench near: nothing placed, nothing taken")
	items.place_piece(1, "log_workbench_kit", Vector3(200.0, 10.0, 202.0))
	check(_ids_standing("log_workbench").size() == 1, "a log workbench stands (the station)")
	_clear(1)
	_give(1, "stone_hammer", 1)
	_give(1, "lumber", 4)
	_give(1, "nails", 8)
	var with_bench: int = items.world_item_count()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(table_bp["number"]), 0, 0, spot)
	check(items.world_item_count() == with_bench + 1 and _have(1, "lumber") == 4 and _have(1, "nails") == 8, "a short pack sets down a blueprint site and takes nothing (Dave 5 Nov 2026)")
	var site_id: int = _ids_standing("wooden_crate")[0]
	check(items._items[site_id]["struct"].has("site"), "the piece is a site until its materials are in")
	_give(1, "lumber", 1)
	items.action(1, Net.ACT_USE_STRUCT, site_id, 0, 0, Vector3.ZERO)
	check(items._items[site_id]["struct"].has("site") and _have(1, "lumber") == 5, "E on the site takes nothing: only the hammer fills a site (Dave 18 Nov 2026)")
	HeldTool.hit_site(items, site_id)
	check(items.world_item_count() == with_bench + 1 and _ids_standing("wooden_crate").size() == 1 and not items._items[site_id]["struct"].has("site"), "a hammer hit on the site puts the materials in and the crate stands")
	check(_have(1, "lumber") == 0 and _have(1, "nails") == 0 and _have(1, "wooden_crate_kit") == 0 and _have(1, "stone_hammer") == 1, "exactly the materials were taken, no kit item, the hammer kept")

	# A station level the bench cannot give: a row asking for level 4 (set here), the log workbench is level 2.
	var smith: Dictionary = live["blacksmithy"]
	items._blueprints[int(smith["number"])]["station"] = "workbench"
	items._blueprints[int(smith["number"])]["station_level"] = 4
	_give(1, "brick", 20)
	_give(1, "stone", 10)
	_give(1, "mortar", 4)
	var smith_before: int = items.world_item_count()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(smith["number"]), 0, 0, Vector3(204.0, 10.0, 205.0))
	check(items.world_item_count() == smith_before and _have(1, "brick") == 20 and _have(1, "stone") == 10, "a bench of too low a level places nothing and takes nothing")
	items._blueprints[int(smith["number"])]["station"] = ""
	items._blueprints[int(table_bp["number"])]["station"] = ""

	# Row hammer tier: a row asking for hammer 3 refuses the stone hammer (tier 2; the wooden hammer is retired, one tool tier ladder).
	items._blueprints[int(table_bp["number"])]["hammer"] = 3
	_give(1, "lumber", 5)
	_give(1, "nails", 8)
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(table_bp["number"]), 0, 0, Vector3(196.0, 10.0, 205.0))
	check(_ids_standing("wooden_crate").size() == 1 and _have(1, "lumber") == 5, "a row with hammer 3 refuses the stone hammer")
	items._blueprints[int(table_bp["number"])]["hammer"] = 1

	# Take down: every material back, no kit.
	items.action(1, Net.ACT_PICKUP, _ids_standing("wooden_crate")[0], 0, 0, Vector3.ZERO)
	# The nails cost is a group (copper_nails: copper or better, a light box, Dave 21 Nov 2026): a take-down gives back the very nails put in (coordinator,
	# 23 Nov 2026; test_blueprint_kinds), so the 8 Iron nails paid come back as Iron nails, with the 8 refused at the hammer-3 row.
	check(_ids_standing("wooden_crate").is_empty() and _have(1, "lumber") == 10 and _have(1, "nails") == 16 and _have(1, "copper_nails") == 0 and _have(1, "wooden_crate_kit") == 0, "taking it down gives the materials back (lumber %d, nails %d, copper nails %d)" % [_have(1, "lumber"), _have(1, "nails"), _have(1, "copper_nails")])

	# Takedown into a pack whose 30 slots are all taken: the pack grows (Dave 12 Nov 2026 23:06Z, protocol 116) and the materials come back.
	_clear(1)
	_give(1, "stone_hammer", 1)
	_give(1, "lumber", 5)
	_give(1, "nails", 8)
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(table_bp["number"]), 0, 0, Vector3(196.0, 10.0, 205.0))
	check(HeldTool.hit_site(items, HeldTool.site_of(items, "wooden_crate")) and _ids_standing("wooden_crate").size() == 1, "the crate is placed and hammered up again")
	var inv = items.inventory_of(1)

	for slot in range(inv.slot_count):
		if inv.numbers[slot] == 0:   # the hammer stays
			inv.numbers[slot] = items.table.number_of("plant_fibre")
			inv.counts[slot] = 1

	var slots_before: int = inv.slot_count
	items.report_position(1, Vector3(196.0, 10.0, 204.0))   # within the take-down reach (Interact.server_reach_m, 3.5 m); the place reach is 6 m
	items.action(1, Net.ACT_PICKUP, _ids_standing("wooden_crate")[0], 0, 0, Vector3.ZERO)
	check(_ids_standing("wooden_crate").is_empty() and inv.slot_count > slots_before and _have(1, "lumber") == 5 and _have(1, "nails") == 8, "every slot taken: the pack grows (%d to %d slots) and the crate's materials come back (crates standing %d, lumber %d, iron nails %d)" % [slots_before, inv.slot_count, _ids_standing("wooden_crate").size(), _have(1, "lumber"), _have(1, "nails")])

	# A snare: the kit places as the snare_trap structure and takes down into the kit.
	_clear(1)
	items.report_position(1, Vector3(240.0, 10.0, 240.0))
	_give(1, "snare", 1)
	items.place_item(1, items.table.number_of("snare"), Vector3(240.0, 10.0, 242.0), 0)
	check(_ids_standing("snare_trap").size() == 1 and _have(1, "snare") == 0, "a snare is set on the ground")
	items.action(1, Net.ACT_PICKUP, _ids_standing("snare_trap")[0], 0, 0, Vector3.ZERO)
	check(_ids_standing("snare_trap").is_empty() and _have(1, "snare") == 1, "and taken back into the snare item")

	# Clay hearth (13) and oven (14): hammer blueprints; the oven needs a hearth within reach; the tiers cook what the lower tier cooks.
	_clear(1)
	_give(1, "stone_hammer", 1)
	_give(1, "brick", 24)
	_give(1, "clay", 10)
	_give(1, "stone", 16)   # hearth 8 + oven 16 stone of 0.5 kg (Dave 19 Nov 2026), half for each
	items.report_position(1, Vector3(230.0, 10.0, 230.0))
	var oven_bp: Dictionary = live["oven"]
	var hearth_bp: Dictionary = live["clay_hearth"]
	check(int(hearth_bp["number"]) == 13 and int(oven_bp["number"]) == 14, "hearth is blueprint 13, oven 14")
	var oven_before: int = items.world_item_count()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(oven_bp["number"]), 0, 0, Vector3(230.0, 10.0, 233.0))
	check(items.world_item_count() == oven_before and _have(1, "brick") == 24, "an oven without a hearth near places nothing and takes nothing")
	check(not items.station_near(1, "campfire"), "no fire, no hearth: nothing cooks")
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(hearth_bp["number"]), 0, 0, Vector3(230.0, 10.0, 233.0))
	check(_ids_standing("clay_hearth").size() == 1 and items._items[_ids_standing("clay_hearth")[0]]["struct"].has("site") and _have(1, "brick") == 24 and not items.station_near(1, "campfire"), "placed, the hearth is a site: it takes nothing and cooks nothing")
	HeldTool.hit_site(items, HeldTool.site_of(items, "clay_hearth"))
	check(_ids_standing("clay_hearth").size() == 1 and _have(1, "brick") == 14 and _have(1, "clay") == 4 and _have(1, "stone") == 8, "a hammer hit and the hearth stands for 10 brick, 6 clay, 8 stone")
	check(items.station_near(1, "clay_hearth", 2) and items.station_near(1, "campfire") and not items.station_near(1, "oven", 3), "a hearth cooks what a campfire cooks, not oven dishes")
	var dish_nums: Dictionary = {}

	for rn in items.recipes.numbers():
		dish_nums[str(items.recipes.recipe(rn)["id"])] = rn

	check(str(items.recipes.recipe(dish_nums["cook_flatbread"]).get("station", "")) == "clay_hearth" and str(items.recipes.recipe(dish_nums["cook_honey_loaf"]).get("station", "")) == "oven", "the new dishes name their station")
	_give(1, "unbaked_flatbread", 2)   # Mission 001 phase 6 (master s3.12): both bake from what the Food preparation table made
	_give(1, "unbaked_honey_loaf", 2)
	items._last_queue_act.clear()
	items.action(1, Net.ACT_CRAFT_QUEUE, int(dish_nums["cook_honey_loaf"]), 0, 1, CraftHand.at(items, 1, int(dish_nums["cook_honey_loaf"])))
	check(items.craft_queue_of(1).is_empty(), "a honey loaf is refused at a hearth (oven dish)")
	items._last_queue_act.clear()
	items.action(1, Net.ACT_CRAFT_QUEUE, int(dish_nums["cook_flatbread"]), 0, 1, CraftHand.at(items, 1, int(dish_nums["cook_flatbread"])))
	check(not items.craft_queue_of(1).is_empty(), "flatbread is accepted at a hearth")
	items.action(1, Net.ACT_CRAFT_CANCEL, 0, 0, 0, Vector3.ZERO)
	_give(1, "brick", 10)
	_give(1, "clay", 6)
	_give(1, "stone", 8)
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(oven_bp["number"]), 0, 0, Vector3(234.0, 10.0, 230.0))
	HeldTool.hit_site(items, HeldTool.site_of(items, "oven"))   # placing sets down a site; the hammer hit fills it
	check(_ids_standing("oven").size() == 1 and _have(1, "brick") == 0 and _have(1, "clay") == 0 and _have(1, "stone") == 0, "with a hearth near the oven is placed and hammered up for 24 brick, 10 clay, 16 stone")
	check(items.station_near(1, "oven", 3) and items.station_near(1, "clay_hearth", 2) and items.station_near(1, "campfire"), "an oven cooks what a hearth and a campfire cook")
	items._last_queue_act.clear()
	items.action(1, Net.ACT_CRAFT_QUEUE, int(dish_nums["cook_honey_loaf"]), 0, 1, CraftHand.at(items, 1, int(dish_nums["cook_honey_loaf"])))
	check(not items.craft_queue_of(1).is_empty(), "a honey loaf is accepted at the oven")
	items.report_position(1, Vector3(233.0, 10.0, 231.0))
	items.action(1, Net.ACT_PICKUP, _ids_standing("oven")[0], 0, 0, Vector3.ZERO)
	check(_ids_standing("oven").is_empty() and _have(1, "brick") == 24 and _have(1, "oven_kit") == 0, "taking the oven down gives the materials back")

	# Save and load: placed pieces come back.
	items.save()
	var again = ItemsScript.new()
	again.send_full = func(_p, _b): pass
	again.send_slots = func(_p, _b): pass
	again.send_world_items = func(_p, _a, _r): pass
	again.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	again.ground_height = func(_x, _z): return 10.0
	again.setup(ItemTableScript.load_default(), dir)
	check(again.world_item_count() == items.world_item_count(), "a save with blueprint pieces loads")
	_fortified_gate_checks(live)   # last: it empties the pack and moves the player, which the take-down checks above count on
	_plan_reach_checks(int(live["wooden_crate"]["number"]))   # after the counts above: it adds one more crate site
	print("test_blueprints: %d fail" % failures)
	quit(1 if failures > 0 else 0)


# R-BUILD-SAVED-PLANS (Dave 17 Dec 2026): a piece of a saved building plan (b carries PLAN_PLACE_FLAG) is set down up to PLAN_REACH_M from the player;
# the same click without the flag keeps the 6 m reach. Runs last; the crate's test station is taken off here and put back after.
func _plan_reach_checks(bp_number: int) -> void:
	var station: Variant = items._blueprints[bp_number].get("station")
	items._blueprints[bp_number].erase("station")
	var was: Vector3 = Vector3(200.0, 10.0, 204.0)
	items.report_position(1, Vector3(400.0, 10.0, 400.0))
	_clear(1)
	_give(1, "stone_hammer", 1)
	var before: int = items.world_item_count()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, bp_number, 0, 0, Vector3(420.0, 10.0, 400.0))
	check(items.world_item_count() == before, "a blueprint 20 m away without the plan flag is too far")
	items.action(1, Net.ACT_PLACE_BLUEPRINT, bp_number, PlacementRules.PLAN_PLACE_FLAG, 0, Vector3(420.0, 10.0, 400.0))
	check(items.world_item_count() == before + 1, "a saved plan's piece 20 m away is set down as a site")
	items.action(1, Net.ACT_PLACE_BLUEPRINT, bp_number, PlacementRules.PLAN_PLACE_FLAG, 0, Vector3(400.0, 10.0, 400.0 + PlacementRules.PLAN_REACH_M + 5.0))
	check(items.world_item_count() == before + 1, "a saved plan's piece past PLAN_REACH_M is too far")
	items._blueprints[bp_number]["station"] = station
	items.report_position(1, was)
