extends SceneTree

# The join catch-up list (server_block_store.edits_since) reads each tile's own list of edit numbers, not the whole log back from the end
# (lane2/perf/GROUND_OPS_LOG_PLAN.md step 0). Checks: the same answer as the old whole-log walk for random digs and fills on small tiles, with
# a world seam; new edits after the first call are filed; a reset log and a log cut back are filed again.
#   godot --headless --path . --script res://src/worldgen/tools/test_edits_since_index.gd

const BlockStore := preload("res://src/stream/server_block_store.gd")
const GroundOps := preload("res://src/stream/ground_ops.gd")
const DIR := "user://test_edits_since_index"


class SeamWorld:
	extends RefCounted
	var tile_size_m: float = 100.0
	var world_min_m: float = -1000.0
	var period_m: float = 2000.0

	func wrap_x(x: float) -> float:
		return world_min_m + fposmod(x - world_min_m, period_m)

	func tile_of(x: float, z: float) -> Vector2i:
		return Vector2i(int(floor(wrap_x(x) / tile_size_m)), int(floor(wrap_x(z) / tile_size_m)))


var failures: int = 0
var rng := RandomNumberGenerator.new()


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


# The old answer: every edit of the log from the end back, kept when one of its blocks is on the tile.
func old_newest(store, tile: Vector2i, keep: int) -> PackedFloat32Array:
	var saved: Array = store.ops.spheres()
	var centres: PackedVector3Array = saved[0]
	var radii: PackedFloat32Array = saved[1]
	var newest: Array = []

	for n in range(centres.size() - 1, -1, -1):
		for block in GroundOps.blocks_of(centres[n], radii[n]):
			if store.generator.tile_of(float(block.x * BlockStore.BLOCK_SIZE), float(block.z * BlockStore.BLOCK_SIZE)) == tile:
				newest.append([centres[n], radii[n]])
				break

		if newest.size() >= keep:
			break

	newest.reverse()
	var out: PackedFloat32Array = PackedFloat32Array()

	for edit in newest:
		out.append_array(PackedFloat32Array([edit[0].x, edit[0].y, edit[0].z, edit[1]]))

	return out


func edit_some(store, n: int) -> void:
	for _k in n:
		var seam: bool = rng.randf() < 0.2   # near the world's edge: its blocks wrap onto the far tiles
		var x: float = (999.0 + rng.randf_range(-6.0, 6.0)) if seam else rng.randf_range(-1000.0, 1000.0)
		var z: float = rng.randf_range(-1000.0, 1000.0) if rng.randf() < 0.5 else float(rng.randi_range(-9, 9)) * 100.0 + rng.randf_range(-3.0, 3.0)   # half on a tile border
		var centre: Vector3 = Vector3(x, rng.randf_range(-4.0, 4.0), z)

		if rng.randf() < 0.7:
			store.dig_sphere(centre, rng.randf_range(0.5, 3.0))
		else:
			store.fill_sphere(centre, rng.randf_range(0.5, 3.0), 1)


func same_answers(store, what: String) -> void:
	var differ: int = 0
	var asked: int = 0

	for tx in range(-10, 10):
		for tz in range(-10, 10):
			var tile: Vector2i = Vector2i(tx, tz)
			var now: int = store.revision_of(tile)

			for since in [now - 1, now - 3, now - 40, 1]:
				if since < 1 or now - since > BlockStore.CATCH_UP_MAX:
					continue

				var got: Dictionary = store.edits_since(tile, since)
				var want: PackedFloat32Array = old_newest(store, tile, now - since + BlockStore.CATCH_UP_SPARE)
				var want_whole: bool = (want.size() >> 2) < now - since
				asked += 1

				if bool(got["whole"]) != want_whole or (not want_whole and got["spheres"] != want):
					differ += 1

	check(differ == 0 and asked > 100, "%s: every answer the same as the whole-log walk (%d of %d differ)" % [what, differ, asked])


func _init() -> void:
	rng.seed = 7
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var store = BlockStore.new()
	store.generator = SeamWorld.new()
	store.settle_enabled = false
	store._store_dir = DIR
	store.ops.open(ProjectSettings.globalize_path(DIR) + "/digs.dat")
	store._load_revisions(DIR + "/revisions.json")
	edit_some(store, 1500)
	same_answers(store, "1500 edits")
	check(store._tile_edits_upto == store.ops.count, "every edit filed (%d of %d)" % [store._tile_edits_upto, store.ops.count])
	edit_some(store, 300)
	same_answers(store, "300 more after the first call")
	check(store.reset_edits() == "" and store._tile_edits.is_empty(), "a reset forgets the filed edits")
	edit_some(store, 200)
	same_answers(store, "200 edits after a reset")
	store._tile_edits = {}
	store._tile_edits_upto = store.ops.count + 50   # as if the log were cut back below what was filed
	same_answers(store, "a log shorter than filed")

	print("test_edits_since_index: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
