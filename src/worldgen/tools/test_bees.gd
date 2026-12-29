extends SceneTree

# Wild bees and beehives (Dave 18 Dec 2026): a wild hive on a trunk is taken whole only with a lit Bee smoker burning in hand; without one
# its bees come out after the player and it stays. A felled tree smashes its hive and sends the swarm after the feller. A Wooden beehive
# makes Honey every honey_every_h game hours; crops within garden_m raise the pace and the amount up to double; crops near a hive yield more.
# The swarm runs on server_bees.gd: it gives up when the player is far, has run long enough, or stays under water.
#   godot --headless --path . --script res://src/worldgen/tools/test_bees.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const BeesScript := preload("res://src/stream/server_bees.gd")
const DIR := "user://test_bees"
const KEY := "bees-key-00000001"

var passes: int = 0
var failures: int = 0
var clock: Array = [10.0 * 3600.0 + 150.0 * 86400.0]   # summer: the bees work


# Stands in for ServerAnimals: the swarm row from animals.json, flat ground at 10 m, no water.
class FakeHost:
	var animals: Dictionary = {}
	var ground_height: Callable = func(_x, _z): return 10.0
	var water_level: Callable = Callable()
	var _rows: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/animals.json"))["species"]

	func species_def(sp: String) -> Dictionary:
		return _rows.get(sp, {})


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func make(wipe: bool):
	DirAccess.make_dir_recursive_absolute(DIR)

	if wipe:
		for file in DirAccess.get_files_at(DIR):
			DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 10.0
	items.cover_at = func(_p): return 1.0
	items.game_seconds = func(): return clock[0]
	items.rain_now = func(): return 0.0
	items.setup(ItemTableScript.load_default(), DIR)
	items.peer_connected_hello(1, KEY)
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	return items


# A built structure of `kind` at `at`, owned by the test player, with its store (as a finished blueprint leaves it).
func lay(items, at: Vector3, kind: String) -> int:
	var id: int = items._next_id
	items._next_id += 1
	var entry: Dictionary = {"number": items.table.number_of(kind), "count": 1, "pos": at, "left": 1.0e9, "struct": {"kind": kind, "yaw": 0.0, "owner": KEY, "uid": items._next_uid, "rolled_s": clock[0]}}
	items._chests[items._next_uid] = items._new_store(kind)
	items._next_uid += 1
	items._items[id] = entry
	items._grid_add(id, entry)
	return id


func wild_hive(items, foot: Vector3) -> int:
	var id: int = items._next_id
	items._next_id += 1
	var entry: Dictionary = {"number": items.table.number_of("wild_beehive"), "count": 1, "pos": foot + Vector3(0.3, 1.8, 0.0), "left": 1.0e9, "inst": {"tree_hive": [foot.x, foot.z]}}
	items._items[id] = entry
	return id


func honey_in(items, id: int) -> int:
	return items._chests[int(items._items[id]["struct"]["uid"])].count_of(items.table.number_of("honey"))


func open_after(items, id: int, hours: float) -> int:
	clock[0] += hours * 3600.0
	var it: Dictionary = items._items[id]
	items._beehive_catch_up(id, it, items._chests[int(it["struct"]["uid"])])
	return honey_in(items, id)


func _init() -> void:
	var items = make(true)
	var inv = items.inventory_of(1)
	var swarms: Array = []
	items.swarm_out = func(at, peer, home): swarms.append([at, peer, home])

	# The items and pieces are there.
	for name in ["bee_smoker_dark", "bee_smoker", "wild_beehive", "wooden_beehive", "honey", "honeycomb", "queen_bee"]:
		check(items.table.number_of(name) > 0, "item %s exists" % name)

	check(items._structures.has("wooden_beehive") and (items._structures["wooden_beehive"] as Dictionary).has("beehive"), "the Wooden beehive is a placed piece with a beehive row")

	# A wild hive, no smoker: the bees come out, the hive stays.
	var hive: int = wild_hive(items, Vector3(1.0, 10.0, 0.0))
	check(items.is_tree_hive(items._items[hive]), "a hive on a trunk is a tree hive")
	items._pickup(1, inv, hive)
	check(items._items.has(hive) and inv.count_of(items.table.number_of("queen_bee")) == 0, "without a lit Bee smoker the hive is not taken")
	check(swarms.size() == 1 and int(swarms[0][1]) == 1, "without a lit Bee smoker the bees come out after the player")
	items._pickup(1, inv, hive)
	check(swarms.size() == 1, "one swarm at a time out of a hive")

	# A lit Bee smoker burning in hand: the hive is taken whole.
	items._torch_seen[1] = Time.get_ticks_msec()
	items._flame_item[1] = items.table.number_of("bee_smoker")
	items._pickup(1, inv, hive)
	check(not items._items.has(hive) and inv.count_of(items.table.number_of("queen_bee")) == 1 and inv.count_of(items.table.number_of("honeycomb")) == 3 and inv.count_of(items.table.number_of("wild_beehive")) == 0, "with a lit Bee smoker the hive opens into 3 Honeycomb and its Queen bee (Dave 29 Dec 2026)")

	# A lit torch is not a smoker.
	var hive2: int = wild_hive(items, Vector3(-1.0, 10.0, 0.0))
	items._flame_item[1] = items.table.number_of("torch")
	items._pickup(1, inv, hive2)
	check(items._items.has(hive2), "a lit torch does not calm the bees")

	# A felled tree smashes its hive and the swarm goes for the feller.
	swarms.clear()
	items._hives_fall(Vector3(-1.0, 10.0, 0.0), 1)
	check(not items._items.has(hive2) and swarms.size() == 1 and int(swarms[0][1]) == 1, "a felled tree smashes its hive and the bees come for the feller")
	var broken: int = 0

	for id in items._items:
		if int(items._items[id]["number"]) == items.table.number_of("honeycomb") and (items._items[id]["pos"] as Vector3).distance_to(Vector3(-1.0, 10.0, 0.0)) < 4.0:
			broken += int(items._items[id]["count"])

	check(broken == 1, "a felled hive tree leaves 1 Honeycomb on the ground and no queen (got %d)" % broken)

	# A hive a swarm made (a saved loose row) stays a tree hive after a restart.
	var kept: int = wild_hive(items, Vector3(5.0, 10.0, 5.0))
	items._items[kept]["rot_y"] = 0.5
	items._dirty = true
	items.save()
	items._finish_writer()
	var again = make(false)
	var still: bool = false

	for id in again._items:
		if again.is_tree_hive(again._items[id]) and (again._items[id]["pos"] as Vector3).distance_to(Vector3(5.3, 11.8, 5.0)) < 0.1:
			still = true

	check(still, "a swarm-made hive is still on its trunk after a restart")
	items._items.erase(kept)

	# A Homemade beehive alone: 1 Honey a game day (Dave 29 Dec 2026, R-FOOD-ONE-HONEY: "they will keep producing honey at 1 unit per day").
	var box: int = lay(items, Vector3(200.0, 10.0, 200.0), "wooden_beehive")
	check(open_after(items, box, 48.0) == 2, "a Homemade beehive alone makes 2 Honey in 2 game days (got %d)" % honey_in(items, box))

	# The same in a full garden: double pace and double amount = 4x.
	var row: Dictionary = items._structures["wooden_beehive"]["beehive"]
	var full: int = int(row.get("garden_full", 40))

	for i in full:
		items._crops[items._bed_key(Vector3(200.0 + float(i % 8) * 2.0, 10.0, 200.0 + float(floori(i / 8.0)) * 2.0))] = {"crop": 1, "sown": 0, "age": 0.0, "wet": 0, "day": 0, "compost": false}

	check(is_equal_approx(items.garden_bonus(Vector3(200.0, 10.0, 200.0), row), 1.0), "a full garden gives the whole bonus")
	check(open_after(items, box, 48.0) == 2 + 8, "a Homemade beehive in a full garden makes 8 Honey in 2 game days (got %d)" % (honey_in(items, box) - 2))
	check(is_equal_approx(items.garden_bonus(Vector3(-200.0, 10.0, -200.0), row), 0.0), "no garden, no bonus")

	# Crops near a hive yield more; crops far off do not.
	check(is_equal_approx(items._hive_yield_x(Vector3(210.0, 0.0, 210.0)), float(row.get("crop_yield_x", 1.25))), "a crop within 30 m of a Wooden beehive yields more")
	check(is_equal_approx(items._hive_yield_x(Vector3(260.0, 0.0, 260.0)), 1.0), "a crop past 30 m of a Wooden beehive yields the same")
	var wheat_def: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/crops.json"))["crops"]["wheat"]
	var roll_rng := RandomNumberGenerator.new()
	var near_least: int = 1000000
	var far_most: int = 0

	for k in 20:   # Dave 18 Dec 2026: one grain plant gives 60 to 375, the lower half with no bees, the upper half with bees
		roll_rng.seed = k
		near_least = mini(near_least, items._grain_sheaves(wheat_def, roll_rng, Vector3(210.0, 0.0, 210.0)))
		far_most = maxi(far_most, items._grain_sheaves(wheat_def, roll_rng, Vector3(260.0, 0.0, 260.0)))

	check(near_least >= 124 and far_most <= 126, "grain near a Wooden beehive rolls the upper half (%d sheaves or more), far from one the lower half (%d at most)" % [near_least, far_most])

	# The store fills to honey_max and no more.
	open_after(items, box, 240.0)
	check(honey_in(items, box) == int(row.get("honey_max", 20)), "a Homemade beehive stops at %d Honey" % int(row.get("honey_max", 20)))

	# Beeswax comes with the honey: honey_max Honey at 0.25 a Honey (QA #147).
	var wax: int = items._chests[int(items._items[box]["struct"]["uid"])].count_of(items.table.number_of("beeswax"))
	check(wax == floori(float(row.get("honey_max", 20)) * float(row.get("wax_per_honey", 0.0))), "a Homemade beehive makes Beeswax with its Honey (got %d)" % wax)
	var candle: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/recipes.json"))["recipes"].get("beeswax_candle", {})
	check(str((candle.get("gives", [""]) as Array)[0]) == "candle", "Beeswax makes Candles")

	# Seasons: autumn half pace, winter none.
	var fall: int = lay(items, Vector3(-200.0, 10.0, -200.0), "wooden_beehive")
	items.season_at = func(_p): return "autumn"
	check(open_after(items, fall, 48.0) == 1, "a Homemade beehive makes 1 Honey in 2 game days in autumn (got %d)" % honey_in(items, fall))
	items.season_at = func(_p): return "winter"
	check(open_after(items, fall, 48.0) == 1, "a Homemade beehive makes no Honey in winter (got %d)" % honey_in(items, fall))
	items.season_at = Callable()

	# The swarm: chases, gives up past give_up_m, or under water.
	var bees = BeesScript.new()
	var where: Array = [Vector3(0.0, 10.0, 0.0)]
	var wet: Array = [false]
	var told: Array = []
	var hurt: Array = []
	bees.peer_at = func(_p): return where[0]
	bees.under_water = func(_p): return wet[0]
	bees.tell = func(_p, text): told.append(text)
	bees.hurt_player = func(_p, hp, _floor, _from): hurt.append(hp)
	bees.new_hive = func(_n, _a, _b): return Vector3.INF
	var host := FakeHost.new()
	bees.host = host
	var a: Dictionary = {"id": 7, "sp": "bee_swarm", "pos": Vector3(1.0, 10.0, 0.0), "swarm_peer": 1, "swarm_home": Vector3.INF, "swarm_t": 0.0, "sting_cd": 0.0, "under_s": 0.0, "state": bees.CHASE}
	host.animals[7] = a
	bees.step(a, 0.5)
	check(hurt.size() == 1, "a swarm beside the player stings")
	wet[0] = true

	for i in 10:
		if host.animals.has(7):
			bees.step(a, 0.5)

	check(not host.animals.has(7), "a player under water for 5 s loses the bees; with no tree near they fly off")
	check(told.has("The bees lose interest and fly off."), "the player is told the bees lose interest")

	print("bee tests: %d failures" % failures)
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
