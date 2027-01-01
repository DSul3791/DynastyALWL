extends SceneTree

# Town buildings: structure first, fittings after (town_fit.gd; Dave 1 Jan 2027: "buildings should prioritize getting the foundations, walls,
# ceilings, stairs, roofs then doors, windows, chairs etc"). A smith's part counts as made in town only when its goods have a source (live
# 16460: the hall waited 20 days for one metal window).
#   godot --headless --path . --script res://src/worldgen/tools/test_town_fit.gd

const Fit := preload("res://src/stream/town_fit.gd")

var failures: int = 0


class FakeItems:
	extends RefCounted
	var kinds: Dictionary = {}

	func crew_item_kind(id: int) -> String:
		return str(kinds.get(id, ""))


class FakeTrade:
	extends RefCounted
	var stocked: Array = []

	func town_item_stocked(item: String) -> bool:
		return stocked.has(item)


class FakeTown:
	extends RefCounted
	var cfg: Dictionary = {"fit_later": ["metal_window"], "free_goods": [], "works": {"town_hall": {"plan": "res://data/plans/hall.json", "layer_m": 1.0}}}
	var items := FakeItems.new()
	var trade := FakeTrade.new()
	var smith: Array = []
	var makes: Array = []
	var yard: Dictionary = {}
	var recipes: Dictionary = {"metal_window": {"needs": [["iron_ingot", 1], ["glass_pane", 2]], "gives": 1}, "hinges": {"needs": [["iron_ingot", 1]], "gives": 20}}
	var logs: Array = []
	var _dirty: bool   # read from outside, as ServerTown._dirty: set in _init, or Godot warns UNUSED_PRIVATE_CLASS_VARIABLE (Lane B 7b519d54)

	func _init() -> void:
		_dirty = false

	func _smith_makes(_t: Dictionary, item: String) -> bool:
		return smith.has(item)

	func _town_makes(_t: Dictionary, item: String) -> bool:
		return smith.has(item) or makes.has(item)

	func _part_recipe(item: String) -> Dictionary:
		return recipes.get(item, {})

	func _yard_count(_t: Dictionary, item: String) -> int:
		return int(yard.get(item, 0))

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)

	static func _next_site(job: Dictionary, r: Array) -> void:
		job["site"] = int(r[0])
		job["at"] = [float(r[1]), float(r[2])]
		job["y"] = float(r[3]) if r.size() > 3 else 0.0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	# Which pieces are fittings (blueprints.json): door leaves, metal windows, shutters, lights, furniture; frames and walls are structure.
	check(Fit.fitting("rustic_door") and Fit.fitting("metal_window_2x4") and Fit.fitting("window_shutters") and Fit.fitting("wooden_hanging_lantern"), "door leaves, metal windows, shutters and lanterns are fittings")
	check(not Fit.fitting("wall_section") and not Fit.fitting("log_doorway") and not Fit.fitting("log_window") and not Fit.fitting(""), "walls, doorways and window frames are structure")
	# Sort: structure first, then fittings; each from the ground up, at one height in the plan's order.
	var pieces: Array = [{"bp": 467}, {"bp": 1}, {"bp": 276}, {"bp": 1}]   # metal window, wall, door, wall
	var sites: Array = [[10, 0.0, 0.0, 0.0, 0], [11, 0.0, 0.0, 0.0, 1], [12, 0.0, 0.0, 0.0, 2], [13, 0.0, 0.0, 3.0, 3]]
	Fit.sort_sites(sites, pieces)
	check(sites.map(func(r): return int(r[0])) == [11, 13, 10, 12], "the walls (ground, then 3 m) go before the window and the door (%s)" % str(sites.map(func(r): return int(r[0]))))
	# A fitting that waits goes to the back while structure is left.
	var town := FakeTown.new()
	town.items.kinds = {1: "metal_window_2x4", 2: "wall_section", 3: "rustic_door"}
	var t: Dictionary = {"id": "ft", "works": ["camp"], "town_hall": {"state": "build"}}
	var job: Dictionary = {"id": "ft_hall", "works": "town_hall", "name": "the town hall", "site": 1, "at": [1.0, 1.0], "y": 0.0, "sites": [[2, 2.0, 2.0, 0.0], [3, 3.0, 3.0, 0.0]], "waiting": []}
	var camp_job: Dictionary = {"id": "ft_camp", "works": "camp", "site": 1, "at": [1.0, 1.0], "sites": [[2, 2.0, 2.0, 0.0]], "waiting": []}
	check(not Fit.wait_fit(town, t, camp_job, 1) and int(camp_job["site"]) == 1, "an order with no plan (the camp) keeps its own rules")
	check(not Fit.fitting("straw_bed") and not Fit.fitting("rough_bed"), "beds go in with the structure: they are the building's use")
	check(Fit.wait_fit(town, t, job, 1) and int(job["site"]) == 2 and int((job["sites"] as Array).back()[0]) == 1 and not (t["works"] as Array).has("town_hall"),
		"the window waits: it goes to the back and the wall goes on; the hall does not stand yet")
	check(not Fit.wait_fit(town, t, job, 2), "a wall that waits goes round the layer rule as before")
	var layer_job: Dictionary = {"id": "ft_layer", "works": "town_hall", "site": 1, "at": [1.0, 1.0], "y": 0.0, "sites": [[4, 4.0, 4.0, 3.0]], "waiting": [[2, 2.0, 2.0, 0.0]]}
	town.items.kinds[4] = "wall_section"
	check(Fit.wait_fit(town, t, layer_job, 1) and int(layer_job["site"]) == 2 and (layer_job["waiting"] as Array).is_empty() and int((layer_job["sites"] as Array).back()[0]) == 1,
		"a wall waits at the ground: the window goes to the back, but no 3 m wall over the waiting one; the waiting wall goes next (%s)" % str(layer_job))
	job["site"] = 3
	job["sites"] = [[1, 1.0, 1.0, 0.0]]
	check(not Fit.wait_fit(town, t, job, 3) and (t["works"] as Array).has("town_hall") and str(t["town_hall"]["state"]) == "built" and str(town.logs.back()).contains("stands"),
		"only fittings left: the hall stands (the next building and its use go on) and the order waits for the door's goods")
	job["waiting"] = [[2, 2.0, 2.0, 0.0]]
	t["works"] = ["camp"]
	t["town_hall"]["state"] = "build"
	check(not Fit.wait_fit(town, t, job, 3) and not (t["works"] as Array).has("town_hall"), "a wall still waiting for goods: the hall does not stand")
	# A smith's part: its goods too.
	town.smith = ["metal_window", "hinges"]
	town.trade.stocked = ["glass_pane", "iron_ingot"]
	check(not Fit.inputs_ok(town, t, "metal_window"), "metal windows (never bought): glass and iron only on a shelf do not count; the window is not made in town")
	town.makes = ["glass_pane", "iron_ingot"]
	check(Fit.inputs_ok(town, t, "metal_window"), "the Improved smelter makes glass and iron: the smith makes the windows")
	town.makes = []
	check(Fit.inputs_ok(town, t, "hinges"), "hinges (bought when short): iron on a shelf counts")
	town.trade.stocked = []
	check(not Fit.inputs_ok(town, t, "hinges"), "no iron anywhere: no hinges")
	town.yard = {"iron_ingot": 3}
	check(Fit.inputs_ok(town, t, "hinges"), "iron on the yard: hinges")
	check(Fit.inputs_ok(town, t, "lumber"), "not a smith's part: as before")
	print("test_town_fit: %d failures" % failures)
	quit(1 if failures > 0 else 0)
