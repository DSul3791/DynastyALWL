extends SceneTree

# The Net trap (Dave 30 Nov 2026: "tree net traps that scoop up animals"; data/animals/traps.json kinds.net_trap_set, server_traps.gd,
# server_animals.gd hold). The Rope net is made by hand and set only by a tree. A deer that steps in is hoisted up and hangs there alive,
# counted for its owner's goal; the net stays up until E lowers it, and E waits while the animal lives. Killed, it lies on the ground below.
# By real weight a moose tears the net. A black bear tears its way out after tear_s and comes down fighting. Worn by each catch, it breaks.
#   godot --headless --path . --script res://src/worldgen/tools/test_net_trap.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const AnimalsScript := preload("res://src/stream/server_animals.gd")
const DIR := "user://test_net_trap"
const TREE := Vector3(30.0, 10.0, 30.0)
const NET := Vector3(32.0, 10.0, 30.0)

var passes: int = 0
var failures: int = 0
var said: Array = []
var player: Vector3 = Vector3(35.0, 10.0, 30.0)
var dead: Array = []


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(str(text))
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return 12.0 * 3600.0
	items.rain_now = func(): return 0.0
	items.trees_near_cached = func(point: Vector3, radius: float) -> Array:
		return [[TREE, "oak"]] if Vector2(point.x - TREE.x, point.z - TREE.z).length() <= radius else []
	items.setup(ItemTableScript.load_default(), DIR)
	items._fate_rng.seed = 91
	items.peer_connected_hello(1, "net-key-00000001")
	items.report_position(1, player)
	var traps = items._traps
	var c: Dictionary = traps.of("net_trap_set")

	var recipes: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/recipes.json"))
	var recipe: Dictionary = (recipes as Dictionary)["recipes"].get("rope_net", {}) if recipes is Dictionary else {}
	check(traps.is_kind("net_trap_set") and str(c.get("hold", "")) == "net", "the net trap is a trap kind that holds its catch")
	check(not recipe.is_empty() and str(recipe.get("station", "")) == "workbench" and bool(recipe.get("known", false)), "the Rope net is made at a workbench, known from the start (Dave 3 Dec 2026)")

	# Set only by a tree.
	var inv = items.inventory_of(1)
	var def: Dictionary = items._structure_of_kit("rope_net")
	items._place_structure(1, inv, -1, Vector3(80.0, 10.0, 80.0), 0, def)
	check(_net_at(items, Vector3(80.0, 10.0, 80.0)) == 0 and said.has(str(c["say_tree"])), "a net in the open is refused: it needs a tree")
	items._place_structure(1, inv, -1, NET, 0, def)
	var net: int = _net_at(items, NET)
	check(net != 0, "a net 2 m from a tree is set")

	var a = AnimalsScript.new()
	a.ground_height = func(_x, _z): return 10.0
	a.blocked = func(_x, _z): return false
	a.player_positions = func(): return [player]
	a.hour_now = func(): return 12.0
	a.game_seconds = func(): return 12.0 * 3600.0
	a.died = func(sp, pos, _peer): dead.append([sp, pos])
	a.setup()
	a.traits = false

	for sp in a.cfg["species"]:
		a.cfg["species"][sp]["target_per_player"] = 0

	a.big_game.player_info = func(): return [{"peer": 1, "pos": player}]
	a.big_game.hurt_player = func(_peer, _amount, _lethal, _cause, _from) -> String: return "hurt"
	a.trap_freed = func(trap_id, torn): traps.trap_freed(trap_id, torn)
	items.animal_hold = func(id, at, held): return a.hold(id, at, held)
	traps.kinds_cfg["net_trap_set"]["base_chance"] = 100.0

	# A deer steps in: hoisted, hanging alive, the net still there and up; the owner's goal counts.
	var deer: int = a.spawn("deer", NET.x - 2.0, NET.z, true)
	traps.on_pass(deer, "deer", Vector3(NET.x - 2.0, 10.0, NET.z), Vector3(NET.x - 0.3, 10.0, NET.z))
	check(a.animals[deer].has("held") and is_equal_approx(float(a.animals[deer]["pos"].y), 10.0 + float(c["lift_m"])), "the deer is hoisted up and hangs")
	check(items._items.has(net) and bool(items._items[net]["struct"].get("sprung", false)), "the net stays, sprung")
	var goals: Dictionary = items._goal_state_of(1)
	check(not goals.is_empty() and int(goals["goal_counts"].get(items._goal_count_key("net_catch", ""), 0)) == 1, "the catch counts for \"Catch an animal in a net trap\"")

	for n in 200:
		a.tick(0.1)

	check(a.animals.has(deer) and Vector2(a.animals[deer]["pos"].x - NET.x, a.animals[deer]["pos"].z - NET.z).length() <= 0.06, "it hangs where it was caught")
	said.clear()
	traps.collect(1, net)
	check(said.has(str(c["say_full"])) and bool(items._items[net]["struct"].get("sprung", false)), "E waits while it is alive in the net")

	# Killed: it lies on the ground below; E lowers the net and sets it again, worn by one.
	a.damage(deer, float(a.animals[deer]["hp"]) + 1.0, 1, "spear")
	check(dead.size() == 1 and str(dead[0][0]) == "deer", "killed in the net, it dies")
	traps.collect(1, net)
	check(items._items.has(net) and not items._items[net]["struct"].has("sprung") and int(items._items[net].get("wear", 0)) == 1, "E lowers the empty net and sets it again, worn by one")

	# A moose is too heavy: the net tears, the moose goes on.
	var moose: int = a.spawn("moose", NET.x - 2.0, NET.z, true)
	said.clear()
	traps.on_pass(moose, "moose", Vector3(NET.x - 2.0, 10.0, NET.z), Vector3(NET.x - 0.3, 10.0, NET.z))
	check(not items._items.has(net) and not a.animals[moose].has("held") and said.has(str(c["say_torn"])), "a moose tears the net and goes on")
	a.animals.erase(moose)

	# A black bear tears its way out after tear_s and comes down.
	items._place_structure(1, inv, -1, NET, 0, def)
	net = _net_at(items, NET)
	var bear: int = a.spawn("black_bear", NET.x - 2.0, NET.z, true)
	traps.on_pass(bear, "black_bear", Vector3(NET.x - 2.0, 10.0, NET.z), Vector3(NET.x - 0.3, 10.0, NET.z))
	check(a.animals[bear].has("held"), "a black bear is caught")
	# Stabbed from close by while held (animals audit 3-7): no provoke from the hold (it only calmed it 25 s), so it can strike back.
	player = Vector3(NET.x - 0.3 + 1.5, 10.0, NET.z)
	a.damage(bear, 1.0, 1, "spear")
	a.tick(0.1)
	check(a.animals.has(bear) and float(a.animals[bear].get("cool", 0.0)) <= 0.0, "stabbed in the net, it is not calmed for its cool-down (cool %.1f)" % float(a.animals[bear].get("cool", 0.0)))
	var was_state: int = int(a.animals[bear]["state"])
	a.animals[bear]["state"] = a.big_game.STRIKE   # a blow wound up in the hold
	a.damage(bear, 1.0, 1, "spear")
	check(a.animals.has(bear) and int(a.animals[bear]["state"]) == a.big_game.STRIKE and a.animals[bear].has("held"), "stabbed mid-blow in the net, it keeps its blow (state %d)" % int(a.animals[bear]["state"]))
	a.animals[bear]["state"] = was_state
	player = Vector3(60.0, 10.0, 30.0)

	for n in int(float(c["tear_s"]["black_bear"]) * 10.0 * 0.5):
		a.tick(0.1)

	check(a.animals.has(bear) and a.animals[bear].has("held"), "it is still in the net halfway to its tear time")

	for n in int(float(c["tear_s"]["black_bear"]) * 10.0 * 0.6) + 40:
		a.tick(0.1)

	check(a.animals.has(bear) and not a.animals[bear].has("held") and not items._items.has(net), "then it tears out and the net is gone")
	check(a.animals.has(bear) and is_equal_approx(float(a.animals[bear]["pos"].y), 10.0), "and it comes down to the ground")

	# Worn out: a net at its last use breaks when it is set again.
	items._place_structure(1, inv, -1, NET, 0, def)
	net = _net_at(items, NET)
	items._items[net]["wear"] = int(c["default_durability"]) - 1
	items._items[net]["struct"]["sprung"] = true
	said.clear()
	traps.collect(1, net)
	check(not items._items.has(net) and said.has(str(c["say_broke"])), "a worn-out net breaks when it is set again")

	var wire: String = FileAccess.get_file_as_string("res://scenes/terrain_server/terrain_server.gd")
	check(wire.contains("animals.trap_freed = func(trap_id, torn)"), "the server tells the traps when a held animal dies or tears free")

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


func _net_at(items, at: Vector3) -> int:
	for id in items._items:
		var it: Dictionary = items._items[id]

		if it.has("struct") and str(it["struct"].get("kind", "")) == "net_trap_set" and Vector2(it["pos"].x - at.x, it["pos"].z - at.z).length() < 0.1:
			return int(id)

	return 0
