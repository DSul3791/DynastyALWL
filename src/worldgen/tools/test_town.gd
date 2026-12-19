extends SceneTree

# Towns, first build (Dave 19 Dec 2026; src/stream/server_town.gd): a flag reserves its land, a second flag too near is refused, the hall
# must stand inside the circle, the hall hires the staff from data/npcs/town.json with saved traits that survive a reload, wages come
# out of the funds each dawn, staff nobody could pay are named, and staff are away off shift.
#   godot --headless --path . --script res://src/worldgen/tools/test_town.gd

const TownScript := preload("res://src/stream/server_town.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")
const DIR := "user://test_town"
const DAY := 86400.0

var failures: int = 0
var clock: float = 0.0


# The crews' calls into ServerItems, counted (no world here): every row's trees are cleared at once, every patch is already level.
class FakeItems:
	var stations: int = 0
	var rows: int = 0
	var levels: int = 0

	func crew_road_station(_seg: Dictionary, _i: int) -> void:
		stations += 1

	func crew_clear_trees(seg: Dictionary, _t: float) -> void:
		seg["trees"] = []
		rows += 1

	func crew_level(_at: Vector3, _spots: Array, _target: float, _max_ops: int) -> int:
		levels += 1
		return 0

	func survey_blocked(_a: Vector3, _b: Vector3) -> bool:
		return false

	var logs_left: int = 10   # ten logs of one kind lie by the road's first stop
	var piles: Dictionary = {}

	func crew_take_logs(_at: Vector3, _r: float, most: int) -> Array:
		var n: int = mini(logs_left, most)
		logs_left -= n
		return [[7, n, NAN]] if n > 0 else []

	func crew_pile_logs(pile_id: int, _at: Vector3, _number: int, count: int, _rot_y: float, _town_id: String) -> int:
		var id: int = pile_id if pile_id > 0 else 900
		piles[id] = int(piles.get(id, 0)) + count
		return id

	func crew_pile_find(pile_id: int, _at: Vector3, _number: int, _town_id: String) -> int:
		return pile_id if piles.has(pile_id) else -1

	func crew_pile_take(pile_id: int, _town_id: String, most: int) -> Array:
		var n: int = mini(int(piles.get(pile_id, 0)), most)
		piles[pile_id] = int(piles.get(pile_id, 0)) - n
		return [7, n]

	func town_item_id(_number: int) -> String:
		return "log"

	func town_item_value(_number: int) -> int:
		return 4


# A trader who buys everything at half value.
class FakeTrade:
	var bought: int = 0

	func traders() -> Array:
		return ["hob"]

	func purse_of(_npc_id: String) -> int:
		return 300

	func town_sell(_npc_id: String, _item_id: String, count: int, value_each: int) -> Array:
		bought += count
		return [count, int(count * value_each * 0.5)]


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _make() -> Array:
	var npcs = NpcsScript.new()
	npcs.setup("")
	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.ground_height = func(_x, _z): return 10.0
	town.npcs = npcs
	npcs.town_plan = func(npc): return town.plan(npc)
	town.setup(DIR)
	return [town, npcs]


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR + "/" + f)

	clock = 100.0 * DAY + 9.0 * 3600.0   # day 100 (a work day: 100 % 7 = 2), 9 AM
	var made: Array = _make()
	var town = made[0]
	var npcs = made[1]

	check(town.admin_act("admin", Vector3(1000.0, 0.0, 1000.0)).begins_with("Town flag planted"), "first flag planted")
	check(town.towns.size() == 1, "one town")
	check(town.admin_act("admin", Vector3(3500.0, 0.0, 1000.0)).begins_with("No town flag"), "a flag whose land would overlap is refused")
	check(town.towns.size() == 1, "still one town")
	check(town.set_hall(town.towns[0], Vector3(1300.0, 0.0, 1000.0)).begins_with("The town hall must stand"), "hall outside the circle refused")
	var said: String = town.admin_act("admin", Vector3(1020.0, 0.0, 1010.0))
	check(said.contains("Tom") and said.contains("Pax"), "hall hires Tom and Pax: %s" % said)
	check(town.staff.size() == 5, "five staff hired (%d)" % town.staff.size())
	check(npcs.npcs.size() >= 5 and npcs.npcs.has("town_1_npc1"), "staff walk as NPCs")
	var tom: Dictionary = town.staff["town_1_npc1"]
	check((tom["traits"] as Dictionary).size() == 7, "seven traits stored")
	check(town.admin_act("admin", Vector3(1020.0, 0.0, 1010.0)).contains("staff"), "a third press reports the town")

	var funds: int = int(town.towns[0]["funds_copper"])
	clock += DAY   # next work day, 9 AM
	town.tick(1.0)
	check(int(town.towns[0]["funds_copper"]) == funds - 130, "a day's wages paid (%d -> %d)" % [funds, int(town.towns[0]["funds_copper"])])
	town.tick(1.0)
	check(int(town.towns[0]["funds_copper"]) == funds - 130, "paid once a day")
	check(town.paid_today("town_1_npc3"), "a worker is paid today")

	town.towns[0]["funds_copper"] = 50
	clock += DAY
	town.tick(1.0)
	check(town.paid_today("town_1_npc1") and not town.paid_today("town_1_npc5"), "funds ran out: the first staff are paid, the last are not")
	check(str(town.towns[0]["log"].back()[2]).contains("unpaid"), "the day's log names the unpaid")

	var npc: Dictionary = npcs.npcs["town_1_npc3"]
	check(not town.plan(npc).has("away"), "on shift: not away")
	clock = floor(clock / DAY) * DAY + 22.0 * 3600.0
	check(town.plan(npc).has("away"), "at night: away")

	town.save()
	var again: Array = _make()
	check(again[0].staff.size() == 5 and again[1].npcs.has("town_1_npc5"), "staff back after a reload")
	var kept: Dictionary = again[0].staff["town_1_npc1"]["traits"]

	for trait_id in tom["traits"]:
		check(int(kept.get(trait_id, -1)) == int(tom["traits"][trait_id]), "trait %s never rerolls" % trait_id)

	# Pax's plan and the crews' work (Dave 19 Dec 2026): a yard at the circle's edge, the road to it, then the yard; work only by paid workers on shift.
	var t2: Dictionary = again[0].towns[0]
	check(t2.has("yard") and (t2["jobs"] as Array).size() == 3, "Pax set the yard and three jobs (road, yard, haul)")
	var yard_d: float = Vector2(float(t2["yard"]["x"]) - 1000.0, float(t2["yard"]["z"]) - 1000.0).length()
	check(yard_d > 100.0 and yard_d < 200.0, "the yard is near the circle's edge (%d m)" % int(yard_d))
	var fake: FakeItems = FakeItems.new()
	again[0].items = fake
	t2["funds_copper"] = 100000
	clock = floor(clock / DAY) * DAY + DAY * 7.0 + 6.0 * 3600.0   # day 109 (a work day), 6 AM
	again[0].tick(1.0)
	clock += 3600.0
	again[0].tick(1.0)   # 7 AM: wages paid, the first work step
	var worker: Dictionary = again[1].npcs["town_1_npc3"]
	check(again[0].plan(worker).has("goal") or again[0].plan(worker).get("work", false), "a paid worker on shift goes to the work")

	for k in 600:
		clock += 60.0
		again[0].tick(1.0)

	check(fake.stations >= int(t2["jobs"][0]["n"]), "the road was built station by station (%d of %d)" % [fake.stations, int(t2["jobs"][0]["n"])])
	check(bool(t2["jobs"][0].get("done", false)) and bool(t2["jobs"][1].get("done", false)), "road and yard done")
	check(fake.levels == (t2["jobs"][1]["patches"] as Array).size(), "every yard patch levelled once (%d)" % fake.levels)
	check(bool(t2["jobs"][2].get("done", false)), "the logs were hauled")
	check(fake.piles.size() == 1 and int(fake.piles.get(900, 0)) == 10 and int(t2.get("logs_piled", 0)) == 10, "ten logs on one pile (%s)" % str(fake.piles))

	# The manager's sale: from 10 AM the next day, the yard's logs go to a trader and the copper to the town funds.
	var sales: FakeTrade = FakeTrade.new()
	again[0].trade = sales
	again[0].cfg["sell_to"] = ["hob"]
	clock = floor(clock / DAY) * DAY + DAY * 3.0 + 9.0 * 3600.0   # day 112, a work day
	again[0].tick(1.0)   # 9 AM: wages, no sale yet
	var before_sale: int = int(t2["funds_copper"])
	check(sales.bought == 0, "no sale before 10 AM")
	clock += 3600.0
	again[0].tick(1.0)
	again[0].tick(1.0)
	check(sales.bought == 10 and int(t2["funds_copper"]) == before_sale + 20, "Tom sold the ten logs for 20 copper, once (%d logs, funds %d -> %d)" % [sales.bought, before_sale, int(t2["funds_copper"])])
	check(int(fake.piles.get(900, -1)) == 0, "the pile is empty")

	print("test_town: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
