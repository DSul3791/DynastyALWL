extends SceneTree

# Item lifetimes in phase buckets (scan audit 29 Dec 2026, /mnt/project-files/lane2/perf/SCAN_AUDIT.md items 2 and 6). The expire part
# walked the whole ageing list 4 times a second to age a quarter of it, and the tick lists were sorted from every record every 2 s. Now each
# phase walks its own buckets (id % EXPIRE_BUCKETS, a quarter is 10 of them) and the full sort runs every 60 s. From EXPIRE_WIDE_AT ageing
# items a slow tick ages one bucket (wide turns), each item every 10 s; this test checks that no item goes early and none more than 10 s late. This test runs a list copy and an old-walk copy of the
# same world side by side at the real quarter-second tick, with drops made and records taken by hand between ticks, and compares every item
# after each tick; then checks the buckets hold each id once, in its own phase, and that a gone id leaves its bucket on its phase's tick.
#   godot --headless --path . --script res://src/worldgen/tools/test_expire_buckets.gd      Prints "Test done: N pass, N fail".

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

var passes: int = 0
var failures: int = 0


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func make(dir: String, off: bool):
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 10.0
	items.rain_now = func(): return 0.0
	items.setup(ItemTableScript.load_default(), dir)
	items._dir = ""
	items._tick_lists_off = off
	return items


func picture(items) -> Array:
	var out: Array = []

	for id in items._items:
		out.append("%d %s" % [int(id), var_to_str(items._items[id])])

	out.sort()
	return out


func _init() -> void:
	var lists = make("user://test_expire_buckets_a", false)
	var walk = make("user://test_expire_buckets_b", true)
	var stone: int = lists.table.number_of("stone")
	var rng := RandomNumberGenerator.new()
	rng.seed = 2912
	var drops: Array = []   # [position, lifetime s]

	for k in 300:
		drops.append([Vector3(2000.0 + float(k % 20) * 3.0, 10.0, 2000.0 + floorf(float(k) / 20.0) * 3.0), 1.0 + rng.randf() * 80.0])

	for w in [lists, walk]:
		for row in drops:
			w.drop_in_world(stone, 1, row[0], 0, float(row[1]))
			w._items[w._next_id - 1]["left"] = float(row[1])   # drop_in_world keeps at least WORLD_ITEM_LIFETIME_S (1200 s): the short lifetime set by hand

		w.drop_in_world(stone, 5, Vector3(1900.0, 10.0, 1900.0), 0, 1.0e9)   # a kept pile: never ages

	var differ_at: int = -1
	var taken: Array = []

	for step in 480:   # 120 s of quarter-second ticks: every lifetime runs out, the full sort runs at 60 s
		for w in [lists, walk]:
			if step == 33:
				for k in 10:
					w.drop_in_world(stone, 1, Vector3(2200.0 + k * 3.0, 10.0, 2200.0), 0, 20.0 + k)   # made between full sorts
					w._items[w._next_id - 1]["left"] = 20.0 + k

			if step == 50:
				for id in w._items.keys().slice(0, 6):
					if int(w._items[id].get("count", 0)) == 1:
						w._items.erase(id)   # taken by hand: gone from the world, still on a list until its phase or the sort
						taken.append(id)

			w.tick(0.25)

		if differ_at < 0 and picture(lists) != picture(walk):
			differ_at = step

	check(differ_at < 0, "the buckets and the old walk leave every item the same after every quarter-second tick (first difference at tick %d)" % differ_at)
	check(lists._items.size() == walk._items.size(), "both copies keep the same number of records (%d, %d)" % [lists._items.size(), walk._items.size()])
	var aged_out: bool = true

	for id in lists._items:
		aged_out = aged_out and float(lists._items[id]["left"]) > 1.0e8

	check(aged_out, "after 120 s only the kept pile is left (%d records)" % lists._items.size())

	# The buckets: each id once, in the bucket of its phase; a gone id leaves its bucket on its phase's tick.
	var items = make("user://test_expire_buckets_c", false)

	for k in 40:
		items.drop_in_world(stone, 1, Vector3(3000.0 + k * 3.0, 10.0, 3000.0), 0, 500.0)

	items.tick(0.25)   # the lists are sorted
	var kept: Dictionary = items._tick_index_kept
	var buckets: Array = kept["ageing"]
	var placed_ok: bool = buckets.size() == ItemsScript.EXPIRE_BUCKETS
	var count: int = 0

	for phase in buckets.size():
		for id in buckets[phase]:
			placed_ok = placed_ok and int(id) % ItemsScript.EXPIRE_BUCKETS == phase
			count += 1

	check(placed_ok and count == 40, "every ageing id is in the bucket of its own phase, once (%d of 40)" % count)
	var gone: int = -1

	for id in items._items:
		gone = int(id)
		break

	items._items.erase(gone)

	for _step in ItemsScript.EXPIRE_PHASES:
		items.tick(0.25)

	check(not (kept["ageing"][gone % ItemsScript.EXPIRE_BUCKETS] as Dictionary).has(gone), "a gone id leaves its bucket within one round of phases")
	check(int(items._tick_index_kept["ticks"]) > 0 and int(items._tick_index_kept["ticks"]) < ItemsScript.TICK_INDEX_TICKS, "no full sort between (ticks since the sort %d)" % int(items._tick_index_kept["ticks"]))
	items._tick_ids = items._tick_index_kept   # as inside a tick: the list is the buckets, not every record
	var listed: int = items._tick_list("ageing").size()
	items._tick_ids = {}
	check(listed == 39, "the whole ageing list is the buckets together (%d of 39)" % listed)

	# A record put in by hand under an id not from _next_id (tests lay fires so: test_warmth, test_survival_loop) is on no list: the next
	# tick sees one record more than it can account for and sorts everything again (Lane B acf18bd8).
	var hand_id: int = items._next_id + 900000
	items._items[hand_id] = {"number": stone, "count": 1, "pos": Vector3(3100.0, 10.0, 3100.0), "left": 500.0}
	items.tick(0.25)
	check((items._tick_index_kept["ageing"][hand_id % ItemsScript.EXPIRE_BUCKETS] as Dictionary).has(hand_id), "a record put in by hand is on its list at the next tick")
	check(int(items._tick_index_kept["ticks"]) == 0, "it made a full sort (ticks since the sort %d)" % int(items._tick_index_kept["ticks"]))
	items.drop_in_world(stone, 1, Vector3(3200.0, 10.0, 3200.0), 0, 500.0)   # an ordinary drop between ticks: sorted in from its id, no full sort
	items.tick(0.25)
	items.tick(0.25)
	check(int(items._tick_index_kept["ticks"]) == 2, "an ordinary drop makes no full sort (ticks since the sort %d)" % int(items._tick_index_kept["ticks"]))

	# Wide turns: from EXPIRE_WIDE_AT ageing items one bucket a slow tick, each item every 10 s, never early, at most 10 s late.
	var big = make("user://test_expire_buckets_w", false)
	big.tick(0.25)

	for k in ItemsScript.EXPIRE_WIDE_AT + 500:
		big._items[big._next_id] = {"number": stone, "count": 1, "pos": Vector3(5000.0 + float(k % 100) * 4.0, 10.0, 5000.0 + floorf(float(k) / 100.0) * 4.0), "left": 3600.0}
		big._next_id += 1

	big.tick(0.25)
	big.tick(0.25)
	check(big._expire_wide, "%d ageing items: wide turns" % (ItemsScript.EXPIRE_WIDE_AT + 500))

	for _n in 7:
		big.tick(0.25)   # the buckets owe different times now

	var short_ids: Array = []

	for k in ItemsScript.EXPIRE_BUCKETS:
		short_ids.append(big._next_id)
		big._items[big._next_id] = {"number": stone, "count": 1, "pos": Vector3(4000.0 + float(k) * 4.0, 10.0, 4000.0), "left": 5.0}   # one in every bucket
		big._next_id += 1

	for _n in 16:
		big.tick(0.25)

	check(short_ids.all(func(id): return big._items.has(id)), "after 4 s every 5 s item is still there (none early)")

	for _n in 48:
		big.tick(0.25)

	check(not short_ids.any(func(id): return big._items.has(id)), "after 16 s every 5 s item is gone (at most 10 s late)")
	var long_id: int = big._next_id - ItemsScript.EXPIRE_BUCKETS - 1   # one of the 3600 s items
	var long_left: float = float(big._items[long_id]["left"])
	big.tick(60.0)   # a night skip step: every bucket at once
	check(absf(long_left - float(big._items[long_id]["left"]) - 60.0) <= 10.5, "a night skip step ages every bucket (%.1f s charged)" % (long_left - float(big._items[long_id]["left"])))
	var drop_ids: Array = big._items.keys().filter(func(id): return int(id) % 2 == 0)

	for id in drop_ids:
		big._items.erase(id)

	for _n in ItemsScript.EXPIRE_BUCKETS + 1:
		big.tick(0.25)   # each bucket's turn drops its gone ids

	check(not big._expire_wide and Array(big._expire_spent).all(func(owed): return owed <= 0.8), "under EXPIRE_NARROW_AT the quarters come back, each owing under a round (%s)" % str(big._expire_spent))

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
