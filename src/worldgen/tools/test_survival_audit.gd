extends SceneTree

# Survival audit fixes (22 Dec 2026): a full stomach refuses food once the overeat allowance is used; the night skip refreshes only those
# still asleep at its end, and not another character on a reused peer id; a fire restored at a start is not put out by rain before its cover is known.
#   godot --headless --path . --script res://src/worldgen/tools/test_survival_audit.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const VitalsRules := preload("res://src/shared/vitals_rules.gd")

var failures: int = 0
var said: Array = []
var clock: Array = [22.0 * 3600.0 + 100.0 * 86400.0]


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func make(dir: String):
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, t): said.append(str(t))
	items.ground_height = func(_x, _z): return 10.0
	items.cover_at = func(_p): return 1.0
	items.game_seconds = func(): return clock[0]
	items.setup(ItemTableScript.load_default(), dir)
	return items


func _init() -> void:
	# Overeating: the stomach stops at its cap, the surplus goes to the body, up to the allowance; then food is refused and kept.
	var items = make("user://test_survival_audit")
	items.peer_connected_hello(1, "survaudit0001")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	var stew: int = items.table.number_of("hunters_stew")
	items.action(1, Net.ACT_ADMIN_GIVE, stew, 0, 20, Vector3.ZERO)
	var v: Dictionary = items.vitals_of(1)
	var cap: float = float(items._vitals_cfg.get("stomach_cap_kcal", 2400))
	v["fed"] = cap
	var eaten: int = 0

	for _i in 20:
		var before: int = items.inventory_of(1).count_of(stew)
		items._last_eat.clear()
		v["fed"] = float(v["fed"]) - 3.0   # a few seconds of resting burn between bites (review of #2887: the refusal must hold over time)
		items.action(1, Net.ACT_EAT, items.inventory_of(1).numbers.find(stew), 0, 0, Vector3.ZERO)

		if items.inventory_of(1).count_of(stew) < before:
			eaten += 1
		else:
			break

	check(eaten > 0 and eaten < 20 and said.has("You cannot eat another bite."), "a full stomach takes the allowance, then refuses (%d eaten)" % eaten)
	check(float(v["fed"]) <= cap and float(v.get("over_kcal", 0.0)) > 0.0, "the stomach stays at its cap; the surplus is counted")

	# Review of #2887: the allowance burns down only as fed falls; a small bite under a full stomach does not reset it.
	var limit: float = cap * (1.0 + float(items._vitals_cfg.get("overeat_allowance", 0.25)))
	var nuts: int = items.table.number_of("hazelnuts")
	items.action(1, Net.ACT_ADMIN_GIVE, nuts, 0, 5, Vector3.ZERO)
	check(VitalsRules.food_value("hazelnuts", items._vitals_cfg) > 0, "hazelnuts are food")
	v["over_kcal"] = limit - cap
	v["over_fed"] = cap
	v["fed"] = cap - 3.0
	said.clear()
	var stews: int = items.inventory_of(1).count_of(stew)
	items._last_eat.clear()
	items.action(1, Net.ACT_EAT, items.inventory_of(1).numbers.find(stew), 0, 0, Vector3.ZERO)
	check(items.inventory_of(1).count_of(stew) == stews and said.has("You cannot eat another bite."), "a used allowance, 3 kcal burnt: the stew is refused")

	v["over_kcal"] = 700.0   # 550 kcal of the allowance in use after 150 kcal burnt (food plan N2: a stew is about 240 kcal, so the room left is 50)
	v["over_fed"] = cap
	v["fed"] = cap - 150.0
	var nuts_had: int = items.inventory_of(1).count_of(nuts)
	items._last_eat.clear()
	items.action(1, Net.ACT_EAT, items.inventory_of(1).numbers.find(nuts), 0, 0, Vector3.ZERO)
	check(items.inventory_of(1).count_of(nuts) < nuts_had and float(v.get("over_kcal", 0.0)) > 0.0, "a small bite after 150 kcal burnt is eaten and keeps the allowance in use")
	said.clear()
	items._last_eat.clear()
	items.action(1, Net.ACT_EAT, items.inventory_of(1).numbers.find(stew), 0, 0, Vector3.ZERO)
	check(items.inventory_of(1).count_of(stew) == stews and said.has("You cannot eat another bite."), "then the stew is refused")

	v["over_kcal"] = 897.0   # one stew past full, then 400 kcal burnt: the empty room takes a small bite
	v["over_fed"] = cap
	v["fed"] = cap - 400.0
	nuts_had = items.inventory_of(1).count_of(nuts)
	items._last_eat.clear()
	items.action(1, Net.ACT_EAT, items.inventory_of(1).numbers.find(nuts), 0, 0, Vector3.ZERO)
	check(items.inventory_of(1).count_of(nuts) < nuts_had, "with 400 kcal of room, hazelnuts are eaten")

	# Night skip: a sleeper who woke during it, and a new character on a sleeper's peer id, are not refreshed.
	items = make("user://test_survival_audit_night")
	said.clear()
	items.night_skip = func(_peers: Array) -> float: return 600.0
	items.peer_connected_hello(1, "survaudit0011")
	items.peer_connected_hello(2, "survaudit0012")
	items.peer_connected_hello(3, "survaudit0013")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	items.report_position(2, Vector3(3.0, 10.0, 0.0))
	items.report_position(3, Vector3(6.0, 10.0, 0.0))

	for p in [1, 2, 3]:
		items._stance[p] = 3
		items._asleep[p] = {"rested": 0.0, "t": 0.0}
		items.vitals_of(p)["energy"] = 30.0

	items._all_asleep = true
	items._all_asleep_since = Time.get_ticks_msec() - 10000
	items._night_skip_tried = -100000
	items._night_skip_check()
	check(items.night_skipping(), "the skip starts")
	items._asleep.erase(2)   # player 2 woke during the skip
	items.peer_left(3)
	items.peer_connected_hello(3, "survaudit0099")   # peer 3 is now another character (a reused peer id), awake
	items.report_position(3, Vector3(6.0, 10.0, 0.0))
	items.vitals_of(3)["energy"] = 30.0

	while items.night_skipping():
		clock[0] += minf(items._night_left, items.NIGHT_SKIP_STEP_S) * 24.0
		items.night_skip_step()

	items.night_skip_finish()
	check(float(items.vitals_of(1)["energy"]) == 100.0, "the one still asleep wakes refreshed")
	check(float(items.vitals_of(2)["energy"]) < 100.0, "the one who woke during the skip is not refreshed")
	check(float(items.vitals_of(3)["energy"]) < 100.0, "another character on a reused peer id is not refreshed")
	check(said.count("The night passes. You wake at dawn, refreshed.") == 1, "only the sleeper is told (%d)" % said.count("The night passes. You wake at dawn, refreshed."))

	_big_bed_reach(items)

	print("survival audit: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# Survival audit N1 (23 Dec 2026): a 10 m tilled block is reached from any of its square metres, not only from its middle; harvest and water
# take the nearest crop to the player, not the first in the block.
func _big_bed_reach(items) -> void:
	items._items[930001] = {"number": items.table.number_of("tilled_block"), "count": 1, "pos": Vector3(20.0, 10.0, 0.0), "left": 1.0e9, "struct": {"kind": "tilled_block", "yaw": 0.0}}
	var bed: Dictionary = items._items[930001]
	var cells: Array = items._bed_cells(bed)
	check(cells.size() == 100, "a tilled block has 100 square metres (%d)" % cells.size())
	items.report_position(1, Vector3(25.5, 10.0, 0.0))   # on the block's east edge, 5.5 m from its middle
	said.clear()
	check(not items.harvest(1, items.inventory_of(1), 930001) and said.has("Nothing is growing there to harvest.") and not said.has("Too far from the bed to harvest it."), "harvest reaches the block's edge cells (%s)" % str(said))
	said.clear()
	check(not items.water_bed(1, items.inventory_of(1), 930001) and said.has("Nothing is growing there to water."), "water reaches the block's edge cells (%s)" % str(said))
	var far_cell: Vector3 = cells[0]
	var near_cell: Vector3 = cells[0]

	for c in cells:
		if (c as Vector3).distance_to(Vector3(25.5, 10.0, 0.0)) < near_cell.distance_to(Vector3(25.5, 10.0, 0.0)):
			near_cell = c

		if (c as Vector3).distance_to(Vector3(25.5, 10.0, 0.0)) > far_cell.distance_to(Vector3(25.5, 10.0, 0.0)):
			far_cell = c

	for c in [far_cell, near_cell]:
		items._crops[items._bed_key(c)] = {"crop": "barley", "sown": 0, "age": 0.0, "wet": 0, "day": 0, "compost": false}

	check(items._cell_key(bed, Vector3.ZERO, "crop", Vector3(25.5, 10.0, 0.0)) == items._bed_key(near_cell), "the nearest crop to the player is picked")
	check(items._cell_key(bed, Vector3.ZERO, "crop") != "", "with no player spot the first crop is still picked")
	said.clear()
	check(not items.harvest(1, items.inventory_of(1), 930001, far_cell) and said.has("Too far from the bed to harvest it."), "a named square metre across the block is out of reach (%s)" % str(said))
	items._crops.erase(items._bed_key(near_cell))
	said.clear()
	check(not items.harvest(1, items.inventory_of(1), 930001) and said.has("Too far from the bed to harvest it."), "E at one edge does not take the only crop at the far side (%s)" % str(said))
	items._crops[items._bed_key(near_cell)] = {"crop": "barley", "sown": 0, "age": 0.0, "wet": 0, "day": 0, "compost": false}
	items.report_position(1, Vector3(31.0, 10.0, 0.0))   # 5.5 m past the edge
	said.clear()
	items.harvest(1, items.inventory_of(1), 930001)
	check(said.has("Too far from the bed to harvest it."), "5.5 m past the edge is too far (%s)" % str(said))
