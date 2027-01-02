extends RefCounted

# Saved ground edits as an operation log (River start thread, tech/SAVED_GROUND_EDITS_DESIGN.md,
# approved by Technical direction 2026-10-21).
#
# Players' digs and fills are kept as operations in global coordinates, not as whole blocks. A
# block is made as: the generated block, then its operations in order. A re-bake throws the
# generated ground away and the operations replay over the new ground, so a hole stays at the same
# world place and the ground around it is the new ground. An operation touches every block it
# overlaps, so tile borders do not matter.
#
# File `digs.dat` in the store folder (the one ground edit log; Ground's DIGS1 is read and upgraded):
# "DIGS2", then fixed 24 byte records appended as they happen: seq u32, kind u8, maker u8,
# material u16, x y z radius float32. maker (the shape byte until 2 Jan 2027, always 0 and never read): 0 = a player, a cave-in or an
# edit from before; n = the town "town_<n>" that made it (design/TOWN_RESET_PLAN.md 4.1: a town reset takes out only its own edits). A torn last record (server killed mid-write) is ignored.
#
# Thread safe: add() and apply() may be called from different threads.

const Layout := preload("res://src/worldgen/runtime/terrain_layout.gd")

const MAGIC := "DIGS2"
const MAGIC_V1 := "DIGS1"
const RECORD_BYTES := 24
const BLOCK_SIZE := 16
const KIND_DIG := 0
const KIND_FILL := 1
const MAKER_NONE := 0            # the maker byte of a player's edit (and of every edit saved before makers)
const MAKER_MAX := 255           # a town numbered above this saves maker 0
const MAX_PER_BLOCK := 600       # Technical direction: replay cap per block; a block this busy takes no more (200 until build 610: a minute of fast digging in one spot filled it and the shovel then did nothing, silently)
const MAX_TOTAL_PER_BLOCK := 20000   # lifetime edits one block may hold (memory and the water replay); the settled cache lifts the replay cost, not this
const MAX_RADIUS_M := 3.0        # Technical direction: widest hole one operation makes

var count: int = 0
var rejected: int = 0            # operations refused for a full block
var coalesced: int = 0           # operations dropped because an earlier one already covered them

var _kinds: PackedByteArray = PackedByteArray()
var _makers: PackedByteArray = PackedByteArray()   # the maker byte of each operation
var _materials: PackedInt32Array = PackedInt32Array()
var _centres: PackedVector3Array = PackedVector3Array()
var _radii: PackedFloat32Array = PackedFloat32Array()
var settled_upto: Callable           # (block) -> int: edits with a number below it are already in the block's settled copy (0 when none)
var _by_block: Dictionary = {}   # Vector3i -> PackedInt32Array of operation numbers, oldest first
var _path: String = ""
var _file: FileAccess
var _mutex: Mutex = Mutex.new()


# Opens (or starts) the log and reads it in; a version 1 log (DIGS1, x y z radius per dig, written
# by the first shovel digging) is read as digs and rewritten as DIGS2, the old file kept beside it as
# digs.dat.v1. Returns "" or an error.
# `keep` (from the world save's header, server_items.gd header_digs) is how many edits the last whole save held: a hard stop after it
# leaves later records whose pack changes (the soil a dig gave, the soil a fill took) were never saved, so they are dropped with them and
# the log is cut back to `keep` (the whole log kept beside it as digs.dat.unfinished). -1 keeps every record. The dropped edits are in
# `dropped` ([centre, radius] each) so the caller can mark their tiles changed.
var dropped: Array = []


func open(path: String, keep: int = -1) -> String:
	_path = path
	var head: int = MAGIC.length()
	dropped = []

	# Windows: Godot's rename removes the old file before it moves the new one over it, so a stop in _cut_to's rename leaves only digs.dat.tmp
	# (whole: it was closed first). It is put back, never an empty log started over the players' edits.
	if not FileAccess.file_exists(path) and FileAccess.file_exists(path + ".tmp") and FileAccess.get_file_as_bytes(path + ".tmp").slice(0, head).get_string_from_ascii() == MAGIC:
		DirAccess.rename_absolute(path + ".tmp", path)

	if FileAccess.file_exists(path):
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)

		if bytes.size() >= head and bytes.slice(0, head).get_string_from_ascii() == MAGIC_V1:
			@warning_ignore("integer_division")
			for n in range((bytes.size() - head) / 16):
				var at: int = head + n * 16
				_append(KIND_DIG, 0, Vector3(bytes.decode_float(at), bytes.decode_float(at + 4), bytes.decode_float(at + 8)), bytes.decode_float(at + 12), MAKER_NONE)

			DirAccess.rename_absolute(path, path + ".v1")
			var error: String = _rewrite()

			if error != "":
				return error
		elif bytes.size() >= head and bytes.slice(0, head).get_string_from_ascii() == MAGIC:
			@warning_ignore("integer_division")
			var records: int = (bytes.size() - head) / RECORD_BYTES

			for n in range(records):
				var at: int = head + n * RECORD_BYTES
				var centre: Vector3 = Vector3(bytes.decode_float(at + 8), bytes.decode_float(at + 12), bytes.decode_float(at + 16))

				if keep >= 0 and n >= keep:
					dropped.append([centre, bytes.decode_float(at + 20)])
				else:
					_append(bytes.decode_u8(at + 4), bytes.decode_u16(at + 6), centre, bytes.decode_float(at + 20), bytes.decode_u8(at + 5))

			if not dropped.is_empty():
				var aside: String = _cut_to(bytes.slice(0, head + count * RECORD_BYTES), bytes)

				if aside == "":
					return "cannot cut %s back to the last whole save (%d edits): the log is left whole" % [path, count]

				push_error("server ground: %d digs and fills after the last whole save (%d kept) were dropped with the pack changes they made; the whole log is kept as %s" % [dropped.size(), count, aside])

			# Reopen for appending, cutting off a torn last record.
			_file = FileAccess.open(path, FileAccess.READ_WRITE)

			if _file == null:
				return "cannot append to %s" % path

			_file.seek(head + count * RECORD_BYTES)
			return ""
		elif bytes.size() > 0 and bytes.size() < head and MAGIC.to_ascii_buffer().slice(0, bytes.size()) == bytes:
			pass   # killed while the header of a brand-new log was being written: nothing in it, start the log afresh
		elif bytes.size() > 0:
			return "%s is not a ground operations log (DIGS1 or DIGS2)" % path

	return _rewrite()


# The log cut back to `kept` (its first records): the whole one is first kept beside it (digs.dat.unfinished, or .unfinished.<n> when an
# earlier one is there), the cut one written to a .tmp and moved over it, so a stop here leaves either log whole (the next start cuts it
# again; on Windows only the .tmp, which open() puts back). Returns the kept copy's path, or "" when nothing was changed.
func _cut_to(kept: PackedByteArray, whole: PackedByteArray) -> String:
	var aside_path: String = _path + ".unfinished"
	var n: int = 1

	while FileAccess.file_exists(aside_path):
		aside_path = "%s.unfinished.%d" % [_path, n]
		n += 1

	var aside: FileAccess = FileAccess.open(aside_path, FileAccess.WRITE)

	if aside == null:
		return ""

	aside.store_buffer(whole)
	aside.close()

	if FileAccess.get_file_as_bytes(aside_path).size() != whole.size():
		DirAccess.remove_absolute(aside_path)
		return ""   # no whole copy of the dropped edits: nothing is cut

	var tmp: FileAccess = FileAccess.open(_path + ".tmp", FileAccess.WRITE)

	if tmp == null:
		return ""

	tmp.store_buffer(kept)
	tmp.close()

	if FileAccess.get_file_as_bytes(_path + ".tmp").size() != kept.size() or DirAccess.rename_absolute(_path + ".tmp", _path) != OK:
		DirAccess.remove_absolute(_path + ".tmp")
		return ""

	return aside_path


# Writes the whole log afresh (header and every record) and keeps it open for appending.
func _rewrite() -> String:
	var file: FileAccess = FileAccess.open(_path, FileAccess.WRITE)

	if file == null:
		return "cannot create %s" % _path

	file.store_buffer(MAGIC.to_ascii_buffer())

	for n in range(count):
		_store(file, n)

	file.flush()
	_file = file
	return ""


func _store(file: FileAccess, n: int) -> void:
	file.store_32(n)
	file.store_8(_kinds[n])
	file.store_8(_makers[n])
	file.store_16(_materials[n])
	file.store_float(_centres[n].x)
	file.store_float(_centres[n].y)
	file.store_float(_centres[n].z)
	file.store_float(_radii[n])


# The blocks (LOD 0) a sphere of ground at `centre` reaches.
static func blocks_of(centre: Vector3, radius: float) -> Array:
	var low: Vector3i = Vector3i(((centre - Vector3.ONE * (radius + 2.0)) / float(BLOCK_SIZE)).floor())
	var high: Vector3i = Vector3i(((centre + Vector3.ONE * (radius + 2.0)) / float(BLOCK_SIZE)).floor())
	var blocks: Array = []

	for bz in range(low.z, high.z + 1):
		for by in range(low.y, high.y + 1):
			for bx in range(low.x, high.x + 1):
				var origin: Vector3 = Vector3(Vector3i(bx, by, bz) * BLOCK_SIZE)
				var nearest: Vector3 = Vector3(clampf(centre.x, origin.x, origin.x + BLOCK_SIZE), clampf(centre.y, origin.y, origin.y + BLOCK_SIZE), clampf(centre.z, origin.z, origin.z + BLOCK_SIZE))

				if nearest.distance_to(centre) <= radius + 2.0:
					blocks.append(Vector3i(bx, by, bz))

	return blocks


# Saves one operation. Returns the blocks it changes: [] when it was refused (a block already holds
# MAX_PER_BLOCK) or dropped as already covered by an earlier dig. `maker`: MAKER_NONE, or the town number that made it.
func add(kind: int, material: int, centre: Vector3, radius: float, maker: int = MAKER_NONE) -> Array:
	radius = clampf(radius, 0.5, MAX_RADIUS_M)
	var blocks: Array = blocks_of(centre, radius)
	_mutex.lock()

	for block in blocks:
		if _by_block.has(block) and _full(block):
			rejected += 1
			_mutex.unlock()
			return []

	if kind == KIND_DIG and _covered(blocks, centre, radius):
		coalesced += 1
		_mutex.unlock()
		return []

	_append(kind, material, centre, radius, maker if maker > 0 and maker <= MAKER_MAX else MAKER_NONE)

	if _file != null:
		_store(_file, count - 1)
		_file.flush()

	_mutex.unlock()
	return blocks


func has_ops(block: Vector3i) -> bool:
	return _by_block.has(block)


func ops_in(block: Vector3i) -> int:
	_mutex.lock()
	var n: int = (_by_block[block] as PackedInt32Array).size() if _by_block.has(block) else 0
	_mutex.unlock()
	return n


# The operations listed in any of `blocks`, each once and oldest first, as [kind, centre, radius] (edited_ground.gd: the ground animals stand on).
func ops_in_blocks(blocks: Array) -> Array:
	var seqs: Dictionary = {}
	_mutex.lock()

	for block in blocks:
		if _by_block.has(block):
			for n in _by_block[block]:
				seqs[n] = true

	var order: Array = seqs.keys()
	order.sort()
	var list: Array = []

	for n in order:
		list.append([int(_kinds[n]), _centres[n], _radii[n]])

	_mutex.unlock()
	return list


# The log's centres and radii as they are now, oldest first: [PackedVector3Array, PackedFloat32Array]. duplicate() shares the data until
# the log is written (copy on write), so this costs the same at any log size; edits() makes one Array per edit (a join's catch-up read the
# whole log with it).
func spheres() -> Array:
	_mutex.lock()
	var out: Array = [_centres.duplicate(), _radii.duplicate()]
	_mutex.unlock()
	return out


# The maker byte of operation `n` (MAKER_NONE, or the town number).
func maker_of(n: int) -> int:
	_mutex.lock()
	var maker: int = int(_makers[n]) if n >= 0 and n < count else MAKER_NONE
	_mutex.unlock()
	return maker


# Every operation, oldest first, as [kind, centre, radius] (the water thread replays them at start).
func edits() -> Array:
	var list: Array = []
	_mutex.lock()

	for n in range(count):
		list.append([int(_kinds[n]), _centres[n], _radii[n]])

	_mutex.unlock()
	return list


# The operations whose sphere comes within `radius` of a point, oldest first, as [kind, centre, radius] (tree support, job 85).
# Read through the blocks round the point (_by_block) when they are fewer than the operations: a scan of every edit in the world cost a town
# landing step 100-200 ms (Lane A #2740: thousands of road, yard and landing edits). Two spheres that touch share a point, and every block an
# operation touches holds it, so the blocks round the point find them all.
func edits_near(point: Vector3, radius: float) -> Array:
	var list: Array = []
	var span: int = int(ceil((radius + MAX_RADIUS_M + 2.0) * 2.0 / float(BLOCK_SIZE))) + 1
	_mutex.lock()

	if span * span * span < count:
		var seqs: Dictionary = {}

		for block in blocks_of(point, radius + MAX_RADIUS_M):
			if _by_block.has(block):
				for n in _by_block[block]:
					if not seqs.has(n) and _centres[n].distance_to(point) <= radius + _radii[n]:
						seqs[n] = true

		var order: Array = seqs.keys()
		order.sort()   # oldest first, as the scan gives them

		for n in order:
			list.append([int(_kinds[n]), _centres[n], _radii[n]])
	else:
		for n in range(count):
			if _centres[n].distance_to(point) <= radius + _radii[n]:
				list.append([int(_kinds[n]), _centres[n], _radii[n]])

	_mutex.unlock()
	return list


# The operations a fall straight down the column at (from.x, from.z) can meet, oldest first, as [kind, centre, radius]: exactly the ones of
# edits_near(middle, depth / 2) (middle = from lowered depth / 2) whose sphere reaches the column, as terrain_generator.floor_below keeps them.
# Reads only the blocks along the column, not every block of the ball (audit perf #2, 23 Dec 2026: a busy landing's look read ~270 edits for ~8;
# 0.75 ms -> 0.33 ms a look, the same list).
func edits_column(from: Vector3, depth: float = 24.0) -> Array:
	var half: float = depth * 0.5
	var middle: Vector3 = Vector3(from.x, from.y - half, from.z)
	var low: Vector3i = Vector3i((Vector3(from.x - MAX_RADIUS_M - 2.0, from.y - depth - MAX_RADIUS_M - 2.0, from.z - MAX_RADIUS_M - 2.0) / float(BLOCK_SIZE)).floor())
	var high: Vector3i = Vector3i((Vector3(from.x + MAX_RADIUS_M + 2.0, from.y + MAX_RADIUS_M + 2.0, from.z + MAX_RADIUS_M + 2.0) / float(BLOCK_SIZE)).floor())
	var seen: Dictionary = {}
	var seqs: Array = []
	_mutex.lock()

	for bz in range(low.z, high.z + 1):
		for by in range(low.y, high.y + 1):
			for bx in range(low.x, high.x + 1):
				var block: Vector3i = Vector3i(bx, by, bz)

				if not _by_block.has(block):
					continue

				for n in _by_block[block]:
					if seen.has(n):
						continue

					seen[n] = true
					var c: Vector3 = _centres[n]
					var r: float = _radii[n] + 0.001   # floor_below's column test

					if (c.x - from.x) * (c.x - from.x) + (c.z - from.z) * (c.z - from.z) <= r * r and c.distance_to(middle) <= half + _radii[n]:
						seqs.append(n)

	seqs.sort()   # oldest first: the order decides a dig against a fill
	var list: Array = []

	for n in seqs:
		list.append([int(_kinds[n]), _centres[n], _radii[n]])

	_mutex.unlock()
	return list


# Applies the block's operations, oldest first, to `buffer` (the generated block).
func apply(buffer: VoxelBuffer, block: Vector3i) -> void:
	apply_range(buffer, block, 0, 1 << 30)


# The block's operations numbered from `from_seq` up to but not including `to_seq`, oldest first: the settled copy of a block
# holds those below its `upto`, the rest are replayed on top (ground_settle.gd).
func apply_range(buffer: VoxelBuffer, block: Vector3i, from_seq: int, to_seq: int) -> void:
	_mutex.lock()

	if not _by_block.has(block):
		_mutex.unlock()
		return

	var list: PackedInt32Array = (_by_block[block] as PackedInt32Array).duplicate()
	# Copies (shared until the log is written): a packed array is held by reference, so the main thread's _append could grow the
	# arrays read below while this worker reads them after the lock is let go.
	var kinds: PackedByteArray = _kinds.duplicate()
	var materials: PackedInt32Array = _materials.duplicate()
	var centres: PackedVector3Array = _centres.duplicate()
	var radii: PackedFloat32Array = _radii.duplicate()
	_mutex.unlock()
	var origin: Vector3 = Vector3(block * BLOCK_SIZE)

	for n in list:
		if n >= from_seq and n < to_seq:
			apply_op(buffer, origin, int(kinds[n]), int(materials[n]), centres[n], radii[n])


# One more than the number of the block's newest operation (0 when it has none): a settled copy made now covers every
# operation below this.
func seq_end(block: Vector3i) -> int:
	_mutex.lock()
	var end: int = 0

	if _by_block.has(block):
		var list: PackedInt32Array = _by_block[block]
		end = int(list[list.size() - 1]) + 1

	_mutex.unlock()
	return end


# The block's operations numbered `upto` or higher (not yet in its settled copy).
func unsettled_in(block: Vector3i, upto: int) -> int:
	_mutex.lock()
	var n: int = _unsettled(block, upto)
	_mutex.unlock()
	return n


# The most operations any block holds, for the telemetry.
func busiest_block() -> int:
	_mutex.lock()
	var most: int = 0

	for block in _by_block:
		most = maxi(most, (_by_block[block] as PackedInt32Array).size())

	_mutex.unlock()
	return most


# Caller holds _mutex.
func _unsettled(block: Vector3i, upto: int) -> int:
	if not _by_block.has(block):
		return 0

	var list: PackedInt32Array = _by_block[block]
	var n: int = 0

	for at in range(list.size() - 1, -1, -1):
		if list[at] < upto:
			break

		n += 1

	return n


# Caller holds _mutex. A block is full when it holds MAX_TOTAL_PER_BLOCK operations in all, or MAX_PER_BLOCK that the
# settled cache has not taken over yet (the worker has fallen far behind).
func _full(block: Vector3i) -> bool:
	if (_by_block[block] as PackedInt32Array).size() >= MAX_TOTAL_PER_BLOCK:
		return true

	var upto: int = int(settled_upto.call(block)) if settled_upto.is_valid() else 0
	return _unsettled(block, upto) >= MAX_PER_BLOCK


# One sphere into a block whose corner is `origin`. A dig empties the sphere (ground distance
# field positive = air), a fill makes it ground of `material` (a soil number).
static func apply_op(buffer: VoxelBuffer, origin: Vector3, kind: int, material: int, centre: Vector3, radius: float) -> void:
	var reach: float = radius + 2.0
	var lo: Vector3i = Vector3i(maxi(0, int(floor(centre.x - reach - origin.x))), maxi(0, int(floor(centre.y - reach - origin.y))), maxi(0, int(floor(centre.z - reach - origin.z))))
	var hi: Vector3i = Vector3i(mini(BLOCK_SIZE - 1, int(ceil(centre.x + reach - origin.x))), mini(BLOCK_SIZE - 1, int(ceil(centre.y + reach - origin.y))), mini(BLOCK_SIZE - 1, int(ceil(centre.z + reach - origin.z))))

	for z in range(lo.z, hi.z + 1):
		for y in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var d: float = (origin + Vector3(x, y, z)).distance_to(centre) - radius

				if d > 2.0:
					continue

				var sdf: float = buffer.get_voxel_f(x, y, z, Layout.CHANNEL_SDF)

				if kind == KIND_DIG:
					if -d > sdf:
						buffer.set_voxel_f(-d, x, y, z, Layout.CHANNEL_SDF)

					if d < 0.0:
						buffer.set_voxel(0, x, y, z, Layout.CHANNEL_ROCK)
						buffer.set_voxel(0, x, y, z, Layout.CHANNEL_SOIL)
						buffer.set_voxel(0, x, y, z, Layout.CHANNEL_RESOURCE)
				else:
					if d < sdf:
						buffer.set_voxel_f(d, x, y, z, Layout.CHANNEL_SDF)

					if d < 0.0:
						buffer.set_voxel(0, x, y, z, Layout.CHANNEL_ROCK)
						buffer.set_voxel(material, x, y, z, Layout.CHANNEL_SOIL)
						buffer.set_voxel(0, x, y, z, Layout.CHANNEL_RESOURCE)


func _append(kind: int, material: int, centre: Vector3, radius: float, maker: int) -> void:
	var n: int = count
	count += 1
	_kinds.append(kind)
	_makers.append(maker)
	_materials.append(material)
	_centres.append(centre)
	_radii.append(radius)

	for block in blocks_of(centre, radius):
		var list: PackedInt32Array = _by_block.get(block, PackedInt32Array())
		list.append(n)
		_by_block[block] = list


# Forgets every dig and fill and starts the log empty (admin "Reset all terrain edits"). The caller throws away the settled copies too.
func reset() -> String:
	_mutex.lock()
	count = 0
	rejected = 0
	coalesced = 0
	_kinds = PackedByteArray()
	_makers = PackedByteArray()
	_materials = PackedInt32Array()
	_centres = PackedVector3Array()
	_radii = PackedFloat32Array()
	_by_block.clear()
	var error: String = _rewrite()
	_mutex.unlock()
	return error


# A town reset (design/TOWN_RESET_PLAN.md 4.3): the numbers of the edits with this maker, oldest first, less those `keep` holds back
# (keep(centre, radius) -> true: the ground under a player's piece stays). MAKER_NONE is never planned: player and old edits always stay.
func plan_removal(maker: int, keep: Callable) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()

	if maker <= MAKER_NONE or maker > MAKER_MAX:
		return out

	_mutex.lock()
	var centres: PackedVector3Array = _centres.duplicate()
	var radii: PackedFloat32Array = _radii.duplicate()
	var makers: PackedByteArray = _makers.duplicate()
	_mutex.unlock()

	for n in range(makers.size()):
		if int(makers[n]) == maker and not (keep.is_valid() and bool(keep.call(centres[n], radii[n]))):
			out.append(n)

	return out


# The edits numbered in `indices` as [kind, centre, radius] each (what a town reset takes out, for settling the goods round them).
func describe(indices: PackedInt32Array) -> Array:
	var out: Array = []
	_mutex.lock()

	for n in indices:
		if n >= 0 and n < count:
			out.append([int(_kinds[n]), _centres[n], _radii[n]])

	_mutex.unlock()
	return out


# Takes the edits numbered in `indices` out of the log (a town reset, plan 4.5 steps 2 and 4). The kept records keep their order and
# makers; each record's seq is its new position. The whole old log is first kept as <log>.before_reset_<tag>, the kept one written to a
# .tmp, its size checked and moved over the log (as _cut_to). Any failure leaves the log and the arrays as they were. Returns "" or an error.
func remove(indices: PackedInt32Array, tag: String) -> String:
	if indices.is_empty():
		return ""

	var head: int = MAGIC.length()
	_mutex.lock()
	var drop: Dictionary = {}

	for n in indices:
		drop[n] = true

	if _file != null:
		_file.flush()

	var whole: PackedByteArray = FileAccess.get_file_as_bytes(_path)
	var aside_path: String = "%s.before_reset_%s" % [_path, tag]
	var step: int = 1

	while FileAccess.file_exists(aside_path):
		aside_path = "%s.before_reset_%s.%d" % [_path, tag, step]
		step += 1

	var aside: FileAccess = FileAccess.open(aside_path, FileAccess.WRITE)

	if aside == null or whole.size() < head:
		_mutex.unlock()
		return "cannot keep the log as %s: nothing changed" % aside_path

	aside.store_buffer(whole)
	aside.close()

	if FileAccess.get_file_as_bytes(aside_path).size() != whole.size():
		DirAccess.remove_absolute(aside_path)
		_mutex.unlock()
		return "the copy %s is short (full disk?): nothing changed" % aside_path

	var keep_list: Array = []

	for n in range(count):
		if not drop.has(n):
			keep_list.append(n)

	var tmp: FileAccess = FileAccess.open(_path + ".tmp", FileAccess.WRITE)

	if tmp == null:
		_mutex.unlock()
		return "cannot write %s.tmp: nothing changed" % _path

	tmp.store_buffer(MAGIC.to_ascii_buffer())

	for at in range(keep_list.size()):
		var n: int = keep_list[at]
		tmp.store_32(at)   # seq = the new position
		tmp.store_8(_kinds[n])
		tmp.store_8(_makers[n])
		tmp.store_16(_materials[n])
		tmp.store_float(_centres[n].x)
		tmp.store_float(_centres[n].y)
		tmp.store_float(_centres[n].z)
		tmp.store_float(_radii[n])

	tmp.close()

	if FileAccess.get_file_as_bytes(_path + ".tmp").size() != head + keep_list.size() * RECORD_BYTES:
		DirAccess.remove_absolute(_path + ".tmp")
		_mutex.unlock()
		return "%s.tmp has the wrong size (full disk?): nothing changed" % _path

	if _file != null:
		_file.close()   # Windows cannot move a file over one held open
		_file = null

	if DirAccess.rename_absolute(_path + ".tmp", _path) != OK:
		if not FileAccess.file_exists(_path):
			DirAccess.copy_absolute(aside_path, _path)   # Windows: the rename removed the log before the move failed; the whole copy goes back

		DirAccess.remove_absolute(_path + ".tmp")
		_file = FileAccess.open(_path, FileAccess.READ_WRITE)

		if _file != null:
			_file.seek(head + count * RECORD_BYTES)

		_mutex.unlock()
		return "cannot move %s.tmp over the log: nothing changed" % _path

	var kinds: PackedByteArray = _kinds
	var makers: PackedByteArray = _makers
	var materials: PackedInt32Array = _materials
	var centres: PackedVector3Array = _centres
	var radii: PackedFloat32Array = _radii
	count = 0
	_kinds = PackedByteArray()
	_makers = PackedByteArray()
	_materials = PackedInt32Array()
	_centres = PackedVector3Array()
	_radii = PackedFloat32Array()
	_by_block.clear()

	for n in keep_list:
		_append(kinds[n], materials[n], centres[n], radii[n], makers[n])

	_file = FileAccess.open(_path, FileAccess.READ_WRITE)
	var error: String = ""

	if _file == null:
		error = "cannot append to %s after the reset" % _path
	else:
		_file.seek(head + count * RECORD_BYTES)

	_mutex.unlock()
	return error


# True when an earlier dig holds this one entirely and no fill has touched the place since.
@warning_ignore("unused_parameter")
func _covered(blocks: Array, centre: Vector3, radius: float) -> bool:
	var block: Vector3i = Vector3i((centre / float(BLOCK_SIZE)).floor())

	if not _by_block.has(block):
		return false

	var list: PackedInt32Array = _by_block[block]

	for at in range(list.size() - 1, -1, -1):
		var n: int = list[at]
		var gap: float = centre.distance_to(_centres[n])

		if _kinds[n] == KIND_FILL:
			if gap < radius + _radii[n]:
				return false
		elif gap + radius <= _radii[n] + 0.001:   # radii are stored as 32-bit floats: 0.9 came back as 0.89999998 and a repeated dig was never "covered"
			return true

	return false
