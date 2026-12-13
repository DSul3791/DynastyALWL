extends SceneTree

# Softwood on the hills (Dave 12 Dec 2026, R-FLORA-SOFTWOOD-HILLS): hardwoods on fertile flat land with some softwood mixed in; softwood
# forest on slopes, ridges and hill tops at about the flat land's tree count. Counts the trees of a 7 x 7 chunk window by the ground they
# stand on and samples that ground every 8 m for its area (forest biomes only).
#   godot --headless --path . --script res://src/worldgen/tools/test_softwood_hills.gd

const GeneratorScript := preload("res://src/worldgen/runtime/terrain_generator.gd")
const WorldSettingsScript := preload("res://src/worldgen/settings/world_settings.gd")
const TileHeightScript := preload("res://src/worldgen/tile/tile_height.gd")
const TableSetScript := preload("res://src/worldgen/tables/table_set.gd")
const PlacerScript := preload("res://src/worldgen/runtime/flora_placer.gd")

const CENTRE := Vector2(53296.0, 68080.0)   # the sample area of test_flora_density (the old spawn on the starter tile)
const HALF := 3                             # chunks each side of the centre chunk
const STEP_M := 8.0                         # area sample spacing
const FOREST := ["temperate_forest", "mixed_forest", "boreal_forest"]
const MIN_HA := 2.0                         # less ground than this of a kind in the window: its check is reported, not judged

var failures: int = 0


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


# "flat" (fertile low ground), "hill" (a steep slope or a ridge top) or "" (between).
func _ground(placer, data, x: float, z: float) -> String:
	var slope: float = placer._slope_at(data, x, z)
	var ridge: float = placer._ridge_factor(data, x, z, data.height_at(x, z))

	if slope >= 0.36 or ridge >= 0.8:
		return "hill"

	if slope <= 0.08 and ridge <= 0.2 and placer._mountain_near(data, x, z, data.height_at(x, z)) <= 0.2:
		return "flat"

	return ""


func _init() -> void:
	var world: String = "res://worlds/base_world"
	var errors: Array = []
	var settings = WorldSettingsScript.load_from_file(world + "/world.json", errors)
	var rules: Dictionary = TileHeightScript.load_rules(world + "/plan/tile_rules.json", errors)
	var tables = TableSetScript.new()
	errors.append_array(tables.load_directory())
	_check(settings != null and errors.is_empty(), "world, rules and tables load")

	if settings == null or not errors.is_empty():
		quit(1)
		return

	var generator = GeneratorScript.new()
	generator.setup(settings, rules, tables, world + "/tiles")
	var placer = PlacerScript.new()
	placer.setup(generator, tables, rules)
	var forest_ids: Dictionary = {}

	for entry in tables.get_entries("biomes"):
		if str(entry["name"]) in FOREST:
			forest_ids[int(entry["id"])] = true

	var centre: Vector2i = placer.chunk_of(CENTRE.x, CENTRE.y)
	var area: Dictionary = {"flat": 0.0, "hill": 0.0}       # hectares
	var soft: Dictionary = {"flat": 0, "hill": 0}
	var hard: Dictionary = {"flat": 0, "hill": 0}
	var tall_soft: int = 0                                   # hill softwoods 8 m or taller (full grown forest, not bush)
	var same: bool = true

	for dz in range(-HALF, HALF + 1):
		for dx in range(-HALF, HALF + 1):
			var chunk: Vector2i = Vector2i(centre.x + dx, centre.y + dz)
			var origin: Vector2 = placer.chunk_origin(chunk)
			var data = generator.get_tile(generator.tile_of(origin.x + 1.0, origin.y + 1.0))

			if data.placeholder:
				continue

			var made: Dictionary = placer.chunk_items(chunk, true)

			if dx == 0 and dz == 0:
				var again: Dictionary = placer.chunk_items(chunk, true)
				same = again["ids"] == made["ids"] and again["positions"] == made["positions"] and again["heights"] == made["heights"]

			for n in range(made["ids"].size()):
				var sp: Dictionary = placer.species_of(made["ids"][n])

				if int(sp["kind"]) != PlacerScript.KIND_TREE or not (str(sp["shape"]) in ["conifer", "broadleaf"]):
					continue

				var at: Vector3 = made["positions"][n]

				if not forest_ids.has(int(data.biome[data.nearest(at.x, at.z)])):
					continue

				var kind: String = _ground(placer, data, at.x, at.z)

				if kind == "":
					continue

				if str(sp["shape"]) == "conifer":
					soft[kind] += 1

					if kind == "hill" and float(made["heights"][n]) >= 8.0:
						tall_soft += 1
				else:
					hard[kind] += 1

			var cells: int = int(placer.chunk_m / STEP_M)

			for cz in range(cells):
				for cx in range(cells):
					var x: float = origin.x + (float(cx) + 0.5) * STEP_M
					var z: float = origin.y + (float(cz) + 0.5) * STEP_M
					var k: int = data.nearest(x, z)

					if not forest_ids.has(int(data.biome[k])) or data.water_class[k] != 0:
						continue

					var kind: String = _ground(placer, data, x, z)

					if kind != "":
						area[kind] += STEP_M * STEP_M / 10000.0

	var flat_ha: float = float(soft["flat"] + hard["flat"]) / maxf(area["flat"], 0.001)
	var hill_ha: float = float(soft["hill"] + hard["hill"]) / maxf(area["hill"], 0.001)
	var flat_soft: float = float(soft["flat"]) / float(maxi(soft["flat"] + hard["flat"], 1))
	var hill_soft: float = float(soft["hill"]) / float(maxi(soft["hill"] + hard["hill"], 1))
	print("flat: %.1f ha, %d softwood, %d hardwood, %.0f trees/ha, %.0f%% softwood" % [area["flat"], soft["flat"], hard["flat"], flat_ha, 100.0 * flat_soft])
	print("hill: %.1f ha, %d softwood (%d 8 m or taller), %d hardwood, %.0f trees/ha, %.0f%% softwood" % [area["hill"], soft["hill"], tall_soft, hard["hill"], hill_ha, 100.0 * hill_soft])
	_check(same, "the same chunk places the same trees twice")

	if area["flat"] >= MIN_HA:
		_check(flat_soft <= 0.4, "fertile flat land is mostly hardwood (%.0f%% softwood)" % [100.0 * flat_soft])
		_check(soft["flat"] > 0, "some softwood mingles on the flat land (%d)" % soft["flat"])
	else:
		print("note: only %.1f ha of flat forest ground in the window, flat checks skipped" % area["flat"])

	if area["hill"] >= MIN_HA:
		_check(hill_soft >= 0.7, "slopes and ridges are mostly softwood (%.0f%% softwood)" % [100.0 * hill_soft])

		if area["flat"] >= MIN_HA:
			_check(hill_ha >= 0.5 * flat_ha, "slopes and ridges hold at least half the flat land's trees per hectare (%.0f vs %.0f)" % [hill_ha, flat_ha])

		_check(tall_soft * 4 >= soft["hill"], "at least a quarter of the hill softwoods are grown trees 8 m or taller (%d of %d)" % [tall_soft, soft["hill"]])
	else:
		print("note: only %.1f ha of hill forest ground in the window, hill checks skipped" % area["hill"])

	print("Test done: %d fail" % failures)
	quit(1 if failures > 0 else 0)
