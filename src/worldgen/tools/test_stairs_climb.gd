extends SceneTree

# Can the player walk up Kathleen's wooden stairs with the existing step-up logic (Sal and the moderator asked, 31 Oct 2026)? The real model (piece_look.gd stairs(): ten treads of
# 0.24 m rise and 0.24 m run, 0.9 m wide, stepped solid blocks, foot at z +1.2, top at z -1.2) on a flat floor, a capsule body like the player's, walking straight at it and slightly off
# centre at walking pace, with data/movement.json step_up_m; then walking back down. Passes when the body ends on the top tread (y about 4.0 m) and comes back to the floor.
#   godot --headless --path . --script res://src/worldgen/tools/test_stairs_climb.gd

const StepUp := preload("res://src/client/step_up.gd")
const PieceLook := preload("res://src/client/piece_look.gd")

var failures: int = 0


func _check(ok: bool, text: String) -> void:
	print(("ok   " if ok else "FAIL ") + text)

	if not ok:
		failures += 1


func _initialize() -> void:
	var step_limit: float = float(JSON.parse_string(FileAccess.get_file_as_string("res://data/movement.json"))["step_up_m"])
	var root_node: Node3D = Node3D.new()
	root.add_child.call_deferred(root_node)
	await process_frame
	var floor_body: StaticBody3D = StaticBody3D.new()
	var floor_shape: CollisionShape3D = CollisionShape3D.new()
	var floor_box: BoxShape3D = BoxShape3D.new()
	floor_box.size = Vector3(60.0, 1.0, 60.0)
	floor_shape.shape = floor_box
	floor_body.add_child(floor_shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	root_node.add_child(floor_body)
	var stairs: Node3D = PieceLook.stairs()
	root_node.add_child(stairs)
	# A landing at the top so the walker has somewhere to stand once up (a floor piece at 4.0 m).
	var landing: StaticBody3D = StaticBody3D.new()
	var landing_shape: CollisionShape3D = CollisionShape3D.new()
	var landing_box: BoxShape3D = BoxShape3D.new()
	landing_box.size = Vector3(3.0, 0.2, 3.0)
	landing_shape.shape = landing_box
	landing.add_child(landing_shape)
	landing.position = Vector3(0.0, 3.9, -3.5)
	root_node.add_child(landing)
	var body: CharacterBody3D = CharacterBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	shape.shape = capsule
	body.add_child(shape)
	body.wall_min_slide_angle = 0.0
	root_node.add_child(body)
	body.global_position = Vector3(0.05, 0.95, 4.3)
	await physics_frame
	await physics_frame
	await physics_frame
	var delta: float = 1.0 / 60.0
	var best_y: float = 0.0

	# Walk north (-z) into the foot of the stairs at walking pace (about 3 m/s).
	for i in 360:
		body.velocity = Vector3(0.0, body.velocity.y - 20.0 * delta, -3.0)
		StepUp.try(body, Vector3(body.velocity.x, 0.0, body.velocity.z) * delta, step_limit) if body.is_on_floor() else 0.0
		body.move_and_slide()
		best_y = maxf(best_y, body.global_position.y)
		await physics_frame

	print("stairs: step_up_m %.2f, highest feet y reached %.2f (the walker went on over the landing and off its far edge)" % [step_limit, best_y - 0.9])
	_check(step_limit >= 0.25, "the step-up limit (%.2f m) is above the riser (0.25 m)" % step_limit)
	_check(best_y - 0.9 > 3.8, "the walker climbed the flight and stood at the top (highest feet y %.2f of 4.0)" % (best_y - 0.9))

	# A slow 1.4 m/s pace (the old walk; terrain_client.gd WALK_SPEED is 3.2 since 10 Nov 2026, the first leg above uses 3.0).
	body.global_position = Vector3(0.05, 0.95, 4.3)
	body.velocity = Vector3.ZERO
	best_y = 0.0

	for i in 900:
		body.velocity = Vector3(0.0, body.velocity.y - 20.0 * delta, -1.4)
		StepUp.try(body, Vector3(body.velocity.x, 0.0, body.velocity.z) * delta, step_limit) if body.is_on_floor() else 0.0
		body.move_and_slide()
		best_y = maxf(best_y, body.global_position.y)
		await physics_frame

	_check(best_y - 0.9 > 3.8, "a slow walker at 1.4 m/s climbs it too (highest feet y %.2f)" % (best_y - 0.9))
	# A Rustic - Stairs 2x2 (Dave 31 Dec 2026, design/STAIRS_2X2_PLAN.md): 2 m wide, eight 0.25 m steps from z +1.0 to z -1.0, 2 m up, beside the first
	# flight at x 20; a landing (a ceiling cell on Pillar 2 m) at its top. Walked up off centre (x +0.6) at walking pace.
	var wide: Node3D = PieceLook.tier_stairs("log", 2.0, 8)
	wide.position = Vector3(20.0, 0.0, 0.0)
	root_node.add_child(wide)
	var half_landing: StaticBody3D = StaticBody3D.new()
	var half_shape: CollisionShape3D = CollisionShape3D.new()
	var half_box: BoxShape3D = BoxShape3D.new()
	half_box.size = Vector3(2.0, 0.2, 2.0)
	half_shape.shape = half_box
	half_landing.add_child(half_shape)
	half_landing.position = Vector3(20.0, 1.9, -2.0)
	root_node.add_child(half_landing)
	await physics_frame
	body.global_position = Vector3(20.6, 0.95, 3.3)
	body.velocity = Vector3.ZERO
	best_y = 0.0

	for i in 360:   # the same 6 s as the first flight (Lane B d1c13d46: 120 frames ended mid-climb at feet y 1.69)
		body.velocity = Vector3(0.0, body.velocity.y - 20.0 * delta, -3.0)

		if body.is_on_floor():
			StepUp.try(body, Vector3(body.velocity.x, 0.0, body.velocity.z) * delta, step_limit)

		body.move_and_slide()
		best_y = maxf(best_y, body.global_position.y)
		await physics_frame

	_check(best_y - 0.9 > 1.8, "a walker climbs a Stairs 2x2 off centre to its 2 m landing (highest feet y %.2f of 2.0)" % (best_y - 0.9))
	print("stairs climb: %d failures" % failures)
	quit(1 if failures > 0 else 0)
