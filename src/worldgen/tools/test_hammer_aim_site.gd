extends SceneTree

# A hammer hit anywhere on a blueprint builds it (Dave 5 Dec 2026: "when I hit a blueprint with my hammer trying to finish it it will return its not
# damaged so it doesnt need repaired ... it seems like I always have hit them on the legs or the side"). A blueprint site has no collider, so the aim
# ray went through its middle to the ground behind, and the finished piece nearest that point was sent for repair. Now the ray is tested against
# every site's drawn box first (inventory_view.gd site_on_ray, held_item.gd _repair_here).
#   godot --headless --path . --script res://src/worldgen/tools/test_hammer_aim_site.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ViewScript := preload("res://src/client/inventory_view.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += 0 if ok else 1


func _initialize() -> void:   # not _init: the drawn ghost below needs the scene tree up (global transforms)
	var table = ItemTableScript.load_default()
	var view = ViewScript.new()
	view.table = table
	view._player_position = func(): return Vector3.ZERO
	var state: int = -1

	for s in range(5, 400):
		if not view._structure_by_state(s).is_empty() and view._structure_by_state(s).has("footprint_x") and float(view._structure_by_state(s)["footprint_x"]) <= 2.0:
			state = s
			break

	check(state >= 5, "a small structure state to build, footprint 2 m or less (%d)" % state)
	var foot: float = float(view._structure_by_state(state).get("footprint_x", 1.0))

	# The player at the origin, eyes 1.6 m up, facing +x. A blueprint site 3 m ahead (no node: drawn later, its footprint 2 m tall), a finished
	# piece of the same kind 3 m past it, and the ground the physics ray hits just in front of that piece.
	view._world[1] = {"node": null, "number": 0, "count": 1, "pos": Vector3(3.0, 0.0, 0.0), "state": state, "yaw": 0.0, "light": null, "site": [[1, 4, 0]]}
	view._world[2] = {"node": null, "number": 0, "count": 1, "pos": Vector3(3.0 + foot + 3.0, 0.0, 0.0), "state": state, "yaw": 0.0, "light": null}
	var eye: Vector3 = Vector3(0.0, 1.6, 0.0)
	var middle: Vector3 = (Vector3(3.0, 1.0, 0.0) - eye).normalized()   # at the middle of the ghost
	var ground_hit: Vector3 = Vector3(3.0 + foot + 2.0, 0.0, 0.0)
	var ground_m: float = eye.distance_to(ground_hit)

	# Before the fix the hammer took the piece nearest the physics hit: the finished one ("needs no repair").
	check(view.structure_id_near(ground_hit) == 2, "the old pick, the piece nearest the ground behind, is the finished one (%d)" % view.structure_id_near(ground_hit))
	check(view.site_on_ray(eye, middle, 8.0, ground_m) == 1, "aimed at the middle of the blueprint, the hammer takes the blueprint")
	var top: Vector3 = (Vector3(3.0, 1.9, 0.0) - eye).normalized()
	check(view.site_on_ray(eye, top, 8.0, INF) == 1, "aimed near its top, with nothing hit behind, the blueprint too")
	var legs: Vector3 = (Vector3(3.0, 0.1, 0.0) - eye).normalized()
	check(view.site_on_ray(eye, legs, 8.0, eye.distance_to(Vector3(3.0, 0.0, 0.0))) == 1, "aimed at its legs, the blueprint as before")
	var over: Vector3 = (Vector3(3.0, 4.0, 0.0) - eye).normalized()
	check(view.site_on_ray(eye, over, 8.0, INF) == 0, "aimed over it, no blueprint: the finished piece's answer can come")
	check(view.site_on_ray(eye, middle, 8.0, 1.0) == 0, "a wall hit 1 m ahead stands in front of the blueprint: not aimed at")
	check(view.site_on_ray(eye, middle, 2.0, INF) == 0, "out of the hammer's reach: none")

	# Two blueprints on the line: the nearer one.
	view._world[3] = {"node": null, "number": 0, "count": 1, "pos": Vector3(6.0 + foot, 0.0, 0.0), "state": state, "yaw": 0.0, "light": null, "site": [[1, 4, 0]]}
	check(view.site_on_ray(eye, (Vector3(9.0, 1.0, 0.0) - eye).normalized(), 12.0, INF) == 1, "two blueprints in line: the nearer one")

	# Dave 5 Dec 2026, build 12155 (before this fix): "really hard to get it to pick the wall", standing at arm's length before a wall blueprint set
	# between two finished walls, the crosshair in its open middle, "Too far to repair that." A drawn wall ghost (2 m wide, 2.4 m high, turned to face
	# the player), finished walls in line either side of it, and a finished wall of the room behind it that the physics ray hits through the ghost.
	for id in [1, 2, 3]:
		view._world.erase(id)

	var ghost: Node3D = Node3D.new()
	var slab: MeshInstance3D = MeshInstance3D.new()
	var shape: BoxMesh = BoxMesh.new()
	shape.size = Vector3(2.0, 2.4, 0.2)
	slab.mesh = shape
	slab.position = Vector3(0.0, 1.2, 0.0)
	ghost.add_child(slab)
	ghost.rotation_degrees = Vector3(0.0, 90.0, 0.0)
	ghost.position = Vector3(1.5, 0.0, 0.0)
	get_root().add_child(ghost)
	await process_frame
	check(ghost.is_inside_tree(), "the drawn ghost is in the scene tree (its box is read from its global transform)")
	view._world[11] = {"node": ghost, "number": 0, "count": 1, "pos": Vector3(1.5, 0.0, 0.0), "state": state, "yaw": 90.0, "light": null, "site": [[1, 4, 0]]}
	view._world[12] = {"node": null, "number": 0, "count": 1, "pos": Vector3(1.5, 0.0, -2.0), "state": state, "yaw": 90.0, "light": null}
	view._world[13] = {"node": null, "number": 0, "count": 1, "pos": Vector3(1.5, 0.0, 2.0), "state": state, "yaw": 90.0, "light": null}
	view._world[14] = {"node": null, "number": 0, "count": 1, "pos": Vector3(4.5, 0.0, 0.0), "state": state, "yaw": 90.0, "light": null}
	var centre: Vector3 = (Vector3(1.5, 1.4, 0.0) - eye).normalized()
	var back_hit: Vector3 = eye + centre * ((4.5 - 0.1) / centre.x)   # the room's far wall, through the ghost
	check(view.structure_id_near(back_hit) == 14, "12155's pick, the piece nearest the far wall the ray hit, is a finished wall: \"Too far to repair that\" (%d)" % view.structure_id_near(back_hit))
	check(view.site_on_ray(eye, centre, 8.0, eye.distance_to(back_hit)) == 11, "crosshair in the open middle of the wall blueprint between two walls: the blueprint")
	for aim in [Vector3(1.5, 2.2, 0.85), Vector3(1.5, 0.3, -0.85), Vector3(1.5, 1.2, 0.95)]:
		var d: Vector3 = (aim - eye).normalized()
		check(view.site_on_ray(eye, d, 8.0, eye.distance_to(eye + d * ((4.5 - 0.1) / d.x))) == 11, "aimed at %s on the blueprint, near its edges: the blueprint" % str(aim))
	var beside: Vector3 = (Vector3(1.5, 1.2, -2.0) - eye).normalized()
	check(view.site_on_ray(eye, beside, 8.0, eye.distance_to(Vector3(1.4, 1.2, -2.0) )) == 0, "aimed at the finished wall beside it: not the blueprint (that wall's own answer comes)")
	ghost.free()

	# The hammer's repair asks for the site on the aim before the piece nearest the hit.
	var src: String = FileAccess.get_file_as_string("res://src/client/held_item.gd")
	var at: int = src.find("func _repair_here")
	var body: String = src.substr(at, src.find("\nfunc ", at + 10) - at)
	check(body.find("site_on_ray") > 0 and body.find("site_on_ray") < body.find("structure_id_near"), "_repair_here asks site_on_ray before structure_id_near")

	view.free()
	print("%d failures" % failures)
	quit(1 if failures > 0 else 0)
