extends SceneTree

# Chicken coops (Dave 2 Dec 2026, R-ANIMAL-CHICKEN-COOP): "if we catch wild chickens in our stick trap, you get them as an item probably called
# live chicken ... you can put them in your chicken coop and as long as you keep seeds of any type in your chicken coop to feed them, they will
# stay within 10 m of your chicken coop ... overtime each chicken will produce eggs and we can a chicken coop for each building tier".
# On the real items module and data: a coop for each tier; a chicken in a stick trap is kept alive and taken out as a Live chicken; a Live
# chicken set down by a coop goes into it, far from one it runs off; a fed coop's hens eat seed by weight and lay eggs into it, hour by hour
# after time away; a game day with no seed and they go wild; the coop's hours survive a restart; the hens are tied within 10 m.
#   godot --headless --path . --script res://src/worldgen/tools/test_chicken_coop.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const DIR := "user://test_chicken_coop"
const KEY := "coop-key-00000001"

var passes: int = 0
var failures: int = 0
var clock: Array = [10.0 * 3600.0 + 50.0 * 86400.0]
var said: Array = []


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
	items.send_notice = func(_p, t): said.append(str(t))
	items.ground_height = func(_x, _z): return 10.0
	items.cover_at = func(_p): return 1.0
	items.game_seconds = func(): return clock[0]
	items.rain_now = func(): return 0.0
	items.setup(ItemTableScript.load_default(), DIR)
	items._fate_rng.seed = 21
	items.peer_connected_hello(1, KEY)
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	return items


# A built coop of `kind` at `at`, owned by the test player, with its store (as a finished blueprint leaves it).
func lay_coop(items, at: Vector3, kind: String) -> int:
	var id: int = items._next_id
	items._next_id += 1
	var entry: Dictionary = {"number": items.table.number_of(kind), "count": 1, "pos": at, "left": 1.0e9, "struct": {"kind": kind, "yaw": 0.0, "owner": KEY, "uid": items._next_uid}}
	items._chests[items._next_uid] = items._new_store(kind)
	items._next_uid += 1
	items._items[id] = entry
	items._grid_add(id, entry)
	return id


func box_of(items, id: int):
	return items._chests[int(items._items[id]["struct"]["uid"])]


func _init() -> void:
	var items = make(true)
	var coops = items.coops
	var hen: int = items.table.number_of("live_chicken")
	var egg: int = items.table.number_of("egg")
	var wheat: int = items.table.number_of("wheat")

	# The data: a coop for each of the seven building tiers, each holding more hens than the one below; hens kept within 10 m.
	var tiers: Array = ["crude_chicken_coop", "rustic_chicken_coop", "chicken_coop", "sturdy_chicken_coop", "superior_chicken_coop", "engineered_chicken_coop", "fortified_chicken_coop"]
	var last: int = 0

	for kind in tiers:
		var row: Dictionary = items._structures.get(kind, {})
		check(coops.is_coop(kind) and int(row["coop"]["hens"]) > last and int(row.get("slots", 0)) % 6 == 0, "%s is a coop, holds more hens than the tier below (%d), slots in rows of 6" % [kind, int(row.get("coop", {}).get("hens", 0))])
		last = int(row.get("coop", {}).get("hens", 0))

	check(float(coops.cfg["keep_m"]) == 10.0, "hens are kept within 10 m (Dave)")
	check(hen > 0 and egg > 0 and coops.is_feed("wheat") and coops.is_feed("seed_bundle") and coops.is_feed("oak_seed") and not coops.is_feed("berries"), "seeds of any type feed them; berries do not")

	# A chicken in the stick trap stays alive in it; E takes it out as a Live chicken.
	var traps = items._traps
	var trap: int = items._next_id
	items._next_id += 1
	items._items[trap] = {"number": items.table.number_of("bird_trap_set"), "count": 1, "pos": Vector3(60.0, 10.0, 0.0), "left": 1.0e9, "struct": {"kind": "bird_trap_set", "yaw": 0.0}}
	traps.on_placed(1, trap)
	traps._lay_catch(trap, "chicken", traps.of("bird_trap_set"))
	var tst: Dictionary = items._items[trap]["struct"]
	check(str(tst.get("live", "")) == "chicken" and not items._items.has(int(tst.get("catch", 0))) and traps.holds(tst), "a chicken caught in the stick trap is kept alive in it, no carcass")
	check(str(items._struct_extra(items._items[trap]).get("live", "")) == "chicken", "the client is told the trap holds a live chicken")
	tst["bait"] = "wheat"
	tst["away_at"] = clock[0] - 5.0 * 3600.0
	check(not traps.check_away(trap), "a trap holding a live chicken catches nothing more")
	check(traps.collect(1, trap) and items.inventory_of(1).count_of(hen) == 1 and not tst.has("live"), "E takes it out as a Live chicken")

	# Set down by a coop it goes in; far from any coop it runs off and nothing lies there.
	var coop: int = lay_coop(items, Vector3(0.0, 10.0, 20.0), "crude_chicken_coop")
	check(coops.coops.has(coop), "a built coop is noted")
	var box = box_of(items, coop)
	var ground_before: int = items._items.size()
	check(items.drop_in_world(hen, 1, Vector3(4.0, 10.0, 24.0)) and box.count_of(hen) == 1 and coops.hens(coop) == 1, "a Live chicken set down 6 m from the coop goes into it")
	check(items.drop_in_world(hen, 1, Vector3(200.0, 10.0, 200.0)) and items._items.size() == ground_before and box.count_of(hen) == 1, "set down far from any coop it runs off: nothing lies there")
	box.add(hen, 4)
	check(coops.hens(coop) == 3, "a Crude coop keeps 3 hens; the rest wait in it")
	box.remove(hen, 3)

	# Fed: one wheat (0.2 kg) feeds two hens (0.12 kg a day each) about 20 game hours; they lay into the coop (a sure egg each hour here).
	coops.cfg["eggs_per_day"] = 24.0
	box.add(wheat, 1)
	coops.catch_up(coop)   # its hours start now
	clock[0] += 24.0 * 3600.0
	check(coops.catch_up(coop), "a day later its hours are worked out")
	var eggs: int = box.count_of(egg)
	check(box.count_of(wheat) == 0 and eggs >= 38 and eggs <= 42, "the wheat is eaten, about 20 fed hours of 2 hens laid (%d eggs)" % eggs)
	check(int(items._items[coop]["struct"].get("hungry_h", 0)) >= 2 and coops.hens(coop) == 2, "the hours after it ran out they went hungry, still home (%d h)" % int(items._items[coop]["struct"].get("hungry_h", 0)))
	var goals: Dictionary = items._goal_state_of(1)
	check(not goals.is_empty() and int(goals["goal_counts"].get(items._goal_count_key("coop_egg", ""), 0)) >= 1, "the first egg counts for the goal \"Keep hens for eggs\"")

	# Restart: the coop's hours, its hunger and its store come back.
	items._dirty = true
	items.save()
	items._finish_writer()
	var rolled: float = float(items._items[coop]["struct"]["rolled_s"])
	var hungry: int = int(items._items[coop]["struct"]["hungry_h"])
	var again = make(false)
	var found: int = 0

	for id in again._items:
		if str(again._items[id].get("struct", {}).get("kind", "")) == "crude_chicken_coop":
			found = int(id)

	check(found != 0 and again.coops.coops.has(found), "the coop is there after a restart and noted again")
	check(found != 0 and absf(float(again._items[found]["struct"].get("rolled_s", 0.0)) - rolled) < 1.0 and int(again._items[found]["struct"].get("hungry_h", 0)) == hungry, "its hours and hunger survive the restart")
	check(found != 0 and again.coops.hens(found) == 2 and box_of(again, found).count_of(egg) == eggs, "its hens and eggs survive the restart")

	# A game day with no seed: the hens go wild, their Live chickens leave the coop; the eggs stay.
	clock[0] += 24.0 * 3600.0
	check(found != 0 and again.coops.catch_up(found) and again.coops.hens(found) == 0 and box_of(again, found).count_of(hen) == 0, "a day with no seed and the hens go wild")
	check(found != 0 and box_of(again, found).count_of(egg) == eggs, "the eggs stay in the coop")

	# A hen walking about its coop is tied within 10 m, tame, off the coop itself.
	var bird: Dictionary = {}
	coops.tether(bird, coop, Vector3(0.0, 10.0, 20.0))
	check(float(bird["hob_m"]) == 10.0 and int(bird["coop"]) == coop and float(bird["tame"]) == 1.0 and (bird["hob_avoid"] as Array).size() == 1, "a hen is tied within 10 m of its coop, tame")

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
