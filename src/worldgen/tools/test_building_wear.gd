extends SceneTree

# Building wear and hammer repair (src/shared/building_wear.gd, data/items/building_wear.json, server_items.gd _repair_struct): condition falls with the
# square of the time since care down to the material's floor, a repair costs part of the blueprint materials (ground, then containers, then pack),
# and sets the piece back to full.
#   godot --headless --path . --script res://src/worldgen/tools/test_building_wear.gd

const HeldTool := preload("res://src/worldgen/tools/held_tool.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const Wear := preload("res://src/shared/building_wear.gd")

var failures: int = 0
var items
var clock: float = 1000.0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _give(id: String, count: int) -> void:
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of(id), 0, count, Vector3.ZERO)


func _have(id: String) -> int:
	return items.inventory_of(1).count_of(items.table.number_of(id))


func _clear() -> void:
	var inv = items.inventory_of(1)

	for slot in range(inv.slot_count):
		inv.numbers[slot] = 0
		inv.counts[slot] = 0
		inv.wear[slot] = 0


func _init() -> void:
	var cfg: Dictionary = Wear.load_config()
	var tiers: Dictionary = Wear.tier_kinds(cfg, JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json"))["blueprints"].values(),
			JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"])
	check(tiers.get("thatch_wall", "") == "crude" and tiers.get("log_wall", "") == "rustic" and tiers.get("brick_wall", "") == "superior" and tiers.get("fortified_wall", "") == "fortified", "walls take the tier of their blueprint name (%s)" % str([tiers.get("thatch_wall"), tiers.get("log_wall"), tiers.get("brick_wall")]))
	check(tiers.get("thatch_gate_open", "") == "crude", "an open gate wears as its shut twin")
	check(tiers.get("stone_forge", "") == "crude" and tiers.has("chest") and not tiers.has("tilled_bed") and not tiers.has("handcart"), "stations and furniture wear too (a Primitive smithy as crude); plots and carts keep their own rules")
	check(not Wear.rule_for(cfg, "wooden_pipe", tiers).has("tier"), "a wooden pipe wears by its material, off the ladder")
	check(not tiers.has("thatch_roof") and Wear.rule_for(cfg, "thatch_roof", tiers).is_empty(), "a roof never wears (QA #88)")
	check(not tiers.has("log_floor") and not tiers.has("fortified_floor") and Wear.rule_for(cfg, "log_floor", tiers).is_empty(), "a Ceiling or flat roof never wears (Dave 12 Dec 2026)")

	# R-BUILD-TIER-WEAR: every tier lasts the same, about 3 real months in the open, and each tier up is stronger (Dave 12 Dec 2026).
	var tier_names: Array = (cfg["tiers"]["ladder"] as Dictionary).keys()
	check(tier_names == ["crude", "rustic", "refined", "sturdy", "superior", "engineered", "fortified"], "the ladder holds the seven tiers in order")
	var last_t: float = 0.0
	var last_hp: int = 0

	for tier in tier_names:
		var kind: String = tiers.find_key(tier)
		var step: Dictionary = Wear.rule_for(cfg, kind, tiers)
		check((last_t == 0.0 or is_equal_approx(float(step["T_s"]), last_t)) and int(step["hp"]) > last_hp, "%s (%s) lasts as long as the tier below and has more hit points" % [tier, kind])
		last_t = float(step["T_s"])
		last_hp = int(step["hp"])

	# newWallPlan.md section 6: a Wall 2x2 has half its tier's wall hit points and a Wall 2x1 a quarter, rounded up (a wall piece's 4 m of height is the whole).
	var structures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]

	for pair in [["thatch", "crude", "thatch_wall"], ["wooden", "refined", "wall_section"], ["fortified", "fortified", "fortified_wall"]]:
		var whole: int = int(Wear.rule_for(cfg, str(pair[2]), tiers, structures[str(pair[2])])["hp"])
		var big: Dictionary = Wear.rule_for(cfg, str(pair[0]) + "_wall_2x2", tiers, structures[str(pair[0]) + "_wall_2x2"])
		var small: Dictionary = Wear.rule_for(cfg, str(pair[0]) + "_wall_2x1", tiers, structures[str(pair[0]) + "_wall_2x1"])
		check(str(big.get("tier", "")) == str(pair[1]) and int(big["hp"]) == ceili(float(whole) * 0.5) and int(small["hp"]) == ceili(float(whole) * 0.25), "%s: Wall 2x2 has half its wall's %d hit points, Wall 2x1 a quarter (%d, %d)" % [pair[0], whole, int(big["hp"]), int(small["hp"])])

	# newWallPlan.md PR 2: a Wall 2x4 (height 4.0 m) keeps its tier's hit points whole, a Window 2x2 has half of them, a pillar of any length keeps them whole.
	for pair in [["thatch", "crude", "thatch_wall"], ["wooden", "refined", "wall_section"], ["fortified", "fortified", "fortified_wall"]]:
		var whole_hp: int = int(Wear.rule_for(cfg, str(pair[2]), tiers, structures[str(pair[2])])["hp"])
		var window: Dictionary = Wear.rule_for(cfg, str(pair[0]) + "_window_2x2", tiers, structures[str(pair[0]) + "_window_2x2"])
		check(float(structures[str(pair[2])]["height_m"]) == 4.0 and str(window.get("tier", "")) == str(pair[1]) and int(window["hp"]) == ceili(float(whole_hp) * 0.5), "%s: the 4.0 m wall keeps its %d hit points and the Window 2x2 has half (%d)" % [pair[0], whole_hp, int(window.get("hp", 0))])

		for length in ["2m", "1m"]:
			var post: Dictionary = Wear.rule_for(cfg, str(pair[0]) + "_pillar_" + length, tiers, structures[str(pair[0]) + "_pillar_" + length])
			check(str(post.get("tier", "")) == str(pair[1]) and int(post["hp"]) == int(Wear.rule_for(cfg, str(pair[0]) + "_pillar", tiers, structures[str(pair[0]) + "_pillar"])["hp"]), "%s: a Pillar %s keeps the tier's hit points like the Pillar 4 m" % [pair[0], length])

	var crude: Dictionary = Wear.rule_for(cfg, "thatch_wall", tiers)
	var week_s: float = float(cfg["tiers"]["week_game_days"]) * Wear.GAME_DAY_S
	check(int(cfg["tiers"]["week_game_days"]) == 7, "the time base is a game week (Dave 5 Dec 2026)")
	var crude_upkeep_s: float = week_s * float(cfg["tiers"]["ladder"]["crude"]["upkeep_weeks"])
	check(is_equal_approx(Wear.condition(crude, 0.0, crude_upkeep_s), float(cfg["tiers"]["shows_wear_at"])) and Wear.stage(crude, Wear.condition(crude, 0.0, crude_upkeep_s)) == 1, "a crude piece shows wear after its upkeep weeks")
	check(Wear.stage(crude, Wear.condition(crude, 0.0, crude_upkeep_s * 0.5)) == 0, "half that: sound")
	check(absf(float(crude["T_s"]) / Wear.GAME_DAY_S - 2187.5) < 2.0, "a crude piece lasts about 3 real months in the open, 2187.5 game days (Dave 12 Dec 2026; %.0f)" % (float(crude["T_s"]) / Wear.GAME_DAY_S))
	check(Wear.stage(crude, Wear.condition(crude, 0.0, float(crude["T_s"]) * 0.8)) == 2, "near its end: failing")
	check(Wear.stage(crude, Wear.condition(crude, 0.0, float(crude["T_s"]))) == 3, "at the end of its life: collapsed")

	var pipe: Dictionary = Wear.rule_for(cfg, "wooden_pipe", tiers)
	check(is_equal_approx(Wear.condition(pipe, 0.0, float(pipe["T_s"]) * 0.5), 1.0 - (1.0 - float(pipe["floor"])) * 0.25), "a material wears by the square of the time")
	check(is_equal_approx(Wear.condition(pipe, 0.0, float(pipe["T_s"]) * 10.0), float(pipe["floor"])) and Wear.stage(pipe, 0.0) == 0, "a material never goes below its floor and never collapses")
	var needs: Array = Wear.repair_needs([["log", 6], ["twine", 2]], 0.5, 0.5)
	check(needs == [["log", 2], ["twine", 1]], "half worn, half share: 2 of 6 logs, at least 1 twine (%s)" % str(needs))

	var dir: String = "user://test_building_wear"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	var notices: Array = []
	items.send_notice = func(_p, text): notices.append(text)
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return clock
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "wearkey1")
	items.report_position(1, Vector3(200.0, 10.0, 200.0))
	var bp: Dictionary = {}

	for row in JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json"))["blueprints"].values():
		if str(row["structure"]) == "log_wall" and not bool(row.get("retired", false)):
			bp = row

	_clear()
	_give("stone_hammer", 1)
	for c in bp["cost"]:   # its blueprint cost from the data (R-BUILD-WALL-COSTS, 5 Dec 2026: 42 Copper nails or better, 12 Planks since 9 Dec)
		_give(str(c[0]), int(c[1]))

	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 0, 0, Vector3(200.0, 10.0, 202.0))
	var wall: int = HeldTool.site_of(items, "log_wall")   # placing only sets down a site; the first hammer hit fills it (Dave 18 Nov 2026)
	check(HeldTool.hit_site(items, wall) and bp["cost"].all(func(c): return _have(str(c[0])) == 0), "a hammer hit on the log wall's site builds it from the pack")
	check(wall >= 0 and is_equal_approx(items.piece_condition(wall), 1.0), "a fresh log wall is in full condition")
	var before_repair: int = _have("lumber")
	items.action(1, Net.ACT_REPAIR_STRUCT, wall, HeldTool.slot_of(items, "hammer") + 1, 0, Vector3.ZERO)
	check(_have("lumber") == before_repair, "a wall in good repair is not repaired and costs nothing")

	var rule: Dictionary = items._wear_rule("log_wall")
	var upkeep_s: float = float(rule["T_s"]) * (1.0 - float(rule["shows_wear_at"]))
	items._wear_sweep(1.0e9)   # the first sweep: its clock
	clock += upkeep_s * 1.5
	items._wear_sweep(1.0e9)
	var worn: float = items.piece_condition(wall)
	check(worn < float(rule["shows_wear_at"]) and worn > 0.5, "half again past its upkeep time out in the weather the wall has worn (%f)" % worn)
	check(notices.any(func(n): return str(n).contains("show wear")), "its owner is told it shows wear (%s)" % str(notices))

	# Under a built roof it wears shelter_x times slower; with its owner off the server it does not wear at all.
	items.cover_at = func(_p): return 2.0
	clock += upkeep_s
	items._wear_sweep(1.0e9)
	var sheltered: float = items.piece_condition(wall)
	check(is_equal_approx(worn - sheltered, (1.0 - float(rule["shows_wear_at"])) / float(items._wear_cfg["tiers"]["shelter_x"])), "under a roof an upkeep time takes a quarter of the wear (%f -> %f)" % [worn, sheltered])
	items.cover_at = Callable()
	items._peer_key.erase(1)
	clock += upkeep_s
	items._wear_sweep(1.0e9)
	check(is_equal_approx(items.piece_condition(wall), sheltered), "its owner away, it does not wear (%f)" % items.piece_condition(wall))
	items._peer_key[1] = "wearkey1"
	worn = items.piece_condition(wall)

	# Dave 17 Dec 2026: a Repair hammer aimed at a piece shows its condition without a hit (ACT_PIECE_LOOK, piece_look, protocol 189).
	var looks: Array = []
	items.send_piece_look = func(_p, id, text): looks.append([id, text])
	items.action(1, Net.ACT_PIECE_LOOK, wall, 0, 0, Vector3.ZERO)
	var look_want: String = "%d percent, %d of %d hit points" % [int(round(worn * 100.0)), int(round(float(rule["hp"]) * worn)), int(rule["hp"])]
	check(looks.size() == 1 and int(looks[0][0]) == wall and str(looks[0][1]).ends_with(look_want), "aimed at, the worn wall says its condition without a hit (%s, want %s)" % [str(looks), look_want])
	check(is_equal_approx(items.piece_condition(wall), worn), "asking changes nothing (%f)" % items.piece_condition(wall))
	items.send_piece_look = Callable()

	_clear()
	_give("stone_hammer", 1)
	items.action(1, Net.ACT_REPAIR_STRUCT, wall, HeldTool.slot_of(items, "hammer") + 1, 0, Vector3.ZERO)
	check(items.piece_condition(wall) < 0.9, "no materials: nothing is repaired")

	var mend: Array = Wear.repair_needs(bp["cost"], worn, 0.5)   # the first in the pack, the rest on the ground beside the wall
	for k in range(1, mend.size()):
		items.drop_in_world(items.table.number_of(str(mend[k][0])), int(mend[k][1]), Vector3(200.0, 10.0, 203.0))
	_give(str(mend[0][0]), int(mend[0][1]))
	items.action(1, Net.ACT_REPAIR_STRUCT, wall, HeldTool.slot_of(items, "hammer") + 1, 0, Vector3.ZERO)
	check(is_equal_approx(items.piece_condition(wall), 1.0), "with the %s in the pack and the rest on the ground the wall is mended" % str(mend[0][0]))
	check(_have(str(mend[0][0])) == 0 and _have("stone_hammer") == 1, "exactly the %s were taken and the hammer kept" % str(mend[0][0]))

	# A world kept from before the ladder: an old wall's clock starts at the update, so nothing falls the day it ships.
	items._items[wall]["struct"]["born"] = clock - float(rule["T_s"]) * 2.0
	items._wear_from_s = -1.0
	check(is_equal_approx(items.piece_condition(wall), 1.0), "a kept world's old wall reads as new before the first sweep")
	items._wear_sweep(1.0e9)
	check(is_equal_approx(items._wear_from_s, clock) and items._items.has(wall) and is_equal_approx(items.piece_condition(wall), 1.0), "the first sweep starts the ladder now: the old wall stands at full condition")

	# Left with no care it collapses at the end of its life into rubble of half its materials, and its owner is told.
	var at: Vector3 = items._items[wall]["pos"]
	clock += float(rule["T_s"]) + 1.0
	notices.clear()
	items._wear_sweep(1.0e9)
	check(not items._items.has(wall), "a wall worn to nothing collapses")
	check(notices.any(func(n): return str(n).contains("collapsed")), "its owner is told it collapsed (%s)" % str(notices))
	var half: int = int(floor(float(bp["cost"][1][1]) * 0.5))
	check(items._ground_count(items.table.number_of(str(bp["cost"][1][0])), at, 3.0) == half, "half its %s lie where it stood (%d)" % [str(bp["cost"][1][0]), half])
	print("test_building_wear: %d fail" % failures)
	quit(1 if failures > 0 else 0)
