extends RefCounted

# Town food in kcal (food plan /mnt/project-files/design/FOOD_SYSTEM_PLAN.md v1.1, slice F1; Dave approved 29 Dec 2026 19:48Z).
# - A ration is food.ration_kcal (1,200 kcal); a staff day is food.rations_day rations (2). A child eats 1 ration a day.
# - The larder (the camp piles, then the yard's food piles) feeds a staff day by kcal, not by a count of items (before: 4 items of any kind,
#   so 4 blueberries, 16 kcal, were a day of meals). Kcal per item come from data/items/vitals.json (VitalsRules.food_value).
# - fed(): his last daily meal charge fed him (ServerTown sets rec.fed); the NPC food need fills at a meal only then.
# - The temple bowl (food.bowl_kcal, 600) comes off the larder and is eaten on the spot, never an item. The larder gives it only while it
#   holds food.green_days of staff days after it (the plan's "green" level); else the keeper has nothing to give.
# - The farmer's winter keep is in kcal: his household's rations for food.winter_days (91), not a fixed count of each crop; kept in autumn
#   and winter only (food.keep_seasons), only foods that keep (food.keep_foods), at most food.keep_share of each sale. In spring the
#   root cellar goes back to the sale (TownFarmer._cellar_store). shortcut: his household does not eat from it yet (slice F8).
# shortcut: larder piles keep no freshness, so a larder kcal is the full value (VitalsRules.eaten_kcal at freshness 1).
# Read by server_town.gd (larder meals), town_temple.gd (the bowl), town_farmer.gd (winter keep), npc_needs.gd (food need).

const VitalsRules := preload("res://src/shared/vitals_rules.gd")
const KEEP_FOODS := ["turnip", "carrot", "potato", "onion", "beet", "parsnip", "cabbage", "apple_keeping", "apple_autumn"]   # food.keep_foods default


static func _c(town) -> Dictionary:
	return town.cfg.get("food", {})


static func ration_kcal(town) -> int:
	return int(_c(town).get("ration_kcal", 1200))


# One staff member's day of meals, in kcal.
static func day_kcal(town) -> int:
	return ration_kcal(town) * int(_c(town).get("rations_day", 2))


static var _vitals: Dictionary = {}   # vitals.json, read once when the item server has none (a test's fake)


# Kcal in one item (0: not food).
static func kcal_of(town, item: String) -> int:
	if town.items != null and "_vitals_cfg" in town.items and not (town.items._vitals_cfg as Dictionary).is_empty():
		return VitalsRules.food_value(item, town.items._vitals_cfg)

	if _vitals.is_empty():
		_vitals = VitalsRules.load_config()

	return VitalsRules.food_value(item, _vitals)


# Kcal in one larder portion, the unit of the old meal counts (forage.meal_items a staff day): a day's kcal over meal_items (600). The
# keeps that count portions (TownMoney.larder_portions, Tom's food line, the trade hire check) stay in days of meals.
static func portion_kcal(town) -> int:
	@warning_ignore("integer_division")
	return maxi(day_kcal(town) / maxi(int(town.cfg.get("forage", {}).get("meal_items", 4)), 1), 1)


# The larder in portions (portion_kcal each).
static func portions(town, t: Dictionary) -> int:
	@warning_ignore("integer_division")
	return larder_kcal(town, t) / portion_kcal(town)


# The larder's kcal over its keep: forage.full_days of meals (portions) for the staff. Only that is surplus (plan 3.3; food plan F1c:
# before, a food over its item keep, 200, sold from a short larder). -1: no forage block, no kcal keep.
static func surplus_kcal(town, t: Dictionary) -> int:
	var fc: Dictionary = town.cfg.get("forage", {})

	if fc.is_empty():
		return -1

	return maxi(larder_kcal(town, t) - int(fc.get("meal_items", 4)) * (t.get("staff", []) as Array).size() * int(fc.get("full_days", 10)) * portion_kcal(town), 0)


static func larder_short(town, t: Dictionary) -> bool:
	return surplus_kcal(town, t) == 0


# The most of item a sale may take (surplus from surplus_kcal): a larder food that feeds, only its share of the surplus kcal; any other
# good, no cap. shortcut: each food is capped alone, so two foods sold the same hour can each take the whole surplus.
static func sale_cap(town, item: String, surplus: int) -> int:
	if surplus < 0 or not (town._larder_foods() as Array).has(item) or kcal_of(town, item) <= 0:
		return 1 << 30

	return floori(float(surplus) / float(kcal_of(town, item)))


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


# The larder in one pass: [[item, kcal each, camp count, yard count], ...] for each food that feeds (review of F1: one count a pile a meal).
static func _stock(town, t: Dictionary) -> Array:
	var out: Array = []

	for item in foods(town):
		out.append([item, kcal_of(town, item), town._camp_has(t, item), town._yard_count(t, item)])

	return out


static var eaten_w: float = 0.0   # W of the larder food the last eat_kcal took (the inn purse, TownInnWants.serve); not saved


# Takes kcal off the larder: the camp piles first (the older food), then the yard pile with the most kcal. Whole items, so the last one
# can give more than asked. False, and nothing taken, when the larder holds less than kcal.
static func eat_kcal(town, t: Dictionary, kcal: int) -> bool:
	eaten_w = 0.0

	if t.is_empty() or kcal <= 0:
		return false

	var stock: Array = _stock(town, t)
	var held: int = 0

	for row in stock:
		held += (int(row[2]) + int(row[3])) * int(row[1])

	if held < kcal:
		return false

	var left: int = kcal

	for _step in stock.size() * 2 + 1:   # each step takes all it asks or empties a pile
		if left <= 0:
			break

		var best: Array = []
		var col: int = 2   # 2 = the camp piles, 3 = the yard

		for c in [2, 3]:
			for row in stock:
				if int(row[c]) > 0 and (best.is_empty() or int(row[c]) * int(row[1]) > int(best[c]) * int(best[1])):
					best = row

			if not best.is_empty():
				col = c
				break

		if best.is_empty():
			break

		var n: int = mini(ceili(float(left) / float(best[1])), int(best[col]))
		var took: int = town._camp_take(t, str(best[0]), n) if col == 2 else town._yard_take(t, str(best[0]), n)
		best[col] = 0 if took < n else int(best[col]) - took   # a pile that gave less than it showed counts as empty
		left -= took * int(best[1])
		eaten_w += float(took) * _w(town, str(best[0]))

	town._dirty = true
	return left <= 0


# Kcal on {item: pile id} piles (a road camp's food).
static func piles_kcal(town, t: Dictionary, piles: Dictionary) -> int:
	var n: int = 0

	for item in piles:
		n += maxi(town.items.crew_pile_count(int(piles[item]), str(t["id"])), 0) * kcal_of(town, str(item))

	return n


# W for one item (items.json value / sell_lot), as TownTrades._value (not preloaded here: town_trades -> town_money -> town_food).
static func _w(town, item: String) -> float:
	if town.items == null or not ("table" in town.items) or town.items.table == null:
		return 0.0

	var row: Dictionary = town.items.table.entry(item)
	return float(row.get("value", 0)) / maxf(float(row.get("sell_lot", 1)), 1.0)


# Takes kcal off {item: pile id} piles, the pile with the most kcal first. False, and nothing taken, when they hold less.
static func eat_piles(town, t: Dictionary, piles: Dictionary, kcal: int) -> bool:
	if kcal <= 0 or piles_kcal(town, t, piles) < kcal:
		return false

	var left: int = kcal

	for _step in piles.size() + 1:   # each step takes all it asks or empties a pile
		var best: String = ""
		var best_kcal: int = 0

		for item in piles:
			var k: int = maxi(town.items.crew_pile_count(int(piles[item]), str(t["id"])), 0) * kcal_of(town, str(item))

			if k > best_kcal:
				best = str(item)
				best_kcal = k

		if left <= 0 or best == "":
			break

		left -= int(town.items.crew_pile_take(int(piles[best]), str(t["id"]), ceili(float(left) / float(kcal_of(town, best))))[1]) * kcal_of(town, best)

	town._dirty = true
	return left <= 0


# One staff member's day of meals off the larder: false when it holds less than a day.
static func eat_day(town, t: Dictionary) -> bool:
	if not eat_kcal(town, t, day_kcal(town)):
		return false

	t["larder_meals"] = int(t.get("larder_meals", 0)) + 1
	return true


# His last meal charge fed him (rec.fed). The charge runs once a day at the wage pay, after breakfast, so the flag holds from one charge
# to the next (review of F1: a day mark never filled breakfast). A record the charge never marked (a moved-in vendor, an old save) counts
# as fed, so no one starves from a missing mark.
static func fed(_town, rec: Dictionary) -> bool:
	return bool(rec.get("fed", true))


static func mark_fed(rec: Dictionary, ok: bool) -> void:
	rec["fed"] = ok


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


# The town's own season ("" with a test's fake item server without seasons).
static func season(town, t: Dictionary) -> String:
	if town.items == null or not town.items.has_method("_season_of"):
		return ""

	return str(town.items._season_of(Vector3(float(t.get("x", 0.0)), 0.0, float(t.get("z", 0.0)))))


static func year(town) -> int:
	return floori(float(town._day(town._now())) / float(maxi(int(_c(town).get("year_days", 365)), 1)))


# The farmer's winter market stock in kcal (food plan 3.7 part 3, F8c-1), in food.keep_seasons: last winter's market sales
# (rec.ledger_extra.winter_sold[year - 1], TownMarketFood.close); none yet (his first winter): food.stock_rations a day for each
# food.stock_eaters of the town's people (staff and townsfolk) for winter_days. Out of the keep seasons 0.
# shortcut: the year is the town's day over year_days (the town's latitude shifts its seasons, not its year).
static func stock_kcal(town, t: Dictionary, rec: Dictionary) -> int:
	var s: String = season(town, t)

	if s != "" and not (_c(town).get("keep_seasons", ["autumn", "winter"]) as Array).has(s):
		return 0

	var sold: int = int(rec.get("ledger_extra", {}).get("winter_sold", {}).get(str(year(town) - 1), 0))

	if sold > 0:
		return sold

	var heads: int = (t.get("staff", []) as Array).size() + (t.get("people", {}) as Dictionary).size()
	return roundi(float(heads) / float(maxi(int(_c(town).get("stock_eaters", 5)), 1)) * float(_c(town).get("stock_rations", 1.0)) * float(ration_kcal(town)) * float(_c(town).get("winter_days", 91)))


# What the farmer keeps back from a sale (food plan 3.7): his household's winter and his winter market stock. At the market in winter the
# stock is for sale (market: true), so only the household's winter is kept back there.
static func farmer_keep_kcal(town, t: Dictionary, rec: Dictionary, market: bool) -> int:
	var household: int = winter_kcal(town, t, rec)

	if market and season(town, t) == "winter":
		return household

	return household + stock_kcal(town, t, rec)


# The farmer's sale of n of item, with own_n of it in his winter store and `short` kcal still to keep (below 0: kept over the need).
# -> [keep (from the n into his store), extra (from his store back to the sale), short after]. Only a food that keeps (food.keep_foods:
# roots, cabbage, keeping apples; plan 3.7) is kept, at most food.keep_share of each sale.
static func keep_of(town, item: String, n: int, own_n: int, short: int) -> Array:
	var k: int = kcal_of(town, item) if keeps(town, item) else 0

	if k <= 0:
		return [0, own_n, short]

	var keep: int = clampi(ceili(float(short) / float(k)), 0, ceili(float(n) * float(_c(town).get("keep_share", 0.5))))   # he sells the rest of each sale (plan 3.7: he sells to the town in autumn too)
	short -= keep * k
	var extra: int = clampi(floori(float(-short) / float(k)), 0, own_n + keep)
	short += extra * k
	return [keep, extra, short]


# The food keeps through a winter (food.keep_foods).
static func keeps(town, item: String) -> bool:
	return (_c(town).get("keep_foods", KEEP_FOODS) as Array).has(item)


# Kcal in a {item: count} store.
static func store_kcal(town, store: Dictionary) -> int:
	var n: int = 0

	for item in store:
		n += int(store[item]) * kcal_of(town, str(item))

	return n
