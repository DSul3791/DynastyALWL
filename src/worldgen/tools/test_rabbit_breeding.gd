extends SceneTree

# Rabbit breeding (Dave 5 Dec 2026, R-ANIMAL-RABBIT-BREEDING): "how many rabbits can go in a cage and can they breed" / "we can leave sex out of
# the rabbits. you just need two of them." On the real items module and data: a Rabbit cage holds 4; two fed rabbits have a litter of 1 or 2
# Young rabbits each game week; one rabbit alone has none; the young eat half as much and are grown and tame after two game weeks of feeding;
# young count against the 4 and a full cage simply stops breeding (nobody dies from crowding); with no food, no breeding or growing; the
# litter count and the young's growing survive a restart.
#   godot --headless --path . --script res://src/worldgen/tools/test_rabbit_breeding.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const DIR := "user://test_rabbit_breeding"
const KEY := "rabbit-key-00000001"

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


func make():
	DirAccess.make_dir_recursive_absolute(DIR)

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
	items._fate_rng.seed = 77
	items.peer_connected_hello(1, KEY)
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	return items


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


func hours(coops, id: int, h: float) -> void:
	clock[0] += h * 3600.0
	coops.catch_up(id)


func _init() -> void:
	var items = make()
	var coops = items.coops
	var rabbit: int = items.table.number_of("live_rabbit")
	var young: int = items.table.number_of("young_rabbit")
	var carrot: int = items.table.number_of("carrot")
	var row: Dictionary = coops.cfg["litters"]["live_rabbit"]
	var week: int = int(row["every_h"])

	# The data: no sex, a Young rabbit, a cage for 4.
	check(young > 0 and str(items.table.entry("young_rabbit").get("live_of", "")) == "rabbit" and int(coops.pen("rabbit_cage")["room"]) == 4 and str((coops.pen("rabbit_cage")["brood"] as Array)[0]) == "young_rabbit", "an Animal cage holds 4 and takes Young rabbits")
	check(not coops.cfg.get("broods", {}).has("rabbit"), "rabbits have no sex: any two make a litter")
	coops.cfg["litters"]["live_rabbit"]["size"] = [1, 1]   # one young a litter here, so the counts are sure

	# One rabbit alone has no young.
	var cage: int = lay(items, Vector3(0.0, 10.0, 20.0), "rabbit_cage")
	var box = box_of(items, cage)
	var st: Dictionary = items._items[cage]["struct"]
	box.add(rabbit, 1)
	box.add(carrot, 400)
	coops.catch_up(cage)
	hours(coops, cage, float(week) + 2.0)
	check(box.count_of(young) == 0, "one rabbit alone has no young")

	# Two fed rabbits: a litter each game week, the goal "Breed rabbits", the owner told.
	box.add(rabbit, 1)
	hours(coops, cage, 1.0)
	said.clear()
	hours(coops, cage, float(week) - 2.0)
	check(box.count_of(young) == 0, "not before a game week")
	hours(coops, cage, 1.0)
	check(box.count_of(young) == 1 and (st["brood"]["young_rabbit"] as Array).size() == 1 and said.any(func(t): return "young rabbit" in str(t)), "two fed rabbits have young after a game week, and the owner is told")
	check(int(items._goal_state_of(1).get("goal_counts", {}).get(items._goal_count_key("cage_litter", ""), 0)) >= 1, "it counts for the goal \"Breed rabbits\"")
	check(coops._wanted(items._items[cage], coops.held(cage)).has(["young_rabbit", true]), "the young rabbit is shown sitting in the cage (drawn smaller)")

	# The young eat half of an adult.
	var p: Dictionary = coops.pen("rabbit_cage")
	var two: float = coops._kg_hour(box, p, coops.held(cage))
	box.remove(young, 1)
	var adults: float = coops._kg_hour(box, p, coops.held(cage))
	box.add(young, 1)
	hours(coops, cage, 1.0)
	check(absf(two - adults * 1.25) < 0.00001, "a young rabbit eats half of an adult")

	# Growing stops with no food (and so does breeding); fed again it goes on.
	var grown_h: int = int(st["brood"]["young_rabbit"][0][0])
	var litter_h: int = int(st["litter_h"]["live_rabbit"])
	var food: int = box.count_of(carrot)
	box.remove(carrot, food)
	st["owed_kg"] = 0.0
	hours(coops, cage, 5.0)
	check(int(st["brood"]["young_rabbit"][0][0]) == grown_h and int(st["litter_h"]["live_rabbit"]) == litter_h, "no food: the young does not grow and no litter comes on")
	box.add(carrot, food)
	hours(coops, cage, 1.0)

	# A restart keeps the litter count and the young's growing.
	var copy: Dictionary = items._save_copy(cage)
	var back: Variant = JSON.parse_string(str(copy["struct"].get("state_json", "")))
	check(typeof(back) == TYPE_DICTIONARY and int(back["litter_h"]["live_rabbit"]) == int(st["litter_h"]["live_rabbit"]) and int(back["brood"]["young_rabbit"][0][0]) == int(st["brood"]["young_rabbit"][0][0]), "a restart keeps the litter count and the young's growing")

	# A full cage (4 with the young) simply stops breeding: nobody dies.
	box.add(young, 1)   # 2 rabbits and 2 young: full
	hours(coops, cage, 1.0)

	for e in st["brood"]["young_rabbit"]:
		e[0] = 0   # neither grows up during the wait below
	var before: int = int(st["litter_h"]["live_rabbit"])
	hours(coops, cage, float(week) + 5.0)
	check(box.count_of(rabbit) + box.count_of(young) == 4 and box.count_of(items.table.number_of("whole_rabbit")) == 0 and int(st["litter_h"]["live_rabbit"]) == before, "a full cage has no more young and nobody dies")
	check(items.drop_in_world(young, 1, Vector3(1.0, 10.0, 21.0)) and box.count_of(young) == 2, "a young rabbit set down by a full cage does not go in")
	check(items.drop_in_world(rabbit, 1, Vector3(1.0, 10.0, 21.0)) and box.count_of(rabbit) == 2, "nor does a grown one")

	# Grown after two game weeks of feeding: an adult rabbit, tame (born in the cage).
	st["brood"]["young_rabbit"][0][0] = int(row["grow_h"]) - 1
	hours(coops, cage, 1.0)
	check(box.count_of(young) == 1 and box.count_of(rabbit) == 3, "after two game weeks fed the young rabbit is grown")
	check(int(st["pen_tame"].get("live_rabbit", 0)) >= 1 and int(st["pen_seen"].get("live_rabbit", 0)) == 3, "born in the cage, it is tame and no stranger")

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
