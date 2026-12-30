extends SceneTree

# NPC families slice H1 (plan /mnt/project-files/design/NPC_FAMILIES_PLAN.md v5; town_family.gd, data/npcs/family.json): a house owner
# with the owed sum in the purse pays it off by his enterprising; an enterprising worker who owes keeps his copper unless a tool is
# missing; the town news lines reach the board's Notices and leave after news_days; the family fields roll the same on every load.
# Slice H2: sex on every record (Marga reads as a woman), the match score and kin bar, weddings by the pay-day roll (no vendors, no new
# hires), each wedding move case, the house order (an empty built house first, the couple first), a married innkeeper's house, couples
# paying off together, and _home_of after each move. Slice F1: ages from the hire day (the same on reload), stage names, the talk header,
# vendors with no age, the news at a stage change or a round age (each once, none for an old save's first fill), the report line.
# Slice F2: old houses keep 2 beds and family houses get child beds; each conception gate blocks; the month chance by age; a birth (record,
# bed, name, news); child food from the purse (the yard path is test_town's); relief pauses births, no copper moves, one short line; a
# 3-game-year run keeps the funds whole. Slice F3: the family line (single, couple, children, a baby, expecting), the gift window, one step
# per character and event, a cheap gift, no food, the larder gets the gift, the household report lines. (The H1 staff are hired in the far future: no match in the H1 checks.)
#   godot --headless --path . --script res://src/worldgen/tools/test_town_family.gd

const TownScript := preload("res://src/stream/server_town.gd")
const TownFamily := preload("res://src/stream/town_family.gd")
const DAY := 86400.0


class GiftTable:
	func entry(item: String) -> Dictionary:
		return {"bread": {"kind": "food", "value": 6}, "berries": {"kind": "food", "value": 2, "sell_lot": 1}, "stone": {"kind": "material", "value": 1}}.get(item, {})

	func id_of(n: int) -> String:
		return {1: "bread", 2: "berries", 3: "stone"}.get(n, "")


class GiftInv:
	var numbers: Array = []
	var counts: Array = []

	func maturing_at(_i: int) -> bool:
		return false

	func take_from_slot(i: int, n: int) -> Dictionary:
		var got: int = mini(n, int(counts[i]))
		counts[i] = int(counts[i]) - got
		var num: int = int(numbers[i])

		if int(counts[i]) <= 0:
			numbers[i] = 0

		return {"number": num, "count": got}


class GiftItems:
	var table = GiftTable.new()
	var inv = GiftInv.new()
	var reps: Array = []
	var piled: Dictionary = {}
	var _dirty: bool = false

	func crew_pile_goods(pile: int, _at: Vector3, number: int, count: int, _town: String) -> int:
		piled[number] = int(piled.get(number, 0)) + count
		return pile if pile >= 0 else 900

	func inventory_of(_peer: int):
		return inv

	func _snapshot(_inv) -> Array:
		return []

	func _send_changes(_peer: int, _inv, _before: Array) -> void:
		pass

	func key_of(peer: int) -> String:
		return "key%d" % peer

	func _shown_name(peer: int) -> String:
		return "Mara" if peer == 1 else "Jon"

	func add_rep(peer: int, npc_id: String, points: int) -> void:
		reps.append([peer, npc_id, points])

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
	town.cfg["winter_save"] = {"on": false}   # the payoff rule alone; winter savings (W1) are checked in _w1
	check(int(fam.cfg.get("save_from", 0)) == 70 and (fam.cfg.get("family_names", []) as Array).size() >= 20, "family.json loads")

	town.staff["fa_npc1"] = {"id": "fa_npc1", "town": "fa", "hired_s": 1e12, "name": "Bryn", "role": "worker", "slot": 0, "purse": 700, "enterprising": 100}
	town.staff["fa_npc2"] = {"id": "fa_npc2", "town": "fa", "hired_s": 1e12, "name": "Sela", "role": "worker", "slot": 1, "purse": 700, "enterprising": 0, "body": "body_2"}
	town.staff["fa_npc3"] = {"id": "fa_npc3", "town": "fa", "hired_s": 1e12, "name": "Odo", "role": "worker", "slot": 2, "purse": 100, "enterprising": 100}
	town.staff["fa_npc4"] = {"id": "fa_npc4", "town": "fa", "hired_s": 1e12, "name": "Ida", "role": "worker", "slot": 3, "purse": 900, "enterprising": 100, "body": "body_2"}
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

	_h2(town, fam)
	_f1(town, fam)
	_f2(town, fam)
	_f3(town, fam)
	_w1(town, fam)
	print("test_town_family: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)


func _staff(town, id: String, name: String, extra: Dictionary) -> Dictionary:
	var rec: Dictionary = {"id": id, "town": "fc", "name": name, "role": "worker", "slot": 0, "purse": 0, "hired_s": 0.0,
		"traits": {"sociability": 50, "compassion": 50}}
	rec.merge(extra, true)
	town.staff[id] = rec
	return rec


func _h2(town, fam) -> void:
	# Sex on every record: from the body; a moved-in vendor from family.json vendor_sex.
	var men: Dictionary = _staff(town, "fc_m", "Bryn", {})
	var wom: Dictionary = _staff(town, "fc_w", "Sela", {"body": "body_2"})
	var marga: Dictionary = _staff(town, "marga", "Marga", {"vendor": true})
	var odd: Dictionary = _staff(town, "fc_v", "Vend", {"vendor": true})
	var t: Dictionary = {"id": "fc", "founded_unix": 77, "staff": [], "log": [], "funds_copper": 0, "homes": {}}

	for r in [men, wom, marga, odd]:
		fam.fill(t, r)

	check(str(men["sex"]) == "m" and str(wom["sex"]) == "f" and town._sex(marga) == "f" and town._sex(odd) == "m", "sex on every record; Marga reads as a woman")

	# Score and kin bar.
	var a: Dictionary = _staff(town, "fc_a", "Ann", {"body": "b", "role": "baker", "traits": {"sociability": 80, "compassion": 70}})
	var b: Dictionary = _staff(town, "fc_b", "Bo", {"role": "worker", "traits": {"sociability": 60, "compassion": 50}})
	t["homes"] = {"house_1": {"ids": ["fc_a"], "owed": 600}}
	check(fam.score(t, a, b) == 90, "score apart: 100 - 20 + (60 - 50) = 90 (%d)" % fam.score(t, a, b))
	t["homes"]["house_1"]["ids"].append("fc_b")
	check(fam.score(t, a, b) == 110, "score in one house: +20 (%d)" % fam.score(t, a, b))
	t["homes"] = {}
	check(fam.score(t, a, b) == 110, "both at the inn: +20")
	check(fam.kin({"id": "x", "parents": ["p"]}, {"id": "y", "parents": ["p", "q"]}) and fam.kin({"id": "x", "parents": ["y"]}, {"id": "y"})
		and not fam.kin(a, b), "kin: a shared parent or parent and child; no parents, no kin")

	# Weddings by the pay-day roll: Ann and Bo (score 110: 12% a pay) wed in time; Marga (a vendor) and a new hire never do.
	_staff(town, "fc_new", "Newt", {"hired_s": 1e12, "traits": {"sociability": 80, "compassion": 100}})
	t["staff"] = ["fc_a", "fc_b", "marga", "fc_new"]
	var day0: int = town._day(town._now())

	for d in 200:
		fam.match_day(t, day0 + d)

		if not t.get("couples", {}).is_empty():
			break

	var couple: Dictionary = t.get("couples", {}).values()[0] if not t.get("couples", {}).is_empty() else {}
	check(not couple.is_empty() and (couple["ids"] as Array).has("fc_a") and (couple["ids"] as Array).has("fc_b") and int(couple["wants"]) >= 0 and int(couple["wants"]) <= 2,
		"Ann and Bo marry by the roll (%s)" % str(t.get("couples", {})))
	check(fam.spouse_of(t, "fc_a") == "fc_b" and not fam.married(t, "marga") and not fam.married(t, "fc_new"), "no vendor or new hire marries")
	var said: String = "%s and %s marry." % [fam.full_name(town.staff[str(couple.get("ids", ["", ""])[0])]), fam.full_name(town.staff[str(couple.get("ids", ["", ""])[1])])] if not couple.is_empty() else "?"
	check(fam.news_lines(t).has(said) and str(t["log"]).contains("marry"), "the wedding is in the news and the log (%s)" % str(fam.news_lines(t)))
	var again: int = t["couples"].size()

	for d in 50:
		fam.match_day(t, day0 + 300 + d)

	check(t["couples"].size() == again, "married people do not marry again")

	# Wedding move cases.
	var s: Dictionary = {}

	for n in 8:
		s[n] = _staff(town, "fd_%d" % n, "P%d" % n, {"hired_s": float(n)})

	var u: Dictionary = {"id": "fd", "founded_unix": 5, "staff": s.values().map(func(r): return r["id"]), "log": [], "funds_copper": 0,
		"homes": {"house_1": {"ids": ["fd_0"], "owed": 600}, "house_2": {"ids": ["fd_2"], "owed": 600}, "house_3": {"ids": ["fd_3"], "owed": 250},
			"house_4": {"ids": ["fd_5", "fd_6"], "owed": 600}},
		"house_1": {"state": "built"}, "house_2": {"state": "built"}, "house_3": {"state": "built"}, "house_4": {"state": "built"}}
	town.towns = [u]
	check(town._home_of(u, "fd_1") == "", "fd_1 has no home yet")
	fam.wedding(u, "fd_0", "fd_1")
	check(u["homes"]["house_1"]["ids"] == ["fd_0", "fd_1"] and town._home_of(u, "fd_1") == "house_1", "one has a house with a free bed: the other moves in")
	fam.wedding(u, "fd_3", "fd_2")
	check(u["homes"]["house_2"]["ids"] == ["fd_2", "fd_3"] and (u["homes"]["house_3"]["ids"] as Array).is_empty() and int(u["homes"]["house_3"]["owed"]) == 250
		and town._home_of(u, "fd_3") == "house_2", "both own: the senior spouse's house; the other returns to the town with its owed sum (%s)" % str(u["homes"]))
	fam.wedding(u, "fd_5", "fd_7")
	check(u["homes"]["house_4"]["ids"] == ["fd_6"] and town._home_of(u, "fd_5") == "" and town._home_of(u, "fd_7") == "",
		"the house is full (an old housemate): the couple goes to the inn; the housemate keeps it (%s)" % str(u["homes"]["house_4"]))

	u["homes"]["house_4"]["ids"] = ["fd_5", "fd_6"]   # the move alone (fd_5 is wed already in this test)
	fam._wedding_move(u, "fd_6", "fd_5")
	check(u["homes"]["house_4"]["ids"] == ["fd_5", "fd_6"], "old housemates who marry stay in their house")
	u["homes"]["house_4"]["ids"] = ["fd_6"]

	# House order: the empty built house first, to the couple before a more senior single.
	var homeless: Array = [s[4], s[5], s[7]]
	check(fam.next_household(u, homeless) == ["fd_5", "fd_7"], "the couple goes before the senior single")
	check(fam.take_empty(u, homeless) and u["homes"]["house_3"]["ids"] == ["fd_5", "fd_7"] and town._home_of(u, "fd_7") == "house_3", "the empty built house goes to them")
	check(not fam.take_empty(u, [s[4]]), "no empty house left")
	check(fam.next_household(u, [s[4]]) == ["fd_4"], "then the senior single")

	# A married innkeeper gets a house; a single one does not.
	s[4]["role"] = "innkeeper"
	check(fam.skips_house(u, s[4]), "a single innkeeper sleeps at the inn")
	u["couples"]["c_x"] = {"ids": ["fd_4", "zz"], "wed_day": 0, "wants": 0}
	check(not fam.skips_house(u, s[4]), "a married innkeeper gets a house")

	# A couple pays off together: both purses, the higher enterprising; the news names both.
	s[0]["purse"] = 400
	s[0]["enterprising"] = 0
	s[1]["purse"] = 300
	s[1]["enterprising"] = 100
	u["homes"]["house_2"]["owed"] = 0
	u["homes"]["house_3"]["owed"] = 0
	u["homes"]["house_4"]["owed"] = 0
	fam.pay_day(u)
	check(int(u["homes"]["house_1"]["owed"]) == 0 and int(s[0]["purse"]) == 0 and int(s[1]["purse"]) == 100 and int(u["funds_copper"]) == 600,
		"the couple pays 600 from 400 + 300, the larger purse first (%d, %d)" % [int(s[0]["purse"]), int(s[1]["purse"])])
	check(str(fam.news_lines(u)[0]).ends_with("paid off their house."), "the news line names the couple (%s)" % str(fam.news_lines(u)))
	s[1]["tools"] = []
	u["homes"]["house_1"]["owed"] = 100
	s[1]["enterprising"] = 100

	for cls in town._role_classes("worker"):
		s[1]["tools"].append({"id": "x_" + str(cls), "class": str(cls), "uses": 100.0})

	check(fam.saving(u, s[1]), "the owner's spouse saves for the house too")

	# Gate review H2: a spouse's debt is not wiped by a payoff; the other purse must hold it all.
	s[0]["purse"] = 700
	s[1]["purse"] = -100
	u["homes"]["house_1"]["owed"] = 600
	s[0]["enterprising"] = 100
	var funds0: int = int(u["funds_copper"])
	fam.pay_day(u)
	check(int(s[0]["purse"]) == 100 and int(s[1]["purse"]) == -100 and int(u["funds_copper"]) == funds0 + 600, "a purse in debt keeps its debt (%d, %d)" % [int(s[0]["purse"]), int(s[1]["purse"])])

	# Plan 5.2 gate: two who neither live together nor do the same work never match.
	var v: Dictionary = {"id": "fg", "founded_unix": 3, "staff": ["fg_a", "fg_b"], "log": [], "funds_copper": 0, "homes": {"house_1": {"ids": ["fg_a"], "owed": 600}}, "house_1": {"state": "built"}}
	_staff(town, "fg_a", "Far", {"role": "baker", "traits": {"sociability": 50, "compassion": 100}})
	_staff(town, "fg_b", "Away", {"body": "b", "role": "worker", "traits": {"sociability": 50, "compassion": 100}})

	for d in 300:
		fam.match_day(v, d)

	check(v.get("couples", {}).is_empty(), "a housed baker and a worker at the inn never marry")

	# Cost: 50 singles match in well under a frame.
	var big: Dictionary = {"id": "fe", "founded_unix": 9, "staff": [], "log": [], "funds_copper": 0, "homes": {}}

	for n in 50:
		_staff(town, "fe_%d" % n, "Q%d" % n, {"body": "b"} if n % 2 == 0 else {}).merge({"traits": {"sociability": n * 2, "compassion": 100 - n}}, true)
		big["staff"].append("fe_%d" % n)

	var t0: int = Time.get_ticks_usec()
	fam.match_day(big, 999)
	var us: int = Time.get_ticks_usec() - t0
	check(us < 50000, "50 singles match in %d us" % us)


func _f1(town, fam) -> void:
	var t: Dictionary = {"id": "fh", "founded_unix": 55, "staff": ["fh_a", "fh_b", "fh_v"], "log": [], "funds_copper": 0, "homes": {}}
	var a: Dictionary = _staff(town, "fh_a", "Bryn", {"hired_s": clock})
	var b: Dictionary = _staff(town, "fh_b", "Sela", {"body": "b", "hired_s": clock - 40.0 * DAY})
	var v: Dictionary = _staff(town, "fh_v", "Marga", {"vendor": true})
	var today: int = int(floor(clock / DAY))

	for r in [a, b, v]:
		fam.fill(t, r)

	var age_a: int = fam.age(a)
	check(age_a >= 20 and age_a <= 30, "a new hire is 20 to 30 (%d)" % age_a)
	check(int(a["born_day"]) <= today - 20 * 365 and int(a["born_day"]) > today - 31 * 365, "born_day lies 20 to 31 years back (%d)" % int(a["born_day"]))
	check(fam.age(v) == -1 and not v.has("born_day"), "a moved-in vendor has no age")
	var again: Dictionary = {"id": "fh_a", "hired_s": clock}
	fam.fill(t, again)
	check(int(again["born_day"]) == int(a["born_day"]), "an old save gets the same born_day on load")
	check(int(a["age_said"]) == age_a, "the first fill tells no news (age_said %d)" % int(a["age_said"]))
	var keep: float = clock
	clock += 400.0 * DAY   # an old save loaded more than a game year later: the age comes from the hire day, so it is a year more
	var late: Dictionary = {"id": "fh_a", "hired_s": keep}
	fam.fill(t, late)
	check(int(late["born_day"]) == int(a["born_day"]) and fam.age(late) == age_a + 1, "a later load keeps born_day (%d) and the age grows" % fam.age(late))
	var back: Dictionary = JSON.parse_string(JSON.stringify(late))   # a save turns ints into floats
	var news0: int = (t.get("news", []) as Array).size()
	fam.fill(t, back)
	check(fam.age(back) == age_a + 1 and str(fam.said_name(t, back)).contains(", %d, " % (age_a + 1)), "a saved record reads the same age (%s)" % fam.said_name(t, back))
	clock = keep
	check((t.get("news", []) as Array).size() == news0, "a load tells no news")

	check(fam.stage(0) == "child" and fam.stage(17) == "child" and fam.stage(18) == "young adult" and fam.stage(29) == "young adult", "stages to 29")
	check(fam.stage(30) == "adult" and fam.stage(49) == "adult" and fam.stage(50) == "elder" and fam.stage(90) == "elder", "stages from 30")
	check(fam.said_name(t, a) == "Bryn %s, %d, %s" % [a["family_name"], age_a, fam.stage(age_a)], "the talk header (%s)" % fam.said_name(t, a))
	check(fam.said_name(t, v) == fam.full_name(v), "a vendor's header is the name only")

	# The talk header lands on the NPC (ServerTown adds it; tag sets said_name).
	town.npcs = load("res://src/stream/server_npcs.gd").new()
	town.npcs.add_town_npc("fh_a", "Bryn", "worker", "worker", Vector3.ZERO)
	fam.tag(t, a)
	check(str(town.npcs.npcs["fh_a"].get("said_name", "")) == fam.said_name(t, a), "tag sets said_name on the NPC")
	town.npcs.add_town_npc("fh_v", "Marga", "vendor", "vendor", Vector3.ZERO)
	fam.tag(t, v)
	check(not town.npcs.npcs["fh_v"].has("said_name"), "a moved-in vendor keeps its own name")

	# News: 29 -> 30 is a stage change; 39 -> 40 a round age; 40 -> 41 nothing; each line once.
	t["news"] = []
	a["born_day"] = today - 30 * 365
	a["age_said"] = 29
	b["sex"] = "f"
	b["born_day"] = today - 40 * 365
	b["age_said"] = 39
	fam.ages_day(t)
	var lines: Array = (t["news"] as Array).map(func(n): return str(n["text"]))
	check(lines.has("Bryn %s turns 30. He is an adult now." % a["family_name"]), "stage news (%s)" % str(lines))
	check(lines.has("Sela %s turns 40." % b["family_name"]) and lines.size() == 2, "round-age news, nothing else (%s)" % str(lines))
	fam.ages_day(t)
	check((t["news"] as Array).size() == 2, "each age is told once")
	b["born_day"] = today - 41 * 365
	fam.ages_day(t)
	check((t["news"] as Array).size() == 2 and int(b["age_said"]) == 41, "41 tells nothing")
	a["born_day"] = today - 50 * 365
	fam.ages_day(t)
	check(str((t["news"] as Array).back()["text"]) == "Bryn %s turns 50. He is an elder now." % a["family_name"], "elder news says an elder")

	# A record with its own born_day and no age_said (F2 births) starts telling from its next age.
	var kid: Dictionary = _staff(town, "fh_k", "Tam", {"born_day": today - 18 * 365})
	t["staff"].append("fh_k")
	var n0: int = (t["news"] as Array).size()
	fam.ages_day(t)
	check(int(kid.get("age_said", -1)) == 18 and (t["news"] as Array).size() == n0, "no news for the age it came with")
	t["staff"].erase("fh_k")

	# The admin report line.
	var said: String = fam.ages_said(t)
	check(said == "\nAges: 1 adult, 1 elder (oldest Bryn %s, 50)." % a["family_name"], "the report line (%s)" % said)
	check(fam.ages_said({"staff": ["fh_v"]}) == "", "no line with no aged residents")


func _f2(town, fam) -> void:
	town.cfg["houses"]["works"]["plan"] = "res://data/npcs/plans/house_family.json"
	town.cfg["houses"]["plan_old"] = "res://data/npcs/plans/house.json"
	check(fam._beds_owed({"jobs": [{"works": "beds_h1", "state": "open"}]}, "beds_h1") and not fam._beds_owed({"jobs": [{"works": "beds_h1", "state": "done"}]}, "beds_h1")
		and fam._beds_owed({"jobs": [], "beds_h1": {"state": "built", "left_out": [[1, 0.0, 0.0, 0.0, "linen"]]}}, "beds_h1"),
		"a child beds order stays while a bed is left out or its rest order is open; with it done it can end (#3030 review)")
	var day0: int = int(floor(clock / DAY))
	var men: Dictionary = _staff(town, "fk_m", "Bryn", {"sex": "m", "last_wage": 25, "purse": 50, "hired_s": clock, "traits": {"sociability": 60, "compassion": 40}})
	var wom: Dictionary = _staff(town, "fk_w", "Sela", {"sex": "f", "body": "b", "last_wage": 25, "purse": 50, "hired_s": clock, "traits": {"sociability": 40, "compassion": 80}})
	var t: Dictionary = {"id": "fk", "founded_unix": 21, "staff": ["fk_m", "fk_w"], "log": [], "funds_copper": 1000, "paydays": 50,
		"homes": {"house_1": {"ids": ["fk_m", "fk_w"], "owed": 0}, "house_2": {"ids": [], "owed": 0}}, "house_1": {"state": "site"}, "house_2": {"state": "built"},
		"couples": {"c1": {"ids": ["fk_m", "fk_w"], "wed_day": day0, "wants": 2}}}
	fam.fill(t, men)
	fam.fill(t, wom)
	check(int(wom["fertile_to"]) >= 45 and int(wom["fertile_to"]) <= 55 and not men.has("fertile_to"), "a woman's fertile_to is 45 to 55 (%d)" % int(wom["fertile_to"]))
	fam.homes_fill(t)
	check(str(t["homes"]["house_1"]["plan"]) == "family" and str(t["homes"]["house_2"]["plan"]) == "old", "a house laid before F2 keeps the old plan")
	var t2: Dictionary = {"id": "fq", "family_day": 5, "homes": {"house_9": {"ids": []}}, "house_9": {"state": "built"}}
	fam.homes_fill(t2)
	check(str(t2["homes"]["house_9"]["plan"]) == "family", "a house laid and built after the first F2 day is a family house")
	check(fam.house_beds(t, "house_1") == 4 and fam.house_beds(t, "house_2") == 2, "family house 4 beds, old house 2 (%d, %d)" % [fam.house_beds(t, "house_1"), fam.house_beds(t, "house_2")])
	check(fam.adults_in(t, "house_1") == 2, "two adults in house_1")

	# Each gate blocks.
	wom["born_day"] = day0 - 25 * 365
	men["born_day"] = day0 - 27 * 365
	check(fam.conceive_block(t, "c1", day0) == "no built house", "a house still a site blocks")
	t["house_1"]["state"] = "built"
	check(fam.conceive_block(t, "c1", day0) == "", "a married couple in a built family house can conceive (%s)" % fam.conceive_block(t, "c1", day0))
	t["homes"]["house_1"]["plan"] = "old"
	check(fam.conceive_block(t, "c1", day0) == "no free child bed", "an old house has no child bed")
	t["homes"]["house_1"]["plan"] = "family"
	t["couples"]["c1"]["wants"] = 0
	check(fam.conceive_block(t, "c1", day0) == "enough children", "wants 0 blocks")
	t["couples"]["c1"]["wants"] = 2
	wom["born_day"] = day0 - 56 * 365
	check(fam.conceive_block(t, "c1", day0) == "mother's age", "a mother past fertile_to")
	wom["born_day"] = day0 - 25 * 365
	men["last_wage"] = 16
	wom["last_wage"] = 16
	check(fam.conceive_block(t, "c1", day0) == "short of money", "no surplus for child food")
	men["last_wage"] = 25
	wom["last_wage"] = 25
	men["purse"] = -2000
	check(fam.relief(t, "house_1") and fam.conceive_block(t, "c1", day0) == "short of money", "relief blocks births")
	men["purse"] = 50
	men["sex"] = "f"
	check(fam.conceive_block(t, "c1", day0) == "same sex or gone", "a same-sex couple does not conceive")
	men["sex"] = "m"

	# The month chance by age.
	check(is_equal_approx(fam.month_chance(25, 50, 30), 0.06) and is_equal_approx(fam.month_chance(40, 50, 30), 0.035), "month chance 6% at 25, 3.5% at 40")
	check(is_equal_approx(fam.month_chance(46, 50, 30), 0.01) and fam.month_chance(50, 50, 30) == 0.0 and fam.month_chance(17, 50, 30) == 0.0, "1% at 46, 0 at fertile_to and under 18")
	check(is_equal_approx(fam.month_chance(25, 50, 61), 0.03), "a father over 60 halves it")

	# Conception and birth (a sure roll for the test).
	fam.cfg["month_top"] = 1.0
	fam.day_step(t, day0)
	check(int(wom.get("due_day", 0)) == day0 + 274, "a sure roll: due in 274 days (%d)" % int(wom.get("due_day", 0)))
	check(fam.conceive_block(t, "c1", day0 + 1) == "pregnant", "no second pregnancy")
	clock += 250.0 * DAY
	check(fam.on_leave(wom) and not fam.on_leave(men), "the mother is on leave in the last 30 days")
	fam.day_step(t, day0 + 250)
	check((t.get("people", {}) as Dictionary).is_empty(), "no birth before the due day")
	clock += 24.0 * DAY
	fam.day_step(t, day0 + 274)
	var kids: Array = fam.children_of(t, "c1")
	check(kids.size() == 1, "a child is born on the due day (%d)" % kids.size())
	var kid: Dictionary = kids[0] if not kids.is_empty() else {}
	check(str(kid.get("id", "")) == "fk_p1" and int(t.get("next_person", 0)) == 2 and str(kid.get("family_name", "")) == str(men["family_name"]), "the record (%s)" % str(kid))
	check((t["homes"]["house_1"]["ids"] as Array).has("fk_p1") and fam.house_of(t, "fk_p1") == "house_1", "the child sleeps in the parents' house")
	check(int(wom["due_day"]) == 0 and int(wom["last_birth_day"]) == day0 + 274, "the mother's due day is cleared")
	var line: String = "Bryn and Sela %s have a %s, %s." % [men["family_name"], "daughter" if str(kid.get("sex", "")) == "f" else "son", str(kid.get("name", ""))]
	check(str((t["news"] as Array).back()["text"]) == line, "the birth news (%s)" % str((t["news"] as Array).back()))
	check((t["people"] as Dictionary).size() == 1, "the child is a t.people record (town_growth.gd residents counts t.people, PR #2930)")
	check(fam.conceive_block(t, "c1", day0 + 300) == "a birth within a year", "a year between births")
	for k in kid.get("traits", {}):
		check(int(kid["traits"][k]) >= 0 and int(kid["traits"][k]) <= 100, "trait %s in range" % k)
	check(fam.age(kid) == 0 and fam.stage(fam.age(kid)) == "child", "a newborn is 0, a child")
	check(fam.adults_in(t, "house_1") == 2 and fam.house_beds(t, "house_1") == 4, "the child takes a child bed, not an adult bed")

	# Child food: the purse pays 4 copper to the town kitchen when the yard has no food.
	var purse0: int = int(men["purse"]) + int(wom["purse"])
	var funds0: int = int(t["funds_copper"])
	clock += 1.0 * DAY
	fam.day_step(t, day0 + 275)
	check(int(men["purse"]) + int(wom["purse"]) == purse0 - 4 and int(t["funds_copper"]) == funds0 + 4, "child food: 4 copper from a parent to the town")
	# Relief: the funds above the reserve feed the child; no purse charge.
	men["purse"] = -3000
	purse0 = int(men["purse"]) + int(wom["purse"])
	funds0 = int(t["funds_copper"])
	fam.day_step(t, day0 + 276)
	check(int(men["purse"]) + int(wom["purse"]) == purse0 and int(t["funds_copper"]) == funds0, "relief: the town kitchen feeds the child, no copper moves (%d)" % (int(t["funds_copper"]) - funds0))
	t["funds_copper"] = 0
	t["paydays"] = 0
	var logs0: int = (t["log"] as Array).size()
	fam.day_step(t, day0 + 277)
	t["paydays"] = 50
	check(str(t["log"]).contains("short of food"), "relief below the reserve: nobody is charged, a log line")
	var shorts: int = (t["log"] as Array).slice(logs0).filter(func(l): return str(l).contains("short of food")).size()
	check(shorts == 1, "the short line comes once (%d)" % shorts)
	men["purse"] = 50
	t["funds_copper"] = 1000

	# Catch-up: at most catch_days a call; family_day set.
	check(int(t["family_day"]) == day0 + 277, "family_day kept")
	var far: Dictionary = {"id": "fz", "family_day": 10, "homes": {}, "couples": {}}
	fam.day_step(far, 1000)
	check(int(far["family_day"]) == 1000, "a long gap catches up at most catch_days and ends on today")
	# A save and load (JSON floats) keeps the F2 state working.
	var back: Dictionary = JSON.parse_string(JSON.stringify(t))
	check(fam.children_of(back, "c1").size() == 1 and str(back["homes"]["house_1"]["plan"]) == "family" and int(back["family_day"]) == day0 + 277, "the F2 state reloads")
	check(fam.homes_said(t).contains("1 children"), "report line (%s)" % fam.homes_said(t))

	# F2c: a child beds order that stands makes a family house; one refused frees the house for a retry later.
	var u: Dictionary = {"id": "fb", "homes": {"house_1": {"ids": ["fk_m"], "plan": "old", "beds_order": "beds_house_1"}}, "beds_house_1": {"state": "built"}, "works": ["beds_house_1"], "log": []}
	fam.child_beds_step(u, 10)
	check(str(u["homes"]["house_1"]["plan"]) == "family" and not u.has("beds_house_1") and (u["works"] as Array).is_empty() and str((u["news"] as Array).back()["text"]).contains("has child beds now"), "a standing order makes a family house")
	u["homes"]["house_1"] = {"ids": ["fk_m"], "plan": "old", "beds_order": "beds_house_1"}
	u["beds_house_1"] = {"state": "site"}
	fam.child_beds_step(u, 10)
	check(str(u["homes"]["house_1"]["plan"]) == "old" and not u["homes"]["house_1"].has("beds_order") and int(u["homes"]["house_1"]["beds_retry"]) == 17, "a refused order: retry in 7 days")

	# 3 game years at the real chance: purses earn their wages, the funds never go below their start less relief; births stay within wants.
	fam.cfg["month_top"] = 0.06
	var start: int = day0 + 278
	var t0: int = Time.get_ticks_usec()
	for d in range(start, start + 3 * 365):
		clock = float(d) * DAY + 7.0 * 3600.0
		men["purse"] = int(men["purse"]) + 6   # each adult clears about 6 a day (plan 5.4)
		wom["purse"] = int(wom["purse"]) + 6
		fam.day_step(t, d)
	var us: int = Time.get_ticks_usec() - t0
	check(fam.children_of(t, "c1").size() <= 2, "births stop at wants (%d)" % fam.children_of(t, "c1").size())
	check(int(t["funds_copper"]) >= 1000, "the funds are never drained by child food (%d)" % int(t["funds_copper"]))
	check(not fam.relief(t, "house_1"), "the household stays out of relief")
	check(us < 2000000, "3 game years of days in %d us" % us)
	print("F2: 3 years -> %d children, purses %d/%d, %d us" % [fam.children_of(t, "c1").size(), int(men["purse"]), int(wom["purse"]), us])


func _f3(town, fam) -> void:
	var talk: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town_talk.json"))
	var wired: Array = []

	for role in (talk["roles"] as Dictionary):
		var nodes: Dictionary = talk["roles"][role]["nodes"]
		var asks: bool = nodes.values().any(func(n): return n is Dictionary and (n.get("choices", []) as Array).any(func(c): return str(c.get("goto", "")) == "family"))
		var says: bool = (nodes.get("family", {}).get("effects", []) as Array).any(func(e): return str(e.get("family", "")) == "talk")
		var gives: bool = (nodes.get("family_gift", {}).get("effects", []) as Array).any(func(e): return str(e.get("family", "")) == "gift")

		if not (asks and says and gives):
			wired.append(role)

	check(wired.is_empty() and not (talk["roles"]["manager"]["nodes"]["post"]["choices"] as Array).any(func(c): return str(c.get("goto", "")) == "family"),
		"town_talk: every role asks \"Your family?\" with the talk and gift effects, off Tom's full first page (not wired: %s)" % str(wired))
	var day0: int = int(floor(clock / DAY))
	var bryn: Dictionary = _staff(town, "fm_b", "Bryn", {"sex": "m", "role": "worker", "hired_s": clock, "town": "fm", "born_day": day0 - 27 * 365, "family_name": "Miller"})
	var sela: Dictionary = _staff(town, "fm_s", "Sela", {"sex": "f", "body": "b", "role": "smith", "hired_s": clock, "town": "fm", "born_day": day0 - 26 * 365 - 10, "family_name": "Cole"})
	var odo: Dictionary = _staff(town, "fm_o", "Odo", {"sex": "m", "role": "miner", "hired_s": clock, "town": "fm", "born_day": day0 - 40 * 365, "family_name": "Fenwick"})
	var t: Dictionary = {"id": "fm", "name": "Gift Town", "founded_unix": 3, "staff": ["fm_b", "fm_s", "fm_o"], "log": [], "funds_copper": 0, "family_day": day0,
		"homes": {"house_1": {"ids": ["fm_b", "fm_s"], "owed": 412, "plan": "family"}}, "house_1": {"state": "built"},
		"couples": {"c1": {"ids": ["fm_b", "fm_s"], "wed_day": day0 - 100, "wants": 2}}}
	town.towns.append(t)
	check(fam.family_line(t, odo) == "I am Odo Fenwick, 40. No family of my own yet.", "a single's line (%s)" % fam.family_line(t, odo))
	check(fam.family_line(t, sela) == "I am Sela Cole, 26. My husband Bryn works the roads.", "a wife's line (%s)" % fam.family_line(t, sela))
	sela["due_day"] = day0 + 100
	check(fam.family_line(t, bryn) == "I am Bryn Miller, 27. My wife Sela works the forge. We are expecting a child.", "expecting (%s)" % fam.family_line(t, bryn))
	sela["due_day"] = 0
	t["people"] = {"fm_p1": {"id": "fm_p1", "name": "Tam", "sex": "m", "born_day": day0 - 4 * 365, "parents": ["fm_s", "fm_b"], "couple": "c1"},
		"fm_p2": {"id": "fm_p2", "name": "Nell", "sex": "f", "born_day": day0 - 10, "parents": ["fm_s", "fm_b"], "couple": "c1"}}
	check(fam.family_line(t, bryn).ends_with("Our children are Tam, 4 and Nell, 0."), "two children (%s)" % fam.family_line(t, bryn))
	t["people"].erase("fm_p1")
	check(fam.family_line(t, bryn).ends_with("We have a baby daughter, Nell."), "a baby (%s)" % fam.family_line(t, bryn))

	# The gift window: the newest event (the birth 10 days ago).
	var ev: Dictionary = fam.gift_event(t, sela)
	check(str(ev.get("key", "")) == "birth_fm_p2" and str(ev.get("child", "")) == "Nell", "the newest event is Nell's birth (%s)" % str(ev))
	check(fam.gift_event(t, odo).is_empty(), "no event for a single")
	t["people"]["fm_p2"]["born_day"] = day0 - 72
	check(fam.gift_event(t, sela).is_empty(), "72 game days after the birth (and the wedding 100 days ago): no event")
	t["people"]["fm_p2"]["born_day"] = day0 - 71
	check(str(fam.gift_event(t, sela).get("key", "")) == "birth_fm_p2", "71 days after: still the birth")
	t["people"]["fm_p2"]["born_day"] = day0 - 10

	var gi: GiftItems = GiftItems.new()
	var items0 = town.items
	town.items = gi
	gi.inv.numbers = [3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 1]
	gi.inv.counts = [5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 2]
	check(fam.effect(1, "fm_o", "gift") == "Thank you, but there is nothing to mark now." and int(gi.inv.counts[10]) == 3, "no event: nothing taken")
	check(fam.effect(1, "fm_s", "talk").begins_with("I am Sela Cole, 26."), "effect talk says the family line")
	check(fam.effect(1, "fm_s", "gift") == "Thank you, but we have nowhere to keep it yet." and int(gi.inv.counts[10]) == 3, "no yard yet: nothing taken")
	t["yard"] = {"x": 0.0, "z": 0.0, "dir": 0.0, "half_l": 10.0, "half_w": 10.0, "piles": {}, "goods": []}
	var said: String = fam.effect(1, "fm_s", "gift")
	check(said == "Thank you, that is kind." and int(gi.inv.counts[10]) == 2 and gi.reps.is_empty(), "berries (2 copper): taken, thanks only (%s)" % said)
	gi.inv.numbers[10] = 0
	gi.inv.counts[10] = 0
	said = fam.effect(1, "fm_s", "gift")
	check(said == "For Nell? Thank you, Mara. We will not forget it." and gi.reps == [[1, "fm_s", 1]] and int(gi.inv.counts[11]) == 1, "bread (6 copper): one step (%s)" % said)
	check(int(gi.piled.get(1, 0)) == 1 and int(gi.piled.get(2, 0)) == 1 and gi._dirty, "the gifts go to the town larder piles (%s)" % str(gi.piled))
	said = fam.effect(1, "fm_b", "gift")
	check(said == "Thank you, that is kind." and gi.reps.size() == 1, "the same character for the same event: thanks only")
	gi.inv.numbers[11] = 1
	gi.inv.counts[11] = 1
	said = fam.effect(2, "fm_b", "gift")
	check(said == "For Nell? Thank you, Jon. We will not forget it." and gi.reps.size() == 2, "a friend gives too and gets the step")
	gi.inv.numbers = [3]
	gi.inv.counts = [5]
	check(fam.effect(1, "fm_s", "gift") == "You have no food to give." and int(gi.inv.counts[0]) == 5, "no food: nothing taken")
	town.items = items0

	# The household report lines.
	(t["homes"]["house_1"]["ids"] as Array).append("fm_p2")
	var said2: String = fam.homes_said(t)
	check(said2.contains("Miller: Bryn 27, Sela 26, Nell 0 (house_1, owed 412)"), "the household line (%s)" % said2)
	# Old gift lists go after gift_days.
	t["gifts"]["birth_gone"] = ["key9"]
	fam._prune_gifts(t, day0)
	check(t["gifts"].has("birth_fm_p2") and not t["gifts"].has("birth_gone"), "an event gone or too old drops its gift list")
	town.towns.erase(t)


# Winter savings W1 (coordinator 30 Dec 2026 22:29Z: savings first): no early payoff while a payer is short of his winter need.
func _w1(town, fam) -> void:
	var rec: Dictionary = _staff(town, "fw_npc1", "Hal", {"town": "fw", "purse": 700, "enterprising": 100})
	var t: Dictionary = {"id": "fw", "name": "Winter Town", "founded_unix": 1234, "staff": ["fw_npc1"], "log": [], "funds_copper": 0,
		"homes": {"house_1": {"ids": ["fw_npc1"], "owed": 600}}, "house_1": {"state": "built"}}
	town.cfg["winter_save"] = {"on": true}
	var need: int = preload("res://src/stream/town_winter_save.gd").need(town, t, rec)
	fam.pay_day(t)
	check(need > 700 and int(t["homes"]["house_1"]["owed"]) == 600 and int(rec["purse"]) == 700, "W1: Hal holds 700 for a 600 payoff but needs %d for the winter: no early payoff" % need)
	var need_after: int = need - mini(91 * 3, 600)   # with the house paid off, no mortgage in the need
	clock += DAY
	rec["purse"] = need_after + 599
	fam.pay_day(t)
	check(int(t["homes"]["house_1"]["owed"]) == 600, "W1: a payoff that would leave him 1 copper under his need after it (%d): no payoff" % need_after)
	clock += DAY
	rec["purse"] = need_after + 600
	fam.pay_day(t)
	check(int(t["homes"]["house_1"]["owed"]) == 0 and int(rec["purse"]) == need_after, "W1: his need after the payoff (no mortgage, %d) and the 600: he pays off" % need_after)

	# A couple: the larger purse pays all; that payer must keep his own need, not the pair's sum.
	var a: Dictionary = _staff(town, "fw_npc2", "Ada", {"town": "fw", "purse": 1800, "enterprising": 100})
	var b: Dictionary = _staff(town, "fw_npc3", "Bo", {"town": "fw", "purse": 1750, "enterprising": 100})
	t["staff"].append_array(["fw_npc2", "fw_npc3"])
	t["homes"]["house_2"] = {"ids": ["fw_npc2", "fw_npc3"], "owed": 600}
	t["house_2"] = {"state": "built"}
	t["couples"] = {"c_w": {"ids": ["fw_npc2", "fw_npc3"], "wed_day": 0, "wants": 0}}
	var pair: Array = fam._payers(t, t["homes"]["house_2"])
	t["homes"]["house_2"]["owed"] = 0
	var each: int = preload("res://src/stream/town_winter_save.gd").need(town, t, a) if pair.size() == 2 else 0
	t["homes"]["house_2"]["owed"] = 600
	check(pair.size() == 2 and not fam._keeps_winter(t, "house_2", pair, 600), "W1 couple: the pair holds 3550 (enough together), but Ada pays the 600 from 1800 and keeps 1200, under her own need %d: no payoff (pair %d)" % [each, pair.size()])
	a["purse"] = each + 600
	b["purse"] = each
	check(fam._keeps_winter(t, "house_2", pair, 600), "W1 couple: each keeps %d after Ada pays: the payoff may go" % each)
	town.cfg["winter_save"] = {"on": false}
