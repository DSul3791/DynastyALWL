extends SceneTree

# The Pit trap (Dave 30 Nov 2026: bigger traps "to catch and kill, deer, moose, bears"; data/animals/traps.json kinds.pit_trap_set,
# server_traps.gd, server_animals.gd hold). The Pit cover is made by hand and goes only over a hole dug deep enough, lying on its rim; a deer
# that steps onto it falls in and is held alive on the floor of the hole, a rabbit walks over it; the cover is used up. A held animal stays
# in the pit however far the players go, strikes only at someone down in it (a bear at the rim does nothing, one in the pit swipes), dies
# where it is when killed or left a game day, and a bear smells bait in a pit from 150 m.
#   godot --headless --path . --script res://src/worldgen/tools/test_pit_trap.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const AnimalsScript := preload("res://src/stream/server_animals.gd")
const DIR := "user://test_pit_trap"
const PIT := Vector3(50.0, 10.0, 50.0)

var passes: int = 0
var failures: int = 0
var said: Array = []
var hole: bool = true
var clock: float = 12.0 * 3600.0
var player: Vector3 = Vector3(52.0, 10.0, 50.0)
var hurt: Array = []
var dead: Array = []
var depth: float = 2.0


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


# The ground: flat at 10 m, with a hole 2 m deep and 0.9 m across the middle at PIT while `hole` is on.
func ground(x: float, z: float) -> float:
	return 10.0 - depth if hole and Vector2(x - PIT.x, z - PIT.z).length() <= 0.9 else 10.0


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(str(text))
	items.ground_height = func(x, z): return ground(x, z)
	items.ground_now = func(x, z): return ground(x, z)
	items.game_seconds = func(): return clock
	items.rain_now = func(): return 0.0
	items.setup(ItemTableScript.load_default(), DIR)
	items._fate_rng.seed = 77
	items.peer_connected_hello(1, "pit-key-00000001")
	items.report_position(1, player)
	var traps = items._traps

	# The data: a trap kind, its cover made by hand from sticks and leaves (no kit, no station), the set piece named plainly.
	var recipes: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/recipes.json"))
	var recipe: Dictionary = (recipes as Dictionary)["recipes"].get("pit_cover", {}) if recipes is Dictionary else {}
	check(traps.is_kind("pit_trap_set") and str(traps.of("pit_trap_set").get("hold", "")) == "pit", "the pit trap is a trap kind that holds its catch")
	check(items.table.number_of("pit_cover") > 0 and items.table.number_of("pit_trap_set") > 0, "the Pit cover and the set Pit trap are items")
	check(not str(items.table.entry("pit_cover").get("name", "")).to_lower().contains("kit"), "the word kit is not shown")
	check(not recipe.is_empty() and str(recipe.get("station", "")) == "workbench" and bool(recipe.get("known", false)), "the cover is made at a workbench, known from the start (Dave 3 Dec 2026: \"all traps should be made at the work bench\")")

	# Placing: over flat ground it is refused, saying how; over a hole 2 m deep it lies on the rim.
	var inv = items.inventory_of(1)
	var def: Dictionary = items._structure_of_kit("pit_cover")
	check(str(def.get("kind", "")) == "pit_trap_set", "the Pit cover sets a pit_trap_set")
	var far: Vector3 = Vector3(-60.0, 10.0, -60.0)
	var before: int = items._items.size()
	items._place_structure(1, inv, -1, far, 0, def)
	check(items._items.size() == before and said.has(str(traps.of("pit_trap_set")["say_shallow"])), "a cover on flat ground is refused: dig the hole first")
	depth = 2.6
	items._place_structure(1, inv, -1, Vector3(PIT.x, 7.4, PIT.z), 0, def)
	check(_cover_at(items, PIT) == 0 and said.has(str(traps.of("pit_trap_set")["say_deep"])), "a hole deeper than an animal will jump down is refused")
	depth = 2.0
	items._place_structure(1, inv, -1, Vector3(PIT.x, 8.0, PIT.z), 0, def)
	var cover: int = _cover_at(items, PIT)
	check(cover != 0, "a cover over a hole 2 m deep is laid")
	check(cover != 0 and is_equal_approx(float(items._items[cover]["pos"].y), 10.0), "it lies on the rim, not the floor (%s)" % (str(items._items[cover]["pos"]) if cover != 0 else "none"))

	# The animals, on the same ground.
	var a = AnimalsScript.new()
	a.ground_height = func(x, z): return ground(x, z)
	a.blocked = func(_x, _z): return false
	a.player_positions = func(): return [player]
	a.hour_now = func(): return 12.0
	a.game_seconds = func(): return clock
	a.died = func(sp, pos, _peer): dead.append([sp, pos])
	a.setup()
	a.traits = false

	for sp in a.cfg["species"]:
		a.cfg["species"][sp]["target_per_player"] = 0

	a.big_game.player_info = func(): return [{"peer": 1, "pos": player}]
	a.big_game.hurt_player = func(peer, amount, _lethal, _cause, _from) -> String:
		hurt.append([peer, amount])
		return "hurt"
	items.animal_hold = func(id, at, c): return a.hold(id, at, c)
	items.animals_near = func(point, radius): return a.list_near(point, radius)
	traps.kinds_cfg["pit_trap_set"]["base_chance"] = 100.0   # every step onto the cover a sure thing: the rules, not the odds, are tested

	# A rabbit walks over it: too light.
	var rabbit: int = a.spawn("rabbit", PIT.x - 2.0, PIT.z, true)
	traps.on_pass(rabbit, "rabbit", Vector3(PIT.x - 2.0, 10.0, PIT.z), Vector3(PIT.x, 10.0, PIT.z))
	check(items._items.has(cover) and not a.animals[rabbit].has("held"), "a rabbit walks over the cover")

	# A deer steps onto it: the cover is gone, the deer is on the floor of the hole, alive.
	var deer: int = a.spawn("deer", PIT.x - 2.0, PIT.z, true)
	traps.on_pass(deer, "deer", Vector3(PIT.x - 2.0, 10.0, PIT.z), Vector3(PIT.x - 0.5, 10.0, PIT.z))
	check(not items._items.has(cover), "the cover breaks and falls in")
	check(a.animals.has(deer) and a.animals[deer].has("held"), "the deer is held in the pit, alive")
	check(a.animals.has(deer) and is_equal_approx(float(a.animals[deer]["pos"].y), 8.0), "on the floor of the hole")
	var goals: Dictionary = items._goal_state_of(1)
	check(not goals.is_empty() and int(goals["goal_counts"].get(items._goal_count_key("pit_catch", ""), 0)) == 1, "the catch counts for its owner's goal \"Catch big game in a pit trap\"")

	# It stays in the pit: a player at the rim, then far off past the despawn range.
	var off: float = 0.0

	for n in 400:
		a.tick(0.1)
		off = maxf(off, Vector2(a.animals[deer]["pos"].x - PIT.x, a.animals[deer]["pos"].z - PIT.z).length() if a.animals.has(deer) else 99.0)

	check(a.animals.has(deer) and off <= 0.31 and is_equal_approx(float(a.animals[deer]["pos"].y), 8.0), "it paces but cannot get out (%.2f m off the middle at most)" % off)
	player = Vector3(1000.0, 10.0, 1000.0)

	for n in 40:
		a.tick(0.1)

	check(a.animals.has(deer), "a trapped animal is not sent off when the players go")
	player = Vector3(52.0, 10.0, 50.0)

	# Killed from the rim: it dies where it is, in the pit.
	a.damage(deer, float(a.animals[deer]["hp"]) + 1.0, 1, "spear")
	check(not a.animals.has(deer) and dead.size() == 1 and is_equal_approx(float(dead[0][1].y), 8.0), "killed, it falls over in the pit")

	# A brown bear in the pit: nothing reaches the rim; down in the pit with it, it swipes.
	var bear: int = a.spawn("bear", PIT.x, PIT.z, true)
	check(a.hold(bear, PIT, traps.of("pit_trap_set")), "a bear is held")
	player = Vector3(PIT.x + 1.3, 10.0, PIT.z)

	for n in 600:
		a.tick(0.1)

	check(hurt.is_empty(), "a player at the rim is out of its reach (%d blows)" % hurt.size())
	player = Vector3(PIT.x + 0.9, 8.0, PIT.z)

	for n in 600:
		a.tick(0.1)

	check(not hurt.is_empty(), "one who climbs down to it is struck")

	# Left a game day, it dies in the pit.
	clock += float(traps.of("pit_trap_set")["held_max_s"]) + 10.0
	player = Vector3(PIT.x + 1.3, 10.0, PIT.z)

	for n in 40:
		a.tick(0.1)

	check(not a.animals.has(bear) and dead.size() == 2 and str(dead[1][0]) == "bear", "held past a game day it dies in the pit")

	# Bait: a bear 100 m off smells meat in a set pit and goes to it; a deer is not drawn; 200 m is too far; an unbaited pit draws nothing.
	items._place_structure(1, inv, -1, Vector3(PIT.x, 8.0, PIT.z), 0, def)
	var second: int = _cover_at(items, PIT)
	check(second != 0, "a new cover sets the pit again")
	check(traps.bait_draw("bear", PIT + Vector3(100.0, 0.0, 0.0)) == Vector3.INF, "an unbaited pit draws no bear")
	var meat: int = items._next_id
	items._next_id += 1
	items._items[meat] = {"number": items.table.number_of("raw_meat"), "count": 1, "pos": PIT + Vector3(0.3, -2.0, 0.0), "left": 1.0e9}
	var drawn: Vector3 = traps.bait_draw("bear", PIT + Vector3(100.0, 0.0, 0.0))
	check(second != 0 and drawn != Vector3.INF and Vector2(drawn.x - PIT.x, drawn.z - PIT.z).length() < 0.1, "a bear 100 m off goes to meat in the pit")
	check(traps.bait_draw("deer", PIT + Vector3(100.0, 0.0, 0.0)) == Vector3.INF, "a deer is not drawn from afar")
	check(traps.bait_draw("bear", PIT + Vector3(200.0, 0.0, 0.0)) == Vector3.INF, "200 m is past its nose")

	# The night (Dave 30 Nov 2026): a pit on a deer trail that nobody was near overnight holds the deer that came along it, alive, when a
	# player comes back; one off any deer trail holds nothing. Live catches go up at night.
	check(float(traps.of("pit_trap_set")["night_mult"]) > 1.0 and str(traps.of("pit_trap_set").get("away_species", "")) == "deer", "pits catch more at night, and deer while nobody is near")
	items.animal_put = func(sp, at): return a.spawn(sp, at.x, at.z, true)
	traps.kinds_cfg["pit_trap_set"]["away_per_hour"] = 100.0   # a sure thing: the rule, not the odds
	var st: Dictionary = items._items[second]["struct"]
	st["run"] = 0.0
	st["away_at"] = clock - 10.0 * 3600.0
	check(not traps.check_away(second) and items._items.has(second), "off a deer trail the night brings nothing")
	st["run"] = 1.0
	st["away_at"] = clock - 10.0 * 3600.0
	var before_ids: Array = a.animals.keys()
	check(traps.check_away(second) and not items._items.has(second), "on a deer trail, a night away: the cover is down")
	var caught: int = 0

	for id in a.animals:
		if not before_ids.has(id) and a.animals[id].has("held"):
			caught = int(id)

	check(caught != 0 and str(a.animals[caught]["sp"]) == "deer" and is_equal_approx(float(a.animals[caught]["pos"].y), 8.0), "and a live deer is in the pit")

	# The server wires both ways.
	var wire: String = FileAccess.get_file_as_string("res://scenes/terrain_server/terrain_server.gd")
	check(wire.contains("items.animal_hold = func(id, at, c): return animals.hold(id, at, c)") and wire.contains("animals.bait_draw =") and wire.contains("items.animal_put = func(sp, at)"), "the server wires the pit trap to the animals")

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


func _cover_at(items, at: Vector3) -> int:
	for id in items._items:
		var it: Dictionary = items._items[id]

		if it.has("struct") and str(it["struct"].get("kind", "")) == "pit_trap_set" and Vector2(it["pos"].x - at.x, it["pos"].z - at.z).length() < 0.1:
			return int(id)

	return 0
