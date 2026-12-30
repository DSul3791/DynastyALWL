extends RefCounted
# Hard times (food plan /mnt/project-files/design/FOOD_SYSTEM_PLAN.md v1.1 3.11, slice F8a; Dave approved the plan 29 Dec 2026 19:48Z).
# - Larder days = the larder's kcal (TownFood.larder_kcal) / the eaters' day (a staff day each staff member, a ration each child).
# - Levels: green, hard_times.yellow_days (10) days or more; yellow under it; red under red_days (3); black when the larder and the reserve
#   are both empty. t.food_level holds the level; a change goes in the log.
# - Once a day (TownTrades.ledger_day, after the wage pay):
#   yellow: the reserve gives one eaters' day of food to the larder (TownReserve.release);
#   red and black: the reserve gives what the larder lacks of yellow_days, and the temple pantry gives one eaters' day of larder food to the
#   larder (the soup line at dinner: the town's table eats it); the notice says "Food is short." for the day (TownReserve.lines, t.food_short)
#   and the larder's days and level (t.food_days, t.food_level; food plan 3.15).
#   A released reserve food is held back_days (TownReserve), so the keeper does not fill it again from the larder at once.
# - The same levels for any cause (winter, raids, a bad harvest). No NPC dies (R-CORE-NO-DEATH): a short meal is the old unfed day.
# shortcut: at yellow Tom does not buy at the market first yet (the inn does, F4c); black does not share a day's intake between tables.
# shortcut: the soup line is the pantry's food into the larder, not a bowl handed out at the temple.
# Numbers in town.json "hard_times" are the thread's picks, open to Dave.

const TownFood := preload("res://src/stream/town_food.gd")
const TownReserve := preload("res://src/stream/town_reserve.gd")
const TownGoodwill := preload("res://src/stream/town_goodwill.gd")   # the pantry kcal (admin report)


static func _c(town) -> Dictionary:
	return town.cfg.get("hard_times", {})


# The eaters' day in kcal: a staff day each staff member, a ration each child (t.people).
static func eaters_kcal(town, t: Dictionary) -> int:
	return (t.get("staff", []) as Array).size() * TownFood.day_kcal(town) + (t.get("people", {}) as Dictionary).size() * TownFood.ration_kcal(town)


# Days of food on the larder.
static func larder_days(town, t: Dictionary) -> float:
	return float(TownFood.larder_kcal(town, t)) / float(maxi(eaters_kcal(town, t), 1))


static func level(town, t: Dictionary) -> String:
	var days: float = larder_days(town, t)

	if days <= 0.0 and TownReserve.kcal(town, t) <= 0:
		return "black"

	if days < float(_c(town).get("red_days", 3.0)):
		return "red"

	if days < float(_c(town).get("yellow_days", 10.0)):
		return "yellow"

	return "green"


# Tom's answer to "How is the town's food?" (food plan 3.15; TownNotice choice, town_board effect "food"): the notice's food lines.
static func tom_says(town, t: Dictionary) -> String:
	var lines: Array = TownReserve.lines(town, t)
	return "\n".join(lines) if not lines.is_empty() else "I have not counted the larder yet. Ask me again tomorrow."


# The admin town report's food part (food plan 3.15): the level, the larder's kcal and days, the reserve's kcal and fill, the pantry's kcal.
static func said(town, t: Dictionary) -> String:
	if _c(town).is_empty():
		return ""

	var target: int = TownReserve.target_kcal(town, t)
	var res: int = TownReserve.kcal(town, t)
	var b: Dictionary = t.get("food_book", {})
	var sold: Dictionary = b.get("sold", {})
	var sales: Array = sold.keys().map(func(n): return "%s %d" % [str(n), int(sold[n])])
	return " Food %s: larder %d kcal (%.1f days), reserve %d kcal (%d%%), pantry %d kcal. Last %d days: alms in %d copper, pantry in %d kcal, out %d kcal; market sales (copper): %s." % [
		level(town, t), TownFood.larder_kcal(town, t), floorf(larder_days(town, t) * 10.0) / 10.0, res, mini(floori(100.0 * float(res) / float(target)), 100) if target > 0 else 0,
		TownGoodwill.pantry_kcal(town, t), int(b.get("days", 0)), int(b.get("alms_in", 0)), int(b.get("pantry_in", 0)), int(b.get("pantry_out", 0)), ", ".join(sales) if not sales.is_empty() else "none"]


# Once a day: the level, then the reserve and the soup line by it.
static func day(town, t: Dictionary) -> void:
	if _c(town).is_empty():
		return

	var lvl: String = level(town, t)
	var day_kcal: int = eaters_kcal(town, t)
	var bk: Dictionary = t.get("food_book", {"days": 0})
	t["food_book"] = {"days": 1} if int(bk.get("days", 0)) >= int(_c(town).get("book_days", 7)) else bk.merged({"days": int(bk.get("days", 0)) + 1}, true)   # the report's week (TownGoodwill.book)

	if lvl == "yellow":
		TownReserve.release(town, t, day_kcal)
	elif lvl == "red" or lvl == "black":
		TownReserve.release(town, t, int(float(_c(town).get("yellow_days", 10.0)) * float(day_kcal)) - TownFood.larder_kcal(town, t))
		_soup_line(town, t, day_kcal)

	t["food_short"] = lvl == "red" or lvl == "black"   # the notice's "Food is short." for the day, even once the help lifts the level
	lvl = level(town, t)   # after the help
	t["food_short"] = bool(t["food_short"]) or lvl == "red" or lvl == "black"
	t["food_days"] = floorf(larder_days(town, t) * 10.0) / 10.0   # the notice's larder line (TownReserve.lines); down, so 9.96 days says 9.9, not a green-looking 10.0

	if lvl != str(t.get("food_level", "green")):
		town._log(t, "Food level: %s (%.1f days of food on the larder)" % [lvl, larder_days(town, t)])
		t["food_level"] = lvl
		town._dirty = true


# The temple pantry's larder food (TownFood.foods: what the staff eat), up to want_kcal, into the larder (the yard's goods pile), the oldest
# lot first; other food (raw meat, fish) stays in the pantry. The kcal moved.
static func _soup_line(town, t: Dictionary, want_kcal: int) -> int:
	var lots: Array = t.get("temple_pantry", {}).get("lots", [])
	var eats: Array = TownFood.foods(town)
	var moved: int = 0

	for lot in lots:
		if moved >= want_kcal:
			break

		var item: String = str(lot[0])

		if not eats.has(item):
			continue

		var k: int = maxi(TownFood.kcal_of(town, item), 1)
		var n: int = mini(int(lot[1]), ceili(float(want_kcal - moved) / float(k)))

		if n > 0:
			town._yard_goods(t, str(town.items.table.number_of(item)), n)
			lot[1] = int(lot[1]) - n
			moved += n * k

	if moved > 0:
		TownGoodwill.book(t, "pantry_out", moved)
		t["temple_pantry"]["lots"] = lots.filter(func(x): return int(x[1]) > 0)
		town._log(t, "The temple's soup line fed the town from its pantry")
		town._dirty = true

	return moved
