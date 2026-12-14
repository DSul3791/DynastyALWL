extends SceneTree

# The 4 m wall update on a saved world (newWallPlan.md section 7 and section 8 item 3, PR 3): the world is changed once, at its first load, by
# PlacementRules.wall_lifts worked out with the old heights (walls_were). Each case saves a small world built with the old 2.4 m rows and loads it again with
# the walls_4m mark taken out of the header, as a world saved before the update is:
# - a two-storey house: ground walls stay, ceilings and upper walls rise 1.6 m, the roof on the upper walls 3.2 m; a drop on the upper floor and a character who
#   logged out there rise with it, a rest point on the ground floor stays; saved and loaded again, nothing rises twice;
# - an old stair moves 0.8 m toward its top so its foot stays;
# - a wall site on a foundation site stays, a ceiling site on the wall site rises 1.6 m, and the site keeps what was put into it;
# - a save stopped after the area files and characters.json, before the header, loads from the old files and lifts once;
# - function-level rows: a gable on stacked walls is listed, a piece on a ground wall top rises as its wall does, a loop of support ends, a stair that meets
#   a piece is listed.
#   godot --headless --path . --script res://src/worldgen/tools/test_walls_4m_load.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const Rules := preload("res://src/shared/placement_rules.gd")

const DIR := "user://test_walls_4m_load"
const COPY := "user://test_walls_4m_load_stop"
const KEY := "wallsloadkey001"
const OFFLINE := "wallsloadkey002"
const LIFT := 1.6

var failures: int = 0
var said: Array = []


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _server(dir: String):
	var made = ItemsScript.new()
	made.send_full = func(_p, _b): pass
	made.send_slots = func(_p, _b): pass
	made.send_world_items = func(_p, _a, _r): pass
	made.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	made.send_notice = func(_p, t): said.append(str(t))
	made.ground_height = func(_x, _z): return 10.0
	made.setup(ItemTableScript.load_default(), dir)
	return made


# A server that builds as the game did before the update: the growing pieces 2.4 m, the stairs 2.4 m long (walls_were, in place).
func _old_server(dir: String):
	var made = _server(dir)

	for kind in made._structures:
		var def: Dictionary = made._structures[kind]

		if def.has("height_m_was"):
			def["height_m"] = def["height_m_was"]

		if def.has("footprint_z_was"):
			def["footprint_z"] = def["footprint_z_was"]

	made._structures_cfg.erase("_kind_of_state")
	return made


func _wipe(dir: String) -> void:
	for sub in ["", "/" + ItemsScript.AREA_DIR]:
		DirAccess.make_dir_recursive_absolute(dir + sub)

		for file in DirAccess.get_files_at(dir + sub):
			DirAccess.remove_absolute(dir + sub + "/" + file)


func _copy(from: String, to: String) -> void:
	_wipe(to)

	for sub in ["", "/" + ItemsScript.AREA_DIR]:
		for file in DirAccess.get_files_at(from + sub):
			DirAccess.copy_absolute(from + sub + "/" + file, to + sub + "/" + file)


# The header as a world saved before the update has it: no walls_4m mark.
func _strip_mark(dir: String) -> void:
	var path: String = dir + "/world_items.json"
	var head: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary
	head.erase("walls_4m")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(head))
	file.close()


# Sets down piece `kit` aimed at `at` (the player a little back and below it) and gives its id, -1 when none was set down.
func _put(items, kit: String, at: Vector3, yaw: int = 0) -> int:
	var next: int = items._next_id
	items.report_position(1, Vector3(at.x, maxf(10.0, at.y - 3.0), at.z + 0.5))
	items.place_piece(1, kit, at, yaw, 0)
	return next if items._items.has(next) else -1


# The top of a wall standing on a foundation at 10.0 (its foot 10.3), with the heights this server has (anchor_top is a slab's or a ceiling's, not a wall's).
func _wall_top(items) -> float:
	return 10.3 + float(items._structures["wall_section"]["height_m"])


# A load gives every item a new id (the rows are numbered from the saved next_id on), so the ids of the server that saved are not the ids of the one that loads.
# The item of `from` with id n is the item of `to` with the same kind and spot across the ground; two at one spot (a wall over a wall) are told apart by their
# order up (a lift keeps it). Returns {id in from: id in to}. A stair moves along its run, so a test of it looks the kind up instead.
func _pairs(from, to) -> Dictionary:
	var out: Dictionary = {}
	var there: Dictionary = _by_spot(to)
	var here: Dictionary = _by_spot(from)

	for key in here:
		var mine: Array = here[key]
		var theirs: Array = there.get(key, [])

		for n in mini(mine.size(), theirs.size()):
			out[int(mine[n])] = int(theirs[n])

	return out


func _by_spot(items) -> Dictionary:
	var keys: Dictionary = {}

	for id in items._items:
		var it: Dictionary = items._items[id]
		var what: String = ("%s/%d" % [str(it["struct"]["kind"]), int(round(float(it["struct"].get("yaw", 0.0))))]) if it.has("struct") else "n%d" % int(it["number"])
		var key: String = "%s@%.1f,%.1f" % [what, float(it["pos"].x), float(it["pos"].z)]

		if not keys.has(key):
			keys[key] = []

		(keys[key] as Array).append(int(id))

	for key in keys:
		(keys[key] as Array).sort_custom(func(a, b): return float(items._items[a]["pos"].y) < float(items._items[b]["pos"].y))

	return keys


# The id of the one item of structure `kind` in `items`, -1 when none or more than one.
func _only(items, kind: String) -> int:
	var found: Array = []

	for id in items._items:
		if items._items[id].has("struct") and str(items._items[id]["struct"]["kind"]) == kind:
			found.append(int(id))

	return int(found[0]) if found.size() == 1 else -1


func _y(items, id: int) -> float:
	return float(items._items[id]["pos"].y) if items._items.has(id) else -1.0e9


# A foundation at (x, z), its eight walls, four ceilings on the wall tops, eight upper walls on the ceilings and a roof panel on an upper wall.
# Returns {"base", "walls", "ceilings", "upper", "roof"}; the ids are -1 where a piece was refused.
func _build_house(items, x: float, z: float) -> Dictionary:
	var top: float = _wall_top(items)
	var ids: Dictionary = {"base": _put(items, "foundation_section_kit", Vector3(x, 10.0, z)), "walls": [], "ceilings": [], "upper": [], "roof": -1}
	var anchors: Array = items._structures["foundation_section"]["anchors"]["wall"]

	for a in anchors:
		ids["walls"].append(_put(items, "wall_section_kit", Vector3(x + float(a[0]) + 0.2 * signf(float(a[0])), 10.3, z + float(a[1]) + 0.2 * signf(float(a[1]))), int(a[2])))

	for c in [[-1, -1], [1, -1], [-1, 1], [1, 1]]:
		ids["ceilings"].append(_put(items, "floor_section_kit", Vector3(x + c[0], top, z + c[1] * 1.9)))

	var floor_top: float = top + Rules.CEILING_TOP_M

	for a in anchors:
		ids["upper"].append(_put(items, "wall_section_kit", Vector3(x + float(a[0]) + 0.2 * signf(float(a[0])), floor_top + 0.05, z + float(a[1]) + 0.2 * signf(float(a[1]))), int(a[2])))

	var corner: Array = anchors[0]   # aimed at the upper wall's top: a cursor lower down rests the panel on the ceiling's edge beside it (the tied edge nearest the panel's middle's height wins)
	ids["roof"] = _put(items, "roof_section_kit", Vector3(x + float(corner[0]) + 0.2 * signf(float(corner[0])), floor_top + float(items._structures["wall_section"]["height_m"]), z + float(corner[1]) + 0.2 * signf(float(corner[1])) + 0.1), 0)
	return ids


func _all_placed(ids: Dictionary) -> bool:
	return int(ids["base"]) > 0 and int(ids["roof"]) > 0 and (ids["walls"] as Array).all(func(id): return int(id) > 0) and (ids["ceilings"] as Array).all(func(id): return int(id) > 0) and (ids["upper"] as Array).all(func(id): return int(id) > 0)


func _init() -> void:
	_house_checks()
	_stair_checks()
	_site_checks()
	_stopped_save_checks()
	_function_checks()
	print("walls 4m load: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _house_checks() -> void:
	_wipe(DIR)
	var old = _old_server(DIR)
	old.peer_connected_hello(1, KEY)
	old.peer_connected_hello(2, OFFLINE)
	var ids: Dictionary = _build_house(old, 400.0, 400.0)
	check(_all_placed(ids), "an old two-storey house stands: foundation, 8 walls, 4 ceilings, 8 upper walls and a roof panel (%s)" % str(said.slice(-2)))
	var floor_y: float = _wall_top(old) + Rules.CEILING_TOP_M
	var stick: int = old.table.number_of("stick")
	var before_drops: Dictionary = old._items.duplicate()
	old.drop_in_world(stick, 3, Vector3(401.2, floor_y, 400.8))
	var drop: int = -1

	for id in old._items:
		if not before_drops.has(id) and not old._items[id].has("struct"):
			drop = int(id)

	old._characters[OFFLINE]["last"] = {"pos": [400.5, floor_y, 400.5], "t": 1, "left": "deliberate"}
	old._characters[OFFLINE]["rests"] = [[400.5, 10.3, 400.5, "shelter"]]   # a rest point on the ground floor: it stays (the file keeps [x, y, z, kind])
	old._dirty = true
	old.save()
	var before: Dictionary = {}

	for id in old._items:
		before[id] = float(old._items[id]["pos"].y)

	_strip_mark(DIR)
	said.clear()
	var loaded = _server(DIR)
	var kept: Dictionary = _pairs(old, loaded)
	var wrong: Array = []

	for id in before:
		var want: float = 0.0

		if (ids["ceilings"] as Array).has(id) or (ids["upper"] as Array).has(id) or id == drop:
			want = LIFT
		elif id == int(ids["roof"]):
			want = 2.0 * LIFT

		if not kept.has(id) or absf(_y(loaded, int(kept[id])) - float(before[id]) - want) > 0.011:
			wrong.append("%d %.2f -> %.2f (want +%.1f)" % [id, float(before[id]), _y(loaded, int(kept.get(id, -1))), want])

	check(before.size() > 20 and wrong.is_empty(), "ground walls and the foundation stay, ceilings, upper walls and the drop rise 1.6 m, the roof 3.2 m (%s)" % "; ".join(wrong.slice(0, 4)))
	var last: Array = loaded._characters[OFFLINE]["last"]["pos"]
	var rests: Array = loaded._characters[OFFLINE].get("rests", [])
	check(absf(float(last[1]) - floor_y - LIFT) < 0.011 and rests.size() == 1 and absf(float(rests[0][1]) - 10.3) < 0.011, "a character who logged out on the upper floor stands on it again (y %.2f), a rest point on the ground floor stays (%s)" % [float(last[1]), str(rests)])
	loaded._dirty = true
	loaded.save()
	var header: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "/world_items.json")) as Dictionary
	check(bool(header.get("walls_4m", false)), "a save writes the walls_4m mark in the header")
	var again = _server(DIR)
	var same: Dictionary = _pairs(loaded, again)
	var moved_again: Array = []

	for id in loaded._items:
		if not same.has(id) or absf(_y(again, int(same[id])) - _y(loaded, id)) > 0.011:
			moved_again.append(id)

	check(moved_again.is_empty() and absf(float(again._characters[OFFLINE]["last"]["pos"][1]) - float(last[1])) < 0.011, "saved and loaded again, nothing is lifted a second time (%s)" % str(moved_again.slice(0, 3)))


# An old stair is 2.4 m long and stands with its foot on a foundation top. The update makes it 4.0 m: its middle moves 0.8 m toward its top (local -Z, the run's
# way up), so its foot stays; a stair on the ground gives the same.
func _stair_checks() -> void:
	_wipe(DIR)
	var old = _old_server(DIR)
	old.peer_connected_hello(1, KEY)
	var made: int = _put(old, "stairs_wood_kit", Vector3(450.0, 10.0, 450.0), 0)
	check(made > 0, "an old stair stands on the ground (%s)" % str(said.slice(-2)))

	if made < 0:
		return

	var at: Vector3 = old._items[made]["pos"]
	var yaw: float = float(old._items[made]["struct"]["yaw"])
	old._dirty = true
	old.save()
	_strip_mark(DIR)
	var loaded = _server(DIR)
	var flat: Vector2 = Rules.world_of({"pos": at, "yaw": yaw}, Vector2(0.0, -Rules.WALLS_STAIR_SHIFT_M))
	var stair: int = _only(loaded, "stairs_wood")   # new ids after a load, and the stair moves along its run: found by kind
	var now: Vector3 = loaded._items[stair]["pos"] if stair > 0 else Vector3.INF
	check(absf(now.x - flat.x) < 0.011 and absf(now.z - flat.y) < 0.011 and absf(now.y - at.y) < 0.011 and absf(Vector2(now.x - at.x, now.z - at.z).length() - Rules.WALLS_STAIR_SHIFT_M) < 0.011, "an old stair moves 0.8 m toward its top and keeps its height (%s -> %s)" % [str(at), str(now)])
	loaded._dirty = true
	loaded.save()
	var again = _server(DIR)
	var stair_again: int = _only(again, "stairs_wood")
	check(stair_again > 0 and again._items[stair_again]["pos"].is_equal_approx(now), "the stair is not moved again at the next load")


# A wall site on a foundation site stays, a ceiling site on the wall site rises 1.6 m (a site on a site), and the wall site keeps what was put into it.
func _site_checks() -> void:
	_wipe(DIR)
	var blueprints: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json")) as Dictionary)["blueprints"]
	var old = _old_server(DIR)
	old.peer_connected_hello(1, KEY)
	old.action(1, Net.ACT_ADMIN_GIVE, old.table.number_of("stone_hammer"), 0, 1, Vector3.ZERO)   # a blueprint is set down from a hammer on the hand bar
	var top: float = _wall_top(old)
	var sites: Array = []

	for step in [["foundation_section", Vector3(600.0, 10.0, 400.0)], ["wall_section", Vector3(598.8, 10.3, 397.8)], ["floor_section", Vector3(599.0, top, 398.1)]]:
		var next: int = old._next_id
		var at: Vector3 = step[1]
		old.report_position(1, Vector3(at.x, 10.0, at.z + 2.0))
		old.action(1, Net.ACT_PLACE_BLUEPRINT, int(blueprints[str(step[0])]["number"]), 0, 0, at)
		sites.append(next if old._items.has(next) and old._items[next]["struct"].has("site") else -1)

	check(sites.all(func(id): return int(id) > 0), "an old world has a foundation site, a wall site on it and a ceiling site on the wall site (%s)" % str(sites))

	if not sites.all(func(id): return int(id) > 0):
		return

	var need: Array = (blueprints["wall_section"]["cost"] as Array)[0]
	old._items[sites[1]]["struct"]["site"]["have"] = {str(need[0]): 1}
	var ceiling_was: float = _y(old, sites[2])
	var wall_was: float = _y(old, sites[1])
	old._dirty = true
	old.save()
	_strip_mark(DIR)
	var loaded = _server(DIR)
	var kept: Dictionary = _pairs(old, loaded)
	var now: Array = sites.map(func(id): return int(kept.get(id, -1)))
	check(absf(_y(loaded, now[0]) - 10.0) < 0.011 and absf(_y(loaded, now[1]) - wall_was) < 0.011 and absf(_y(loaded, now[2]) - ceiling_was - LIFT) < 0.011, "the wall site stays, the ceiling site on it rises 1.6 m (wall %.2f, ceiling %.2f)" % [_y(loaded, now[1]), _y(loaded, now[2])])
	check(now[1] > 0 and int(loaded._items[now[1]]["struct"]["site"]["have"].get(str(need[0]), 0)) == 1, "the wall site keeps what was put into it")


# A save stopped after the area files and characters.json but before the header is read from the files of the save before (the header says: not lifted yet): the step
# runs on those and the world and the character come out lifted once, the same as the first time (the files of one save, test_save_set.gd).
func _stopped_save_checks() -> void:
	_wipe(DIR)
	var old = _old_server(DIR)
	old.peer_connected_hello(1, KEY)
	old.peer_connected_hello(2, OFFLINE)
	var ids: Dictionary = _build_house(old, 500.0, 400.0)
	var floor_y: float = _wall_top(old) + Rules.CEILING_TOP_M
	old._characters[OFFLINE]["last"] = {"pos": [500.5, floor_y, 400.5], "t": 1, "left": "deliberate"}
	old._dirty = true
	old.save()
	_strip_mark(DIR)
	var first = _server(DIR)
	var first_y: Dictionary = {}

	for id in first._items:
		first_y[id] = _y(first, id)

	first._dirty = true
	first.save()
	_copy(DIR, COPY)   # the store after the second save; its header (the last file) is the one that did not land
	var head: String = COPY + "/world_items.json"
	check(_all_placed(ids) and FileAccess.file_exists(head + ".prev"), "the save keeps the header it replaced (%s)" % str(said.slice(-2)))
	DirAccess.copy_absolute(head + ".prev", head)
	var second = _server(COPY)
	var kept: Dictionary = _pairs(first, second)
	var differ: Array = []

	for id in first_y:
		if not kept.has(id) or absf(_y(second, int(kept[id])) - float(first_y[id])) > 0.011:
			differ.append(id)

	var last: Array = second._characters[OFFLINE]["last"]["pos"]
	check(differ.is_empty() and absf(float(last[1]) - floor_y - LIFT) < 0.011, "a save stopped before its header loads from the old files and lifts once (%s; character y %.2f)" % [str(differ.slice(0, 3)), float(last[1])])


func _row(cfg: Dictionary, kind: String, pos: Vector3, yaw: float = 0.0) -> Dictionary:
	return {"pos": pos, "state": int(cfg["structures"][kind]["state"]), "yaw": yaw}


# Rows built with the old config: what the shared rule gives without a server.
func _function_checks() -> void:
	var live: Dictionary = Rules.load_config()
	var old: Dictionary = Rules.walls_were(live)
	check(is_equal_approx(float(old["structures"]["wall_section"]["height_m"]), 2.4) and is_equal_approx(float(old["structures"]["stairs_wood"]["footprint_z"]), 2.4) and is_equal_approx(float(live["structures"]["wall_section"]["height_m"]), 4.0), "walls_were gives the old 2.4 m rows and leaves the live config alone")
	var slab: Dictionary = _row(old, "foundation_section", Vector3(0.0, 10.0, 0.0))
	var wall: Dictionary = _row(old, "wall_section", Vector3(-1.0, 10.3, -2.0))   # on the slab's edge, at a wall anchor
	var stacked: Dictionary = _row(old, "wall_section", Vector3(-1.0, 12.7, -2.0))
	var gable: Dictionary = _row(old, "wooden_gable", Vector3(-1.0, 15.1, -2.0))
	var side: Dictionary = _row(old, "wall_section", Vector3(1.0, 10.3, -2.0))
	var panel: Dictionary = _row(old, "roof_section", Vector3(-1.0, 13.7, -3.0))   # rises from the ground wall's top (its middle half a rise, 1.0 m, over it and a run out)
	var built: Dictionary = Rules.wall_lifts(old, [slab, wall, stacked, gable, side, panel])
	var lifts: Array = built["lifts"]
	check(absf(float(lifts[0])) < 0.01 and absf(float(lifts[1])) < 0.01 and absf(float(lifts[4])) < 0.01, "a foundation and the walls on it do not rise (%s)" % str(lifts))
	check(absf(float(lifts[2]) - LIFT) < 0.01, "a wall stacked on a wall rises 1.6 m (%s)" % str(lifts))
	check(absf(float(lifts[5]) - LIFT) < 0.01, "a roof panel on a ground wall top rises 1.6 m with it (%s)" % str(lifts))
	check((built["notes"] as Array).any(func(n): return int(n[0]) == 3 and str(n[1]) == "gable"), "a gable on the stacked walls that rose past the panel beside it is listed (%s)" % str(built["notes"]))
	# Gate review of #2592: a thing hung on the outer face of a wall, with no piece under it, takes that wall's lift (section 7 item 2).
	check(absf(Rules.lift_under([slab, wall, stacked, gable, side, panel], built, Vector3(-1.0, 14.0, -2.3)) - LIFT) < 0.01, "a lantern on the outer face of the stacked wall rises 1.6 m with it")
	check(absf(Rules.lift_under([slab, wall, stacked, gable, side, panel], built, Vector3(-1.0, 11.5, -2.3))) < 0.01, "a lantern on the outer face of the ground wall stays")
	var sconce: Dictionary = _row(old, "torch_sconce", Vector3(-1.0, 14.0, -2.3))
	var lit: Dictionary = Rules.wall_lifts(old, [slab, wall, stacked, sconce])
	check(absf(float(lit["lifts"][3]) - LIFT) < 0.01, "a torch sconce row on the outer face of the stacked wall rises 1.6 m with it (%s)" % str(lit["lifts"]))
	var on_old: Dictionary = _row(old, "wooden_gable_65_2", Vector3(1.0, 12.7, -2.0))
	var twin: Dictionary = Rules.wall_lifts(old, [slab, side, on_old])
	check(absf(float(twin["lifts"][2]) - LIFT) < 0.01, "an old second-row gable on a ground wall top rises 1.6 m with the wall (%s)" % str(twin["lifts"]))

	# A ceiling cell on the tops of two walls (snap finds it with either one gone, so no one wall is named): it rises with them.
	var wall_a: Dictionary = _row(old, "wall_section", Vector3(-1.0, 10.3, -2.0), 0.0)
	var wall_b: Dictionary = _row(old, "wall_section", Vector3(-2.0, 10.3, -1.0), 90.0)
	var cell: Dictionary = _row(old, "floor_section", Vector3(-1.0, 12.7, -1.0))
	var roofed: Dictionary = Rules.wall_lifts(old, [slab, wall_a, wall_b, cell])
	check(absf(float(roofed["lifts"][3]) - LIFT) < 0.01 and absf(float(roofed["lifts"][1])) < 0.01, "a ceiling cell on two ground walls rises 1.6 m (%s)" % str(roofed["lifts"]))

	# A loop of support: two ceiling cells beside each other with nothing under either end the pass with a lift for each.
	var cell_a: Dictionary = _row(old, "floor_section", Vector3(30.0, 12.7, 0.0))
	var cell_b: Dictionary = _row(old, "floor_section", Vector3(32.0, 12.7, 0.0))
	var tangle: Dictionary = Rules.wall_lifts(old, [cell_a, cell_b])
	check((tangle["lifts"] as Array).size() == 2 and (tangle["lifts"] as Array).all(func(v): return is_finite(float(v)) and float(v) >= 0.0), "a loop of support ends with a lift for every piece (%s, notes %s)" % [str(tangle["lifts"]), str(tangle["notes"])])

	# A stair that meets a piece after the update is listed; a stair beside nothing is not.
	var stair_state: int = int(live["structures"]["stairs_wood"]["state"])
	var after: Array = [{"pos": Vector3(70.0, 10.0, 70.0), "state": stair_state, "yaw": 0.0}, {"pos": Vector3(70.0, 10.3, 68.5), "state": int(live["structures"]["wall_section"]["state"]), "yaw": 0.0}, {"pos": Vector3(90.0, 10.0, 90.0), "state": stair_state, "yaw": 0.0}]
	check(Rules.stair_meets(live, after, 0) and not Rules.stair_meets(live, after, 2), "a stair that now meets a wall is listed, a stair on its own is not")
