extends SceneTree

# The freeze watch's marks (src/debug/process_mark.gd): one after each scripted part of a parent, none for unscripted things, none twice,
# and a label from the script file for a part with an engine-made name.
# Run: godot --headless --path . --script res://src/worldgen/tools/test_process_marks.gd

const MarkScript := preload("res://src/debug/process_mark.gd")
const PartScript := preload("res://src/debug/process_end_mark.gd")   # any small script: the part only needs one

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var host: Node = Node.new()
	host.name = "Host"
	var a: Node = PartScript.new()
	a.name = "A"
	var thing: Node3D = Node3D.new()   # a placed piece or a rock: no script, no mark
	thing.name = "Thing"
	var b: Node = PartScript.new()   # no name of its own: labelled by its script file
	host.add_child(a)
	host.add_child(thing)
	host.add_child(b, false)

	var made: int = MarkScript.add_marks([host, null])
	var order: Array = []

	for child in host.get_children():
		order.append("mark" if child.has_meta(MarkScript.MARK_META) else str(child.name))

	check(made == 2, "two scripted parts get two marks (%d)" % made)
	check(order.size() == 5 and order[0] == "A" and order[1] == "mark" and order[2] == "Thing" and order[4] == "mark", "each mark right after its part: %s" % str(order))
	if order.size() != 5:
		_finish(host)
		return

	check(str(host.get_child(1).get("_text")) == "end of Host/A", "a mark names its part (%s)" % str(host.get_child(1).get("_text")))
	check(str(host.get_child(4).get("_text")) == "end of Host/process_end_mark", "an engine-named part is named by its script (%s)" % str(host.get_child(4).get("_text")))
	check(MarkScript.add_marks([host]) == 0 and host.get_child_count() == 5, "a second call adds no marks")
	_finish(host)


func _finish(host: Node) -> void:
	print("test_process_marks: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	host.free()
	quit(1 if failures > 0 else 0)
