extends SceneTree

# Flora density fixes (Dave 2026-10-30): tall grass stands clearly above the ground grass and grows in patches; the gather chain
# knows it; small shrubs never block the player and big ones do; hardwoods and shrubs reach the baked forest ground.
#   godot --headless --path . --script res://src/worldgen/tools/test_flora_density.gd

const GeneratorScript := preload("res://src/worldgen/runtime/terrain_generator.gd")
const WorldSettingsScript := preload("res://src/worldgen/settings/world_settings.gd")
const TileHeightScript := preload("res://src/worldgen/tile/tile_height.gd")
const TableSetScript := preload("res://src/worldgen/tables/table_set.gd")
const PlacerScript := preload("res://src/worldgen/runtime/flora_placer.gd")
const GrassViewScript := preload("res://src/client/grass_view.gd")

var failures: int = 0


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var world: String = "res://worlds/base_world"
	var errors: Array = []
	var settings = WorldSettingsScript.load_from_file(world + "/world.json", errors)
	var rules: Dictionary = TileHeightScript.load_rules(world + "/plan/tile_rules.json", errors)
	var tables = TableSetScript.new()
	errors.append_array(tables.load_directory())
	_check(settings != null and errors.is_empty(), "world, rules and tables load")
	var tall: Dictionary = {}

	for entry in tables.get_entries("flora"):
		if entry["name"] == "tall_grass":
			tall = entry

	# Heights: the ground blades (grass_view layers, the tallest grass layer) against the plant.
	var ground: float = 0.0

	for layer in GrassViewScript.LAYERS:
		if not bool(layer.get("reed", false)) and str(layer["texture"]).begins_with("grass"):
			ground = maxf(ground, float(layer["height"]))

	var plant_min: float = float(tall["height_m"][0])
	print("ground grass tallest layer %.2f m, tall_grass plant %.2f to %.2f m" % [ground, plant_min, float(tall["height_m"][1])])
	_check(ground > 0.0 and plant_min >= 1.25 * ground, "tall_grass plant is at least 1.25 times the ground grass (%.2f vs %.2f m)" % [plant_min, ground])
	_check(tall.has("patch") and float(tall["patch"]["every_m"]) <= 40.0 and int(tall["patch"]["count"][1]) >= 12, "tall_grass grows in dense patches")

	# Gather chain: a flora entry with the plant_fibre and thatch yields.
	var drops: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/drops.json"))
	var rows: Array = drops["by_species"].get("tall_grass", [])
	var items: Array = []

	for row in rows:
		items.append(str(row[0]))

	_check(items.has("plant_fibre") and items.has("thatch"), "tall_grass gives plant_fibre and thatch %s" % str(items))
	_check(tall["yields"].has("thatch") and tall["season"].has("all"), "tall_grass is gatherable in every season, winter too (Dave 15 Dec 2026: \"we can no longer pick the long grass in the field\")")

	# Shrub colliders: none at any height (Dave 5 Nov 2026: bushes, ferns and sticks never stop the player), plants never, trees keep theirs.
	var K = PlacerScript
	_check(K.collider_radius(K.KIND_SHRUB, 0.02, 1.0, 0.5) == 0.0, "a 0.5 m shrub has no collider")
	_check(K.collider_radius(K.KIND_SHRUB, 0.02, 2.0, 2.4) == 0.0, "a 2.4 m bush is walked through")
	_check(K.collider_radius(K.KIND_SHRUB, 0.3, 1.0, 7.0) == 0.0, "a 7 m hazel or elder is walked through")
	_check(K.collider_radius(K.KIND_PLANT, 0.0, 1.0, 1.8) == 0.0, "a 1.8 m tall grass plant has no collider")
	_check(K.collider_radius(K.KIND_TREE, 0.4, 1.0, 20.0) > 0.3, "a tree keeps its trunk collider")
	_check(K.collider_radius(K.KIND_TREE, 0.4, 0.05, 1.0) == 0.0, "a 1 m sapling has no collider (no invisible pole)")
	_check(K.collider_radius(K.KIND_TREE, 0.4, 0.09, K.SAPLING_M - 0.01) == 0.0, "a tree just under SAPLING_M is pushed through")
	_check(K.collider_radius(K.KIND_TREE, 0.4, 0.1, K.SAPLING_M) > 0.0, "a young tree of SAPLING_M keeps its trunk collider")
	var step: float = float(JSON.parse_string(FileAccess.get_file_as_string("res://data/movement.json"))["step_up_m"])

	# Fallen-log colliders: short logs are walk-through, long ones get a capsule of the model's radius that a 0.5 m step-up can only clear when low.
	_check(K.log_collider(3.9, 0.5) == Vector2.ZERO, "a 3.9 m log has no collider")
	var long_log: Vector2 = K.log_collider(5.0, 0.5)
	_check(long_log.x >= 0.14 and long_log.x <= 0.45 and is_equal_approx(long_log.y, 5.0), "a 5 m log gets a capsule %.2f m radius, %.1f m long" % [long_log.x, long_log.y])
	_check(K.log_collider(4.0, 0.5).x * 2.0 >= step, "the shortest collidable log's top (%.2f m) is at or above the step-up height (%.2f m); shorter logs have no collider and are walked over" % [K.log_collider(4.0, 0.5).x * 2.0, step])
	var log_names: Dictionary = {}

	for entry in tables.get_entries("flora"):
		if entry["name"] in ["fallen_log", "hollow_log", "old_stump"]:
			log_names[entry["name"]] = entry

	_check(log_names.size() == 3 and str(log_names["fallen_log"]["model"]) == "fallen_log" and float(log_names["fallen_log"]["height_m"][1]) >= 4.0, "fallen_log, hollow_log and old_stump are flora rows and logs reach 4 m")

	# Cover feels real: under a big crown the grass thins from the drip line and the litter deepens (grass_view.gd constants).
	_check(GrassViewScript.CROWN_GRASS_TO > GrassViewScript.CROWN_GRASS_FROM and GrassViewScript.CROWN_GRASS_TO <= 0.3, "grass thins to almost nothing within a third of the crown radius (%.2f to %.2f)" % [GrassViewScript.CROWN_GRASS_FROM, GrassViewScript.CROWN_GRASS_TO])
	_check(GrassViewScript.CROWN_LITTER_TO > GrassViewScript.CROWN_LITTER_FROM and GrassViewScript.LITTER_DEEP_LEAVES > 1.0, "leaf litter deepens under a crown (x%.1f leaves at full depth)" % GrassViewScript.LITTER_DEEP_LEAVES)

	# Season data for the grass (data/look/seasons.json, read by GrassView.set_season): every season has a tint and a blade share, winter thinner and browner than summer.
	var seasons: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/look/seasons.json"))
	var grass_rows: Dictionary = (seasons["ground"]["grass"] as Dictionary) if typeof(seasons) == TYPE_DICTIONARY else {}
	var rows_ok: bool = grass_rows.size() == 4

	for name in ["spring", "summer", "autumn", "winter"]:
		rows_ok = rows_ok and grass_rows.has(name) and (grass_rows[name]["tint_rgb"] as Array).size() == 3 and float(grass_rows[name]["blades"]) > 0.0 and float(grass_rows[name]["blades"]) <= 1.0

	_check(rows_ok, "seasons.json has a grass tint and blade share for every season")
	_check(rows_ok and float(grass_rows["winter"]["blades"]) < float(grass_rows["summer"]["blades"]) and float(grass_rows["winter"]["tint_rgb"][2]) < float(grass_rows["summer"]["tint_rgb"][2]), "winter grass is thinner and browner than summer grass")
	_check(rows_ok and float(grass_rows["winter"].get("ground_straw", 0.0)) > float(grass_rows["summer"].get("ground_straw", 0.0)) and float(grass_rows["winter"]["tint_rgb"][1]) < 0.6 * float(grass_rows["summer"]["tint_rgb"][1]), "winter grass and grassy ground turn straw brown (ground_straw, green cut; Dave 14 Dec 2026)")

	# In-season rule (Dave 2026-10-31): a herb, flower or mushroom out of season is not drawn and cannot be targeted; woody plants and berry bushes stay drawn but offer nothing.
	var GatherRulesScript = load("res://src/shared/gather_rules.gd")
	var flora_rows: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json"))["entries"]
	var drops_json: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/drops.json"))
	var disagree: Array = []
	var hidden_start: Array = []
	var visible_start: int = 0
	var always: Callable = func(_t): return true
	var berry_names: Dictionary = drops_json.get("berry_yield", {})

	for row in flora_rows:
		if row.get("retired", false):
			continue

		for season_name in ["spring", "summer", "autumn", "winter"]:
			var hidden: bool = GatherRulesScript.hidden_out_of_season(row, season_name, berry_names.has(str(row["name"])))
			var verdict: Dictionary = GatherRulesScript.check(row, str(row["kind"]), drops_json, season_name, always, always)

			# hidden implies not targetable; a plant whose season excludes the day never offers a pick
			if hidden and bool(verdict["ok"]):
				disagree.append("%s %s hidden but pickable" % [row["name"], season_name])

			# A visible grass or reed with a plain yield picks all year (Dave 1 Jan 2027: "they should all pick"; GatherRules.picks_all_year).
			if not GatherRulesScript.in_season(row, season_name) and bool(verdict["ok"]) and str(row["kind"]) != "tree" and not GatherRulesScript.picks_all_year(row, (drops_json.get("by_species", {}) as Dictionary).get(str(row["name"]), [])) and GatherRulesScript.off_season_rows(row, drops_json).is_empty():
				disagree.append("%s %s out of season but pickable" % [row["name"], season_name])

			if season_name == "spring":
				if hidden:
					hidden_start.append(str(row["name"]))
				elif str(row["kind"]) == "plant":
					visible_start += 1

	print("in spring (the world starts in spring, day 30) hidden herbs/flowers/mushrooms: %d %s; visible plants %d" % [hidden_start.size(), str(hidden_start), visible_start])
	_check(disagree.is_empty(), "the season filter and the gather rule agree for every species and season %s" % str(disagree.slice(0, 6)))
	var yarrow: Dictionary = {}

	for row in flora_rows:
		if row["name"] == "yarrow":
			yarrow = row

	_check(not yarrow.is_empty() and GatherRulesScript.hidden_out_of_season(yarrow, "winter", false) == not GatherRulesScript.in_season(yarrow, "winter") and not GatherRulesScript.hidden_out_of_season(yarrow, "summer", false), "yarrow is hidden exactly when its season excludes the day")

	if settings == null or not errors.is_empty():
		quit(1)
		return

	# Placement on the baked ground: tall grass patches in a meadow, hardwoods and berry bushes in the forest.
	var generator = GeneratorScript.new()
	generator.setup(settings, rules, tables, world + "/tiles")
	var placer = PlacerScript.new()
	placer.setup(generator, tables, rules)
	var biome_ids: Dictionary = {}

	for entry in tables.get_entries("biomes"):
		biome_ids[str(entry["name"])] = int(entry["id"])

	var counts: Dictionary = {}
	var area: Dictionary = {}
	var data = generator.get_tile(Vector2i(3, 4))
	var carrots: Dictionary = {}   # "chunk/patch slot" -> [[x, z, species name], ...]: wild carrot patches (Dave 3 Dec 2026, R-FARM-WILD-CARROT)

	# Sample sizes (testing slim-down round 2, 22 Nov 2026; 113 s -> 56 s in the cloud): every 10th chunk (0.60 km2 of forest, the check needs
	# 0.3), 3 x 3 chunks of shrubs (5332 shrubs) and young conifers in 3 x 3 chunks with their parents in 5 x 5 (6806 young). Same checks, all pass.
	for cz in range(0, 60, 10):
		for cx in range(0, 60, 10):
			var origin: Vector2 = Vector2(data.x0 + float(cx) * 256.0, data.z0 + float(cz) * 256.0)
			var made: Dictionary = placer.chunk_items(placer.chunk_of(origin.x + 1.0, origin.y + 1.0))

			for z in range(8, 256, 16):
				for x in range(8, 256, 16):
					var b: int = int(data.biome[data.nearest(origin.x + x, origin.y + z)])
					area[b] = float(area.get(b, 0.0)) + 256.0 / 1.0e6

			for n in range(made["ids"].size()):
				var p: Vector3 = made["positions"][n]
				var b: int = int(data.biome[data.nearest(p.x, p.z)])
				var name: String = str(placer.species_of(made["ids"][n])["name"])
				var key: String = "%d/%s" % [b, name]
				counts[key] = int(counts.get(key, 0)) + 1

				if name.begins_with("wild_carrot"):
					var patch_key: String = "%d,%d/%d" % [cx, cz, floori(float((int(made["ids"][n]) & 0xffff) - PlacerScript.STAND_BASE) / float(PlacerScript.PATCH_MAX_PLANTS))]

					if not carrots.has(patch_key):
						carrots[patch_key] = []

					(carrots[patch_key] as Array).append([p.x, p.z, name])

	var forest: int = biome_ids["temperate_forest"]
	var km2: float = float(area.get(forest, 0.0))
	print("temperate forest sampled %.2f km2" % km2)
	_check(km2 > 0.3, "the sample covers temperate forest")

	if km2 > 0.3:
		var hardwood: int = int(counts.get("%d/beech" % forest, 0)) + int(counts.get("%d/oak" % forest, 0)) + int(counts.get("%d/maple" % forest, 0))
		var berries: int = 0

		for name in ["raspberry", "bramble", "blueberry", "elder", "wild_strawberry"]:
			berries += int(counts.get("%d/%s" % [forest, name], 0))

		_check(float(hardwood) / km2 >= 1500.0, "forest has hardwoods (%.0f per km2)" % (float(hardwood) / km2))
		_check(float(berries) / km2 >= 2500.0, "forest has berry bushes (%.0f per km2)" % (float(berries) / km2))
		_check(float(counts.get("%d/nettle" % forest, 0)) / km2 >= 1000.0, "forest has nettle patches")
		_check(float(counts.get("%d/hazel" % forest, 0)) / km2 >= 1000.0, "forest has a hazel shrub layer")

	var meadow: int = biome_ids["temperate_grassland"]
	var meadow_km2: float = float(area.get(meadow, 0.0))

	print("meadow sampled %.2f km2" % meadow_km2)
	_check(meadow_km2 > 0.05, "the sample covers meadow (%.2f km2)" % meadow_km2)

	if meadow_km2 > 0.05:
		_check(float(counts.get("%d/tall_grass" % meadow, 0)) / meadow_km2 >= 3000.0, "meadows have tall grass (%.0f per km2)" % (float(counts.get("%d/tall_grass" % meadow, 0)) / meadow_km2))
		# Wild carrots (Dave 3 Dec 2026, R-FARM-WILD-CARROT): patches in meadows, very rare in dense forest; first- and second-year plants together in a patch,
		# patches of 2 to 50 (most 5 to 15), plants 15 to 60 cm apart.
		var meadow_carrots: float = float(int(counts.get("%d/wild_carrot" % meadow, 0)) + int(counts.get("%d/wild_carrot_young" % meadow, 0))) / meadow_km2
		var forest_carrots: float = float(int(counts.get("%d/wild_carrot" % forest, 0)) + int(counts.get("%d/wild_carrot_young" % forest, 0))) / maxf(km2, 0.001)
		_check(meadow_carrots > 0.0 and forest_carrots < 0.2 * meadow_carrots, "wild carrots grow in meadows (%.0f per km2) and are rare in forest (%.0f per km2)" % [meadow_carrots, forest_carrots])
		var both: int = 0
		var first_year: int = 0
		var plants: int = 0
		var typical: int = 0
		var closest: float = 1.0e9

		for patch_key in carrots:
			var row: Array = carrots[patch_key]
			var kinds: Dictionary = {}

			for a in range(row.size()):
				kinds[row[a][2]] = true
				first_year += 1 if row[a][2] == "wild_carrot_young" else 0

				for b in range(a + 1, row.size()):
					closest = minf(closest, Vector2(float(row[a][0]) - float(row[b][0]), float(row[a][1]) - float(row[b][1])).length())

			plants += row.size()
			both += 1 if kinds.size() == 2 else 0
			typical += 1 if row.size() <= 15 else 0

		print("wild carrot: %d patches, %d plants, %d first-year, %d patches with both kinds, closest pair %.2f m" % [carrots.size(), plants, first_year, both, closest])
		_check(both > 0 and float(first_year) > 0.55 * float(plants) and float(first_year) < 0.85 * float(plants), "wild carrot patches mix fresh carrots and about 30%% gone to seed (%d of %d fresh; Dave 4 Dec 2026)" % [first_year, plants])
		_check(2 * typical >= carrots.size() and closest >= 0.15, "most wild carrot patches are 15 plants or fewer (%d of %d) and no two stand closer than 15 cm (%.2f m)" % [typical, carrots.size(), closest])

	# Thickets (Dave 2026-10-31): shrubs and berry bushes grow in clumps that read as one big bush: nearly all shrubs of the patch species belong to a clump of 4 or more
	# (a clump = same-species shrubs chained within CLUMP_LINK_M of each other, across chunk borders too).
	var points: Array = []   # [x, z, species id]
	var origin_chunk: Vector2i = placer.chunk_of(53301.0, 68427.0)

	for cj in range(-1, 2):
		for ci in range(-1, 2):
			var made: Dictionary = placer.chunk_items(Vector2i(origin_chunk.x + ci, origin_chunk.y + cj))

			for n in range(made["ids"].size()):
				var sp: Dictionary = placer.species_of(made["ids"][n])

				if int(sp["kind"]) == PlacerScript.KIND_SHRUB and not sp.has("stand") and sp.has("patch"):
					points.append([(made["positions"][n] as Vector3).x, (made["positions"][n] as Vector3).z, int(sp["id"])])

	var link: float = 2.6
	var parent: PackedInt32Array = PackedInt32Array()
	parent.resize(points.size())
	var grid: Dictionary = {}

	for n in range(points.size()):
		parent[n] = n
		var cell: Vector3i = Vector3i(int(floor(points[n][0] / link)), int(floor(points[n][1] / link)), points[n][2])

		if not grid.has(cell):
			grid[cell] = []

		(grid[cell] as Array).append(n)

	for cell in grid:
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var other: Vector3i = Vector3i(cell.x + dx, cell.y + dz, cell.z)

				if not grid.has(other):
					continue

				for a in grid[cell]:
					for b in grid[other]:
						if a < b and Vector2(points[a][0] - points[b][0], points[a][1] - points[b][1]).length() <= link:
							var ra: int = a

							while parent[ra] != ra:
								ra = parent[ra]

							var rb: int = b

							while parent[rb] != rb:
								rb = parent[rb]

							if ra != rb:
								parent[maxi(ra, rb)] = mini(ra, rb)

	var sizes: Dictionary = {}
	var species_of_root: Dictionary = {}
	var single_species: Dictionary = {}

	for n in range(points.size()):
		var root_n: int = n

		while parent[root_n] != root_n:
			root_n = parent[root_n]

		sizes[root_n] = int(sizes.get(root_n, 0)) + 1
		species_of_root[root_n] = points[n][2]

	var clumped: int = 0
	var singles: int = 0
	var histogram: Dictionary = {}

	for root_n in sizes:
		var size: int = int(sizes[root_n])
		var bucket: int = mini(size, 12)
		histogram[bucket] = int(histogram.get(bucket, 0)) + 1
		clumped += size if size >= 4 else 0
		singles += 1 if size == 1 else 0

		if size == 1:
			single_species[int(species_of_root.get(root_n, -1))] = int(single_species.get(int(species_of_root.get(root_n, -1)), 0)) + 1

	var single_names: Dictionary = {}

	for sid in single_species:
		single_names[str(placer.species_by_id(int(sid)).get("name", sid))] = single_species[sid]

	print("singles by species ", single_names)
	print("thicket histogram (clump size, 12 = 12 or more: clumps) %s; %d shrubs in %d clumps" % [str(histogram), points.size(), sizes.size()])
	# Re-pinned 88 -> 87 (Sonny, 9 Nov 2026, the ws580v record tiles, #799; coordinator's call). The floor was set on the rule-baked land of 31 Oct.
	# On the record tiles this window measured 87.5 to 88.0 percent of 6,771 shrubs (printed "88" at no decimals; the line now prints one).
	# The cause is the land, not the clump rule: the record's moisture puts more of the window inside the ranges of the
	# moisture-limited thicket species (wild rose up to 220, blackthorn and hawthorn up to 230), and more of their ground sits on the
	# range's edge, where a patch loses the plants on the far side (8 m moisture cells beside one out of range: wild rose 5.4 -> 7.9 percent,
	# blackthorn and hawthorn 4.8 -> 6.1, honeyspindle 7.3 -> 11.0, sunberry 6.8 -> 12.5). Slope (p90 37 -> 26 degrees) and poor soil (32 percent both) did not get worse.
	_check(points.size() > 100 and float(clumped) / float(points.size()) >= 0.87, "about 90 percent (at least 87) of the shrubs stand in clumps of 4 or more (%.1f percent: %d of %d)" % [100.0 * float(clumped) / float(maxi(points.size(), 1)), clumped, points.size()])
	_check(float(singles) / float(maxi(points.size(), 1)) <= 0.05, "isolated single shrubs are at most 5 percent (%.1f percent)" % (100.0 * float(singles) / float(maxi(points.size(), 1))))
	# The starter orchard by the spawn is gone (9 Nov 2026: nothing is placed from the spawn), and its check with it (proposed_removals/REMOVALS.md).
	# Wild fruit groves in its place (docs/design/no_spawn_placement_design.md 1): the four summer varieties grow in small stands as well as
	# scattered. Over a 24 x 24 chunk window of the starter tile (trees only), each has at least one grove of 4 or more trees.
	_check_fruit_groves(placer)

	# Zero-model guard: rows flagged "future" (fig, olive, pomegranate, mango, orange, lemon: models by Kathleen) are never placed.
	var future_names: Array = []
	var placed_future: Array = []

	for row in tables.get_entries("flora"):
		if row.get("future", false):
			future_names.append(str(row["name"]))

			if not placer.species_by_id(int(row["id"])).is_empty():
				placed_future.append(str(row["name"]))

	_check(future_names.size() >= 6 and placed_future.is_empty(), "future fruit trees (%d) are never placed %s" % [future_names.size(), str(placed_future)])
	# Young conifers come in nurseries or beside a grown tree, never one by one in the middle of a meadow (Dave 2026-10-31).
	var young: Array = []
	var grown: Array = []
	var spawn_xz: Vector2 = Vector2(53296.0, 68080.0)   # only a fixed sample area of the starter tile: the old spawn (x 53296, z 68080), kept when the spawn moved to the starter town (20 Nov 2026)
	var spawn_chunk: Vector2i = placer.chunk_of(spawn_xz.x, spawn_xz.y)

	for dz in range(-2, 3):
		for dx in range(-2, 3):
			# Trees only: the trees are the full chunk's but for any beside a bush-covered spring (chunk_items), the same counts here on 15 Nov
			# 2026 (14687 young, 10 lonely both ways, at the 7 x 7 sample), and only trees are counted; the full chunks cost 61 s of this test on David4, trees only 27 s (flora_profile.gd, 15 Nov 2026).
			var made: Dictionary = placer.chunk_items(Vector2i(spawn_chunk.x + dx, spawn_chunk.y + dz), true)

			for n in range(made["ids"].size()):
				var sp: Dictionary = placer.species_of(made["ids"][n])

				if int(sp["kind"]) != PlacerScript.KIND_TREE:
					continue

				var at: Vector3 = made["positions"][n]
				var h: float = float(made["heights"][n])

				if h >= 8.0:
					grown.append(Vector2(at.x, at.z))
				elif h < 4.0 and str(sp["shape"]) == "conifer" and absi(dx) <= 1 and absi(dz) <= 1:
					young.append(Vector2(at.x, at.z))

	var lonely: int = 0

	for q in young:
		if placer._nursery_at(q.x, q.y):
			continue

		var has_parent: bool = false

		for g in grown:
			if g.distance_to(q) < 22.0:
				has_parent = true
				break

		if not has_parent:
			lonely += 1

	print("young conifers near the spawn: %d, lonely (no nursery, no grown tree within 22 m): %d" % [young.size(), lonely])
	_check(young.size() > 100, "the sample holds young conifers (%d)" % young.size())
	_check(lonely * 50 <= young.size(), "at most 2 percent of young conifers stand alone in open ground (a parent crown across a chunk edge is not seen) (%d of %d)" % [lonely, young.size()])
	print("Test done: %d fail" % failures)
	quit(1 if failures > 0 else 0)


# Groves of the four summer fruit varieties: stand trees (item number STAND_BASE and up) of a species, joined when within 20 m of each other.
func _check_fruit_groves(placer) -> void:
	var groves: Dictionary = {"apple_early": [], "apple_summer": [], "pear_summer": [], "sour_cherry": []}
	var trees: Dictionary = {"apple_early": [], "apple_summer": [], "pear_summer": [], "sour_cherry": []}
	var corner: Vector2i = placer.chunk_of(3.0 * 15360.0 + 2000.0, 4.0 * 15360.0 + 2000.0)
	# Stand trees grow only inside their species' stand circles (FloraPlacer._groves_near with the stand rule; the placer widens each circle
	# by 1.15 for its ragged edge), so only the window's chunks that such a circle touches are placed: the same stand trees as placing all
	# 576 chunks (which took 107 s of this test on David4 and timed it out on Dave's PC; flora_profile.gd, 15 Nov 2026). A species with
	# montane cells (also stand numbers, outside the circles) would need the whole window, so then every chunk is placed.
	var wanted: Dictionary = {}   # chunk -> true
	var whole: bool = false

	for kind_name in trees:
		var item: Dictionary = {}

		for sp in placer._by_id.values():
			if str(sp["name"]) == kind_name:
				item = sp

		whole = whole or item.is_empty() or not item.has("stand") or bool(item.get("montane", false))

		if whole:
			break

		for cz in range(24):
			for cx in range(24):
				var chunk: Vector2i = Vector2i(corner.x + cx, corner.y + cz)

				for st in placer._groves_near(item, item["stand"], placer._stand_seed, int(item["id"]), placer.chunk_origin(chunk)):
					var r: float = float(st[1]) * 1.15
					var low: Vector2i = placer.chunk_of((st[0] as Vector2).x - r, (st[0] as Vector2).y - r)
					var high: Vector2i = placer.chunk_of((st[0] as Vector2).x + r, (st[0] as Vector2).y + r)

					for tz in range(maxi(low.y, corner.y), mini(high.y, corner.y + 23) + 1):
						for tx in range(maxi(low.x, corner.x), mini(high.x, corner.x + 23) + 1):
							wanted[Vector2i(tx, tz)] = true

	print("fruit grove window: %s of 576 chunks placed" % ("all" if whole else str(wanted.size())))

	for cz in range(24):
		for cx in range(24):
			if not whole and not wanted.has(Vector2i(corner.x + cx, corner.y + cz)):
				continue

			var held: Dictionary = placer.chunk_items(Vector2i(corner.x + cx, corner.y + cz), true)

			for n in range(held["ids"].size()):
				var kind_name: String = str(placer.species_of(held["ids"][n]).get("name", ""))

				if trees.has(kind_name) and (int(held["ids"][n]) & 0xffff) >= PlacerScript.STAND_BASE:
					trees[kind_name].append(Vector2((held["positions"][n] as Vector3).x, (held["positions"][n] as Vector3).z))

	for kind_name in trees:
		var left: Array = (trees[kind_name] as Array).duplicate()

		while not left.is_empty():
			var group: Array = [left.pop_back()]
			var grew: bool = true

			while grew:
				grew = false

				for k in range(left.size() - 1, -1, -1):
					for g in group:
						if (left[k] as Vector2).distance_to(g) <= 20.0:
							group.append(left[k])
							left.remove_at(k)
							grew = true
							break

			if group.size() >= 4:
				# The near_orchard hint (server_items.gd: four or more fruit trees within 25 m of the player): the most of this grove within 25 m of one of its trees.
				var most: int = 0

				for g in group:
					var within: int = 0

					for other in group:
						if (other as Vector2).distance_to(g) <= 25.0:
							within += 1

					most = maxi(most, within)

				groves[kind_name].append(most)

	print("fruit groves (4 or more trees; the most within 25 m of one tree) in the window: %s" % str(groves))
	var drops: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/drops.json"))
	var fruit: Dictionary = (drops as Dictionary).get("fruit_tree", {}) if typeof(drops) == TYPE_DICTIONARY else {}

	for kind_name in groves:
		_check(not (groves[kind_name] as Array).is_empty(), "%s grows in at least one wild grove of 4 or more trees (%s)" % [kind_name, str(groves[kind_name])])
		_check(fruit.has(kind_name) and (groves[kind_name] as Array).any(func(best): return int(best) >= 4), "standing in a %s grove sets off the near_orchard hint (a fruit_tree in drops.json, 4 or more within 25 m)" % kind_name)

