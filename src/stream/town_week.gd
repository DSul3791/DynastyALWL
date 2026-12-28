extends RefCounted

# The town's week (Dave 21 Dec 2026: "set the marker thats day 1. get to work for 5 days, then take 2 days off"; R-NPC-TOWN-DAYS-OFF). Day 1 is
# the day the flag went in; days_off are the week's days counted from 0 there. No town: the world's own day count.
# Staggered (town.json stagger_days_off; coordinator pick 27 Dec 2026, Lane A 702c4c02: days 5 and 6 stopped the whole town): each worker keeps
# 5 on and 2 off, his week shifted by his hire slot, so about 2 in 7 are off each day and the town itself never stops (rec {}: always a work day).


static func work_day(town, seconds: float, t: Dictionary, rec: Dictionary) -> bool:
	var cfg: Dictionary = town.cfg
	var week: int = int(cfg.get("week_days", 7))
	var day: int = town._day(seconds) - (town._day(float(t["founded_s"])) if t.has("founded_s") and bool(cfg.get("week_from_founding", true)) else 0)

	if bool(cfg.get("stagger_days_off", false)):
		if rec.is_empty():
			return true   # the town: open every day

		if rec.has("hired_s") and town._day(seconds) - town._day(float(rec["hired_s"])) < week - (cfg.get("days_off", []) as Array).size():
			return true   # his first work days (Lane A da20ac34: 2 of the 3 first workers were off on day 0 and day 1; the camp waited 2 days for 1 log)

		day += posmod(int(rec.get("slot", 0)), week)

	var week_day: int = posmod(day, week)
	var offs: Array = cfg.get("days_off", [])

	if bool(cfg.get("stagger_days_off", false)) and str(rec.get("role", "")) in cfg.get("split_days_off", []) and offs.size() == 2:
		return week_day != posmod(int(offs[0]), week) and week_day != posmod(int(offs[0]) + 3, week)   # never 2 in a row (Lane A 5b93b701: Tom, the only buyer, off d5 and d6)

	var backups: Array = cfg.get("buy_backup", [])

	if bool(cfg.get("stagger_days_off", false)) and not backups.is_empty() and str(rec.get("role", "")) == str(backups[0]) and offs.size() == 2:
		var tom_day: int = day - posmod(int(rec.get("slot", 0)), week) + posmod(int(_manager(town, t).get("slot", 0)), week)
		var o: int = int(offs[0])
		var tw: int = posmod(tom_day, week)
		return tw != posmod(o + 1, week) and tw != posmod(o + 4, week)   # the Store Master: the day after each of Tom's (Lane A 656d3011: Tom, Pax and he all off d5, no round)

	for d in offs:
		if int(d) == week_day:
			return false   # JSON numbers are floats: compared as ints (Lane A #2709: [5.0, 6.0].has(5) is false, the town had no days off)

	return true


# The town's manager record ({} none).
static func _manager(town, t: Dictionary) -> Dictionary:
	for id in t.get("staff", []):
		var r: Dictionary = town.staff.get(str(id), {})

		if str(r.get("role", "")) == "manager":
			return r

	return {}


# True when rec walks the buying and selling round today (_sell_round): Tom on his work day; on his day off the first of buy_backup
# (the Store Master, then Pax) who works today (coordinator 28 Dec 2026, Lane A 5b93b701: no buys on Tom's 2 days off; the smith stood 6 h).
static func buyer(town, t: Dictionary, rec: Dictionary) -> bool:
	var role: String = str(rec.get("role", ""))

	if role == "manager":
		return _fit(town, rec)

	var backups: Array = town.cfg.get("buy_backup", [])

	if not role in backups or not _fit(town, rec):
		return false

	for id in t.get("staff", []):
		var other: Dictionary = town.staff.get(str(id), {})
		var other_role: String = str(other.get("role", ""))

		if other_role == "manager" and _fit(town, other):
			return false   # Tom buys

		if other_role in backups and backups.find(other_role) < backups.find(role) and _fit(town, other):
			return false   # an earlier backup buys

	return true


# Works today and is not sick or on leave (both are paid, but ServerTown._plan_of keeps them at home: review #3136).
static func _fit(town, rec: Dictionary) -> bool:
	return town._working_today(rec) and (town.healer == null or town.healer.sick_kind(str(rec.get("id", ""))) == "") and (town.family == null or not town.family.on_leave(rec))


# A wage today for rec (the pay loop): his own work day, or a role that works the days off (days_off_work: the inn, the temple, the guards).
static func pay_day(town, seconds: float, t: Dictionary, rec: Dictionary) -> bool:
	return str(rec.get("role", "")) in town.cfg.get("days_off_work", []) or work_day(town, seconds, t, rec)
