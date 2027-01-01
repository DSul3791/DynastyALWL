extends RefCounted
# The morning market's producer stalls (food plan slice F4b, /mnt/project-files/design/FOOD_SYSTEM_PLAN.md 3.5; Dave approved the plan
# 29 Dec 2026; Dave 29 Dec 19:45Z: "hunters fishers and farmers all work for themselves").
# - When: market.open_h to market.close_h game time (7:00 to 13:00), on the producer's own work day (TownWeek.work_day: his days off close
#   his stall).
# - Where: a free town Sales stall (works market_stall_N, food plan F4a, built). A stall is free when no producer holds it today.
# - What: his own goods (the farmer's job.own) over his winter keep (TownFood.farmer_keep_kcal, with his root cellar; in autumn it holds
#   back his winter market stock too, which he sells in winter, F8c-1): a food that does not keep
#   all goes; a keeping food only over the keep. Shortest shelf first, up to market.carry_kg in one trip (NPC same rules: he carries it).
#   A day's goods worth under market.min_w copper (W) do not open a stall.
# - Price: M = W x market.mult (1.1) a sale lot (items.json sell_lot), as a player's stall price. Buyers pay into the stall's till
#   (server_stalls.gd): players, and the day innkeeper (inn_plan, F4c), who walks to the stalls after open and buys what his kitchen lacks
#   (TownInnWants.short) at M, paid from the town funds above Tom's buy reserve out of the inn purse (as the want list, F2), carries it to
#   the yard's goods end (the larder). A good a stall offered today is not on the want list (TownInnWants.offered). Temple buys: later.
# - In person: he walks to the stall's stand spot (the order's work spot), stocks it there and stands at it till close.
# - Close (13:00, or his next step on a later day): the till into his purse; food that spoils within market.spoil_h game hours (3 days) is sold
#   to the town (TownTrades.town_sell: the buy price for the need (a larder food by kcal, buy_value), trades.surplus_share over it; Dave 22 Dec 2026: they sell whatever they have to the
#   town); the rest goes back to his own store. His field work goes on after close.
# - Own account (plan 3.8, market.own_roles): the hunter and the fisher get no wage and no piece pay; they own their catch. At the yard the
#   town buys the larder food it needs at its buy price (by kcal); raw meat and fish (no larder need) and the rest wait in rec.own for a stall the next market
#   morning (stall_plan, between rounds); food still in rec.own at his next drop goes to the town first. At close all unsold food goes to the town
#   (sweep() closes a stall his plan left open: sick, on leave; only the farmer, market.keep_unsold, keeps stock). Other goods (hides, feathers) and all of it
#   with no built stall: sold to the town on its terms (TownTrades.town_sell). The fisher buys his salt from the town at R (TownTrades.town_buy).
# Shortcuts: Town stalls also show in server_stalls.item_offers, so a town buy could take from them at M; no town buy reads
# farm food from offers now (ore, sleigh goods, weapons). No winter or season factor on M (R-NPC-TOWN-NO-HARD-PRICES). At close the unsold goods go back to his store
# (job.own, a record, as the farm's own store) and the fresh food onto the yard's piles without a carry trip (R-NPC-SAME-RULES shortcut, as
# the farmer's other store moves; a pack trip home is later work). Thread picks: the numbers.

const TownFood := preload("res://src/stream/town_food.gd")
const TownTrades := preload("res://src/stream/town_trades.gd")
const TownReserve := preload("res://src/stream/town_reserve.gd")
const TownWeek := preload("res://src/stream/town_week.gd")
const TradePrices := preload("res://src/shared/trade_prices.gd")
const TownInnWants := preload("res://src/stream/town_inn_wants.gd")
const TownGoodwill := preload("res://src/stream/town_goodwill.gd")   # the goodwill share of a catch (food plan F6a)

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
	sweep(town, t)
	var held: Dictionary = {}

	for holder in _holders(town, t):
		if (holder.get("market", {}) as Dictionary).has("stall"):
			held[int(holder["market"]["stall"])] = true

	for row in stalls(town, t):
		if not held.has(int(row[1])) and town.items.crew_store_count(int(row[1]), "apple") >= 0:   # -1: gone, or still a site
			return row

	return []


# Who can hold a stall: the farm orders (job.market) and the own-account staff (rec.market: the hunter, the fisher).
static func _holders(town, t: Dictionary) -> Array:
	var out: Array = (t.get("jobs", []) as Array).duplicate()

	for id in t.get("staff", []):
		var rec: Dictionary = town.staff.get(str(id), {}) if "staff" in town else {}

		if rec.has("market"):
			out.append(rec)

	return out


# An own-account producer's stall from an earlier day, or past close, is closed here when his own plan did not run (sick, on leave): the
# till to his purse, his food to the town (close).
static func sweep(town, t: Dictionary) -> void:
	var now: float = town._now()

	for holder in _holders(town, t):
		var m: Dictionary = holder.get("market", {})

		if holder.has("role") and not m.is_empty() and (int(m.get("day", -1)) != town._day(now) or not open_at(town, now)):
			close(town, t, holder, holder)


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
	var goods: Dictionary = sale_goods(town, job.get("own", {}), TownFood.farmer_keep_kcal(town, t, rec, true), cellar)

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
		var goods: Dictionary = sale_goods(town, job.get("own", {}), TownFood.farmer_keep_kcal(town, t, rec, true), cellar)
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
	else:
		load("res://src/stream/town_home_food.gd").barter(town, t, rec, int(m["stall"]))   # food plan F5b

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
		var seen: Dictionary = t.get("market_offered", {})
		seen[str(item)] = town._day(town._now())   # the inn's want list skips it today (F4c)
		t["market_offered"] = seen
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
	var sold: int = 0

	if till > 0 and not rec.is_empty():
		data["till"] = 0
		TownTrades.purse_add(rec, till)
		TownGoodwill.book(t, "sold", till, str(rec.get("name", rec.get("id", "?"))))   # the admin report's market sales by producer (food plan 3.15)

	for item in m.get("stocked", {}):
		var held: int = town.items.crew_store_count(id, str(item))   # -1: the stall is gone
		var left: int = maxi(held, 0)
		var got: int = town.items.crew_store_take(id, str(item), left) if left > 0 else 0
		var shelf: float = TownReserve.shelf_h(town, str(item))
		data["prices"].erase(str(item))

		if held >= 0 and not rec.is_empty() and TownFood.season(town, t) == "winter" and str(rec.get("role", "")) == "farmer":
			sold += maxi(int(m["stocked"][item]) - got, 0) * TownFood.kcal_of(town, str(item))   # his winter market sales, sold out too: next autumn's stock (F8c-1)

		if got <= 0:
			continue

		if not rec.is_empty() and ((shelf >= 0.0 and shelf <= float(_c(town).get("spoil_h", 72.0))) or not (_c(town).get("keep_unsold", ["farmer"]) as Array).has(str(rec.get("role", "")))):   # the hunter and the fisher keep no stock: all of it to the town
			to_town += TownTrades.town_sell(town, t, rec, str(item), got)
		else:
			own[item] = int(own.get(item, 0)) + got
			back.append("%d %s" % [got, str(item)])

	job["own"] = own

	if sold > 0:
		var ex: Dictionary = rec.get("ledger_extra", {})
		var y: String = str(TownFood.year(town))
		var ws: Dictionary = ex.get("winter_sold", {})
		ws[y] = int(ws.get(y, 0)) + sold
		ex["winter_sold"] = {y: ws[y], str(int(y) - 1): ws.get(str(int(y) - 1), 0)}   # this winter and the last only
		rec["ledger_extra"] = ex

	if "_dirty" in town.items:
		town.items._dirty = true   # the stall's till and prices are saved with its world item

	if (m.get("field_spot", []) as Array).size() >= 2:
		job["spot"] = m["field_spot"]   # back to his field work
	elif m.has("field_spot"):
		job.erase("spot")

	job.erase("market")
	town._dirty = true

	if m.has("stocked"):
		town._log(t, "%s closed the market stall: sold %d copper%s%s; purse %d copper" % [str(rec.get("name", "the farmer")), till,
			"; %d copper of food to the town" % to_town if to_town > 0 else "", "; %s back to his store" % ", ".join(back) if not back.is_empty() else "",
			int(rec.get("purse", 0))])


# The day innkeeper's market buy (F4c), in his shift before his shelf restock (TownInnkeeper._innkeeper_plan). Once a day while the market is
# open: the first held stall with goods his kitchen lacks. He walks to it, buys up to the lack and market.carry_kg at M a lot (the coin into
# the stall's till, from the funds above Tom's buy reserve, out of the inn purse), walks to the yard's goods end and puts it on the piles.
# rec.market_buy: {"state": "go"|"back", "stall", "w", "got": {item: n}, "day"}. {} when he has nothing to do here.
static func inn_plan(town, t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	if town.items == null or _c(town).is_empty() or not TownInnWants.on(town, t) or not t.get("yard", {}).has("half_l"):
		return {}

	var now: float = town._now()
	var day: int = town._day(now)
	var b: Dictionary = rec.get("market_buy", {})

	if b.is_empty():
		if not open_at(town, now) or int(rec.get("market_buy_day", -1)) == day or now < float(rec.get("market_look_s", -1.0)) \
				or not (rec.get("restock", {}).get("got", {}) as Dictionary).is_empty():
			return {}   # closed, been today, looked a moment ago, or his hands hold a shelf load (carry limit)

		rec["market_look_s"] = now + float(_c(town).get("look_h", 0.25)) * 3600.0   # no stall stocked yet (the farmer walks there after 7:00): he looks again soon
		var row: Array = _inn_stall(town, t, TownInnWants.short(town, t))

		if row.is_empty():
			return {}

		rec["market_buy_day"] = day
		town._dirty = true
		b = {"state": "go", "stall": int(row[1]), "w": str(row[0]), "got": {}, "day": day}
		rec["market_buy"] = b

	if int(b.get("day", -1)) != day:
		_inn_drop(town, t, rec, b)   # a new day: what he carries goes onto the piles (shortcut: no walk), the trip ends
		return {}

	var reach: float = float(town.cfg.get("tools", {}).get("store_reach_m", 3.0)) - 0.5

	if str(b["state"]) == "go":
		var sp: Array = t.get(str(b["w"]), {}).get("spot", [])

		if sp.size() < 2 or not open_at(town, now):
			b["state"] = "back"   # the stall is gone, or the market closed on his way
			town._dirty = true
			return {}

		var at: Vector3 = town._v3(Vector2(float(sp[0]), float(sp[1])))

		if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > reach:
			return {"goal": town._via_road(rec, npc, at), "mps": 1.6}

		_inn_buy(town, t, rec, b)
		return {"work": true, "face": at}

	var goods: Vector3 = town._goods_spot(t["yard"], 0)

	if Vector2(goods.x - npc["pos"].x, goods.z - npc["pos"].z).length() > reach:
		return {"goal": town._via_road(rec, npc, goods), "mps": 1.6}

	_inn_drop(town, t, rec, b)
	return {"work": true, "face": goods}


# The first held, stocked stall that holds a good of a group in `lack`: [works key, world id], [] none.
static func _inn_stall(town, t: Dictionary, lack: Dictionary) -> Array:
	if lack.is_empty():
		return []

	sweep(town, t)

	for holder in _holders(town, t):
		var m: Dictionary = holder.get("market", {})

		if not m.has("stocked"):
			continue

		for group in lack:
			for id in town.items.town_fills(str(group)):
				if town.items.crew_store_count(int(m["stall"]), str(id)) > 0:
					return [str(m["w"]), int(m["stall"])]

	return []


# At the stall: he buys what the kitchen lacks, up to carry_kg, at M a lot (whole lots' share, as a player's buy).
static func _inn_buy(town, t: Dictionary, rec: Dictionary, b: Dictionary) -> void:
	var id: int = int(b["stall"])
	var data: Dictionary = _stall_data(town, id)
	var lack: Dictionary = TownInnWants.short(town, t)
	var avail: int = int(t.get("funds_copper", 0)) - town._buy_reserve(t)
	var kg: float = 0.0
	var most_kg: float = float(_c(town).get("carry_kg", 40.0))
	var got: Dictionary = b["got"]

	for held in rec.get("shelf_hold", {}):   # what he still carries for his shelf counts toward the carry limit
		kg += float(town.items.crew_item_kg(str(held))) * float(rec["shelf_hold"][held])
	var paid: int = 0
	var said: Array = []

	for group in lack:
		var left: int = int(lack[group])

		for item in town.items.town_fills(str(group)):
			var each_kg: float = maxf(float(town.items.crew_item_kg(str(item))), 0.001)
			var n: int = mini(mini(left, maxi(town.items.crew_store_count(id, str(item)), 0)), floori((most_kg - kg) / each_kg))
			var entry: Dictionary = town.items.table.entry(str(item))
			var lot: int = TradePrices.shelf_lot(entry)
			var price: int = int(data["prices"].get(str(item), lot_price(town, str(item))))

			while n > 0 and TradePrices.total_to_pay(price, lot, n) > avail - paid:
				n -= 1   # only what the funds still pay

			var took: int = town.items.crew_store_take(id, str(item), n) if n > 0 else 0

			if took <= 0:
				continue

			paid += TradePrices.total_to_pay(price, lot, took)
			left -= took
			kg += float(took) * each_kg
			got[str(item)] = int(got.get(str(item), 0)) + took
			said.append("%d %s" % [took, str(item)])

			if left <= 0:
				break

	if paid > 0:
		data["till"] = int(data.get("till", 0)) + paid
		t["funds_copper"] = int(t.get("funds_copper", 0)) - paid
		t["inn_purse"] = int(t.get("inn_purse", 0)) - paid
		town._book(t, "buy", "market food", 1, "the market", -paid)

		if "_dirty" in town.items:
			town.items._dirty = true

	b["state"] = "back"
	town._dirty = true
	town._log(t, "%s bought %s at the market for %d copper" % [str(rec.get("name", "the innkeeper")), ", ".join(said) if not said.is_empty() else "nothing", paid])


# At the yard's goods end: what he bought onto the piles (the larder); the trip ends.
static func _inn_drop(town, t: Dictionary, rec: Dictionary, b: Dictionary) -> void:
	for item in b.get("got", {}):
		town._yard_goods(t, str(town.items.town_item_number(str(item))), int(b["got"][item]))

	rec.erase("market_buy")
	town._dirty = true


# --- The temple keeper's market buys (food plan F6b, 3.9: "The temple keeper buys food at the market with the alms coin") ---

# Her day trip, as the innkeeper's (inn_plan): while the market is open, once a day, when the pantry holds under goodwill.buy_days of
# bowls and the alms hold goodwill.buy_min copper, she walks to a stocked stall, buys food for the pantry (the most kcal a copper first) with the
# alms (paid from the funds, where the alms are held), and carries it to the temple (the altar spot) into the pantry. {} when not on a trip.
static func temple_plan(town, t: Dictionary, rec: Dictionary, npc: Dictionary, home: Vector3) -> Dictionary:
	if town.items == null or _c(town).is_empty() or home == Vector3.INF:
		return {}

	var now: float = town._now()
	var day: int = town._day(now)
	var b: Dictionary = rec.get("temple_buy", {})

	if b.is_empty():
		if not open_at(town, now) or int(rec.get("temple_buy_day", -1)) == day or now < float(rec.get("market_look_s", -1.0)) \
				or _temple_need(town, t) <= 0 or mini(int(t.get("temple_alms", 0)), int(t.get("funds_copper", 0))) < int(town.cfg.get("goodwill", {}).get("buy_min", 5)):
			return {}   # closed, been today, looked a moment ago, the pantry is full enough, or under buy_min copper of alms (or funds)

		rec["market_look_s"] = now + float(_c(town).get("look_h", 0.25)) * 3600.0
		var row: Array = _food_stall(town, t)

		if row.is_empty():
			return {}

		rec["temple_buy_day"] = day
		b = {"state": "go", "stall": int(row[1]), "w": str(row[0]), "got": {}, "day": day}
		rec["temple_buy"] = b
		town._dirty = true

	if int(b.get("day", -1)) != day:
		_temple_drop(town, t, rec, b)   # a new day: what she carries goes into the pantry (shortcut: no walk), the trip ends
		return {}

	var reach: float = float(town.cfg.get("tools", {}).get("store_reach_m", 3.0)) - 0.5

	if str(b["state"]) == "go":
		var sp: Array = t.get(str(b["w"]), {}).get("spot", [])

		if sp.size() < 2 or not open_at(town, now):
			b["state"] = "back"
			town._dirty = true
			return {}

		var at: Vector3 = town._v3(Vector2(float(sp[0]), float(sp[1])))

		if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > reach:
			return {"goal": town._via_road(rec, npc, at), "mps": 1.6}

		_temple_buy(town, t, rec, b)
		return {"work": true, "face": at}

	if Vector2(home.x - npc["pos"].x, home.z - npc["pos"].z).length() > reach:
		return {"goal": town._via_road(rec, npc, home), "mps": 1.6}

	_temple_drop(town, t, rec, b)
	return {}


# kcal the pantry lacks of goodwill.buy_days of bowls.
static func _temple_need(town, t: Dictionary) -> int:
	var gc: Dictionary = town.cfg.get("goodwill", {})
	return int(gc.get("buy_days", 7)) * int(gc.get("bowls_a_day", 4)) * TownFood.bowl_kcal(town) - TownGoodwill.pantry_kcal(town, t)


# The first held, stocked stall that holds any food: [works key, world id], [] none.
static func _food_stall(town, t: Dictionary) -> Array:
	sweep(town, t)

	for holder in _holders(town, t):
		var m: Dictionary = holder.get("market", {})

		if not m.has("stocked"):
			continue

		for item in m["stocked"]:
			if TownFood.kcal_of(town, str(item)) > 0 and town.items.crew_store_count(int(m["stall"]), str(item)) > 0:
				return [str(m["w"]), int(m["stall"])]

	return []


static func _temple_buy(town, t: Dictionary, rec: Dictionary, b: Dictionary) -> void:
	var id: int = int(b["stall"])
	var data: Dictionary = _stall_data(town, id)
	var need: int = _temple_need(town, t)
	var avail: int = mini(int(t.get("temple_alms", 0)), int(t.get("funds_copper", 0)))
	var kg: float = 0.0
	var most_kg: float = float(_c(town).get("carry_kg", 40.0))
	var got: Dictionary = b["got"]
	var paid: int = 0
	var said: Array = []
	var foods: Array = []

	for item in data.get("prices", {}):
		if TownFood.kcal_of(town, str(item)) > 0 and town.items.crew_store_count(id, str(item)) > 0:
			foods.append(str(item))

	var per: Dictionary = {}   # kcal a copper: a price is for a sale lot (items.json sell_lot)

	for item in foods:
		per[item] = float(TownFood.kcal_of(town, item) * TradePrices.shelf_lot(town.items.table.entry(item))) / maxf(float(data["prices"][item]), 1.0)

	foods.sort_custom(func(x, y): return float(per[x]) > float(per[y]))

	for item in foods:
		if need <= 0:
			break

		var k: int = TownFood.kcal_of(town, item)
		var each_kg: float = maxf(float(town.items.crew_item_kg(item)), 0.001)
		var n: int = mini(mini(ceili(float(need) / float(k)), town.items.crew_store_count(id, item)), floori((most_kg - kg) / each_kg))
		var lot: int = TradePrices.shelf_lot(town.items.table.entry(item))
		var price: int = int(data["prices"][item])

		while n > 0 and TradePrices.total_to_pay(price, lot, n) > avail - paid:
			n -= 1   # only what the alms still pay

		var took: int = town.items.crew_store_take(id, item, n) if n > 0 else 0

		if took <= 0:
			continue

		paid += TradePrices.total_to_pay(price, lot, took)
		need -= took * k
		kg += float(took) * each_kg
		got[item] = int(got.get(item, 0)) + took
		said.append("%d %s" % [took, item])

	if paid > 0:
		data["till"] = int(data.get("till", 0)) + paid
		t["funds_copper"] = int(t.get("funds_copper", 0)) - paid
		t["temple_alms"] = int(t.get("temple_alms", 0)) - paid
		town._book(t, "buy", "temple food", 1, "the market", -paid)

		if "_dirty" in town.items:
			town.items._dirty = true

	b["state"] = "back"
	town._dirty = true
	town._log(t, "%s bought %s at the market for the temple pantry with %d copper of alms" % [str(rec.get("name", "the temple keeper")), ", ".join(said) if not said.is_empty() else "nothing", paid])


# At the temple: what she bought into the pantry; the trip ends.
static func _temple_drop(town, t: Dictionary, rec: Dictionary, b: Dictionary) -> void:
	for item in b.get("got", {}):
		TownGoodwill.pantry_add(town, t, str(item), int(b["got"][item]))

	rec.erase("temple_buy")
	town._dirty = true


# --- Own account (food plan 3.8; Dave 29 Dec 2026 19:45Z: "hunters fishers and farmers all work for themselves") ---

# True for a role that works on its own account (market.own_roles: the hunter and the fisher; the farmer always has).
static func own_role(town, rec: Dictionary) -> bool:
	return (_c(town).get("own_roles", []) as Array).has(str(rec.get("role", "")))


# His own account from now: no wage (an older save's hire wage goes), no piece pay; meals from his purse (a trade, TownTrades). As the other
# trades, he pays no inn night (ServerTown pays it for the output roles only). Shortcut: an older save's town account credit and owed wage
# stay with their own rules (cash-out, owed repay).
static func own_account(town, rec: Dictionary) -> void:
	if own_role(town, rec) and (int(rec.get("wage_copper", 0)) != 0 or float(rec.get("earned", 0.0)) != 0.0):
		rec["wage_copper"] = 0
		rec.erase("earned")
		town._dirty = true


# His catch at the yard (the hunter's pack, the fisher's basket): {item: n}. Food the town needs it buys at its buy price now (by kcal; TownTrades.town_wants);
# the rest of the food he keeps for his market stall (rec.own) once the town has a built stall; everything else, and all of it with no
# stall, he sells to the town on its terms (TownTrades.town_sell: the buy price for the need, trades.surplus_share over it). Not own account: onto the
# yard's goods piles as before. -> copper paid.
static func drop_catch(town, t: Dictionary, rec: Dictionary, goods: Dictionary) -> int:
	var paid: int = 0
	var own: Dictionary = rec.get("own", {})
	var stall: bool = not stalls(town, t).is_empty() and not _c(town).is_empty()

	if own_role(town, rec):
		for item in own.keys():   # food from an earlier catch that missed a market morning (day off, no free stall, over carry_kg): to the town now
			paid += TownTrades.town_sell(town, t, rec, str(item), int(own[item]))

		own = {}
		rec.erase("own")

	for item in goods:
		var n: int = int(goods[item])

		if n <= 0:
			continue

		if not own_role(town, rec):
			town._yard_goods(t, str(town.items.town_item_number(str(item))), n)
			continue

		n -= TownGoodwill.give_kind(town, t, rec, str(item), n)   # his goodwill share of the food to the temple pantry first (food plan F6a)

		if n <= 0:
			continue

		if stall and TownFood.kcal_of(town, str(item)) > 0:
			var full: int = TownTrades.town_wants(town, t, str(item), n) if (town._larder_foods() as Array).has(str(item)) else 0   # a larder food to its need; raw meat and fish (no larder need) all wait for the stall
			paid += TownTrades.town_sell(town, t, rec, str(item), full)
			own[item] = int(own.get(item, 0)) + n - full
		else:
			paid += TownTrades.town_sell(town, t, rec, str(item), n)

	if not own.is_empty():
		rec["own"] = own

	return paid


# The own-account producer's market morning (the hunter, the fisher: their plan, not an order). `ready`: not in the middle of a round.
# Once a work day while the market is open, with his own food worth min_w and a free built stall: he walks to it, stocks it at M and stands
# at it till close; then close() (all unsold food to the town). {} when not at the market.
static func stall_plan(town, t: Dictionary, rec: Dictionary, npc: Dictionary, ready: bool) -> Dictionary:
	if town.items == null or _c(town).is_empty() or not own_role(town, rec):
		return {}

	var now: float = town._now()
	var day: int = town._day(now)
	var m: Dictionary = rec.get("market", {})

	if m.is_empty():
		if not ready or not open_at(town, now) or int(rec.get("market_day", -1)) == day or not TownWeek.work_day(town, now, t, rec):
			return {}

		rec["market_day"] = day
		var goods: Dictionary = sale_goods(town, rec.get("own", {}), 0, 0)
		var worth: float = 0.0

		for item in goods:
			worth += TownTrades._value(town, str(item)) * float(goods[item])

		var row: Array = free_stall(town, t) if worth >= float(_c(town).get("min_w", 10)) else []
		town._dirty = true

		if row.is_empty():
			return {}

		m = {"stall": int(row[1]), "w": str(row[0]), "goods": goods, "day": day}
		rec["market"] = m

	if int(m.get("day", -1)) != day or not open_at(town, now):
		close(town, t, rec, rec)
		return {}

	var sp: Array = t.get(str(m["w"]), {}).get("spot", [])

	if sp.size() < 2:
		close(town, t, rec, rec)   # the stall is gone
		return {}

	var at: Vector3 = town._v3(Vector2(float(sp[0]), float(sp[1])))

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > float(town.cfg.get("tools", {}).get("store_reach_m", 3.0)) - 0.5:
		return {"goal": town._via_road(rec, npc, at), "mps": 1.6}

	if not m.has("stocked"):
		_stock(town, t, rec, rec)
	else:
		load("res://src/stream/town_home_food.gd").barter(town, t, rec, int(m["stall"]))   # food plan F5b (load, not preload: town_home_food preloads this file)

	return {"face": at, "work": false}
