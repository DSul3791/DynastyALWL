extends RefCounted

# Town food in kcal (food plan /mnt/project-files/design/FOOD_SYSTEM_PLAN.md v1.1, slice F1; Dave approved 29 Dec 2026 19:48Z).
# - A ration is food.ration_kcal (1,200 kcal); a staff day is food.rations_day rations (2). A child eats 1 ration a day.
# - The larder (the camp piles, then the yard's food piles) feeds a staff day by kcal, not by a count of items (before: 4 items of any kind,
#   so 4 blueberries, 16 kcal, were a day of meals). Kcal per item come from data/items/vitals.json (VitalsRules.food_value).
# - fed(): the day's meals were served to him (ServerTown sets rec.fed_day); the NPC food need fills at a meal only then.
# - The temple bowl (food.bowl_kcal, 600) comes off the larder and is eaten on the spot, never an item. The larder gives it only while it
#   holds food.green_days of staff days after it (the plan's "green" level); else the keeper has nothing to give.
# - The farmer's winter keep is in kcal: his household's rations for food.winter_days (91), not a fixed count of each crop; kept in autumn
#   and winter only (food.keep_seasons).
# shortcut: larder piles keep no freshness, so a larder kcal is the full value (VitalsRules.eaten_kcal at freshness 1).
# Read by server_town.gd (larder meals), town_temple.gd (the bowl), town_farmer.gd (winter keep), npc_needs.gd (food need).

const VitalsRules := preload("res://src/shared/vitals_rules.gd")


static func _c(town) -> Dictionary:
	return town.cfg.get("food", {})


static func ration_kcal(town) -> int:
	return int(_c(town).get("ration_kcal", 1200))


# One staff member's day of meals, in kcal.
static func day_kcal(town) -> int:
	return ration_kcal(town) * int(_c(town).get("rations_day", 2))


# Kcal in one item (0: not food).
static func kcal_of(town, item: String) -> int:
	return VitalsRules.food_value(item, town.items._vitals_cfg) if town.items != null else 0


# The larder foods that feed (kcal above 0), each once.
static func foods(town) -> Array:
	var out: Array = []

	for item in town._larder_foods():
		if not out.has(str(item)) and kcal_of(town, str(item)) > 0:
			out.append(str(item))

	return out


# Kcal the staff can eat off the larder now: the camp piles and the yard's food piles.
static func larder_kcal(town, t: Dictionary) -> int:
	var n: int = 0

	for item in foods(town):
		n += (town._camp_has(t, item) + town._yard_count(t, item)) * kcal_of(town, item)

	return n


# Takes kcal off the larder: the camp piles first (the older food), then the yard pile with the most kcal. Whole items, so the last one
# can give more than asked. False, and nothing taken, when the larder holds less than kcal.
static func eat_kcal(town, t: Dictionary, kcal: int) -> bool:
	if t.is_empty() or kcal <= 0 or larder_kcal(town, t) < kcal:
		return false

	var left: int = kcal

	for _step in 64:   # each step empties a pile or ends the meal
		if left <= 0:
			break

		var best: String = ""
		var best_kcal: int = 0
		var camp: bool = false

		for item in foods(town):
			var k: int = town._camp_has(t, item) * kcal_of(town, item)

			if k > best_kcal:
				best = item
				best_kcal = k
				camp = true

		for item in ([] if camp else foods(town)):
			var k: int = town._yard_count(t, item) * kcal_of(town, item)

			if k > best_kcal:
				best = item
				best_kcal = k

		if best == "":
			break

		var n: int = ceili(float(left) / float(kcal_of(town, best)))
		var took: int = town._camp_take(t, best, n) if camp else town._yard_take(t, best, n)

		if took <= 0:
			break

		left -= took * kcal_of(town, best)

	town._dirty = true
	return left <= 0


# One staff member's day of meals off the larder: false when it holds less than a day.
static func eat_day(town, t: Dictionary) -> bool:
	if not eat_kcal(town, t, day_kcal(town)):
		return false

	t["larder_meals"] = int(t.get("larder_meals", 0)) + 1
	return true


# The day's meals were served to him (rec.fed_day is today). A record the meal charge never marked (a moved-in vendor, an old save before
# its first pay day) counts as fed, so no one starves from a missing mark.
static func fed(town, rec: Dictionary) -> bool:
	return not rec.has("fed_day") or int(rec["fed_day"]) >= town._day(town._now())


static func mark_fed(town, rec: Dictionary) -> void:
	rec["fed_day"] = town._day(town._now())


# The temple bowl off the larder: true when the larder holds a bowl and green_days of staff days after it.
static func bowl_kcal(town) -> int:
	return int(_c(town).get("bowl_kcal", 600))


static func take_bowl(town, t: Dictionary) -> bool:
	var bowl: int = bowl_kcal(town)
	var keep: int = day_kcal(town) * (t.get("staff", []) as Array).size() * int(_c(town).get("green_days", 10))

	if larder_kcal(town, t) < bowl + keep:
		return false

	return eat_kcal(town, t, bowl)


# The player's stomach holds no room (or he has no vitals).
static func full(items, peer: int) -> bool:
	var v: Dictionary = items.vitals_of(peer)
	return v.is_empty() or float(v.get("fed", 0.0)) >= float(items._vitals_cfg.get("stomach_cap_kcal", 2400)) - 1.0


# kcal into a player's stomach, eaten on the spot (the bowl at the temple table): up to the stomach cap. False when he is full.
static func feed_peer(items, peer: int, kcal: int) -> bool:
	if full(items, peer):
		return false

	var v: Dictionary = items.vitals_of(peer)
	var cap: float = float(items._vitals_cfg.get("stomach_cap_kcal", 2400))

	v["fed"] = minf(float(v.get("fed", 0.0)) + float(kcal), cap)
	items._sync_vitals(peer, true)
	items._dirty = true
	return true


# Rations a day for the farmer's household: 2 for each one in his home (t.homes), 1 for a child; 2 when he has no home yet.
static func household_rations(town, t: Dictionary, rec: Dictionary) -> int:
	var id: String = str(rec.get("id", ""))
	var per: int = int(_c(town).get("rations_day", 2))

	for w in t.get("homes", {}):
		var ids: Array = t["homes"][w].get("ids", [])

		if not ids.has(id):
			continue

		var n: int = 0

		for rid in ids:
			var r: Dictionary = town.staff.get(str(rid), t.get("people", {}).get(str(rid), {}))
			var fam = town.get("family")
			var child: bool = fam != null and not r.is_empty() and fam.age(r) >= 0 and fam.stage(fam.age(r)) == "child"
			n += 1 if child else per

		return maxi(n, per)

	return per


# The kcal the farmer keeps for his household's winter (food.winter_days of its rations), in the town's food.keep_seasons (autumn and
# winter: plan 3.7 sets it aside from the first day of autumn). In spring and summer 0, so last winter's store goes back to the sale.
static func winter_kcal(town, t: Dictionary, rec: Dictionary) -> int:
	if town.items != null and town.items.has_method("_season_of"):
		var season: String = str(town.items._season_of(Vector3(float(t.get("x", 0.0)), 0.0, float(t.get("z", 0.0)))))   # the town's own season

		if not (_c(town).get("keep_seasons", ["autumn", "winter"]) as Array).has(season):
			return 0

	return household_rations(town, t, rec) * ration_kcal(town) * int(_c(town).get("winter_days", 91))


# The farmer's sale of n of item, with own_n of it in his winter store and `short` kcal still to keep (below 0: kept over the need).
# -> [keep (from the n into his store), extra (from his store back to the sale), short after]. A food with no kcal is never kept.
static func keep_of(town, item: String, n: int, own_n: int, short: int) -> Array:
	var k: int = kcal_of(town, item)

	if k <= 0:
		return [0, own_n, short]

	var keep: int = clampi(ceili(float(short) / float(k)), 0, n)
	short -= keep * k
	var extra: int = clampi(floori(float(-short) / float(k)), 0, own_n + keep)
	short += extra * k
	return [keep, extra, short]


# Kcal in a {item: count} store.
static func store_kcal(town, store: Dictionary) -> int:
	var n: int = 0

	for item in store:
		n += int(store[item]) * kcal_of(town, str(item))

	return n
