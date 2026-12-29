extends SceneTree

# What a growing rock pile costs per blow (boulders stage 1, PR #1322; coordinator 19 Nov 2026 on Dave's oversized-reactions rule: a small
# action must not have a huge cost). A full pack sends each stone a blow breaks to drop_in_world, which walks the world's records to find
# the pile and then _pile_blocked to see whether it may grow; the client then rebuilds the pile's mesh for the new count.
# Prints pile_cost: lines with both times; fails only past generous budgets (a measurement first, a ceiling second).
#   godot --headless --path . --script res://src/worldgen/tools/test_pile_cost.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const PileLookScript := preload("res://src/client/pile_look.gd")
const PileRules := preload("res://src/shared/pile_rules.gd")
const CarryRules := preload("res://src/shared/carry_rules.gd")

const OTHER_RECORDS := 6000
const DROPS := 400
const SERVER_BUDGET_MS := 2.0    # per stone dropped on a big pile among 6000 other records
const CLIENT_BUDGET_MS := 50.0   # per mesh rebuild of a 20,000-stone cone
const BASE := Vector3(5000.0, 10.0, 5000.0)

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var dir: String = "user://test_pile_cost"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	var stone: int = items.table.number_of("stone")
	var stick: int = items.table.number_of("stick")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 11

	for k in range(OTHER_RECORDS):   # other loose records about the base, none of them stone, so none is a pile to join
		items._items[items._next_id] = {"number": stick, "count": 1, "pos": BASE + Vector3(rng.randf_range(-400.0, 400.0), 0.0, rng.randf_range(-400.0, 400.0)), "left": 1.0e9, "wear": 0}
		items._next_id += 1

	items._sync_world_items()   # the world sync files the records in its grid, as a running server does every few seconds
	items.drop_in_world(stone, 20000, BASE)
	var foot: Vector3 = BASE + Vector3(items._cone_radius_of(stone, 20000) + 0.4, 0.0, 0.0)
	var start: int = Time.get_ticks_usec()

	for k in range(DROPS):
		items.drop_in_world(stone, 1, foot)

	var server_ms: float = float(Time.get_ticks_usec() - start) / 1000.0 / float(DROPS)
	var piles: Array = items._items.keys().filter(func(id): return int(items._items[id]["number"]) == stone)
	check(piles.size() == 1 and int(items._items[piles[0]]["count"]) == 20000 + DROPS, "every stone joined the one pile (%d piles)" % piles.size())
	print("pile_cost: server %.3f ms a stone onto a 20,000-stone pile among %d records" % [server_ms, items._items.size()])
	check(server_ms < SERVER_BUDGET_MS, "a dropped stone costs the server under %.1f ms (%.3f)" % [SERVER_BUDGET_MS, server_ms])

	var entry: Dictionary = items.table.entry("stone")
	var unit_kg: float = 0.5
	start = Time.get_ticks_usec()

	for k in range(20):   # each blow changes the count, so each is a fresh mesh
		var mesh: Mesh = PileLookScript.mesh_for("stone", entry, 20000 + k, 3, unit_kg)
		check(mesh != null, "a cone mesh is built for %d stones" % (20000 + k))

	var client_ms: float = float(Time.get_ticks_usec() - start) / 1000.0 / 20.0
	print("pile_cost: client %.2f ms a mesh rebuild of a 20,000-stone pile" % client_ms)
	check(client_ms < CLIENT_BUDGET_MS, "a cone mesh rebuild costs the client under %.0f ms (%.2f)" % [CLIENT_BUDGET_MS, client_ms])

	# Ore piles (Dave 21 Nov 2026: "ore piles should stackup like stone piles do just with different colors and lumps"): every ore item is a
	# rock pile, its drops join one pile, and its mesh has as many points as the stone pile and costs about the same to rebuild (lumpy pieces are
	# built once, not per pile).
	var stone_verts: int = PileLookScript.mesh_for("stone", entry, 20000, 5, unit_kg).surface_get_array_len(0)
	var ores: PackedStringArray = PackedStringArray()

	for id in items.table.ids():
		var row: Dictionary = items.table.entry(id)

		if id.ends_with("_ore") and str(row.get("kind", "")) == "material" and not bool(row.get("retired", false)):
			ores.append(id)

	check(ores.size() >= 4, "the item list has the ores (%s)" % ", ".join(ores))

	for id in ores:
		var ore_entry: Dictionary = items.table.entry(id)
		var ore: int = items.table.number_of(id)
		check(PileRules.is_cone(ore_entry.get("pile", {})), "%s has a rock pile row like stone" % id)
		var ore_base: Vector3 = BASE + Vector3(0.0, 0.0, 60.0 + 20.0 * float(ores.find(id)))
		items.drop_in_world(ore, 2000, ore_base)
		var ore_foot: Vector3 = ore_base + Vector3(items._cone_radius_of(ore, 2000) + 0.4, 0.0, 0.0)

		for k in range(50):
			items.drop_in_world(ore, 1, ore_foot)

		var ore_piles: Array = items._items.keys().filter(func(gid): return int(items._items[gid]["number"]) == ore)
		check(ore_piles.size() == 1 and int(items._items[ore_piles[0]]["count"]) == 2050, "every %s dropped joined the one pile (%d piles)" % [id, ore_piles.size()])
		var ore_kg: float = CarryRules.weight_of(id, items._carry_cfg)
		start = Time.get_ticks_usec()

		for k in range(20):
			var ore_mesh: Mesh = PileLookScript.mesh_for(id, ore_entry, 20000 + k, 3, ore_kg)
			check(ore_mesh != null and ore_mesh.surface_get_array_len(0) == stone_verts, "a %s cone of %d has the stone cone's size of mesh" % [id, 20000 + k])

		var ore_ms: float = float(Time.get_ticks_usec() - start) / 1000.0 / 20.0
		print("pile_cost: client %.2f ms a mesh rebuild of a 20,000-piece %s cone" % [ore_ms, id])
		check(ore_ms < CLIENT_BUDGET_MS, "a %s cone mesh rebuild costs the client under %.0f ms (%.2f)" % [id, CLIENT_BUDGET_MS, ore_ms])

	# Sand (Dave 18 Dec 2026): small pieces packed in a low heap like stone, never a 2 m column of balls. 200 handfuls (20 kg) are about 0.65 m wide.
	var sand_entry: Dictionary = items.table.entry("sand")
	check(PileRules.is_cone(sand_entry.get("pile", {})), "sand has a rock pile row like stone")

	for n in [6, 200, 2000]:
		var sand_verts: PackedVector3Array = PileLookScript.mesh_for("sand", sand_entry, n, 9, 0.1).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var top: float = 0.0
		var reach: float = 0.0

		for v in sand_verts:
			top = maxf(top, v.y)
			reach = maxf(reach, Vector2(v.x, v.z).length())

		check(top < 0.6 and reach < 1.2, "%d sand: a low heap (top %.2f m, reach %.2f m)" % [n, top, reach])

	# Town food, straw and fibre piles (Lane A 40-day run d1d8c746, day 5: a 2 m column of blue dots by the larder), and leaves, soil, clay and
	# gravel (the same tall-mound look; gravel drew about 7.5 m tall at 2,000): real-volume heaps like sand, never a column. Each is drawn from its weights.json weight; the upper limits are about twice the PileRules size of that heap, the lower about half its height.
	var carry_cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/weights.json"))

	for heap in [["blueberries", 2000, 0.2, 0.4, 0.04], ["raspberries", 40, 0.1, 0.25, 0.0], ["potato", 200, 0.35, 1.0, 0.08], ["plant_fibre", 300, 0.4, 0.9, 0.08], ["straw", 100, 0.5, 1.6, 0.12], ["leaves", 150, 0.2, 0.5, 0.05], ["leaves", 3000, 0.45, 1.2, 0.15], ["soil", 2000, 0.5, 1.2, 0.12], ["soil", 10000, 0.8, 2.0, 0.2], ["clay", 2000, 0.5, 1.2, 0.12], ["gravel", 2000, 0.5, 1.2, 0.14]]:
		var heap_entry: Dictionary = items.table.entry(str(heap[0]))
		check(PileRules.is_cone(heap_entry.get("pile", {})), "%s has a heap pile row (cone)" % heap[0])
		var heap_kg: float = CarryRules.weight_of(str(heap[0]), carry_cfg)
		var heap_verts: PackedVector3Array = PileLookScript.mesh_for(str(heap[0]), heap_entry, int(heap[1]), 11, heap_kg).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var heap_top: float = 0.0
		var heap_reach: float = 0.0

		for v in heap_verts:
			heap_top = maxf(heap_top, v.y)
			heap_reach = maxf(heap_reach, Vector2(v.x, v.z).length())

		check(heap_top < float(heap[2]) and heap_reach < float(heap[3]) and heap_top < heap_reach, "%d %s: a low heap, wider than tall (top %.2f m, reach %.2f m)" % [heap[1], heap[0], heap_top, heap_reach])
		check(heap_top > float(heap[4]), "%d %s: a heap of its real volume, not a flat disc (top %.2f m, over %.2f)" % [heap[1], heap[0], heap_top, float(heap[4])])   # the drawn pieces hold at least the real volume (review of #3094: gravel drew a quarter of its height)

	# Straw lies as loose stalks, not stones (laptop pictures 26 Dec 2026, #3104: knobbly straw read as yellow rocks). A stalk is long and thin;
	# a small spill of stalks lies flat on the ground, far lower than the same spill of lumps (gate review of #3108: the stalks first floated 7 to
	# 16 cm up); and a heap's stalk ends stay near the server's edge (a wall stops a pile there).
	var straw_entry: Dictionary = items.table.entry("straw")
	var stalks: Array = (straw_entry.get("pile", {}) as Dictionary).get("stalks", [])
	check(stalks.size() == 2 and float(stalks[0]) >= 2.0 and float(stalks[1]) <= 0.3, "a straw stalk is long and thin (stalks %s)" % str(stalks))
	var stoneish: Dictionary = (straw_entry.get("pile", {}) as Dictionary).duplicate(true)
	stoneish.erase("stalks")
	var straw_kg: float = CarryRules.weight_of("straw", carry_cfg)
	var mean_y_of := func(id: String, row: Dictionary, count: int) -> float:   # mesh_for caches by id, count and seed: each look takes its own id
		var verts: PackedVector3Array = PileLookScript.mesh_for(id, row, count, 11, straw_kg).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var sum: float = 0.0
		for v in verts:
			sum += v.y
		return sum / maxf(float(verts.size()), 1.0)
	var stalk_y: float = mean_y_of.call("straw", straw_entry, 10)
	var lump_y: float = mean_y_of.call("straw_as_lumps_test", {"pile": stoneish}, 10)
	check(stalk_y < 0.05 and stalk_y < lump_y * 0.5, "10 straw lie as flat stalks on the ground (mean height %.3f m; as lumps %.3f m)" % [stalk_y, lump_y])
	# Laptop pictures of #3108: 100 straw sparse, spikes at 1000. A straw piece draws a bundle of thin boxes (24 corners each), and a big heap's
	# stalks lie on it: its top is no higher than the same heap drawn as lumps.
	var spill_verts: int = (PileLookScript.mesh_for("straw", straw_entry, 10, 11, straw_kg).surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	check(spill_verts >= 10 * 2 * 24, "10 straw draw a bundle of stalks per piece (%d corners, at least %d)" % [spill_verts, 10 * 2 * 24])
	var top_of := func(id: String, row: Dictionary, count: int) -> float:
		var top: float = 0.0
		for v in PileLookScript.mesh_for(id, row, count, 11, straw_kg).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			top = maxf(top, v.y)
		return top
	var stalk_top: float = top_of.call("straw", straw_entry, 1000)
	var lump_top: float = top_of.call("straw_as_lumps_test", {"pile": stoneish}, 1000)
	check(stalk_top <= lump_top * 1.1 + 0.05, "1000 straw: no stalk stands up as a spike (top %.2f m; as lumps %.2f m)" % [stalk_top, lump_top])
	var straw_reach: float = 0.0
	for v in PileLookScript.mesh_for("straw", straw_entry, 100, 11, straw_kg).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		straw_reach = maxf(straw_reach, Vector2(v.x, v.z).length())
	var straw_r: float = PileRules.pile_radius(100, straw_kg, PileRules.density(straw_entry.get("pile", {})))
	check(straw_reach < straw_r * 1.6 + 0.2, "100 straw: the stalk ends stay near the server's edge (reach %.2f m, server radius %.2f m)" % [straw_reach, straw_r])

	# The heap is every pile's default (Dave 25 Dec 2026, R-ITEM-PILE-HEAP): a row with only a colour and a handful is a heap of its real volume
	# at the default bulk density; only logs and boards stack.
	var bare: Dictionary = {"pile": {"handful": 100, "color": [0.3, 0.25, 0.2]}}
	check(PileRules.is_cone(bare["pile"]) and not PileRules.is_cone({"shape": "logs"}) and not PileRules.is_cone({"shape": "boards"}) and PileRules.density(bare["pile"]) == PileRules.DEFAULT_DENSITY_KG_M3,
		"a pile row with no shape is a heap at the default density; logs and boards are stacks")
	check(not PileRules.is_cone({}) and items._cone_radius_of(items.table.number_of("brick"), 400) == 0.0, "an item with no pile row is not a heap: 400 bricks have no heap radius")
	var bare_verts: PackedVector3Array = PileLookScript.mesh_for("bare_test", bare, 200, 5, 0.1).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var bare_top: float = 0.0
	var bare_reach: float = 0.0

	for v in bare_verts:
		bare_top = maxf(bare_top, v.y)
		bare_reach = maxf(bare_reach, Vector2(v.x, v.z).length())

	check(bare_top > 0.1 and bare_top < bare_reach and bare_reach < 1.5, "200 of a bare heap row at 0.1 kg: a heap, wider than tall (top %.2f m, reach %.2f m)" % [bare_top, bare_reach])

	# Rock piles look natural (Dave 4 Dec 2026, R-RES-ROCK-PILES): rig self-checks, since a picture round is slow. Ten stones lie as one loose
	# layer with ground between them (no core); no pile is a perfect cone (its outline is lopsided, its top rounded); a pile's base is wider
	# than the old 35 degree cone of the same stones; nothing is drawn under the ground; and the small piles keep the walker-noticeable grey.
	var spill: Dictionary = entry["pile"]["spill"]
	var piece_m: float = float(spill["rock_m"])

	for n in [6, 8, 10, 12]:
		var flat: PackedVector3Array = PileLookScript.mesh_for("stone", entry, n, 7 + n, unit_kg).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var flat_top: float = 0.0
		var flat_reach: float = 0.0

		for v in flat:
			flat_top = maxf(flat_top, v.y)
			flat_reach = maxf(flat_reach, Vector2(v.x, v.z).length())

		check(flat_top < piece_m * 1.4, "%d stones lie as one layer: the highest point is %.2f m, under %.2f" % [n, flat_top, piece_m * 1.4])
		check(flat_reach > 0.25, "%d stones are spread out, %.2f m from the middle" % [n, flat_reach])
		check(flat.size() == n * (PileLookScript._lump_shapes(float(entry["pile"]["lumps"]))[0][0] as PackedVector3Array).size(), "%d stones are only stones, no filling between them (%d points)" % [n, flat.size()])

	var stone_colors: PackedColorArray = PileLookScript.mesh_for("stone", entry, 30, 7, unit_kg).surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var lightest: float = 0.0
	var darkest: float = 1.0

	for c in stone_colors:
		lightest = maxf(lightest, c.g)
		darkest = minf(darkest, c.g)

	check(lightest < 0.25 and lightest - darkest > 0.04, "a pile's stones are a mid to dark grey with some spread (%.2f to %.2f)" % [darkest, lightest])

	for n in [13, 30, 100, 400, 2000, 20000]:
		for pile_seed in [3, 11, 29]:
			var pile_verts: PackedVector3Array = PileLookScript.mesh_for("stone", entry, n, pile_seed, unit_kg).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var sectors: PackedFloat32Array = PackedFloat32Array()
			sectors.resize(16)
			var lowest: float = 0.0
			var tallest: float = 0.0

			for v in pile_verts:
				var sector: int = int(floor((atan2(v.z, v.x) + PI) / TAU * 16.0)) % 16
				sectors[sector] = maxf(sectors[sector], Vector2(v.x, v.z).length())
				lowest = minf(lowest, v.y)
				tallest = maxf(tallest, v.y)

			var widest: float = 0.0
			var narrowest: float = 1.0e9
			var ordered: Array = []

			for r in sectors:
				widest = maxf(widest, r)
				narrowest = minf(narrowest, r)
				ordered.append(r)

			ordered.sort()
			var middle_reach: float = (float(ordered[7]) + float(ordered[8])) * 0.5
			check(widest / narrowest > 1.08, "%d stones (seed %d): the outline is lopsided, not round (%.2f to %.2f m)" % [n, pile_seed, narrowest, widest])
			check(lowest > -0.05, "%d stones (seed %d): nothing drawn under the ground (lowest %.3f m)" % [n, pile_seed, lowest])
			var old_cone: float = pow(3.0 * float(n) * unit_kg / 2600.0 / (PI * tan(deg_to_rad(35.0))), 1.0 / 3.0)
			check(middle_reach > old_cone * 1.15, "%d stones (seed %d): the base (%.2f m out) is wider than the old cone's %.2f m" % [n, pile_seed, middle_reach, old_cone])
			check(tallest < middle_reach * 0.6, "%d stones (seed %d): a low rounded heap, %.2f m tall on a %.2f m reach (a 35 degree cone stands 0.7 of it)" % [n, pile_seed, tallest, middle_reach])

	# The mound's own shape (PileRules): flat on top and a toe at the foot, never the straight sides of a cone or pyramid.
	check(PileRules.profile(0.25) > 0.83 and PileRules.profile(0.75) < 0.17 and is_equal_approx(PileRules.profile(0.0), 1.0) and is_zero_approx(PileRules.profile(1.0)), "the pile's side is rounded on top and eases out at the foot (%.2f at a quarter out, %.2f at three quarters; a cone is 0.75 and 0.25)" % [PileRules.profile(0.25), PileRules.profile(0.75)])
	var steepest: float = 0.0

	for k in range(1, 100):
		steepest = maxf(steepest, (PileRules.profile(float(k - 1) / 100.0) - PileRules.profile(float(k) / 100.0)) * 100.0 * PileRules.height_share())

	check(absf(rad_to_deg(atan(steepest)) - PileRules.REPOSE_DEG) < 0.5, "the steepest part of a pile is loose rock's resting angle (%.1f degrees)" % rad_to_deg(atan(steepest)))

	print("pile cost tests: %d failures" % failures)
	quit(1 if failures > 0 else 0)
