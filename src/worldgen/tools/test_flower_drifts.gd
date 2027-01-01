extends SceneTree

# Flower drifts (W6, WORLD_LOOKS_PLAN.md 4.5; coordinator 1 Jan 2027). Drift plants are real plants of the patch wildflowers with a harvest row,
# so each is picked, stored and regrown as any other (Dave 1 Jan 2027: visible plants pick and vanish). This test checks:
#   1. Old worlds stay right: with drifts on, every other item keeps its id, position, height, yaw and order; the drift plants come after them.
#   2. Drift numbers are free: no other plant of a drift species has a number below DRIFT_END; no drift species is a bank shrub or spring cover.
#   3. One species per drift; a drift grows within 150 m of the starter camp.
#   4. A drift plant gives its drift count (1) and a patch plant keeps its count (GatherRules); both sides use the same DRIFT_END.
#   5. The bank clump rule keeps drift plants numbered in the bank range, in clumps of any size.
# A client on the previous build gets each chunk's placed list from the server (ServerFlora.chunk_bytes): drift plants are plants of known
# species, drawn and picked as any wildflower, so there is nothing new for it to refuse (no check needed here).
#   godot --headless --path . --script res://src/worldgen/tools/test_flower_drifts.gd

const GeneratorScript := preload("res://src/worldgen/runtime/terrain_generator.gd")
const WorldSettingsScript := preload("res://src/worldgen/settings/world_settings.gd")
const TileHeightScript := preload("res://src/worldgen/tile/tile_height.gd")
const TableSetScript := preload("res://src/worldgen/tables/table_set.gd")
const PlacerScript := preload("res://src/worldgen/runtime/flora_placer.gd")
const GatherRules := preload("res://src/shared/gather_rules.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var errors: Array = []
	var settings = WorldSettingsScript.load_from_file("res://worlds/base_world/world.json", errors)
	var rules: Dictionary = TileHeightScript.load_rules("res://worlds/base_world/plan/tile_rules.json", errors)
	var tables = TableSetScript.new()
	errors.append_array(tables.load_directory())
	var generator = GeneratorScript.new()
	generator.setup(settings, rules, tables, "res://worlds/base_world/tiles")
	var placer = PlacerScript.new()
	placer.setup(generator, tables, rules)
	var drift_ids: Dictionary = {}

	for item in placer._drift_species:
		drift_ids[int(item["id"])] = str(item["name"])

	check(drift_ids.size() >= 3, "the flora table gives drift species (%s)" % ", ".join(drift_ids.values()))
	check(GatherRules.DRIFT_END == PlacerScript.DRIFT_END, "gather_rules DRIFT_END (%d) is the placer's (%d)" % [GatherRules.DRIFT_END, PlacerScript.DRIFT_END])
	var per_row: int = int(ceil(placer.chunk_m / PlacerScript.DRIFT_SPACING_M))
	check(per_row * per_row <= PlacerScript.DRIFT_END, "a chunk's drift grid (%d numbers) fits below DRIFT_END" % (per_row * per_row))
	var bank_ok: bool = true

	for row in placer._riparian.get("chosen", []):
		bank_ok = bank_ok and not drift_ids.has(int(row[0]["id"]))

	for item in placer._cover.get("species", []):
		bank_ok = bank_ok and not drift_ids.has(int(item["id"]))

	check(bank_ok, "no drift species is a bank shrub or spring cover (their numbers are below DRIFT_END)")
	var kinds_ok: bool = true

	for item in placer._drift_species:
		kinds_ok = kinds_ok and int(item["kind"]) == PlacerScript.KIND_PLANT and item.has("patch")

	check(kinds_ok, "every drift species is a small patch plant (no room taken, no main grid numbers)")
	check(not placer._drift_spawn.is_empty(), "the starter camp has a drift spot")

	if not placer._drift_spawn.is_empty():
		print("drift spawn: x %.0f z %.0f radius %.0f species %s" % [placer._drift_spawn[0].x, placer._drift_spawn[0].y, placer._drift_spawn[1], drift_ids.get(int(placer._drift_spawn[2]), "?")])   # for the lane's look_rig --at
	var camp: Vector2 = placer._trodden[0] if not placer._trodden.is_empty() else Vector2.ZERO
	# The starter camp, its drift, open grass west of the town, the woods round it, and the oak wood south of it.
	var spots: Array = [camp, placer._drift_spawn[0] if not placer._drift_spawn.is_empty() else camp, Vector2(58075.0, 71128.0),
		Vector2(56200.0, 67040.0), Vector2(58018.0, 71431.0), Vector2(50330.0, 69091.0)]
	var chunks: Dictionary = {}

	for at in spots:
		for dz in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				chunks[placer.chunk_of(at.x + dx * placer.chunk_m, at.y + dz * placer.chunk_m)] = true

	var same_all: bool = true
	var after_all: bool = true
	var numbers_ok: bool = true
	var free_ok: bool = true
	var unique_ok: bool = true
	var drift_total: int = 0
	var in_bank_range: int = 0   # drift plants numbered where bank shrubs are (RIPARIAN_BASE..SPRING_BASE): the bank clump rule must not drop them
	var small_clumps: int = 0    # of those, plants in a would-be clump (the bank rule's species << 16 | spot) of under RIPARIAN_CLUMP_MIN: kept only by the guard
	var near_camp: int = 0
	var species_at: Dictionary = {}   # Vector2i(x / 3 m, z / 3 m) -> species: one species per spot, so circles of two species never mix
	var mixed: int = 0

	for chunk in chunks:
		placer.drifts_on = false
		var before: Dictionary = placer.chunk_items(chunk)
		placer.drifts_on = true
		var after: Dictionary = placer.chunk_items(chunk)
		var n_before: int = (before["ids"] as PackedInt32Array).size()
		var n_after: int = (after["ids"] as PackedInt32Array).size()

		for n in range(n_before):
			var id: int = before["ids"][n]

			if drift_ids.has(id >> 16) and (id & 0xFFFF) < PlacerScript.DRIFT_END:
				free_ok = false

			if n >= n_after or after["ids"][n] != id or after["positions"][n] != before["positions"][n] or after["heights"][n] != before["heights"][n] or after["yaws"][n] != before["yaws"][n]:
				same_all = false

		var seen: Dictionary = {}
		var clumps: Dictionary = {}   # would-be bank clump -> drift plants kept in it

		for n in range(n_before, n_after):
			var id: int = after["ids"][n]
			drift_total += 1

			if not drift_ids.has(id >> 16):
				after_all = false

			if not PlacerScript.is_drift_number(id & 0xFFFF):
				numbers_ok = false

			if (id & 0xFFFF) >= PlacerScript.RIPARIAN_BASE and (id & 0xFFFF) < PlacerScript.SPRING_BASE:
				in_bank_range += 1
				@warning_ignore("integer_division")
				var clump: int = (id & ~0xFFFF) | (((id & 0xFFFF) - PlacerScript.RIPARIAN_BASE) / PlacerScript.RIPARIAN_CLUMP_MAX)
				clumps[clump] = int(clumps.get(clump, 0)) + 1

			if seen.has(id):
				unique_ok = false

			seen[id] = true
			var p: Vector3 = after["positions"][n]

			if Vector2(p.x, p.z).distance_to(camp) < 150.0:
				near_camp += 1

			var key: Vector2i = Vector2i(int(floor(p.x / 3.0)), int(floor(p.z / 3.0)))

			if species_at.has(key) and species_at[key] != id >> 16:
				mixed += 1

			species_at[key] = id >> 16

		for clump in clumps:
			if int(clumps[clump]) < PlacerScript.RIPARIAN_CLUMP_MIN:
				small_clumps += int(clumps[clump])

	check(small_clumps > 0, "drift plants in would-be bank clumps of under %d are kept (%d plants; without the guard the bank rule drops them)" % [PlacerScript.RIPARIAN_CLUMP_MIN, small_clumps])
	check(same_all, "with drifts on, every other item keeps its id, position, height, yaw and place in the list (%d chunks)" % chunks.size())
	check(after_all, "every added item is a drift species plant, after all other items")
	check(numbers_ok and unique_ok, "drift plant numbers are below DRIFT_END and never repeat in a chunk")
	check(free_ok, "no other plant of a drift species has a number below DRIFT_END (the numbers are free)")
	check(drift_total > 0, "drift plants grow (%d in %d chunks)" % [drift_total, chunks.size()])
	check(in_bank_range > 0, "drift plants numbered in the bank shrub range are kept (%d; the bank clump rule skips drift species)" % in_bank_range)
	check(near_camp >= 40, "a drift grows within 150 m of the starter camp (%d plants)" % near_camp)
	check(mixed * 20 <= drift_total, "drifts keep one species each (%d of %d plants share a 3 m spot with another species; only where two circles touch)" % [mixed, drift_total])
	# The pick: a drift plant gives its drift count; a patch plant of the same species keeps its harvest count.
	var yarrow: Dictionary = {}

	for entry in tables.get_entries("flora"):
		if str(entry.get("name", "")) == "yarrow":
			yarrow = entry

	# The server reads the flora key's item id (species << 16 | number: src/client/harvest.gd), so the checks use whole ids.
	var yid: int = int(yarrow.get("id", 57)) << 16
	check(GatherRules.drift_plant(yarrow, yid | 5) and GatherRules.drift_plant(yarrow, yid | 20000) and not GatherRules.drift_plant(yarrow, yid | (PlacerScript.STAND_BASE + 3)), "a yarrow drift id is a drift plant (numbers 5 and 20000); a yarrow patch id is not")
	check(GatherRules.drift_count(yarrow, yid | 5, 12) == 1 and GatherRules.drift_count(yarrow, yid | (PlacerScript.STAND_BASE + 3), 12) == 12, "a drift plant gives 1; a patch plant keeps its count (12)")
	check(not GatherRules.drift_plant({"name": "bramble"}, 5), "a species with no drift block has no drift plants")
	_check_town_gatherer(tables)
	print("test_flower_drifts: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# The town gatherer on the real server (as test_forage_finder): a wild thyme drift plant beside it and a patch plant farther off. It walks on to
# the patch plant (a drift flower gives 1 a pick); the patch pick keeps its full count. A drift plant it is sent to still gives 1 and no seeds.
func _check_town_gatherer(tables) -> void:
	var thyme_id: int = -1

	for entry in tables.get_entries("flora"):
		if str(entry.get("name", "")) == "wild_thyme":
			thyme_id = int(entry["id"])

	var dir: String = "user://test_flower_drifts"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_carry = func(_p, _id): pass
	items.send_notice = func(_p, _text): pass
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return 5000.0
	items.setup(ItemTableScript.load_default(), dir)
	items.season_now = func(): return "summer"
	var c := Vector2i(0, 0)
	var drift_id: int = (thyme_id << 16) | 300
	var patch_id: int = (thyme_id << 16) | (PlacerScript.STAND_BASE + 7)
	var plants: Array = [[c, drift_id, Vector3(3.0, 10.0, 0.0), "wild_thyme"], [c, patch_id, Vector3(20.0, 10.0, 0.0), "wild_thyme"]]
	items.plants_near = func(names: Array, point: Vector3, r: float) -> Array:
		return plants.filter(func(p): return names.has(p[3]) and Vector2(p[2].x - point.x, p[2].z - point.z).length() <= r)
	items.strip_plant = func(_chunk: Vector2i, _id: int) -> void: pass
	var foods: Array = ["thyme"]
	var found: Dictionary = items.crew_forage_find(Vector3.ZERO, 50.0, foods)
	check(int((found.get("plant", [c, -1]) as Array)[1]) == patch_id, "the town gatherer passes the near drift plant and picks the patch plant (%s)" % str(found.get("key", "none")))
	var got: Array = items.crew_forage_take(found, foods) if not found.is_empty() else []
	check(got.size() == 2 and str(got[0]) == "thyme" and int(got[1]) > 1, "the patch plant gives its full count (%s)" % str(got))
	var sent: Dictionary = {"pos": plants[0][2], "plant": [c, drift_id], "name": "wild_thyme", "d": 3.0, "key": "%d,%d,%d" % [c.x, c.y, drift_id], "h": -1.0}
	var one: Array = items.crew_forage_take(sent, foods)
	check(one.size() == 2 and int(one[1]) == 1, "a drift plant picked by the town gives 1 (%s)" % str(one))
