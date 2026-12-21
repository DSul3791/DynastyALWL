extends SceneTree

# A cart, sleigh or wagon leans with the ground under it, and a crate riding on it leans with the cart (Dave 21 Dec 2026: "the wagons and the
# carts need to start tipping with the angle of the terrain. they look strange locked to horizontal"; inventory_view.gd _vehicle_turn).
#   godot --headless --path . --script res://src/worldgen/tools/test_cart_tilt.gd

const WAGON := 447   # structures.json Small wagon: two crate spots
const CRATE := 10    # any state that is not a vehicle

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


# A wide slope whose top face goes through the origin, turned by `turn`.
func _slope(turn: Basis) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(20.0, 1.0, 20.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	body.add_child(shape)
	body.basis = turn
	root.add_child(body)
	return body


func _cart(view: Object, id: int, at: Vector3) -> Node3D:
	var node: Node3D = Node3D.new()
	node.position = at
	root.add_child(node)
	view._world[id] = {"state": WAGON, "pos": at, "yaw": 0.0, "node": node}
	return node


func _initialize() -> void:
	var view = load("res://src/client/inventory_view.gd").new()

	# Nose uphill: the ground rises toward +z, so the cart's +z end tips up.
	var slope: StaticBody3D = _slope(Basis(Vector3.RIGHT, deg_to_rad(-15.0)))
	var cart: Node3D = _cart(view, 1, Vector3.ZERO)
	await physics_frame
	await physics_frame
	var tilt: Quaternion = view._vehicle_turn(1, cart)
	var nose: float = rad_to_deg(asin((tilt * Vector3.BACK).y))
	check(nose > 10.0 and nose < 20.0, "on a 15 degree slope up toward +z the nose is up about 15 degrees (%.1f)" % nose)
	check(absf((tilt * Vector3.RIGHT).y) < 0.05, "and it does not roll")
	check(not view._tilt_retry.has(1), "every corner found ground: no retry")
	slope.free()

	# Side uphill: the ground rises toward +x, so the +x side is up.
	slope = _slope(Basis(Vector3.BACK, deg_to_rad(15.0)))
	await physics_frame
	await physics_frame
	tilt = view._vehicle_turn(1, cart)
	check((tilt * Vector3.RIGHT).y > 0.15, "on a slope up toward +x the +x side is up (%.2f)" % (tilt * Vector3.RIGHT).y)
	check(absf((tilt * Vector3.BACK).y) < 0.05, "and the nose stays level")
	slope.free()

	# Flat ground with a riding crate standing under a corner ray: the crate is not ground.
	slope = _slope(Basis.IDENTITY)
	var crate: StaticBody3D = StaticBody3D.new()
	var crate_shape: CollisionShape3D = CollisionShape3D.new()
	var crate_box: BoxShape3D = BoxShape3D.new()
	crate_box.size = Vector3(0.5, 1.0, 0.5)
	crate_shape.shape = crate_box
	crate.add_child(crate_shape)
	crate.position = Vector3(-0.7, 0.5, -1.04)   # under the back -x corner ray, its top 1.0 m up
	root.add_child(crate)
	view._world[2] = {"state": CRATE, "pos": crate.position, "yaw": 0.0, "node": crate, "on": true}
	view._world[1]["riders"] = [2]
	await physics_frame
	await physics_frame
	tilt = view._vehicle_turn(1, cart)
	check(tilt.angle_to(Quaternion.IDENTITY) < 0.02, "a riding crate under a corner does not tip the cart (%.3f rad)" % tilt.angle_to(Quaternion.IDENTITY))

	# A crate row known before its cart row: found when asked again, and a redrawn cart (no riders) gets it back.
	view._world[1].erase("riders")
	view._world[2].erase("cart")
	check(view._cart_under(2) == 1 and (view._world[1]["riders"] as Array).has(2), "a crate finds its cart and is listed as its rider")
	view._world[1].erase("riders")
	check(view._cart_under(2) == 1 and (view._world[1].get("riders", []) as Array).has(2), "a redrawn cart row gets its rider back")
	var src: String = FileAccess.get_file_as_string("res://src/client/inventory_view.gd")
	check(src.find("a crate row drawn before its cart's finds its cart now") >= 0, "drawing a cart wakes the crates on it")

	# No ground under it yet (streamed in): level for now, and asked again each second.
	var far: Node3D = _cart(view, 3, Vector3(500.0, 0.0, 500.0))
	tilt = view._vehicle_turn(3, far)
	check(tilt.angle_to(Quaternion.IDENTITY) < 0.001 and view._tilt_retry.has(3), "no ground found: level, and kept for a retry")
	view._tilt_tick(Time.get_ticks_msec() + 2000)
	check(view._gliding.has(3), "the retry tick sets it gliding again")
	view._world.erase(3)
	view._tilt_tick(Time.get_ticks_msec() + 4000)
	check(not view._tilt_retry.has(3), "a cart gone from sight leaves the retry list")

	view.free()
	print("test_cart_tilt: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
