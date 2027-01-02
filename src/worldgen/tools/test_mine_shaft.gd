extends SceneTree

# Mine shafts (Dave 4 Dec 2026; docs/design/MINE_SHAFTS.md, src/shared/mine_shaft.gd, src/stream/server_mines.gd). The shared rules: the next
# section snaps to the last one's open end turned and tilted by no more than 5 degrees, side tunnels start level off a side wall, tilt is front to
# back only (the across axis stays level), a dig is kept to the box and can still reach every part of it. On the server: placed with the hammer
# it is a guide holding the ground from the start (its supports), a dig aimed into it takes only ground in the box and counts the share left
# (sent on its row), and at 10% or less left with its timbers in it is cut to shape and done; a dig in a mine vein gives that ore with a pick,
# stone with a shovel; iron needs a bronze pick.
#   godot --headless --path . --script res://src/worldgen/tools/test_mine_shaft.gd      Prints "Test done: N pass, N fail".

const MineShaft := preload("res://src/shared/mine_shaft.gd")
const MineShaftLook := preload("res://src/client/mine_shaft_look.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const GroundMaterial := preload("res://src/client/ground_material.gd")
const DIR := "user://test_mine_shaft"

var passes: int = 0
var failures: int = 0
var said: Array = []
var ops: Array = []   # the ground edits: [kind, centre, radius]


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	_shared()
	_server()
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


func _shared() -> void:
	var cfg: Dictionary = {"len_m": 2.0, "w_m": 2.0, "h_m": 2.4, "snap_m": 2.5, "turn_max_deg": 5.0, "pitch_max_deg": 30.0, "dig_r_m": 0.7, "overcut_m": 0.2}

	# The frame: +X forward, the across axis level at any tilt.
	var b: Basis = MineShaft.basis_of(30.0, -20.0)
	check(absf((b * Vector3(0.0, 0.0, 1.0)).y) < 0.0001, "a tilted section stays level side to side")
	check((b * Vector3(1.0, 0.0, 0.0)).y < -0.3, "a negative pitch runs downward")
	var cam: Basis = Basis(Vector3.UP, deg_to_rad(70.0))
	check((MineShaft.basis_of(MineShaft.yaw_of_camera(70.0), 0.0) * Vector3(1.0, 0.0, 0.0)).is_equal_approx(cam * Vector3(0.0, 0.0, -1.0)), "a section runs the way the camera looks")

	# The first one goes where you look, at your tilt within the limit.
	var first: Array = MineShaft.snap(cfg, [], Vector3(1.0, 2.0, 3.0), 10.0, -60.0)
	check(not bool(first[3]) and (first[0] as Vector3).is_equal_approx(Vector3(1.0, 2.0, 3.0)) and is_equal_approx(float(first[2]), -30.0), "the first section starts at the aim, its tilt held to 30 degrees (walkable)")

	# The next snaps to the open end with at most 5 degrees of turn and tilt.
	var rows: Array = [{"pos": Vector3.ZERO, "yaw": 0.0, "pitch": -10.0}]
	var far_end: Vector3 = MineShaft.to_world(Vector3.ZERO, 0.0, -10.0, Vector3(2.0, 0.0, 0.0))
	var next: Array = MineShaft.snap(cfg, rows, far_end + Vector3(0.3, 1.0, 0.0), 40.0, 30.0)
	check(bool(next[3]) and (next[0] as Vector3).is_equal_approx(far_end), "the next section snaps to the far end")
	check(is_equal_approx(float(next[1]), 5.0) and is_equal_approx(float(next[2]), -5.0), "looking well off turns and tilts it 5 degrees only (%s, %s)" % [next[1], next[2]])
	var small: Array = MineShaft.snap(cfg, rows, far_end, 358.0, -12.0)
	check(is_equal_approx(float(small[1]), 358.0) and is_equal_approx(float(small[2]), -12.0), "a small look turns it that little, either way round 0")

	# However many sections each tilt 5 more, the tunnel never gets steeper than a character can walk (Dave 4 Dec 2026).
	var chain: Array = [{"pos": Vector3.ZERO, "yaw": 0.0, "pitch": 0.0}]

	for i in 12:
		var last: Dictionary = chain[chain.size() - 1]
		var end_at: Vector3 = MineShaft.to_world(last["pos"], 0.0, float(last["pitch"]), Vector3(2.0, 0.0, 0.0))
		var step: Array = MineShaft.snap(cfg, chain, end_at, 0.0, -89.0)
		chain.append({"pos": step[0], "yaw": step[1], "pitch": step[2]})

	check(is_equal_approx(float(chain[chain.size() - 1]["pitch"]), -30.0), "twelve sections each tilted down stop at 30 degrees (%s)" % str(chain[chain.size() - 1]["pitch"]))
	var real: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]["mine_shaft"]["mine"] as Dictionary)
	check(float(real["pitch_max_deg"]) <= 35.0, "the game's own tilt limit is walkable: well under the 45 degree slide slope")

	# A side tunnel starts level from the middle of a side wall, square off it.
	var side: Vector3 = MineShaft.to_world(Vector3.ZERO, 0.0, -10.0, Vector3(1.0, 0.0, 0.0)) + Vector3(0.0, 0.0, 1.0)
	var off: Array = MineShaft.snap(cfg, rows, side, 270.0, 0.0)
	check(bool(off[3]) and (off[0] as Vector3).is_equal_approx(side) and is_equal_approx(float(off[1]), 270.0) and is_equal_approx(float(off[2]), 0.0), "a side tunnel starts level off the side wall (%s)" % str(off))

	# A taken end is not snapped to again.
	rows.append({"pos": far_end, "yaw": 0.0, "pitch": -10.0})
	var again: Array = MineShaft.snap(cfg, rows, far_end + Vector3(0.1, 0.0, 0.0), 0.0, -10.0)
	check(not (again[0] as Vector3).is_equal_approx(far_end), "an end with a section on it is taken")

	# Every sample point of the box can be dug by aiming at it, and no dig reaches under the floor or far past a wall.
	var reach_all: bool = true
	var kept_in: bool = true

	for p in MineShaft.sample_points(cfg, Vector3.ZERO, 0.0, 0.0):
		var kept: Array = MineShaft.clamp_dig(cfg, Vector3.ZERO, 0.0, 0.0, p, 0.9)
		reach_all = reach_all and (kept[0] as Vector3).distance_to(p) <= float(kept[1])
		var c: Vector3 = kept[0]
		kept_in = kept_in and c.y - float(kept[1]) >= -0.001 and absf(c.z) + float(kept[1]) <= 1.0 + 0.2 + 0.001 and c.x - float(kept[1]) >= -0.2 - 0.001

	check(reach_all, "every part of the box can be dug")
	check(kept_in, "a dig never goes under the floor or more than 0.2 m past a wall")

	# The share left: the box half above the ground counts only its buried half; a dig empties what it covers.
	var flat := func(_x: float, _z: float) -> float: return 1.2
	var pts: PackedVector3Array = MineShaft.sample_points(cfg, Vector3.ZERO, 0.0, 0.0)
	var full: int = MineShaft.solid_count(pts, flat, [])
	check(full == 75, "a box half under the ground is half solid (%d of 150)" % full)
	check(MineShaft.solid_count(pts, flat, [[0, Vector3(1.0, 0.6, 0.0), 0.7]]) < full, "a dig inside it leaves less")
	check(MineShaft.solid_count(pts, flat, [[0, Vector3(1.0, 0.6, 0.0), 0.7], [1, Vector3(1.0, 0.6, 0.0), 0.7]]) == full, "a fill after it fills it again")

	# The finish cut reaches every point and none past it.
	var spheres: Array = MineShaft.finish_spheres(cfg, Vector3.ZERO, 0.0, 0.0)
	var all_cut: bool = true

	for p in pts:
		var cut: bool = false

		for s in spheres:
			cut = cut or p.distance_to(s[0]) <= float(s[1])

		all_cut = all_cut and cut

	check(all_cut, "the finish cut clears the whole box (%d spheres)" % spheres.size())

	# A vein: a line falling from its start under its source; a point on it is in it, one 3 m off is not.
	var vein: Dictionary = {"id": 1, "metal": "copper", "x": 0.0, "z": 0.0, "dir": Vector2(1.0, 0.0), "length": 100.0, "dip": 0.1, "r": 1.5}
	var at_y := func(_v: Dictionary) -> float: return 10.0
	check(str(MineShaft.vein_at([vein], Vector3(20.0, 8.0, 0.0), at_y).get("metal", "")) == "copper", "a point on the vein's line is in it")
	check(MineShaft.vein_at([vein], Vector3(20.0, 11.0, 0.0), at_y).is_empty(), "a point 3 m above it is not")


func _server() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(str(text))
	items.ground_height = func(_x, _z): return 10.0
	items.ground_now = func(_x, _z): return 10.0
	items.ground_material = func(_x, _z): return "loam"
	items.game_seconds = func(): return 12.0 * 3600.0
	items.rain_now = func(): return 0.0
	items.dig_ground = func(centre, r):
		ops.append([0, centre, r])
		return [Vector2i.ZERO]
	items.edits_near = func(_point, _radius): return ops
	items.setup(ItemTableScript.load_default(), DIR)
	items._fate_rng.seed = 5
	items.peer_connected_hello(1, "mine-key-0000001")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	var inv = items.inventory_of(1)
	var mines = items._mines
	var real: Dictionary = items._structures["mine_shaft"]["mine"]
	check(is_equal_approx(float(real["len_m"]), 20.0) and is_equal_approx(float(real["w_m"]), 6.0) and float(items._structures["mine_shaft"]["support"]["reach_m"]) >= 20.0,
		"a section is 20 m long and 6 m wide, its support reaching its far end (Dave 8 Dec 2026, QA #92)")
	var gaps: Array = MineShaftLook.set_xs(20.0)
	check(gaps.size() >= 2 and range(gaps.size() - 1).all(func(k): return float(gaps[k + 1]) - float(gaps[k]) >= 5.0), "timber sets at least 5 m apart (%s)" % str(gaps))
	# The digging rules below were written on 2 m sections: they are checked on that size (the rules read the size from the row).
	for key in ["len_m", "w_m"]:
		items._structures["mine_shaft"]["mine"][key] = 2.0

	items._structures["mine_shaft"]["mine"]["overcut_m"] = 0.2   # a 2 m section's round corners are a bigger share than a 6 m one's (real: 0, its corners cut square when done)
	check(items.table.number_of("mine_shaft") > 0 and not str(items.table.entry("mine_shaft").get("name", "")).to_lower().contains("kit"), "the Mine shaft is an item, and the word kit is not shown")

	# Placed (free build: its timbers come with it) at the foot of the ground, level: a guide 2 m under the ground and 0.4 m out of it.
	items.place_piece(1, "mine_shaft", Vector3(2.0, 8.0, 0.0), 0, mines.PITCH_OFFSET)
	var id: int = _shaft(items)
	check(id >= 0, "a mine shaft is placed with the hammer (%s)" % str(said))

	if id < 0:
		return

	var extra: Dictionary = items._struct_extra(items._items[id])
	check(int(extra.get("left", -1)) == 100 and not bool(extra.get("done", true)) and is_equal_approx(float(extra.get("pitch", 1.0)), 0.0), "its row says 100%% left, not done, level (%s)" % str(extra))
	check(items.support_strength_at(Vector3(3.0, 9.0, 0.0)) > 0.9, "its timbers hold the ground from the moment it is placed")
	check(mines.guide_at(Vector3(3.0, 8.0, 0.0)) == id, "standing in it, its walls hold a dig")
	check(mines.guide_at(Vector3(3.0, 10.0, 0.0)) == -1, "standing on the ground over its roof is outside it: the surface digs as normal")
	var pair: Array = [{"pos": Vector3(2.0, 8.0, 0.0), "yaw": 0.0, "pitch": 0.0}, {"pos": Vector3(4.0, 8.0, 0.0), "yaw": 0.0, "pitch": 0.0}]
	check(MineShaft.stand_pick(mines.cfg(), pair, Vector3(4.1, 8.0, 0.0)) == 1, "at the step between two sections, the one you are squarely in is picked (server and strip alike)")
	check(mines.guide_at(Vector3(1.0, 8.0, 0.0)) == -1 and mines.guide_at(Vector3(9.0, 9.0, 0.0)) == -1, "standing outside it, a dig is ordinary digging, even into its ground (Dave 4 Dec 2026)")
	var outside_n: int = ops.size()
	ops.append([0, Vector3(2.6, 8.8, 0.0), 0.9])   # an ordinary dig from outside reaches into its back end
	mines.recount_near(1, Vector3(2.6, 8.8, 0.0), 0.9)
	check(int(items._struct_extra(items._items[id]).get("left", 100)) < 100, "dug into from outside, its number still falls")
	ops.resize(outside_n)
	mines.count_left(id)
	items.report_position(1, Vector3(3.0, 8.0, 0.0))   # in the guide from here on: its walls hold every dig

	# Digs inside it: each kept to the box, the share left falls, stone comes up with a shovel.
	var shovel: int = items.table.number_of("wooden_shovel")
	inv.add(shovel, 1)
	var slot: int = inv.numbers.find(shovel)
	var aims: Array = []

	for i in 5:
		for j in 5:
			for k in 5:
				aims.append(Vector3(2.2 + 0.4 * float(i), 8.2 + 0.4 * float(j), -0.8 + 0.4 * float(k)))

	var sig_before: int = int(items._sync_record(id, items._items[id])[1])
	var outside: bool = false

	for aim in aims:
		if bool(items._items[id]["struct"].get("done", false)):
			break

		var op_at: int = ops.size()
		mines.dig(1, inv, id, aim + Vector3(0.0, items.DIG_DEPTH_M, 0.0), slot, 0.9)

		if ops.size() == op_at:
			continue

		var last: Array = ops[op_at]   # the stroke itself: the finish cut that may follow it reaches past the walls by design (finish_spheres)
		var l: Vector3 = MineShaft.to_local(items._items[id]["pos"], 0.0, 0.0, last[1])
		outside = outside or l.y - float(last[2]) < -0.001 or absf(l.z) + float(last[2]) > 1.21

	check(not outside, "no dig went under the floor or past the walls")
	check(int(items._sync_record(id, items._items[id])[1]) != sig_before, "digging it out changes its sync signature: every player sees the new percent and the timbers")
	check(bool(items._items[id]["struct"].get("done", false)), "dug to 10%% or less, it is done (%d%% left)" % int(items._struct_extra(items._items[id]).get("left", -1)))
	check(said.has("The mine shaft is done."), "the player is told it is done")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	said.clear()
	items.place_piece(1, "mine_shaft", Vector3(-3.0, 12.0, 0.0), 0, mines.PITCH_OFFSET)
	check(said.has("There is no ground to dig there: a mine shaft goes into the ground."), "a mine shaft in the open air is refused (%s)" % str(said))
	check(mines.place(1, Vector3(40.0, 8.0, 0.0), 0, mines.PITCH_OFFSET, {}) == "Too far to place that.", "out of reach: refused, and the refusal returned (the rig prints it)")
	check(mines.place(1, Vector3(60.0, 8.0, 0.0), 0, mines.PITCH_OFFSET, items._blueprints[int(items._blueprint_of_kit["mine_shaft"])]) == "Too far to place that.", "a blueprint past BLUEPRINT_REACH_M: refused")
	check(mines.place(1, Vector3(12.0, 30.0, 0.0), 0, mines.PITCH_OFFSET, items._blueprints[int(items._blueprint_of_kit["mine_shaft"])]) != "Too far to place that.", "a blueprint past the hand reach but within BLUEPRINT_REACH_M: not refused for reach (R-BUILD-BLUEPRINT-REACH)")
	check(mines.place(1, Vector3(60.0, 30.0, 0.0), 0, mines.PITCH_OFFSET, items._blueprints[int(items._blueprint_of_kit["mine_shaft"])], false, true) != "Too far to place that.", "a saved plan's shaft 60 m off: not refused for reach (PLAN_PIECE_REACH_M)")
	check(inv.count_of(items.table.number_of("stone")) > 0, "digging in rock brought up stone")
	check(mines.guide_at(Vector3(3.0, 8.0, 0.0)) == -1, "a done shaft is no guide: digging past it is ordinary digging")

	# The next section snaps to its far end; with its timbers still owed (a blueprint site) it is not done when dug out.
	var bp: Dictionary = items._blueprints[int(items._blueprint_of_kit["mine_shaft"])]
	mines.place(1, Vector3(4.2, 8.5, 0.0), 2, mines.PITCH_OFFSET - 3, bp)
	var second: int = -1

	for k in items._items:
		if k != id and items._items[k].has("struct") and str(items._items[k]["struct"].get("kind", "")) == "mine_shaft":
			second = k

	check(second >= 0 and (items._items[second]["pos"] as Vector3).is_equal_approx(Vector3(4.0, 8.0, 0.0)) and is_equal_approx(float(items._items[second]["struct"]["yaw"]), 2.0) and is_equal_approx(float(items._items[second]["struct"]["pitch"]), -3.0), "the next section snaps to the far end at the small turn and tilt asked")

	if second >= 0:
		(items._items[second]["struct"]["mine"] as Dictionary)["left"] = 0
		mines.try_finish(1, second)
		check(not bool(items._items[second]["struct"].get("done", false)) and said.has("Dug out. Hit it with a hammer to put in its timbers."), "dug out without its timbers, it waits for the hammer")
		items._items[second]["struct"].erase("site")
		mines.try_finish(1, second)
		check(bool(items._items[second]["struct"].get("done", false)), "its timbers in, it is done")

		# Its finish cut, with a copper vein running 0.2 m outside its wall, keeps off the ore: no ore goes without a pick and a yield.
		items.resource_context = FakeVeins.new([{"id": 8, "metal": "copper", "x": -10.0, "z": 1.7, "dir": Vector2(1.0, 0.0), "length": 30.0, "dip": 0.0, "r": 0.5, "top": 0.8}])
		var bite_before: bool = false

		for sp in MineShaft.finish_spheres(mines.cfg(), items._items[second]["pos"], 2.0, -3.0):
			bite_before = bite_before or float(mines._vein_near(sp[0])[0]) < float(sp[1])

		items._items[second]["struct"]["done"] = false
		var finish_from: int = ops.size()
		mines.try_finish(1, second)
		var bite: bool = false

		for k in range(finish_from, ops.size()):
			bite = bite or float(mines._vein_near(ops[k][1])[0]) < float(ops[k][2]) - 0.001

		check(bite_before and ops.size() > finish_from and not bite, "a finish cut beside a vein stops at its ore, the rest still cut (%d digs)" % (ops.size() - finish_from))
		items._items[second]["struct"]["done"] = false
		mines._vein_y.clear()
		items.ground_ready = func(_x, _z): return false   # its source's ground not in memory (cold after a restart)
		finish_from = ops.size()
		mines.try_finish(1, second)
		check(ops.size() == finish_from and bool(items._items[second]["struct"].get("done", false)), "with a vein near not known yet, it is done with no finish cut: no ore cut unseen")
		items.ground_ready = Callable()
		items.resource_context = null

		# A restart keeps its tilt, share left and done (row 24).
		var kept: Dictionary = {"kind": "mine_shaft", "yaw": 2.0}
		mines.restore_state(kept, str(items._save_copy(second)["struct"]["state_json"]))
		check(is_equal_approx(float(kept.get("pitch", 0.0)), -3.0) and bool(kept.get("done", false)) and int((kept.get("mine", {}) as Dictionary).get("full", -1)) == int(items._items[second]["struct"]["mine"]["full"]), "a restart keeps a section's tilt, share left and done")

	# Ore: in a copper vein a pick gives copper ore, a shovel stone; iron needs a bronze pick.
	var vein: Dictionary = {"id": 7, "metal": "copper", "x": 0.0, "z": 50.0, "dir": Vector2(1.0, 0.0), "length": 100.0, "dip": 0.0, "r": 1.5, "top": 5.0}
	items.resource_context = FakeVeins.new([vein])

	for k in range(inv.slot_count):   # empty the pack of the dug stone first: a full pack drops what does not fit at the feet
		if inv.numbers[k] != shovel:
			inv.clear_slot(k)

	var copper: int = items.table.number_of("copper_ore")
	var had: int = inv.count_of(copper)
	mines.give_yield(1, Vector3(10.0, 5.0, 50.0), 1.0, {"tool_class": "pick", "material": "copper"}, 1)
	check(inv.count_of(copper) > had, "a pick in a copper vein brings up copper ore")
	had = inv.count_of(copper)
	mines.give_yield(1, Vector3(10.0, 5.0, 50.0), 1.0, {"tool_class": "shovel", "material": "wood"}, 1)
	check(inv.count_of(copper) == had, "a shovel in it brings up no ore")

	# Dirt and rock go faster than ore, and a shovel leaves the ore standing for a pick (Dave 4 Dec 2026).
	var shovel_row: Dictionary = {"tool_class": "shovel", "material": "wood"}
	check(is_equal_approx(mines.spare_ore(1, Vector3(10.0, 7.0, 50.0), 0.9, shovel_row), 0.5), "a shovel beside the vein digs only up to the ore")
	said.clear()
	check(mines.spare_ore(1, Vector3(10.0, 5.0, 50.0), 0.9, shovel_row) == 0.0 and said.size() == 1, "a shovel into the ore digs nothing, with a word (%s)" % str(said))
	check(is_equal_approx(mines.spare_ore(1, Vector3(10.0, 5.0, 50.0), 0.9, {"tool_class": "pick", "material": "copper"}), 0.9), "a pick that takes it digs the ore")
	check(is_equal_approx(mines.spare_ore(1, Vector3(10.0, 20.0, 50.0), 0.9, shovel_row), 0.9), "far from any vein a shovel digs in full")
	items._last_mine[1] = 1000
	items._last_dig[1] = 1000
	mines._slow_for_ore(1, Vector3(10.0, 5.0, 50.0), 0.7, {"tool_class": "pick", "material": "copper"})
	check(int(items._last_mine[1]) == 1000 + int(items.DIG_COOLDOWN_MS * 0.2) and int(items._last_dig[1]) == 1000 + int(items.DIG_COOLDOWN_MS * 0.2), "a stroke into ore waits 20%% longer than one in dirt or rock")
	items._last_mine.erase(1)
	items._last_dig.erase(1)
	vein["metal"] = "iron"
	var iron: int = items.table.number_of("iron_ore")
	had = inv.count_of(iron)
	mines.give_yield(1, Vector3(10.0, 5.0, 50.0), 1.0, {"tool_class": "pick", "material": "copper"}, 1)
	check(inv.count_of(iron) == had, "a copper pick does not take iron ore")
	mines.give_yield(1, Vector3(10.0, 5.0, 50.0), 1.0, {"tool_class": "pick", "material": "bronze"}, 1)
	check(inv.count_of(iron) > had, "a bronze pick does")

	# Outside every guide, a pick that takes the ore digs the ore a shovel left standing; at rock or ore it cannot take it is an ordinary swing.
	var bronze_pick: int = items.table.number_of("bronze_pickaxe")
	var copper_pick: int = items.table.number_of("copper_pickaxe")
	inv.add(bronze_pick, 1)
	inv.add(copper_pick, 1)
	var dug_n: int = ops.size()
	had = inv.count_of(iron)
	check(not mines.pick_vein(1, inv, Vector3(12.0, 6.7, 50.0), inv.numbers.find(copper_pick), 0.9) and ops.size() == dug_n, "a copper pick at iron ore digs nothing")
	check(mines.pick_vein(1, inv, Vector3(12.0, 6.7, 50.0), inv.numbers.find(bronze_pick), 0.9) and ops.size() == dug_n + 1 and inv.count_of(iron) > had, "a bronze pick at the iron ore digs it out, iron ore up")
	check(not mines.pick_vein(1, inv, Vector3(12.0, 9.0, 50.0), inv.numbers.find(bronze_pick), 0.9) and ops.size() == dug_n + 1, "a pick swing well above the ore is an ordinary swing")
	check(not mines.pick_vein(1, inv, Vector3(12.0, 7.3, 50.0), inv.numbers.find(bronze_pick), 0.9) and ops.size() == dug_n + 1, "a stroke 0.55 m off the ore digs nothing (only a cut into the ore digs, so the hole shows the ore)")
	# The vein's look: one row a vein near the player, its line from the source down the dip, for the ground's ore colour (no structure has its state).
	items.report_position(1, Vector3(30.0, 10.0, 50.0))
	var vrows: Array = mines.vein_rows_near(Vector3(30.0, 10.0, 50.0))
	check(vrows.size() == 1 and int(vrows[0][4]) == mines.VEIN_STATE and (vrows[0][3] as Vector3).is_equal_approx(Vector3(0.0, 5.0, 50.0)) and (vrows[0][5]["to"] as Vector3).is_equal_approx(Vector3(100.0, 5.0, 50.0)) and str(vrows[0][5]["metal"]) == "iron", "a vein near the player is sent as one row, its line and metal (%s)" % str(vrows))
	check(mines.vein_rows_near(Vector3(30.0, 10.0, 400.0)).is_empty(), "a vein far off is not sent")
	var taken: bool = false

	for k in items._structures:
		taken = taken or (typeof(items._structures[k]) == TYPE_DICTIONARY and int(items._structures[k].get("state", -1)) == mines.VEIN_STATE)

	check(not taken, "no structure takes the vein look's row state")

	# Through the real sync: sent once near it, taken off when the player walks away; the client keeps it for the shader and forgets it.
	var sends: Array = []
	items.send_world_items = func(p, a, r) -> void:
		if p == 1:
			sends.append([a, r])
	items._sync_world_items()
	var vein_row: Array = []

	for send in sends:
		for row in send[0]:
			if int(row[4]) == mines.VEIN_STATE:
				vein_row = row

	check(not vein_row.is_empty(), "the sync sends the vein's row to a player near it")
	var vid: int = int(vein_row[0]) if not vein_row.is_empty() else -1
	sends.clear()
	items._sync_world_items()
	var again: bool = false

	for send in sends:
		for row in send[0]:
			again = again or int(row[0]) == vid

	check(not again, "an unchanged vein is not sent again")
	sends.clear()
	items.report_position(1, Vector3(30.0, 10.0, 400.0))
	items._sync_world_items()
	var gone: bool = false

	for send in sends:
		gone = gone or Array(send[1]).has(vid)

	check(gone, "walking away takes the vein's row off")
	items.send_world_items = func(_p, _a, _r): pass
	var view = load("res://src/client/inventory_view.gd").new()
	var vrev: int = view.veins_rev

	if not vein_row.is_empty():
		view._note_vein(vid, vein_row)

	check(view.veins.has(vid) and str(view.veins[vid]["metal"]) == "iron" and view.veins_rev > vrev and not view._world.has(vid), "the client keeps the vein for the ground shader, and no world piece for it")
	vrev = view.veins_rev
	view._forget(vid)
	check(not view.veins.has(vid) and view.veins_rev > vrev, "taken off: the client forgets it and the shader is told")
	check(FileAccess.get_file_as_string("res://src/client/inventory_view.gd").contains("_note_vein(id, row)"), "the world rows hand a vein row to _note_vein before any piece is made")
	view.free()
	var mat: ShaderMaterial = ShaderMaterial.new()
	GroundMaterial.set_veins(mat, {1: {"from": Vector3(0.0, 5.0, 50.0), "to": Vector3(100.0, 5.0, 50.0), "r": 1.5, "metal": "copper"}}, Vector3(30.0, 10.0, 50.0))
	var tex: Variant = mat.get_shader_parameter("vein_tex")
	var sent: Image = mat.get_meta("vein_image", null)
	check(tex is ImageTexture and sent != null and is_equal_approx(GroundMaterial.vein_head(mat).x, 1.0) and is_equal_approx(sent.get_pixel(0, 0).a, 1.5) and is_equal_approx(sent.get_pixel(0, 1).a, 1.0) and is_equal_approx(sent.get_pixel(0, 0).g, 5.0), "the ground shader gets the vein's line, radius and metal (copper 1) in its vein texture")
	GroundMaterial.set_veins(mat, {}, Vector3(30.0, 10.0, 50.0), true)
	check(mat.get_shader_parameter("vein_tex") == tex and is_equal_approx(GroundMaterial.vein_head(mat).x, 0.0) and is_equal_approx(GroundMaterial.vein_head(mat).y, 1.0), "a change updates the SAME texture in place (every ground chunk draws with its own copy of the material, sharing it), and the rig's check flag rides in it")
	var shader: Shader = Shader.new()
	shader.code = GroundMaterial.SHADER
	check(not shader.code.contains("uniform vec4 vein_from") and shader.code.contains("uniform sampler2D vein_tex"), "no vein uniform the chunk copies would miss: the veins come in the shared texture")
	items.resource_context = null


func _shaft(items) -> int:
	for k in items._items:
		if items._items[k].has("struct") and str(items._items[k]["struct"].get("kind", "")) == "mine_shaft":
			return int(k)

	return -1


class FakeVeins extends RefCounted:
	var rows: Array = []
	var pockets: Array = []   # no gold, silver or gem pockets (server_items._open_pockets reads it on every dig)

	func _init(r: Array) -> void:
		rows = r

	func pockets_near(_x: float, _z: float, _reach: float) -> Array:
		return []

	func metal_veins_near(x: float, z: float, reach: float) -> Array:   # as resource_context.metal_veins_near
		var out: Array = []

		for v in rows:
			var from: Vector2 = Vector2(float(v["x"]), float(v["z"]))
			var along: float = clampf((Vector2(x, z) - from).dot(v["dir"]), 0.0, float(v["length"]))

			if (from + (v["dir"] as Vector2) * along).distance_to(Vector2(x, z)) <= reach + float(v["r"]):
				out.append(v)

		return out
