extends SceneTree

# AnimLod (src/client/anim_lod.gd), client loop search 1 Jan 2027 (/mnt/project-files/audit/perf/CLIENT_LOOPS_1JAN.md items 1 and 5):
#   - an animal's clip is stepped every frame within 15 m, every 2nd to 40 m, every 4th beyond, never frozen; every 8th behind the camera;
#     with no camera and no player, every frame (as before);
#   - a herd is staggered (due);
#   - a skeleton under skel_step runs its modifiers only on the steps, with the time owed, and release gives it back to every frame.
#   godot --headless --path . --script res://src/worldgen/tools/test_anim_lod.gd      Prints "Test done: N pass, N fail".

const AnimLod := preload("res://src/client/anim_lod.gd")

var passes: int = 0
var failures: int = 0


class Counter extends SkeletonModifier3D:
	var runs: int = 0
	var time: float = 0.0

	func _process_modification_with_delta(delta: float) -> void:
		runs += 1
		time += delta


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _initialize() -> void:
	var eye := Vector3.ZERO
	var fwd := Vector3(0.0, 0.0, -1.0)
	check(AnimLod.animal_every(Vector3.INF, fwd, Vector3(0.0, 0.0, -90.0)) == 1, "no camera and no player: every frame")
	check(AnimLod.animal_every(eye, fwd, Vector3(0.0, 0.0, -10.0)) == 1, "10 m ahead: every frame")
	check(AnimLod.animal_every(eye, fwd, Vector3(0.0, 0.0, 10.0)) == 1, "10 m behind: every frame (within 15 m)")
	check(AnimLod.animal_every(eye, fwd, Vector3(0.0, 0.0, -30.0)) == 2, "30 m ahead: every 2nd frame")
	check(AnimLod.animal_every(eye, fwd, Vector3(0.0, 0.0, -300.0)) == 4, "300 m ahead: every 4th frame, never frozen")
	check(AnimLod.animal_every(eye, fwd, Vector3(25.0, 0.0, -1.0)) == 2, "30 m to the side (in a wide view): every 2nd frame")
	check(AnimLod.animal_every(eye, fwd, Vector3(0.0, 0.0, 30.0)) == AnimLod.BEHIND_EVERY, "30 m behind: every 8th frame")
	check(AnimLod.animal_every(eye, Vector3.ZERO, Vector3(0.0, 0.0, 30.0)) == 2, "no look: by distance only")
	var steps: int = 0
	var keys_on_0: int = 0

	for f in 8:
		steps += 1 if AnimLod.due(f, 3, 4) else 0

	for key in 8:
		keys_on_0 += 1 if AnimLod.due(0, key, 4) else 0

	check(steps == 2, "every 4th: 2 steps in 8 frames (%d)" % steps)
	check(keys_on_0 == 2, "a herd of 8 is staggered: 2 step on one frame (%d)" % keys_on_0)
	check(AnimLod.due(5, 1, 1), "every frame is always due")

	# A skeleton with one modifier: idle runs it every frame; under skel_step only on the steps, with the time owed.
	var body: Node3D = Node3D.new()
	var sk: Skeleton3D = Skeleton3D.new()
	sk.add_bone("Hips")
	body.add_child(sk)
	var count: Counter = Counter.new()
	sk.add_child(count)
	get_root().add_child(body)
	await process_frame
	await process_frame
	var idle_runs: int = count.runs
	await process_frame
	await process_frame
	check(count.runs - idle_runs >= 2, "idle: the modifier runs every frame (%d in 2)" % (count.runs - idle_runs))
	AnimLod.skel_step(body, 0.0)
	check(sk.modifier_callback_mode_process == Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL, "skel_step puts the skeleton on manual steps")
	await process_frame
	count.runs = 0
	count.time = 0.0

	for _k in 4:
		await process_frame

	check(count.runs == 0, "manual: no step, no run (%d)" % count.runs)
	sk.set_bone_pose_position(0, Vector3.ONE)   # a bone set another way (a clip seek, a swap) on a frame with no step
	await process_frame
	check(count.runs == 1, "manual: a bone set another way still runs the modifiers that frame (%d)" % count.runs)
	count.runs = 0
	count.time = 0.0
	AnimLod.skel_step(body, 0.1)
	await process_frame
	check(count.runs == 1 and absf(count.time - 0.1) < 0.0001, "a step runs it once with the time owed (%d runs, %.3f s)" % [count.runs, count.time])
	AnimLod.release(body, null)
	check(sk.modifier_callback_mode_process == Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE and not body.has_meta("lod_skel"), "release gives it back to every frame")
	count.runs = 0

	for _k in 3:
		await process_frame

	check(count.runs >= 2, "released: it runs every frame again (%d in 3)" % count.runs)
	body.queue_free()
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
