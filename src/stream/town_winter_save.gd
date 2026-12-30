extends RefCounted
# Winter savings (Dave 30 Dec 2026 21:44Z, cmsg_01CXrz1MQazDDtx9aw4upYFp4aJkmPLm54UWGS4pnCzTKr: "npcs need to save enough money, firewood,
# resources etc to get through the winter"; plan /mnt/project-files/design/WINTER_SAVINGS_PLAN.md v1.0 3.1-3.2, slice W1; coordinator
# approved the picks 30 Dec 22:00Z).
# - The winter need: the money an NPC needs for the days counted (all food.winter_days out of winter; in winter the winter days left).
#   At the inn (no house): days x (day.meals_copper + the inn night, only when he pays it now: the inn stands and he is on output pay).
#   In a house: days x the mortgage (up to what the house still owes; none in family relief) + days x the household's meals (meals_copper
#   for 2 rations, TownFood.household_rations), split evenly over the house's payers. A resident who is not a payer: none.
# - His money: his town account (never below 0) and his purse.
# - Nothing is held back today: a staff member's only spends are needs (meals, bed, mortgage, pantry food) and work gear (the shop walk
#   buys only better tools, backpacks and the cart; review fc4f682b: holding it back stopped all gear for about 480 work days). So the
#   money over his needs and gear already stays on his account. short() is the floor for any later spend that is not a need or gear
#   (plan 3.2), and the notice shows who is ready. Goodwill gives first, as before.
# - The notice (TownReserve.lines), in winter_save.show_seasons: "Ready for winter: n of m people have their winter savings."
# Numbers in town.json "winter_save" are the thread's picks; on false (the default) turns it off.

const TownFood := preload("res://src/stream/town_food.gd")


static func _c(town) -> Dictionary:
	return town.cfg.get("winter_save", {})


static func on(town) -> bool:
	return bool(_c(town).get("on", false))


# The days the need counts. In winter t.winter_save.start keeps the first winter day seen; a gap of 2 x winter_days or more is a new
# winter (review fc4f682b: one winter can span winter_days + 1 town days, so its last day must not restart the count).
# shortcut: a town whose first look comes in mid-winter (founded then) counts all winter_days that winter, not the calendar's days left.
static func days(town, t: Dictionary) -> int:
	var wd: int = int(town.cfg.get("food", {}).get("winter_days", 91))
	var book: Dictionary = t.get("winter_save", {})

	if TownFood.season(town, t) != "winter":
		book.erase("start")
		return wd

	var today: int = town._day(town._now())

	if not book.has("start") or today - int(book["start"]) >= wd * 2:
		book["start"] = today
		t["winter_save"] = book

	return maxi(wd - (today - int(book["start"])), 0)


# The copper he needs for the winter (0 when off).
static func need(town, t: Dictionary, rec: Dictionary) -> int:
	if not on(town) or rec.is_empty():
		return 0

	var d: int = days(town, t)
	var meals: int = int(town.cfg.get("day", {}).get("meals_copper", 16))
	var id: String = str(rec.get("id", ""))
	var home: String = town._home_of(t, id)

	if home == "":
		var night: int = 0

		if (t.get("works", []) as Array).has("inn") and town._on_output(rec):
			night = int(town.cfg.get("pay", {}).get("inn_night_copper", 5))

		return d * (meals + night)

	var hh: Dictionary = t["homes"][home]
	var payers: Array = town.family._payers(t, hh)

	if not payers.any(func(p): return str(p.get("id", "")) == id):
		return 0

	var mortgage: int = 0 if town.family.relief(t, home) else mini(d * int(town.cfg.get("houses", {}).get("day_copper", 3)), maxi(int(hh.get("owed", 0)), 0))
	var per: int = maxi(int(town.cfg.get("food", {}).get("rations_day", 2)), 1)
	var food: int = ceili(float(d * meals * TownFood.household_rations(town, t, rec)) / float(per))
	return ceili(float(mortgage + food) / float(payers.size()))


static func money(rec: Dictionary) -> int:
	return maxi(int(rec.get("account_copper", 0)), 0) + int(rec.get("purse", 0))


static func short(town, t: Dictionary, rec: Dictionary) -> bool:
	return on(town) and money(rec) < need(town, t, rec)


static func lines(town, t: Dictionary) -> Array:
	if not on(town) or not (_c(town).get("show_seasons", ["autumn", "winter"]) as Array).has(TownFood.season(town, t)):
		return []

	var ready: int = 0
	var all: int = 0

	for id in t.get("staff", []):
		var rec: Dictionary = town.staff.get(str(id), {})

		if rec.is_empty():
			continue

		all += 1

		if not short(town, t, rec):
			ready += 1

	var out: Array = [] if all == 0 else ["Ready for winter: %d of %d people have their winter savings." % [ready, all]]
	return out + load("res://src/stream/town_home_wood.gd").lines(town, t)   # W2: woodpiles, cold houses (loaded: town_home_wood preloads this file)
