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

	for d in cfg.get("days_off", []):
		if int(d) == week_day:
			return false   # JSON numbers are floats: compared as ints (Lane A #2709: [5.0, 6.0].has(5) is false, the town had no days off)

	return true


# A wage today for rec (the pay loop): his own work day, or a role that works the days off (days_off_work: the inn, the temple, the guards).
static func pay_day(town, seconds: float, t: Dictionary, rec: Dictionary) -> bool:
	return str(rec.get("role", "")) in town.cfg.get("days_off_work", []) or work_day(town, seconds, t, rec)
