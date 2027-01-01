extends SceneTree

# Auto-make the missing part (Dave 25 Oct, Tyler's limits): pick the stone axe with fibre but no twine and the twine is queued first.
#   godot --headless --path . --script res://src/worldgen/tools/test_auto_craft.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const Planner := preload("res://src/shared/craft_planner.gd")
const CraftHand := preload("res://src/worldgen/tools/craft_hand.gd")   # the hand slot a craft holds its tool in (protocol 126)

var failures: int = 0
var items
var table


class FakeRecipes extends RefCounted:
	var rows: Dictionary = {}

	func numbers() -> Array:
		var out: Array = rows.keys()
		out.sort()
		return out

	func recipe(number: int) -> Dictionary:
		return rows.get(number, {})

	func makers_of(item: int) -> Array:   # as RecipeTable.makers_of: every recipe that makes the item, in number order
		return numbers().filter(func(n): return int(rows[n]["gives"][0]) == item)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make(dir: String):
	var made = ItemsScript.new()
	made.send_full = func(_p, _b): pass
	made.send_slots = func(_p, _b): pass
	made.send_world_items = func(_p, _a, _r): pass
	made.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	made.ground_height = func(_x, _z): return 10.0
	made.setup(ItemTableScript.load_default(), dir)
	made._goals_loaded = true   # no goals here: a goal's own reward (coins) would change the amounts this test checks; test_goals covers goals (protocol 119 lifted the `after` lock)
	return made


func fresh(dir: String):
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var made = make(dir)
	made.peer_connected_hello(1, "autocraftkey1")
	made.report_position(1, Vector3(100.0, 10.0, 100.0))
	made.vitals_of(1)["weight"] = 120.0
	return made


func count(it, id: String) -> int:
	return it.inventory_of(1).count_of(it.table.number_of(id))


func give(it, id: String, n: int) -> void:
	it.inventory_of(1).add(it.table.number_of(id), n)


func queue(it, recipe: int, n: int) -> void:
	it._last_queue_act.clear()
	it.action(1, Net.ACT_CRAFT_QUEUE, recipe, 0, n, CraftHand.at(it, 1, recipe))


func entries(it) -> Array:
	return it._craft_queues[it._peer_key[1]]["entries"]


func run(it, seconds: float) -> void:
	var t: float = 0.0

	while t < seconds:
		it._craft_tick(0.5)
		t += 0.5


func pack_totals(it) -> Dictionary:
	var out: Dictionary = {}

	for id in ["stone", "stick", "twine", "plant_fibre", "stone_axe"]:
		out[id] = count(it, id)

	return out


func _init() -> void:
	items = fresh("user://test_auto_craft")
	table = items.table
	give(items, "stone", 5)
	give(items, "stick", 5)
	give(items, "plant_fibre", 6)
	queue(items, 2, 1)
	var rows: Array = entries(items)
	check(rows.size() == 2 and int(rows[0][0]) == 1 and int(rows[0][1]) == 2 and int(rows[1][0]) == 2, "6 fiber, no twine: the queue is twine x2 then the stone axe (%s)" % str(rows.map(func(e): return [e[0], e[1]])))
	check(count(items, "plant_fibre") == 0 and count(items, "stone") == 3 and count(items, "stick") == 4, "the fiber, stone and stick are taken when it is queued")
	run(items, 40.0)
	check(count(items, "stone_axe") == 1 and count(items, "twine") == 0 and count(items, "plant_fibre") == 0 and entries(items).is_empty(), "the axe is made and no twine is left over (%s)" % str(pack_totals(items)))

	# The client's pack follows the twine the axe takes when it starts (Dave 23 Nov 2026): that happens on the craft tick, not on an action, and
	# before the fix no slot update went out, so the client went on showing 2 twine and lit the Stone hammer it could not make.
	items = fresh("user://test_auto_craft")
	give(items, "stone", 2)
	give(items, "stick", 2)
	give(items, "plant_fibre", 6)
	var inv = items.inventory_of(1)
	var mirror: Dictionary = {}   # slot -> [number, count], as the client's pack sees it
	var mirror_from_server: Callable = func() -> void:
		mirror.clear()
		for i in inv.slot_count:
			mirror[i] = [inv.numbers[i], inv.counts[i]]
	items.send_full = func(_p, _b): mirror_from_server.call()
	items.send_slots = func(_p, bytes: PackedByteArray) -> void:
		for k in int(bytes[0]):
			mirror[int(bytes[1 + 9 * k])] = [bytes.decode_u32(2 + 9 * k), bytes.decode_u16(6 + 9 * k)]
	mirror_from_server.call()
	queue(items, 2, 1)
	var seen_twine: int = 0
	var t: float = 0.0
	var tw: int = table.number_of("twine")

	while t < 40.0:
		items._craft_tick(0.5)
		t += 0.5
		var client_twine: int = 0
		for slot in mirror:
			client_twine += int(mirror[slot][1]) if int(mirror[slot][0]) == tw else 0
		check(client_twine == count(items, "twine"), "at %.1f s the client's pack shows %d twine, the server's has %d" % [t, client_twine, count(items, "twine")])
		seen_twine = maxi(seen_twine, client_twine)

	check(seen_twine == 2 and count(items, "stone_axe") == 1, "the twine was made and then taken by the axe (most twine seen %d)" % seen_twine)

	# The Stone spear with no Wooden spear and one Stone (Dave 30 Nov 2026): the Wooden spear is sharpened on the Stone first, then the
	# spear uses that Stone. Before the fix the Stone was taken when queued and the Wooden spear was cancelled for want of it.
	items = fresh("user://test_auto_craft")
	give(items, "stone", 1)
	give(items, "stick", 1)
	give(items, "twine", 2)
	queue(items, 3, 1)
	rows = entries(items)
	check(rows.size() == 2 and int(rows[0][0]) == 5 and int(rows[1][0]) == 3, "1 stone, no wooden spear: the queue is the wooden spear then the stone spear (%s)" % str(rows.map(func(e): return [e[0], e[1]])))
	check(count(items, "stone") == 1, "the stone stays in the pack while the wooden spear is sharpened on it")
	run(items, 30.0)
	check(count(items, "spear") == 1 and count(items, "wooden_spear") == 0 and count(items, "stone") == 0 and count(items, "twine") == 0 and entries(items).is_empty(), "the stone spear is made in one go (spear %d, wooden %d, stone %d)" % [count(items, "spear"), count(items, "wooden_spear"), count(items, "stone")])

	# Dave 3 Dec 2026: his friend's Stone spear with bark lying beside the fibre (two ways to make twine) did not pre-make the parts. With both,
	# the chain queues fibre twine (recipe 1), the Wooden spear and the spear, and the bark is left alone.
	items = fresh("user://test_auto_craft")
	give(items, "stone", 1)
	give(items, "stick", 1)
	give(items, "plant_fibre", 6)
	give(items, "bark", 4)
	queue(items, 3, 1)
	rows = entries(items)
	check(rows.size() == 3 and rows.map(func(e): return int(e[0])).has(1) and not rows.map(func(e): return int(e[0])).has(24) and int(rows[rows.size() - 1][0]) == 3, "fibre and bark both near: fiber twine, the wooden spear, then the spear (%s)" % str(rows.map(func(e): return [e[0], e[1]])))
	run(items, 40.0)
	check(count(items, "spear") == 1 and count(items, "bark") == 4 and count(items, "plant_fibre") == 0, "the spear is made and the bark is kept (spear %d, bark %d, fiber %d)" % [count(items, "spear"), count(items, "bark"), count(items, "plant_fibre")])

	# 5 fibre is not enough for 2 twine
	items = fresh("user://test_auto_craft")
	give(items, "stone", 2)
	give(items, "stick", 2)
	give(items, "plant_fibre", 5)
	queue(items, 2, 1)
	check(entries(items).is_empty() and count(items, "plant_fibre") == 5, "5 fiber: nothing is queued and nothing is taken")

	# the parts you hold count: 1 twine held, 3 fibre makes the other 1
	items = fresh("user://test_auto_craft")
	give(items, "stone", 2)
	give(items, "stick", 2)
	give(items, "twine", 1)
	give(items, "plant_fibre", 3)
	queue(items, 2, 1)
	check(entries(items).size() == 2 and int(entries(items)[0][1]) == 1, "1 twine held: only 1 more is made")
	run(items, 30.0)
	check(count(items, "stone_axe") == 1 and count(items, "twine") == 0 and count(items, "plant_fibre") == 0, "the held twine and the new twine make the axe (%s)" % str(pack_totals(items)))

	# a plain craft with everything held is one entry, as before
	items = fresh("user://test_auto_craft")
	give(items, "stone", 2)
	give(items, "stick", 2)
	give(items, "twine", 2)
	queue(items, 2, 1)
	check(entries(items).size() == 1 and int(entries(items)[0][0]) == 2, "with the twine in hand it is a single craft")

	# cancel the twine: the axe goes with it and everything comes back exactly
	items = fresh("user://test_auto_craft")
	give(items, "stone", 5)
	give(items, "stick", 5)
	give(items, "plant_fibre", 6)
	var before: Dictionary = pack_totals(items)
	queue(items, 2, 1)
	items._last_queue_act.clear()
	items.action(1, Net.ACT_CRAFT_CANCEL, 0, 0, 0, Vector3.ZERO)
	check(entries(items).is_empty() and pack_totals(items) == before, "cancelling the twine cancels the axe and refunds exactly (%s vs %s)" % [str(pack_totals(items)), str(before)])

	# cancel only the axe: the twine carries on
	queue(items, 2, 1)
	items._last_queue_act.clear()
	items.action(1, Net.ACT_CRAFT_CANCEL, 1, 0, 0, Vector3.ZERO)
	check(entries(items).size() == 1 and int(entries(items)[0][0]) == 1 and count(items, "stone") == 5 and count(items, "stick") == 5, "cancelling the axe leaves the twine queued and returns the stone and stick")
	run(items, 20.0)
	check(count(items, "twine") == 2 and count(items, "plant_fibre") == 0, "the twine is made and kept")

	# cancel after the twine is made and the axe has started: the twine used by the axe comes back too
	items = fresh("user://test_auto_craft")
	give(items, "stone", 5)
	give(items, "stick", 5)
	give(items, "plant_fibre", 6)
	before = pack_totals(items)
	queue(items, 2, 1)
	run(items, 5.0)   # two twine at 2 s each, then the axe has begun
	check(count(items, "twine") == 0 and entries(items).size() == 1 and (entries(items)[0][3] as Array).is_empty(), "the axe has started and taken its twine")
	items._last_queue_act.clear()
	items.action(1, Net.ACT_CRAFT_CANCEL, 0, 0, 0, Vector3.ZERO)
	check(count(items, "twine") == 2 and count(items, "stone") == 5 and count(items, "stick") == 5, "cancelling a started axe returns the twine, stone and stick exactly")

	# the parts are gone when the step starts: dropped twine cancels the axe and refunds
	items = fresh("user://test_auto_craft")
	give(items, "stone", 5)
	give(items, "stick", 5)
	give(items, "plant_fibre", 6)
	queue(items, 2, 1)
	run(items, 3.0)
	items.inventory_of(1).remove(items.table.number_of("twine"), 1)
	run(items, 5.0)
	check(entries(items).is_empty() and count(items, "stone") == 5 and count(items, "stick") == 5 and count(items, "stone_axe") == 0, "twine taken away mid-queue: the axe is cancelled and its stone and stick come back")

	# too many at once: 30 axes would be 60 twine
	items = fresh("user://test_auto_craft")
	give(items, "stone", 30)
	give(items, "stick", 30)
	give(items, "plant_fibre", 400)
	# (the 50 craft cap needs more than 25 axes; one queue call takes at most 20, so axes never reach it; 20 Fiber tunics do, and then fewer are queued)
	queue(items, 2, 8)
	check(entries(items).size() == 2 and int(entries(items)[0][1]) == 16, "8 axes (16 twine + 8 axes = 24 crafts) are allowed")

	# carry limit: made parts no heavier than what they are made from never add to the load (Dave 21 Dec 2026, Fiber clothing "Im missing the
	# twine" with a heavy pack), so even a character over the limit queues the twine from its fibre.
	items = fresh("user://test_auto_craft")
	items.vitals_of(1)["weight"] = 0.5
	give(items, "stone", 20)
	give(items, "stick", 1)
	give(items, "plant_fibre", 6)
	queue(items, 2, 1)
	check(entries(items).size() == 2, "over the carry limit, the twine made from the pack's fibre still queues (%d entries)" % entries(items).size())

	# A chain refused with its own reason (the queue full) says only that, never a wrong "I'm missing the twine" (Dave 21 Dec 2026).
	items = fresh("user://test_auto_craft_full")
	var full_said: Array = []
	var full_thought: Array = []
	items.send_notice = func(_p, text): full_said.append(str(text))
	items.send_thought = func(_p, _i, text, _k): full_thought.append(str(text))
	give(items, "stone", 2)   # a stone axe's 2 stones (recipes.json, Dave 1 Jan 2027), so the refusal is the full queue, not a missing stone
	give(items, "stick", 1)
	give(items, "plant_fibre", 6)

	items._queue_of(1)   # the queue is made on first use

	while entries(items).size() < ItemsScript.CRAFT_QUEUE_ENTRIES - 1 and entries(items).size() < 100:
		entries(items).append([1, 1, []])   # a twine row stands in for a long queue; nothing ticks here

	queue(items, 2, 1)
	check(entries(items).size() == ItemsScript.CRAFT_QUEUE_ENTRIES - 1 and full_said == ["The crafting queue is full"] and full_thought.is_empty(), "a chain that does not fit the queue says so, and no missing thought (%s, %s)" % [str(full_said), str(full_thought)])

	# save and reload in the middle of the queue: the queue comes back whole and finishes
	items = fresh("user://test_auto_craft")
	give(items, "stone", 5)
	give(items, "stick", 5)
	give(items, "plant_fibre", 6)
	queue(items, 2, 1)
	run(items, 2.0)
	items._dirty = true
	items.save()
	var shape: Array = entries(items).map(func(e): return [e[0], e[1], e[2], e[3], e[4]])
	var again = make("user://test_auto_craft")
	again.peer_connected_hello(1, "autocraftkey1")
	again.report_position(1, Vector3(100.0, 10.0, 100.0))
	var shape_after: Array = entries(again).map(func(e): return [e[0], e[1], e[2], e[3], e[4]])
	check(shape_after == shape, "the queue is the same after save and load (%s / %s)" % [str(shape), str(shape_after)])
	check(count(again, "plant_fibre") == 0 and count(again, "stone") == 3, "the taken ingredients are still taken after the load")
	run(again, 30.0)
	check(count(again, "stone_axe") == 1 and entries(again).is_empty(), "the reloaded queue finishes: the axe is made")

	# planner cases with made-up recipes: a loop, two ways to make a part, a part from a station you are away from, a long chain
	var a: int = table.number_of("stone")
	var b: int = table.number_of("stick")
	var c: int = table.number_of("twine")
	var d: int = table.number_of("plant_fibre")
	var fake = FakeRecipes.new()
	fake.rows[1] = {"number": 1, "name": "A", "needs": [[b, 1]], "keeps": [], "gives": [a, 1], "known": true, "station": ""}
	fake.rows[2] = {"number": 2, "name": "B", "needs": [[a, 1]], "keeps": [], "gives": [b, 1], "known": true, "station": ""}
	var ctx: Dictionary = {"have": func(_i): return 0, "station_ok": func(_r): return true, "free": false}
	var loop: Dictionary = Planner.plan(fake, table, 1, 1, ctx)
	check(not bool(loop["ok"]) and str(loop["msg"]).contains("circle"), "a recipe loop stops with a plain message (%s)" % str(loop["msg"]))

	fake.rows = {}
	fake.rows[1] = {"number": 1, "name": "Top", "needs": [[c, 1]], "keeps": [], "gives": [a, 1], "known": true, "station": ""}
	fake.rows[2] = {"number": 2, "name": "Twine one way", "needs": [[d, 1]], "keeps": [], "gives": [c, 1], "known": true, "station": ""}
	fake.rows[3] = {"number": 3, "name": "Twine another way", "needs": [[b, 1]], "keeps": [], "gives": [c, 1], "known": true, "station": ""}
	var amb: Dictionary = Planner.plan(fake, table, 1, 1, {"have": func(i): return 5 if i == d or i == b else 0, "station_ok": func(_r): return true, "free": false})
	# Two ways to make a part (R-CRAFT-AUTO-PARTS, Dave 3 Dec 2026): the first in recipe order is used, not a grey "choose" line.
	check(bool(amb["ok"]) and int(amb["ambiguous"]) == 0 and (amb["steps"] as Array).size() == 2 and int(amb["steps"][0]["recipe"]) == 2, "two ways to make a part: the first in recipe order is used (%s)" % str(amb["msg"]))
	var only_second: Dictionary = Planner.plan(fake, table, 1, 1, {"have": func(i): return 5 if i == b else 0, "station_ok": func(_r): return true, "free": false})
	check(bool(only_second["ok"]) and int(only_second["steps"][0]["recipe"]) == 3, "when only the second way is affordable, that one is used")

	fake.rows.erase(3)
	fake.rows[2]["station"] = "workbench"
	var away: Dictionary = Planner.plan(fake, table, 1, 1, {"have": func(i): return 5 if i == d else 0, "station_ok": func(_r): return false, "free": false})
	check(not bool(away["ok"]) and str(away["msg"]).contains("workbench"), "a part from a station you are away from is not planned (%s)" % str(away["msg"]))
	var near: Dictionary = Planner.plan(fake, table, 1, 1, {"have": func(i): return 5 if i == d else 0, "station_ok": func(_r): return true, "free": false})
	check(bool(near["ok"]) and (near["steps"] as Array).size() == 2, "the same part is planned when the station is near")

	fake.rows = {}
	fake.rows[1] = {"number": 1, "name": "L1", "needs": [[b, 1]], "keeps": [], "gives": [a, 1], "known": true, "station": ""}
	fake.rows[2] = {"number": 2, "name": "L2", "needs": [[c, 1]], "keeps": [], "gives": [b, 1], "known": true, "station": ""}
	fake.rows[3] = {"number": 3, "name": "L3", "needs": [[d, 1]], "keeps": [], "gives": [c, 1], "known": true, "station": ""}
	var chain3: Dictionary = Planner.plan(fake, table, 1, 1, {"have": func(i): return 5 if i == d else 0, "station_ok": func(_r): return true, "free": false})
	check(bool(chain3["ok"]) and (chain3["steps"] as Array).size() == 3, "a chain three deep is planned in order (%s)" % str((chain3["steps"] as Array).map(func(s): return s["recipe"])))

	fake.rows[4] = {"number": 4, "name": "kept", "needs": [[a, 1]], "keeps": [[d, 1]], "gives": [b, 1], "known": true, "station": ""}
	var tool_missing: Dictionary = Planner.plan(fake, table, 4, 1, {"have": func(i): return 5 if i == a else 0, "station_ok": func(_r): return true, "free": false})
	check(not bool(tool_missing["ok"]), "a missing kept tool is never made for you")

	# A kept tool the top recipe then uses, listed before the part (the order in recipes.json must not matter): planned, the used one waits.
	fake.rows = {}
	fake.rows[1] = {"number": 1, "name": "Top", "needs": [[a, 1], [c, 1]], "keeps": [], "gives": [d, 1], "known": true, "station": ""}
	fake.rows[2] = {"number": 2, "name": "Part", "needs": [[b, 1]], "keeps": [[a, 1]], "gives": [c, 1], "known": true, "station": ""}
	var one_stone: Dictionary = Planner.plan(fake, table, 1, 1, {"have": func(i): return 1 if i == a or i == b else 0, "station_ok": func(_r): return true, "free": false})
	var top_step: Dictionary = (one_stone["steps"] as Array).back() if bool(one_stone["ok"]) else {}
	check(bool(one_stone["ok"]) and (top_step["take"] as Array).is_empty() and (top_step["deferred"] as Array).has([a, 1]), "the kept stone is taken when the top step starts, not when queued (%s)" % str(one_stone))
	var two_tops: Dictionary = Planner.plan(fake, table, 1, 2, {"have": func(i): return 1 if i == a else (2 if i == b else 0), "station_ok": func(_r): return true, "free": false})
	check(not bool(two_tops["ok"]), "two tops need two stones: one is refused")

	# A locked recipe (Fish trap) pressed with its parts in the pack is refused out loud, never silently (the screens robot, 23 Nov 2026).
	var lock_it = fresh("user://test_auto_craft_locked")
	var said: Array = []
	lock_it.send_notice = func(_p, text): said.append(str(text))
	give(lock_it, "stick", 10)
	give(lock_it, "twine", 4)
	queue(lock_it, 398, 1)   # recipes.json claw_necklace (the Fish trap, 390, went live on 23 Nov 2026)
	check(entries(lock_it).is_empty() and said.size() == 1 and said[0].begins_with("Nobody knows how to make"), "a locked recipe says why it cannot be made, once (%s)" % str(said))

	# Asked for more than the stock makes (Dave 21 Dec 2026, "Im missing the twine" with lots of fibre): 5 Fiber tunics with fibre for 2 queue
	# the twine and 2 tunics, as the plain path does, with "You only have enough for 2".
	var tunic_it = fresh("user://test_auto_craft_tunic")
	var tunic_said: Array = []
	tunic_it.send_notice = func(_p, text): tunic_said.append(str(text))
	give(tunic_it, "plant_fibre", 44)   # a tunic is 16 fibre and 2 twine (6 fibre): 22 each
	var tunic: int = 811   # recipes.json fibre_tunic
	queue(tunic_it, tunic, 5)
	var tunic_rows: Array = entries(tunic_it).map(func(e): return [int(e[0]), int(e[1])])
	check(tunic_rows == [[1, 4], [tunic, 2]] and count(tunic_it, "plant_fibre") == 0 and tunic_said.has("You only have enough for 2"), "5 tunics with fibre for 2: twine x4 then 2 tunics (%s, %s)" % [str(tunic_rows), str(tunic_said)])

	print("auto craft tests: %d failures" % failures)
	quit(1 if failures > 0 else 0)
