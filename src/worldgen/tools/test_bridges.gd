extends SceneTree

# Bridges (Dave 5 Dec 2026, R-BUILD-BRIDGES; docs/design/BRIDGES.md, src/shared/bridge_rules.gd, src/stream/server_bridges.gd). The shared
# shape: the deck rests on the higher bank, a 1 in 6 ramp at each end runs down to the ground and 1 m into it, a ramp may fall at most 5 m (Dave
# 24 Oct 2026), ground rising into the deck refuses it, the wheel lifts it. On the server: placed with the hammer it is a site whose ramps come
# from the server's own ground and are sent on its row, its cost is by the metre of deck and ramp, a restart keeps the ramps, a take-down gives
# back what its length cost. Step 2: the Rustic, Refined and Sturdy bridges at 5, 10 and 20 m, with supports where the span needs them, each
# reaching at most 5 m below the deck, kept and sent like the ramps and costed by the metre of their height.
#   godot --headless --path . --script res://src/worldgen/tools/test_bridges.gd      Prints "Test done: N pass, N fail".

const BridgeRules := preload("res://src/shared/bridge_rules.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const PlacementRules := preload("res://src/shared/placement_rules.gd")
const DIR := "user://test_bridges"

var passes: int = 0
var failures: int = 0
var said: Array = []
var land_asked: Array = []   # every spot a bridge asked clan land about (G13)


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	_shared()
	_server()
	_crew()
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


func _cfg(kind: String = "crude_log_bridge") -> Dictionary:
	var rows: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]
	return BridgeRules.cfg_of(rows.get(kind, {}))


func _bp_row(kind: String) -> Dictionary:
	var rows: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json"))["blueprints"]
	return rows.get(kind, {})


func _shared() -> void:
	var c: Dictionary = _cfg()
	check(is_equal_approx(BridgeRules.deck_m(c), 5.0) and is_equal_approx(float(c["width_m"]), 2.0) and is_equal_approx(float(c["slope"]), 6.0) and is_equal_approx(float(c["max_drop_m"]), 5.0), "the Crude bridge: a 5 m deck, 2 m wide, ramps 1 in 6 falling at most 5 m (the plan and Dave's 24 Oct answer)")
	var flat: Callable = func(_x: float, _z: float) -> float: return 0.0

	# Facing north (yaw 0) it runs along -Z from the near end.
	var s: Dictionary = BridgeRules.shape(c, Vector3.ZERO, 0.0, 0, flat)
	check(str(s["why"]) == "", "on flat ground it fits (%s)" % str(s))
	check((s["pos"] as Vector3).is_equal_approx(Vector3(0.0, 0.3, -2.5)), "its middle is half the deck out, its top on the bank (%s)" % str(s.get("pos")))
	check(is_equal_approx(float(s["ra"]), float(s["rb"])) and float(s["ra"]) >= 0.3 * 6.0 + 1.0 - 0.01 and float(s["ra"]) <= 0.3 * 6.0 + 1.0 + BridgeRules.STEP_M + 0.01, "both ramps run 1 in 6 down 0.3 m and 1 m on into the ground (%s, %s)" % [s["ra"], s["rb"]])

	# A gully: the deck spans it on its banks; the ramps are as before.
	var gully: Callable = func(_x: float, z: float) -> float: return -3.0 if z < -0.8 and z > -4.2 else 0.0
	var g: Dictionary = BridgeRules.shape(c, Vector3.ZERO, 0.0, 0, gully)
	check(str(g["why"]) == "" and is_equal_approx(float(g["top"]), 0.3), "over a 3 m deep gully the deck rests on both banks (%s)" % str(g))

	# Banks at different heights: the deck sits on the higher one; the low end's ramp runs longer.
	var step: Callable = func(_x: float, z: float) -> float: return 1.0 if z < -2.5 else 0.0
	var h: Dictionary = BridgeRules.shape(c, Vector3.ZERO, 0.0, 0, step)
	check(str(h["why"]) == "" and is_equal_approx(float(h["top"]), 1.3) and float(h["ra"]) > float(h["rb"]) + 5.0, "the deck on the higher bank, the near ramp runs on down to the lower one (%s)" % str(h))

	# Ground rising into the deck between its ends.
	var hump: Callable = func(_x: float, z: float) -> float: return 1.0 if z < -2.0 and z > -3.0 else 0.0
	check(str(BridgeRules.shape(c, Vector3.ZERO, 0.0, 0, hump)["why"]) == "bridge_bank", "a hump under the deck refuses it")
	check(str(BridgeRules.shape(c, Vector3.ZERO, 0.0, 4, hump)["why"]) == "", "lifted 1 m with the wheel, the deck clears the hump")

	# A ramp may not fall more than 5 m (Dave 24 Oct 2026).
	var cliff: Callable = func(_x: float, z: float) -> float: return -20.0 if z > 0.5 else 0.0
	check(str(BridgeRules.shape(c, Vector3.ZERO, 0.0, 0, cliff)["why"]) == "bridge_drop", "with a cliff behind the near end, its ramp would fall more than 5 m: refused")
	check(str(BridgeRules.shape(c, Vector3.ZERO, 0.0, BridgeRules.lift_max(c) + 5, flat)["why"]) == "bridge_drop", "lifted past 5 m over flat ground its ramps fall more than 5 m: refused")
	var lifted: Dictionary = BridgeRules.shape(c, Vector3.ZERO, 0.0, 4, flat)
	check(str(lifted["why"]) == "" and float(lifted["ra"]) >= 1.3 * 6.0 + 1.0 - 0.01, "lifted 1 m, each ramp is 6 m longer (%s)" % str(lifted.get("ra")))
	var unknown: Callable = func(_x: float, z: float) -> float: return NAN if z < -4.0 else 0.0
	check(str(BridgeRules.shape(c, Vector3.ZERO, 0.0, 0, unknown)["why"]) == "bridge_ends", "no ground known under the far end: refused")

	# The turn follows the look in 15 degree steps; forward is the way a player at that yaw faces.
	check(BridgeRules.yaw_of_look(52.0, c) == 45 and BridgeRules.yaw_of_look(-8.0, c) == 345, "the turn is the look to the nearest 15 degrees")
	check(BridgeRules.forward(90.0).is_equal_approx(Vector3(-1.0, 0.0, 0.0)), "yaw 90 runs along -X, as a player turned 90 degrees looks")

	# Cost by the metre, rounded up.
	var cost: Array = BridgeRules.cost([["log", 1], ["stick", 3], ["twine", 4]], 10.5)
	check(cost == [["log", 11], ["stick", 32], ["twine", 42]], "1 log, 3 sticks and 4 twine a metre over 10.5 m (%s)" % str(cost))
	_tiers()


# Step 2: the Rustic (Log row), Refined (Fine wood row) and Sturdy (Mason row) bridges at 5, 10 and 20 m, with supports where the span needs them,
# each from the deck's underside to the ground and 1 m into it, at most 5 m below the deck (Dave 24 Oct 2026), costed by the metre of height.
func _tiers() -> void:
	var spots: Dictionary = {"rustic_log_bridge": [[], [5.0], [5.0, 10.0, 15.0]], "refined_board_bridge": [[], [5.0], [5.0, 10.0, 15.0]], "sturdy_stone_bridge": [[], [], [10.0]]}

	for base in spots:
		for k in 3:
			var kind: String = "%s_%d" % [base, [5, 10, 20][k]]
			var c: Dictionary = _cfg(kind)
			check(is_equal_approx(BridgeRules.deck_m(c), float([5, 10, 20][k])) and BridgeRules.support_spots(c) == spots[base][k], "%s: a %d m deck with supports at %s (%s)" % [kind, [5, 10, 20][k], str(spots[base][k]), str(BridgeRules.support_spots(c))])

	check(BridgeRules.support_spots(_cfg()).is_empty(), "the Crude bridge has no supports")
	var flat: Callable = func(_x: float, _z: float) -> float: return 0.0
	var rustic: Dictionary = _cfg("rustic_log_bridge_20")
	var r: Dictionary = BridgeRules.shape(rustic, Vector3.ZERO, 0.0, 0, flat)
	check(str(r["why"]) == "" and r["sup"] == [1.0, 1.0, 1.0], "on flat ground each of its three cribs runs from the deck's underside 1 m into the ground (%s)" % str(r.get("sup")))

	# A 20 m stone bridge over a 4 m deep river bed: its one pier stands in the middle, 4 m down to the bed and 1 m in.
	var sturdy: Dictionary = _cfg("sturdy_stone_bridge_20")
	var bed: Callable = func(_x: float, z: float) -> float: return -4.0 if z < -1.0 and z > -19.0 else 0.0
	var p: Dictionary = BridgeRules.shape(sturdy, Vector3.ZERO, 0.0, 0, bed)
	check(str(p["why"]) == "" and (p["sup"] as Array).size() == 1 and is_equal_approx(float(p["sup"][0]), 4.0 + 1.0) and is_equal_approx(float(p["top"]), 0.4), "a 4 m deep bed: the 0.4 m stone deck rests on the banks, its pier reaches the bed and 1 m in (%s)" % str(p.get("sup")))
	var deep: Callable = func(_x: float, z: float) -> float: return -6.0 if z < -1.0 and z > -19.0 else 0.0
	check(str(BridgeRules.shape(sturdy, Vector3.ZERO, 0.0, 0, deep)["why"]) == "bridge_deep", "a 6 m deep bed: the pier would reach more than 5 m down, refused")
	check(str(BridgeRules.shape(_cfg("sturdy_stone_bridge_10"), Vector3.ZERO, 0.0, 0, func(_x: float, z: float) -> float: return -6.0 if z < -1.0 and z > -9.0 else 0.0)["why"]) == "", "a 10 m stone bridge spans the same bed with no pier")

	# Step 3, over water: the deck's underside clears the flood height (the water + 1 m until floods exist) and 0.5 m more; no support in water
	# running faster than its tier holds (the plan s7).
	var crude: Dictionary = _cfg()
	var brook_bed: Callable = func(_x: float, z: float) -> float: return -1.0 if z < -1.0 and z > -4.0 else 0.0
	var brook: Callable = func(_x: float, z: float) -> float: return 0.8 if z < -1.0 and z > -4.0 else 0.0
	check(is_equal_approx(BridgeRules.flood_m(crude), 1.5), "the deck stands 1.5 m over the water: the flood height 1 m over it and 0.5 m of room")
	check(str(BridgeRules.shape(crude, Vector3.ZERO, 0.0, 0, brook_bed)["why"]) == "", "with no water known, a brook bed is only a gully")
	check(str(BridgeRules.shape(crude, Vector3.ZERO, 0.0, 5, brook_bed, brook)["why"]) == "bridge_low", "over 0.8 m of water in a 1 m bed, a deck 1.25 m up is too low")
	check(str(BridgeRules.shape(crude, Vector3.ZERO, 0.0, 6, brook_bed, brook)["why"]) == "", "raised 1.5 m with the wheel its underside stands 1.7 m over the water")
	var river: Callable = func(_x: float, z: float) -> float: return 3.0 if z < -1.0 and z > -19.0 else 0.0
	var fast: Callable = func(_x: float, _z: float) -> float: return 6.0
	var slow: Callable = func(_x: float, _z: float) -> float: return 4.0
	check(str(BridgeRules.shape(sturdy, Vector3.ZERO, 0.0, 1, bed, river, slow)["why"]) == "bridge_low", "a stone deck 0.25 m up over a 3 m river in a 4 m bed is too low")
	check(str(BridgeRules.shape(sturdy, Vector3.ZERO, 0.0, 3, bed, river, fast)["why"]) == "bridge_current", "raised 0.75 m it clears the water, but its pier would stand in water running 6 m/s, over the 5 m/s stone holds")
	var calm: Dictionary = BridgeRules.shape(sturdy, Vector3.ZERO, 0.0, 3, bed, river, slow)
	check(str(calm["why"]) == "" and is_equal_approx(float(calm["sup"][0]), 5.75), "in water running 4 m/s its pier stands, 4.75 m down to the bed and 1 m in (%s)" % str(calm.get("sup")))
	check(str(BridgeRules.shape(rustic, Vector3.ZERO, 0.0, 10, flat, brook, fast)["why"]) == "", "fast water where no support stands does not matter")
	# The drawn speed on steep brooks reads 7 to 12 m/s; the foot meets at most critical flow, sqrt(9.81 x depth) (Dave 31 Dec 2026: every bridge
	# was refused for fast water).
	check(is_equal_approx(BridgeRules.current_m_s(10.0, 0.5), sqrt(9.81 * 0.5)) and is_equal_approx(BridgeRules.current_m_s(1.0, 0.5), 1.0), "a drawn 10 m/s in 0.5 m of water is capped at critical flow, 2.21 m/s; a slow 1 m/s is kept")
	var shallow_bed: Callable = func(_x: float, z: float) -> float: return -1.5 if z < -1.0 and z > -9.0 else 0.0
	var shallow: Callable = func(_x: float, z: float) -> float: return 0.5 if z < -1.0 and z > -9.0 else 0.0
	var steep: Callable = func(_x: float, _z: float) -> float: return 10.0
	check(str(BridgeRules.shape(_cfg("rustic_log_bridge_10"), Vector3.ZERO, 0.0, 4, shallow_bed, shallow, steep)["why"]) == "", "a 10 m Rustic bridge over a brook 0.5 m deep drawn at 10 m/s: its crib meets 2.21 m/s, under the 3 m/s it holds")
	check(str(BridgeRules.shape(sturdy, Vector3.ZERO, 0.0, 3, bed, river, func(_x: float, _z: float) -> float: return 12.0)["why"]) == "bridge_current", "in a 3 m deep river critical flow is 5.42 m/s: a drawn 12 m/s still refuses the 5 m/s stone pier")

	# The bill: the deck and ramps by the metre, every support by the metre of its height, one line an item.
	var row: Dictionary = _bp_row("rustic_log_bridge_20")
	var b: Array = BridgeRules.bill(row, rustic, r)
	var metres: float = BridgeRules.metres(rustic, float(r["ra"]), float(r["rb"]))
	check(b == [["log", int(ceil(2.0 * metres - 0.001)) + 18], ["wooden_pin", int(ceil(4.0 * metres - 0.001))]], "Rustic 20 m: 2 logs and 4 pins a metre over %.2f m, and 6 logs a metre of 3 m of cribs (%s)" % [metres, str(b)])
	var refined: Dictionary = _bp_row("refined_board_bridge_10")
	check(_ints(refined.get("per_m", [])) == [["lumber", 2], ["copper_nails", 6]] and _ints(refined.get("support_per_m", [])) == [["lumber", 4], ["copper_nails", 12]], "Refined: 2 lumber and 6 Copper nails a metre, trestles 4 lumber and 12 Copper nails a metre of height (the plan's Fine wood row)")
	var stone: Dictionary = _bp_row("sturdy_stone_bridge_5")
	check(_ints(stone.get("per_m", [])) == [["cut_stone_block", 3], ["mortar", 1]] and _ints(stone.get("support_per_m", [])) == [["cut_stone_block", 6], ["mortar", 4]] and _ints(stone.get("cost", [])) == [["cut_stone_block", 15], ["mortar", 5]], "Sturdy: 3 cut stone blocks and 1 mortar a metre, piers 6 blocks and 4 mortar a metre of height; the list shows the 5 m deck (the plan's Mason row)")


func _server() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(str(text))
	items.ground_height = func(_x, _z): return 10.0
	items.ground_now = func(_x, _z): return 10.0
	items.ground_material = func(_x, _z): return "loam"
	items.game_seconds = func(): return 12.0 * 3600.0
	items.rain_now = func(): return 0.0
	items.edits_near = func(_point, _radius): return []
	items.setup(ItemTableScript.load_default(), DIR)
	items.peer_connected_hello(1, "bridge-key-000001")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	var inv = items.inventory_of(1)
	inv.add(items.table.number_of("wooden_hammer"), 1)
	inv.move(inv.numbers.find(items.table.number_of("wooden_hammer")), 0)   # held in the hand bar, as building from a blueprint needs
	var bp: Dictionary = {}

	for number in items._blueprints:
		if str(items._blueprints[number].get("structure", "")) == "crude_log_bridge":
			bp = items._blueprints[number]

	check(not bp.is_empty() and str(bp["category"]) == "Bridges" and str(bp["name"]) == "Crude - Log bridge", "the Crude - Log bridge is a hammer blueprint under Bridges")

	if bp.is_empty():
		return

	# Refused: its ramps would fall more than 5 m (lifted past the wheel's top), and too far off.
	said.clear()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 99, 0, Vector3(0.0, 10.0, -1.0))
	check(_bridges(items).is_empty() and said.size() > 0 and str(said[-1]).contains("5 m"), "lifted past the wheel's top, its ramps would fall more than 5 m: refused with why (%s)" % str(said))
	said.clear()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 0, 0, Vector3(0.0, 10.0, -50.0))
	check(_bridges(items).is_empty() and said.size() > 0 and str(said[-1]).contains("far"), "aimed 50 m off, past the blueprint reach: too far (%s)" % str(said))

	# Another clan's land (G13 clan land): refused with the land's words.
	said.clear()
	items.land_why = func(_key: String, _spot: Vector3) -> String: return "This is the land of the clan Oak Hall. Only its members build here."
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 0, 0, Vector3(0.0, 10.0, -1.0))
	check(_bridges(items).is_empty() and said.size() > 0 and str(said[-1]).contains("Oak Hall"), "on another clan's land: refused with the clan's name (%s)" % str(said))
	items.land_why = func(_key: String, spot: Vector3) -> String:
		land_asked.append(spot)
		return ""

	# Placed from the near end, looking north: a site whose ramps the server worked out.
	said.clear()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 0, 0, Vector3(0.0, 10.0, -1.0))
	items.land_why = Callable()
	var ids: Array = _bridges(items)
	check(ids.size() == 1, "placed with the hammer (%s)" % str(said))

	if ids.is_empty():
		return

	var id: int = ids[0]
	var it: Dictionary = items._items[id]
	var fwd: Vector3 = BridgeRules.forward(float(it["struct"]["yaw"]))
	var ramp_a: Vector3 = Vector3(0.0, 10.0, -1.0) - fwd * float(it["struct"]["bridge"]["ra"])
	var ramp_b: Vector3 = Vector3(0.0, 10.0, -1.0) + fwd * (BridgeRules.deck_m(_cfg()) + float(it["struct"]["bridge"]["rb"]))
	var gaps_ok: bool = land_asked.size() >= 3

	for i in range(2, land_asked.size()):
		gaps_ok = gaps_ok and (land_asked[i] as Vector3).distance_to(land_asked[i - 1]) <= 5.01

	check(gaps_ok and (land_asked[1] as Vector3).distance_to(ramp_a) < 0.01 and (land_asked[-1] as Vector3).distance_to(ramp_b) < 0.01, "clan land is asked every 5 m from ramp end to ramp end (%s)" % str(land_asked))
	check((it["pos"] as Vector3).is_equal_approx(Vector3(0.0, 10.3, -3.5)) and it["struct"].has("site"), "a blueprint site with its deck's middle 2.5 m out and on the bank (%s)" % str(it["pos"]))
	var extra: Dictionary = items._struct_extra(it)
	check(is_equal_approx(float(extra.get("ra", -1.0)), float(it["struct"]["bridge"]["ra"])) and float(extra.get("rb", -1.0)) > 2.7, "its row sends both ramp lengths (%s)" % str(extra))
	var metres: float = items._bridges.metres(it)
	var needs: Array = items._site_needs(it["struct"]["site"], it)
	var logs: int = -1

	for n in needs:
		if str(n[0]) == "log":
			logs = int(n[2])

	check(logs == int(ceil(metres - 0.001)) and metres > 10.0, "its site asks 1 log a metre of deck and ramp: %d for %.2f m" % [logs, metres])

	# A restart keeps its ramps.
	var kept: String = items._bridges.saved_state(it["struct"])
	var back: Dictionary = {}
	items._bridges.restore_state(back, kept)
	check(is_equal_approx(float(back["bridge"]["ra"]), float(it["struct"]["bridge"]["ra"])) and is_equal_approx(float(back["bridge"]["rb"]), float(it["struct"]["bridge"]["rb"])), "its ramps are saved and loaded (%s)" % kept)
	check(str(items._save_copy(id)["struct"].get("state_json", "")) == kept, "the save writes them on its row")

	# Built from the pack with the hammer; taken down, what its length cost comes back.
	for need in needs:
		inv.add(items.table.number_of(str(need[0])), int(need[2]))

	items._gather_site(1, inv, id, items._heaviest_hammer_slot(inv))
	check(items._items.has(id) and not items._items[id]["struct"].has("site"), "with the materials in the pack, one hammer hit builds it (%s)" % str(said))
	var before: int = inv.count_of(items.table.number_of("log"))
	items._take_down(1, inv, id)
	check(not items._items.has(id) and inv.count_of(items.table.number_of("log")) - before == logs, "the builder takes it down and its logs come back, all %d" % logs)

	# Nothing else in its way: a second bridge over the first is refused.
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 0, 0, Vector3(0.0, 10.0, -1.0))
	said.clear()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 0, 0, Vector3(0.0, 10.0, -1.5))
	check(_bridges(items).size() == 1 and str(said[-1]).contains("in the way"), "a second bridge on the first is refused (%s)" % str(said))

	# Nothing built on its deck: a campfire's row on it keeps off (the ghost's and server's PlacementRules.keeps_off), one beside it does not.
	var first: Dictionary = items._items[_bridges(items)[0]]
	var row: Dictionary = {"pos": first["pos"], "state": int(items._structures["crude_log_bridge"]["state"]), "yaw": float(first["struct"]["yaw"])}
	var chest: Dictionary = items._structures.get("chest", {})
	check(PlacementRules.keeps_off(items._structures_cfg, chest, first["pos"] + Vector3(0.0, 0.05, 0.0), 0.0, row) == "overlap", "a chest on the deck is in the way")
	check(PlacementRules.keeps_off(items._structures_cfg, chest, first["pos"] + Vector3(3.0, -0.3, 0.0), 0.0, row) == "", "a chest beside the bridge is not")

	# A 10 m Refined bridge beside them: its trestle is kept and sent, a restart keeps it, its site asks for the trestle too.
	var board: Dictionary = {}

	for number in items._blueprints:
		if str(items._blueprints[number].get("structure", "")) == "refined_board_bridge_10":
			board = items._blueprints[number]

	items.report_position(1, Vector3(-8.0, 10.0, 1.0))
	said.clear()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(board.get("number", -1)), 0, 0, Vector3(-8.0, 10.0, -1.0))
	var boards: Array = _bridges(items, "refined_board_bridge_10")
	check(boards.size() == 1, "a 10 m Refined bridge placed (%s)" % str(said))

	if boards.size() == 1:
		var bit: Dictionary = items._items[boards[0]]
		check(bit["struct"]["bridge"]["sup"] == [1.0] and items._struct_extra(bit).get("sup", []) == [1.0], "its one trestle, 1 m from the deck's underside into flat ground, is kept and sent (%s)" % str(bit["struct"]["bridge"]))
		var back2: Dictionary = {}
		items._bridges.restore_state(back2, items._bridges.saved_state(bit["struct"]))
		check(back2["bridge"]["sup"] == [1.0], "a restart keeps its trestle")
		var nails: int = -1

		for n in items._site_needs(bit["struct"]["site"], bit):
			if str(n[0]) == "copper_nails":
				nails = int(n[2])

		check(nails == int(ceil(6.0 * items._bridges.metres(bit) - 0.001)) + 12, "its site asks 6 nails a metre of deck and ramp and 12 for the 1 m trestle (%d)" % nails)

	items.report_position(1, Vector3(0.0, 10.0, 0.0))


# A town crew's bridge (Lane A 40-day 870be9a0: both Mountain Rd bridges were given up). crew_place_site turns the wheel up as a player does
# until the deck clears the flood height, and the town road's own path patch at the ramp is no building in the way.
func _crew() -> void:
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(str(text))
	items.ground_height = func(_x, z): return 9.0 if z < -1.0 and z > -4.0 else 10.0   # a 1 m brook bed across the way
	items.ground_now = items.ground_height
	items.ground_material = func(_x, _z): return "loam"
	items.water_depth_at = func(p: Vector3): return 0.8 if p.z < -1.0 and p.z > -4.0 else 0.0
	items.game_seconds = func(): return 12.0 * 3600.0
	items.rain_now = func(): return 0.0
	items.edits_near = func(_point, _radius): return []
	items.setup(ItemTableScript.load_default(), DIR)
	var bp_id: String = ""

	for number in items._blueprints:
		if str(items._blueprints[number].get("structure", "")) == "crude_log_bridge":
			bp_id = str(items._blueprints[number].get("id", ""))

	var at: Vector3 = Vector3(60.0, 10.0, 0.0)
	var lift: int = items._bridges.crew_lift(at, 0, "crude_log_bridge")
	check(lift == 6, "over 0.8 m of water in a 1 m bed the crew turns the wheel 6 steps, the first that clears the flood height (%d)" % lift)
	var got: Dictionary = items.crew_place_site(bp_id, at, 0, "town_9")
	check(got.has("id"), "the crew lays the bridge over the brook, lifted; at lift 0 it was refused as too low (%s)" % str(got))
	check(lift > 0 and str(BridgeRules.shape(_cfg(), at, 0.0, lift - 1, items.ground_height, func(_x: float, z: float) -> float: return 0.8 if z < -1.0 and z > -4.0 else 0.0).get("why", "")) == "bridge_low", "one step lower is still too low: the fewest steps")
	# The road's path patch where the ramp meets the ground: trodden ground, not a building in the way (a chest there still is).
	var path_at: Vector3 = Vector3(90.0, 10.02, -0.5)
	items._items[items._next_id] = {"number": items.table.number_of("path_patch"), "count": 1, "pos": path_at, "left": 1.0e9, "struct": {"kind": "path_patch", "yaw": 0.0}}
	items._zone_add(items._next_id)
	items._next_id += 1
	var c: Dictionary = _cfg()
	var s: Dictionary = BridgeRules.shape(c, Vector3(90.0, 10.0, 0.0), 0.0, items._bridges.crew_lift(Vector3(90.0, 10.0, 0.0), 0, "crude_log_bridge"), items.ground_height)
	var room: Array = BridgeRules.room(c, Vector3(90.0, 10.0, 0.0), 0.0, s)
	var meets: bool = PlacementRules._boxes_meet(room, PlacementRules._box(items._structures["path_patch"], path_at, 0.0))
	check(meets, "the path patch's box meets the bridge's room (so the skip is what lets it through)")
	check(items._bridges._in_the_way(room) == "", "a path patch in the bridge's room is not in its way")
	items._items[items._next_id] = {"number": items.table.number_of("chest"), "count": 1, "pos": path_at, "left": 1.0e9, "struct": {"kind": "chest", "yaw": 0.0}}
	items._zone_add(items._next_id)
	items._next_id += 1
	check(items._bridges._in_the_way(room) != "", "a chest on the same spot still is in the way")


# A cost list as names and whole numbers (JSON reads its numbers as floats).
func _ints(lines: Array) -> Array:
	return lines.map(func(line): return [str(line[0]), int(line[1])])


func _bridges(items, kind: String = "crude_log_bridge") -> Array:
	var out: Array = []

	for id in items._items:
		if items._items[id].has("struct") and str(items._items[id]["struct"].get("kind", "")) == kind:
			out.append(id)

	return out
