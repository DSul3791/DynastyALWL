extends SceneTree

# Chicken coops (Dave 2 Dec 2026, R-ANIMAL-CHICKEN-COOP): "if we catch wild chickens in our stick trap, you get them as an item probably called
# live chicken ... you can put them in your chicken coop and as long as you keep seeds of any type in your chicken coop to feed them, they will
# stay within 10 m of your chicken coop ... overtime each chicken will produce eggs and we can a chicken coop for each building tier".
# On the real items module and data: a coop for each tier; a chicken in a stick trap is kept alive and taken out as a Live chicken; a Live
# chicken set down by a coop goes into it, far from one it runs off; a fed coop's hens eat seed by weight and lay eggs into it, hour by hour
# after time away; the coop's hours survive a restart; the hens are tied within 10 m.
# Coop tiers (Dave 4 Dec 2026, R-ANIMAL-COOP-TIERS): 5 birds in the first tier and 5 more each tier up, a 30-slot store, each tier bigger by its
# bird count; any seed, fruit, vegetable, plant material or worm feeds them; pheasants and grouse lay their own eggs; with no food they stop
# laying and after 3 game days one dies each game day, left in the coop as its carcass, the owner told; a hammer builds a coop up a tier.
#   godot --headless --path . --script res://src/worldgen/tools/test_chicken_coop.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const CarryRules := preload("res://src/shared/carry_rules.gd")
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

# Wheat by real weight (Dave 18 Dec 2026, R-FARM-GRAIN-LOOP: a grain is 45 mg): the grains that weigh `kg`.
func grain(items, kg: float) -> int:
	return ceili(kg / CarryRules.weight_of("wheat", items._carry_cfg))


func _init() -> void:
	var items = make(true)
	var coops = items.coops
	coops.cfg["male_share"] = 0.0   # every wild bird a hen here; males are test_coop_breeding's
	var hen: int = items.table.number_of("live_chicken")
	var egg: int = items.table.number_of("egg")
	var wheat: int = items.table.number_of("wheat")

	# The data: a coop for each of the seven building tiers, 5 birds more each tier up, 30 slots, its floor growing with its birds.
	var tiers: Array = ["crude_chicken_coop", "rustic_chicken_coop", "chicken_coop", "sturdy_chicken_coop", "superior_chicken_coop", "engineered_chicken_coop", "fortified_chicken_coop"]

	for i in tiers.size():
		var row: Dictionary = items._structures.get(tiers[i], {})
		var birds: int = int(row.get("coop", {}).get("hens", 0))
		var area: float = float(row.get("footprint_x", 0.0)) * float(row.get("footprint_z", 0.0))
		check(coops.is_coop(tiers[i]) and birds == 5 * (i + 1) and int(row.get("slots", 0)) == 30, "%s holds %d birds (5 more each tier), 30 slots" % [tiers[i], birds])
		check(absf(area / (1.6 * 1.2) - float(i + 1)) < 0.05 and absf(float(row["coop"].get("scale", 0.0)) - sqrt(float(i + 1))) < 0.001, "%s is %.2f times the first tier's floor (%d)" % [tiers[i], area / 1.92, i + 1])
		check(float(row["coop"].get("height", 0.0)) >= 1.0 and float(row["coop"].get("height", 0.0)) <= 1.5, "%s grows only a little in height (%.2f)" % [tiers[i], float(row["coop"].get("height", 0.0))])
		check(coops.next_tier(tiers[i]) == (str(tiers[i + 1]) if i + 1 < tiers.size() else ""), "%s builds up to the next tier" % tiers[i])

	check(float(coops.cfg["keep_m"]) == 10.0, "hens are kept within 10 m (Dave)")
	check(hen > 0 and egg > 0 and coops.is_feed("wheat") and coops.is_feed("seed_bundle") and coops.is_feed("oak_seed"), "seeds of any type feed them")
	check(coops.is_feed("berries") and coops.is_feed("carrot") and coops.is_feed("apple_early") and coops.is_feed("worm") and coops.is_feed("plant_fibre") and coops.is_feed("leaves") and coops.is_feed("acorns"), "worms, fruit, vegetables and plant materials feed them (Dave)")
	check(not coops.is_feed("stone") and not coops.is_feed("log") and not coops.is_feed("birch_bark") and not coops.is_feed("raw_meat"), "stone, wood, bark and meat do not")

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
	box.add(hen, 6)
	check(coops.hens(coop) == 5, "a Crude coop keeps 5 hens; the rest wait in it")
	box.remove(hen, 5)

	# Fed: 0.2 kg of wheat feeds two hens (0.12 kg a day each) about 20 game hours; they lay into the coop (a sure egg each hour here).
	coops.cfg["lay"]["live_chicken"] = ["egg", 24.0]
	var muck_day: float = float(coops.cfg["manure"]["per_day"])
	coops.cfg["manure"]["per_day"] = 12.0   # half a Manure an hour each, so 20 fed hours of 2 hens leave about 20
	box.add(wheat, grain(items, 0.2))
	coops.catch_up(coop)   # its hours start now
	clock[0] += 24.0 * 3600.0
	check(coops.catch_up(coop), "a day later its hours are worked out")
	var eggs: int = box.count_of(egg)
	check(box.count_of(wheat) == 0 and eggs >= 38 and eggs <= 42, "the wheat is eaten, about 20 fed hours of 2 hens laid (%d eggs)" % eggs)
	var muck: int = box.count_of(items.table.number_of("manure"))
	check(muck >= 18 and muck <= 22 and muck_day > 0.0, "the fed hens leave their manure in the coop, hour by hour (QA #118: %d)" % muck)
	box.remove(items.table.number_of("manure"), muck)
	coops.cfg["manure"]["per_day"] = muck_day
	check(int(items._items[coop]["struct"].get("hungry_h", 0)) >= 2 and coops.hens(coop) == 2, "the hours after it ran out they went hungry, still home (%d h)" % int(items._items[coop]["struct"].get("hungry_h", 0)))
	check(said.any(func(t): return "has no food left" in str(t)), "the owner is told the coop has no food left")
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

	# No food: no eggs; after 3 game days without food one hen dies each game day, left in the coop as a Whole chicken; the eggs stay.
	var whole: int = again.table.number_of("whole_chicken")
	clock[0] += 24.0 * 3600.0
	again.coops.catch_up(found)
	check(found != 0 and again.coops.hens(found) == 2 and box_of(again, found).count_of(egg) == eggs, "a day more without food: both hens alive, no eggs laid")
	clock[0] += 48.0 * 3600.0
	check(found != 0 and again.coops.catch_up(found) and again.coops.hens(found) == 1 and box_of(again, found).count_of(whole) == 1, "past 3 game days without food one hen has died, its carcass in the coop")
	clock[0] += 24.0 * 3600.0
	check(found != 0 and again.coops.catch_up(found) and again.coops.hens(found) == 0 and box_of(again, found).count_of(whole) == 2, "a game day later the next one")
	check(found != 0 and box_of(again, found).count_of(egg) == eggs, "the eggs stay in the coop")

	# Pheasants and grouse lay their own eggs (Dave 4 Dec 2026: "pheasant and grouse lay egss too").
	var second: int = lay_coop(items, Vector3(40.0, 10.0, 0.0), "rustic_chicken_coop")
	var nest = box_of(items, second)
	nest.add(items.table.number_of("live_pheasant"), 2)
	nest.add(items.table.number_of("live_grouse"), 2)
	nest.add(items.table.number_of("carrot"), 20)
	coops.cfg["lay"]["live_pheasant"] = ["pheasant_egg", 24.0]
	coops.cfg["lay"]["live_grouse"] = ["grouse_egg", 24.0]
	coops.catch_up(second)
	clock[0] += 3.0 * 3600.0
	coops.catch_up(second)
	check(nest.count_of(items.table.number_of("pheasant_egg")) >= 4 and nest.count_of(items.table.number_of("grouse_egg")) >= 4 and nest.count_of(items.table.number_of("carrot")) < 20, "pheasants and grouse fed on carrots lay their own eggs")

	# The hammer builds a coop up a tier where it stands: the Rustic coop's materials make it a Refined coop, its birds and eggs kept.
	var inv = items.inventory_of(1)
	inv.add(items.table.number_of("stone_hammer"), 1)
	var hammer: int = -1

	for slot in inv.slot_count:
		if hammer < 0 and int(inv.numbers[slot]) == items.table.number_of("stone_hammer"):
			hammer = slot

	items._upgrade_coop(1, inv, second, hammer)
	check(str(items._items[second]["struct"]["kind"]) == "rustic_chicken_coop" and said.any(func(t): return "needs" in str(t)), "without the materials it says what the next tier needs")
	items._items[second]["struct"]["pen_tame"] = {}
	items._items[second]["struct"]["pen_trust"] = {"live_pheasant": 5}   # untamed pheasants on their way to tame
	inv.add(items.table.number_of("lumber"), 12)
	inv.add(items.table.number_of("hardwood_board"), 2)
	inv.add(items.table.number_of("copper_nails"), 16)
	items._upgrade_coop(1, inv, second, hammer)
	check(str(items._items[second]["struct"]["kind"]) == "chicken_coop" and coops.pen("chicken_coop")["room"] == 15 and box_of(items, second) == nest and nest.count_of(items.table.number_of("live_pheasant")) == 2, "with them it is a Refined coop for 15 birds, its store and birds kept")
	check(int(items._items[second]["struct"]["pen_trust"].get("live_pheasant", 0)) == 5, "building it up does not start the taming again")
	check(inv.count_of(items.table.number_of("lumber")) == 0 and items._items[second]["number"] == items.table.number_of("chicken_coop"), "the materials are spent; it is a Refined coop item now")

	# A hen walking about its coop is tied within 10 m, tame, off the coop itself.
	var bird: Dictionary = {}
	coops.tether(bird, coop, Vector3(0.0, 10.0, 20.0))
	check(float(bird["hob_m"]) == 10.0 and int(bird["coop"]) == coop and float(bird["tame"]) == 1.0 and (bird["hob_avoid"] as Array).size() == 1, "a hen is tied within 10 m of its coop, tame")
	var big: Dictionary = {}
	coops.tether(big, second, Vector3(40.0, 10.0, 0.0))
	check(float(big["hob_avoid"][0][1]) > float(bird["hob_avoid"][0][1]) * 1.6, "a bigger coop keeps its birds off a bigger house")

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
