extends SceneTree

# The baked ground height at one spot, for the look rig (tools/look_rig.sh --ground without --gy): the world moved and a fixed --gy put piles
# 41 m under the ground (Lane A, PR #2237, 4 Dec 2026). Prints one line "ground_height <metres>" (NAN where the tile is missing).
#   godot --headless --path . --script res://tools/ground_height_probe.gd -- --x=53301 --z=68426

const GeneratorScript := preload("res://src/worldgen/runtime/terrain_generator.gd")
const WorldSettingsScript := preload("res://src/worldgen/settings/world_settings.gd")
const TileHeightScript := preload("res://src/worldgen/tile/tile_height.gd")
const TableSetScript := preload("res://src/worldgen/tables/table_set.gd")


func _initialize() -> void:
	var world: String = "res://worlds/base_world"
	var x: float = 53301.0
	var z: float = 68426.0

	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--x="):
			x = float(argument.trim_prefix("--x="))
		elif argument.begins_with("--z="):
			z = float(argument.trim_prefix("--z="))

	var errors: Array = []
	var settings = WorldSettingsScript.load_from_file(world + "/world.json", errors)
	var rules: Dictionary = TileHeightScript.load_rules(world + "/plan/tile_rules.json", errors)
	var tables = TableSetScript.new()
	errors.append_array(tables.load_directory())
	var generator = GeneratorScript.new()
	generator.setup(settings, rules, tables, world + "/tiles")
	generator.get_tile(Vector2i(int(floor(x / generator.tile_size_m)), int(floor(z / generator.tile_size_m))))
	var height = generator.surface_height(x, z)
	print("ground_height %s" % ("nan" if height == null else "%.2f" % float(height)))
	quit(0)
