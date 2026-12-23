extends SceneTree

# A stranger tries every request on locked stores (test audit, 22 Dec 2026, thread "Write tests for untested systems"). test_storage_locks proves
# each way in by hand; nothing tried the requests at random. The owner locks two chests and two Warehouse crates (code 1234) and stocks them with
# iron ingots; a Handcart, the owner's Warehouse desk and the stranger's own Storage sign stand beside them. The stranger has no ingots.
# ACTIONS requests by the stranger, picked at random with good and bad arguments: open, take, move, put, the bulk buttons (Take all, Store all,
# Stack, Sort, Drop all), the storage views, take-down, the cart (grab, lift a crate on, pull it away, set it down), autoload, keep-out, every lock
# operation with wrong codes, drop and pick up. The clock runs, so the wrong-code wait ends now and then.
# Checked after every request: each locked store is exactly as the owner left it (place, record, lock and contents), and the stranger has no
# ingot. The stranger must pull the cart at least once, so the cart requests reach something.
#   godot --headless --path . --script res://src/worldgen/tools/test_lock_fuzz.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Carts := preload("res://src/stream/server_carts.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const DIR := "user://test_lock_fuzz"
const SEED := 1234
const ACTIONS := 3000
const CODE := 1234
const KEYS := {1: "lockfuzzown01", 2: "lockfuzzthief02"}
const THIEF := 2

var failures: int = 0
var items
var rng := RandomNumberGenerator.new()
var clock: Array = [1.8e9]
var ingot: int = 0
var locked: Array = []     # the locked stores' uids
var snaps: Dictionary = {}    # uid -> the locked store as the owner left it (snap)
var last: String = ""
var ways: Dictionary = {}  # request name -> how many times sent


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
	s.send_chest_lock = func(_p, _id, _l, _mi, _mo, _w, _a): pass
	s.send_storage_view = func(_p, _id, _n, _c, _k): pass
	s.send_craft_stock = func(_p, _n, _c): pass
	s.send_bulk_done = func(_p, _k, _s, _c, _i): pass
	s.send_cart_pull = func(_p, _id, _pace): pass
	s.send_items_moved = func(_p, _ids, _at, _yaws): pass
	s.ground_height = func(_x, _z): return 10.0
	s.unix_now = func(): return clock[0]
	s.setup(ItemTableScript.load_default(), DIR)
	return s


func place(spec: String, owner_peer: int) -> int:
	var id: int = items.dev_place(spec)

	if id != 0 and owner_peer > 0:
		items._items[id]["struct"]["owner"] = KEYS[owner_peer]

	return id


func id_of_uid(uid: int) -> int:
	for id in items._items:
		if items._items[id].has("struct") and int(items._items[id]["struct"].get("uid", 0)) == uid:
			return id

	return 0


# Ingots in the locked stores, in the stranger's pack and on the ground.
func where() -> Array:
	var in_locked: int = 0

	for uid in locked:
		in_locked += items._chests[uid].count_of(ingot) if items._chests.has(uid) else 0

	var thief = items.inventory_of(THIEF)
	var on_ground: int = 0

	for id in items._items:
		if not items._items[id].has("struct") and int(items._items[id].get("number", 0)) == ingot:
			on_ground += int(items._items[id].get("count", 1))

	return [in_locked, thief.count_of(ingot), on_ground]


# A locked store as it stands: place, record (without the stranger's wrong-code waits, which a try may change) and contents.
func snap(uid: int) -> Array:
	var id: int = id_of_uid(uid)

	if id == 0:
		return []

	var record: Dictionary = (items._items[id]["struct"] as Dictionary).duplicate(true)
	(record.get("lock", {}) as Dictionary).erase("tries")
	return [items._items[id]["pos"], record, items._chests[uid].to_json_array() if items._chests.has(uid) else []]


func any_id() -> int:
	var ids: Array = items._items.keys()
	return int(ids[rng.randi_range(0, ids.size() - 1)]) if not ids.is_empty() and rng.randf() < 0.9 else [0, -1, 999999][rng.randi_range(0, 2)]


func stand_by(id: int) -> void:
	if items._items.has(id) and rng.randf() < 0.85:
		items.report_position(THIEF, items._items[id]["pos"] + Vector3(1.0, 0.0, 0.5))


func send(name: String, kind: int, a: int, b: int, count: int, at: Vector3 = Vector3.ZERO) -> void:
	ways[name] = int(ways.get(name, 0)) + 1
	last = "%s (%d, %d, %d, %d)" % [name, kind, a, b, count]
	items.action(THIEF, kind, a, b, count, at)


func one() -> void:
	var r: int = rng.randi_range(0, 17)
	var id: int = any_id()
	var inv = items.inventory_of(THIEF)
	var slot: int = rng.randi_range(0, inv.slot_count - 1) if rng.randf() < 0.9 else [-1, 2147483647][rng.randi_range(0, 1)]
	var count: int = rng.randi_range(1, 40) if rng.randf() < 0.85 else [0, -3, 2147483647][rng.randi_range(0, 2)]
	var here: Vector3 = items._peer_pos[THIEF]
	stand_by(id)

	match r:
		0:
			send("open", Net.ACT_CHEST_OPEN, id, 0, 0)
		1:
			send("take", Net.ACT_CHEST_TAKE, rng.randi_range(-1, 25), id, count)
		2:
			send("move in store", Net.ACT_CHEST_MOVE, rng.randi_range(-1, 25), id, rng.randi_range(-1, 25))
		3:
			send("put", Net.ACT_CHEST_PUT, slot, id, count)
		4:
			items.action(THIEF, Net.ACT_CHEST_OPEN, id, 0, 0, Vector3.ZERO)
			send("bulk", Net.ACT_BULK, rng.randi_range(-1, 5), rng.randi_range(0, 5), 0, here + Vector3(0.0, 0.0, -1.0))
		5:
			send("view open", Net.ACT_VIEW_OPEN, id, 0, 0)
		6:
			items.action(THIEF, Net.ACT_VIEW_OPEN, id, 0, 0, Vector3.ZERO)
			send("view take", Net.ACT_VIEW_TAKE, id, ingot if rng.randf() < 0.8 else rng.randi_range(-1, 400), count)
		7:
			items.action(THIEF, Net.ACT_VIEW_OPEN, id, 0, 0, Vector3.ZERO)
			send("view put", Net.ACT_VIEW_PUT, id, slot, count)
		8:
			if items._items.get(id, {}).get("struct", {}).get("kind", "") == "handcart":
				id = 0   # the cart has no owner: anyone may take it down, and then no cart request reaches anything

			send("take down / pick up", Net.ACT_PICKUP, id, 0, count)
		9:
			send("cart grab", Net.ACT_CART, id, Carts.OP_GRAB, 0)
		10:
			send("cart load", Net.ACT_CART, id, Carts.OP_LOAD, 0)
		11:
			send("cart unload", Net.ACT_CART, id, Carts.OP_UNLOAD, 0)
		12:
			last = "walk"
			var dir: Vector3 = Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)).normalized()

			for k in rng.randi_range(2, 10):
				here = (here + dir * 0.6).clamp(Vector3(-20.0, 10.0, -20.0), Vector3(20.0, 10.0, 20.0))
				clock[0] += 0.2
				items.report_position(THIEF, here)
		13:
			var code: int = rng.randi_range(-2, 10001)
			send("lock op", Net.ACT_CHEST_LOCK, id, rng.randi_range(-1, 5), code if code != CODE else 4321)
		14:
			items._autoload_pressed.clear()   # presses are answered at most every 250 ms of real time
			send("autoload", Net.ACT_AUTOLOAD, id, ingot if rng.randf() < 0.7 else 0, rng.randi_range(0, 1))
		15:
			send("keep out", Net.ACT_CHEST_KEEP_OUT, id, rng.randi_range(0, 1), 0)
		16:
			send("drop", Net.ACT_DROP, slot, 0, count, here + Vector3(0.5, 0.0, 0.5))
		_:
			send("close", Net.ACT_CHEST_CLOSE, id, 0, 0)

	clock[0] += rng.randf_range(0.0, 30.0)   # wrong-code waits end now and then


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.get_environment("FUZZ_SEED") != "" else SEED   # another seed to search by hand
	items = make_server()

	for peer in [1, 2]:
		items.peer_connected_hello(peer, KEYS[peer])
		items.report_position(peer, Vector3(1.0, 10.0, 1.0))
		items.vitals_of(peer)["weight"] = 2000.0

	ingot = items.table.number_of("iron_ingot")
	check(ingot > 0, "the Iron ingot exists")
	var stores: Array = [place("chest@0,0", 1), place("plank_chest@2,0", 1), place("warehouse_crate@0,2", 1), place("warehouse_crate@3,3", 1)]
	var others: Array = [place("handcart@2,3", 0), place("warehouse_desk@1,-2", 1), place("storage_sign@-2,1", 2), place("chest@-2,-2", 2)]
	check(not stores.has(0) and not others.has(0), "four locked stores, a Handcart, a desk, a sign and the stranger's own chest stand")

	for id in stores:
		items.action(1, Net.ACT_CHEST_LOCK, id, ItemsScript.LOCK_SET, CODE, Vector3.ZERO)
		var uid: int = int(items._items[id]["struct"]["uid"])
		items._chests[uid].add(ingot, 25)
		locked.append(uid)
		check(str(items._items[id]["struct"].get("lock", {}).get("hash", "")) != "", "store %d is locked" % uid)

	items.inventory_of(THIEF).add(items.table.number_of("stone"), 40)
	items.inventory_of(THIEF).add(items.table.number_of("stick"), 20)
	items.report_position(1, Vector3(-15.0, 10.0, -15.0))   # the owner walks away: no grant is near
	check(where() == [100, 0, 0], "100 ingots in the locked stores, none with the stranger")

	for uid in locked:
		snaps[uid] = snap(uid)

	var bad: int = 0
	var pulled: int = 0   # walks that moved the cart while the stranger held it

	var cart: int = others[0]

	for step in ACTIONS:
		var cart_was: Vector3 = items._items[cart]["pos"] if items._items.has(cart) else Vector3.ZERO
		one()
		pulled += 1 if last == "walk" and items._items.has(cart) and (items._items[cart]["pos"] as Vector3).distance_to(cart_was) > 0.3 else 0
		var now: Array = where()
		var changed: Array = locked.filter(func(uid): return snap(uid) != snaps[uid])

		if now != [100, 0, 0] or not changed.is_empty():
			bad += 1

			if bad <= 5:
				print("  ingots [locked, stranger, ground] %s, stores changed %s, after: %s" % [str(now), str(changed), last])

	print("  requests sent: %s" % str(ways))
	print("  walks that pulled the cart: %d" % pulled)
	check(ways.size() >= 17 and pulled > 0, "every kind of request was sent and the stranger pulled the cart")
	check(bad == 0, "the stranger never got an ingot and no locked store changed (%d steps off)" % bad)
	items._dirty = true
	items.save()
	items = make_server()

	for peer in [1, 2]:
		items.peer_connected_hello(peer, KEYS[peer])

	check(where() == [100, 0, 0], "after a restart the ingots are still in the locked stores (%s)" % str(where()))
	print("lock fuzz: %d failures" % failures)
	quit(1 if failures > 0 else 0)
