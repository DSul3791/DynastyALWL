extends RefCounted

# The town's coin: how the larder counts its food (thread "Stop the town running out of money", 28 Dec 2026; Lane B
# 7873c876: funds 2,028 -> 861 copper in 7 days; sales +133, outside buys -793, cash-outs -507). Static funcs with the town (ServerTown) as
# the first argument, as the job sets (R-NPC-JOB-SETS).


# Food on the larder in portions of TownFood.portion_kcal (food plan F1: the meals eat by kcal; was each food by its sale lot, so 2
# turnips, 110 kcal, were a portion and a 10-day keep held under 2 days of food). The forage stop
# (TownGatherer) and Tom's food sale (StoreMaster.food_lot) count portions. Lane B 7873c876: 15,328 blueberries, worth 61 copper, made
# 30,146 food items over a keep of 760, so the gatherers stopped on d3 and never started again; once the apples are sold, the food sale
# earns about 30 copper a day. A food on two lists counts once.
static func larder_portions(town, t: Dictionary) -> int:
	return preload("res://src/stream/town_food.gd").portions(town, t)   # food plan F1: in kcal (TownFood.portion_kcal, 600), as the meals eat


# Items in one portion of a larder food: its sale lot (items.json sell_lot), at least 1.
static func portion(town, item: String) -> int:
	if town.items == null or not ("table" in town.items) or town.items.table == null:
		return 1

	return maxi(int(town.items.table.entry(item).get("sell_lot", 1)), 1)


# Tom's sale round visits the vendors with the most coin for town goods first (ServerTrade.town_budget). Lane B 7873c876: Hob, first on
# sell_to, buys every kind and took each yard lot whole, so the vendors that held the town's own coin never saw a good: Durgrim 481, Ithren
# 154 and Skritch 138 copper of the town's buys sat above their floors. A stable order: equal budgets keep the sell_to order.
static func buyer_order(town, buyers: Array) -> Array:
	if town.trade == null or not town.trade.has_method("town_budget"):
		return buyers

	var keyed: Array = []
	var food: String = str(town.cfg.get("trades", {}).get("food_probe", "apple_summer"))   # a food kind good: does this vendor buy food?

	for k in buyers.size():
		var eats: int = 1 if town.trade.has_method("town_buys") and bool(town.trade.town_buys(str(buyers[k]), food)) else 0
		keyed.append([int(town.trade.town_budget(str(buyers[k]))), k, buyers[k], eats])

	# The vendors who buy no food first (Lane A 37bcd57a d7: Ithren 35 and Edda 25 copper of budget unused while the tools and the material
	# went to Hob, whose budget the food needed); then the most coin first.
	keyed.sort_custom(func(a, b): return a[3] < b[3] or (a[3] == b[3] and (a[0] > b[0] or (a[0] == b[0] and a[1] < b[1]))))
	return keyed.map(func(e): return e[2])


# The lot's rows, the most valued per item first (as StoreMaster.food_lot): a vendor's budget goes to apples and tools before 1-copper seed
# lots (Lane B 7873c876: Hob paid 1 copper for 100 seeds). The rows are the lot's own arrays, so a sale changes the lot.
static func by_worth(town, lot: Array) -> Array:
	if town.items == null or not ("table" in town.items) or town.items.table == null or not town.items.has_method("town_item_id"):
		return lot

	var keyed: Array = []

	for k in lot.size():
		var e: Dictionary = town.items.table.entry(town.items.town_item_id(int(lot[k][1])))
		keyed.append([float(e.get("value", 0)) / float(maxi(int(e.get("sell_lot", 1)), 1)), k, lot[k]])

	keyed.sort_custom(func(a, b): return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1]))
	return keyed.map(func(e): return e[2])


# --- Lane A money check (thread "Stop the town running out of money", MONEY_MODEL.md section 6): log lines for the vendor round and lines
# for the admin town report. ---

const TOOL_ENDS: Array = ["axe", "pickaxe", "knife", "hammer", "saw", "shovel", "hoe", "sickle", "scythe", "mace", "spear"]   # the town's sold tools and weapons


# Tom passes a vendor on his round: one log line why, then the next vendor.
static func skip(town, t: Dictionary, left: Array, why: String) -> void:
	town._log(t, "Tom skips %s: %s" % [str(left[0]), why])
	left.pop_front()


# Tom at a vendor's stall: the vendor's town budget left (ServerTrade.town_budget, after any tools sold here) in the log, then the lot.
static func sell_at(town, t: Dictionary, lot: Array, npc_id: String, who: String) -> void:
	if town.trade != null and town.trade.has_method("town_budget"):
		town._log(t, "%s at %s: town budget %d copper" % [who, npc_id, int(town.trade.town_budget(npc_id))])

	town._sell_lot_to(t, lot, npc_id, who)


# The admin town report's money lines: by day from Tom's book (t.book: day, kind, item, n, who, copper) the sales split into food (the larder
# foods), tools (TOOL_ENDS), lumber and other, then the buys and cash-outs; the larder in portions against the foragers'
# keep; today's yard goods taken by the stone tools crew (TownTools.hand).
static func report(town, t: Dictionary) -> String:
	var days: Dictionary = {}

	for r in t.get("book", []):
		var d: int = int(r[0])
		var row: Dictionary = days.get(d, {"food": 0, "tools": 0, "lumber": 0, "other": 0, "buys": 0, "cash": 0})
		var item: String = str(r[2])
		var copper: int = int(r[5])

		match str(r[1]):
			"sale":
				var part: String = "food" if town._larder_foods().has(item) else ("tools" if TOOL_ENDS.any(func(e): return item.ends_with(e)) else ("lumber" if item in ["lumber", "rough_plank", "hardwood_board"] else "other"))
				row[part] = int(row[part]) + copper
			"cash-out":
				row["cash"] = int(row["cash"]) - copper
			_:
				row["buys"] = int(row["buys"]) - copper if copper < 0 else int(row["buys"])

		days[d] = row

	var out: String = ""

	if not days.is_empty():
		var keys: Array = days.keys()
		keys.sort()
		out += "\nMoney by day (Day | sales food | tools | lumber | other | buys and other costs | cash-outs): " + "; ".join(keys.map(func(d): return "%d | %d | %d | %d | %d | %d | %d" % [int(d) + 1, days[d]["food"], days[d]["tools"], days[d]["lumber"], days[d]["other"], days[d]["buys"], days[d]["cash"]]))

	var fc: Dictionary = town.cfg.get("forage", {})
	var keep: int = int(fc.get("meal_items", 4)) * (t.get("staff", []) as Array).size() * int(fc.get("full_days", 10))
	var portions: int = larder_portions(town, t)
	out += "\nLarder: %d portions (keep %d); foragers on food: %s" % [portions, keep, "no" if portions >= keep else "yes"]
	var took: Dictionary = t.get("tools_yard", {})

	if int(took.get("day", -1)) == town._day(town._now()) and not (took.get("goods", {}) as Dictionary).is_empty():
		out += "\nThe tools crew took from the yard today: " + ", ".join((took["goods"] as Dictionary).keys().map(func(k): return "%d %s" % [int(took["goods"][k]), str(k)]))

	return out


# How many of n of `item` a tradesperson sells to the town at the full W (TownTrades.town_sell); the rest goes at trades.surplus_share
# (Dave 22 Dec 2026: the trades sell whatever they have to the town). MONEY_MODEL.md s7, Lane A da20ac34 d8: the farmer sold 420 turnips
# for 1,265 copper while the larder was full; the tanner's leather was paid at W with no limit.
# - A larder food (F2): only the gap to its yard keep (ServerTown._keep_ore: forage.larder_keep, the winter_keep in the food store's
#   seasons) and to the larder's need in portions for trades.food_buy_days of meals for the staff (forage.full_days in the food store's
#   seasons, for the winter store). Farm food over the need is the town's sale stock, not a coin cost.
# - A good in trades.goods_keep (F3: leather, straps): only the gap to its keep on the yard.
# - Any other good: all of it.
static func wants(town, t: Dictionary, item: String, n: int) -> int:
	var tc: Dictionary = town.cfg.get("trades", {})
	var keeps: Dictionary = tc.get("goods_keep", {"leather": 20, "leather_strap": int(town.cfg.get("tanner", {}).get("strap_keep", 10))})

	if keeps.has(item):
		return clampi(int(keeps[item]) - town._yard_count(t, item), 0, n)

	if not town._larder_foods().has(item):
		return n

	var fc: Dictionary = town.cfg.get("forage", {})
	var store: Dictionary = town.cfg.get("farm", {}).get("food_store", {})
	var season: String = str(town.items._season_of(Vector3(float(t.get("x", 0.0)), 0.0, float(t.get("z", 0.0))))) if town.items != null and town.items.has_method("_season_of") else ""
	var winter: bool = (store.get("seasons", []) as Array).has(season)   # the food store's seasons, as ServerTown._keep_ore
	var days: int = int(fc.get("full_days", 10)) if winter else int(tc.get("food_buy_days", 3))
	var food = preload("res://src/stream/town_food.gd")
	var k: int = food.kcal_of(town, item)
	var gap: int = ceili(float((int(fc.get("meal_items", 4)) * (t.get("staff", []) as Array).size() * days - larder_portions(town, t)) * food.portion_kcal(town)) / float(k)) if k > 0 else 0   # the gap in kcal, in items of this food (food plan F1)
	var held: int = town._yard_count(t, item) + town._camp_has(t, item)
	return clampi(mini(gap, town._keep_ore(t, item) - held), 0, n)


# A good Tom sells in full over its keep (StoreMaster.sell_share), as the sawmill's lumber: the farm's crops and food store foods and the
# goods with a trades.goods_keep (leather). The town bought them over its need at surplus_share of W (wants), and the vendors pay W, so
# the sale is the town's income (MONEY_MODEL.md s7 F5). Foraged food (berries) keeps the month's share: it would fill the day's
# sell_goods_a_day cap before the lumber (review #3127).
static func sells_in_full(town, item: String) -> bool:
	var fc: Dictionary = town.cfg.get("farm", {})
	var keeps: Dictionary = town.cfg.get("trades", {}).get("goods_keep", {"leather": 20, "leather_strap": 10})
	return (fc.get("crops", []) as Array).has(item) or (fc.get("food_store", {}).get("foods", []) as Array).has(item) or keeps.has(item)


# The tool the stone tools crew makes next (ServerTown._tools_step): its own startup.crew_picks pickaxes first, then stone axes and pickaxes
# in turn. When the fire's piles lack the twine for that tool (plant fibre is the scarce good: Lane A 37bcd57a, 1-3 tools a day in 3 hours
# with 6 hands), the first of startup.spare_tools that the crew can make from the piles by the fire (default: a stone knife, 2 stone and a
# stick; Ithren buys tools, and the vendors who buy no food come first: MONEY_MODEL.md section 10). Else the axe or pickaxe: the step
# gathers for it as before.
static func pick(town, t: Dictionary, job: Dictionary, crew_done: bool) -> String:
	var first: String = "stone_pickaxe" if not crew_done or int(job.get("made", 0)) % 2 == 1 else "stone_axe"

	if not crew_done or town.items == null or can_make(town, t, first):
		return first

	for alt in town.cfg.get("startup", {}).get("spare_tools", ["stone_knife"]):
		if can_make(town, t, str(alt)):
			return str(alt)

	return first


# The goods for one `tool_id` are by the fire (twine in the crew's kit, or twisted from the fibre there; stone and sticks on their piles).
# A recipe that keeps a tool (the fishing spear keeps a knife, recipes.json "keeps") is never a spare tool: the crew's kit is not checked for
# kept tools here (R-NPC-SAME-RULES: no spear made without a knife).
static func can_make(town, t: Dictionary, tool_id: String) -> bool:
	var needs: Array = town.items.crew_recipe(tool_id).get("needs", []) if town.items != null else []

	if needs.is_empty() or not _keeps(town, tool_id).is_empty():
		return false

	for need in needs:
		var have: int = town._tool_have(t, str(need[0]))

		if str(need[0]) == "twine":
			have += floori(float(town._camp_has(t, "plant_fibre")) / float(maxi(town._twine_fibre(), 1)))

		if have < int(need[1]):
			return false

	return true


# The tools `tool_id`'s first recipe keeps ([[item number, n]]); [] with no recipe book.
static func _keeps(town, tool_id: String) -> Array:
	var it = town.items

	if it == null or not ("recipes" in it) or it.recipes == null or not ("table" in it) or it.table == null:
		return []

	var makers: Array = it.recipes.makers_of(it.table.number_of(tool_id))
	return [] if makers.is_empty() else (it.recipes.recipe(int(makers[0])).get("keeps", []) as Array)


# A seller Tom buys from in person at the vendors' camp (Dave 21 Dec 2026: nothing bought from afar; R-NPC-SAME-RULES): not a goblin
# tribe trader. Skritch trades at the goblins' own camp, about 760 m from the vendors' camp, and Tom bought his copper and tin ore each
# day at the stalls (coordinator, Lane A 37bcd57a). The camp traders and players' sales stalls (R-TRADE-SALES-STALL) stay. Durgrim, at the
# camp, also sells copper and tin ore, ingots and nails.
static func at_camp(town, seller: String) -> bool:
	return town.npcs == null or str((town.npcs.npcs as Dictionary).get(seller, {}).get("tribe", "")) == ""
