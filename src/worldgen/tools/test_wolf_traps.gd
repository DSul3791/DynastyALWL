extends SceneTree

# Wolves and players' traps (audit 22 Dec 2026, /mnt/project-files/audit/animals/FINDINGS.md findings 2 and 5; server_wolves.gd).
# A pack never picks as its prey a deer held in a player's pit (their catch), nor a tame one tied to its bowl. A pack wolf that steps onto a
# pit cover falls in as any walker does (the pack brain asks the traps: _trap_pass); held, it leaves its pack, stays in the hole while the
# main animal loop steps it, and the pack brain never walks it out. A spiked pit kills it, a kill by the trap's owner.
#   godot --headless --path . --script res://src/worldgen/tools/test_wolf_traps.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const AnimalsScript := preload("res://src/stream/server_animals.gd")
const DIR := "user://test_wolf_traps"
const PIT := Vector3(50.0, 10.0, 50.0)
const PIT2 := Vector3(-50.0, 10.0, 50.0)

var passes: int = 0
var failures: int = 0
var player: Vector3 = Vector3(50.0, 10.0, 56.0)
var clock: float = 12.0 * 3600.0
var dead: Array = []


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


# Flat ground at 10 m with a hole 2 m deep and 0.9 m across at PIT and at PIT2.
func ground(x: float, z: float) -> float:
	return 8.0 if Vector2(x - PIT.x, z - PIT.z).length() <= 0.9 or Vector2(x - PIT2.x, z - PIT2.z).length() <= 0.9 else 10.0


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _text): pass
	items.ground_height = func(x, z): return ground(x, z)
	items.ground_now = func(x, z): return ground(x, z)
	items.game_seconds = func(): return clock
	items.rain_now = func(): return 0.0
	items.setup(ItemTableScript.load_default(), DIR)
	items.peer_connected_hello(1, "wolf-key-00000001")
	items.report_position(1, player)
	var traps = items._traps
	var inv = items.inventory_of(1)

	var a = AnimalsScript.new()
	a.ground_height = func(x, z): return ground(x, z)
	a.blocked = func(_x, _z): return false
	a.player_positions = func(): return [player]
	a.hour_now = func(): return 12.0
	a.game_seconds = func(): return clock
	a.died = func(sp, pos, peer): dead.append([sp, pos, peer])
	a.setup()
	a.traits = false

	for sp in a.cfg["species"]:
		a.cfg["species"][sp]["target_per_player"] = 0

	var infos: Callable = func(): return [{"peer": 1, "pos": player, "stance": 0, "hp": 1.0, "meat": false, "meat_cooked": false, "spear": false, "torch": false}]
	a.big_game.player_info = infos
	a.wolves.player_info = infos
	items.animal_hold = func(id, at, c): return a.hold(id, at, c)
	items.animals_near = func(point, radius): return a.list_near(point, radius)
	items.animal_snare = func(id): return a.snare(id)
	a.snare_pass = func(id, sp, from, to): items.animal_passed(id, sp, from, to)
	a.trap_freed = func(trap_id, torn): traps.trap_freed(trap_id, torn)
	a.walk_cover = func(x, z): return traps.cover_top(x, z)
	a.ground_edited = func(x, z): return Vector2(x - PIT.x, z - PIT.z).length() < 3.0 or Vector2(x - PIT2.x, z - PIT2.z).length() < 3.0   # the dug holes: walk_step reads the covers there (as test_pit_trap)
	var bites: Array = []
	a.wolves.hurt_player = func(peer, amount, _lethal, _cause, _from) -> String:
		bites.append([peer, amount])
		return "hurt"

	# A Small pit trap over the hole.
	items._place_structure(1, inv, -1, Vector3(PIT.x, 8.0, PIT.z), 0, items._structure_of_kit("pit_cover"))
	var cover: int = _cover_at(items, PIT, "pit_trap_set")
	check(cover != 0, "a Small pit trap is set over the hole")
	traps.kinds_cfg["pit_trap_set"]["base_chance"] = 0.0

	# Finding 2: a deer held in the pit is not the pack's prey; a free deer as near is.
	var deer: int = a.spawn("deer", PIT.x - 2.0, PIT.z, true)
	traps.on_pass(deer, "deer", Vector3(PIT.x - 2.0, 10.0, PIT.z), Vector3(PIT.x - 0.5, 10.0, PIT.z))
	check(a.animals.has(deer) and a.animals[deer].has("held"), "a deer falls into the pit and is held")
	check(a.wolves._prey_near(PIT + Vector3(10.0, 0.0, 0.0), 80.0) != deer, "a pack does not pick the deer held in a player's pit as its prey")
	var tame: int = a.spawn("deer", PIT.x + 20.0, PIT.z, true)
	a.animals[tame]["hob"] = Vector3(PIT.x + 20.0, 0.0, PIT.z)   # tied to a place (a Food bowl's tame one)
	check(a.wolves._prey_near(PIT + Vector3(20.0, 0.0, 0.0), 80.0) != tame, "nor a tame deer tied to its bowl")
	var free: int = a.spawn("deer", PIT.x + 30.0, PIT.z, true)
	check(a.wolves._prey_near(PIT + Vector3(30.0, 0.0, 0.0), 80.0) == free, "a free deer is still its prey")
	# The pack picked a free deer as prey and it fell into a pit on the way: the pack lets it be (gate review of #2892, item 2).
	var fpid: int = a.wolves.spawn_pack(PIT.x + 40.0, PIT.z + 40.0, true)
	a.wolves.packs[fpid]["phase"] = "feed"
	a.wolves.packs[fpid]["prey"] = deer
	a.wolves.packs[fpid]["timer"] = 60.0

	for wolf_id in a.wolves.packs[fpid]["ids"]:
		a.animals[wolf_id]["pos"] = Vector3(PIT.x + 1.0, 10.0, PIT.z)   # already at it

	var fm: Array = a.wolves._members(a.wolves.packs[fpid])
	a.wolves._feed(a.wolves.packs[fpid], fm, a.wolves._centre(fm), 0.1, infos.call())
	check(a.animals.has(deer) and a.animals[deer].has("held") and int(a.wolves.packs[fpid]["prey"]) == 0, "a pack whose prey is caught in a pit on the way lets it be")

	for wolf_id in a.wolves.packs[fpid]["ids"]:
		a.animals.erase(wolf_id)

	a.wolves.packs.erase(fpid)
	a.animals.erase(deer)
	a.animals.erase(tame)
	a.animals.erase(free)

	# Finding 5: a pack wolf that walks onto a cover falls in, leaves its pack and stays in the hole.
	items._place_structure(1, inv, -1, Vector3(PIT.x, 8.0, PIT.z), 0, items._structure_of_kit("pit_cover"))
	cover = _cover_at(items, PIT, "pit_trap_set")
	check(cover != 0, "a second Small pit trap is set over the hole")
	var pid: int = a.wolves.spawn_pack(PIT.x - 12.0, PIT.z, true)
	check(pid != 0, "a pack is made")
	var wid: int = int(a.wolves.packs[pid]["ids"][0])
	var w: Dictionary = a.animals[wid]
	w["pos"] = Vector3(PIT.x - 1.6, 10.0, PIT.z)
	var n_before: int = (a.wolves.packs[pid]["ids"] as Array).size()

	for n in 20:
		if w.has("held"):
			break

		a.wolves._walk(w, Vector3(PIT.x + 5.0, 10.0, PIT.z), 4.0, 0.1, infos.call())

	check(w.has("held"), "a pack wolf that steps onto the cover falls in and is held")
	check(not w.has("pack") and not (a.wolves.packs.get(pid, {"ids": []})["ids"] as Array).has(wid), "held, it has left its pack")
	check(not a.wolves.packs.has(pid) or (a.wolves.packs[pid]["ids"] as Array).size() == n_before - 1, "the pack goes on without it")
	var off: float = 0.0

	for n in 300:
		a.tick(0.1)

		if a.animals.has(wid):
			off = maxf(off, Vector2(a.animals[wid]["pos"].x - PIT.x, a.animals[wid]["pos"].z - PIT.z).length())

	check(a.animals.has(wid) and off <= 0.31 and float(a.animals[wid]["pos"].y) < 9.0, "the main loop keeps it in the hole (%.2f m off the middle at most)" % off)
	if a.animals.has(wid):
		a.damage(wid, float(a.animals[wid]["hp"]) + 1.0, 1, "spear")

	check(not a.animals.has(wid) and not dead.is_empty() and str(dead[-1][0]) == "wolf", "killed from the rim, it dies in the pit")

	# A lunging wolf that falls into a pit does not bite the player standing beyond it in the same step (gate review of #2892, item 1).
	items._place_structure(1, inv, -1, Vector3(PIT.x, 8.0, PIT.z), 0, items._structure_of_kit("pit_cover"))
	check(_cover_at(items, PIT, "pit_trap_set") != 0, "a third Small pit trap is set over the hole")
	player = PIT + Vector3(1.5, 0.0, 0.0)
	items.report_position(1, player)
	var rpid: int = a.wolves.spawn_pack(PIT.x - 60.0, PIT.z, true)
	var rush: Dictionary = a.wolves.packs[rpid]
	var lunger: int = int(rush["ids"][0])

	for wolf_id in rush["ids"]:
		a.animals[wolf_id]["pos"] = Vector3(PIT.x - 60.0, 10.0, PIT.z + 30.0)   # the rest far round the ring

	a.animals[lunger]["pos"] = Vector3(PIT.x - 1.4, 10.0, PIT.z)
	rush["phase"] = "rush"
	rush["target"] = 1
	rush["ring"] = {}
	rush["ring_dir"] = 1.0
	rush["turn"] = {lunger: {"step": "lunge", "t": 0.0}}
	bites.clear()

	for n in 5:
		var rm: Array = a.wolves._members(rush)

		if rm.is_empty():
			break

		a.wolves._rush(rush, rm, a.wolves._centre(rm), 0.1, infos.call())

	check(a.animals.has(lunger) and a.animals[lunger].has("held"), "the lunging wolf falls into the pit")
	check(bites.is_empty(), "and does not bite from the hole (%d bites)" % bites.size())

	for wolf_id in rush["ids"]:
		a.animals.erase(wolf_id)

	a.animals.erase(lunger)

	# A Spiked pit kills a pack wolf that falls in, a kill by the trap's owner.
	var pit2: Vector3 = PIT2
	player = PIT2 + Vector3(0.0, 0.0, 6.0)
	items.report_position(1, player)
	items._place_structure(1, inv, -1, Vector3(PIT2.x, 8.0, PIT2.z), 0, items._structure_of_kit("pit_spiked"))
	var spiked: int = _cover_at(items, pit2, "pit_spiked_set")
	check(spiked != 0, "a Spiked small pit trap is set")
	traps.kinds_cfg["pit_spiked_set"]["base_chance"] = 0.0
	var pid2: int = a.wolves.spawn_pack(pit2.x - 12.0, pit2.z, true)
	var wid2: int = int(a.wolves.packs[pid2]["ids"][0])
	var w2: Dictionary = a.animals[wid2]
	w2["pos"] = Vector3(pit2.x - 1.6, 10.0, pit2.z)
	var dead_before: int = dead.size()

	for n in 20:
		if not a.animals.has(wid2):
			break

		a.wolves._walk(w2, Vector3(pit2.x + 5.0, 10.0, pit2.z), 4.0, 0.1, infos.call())

	check(not a.animals.has(wid2) and dead.size() == dead_before + 1 and int(dead[-1][2]) == 1, "a Spiked pit kills the wolf, a kill by its owner")
	check(not a.wolves.packs.has(pid2) or not (a.wolves.packs[pid2]["ids"] as Array).has(wid2), "and it is gone from its pack")

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


func _cover_at(items, at: Vector3, kind: String) -> int:
	for id in items._items:
		var it: Dictionary = items._items[id]

		if str(it.get("struct", {}).get("kind", "")) == kind and Vector2(it["pos"].x - at.x, it["pos"].z - at.z).length() < 1.5:
			return int(id)

	return 0
