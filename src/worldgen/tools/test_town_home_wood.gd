extends SceneTree

# Home firewood W2 (src/stream/town_home_wood.gd; plan /mnt/project-files/design/WINTER_SAVINGS_PLAN.md 3.3): the woodpile need, the tool
# trip (a saw or axe he lacks, bought at a stall), the log trip on a day off (a hardwood yard log at R, sawn and split at home into 24
# firewood), one trip a day, the walk limit, winter trips only when empty, the winter evening fire from the woodpile, a cold house, the
# notice lines, Tom's log sale order and keep, home cooking burns the woodpile first.
# Real town.json (food, home_food) with a home_wood block set here; a fake town.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_home_wood.gd

const HW := preload("res://src/stream/town_home_wood.gd")
const H := preload("res://src/stream/town_home_food.gd")
const DAY := 86400.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeTable:
	const ROWS := {"log": {"value": 3, "sell_lot": 1}, "firewood": {"value": 6, "sell_lot": 3}, "turnip": {"value": 2, "sell_lot": 1}}

	func entry(id: String) -> Dictionary:
		return ROWS.get(id, {})


class FakeItems:
	var table := FakeTable.new()
	var season: String = "summer"
	var piles: Dictionary = {7: 5}   # pile id -> logs
	var light_left: float = 0.0
	var lit_puts: int = 0
	var fire_at: Vector3 = Vector3.INF

	func _season_of(_pos: Vector3) -> String:
		return season

	func crew_pile_count(id: int, _town_id: String) -> int:
		return int(piles.get(id, -1))

	func crew_pile_take(id: int, _town_id: String, most: int) -> Array:
		var got: int = mini(int(piles.get(id, 0)), most)
		piles[id] = int(piles.get(id, 0)) - got
		return [id, got]

	func crew_item_pos(id: int) -> Vector3:
		return Vector3(40.0, 0.0, 21.0) if piles.has(id) else Vector3.INF

	func town_item_id(number: int) -> String:
		return "log" if number == 100 else ""

	func crew_light_near(at: Vector3, r: float, fuel: String) -> int:
		return 1 if fuel == "firewood" and fire_at != Vector3.INF and at.distance_to(fire_at) <= r else -1

	func crew_light_left(_id: int) -> float:
		return light_left

	func crew_light_fuel(_id: int, _town_id: String) -> int:   # as server_items._light_fixture: refused while more than one burn (7200 s) is left
		if light_left > 7200.0:
			return 0
		light_left += 7200.0
		lit_puts += 1
		return 1


class FakeTrade:
	var stock: Dictionary = {"saw": [["hob", "copper_saw", 30, 200.0]], "axe": [["hob", "copper_axe", 20, 200.0]]}
	var sold: Array = []

	func town_tool_offers(cls: String) -> Array:
		return (stock.get(cls, []) as Array).duplicate(true)

	func town_buy(vendor: String, item: String, price: int) -> bool:
		sold.append([vendor, item, price])
		return true


class FakeFamily:
	var town

	func plan_path(_t: Dictionary, _w: String) -> String:
		return "house"

	func _payers(_t: Dictionary, hh: Dictionary) -> Array:
		return [town.staff[str(hh["ids"][0])]]

	func relief(_t: Dictionary, _w: String) -> bool:
		return false

	func age(_r: Dictionary) -> int:
		return -1

	func stage(_a: int) -> String:
		return "adult"


class FakeTown:
	var cfg: Dictionary = {}
	var items := FakeItems.new()
	var family := FakeFamily.new()
	var staff: Dictionary = {}
	var clock: float = 100.0 * DAY + 10.0 * 3600.0
	var logs: Array = []
	var books: Array = []
	var work: bool = false
	var yard: Dictionary = {}
	var tools: Dictionary = {"saw": 1, "axe": 1}
	var evening_seats: Dictionary = {}
	var trade := FakeTrade.new()
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false

	func _now() -> float:
		return clock

	func _day(s: float) -> int:
		return int(floor(s / DAY))

	func _work_day(_s: float, _t: Dictionary = {}, _rec: Dictionary = {}) -> bool:
		return work

	func shift_hours(_t: Dictionary = {}) -> Array:
		return [7.0, 18.0]

	func tools_of(_rec: Dictionary, cls: String) -> int:
		return int(tools.get(cls, 0))

	func _home_of(t: Dictionary, id: String) -> String:
		return "house_1" if (t["homes"]["house_1"]["ids"] as Array).has(id) else ""

	func _on_output(_rec: Dictionary) -> bool:
		return true

	func _stall_of(npc_id: String) -> Vector3:
		return Vector3(-50.0, 0.0, 0.0) if npc_id == "hob" else Vector3.INF

	func _buy_reserve(_t: Dictionary) -> int:
		return 100

	func _yard_count(_t: Dictionary, item: String) -> int:
		return int(yard.get(item, 0))

	func _yard_take(_t: Dictionary, item: String, n: int) -> int:
		var got: int = mini(int(yard.get(item, 0)), n)
		yard[item] = int(yard.get(item, 0)) - got
		return got

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)

	func _book(_t: Dictionary, kind: String, item: String, n: int, who: String, copper: int) -> void:
		books.append([kind, item, n, who, copper])

	func _v3(p: Vector2) -> Vector3:
		return Vector3(p.x, 0.0, p.y)

	func _via_road(_rec: Dictionary, _npc: Dictionary, goal: Vector3) -> Vector3:
		return goal

	func _plan_pieces(_path: String) -> Array:
		return [{"bp": 55, "dx": 0.0, "dz": 0.0}, {"bp": 23, "dx": -1.35, "dy": 0.3, "dz": -2.0, "yaw": 90.0}]

	func _spot_in(t: Dictionary, w: String, local: Array) -> Vector3:
		if str(t.get(w, {}).get("state", "")) != "built":
			return Vector3.INF
		return Vector3(float(t[w]["anchor"][0]) + float(local[0]), 0.0, float(t[w]["anchor"][2]) + float(local[1]))


# Steps the trip until it ends or `most` steps pass, moving the NPC to each goal. The plans returned, in order.
func run(town: FakeTown, t: Dictionary, rec: Dictionary, npc: Dictionary, most: int) -> Array:
	var out: Array = []

	for i in most:
		var p: Dictionary = HW.plan(town, t, rec, npc, "house_1")
		out.append(p)

		if p.is_empty():
			break

		if p.has("goal"):
			npc["pos"] = p["goal"]
		else:
			town.clock += 60.0

	return out


func _init() -> void:
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town.json"))
	cfg.erase("home_wood")
	cfg.erase("winter_save")
	var town := FakeTown.new()
	town.family.town = town
	town.cfg = cfg
	var rec: Dictionary = {"id": "w1", "name": "Bryn", "role": "worker", "purse": 50, "account_copper": 0}
	town.staff = {"w1": rec}
	var t: Dictionary = {"id": "tw", "staff": ["w1"], "funds_copper": 1000, "x": 0.0, "z": 0.0,
		"yard": {"x": 40.0, "z": 0.0, "pile_order": ["90", "100"], "hard": ["100"], "piles": {"90": 8, "100": 7}},
		"homes": {"house_1": {"ids": ["w1", "kid"], "owed": 0}}, "house_1": {"state": "built", "anchor": [0.0, 0.0, 0.0]}}
	town.items.piles[8] = 9   # a softwood pile first in pile_order: never taken for a woodpile
	var npc: Dictionary = {"pos": Vector3(0.0, 0.0, 0.0)}
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and HW.take(town, t, "house_1", 1) == 0 and HW.keep_logs(town, t) == 0 and HW.sale_order(town, t) == ["90", "100"],
		"off by default (no home_wood block): no step, no woodpile use, no log keep, the full log sale order")

	cfg["home_wood"] = {"on": true, "burn_a_day": 0.5, "cook_a_day": 0.5, "gives": 24, "split_s": 900.0, "trip_hours": [9.0, 16.0], "fire_until_h": 22.0, "tools": ["saw", "axe"]}
	var wd: int = int(cfg["food"]["winter_days"])
	var need: int = wd
	check(HW.need(town, t) == need, "the woodpile need: %d winter days x (0.5 burn + 0.5 cook) = %d firewood" % [wd, HW.need(town, t)])
	check(HW.keep_logs(town, t) == 4, "Tom keeps ceil(91 / 24) = 4 logs for the house (%d)" % HW.keep_logs(town, t))
	check(HW.sale_order(town, t) == ["90"], "while the house wants logs, Tom's log sale leaves the hardwood piles (%s)" % str(HW.sale_order(town, t)))

	# A work day: no trip. His day off at 10:00: the trip.
	town.work = true
	check(HW.plan(town, t, rec, npc, "house_1").is_empty(), "a work day: no log trip")
	town.work = false
	# No saw: the trip goes to Hob's stall and buys the cheapest saw he can pay for (purse 50 covers 30), on a real tools list.
	var tools_rec: Dictionary = {"id": "w1", "name": "Bryn", "role": "worker", "purse": 50, "account_copper": 0, "tools": [{"id": "stone_axe", "class": "axe", "uses": 100.0}]}
	town.staff["w1"] = tools_rec
	town.tools = {"axe": 1}
	var tp: Dictionary = HW.plan(town, t, tools_rec, npc, "house_1")
	check(tp.get("goal", Vector3.INF) == Vector3(-50.0, 0.0, 0.0) and str(tools_rec.get("wood_trip", {}).get("state", "")) == "tool", "no saw: he walks to the first seller's stall (%s)" % str(tp))
	npc["pos"] = Vector3(-50.0, 0.0, 0.0)
	var tb: Dictionary = HW.plan(town, t, tools_rec, npc, "house_1")
	check(tb.get("work", false) and int(tools_rec["purse"]) == 20 and town.trade.sold == [["hob", "copper_saw", 30]] and (tools_rec["tools"] as Array).size() == 2 and str(tools_rec["tools"][1]["class"]) == "saw",
		"at the stall: a copper saw for 30 from his purse, into his tools")
	check(not tools_rec.has("wood_trip") and int(t["homes"]["house_1"]["wood_day"]) == town._day(town.clock) and str(town.logs).contains("bought a copper_saw"), "the tool trip used the household's day; the log line")
	t["homes"]["house_1"].erase("wood_day")
	town.trade.sold = []
	town.trade.stock = {"saw": [["hob", "iron_saw", 90, 400.0]]}
	tools_rec["tools"] = []
	tools_rec["purse"] = 5
	tools_rec.erase("wood_look_s")   # the saw look above was a moment ago
	HW.plan(town, t, tools_rec, npc, "house_1")   # no saw he can pay for: no tool trip
	check(town.trade.sold.is_empty() and (tools_rec["tools"] as Array).is_empty() and int(tools_rec["purse"]) == 5 and not tools_rec.has("wood_trip") and not t["homes"]["house_1"].has("wood_day"),
		"a saw he cannot pay for: no walk, nothing bought, the day left for another adult")
	tools_rec["account_copper"] = 200
	t["funds_copper"] = 1000
	tools_rec["wood_look_s"] = town.clock + 60.0
	check(HW.plan(town, t, tools_rec, npc, "house_1").is_empty() and not tools_rec.has("wood_trip"), "looked a moment ago (look_h): no new look yet")
	tools_rec.erase("wood_look_s")
	HW.plan(town, t, tools_rec, npc, "house_1")
	HW.plan(town, t, tools_rec, npc, "house_1")
	check(int(tools_rec["purse"]) == 0 and int(tools_rec["account_copper"]) == 115 and int(tools_rec["account_out"]) == 85 and int(t["funds_copper"]) == 915 and town.books.back()[4] == -85,
		"5 in the purse and 200 on the account: the 90 saw takes the 5, then 85 off the account (the funds pay that part in coin, booked)")
	tools_rec["account_copper"] = 0
	tools_rec["purse"] = 50
	tools_rec["tools"] = []
	t["funds_copper"] = 1000
	t["homes"]["house_1"].erase("wood_day")
	town.staff["w1"] = rec
	town.tools = {"saw": 1, "axe": 1}
	npc["pos"] = Vector3.ZERO

	# No coin for a log, or no hardwood in the yard: no trip, no free log.
	rec["purse"] = 3
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and not rec.has("wood_trip") and int(town.items.piles[7]) == 5, "3 copper for a 4-copper log: no trip")
	rec["purse"] = 50
	t["homes"]["house_1"].erase("wood_day")
	town.items.piles[7] = 0
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and not rec.has("wood_trip"), "no hardwood log in the yard (softwood only): no trip")
	town.items.piles[7] = 5
	t["homes"]["house_1"].erase("wood_day")
	var price: int = maxi(1, ceili(3.0 * float(cfg["trades"]["markup"])))
	var steps: Array = run(town, t, rec, npc, 40)
	check(not steps.is_empty() and (steps[0] as Dictionary).get("goal", Vector3.INF) == Vector3(40.0, 0.0, 21.0), "day off: he walks to the hardwood pile itself, not the yard's centre (%s)" % str(steps[0] if not steps.is_empty() else {}))
	check(int(town.items.piles[7]) == 4 and int(town.items.piles[8]) == 9 and int(rec["purse"]) == 50 - price and int(t["funds_copper"]) == 1000 + price,
		"at the pile: one hardwood log (the softwood untouched), %d copper (R) from his purse into the funds" % price)
	check(HW.wood(t, "house_1") == 24 and not rec.has("wood_trip") and (steps[-1] as Dictionary).is_empty(), "home: sawn and split, 24 firewood on the woodpile, the trip over (%d steps)" % steps.size())
	check(str(town.logs).contains("cut a log into firewood"), "the log line")
	check(HW.plan(town, t, rec, npc, "house_1").is_empty(), "one trip a household a day")

	# Out of hours: none. A trip open over midnight: the bought log is cut at once. The pile empty on the way: no buy.
	town.clock += DAY - 6.0 * 3600.0   # 4:00
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and not rec.has("wood_trip"), "4:00: out of trip_hours, no trip")
	town.clock += 6.0 * 3600.0   # 10:00
	npc["pos"] = Vector3.ZERO
	HW.plan(town, t, rec, npc, "house_1")
	npc["pos"] = Vector3(40.0, 0.0, 21.0)
	HW.plan(town, t, rec, npc, "house_1")
	check(str(rec.get("wood_trip", {}).get("state", "")) == "home", "the log bought, on his way home")
	town.clock += DAY
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and HW.wood(t, "house_1") == 48 and not rec.has("wood_trip"), "a new day before he cut it: the log's 24 firewood go on the pile, the trip ends")
	town.clock += DAY
	npc["pos"] = Vector3.ZERO
	HW.plan(town, t, rec, npc, "house_1")
	var at_go: int = HW.wood(t, "house_1")
	town.clock += DAY
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and HW.wood(t, "house_1") == at_go and not rec.has("wood_trip"), "a new day before he bought the log: no firewood from nothing, the trip ends")
	HW.plan(town, t, rec, npc, "house_1")
	town.clock += 2.5 * 3600.0
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and not rec.has("wood_trip") and HW.wood(t, "house_1") == at_go, "a walk over walk_h (2 game h) to the pile: the trip ends, nothing bought")
	town.clock += DAY - 2.5 * 3600.0
	npc["pos"] = Vector3.ZERO
	HW.plan(town, t, rec, npc, "house_1")
	npc["pos"] = Vector3(40.0, 0.0, 21.0)
	HW.plan(town, t, rec, npc, "house_1")
	town.clock += 2.5 * 3600.0
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and not rec.has("wood_trip") and HW.wood(t, "house_1") == at_go + 24, "the log bought but home out of reach for walk_h: the trip ends, the log is still cut")
	town.clock += DAY - 2.5 * 3600.0
	npc["pos"] = Vector3.ZERO
	HW.plan(town, t, rec, npc, "house_1")
	town.items.piles[7] = 0
	npc["pos"] = Vector3(40.0, 0.0, 21.0)
	var purse: int = int(rec["purse"])
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and not rec.has("wood_trip") and int(rec["purse"]) == purse, "the pile went empty on the way: no log, no pay, the trip ends")
	town.items.piles[7] = 4

	# A full woodpile: no trip, no logs kept.
	t["homes"]["house_1"]["wood"] = need
	town.clock += DAY
	check(HW.keep_logs(town, t) == 0 and HW.plan(town, t, rec, npc, "house_1").is_empty() and not rec.has("wood_trip"), "a full woodpile: no trip, no logs kept")

	# Home cooking takes the woodpile first, also through plan() with no yard firewood (19:00, summer: no fire step, no trip).
	t["homes"]["house_1"]["pantry"] = {"turnip": 3}
	town.yard = {}
	town.clock = float(town._day(town.clock)) * DAY + 19.0 * 3600.0
	var stand: Array = H.fire_spot(town, t, "house_1")
	npc["pos"] = stand[0]
	var cooked: Dictionary = H.plan(town, t, rec, npc, "dinner")
	check(cooked.get("work", false) and HW.wood(t, "house_1") == need - 1, "dinner with raw food and no yard firewood: he roasts on a woodpile firewood (%s)" % str(cooked))
	t["homes"]["house_1"].erase("roast")
	t["homes"]["house_1"].erase("pantry")
	t["homes"]["house_1"]["pantry"] = {"turnip": 3}
	town.yard = {"firewood": 5}
	var before: int = HW.wood(t, "house_1")
	check(H._roast(town, t, rec, "house_1") and HW.wood(t, "house_1") == before - 1 and int(town.yard["firewood"]) == 5, "a roast burns one woodpile firewood, not the yard's")
	t["homes"]["house_1"].erase("roast")
	t["homes"]["house_1"].erase("pantry")

	# Autumn: the notice lines, also through TownWinterSave.lines.
	town.items.season = "autumn"
	t["homes"]["house_1"]["wood"] = 30
	check(HW.lines(town, t) == ["Woodpiles ready for winter: 0 of 1 houses."], "autumn notice: %s" % str(HW.lines(town, t)))
	cfg["winter_save"] = {"on": true, "show_seasons": ["autumn", "winter"]}
	var ws: Array = load("res://src/stream/town_winter_save.gd").lines(town, t)
	check(ws.size() == 2 and str(ws[1]) == "Woodpiles ready for winter: 0 of 1 houses.", "the woodpile line reaches the notice through TownWinterSave.lines: %s" % str(ws))
	cfg.erase("winter_save")

	# Summer evening after the shift: no fire.
	town.items.season = "summer"
	town.items.fire_at = Vector3(-1.35, 0.0, -2.0)
	town.clock = 150.0 * DAY + 19.0 * 3600.0
	check(HW._fire(town, t, rec, npc, "house_1").is_empty() and town.items.lit_puts == 0, "a summer evening: the Fireplace stays out")

	# Winter evening: the Fireplace lit from the woodpile, once a day.
	town.items.season = "winter"
	town.items.fire_at = Vector3(-1.35, 0.0, -2.0)
	town.clock = 200.0 * DAY + 19.0 * 3600.0
	npc["pos"] = Vector3(30.0, 0.0, 0.0)
	var p1: Dictionary = HW.plan(town, t, rec, npc, "house_1")
	check(p1.has("goal"), "19:00 in winter: he walks home to the Fireplace")
	npc["pos"] = p1.get("goal", npc["pos"])
	var p2: Dictionary = HW.plan(town, t, rec, npc, "house_1")
	check(p2.get("work", false) and town.items.lit_puts == 1 and HW.wood(t, "house_1") == 29, "at the Fireplace: 1 firewood in and lit, the woodpile 29")
	check(HW.plan(town, t, rec, npc, "house_1").is_empty(), "once a winter evening")
	check(HW.lines(town, t).is_empty(), "winter, no cold house: no line")
	town.items.light_left = 9000.0
	town.clock += DAY
	HW.plan(town, t, rec, npc, "house_1")
	check(town.items.lit_puts == 1 and HW.wood(t, "house_1") == 29, "next evening it burns well (over one firewood left): refused, no wood used")
	town.clock += DAY
	town.clock = float(town._day(town.clock)) * DAY + 22.5 * 3600.0
	town.items.light_left = 0.0
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and town.items.lit_puts == 1, "22:30: past fire_until_h, no fire step")
	town.clock = float(town._day(town.clock)) * DAY + 19.0 * 3600.0
	check(HW._fire(town, t, {"id": "kid", "name": "Pip"}, npc, "house_1").is_empty() and town.items.lit_puts == 1, "a resident who is not staff does not tend the fire")
	town.items.fire_at = Vector3.INF
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and int(t["homes"]["house_1"]["fire_day"]) == town._day(town.clock) and town.items.lit_puts == 1, "no Fireplace built: nothing to light, no walk, tried once today")
	town.items.fire_at = Vector3(-1.35, 0.0, -2.0)

	# A winter day trip only when the woodpile is empty; Tom keeps logs only for empty woodpiles.
	town.clock = 210.0 * DAY + 10.0 * 3600.0
	check(HW.keep_logs(town, t) == 0 and HW.sale_order(town, t) == ["90", "100"], "winter with firewood left: no logs kept, the full sale order")
	check(HW.plan(town, t, rec, npc, "house_1").is_empty(), "winter with firewood left: no trip (less than the need is fine)")
	t["homes"]["house_1"]["wood"] = 0
	town.clock = 212.0 * DAY + 10.0 * 3600.0
	check(HW.keep_logs(town, t) == 4, "winter with an empty woodpile: logs kept for it again (%d)" % HW.keep_logs(town, t))
	npc["pos"] = Vector3.ZERO
	var p3: Dictionary = HW.plan(town, t, rec, npc, "house_1")
	check(p3.has("goal") and rec.has("wood_trip"), "winter with an empty woodpile: the log trip")
	rec.erase("wood_trip")

	# No firewood on a winter evening: cold only when the fire is out too.
	town.clock = 212.0 * DAY + 19.0 * 3600.0
	town.items.light_left = 3000.0
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and not t["homes"]["house_1"].has("cold_day"), "no firewood but the fire still burns: not cold")
	town.clock = 213.0 * DAY + 19.0 * 3600.0
	town.items.light_left = 0.0
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and int(t["homes"]["house_1"]["cold_day"]) == 213, "no firewood and the fire out: the house is cold tonight")
	check(str(town.logs).contains("is cold tonight") and HW.lines(town, t) == ["Cold houses tonight: 1."], "the log line and the notice: %s" % str(HW.lines(town, t)))
	var n_logs: int = town.logs.size()
	HW.plan(town, t, rec, npc, "house_1")
	check(town.logs.size() == n_logs, "the cold house is logged once a night")

	# A house of only a guard: no logs kept for it (he never fetches), the hardwood still sells.
	t["homes"] = {"house_2": {"ids": ["g1"], "owed": 0}}
	t["house_2"] = {"state": "built", "anchor": [30.0, 0.0, 0.0]}
	town.staff["g1"] = {"id": "g1", "name": "Rolf", "role": "guard"}
	town.items.season = "autumn"
	check(HW.keep_logs(town, t) == 0 and HW.sale_order(town, t) == ["90", "100"], "a guard-only house: no logs kept, the full sale order")

	town.family.town = null
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
