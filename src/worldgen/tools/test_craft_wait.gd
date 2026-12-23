extends SceneTree

# A waiting craft says why on the client, in place of a countdown that reaches "0 s" and stops (client audit 23 Dec 2026 C5,
# /mnt/project-files/audit/client2/FINDINGS.md). The server sends the head's time left as a negative CRAFT_WAIT_* code while it waits:
#   1. at a smithy with no fuel: CRAFT_WAIT_FUEL; fuel put in: a time left again;
#   2. away from the station: CRAFT_WAIT_AWAY;
#   3. the client's queue text shows "waiting: no fuel".
#   godot --headless --path . --script res://src/worldgen/tools/test_craft_wait.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const CraftQueuePart := preload("res://src/client/ui/inventory/craft_queue.gd")
const InventoryViewScript := preload("res://src/client/inventory_view.gd")
const InventoryLook := preload("res://src/client/ui/inventory/inventory_look.gd")
const SmithingRules := preload("res://src/shared/smithing_rules.gd")
const DIR := "user://test_craft_wait"
const HERE := Vector3(5.0, 10.0, 0.0)

var failures: int = 0
var items
var said: Array = []
var sent: Array = []   # [entries, left_ms] per send_craft_queue
var key: String = "craftwait01"


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1
		print("     the server said: ", str(said.slice(maxi(said.size() - 3, 0))))


func make_server():
	var s = ItemsScript.new()
	s.send_full = func(_p, _b): pass
	s.send_slots = func(_p, _b): pass
	s.send_world_items = func(_p, _a, _r): pass
	s.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	s.send_reject = func(_p, _r): pass
	s.send_notice = func(_p, text): said.append(str(text))
	s.send_carry = func(_p, _id): pass
	s.send_chest = func(_p, _id, _b): pass
	s.send_chest_info = func(_p, _id, _k, _m): pass
	s.send_chest_lock = func(_p, _id, _l, _m, _o, _w, _a): pass
	s.send_craft_stock = func(_p, _n, _c): pass
	s.send_bulk_done = func(_p, _k, _s, _c, _i): pass
	s.send_craft_queue = func(_p, entries, left_ms): sent.append([entries, int(left_ms)])
	s.ground_height = func(_x, _z): return 10.0
	s.setup(ItemTableScript.load_default(), DIR)
	s.admin_mode_on = func(_p): return false
	s.game_seconds = func(): return 1000.0 * 86400.0
	s.skill_level = func(_p, _s): return 1.0
	s.peer_connected_hello(1, key)
	s.report_position(1, HERE)
	s.vitals_of(1)["weight"] = 5000.0
	return s


func last_left() -> int:
	return int(sent[-1][1]) if not sent.is_empty() else 999999


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	items = make_server()
	var id: int = items.dev_place("blacksmithy@5.0,2.5,0,lit")
	items._items[id]["struct"]["owner"] = key
	var it: Dictionary = items._items[id]
	var def: Dictionary = items._structures[str(it["struct"]["kind"])]
	var box = items._chests[int(it["struct"]["uid"])]

	# A recipe this smithy serves, with a craft time and no sealed batch.
	var recipe: Dictionary = {}

	for number in items.recipes.numbers():
		var r: Dictionary = items.recipes.recipe(int(number))
		var station: String = str(r.get("station", ""))
		if station != "" and float(r.get("craft_s", 0.0)) > 5.0 and float(r.get("ready_age", 0.0)) <= 0.0 and items.station_level_of(it, def, station) >= int(r.get("station_level", 1)):
			recipe = r
			break

	check(not recipe.is_empty(), "a smithy recipe to queue (%s)" % str(recipe.get("name", "")))
	if recipe.is_empty():
		quit(1)
		return

	for s in box.slot_count:
		box.clear_slot(s)

	it["struct"]["fuel_left"] = 0.0
	items._craft_queues[key] = {"entries": [[int(recipe["number"]), 1, [[int(recipe["needs"][0][0]), 1]], [], []]], "elapsed": 0.0}

	# 1. No fuel.
	items._craft_tick(1.0)
	check(last_left() == -items.CRAFT_WAIT_FUEL, "no fuel: the queue says why it waits (left_ms %d)" % last_left())

	var sends: int = sent.size()
	items._craft_tick(1.0)
	check(sent.size() == sends, "a craft that still waits sends nothing more (%d new)" % (sent.size() - sends))

	var part = CraftQueuePart.new(self)
	var view = InventoryViewScript.new()   # the real handler reads the wire value (part 06)
	view._queue_part = NoRebuild.new(view)
	view._on_craft_queue(sent[-1][0], last_left())
	_view_wait = int(view._craft_wait)
	check(_view_wait == items.CRAFT_WAIT_FUEL and view._craft_head_end_msec <= Time.get_ticks_msec(), "the client view reads the reason from the negative time left (%d)" % _view_wait)
	check(part.queue_text(0).contains("waiting: no fuel"), "the client shows \"%s\"" % part.queue_text(0))
	check(InventoryLook.craft_fraction(self) == 0.0, "a waiting craft shows an empty ring, not a full one")
	view.free()

	box.add(items.table.number_of("charcoal"), 5, 0, {}, 0)
	items._craft_tick(1.0)
	check(last_left() > 0, "fuel put in: the countdown is re-sent (left_ms %d)" % last_left())

	# 2. Away from the station.
	items.report_position(1, HERE + Vector3(200.0, 0.0, 0.0))
	items._craft_queues[key].erase("at")
	items._station_said.erase(1)
	items._craft_tick(1.0)
	check(last_left() == -items.CRAFT_WAIT_AWAY, "away from the smithy: the queue says why it waits (left_ms %d)" % last_left())

	# 3. C7: a Tempered craft beside a Master smithy with no fuel says so, not "cannot be made".
	items.report_position(1, HERE)
	var master: int = items.dev_place("master_forge@5.0,-3.0,0")
	var master_it: Dictionary = items._items[master]
	master_it["struct"]["owner"] = key
	master_it["struct"]["fuel_left"] = 0.0
	var tempered: int = SmithingRules.code(true, 0)
	var knife: Dictionary = items.recipes.recipe(items.recipes.number_of("steel_knife")) if items.recipes.has_method("number_of") else {}

	for number in items.recipes.numbers():
		if str(items.recipes.recipe(int(number)).get("gives", ["", 0])[0]) == str(items.table.number_of("steel_knife")) or int(items.recipes.recipe(int(number)).get("gives", [0, 0])[0]) == items.table.number_of("steel_knife"):
			knife = items.recipes.recipe(int(number))

	for need in SmithingRules.scaled_needs(knife["needs"], tempered):
		items.give(1, int(need[0]), int(need[1]))

	said.clear()
	items._queue_craft(1, items.inventory_of(1), int(knife["number"]), 1, tempered)
	check(said.any(func(t): return str(t).contains("has no fuel: put Coal or Charcoal")), "a Tempered craft at a Master smithy with no fuel names the fuel (%s)" % str(said))

	print("craft wait: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# The few view fields craft_queue.gd reads.
var _view_wait: int = 0
var craft_entries: Array:
	get: return sent[-1][0] if not sent.is_empty() else []
var recipes:
	get: return items.recipes
@warning_ignore("unused_private_class_variable")
var _craft_wait: int:
	get: return _view_wait
@warning_ignore("unused_private_class_variable")
var _craft_head_end_msec: int = 0


# Stands in for the view's queue part: _on_craft_queue only asks it to rebuild.
class NoRebuild extends CraftQueuePart:
	func rebuild() -> void:
		pass
