extends SceneTree

# Kept cell sums in the full world sync (SYNC_CELLS_PLAN.md, 1 Jan 2027). Two servers get the same town and the same changes each second:
# A keeps cell sums (cell_sum_cache, the default), B sums every cell every sync (the old way). Each player's copy (what send_world_items
# gave them) is compared between the two:
#   1. with the turns off (sum_turns huge), puts, takes (still records too), moves, count changes, and a fire and a fixture lit and put
#      out (Dave's late flames, 1 Jan 2027: at every distance): A equals B after
#      every sync (the id lists and the _rest marks alone keep it right);
#   2. with the turns on, a change that moves nothing (a struct label): the ids each player holds are the same every sync, and after
#      SUM_TURNS quiet syncs every row is the same;
#   3. a change, a player coming into range, the change put back: after SUM_TURNS quiet syncs the new player's copy equals B's (a kept sum
#      is never stored for a player beside fresh rows);
#   4. a still world with one player: A sums at most 0.6 of the cells B sums.
#   godot --headless --path . --script res://src/worldgen/tools/test_sync_cell_marks.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")

var passes: int = 0
var failures: int = 0
var copies: Dictionary = {}   # "A" or "B" -> {peer: {id: row}}


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func make(dir: String, side: String):
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	copies[side] = {}
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 10.0
	items.send_world_items = func(p, added, removed):
		var side_copies: Dictionary = copies[side]
		var copy: Dictionary = side_copies.get(p, {})
		side_copies[p] = copy

		for id in removed:
			copy.erase(id)

		for row in added:
			copy[int(row[0])] = row
	items.setup(ItemTableScript.load_default(), dir)
	items._dir = ""   # nothing is saved
	return items


# The same town in both: loose stones, still rocks (scatter) and plain structures over 200 m.
func build(items, plain_kind: String, struct_number: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1012029
	var stone: int = items.table.number_of("stone")

	for i in 6000:
		var p := Vector3(1000.0 + rng.randf() * 200.0, 10.0, 1000.0 + rng.randf() * 200.0)

		if i % 5 == 0:
			items._items[items._next_id] = {"number": stone, "count": 3, "pos": p, "left": 1.0e9, "scatter": "stones"}
		elif i % 5 == 1:
			items._items[items._next_id] = {"number": struct_number, "count": 1, "pos": p, "left": 1.0e9, "struct": {"kind": plain_kind, "yaw": 0.0}}
		else:
			items._items[items._next_id] = {"number": stone, "count": 1 + i % 4, "pos": p, "left": 1.0e9}

		items._next_id += 1

	# A fire and a plain fixture in the town's far corner: lit and put out in part 1, with no mark by the caller.
	items._items[items._next_id] = {"number": items.table.number_of("campfire_kit"), "count": 1, "pos": Vector3(1195.0, 10.0, 1195.0), "left": 1.0e9, "struct": {"kind": "path_patch", "yaw": 0.0}, "fire": {"state": 8}}
	items._next_id += 1
	items._items[items._next_id] = {"number": struct_number, "count": 1, "pos": Vector3(1193.0, 10.0, 1195.0), "left": 1.0e9, "struct": {"kind": plain_kind, "yaw": 0.0}}
	items._next_id += 1


func join(a, b, peer: int, at: Vector3) -> void:
	for pair in [[a, "A"], [b, "B"]]:
		pair[0]._known[peer] = {}
		pair[0]._peer_pos[peer] = at
		copies[pair[1]][peer] = {}


# The cell's turn `ahead` syncs from now (server_items _cell_row).
func turn(items, fc: Vector2i, ahead: int) -> bool:
	return posmod(fc.x * 7 + fc.y * 3 + items._sum_sync_no + ahead, items.sum_turns) == 0


func sync(a, b) -> void:
	a._sync_world_items()
	b._sync_world_items()


# Same ids for every player; with `rows`, the same rows too. Prints the first difference.
func same(rows: bool, what: String) -> bool:
	for peer in copies["B"]:
		var ca: Dictionary = copies["A"].get(peer, {})
		var cb: Dictionary = copies["B"][peer]

		if ca.size() != cb.size():
			print("  %s: player %d holds %d records on A, %d on B" % [what, peer, ca.size(), cb.size()])
			return false

		for id in cb:
			if not ca.has(id):
				print("  %s: player %d lacks record %d on A" % [what, peer, id])
				return false

			if rows and ca[id] != cb[id]:
				print("  %s: player %d has another row for record %d on A" % [what, peer, id])
				return false

	return true


func _init() -> void:
	var a = make("user://test_sync_cell_marks_a", "A")
	var b = make("user://test_sync_cell_marks_b", "B")
	b.cell_sum_cache = false
	var plain_kind: String = ""

	for kind in a._structures:
		if a._sync_plain_kind(str(kind)):
			plain_kind = str(kind)
			break

	check(plain_kind != "", "a plain structure kind is found")
	var struct_number: int = a.table.number_of(str((a._structures.get(plain_kind, {}) as Dictionary).get("item", plain_kind)))
	build(a, plain_kind, struct_number)
	build(b, plain_kind, struct_number)
	join(a, b, 10, Vector3(1100.0, 11.7, 1100.0))   # in the town
	join(a, b, 11, Vector3(1170.0, 11.7, 1100.0))   # 70 m off
	join(a, b, 14, Vector3(1150.0, 11.7, 1150.0))   # stands still: the fire's cell is wholly in its reach and 42 m from it at the nearest
	sync(a, b)
	check(same(true, "first sync"), "the first sync sends the same rows on both")

	# 1. Turns off: only the id lists and the _rest marks keep A right.
	a.sum_turns = 1000000
	var flames: Array = [b._next_id - 2, b._next_id - 1]   # the fire and the fixture, last in build()
	check(b._items[flames[0]].has("fire") and b._items[flames[1]]["struct"]["kind"] == plain_kind, "the fire and the fixture are found")
	var rng := RandomNumberGenerator.new()
	rng.seed = 1012030
	var stone: int = a.table.number_of("stone")
	var ok1: bool = true

	for step in 40:
		var ids: Array = b._items.keys()

		for _k in 30:
			var id: int = int(ids[rng.randi() % ids.size()])
			var roll: float = rng.randf()
			var drop := Vector3(1000.0 + rng.randf() * 200.0, 10.0, 1000.0 + rng.randf() * 200.0)
			var nudge := Vector3(rng.randf_range(-6.0, 6.0), 0.0, rng.randf_range(-6.0, 6.0))

			for s in [a, b]:
				if not s._items.has(id) or flames.has(id):
					continue

				var it: Dictionary = s._items[id]

				if roll < 0.3 and not it.has("scatter"):
					it["count"] = int(it["count"]) % 4 + 1   # a take or a drop on a heap, no mark by the caller
				elif roll < 0.5 and not it.has("scatter"):
					it["pos"] = it["pos"] + nudge   # a cart pulled, a log rolled, no mark by the caller
				elif roll < 0.5:
					it["pos"] = it["pos"] + nudge + Vector3(0.0, -0.5, 0.0)   # a height change: a still record's sum reads y, not x and z
					s._refile(id)   # a still record is moved as the server moves one
				elif roll < 0.8:
					s._items.erase(id)   # taken, still records too
				else:
					s._items[s._next_id] = {"number": stone, "count": 1, "pos": drop, "left": 1.0e9}
					s._next_id += 1

		for s in [a, b]:   # lit or put out with no mark, 64 m from player 14; on different steps, so each half of the mark is tested alone
			if step % 6 == 0:
				s._items[flames[0]]["fire"]["state"] = 1 if int(s._items[flames[0]]["fire"]["state"]) == 8 else 8
			elif step % 6 == 3:
				s._items[flames[1]]["struct"]["lit"] = not bool(s._items[flames[1]]["struct"].get("lit", false))

		for peer in [10, 11]:
			var walk := Vector3(rng.randf_range(-8.0, 8.0), 0.0, rng.randf_range(-8.0, 8.0))
			a._peer_pos[peer] += walk
			b._peer_pos[peer] += walk

		sync(a, b)

		if not same(true, "turns off, step %d" % step):
			ok1 = false
			break

	check(ok1, "turns off: puts, takes, moves and counts give the same rows on A and B after every sync")

	# 2. Turns on: a change that moves nothing.
	a.sum_turns = ItemsScript.SUM_TURNS
	var structs: Array = []

	for id in b._items:
		if b._items[id].has("struct"):
			structs.append(id)

	var ids_ok: bool = true

	for step in 10:
		for _k in 20:
			var id: int = int(structs[rng.randi() % structs.size()])

			if not b._items.has(id):
				continue

			var label: String = "Shed %d" % rng.randi_range(1, 99)
			a._items[id]["struct"]["label"] = label
			b._items[id]["struct"]["label"] = label

		sync(a, b)

		if not same(false, "label step %d" % step):
			ids_ok = false

	check(ids_ok, "an unmarked change never changes which records a player holds")

	for _k in ItemsScript.SUM_TURNS + 1:
		sync(a, b)

	check(same(true, "after the turns"), "SUM_TURNS quiet syncs later every row is the same on A and B")

	# 3. A kept row, an unmarked change, a player coming into range, the change put back. Without the fresh-sum rule the newcomer stores
	# the stale kept sum beside the changed rows and, once the change is put back, skips the cell for good.
	var far_id: int = -1

	for id in structs:
		var at: Vector3 = b._items[id]["pos"] if b._items.has(id) else Vector3.ZERO

		if at.x >= 1000.0 and at.x < 1020.0 and at.z >= 1000.0 and at.z < 1020.0:
			far_id = id
			break

	check(far_id >= 0, "a structure in the town's corner cell is found")

	if far_id >= 0:
		var p: Vector3 = b._items[far_id]["pos"]
		var fc := Vector2i(int(floor(p.x / ItemsScript.FINE_M)), int(floor(p.z / ItemsScript.FINE_M)))
		var spot := Vector3(1060.0, 11.7, 1060.0)   # the corner cell is inside this spot's reach and farther than NEAR_FULL_M
		join(a, b, 13, spot)
		sync(a, b)   # player 13 sums the corner cell: its row is kept

		while turn(a, fc, 1) or turn(a, fc, 2):
			sync(a, b)   # the change's sync and the join's sync are not the cell's turn

		check(a._cell_sums.has(fc), "the corner cell's row is kept")
		var kept_at: int = int(a._cell_sums[fc][5]) if a._cell_sums.has(fc) else -1
		var was: Variant = b._items[far_id]["struct"].get("label")

		for s in [a, b]:
			s._items[far_id]["struct"]["label"] = "Changed"

		sync(a, b)
		check(a._cell_sums.has(fc) and int(a._cell_sums[fc][5]) == kept_at, "the change's sync used the kept row (the case under test)")
		join(a, b, 12, spot)
		sync(a, b)

		for s in [a, b]:
			if was == null:
				s._items[far_id]["struct"].erase("label")
			else:
				s._items[far_id]["struct"]["label"] = was

		for _k in ItemsScript.SUM_TURNS + 1:
			sync(a, b)

		check(same(true, "changed, joined, put back"), "a player who came into range during a change holds B's rows after the turns")

	# 4. A still world, one player (the live server's case): the cost.
	for peer in [11, 12, 13, 14]:
		for pair in [[a, "A"], [b, "B"]]:
			pair[0]._known.erase(peer)
			pair[0]._peer_pos.erase(peer)
			copies[pair[1]].erase(peer)

	sync(a, b)
	a.cell_sums_made = 0
	b.cell_sums_made = 0

	for _k in 16:
		sync(a, b)

	check(same(true, "still world"), "a still world: the same rows on A and B")
	print("cell sums over 16 still syncs: %d kept-sum server vs %d full" % [a.cell_sums_made, b.cell_sums_made])
	check(float(a.cell_sums_made) <= 0.6 * float(b.cell_sums_made), "A sums at most 0.6 of the cells B sums (%d vs %d)" % [a.cell_sums_made, b.cell_sums_made])
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
