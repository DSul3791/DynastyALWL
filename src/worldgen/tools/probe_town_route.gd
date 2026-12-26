extends SceneTree

const TownRouteScript := preload("res://src/stream/town_route.gd")

# Probe (town thread, 25 Dec 2026; live 15950 Mountain Rd ends 543 m short of the mountains): on the real base world ground and baked water,
# draws the water round a road's end and runs ServerTown._route from it to the mountains and to the rock field, with the shipped detour
# budget and with larger ones, so the fix is picked from what the ground shows. Prints only; changes nothing.
#   godot --headless --path . --script res://src/worldgen/tools/probe_town_route.gd -- --end=57720,71790.8 --mountain=57345.5,72184.3 --rock=57317.4,72297.7 --town=58165.7,71364.0

const GeneratorScript := preload("res://src/worldgen/runtime/terrain_generator.gd")
const WorldSettingsScript := preload("res://src/worldgen/settings/world_settings.gd")
const TileHeightScript := preload("res://src/worldgen/tile/tile_height.gd")
const TableSetScript := preload("res://src/worldgen/tables/table_set.gd")
const CellReadsScript := preload("res://src/stream/cell_reads.gd")
const TownScript := preload("res://src/stream/server_town.gd")
const WaterHub2Script := preload("res://src/water2/water_hub2.gd")   # the server's live water (rivers and lakes start full from the settled files)

const WORLD := "res://worlds/base_world"
const CELL_M := 50.0   # the water map's cell


func _arg(name: String, fallback: Vector2) -> Vector2:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			var parts: PackedStringArray = a.get_slice("=", 1).split(",")
			return Vector2(float(parts[0]), float(parts[1]))

	return fallback


func _init() -> void:
	var end: Vector2 = _arg("end", Vector2(57720.0, 71790.8))
	var mountain: Vector2 = _arg("mountain", Vector2(57345.5, 72184.3))
	var rock: Vector2 = _arg("rock", Vector2(57317.4, 72297.7))
	var town_at: Vector2 = _arg("town", Vector2(58165.7, 71364.0))
	var errors: Array = []
	var settings = WorldSettingsScript.load_from_file(WORLD + "/world.json", errors)
	var rules: Dictionary = TileHeightScript.load_rules(WORLD + "/plan/tile_rules.json", errors)
	var tables = TableSetScript.new()
	errors.append_array(tables.load_directory())

	if not errors.is_empty():
		print("probe: the world does not load: ", errors)
		quit(1)
		return

	var generator = GeneratorScript.new()
	generator.setup(settings, rules, tables, WORLD + "/tiles")
	var town = TownScript.new()
	var dir: String = "user://probe_town_route_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	town.setup(dir)
	town.ground_height = func(x, z): return generator.surface_height(x, z)
	# The live water as the server starts it (terrain_server _start_water): without it only the sea is seen (cell_reads water_at reads
	# inland water from the live sim only), so the first probe at 5adf96cb/f0cfd6d7 saw no river or lake.
	var hub = WaterHub2Script.new()
	hub.setup(Vector2i(3, 4), WORLD + "/water", 10.0, generator, false)
	var waited: int = 0

	while waited < 180000:
		var d = hub.data_of(generator.tile_of(end.x, end.y))

		if d != null and not d.sim_snapshot().is_empty():
			break

		OS.delay_msec(500)
		waited += 500

	print("probe: live water ready after %d ms" % waited)
	town.water_depth = func(pos: Vector3) -> float:
		var tile: Vector2i = generator.tile_of(pos.x, pos.z)
		var water: Array = CellReadsScript.water_at(generator, generator.get_tile(tile), hub.data_of(tile), true, pos)
		return 0.0 if is_nan(water[0]) else maxf(float(water[0]) - float(water[1]), 0.0)

	print("probe: end %s, mountain %s (%.0f m), rock %s (%.0f m), town %s" % [str(end), str(mountain), end.distance_to(mountain), str(rock), end.distance_to(rock), str(town_at)])
	print("probe: ground at the end %.1f m, mountain %.1f m, rock %.1f m; wet at the end %s; water gap at the end %.1f m" % [float(town.ground_height.call(end.x, end.y)),
			float(town.ground_height.call(mountain.x, mountain.y)), float(town.ground_height.call(rock.x, rock.y)), str(town._wet(end)), town._water_gap(end, 15.0)])
	_map(town, [town_at, end, mountain, rock])

	for goal in [["mountain", mountain], ["rock", rock]]:
		for budget in [[2.0, 2000], [3.0, 8000], [4.0, 12000], [4.0, 30000]]:
			town.cfg["roads"]["detour_x"] = budget[0]
			town.cfg["roads"]["detour_cells"] = budget[1]
			var t0: int = Time.get_ticks_msec()
			var pts: Array = town._route(end, goal[1], false, true)
			print("probe: route end -> %s, detour_x %.0f, cells %d: %d points, last %s, %.0f m short, %d crossings %s, cells left %d, %d ms" % [goal[0], budget[0], budget[1], pts.size(),
					str((pts.back() as Vector2).round()), (pts.back() as Vector2).distance_to(goal[1]), town._route_cross.size(), str(town._route_cross.map(func(c): return [(c["a"] as Vector2).round(), snappedf(float(c["span"]), 0.1)])), town._detour_left, Time.get_ticks_msec() - t0])

	# The shipped far route (Mountain Rd) with the water read as still, then as running (Dave 26 Dec 2026: a river too wide to bridge is
	# followed upstream to a bridge; TownRoute._upriver). The ms is the one-time plan cost (review of #3102).
	town.cfg["roads"]["detour_x"] = 2.0
	town.cfg["roads"]["detour_cells"] = 2000

	var shipped_cells: int = int(town.cfg["roads"].get("far_detour_cells", 12000))

	for run in [[false, shipped_cells], [true, shipped_cells], [true, 2000]]:
		var running: bool = run[0]
		var fi: FlowItems = FlowItems.new()
		fi.water_flow_at = func(pos: Vector3) -> float: return 1.0 if float(town.water_depth.call(pos)) > 0.05 else -1.0
		town.items = fi if running else null
		town.cfg["roads"]["far_detour_cells"] = run[1]
		var t1: int = Time.get_ticks_msec()
		var far_pts: Array = town._route(end, mountain, false, true, true)
		print("probe: far route end -> mountain, water %s, far cells %d: %d points, last %s, %.0f m short, %d crossings %s, %d ms (water reads %d, %.0f ms of them)" % ["running" if running else "still", run[1], far_pts.size(),
				str((far_pts.back() as Vector2).round()), (far_pts.back() as Vector2).distance_to(mountain), town._route_cross.size(), str(town._route_cross.map(func(c): return [(c["a"] as Vector2).round(), snappedf(float(c["span"]), 0.1)])), Time.get_ticks_msec() - t1,
				TownRouteScript.reads, TownRouteScript.read_us / 1000.0])

	town.cfg["roads"]["far_detour_cells"] = shipped_cells

	# The live path (review of #3102): a capped plan stops at roads.plan_ms; Pax then surveys the ground (roads.survey_ms a call) and plans from
	# the survey. Prints the capped try, the survey's calls and total time, and the plan from the survey.
	town.items = null
	var t2: int = Time.get_ticks_msec()
	var capped: Array = town._route(end, mountain, false, true, true, {}, true)
	print("probe: capped plan: %d points, timed out %s, %d ms" % [capped.size(), str(TownRouteScript.timed_out), Time.get_ticks_msec() - t2])
	var calls: int = 0
	var worst: int = 0
	var t3: int = Time.get_ticks_msec()

	while TownRouteScript.ready("probe", end, mountain).is_empty() and calls < 100000:
		var t4: int = Time.get_ticks_msec()
		TownRouteScript.survey(town, "probe", end, mountain, true)
		worst = maxi(worst, Time.get_ticks_msec() - t4)
		calls += 1

	var grid: Dictionary = TownRouteScript.ready("probe", end, mountain)
	print("probe: survey %d x %d cells of %.1f m: %d calls, worst call %d ms, %d ms in all" % [int(grid.get("nx", 0)), int(grid.get("nz", 0)), float(grid.get("cell", 0.0)), calls, worst, Time.get_ticks_msec() - t3])
	var t5: int = Time.get_ticks_msec()
	var surveyed: Array = TownRouteScript.plan(town, end, mountain, false, true, "probe")   # the live path: the plan, each piece checked, again with missed water
	print("probe: plan from the survey: %d points, last %s, %.0f m short, %d crossings %s, %d ms (raw water reads %d, survey cell looks %d, parts µs %s)" % [surveyed.size(), str((surveyed.back() as Vector2).round()),
			(surveyed.back() as Vector2).distance_to(mountain), town._route_cross.size(), str(town._route_cross.map(func(c): return [(c["a"] as Vector2).round(), snappedf(float(c["span"]), 0.1)])), Time.get_ticks_msec() - t5, TownRouteScript.reads, TownRouteScript.cell_looks, str(TownRouteScript.parts_us)])

	town.items = null

	# A fresh world's whole Mountain Rd from the centre's edge, shipped budget, for comparison.
	town.cfg["roads"]["detour_x"] = 2.0
	town.cfg["roads"]["detour_cells"] = 2000
	var begin: Vector2 = town_at + (mountain - town_at).normalized() * 20.0
	var whole: Array = town._route(begin, mountain, false, true)
	print("probe: whole Mountain Rd from the centre: %d points, last %s, %.0f m short, %d crossings" % [whole.size(), str((whole.back() as Vector2).round()), (whole.back() as Vector2).distance_to(mountain), town._route_cross.size()])
	print("probe: whole points ", whole.map(func(p): return (p as Vector2).round()))
	hub.stop()
	quit(0)


# The water round the points as a map, one character a CELL_M cell, north (low z) at the top: ~ water, . dry, T town, E road end, M mountain, B boulders.
func _map(town, marks: Array) -> void:
	var lo: Vector2 = marks[0]
	var hi: Vector2 = marks[0]

	for m in marks:
		lo = Vector2(minf(lo.x, m.x), minf(lo.y, m.y))
		hi = Vector2(maxf(hi.x, m.x), maxf(hi.y, m.y))

	lo -= Vector2(300.0, 300.0)
	hi += Vector2(300.0, 300.0)
	var letters: Array = ["T", "E", "M", "B"]
	print("probe: water map from %s to %s, %d m a cell" % [str(lo.round()), str(hi.round()), int(CELL_M)])
	var z: float = lo.y

	while z <= hi.y:
		var line: String = ""
		var x: float = lo.x

		while x <= hi.x:
			var ch: String = "~" if town._wet(Vector2(x, z)) else "."

			for i in marks.size():
				if absf((marks[i] as Vector2).x - x) < CELL_M * 0.5 and absf((marks[i] as Vector2).y - z) < CELL_M * 0.5:
					ch = letters[i]

			line += ch
			x += CELL_M

		print("probe: ", line)
		z += CELL_M


class FlowItems:   # the water's running speed for the probe: every wet point runs at 1 m/s
	var water_flow_at: Callable
