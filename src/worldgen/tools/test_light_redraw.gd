extends SceneTree

# A light (fireplace, wall torch, chandelier) lit or put out is drawn again on the client at once (Dave 1 Jan 2027: "when it does it says it burns
# but there is no fire in it. it usually takes awhile before it updates"): the same placed row sent cold, then lit, then cold again, as the server
# re-sends it when E lights it (server_items._light_fixture) and when its fuel runs out (_lights_tick). Before the fix the lit row kept the cold model.
# Run: godot --headless --path . --script res://src/worldgen/tools/test_light_redraw.gd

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
	view._player_position = func() -> Vector3: return Vector3.ZERO
	var structures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]
	var id: int = 7100

	for kind in ["fireplace", "wall_torch", "chandelier"]:
		var state: int = int(structures[kind]["state"])
		var number: int = view.table.number_of(str(structures[kind].get("item", kind)))
		var at: Vector3 = Vector3(float(id - 7100) * 6.0, 0.0, 4.0)

		for lit in [false, true, false]:
			view._on_world_items([[id, number, 1, at, state, {"yaw": 0.0, "age": 0.0, "sp": "", "lit": lit}]], PackedInt32Array())
			var entry: Dictionary = view._world.get(id, {})
			var node: Node3D = entry.get("node") as Node3D
			var lights: int = node.find_children("*", "Light3D", true, false).size() if node != null else -1
			check(node != null and (lights > 0) == lit and bool(entry.get("fix_lit", false)) == lit, "%s sent %s: %d lights drawn" % [kind, "lit" if lit else "cold", lights])

			var prompt: Dictionary = view._probe_structure_for(id)
			check(str(prompt.get("prompt", "")).begins_with("Hold E") == lit and str(prompt.get("prompt", "")) != "", "%s %s: prompt \"%s\"" % [kind, "lit" if lit else "cold", str(prompt.get("prompt", ""))])

		id += 1

	print("test_light_redraw: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	view.free()
	scene_root.queue_free()
	quit(1 if failures > 0 else 0)
