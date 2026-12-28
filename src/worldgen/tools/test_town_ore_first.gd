extends SceneTree

# Ore first (town_ore_first.gd; coordinator 28 Dec 2026, the hall's copper): with mining.ore_first a miner picks up a loose ore piece near
# his piece first, then takes the nearest ore rock, then any rock. Without it he takes the nearest rock of any kind, as before.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_ore_first.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TownOreFirst := preload("res://src/stream/town_ore_first.gd")

var failures: int = 0


class FakeTown:
	extends RefCounted
	var items
	var cfg: Dictionary = {"mining": {"ore_first": ["copper", "tin"]}}
	var _segs: Dictionary = {}
	var _dirty: bool = false
	var packs_off: int = 0
	var pack_size: int = 20

	func _seg(job: Dictionary) -> Dictionary:
		if not _segs.has(str(job["id"])):
			_segs[str(job["id"])] = {"a": Vector3(job["a"][0], 10.0, job["a"][1]), "b": Vector3(job["b"][0], 10.0, job["b"][1]), "n": 2}

		return _segs[str(job["id"])]

	func _mine_goods(job: Dictionary, got: Dictionary) -> void:
		var pack: Dictionary = job.get("pack", {})
		job["at"] = [got["pos"].x, got["pos"].z]

		for row in got["goods"]:
			pack[str(int(row[0]))] = int(pack.get(str(int(row[0])), 0)) + int(row[1])

		job["pack"] = pack

	func _pack_total(job: Dictionary) -> int:
		var total: int = 0

		for kind in job.get("pack", {}):
			total += int(job["pack"][kind])

		return total

	func _pack_size(_job: Dictionary) -> int:
		return pack_size

	func _pack_off(_t: Dictionary, job: Dictionary) -> void:
		packs_off += 1
		job["pack"] = {}


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _rock(m, pos: Vector3, key: int, ore: String = "") -> int:
	var id: int = m._next_id
	var row: Dictionary = {"radius": 0.5, "total": 3}

	if ore != "":
		row["ore"] = ore

	m._items[id] = {"number": 0, "count": 3, "pos": pos, "left": 1.0e9, "scatter": key, "boulder": row}
	m._next_id += 1
	return id


func _init() -> void:
	var dir: String = "user://test_town_ore_first_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var m = ItemsScript.new()
	m.send_full = func(_p, _b): pass
	m.send_slots = func(_p, _b): pass
	m.send_world_items = func(_p, _a, _r): pass
	m.setup(ItemTableScript.load_default(), dir)
	m.ground_height = func(_x, _z): return 10.0
	m.game_seconds = func(): return 5000.0

	for id in m._items.keys():
		if m._items[id].has("boulder") or m._items[id].has("scatter"):
			m._items.erase(id)

	for cx in range(-3, 3):
		for cz in range(-3, 3):
			m._cells_done[Vector2i(cx, cz)] = true

	# The rock pick: a stone rock nearest, a copper rock further off.
	var seg: Dictionary = {"a": Vector3(0.0, 10.0, 0.0), "b": Vector3(25.0, 10.0, 0.0)}
	var stone: int = _rock(m, Vector3(10.0, 10.0, 2.0), 990301)
	var copper: int = _rock(m, Vector3(12.0, 10.0, 20.0), 990302, "copper")
	check(int(m.crew_mine_find(seg, 30.0, "bronze_pickaxe").get("id", -1)) == stone, "no ore_first: the nearest rock (stone) is taken, as before")
	var first: Dictionary = seg.duplicate()
	first["ore_first"] = ["copper", "tin"]
	check(int(m.crew_mine_find(first, 30.0, "bronze_pickaxe").get("id", -1)) == copper, "ore_first: the copper rock is taken before the nearer stone")
	m._items[copper]["count"] = 0
	check(int(m.crew_mine_find(first, 30.0, "bronze_pickaxe").get("id", -1)) == stone, "ore_first, no ore rock left: the stone rock is taken")
	m._items[copper]["count"] = 3
	m._items[copper]["pos"] = Vector3(12.0, 10.0, 45.0)
	check(int(m.crew_mine_find(first, 30.0, "bronze_pickaxe").get("id", -1)) == stone, "ore_first: an ore rock out of reach is not taken")

	# The loose piece: picked up first, into the pack.
	var town := FakeTown.new()
	town.items = m
	var t: Dictionary = {"id": "of"}
	var job: Dictionary = {"id": "of_bankmine1", "kind": "mine", "a": [0.0, 0.0], "b": [25.0, 0.0], "n": 2, "pack": {}, "empty": 2}
	check(str(TownOreFirst.seg(town, job).get("ore_first", [])) == str(["copper", "tin"]), "seg carries mining.ore_first")
	check(not TownOreFirst.loose_step(town, t, job, 30.0), "no loose ore piece near: the step goes on to the rocks")
	var number: int = m.table.number_of("copper_ore")
	var loose: int = m._next_id
	m._items[loose] = {"number": number, "count": 1, "pos": Vector3(15.0, 10.0, 6.0), "left": 1.0e9, "scatter": 990401}
	m._next_id += 1
	check(TownOreFirst.loose_step(town, t, job, 30.0), "a loose copper piece near: the step is used")
	check(job.has("loose") and int(job["loose"]["id"]) == loose and str(job["at"]) == str([15.0, 6.0]), "he walks to the piece (job.at)")
	check(TownOreFirst.loose_step(town, t, job, 30.0), "at the piece: the step is used")
	check(not job.has("loose") and int(job["pack"].get(str(number), 0)) == 1, "the piece is in his pack")
	check(not m._items.has(loose) or int(m._items[loose]["count"]) <= 0, "the piece is gone from the ground")
	check(int(job["empty"]) == 0 and town._dirty, "the find counts as progress")
	check(not TownOreFirst.loose_step(town, t, job, 30.0), "none left: the step goes on to the rocks")
	var wet: int = m._next_id
	m._items[wet] = {"number": number, "count": 1, "pos": Vector3(18.0, 10.0, -3.0), "left": 1.0e9, "scatter": 990405}
	m._next_id += 1
	m.water_depth_at = func(p: Vector3): return 1.2 if p.z < -2.0 else 0.0
	check(TownOreFirst.loose_step(town, t, job, 30.0) and not job.has("loose") and (job.get("loose_skip", []) as Array).has(wet), "a piece under 1.2 m of water is passed over (review #3143)")
	check(not TownOreFirst.loose_step(town, t, job, 30.0), "then none left: the step goes on to the rocks")
	m.water_depth_at = Callable()

	# A full pack goes to the yard.
	town.pack_size = 2
	job["pack"] = {str(number): 1}
	m._items[m._next_id] = {"number": m.table.number_of("tin_ore"), "count": 1, "pos": Vector3(5.0, 10.0, -4.0), "left": 1.0e9, "scatter": 990402}
	m._next_id += 1
	TownOreFirst.loose_step(town, t, job, 30.0)
	TownOreFirst.loose_step(town, t, job, 30.0)
	check(town.packs_off == 1, "a tin piece fills the pack: it goes to the yard")

	# Switched off: no loose step.
	town.cfg = {"mining": {}}
	var job2: Dictionary = {"id": "of_bankmine2", "kind": "mine", "a": [0.0, 0.0], "b": [25.0, 0.0], "n": 2, "pack": {}}
	m._items[m._next_id] = {"number": number, "count": 1, "pos": Vector3(5.0, 10.0, 4.0), "left": 1.0e9, "scatter": 990403}
	m._next_id += 1
	check(not TownOreFirst.loose_step(town, t, job2, 30.0) and not TownOreFirst.seg(town, job2).has("ore_first"), "no mining.ore_first: nothing changes")
	print("test_town_ore_first: %d failures" % failures)
	quit(1 if failures > 0 else 0)
