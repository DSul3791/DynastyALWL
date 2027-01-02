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


func src_of(path: String, fn: String) -> String:
	var src: String = FileAccess.get_file_as_string(path).replace("\r\n", "\n")
	var at: int = src.find(fn)
	return "" if at < 0 else src.substr(at, src.find("\nfunc ", at + 10) - at)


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
	# TODO 9: the second row of a wide Roof 45 has its middle 5.4 m over the floor. It is reached at its nearest part, from the floor under its low edge.
	var PlacementRules = load("res://src/shared/placement_rules.gd")
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]
	var high: Vector3 = Vector3(20.0, 15.4, 0.0)   # yaw 0: the slope rises toward -Z, so the low edge is 1 m toward +Z, 4.4 m up
	var under: Vector3 = Vector3(20.0, 10.0, 1.5)
	var near_pt: Vector3 = PlacementRules.roof_panel_closest(cfg["roof_section"], high, 0.0, under + Vector3(0.0, Interact.EYE_UP_M, 0.0))
	check(Interact.body_distance(under, high) > Interact.server_reach_m(), "the upper panel's middle is past the server's reach (%.2f m)" % Interact.body_distance(under, high))
	check(absf(near_pt.y - 14.4) < 0.01 and absf(near_pt.z - 1.0) < 0.01, "its nearest part is the low edge (%s)" % str(near_pt))
	check(Interact.body_distance(under, near_pt) <= ViewScript.PIECE_REACH_M, "so it is in reach from the floor (%.2f m)" % Interact.body_distance(under, near_pt))
	var turned: Vector3 = PlacementRules.roof_panel_closest(cfg["roof_section"], high, 90.0, Vector3(21.5, 11.6, 3.0))   # yaw 90: rising toward -X; a player off to the side
	check(turned.distance_to(Vector3(21.0, 14.4, 1.0)) < 0.01, "turned 90: the nearest part is the low corner on the player's side (%s)" % str(turned))
	view._player_position = func(): return under
	view._world.clear()
	view._world[2] = {"node": null, "number": 0, "count": 1, "pos": high, "state": 24, "yaw": 0.0, "light": null}
	check(view._nearest_struct(true) == 2, "the client offers the upper panel")
	view.free()
	var mid_src: String = src_of("res://src/stream/server_items.gd", "func _reach_point(")
	check(mid_src.find("PlacementRules.roof_panel_closest(") > 0, "the server's reach point is the panel's nearest part too")

	# The server's take-down and repair measure the same way.
	var src: String = FileAccess.get_file_as_string("res://src/stream/server_items.gd").replace("\r\n", "\n")

	for fn in ["func _take_down(", "func _repair_struct(", "func _use_struct("]:
		var at: int = src.find(fn)
		var body: String = src.substr(at, src.find("\nfunc ", at + 10) - at)
		check(at > 0 and body.find("Interact.body_distance(_peer_pos[peer]") > 0, "%s measures reach with Interact.body_distance" % fn)

	print("%d failures" % failures)
	quit(1 if failures > 0 else 0)
