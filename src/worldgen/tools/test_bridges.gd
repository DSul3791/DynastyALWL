extends SceneTree

# Bridges (Dave 5 Dec 2026, R-BUILD-BRIDGES; docs/design/BRIDGES.md, src/shared/bridge_rules.gd, src/stream/server_bridges.gd). The shared
# shape: the deck rests on the higher bank, a 1 in 6 ramp at each end runs down to the ground and 1 m into it, a ramp may fall at most 5 m (Dave
# 24 Oct 2026), ground rising into the deck refuses it, the wheel lifts it. On the server: placed with the hammer it is a site whose ramps come
# from the server's own ground and are sent on its row, its cost is by the metre of deck and ramp, a restart keeps the ramps, a take-down gives
# back what its length cost.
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


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	_shared()
	_server()
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


func _cfg() -> Dictionary:
	var rows: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]
	return BridgeRules.cfg_of(rows["crude_log_bridge"])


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
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 0, 0, Vector3(0.0, 10.0, -20.0))
	check(_bridges(items).is_empty() and said.size() > 0 and str(said[-1]).contains("far"), "aimed 20 m off: too far (%s)" % str(said))

	# Placed from the near end, looking north: a site whose ramps the server worked out.
	said.clear()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 0, 0, Vector3(0.0, 10.0, -1.0))
	var ids: Array = _bridges(items)
	check(ids.size() == 1, "placed with the hammer (%s)" % str(said))

	if ids.is_empty():
		return

	var id: int = ids[0]
	var it: Dictionary = items._items[id]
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

	# The cap per chunk, as every piece has.
	items._structures["crude_log_bridge"]["cap_per_chunk"] = 1
	said.clear()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 0, 90, Vector3(4.0, 10.0, 0.0))
	check(_bridges(items).size() == 1 and str(said[-1]).contains("Too many"), "past the cap for the chunk, refused (%s)" % str(said))


func _bridges(items) -> Array:
	var out: Array = []

	for id in items._items:
		if items._items[id].has("struct") and str(items._items[id]["struct"].get("kind", "")) == "crude_log_bridge":
			out.append(id)

	return out
