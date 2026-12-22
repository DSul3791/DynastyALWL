extends SceneTree

# Client cost of a grown town's world rows (coordinator 22 Dec 2026: client frame time in and near a grown town). The E prompt's probes run five
# times a second, the held light's fire check and the walk's roll check every frame or tenth of a second, and each walked every world row.
# A town of 5,600 rows (walls, floors, roofs, doors, chests, stations, lit fires and lanterns, loose items) round the player:
#   - every check answers the same from the near rows (inventory_view _rows_near) as from all rows, at 12 spots on a walk through it;
#   - the checks together cost at most half of what walking every row costs, and under CHECKS_MS a pass.
# Run: godot --headless --path . --script res://src/worldgen/tools/test_town_frame_cost.gd

const ViewScript := preload("res://src/client/inventory_view.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const LogPile := preload("res://src/shared/log_pile.gd")
const LyingLogs := preload("res://src/shared/lying_logs.gd")

const SIDE_M := 160.0       # the town is this wide, the player walks through its middle
const PIECES := 5200
const LOOSE := 400
const LIGHTS := 60
const CHECKS_MS := 3.0      # one pass of every check, near rows (PROVISIONAL: a quarter of a 60 fps frame at five passes a second)

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _initialize() -> void:
	var town: Node3D = Node3D.new()
	get_root().add_child(town)
	var view: Node = ViewScript.new()
	view.table = ItemTableScript.load_default()
	view._root = town
	var here: Array = [Vector3.ZERO]
	var look: Array = [Vector3(0.0, 0.0, -1.0)]
	view._ground_below = func(_at: Vector3) -> float: return 0.0
	view._player_position = func() -> Vector3: return here[0]
	view.view_direction = func() -> Vector3: return look[0]
	var states: Array = _town_states(view)
	check(states.size() >= 6, "the town has walls, floors, roofs, doors, chests and stations (%d kinds)" % states.size())
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2212
	var next_id: int = 1000

	for n in PIECES:
		var state: int = int(states[n % states.size()])
		_add(view, next_id, state, 0, Vector3(rng.randf_range(-SIDE_M, SIDE_M) * 0.5, 0.0, rng.randf_range(-SIDE_M, SIDE_M) * 0.5), false)
		next_id += 1

	for n in LIGHTS:
		_add(view, next_id, 1, 0, Vector3(rng.randf_range(-SIDE_M, SIDE_M) * 0.5, 0.0, rng.randf_range(-SIDE_M, SIDE_M) * 0.5), true)   # a lit campfire
		next_id += 1

	var stone: int = view.table.number_of("stone")

	for n in LOOSE:
		_add(view, next_id, 0, stone, Vector3(rng.randf_range(-SIDE_M, SIDE_M) * 0.5, 0.0, rng.randf_range(-SIDE_M, SIDE_M) * 0.5), false)
		next_id += 1

	check(view._world.size() >= view.CLOSE_MIN_ROWS, "%d rows: the near rows are used" % view._world.size())
	var near_us: int = 0
	var full_us: int = 0
	var worst_us: int = 0
	var spots: int = 0

	for step in 12:   # a walk through the middle, turning as it goes
		here[0] = Vector3(-SIDE_M * 0.3 + float(step) * SIDE_M * 0.05, 0.0, float(step % 3) * 1.5)
		look[0] = Vector3(sin(float(step)), -0.2, -cos(float(step)))
		view.close_off = true
		var t0: int = Time.get_ticks_usec()
		var all_rows: Array = _pass(view)
		full_us += Time.get_ticks_usec() - t0
		view.close_off = false
		_pass(view)   # files every row in its ground cells the first time (not timed: again only when the row count changes unseen)
		t0 = Time.get_ticks_usec()
		var near_rows: Array = _pass(view)
		var took: int = Time.get_ticks_usec() - t0
		near_us += took
		worst_us = maxi(worst_us, took)
		spots += 1
		check(str(near_rows) == str(all_rows), "at %s the near rows give the same answers as all rows %s" % [str(here[0]), str(near_rows)])

	# A row added and one taken away while the near rows are built: the answers follow.
	var spot: Vector3 = here[0] + Vector3(1.0, 0.0, 0.0)
	look[0] = (spot + Vector3(0.0, 0.3, 0.0) - (here[0] + Vector3(0.0, 1.6, 0.0))).normalized()   # aimed at it
	_add(view, next_id, 1, 0, spot, true)
	check(view._nearest_fire() == next_id, "a fire lit beside the player is the nearest fire at once")
	view._forget(next_id)
	view.close_off = true
	var gone: int = view._nearest_fire()
	view.close_off = false
	check(view._nearest_fire() == gone, "and once it is gone the near rows agree with all rows again")

	# A big tree's stump (an everember's butt radius is about 4.4 m): struck on its far side, 4 m from its middle, as with every row.
	var stump_id: int = next_id + 1
	var stump_at: Vector3 = Vector3(SIDE_M * 0.6, 0.0, 0.0)
	var stump_node: Node3D = Node3D.new()
	view._root.add_child(stump_node)
	view._world[stump_id] = {"node": stump_node, "number": 0, "count": 1, "pos": stump_at, "state": 4, "light": null, "extra": {"radius": 4.4}}
	view._close_note(stump_id)
	var struck: Vector3 = stump_at + Vector3(-4.0, 0.5, 0.0)
	check(view.stump_near(struck) == stump_id, "a big stump is found when struck 4 m from its middle")

	# A log pile of 400 logs: its far end is reached as with every row, though its spot is tens of metres away.
	var pile_id: int = next_id + 2
	var pile_at: Vector3 = Vector3(0.0, 0.0, SIDE_M * 0.6)
	var pile_node: Node3D = Node3D.new()
	view._root.add_child(pile_node)
	view._world[pile_id] = {"node": pile_node, "number": view.table.number_of("log"), "count": 400, "pos": pile_at, "state": 0, "light": null, "log_pile": true, "pile_yaw": 0.0, "girth": 1.0}
	view._close_note(pile_id)
	var r: float = LyingLogs.LOG_R
	var far_end: Vector3 = LogPile.nearest(pile_at, 0.0, 400, r, pile_at + Vector3(0.0, 0.0, 10000.0))
	check(pile_at.distance_to(far_end) > view.CLOSE_LONG_M, "the pile runs %.0f m, past the widest filing" % pile_at.distance_to(far_end))
	here[0] = far_end + Vector3(0.5, 0.0, 0.0)
	view.close_off = true
	var pile_all: Array = view._nearest()
	view.close_off = false
	check(view._nearest() == pile_all and int(pile_all[0]) == pile_id, "at the pile's far end the near rows find the pile as all rows do (%s)" % str(pile_all))

	# The lit rows: every light switched on, then only the nearest MAX_FIRE_LIGHTS stay on.
	for id in view._world:
		if view._world[id]["light"] != null:
			(view._world[id]["light"] as Light3D).visible = true

	view._update_fire_lights()
	var shown: int = 0

	for id in view._world:
		if view._world[id]["light"] != null and (view._world[id]["light"] as Light3D).visible:
			shown += 1

	check(view._lit_ids.size() == LIGHTS and shown == view.MAX_FIRE_LIGHTS, "the lit rows hold the %d lights, and the nearest %d of them are on (%d rows, %d on)" % [LIGHTS, view.MAX_FIRE_LIGHTS, view._lit_ids.size(), shown])
	var near_ms: float = float(near_us) / 1000.0 / float(spots)
	var full_ms: float = float(full_us) / 1000.0 / float(spots)
	print("one pass of the checks: near rows %.2f ms (worst %.2f), every row %.2f ms" % [near_ms, float(worst_us) / 1000.0, full_ms])
	check(near_ms <= full_ms * 0.5, "the near rows cost at most half of walking every row (%.2f against %.2f ms)" % [near_ms, full_ms])
	check(float(worst_us) / 1000.0 <= CHECKS_MS, "a pass of every check takes at most %.1f ms (%.2f)" % [CHECKS_MS, float(worst_us) / 1000.0])
	# world_serial: terrain_client walks the rows for its grass clearings and world sounds only after it moves (_cleared_rows, the sound rows).
	# A row made or forgotten moves it; a station's store row sent again unchanged does not; its fire lit does.
	var serial: int = view.world_serial
	var store_id: int = next_id + 3   # past the stump and the log pile above
	_add(view, store_id, states[0], 0, spot, false)
	check(view.world_serial != serial, "a row made moves world_serial")
	serial = view.world_serial
	view._note_store(store_id, [store_id, 0, 1, spot, states[0], {"fill": 0}])
	check(view.world_serial == serial, "a store row sent again with no change in its fire leaves world_serial")
	view._note_store(store_id, [store_id, 0, 1, spot, states[0], {"fill": 2, "lit": true}])
	check(view.world_serial != serial, "the store's fire lit moves world_serial")
	serial = view.world_serial
	view._forget(store_id)
	check(view.world_serial != serial, "a row forgotten moves world_serial")
	view.free()
	town.queue_free()
	print("test_town_frame_cost: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


# The answers of every check the prompt pass, the held light and the walk ask, for the spot the player is at.
func _pass(view: Node) -> Array:
	var eye: Vector3 = view._player_position.call() + Vector3(0.0, 1.6, 0.0)
	var dir: Vector3 = view.view_direction.call()
	view._update_fire_lights()
	return [view._reticle_item(), view._nearest_fire(), view._nearest(), view._nearest_struct(true), view._container_near(), view.door_on_ray(eye, dir, view.DOOR_AIM_REACH_M),
		view.site_on_ray(eye, dir.normalized(), 8.0), view.fire_light_near(eye, 8.0), view.structure_id_near(eye + dir * 2.0), view.stump_near(eye), view.carcass_near(eye),
		view.loose_log_near(eye), view._flame_lights.size()]


# A world row as inventory_view keeps it, with a plain node (what is drawn does not change what the checks walk); a lit one carries its light.
func _add(view: Node, id: int, state: int, number: int, pos: Vector3, lit: bool) -> void:
	var node: Node3D = Node3D.new()
	node.position = pos
	var light: OmniLight3D = null

	if lit:
		light = OmniLight3D.new()
		light.name = "Light"
		node.add_child(light)

	view._root.add_child(node)
	view._world[id] = {"node": node, "number": number, "count": 1, "pos": pos, "state": state, "light": light, "yaw": float(id % 4) * 90.0}
	view._close_note(id)   # as inventory_view does for every row it makes


# Structure states a town is made of: walls, floors and roof panels, doors and doorways, chests and stations (structures.json).
func _town_states(view: Node) -> Array:
	var out: Array = []
	var picked: Dictionary = {}

	for kind in view._structures_cfg if not view._structures_cfg.is_empty() else _cfg(view):
		var def: Dictionary = view._structures_cfg[kind]
		var group: String = str(def.get("piece_kind", ""))

		if group == "" and str(def.get("use", "")) == "door":
			group = "door"
		elif group == "" and str(def.get("opening", "")) != "":
			group = "doorway"
		elif group == "" and int(def.get("slots", 0)) > 0:
			group = "chest"
		elif group == "" and str(def.get("station", "")) != "":
			group = "station"

		if group in ["wall", "floor", "roof_panel", "door", "doorway", "chest", "station"] and int(picked.get(group, 0)) < 3 and int(def.get("state", -1)) >= 5:
			picked[group] = int(picked.get(group, 0)) + 1
			out.append(int(def["state"]))

	return out


func _cfg(view: Node) -> Dictionary:
	view._structure_by_state(0)   # reads structures.json once
	return view._structures_cfg
