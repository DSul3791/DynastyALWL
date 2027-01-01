extends SceneTree

# The survey line (Dave 17 Nov 2026): a surveyed road goes straight from marker to marker at any distance; a tree on it is cleared, dropping at once beside
# the road in what chopping it gives (Dave 18 Nov 2026: no fall), a stump on it is broken up into what chopping it gives (left on the ground), a rock is left standing with the road under it, and only a building stops a marker.
# The road's patches carry "road" (the client keeps the grass off 2 m either side), saved and loaded.
#   godot --headless --path . --script res://src/worldgen/tools/test_survey_road.gd

const HeldTool := preload("res://src/worldgen/tools/held_tool.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const SurveyLine := preload("res://src/shared/survey_line.gd")
const StructureLook := preload("res://src/shared/structure_look.gd")
const Net := preload("res://src/stream/terrain_net.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	_line_rules()
	_server_road()
	_dug_ground()
	_crew_log()
	_crew_clear()
	_crew_mine()
	print("survey road tests: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _line_rules() -> void:
	var a: Vector2 = Vector2(0.0, 0.0)
	var b: Vector2 = Vector2(100.0, 0.0)
	check(SurveyLine.crosses(a, b, Vector2(50.0, 0.0), 0.0, Vector2(2.0, 2.0)), "a 2 m piece on the line is in the way")
	check(SurveyLine.crosses(a, b, Vector2(50.0, 1.9), 0.0, Vector2(2.0, 2.0)), "a piece whose edge is inside the road's half width is in the way")
	check(not SurveyLine.crosses(a, b, Vector2(50.0, 2.2), 0.0, Vector2(2.0, 2.0)), "a piece 0.2 m clear of the road's edge is not")
	check(not SurveyLine.crosses(a, b, Vector2(103.0, 0.0), 0.0, Vector2(2.0, 2.0)), "a piece past the far marker is not")
	# Turned as Basis(UP, yaw) draws it: at 90 degrees a piece's own z runs along world x.
	check(SurveyLine.crosses(a, b, Vector2(50.0, 2.5), 0.0, Vector2(0.4, 4.0)), "a 4 m piece standing across the line, 2.5 m off, reaches the road's edge (half 2 m + half width 1 m)")
	check(not SurveyLine.crosses(a, b, Vector2(50.0, 2.5), 90.0, Vector2(0.4, 4.0)), "turned 90 degrees it lies along the line, clear of it")
	check(SurveyLine.crosses(a, b, Vector2(50.0, 2.5), 90.0, Vector2(4.0, 0.4)), "and a piece wide in its own x, turned 90 degrees, stands across it again")
	check(StructureLook.survey_foot(6) != Vector2.ZERO, "a chest is a building for the line")
	check(StructureLook.survey_foot(32) == Vector2.ZERO, "a trodden path is not (it is walked over)")
	check(StructureLook.survey_foot(1) != Vector2.ZERO, "a campfire is")


func _server_road() -> void:
	var dir: String = "user://test_survey_road_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var m = _make(dir)
	var standing: Dictionary = {11: Vector3(20.0, 10.0, 0.4), 12: Vector3(30.0, 10.0, -0.6), 13: Vector3(40.0, 10.0, 3.5)}   # two on the road, one 3.5 m off it
	m.tree_info = func(_c, id): return {"name": "oak", "position": standing[id], "height": 18.0, "trunk": 0.3, "id": id} if standing.has(id) else {}
	m.cut_tree = func(_c, id): return standing.erase(id)
	var listed: Array = []
	m.trees_along = func(a, b, reach, _near, done):
		if done.has("all"):
			return []

		done["all"] = true   # one stand-in chunk holds every tree
		listed.append([a, b, reach])
		var found: Array = []

		for id in standing:
			var off: Vector2 = SurveyLine.offset(Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(standing[id].x, standing[id].z))

			if off.x <= reach:
				found.append([Vector2i.ZERO, id, off.y])

		found.sort_custom(func(x, y): return float(x[2]) < float(y[2]))
		return found
	var flags_down: Array = []
	m.send_marker_done = func(_p, at): flags_down.append(at)
	var says: Array = []
	m.send_notice = func(_p, text): says.append(text)
	var refused: Array = []
	m.send_survey_refused = func(_p, last): refused.append(last)
	var hoe: int = HeldTool.slot_of(m, "hoe")
	# An old stump and a rock on the road, and a stump beside it that stays.
	m._items[900001] = {"number": 0, "count": 1, "pos": Vector3(10.0, 10.0, 0.2), "left": 1.0e9, "tree": {"species": "oak", "yaw": 0.0, "pitch": 0.0, "length": 18.0, "radius": 0.3, "felled_at": 0.0, "state": 4, "chunk": [0, 0]}}
	m._items[900002] = {"number": 0, "count": 1, "pos": Vector3(10.0, 10.0, 6.0), "left": 1.0e9, "tree": {"species": "oak", "yaw": 0.0, "pitch": 0.0, "length": 18.0, "radius": 0.3, "felled_at": 0.0, "state": 4, "chunk": [0, 0]}}
	m._items[900003] = {"number": 0, "count": 4, "pos": Vector3(15.0, 10.0, 0.0), "left": 1.0e9, "scatter": 1, "boulder": {"radius": 0.5, "yaw": 0.0, "total": 4}}
	var firewood_before: int = _loose_named(m, "firewood")
	m.action(1, Net.ACT_HOE_GRADE_POINT, hoe, 0, 0, Vector3(0.0, 10.0, 0.0))
	m.action(1, Net.ACT_HOE_GRADE_POINT, hoe, 1, 0, Vector3(50.0, 10.0, 0.0))
	check(m._roads.has(1) and m._roads[1][0]["markers"].size() == 1, "a marker 50 m on joins the survey")
	var guard: int = 0
	var fell_at: int = -1   # the tick the first tree came down

	while m._roads.has(1) and guard < 400:
		m._road_tick(0.6)
		guard += 1

		if fell_at < 0 and not standing.has(11):
			fell_at = guard

	check(not m._roads.has(1), "the 50 m road is built and caught up (%d ticks)" % guard)
	check(guard <= 36, "at about 2.8 m/s the 50 m road takes about 18 s, 31 ticks of 0.6 s (%d ticks)" % guard)
	check(m._falls.is_empty() and fell_at > 0, "the road's trees never fall: nothing is coming down, no wait for a landing")
	check(listed.size() == 1, "each chunk's trees are listed once, not every station (%d)" % listed.size())
	check(not standing.has(11) and not standing.has(12), "both trees on the road fell")
	check(standing.has(13), "the tree 3.5 m off the road still stands")
	check(_loose_named(m, "log_oak") + _loose_named(m, "log") > 0, "the cleared trees lie in their logs, as if chopped")
	check(_stumps_near(m, Vector3(20.0, 10.0, 0.4)) == 0 and _stumps_near(m, Vector3(30.0, 10.0, -0.6)) == 0, "the cleared trees leave no stump on the road")
	var on_road: int = 0
	var still: bool = true

	for k in m._items:
		var it: Dictionary = m._items[k]

		if it.has("struct") or it.has("tree") or it.has("boulder") or float(it["pos"].x) < 15.0 or float(it["pos"].x) > 35.0:
			continue   # the old stump at x 10 is broken up where it stands

		if absf(float(it["pos"].z)) < ItemsScript.ROAD_HALF_WIDTH_M:
			on_road += 1

		if it.has("fall") or m._logs.has(k):
			still = false

	check(on_road == 0, "everything the cleared trees give lies beside the road, none on it (%d on it)" % on_road)
	check(still, "it lies still: no fall, no log woken into the physics")
	check(not m._items.has(900001), "the old stump on the road is broken up")
	check(m._items.has(900002), "a stump 6 m off the road stays")
	check(_loose_named(m, "firewood") > firewood_before or _loose_firewood(m) > 0, "a broken stump leaves its firewood on the ground, as if chopped")
	check(m._items.has(900003), "a rock on the road is left standing for tools")
	check(_road_patches_near(m, Vector3(15.0, 10.0, 0.0), 1.0) > 0, "the road is laid straight under the rock")
	check(_road_patches_near(m, Vector3(25.0, 10.0, 0.0), 30.0) >= 30, "the road is laid the whole way, a patch every other station (%d patches)" % _road_patches_near(m, Vector3(25.0, 10.0, 0.0), 30.0))
	# A building stops a marker: the line is red on the client, the server refuses it too.
	m._items[900010] = {"number": m.table.number_of("chest"), "count": 1, "pos": Vector3(50.0, 10.0, 20.0), "left": 1.0e9, "struct": {"kind": "chest", "yaw": 0.0}}
	flags_down.clear()
	m.action(1, Net.ACT_HOE_GRADE_POINT, hoe, 1, 0, Vector3(50.0, 10.0, 40.0))
	check(not m._roads.has(1) or m._roads[1][0]["markers"].is_empty(), "a marker past a chest on the line is refused")
	check(says[says.size() - 1].begins_with("A building is in the way") and flags_down.size() == 1, "the player is told and its flag comes down")
	check(refused.size() == 1 and Vector2(refused[0].x, refused[0].z).is_equal_approx(Vector2(50.0, 0.0)), "and their line goes back to the last kept marker (50, 0)")
	check(not m._roads.has(1), "a refused marker after the road caught up leaves no empty job behind")
	m.action(1, Net.ACT_HOE_GRADE_POINT, hoe, 1, 0, Vector3(54.0, 10.0, 40.0))
	check(m._roads.has(1) and m._roads[1][0]["markers"].size() == 1, "a marker on a line that clears the chest is set (round it)")
	m._roads.clear()
	# The road's patches keep their "road" mark through a save and a load.
	m._dirty = true
	m.save()
	var again = _make(dir)
	check(_road_patches_near(again, Vector3(25.0, 10.0, 0.0), 30.0) >= 30, "the road's patches are saved and loaded with their road mark")
	# No cap on path patches (Dave 17 Nov 2026: "It really doesnt need a limit for paths"): a chunk already holding 450 still takes a road's.
	check(not (again._structures["path_patch"] as Dictionary).has("cap_per_chunk"), "path_patch has no cap_per_chunk")

	for k in 450:
		again._items[800000 + k] = {"number": again.table.number_of("path_patch"), "count": 1, "pos": Vector3(100.0 + float(k % 30), 10.02, 100.0 + floorf(float(k) / 30.0)), "left": 1.0e9, "struct": {"kind": "path_patch", "yaw": 0.0}}

	var before: int = _road_patches_near(again, Vector3(80.0, 10.0, 80.0), 8.0)
	again.report_position(1, Vector3(80.0, 10.0, 80.0))
	again.action(1, Net.ACT_HOE_GRADE_POINT, HeldTool.slot_of(again, "hoe"), 0, 0, Vector3(76.0, 10.0, 80.0))
	again.action(1, Net.ACT_HOE_GRADE_POINT, HeldTool.slot_of(again, "hoe"), 1, 0, Vector3(84.0, 10.0, 80.0))

	again._sync_world_items()   # the full sync files the world, as the tick does once a second
	again._sync_in = 1.0
	again._road_tick(5.0)   # a slow moment: the road makes up the lost time, at most ROAD_CATCHUP stations in one tick
	check(int(again._roads[1][0]["seg"]["i"]) == ItemsScript.ROAD_CATCHUP, "after a 5 s stall one tick builds ROAD_CATCHUP stations, no more (%d)" % int(again._roads[1][0]["seg"]["i"]))
	check(again._sync_in == 1.0, "a road no longer pulls the whole world's sync forward (audit 18 Nov 2026 finding 4)")
	check(not again._road_fresh.is_empty() and again._road_near.size() == ItemsScript.ROAD_CATCHUP, "the new road pieces wait for a quick sync to the players near the road")
	var seen: Array = []
	var far_seen: Array = []
	again.send_world_items = func(p, added, _r): (seen if p == 1 else far_seen).append_array(added)
	again._known[2] = {}
	again._peer_pos[2] = Vector3(2000.0, 10.0, 2000.0)   # a player far away: not looked at by the quick sync
	again._sync_world_items(again._road_fresh, again._road_near)
	check(seen.size() > 0 and far_seen.is_empty(), "a quick sync sends the new pieces to the near player only (%d sent)" % seen.size())
	again._known.erase(2)
	again._peer_pos.erase(2)
	again._road_fresh = []
	again._road_near = []
	# A quick sync drops a new piece the player knew once it is gone from the world, and drops nothing else.
	var known_before: int = (again._known[1] as Dictionary).size()
	var gone_id: int = -1

	for id in (again._known[1] as Dictionary):
		if again._items.has(id) and again._items[id].has("struct") and str(again._items[id]["struct"]["kind"]) == "path_patch":
			gone_id = int(id)

	var dropped: Array = []
	again.send_world_items = func(_p, _a, removed): dropped.append_array(Array(removed))
	again._items.erase(gone_id)
	again._sync_world_items([gone_id], [again._peer_pos[1]])
	check(gone_id > 0 and dropped == [gone_id] and (again._known[1] as Dictionary).size() == known_before - 1, "a quick sync drops a known piece that is gone, and nothing else")
	again.send_world_items = func(p, added, _r): (seen if p == 1 else far_seen).append_array(added)
	seen.clear()

	for step in 4:   # stations 0.7 m apart, patches PATH_SPACING_M apart: one of the next few lays a patch
		if again._road_fresh.is_empty():
			again._road_tick(ItemsScript.ROAD_STEP_S)

	check(not again._road_fresh.is_empty(), "the next station's pieces wait for the quick sync")
	again._road_sync_in = 0.0
	again.tick(0.05)
	check(again._road_fresh.is_empty() and seen.size() > 0 and again._sync_in > 0.0, "the tick sends them within ROAD_SYNC_S without a full sync")
	again.send_world_items = func(_p, _a, _r): pass

	for step in 30:
		again._road_tick(0.6)

	check(_road_patches_near(again, Vector3(80.0, 10.0, 80.0), 8.0) >= before + 4, "a road still lays its patches in a chunk holding 450 already")


# Dave 6 Dec 2026 (play test, 12155): on a hillside players had dug away, the hoe "put the dirt back and made a path over it": the road, the
# grade line and a trodden patch read the ground first made (ground_height), not the ground as dug and filled (ground_now). Here the ground was
# made at 10 m and dug down evenly to 8 m: nothing is filled back, every patch lies on the 8 m ground.
func _dug_ground() -> void:
	var dir: String = "user://test_survey_road_dug_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var m = _make(dir)
	m.ground_now = func(_x, _z): return 8.0   # dug 2 m below the ground first made, all along the line
	m.report_position(1, Vector3(5.0, 8.0, 0.0))
	var fills: Array = []
	var digs: Array = []
	m.fill_ground = func(c, r, _mat):
		fills.append([c, r])
		return true
	m.dig_ground = func(c, r):
		digs.append([c, r])
		return true
	var hoe: int = HeldTool.slot_of(m, "hoe")
	m.action(1, Net.ACT_HOE_GRADE_POINT, hoe, 0, 0, Vector3(0.0, 8.0, 0.0))
	m.action(1, Net.ACT_HOE_GRADE_POINT, hoe, 1, 0, Vector3(12.0, 8.0, 0.0))
	var guard: int = 0

	while m._roads.has(1) and guard < 200:
		m._road_tick(0.6)
		guard += 1

	check(not m._roads.has(1), "the road on dug ground is built (%d ticks)" % guard)
	check(fills.is_empty(), "the road fills nothing back onto ground dug away (%d fills)" % fills.size())
	check(digs.is_empty(), "nor digs: the dug ground is already level (%d digs)" % digs.size())
	var patches: int = 0
	var off_ground: int = 0

	for k in m._items:
		var it: Dictionary = m._items[k]

		if it.has("struct") and str(it["struct"]["kind"]) == "path_patch":
			patches += 1

			if absf(float(it["pos"].y) - 8.02) > 0.01:
				off_ground += 1

	check(patches > 0 and off_ground == 0, "every road patch lies on the dug ground at 8 m, not over it at 10 m (%d of %d off)" % [off_ground, patches])

	m._grade_points[1] = [Vector3(0.0, 8.0, 0.0), Vector3(12.0, 8.0, 0.0)]
	m._last_dig.erase(1)
	m.action(1, Net.ACT_HOE_GRADE, hoe, 0, 0, Vector3(5.0, 8.0, 0.0))
	check(fills.is_empty() and digs.is_empty(), "a grade stroke on the dug line moves no ground (%d fills, %d digs)" % [fills.size(), digs.size()])

	m._last_dig.erase(1)
	m.action(1, Net.ACT_HOE_PATH, hoe, 0, 0, Vector3(5.0, 8.0, 4.0))
	var trodden: Array = []

	for k in m._items:
		var it: Dictionary = m._items[k]

		if it.has("struct") and str(it["struct"]["kind"]) == "path_patch" and Vector2(it["pos"].x - 5.0, it["pos"].z - 4.0).length() < 0.1:
			trodden.append(it["pos"].y)

	check(trodden.size() == 1 and absf(float(trodden[0]) - 8.02) < 0.01, "a trodden patch lies on the dug ground (%s)" % str(trodden))


# A town logger (server_town.gd, plan stage 4): the nearest tree to the road it may cut comes down first, away from the road, in logs the
# crew picks up; a tree it may not cut stays; with none left it says so.
func _crew_log() -> void:
	var dir: String = "user://test_survey_road_log_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var m = _make(dir)
	var standing: Dictionary = {21: Vector3(50.0, 10.0, 12.0), 22: Vector3(60.0, 10.0, -6.0), 23: Vector3(40.0, 10.0, 3.0)}   # 23 nearest, but a food tree
	var names: Dictionary = {21: "oak", 22: "spruce", 23: "beech"}
	m.tree_info = func(_c, id): return {"name": names[id], "position": standing[id], "height": 14.0, "trunk": 0.3, "id": id} if standing.has(id) else {}
	m.cut_tree = func(_c, id): return standing.erase(id)
	m.trees_along = func(_a, _b, _reach, _near, done):
		if done.has("all"):
			return []

		done["all"] = true
		return standing.keys().map(func(id): return [Vector2i.ZERO, id, standing[id].x / 100.0])
	var seg: Dictionary = {"a": Vector3(0.0, 10.0, 0.0), "b": Vector3(100.0, 10.0, 0.0)}
	var may: Callable = func(info): return str(info["name"]) != "beech"
	check(m.crew_log_fell(seg, 40.0, may, "stone_axe", 100.0).has("listed") and standing.size() == 3, "the first step only lists the trees round the piece")
	var first: Dictionary = m.crew_log_fell(seg, 40.0, may, "stone_axe", 100.0)
	check(not first.is_empty() and is_equal_approx(first["pos"].z, -6.0) and not standing.has(22), "the nearest tree it may cut comes down first (%s)" % str(first.get("pos")))
	check(not m._items.values().any(func(it): return it.has("rot_y") and it["pos"].z < 1.0) and m.crew_log_drop(seg) and m.crew_log_drop(seg), "it comes down on the next step; the crew waits while it falls")
	var stump_left: bool = m._items.values().any(func(it): return it.has("tree") and int(it["tree"].get("state", 0)) == 4)
	var falling: bool = m._items.values().any(func(it): return it.has("fall"))
	m._fall_tick(2.0)   # it lands
	check(not m.crew_log_drop(seg) and not m.crew_log_drop(seg), "landed: the drop step is over, once")
	var taken: Array = m.crew_take_logs(Vector3(60.0, 10.0, -6.0), 17.0, 60)
	check(not taken.is_empty() and stump_left and falling, "it falls as a player's tree: its stump stays, its logs come down (fall) and the crew takes them (%s)" % str(taken))
	check(m.crew_pick_litter(seg, 40.0, 100) == [[0, 0]], "the cleanup's first step takes out the stumps (a step of its own)")
	var litter: Array = m.crew_pick_litter(seg, 40.0, 100)
	check(not litter.is_empty() and m._items.values().all(func(it): return it.has("rot_y")) and m.crew_pick_litter(seg, 40.0, 100).is_empty(), "then the crown and stump pieces are picked up, the logs left (%s)" % str(litter))
	check(m.crew_plant_tree("oak_seed", Vector2(30.0, 20.0)) and not m.crew_plant_tree("stick", Vector2(34.0, 20.0)), "a logger plants a tree seed, not a stick")
	# R-NPC-TOWN-PLANT-PATHS (Dave 1 Jan 2027: "they should not plant trees withing 3m of any path"): 3 m from a path patch's edge (its brown,
	# 1.25 m from its spot), a town road's patch and a player's trodden path alike.
	m._items[910001] = {"number": m.table.number_of("path_patch"), "count": 1, "pos": Vector3(30.0, 10.0, 40.0), "left": 1.0e9, "struct": {"kind": "path_patch", "yaw": 0.0, "road": true}}
	m._items[910002] = {"number": m.table.number_of("path_patch"), "count": 1, "pos": Vector3(70.0, 10.0, 40.0), "left": 1.0e9, "struct": {"kind": "path_patch", "yaw": 0.0}}
	m._zone_add(910001)
	m._zone_add(910002)
	check(not m.crew_plant_tree("oak_seed", Vector2(30.0, 40.0 + 1.25 + 2.9)) and m.crew_plant_tree("oak_seed", Vector2(30.0, 40.0 + 1.25 + 3.1)),
		"a logger plants no tree 2.9 m from a town road's edge; 3.1 m is allowed")
	check(not m.crew_plant_tree("oak_seed", Vector2(70.0 - 1.25 - 2.9, 40.0)) and m.crew_plant_tree("oak_seed", Vector2(70.0 - 1.25 - 3.1, 40.0)),
		"a logger plants no tree 2.9 m from a player's trodden path; 3.1 m is allowed")
	var second: Dictionary = m.crew_log_fell(seg, 40.0, may, "stone_axe", 100.0)
	check(not second.is_empty() and is_equal_approx(second["pos"].z, 12.0), "then the next nearest")
	check(m.crew_log_fell(seg, 40.0, may, "stone_axe", 100.0).is_empty() and standing.has(23), "the food tree stays; no tree left")
	# NPC same rules (Dave 23 Dec 2026): the logger chops with his own axe by the player's blows (a 0.3 m trunk: 7; a stone axe does 1 a blow).
	standing[24] = Vector3(30.0, 10.0, 5.0)
	names[24] = "oak"
	var seg2: Dictionary = {"a": Vector3(0.0, 10.0, 0.0), "b": Vector3(100.0, 10.0, 0.0)}
	check(m.crew_log_fell(seg2, 40.0, may, "stick", 3.0).has("no_tool") and m.crew_log_fell(seg2, 40.0, may, "", 3.0).has("no_tool"), "a stick, or no tool, cuts no tree")
	check(m.crew_log_fell(seg2, 40.0, may, "stone_axe", 3.0).has("listed") and m._chop_needed(m.tree_info.call(Vector2i.ZERO, 24), -1) == 7, "7 blows fell a 0.3 m trunk")
	var c1: Dictionary = m.crew_log_fell(seg2, 40.0, may, "stone_axe", 3.0)
	var c2: Dictionary = m.crew_log_fell(seg2, 40.0, may, "stone_axe", 3.0)
	check(c1.has("chopping") and c2.has("chopping") and standing.has(24), "3 blows a step with a stone axe: still standing after 6 (%s, %s)" % [str(c1), str(c2)])
	var c3: Dictionary = m.crew_log_fell(seg2, 40.0, may, "stone_axe", 3.0)
	check(c3.has("pos") and not standing.has(24) and m.crew_log_drop(seg2), "the third step (9 blows of 7 needed) fells it; its logs come down next (%s)" % str(c3))



# A town clearing row (server_town.gd: the centre, yard, lot and drop-off rows): NPC same rules (Dave 23 Dec 2026), a tree in its way takes
# the player's axe blows (a 0.3 m trunk: 7; a stone axe does 1 a blow), the work kept on the row until it comes down; a stick strikes none.
func _crew_clear() -> void:
	var dir: String = "user://test_survey_road_clear_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var m = _make(dir)
	var standing: Dictionary = {31: Vector3(20.0, 10.0, 0.4)}
	m.tree_info = func(_c, id): return {"name": "oak", "position": standing[id], "height": 14.0, "trunk": 0.3, "id": id} if standing.has(id) else {}
	m.cut_tree = func(_c, id): return standing.erase(id)
	m.trees_along = func(_a, _b, _reach, _near, done):
		if done.has("all"):
			return []

		done["all"] = true
		return standing.keys().map(func(id): return [Vector2i.ZERO, id, standing[id].x / 100.0])
	var seg: Dictionary = {"a": Vector3(0.0, 10.0, 0.0), "b": Vector3(100.0, 10.0, 0.0), "n": 2}
	check(m.crew_clear_trees(seg, 1.0, "stick", 3.0) == -1 and standing.has(31) and not seg.has("chop"), "a stick strikes no blow at the tree")
	var c1: int = m.crew_clear_trees(seg, 1.0, "stone_axe", 3.0)
	var c2: int = m.crew_clear_trees(seg, 1.0, "stone_axe", 3.0)
	check(c1 == 0 and c2 == 0 and standing.has(31) and is_equal_approx(float(seg.get("chop", [0, 0, 0.0])[2]), 6.0), "3 blows a call with a stone axe: still standing after 6 (%s)" % str(seg.get("chop")))
	check(m.crew_clear_trees(seg, 1.0, "stone_axe", 3.0) == 1 and not standing.has(31) and not seg.has("chop"), "the third call (9 blows of 7 needed) fells it")
	standing[32] = Vector3(30.0, 10.0, -0.4)
	var seg2: Dictionary = {"a": Vector3(0.0, 10.0, 0.0), "b": Vector3(100.0, 10.0, 0.0), "n": 2}
	check(m.crew_clear_trees(seg2, 1.0, "stone_axe", 3.0) == 0 and seg2.has("chop"), "a new row: the first blows on its tree")
	standing.erase(32)   # a player fells it first
	check(m.crew_clear_trees(seg2, 1.0, "stone_axe", 3.0) == 0 and not seg2.has("chop") and (seg2["trees"] as Array).is_empty(), "the tree gone: its work goes, the row goes on")
	check(m.crew_clear_trees(seg2, 1.0, "stick", 3.0) == 0, "no tree left: a crew with no axe goes on too")


# The town's miners (server_town.gd stage 5): the rock nearest the road piece gives its stones, a river iron rock (ore_only) all iron, and a
# rock with no stone left goes. No rock is looked for while the ground round the piece is not laid out.
func _crew_mine() -> void:
	var dir: String = "user://test_survey_road_mine_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var m = _make(dir)
	var seg: Dictionary = {"a": Vector3(0.0, 10.0, 0.0), "b": Vector3(25.0, 10.0, 0.0)}
	var near_id: int = m._next_id
	m._items[near_id] = {"number": 0, "count": 3, "pos": Vector3(10.0, 10.0, 6.0), "left": 1.0e9, "scatter": 990001, "boulder": {"radius": 0.5, "total": 3}}
	m._items[near_id + 1] = {"number": 0, "count": 4, "pos": Vector3(12.0, 10.0, -20.0), "left": 1.0e9, "scatter": 990002, "boulder": {"radius": 0.5, "total": 4, "ore": "iron", "ore_only": true}}
	m._next_id += 2
	m._cells_done.clear()
	m.ground_ready = func(_x, _z): return false
	check(m.crew_mine(seg, 30.0, "bronze_pickaxe").has("wait") and int(m._items[near_id]["count"]) == 3 and m._cells_done.is_empty(), "ground tiles not in memory: the miner waits")
	m.ground_ready = func(_x, _z): return true
	check(m.crew_mine(seg, 30.0, "bronze_pickaxe").has("wait") and m._cells_done.size() == 1, "with no player near, the miner lays out one cell round the piece a call")
	m._peer_pos.clear()
	m._scatter_around_players()
	check(m._cells_done.size() == 1, "and that cell is kept with no player near (a miner uses it)")

	for id in m._items.keys():
		if m._items[id].has("boulder") and id != near_id and id != near_id + 1:
			m._items.erase(id)   # rocks the laid cell brought: this test counts only its own two

	for cx in range(-3, 3):
		for cz in range(-3, 3):
			m._cells_done[Vector2i(cx, cz)] = true

	var stone: int = m.table.number_of("stone")
	var flint: int = m.table.number_of("flint")
	var look: Dictionary = m.crew_mine_find(seg, 30.0, "bronze_pickaxe")
	check(int(look.get("id", -1)) == near_id and look.get("pos") == m._items[near_id]["pos"] and int(m._items[near_id]["count"]) == 3 and m.crew_mine_find(seg, 30.0, "").has("no_tool"),
		"crew_mine_find names the rock crew_mine would strike and strikes nothing (review #3062: the miner walks to it first)")
	var axe: Dictionary = m.crew_mine(seg, 30.0, "stone_axe")
	check(m.crew_mine(seg, 30.0, "").has("no_tool") and not axe.has("no_tool") and axe.has("pos"), "no tool: no blow; an axe breaks rock at its own rate (%s)" % str(axe))
	m._items[near_id]["count"] = 3
	m._items[near_id]["boulder"].erase("progress")
	var first: Dictionary = m.crew_mine(seg, 30.0, "bronze_pickaxe")   # the player's rules (Dave 23 Dec 2026): a bronze pick takes 2 stones a blow
	var got: int = 0

	for row in first.get("goods", []):
		if int(row[0]) == stone or int(row[0]) == flint:
			got += int(row[1])

	check(got >= 2 and got <= 3 and int(m._items.get(near_id, {}).get("count", 0)) == 3 - got, "the nearest rock gives a bronze pick's two stones a blow (a lucky third now and then: then the rock is spent and gone) (%s)" % str(first))

	for _i in 3:
		if m._items.has(near_id):
			m.crew_mine(seg, 30.0, "bronze_pickaxe")

	check(not m._items.has(near_id) and int(m._boulder_left[990001]) == 0, "the last stone out: the rock is gone")
	var iron_n: int = m.table.number_of(str(m._ore_item_of("iron")))
	var cost: int = m._ore_cost(str(m._ore_item_of("iron")), m.stone_kg_of())
	var ore_rock: Dictionary = m._items[near_id + 1]
	ore_rock["boulder"]["grade"] = 1.0   # a river iron rock as laid out (_lay_out_cell: grade 1, its stones = its ore pieces' weight)
	ore_rock["count"] = 2 * cost
	ore_rock["boulder"]["total"] = 2 * cost
	check(m.crew_mine(seg, 30.0, "stone_pickaxe").is_empty(), "a stone pick cannot take river iron: the rock is passed over (iron wants a bronze or better pick)")
	var iron: Dictionary = {}

	for _i in 8:
		var blow: Dictionary = m.crew_mine(seg, 30.0, "bronze_pickaxe")

		for row in blow.get("goods", []):
			iron[int(row[0])] = int(iron.get(int(row[0]), 0)) + int(row[1])

	check(iron_n > 0 and iron.keys() == [iron_n] and int(iron[iron_n]) == 2, "a river iron rock gives iron only, its own two pieces (%s)" % str(iron))
	check(m.crew_mine(seg, 30.0, "bronze_pickaxe").is_empty(), "no rock left within reach")


func _make(dir: String):
	var m = ItemsScript.new()
	m.send_full = func(_p, _b): pass
	m.send_slots = func(_p, _b): pass
	m.send_world_items = func(_p, _a, _r): pass
	m.setup(ItemTableScript.load_default(), dir)
	m.ground_height = func(_x, _z): return 10.0
	m.game_seconds = func(): return 5000.0
	m.peer_connected_hello(1, "surveyor0001")
	m.report_position(1, Vector3(25.0, 10.0, 0.0))
	m.action(1, Net.ACT_ADMIN_GIVE, m.table.number_of("wooden_hoe"), 0, 1, Vector3.ZERO)
	return m


func _loose_named(m, id: String) -> int:
	var n: int = 0
	var number: int = m.table.number_of(id)

	for k in m._items:
		var it: Dictionary = m._items[k]

		if number > 0 and int(it.get("number", 0)) == number and not it.has("struct") and not it.has("tree"):
			n += int(it["count"])

	return n


func _loose_firewood(m) -> int:
	var n: int = 0

	for k in m._items:
		var it: Dictionary = m._items[k]

		if not it.has("struct") and not it.has("tree") and m.table.id_of(int(it.get("number", 0))).begins_with("firewood"):
			n += int(it["count"])

	return n


func _stumps_near(m, at: Vector3) -> int:
	var n: int = 0

	for k in m._items:
		if m._items[k].has("tree") and int(m._items[k]["tree"]["state"]) == 4 and Vector2(m._items[k]["pos"].x - at.x, m._items[k]["pos"].z - at.z).length() < 0.5:
			n += 1

	return n


func _road_patches_near(m, at: Vector3, r: float) -> int:
	var n: int = 0

	for k in m._items:
		var it: Dictionary = m._items[k]

		if it.has("struct") and str(it["struct"]["kind"]) == "path_patch" and bool(it["struct"].get("road", false)) and Vector2(it["pos"].x - at.x, it["pos"].z - at.z).length() <= r:
			n += 1

	return n
