extends SceneTree

# Hillside spots for the mine shaft look rig (coordinator, 4 Dec 2026: nothing near the spawn is steeper than 10 degrees, so an adit into a hill
# could not be judged). Scans the real generated ground around a spot and prints the nearest dry hillsides between --min and --max degrees,
# steady over 8 m uphill, as look rig arguments: stand at the foot facing up it.
#   godot --headless --path . --script res://tools/mine_slope_spot.gd -- [--x=53316 --z=68476 --r=600 --min=12 --max=28]
#   then: tools/look_rig.sh --mine done --at X,Z --yaw Y --nograss

const GeneratorScript := preload("res://src/worldgen/runtime/terrain_generator.gd")
const WorldSettingsScript := preload("res://src/worldgen/settings/world_settings.gd")
const TileHeightScript := preload("res://src/worldgen/tile/tile_height.gd")
const TableSetScript := preload("res://src/worldgen/tables/table_set.gd")

const STEP_M := 6.0
const DRY_ABOVE_M := 2.0   # well above the sea (y 0)


func _init() -> void:
	var world: String = "res://worlds/base_world"
	var cx: float = 53316.0
	var cz: float = 68476.0
	var radius: float = 600.0
	var lo_deg: float = 12.0
	var hi_deg: float = 28.0

	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--x="):
			cx = float(argument.trim_prefix("--x="))
		elif argument.begins_with("--z="):
			cz = float(argument.trim_prefix("--z="))
		elif argument.begins_with("--r="):
			radius = float(argument.trim_prefix("--r="))
		elif argument.begins_with("--min="):
			lo_deg = float(argument.trim_prefix("--min="))
		elif argument.begins_with("--max="):
			hi_deg = float(argument.trim_prefix("--max="))

	var errors: Array = []
	var settings = WorldSettingsScript.load_from_file(world + "/world.json", errors)
	if settings == null:
		print("mine_slope_spot: cannot read %s/world.json: %s" % [world, str(errors)])
		quit(1)
		return

	var rules: Dictionary = TileHeightScript.load_rules(world + "/plan/tile_rules.json", errors)
	var tables = TableSetScript.new()
	errors.append_array(tables.load_directory())
	var generator = GeneratorScript.new()
	generator.setup(settings, rules, tables, world + "/tiles")
	var found: Array = []
	var n: int = int(radius / STEP_M)

	for j in range(-n, n + 1):
		for i in range(-n, n + 1):
			var x: float = cx + float(i) * STEP_M
			var z: float = cz + float(j) * STEP_M

			if Vector2(x - cx, z - cz).length() > radius:
				continue

			var spot: Array = _hillside(generator, x, z, lo_deg, hi_deg)

			if not spot.is_empty():
				found.append([Vector2(x - cx, z - cz).length()] + spot)

	found.sort_custom(func(a, b): return a[0] < b[0])
	print("hillsides %.0f to %.0f degrees within %.0f m of %.0f,%.0f: %d (nearest first)" % [lo_deg, hi_deg, radius, cx, cz, found.size()])

	for k in range(mini(8, found.size())):
		var f: Array = found[k]
		print("  --at %.0f,%.0f --yaw %d   (%.0f m away, ground %.1f, %.0f degrees up the hill)" % [f[1], f[2], int(f[3]), f[0], f[4], f[5]])

	if errors.size() > 0:
		print("errors: ", errors)

	quit(0 if found.size() > 0 else 1)


# [foot x, foot z, rig yaw facing uphill, foot ground y, slope degrees], or [] when the spot is no steady dry hillside.
func _hillside(generator, x: float, z: float, lo_deg: float, hi_deg: float) -> Array:
	var h: float = _h(generator, x, z)

	if is_nan(h) or h < DRY_ABOVE_M:
		return []

	var g: Vector2 = Vector2(_h(generator, x + 2.0, z) - _h(generator, x - 2.0, z), _h(generator, x, z + 2.0) - _h(generator, x, z - 2.0)) / 4.0

	if not g.is_finite() or g.length() < 0.01:
		return []

	var up: Vector2 = g.normalized()   # uphill

	for d in [4.0, 8.0]:   # steady over 8 m: each 4 m step up the hill is within the range too
		var a: float = _h(generator, x + up.x * (d - 4.0), z + up.y * (d - 4.0))
		var b: float = _h(generator, x + up.x * d, z + up.y * d)
		var deg: float = rad_to_deg(atan2(b - a, 4.0))

		if is_nan(deg) or deg < lo_deg or deg > hi_deg:
			return []

	var slope: float = rad_to_deg(atan(g.length()))
	var foot: Vector2 = Vector2(x, z) - up * 2.0   # the player 2 m down the slope, so the section's mouth (1 m ahead) is at the hill's foot
	var yaw: float = fposmod(rad_to_deg(atan2(-up.x, -up.y)), 360.0)   # look rig: 0 faces north (-Z), 90 west
	return [foot.x, foot.y, roundf(yaw), _h(generator, foot.x, foot.y), slope]


func _h(generator, x: float, z: float) -> float:
	var v: Variant = generator.surface_height(x, z)
	return NAN if v == null else float(v)
