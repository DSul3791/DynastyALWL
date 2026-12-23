extends SceneTree

# Random use of worn bags by two players (test audit, 22 Dec 2026, thread "Write tests for untested systems"). test_carrying proves each bag step
# in order; nothing mixed them at random. Each player has a Hide - Quiver, a Leather - Quiver, a Leather - Satchel, a Belt pouch, a Leather belt,
# arrows and small goods; a chest stands between them. ACTIONS requests picked at random, with good and bad arguments: wear and take off any pack
# slot or worn position, open a worn bag or the chest, put into and take from it, move inside it, Take all and Store all, move and split pack
# stacks, drop and pick up (a bag on the ground keeps its contents).
# Checked after every request: for each tracked item, the total in both packs, everything worn, every bag (worn, in a pack, in the chest or on the
# ground), the chest and the ground is what was given. Checked at the end: a save and restart keeps the totals.
#   godot --headless --path . --script res://src/worldgen/tools/test_bag_fuzz.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const DIR := "user://test_bag_fuzz"
const SEED := 985
const ACTIONS := 3000
const KEYS := {1: "bagfuzz01", 2: "bagfuzz02"}
const GEAR := ["quiver", "leather_quiver", "leather_satchel", "belt_pouch", "leather_belt"]
const GOODS := {"wooden_arrow": 70, "stone_arrow": 30, "plant_fibre": 40, "stone": 20}

var failures: int = 0
var items
var rng := RandomNumberGenerator.new()
var given: Dictionary = {}   # number -> count
var last: String = ""
var ways: Dictionary = {}    # request name -> times it changed something tracked or a bag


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
	s.send_craft_stock = func(_p, _n, _c): pass
	s.send_craft_queue = func(_p, _e, _l): pass
	s.send_favourites = func(_p, _f): pass
	s.send_bulk_done = func(_p, _k, _s, _c, _i): pass
	s.send_worn = func(_p, _n, _i): pass
	s.ground_height = func(_x, _z): return 10.0
	s.setup(ItemTableScript.load_default(), DIR)
	s.admin_mode_on = func(_p): return false
	return s


func join() -> void:
	for peer in [1, 2]:
		items.peer_connected_hello(peer, KEYS[peer])
		items.report_position(peer, Vector3(float(peer), 10.0, 0.0))
		items.vitals_of(peer)["weight"] = 2000.0


static func rows_add(out: Dictionary, rows: Array) -> void:
	for row in rows:
		if row is Array and (row as Array).size() >= 2 and int(row[0]) != 0:
			out[int(row[0])] = int(out.get(int(row[0]), 0)) + int(row[1])


func store_add(out: Dictionary, inv) -> void:
	for slot in inv.slot_count:
		if inv.numbers[slot] != 0:
			out[inv.numbers[slot]] = int(out.get(inv.numbers[slot], 0)) + inv.counts[slot]
			rows_add(out, inv.inst_of(slot).get("bag", []))


# {number: count} of every tracked item anywhere: packs, worn pieces and their bags, the chest, the ground (with bags lying there).
func totals() -> Dictionary:
	var out: Dictionary = {}

	for key in items._inventories:
		store_add(out, items._inventories[key])

	for key in items._characters:
		for raw in items._characters[key].get("worn", []):
			if raw is Array and (raw as Array).size() > 3:
				out[int(raw[0])] = int(out.get(int(raw[0]), 0)) + (1 if int(raw[0]) != 0 else 0)

				if raw[3] is Dictionary:
					rows_add(out, raw[3].get("bag", []))

	for uid in items._chests:
		store_add(out, items._chests[uid])

	for id in items._items:
		var it: Dictionary = items._items[id]

		if it.has("number") and not it.has("struct"):
			out[int(it["number"])] = int(out.get(int(it["number"]), 0)) + int(it.get("count", 1))

			if it.get("inst", {}) is Dictionary:
				rows_add(out, it.get("inst", {}).get("bag", []))

	var kept: Dictionary = {}

	for number in given:
		kept[number] = int(out.get(number, 0))

	return kept


# The chest, a worn bag of this player (mostly one that is worn now) or a bad id.
func container(peer: int, chest: int) -> int:
	var places: Array = items._worn_places()
	var bags: Array = []
	var worn: Array = items._characters[KEYS[peer]].get("worn", [])

	for at in worn.size():
		if worn[at] is Array and int(worn[at][0]) != 0 and items.table.entry(items.table.id_of(int(worn[at][0]))).get("bag_slots", 0) > 0:
			bags.append(-1 - at)

	if rng.randf() < 0.3:
		return chest

	if not bags.is_empty() and rng.randf() < 0.85:
		return int(bags[rng.randi_range(0, bags.size() - 1)])

	return -1 - rng.randi_range(0, places.size() - 1) if rng.randf() < 0.9 else [0, 999999, -1000][rng.randi_range(0, 2)]


# A pack slot: mostly one holding something, else any or a bad one.
func pack_slot(inv) -> int:
	var full: Array = range(inv.slot_count).filter(func(k): return inv.numbers[k] != 0)

	if not full.is_empty() and rng.randf() < 0.75:
		return int(full[rng.randi_range(0, full.size() - 1)])

	return rng.randi_range(0, inv.slot_count - 1) if rng.randf() < 0.9 else [-1, 2147483647][rng.randi_range(0, 1)]


func one(peer: int, chest: int) -> String:
	var inv = items.inventory_of(peer)
	var slot: int = pack_slot(inv)
	var count: int = rng.randi_range(1, 30) if rng.randf() < 0.85 else [0, -2, 2147483647][rng.randi_range(0, 2)]
	var r: int = rng.randi_range(0, 11)
	var id: int = container(peer, chest)

	if items._items.has(chest):
		items.report_position(peer, items._items[chest]["pos"] + Vector3(float(peer) - 1.5, 0.0, 0.6))

	match r:
		0:
			items.action(peer, Net.ACT_WEAR, slot, 0, 0, Vector3.ZERO)
			return "wear"
		1:
			items.action(peer, Net.ACT_UNWEAR, rng.randi_range(-1, items._worn_places().size()), 0, 0, Vector3.ZERO)
			return "take off"
		2:
			items.action(peer, Net.ACT_CHEST_OPEN, id, 0, 0, Vector3.ZERO)
			items.action(peer, Net.ACT_CHEST_PUT, slot, id, count, Vector3(float(rng.randi_range(0, 4)), 0.0, 0.0))
			return "put"
		3:
			items.action(peer, Net.ACT_CHEST_OPEN, id, 0, 0, Vector3.ZERO)
			items.action(peer, Net.ACT_CHEST_TAKE, rng.randi_range(-1, 20), id, count, Vector3.ZERO)
			return "take"
		4:
			items.action(peer, Net.ACT_CHEST_OPEN, id, 0, 0, Vector3.ZERO)
			items.action(peer, Net.ACT_CHEST_MOVE, rng.randi_range(-1, 20), id, rng.randi_range(-1, 20), Vector3.ZERO)
			return "move in store"
		5:
			items.action(peer, Net.ACT_CHEST_OPEN, id, 0, 0, Vector3.ZERO)
			items.action(peer, Net.ACT_BULK, rng.randi_range(0, 1), 0, 0, Vector3.ZERO)
			return "take all / store all"
		6:
			items.action(peer, Net.ACT_MOVE, slot, rng.randi_range(-1, inv.slot_count), 0, Vector3.ZERO)
			return "move"
		7:
			items.action(peer, Net.ACT_SPLIT, slot, rng.randi_range(-1, inv.slot_count), count, Vector3.ZERO)
			return "split"
		8:
			items.action(peer, Net.ACT_DROP, slot, 0, count, items._peer_pos[peer] + Vector3(0.3, 0.0, 0.3))
			return "drop"
		9:
			var loose: Array = items._items.keys().filter(func(i): return not items._items[i].has("struct"))

			if loose.is_empty():
				return "pick up"

			var pick: int = int(loose[rng.randi_range(0, loose.size() - 1)])
			items.report_position(peer, items._items[pick]["pos"] + Vector3(0.5, 0.0, 0.0))
			items.action(peer, Net.ACT_PICKUP, pick, 0, count, Vector3.ZERO)
			return "pick up"
		10:
			items.action(peer, Net.ACT_FAVOURITE, slot, rng.randi_range(0, 1), 0, Vector3.ZERO)
			return "favourite"
		_:
			items.action(peer, Net.ACT_CHEST_CLOSE, id, 0, 0, Vector3.ZERO)
			return "close"


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.get_environment("FUZZ_SEED") != "" else SEED   # another seed to search by hand
	items = make_server()
	join()
	var chest: int = items.dev_place("chest@2,1")
	check(chest != 0, "a chest stands")

	for peer in [1, 2]:
		var inv = items.inventory_of(peer)

		for id in GEAR:
			var number: int = items.table.number_of(id)
			check(number > 0, "item %s exists" % id)
			inv.add(number, 1)
			given[number] = int(given.get(number, 0)) + 1

		for id in GOODS:
			var number: int = items.table.number_of(id)
			check(number > 0, "item %s exists" % id)
			inv.add(number, GOODS[id])
			given[number] = int(given.get(number, 0)) + GOODS[id]

	check(totals() == given, "the gear and goods are in the packs")
	var worn_bags: int = 0     # steps that ended with a bag worn and holding something
	var ground_bags: int = 0   # steps that ended with a full bag on the ground or in the chest
	var off: int = 0

	for step in ACTIONS:
		var peer: int = rng.randi_range(1, 2)
		var before: Dictionary = totals()
		var what: String = one(peer, chest)
		last = "peer %d %s" % [peer, what]
		var now: Dictionary = totals()

		for key in KEYS:
			for raw in items._characters[KEYS[key]].get("worn", []):
				worn_bags += 1 if raw is Array and (raw as Array).size() > 3 and raw[3] is Dictionary and not (raw[3].get("bag", []) as Array).is_empty() else 0

		for id in items._items:
			ground_bags += 1 if items._items[id].get("inst", {}) is Dictionary and not (items._items[id].get("inst", {}).get("bag", []) as Array).is_empty() else 0

		for slot in items._chests[int(items._items[chest]["struct"]["uid"])].slot_count:
			ground_bags += 1 if not (items._chests[int(items._items[chest]["struct"]["uid"])].inst_of(slot).get("bag", []) as Array).is_empty() else 0

		if now != given:
			off += 1

			if off <= 5:
				print("  totals %s (given %s, before %s) after: %s" % [str(now), str(given), str(before), last])

	print("  steps x players with a filled bag worn: %d; filled bags lying or stored: %d" % [worn_bags, ground_bags])
	check(worn_bags > ACTIONS and ground_bags > 50, "bags were filled, worn, dropped and stored (the run did something)")
	check(off == 0, "no request made or lost an item (%d steps off)" % off)
	var end: Dictionary = totals()
	items._dirty = true
	items.save()
	items = make_server()
	join()
	check(totals() == end, "a restart keeps the totals (%s, was %s)" % [str(totals()), str(end)])
	print("bag fuzz: %d failures" % failures)
	quit(1 if failures > 0 else 0)
