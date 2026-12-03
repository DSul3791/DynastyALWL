extends SceneTree

# The Pit trap (Dave 30 Nov 2026: bigger traps "to catch and kill, deer, moose, bears"; data/animals/traps.json kinds.pit_trap_set,
# server_traps.gd, server_animals.gd hold). The Small pit trap (the old Pit cover) goes over a hole dug deep enough, lying on its rim; a deer
# that steps onto it falls in and is held alive on the floor of the hole and the cover is used up; a rabbit falls through and the cover stays
# set (Dave 3 Dec 2026: "any animal that steps on it falls in it"); a moose, too big for a Small pit, breaks the cover and gets out; a new
# pit trap set down near an open pit goes over it and digs nothing. A held animal stays
# in the pit however far the players go, strikes only at someone down in it (a bear at the rim does nothing, one in the pit swipes), dies
# where it is when killed or left a game day, and a bear smells bait in a pit from 150 m. Pit traps dig their own hole (Dave 3 Dec 2026): set
# down, a Large pit trap digs a square pit 3 m across and 1.9 m deep under its cover and lays the dirt and stones in piles behind the player,
# none in the pack; under water, on rock or over a tree it is refused and nothing is dug; a spiked pit kills what falls in, a kill by its owner.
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
var dug: Array = []   # the spheres the pit traps dug: [centre, radius]


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


# The ground: flat at 10 m, with a hole 2 m deep and 0.9 m across the middle at PIT while `hole` is on, and every sphere a pit trap dug.
func ground(x: float, z: float) -> float:
	var h: float = 10.0 - depth if hole and Vector2(x - PIT.x, z - PIT.z).length() <= 0.9 else 10.0

	for sphere in dug:
		var c: Vector3 = sphere[0]
		var r: float = sphere[1]
		var d2: float = (x - c.x) * (x - c.x) + (z - c.z) * (z - c.z)

		if d2 < r * r:
			h = minf(h, c.y - sqrt(r * r - d2))

	return h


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
	check(items.table.number_of("pit_cover") > 0 and items.table.number_of("pit_trap_set") > 0, "the Small pit trap and its set piece are items")
	check(not str(items.table.entry("pit_cover").get("name", "")).to_lower().contains("kit"), "the word kit is not shown")
	check(not recipe.is_empty() and str(recipe.get("station", "")) == "workbench" and bool(recipe.get("known", false)), "the cover is made at a workbench, known from the start (Dave 3 Dec 2026: \"all traps should be made at the work bench\")")
	var shovel_used: bool = false

	for row in recipe.get("needs", []):
		shovel_used = shovel_used or str(row[0]) == "wooden_shovel"

	check(shovel_used and not str(recipe.get("keeps", [])).contains("shovel"), "making it uses up a wooden shovel (Dave: \"symbolic of wearing out a shovel digging the hole\")")

	# Placing: over flat ground it is refused, saying how; over a hole 2 m deep it lies on the rim.
	var inv = items.inventory_of(1)
	var def: Dictionary = items._structure_of_kit("pit_cover")
	check(str(def.get("kind", "")) == "pit_trap_set", "the Pit cover sets a pit_trap_set")
	var far: Vector3 = Vector3(-60.0, 10.0, -60.0)
	var before: int = items._items.size()
	items._place_structure(1, inv, -1, far, 0, def)
	check(items._items.size() == before and said.has(str(traps.of("pit_trap_set")["say_shallow"])), "with nothing to dig with, a cover on flat ground is refused")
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

	# Dave 3 Dec 2026: "any animal that steps on it falls in it". A rabbit falls through and is held in the pit; too small to break the cover, which stays set.
	traps.kinds_cfg["pit_trap_set"]["base_chance"] = 0.0   # no roll any more: the odds do not decide a step onto the cover
	var rabbit: int = a.spawn("rabbit", PIT.x - 2.0, PIT.z, true)
	traps.on_pass(rabbit, "rabbit", Vector3(PIT.x - 2.0, 10.0, PIT.z), Vector3(PIT.x, 10.0, PIT.z))
	check(items._items.has(cover) and a.animals.has(rabbit) and a.animals[rabbit].has("held") and is_equal_approx(float(a.animals[rabbit]["pos"].y), 8.0), "a rabbit falls through into the pit and is held; the cover stays set")
	check(int(items._goal_state_of(1)["goal_counts"].get(items._goal_count_key("pit_catch", ""), 0)) == 0, "a rabbit is not the big game of the goal")
	check(items._items.has(cover) and str(items._items[cover]["struct"].get("live", "")) == "rabbit" and str(items._struct_extra(items._items[cover]).get("live", "")) == "rabbit", "the cover says a rabbit is down there, so E is offered")

	# The coordinator, 3 Dec 2026 ("nothing should be hidden from players"): E on the cover takes it out, whole, as from a snare; the cover stays set.
	items.animal_snare = func(id): return a.snare(id)
	var whole_rabbit: int = items.table.number_of("whole_rabbit")
	var rabbits_before: int = inv.count_of(whole_rabbit)
	check(traps.collect(1, cover) and not a.animals.has(rabbit) and inv.count_of(whole_rabbit) == rabbits_before + 1, "E takes the rabbit out of the pit, whole, into the pack")
	check(items._items.has(cover) and not items._items[cover]["struct"].has("live") and not traps.collect(1, cover), "the cover stays set and holds nothing more")

	# One dead down there (the stakes, a shot, or left a day): E takes its body out too.
	var dead_rabbit: int = items.make_carcass("rabbit", Vector3(PIT.x + 0.2, 8.0, PIT.z), 1)
	items._items[cover]["struct"]["live"] = "rabbit"
	check(traps.collect(1, cover) and not items._items.has(dead_rabbit) and inv.count_of(whole_rabbit) == rabbits_before + 2 and not items._items[cover]["struct"].has("live"), "E takes a dead one out whole")
	var two: Array = [items.make_carcass("rabbit", Vector3(PIT.x + 0.2, 8.0, PIT.z), 1), items.make_carcass("fox", Vector3(PIT.x - 0.2, 8.0, PIT.z), 1)]
	items._items[cover]["struct"]["live"] = "rabbit"
	check(traps.collect(1, cover) and items._items[cover]["struct"].has("live"), "two down there: one comes out, the cover still offers the other")
	check(traps.collect(1, cover) and not items._items.has(two[0]) and not items._items.has(two[1]) and not items._items[cover]["struct"].has("live"), "and E takes the second")
	items._items[cover]["struct"]["live"] = "rabbit"   # stale: a restart lost the live one
	said.clear()
	check(traps.collect(1, cover) and not items._items[cover]["struct"].has("live") and said.has(str(traps.of("pit_trap_set")["say_pit_empty"])), "a mark with nothing under it is cleared, and said")
	var corner_rabbit: int = a.spawn("rabbit", PIT.x - 2.0, PIT.z - 2.0, true)
	traps.on_pass(corner_rabbit, "rabbit", Vector3(PIT.x - 1.0, 10.0, PIT.z - 1.0), Vector3(PIT.x - 0.7, 10.0, PIT.z - 0.7))
	check(a.animals.has(corner_rabbit) and a.animals[corner_rabbit].has("held"), "a step onto the cover's corner falls in too (the cover is square)")
	a.animals.erase(corner_rabbit)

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

	# Bait: a black bear 100 m off smells meat in a set pit and goes to it; a deer is not drawn, nor a brown bear, too big for the Small pit;
	# 200 m is too far; an unbaited pit draws nothing.
	items._place_structure(1, inv, -1, Vector3(PIT.x, 8.0, PIT.z), 0, def)
	var second: int = _cover_at(items, PIT)
	check(second != 0, "a new cover sets the pit again")

	# An animal the cover does not take (a tame companion: server_animals hold) walks over it on top. Before, it dropped onto the
	# floor of the pit under the cover (the dug ground lets a walker jump down 2 m) and could not scramble up the wall (1.8 to 1.9 m in a dug pit): stuck there for good.
	a.ground_edited = func(x, z): return Vector2(x - PIT.x, z - PIT.z).length() < 3.0
	a.walk_cover = func(x, z): return traps.cover_top(x, z)
	var cross: Dictionary = a.walk_step(Vector3(PIT.x - 1.0, 10.0, PIT.z), Vector3(PIT.x + 3.0, 10.0, PIT.z), 1.5, 0.5, a.ground_height, a.blocked)
	check(cross["moved"] and absf(float(cross["pos"].x) - PIT.x) < 0.5 and is_equal_approx(float(cross["pos"].y), 10.0), "an animal not taken walks over the cover on top, not down into the pit (%s)" % str(cross["pos"]))
	check(is_nan(traps.cover_top(PIT.x + 1.2, PIT.z)) and is_nan(traps.cover_top(PIT.x + 40.0, PIT.z)), "past the cover's edge there is no cover")
	check(traps._pit_near(PIT) and not traps._pit_near(PIT + Vector3(40.0, 0.0, 0.0)), "a step by an animal only a pit takes looks at the trap grid only near a set pit")
	items._items[second]["struct"]["yaw"] = 30.0   # a cover turned as the dig turns its square (server_items _dig_pit: Basis(UP, yaw) * the square's own spot)
	var turned: Basis = Basis(Vector3.UP, deg_to_rad(30.0))
	var wrong: Basis = Basis(Vector3.UP, deg_to_rad(-30.0))
	var corner: Vector3 = PIT + turned * Vector3(0.75, 0.0, 0.75)
	var other_way: Vector3 = PIT + wrong * Vector3(0.78, 0.0, 0.78)
	check(not is_nan(traps.cover_top(corner.x, corner.z)) and is_nan(traps.cover_top(other_way.x, other_way.z)), "a turned cover covers its own corners, turned the way its pit was dug")
	items._items[second]["struct"]["yaw"] = 0.0
	var walker: int = a.spawn("deer", PIT.x - 3.0, PIT.z, true)
	a.animals[walker]["target"] = Vector3(PIT.x + 3.0, 10.0, PIT.z)
	a.animals[walker]["companion_id"] = 99   # a tame deer: never taken by a trap

	for n in 15:   # 0.6 m steps from 3 m out: none lands in the rim of the test's round hole that sticks out past the square cover
		var was: Vector3 = a.animals[walker]["pos"]
		var stepped: Dictionary = a.walk_step(was, a.animals[walker]["target"], 1.5, 0.4, a.ground_height, a.blocked)
		a.animals[walker]["pos"] = stepped["pos"]
		traps.on_pass(walker, "deer", was, stepped["pos"])

	check(items._items.has(second) and not a.animals[walker].has("held") and a.animals[walker]["pos"].x > PIT.x + 1.0 and is_equal_approx(float(a.animals[walker]["pos"].y), 10.0), "a tame deer the cover did not take crossed it and went on (%s)" % str(a.animals[walker]["pos"]))
	a.animals.erase(walker)
	a.ground_edited = Callable()
	a.walk_cover = Callable()
	check(FileAccess.get_file_as_string("res://scenes/terrain_server/terrain_server.gd").contains("animals.walk_cover ="), "the server tells the animals where the covers are")
	check(traps.bait_draw("black_bear", PIT + Vector3(100.0, 0.0, 0.0)) == Vector3.INF, "an unbaited pit draws no bear")
	var meat: int = items._next_id
	items._next_id += 1
	items._items[meat] = {"number": items.table.number_of("raw_meat"), "count": 1, "pos": PIT + Vector3(0.3, -2.0, 0.0), "left": 1.0e9}
	var drawn: Vector3 = traps.bait_draw("black_bear", PIT + Vector3(100.0, 0.0, 0.0))
	check(second != 0 and drawn != Vector3.INF and Vector2(drawn.x - PIT.x, drawn.z - PIT.z).length() < 0.1, "a bear 100 m off goes to meat in the pit")
	check(traps.bait_draw("deer", PIT + Vector3(100.0, 0.0, 0.0)) == Vector3.INF and traps.bait_draw("bear", PIT + Vector3(100.0, 0.0, 0.0)) == Vector3.INF, "a deer is not drawn from afar, nor a brown bear to a Small pit")
	check(traps.bait_draw("black_bear", PIT + Vector3(200.0, 0.0, 0.0)) == Vector3.INF, "200 m is past its nose")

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

	# The open-hole rule (animals never step down further than they can climb back) does not free or confuse a caught animal: it stays held on
	# the floor of the broken-cover pit, and a hunter at the rim still gets the kill and its body.
	a.ground_edited = func(x, z): return Vector2(x - PIT.x, z - PIT.z).length() < 3.0

	for n in 100:
		a.tick(0.1)

	check(caught != 0 and a.animals.has(caught) and a.animals[caught].has("held") and is_equal_approx(float(a.animals[caught]["pos"].y), 8.0), "in dug ground the caught deer stays held on the pit floor")
	var kills: int = dead.size()

	if caught != 0 and a.animals.has(caught):
		a.damage(caught, float(a.animals[caught]["hp"]) + 1.0, 1, "arrow")

	check(dead.size() == kills + 1 and str(dead[-1][0]) == "deer" and is_equal_approx(float(dead[-1][1].y), 8.0), "shot from the rim, it dies on the pit floor, its body there for the hunter")
	a.ground_edited = Callable()

	# Too big for the hole (the coordinator's call, 3 Dec 2026): a moose on a Small pit breaks the cover and stumbles on out, not held; its owner is told.
	items.animal_clear = func(id, at, half): return a.stumble_out(id, at, half)
	items._place_structure(1, inv, -1, Vector3(PIT.x, 8.0, PIT.z), 0, def)
	var third: int = _cover_at(items, PIT)
	var moose: int = a.spawn("moose", PIT.x - 2.0, PIT.z, true)
	a.animals[moose]["heading"] = 0.0   # walking east
	said.clear()
	traps.on_pass(moose, "moose", Vector3(PIT.x - 2.0, 10.0, PIT.z), Vector3(PIT.x - 0.5, 10.0, PIT.z))
	check(third != 0 and not items._items.has(third), "a moose breaks the Small pit's cover")
	check(a.animals.has(moose) and not a.animals[moose].has("held") and a.animals[moose]["pos"].x > PIT.x + 1.1 and is_equal_approx(float(a.animals[moose]["pos"].y), 10.0), "too big for the hole, it stumbles on out the far side (%s)" % (str(a.animals[moose]["pos"]) if a.animals.has(moose) else "gone"))
	check(said.has(str(traps.of("pit_trap_set")["say_too_big"]) % "moose"), "the owner is told (%s)" % str(said))
	a.animals.erase(moose)
	check(FileAccess.get_file_as_string("res://scenes/terrain_server/terrain_server.gd").contains("items.animal_clear ="), "the server wires the stumble to the animals")

	# Dave 3 Dec 2026: "if we want to put another cover over the same hole, we don't have to dig a new hole": set down 2 m off the open pit (nothing
	# here can dig yet), a pit trap goes over that pit.
	items._place_structure(1, inv, -1, Vector3(PIT.x + 2.0, 10.0, PIT.z + 0.5), 0, def)
	var again: int = 0

	for id in items._items:
		if items._items[id].has("struct") and str(items._items[id]["struct"].get("kind", "")) == "pit_trap_set" and Vector2(items._items[id]["pos"].x - PIT.x, items._items[id]["pos"].z - PIT.z).length() < 0.3:
			again = int(id)

	check(again != 0 and is_equal_approx(float(items._items[again]["pos"].y), 10.0), "a pit trap set down 2 m from an open pit goes over that pit (%s)" % str(said))
	check(traps.find_hole(Vector3(PIT.x + 2.0, 10.0, PIT.z), "pit_trap_set").is_equal_approx(Vector3(PIT.x + 2.0, 10.0, PIT.z)), "a pit under a set cover is not taken again")
	check(traps.find_hole(Vector3(PIT.x + 5.0, 10.0, PIT.z), "pit_trap_set").is_equal_approx(Vector3(PIT.x + 5.0, 10.0, PIT.z)), "past 3 m it is not found")
	items._items.erase(again)

	# Pit traps dig their own pit (Dave 3 Dec 2026). The ground takes spheres; the yields are loam's (soil and stones).
	items.dig_ground = func(centre, r):
		dug.append([centre, r])
		return [Vector2i.ZERO]
	items.ground_material = func(x, _z): return "rock" if x < -900.0 else "loam"
	a.died = func(sp, pos, peer):
		dead.append([sp, pos, peer])
		items.make_carcass(sp, pos, peer)
	items._place_structure(1, inv, -1, Vector3(PIT.x, 8.0, PIT.z), 0, def)
	check(_cover_at(items, PIT) != 0 and dug.is_empty(), "over a hole already deep enough a pit trap only lays its cover: nothing is dug")
	var pit2: Vector3 = Vector3(150.0, 10.0, 150.0)
	player = pit2 + Vector3(3.0, 0.0, 0.0)
	items.report_position(1, player)
	var soil_n: int = items.table.number_of("soil")
	var stone_n: int = items.table.number_of("stone")
	var soil_before: int = inv.count_of(soil_n)
	var large: Dictionary = items._structure_of_kit("pit_large")
	check(str(large.get("kind", "")) == "pit_large_set", "the Large pit trap sets a pit_large_set")
	said.clear()
	items._place_structure(1, inv, -1, pit2, 0, large)
	var big: int = _cover_at(items, pit2, "pit_large_set")
	check(big != 0 and is_equal_approx(float(items._items[big]["pos"].y), 10.0), "set down, the Large pit trap lies on the ground with its cover (%s)" % str(said))
	check(not dug.is_empty() and dug.size() <= 60, "it dug its pit with a few dozen ground edits (%d)" % dug.size())
	var mid_h: float = ground(pit2.x, pit2.z)
	var corner_h: float = ground(pit2.x + 1.2, pit2.z + 1.2)
	var edge_h: float = ground(pit2.x + 1.3, pit2.z)
	check(absf(mid_h - 8.1) < 0.15 and absf(edge_h - 8.1) < 0.35, "1.9 m deep across its floor (middle %.2f, by a wall %.2f)" % [mid_h, edge_h])
	check(corner_h < 9.0, "square, not round: its corners are dug too (%.2f at 1.70 m out on the diagonal, past a round hole 3 m across)" % corner_h)
	check(is_equal_approx(ground(pit2.x + 1.8, pit2.z), 10.0) and is_equal_approx(ground(pit2.x, pit2.z - 1.8), 10.0), "no wider than 3 m")
	check(not traps.needs_dig(pit2, "pit_large_set") and float(traps.rim_height(pit2, traps.of("pit_large_set"))) - mid_h <= float(traps.of("pit_large_set")["depth_max_m"]), "deep enough for the cover, and no deeper than an animal drops")
	var piles: Dictionary = {}

	for id in items._items:
		var it: Dictionary = items._items[id]

		if not it.has("struct") and int(it["number"]) in [soil_n, stone_n] and Vector2(it["pos"].x - pit2.x, it["pos"].z - pit2.z).length() < 12.0:
			piles[int(it["number"])] = piles.get(int(it["number"]), []) + [it]

	check(piles.has(soil_n) and piles.has(stone_n) and piles[soil_n].size() == 1 and piles[stone_n].size() == 1, "the dirt in one pile, the stones in another (%s)" % str(piles.keys()))

	if piles.has(soil_n) and piles.has(stone_n):
		var soil_pile: Dictionary = piles[soil_n][0]
		var stone_pile: Dictionary = piles[stone_n][0]
		check(int(soil_pile["count"]) >= 12, "the dirt of 17 cubic metres (%d soil)" % int(soil_pile["count"]))
		check(soil_pile["pos"].x > player.x and stone_pile["pos"].x > player.x - 0.5 and (soil_pile["pos"] as Vector3).distance_to(stone_pile["pos"]) > 2.0, "behind the player, apart (%s, %s)" % [str(soil_pile["pos"]), str(stone_pile["pos"])])

	check(inv.count_of(soil_n) == soil_before, "none of it goes into the pack")

	# Refused, nothing dug: under water, on rock, over a tree.
	var edits: int = dug.size()
	items.water_depth_at = func(p): return 1.0 if Vector2(p.x - 300.0, p.z - 300.0).length() < 5.0 else 0.0
	items.trees_near = func(p, r): return [[Vector2i.ZERO, 1]] if Vector2(p.x - 500.0, p.z - 500.0).length() < r + 0.1 else []

	for row in [[Vector3(300.0, 10.0, 300.0), "say_water"], [Vector3(-1000.0, 10.0, 300.0), "say_rock"], [Vector3(500.0, 10.0, 501.0), "say_tree"]]:
		said.clear()
		items.report_position(1, row[0] + Vector3(3.0, 0.0, 0.0))
		items._place_structure(1, inv, -1, row[0], 0, large)
		check(_cover_at(items, row[0], "pit_large_set") == 0 and dug.size() == edits and said.has(str(traps.of("pit_large_set")[row[1]])), "%s: refused, nothing dug (%s)" % [str(row[1]), str(said)])

	items.water_depth_at = Callable()
	items.trees_near = Callable()

	# A spiked pit: a deer that falls in dies on its floor, a kill by the trap's owner, its body there; the goals hear both catches.
	var pit3: Vector3 = Vector3(220.0, 10.0, 150.0)
	player = pit3 + Vector3(3.0, 0.0, 0.0)
	items.report_position(1, player)
	items._place_structure(1, inv, -1, pit3, 0, items._structure_of_kit("pit_spiked"))
	var spiked: int = _cover_at(items, pit3, "pit_spiked_set")
	check(spiked != 0 and bool(traps.of("pit_spiked_set").get("spiked", false)), "a Spiked small pit trap is set")
	var deaths: int = dead.size()
	var pits_before: int = int(items._goal_state_of(1)["goal_counts"].get(items._goal_count_key("pit_catch", ""), 0))
	var deer2: int = a.spawn("deer", pit3.x - 2.0, pit3.z, true)
	traps.on_pass(deer2, "deer", Vector3(pit3.x - 2.0, 10.0, pit3.z), Vector3(pit3.x - 0.4, 10.0, pit3.z))
	check(not a.animals.has(deer2) and dead.size() == deaths + 1 and int(dead[-1][2]) == 1, "the stakes kill it, a kill by the trap's owner")
	check(dead.size() > deaths and float(dead[-1][1].y) < 8.5, "it lies on the pit's floor (%.2f)" % (float(dead[-1][1].y) if dead.size() > deaths else 0.0))
	var body: bool = false

	for id in items._items:
		body = body or str(items._items[id].get("struct", {}).get("kind", "")) == "carcass" and Vector2(items._items[id]["pos"].x - pit3.x, items._items[id]["pos"].z - pit3.z).length() < 1.0

	check(body, "its body lies there to be worked")
	goals = items._goal_state_of(1)
	check(int(goals["goal_counts"].get(items._goal_count_key("spiked_catch", ""), 0)) == 1 and int(goals["goal_counts"].get(items._goal_count_key("pit_catch", ""), 0)) == pits_before + 1, "it counts for the spiked pit goal and the pit trap goal")

	# A spiked Large or Huge pit has every number of the plain pit under it ("like" goes all the way up).
	for kind in ["pit_spiked_large_set", "pit_spiked_huge_set"]:
		var row: Dictionary = traps.of(kind)
		check(str(row.get("hold", "")) == "pit" and row.has("depth_min_m") and row.has("pit_no_dig") and bool(row.get("spiked", false)) and float(row.get("pit_w_m", 0.0)) > 2.0, "%s is a held, spiked pit of its size" % kind)

	# The Huge pit trap from the pack: the kit is taken, the pit dug 5.5 m across reads as deep as it is; taken up it gives nothing back
	# (its shovel was worn out on that pit), and a new one set over the same pit only lays its cover.
	var pit4: Vector3 = Vector3(300.0, 10.0, -200.0)
	player = pit4 + Vector3(4.5, 0.0, 0.0)
	items.report_position(1, player)
	var huge_n: int = items.table.number_of("pit_huge")
	items.give(1, huge_n, 1)
	var huge_slot: int = -1

	for slot in inv.slot_count:
		if inv.numbers[slot] == huge_n:
			huge_slot = slot

	check(huge_slot >= 0, "a Huge pit trap in the pack")
	var huge: Dictionary = items._structure_of_kit("pit_huge")
	edits = dug.size()
	items._place_structure(1, inv, huge_slot, pit4, 0, huge)
	var huge_id: int = _cover_at(items, pit4, "pit_huge_set")
	var huge_c: Dictionary = traps.of("pit_huge_set")
	var huge_depth: float = float(traps.rim_height(pit4, huge_c)) - ground(pit4.x, pit4.z)
	check(huge_id != 0 and inv.count_of(huge_n) == 0 and dug.size() - edits <= 60, "set down, the kit is used and the Huge pit dug (%d edits)" % (dug.size() - edits))
	check(not traps.needs_dig(pit4, "pit_huge_set") and huge_depth >= float(huge_c["depth_min_m"]) and huge_depth <= float(huge_c["depth_max_m"]) + 0.01, "its rim is read outside the dug square: %.2f m deep" % huge_depth)
	check(ground(pit4.x + 2.4, pit4.z + 2.4) < 9.0 and is_equal_approx(ground(pit4.x + 3.3, pit4.z), 10.0), "5.5 m across, corners dug, no wider")
	said.clear()
	items.report_position(1, pit4 + Vector3(2.0, 0.0, 0.0))

	if huge_id != 0:
		items._take_down(1, inv, huge_id)

	check(huge_id != 0 and not items._items.has(huge_id) and inv.count_of(huge_n) == 0 and said.has(str(huge_c["say_taken_up"])), "taken up, the cover comes apart and nothing comes back (%s)" % str(said))
	edits = dug.size()
	items._place_structure(1, inv, -1, pit4, 0, huge)
	check(_cover_at(items, pit4, "pit_huge_set") != 0 and dug.size() == edits, "a new Huge pit trap over the same pit only lays its cover")

	# The server wires both ways.
	var wire: String = FileAccess.get_file_as_string("res://scenes/terrain_server/terrain_server.gd")
	check(wire.contains("items.animal_hold = func(id, at, c): return animals.hold(id, at, c)") and wire.contains("animals.bait_draw =") and wire.contains("items.animal_put = func(sp, at)"), "the server wires the pit trap to the animals")

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


func _cover_at(items, at: Vector3, kind: String = "pit_trap_set") -> int:
	for id in items._items:
		var it: Dictionary = items._items[id]

		if it.has("struct") and str(it["struct"].get("kind", "")) == kind and Vector2(it["pos"].x - at.x, it["pos"].z - at.z).length() < 0.1:
			return int(id)

	return 0
