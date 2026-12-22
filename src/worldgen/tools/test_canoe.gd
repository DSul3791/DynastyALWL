extends SceneTree

# The Outrigged Canoe (Dave 13 Dec 2026, docs/design/OutriggedCanoe.md): the Log raft system with the canoe numbers (src/stream/server_rafts.gd).
# The wind sum: speed = sail share x min(wind m/s x 0.70 x heading table, 6.2 m/s); the table is fastest across the wind and nothing drives past
# 135 degrees off downwind (within 45 degrees of the wind). On the server: the hammer blueprint is refused far out at sea and goes down within
# 20 m of the shore; filled, it is a canoe with its anchor down; its own store takes 600 kg (like a wagon); it sails across the wind.
#   godot --headless --path . --script res://src/worldgen/tools/test_canoe.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const RaftsScript := preload("res://src/stream/server_rafts.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const HeldTool := preload("res://src/worldgen/tools/held_tool.gd")
const DIR := "user://test_canoe"
const SHORE_X := 300.0   # dry land from x 300 on

var passes: int = 0
var failures: int = 0
var said: Array = []
var weather: Dictionary = {"wind": 0.0, "wind_dir": PI * 0.5}   # wind_dir PI/2: the wind blows toward +Z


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


func _rows() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]


func _shared() -> void:
	var c: Dictionary = RaftsScript.cfg_of(_rows().get("outrigged_canoe", {}))
	var raft: Dictionary = RaftsScript.cfg_of(_rows().get("log_raft", {}))
	var down: float = PI * 0.5   # the wind blows toward +Z: a bow at yaw 0 points straight downwind
	check(not c.is_empty() and c.has("polar"), "the canoe row has a raft block with a heading table (%s)" % str(c.keys()))
	check(is_equal_approx(RaftsScript.polar_at(c["polar"], 90.0), 1.0) and is_equal_approx(RaftsScript.polar_at(c["polar"], 0.0), 0.75), "the table: 1.0 across the wind, 0.75 downwind")
	check(is_equal_approx(RaftsScript.polar_at(c["polar"], 105.0), 0.925), "straight lines between rows: 105 degrees is half way from 1.0 to 0.85")
	check(is_equal_approx(RaftsScript.wind_speed(c, 6.0, 90.0, down), 4.2), "6 m/s across the wind: 6 x 0.70 x 1.0 = 4.2 m/s (%s)" % RaftsScript.wind_speed(c, 6.0, 90.0, down))
	check(is_equal_approx(RaftsScript.wind_speed(c, 6.0, -135.0, down), 6.0 * 0.7 * 0.6), "45 degrees off the wind still sails (Dave 13 Dec 2026)")
	check(RaftsScript.wind_speed(c, 6.0, 150.0, down) == 0.0 and RaftsScript.wind_speed(c, 6.0, 180.0, down) == 0.0, "closer than 45 degrees to the wind the sail does not drive")
	check(is_equal_approx(RaftsScript.wind_speed(c, 30.0, 90.0, down), 6.2), "a gale is capped at 6.2 m/s (12 knots)")
	check(RaftsScript.wind_speed(c, 6.0, 0.0, down) > RaftsScript.wind_speed(raft, 6.0, 0.0, down) * 1.4, "much faster than the raft, also straight downwind")
	check(is_equal_approx(RaftsScript.wind_speed(raft, 6.0, 30.0, down), 2.1 * cos(deg_to_rad(30.0))), "the raft keeps its cos rule (no table)")


func _canoes(items) -> Array:
	var out: Array = []

	for id in items._items:
		if items._items[id].has("struct") and str(items._items[id]["struct"].get("kind", "")) == "outrigged_canoe":
			out.append(int(id))

	return out


func _server() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(str(text))
	items.send_raft_captain = func(_p, _id): pass
	items.ground_height = func(_x, _z): return -3.0
	items.ground_now = func(_x, _z): return -3.0
	items.ground_material = func(_x, _z): return "sand"
	items.game_seconds = func(): return 12.0 * 3600.0
	items.rain_now = func(): return 0.0
	items.edits_near = func(_point, _radius): return []
	items.water_depth_at = func(pos: Vector3) -> float: return 3.0 if pos.x < SHORE_X else 0.0
	items.water_level_at = func(_pos: Vector3) -> float: return 0.0
	items.weather_now = func() -> Dictionary: return weather
	items.setup(ItemTableScript.load_default(), DIR)
	items.peer_connected_hello(1, "canoe-key-00001")
	var bp: Dictionary = {}

	for number in items._blueprints:
		if str(items._blueprints[number].get("structure", "")) == "outrigged_canoe":
			bp = items._blueprints[number]

	check(not bp.is_empty() and str(bp["category"]) == "Boats", "the Outrigged Canoe is a hammer blueprint under Boats")

	if bp.is_empty():
		return

	var inv = items.inventory_of(1)
	inv.add(items.table.number_of("wooden_hammer"), 1)
	inv.move(inv.numbers.find(items.table.number_of("wooden_hammer")), 0)

	# Far out at sea: refused, with why.
	items.report_position(1, Vector3(0.0, 0.5, 0.0))
	said.clear()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 0, 0, Vector3(0.0, 0.0, 4.0))
	check(_canoes(items).is_empty() and str(said).contains("near the beach"), "far from the shore it is refused (%s)" % str(said))

	# Near the beach, on deep enough water: a site, filled with the hammer.
	items.report_position(1, Vector3(285.0, 0.5, 0.0))
	said.clear()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 0, 0, Vector3(285.0, 0.0, 4.0))
	var ids: Array = _canoes(items)
	check(ids.size() == 1 and items._items[ids[0]]["struct"].has("site"), "within 20 m of the shore the blueprint goes down (%s)" % str(said))

	if ids.size() != 1:
		return

	for need in bp["cost"]:
		inv.add(items.table.number_of(str(need[0])), int(need[1]))

	check(HeldTool.hit_site(items, ids[0]) and items._rafts.is_raft(items._items[ids[0]]) and bool(items._items[ids[0]]["struct"]["raft"]["anchor"]), "filled, it is a canoe with its anchor down")
	var id: int = ids[0]
	var uid: int = int(items._items[id]["struct"].get("uid", 0))
	check(uid != 0 and items._chests.has(uid), "it has its own store, like a wagon (uid %d)" % uid)
	check(is_equal_approx(items._carts.room_kg(id), 600.0), "its store takes 600 kg (%s)" % items._carts.room_kg(id))

	# Sail it across the wind: the bow at +X (yaw 90), the wind toward +Z.
	items._items[id]["struct"]["yaw"] = 90.0
	items.report_position(1, items._rafts.tiller_pos(items._items[id]))
	weather = {"wind": pow(6.0 / 20.0, 1.0 / 1.3), "wind_dir": PI * 0.5}   # 6 m/s (Weather.wind_mps: 20 x wind^1.3)
	items._rafts.action(1, 0, id)        # take the steering paddle
	items._rafts.action(1, 5, 0)         # X: lift the anchor
	items._rafts.action(1, 2, 0)
	items._rafts.action(1, 2, 0)
	items._rafts.action(1, 2, 0)         # W three times: full sail
	var start: Vector3 = items._items[id]["pos"]
	var t: float = 0.0

	while t < 3.0:
		items._rafts.tick(0.2)
		t += 0.2

	var moved: Vector3 = (items._items[id]["pos"] as Vector3) - start
	check(moved.x > 1.0 and absf(moved.z) < 0.5, "it sails across the wind, where the raft could not (%s)" % str(moved))

	# G12 boat trade: storm waves under way on the sea wash cargo overboard, once a minute ceil(25 percent) of one stack (structures.json wash).
	var stone: int = items.table.number_of("stone")
	var sea: Array = ["sea_mid"]
	items.water_kind_at = func(_x, _z): return {"kind": sea[0], "depth": 3.0}
	items._rafts.action(1, 3, 0)
	items._rafts.action(1, 3, 0)
	items._rafts.action(1, 3, 0)         # S three times: sail furled, anchor up, it drifts slowly downwind (+Z, deep water all along)
	items._chests[uid].add(stone, 8)
	weather = {"wind": 0.6, "wind_dir": PI * 0.5, "storm": 0.8}
	said.clear()
	_run(items, 61.0)
	check(items._chests[uid].count_of(stone) == 6, "a storm under way: one wave in a minute takes 2 of 8 stone (%d left)" % items._chests[uid].count_of(stone))
	check(str(said).count("The sea is rough") == 1 and str(said).contains("washed overboard"), "the captain is warned once and told what went over (%s)" % str(said))
	items._rafts.action(1, 5, 0)         # X: anchor down
	_run(items, 121.0)
	check(items._chests[uid].count_of(stone) == 6, "at anchor the storm takes nothing (%d)" % items._chests[uid].count_of(stone))
	items._rafts.action(1, 0, id)        # take the paddle again if the anchor let it go
	items._rafts.action(1, 5, 0)         # X: anchor up
	sea[0] = "river"
	_run(items, 121.0)
	check(items._chests[uid].count_of(stone) == 6, "on a river the waves take nothing (%d)" % items._chests[uid].count_of(stone))
	sea[0] = "sea_mid"
	weather = {"wind": 0.6, "wind_dir": PI * 0.5, "storm": 0.3}
	_run(items, 121.0)
	check(items._chests[uid].count_of(stone) == 6, "wind without a storm (waves under 0.5) takes nothing (%d)" % items._chests[uid].count_of(stone))
	weather = {"wind": 0.6, "wind_dir": PI * 0.5, "storm": 0.8}
	items._rafts.release(1, "")
	items.report_position(1, Vector3(-500.0, 0.5, 0.0))   # off the boat, far away: nobody aboard
	_run(items, 121.0)
	check(items._chests[uid].count_of(stone) == 6 and items._items.has(id), "with nobody aboard the drifting canoe loses nothing (%d)" % items._chests[uid].count_of(stone))
	weather = {"wind": 0.0, "wind_dir": PI * 0.5}
	items._chests[uid].remove(stone, items._chests[uid].count_of(stone))

	# Broken up (a hard grounding or wear), its store washes up whole on the shore.
	items._chests[uid].add(stone, 7)
	check(items._rafts.hit(id, 9999.0, "test") and not items._items.has(id) and not items._chests.has(uid), "a canoe that breaks apart is gone, store and all")
	var ashore: int = 0

	for wid in items._items:
		var w: Dictionary = items._items[wid]

		if not w.has("struct") and int(w.get("number", 0)) == stone and float((w["pos"] as Vector3).x) >= SHORE_X:
			ashore += int(w["count"])

	check(ashore == 7, "its store washed up whole on the shore (%d of 7 stones)" % ashore)


func _run(items, seconds: float) -> void:
	var t: float = 0.0

	while t < seconds:
		items._rafts.tick(0.2)
		t += 0.2
