extends SceneTree

# "I press the key and nothing happens", part 2 (audit/SILENT_ACTIONS_1JAN.md rows 8-18, row 7 left out). Each refusal the server makes
# answers once with a short reason: a broken rod or tool, a recast too soon, a take-down from too far, a snowball packed too fast. A double
# queue click sends the queue back. The craft's log pull keeps the carry limit (the rest stay on the ground for the craft) and never copies a log.
#   godot --headless --path . --script res://src/worldgen/tools/test_silent_actions_2.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const Net := preload("res://src/stream/terrain_net.gd")

var failures: int = 0
var items
var said: Array = []
var rejects: Array = []
var queue_sends: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func heard(part: String) -> bool:
	return said.any(func(t): return str(t).contains(part))


func clear_heard() -> void:
	said.clear()
	rejects.clear()
	items._refusal_said.clear()


func _init() -> void:
	var dir: String = "user://test_silent_actions_2"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(text)
	items.send_reject = func(_p, reason): rejects.append(reason)
	items.send_craft_queue = func(_p, _e, _l): queue_sends += 1
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return 5000000.0
	items.season_now = func(): return "summer"
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "silent-actions-2-key-01")
	var feet: Vector3 = Vector3(0.0, 10.0, 0.0)
	items.report_position(1, feet)
	var inv = items.inventory_of(1)
	var table = items.table

	# 1. The craft's log pull (_pull_nearby_logs): never past the carry limit, and no log is both taken and left on the ground.
	var log_n: int = int(table.group_members(table.number_of("log"))[0])
	var pile: int = items._next_id
	items._items[pile] = {"number": log_n, "count": 30, "pos": feet + Vector3(1.0, 0.0, 0.0), "left": 1.0e9}
	items._next_id += 1
	clear_heard()
	var moved: int = items._pull_nearby_logs(1, inv, 30)
	var left_on_ground: int = int(items._items[pile]["count"]) if items._items.has(pile) else 0
	check(moved < 30, "30 logs are not all pulled into the pack (%d moved)" % moved)
	check(inv.count_of(log_n) == moved and moved + left_on_ground == 30, "each log is in the pack or on the ground, never both (pack %d, ground %d)" % [inv.count_of(log_n), left_on_ground])
	check(items._fit(1, inv, log_n, 1) == 0 or moved == 30, "the pull stopped at the carry limit")
	check(not heard("Too heavy"), "no false too-heavy line: the craft still draws the rest from the ground (%s)" % str(said))

	for s in inv.slot_count:   # empty hands again for the next checks
		if inv.numbers[s] == log_n:
			inv.take_from_slot(s, inv.counts[s])

	# 2. A broken rod says so (row 10); a recast inside the cooldown says to wait.
	var rod: int = table.number_of("fishing_rod")
	var slot: int = -1
	inv.add(rod, 1)

	for s in inv.slot_count:
		if inv.numbers[s] == rod:
			slot = s

	check(slot >= 0, "the rod is in the pack")
	inv.wear[slot] = inv.max_durability(slot)
	clear_heard()
	items._fish(1, inv, slot)
	check(heard("broken: repair it"), "a cast with a broken rod says it is broken (%s)" % str(said))
	inv.wear[slot] = 0
	items._last_fish[1] = SimTime.msec()
	clear_heard()
	items._fish(1, inv, slot)
	check(heard("Wait a moment before you cast again"), "a recast inside the cooldown says to wait (%s)" % str(said))
	items._fish(1, inv, slot)
	check(said.size() == 1 and rejects.size() == 2, "the wait line shows once; the refusal sound each time (%s, %s)" % [str(said), str(rejects)])

	# 3. No usable tool for a blow (row 16): the tool it needs, or that the held tool is broken.
	clear_heard()
	items._refuse_tool(1, inv, -1, "a pick")
	check(heard("That needs a pick in your hand."), "an empty hand at a rock says it needs a pick (%s)" % str(said))
	inv.wear[slot] = inv.max_durability(slot)
	clear_heard()
	items._refuse_tool(1, inv, slot, "an axe")
	check(heard("is broken: repair it"), "a broken tool in hand says it is broken (%s)" % str(said))
	check(rejects == [1], "the no-tool refusal sound plays (%s)" % str(rejects))

	# 4. Take-down from too far (row 14).
	var far: int = items._next_id
	items._items[far] = {"number": 0, "count": 1, "pos": feet + Vector3(8.0, 0.0, 0.0), "left": 1.0e9, "struct": {"kind": "stone_wall", "yaw": 0.0}}
	items._next_id += 1
	items._grid_add(far, items._items[far])
	clear_heard()
	items._take_down(1, inv, far)
	check(items._items.has(far) and heard("Too far away"), "a take-down 8 m away says too far and the wall stays (%s)" % str(said))

	# 5. A snowball packed too soon (row 17).
	items._snow_packed[1] = SimTime.msec()
	clear_heard()
	check(not items.pack_snowball(1, inv) and heard("takes a moment"), "packing again at once says it takes a moment (%s)" % str(said))

	# 6. Two queue clicks inside QUEUE_ACT_GAP_MS (row 12): the second sends the queue back, so the window shows the truth.
	items._last_queue_act[1] = SimTime.msec()
	var sends_was: int = queue_sends
	items.action(1, Net.ACT_CRAFT_CANCEL, 0, 0, 0, Vector3.ZERO)
	check(queue_sends > sends_was, "a queue click inside the gap sends the queue back (%d -> %d)" % [sends_was, queue_sends])

	print("SILENT ACTIONS 2 TESTS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
