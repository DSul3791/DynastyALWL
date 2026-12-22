extends VoxelGeneratorScript

# Runtime terrain generator, first version (plan step 14).
#
# Turns the 8 m tile maps and lists into voxels on demand. Works for any
# block of any LOD (voxel spacing 1 m at LOD 0, doubling per LOD).
#
#   Surface   Catmull-Rom interpolation of the 8 m height map plus small
#             detail noise (faded out on water, wrap-seamless). The SDF is
#             the vertical distance scaled by the slope, written voxel by
#             voxel only in a thin band around the surface; above and
#             below it the block is filled in runs.
#   Rock      Province layer stacks bent by the layer offset, cover
#             (sediment, with the soil id) on top, granite intrusions with
#             their marble aureole and basalt vents and pipes cutting
#             through. The same rules as the baked surface-rock preview,
#             written as vertical runs per column.
#   Ore       Each ore body shape (lens, halo, pipe, vein, layer, scatter,
#             placer) as vertical runs per column; only near the player
#             (LOD 0 by default).
#   Caves     Passages as capsules and chambers as ellipsoids, carved out
#             of the SDF and emptied of rock, soil and ore.
#
# Tiles are loaded on first use and kept. A tile with no file is open
# ocean (a flat sea floor). Coordinates outside the world wrap around.
# Water is not written into voxels: lakes, rivers and the sea are drawn
# from the water maps.
#
# Thread safety: `_generate_block` runs on worker threads. Loaded tiles are
# read-only; only the tile cache itself is guarded.

const Layout := preload("res://src/worldgen/runtime/terrain_layout.gd")
const DataScript := preload("res://src/worldgen/runtime/tile_terrain_data.gd")
const SeedUtil := preload("res://src/worldgen/settings/worldgen_seed.gd")

const TOPSOIL_M := 0.4                 # topsoil layer over a clay subsoil
const CLAY_UNDER_MOISTURE := 165       # wet air (0 to 255) from which loam and humus lie on clay
const MUD_DEPTH_M := 3.0               # lake and river beds this far below the water line are mud
const BANK_SOIL_M := 1.0               # banks within this of the water line (or above it) are soil, between is clay
const WET_EDGE := 0.5                  # share of the four samples that must be wetland for the wetland look (_wetland_look)
const WET_EDGE_JITTER := 0.6           # how far the noise moves that share either way
const ORE_LENS := 0
const ORE_HALO := 1
const ORE_PIPE := 2
const ORE_VEIN := 3
const ORE_PLACER := 4
const ORE_LAYER := 5
const ORE_SCATTER := 6
const AIR_BLOCK := 16                  # the server's block size in voxels (server_block_store.gd BLOCK_SIZE), for the air table

var tiles_dir: String = ""
var tile_size_m: float = 15360.0
var period_m: float = 322560.0
var world_min_m: float = -153600.0
var min_tile: int = -10
var master_seed: int = 0
var tile_count: int = 21
var blocks_generated: int = 0         # blocks made through _generate_block
var generation_usec: int = 0          # time spent on them, summed over threads

var _rules: Dictionary = {}           # tile rules (geology metamorphism)
var _terrain: Dictionary = {}         # tile rules "runtime_terrain"
var _rock_ids: Dictionary = {}
var _resource_ids: Dictionary = {}
var _tiles: Dictionary = {}           # Vector2i -> tile data
var failed_tiles: int = 0              # times a tile file existed but failed to load (a stand-in was used)
var _mutex: Mutex = Mutex.new()
var _prefetching: Dictionary = {}       # Vector2i -> true while a worker thread reads that tile
var _prefetch_tasks = preload("res://src/shared/pool_tasks.gd").new()   # the prefetch tasks, waited for by finish_tasks() at exit
var _loading: Dictionary = {}           # Vector2i -> true while one thread reads that tile in get_tile; the others wait for it
var tile_reads: int = 0                 # tile files read by get_tile (one per tile unless a bad file gave a stand-in)
var tile_load_waits: int = 0            # get_tile calls that waited for another thread's read instead of reading the file again
var _tiles_epoch: int = 0                # forget_tiles count: kept column heights from before are not used
var _heights_kept: Dictionary = {}        # thread id -> [key, plain heights, detailed heights or null] (_heights); each version may carry that thread's lookups at [8]
var _heights_mutex: Mutex = Mutex.new()
var _detail: Array = []               # [FastNoiseLite, amplitude_m, wavelength_m]
var _band: float = 3.0
var _detail_max: float = 0.0          # largest possible detail offset (m)
var _placeholder_depth: float = -200.0
var _cave_max_lod: int = 2
var _ore_max_lod: int = 0
var _limestone: int = 3
var _clay: int = -1
var _loam: int = -1
var _humus: int = -1
var _silt: int = -1
var _alluvium: int = -1
var _mud: int = -1
var _wet_look: PackedByteArray = PackedByteArray()   # water class id -> its wetland look id (Layout.WETLAND_LOOKS), 0 for the rest
var _marble: int = 9
var _granite: int = 5
var _basalt: int = 7


# Lag lane 23 Nov 2026: tile prefetches run on the pool's high-priority threads. As low-priority tasks they shared one thread (of 4 in the cloud)
# with the island resource build (about 6 s at start-up), so the tiles a first join needs were read one after another after it.
func _init() -> void:
	_prefetch_tasks.high_priority = true


# `tables` is a TableSet, `tile_rules` the parsed tile_rules.json.
func setup(settings, tile_rules: Dictionary, tables, tiles_directory: String) -> void:
	tiles_dir = tiles_directory
	master_seed = int(settings.master_seed)
	tile_size_m = float(settings.tile_size_m)
	min_tile = int(settings.min_tile)
	tile_count = int(settings.tiles_x)
	world_min_m = float(min_tile) * tile_size_m
	period_m = float(tile_count) * tile_size_m
	_rules = tile_rules
	_terrain = tile_rules.get("runtime_terrain", {})
	_band = float(_terrain.get("sdf_band_voxels", 3))
	_placeholder_depth = float(_terrain.get("placeholder_depth_m", -200.0))
	_cave_max_lod = cave_carve_lods(int(_terrain.get("cave_max_lod", 2)))
	_ore_max_lod = int(_terrain.get("ore_max_lod", 0))
	var cap_rules: Dictionary = tile_rules.get("ore_cap", {})
	_ore_node_cell = maxf(float(cap_rules.get("node_cell_m", 24.0)), 1.0)
	_ore_node_share = float(cap_rules.get("node_share", 0.04))
	_ore_cap_min = float(cap_rules.get("min_m", 1.5))

	for entry in tables.get_entries("rocks"):
		_rock_ids[str(entry["name"])] = int(entry["id"])

	for entry in tables.get_entries("soils"):
		match str(entry["name"]):
			"clay": _clay = int(entry["id"])
			"loam": _loam = int(entry["id"])
			"forest_humus": _humus = int(entry["id"])
			"silt": _silt = int(entry["id"])
			"alluvium": _alluvium = int(entry["id"])
			"mud": _mud = int(entry["id"])

	for entry in tables.get_entries("resources"):
		_resource_ids[str(entry["name"])] = int(entry["id"])

	_wet_look.resize(256)
	_wet_look.fill(0)

	for entry in tables.get_entries("water_classes"):
		if Layout.WETLAND_LOOKS.has(str(entry["name"])):
			_wet_look[int(entry["id"])] = int(Layout.WETLAND_LOOKS[str(entry["name"])])

	_limestone = _rock_ids["limestone"]
	_marble = _rock_ids["marble"]
	_granite = _rock_ids["granite"]
	_basalt = _rock_ids["basalt"]
	_detail = []
	_detail_max = 0.0
	var octave: int = 0

	for entry in _terrain.get("detail", []):
		var noise: FastNoiseLite = FastNoiseLite.new()
		noise.seed = SeedUtil.purpose_seed(int(settings.master_seed), "terrain_detail", octave)
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.fractal_type = FastNoiseLite.FRACTAL_NONE
		noise.frequency = 1.0 / float(entry["wavelength_m"])
		_detail.append([noise, float(entry["amplitude_m"]), float(entry["wavelength_m"])])
		_detail_max += float(entry["amplitude_m"])
		octave += 1


func _get_used_channels_mask() -> int:
	return Layout.used_channels_mask()


func _generate_block(out_buffer: VoxelBuffer, origin_in_voxels: Vector3i, lod: int) -> void:
	var started: int = Time.get_ticks_usec()
	generate(out_buffer, origin_in_voxels, lod)
	var spent: int = Time.get_ticks_usec() - started

	# Single voxels asked for by voxel tools are not blocks.
	if out_buffer.get_size().x < 2:
		return

	_mutex.lock()
	blocks_generated += 1
	generation_usec += spent
	_mutex.unlock()


# ---------------------------------------------------------------- tiles

func wrap_x(x: float) -> float:
	return world_min_m + fposmod(x - world_min_m, period_m)


func tile_of(x: float, z: float) -> Vector2i:
	return Vector2i(int(floor(wrap_x(x) / tile_size_m)), int(floor(wrap_x(z) / tile_size_m)))


func get_tile(coord: Vector2i):
	# One read per tile (Dave's PC log, 4 Nov 2026: tile (3, 3) was read 11 times at once, once per server worker asking for a block
	# on it, each read 3.2 to 4 s instead of 1.8 s, the server's cores all busy while the client joined). The first caller reads it;
	# the others wait for that read. The read needs no other thread, so waiting cannot deadlock.
	var waited: bool = false
	var data = null

	while true:
		_mutex.lock()
		data = _tiles.get(coord)
		var busy: bool = data == null and _loading.has(coord)

		if data == null and not busy:
			_loading[coord] = true

		if busy and not waited:
			waited = true
			tile_load_waits += 1

		_mutex.unlock()

		if not busy:
			break

		OS.delay_msec(5)

	if data != null:
		return data

	data = _read_tile(coord)
	_mutex.lock()
	_loading.erase(coord)
	_mutex.unlock()
	return data


# get_tile's read (only one thread at a time per tile). A stand-in for a file that would not load is returned but not kept.
func _read_tile(coord: Vector2i):
	var data = null
	_mutex.lock()
	tile_reads += 1
	_mutex.unlock()
	var load_start: int = Time.get_ticks_usec()
	data = DataScript.new()
	var path: String = "%s/tile_%d_%d.tile" % [tiles_dir, coord.x, coord.y]

	if FileAccess.file_exists(path):
		# The tile file is read in several passes; a bake that replaces it in between would
		# mix two versions. Reload until the file is the same before and after the read.
		var error: String = ""

		for attempt in range(4):
			var stamp: int = FileAccess.get_modified_time(path)
			var length: int = _file_length(path)
			data = DataScript.new()
			error = data.load_file(path, coord, tile_size_m, _rules, _rock_ids, _resource_ids)

			if FileAccess.get_modified_time(path) == stamp and _file_length(path) == length:
				break

			error = "%s changed while it was being read" % path
			OS.delay_msec(500)

		if error != "":
			# A tile file that exists but would not load (for example while a bake is
			# rewriting it) gets a stand-in for this call only, so it is read again next
			# time; blocks built from a stand-in are not saved (see failed_tiles).
			push_error("terrain: %s (using a stand-in tile for now; blocks built from it are not saved)" % error)
			data = DataScript.new()
			data.make_placeholder(coord, tile_size_m, _placeholder_depth)
			_mutex.lock()
			failed_tiles += 1
			_mutex.unlock()
			return data
	else:
		data.make_placeholder(coord, tile_size_m, _placeholder_depth)

	# Built here, on the loading worker, before the tile is published: the first near_water() call used to build it under a lock on whichever thread asked first, and when that was
	# the server main thread (the ground scatter's soil read) the join stalled 6 to 8 s (Tyler, 1 Nov 2026).
	var near_start: int = Time.get_ticks_usec()

	if not data.placeholder:
		data.near_water()
		data.build_cave_scatter(func(x: float, z: float) -> float: return _height(data, wrap_x(x), wrap_x(z), 1.0) if Vector2i(int(floor(wrap_x(x) / tile_size_m)), int(floor(wrap_x(z) / tile_size_m))) == data.tile else NAN)   # also here: the server's first scatter cell on the tile built it on the main thread (345 ms)

	print("terrain: tile %s loaded in %d ms (file %d ms, near_water %d ms)" % [str(coord), (Time.get_ticks_usec() - load_start) / 1000, (near_start - load_start) / 1000, (Time.get_ticks_usec() - near_start) / 1000])

	_mutex.lock()

	# Another thread may have loaded it meanwhile; keep the first.
	if _tiles.has(coord):
		data = _tiles[coord]
	else:
		_tiles[coord] = data

	_mutex.unlock()
	return data


# The floor of the cave air at a point (a carved passage or chamber, or a mouth's open cut: tile_terrain_data.cave_floor_under), looked for
# from the point and from 0.9 m under it (a low roof); NAN where the point is not in a cave's air or its tile is not loaded (never loads one).
# surface_height does not know the caves (physical world audit round 6, 23 Nov 2026: a stack dropped in a cave hung 1.1 m over its floor,
# and nothing could be placed in one, "too far above or below the ground"). The server's drops, placing and carts read it. A floor within
# CAVE_UNDER_M of the tile's ground (height_at, no detail noise) is the ground itself, not a cave's, and reads NAN.
const CAVE_UNDER_M := 0.3   # cave_floor_under blends the 1 m voxel grid: its ground crossing lies up to 0.3 m off height_at
const CAVE_PROBE_UP_M := 0.5   # callers look for a spot's cave floor from this far over its foot (server_items, server_carts)


func cave_floor_at(point: Vector3) -> float:
	if not tile_cached(point.x, point.z):
		return NAN

	var data = get_tile(tile_of(point.x, point.z))

	if data == null or data.placeholder or data.caves.is_empty():
		return NAN

	var at: Vector3 = Vector3(wrap_x(point.x), point.y, wrap_x(point.z))
	var floor_y: float = data.cave_floor_under(at)

	if is_nan(floor_y):
		floor_y = data.cave_floor_under(at - Vector3(0.0, 0.9, 0.0))

	if is_nan(floor_y):
		return NAN

	# A floor at the ground's own height is not a cave's: from the open air (or just inside open ground, which the cave SDF counts as air) the
	# search finds the ground without its detail noise, which lies inside a hill where the detail raises it. A cave's floor (a passage, a
	# chamber, a mouth's cut) is carved under that ground.
	if floor_y > float(data.height_at(at.x, at.z)) - CAVE_UNDER_M or floor_y > surface_height(point.x, point.z) - 0.02:
		return NAN

	return floor_y


# Where a loose item let go at `from` comes to rest: straight down through the air to the first ground, by the generated surface (in a cave, the
# cave's floor: cave_floor_at) with the saved digs and fills `edits` ([kind 0 dig / 1 fill, centre, radius], oldest first) laid over it, in order
# (Dave 2026-10-23: mined soil and rocks hung in the air over the hole that was dug under them). Returns the resting height, or NAN when there
# is no ground within 24 m below. terrain_server._floor_below passes the store's edits.
func floor_below(from: Vector3, edits: Array) -> float:
	var ground: float = surface_height(from.x, from.z)

	# In a cave its floor is the ground (round 6: a drop there hung 1.1 m over the floor), from over the surface too: a mouth's open cut lies under
	# the surface, which does not know it (a cart pulled out through the cut rode up onto the surface over it).
	var cave: float = cave_floor_at(from)

	if not is_nan(cave) and cave < ground:
		ground = cave

	var y: float = from.y + 0.05
	var column: Array = []   # only the edits whose sphere reaches this column can touch a point on it (the same test below decides)

	for op in edits:
		var centre: Vector3 = op[1]
		var r: float = float(op[2]) + 0.001

		if (centre.x - from.x) * (centre.x - from.x) + (centre.z - from.z) * (centre.z - from.z) <= r * r:
			column.append(op)

	# Before, every edit of the 24 m column was read at each of the 480 steps. A dug-over spot has hundreds (a town's levelled landing), and a
	# ground edit there asks this for each loose stone and talus chunk round it (Lane A, PR #2758: "step landing" median 41 ms, max 277).
	for step in range(480):   # 0.05 m steps, 24 m
		var p: Vector3 = Vector3(from.x, y, from.z)
		var solid: bool = p.y < ground

		for op in column:
			if p.distance_to(op[1]) <= float(op[2]):
				solid = int(op[0]) == 1

		if solid:
			return y + 0.05

		y -= 0.05

	return NAN


# Is the tile under a world position already in memory? A first look at a tile reads its file (over a second on the main thread).
func tile_cached(x: float, z: float) -> bool:
	var coord: Vector2i = Vector2i(int(floor(wrap_x(x) / tile_size_m)), int(floor(wrap_x(z) / tile_size_m)))
	_mutex.lock()
	var cached: bool = _tiles.has(coord)
	_mutex.unlock()
	return cached


# Reads the tile under a world position on a worker thread so a later surface_height call on the main thread finds it cached.
func prefetch_tile(x: float, z: float) -> void:
	var coord: Vector2i = Vector2i(int(floor(wrap_x(x) / tile_size_m)), int(floor(wrap_x(z) / tile_size_m)))
	_mutex.lock()
	var busy: bool = _tiles.has(coord) or _prefetching.has(coord)

	if not busy:
		_prefetching[coord] = true

	_mutex.unlock()

	if busy:
		return

	var started: bool = _prefetch_tasks.add(func():
		get_tile(coord)
		_mutex.lock()
		_prefetching.erase(coord)
		_mutex.unlock(), "tile prefetch")

	if not started:   # shutting down (finish_tasks): the tile is read when asked for
		_mutex.lock()
		_prefetching.erase(coord)
		_mutex.unlock()


# Waits for the prefetch tasks still running; later prefetches start nothing. The server's _exit_tree, before the engine shuts its worker pool.
func finish_tasks() -> void:
	_prefetch_tasks.finish()


# Prefetches the tile under a position and any neighbour tile within `margin` metres, so main-thread height lookups near a tile edge never read a file.
func prefetch_around(x: float, z: float, margin: float = 2000.0) -> void:
	prefetch_tile(x, z)

	for dx in [-1.0, 0.0, 1.0]:
		for dz in [-1.0, 0.0, 1.0]:
			if dx == 0.0 and dz == 0.0:
				continue

			var nx: float = x + dx * margin
			var nz: float = z + dz * margin
			prefetch_tile(nx, nz)


# Drops every loaded tile so the next use reads the files again (a bake replaced them).
func forget_tiles() -> void:
	_mutex.lock()
	_tiles.clear()
	_tiles_epoch += 1   # the kept column heights (_heights) were read from the old tiles
	_mutex.unlock()
	_open_sea_mutex.lock()
	_open_sea.clear()   # a bake may have added a tile where there was open ocean
	_open_sea_mutex.unlock()
	_heights_mutex.lock()
	_heights_kept.clear()   # and hold the old tiles: let them go now
	_heights_mutex.unlock()


func _file_length(path: String) -> int:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)

	if file == null:
		return -1

	var length: int = file.get_length()
	file.close()
	return length


# ---------------------------------------------------------------- surface

# Ground height at a world position (any position; wraps).
func surface_height(x: float, z: float, lod: int = 0):
	var xw: float = wrap_x(x)
	var zw: float = wrap_x(z)
	var data = get_tile(Vector2i(int(floor(xw / tile_size_m)), int(floor(zw / tile_size_m))))
	return _height(data, xw, zw, float(1 << lod))


# surface_height on a tile already in hand: the same value when the point lies on `data`'s tile, without get_tile's lock (the flora placer
# asks it tens of thousands of times a chunk from many threads at once; the shared lock made 11 threads 6 times slower than 3, David4 15 Nov 2026).
func surface_height_on(data, x: float, z: float) -> float:
	var xw: float = wrap_x(x)
	var zw: float = wrap_x(z)

	if Vector2i(int(floor(xw / tile_size_m)), int(floor(zw / tile_size_m))) == data.tile:
		return _height(data, xw, zw, 1.0)

	return surface_height(x, z)


func _height(data, xw: float, zw: float, spacing: float) -> float:
	return data.height_at(xw, zw) + _detail_at(data, xw, zw, spacing)


# The detail noise added to the interpolated height.
func _detail_at(data, xw: float, zw: float, spacing: float) -> float:
	if _detail.is_empty() or data.placeholder:
		return 0.0

	var dry: float = 1.0 - data.wet_at(xw, zw)

	if dry <= 0.0:
		return 0.0

	var extra: float = 0.0

	for octave in _detail:
		var wavelength: float = octave[2]

		# Detail finer than two voxels would only alias.
		if wavelength < 2.0 * spacing:
			continue

		extra += float(octave[1]) * _wrapped_noise(octave[0], xw, zw, 4.0 * wavelength)

	return extra * dry


# Detail noise (before the water fade) for a grid of columns starting at
# world (x, z), `spacing` apart, made as noise images in one call per
# octave. Empty near the wrap seam, where the column-by-column path does the
# crossfade.
func _detail_grid(x: float, z: float, count_x: int, count_z: int, spacing: float) -> PackedFloat32Array:
	var end: float = world_min_m + period_m
	var reach: float = float(maxi(count_x, count_z)) * spacing

	for octave in _detail:
		var band: float = 4.0 * float(octave[2])

		if x + reach > end - band or z + reach > end - band:
			return PackedFloat32Array()

	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(count_x * count_z)

	for octave in _detail:
		var wavelength: float = octave[2]

		if wavelength < 2.0 * spacing:
			continue

		# A private copy: the offset and frequency are changed per call.
		var noise: FastNoiseLite = (octave[0] as FastNoiseLite).duplicate()
		noise.frequency = spacing / wavelength
		noise.offset = Vector3(x / spacing, z / spacing, 0.0)
		var image: Image = noise.get_image(count_x, count_z, false, false, false)

		if image.get_format() != Image.FORMAT_L8:
			image.convert(Image.FORMAT_L8)

		var bytes: PackedByteArray = image.get_data()
		var amplitude: float = octave[1]

		for n in range(out.size()):
			out[n] += amplitude * (float(bytes[n]) / 127.5 - 1.0)

	return out


# Noise that repeats exactly across the world wrap: inside a band before
# the seam it crossfades with the noise one world width back.
func _wrapped_noise(noise: FastNoiseLite, x: float, z: float, band: float) -> float:
	var end: float = world_min_m + period_m
	var tx: float = clampf((x - (end - band)) / band, 0.0, 1.0)
	var tz: float = clampf((z - (end - band)) / band, 0.0, 1.0)

	if tx == 0.0 and tz == 0.0:
		return noise.get_noise_2d(x, z)

	var cx: float = cos(tx * PI * 0.5)
	var sx: float = sin(tx * PI * 0.5)
	var cz: float = cos(tz * PI * 0.5)
	var sz: float = sin(tz * PI * 0.5)
	var near: float = cx * noise.get_noise_2d(x, z) + sx * noise.get_noise_2d(x - period_m, z)
	var far: float = cx * noise.get_noise_2d(x, z - period_m) + sx * noise.get_noise_2d(x - period_m, z - period_m)
	return cz * near + sz * far


# ---------------------------------------------------------------- blocks

# Open ocean (24 Nov 2026): past the baked tiles there is no tile file and the sea floor is flat (placeholder_depth_m), so a block whose
# columns and their ring all lie on such tiles is the same at every x and z: it depends only on its row and level. The first one made
# is kept and copied for the rest (exact: test_open_ocean.gd). A stand-in for a tile that would not load is never kept.
const OPEN_SEA_KEPT_MAX := 512          # kept sea blocks (rows of seabed and rock under it, every level)
const OPEN_SEA_CHANNELS := [Layout.CHANNEL_SDF, Layout.CHANNEL_ROCK, Layout.CHANNEL_SOIL, Layout.CHANNEL_RESOURCE, Layout.CHANNEL_MATERIAL]   # the channels generate() writes

var _open_sea: Dictionary = {}           # Vector3i(row, level, size) -> VoxelBuffer, under _open_sea_mutex
var _open_sea_mutex: Mutex = Mutex.new()
var open_sea_hits: int = 0


func generate(buffer: VoxelBuffer, origin: Vector3i, lod: int) -> void:
	var size: Vector3i = buffer.get_size()

	if size.x != size.y or size.x != size.z or size.x < 2 or not _open_sea_block(origin, lod, size.x):
		_generate_made(buffer, origin, lod)
		return

	var key: Vector3i = Vector3i(origin.y, lod, size.x)
	_open_sea_mutex.lock()
	var kept: VoxelBuffer = _open_sea.get(key, null)

	if kept != null:
		open_sea_hits += 1

	_open_sea_mutex.unlock()

	if kept != null:
		for channel in OPEN_SEA_CHANNELS:
			buffer.copy_channel_from(kept, channel)

		return

	var failed_before: int = failed_tiles
	_generate_made(buffer, origin, lod)

	if failed_tiles != failed_before or (buffer.is_uniform(Layout.CHANNEL_SDF) and buffer.get_voxel_f(0, 0, 0, Layout.CHANNEL_SDF) > 0.0):
		return   # a tile that would not load, or air (already cheap): not kept

	var copy: VoxelBuffer = VoxelBuffer.new()
	copy.create(size.x, size.y, size.z)

	for channel in OPEN_SEA_CHANNELS:
		copy.set_channel_depth(channel, buffer.get_channel_depth(channel))
		copy.copy_channel_from(buffer, channel)

	_open_sea_mutex.lock()

	if _open_sea.size() < OPEN_SEA_KEPT_MAX:
		_open_sea[key] = copy

	_open_sea_mutex.unlock()


# The block's columns and their one-column ring all lie on tiles with no file (open ocean, not a stand-in for a file that would not load).
func _open_sea_block(origin: Vector3i, lod: int, n: int) -> bool:
	var sf: float = float(1 << lod)

	if float(n + 2) * sf >= tile_size_m:
		return false   # a block this coarse could reach past the next tile, where the four corners would not see a baked tile between them

	var xs: Array = [wrap_x(float(origin.x) - sf), wrap_x(float(origin.x) + float(n) * sf)]
	var zs: Array = [wrap_x(float(origin.z) - sf), wrap_x(float(origin.z) + float(n) * sf)]
	_mutex.lock()

	for x in xs:
		for z in zs:
			var data = _tiles.get(Vector2i(int(floor(x / tile_size_m)), int(floor(z / tile_size_m))), null)

			# Only tiles already read and kept count: a stand-in for a failed read is never kept in _tiles.
			if data == null or not data.placeholder:
				_mutex.unlock()
				return false

	_mutex.unlock()
	return true


func _generate_made(buffer: VoxelBuffer, origin: Vector3i, lod: int) -> void:
	var size: Vector3i = buffer.get_size()
	var s: int = 1 << lod
	var sf: float = float(s)
	var nx: int = size.x
	var ny: int = size.y
	var nz: int = size.z
	var oy: float = float(origin.y)
	var y_top: float = oy + float(ny - 1) * sf

	buffer.fill(0, Layout.CHANNEL_ROCK)
	buffer.fill(0, Layout.CHANNEL_SOIL)
	buffer.fill(0, Layout.CHANNEL_RESOURCE)
	buffer.fill(Layout.MATERIAL_ROCK + Layout.ROCK_SEDIMENT, Layout.CHANNEL_MATERIAL)

	# Heights on the block's columns plus a one-column ring for slopes (_column_heights), with the detail noise only near the surface.
	# (_heights: the same for every block of the column, so the last column's are kept per thread.)
	var columns: Array = _heights(origin, nx, nz, sf, false)
	var h_min: float = columns[6]
	var h_max: float = columns[7]

	# Detail noise only matters near the surface: skip it for blocks well
	# above or below the ground.
	var near_ground: bool = oy - _detail_max <= h_max + 4.0 * _band * sf and y_top + _detail_max >= h_min - 4.0 * _band * sf

	if near_ground and _detail_max > 0.0:
		columns = _heights(origin, nx, nz, sf, true)
		h_min = columns[6]
		h_max = columns[7]

	var wx: PackedFloat32Array = columns[0]
	var wz: PackedFloat32Array = columns[1]
	var row: int = nx + 2
	var hs: PackedFloat32Array = columns[2]
	var column_tile: Array = columns[3]

	# Caves and ore bodies that touch this block.
	var block_box: AABB = AABB(Vector3(float(origin.x), oy, float(origin.z)), Vector3(float(nx - 1), float(ny - 1), float(nz - 1)) * sf)
	var shapes: Array = _cave_shapes(column_tile, block_box, origin, lod) if lod <= _cave_max_lod else []

	# All air above the ground.
	if oy > h_max + _band * sf and shapes.is_empty():
		buffer.fill_f(minf(oy - h_max, 500.0), Layout.CHANNEL_SDF)
		return

	var ore_set: Dictionary = _ores_touching(column_tile, block_box) if lod <= _ore_max_lod else {}
	var has_ore: bool = not ore_set.is_empty() and (not ore_set["shapes"].is_empty() or _any_layers(ore_set))
	var block_bodies: Dictionary = _bodies_touching(column_tile, block_box)
	# Per-column lookups kept with the heights (_column_lookups): the same for every block of the column.
	var kept: Array = _column_lookups(columns)
	var kept_sample: PackedInt32Array = kept[0]
	var kept_cover: PackedFloat64Array = kept[1]
	var kept_offset: PackedFloat64Array = kept[2]
	var kept_soil: PackedInt32Array = kept[3]
	var kept_look: PackedInt32Array = kept[4]
	var kept_has: PackedByteArray = kept[5]   # bit 1 cover, 2 offset, 4 soil, 8 look, 16 sample

	for k in range(nz):
		for i in range(nx):
			var index: int = (k + 1) * row + (i + 1)
			var data = column_tile[index]
			var h: float = hs[index]
			var gx: float = (hs[index + 1] - hs[index - 1]) / (2.0 * sf)
			var gz: float = (hs[index + row] - hs[index - row]) / (2.0 * sf)
			var norm: float = 1.0 / sqrt(1.0 + gx * gx + gz * gz)
			# The band reaches far enough to meet the neighbors' surfaces.
			var reach: float = (_band + maxf(absf(gx), absf(gz))) * sf
			var j_lo: int = clampi(int(ceil((h - reach - oy) / sf)), 0, ny)
			var j_hi: int = clampi(int(floor((h + reach - oy) / sf)) + 1, 0, ny)

			if j_lo > 0:
				buffer.fill_area_f(-reach * norm, Vector3i(i, 0, k), Vector3i(i + 1, j_lo, k + 1), Layout.CHANNEL_SDF)

			if j_hi < ny:
				buffer.fill_area_f(reach * norm, Vector3i(i, j_hi, k), Vector3i(i + 1, ny, k + 1), Layout.CHANNEL_SDF)

			for j in range(j_lo, j_hi):
				buffer.set_voxel_f((oy + float(j) * sf - h) * norm, i, j, k, Layout.CHANNEL_SDF)

			# The ground material of the column's top; the rock fill below
			# replaces it under the cover.
			var sample: int = -1
			var soil_id: int = -1
			var cover_m: float = NAN
			var offset_m: float = NAN

			if lookups_shared and not data.placeholder:
				var has: int = kept_has[index]

				if has & 16 == 0:
					kept_sample[index] = data.nearest(wx[i + 1], wz[k + 1])
					has |= 16

				sample = kept_sample[index]

				# Bedrock up through the block's top: the rock fill below writes every voxel's material,
				# so the surface look is not worked out (the soil is not used either).
				if buried_columns_skipped:
					if has & 1 == 0:
						kept_cover[index] = data.cover_at(wx[i + 1], wz[k + 1])
						has |= 1

					cover_m = kept_cover[index]

					if int(floor((h - cover_m - oy) / sf)) >= ny - 1:
						if has & 2 == 0:
							kept_offset[index] = data.offset_at(wx[i + 1], wz[k + 1])
							has |= 2

						kept_has[index] = has
						offset_m = kept_offset[index]
						_fill_rock_column(buffer, data, block_bodies.get(data.tile, []), i, k, wx[i + 1], wz[k + 1], h, oy, sf, ny, sample, -1, cover_m, offset_m)

						if has_ore:
							_fill_ore_column(buffer, data, ore_set, i, k, wx[i + 1], wz[k + 1], h, oy, sf, ny, origin, sample, cover_m, offset_m)

						continue

				if has & 4 == 0:
					kept_soil[index] = _ground_soil(data, sample, h, wx[i + 1], wz[k + 1])
					has |= 4

				soil_id = kept_soil[index]

				if soil_id <= 0 or h >= oy:
					if has & 1 == 0:
						kept_cover[index] = data.cover_at(wx[i + 1], wz[k + 1])
						has |= 1

					if has & 2 == 0:
						kept_offset[index] = data.offset_at(wx[i + 1], wz[k + 1])
						has |= 2

					cover_m = kept_cover[index]
					offset_m = kept_offset[index]

				if has & 8 == 0:
					kept_look[index] = _wetland_look(data, soil_id, wx[i + 1], wz[k + 1])
					has |= 8

				kept_has[index] = has
				buffer.fill_area(_surface_material_known(data, sample, kept_look[index], cover_m, offset_m, h), Vector3i(i, 0, k), Vector3i(i + 1, ny, k + 1), Layout.CHANNEL_MATERIAL)
			else:
				buffer.fill_area(_surface_material(data, wx[i + 1], wz[k + 1], h), Vector3i(i, 0, k), Vector3i(i + 1, ny, k + 1), Layout.CHANNEL_MATERIAL)

			# Nothing solid in this column of the block.
			if h < oy:
				continue

			_fill_rock_column(buffer, data, block_bodies.get(data.tile, []), i, k, wx[i + 1], wz[k + 1], h, oy, sf, ny, sample, soil_id, cover_m, offset_m)

			if has_ore:
				_fill_ore_column(buffer, data, ore_set, i, k, wx[i + 1], wz[k + 1], h, oy, sf, ny, origin, sample, cover_m, offset_m)

	if not shapes.is_empty():
		_carve_caves(buffer, shapes, origin, sf, size)


# The heights of a block column (origin x and z, size, level), plain or with the detail noise, as _column_heights returns them
# ([6] and [7] the lowest and highest of that version). Every block of a column has the same, and the prebuild and the server make a
# column's blocks one after another, so each thread keeps its last column's (24 Nov 2026: three to four blocks a column, the heights
# and detail noise were a quarter of a block's time). The caller adds only its own thread's lookups at [8] (_column_lookups). Kept only while no tile read failed and the tiles
# were not dropped (forget_tiles), so a stand-in tile or an old tile is never reused.
func _heights(origin: Vector3i, nx: int, nz: int, sf: float, detailed: bool) -> Array:
	var key: Array = [origin.x, origin.z, nx, nz, sf, _tiles_epoch, failed_tiles, heights_gridded]
	var thread: int = OS.get_thread_caller_id()
	_heights_mutex.lock()
	var kept: Array = _heights_kept.get(thread, [])
	_heights_mutex.unlock()

	if kept.is_empty() or kept[0] != key:
		var failed_before: int = failed_tiles
		var plain: Array = _column_heights(origin, nx, nz, sf)
		kept = [key, plain, null]

		if failed_tiles == failed_before:
			_heights_mutex.lock()
			_heights_kept[thread] = kept
			_heights_mutex.unlock()

	if not detailed:
		return kept[1]

	if kept[2] == null:
		var plain: Array = kept[1]
		var copy: Array = plain.duplicate()   # its own heights: the detail is added in place
		copy.resize(8)   # and its own lookups (_column_lookups): the soil depends on the height
		copy[2] = (plain[2] as PackedFloat32Array).duplicate()
		var extremes: Array = _add_detail(copy, nx, nz, sf)
		copy[6] = extremes[0]
		copy[7] = extremes[1]
		kept[2] = copy

	return kept[2]


# The per-column lookups of the heights `columns` (_heights): each column's nearest sample, cover, layer offset, ground soil and wetland
# look depend only on the column and its height, so they are worked out once for all the blocks of a column and kept with its heights
# (24 Nov 2026: the column's ground material was a fifth of a block's time). [sample, cover, offset, soil, look, which are known].
# Each thread keeps its own heights, so only the thread that made them writes these.
func _column_lookups(columns: Array) -> Array:
	if columns.size() > 8:
		return columns[8]

	var count: int = (columns[2] as PackedFloat32Array).size()
	var sample: PackedInt32Array = PackedInt32Array()
	sample.resize(count)
	var cover: PackedFloat64Array = PackedFloat64Array()
	cover.resize(count)
	var offset: PackedFloat64Array = PackedFloat64Array()
	offset.resize(count)
	var soil: PackedInt32Array = PackedInt32Array()
	soil.resize(count)
	var look: PackedInt32Array = PackedInt32Array()
	look.resize(count)
	var has: PackedByteArray = PackedByteArray()
	has.resize(count)
	var lookups: Array = [sample, cover, offset, soil, look, has]
	columns.append(lookups)
	return lookups


# The heights of a block's columns plus a one-column ring for slopes, before the detail noise: [wx, wz, heights, the tile of each
# column, wet_at of each column (when one tile holds them all), that one tile or null, lowest and highest height of the block's own
# columns]. generate() and air_column() share it, so the air table holds exactly the numbers a block is made from.
func _column_heights(origin: Vector3i, nx: int, nz: int, sf: float) -> Array:
	var wx: PackedFloat32Array = PackedFloat32Array()
	var wz: PackedFloat32Array = PackedFloat32Array()
	wx.resize(nx + 2)
	wz.resize(nz + 2)

	for i in range(nx + 2):
		wx[i] = wrap_x(float(origin.x) + float(i - 1) * sf)

	for k in range(nz + 2):
		wz[k] = wrap_x(float(origin.z) + float(k - 1) * sf)

	var row: int = nx + 2
	var hs: PackedFloat32Array = PackedFloat32Array()
	hs.resize(row * (nz + 2))
	var column_tile: Array = []
	column_tile.resize(row * (nz + 2))
	var last_coord: Vector2i = Vector2i(1 << 30, 0)
	var last_data = null
	var h_min: float = INF
	var h_max: float = -INF
	var wet: PackedFloat64Array = PackedFloat64Array()   # wet_at of each column, when one tile holds them all
	var one_tile = null

	if heights_gridded:
		var first: Vector2i = Vector2i(int(floor(wx[0] / tile_size_m)), int(floor(wz[0] / tile_size_m)))

		# Columns that do not cross the world's wrap (rising) and start and end on the same tile all lie on it.
		if wx[row - 1] > wx[0] and wz[nz + 1] > wz[0] and first == Vector2i(int(floor(wx[row - 1] / tile_size_m)), int(floor(wz[nz + 1] / tile_size_m))):
			one_tile = get_tile(first)

			if one_tile.placeholder:
				one_tile = null

	if one_tile != null:
		var inner: PackedFloat64Array = PackedFloat64Array()
		hs = one_tile.heights_grid(wx, wz, wet, inner)
		column_tile.fill(one_tile)
		h_min = inner[0]
		h_max = inner[1]

	for k in range(nz + 2 if one_tile == null else 0):
		var tz: int = int(floor(wz[k] / tile_size_m))

		for i in range(nx + 2):
			var coord: Vector2i = Vector2i(int(floor(wx[i] / tile_size_m)), tz)

			if coord != last_coord:
				last_coord = coord
				last_data = get_tile(coord)

			var index: int = k * row + i
			column_tile[index] = last_data
			var h: float = last_data.height_at(wx[i], wz[k])
			hs[index] = h

			if i > 0 and k > 0 and i <= nx and k <= nz:
				h_min = minf(h_min, h)
				h_max = maxf(h_max, h)

	return [wx, wz, hs, column_tile, wet, one_tile, h_min, h_max]


# Adds the detail noise to the heights _column_heights gave (in place); returns [the new lowest, highest height] of the block's columns.
func _add_detail(columns: Array, nx: int, nz: int, sf: float) -> Array:
	var wx: PackedFloat32Array = columns[0]
	var wz: PackedFloat32Array = columns[1]
	var row: int = nx + 2
	var hs: PackedFloat32Array = columns[2]
	var column_tile: Array = columns[3]
	var wet: PackedFloat64Array = columns[4]
	var one_tile = columns[5]
	var h_min: float = INF
	var h_max: float = -INF

	var grid: PackedFloat32Array = _detail_grid(wx[0], wz[0], row, nz + 2, sf)

	for k in range(nz + 2):
		for i in range(nx + 2):
			var index: int = k * row + i
			var data = column_tile[index]
			var extra: float = 0.0

			if grid.is_empty():
				extra = _detail_at(data, wx[i], wz[k], sf)
			elif not data.placeholder:
				extra = grid[index] * (1.0 - (wet[index] if one_tile != null else data.wet_at(wx[i], wz[k])))

			var h: float = hs[index] + extra
			hs[index] = h

			if i > 0 and k > 0 and i <= nx and k <= nz:
				h_min = minf(h_min, h)
				h_max = maxf(h_max, h)

	columns[2] = hs
	return [h_min, h_max]   # an Array, not a Vector2: these are 64-bit and the air fill uses them exactly


# ---------------------------------------------------------------- air table

const AIR_NONE := 2147483647            # air_column's first row when the column has no air table entry (a tile file that would not load)
const AIR_TALL_M := 1000000.0           # how high the cave check above an air row reaches (everything above counts)


# The air table entry of block column (bx, bz) at this level (Dave 24 Nov 2026: "so we just have to generate the actual land blocks"):
# [first row, highest height, highest height with the detail noise]. Every block of the column from the first row up is one that
# generate() fills as all air (no ground, no cave), and air_fill makes it exactly as generate() would from the two heights alone.
# The rows above are all air too: a higher block is further above the same heights (the near-ground test can only turn the detail
# off further up, where the plain height already lies below), and the cave check covers everything above the first row at once.
func air_column(bx: int, bz: int, lod: int) -> PackedFloat64Array:
	var n: int = AIR_BLOCK
	var sf: float = float(1 << lod)
	var block_m: float = float(n << lod)
	var origin: Vector3i = Vector3i(bx * (n << lod), 0, bz * (n << lod))
	var failed_before: int = failed_tiles
	var columns: Array = _heights(origin, n, n, sf, false)
	var h_plain: float = columns[7]
	var h_detail: float = _heights(origin, n, n, sf, true)[7] if _detail_max > 0.0 else h_plain

	if failed_tiles != failed_before or not is_finite(h_plain) or not is_finite(h_detail):   # a tile that would not load: no entry (seabed past the nine tiles is fine)
		return PackedFloat64Array([AIR_NONE, 0.0, 0.0])

	var first: int = int(floor(minf(h_plain, h_detail) / block_m)) - 1

	while not _air_row(first, lod, h_plain, h_detail):
		first += 1

	if lod <= _cave_max_lod:
		for attempt in range(64):
			var oy: float = float(first * (n << lod))
			var tall: AABB = AABB(Vector3(float(origin.x), oy, float(origin.z)), Vector3(float(n - 1) * sf, AIR_TALL_M, float(n - 1) * sf))
			var shapes: Array = _cave_shapes(columns[3], tall, origin, lod)

			if shapes.is_empty():
				return PackedFloat64Array([first, h_plain, h_detail])

			var top: int = first + 1

			for shape in shapes:
				top = maxi(top, int(ceil((shape[5] as AABB).end.y / block_m)))

			first = top

		return PackedFloat64Array([AIR_NONE, 0.0, 0.0])

	return PackedFloat64Array([first, h_plain, h_detail])


# generate()'s all-air test for a block of row `by` over these heights (without the cave check).
func _air_row(by: int, lod: int, h_plain: float, h_detail: float) -> bool:
	var sf: float = float(1 << lod)
	var oy: float = float(by * (AIR_BLOCK << lod))
	return oy > _air_height(oy, sf, h_plain, h_detail) + _band * sf


# The highest height generate() measures an air block's distance from: with the detail noise when the block is near the ground.
func _air_height(oy: float, sf: float, h_plain: float, h_detail: float) -> float:
	var near_ground: bool = oy - _detail_max <= h_plain + 4.0 * _band * sf
	return h_detail if near_ground and _detail_max > 0.0 else h_plain


# Fills a block of row `by` from its column's air table entry, the same as generate() makes it; false when the entry does not cover it.
func air_fill(buffer: VoxelBuffer, by: int, lod: int, entry: PackedFloat64Array) -> bool:
	if entry.size() != 3 or float(by) < entry[0] or int(entry[0]) == AIR_NONE:
		return false

	var oy: float = float(by * (AIR_BLOCK << lod))
	_fill_air(buffer, minf(oy - _air_height(oy, float(1 << lod), entry[1], entry[2]), 500.0))
	return true


func _fill_air(buffer: VoxelBuffer, distance: float) -> void:
	buffer.fill(0, Layout.CHANNEL_ROCK)
	buffer.fill(0, Layout.CHANNEL_SOIL)
	buffer.fill(0, Layout.CHANNEL_RESOURCE)
	buffer.fill(Layout.MATERIAL_ROCK + Layout.ROCK_SEDIMENT, Layout.CHANNEL_MATERIAL)
	buffer.fill_f(distance, Layout.CHANNEL_SDF)


# True where the soil at the surface sits on a clay subsoil.
func _clay_under(soil: int, moisture: int) -> bool:
	return _clay >= 0 and moisture >= CLAY_UNDER_MOISTURE and (soil == _loam or soil == _humus or soil == _silt or soil == _alluvium)


# The soil of a lake, pond or river cell, chosen by how far the ground lies
# below the water line (owner, 2026-10-19: the baked gravel and silt drew the
# beds and banks grey): mud on the bed, wet clay on the lower bank, alluvium
# near and above the water line. Other cells keep their baked soil.
func _ground_soil(data, sample: int, h: float, x: float, z: float) -> int:
	var soil: int = data.soil[sample]

	if _mud < 0 or data.placeholder:
		return soil

	# Owner (2026-10-21, Tyler's finding): the bank bands followed the 8 m cells (square patches of
	# baked bank soil, stepped mud/clay lines). The water line and the nearness of water are read
	# bilinearly from the four samples around the column and the depth is jittered a little, so the
	# bands run as soft, wandering curves.
	var side: int = data.samples
	var fx: float = clampf((x - data.x0) / data.spacing_m, 0.0, float(side - 1) - 0.001)
	var fz: float = clampf((z - data.z0) / data.spacing_m, 0.0, float(side - 1) - 0.001)
	var i0: int = int(fx)
	var j0: int = int(fz)
	var tx: float = fx - float(i0)
	var tz: float = fz - float(j0)
	var near: PackedByteArray = data.near_water()
	var k0: int = j0 * side + i0

	# No water within a sample of any of the four: the loop below would find no nearness either.
	if dry_soil_shortcut and near[k0] == 0 and near[k0 + 1] == 0 and near[k0 + side] == 0 and near[k0 + side + 1] == 0:
		return soil

	var water_w: float = 0.0
	var level_sum: float = 0.0
	var near_w: float = 0.0

	for c in 4:
		var wgt: float = (tx if (c & 1) == 1 else 1.0 - tx) * (tz if (c & 2) == 2 else 1.0 - tz)
		var k: int = (j0 + (c >> 1)) * side + i0 + (c & 1)
		near_w += wgt * float(near[k])
		var kind: int = data.water_class[k]

		if (kind == 2 or kind == 3) and not is_nan(data.water_surface[k]):
			water_w += wgt
			level_sum += wgt * data.water_surface[k]

	if near_w <= 0.0:
		return soil

	var jitter: float = _value_noise(x / 2.5, z / 2.5)

	if water_w <= 0.02:
		# Dry bank beside the water: grassy, broken up along its edge.
		return _alluvium if near_w > 0.9 * jitter else soil

	var depth: float = level_sum / water_w - h + (jitter - 0.5) * 0.8

	if depth > MUD_DEPTH_M:
		return _mud

	return _clay if depth > BANK_SOIL_M else _alluvium


# The draw material of soil `soil` at (x, z): the wetland look (Layout.MATERIAL_FEN, _BOG, _SWAMP) where the four samples round the column
# are mostly fen, bog or swamp, else the soil itself. The edge wanders with value noise about 3 m across, so a patch does not show the 8 m
# cells. Drawing only: the soil channel keeps the soil (Dave 21 Nov 2026: wetlands "should be readable").
func _wetland_look(data, soil: int, x: float, z: float) -> int:
	if soil <= 0 or data.placeholder or _wet_look.is_empty() or data.water_class.size() != data.samples * data.samples:
		return soil

	var side: int = data.samples
	var fx: float = clampf((x - data.x0) / data.spacing_m, 0.0, float(side - 1) - 0.001)
	var fz: float = clampf((z - data.z0) / data.spacing_m, 0.0, float(side - 1) - 0.001)
	var i0: int = int(fx)
	var j0: int = int(fz)
	var tx: float = fx - float(i0)
	var tz: float = fz - float(j0)
	var total: float = 0.0
	var best_w: float = 0.0
	var best: int = 0

	for c in 4:
		var look: int = _wet_look[data.water_class[(j0 + (c >> 1)) * side + i0 + (c & 1)]]

		if look == 0:
			continue

		var wgt: float = (tx if (c & 1) == 1 else 1.0 - tx) * (tz if (c & 2) == 2 else 1.0 - tz)
		total += wgt

		if wgt > best_w:
			best_w = wgt
			best = look

	if total <= 0.0 or total < WET_EDGE + (_value_noise(x / 3.1 + 17.0, z / 3.1) - 0.5) * WET_EDGE_JITTER:
		return soil

	return best


# Smooth value noise in 0..1 on a unit grid (deterministic, no seed needed for looks).
static func _value_noise(x: float, z: float) -> float:
	var xi: float = floorf(x)
	var zi: float = floorf(z)
	var u: float = x - xi
	var v: float = z - zi
	u = u * u * (3.0 - 2.0 * u)
	v = v * v * (3.0 - 2.0 * v)
	var a: float = _hash01(int(xi), 0, int(zi), 7)
	var b: float = _hash01(int(xi) + 1, 0, int(zi), 7)
	var c: float = _hash01(int(xi), 0, int(zi) + 1, 7)
	var d: float = _hash01(int(xi) + 1, 0, int(zi) + 1, 7)
	return lerpf(lerpf(a, b, u), lerpf(c, d, u), v)


# What the top of a column looks like: its soil, else the rock at the
# bedrock surface (intrusions and vents are not looked at).
func _surface_material(data, x: float, z: float, h: float) -> int:
	if data.placeholder:
		return Layout.MATERIAL_ROCK + Layout.ROCK_SEDIMENT

	var sample: int = data.nearest(x, z)
	var soil: int = _ground_soil(data, sample, h, x, z)

	if soil > 0:
		return _wetland_look(data, soil, x, z)

	var p: int = data.province[sample]
	var depth: float = data.prov_datum[p] + data.offset_at(x, z) - (h - data.cover_at(x, z))
	return Layout.MATERIAL_ROCK + data.layered_rock(p, maxf(depth, 0.0), _limestone, _marble)


# _surface_material from lookups already made for the column (not a placeholder tile): the nearest sample,
# its ground soil, and (needed when there is no soil) the cover and layer offset at the column.
func _surface_material_known(data, sample: int, soil: int, cover_m: float, offset_m: float, h: float) -> int:
	if soil > 0:
		return soil

	var p: int = data.province[sample]
	var depth: float = data.prov_datum[p] + offset_m - (h - cover_m)
	return Layout.MATERIAL_ROCK + data.layered_rock(p, maxf(depth, 0.0), _limestone, _marble)


# Rock and soil of one column: cover on top, layered bedrock below, then
# the bodies that cut through the layers.
func _fill_rock_column(buffer: VoxelBuffer, data, bodies: Array, i: int, k: int, x: float, z: float, h: float, oy: float, sf: float, ny: int, known_sample: int = -1, known_soil: int = -1, known_cover: float = NAN, known_offset: float = NAN) -> void:
	var j_surface: int = mini(int(floor((h - oy) / sf)), ny - 1)

	if data.placeholder:
		buffer.fill_area(Layout.ROCK_SEDIMENT, Vector3i(i, 0, k), Vector3i(i + 1, j_surface + 1, k + 1), Layout.CHANNEL_ROCK)
		return

	# Ground material below the cover is the rock itself, so cave walls and
	# dug holes show their stone (the cover band keeps the surface material).

	var cover_m: float = known_cover if not is_nan(known_cover) else data.cover_at(x, z)
	var yb: float = h - cover_m
	var j_bed: int = mini(int(floor((yb - oy) / sf)), ny - 1)
	var sample: int = known_sample if known_sample >= 0 else data.nearest(x, z)

	if j_surface > j_bed:
		var lo: int = maxi(j_bed + 1, 0)
		var soil: int = known_soil if known_soil >= 0 else _ground_soil(data, sample, h, x, z)
		buffer.fill_area(Layout.ROCK_SEDIMENT, Vector3i(i, lo, k), Vector3i(i + 1, j_surface + 1, k + 1), Layout.CHANNEL_ROCK)
		buffer.fill_area(soil, Vector3i(i, lo, k), Vector3i(i + 1, j_surface + 1, k + 1), Layout.CHANNEL_SOIL)

		# Wet lowland loam, humus, silt and alluvium lies on clay: a topsoil
		# layer on the surface and clay below it (owner, 2026-10-17).
		if _clay_under(soil, data.moisture[sample]):
			var j_clay: int = mini(int(floor((h - TOPSOIL_M - oy) / sf)), j_surface)

			if j_clay >= lo:
				buffer.fill_area(_clay, Vector3i(i, lo, k), Vector3i(i + 1, j_clay + 1, k + 1), Layout.CHANNEL_SOIL)
				buffer.fill_area(_clay, Vector3i(i, lo, k), Vector3i(i + 1, j_clay + 1, k + 1), Layout.CHANNEL_MATERIAL)

	if j_bed < 0:
		return

	var p: int = data.province[sample]
	var top: float = data.prov_datum[p] + (known_offset if not is_nan(known_offset) else data.offset_at(x, z))
	var j: int = j_bed

	while j >= 0:
		var y: float = oy + float(j) * sf
		var depth: float = top - y
		var rock: int = data.layered_rock(p, depth, _limestone, _marble)
		var step: float = data.next_boundary(p, depth)
		var count: int = j + 1 if step == INF else clampi(int(ceil(step / sf)), 1, j + 1)
		buffer.fill_area(rock, Vector3i(i, j - count + 1, k), Vector3i(i + 1, j + 1, k + 1), Layout.CHANNEL_ROCK)
		buffer.fill_area(Layout.MATERIAL_ROCK + rock, Vector3i(i, j - count + 1, k), Vector3i(i + 1, j + 1, k + 1), Layout.CHANNEL_MATERIAL)
		j -= count

	var point: Vector2 = Vector2(x, z)

	if bodies_prepared:
		_fill_bodies(buffer, bodies, point, yb, i, k, oy, sf, ny)
		return

	for body in bodies:
		if not body["rect"].has_point(point):
			continue

		if int(body["kind"]) == 1:
			if point.distance_squared_to(body["center"]) <= float(body["radius"]) * float(body["radius"]):
				_fill_run(buffer, _basalt, float(body["bottom"]), minf(float(body["top"]), yb), i, k, oy, sf, ny, Layout.CHANNEL_ROCK)
				_fill_run(buffer, Layout.MATERIAL_ROCK + _basalt, float(body["bottom"]), minf(float(body["top"]), yb), i, k, oy, sf, ny, Layout.CHANNEL_MATERIAL)

			continue

		var local: Vector2 = (point - body["center"]).rotated(-float(body["angle"]))
		var q: float = pow(local.x / float(body["ra"]), 2.0) + pow(local.y / float(body["rb"]), 2.0)

		if q <= 1.0:
			_fill_run(buffer, _granite, float(body["bottom"]), minf(float(body["top"]) - float(body["roof_drop"]) * q, yb), i, k, oy, sf, ny, Layout.CHANNEL_ROCK)
			_fill_run(buffer, Layout.MATERIAL_ROCK + _granite, float(body["bottom"]), minf(float(body["top"]) - float(body["roof_drop"]) * q, yb), i, k, oy, sf, ny, Layout.CHANNEL_MATERIAL)
			continue

		var outer_a: float = float(body["ra"]) + float(body["aureole"])
		var outer_b: float = float(body["rb"]) + float(body["aureole"])

		if pow(local.x / outer_a, 2.0) + pow(local.y / outer_b, 2.0) > 1.0:
			continue

		# Contact aureole: limestone turns to marble.
		var lo: int = maxi(int(ceil((float(body["bottom"]) - oy) / sf)), 0)
		var hi: int = mini(int(floor((minf(float(body["aureole_top"]), yb) - oy) / sf)), ny - 1)

		for jj in range(lo, hi + 1):
			if buffer.get_voxel(i, jj, k, Layout.CHANNEL_ROCK) == _limestone:
				buffer.set_voxel(_marble, i, jj, k, Layout.CHANNEL_ROCK)
				buffer.set_voxel(Layout.MATERIAL_ROCK + _marble, i, jj, k, Layout.CHANNEL_MATERIAL)


# The intrusions, vents and pipes over one column, from _prepared_body arrays: the same voxels as the
# dictionary loop it replaced, with the keys read once per block and each run's range worked out once
# for both channels.
func _fill_bodies(buffer: VoxelBuffer, bodies: Array, point: Vector2, yb: float, i: int, k: int, oy: float, sf: float, ny: int) -> void:
	for body in bodies:
		if not body[B_RECT].has_point(point):
			continue

		if body[B_KIND] == 1:
			if point.distance_squared_to(body[B_CENTER]) <= body[B_RADIUS] * body[B_RADIUS]:
				_fill_rock_run(buffer, _basalt, body[B_BOTTOM], minf(body[B_TOP], yb), i, k, oy, sf, ny)

			continue

		var local: Vector2 = (point - body[B_CENTER]).rotated(body[B_NEG_ANGLE])
		var q: float = pow(local.x / body[B_RA], 2.0) + pow(local.y / body[B_RB], 2.0)

		if q <= 1.0:
			_fill_rock_run(buffer, _granite, body[B_BOTTOM], minf(body[B_TOP] - body[B_ROOF_DROP] * q, yb), i, k, oy, sf, ny)
			continue

		if pow(local.x / body[B_OUTER_A], 2.0) + pow(local.y / body[B_OUTER_B], 2.0) > 1.0:
			continue

		# Contact aureole: limestone turns to marble.
		var lo: int = maxi(int(ceil((body[B_BOTTOM] - oy) / sf)), 0)
		var hi: int = mini(int(floor((minf(body[B_AUREOLE_TOP], yb) - oy) / sf)), ny - 1)

		for jj in range(lo, hi + 1):
			if buffer.get_voxel(i, jj, k, Layout.CHANNEL_ROCK) == _limestone:
				buffer.set_voxel(_marble, i, jj, k, Layout.CHANNEL_ROCK)
				buffer.set_voxel(Layout.MATERIAL_ROCK + _marble, i, jj, k, Layout.CHANNEL_MATERIAL)


# A rock between two heights in one column: the rock id and its material, the range worked out once.
func _fill_rock_run(buffer: VoxelBuffer, rock: int, y_lo: float, y_hi: float, i: int, k: int, oy: float, sf: float, ny: int) -> void:
	var lo: int = maxi(int(ceil((y_lo - oy) / sf)), 0)
	var hi: int = mini(int(floor((y_hi - oy) / sf)), ny - 1)

	if hi >= lo:
		buffer.fill_area(rock, Vector3i(i, lo, k), Vector3i(i + 1, hi + 1, k + 1), Layout.CHANNEL_ROCK)
		buffer.fill_area(Layout.MATERIAL_ROCK + rock, Vector3i(i, lo, k), Vector3i(i + 1, hi + 1, k + 1), Layout.CHANNEL_MATERIAL)



# Cold generation speed (owner queue, 2026-10-21): off, bodies buried under a block are tested anyway
# (the reference run of test_generation_speed.gd, which checks the output is byte identical).
var buried_bodies_skipped: bool = true
var ore_columns_skipped: bool = true
var bodies_prepared: bool = true
var ores_prepared: bool = true        # a layer ore's numbers are read out of its entry once per block, not once per column
var _ore_node_cell: float = 24.0        # tile_rules ore_cap, read once in setup (_fill_ore_column)
var _ore_node_share: float = 0.04
var _ore_cap_min: float = 1.5
var lookups_shared: bool = true       # a column's cover, layer offset, nearest sample and ground soil are read once, not once per fill step
var buried_columns_skipped: bool = true   # a column whose bedrock reaches the block's top gets no surface look (the rock fill writes all its material)
var heights_gridded: bool = true      # a block on one tile reads its heights through heights_grid (indices and weights once per row and column)
var dry_soil_shortcut: bool = true    # a column with no water near its four samples keeps its baked soil without the bank loop

# A body's numbers read once for the block as an array (indices B_*): the per-column loop in
# _fill_rock_column was reading a dozen dictionary keys per column and body.
const B_RECT := 0
const B_KIND := 1
const B_CENTER := 2
const B_NEG_ANGLE := 3
const B_RA := 4
const B_RB := 5
const B_BOTTOM := 6
const B_TOP := 7
const B_ROOF_DROP := 8
const B_AUREOLE_TOP := 9
const B_OUTER_A := 10
const B_OUTER_B := 11
const B_RADIUS := 12


static func _prepared_body(body: Dictionary) -> Array:
	if int(body["kind"]) == 1:
		return [body["rect"], 1, body["center"], 0.0, 0.0, 0.0, float(body["bottom"]), float(body["top"]), 0.0, 0.0, 0.0, 0.0, float(body["radius"])]

	return [
		body["rect"], 0, body["center"], -float(body["angle"]), float(body["ra"]), float(body["rb"]), float(body["bottom"]),
		float(body["top"]), float(body["roof_drop"]), float(body["aureole_top"]), float(body["ra"]) + float(body["aureole"]),
		float(body["rb"]) + float(body["aureole"]), 0.0,
	]



# Intrusions, vents and pipes whose bounds touch the block, per tile.
func _bodies_touching(column_tile: Array, box: AABB) -> Dictionary:
	var out: Dictionary = {}
	var rect: Rect2 = Rect2(Vector2(box.position.x, box.position.z), Vector2(box.size.x, box.size.z))
	var shift: Vector2 = Vector2(wrap_x(rect.position.x) - rect.position.x, wrap_x(rect.position.y) - rect.position.y)
	var local_rect: Rect2 = Rect2(rect.position + shift, rect.size)

	for data in column_tile:
		if data == null or data.placeholder or out.has(data.tile):
			continue

		var list: Array = []

		for body in data.bodies:
			if body["rect"].intersects(local_rect, true) and float(body["bottom"]) <= box.end.y:
				# A body whose top (its aureole's top for an intrusion) is under the block's bottom
				# changes no voxel in it: left out, the columns of a surface block do not test it.
				if buried_bodies_skipped and maxf(float(body["top"]), float(body.get("aureole_top", -INF))) < box.position.y:
					continue

				list.append(_prepared_body(body) if bodies_prepared else body)

		out[data.tile] = list

	return out


static func _any_layers(ore_set: Dictionary) -> bool:
	for by_province in ore_set["layers"].values():
		if not by_province.is_empty():
			return true

	return false


# Fills voxels with y in [y_lo, y_hi] of one column.
static func _fill_run(buffer: VoxelBuffer, value: int, y_lo: float, y_hi: float, i: int, k: int, oy: float, sf: float, ny: int, channel: int) -> void:
	var lo: int = maxi(int(ceil((y_lo - oy) / sf)), 0)
	var hi: int = mini(int(floor((y_hi - oy) / sf)), ny - 1)

	if hi >= lo:
		buffer.fill_area(value, Vector3i(i, lo, k), Vector3i(i + 1, hi + 1, k + 1), channel)


# Ore bodies that can touch the block: {"shapes": [[tile data, ore], ...],
# "layers": {tile coord: {province index: [ore, ...]}}}. Layer and scatter
# bodies are looked up by the province under each column.
func _ores_touching(column_tile: Array, box: AABB) -> Dictionary:
	var seen: Dictionary = {}
	var shapes: Array = []
	var layers: Dictionary = {}
	var rect: Rect2 = Rect2(Vector2(box.position.x, box.position.z), Vector2(box.size.x, box.size.z))

	for data in column_tile:
		if data == null or data.placeholder or seen.has(data.tile):
			continue

		seen[data.tile] = true
		# The block may sit one world width away from the tile's own coordinates.
		var shift: Vector2 = Vector2(wrap_x(rect.position.x) - rect.position.x, wrap_x(rect.position.y) - rect.position.y)
		var local_rect: Rect2 = Rect2(rect.position + shift, rect.size)
		var by_province: Dictionary = {}

		for ore in data.ores:
			if not ore["rect"].intersects(local_rect, true):
				continue

			if float(ore["y_max"]) < box.position.y or float(ore["y_min"]) > box.end.y:
				continue

			if int(ore["code"]) >= ORE_LAYER:
				var p: int = int(ore["province_index"])

				if not by_province.has(p):
					by_province[p] = []

				by_province[p].append(_prepared_layer(ore) if ores_prepared else ore)
			else:
				shapes.append([data, ore])

		layers[data.tile] = by_province

	return {"shapes": shapes, "layers": layers}


# Ore runs of one column. Ore only replaces solid voxels.
func _fill_ore_column(buffer: VoxelBuffer, data, ore_set: Dictionary, i: int, k: int, x: float, z: float, h_ground: float, oy: float, sf: float, ny: int, origin: Vector3i, known_sample: int = -1, known_cover: float = NAN, known_offset: float = NAN) -> void:
	var point: Vector2 = Vector2(x, z)

	# Cold generation speed (owner queue, 2026-10-21): most columns of an ore block have no ore of any
	# kind in them (no shape's outline over the column, no layer ore in its province), and then
	# nothing below writes a voxel, so the cover and node work is skipped.
	if ore_columns_skipped:
		var touched: bool = false

		for pair in ore_set["shapes"]:
			if pair[0] == data and pair[1]["rect"].has_point(point):
				touched = true
				break

		if not touched:
			var layers_here: Dictionary = ore_set["layers"].get(data.tile, {})

			if layers_here.is_empty() or not layers_here.has(data.province[known_sample if known_sample >= 0 else data.nearest(x, z)]):
				return

	# Owner (2026-10-20): ore under soil stays hidden. Where loose cover (dirt, mud, humus) lies
	# over the rock, ore stops a cap below the surface (at least ore_cap.min_m, and the full
	# cover); bare rock keeps its ore showing, and in a small hashed share of small cells
	# (ore_cap.node_share) the ore is left exposed as a node, its top voxels turned to rock so
	# what is seen matches the label.
	var cover: float = known_cover if not is_nan(known_cover) else data.cover_at(x, z)
	var node_cell: float = _ore_node_cell
	var exposed: bool = cover <= 0.0 or _hash01(int(floor(x / node_cell)), 0, int(floor(z / node_cell)), 7121) < _ore_node_share
	var h: float = h_ground

	if not exposed:
		h = h_ground - maxf(maxf(cover, _ore_cap_min), sf)

	for pair in ore_set["shapes"]:
		if pair[0] != data:
			continue

		var ore: Dictionary = pair[1]

		if not ore["rect"].has_point(point):
			continue

		var id: int = ore["resource_id"]
		var code: int = ore["code"]

		if code == ORE_LENS:
			var center: Vector2 = Vector2(float(ore["center"][0]), float(ore["center"][2]))
			var local: Vector2 = (point - center).rotated(-float(ore["angle"]))
			var q: float = pow(local.x / float(ore["radius_a_m"]), 2.0) + pow(local.y / float(ore["radius_b_m"]), 2.0)

			if q < 1.0:
				var half: float = 0.5 * float(ore["thickness_m"]) * sqrt(1.0 - q)
				_fill_run(buffer, id, float(ore["center"][1]) - half, minf(float(ore["center"][1]) + half, h), i, k, oy, sf, ny, Layout.CHANNEL_RESOURCE)
		elif code == ORE_HALO:
			# A dome-shaped shell over its feature: the top drops by the
			# thickness at the rim (as the baked outcrop check assumes).
			var center: Vector2 = Vector2(float(ore["center"][0]), float(ore["center"][1]))
			var local: Vector2 = (point - center).rotated(-float(ore.get("angle", 0.0)))
			var q: float = pow(local.x / float(ore["radius_a_m"]), 2.0) + pow(local.y / float(ore["radius_b_m"]), 2.0)

			if q < 1.0:
				var thickness: float = float(ore["thickness_m"])
				var top: float = float(ore["top_y"]) - thickness * q
				_fill_run(buffer, id, top - thickness, minf(top, h), i, k, oy, sf, ny, Layout.CHANNEL_RESOURCE)
		elif code == ORE_PIPE:
			var center: Vector2 = Vector2(float(ore["center"][0]), float(ore["center"][1]))

			if point.distance_to(center) <= float(ore["radius_m"]):
				_fill_run(buffer, id, float(ore["bottom_y"]), minf(float(ore["top_y"]), h), i, k, oy, sf, ny, Layout.CHANNEL_RESOURCE)
		elif code == ORE_VEIN:
			_vein_column(buffer, ore, id, point, h, i, k, oy, sf, ny)
		elif code == ORE_PLACER:
			var polyline: PackedVector2Array = ore["polyline"]
			var width: float = float(ore.get("width_m", 4.0))

			for n in range(polyline.size() - 1):
				if Geometry2D.get_closest_point_to_segment(point, polyline[n], polyline[n + 1]).distance_to(point) <= 0.5 * width:
					_fill_run(buffer, id, h_ground - float(ore.get("thickness_m", 1.0)), h_ground, i, k, oy, sf, ny, Layout.CHANNEL_RESOURCE)
					break

	# An exposed node on covered ground: the ore's top voxels turn to rock (the host rock
	# below the cover), so the ground shows an outcrop instead of grass over ore.
	if exposed and cover > 0.0:
		var j_top: int = mini(int(floor((h_ground - oy) / sf)), ny - 1)

		if j_top >= 0 and buffer.get_voxel(i, j_top, k, Layout.CHANNEL_RESOURCE) > 0:
			var j_bed: int = clampi(int(floor((h_ground - cover - oy) / sf)), 0, ny - 1)
			var host_rock: int = buffer.get_voxel(i, j_bed, k, Layout.CHANNEL_ROCK)
			buffer.fill_area(Layout.MATERIAL_ROCK + host_rock, Vector3i(i, maxi(j_bed, 0), k), Vector3i(i + 1, j_top + 1, k + 1), Layout.CHANNEL_MATERIAL)

	var by_province: Dictionary = ore_set["layers"].get(data.tile, {})

	if by_province.is_empty():
		return

	var p: int = data.province[known_sample if known_sample >= 0 else data.nearest(x, z)]

	if not by_province.has(p):
		return

	var top: float = data.prov_datum[p] + (known_offset if not is_nan(known_offset) else data.offset_at(x, z))
	var yb: float = h_ground - cover

	for ore in by_province[p]:
		_layer_column(buffer, ore if ores_prepared else _prepared_layer(ore), top, yb, i, k, oy, sf, ny, origin)


# A steep sheet along a fault trace: at height y the sheet sits
# (top - y) / tan(dip) away from the trace on its dip side.
func _vein_column(buffer: VoxelBuffer, ore: Dictionary, id: int, point: Vector2, h: float, i: int, k: int, oy: float, sf: float, ny: int) -> void:
	var a: Vector2 = Vector2(float(ore["points"][0][0]), float(ore["points"][0][1]))
	var b: Vector2 = Vector2(float(ore["points"][1][0]), float(ore["points"][1][1]))
	var along: Vector2 = b - a
	var length: float = along.length()

	if length <= 0.0:
		return

	along /= length
	var t: float = (point - a).dot(along)

	if t < 0.0 or t > length:
		return

	var normal: Vector2 = Vector2(-along.y, along.x) * float(ore["dip_side"])
	var d: float = (point - a).dot(normal)
	var slope: float = tan(deg_to_rad(float(ore["dip_deg"])))
	var half: float = 0.5 * maxf(float(ore["width_m"]), sf)
	# offset(y) = (top - y) / slope must lie in [d - half, d + half].
	var top: float = float(ore["top_y"])
	var y_hi: float = top - (d - half) * slope
	var y_lo: float = top - (d + half) * slope
	_fill_run(buffer, id, maxf(y_lo, float(ore["bottom_y"])), minf(minf(y_hi, top), h), i, k, oy, sf, ny, Layout.CHANNEL_RESOURCE)


# A layer or scatter ore's numbers, read out of its entry once (_ores_touching, per block): [resource id, cycle, depth below the datum, thickness,
# repeat to, scatter, host rock or -1, density, local id (scatter only)].
static func _prepared_layer(ore: Dictionary) -> Array:
	var id: int = ore["resource_id"]
	var scatter: bool = int(ore["code"]) == ORE_SCATTER
	return [
		id, float(ore["cycle_m"]), float(ore["depth_below_datum_m"]), float(ore["thickness_m"]), float(ore["repeat_to_m"]),
		scatter, int(ore.get("host_id", -1)), float(ore.get("density", 1.0)), int(ore["local_id"]) if scatter else 0,
	]


# A band at a fixed depth in every layer cycle of one province (coal seams,
# salt layers), or a thin random scatter in such a band (gems in their
# host rock). `top` is the province datum plus the layer offset here, `yb`
# the bedrock surface.
func _layer_column(buffer: VoxelBuffer, ore: Array, top: float, yb: float, i: int, k: int, oy: float, sf: float, ny: int, origin: Vector3i) -> void:
	var id: int = ore[0]
	var cycle: float = ore[1]
	var start: float = ore[2]
	var thickness: float = ore[3]
	var repeat_to: float = ore[4]
	var scatter: bool = ore[5]
	var host: int = ore[6]
	var density: float = ore[7]
	var salt: int = ore[8]
	var block_top: float = oy + float(ny - 1) * sf
	# Cycles whose band can reach this block.
	var first: int = maxi(int(floor((top - block_top - start - thickness) / cycle)), 0)
	var last: int = int(floor((top - oy - start) / cycle))

	for n in range(first, last + 1):
		var depth_top: float = start + float(n) * cycle

		if depth_top >= repeat_to:
			break

		var y_hi: float = minf(top - depth_top, yb)
		var y_lo: float = top - depth_top - thickness

		if not scatter:
			_fill_run(buffer, id, y_lo, y_hi, i, k, oy, sf, ny, Layout.CHANNEL_RESOURCE)
			continue

		var lo: int = maxi(int(ceil((y_lo - oy) / sf)), 0)
		var hi: int = mini(int(floor((y_hi - oy) / sf)), ny - 1)

		for j in range(lo, hi + 1):
			if host >= 0 and buffer.get_voxel(i, j, k, Layout.CHANNEL_ROCK) != host:
				continue

			if _hash01(origin.x + i, origin.y + j, origin.z + k, salt) < density:
				buffer.set_voxel(id, i, j, k, Layout.CHANNEL_RESOURCE)


static func _hash01(x: int, y: int, z: int, salt: int) -> float:
	var v: int = (x * 73856093) ^ (y * 19349663) ^ (z * 83492791) ^ (salt * 2654435761)
	v = (v ^ (v >> 13)) * 1274126177
	v = v ^ (v >> 16)
	return float(v & 0xffffff) / 16777216.0


# ---------------------------------------------------------------- caves

# Cave shapes (capsules and chambers) whose boxes touch the block, moved
# into the block's own coordinates when it sits across the wrap.
#
# BUG-007 (Dave's QA list, 3 Nov 2026: "large triangular, wall-like polygons with abrupt edges and inconsistent textures intersect cave tunnels;
# player can walk through them"): a passage narrower than the coarse voxels fell between their samples, so at LOD 2 (4 m voxels) a 2.8 m side passage
# was solid rock while LOD 0 and 1 had it open, and the seam between the two levels drew a wall across the tunnel. At a coarse level every passage and
# chamber is carved at least CAVE_MIN_VOXELS voxels in radius (and tall), so it stays open at every level that carves caves; LOD 0 keeps the exact shape.
const CAVE_MIN_VOXELS := 0.9


# The last level that carves caves: the rule's cave_max_lod, but never fewer than the levels that have collision (fake cave wall, Dave's bug list, 7 Nov
# 2026: collision was made at LOD 0 to 3 while caves were carved only to LOD 2, so an LOD 3 block over a cave, shown while the finer blocks load after a
# fast run or a teleport, was solid rock to see and to touch). docs/design/cave_lod_carving_design.md.
static func cave_carve_lods(rule_max_lod: int) -> int:
	return maxi(rule_max_lod, Layout.COLLISION_LODS - 1)


static func cave_radius(radius_m: float, lod: int) -> float:
	return radius_m if lod <= 0 else maxf(radius_m, CAVE_MIN_VOXELS * float(1 << lod))


# The widened shape never comes nearer the ground than half a coarse voxel (Sonny 4 Nov 2026: a wider carve near a cave mouth would dent the
# hillside, seen from far). The roof of a passage is its middle line plus its height, so the height grows only into the rock between that roof and
# the lowest ground over the passage; at the widened sides the passage is only as high as its middle line, so it widens wherever the ground beside
# it stays above that. Where there is no room a shape keeps its own size.
static func cave_room(data, ends: Array, rw: float, rh: float, lod: int) -> Vector2:
	if lod <= 0:
		return Vector2(rw, rh)

	var want_w: float = cave_radius(rw, lod)
	var want_h: float = cave_radius(rh, lod)
	var margin: float = 0.5 * float(1 << lod)
	var over: float = INF
	var beside: float = INF
	var top: float = -INF

	# Along a passage the ground is read every 8 m or less (Sonny's review: a gully between the two ends would otherwise go unseen).
	var points: Array = ends.duplicate()

	if ends.size() == 2:
		var a: Vector3 = ends[0]
		var b: Vector3 = ends[1]
		var steps: int = maxi(2, ceili(a.distance_to(b) / 8.0))

		for n in range(1, steps):
			points.append(a.lerp(b, float(n) / float(steps)))

	for end in points:
		var p: Vector3 = end
		top = maxf(top, p.y)

		for offset in [Vector2.ZERO, Vector2(rw, 0.0), Vector2(-rw, 0.0), Vector2(0.0, rw), Vector2(0.0, -rw)]:
			over = minf(over, data.height_at(p.x + offset.x, p.z + offset.y))

		for offset in [Vector2(want_w, 0.0), Vector2(-want_w, 0.0), Vector2(0.0, want_w), Vector2(0.0, -want_w)]:
			beside = minf(beside, data.height_at(p.x + offset.x, p.z + offset.y))

	var h: float = clampf(over - top - margin, rh, want_h)
	var w: float = want_w if beside > top + margin else rw
	return Vector2(w, h)


func _cave_shapes(column_tile: Array, box: AABB, origin: Vector3i, lod: int) -> Array:
	var seen: Dictionary = {}
	var out: Array = []
	var shift: Vector3 = Vector3(wrap_x(float(origin.x)) - float(origin.x), 0.0, wrap_x(float(origin.z)) - float(origin.z))
	var local_box: AABB = AABB(box.position + shift, box.size)
	var widen: float = cave_radius(0.0, lod)       # how much a coarse level may widen a shape: its boxes grow by as much

	for data in column_tile:
		if data == null or data.placeholder or seen.has(data.tile):
			continue

		seen[data.tile] = true

		for cave in data.caves:
			if not cave["aabb"].grow(widen).intersects(local_box):
				continue

			for capsule in cave["capsules"]:
				var capsule_box: AABB = capsule["aabb"].grow(widen)

				if capsule_box.intersects(local_box):
					var size: Vector2 = cave_room(data, [capsule["a"], capsule["b"]], float(capsule["rw"]), float(capsule["rh"]), lod)
					out.append([0, capsule["a"] - shift, capsule["b"] - shift, size.x, size.y, AABB(capsule_box.position - shift, capsule_box.size)])

			for chamber in cave["chambers"]:
				var chamber_box: AABB = chamber["aabb"].grow(widen)

				if chamber_box.intersects(local_box):
					var size: Vector2 = cave_room(data, [chamber["center"]], float(chamber["r"]), float(chamber["rh"]), lod)
					out.append([1, chamber["center"] - shift, Vector3.ZERO, size.x, size.y, AABB(chamber_box.position - shift, chamber_box.size)])

	return out


func _carve_caves(buffer: VoxelBuffer, shapes: Array, origin: Vector3i, sf: float, size: Vector3i) -> void:
	var o: Vector3 = Vector3(origin)

	for shape in shapes:
		var box: AABB = shape[5]
		var i0: int = maxi(int(ceil((box.position.x - o.x) / sf)), 0)
		var i1: int = mini(int(floor((box.end.x - o.x) / sf)), size.x - 1)
		var j0: int = maxi(int(ceil((box.position.y - o.y) / sf)), 0)
		var j1: int = mini(int(floor((box.end.y - o.y) / sf)), size.y - 1)
		var k0: int = maxi(int(ceil((box.position.z - o.z) / sf)), 0)
		var k1: int = mini(int(floor((box.end.z - o.z) / sf)), size.z - 1)
		var rw: float = shape[3]
		var squash: float = rw / maxf(float(shape[4]), 0.1)
		var a: Vector3 = shape[1]
		var b: Vector3 = shape[2]
		a.y *= squash
		b.y *= squash

		for k in range(k0, k1 + 1):
			for i in range(i0, i1 + 1):
				for j in range(j0, j1 + 1):
					var p: Vector3 = Vector3(o.x + float(i) * sf, (o.y + float(j) * sf) * squash, o.z + float(k) * sf)
					var d: float

					if int(shape[0]) == 0:
						d = p.distance_to(Geometry3D.get_closest_point_to_segment(p, a, b)) - rw
					else:
						d = p.distance_to(a) - rw

					if d >= 2.0 * sf:
						continue

					var current: float = buffer.get_voxel_f(i, j, k, Layout.CHANNEL_SDF)

					if -d > current:
						buffer.set_voxel_f(-d, i, j, k, Layout.CHANNEL_SDF)

					if d < 0.0:
						buffer.set_voxel(0, i, j, k, Layout.CHANNEL_ROCK)
						buffer.set_voxel(0, i, j, k, Layout.CHANNEL_SOIL)
						buffer.set_voxel(0, i, j, k, Layout.CHANNEL_RESOURCE)
