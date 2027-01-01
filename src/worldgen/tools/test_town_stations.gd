extends SceneTree

# A site-made part needs its player station (R-NPC-SAME-RULES; NPC_SAME_RULES_AUDIT.md 28 Dec in the project files; src/stream/town_stations.gd):
# town.json part_station, ServerTown._build_make's gate.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_stations.gd

const TownScript := preload("res://src/stream/server_town.gd")
const TownStations := preload("res://src/stream/town_stations.gd")
const TownBoards := preload("res://src/stream/town_boards.gd")
const DIR := "user://test_town_stations"


class RecipeItems:   # the player recipes _raw_needs reads (server_items.crew_recipe), for the parts these checks use
	func crew_recipe(item: String) -> Dictionary:
		return {"axle": {"needs": [["lumber", 4], ["iron_band", 1]], "gives": 1}, "hardwood_board": {"needs": [["log_oak", 1]], "gives": 4},
			"iron_band": {"needs": [["iron_ingot", 1]], "gives": 2}}.get(item, {})

	func town_item_id(_kind: int) -> String:
		return ""

class IronTrade:   # a trader whose shelf lists iron ingots (Tom buys the smith's goods: town_manager.gd buy_for_builds)
	func town_item_stocked(item: String) -> bool:
		return item == "iron_ingot"


class RefindItems:   # world ids given again at load: site 5 is now 15, site 6 is gone (built or taken down)
	func crew_refind(id: int, kind: String, town_id: String, near: Vector3, _r: float, built: int = -1) -> int:
		if kind != "crate" or town_id != "lo" or built != 0:
			return -1

		return 15 if id == 5 and is_equal_approx(near.x, 1.0) and is_equal_approx(near.z, 2.0) else -1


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
	for part in ["wooden_pin", "cobblestone", "cut_stone_block", "stone_shingle"]:
		check(TownStations.station_of(town, part) == "workbench" and town._build_make(t, job, part, 0) == 0, "%s: no workbench, none made at the site" % part)

	t["works"] = ["blacksmith", "workbench"]
	check(TownStations.ok(town, t, "wooden_pin") and not TownStations.ok(town, t, "axle"), "the workbench stands: its parts may be made, but no axle")
	check(TownScript.STATIONS.has("workbench") and str(town.cfg["works"]["workbench"].get("near", "")) == "blacksmith" and int(town.cfg["works"]["workbench"].get("bp_n", 0)) == 33,
		"Pax lays the Wooden - Workbench (blueprint 33) by the yard smithy, as the smelter")
	t["works"] = []

	# 3. Bricks and the farmer's clay pots: a campfire (the town camp's fire).
	for part in ["brick", "clay_pot"]:
		check(TownStations.station_of(town, part) == "fire" and not TownStations.ok(town, t, part) and town._build_make(t, job, part, 0) == 0, "%s: no fire yet, none made" % part)

	t["camp"] = {"state": "built"}
	check(TownStations.ok(town, t, "brick") and TownStations.ok(town, t, "clay_pot"), "the town camp stands: its fire bakes them")
	t.erase("camp")
	t["works"] = ["kiln"]
	check(not TownStations.ok(town, t, "brick"), "the kiln is no campfire (structures.json): no bricks there")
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

	# 2b. Cart wheels and axles: a workbench of level 2 (recipes.json station_level 2), the Carpenter's bench (structures.json log_workbench).
	for part in ["wooden_cart_wheel", "axle"]:
		check(TownStations.station_of(town, part) == "log_workbench" and town._build_make(t, job, part, 0) == 0, "%s: no Carpenter's bench, none made at the site" % part)

	t["works"] = ["blacksmith", "workbench", "carpenter_bench"]
	check(TownStations.ok(town, t, "axle") and TownStations.ok(town, t, "wooden_cart_wheel") and TownStations.ok(town, t, "wooden_pin"), "the Carpenter's bench stands: wheels and axles too")
	var cb: Dictionary = town.cfg["works"]["carpenter_bench"]
	check(TownScript.STATIONS.has("carpenter_bench") and int(cb.get("bp_n", 0)) == 15 and str(cb.get("near", "")) == "blacksmith" and (cb.get("after_works", []) as Array).has("workbench"),
		"Pax lays the Carpenter's bench (blueprint 15) by the yard smithy once the workbench stands")
	t["works"] = []

	# 6. The Improved smithy comes early (the handcart and wagon need its iron bands): by the yard smithy once it and the smelter stand.
	var bs: Dictionary = town.cfg["works"]["blacksmithy"]
	check(str(bs.get("near", "")) == "blacksmith" and bs.get("after_works", []) == ["blacksmith", "smelter"] and int(bs.get("upgrade_days", 0)) == 3
		and int(town.cfg["build_crews"]["own_crew"].get("blacksmithy", 0)) >= 1 and int(town.cfg["build_crews"]["own_crew"].get("carpenter_bench", 0)) >= 1,
		"the Improved smithy: by the yard smithy after it and the smelter, money check kept; it and the Carpenter's bench have their own hands")

	# Boards: one sawyer saws hardwood at a time while the builds want boards; the others keep sawing lumber (coordinator pick 28 Dec 2026).
	var other_saw: Dictionary = {"id": "ps_saw", "kind": "saw", "state": "open", "hardwood": true}
	var this_saw: Dictionary = {"id": "ps_saw2", "kind": "saw", "state": "open", "hardwood": true}
	t["jobs"] = [other_saw, this_saw]
	check(not TownBoards.go_pile(town, t, this_saw) and not this_saw.has("hardwood") and not this_saw.has("go"), "another sawyer saws boards: this one goes for a softwood log")
	t["jobs"] = []

	# Review xp6pna f40b1d69 must-fix 1: a part whose station the town lacks is not broken down, so the site is left out (no ingots bought
	# for bands the town cannot make); with the station it is. Boards still go to their hardwood logs (the build keep).
	town.items = RecipeItems.new()
	t["works"] = ["blacksmith", "smelter", "workbench"]
	var raw: Dictionary = {}
	town._raw_needs("iron_band", 2, raw, 0, t)
	check(raw.get("iron_band", 0) == 2 and not raw.has("iron_ingot") and town._no_source(t, [["iron_band", 2]]) == "iron_band", "no Improved smithy: a band stays a band; no source, so its site is left out (%s)" % str(raw))
	raw = {}
	town._raw_needs("axle", 1, raw, 0, t)
	check(raw.get("axle", 0) == 1 and not raw.has("lumber"), "no Carpenter's bench: an axle stays an axle (%s)" % str(raw))
	t["works"] = ["blacksmith", "smelter", "workbench", "carpenter_bench"]
	raw = {}
	town._raw_needs("axle", 1, raw, 0, t)
	check(raw.get("lumber", 0) == 4 and raw.get("iron_band", 0) == 1, "with the bench: an axle is 4 lumber and a band (%s)" % str(raw))
	raw = {}
	town._raw_needs("hardwood_board", 8, raw, 0, t)
	check(raw.get("log_oak", 0) == 2 and not raw.has("hardwood_board"), "boards still go to their hardwood logs, so the build keep holds the logs (%s)" % str(raw))
	t["works"] = ["blacksmith", "smelter", "blacksmithy"]
	raw = {}
	town._raw_needs("iron_band", 2, raw, 0, t)
	check(raw.get("iron_band", 0) == 2 and town._no_source(t, [["iron_band", 2]]) == "iron_band", "the Improved smithy stands, but no iron: no trader stocks it, no Improved smelter; still left out (town_fit.gd inputs_ok)")
	town.trade = IronTrade.new()
	check(town._no_source(t, [["iron_band", 2]]) == "", "the Improved smithy stands and a trader stocks iron ingots: the smith makes the bands; a source (%s)" % str(raw))
	town.trade = null
	town.items = null
	t["works"] = []
	check(not TownScript.BuildOrder.sleigh_goods_due(town, {"id": "ps", "sleigh": {"state": "build"}, "jobs": [], "works": []}), "a sleigh site in build: its goods come by its build order, not bought or kept again (review xp6pna f40b1d69)")

	# Review xp6pna d2a4cafe (reopen trace): a site left out for a station waits past restarts; its row keeps its kind and is found again.
	town.items = RefindItems.new()
	var lo: Dictionary = {"id": "lo", "works": ["warehouse"], "warehouse": {"left_out": [[5, 1.0, 2.0, 0.0, "iron_band", "crate"], [6, 3.0, 4.0, 0.0, "iron_band", "crate"], [7, 5.0, 6.0, 0.0, "iron_band"]]}}
	var live: Array = town._left_out_live(lo, "warehouse")
	check(live.map(func(r): return int(r[0])) == [15, 7] and lo["warehouse"]["left_out"] == live, "after a restart: site 5 found again as 15, gone site 6 dropped, an old row kept (%s)" % str(live))
	lo["warehouse"]["left_out"][0][0] = 99
	check(int(town._left_out_live(lo, "warehouse")[0][0]) == 99, "found again once a run, not on every plan tick")
	town.items = null

	quit(1 if failures > 0 else 0)
