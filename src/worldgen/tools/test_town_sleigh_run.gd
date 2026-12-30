extends SceneTree

# Town logistics slice L3a (src/stream/town_sleigh_run.gd; plan /mnt/project-files/design/TOWN_LOGISTICS_PLAN.md 3.5.3-3.5.6): a hauler on
# a haul order drags the town log sleigh at the player vehicle pace (speed x load x climb x ground, server_carts rules), not the commute gait.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_sleigh_run.gd

const TownScript := preload("res://src/stream/server_town.gd")
const Run := preload("res://src/stream/town_sleigh_run.gd")
const Logistics := preload("res://src/stream/town_logistics.gd")
const DIR := "user://test_town_sleigh_run"

var failures: int = 0
var clock: float = 0.0


class FakeItems:
	var ground: String = ""
	var ground_material: Callable = func(_x: float, _z: float) -> String: return ground

	func crew_item_kg(_item: String) -> float:
		return 18.0   # a softwood log (7 = 126 of the sleigh's 160 kg)

	func town_item_id(_number: int) -> String:
		return "log_spruce"

	var counts: Dictionary = {}

	func crew_pile_find(pile_id: int, _at: Vector3, _number: int, _town: String) -> int:
		return pile_id if counts.has(pile_id) else -1

	func crew_pile_count(pile_id: int, _town: String) -> int:
		return int(counts.get(pile_id, 0))

	func crew_place_site(_bp: String, _at: Vector3, _yaw: int, _town: String) -> Dictionary:
		return {}   # no spot takes it: Pax tries the next spot (the site itself is test_town's)


class FakeTrade:
	var price: int = 250
	var bought: int = 0

	func town_item_offers(item_id: String) -> Array:
		return [["wren", item_id, price, 1]] if item_id == "beast_donkey" else []

	func town_buy(_npc: String, _item: String, _copper: int, _n: int) -> bool:
		bought += 1
		return true


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR.path_join(f))

	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.setup(DIR)
	var fake := FakeItems.new()
	town.items = fake
	town.cfg["sleigh_run"] = {"on": true}
	town.cfg["commute"] = {"mps": 3.2, "walk_mps": [1.3, 1.6], "min_m": 20.0, "cart_roles": []}
	var t: Dictionary = {"id": "sr", "name": "Ashby", "staff": ["sr_h", "sr_m"], "log": [], "x": 0.0, "z": 0.0, "jobs": []}
	town.towns = [t]
	var hauler: Dictionary = {"id": "sr_h", "role": "worker", "town": "sr", "attrs": {"strength": 50.0, "fitness": 50.0}}
	var other: Dictionary = {"id": "sr_m", "role": "worker", "town": "sr", "attrs": {}}
	town.staff = {"sr_h": hauler, "sr_m": other}
	var cart: Dictionary = {"id": "sr_cart1", "kind": "cart", "state": "working", "workers": ["sr_h"], "after": [], "load": {}}
	t["jobs"].append(cart)
	var npc: Dictionary = {"id": "sr_h", "pos": Vector3.ZERO}

	# 1. The sleigh: the player's Log sleigh row.
	check(is_equal_approx(float(Run.vehicle(town).get("speed_mps", 0.0)), 2.6) and is_equal_approx(Run.max_kg(town), 160.0), "the town sleigh: log_sleigh, 2.6 m/s, 160 kg (structures.json)")

	# 2. Pace with the load.
	check(is_equal_approx(Run.pace(town, hauler, cart), 2.6), "empty on the flat: 2.6 m/s")
	var full: Dictionary = {"load": {"30": 7}}
	check(is_equal_approx(Run.pace(town, hauler, full), 2.6 * (1.0 - 0.4 * 126.0 / 160.0)), "7 logs (126 of 160 kg): 2.6 x (1 - 0.4 x 0.79) = 1.78 m/s (%.3f)" % Run.pace(town, hauler, full))
	check(is_equal_approx(Run.pace(town, hauler, cart, 0.0, "snow"), 2.6 * 1.35), "empty in snow: the runners are faster (x 1.35)")
	check(Run.pace(town, hauler, full, 0.3) < Run.pace(town, hauler, full), "uphill with a load: slower")
	check(is_equal_approx(Run.pace(town, hauler, full, 5.0), 0.3), "too steep: never stopped dead (0.3 m/s)")

	# 3. Pull power: strength, fitness, Athleticism (server_carts.pull_power).
	var strong: Dictionary = {"id": "sr_s", "role": "worker", "attrs": {"strength": 90.0, "fitness": 90.0}}
	check(Run.power(town, strong) > Run.power(town, hauler), "a stronger, fitter hauler pulls harder")
	check(Run.pace(town, strong, full, 0.3) > Run.pace(town, hauler, full, 0.3), "so he climbs faster with a load")

	# 4. The plan answer: the hauler at the sleigh's pace, not the commute gait.
	var out: Dictionary = {"goal": Vector3(200, 0, 0), "mps": 1.6}
	Logistics.commute(town, hauler, npc, out)
	check(is_equal_approx(float(out["mps"]), 2.6), "out to the piles with the empty sleigh: 2.6 m/s, not 3.2 (%s)" % str(out))
	cart["load"] = {"30": 7}
	fake.ground = "grass"
	out = {"goal": Vector3(0, 0, 0), "mps": 1.6}
	npc["pos"] = Vector3(200, 0, 0)
	Logistics.commute(town, hauler, npc, out)
	check(is_equal_approx(float(out["mps"]), 2.6 * (1.0 - 0.4 * 126.0 / 160.0)), "home with 7 logs on grass: 1.78 m/s (%.3f)" % float(out["mps"]))
	out = {"goal": Vector3(200, 0, 0), "mps": 1.6}
	Logistics.commute(town, other, {"id": "sr_m", "pos": Vector3.ZERO}, out)
	check(is_equal_approx(float(out["mps"]), 3.2), "a worker with no haul order: the commute gait (3.2 m/s)")
	cart["state"] = "done"
	out = {"goal": Vector3(200, 0, 0), "mps": 1.6}
	Logistics.commute(town, hauler, {"id": "sr_h", "pos": Vector3.ZERO}, out)
	check(is_equal_approx(float(out["mps"]), 3.2), "his haul order done: the commute gait again")
	cart["state"] = "working"
	out = {"work": true}
	check(not Run.drag(town, hauler, npc, out) and not out.has("mps"), "at the piles (no walk): no change")
	out = {"goal": Vector3(5, 0, 0), "mps": 1.1}
	check(not Run.drag(town, hauler, npc, out) and is_equal_approx(float(out["mps"]), 1.1), "a short move at the pile (1.1 m/s, not the work walk): no change")

	# 5. L3b: haul hands follow the roadside piles.
	town.cfg["work_hours"] = [7, 18]
	town.cfg.erase("work_sun_margin_h")
	town.cfg["hauling"] = {"sleighs": 3, "load": 7, "sleigh": "log_sleigh"}
	town.cfg["sleigh_run"] = {"on": true, "most": 6, "load_h": 0.3}
	t["yard"] = {"x": 0.0, "z": 0.0, "dir": 0.0, "half_l": 25.0, "half_w": 25.0}
	t["sleighs"] = 3
	cart["src"] = "sr_log1"
	cart["load"] = {}
	t["jobs"].append({"id": "sr_log1", "kind": "log", "state": "done", "workers": [], "after": [], "pile_order": ["n30_0"], "spots": {"n30_0": [200.0, 0.0]}, "piles": {"n30_0": 5}})
	fake.counts = {5: 100}
	clock = 10.0 * 3600.0
	var trip: float = (200.0 / 2.6 + 200.0 / (2.6 * (1.0 - 0.4 * 126.0 / 160.0))) * 24.0 + 1080.0
	check(is_equal_approx(Run.backlog_s(town, t), 15.0 * trip), "100 logs 200 m out: 15 trips of %.0f game s (out empty, home full, 0.3 h loading)" % trip)
	check(Run.want(town, t) == 3, "about 0.7 shift of hauling for 3 sleighs: no more sleighs")
	var bare: Dictionary = {"id": "sr2", "yard": {}, "jobs": t["jobs"]}
	check(Run.backlog_s(town, bare) == 0.0, "a yard not laid out yet (no spot): no backlog, no error (Lane B abe63efb, test_town keeper sale)")
	fake.counts = {5: 230}
	check(Run.want(town, t) == 3, "asked again in the same game hour: the hour's answer")
	clock = 11.0 * 3600.0
	check(Run.want(town, t) == 4, "230 logs (33 trips, over 3 shifts of 39,600 game s): Tom wants a 4th sleigh")
	clock = 12.0 * 3600.0
	check(Run.want(town, t) == 4, "the 4th not made yet: no 5th")
	t["sleighs"] = 4
	fake.counts = {5: 0}
	clock = 13.0 * 3600.0
	check(Run.want(town, t) == 4, "the piles hauled in: the number does not fall")
	t["sleighs"] = 6
	t["sleigh_want"] = [12, 6]
	fake.counts = {5: 900}
	check(Run.want(town, t) == 6, "never past sleigh_run.most (6)")
	t["sleighs"] = 3
	t.erase("sleigh_want")
	t["roads_todo"] = true
	clock = 14.0 * 3600.0
	check(Run.want(town, t) == 3, "roads not done yet: the road crew keeps its hands")
	t.erase("roads_todo")
	town.cfg["sleigh_run"].erase("most")
	check(Run.want(town, t) == 3, "no sleigh_run.most: hauling.sleighs, as before")

	# 5b. L3c: donkeys.
	var trade := FakeTrade.new()
	town.trade = trade
	town.cfg["sleigh_run"] = {"on": true, "most": 3, "load_h": 0.3, "donkey": {"on": true, "item": "beast_donkey", "behind": 2.0, "days": 2, "funds": 300, "floor_days": 3}}
	t["sleighs"] = 3
	t["funds_copper"] = 1000
	t.erase("sleigh_want")
	fake.counts = {5: 900}
	clock = 300.0 * 86400.0 + 10.0 * 3600.0
	var day0: int = town._day(clock)
	check(Run.want(town, t) == 3 and (t.get("haul_behind", []) as Array) == [day0] and trade.bought == 0, "900 logs out (about 6 shifts for 3 sleighs): day 1 behind, no donkey yet")
	clock += 86400.0
	Run.want(town, t)
	check(trade.bought == 1 and int(t.get("donkeys", 0)) == 1 and int(t["funds_copper"]) == 750 and t.get("donkey_sleigh") is Dictionary, "behind 2 days running, funds 1,000: Tom buys a donkey (250) and Pax lays its sleigh site (funds %d)" % int(t["funds_copper"]))
	clock += 86400.0
	Run.want(town, t)
	clock += 86400.0
	Run.want(town, t)
	check(trade.bought == 1, "its sleigh not built yet: no second donkey")
	check(Run.count(t) == 3, "the donkey sleigh not built: 3 sleighs to haul with")
	t["donkey_sleigh"] = {"state": "built"}
	check(Run.donkey_sleighs(t) == 1 and Run.count(t) == 4, "the donkey sleigh stands: 4 sleighs (3 log + 1 donkey)")
	var c2: Dictionary = {"id": "sr_cart2", "kind": "cart", "state": "working", "workers": ["sr_m"], "after": [], "load": {}}
	t["jobs"].append(c2)
	check(Run.cap(town, t, cart) == 12 and bool(cart.get("donkey", false)), "a hauler with an empty sleigh: the free donkey sleigh, 12 logs a trip")
	check(Run.cap(town, t, c2) == 7 and not c2.has("donkey"), "the donkey sleigh held: the next hauler takes a log sleigh (7)")
	cart["workers"] = []
	c2["load"] = {}
	check(Run.cap(town, t, c2) == 12 and bool(c2.get("donkey", false)), "shift end: the donkey hauler's order put down empty; next day the other hauler takes the donkey sleigh")
	cart["workers"] = ["sr_h"]
	check(Run.cap(town, t, cart) == 7 and not cart.has("donkey"), "the first order taken again, empty: its old flag is decided again, a log sleigh (no second hauler on one donkey)")
	c2["load"] = {"30": 5}
	c2["workers"] = []
	check(Run.cap(town, t, cart) == 7, "an unheld order with logs still on the donkey sleigh keeps it")
	c2["load"] = {}
	c2["workers"] = ["sr_m"]
	var dj: Dictionary = {"donkey": true, "load": {"30": 12}}
	check(is_equal_approx(Run.pace(town, hauler, dj), 2.6 * (1.0 - 0.4 * 216.0 / 260.0)), "12 logs (216 of 260 kg) on the donkey sleigh: 2.6 x (1 - 0.4 x 0.83) = 1.74 m/s")
	check(Run.pace(town, hauler, dj, 0.3) > Run.pace(town, hauler, {"load": {"30": 7}}, 0.3), "uphill the donkey (BEAST_POWER 1.5) pulls more than the hauler")
	t["jobs"].erase(c2)
	t["haul_behind"] = [float(town._day(clock) + 1)]
	t["funds_copper"] = 400
	clock += 86400.0
	Run.want(town, t)
	clock += 86400.0
	Run.want(town, t)
	check(trade.bought == 1, "funds 400: 400 - 250 under the 300 floor: no donkey")
	t["donkeys"] = 3
	t["donkey_sleigh2"] = {"state": "built"}
	t["donkey_sleigh3"] = {"state": "built"}
	t["funds_copper"] = 5000
	clock += 86400.0
	Run.want(town, t)
	check(trade.bought == 1, "3 donkeys for 3 log sleighs: never more donkeys than haul hands")
	for k in ["donkey_sleigh", "donkey_sleigh2", "donkey_sleigh3", "donkeys", "haul_behind"]:
		t.erase(k)
	cart.erase("donkey")
	town.trade = null

	# 6. No sleigh_run block: as before.
	town.cfg.erase("sleigh_run")
	out = {"goal": Vector3(200, 0, 0), "mps": 1.6}
	Logistics.commute(town, hauler, {"id": "sr_h", "pos": Vector3.ZERO}, out)
	check(is_equal_approx(float(out["mps"]), 3.2), "no sleigh_run block in town.json: the commute gait, as before")

	print("test_town_sleigh_run: %s (%d failed)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
