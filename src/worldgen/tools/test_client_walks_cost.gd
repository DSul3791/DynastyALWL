extends SceneTree

# Client walks of every world row, found in the client loop search (1 Jan 2027, /mnt/project-files/audit/perf/CLIENT_LOOPS_1JAN.md):
#   - walker_logs (the player's move, every 250 ms) walked every row for the logs near the feet: now the near rows (_rows_near);
#   - mine_left_at (the status strip's shovel, 4 times a second) walked every row: now the near rows;
#   - site_on_ray (the hammer's and a kit's ghost, 10 times a second) read a 46 m reach, past the near rows' cap, so every row: now the
#     site rows, walked again only after the rows change (world_serial).
# A town of 6,000 rows with logs, a log pile, mine shaft guides and blueprint sites: at 12 spots each answer is the same from the near rows
# as from every row (close_off), a site made or forgotten is seen at once, and the three cost at most half of walking every row.
#   godot --headless --path . --script res://src/worldgen/tools/test_client_walks_cost.gd      Prints "Test done: N pass, N fail".

const ViewScript := preload("res://src/client/inventory_view.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const MineShaft := preload("res://src/shared/mine_shaft.gd")

const SIDE_M := 160.0
const MINE_STATE := 484   # structures.json mine_shaft

var passes: int = 0
var failures: int = 0


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _initialize() -> void:
	var town: Node3D = Node3D.new()
	get_root().add_child(town)
	var view: Node = ViewScript.new()
	view.table = ItemTableScript.load_default()
	view._root = town
	var here: Array = [Vector3.ZERO]
	view._ground_below = func(_at: Vector3) -> float: return 0.0
	view._player_position = func() -> Vector3: return here[0]
	var wall: int = _wall_state(view)
	check(wall >= 5, "a wall state is found (%d)" % wall)
	check(view._structure_by_state(MINE_STATE).has("mine"), "state %d is the mine shaft" % MINE_STATE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1012032
	var next_id: int = 1000
	var stone: int = view.table.number_of("stone")
	var log_n: int = view.table.number_of("log")

	for n in 6000:
		var p := Vector3(rng.randf_range(-SIDE_M, SIDE_M) * 0.5, 0.0, rng.randf_range(-SIDE_M, SIDE_M) * 0.5)

		if n % 30 == 0:
			_add(view, next_id, 0, log_n, p, {"log": true, "girth": 1.0})
		elif n % 3 == 0:
			_add(view, next_id, 0, stone, p, {})
		else:
			_add(view, next_id, wall, 0, p, {"yaw": float(n % 4) * 90.0})

		next_id += 1

	for n in 20:   # blueprint sites
		_add(view, next_id, wall, 0, Vector3(rng.randf_range(-SIDE_M, SIDE_M) * 0.4, 0.0, rng.randf_range(-SIDE_M, SIDE_M) * 0.4), {"yaw": 0.0, "site": []})
		next_id += 1

	var mine_at := Vector3(10.0, 0.0, 10.0)
	var mine_id: int = next_id
	_add(view, mine_id, MINE_STATE, 0, mine_at, {"yaw": 0.0, "pitch": 0.0, "mine_left": 64})
	next_id += 1
	var pile_id: int = next_id   # a log pile of 300 logs: its far end is near a spot though its first log is far
	_add(view, pile_id, 0, log_n, Vector3(-30.0, 0.0, -60.0), {"log": true, "log_pile": true, "count": 300, "pile_yaw": 0.0, "girth": 1.0})
	next_id += 1
	check(view._world.size() >= ViewScript.CLOSE_MIN_ROWS, "%d rows: the near rows are used" % view._world.size())

	var cfg: Dictionary = view._structure_by_state(MINE_STATE)["mine"]
	var in_mine: Vector3 = MineShaft.to_world(mine_at, 0.0, 0.0, Vector3(3.0, 0.3, 0.0))   # 3 m in, within the 8 m the strip reads
	check(MineShaft.standing_in(cfg, mine_at, 0.0, 0.0, in_mine, 0.0), "the spot in the mine guide stands in it")

	var spots: Array = [in_mine, Vector3(-30.0, 0.0, -60.0 + 20.0), Vector3(-30.0, 0.0, -60.0 + 40.0)]

	for k in 9:
		spots.append(Vector3(rng.randf_range(-SIDE_M, SIDE_M) * 0.4, 0.0, rng.randf_range(-SIDE_M, SIDE_M) * 0.4))

	var same: int = 0
	var saw_logs: int = 0

	for feet in spots:
		here[0] = feet
		var answers: Array = []

		for off in [true, false]:
			view.close_off = off
			view._logs_near_msec = -100000
			view.walker_logs(feet, 0.3, 1.8, Vector3.ZERO, false)
			var logs: Array = view._logs_near.duplicate()
			logs.sort()
			answers.append([logs, view.mine_left_at(feet)])

		view.close_off = false

		if str(answers[0]) == str(answers[1]):
			same += 1
		else:
			print("  at %s: every row %s, near rows %s" % [str(feet), str(answers[0]), str(answers[1])])

		saw_logs += (answers[1][0] as Array).size()

	check(same == spots.size(), "the logs near the feet and the mine share are the same from the near rows at all %d spots (%d)" % [spots.size(), same])
	check(saw_logs > 0, "some spots have logs near (%d found)" % saw_logs)
	here[0] = in_mine
	check(view.mine_left_at(in_mine) == 64, "in the mine guide the shovel shows its share left (%d)" % view.mine_left_at(in_mine))

	# Blueprint sites: aimed at from 5 m, the same from every row and from the site rows; one made or forgotten is seen at once.
	var site_id: int = next_id
	var site_at := Vector3(120.0, 0.0, 120.0)   # past the town, so no other site is on the ray
	_add(view, site_id, wall, 0, site_at, {"yaw": 0.0, "site": []})
	next_id += 1
	var eye := site_at + Vector3(0.0, 1.0, 5.0)
	var dir := Vector3(0.0, 0.0, -1.0)
	view.close_off = true
	var all_rows: int = view.site_on_ray(eye, dir, 40.0)
	view.close_off = false
	check(view.site_on_ray(eye, dir, 40.0) == all_rows and all_rows == site_id, "a site aimed at is found from the site rows as from every row (%d, %d)" % [view.site_on_ray(eye, dir, 40.0), all_rows])
	view._forget(site_id)
	check(view.site_on_ray(eye, dir, 40.0) != site_id, "a site forgotten is not found")
	var site2: int = next_id
	_add(view, site2, wall, 0, site_at, {"yaw": 0.0, "site": []})
	next_id += 1
	check(view.site_on_ray(eye, dir, 40.0) == site2, "a site made is found at once")

	# The cost: the three asked at the 12 spots, every row against the near rows (warm: filed and site rows built).
	view.close_off = false
	_three(view, spots, eye, dir)

	view.close_off = true
	var t0: int = Time.get_ticks_usec()

	for _k in 5:
		_three(view, spots, eye, dir)

	var full_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	view.close_off = false
	t0 = Time.get_ticks_usec()

	for _k in 5:
		_three(view, spots, eye, dir)

	var near_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("client walks: 60 passes %.1f ms from the near rows vs %.1f ms from every row" % [near_ms, full_ms])
	check(near_ms <= 0.5 * full_ms, "the three cost at most half of walking every row (%.1f vs %.1f ms)" % [near_ms, full_ms])
	view.free()
	town.queue_free()
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


func _three(view: Node, spots: Array, eye: Vector3, dir: Vector3) -> void:
	for feet in spots:
		view._logs_near_msec = -100000
		view.walker_logs(feet, 0.3, 1.8, Vector3.ZERO, false)
		view.mine_left_at(feet)
		view.site_on_ray(eye, dir, 40.0)


# A world row as inventory_view keeps it, with a plain node; `extra` adds the row's own keys.
func _add(view: Node, id: int, state: int, number: int, pos: Vector3, extra: Dictionary) -> void:
	var node: Node3D = Node3D.new()
	node.position = pos
	view._root.add_child(node)
	var row: Dictionary = {"node": node, "number": number, "count": 1, "pos": pos, "state": state, "light": null}
	row.merge(extra, true)
	view._world[id] = row
	view._close_note(id)


func _wall_state(view: Node) -> int:
	view._structure_by_state(0)

	for kind in view._structures_cfg:
		var def: Dictionary = view._structures_cfg[kind]

		if str(def.get("piece_kind", "")) == "wall" and int(def.get("state", -1)) >= 5:
			return int(def["state"])

	return -1
