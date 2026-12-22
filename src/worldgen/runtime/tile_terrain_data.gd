extends RefCounted

# One tile file loaded for the runtime terrain generator (plan step 14).
#
# Holds the maps the voxel generator reads (height, cover, province, layer
# offset, soil, water class) and the flora placer reads (biome, moisture)
# decoded into memory, and the lists (provinces,
# features, ore bodies, caves) turned into flat arrays with bounds, so a
# block only looks at the few items that touch it.
#
# Everything here is read-only once `load_file` returns, so worker threads
# can share one instance.
#
# Memory: about 62 MB per tile (height and layer offset as 4-byte values,
# the rest one byte per sample).

const TileFileScript := preload("res://src/worldgen/tile/tile_file.gd")
const WaterStore := preload("res://src/water/water_store.gd")
const WaterRecordScript := preload("res://src/worldgen/record/water_record.gd")
const CaveClimate := preload("res://src/shared/cave_climate.gd")
const MineSites := preload("res://src/worldgen/runtime/mine_sites.gd")
const CampCaves := preload("res://src/worldgen/runtime/camp_caves.gd")
const ORE_PIPE := 2
const ORE_FIRST_LAYER := 5   # ore codes (_load_ores): lens 0, halo 1, pipe 2, vein 3, placer 4 are compact bodies; layer 5 and scatter 6 cover a province
const WetMeters := 0.12   # water drawn from this depth (the water simulation's WET_M)
const RIVER_CLASS := 3
const RIVER_FILM_M := 0.05   # a painted river cell thinner than WetMeters is still drawn, this deep (riffles between pools)

const GOBLIN_DEN_PERCENT := 60      # share of caves with a dry den spot that hold a goblin den (Dave 7 Nov 2026: "any spring tunnel"; widened to dry side branches and dead ends of any inland cave, docs/water/stage_e_readers_design.md Q1)
const GOBLIN_DEN_CAVES := ["spring_cave", "karst", "lava_tube"]   # inland caves with passages; never sea caves (the tide floods them) or rock shelters (no passage)
const GOBLIN_LITTER_PILES := 5      # litter piles round a goblin den's fire
const GOBLIN_LITTER_RING_M := 1.6   # how far from the fire
# Animal dens in caves (Dave 19 Nov 2026, "natural caves will become dens for animals or creatures"; answered for him by the coordinator the same day,
# provisional CD-1..CD-3 in docs/design/CAVE_DENS_AND_MINES.md: bears, wolves and foxes may den in caves). A cave without a goblin den holds an animal
# den in ANIMAL_DEN_PERCENT of them, picked by the cave's id; the animal follows the cave's size.
const ANIMAL_DEN_PERCENT := 70
const ANIMAL_DEN_BY_SIZE := {"large": "bear", "medium": "wolf", "small": "fox"}   # a lava tube counts as large
const DEN_SIGN_DROPPINGS := 4.0     # cave_bones kinds of the den signs (protocol 141): droppings by the mouth, bedding at the den
const DEN_SIGN_BEDDING := 5.0

var tile: Vector2i = Vector2i.ZERO
var samples: int = 0
var spacing_m: float = 8.0
var x0: float = 0.0                # world position of sample (0, 0)
var z0: float = 0.0
var placeholder: bool = false      # no file: open ocean
var placeholder_depth_m: float = -200.0
var rock_names: Dictionary = {}     # rocks.json id -> name (bedrock_name_at), from load_file's rock_ids
var limestone_id: int = -1          # rocks.json ids of limestone and marble (layered_rock turns deep fold-belt limestone to marble)
var marble_id: int = -1
var ground_springs: Array = []        # ground springs of a tile from the water record (sites "springs", design R6 as built): [Vector3 head, float m3_s, String cover, float dry_m3_s (its own dry-quarter base flow, Sonny #834; m3_s on tiles baked before it)] in the tile's order; flora_placer hides each with cover "bushes" under a clump of low shrubs

var heights: PackedFloat32Array = PackedFloat32Array()
# Settled simulated water level per sample (NAN dry); empty when the tile has no
# settled water file, in which case the painted water classes are drawn instead.
var sim_levels: PackedFloat32Array = PackedFloat32Array()
# sim_levels plus the thin water on the baked channels that is not drawn (a film down a
# cliff face): only the fall finder (water_falls.gd) reads it. Empty when not running.
var fall_levels: PackedFloat32Array = PackedFloat32Array()
# The server's main thread replaces both arrays while worker threads read them (a whole-array assignment under a reader freed the old array: same crash family as the
# flora cache, 25 Oct). Once a tile is shared, write with set_sim() and read with sim_snapshot() / falls_snapshot(): the reader keeps its own copy for check and index.
var _sim_mutex: Mutex = Mutex.new()
var cover: PackedByteArray = PackedByteArray()          # raw x 0.25 m
var province: PackedByteArray = PackedByteArray()
var layer_offset: PackedInt32Array = PackedInt32Array()  # raw x 0.1 m
var soil: PackedByteArray = PackedByteArray()
var water_class: PackedByteArray = PackedByteArray()
var _near_water: PackedByteArray = PackedByteArray()
var _near_mutex: Mutex = Mutex.new()
var water_surface: PackedFloat32Array = PackedFloat32Array()   # NAN = no water above sea level
var biome: PackedByteArray = PackedByteArray()
var moisture: PackedByteArray = PackedByteArray()
# The drink's channels (drink_* sections, drinking_water_step2b_design.md 2), kept only on the channel samples: _drink_k is their sample
# indices in order, and the other arrays hold the raw section values at the same places (water_record.gd encode_drink). Empty: no sections.
var _drink_k: PackedInt32Array = PackedInt32Array()
var _drink_regime: PackedByteArray = PackedByteArray()
var _drink_width: PackedByteArray = PackedByteArray()
var _drink_below: PackedInt32Array = PackedInt32Array()
var _drink_q: PackedInt32Array = PackedInt32Array()
var _drink_y: PackedInt32Array = PackedInt32Array()
var fresh_m: PackedFloat32Array = PackedFloat32Array()   # distance (m) to perennial fresh water per sample (fresh_m section, water_record.gd); empty in tiles baked before it
var flora_seed: int = 0

# Provinces, one entry per index of the province map.
var prov_datum: PackedFloat32Array = PackedFloat32Array()
var prov_cycle: PackedFloat32Array = PackedFloat32Array()
var prov_repeat_to: PackedFloat32Array = PackedFloat32Array()
var prov_marble_depth: PackedFloat32Array = PackedFloat32Array()
var prov_base: PackedInt32Array = PackedInt32Array()
var prov_bottoms: Array = []        # PackedFloat32Array per province (layer bottoms below the datum, within one cycle)
var prov_rocks: Array = []          # PackedInt32Array per province
var prov_index_of: Dictionary = {}  # province id string -> index

# Bodies that replace the layered rock: intrusions (granite with a marble
# aureole in limestone) and volcanic vents and pipes (basalt).
var bodies: Array = []              # Dictionary per body, with "rect" (Rect2, world xz)

# Ore bodies with their resource id and xz bounds.
var ores: Array = []                # Dictionary per ore body, with "rect" and "resource_id"
var ore_names: Dictionary = {}      # resource name -> true for every body in ores: ore_at answers "" at once for ores the tile has none of

# Caves: capsules (passages) and ellipsoids (chambers) with AABBs.
var caves: Array = []               # Dictionary per cave: "aabb", "capsules", "chambers"
var spring_mouths: PackedVector2Array = PackedVector2Array()   # world x, z of each spring cave's mouth (Dave 3 Nov 2026): the settle keeps a spring there even on steep ground
var goblin_dens: PackedVector3Array = PackedVector3Array()          # the floor point of each goblin den (Dave 7 Nov 2026): a dry side branch of a spring cave, or a dry dead end of a karst cave or lava tube, picked by GOBLIN_DEN_PERCENT of the cave's id
var goblin_den_paths: Array = []   # per goblin den (parallel to goblin_dens): PackedVector3Array of floor points along the cave skeleton from the mouth node to the den node, the way its goblins walk in and out (docs/design/goblin_den_life_design.md)
var goblin_den_mouths: PackedVector2Array = PackedVector2Array()   # world x, z of the mouth of each cave that has a goblin den: where its goblin group comes out (server_animals lair_mouths)
var mines: Array = []                  # the tile's abandoned mines (MineSites.plan), in the baked caves' form; carved, scattered and dressed with them
var camp_caves: Array = []             # the goblin camps' own caves on this tile (CampCaves.plan, goblin_tribes.json camp "dig"), in the same form
var animal_den_mouths: Dictionary = {}   # species ("bear", "wolf", "fox"; "mine": an abandoned mine's guardian walk, _add_mine_guard_walk) -> PackedVector2Array of the world x, z of each cave mouth it dens in (animal_den_species); server_animals cave_den_mouths
var animal_den_paths: Dictionary = {}    # species -> Array parallel to animal_den_mouths: PackedVector3Array from the doorstep (ground outside; y is the mouth floor, the server sets the ground) along the cave floor to the den node; empty when the den is not joined (Dave 15 Dec 2026: animals go inside caves)
var cave_dens: PackedVector3Array = PackedVector3Array()   # every cave den: its node's floor point (world m), for den sounds (Sound thread #211)
# Cave dressing (Dave 4 Nov 2026; bake: tile_sites._dress_cave; drawn by Kathreen's client view). Flat lists:
var cave_bones: PackedFloat32Array = PackedFloat32Array()        # 5 floats each: x, y, z, kind (0 animal, 1 human, 2 goblin litter, 3 goblin fire, 4 den droppings, 5 den bedding, 6 mine timber set, 7 mine post, 8 fallen set), yaw
var cave_formations: PackedFloat32Array = PackedFloat32Array()   # 6 floats each: x, y, z, kind (0 stalagmite, 1 stalactite), height_m, radius_m (a stalactite's y is its root on the roof)
# Loose stones and boulders on cave floors (Dave 4 Nov 2026: "they should be riddled with rocks and collectable stones"): 5 floats each, x, y (the floor),
# z, kind (0 stone, 1 boulder, 2 a mine's leftover item, 3 a bear cave's old remains), boulder radius m (kind 2: the item's index in MineSites.LEFTOVERS; kind 3: unused, the server picks the heirloom by the spot). Laid out by the server's item scatter (server_items._lay_out_cave_items) through cave_scatter_in.
var cave_scatter: PackedFloat32Array = PackedFloat32Array()
var _cave_scatter_cells: Dictionary = {}   # Vector2i scatter cell -> PackedInt32Array of entry numbers, built for _cave_scatter_cell_m
var _cave_scatter_cell_m: float = 0.0
var cave_finds: PackedVector3Array = PackedVector3Array()   # G5 slice 3: the floor spot of each bear cave's old remains (its den walk's end); laid after every cave's scatter (kind 3 rows)
var _cave_sources: Array = []           # the tile's baked caves and its mines, kept so the scatter is worked out only when the server first asks (the client never does)
var _cave_scatter_built: bool = false
const CAVE_STONE_EVERY_M := 2.5     # one loose stone per this many metres of passage
const CAVE_BOULDER_EVERY_M := 9.0   # one boulder per this many metres of passage
const CAVE_STONE_PER_M2 := 0.12     # stones per square metre of chamber floor
const CAVE_BOULDER_PER_M2 := 0.02
var cave_openings: Array = []         # [Vector2 a, Vector2 b, radius m, Rect2 box]: ground opened by a cave mouth (entrance node to its first node): no flora there
var cave_mouths: Array = []           # [Vector3 entrance node, int CaveClimate kind (1 rises, 0 level, -1 drops)]: where cave air is measured from (docs/design/cave_climate_design.md)
const CAVE_POOL_M := 0.4            # a spring cave pool's surface: this far above the bottom of its chamber as the chamber is carved
const CAVE_WATER_CELL_M := 16.0     # near_cave_water's index cell (build_cave_water_cells)
const CAVE_SEAT_DROP_M := 3.0       # the most _seat_cave_scatter lowers a stone (the audit's worst float was 3 m; deeper is a spring pool's bed)
const CAVE_FLOOR_SEARCH_M := 24.0   # how far under a cave floor spot cave_floor_under looks for the bottom of the air (a spring pool is 20 m deep)
const CAVE_POOL_DEPTH_M := 20.0     # Dave's QA list BUG-008 (answer 4 Nov 2026): the pool goes 20 m down below that, in a natural shape; the chamber stays
var cave_streams: PackedFloat32Array = PackedFloat32Array()   # spring cave streams (Dave 3 Nov 2026): per piece x, y, z of the upper end, x, y, z of the lower end (floor heights, world m), width m; then per spring pool x, y, z, -radius (a negative width marks a pool)
var _cave_water_cells: Dictionary = {}   # Vector2i cell (CAVE_WATER_CELL_M) -> PackedInt32Array of cave_streams entry numbers near it
var cave_pool_shapes: PackedFloat32Array = PackedFloat32Array()   # BUG-008: per spring pool basin shape (spring_basin) x, y, z of its centre, r, rh, the pool's surface y (server only, not sent)


# Loads a tile file. `rock_ids` and `resource_ids` map names to table ids.
# Returns "" or an error.
func load_file(path: String, tile_coord: Vector2i, tile_size_m: float, rules: Dictionary, rock_ids: Dictionary, resource_ids: Dictionary) -> String:
	set_rock_ids(rock_ids)
	tile = tile_coord
	x0 = float(tile.x) * tile_size_m
	z0 = float(tile.y) * tile_size_m

	var head: Dictionary = TileFileScript.read_header(path)

	if not head["ok"]:
		return head["error"]

	var header: Dictionary = head["header"]
	var table: Array = head["table"]

	if int(header["tile_x"]) != tile.x or int(header["tile_z"]) != tile.y:
		return "%s holds tile (%d, %d), not (%d, %d)" % [path, int(header["tile_x"]), int(header["tile_z"]), tile.x, tile.y]

	samples = int(header["samples"])
	spacing_m = float(header["map_spacing_m"])
	var maps: Dictionary = {}

	flora_seed = int(header.get("flora_seed", 0))

	for name in ["height", "cover", "province", "layer_offset", "soil", "water_class", "water_surface", "biome", "moisture"]:
		var section: Dictionary = TileFileScript.read_section(path, table, name)

		if not section["ok"]:
			return section["error"]

		maps[name] = section["raw"]

	heights = TileFileScript.decode_height(maps["height"], TileFileScript.height_step_of(header))
	layer_offset = TileFileScript.decode_layer_offset(maps["layer_offset"])
	cover = maps["cover"]
	province = maps["province"]
	soil = maps["soil"]
	water_class = maps["water_class"]
	water_surface = TileFileScript.decode_water_surface(maps["water_surface"], TileFileScript.height_step_of(header))
	biome = maps["biome"]
	moisture = maps["moisture"]
	var fresh: Dictionary = TileFileScript.read_section(path, table, "fresh_m")   # optional: tiles baked before Stage E have none
	fresh_m = WaterRecordScript.decode_fresh(fresh["raw"]) if fresh["ok"] and fresh["raw"].size() == samples * samples else PackedFloat32Array()
	_load_drink(path, table)

	var lists: Dictionary = {}

	for name in ["provinces", "features", "ore_bodies", "sites"]:
		var list: Dictionary = TileFileScript.read_list(path, table, name)

		if not list["ok"]:
			return list["error"]

		lists[name] = list["value"]

	_load_provinces(lists["provinces"], rules, rock_ids)
	_load_bodies(lists["features"], rules)
	_load_ores(lists["ore_bodies"], resource_ids, rock_ids)
	# The tile's abandoned mines (Dave 19 Nov 2026), worked out from its ore bodies and heights here, never baked, after the baked caves.
	var baked: Array = lists["sites"].get("caves", [])
	var mouths: Array = []

	for cave in baked:
		for entrance in cave.get("entrances", []):
			var mouth_node: Array = cave["nodes"][int(entrance)]
			mouths.append(Vector2(float(mouth_node[0]), float(mouth_node[2])))

	mines = MineSites.plan(self, lists["ore_bodies"], mouths, MineSites.start_point())
	camp_caves = CampCaves.plan(tile, x0, z0, float(samples - 1) * spacing_m, height_at)   # a camp's own dry cave (Dave 21 Nov 2026), after the mines, which keep clear of its mouth and fire
	_load_caves(baked + mines + camp_caves)
	_load_springs(lists["sites"].get("springs", []))
	_carve_beds(rules.get("runtime_terrain", {}).get("sim_water", {}))
	_load_sim_water(path)
	return ""


# Simulated-water tiles (rules runtime_terrain.sim_water.tiles) get real channels and
# bowls: the painted river cells are cut deeper, with sloping banks, and each lake
# cell is cut by its distance from the shore, so water can be held by the ground
# itself instead of by a flat painted bed. The same heights are drawn, walked on and
# used by the water, so nothing is out of step.
func _carve_beds(config: Dictionary) -> void:
	if not config.has("tiles") or not config["tiles"].has("%d,%d" % [tile.x, tile.y]):
		return

	var river_m: float = float(config.get("river_carve_m", 2.0))
	var bank_m: float = float(config.get("bank_carve_m", 0.8))
	var slope: float = float(config.get("lake_slope_m_per_cell", 0.5))
	var lake_max: float = float(config.get("lake_max_m", 3.0))

	# Owner (2026-10-18): the ground is what the generator baked; nothing reshapes it when loaded.
	if river_m <= 0.0 and bank_m <= 0.0 and lake_max <= 0.0:
		return

	var count: int = samples * samples
	var near: PackedFloat32Array = PackedFloat32Array()
	near.resize(count)
	near.fill(0.0)

	# Distance (in cells, chamfer) from the shore, inside lake cells only.
	for k in range(count):
		near[k] = 0.0 if water_class[k] != 2 else 1000.0

	for j in range(samples):
		for i in range(samples):
			var k: int = j * samples + i

			if near[k] == 0.0:
				continue

			var best: float = near[k]

			if i > 0:
				best = minf(best, near[k - 1] + 1.0)

			if j > 0:
				best = minf(best, near[k - samples] + 1.0)
				if i > 0:
					best = minf(best, near[k - samples - 1] + 1.4)
				if i < samples - 1:
					best = minf(best, near[k - samples + 1] + 1.4)

			near[k] = best

	for j in range(samples - 1, -1, -1):
		for i in range(samples - 1, -1, -1):
			var k: int = j * samples + i

			if near[k] == 0.0:
				continue

			var best: float = near[k]

			if i < samples - 1:
				best = minf(best, near[k + 1] + 1.0)

			if j < samples - 1:
				best = minf(best, near[k + samples] + 1.0)
				if i < samples - 1:
					best = minf(best, near[k + samples + 1] + 1.4)
				if i > 0:
					best = minf(best, near[k + samples - 1] + 1.4)

			near[k] = best

	var cut: PackedFloat32Array = PackedFloat32Array()
	cut.resize(count)

	for j in range(2, samples - 2):
		for i in range(2, samples - 2):
			var k: int = j * samples + i

			if heights[k] < 2.0:
				continue

			var kind: int = water_class[k]

			if kind == 3:
				cut[k] = maxf(cut[k], river_m)
			elif kind == 2:
				cut[k] = maxf(cut[k], minf(near[k] * slope, lake_max))

			if kind == 3 or kind == 2:
				for dj in range(-2, 3):
					for di in range(-2, 3):
						var n: int = k + dj * samples + di

						if water_class[n] == 0 and (j + dj) > 0 and (j + dj) < samples - 1 and (i + di) > 0 and (i + di) < samples - 1:
							cut[n] = maxf(cut[n], bank_m if absi(di) + absi(dj) <= 1 else bank_m * 0.45)

	for k in range(count):
		if cut[k] > 0.0:
			heights[k] -= cut[k]


# The tile's settled simulated water, saved beside the tiles (worlds/X/water/tile_A_B.water).
func _load_sim_water(path: String) -> void:
	var water_path: String = path.get_base_dir().get_base_dir() + "/water/" + path.get_file().get_basename() + ".water"
	var depth: PackedFloat32Array = WaterStore.load_depth(water_path, samples)

	if depth.is_empty():
		return

	sim_levels = PackedFloat32Array()
	sim_levels.resize(samples * samples)
	sim_levels.fill(NAN)

	for k in range(samples * samples):
		if depth[k] >= WetMeters:
			sim_levels[k] = heights[k] + depth[k]
		elif water_class.size() == samples * samples and water_class[k] == RIVER_CLASS and heights[k] > 0.0:
			# Dave 2 Nov 2026 (a river broken into pools with dry steps between): on a riffle the settled river runs fast and a few cm thin, under the 12 cm
			# draw line, so only the pools were drawn. A painted river cell is always drawn, at least RIVER_FILM_M deep; the liquid sheet shows it as one ribbon.
			sim_levels[k] = heights[k] + maxf(depth[k], RIVER_FILM_M)

	_settle_lakes_to_lip()


# A lake never stands over its rim (Dave 18 Dec 2026, TODO "Lakes stand over their lip", world_audit --lakes: 15 of 143 lakes stood 0.30 to
# 0.64 m over the dry ground at their rim, the sheet folding down past it): "if the lake isn't suppose to flow into a river ... the water
# source needs to be set lower. whatever makes it right." The lip is the lowest dry ground beside a lake (joined lake-class wet samples).
# A settled lake's dry shore can stand up to WetMeters under its level (water too thin to draw), so only a lake more than LAKE_OVER_M over
# its lip spills; it is lowered to LAKE_LIP_TO_M over the lip (the lip stays dry and the sheet meets the rim), and samples left thinner
# than WetMeters turn dry. Water leaving by a river is wet, so it is no lip; ground under the sea is never a lip. Done at load on the settled water, so the kept world's tiles are right without a new bake, the same on the
# server and every client. The ground is not touched.
const LAKE_CLASS := 2
const LAKE_OVER_M := 0.2
const LAKE_LIP_TO_M := 0.1


func _settle_lakes_to_lip() -> void:
	var n: int = samples

	if water_class.size() != n * n or sim_levels.size() != n * n:
		return

	var seen: PackedByteArray = PackedByteArray()
	seen.resize(n * n)

	for start in range(n * n):
		if seen[start] or water_class[start] != LAKE_CLASS or is_nan(sim_levels[start]):
			continue

		var members: PackedInt32Array = PackedInt32Array([start])
		seen[start] = 1
		var head: int = 0
		var top: float = -INF
		var lip: float = INF

		while head < members.size():
			var k: int = members[head]
			head += 1
			top = maxf(top, sim_levels[k])
			var i: int = k % n
			@warning_ignore("integer_division")
			var j: int = k / n

			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if i + d.x < 0 or j + d.y < 0 or i + d.x >= n or j + d.y >= n:
					continue

				var m: int = (j + d.y) * n + i + d.x

				if is_nan(sim_levels[m]):
					if heights[m] > 0.0:
						lip = minf(lip, heights[m])
				elif not seen[m] and water_class[m] == LAKE_CLASS:
					seen[m] = 1
					members.append(m)

		if lip == INF or top <= lip + LAKE_OVER_M:
			continue

		var level: float = lip + LAKE_LIP_TO_M

		for k in members:
			if sim_levels[k] > level:
				sim_levels[k] = level if level - heights[k] >= WetMeters else NAN


func set_sim(levels: PackedFloat32Array, falls: PackedFloat32Array) -> void:
	_sim_mutex.lock()
	sim_levels = levels
	fall_levels = falls
	_sim_mutex.unlock()


func sim_snapshot() -> PackedFloat32Array:
	_sim_mutex.lock()
	var copy: PackedFloat32Array = sim_levels
	_sim_mutex.unlock()
	return copy


func falls_snapshot() -> PackedFloat32Array:
	_sim_mutex.lock()
	var copy: PackedFloat32Array = fall_levels
	_sim_mutex.unlock()
	return copy


# An ocean tile with no file: a flat sea floor.
func make_placeholder(tile_coord: Vector2i, tile_size_m: float, depth_m: float) -> void:
	tile = tile_coord
	x0 = float(tile.x) * tile_size_m
	z0 = float(tile.y) * tile_size_m
	placeholder = true
	placeholder_depth_m = depth_m


# ---------------------------------------------------------------- sampling

# The nearest fresh water within `reach` metres of `pos` across the ground, as Vector2(distance, surface height), or Vector2(INF, NAN) when this
# tile has none (Sonny's water rules, section 3: a well or pump reaches down to the level of the nearest fresh water within 200 m, an interim rule
# until the depth-to-table layer). The water a well may reach is the water classes with "well" in data/tables/water_classes.json: lake, river and
# the wetlands (their table is at the surface: the best well sites); not the sea, the brackish estuary, the seasonal channel and pond (dry part of
# the year, the table then lies below them) or the salt marsh. Looked at once when a well or pump is placed or first worked; the server scene
# asks the neighbouring tiles too when the reach crosses this tile's edge.
static var _well_ids: PackedByteArray = PackedByteArray()


# 256 flags by water class id: 1 where a well may reach the water (water_classes.json "well").
static func well_flags() -> PackedByteArray:
	if _well_ids.is_empty():
		_well_ids.resize(256)
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/water_classes.json"))

		for row in (parsed.get("entries", []) if typeof(parsed) == TYPE_DICTIONARY else []):
			if bool(row.get("well", false)) and not bool(row.get("retired", false)):
				_well_ids[int(row["id"])] = 1

	return _well_ids


func fresh_water_near(pos: Vector3, reach: float) -> Vector2:
	if placeholder or water_class.size() != samples * samples:
		return Vector2(INF, NAN)

	var steps: int = int(ceil(reach / spacing_m))
	var ci: int = int(round((pos.x - x0) / spacing_m))
	var cj: int = int(round((pos.z - z0) / spacing_m))
	var best: float = INF
	var surface: float = NAN
	var well: PackedByteArray = well_flags()

	for j in range(maxi(cj - steps, 0), mini(cj + steps, samples - 1) + 1):
		for i in range(maxi(ci - steps, 0), mini(ci + steps, samples - 1) + 1):
			var k: int = j * samples + i

			if well[water_class[k]] == 0 or is_nan(water_surface[k]):
				continue   # dry, the sea, the estuary, seasonal water or salt marsh

			var gap: float = Vector2(x0 + float(i) * spacing_m - pos.x, z0 + float(j) * spacing_m - pos.z).length()

			if gap <= reach and gap < best:
				best = gap
				surface = water_surface[k]

	return Vector2(best, surface)


# Where the nearest open fresh water (water_classes.json "fresh": lakes and rivers, not wetland, sea or seasonal water) in this tile within
# `reach` is, for the drink goal's hint (server_items.gd _water_way): Vector3(x, distance, z), the distance INF when there is none. A coarse
# search: every map sample within 256 m (a narrow river near the player is still found), every 4th beyond (a river that winds crosses them).
func fresh_water_spot(pos: Vector3, reach: float) -> Vector3:
	if placeholder or water_class.size() != samples * samples:
		return Vector3(0.0, INF, 0.0)

	var near: Vector3 = _fresh_scan(pos, minf(reach, 256.0), 1)
	return near if near.y != INF else _fresh_scan(pos, reach, 4)


func _fresh_scan(pos: Vector3, reach: float, stride: int) -> Vector3:
	var steps: int = int(ceil(reach / spacing_m))
	var ci: int = int(round((pos.x - x0) / spacing_m))
	var cj: int = int(round((pos.z - z0) / spacing_m))
	var best: Vector3 = Vector3(0.0, INF, 0.0)
	var fresh: PackedByteArray = fresh_flags()

	for j in range(maxi(cj - steps, 0), mini(cj + steps, samples - 1) + 1, stride):
		for i in range(maxi(ci - steps, 0), mini(ci + steps, samples - 1) + 1, stride):
			var k: int = j * samples + i

			if fresh[water_class[k]] == 0 or is_nan(water_surface[k]):
				continue

			var x: float = x0 + float(i) * spacing_m
			var z: float = z0 + float(j) * spacing_m
			var gap: float = Vector2(x - pos.x, z - pos.z).length()

			if gap <= reach and gap < best.y:
				best = Vector3(x, gap, z)

	return best


static var _fresh_ids: PackedByteArray = PackedByteArray()


# 256 flags by water class id: 1 for open fresh water (water_classes.json "fresh").
static func fresh_flags() -> PackedByteArray:
	if _fresh_ids.is_empty():
		_fresh_ids.resize(256)
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/water_classes.json"))

		for row in (parsed.get("entries", []) if typeof(parsed) == TYPE_DICTIONARY else []):
			if bool(row.get("fresh", false)) and not bool(row.get("retired", false)):
				_fresh_ids[int(row["id"])] = 1

	return _fresh_ids


# The surface height of the nearest fresh water in this tile within `reach` (fresh_water_near), NAN when there is none.
func fresh_water_y(pos: Vector3, reach: float) -> float:
	return fresh_water_near(pos, reach).y


# Ground height at a world position inside the tile: smooth (Catmull-Rom) on dry land, and under water the same straight-line (bilinear)
# shape the water is drawn and simulated with, blended by wet_at.
# Dave 7 Nov 2026 (x 54358 z 68702, "the water runs under the dirt at the lip of the waterfall"; "from an LOD away I see the river,
# up close it disappears"): the water's surface is bilinear between its 8 m samples, but the ground was a Catmull-Rom curve through the
# same samples, which bulges above the straight line at every convex bend. Over a pond's lip it rose up to about 7% of the fall
# (1.5 m over a 20 m fall), and down a steep stream it stood metres over the water, so the near ground (LOD 0 follows the curve)
# buried the water while the far, coarse levels (which only meet the curve at the samples) showed it.
func height_at(x: float, z: float) -> float:
	if placeholder:
		return placeholder_depth_m

	var wet: float = wet_at(x, z)

	if wet <= 0.0:
		return _smooth_height_at(x, z)

	var flat: float = _straight_height_at(x, z)
	return flat if wet >= 1.0 else lerpf(_smooth_height_at(x, z), flat, wet)


# height_at over a grid of columns (xs across, zs down; row-major, xs.size() per row), every value the same as height_at's,
# with the sample indices and weights of each column and row worked out once instead of once per point. wet_out gets wet_at
# of each point (doubles, as wet_at returns them); inner_out gets the lowest and highest height (unrounded) of the points one in
# from the grid's edges. Not for a placeholder tile.
func heights_grid(xs: PackedFloat32Array, zs: PackedFloat32Array, wet_out: PackedFloat64Array, inner_out: PackedFloat64Array) -> PackedFloat32Array:
	var nx: int = xs.size()
	var nz: int = zs.size()
	var last: int = samples - 1
	# Per column: the cell (clamped), the bilinear weight (clamped) and the four Catmull-Rom columns and weights.
	var ci: PackedInt32Array = PackedInt32Array()
	var tul: PackedFloat64Array = PackedFloat64Array()
	var wu: PackedFloat64Array = PackedFloat64Array()
	var cc: PackedInt32Array = PackedInt32Array()
	ci.resize(nx)
	tul.resize(nx)
	wu.resize(4 * nx)
	cc.resize(4 * nx)

	for n in range(nx):
		var u: float = (xs[n] - x0) / spacing_m
		var i: int = clampi(int(floor(u)), 0, samples - 2)
		ci[n] = i
		tul[n] = clampf(u - float(i), 0.0, 1.0)
		var tu: float = u - float(i)
		var tu2: float = tu * tu
		var tu3: float = tu2 * tu
		wu[4 * n] = 0.5 * (-tu3 + 2.0 * tu2 - tu)
		wu[4 * n + 1] = 0.5 * (3.0 * tu3 - 5.0 * tu2 + 2.0)
		wu[4 * n + 2] = 0.5 * (-3.0 * tu3 + 4.0 * tu2 + tu)
		wu[4 * n + 3] = 0.5 * (tu3 - tu2)
		cc[4 * n] = maxi(i - 1, 0)
		cc[4 * n + 1] = i
		cc[4 * n + 2] = i + 1
		cc[4 * n + 3] = mini(i + 2, last)

	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(nx * nz)
	wet_out.resize(nx * nz)
	var h_min: float = INF
	var h_max: float = -INF

	for m in range(nz):
		var v: float = (zs[m] - z0) / spacing_m
		var j: int = clampi(int(floor(v)), 0, samples - 2)
		var tvl: float = clampf(v - float(j), 0.0, 1.0)
		var tv: float = v - float(j)
		var tv2: float = tv * tv
		var tv3: float = tv2 * tv
		var wv0: float = 0.5 * (-tv3 + 2.0 * tv2 - tv)
		var wv1: float = 0.5 * (3.0 * tv3 - 5.0 * tv2 + 2.0)
		var wv2: float = 0.5 * (-3.0 * tv3 + 4.0 * tv2 + tv)
		var wv3: float = 0.5 * (tv3 - tv2)
		var r0: int = maxi(j - 1, 0) * samples
		var r1: int = j * samples
		var r2: int = (j + 1) * samples
		var r3: int = mini(j + 2, last) * samples

		for n in range(nx):
			var i: int = ci[n]
			var tu: float = tul[n]
			var k: int = r1 + i
			var a: float = 1.0 if water_class[k] != 0 else 0.0
			var b: float = 1.0 if water_class[k + 1] != 0 else 0.0
			var c: float = 1.0 if water_class[k + samples] != 0 else 0.0
			var d: float = 1.0 if water_class[k + samples + 1] != 0 else 0.0
			var wet: float = lerpf(lerpf(a, b, tu), lerpf(c, d, tu), tvl)
			var at: int = m * nx + n
			wet_out[at] = wet
			var smooth: float = 0.0
			var h: float = 0.0

			if wet < 1.0:
				var q: int = 4 * n
				var w0: float = wu[q]
				var w1: float = wu[q + 1]
				var w2: float = wu[q + 2]
				var w3: float = wu[q + 3]
				var c0: int = cc[q]
				var c1: int = cc[q + 1]
				var c2: int = cc[q + 2]
				var c3: int = cc[q + 3]
				var ra: float = w0 * heights[r0 + c0] + w1 * heights[r0 + c1] + w2 * heights[r0 + c2] + w3 * heights[r0 + c3]
				var rb: float = w0 * heights[r1 + c0] + w1 * heights[r1 + c1] + w2 * heights[r1 + c2] + w3 * heights[r1 + c3]
				var rc: float = w0 * heights[r2 + c0] + w1 * heights[r2 + c1] + w2 * heights[r2 + c2] + w3 * heights[r2 + c3]
				var rd: float = w0 * heights[r3 + c0] + w1 * heights[r3 + c1] + w2 * heights[r3 + c2] + w3 * heights[r3 + c3]
				smooth = wv0 * ra + wv1 * rb + wv2 * rc + wv3 * rd

			if wet <= 0.0:
				h = smooth
			else:
				var flat: float = lerpf(lerpf(heights[k], heights[k + 1], tu), lerpf(heights[k + samples], heights[k + samples + 1], tu), tvl)
				h = flat if wet >= 1.0 else lerpf(smooth, flat, wet)

			out[at] = h

			if n > 0 and m > 0 and n < nx - 1 and m < nz - 1:
				h_min = minf(h_min, h)
				h_max = maxf(h_max, h)

	inner_out.resize(2)
	inner_out[0] = h_min
	inner_out[1] = h_max
	return out


# Bilinear height between the four samples round the point (the water's own interpolation).
func _straight_height_at(x: float, z: float) -> float:
	var u: float = (x - x0) / spacing_m
	var v: float = (z - z0) / spacing_m
	var i: int = clampi(int(floor(u)), 0, samples - 2)
	var j: int = clampi(int(floor(v)), 0, samples - 2)
	var tu: float = clampf(u - float(i), 0.0, 1.0)
	var tv: float = clampf(v - float(j), 0.0, 1.0)
	var k: int = j * samples + i
	return lerpf(lerpf(heights[k], heights[k + 1], tu), lerpf(heights[k + samples], heights[k + samples + 1], tu), tv)


# Smooth (Catmull-Rom) height through the samples.
func _smooth_height_at(x: float, z: float) -> float:
	var u: float = (x - x0) / spacing_m
	var v: float = (z - z0) / spacing_m
	var i: int = clampi(int(floor(u)), 0, samples - 2)
	var j: int = clampi(int(floor(v)), 0, samples - 2)
	var tu: float = u - float(i)
	var tv: float = v - float(j)
	var last: int = samples - 1
	var r0: int = maxi(j - 1, 0) * samples
	var r1: int = j * samples
	var r2: int = (j + 1) * samples
	var r3: int = mini(j + 2, last) * samples
	var c0: int = maxi(i - 1, 0)
	var c1: int = i
	var c2: int = i + 1
	var c3: int = mini(i + 2, last)
	# Catmull-Rom weights.
	var tu2: float = tu * tu
	var tu3: float = tu2 * tu
	var wu0: float = 0.5 * (-tu3 + 2.0 * tu2 - tu)
	var wu1: float = 0.5 * (3.0 * tu3 - 5.0 * tu2 + 2.0)
	var wu2: float = 0.5 * (-3.0 * tu3 + 4.0 * tu2 + tu)
	var wu3: float = 0.5 * (tu3 - tu2)
	var a: float = wu0 * heights[r0 + c0] + wu1 * heights[r0 + c1] + wu2 * heights[r0 + c2] + wu3 * heights[r0 + c3]
	var b: float = wu0 * heights[r1 + c0] + wu1 * heights[r1 + c1] + wu2 * heights[r1 + c2] + wu3 * heights[r1 + c3]
	var c: float = wu0 * heights[r2 + c0] + wu1 * heights[r2 + c1] + wu2 * heights[r2 + c2] + wu3 * heights[r2 + c3]
	var d: float = wu0 * heights[r3 + c0] + wu1 * heights[r3 + c1] + wu2 * heights[r3 + c2] + wu3 * heights[r3 + c3]
	var tv2: float = tv * tv
	var tv3: float = tv2 * tv
	return (
		0.5 * (-tv3 + 2.0 * tv2 - tv) * a
		+ 0.5 * (3.0 * tv3 - 5.0 * tv2 + 2.0) * b
		+ 0.5 * (-3.0 * tv3 + 4.0 * tv2 + tv) * c
		+ 0.5 * (tv3 - tv2) * d
	)


# 1 where the sample or any of its eight neighbours is lake, pond or river water (built once).
func near_water() -> PackedByteArray:
	# Built once, under a lock: several server worker threads ask at the same time.
	_near_mutex.lock()

	if _near_water.size() == samples * samples:
		var ready: PackedByteArray = _near_water
		_near_mutex.unlock()
		return ready

	# Only lake, pond and river samples (class 2 and 3) mark their neighbours, found with the native PackedByteArray.find instead of a loop over all 3.7 million samples:
	# the nine reads per sample took 3.7 s a tile, the two row/column passes still seconds (Sonny, 1 Nov 2026).
	var built: PackedByteArray = PackedByteArray()
	built.resize(samples * samples)

	for kind in [2, 3]:
		var at: int = water_class.find(kind, 0)

		while at != -1:
			var column: int = at % samples
			var row: int = at / samples

			for dj in range(maxi(row - 1, 0), mini(row + 2, samples)):
				for di in range(maxi(column - 1, 0), mini(column + 2, samples)):
					built[dj * samples + di] = 1

			at = water_class.find(kind, at + 1)

	_near_water = built
	_near_mutex.unlock()
	return built


func nearest(x: float, z: float) -> int:
	var i: int = clampi(int(round((x - x0) / spacing_m)), 0, samples - 1)
	var j: int = clampi(int(round((z - z0) / spacing_m)), 0, samples - 1)
	return j * samples + i


# Bilinear cover depth in meters.
func cover_at(x: float, z: float) -> float:
	if placeholder:
		return 0.0

	var u: float = (x - x0) / spacing_m
	var v: float = (z - z0) / spacing_m
	var i: int = clampi(int(floor(u)), 0, samples - 2)
	var j: int = clampi(int(floor(v)), 0, samples - 2)
	var tu: float = clampf(u - float(i), 0.0, 1.0)
	var tv: float = clampf(v - float(j), 0.0, 1.0)
	var k: int = j * samples + i
	var top: float = lerpf(float(cover[k]), float(cover[k + 1]), tu)
	var bottom: float = lerpf(float(cover[k + samples]), float(cover[k + samples + 1]), tu)
	return lerpf(top, bottom, tv) * 0.25


# Bilinear layer offset in meters.
func offset_at(x: float, z: float) -> float:
	if placeholder:
		return 0.0

	var u: float = (x - x0) / spacing_m
	var v: float = (z - z0) / spacing_m
	var i: int = clampi(int(floor(u)), 0, samples - 2)
	var j: int = clampi(int(floor(v)), 0, samples - 2)
	var tu: float = clampf(u - float(i), 0.0, 1.0)
	var tv: float = clampf(v - float(j), 0.0, 1.0)
	var k: int = j * samples + i
	var top: float = lerpf(float(layer_offset[k]), float(layer_offset[k + 1]), tu)
	var bottom: float = lerpf(float(layer_offset[k + samples]), float(layer_offset[k + samples + 1]), tu)
	return lerpf(top, bottom, tv) * 0.1


# Share of the four surrounding samples that hold water (0 to 1).
# Distance (m) to perennial fresh water (a river or lake) at a point, from the baked fresh_m section; NAN when the tile has none (baked before
# Stage E) or is open ocean, so callers fall back to their own probe. INF: farther than the section holds (510 m).
func fresh_water_m(x: float, z: float) -> float:
	if placeholder or fresh_m.size() != samples * samples:
		return NAN

	return fresh_m[nearest(x, z)]


# The drink sections, optional: tiles baked before step 2b, or from a record without the channel rasters, have none. Only the channel samples
# are kept, found with PackedByteArray.find for each regime (the scan is the engine's, not a loop over every sample here).
func load_drink_sections(raw: Dictionary) -> void:
	var count: int = samples * samples
	_drink_k = PackedInt32Array()
	var regime: PackedByteArray = raw.get("drink_regime", PackedByteArray())

	if regime.size() != count:
		return

	for name in ["drink_width", "drink_below", "drink_spring_q", "drink_spring_y"]:
		if raw.get(name, PackedByteArray()).size() != count * (1 if name == "drink_width" else 2):
			return

	for r in [1, 2, 3]:
		var k: int = regime.find(r)

		while k >= 0:
			_drink_k.append(k)
			k = regime.find(r, k + 1)

	_drink_k.sort()
	var n: int = _drink_k.size()
	_drink_regime.resize(n)
	_drink_width.resize(n)
	_drink_below.resize(n)
	_drink_q.resize(n)
	_drink_y.resize(n)
	var width: PackedByteArray = raw["drink_width"]
	var below: PackedByteArray = raw["drink_below"]
	var q: PackedByteArray = raw["drink_spring_q"]
	var y: PackedByteArray = raw["drink_spring_y"]

	for index in n:
		var k: int = _drink_k[index]
		_drink_regime[index] = regime[k]
		_drink_width[index] = width[k]
		_drink_below[index] = below[k] | (below[count + k] << 8)
		_drink_q[index] = q[k] | (q[count + k] << 8)
		var h: int = y[k] | (y[count + k] << 8)
		_drink_y[index] = h - 65536 if h >= 32768 else h


func _load_drink(path: String, table: Array) -> void:
	var raw: Dictionary = {}

	for name in ["drink_regime", "drink_width", "drink_below", "drink_spring_q", "drink_spring_y"]:
		var section: Dictionary = TileFileScript.read_section(path, table, name)

		if not section["ok"]:
			_drink_k = PackedInt32Array()
			return

		raw[name] = section["raw"]

	load_drink_sections(raw)


# The brook row (DrinkRules) at sample k, or {} off the channels or with no drink sections. mean_c(height) is the year mean there (the
# caller's climate zone), for the governing spring's water. With no spring above (below_spring_m INF) the row has no spring_c and the
# brook's water is the air's.
func drink_row(k: int, mean_c: Callable) -> Dictionary:
	if _drink_k.is_empty():
		return {}

	var index: int = _drink_k.bsearch(k)

	if index >= _drink_k.size() or _drink_k[index] != k:
		return {}

	var regime: int = _drink_regime[index]
	var row: Dictionary = {
		"kind": "brook",
		"regime": regime,
		"dry_ok": regime == 1,
		"below_spring_m": INF,
		"q_m3_s": 0.0,
		"width_m": float(_drink_width[index]) * WaterRecordScript.DRINK_WIDTH_STEP_M,
	}
	var below: int = _drink_below[index]

	if below != WaterRecordScript.DRINK_NONE and _drink_q[index] > 0:
		var spring_y: float = float(_drink_y[index]) * WaterRecordScript.DRINK_Y_STEP_M
		row["below_spring_m"] = float(below) * WaterRecordScript.DRINK_BELOW_STEP_M
		row["q_m3_s"] = pow(10.0, float(_drink_q[index]) / WaterRecordScript.DRINK_Q_CODES_PER_DECADE - 4.0)
		row["spring_c"] = float(mean_c.call(spring_y))

	return row


func has_drink() -> bool:
	return not _drink_k.is_empty()


# The regime (1 to 3) of the record channel at sample k, 0 off the channels or with no drink sections.
func drink_regime_at(k: int) -> int:
	var index: int = _drink_k.bsearch(k)
	return int(_drink_regime[index]) if index < _drink_k.size() and _drink_k[index] == k else 0


# The channel samples' indices, in order (empty: no drink sections), for checks that look for a brook of each kind (drink_near.gd).
func drink_samples() -> PackedInt32Array:
	return _drink_k


func wet_at(x: float, z: float) -> float:
	if placeholder:
		return 1.0

	var u: float = (x - x0) / spacing_m
	var v: float = (z - z0) / spacing_m
	var i: int = clampi(int(floor(u)), 0, samples - 2)
	var j: int = clampi(int(floor(v)), 0, samples - 2)
	var tu: float = clampf(u - float(i), 0.0, 1.0)
	var tv: float = clampf(v - float(j), 0.0, 1.0)
	var k: int = j * samples + i
	var a: float = 1.0 if water_class[k] != 0 else 0.0
	var b: float = 1.0 if water_class[k + 1] != 0 else 0.0
	var c: float = 1.0 if water_class[k + samples] != 0 else 0.0
	var d: float = 1.0 if water_class[k + samples + 1] != 0 else 0.0
	return lerpf(lerpf(a, b, tu), lerpf(c, d, tu), tv)


# Layered rock at depth `depth` (meters below the province datum, after the
# layer offset) in province `p`. Matches TileGeology._compute_surface_rock.
func layered_rock(p: int, depth: float, limestone: int, marble: int) -> int:
	depth = maxf(depth, 0.0)
	var rock: int = prov_base[p]

	if depth < prov_repeat_to[p]:
		var in_cycle: float = fmod(depth, prov_cycle[p])
		var bottoms: PackedFloat32Array = prov_bottoms[p]

		for k in range(bottoms.size()):
			if in_cycle < bottoms[k]:
				rock = prov_rocks[p][k]
				break

	if rock == limestone and depth > prov_marble_depth[p]:
		rock = marble

	return rock


# The rocks.json name -> id map: kept so bedrock_name_at can name the rock and layered_rock can turn limestone to marble.
func set_rock_ids(rock_ids: Dictionary) -> void:
	rock_names = {}

	for rock_name in rock_ids:
		rock_names[int(rock_ids[rock_name])] = str(rock_name)

	limestone_id = int(rock_ids.get("limestone", -1))
	marble_id = int(rock_ids.get("marble", -1))


# The rock at the bedrock surface under a spot on the ground (rocks.json name: the layered rock of the province there, as a bare column of
# ground shows it; intrusions and vents are not looked at), "" on a placeholder tile. A boulder's own rock (Dave 10 Nov 2026: limestone
# for Lime powder and Concrete comes from boulders over limestone, chalk or marble; boulders.json ore "rocks").
func bedrock_name_at(pos: Vector3) -> String:
	if placeholder or province.is_empty():
		return ""

	var p: int = int(province[nearest(pos.x, pos.z)])

	if p >= prov_datum.size():
		return ""

	var depth: float = prov_datum[p] + offset_at(pos.x, pos.z) - (pos.y - cover_at(pos.x, pos.z))
	return str(rock_names.get(layered_rock(p, maxf(depth, 0.0), limestone_id, marble_id), ""))


# Depth below `depth` at which the layered rock next changes (meters, > 0).
func next_boundary(p: int, depth: float) -> float:
	depth = maxf(depth, 0.0)

	if depth >= prov_repeat_to[p]:
		return INF

	var cycle: float = prov_cycle[p]
	var start: float = floor(depth / cycle) * cycle
	var in_cycle: float = depth - start
	var bottoms: PackedFloat32Array = prov_bottoms[p]
	var step: float = cycle - in_cycle

	for k in range(bottoms.size()):
		if in_cycle < bottoms[k]:
			step = bottoms[k] - in_cycle
			break

	step = minf(step, prov_repeat_to[p] - depth)

	if depth < prov_marble_depth[p]:
		step = minf(step, prov_marble_depth[p] - depth + 0.001)

	return maxf(step, 0.001)


# ---------------------------------------------------------------- lists

func _load_provinces(list: Array, rules: Dictionary, rock_ids: Dictionary) -> void:
	var meta: Dictionary = rules["geology"]["metamorphism"]

	for entry in list:
		prov_index_of[str(entry["id"])] = prov_datum.size()
		prov_datum.append(float(entry["datum_m"]))
		prov_cycle.append(maxf(float(entry["cycle_m"]), 1.0))
		prov_repeat_to.append(maxf(float(entry["repeat_to_m"]), float(entry["cycle_m"])))
		prov_marble_depth.append(float(meta["fold_belt_marble_depth_m"]) if str(entry["kind"]) == "fold_belt" else INF)
		prov_base.append(int(rock_ids[str(entry["base_rock"])]))
		var bottoms: PackedFloat32Array = PackedFloat32Array()
		var rocks: PackedInt32Array = PackedInt32Array()

		for layer in entry["layers"]:
			bottoms.append(float(layer["top_m"]) + float(layer["thickness_m"]))
			rocks.append(int(rock_ids[str(layer["rock"])]))

		prov_bottoms.append(bottoms)
		prov_rocks.append(rocks)


func _load_bodies(list: Array, rules: Dictionary) -> void:
	var meta: Dictionary = rules["geology"]["metamorphism"]

	for feature in list:
		var kind: String = str(feature["type"])

		if kind == "intrusion":
			var aureole: float = maxf(float(meta["aureole_share"]) * float(feature["radius_b_m"]), float(meta["aureole_min_m"]))
			var radius: float = maxf(float(feature["radius_a_m"]), float(feature["radius_b_m"])) + aureole
			var center: Vector2 = Vector2(float(feature["center"][0]), float(feature["center"][1]))
			bodies.append({
				"kind": 0,
				"center": center,
				"angle": float(feature["angle"]),
				"ra": float(feature["radius_a_m"]),
				"rb": float(feature["radius_b_m"]),
				"aureole": aureole,
				"top": float(feature["top_y"]),
				"roof_drop": float(feature["roof_drop_m"]),
				"bottom": float(feature["bottom_y"]),
				"aureole_top": float(feature["top_y"]) + float(meta["aureole_above_top_m"]),
				"rect": Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0),
			})
		elif kind == "volcanic_vent" or kind == "volcanic_pipe":
			var center: Vector2 = Vector2(float(feature["center"][0]), float(feature["center"][1]))
			var radius: float = float(feature["radius_m"])
			bodies.append({
				"kind": 1,
				"center": center,
				"radius": radius,
				"top": float(feature["top_y"]),
				"bottom": float(feature["bottom_y"]),
				"rect": Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0),
			})


func _load_ores(list: Array, resource_ids: Dictionary, rock_ids: Dictionary) -> void:
	for ore in list:
		var shape: String = str(ore["shape"])
		var entry: Dictionary = ore.duplicate()
		entry["resource_id"] = int(resource_ids.get(str(ore["resource"]), 0))

		if entry["resource_id"] == 0:
			continue

		entry["code"] = ["lens", "halo", "pipe", "vein", "placer", "layer", "scatter"].find(shape)

		if ore.has("host_rock"):
			entry["host_id"] = int(rock_ids.get(str(ore["host_rock"]), -1))

		match shape:
			"lens":
				var center: Vector2 = Vector2(float(ore["center"][0]), float(ore["center"][2]))
				var r: float = maxf(float(ore["radius_a_m"]), float(ore["radius_b_m"]))
				entry["rect"] = Rect2(center - Vector2(r, r), Vector2(r, r) * 2.0)
				entry["mid"] = center
				entry["size_m"] = r
				entry["y_min"] = float(ore["center"][1]) - 0.5 * float(ore["thickness_m"])
				entry["y_max"] = float(ore["center"][1]) + 0.5 * float(ore["thickness_m"])
			"halo":
				var center: Vector2 = Vector2(float(ore["center"][0]), float(ore["center"][1]))
				var r: float = maxf(float(ore["radius_a_m"]), float(ore["radius_b_m"]))
				entry["rect"] = Rect2(center - Vector2(r, r), Vector2(r, r) * 2.0)
				entry["mid"] = center
				entry["size_m"] = r
				entry["y_min"] = float(ore["top_y"]) - 2.0 * float(ore["thickness_m"])
				entry["y_max"] = float(ore["top_y"])
			"pipe":
				var center: Vector2 = Vector2(float(ore["center"][0]), float(ore["center"][1]))
				var r: float = float(ore["radius_m"])
				entry["rect"] = Rect2(center - Vector2(r, r), Vector2(r, r) * 2.0)
				entry["mid"] = center
				entry["size_m"] = r
				entry["y_min"] = float(ore["bottom_y"])
				entry["y_max"] = float(ore["top_y"])
			"vein":
				var a: Vector2 = Vector2(float(ore["points"][0][0]), float(ore["points"][0][1]))
				var b: Vector2 = Vector2(float(ore["points"][1][0]), float(ore["points"][1][1]))
				var reach: float = absf(float(ore["top_y"]) - float(ore["bottom_y"])) / maxf(tan(deg_to_rad(float(ore["dip_deg"]))), 0.05) + float(ore["width_m"])
				entry["rect"] = Rect2(a, Vector2.ZERO).expand(b).grow(reach)
				entry["trace"] = PackedVector2Array([a, b])   # for the boulder ore score (ore_at)
				entry["y_min"] = float(ore["bottom_y"])
				entry["y_max"] = float(ore["top_y"])
			"layer", "scatter":
				if not prov_index_of.has(str(ore["province"])):
					continue

				entry["province_index"] = prov_index_of[str(ore["province"])]
				entry["rect"] = Rect2(x0, z0, float(samples - 1) * spacing_m, float(samples - 1) * spacing_m)
				entry["y_min"] = -INF
				entry["y_max"] = INF
			"placer":
				var points: PackedVector2Array = PackedVector2Array()

				for point in ore["points"]:
					points.append(Vector2(float(point[0]), float(point[1])))

				entry["polyline"] = points
				var rect: Rect2 = Rect2(points[0], Vector2.ZERO)

				for point in points:
					rect = rect.expand(point)

				entry["rect"] = rect.grow(float(ore.get("width_m", 10.0)))
				entry["y_min"] = -INF
				entry["y_max"] = INF
			_:
				continue

		ores.append(entry)
		ore_names[str(ore["resource"])] = true


# The ore a boulder at `pos` (on the ground) is an outcrop of, among the bodies whose resource is a key of `names` (boulders.json ore items), or ""
# (Jamie's tin check, 10 Nov 2026: the server took the first body whose box held the spot, and a layer or scatter body's box is the whole tile, so on
# tile 3,4 every outcrop was coal and tin and copper never showed; elsewhere a gem or flint body that boulders do not carry came first and hid the rest).
# A compact body (lens, halo, pipe, vein, placer) comes first: of those holding the spot the smallest (a copper lens inside a wide tin halo is copper where
# it sits; Jamie's spawn simulation, 10 Nov 2026), else the nearest within `reach` measured in its own size; else a layer or scatter band of the province under the spot
# whose band comes within `depth_m` below the bedrock surface there (a coal seam shows where it nears the ground, not over the whole province).
func ore_at(pos: Vector3, reach: float, names: Dictionary, depth_m: float) -> String:
	if placeholder:
		return ""

	# None of the asked ores in this tile: no body can match, compact or layer, so the answer is "" without walking the bodies (Lane B 21 Nov
	# 2026: the starter tile has no iron body, and every scatter cell's iron rock look walked all 81 of its bodies twice to find that out).
	var asked: bool = false

	for wanted in names:
		if ore_names.has(wanted):
			asked = true
			break

	if not asked:
		return ""

	var flat: Vector2 = Vector2(pos.x, pos.z)
	var best: String = ""
	var best_m: float = INF   # rank of the best body so far (lower wins)

	for ore in ores:
		var name: String = str(ore.get("resource", ""))

		if int(ore["code"]) >= ORE_FIRST_LAYER or not names.has(name):
			continue

		if not (ore["rect"] as Rect2).grow(reach).has_point(flat):
			continue

		# A pipe is a vertical body: it shows at the ground only where its top comes within depth_m of the bedrock surface (a salt dome buried
		# 80 to 600 m gives no rock salt at the surface; 10 Nov 2026).
		if int(ore["code"]) == ORE_PIPE and float(ore.get("y_max", INF)) < pos.y - cover_at(pos.x, pos.z) - depth_m:
			continue

		var score: float = _ore_score(ore, flat, reach)
		var size: float = float(ore.get("size_m", 0.5 * float(ore.get("width_m", 2.0))))
		var rank: float = size if score <= 1.0 else 1.0e9 + score   # inside a body: the smallest body holding the spot; else the nearest in its own size

		if score < INF and rank < best_m:
			best_m = rank
			best = name

	if best != "" or province.is_empty():
		return best

	var p: int = int(province[nearest(pos.x, pos.z)])

	if p >= prov_datum.size():
		return ""

	var top: float = prov_datum[p] + offset_at(pos.x, pos.z)
	var bed: float = pos.y - cover_at(pos.x, pos.z)

	for ore in ores:
		var name: String = str(ore.get("resource", ""))

		if int(ore["code"]) >= ORE_FIRST_LAYER and int(ore.get("province_index", -1)) == p and names.has(name) and _band_near(ore, top, bed, depth_m):
			return name

	return ""


# How far a spot is from a compact ore body, in the body's own size: under 1 inside it. Round bodies (lens, halo, pipe) by their centre and largest
# radius; a vein by its trace and a placer by its line, over half their width. INF beyond reach of it: past size + reach for a round body, past
# half the width + reach for a line (Sonny 10 Nov 2026: before, only the line's grown box limited it, so a box corner up to ~100 m off a placer
# line still counted).
static func _ore_score(ore: Dictionary, flat: Vector2, reach: float) -> float:
	if ore.has("mid"):
		var gap: float = flat.distance_to(ore["mid"])
		return gap / maxf(float(ore["size_m"]), 1.0) if gap <= float(ore["size_m"]) + reach else INF

	var line: PackedVector2Array = ore.get("trace", ore.get("polyline", PackedVector2Array()))
	var best: float = INF

	for n in range(line.size() - 1):
		best = minf(best, Geometry2D.get_closest_point_to_segment(flat, line[n], line[n + 1]).distance_to(flat))

	var half: float = 0.5 * float(ore.get("width_m", 2.0))
	return best / maxf(half, 1.0) if best <= half + reach else INF


# Whether a band of a layer or scatter body (one every cycle_m from depth_below_datum_m under the province top `top`, until repeat_to_m) has rock
# between `bed` - `depth_m` and the bedrock surface `bed`.
static func _band_near(ore: Dictionary, top: float, bed: float, depth_m: float) -> bool:
	var start: float = float(ore.get("depth_below_datum_m", 0.0))
	var cycle: float = maxf(float(ore.get("cycle_m", 1.0e9)), 0.01)
	var thickness: float = float(ore.get("thickness_m", 0.0))
	var repeat_to: float = float(ore.get("repeat_to_m", start + 0.001))
	# The first band whose bottom is at or below the bedrock surface: top - depth - thickness <= bed.
	var n: int = maxi(ceili((top - bed - thickness - start) / cycle), 0)
	var depth_top: float = start + float(n) * cycle
	return depth_top < repeat_to and top - depth_top >= bed - depth_m


# The goblin den node of each cave in one tile's list (parallel to it; -1 for none). A cave's own rule is goblin_den_node; on top of it the tile's
# first spring cave with a dry spot always holds a den (Sonny 9 Nov 2026, docs/design/cave_dens_after_rebuild_design.md section 5), so a tile with
# any spring cave that has a dry branch has goblins whatever the id hash says. The server, every client and island_checks all read it from here.
static func goblin_den_nodes(list: Array) -> Array:
	var nodes: Array = []
	var floor_given: bool = false

	for cave in list:
		var node: int = goblin_den_node(cave)

		if not floor_given and str(cave.get("cave_kind", "")) == "spring_cave" and not (cave.get("nodes", []) as Array).is_empty():
			var dry: int = dry_den_node(cave)

			if dry >= 0:
				node = dry
				floor_given = true

		nodes.append(node)

	return nodes


# The animal that dens in a cave without goblins ("" for none): ANIMAL_DEN_PERCENT of the inland caves with passages, picked by the cave's id (a hash
# apart from the goblins' so the two shares do not line up), the animal by the cave's size. The server, the client's dressing and island_checks agree.
static func animal_den_species(cave: Dictionary) -> String:
	var kind: String = str(cave.get("cave_kind", ""))
	var id: String = str(cave.get("id", ""))

	if not GOBLIN_DEN_CAVES.has(kind) or (cave.get("nodes", []) as Array).size() < 2 or absi(hash(id + "/animal_den")) % 100 >= ANIMAL_DEN_PERCENT:
		return ""

	return str(ANIMAL_DEN_BY_SIZE.get("large" if kind == "lava_tube" else str(cave.get("size", "small")), ""))


# The node an animal beds down at: the cave's last dry den spot, else its den nearest the entrance, else the second node in; -1 when there is none.
static func animal_den_node(cave: Dictionary) -> int:
	var dry: int = dry_den_node(cave)

	if dry >= 0:
		return dry

	for den in cave.get("dens", []):
		if str(den.get("where", "")) == "near_entrance":
			return int(den["node"])

	return 1 if (cave.get("nodes", []) as Array).size() > 1 else -1


# A cave's animal den (Dave 19 Nov 2026): its mouth goes in animal_den_mouths for the server, and the signs a player reads from outside go in
# cave_bones: droppings a few metres in from the mouth, to the side of any stream, old bones there too for a bear or a wolf (they bring kills home),
# and a trampled bed of leaves, grass and fur at the den spot.
func _add_animal_den(cave: Dictionary, mouth_node: int) -> void:
	var sp: String = animal_den_species(cave)

	if sp == "":
		return

	var nodes: Array = cave["nodes"]
	var mouth: Array = nodes[mouth_node]

	var inner: Array = mouth

	for segment in cave["segments"]:
		if int(segment[0]) == mouth_node or int(segment[1]) == mouth_node:
			inner = nodes[int(segment[1]) if int(segment[0]) == mouth_node else int(segment[0])]
			break

	var listed: PackedVector2Array = animal_den_mouths.get(sp, PackedVector2Array())
	var door: Vector2 = den_doorstep(Vector2(float(mouth[0]), float(mouth[2])), Vector2(float(inner[0]), float(inner[2])))
	listed.append(door)
	animal_den_mouths[sp] = listed   # a packed array is copied on read, so it goes back in
	var den: int = animal_den_node(cave)
	var floor_path: PackedVector3Array = cave_floor_path(cave, mouth_node, den) if den >= 0 else PackedVector3Array()
	var walk: PackedVector3Array = PackedVector3Array()

	if floor_path.size() >= 2:
		walk.append(Vector3(door.x, floor_path[0].y, door.y))
		walk.append_array(floor_path)

	var paths: Array = animal_den_paths.get(sp, [])
	paths.append(walk)
	animal_den_paths[sp] = paths

	var a: Vector3 = Vector3(float(mouth[0]), float(mouth[1]) - 0.5 * float(mouth[4]), float(mouth[2]))
	var b: Vector3 = Vector3(float(inner[0]), float(inner[1]) - 0.5 * float(inner[4]), float(inner[2]))
	var along: Vector3 = Vector3(b.x - a.x, 0.0, b.z - a.z)
	along = along.normalized() if along.length() > 0.01 else Vector3.FORWARD
	var side: Vector3 = Vector3(-along.z, 0.0, along.x) * 0.35 * minf(float(mouth[3]), float(inner[3]))   # off the stream's ribbon (0.3 of the width each side)
	var spot: Vector3 = a.lerp(b, 0.6) + side
	var yaw: float = fposmod(float(absi(hash(str(cave.get("id", ""))))) * 0.001, TAU)
	cave_bones.append_array(PackedFloat32Array([spot.x, spot.y, spot.z, DEN_SIGN_DROPPINGS, yaw]))

	if sp != "fox":
		var bones_at: Vector3 = a.lerp(b, 0.8) - side
		cave_bones.append_array(PackedFloat32Array([bones_at.x, bones_at.y, bones_at.z, 0.0, yaw + 2.1]))

	# A bear cave whose den is joined to its mouth holds old remains with an heirloom at the den (G5 slice 3); a human skull among the bones
	# near the mouth tells a player from outside (cave_bones kind 1, the old human bones look).
	if sp == "bear" and walk.size() >= 2:
		cave_finds.append(walk[walk.size() - 1])
		var skull_at: Vector3 = a.lerp(b, 0.4) - side   # nearer the mouth than the other bones (0.8): seen from the doorstep
		cave_bones.append_array(PackedFloat32Array([skull_at.x, skull_at.y, skull_at.z, 1.0, yaw + 0.6]))

	if den >= 0:
		var dn: Array = nodes[den]
		cave_bones.append_array(PackedFloat32Array([float(dn[0]), float(dn[1]) - 0.5 * float(dn[4]), float(dn[2]), DEN_SIGN_BEDDING, yaw + 1.3]))


# An abandoned mine's guardian walk (docs/TODO.md G5 slice 2; server_mine_guards.gd), under the key "mine" in animal_den_mouths and
# animal_den_paths (server only; no species is called "mine", so no top-up spawn reads it): the doorstep outside the mouth, the mouth's floor,
# the floor path from the open cut's end (node 1; node 0 hangs 3 m out over the hillside) to the passage node off the hoard's room, then the
# room's floor where the old chest stands. No walk when the hoard node is not joined to the mouth.
func _add_mine_guard_walk(cave: Dictionary) -> void:
	var nodes: Array = cave.get("nodes", [])
	var at: Array = cave.get("hoard_at", [])

	if nodes.size() < 2 or at.size() != 3 or (cave.get("mouth", []) as Array).size() != 3:
		return

	var floor_path: PackedVector3Array = cave_floor_path(cave, 1, int(cave.get("hoard_node", -1)))

	if floor_path.is_empty():
		return

	var mouth: Vector3 = Vector3(float(cave["mouth"][0]), float(cave["mouth"][1]), float(cave["mouth"][2]))
	var door: Vector2 = den_doorstep(Vector2(mouth.x, mouth.z), Vector2(floor_path[0].x, floor_path[0].z))
	var walk: PackedVector3Array = PackedVector3Array([Vector3(door.x, mouth.y, door.y), mouth])
	walk.append_array(floor_path)
	var hoard: Vector3 = Vector3(float(at[0]), float(at[1]), float(at[2]))

	if hoard.distance_to(walk[walk.size() - 1]) > 0.1:
		walk.append(hoard)

	var listed: PackedVector2Array = animal_den_mouths.get("mine", PackedVector2Array())
	listed.append(door)
	animal_den_mouths["mine"] = listed   # a packed array is copied on read, so it goes back in
	var paths: Array = animal_den_paths.get("mine", [])
	paths.append(walk)
	animal_den_paths["mine"] = paths


# Where the server puts a den's animals: on the ground just outside the mouth's cut (world audit 23 Nov 2026: at the mouth itself 8 of 10 new
# den animals stood 0.3 to 0.9 m over the cut floor, because animals walk the tile heights, which do not know the cave). From the mouth
# outward, away from the passage, to the first point outside every cave opening (in_cave_opening); the mouth itself when none is found in 12 m.
func den_doorstep(mouth: Vector2, inner: Vector2) -> Vector2:
	var out: Vector2 = mouth - inner
	out = out.normalized() if out.length() > 0.01 else Vector2(1.0, 0.0)

	for step in range(1, 13):
		var at: Vector2 = mouth + out * float(step)

		if not in_cave_opening(at.x, at.y):
			return at

	return mouth


# The tile's ground springs ({pos [x, y, z], m3_s, cover}, tile_sites._make_record_springs), in the file's order: the order gives each spring's
# cover its item numbers (flora_placer SPRING_BASE), so it never changes. A tile baked by the rules has none.
func _load_springs(list: Array) -> void:
	ground_springs = []

	for spring in list:
		var pos: Array = spring.get("pos", [])

		if pos.size() == 3:
			ground_springs.append([Vector3(float(pos[0]), float(pos[1]), float(pos[2])), float(spring.get("m3_s", 0.0)), str(spring.get("cover", "")), float(spring.get("dry_m3_s", spring.get("m3_s", 0.0)))])


# The node of a cave's goblin den, or -1 for none (Dave 7 Nov 2026): a dry spot deep in an inland cave, in GOBLIN_DEN_PERCENT of them, picked by the
# cave's id so the server, every client and island_checks agree. A spring cave's den is the end of its last dry side branch, never its stream
# passage; a karst cave or lava tube's is its last dead end (no stream: all of it is dry). On a tile baked from the water record the spring caves
# are the only caves with passages (docs/design/cave_dens_after_rebuild_design.md). A goblin camp's own cave (CampCaves, cave_kind "camp_cave") is not one of GOBLIN_DEN_CAVES, so it has none.
static func goblin_den_node(cave: Dictionary) -> int:
	var kind: String = str(cave.get("cave_kind", ""))

	if not GOBLIN_DEN_CAVES.has(kind) or (cave.get("nodes", []) as Array).is_empty() or absi(hash(str(cave.get("id", "")))) % 100 >= GOBLIN_DEN_PERCENT:
		return -1

	return dry_den_node(cave)


# The node of a cave's last dry den spot whatever the goblin share: a spring cave's last dry side branch, any other cave's last dead end; -1 for none.
static func dry_den_node(cave: Dictionary) -> int:
	var want: String = "branch" if str(cave.get("cave_kind", "")) == "spring_cave" else "dead_end"
	var found: int = -1

	for den in cave.get("dens", []):
		if str(den.get("where", "")) == want:
			found = int(den["node"])

	return found


func _load_caves(list: Array) -> void:
	cave_streams = PackedFloat32Array()
	cave_pool_shapes = PackedFloat32Array()
	cave_openings = []
	cave_mouths = []
	cave_dens = PackedVector3Array()
	goblin_dens = PackedVector3Array()
	goblin_den_mouths = PackedVector2Array()
	goblin_den_paths = []
	animal_den_mouths = {}
	animal_den_paths = {}
	cave_bones = PackedFloat32Array()
	cave_formations = PackedFloat32Array()
	cave_scatter = PackedFloat32Array()
	_cave_scatter_cells = {}
	_cave_sources = []
	cave_finds = PackedVector3Array()
	_cave_scatter_built = false
	_cave_water_cells = {}

	var den_nodes: Array = goblin_den_nodes(list)

	for cave_index in list.size():
		var cave: Dictionary = list[cave_index]

		for bone in cave.get("bones", []):
			var at: Array = bone["pos"]
			cave_bones.append_array(PackedFloat32Array([float(at[0]), float(at[1]), float(at[2]), 1.0 if str(bone["kind"]) == "human" else 0.0, float(bone.get("yaw", 0.0))]))

		for row in cave.get("timbers", []):   # a mine's timber sets, props and fallen sets (cave_bones kinds 6 to 8)
			cave_bones.append_array(PackedFloat32Array(row))

		for form in cave.get("formations", []):
			var at: Array = form["pos"]
			cave_formations.append_array(PackedFloat32Array([float(at[0]), float(at[1]), float(at[2]), 1.0 if str(form["kind"]) == "stalactite" else 0.0, float(form["height_m"]), float(form["radius_m"])]))

		var nodes: Array = cave["nodes"]

		if str(cave.get("cave_kind", "")) == "spring_cave" and not nodes.is_empty():
			spring_mouths.append(Vector2(float(nodes[0][0]), float(nodes[0][2])))
		for entrance in cave.get("entrances", []):
			var entrance_node: Array = nodes[int(entrance)]
			var mouth: Vector3 = Vector3(float(entrance_node[0]), float(entrance_node[1]), float(entrance_node[2]))
			var mouth_kind: int = CaveClimate.LEVEL

			for segment in cave["segments"]:
				if int(segment[0]) == int(entrance) or int(segment[1]) == int(entrance):
					var inner_node: Array = nodes[int(segment[1]) if int(segment[0]) == int(entrance) else int(segment[0])]
					mouth_kind = CaveClimate.kind_of(mouth, Vector3(float(inner_node[0]), float(inner_node[1]), float(inner_node[2])))
					break

			cave_mouths.append([mouth, mouth_kind])

			for segment in cave["segments"]:
				if int(segment[0]) == int(entrance) or int(segment[1]) == int(entrance):
					var na: Array = nodes[int(segment[0])]
					var nb: Array = nodes[int(segment[1])]
					var a: Vector2 = Vector2(float(na[0]), float(na[2]))
					var b: Vector2 = Vector2(float(nb[0]), float(nb[2]))
					var r: float = 0.5 * maxf(float(na[3]), float(nb[3])) + 2.0
					cave_openings.append([a, b, r, Rect2(a.min(b), (a.max(b) - a.min(b))).grow(r)])

		if str(cave.get("cave_kind", "")) == "spring_cave":
			_load_cave_stream(cave)

		for den in cave.get("dens", []):
			var dn: Array = nodes[int(den["node"])]
			cave_dens.append(Vector3(float(dn[0]), float(dn[1]) - 0.5 * float(dn[4]), float(dn[2])))

		# A goblin den (Dave 7 Nov 2026; goblin_den_nodes below). Dressed with litter (bones, sticks, thatch) and a small fire as cave_bones kinds 2 and 3.
		var goblin_node: int = int(den_nodes[cave_index])
		var mouth_node: int = int(cave["entrances"][0]) if not cave.get("entrances", []).is_empty() else 0

		if goblin_node >= 0:
			var gn: Array = nodes[goblin_node]
			var goblin_spot: Vector3 = Vector3(float(gn[0]), float(gn[1]) - 0.5 * float(gn[4]), float(gn[2]))
			goblin_dens.append(goblin_spot)
			goblin_den_mouths.append(Vector2(float(nodes[mouth_node][0]), float(nodes[mouth_node][2])))
			goblin_den_paths.append(cave_floor_path(cave, mouth_node, goblin_node))
			cave_bones.append_array(PackedFloat32Array([goblin_spot.x, goblin_spot.y, goblin_spot.z, 3.0, 0.0]))

			for k in GOBLIN_LITTER_PILES:
				var turn: float = TAU * float(k) / float(GOBLIN_LITTER_PILES) + 0.7
				cave_bones.append_array(PackedFloat32Array([goblin_spot.x + cos(turn) * GOBLIN_LITTER_RING_M, goblin_spot.y, goblin_spot.z + sin(turn) * GOBLIN_LITTER_RING_M, 2.0, fposmod(turn * 2.3, TAU)]))
		elif str(cave.get("cave_kind", "")) == "mine":
			_add_mine_guard_walk(cave)
		elif not nodes.is_empty():
			_add_animal_den(cave, mouth_node)

		var capsules: Array = []
		var chambers: Array = []
		var low: Vector3 = Vector3(INF, INF, INF)
		var high: Vector3 = Vector3(-INF, -INF, -INF)

		for segment in cave["segments"]:
			var na: Array = nodes[int(segment[0])]
			var nb: Array = nodes[int(segment[1])]
			var a: Vector3 = Vector3(float(na[0]), float(na[1]), float(na[2]))
			var b: Vector3 = Vector3(float(nb[0]), float(nb[1]), float(nb[2]))
			# Nodes hold full width and height; the capsule uses half of each.
			var rw: float = 0.5 * maxf(float(na[3]), float(nb[3]))
			var rh: float = 0.5 * maxf(float(na[4]), float(nb[4]))
			var reach: Vector3 = Vector3(rw, rh, rw) + Vector3.ONE
			var box: AABB = AABB(a.min(b) - reach, (a.max(b) - a.min(b)) + 2.0 * reach)
			capsules.append({"a": a, "b": b, "rw": rw, "rh": rh, "aabb": box})
			low = low.min(box.position)
			high = high.max(box.end)

		for chamber in cave["chambers"]:
			var node: Array = nodes[int(chamber["node"])]
			var center: Vector3 = Vector3(float(node[0]), float(node[1]), float(node[2]))
			var r: float = float(chamber["radius_m"])
			var rh: float = 0.5 * float(chamber["height_m"])
			var reach: Vector3 = Vector3(r, rh, r) + Vector3.ONE
			var box: AABB = AABB(center - reach, 2.0 * reach)
			chambers.append({"center": center, "r": r, "rh": rh, "aabb": box})
			low = low.min(box.position)
			high = high.max(box.end)

			if "spring" in chamber.get("features", []):
				for shape in spring_basin(str(cave.get("id", "")), node, chamber)["shapes"]:
					var basin_reach: Vector3 = Vector3(shape["r"], shape["rh"], shape["r"]) + Vector3.ONE
					var basin_box: AABB = AABB(shape["center"] - basin_reach, 2.0 * basin_reach)
					chambers.append({"center": shape["center"], "r": shape["r"], "rh": shape["rh"], "aabb": basin_box})
					low = low.min(basin_box.position)
					high = high.max(basin_box.end)

		if capsules.is_empty() and chambers.is_empty():
			continue

		_cave_sources.append(cave)

		caves.append({"id": str(cave["id"]), "aabb": AABB(low, high - low), "capsules": capsules, "chambers": chambers})

	build_cave_water_cells()


# Stones and boulders on one cave's floor, from a seed of the cave so they lie in the same places every time. Along each passage they lie on the floor of
# its section (an ellipse rw wide and rh tall round the middle line, as the cave is carved), to either side of a spring stream's ribbon (0.3 of the width
# each side, cave_streams.gd), boulders against the walls; in a chamber across its floor, never in a spring pool. A spot where the ground is below the
# cave's floor (the open cut at a mouth) gets nothing.
func _scatter_cave(cave: Dictionary) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash("%s/scatter" % str(cave.get("id", "")))
	var nodes: Array = cave["nodes"]

	for segment in cave["segments"]:
		var na: Array = nodes[int(segment[0])]
		var nb: Array = nodes[int(segment[1])]
		var a: Vector3 = Vector3(float(na[0]), float(na[1]), float(na[2]))
		var b: Vector3 = Vector3(float(nb[0]), float(nb[1]), float(nb[2]))
		var rw: float = 0.5 * maxf(float(na[3]), float(nb[3]))
		var rh: float = 0.5 * maxf(float(na[4]), float(nb[4]))
		var flat: Vector2 = Vector2(b.x - a.x, b.z - a.z)
		var length: float = flat.length()

		if length < 0.5:
			continue

		var side_dir: Vector2 = Vector2(-flat.y, flat.x) / length
		var stream: bool = str(segment[2]) == "water"

		for k in range(int(length / CAVE_STONE_EVERY_M)):
			var t: float = (float(k) + rng.randf()) * CAVE_STONE_EVERY_M / length
			var side: float = (1.0 if rng.randf() < 0.5 else -1.0) * (rng.randf_range(0.36, 0.7) if stream else rng.randf_range(0.0, 0.7))
			_add_cave_floor_spot(a.lerp(b, t), side_dir, side, rw, rh, 0, 0.0)

		for k in range(int(length / CAVE_BOULDER_EVERY_M)):
			var t: float = (float(k) + rng.randf()) * CAVE_BOULDER_EVERY_M / length
			var radius: float = clampf(rng.randf_range(0.25, 0.7), 0.25, 0.3 * rw)
			_add_cave_floor_spot(a.lerp(b, t), side_dir, (1.0 if rng.randf() < 0.5 else -1.0) * maxf(0.75 - radius / rw, 0.4), rw, rh, 1, radius)

	for chamber in cave["chambers"]:
		var node: Array = nodes[int(chamber["node"])]
		var centre: Vector3 = Vector3(float(node[0]), float(node[1]), float(node[2]))
		var r: float = float(chamber["radius_m"])
		var rh: float = 0.5 * float(chamber["height_m"])
		var pool_r: float = -1.0

		if "spring" in chamber.get("features", []):
			pool_r = float(spring_basin(str(cave.get("id", "")), node, chamber)["open_r"]) + 0.5

		var area: float = PI * r * r
		var count: int = int(area * (CAVE_STONE_PER_M2 + CAVE_BOULDER_PER_M2))

		for k in range(count):
			var boulder: bool = rng.randf() < CAVE_BOULDER_PER_M2 / (CAVE_STONE_PER_M2 + CAVE_BOULDER_PER_M2)
			var angle: float = rng.randf_range(0.0, TAU)
			var d: float = r * sqrt(rng.randf_range(0.0, 0.6))
			var radius: float = rng.randf_range(0.3, 0.9) if boulder else 0.0

			if pool_r > 0.0 and d < pool_r + radius:
				continue

			_add_cave_floor_spot(centre, Vector2(cos(angle), sin(angle)), d / r, r, rh, 1 if boulder else 0, radius)

	for row in cave.get("extra", []):   # a mine's spoil heap, fallen-set rubble and leftovers, placed by MineSites
		cave_scatter.append_array(PackedFloat32Array(row))


# A floor spot `side` (a share of the half width rw, either sign) out from `centre` along `side_dir` on a section rw wide and rh tall.
func _add_cave_floor_spot(centre: Vector3, side_dir: Vector2, side: float, rw: float, rh: float, kind: int, radius: float) -> void:
	var off: Vector2 = side_dir * side * rw
	var x: float = centre.x + off.x
	var z: float = centre.z + off.y
	var y: float = centre.y - rh * sqrt(maxf(1.0 - side * side, 0.0))

	if is_nan(height_at(x, z)) or height_at(x, z) < y + 0.5:
		return   # open to the sky here (a mouth's cut): the surface scatter covers it

	cave_scatter.append_array(PackedFloat32Array([x, y, z, float(kind), radius]))


# The floor a loose thing at p comes to rest on: the bottom of the cave air in the column through p, from just above p down, where the
# LOD 0 mesh has it; NAN when p is not in a cave's air. The air is every capsule and chamber of the caves round p as
# terrain_generator._carve_caves carves them (each squashed to a ball of its width, SDF = width - distance, over the ground's SDF), and the
# mesh floor is where that SDF, sampled on the 1 m voxel grid, crosses zero: found in the four voxel columns round p and blended. A spot
# laid on one shape's own floor floats where a lower shape (a junction, a deeper chamber, a spring pool's basin) cuts under it, and the voxel
# floor sits up to 0.3 m off the exact shape (world audit 23 Nov 2026: 12% of the cave stones floated, up to 3 m; 4% were buried).
func cave_floor_under(p: Vector3) -> float:
	var shapes: Array = []
	var probe: AABB = AABB(p - Vector3(1.5, CAVE_FLOOR_SEARCH_M, 1.5), Vector3(3.0, CAVE_FLOOR_SEARCH_M + 2.0, 3.0))

	for cave in caves:
		if not cave["aabb"].intersects(probe):
			continue

		for capsule in cave["capsules"]:
			if capsule["aabb"].intersects(probe):
				shapes.append(_air_shape(capsule["a"], capsule["b"], float(capsule["rw"]), float(capsule["rh"])))

		for chamber in cave["chambers"]:
			if chamber["aabb"].intersects(probe):
				shapes.append(_air_shape(chamber["center"], chamber["center"], float(chamber["r"]), float(chamber["rh"])))

	if shapes.is_empty() or _cave_sdf(shapes, p.x, p.y + 0.05, p.z) <= 0.0:
		return NAN

	var low: float = p.y + 0.05

	while low > p.y - CAVE_FLOOR_SEARCH_M and _cave_sdf(shapes, p.x, low - 0.5, p.z) > 0.0:
		low -= 0.5

	# The SDF on the 1 m voxel grid, blended across the four voxel columns round p (trilinear, as the mesh follows it): its highest
	# air-over-rock crossing at or under low + 1.5.
	var gx: float = floor(p.x)
	var gz: float = floor(p.z)
	var fx: float = p.x - gx
	var fz: float = p.z - gz
	var j: float = ceil(low + 1.5)
	var above: float = _grid_sdf(shapes, gx, gz, fx, fz, j)

	for _k in range(8):
		var under: float = _grid_sdf(shapes, gx, gz, fx, fz, j - 1.0)

		if above > 0.0 and under <= 0.0:
			return j - above / (above - under)

		above = under
		j -= 1.0

	return low


func _grid_sdf(shapes: Array, gx: float, gz: float, fx: float, fz: float, y: float) -> float:
	return lerpf(lerpf(_cave_sdf(shapes, gx, y, gz), _cave_sdf(shapes, gx + 1.0, y, gz), fx), lerpf(_cave_sdf(shapes, gx, y, gz + 1.0), _cave_sdf(shapes, gx + 1.0, y, gz + 1.0), fx), fz)


# A cave shape as the carve measures it: [a, b with y squashed, width, squash].
static func _air_shape(a: Vector3, b: Vector3, rw: float, rh: float) -> Array:
	var squash: float = rw / maxf(rh, 0.1)
	return [Vector3(a.x, a.y * squash, a.z), Vector3(b.x, b.y * squash, b.z), rw, squash]


# The carved SDF at a point (positive = air), the larger of the caves' and the ground's (terrain_generator._carve_caves keeps the larger).
func _cave_sdf(shapes: Array, x: float, y: float, z: float) -> float:
	var ground: float = height_at(x, z)
	var best: float = -INF if is_nan(ground) else y - ground

	for shape in shapes:
		var q: Vector3 = Vector3(x, y * float(shape[3]), z)
		best = maxf(best, float(shape[2]) - q.distance_to(Geometry3D.get_closest_point_to_segment(q, shape[0], shape[1])))

	return best


# The cave floor stones and boulders of the whole tile. The tile loader calls it on its worker before the tile is published (Steve 5 Nov 2026:
# built by the first scatter cell that asked, it held the server main thread 345 ms in Dave's PC lag run, cell (1666, 2136)).
# surface: (x, z) -> the ground height players stand on (terrain_generator.surface_height_on, the tile heights with the detail noise) for the
# spots in the open (a mine's spoil heap); without it they keep the tile height.
func build_cave_scatter(surface: Callable = Callable()) -> void:
	if _cave_scatter_built:
		return

	_cave_scatter_built = true

	for cave in _cave_sources:
		_scatter_cave(cave)

	for find in cave_finds:   # after every cave's rows, so each cell's earlier rows keep their numbers (the server's item keys)
		cave_scatter.append_array(PackedFloat32Array([find.x, find.y, find.z, 3.0, 0.0]))

	_seat_cave_scatter(surface)


# Every cave stone and mine leftover down onto the floor it would rest on (cave_floor_under), and every one in the open onto the ground. Only
# the height changes: the entries keep their number and order (the server's item keys) and x, z. A boulder stays as laid: its ore is read
# at its spot (server_items._boulder_ore), so moving it could change what it gives on a live world.
func _seat_cave_scatter(surface: Callable) -> void:
	@warning_ignore("integer_division")
	for n in range(cave_scatter.size() / 5):
		if int(cave_scatter[n * 5 + 3]) == 1:
			continue

		var p: Vector3 = Vector3(cave_scatter[n * 5], cave_scatter[n * 5 + 1], cave_scatter[n * 5 + 2])
		var ground: float = height_at(p.x, p.z)
		var rest: float = NAN

		if not is_nan(ground) and ground < p.y + 0.5:
			rest = float(surface.call(p.x, p.z)) if surface.is_valid() else NAN   # in the open (a mine's spoil heap), on the ground; NAN off this tile
		else:
			rest = cave_floor_under(p)

		if not is_nan(rest) and p.y - rest <= CAVE_SEAT_DROP_M:
			cave_scatter[n * 5 + 1] = rest   # a longer drop (into a spring pool's 20 m basin) keeps the spot as laid


# The cave floor stones and boulders whose spot lies in one scatter cell (cell_m square, as the server lays its loose things out): entry numbers into
# cave_scatter (5 floats each). The index by cell is built the first time it is asked for.
func cave_scatter_in(cell: Vector2i, cell_m: float) -> PackedInt32Array:
	build_cave_scatter()

	if cave_scatter.is_empty():
		return PackedInt32Array()

	if _cave_scatter_cell_m != cell_m:
		_cave_scatter_cell_m = cell_m
		_cave_scatter_cells = {}

		@warning_ignore("integer_division")
		for n in range(cave_scatter.size() / 5):
			var key: Vector2i = Vector2i(int(floor(cave_scatter[n * 5] / cell_m)), int(floor(cave_scatter[n * 5 + 2] / cell_m)))

			if not _cave_scatter_cells.has(key):
				_cave_scatter_cells[key] = PackedInt32Array()

			_cave_scatter_cells[key].append(n)

	return _cave_scatter_cells.get(cell, PackedInt32Array())


# The stream along a spring cave's floor: its "water" segments run from the mouth (lower) up to a spring (higher); each piece is stored upper end
# first, so the water runs from the first point to the second. Every spring gets a pool in its chamber.
# The floor points along a cave's skeleton from one node to another (a breadth-first walk over its segments): each node's floor is its middle
# line less half its height, the floor the carve leaves (terrain_generator.gd _carve_caves). Empty when the two are not joined. Goblins walk this
# path between the mouth and their den (docs/design/goblin_den_life_design.md); the skeleton is what is carved at every level (#555), so it is open.
static func cave_floor_path(cave: Dictionary, from_node: int, to_node: int) -> PackedVector3Array:
	var nodes: Array = cave.get("nodes", [])
	var out: PackedVector3Array = PackedVector3Array()

	if from_node < 0 or to_node < 0 or from_node >= nodes.size() or to_node >= nodes.size():
		return out

	var links: Dictionary = {}

	for segment in cave.get("segments", []):
		var a: int = int(segment[0])
		var b: int = int(segment[1])
		links[a] = (links.get(a, []) as Array) + [b]
		links[b] = (links.get(b, []) as Array) + [a]

	var came: Dictionary = {from_node: -1}
	var queue: Array = [from_node]

	while not queue.is_empty() and not came.has(to_node):
		var at: int = int(queue.pop_front())

		for next in links.get(at, []):
			if not came.has(int(next)):
				came[int(next)] = at
				queue.append(int(next))

	if not came.has(to_node):
		return out

	var chain: Array = []
	var step: int = to_node

	while step != -1:
		chain.push_front(step)
		step = int(came[step])

	for k in chain:
		var n: Array = nodes[int(k)]
		out.append(Vector3(float(n[0]), float(n[1]) - 0.5 * float(n[4]), float(n[2])))

	return out

func _load_cave_stream(cave: Dictionary) -> void:
	var nodes: Array = cave["nodes"]

	for segment in cave["segments"]:
		if str(segment[2]) != "water":
			continue

		var na: Array = nodes[int(segment[0])]
		var nb: Array = nodes[int(segment[1])]
		var a: Vector3 = Vector3(float(na[0]), float(na[1]) - 0.5 * float(na[4]), float(na[2]))
		var b: Vector3 = Vector3(float(nb[0]), float(nb[1]) - 0.5 * float(nb[4]), float(nb[2]))
		var top: Vector3 = b if b.y >= a.y else a
		var low: Vector3 = a if b.y >= a.y else b
		cave_streams.append_array(PackedFloat32Array([top.x, top.y, top.z, low.x, low.y, low.z, minf(float(na[3]), float(nb[3]))]))

	for spring in cave.get("springs", []):
		var node: Array = nodes[int(spring["node"])]
		var floor_y: float = float(node[1]) - 0.5 * float(node[4])
		var radius: float = 1.5
		var deep: float = 0.0
		var shapes: Array = []

		# The chamber is carved as an ellipsoid round the node; the pool's basin goes CAVE_POOL_DEPTH_M down below its surface (spring_basin).
		for chamber in cave["chambers"]:
			if int(chamber["node"]) == int(spring["node"]):
				var basin: Dictionary = spring_basin(str(cave.get("id", "")), node, chamber)
				floor_y = float(basin["surface_y"])
				radius = float(basin["open_r"])
				deep = CAVE_POOL_DEPTH_M
				shapes = basin["shapes"]

		if shapes.is_empty():   # a spring with no chamber: a shallow pool round it
			shapes = [{"center": Vector3(float(node[0]), floor_y, float(node[2])), "r": radius, "rh": CAVE_POOL_M}]

		for shape in shapes:
			var c: Vector3 = shape["center"]
			cave_pool_shapes.append_array(PackedFloat32Array([c.x, c.y, c.z, float(shape["r"]), float(shape["rh"]), floor_y]))

		# The fourth float (unused before) carries the pool's depth below its surface, so the client can let the player swim in it.
		cave_streams.append_array(PackedFloat32Array([float(node[0]), floor_y, float(node[2]), deep, 0.0, 0.0, -radius]))


# A spring chamber's pool (Dave's QA list BUG-008; his answer 4 Nov 2026: keep the chamber as it is, make the pool 20 m deep, a varied natural shape).
# The surface lies CAVE_POOL_M above the chamber's carved bottom. Under it the basin is carved as a few ellipsoids from a seed of the cave and node: a main
# bowl that opens at the surface (at least half the chamber's radius across) and reaches CAVE_POOL_DEPTH_M down, swelling wider below the rim, and two
# lobes off to the sides lower down, so no two pools are the same shape. Returns {"surface_y", "open_r", "shapes": [{"center", "r", "rh"}]}.
static func spring_basin(cave_id: String, node: Array, chamber: Dictionary) -> Dictionary:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash("%s/%d/pool" % [cave_id, int(chamber.get("node", 0))])
	var chamber_r: float = float(chamber.get("radius_m", 4.0))
	var rh: float = 0.5 * float(chamber.get("height_m", 4.0))
	var surface_y: float = float(node[1]) - rh + CAVE_POOL_M
	var up: float = clampf(1.0 - CAVE_POOL_M / maxf(rh, 0.5), 0.0, 1.0)
	var open_r: float = maxf(maxf(chamber_r * sqrt(1.0 - up * up), 0.5 * chamber_r) * rng.randf_range(0.9, 1.15), 1.5)
	# Main bowl: its top 0.1 x depth above the surface (inside the chamber's air), its bottom CAVE_POOL_DEPTH_M below; wide enough that it is open_r across at the surface.
	var bowl_rh: float = 0.55 * CAVE_POOL_DEPTH_M
	var bowl_y: float = surface_y - 0.45 * CAVE_POOL_DEPTH_M
	var bowl_r: float = open_r / sqrt(1.0 - pow(0.45 / 0.55, 2.0))
	var shapes: Array = [{"center": Vector3(float(node[0]), bowl_y, float(node[2])), "r": bowl_r, "rh": bowl_rh}]

	for lobe in range(2):
		var angle: float = rng.randf_range(0.0, TAU)
		var out: float = bowl_r * rng.randf_range(0.3, 0.6)
		var lobe_rh: float = CAVE_POOL_DEPTH_M * rng.randf_range(0.25, 0.4)
		var lobe_y: float = surface_y - CAVE_POOL_DEPTH_M * rng.randf_range(0.45, 0.75)
		lobe_y = minf(lobe_y, surface_y - 1.0 - lobe_rh)         # a lobe stays under the surface: the rim is the main bowl's
		lobe_y = maxf(lobe_y, surface_y - CAVE_POOL_DEPTH_M + lobe_rh)   # and above the bottom
		shapes.append({"center": Vector3(float(node[0]) + cos(angle) * out, lobe_y, float(node[2]) + sin(angle) * out), "r": bowl_r * rng.randf_range(0.5, 0.8), "rh": lobe_rh})

	return {"surface_y": surface_y, "open_r": open_r, "shapes": shapes}


# The nearest cave mouth to a point (world x and z wrapped onto this tile's frame): [straight distance m, CaveClimate kind], or [INF, 0] with none.
func nearest_cave_mouth(point: Vector3) -> Array:
	var best: Array = [INF, CaveClimate.LEVEL]

	for mouth in cave_mouths:
		var d: float = (mouth[0] as Vector3).distance_to(point)

		if d < float(best[0]):
			best = [d, int(mouth[1])]

	return best


# Whether a point is in ground a cave mouth opened (flora keeps out: the plants stand on the tile heights, which do not know the cave).
func in_cave_opening(x: float, z: float) -> bool:
	var p: Vector2 = Vector2(x, z)

	for opening in cave_openings:
		if not opening[3].has_point(p):
			continue

		if p.distance_to(Geometry2D.get_closest_point_to_segment(p, opening[0], opening[1])) < float(opening[2]):
			return true

	return false


# Whether a point (feet, world x and z wrapped onto this tile's frame) is inside a cave with rock over it: within `margin` m of one of the
# carved passages or chambers (the shapes as carved at full detail) and at least `roof_m` under the ground over it, so the open part of a mouth
# is not inside (Jamie's caves page, #664: a cave is full cover from rain and wind, and its air sits at the year's mean temperature).
func in_cave(p: Vector3, roof_m: float = 2.0, margin: float = 1.0) -> bool:
	if caves.is_empty() or height_at(p.x, p.z) - p.y < roof_m:
		return false

	for cave in caves:
		if not (cave["aabb"] as AABB).grow(margin).has_point(p):
			continue

		for capsule in cave["capsules"]:
			if not (capsule["aabb"] as AABB).grow(margin).has_point(p):
				continue

			var squash: float = float(capsule["rw"]) / maxf(float(capsule["rh"]), 0.1)   # as _carve_caves: the passage is an ellipse in section
			var a: Vector3 = capsule["a"]
			var b: Vector3 = capsule["b"]
			var q: Vector3 = Vector3(p.x, p.y * squash, p.z)
			a.y *= squash
			b.y *= squash

			if q.distance_to(Geometry3D.get_closest_point_to_segment(q, a, b)) - float(capsule["rw"]) < margin:
				return true

		for chamber in cave["chambers"]:
			if not (chamber["aabb"] as AABB).grow(margin).has_point(p):
				continue

			var c: Vector3 = chamber["center"]
			var squash_c: float = float(chamber["r"]) / maxf(float(chamber["rh"]), 0.1)

			if Vector3(p.x - c.x, (p.y - c.y) * squash_c, p.z - c.z).length() - float(chamber["r"]) < margin:
				return true

	return false


# Whether a point is in a spring cave pool (Dave 4 Nov, BUG-008: those pools are icy).
func in_cave_pool(p: Vector3, margin: float = 1.0) -> bool:
	return not is_nan(cave_pool_surface(p, margin))


# The surface height of the spring cave pool a point is in, else NAN. The water is the pool's basin as carved (spring_basin: a main bowl that swells
# wider below the rim and two lobes) up to its surface; the point must be inside one of those ellipsoids grown by `margin` m, and no more than
# `margin` above the surface. (BUG-008: the old test was a cylinder of the rim's radius, which left up to half the water out of the cold.)
func cave_pool_surface(p: Vector3, margin: float = 1.0) -> float:
	@warning_ignore("integer_division")
	for n in range(cave_pool_shapes.size() / 6):
		var o: int = n * 6
		var surface: float = cave_pool_shapes[o + 5]

		if p.y > surface + margin:
			continue

		var r: float = cave_pool_shapes[o + 3] + margin
		var rh: float = cave_pool_shapes[o + 4] + margin
		var dx: float = p.x - cave_pool_shapes[o]
		var dy: float = p.y - cave_pool_shapes[o + 1]
		var dz: float = p.z - cave_pool_shapes[o + 2]

		if (dx * dx + dz * dz) / (r * r) + dy * dy / (rh * rh) <= 1.0:
			return surface

	return NAN


# The stream pieces and pools of cave_streams by CAVE_WATER_CELL_M square (entry numbers), so near_cave_water looks only at the pieces near
# a point. It looked at every piece of the tile, and the server asks it up to 80 times for one scatter cell's bank stones (lag run 5 Nov: 67-105 ms a cell).
func build_cave_water_cells() -> void:
	_cave_water_cells = {}

	@warning_ignore("integer_division")
	for n in range(cave_streams.size() / 7):
		var o: int = n * 7
		var width: float = cave_streams[o + 6]
		var a: Vector2 = Vector2(cave_streams[o], cave_streams[o + 2])
		var b: Vector2 = a if width < 0.0 else Vector2(cave_streams[o + 3], cave_streams[o + 5])
		var grow: float = -width if width < 0.0 else 0.5 * width
		var lo: Vector2i = Vector2i(((a.min(b) - Vector2(grow, grow)) / CAVE_WATER_CELL_M).floor())
		var hi: Vector2i = Vector2i(((a.max(b) + Vector2(grow, grow)) / CAVE_WATER_CELL_M).floor())

		for cz in range(lo.y, hi.y + 1):
			for cx in range(lo.x, hi.x + 1):
				var cell: Vector2i = Vector2i(cx, cz)

				if not _cave_water_cells.has(cell):
					_cave_water_cells[cell] = PackedInt32Array()

				_cave_water_cells[cell].append(n)


# Whether a point is within `reach` m of a spring cave's stream or pool (drinking and filling a container there, Dave 3 Nov 2026).
func near_cave_water(p: Vector3, reach: float) -> bool:
	if _cave_water_cells.is_empty():
		return false

	var lo: Vector2i = Vector2i((Vector2(p.x - reach, p.z - reach) / CAVE_WATER_CELL_M).floor())
	var hi: Vector2i = Vector2i((Vector2(p.x + reach, p.z + reach) / CAVE_WATER_CELL_M).floor())

	for cz in range(lo.y, hi.y + 1):
		for cx in range(lo.x, hi.x + 1):
			for n in _cave_water_cells.get(Vector2i(cx, cz), PackedInt32Array()):
				if _near_cave_piece(p, reach, n):
					return true

	return false


func _near_cave_piece(p: Vector3, reach: float, n: int) -> bool:
	var o: int = n * 7
	var a: Vector3 = Vector3(cave_streams[o], cave_streams[o + 1], cave_streams[o + 2])
	var width: float = cave_streams[o + 6]

	if width < 0.0:
		return p.distance_to(a) < reach - width

	var b: Vector3 = Vector3(cave_streams[o + 3], cave_streams[o + 4], cave_streams[o + 5])
	return p.distance_to(Geometry3D.get_closest_point_to_segment(p, a, b)) < reach + 0.5 * width
