extends Node

# A mark placed right after one part of the scene (its next sibling, so it runs after the part's whole subtree: scripts and engine nodes
# alike): names that part as the last piece finished for the freeze watch (freeze_watch.gd note). Lane A #2780 Low run: "FREEZE watch: main
# thread stuck 375 ms, last finished: emitters" with 396 ms of untimed scripts; these marks name the part of the scene that held the frame.
# A sibling, not a child, so no part finds a stranger among its own children. Deferred calls, timers and tweens are not credited to a part,
# and parts added after the marks run after the last one. Diagnostics only.

const FreezeWatchScript := preload("res://src/debug/freeze_watch.gd")
const MARK_META := "process_mark"

var _text: String = ""


func _process(_delta: float) -> void:
	FreezeWatchScript.note(_text)


# One mark after each scripted child of every node in `parents` (unscripted children are the world's things: placed pieces, rocks). A part
# with a mark after it already gets no second one. Returns the marks made.
static func add_marks(parents: Array) -> int:
	var made: int = 0

	for parent in parents:
		if not is_instance_valid(parent):
			continue

		var host: Node = parent as Node

		for part in host.get_children():
			if part.has_meta(MARK_META) or part.get_script() == null or part.process_priority != 0 or part.is_queued_for_deletion():
				continue   # a part out of tree order (process_end_mark.gd runs last) or on its way out gets no mark

			var at: int = part.get_index()

			if at + 1 < host.get_child_count() and host.get_child(at + 1).has_meta(MARK_META):
				continue

			var mark: Node = new()
			mark.set_meta(MARK_META, true)
			mark.set("_text", "end of %s/%s" % [host.name, label_of(part)])
			host.add_child(mark)
			host.move_child(mark, at + 1)
			made += 1

	return made


# A part's name, or its script's file name when it has only an engine-made name ("@Node3D@12").
static func label_of(part: Node) -> String:
	var name_text: String = str(part.name)

	if name_text.begins_with("@") and part.get_script() is Script:
		return (part.get_script() as Script).resource_path.get_file().get_basename()

	return name_text
