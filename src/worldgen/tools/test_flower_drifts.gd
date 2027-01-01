extends SceneTree

# Flower drifts (W6, WORLD_LOOKS_PLAN.md 4.5; coordinator 1 Jan 2027). Drift plants are real plants of the patch wildflowers with a harvest row,
# so each is picked, stored and regrown as any other (Dave 1 Jan 2027: visible plants pick and vanish). This test checks:
#   1. Old worlds stay right: with drifts on, every other item keeps its id, position, height, yaw and order; the drift plants come after them.
#   2. Drift numbers are free: no other plant of a drift species has a number below DRIFT_END; no drift species is a bank shrub or spring cover.
#   3. One species per drift; a drift grows within 150 m of the starter camp.
#   4. A drift plant gives its drift count (1) and a patch plant keeps its count (GatherRules); both sides use the same DRIFT_END.
#   5. A client on the previous build places exactly the items of drifts_on = false, so it draws no drift plant and none of its ids move.
#   godot --headless --path . --script res://src/worldgen/tools/test_flower_drifts.gd

const GeneratorScript := preload("res://src/worldgen/runtime/terrain_generator.gd")
const WorldSettingsScript := preload("res://src/worldgen/settings/world_settings.gd")
const TileHeightScript := preload("res://src/worldgen/tile/tile_height.gd")
const TableSetScript := preload("res://src/worldgen/tables/table_set.gd")
const PlacerScript := preload("res://src/worldgen/runtime/flora_placer.gd")
const GatherRules := preload("res://src/shared/gather_rules.gd")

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

		for n in range(n_before, n_after):
			var id: int = after["ids"][n]
			drift_total += 1

			if not drift_ids.has(id >> 16):
				after_all = false

			if not PlacerScript.is_drift_number(id & 0xFFFF):
				numbers_ok = false

			if (id & 0xFFFF) >= PlacerScript.RIPARIAN_BASE and (id & 0xFFFF) < PlacerScript.SPRING_BASE:
				in_bank_range += 1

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

	check(GatherRules.drift_plant(yarrow, 5) and not GatherRules.drift_plant(yarrow, PlacerScript.STAND_BASE + 3), "a yarrow drift number is a drift plant; a yarrow patch number is not")
	check(GatherRules.drift_count(yarrow, 5, 3) == 1 and GatherRules.drift_count(yarrow, PlacerScript.STAND_BASE + 3, 3) == 3, "a drift plant gives 1; a patch plant keeps its count (3)")
	check(not GatherRules.drift_plant({"name": "bramble"}, 5), "a species with no drift block has no drift plants")
	print("test_flower_drifts: %d failures" % failures)
	quit(1 if failures > 0 else 0)
