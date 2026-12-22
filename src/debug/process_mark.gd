extends Node

# A mark placed right after one part of the scene (its next sibling, so it runs after the part's whole subtree: scripts and engine nodes
# alike): names that part as the last piece finished for the freeze watch (freeze_watch.gd note). Lane A #2780 Low run: "FREEZE watch: main
# thread stuck 375 ms, last finished: emitters" with 396 ms of untimed scripts; these marks name the part of the scene that held the frame.
# A sibling, not a child, so no part finds a stranger among its own children. Diagnostics only.

const FreezeWatchScript := preload("res://src/debug/freeze_watch.gd")
const MARK_PREFIX := "ProcessMark"

var _text: String = ""


func _process(_delta: float) -> void:
	FreezeWatchScript.note(_text)


# One mark after each child of every node in `parents`. Once a session (at the first draw); parts added later share the mark before them.
static func add_marks(parents: Array) -> int:
	var made: int = 0

	for parent in parents:
		if not is_instance_valid(parent):
			continue

		for part in (parent as Node).get_children():
			if str(part.name).begins_with(MARK_PREFIX):
				continue

			var mark: Node = new()
			mark.name = MARK_PREFIX + str(part.name)
			mark._text = "end of %s/%s" % [(parent as Node).name, part.name]
			(parent as Node).add_child(mark)
			(parent as Node).move_child(mark, part.get_index() + 1)
			made += 1

	return made
