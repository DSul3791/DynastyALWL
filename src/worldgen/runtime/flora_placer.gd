extends RefCounted

# Trees and plants at runtime (plan step 15, design Section 4.3).
#
# Flora is never baked. For any 256 m chunk it is worked out from the
# tile's biome and moisture maps, the ground shape and the tile's flora
# seed, so the server and anything else with the tile files get the same
# answer every time. Only removals are stored (by the server).
#
# Each species (data/tables/flora.json) is placed on its own jittered grid:
# one candidate per grid cell, kept with a probability set by the species'
# density for the biome under it, then checked against moisture, slope,
# altitude and water. A smooth world-wide noise field makes the woods
# patchy: trees thin out into glades, so forests are not an even spread.
#
# Spacing and shade (owner, 2026-10-18): every spot that passes is then kept
# or dropped in a fixed order: landmark trees (grove species, place_first),
# grown trees, young trees, shrubs, plants. A tree keeps others off by its
# crown grown with its height, so big old trees stand apart while young ones
# crowd, never closer than 6 ft. Some species also grow in dense stands
# ("stand": birch in groups of hundreds about 10 ft apart, alder and young
# firs in thickets, hazel in groups of clumps and the odd thicket). Young
# trees need light: none grow under a dense crown, and under a light one
# only shade-tolerant ones (firs, beech) grow freely.
# Shrubs are three times the table figures and tuck in under the trees,
# keeping only clear of trunks. Every species draws from its own random
# stream, seeded by the flora seed, the chunk and the species ID, and every
# cell draws the same numbers whether or not it is kept, so adding a
# species later or removing a tree never moves anything else.
#
# Grove species (flora.json "grove", the everember) ignore the per-hectare
# figure: they grow only in groves, packed spacing_m apart on their own grid.
# Groves sit on a world grid every_km across; each grid square holds one with
# the given chance, at a jittered spot, with a radius from radius_m. Inside a
# grove every candidate whose biome lists the species is kept (moisture,
# slope, altitude and water still apply). "fixed" adds groves by hand. "young_share" and "young_height_m"
# make that share of a species young, with heights from the young range.
#
# Slopes (owner, 2026-10-20, ART_DIRECTION.md section 8): hardwoods thin out gradually as the
# ground steepens toward hills and mountains; softwoods take their place (below); species with "montane"
# (the firs) add dense low patches on steep and ridge ground (stand cells that no circle uses);
# species with "ledge" may stand, stunted, on a flat ledge (fine surface slope under 0.3) of ground
# steeper than their limit. Cell numbers and species ids are unchanged, so removals stay valid.
#
# Softwood on the hills (Dave 12 Dec 2026, R-FLORA-SOFTWOOD-HILLS): softwoods fill the room the hardwoods leave. Each biome's softwood
# share goes from SOFT_FLAT on fertile flat land (a biome whose table is already SOFT_KEEP softwood keeps its own share) to SOFT_HILL on
# slopes past FOOT_TO, ridges, poor soil and the ground below a mountain, at about the table's total tree count (_soft_flat, _soft_hill).
# Softwoods stand poor soil twice as well (stony soil fully), keep full height to SOFT_TALL_TO slope, lean to the sunny or shaded side
# by flora.json "sun_aspect" (+ pine on the side facing the equator, - spruce and fir on the far side) and thin and shrink toward the
# top of their altitude range (TREE_LINE_BAND, a harsh tree line). Spots only the new rules keep are placed after every old tree
# (_softwood_extra), so the trees that stood before keep their room and their numbers: no new flora layout, felled trees stay felled.
#
# Item ID: species ID << 16 | grid cell index, unique within its chunk and
# stable: "item N in chunk C" is what a removal records.
#
# Thread safe: chunk_items only reads.

const KIND_TREE := 0
const TREE_DENSITY := 4.6   # trees 2.6 times the table's per-hectare figures (was 2.0, raised in steps to reach the target; crowns cap the rest; Tyler's world_alive target 150 trees per hectare in temperate forest, 2026-10-31)
const KIND_SHRUB := 1
const KIND_PLANT := 2
const KINDS := ["tree", "shrub", "plant"]
const OCCUPANCY_CELL := 12.0   # also the widest gap kept between two trees
const SHRUB_DENSITY := 3.0   # shrubs three times the table figures: ground cover under the woods (owner, 2026-10-18)
const SeedUtil := preload("res://src/worldgen/settings/worldgen_seed.gd")
const NearWater := preload("res://src/shared/near_water_growth.gd")
const TreeTrunks := preload("res://src/flora/tree_trunks.gd")   # the drawn trunk of each tree (plants kept out of it)
const WorldSettingsScript := preload("res://src/worldgen/settings/world_settings.gd")
const WORLD_PATH := "res://worlds/base_world/world.json"
const SPRING_BASE := 40960           # spring cover item numbers (_spring_cover): SPRING_BASE + spring x SPRING_MAX_PLANTS + plant, below STAND_BASE
const SPRING_MAX_PLANTS := 16
const SPRING_MAX_COUNT := 512        # springs per tile with room for their numbers: (STAND_BASE - SPRING_BASE) / SPRING_MAX_PLANTS
const GOLDEN_ANGLE := 2.399963       # radians: the sunflower spiral of a spring clump
const OCEAN_CLASS := 1
const LAKE_CLASS := 2

var generator
var chunk_m: float = 256.0
var density: float = 1.0
var species: Array = []              # Dictionary per table row (retired rows skipped)
var _by_id: Dictionary = {}          # species id -> Dictionary
var _by_biome: Array = []            # biome id -> Array of species Dictionaries (sorted by id)
var patchiness: float = 0.0
var trunk_filter: bool = true         # plants inside a trunk are left out (test_flora_in_trunk turns it off to compare)
var _plateau_cache: Dictionary = {}   # 40 m cell -> plateau value (see _plateau)
var _plateau_mutex: Mutex = Mutex.new()   # chunk_items runs on several server worker threads: an unguarded Dictionary crashed the server (25 Oct, signal 11, "Index p_index = 1 out of bounds")
var _soil_growth: PackedFloat32Array = PackedFloat32Array()   # soil id -> tree and shrub growth factor
var _ocean_water: int = 1       # the sea's water class: not water plants grow thicker by (_wet_samples)
var _patches: FastNoiseLite
var _grove_seed: int = 0
var _stand_seed: int = 0
var _patch_seed: int = 0
var _beach_id: int = -1                 # biome ids for the sand / dirt edge rules (see _edge_m)
var _ocean_id: int = -1
var _clearings: Array = []              # [Vector2 centre, core radius, soft edge] where no tree or shrub stands: every NPC marker
var _trodden: Array = []                # [Vector2 centre, core radius, soft edge, tallest kept m]: Edda and Hob's camp (camp.json "trodden"), _trodden_camp
var _riparian: Dictionary = {}          # data/water/riparian.json read for the placer (_riparian_rules): the bank shrubs by distance from the water
var _cover: Dictionary = {}             # the spring cover rules (tile_rules runtime_flora.spring_cover, see _spring_cover); "species" holds the species Dictionaries in order
var _spring_seed: int = 0
var _drift_seed: int = 0
var _drift_species: Array = []          # the species Dictionaries with a "drift" block, by id (_drift_circles)
var _drift_spawn: Array = []            # [centre, radius, species id] of the drift near the starter camp, or [] (_spawn_drift)
var drifts_on: bool = true              # test_flower_drifts turns it off to compare every other plant
var _soft_flat: PackedFloat32Array = PackedFloat32Array()   # biome id -> softwood chance multiplier on fertile flat land (see the header)
var _soft_hill: PackedFloat32Array = PackedFloat32Array()   # biome id -> on full hill ground (also the largest it gets)
var _equator_z: float = NAN             # world z of the equator line and half the world's z length (world.json), for the sunny side
var _half_z: float = 0.0


# `tables` is a TableSet, `tile_rules` the parsed tile_rules.json.
func setup(terrain_generator, tables, tile_rules: Dictionary) -> void:
	generator = terrain_generator
	var rules: Dictionary = tile_rules.get("runtime_flora", {})
	chunk_m = float(rules.get("chunk_m", 256.0))
	density = float(rules.get("density", 1.0))
	patchiness = float(rules.get("patchiness", 0.0))
	_patches = FastNoiseLite.new()
	_patches.seed = SeedUtil.purpose_seed(int(generator.master_seed), "flora_patches")
	_patches.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_patches.fractal_type = FastNoiseLite.FRACTAL_FBM
	_patches.fractal_octaves = 2
	_patches.frequency = 1.0 / float(rules.get("patch_m", 150.0))
	_grove_seed = SeedUtil.purpose_seed(int(generator.master_seed), "flora_groves")
	_stand_seed = SeedUtil.purpose_seed(int(generator.master_seed), "flora_stands")
	_patch_seed = SeedUtil.purpose_seed(int(generator.master_seed), "flora_patches")
	_spring_seed = SeedUtil.purpose_seed(int(generator.master_seed), "flora_springs")
	_drift_seed = SeedUtil.purpose_seed(int(generator.master_seed), "flora_drifts")
	_clearings = _starter_clearings()
	_trodden = _trodden_camp()
	var biome_ids: Dictionary = {}
	var water_ids: Dictionary = {}
	_soil_growth.resize(256)
	_soil_growth.fill(1.0)

	for entry in tables.get_entries("soils"):
		_soil_growth[int(entry["id"])] = float(entry.get("tree_growth", 1.0))


	for entry in tables.get_entries("biomes"):
		biome_ids[str(entry["name"])] = int(entry["id"])

	_beach_id = int(biome_ids.get("beach", -1))
	_ocean_id = int(biome_ids.get("ocean", -1))

	var water_biome: Dictionary = {}   # water class id -> the biome id its cells take (water_classes.json "biome": the wetlands are marsh)

	for entry in tables.get_entries("water_classes"):
		water_ids[str(entry["name"])] = int(entry["id"])

		if biome_ids.has(str(entry.get("biome", ""))):
			water_biome[int(entry["id"])] = int(biome_ids[str(entry["biome"])])

	_ocean_water = int(water_ids.get("ocean", 1))

	_by_biome = []
	_by_biome.resize(256)

	for n in range(256):
		_by_biome[n] = []

	for entry in tables.get_entries("flora"):
		if entry.get("retired", false) or entry.get("future", false):   # a future row has no model yet: never placed
			continue

		var per_biome: PackedFloat32Array = PackedFloat32Array()
		per_biome.resize(256)
		var peak: float = 0.0

		for name in entry["per_hectare"]:
			if biome_ids.has(name):
				var value: float = float(entry["per_hectare"][name]) * density * {"tree": TREE_DENSITY, "shrub": SHRUB_DENSITY}.get(str(entry["kind"]), 1.0)
				per_biome[biome_ids[name]] = value
				peak = maxf(peak, value)

		# Wetland plants (flora.json per_water; Dave 21 Nov 2026: fen, bog and swamp get plants of their own that never grow on river banks): per
		# hectare by water class, on those cells only, in place of the biome's number there.
		var per_water: PackedFloat32Array = PackedFloat32Array()
		var wet_biomes: Dictionary = {}

		for name in entry.get("per_water", {}):
			if water_ids.has(name):
				if per_water.is_empty():
					per_water.resize(256)

				per_water[int(water_ids[name])] = float(entry["per_water"][name]) * density
				peak = maxf(peak, per_water[int(water_ids[name])])

				if water_biome.has(int(water_ids[name])):
					wet_biomes[int(water_biome[int(water_ids[name])])] = true

		if peak <= 0.0:
			continue

		# Palm belt (Dave 2026-11-02): a species with "belt": {"per_hectare": n} also grows on the dirt side of the sand / dirt edge, within BELT_M of it, where nothing else does.
		var belt_value: float = 0.0

		if entry.has("belt"):
			belt_value = float(entry["belt"]["per_hectare"]) * density * {"tree": TREE_DENSITY, "shrub": SHRUB_DENSITY}.get(str(entry["kind"]), 1.0)
			peak = maxf(peak, belt_value)

		var water_mask: int = 0

		for name in entry.get("water", []) + entry.get("per_water", {}).keys():
			if water_ids.has(name):
				water_mask |= 1 << int(water_ids[name])

		var height: Array = entry["height_m"]
		var altitude: Array = entry["altitude_m"]
		var item: Dictionary = {
			"id": int(entry["id"]),
			"name": str(entry["name"]),
			"kind": KINDS.find(str(entry["kind"])),
			"shape": str(entry["shape"]),
			"height_min": float(height[0]),
			"height_max": float(height[1]),
			"crown": float(entry["crown_m"]),
			"trunk": float(entry["trunk_m"]),
			"per_biome": per_biome,
			"per_water": per_water,
			"belt": belt_value,
			"peak": peak,
			# One candidate per cell; at least 1 m so cell indices fit 16 bits.
			"cell": maxf(sqrt(10000.0 / peak), maxf(chunk_m / 256.0, 1.0)),
			"moisture_min": int(entry["moisture"][0]),
			"moisture_max": int(entry["moisture"][1]),
			"max_slope": tan(deg_to_rad(float(entry["max_slope_deg"]))),
			"altitude_min": float(altitude[0]),
			"altitude_max": float(altitude[1]),
			"water_mask": water_mask,
			"first": bool(entry.get("place_first", false)) or entry.has("grove"),
			"height_ref": 0.5 * (float(height[0]) + float(height[1])),
			# Shorter than this a tree is young: it needs light and crowds close.
			"young_below": float(entry.get("young_below_m", float(height[0]))),
			# Crowns that let little light through (most hardwoods and firs) or
			# much (birch, alder, pines, fruit trees): canopy "dense" or "light".
			"dense": str(entry.get("canopy", "dense")) == "dense",
			"tolerant": bool(entry.get("shade_tolerant", false)),
			# Hardy species that may grow, stunted, on the flat ledges of ground too steep for them (owner, 2026-10-20).
			"ledge": bool(entry.get("ledge", false)),
			# Species whose low, dense evergreen patches take over toward hill and mountain slopes (needs "stand").
			"montane": bool(entry.get("montane", false)),
			# Grows only in another species' patches (patch "mix"; first-year wild carrot), never on its own.
			"mixed_in": entry.has("mixed_in"),
			# Softwoods: + more on the slopes facing the equator (sunny, dry: pine), - more on the far side (shaded, cool: spruce, fir).
			"sun_aspect": float(entry.get("sun_aspect", 0.0)),
		}

		# Shore species (reeds, riverbraid, alder...): in the listed biomes (all when none are listed) they only stand within within_m of inland water.
		if entry.has("shore"):
			var shore_rule: Dictionary = entry["shore"]
			var shore_mask: PackedByteArray = PackedByteArray()
			shore_mask.resize(256)

			for name in shore_rule.get("biomes", []):
				if biome_ids.has(name):
					shore_mask[biome_ids[name]] = 1

			item["shore"] = {"within_m": float(shore_rule.get("within_m", 14.0)), "all_biomes": not shore_rule.has("biomes"), "mask": shore_mask}

		if entry.has("stand"):
			var stand: Dictionary = entry["stand"]
			item["stand"] = {
				"every_m": float(stand.get("every_m", 300.0)),
				"chance": float(stand.get("chance", 0.4)),
				"radius_min": float(stand["radius_m"][0]),
				"radius_max": float(stand["radius_m"][1]),
				"fixed": [],
				"spacing_m": maxf(float(stand.get("spacing_m", 3.0)), MIN_TREE_GAP if str(entry["kind"]) == "tree" else PLANT_MIN_GAP),
				"fill": float(stand.get("fill", 0.8)),
				# A share of the circles are thickets, filled fuller (hazel).
				"thicket_chance": float(stand.get("thicket_chance", 0.0)),
				"thicket_fill": float(stand.get("thicket_fill", 0.9)),
				"height_min": float(stand.get("height", [0.5, 1.0])[0]),
				"height_max": float(stand.get("height", [0.5, 1.0])[1]),
			}

		if entry.has("grove"):
			var grove: Dictionary = entry["grove"]
			item["grove"] = {
				"every_m": float(grove.get("every_km", 4.0)) * 1000.0,
				"chance": float(grove.get("chance", 0.5)),
				"radius_min": float(grove["radius_m"][0]),
				"radius_max": float(grove["radius_m"][1]),
				"fixed": [],
			}

			# Groves placed by hand (x, z, radius in world meters), e.g. one near the starter town.
			for f in grove.get("fixed", []):
				item["grove"]["fixed"].append([Vector2(float(f[0]), float(f[1])), float(f[2])])
				item["grove"]["radius_max"] = maxf(item["grove"]["radius_max"], float(f[2]))
			item["cell"] = maxf(float(grove.get("spacing_m", 11.0)), 1.0)

		# Patch plants (nettle, berry bushes): count_min..count_max plants close together around a hashed centre, one scale
		# for the whole patch (Dave, 23 Oct). Only in patches: such a species skips the main grid.
		if entry.has("patch"):
			var patch: Dictionary = entry["patch"]
			var counts: Vector2 = _range_of(patch.get("count", [10, 20]))
			var radii: Vector2 = _range_of(patch.get("radius_m", [2.0, 3.5]))
			var scales: Vector2 = _range_of(patch.get("scale", [1.0, 3.0]))
			item["patch"] = {
				"every_m": float(patch.get("every_m", 40.0)),
				"chance": float(patch.get("chance", 0.5)),
				"count_min": clampi(int(counts.x), 1, PATCH_MAX_PLANTS),
				"count_max": clampi(int(counts.y), 1, PATCH_MAX_PLANTS),
				"radius_min": radii.x,
				"radius_max": radii.y,
				"scale_min": scales.x,
				"scale_max": scales.y,
				"spacing_m": maxf(float(patch.get("spacing_m", 0.8)), PLANT_MIN_GAP),
				"fill": float(patch.get("fill", 1.0)),
				# by_biome: a plant of the patch is kept with the biome's per_hectare share of the species' best biome (tall grass: dense in meadows, sparser in woods).
				"by_biome": bool(patch.get("by_biome", false)),
				# A second ring of shorter plants round the clump (tall grass: 25 to 40 stems in about 2 m and 8 shorter ones round them).
				"ring_count": clampi(int(patch.get("ring_count", 0)), 0, 12),
				"ring_scale": float(patch.get("ring_scale", 0.7)),
				# count_sizes: [[min, max, share], ...] patch sizes by share (wild carrot, Dave 3 Dec 2026: small 2-5, typical 5-15, colony 20-50); in place of count.
				"count_sizes": patch.get("count_sizes", []),
				# spiral_m: plants laid on a jittered sunflower spiral (plant n at spiral_m x sqrt(n)), so no two stand closer than about spiral_m and a big
				# colony keeps the same spacing as a small patch (wild carrot, Dave 3 Dec 2026: 15 to 60 cm apart; plants are never spaced apart afterwards).
				"spiral": float(patch.get("spiral_m", 0.0)),
				# mix: [species name, share]: that share of the patch's plants are the other species (Dave 3 Dec 2026: first- and second-year wild carrots in one patch).
				"mix_name": str((patch.get("mix", ["", 0.0]) as Array)[0]),
				"mix_share": float((patch.get("mix", ["", 0.0]) as Array)[1]),
			}

		# Flower drifts (W6, WORLD_LOOKS_PLAN.md 4.5; coordinator 1 Jan 2027: real, pickable plants): a patch flower may also grow in drifts, big
		# loose circles of its own plants (_drift_plants). Only a patch plant: its main grid numbers are free for the drift's numbers.
		if entry.has("drift") and entry.has("patch") and str(entry["kind"]) == "plant":
			var drift: Dictionary = entry["drift"]
			var drift_r: Vector2 = _range_of(drift.get("radius_m", [8.0, 30.0]))
			var drift_n: Vector2 = _range_of(drift.get("per_region", [2, 6]))
			var drift_h: Vector2 = _range_of(drift.get("height", [0.8, 1.0]))
			var drift_mask: PackedByteArray = PackedByteArray()   # open ground only (F1: meadow, not under the woods); all of the species' biomes when none are listed
			drift_mask.resize(256)

			for b in range(256):
				drift_mask[b] = 1 if per_biome[b] > 0.0 and not drift.has("biomes") else 0

			for name in drift.get("biomes", []):
				if biome_ids.has(name) and per_biome[biome_ids[name]] > 0.0:
					drift_mask[biome_ids[name]] = 1

			item["drift"] = {
				"weight": float(drift.get("weight", 1.0)), "radius_min": drift_r.x, "radius_max": drift_r.y, "fill": float(drift.get("fill", 0.5)),
				"count_min": int(drift_n.x), "count_max": int(drift_n.y), "height_min": drift_h.x, "height_max": drift_h.y, "mask": drift_mask,
			}

		if entry.has("young_height_m"):
			item["young_share"] = float(entry.get("young_share", 0.0))
			item["young_min"] = float(entry["young_height_m"][0])
			item["young_max"] = float(entry["young_height_m"][1])
		species.append(item)
		_by_id[item["id"]] = item

		for b in range(256):
			if per_biome[b] > 0.0 or wet_biomes.has(b):
				_by_biome[b].append(item)

	for list in _by_biome:
		list.sort_custom(func(a, b): return a["id"] < b["id"])

	for item in species:
		if item.has("patch") and str(item["patch"]["mix_name"]) != "":
			for other in species:
				if str(other["name"]) == str(item["patch"]["mix_name"]):
					item["patch"]["mix_item"] = other

	_drift_species = []

	for item in species:
		if item.has("drift"):
			_drift_species.append(item)

	_drift_species.sort_custom(func(a, b): return a["id"] < b["id"])
	_drift_spawn = _spawn_drift()
	_cover = _cover_rules(rules.get("spring_cover", {}))
	_riparian = _riparian_rules()
	_softwood_shares()
	var world_errors: Array = []
	var world = WorldSettingsScript.load_from_file(WORLD_PATH, world_errors) if FileAccess.file_exists(WORLD_PATH) else null

	if world != null:
		_equator_z = world.get_equator_z_m()
		_half_z = world.get_half_world_z_m()


# Per biome, the softwood chance multipliers that give its softwood share SOFT_FLAT on flat land and SOFT_HILL on hill ground at the
# table's total tree count: share x (hardwood + softwood per hectare) / softwood per hectare. Groves (everember) do not count.
func _softwood_shares() -> void:
	_soft_flat.resize(256)
	_soft_hill.resize(256)
	_soft_flat.fill(0.0)
	_soft_hill.fill(0.0)

	for b in range(256):
		var hard: float = 0.0
		var soft: float = 0.0

		for item in _by_biome[b]:
			if item["kind"] != KIND_TREE or item.has("grove"):
				continue

			if item["shape"] == "conifer":
				soft += item["per_biome"][b]
			elif item["shape"] == "broadleaf":
				hard += item["per_biome"][b]

		if soft <= 0.0:
			continue

		var total: float = hard + soft
		var flat: float = soft / total if soft / total >= SOFT_KEEP else SOFT_FLAT
		_soft_flat[b] = flat * total / soft
		_soft_hill[b] = maxf(SOFT_HILL, flat) * total / soft


func species_of(id: int) -> Dictionary:
	return _by_id.get(id >> 16, {})


func species_by_id(species_id: int) -> Dictionary:
	return _by_id.get(species_id, {})


# The marker clearings (NPC markers must not stand in a flora collider): no tree or shrub within CLEAR_MARKER_M of any NPC marker, thinning out
# over the next CLEAR_SOFT_M so the wood comes back gradually. The markers are data/npcs/markers.json (the file the server reads). Plants stay.
# Nothing is cleared or planted from the spawn (Dave 9 Nov 2026: "nothing is ever based on where spawn is"; watershed_rebuild_design.md,
# R6 as built): the spawn clearing and the starter orchard by it are gone.
func _starter_clearings() -> Array:
	var list: Array = []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/markers.json")) if FileAccess.file_exists("res://data/npcs/markers.json") else null

	if typeof(parsed) == TYPE_DICTIONARY:
		for marker in (parsed as Dictionary).get("markers", []):
			if not bool(marker.get("clear", true)):
				continue   # a spot beside a chosen tree (Edda and Hob's camp, data/npcs/camp.json) keeps the wood round it; tools/npc_camp_spot.gd checks it is clear

			list.append([Vector2(float(marker["x"]), float(marker["z"])), CLEAR_MARKER_M, CLEAR_SOFT_M])

	# The trainers' caravan wagons by the camp (data/npcs/camp.json caravan, Dave 5 Dec 2026): no tree or shrub under or round one.
	var camp: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/camp.json")) if FileAccess.file_exists("res://data/npcs/camp.json") else null
	var caravan: Dictionary = (camp as Dictionary).get("caravan", {}) if typeof(camp) == TYPE_DICTIONARY else {}

	for w in caravan.get("wagons", []):
		list.append([Vector2(float(w["x"]), float(w["z"])), float(caravan.get("clear_m", 5.0)), 0.0])   # its footprint only, no thinning edge: the household's own tree stands 6.5 m off (R-WORLD-VENDOR-SHELTER)

	# The camp ring itself (25 Dec 2026, Lane B pictures at the moved camp: a palm stood beside the fire): no tree or shrub within the fire's
	# clear_m, and none under Hob's wagon. Plants stay (the trodden rule keeps them low).
	var fire: Dictionary = (camp as Dictionary).get("fire", {}) if typeof(camp) == TYPE_DICTIONARY else {}
	var own: Dictionary = (camp as Dictionary).get("wagon", {}) if typeof(camp) == TYPE_DICTIONARY else {}

	if fire.has("x") and float(fire.get("clear_m", 0.0)) > 0.0:
		list.append([Vector2(float(fire["x"]), float(fire["z"])), float(fire["clear_m"]), 0.0])

	if own.has("x"):
		list.append([Vector2(float(own["x"]), float(own["z"])), float(caravan.get("clear_m", 5.0)), 0.0])

	return list


# Edda and Hob's camp ground is trodden (data/npcs/camp.json "trodden"; coordinator 22 Nov 2026, Lane A's spawn pictures: a new player stood
# inside tall grass and reeds by the camp): no plant or shrub taller than max_height_m within radius_m of the camp fire, thinning back over soft_m.
# Trees stay (the camp tree). Keyed on the camp, never on the spawn (Dave 9 Nov 2026: "nothing is ever based on where spawn is").
func _trodden_camp() -> Array:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/camp.json")) if FileAccess.file_exists("res://data/npcs/camp.json") else null

	if typeof(parsed) != TYPE_DICTIONARY:
		return []

	var fire: Dictionary = (parsed as Dictionary).get("fire", {})
	var rule: Dictionary = (parsed as Dictionary).get("trodden", {})

	if not fire.has("x") or rule.is_empty():
		return []

	return [Vector2(float(fire["x"]), float(fire["z"])), float(rule.get("radius_m", 12.0)), float(rule.get("soft_m", 2.0)), float(rule.get("max_height_m", 0.5))]


# True when a plant or shrub of this height at this spot is kept off the camp's trodden ground: inside the core always, in the soft edge with a
# stable chance that grows with the distance from the core.
func _trodden_at(x: float, z: float, species_id: int, height: float) -> bool:
	if _trodden.is_empty() or height <= float(_trodden[3]):
		return false

	var d: float = Vector2(x, z).distance_to(_trodden[0]) - float(_trodden[1])

	if d >= float(_trodden[2]):
		return false

	return d < 0.0 or rng_pick(x, z, species_id + 223) >= d / float(_trodden[2])


# True when a tree or shrub at this spot is kept out by a starter clearing: inside the core always, in the soft edge with a stable chance that
# grows with the distance from the core.
func _cleared_at(x: float, z: float, species_id: int) -> bool:
	for c in _clearings:
		var d: float = Vector2(x, z).distance_to(c[0]) - float(c[1])

		if d >= float(c[2]):
			continue

		if d < 0.0 or rng_pick(x, z, species_id + 211) >= d / float(c[2]):
			return true

	return false


# The chunk holding a world position (wrapped).
func chunk_of(x: float, z: float) -> Vector2i:
	return Vector2i(int(floor(generator.wrap_x(x) / chunk_m)), int(floor(generator.wrap_x(z) / chunk_m)))


# The same chunk in wrapped coordinates.
func normalize(chunk: Vector2i) -> Vector2i:
	var first: int = int(round(generator.world_min_m / chunk_m))
	var count: int = int(round(generator.period_m / chunk_m))
	return Vector2i(first + posmod(chunk.x - first, count), first + posmod(chunk.y - first, count))


# World position of a chunk's corner (wrapped coordinates).
func chunk_origin(chunk: Vector2i) -> Vector2:
	return Vector2(float(chunk.x) * chunk_m, float(chunk.y) * chunk_m)


# The flora of one chunk: ids (PackedInt32Array), positions
# (PackedVector3Array, the base of each item on the ground) and
# heights and yaws (PackedFloat32Array each). `trees_only` leaves out shrubs
# and plants for chunks seen only from afar (owner, 2026-10-19: draw the big
# trees far, the small stuff near). Trees are placed before shrubs and plants
# and never make room for them, so the trees come out the same either way,
# except beside a spring with bush cover: those shrubs (_spring_cover, full only)
# are placed first and keep a tree off 1 m round them.
func chunk_items(chunk: Vector2i, trees_only: bool = false) -> Dictionary:
	var result: Dictionary = {
		"ids": PackedInt32Array(), "positions": PackedVector3Array(),
		"heights": PackedFloat32Array(), "yaws": PackedFloat32Array(),
	}
	var origin: Vector2 = chunk_origin(chunk)
	var data = generator.get_tile(generator.tile_of(origin.x + 1.0, origin.y + 1.0))

	if data.placeholder:
		return result

	# Species that can grow here: those of the biomes in the chunk.
	var present: Dictionary = {}
	var step: int = maxi(int(data.spacing_m), 1)

	for z in range(0, int(chunk_m) + 1, step):
		for x in range(0, int(chunk_m) + 1, step):
			present[data.biome[data.nearest(origin.x + float(x), origin.y + float(z))]] = true

	var candidates: Dictionary = {}

	for b in present:
		for item in _by_biome[b]:
			if not trees_only or item["kind"] == KIND_TREE:
				candidates[item["id"]] = item

	# A chunk with sand in it or within BELT_M of it: the dirt beside the sand gets the palm belt species, and the edge rules apply (see _edge_m). Sand just
	# over the chunk's edge counts too, or the dirt belt on this side took any species (22 in test_beach_belt once the river mouths moved the shore, 5 Nov 2026).
	var has_beach: bool = present.has(_beach_id)

	if not has_beach:
		var reach: int = int(ceil(BELT_M / float(step))) * step

		for z in range(-reach, int(chunk_m) + reach + 1, step):
			for x in range(-reach, int(chunk_m) + reach + 1, step):
				if (x < 0 or z < 0 or x > int(chunk_m) or z > int(chunk_m)) and data.biome[data.nearest(origin.x + float(x), origin.y + float(z))] == _beach_id:
					has_beach = true
					break

			if has_beach:
				break
	var edge_cache: Dictionary = {}     # 4 m cell -> edge distance (see _edge_m): a chunk asks about the same ground thousands of times
	# Plants grow thicker by water (Dave 9 Nov 2026, docs/design/spring_heads_lower_design.md 2): the fresh water samples round the chunk, and W per
	# WET_CELL_M cell (_wetness). Empty for a chunk with no fresh water within reach: then nothing below changes.
	var brooks: Dictionary = {}   # the wet samples that are record brooks (_wet_samples)
	var wet: Dictionary = {} if trees_only else _wet_samples(data, origin, brooks)
	var wet_cache: Dictionary = {}

	if has_beach:
		for item in species:
			if item["belt"] > 0.0 and (not trees_only or item["kind"] == KIND_TREE):
				candidates[item["id"]] = item

	var order: Array = candidates.keys()
	order.sort()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	# Every spot that passes the ground checks, before spacing and shade:
	# [tier, species, cell, x, y, z, height, yaw, stand spacing].
	var found: Array = []
	var extra_found: Array = []   # softwood spots only the 12 Dec 2026 rules keep (same layout), placed after every older tree

	for species_id in order:
		var item: Dictionary = candidates[species_id]
		var cell: float = item["cell"]
		var count: int = int(ceil(chunk_m / cell))
		var peak: float = item["peak"]
		var per_biome: PackedFloat32Array = item["per_biome"]
		var per_water: PackedFloat32Array = item["per_water"]
		var woody: bool = item["kind"] != KIND_PLANT

		if item["mixed_in"]:
			continue   # placed by the patches it is mixed into

		if item.has("patch"):
			_place_patches(item, data, chunk, origin, species_id, found)
			continue

		# Trees follow the patch field; shrubs and plants ignore it (shrubs grow
		# under the trees too, owner 2026-10-18).
		var patch_sign: float = patchiness if item["kind"] == KIND_TREE else 0.0
		var groves: Array = _groves_near(item, item["grove"], _grove_seed, species_id, origin) if item.has("grove") else []

		if item.has("grove") and groves.is_empty():
			continue

		if item.has("grove"):
			patch_sign = 0.0
		rng.seed = _mix(data.flora_seed, chunk.x, chunk.y, species_id)
		# By water a plant or shrub cell may grow a second one (W of the time: twice as thick at the edge, as before 6 m out). Its own numbers
		# (count x count + cell) and its own draws, so the first plant of every cell is the one it always was.
		var lush: bool = not wet.is_empty() and item["kind"] != KIND_TREE and groves.is_empty() and 2 * count * count <= SPRING_BASE
		var rng_wet: RandomNumberGenerator = RandomNumberGenerator.new()
		rng_wet.seed = _mix(data.flora_seed, chunk.x, chunk.y, species_id + WET_SEED)

		for cz in range(count):
			for cx in range(count):
				if lush:
					_wet_extra(item, data, origin, species_id, cell, count, cx, cz, rng_wet, wet, wet_cache, found)

				# Always the same five draws per cell, kept or not.
				var x: float = origin.x + (float(cx) + rng.randf()) * cell
				var z: float = origin.y + (float(cz) + rng.randf()) * cell
				var roll: float = rng.randf() * peak
				var size: float = rng.randf()
				var yaw: float = rng.randf() * TAU

				if x >= origin.x + chunk_m or z >= origin.y + chunk_m:
					continue

				var k: int = data.nearest(x, z)
				var chance: float = per_biome[data.biome[k]]
				var in_belt: bool = false

				if not per_water.is_empty() and per_water[data.water_class[k]] > 0.0:
					chance = per_water[data.water_class[k]]

				# The belt roll comes first: the edge probe (dozens of lookups) runs only for spots the roll keeps.
				if has_beach and item["belt"] > 0.0 and roll < item["belt"] and data.biome[k] != _beach_id and data.biome[k] != _ocean_id:
					var edge: float = _edge_m(data, x, z, edge_cache)

					if edge > 0.0 and edge <= BELT_M:
						chance = maxf(chance, item["belt"])
						in_belt = true

				if chance <= 0.0:
					continue

				if not groves.is_empty():
					if not _in_grove(groves, x, z):
						continue
					chance = peak + 1.0

				# Trees and shrubs thin out on clay, peat, sand and other poor ground; softwoods stand it twice as well (stony soil fully).
				var soft_mix: bool = item["kind"] == KIND_TREE and item["shape"] == "conifer" and groves.is_empty()
				var chance_old: float = chance   # a softwood's chance under the rules before 12 Dec 2026 (see the header)

				if woody:
					chance_old *= _soil_growth[data.soil[k]]
					chance *= minf(1.0, 2.0 * _soil_growth[data.soil[k]]) if soft_mix else _soil_growth[data.soil[k]]

				if patch_sign != 0.0:
					var patch_factor: float = clampf(1.0 + patch_sign * patch_at(x, z), 0.0, 2.0)
					chance *= patch_factor
					chance_old *= patch_factor

				# A softwood's multiplier is known only once the slope is (below); the roll first meets the largest it can be.
				if roll >= (maxf(chance * _soft_hill[data.biome[k]] * (1.0 + absf(float(item["sun_aspect"]))), chance_old) if soft_mix else chance):
					continue

				var w: float = _wetness(data, wet, x, z, wet_cache) if not wet.is_empty() and item["kind"] != KIND_TREE else 0.0
				var y: float = _ground_ok(item, data, k, x, z, in_belt, w)

				if is_nan(y):
					continue

				if item.has("shore") and not _shore_ok(item, data, k, x, z):
					continue

				# Evergreens hold the ridges and dry heights; hardwoods take the valleys
				# and fields and crowd the evergreens out (80/20 either way).
				var slope: float = _slope_at(data, x, z)
				var steep: float = smoothstep(STEEP_FROM, STEEP_TO, slope)
				var extra: bool = false        # kept only by the softwood rules of 12 Dec 2026: placed after every older tree
				var tree_line: float = 0.0     # 0 below a softwood's tree line band, 1 at the top of its altitude range

				if item["kind"] == KIND_TREE and item["shape"] in ["conifer", "broadleaf"] and groves.is_empty():
					# Firs hold the ridges and the ground below a mountain, hardwoods the lowlands, with a
					# smooth change between (owner, 2026-10-20: 80 to 90% firs below the mountain,
					# reversing gradually toward the fertile low ground).
					var mountain: float = maxf(_ridge_factor(data, x, z, y), _mountain_near(data, x, z, y))
					var mult: float = lerpf(MIX_MINOR, 1.0, mountain) if item["shape"] == "conifer" else lerpf(1.0, MIX_HARD_AT_MOUNTAIN, mountain)
					# Tree belts (Dave 2026-10-24): fertile soil favours hardwoods, poor soil and foothill slopes favour softwoods, and a
					# plateau that has gathered rich soil grows hardwoods again. The belt of softwoods stands between the hardwood land
					# and the too-steep line, because it starts at FOOT_FROM, well below where the steep ground begins.
					var fertile: float = clampf(_soil_growth[data.soil[k]], 0.0, 1.0)
					var foothill: float = smoothstep(FOOT_FROM, FOOT_TO, slope)
					var plateau: float = _plateau(data, x, z) * smoothstep(0.1, 0.45, mountain) * fertile

					if item["shape"] == "conifer":
						mult = maxf(mult, foothill)                                      # a thick belt on the foothill slopes
						mult = maxf(mult, (1.0 - fertile) * 0.6)                        # and wherever the soil is poor
						mult = lerpf(mult, minf(mult, 0.4), plateau)                    # a rich plateau is left mostly to hardwoods
					else:
						mult = lerpf(mult, 0.6, plateau)                                # hardwoods on a plateau
						mult *= lerpf(HARD_POOR_SOIL, 1.0, fertile)                     # hardwoods grow best where it is fertile
						mult = minf(mult, lerpf(1.0, 0.05, smoothstep(FOOT_FROM, STEEP_TO, slope)))   # and give way from the first foothill slope

					if soft_mix:
						# Softwood on the hills (Dave 12 Dec 2026): flat-land share to hill share, the sunny or shaded side, the tree line.
						var hill: float = maxf(maxf(mountain, foothill), (1.0 - fertile) * 0.6)
						hill = lerpf(hill, minf(hill, PLATEAU_HILL), plateau)
						var soft_mult: float = lerpf(_soft_flat[data.biome[k]], _soft_hill[data.biome[k]], hill)
						soft_mult *= maxf(0.2, 1.0 + float(item["sun_aspect"]) * _sunny(data, x, z, slope))
						tree_line = smoothstep(item["altitude_max"] - TREE_LINE_BAND * (item["altitude_max"] - item["altitude_min"]), item["altitude_max"], y)
						soft_mult *= lerpf(1.0, TREE_LINE_THIN, tree_line)
						var old_kept: bool = roll < chance_old and rng_pick(x, z, species_id) < mult

						if not old_kept and roll >= chance * soft_mult:
							continue

						extra = not old_kept
					elif rng_pick(x, z, species_id) >= mult:
						continue

				# Trees get an extra stable height spread (young and stunted to veteran) on top of the table's range.
				# Species with their own young range (everember, witness tree) keep the table heights as given.
				var height: float
				if item.has("young_share") and rng_pick(x + 11.0, z + 5.0, species_id) < float(item["young_share"]):
					height = lerpf(item["young_min"], item["young_max"], size)
				else:
					var spread: float = lerpf(0.62, 1.12, rng_pick(x + 7.0, z + 3.0, species_id)) if item["kind"] == KIND_TREE and not item.has("young_share") else 1.0
					height = lerpf(item["height_min"], item["height_max"], size) * spread

				var tier_height: float = -1.0   # a hill softwood shrunk by slope or tree line is still a grown tree, not a young one

				if slope > item["max_slope"]:
					# A ledge on ground too steep for the species: stunted.
					height = lerpf(item["height_min"] * 0.2, item["height_min"] * 0.6, size) if item["kind"] == KIND_TREE else height * 0.7
				elif soft_mix:
					tier_height = height
					height *= lerpf(1.0, SOFT_STEEP_HEIGHT, smoothstep(SOFT_TALL_TO, SOFT_SHORT_AT, slope))   # full height to about 25 degrees
					height *= lerpf(1.0, TREE_LINE_HEIGHT, tree_line)                                         # low and bent at the tree line
				elif item["kind"] == KIND_TREE and item["shape"] == "conifer":
					height *= lerpf(1.0, 0.4, steep)       # evergreens grow lower toward the slopes

				height *= 1.0 + WET_TALLER * w             # by water a plant or shrub grows taller

				var entry: Array = [_tier(item, tier_height if tier_height > 0.0 else height), species_id, cz * count + cx, x, y, z, height, yaw, 0.0]

				if extra:
					extra_found.append(entry)
				else:
					found.append(entry)

		# Dense stands (birch, alder, young firs, hazel clumps): extra plants packed close
		# inside stand circles, each cell drawn from its own stable numbers.
		if item.has("stand"):
			var stand: Dictionary = item["stand"]
			var spacing: float = stand["spacing_m"]
			var per_row: int = int(ceil(chunk_m / spacing))
			var stand_used: Dictionary = {}     # stand cell index -> true, so the slope patches below never repeat one

			for st in _groves_near(item, stand, _stand_seed, species_id, origin):
				var c: Vector2 = st[0]
				var r: float = st[1] * 1.15
				var fill: float = float(stand["fill"])

				if float(_mix(_stand_seed, int(c.x), int(c.y), species_id + 7) % 10007) / 10007.0 < float(stand["thicket_chance"]):
					fill = float(stand["thicket_fill"])
				var z0: int = maxi(int(floor((c.y - r - origin.y) / spacing)), 0)
				var z1: int = mini(int(floor((c.y + r - origin.y) / spacing)), per_row - 1)
				var x0: int = maxi(int(floor((c.x - r - origin.x) / spacing)), 0)
				var x1: int = mini(int(floor((c.x + r - origin.x) / spacing)), per_row - 1)

				for cz in range(z0, z1 + 1):
					for cx in range(x0, x1 + 1):
						var index: int = cz * per_row + cx
						rng.seed = _mix(data.flora_seed, chunk.x * 65536 + chunk.y, species_id, STAND_BASE + index)
						var x: float = origin.x + (float(cx) + rng.randf_range(0.15, 0.85)) * spacing
						var z: float = origin.y + (float(cz) + rng.randf_range(0.15, 0.85)) * spacing
						var keep: float = rng.randf()
						var size: float = rng.randf()
						var yaw: float = rng.randf() * TAU

						if x >= origin.x + chunk_m or z >= origin.y + chunk_m or not _in_grove([st], x, z):
							continue

						var k: int = data.nearest(x, z)

						if per_biome[data.biome[k]] <= 0.0 or keep >= fill * _soil_growth[data.soil[k]]:
							continue

						var y: float = _ground_ok(item, data, k, x, z)

						if is_nan(y):
							continue

						var height: float = lerpf(item["height_min"], item["height_max"], size) * lerpf(stand["height_min"], stand["height_max"], rng.randf())
						stand_used[index] = true
						found.append([_tier(item, height), species_id, STAND_BASE + index, x, y, z, height, yaw, spacing])

			if item["montane"]:
				_montane_cells(item, data, chunk, origin, species_id, rng, found, stand_used)

	if not trees_only:
		_spring_cover(origin, data, found)
		_riparian_shrubs(chunk, origin, data, wet, brooks, found)

	var drift_found: Array = _drift_plants(chunk, origin, data) if drifts_on and not trees_only and not _drift_species.is_empty() else []

	# Landmark trees first, then grown trees, young trees, shrubs and plants;
	# within a tier by species and cell, so the result never changes.
	var by_order: Callable = func(a, b): return a[0] < b[0] or (a[0] == b[0] and (a[1] < b[1] or (a[1] == b[1] and a[2] < b[2])))
	found.sort_custom(by_order)

	# The new hill softwoods after every older tree and before the shrubs and plants (_softwood_extra in the header).
	if not extra_found.is_empty():
		extra_found.sort_custom(by_order)
		var at: int = 0

		while at < found.size() and int(found[at][0]) <= TIER_YOUNG:
			at += 1

		found = found.slice(0, at) + extra_found + found.slice(at)

	# Drift flowers last of all (W6): every plant that grew before keeps its number, place and place in the list, so a save's picks and removals
	# still name the same plants (they are plants: they take no room from anything and nothing after them is placed).
	if not drift_found.is_empty():
		drift_found.sort_custom(by_order)
		found.append_array(drift_found)
	var occupied: Dictionary = {}       # occupancy cell -> Array of [x, z, spacing radius, stand spacing, species]
	var canopies: Dictionary = {}       # occupancy cell -> Array of [x, z, canopy radius, dense]

	var clearings_here: bool = false
	var kept: Array = []            # [id, position, height, yaw] of the items placed, in order
	var bank_clumps: Dictionary = {}   # bank thicket (species << 16 | clump spot) -> members placed (_riparian_shrubs)
	var trunks: Dictionary = {}        # occupancy cell -> Array of [x, z, trunk radius] of the trees kept (all come before the plant tier)

	var trodden_here: bool = not _trodden.is_empty() and Vector2(origin.x + chunk_m * 0.5, origin.y + chunk_m * 0.5).distance_to(_trodden[0]) < chunk_m * 0.75 + float(_trodden[1]) + float(_trodden[2])

	for c in _clearings:
		clearings_here = clearings_here or (Vector2(origin.x + chunk_m * 0.5, origin.y + chunk_m * 0.5).distance_to(c[0]) < chunk_m * 0.75 + float(c[1]) + float(c[2]))

	for f in found:
		var item: Dictionary = _by_id[f[1]]
		# The spot as it is stored (positions is a PackedVector3Array, 32-bit floats): at 68 km a float64 z of 68139.997 is stored as 68140.0, the next
		# 4 m edge cell, so the rules here and test_beach_belt read different cells (one tall grass at x 52885 z 68140 on the e9a26544 gate).
		var stored: Vector2 = Vector2(f[3], f[5])
		var x: float = stored.x
		var z: float = stored.y
		var height: float = f[6]

		if clearings_here and item["kind"] != KIND_PLANT and _cleared_at(x, z, f[1]):
			continue

		if trodden_here and item["kind"] != KIND_TREE and _trodden_at(x, z, f[1], height):
			continue

		# The chunk's sand is found from its biome samples (every `step` m), so a small beach between them left has_beach false and the edge rules off:
		# the #464 rebake put such a beach in a chunk by the spawn and test_beach_belt found a grass on open sand. A plant standing on sand itself
		# always gets the rules, and so does one whose 4 m probe cell centre (where _edge_m asks) is on sand: a spot on dirt or sea beside such a
		# centre still read as open sand to the test (4d714ca2 re-gate, 1 grass).
		if (has_beach or _on_sand(data, x, z)) and not _beach_rules_ok(item, data, x, z, edge_cache):
			continue

		if item["kind"] != KIND_PLANT:
			# Young trees need light: none under a dense crown; under a light one
			# shade-tolerant young (firs, beech) grow, others only now and then.
			if f[0] == TIER_YOUNG:
				var shade: int = _shade_at(canopies, x, z)

				if shade == 2 or (shade == 1 and not item["tolerant"] and rng_pick(x + 3.0, z + 9.0, f[1]) >= 0.4):
					continue

				# Young conifers come in nurseries and under their parents, never one by one in the middle of a meadow (Dave 2026-10-31).
				if item["kind"] == KIND_TREE and item["shape"] == "conifer" and not _nursery_at(x, z) and not _parent_near(canopies, x, z):
					continue

			if not _make_room(occupied, x, z, spacing_radius(item, height), f[8], f[1], item["kind"]):
				continue

			if f[0] <= TIER_GROWN and item["kind"] == KIND_TREE:
				var key: Vector2i = Vector2i(int(floor(x / OCCUPANCY_CELL)), int(floor(z / OCCUPANCY_CELL)))

				if not canopies.has(key):
					canopies[key] = []

				canopies[key].append([x, z, spacing_radius(item, height), 2 if item["dense"] else 1])

		# Nothing grows out of a tree's trunk (world audit 23 Nov 2026: 3% of plants stood inside one, a strawberry through an oak). Only small
		# plants (the last tier, after every tree) are left out; shrubs keep the spacing rules. The bank clump is counted first, so a clump keeps
		# its count and every other item keeps its number: a save's removals and picks still name the same plants.
		if item["kind"] == KIND_TREE:
			var tkey: Vector2i = Vector2i(int(floor(x / OCCUPANCY_CELL)), int(floor(z / OCCUPANCY_CELL)))

			if not trunks.has(tkey):
				trunks[tkey] = []

			# As wide as the trunk is drawn and collides (TreeTrunks, the model variant): the species trunk alone left 2,343 plants inside the drawn
			# bark of wide variants (world audit round 4, 23 Nov 2026).
			var own: float = float(item["trunk"]) * height / float(item["height_ref"])
			trunks[tkey].append([x, z, maxf(own, TreeTrunks.standing_collider(str(item["name"]), (int(f[1]) << 16) | int(f[2]), height, collider_radius(KIND_TREE, float(item["trunk"]), height / float(item["height_ref"]), height)))])

		if f[2] >= RIPARIAN_BASE and f[2] < SPRING_BASE and not item.has("drift"):   # a drift plant's number can fall here (W6); it is no bank shrub
			@warning_ignore("integer_division")
			var clump: int = (int(f[1]) << 16) | ((int(f[2]) - RIPARIAN_BASE) / RIPARIAN_CLUMP_MAX)
			bank_clumps[clump] = int(bank_clumps.get(clump, 0)) + 1

		if trunk_filter and f[0] == TIER_PLANT and not trunks.is_empty() and _in_trunk(trunks, x, z):
			continue

		kept.append([(f[1] << 16) | f[2], Vector3(x, f[4], z), height, f[7]])

	# A bank thicket that lost members to the room rules keeps them only while 4 or more stand (every shrub grows in a clump of 4 or more).
	for row in kept:
		var number: int = int(row[0]) & 0xffff

		if number >= RIPARIAN_BASE and number < SPRING_BASE and not (_by_id[int(row[0]) >> 16] as Dictionary).has("drift"):
			@warning_ignore("integer_division")
			var spot: int = (number - RIPARIAN_BASE) / RIPARIAN_CLUMP_MAX

			if int(bank_clumps.get((int(row[0]) & ~0xffff) | spot, 0)) < RIPARIAN_CLUMP_MIN:
				continue

		result["ids"].append(row[0])
		result["positions"].append(row[1])
		result["heights"].append(row[2])
		result["yaws"].append(row[3])

	return result


const BELT_M := 20.0         # palm belt (Dave 2026-11-02): on the dirt side of the sand / dirt edge only the species with a "belt" row (palms, ferns) grow, this wide
const BEACH_GRASS_M := 8.0   # and grass on the sand stays within this of the dirt: none on open sand
const TIER_FIRST := 0
const TIER_GROWN := 1
const TIER_YOUNG := 2
const TIER_SHRUB := 3
const TIER_PLANT := 4
const STAND_BASE := 49152   # stand cells' item numbers start here (main grid cells stay below)
const STEEP_FROM := 0.20    # ground slope (rise over run) where hardwoods start to thin
const STEEP_TO := 0.60      # and where they are nearly gone
const FOOT_FROM := 0.12     # tree belts: ground slope where the softwood belt begins and hardwoods start to give way
const FOOT_TO := 0.30       # and where the belt is thickest (below the steep cutoff of each species)
const HARD_POOR_SOIL := 0.4 # the hardwoods' chance multiplier on the poorest soil
const PLATEAU_RING_M := 40.0
const SOFT_FLAT := 0.15     # softwood share of the trees on fertile flat land (Dave 12 Dec 2026: softwood mingles with the hardwoods)
const SOFT_HILL := 0.9      # and on full hill ground: slopes past FOOT_TO, ridges, poor soil, below a mountain
const SOFT_KEEP := 0.8      # a biome whose table is this much softwood or more (boreal) keeps its own share on the flat
const PLATEAU_HILL := 0.3   # a rich plateau counts as hill ground at most this much (mostly hardwoods there)
const SOFT_TALL_TO := 0.47  # softwoods keep full height to this slope (25 degrees)
const SOFT_SHORT_AT := 0.84 # and are SOFT_STEEP_HEIGHT of it from this slope (40 degrees)
const SOFT_STEEP_HEIGHT := 0.5
const TREE_LINE_BAND := 0.25    # the top quarter of a softwood's altitude range is its tree line band
const TREE_LINE_THIN := 0.3     # its chance at the top of the band
const TREE_LINE_HEIGHT := 0.35  # and its height there (low, bent trees)
const SUNNY_FROM := 0.08        # slopes gentler than this have no sunny or shaded side; full from SUNNY_TO
const SUNNY_TO := 0.25
const MIX_MINOR := 0.12     # the old rules' evergreen multiplier in the lowlands: still decides which older trees keep their place (_softwood_extra)
const MIX_HARD_AT_MOUNTAIN := 0.05   # the hardwoods' chance multiplier below a mountain (about 88% firs there)
const MOUNTAIN_RISE_FROM := 25.0    # high ground within MOUNTAIN_RING_M standing this far above the spot starts to count as "below a mountain"
const MOUNTAIN_RISE_TO := 120.0     # and this far above counts fully
const MOUNTAIN_RING_M := [200.0, 450.0]
const LEDGE_MAX_SLOPE := 0.30   # a ledge: the surface within 1.5 m is flatter than this
const LEDGE_CHANCE := 0.3       # share of ledge spots that grow something
const MONTANE_PATCH_M := 30.0   # size of the squares that are or are not a low evergreen patch
const MONTANE_PATCH_SHARE := 0.7   # (was 0.4) a thicker evergreen belt on the hill ground
const NURSERY_EVERY_M := 60.0   # young-conifer nurseries: one grid square in NURSERY_CHANCE holds one
const NURSERY_CHANCE := 0.25
const NURSERY_RADIUS_M := [6.0, 12.0]
const PARENT_REACH_M := 3.0     # a young conifer outside a nursery needs a grown crown this close
const MIN_TREE_GAP := 1.8   # trees never closer than 6 ft (owner, 2026-10-18)
const PLANT_MIN_GAP := 0.3   # plants and shrubs of a patch: as close as the table's spacing says, never closer than this
const PATCH_MAX_PLANTS := 48   # item numbers of a patch: STAND_BASE + slot * PATCH_MAX_PLANTS + k stay inside 16 bits
const SAPLING_M := 2.0            # trees shorter than this are saplings a player pushes through: no trunk collider (collider_radius)
const LOG_COLLIDER_MIN_M := 4.0   # fallen logs this long or longer get a capsule collider (near the player only)
const CLEAR_MARKER_M := 6.0         # no tree or shrub this close to an NPC marker
const CLEAR_SOFT_M := 5.0           # and the wood thins back in over this much more
const SHRUB_TRUNK_GAP := 1.0   # a shrub tucks in under a tree, but not against its trunk


func _tier(item: Dictionary, height: float) -> int:
	if item["kind"] == KIND_PLANT:
		return TIER_PLANT

	if item["kind"] == KIND_SHRUB:
		return TIER_SHRUB

	if item["first"]:
		return TIER_FIRST

	return TIER_YOUNG if height < float(item["young_below"]) else TIER_GROWN


# Low, dense evergreen patches on steep and ridge ground (see the header): walks the species'
# stand cells in 12 m squares, skipping squares that are not hilly, and adds the cells that no
# stand circle already used. Heights 1 to 3 m ("low to the ground").
func _montane_cells(item: Dictionary, data, chunk: Vector2i, origin: Vector2, species_id: int, rng: RandomNumberGenerator, found: Array, stand_used: Dictionary) -> void:
	var stand: Dictionary = item["stand"]
	var spacing: float = stand["spacing_m"]
	var per_row: int = int(ceil(chunk_m / spacing))
	var block: int = maxi(int(ceil(12.0 / spacing)), 1)
	var fill: float = float(stand["fill"])
	var per_biome: PackedFloat32Array = item["per_biome"]

	for bz in range(0, per_row, block):
		for bx in range(0, per_row, block):
			var mx: float = origin.x + (float(bx) + float(block) * 0.5) * spacing
			var mz: float = origin.y + (float(bz) + float(block) * 0.5) * spacing
			var steep: float = smoothstep(STEEP_FROM, STEEP_TO, _slope_at(data, mx, mz))
			var hill: float = maxf(steep, 0.5 * _ridge_factor(data, mx, mz, data.height_at(mx, mz)))

			if hill < 0.12:
				continue

			var patch: float = rng_pick(floorf(mx / MONTANE_PATCH_M) * MONTANE_PATCH_M, floorf(mz / MONTANE_PATCH_M) * MONTANE_PATCH_M, species_id + 31)

			if patch >= MONTANE_PATCH_SHARE:
				continue

			var share: float = 0.5 * fill * smoothstep(0.12, 0.45, hill)

			for cz in range(bz, mini(bz + block, per_row)):
				for cx in range(bx, mini(bx + block, per_row)):
					var index: int = cz * per_row + cx

					if stand_used.has(index):
						continue

					rng.seed = _mix(data.flora_seed, chunk.x * 65536 + chunk.y, species_id, STAND_BASE + index)
					var x: float = origin.x + (float(cx) + rng.randf_range(0.15, 0.85)) * spacing
					var z: float = origin.y + (float(cz) + rng.randf_range(0.15, 0.85)) * spacing
					var keep: float = rng.randf()
					var size: float = rng.randf()
					var yaw: float = rng.randf() * TAU

					if x >= origin.x + chunk_m or z >= origin.y + chunk_m or keep >= share:
						continue

					var k: int = data.nearest(x, z)

					if per_biome[data.biome[k]] <= 0.0 or keep >= share * _soil_growth[data.soil[k]]:
						continue

					var y: float = _ground_ok(item, data, k, x, z)

					if is_nan(y):
						continue

					var height: float = lerpf(0.9, 3.2, size)
					found.append([_tier(item, height), species_id, STAND_BASE + index, x, y, z, height, yaw, spacing])


# Signed distance in metres from a spot to the sand / dirt edge, probed on rings of eight directions every 4 m out to `reach`:
# positive on dirt (the distance to the nearest beach biome), negative on sand (minus the distance to the nearest dirt), and
# 1000 or -1000 when no edge is within reach. Ocean is neither sand nor dirt.
func _edge_m(data, x: float, z: float, cache: Dictionary) -> float:
	var key: Vector2i = Vector2i(int(floor(x / 4.0)), int(floor(z / 4.0)))

	if cache.has(key):
		return cache[key]

	# Probed from the cell centre, so every spot in a cell gets the same answer whichever is asked first (stable, and the test can ask the same way).
	var value: float = _edge_probe(data, (float(key.x) + 0.5) * 4.0, (float(key.y) + 0.5) * 4.0, BELT_M)
	cache[key] = value
	return value


func _edge_probe(data, x: float, z: float, reach: float) -> float:
	var here: int = data.biome[data.nearest(x, z)]

	if here == _ocean_id:
		return 1000.0

	var on_sand: bool = here == _beach_id
	var r: float = 4.0

	while r <= reach + 0.01:
		for a in range(8):
			var ang: float = TAU * float(a) / 8.0
			var b: int = data.biome[data.nearest(x + cos(ang) * r, z + sin(ang) * r)]

			if b != _ocean_id and (b == _beach_id) != on_sand:
				return -r if on_sand else r

		r += 4.0

	return -1000.0 if on_sand else 1000.0


# True when the spot or the centre of its 4 m edge cell stands on sand.
func _on_sand(data, x: float, z: float) -> bool:
	if data.biome[data.nearest(x, z)] == _beach_id:
		return true

	return data.biome[data.nearest((floor(x / 4.0) + 0.5) * 4.0, (floor(z / 4.0) + 0.5) * 4.0)] == _beach_id


# The edge rules for a spot in a chunk with sand: in the belt only the belt species stand; on the sand grass keeps near the dirt.
func _beach_rules_ok(item: Dictionary, data, x: float, z: float, cache: Dictionary) -> bool:
	var is_grass: bool = item["shape"] == "grass"

	if item["belt"] > 0.0:
		return true

	var here: int = data.biome[data.nearest(x, z)]

	if here == _ocean_id:
		# Grass on a shore cell counted as sea still keeps off open sand (its 4 m probe cell can be sand).
		return not is_grass or _edge_m(data, x, z, cache) >= -BEACH_GRASS_M

	if here == _beach_id:
		if not is_grass:
			return true

		var edge: float = _edge_m(data, x, z, cache)
		return edge < 0.0 and edge >= -BEACH_GRASS_M

	return _edge_m(data, x, z, cache) > BELT_M


# A shore species (flora.json "shore": within_m, optional biomes) stands only within within_m of inland water in its listed biomes
# (water cells of the tile or the settled water); elsewhere it is not restricted. Probed on three rings of eight directions.
func _shore_ok(item: Dictionary, data, k: int, x: float, z: float) -> bool:
	var shore: Dictionary = item["shore"]

	if not shore["all_biomes"] and shore["mask"][data.biome[k]] == 0:
		return true

	var reach: float = shore["within_m"]
	var sim: PackedFloat32Array = data.sim_snapshot()

	for step in range(1, 4):
		var r: float = reach * float(step) / 3.0

		for a in range(8):
			var ang: float = TAU * float(a) / 8.0
			var j: int = data.nearest(x + cos(ang) * r, z + sin(ang) * r)

			if (data.water_class[j] > 1 and not is_nan(data.water_surface[j])) or (not sim.is_empty() and not is_nan(sim[j])):
				return true

	return false


# Spring cover (Dave 9 Nov 2026: "use low shrubs that block the view of the ground in clumps over the spring head so its hidden. let the water just run out
# from under the bush"; design R6 as built, "The spring cover"). Every ground spring of the tile (TileTerrainData.ground_springs, cover "bushes") gets
# one clump of a low shrub: the first species of the rules' list that grows in the head's biome, else the list's first (every spring is hidden).
# The plants lie on a sunflower spiral from beside the head (the first within 0.6 m) out to the clump's radius, so they are spread evenly, 0.8 m and more apart, and the
# crowns close; their heights come from the low end of the species' range. The clump is never thinned: no moisture, soil, slope or near-water
# rule, since the water runs out from under it. Only open lake or sea and a cave mouth drop a plant. It claims its ground first
# (the landmark tier), so other shrubs keep off it. Item numbers: SPRING_BASE + the spring's place in the tile's list x SPRING_MAX_PLANTS + the
# plant's number (SPRING_BASE, SPRING_MAX_PLANTS at the top). Cover species are patch species, which never use the main grid's numbers (below STAND_BASE), so no number is used twice.


# The cover rules with their species looked up; a listed species that is missing or has no patch is left out with an error.
func _cover_rules(rules: Dictionary) -> Dictionary:
	if rules.is_empty():
		return {}

	var out: Dictionary = {
		"species": [],
		"count": _range_of(rules.get("count", [12, 16])),
		"radius_m": _range_of(rules.get("radius_m", [2.0, 2.8])),
		"low_share": clampf(float(rules.get("height_low_share", 0.33)), 0.0, 1.0),
		"jitter_m": float(rules.get("jitter_m", 0.08)),
		"spacing_m": maxf(float(rules.get("spacing_m", 0.6)), PLANT_MIN_GAP),
	}

	for name in rules.get("species", []):
		var found: Dictionary = {}

		for item in species:
			if item["name"] == str(name):
				found = item

		if found.is_empty() or not found.has("patch") or found["kind"] != KIND_SHRUB:
			push_error("flora_placer: spring cover species %s is not a patch shrub in the flora table, left out" % str(name))
			continue

		out["species"].append(found)

	if int(out["count"].y) > SPRING_MAX_PLANTS:
		push_error("flora_placer: spring cover count %d is over SPRING_MAX_PLANTS %d; capped" % [int(out["count"].y), SPRING_MAX_PLANTS])
		out["count"] = Vector2(float(out["count"].x), float(SPRING_MAX_PLANTS))

	return out if not out["species"].is_empty() else {}


# Adds the plants of the spring clumps that stand in this chunk to `found`.
func _spring_cover(origin: Vector2, data, found: Array) -> void:
	if _cover.is_empty() or data.ground_springs.is_empty():
		return

	var reach: float = float(_cover["radius_m"].y) + float(_cover["jitter_m"])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()

	for index in range(mini(data.ground_springs.size(), SPRING_MAX_COUNT)):
		var spring: Array = data.ground_springs[index]
		var head: Vector3 = spring[0]

		if str(spring[2]) != "bushes" or head.x + reach < origin.x or head.x - reach >= origin.x + chunk_m or head.z + reach < origin.y or head.z - reach >= origin.y + chunk_m:
			continue

		var item: Dictionary = _cover["species"][0]
		var biome_here: int = data.biome[data.nearest(head.x, head.z)]

		for candidate in _cover["species"]:
			if candidate["per_biome"][biome_here] > 0.0:
				item = candidate
				break

		var hx: int = int(round(head.x * 10.0))
		var hz: int = int(round(head.z * 10.0))
		rng.seed = _mix(_spring_seed, hx, hz, int(item["id"]))
		var plants: int = int(round(lerpf(float(_cover["count"].x), float(_cover["count"].y), rng.randf())))
		var radius: float = lerpf(float(_cover["radius_m"].x), float(_cover["radius_m"].y), rng.randf())
		var turn: float = rng.randf() * TAU
		var low_top: float = lerpf(float(item["height_min"]), float(item["height_max"]), float(_cover["low_share"]))

		for n in range(plants):
			rng.seed = _mix(_spring_seed, hx + 7919 * (n + 1), hz, int(item["id"]))
			# The sunflower spiral with the half-step start (Vogel 1979): the least gap between two plants is 0.77 m for 12 to 16 plants
			# in 2.0 to 2.8 m (0.63 m after the jitter), over the 0.5 m spacing. Starting at the head itself (n / plants) put the first two plants radius / sqrt(plants) apart, under the
			# clump's spacing for a small dense clump, and the second was dropped (#802 gate: 78 of 81 sampled plants kept).
			var distance: float = radius * sqrt((float(n) + 0.5) / float(plants))
			var angle: float = turn + GOLDEN_ANGLE * float(n)
			var jitter: float = float(_cover["jitter_m"]) if n > 0 else 0.0
			var x: float = head.x + cos(angle) * distance + (rng.randf() * 2.0 - 1.0) * jitter
			var z: float = head.z + sin(angle) * distance + (rng.randf() * 2.0 - 1.0) * jitter

			if x < origin.x or z < origin.y or x >= origin.x + chunk_m or z >= origin.y + chunk_m:
				continue

			var k: int = data.nearest(x, z)

			if data.water_class[k] == OCEAN_CLASS or data.water_class[k] == LAKE_CLASS:
				continue

			if not data.cave_openings.is_empty() and data.in_cave_opening(x, z):
				continue

			var height: float = lerpf(float(item["height_min"]), low_top, rng.randf())
			found.append([TIER_FIRST, int(item["id"]), SPRING_BASE + index * SPRING_MAX_PLANTS + n, x, generator.surface_height_on(data, x, z), z, height, rng.randf() * TAU, float(_cover["spacing_m"])])


# Ground slope (rise over run) from the tile's height map, over 4 m.
func _slope_at(data, x: float, z: float) -> float:
	return Vector2(data.height_at(x + 2.0, z) - data.height_at(x - 2.0, z), data.height_at(x, z + 2.0) - data.height_at(x, z - 2.0)).length() / 4.0


# Slope of the real surface within 1.5 m: small on a ledge or outcrop top even on a steep face.
func _fine_slope(data, x: float, z: float) -> float:
	return Vector2(generator.surface_height_on(data, x + 1.5, z) - generator.surface_height_on(data, x - 1.5, z), generator.surface_height_on(data, x, z + 1.5) - generator.surface_height_on(data, x, z - 1.5)).length() / 3.0


# The ground checks every spot must pass; the ground height, or NAN.
func _ground_ok(item: Dictionary, data, k: int, x: float, z: float, in_belt: bool = false, near_water: float = 0.0) -> float:
	var wet: int = mini(data.moisture[k] + roundi(WET_MOISTURE * near_water), 255)   # by water the ground is wetter: wet-ground species stand at the bank

	# Belt ground by the sand is dry; the belt species stand there whatever the moisture says.
	if not in_belt and (wet < item["moisture_min"] or wet > item["moisture_max"]):
		return NAN

	var water: int = data.water_class[k]

	if water != 0 and (item["water_mask"] & (1 << water)) == 0:
		return NAN

	# A cave mouth opened the ground here (spring caves, Dave 3 Nov 2026): nothing grows in the cut or floats over the entrance.
	if not data.cave_openings.is_empty() and data.in_cave_opening(x, z):
		return NAN

	# Trees never stand in water, only at its edge: no inland water at the spot or within a few meters around it. A shrub stands on any bank
	# whose ground is over the water beside it (Dave 10 Nov 2026: bushes on both banks; data/water/riparian.json shrub_bank_clear_m).
	if item["kind"] == KIND_TREE and _near_water(data, x, z):
		return NAN

	if item["kind"] == KIND_SHRUB and _under_water(data, x, z):
		return NAN

	# A river's bed is bare (Dave 5 Nov 2026, x 53182 z 68505: "the grass is still there which means its not a riverbed"): no grass or plant other than reeds
	# within RIVER_BED_M of river water, so the channel between the wet cells reads as bed, not lawn.
	if item["kind"] == KIND_PLANT and item["shape"] != "reed" and _near_river(data, x, z):
		return NAN

	var slope: float = _slope_at(data, x, z)

	if slope > item["max_slope"]:
		# Only hardy species, only on a flat ledge, and only some of the spots.
		if not item["ledge"] or rng_pick(x + 17.0, z + 23.0, item["id"]) >= LEDGE_CHANCE or _fine_slope(data, x, z) > LEDGE_MAX_SLOPE:
			return NAN

	var y: float = generator.surface_height_on(data, x, z)

	if y < item["altitude_min"] or y > item["altitude_max"]:
		return NAN

	# Nothing grows under water: ground within WET_FOOT_M of the sea or a lake or river level stays bare, except reeds.
	if item["shape"] != "reed":
		var level: float = SEA_LEVEL_M

		if not is_nan(data.water_surface[k]):
			level = maxf(level, data.water_surface[k])

		var sim: PackedFloat32Array = data.sim_snapshot()

		if not sim.is_empty() and not is_nan(sim[k]):
			level = maxf(level, sim[k])

		if y < level + WET_FOOT_M:
			return NAN

	return y


# How far a tree or shrub keeps others off: its table crown, grown with its
# height (young trees are small and crowd close; big old ones stand apart).
static func spacing_radius(item: Dictionary, height: float) -> float:
	if item["kind"] != KIND_TREE:
		return float(item["crown"])

	return float(item["crown"]) * clampf(height / float(item["height_ref"]), 0.3, 1.2)


# The least distance between two woody items: trees by their spacing radii
# (capped at OCCUPANCY_CELL, never under 6 ft); trees of one stand by the
# stand's spacing (shrub stands too: hazel clumps); a shrub keeps only clear
# of trunks under a tree.
static func min_gap(kind_a: int, radius_a: float, stand_a: float, species_a: int, kind_b: int, radius_b: float, stand_b: float, species_b: int) -> float:
	if stand_a > 0.0 and stand_b > 0.0 and species_a == species_b:
		return maxf(minf(stand_a, stand_b), MIN_TREE_GAP if kind_a == KIND_TREE else PLANT_MIN_GAP)

	if kind_a == KIND_SHRUB and kind_b == KIND_SHRUB:
		return minf(0.6 * (radius_a + radius_b), OCCUPANCY_CELL)

	if kind_a == KIND_SHRUB or kind_b == KIND_SHRUB:
		return SHRUB_TRUNK_GAP

	return maxf(minf(0.6 * (radius_a + radius_b), OCCUPANCY_CELL), MIN_TREE_GAP)


# The radius of the collider a placed item gets, 0 for none. Trees: their trunk, when it is 0.1 m or thicker and the tree is SAPLING_M
# or taller (no collider for saplings: the approved felling design amendment 3, docs/mirror/tech/DECISIONS.md 2026-10-20; before 23 Nov every
# seedling had an invisible 3 m pole a few mm wide, 38% of all trunk colliders, world_audit.gd "sapling_collider"). Shrubs and plants: none, whatever their height (Dave
# 5 Nov 2026: bushes, ferns and sticks never stop the player; walking through them is louder instead, server_flora.in_undergrowth and
# server_animals senses.undergrowth_noise).
static func collider_radius(kind: int, trunk_m: float, size_scale: float, height: float) -> float:
	if kind == KIND_TREE:
		return trunk_m * size_scale if trunk_m >= 0.1 and height >= SAPLING_M else 0.0

	return 0.0


# A fallen log or hollow log's collider: (radius, length) of a capsule lying along the model's x axis (the model is centred on the item), or
# Vector2.ZERO for none. Only logs of LOG_COLLIDER_MIN_M and more block; shorter ones are walk-through. The radius is the one the model is
# built with (tree_builder _fallen_log), so a log whose top (twice the radius) is under the player's 0.5 m step-up is stepped onto.
static func log_collider(length: float, crown: float) -> Vector2:
	if length < LOG_COLLIDER_MIN_M:
		return Vector2.ZERO

	return Vector2(clampf(maxf(crown * 0.12, length * 0.075), 0.14, 0.45), length)


# True when (x, z) lies inside the trunk of a tree kept so far (trunks: occupancy cell -> [x, z, radius]). A trunk is at most a few metres wide,
# narrower than an occupancy cell, so the 3 x 3 cells round the point hold every trunk that can reach it.
static func _in_trunk(trunks: Dictionary, x: float, z: float) -> bool:
	var home: Vector2i = Vector2i(int(floor(x / OCCUPANCY_CELL)), int(floor(z / OCCUPANCY_CELL)))

	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var key: Vector2i = home + Vector2i(dx, dz)

			if not trunks.has(key):
				continue

			for t in trunks[key]:
				if Vector2(x - float(t[0]), z - float(t[1])).length() < float(t[2]):
					return true

	return false


# 2 under a dense crown, 1 under a light one, 0 in the open.
func _shade_at(canopies: Dictionary, x: float, z: float) -> int:
	var ci: int = int(floor(x / OCCUPANCY_CELL))
	var cj: int = int(floor(z / OCCUPANCY_CELL))
	var shade: int = 0

	for dj in range(-1, 2):
		for di in range(-1, 2):
			for c in canopies.get(Vector2i(ci + di, cj + dj), []):
				if Vector2(x - c[0], z - c[1]).length_squared() < c[2] * c[2] * 0.7:
					shade = maxi(shade, c[3])

	return shade


# A young-conifer nursery: a patch on a world grid (NURSERY_EVERY_M squares, one in NURSERY_CHANCE of them, a jittered centre, a radius of NURSERY_RADIUS_M), the same whatever chunk asks.
func _nursery_at(x: float, z: float) -> bool:
	var gi: int = int(floor(x / NURSERY_EVERY_M))
	var gj: int = int(floor(z / NURSERY_EVERY_M))

	for dj in range(-1, 2):
		for di in range(-1, 2):
			var h: int = _mix(_stand_seed, gi + di, gj + dj, 977)

			if float(h % 10007) / 10007.0 >= NURSERY_CHANCE:
				continue

			var centre: Vector2 = Vector2((float(gi + di) + float((h >> 8) % 1000) / 1000.0) * NURSERY_EVERY_M, (float(gj + dj) + float((h >> 18) % 1000) / 1000.0) * NURSERY_EVERY_M)
			var radius: float = NURSERY_RADIUS_M[0] + (NURSERY_RADIUS_M[1] - NURSERY_RADIUS_M[0]) * float((h >> 28) % 100) / 100.0

			if Vector2(x - centre.x, z - centre.y).length_squared() < radius * radius:
				return true

	return false


# Is a grown tree's crown within PARENT_REACH_M of the spot (so a young conifer stands under or beside a parent)?
func _parent_near(canopies: Dictionary, x: float, z: float) -> bool:
	var ci: int = int(floor(x / OCCUPANCY_CELL))
	var cj: int = int(floor(z / OCCUPANCY_CELL))

	for dj in range(-1, 2):
		for di in range(-1, 2):
			for c in canopies.get(Vector2i(ci + di, cj + dj), []):
				var reach: float = c[2] + PARENT_REACH_M

				if Vector2(x - c[0], z - c[1]).length_squared() < reach * reach:
					return true

	return false


# The groves of a grove species that can reach the chunk at `origin`: [center, radius] pairs.
func _groves_near(item: Dictionary, grove: Dictionary, seed: int, species_id: int, origin: Vector2) -> Array:
	var every: float = grove["every_m"]
	var reach: float = grove["radius_max"]
	var found: Array = []

	for gj in range(int(floor((origin.y - reach) / every)), int(floor((origin.y + chunk_m + reach) / every)) + 1):
		for gi in range(int(floor((origin.x - reach) / every)), int(floor((origin.x + chunk_m + reach) / every)) + 1):
			var h: int = _mix(seed, gi, gj, species_id)

			if float(h % 10007) / 10007.0 >= float(grove["chance"]):
				continue

			# Kept off the square's edges so groves never run together.
			var fx: float = float((h >> 14) % 1000) / 1000.0
			var fz: float = float((h >> 24) % 1000) / 1000.0
			var fr: float = float((h >> 34) % 1000) / 1000.0
			var radius: float = lerpf(grove["radius_min"], grove["radius_max"], fr)
			var margin: float = minf(radius / every, 0.45)
			var center: Vector2 = Vector2((float(gi) + lerpf(margin, 1.0 - margin, fx)) * every, (float(gj) + lerpf(margin, 1.0 - margin, fz)) * every)

			if center.x + radius < origin.x or center.x - radius > origin.x + chunk_m or center.y + radius < origin.y or center.y - radius > origin.y + chunk_m:
				continue

			found.append([center, radius])

	for g in grove["fixed"]:
		if g[0].x + g[1] >= origin.x and g[0].x - g[1] <= origin.x + chunk_m and g[0].y + g[1] >= origin.y and g[0].y - g[1] <= origin.y + chunk_m:
			found.append(g)

	return found


# Patches of one species in a chunk. Patch centres come from a hashed grid (every_m), so the same patch is found from every
# chunk it touches; each plant is drawn from the patch cell and its own number only, so two chunks (and two tiles) agree.
# Item number = STAND_BASE + slot * PATCH_MAX_PLANTS + k, where slot is the patch cell's place in this chunk's window.
func _place_patches(item: Dictionary, data, _chunk: Vector2i, origin: Vector2, species_id: int, found: Array) -> void:
	var patch: Dictionary = item["patch"]
	var every: float = patch["every_m"]
	# radius_m and spacing_m are given for scale 1 and grow with the patch scale (a 3x bush would overlap its neighbours).
	var reach: float = (float(patch["radius_max"]) + float(patch["spiral"]) * 1.05 * sqrt(float(patch["count_max"]) + 0.5)) * float(patch["scale_max"])
	var per_biome: PackedFloat32Array = item["per_biome"]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	var gi0: int = int(floor((origin.x - reach) / every))
	var gj0: int = int(floor((origin.y - reach) / every))
	var gi1: int = int(floor((origin.x + chunk_m + reach) / every))
	var gj1: int = int(floor((origin.y + chunk_m + reach) / every))
	var width: int = gi1 - gi0 + 1

	for gj in range(gj0, gj1 + 1):
		for gi in range(gi0, gi1 + 1):
			var h: int = _mix(_patch_seed, gi, gj, species_id)

			if float(h % 10007) / 10007.0 >= float(patch["chance"]):
				continue

			var slot: int = (gj - gj0) * width + (gi - gi0)

			if (slot + 1) * PATCH_MAX_PLANTS > 65536 - STAND_BASE:
				continue

			var fx: float = float((h >> 14) % 1000) / 1000.0
			var fz: float = float((h >> 24) % 1000) / 1000.0
			var fr: float = float((h >> 34) % 1000) / 1000.0
			var fn: float = float((h >> 44) % 1000) / 1000.0
			var fs: float = float((h >> 54) % 1000) / 1000.0
			# One scale for the whole patch, from the patch cell.
			var scale: float = lerpf(patch["scale_min"], patch["scale_max"], fs)
			var main_plants: int = int(round(lerpf(float(patch["count_min"]), float(patch["count_max"]), fn)))

			if not (patch["count_sizes"] as Array).is_empty():
				main_plants = _patch_size(patch["count_sizes"], fn)
			var radius: float = lerpf(patch["radius_min"], patch["radius_max"], fr) * scale

			if float(patch["spiral"]) > 0.0:
				radius = float(patch["spiral"]) * 1.05 * sqrt(float(main_plants) + 0.5) * scale
			var margin: float = minf(radius / every, 0.45)
			var center: Vector2 = Vector2((float(gi) + lerpf(margin, 1.0 - margin, fx)) * every, (float(gj) + lerpf(margin, 1.0 - margin, fz)) * every)

			if center.x + radius < origin.x or center.x - radius > origin.x + chunk_m or center.y + radius < origin.y or center.y - radius > origin.y + chunk_m:
				continue

			# by_biome decides for the whole patch (at its centre), not plant by plant, so a thicket is never thinned into single bushes.
			if patch["by_biome"]:
				var centre_k: int = data.nearest(center.x, center.y)

				if float((h >> 4) % 1000) / 1000.0 >= per_biome[data.biome[centre_k]] / float(item["peak"]):
					continue

			var plants: int = main_plants + int(patch["ring_count"])

			for n in range(plants):
				rng.seed = _mix(_patch_seed, gi * 31 + n, gj, species_id + 977)
				var angle: float = rng.randf() * TAU
				var ring: bool = n >= main_plants
				var distance: float = sqrt(rng.randf()) * radius if not ring else radius * (1.25 + 0.6 * rng.randf())

				if float(patch["spiral"]) > 0.0 and not ring:   # same draws as above, so the other patch species place as before
					var turn: float = fr * TAU   # each patch's spiral turned its own way
					angle = turn + float(n) * 2.39996 + (angle / TAU - 0.5) * 0.1
					distance = float(patch["spiral"]) * scale * sqrt(float(n) + 0.5) * lerpf(0.96, 1.04, distance / maxf(radius, 0.001))
				var size: float = rng.randf()
				var yaw: float = rng.randf() * TAU
				var keep: float = rng.randf()
				var x: float = center.x + cos(angle) * distance
				var z: float = center.y + sin(angle) * distance

				if x < origin.x or z < origin.y or x >= origin.x + chunk_m or z >= origin.y + chunk_m:
					continue

				var k: int = data.nearest(x, z)

				if per_biome[data.biome[k]] <= 0.0:
					continue

				if item["kind"] != KIND_PLANT and keep >= float(patch["fill"]) * _soil_growth[data.soil[k]]:
					continue

				var y: float = _ground_ok(item, data, k, x, z)

				if is_nan(y):
					continue

				var grown: Dictionary = item

				if patch.has("mix_item") and rng.randf() < float(patch["mix_share"]):   # drawn after the others, so a patch without a mix places as before
					grown = patch["mix_item"]

				var height: float = lerpf(grown["height_min"], grown["height_max"], size) * scale * (float(patch["ring_scale"]) if ring else 1.0)
				found.append([_tier(grown, height), int(grown["id"]), STAND_BASE + slot * PATCH_MAX_PLANTS + n, x, y, z, height, yaw, float(patch["spacing_m"]) * scale])


# A patch's plant count from its size classes ([[min, max, share], ...]): fn (0 to 1) picks the class by share, the rest of it the count inside.
static func _patch_size(sizes: Array, fn: float) -> int:
	var total: float = 0.0

	for row in sizes:
		total += float(row[2])

	var at: float = fn * total

	for row in sizes:
		if at < float(row[2]) or row == sizes[-1]:
			return clampi(int(round(lerpf(float(row[0]), float(row[1]), clampf(at / maxf(float(row[2]), 0.0001), 0.0, 1.0)))), 1, PATCH_MAX_PLANTS)

		at -= float(row[2])

	return 1


# A table value that is either a number or a [low, high] pair, as (low, high).
static func _range_of(value: Variant) -> Vector2:
	if value is Array:
		return Vector2(float(value[0]), float(value[1]))

	return Vector2(float(value), float(value))


func _in_grove(groves: Array, x: float, z: float) -> bool:
	for g in groves:
		# A ragged edge: the radius wobbles around the grove.
		var off: Vector2 = Vector2(x, z) - g[0]
		var wobble: float = 1.0 + 0.15 * sin(atan2(off.y, off.x) * 5.0 + g[0].x)

		if off.length() < g[1] * wobble:
			return true

	return false


# The patch field, about -1 to 1, the same across the wrap seam.
const WATER_MARGIN_M := 4.0
const WET_SEED := 7919           # the second plants by water draw from their own stream (species id + this)
const WET_CELL_M := 2.0          # W is worked out once per cell this size (its centre): a chunk asks about the same bank thousands of times
const WET_TALLER := 0.25         # by water a plant or shrub is up to this much taller (at the edge, W 1)
const WET_MOISTURE := 50.0       # and its ground reads this much wetter (of 255) for the moisture range: wet-ground species qualify by the bank


# The fresh water samples (Vector2i sample -> its water level) within NearWater.REACH_M plus a sample of a chunk: rivers, lakes, brooks,
# seasonal channels and ponds, marsh, and the live water (sim_snapshot: settled water and, on the server, a dug trench or pond once it holds
# water). Not the sea. Empty when there is none: the chunk grows as it always did.
# brooks gets the keys that are record brooks (narrow water: riparian.json brook_half_m either side).
func _wet_samples(data, origin: Vector2, brooks: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {}
	var sp: float = data.spacing_m
	var reach: float = maxf(NearWater.REACH_M, float(_riparian.get("reach_m", 0.0)) + float(_riparian.get("brook_half_m", 0.0))) + sp   # the bank shrubs reach further
	var sim: PackedFloat32Array = data.sim_snapshot()
	var ocean: int = _ocean_water
	var i0: int = maxi(int(floor((origin.x - reach - data.x0) / sp)), 0)
	var i1: int = mini(int(ceil((origin.x + chunk_m + reach - data.x0) / sp)), data.samples - 1)
	var j0: int = maxi(int(floor((origin.y - reach - data.z0) / sp)), 0)
	var j1: int = mini(int(ceil((origin.y + chunk_m + reach - data.z0) / sp)), data.samples - 1)

	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var k: int = j * data.samples + i
			var water: int = data.water_class[k]

			if water == ocean:
				continue

			var level: float = NAN

			if water > 1 and not is_nan(data.water_surface[k]):
				level = data.water_surface[k]

			if not sim.is_empty() and not is_nan(sim[k]):
				level = sim[k] if is_nan(level) else maxf(level, sim[k])

			if not is_nan(level):
				out[Vector2i(i, j)] = level

	# Record brooks (the drink channel samples: a brook the settled water may not draw, Dave 10 Nov 2026 "all brooks and water ways"): water at the
	# ground there. A sample already wet keeps its level.
	# drink_samples() is sorted (sample numbers ascending), so each row of the window is one run found by bsearch: looping over every
	# channel sample of the tile cost about 128 ms a full chunk (David4, 15 Nov 2026, flora_profile.gd), even on chunks with no brook near.
	var drink: PackedInt32Array = data.drink_samples()

	for j in range(j0, j1 + 1):
		var row_end: int = j * data.samples + i1
		var index: int = drink.bsearch(j * data.samples + i0)

		while index < drink.size() and drink[index] <= row_end:
			var k: int = drink[index]
			index += 1
			var at: Vector2i = Vector2i(k - j * data.samples, j)

			if not out.has(at) and data.water_class[k] != ocean:
				out[at] = data.height_at(data.x0 + float(at.x) * sp, data.z0 + float(at.y) * sp)
				brooks[at] = true

	return out


# The ground under the water beside it (the spot's own sample): a shrub does not stand there. A record brook sample is narrow and never counts.
func _under_water(data, x: float, z: float) -> bool:
	var k: int = data.nearest(x, z)
	var level: float = data.water_surface[k] if data.water_class[k] > 1 else NAN
	var sim_here: PackedFloat32Array = data.sim_snapshot()

	if not sim_here.is_empty() and not is_nan(sim_here[k]):
		level = sim_here[k] if is_nan(level) else maxf(level, sim_here[k])

	return not is_nan(level) and data.height_at(x, z) < level + float(_riparian.get("shrub_bank_clear_m", 0.15))


const RIPARIAN_BASE := 16384   # bank shrub item numbers (_riparian_shrubs): RIPARIAN_BASE + clump spot x RIPARIAN_CLUMP_MAX + shrub; patch shrubs leave the main grid numbers unused
const RIPARIAN_CLUMP_MAX := 8
const RIPARIAN_CLUMP_MIN := 4   # a bank thicket with fewer members standing is left out (the thicket rule, test_flora_density)
const RIPARIAN_SPECIES_M := 15.0   # one species over a block this size, so neighbouring thickets match (a stretch of elder, then of bramble)
const RIPARIAN_SEED := 104729


# data/water/riparian.json for the placer: the curve, the species as [item, weight] (patch shrubs of the flora table only).
func _riparian_rules() -> Dictionary:
	var path: String = "res://data/water/riparian.json"
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null

	if typeof(parsed) != TYPE_DICTIONARY:
		return {}

	var out: Dictionary = (parsed as Dictionary).duplicate(true)
	var chosen: Array = []

	for row in out.get("species", []):
		for item in species:
			if item["name"] == str(row[0]) and item.has("patch") and item["kind"] == KIND_SHRUB:
				chosen.append([item, maxf(float(row[1]), 0.0)])

	out["chosen"] = chosen
	var spots: int = int(ceil(chunk_m / maxf(float(out.get("clump_every_m", 5.0)), 1.0)))

	if RIPARIAN_BASE + spots * spots * RIPARIAN_CLUMP_MAX > SPRING_BASE:
		push_error("flora_placer: riparian clump_every_m %s gives %d clump spots a chunk, over the %d numbers below SPRING_BASE; none placed" % [str(out.get("clump_every_m")), spots * spots, SPRING_BASE - RIPARIAN_BASE])
		return {}

	return out if not chosen.is_empty() else {}


# A curve [[x, value], ...] at x, straight lines between, the end values beyond.
static func _curve_at(points: Array, x: float) -> float:
	if points.is_empty():
		return 0.0

	if x <= float(points[0][0]):
		return float(points[0][1])

	for n in range(1, points.size()):
		if x <= float(points[n][0]):
			return lerpf(float(points[n - 1][1]), float(points[n][1]), (x - float(points[n - 1][0])) / maxf(float(points[n][0]) - float(points[n - 1][0]), 0.0001))

	return float(points[points.size() - 1][1])


# Shrubs along the water (Dave 10 Nov 2026, docs/design/riparian_growth_design.md): thickets like every other shrub (clumps of clump_count,
# FloraLayout 14), one clump spot every clump_every_m. A spot within reach_m of a fresh water sample's edge is kept shrub_chance x
# shrub_by_m(distance) of the time: a clump of one species from the weighted list that grows in its biome, each shrub with the ground checks
# (moisture as by water), none in a record brook's own channel, none on ground more than dry_above_m over the water (a gully side). Its own
# numbers and draws.
func _riparian_shrubs(chunk: Vector2i, origin: Vector2, data, wet: Dictionary, brooks: Dictionary, found: Array) -> void:
	if _riparian.is_empty() or wet.is_empty():
		return

	var spot: float = maxf(float(_riparian.get("clump_every_m", 5.0)), 1.0)
	var spots: int = int(ceil(chunk_m / spot))
	var reach: float = float(_riparian.get("reach_m", 16.0))
	var sp: float = data.spacing_m
	var brook_half: float = float(_riparian.get("brook_half_m", 1.5))
	var best: Dictionary = {}      # spot index -> [distance from the water's edge, water level]
	var channel: Dictionary = {}   # Vector2i (sp grid) -> Array of [a, b] brook channel lines near that square

	for at in wet:
		var brook: bool = brooks.has(at)

		# Only the water's edge samples: inside a lake every spot's nearest water is an edge sample anyway, and a lake chunk stays quick.
		if not brook and wet.has(at + Vector2i(1, 0)) and wet.has(at - Vector2i(1, 0)) and wet.has(at + Vector2i(0, 1)) and wet.has(at - Vector2i(0, 1)):
			continue

		var w: Vector2 = Vector2(data.x0 + float(at.x) * sp, data.z0 + float(at.y) * sp)
		var half: float = brook_half if brook else sp * 0.5
		# A record brook runs between its samples: the line to each brook neighbour is its channel.
		var ends: Array = [w]

		if brook:
			for step in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1), Vector2i(1, -1)]:
				if brooks.has(at + step):
					ends.append(w + Vector2(step) * sp * 0.5)   # to the midpoint: the neighbour draws the other half

			for dj in range(-1, 2):
				for di in range(-1, 2):
					var near_key: Vector2i = Vector2i(floori(w.x / sp) + di, floori(w.y / sp) + dj)
					var lines: Array = channel.get(near_key, [])

					for n in range(ends.size()):
						lines.append([w, ends[n]])

					channel[near_key] = lines

		var far: float = reach + half + (sp if brook else 0.0)
		var i0: int = maxi(int(floor((w.x - far - origin.x) / spot)), 0)
		var i1: int = mini(int(floor((w.x + far - origin.x) / spot)), spots - 1)
		var j0: int = maxi(int(floor((w.y - far - origin.y) / spot)), 0)
		var j1: int = mini(int(floor((w.y + far - origin.y) / spot)), spots - 1)

		for j in range(j0, j1 + 1):
			for i in range(i0, i1 + 1):
				var p: Vector2 = Vector2(origin.x + (float(i) + 0.5) * spot, origin.y + (float(j) + 0.5) * spot)
				var d: float = p.distance_to(w)

				for n in range(1, ends.size()):
					d = minf(d, p.distance_to(Geometry2D.get_closest_point_to_segment(p, w, ends[n])))

				d = maxf(d - half, 0.0)
				var index: int = j * spots + i

				if d <= reach and (not best.has(index) or d < float(best[index][0])):
					best[index] = [d, float(wet[at])]

	var chance: float = float(_riparian.get("shrub_chance", 0.6))
	var curve: Array = _riparian.get("shrub_by_m", [])
	var dry: float = float(_riparian.get("dry_above_m", 3.0))
	var counts: Array = _riparian.get("clump_count", [5, 8])
	var radius: float = float(_riparian.get("clump_radius_m", 2.0))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()

	for index in best:
		rng.seed = _mix(data.flora_seed, chunk.x * 65536 + chunk.y, RIPARIAN_SEED, index)

		if rng.randf() >= chance * _curve_at(curve, float(best[index][0])):
			continue

		var cx: float = origin.x + (float(index % spots) + rng.randf_range(0.3, 0.7)) * spot
		@warning_ignore("integer_division")
		var cz: float = origin.y + (float(index / spots) + rng.randf_range(0.3, 0.7)) * spot
		var block: Vector2i = Vector2i(floori(cx / RIPARIAN_SPECIES_M), floori(cz / RIPARIAN_SPECIES_M))
		var pick: float = float(_mix(data.flora_seed, block.x, block.y, RIPARIAN_SEED + 1) % 100003) / 100003.0
		var biome: int = data.biome[data.nearest(cx, cz)]
		var growing: Array = (_riparian["chosen"] as Array).filter(func(row): return (row[0]["per_biome"] as PackedFloat32Array)[biome] > 0.0)
		var total: float = 0.0

		for row in growing:
			total += float(row[1])

		if total <= 0.0:
			continue

		var item: Dictionary = growing[0][0]
		var acc: float = 0.0

		for row in growing:
			acc += float(row[1]) / total

			if pick < acc:
				item = row[0]
				break

		var many: int = clampi(rng.randi_range(int(counts[0]), int(counts[1])), 1, RIPARIAN_CLUMP_MAX)
		var taller: float = 1.0 + WET_TALLER * NearWater.growth_near_water(float(best[index][0]))
		var members: Array = []

		for n in range(many):
			var turn: float = rng.randf() * TAU
			var out: float = sqrt(rng.randf()) * radius
			var size: float = rng.randf()
			var yaw: float = rng.randf() * TAU
			var x: float = cx + cos(turn) * out
			var z: float = cz + sin(turn) * out

			# Inside this chunk only (a chunk's items are packed relative to it), in the biome the species grows in, out of a brook's channel.
			if x < origin.x or z < origin.y or x >= origin.x + chunk_m or z >= origin.y + chunk_m or _in_channel(channel, sp, x, z, brook_half):
				continue

			var k: int = data.nearest(x, z)

			if (item["per_biome"] as PackedFloat32Array)[data.biome[k]] <= 0.0:
				continue

			var y: float = _ground_ok(item, data, k, x, z, false, 1.0)

			if is_nan(y) or y - float(best[index][1]) > dry:
				continue

			var height: float = lerpf(item["height_min"], item["height_max"], size) * taller
			members.append([_tier(item, height), int(item["id"]), RIPARIAN_BASE + int(index) * RIPARIAN_CLUMP_MAX + n, x, y, z, height, yaw, float(item["patch"]["spacing_m"])])

		if members.size() >= RIPARIAN_CLUMP_MIN:
			found.append_array(members)


# Whether a point is in a record brook's channel (within half of one of its lines; channel from _riparian_shrubs).
static func _in_channel(channel: Dictionary, sp: float, x: float, z: float, half: float) -> bool:
	var p: Vector2 = Vector2(x, z)

	for line in channel.get(Vector2i(floori(x / sp), floori(z / sp)), []):
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p, line[0], line[1])) < half:
			return true

	return false


# W at a spot (NearWater.growth_near_water): the distance to the nearest fresh water sample's edge (half a sample short of its centre) and the
# ground's height over that water. Worked out at the centre of its WET_CELL_M cell, once per chunk.
func _wetness(data, wet: Dictionary, x: float, z: float, cache: Dictionary) -> float:
	var key: Vector2i = Vector2i(floori(x / WET_CELL_M), floori(z / WET_CELL_M))

	if cache.has(key):
		return cache[key]

	var cx: float = (float(key.x) + 0.5) * WET_CELL_M
	var cz: float = (float(key.y) + 0.5) * WET_CELL_M
	var sp: float = data.spacing_m
	var ci: int = int(round((cx - data.x0) / sp))
	var cj: int = int(round((cz - data.z0) / sp))
	var steps: int = int(ceil((NearWater.REACH_M + sp * 0.5) / sp))
	var best: float = INF
	var level: float = NAN

	for dj in range(-steps, steps + 1):
		for di in range(-steps, steps + 1):
			var at: Vector2i = Vector2i(ci + di, cj + dj)

			if not wet.has(at):
				continue

			var d: float = Vector2(cx - (data.x0 + float(at.x) * sp), cz - (data.z0 + float(at.y) * sp)).length()

			if d < best:
				best = d
				level = wet[at]

	var w: float = 0.0

	if best < INF:
		w = NearWater.growth_near_water(maxf(best - sp * 0.5, 0.0), generator.surface_height_on(data, cx, cz) - level)

	cache[key] = w
	return w


# The second plant of a cell by water: drawn from its own numbers (five draws, kept or not), kept W of the time where the first would be
# allowed, with the same ground checks. Never a tree (trees keep their spacing), never a grove.
func _wet_extra(item: Dictionary, data, origin: Vector2, species_id: int, cell: float, count: int, cx: int, cz: int, rng_wet: RandomNumberGenerator,
		wet: Dictionary, wet_cache: Dictionary, found: Array) -> void:
	var x: float = origin.x + (float(cx) + rng_wet.randf()) * cell
	var z: float = origin.y + (float(cz) + rng_wet.randf()) * cell
	var roll: float = rng_wet.randf() * float(item["peak"])
	var size: float = rng_wet.randf()
	var yaw: float = rng_wet.randf() * TAU

	if x >= origin.x + chunk_m or z >= origin.y + chunk_m:
		return

	var w: float = _wetness(data, wet, x, z, wet_cache)

	if w <= 0.0:
		return

	var k: int = data.nearest(x, z)
	var chance: float = (item["per_biome"] as PackedFloat32Array)[data.biome[k]]

	if item["kind"] != KIND_PLANT:
		chance *= _soil_growth[data.soil[k]]

	if chance <= 0.0 or roll >= chance * w:
		return

	var y: float = _ground_ok(item, data, k, x, z, false, w)

	if is_nan(y) or (item.has("shore") and not _shore_ok(item, data, k, x, z)):
		return

	var height: float = lerpf(item["height_min"], item["height_max"], size) * (1.0 + WET_TALLER * w)

	if _slope_at(data, x, z) > item["max_slope"]:
		height *= 0.7   # a ledge: stunted, as the first plant

	found.append([_tier(item, height), species_id, count * count + cz * count + cx, x, y, z, height, yaw, 0.0])
const SEA_LEVEL_M := 0.0
const WET_FOOT_M := 0.3


const RIVER_BED_M := 4.0
const RIVER := 3


func _near_river(data, x: float, z: float) -> bool:
	for offset in [Vector2.ZERO, Vector2(RIVER_BED_M, 0.0), Vector2(-RIVER_BED_M, 0.0), Vector2(0.0, RIVER_BED_M), Vector2(0.0, -RIVER_BED_M)]:
		if data.water_class[data.nearest(x + offset.x, z + offset.y)] == RIVER:
			return true

	return false


func _near_water(data, x: float, z: float) -> bool:
	var sim_here: PackedFloat32Array = data.sim_snapshot()   # once, not per offset: it takes the tile's lock

	for offset in [Vector2.ZERO, Vector2(WATER_MARGIN_M, 0.0), Vector2(-WATER_MARGIN_M, 0.0), Vector2(0.0, WATER_MARGIN_M), Vector2(0.0, -WATER_MARGIN_M)]:
		var k: int = data.nearest(x + offset.x, z + offset.y)

		if data.water_class[k] > 1 and not is_nan(data.water_surface[k]):
			return true

		if not sim_here.is_empty() and not is_nan(sim_here[k]):
			return true

	return false


# 0 in a valley or field, 1 on a ridge top: how far the ground stands above the
# average of the ground 90 m around it.
func _ridge_factor(data, x: float, z: float, y: float) -> float:
	var total: float = 0.0

	for k in range(8):
		var a: float = TAU * float(k) / 8.0
		total += data.height_at(x + cos(a) * 90.0, z + sin(a) * 90.0)

	return smoothstep(-6.0, 14.0, y - total / 8.0)


# 0 in the lowlands, 1 on the ground below a mountain: how far the highest ground on rings 200 and
# 450 m around the spot stands above it, so the mix changes gradually with distance from the mountain.
func _mountain_near(data, x: float, z: float, y: float) -> float:
	var top: float = y

	for r in MOUNTAIN_RING_M:
		for k in range(8):
			var a: float = TAU * float(k) / 8.0
			top = maxf(top, data.height_at(x + cos(a) * r, z + sin(a) * r))

	return smoothstep(MOUNTAIN_RISE_FROM, MOUNTAIN_RISE_TO, top - y)


# 0..1: how plateau-like the spot is: the slope here and on a ring 40 m around are all gentle, so rich soil has had a chance to gather.
func _plateau(data, x: float, z: float) -> float:
	var cell: Vector2i = Vector2i(int(floorf(x / PLATEAU_RING_M)), int(floorf(z / PLATEAU_RING_M)))

	_plateau_mutex.lock()
	var known: Variant = _plateau_cache.get(cell)
	_plateau_mutex.unlock()

	if known != null:
		return known

	var cx: float = (float(cell.x) + 0.5) * PLATEAU_RING_M      # tested once per 40 m cell, at its centre (the result is a probability, so the cell edges do not show)
	var cz: float = (float(cell.y) + 0.5) * PLATEAU_RING_M
	var worst: float = _slope_at(data, cx, cz)

	for k in range(8):
		var a: float = TAU * float(k) / 8.0
		worst = maxf(worst, _slope_at(data, cx + cos(a) * PLATEAU_RING_M, cz + sin(a) * PLATEAU_RING_M))

	var value: float = 1.0 - smoothstep(0.05, 0.14, worst)

	_plateau_mutex.lock()

	if _plateau_cache.size() > 20000:
		_plateau_cache.clear()

	_plateau_cache[cell] = value
	_plateau_mutex.unlock()
	return value


# -1..1: how far the ground here faces the equator (sunny, +1) or away from it (shaded, -1), nothing on gentle ground. North is -Z.
func _sunny(data, x: float, z: float, slope: float) -> float:
	if is_nan(_equator_z) or slope < SUNNY_FROM:
		return 0.0

	var gx: float = data.height_at(x + 2.0, z) - data.height_at(x - 2.0, z)
	var gz: float = data.height_at(x, z + 2.0) - data.height_at(x, z - 2.0)
	var length: float = Vector2(gx, gz).length()

	if length <= 0.0:
		return 0.0

	var offset: float = fposmod(z - _equator_z + _half_z, 2.0 * _half_z) - _half_z   # the equator lies at -offset (the world wraps)
	var toward: float = -signf(offset)                                                 # +1: the equator is to the +Z side
	# The ground faces the equator when it falls toward it.
	return clampf(-gz * toward / length, -1.0, 1.0) * smoothstep(SUNNY_FROM, SUNNY_TO, slope)


# A stable 0..1 number per spot and species, so the woods look the same every visit.
func rng_pick(x: float, z: float, species_id: int) -> float:
	return float(_mix(int(x * 4.0), int(z * 4.0), species_id, 7919) % 10000) / 10000.0


func patch_at(x: float, z: float) -> float:
	return clampf(1.6 * generator._wrapped_noise(_patches, x, z, 600.0), -1.0, 1.0)


# Keeps crowns apart: false when another tree or shrub is too close,
# else records this one.
func _make_room(occupied: Dictionary, x: float, z: float, radius: float, stand: float, species_id: int, kind: int) -> bool:
	var ci: int = int(floor(x / OCCUPANCY_CELL))
	var cj: int = int(floor(z / OCCUPANCY_CELL))

	for dj in range(-1, 2):
		for di in range(-1, 2):
			for other in occupied.get(Vector2i(ci + di, cj + dj), []):
				var gap: float = min_gap(kind, radius, stand, species_id, other[5], other[2], other[3], other[4])

				if Vector2(x - other[0], z - other[1]).length_squared() < gap * gap:
					return false

	var key: Vector2i = Vector2i(ci, cj)

	if not occupied.has(key):
		occupied[key] = []

	occupied[key].append([x, z, radius, stand, species_id, kind])
	return true


# ---------------------------------------------------------------- flower drifts (W6)
# A drift is a big loose circle of one flower (WORLD_LOOKS_PLAN.md 4.5, F1 to F6): each 300 m region picks one drift species by weight, so a view
# shows one accent colour, and holds a few circles 8 to 30 m across, thinning to their rim. The plants are ordinary plants of that species
# (picked, stored and regrown as any other), numbered from 0 on a 1.2 m grid per chunk (214 x 214 = 45,796 numbers, below STAND_BASE, where its
# patch numbers start). A patch species uses no main grid numbers, and no patch plant is a bank shrub or spring cover (test_flower_drifts checks),
# so these numbers are free. Own seed and draws, placed after every other plant. One drift is always within 150 m of the starter camp (F6).
const DRIFT_REGION_M := 300.0
const DRIFT_SPACING_M := 1.2
const DRIFT_END := STAND_BASE          # drift numbers stay below this (a patch species' patch numbers start here)
const DRIFT_SALT := 7 << 16           # the cells' random stream (stand cells use STAND_BASE + index, below 65536)
const DRIFT_SPAWN_M := 90.0           # the starter drift's distance from the camp fire
const DRIFT_SPAWN_R := 14.0


# True when plant number `number` of a drift species is a drift plant (test_flower_drifts; GatherRules.drift_plant is the runtime check).
static func is_drift_number(number: int) -> bool:
	return number >= 0 and number < DRIFT_END


func _drift_pick(h: int) -> Dictionary:
	var total: float = 0.0

	for item in _drift_species:
		total += float(item["drift"]["weight"])

	var roll: float = float(h % 100003) / 100003.0 * total

	for item in _drift_species:
		roll -= float(item["drift"]["weight"])

		if roll < 0.0:
			return item

	return _drift_species[_drift_species.size() - 1]


# The drift circles that may reach this chunk: [centre, radius, species id], region by region, then the starter drift.
func _drift_circles(origin: Vector2) -> Array:
	var out: Array = []
	var reach: float = 0.0

	for item in _drift_species:
		reach = maxf(reach, float(item["drift"]["radius_max"]))

	for rj in range(int(floor((origin.y - reach) / DRIFT_REGION_M)), int(floor((origin.y + chunk_m + reach) / DRIFT_REGION_M)) + 1):
		for ri in range(int(floor((origin.x - reach) / DRIFT_REGION_M)), int(floor((origin.x + chunk_m + reach) / DRIFT_REGION_M)) + 1):
			var item: Dictionary = _drift_pick(_mix(_drift_seed, ri, rj, 0))
			var drift: Dictionary = item["drift"]
			var h: int = _mix(_drift_seed, ri, rj, 1)
			var n: int = int(drift["count_min"]) + int(h % (int(drift["count_max"]) - int(drift["count_min"]) + 1))

			for c in range(n):
				var hc: int = _mix(_drift_seed, ri * 16 + c, rj, 2)
				var radius: float = lerpf(drift["radius_min"], drift["radius_max"], float((hc >> 24) % 1000) / 1000.0)
				var centre: Vector2 = Vector2((float(ri) + float(hc % 1000) / 1000.0) * DRIFT_REGION_M, (float(rj) + float((hc >> 12) % 1000) / 1000.0) * DRIFT_REGION_M)

				if centre.x + radius > origin.x and centre.x - radius < origin.x + chunk_m and centre.y + radius > origin.y and centre.y - radius < origin.y + chunk_m:
					out.append([centre, radius, int(item["id"])])

	if not _drift_spawn.is_empty():
		var c0: Vector2 = _drift_spawn[0]
		var r0: float = _drift_spawn[1]

		if c0.x + r0 > origin.x and c0.x - r0 < origin.x + chunk_m and c0.y + r0 > origin.y and c0.y - r0 < origin.y + chunk_m:
			out.append(_drift_spawn)

	return out


# The starter drift (F6): the first of 8 spots DRIFT_SPAWN_M from the camp fire, starting east and turning, where a drift species grows on
# open ground (its biome, gentle slope); the first such species by id. [] with no camp or no such spot.
func _spawn_drift() -> Array:
	if _trodden.is_empty() or _drift_species.is_empty() or generator == null:
		return []

	var camp: Vector2 = _trodden[0]

	for turn in range(8):
		var at: Vector2 = camp + Vector2.from_angle(float(turn) * TAU / 8.0) * DRIFT_SPAWN_M
		var data = generator.get_tile(generator.tile_of(at.x, at.y))

		if data == null or data.placeholder or _slope_at(data, at.x, at.y) > 0.3:
			continue

		var k: int = data.nearest(at.x, at.y)

		for item in _drift_species:
			if (item["drift"]["mask"] as PackedByteArray)[data.biome[k]] != 0:
				return [at, DRIFT_SPAWN_R, int(item["id"])]

	return []


# The drift plants of a chunk, as found rows [tier, species, number, x, y, z, height, yaw, 0].
func _drift_plants(chunk: Vector2i, origin: Vector2, data) -> Array:
	var out: Array = []
	var per_row: int = int(ceil(chunk_m / DRIFT_SPACING_M))
	var used: Dictionary = {}   # species << 16 | number -> true: overlapping circles of one species never repeat a plant
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()

	if per_row * per_row > DRIFT_END:
		return out

	for circle in _drift_circles(origin):
		var centre: Vector2 = circle[0]
		var radius: float = circle[1]
		var species_id: int = circle[2]
		var item: Dictionary = _by_id[species_id]
		var drift: Dictionary = item["drift"]
		var mask: PackedByteArray = drift["mask"]
		var z0: int = maxi(int(floor((centre.y - radius - origin.y) / DRIFT_SPACING_M)), 0)
		var z1: int = mini(int(floor((centre.y + radius - origin.y) / DRIFT_SPACING_M)), per_row - 1)
		var x0: int = maxi(int(floor((centre.x - radius - origin.x) / DRIFT_SPACING_M)), 0)
		var x1: int = mini(int(floor((centre.x + radius - origin.x) / DRIFT_SPACING_M)), per_row - 1)

		for cz in range(z0, z1 + 1):
			for cx in range(x0, x1 + 1):
				var number: int = cz * per_row + cx
				var key: int = (species_id << 16) | number

				if used.has(key):
					continue

				rng.seed = _mix(data.flora_seed, chunk.x * 65536 + chunk.y, species_id, DRIFT_SALT + number)
				var x: float = origin.x + (float(cx) + rng.randf_range(0.1, 0.9)) * DRIFT_SPACING_M
				var z: float = origin.y + (float(cz) + rng.randf_range(0.1, 0.9)) * DRIFT_SPACING_M
				var keep: float = rng.randf()
				var size: float = rng.randf()
				var yaw: float = rng.randf() * TAU
				var tall: float = rng.randf()
				var d: float = Vector2(x, z).distance_to(centre) / radius

				if d >= 1.0 or x >= origin.x + chunk_m or z >= origin.y + chunk_m:
					continue

				used[key] = true

				if keep >= float(drift["fill"]) * (1.0 - smoothstep(0.5, 1.0, d)):   # full in the middle, thinning out to the rim
					continue

				var k: int = data.nearest(x, z)

				if mask[data.biome[k]] == 0:
					continue

				var y: float = _ground_ok(item, data, k, x, z)

				if is_nan(y):
					continue

				var height: float = lerpf(item["height_min"], item["height_max"], size) * lerpf(drift["height_min"], drift["height_max"], tall)
				out.append([TIER_PLANT, species_id, number, x, y, z, height, yaw, 0.0])

	return out


static func _mix(a: int, b: int, c: int, d: int) -> int:
	var h: int = 0x1234567
	for v in [a, b, c, d]:
		h = (h ^ v) * -7046029254386353131
		h = h ^ ((h >> 31) & 0x1ffffffff)
		h = h * -4658895280553007687
		h = h ^ ((h >> 29) & 0x7ffffffff)
	return h & 0x7fffffffffffffff


# ---------------------------------------------------------------- transfer

# Packs a chunk's items (after removals) for sending: per item the id, the
# position inside the chunk to 4 mm, the ground height, the plant's height
# in cm and its yaw; Zstandard-compressed.
static func encode(items: Dictionary, origin: Vector2) -> PackedByteArray:
	var buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	var ids: PackedInt32Array = items["ids"]
	buffer.put_u32(ids.size())

	for n in range(ids.size()):
		var p: Vector3 = items["positions"][n]
		buffer.put_u32(ids[n])
		buffer.put_u16(clampi(int(round((p.x - origin.x) * 256.0)), 0, 65535))
		buffer.put_u16(clampi(int(round((p.z - origin.y) * 256.0)), 0, 65535))
		buffer.put_float(p.y)
		buffer.put_u16(clampi(int(round(float(items["heights"][n]) * 100.0)), 0, 65535))
		buffer.put_u8(int(fposmod(float(items["yaws"][n]), TAU) / TAU * 256.0) & 255)

	var raw: PackedByteArray = buffer.data_array
	var packed: PackedByteArray = PackedByteArray()
	packed.resize(4)
	packed.encode_u32(0, raw.size())
	packed.append_array(raw.compress(FileAccess.COMPRESSION_ZSTD))
	return packed


static func decode(bytes: PackedByteArray, origin: Vector2) -> Dictionary:
	var result: Dictionary = {
		"ids": PackedInt32Array(), "positions": PackedVector3Array(),
		"heights": PackedFloat32Array(), "yaws": PackedFloat32Array(),
	}

	if bytes.size() < 4:
		return result

	var buffer: StreamPeerBuffer = StreamPeerBuffer.new()
	buffer.data_array = bytes.slice(4).decompress(bytes.decode_u32(0), FileAccess.COMPRESSION_ZSTD)
	var count: int = buffer.get_u32()

	for n in range(count):
		result["ids"].append(buffer.get_u32())
		var x: float = origin.x + float(buffer.get_u16()) / 256.0
		var z: float = origin.y + float(buffer.get_u16()) / 256.0
		result["positions"].append(Vector3(x, buffer.get_float(), z))
		result["heights"].append(float(buffer.get_u16()) / 100.0)
		result["yaws"].append(float(buffer.get_u8()) / 256.0 * TAU)

	return result


# Drops removed items. `removed` holds item ids as keys.
static func without(items: Dictionary, removed: Dictionary) -> Dictionary:
	if removed.is_empty():
		return items

	var result: Dictionary = {
		"ids": PackedInt32Array(), "positions": PackedVector3Array(),
		"heights": PackedFloat32Array(), "yaws": PackedFloat32Array(),
	}

	for n in range(items["ids"].size()):
		if removed.has(items["ids"][n]):
			continue

		for key in result:
			result[key].append(items[key][n])

	return result
