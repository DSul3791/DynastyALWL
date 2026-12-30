extends RefCounted
# The morning market's producer stalls (food plan slice F4b, /mnt/project-files/design/FOOD_SYSTEM_PLAN.md 3.5; Dave approved the plan
# 29 Dec 2026; Dave 29 Dec 19:45Z: "hunters fishers and farmers all work for themselves").
# - When: market.open_h to market.close_h game time (7:00 to 13:00), on the producer's own work day (TownWeek.work_day: his days off close
#   his stall).
# - Where: a free town Sales stall (works market_stall_N, food plan F4a, built). A stall is free when no producer holds it today.
# - What: his own goods (the farmer's job.own) over his winter keep (TownFood.winter_kcal, with his root cellar): a food that does not keep
#   all goes; a keeping food only over the keep. Shortest shelf first, up to market.carry_kg in one trip (NPC same rules: he carries it).
#   A day's goods worth under market.min_w copper (W) do not open a stall.
# - Price: M = W x market.mult (1.1) a sale lot (items.json sell_lot), as a player's stall price. Buyers pay into the stall's till
#   (server_stalls.gd): players now; the NPC buyers (innkeeper, temple) come in F4c.
# - In person: he walks to the stall's stand spot (the order's work spot), stocks it there and stands at it till close.
# - Close (13:00, or his next step on a later day): the till into his purse; food that spoils within market.spoil_h game hours (3 days) is sold
#   to the town (TownTrades.town_sell: W for the need, trades.surplus_share over it; Dave 22 Dec 2026: they sell whatever they have to the
#   town); the rest goes back to his own store. His field work goes on after close.
# Shortcuts: the farmer only. The hunter and the fisher are still wage staff whose catch is the town's; they sell here once they work on their
# own account (plan 3.8). Town stalls also show in server_stalls.item_offers, so a town buy could take from them at M; no town buy reads
# farm food from offers now (ore, sleigh goods, weapons). No season factor on M yet (F8). At close the unsold goods go back to his store
# (job.own, a record, as the farm's own store) and the fresh food onto the yard's piles without a carry trip (R-NPC-SAME-RULES shortcut, as
# the farmer's other store moves; a pack trip home is later work). Thread picks: the numbers.

const TownFood := preload("res://src/stream/town_food.gd")
const TownTrades := preload("res://src/stream/town_trades.gd")
const TownReserve := preload("res://src/stream/town_reserve.gd")
const TownWeek := preload("res://src/stream/town_week.gd")
const TradePrices := preload("res://src/shared/trade_prices.gd")

const DAY_S := 86400.0


static func _c(town) -> Dictionary:
	return town.cfg.get("market", {})


# True from open_h to close_h of the game day at `now`.
static func open_at(town, now: float) -> bool:
	var h: float = fmod(now, DAY_S) / 3600.0
	return h >= float(_c(town).get("open_h", 7.0)) and h < float(_c(town).get("close_h", 13.0))


# The built town stalls: [[works key, world id], ...] in works order.
static func stalls(town, t: Dictionary) -> Array:
	var out: Array = []

	for w in town._trade_stations():
		if str(town.cfg["works"][w].get("station", "")) == "sales_stall" and (t.get("works", []) as Array).has(w) and int(t.get(w, {}).get("id", 0)) != 0:
			out.append([str(w), int(t[w]["id"])])

	return out


# A built stall no producer holds today: [works key, world id], [] none.
static func free_stall(town, t: Dictionary) -> Array:
	var held: Dictionary = {}

	for job in t.get("jobs", []):
		if (job.get("market", {}) as Dictionary).has("stall"):
			held[int(job["market"]["stall"])] = true

	for row in stalls(town, t):
		if not held.has(int(row[1])) and town.items.crew_store_count(int(row[1]), "apple") >= 0:   # -1: gone, or still a site
			return row

	return []


# M for one sale lot of item: W x market.mult, rounded up as a trader's shelf price.
static func lot_price(town, item: String) -> int:
	var entry: Dictionary = town.items.table.entry(item) if town.items != null and "table" in town.items and town.items.table != null else {}
	return maxi(TradePrices.lot_to_pay(TradePrices.shelf_value(entry), float(_c(town).get("mult", 1.1))), 1)


# The goods he takes to his stall today, from his own store `own` ({item: n}) over his winter keep (`need` kcal; `cellar` kcal already in his
# root cellar). {item: n}, shortest shelf first, up to market.carry_kg.
static func sale_goods(town, own: Dictionary, need: int, cellar: int) -> Dictionary:
	var over: int = cellar - need

	for item in own:
		if TownFood.keeps(town, str(item)):
			over += int(own[item]) * TownFood.kcal_of(town, str(item))

	var items: Array = own.keys().filter(func(i): return int(own[i]) > 0 and TownFood.kcal_of(town, str(i)) > 0)
	items.sort_custom(func(a, b): return _shelf(town, str(a)) < _shelf(town, str(b)))
	var out: Dictionary = {}
	var kg: float = 0.0
	var most_kg: float = float(_c(town).get("carry_kg", 40.0))

	for item in items:
		var n: int = int(own[item])
		var k: int = TownFood.kcal_of(town, str(item))

		if TownFood.keeps(town, str(item)):
			n = clampi(floori(float(over) / float(k)), 0, n)

		var each: float = maxf(float(town.items.crew_item_kg(str(item))), 0.001)
		n = mini(n, floori((most_kg - kg) / each))

		if n <= 0:
			continue

		out[item] = n
		kg += float(n) * each

		if TownFood.keeps(town, str(item)):
			over -= n * k

	return out


# Game hours item keeps (never spoils: a large number), for the shortest-first order.
static func _shelf(town, item: String) -> float:
	var h: float = TownReserve.shelf_h(town, item)
	return 1.0e9 if h < 0.0 else h


# True before close on his work day when a stall can still open for him today (goods worth min_w, a free built stall): the farm does not
# block the day while he waits for 7:00 (his shift starts at sunrise + 1 h; an idle field blocked the order and no stall opened).
static func waits(town, t: Dictionary, job: Dictionary, rec: Dictionary, cellar: int) -> bool:
	if town.items == null or rec.is_empty() or _c(town).is_empty() or job.has("market"):
		return false

	var now: float = town._now()

	if fmod(now, DAY_S) / 3600.0 >= float(_c(town).get("open_h", 7.0)) or int(job.get("market_day", -1)) == town._day(now) or not TownWeek.work_day(town, now, t, rec):
		return false

	var worth: float = 0.0
	var goods: Dictionary = sale_goods(town, job.get("own", {}), TownFood.winter_kcal(town, t, rec), cellar)

	for item in goods:
		worth += TownTrades._value(town, str(item)) * float(goods[item])

	return worth >= float(_c(town).get("min_w", 10)) and not free_stall(town, t).is_empty()


# The farmer's market step, called first in his farm step (TownFarmer._farm_step). rec: the farmer; cellar: kcal in his root cellar.
# -> true while he walks to his stall or stands at it (no field work this step).
static func farm_busy(town, t: Dictionary, job: Dictionary, rec: Dictionary, cellar: int) -> bool:
	if town.items == null or _c(town).is_empty():
		return false

	var now: float = town._now()
	var day: int = town._day(now)
	var m: Dictionary = job.get("market", {})

	if rec.is_empty():
		if not m.is_empty() and (int(m.get("day", -1)) != day or not open_at(town, now)):
			close(town, t, job, rec)   # the farmer left the order: his stall is still cleared at close

		return false

	if m.is_empty():
		if not open_at(town, now) or int(job.get("market_day", -1)) == day or not TownWeek.work_day(town, now, t, rec):
			return false

		job["market_day"] = day   # one try a day: no goods, or no free stall, waits for tomorrow
		var goods: Dictionary = sale_goods(town, job.get("own", {}), TownFood.winter_kcal(town, t, rec), cellar)
		var worth: float = 0.0

		for item in goods:
			worth += TownTrades._value(town, str(item)) * float(goods[item])

		var row: Array = free_stall(town, t) if worth >= float(_c(town).get("min_w", 10)) else []

		if row.is_empty():
			town._dirty = true
			return false

		m = {"stall": int(row[1]), "w": str(row[0]), "goods": goods, "day": day, "field_spot": job.get("spot", [])}
		job["market"] = m
		town._dirty = true

	if int(m.get("day", -1)) != day or not open_at(town, now):
		close(town, t, job, rec)
		return false

	if not m.has("stocked"):
		var at: Array = t.get(str(m["w"]), {}).get("spot", [])   # where the stall stands (its row's "at" is its neighbour's work spot)

		if at.size() >= 2 and job.get("spot", []) != [float(at[0]), float(at[1])]:
			job["spot"] = [float(at[0]), float(at[1])]   # the order's work spot: work_spot walks him there
			town._dirty = true

		if not town._at_work(rec, job):
			return true

		_stock(town, t, job, rec)

	return true


# At the stall: his goods from his own store into it, each priced at M a lot.
static func _stock(town, t: Dictionary, job: Dictionary, rec: Dictionary) -> void:
	var m: Dictionary = job["market"]
	var own: Dictionary = job.get("own", {})
	var data: Dictionary = _stall_data(town, int(m["stall"]))
	var stocked: Dictionary = {}
	var said: Array = []

	for item in m.get("goods", {}):
		var n: int = mini(int(m["goods"][item]), int(own.get(item, 0)))
		var put: int = town.items.crew_store_add(int(m["stall"]), str(item), n) if n > 0 else 0

		if put <= 0:
			continue

		own[item] = int(own[item]) - put

		if int(own[item]) <= 0:
			own.erase(item)

		stocked[item] = put
		data["prices"][str(item)] = lot_price(town, str(item))
		said.append("%d %s" % [put, str(item)])

	job["own"] = own
	m["stocked"] = stocked
	town._dirty = true
	town._log(t, "%s opened a market stall: %s" % [str(rec.get("name", "the farmer")), ", ".join(said) if not said.is_empty() else "nothing to sell"])


# The stall's sale data in its world item (server_stalls.gd struct "stall": {prices, till}).
static func _stall_data(town, id: int) -> Dictionary:
	var it: Dictionary = town.items._items.get(id, {}) if "_items" in town.items else {}

	if not it.has("struct"):
		return {"prices": {}, "till": 0}

	if typeof(it["struct"].get("stall")) != TYPE_DICTIONARY:
		it["struct"]["stall"] = {"prices": {}, "till": 0}

	return it["struct"]["stall"]


# Close: the till into his purse; food that spoils within market.spoil_h to the town; the rest back to his own store; the stall freed.
static func close(town, t: Dictionary, job: Dictionary, rec: Dictionary) -> void:
	var m: Dictionary = job.get("market", {})
	var id: int = int(m.get("stall", 0))
	var data: Dictionary = _stall_data(town, id)
	var till: int = int(data.get("till", 0))
	var own: Dictionary = job.get("own", {})
	var to_town: int = 0
	var back: Array = []

	if till > 0 and not rec.is_empty():
		data["till"] = 0
		TownTrades.purse_add(rec, till)

	for item in m.get("stocked", {}):
		var left: int = maxi(town.items.crew_store_count(id, str(item)), 0)
		var got: int = town.items.crew_store_take(id, str(item), left) if left > 0 else 0
		var shelf: float = TownReserve.shelf_h(town, str(item))
		data["prices"].erase(str(item))

		if got <= 0:
			continue

		if shelf >= 0.0 and shelf <= float(_c(town).get("spoil_h", 72.0)) and not rec.is_empty():
			to_town += TownTrades.town_sell(town, t, rec, str(item), got)
		else:
			own[item] = int(own.get(item, 0)) + got
			back.append("%d %s" % [got, str(item)])

	job["own"] = own

	if "_dirty" in town.items:
		town.items._dirty = true   # the stall's till and prices are saved with its world item

	if (m.get("field_spot", []) as Array).size() >= 2:
		job["spot"] = m["field_spot"]   # back to his field work
	else:
		job.erase("spot")

	job.erase("market")
	town._dirty = true

	if m.has("stocked"):
		town._log(t, "%s closed the market stall: sold %d copper%s%s; purse %d copper" % [str(rec.get("name", "the farmer")), till,
			"; %d copper of fresh food to the town" % to_town if to_town > 0 else "", "; %s back to his store" % ", ".join(back) if not back.is_empty() else "",
			int(rec.get("purse", 0))])
