extends SceneTree

# Random hauling by two players (test audit, 22 Dec 2026, thread "Write tests for untested systems"). test_handcart and
# test_carts_two_players prove each step of a trip in order; nothing mixed the steps at random. Two players, a Handcart and three loaded
# Warehouse crates: ACTIONS requests picked at random: take and let go of the handle, lift a crate on and set it down, walk (the cart
# follows its puller), put into and take from a crate or the cart's own store, drop and pick up, take a crate down, place a
# crate again from the pack. Bad ids and counts are mixed in.
# Checked after every request: for each cargo kind, the total in both packs, every store (crates, the cart) and on the ground is what
# was given (a crate or cart taken down gives back its cargo or keeps it). Checked at the end: a save and restart keeps the totals.
#   godot --headless --path . --script res://src/worldgen/tools/test_cart_fuzz.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Carts := preload("res://src/stream/server_carts.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const DIR := "user://test_cart_fuzz"
const SEED := 2217
const ACTIONS := 2000
const KEYS := {1: "cartfuzz01", 2: "cartfuzz02"}
const CARGO := ["stone", "raw_meat", "plant_fibre", "stick"]

var failures: int = 0
var items
var rng := RandomNumberGenerator.new()
var clock: Array = [1.8e9]
var given: Dictionary = {}   # cargo number -> count
var last: String = ""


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
	s.admin_mode_on = func(_p): return false
	return s


func join() -> void:
	for peer in [1, 2]:
		items.peer_connected_hello(peer, KEYS[peer])
		items.report_position(peer, Vector3(float(peer) * 2.0, 10.0, 0.0))
		items.vitals_of(peer)["weight"] = 2000.0


func of_kind(kinds: Array) -> Array:
	return items._items.keys().filter(func(id): return items._items[id].has("struct") and str(items._items[id]["struct"]["kind"]) in kinds and not items._items[id]["struct"].has("site"))


# {cargo number: count} in both packs, every store and on the ground.
func totals() -> Dictionary:
	var out: Dictionary = {}

	var live: Array = items._items.values().filter(func(it): return it.has("struct") and it["struct"].has("uid")).map(func(it): return int(it["struct"]["uid"]))
	var stores: Array = items._chests.keys().filter(func(uid): return live.has(int(uid))).map(func(uid): return items._chests[uid])   # a store with no world record is lost goods

	for inv in [items.inventory_of(1), items.inventory_of(2)] + stores:
		for slot in inv.slot_count:
			if given.has(inv.numbers[slot]):
				out[inv.numbers[slot]] = int(out.get(inv.numbers[slot], 0)) + inv.counts[slot]

	for id in items._items:
		var it: Dictionary = items._items[id]

		if not it.has("struct") and given.has(int(it.get("number", 0))):
			out[int(it["number"])] = int(out.get(int(it["number"]), 0)) + int(it.get("count", 1))

	return out


# Cargo items in both packs.
func pack_total() -> int:
	var n: int = 0

	for peer in [1, 2]:
		for number in given:
			n += items.inventory_of(peer).count_of(number)

	return n


func pick(kinds: Array) -> int:
	var ids: Array = of_kind(kinds)
	return int(ids[rng.randi_range(0, ids.size() - 1)]) if not ids.is_empty() and rng.randf() < 0.9 else [0, -1, 999999][rng.randi_range(0, 2)]


func stand_by(peer: int, id: int) -> void:
	if items._items.has(id) and rng.randf() < 0.85:
		items.report_position(peer, items._items[id]["pos"] + Vector3(1.0, 0.0, 0.5))


# A walk of a few steps in one direction: the cart this player holds follows.
func walk(peer: int) -> void:
	var here: Vector3 = items._peer_pos[peer]
	var dir: Vector3 = Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)).normalized()

	for k in rng.randi_range(2, 12):
		here += dir * 0.6
		here.x = clampf(here.x, -25.0, 25.0)
		here.z = clampf(here.z, -25.0, 25.0)
		clock[0] += 0.2
		items.report_position(peer, here)


func one(peer: int) -> void:
	var r: float = rng.randf()
	var inv = items.inventory_of(peer)
	var slot: int = rng.randi_range(0, inv.slot_count - 1) if rng.randf() < 0.9 else [-1, 2147483647][rng.randi_range(0, 1)]
	var count: int = rng.randi_range(1, 30) if rng.randf() < 0.85 else [0, -4, 2147483647][rng.randi_range(0, 2)]

	if r < 0.12:
		var cart: int = pick(["handcart"])
		stand_by(peer, cart)
		last = "peer %d grab %d" % [peer, cart]
		items.action(peer, Net.ACT_CART, cart, Carts.OP_GRAB, 0, Vector3.ZERO)
	elif r < 0.17:
		last = "peer %d let go" % peer
		items.action(peer, Net.ACT_CART, 0, Carts.OP_RELEASE, 0, Vector3.ZERO)
	elif r < 0.3:
		var crate: int = pick(["warehouse_crate"])
		stand_by(peer, crate)
		last = "peer %d load %d" % [peer, crate]
		items.action(peer, Net.ACT_CART, crate, Carts.OP_LOAD, 0, Vector3.ZERO)
	elif r < 0.4:
		var crate: int = pick(["warehouse_crate"])
		stand_by(peer, crate)
		last = "peer %d unload %d" % [peer, crate]
		items.action(peer, Net.ACT_CART, crate, Carts.OP_UNLOAD, 0, Vector3.ZERO)
	elif r < 0.55:
		last = "peer %d walks" % peer
		walk(peer)
	elif r < 0.65:
		var store: int = pick(["warehouse_crate", "handcart"])
		stand_by(peer, store)
		var full: Array = range(inv.slot_count).filter(func(k): return given.has(inv.numbers[k]))
		slot = int(full[rng.randi_range(0, full.size() - 1)]) if not full.is_empty() and rng.randf() < 0.8 else slot   # mostly a cargo stack
		last = "peer %d put slot %d into %d" % [peer, slot, store]
		items.action(peer, Net.ACT_CHEST_OPEN, store, 0, 0, Vector3.ZERO)
		items.action(peer, Net.ACT_CHEST_PUT, slot, store, count, Vector3.ZERO)
	elif r < 0.75:
		var store: int = pick(["warehouse_crate", "handcart"])
		stand_by(peer, store)
		last = "peer %d take from %d" % [peer, store]
		items.action(peer, Net.ACT_CHEST_OPEN, store, 0, 0, Vector3.ZERO)
		var box = items._chests.get(int(items._items.get(store, {}).get("struct", {}).get("uid", -1)))
		var from: int = rng.randi_range(-1, 30)

		if box != null and rng.randf() < 0.8:   # mostly a stack that is there
			var full: Array = range(box.slot_count).filter(func(k): return box.numbers[k] != 0)
			from = int(full[rng.randi_range(0, full.size() - 1)]) if not full.is_empty() else from

		items.action(peer, Net.ACT_CHEST_TAKE, from, store, count, Vector3.ZERO)
	elif r < 0.81:
		last = "peer %d drop slot %d" % [peer, slot]
		items.action(peer, Net.ACT_DROP, slot, 0, count, items._peer_pos[peer] + Vector3(0.5, 0.0, 0.5))
	elif r < 0.9:
		var ids: Array = items._items.keys().filter(func(i): return not items._items[i].has("struct") or str(items._items[i]["struct"]["kind"]) != "handcart")   # a loose item or a crate (the cart comes down at the end: it gives back parts, not a Handcart)
		var id: int = int(ids[rng.randi_range(0, ids.size() - 1)]) if not ids.is_empty() else 0
		stand_by(peer, id)
		last = "peer %d picks up / takes down %d (%s)" % [peer, id, str(items._items.get(id, {}).get("struct", {}).get("kind", "loose"))]
		items.action(peer, Net.ACT_PICKUP, id, 0, count, Vector3.ZERO)
	else:
		var at: int = inv.numbers.find(items.table.number_of("handcart"))   # a cart or crate taken down goes back as an item: set it down again

		if at < 0 or (not of_kind(["handcart"]).is_empty() and rng.randf() < 0.5):
			at = inv.numbers.find(items.table.number_of("warehouse_crate"))

		last = "peer %d places slot %d" % [peer, at]
		items.action(peer, Net.ACT_PLACE, at, 0, rng.randi_range(0, 3) * 90, items._peer_pos[peer] + Vector3(0.0, 0.0, 2.0))   # at -1: a bad slot


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.get_environment("FUZZ_SEED") != "" else SEED   # another seed to search by hand
	items = make_server()
	join()
	var cart: int = items.dev_place("handcart@4,3")
	var crates: Array = [items.dev_place("warehouse_crate@6,1"), items.dev_place("warehouse_crate@1,6"), items.dev_place("warehouse_crate@-3,2")]
	check(cart != 0 and not crates.has(0), "a Handcart and three Warehouse crates stand")

	for id in [cart] + crates:
		items._items[id]["struct"]["owner"] = KEYS[1 + crates.find(id) % 2] if id != cart else ""

	for k in CARGO.size():
		var number: int = items.table.number_of(CARGO[k])
		check(number > 0, "item %s exists" % CARGO[k])
		var box = items._chests[int(items._items[crates[k % 3]]["struct"]["uid"])]
		box.add(number, 20)
		items.inventory_of(1 + k % 2).add(number, 20)
		given[number] = 40

	for peer in [1, 2]:
		items.inventory_of(peer).add(items.table.number_of("warehouse_crate"), 1)   # a spare crate to set down (not cargo)

	check(totals() == given, "the cargo is in the crates and the packs")
	var off: int = 0
	var done: Dictionary = {"put": 0, "take": 0, "crate down": 0, "crate set": 0}   # requests that changed something
	var loaded: int = 0   # steps that ended with a crate on the cart
	var moved: int = 0    # walks while pulling that moved the cart
	var travel: float = 0.0   # metres the cart rolled in all

	for step in ACTIONS:
		var standing: Array = of_kind(["handcart"])   # a cart taken down and set again is a new world id
		cart = int(standing[0]) if not standing.is_empty() else 0
		var cart_was: Vector3 = items._items[cart]["pos"] if items._items.has(cart) else Vector3.ZERO
		var packs_before: int = pack_total()
		var crates_before: int = of_kind(["warehouse_crate"]).size()
		one(1 + (step % 2) if rng.randf() < 0.7 else rng.randi_range(1, 2))
		var crates_now: int = of_kind(["warehouse_crate"]).size()

		for what in ["put", "take"]:
			done[what] += 1 if last.contains(" %s " % what) and pack_total() != packs_before else 0

		done["crate down"] += 1 if crates_now < crates_before else 0
		done["crate set"] += 1 if crates_now > crates_before else 0

		if items._items.has(cart):
			loaded += 1 if of_kind(["warehouse_crate"]).any(func(id): return int(items._items[id]["struct"].get("on", 0)) == int(items._items[cart]["struct"].get("uid", -1))) else 0
			var rolled: float = (items._items[cart]["pos"] as Vector3).distance_to(cart_was)
			moved += 1 if last.contains("walks") and rolled > 0.3 else 0
			travel += rolled if last.contains("walks") else 0.0

		var now: Dictionary = totals()

		if now != given:
			off += 1

			if off <= 5:
				print("  totals %s (given %s) after: %s" % [str(now), str(given), last])

	print("  steps with a crate on the cart: %d; walks that pulled the cart: %d; the cart rolled %.1f m" % [loaded, moved, travel])
	print("  requests that did something: %s" % str(done))
	check(loaded > floori(ACTIONS / 20.0) and moved >= 10 and done["put"] >= 20 and done["take"] >= 20 and done["crate set"] > 0, "crates rode the cart, the cart was pulled, goods went in and out, a spare crate was set down")
	check(off == 0, "no request made or lost cargo (%d steps off)" % off)

	var carts: Array = of_kind(["handcart"])
	check(carts.size() == 1, "the cart still stands")

	if carts.size() == 1:   # take the cart down, loaded or not: crates on it are set down whole, its own store comes back
		items.action(1, Net.ACT_CART, 0, Carts.OP_RELEASE, 0, Vector3.ZERO)
		items.action(2, Net.ACT_CART, 0, Carts.OP_RELEASE, 0, Vector3.ZERO)
		var owner: int = 2 if str(items._items[carts[0]]["struct"].get("owner", "")) == KEYS[2] else 1   # the first to use an unowned cart owns it
		items.inventory_of(owner).trim()
		items.report_position(owner, items._items[carts[0]]["pos"] + Vector3(1.0, 0.0, 0.5))
		items.action(owner, Net.ACT_PICKUP, int(carts[0]), 0, 1, Vector3.ZERO)
		check(not items._items.has(carts[0]), "the cart's owner takes it down")
		check(totals() == given, "taking the cart down keeps the cargo (%s)" % str(totals()))

	var end: Dictionary = totals()
	items._dirty = true
	items.save()
	items = make_server()
	join()
	check(totals() == end, "a restart keeps the cargo totals (%s, was %s)" % [str(totals()), str(end)])
	print("cart fuzz: %d failures" % failures)
	quit(1 if failures > 0 else 0)
