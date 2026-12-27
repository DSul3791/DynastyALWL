extends RefCounted

# A dig or fill the server made, put into this client's loaded ground (terrain_client _on_dug / _on_filled).
#
# Dave's play test, 3 Dec 2026: Dave levelled and tilled a garden; his friend, standing further off, saw a deep pit beside it where the server
# had level ground, until he left and joined again. Voxel Tools edits only ground whose whole box is loaded at full detail (is_area_editable).
# An edit whose box was only partly loaded (the edge of the finest ground round a player standing tens of metres off) was skipped whole: the
# blocks that were loaded kept the ground from before the edit for as long as they stayed loaded, and only a rejoin fetched them again.
# Now the loaded part takes the edit voxel by voxel, by the server's own rule (ground_ops.gd apply_op: a dig opens the sphere, a fill closes
# it, within 2 m of its surface), so it holds what the server's blocks hold; the part not loaded comes from the server with the edit in it.
#
# `tool` is the terrain's VoxelTool (or anything with is_area_editable, get_voxel_f, set_voxel_f, do_sphere, channel and mode: the test's).
# Returns WHOLE (one native sphere edit), PART (the loaded blocks only, voxel by voxel) or NONE (nothing of it loaded).

const BLOCK := 16          # Voxel Tools data blocks, as the stream's (terrain_layout.gd BLOCK_SIZE)
const BAND_M := 2.0        # ground_ops.gd apply_op: voxels this far outside the sphere are left as they are
const WHOLE := 2
const PART := 1
const NONE := 0

# Lane A 702c4c02 (7-day town run, 27 Dec 2026): a picture client crashed in the voxel module. The message was "Assertion failed:
# src_block != nullptr" at VoxelData::update_lods. A levelling crew worked near the camera at that time.
# The cause: an edit puts its blocks in a list. The terrain's next update takes them from the list first and copies the edit into the
# coarser levels. It asserts that each block in the list is still loaded. A change of terrain.lod_count or terrain.stream removes every
# block (VoxelLodTerrain reset_maps), but the list stays. When an edit came in the same frame or the frame before, the next update can
# crash. A change back to all levels (from STAGE_LODS) can do this. So before such a change, the list is applied first (before_reset).
static var _write_frame: int = -100


# Call after each write into the terrain (a dig, a fill, a redraw).
static func wrote() -> void:
	_write_frame = Engine.get_process_frames()


# Call before terrain.lod_count or terrain.stream changes. When a write came in the last 2 frames, one terrain update runs now, on this
# thread. Its first step applies the list. With no write, it does nothing.
static func before_reset(terrain) -> void:
	if terrain == null or not terrain.is_inside_tree() or Engine.get_process_frames() - _write_frame > 2 or not terrain.has_method("is_threaded_update_enabled"):
		return

	var threaded: bool = terrain.is_threaded_update_enabled()
	terrain.set_threaded_update_enabled(false)   # with a thread: waits for its update to end
	terrain.notification(Node.NOTIFICATION_PROCESS)   # VoxelLodTerrain.process: with no thread, one update runs here
	terrain.set_threaded_update_enabled(threaded)


static func apply(tool, center: Vector3, radius: float, fill: bool) -> int:
	tool.channel = VoxelBuffer.CHANNEL_SDF

	if tool.is_area_editable(AABB(center - Vector3.ONE * radius, Vector3.ONE * (2.0 * radius))):
		tool.mode = VoxelTool.MODE_ADD if fill else VoxelTool.MODE_REMOVE
		tool.do_sphere(center, radius)
		return WHOLE

	var reach: float = radius + BAND_M
	var lo: Vector3i = Vector3i((center - Vector3.ONE * reach).floor())
	var hi: Vector3i = Vector3i((center + Vector3.ONE * reach).ceil())
	var done: bool = false

	for bz in range(floori(lo.z / float(BLOCK)), floori(hi.z / float(BLOCK)) + 1):
		for by in range(floori(lo.y / float(BLOCK)), floori(hi.y / float(BLOCK)) + 1):
			for bx in range(floori(lo.x / float(BLOCK)), floori(hi.x / float(BLOCK)) + 1):
				var corner: Vector3i = Vector3i(bx, by, bz) * BLOCK

				if not tool.is_area_editable(AABB(Vector3(corner), Vector3.ONE * float(BLOCK - 1))):
					continue

				done = true
				var a: Vector3i = Vector3i(maxi(lo.x, corner.x), maxi(lo.y, corner.y), maxi(lo.z, corner.z))
				var b: Vector3i = Vector3i(mini(hi.x, corner.x + BLOCK - 1), mini(hi.y, corner.y + BLOCK - 1), mini(hi.z, corner.z + BLOCK - 1))

				for z in range(a.z, b.z + 1):
					for y in range(a.y, b.y + 1):
						for x in range(a.x, b.x + 1):
							var at: Vector3i = Vector3i(x, y, z)
							var d: float = Vector3(at).distance_to(center) - radius

							if d > BAND_M:
								continue

							var sdf: float = tool.get_voxel_f(at)

							if fill and d < sdf:
								tool.set_voxel_f(at, d)
							elif not fill and -d > sdf:
								tool.set_voxel_f(at, -d)

	return PART if done else NONE


# A dig or fill that came while none of its ground was loaded here (NONE) still needs the drawn ground redone once that ground loads: the 3 Dec
# 2026 two-robot run (#2199) found a player who walked back after a friend dug saw and stood on the ground from before the dig for good, though the
# block's data from the server held the hole (the server puts edits in its finest blocks only; the coarser shape stayed, and the finest was not
# drawn again). Writing the loaded voxels round the edit back unchanged makes Voxel Tools redraw them and rebuild the coarser levels from them, as
# its own edits do. `pending` holds [centre, radius] of such edits, oldest first; at most PENDING_MOST are kept (the oldest dropped).
const PENDING_MOST := 4096


static func note_skipped(pending: Array, center: Vector3, radius: float) -> void:
	pending.append([center, radius])

	if pending.size() > PENDING_MOST:
		pending.remove_at(0)


# The edits in `pending` whose whole reach is loaded now are redrawn and taken off; one still not loaded goes to the back of the list, so the next
# call looks at others first. Stops once `budget_usec` is spent (after at least one look), leaving the rest for later calls: a join can find
# thousands waiting. Returns how many were redrawn.
static func redraw_loaded(tool, pending: Array, budget_usec: int = 2000) -> int:
	var started: int = Time.get_ticks_usec()
	var done: int = 0
	var looks: int = pending.size()

	while looks > 0 and not pending.is_empty():
		looks -= 1
		var edit: Array = pending.pop_front()
		var center: Vector3 = edit[0]
		var reach: float = float(edit[1]) + BAND_M

		if not tool.is_area_editable(AABB(center - Vector3.ONE * reach, Vector3.ONE * (2.0 * reach))):
			pending.append(edit)
		else:
			redraw(tool, center, reach)
			done += 1

		if Time.get_ticks_usec() - started >= budget_usec:
			break

	return done


# Writes each voxel within `reach` of `center` back unchanged. Returns how many.
static func redraw(tool, center: Vector3, reach: float) -> int:
	tool.channel = VoxelBuffer.CHANNEL_SDF
	var lo: Vector3i = Vector3i((center - Vector3.ONE * reach).floor())
	var hi: Vector3i = Vector3i((center + Vector3.ONE * reach).ceil())
	var written: int = 0

	for z in range(lo.z, hi.z + 1):
		for y in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var at: Vector3i = Vector3i(x, y, z)

				if Vector3(at).distance_to(center) <= reach:
					tool.set_voxel_f(at, tool.get_voxel_f(at))
					written += 1

	return written
