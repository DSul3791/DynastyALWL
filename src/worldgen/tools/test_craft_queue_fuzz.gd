extends SceneTree

# Random and hostile crafting queue requests to the real server (test audit, 22 Dec 2026, thread "Write tests for untested systems").
# The crafting tests queue and cancel in a planned order; nothing sent the queue a random mix of queue, cancel and time passing from two
# players at once, with bad arguments. Two players with fibre, sticks and stone send ACTIONS requests picked at random: queue one of the
# hand recipes made from those (twine, rope two ways, the stone tools, a torch, a spear, a shovel; a stone axe or rope with no twine queues
# its twine first as a chain), cancel a queue line (a chain's part takes its waiting craft with it), let crafting time pass, drop and pick up.
# Bad recipe numbers, variants, counts and line numbers are mixed in.
# Everything is counted in its raw materials (BASE: a twine is 3 fibre, a stone axe 2 stones, 1 stick and 6 fibre), so a finished craft
# changes no total. Checked after every request: the raw totals in both packs and on the ground never rise (what a queue line holds is out
# of the packs, so a total may fall). Checked at the end, after every line is cancelled: the totals are what was given, so no cancel
# refunded more or less than the line took, and nothing was made or lost.
#   godot --headless --path . --script res://src/worldgen/tools/test_craft_queue_fuzz.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const CraftHand := preload("res://src/worldgen/tools/craft_hand.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const DIR := "user://test_craft_queue_fuzz"
const SEED := 2215
const ACTIONS := 1500
const KEYS := {1: "craftfuzz01", 2: "craftfuzz02"}
const GIVES := [["plant_fibre", 300], ["stick", 60], ["stone", 60]]
const RECIPES := ["twine", "stone_axe", "wooden_spear", "stone_knife", "torch", "wooden_shovel", "rope", "stone_pickaxe", "fibre_rope"]
# Each item in raw materials [fibre, stick, stone], as recipes.json makes it.
const BASE := {
	"plant_fibre": [1, 0, 0], "stick": [0, 1, 0], "stone": [0, 0, 1], "twine": [3, 0, 0], "rope": [12, 0, 0],
	"stone_axe": [6, 1, 2], "wooden_spear": [0, 1, 0], "stone_knife": [0, 1, 1], "torch": [4, 1, 0], "wooden_shovel": [0, 2, 0],
	"stone_pickaxe": [6, 2, 3],
}

var failures: int = 0
var items
var rng := RandomNumberGenerator.new()
var recipe_numbers: Array = []
var last: String = ""
var unknown: Dictionary = {}   # item ids found in a pack that BASE does not know (the count would be wrong)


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
	s.send_craft_stock = func(_p, _n, _c): pass
	s.ground_height = func(_x, _z): return 10.0
	s.setup(ItemTableScript.load_default(), DIR)
	s.admin_mode_on = func(_p): return false
	s.admin_ok = func(_p): return false   # players, not admins: no instant craft, no free craft
	return s


func add(into: Array, id: String, count: int) -> void:
	if not BASE.has(id):
		unknown[id] = true
		return

	for k in 3:
		into[k] += int(BASE[id][k]) * count


# [fibre, stick, stone] in both packs and on the ground.
func totals() -> Array:
	var out: Array = [0, 0, 0]

	for peer in [1, 2]:
		var inv = items.inventory_of(peer)

		for slot in inv.slot_count:
			if inv.numbers[slot] != 0:
				add(out, items.table.id_of(inv.numbers[slot]), inv.counts[slot])

	for id in items._items:
		var it: Dictionary = items._items[id]

		if not it.has("struct") and it.has("number"):
			add(out, items.table.id_of(int(it["number"])), int(it.get("count", 1)))

	return out


func queue_size(peer: int) -> int:
	var queue: Dictionary = items._queue_of(peer)
	return 0 if queue.is_empty() else (queue["entries"] as Array).size()


func one(peer: int) -> void:
	var r: float = rng.randf()
	items._last_queue_act.clear()   # the server ignores queue requests closer than 100 ms apart (QUEUE_ACT_GAP_MS); a player clicks slower

	if r < 0.4:
		var number: int = recipe_numbers[rng.randi_range(0, recipe_numbers.size() - 1)] if rng.randf() < 0.9 else [0, -1, 999999][rng.randi_range(0, 2)]
		var count: int = rng.randi_range(1, 4) if rng.randf() < 0.85 else [0, -3, 99, 2147483647][rng.randi_range(0, 3)]
		var variant: int = 0 if rng.randf() < 0.9 else [1, 2, 5, 6, -1][rng.randi_range(0, 4)]
		var at: Vector3 = CraftHand.at(items, peer, number) if number > 0 else Vector3.ZERO
		last = "peer %d queue recipe %d count %d variant %d" % [peer, number, count, variant]
		items.action(peer, Net.ACT_CRAFT_QUEUE, number, variant, count, at)
	elif r < 0.65:
		var line: int = rng.randi_range(0, maxi(queue_size(peer) - 1, 0)) if rng.randf() < 0.85 else [-1, 50, 2147483647][rng.randi_range(0, 2)]
		last = "peer %d cancel line %d of %d" % [peer, line, queue_size(peer)]
		items.action(peer, Net.ACT_CRAFT_CANCEL, line, 0, 0, Vector3.ZERO)
	elif r < 0.9:
		var spent: float = rng.randf_range(0.25, 6.0)
		last = "%.2f s of crafting time" % spent

		for t in ceili(spent / 0.25):
			items._craft_tick(0.25)
	elif r < 0.96:
		var inv = items.inventory_of(peer)
		var slot: int = rng.randi_range(0, inv.slot_count - 1)
		last = "peer %d drop slot %d" % [peer, slot]
		items.action(peer, Net.ACT_DROP, slot, 0, rng.randi_range(1, 30), items._peer_pos[peer] + Vector3(0.5, 0.0, 0.5))
	else:
		var loose: Array = items._items.keys().filter(func(id): return not items._items[id].has("struct"))

		if not loose.is_empty():
			var id: int = int(loose[rng.randi_range(0, loose.size() - 1)])
			last = "peer %d pick up %d" % [peer, id]
			items.action(peer, Net.ACT_PICKUP, id, 0, 999, Vector3.ZERO)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.get_environment("FUZZ_SEED") != "" else SEED   # another seed to search by hand
	items = make_server()

	for peer in [1, 2]:
		items.peer_connected_hello(peer, KEYS[peer])
		items.report_position(peer, Vector3(float(peer) * 2.0, 10.0, 0.0))
		items.vitals_of(peer)["weight"] = 2000.0

		for pair in GIVES:
			items.inventory_of(peer).add(items.table.number_of(str(pair[0])), floori(float(pair[1]) / 2.0))

	for id in RECIPES:
		var number: int = 0

		for n in items.recipes.makers_of(items.table.number_of(id if id != "fibre_rope" else "rope")):
			if str(items.recipes.recipe(int(n)).get("id", "")) == id or (id == "fibre_rope" and int(items.recipes.recipe(int(n))["needs"][0][0]) == items.table.number_of("plant_fibre")):
				number = int(n)

		check(number > 0, "recipe %s exists" % id)
		recipe_numbers.append(number)

	var given: Array = totals()
	check(given == [300, 60, 60], "the players hold 300 fibre, 60 sticks and 60 stones (%s)" % str(given))
	var rose: int = 0
	var queued_most: int = 0
	var made: Dictionary = {}   # item id -> how many crafts finished (seen as a count rising in a pack)

	for step in ACTIONS:
		var packs_was: Dictionary = {}

		for peer in [1, 2]:
			for id in BASE:
				packs_was[id] = int(packs_was.get(id, 0)) + items.inventory_of(peer).count_of(items.table.number_of(str(id)))

		one(1 + (step % 2))
		queued_most = maxi(queued_most, queue_size(1) + queue_size(2))
		var now: Array = totals()

		for id in ["twine", "stone_axe", "stone_knife", "torch", "rope", "stone_pickaxe", "wooden_spear", "wooden_shovel"]:
			var have: int = items.inventory_of(1).count_of(items.table.number_of(id)) + items.inventory_of(2).count_of(items.table.number_of(id))

			if have > int(packs_was.get(id, 0)) and last.contains("crafting time"):
				made[id] = int(made.get(id, 0)) + 1

		for k in 3:
			if int(now[k]) > int(given[k]):
				rose += 1

				if rose <= 5:
					print("  %s rose to %d (given %d) after: %s" % [["fibre", "sticks", "stone"][k], int(now[k]), int(given[k]), last])

	print("  most queue lines at once: %d; crafts finished by kind: %s" % [queued_most, str(made)])
	check(queued_most >= 4 and made.size() >= 3, "the players queued crafts and some finished (the run did something)")
	check(rose == 0, "no request made raw materials (%d steps where a total rose)" % rose)
	check(unknown.is_empty(), "every item that turned up is counted in its raw materials (%s)" % str(unknown.keys()))

	# Cancel every line left: each is refunded what it took.
	for peer in [1, 2]:
		for k in 40:
			if queue_size(peer) == 0:
				break

			items._last_queue_act.clear()
			items.action(peer, Net.ACT_CRAFT_CANCEL, 0, 0, 0, Vector3.ZERO)

		check(queue_size(peer) == 0, "player %d's queue is empty after cancelling every line" % peer)

	var end: Array = totals()
	check(end == given, "after every cancel the raw totals are what was given: fibre %d/%d, sticks %d/%d, stone %d/%d" % [int(end[0]), int(given[0]), int(end[1]), int(given[1]), int(end[2]), int(given[2])])
	print("craft queue fuzz: %d failures" % failures)
	quit(1 if failures > 0 else 0)
