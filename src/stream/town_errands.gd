extends RefCounted

# A worker's or miner's own errands to the vendors' stalls with his savings (server_town.gd _shop_walk, the pay day's shop_due). Static funcs
# on the town. Lane A 40-day 870be9a0 (26 Dec 2026): every pay day each worker and miner with shop_min copper set out for Hob's stall, which
# no road reached ("Tom cannot get to hob"), found nothing he could buy and came back with the same purse, so the next morning he went again:
# 8 hands stood without an order from 07:00 to 11:00 every work day from day 12 (the idle 13.5%).


# True when the stalls offer him something his savings buy, the same choice _spend_savings makes there: a better tool for a worn stone one of
# his own classes, or (a miner) a bigger backpack. No offer: no trip today.
static func worth_a_trip(town, rec: Dictionary) -> bool:
	if town.trade == null or not town._on_output(rec):
		return false

	var savings: int = town._savings(rec)

	for cls in town._role_classes(str(rec.get("role", ""))):
		var stone: String = str(town.cfg.get("tools", {}).get("start", {}).get(cls, ""))
		var worn: bool = (rec.get("tools", []) as Array).any(func(tool): return str(tool.get("class", "")) == cls and str(tool.get("id", "")) == stone and float(tool.get("uses", 0.0)) > 0.0)

		if worn and stone != "" and (town.trade.town_tool_offers(cls) as Array).any(func(offer): return str(offer[1]) != stone and int(offer[2]) <= savings):
			return true

	if str(rec.get("role", "")) != "miner" or not town.trade.has_method("town_item_offers"):
		return false

	var pc: Dictionary = town.cfg.get("pay", {})

	for pack_id in pc.get("backpacks", []):
		var kg: float = float(pc.get("backpack_kg", {}).get(str(pack_id), 0.0))

		if town.items != null and "table" in town.items and town.items.table != null:
			kg = float(town.items.table.entry(str(pack_id)).get("carry_bonus_kg", 0))

		if kg > float(rec.get("pack_kg", 0.0)) and (town.trade.town_item_offers(str(pack_id)) as Array).any(func(offer): return int(offer[2]) <= savings):
			return true

	return false


# The walk to the stalls is over: past pay.shop_walk_s game seconds since he set out (a stall no road reaches), as Tom's round and the walk
# to the smithy's store give up (thread pick 7200: 2 game hours, about 400 m there and back at a walk).
static func walk_over(town, rec: Dictionary) -> bool:
	return town._now() - float(rec.get_or_add("shop_from", town._now())) > float(town.cfg.get("pay", {}).get("shop_walk_s", 7200.0))
