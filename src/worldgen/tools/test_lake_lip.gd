extends SceneTree

# Lakes settle to their lip (Dave 18 Dec 2026; tile_terrain_data.gd _settle_lakes_to_lip): a lake standing over the lowest dry ground beside it is
# lowered to just over that lip; a lake whose dry shore is only a little under its level (too thin to draw) is left alone; a river leaving a lake
# is no lip. A synthetic 15 x 5 tile.
#   godot --headless --path . --script res://src/worldgen/tools/test_lake_lip.gd

const TileTerrainData := preload("res://src/worldgen/runtime/tile_terrain_data.gd")

var failures: int = 0


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var data = TileTerrainData.new()
	var w: int = 15
	data.samples = w
	data.heights = PackedFloat32Array()
	data.heights.resize(w * w)
	data.heights.fill(10.0)
	data.water_class = PackedByteArray()
	data.water_class.resize(w * w)
	data.sim_levels = PackedFloat32Array()
	data.sim_levels.resize(w * w)
	data.sim_levels.fill(NAN)

	var wet: Callable = func(i: int, j: int, kind: int, ground: float, level: float) -> void:
		data.water_class[j * w + i] = kind
		data.heights[j * w + i] = ground
		data.sim_levels[j * w + i] = level

	# A: a lake at 10.0 with a dry lip at 9.5 beside it (it spills).
	wet.call(1, 1, 2, 8.0, 10.0)
	wet.call(2, 1, 2, 8.0, 10.0)
	data.heights[1 * w + 3] = 9.5
	# B: a lake at 10.0 whose shore is dry at 9.9 (water there too thin to draw).
	wet.call(6, 1, 2, 8.0, 10.0)
	wet.call(7, 1, 2, 8.0, 10.0)
	data.heights[1 * w + 8] = 9.9
	# C: a lake at 10.0 that leaves by a river at 9.0.
	wet.call(11, 1, 2, 8.0, 10.0)
	wet.call(12, 1, 2, 8.0, 10.0)
	wet.call(13, 1, 3, 8.9, 9.0)

	data._settle_lakes_to_lip()

	var a: float = data.sim_levels[1 * w + 1]
	_check(is_equal_approx(a, 9.5 + TileTerrainData.LAKE_LIP_TO_M) and is_equal_approx(data.sim_levels[1 * w + 2], a), "a lake over its lip is lowered to just over it (%.2f)" % a)
	_check(data.sim_levels[1 * w + 6] == 10.0 and data.sim_levels[1 * w + 7] == 10.0, "a lake with a thin dry shore is left alone")
	_check(data.sim_levels[1 * w + 11] == 10.0 and data.sim_levels[1 * w + 13] == 9.0, "a river leaving a lake is no lip")
	print("test_lake_lip: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
