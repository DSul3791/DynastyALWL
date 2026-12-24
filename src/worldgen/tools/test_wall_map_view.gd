extends SceneTree

# The picture on a Clan map frame (R-MAP-CLAN-WALL slice 2, QA #211; plan /mnt/project-files/design/CLAN_MAP_PLAN.md): a wall map block
# ("wall:<id>", protocol 202) goes to map_knowledge.walls, never to the map book; its marks come by set_wall_pins; a frame near the player
# shows the wall map on a "Picture" quad over its sheet and hides the placeholder lines; far away, or once the wall map is gone, it gives
# the picture back and the lines show again.
#   godot --headless --path . --script res://src/worldgen/tools/test_wall_map_view.gd

const KnowledgeScript := preload("res://src/client/map_knowledge.gd")
const WallViewScript := preload("res://src/client/wall_map_view.gd")
const Codec := preload("res://src/shared/map_codec.gd")
const PieceLook := preload("res://src/client/piece_look.gd")

var failures: int = 0
var player: Vector3 = Vector3(3.0, 0.0, 0.0)


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _initialize() -> void:
	var known = KnowledgeScript.new()
	var changed: Array = []
	known.wall_changed.connect(func(id: int) -> void: changed.append(id))
	var bytes: PackedByteArray = Codec.encode({0: [40, 10, 0, 0], 1: [40, 11, 0, 0]})

	known.receive_page("wall:9", 0, 0, bytes, [], PackedInt32Array())
	check(known.wall_of(9) != null and known.wall_of(9).blocks.has(Vector2i(0, 0)) and known.pages.is_empty() and known.blocks.is_empty(), "a wall block goes to walls, not to the book or the own map")
	known.set_wall_pins(9, [[1, 5.0, 5.0, "Camp"]])
	check((known.wall_of(9).pins as Array).size() == 1 and changed == [9, 9], "the wall marks are kept, and each change is told (%s)" % str(changed))
	known.receive_page("wall:x", 0, 0, bytes, [], PackedInt32Array())
	check(known.walls.size() == 1, "a bad wall id is not a wall")

	var frame: Node3D = PieceLook.clan_map()
	root.add_child(frame)
	frame.position = Vector3.ZERO
	var nodes: Dictionary = {9: frame}
	var view = WallViewScript.new()
	view.knowledge = known
	view.frame_node = func(id: int) -> Variant: return nodes.get(id)
	view.where = func() -> Vector3: return player
	root.add_child(view)
	view._process(1.0)
	var picture: Node = frame.find_child("Picture", true, false)
	check(view.shows(9) and picture is MeshInstance3D and not (frame.find_child("Sketch", true, false) as Node3D).visible, "near: the wall map is on the frame, the placeholder lines are hidden")
	check(view._views[9]["page"].knowledge == known.wall_of(9) and not view._views[9]["page"].editable and not view._views[9]["page"].show_you, "the picture is a read-only page of the wall map, with no you stamp")

	player = Vector3(35.0, 0.0, 0.0)
	view._process(1.0)
	check(not view.shows(9) and (frame.find_child("Sketch", true, false) as Node3D).visible and known.walls.has(9), "35 m: the picture goes, the lines show again, the wall map is kept")

	player = Vector3(100.0, 0.0, 0.0)
	view._process(1.0)
	check(not known.walls.has(9), "past 40 m: the wall map is forgotten (the server sends it again near the frame)")

	known.receive_page("wall:9", 0, 0, bytes, [], PackedInt32Array())
	player = Vector3(3.0, 0.0, 0.0)
	view._process(1.0)
	check(view.shows(9), "near again: the picture is back")
	known.walls.erase(9)
	view._process(1.0)
	check(not view.shows(9), "the wall map is gone (the frame was taken down): no picture")

	print("test_wall_map_view: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
