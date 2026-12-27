extends SceneTree

# The town gatherer's finder on the real server (server_items.gd crew_forage_find / crew_forage_take; Dave 22 Dec 2026: the town gathers its own
# food). A harvest plant stays and is bare this season; a fruit tree gives its ripe fruit per_pick a pick from the tree in person and is never
# felled; a plant's own yield by hand (wild garlic leaves) pulls the plant up; nothing out of season; a yield that needs a tool is not taken.
#   godot --headless --path . --script res://src/worldgen/tools/test_forage_finder.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")

var failures: int = 0
var season: String = "summer"
var cut: Array = []   # [chunk, id] of each plant pulled up
var stripped: Array = []   # [chunk, id] of each plant shown bare
var plants: Array = []   # the standing plants plants_near sees: [chunk, id, position, species, height (optional)]
var shown: Array = []   # fruit_plant calls: [chunk, id, taken]


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var dir: String = "user://test_forage_finder"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_carry = func(_p, _id): pass
	items.send_notice = func(_p, _text): pass
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return 5000.0
	items.setup(ItemTableScript.load_default(), dir)
	items.season_now = func(): return season
	var c := Vector2i(0, 0)
	plants = [[c, 1, Vector3(5.0, 10.0, 0.0), "raspberry"], [c, 2, Vector3(9.0, 10.0, 0.0), "wild_apple_sweet", 0.5], [c, 3, Vector3(12.0, 10.0, 0.0), "wild_garlic"], [c, 4, Vector3(40.0, 10.0, 0.0), "tall_grass"]]
	items.plants_near = func(names: Array, point: Vector3, r: float) -> Array:
		return plants.filter(func(p): return names.has(p[3]) and Vector2(p[2].x - point.x, p[2].z - point.z).length() <= r)
	items.cut_tree = func(chunk: Vector2i, id: int) -> bool:
		cut.append([chunk, id])
		plants = plants.filter(func(p): return int(p[1]) != id)
		return true
	items.strip_plant = func(chunk: Vector2i, id: int) -> void: stripped.append([chunk, id])
	items.fruit_plant = func(chunk: Vector2i, id: int, taken: int) -> void: shown.append([chunk, id, taken])
	var foods: Array = ["raspberries", "wild_apples", "wild_garlic_leaves", "wild_garlic_bulbs"]
	var at := Vector3.ZERO

	# Summer: the raspberry only (the apple is an autumn tree, the garlic a spring plant).
	var found: Dictionary = items.crew_forage_find(at, 50.0, foods)
	check(str(found.get("name", "")) == "raspberry", "summer: the raspberry bush is the nearest food in season (%s)" % str(found))
	var got: Array = items.crew_forage_take(found, foods)
	check(got.size() == 2 and str(got[0]) == "raspberries" and int(got[1]) > 0 and cut.is_empty() and stripped.size() == 1, "its berries; the bush stays and is bare (%s)" % str(got))
	check(items.crew_forage_find(at, 50.0, foods).is_empty(), "bare this season: nothing more in summer")

	# Autumn: the apple tree gives its ripe apples 5 a pick, from the tree; it is never felled.
	season = "autumn"
	found = items.crew_forage_find(at, 50.0, foods)
	check(str(found.get("name", "")) == "wild_apple_sweet", "autumn: the apple tree (%s)" % str(found))
	var key: String = str(found.get("key", ""))
	var full: int = items.fruit_left("wild_apple_sweet", key, 2, 0.5)
	check(float(found.get("h", -1.0)) == 0.5 and full < items.fruit_max("wild_apple_sweet", 2, -1.0), "a small tree (0.5 m): its store is the small tree's, as a player sees it (%d)" % full)
	got = items.crew_forage_take(found, foods)
	check(shown == [[c, 2, 5]], "the players near it see 5 apples gone (%s)" % str(shown))
	check(got == ["wild_apples", 5] and items.fruit_left("wild_apple_sweet", key, 2, 0.5) == full - 5 and cut.is_empty(), "5 apples a pick from the tree's store; the tree stands (%s, %d of %d left)" % [str(got), items.fruit_left("wild_apple_sweet", key, 2, 0.5), full])
	var picks: int = 1

	while not items.crew_forage_take(found, foods).is_empty() and picks < 100:
		picks += 1

	check(items.fruit_left("wild_apple_sweet", key, 2, 0.5) == 0 and cut.is_empty() and stripped.size() == 2 and items.crew_forage_find(at, 50.0, foods).is_empty(),
		"picked to the last apple: the tree is bare, still standing, and not found again (%d picks)" % picks)

	# Spring: the wild garlic's leaves by hand (its bulbs need a shovel); the plant is pulled up as a player's pick pulls it.
	season = "spring"
	found = items.crew_forage_find(at, 50.0, foods)
	check(str(found.get("name", "")) == "wild_garlic", "spring: the wild garlic (%s)" % str(found))
	got = items.crew_forage_take(found, foods)
	check(got.size() == 2 and str(got[0]) == "wild_garlic_leaves" and int(got[1]) == 9 and cut == [[c, 3]], "its leaves, the middle of the 6 to 12 handfuls, never the bulbs; the plant is pulled up (%s)" % str(got))
	check(items.crew_forage_find(at, 50.0, ["wild_garlic_bulbs"]).is_empty(), "the bulbs alone (a shovel's yield) are never a find")

	# Seeds (Dave's list for gatherers: "fibers, seeds etc."): a pulled tall grass gives its grain seed beside the straw, as a player's pick.
	season = "summer"
	var grass: Dictionary = {"plant": [c, 4], "name": "tall_grass", "kind": "straw", "key": "0,0,4"}
	var straw: int = items.crew_gather_take(grass, 50)
	var seeds: Array = items.crew_seeds
	check(straw > 0 and seeds.size() == 1 and ["wheat_seeds", "barley_seeds", "oats_seeds", "rye_seeds"].has(str(seeds[0][0])) and int(seeds[0][1]) == 40 and cut.has([c, 4]),
		"a pulled tall grass gives its straw and one grain's seeds, the middle of 20 to 60 (%d straw, %s)" % [straw, str(seeds)])
	items.crew_gather_take({"id": -1}, 5)
	check(items.crew_seeds.is_empty(), "the next pick starts with no seeds")

	# R-NPC-TOWN-ROAD-CLEAR (Dave 26 Dec 2026: "anything the get for clearing the roads goes to the town stores"): what a town crew's road felling
	# leaves is marked crew_road; the gatherer's "debris" find takes it, of any kind, never a log or a player's drop.
	var far := Vector3(500.0, 10.0, 500.0)
	items._crew_road = true
	var first_road: int = items._next_id
	items._stump_pieces(first_road, far, 0.4, true)
	items._crew_road = false
	var marked: bool = items._next_id > first_road

	for id in range(first_road, items._next_id):
		marked = marked and bool(items._items[id].get("crew_road", false))

	items._items[items._next_id] = {"number": items.table.number_of("stick"), "count": 3, "pos": far + Vector3(0.2, 0.0, 0.0), "left": 600.0, "wear": 0}   # a player's drop: not taken
	var drop_id: int = items._next_id
	items._next_id += 1
	var plain: int = items._next_id
	items._stump_pieces(plain + 7, far + Vector3(30.0, 0.0, 0.0), 0.4, true)   # a stump a logger broke up (no crew road): not road debris
	check(marked and not items._items[plain].has("crew_road"), "a crew road's stump pieces are marked crew_road; a logger's are not")
	var look: Dictionary = {"wait": true}
	var tries: int = 0

	while look.has("wait") and tries < 200:
		look = items.crew_gather_find(far, 15.0, "debris")
		tries += 1

	check(int(look.get("id", -1)) >= first_road and int(look["id"]) < drop_id and str(look.get("kind", "")) == items.table.id_of(int(items._items[int(look["id"])]["number"])),
		"the debris find names a crew road piece and its item (%s)" % str(look))
	var road_left: int = 0

	for id in range(first_road, drop_id):
		road_left += int(items._items.get(id, {}).get("count", 0))

	var took: int = 0
	var skip_ids: Array = []
	look = items.crew_gather_find(far, 15.0, "debris")

	while look.has("id") and took < 1000:
		took += items.crew_gather_take(look, 1000)
		look = items.crew_gather_find(far, 15.0, "debris", skip_ids)

	check(took == road_left and items._items.has(drop_id) and int(items._items[drop_id]["count"]) == 3, "all the crew road pieces are taken (%d of %d); the player's drop stays" % [took, road_left])

	print("test_forage_finder: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
