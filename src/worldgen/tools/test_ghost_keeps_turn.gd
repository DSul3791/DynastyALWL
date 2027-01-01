extends SceneTree

# QA #241 (1 Jan 2027): "character turns at sharp angles when attempting to move placement blue print, expected blue print to move but not
# rotate". The building ghost keeps its world turn while it moves (held_item.gd _ghost_facing; only R turns it), a snap far off (past
# SNAP_NEAR_M, the old 5 m reach) counts only within SNAP_FAR_ANCHOR_M of the aim, and a snap is held until the aim is SNAP_HOLD_M from it.
#   godot --headless --path . --script res://src/worldgen/tools/test_ghost_keeps_turn.gd

const HeldScript := preload("res://src/client/held_item.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var held = HeldScript.new()
	var wall: Array = ["wooden_wall_kit", 0, 0]
	var anchor: Vector3 = Vector3(10.0, 1.0, 0.0)
	# Near (inside the old 5 m reach): a snap is as before.
	var near: Array = held.held_snap([anchor, 90, true], anchor + Vector3(0.6, 0.0, 0.0), 3.0, 30, wall)
	check(near[0] == anchor and int(near[1]) == 90 and bool(near[2]), "near: the snap is kept (%s)" % str(near))
	held._snap_held = []
	# Far (20 m off): a snap 2 m from the aim does not pull the ghost; it stays at the aim with its own turn.
	var aim: Vector3 = anchor + Vector3(2.0, 0.0, 0.0)
	var far: Array = held.held_snap([anchor, 90, true], aim, 20.0, 30, wall)
	check(far[0] == aim and int(far[1]) == 30 and not bool(far[2]), "far: a snap 2 m from the aim is not taken; the ghost keeps its turn (%s)" % str(far))
	# Far, within 1 m of the anchor: the snap counts.
	var close: Array = held.held_snap([anchor, 90, true], anchor + Vector3(0.5, 0.0, 0.0), 20.0, 30, wall)
	check(close[0] == anchor and bool(close[2]), "far: a snap within 1 m of the aim is taken (%s)" % str(close))
	# Held: the aim moves a little and snap offers the neighbour (or nothing); the ghost stays on its anchor.
	var neighbour: Vector3 = anchor + Vector3(1.0, 0.0, 0.0)
	var flick: Array = held.held_snap([neighbour, 0, true], anchor + Vector3(0.6, 0.0, 0.0), 3.0, 30, wall)
	check(flick[0] == anchor and int(flick[1]) == 90, "held: no flicker to the neighbour while the aim is within 0.75 m (%s)" % str(flick))
	var off: Array = held.held_snap([anchor + Vector3(0.6, 0.0, 0.0), 30, false], anchor + Vector3(0.6, 0.0, 0.0), 3.0, 30, wall)
	check(off[0] == anchor and bool(off[2]), "held: no flicker off the anchor while the aim is within 0.75 m (%s)" % str(off))
	# The aim clearly leaves: the new answer shows.
	var left: Array = held.held_snap([neighbour, 0, true], anchor + Vector3(1.2, 0.0, 0.0), 3.0, 30, wall)
	check(left[0] == neighbour and int(left[1]) == 0, "the aim leaves the anchor: the neighbour's snap shows (%s)" % str(left))
	# Another turn (R) or piece drops the hold.
	var turned: Array = held.held_snap([anchor + Vector3(0.9, 0.0, 0.0), 120, false], neighbour + Vector3(0.2, 0.0, 0.0), 3.0, 120, ["wooden_wall_kit", 90, 0])
	check(not bool(turned[2]) and int(turned[1]) == 120, "after R the hold is dropped (%s)" % str(turned))
	# The ghost's turn: taken from the camera once, then kept (source: the facing line reads _ghost_facing, the non-piece ghost turns by it).
	var src: String = FileAccess.get_file_as_string("res://src/client/held_item.gd")
	check(src.contains("var facing: int = _ghost_facing") and src.contains("else deg_to_rad(float(facing + build_turn))"), "the ghost's turn is its own, not the live camera's")
	check(src.contains("R: turn it;"), "the placing hint says R turns it")
	held.free()
	print("ghost keeps turn: %d failures" % failures)
	quit(1 if failures > 0 else 0)
