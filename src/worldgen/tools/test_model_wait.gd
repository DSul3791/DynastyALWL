extends SceneTree

# A placed piece whose model file is still being read on a loader thread waits undrawn and is drawn in a later frame (inventory_view
# _model_wait, ModelFiles.files_ready: Lane A #2780 Low run, "model 111 ms" for the first log table seen). Near the player it is drawn at once.
# The file reads are stubbed (model_ready): headless reads every file on the main thread.
# Run: godot --headless --path . --script res://src/worldgen/tools/test_model_wait.gd

const ViewScript := preload("res://src/client/inventory_view.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var scene_root: Node3D = Node3D.new()
	get_root().add_child.call_deferred(scene_root)
	var view: Node = ViewScript.new()
	view.table = ItemTableScript.load_default()
	view._root = scene_root
	view._ground_below = func(_at: Vector3) -> float: return 0.0
	var player_at: Array = [Vector3.ZERO]
	view._player_position = func() -> Vector3: return player_at[0]
	var files_read: Array = [false]
	view.model_ready = func(_state: int) -> bool: return bool(files_read[0])
	var structures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]
	var state: int = int(structures["smelter"]["state"])
	var number: int = view.table.number_of(str(structures["smelter"].get("item", "smelter")))
	var extra: Dictionary = {"yaw": 0.0, "age": 0.0, "sp": "", "lit": false, "fill": 1}
	var far_row: Array = [8001, number, 1, Vector3(60.0, 0.0, 0.0), state, extra]
	var near_row: Array = [8002, number, 1, Vector3(5.0, 0.0, 0.0), state, extra]
	var gone_row: Array = [8003, number, 1, Vector3(0.0, 0.0, 70.0), state, extra]

	view._on_world_items([far_row, near_row, gone_row], PackedInt32Array())
	check(not view._world.has(8001) and view._model_wait.has(8001), "a far piece waits while its model file is read")
	check(view._world.has(8002) and not view._model_wait.has(8002), "a piece near the player is drawn at once")

	view._on_world_items([], PackedInt32Array([8003]))
	check(not view._model_wait.has(8003), "a waiting piece taken away stops waiting")

	view._feed_model_wait()
	check(not view._world.has(8001), "still not drawn while the file is read")

	files_read[0] = true
	view._feed_model_wait()
	check(view._world.has(8001) and view._world[8001].get("node") != null, "drawn once its file is read")
	check(view._model_wait.is_empty() and not view._world.has(8003), "nothing left waiting; the piece taken away is never drawn")

	# A drawn far piece changes to a kind whose file is not read: its old look stays until then, and the new one is drawn after.
	files_read[0] = false
	var old_node: Node3D = view._world[8001]["node"]
	var lit_state: int = int(structures["improved_smelter"]["state"])
	var changed: Array = [8001, view.table.number_of(str(structures["improved_smelter"].get("item", "improved_smelter"))), 1, far_row[3], lit_state, extra]
	view._on_world_items([changed], PackedInt32Array())
	check(view._world.has(8001) and view._world[8001]["node"] == old_node and view._model_wait.has(8001), "a changed far piece keeps its old look while its new file is read")
	files_read[0] = true
	view._feed_model_wait()
	check(view._world.has(8001) and int(view._world[8001]["state"]) == lit_state and not view._model_wait.has(8001), "then it is drawn as its new kind")

	# A row never read in MODEL_WAIT_MAX_MSEC is drawn anyway (its file read on the main thread, as before).
	files_read[0] = false
	view._on_world_items([[8004, number, 1, Vector3(-60.0, 0.0, 0.0), state, extra]], PackedInt32Array())
	view._model_wait[8004]["since"] = Time.get_ticks_msec() - view.MODEL_WAIT_MAX_MSEC
	view._feed_model_wait()
	check(view._world.has(8004) and view._model_wait.is_empty(), "a piece that waited too long is drawn anyway")

	# Two waiting pieces of one kind: the player walks up to the second, which is drawn at once though the first still waits for the file.
	view._on_world_items([[8005, number, 1, Vector3(0.0, 0.0, -60.0), state, extra], [8006, number, 1, Vector3(0.0, 0.0, -120.0), state, extra]], PackedInt32Array())
	check(view._model_wait.has(8005) and view._model_wait.has(8006), "two far pieces of one kind wait")
	player_at[0] = Vector3(0.0, 0.0, -115.0)
	view._feed_model_wait()
	check(view._world.has(8006) and view._model_wait.has(8005) and not view._world.has(8005), "the one the player came near is drawn; the far one still waits")
	player_at[0] = Vector3.ZERO

	print("test_model_wait: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	view.free()
	scene_root.queue_free()
	quit(1 if failures > 0 else 0)
