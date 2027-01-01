extends SceneTree

# Town pieces wait for their model file on a loader thread (perf thread 1 Jan 2027, /mnt/project-files/lane2/perf/WORLD_LOAD_STUTTER.md: one
# .glb read on the main thread cost up to 1073 ms when a new town came into view). With a made model file standing in for a wall's:
#   - before streaming is on (the Joining window, tests), a far piece is drawn at once from its model, as before;
#   - a far piece is held, not drawn, while its file is read; a removal drops it; a newer row for it replaces the held one;
#   - once the file is read the held piece is drawn from its model, after a removal queued before it;
#   - a piece within MODEL_WAIT_CLOSE_M is drawn at once from its model, and so is a held piece once the player comes that close;
#   - a loose item, and a kind set up from its dressed model (embers), never wait.
#   godot --headless --path . --script res://src/worldgen/tools/test_model_stream.gd      Prints "Test done: N pass, N fail".

const ViewScript := preload("res://src/client/inventory_view.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const ModelFiles := preload("res://src/client/model_files.gd")

const FILE := "user://test_model_stream.tscn"
const FAR := Vector3(100.0, 0.0, 0.0)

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
	check(_make_model(), "the stand-in model file is saved")
	ModelFiles.stream_headless = true   # a headless run asks no loader thread otherwise; the stand-in has no mesh (test_worker_resources)
	ModelFiles.placed_row(0)   # fills the state -> kind map from structures.json first
	ModelFiles._kind_by_state[wall] = "test_stream_wall"
	(ModelFiles.data()["placed"] as Dictionary)["test_stream_wall"] = {"file": FILE}
	var ember_state: int = 999001
	ModelFiles._kind_by_state[ember_state] = "test_stream_embers"
	(ModelFiles.data()["placed"] as Dictionary)["test_stream_embers"] = {"file": FILE, "embers": true}

	# Before streaming: drawn at once.
	view._queue_world_items([_row(1, wall, FAR)], PackedInt32Array())
	check(view._world.has(1) and _dressed(view, 1), "streaming off: a far piece is drawn at once from its model")
	_forget_file()

	# Streaming: a far piece is held while its file is read.
	view.model_streaming = true
	view._queue_world_items([_row(2, wall, FAR)], PackedInt32Array())
	check(not view._world.has(2) and view._model_wait.has(2), "a far piece is held while its file is read")
	check(ModelFiles._loading.has(FILE), "its file is asked of a loader thread")
	view._queue_world_items([], PackedInt32Array([2]))
	check(not view._model_wait.has(2), "a removal drops the held piece")
	view._queue_world_items([_row(3, wall, FAR)], PackedInt32Array())
	view._queue_world_items([_row(3, wall, FAR, "newest")], PackedInt32Array())
	check(view._model_wait.has(3) and str(view._model_wait[3][5].get("label", "")) == "newest", "a newer row replaces the held one")
	view._world_backlog.append(PackedInt32Array([3]))   # a removal queued before the piece comes out of the wait: it must not delete the piece
	check(_wait_read(), "the loader thread reads the file")
	view._model_wait_next_msec = 0
	view._drain_world_backlog()
	check(view._world.has(3) and _dressed(view, 3), "once read, the held piece is drawn from its model, after the removal queued before it")
	check(view._world.has(3) and str(view._world[3].get("label", "")) == "newest", "the newest row is the one drawn")
	check(view._model_wait.is_empty(), "nothing is left held")
	_forget_file()

	# Close: drawn at once.
	view._queue_world_items([_row(4, wall, Vector3(10.0, 0.0, 0.0))], PackedInt32Array())
	check(view._world.has(4) and _dressed(view, 4), "a close piece is drawn at once from its model")
	_forget_file()

	# The player comes close to a held piece: drawn at once.
	view._queue_world_items([_row(5, wall, FAR)], PackedInt32Array())
	check(view._model_wait.has(5), "a far piece is held")
	for n in 400:   # a long backlog (a town arriving): the close piece must not wait behind it
		view._world_backlog.append([20000 + n, view.table.number_of("stone"), 1, FAR + Vector3(0.0, 0.0, 50.0), 0])

	here[0] = FAR + Vector3(5.0, 0.0, 0.0)
	view._model_wait_next_msec = 0
	view._release_model_rows()
	check(view._world.has(5) and _dressed(view, 5), "a held piece is drawn from its model at once when the player comes close, not behind the backlog")
	view._world_backlog.clear()
	here[0] = Vector3.ZERO
	_forget_file()

	# The file is read by scene() first (a window's wall, a ghost): the loader request is still taken, and the held piece drawn.
	view._queue_world_items([_row(7, wall, FAR)], PackedInt32Array())
	check(view._model_wait.has(7), "a far piece is held")
	check(ModelFiles.scene(FILE) != null, "scene() reads the file on the main thread")
	for _k in 300:
		view._model_wait_next_msec = 0
		view._drain_world_backlog()

		if not ModelFiles._loading.has(FILE):
			break

		OS.delay_msec(10)

	check(not ModelFiles._loading.has(FILE), "the loader request is taken though scene() read the file first")
	check(view._world.has(7) and _dressed(view, 7), "the held piece is drawn")
	_forget_file()

	# Never wait: embers kind, loose items.
	check(ModelFiles.file_to_wait(ember_state) == "", "a kind set up from its dressed model (embers) reads at once")
	check(not ModelFiles._loading.has(FILE), "and asks no loader thread")
	ModelFiles.stream_headless = false
	check(ModelFiles.file_to_wait(wall) == "", "a headless run never waits")
	ModelFiles.stream_headless = true
	view._queue_world_items([[6, view.table.number_of("stone"), 1, FAR, 0]], PackedInt32Array())
	check(view._world.has(6), "a loose item is drawn at once")

	ModelFiles.stream_headless = false
	view.free()
	town.queue_free()
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


func _row(id: int, state: int, at: Vector3, label: String = "") -> Array:
	return [id, 0, 1, at, state, {"yaw": 0.0, "label": label}]


func _dressed(view: Node, id: int) -> bool:
	var node: Variant = view._world[id].get("node") if view._world.has(id) else null
	return node is Node3D and (node as Node3D).get_node_or_null(ModelFiles.MODEL_NODE) != null


func _make_model() -> bool:
	var root: Node3D = Node3D.new()
	root.name = "StandIn"
	var body: Marker3D = Marker3D.new()   # no mesh: nothing to make on the loader thread headless
	body.name = "Body"
	root.add_child(body)
	body.owner = root
	var packed: PackedScene = PackedScene.new()
	var ok: bool = packed.pack(root) == OK and ResourceSaver.save(packed, FILE) == OK
	root.free()
	return ok


func _wait_read() -> bool:
	for _k in 300:
		if ModelFiles.file_ready(FILE):
			return true

		OS.delay_msec(10)

	return false


# The next case starts with the file not read, as on a fresh start.
func _forget_file() -> void:
	if ModelFiles._loading.has(FILE):
		ModelFiles.file_ready(FILE, true)

	ModelFiles._scenes.erase(FILE)
	ModelFiles._used.erase(FILE)


func _wall_state(view: Node) -> int:
	view._structure_by_state(0)

	for kind in view._structures_cfg:
		var def: Dictionary = view._structures_cfg[kind]

		if str(def.get("piece_kind", "")) == "wall" and int(def.get("state", -1)) >= 5:
			return int(def["state"])

	return -1
