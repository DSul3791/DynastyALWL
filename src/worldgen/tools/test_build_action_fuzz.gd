extends SceneTree

# Random building requests to the real server (test audit, 22 Dec 2026, thread "Write tests for untested systems"). test_blueprints proves
# each step once in order; nothing sent the steps mixed, by two players at once, with stores in use. Two players with a hammer and building
# materials send ACTIONS requests picked at random: place a hammer blueprint (cheap pieces, some of them stores), hammer a site or a piece,
# take a piece or a loose item, open a store and put in, take out or Take all, drop and move pack slots. Bad arguments are mixed in.
# Checked after every request: for each material, the total in both packs, every store and on the ground never rises above what was given
# (materials inside a standing piece are not counted, so this catches a dupe larger than what the pieces hold; the end check catches the rest). Checked at the end: every piece is emptied and taken
# down, and then each total is what was given, with no store left behind whose piece is gone: no material made or lost, by a store taken
# down full, a blueprint site's store (FINDINGS F2) or anything else.
# A SCRIPT ERROR (a bad argument that crashes a handler) makes the run red in tools/run_one_test.sh.
#   godot --headless --path . --script res://src/worldgen/tools/test_build_action_fuzz.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const HeldTool := preload("res://src/worldgen/tools/held_tool.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const DIR := "user://test_build_action_fuzz"
const SEED := 2213
const ACTIONS := 2500
const HOME := Vector3(300.0, 10.0, 300.0)
const GIVES := [["lumber", 80], ["copper_nails", 200], ["stick", 120], ["twine", 60], ["stone", 160], ["clay", 60], ["thatch", 100]]
# Cheap hammer pieces whose cost is all in GIVES: stores, a fence, a sign, a pillar, a foundation, stations.
const PIECES := ["wicker_basket", "wooden_crate", "storage_jar", "thatch_fence", "log_fence", "sign", "thatch_pillar", "foundation_section", "quern", "drying_rack", "wooden_trough", "preserving_jar"]
const KEYS := {1: "buildfuzz01", 2: "buildfuzz02"}

var failures: int = 0
var items
var rng := RandomNumberGenerator.new()
var given: Dictionary = {}    # number -> count given (the hammers are not counted)
var pieces: Array = []        # blueprint numbers of PIECES
var last: String = ""
var said: Dictionary = {}   # what the server told the players, and how often (printed at the end)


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
	s.send_notice = func(_p, t): said[str(t)] = int(said.get(str(t), 0)) + 1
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


func home_of(peer: int) -> Vector3:
	return HOME + Vector3(float(peer) * 1.5, 0.0, 0.0)


func add_inv(inv, into: Dictionary) -> void:
	for slot in inv.slot_count:
		if inv.numbers[slot] != 0:
			into[inv.numbers[slot]] = int(into.get(inv.numbers[slot], 0)) + inv.counts[slot]

		var bag: Variant = inv.inst_of(slot).get("bag", [])

		if typeof(bag) == TYPE_ARRAY:
			for row in bag:
				if typeof(row) == TYPE_ARRAY and row.size() >= 2:
					into[int(row[0])] = int(into.get(int(row[0]), 0)) + int(row[1])


# Each material's total in both packs, every store and on the ground (not inside a standing piece).
func totals() -> Dictionary:
	var out: Dictionary = {}

	for peer in [1, 2]:
		add_inv(items.inventory_of(peer), out)

	for uid in items._chests:
		add_inv(items._chests[uid], out)

	for id in items._items:
		var it: Dictionary = items._items[id]

		if not it.has("struct") and it.has("number"):
			out[int(it["number"])] = int(out.get(int(it["number"]), 0)) + int(it.get("count", 1))

	return out


func structs() -> Array:
	return items._items.keys().filter(func(id): return items._items[id].has("struct"))


func pick_id() -> int:
	var r: float = rng.randf()
	var built: Array = structs()

	if r < 0.6 and not built.is_empty():
		return int(built[rng.randi_range(0, built.size() - 1)])

	var ids: Array = items._items.keys()

	if r < 0.9 and not ids.is_empty():
		return int(ids[rng.randi_range(0, ids.size() - 1)])

	return [0, -1, 999999][rng.randi_range(0, 2)]


# A pack slot; mostly not the hammer's and the knife's (slots 0 and 1): a player keeps the tools in hand while building.
func pick_slot(peer: int) -> int:
	var n: int = items.inventory_of(peer).slot_count
	var r: float = rng.randf()

	if r < 0.97:
		return rng.randi_range(2, n - 1)

	return rng.randi_range(0, 1) if r < 0.985 else [-1, n, 2147483647][rng.randi_range(0, 2)]


# Most of the time the player walks up to the piece first, as a player does; else the request comes from where they stand.
func walk_to(peer: int, id: int) -> void:
	if items._items.has(id) and rng.randf() < 0.75:
		var spot: Vector3 = items._items[id]["pos"]
		items.report_position(peer, Vector3(spot.x + rng.randf_range(-1.2, 1.2), 10.0, spot.z - 1.2))
	elif rng.randf() < 0.3:
		items.report_position(peer, home_of(peer))


# The player takes the hammer and knife back into the hand bar when a random move put them away (as a player would before building).
func ensure_tools(peer: int) -> void:
	var inv = items.inventory_of(peer)

	for pair in [["stone_hammer", 0], ["stone_knife", 1]]:
		var at: int = inv.numbers.find(items.table.number_of(str(pair[0])))

		if at >= 0 and at != int(pair[1]):
			inv.move(at, int(pair[1]))


func one(peer: int) -> void:
	if rng.randf() < 0.9:
		ensure_tools(peer)

	var r: float = rng.randf()
	var at: Vector3 = (items._peer_pos[peer] as Vector3) + Vector3(rng.randf_range(-2.0, 2.0), 0.0, rng.randf_range(1.5, 3.0))
	var kind: int = Net.ACT_MOVE
	var a: int = 0
	var b: int = 0
	var count: int = rng.randi_range(1, 40)

	if r < 0.22:
		kind = Net.ACT_PLACE_BLUEPRINT
		a = pieces[rng.randi_range(0, pieces.size() - 1)] if rng.randf() < 0.9 else rng.randi_range(-1, 100000)
		count = rng.randi_range(0, 3) * 90
		b = 0 if rng.randf() < 0.8 else [1, -1, 65536][rng.randi_range(0, 2)]
	elif r < 0.37:
		kind = Net.ACT_REPAIR_STRUCT   # a hammer blow: a site gets its materials and stands
		a = pick_id()
		walk_to(peer, a)
		b = HeldTool.slot_of(items, "hammer", peer) + 1 if rng.randf() < 0.9 else rng.randi_range(-1, 40)
	elif r < 0.5:
		kind = Net.ACT_PICKUP          # take a piece down, or a loose item
		a = pick_id()
		walk_to(peer, a)
	elif r < 0.6:
		kind = Net.ACT_CHEST_OPEN
		a = pick_id()
		walk_to(peer, a)
	elif r < 0.7:
		kind = Net.ACT_CHEST_PUT
		a = pick_slot(peer)
		b = pick_id()
		walk_to(peer, b)
	elif r < 0.78:
		kind = Net.ACT_CHEST_TAKE
		a = rng.randi_range(-1, 40)
		b = pick_id()
	elif r < 0.84:
		kind = Net.ACT_BULK
		a = rng.randi_range(0, 4)
		at = home_of(peer) + Vector3(0.0, 0.0, -1.0)
	elif r < 0.92:
		kind = Net.ACT_DROP
		a = pick_slot(peer)
	else:
		kind = Net.ACT_MOVE
		a = pick_slot(peer)
		b = pick_slot(peer)

	last = "peer %d kind %d a %d b %d count %d at %s" % [peer, kind, a, b, count, str(at)]
	items.action(peer, kind, a, b, count, at)


func join() -> void:
	for peer in [1, 2]:
		items.peer_connected_hello(peer, KEYS[peer])
		items.report_position(peer, home_of(peer))
		items.vitals_of(peer)["weight"] = 2000.0


# Every piece emptied (Take all) and taken down, and every loose item picked up, by player 1 standing beside it. Rounds until none is left.
func clear_all() -> void:
	for pass_n in 6:
		var left: Array = items._items.keys()

		if left.is_empty():
			return

		for id in left:
			if not items._items.has(id):
				continue

			var it: Dictionary = items._items[id]
			var by: int = 2 if str(it.get("struct", {}).get("owner", "")) == KEYS[2] or str(it.get("struct", {}).get("by", "")) == KEYS[2] else 1
			by = by if pass_n % 2 == 0 else 3 - by   # the builder takes it down; every other round the other player tries
			ensure_tools(by)
			items.report_position(by, it["pos"] + Vector3(1.0, 0.0, 0.0))

			if it.has("struct"):
				items.action(by, Net.ACT_CHEST_OPEN, id, 0, 0, Vector3.ZERO)
				items.action(by, Net.ACT_BULK, 0, 0, 0, Vector3.ZERO)   # Take all
				items.action(by, Net.ACT_CHEST_CLOSE, 0, 0, 0, Vector3.ZERO)

			items.action(by, Net.ACT_PICKUP, id, 0, 2147483647, Vector3.ZERO)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.get_environment("FUZZ_SEED") != "" else SEED   # another seed to search by hand
	items = make_server()
	join()

	for peer in [1, 2]:
		var inv = items.inventory_of(peer)
		inv.add(items.table.number_of("stone_hammer"), 1)
		inv.move(inv.numbers.find(items.table.number_of("stone_hammer")), 0)   # on the hotbar, as a player holds it
		inv.add(items.table.number_of("stone_knife"), 1)
		inv.move(inv.numbers.find(items.table.number_of("stone_knife")), 1)   # the knife builds the Wicker basket

	check(HeldTool.slot_of(items, "hammer", 1) == 0 and HeldTool.slot_of(items, "hammer", 2) == 0, "each player has a hammer on the hotbar")
	check(HeldTool.slot_of(items, "knife", 1) == 1, "and a knife")

	for pair in GIVES:
		var number: int = items.table.number_of(str(pair[0]))
		check(number > 0, "item %s exists" % pair[0])
		var half: int = floori(float(pair[1]) / 2.0)
		items.inventory_of(1).add(number, int(pair[1]) - half)
		items.inventory_of(2).add(number, half)
		given[number] = int(pair[1])

	for id in PIECES:
		var found: int = 0

		for n in items._blueprints:
			if str(items._blueprints[n].get("id", "")) == id:
				found = int(n)

		check(found > 0, "blueprint %s exists" % id)
		pieces.append(found)

	var made: int = 0
	var placed: int = 0
	var stood: int = 0   # steps that ended with a piece standing (a site or built)
	var stored: int = 0  # steps that ended with goods in a store

	for step in ACTIONS:
		var before: int = structs().size()
		one(1 + (step % 2))
		placed += 1 if structs().size() > before else 0
		stood += 1 if structs().any(func(id): return not items._items[id]["struct"].has("site")) else 0
		var now: Dictionary = totals()
		stored += 1 if items._chests.values().any(func(box): return not box.is_empty()) else 0

		for number in now:
			if given.has(number) and int(now[number]) > int(given[number]):
				made += 1

				if made <= 5:
					print("  %s rose to %d (given %d) after: %s" % [items.table.id_of(int(number)), int(now[number]), int(given[number]), last])

	print("  pieces placed: %d; steps with a built piece standing: %d" % [placed, stood])
	check(placed > floori(ACTIONS / 40.0) and stood > floori(ACTIONS / 10.0), "the requests placed and built pieces (the run did something)")
	print("  steps with goods in a store: %d" % stored)
	check(stored > floori(ACTIONS / 20.0), "the players kept goods in the stores they built (the stores were in use)")
	check(made == 0, "no request made a material (%d steps where a total rose)" % made)

	clear_all()
	check(structs().is_empty(), "every piece is taken down at the end (%d left)" % structs().size())
	check(items._chests.is_empty(), "no store is left behind with no piece (%d left)" % items._chests.size())
	var end: Dictionary = totals()

	for number in given:
		check(int(end.get(number, 0)) == int(given[number]), "%s: nothing made or lost, %d of %d" % [items.table.id_of(number), int(end.get(number, 0)), int(given[number])])

	var lines: Array = said.keys()
	lines.sort_custom(func(x, y): return int(said[x]) > int(said[y]))

	for line in lines.slice(0, 12):
		print("  said %dx: %s" % [int(said[line]), str(line).left(120)])

	print("build action fuzz: %d failures" % failures)
	quit(1 if failures > 0 else 0)
