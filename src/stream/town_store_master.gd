extends RefCounted

# The Store Master's instruction set (Dave 25 Dec 2026: "make sure to compartmentalize the instruction sets different jobs use. NPCs dont need
# to be walking around with all the instruction sets. just the set for their job titles"). Role key "keeper". Static functions; `town` is the
# ServerTown node. What he does: keeps track of the town's goods and where each pile lies (where), buys from players what the town is short
# of (wants, till, bought; his sales are ServerTown keeper_stock/keeper_take/keeper_paid), and sends the builders' supplies from the stores
# (supply_mode, trip_load).
# Dave 25 Dec 2026: "players can buy and sell stuff to him also". Thread picks, open to Dave: he buys the town's ground goods (quota.gather)
# and the forage foods (works.warehouse.buys overrides), each only up to the town's quota for it (t.inventory), else works.warehouse.buy_keep,
# counting the piles and crates now, at least one sale lot; he pays from the funds over buy_reserve_days of wages, at the trader's buy price
# (ServerTrade: never over max_buy, so no loop with his sale price). The goods go onto the yard's goods pile of that kind (the camp piles
# before the yard is done). shortcut: the goods appear on the pile; nobody carries them from his stand.

static func wants(town, npc_id: String) -> Dictionary:
	var out: Dictionary = {}
	var t: Dictionary = town.town_of(str(town.staff.get(npc_id, {}).get("town", "")))

	if t.is_empty() or not t.has("centre"):
		return out   # review #3079: nowhere to lay the goods before Pax sets the centre

	var wc: Dictionary = town.cfg.get("works", {}).get("warehouse", {})
	var kinds: Array = wc.get("buys", (town.cfg.get("quota", {}).get("gather", []) as Array) + (town.cfg.get("forage", {}).get("foods", []) as Array))
	var inv: Dictionary = t.get("inventory", {})

	for item in kinds:
		var row: Array = inv.get(str(item), [])
		var want: int = int(row[1]) if row.size() >= 2 and int(row[1]) > 0 else int(wc.get("buy_keep", 100))
		var room: int = maxi(want - town._yard_count(t, str(item)) - town._camp_has(t, str(item)), 0)

		if room > 0 and town.items != null and town.items.get("table") != null:
			room = maxi(room, int(town.items.table.entry(str(item)).get("sell_lot", 1)))   # review #3079: at least one lot (berries sell by the bowl of 250)

		out[str(item)] = room

	return out


# The copper he may spend: the funds over buy_reserve_days of wages.
static func till(town, npc_id: String) -> int:
	var t: Dictionary = town.town_of(str(town.staff.get(npc_id, {}).get("town", "")))

	if t.is_empty():
		return 0

	return maxi(int(t.get("funds_copper", 0)) - town.growth.spend_floor(t, int(town.cfg.get("works", {}).get("warehouse", {}).get("buy_reserve_days", 3))), 0)


static func bought(town, npc_id: String, item: String, n: int, copper: int) -> void:
	var t: Dictionary = town.town_of(str(town.staff.get(npc_id, {}).get("town", "")))

	if t.is_empty() or n <= 0:
		return

	t["funds_copper"] = int(t.get("funds_copper", 0)) - copper

	if t.has("yard") and town._yard_done(t):
		town._yard_goods(t, str(town.items.town_item_number(item)), n)
	else:
		town._camp_put(t, item, n)

	town._log(t, "%s bought %d %s from a player for %d copper." % [str(town.staff[npc_id].get("name", "the Store Master")), n, item.replace("_", " "), copper])
	town._dirty = true


# His answer to "Where are the town's goods?": each place and what lies there, with the way from him.
static func where(town, npc_id: String) -> String:
	var t: Dictionary = town.town_of(str(town.staff.get(npc_id, {}).get("town", "")))

	if t.is_empty() or town.items == null:
		return "I have nothing to keep yet."

	var me: Vector3 = town.stand_spot(town.staff[npc_id])
	var parts: Array = []
	var yard: Array = []

	for kind in t.get("yard", {}).get("goods", []):
		var item: String = town.items.town_item_id(int(kind))
		var n: int = town._pile_count(t, item)

		if n > 0:
			yard.append("%d %s" % [n, item.replace("_", " ")])

	if not yard.is_empty():
		parts.append("On the work yard's goods piles, %s: %s." % [_way_words(me, town._v3(Vector2(float(t["yard"]["x"]), float(t["yard"]["z"])))), ", ".join(yard)])

	var camp: Array = []

	for item in (t.get("camp_piles", {}) as Dictionary).keys():
		if town._camp_has(t, str(item)) > 0:
			camp.append("%d %s" % [town._camp_has(t, str(item)), str(item).replace("_", " ")])

	if not camp.is_empty():
		parts.append("By the camp fire, %s: %s." % [_way_words(me, town._camp_pile_spot(t, str((t["camp_piles"] as Dictionary).keys()[0]))), ", ".join(camp)])

	var crates: Array = []

	for item in (t.get("crates", {}) as Dictionary).keys():
		if town._crate_count(t, str(item)) > 0:
			crates.append("%d %s" % [town._crate_count(t, str(item)), str(item).replace("_", " ")])

	if not crates.is_empty():
		parts.append("In the warehouse crates: %s." % ", ".join(crates))

	return "The town holds nothing yet." if parts.is_empty() else " ".join(parts)


# "40 m north-east of here", or "right here" within 5 m.
static func _way_words(from: Vector3, to: Vector3) -> String:
	var d: Vector2 = Vector2(to.x - from.x, to.z - from.z)

	if d.length() < 5.0:
		return "right here"

	var names: Array = ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]   # +z is south (Godot: -z north)
	return "%d m %s of here" % [int(round(d.length())), names[posmod(int(round(d.angle() / (PI / 4.0))), 8)]]


# --- The builders' supplies (Dave 25 Dec 2026: "when builders start building buildings they should always pull supplies from the
# stores/warehouse through the store master. they should use a cart if possible or have it delivered if its a big order on a wagon by horse.
# if that is available thats up to the store master. then they can just build from the wagons inventory. if those options are not available
# they can carry the supplies"). The Store Master picks, per build order, from what the site still needs (`left` units): "wagon" when the
# town has its wagon and horse and the order is big (store_master.wagon_min); "cart" when the handcart stands; else "carry". No Store Master
# on the staff: "carry". Thread picks, open to Dave: the numbers in town.json store_master. shortcut: the cart and the wagon are not drawn
# moving with the builders; a trip's load is the cart's or the wagon's, and the builders build from that load (the order's "load").
static func supply_mode(town, t: Dictionary, left: int) -> String:
	if not town._has_role(t, "keeper"):
		return "carry"

	var sc: Dictionary = town.cfg.get("store_master", {})
	var works: Array = t.get("works", [])

	if works.has("wagon") and int(t.get("wagon", {}).get("horse", 0)) > 0 and left >= int(sc.get("wagon_min", 200)):
		return "wagon"

	if works.has("handcart"):
		return "cart"

	return "carry"


# The units one trip brings: the builders' own carry (works.<w>.carry), the cart's load or the wagon's.
static func trip_load(town, mode: String, carry: int) -> int:
	var sc: Dictionary = town.cfg.get("store_master", {})

	match mode:
		"wagon":
			return maxi(int(sc.get("wagon_load", 400)), carry)
		"cart":
			return maxi(int(sc.get("cart_load", 60)), carry)

	return carry


# This build site and the sites after it in the order (review #3079).
static func sites_left(job: Dictionary) -> int:
	return 1 + (job.get("sites", []) as Array).size() + (job.get("waiting", []) as Array).size()


# The order's size: this site's needs ([item, n] rows) for each site still to go. shortcut: an estimate; the later sites are not laid yet and
# may need other goods, so a cart or wagon can bring more of a good than the order uses (it waits in the load, then goes back to the yard).
static func order_size(needs: Array, sites: int) -> int:
	var n: int = 0

	for row in needs:
		n += int(row[1])

	return n * sites


# One trip's units of a good. By cart or wagon: the site's need for each site still to go, at most the trip's load (never less than the
# site's own need up to the builders' carry). By hand: this site's need, up to the carry.
static func fetch_size(town, mode: String, need: int, sites: int, carry: int) -> int:
	if mode == "carry":
		return mini(need, carry)   # by hand: this site's need only, as before

	return maxi(mini(need * sites, trip_load(town, mode, carry)), mini(need, carry))


# --- Goods kept for the next builds (coordinator pick 27 Dec 2026, Lane A 7-day run 702c4c02: Tom sold about 100 lumber a day, most of the
# town's income, while the hall and the inn each need about 7,000 lumber, 20,000 copper nails and 432 stone) ---

# How many of `item` the town keeps off every sale (Tom's yard sale, the Store Master's shelf) for its next builds: what every open build order's
# sites still need (site, sites, waiting) plus the full cost of the next keep.next_works works on the town list
# that have no build order and do not stand yet (their plan pieces' blueprint costs, or their one blueprint). Worked out once a game day
# (t.build_keep). 0 for a good no build needs, so the rest still sells.
static func build_keep(town, t: Dictionary, item: String) -> int:
	var day: int = town._day(town._now())
	var held: Dictionary = t.get("build_keep", {}) if t.get("build_keep") is Dictionary else {}

	if int(held.get("day", -1)) != day:
		held = {"day": day, "goods": _builds_goods(town, t)}
		t["build_keep"] = held
		town._dirty = true

	return int((held["goods"] as Dictionary).get(item, 0))


static func _builds_goods(town, t: Dictionary) -> Dictionary:
	var kc: Dictionary = town.cfg.get("keep", {})
	var out: Dictionary = {}

	if town.items == null:
		return out

	for job in t.get("jobs", []):   # every site of every open build order (review #3127: _builds_need looks at 3 orders, 20 sites each)
		if str(job.get("kind", "")) != "build" or str(job.get("state", "")) == "done" or bool(job.get("camp", false)):
			continue

		var ids: Array = [int(job.get("site", -1))]

		for r in (job.get("sites", []) as Array) + (job.get("waiting", []) as Array):
			ids.append(int(r[0]))

		for id in ids:
			if id >= 0:
				for row in town.items.crew_site_needs(id).get("needs", []):
					_add(town, t, out, str(row[0]), int(row[1]))

	var bps: Dictionary = town.items.get("_blueprints") if town.items.get("_blueprints") is Dictionary else {}

	if bps.is_empty():
		return out

	var rows: Array = (town.cfg.get("town_list", {}).get("rows", []) as Array).duplicate()
	rows.sort_custom(func(a, b): return int(a[1]) < int(b[1]))
	var left: int = int(kc.get("next_works", 2))

	for row in rows:
		var w: String = str(row[0])
		var wc: Dictionary = town.cfg.get("works", {}).get(w, {})

		if left <= 0:
			break

		if wc.is_empty() or (t.get("works", []) as Array).has(w) or _has_build(t, w):
			continue

		var cost: Array = []

		for p in town._plan_pieces(str(wc.get("plan", ""))):
			cost.append_array(bps.get(int(p["bp"]), {}).get("cost", []))

		if wc.has("bp_n"):   # a station (the smelter, the kiln): its blueprint by number (review #3127)
			cost.append_array(bps.get(int(wc["bp_n"]), {}).get("cost", []))

		if wc.has("bp"):
			for n in bps:
				if str(bps[n].get("id", "")) == str(wc["bp"]):
					cost.append_array(bps[n].get("cost", []))

		if cost.is_empty():
			continue   # no cost known (houses, the farm): no slot used

		left -= 1

		for c in cost:
			_add(town, t, out, str(c[0]), int(c[1]))

	return out


static func _has_build(t: Dictionary, w: String) -> bool:
	return (t.get("jobs", []) as Array).any(func(j): return str(j.get("kind", "")) == "build" and str(j.get("works", "")) == w)


# The good itself is kept (nails in stock stay nails), and the raw goods it is made from too (hardwood boards keep their oak logs; review #3127).
static func _add(town, t: Dictionary, out: Dictionary, item: String, n: int) -> void:
	out[item] = int(out.get(item, 0)) + n
	var raw: Dictionary = {}
	town._raw_needs(item, n, raw, 0, t, false)   # gate false: nails keep their copper ingots before the smithy stands (the keep looks ahead)

	for k in raw:
		if str(k) != item:
			out[str(k)] = int(out.get(str(k), 0)) + int(raw[k])


# The share of a good's sale lot Tom sells today (coordinator pick 27 Dec 2026: the sawmill's lumber over the builds' keep is the town's
# income). `part` is the month's share (ServerTown._sell_part: 10 to 20 percent once the smithy and the sawmill stand), which kept stock back
# for the town's own works. A good the builds keep (build_keep) is already kept by its own count, and the sawmill's goods (keep.income) are
# made to sell, so what is over the keep sells in full, as do the farm's food and the tanner's leather (TownMoney.sells_in_full); any other good keeps the month's share. Food stays at the share: a lot shares one
# sell_goods_a_day cap in pile order, and the berries (31,200 on the yard in Lane A 702c4c02, 1,250 for 20 copper) would fill it before
# the lumber (review #3127).
static func sell_share(town, t: Dictionary, item: String, part: float) -> float:
	var income: Array = town.cfg.get("keep", {}).get("income", ["lumber", "hardwood_board"])
	return 1.0 if income.has(item) or build_keep(town, t, item) > 0 or preload("res://src/stream/town_money.gd").sells_in_full(town, item) else part   # farm food and leather too (MONEY_MODEL.md s7 F5)


# Who walks the buy round to the vendors today (ServerTown._sell_round; the yard's sale lot stays Tom's, _sell): Tom, on a day he works and is
# not sick or on leave; on any other day the Store Master, if he works and is fit (Lane A 5b93b701: Tom was off on d5 and d6, so nothing was
# bought for the works for 2 days).
static func walks_round(town, t: Dictionary, rec: Dictionary) -> bool:
	return preload("res://src/stream/town_week.gd").buyer(town, t, rec)   # one buyer path (coordinator 28 Dec 2026): town_week.buyer


# Ore bought ahead for the next builds (Lane A 8644956e: Tom walked to the stalls on d4, d6 and d7 with 1,270 to 1,587 copper and bought
# nothing, because no open order was short; the hall's lot was still open, and its 20,496 copper nails need about 205 copper ore that
# Skritch sells at 4 a day). On his buy round, after the works' buys: for the ores in keep.buy_ahead, the ore for the ingots of every good
# the builds keep (build_keep) that the yard does not hold, less the yard's ore, what Tom holds (t.store) and what the smith's order holds
# (stock, hold, made); only buy_share of it while the town makes the ingot from its own ore (_town_makes). He keeps
# growth.spend_floor of keep.ahead_days. The ore waits in t.store: the smith's order takes it first (ServerTown._buy_for_builds).
static func buy_ahead(town, t: Dictionary) -> int:
	var kc: Dictionary = town.cfg.get("keep", {})
	var ores: Array = kc.get("buy_ahead", [])
	var ahead_n: int = 0

	if ores.is_empty() or town.trade == null or town.items == null:
		return 0

	build_keep(town, t, "")
	var goods: Dictionary = (t.get("build_keep", {}) as Dictionary).get("goods", {})
	var ingots: Dictionary = {}

	for item in goods:
		town._part_ingots(t, str(item), int(goods[item]) - town._yard_count(t, str(item)), ingots, 0)

	var store: Dictionary = t.get("store", {})
	var floor_c: int = town.growth.spend_floor(t, int(kc.get("ahead_days", 5)))

	for ingot in ingots:
		var sm: Dictionary = town._smelt_cfg(t, str(ingot))
		var ore: String = str(sm.get("ore", ""))

		if ore == "" or not ores.has(ore):
			continue

		var per: int = maxi(int(sm.get("per", 1)), 1)
		var held_ore: int = int(store.get(ore, 0))
		var held_ingot: int = town._yard_count(t, str(ingot))

		for job in t.get("jobs", []):   # what the smith's order already holds (review #3136: _buy_for_builds moves its buys there first)
			if str(job.get("kind", "")) == "smith" and str(job.get("state", "")) != "done":
				for key in ["stock", "hold"]:
					held_ore += int(job.get(key, {}).get(ore, 0))
					held_ingot += int(job.get(key, {}).get(str(ingot), 0))

				held_ingot += int(job.get("made", {}).get(str(ingot), 0))

		var want: int = (int(ingots[ingot]) - held_ingot) * per - town._yard_count(t, ore) - held_ore

		if town._town_makes(t, str(ingot)):   # ore on the yard (the miners): Tom buys only buy_share, as _buy_for_builds (Dave 20 Dec 2026: made in town first)
			want = mini(want, ceili(float(int(ingots[ingot]) * per) * float(town.cfg.get("buy_share", 0.2))) - held_ore)
		var got: int = 0

		for _n in 50:
			if want <= 0:
				break

			var took: bool = false

			for offer in town._outside_first(town.trade.town_item_offers(ore)):
				if int(offer[2]) > int(t.get("funds_copper", 0)) - floor_c or not bool(town.trade.town_buy(str(offer[0]), ore, int(offer[2]), int(offer[3]))):
					continue

				t["funds_copper"] = int(t["funds_copper"]) - int(offer[2])
				town._book(t, "buy", ore, int(offer[3]), str(offer[0]), -int(offer[2]))
				store[ore] = int(store.get(ore, 0)) + int(offer[3])
				want -= int(offer[3])
				got += int(offer[3])
				took = true
				break

			if not took:
				break

		if got > 0:
			t["store"] = store
			ahead_n += got
			town._log(t, "Tom bought %d %s ahead for the next builds' %s; funds %d copper" % [got, ore, str(ingot).replace("_", " ") + "s", int(t["funds_copper"])])

	if ahead_n > 0:
		town._dirty = true

	return ahead_n


# Food over the larder's keep for Tom's yard lot (Lane A 6bcd5350: funds 2,028 to 1,075 copper in 7 days with 10 sales, while the camp larder
# held 110,960 food against its quota of 228 and none was sold; the vendors buy food). The larder keeps forage.full_days of meals for the
# staff (at least the count's food quota); of the food over that, Tom takes at most trades.food_sale_a_day portions (TownMoney.larder_portions, 600 kcal each since food plan F1b)
# a round from the camp larder piles, the most valued food first. Rows as _load_lot's, with a 5th field "camp": what does not sell goes back to its larder pile
# (lot_back). Thread picks: the keep and the day's most.
# shortcut: Tom loads the food at the yard with the yard's lot, though it lies by the fire, and what does not sell goes back to the larder
# from the yard; a walk by the fire first is a later slice (the larder is about 150 m from the yard).
static func food_lot(town, t: Dictionary) -> Array:
	var most: int = int(town.cfg.get("trades", {}).get("food_sale_a_day", 0))
	var fc: Dictionary = town.cfg.get("forage", {})

	if most <= 0 or town.items == null or not t.has("camp_piles"):
		return []

	var keep: int = int(fc.get("meal_items", 4)) * (t.get("staff", []) as Array).size() * int(fc.get("full_days", 10))
	var left: int = mini(most, preload("res://src/stream/town_money.gd").larder_portions(town, t) - maxi(keep, int(t.get("inventory", {}).get("food", [0, 0])[1])))   # in portions (a bowl of berries, an apple; Lane B 7873c876)

	if left <= 0:
		return []

	var food = preload("res://src/stream/town_food.gd")
	var left_kcal: int = left * food.portion_kcal(town)   # portions are kcal (food plan F1b), so the lot is sized in kcal
	var foods: Array = (t["camp_piles"] as Dictionary).keys().filter(func(item): return town._larder_foods().has(str(item)) and town._camp_has(t, str(item)) > 0 and food.kcal_of(town, str(item)) > 0)
	foods.sort_custom(func(a, b): return _each(town, str(a)) > _each(town, str(b)))
	var lot: Array = []

	for item in foods:
		if left_kcal <= 0:
			break

		var per: int = maxi(int(_entry(town, str(item)).get("sell_lot", 1)), 1)   # whole sale lots only (review: blueberries sell by the bowl of 250)
		var k: int = food.kcal_of(town, str(item))
		var n: int = floori(float(mini(ceili(float(left_kcal) / float(k)), town._camp_has(t, str(item)))) / float(per)) * per

		if n <= 0:
			continue

		var took: Array = town.items.crew_pile_take(int(t["camp_piles"][item]), str(t["id"]), n)

		if int(took[1]) > 0:
			lot.append([str(item), int(took[0]), int(took[1]), false, "camp"])
			left_kcal -= int(took[1]) * k

	return lot


# What is left of a row of the lot goes back: a camp row (food_lot) on its larder pile, the rest on its yard pile (_put_back).
static func lot_back(town, t: Dictionary, row: Array) -> void:
	if row.size() > 4:
		town._camp_put(t, str(row[0]), int(row[2]))
	else:
		town._put_back(t, str(row[0]), int(row[1]), int(row[2]), bool(row[3]))


# A food's worth for one item: its value over its sale lot (a bowl of 250 blueberries is worth 4).
static func _each(town, item: String) -> float:
	var e: Dictionary = _entry(town, item)
	return float(e.get("value", 0)) / float(maxi(int(e.get("sell_lot", 1)), 1))


static func _entry(town, item: String) -> Dictionary:
	return town.items.table.entry(item) if town.items.table != null else {}


# Tom's buys at the vendors' camp on his round (_sell_round): the works' goods, the next builds' ore ahead, the horse. A round that spends
# nothing sets t.buy_none_s, and no buy round goes out for trades.buy_retry_h game hours (Lane A 6bcd5350: 27 rounds in 7 days, 9 on d3,
# each for ore, nails or a water wheel nobody had; the vendors refill by the hour). The tool sales and the yard's lot still go out.
static func buy_trip(town, t: Dictionary) -> void:
	var funds_was: int = int(t.get("funds_copper", 0))
	town._buy_for_builds(t, int(t.get("buy_reserve", 0)))
	buy_ahead(town, t)
	buy_sleigh(town, t)
	town._buy_horse(t, int(t.get("buy_reserve", 0)))

	if int(t.get("funds_copper", 0)) >= funds_was:
		t["buy_none_s"] = town._now()
		town._log(t, "Tom found nothing he could buy for the works; the next buy round in %d game hours" % int(_retry_h(town)))


# True when Tom's buy round may go out: it is due today, and no round came back with nothing in the last trades.buy_retry_h game hours.
static func buy_go(town, t: Dictionary) -> bool:
	return int(t.get("buy_due", -1)) >= town._day(town._now()) and town._now() - float(t.get("buy_none_s", -1.0e12)) >= _retry_h(town) * 3600.0


static func _retry_h(town) -> float:
	return float(town.cfg.get("trades", {}).get("buy_retry_h", 3.0))


# The log sleigh's goods the town is short of (hauling.sleigh_goods: 12 sticks and 8 twine; no trader offers a lot of sticks now, so in
# practice the twine), bought on Tom's round while the town is carting and until the sleigh is made (Lane A 6bcd5350: "the log sleigh waits for twine" d4-d8; the fibre within reach of the fire was gone, plant_fibre
# 8 of 140, and Hob sells twine). Laid on the yard's goods piles, where _make_sleigh takes them, and the sleigh is tried again today (review:
# its one try a day had passed). Only above t.buy_reserve. Thread pick: bought once the sleigh is due (BuildOrder.sleigh_due; was carting), not after the fibre runs out. How many
# it bought.
static func buy_sleigh(town, t: Dictionary) -> int:
	var hc: Dictionary = town.cfg.get("hauling", {})

	if town.trade == null or town.items == null or not preload("res://src/stream/build_order.gd").sleigh_goods_due(town, t):
		return 0   # Lane A 37bcd57a: once River Rd is done on a laid-out yard, not only while carting (the sleigh came d5)

	var n: int = 0

	for g in hc.get("sleigh_goods", []):
		var item: String = str(g[0])
		var short: int = int(g[1]) - town._town_has(t, item)

		var got: int = 0

		for _k in 50:   # one lot a buy, the offers asked again each time (as buy_ahead)
			var took: bool = false

			for offer in town._outside_first(town.trade.town_item_offers(item)):
				if short <= 0 or int(offer[2]) > int(t.get("funds_copper", 0)) - int(t.get("buy_reserve", 0)) or not bool(town.trade.town_buy(str(offer[0]), item, int(offer[2]), int(offer[3]))):
					continue

				t["funds_copper"] = int(t["funds_copper"]) - int(offer[2])
				town._book(t, "buy", item, int(offer[3]), str(offer[0]), -int(offer[2]))
				town._yard_goods(t, str(town.items.town_item_number(item)), int(offer[3]))
				short -= int(offer[3])
				got += int(offer[3])
				took = true
				break

			if not took:
				break

		if got > 0:
			n += got
			town._log(t, "Tom bought %d %s for the log sleigh; funds %d copper" % [got, item, int(t["funds_copper"])])

	if n > 0:
		t.erase("sleigh_h")   # _make_sleigh tries again now

	return n

