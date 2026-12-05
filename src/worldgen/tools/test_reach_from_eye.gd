extends SceneTree

# Take-down and repair reach a placed piece from the eyes as well as the feet (IDEAS 5 Dec 2026 line 7: a roof panel overhead was out of reach from the
# floor under it, measured from the feet). Interact.body_distance measures from the nearest point between the feet and the eyes; the server's take-down
# and repair, E's use of a piece (a door, a chest) and the client's E offer all use it.
#   godot --headless --path . --script res://src/worldgen/tools/test_reach_from_eye.gd

const Interact := preload("res://src/shared/interact_rules.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const ViewScript := preload("res://src/client/inventory_view.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += 0 if ok else 1


func _init() -> void:
	var feet: Vector3 = Vector3(5.0, 10.0, -3.0)
	var roof: Vector3 = feet + Vector3(1.0, 3.2, 0.0)   # a roof panel 3.2 m up, a metre to the side
	check(feet.distance_to(roof) > ViewScript.PIECE_REACH_M, "from the feet the roof panel is past E's reach (%.2f m)" % feet.distance_to(roof))
	check(absf(Interact.body_distance(feet, roof) - Vector2(1.0, 1.6).length()) < 0.001, "from the body it is measured from the eyes (%.2f m)" % Interact.body_distance(feet, roof))
	check(Interact.body_distance(feet, roof) <= ViewScript.PIECE_REACH_M and Interact.body_distance(feet, roof) <= Interact.server_reach_m(), "so it is in reach, client and server")
	var floor_piece: Vector3 = feet + Vector3(2.0, -0.5, 0.0)
	check(is_equal_approx(Interact.body_distance(feet, floor_piece), feet.distance_to(floor_piece)), "a piece below the feet: measured from the feet as before")
	var wall: Vector3 = feet + Vector3(2.0, 0.8, 0.0)
	check(is_equal_approx(Interact.body_distance(feet, wall), 2.0), "a piece at chest height: its flat distance")
	var far: Vector3 = feet + Vector3(0.0, 5.5, 0.0)
	check(Interact.body_distance(feet, far) > Interact.server_reach_m(), "a piece 5.5 m up stays out of reach")

	for x in range(-30, 31):
		for y in range(-30, 31):
			var p: Vector3 = feet + Vector3(float(x) * 0.1, float(y) * 0.1, 0.7)

			if Interact.body_distance(feet, p) > feet.distance_to(p) + 0.0001:
				check(false, "never farther than from the feet (%s)" % str(p))

	# The client offers the roof panel overhead (hold E takes it down).
	var view = ViewScript.new()
	view.table = ItemTableScript.load_default()
	view._player_position = func(): return feet
	view._world[1] = {"node": null, "number": 0, "count": 1, "pos": roof, "state": 24, "yaw": 0.0, "light": null}
	check(view._nearest_struct(true) == 1, "the client offers the roof panel overhead")
	view.free()

	# The server's take-down and repair measure the same way.
	var src: String = FileAccess.get_file_as_string("res://src/stream/server_items.gd")

	for fn in ["func _take_down(", "func _repair_struct(", "func _use_struct("]:
		var at: int = src.find(fn)
		var body: String = src.substr(at, src.find("\nfunc ", at + 10) - at)
		check(at > 0 and body.find("Interact.body_distance(_peer_pos[peer]") > 0, "%s measures reach with Interact.body_distance" % fn)

	print("%d failures" % failures)
	quit(1 if failures > 0 else 0)
