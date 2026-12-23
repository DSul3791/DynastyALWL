extends SceneTree

# Probe (18 Dec 2026, thread "Build a preset office building blueprint"): Dave placed his saved plan "Office (rustic)" and only the foundations, the ground
# walls, the door and two chairs came. This sends every piece of that plan to the server as the hammer's plan placing does (ACT_PLACE_BLUEPRINT with
# PLAN_PLACE_FLAG, one after another) on flat ground, and prints what the server said to each: placed, or its refusal. Read only; its own store.
#   godot --headless --path . --script res://src/worldgen/tools/probe_office_plan.gd
# The plan is read from user://building_plans.json (the player's own saved plans), else from the plan file given after "--plan=".

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Rules := preload("res://src/shared/placement_rules.gd")
const Plans := preload("res://src/client/building_plans.gd")
const Net := preload("res://src/stream/terrain_net.gd")

var said: Array = []


func _init() -> void:
	var path: String = "user://building_plans.json"

	for arg in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if str(arg).begins_with("--plan="):
			path = str(arg).trim_prefix("--plan=")

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var plan: Dictionary = {}

	for p in (parsed as Dictionary).get("plans", []) if typeof(parsed) == TYPE_DICTIONARY else []:
		if str(p.get("name", "")) == "Office (rustic)" or (plan.is_empty() and str(p.get("name", "")).begins_with("Office")):
			plan = p

	if plan.is_empty():
		print("FAIL no plan named Office in %s" % path)
		quit(1)
		return

	var dir: String = "user://probe_office_plan"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, t): said.append(str(t))
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "officeprobe01")
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("iron_hammer"), 0, 1, Vector3.ZERO)
	var anchor: Vector3 = Vector3(0.0, 10.0, 0.0)
	items.report_position(1, anchor + Vector3(0.0, 0.0, 6.0))
	var placed: int = 0
	var n: int = 0

	for piece in Plans.placements(plan, anchor, 0.0):
		said.clear()
		var before: int = items._next_id
		items.action(1, Net.ACT_PLACE_BLUEPRINT, int(piece["bp"]), Rules.PLAN_PLACE_FLAG, int(piece["yaw"]), piece["pos"])
		var ok: bool = items._next_id > before and items._items.has(before)
		var at: String = str(items._items[before]["pos"]) if ok else "-"
		print("%s %2d bp %3d %s yaw %3d -> %s %s" % ["ok  " if ok else "FAIL", n, int(piece["bp"]), str(piece["pos"]), int(piece["yaw"]), at, " | ".join(said.filter(func(s): return not str(s).begins_with("Blueprint down")))])
		placed += 1 if ok else 0
		n += 1

	print("placed %d of %d" % [placed, n])
	quit(0)
