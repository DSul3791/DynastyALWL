extends SceneTree

# A new town's first days on a real item server (test audit, 23 Dec 2026, thread "Write tests for untested systems"). test_town proves each step
# with stand-in items; this runs the same steps against server_items.gd, so the world itself must change and no good may come from nothing.
#   1. Stone and sticks: the tools order's worker gathers the world's own loose stones, sticks and plant fibre round the founding stone and
#      drops them on real piles by the fire. Every unit on the piles left the ground (or a plant) first.
#   2. Tools: at the benches the crew makes stone pickaxes from the piles; each pickaxe takes its recipe off the piles.
#   3. Camp: Pax lays the campfire and the log benches as real building sites owned by the town; the camp's build order fills them from the
#      piles and the felled logs, and they stand as the built pieces. A player cannot take a camp pile.
#   4. Road: a road order puts real road patches from its start to its end.
#   5. Yard survey: the yard goes to the circle's edge toward the high ground and never into water; the road to it, the yard's clearing and
#      the haul are ordered; a building by the hall moves the road's start past it (the real survey_blocked).
#   godot --headless --path . --script res://src/worldgen/tools/test_town_founding_items.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TownScript := preload("res://src/stream/server_town.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const DIR := "user://test_town_founding_items"
const DAY := 86400.0
const STONE := Vector2(0.0, 0.0)   # the founding stone

var failures: int = 0
var clock: Array = [100.0 * DAY + 8.0 * 3600.0]
var plants: Dictionary = {}        # fake fibre plants: "x,z" key -> [chunk, id, pos, species, height]
var pulled: int = 0                # fibre plants pulled up by the crew


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


# Every loose good of the world's own scatter: {number: count}.
func scatter(items) -> Dictionary:
	var out: Dictionary = {}

	for id in items._items:
		var it: Dictionary = items._items[id]

		if not it.has("by") and not it.has("struct"):   # the world's own loose goods (a part-taken scatter heap loses its scatter key)
			out[int(it["number"])] = int(out.get(int(it["number"]), 0)) + int(it.get("count", 1))

	return out


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, _t): pass
	items.send_chest = func(_p, _id, _b): pass
	items.send_chest_info = func(_p, _id, _k, _m): pass
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return clock[0]
	items.setup(ItemTableScript.load_default(), DIR)
	items.admin_mode_on = func(_p): return false

	# Fibre plants: a ring of them 20 to 40 m from the stone; pulling one removes it.
	var species: String = ""
	var per_plant: int = 0   # the fibre one plant gives (crew_gather_take: the middle of its drops row)

	for name in items._drops.get("by_species", {}):
		for row in items._drops["by_species"][name]:
			if str(row[0]) == "plant_fibre" and species == "":
				species = str(name)
				per_plant = maxi(1, int(round((float(row[1]) + float(row[2])) * 0.5)))

	for k in 40:
		var at: Vector3 = Vector3(cos(float(k)) * (20.0 + float(k % 5) * 4.0), 10.0, sin(float(k)) * (20.0 + float(k % 5) * 4.0))
		plants["%d" % k] = [Vector2i(0, 0), k, at, species, 0.6]

	items.plants_near = func(names: Array, at: Vector3, r: float) -> Array:
		return plants.values().filter(func(p): return names.has(p[3]) and Vector2(p[2].x - at.x, p[2].z - at.z).length() <= r)
	items.cut_tree = func(_chunk: Vector2i, id: int) -> bool:
		if not plants.has("%d" % id):
			return false

		plants.erase("%d" % id)
		pulled += 1
		return true

	var town = TownScript.new()
	town.game_seconds = func(): return clock[0]
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	town.items = items
	var t: Dictionary = {"id": "town_1", "name": "Town 1", "x": 0.0, "z": 0.0, "radius_m": 200.0, "reserve_m": 1500.0, "centre": {"stone": [STONE.x, STONE.y]},
		"jobs": [], "log": [], "funds_copper": 500, "staff": ["town_1_w1", "town_1_w2", "town_1_w3"], "kit": {}, "hall": {"x": 10.0, "z": 0.0}}
	town.towns.append(t)

	for id in t["staff"]:
		town.staff[id] = {"id": id, "town": "town_1", "role": "worker", "slot": (t["staff"] as Array).find(id), "tools": []}

	# 1. Stone and sticks.
	town._plan_startup(t)
	var tools: Dictionary = {}
	var camp_job: Dictionary = {}

	for job in t["jobs"]:
		if str(job["kind"]) == "tools":
			tools = job
		elif bool(job.get("camp", false)):
			camp_job = job

	check(not tools.is_empty() and not camp_job.is_empty(), "the first days: a tools order and the camp's build order (%s)" % str(t["jobs"].map(func(j): return str(j["kind"]))))
	var sites: Array = [int(camp_job.get("site", 0))] + (camp_job.get("sites", []) as Array).map(func(r): return int(r[0]))
	check(sites.size() == 1 + int(town.cfg["camp"].get("benches", 4)) and sites.all(func(id): return items._items.has(id) and items._items[id]["struct"].has("site") and str(items._items[id]["struct"].get("owner", "")) == "town_1"),
		"the campfire and its benches are real building sites owned by the town (%d)" % sites.size())

	for kind in ["stone", "stick"]:
		while items.crew_gather_find(Vector3(0.0, 10.0, 0.0), 400.0, kind).has("wait"):   # lays the ground's scatter well past the gather reach (a search lays some cells a call)
			pass
	var before: Dictionary = scatter(items)
	var stone_n: int = items.table.number_of("stone")
	var stick_n: int = items.table.number_of("stick")
	check(int(before.get(stone_n, 0)) > 0 and int(before.get(stick_n, 0)) > 0, "the ground holds loose stones and sticks (%s)" % str(before))
	tools["state"] = "claimed"
	tools["workers"] = t["staff"].duplicate()
	var npcs: Dictionary = {}

	for id in t["staff"]:
		npcs[id] = {"id": id, "pos": Vector3(1.0, 10.0, 1.0)}

	var sat: int = 0

	for pass_n in 3000:
		var id: String = str(t["staff"][pass_n % 3])
		town._find_frame = -1   # a new frame each pass (this test runs in one)
		var p: Dictionary = town._tools_hand(t, town.staff[id], npcs[id], tools)

		if p.has("goal"):
			npcs[id]["pos"] = p["goal"]   # he walks there
		elif bool(p.get("sit", false)):
			sat += 1

			if sat >= 3:
				break

	var piled: Dictionary = {}

	for item in ["stone", "stick", "plant_fibre"]:
		piled[item] = town._camp_has(t, item)

	var after: Dictionary = scatter(items)
	var stones_taken: int = int(before.get(stone_n, 0)) - int(after.get(stone_n, 0))
	var sticks_taken: int = int(before.get(stick_n, 0)) - int(after.get(stick_n, 0))
	var held: Dictionary = {}

	for trip in (tools.get("trips", {}) as Dictionary).values():
		if trip.has("carry"):
			held[str(trip["kind"])] = int(held.get(str(trip["kind"]), 0)) + int(trip["carry"])

	print("  piles %s; taken from the ground: %d stones, %d sticks; %d plants pulled; still carried %s" % [str(piled), stones_taken, sticks_taken, pulled, str(held)])
	check(int(piled["stone"]) > 0 and int(piled["stick"]) > 0 and int(piled["plant_fibre"]) > 0, "the crew filled a pile of each by the fire")
	check(int(piled["stone"]) + int(held.get("stone", 0)) == stones_taken, "every stone on the pile left the ground first")
	check(int(piled["stick"]) + int(held.get("stick", 0)) == sticks_taken, "every stick on the pile left the ground first")
	check(pulled > 0 and int(piled["plant_fibre"]) + int(held.get("plant_fibre", 0)) == pulled * per_plant, "all the fibre came from the %d plants pulled up, %d each" % [pulled, per_plant])
	check(sat >= 3, "with a batch piled, the crew sat down at the benches")

	# 2. Tools: a stone pickaxe takes its recipe off the piles.
	var recipe: Dictionary = items.crew_recipe("stone_pickaxe")
	var twine_recipe: Dictionary = items.crew_recipe("twine")
	var need: Dictionary = {}

	for row in recipe.get("needs", []):
		need[str(row[0])] = int(row[1])

	var fibre_per_twine: int = 0

	for row in twine_recipe.get("needs", []):
		fibre_per_twine += int(row[1]) if str(row[0]) == "plant_fibre" else 0

	fibre_per_twine = ceili(float(fibre_per_twine) / float(maxi(int(twine_recipe.get("gives", 1)), 1)))
	var have: Dictionary = {"stone": town._camp_has(t, "stone"), "stick": town._camp_has(t, "stick"), "plant_fibre": town._camp_has(t, "plant_fibre"), "twine": int(t["kit"].get("twine", 0))}
	tools["state"] = "working"
	tools["phase"] = "make"
	var steps: int = 0

	while steps < 200 and int(tools.get("picks_made", 0)) < 1:
		town._tools_step(t, tools)
		steps += 1

	var now: Dictionary = {"stone": town._camp_has(t, "stone"), "stick": town._camp_has(t, "stick"), "plant_fibre": town._camp_has(t, "plant_fibre"), "twine": int(t["kit"].get("twine", 0))}
	var twined: int = int(need.get("twine", 0)) - int(have["twine"]) + int(now["twine"])   # twine twisted for it
	check(int(tools.get("picks_made", 0)) == 1, "the crew made one stone pickaxe at the benches (%d steps, recipe %s)" % [steps, str(recipe)])
	check(int(have["stone"]) - int(now["stone"]) == int(need.get("stone", 0)) and int(have["stick"]) - int(now["stick"]) == int(need.get("stick", 0)) and int(have["plant_fibre"]) - int(now["plant_fibre"]) == twined * fibre_per_twine,
		"the pickaxe took exactly its recipe off the piles, its twine twisted from %d fibre each (before %s, after %s)" % [fibre_per_twine, str(have), str(now)])

	# 3. Camp: the sites fill from the piles and felled logs, and stand as built pieces. A player cannot take a camp pile.
	var log_n: int = items.table.number_of("log")

	for k in 24:   # one a bench (20 round the fire, Dave 2 Jan 2027) and the fire's
		items.drop_in_world(log_n, 1, Vector3(5.0 + float(k % 12), 10.0, 8.0 + floorf(k / 12.0)), 0, 0.0, 0.0, 0.4)   # logs the centre clearing felled

	for item in ["stone", "stick"]:
		town._camp_put(t, item, 40)   # a full day's gathering on the piles (part 1 proved the gathering)

	var pile_id: int = int(t["camp_piles"]["stone"])
	var stones_on_pile: int = town._camp_has(t, "stone")
	items.peer_connected_hello(1, "foundingplayer01")
	items.report_position(1, items._items[pile_id]["pos"] + Vector3(0.5, 0.0, 0.0))
	items.action(1, Net.ACT_PICKUP, pile_id, 0, 99, Vector3.ZERO)
	check(town._camp_has(t, "stone") == stones_on_pile and items.inventory_of(1).count_of(stone_n) == 0, "a player cannot take the town's stone pile (Dave 22 Dec 2026: players never take town stores)")
	items.drop_in_world(stone_n, 2, items._peer_pos[1] + Vector3(0.3, 0.0, 0.0), 0, 0.0, NAN, NAN, "foundingplayer01")
	var own: int = int(items._items.keys().filter(func(i): return str(items._items[i].get("by", "")) == "foundingplayer01").back())
	items.action(1, Net.ACT_PICKUP, own, 0, 99, Vector3.ZERO)
	check(items.inventory_of(1).count_of(stone_n) == 2, "the same player picks up his own stones there (the refusal is the town's, not the spot's)")
	var needs: Dictionary = {}   # what the camp's sites still need, by item

	for id in sites:
		for site_need in items.crew_site_needs(id).get("needs", []):
			needs[str(site_need[0])] = int(needs.get(str(site_need[0]), 0)) + int(site_need[1])

	var loose_logs: Callable = func() -> int:
		return items._items.values().filter(func(it): return not it.has("struct") and int(it.get("number", 0)) == log_n).map(func(it): return int(it.get("count", 1))).reduce(func(x, y): return x + y, 0)
	var stock_before: Dictionary = {"stone": town._camp_has(t, "stone"), "stick": town._camp_has(t, "stick"), "log": loose_logs.call()}
	camp_job["state"] = "working"
	camp_job["workers"] = ["town_1_w1"]
	steps = 0

	while steps < 2000 and str(camp_job.get("state", "")) != "done":
		town._build_step(t, camp_job)
		steps += 1

	var built: Array = []

	for id in items._items:
		var it: Dictionary = items._items[id]

		if it.has("struct") and str(it["struct"].get("owner", "")) == "town_1" and not it["struct"].has("site") and str(it["struct"]["kind"]) == "log_bench":
			built.append("log_bench")

	var fire: int = items.crew_fire_near(Vector3(STONE.x, 10.0, STONE.y), 3.0)

	if fire >= 0:
		built.append("campfire")

	print("  camp after %d steps: %s; built %s; log %s" % [steps, str(camp_job.get("state", "")), str(built), str(t["log"].slice(maxi(0, t["log"].size() - 3)))])
	check(str(camp_job.get("state", "")) == "done" and built.count("campfire") == 1 and built.count("log_bench") == sites.size() - 1, "the campfire (a real fire at the stone) and every bench stand built, the benches owned by the town")
	var fuel_before: float = items.crew_fire_left(fire)
	check(fire >= 0 and items.crew_fire_tend(fire, "stick", 1, "town_1") > 0 and items.crew_fire_left(fire) > fuel_before, "the town puts a stick on its camp fire and the fire holds more fuel (%.0f s -> %.0f s)" % [fuel_before, items.crew_fire_left(fire)])
	check(sites.all(func(id): return not items._items.has(id) or not items._items[id]["struct"].has("site")), "no camp site is left half built")
	var used: Dictionary = {"stone": int(stock_before["stone"]) - town._camp_has(t, "stone"), "stick": int(stock_before["stick"]) - town._camp_has(t, "stick"), "log": int(stock_before["log"]) - loose_logs.call()}
	var match_all: bool = true

	for item in needs:
		match_all = match_all and int(used.get(item, -1)) == int(needs[item])

	check(match_all and not needs.is_empty(), "the camp used exactly what its sites needed, off the piles and the felled logs (needed %s, used %s)" % [str(needs), str(used)])

	# 4. Road: real road patches from the start to the end.
	var road: Dictionary = {"id": "town_1_road1", "kind": "road", "name": "the yard road", "a": [10.0, 0.0], "b": [40.0, 0.0], "i": 0, "prio": 401, "state": "working", "workers": ["town_1_w2"], "after": []}
	road["n"] = int(ceil(30.0 / float(town.cfg.get("road_station_m", 0.7)))) + 1
	t["jobs"].append(road)
	TownScript._order_ready(road)
	var patches_before: int = items._items.values().filter(func(it): return it.has("struct") and it["struct"].has("road")).size()
	steps = 0

	while steps < 2000 and str(road.get("state", "")) != "done":
		town._step_job(t, road)
		steps += 1

	var patches: Array = items._items.values().filter(func(it): return it.has("struct") and it["struct"].has("road"))
	var reach_a: bool = patches.any(func(it): return Vector2(it["pos"].x - 10.0, it["pos"].z).length() < 2.0)
	var reach_b: bool = patches.any(func(it): return Vector2(it["pos"].x - 40.0, it["pos"].z).length() < 2.0)
	print("  road after %d steps: %s; %d road patches" % [steps, str(road.get("state", "")), patches.size() - patches_before])
	var gaps: Array = []

	for k in 16:   # a patch within 2 m of every point 2 m apart along the road
		var x: float = 10.0 + float(k) * 2.0

		if not patches.any(func(it): return Vector2(it["pos"].x - x, it["pos"].z).length() < 2.0):
			gaps.append(x)

	check(str(road.get("state", "")) == "done" and reach_a and reach_b and gaps.is_empty(), "the road order laid real road patches from its start to its end with no gap (gaps at %s)" % str(gaps))

	# 5. Yard survey: Pax puts the yard at the circle's edge toward the high ground, never in water, and orders the road from the hall to it,
	# the yard's clearing and the haul after both. A building beside the hall moves the road's start past it.
	town.ground_height = func(_x: float, z: float) -> float: return 10.0 + z * 0.02   # the ground rises to the south (+z), not toward east, the first heading
	town.water_depth = Callable()
	var t2: Dictionary = {"id": "town_2", "name": "Town 2", "x": 3000.0, "z": 0.0, "radius_m": 200.0, "reserve_m": 1500.0, "jobs": [], "log": [], "staff": [], "hall": {"x": 3010.0, "z": 0.0}}
	town.towns.append(t2)
	var said: String = town.survey(t2)
	var yard: Dictionary = t2.get("yard", {})
	var yard_at: Vector2 = Vector2(float(yard.get("x", 0.0)), float(yard.get("z", 0.0)))
	var kinds: Array = t2["jobs"].map(func(j): return str(j["kind"]))
	check(not yard.is_empty() and yard_at.y > 100.0 and absf(yard_at.x - 3000.0) < 60.0 and yard_at.distance_to(Vector2(3000.0, 0.0)) <= 200.0, "the yard lies at the circle's edge toward the high ground (south) (%s: %s)" % [str(yard_at), said])
	check(kinds == ["road", "yard", "haul"] and (t2["jobs"][2]["after"] as Array).size() == 2, "Pax orders the road to the yard, the yard's clearing, and the haul after both (%s)" % str(kinds))

	town.ground_height = func(x: float, _z: float) -> float: return 10.0 + (x - 3000.0) * 0.02   # the ground rises to the east
	town.water_depth = func(at: Vector3) -> float: return 1.0 if at.x > 3010.0 else 0.0   # a lake fills the east side (the yard's own patches must stay dry)
	var t3: Dictionary = {"id": "town_3", "name": "Town 3", "x": 3000.0, "z": 0.0, "radius_m": 200.0, "reserve_m": 1500.0, "jobs": [], "log": [], "staff": [], "hall": {"x": 3010.0, "z": 0.0}}
	town.towns.append(t3)
	town.survey(t3)
	var wet_yard: Vector2 = Vector2(float(t3.get("yard", {}).get("x", 99999.0)), float(t3.get("yard", {}).get("z", 0.0)))
	check(t3.has("yard") and wet_yard.x + float(t3["yard"]["half_l"]) + 5.0 <= 3010.0, "with a lake to the east, the whole yard goes to dry ground (%s)" % str(wet_yard))

	town.water_depth = Callable()
	var wall: int = items.dev_place("log_wall_2x2@3014,0,90")   # a building just east of the hall, in the road's way
	var t4: Dictionary = {"id": "town_4", "name": "Town 4", "x": 3000.0, "z": 0.0, "radius_m": 200.0, "reserve_m": 1500.0, "jobs": [], "log": [], "staff": [], "hall": {"x": 3010.0, "z": 0.0}}
	town.towns.append(t4)
	town.survey(t4)
	var road4: Dictionary = t4["jobs"][0] if not (t4["jobs"] as Array).is_empty() else {}
	var start4: Vector2 = Vector2(float(road4.get("a", [0.0, 0.0])[0]), float(road4.get("a", [0.0, 0.0])[1]))
	check(wall != 0 and str(road4.get("kind", "")) == "road" and start4.x > 3014.0 and start4.x < 3020.0, "with a building east of the hall, the road starts past it (wall %d, road from %s)" % [wall, str(start4)])

	print("town founding on real items: %d failures" % failures)
	quit(1 if failures > 0 else 0)
