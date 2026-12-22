extends SceneTree

# NPC families slice H1 (plan /mnt/project-files/design/NPC_FAMILIES_PLAN.md v5; town_family.gd, data/npcs/family.json): a house owner
# with the owed sum in the purse pays it off by his enterprising; an enterprising worker who owes keeps his copper unless a tool is
# missing; the town news lines reach the board's Notices and leave after news_days; the family fields roll the same on every load.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_family.gd

const TownScript := preload("res://src/stream/server_town.gd")
const TownFamily := preload("res://src/stream/town_family.gd")
const DAY := 86400.0

var failures: int = 0
var clock: float = 100.0 * DAY + 7.0 * 3600.0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.ground_height = func(_x, _z): return 10.0
	town.setup("")
	var fam = TownFamily.new(town)
	check(int(fam.cfg.get("save_from", 0)) == 70 and (fam.cfg.get("family_names", []) as Array).size() >= 20, "family.json loads")

	town.staff["fa_npc1"] = {"id": "fa_npc1", "town": "fa", "name": "Bryn", "role": "worker", "slot": 0, "purse": 700, "enterprising": 100}
	town.staff["fa_npc2"] = {"id": "fa_npc2", "town": "fa", "name": "Sela", "role": "worker", "slot": 1, "purse": 700, "enterprising": 0, "body": "body_2"}
	town.staff["fa_npc3"] = {"id": "fa_npc3", "town": "fa", "name": "Odo", "role": "worker", "slot": 2, "purse": 100, "enterprising": 100}
	town.staff["fa_npc4"] = {"id": "fa_npc4", "town": "fa", "name": "Ida", "role": "worker", "slot": 3, "purse": 900, "enterprising": 100, "body": "body_2"}
	var t: Dictionary = {"id": "fa", "name": "Family Town", "founded_unix": 1234, "staff": ["fa_npc1", "fa_npc2", "fa_npc3", "fa_npc4"], "log": [], "funds_copper": 50,
		"homes": {"house_1": {"ids": ["fa_npc1"], "owed": 600}, "house_2": {"ids": ["fa_npc2"], "owed": 600}, "house_3": {"ids": ["fa_npc3"], "owed": 600},
			"house_4": {"ids": ["fa_npc4"], "owed": 600}},
		"house_1": {"state": "built"}, "house_2": {"state": "built"}, "house_3": {"state": "built"}, "house_4": {"state": "site"}}
	town.towns = [t]

	# Pay off: only the built house whose owner holds the sum and is enterprising enough.
	fam.pay_day(t)
	check(int(t["homes"]["house_1"]["owed"]) == 0 and int(town.staff["fa_npc1"]["purse"]) == 100, "Bryn (enterprising 100, 700 copper) pays off his house")
	check(int(t["funds_copper"]) == 650, "the town funds take the 600 copper (%d)" % int(t["funds_copper"]))
	check(int(t["homes"]["house_2"]["owed"]) == 600, "Sela (enterprising 0) keeps paying by the day")
	check(int(t["homes"]["house_3"]["owed"]) == 600, "Odo (100 copper) cannot pay 600")
	check(int(t["homes"]["house_4"]["owed"]) == 600, "Ida's house is not built yet: nothing to pay off")
	var fname: String = str(town.staff["fa_npc1"]["family_name"])
	check(fname != "" and (fam.cfg["family_names"] as Array).has(fname), "Bryn has a family name from the list (%s)" % fname)
	var lines: Array = fam.news_lines(t)
	check(lines.size() == 1 and str(lines[0]) == "Bryn %s paid off his house." % fname, "the news line (%s)" % str(lines))
	check(str(t["log"]).contains("paid off his house (600 copper)"), "the town log names the sum")

	# The board's Notices show the news first.
	var notes: Array = town.board.notices(t, 1)
	check(not notes.is_empty() and str(notes[0]) == str(lines[0]), "Notices start with the news (%s)" % str(notes))

	# A woman's line says "her"; news is newest first.
	clock += DAY
	t["house_4"]["state"] = "built"
	fam.pay_day(t)
	lines = fam.news_lines(t)
	check(lines.size() == 2 and str(lines[0]).begins_with("Ida ") and str(lines[0]).ends_with("paid off her house."), "Ida's line is first and says her (%s)" % str(lines))

	# A line one day short of news_days still shows; at news_days it leaves. Notices show at most news_max lines.
	clock += float(int(fam.cfg["news_days"]) - 2) * DAY
	check(fam.news_lines(t).size() == 2, "news 1 day short of news_days still shows")
	var keep: Array = t["news"].duplicate(true)

	for n in int(fam.cfg["news_max"]) + 3:
		fam.add_news(t, "line %d" % n)

	check(fam.news_lines(t).size() == int(fam.cfg["news_max"]) and str(fam.news_lines(t)[0]) == "line %d" % (int(fam.cfg["news_max"]) + 2), "at most news_max lines, newest first")
	t["news"] = keep
	clock += 2.0 * DAY
	check(fam.news_lines(t).is_empty(), "news older than news_days is not shown")
	fam.pay_day(t)
	check((t.get("news", []) as Array).is_empty(), "pay_day drops the old news")

	# Saving: an enterprising owner who still owes keeps his copper, unless a main tool is missing.
	town.staff["fa_npc3"]["tools"] = [{"id": "stone_axe", "class": "axe", "uses": 100.0}, {"id": "wooden_hoe", "class": "hoe", "uses": 100.0}, {"id": "wooden_shovel", "class": "shovel", "uses": 100.0}]
	var classes: Array = town._role_classes("worker")

	for cls in classes:
		if town.tools_of(town.staff["fa_npc3"], str(cls)) <= 0:
			town.staff["fa_npc3"]["tools"].append({"id": "x_" + str(cls), "class": str(cls), "uses": 100.0})

	check(fam.saving(t, town.staff["fa_npc3"]), "Odo (enterprising 100, owes, has his tools) saves")
	check(not fam.saving(t, town.staff["fa_npc2"]), "Sela (enterprising 0) does not save")
	check(not fam.saving(t, town.staff["fa_npc1"]), "Bryn owes nothing: he does not save")
	town.staff["fa_npc5"] = {"id": "fa_npc5", "town": "fa", "name": "Wat", "role": "worker", "slot": 4, "purse": 0, "enterprising": 100, "tools": town.staff["fa_npc3"]["tools"].duplicate(true)}
	t["homes"]["house_3"]["ids"].append("fa_npc5")
	check(not fam.saving(t, town.staff["fa_npc5"]), "Wat lives in Odo's house but does not own it: he does not save (only the owner's purse pays)")

	check(not classes.is_empty(), "a worker has main tool classes")

	if not classes.is_empty():
		town.staff["fa_npc3"]["tools"] = (town.staff["fa_npc3"]["tools"] as Array).filter(func(x): return str(x["class"]) != str(classes[0]))
		check(not fam.saving(t, town.staff["fa_npc3"]), "Odo with a main tool missing still walks to buy it")

	# Enterprising 50: the roll is a chance, not a threshold. In 40 towns about half the owners pay off on the first day.
	var hits: int = 0

	for n in 40:
		var tt: Dictionary = {"id": "fb%d" % n, "founded_unix": 1000 + n, "log": [], "funds_copper": 0, "homes": {"house_1": {"ids": ["fb_owner"], "owed": 600}}, "house_1": {"state": "built"}}
		town.staff["fb_owner"] = {"id": "fb_owner", "name": "Mid", "role": "worker", "purse": 600, "enterprising": 50}
		fam.pay_day(tt)
		hits += 1 if int(tt["homes"]["house_1"]["owed"]) == 0 else 0

	check(hits > 5 and hits < 35, "enterprising 50 pays off about half the time (%d of 40 towns)" % hits)

	# The family fields roll the same on every load (own seed), whatever the order.
	var a: Dictionary = {"id": "fa_npc9"}
	var b: Dictionary = {"id": "fa_npc9"}
	fam.fill(t, a)
	fam.fill(t, {"id": "fa_npc8"})
	fam.fill(t, b)
	check(int(a["enterprising"]) == int(b["enterprising"]) and str(a["family_name"]) == str(b["family_name"]), "the same record gets the same values")
	check(int(a["enterprising"]) >= 0 and int(a["enterprising"]) <= 100, "enterprising is 0..100")
	var loaded: Dictionary = JSON.parse_string(JSON.stringify(t))   # a saved town reads its numbers back as floats
	var c: Dictionary = {"id": "fa_npc9"}
	fam.fill(loaded, c)
	check(int(c["enterprising"]) == int(a["enterprising"]) and str(c["family_name"]) == str(a["family_name"]), "the same values after a save and load (founded_unix read as a float)")
	var seen: Dictionary = {}
	var sum: int = 0

	for n in 40:
		var r: Dictionary = {"id": "fa_npc%d" % (n + 10)}
		fam.fill(t, r)
		seen[str(r["family_name"])] = true
		sum += int(r["enterprising"])

	check(seen.size() >= 12, "40 records get many family names (%d)" % seen.size())
	check(sum > 30 * 40 and sum < 70 * 40, "enterprising sits near the middle on average (%.1f)" % (sum / 40.0))

	print("test_town_family: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
