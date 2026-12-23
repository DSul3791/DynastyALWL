extends SceneTree

# Saved building plans (src/client/building_plans.gd and the hammer menu rows in hammer_blueprints.gd): a structure is captured whole, kept
# relative to its lowest piece, turns and moves when placed again, costs the sum of its pieces and survives a save and load.
#   godot --headless --path . --script res://src/worldgen/tools/test_building_plans.gd

const Plans := preload("res://src/client/building_plans.gd")
const ListScript := preload("res://src/client/hammer_blueprints.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const InventoryScript := preload("res://src/shared/inventory.gd")
const PlacementRules := preload("res://src/shared/placement_rules.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func near(a: Vector3, b: Vector3) -> bool:
	return a.distance_to(b) < 0.05


func _init() -> void:
	var rows: Array = [
		{"pos": Vector3(100.0, 10.3, 101.0), "state": 50, "yaw": 90.0, "piece": true},   # a log wall on the floor's edge, a step above it (footprints touch)
		{"pos": Vector3(100.0, 10.0, 100.0), "state": 51, "yaw": 90.0, "piece": true},   # a log floor: the lowest, so the anchor
		{"pos": Vector3(300.0, 10.0, 300.0), "state": 50, "yaw": 0.0, "piece": true},    # another house far away: not part of it
		{"pos": Vector3(102.0, 10.0, 102.0), "state": 200, "yaw": 0.0, "piece": true},    # a Clay bloomery beside it (retired, Mission 001; the Large forge has a blueprint now): no blueprint, counted as skipped
	]
	var states: Dictionary = {50: 16, 51: 17}
	check(Plans.capture(rows, states, Vector3(0.0, 0.0, 0.0)).is_empty(), "nothing placeable near the aim saves nothing")
	var found: Dictionary = Plans.capture(rows, states, Vector3(100.0, 10.0, 101.0))
	check(not found.is_empty() and found["plan"]["pieces"].size() == 2, "the floor and the wall joined to it are captured, the far house is not")
	check(int(found["skipped"]) == 1, "the forge beside it is reported as left out (%s)" % str(found.get("skipped")))
	var plan: Dictionary = found["plan"]
	check(int(plan["pieces"][0]["bp"]) == 17 and float(plan["pieces"][0]["dy"]) == 0.0, "the lowest piece is the anchor and comes first")
	var back: Array = Plans.placements(plan, Vector3(100.0, 10.0, 100.0), 90.0)
	check(near(back[1]["pos"], Vector3(100.0, 10.3, 101.0)) and int(back[1]["yaw"]) == 90 and int(back[0]["yaw"]) == 90, "placed where it stood, it lands where it stood")
	var moved: Array = Plans.placements(plan, Vector3(50.0, 20.0, 60.0), 180.0)
	check(near(moved[1]["pos"], Vector3(51.0, 20.3, 60.0)) and int(moved[1]["yaw"]) == 180, "set down turned half way round from yaw 90, the wall that was 1 m one way is 1 m the other (%s)" % str(moved[1]["pos"]))
	check(not back[0].has("lift"), "a captured plan carries no lift: its anchor stands where the wheel puts it")
	var raised: Dictionary = {"name": "Raised", "pieces": [{"bp": 55, "dx": 0.0, "dy": 0.0, "dz": 0.0, "yaw": 0.0, "lift": 3}, {"bp": 16, "dx": 1.0, "dy": 0.6, "dz": 2.0, "yaw": 0.0}]}
	var up: Array = Plans.placements(raised, Vector3(0.0, 5.0, 0.0), 0.0)
	check(int(up[0].get("lift", 0)) == 3 and not up[1].has("lift"), "a raised plan's anchor keeps its own lift steps (Dave 19 Dec 2026, town hall: foundations 0.6 m up)")

	var table = ItemTableScript.load_default()
	var pack = InventoryScript.new(table)
	var path: String = "user://test_building_plans_tmp.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var list = ListScript.new()
	list.setup(table, pack, null, path)
	var saved: Dictionary = list.save_plan_near(rows, Vector3(100.0, 10.0, 101.0))
	check(bool(saved["ok"]) and saved["name"] == "Plan 1" and int(saved["pieces"]) == 2, "the menu saves a plan as Plan 1")
	check(not bool(list.save_plan_near(rows, Vector3(0.0, 0.0, 0.0))["ok"]), "saving with nothing near says no")
	var entries: Array = list.entries(1)
	check(list.actions()[0]["kind"] == "repair" and list.actions()[1]["kind"] == "save" and entries[entries.size() - 1]["kind"] == "plan", "the screen has Repair and Save building plan above the list, the blueprints, then the plan last")
	list.category = list.PLANS_TAB
	check(list.categories(1).has(list.PLANS_TAB) and list.entries(1).size() == 1 and list.entries(1)[0]["kind"] == "plan", "the Saved plans group lists only the plans")
	list.category = ""
	check(not list.can_afford(1) and not bool(entries[entries.size() - 1]["can"]), "an empty pack cannot afford the plan")
	# R-BUILD-SAVED-PLANS: a plan piece's click carries PLAN_PLACE_FLAG over the lift steps and the free flag; the server takes both back off.
	var b: int = 1 + PlacementRules.PLAN_PLACE_FLAG
	check(b >= PlacementRules.PLAN_PLACE_FLAG and b - PlacementRules.PLAN_PLACE_FLAG < PlacementRules.FREE_PLACE_FLAG and PlacementRules.PLAN_REACH_M > 6.0, "a plan piece's flag sits above the free flag and the lift steps, and reaches past 6 m")

	var again = ListScript.new()
	again.setup(table, pack, null, path)
	check(again.plans.plans.size() == 1 and again.plans.plans[0]["pieces"].size() == 2, "the plan is still there after a save and load")

	again.set_open(true, 1)
	var listed: Array = again.entries(1)
	again.pick(listed[listed.size() - 1])   # the last row: the plan
	check(again.plan_picked == 0 and again.picked == 17 and again.mode == "place", "choosing the plan picks it and its anchor blueprint")

	var cost: Dictionary = again.plan_cost(again.plans.plans[0])

	for id in cost:
		pack.add(table.number_of(str(id)), int(cost[id]))

	check(again.can_afford(1), "with every piece's materials the plan is affordable")
	again.set_open(true, 1)
	again.pick(again.actions()[1])   # the Save building plan button above the list
	check(not again.is_open and again.mode == "save" and again.picked == 0 and again.plan_picked == -1, "Save building plan switches the hammer to saving")
	check(again.delete_plan(99) == "", "Delete with no plan there removes nothing")
	check(again.delete_plan(0) == "Plan 1" and again.plans.plans.is_empty(), "Delete on a plan's row removes it")
	again.clear()
	check(again.mode == "repair", "putting the hammer away clears saving: the hammer is back on Repair")

	# newWallPlan.md section 7 item 10: a plan saved before Roof 65 rose exactly 1.0 m a row (a version 1 file, at 25 degrees) is moved once when it is read, so
	# each Roof 65 panel keeps the end it rests on and a second row still sits on the first row's high end; then (version 3, the 4 m walls) each piece is lifted by what it
	# rests on, a roof on a wall 1.6 m, and an old stair moves 0.8 m toward its top; the file is then kept at version 3.
	var blueprints: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json")) as Dictionary)["blueprints"]
	var wall_bp: int = int(blueprints["wall_section"]["number"])
	var roof_bp: int = int(blueprints["thatch_roof_65"]["number"])
	var old_half: float = 2.0 * tan(deg_to_rad(25.0)) * 0.5
	var new_half: float = PlacementRules.roof_panel_rise(PlacementRules.load_config()["structures"]["thatch_roof_65"]) * 0.5
	var old_plan: Dictionary = {"name": "Plan 1", "pieces": [
		{"bp": wall_bp, "dx": 0.0, "dy": 0.0, "dz": 0.0, "yaw": 0.0},
		{"bp": roof_bp, "dx": 0.0, "dy": 2.4 + old_half, "dz": -1.0, "yaw": 0.0},          # row 1, rising from the wall top
		{"bp": roof_bp, "dx": 0.0, "dy": 2.4 + 3.0 * old_half, "dz": -3.0, "yaw": 0.0}]}   # row 2, on row 1's high end
	var old_path: String = "user://test_building_plans_v1.json"
	var old_file: FileAccess = FileAccess.open(old_path, FileAccess.WRITE)
	old_file.store_string(JSON.stringify({"version": 1, "plans": [old_plan]}))
	old_file.close()
	var upgraded = Plans.new()
	upgraded.load_file(old_path)
	var pieces: Array = upgraded.plans[0]["pieces"] if upgraded.plans.size() == 1 else []
	check(pieces.size() == 3 and absf(float(pieces[1]["dy"]) - (4.0 + new_half)) < 0.02 and absf(float(pieces[2]["dy"]) - (4.0 + 3.0 * new_half)) < 0.02 and float(pieces[0]["dy"]) == 0.0, "a version 1 plan's Roof 65 rows come up to 1.0 m a row and onto the 4 m wall top, the wall where it was (%s)" % str(pieces))
	var reread = Plans.new()
	reread.load_file(old_path)
	check(reread.plans.size() == 1 and absf(float(reread.plans[0]["pieces"][2]["dy"]) - float(pieces[2]["dy"])) < 0.001, "the file is kept at the new version, so a second read moves nothing")
	check(Plans.move_roof_65(reread.plans[0], {wall_bp: int(PlacementRules.load_config()["structures"]["wall_section"]["state"]), roof_bp: int(PlacementRules.load_config()["structures"]["thatch_roof_65"]["state"])}, PlacementRules.load_config(), 26.565) == 0, "a plan already at 26.565 degrees moves by nothing")
	# A version 2 file (Roof 65 already at 1.0 m a row, walls 2.4 m): only the lift runs, and a stair at the plan's end moves 0.8 m toward its top (local -Z).
	var stairs_bp: int = int(blueprints["stairs_wood"]["number"])
	var two_plan: Dictionary = {"name": "Plan 2", "pieces": [
		{"bp": wall_bp, "dx": 0.0, "dy": 0.0, "dz": 0.0, "yaw": 0.0},
		{"bp": roof_bp, "dx": 0.0, "dy": 2.4 + new_half, "dz": -1.0, "yaw": 0.0},
		{"bp": stairs_bp, "dx": 3.0, "dy": 0.0, "dz": 3.0, "yaw": 0.0}]}
	var two_path: String = "user://test_building_plans_v2.json"
	var two_file: FileAccess = FileAccess.open(two_path, FileAccess.WRITE)
	two_file.store_string(JSON.stringify({"version": 2, "plans": [two_plan]}))
	two_file.close()
	var two = Plans.new()
	two.load_file(two_path)
	var two_pieces: Array = two.plans[0]["pieces"] if two.plans.size() == 1 else []
	check(two_pieces.size() == 3 and absf(float(two_pieces[1]["dy"]) - (4.0 + new_half)) < 0.02 and float(two_pieces[0]["dy"]) == 0.0, "a version 2 plan's roof rises 1.6 m with its wall (%s)" % str(two_pieces))
	check(two_pieces.size() == 3 and absf(float(two_pieces[2]["dz"]) - 2.2) < 0.02 and absf(float(two_pieces[2]["dy"])) < 0.02 and absf(float(two_pieces[2]["dx"]) - 3.0) < 0.02, "an old stair moves 0.8 m toward its top and keeps its height (%s)" % str(two_pieces[2] if two_pieces.size() == 3 else two_pieces))
	var again_two = Plans.new()
	again_two.load_file(two_path)
	check(again_two.plans.size() == 1 and absf(float(again_two.plans[0]["pieces"][1]["dy"]) - float(two_pieces[1]["dy"])) < 0.001 and absf(float(again_two.plans[0]["pieces"][2]["dz"]) - float(two_pieces[2]["dz"])) < 0.001, "the file is kept at version 3: a second read lifts nothing")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(two_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(old_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	# Client audit 22 Dec 2026: "Save building plan" kept at most 160 pieces and joined anything within 6 m, so a town hall (642 pieces) or an
	# inn lost most of itself, and a house beside another took both. Each town preset, stood up as it is built, with a copy of itself 1.5 m
	# away, is saved whole and alone.
	var cfg: Dictionary = PlacementRules.load_config()
	var state_of: Dictionary = {}
	var bp_state: Dictionary = list.bp_of_state()

	for st in bp_state:
		if not state_of.has(int(bp_state[st])):
			state_of[int(bp_state[st])] = int(st)

	for preset in ["house", "barn", "temple", "warehouse", "blacksmith_shop", "town_hall", "inn"]:
		var plan_p: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/plans/%s.json" % preset))
		var lo_x: float = INF
		var hi_x: float = -INF

		for spot in Plans.placements(plan_p, Vector3.ZERO, 0.0):   # the building's footprints from side to side
			var def_p: Dictionary = PlacementRules.structure_of_state(cfg, int(state_of.get(int(spot["bp"]), -1)))

			for local in PlacementRules.corners_of(def_p) if not def_p.is_empty() else [Vector2.ZERO]:
				var corner: Vector2 = PlacementRules.world_of({"pos": spot["pos"], "yaw": float(spot["yaw"])}, local)
				lo_x = minf(lo_x, corner.x)
				hi_x = maxf(hi_x, corner.x)

		var town_rows: Array = []
		var listed_n: int = 0

		for copy in 2:
			var at: Vector3 = Vector3(1000.0 + float(copy) * (hi_x - lo_x + 1.5), 20.0, 1000.0)   # the copy's nearest footprint 1.5 m off this one's

			for spot in Plans.placements(plan_p, at, 0.0):
				if not state_of.has(int(spot["bp"])):
					continue

				var one: Dictionary = {"pos": spot["pos"], "state": int(state_of[int(spot["bp"])]), "yaw": float(spot["yaw"]), "piece": true}

				if spot.has("len"):
					one["len"] = float(spot["len"])

				town_rows.append(one)
				listed_n += 1 if copy == 0 else 0

		var got_p: Dictionary = Plans.capture(town_rows, bp_state, Vector3(1000.0, 20.0, 1000.0), cfg)
		var n_got: int = (got_p["plan"]["pieces"] as Array).size() if not got_p.is_empty() else 0
		check(n_got == listed_n and not bool(got_p.get("cut", true)), "%s (%d pieces) is saved whole, without its neighbour 1.5 m away (%d saved)" % [preset, listed_n, n_got])

	var too_wide: Array = []

	for st in bp_state:
		var def_w: Dictionary = PlacementRules.structure_of_state(cfg, int(st))

		if 0.5 * Vector2(float(def_w.get("footprint_x", 0.0)), float(def_w.get("footprint_z", 0.0))).length() > Plans.REACH_MAX_M:
			too_wide.append(str(def_w.get("kind", st)))

	check(too_wide.is_empty(), "every piece a plan can hold reaches at most REACH_MAX_M from its middle, so the search finds its neighbours (%s)" % str(too_wide))

	var big: Array = []

	for i in Plans.MAX_PIECES + 20:
		big.append({"pos": Vector3(float(i) * 2.0, 0.0, 0.0), "state": 50, "yaw": 0.0, "piece": true})   # no footprint known for a test state: the middle rule

	var long_one: Dictionary = Plans.capture(big, {50: 16}, Vector3.ZERO, {"structures": {}})
	check(bool(long_one.get("cut", false)) and (long_one["plan"]["pieces"] as Array).size() == Plans.MAX_PIECES, "a building past MAX_PIECES keeps MAX_PIECES and says it was cut")
	print("test_building_plans: %d fail" % failures)
	quit(1 if failures > 0 else 0)
