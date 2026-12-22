extends SceneTree

# floor_below on dug-over ground (Lane A, PR #2758 run: a town crew levelling a mining landing took a median 41 ms a step, max 277 ms).
# The landing held hundreds of saved edits, and each crew edit there asks floor_below for every loose stone and talus chunk round it. Each
# call read every edit of its 24 m column at each of 480 steps down. It now reads only the edits whose sphere reaches its column.
# Checks: the same heights as the old walk at every probe, and a call under FLOOR_BELOW_BUDGET_MS among EDITS edits.
# Prints floor_below_cost: lines with both times. Timing lane (wall clock).
#   godot --headless --path . --script res://src/worldgen/tools/test_floor_below_cost.gd

const GeneratorScript := preload("res://src/worldgen/runtime/terrain_generator.gd")
const WorldSettingsScript := preload("res://src/worldgen/settings/world_settings.gd")
const TileHeightScript := preload("res://src/worldgen/tile/tile_height.gd")
const TableSetScript := preload("res://src/worldgen/tables/table_set.gd")

const WORLD := "res://worlds/base_world"
const OPEN := Vector2(58190.0, 71400.0)   # open ground by the town (test_cave_ground)
const EDITS := 400                        # a dug-over landing: 35 patches of crew digs and fills, and the miners' work
const PROBES := 100
const FLOOR_BELOW_BUDGET_MS := 1.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


# The walk as it was before (every edit at every step): the reference heights and the old time.
func old_floor_below(gen, from: Vector3, edits: Array) -> float:
	var ground: float = gen.surface_height(from.x, from.z)
	var cave: float = gen.cave_floor_at(from)

	if not is_nan(cave) and cave < ground:
		ground = cave

	var y: float = from.y + 0.05

	for step in range(480):
		var p: Vector3 = Vector3(from.x, y, from.z)
		var solid: bool = p.y < ground

		for op in edits:
			if p.distance_to(op[1]) <= float(op[2]):
				solid = int(op[0]) == 1

		if solid:
			return y + 0.05

		y -= 0.05

	return NAN


func _init() -> void:
	var errors: Array = []
	var settings = WorldSettingsScript.load_from_file(WORLD + "/world.json", errors)
	var rules: Dictionary = TileHeightScript.load_rules(WORLD + "/plan/tile_rules.json", errors)
	var tables = TableSetScript.new()
	errors.append_array(tables.load_directory())
	var gen = GeneratorScript.new()
	gen.setup(settings, rules, tables, WORLD + "/tiles")
	gen.get_tile(gen.tile_of(OPEN.x, OPEN.y))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2758
	var edits: Array = []

	for n in range(EDITS):   # crew strokes over a 24 m patch: 2.5 m spheres cutting and filling round the ground, oldest first
		var x: float = OPEN.x + rng.randf_range(-12.0, 12.0)
		var z: float = OPEN.y + rng.randf_range(-12.0, 12.0)
		var g: float = gen.surface_height(x, z)
		var dig: bool = rng.randf() < 0.6
		edits.append([0 if dig else 1, Vector3(x, g + (1.5 if dig else -1.5) + rng.randf_range(-1.0, 1.0), z), 2.5])

	var probes: Array = []

	for n in range(PROBES):   # stones and talus chunks let go a little over the ground, inside the patch and at its edge
		var x: float = OPEN.x + rng.randf_range(-14.0, 14.0)
		var z: float = OPEN.y + rng.randf_range(-14.0, 14.0)
		probes.append(Vector3(x, gen.surface_height(x, z) + rng.randf_range(0.5, 4.0), z))

	var old_heights: Array = []
	var start: int = Time.get_ticks_usec()

	for p in probes:
		old_heights.append(old_floor_below(gen, p, edits))

	var old_ms: float = float(Time.get_ticks_usec() - start) / 1000.0 / float(PROBES)
	var new_heights: Array = []
	start = Time.get_ticks_usec()

	for p in probes:
		new_heights.append(gen.floor_below(p, edits))

	var new_ms: float = float(Time.get_ticks_usec() - start) / 1000.0 / float(PROBES)
	var differ: int = 0

	for n in range(PROBES):
		var a: float = float(old_heights[n])
		var b: float = float(new_heights[n])

		if not (is_nan(a) and is_nan(b)) and a != b:
			differ += 1

	print("floor_below_cost: %.3f ms a call before, %.3f ms now, among %d edits (%d probes)" % [old_ms, new_ms, EDITS, PROBES])
	check(errors.is_empty(), "the world loads (%s)" % str(errors))
	check(differ == 0, "every probe rests at the same height as the old walk (%d differ)" % differ)
	check(new_ms < FLOOR_BELOW_BUDGET_MS, "a floor_below among %d edits costs under %.1f ms (%.3f)" % [EDITS, FLOOR_BELOW_BUDGET_MS, new_ms])
	print("Test done: %d fail" % failures)
	quit(1 if failures > 0 else 0)
