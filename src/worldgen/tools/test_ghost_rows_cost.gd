extends SceneTree

# The building ghost's rows (inventory_view placement_rows, foundation_rows, surface_rows, bed_rows), client loop search 1 Jan 2027
# (/mnt/project-files/audit/perf/CLIENT_LOOPS_1JAN.md item 2): asked ten times a second while a hammer, a kit or a hoe is held, each was a
# walk of every row making a dictionary a piece. Now each is kept until the rows change (world_serial or the row count).
# A town of 6,000 rows: the kept rows are the same as a fresh walk; a row made, moved (a cart glides) or forgotten is in them at once;
# asked 40 times with no change they cost at most a fifth of 40 walks.
#   godot --headless --path . --script res://src/worldgen/tools/test_ghost_rows_cost.gd      Prints "Test done: N pass, N fail".

const ViewScript := preload("res://src/client/inventory_view.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

const SIDE_M := 160.0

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
	view._ground_below = func(_at: Vector3) -> float: return 0.0
	view._player_position = func() -> Vector3: return Vector3.ZERO
	var wall: int = _state_of(view, func(def: Dictionary) -> bool: return str(def.get("piece_kind", "")) == "wall")
	var floor_s: int = _state_of(view, func(def: Dictionary) -> bool: return bool(def.get("foundation", false)))
	var bed: int = _state_of(view, func(def: Dictionary) -> bool: return view._is_bed_def(def))
	check(wall >= 5 and floor_s >= 5 and bed >= 5, "wall, foundation and bed states found (%d, %d, %d)" % [wall, floor_s, bed])
	var rng := RandomNumberGenerator.new()
	rng.seed = 1012033
	var next_id: int = 1000
	var states: Array = [wall, floor_s, bed, 1, 0]   # 1: a lit campfire, 0: a loose stone

	for n in 6000:
		var state: int = int(states[n % states.size()])
		var extra: Dictionary = {} if state < 5 else {"yaw": float(n % 4) * 90.0}
		_add(view, next_id, state, Vector3(rng.randf_range(-SIDE_M, SIDE_M) * 0.5, 0.0, rng.randf_range(-SIDE_M, SIDE_M) * 0.5), extra)
		next_id += 1

	var walls: Dictionary = {wall: true}
	_same(view, walls, "a fresh town")

	# A row made, a cart moved (_glide), a row forgotten: each is in the kept rows at once.
	_add(view, next_id, floor_s, Vector3(3.0, 0.0, 3.0), {"yaw": 0.0})
	check(str(view.foundation_rows()).contains("(3.0, 0.0, 3.0)"), "a foundation made is in the foundation rows at once")
	view._glide(next_id, Vector3(4.0, 0.0, 4.0), 90.0)
	check(str(view.foundation_rows()).contains("(4.0, 0.0, 4.0)") and not str(view.foundation_rows()).contains("(3.0, 0.0, 3.0)"), "a piece moved is in its new spot at once")
	view._forget(next_id)
	check(not str(view.foundation_rows()).contains("(4.0, 0.0, 4.0)"), "a piece forgotten is gone at once")
	_same(view, walls, "after a make, a move and a forget")

	# In-place changes with the row count unchanged (coordinator 1 Jan 2027: an old list lets a player build through a wall, or refuses a free
	# spot), each done as the row sync does it: turned (a glide to the same spot), upgraded (forgotten and drawn again as another state),
	# finished from a blueprint (drawn again without its site), and one removed while another is added in the same update.
	var piece: int = next_id + 1
	_add(view, piece, wall, Vector3(6.0, 0.0, 6.0), {"yaw": 0.0})
	view.placement_rows()
	view._glide(piece, Vector3(6.0, 0.0, 6.0), 90.0)
	check(str(view.placement_rows()).contains("\"yaw\": 90.0") and str(view.placement_rows()) == str(view._placement_walk()), "a piece turned in place shows its new turn at once")
	view._forget(piece)
	_add(view, piece, floor_s, Vector3(6.0, 0.0, 6.0), {"yaw": 90.0})
	check(str(view.foundation_rows()) == str(view._foundation_walk()) and str(view.placement_rows()) == str(view._placement_walk()), "a piece upgraded (drawn again as a foundation) is in the rows at once")
	var plot: int = next_id + 2
	_add(view, plot, bed, Vector3(8.0, 0.0, 8.0), {"yaw": 0.0, "site": []})
	var before: int = view.bed_rows().size()
	view._forget(plot)
	_add(view, plot, bed, Vector3(8.0, 0.0, 8.0), {"yaw": 0.0})
	check(view.bed_rows().size() == before + 1 and str(view.bed_rows()) == str(view._beds_walk()), "a bed finished from its blueprint is a bed at once")
	var size_was: int = view._world.size()
	view.placement_rows()
	view._forget(piece)
	_add(view, next_id + 3, wall, Vector3(10.0, 0.0, 10.0), {"yaw": 0.0})
	check(view._world.size() == size_was and str(view.placement_rows()) == str(view._placement_walk()) and str(view.foundation_rows()) == str(view._foundation_walk()), "one removed and another added in the same update (same row count): the rows follow")
	var near: Array = view.bed_rows(Vector3.ZERO, 20.0)
	var fresh_near: Array = view._beds_walk().filter(func(row: Array) -> bool: return Vector2((row[1] as Vector3).x, (row[1] as Vector3).z).length() <= 20.0)
	check(str(near) == str(fresh_near) and not near.is_empty(), "the beds near a point are those of a fresh walk (%d)" % near.size())

	# A caller that appends to its rows (held_item's plan preview adds the plan's foundations) does not change the kept rows.
	var grown: Array = view.foundation_rows()
	var kept_size: int = grown.size()
	grown.append({"pos": Vector3(99.0, 0.0, 99.0), "state": 1, "yaw": 0.0})
	check(view.foundation_rows().size() == kept_size, "an append to the foundation rows asked does not reach the kept rows")

	# The cost: 40 asks of the four with no change, against 40 walks.
	var t0: int = Time.get_ticks_usec()

	for _k in 40:
		view._placement_walk()
		view._foundation_walk()
		view._surface_walk(walls)
		view._beds_walk()

	var walk_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	t0 = Time.get_ticks_usec()

	for _k in 40:
		view.placement_rows()
		view.foundation_rows()
		view.surface_rows(walls)
		view.bed_rows(Vector3.ZERO, 20.0)

	var kept_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("ghost rows: 40 asks %.1f ms kept vs %.1f ms walked" % [kept_ms, walk_ms])
	check(kept_ms <= 0.2 * walk_ms, "kept rows cost at most a fifth of walking them (%.1f vs %.1f ms)" % [kept_ms, walk_ms])
	view.free()
	town.queue_free()
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


func _same(view: Node, walls: Dictionary, when: String) -> void:
	check(str(view.placement_rows()) == str(view._placement_walk()), "%s: placement rows as a fresh walk (%d)" % [when, view.placement_rows().size()])
	check(str(view.foundation_rows()) == str(view._foundation_walk()), "%s: foundation rows as a fresh walk (%d)" % [when, view.foundation_rows().size()])
	check(str(view.surface_rows(walls)) == str(view._surface_walk(walls)), "%s: surface rows as a fresh walk (%d)" % [when, view.surface_rows(walls).size()])
	check(str(view.bed_rows()) == str(view._beds_walk()), "%s: bed rows as a fresh walk (%d)" % [when, view.bed_rows().size()])


# A world row as inventory_view keeps it, with a plain node; `extra` adds the row's own keys.
func _add(view: Node, id: int, state: int, pos: Vector3, extra: Dictionary) -> void:
	var node: Node3D = Node3D.new()
	node.position = pos
	view._root.add_child(node)
	var row: Dictionary = {"node": node, "number": 0, "count": 1, "pos": pos, "state": state, "light": null}
	row.merge(extra, true)
	view._world[id] = row
	view._close_note(id)


func _state_of(view: Node, wanted: Callable) -> int:
	view._structure_by_state(0)

	for kind in view._structures_cfg:
		var def: Dictionary = view._structures_cfg[kind]

		if int(def.get("state", -1)) >= 5 and wanted.call(def):
			return int(def["state"])

	return -1
