extends SceneTree

# Lane A 702c4c02 (27 Dec 2026): a picture client crashed in the voxel module ("Assertion failed: src_block != nullptr" at
# VoxelData::update_lods) while a levelling crew worked near the camera. An edit puts its blocks in a list; the next terrain update takes them
# first and asserts that each is still loaded. A lod_count change removes every block but keeps the list (src/client/ground_edit_apply.gd).
# This test makes that order on a real terrain. With 1 level (STAGE_LODS), the ground loads and a dig goes in. In the same frame, lod_count
# goes back to 7 (as terrain_client _set_stage_view does). GroundEditApply.before_reset runs first. The next frames must run with no crash,
# and the terrain must load again. Without before_reset, the engine stops on the assert, with no PASS line and a crash code.
#   godot --headless --path . --script res://src/worldgen/tools/test_voxel_reset_edit.gd

const Apply := preload("res://src/client/ground_edit_apply.gd")
const AT := Vector3(8.0, 0.0, 8.0)   # on the flat ground (height 0)
const LOAD_FRAMES := 1200

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += 0 if ok else 1


func _initialize() -> void:
	var terrain: VoxelLodTerrain = VoxelLodTerrain.new()
	var flat: VoxelGeneratorFlat = VoxelGeneratorFlat.new()
	flat.height = 0.0
	terrain.generator = flat
	terrain.mesher = VoxelMesherTransvoxel.new()
	terrain.lod_count = 1
	terrain.view_distance = 128
	var viewer: VoxelViewer = VoxelViewer.new()
	viewer.view_distance = 128
	root.add_child(terrain)
	root.add_child(viewer)
	viewer.global_position = AT + Vector3(0.0, 2.0, 0.0)
	var tool: VoxelTool = terrain.get_voxel_tool()
	var box: AABB = AABB(AT - Vector3.ONE * 4.0, Vector3.ONE * 8.0)
	var frames: int = 0

	while not tool.is_area_editable(box) and frames < LOAD_FRAMES:
		await process_frame
		frames += 1

	check(tool.is_area_editable(box), "the ground round the dig loads with 1 level (%d frames)" % frames)

	if failures == 0:
		await process_frame   # process_frame comes before the nodes' process: the dig and the change below come before this frame's terrain update
		check(Apply.apply(tool, AT, 3.0, false) == Apply.WHOLE, "the dig goes in whole")
		tool.channel = VoxelBuffer.CHANNEL_SDF
		check(tool.get_voxel_f(Vector3i(8, -1, 8)) > 0.0, "the ground under the dig is open")
		Apply.wrote()
		Apply.before_reset(terrain)
		terrain.lod_count = 7   # back to all levels in the same frame (the Lane A crash order)

		for i in 30:
			await process_frame

		print("30 frames after the change with no crash")
		frames = 0

		while not tool.is_area_editable(box) and frames < LOAD_FRAMES:
			await process_frame
			frames += 1

		check(tool.is_area_editable(box), "the ground loads again with 7 levels (%d frames)" % frames)

	print("test_voxel_reset_edit: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
