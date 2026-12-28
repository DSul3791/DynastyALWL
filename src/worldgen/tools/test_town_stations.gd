extends SceneTree

# A site-made part needs its player station (R-NPC-SAME-RULES; NPC_SAME_RULES_AUDIT.md 28 Dec in the project files; src/stream/town_stations.gd):
# town.json part_station, ServerTown._build_make's gate.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_stations.gd

const TownScript := preload("res://src/stream/server_town.gd")
const TownStations := preload("res://src/stream/town_stations.gd")
const DIR := "user://test_town_stations"

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var town = TownScript.new()
	town.game_seconds = func(): return 200.0 * 86400.0 + 9.0 * 3600.0
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	var t: Dictionary = {"id": "ps", "staff": [], "jobs": [], "works": [], "log": [], "yard": {}}
	var job: Dictionary = {"id": "ps_job", "kind": "build", "site": 1, "stock": {}, "spare": {}}

	# 1. Nails and hinges: the forge (the town smithy); hardwood boards: the sawyers only.
	for part in ["copper_nails", "bronze_nails", "bronze_hinges"]:
		check(TownStations.station_of(town, part) == "forge" and not TownStations.ok(town, t, part), "%s needs the forge: no smithy, none at the site" % part)
		check(town._build_make(t, job, part, 0) == 0, "%s: the site workers make none without the smithy" % part)

	t["works"] = ["blacksmith"]
	check(TownStations.ok(town, t, "copper_nails"), "the smithy stands: the forge is there (the smith makes them, _smith_makes)")
	t["works"] = ["sawmill"]
	check(not TownStations.ok(town, t, "hardwood_board") and town._build_make(t, job, "hardwood_board", 0) == 0, "hardwood boards: never at the site, even with a sawmill (the sawyers saw them)")
	check((town.cfg.get("make_parts", []) as Array).has("hardwood_board"), "make_parts keeps the boards, so their hardwood logs are kept and counted")
	check(TownStations.ok(town, t, "mortar") and TownStations.ok(town, t, "twine"), "hand recipes (mortar, twine) need no station")
	t["works"] = []

	# 2. The workbench parts: made only once the town's Workbench stands (a station by the yard smithy).
	for part in ["wooden_cart_wheel", "axle", "wooden_pin", "cobblestone", "cut_stone_block", "stone_shingle"]:
		check(TownStations.station_of(town, part) == "workbench" and town._build_make(t, job, part, 0) == 0, "%s: no workbench, none made at the site" % part)

	t["works"] = ["blacksmith", "workbench"]
	check(TownStations.ok(town, t, "wooden_pin") and TownStations.ok(town, t, "axle"), "the workbench stands: its parts may be made")
	check(TownScript.STATIONS.has("workbench") and str(town.cfg["works"]["workbench"].get("near", "")) == "blacksmith" and int(town.cfg["works"]["workbench"].get("bp_n", 0)) == 33,
		"Pax lays the Wooden - Workbench (blueprint 33) by the yard smithy, as the smelter")
	t["works"] = []

	# 3. Bricks and the farmer's clay pots: a campfire (the town camp's fire) or the kiln.
	for part in ["brick", "clay_pot"]:
		check(TownStations.station_of(town, part) == "fire" and not TownStations.ok(town, t, part) and town._build_make(t, job, part, 0) == 0, "%s: no fire yet, none made" % part)

	t["camp"] = {"state": "built"}
	check(TownStations.ok(town, t, "brick") and TownStations.ok(town, t, "clay_pot"), "the town camp stands: its fire bakes them")
	t.erase("camp")
	t["works"] = ["kiln"]
	check(TownStations.ok(town, t, "brick"), "or the kiln")
	t["works"] = []

	# 4. Bronze: the smelter (player recipe bronze_ingot, station smelter), at the site and for the smith.
	t["works"] = ["blacksmith"]
	check(TownStations.station_of(town, "bronze_ingot") == "smelter" and town._build_make(t, job, "bronze_ingot", 0) == 0 and not town._smith_makes(t, "bronze_ingot"),
		"bronze: no smelter, neither the site nor the smith at his forge makes it")
	check(town._smith_makes(t, "copper_nails"), "the smith still makes the nails at his forge")
	t["works"] = ["blacksmith", "smelter"]
	check(town._smith_makes(t, "bronze_ingot"), "the smelter stands by his forge: the smith makes bronze there")
	t["works"] = []

	# 5. Iron bands: the player recipe needs a brick forge (the Improved smithy); no camp vendor sells them. The smith makes them there.
	t["works"] = ["blacksmith", "smelter", "workbench"]
	check(TownStations.station_of(town, "iron_band") == "brick_forge" and town._build_make(t, job, "iron_band", 0) == 0 and not town._smith_makes(t, "iron_band"),
		"iron bands: not at the stone forge, not at the site, before the Improved smithy")
	t["works"] = ["blacksmith", "blacksmithy"]
	check(town._smith_makes(t, "iron_band"), "the Improved smithy stands: the smith makes the bands at its brick forge")
	t["works"] = []

	quit(1 if failures > 0 else 0)
