extends SceneTree

# QA #241 (1 Jan 2027): "character turns at sharp angles when attempting to move placement blue print, expected blue print to move but not
# rotate". The building ghost keeps its world turn while it moves (held_item.gd _ghost_facing; only R turns it; a roof panel still faces the
# wall edge the player faces), and an anchored snap is held until the aim moves SNAP_HOLD_M from where it snapped (held_snap).
#   godot --headless --path . --script res://src/worldgen/tools/test_ghost_keeps_turn.gd

const HeldScript := preload("res://src/client/held_item.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var held = HeldScript.new()
	var wall: Array = ["wooden_wall_kit", 0, 0, false, 12]
	var anchor: Vector3 = Vector3(10.0, 1.0, 0.0)
	var neighbour: Vector3 = anchor + Vector3(2.0, 0.0, 0.0)
	var aim: Vector3 = anchor + Vector3(0.9, 0.0, 0.3)   # the hold is measured from the aim at the snap, not the anchor (a roof or a neighbour snaps from over 0.75 m)
	var first: Array = held.held_snap([anchor, 90, true], aim, true, 3.0, wall)
	check(first[0] == anchor and int(first[1]) == 90, "a wall snaps to its anchor (%s)" % str(first))
	var flick: Array = held.held_snap([neighbour, 0, true], aim + Vector3(0.5, 0.0, 0.0), true, 3.0, wall)
	check(flick[0] == anchor and int(flick[1]) == 90, "held: no flicker to the neighbour while the aim moves under 0.75 m (%s)" % str(flick))
	var off: Array = held.held_snap([aim, 30, false], aim + Vector3(-0.5, 0.0, 0.2), true, 3.0, wall)
	check(off[0] == anchor, "held: no flicker off the anchor (%s)" % str(off))
	var left: Array = held.held_snap([neighbour, 0, true], aim + Vector3(1.0, 0.0, 0.0), true, 3.0, wall)
	check(left[0] == neighbour and int(left[1]) == 0, "the aim moves 1 m: the neighbour's snap shows (%s)" % str(left))
	var turned: Array = held.held_snap([anchor, 180, true], aim + Vector3(1.0, 0.0, 0.0), true, 3.0, ["wooden_wall_kit", 90, 0, false, 12])
	check(int(turned[1]) == 180, "after R the hold is dropped (%s)" % str(turned))
	var freed: Array = held.held_snap([aim, 30, false], aim + Vector3(1.0, 0.0, 0.0), true, 3.0, ["wooden_wall_kit", 90, 0, true, 12])
	check(not bool(freed[2]), "snap off (V) drops the hold (%s)" % str(freed))
	held.held_snap([anchor, 90, true], aim, true, 3.0, wall)
	var placed: Array = held.held_snap([neighbour, 0, true], aim, true, 3.0, ["wooden_wall_kit", 0, 0, false, 13])
	check(placed[0] == neighbour, "a piece set down near (the rows change) drops the hold: the ghost moves to the free cell (%s)" % str(placed))
	var chest: Array = held.held_snap([anchor, 0, true], aim, false, 3.0, ["plank_chest_kit", 0, 0, false, 13])
	var chest2: Array = held.held_snap([aim + Vector3(0.3, 0.0, 0.0), 0, true], aim + Vector3(0.3, 0.0, 0.0), false, 3.0, ["plank_chest_kit", 0, 0, false, 13])
	check(chest[0] == anchor and chest2[0] == aim + Vector3(0.3, 0.0, 0.0), "a chest on a floor follows the aim (no hold) (%s, %s)" % [str(chest), str(chest2)])
	# The ghost's turn: taken from the camera once, then kept (source: the facing line reads _ghost_facing, the non-piece ghost turns by it).
	var src: String = FileAccess.get_file_as_string("res://src/client/held_item.gd")
	check(src.contains("if _is_roof_panel(kit) else _ghost_facing") and src.contains("else deg_to_rad(float(facing + build_turn))"), "the ghost's turn is its own, not the live camera's (a roof panel's is the camera's)")
	check(src.contains("R: turn it;"), "the placing hint says R turns it")
	held.free()
	held.held_snap([anchor, 90, true], aim, true, 3.0, wall)
	var far_small: Array = held.held_snap([neighbour, 0, true], aim + Vector3(1.2, 0.0, 0.0), true, 35.0, wall)
	check(far_small[0] == anchor, "35 m off, a 1.2 m move of the aim keeps the hold (0.04 of the distance) (%s)" % str(far_small))
	print("ghost keeps turn: %d failures" % failures)
	quit(1 if failures > 0 else 0)
