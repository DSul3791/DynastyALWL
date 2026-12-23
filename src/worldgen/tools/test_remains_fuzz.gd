extends SceneTree

# Random deaths and remains looting by two players (test audit, 22 Dec 2026, thread "Write tests for untested systems"). test_death proves
# one death and its remains in order; nothing mixed deaths (one after another, the per-owner cap of remains), looting by the owner and the
# other player, Take all, putting things back, drops and pickups, with bad arguments. Two players with goods and coin send ACTIONS requests
# picked at random; now and then one of them dies where they stand (the pack and purse lie on remains).
# Checked after every request: for each item kind, the total in both packs, every store (the remains) and on the ground is what was given,
# and the copper in both purses and on every remains is what was given. Nothing is made or lost by a death, a loot, or the cap.
# Checked at the end: a save and restart keeps the totals.
#   godot --headless --path . --script res://src/worldgen/tools/test_remains_fuzz.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const DIR := "user://test_remains_fuzz"
const SEED := 2216
const ACTIONS := 2500
const KEYS := {1: "remainsfuzz01", 2: "remainsfuzz02"}
const GIVES := [["stone", 120], ["stick", 60], ["plant_fibre", 90], ["stone_axe", 2], ["wooden_bowl", 4], ["firewood", 20]]
const COINS := 777

var failures: int = 0
var items
var rng := RandomNumberGenerator.new()
var given: Dictionary = {}
var last: String = ""
var clock: float = 1.8e9


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func make_server():
	var s = ItemsScript.new()
	s.send_full = func(_p, _b): pass
	s.send_slots = func(_p, _b): pass
	s.send_world_items = func(_p, _a, _r): pass
	s.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	s.send_notice = func(_p, _t): pass
	s.send_carry = func(_p, _id): pass
	s.send_chest = func(_p, _id, _b): pass
	s.send_chest_info = func(_p, _id, _k, _m): pass
	s.send_remains = func(_p, _rows): pass
	s.send_died = func(_p, _cause, _point): pass
	s.send_bulk_done = func(_p, _k, _s, _c, _i): pass
	s.unix_now = func(): return clock
	s.ground_height = func(_x, _z): return 10.0
	s.respawn_point = Vector3(0.0, 10.0, 0.0)
	s.setup(ItemTableScript.load_default(), DIR)
	s.admin_mode_on = func(_p): return false
	return s


func join() -> void:
	for peer in [1, 2]:
		items.peer_connected_hello(peer, KEYS[peer])
		items.report_position(peer, Vector3(float(peer), 10.0, 1.0))
		items.vitals_of(peer)["weight"] = 2000.0


# [copper, {number: count}] in both packs and purses, every store (with each remains' coin) and on the ground.
func totals() -> Array:
	var copper: int = items.coins_of(1) + items.coins_of(2)
	var goods: Dictionary = {}

	var live: Array = items._items.values().filter(func(it): return it.has("struct") and it["struct"].has("uid")).map(func(it): return int(it["struct"]["uid"]))
	var stores: Array = items._chests.keys().filter(func(uid): return live.has(int(uid))).map(func(uid): return items._chests[uid])   # a store with no world record is lost goods

	for inv in [items.inventory_of(1), items.inventory_of(2)] + stores:
		for slot in inv.slot_count:
			if inv.numbers[slot] != 0:
				goods[inv.numbers[slot]] = int(goods.get(inv.numbers[slot], 0)) + inv.counts[slot]

	for id in items._items:
		var it: Dictionary = items._items[id]

		if it.has("struct"):
			copper += int(it["struct"].get("coins", 0))
		elif it.has("number"):
			goods[int(it["number"])] = int(goods.get(int(it["number"]), 0)) + int(it.get("count", 1))

	return [copper, goods]


func remains() -> Array:
	return items.remains_ids()


func pick_remains() -> int:
	var ids: Array = remains()
	return int(ids[rng.randi_range(0, ids.size() - 1)]) if not ids.is_empty() and rng.randf() < 0.9 else [0, -1, 999999][rng.randi_range(0, 2)]


# Most of the time the player walks up to the remains first.
func walk_to(peer: int, id: int) -> void:
	if items._items.has(id) and rng.randf() < 0.8:
		items.report_position(peer, items._items[id]["pos"] + Vector3(0.8, 0.0, 0.0))


func one(peer: int) -> void:
	var r: float = rng.randf()
	var inv = items.inventory_of(peer)
	var slot: int = rng.randi_range(0, inv.slot_count - 1) if rng.randf() < 0.9 else [-1, inv.slot_count, 2147483647][rng.randi_range(0, 2)]
	var count: int = rng.randi_range(1, 40) if rng.randf() < 0.85 else [0, -5, 2147483647][rng.randi_range(0, 2)]

	if r < 0.04:
		items.report_position(peer, Vector3(rng.randf_range(-6.0, 6.0), 10.0, rng.randf_range(-6.0, 6.0)))
		last = "peer %d dies at %s" % [peer, str(items._peer_pos[peer])]
		items.kill(peer, "fuzz")
		clock += rng.randf_range(0.0, 3600.0)   # deaths an hour or less apart (the remains stay their owner's for a day)
		return

	var kind: int = Net.ACT_MOVE
	var a: int = slot
	var b: int = rng.randi_range(0, inv.slot_count - 1)

	if r < 0.25:
		kind = Net.ACT_CHEST_OPEN
		a = pick_remains()
		walk_to(peer, a)
	elif r < 0.45:
		kind = Net.ACT_CHEST_TAKE
		a = rng.randi_range(-1, 40)
		b = pick_remains()
		walk_to(peer, b)
	elif r < 0.55:
		kind = Net.ACT_BULK
		a = [0, 1, 2, 3][rng.randi_range(0, 3)]   # Take all, Store all, Stack to nearby, Sort
	elif r < 0.65:
		kind = Net.ACT_CHEST_PUT
		b = pick_remains()
	elif r < 0.75:
		kind = Net.ACT_DROP
	elif r < 0.88:
		kind = Net.ACT_PICKUP
		var ids: Array = items._items.keys()
		a = int(ids[rng.randi_range(0, ids.size() - 1)]) if not ids.is_empty() else 0   # remains too: they are never picked up like a kit

		if items._items.has(a):
			items.report_position(peer, items._items[a]["pos"] + Vector3(0.8, 0.0, 0.0))

	last = "peer %d kind %d a %d b %d count %d" % [peer, kind, a, b, count]
	items.action(peer, kind, a, b, count, items._peer_pos[peer] + Vector3(0.5, 0.0, 0.5))


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.get_environment("FUZZ_SEED") != "" else SEED   # another seed to search by hand
	items = make_server()
	join()

	for pair in GIVES:
		var number: int = items.table.number_of(str(pair[0]))
		check(number > 0, "item %s exists" % pair[0])
		var half: int = floori(float(pair[1]) / 2.0)
		items.inventory_of(1).add(number, int(pair[1]) - half)
		items.inventory_of(2).add(number, half)
		given[number] = int(pair[1])

	items.add_coins(1, COINS)
	items.add_coins(2, COINS)
	var start: Array = totals()
	check(int(start[0]) == COINS * 2, "the players hold %d copper" % int(start[0]))
	var off: int = 0
	var deaths: int = 0
	var most_remains: int = 0
	var looted: int = 0   # steps where goods left a remains into a pack

	for step in ACTIONS:
		var before_remains: Dictionary = {}

		for id in remains():
			var box = items._chests[int(items._items[id]["struct"]["uid"])]
			before_remains[id] = Array(box.counts).reduce(func(x, y): return x + y, 0)

		var was_dead: int = remains().size()
		one(1 + (step % 2) if rng.randf() < 0.7 else rng.randi_range(1, 2))
		deaths += 1 if last.contains("dies") else 0
		most_remains = maxi(most_remains, remains().size())

		for id in before_remains:
			if items._items.has(id):
				var box = items._chests[int(items._items[id]["struct"]["uid"])]

				if Array(box.counts).reduce(func(x, y): return x + y, 0) < int(before_remains[id]):
					looted += 1

		var now: Array = totals()
		var wrong: Array = []

		if int(now[0]) != COINS * 2:
			wrong.append("copper %d of %d" % [int(now[0]), COINS * 2])

		for number in given.keys() + (now[1] as Dictionary).keys().filter(func(x): return not given.has(x)):
			if int(now[1].get(number, 0)) != int(given.get(number, 0)):
				wrong.append("%s %d of %d" % [items.table.id_of(int(number)), int(now[1].get(number, 0)), int(given.get(number, 0))])

		if not wrong.is_empty():
			off += 1

			if off <= 5:
				print("  %s after: %s (%d remains before, %d now)" % [", ".join(wrong), last, was_dead, remains().size()])

	print("  deaths: %d, most remains at once: %d, steps that took from remains: %d" % [deaths, most_remains, looted])
	check(deaths >= 40 and most_remains >= 3 and looted >= 10, "players died, left remains and looted them (the run did something)")
	check(off == 0, "no death, loot or other request made or lost goods or copper (%d steps off)" % off)

	var end: Array = totals()
	items._dirty = true
	items.save()
	items = make_server()
	join()
	var after: Array = totals()
	check(int(after[0]) == int(end[0]), "a restart keeps the copper (%d, was %d)" % [int(after[0]), int(end[0])])

	for number in given:
		check(int(after[1].get(number, 0)) == int(end[1].get(number, 0)), "%s after a restart: %d (was %d)" % [items.table.id_of(number), int(after[1].get(number, 0)), int(end[1].get(number, 0))])

	print("remains fuzz: %d failures" % failures)
	quit(1 if failures > 0 else 0)
