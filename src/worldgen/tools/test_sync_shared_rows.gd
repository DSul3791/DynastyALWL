extends SceneTree

# The full world sync builds a record's row once a sync and gives that same row to every player it goes to, when the row is the same for
# every player (no building site's list, no bellows: those keep their own rows, as before). Lane A soak 1 Dec 2026: 64 players around one
# spot rebuilt each changed record's row once per player. Here three players stand together and a fourth comes later: every row each
# one gets equals the row built for that player alone, the players near the same record share one row, and after counts, a move and a
# new record the rows still agree.
#   godot --headless --path . --script res://src/worldgen/tools/test_sync_shared_rows.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")

var failures: int = 0
var got: Dictionary = {}   # peer -> {id: the row last sent}


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func join(items, peer: int, at: Vector3) -> void:
	items._known[peer] = {}
	items._peer_pos[peer] = at
	got[peer] = {}


func add(items, rec: Dictionary) -> int:
	var id: int = items._next_id
	items._items[id] = rec
	items._next_id += 1
	return id


# Every row sent this sync equals the row built for that player alone, and a building site's row is never shared; returns how many rows were shared.
func agrees(items, sent: Dictionary, what: String) -> int:
	var shared: int = 0
	var first: Dictionary = {}   # id -> the first row sent for it this sync

	for peer in sent:
		for id in sent[peer]:
			var row: Array = sent[peer][id]
			var it: Dictionary = items._items[id]

			if it.has("struct") and it["struct"].has("site"):   # a building site's list is each player's own: never shared
				check(not first.has(id) or not is_same(first[id], row), "%s: player %d's building site row %d is their own, not shared" % [what, peer, id])
				first[id] = row
				continue

			var alone: Array = items._sync_row(peer, int(id), it, items._sync_record(int(id), it), [])
			check(row == alone, "%s: player %d's row for record %d is the row built for them alone" % [what, peer, id])

			if first.has(id) and is_same(first[id], row):
				shared += 1

			first[id] = row

	return shared


func _initialize() -> void:
	var dir: String = "user://test_sync_shared_rows"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	var sent: Dictionary = {}   # peer -> {id: row}, this sync
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(p, added, _removed):
		if not sent.has(p):
			sent[p] = {}

		for row in added:
			sent[p][int(row[0])] = row
	items.setup(ItemTableScript.load_default(), dir)
	var stone: int = items.table.number_of("stone")
	var stones: Array = []

	for i in 12:
		stones.append(add(items, {"number": stone, "count": 1 + i % 4, "pos": Vector3(float(i) * 3.0, 10.0, 5.0), "left": 1.0e9}))

	add(items, {"number": 0, "count": 4, "pos": Vector3(8.0, 10.0, -6.0), "left": 1.0e9, "scatter": "rock", "boulder": {"r": 0.8}})
	var chest: int = add(items, {"number": items.table.number_of(str(items._structures["chest"].get("item", "chest"))), "count": 1, "pos": Vector3(4.0, 10.0, 4.0), "left": 1.0e9, "struct": {"kind": "chest", "yaw": 0.0, "uid": 0}})
	items._items[chest]["struct"]["uid"] = chest
	add(items, {"number": 1, "count": 1, "pos": Vector3(-6.0, 10.0, 0.0), "left": 1.0e9, "struct": {"kind": "path_patch", "yaw": 0.0, "road": true}})
	add(items, {"number": items.table.number_of("foundation_section_kit"), "count": 1, "pos": Vector3(10.0, 10.0, 10.0), "left": 1.0e9, "struct": {"kind": "foundation_section", "yaw": 0.0, "uid": 0, "site": {"have": {}}}})

	for peer in [1, 2, 3]:
		join(items, peer, Vector3(2.0, 11.7, 2.0))

	items._sync_world_items()
	check(sent.size() == 3 and (sent[1] as Dictionary).size() == stones.size() + 4, "each of three players gets every record near them (%d)" % ((sent[1] as Dictionary).size() if sent.has(1) else 0))
	check(agrees(items, sent, "first sync") > 0, "players near the same record share one row")

	# Counts change, the chest moves, a stone is dropped, and a fourth player arrives beside them.
	sent.clear()
	items._items[stones[0]]["count"] = 9
	items._items[stones[5]]["count"] = 1
	items._items[chest]["pos"] = Vector3(6.0, 10.0, 6.0)
	items._refile(chest)
	stones.append(add(items, {"number": stone, "count": 2, "pos": Vector3(1.0, 10.0, 1.0), "left": 1.0e9}))
	join(items, 4, Vector3(3.0, 11.7, 3.0))
	items._sync_world_items()
	check(sent.has(1) and (sent[1] as Dictionary).size() == 4, "the three get only the four changed records (%d)" % ((sent[1] as Dictionary).size() if sent.has(1) else 0))
	check(sent.has(4) and (sent[4] as Dictionary).size() == stones.size() + 4, "the newcomer gets every record near them")
	check(agrees(items, sent, "after changes") > 0, "the changed records' rows are shared, and the newcomer's equal theirs")

	if failures == 0:
		print("test_sync_shared_rows: PASS")
		quit(0)
	else:
		print("test_sync_shared_rows: FAIL (%d)" % failures)
		quit(1)
