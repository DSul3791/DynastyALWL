extends SceneTree

# Animal dens in caves (Dave 19 Nov 2026: natural caves become dens; bears, wolves and foxes may den in them, provisional CD-1..CD-3 in
# docs/design/CAVE_DENS_AND_MINES.md): which caves hold which animal, the den signs the client draws, where the server makes the animal, and
# how a den animal walks in and out of its cave (Dave 15 Dec 2026).
# Plain data, no world.
#   godot --headless --path . --script res://src/worldgen/tools/test_cave_animal_dens.gd

const TileTerrainData := preload("res://src/worldgen/runtime/tile_terrain_data.gd")
const AnimalsScript := preload("res://src/stream/server_animals.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


# A spring cave: mouth at x x0 (floor 10), a stream passage east, a dry branch north ending in a den.
func cave(id: String, size: String, kind: String = "spring_cave", x0: float = 0.0) -> Dictionary:
	return {
		"id": id, "cave_kind": kind, "size": size,
		"nodes": [[x0, 11.0, 0.0, 4.0, 2.0], [x0 + 8.0, 11.4, 0.0, 4.0, 2.0], [x0 + 16.0, 11.8, 0.0, 4.0, 2.0], [x0 + 8.0, 12.0, 10.0, 3.0, 2.0]],
		"segments": [[0, 1, "water"], [1, 2, "water"], [1, 3, "passage"]],
		"chambers": [], "entrances": [0], "dens": [{"node": 3, "where": "branch", "tier": 1}],
	}


# The first id from a prefix whose hashes give (or keep from) an animal den and keep goblins out: goblin_den_node is by its own hash.
func id_with(prefix: String, want_animal: bool) -> String:
	for n in 400:
		var id: String = "%s%d" % [prefix, n]
		var animal: bool = absi(hash(id + "/animal_den")) % 100 < TileTerrainData.ANIMAL_DEN_PERCENT
		var goblin: bool = absi(hash(id)) % 100 < TileTerrainData.GOBLIN_DEN_PERCENT

		if animal == want_animal and not goblin:
			return id

	return ""


func _init() -> void:
	# Which animal: by size, a lava tube as large; none for a rock shelter, a cave without passages, the goblin camp cave or a cave the share leaves out.
	var yes: String = id_with("den_", true)
	var no: String = id_with("none_", false)
	check(yes != "" and no != "", "test ids found (%s, %s)" % [yes, no])
	check(TileTerrainData.animal_den_species(cave(yes, "large")) == "bear", "a large cave is a bear's")
	check(TileTerrainData.animal_den_species(cave(yes, "medium")) == "wolf", "a medium cave is a wolf pack's")
	check(TileTerrainData.animal_den_species(cave(yes, "small")) == "fox", "a small cave is a fox's")
	check(TileTerrainData.animal_den_species(cave(yes, "", "lava_tube")) == "bear", "a lava tube counts as large")
	check(TileTerrainData.animal_den_species(cave(yes, "small", "rock_shelter")) == "", "never a rock shelter")
	check(TileTerrainData.animal_den_species(cave(no, "large")) == "", "a cave the share leaves out stays empty")
	check(TileTerrainData.animal_den_species(cave(yes, "small", "camp_cave")) == "" and TileTerrainData.goblin_den_node(cave(yes, "small", "camp_cave")) < 0, "never a goblin camp's own cave (CampCaves)")

	var seen: int = 0

	for n in 200:
		seen += 1 if TileTerrainData.animal_den_species(cave("share_%d" % n, "small")) != "" else 0

	check(seen > 110 and seen < 170, "about %d %% of caves hold an animal den (%d of 200)" % [TileTerrainData.ANIMAL_DEN_PERCENT, seen])

	# Loading: the mouth is listed for the server, and the signs are in cave_bones; a cave with goblins gets no animal. A tile's first spring
	# cave with a dry branch always holds goblins (goblin_den_nodes), so each list starts with one far off at x 500.
	var floor_cave: Dictionary = cave(no, "small", "spring_cave", 500.0)
	var data = TileTerrainData.new()
	data._load_caves([floor_cave, cave(yes, "medium")])
	var mouths: PackedVector2Array = data.animal_den_mouths.get("wolf", PackedVector2Array())
	check(mouths.size() == 1 and mouths[0].length() <= 12.0 and not data.in_cave_opening(mouths[0].x, mouths[0].y), "the wolf cave's mouth is listed, its doorstep just outside the mouth's cut (%s)" % str(data.animal_den_mouths))
	var kinds: Dictionary = {}

	for n in range(0, data.cave_bones.size(), 5):
		kinds[int(data.cave_bones[n + 3])] = Vector3(data.cave_bones[n], data.cave_bones[n + 1], data.cave_bones[n + 2])

	var walks: Array = data.animal_den_paths.get("wolf", [])
	var walk: PackedVector3Array = walks[0] if walks.size() == 1 else PackedVector3Array()
	check(walk.size() == 4 and Vector2(walk[0].x, walk[0].z).is_equal_approx(mouths[0]) and walk[1].is_equal_approx(Vector3(0.0, 10.0, 0.0)) and walk[3].is_equal_approx(Vector3(8.0, 11.0, 10.0)), "the den's walk runs from the doorstep in along the cave floor to the den (%s)" % str(walk))
	check(kinds.has(4) and kinds.has(5) and kinds.has(0), "droppings, bedding and old bones at a wolf den (%s)" % str(kinds.keys()))

	if kinds.has(4):
		var drop: Vector3 = kinds[4]
		check(drop.x > 1.0 and drop.x < 8.0 and absf(drop.z) > 0.5 and drop.y < 11.4, "the droppings lie a few metres in, off the stream, on the floor (%s)" % str(drop))

	if kinds.has(5):
		check((kinds[5] as Vector3).is_equal_approx(Vector3(8.0, 11.0, 10.0)), "the bed lies at the dry den spot's floor (%s)" % str(kinds[5]))

	var fox = TileTerrainData.new()
	fox._load_caves([floor_cave, cave(yes, "small")])
	var fox_kinds: Array = []

	for n in range(0, fox.cave_bones.size(), 5):
		fox_kinds.append(int(fox.cave_bones[n + 3]))

	check(fox_kinds.count(4) == 1 and fox_kinds.count(5) == 1 and not fox_kinds.has(0), "a fox den has droppings and a bed but no kill bones (%s)" % str(fox_kinds))

	var goblin_id: String = ""

	for n in 400:
		if absi(hash("gob_%d" % n)) % 100 < TileTerrainData.GOBLIN_DEN_PERCENT and absi(hash("gob_%d/animal_den" % n)) % 100 < TileTerrainData.ANIMAL_DEN_PERCENT:
			goblin_id = "gob_%d" % n
			break

	var shared = TileTerrainData.new()
	shared._load_caves([floor_cave, cave(goblin_id, "large")])
	check(shared.goblin_den_mouths.size() == 2 and shared.animal_den_mouths.is_empty(), "a goblin cave holds no animal den (%s)" % goblin_id)

	# The server: a den mouth within reach and empty is where the animal is made; never near a player, never twice.
	var a = AnimalsScript.new()
	a.ground_height = func(_x, _z): return 10.0
	a.blocked = func(_x, _z): return false
	a.setup()
	a.traits = false
	a.cave_den_mouths = func(_x, _z, sp): return PackedVector2Array([Vector2(200.0, 0.0)]) if sp == "bear" else PackedVector2Array()
	var far: Vector2 = a.cave_den_spot("bear", a.species_def("bear"), Vector3(0.0, 10.0, 0.0), [Vector3(0.0, 10.0, 0.0)])
	check(far.is_equal_approx(Vector2(200.0, 0.0)), "a bear cave 200 m from the player is a spawn spot (%s)" % str(far))
	check(a.cave_den_spot("wolf", a.species_def("wolf"), Vector3(0.0, 10.0, 0.0), [Vector3(0.0, 10.0, 0.0)]).x == INF, "no wolf cave, no spot")
	check(a.cave_den_spot("bear", a.species_def("bear"), Vector3(150.0, 10.0, 0.0), [Vector3(150.0, 10.0, 0.0), Vector3(180.0, 10.0, 0.0)]).x == INF, "never with a player beside the mouth")
	check(a.cave_den_spot("bear", a.species_def("bear"), Vector3(-200.0, 10.0, 0.0), [Vector3(-200.0, 10.0, 0.0)]).x == INF, "a mouth beyond spawn_max_m is too far")
	var id: int = a.spawn("bear", 200.0, 0.0)
	check(id != 0 and a.animals[id].get("den", Vector3.INF) == Vector3(200.0, 10.0, 0.0), "a bear made at the mouth has its den there")
	check(a.cave_den_spot("bear", a.species_def("bear"), Vector3(0.0, 10.0, 0.0), [Vector3(0.0, 10.0, 0.0)]).x == INF, "a den with its bear in it is taken")

	# Animals go inside caves (Dave 15 Dec 2026): a bear made at its den while it beds down (midday) is made asleep in the den; when it is up
	# it walks out along the cave floor to the doorstep; when it beds down again it walks home and in. It walks: never a jump.
	var hour: Array = [12.0]
	var den_walk: PackedVector3Array = PackedVector3Array([Vector3(300.0, 10.0, 0.0), Vector3(306.0, 9.5, 0.0), Vector3(314.0, 9.0, 0.0), Vector3(314.0, 9.0, 10.0)])
	a.hour_now = func(): return hour[0]
	a.cave_den_path = func(_x, _z, sp): return den_walk if sp == "bear" else PackedVector3Array()
	var bid: int = a.spawn("bear", 300.0, 0.0)
	a._give_den_path(bid, a.species_def("bear"))
	var bear: Dictionary = a.animals.get(bid, {})
	check(bool(bear.get("in_cave", false)) and (bear["pos"] as Vector3).distance_to(Vector3(314.0, 9.0, 10.0)) <= 3.1, "a bear made at midday lies in its den (%s)" % str(bear.get("pos")))
	hour[0] = 9.0
	var last: Vector3 = bear.get("pos", Vector3.ZERO)
	var jump: float = 0.0

	for _n in 200:
		if bear.is_empty():
			break

		a._step(bear, 0.25, INF, Vector3.INF, INF, Vector3.INF)
		jump = maxf(jump, (bear["pos"] as Vector3).distance_to(last))
		last = bear["pos"]

		if not bool(bear.get("in_cave", false)):
			break

	check(not bool(bear.get("in_cave", true)) and Vector2(last.x, last.z).distance_to(Vector2(300.0, 0.0)) < 0.5, "in the morning it walks out to the doorstep (%s)" % str(last))
	check(jump <= 1.3 * 0.25 + 0.01, "it walks, no jump (%.2f m in a step)" % jump)

	if not bear.is_empty():
		hour[0] = 12.0
		bear["pos"] = Vector3(320.0, 10.0, -20.0)
		bear["state"] = a.GRAZE
		bear["timer"] = 0.0

		for _n in 400:
			a._step(bear, 0.25, INF, Vector3.INF, INF, Vector3.INF)

			if bool(bear.get("in_cave", false)):
				break

		check(bool(bear.get("in_cave", false)) and Vector2(bear["pos"].x, bear["pos"].z).distance_to(Vector2(300.0, 0.0)) <= 1.5, "at midday it walks home to the doorstep and goes in (%s)" % str(bear["pos"]))

		# Fire keeps it off a player in the cave passage too (R-ANIMAL-FIRE): a torch bearer beside it is left alone there. In its den room
		# (within den_m of the den, the dead end) it is cornered and comes on through the light (Dave 22 Dec 2026).
		var hurts: Array = [0]
		a.big_game.player_info = func(): return [{"peer": 1, "pos": (bear["pos"] as Vector3) + Vector3(1.0, 0.0, 0.0)}]
		a.big_game.hurt_player = func(_peer, _amount, _lethal, _cause, _from):
			hurts[0] += 1
			return "hurt"
		a._fire_cache = [[Vector3(310.0, 10.0, 0.0), 50.0]]
		var warned: bool = false
		var den_room_at: float = a.goblins.path_length(bear["cave_path"]) - float(a.species_def("bear")["den"]["den_m"])

		for _n in 40:
			if float(bear["cave_at"]) >= den_room_at:
				break

			a._step(bear, 0.25, INF, Vector3.INF, INF, Vector3.INF)
			warned = warned or int(bear["state"]) == a.WARN or int(bear["state"]) == a.big_game.CHARGE

		check(not warned and hurts[0] == 0, "in the passage, a player in a torch's light is left alone")
		bear["cave_at"] = den_room_at + 1.0
		bear["pos"] = a.goblins.point_at(bear["cave_path"], float(bear["cave_at"]))
		a.big_game.player_info = func(): return [{"peer": 1, "pos": (bear["pos"] as Vector3) + Vector3(1.0, 0.0, 0.0)}]

		for _n in 40:
			a._step(bear, 0.25, INF, Vector3.INF, INF, Vector3.INF)
			warned = warned or int(bear["state"]) == a.WARN or int(bear["state"]) == a.big_game.CHARGE

		check(warned, "in its den room it is cornered: it warns a torch bearer anyway")
		a.goblins._calm(bear, a.species_def("bear"))
		bear["cool"] = 0.0
		warned = false
		a._fire_cache = []

		for _n in 40:
			a._step(bear, 0.25, INF, Vector3.INF, INF, Vector3.INF)
			warned = warned or int(bear["state"]) == a.WARN or int(bear["state"]) == a.big_game.CHARGE

		check(warned, "without the light, a player beside it in its den is warned")
		a.big_game.player_info = func(): return []

	# Winter (R-ANIMAL-WINTER, Dave 18 Dec 2026): a bear sleeps in its cave den all winter, by day too, and wakes in spring starving; geese
	# are gone, songbirds partly; a deer is about as ever.
	var season: Array = ["winter"]
	a.season_now = func(): return season[0]
	hour[0] = 9.0
	check(a.winter_x(a.species_def("goose")) == 0.0 and is_equal_approx(a.winter_x(a.species_def("songbirds")), 0.4) and a.winter_x(a.species_def("deer")) == 1.0, "in winter no geese, fewer songbirds, deer as ever")
	check(a.activity_chance(a.species_def("bear")) == 0.0 and a.resting(a.species_def("bear")), "in winter a bear is not up, even by day")
	var wid: int = a.spawn("bear", 300.0, 0.0)
	a._give_den_path(wid, a.species_def("bear"))
	var sleeper: Dictionary = a.animals.get(wid, {})
	check(bool(sleeper.get("in_cave", false)), "a bear made at its den on a winter morning is made asleep in the den")

	for _n in 40:
		if not sleeper.is_empty():
			a._step(sleeper, 0.25, INF, Vector3.INF, INF, Vector3.INF)

	check(bool(sleeper.get("in_cave", false)) and bool(sleeper.get("wintered", false)) and not bool(sleeper.get("starving", false)), "it stays asleep in the den through the winter day")
	season[0] = "spring"

	for _n in 400:
		if sleeper.is_empty():
			break

		a._step(sleeper, 0.25, INF, Vector3.INF, INF, Vector3.INF)

		if not bool(sleeper.get("in_cave", false)):
			break

	check(bool(sleeper.get("starving", false)) and not sleeper.has("wintered"), "in spring it wakes starving (bolder until fed)")
	check(not bool(sleeper.get("in_cave", true)), "and walks out of its den on a spring morning")
	check(a.winter_x(a.species_def("goose")) == 1.0 and a.activity_chance(a.species_def("bear")) > 0.0, "in spring the geese and bears are back")
	a.season_now = Callable()

	# A fox that has been in its cave (no den key) does not upset the goblins' check for a den pile near a thing they would take.
	var fx: int = a.spawn("fox", 400.0, 0.0)

	if fx != 0:
		a.animals[fx]["cave_path"] = den_walk
		check(a.goblins._may_take(Vector3(400.0, 10.0, 0.0), a.species_def("goblin")), "a fox's cave is not a goblin den pile")

	# A wolf pack's 2 km cell takes a wolf cave inside it as its den.
	a.cave_den_mouths = func(_x, _z, sp): return PackedVector2Array([Vector2(2500.0, 300.0)]) if sp == "wolf" else PackedVector2Array()
	check(a.cave_den_in(Rect2(2000.0, 0.0, 2000.0, 2000.0), "wolf").is_equal_approx(Vector2(2500.0, 300.0)), "the wolf cave in the cell is found")
	check(a.cave_den_in(Rect2(0.0, 0.0, 2000.0, 2000.0), "wolf").x == INF, "a cave outside the cell is not")

	print("test_cave_animal_dens: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
