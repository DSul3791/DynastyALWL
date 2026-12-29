extends SceneTree

# Rock sizes across the world (Dave 25 Dec 2026, /mnt/project-files/design/ROCKS_PLAN.md; boulders.json rock_sizes, rock_fields river_sizes and
# satellite_share, distribution wind_*): one rock object of many sizes, 0.5 m across up to 4 m by how bared the spot is (the journey to the mountains,
# a river, the storm wind); small ones common everywhere; a big rock drawn taller (a 3 m rock about 1.8 m high); a worked rock keeps its size and its
# share of stones when the rules change; the storm wind's field faces a windward coast and not a lee one.
#   godot --headless --path . --script res://src/worldgen/tools/test_rock_sizes.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const BoulderWear := preload("res://src/shared/boulder_wear.gd")
const RockSkirt := preload("res://src/shared/rock_skirt.gd")
const ResourceContextScript := preload("res://src/stream/resource_context.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


# A landscape of one journey everywhere, a river or not, a wind, and no sea: enough for _lay_out_boulders and its helpers.
class FakeLand extends RefCounted:
	var j: float = 0.0
	var w: float = 0.0
	var river: bool = false
	var sea: bool = false

	func journey_at(_x: float, _z: float) -> float:
		return j

	func wind_at(_x: float, _z: float) -> float:
		return w

	func river_near(_x: float, _z: float) -> bool:
		return river

	func water_near_class(_x: float, _z: float, _cls: int) -> bool:
		return sea


func _init() -> void:
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/boulders.json"))
	var sizes: Dictionary = cfg["rock_sizes"]

	# The size curve on its own.
	var shore_most: float = 2.0 * ItemsScript._plain_rock_radius(0.0, 1.0, sizes)
	var mtn_most: float = 2.0 * ItemsScript._plain_rock_radius(1.0, 1.0, sizes)
	var least: float = 2.0 * ItemsScript._plain_rock_radius(1.0, 0.0, sizes)
	var mtn_mid: float = 2.0 * ItemsScript._plain_rock_radius(1.0, 0.5, sizes)
	check(absf(least - 0.5) < 0.001 and absf(2.0 * ItemsScript._plain_rock_radius(0.0, 0.0, sizes) - 0.5) < 0.001, "the smallest rock is 0.5 m across at the shore and under the mountains (Dave: \"down to half a meter\") (%.2f)" % least)
	check(absf(shore_most - 1.2) < 0.001 and absf(mtn_most - 4.0) < 0.001, "the biggest is 1.2 m across at the shore and 4 m under the mountains (%.2f, %.2f)" % [shore_most, mtn_most])
	check(mtn_mid < 1.4, "small rocks stay common under the mountains: half the draws are under %.2f m across" % mtn_mid)

	# Drawn taller as it grows (BoulderWear.tall_of): a 0.5 m rock as before, a 2 m one and up 0.6 x its width over the ground.
	check(is_equal_approx(BoulderWear.tall_of(0.25), 1.0) and is_equal_approx(BoulderWear.tall_of(1.5), BoulderWear.TALL_MOST) and BoulderWear.tall_of(0.6) > 1.0 and BoulderWear.tall_of(0.6) < BoulderWear.TALL_MOST, "the height scale rises from 1 at 0.5 m across to %.1f at 2 m and over" % BoulderWear.TALL_MOST)
	check(is_equal_approx(BoulderWear.tall_of(0.3, 1.4), 1.4) and is_equal_approx(BoulderWear.tall_of(1.5, 1.4), BoulderWear.TALL_MOST), "a mesh drawn taller anyway (the rocky ground's 1.4) keeps its own height until the size rule passes it")
	var shown_3m: float = ItemsScript.BOULDER_TOP_SHARE * BoulderWear.tall_of(1.5) * 1.5
	check(shown_3m > 1.75 and shown_3m < 1.85, "a 3 m rock stands about 1.8 m over its spot, taller than a person (%.2f m)" % shown_3m)

	var dir: String = "user://test_rock_sizes"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 11.5   # flat ground: before 25 Dec 2026 it held no plain rock at all
	items.respawn_point = Vector3(5000.0, 20.0, 5000.0)
	items.setup(ItemTableScript.load_default(), dir)
	var stones_1m: int = items._boulder_stones(1.0)
	check(stones_1m > 1400 and stones_1m < 1560, "a rock's stones follow its drawn volume: a 2 m rock about 1,480 (%d)" % stones_1m)

	# Plain rocks on flat ground by exposure: some at the shore, more and bigger under the mountains.
	var land: FakeLand = FakeLand.new()
	items.resource_context = land
	var lay: Callable = func(journey: float) -> Array:   # [count, biggest across, smallest across] over 400 cells
		land.j = journey
		var n: int = 0
		var big: float = 0.0
		var small: float = 99.0

		for c in range(400):
			var first: int = items._next_id
			items._lay_out_boulders(Vector2i(100 + c % 20, 100 + int(c / 20.0)), 32.0)

			for id in range(first, items._next_id):
				if items._items.has(id) and items._items[id].has("boulder"):
					n += 1
					big = maxf(big, 2.0 * float(items._items[id]["boulder"]["radius"]))
					small = minf(small, 2.0 * float(items._items[id]["boulder"]["radius"]))
					items._items.erase(id)

		return [n, big, small]
	var shore: Array = lay.call(0.0)
	var mountains: Array = lay.call(1.0)
	print("flat ground, 400 cells: shore %d rocks (%.2f..%.2f m), mountains %d (%.2f..%.2f m)" % [shore[0], shore[2], shore[1], mountains[0], mountains[2], mountains[1]])
	check(int(shore[0]) > 20 and float(shore[1]) <= 1.2001, "flat ground by the shore holds a few small rocks (%d, at most %.2f m)" % [shore[0], shore[1]])
	check(int(mountains[0]) > int(shore[0]) * 2 and float(mountains[1]) > 3.0 and float(mountains[2]) < 0.8, "under the mountains: more rocks, big ones and small ones (%d, %.2f..%.2f m)" % [mountains[0], mountains[2], mountains[1]])

	# A worked rock keeps where and how big it was, and its share of stones, whatever the rules say now (ROCKS_PLAN.md 3.3).
	land.j = 0.0
	var probe: int = items._next_id
	items._lay_out_boulders(Vector2i(7, 9), 32.0)
	var worked_id: int = -1

	for id in range(probe, items._next_id):
		if items._items.has(id) and items._items[id].has("boulder"):
			worked_id = id
			break

	if worked_id < 0:
		land.j = 1.0
		probe = items._next_id
		items._lay_out_boulders(Vector2i(7, 9), 32.0)

		for id in range(probe, items._next_id):
			if items._items.has(id) and items._items[id].has("boulder"):
				worked_id = id
				break

	check(worked_id >= 0, "a rock to work")

	if worked_id >= 0:
		var key: int = int(items._items[worked_id]["scatter"])
		var r0: float = float(items._items[worked_id]["boulder"]["radius"])
		var total0: int = int(items._items[worked_id]["boulder"]["total"])
		items._boulder_left[key] = int(total0 / 2.0)
		items._rock_sizes[key] = [r0, total0]
		items._items.erase(worked_id)
		var j_was: float = land.j
		land.j = 1.0 - j_was   # the rules move its spot's size range
		items._lay_out_boulders(Vector2i(7, 9), 32.0)
		var again: Dictionary = {}

		for id in items._items:
			if items._items[id].get("scatter", -1) == key:
				again = items._items[id]

		check(not again.is_empty() and is_equal_approx(float(again["boulder"]["radius"]), r0) and int(again["count"]) == int(total0 / 2.0), "laid again under other rules, the worked rock keeps its size and stones left (%s)" % str([again.get("count"), int(total0 / 2.0)]))
		land.j = j_was

	# Its total changed (a shape rule): it keeps its share, not its count.
	var row: Dictionary = {"radius": 1.0, "total": 2000}
	items._boulder_left[424242] = 500
	items._rock_sizes[424242] = [1.0, 1000]
	check(items._boulder_left_of(424242, row) == 1000, "half of an old 1,000 is half of the new 2,000 (%d)" % items._boulder_left_of(424242, row))
	items._rock_sizes.erase(434343)
	items._boulder_left[434343] = 500
	items._rock_legacy[434343] = true   # worked in a save from before rock_sizes: its total was the flat shape's
	check(is_equal_approx(items._rock_radius(434343, 2.0, 0.7), 0.7) and is_equal_approx(items._rock_radius(999999, 2.0, 0.7), 2.0), "an older save's worked rock keeps the old size rule; an unworked one takes the new")
	var legacy_total: int = int(round(1700.0 / BoulderWear.tall_of(1.0)))
	var legacy_left: int = items._boulder_left_of(434343, {"radius": 1.0, "total": 1700})
	check(legacy_left == int(round(500.0 * 1700.0 / float(legacy_total))), "a worked rock of an older save keeps its share of the old flat shape's total (%d of 1,700)" % legacy_left)
	check(not items._rock_legacy.has(434343) and items._rock_sizes.has(434343), "once laid, it is recorded in rock_sizes and no longer legacy")

	# The legacy mark lasts until each rock is laid: save, load, save, load keeps an unvisited one legacy.
	var fresh = ItemsScript.new()
	fresh._load_boulders_left({"boulders": {"515151": 40}})
	check(fresh._rock_legacy.has(515151), "a save from before rock_sizes marks its worked rocks legacy")
	var twice = ItemsScript.new()
	twice._load_boulders_left({"boulders": {"515151": 40}, "rock_sizes": fresh._rock_sizes_saved(), "rock_legacy": fresh._rock_legacy.keys().map(func(k): return str(k))})
	check(twice._rock_legacy.has(515151), "an unvisited legacy rock stays legacy over a second save and load")

	# A foot-band core refused (a build or rock near): only its worked foot boulders are laid, where they were (ROCKS_PLAN.md 3.3).
	var core_key: int = ItemsScript.FIELD_KEY | ItemsScript.BOULDER_KEY | 7
	var foot_plan: Dictionary = {"radius": 2.0, "skirt": [0.0, 0.0, 0.0, 1], "sv": RockSkirt.variant_for_key(core_key)}
	var foot_v: int = RockSkirt.variant_of(foot_plan)
	var biggest: int = 0

	for n in (RockSkirt.layout(foot_v)["chunks"] as Array).size():
		if RockSkirt.chunk_radius(foot_v, 2.0, n) > RockSkirt.chunk_radius(foot_v, 2.0, biggest):
			biggest = n

	var worked_ckey: int = core_key | ((biggest + 1) << ItemsScript.FOOT_ROCK_SHIFT)   # its biggest foot boulder, worked
	items._boulder_left[worked_ckey] = 3
	var before: int = items._items.size()
	items._lay_foot_boulders(core_key, Vector3(240.0, 11.5, 300.0), 2.0, func(_x, _z): return 11.5, Callable(), {}, [], [], items._cell_reads(Vector2i(7, 9), 32.0), true)
	var foot_keys: Array = []

	for id in items._items:
		if (int(items._items[id].get("scatter", 0)) & ~((1 << ItemsScript.FOOT_ROCK_SHIFT) - 1)) != 0 and (int(items._items[id].get("scatter", 0)) & ((1 << ItemsScript.FOOT_ROCK_SHIFT) - 1)) == core_key:
			foot_keys.append(int(items._items[id]["scatter"]))

	check(items._items.size() - before == 1 and foot_keys == [worked_ckey], "a refused core lays only its worked foot boulder (%s)" % str(foot_keys))
	items._boulder_left.erase(worked_ckey)

	# A rock with only its talus worked: an older save marks it legacy; working a chunk records its size.
	var talus = ItemsScript.new()
	talus._load_boulders_left({"skirts": {"616161": {}}})
	check(talus._rock_legacy.has(616161), "an older save's talus-only worked rock is marked legacy")
	talus._chunk_worked({"scatter": 626262, "boulder": {"radius": 1.5, "total": 3000, "skirt": [0.0, 0.0, 0.0], "sv": 0}}, 0, 4, 10)
	check(talus._rock_sizes.has(626262) and is_equal_approx(float(talus._rock_sizes[626262][0]), 1.5), "working a talus chunk records its rock's size")

	# A new rock keeps off tree trunks (laptop 26 Dec 2026: trunks grew through boulders).
	items.tree_roots_near = func(_p, _r): return [Vector3(10.0, 5.0, 10.0)]
	var trunks: Array = items._trunks_near(Vector3.ZERO, 50.0)
	check(not items._rock_field_clear(10.6, 10.0, 0.5, 4.0, [], trunks) and items._rock_field_clear(11.2, 10.0, 0.5, 4.0, [], trunks), "a new rock is not laid over a trunk, and is laid just past one")
	# And the layout uses it: trees on the spots of a cell's rocks; laid again, no new rock lies over a trunk.
	land.j = 1.0
	var tree_spots: Array = []
	var tree_cell: Vector2i = Vector2i(8, 9)

	for c in range(400):   # the first cell (seeded) that lays 2 or more rocks
		tree_cell = Vector2i(200 + c, 9)
		var tree_probe: int = items._next_id
		items._lay_out_boulders(tree_cell, 32.0)
		tree_spots.clear()

		for id in range(tree_probe, items._next_id):
			if items._items.has(id) and items._items[id].has("boulder"):
				tree_spots.append(items._items[id]["pos"])
				items._items.erase(id)

		if tree_spots.size() >= 2:
			break

	check(tree_spots.size() >= 2, "a mountain cell lays rocks to put trees on (%d)" % tree_spots.size())
	items.tree_roots_near = func(_p, _r): return tree_spots
	var relaid_from: int = items._next_id
	items._lay_out_boulders(tree_cell, 32.0)
	var over_trunk: int = 0

	for id in range(relaid_from, items._next_id):
		if items._items.has(id) and items._items[id].has("boulder"):
			var at: Vector3 = items._items[id]["pos"]

			for trunk_at in tree_spots:
				if Vector2(at.x - (trunk_at as Vector3).x, at.z - (trunk_at as Vector3).z).length() < float(items._items[id]["boulder"]["radius"]) + items.TREE_KEEP_M:
					over_trunk += 1

	check(over_trunk == 0, "laid again with trees there, no rock lies over a trunk (%d)" % over_trunk)
	items.tree_roots_near = Callable()

	# A new rock keeps clear of what is built; a worked one stays.
	items.resource_context = null

	# The storm wind's field on a small grid: sea to the west (where the 288 degree wind comes from), land rising to a ridge, a lee valley behind it.
	var rc = ResourceContextScript.new()
	rc.nx = 12
	rc.nz = 3
	rc.cell_m = 64.0
	rc._cfg = cfg["distribution"]
	rc.height = PackedFloat32Array()
	rc.water = PackedByteArray()
	var profile: Array = [-100.0, -100.0, -100.0, 2.0, 10.0, 40.0, 80.0, 120.0, 60.0, 50.0, 50.0, 50.0]   # west to east

	for j in range(rc.nz):
		for i in range(rc.nx):
			rc.height.append(float(profile[i]))
			rc.water.append(ResourceContextScript.SEA if float(profile[i]) < 0.0 else 0)

	rc._wind()
	var coast: float = float(rc.wind[1 * rc.nx + 3])
	var windward: float = float(rc.wind[1 * rc.nx + 7])
	var lee: float = float(rc.wind[2 * rc.nx + 11])   # the far row: steps toward the west stay on the grid behind the ridge
	check(coast > 0.6 and windward > 0.6, "the west coast and the slope facing the westerly read windward (%.2f, %.2f)" % [coast, windward])
	check(lee < 0.3, "the valley behind the ridge reads lee (%.2f)" % lee)

	print("rock_sizes: %s" % ("PASS" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures > 0 else 0)
