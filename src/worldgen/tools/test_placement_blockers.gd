extends SceneTree

# What a blueprint's footprint takes in (R-BUILD-BLUEPRINT-BLOCKERS, QA #243, coordinator 1 Jan 2027). A boulder (or a piece of its broken rock),
# a stump and a garden bed refuse a new piece, with a plain reason; grass and bushes under a ground piece break, and what they give waits on the
# site (saved with it) until its first material, when it drops behind that player; a site taken down before that gets them back and drops nothing;
# cleared plants grow back where nothing stands over them; a dropped thing is moved, never destroyed; a town crew builds as before; the ghost's test (held_item _blocked_why) is the server's.
#   godot --headless --path . --script res://src/worldgen/tools/test_placement_blockers.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const HeldScript := preload("res://src/client/held_item.gd")
const FloraScript := preload("res://src/stream/server_flora.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const Rules := preload("res://src/shared/placement_rules.gd")
const RockSkirt := preload("res://src/shared/rock_skirt.gd")

const GRASS := 22   # data/tables/flora.json ids
const GORSE := 14
const STUMP := 132

# One tall grass at `at` (the calls server_flora makes of the placer for cut, uncut, plants_near and their save).
class FakePlacer:
	var chunk_m: float = 64.0
	var at: Vector3

	func normalize(chunk: Vector2i) -> Vector2i:
		return chunk

	func chunk_origin(chunk: Vector2i) -> Vector2:
		return Vector2(chunk) * chunk_m

	func chunk_items(chunk: Vector2i, _trees_only: bool = false) -> Dictionary:
		var here: bool = chunk == Vector2i(floori(at.x / chunk_m), floori(at.z / chunk_m))
		return {"ids": PackedInt32Array([(22 << 16) | 1] if here else []), "positions": PackedVector3Array([at] if here else []),
				"heights": PackedFloat32Array([0.5] if here else []), "yaws": PackedFloat32Array([0.0] if here else [])}

	func species_by_id(_id: int) -> Dictionary:
		return {}

	func species_of(_id: int) -> Dictionary:
		return {"kind": "plant"}


var failures: int = 0
var items
var said: Array = []
var plants: Array = []   # [chunk, id, position, height, planted], as server_flora.plants_near gives them
var cuts: Array = []
var gone: Dictionary = {}   # cut plant rows by id, until uncut
var days: float = 0.0
var foundation: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func cut(_chunk: Vector2i, id: int) -> void:
	cuts.append(id)

	for row in plants.duplicate():
		if row[1] == id:
			gone[id] = row
			plants.erase(row)


func uncut(_chunk: Vector2i, ids: Array) -> void:
	for id in ids:
		if gone.has(id):
			plants.append(gone[id])
			gone.erase(id)


func server(dir: String):
	var made = ItemsScript.new()
	made.send_full = func(_p, _b): pass
	made.send_slots = func(_p, _b): pass
	made.send_world_items = func(_p, _a, _r): pass
	made.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	made.send_notice = func(_p, t): said.append(str(t))
	made.ground_height = func(_x, _z): return 10.0
	made.flora_plants_near = func(at: Vector3, reach: float): return plants.filter(func(row): return Vector2(row[2].x - at.x, row[2].z - at.z).length() <= reach)
	made.cut_tree = cut
	made.uncut_plants = uncut
	made.game_seconds = func(): return days * 86400.0
	made.restore_wait_s = 0.0
	made.setup(ItemTableScript.load_default(), dir)
	made._goals_loaded = true
	made.peer_connected_hello(1, "blockers01")
	made.report_position(1, Vector3(0.0, 10.0, 0.0))
	made.vitals_of(1)["weight"] = 2000.0
	return made


func look_back() -> void:
	items._regrow_next_ms = 0
	items._regrow_tick()


func plant(species: int, slot: int, at: Vector3, height: float = 0.5) -> int:
	var id: int = (species << 16) | slot
	plants.append([Vector2i(0, 0), id, at, height, false])
	return id


func add(record: Dictionary, filed: bool = false) -> int:   # filed: also in the server's near-lookup grid, as a loaded or dropped record is (_ids_near finds it)
	var id: int = items._next_id
	items._items[id] = record
	items._next_id += 1

	if filed:
		items._grid_add(id, record)

	return id


func boulder(at: Vector3, radius: float, skirt: Array = []) -> int:
	var info: Dictionary = {"radius": radius, "total": 50}

	if not skirt.is_empty():
		info["skirt"] = skirt
		info["sv"] = 0

	return add({"number": items.table.number_of("stone"), "count": 50, "pos": at, "left": 1.0e9, "wear": 0, "boulder": info})


# The player stands 3 m behind `lot` (+z) and sets down a log foundation there. Gives the new site's id, 0 when refused.
func place(lot: Vector3, flags: int = 0) -> int:
	said.clear()
	items.report_position(1, lot + Vector3(0.0, 0.0, 3.0))
	var id: int = items._next_id
	items.action(1, Net.ACT_PLACE_BLUEPRINT, foundation, flags, 0, lot)
	return id if items._items.has(id) and items._items[id].has("struct") else 0


# The loose stacks of `number` within 12 m of `lot`.
func stacks(number: int, lot: Vector3) -> Array:
	var out: Array = []

	for k in items._items:
		var it: Dictionary = items._items[k]

		if int(it.get("number", 0)) == number and not it.has("struct") and not it.has("boulder") and (it["pos"] as Vector3).distance_to(lot) < 12.0:
			out.append(it)

	return out


# The blueprint site standing at `at` (a reload gives it a new id), 0 when none.
func site_by(at: Vector3) -> int:
	for k in items._items:
		var it: Dictionary = items._items[k]

		if it.has("struct") and (it["struct"] as Dictionary).has("site") and (it["pos"] as Vector3).distance_to(at) < 0.05:
			return int(k)

	return 0


# A check the rest of the test needs: on a FAIL it ends the test at once (a missing record would only give script errors, then the 300 s timeout).
func need(ok: bool, what: String) -> void:
	check(ok, what)

	if not ok:
		print("placement blockers: stopped after a failed step, %d failures" % failures)
		quit(1)


func outside(at: Vector3, lot: Vector3) -> bool:
	return absf(at.x - lot.x) > 2.0 or absf(at.z - lot.z) > 2.0


func _init() -> void:
	var dir: String = "user://test_placement_blockers"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	create_timer(60.0).timeout.connect(func():
		print("FAIL placement blockers: still running after 60 s (a script error stopped _init); %d failures before" % failures)
		quit(1))
	items = server(dir)
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_hammer"), 0, 1, Vector3.ZERO)
	need(Array(items.inventory_of(1).numbers).has(items.table.number_of("stone_hammer")), "the player holds a stone hammer")
	var bps: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json")) as Dictionary)["blueprints"]
	foundation = int(bps["log_foundation"]["number"])

	# A boulder in the footprint, and one beside it.
	var lot: Vector3 = Vector3(100.0, 10.0, 0.0)
	var rock: int = boulder(lot + Vector3(1.0, 0.0, 0.0), 1.0)
	check(place(lot) == 0 and said.has("A boulder is in the way: break it first."), "a boulder in the footprint refuses (%s)" % str(said))
	items._items[rock]["pos"] = lot + Vector3(4.0, 0.0, 0.0)
	var site: int = place(lot)
	check(site != 0, "a boulder beside the footprint does not (%s)" % str(said))

	# A piece already standing in a boulder stays, and the hammer still works on it.
	items._items[rock]["pos"] = lot
	said.clear()
	items.report_position(1, lot + Vector3(0.0, 0.0, 3.0))
	items._gather_site(1, items.inventory_of(1), site, Array(items.inventory_of(1).numbers).find(items.table.number_of("stone_hammer")))   # the hammer's pack slot, as _repair_struct passes
	check(items._items.has(site) and not said.any(func(s): return str(s).contains("in the way")), "a standing site in a boulder is still worked (%s)" % str(said))

	# A piece of broken rock blocks as a boulder does; a player's placing strips no talus.
	lot = Vector3(140.0, 10.0, 0.0)
	var info: Dictionary = {"radius": 3.0, "skirt": [0.0, 0.0, 0.0], "sv": 0}
	var chunk_off: Vector3 = Vector3.ZERO   # the farthest chunk of this talus: its rock stays clear of the footprint

	for n in RockSkirt.chunk_count(0):
		var off: Vector3 = RockSkirt.chunk_spot(Vector3.ZERO, info, n)
		chunk_off = off if off.length() > chunk_off.length() else chunk_off

	boulder(lot - Vector3(chunk_off.x, 0.0, chunk_off.z), 3.0, [0.0, 0.0, 0.0])
	var rock_at_m: float = Vector2(chunk_off.x, chunk_off.z).length()
	check(rock_at_m - 3.0 > 2.9 and place(lot) == 0 and said.has("A boulder is in the way: break it first."), "a piece of broken rock in the footprint refuses, its rock %.1f m off (%s)" % [rock_at_m, str(said)])
	lot = Vector3(180.0, 10.0, 0.0)
	var far_rock: int = boulder(lot - Vector3(8.2, 0.0, 0.0), 1.0, [0.0, 0.0, 0.0, 1])   # its field ends 5.9 m off; the old strip reached 8.3 m
	check(place(lot) != 0 and (items._items[far_rock]["boulder"] as Dictionary).has("skirt"), "placing near a talus takes none of it off (%s)" % str(said))

	# A stump: a felled tree's, and the wild one.
	lot = Vector3(220.0, 10.0, 0.0)
	var tree: int = add({"number": items.table.number_of("stone"), "count": 1, "pos": lot, "left": 1.0e9, "wear": 0, "tree": {"state": 4, "radius": 0.4}})
	check(place(lot) == 0 and said.has("A stump is in the way: dig it out first."), "a felled tree's stump refuses (%s)" % str(said))
	items._items.erase(tree)
	plant(STUMP, 1, lot + Vector3(1.0, 0.0, 1.0))
	check(place(lot) == 0 and said.has("A stump is in the way: dig it out first.") and cuts.is_empty(), "a wild stump refuses and stays (%s)" % str(said))
	plants.clear()

	# A garden bed is a building: nothing is placed over it and nothing under the footprint breaks.
	lot = Vector3(260.0, 10.0, 0.0)
	add({"number": items.table.number_of("tilled_bed"), "count": 1, "pos": lot, "left": 1.0e9, "wear": 0, "struct": {"kind": "tilled_bed", "yaw": 0.0}})
	plant(GRASS, 2, lot + Vector3(-1.0, 0.0, 0.0))
	check(place(lot) == 0 and said.any(func(s): return str(s).begins_with("Something is in the way: ")) and cuts.is_empty(), "a garden bed refuses (%s)" % str(said))
	plants.clear()

	# Grass and a bush go at once; what they give waits on the site; dropped things and loose sticks stay until the first material.
	lot = Vector3(300.0, 10.0, 0.0)
	var grass_a: int = plant(GRASS, 3, lot + Vector3(1.0, 0.0, 0.0))
	var grass_b: int = plant(GRASS, 4, lot + Vector3(-1.0, 0.0, -1.0))
	var bush: int = plant(GORSE, 5, lot + Vector3(0.0, 0.0, 1.0), 1.2)
	var beside: int = plant(GRASS, 6, lot + Vector3(5.0, 0.0, 0.0))
	var axe: int = items.table.number_of("stone_axe")
	var thatch_n: int = items.table.number_of("thatch")
	var stick_n: int = items.table.number_of("stick")
	var axe_at: Vector3 = lot + Vector3(-1.5, 0.0, 0.5)
	items.drop_in_world(axe, 1, axe_at, 0, 0.0, NAN, NAN, "someoneelse99")   # another player's drop
	var carried: PackedInt32Array = items.inventory_of(1).counts.duplicate()
	site = place(lot)
	check(site != 0, "a foundation goes down over grass and a bush (%s)" % str(said))
	check(cuts.has(grass_a) and cuts.has(grass_b) and cuts.has(bush) and not cuts.has(beside), "what lies under it is cut, what lies beside it is not (%s)" % str(cuts))
	check((stacks(axe, lot)[0]["pos"] as Vector3).distance_to(axe_at) < 0.1, "placing moves no dropped thing (%s)" % str(stacks(axe, lot)))
	var kept: Dictionary = items._items[site]["struct"]["site"].get("cleared", {})
	check(stacks(thatch_n, lot).is_empty() and stacks(stick_n, lot).is_empty() and items.inventory_of(1).counts == carried, "nothing is harvested yet")
	check(int((kept.get("yield", {}) as Dictionary).get(str(thatch_n), 0)) >= 4 and (kept.get("spots", []) as Array).size() == 3, "the site keeps two tufts' thatch and three spots (%s)" % str(kept))

	# Taken down with nothing in it: the plants stand again and nothing dropped.
	items._take_down_site(1, items.inventory_of(1), site)
	look_back()
	check(gone.is_empty() and plants.size() == 4 and stacks(thatch_n, lot).is_empty() and stacks(stick_n, lot).is_empty(), "taking the bare site down puts the plants back and drops nothing")
	check((stacks(axe, lot)[0]["pos"] as Vector3).distance_to(axe_at) < 0.1, "and has moved nothing")

	# A restart between placing and the first hit loses nothing.
	site = place(lot)
	items.save()
	items._finish_writer()
	var site_at: Vector3 = items._items[site]["pos"]
	items = server(dir)
	site = site_by(site_at)   # a player's piece takes a new world id at a load (only a town's keeps its id: _world_item_row id_rows)
	need(site != 0, "the site comes back from the save at %s" % str(site_at))

	if site == 0:
		return

	kept = (items._items[site]["struct"]["site"] as Dictionary).get("cleared", {})
	check((kept.get("spots", []) as Array).size() == 3 and (kept.get("yield", {}) as Dictionary).has(str(thatch_n)) and items._regrow.size() >= 3, "the spots and the yield come back from the save (%s)" % str(kept))
	items.report_position(1, lot + Vector3(0.0, 0.0, 3.0))
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone"), 0, 2, Vector3.ZERO)
	add({"number": stick_n, "count": 3, "pos": lot + Vector3(1.5, 0.0, -1.5), "left": 1.0e9, "scatter": "blockers_stick"}, true)   # in the grid: the sweep finds loose things by _ids_near
	items._gather_site(1, items.inventory_of(1), site, Array(items.inventory_of(1).numbers).find(items.table.number_of("stone_hammer")))   # the hammer's pack slot, as _repair_struct passes
	var axes: Array = stacks(axe, lot)
	check(axes.size() == 1 and (axes[0]["pos"] as Vector3).distance_to(lot + Vector3(-2.3, 0.0, 0.5)) < 0.1 and str(axes[0].get("by", "")) == "someoneelse99", "the first material sets the other player's axe just outside the nearest edge (%s)" % str(axes))
	check(items._taken.has("blockers_stick") and stacks(stick_n, lot).all(func(it): return not it.has("scatter") and it["pos"].z > lot.z + 2.0), "the loose sticks drop with the yield (%s)" % str(stacks(stick_n, lot)))
	var thatch: Array = stacks(thatch_n, lot)
	var sticks: Array = stacks(stick_n, lot)
	check(thatch.size() == 1 and int(thatch[0]["count"]) >= 4 and outside(thatch[0]["pos"], lot) and thatch[0]["pos"].z > lot.z, "the first material drops one stack of thatch behind the player (%s)" % str(thatch))
	check(not sticks.is_empty() and stacks(items.table.number_of("leaves"), lot).is_empty(), "the bush gives its hand yield, no axe yield (%s)" % str(sticks))
	check(not (items._items[site]["struct"]["site"] as Dictionary).has("cleared"), "once only")

	# They grow back by the hand-pick timer, but not under a structure.
	days = 4.0
	look_back()
	check(gone.size() == 3, "not under the site")
	items._items.erase(site)
	days = 8.0
	look_back()
	check(gone.is_empty(), "with nothing over them they grow back")

	# What a foundation's levelling cuts waits on the site too.
	lot = Vector3(340.0, 10.0, 0.0)
	site = place(lot)
	items.level_cut([1, lot + Vector3(0.0, 0.0, 5.0), site], Vector2i(0, 0), (GRASS << 16) | 7, lot + Vector3(2.5, 0.0, 0.0), 0.5)
	check(stacks(thatch_n, lot).is_empty() and ((items._items[site]["struct"]["site"] as Dictionary).get("cleared", {}).get("yield", {}) as Dictionary).has(str(thatch_n)), "grass cut by the levelling is kept on the site")

	# A saved plan: the clear piece goes down, the blocked one is refused by name.
	lot = Vector3(380.0, 10.0, 0.0)
	boulder(lot + Vector3(4.0, 0.0, 0.0), 1.0)
	check(place(lot, Rules.PLAN_PLACE_FLAG + Rules.PLAN_FIRST_FLAG) != 0, "a plan's clear piece goes down (%s)" % str(said))
	check(place(lot + Vector3(4.0, 0.0, 0.0), Rules.PLAN_PLACE_FLAG) == 0 and said.has("A boulder is in the way: break it first."), "its blocked piece is refused by name (%s)" % str(said))

	# A town crew builds as before.
	lot = Vector3(420.0, 10.0, 0.0)
	boulder(lot, 1.0)
	plant(GRASS, 8, lot + Vector3(1.0, 0.0, 0.0))
	var cut_before: int = cuts.size()
	var got: Dictionary = items.crew_place_piece(foundation, lot, 0, 0, "town_1")
	check(got.has("id") and cuts.size() == cut_before, "a crew places over a boulder and breaks nothing (%s)" % str(got))
	plants.clear()

	# A mine mouth and a bridge ramp take the blockers too (server_mines place, server_bridges place).
	lot = Vector3(560.0, 10.0, 0.0)
	var mine_bp: Dictionary = items._blueprints[int(items._blueprint_of_kit["mine_shaft"])]
	var mouth_rock: int = boulder(lot, 1.0)
	items.report_position(1, lot + Vector3(0.0, 0.0, 3.0))
	check(items._mines.place(1, lot, 0, items._mines.PITCH_OFFSET, mine_bp) == "A boulder is in the way: break it first.", "a boulder at a mine mouth refuses (%s)" % str(said))
	items._items.erase(mouth_rock)
	add({"number": items.table.number_of("tilled_bed"), "count": 1, "pos": lot, "left": 1.0e9, "struct": {"kind": "tilled_bed", "yaw": 0.0}})
	check(items._mines.place(1, lot, 0, items._mines.PITCH_OFFSET, mine_bp).begins_with("Something is in the way: "), "a garden bed at a mine mouth refuses (%s)" % str(said))
	lot = Vector3(600.0, 10.0, 0.0)
	var bridge_bp: Dictionary = {}

	for number in items._blueprints:
		if str(items._blueprints[number].get("structure", "")) == "crude_log_bridge":
			bridge_bp = items._blueprints[number]

	boulder(lot, 1.0)
	items.report_position(1, lot + Vector3(0.0, 0.0, 3.0))
	check(items._bridges.place(1, lot, 0, 0, "crude_log_bridge", bridge_bp) == "A boulder is in the way: break it first.", "a boulder at a bridge ramp refuses (%s)" % str(said))

	# The real flora store (server_flora): the cut is saved, survives a reload, and comes off again.
	lot = Vector3(460.0, 10.0, 0.0)
	var placer: FakePlacer = FakePlacer.new()
	placer.at = lot + Vector3(1.0, 0.0, 0.0)
	var chunk: Vector2i = Vector2i(floori(placer.at.x / placer.chunk_m), floori(placer.at.z / placer.chunk_m))
	var flora_id: int = (GRASS << 16) | 1
	var flora = FloraScript.new()
	flora.setup(placer, dir)
	flora.items_of(chunk)   # placed, as a chunk round a player is
	items.flora_plants_near = flora.plants_near
	items.cut_tree = func(c: Vector2i, id: int): flora.cut(c, id)
	items.uncut_plants = func(c: Vector2i, ids: Array):
		for id in ids:
			flora.uncut(c, id)
	site = place(lot)
	flora.save_removed(true)
	var again = FloraScript.new()
	again.setup(placer, dir)
	check(site != 0 and flora.plants_near(lot, 3.0).is_empty() and again.removed_in(chunk).has(flora_id), "the store cuts the grass and the cut survives a reload (%s)" % str(said))
	items._take_down_site(1, items.inventory_of(1), site)
	look_back()
	flora.save_removed(true)
	again = FloraScript.new()
	again.setup(placer, dir)
	check(flora.plants_near(lot, 3.0).size() == 1 and again.removed_in(chunk).is_empty(), "taking the site down puts it back, saved")

	# The shared test and the ghost's.
	var at: Vector3 = Vector3(0.0, 10.0, 0.0)
	var box: Array = Rules.clear_box(items._structures_cfg, "log_foundation", at, 0.0, true)
	check(Rules.blocker(box, [Rules.boulder_thing(1.0, 0.0, 1.0, 10.7)]) == "boulder" and Rules.blocker(box, [Rules.boulder_thing(4.0, 0.0, 1.0, 10.7)]) == "", "clear_box takes in a rock in the footprint only")
	check(Rules.blocker(box, [Rules.boulder_thing(0.0, 0.0, 1.0, 8.0)]) == "", "a rock buried well under the base does not block")
	var held = HeldScript.new()
	held._placement = items._structures_cfg
	check(held._blocked_why("log_foundation", at, 0.0, true, [[1.0, 0.0, 0.4, 10.0, 10.6, "stump"]], []) == "stump", "the ghost goes red over a stump")
	var bed_rows: Array = [{"pos": at, "state": int(items._structures["tilled_bed"]["state"]), "yaw": 0.0}]
	check(held._bed_rows(bed_rows).size() == 1 and held._blocked_why("log_foundation", at, 0.0, true, [], bed_rows) == "garden", "and over a garden bed")
	check(held._blocked_why("log_foundation", at, 0.0, true, [], []) == "", "and green on clear ground")
	check(Rules.reason_text("boulder") == "a boulder is in the way: break it first" and Rules.reason_text("steep") == "the ground is too steep here: dig or fill it level first", "the captions' words")
	held.free()

	print("placement blockers: %d failures" % failures)
	items._finish_writer()
	quit(1 if failures > 0 else 0)
