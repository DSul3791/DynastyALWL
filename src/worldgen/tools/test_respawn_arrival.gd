extends SceneTree

# QA #44 (TINY, build 12155, 5 Dec 2026): passed out in the water, the player woke at the camp under the ground, bouncing up and down through
# it and hurt down to 11 health. The set-down after a respawn or rescue put the body's middle 0.5 m over the ground, so the feet were 0.4 m in
# it; a rescued player wakes lying, and the lying shape's middle was then under the ground's one-sided collision and dropped through.
# This test sets a body down the way terrain_client._arrive_on_ground does now (arrival.gd) on a one-sided floor like the ground's collision,
# at the rescue spot the server gives (2 m over the ground, server_items.dug_out_height, plus the client's SPAWN_LIFT_M), in every stance,
# lying first, and lets gravity run: the feet stay on the floor. The old set-down is run too and its end is printed (info, not judged).
# QA #47: the server's key budget and queue cap dropped urgent block requests (a loader waiting), which then failed after 30 s with
# "Error loading voxel block" and left a hole in the ground: urgent keys are now always queued (terrain_server._on_blocks_requested).
#   godot --headless --path . --script res://src/worldgen/tools/test_respawn_arrival.gd

const Arrival := preload("res://src/client/arrival.gd")
const StanceScript := preload("res://src/client/stance.gd")

const FLOOR_Y := 5.0
const GRAVITY := 20.0          # terrain_client GRAVITY
const SPAWN_LIFT_M := 0.5      # terrain_client SPAWN_LIFT_M
const OLD_ARRIVAL_M := 0.5     # the old terrain_client ARRIVAL_HEIGHT_M (the body's middle over the ground)
const FRAMES := 90             # 1.5 s at 60 a second

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


# A flat one-sided floor of triangles at FLOOR_Y (the ground's collision is a ConcavePolygonShape3D with no back faces), turned so it is a
# floor from above (checked with a down ray that ignores back faces).
func _floor(parent: Node3D, flip: bool) -> StaticBody3D:
	var a: Vector3 = Vector3(-20.0, FLOOR_Y, -20.0)
	var b: Vector3 = Vector3(20.0, FLOOR_Y, -20.0)
	var c: Vector3 = Vector3(20.0, FLOOR_Y, 20.0)
	var d: Vector3 = Vector3(-20.0, FLOOR_Y, 20.0)
	var faces: PackedVector3Array = PackedVector3Array([a, c, b, a, d, c]) if not flip else PackedVector3Array([a, b, c, a, c, d])
	var shape: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = false
	var node: CollisionShape3D = CollisionShape3D.new()
	node.shape = shape
	var body: StaticBody3D = StaticBody3D.new()
	body.add_child(node)
	parent.add_child(body)
	return body


func _player(parent: Node3D, stance_id: int, at: Vector3) -> CharacterBody3D:
	var body: CharacterBody3D = CharacterBody3D.new()   # as terrain_client._make_player
	body.collision_mask = 3
	body.wall_min_slide_angle = 0.0
	body.safe_margin = 0.01
	var shape: CollisionShape3D = CollisionShape3D.new()
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	shape.shape = capsule
	body.add_child(shape)
	var stance = StanceScript.new()
	stance.set_stance(stance_id)
	stance.apply_shape(shape)
	parent.add_child(body)
	body.global_position = at
	return body


# Gravity as terrain_client._move_player runs it, FRAMES frames; [lowest feet, last feet, on the floor at the end].
func _fall(body: CharacterBody3D) -> Array:
	var d: float = 1.0 / float(Engine.physics_ticks_per_second)
	var lowest: float = INF

	for k in FRAMES:
		body.velocity = Vector3(0.0, body.velocity.y - GRAVITY * d, 0.0)
		body.move_and_slide()
		lowest = minf(lowest, body.global_position.y - Arrival.BODY_HALF_M)
		await physics_frame

	return [lowest, body.global_position.y - Arrival.BODY_HALF_M, body.is_on_floor()]


func _initialize() -> void:
	Engine.physics_ticks_per_second = 60

	# 1. The rule, without physics.
	var spot_y: float = FLOOR_Y + 2.0   # the server's rescue spot: 2 m over the ground
	var set_y: float = Arrival.set_down_y(spot_y + SPAWN_LIFT_M, FLOOR_Y)
	check(is_equal_approx(set_y - Arrival.BODY_HALF_M, FLOOR_Y + Arrival.FEET_CLEAR_M), "a body waiting 2.5 m over the ground is set down with its feet %.2f m over it (feet at %.2f)" % [Arrival.FEET_CLEAR_M, set_y - Arrival.BODY_HALF_M])
	var raised: float = Arrival.set_down_y(FLOOR_Y + OLD_ARRIVAL_M, FLOOR_Y)
	check(not is_nan(raised) and raised - Arrival.BODY_HALF_M >= FLOOR_Y, "a body whose feet are in the ground (the old 0.5 m set-down) is raised out of it (feet at %.2f)" % (raised - Arrival.BODY_HALF_M))
	check(is_nan(Arrival.set_down_y(FLOOR_Y + Arrival.BODY_HALF_M + 0.1, FLOOR_Y)), "a body standing just over the ground is left where it is")
	check(is_nan(Arrival.set_down_y(10.0, NAN)), "no floor found: nothing is moved")
	check(is_equal_approx(Arrival.set_down_y(10.0, FLOOR_Y, FLOOR_Y + 3.0), FLOOR_Y + 3.0), "over water the body arrives at the water's surface, swimming, not on the bed")
	check(Arrival.respawn_floor_ok(FLOOR_Y, spot_y) and Arrival.respawn_floor_ok(FLOOR_Y - 3.0, spot_y), "a floor at the ground under the rescue spot (or a few metres under it) is the ground")
	check(not Arrival.respawn_floor_ok(FLOOR_Y - 12.0, spot_y) and not Arrival.respawn_floor_ok(NAN, spot_y), "a floor 12 m under the spot (a hole still loading, a cave) is waited past")
	check(Arrival.respawn_floor_ok(-50.0, NAN), "with no spot to judge by, any floor will do (a first join)")
	check(Arrival.respawn_floor_ok(FLOOR_Y, FLOOR_Y + 1.0, Arrival.RESUME_HOLE_M) and not Arrival.respawn_floor_ok(FLOOR_Y - 3.0, FLOOR_Y + 1.0, Arrival.RESUME_HOLE_M), "QA #95, back at the spot left: the ground under it is taken, a slope 3 m under it is waited past")

	# 2. Physics: a one-sided floor, a rescued player set down on it in every stance.
	var rn: Node3D = Node3D.new()
	root.add_child.call_deferred(rn)
	await process_frame
	var ground: StaticBody3D = _floor(rn, false)
	await physics_frame
	await physics_frame
	var probe: CharacterBody3D = _player(rn, StanceScript.STAND, Vector3(0.0, 20.0, 0.0))
	await physics_frame

	if is_nan(Arrival.floor_below(probe)):
		ground.queue_free()
		ground = _floor(rn, true)   # the other winding is the up face
		await physics_frame
		await physics_frame

	var found: float = Arrival.floor_below(probe)
	check(absf(found - FLOOR_Y) < 0.01, "the floor is found from above (at %.2f)" % found)
	probe.queue_free()
	await physics_frame

	# QA #95: logged out standing under a lean-to's low side (its roof 1.2 to 1.3 m over the ground, under RAY_UP_M over the body's middle):
	# the floor is the ground under it, not the roof's top.
	var roof: StaticBody3D = StaticBody3D.new()
	var slab: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(3.0, 0.1, 3.0)
	slab.shape = box
	roof.add_child(slab)
	rn.add_child(roof)
	roof.global_position = Vector3(12.0, FLOOR_Y + 1.25, 0.0)
	var under_roof: CharacterBody3D = _player(rn, StanceScript.STAND, Vector3(12.0, FLOOR_Y + Arrival.BODY_HALF_M + Arrival.FEET_CLEAR_M, 0.0))
	await physics_frame
	await physics_frame
	var roof_floor: float = Arrival.floor_below(under_roof)
	check(absf(roof_floor - FLOOR_Y) < 0.01, "under a low roof the floor is the ground under it, not the roof's top (found %.2f)" % roof_floor)
	under_roof.global_position.y += 1.0   # a resume waits 1 m over the spot left: the feet are the spot's
	await physics_frame
	var lifted: float = Arrival.floor_below(under_roof, 200.0, FLOOR_Y + Arrival.FEET_CLEAR_M)
	check(absf(lifted - FLOOR_Y) < 0.01, "waiting 1 m over the spot under the roof, the floor is still the ground (found %.2f)" % lifted)
	under_roof.global_position.y = FLOOR_Y + 1.3 + Arrival.BODY_HALF_M + Arrival.FEET_CLEAR_M
	await physics_frame
	check(absf(Arrival.floor_below(under_roof) - (FLOOR_Y + 1.3)) < 0.01, "standing on the roof, the roof is the floor")
	under_roof.queue_free()
	roof.queue_free()
	await physics_frame

	for stance_id in [StanceScript.LIE, StanceScript.STAND, StanceScript.CROUCH, StanceScript.SIT]:
		var label: String = str(StanceScript.NAMES[stance_id])
		var body: CharacterBody3D = _player(rn, stance_id, Vector3(2.0 * float(stance_id), spot_y + SPAWN_LIFT_M, 0.0))   # waiting at the rescue spot
		await physics_frame
		var to_y: float = Arrival.set_down_y(body.global_position.y, Arrival.floor_below(body))

		if not is_nan(to_y):
			body.global_position.y = to_y
			body.velocity = Vector3.ZERO

		var result: Array = await _fall(body)
		check(float(result[0]) > FLOOR_Y - 0.05 and float(result[1]) < FLOOR_Y + 0.15 and bool(result[2]), "rescued and %s: set down on the ground and stays on it, never under it (feet lowest %.2f, at the end %.2f, on the floor %s)" % [label, float(result[0]), float(result[1]), str(result[2])])
		body.queue_free()
		await physics_frame

	# 3. The feet already in the ground when the ground appears (the old set-down's place), lying: raised out and on the floor.
	var sunk: CharacterBody3D = _player(rn, StanceScript.LIE, Vector3(-4.0, FLOOR_Y + OLD_ARRIVAL_M, 0.0))
	await physics_frame
	var up_y: float = Arrival.set_down_y(sunk.global_position.y, Arrival.floor_below(sunk))

	if not is_nan(up_y):
		sunk.global_position.y = up_y
		sunk.velocity = Vector3.ZERO

	var sunk_result: Array = await _fall(sunk)
	check(float(sunk_result[0]) > FLOOR_Y - 0.05 and bool(sunk_result[2]), "lying with the feet 0.4 m in the ground: raised out, on the floor (feet lowest %.2f, on the floor %s)" % [float(sunk_result[0]), str(sunk_result[2])])
	sunk.queue_free()

	# The old set-down, for the record: lying, the body's middle 0.5 m over the ground and nothing more done.
	var old: CharacterBody3D = _player(rn, StanceScript.LIE, Vector3(-8.0, FLOOR_Y + OLD_ARRIVAL_M, 0.0))
	await physics_frame
	var old_result: Array = await _fall(old)
	print("info the old set-down (lying, middle 0.5 m over the ground): feet ended at %.2f, %s" % [float(old_result[1]), "FELL THROUGH the ground (QA #44)" if float(old_result[1]) < FLOOR_Y - 0.5 else "stayed on it"])
	old.queue_free()
	await physics_frame

	# 4. QA #47: the server's key budget holds back prefetch only; urgent keys are always queued.
	var host = load("res://scenes/terrain_server/terrain_server.gd").new()
	var now: int = Time.get_ticks_msec()
	host._key_budget[7] = [-3000.0, now]   # spent, 0.75 s of refill in debt: no key comes back while the test runs (refill time is never set ahead: a negative wait refills a negative amount)
	var keys: PackedInt32Array = PackedInt32Array()

	for n in 8:
		keys.append_array(PackedInt32Array([n, 0, 0, 0]))

	host._on_blocks_requested(7, keys, 3)
	check(host._queue.size() == 3 and host._prefetch.size() == 0, "budget spent: the 3 urgent keys are queued, the 5 prefetch keys are not (%d urgent, %d prefetch)" % [host._queue.size(), host._prefetch.size()])
	host._key_budget[7] = [float(host.KEY_BURST), Time.get_ticks_msec()]

	for n in host.MAX_QUEUE_PER_PEER:
		host._prefetch.append([8, Vector4i(n, 1, 0, 0)])

	var more: PackedInt32Array = PackedInt32Array([20, 0, 0, 0, 21, 0, 0, 0])
	host._on_blocks_requested(7, more, 1)
	check(host._queue.size() == 4 and host._prefetch.size() == host.MAX_QUEUE_PER_PEER, "the queue full: an urgent key still goes in, a prefetch key does not (%d urgent)" % host._queue.size())
	host._key_budget[7] = [-float(host.KEY_BURST) - 4000.0, Time.get_ticks_msec()]   # at the debt floor with 1 s of refill to spare
	host._on_blocks_requested(7, PackedInt32Array([30, 0, 0, 0]), 1)
	check(host._queue.size() == 4, "a peer KEY_BURST in debt (flooding) gets nothing, urgent or not (%d urgent)" % host._queue.size())
	host.free()

	print("test_respawn_arrival: %d failures" % failures)
	quit(1 if failures > 0 else 0)
