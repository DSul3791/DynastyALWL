extends SceneTree

# Placed things clear the grass around them (Mandy, Dave 2026-10-21): inside the radius nothing grows, outside everything does, and
# the outer edge thins out instead of ending in a line.
#   godot --headless --path . --script res://src/worldgen/tools/test_placed_clearing.gd

const GrassScript := preload("res://src/client/grass_view.gd")
const StructureLook := preload("res://src/shared/structure_look.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/look/placed_clearing.json"))
	check(cfg is Dictionary and float(cfg["radius_m"]) > 0.0, "data/look/placed_clearing.json has a radius")
	var radius: float = float(cfg["radius_m"])
	var edge: float = float(cfg["edge_m"])
	var grass = GrassScript.new()
	grass._tint = FastNoiseLite.new()
	grass.cleared = [Vector3(100.0, 5.0, 200.0)]
	grass.clear_m = radius
	grass.clear_edge_m = edge
	var inside: int = 0
	var outside: int = 0
	var edge_cleared: int = 0
	var edge_total: int = 0

	for i in range(2000):
		var angle: float = float(i) * 0.37
		var near: float = (radius - edge - 0.05) * float(i % 10) / 10.0
		var far: float = radius + 0.05 + float(i % 20)
		var mid: float = radius - edge * 0.5

		if grass._cleared_at(100.0 + cos(angle) * near, 200.0 + sin(angle) * near):
			inside += 1

		if not grass._cleared_at(100.0 + cos(angle) * far, 200.0 + sin(angle) * far):
			outside += 1

		edge_total += 1

		if grass._cleared_at(100.0 + cos(angle * 1.7) * mid, 200.0 + sin(angle * 1.7) * mid):
			edge_cleared += 1

	check(inside == 2000, "everything inside the radius minus the edge is cleared (%d of 2000)" % inside)
	check(outside == 2000, "nothing outside the radius is cleared (%d of 2000)" % outside)
	check(edge_cleared > 300 and edge_cleared < 1700, "the edge thins out, half cleared at its middle (%d of %d)" % [edge_cleared, edge_total])
	# WORST_TEN item 7: the grass kept in the edge band slopes down toward the clearing, full height CLEAR_SLOPE_OUT_M past the radius.
	var spots: Array = [Vector3(100.0, 5.0, 200.0)]
	check(is_equal_approx(grass._clear_height(spots, 100.0 + radius + GrassScript.CLEAR_SLOPE_OUT_M + 0.1, 200.0), 1.0), "past the slope the grass keeps its full height")
	check(grass._clear_height(spots, 100.0 + radius, 200.0) < 0.95, "at the radius the grass is still sloping up (no wall at the clearing's edge)")
	check(absf(grass._clear_height(spots, 100.0 + radius - edge, 200.0) - GrassScript.CLEAR_LOW_MIN) < 0.01, "at the inner edge the grass is CLEAR_LOW_MIN tall")
	var h_in: float = grass._clear_height(spots, 100.0 + radius - edge * 0.75, 200.0)
	var h_out: float = grass._clear_height(spots, 100.0 + radius - edge * 0.25, 200.0)
	check(h_in < h_out and h_out < 1.0, "the grass rises toward the radius (%.2f < %.2f < 1)" % [h_in, h_out])
	# A felled trunk: flat under it and 0.3 m out each side along its line, not beyond its ends or further out.
	grass.trunks = [[10.0, 10.0, 10.0, 18.0, 0.4, 0.2]]
	grass.trunk_margin_m = float(cfg.get("trunk_margin_m", 0.3))
	check(grass._flat_at(10.0, 14.0), "grass under the trunk is flat")
	check(grass._flat_at(10.6, 11.0), "grass 0.2 m beside the thick end is flat")
	check(grass._flat_at(10.0 - 0.45, 17.9), "grass at the margin of the thin end is flat")
	check(not grass._flat_at(11.2, 14.0), "grass 1.2 m out is not")
	check(not grass._flat_at(10.0, 19.5), "grass past the end is not")
	# Dave 2 Nov: grass came up through logs: loose logs must press it too (a felled tree is its loose logs at once, 16 Nov 2026).
	const Lying := preload("res://src/shared/lying_logs.gd")
	var loose: Array = Lying.loose_segment(Vector3(5, 0, 5), Vector3(0, 0, -1), 2.5, 0.22, 0.28)
	check(is_equal_approx(loose[1], 3.75) and is_equal_approx(loose[3], 6.25), "a loose log spans its length centred on its spot")
	grass.trunks = [loose]
	check(grass._flat_at(5.0, 5.0) and grass._flat_at(5.2, 6.0) and not grass._flat_at(5.0, 7.0), "grass under a loose log is flat, past its end is not")
	var stump: Array = Lying.round_segment(Vector3(20, 0, 20), 0.3)
	grass.trunks = [stump]
	check(grass._flat_at(20.0, 20.0) and grass._flat_at(20.4, 20.0) and not grass._flat_at(21.0, 20.0), "grass on and beside a stump is flat, a metre out is not")
	# Dave 3 Nov: far path patches lost their pressing (only the eight nearest logs reach the shader). Patches now leave the cells themselves.
	var patches: Array = []

	for k in range(40):
		patches.append(Vector3(100.0 + float(k) * 1.0, 0.0, 300.0))

	grass.set_bare(patches)
	check(grass._bare_at(100.0, 300.0) and grass._bare_at(139.3, 300.2) and grass._bare_at(120.5, 300.0), "every patch of a 40 patch path is bare, near and far")
	check(not grass._bare_at(120.0, 301.5) and not grass._bare_at(97.5, 300.0), "grass well beside the path and past its end stays")
	# Dave 19 Nov 2026: grass came back onto paths in patches. A ground point beside a path scattered its clump of cards onto it, so every card
	# is tested where it stands, in the cells a path or clearing reaches.
	var on_path: Dictionary = grass._cell_clears(Vector2i(20, 50), 0.5)
	check(not on_path.is_empty() and bool(on_path["bare"]), "a cell the path crosses is tested card by card")
	var at_piece: Dictionary = grass._cell_clears(Vector2i(16, 33), 0.5)
	check(not at_piece.is_empty() and (at_piece["spots"] as Array).size() == 1, "a cell a placed piece's clearing reaches is tested card by card, against that piece")
	check(grass._cell_clears(Vector2i(-40, -40), 2.85).is_empty(), "a cell no path or clearing reaches is not")
	# Cell (24, 50) starts at x 144, 5 m past the path's last patch (139, 300).
	check(grass._cell_clears(Vector2i(24, 50), 0.5).is_empty(), "a cell 5 m past the path's end is not tested")
	# A cell beside the path whose cards land past its low edge (the farthest band scatters 2.85 m): 1.3 m past the edge is reached.
	grass.set_bare([Vector3(118.7, 0.0, 303.0)])
	check(grass._cell_clears(Vector2i(20, 50), 0.0).is_empty(), "without the far cards' reach that patch is missed (the bug)")
	check(bool(grass._cell_clears(Vector2i(20, 50), 2.85).get("bare", false)), "a patch beyond a cell's low edge is reached by its far cards")
	grass.cleared = [Vector3(100.0, 5.0, 199.0)]   # 5 m from the cell's edge: past the slope's reach (radius + CLEAR_SLOPE_OUT_M) for the near cards
	check(grass._cell_clears(Vector2i(16, 34), 0.0).is_empty() and not grass._cell_clears(Vector2i(16, 34), 2.85).is_empty(), "a clearing just past a cell's edge is reached only by the far cards")
	grass.cleared = [Vector3(100.0, 5.0, 200.0)]
	grass.set_bare(patches)
	check(grass._kept_off(120.0, 300.2, on_path) and grass._kept_off(100.5, 200.0, at_piece), "a card on a path patch or in a clearing is kept off")
	check(not grass._kept_off(120.0, 302.0, on_path) and not grass._kept_off(100.0, 205.0, at_piece), "a card beside them stands")
	grass.set_bare([], [Vector3(300.0, 0.0, 300.0)])
	var road: Dictionary = grass._cell_clears(Vector2i(50, 50), 0.5)
	check(grass._kept_off(302.5, 300.0, road) and not grass._kept_off(304.0, 300.0, road), "a road patch keeps cards off 3 m round it, not 4 m")
	grass.set_bare(patches)
	grass.set_bare([])
	check(not grass._bare_at(100.0, 300.0), "a path taken away leaves no bare spot")

	# Dave 3 Nov: a gradient from full density at fade_start_share of the radius to far_share at the edge, no tall grass at the end.
	check(grass.fade_start_share >= 0.05 and grass.fade_start_share <= 0.95, "the fade starts between 5 and 95 percent of the radius (%f)" % grass.fade_start_share)
	check(grass.far_share <= 0.31 and grass.far_share > 0.0, "the edge keeps about 30 percent of the grass (%f)" % grass.far_share)
	check(grass.tall_far_share == 0.0, "no tall grass at the end of the fade")
	check(float(grass.BAND_SHARE[0]) >= 1.0 and float(grass.BAND_SHARE[1]) >= 1.0, "cards are built in full up to the far bands; the shader does the thinning")
	grass.radius_m = 100.0
	var s0: float = grass._far_share(0.0, 1)
	var s_start: float = grass._far_share(100.0 * grass.fade_start_share, 1)
	var s_mid: float = grass._far_share(100.0 * (grass.fade_start_share + 1.0) * 0.5, 1)
	var s_end: float = grass._far_share(100.0, 1)
	check(is_equal_approx(s0, 1.0) and is_equal_approx(s_start, 1.0), "full density from the player out to the start of the fade")
	check(s_mid < 1.0 and s_mid > s_end and is_equal_approx(s_end, grass.far_share), "the share falls smoothly to far_share at the edge (%f, %f)" % [s_mid, s_end])
	check(is_equal_approx(grass._far_share(100.0 * 0.8, 2), grass.tall_far_share), "tall grass is gone by 80 percent of the radius")
	# Every piece set on the ground keeps the grass out of its own footprint (Dave 21 Dec 2026, a Log bench with grass through it): a piece that does
	# not clear the 3 m circle has its structures.json footprint for terrain_client _sync_cleared to lay bare patches over.
	check(not StructureLook.clears_grass(123) and StructureLook.foot_of(123).is_equal_approx(Vector2(1.2, 0.45)), "a Log bench clears just its 1.2 x 0.45 m footprint (%s)" % str(StructureLook.foot_of(123)))
	var bench_0: Array = StructureLook.foot_patches(Vector3(10.0, 2.0, 20.0), 0.0, StructureLook.foot_of(123))
	var bench_90: Array = StructureLook.foot_patches(Vector3(10.0, 2.0, 20.0), 90.0, StructureLook.foot_of(123))
	check(bench_0.size() == 2 and is_equal_approx(absf(bench_0[0].x - 10.0), 0.4) and is_equal_approx(bench_0[0].z, 20.0), "a Log bench lays 2 patches 0.4 m either side along its length (%s)" % str(bench_0))
	check(bench_90.size() == 2 and is_equal_approx(bench_90[0].x, 10.0) and is_equal_approx(absf(bench_90[0].z - 20.0), 0.4), "turned 90 degrees, along z (%s)" % str(bench_90))
	# With the pad the terrain client adds (0.5 m past each edge), a bench lays 3 x 2 patches, out to 1.1 m across it with the 0.6 m bare round each.
	var padded: Array = StructureLook.foot_patches(Vector3(10.0, 2.0, 20.0), 0.0, StructureLook.foot_of(123) + Vector2(1.0, 1.0))
	check(padded.size() == 6, "a padded Log bench lays 6 patches (%s)" % str(padded))
	# set_bare changes only the patches that came or went (Lane A #2751: a town at work rebuilt every bucket ten times a second).
	var pa: Vector3 = Vector3(50.0, 0.0, 50.0)
	var pb: Vector3 = Vector3(60.0, 0.0, 50.0)
	grass.set_bare([pa, pb])
	check(grass._bare_at(50.2, 50.0) and grass._bare_at(60.2, 50.0), "both patches bare")
	grass.set_bare([pb])
	check(not grass._bare_at(50.2, 50.0) and grass._bare_at(60.2, 50.0) and not grass.bare.has(Vector2i(25, 25)), "a patch taken away leaves its buckets; the other stays")
	grass.set_bare([], [pb])
	check(grass._bare_at(62.0, 50.0) and not grass._bare_at(64.0, 50.0), "the same spot as a road's patch is bare out to ROAD_BARE_M")
	grass.set_bare([])
	check(grass.bare.is_empty() and grass.bare_spots.is_empty(), "no patch: no bucket")
	print("test_placed_clearing: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(1 if failures > 0 else 0)
