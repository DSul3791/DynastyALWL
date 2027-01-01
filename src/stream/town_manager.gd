extends RefCounted

# Tom the manager's trade (R-NPC-JOB-SETS: the manager's instruction set in its own file): his sale round to the vendors' stalls, the
# day's yard lot, his buys for the town's builds and the wagon's horse. Static functions; `town` is the ServerTown node. Moved out of
# server_town.gd as it was (no rule change); server_town.gd keeps one-line wrappers for its callers and the tests.

const BuildOrder := preload("res://src/stream/build_order.gd")
const HandSaw := preload("res://src/stream/hand_saw.gd")
const NpcCamp := preload("res://src/shared/npc_camp.gd")
const StoreMaster := preload("res://src/stream/town_store_master.gd")


# Tom buys what the town's sites still need and cannot make (not lumber, not what the yard has), order by order in prio order (the order
# the workers build in), the cheapest lot first, from the funds above the reserve (after the wages and the tools). Nobody sells it: the town log says so.
static func buy_for_builds(town, t: Dictionary, reserve: int) -> void:
	if town.trade == null or town.items == null:
		return

	var orders: Array = (t.get("jobs", []) as Array).filter(func(j): return str(j.get("kind", "")) in ["build", "smith", "bake"] and str(j.get("state", "")) != "done")
	orders.sort_custom(func(x, y): return int(x.get("prio", 9)) < int(y.get("prio", 9)))   # low prio first, the order the workers build in (build-order review: not the list order)
	var short: Array = []   # [item, units, order id]: what no trader offers (the job board posts them)

	for job in orders:
		var need: Dictionary = town.items.crew_site_needs(int(job["site"])) if str(job["kind"]) == "build" else {"needs": job.get("needs", [])}   # the smith: the ingots for the tools he must make

		if job.has("sites"):   # a building from a plan: the next look_ahead sites' needs too, so one buy covers a day's work
			var rows: Array = (need.get("needs", []) as Array).duplicate()

			for r in (job["sites"] as Array).slice(0, int(town.cfg.get("works", {}).get(str(job.get("works", "")), {}).get("look_ahead", 20))):
				rows.append_array(town.items.crew_site_needs(int(r[0])).get("needs", []))

			need = {"needs": rows}
		var raw: Dictionary = {}

		for row in need.get("needs", []):
			town._raw_needs(str(row[0]), int(row[1]), raw, 0, t)

		if str(job["kind"]) == "smith" and not town._smelt_cfg(t, "copper_ingot").is_empty():   # the ore for all the parts the sites wait for, not only the next one
			var ingots: Dictionary = town._smith_ingot_demand(t)

			for ingot in ingots:
				raw[ingot] = maxi(int(raw.get(ingot, 0)), int(ingots[ingot]))

			BuildOrder.smith_fuel(town, t, raw.duplicate(), raw)   # and the charcoal to smelt the ore for every ingot he needs (his own orders too), on the same round

		for item in raw:
			var stock: Dictionary = job.get("stock", {})
			var left: int = int(raw[item]) - int(stock.get(item, 0)) - int(job.get("spare", {}).get(item, 0)) - int(job.get("load", {}).get(item, 0)) - town._bench_size(job, item)   # load: carried, not yet put in

			if item in ["lumber", "log"] or item.begins_with("log_") or town._gathered(job, item) or left <= 0 or (str(job["kind"]) == "build" and (town._yard_has(t, item) or town._camp_has(t, item) >= left)) or (town.cfg.get("fit_later", []) as Array).has(item):   # the camp's piles too (Lane A da20ac34)
				continue   # the smith's ingots and fuel: bought even when the yard has a pile of that kind (it may be empty: ore ran short)

			if town._town_makes(t, item):   # made in town (Dave 20 Dec 2026): Tom buys only about buy_share of it, from outside sellers only (the traders; never the town's own stock)
				left = mini(left, ceili(float(raw[item]) * float(town.cfg.get("buy_share", 0.2))) - int(stock.get(item, 0)))

				if left <= 0:
					continue

			var buy: String = item   # the smith's ingot with a smelter: Tom buys its ore if a trader offers it (coordinator 20 Dec 2026), the ingot only if not
			var sm: Dictionary = town._smelt_cfg(t, item) if str(job["kind"]) == "smith" else {}
			var ore: String = str(sm.get("ore", ""))

			if ore != "" and not (town.cfg.get("free_goods", []) as Array).has(ore) and (not town.trade.town_item_offers(ore).is_empty() or int(t.get("store", {}).get(ore, 0)) > 0):   # or the ore bought ahead (StoreMaster.buy_ahead)
				buy = ore
				left = left * maxi(int(sm.get("per", 1)), 1) - int(stock.get(ore, 0))

			var bought: int = 0
			var store: Dictionary = t.get("store", {})   # Tom's goods bought in a bigger lot than an order needed: the next order takes them first
			var from_store: int = mini(int(store.get(buy, 0)), maxi(left, 0))

			if from_store > 0:
				store[buy] = int(store[buy]) - from_store
				stock[buy] = int(stock.get(buy, 0)) + from_store
				left -= from_store

			for _n in 50:
				if left <= 0:
					break

				var took: bool = false

				for offer in town._outside_first(town.trade.town_item_offers(buy)):
					if int(offer[2]) > int(t["funds_copper"]) - reserve or not bool(town.trade.town_buy(str(offer[0]), buy, int(offer[2]), int(offer[3]))):
						continue

					t["funds_copper"] = int(t["funds_copper"]) - int(offer[2])
					town._book(t, "buy", buy, int(offer[3]), str(offer[0]), -int(offer[2]))
					stock[buy] = int(stock.get(buy, 0)) + int(offer[3])
					left -= int(offer[3])
					bought += int(offer[3])
					took = true
					break

				if not took:
					break

			if left < 0:   # the last lot held more than this order needs (Lane A #2726: the smelter kept all 40 clay, the kiln waited a day)
				stock[buy] = int(stock[buy]) + left
				store[buy] = int(store.get(buy, 0)) - left
				left = 0

			t["store"] = store
			job["stock"] = stock

			if bought > 0:
				town._log(t, "Tom bought %d %s for %s; funds %d copper" % [bought, buy, str(job.get("name", "a site")), int(t["funds_copper"])])
				job.erase("blocked_day")

			if left > 0:
				town._log(t, "Tom: %d %s still to buy for %s (none for sale, or no money above the wages kept back)" % [left, buy, str(job.get("name", "a site"))])

				if town.trade.town_item_offers(buy).is_empty():
					short.append([buy, left, str(job.get("id", ""))])

		town._dirty = true

	town.board.post(t, short)   # the job board: a delivery job for each good no trader sells


# Tom buys the wagon's horse (Dave 20 Dec 2026, his card pick "Tom buys one"): from a trader who has one on the shelf (works.wagon.horse: the
# beast master's Horse), after the wages, tools and site buys, from the funds above the reserve. It comes to the wagon (crew_horse).
static func buy_horse(town, t: Dictionary, reserve: int) -> void:
	var wc: Dictionary = town.cfg.get("works", {}).get("wagon", {})

	if town.trade == null or not (t.get("works", []) as Array).has("wagon") or int(t.get("horses", 0)) >= int(wc.get("horses", 1)) + preload("res://src/stream/town_wagon_run.gd").extra_built(t):   # one horse for each extra wagon that stands (logistics L4b)
		return

	for offer in town._outside_first(town.trade.town_item_offers(str(wc.get("horse", "beast_horse")))):
		if int(offer[2]) > int(t["funds_copper"]) - reserve or not bool(town.trade.town_buy(str(offer[0]), str(offer[1]), int(offer[2]), int(offer[3]))):
			continue

		t["funds_copper"] = int(t["funds_copper"]) - int(offer[2])
		town._book(t, "buy", str(offer[1]), int(offer[3]), str(offer[0]), -int(offer[2]))
		t["horses"] = int(t.get("horses", 0)) + 1
		town._dirty = true
		town._log(t, "Tom bought a horse from %s for %d copper; funds %d copper" % [str(offer[0]).capitalize(), int(offer[2]), int(t["funds_copper"])])
		return

	town._log(t, "Tom: no horse for sale, or no money for one above the wages kept back")


static func bag_size(t: Dictionary) -> int:
	var n: int = 0

	for tool_id in t.get("sell_bag", {}):
		n += int(t["sell_bag"][tool_id])

	return n


# Where vendor `npc_id` stands now: his record's place when a player is near (placed), else his stall: by his wagon's door in the vendors'
# camp (camp.json caravan), or his package's marker when that is within camp_m of the camp fire (Hob). INF: away, or none in the camp
# (Lane A #2750: unplaced records read 0, 0, and a marker 360 m out held Tom there all afternoon).
static func stall_of(town, npc_id: String) -> Vector3:
	var vendor: Dictionary = (town.npcs.npcs as Dictionary).get(npc_id, {}) if town.npcs != null else {}

	if vendor.is_empty() or bool(vendor.get("away", false)):
		return Vector3.INF

	if bool(vendor.get("placed", true)):
		return town._v3(Vector2(vendor["pos"].x, vendor["pos"].z))

	var wagon: Dictionary = NpcCamp.wagon_of(npc_id)

	if not wagon.is_empty():
		return town._v3(NpcCamp.wagon_door(wagon))

	var stall: Vector3 = town.npcs._anchor(vendor)
	var fire: Vector2 = NpcCamp.fire_spot()

	if not fire.is_finite() or Vector2(stall.x, stall.z).distance_to(fire) > float(town.cfg.get("startup", {}).get("camp_m", 60.0)):
		return Vector3.INF

	return town._v3(Vector2(stall.x, stall.z))


# Tom's sale round (Dave 21 Dec 2026: "the npcs will actually have to do the actions on the server to accomplish the goals this way the town
# feels alive"): no sale from afar. With startup.sell_load tools in his bag (or any once the tools order is done), or the day's yard lot due
# (_sell, from sell_hour), he walks: to the yard first for the lot (_load_lot), then to each vendor (sell_to and startup.buyers) in turn,
# where that vendor buys what he takes, then back to the yard with what is left of the lot. Tools left at the end: the vendors are full
# today and the town keeps them. Shortcut: what he carries is not drawn. {} when he has no round to walk.
static func sell_round(town, t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var sc: Dictionary = town.cfg.get("startup", {})
	var bag: Dictionary = t.get("sell_bag", {})
	var walk: Dictionary = t.get("sell_round", {})
	var today: int = town._day(town._now())
	var near_m: float = float(sc.get("sell_near_m", 3.0))

	if walk.is_empty():
		if town.trade == null or town.npcs == null:
			return {}

		var tools_on: bool = false

		for j in t.get("jobs", []):
			tools_on = tools_on or (str(j.get("kind", "")) == "tools" and str(j.get("state", "")) != "done")

		var tools_go: bool = bag_size(t) > 0 and int(t.get("vendors_full_day", -1)) < today and (not tools_on or bag_size(t) >= int(sc.get("sell_load", 4)))
		var lot_go: bool = int(t.get("lot_due", -1)) >= today and t.has("yard")
		var buy_go: bool = StoreMaster.buy_go(town, t)   # due, and no empty buy round in the last trades.buy_retry_h game hours (Lane A 6bcd5350)

		if not tools_go and not lot_go and not buy_go:
			return {}

		if not lot_go and t.has("yard") and int(t.get("sold_day", -1)) < today and str(rec.get("role", "")) == "manager":
			t["sold_day"] = today   # the day's lot goes with the first round (Lane A 37bcd57a: a lot round at 10:00 began at the stalls, walked to the yard and back, ~3.5 h of Tom's shift a day)
			lot_go = true
		var buyers: Array = (town.cfg.get("sell_to", []) as Array).duplicate()

		for b in sc.get("buyers", []):
			if not buyers.has(b):
				buyers.append(b)

		buyers = preload("res://src/stream/town_money.gd").buyer_order(town, buyers.filter(func(b): return not town.staff.has(str(b))))   # a vendor who moved in is the town's own, no outside buyer; the most coin first

		walk = {"left": buyers, "yard": lot_go, "buy": buy_go}
		t["sell_round"] = walk
		t.erase("lot_due")
		if buy_go: t.erase("buy_due")   # a buy round held back (StoreMaster.buy_go) keeps its due for the next round
		town._log(t, "%s sets out for the vendors%s%s%s" % [str(rec.get("name", "Tom")), " with the yard's lot" if lot_go else "", " and %d tools" % bag_size(t) if bag_size(t) > 0 else "", " to buy for the works" if buy_go else ""])

	if bool(walk.get("yard", false)):   # to the yard for the lot
		var y: Dictionary = t["yard"]
		var at_yard: Vector3 = town._goods_spot(y, 0)

		if Vector2(at_yard.x - npc["pos"].x, at_yard.z - npc["pos"].z).length() > near_m + 1.0:
			return {"goal": town._via_road(rec, npc, at_yard), "mps": 1.6} if BuildOrder.yard_walk_on(town, t, walk) else {"work": false}   # after walk_s: on to the stalls without the lot

		# winter savings W2: the hardwood log piles are kept while the houses want logs (TownHomeWood.sale_order)
		walk["lot"] = town._load_lot(t, preload("res://src/stream/town_home_wood.gd").sale_order(town, t), false, int(town.cfg.get("sell_logs_a_day", 20)) + town._over_quota(t, "log")) + town._load_lot(t, y.get("goods", []), true, int(town.cfg.get("sell_goods_a_day", 60))) + StoreMaster.food_lot(town, t)
		walk["yard"] = false
		town._dirty = true
		return {"work": true}   # he loads the lot

	var left: Array = walk["left"]
	var lot: Array = walk.get("lot", [])

	while not left.is_empty():
		var at: Vector3 = stall_of(town, str(left[0]))

		if at == Vector3.INF:
			preload("res://src/stream/town_money.gd").skip(town, t, left, "away or not at his stall")   # not at his stall now: the next
			continue

		if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > float(sc.get("sell_reach_m", 1500.0)):
			preload("res://src/stream/town_money.gd").skip(town, t, left, "out of reach")   # no stall within reach of the town: never a walk across the world
			continue

		if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > near_m:
			var now_ms: int = SimTime.msec()

			if str(walk.get("to", "")) != str(left[0]) or now_ms < int(walk.get("ms", 0)):
				walk["to"] = str(left[0])
				walk["ms"] = now_ms

			if now_ms - int(walk["ms"]) > int(float(sc.get("walk_s", 600.0)) * 1000.0):
				town._log(t, "Tom cannot get to %s at %d, %d; he goes on to the next" % [str(left[0]), int(at.x), int(at.z)])
				left.pop_front()   # no way there (water, a cliff): the next
				return {"work": false}

			return {"goal": town._via_road(rec, npc, at), "mps": 1.6}   # he walks there with the goods

		for tool_id in bag.keys():
			if int(bag[tool_id]) <= 0:
				continue

			var got: Array = town.trade.town_sell(str(left[0]), str(tool_id), int(bag[tool_id]))

			if int(got[0]) <= 0:
				continue

			bag[tool_id] = int(bag[tool_id]) - int(got[0])
			t["funds_copper"] = int(t["funds_copper"]) + int(got[1])
			town._book(t, "sale", str(tool_id), int(got[0]), str(left[0]), int(got[1]))   # Tom's ledger: the town's stone tools sold (#3070)
			t["tools_sold"] = int(t.get("tools_sold", 0)) + int(got[0])

			for j in t.get("jobs", []):
				if str(j.get("kind", "")) == "tools":
					j["sold_day"] = int(j.get("sold_day", 0)) + int(got[0])

			town._log(t, "Tom sold %d %s to %s at %d, %d for %d copper; funds %d copper" % [int(got[0]), tool_id, str(left[0]), int(at.x), int(at.z), int(got[1]), int(t["funds_copper"])])

		preload("res://src/stream/town_money.gd").sell_at(town, t, lot, str(left[0]), str(rec.get("name", "Tom")))   # the vendor's town budget in the log, then the lot

		if bool(walk.get("buy", false)):   # at the vendors' camp: the day's buys for the works and the horse (the sellers stand together)
			walk["buy"] = false
			town._log(t, "%s buys for the works at %s's stall, %d, %d" % [str(rec.get("name", "Tom")), str(left[0]), int(at.x), int(at.z)])
			town._at_stalls = true   # an unarmed guard's weapon bought here, in person

			for id in t.get("staff", []):
				town._arm_guard(t, town.staff.get(str(id), {}), int(t.get("buy_reserve", 0)))

			HandSaw.buy_round(town, t)   # the sawyer's saw, in person (hand_saw.gd)
			town._at_stalls = false
			StoreMaster.buy_trip(town, t)   # the works' goods, the next builds' ore ahead (Lane A 8644956e), the horse; an empty round holds the next for trades.buy_retry_h game hours

		left.pop_front()
		town._dirty = true
		return {"work": true, "face": at}   # one vendor a step: the next on his next plan

	var lot_left: int = 0

	for row in lot:
		lot_left += int(row[2])

	if lot_left > 0 and t.has("yard"):   # back to the yard with what nobody bought
		var back: Vector3 = town._goods_spot(t["yard"], 0)

		if Vector2(back.x - npc["pos"].x, back.z - npc["pos"].z).length() > near_m + 1.0:
			return {"goal": town._via_road(rec, npc, back), "mps": 1.6}

		town._unload_lot(t, lot)

	t.erase("sell_round")

	if bag_size(t) > 0:   # nobody took the rest: the vendors are full today; the town keeps them
		t["vendors_full_day"] = today
		t["tool_stock"] = t.get("tool_stock", {})

		for tool_id in bag:
			t["tool_stock"][tool_id] = int(t["tool_stock"].get(tool_id, 0)) + int(bag[tool_id])

		t["sell_bag"] = {}
		town._log(t, "Tom is back: the vendors buy no more town tools today (%d sold in all)" % int(t.get("tools_sold", 0)))

	town._dirty = true
	return {}


# The manager's sale (Dave 19 Dec 2026: the manager sells to the vendors, to keep them stocked and fill the town's coffers; the coffers pay the
# workers). Once a game day from sell_hour, if the manager is paid: up to sell_logs_a_day logs off the yard's piles to the trader with the
# fullest purse, at the price a trader pays anyone. Logs he will not take go back on their pile.
static func sell(town, now: float, working: Array = []) -> void:   # working: the towns on shift now (tick); [] = every town
	if town.trade == null or town.items == null or fposmod(now, town.DAY_S) / 3600.0 < float(town.cfg.get("sell_hour", 10.0)):
		return

	for t in (working if not working.is_empty() else town.towns):
		if int(t.get("sold_day", -1)) >= town._day(now) or not t.has("yard"):
			continue

		var manager: String = ""

		for id in t["staff"]:
			if str(town.staff.get(str(id), {}).get("role", "")) == "manager":
				manager = str(id)

		if manager == "" or not (t["staff"] as Array).any(func(id): return preload("res://src/stream/town_week.gd").buyer(town, t, town.staff.get(str(id), {}))):   # Tom, or on his day off the round's backup (Lane A 37bcd57a d5: no food sold)
			continue

		t["sold_day"] = town._day(now)
		t["lot_due"] = town._day(now)   # Tom walks it (Dave 21 Dec 2026: "the npcs will actually have to do the actions on the server"): _sell_round
		town._dirty = true
