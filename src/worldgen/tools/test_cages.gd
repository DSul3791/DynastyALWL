extends SceneTree

# Cages (Dave 4 Dec 2026, R-ANIMAL-CAGES): "there should be some sort of a cage to put them in until they are tamed. we should probably make a
# large rabbit cage you can put a few rabbits in. you need to keep berries and or vegetables or leaves in the cages/pens inventory to feed
# them. the bird cage will be similar. you can put the bird in the inventory and it will show up as a bird in the cage. there can be
# different sizes and qulities of bird cages. they can also go in chicken coops."
# On the real items module and data: an Animal cage (once the Rabbit cage) and three bird cages of different sizes; a live animal set down by a cage goes into it up
# to its room; rabbits eat greens by weight (not seed), birds eat seed; each fed game hour builds trust and at the kind's taming days they are
# tame; a new wild one restarts the count for the untamed ones only; the taming survives a restart; with no food no taming, and after 3 game days one dies each game day, left as its carcass (R-ANIMAL-COOP-TIERS: cages the same as coops);
# untamed ones sit in the cage, tame ones walk about it.
#   godot --headless --path . --script res://src/worldgen/tools/test_cages.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const CarryRules := preload("res://src/shared/carry_rules.gd")
const DIR := "user://test_cages"
const KEY := "cage-key-00000001"

var passes: int = 0
var failures: int = 0
var clock: Array = [10.0 * 3600.0 + 50.0 * 86400.0]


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
	items.coops.cfg["litters"] = {}   # no young here: rabbit breeding is test_rabbit_breeding's
	items._fate_rng.seed = 33
	items.peer_connected_hello(1, KEY)
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	return items


# A built cage of `kind` at `at`, owned by the test player, with its store (as a finished blueprint leaves it).
func lay(items, at: Vector3, kind: String) -> int:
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


func goal_count(items, event: String) -> int:
	return int(items._goal_state_of(1).get("goal_counts", {}).get(items._goal_count_key(event, ""), 0))


func _all_in(coops, id: int) -> int:
	return coops._all(coops.held(id))


func pass_hours(coops, id: int, h: float) -> bool:
	clock[0] += h * 3600.0
	return coops.catch_up(id)

# Wheat by real weight (Dave 18 Dec 2026, R-FARM-GRAIN-LOOP: a grain is 45 mg): the grains that weigh `kg`.
func grain(items, kg: float) -> int:
	return ceili(kg / CarryRules.weight_of("wheat", items._carry_cfg))


func _init() -> void:
	var items = make(true)
	var coops = items.coops
	var rabbit: int = items.table.number_of("live_rabbit")
	var hen: int = items.table.number_of("live_chicken")
	var carrot: int = items.table.number_of("carrot")
	var wheat: int = items.table.number_of("wheat")

	# The data: an Animal cage for a few animals, its rabbits fed on greens; bird cages in three sizes fed on seed; birds also go in chicken coops.
	var rows: Dictionary = {"rabbit_cage": [4, "greens"], "wicker_bird_cage": [1, "seed"], "wooden_bird_cage": [2, "seed"], "iron_bird_cage": [4, "seed"]}

	for kind in rows:
		var p: Dictionary = coops.pen(kind)
		check(coops.is_coop(kind) and int(p["room"]) == int(rows[kind][0]) and str(p["feed"]) == str(rows[kind][1]) and not bool(p["coop"]), "%s holds %d, fed on %s" % [kind, int(rows[kind][0]), str(rows[kind][1])])

	check(rabbit > 0 and str(items.table.entry("live_rabbit").get("live_of", "")) == "rabbit" and (coops.pen("rabbit_cage")["takes"] as Array).has("live_rabbit"), "a Live rabbit goes in the Rabbit cage")
	check((coops.pen("wooden_bird_cage")["takes"] as Array).has("live_chicken") and (coops.pen("wooden_bird_cage")["takes"] as Array).has("live_pheasant") and (coops.pen("chicken_coop")["takes"] as Array).has("live_grouse"), "live birds go in bird cages and in chicken coops (Dave)")
	check(coops.is_food("greens", "berries") and coops.is_food("greens", "carrot") and coops.is_food("greens", "leaves") and not coops.is_food("greens", "wheat"), "berries, vegetables and leaves are rabbit food (Dave); wheat is not")

	# Set down by the cage the rabbits go in, the first counting for the goal "Keep a caught animal in a cage".
	var cage: int = lay(items, Vector3(0.0, 10.0, 20.0), "rabbit_cage")
	var box = box_of(items, cage)
	var st: Dictionary = items._items[cage]["struct"]
	check(items.drop_in_world(rabbit, 2, Vector3(3.0, 10.0, 22.0)) and box.count_of(rabbit) == 2 and int(coops.held(cage).get("live_rabbit", 0)) == 2, "two Live rabbits set down by the cage go into it")
	check(goal_count(items, "caged") >= 1, "a caught animal in a cage counts for its goal")
	var wanted: Array = coops._wanted(items._items[cage], coops.held(cage))
	check(wanted.size() == 2 and bool(wanted[0][1]) and bool(wanted[1][1]), "untamed rabbits are shown sitting in the cage")

	# Fed on carrots by weight (0.15 kg a rabbit a day), never the wheat; four game days fed and the rabbits are tame.
	box.add(carrot, 50)
	box.add(wheat, 5)
	coops.catch_up(cage)   # its hours start now
	var each: float = CarryRules.weight_of("carrot", items._carry_cfg)
	check(pass_hours(coops, cage, 48.0) and int(st["pen_tame"].get("live_rabbit", 0)) == 0 and int(st["pen_trust"].get("live_rabbit", 0)) == 48, "two fed days: trust grows, not tame yet")
	var eaten: int = 50 - box.count_of(carrot)
	check(absf(float(eaten) * each - 0.6) <= each + 0.001 and box.count_of(wheat) == 5, "two rabbits ate about 0.6 kg of carrots in two days (%d carrots); the wheat is untouched" % eaten)
	check(pass_hours(coops, cage, 48.0) and int(st["pen_tame"].get("live_rabbit", 0)) == 2 and goal_count(items, "pen_tamed") >= 1, "four fed days (rabbit taming days) and both are tame, for the goal \"Tame a caged animal\"")
	wanted = coops._wanted(items._items[cage], coops.held(cage))
	check(wanted.size() == 2 and not bool(wanted[0][1]) and not bool(wanted[1][1]), "tame rabbits walk about the cage")

	# A new wild one restarts the count for itself only: the tame ones stay tame.
	check(items.drop_in_world(rabbit, 1, Vector3(-2.0, 10.0, 19.0)) and coops.held(cage).get("live_rabbit", 0) == 3, "a third rabbit goes in")
	check(int(st["pen_tame"].get("live_rabbit", 0)) == 2 and int(st["pen_trust"].get("live_rabbit", 0)) == 0, "the two tame ones stay tame; the new one starts at nothing")
	check(pass_hours(coops, cage, 48.0) and int(st["pen_tame"].get("live_rabbit", 0)) == 2 and int(st["pen_trust"].get("live_rabbit", 0)) == 48, "two more fed days: the new one is on its way")

	# Restart: the taming comes back.
	items._dirty = true
	items.save()
	items._finish_writer()
	var again = make(false)
	var found: int = 0

	for id in again._items:
		if str(again._items[id].get("struct", {}).get("kind", "")) == "rabbit_cage":
			found = int(id)

	check(found != 0 and again.coops.coops.has(found) and again.coops.held(found).get("live_rabbit", 0) == 3, "the cage and its three rabbits are there after a restart")
	var st2: Dictionary = again._items[found]["struct"] if found != 0 else {}
	check(int(st2.get("pen_tame", {}).get("live_rabbit", 0)) == 2 and int(st2.get("pen_trust", {}).get("live_rabbit", 0)) == 48, "its taming survives the restart")
	check(found != 0 and pass_hours(again.coops, found, 48.0) and int(st2["pen_tame"].get("live_rabbit", 0)) == 3, "two more fed days and all three are tame")

	# The food runs out (about 26 h left for three): after 3 game days with nothing to eat one rabbit dies, left in the cage as a Whole rabbit;
	# the wheat stays.
	check(found != 0 and pass_hours(again.coops, found, 110.0) and box_of(again, found).count_of(rabbit) == 2 and box_of(again, found).count_of(again.table.number_of("whole_rabbit")) == 1, "past 3 game days with no greens one rabbit has died, its carcass in the cage")
	check(found != 0 and int(st2["pen_tame"].get("live_rabbit", 0)) == 2, "the two left are still tame")
	check(found != 0 and box_of(again, found).count_of(wheat) == 5, "what they do not eat stays in the cage")

	# A Wicker bird cage holds one bird, fed on seed; the second set down runs off.
	var small: int = lay(items, Vector3(40.0, 10.0, 0.0), "wicker_bird_cage")
	check(items.drop_in_world(hen, 2, Vector3(41.0, 10.0, 1.0)) and box_of(items, small).count_of(hen) == 1, "a Wicker bird cage takes one bird; the other runs off")
	box_of(items, small).add(carrot, 5)
	var day_seed: int = grain(items, 0.2)
	box_of(items, small).add(wheat, day_seed)
	coops.catch_up(small)
	pass_hours(coops, small, 24.0)
	check(box_of(items, small).count_of(carrot) == 5 and box_of(items, small).count_of(wheat) < day_seed, "a caged bird eats seed, not carrots")
	check(int(items._items[small]["struct"]["pen_tame"].get("live_chicken", 0)) == 1, "a chicken is tame after one fed day (its taming days)")

	# The Animal cage (Dave 5 Dec 2026, R-ANIMAL-CAGES: "the rabbit cages should just be animal cages you can put any live small animal in it.
	# I just put a chicken in it and it is in the inventory but there is nothing showing inside the cage"): a hen put in through its store and a
	# rabbit set down by it are both held and both shown in it; each eats its own food, so with only carrots the rabbit tames and the hen goes
	# hungry and after 3 game days dies alone.
	var animal: Dictionary = coops.pen("rabbit_cage")
	check(str(items.table.name_of(items.table.number_of("rabbit_cage"))) == "Animal cage" and (animal["takes"] as Array).has("live_chicken") and (animal["takes"] as Array).has("live_pheasant") and (animal["takes"] as Array).has("live_grouse_cock") and (animal["takes"] as Array).has("live_rabbit") and (animal["brood"] as Array).has("young_hen") and int(animal["room"]) == 4, "the Animal cage takes every live small animal and their young, 4 in all")
	var mixed: int = lay(items, Vector3(60.0, 10.0, 0.0), "rabbit_cage")
	var mbox = box_of(items, mixed)
	var mst: Dictionary = items._items[mixed]["struct"]
	check(items.drop_in_world(rabbit, 1, Vector3(61.0, 10.0, 1.0)) and mbox.count_of(rabbit) == 1, "a rabbit set down by the Animal cage goes in")
	mbox.add(hen, 1)   # Dave's way: the hen put in through the cage's store window
	coops.catch_up(mixed)
	var mh: Dictionary = coops.held(mixed)
	check(int(mh.get("live_chicken", 0)) == 1 and int(mh.get("live_rabbit", 0)) == 1, "the hen put in its store is held, with the rabbit")
	wanted = coops._wanted(items._items[mixed], mh)
	check(wanted.size() == 2 and wanted.any(func(w): return str(w[0]) == "live_chicken" and bool(w[1])) and wanted.any(func(w): return str(w[0]) == "live_rabbit" and bool(w[1])), "the hen and the rabbit are both shown sitting in the cage")
	check(items.drop_in_world(items.table.number_of("live_pheasant"), 3, Vector3(59.0, 10.0, -1.0)) and _all_in(coops, mixed) == 4, "pheasants set down by it fill it to 4; the third runs off")
	mbox.remove(items.table.number_of("live_pheasant"), 1)   # one hen and one pheasant, both birds
	coops.catch_up(mixed)
	mbox.add(carrot, 50)
	pass_hours(coops, mixed, 24.0)
	check(int(mst["pen_trust"].get("live_rabbit", 0)) == 24 and int(mst["pen_trust"].get("live_chicken", 0)) == 0, "with only carrots the rabbit is fed and tames; the hen does not")
	check(not mst.has("hungry_h") and int(mst.get("feed_by", {}).get("seed", {}).get("hungry_h", 0)) == 24, "the birds' food is what is missing, not the rabbit's (%s)" % str(mst.get("feed_by", {})))
	var copy: Dictionary = items._save_copy(mixed)
	var back: Variant = JSON.parse_string(str(copy["struct"].get("state_json", "")))
	check(typeof(back) == TYPE_DICTIONARY and int(back.get("feed_by", {}).get("seed", {}).get("hungry_h", 0)) == 24, "a restart keeps the birds' hungry hours")
	pass_hours(coops, mixed, 50.0)
	check(mbox.count_of(hen) == 0 and mbox.count_of(items.table.number_of("whole_chicken")) == 1 and mbox.count_of(rabbit) == 1, "past 3 game days with no seed the hen has died, its carcass in the cage; the fed rabbit lives")
	check(mbox.count_of(items.table.number_of("live_pheasant")) == 1, "one bird died, not both: the pheasant is still there")
	mbox.add(wheat, grain(items, 1.0))
	pass_hours(coops, mixed, 24.0)
	check(int(mst["pen_tame"].get("live_rabbit", 0)) == 1 and not mst.get("feed_by", {}).get("seed", {}).has("hungry_h") and mbox.count_of(wheat) < grain(items, 1.0), "four fed days and the rabbit is tame; with wheat in it the pheasant eats again")

	# A chick put in the Animal cage is shown in it, drawn smaller, and grows on the birds' seed.
	var chick: int = items.table.number_of("chick")
	mbox.add(chick, 1)
	mbox.add(wheat, grain(items, 1.0))
	pass_hours(coops, mixed, 1.0)
	check(coops._wanted(items._items[mixed], coops.held(mixed)).has(["chick", true]) and (mst.get("brood", {}).get("chick", []) as Array).size() == 1, "a chick in the Animal cage is kept growing and shown in it")
	var grown0: int = int(mst["brood"]["chick"][0][0]) if mst.has("brood") else -1
	pass_hours(coops, mixed, 24.0)
	check(grown0 >= 0 and int(mst["brood"]["chick"][0][0]) == grown0 + 24, "fed on seed the chick grows a game day")

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
