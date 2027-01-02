extends RefCounted

# The server's terrain blocks (plan step 16).
#
# A block is looked up in three places, in order:
#   1. the edits store: blocks players have changed (permanent, never wiped)
#   2. the generated-block cache: blocks made before, so nothing is made twice
#      (can be deleted at any time, for example after a generator change)
#   3. the runtime terrain generator, whose result goes into the cache
#
# Blocks are 16 voxels on a side (Voxel Tools' data block size) at any LOD.
# Both stores are Voxel Tools SQLite files in the server's store folder.
#
# Before a block is sent, ore buried deeper than `hide_ore_depth_m` below
# any surface (ground or cave) is removed from the copy that goes out, so a
# modified client cannot see through rock (design Section 4.9). The stores
# keep the full block.
#
# Every tile has a revision that rises when one of its blocks is edited, so
# clients know when their cached copy is stale. Revisions are kept in
# `revisions.json` in the store folder.
#
# Thread safe: block_bytes may run on many worker threads at once.

const Layout := preload("res://src/worldgen/runtime/terrain_layout.gd")
const GroundOps := preload("res://src/stream/ground_ops.gd")
const GroundSettle := preload("res://src/stream/ground_settle.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const AirTableScript := preload("res://src/stream/air_table.gd")   # _write_file and restore_missing: whole-file saves (a hard stop never tears one)

const BLOCK_SIZE := 16

var generator
var hide_ore_depth_m: float = 2.0
var _revisions_dirty: bool = false
var tile_revisions: Dictionary = {}     # "x,z" -> revision (missing = 1)
var tiles_stamp: String = ""            # fingerprint of the tile files the ground is made from
var _tile_dates: String = ""            # tile file names, sizes and dates last seen
var _dates_changed_msec: int = -1       # when they last changed (a bake is writing)
var blocks_generated: int = 0
var _made_rows: Dictionary = {}   # "level row" -> blocks made here (not served from a pack or cache), row counted from the block holding the ground
var cache_hits: int = 0
var air_hits: int = 0                   # all-air blocks filled from the pack's air table (air_table.gd): not made, not saved
var air = AirTableScript.new()
var edit_hits: int = 0
var bad_blocks: int = 0                 # built blocks that failed the sanity check (not saved)

var _store_dir: String = ""
var _generation: int = 0
var _settle_round: int = 0        # settled_round.txt: a town reset drops only the settled copies and starts their files under a new name (settled_g<gen>_r<round>)
var _cache: VoxelStreamSQLite
var _edits: VoxelStreamSQLite
var _mutex: Mutex = Mutex.new()
var _timing_on: bool = OS.has_environment("BLOCKTIME")
var _timing: Dictionary = {}            # piece -> [calls, microseconds]; printed at exit when BLOCKTIME is set
var _edit_mutex: Mutex = Mutex.new()
var _cache_db_mutex: Mutex = Mutex.new()   # every read, write and flush of the generated-ground cache file, one at a time (_cache_load)
var settle_enabled: bool = true         # data/network.json "settled_ground": 0 turns settled copies off (every load replays the whole log)
var _settle = GroundSettle.new()       # settled copies of busy blocks (ground_settle.gd); the edit log stays the truth. Swapped by clear_generated under _mutex: read it as `settle` (a fresh reference each time)
var settle:
	get:
		return _settle_now()
var ops = GroundOps.new()               # the ground edit log (digs.dat, DIGS2): digs and fills replayed over every block
var _tile_edits: Dictionary = {}        # tile -> Array of the log's edit numbers that reach it, oldest first (edits_since; not saved)
var _tile_edits_upto: int = 0           # how many edits of the log _tile_edits has filed


# Returns "" or an error.
func setup(terrain_generator, store_dir: String) -> String:
	generator = terrain_generator
	_store_dir = store_dir
	var error: int = DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(store_dir))

	if error != OK and not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(store_dir)):
		return "cannot create %s" % store_dir

	# Generated blocks from an older terrain version, or from other tile files
	# (a re-bake), are thrown away.
	var version_path: String = store_dir + "/terrain_version.txt"
	var version: String = FileAccess.get_file_as_string(version_path).strip_edges() if FileAccess.file_exists(version_path) else ""
	tiles_stamp = Layout.tiles_stamp(generator.tiles_dir)
	var wanted: String = "%d %s" % [Layout.TERRAIN_VERSION, tiles_stamp]
	_generation = int(FileAccess.get_file_as_string(store_dir + "/generated_generation.txt").strip_edges()) if FileAccess.file_exists(store_dir + "/generated_generation.txt") else 0

	if version != wanted:
		# A new generation: every older generated file is deleted below.
		_generation += 1
		_write(store_dir + "/generated_generation.txt", str(_generation))
		_write(version_path, wanted)
		print("server: terrain or tile files changed, old generated ground thrown away")

	_purge_old_generated()
	var tile_m = generator.get("tile_size_m")   # test generators may have none: then no table is read (every block is made)
	air.open(store_dir if tile_m != null else "", wanted, float(tile_m) if tile_m != null else 15360.0, BLOCK_SIZE)
	_cache = _open_generated()
	_edits = VoxelStreamSQLite.new()
	_edits.database_path = ProjectSettings.globalize_path(store_dir + "/edits.sqlite")
	_warm(_cache)
	_warm(_edits)
	var ops_error: String = ops.open(ProjectSettings.globalize_path(store_dir) + "/digs.dat", ItemsScript.header_digs(store_dir))   # digs after the last whole save are dropped with their pack changes

	if ops_error != "":
		return ops_error

	print("server: %d ground edits loaded from digs.dat" % ops.count)
	var saved_spheres: Array = ops.spheres()
	_file_tile_edits(saved_spheres[0], saved_spheres[1])   # the join catch-up's tile lists, before anyone joins (edits_since)

	if not ops.dropped.is_empty():
		_drop_settled()   # copies made with the cut edits in them: a later log that grows past their number again must not take them

	_load_settle_round()
	_purge_old_settled()
	var settle_error: String = _open_settle()

	if settle_error != "":
		return settle_error

	_load_revisions(store_dir + "/revisions.json")
	_bump_dropped()
	return ""


# Edits dropped at the start (ops.open cut the log back to the last whole save: a hard stop after it): a client's saved copy of their tiles
# may hold them, so those tiles' revisions jump past CATCH_UP_MAX and the copy is dropped whole at the next join (as after a ground reset).
func _bump_dropped() -> void:
	var bumped: Dictionary = {}

	for edit in ops.dropped:
		for block in GroundOps.blocks_of(edit[0], edit[1]):
			var tile: Vector2i = generator.tile_of(float(block.x * BLOCK_SIZE), float(block.z * BLOCK_SIZE))
			bumped["%d,%d" % [tile.x, tile.y]] = true

	for key in bumped:
		tile_revisions[key] = int(tile_revisions.get(key, 1)) + CATCH_UP_MAX + 1

	if not bumped.is_empty():
		_revisions_dirty = true

	if _revisions_dirty:
		save_revisions()   # the counts as this start left them (with "_ops" = the log's count now)


# revisions.json: every tile's revision, and how many edits of the log they count (OPS_KEY).
func _load_revisions(path: String) -> void:
	ItemsScript.restore_missing(path)

	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))

		if typeof(parsed) == TYPE_DICTIONARY:
			for key in parsed:
				if str(key) != OPS_KEY:
					tile_revisions[str(key)] = int(parsed[key])

			# A hard stop up to a second after the last write: the log has edits the revisions do not count yet. Their tiles rise again as
			# edit_sphere raised them, so a client that joined in that second never sees the same revision over different ground. A file
			# from before this (no count) is taken as it is.
			if parsed.has(OPS_KEY):
				_count_unsaved_edits(int(parsed[OPS_KEY]))


# Round 7 (physical world audit, 23 Nov 2026: a hard stop in the middle of digging loses nothing, and two players see the same ground). Since the
# #1822 follow-up a hard stop drops the edits after the last whole world save (saved within seconds of an edit) with the pack changes they made.
const OPS_KEY := "_ops"   # in revisions.json: how many edits of the log the revisions counted when written


func _count_unsaved_edits(counted: int) -> void:
	if counted >= ops.count:
		return   # a clean stop: the revisions count every edit (or the log was cut back below them)

	var list: Array = ops.edits()

	for n in range(clampi(counted, 0, list.size()), list.size()):
		var tiles: Dictionary = {}

		for block in GroundOps.blocks_of(list[n][1], float(list[n][2])):
			tiles[generator.tile_of(float(block.x * BLOCK_SIZE), float(block.z * BLOCK_SIZE))] = true

		for tile in tiles:
			var key: String = "%d,%d" % [tile.x, tile.y]
			tile_revisions[key] = int(tile_revisions.get(key, 1)) + 1

	if counted < list.size():
		_revisions_dirty = true
		print("server: %d ground edits after the last revisions write counted again" % (list.size() - counted))


# Called every few seconds: true once the tile files have changed (a bake
# finished) and then stayed still for TILES_SETTLE_MSEC. The generated ground
# is then thrown away (edits kept) and tiles_stamp is the new fingerprint.
const TILES_SETTLE_MSEC := 15000
const BAKE_LOCK_STALE_SEC := 1800   # a bake lock this old is left over from a bake that died


func check_tiles(now_msec: int) -> bool:
	# Owner (2026-10-19): while a bake runs, wait; reload once when all its tiles are written.
	if baking():
		_dates_changed_msec = -1
		return false

	var parts: PackedStringArray = PackedStringArray()

	for file in DirAccess.get_files_at(generator.tiles_dir):
		if file.ends_with(".tile"):
			var path: String = generator.tiles_dir + "/" + file
			parts.append("%s:%d" % [file, FileAccess.get_modified_time(path)])

	var dates: String = ",".join(parts)

	if _tile_dates == "":
		_tile_dates = dates
		return false

	if dates != _tile_dates:
		_tile_dates = dates
		_dates_changed_msec = now_msec
		return false

	if _dates_changed_msec < 0 or now_msec - _dates_changed_msec < TILES_SETTLE_MSEC:
		return false

	_dates_changed_msec = -1
	var stamp: String = Layout.tiles_stamp(generator.tiles_dir)

	if stamp == tiles_stamp:
		return false

	tiles_stamp = stamp
	air.set_stamp("%d %s" % [Layout.TERRAIN_VERSION, tiles_stamp])
	clear_generated()
	_write(_store_dir + "/terrain_version.txt", "%d %s" % [Layout.TERRAIN_VERSION, tiles_stamp])
	return true


# A bake is writing the tile files (bake_tiles.gd keeps a lock file there, touched after
# every tile; one older than BAKE_LOCK_STALE_SEC is left over from a bake that died).
func baking() -> bool:
	var lock: String = generator.tiles_dir + "/baking.lock"

	if not FileAccess.file_exists(lock):
		return false

	return int(Time.get_unix_time_from_system()) - FileAccess.get_modified_time(lock) < BAKE_LOCK_STALE_SEC


func _write(path: String, text: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)

	if file != null:
		file.store_string(text)
		file.close()


# The settled copies are a cache made from the edit log (ground_settle.gd): after the log was cut back they may hold edits it no longer has,
# so they are all thrown away and remade from the log as blocks get busy again.
func _drop_settled() -> void:
	var folder: String = ProjectSettings.globalize_path(_store_dir)

	for file in DirAccess.get_files_at(folder):
		if file.begins_with("settled_g"):
			DirAccess.remove_absolute(folder + "/" + file)


func _load_settle_round() -> void:
	_settle_round = int(FileAccess.get_file_as_string(_store_dir + "/settled_round.txt").strip_edges()) if FileAccess.file_exists(_store_dir + "/settled_round.txt") else 0


func _settled_name() -> String:
	return "settled_g%d" % _generation if _settle_round == 0 else "settled_g%d_r%d" % [_generation, _settle_round]


func _settled_stem() -> String:
	return ProjectSettings.globalize_path(_store_dir) + "/" + _settled_name()


# The settled copies of earlier generations (a bake, a cleared cache) or earlier rounds (a town reset) are deleted: they were made from other
# ground or another edit numbering.
func _purge_old_settled() -> void:
	var folder: String = ProjectSettings.globalize_path(_store_dir)

	for file in DirAccess.get_files_at(folder):
		if file.begins_with("settled_g") and not file.begins_with(_settled_name() + "."):
			DirAccess.remove_absolute(folder + "/" + file)


# A town reset renumbers the edit log: the settled copies (made over the old numbering) are dropped and new ones start under a new file
# name; the generated-ground cache holds no edits and stays (the live server's is about 9 GB). The round is written first, so a restart
# never opens the old copies again even if Windows could not delete them yet (a worker may still hold one open: purged at the next start).
# The old settle object is closed (it waits for a worker's settle in progress), so no copy over the old numbering lands after this.
func drop_settled_copies() -> void:
	var file: FileAccess = FileAccess.open(_store_dir + "/settled_round.txt", FileAccess.WRITE)

	if file == null:
		clear_generated()   # the round cannot be kept: a new generation renames the copies instead (slower: the ground is generated again)
		return

	_settle_round += 1
	file.store_string(str(_settle_round))
	file.close()
	var old = _settle_now()

	if old != null:
		old.close()

	_purge_old_settled()
	var fresh = GroundSettle.new()
	_open_settle(fresh)
	set_settle(fresh)


func _open_settle(target = null) -> String:
	var fresh = target if target != null else _settle
	fresh.ops = ops
	fresh.base_loader = _load_base_lod0
	fresh.guard = _settled_ok
	ops.settled_upto = fresh.upto_of
	return fresh.open(_settled_stem())


# Same shape as the generated-ground cache: workers read the settled copies through one reference taken under _mutex, the main thread publishes a new one
# under the same mutex, and a worker that holds the old one finishes with it (refcounted).
func _settle_now():
	_mutex.lock()
	var current = _settle
	_mutex.unlock()
	return current


func set_settle(fresh) -> void:
	_mutex.lock()
	_settle = fresh
	_mutex.unlock()


func _load_base_lod0(buffer: VoxelBuffer, block: Vector3i) -> void:
	_load_base(buffer, block, 0)


func _settled_ok(buffer: VoxelBuffer, block: Vector3i) -> bool:
	return not looks_zeroed(buffer) and _is_sane(buffer, block, 0)


func _generated_name() -> String:
	return "generated.sqlite" if _generation == 0 else "generated_g%d.sqlite" % _generation


func _open_generated() -> VoxelStreamSQLite:
	var stream: VoxelStreamSQLite = VoxelStreamSQLite.new()
	stream.database_path = ProjectSettings.globalize_path(_store_dir + "/" + _generated_name())
	return stream


# 25 Oct (Dave's server window: "another row available" at Connection::load_version during a join, then the workers made blocks again instead of reading
# them): the first read of a new sqlite file made the voxel module open its connections from several worker threads at once, and they raced on the
# file's version row. One read here, on the main thread before any worker runs, opens the file and its first connection alone.
func _warm(stream: VoxelStreamSQLite) -> void:
	var scratch: VoxelBuffer = Layout.make_buffer(BLOCK_SIZE)
	_cache_load(stream, scratch, Vector3i(0, 0, 0), 0, true)   # waits: this read must open the file


# Deletes generated ground files of other generations (best effort).
func _purge_old_generated() -> void:
	var folder: String = ProjectSettings.globalize_path(_store_dir)

	for file in DirAccess.get_files_at(folder):
		if file.begins_with("generated") and file.contains(".sqlite") and not file.begins_with(_generated_name()):
			DirAccess.remove_absolute(folder + "/" + file)


# Throws the generated ground away at once (edits are kept): later blocks are
# made again into a fresh file; the old file is deleted at the next start.
func clear_generated() -> void:
	_generation += 1
	var file: FileAccess = FileAccess.open(_store_dir + "/generated_generation.txt", FileAccess.WRITE)

	if file != null:
		file.store_string(str(_generation))
		file.close()

	set_cache(_open_generated())
	_warm(_cache_now())
	# The settled copies were made over the ground just thrown away: new files for the new generation, the old ones deleted.
	_settle_now().close()
	_purge_old_settled()
	var fresh = GroundSettle.new()
	_open_settle(fresh)
	set_settle(fresh)


# The generated-ground cache is swapped on the main thread (clear_generated) while workers read it: workers take their own reference under _mutex, so a worker that
# started with the old stream finishes with it (refcounted) and never uses a freed one.
func _cache_now() -> VoxelStreamSQLite:
	_mutex.lock()
	var stream: VoxelStreamSQLite = _cache
	_mutex.unlock()
	return stream


func set_cache(stream: VoxelStreamSQLite) -> void:
	_mutex.lock()
	_cache = stream
	_mutex.unlock()


func revision_of(tile: Vector2i) -> int:
	_edit_mutex.lock()
	var revision: int = int(tile_revisions.get("%d,%d" % [tile.x, tile.y], 1))
	_edit_mutex.unlock()
	return revision


# The ground edits a client's saved copy of `tile` at revision `since` lacks (Dave 18 Nov 2026: after any edit, every join threw the whole
# 15 km tile out of the client's saved ground and fetched it all again). A tile's revision rose by one for every logged edit whose blocks
# lie on it (edit_sphere), so revisions since+1 .. now are the tile's newest (now - since) edits in the log. Returns {"revision": now,
# "spheres": PackedFloat32Array of x, y, z, radius per edit, oldest first, "whole": true when the log cannot say (since is newer than
# now, or older than the log's edits on the tile, as after a ground reset; or more than CATCH_UP_MAX edits): the client then drops the tile.
const CATCH_UP_MAX := 5000        # more edits than this since a client's copy: it is dropped whole (the list and the client's marking grow with it)
const CATCH_UP_SPARE := 64     # edits sent beyond the count: revisions.json is written at most once a second, so after a server crash the
                               # revision can lag the log by a second of edits; marking a few edits twice costs a few blocks fetched again


# Admin "Reset all terrain edits": the log is emptied, and every tile's revision jumps past CATCH_UP_MAX so a client's saved copy from
# before the reset is dropped whole at its next join (edits_since cannot list edits the log no longer holds). Returns "" or an error.
func reset_edits() -> String:
	var error: String = ops.reset()
	_tile_edits = {}   # the log starts again at edit 0 (ops.reset empties it even when its file write fails)
	_tile_edits_upto = 0

	if error != "":
		return error

	_edit_mutex.lock()

	for key in tile_revisions:
		tile_revisions[key] = int(tile_revisions[key]) + CATCH_UP_MAX + 1

	_revisions_dirty = true
	_edit_mutex.unlock()
	save_revisions()
	return ""


# A town reset (design/TOWN_RESET_PLAN.md 4.3): the log numbers of this town's edits that would go (GroundOps.plan_removal).
func town_edit_plan(maker: int, keep: Callable) -> PackedInt32Array:
	return ops.plan_removal(maker, keep)


# Takes the planned edits out of the log (plan 4.5 steps 3-5). Each tile a removed edit touches jumps past CATCH_UP_MAX first, written
# before the swap (a stop after the swap still has them bumped, so a client's saved copy is dropped whole at its next join). The settled
# copies are dropped before and after the swap (their edit numbers go wrong; a settle worker may copy over the old numbering between);
# the generated-ground cache stays. Returns "" or an error (the log is left whole when ops.count has not changed).
func remove_town_edits(indices: PackedInt32Array, tag: String) -> String:
	if indices.is_empty():
		return ""

	var spheres: Array = ops.spheres()
	var bumped: Dictionary = {}

	for n in indices:
		for block in GroundOps.blocks_of(spheres[0][n], spheres[1][n]):
			var tile: Vector2i = generator.tile_of(float(block.x * BLOCK_SIZE), float(block.z * BLOCK_SIZE))
			bumped["%d,%d" % [tile.x, tile.y]] = true

	_edit_mutex.lock()

	for key in bumped:
		tile_revisions[key] = int(tile_revisions.get(key, 1)) + CATCH_UP_MAX + 1   # once a tile

	_revisions_dirty = true
	_edit_mutex.unlock()
	save_revisions()
	drop_settled_copies()
	_edit_mutex.lock()
	var before: int = ops.count
	var error: String = ops.remove(indices, tag)
	var swapped: bool = ops.count != before
	_edit_mutex.unlock()

	if not swapped:
		return error

	_tile_edits = {}   # the log numbering changed: edits_since files it again
	_tile_edits_upto = 0
	drop_settled_copies()
	_revisions_dirty = true
	save_revisions()   # "_ops" = the new count
	return error


func edits_since(tile: Vector2i, since: int) -> Dictionary:
	var now: int = revision_of(tile)
	var out: Dictionary = {"revision": now, "spheres": PackedFloat32Array(), "whole": false}
	var wanted: int = now - since

	if wanted == 0:
		return out

	if wanted < 0 or wanted > CATCH_UP_MAX or since < 1:
		out["whole"] = true
		return out

	# The newest edits on the tile, read from the tile's own list of edit numbers back and only as many as are sent. The walk went back
	# through the whole log before: a tile with few edits in an old world read every edit of every town (NPC_SCALE_AND_LONG_RUN.md B,
	# GROUND_OPS_LOG_PLAN.md step 0). An edit is on the tile when one of its blocks is (GroundOps.blocks_of, generator.tile_of), as before.
	var newest: Array = []   # [centre, radius] of the tile's edits, newest first
	var keep: int = wanted + CATCH_UP_SPARE
	var saved: Array = ops.spheres()
	var centres: PackedVector3Array = saved[0]
	var radii: PackedFloat32Array = saved[1]
	_file_tile_edits(centres, radii)
	var mine: Array = _tile_edits.get(tile, [])

	for at in range(mine.size() - 1, -1, -1):
		var n: int = int(mine[at])
		newest.append([centres[n], radii[n]])

		if newest.size() >= keep:
			break

	if wanted > newest.size():
		out["whole"] = true
		return out

	var spheres: PackedFloat32Array = PackedFloat32Array()
	newest.reverse()   # oldest first, as they were made

	for edit in newest:
		spheres.append_array(PackedFloat32Array([edit[0].x, edit[0].y, edit[0].z, edit[1]]))

	out["spheres"] = spheres
	return out


# Files the log's edits from _tile_edits_upto on under each tile they reach. The log only grows (reset_edits starts it again), so each edit is
# filed once: one walk of the log at the first join, then only the new edits.
func _file_tile_edits(centres: PackedVector3Array, radii: PackedFloat32Array) -> void:
	if centres.size() < _tile_edits_upto:
		_tile_edits = {}   # a shorter log than filed (cut back or reset): file it again
		_tile_edits_upto = 0

	for n in range(_tile_edits_upto, centres.size()):
		var tiles: Dictionary = {}
		var reach: float = radii[n] + 2.0   # GroundOps.blocks_of looks in the blocks from these corners, and always takes the centre's block
		var low: Vector2 = (Vector2(centres[n].x, centres[n].z) - Vector2.ONE * reach) / float(BLOCK_SIZE)
		var high: Vector2 = (Vector2(centres[n].x, centres[n].z) + Vector2.ONE * reach) / float(BLOCK_SIZE)
		var corner: Vector2i = generator.tile_of(floorf(low.x) * BLOCK_SIZE, floorf(low.y) * BLOCK_SIZE)

		if corner == generator.tile_of(floorf(high.x) * BLOCK_SIZE, floorf(low.y) * BLOCK_SIZE) and corner == generator.tile_of(floorf(low.x) * BLOCK_SIZE, floorf(high.y) * BLOCK_SIZE) and corner == generator.tile_of(floorf(high.x) * BLOCK_SIZE, floorf(high.y) * BLOCK_SIZE):
			tiles[corner] = true   # all its blocks on one tile (nearly every edit: a tile is 960 blocks wide): no block walk
		else:
			for block in GroundOps.blocks_of(centres[n], radii[n]):
				tiles[generator.tile_of(float(block.x * BLOCK_SIZE), float(block.z * BLOCK_SIZE))] = true

		for tile in tiles:
			if not _tile_edits.has(tile):
				_tile_edits[tile] = []

			(_tile_edits[tile] as Array).append(n)

	_tile_edits_upto = centres.size()


func revisions() -> Dictionary:
	_edit_mutex.lock()
	var copy: Dictionary = tile_revisions.duplicate()
	_edit_mutex.unlock()
	return copy


# The full block (nothing hidden) into `buffer`: the ground as generated (or kept from an older edit), with
# every logged dig that reaches it cut again on top, so a re-bake keeps the holes.
# `trace`, when given, gets the name of the path the block came from (block_bytes names it when a block is zeroed).
func load_block(buffer: VoxelBuffer, block: Vector3i, lod: int, trace = null) -> void:
	if lod == 0:
		# A busy block has a settled copy with its first `upto` edits in it: replay only the rest (the same ground as replaying
		# them all, ground_settle.gd).
		var copies = _settle_now()
		var upto: int = copies.try_load(buffer, block) if settle_enabled else -1

		if upto >= 0:
			ops.apply_range(buffer, block, upto, 1 << 30)

			if is_same(_settle_now(), copies):
				_path(trace, "the settled copy plus edits")
				return

			# A town reset dropped the copies while this worker read one: its `upto` may count the old numbering. Made the long way.

	_load_base(buffer, block, lod, trace)

	if lod == 0 and ops.seq_end(block) > 0:
		_path(trace, "plus edits")

	if lod == 0:
		ops.apply(buffer, block)


# The block as generated, before any dig or fill (the tunnel watch tells man-made spaces from natural caves with it).
func load_natural(buffer: VoxelBuffer, block: Vector3i) -> void:
	_load_base(buffer, block, 0)


# A copy of a block buffer, for saving one that is still used after the save. Voxel Tools 1.7 (VoxelStreamCache::save_voxel_block): saving a block
# that is still in the SQLite stream's memory cache (not yet flushed) moves the buffer's channels into the cache and leaves the caller's buffer all
# zero, every channel (Channel.data and defval share a union, so data = nullptr reads as 0). At the join rush two workers build the same block (a
# request and the idle pre-build); the second save emptied the buffer it then served: the ZEROED BLOCK lines of 9 Nov (zeroed_block_note.md).
# The client's block cache has the same trap (client_block_cache.save_block).
static func copy_of(buffer: VoxelBuffer) -> VoxelBuffer:
	var size: Vector3i = buffer.get_size()
	var copy: VoxelBuffer = VoxelBuffer.new()
	copy.create(size.x, size.y, size.z)

	for channel in range(VoxelBuffer.MAX_CHANNELS):
		copy.set_channel_depth(channel, buffer.get_channel_depth(channel))
		copy.copy_channel_from(buffer, channel)

	return copy


# Adds the name of a load path to a trace (an Array, or null when nobody asked).
static func _path(trace, what: String) -> void:
	if trace != null:
		trace.append(what)


# Real ground is never a whole block of distance exactly 0 (a buffer nobody filled reads that way): 27 spread voxels, 20 at zero.
static func looks_zeroed(buffer: VoxelBuffer) -> bool:
	var size: Vector3i = buffer.get_size()
	var zero: int = 0

	for k in range(3):
		for j in range(3):
			for i in range(3):
				@warning_ignore("integer_division")
				if absf(buffer.get_voxel_f(1 + i * (size.x - 3) / 2, 1 + j * (size.y - 3) / 2, 1 + k * (size.z - 3) / 2, Layout.CHANNEL_SDF)) < 0.0005:
					zero += 1

	return zero >= 20


# Reads a block from the edit database under the same lock the edits are written under. The SQLite file has one writer at a time; a worker reading while an edit or a flush was
# writing logged "database is locked" (31 Oct 2026, two lines in the server log of the shared-server run; the Mutex is recursive, so a reader inside an edit is fine).
func _load_edit(buffer: VoxelBuffer, block: Vector3i, lod: int) -> int:
	_edit_mutex.lock()
	var result: int = _edits.load_voxel_block(buffer, block, lod)
	_edit_mutex.unlock()
	return result


# The generated-ground cache, one call at a time (robot play test 23 Nov 2026: "ERROR: database is locked" twice at load_block). The SQLite
# stream gives each worker thread its own connection; a read on one while another thread's save was writing the stream's cached blocks out
# waited about a second in SQLite, then failed, and the worker made the block again. With every call taken in turn under one lock, a read
# waits at most for one write-out and never fails (test_block_store_lock). A write-out takes as long as the disk needs: a read beside one
# waited 849 ms in 1 Lane A round of 4 (19 Dec 2026). Workers wait for it. The server frame also reads here (any_open: bog silting, stuck
# rescue, /unstuck) and never waits: while the lock is busy its read finds nothing, so the block is generated again, and its save is skipped.
func _cache_load(cache: VoxelStreamSQLite, buffer: VoxelBuffer, block: Vector3i, lod: int, wait: bool = false) -> int:
	if not _cache_lock(wait):
		return VoxelStream.RESULT_BLOCK_NOT_FOUND

	var result: int = cache.load_voxel_block(buffer, block, lod)
	_cache_db_mutex.unlock()
	return result


func _cache_save(cache: VoxelStreamSQLite, buffer: VoxelBuffer, block: Vector3i, lod: int) -> void:
	if not _cache_lock(false):
		return

	cache.save_voxel_block(buffer, block, lod)
	_cache_db_mutex.unlock()


# Takes the cache lock: a worker (or `wait`) waits for it, the server frame only takes it when it is free (_cache_load).
func _cache_lock(wait: bool) -> bool:
	if not wait and OS.get_thread_caller_id() == OS.get_main_thread_id():
		return _cache_db_mutex.try_lock()

	_cache_db_mutex.lock()
	return true


func _load_base(buffer: VoxelBuffer, block: Vector3i, lod: int, trace = null) -> void:
	if _load_edit(buffer, block, lod) == VoxelStream.RESULT_BLOCK_FOUND:
		if not looks_zeroed(buffer):
			_count("edit")
			_path(trace, "the saved edits")
			return

		_count("zeroed_edit")
		print("server: ZEROED BLOCK %s LOD %d from the saved edits (generating it again)" % [str(block), lod])

	var air_entry: PackedFloat64Array = air.entry(block.x, block.z, lod)

	if not air_entry.is_empty() and generator.air_fill(buffer, block.y, lod, air_entry):
		_count("air")
		_path(trace, "the air table")
		return

	var cache: VoxelStreamSQLite = _cache_now()

	if _cache_load(cache, buffer, block, lod) == VoxelStream.RESULT_BLOCK_FOUND:
		# A saved copy is checked again on the way out (2026-10-21, a solid block floating over the lake): one that
		# fails is dropped and made again below.
		if _is_sane(buffer, block, lod) and not looks_zeroed(buffer):
			_count("cache")
			_path(trace, "the generated-ground cache")
			return

		if looks_zeroed(buffer):
			print("server: ZEROED BLOCK %s LOD %d from the generated-ground cache (generating it again)" % [str(block), lod])

		_count("cache_dropped")

	var failed_before: int = generator.failed_tiles
	var t0: int = Time.get_ticks_usec()
	generator.generate(buffer, block * (BLOCK_SIZE << lod), lod)
	var t1: int = Time.get_ticks_usec()
	if _timing_on:
		_time("generate lod %d" % lod, t1 - t0)

	# A block built from a stand-in tile, or one that fails the check, is served this
	# once but never saved, so a bad build cannot become permanent.
	var sane: bool = generator.failed_tiles == failed_before and _is_sane(buffer, block, lod) and not looks_zeroed(buffer)
	var t2: int = Time.get_ticks_usec()
	if _timing_on:
		_time("sanity check", t2 - t1)

	if sane:
		_cache_save(cache, copy_of(buffer), block, lod)   # a copy: the buffer is served next (copy_of)
		_path(trace, "generated")
		if _timing_on:
			_time("save to sqlite", Time.get_ticks_usec() - t2)
	elif generator.failed_tiles == failed_before:
		generator.generate(buffer, block * (BLOCK_SIZE << lod), lod)
		_path(trace, "generated twice (the first build failed the check)")

		if _is_sane(buffer, block, lod) and not looks_zeroed(buffer):   # a zeroed build is never stored (zeroed_block_note.md)
			_cache_save(cache, copy_of(buffer), block, lod)
	else:
		_path(trace, "generated from a stand-in tile")

	_count("generated")

	if generator.failed_tiles == failed_before:   # not after a stand-in tile: its height read would try the tile again
		_count_made_row(block, lod)


# Makes and saves a block nobody has asked for yet (idle pre-building).
# Returns true when it had to be generated, false when it already existed
# (as an edit or in the cache).
func ensure_block(block: Vector3i, lod: int) -> bool:
	var buffer: VoxelBuffer = Layout.make_buffer(BLOCK_SIZE)

	if _load_edit(buffer, block, lod) == VoxelStream.RESULT_BLOCK_FOUND:
		return false

	var entry: PackedFloat64Array = air.entry(block.x, block.z, lod)

	if entry.size() == 3 and float(block.y) >= entry[0]:   # all air: filled from the table when asked, nothing to make or save
		return false

	var cache: VoxelStreamSQLite = _cache_now()

	if _cache_load(cache, buffer, block, lod) == VoxelStream.RESULT_BLOCK_FOUND:
		return false

	var failed_before: int = generator.failed_tiles
	generator.generate(buffer, block * (BLOCK_SIZE << lod), lod)

	if generator.failed_tiles == failed_before and _is_sane(buffer, block, lod) and not looks_zeroed(buffer):   # never store a zeroed block
		_cache_save(cache, buffer, block, lod)

	_count("generated")

	if generator.failed_tiles == failed_before:   # not after a stand-in tile: its height read would try the tile again
		_count_made_row(block, lod)
	return true


# Where the blocks the server still makes lie (Dave 23 Nov 2026: "I really don't want the server working out blocks at all"): each made
# block is counted by its level and its row above (+) or below (-) the block holding the ground at its middle, so the generator's later
# runs can be sized to what players' games really ask for. Rows past 16 either way are counted together.
func _count_made_row(block: Vector3i, lod: int) -> void:
	var block_m: float = float(BLOCK_SIZE << lod)
	var h = generator.surface_height((float(block.x) + 0.5) * block_m, (float(block.z) + 0.5) * block_m, lod)

	if h == null or is_nan(float(h)):
		return

	var row: int = clampi(block.y - int(floor(float(h) / block_m)), -17, 17)
	var key: String = "%d %d" % [lod, row]
	_mutex.lock()
	_made_rows[key] = int(_made_rows.get(key, 0)) + 1
	_mutex.unlock()


# The counts above as one line, "" before any: "made by level and row: L0 -3:12 +2:40 ..., L1 ..." (17 = 17 or more).
func made_rows_report() -> String:
	_mutex.lock()
	var counts: Dictionary = _made_rows.duplicate()
	_mutex.unlock()

	if counts.is_empty():
		return ""

	var keys: Array = counts.keys()
	keys.sort_custom(func(a, b): return Vector2i(int(a.get_slice(" ", 0)), int(a.get_slice(" ", 1))) < Vector2i(int(b.get_slice(" ", 0)), int(b.get_slice(" ", 1))))
	var levels: Dictionary = {}

	for key in keys:
		var lod: int = int(key.get_slice(" ", 0))
		var row: int = int(key.get_slice(" ", 1))

		if not levels.has(lod):
			levels[lod] = PackedStringArray()

		levels[lod].append("%s%d:%d" % ["+" if row > 0 else "", row, counts[key]])

	var parts: PackedStringArray = PackedStringArray()

	for lod in levels:
		parts.append("L%d %s" % [lod, " ".join(levels[lod])])

	return "blocks made, by level and row from the ground (+ above, - below, 17 = 17 or more): " + "; ".join(parts)


# The ground is solid exactly where a voxel lies below its column's surface (caves
# only add air), so a solid voxel well above the ground is a bad build. Checks the
# top and middle layers of nine columns against the height the generator reports.
func _is_sane(buffer: VoxelBuffer, block: Vector3i, lod: int) -> bool:
	var s: float = float(1 << lod)
	var origin: Vector3 = Vector3(block * (BLOCK_SIZE << lod))

	@warning_ignore("integer_division")
	for layer in [BLOCK_SIZE - 1, BLOCK_SIZE / 2]:
		var y: float = origin.y + float(layer) * s

		@warning_ignore("integer_division")
		for cz in [0, BLOCK_SIZE / 2, BLOCK_SIZE - 1]:
			@warning_ignore("integer_division")
			for cx in [0, BLOCK_SIZE / 2, BLOCK_SIZE - 1]:
				var h: float = generator.surface_height(origin.x + float(cx) * s, origin.z + float(cz) * s, lod)

				if y > h + 2.0 * s and buffer.get_voxel_f(cx, layer, cz, Layout.CHANNEL_SDF) < 0.0:
					_report_bad(block, lod, cx, layer, cz, y, h)
					return false

	return true


func _report_bad(block: Vector3i, lod: int, cx: int, layer: int, cz: int, y: float, h: float) -> void:
	_mutex.lock()
	bad_blocks += 1
	_mutex.unlock()
	push_error("server: bad block %s at LOD %d: solid at column (%d, %d) layer %d, y %.1f, but the ground there is %.1f; not saved" % [str(block), lod, cx, cz, layer, y, h])


# Whether the ground as it is now (generated, plus every dig and fill) is open at any of `points` (SDF above 0 is air). A bog hole
# checks the fill it would make with it, so silting never fills a tunnel or cellar under it (coordinator, 22 Nov 2026).
func any_open(points: Array) -> bool:
	var buffers: Dictionary = {}

	for point in points:
		var p: Vector3 = point
		var block: Vector3i = Vector3i(floori(p.x / float(BLOCK_SIZE)), floori(p.y / float(BLOCK_SIZE)), floori(p.z / float(BLOCK_SIZE)))
		var buffer: VoxelBuffer = buffers.get(block)

		if buffer == null:
			buffer = Layout.make_buffer(BLOCK_SIZE)
			load_block(buffer, block, 0)
			buffers[block] = buffer

		if buffer.get_voxel_f(floori(p.x) - block.x * BLOCK_SIZE, floori(p.y) - block.y * BLOCK_SIZE, floori(p.z) - block.z * BLOCK_SIZE, Layout.CHANNEL_SDF) > 0.0:
			return true

	return false


# Debug (Dave 2026-10-21, a solid block standing in the lake that only a saved copy kept): what every store
# holds for the voxel at (x, y, z) at LOD 0, as text for the client's "Dump ground here" button.
func dump_cell(x: float, y: float, z: float) -> String:
	var block: Vector3i = Vector3i(floori(x / float(BLOCK_SIZE)), floori(y / float(BLOCK_SIZE)), floori(z / float(BLOCK_SIZE)))
	var local: Vector3i = Vector3i(floori(x) - block.x * BLOCK_SIZE, floori(y) - block.y * BLOCK_SIZE, floori(z) - block.z * BLOCK_SIZE)
	var lines: PackedStringArray = PackedStringArray()
	lines.append("server: voxel (%d, %d, %d), block %s, terrain version %d, tiles %s" % [floori(x), floori(y), floori(z), str(block), Layout.TERRAIN_VERSION, tiles_stamp])
	lines.append("server: ground height here %.2f m (generator)" % float(generator.surface_height(x, z)))
	var fresh: VoxelBuffer = Layout.make_buffer(BLOCK_SIZE)
	generator.generate(fresh, block * BLOCK_SIZE, 0)
	lines.append("server: freshly generated: " + _cell_text(fresh, local))
	var cached: VoxelBuffer = Layout.make_buffer(BLOCK_SIZE)

	if _cache_load(_cache_now(), cached, block, 0, true) == VoxelStream.RESULT_BLOCK_FOUND:   # waits: a debug report must not say "no copy" while a worker holds the lock
		lines.append("server: generated-ground cache: " + _cell_text(cached, local) + ("" if _is_sane(cached, block, 0) else "   <-- FAILS THE SANITY CHECK"))
	else:
		lines.append("server: generated-ground cache: no copy of this block")

	var near: Array = ops.edits_near(Vector3(x, y, z), 24.0)
	lines.append("server: %d logged dig/fill operations within 24 m of this voxel%s" % [near.size(), "" if near.is_empty() else ": " + ", ".join(near.slice(0, 6).map(func(op): return "%s r%.1f at %s" % ["fill" if int(op[0]) == 1 else "dig", float(op[2]), str(Vector3(op[1]).round())]))])
	var edited: VoxelBuffer = Layout.make_buffer(BLOCK_SIZE)

	if _load_edit(edited, block, 0) == VoxelStream.RESULT_BLOCK_FOUND:
		lines.append("server: saved edit of this block: " + _cell_text(edited, local))
	else:
		lines.append("server: no saved edit of this block")

	return "\n".join(lines)


func _cell_text(buffer: VoxelBuffer, local: Vector3i) -> String:
	return "sdf %.2f (negative = solid), soil %d, rock %d, block %s" % [
		buffer.get_voxel_f(local.x, local.y, local.z, Layout.CHANNEL_SDF),
		buffer.get_voxel(local.x, local.y, local.z, Layout.CHANNEL_SOIL),
		buffer.get_voxel(local.x, local.y, local.z, Layout.CHANNEL_ROCK),
		"all one value" if buffer.is_uniform(Layout.CHANNEL_SDF) else "mixed",
	]


# The zeroed block's heights as the generator reads them, and whether building it once more now still gives a zeroed block (a race at the
# join rush, or the same answer every time). Only for a zeroed block, so it costs nothing otherwise.
func _explain_zeroed(block: Vector3i, lod: int) -> void:
	var origin: Vector3i = block * (BLOCK_SIZE << lod)
	var again: VoxelBuffer = Layout.make_buffer(BLOCK_SIZE)
	generator.generate(again, origin, lod)
	var why: String = _heights_text(origin, lod) if generator.has_method("get_tile") else "a generator without tiles"
	print("server: ZEROED BLOCK %s LOD %d: %s; built again now: %s" % [str(block), lod, why, "zeroed again" if looks_zeroed(again) else "good ground (SDF %.3f at the middle)" % again.get_voxel_f(BLOCK_SIZE >> 1, BLOCK_SIZE >> 1, BLOCK_SIZE >> 1, Layout.CHANNEL_SDF)])


# The heights over a block's columns as the generator reads them (tile height plus detail, generator.surface_height): min, max and NaNs,
# the block's y range, the branch generate() would take, and the tiles under it. Kept here, not in the generator, so the generated ground
# and its setup cache are untouched.
func _heights_text(origin: Vector3i, lod: int) -> String:
	var sf: float = float(1 << lod)
	var oy: float = float(origin.y)
	var h_min: float = INF
	var h_max: float = -INF
	var nans: int = 0
	var tiles: Dictionary = {}

	for k in range(BLOCK_SIZE):
		for i in range(BLOCK_SIZE):
			var x: float = float(origin.x) + float(i) * sf
			var z: float = float(origin.z) + float(k) * sf
			var coord: Vector2i = generator.tile_of(x, z)

			if not tiles.has(coord):
				var data = generator.get_tile(coord)
				tiles[coord] = "%s%s samples %d" % [str(coord), " placeholder" if data.placeholder else "", int(data.samples)]

			var h: float = float(generator.surface_height(x, z, lod))

			if is_nan(h):
				nans += 1
			else:
				h_min = minf(h_min, h)
				h_max = maxf(h_max, h)

	var band: float = float(generator._band) * sf
	return "heights %.2f to %.2f (%d NaN of %d), block y %.0f to %.0f, %s; tiles %s" % [h_min, h_max, nans, BLOCK_SIZE * BLOCK_SIZE, oy,
		oy + float(BLOCK_SIZE - 1) * sf, "all air" if oy > h_max + band else "columns", ", ".join(PackedStringArray(tiles.values()))]


# The block as it is sent to clients: buried ore hidden, compressed.
func block_bytes(block: Vector3i, lod: int) -> PackedByteArray:
	var buffer: VoxelBuffer = Layout.make_buffer(BLOCK_SIZE)
	var failed_before: int = generator.failed_tiles
	var trace: Array = []
	load_block(buffer, block, lod, trace)

	# Built from a stand-in tile (its file would not load just now, for instance during a bake): not ready. An empty
	# answer makes the client drop the block, not cache it, and ask again.
	if generator.failed_tiles != failed_before:
		_count("not_ready")
		return PackedByteArray()

	if looks_zeroed(buffer):
		# Served as it is: the client refuses a zeroed block and asks again (network_voxel_stream._store). The line names the path it came
		# from, so the cause can be found (docs: /mnt/project-files/design_notes/zeroed_block_note.md).
		print("server: ZEROED BLOCK %s LOD %d from %s; SDF %s, %.4f at the middle; failed tile loads %d; serving it anyway" % [str(block), lod,
			" ".join(PackedStringArray(trace)) if not trace.is_empty() else "an unknown path", "all one value" if buffer.is_uniform(Layout.CHANNEL_SDF) else "mixed",
			buffer.get_voxel_f(BLOCK_SIZE >> 1, BLOCK_SIZE >> 1, BLOCK_SIZE >> 1, Layout.CHANNEL_SDF), generator.failed_tiles])
		_explain_zeroed(block, lod)

	hide_buried_ore(buffer, hide_ore_depth_m * float(1 << lod))
	var t0: int = Time.get_ticks_usec()
	var bytes: PackedByteArray = VoxelBlockSerializer.serialize_to_byte_array(buffer, VoxelBlockSerializer.COMPRESSION_ZSTD)
	if _timing_on:
		_time("serialize zstd", Time.get_ticks_usec() - t0)
	return bytes


static func hide_buried_ore(buffer: VoxelBuffer, depth: float) -> void:
	if buffer.is_uniform(Layout.CHANNEL_RESOURCE) and buffer.get_voxel(0, 0, 0, Layout.CHANNEL_RESOURCE) == 0:
		return

	var size: Vector3i = buffer.get_size()

	for z in range(size.z):
		for x in range(size.x):
			for y in range(size.y):
				if buffer.get_voxel(x, y, z, Layout.CHANNEL_RESOURCE) != 0 and buffer.get_voxel_f(x, y, z, Layout.CHANNEL_SDF) < -depth:
					buffer.set_voxel(0, x, y, z, Layout.CHANNEL_RESOURCE)


# Digs a sphere of ground (LOD 0 blocks only): the dig is appended to the ground edit log, and the
# tiles it touches get a new revision. Returns those tiles ([] when the log refused it: its block is
# full, or an earlier dig already covers it).
func dig_sphere(center: Vector3, radius: float, maker: int = GroundOps.MAKER_NONE) -> Array:
	return edit_sphere(GroundOps.KIND_DIG, 0, center, radius, maker)


# Adds a sphere of ground of soil number `material` (a fill: a dam, a filled ditch). `maker`: the town number that made it (GroundOps.add).
func fill_sphere(center: Vector3, radius: float, material: int, maker: int = GroundOps.MAKER_NONE) -> Array:
	return edit_sphere(GroundOps.KIND_FILL, material, center, radius, maker)


func edit_sphere(kind: int, material: int, center: Vector3, radius: float, maker: int = GroundOps.MAKER_NONE) -> Array:
	var changed_tiles: Dictionary = {}
	_edit_mutex.lock()

	for block in ops.add(kind, material, center, radius, maker):
		changed_tiles[generator.tile_of(float(block.x * BLOCK_SIZE), float(block.z * BLOCK_SIZE))] = true
		if settle_enabled:
			settle.consider(block)

	for tile in changed_tiles:
		var key: String = "%d,%d" % [tile.x, tile.y]
		tile_revisions[key] = int(tile_revisions.get(key, 1)) + 1

	if not changed_tiles.is_empty():
		_revisions_dirty = true

	_edit_mutex.unlock()
	return changed_tiles.keys()


# The revision file is written at most once a second (the server calls this from its frame) and at flush: a held click used to
# rewrite it on every dig.
func save_revisions() -> void:
	_edit_mutex.lock()

	if _revisions_dirty:
		_revisions_dirty = false
		var saved: Dictionary = tile_revisions.duplicate()
		saved[OPS_KEY] = ops.count   # the edits these revisions count (a hard stop before the next write: _count_unsaved_edits)

		if not ItemsScript._write_file(_store_dir + "/revisions.json", JSON.stringify(saved, "\t", true), false):   # whole to a .tmp, then moved over
			_revisions_dirty = true   # tried again at the next call

	_edit_mutex.unlock()


func flush() -> void:
	settle.close()
	save_revisions()
	_cache_db_mutex.lock()
	_cache_now().flush()
	_cache_db_mutex.unlock()
	_edit_mutex.lock()
	_edits.flush()
	_edit_mutex.unlock()


func _time(piece: String, usec: int) -> void:
	_mutex.lock()
	var entry: Array = _timing.get(piece, [0, 0])
	entry[0] += 1
	entry[1] += usec
	_timing[piece] = entry
	_mutex.unlock()


func timing_report() -> String:
	var lines: PackedStringArray = PackedStringArray()

	for piece in _timing:
		lines.append("  %-16s %6d calls  avg %7.2f ms" % [piece, _timing[piece][0], float(_timing[piece][1]) / 1000.0 / float(maxi(_timing[piece][0], 1))])

	return "block timing:\n" + "\n".join(lines)


func _count(kind: String) -> void:
	_mutex.lock()

	match kind:
		"edit":
			edit_hits += 1
		"cache":
			cache_hits += 1
		"air":
			air_hits += 1
		_:
			blocks_generated += 1

	_mutex.unlock()
