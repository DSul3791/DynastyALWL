extends SceneTree

# A hammer hit anywhere on a blueprint builds it (Dave 5 Dec 2026: "when I hit a blueprint with my hammer trying to finish it it will return its not
# damaged so it doesnt need repaired ... it seems like I always have hit them on the legs or the side"). A blueprint site has no collider, so the aim
# ray went through its middle to the ground behind, and the finished piece nearest that point was sent for repair. Now the ray is tested against
# every site's drawn box first (inventory_view.gd site_on_ray, held_item.gd _repair_aim, the aim _repair_here and the Repair caption use).
#   godot --headless --path . --script res://src/worldgen/tools/test_hammer_aim_site.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const RecipeTableScript := preload("res://src/shared/recipe_table.gd")
const ViewScript := preload("res://src/client/inventory_view.gd")
const Interact := preload("res://src/shared/interact_rules.gd")
const Rules := preload("res://src/shared/placement_rules.gd")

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

	# R-BUILD-BLUEPRINT-AIM (Dave 5 Dec 2026): "if your crosshairs are on a blueprint it should be the only thing targetable", up close as well as
	# far, and "I would click on this blueprint and the one next to it would complete". Each site's parts are turned boxes now.
	for id in view._world.keys():
		view._world.erase(id)

	# Two wall blueprints side by side on a line turned 45 degrees: one world-square box round each overlapped the other's middle.
	var turn: float = 45.0
	var along: Vector3 = Vector3(cos(deg_to_rad(turn)), 0.0, -sin(deg_to_rad(turn)))
	var wall_state: int = int(view._structure_by_state(22).get("state", 22)) if not view._structure_by_state(22).is_empty() else state
	var left_at: Vector3 = Vector3(2.0, 0.0, 0.0)
	var right_at: Vector3 = left_at + along * 2.0
	view._world[21] = {"node": null, "number": 0, "count": 1, "pos": left_at, "state": wall_state, "yaw": turn, "light": null, "site": [["stick", 6, 2]]}
	view._world[22] = {"node": null, "number": 0, "count": 1, "pos": right_at, "state": wall_state, "yaw": turn, "light": null, "site": [["stick", 6, 2]]}
	for k in range(5):
		var f: float = 0.15 + 0.175 * float(k)   # along the left wall, from near its middle to near its edge with the right one
		var aim: Vector3 = left_at + along * (f * 1.0 - 0.0) + Vector3(0.0, 1.0, 0.0)
		check(view.site_on_ray(eye, (aim - eye).normalized(), 8.0, INF) == 21, "turned walls side by side: aimed %.2f m along the left one, the left one" % f)
	check(view.site_on_ray(eye, (right_at + Vector3(0.0, 1.0, 0.0) - eye).normalized(), 8.0, INF) == 22, "aimed at the right one's middle, the right one")

	# Up close: the eyes 0.3 m from the left wall's face, looking at it.
	var close_eye: Vector3 = left_at + Vector3(0.0, 1.6, 0.0) + (Vector3(-along.z, 0.0, along.x) * -0.4)
	check(view.site_on_ray(close_eye, (left_at + Vector3(0.0, 1.2, 0.0) - close_eye).normalized(), Interact.site_hit_m(), INF) == 21, "right up against a blueprint, it is aimed at")

	# Standing inside a big blueprint (a lean-to's footprint) and looking at a wall blueprint in front of its far side: the wall, not the lean-to round you.
	view._world[23] = {"node": null, "number": 0, "count": 1, "pos": Vector3(0.0, 0.0, 10.0), "state": 5, "yaw": 0.0, "light": null, "site": [["stick", 20, 0]]}
	view._world[24] = {"node": null, "number": 0, "count": 1, "pos": Vector3(1.2, 0.0, 10.0), "state": wall_state, "yaw": 90.0, "light": null, "site": [["stick", 6, 0]]}
	var inside_eye: Vector3 = Vector3(0.0, 1.6, 10.0)
	check(view.site_on_ray(inside_eye, Vector3(1.0, -0.4, 0.0).normalized(), Interact.site_hit_m(), INF) == 24, "inside a lean-to blueprint, aimed at a wall blueprint before its far side: the wall")
	check(view.site_on_ray(inside_eye, Vector3(-1.0, -0.2, 0.0).normalized(), Interact.site_hit_m(), INF) == 23, "inside it, aimed the other way: the lean-to")
	view._world.erase(23)
	view._world.erase(24)

	# The nearest-piece fallback (finished pieces) never takes a blueprint.
	check(view.structure_id_near(left_at, 3.5, true) == 0 and view.structure_id_near(left_at) == 21, "the nearest-piece pick skips blueprints when asked (the hammer asks)")

	# E and the list: the blueprint the crosshair is on, with its name and a list even for one material, though the other is nearer.
	view._player_position = func(): return Vector3.ZERO
	view.view_direction = func(): return (left_at + Vector3(0.0, 1.0, 0.0) - eye).normalized()
	var probe: Dictionary = view._probe_structure()
	check(int(view._nearest_struct(true)) == 0, "no blueprint is offered by nearness")
	check(str(probe.get("lines", "")).contains("(blueprint)") and str(probe.get("lines", "")).contains("[color=") and bool(probe.get("always_lines", false)), "the probe is the aimed blueprint: its name and its green/red list, shown in or out of inspection (%s)" % str(probe.get("lines", "")))
	view.view_direction = func(): return (right_at + Vector3(0.0, 1.0, 0.0) - eye).normalized()
	var probe_right: Dictionary = view._probe_structure()
	check(probe_right.get("point", Vector3.ZERO) != probe.get("point", Vector3.ZERO), "turning the crosshair to the other blueprint picks the other one")
	view.view_direction = Callable()
	check(view._site_lines([["stick", 1, 0]], "Wall (blueprint)").count("\n") == 1 and view._site_lines([["stick", 1, 0]]).contains("[color=#ff5555]"), "one material needed: still a list line, red when not to hand")
	# QA #201 ("wooden pins? where are they, where do I look, how do I build it?"): a red line says where the material is made; a green line and a gathered material say nothing more.
	view.recipes = RecipeTableScript.load_default(table)   # setup() is not run here; it sets recipes in the game
	var pins: String = view._site_lines([["wooden_pin", 10, 0]])
	check(pins.contains(" - made at a ") and not view._site_lines([["wooden_pin", 10, 10]]).contains("made at") and not view._site_lines([["stone", 4, 0]]).contains("made"), "a missing material names where it is made (%s)" % pins)
	check(view.made_where("lumber") == " - made by hand" and view.made_where("stick") == "", "planks say by hand (not the sawmill); sticks are gathered, so no hint")

		# The hammer's repair asks for the site on the aim before the piece nearest the hit.
	var src: String = FileAccess.get_file_as_string("res://src/client/held_item.gd").replace("\r\n", "\n")
	var at: int = src.find("func _repair_aim")
	var body: String = src.substr(at, src.find("\nfunc ", at + 10) - at)
	check(body.find("site_on_ray") > 0 and body.find("site_on_ray") < body.find("structure_id_near"), "_repair_aim asks site_on_ray before structure_id_near")

	view.free()
	_ghost_on_site_checks()
	_nested_site_checks()
	print("%d failures" % failures)
	quit(1 if failures > 0 else 0)


# The placing ghost aims at blueprints too (Dave 17 Dec 2026, R-BUILD-BLUEPRINT-ORDER: "they only snap or connect to finished pieces"): aimed at a
# blueprint wall's top, the meet point (pick_site_meet, as held_item._update_blueprint uses it) puts a ceiling on the wall top; the ground behind,
# where the physics ray went before, puts it on the foundation floor.
func _ghost_on_site_checks() -> void:

	var cfg: Dictionary = Rules.load_config()
	var slab: int = int(cfg["structures"]["foundation_section"]["state"])
	var wall: int = int(cfg["structures"]["wall_section"]["state"])
	var rows: Array = [{"pos": Vector3(100.0, 0.0, 100.0), "state": slab, "yaw": 0.0}, {"pos": Vector3(101.0, 0.3, 98.0), "state": wall, "yaw": 0.0}]
	var shapes: Array = [[2, [[Transform3D(Basis(), Vector3(101.0, 0.3, 98.0)), AABB(Vector3(-1.0, 0.0, -0.125), Vector3(2.0, 4.0, 0.25)).grow(0.05)]]]]
	var eye: Vector3 = Vector3(101.0, 5.5, 101.0)
	var dir: Vector3 = (Vector3(101.0, 4.3, 98.0) - eye).normalized()
	var met: Array = ViewScript.pick_site_meet(shapes, eye, dir, 5.0, INF)
	check(int(met[0]) == 2, "the aim meets the blueprint wall (%s)" % str(met))
	var on_top: Array = Rules.snap(cfg, "floor_section_kit", eye + dir * float(met[1]), 0, rows)
	check(bool(on_top[2]) and absf((on_top[0] as Vector3).y - 4.3) < 0.01, "a ceiling aimed at a blueprint wall's top goes on the wall top (%s)" % str(on_top))
	var on_ground: Array = Rules.snap(cfg, "floor_section_kit", Vector3(101.0, 0.0, 99.0), 0, rows)
	check(absf((on_ground[0] as Vector3).y - 4.3) > 1.0, "aimed at the ground behind it, as before the fix, it does not (%s)" % str(on_ground))


# A door blueprint inside a doorway blueprint (Dave 18 Dec 2026, live 13758: "I cannot target the door blueprint to remove it. it just keeps saying
# doorway"): the doorway's drawn box covers its opening and is met first, so the door inside it wins when the ray meets it there.
func _nested_site_checks() -> void:
	var doorway: Array = [1, [[Transform3D(Basis(), Vector3.ZERO), AABB(Vector3(-2.0, 0.0, -0.15), Vector3(4.0, 4.0, 0.3)).grow(0.05)]]]
	var door: Array = [2, [[Transform3D(Basis(), Vector3.ZERO), AABB(Vector3(-0.5, 0.0, -0.03), Vector3(1.0, 2.1, 0.06)).grow(0.05)]]]
	var eye: Vector3 = Vector3(0.0, 1.6, 3.0)
	check(int(ViewScript.pick_site_meet([doorway, door], eye, Vector3(0.0, 0.0, -1.0), 5.0)[0]) == 2, "aimed at the door in a doorway blueprint: the door")
	check(int(ViewScript.pick_site_meet([door, doorway], eye, Vector3(0.0, 0.0, -1.0), 5.0)[0]) == 2, "the same in either row order")
	check(int(ViewScript.pick_site_meet([doorway, door], Vector3(1.5, 1.6, 3.0), Vector3(0.0, 0.0, -1.0), 5.0)[0]) == 1, "aimed at the wall beside the door: the doorway")
	check(int(ViewScript.pick_site_meet([doorway, door], eye + Vector3(0.0, 1.5, 0.0), Vector3(0.0, 0.0, -1.0), 5.0)[0]) == 1, "aimed over the door: the doorway")
	var wall: Array = [3, [[Transform3D(Basis(), Vector3.ZERO), AABB(Vector3(-2.0, 0.0, -0.125), Vector3(4.0, 4.0, 0.25))]]]
	var floor_row: Array = [4, [[Transform3D(Basis(), Vector3(0.0, 0.0, -2.0)), AABB(Vector3(-2.0, -0.2, -2.0), Vector3(4.0, 0.2, 4.0))]]]
	check(int(ViewScript.pick_site_meet([wall, floor_row], Vector3(0.0, 1.6, 3.0), (Vector3(0.0, 0.05, 0.0) - Vector3(0.0, 1.6, 3.0)).normalized(), 5.0)[0]) == 3, "a wall's foot aimed at: the wall, not the floor behind it")
