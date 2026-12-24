extends SceneTree

# The dev hamlet seed (testing only, --dev-town-hamlet; src/stream/town_dev_seed.gd): the hall, then the inn, laid out before the roads are
# done; their sites filled and the works standing; then the hires, the funds and the hamlet; once only, and never in normal play.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_dev_seed.gd

const TownScript := preload("res://src/stream/server_town.gd")
const DIR := "user://test_town_dev_seed"
const DAY := 86400.0

var failures: int = 0
var clock: float = 0.0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR.path_join(f))

	clock = 300.0 * DAY + 9.0 * 3600.0
	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	var t: Dictionary = {"id": "ds", "name": "Seedholt", "staff": [], "funds_copper": 0, "log": [], "hall": {"x": 10.0, "z": 0.0}, "x": 0.0, "z": 0.0, "stage": 0,
		"radius_m": 200.0, "reserve_m": 1500.0, "jobs": [], "works": [], "founded_unix": 1, "centre": {"stone": [0.0, 0.0], "dir": 0.0, "hall_site": [10.0, 0.0]},
		"roads_todo": true}
	town.towns = [t]
	var items := SiteItems.new()
	town.items = items

	# Off by default: normal play never seeds.
	check(not town.dev_hamlet, "dev_hamlet is off unless the flag is passed")

	# 1. The hall first, roads or not; its lot goes ahead of the roads.
	town.dev_seed.tick(t)
	check(str(t.get("town_hall", {}).get("state", "")) == "site" and not t.has("inn"), "the hall is laid out first, before the roads are done")
	var lot: Dictionary = {"id": "ds_town_hall_lot0", "kind": "lot", "state": "open", "workers": [], "prio": 425}
	t["jobs"].append(lot)
	check(town._waits_for_roads(t, lot), "a plain lot waits for the roads")
	town.dev_seed.tick(t)
	check(bool(lot.get("dev_seed", false)) and not town._waits_for_roads(t, lot) and int(lot["prio"]) < 0, "the seed's lot does not wait for the roads, and goes before the centre paths (prio below 0)")

	# 2. Laid out (normal flow): every site filled, the hall stands, then the inn is laid out.
	items.needs = {1: {"log": 3}, 2: {"stone": 2}, 4: {"stick": 1}}
	t["town_hall"] = {"state": "build", "id": 1}
	var hall_job: Dictionary = {"id": "ds_town_hall_build", "kind": "build", "works": "town_hall", "name": "the town hall", "site": 1, "sites": [[2, 0.0, 0.0, 10.0]], "waiting": [[4, 0.0, 0.0, 10.0]], "state": "open", "workers": []}
	t["jobs"].append(hall_job)
	town.dev_seed.tick(t)
	check(items.needs[1].is_empty() and items.needs[2].is_empty() and items.needs[4].is_empty(), "every hall site got its goods (a waiting one too)")
	check(str(t["town_hall"]["state"]) == "built" and (t["works"] as Array).has("town_hall") and str(hall_job["state"]) == "done", "the hall stands; its order is done")
	town.dev_seed.tick(t)
	check(str(t.get("inn", {}).get("state", "")) == "site" and int(t["stage"]) == 0, "then the inn is laid out; still a settlement")

	# 3. The inn stands: hires to the hamlet's residents, funds, stage; once only.
	items.needs[3] = {"lumber": 5}
	t["inn"] = {"state": "build", "id": 3}
	t["jobs"].append({"id": "ds_inn_build", "kind": "build", "works": "inn", "name": "the inn", "site": 3, "sites": [], "state": "open", "workers": []})
	town.dev_seed.tick(t)
	var want: int = int(town.cfg["expand"]["stages"][1]["residents"])
	check(str(t["inn"]["state"]) == "built" and int(t["stage"]) == 1 and bool(t.get("dev_seeded", false)), "the inn stands; the town is a hamlet")
	check(town.growth.residents(t) >= want and int(t["funds_copper"]) >= town._wages_a_day(t) * 5, "residents %d (%d needed); funds %d hold 5 days of wages" % [town.growth.residents(t), want, int(t["funds_copper"])])
	check(float(t["radius_m"]) >= float(town.cfg["expand"]["stages"][1]["radius_m"]), "the circle grows to the hamlet's")
	var staff_n: int = (t["staff"] as Array).size()
	t["stage"] = 0
	town.dev_seed.tick(t)
	check((t["staff"] as Array).size() == staff_n and int(t["stage"]) == 0, "seeded once: no second seed")

	print("test_town_dev_seed: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


class SiteItems:   # crew_site_needs / crew_site_add over a {site id: {item: count}} table
	var needs: Dictionary = {}

	func crew_site_needs(id: int) -> Dictionary:
		var left: Array = []

		for item in needs.get(id, {}):
			left.append([item, int(needs[id][item])])

		return {"needs": left} if not left.is_empty() else {"built": true}

	func crew_site_add(id: int, item_id: String, count: int) -> int:
		var put: int = mini(count, int(needs.get(id, {}).get(item_id, 0)))

		if put > 0:
			needs[id][item_id] = int(needs[id][item_id]) - put

			if int(needs[id][item_id]) <= 0:
				needs[id].erase(item_id)

		return put
