extends SceneTree

# Sullivan water live: the dig windows the server hub runs (src/sullivan_water/live/dig_windows.gd), on made-up ground. A river runs along
# z 40 to 48 m (bed -1 m, water at 0.5 m in the hub's 8 m levels). A ditch is dug from the river northward: the window opens there, the
# river cells on its border are held at the hub's level, water runs into the ditch, and publish() draws it into the 8 m levels. The river
# bed dug deeper inside the region keeps the river's surface (R-WATER-DIG-LEVEL). Water reaching the region's dry border runs out (Dave 4 Dec 2026).
#   godot --headless --path . --script res://src/worldgen/tools/test_sullivan_water_live.gd

const DigWindows := preload("res://src/sullivan_water/live/dig_windows.gd")
const Grid := preload("res://src/sullivan_water/freshwater/water_grid_2d.gd")
const Hub := preload("res://src/water2/water_hub2.gd")

var failures: int = 0


class Ground:
	extends RefCounted
	var digs: Array = []   # [centre, radius]

	func top(_x: float, z: float) -> float:
		return -1.0 if z >= 40.0 and z < 48.0 else 1.0

	func sdf(p: Vector3) -> float:
		var d: float = p.y - top(p.x, p.z)

		for op in digs:
			d = maxf(d, float(op[1]) - (p - Vector3(op[0])).length())
		return d

	func is_loaded(_box: AABB) -> bool:
		return true

	func scan_range(_x: float, _z: float) -> Vector2:
		return Vector2(-10.0, 10.0)

	func forget(_box: AABB) -> void:
		pass


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var ground = Ground.new()
	var live = DigWindows.new()
	live.source = ground
	var samples: int = 32
	var levels: PackedFloat32Array = PackedFloat32Array()
	levels.resize(samples * samples)

	for sj in range(samples):
		for si in range(samples):
			var z: float = sj * 8.0
			levels[sj * samples + si] = 0.5 if z >= 40.0 and z < 48.0 else NAN

	var level_at: Callable = func(x: float, z: float) -> float:
		var si: int = int(round(x / 8.0))
		var sj: int = int(round(z / 8.0))
		return levels[sj * samples + si] if si >= 0 and sj >= 0 and si < samples and sj < samples else NAN

	# The ditch, dug the way the client's --dig-ditch does it: a 1.5 m sphere centred on the ground surface every 1.5 m, from the river bank
	# (z 40) north to about z 20, along x 100. That is a 3 m wide ditch whose axis lies on a cell edge, as at the game's check spot.
	for step in range(14):
		var c: Vector3 = Vector3(100.0, 1.0, 40.0 - step * 1.5)
		ground.digs.append([c, 1.5])
		live.dig(c, 1.5, false)

	live.update(1.0, level_at)
	_check(live.windows.size() == 1, "one window opened for the ditch (%d)" % live.windows.size())
	var grid = live.windows[0]["grid"]
	var adapter = live.windows[0]["adapter"]
	_check(grid.fixed.size() > 0, "the river cells on the window border are held at the river level (%d)" % grid.fixed.size())

	var ditch_i: int = int((100.0 - adapter.origin.x) / 2.0)
	var ditch_j: int = int((30.0 - adapter.origin.y) / 2.0)
	_check(grid.bed[grid.index(ditch_i, ditch_j)] < 0.0, "the ditch is in the window's ground (bed %.2f m)" % grid.bed[grid.index(ditch_i, ditch_j)])

	for _s in range(120):
		live.update(1.0, level_at)

	var d: float = grid.depth(ditch_i, ditch_j)
	_check(d > 0.2, "river water ran up the ditch (%.2f m deep at z 30)" % d)
	_check(absf(grid.ledger_residual()) < 1.0e-6 * maxf(grid.total_volume(), 1.0), "window ledger balances with the border in and out (%s)" % String.num_scientific(grid.ledger_residual()))

	var drawn: PackedFloat32Array = levels.duplicate()
	var changed: bool = live.publish(drawn, samples, 0.0, 0.0)
	var k: int = 4 * samples + 12   # the 8 m sample covering x 96..104, z 32..40
	_check(changed and not is_nan(drawn[k]), "publish draws the ditch water into the 8 m levels (%.2f m at z 32)" % drawn[k])

	# R-WATER-DIG-LEVEL (Dave 3 Dec 2026): the river bed dug 1.5 m deeper inside the running region (the coordinator's path). The river's
	# surface there and round it stays at its level, the water is that much deeper, the server's 8 m level over it holds, and the client's
	# fine texel carries the same surface and the new depth. Before the fix the cell kept its m3 and its surface dropped by the depth dug.
	var bed_i: int = int((121.0 - adapter.origin.x) / 2.0)
	var bed_j: int = int((45.0 - adapter.origin.y) / 2.0)
	var river_before: float = grid.surface(bed_i, bed_j)
	var depth_before: float = grid.depth(bed_i, bed_j)
	var bed_dig: Vector3 = Vector3(121.0, -1.0, 45.0)
	ground.digs.append([bed_dig, 1.5])
	live.dig(bed_dig, 1.5, false)
	live.update(0.0, level_at)
	_check(live.windows.size() == 1 and live.windows[0]["grid"] == grid, "the river-bed dig went through the running region, not a new one")
	_check(grid.bed[grid.index(bed_i, bed_j)] < -2.0, "the river bed is dug deeper (bed %.2f m)" % grid.bed[grid.index(bed_i, bed_j)])
	_check(absf(grid.surface(bed_i, bed_j) - river_before) < 0.01 and grid.depth(bed_i, bed_j) > depth_before + 1.0, "at once the dug river keeps its surface %.3f m (was %.3f) and is deeper (%.2f m, was %.2f)" % [grid.surface(bed_i, bed_j), river_before, grid.depth(bed_i, bed_j), depth_before])

	for _s in range(60):
		live.update(1.0, level_at)

	var lowest: float = INF

	for dj in range(-2, 3):
		for di in range(-2, 3):
			var n_j: int = bed_j + dj

			if n_j >= 20 and n_j <= 23:   # the river's cells (z 40 to 48)
				lowest = minf(lowest, grid.surface(bed_i + di, n_j))

	_check(absf(lowest - river_before) < 0.02 and grid.depth(bed_i, bed_j) > depth_before + 1.0, "a minute later no hole round the dug spot (lowest river surface %.3f m, dug cell %.2f m deep)" % [lowest, grid.depth(bed_i, bed_j)])
	_check(absf(grid.ledger_residual()) < 1.0e-6 * maxf(grid.total_volume(), 1.0), "the held level is booked in the ledger (%s)" % String.num_scientific(grid.ledger_residual()))
	var drawn_bed: PackedFloat32Array = levels.duplicate()
	live.publish(drawn_bed, samples, 0.0, 0.0)
	var bed_k: int = 5 * samples + 15   # the 8 m sample over x 120, z 40: wading, swimming, fish and traps read it
	_check(absf(drawn_bed[bed_k] - river_before) < 0.02, "the server's 8 m level over the dug bed holds (%.3f m, river %.3f m)" % [drawn_bed[bed_k], river_before])
	var bed_fine: Array = live.fine_packets(false)["packets"][0]
	var bed_raw: PackedByteArray = PackedByteArray(bed_fine[6]).decompress(int(bed_fine[5]), FileAccess.COMPRESSION_ZSTD)
	var bed_texel: Color = Image.create_from_data(int(bed_fine[2]), int(bed_fine[3]), false, Image.FORMAT_RGBAF, bed_raw).get_pixel(bed_i, bed_j)
	_check(absf(bed_texel.r - river_before) < 0.02 and bed_texel.a > depth_before + 1.0, "the client's fine texel draws the same surface (%.3f m) and the new depth (%.2f m)" % [bed_texel.r, bed_texel.a])

	# The ditch goes on north past z 0, the edge of the 96 m tile: the region joins the next tile in one grid, with every cubic metre
	# copied, and the water keeps running up the ditch across the old edge (guide 26.1: one owner per face, no seam).
	var before_m3: float = grid.total_volume()

	for step in range(14, 44):
		var c: Vector3 = Vector3(100.0, 1.0, 40.0 - step * 1.5)
		ground.digs.append([c, 1.5])
		live.dig(c, 1.5, false)

	live.update(0.0, level_at)
	_check(live.windows.size() == 1 and live.windows[0]["tiles"].get_area() == 2, "the ditch past the tile edge joined one region of 2 tiles (%d regions, %s)" % [live.windows.size(), str(live.windows[0]["tiles"])])
	_check(live.joined == 1 and live.last_copied_m3 == before_m3, "the join copied every m3 of the old region (%.6f of %.6f)" % [live.last_copied_m3, before_m3])
	grid = live.windows[0]["grid"]
	adapter = live.windows[0]["adapter"]

	for _s in range(300):
		live.update(1.0, level_at)

	var far_i: int = int((100.0 - adapter.origin.x) / 2.0)
	var far_j: int = int((-19.0 - adapter.origin.y) / 2.0)
	var far_d: float = grid.depth(far_i, far_j)
	_check(far_d > 0.2, "river water ran up the ditch past the old tile edge (%.2f m deep at z -19)" % far_d)
	_check(absf(grid.ledger_residual()) < 1.0e-6 * maxf(grid.total_volume(), 1.0), "joined region ledger balances (%s)" % String.num_scientific(grid.ledger_residual()))

	# Sleep and wake (guide 26.2): a dig far away needs all 4 tiles (its reach crosses a tile corner), so the ditch's region sleeps with
	# all its water; a dig back in the ditch wakes it, and the new grid starts from exactly that water.
	var kept_m3: float = grid.total_volume()
	ground.digs.append([Vector3(288.0, 1.0, 288.0), 1.5])
	live.dig(Vector3(288.0, 1.0, 288.0), 1.5, false)
	live.update(0.0, level_at)
	_check(live.windows.size() == 1 and live.sleeping.size() == 1 and live.sleeping[0]["grid"].total_volume() == kept_m3, "the ditch region sleeps with all %.3f m3 when the far dig needs the tiles" % kept_m3)

	ground.digs.append([Vector3(100.0, 1.0, 30.0), 1.5])
	live.dig(Vector3(100.0, 1.0, 30.0), 1.5, false)
	live.update(0.0, level_at)
	_check(live.sleeping.size() == 1 and live.windows.size() == 1 and live.windows[0]["tiles"].get_area() == 2, "a dig in the ditch wakes its region (the far one sleeps instead)")
	_check(live.last_copied_m3 == kept_m3 and live.closed_m3 == 0.0, "woken with exactly the water it slept with (%.6f of %.6f m3), none dropped" % [live.last_copied_m3, kept_m3])

	var rects: Array = live.drawn_rects()
	_check(rects == [Rect2(96.0, -96.0, 96.0, 192.0)] and live.take_dropped_rects().is_empty(), "drawn_rects names the running region's ground for the client refresh, the sleeping one not (%s)" % str(rects))

	# The fine sheets' packets (docs/water/fine_drawing_2m.md): every region named, the running one sent, its ditch texel wet.
	var fine: Dictionary = live.fine_packets(false)
	_check(fine["keys"].size() == 2 and fine["packets"].size() == 1, "fine packets name both regions and send the running one (%d keys, %d packets)" % [fine["keys"].size(), fine["packets"].size()])
	var pk: Array = fine["packets"][0]
	var raw: PackedByteArray = PackedByteArray(pk[6]).decompress(int(pk[5]), FileAccess.COMPRESSION_ZSTD)
	var im: Image = Image.create_from_data(int(pk[2]), int(pk[3]), false, Image.FORMAT_RGBAF, raw)
	var texel: Color = im.get_pixel(far_i, far_j)
	_check(texel.a > 0.2 and absf(texel.r - grid.surface(far_i, far_j)) < 1.0e-4, "the ditch texel carries its depth and surface (%.2f m deep, surface %.3f)" % [texel.a, texel.r])
	_check(fine["packets"][0][1] == Vector2(97.0, -95.0) and live.fine_packets(true)["packets"].size() == 2, "packet origin is cell (0, 0)'s centre, and sleeping regions go too when asked")

	# No dig, no 2 m region (docs/water/follow_region_repair.md): the region that followed a player near water drained spring brooks and hid
	# the 8 m water round the player (Dave's playtest, 10 Nov 2026), so it was removed. Water nobody dug in stays the 8 m field's: the hub
	# takes no player positions, a minute of water with no dig opens nothing, and the hub's levels go out exactly as they came in.
	var live2 = DigWindows.new()
	live2.source = ground

	for _s in range(60):
		live2.update(1.0, level_at)

	var kept: PackedFloat32Array = levels.duplicate()
	var moved2: bool = live2.publish(kept, samples, 0.0, 0.0)
	var same: bool = true

	for k2 in range(kept.size()):
		same = same and (kept[k2] == levels[k2] or (is_nan(kept[k2]) and is_nan(levels[k2])))

	_check(live2.windows.is_empty() and live2.sleeping.is_empty() and not moved2 and same, "with no dig no 2 m region opens, and the 8 m river is published untouched")
	_check(not live2.has_method("follow") and not Hub.new().has_method("set_players") and live2.built == 0, "nothing opens a 2 m region round a player")

	# A region seeds only real 8 m water: a hollow on the bank under the river's 8 m level, cut off by the bank, stays dry.
	ground.digs.append([Vector3(160.0, 1.0, 37.0), 1.5])
	live2._open(Rect2i(1, -1, 2, 2), level_at)
	_check(live2.windows.size() == 1 and live2.windows[0]["grid"].total_volume() > 0.0, "a region by the river starts with the river's water (%.0f m3)" % live2.windows[0]["grid"].total_volume())
	var g2 = live2.windows[0]["grid"]
	var hollow: Vector2i = Vector2i(int((160.0 - live2.windows[0]["origin"].x) / 2.0), int((37.0 - live2.windows[0]["origin"].y) / 2.0))
	_check(g2.depth(hollow.x, hollow.y) == 0.0 and live2.dry_pieces >= 1, "a bank hollow under the 8 m level but cut off from the river stays dry (%.2f m, %d dry pieces)" % [g2.depth(hollow.x, hollow.y), live2.dry_pieces])

	# Dave 4 Dec 2026 (build 11689): water inside a region stood a metre over the bank and ended at the region's edge in a flat wall. Its dry
	# border is open now: a metre of water put on the bank against the south edge runs out there instead of standing. (The river's cells on
	# the border that the 8 m samples just miss keep the river's level: the ditch checks above pass as before.)
	_check(g2.drains.size() > 0 and not g2.drains.has(g2.fixed.keys()[0]), "the region's dry border cells are open edges (%d), the river's held cells are not" % g2.drains.size())
	var bank_i: int = int((200.0 - live2.windows[0]["origin"].x) / 2.0)
	var flood_m3: float = 0.0

	for j in range(g2.h - 3, g2.h):
		for i in range(bank_i - 2, bank_i + 3):
			g2.add_water(i, j, 1.0 * g2.area_m2, "flood test")
			flood_m3 += 1.0 * g2.area_m2

	var out_before: float = g2.boundary_out_m3

	for _s in range(60):
		live2.update(1.0, level_at)

	var left: float = 0.0

	for j in range(g2.h - 3, g2.h):
		for i in range(bank_i - 2, bank_i + 3):
			left += g2.depth(i, j) * g2.area_m2

	_check(g2.depth(bank_i, g2.h - 1) < 0.01, "no water stands on the open edge (%.3f m)" % g2.depth(bank_i, g2.h - 1))
	_check(left < flood_m3 * 0.75 and g2.boundary_out_m3 > out_before, "the flood ran out of the region (%.0f of %.0f m3 left there, %.0f m3 out)" % [left, flood_m3, g2.boundary_out_m3 - out_before])
	_check(absf(g2.ledger_residual()) < 1.0e-6 * maxf(g2.total_volume(), 1.0), "the ledger balances with the water out at the open edge (%s)" % String.num_scientific(g2.ledger_residual()))

	# Dave 7 Nov 2026 (footsteps splashed on a dry hillside): 2 m films draining off a slope give no 8 m level; real water still does.
	var live3 = DigWindows.new()
	var slope_grid = Grid.new(8, 4, 2.0)

	for j in range(4):
		for i in range(8):
			slope_grid.set_bed(i, j, float(i) * 0.5)          # a hillside rising 0.5 m per 2 m cell
			slope_grid.add_water(i, j, (0.08 if i < 4 else 0.3) * 4.0)   # films 8 cm thick on the first 8 m sample, 30 cm on the second

	live3.windows.append({"grid": slope_grid, "origin": Vector2(1.0, 1.0)})
	var levels3: PackedFloat32Array = PackedFloat32Array()
	levels3.resize(4)
	levels3.fill(NAN)
	live3.publish(levels3, 2, 0.0, 0.0)
	_check(is_nan(levels3[0]), "8 cm films on a hillside give no 8 m level (%.2f)" % levels3[0])
	_check(not is_nan(levels3[1]), "30 cm of water does (%.2f)" % levels3[1])

	print("%d failures" % failures)
	quit(1 if failures > 0 else 0)
