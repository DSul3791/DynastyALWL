extends SceneTree

# Winter savings W1 (src/stream/town_winter_save.gd; plan /mnt/project-files/design/WINTER_SAVINGS_PLAN.md 3.1-3.2): the winter need at
# the inn and in a house, the days counted in winter, short or ready, the notice line, off by default. Real town.json; a fake town.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_winter_save.gd

const W := preload("res://src/stream/town_winter_save.gd")
const DAY := 86400.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeItems:
	var season: String = "summer"

	func _season_of(_pos: Vector3) -> String:
		return season


class FakeFamily:
	var payers: Dictionary = {}   # house -> [ids]
	var in_relief: Dictionary = {}
	var town

	func _payers(_t: Dictionary, hh: Dictionary) -> Array:
		return (payers.get(str(hh.get("w", "")), []) as Array).map(func(id): return town.staff[str(id)])

	func age(_r: Dictionary) -> int:
		return -1   # no ages in the fake: every resident counts as an adult

	func stage(_a: int) -> String:
		return "adult"

	func relief(_t: Dictionary, w: String) -> bool:
		return bool(in_relief.get(w, false))


class FakeTown:
	var cfg: Dictionary = {}
	var items = FakeItems.new()
	var family = FakeFamily.new()
	var staff: Dictionary = {}
	var clock: float = 100.0 * 86400.0

	func _now() -> float:
		return clock

	func _day(s: float) -> int:
		return int(floor(s / 86400.0))

	func _home_of(t: Dictionary, id: String) -> String:
		for w in t.get("homes", {}):
			if (t["homes"][w].get("ids", []) as Array).has(id):
				return str(w)

		return ""

	func _on_output(rec: Dictionary) -> bool:
		return (cfg.get("pay", {}).get("roles", []) as Array).has(str(rec.get("role", "")))


func _init() -> void:
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town.json"))
	var town := FakeTown.new()
	town.family.town = town
	town.cfg = cfg
	cfg.erase("winter_save")
	cfg.erase("home_wood")   # the woodpile line has its own test (test_town_home_wood)
	var t: Dictionary = {"id": "ws", "staff": ["a", "b", "c", "d", "e"], "works": [], "homes": {}}
	town.staff = {"a": {"id": "a", "role": "worker", "account_copper": 0, "purse": 0}}
	check(W.need(town, t, town.staff["a"]) == 0 and not W.short(town, t, town.staff["a"]) and W.lines(town, t).is_empty(), "off by default (no winter_save block): no need, never short, no line")

	cfg["winter_save"] = {"on": true, "show_seasons": ["autumn", "winter"]}
	var meals: int = int(cfg["day"]["meals_copper"])
	var night: int = int(cfg["pay"]["inn_night_copper"])
	var wd: int = int(cfg["food"]["winter_days"])
	check(W.need(town, t, town.staff["a"]) == wd * meals, "at the inn before it stands: %d days of meals (%d)" % [wd, W.need(town, t, town.staff["a"])])
	t["works"] = ["inn"]
	check(W.need(town, t, town.staff["a"]) == wd * (meals + night), "the inn stands and he is on output pay: meals and the inn night, %d x %d = %d" % [wd, meals + night, W.need(town, t, town.staff["a"])])
	town.staff["b"] = {"id": "b", "role": "fisher", "account_copper": 0, "purse": 0}
	check(W.need(town, t, town.staff["b"]) == wd * meals, "a tradesperson pays no inn night (_pay_inn): meals only")

	# Short and ready: his account (never below 0) and purse together.
	town.staff["a"]["account_copper"] = wd * (meals + night) - 10
	town.staff["a"]["purse"] = 9
	check(W.short(town, t, town.staff["a"]), "1 copper under the need: short")
	town.staff["a"]["purse"] = 10
	check(not W.short(town, t, town.staff["a"]), "account + purse at the need: ready")
	town.staff["b"]["account_copper"] = -500
	town.staff["b"]["purse"] = wd * meals
	check(not W.short(town, t, town.staff["b"]), "a negative account counts as 0, not against his purse")

	# A house: mortgage (up to what is owed) + the household's meals, split over the payers.
	t["homes"] = {"house_1": {"w": "house_1", "ids": ["c", "d", "e"], "owed": 100}}
	town.staff["c"] = {"id": "c", "role": "worker", "account_copper": 0, "purse": 0}
	town.staff["d"] = {"id": "d", "role": "worker", "account_copper": 0, "purse": 0}
	town.staff["e"] = {"id": "e", "role": "worker", "account_copper": 0, "purse": 0}
	town.family.payers = {"house_1": ["c", "d"]}
	var rations: int = 6   # 3 adults, 2 rations each (the fake family gives no ages: TownFood.household_rations counts each one an adult)
	var food: int = ceili(float(wd * meals * rations) / 2.0)
	var want: int = ceili(float(100 + food) / 2.0)
	check(W.need(town, t, town.staff["c"]) == want and W.need(town, t, town.staff["d"]) == want, "a payer: (mortgage up to the 100 owed + the household's meals %d) / 2 payers = %d (%d)" % [food, want, W.need(town, t, town.staff["c"])])
	check(W.need(town, t, town.staff["e"]) == 0, "a resident who is not a payer: no need")
	t["homes"]["house_1"]["owed"] = 5000
	check(W.need(town, t, town.staff["c"]) == ceili(float(wd * int(cfg["houses"]["day_copper"]) + food) / 2.0), "owed more than the winter: winter_days x the mortgage")
	town.family.in_relief = {"house_1": true}
	check(W.need(town, t, town.staff["c"]) == ceili(float(food) / 2.0), "family relief pauses the mortgage: meals only")
	town.family.in_relief = {}

	# Winter: the days left.
	town.items.season = "winter"
	check(W.need(town, t, town.staff["a"]) == wd * (meals + night) and int(t["winter_save"]["start"]) == town._day(town.clock), "the first winter day: all %d days, the start kept" % wd)
	town.clock += 30.0 * DAY
	check(W.need(town, t, town.staff["a"]) == (wd - 30) * (meals + night), "30 winter days later: %d days left (%d)" % [wd - 30, W.need(town, t, town.staff["a"])])
	town.clock += float(wd - 30) * DAY
	check(W.days(town, t) == 0 and int(t["winter_save"]["start"]) == town._day(town.clock) - wd, "the winter's day winter_days + 1 (a winter of 91.25 days): 0 left, no restart (review fc4f682b)")
	town.clock += float(wd) * DAY
	check(W.days(town, t) == wd and int(t["winter_save"]["start"]) == town._day(town.clock), "2 x winter_days after the start: a new winter count (%d)" % W.days(town, t))
	town.items.season = "spring"
	check(W.days(town, t) == wd and not (t["winter_save"] as Dictionary).has("start"), "out of winter: all days again, the start cleared")

	# The notice line: autumn and winter only.
	check(W.lines(town, t).is_empty(), "spring: no line")
	town.items.season = "autumn"
	var lines: Array = W.lines(town, t)
	check(lines.size() == 1 and str(lines[0]) == "Ready for winter: 3 of 5 people have their winter savings.", "autumn: a and b hold their need, e has none, c and d hold nothing: %s" % str(lines))

	town.family.town = null   # break the fake town <-> family loop before exit
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
