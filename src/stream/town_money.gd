extends RefCounted

# The town's coin: how the larder counts its food (thread "Stop the town running out of money", 28 Dec 2026; Lane B
# 7873c876: funds 2,028 -> 861 copper in 7 days; sales +133, outside buys -793, cash-outs -507). Static funcs with the town (ServerTown) as
# the first argument, as the job sets (R-NPC-JOB-SETS).


# Food on the larder in portions: each food by its sale lot (a bowl of 250 blueberries is one portion, an apple one). The forage stop
# (TownGatherer) and Tom's food sale (StoreMaster.food_lot) count portions. Lane B 7873c876: 15,328 blueberries, worth 61 copper, made
# 30,146 food items over a keep of 760, so the gatherers stopped on d3 and never started again; once the apples are sold, the food sale
# earns about 30 copper a day. A food on two lists counts once.
static func larder_portions(town, t: Dictionary) -> int:
	var n: int = 0
	var seen: Dictionary = {}

	for item in town._larder_foods():
		if seen.has(str(item)):
			continue

		seen[str(item)] = true
		n += floori(float(town._crate_count(t, str(item)) + town._camp_has(t, str(item)) + town._pile_count(t, str(item))) / float(portion(town, str(item))))

	return n


# Items in one portion of a larder food: its sale lot (items.json sell_lot), at least 1.
static func portion(town, item: String) -> int:
	if town.items == null or town.items.table == null:
		return 1

	return maxi(int(town.items.table.entry(item).get("sell_lot", 1)), 1)
