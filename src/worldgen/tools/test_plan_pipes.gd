extends SceneTree

# Pipes and taps in saved plans (Dave 19 Dec 2026: "Pipes are blueprints also or they should be so you should be able to put them in the plans"):
# - a plan's pipe run goes down as a blue site of its run (Net.ACT_PLAN_PIPE), taking nothing, and the hammer fills it with as many Copper - Pipes
#   as its length needs; built, it joins two barrels as a laid run does;
# - a plan's tap goes down as a site on the run's end and, built, gives water from the barrels;
# - the plan-only blueprints are not set down by ACT_PLACE_BLUEPRINT;
# - BuildingPlans keeps a run's length, slope and exact turn through placements.
#   godot --headless --path . --script res://src/worldgen/tools/test_plan_pipes.gd

const HeldTool := preload("res://src/worldgen/tools/held_tool.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const PipeRules := preload("res://src/shared/pipe_rules.gd")
const Plans := preload("res://src/client/building_plans.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const PlacementRules := preload("res://src/shared/placement_rules.gd")

const DIR := "user://test_plan_pipes"
const FOOT := Vector3(0.0, 0.05, 0.0)   # a barrel's bottom point over its spot (structures.json wooden_barrel level_port)

var failures: int = 0
var items
var said: Array = []


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func n(id: String) -> int:
	return items.table.number_of(id)


func barrel(x: float, z: float) -> int:
	var id: int = items.dev_place("wooden_barrel@%s,%s,0" % [str(x), str(z)])
	items._items[id]["pos"] = Vector3(x, 10.0, z)
	items._water_add(id)
	return id


# What a plan piece sends (held_item._plan_step): the length and slope packed in b, the turn in hundredths of a degree.
func send(bp: int, pose: Dictionary) -> int:
	said.clear()
	var next: int = items._next_id
	var code: int = int(round(float(pose["len"]) * 1000.0)) + 100000 * int(round((float(pose["pitch"]) + 90.0) * 100.0))
	items.action(1, Net.ACT_PLAN_PIPE, bp, code, int(round(float(pose["yaw"]) * 100.0)) % 36000, pose["pos"])
	return next if items._items.has(next) else -1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var books: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json")) as Dictionary)["blueprints"]
	var pipe_bp: int = int(books["copper_pipe_plan"]["number"])
	var tap_bp: int = int(books["copper_tap_plan"]["number"])
	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, t): said.append(str(t))
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), DIR)
	items.peer_connected_hello(1, "planpipes000001")
	items.action(1, Net.ACT_ADMIN_GIVE, n("stone_hammer"), 0, 1, Vector3.ZERO)
	items.report_position(1, Vector3(400.0, 10.0, 404.0))

	var a: int = barrel(400.0, 400.0)
	var b: int = barrel(404.0, 400.0)
	var from: Vector3 = Vector3(400.0, 10.0, 400.0) + FOOT
	var to: Vector3 = Vector3(404.0, 10.0, 400.0) + FOOT
	var pose: Dictionary = PipeRules.pose(from, to)

	# The plan-only blueprints are not set down the ordinary way.
	var before: int = items._next_id
	items.action(1, Net.ACT_PLACE_BLUEPRINT, pipe_bp, 0, 0, pose["pos"])
	check(items._next_id == before, "a pipe run blueprint is not set down by an ordinary blueprint click")

	# The run: a site, nothing taken, its length kept; its cost is its pipes by length.
	var run: int = send(pipe_bp, pose)
	check(run > 0 and items._items[run]["struct"].has("site") and absf(float(items._items[run]["struct"]["len"]) - 4.0) < 0.01, "a plan's 4 m pipe run goes down as a blueprint site of its run (%s)" % str(said))
	check(not said.any(func(s): return str(s).begins_with("Blueprint down")), "a plan's pipe run says no Blueprint down (QA #243: one a piece hid a refusal) (%s)" % str(said))

	if run < 0:
		quit(1)
		return

	var needs: Array = items._site_needs(items._site_of(items._items[run]), items._items[run])
	var pieces: int = PipeRules.pieces_for(4.0, float(items.table.entry("copper_pipe").get("pipe_m", 3.0)))
	check(needs.size() == 1 and str(needs[0][0]) == "copper_pipe" and int(needs[0][2]) == pieces, "it needs %d Copper - Pipes for 4 m (%s)" % [pieces, str(needs)])
	var ends: Array = items.pipe_ends(items._items[run])
	check(((ends[0] as Vector3).distance_to(from) < 0.01 and (ends[1] as Vector3).distance_to(to) < 0.01) or ((ends[0] as Vector3).distance_to(to) < 0.01 and (ends[1] as Vector3).distance_to(from) < 0.01), "its ends are the two barrels' bottom points")

	# The hammer fills it: a laid run between the barrels.
	items.action(1, Net.ACT_ADMIN_GIVE, n("copper_pipe"), 0, pieces, Vector3.ZERO)
	HeldTool.hit_site(items, run)
	check(items._items.has(run) and not items._items[run]["struct"].has("site") and int(items._items[run]["struct"].get("paid", 0)) == pieces, "the hammer builds it from %d pipes, and it keeps what it took" % pieces)
	check(items._water.pieces.has(run), "built, the run is in the water network")

	# The tap on a second run's end, under it a bowl would stand.
	var tip: Vector3 = to + Vector3(0.0, 1.0, 2.0)
	var branch_pose: Dictionary = PipeRules.pose(to, tip)
	var branch: int = send(pipe_bp, branch_pose)
	var tap: int = send(tap_bp, {"pos": tip, "yaw": 0.0, "pitch": -90.0, "len": 0.0})
	check(branch > 0 and tap > 0 and items._items[tap]["struct"].has("site") and int(items._items[tap]["struct"].get("uid", 0)) > 0, "a plan's tap goes down as a site on the run's end, with its own slots")
	items.action(1, Net.ACT_ADMIN_GIVE, n("copper_pipe"), 0, 4, Vector3.ZERO)
	items.action(1, Net.ACT_ADMIN_GIVE, n("copper_tap"), 0, 1, Vector3.ZERO)
	HeldTool.hit_site(items, branch)
	HeldTool.hit_site(items, tap)
	check(not items._items[branch]["struct"].has("site") and not items._items[tap]["struct"].has("site"), "the hammer builds the branch and the tap")
	items._water.set_litres(a, 40.0)
	items._water.set_litres(b, 40.0)
	check(items._tap_supply(tap) >= 0, "the built tap gives water from the barrels")

	# A plan's Oven goes down with no Clay hearth close by; the hammer asks for the hearth when it builds it (the bungalow plan, Dave 19 Dec 2026).
	var oven_bp: int = int(books["oven"]["number"])
	items.report_position(1, Vector3(420.0, 10.0, 420.0))
	said.clear()
	var oven_id: int = items._next_id
	items.action(1, Net.ACT_PLACE_BLUEPRINT, oven_bp, PlacementRules.PLAN_PLACE_FLAG, 0, Vector3(420.0, 10.0, 422.0))
	check(items._items.has(oven_id) and items._items[oven_id]["struct"].has("site") and bool(items._items[oven_id]["struct"]["site"].get("plan", false)), "a plan's oven goes down as a site with no clay hearth close by (%s)" % str(said))
	var oven_next: int = items._next_id
	items.action(1, Net.ACT_PLACE_BLUEPRINT, oven_bp, 0, 0, Vector3(424.0, 10.0, 424.0))
	check(items._next_id == oven_next, "an oven placed by hand still wants a clay hearth close by")

	if items._items.has(oven_id):
		said.clear()
		HeldTool.hit_site(items, oven_id)
		check(items._items[oven_id]["struct"].has("site") and said.any(func(t): return "clay hearth" in str(t)), "the hammer will not build the plan's oven with no clay hearth close by (%s)" % str(said))

	# A plan's Large bowl sits on the plan's table while both are blueprints.
	said.clear()
	var table_id: int = items._next_id
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(books["table"]["number"]), PlacementRules.PLAN_PLACE_FLAG, 0, Vector3(416.0, 10.0, 420.0))
	var bowl_id: int = items._next_id
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(books["large_bowl"]["number"]), PlacementRules.PLAN_PLACE_FLAG, 0, Vector3(416.0, 10.73, 420.0))
	check(items._items.has(table_id) and items._items.has(bowl_id) and float(items._items[bowl_id]["pos"].y) > 10.5, "a plan's large bowl sits on the plan's table blueprint (%s)" % str(said))

	# The plan keeps the run's length, slope and exact turn.
	var plan: Dictionary = {"name": "t", "pieces": [{"bp": 55, "dx": 0.0, "dy": 0.0, "dz": 0.0, "yaw": 0.0}, {"bp": pipe_bp, "dx": 1.0, "dy": 2.0, "dz": 0.0, "yaw": 12.34, "len": 2.5, "pitch": -10.0}, {"bp": tap_bp, "dx": 2.0, "dy": 1.0, "dz": 0.0, "yaw": 0.0, "fit": true}]}
	var placed: Array = Plans.placements(plan, Vector3(10.0, 0.0, 10.0), 90.0)
	check(placed[1].has("yaw_f") and absf(float(placed[1]["yaw_f"]) - 102.34) < 0.001 and float(placed[1]["len"]) == 2.5 and float(placed[1]["pitch"]) == -10.0 and placed[2].has("yaw_f") and not placed[0].has("yaw_f"), "a placed plan keeps a run's exact turn, length and slope, and marks its tap")

	print("test_plan_pipes: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
