extends SceneTree

# Mine guardians (docs/TODO.md G5 slice 2; server_mine_guards.gd): a strong bear dens at each abandoned mine's hoard. It is made when a player
# comes within WAKE_M of the doorstep or the hoard, never within CLEAR_M of a player or where a player built; made at midday it lies asleep at
# the hoard; it is taken off with no player within GONE_M; killed by a player it stays dead for the hoard's refill days (saved), lost another
# way it comes back; a bear a player tames is no guardian any more.
#   godot --headless --path . --script res://src/worldgen/tools/test_mine_guards.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")
const AnimalsScript := preload("res://src/stream/server_animals.gd")
const NamedScript := preload("res://src/stream/server_named_beasts.gd")

const DOOR := Vector2(500.0, 0.0)
const HOARD := Vector3(525.0, 9.0, 6.0)

var failures: int = 0
var game_s: float = 10.0 * 86400.0
var dir: String = "user://test_mine_guards"
var players: Array = [Vector3(300.0, 10.0, 0.0)]


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func make_trade(items, animals):
	var trade = TradeScript.new()
	trade.items = items
	trade.npcs = {"npcs": {}}
	trade.setup(dir)
	trade.now = func(): return 1000.0
	trade.game_seconds = func(): return game_s
	trade.named_beasts = NamedScript.new()
	trade.named_beasts.trade = trade
	trade.named_beasts.animals = animals
	trade.named_beasts.mine_guards.trade = trade
	trade.named_beasts.mine_guards.animals = animals
	return trade


func guard_of(animals) -> Dictionary:
	for a in animals.animals.values():
		if str(a.get("named", "")) == "mine_guard:500,0":
			return a

	return {}


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items._goals_loaded = true
	items.peer_connected_hello(1, "guardkey00001")
	var said: Array = []
	items.send_notice = func(_p, text): said.append(str(text))

	var animals = AnimalsScript.new()
	animals.ground_height = func(_x, _z): return 10.0
	animals.blocked = func(_x, _z): return false
	animals.player_positions = func(): return players
	animals.setup()
	animals.hour_now = func(): return 12.0
	animals.season_now = func(): return "summer"

	for sp in animals.cfg["species"]:
		animals.cfg["species"][sp]["target_per_player"] = 0   # no other animals spawn

	var walk := PackedVector3Array([Vector3(DOOR.x, 10.0, DOOR.y), Vector3(505.0, 10.0, 0.0), Vector3(515.0, 9.5, 0.0), Vector3(525.0, 9.0, 0.0), HOARD])
	animals.cave_den_mouths = func(_x, _z, sp): return PackedVector2Array([DOOR]) if sp == "mine" else PackedVector2Array()
	animals.cave_den_path = func(x, z, sp): return walk if sp == "mine" and Vector2(x, z).distance_to(DOOR) <= 1.0 else PackedVector3Array()

	var trade = make_trade(items, animals)
	var guards = trade.named_beasts.mine_guards

	# Far off (200 m): nothing. 100 m off: a strong bear, asleep at the hoard at midday.
	guards.tick()
	check(guard_of(animals).is_empty(), "a player 200 m off: no guardian yet")
	players[0] = Vector3(400.0, 10.0, 0.0)
	guards.tick()
	var a: Dictionary = guard_of(animals)
	var top: int = animals.level_span(DOOR.x, DOOR.y).y
	check(str(a.get("sp", "")) == "bear" and int(a.get("level", 0)) == top + 5, "a player 100 m off: a bear guards the mine, level %d (top %d + 5)" % [int(a.get("level", 0)), top])
	check(bool(a.get("in_cave", false)) and (a["pos"] as Vector3).distance_to(HOARD) <= 3.1, "made at midday it lies at the hoard (%s)" % str(a.get("pos")))
	var first: int = int(a.get("id", 0))

	# G5 slice 3: in its den room a guardian ignores fire (a cornered bear); a plain den bear there leaves a torch bearer alone (R-ANIMAL-FIRE).
	var hurts: Array = [0]
	animals.big_game.player_info = func(): return [{"peer": 1, "pos": (a["pos"] as Vector3) + Vector3(1.0, 0.0, 0.0)}]
	animals.big_game.hurt_player = func(_peer, _amount, _lethal, _cause, _from):
		hurts[0] += 1
		return "hurt"
	animals._fire_cache = [[a["pos"], 50.0]]
	var warned: bool = false

	for _n in 40:
		animals._step(a, 0.25, INF, Vector3.INF, INF, Vector3.INF)
		warned = warned or int(a["state"]) == animals.WARN or int(a["state"]) == animals.big_game.CHARGE

	check(warned, "a torch bearer beside the guardian in its den room is warned and charged")
	var plain_name: String = str(a["named"])
	a.erase("named")
	animals.goblins._calm(a, animals.species_def("bear"))
	a["cool"] = 0.0   # _calm sets a 25 s cool-down; without this no warning could come, fire or not
	warned = false

	for _n in 40:
		animals._step(a, 0.25, INF, Vector3.INF, INF, Vector3.INF)
		warned = warned or int(a["state"]) == animals.WARN or int(a["state"]) == animals.big_game.CHARGE

	check(not warned, "a plain den bear there leaves the torch bearer alone")
	a["named"] = plain_name
	animals._fire_cache = []
	animals.big_game.player_info = func(): return []
	guards.tick()
	check(animals.animals.values().filter(func(b): return str(b.get("named", "")) == "mine_guard:500,0").size() == 1, "one guardian per mine")

	# No player within 300 m: it goes, with its young; never made on a player (within 60 m); made again on the next approach.
	players[0] = Vector3(1000.0, 10.0, 0.0)
	var young: Array = a.get("young", [])
	guards.tick()
	check(not animals.animals.has(first) and young.all(func(k): return not animals.animals.has(k)), "no player within 300 m: it is taken off, its young too")
	players[0] = Vector3(480.0, 10.0, 0.0)
	guards.tick()
	check(guard_of(animals).is_empty(), "a player 20 m from the doorstep: never made on top of them")
	players[0] = Vector3(400.0, 10.0, 0.0)
	guards.tick()
	check(not guard_of(animals).is_empty(), "back 100 m off: made again")

	# A player built at the mouth: no guardian.
	animals.animals.erase(int(guard_of(animals)["id"]))
	trade.named_beasts.died(-1, {"named": "mine_guard:500,0"})
	animals.no_spawn = func(x, z): return Vector2(x, z).distance_to(DOOR) < 20.0
	guards.tick()
	check(guard_of(animals).is_empty(), "a player built at the mouth: no guardian")
	animals.no_spawn = Callable()

	# Lost with no player's blow (a trap, wolves): it comes back.
	guards.tick()
	check(not guard_of(animals).is_empty(), "lost with no player's blow: it comes back")

	# A player kills it: one line to them, no guardian for 7 game days (kept over a save and load), then it comes back.
	var body: Dictionary = AnimalsScript.dead_body_of(guard_of(animals))
	check(str(body.get("named", "")) == "mine_guard:500,0", "the dead body carries its mine")
	animals.animals.erase(int(guard_of(animals)["id"]))
	trade.named_beasts.died(1, body)
	check(said.has("You killed the bear that guarded this old mine."), "the killer is told")
	guards.tick()
	check(guard_of(animals).is_empty(), "killed: no guardian the same day")
	var trade2 = make_trade(items, animals)
	game_s += 6.0 * 86400.0
	trade2.named_beasts.mine_guards.tick()
	check(guard_of(animals).is_empty(), "after a save and load, 6 days on: still none")
	game_s += 1.1 * 86400.0
	trade2.named_beasts.mine_guards.tick()
	check(not guard_of(animals).is_empty(), "7 days on: a new guardian")

	# Caught in a player's trap: still the one guardian, kept far off; killed there, the mine rests.
	var caught: Dictionary = guard_of(animals)
	caught["held"] = {"trap": 1}
	players[0] = Vector3(420.0, 10.0, 0.0)
	trade2.named_beasts.mine_guards.tick()
	check(str(caught.get("named", "")) == "mine_guard:500,0" and animals.animals.values().filter(func(b): return str(b.get("named", "")) == "mine_guard:500,0").size() == 1, "trapped: still the one guardian")
	players[0] = Vector3(2000.0, 10.0, 0.0)
	trade2.named_beasts.mine_guards.tick()
	check(animals.animals.has(int(caught["id"])), "trapped: never taken off")
	var caught_body: Dictionary = AnimalsScript.dead_body_of(caught)
	animals.animals.erase(int(caught["id"]))
	trade2.named_beasts.died(1, caught_body)
	players[0] = Vector3(400.0, 10.0, 0.0)
	trade2.named_beasts.mine_guards.tick()
	check(guard_of(animals).is_empty(), "killed in the trap: the mine rests")
	game_s += 7.1 * 86400.0
	trade2.named_beasts.mine_guards.tick()

		# Tamed by a player: an ordinary bear, never taken off as a guardian.
	var tame: Dictionary = guard_of(animals)
	tame["tamed_by"] = "guardkey00001"
	trade2.named_beasts.mine_guards.tick()
	check(not tame.has("named") and animals.animals.has(int(tame["id"])), "a tamed guardian is an ordinary bear now")

	# G5 slice 3: a bear cave's door (tile animal_den_paths["bear"]): an ordinary bear holding the den becomes its guardian, no second bear.
	var cave_door := Vector2(900.0, 0.0)
	var cave_walk := PackedVector3Array([Vector3(cave_door.x, 10.0, cave_door.y), Vector3(906.0, 9.5, 0.0), Vector3(914.0, 9.0, 0.0), Vector3(914.0, 9.0, 10.0)])
	animals.cave_den_mouths = func(_x, _z, sp): return PackedVector2Array([DOOR]) if sp == "mine" else (PackedVector2Array([cave_door]) if sp == "bear" else PackedVector2Array())
	animals.cave_den_path = func(x, z, sp): return walk if sp == "mine" and Vector2(x, z).distance_to(DOOR) <= 1.0 else (cave_walk if sp == "bear" and Vector2(x, z).distance_to(cave_door) <= 1.0 else PackedVector3Array())
	var plain: int = animals.spawn("bear", cave_door.x, cave_door.y)
	players[0] = Vector3(800.0, 10.0, 0.0)
	trade2.named_beasts.mine_guards.tick()
	var cave_guard: Dictionary = animals.animals.get(plain, {})
	check(str(cave_guard.get("named", "")) == "mine_guard:cave:900,0" and int(cave_guard.get("level", 0)) == animals.level_span(cave_door.x, cave_door.y).y + 5, "the bear holding a bear cave's den becomes its guardian (%s)" % str(cave_guard.get("named", "")))
	check(animals.animals.values().filter(func(b): return str(b.get("sp", "")) == "bear" and not b.has("mother") and Vector2(b["pos"].x, b["pos"].z).distance_to(cave_door) < 40.0).size() == 1, "no second grown bear at that den")
	animals.animals.erase(plain)
	trade2.named_beasts.died(1, {"named": "mine_guard:cave:900,0"})
	check(said.has("You killed the bear that guarded this cave."), "its killer is told it guarded the cave")
	players[0] = Vector3(820.0, 10.0, 0.0)
	trade2.named_beasts.mine_guards.tick()
	check(animals.animals.values().filter(func(b): return str(b.get("named", "")) == "mine_guard:cave:900,0").is_empty(), "killed: that cave rests")

	# A bear cave with no bear in it: a new bear is made as its guardian; the first cave's rest does not stop it.
	var door2 := Vector2(1200.0, 0.0)
	var walk2 := PackedVector3Array([Vector3(door2.x, 10.0, door2.y), Vector3(1206.0, 9.5, 0.0), Vector3(1214.0, 9.0, 0.0)])
	animals.cave_den_mouths = func(_x, _z, sp): return PackedVector2Array([door2]) if sp == "bear" else PackedVector2Array()
	animals.cave_den_path = func(x, z, sp): return walk2 if sp == "bear" and Vector2(x, z).distance_to(door2) <= 1.0 else PackedVector3Array()
	players[0] = Vector3(1100.0, 10.0, 0.0)
	trade2.named_beasts.mine_guards.tick()
	check(animals.animals.values().filter(func(b): return str(b.get("named", "")) == "mine_guard:cave:1200,0").size() == 1, "an empty bear cave gets a new guardian")

	print("test_mine_guards: %s" % ("PASS" if failures == 0 else "%d FAILED" % failures))
	quit(0 if failures == 0 else 1)
