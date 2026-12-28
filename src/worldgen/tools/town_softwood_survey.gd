extends SceneTree

# Read only: the trees round a town yard by spoke and ring, softwood (wood_species.json class) and the rest (SOFTWOOD_ORDER_PLAN.md in the
# project files; the softwood crew, src/stream/town_softwood.gd, fells only softwood within logging.strip_m of each spoke). Prints one line a
# spoke and ring: "SURVEY spoke <k> <heading deg> ring <r>: softwood <n> (<species counts>), other <n>", then the totals within each ring.
# The headings are the crew's: the first from --town to --at (the yard), then round it on both sides by turns.
#   godot --headless --path . --script res://src/worldgen/tools/town_softwood_survey.gd -- --at=57989,71364 --town=58159,71364
#        [--spoke_m=150] [--spokes=8] [--rings=3] [--strip_m=120] [--world=res://worlds/base_world]

const GeneratorScript := preload("res://src/worldgen/runtime/terrain_generator.gd")
const WorldSettingsScript := preload("res://src/worldgen/settings/world_settings.gd")
const TileHeightScript := preload("res://src/worldgen/tile/tile_height.gd")
const TableSetScript := preload("res://src/worldgen/tables/table_set.gd")
const PlacerScript := preload("res://src/worldgen/runtime/flora_placer.gd")
const TownSoftwood := preload("res://src/stream/town_softwood.gd")


func _init() -> void:
	var world: String = "res://worlds/base_world"
	var at: Vector2 = Vector2(57989.0, 71364.0)
	var town: Vector2 = Vector2(58159.0, 71364.0)
	var spoke_m: float = 150.0
	var spokes: int = 8
	var rings: int = 3
	var strip_m: float = 120.0

	for argument in OS.get_cmdline_user_args():
		var v: String = argument.get_slice("=", 1)

		if argument.begins_with("--at="):
			at = Vector2(float(v.get_slice(",", 0)), float(v.get_slice(",", 1)))
		elif argument.begins_with("--town="):
			town = Vector2(float(v.get_slice(",", 0)), float(v.get_slice(",", 1)))
		elif argument.begins_with("--spoke_m="):
			spoke_m = float(v)
		elif argument.begins_with("--spokes="):
			spokes = maxi(int(v), 1)
		elif argument.begins_with("--rings="):
			rings = maxi(int(v), 1)
		elif argument.begins_with("--strip_m="):
			strip_m = float(v)
		elif argument.begins_with("--world="):
			world = v

	var errors: Array = []
	var settings = WorldSettingsScript.load_from_file(world + "/world.json", errors)
	var rules: Dictionary = TileHeightScript.load_rules(world + "/plan/tile_rules.json", errors)
	var tables = TableSetScript.new()
	errors.append_array(tables.load_directory())
	var generator = GeneratorScript.new()
	generator.setup(settings, rules, tables, world + "/tiles")
	var placer = PlacerScript.new()
	placer.setup(generator, tables, rules)

	var away: Vector2 = at - town
	var first: float = away.angle() if away.length() > 1.0 else 0.0
	var heads: Array = [first]

	for k in range(1, spokes):
		heads.append(wrapf(first + (1.0 if k % 2 == 1 else -1.0) * TAU / float(spokes) * float(ceili(k / 2.0)), -PI, PI))

	var reach: float = spoke_m * float(rings) + strip_m
	var size: float = placer.chunk_m
	var trees: Array = []   # [Vector2, species name]
	var done: Dictionary = {}

	for cx in range(int(floor((at.x - reach) / size)), int(floor((at.x + reach) / size)) + 1):
		for cz in range(int(floor((at.y - reach) / size)), int(floor((at.y + reach) / size)) + 1):
			var chunk: Vector2i = placer.normalize(Vector2i(cx, cz))

			if done.has(chunk):
				continue

			done[chunk] = true
			var made: Dictionary = placer.chunk_items(chunk, true)   # trees only

			for n in range(made["ids"].size()):
				var sp: Dictionary = placer.species_of(made["ids"][n])

				if int(sp.get("kind", -1)) != PlacerScript.KIND_TREE:
					continue

				var p: Vector3 = made["positions"][n]
				var q: Vector2 = Vector2(p.x, p.z)

				if q.distance_to(at) <= reach:
					trees.append([q, str(sp["name"])])

	print("SURVEY from %s (town %s): %d trees within %d m, %d chunks" % [str(at), str(town), trees.size(), int(reach), done.size()])
	var ring_soft: Array = []
	var ring_all: Array = []

	for r in rings:
		ring_soft.append(0)
		ring_all.append(0)

	for k in heads.size():
		var dir: Vector2 = Vector2.from_angle(float(heads[k]))

		for r in rings:
			var a: Vector2 = at + dir * spoke_m * float(r)
			var b: Vector2 = at + dir * spoke_m * float(r + 1)
			var soft: Dictionary = {}
			var n_soft: int = 0
			var n_other: int = 0

			for row in trees:
				var q: Vector2 = row[0]
				var ab: Vector2 = b - a
				var foot: Vector2 = a + ab * clampf((q - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)

				if foot.distance_to(q) > strip_m:
					continue

				if TownSoftwood.is_softwood(str(row[1])):
					n_soft += 1
					soft[str(row[1])] = int(soft.get(str(row[1]), 0)) + 1
				else:
					n_other += 1

			print("SURVEY spoke %d %d deg ring %d: softwood %d %s, other %d" % [k + 1, roundi(rad_to_deg(float(heads[k]))), r + 1, n_soft, JSON.stringify(soft), n_other])

	for row in trees:
		var d: float = (row[0] as Vector2).distance_to(at)

		if d >= spoke_m * float(rings):
			continue   # past the last ring (only the spokes' strips reach there)

		var r: int = floori(d / spoke_m)
		ring_all[r] = int(ring_all[r]) + 1

		if TownSoftwood.is_softwood(str(row[1])):
			ring_soft[r] = int(ring_soft[r]) + 1

	for r in rings:
		print("SURVEY ring %d (%d-%d m round the yard): softwood %d of %d trees" % [r + 1, int(spoke_m * r), int(spoke_m * (r + 1)), int(ring_soft[r]), int(ring_all[r])])

	quit(0)
