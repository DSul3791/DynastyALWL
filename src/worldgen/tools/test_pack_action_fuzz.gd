extends SceneTree

# Random and hostile pack, store and ground requests to the real server (test audit, 22 Dec 2026, thread "Write tests for untested systems").
# The robot plan pack_fuzz did this through the client screens, but robot runs are off (Dave 3 Dec 2026), so no test sent the server bad or
# random item requests. Two players near two chests send ACTIONS requests picked at random from the item moves a client can ask for (move,
# split, drop, pick up, chest open/put/take/move/close, bulk, storage view, keep out, favourite), with good and bad arguments: slots and ids
# that exist, negative ones, ones past the end, huge counts, a spot far off. Checked after every request:
#   1. no item is made or lost: for each item kind given, the total in both packs, both chests and on the ground stays what was given (no request
#      here uses an item up);
#   2. no slot is broken: no count of 0 or less under an item, no count under an empty slot.
# Checked at the end: the storage view moved goods, and a save and restart keeps the totals.
# A SCRIPT ERROR (a bad argument that crashes a handler) makes the run red in tools/run_one_test.sh.
#   godot --headless --path . --script res://src/worldgen/tools/test_pack_action_fuzz.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const DIR := "user://test_pack_action_fuzz"
const SEED := 2212
const ACTIONS := 4000
const GIVES := [["stone", 120], ["stick", 80], ["plant_fibre", 90], ["firewood", 24], ["clay", 60], ["stone_axe", 2], ["simple_backpack", 1], ["wooden_bowl", 3]]
const KINDS := [Net.ACT_MOVE, Net.ACT_SPLIT, Net.ACT_DROP, Net.ACT_PICKUP, Net.ACT_CHEST_OPEN, Net.ACT_CHEST_PUT, Net.ACT_CHEST_TAKE, Net.ACT_CHEST_MOVE,
		Net.ACT_CHEST_CLOSE, Net.ACT_BULK, Net.ACT_VIEW_OPEN, Net.ACT_VIEW_TAKE, Net.ACT_VIEW_PUT, Net.ACT_CHEST_KEEP_OUT, Net.ACT_FAVOURITE]
const KEYS := {1: "fuzzplayer01", 2: "fuzzplayer02"}

var failures: int = 0
var items
var rng := RandomNumberGenerator.new()
var numbers: Array = []     # item numbers of GIVES
var given: Dictionary = {}  # number -> count given
var chests: Array = []      # world ids of the two chests
var sign_id: int = 0        # the Storage sign (storage view)
var last: String = ""       # the last request, for a FAIL line
var last_kind: int = -1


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
	s.send_chest_lock = func(_p, _id, _l, _m, _o, _w, _a): pass
	s.send_storage_view = func(_p, _id, _n, _c, _k): pass
	s.send_craft_stock = func(_p, _n, _c): pass
	s.send_bulk_done = func(_p, _k, _s, _c, _i): pass
	s.ground_height = func(_x, _z): return 10.0
	s.setup(ItemTableScript.load_default(), DIR)
	s.admin_mode_on = func(_p): return false
	return s


func join() -> void:
	items.peer_connected_hello(1, KEYS[1])
	items.report_position(1, Vector3(0.0, 10.0, 1.0))
	items.peer_connected_hello(2, KEYS[2])
	items.report_position(2, Vector3(1.0, 10.0, 1.5))

	for peer in [1, 2]:
		items.vitals_of(peer)["weight"] = 2000.0   # strong enough that the weight rule is not what stops a move


# Adds the count of every kind in `inv` (and in the bags it holds) to `into`; false when a slot is broken.
func add_inv(inv, into: Dictionary, where: String) -> bool:
	var ok: bool = true

	for slot in inv.slot_count:
		var number: int = inv.numbers[slot]
		var count: int = inv.counts[slot]

		if (number != 0 and count <= 0) or (number == 0 and count != 0):
			print("  broken slot %d in %s: number %d count %d" % [slot, where, number, count])
			ok = false

		if number != 0:
			into[number] = int(into.get(number, 0)) + count

		var bag: Variant = inv.inst_of(slot).get("bag", [])

		if typeof(bag) == TYPE_ARRAY:
			for row in bag:
				if typeof(row) == TYPE_ARRAY and row.size() >= 2:
					into[int(row[0])] = int(into.get(int(row[0]), 0)) + int(row[1])

	return ok


# Totals of every kind: both packs, every store and every loose item on the ground. [totals, slots ok].
func totals() -> Array:
	var out: Dictionary = {}
	var ok: bool = true

	for peer in [1, 2]:
		ok = add_inv(items.inventory_of(peer), out, "pack %d" % peer) and ok

	for uid in items._chests:
		ok = add_inv(items._chests[uid], out, "store %d" % uid) and ok

	for id in items._items:
		var it: Dictionary = items._items[id]

		if not it.has("struct") and it.has("number"):
			out[int(it["number"])] = int(out.get(int(it["number"]), 0)) + int(it.get("count", 1))
			var bag: Variant = (it.get("inst", {}) as Dictionary).get("bag", []) if typeof(it.get("inst", {})) == TYPE_DICTIONARY else []

			if typeof(bag) == TYPE_ARRAY:
				for row in bag:
					if typeof(row) == TYPE_ARRAY and row.size() >= 2:
						out[int(row[0])] = int(out.get(int(row[0]), 0)) + int(row[1])

	return [out, ok]


func pick_slot(peer: int) -> int:
	var n: int = items.inventory_of(peer).slot_count
	var r: float = rng.randf()

	if r < 0.8:
		return rng.randi_range(0, n - 1)

	return [-1, -2, n, n + 5, 2147483647, -2147483648][rng.randi_range(0, 5)]


# A world id; `loose`: never a built piece (a chest taken down gives back what it is built of, and these chests were placed free).
func pick_id(loose: bool = false) -> int:
	var ids: Array = items._items.keys().filter(func(id): return not loose or not items._items[id].has("struct"))
	var r: float = rng.randf()

	if r < 0.45 and not loose:
		return chests[rng.randi_range(0, chests.size() - 1)]

	if r < 0.85 and not ids.is_empty():
		return int(ids[rng.randi_range(0, ids.size() - 1)])

	return [0, -1, 999999, 2147483647][rng.randi_range(0, 3)]


func pick_count() -> int:
	var r: float = rng.randf()

	if r < 0.7:
		return rng.randi_range(1, 60)

	return [0, -1, -60, 1000, 2147483647][rng.randi_range(0, 4)]


func pick_at(peer: int) -> Vector3:
	var here: Vector3 = Vector3(0.0, 10.0, 1.0) if peer == 1 else Vector3(1.0, 10.0, 1.5)
	return here + Vector3(rng.randf_range(-1.5, 1.5), 0.0, rng.randf_range(-1.5, 1.5)) if rng.randf() < 0.85 else Vector3(500.0, 10.0, -500.0)


# One random request from `peer`, as a client could send it.
func one(peer: int) -> void:
	var kind: int = KINDS[rng.randi_range(0, KINDS.size() - 1)]
	var a: int = 0
	var b: int = 0
	var count: int = pick_count()
	var at: Vector3 = pick_at(peer)

	match kind:
		Net.ACT_MOVE:
			a = pick_slot(peer)
			b = pick_slot(peer)
		Net.ACT_SPLIT, Net.ACT_FAVOURITE:
			a = pick_slot(peer)
			b = rng.randi_range(0, 1)
		Net.ACT_DROP:
			a = pick_slot(peer)
		Net.ACT_PICKUP:
			a = pick_id(true)
		Net.ACT_CHEST_OPEN:
			a = pick_id()
		Net.ACT_VIEW_OPEN:
			a = sign_id if rng.randf() < 0.8 else pick_id()
		Net.ACT_CHEST_PUT:
			a = pick_slot(peer)   # the pack slot; b the store
			b = pick_id()
		Net.ACT_CHEST_TAKE:
			a = rng.randi_range(-2, 70)   # the store slot; b the store
			b = pick_id()
		Net.ACT_CHEST_MOVE:
			a = rng.randi_range(-2, 70)
			b = pick_id()
			count = rng.randi_range(-2, 70)
		Net.ACT_CHEST_KEEP_OUT:
			a = pick_id()
			b = rng.randi_range(0, 1)
		Net.ACT_BULK:
			a = rng.randi_range(-1, 5)
			b = rng.randi_range(-1, 4)
		Net.ACT_VIEW_TAKE:
			a = sign_id if rng.randf() < 0.8 else pick_id()   # the view, then the item number
			b = numbers[rng.randi_range(0, numbers.size() - 1)] if rng.randf() < 0.85 else rng.randi_range(-3, 100000)
		Net.ACT_VIEW_PUT:
			a = sign_id if rng.randf() < 0.8 else pick_id()   # the view, then the pack slot
			b = pick_slot(peer)

	last_kind = kind
	last = "peer %d kind %d a %d b %d count %d at %s" % [peer, kind, a, b, count, str(at)]
	items.action(peer, kind, a, b, count, at)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.get_environment("FUZZ_SEED") != "" else SEED   # another seed to search by hand
	items = make_server()
	join()
	chests.append(items.dev_place("chest@0,0,0"))
	chests.append(items.dev_place("chest@1,0,0"))
	sign_id = items.dev_place("storage_sign@0,0,-1")
	check(chests[0] != 0 and chests[1] != 0 and sign_id != 0, "two chests and a Storage sign are placed beside the players")
	items._items[chests[1]]["struct"]["owner"] = KEYS[2]

	for pair in GIVES:
		var number: int = items.table.number_of(str(pair[0]))
		check(number > 0, "item %s exists" % pair[0])
		numbers.append(number)
		var half: int = floori(float(pair[1]) / 2.0)
		items.inventory_of(1).add(number, int(pair[1]) - half)
		items.inventory_of(2).add(number, half)
		given[number] = int(pair[1])

	var start: Array = totals()
	check(bool(start[1]), "the packs start with no broken slot")

	for number in given:
		check(int(start[0].get(number, 0)) == int(given[number]), "%s: %d at the start" % [items.table.id_of(number), int(start[0].get(number, 0))])

	# The storage view reaches the chests: a put through the sign and a take back (so the random view requests below can move goods).
	var stone: int = numbers[0]
	var inv1 = items.inventory_of(1)
	items.action(1, Net.ACT_CHEST_OPEN, chests[0], 0, 0, Vector3.ZERO)   # the first opener owns it; the view only reaches the player's own chests
	items.action(1, Net.ACT_CHEST_PUT, inv1.numbers.find(stone), chests[0], 5, Vector3.ZERO)
	items.action(1, Net.ACT_CHEST_CLOSE, 0, 0, 0, Vector3.ZERO)
	var had: int = inv1.count_of(stone)
	items.action(1, Net.ACT_VIEW_PUT, sign_id, inv1.numbers.find(stone), 10, Vector3.ZERO)
	var after_put: int = inv1.count_of(stone)
	items.action(1, Net.ACT_VIEW_TAKE, sign_id, stone, 10, Vector3.ZERO)
	check(after_put < had and inv1.count_of(stone) == had, "the Storage sign puts stone into a chest and takes it back (%d, %d, %d)" % [had, after_put, inv1.count_of(stone)])

	var made: int = 0
	var broken: int = 0
	var on_ground: int = 0   # steps that ended with something on the ground
	var in_store: int = 0    # steps that ended with something in a store

	var view_moves: int = 0   # storage view takes and puts that moved goods

	for step in ACTIONS:
		var packs_was: Array = [items.inventory_of(1).to_json_array(), items.inventory_of(2).to_json_array()]
		one(1 + (step % 2) if rng.randf() < 0.7 else rng.randi_range(1, 2))
		var now: Array = totals()

		if last_kind in [Net.ACT_VIEW_TAKE, Net.ACT_VIEW_PUT] and packs_was != [items.inventory_of(1).to_json_array(), items.inventory_of(2).to_json_array()]:
			view_moves += 1

		var stored: bool = false

		for uid in items._chests:
			stored = stored or not items._chests[uid].is_empty()

		in_store += 1 if stored else 0
		on_ground += 1 if items._items.values().any(func(it): return not it.has("struct") and it.has("number")) else 0

		if not bool(now[1]):
			broken += 1

			if broken <= 3:
				print("  after: " + last)

		for number in given.keys() + (now[0] as Dictionary).keys():
			if int(now[0].get(number, 0)) != int(given.get(number, 0)):
				made += 1

				if made <= 5:
					print("  %s is %d (given %d) after: %s" % [items.table.id_of(int(number)), int(now[0].get(number, 0)), int(given.get(number, 0)), last])

	check(view_moves >= 20, "the storage view took and put goods (%d times)" % view_moves)
	check(made == 0, "no request made or lost an item (%d steps where a total changed)" % made)
	check(broken == 0, "no request left a broken slot (%d steps)" % broken)

	var end: Array = totals()
	print("  steps with goods on the ground: %d, in a store: %d" % [on_ground, in_store])
	check(on_ground > floori(ACTIONS / 20.0) and in_store > floori(ACTIONS / 20.0), "the requests moved goods to the ground and into the stores (the run did something)")

	for number in given:
		check(int(end[0].get(number, 0)) == int(given[number]), "%s: nothing lost, %d of %d" % [items.table.id_of(number), int(end[0].get(number, 0)), int(given[number])])

	# A save and a restart keep everything where it was.
	items._dirty = true
	items.save()
	items = make_server()
	join()
	var after: Array = totals()

	for number in given:
		check(int(after[0].get(number, 0)) == int(end[0].get(number, 0)), "%s after a restart: %d (was %d)" % [items.table.id_of(number), int(after[0].get(number, 0)), int(end[0].get(number, 0))])

	print("pack action fuzz: %d failures" % failures)
	quit(1 if failures > 0 else 0)
