extends SceneTree

# Where alligators can have a home near the starter camp (read-only; Dave 29 Nov 2026, R-ANIMAL-ALLIGATOR, docs/design/ALLIGATOR_SWIMMING.md
# River mouths): the real server_animals.gd river_mouth rule and biome row on the baked tiles, every --step m within --reach m of the camp.
# River water is a sample within RIVER_M of baked fresh water (tile fresh_m); the live water sim is not run. Prints the nearest home with and
# without the town keep-out, how many sample spots qualify, and their biomes.
#   godot --headless --path . --script res://src/worldgen/tools/alligator_mouth_scan.gd -- [--reach=8000] [--step=16]

const GeneratorScript := preload("res://src/worldgen/runtime/terrain_generator.gd")
const WorldSettingsScript := preload("res://src/worldgen/settings/world_settings.gd")
const TileHeightScript := preload("res://src/worldgen/tile/tile_height.gd")
const TableSetScript := preload("res://src/worldgen/tables/table_set.gd")
const AnimalsScript := preload("res://src/stream/server_animals.gd")

const CAMP := Vector2(58159.0, 71364.0)   # the starter camp's fire (data/npcs/camp.json)
const RIVER_M := 3.0


func _init() -> void:
	var world: String = "res://worlds/base_world"
	var reach: float = 8000.0
	var step: float = 16.0

	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--reach="):
			reach = float(argument.trim_prefix("--reach="))
		elif argument.begins_with("--step="):
			step = float(argument.trim_prefix("--step="))

	var errors: Array = []
	var settings = WorldSettingsScript.load_from_file(world + "/world.json", errors)
	var rules: Dictionary = TileHeightScript.load_rules(world + "/plan/tile_rules.json", errors)
	var tables = TableSetScript.new()
	errors.append_array(tables.load_directory())

	if settings == null or not errors.is_empty():
		push_error("\n".join(errors))
		quit(1)
		return

	var generator = GeneratorScript.new()
	generator.setup(settings, rules, tables, world + "/tiles")
	var biome_names: Dictionary = {}

	for biome_entry in tables.get_entries("biomes"):
		biome_names[int(biome_entry["id"])] = str(biome_entry["name"])

	var a = AnimalsScript.new()
	a.ground_height = func(x, z): return generator.surface_height(x, z)
	a.biome_at = func(x, z):
		var tile_data = generator.get_tile(generator.tile_of(x, z))
		return "" if tile_data.placeholder else str(biome_names.get(int(tile_data.biome[tile_data.nearest(x, z)]), ""))
	a.fresh_water_m = func(x, z): return generator.get_tile(generator.tile_of(x, z)).fresh_water_m(x, z)
	a.water_level = func(x, z):
		var d: float = float(a.fresh_water_m.call(x, z))
		return float(generator.surface_height(x, z)) if (not is_nan(d) and d <= RIVER_M) or str(a.biome_at.call(x, z)) == "ocean" else NAN
	a.setup()
	var def: Dictionary = a.species_def("alligator")
	var keep: float = float(def["water"].get("town_keep_m", 0.0))
	var town: Vector2 = Vector2.ZERO
	var rows: Array = (JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/markers.json")) as Dictionary).get("markers", [])
	var counted: int = 0

	for row in rows:
		if not row.has("npc"):
			town += Vector2(float(row.get("x", 0.0)), float(row.get("z", 0.0)))
			counted += 1

	town /= float(maxi(counted, 1))
	var nearest_any: float = INF
	var nearest_kept: float = INF
	var at_any: Vector2 = Vector2.INF
	var at_kept: Vector2 = Vector2.INF
	var homes: int = 0
	var by_biome: Dictionary = {}
	var n: int = int(reach / step)

	for j in range(-n, n + 1):
		for i in range(-n, n + 1):
			var p: Vector2 = CAMP + Vector2(float(i), float(j)) * step
			var d_camp: float = p.distance_to(CAMP)

			if d_camp > reach:
				continue

			var fresh: float = float(a.fresh_water_m.call(p.x, p.y))

			if is_nan(fresh) or fresh > RIVER_M:
				continue   # dry land or the open sea: never a home (cheap first)

			a.town = Vector2(INF, INF)

			if a.biome_weight(def, p.x, p.y) <= 0.0 or not a.river_mouth(def, p.x, p.y):
				continue

			if d_camp < nearest_any:
				nearest_any = d_camp
				at_any = p

			if p.distance_to(town) >= keep:
				homes += 1
				var b: String = str(a.biome_at.call(p.x, p.y))
				by_biome[b] = int(by_biome.get(b, 0)) + 1

				if d_camp < nearest_kept:
					nearest_kept = d_camp
					at_kept = p

	print("alligator homes: town point %s, keep-out %.0f m, scanned %.0f m round the camp fire %s every %.0f m" % [str(town), keep, reach, str(CAMP), step])
	print("alligator homes: nearest river-mouth spot without the keep-out %.0f m from the camp at %s" % [nearest_any, str(at_any)])
	print("alligator homes: nearest home with the keep-out %.0f m from the camp at %s" % [nearest_kept, str(at_kept)])
	print("alligator homes: %d sample spots qualify, by biome %s" % [homes, JSON.stringify(by_biome)])
	quit(0)
