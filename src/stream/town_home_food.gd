extends RefCounted
# Home cooking (food plan /mnt/project-files/design/FOOD_SYSTEM_PLAN.md v1.1 3.2, slice F5a; Dave approved 29 Dec 2026 19:48Z).
# - A household in a built house keeps a home pantry (t.homes[w].pantry {item: n}): the food it bought at the market.
# - Shopping: when the pantry holds under home_food.low_days of the household's rations (TownFood: 2 an adult, 1 a child), one adult on
#   his day off walks to a stocked producer stall in market hours (one trip a household a day) and buys stock_days of rations at M, the
#   most kcal a copper first, from his purse, then his town account (the town funds pay the till that part). He carries it home.
# - Cooking: in a meal window an adult at home roasts the pantry's raw food (cooking.json cooks_into: meat, fish, roots) at the house
#   Fireplace, roast_s game seconds a piece, up to roast_most a time; each batch burns one firewood from the house woodpile (TownHomeWood, winter savings W2), else one he buys from the yard at R (TownTrades.town_price; a tradesperson on his overdraft; no firewood or no coin: no roast).
# - Eating: in a meal window the residents eat at home while the pantry holds food to eat (food with no cooks_into, or cooked).
#   The daily meal charge (ServerTown._buy_meals, _account_meals) takes a staff day of kcal from the pantry first: then he pays nothing
#   to the larder or the kitchen. A child eats a ration from it before the larder (TownFamily._child_food). Short: the charge as before.
# shortcut: the pantry is data, not the house chest's slots, and keeps no freshness (as the larder piles, TownFood).
# shortcut: a roast batch does not light the Fireplace structure; it takes one firewood (woodpile, else yard) in its place. The winter
# evening fire (TownHomeWood) lights it for real.
# shortcut: the residents eat seated at the Fireplace spot (no table seats yet). An adult with raw food and firewood cooks there first.
# shortcut: a resident with no purse and no account credit does not shop (no overdraft for food yet).
# shortcut: a worker away at a front camp eats at the camp first (the charge's order); a pantry meal does not check where he is.
# Barter (slice F5b): see barter() below.
# Numbers in town.json "home_food" are the thread's picks, open to Dave.

const TownFood := preload("res://src/stream/town_food.gd")
const TownTrades := preload("res://src/stream/town_trades.gd")   # the firewood's town price
const TownMarketFood := preload("res://src/stream/town_market_food.gd")
const TownCampCook := preload("res://src/stream/town_camp_cook.gd")
const TradePrices := preload("res://src/shared/trade_prices.gd")
const TownEvening := preload("res://src/stream/town_evening.gd")
const TownHomeWood := preload("res://src/stream/town_home_wood.gd")   # winter savings W2: the woodpile, the log trip, the winter fire


static func _c(town) -> Dictionary:
	return town.cfg.get("home_food", {})


# His built house, or "".
static func home_of(town, t: Dictionary, id: String) -> String:
	if _c(town).is_empty():
		return ""

	for w in t.get("homes", {}):
		if (t["homes"][w].get("ids", []) as Array).has(id):
			return str(w) if str(t.get(str(w), {}).get("state", "")) == "built" else ""

	return ""


# The household's kcal a day: a staff day an adult, a ration a child.
static func day_need(town, t: Dictionary, w: String) -> int:
	var n: int = 0

	for id in t["homes"][w].get("ids", []):
		n += TownFood.day_kcal(town) if town.staff.has(str(id)) else TownFood.ration_kcal(town)

	return n


static func _pantry(t: Dictionary, w: String) -> Dictionary:
	if not t["homes"][w].has("pantry"):
		t["homes"][w]["pantry"] = {}

	return t["homes"][w]["pantry"]


# True when the item is eaten as it is (no cooks_into) and feeds.
static func _eats_now(town, item: String) -> bool:
	return TownCampCook.cooks_into(item) == "" and TownFood.kcal_of(town, item) > 0


# Kcal an item gives at the table: food that cooks counts as its share of a roast (cooking.json cooks_into, cooks_need,
# cooks_give: 8 radishes make one Roast roots, as at a player's fire).
static func meal_kcal(town, item: String) -> int:
	return TownCampCook.roast_kcal(town, item) if TownCampCook.cooks_into(item) != "" else TownFood.kcal_of(town, item)


# Kcal in the pantry: all food (raw food as its roast), or (ready) only food to eat now.
static func pantry_kcal(town, t: Dictionary, w: String, ready: bool = false) -> int:
	var n: int = 0
	var p: Dictionary = _pantry(t, w)

	for item in p:
		if not ready:
			n += int(p[item]) * meal_kcal(town, str(item))
		elif _eats_now(town, str(item)):
			n += int(p[item]) * TownFood.kcal_of(town, str(item))

	return n


# Takes kcal of ready food off the pantry, the item with the most kcal first; whole items. False, and nothing taken, when it holds less.
static func _eat(town, t: Dictionary, w: String, kcal: int) -> bool:
	if kcal <= 0 or pantry_kcal(town, t, w, true) < kcal:
		return false

	var p: Dictionary = _pantry(t, w)
	var foods: Array = p.keys().filter(func(i): return _eats_now(town, str(i)) and int(p[i]) > 0)
	foods.sort_custom(func(a, b): return TownFood.kcal_of(town, str(a)) > TownFood.kcal_of(town, str(b)))

	for item in foods:
		var k: int = TownFood.kcal_of(town, str(item))

		while kcal > 0 and int(p[item]) > 0:
			p[item] = int(p[item]) - 1
			kcal -= k

		if int(p[item]) <= 0:
			p.erase(item)

	town._dirty = true
	return true


# The daily meal charge: a staff day off his home pantry. True: he ate at home (no larder, no kitchen charge).
static func eat_day(town, t: Dictionary, rec: Dictionary) -> bool:
	var w: String = home_of(town, t, str(rec.get("id", "")))
	return w != "" and _eat(town, t, w, TownFood.day_kcal(town))


# A child's ration off the home pantry.
static func eat_child(town, t: Dictionary, id: String) -> bool:
	var w: String = home_of(town, t, id)
	return w != "" and _eat(town, t, w, TownFood.ration_kcal(town))


# The house Fireplace (home_food.fireplace_bps in the house plan): [stand spot fire_m from it toward the house box centre, the Fireplace];
# [] none.
static func fire_spot(town, t: Dictionary, w: String) -> Array:
	var bps: Array = (_c(town).get("fireplace_bps", [23]) as Array).map(func(n): return int(n))
	var box: Array = town.cfg.get("houses", {}).get("box", [-2.0, -6.0, 6.0, 2.0])
	var mid: Vector2 = Vector2((float(box[0]) + float(box[2])) * 0.5, (float(box[1]) + float(box[3])) * 0.5)

	for pc in town._plan_pieces(town.family.plan_path(t, w)):
		if bps.has(int(pc.get("bp", -1))):
			var at: Vector2 = Vector2(float(pc["dx"]), float(pc["dz"]))
			var to: Vector2 = at + (mid - at).normalized() * float(_c(town).get("fire_m", 1.2))
			var stand: Vector3 = town._spot_in(t, w, [to.x, to.y])
			return [stand, town._spot_in(t, w, [at.x, at.y])] if stand != Vector3.INF else []

	return []


static func _fuel(town, t: Dictionary) -> String:
	for f in _c(town).get("fuel", ["firewood", "firewood_soft"]):
		if town._yard_count(t, str(f)) > 0:
			return str(f)

	return ""


# The off-shift plan step: a market trip, a roast at the Fireplace, or a meal at home. {} for none (the plain plan goes on).
static func plan(town, t: Dictionary, rec: Dictionary, npc: Dictionary, meal: String) -> Dictionary:
	var w: String = home_of(town, t, str(rec.get("id", "")))

	if w == "" or int(rec.get("storey", 0)) != 0:
		return {}

	var trip: Dictionary = _trip(town, t, rec, npc, w)

	if not trip.is_empty():
		TownEvening.leave_seat(town, t, str(rec["id"]))
		return trip

	var wood: Dictionary = TownHomeWood.plan(town, t, rec, npc, w)

	if not wood.is_empty():
		TownEvening.leave_seat(town, t, str(rec["id"]))
		return wood

	if meal == "":
		return {}

	var fs: Array = fire_spot(town, t, w)
	var home_fuel: bool = TownHomeWood.on(town) and TownHomeWood.wood(t, w) > 0
	var cooks: bool = t["homes"][w].has("roast") or (_raw(town, t, w) != "" and (home_fuel or (_fuel(town, t) != "" and _can_pay(town, rec, TownTrades.town_price(town, _fuel(town, t))))))

	if fs.is_empty() or (not cooks and pantry_kcal(town, t, w, true) <= 0):
		return {}   # no Fireplace, or nothing to cook or eat at home: the inn or the fire as before

	var at: Vector3 = fs[0]
	TownEvening.leave_seat(town, t, str(rec["id"]))

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 0.6:
		return {"goal": town._via_road(rec, npc, at), "mps": 1.3}

	if _roast(town, t, rec, w):
		return {"work": true, "face": fs[1]}

	return {"face": fs[1], "sit": true}   # the meal at home: seated, so the food need fills (npc_needs.gd)


# The pantry's first raw food that cooks with at least one batch (cooking.json cooks_need), or "".
static func _raw(_town, t: Dictionary, w: String) -> String:
	var p: Dictionary = _pantry(t, w)

	for item in p:
		if TownCampCook.cooks_into(str(item)) != "" and int(p[item]) >= TownCampCook.cooks_need(str(item)):
			return str(item)

	return ""


# One step of a roast at the Fireplace: true while he cooks. A batch starts with one firewood from the yard.
static func _roast(town, t: Dictionary, rec: Dictionary, w: String) -> bool:
	var hh: Dictionary = t["homes"][w]
	var b: Dictionary = hh.get("roast", {})
	var now: float = town._now()

	if b.is_empty():
		var item: String = _raw(town, t, w)

		if item == "":
			return false

		var own: bool = TownHomeWood.take(town, t, w, 1) > 0   # winter savings W2: his woodpile first
		var fuel: String = _fuel(town, t) if not own else ""
		var price: int = TownTrades.town_price(town, fuel) if fuel != "" else 0   # he buys the firewood from the town at R (gap: it was free)

		var can_pay: bool = fuel != "" and _can_pay(town, rec, price)

		if not own and (not can_pay or town._yard_take(t, fuel, 1) <= 0):
			if int(hh.get("no_fuel_day", -1)) != town._day(now):
				hh["no_fuel_day"] = town._day(now)
				town._log(t, "%s has no firewood to cook at home%s" % [str(rec.get("name", "")), " (no coin for it)" if fuel != "" and not can_pay else ""])
			return false

		if not own:
			_pay_town(town, t, rec, price, fuel)

		var p: Dictionary = _pantry(t, w)
		var need: int = TownCampCook.cooks_need(item)
		@warning_ignore("integer_division")
		var n: int = mini(int(p[item]) / need, int(_c(town).get("roast_most", 6)))   # batches of cooks_need raw items
		p[item] = int(p[item]) - n * need

		if int(p[item]) <= 0:
			p.erase(item)

		b = {"item": item, "n": n, "until": now + float(_c(town).get("roast_s", 240.0)) * float(n)}
		hh["roast"] = b
		town._dirty = true
		return true

	if now < float(b["until"]):
		return true

	var cooked: String = TownCampCook.cooks_into(str(b["item"]))
	var pp: Dictionary = _pantry(t, w)
	pp[cooked] = int(pp.get(cooked, 0)) + int(b["n"]) * TownCampCook.cooks_give(str(b["item"]))
	hh.erase("roast")
	town._dirty = true
	town._log(t, "%s roasted %d %s at home" % [str(rec.get("name", "")), int(b["n"]) * TownCampCook.cooks_need(str(b["item"])), str(b["item"])])
	return false


# The market trip: start it (his day off, market hours, the pantry low, one trip a household a day), walk, buy, carry home.
static func _trip(town, t: Dictionary, rec: Dictionary, npc: Dictionary, w: String) -> Dictionary:
	var now: float = town._now()
	var day: int = town._day(now)
	var hh: Dictionary = t["homes"][w]
	var b: Dictionary = rec.get("home_buy", {})

	if b.is_empty():
		if not town.staff.has(str(rec.get("id", ""))) or town._work_day(now, t, rec) or not TownMarketFood.open_at(town, now) \
				or int(hh.get("buy_day", -1)) == day or now < float(rec.get("market_look_s", -1.0)) \
				or pantry_kcal(town, t, w) >= int(float(_c(town).get("low_days", 1.5)) * float(day_need(town, t, w))) \
				or _money(town, t, rec) < int(_c(town).get("buy_min", 5)):
			return {}   # a work day, closed, the household shopped today, looked a moment ago, enough food at home, or no coin

		rec["market_look_s"] = now + float(TownMarketFood._c(town).get("look_h", 0.25)) * 3600.0
		var row: Array = _stall(town, t, rec)

		if row.is_empty():
			return {}

		hh["buy_day"] = day
		b = {"state": "go", "stall": int(row[1]), "w": str(row[0]), "got": {}, "day": day, "home": w}
		rec["home_buy"] = b
		town._dirty = true

	if int(b.get("day", -1)) != day:
		_drop(town, t, rec, b)   # a new day: what he carries goes into the pantry (shortcut: no walk), the trip ends
		return {}

	var reach: float = float(town.cfg.get("tools", {}).get("store_reach_m", 3.0)) - 0.5

	if str(b["state"]) == "go":
		var sp: Array = t.get(str(b["w"]), {}).get("spot", [])

		if sp.size() < 2 or not TownMarketFood.open_at(town, now):
			b["state"] = "back"
			town._dirty = true
			return {}

		var at: Vector3 = town._v3(Vector2(float(sp[0]), float(sp[1])))

		if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > reach:
			return {"goal": town._via_road(rec, npc, at), "mps": 1.6}

		_buy(town, t, rec, b)
		return {"work": true, "face": at}

	var fs: Array = fire_spot(town, t, w)
	var home: Vector3 = fs[0] if not fs.is_empty() else Vector3.INF

	if home != Vector3.INF and Vector2(home.x - npc["pos"].x, home.z - npc["pos"].z).length() > reach:
		return {"goal": town._via_road(rec, npc, home), "mps": 1.6}

	_drop(town, t, rec, b)
	return {}


# Coin he can spend: his purse, and his town account up to what the funds above the buy reserve can pay in coin (as a cash-out).
static func _money(town, t: Dictionary, rec: Dictionary) -> int:
	return maxi(int(rec.get("purse", 0)), 0) + mini(maxi(int(rec.get("account_copper", 0)), 0), maxi(int(t.get("funds_copper", 0)) - town._buy_reserve(t), 0))


# The first stocked stall that holds food and that he does not hold: [works key, world id], [] none.
static func _stall(town, t: Dictionary, rec: Dictionary) -> Array:
	TownMarketFood.sweep(town, t)

	for holder in TownMarketFood._holders(town, t):
		var m: Dictionary = holder.get("market", {})

		if not m.has("stocked") or is_same(holder, rec) or (holder.get("workers", []) as Array).has(str(rec.get("id", ""))):
			continue

		for item in m["stocked"]:
			if meal_kcal(town, str(item)) > 0 and town.items.crew_store_count(int(m["stall"]), str(item)) > 0:
				return [str(m["w"]), int(m["stall"])]

	return []


# What need kcal buys at stall id, the most kcal a copper first, while avail copper pays and most_kg carries: {item: n}. Nothing is taken.
static func _pick(town, id: int, need: int, avail: int, most_kg: float) -> Dictionary:
	var data: Dictionary = TownMarketFood._stall_data(town, id)
	var kg: float = 0.0
	var paid: int = 0
	var got: Dictionary = {}
	var foods: Array = []
	var per: Dictionary = {}

	for item in data.get("prices", {}):
		if meal_kcal(town, str(item)) > 0 and town.items.crew_store_count(id, str(item)) > 0:
			foods.append(str(item))
			per[str(item)] = float(meal_kcal(town, str(item)) * TradePrices.shelf_lot(town.items.table.entry(str(item)))) / maxf(float(data["prices"][item]), 1.0)

	foods.sort_custom(func(x, y): return float(per[x]) > float(per[y]))

	for item in foods:
		if need <= 0:
			break

		var k: int = meal_kcal(town, item)
		var each_kg: float = maxf(float(town.items.crew_item_kg(item)), 0.001)
		var n: int = mini(mini(ceili(float(need) / float(k)), town.items.crew_store_count(id, item)), floori((most_kg - kg) / each_kg))
		var lot: int = TradePrices.shelf_lot(town.items.table.entry(item))
		var price: int = int(data["prices"][item])

		while n > 0 and TradePrices.total_to_pay(price, lot, n) > avail - paid:
			n -= 1

		if n <= 0:
			continue

		paid += TradePrices.total_to_pay(price, lot, n)
		need -= n * k
		kg += float(n) * each_kg
		got[item] = n

	return got


# Takes got off stall id: what it took {item: n} and its price at M.
static func _take(town, id: int, got: Dictionary) -> Array:
	var data: Dictionary = TownMarketFood._stall_data(town, id)
	var took: Dictionary = {}
	var paid: int = 0

	for item in got:
		var n: int = town.items.crew_store_take(id, str(item), int(got[item]))

		if n > 0:
			took[item] = n
			paid += TradePrices.total_to_pay(int(data["prices"][item]), TradePrices.shelf_lot(town.items.table.entry(str(item))), n)

	if not took.is_empty() and "_dirty" in town.items:
		town.items._dirty = true

	return [took, paid]


# Pays copper from his purse, then his town account (credit back to the town; the funds pay the coin). over: his purse may go below zero
# (a producer's overdraft, Dave 22 Dec 2026), never the account.
static func _pay(town, t: Dictionary, rec: Dictionary, copper: int, over: bool = false) -> void:
	var from_purse: int = copper if over else mini(maxi(int(rec.get("purse", 0)), 0), copper)
	var from_account: int = copper - from_purse
	rec["purse"] = int(rec.get("purse", 0)) - from_purse

	if from_account > 0:
		rec["account_copper"] = int(rec.get("account_copper", 0)) - from_account
		rec["account_out"] = int(rec.get("account_out", 0)) + from_account
		t["funds_copper"] = int(t.get("funds_copper", 0)) - from_account
		town._book(t, "buy", "home food", 1, str(rec.get("name", "")), -from_account)


# True when rec can pay copper to the town: his purse and his town account credit (each above 0) cover it, or he is a tradesperson
# (an unlimited overdraft for town stock: TownTrades, Dave 22 Dec 2026).
static func _can_pay(town, rec: Dictionary, copper: int) -> bool:
	return TownTrades.is_trade(town, rec) or maxi(int(rec.get("purse", 0)), 0) + maxi(int(rec.get("account_copper", 0)), 0) >= copper


# rec pays the town copper for one of item from its stock: his purse first (the coin into the funds), then his town account (a credit the
# town owes him: the funds do not move, account_out as a meal on account), then a tradesperson's overdraft on his purse (into the funds,
# as TownTrades.town_buy). Tom's book: the coin into the funds only.
static func _pay_town(town, t: Dictionary, rec: Dictionary, copper: int, item: String) -> void:
	var from_purse: int = mini(maxi(int(rec.get("purse", 0)), 0), copper)
	var from_account: int = mini(maxi(int(rec.get("account_copper", 0)), 0), copper - from_purse)
	var coin: int = copper - from_account   # the purse part, an overdraft included
	rec["purse"] = int(rec.get("purse", 0)) - coin
	if from_account > 0:   # no account key on a producer who has none (npc_needs reads his purse then)
		rec["account_copper"] = int(rec.get("account_copper", 0)) - from_account
		rec["account_out"] = int(rec.get("account_out", 0)) + from_account

	t["funds_copper"] = int(t.get("funds_copper", 0)) + coin

	if coin > 0:
		town._book(t, "sale", item, 1, str(rec.get("name", "")), coin)


static func _said(got: Dictionary) -> String:
	var out: Array = []

	for item in got:
		out.append("%d %s" % [int(got[item]), str(item)])

	return ", ".join(out) if not out.is_empty() else "nothing"


# At the stall: stock_days of the household's rations, the most kcal a copper first, while his coin pays and his hands carry.
static func _buy(town, t: Dictionary, rec: Dictionary, b: Dictionary) -> void:
	var id: int = int(b["stall"])
	var w: String = str(b["home"])
	var need: int = int(float(_c(town).get("stock_days", 3.0)) * float(day_need(town, t, w))) - pantry_kcal(town, t, w)
	var r: Array = _take(town, id, _pick(town, id, need, _money(town, t, rec), float(TownMarketFood._c(town).get("carry_kg", 40.0))))

	for item in r[0]:
		b["got"][item] = int(b["got"].get(item, 0)) + int(r[0][item])

	if int(r[1]) > 0:
		_pay(town, t, rec, int(r[1]))
		var data: Dictionary = TownMarketFood._stall_data(town, id)
		data["till"] = int(data.get("till", 0)) + int(r[1])

	b["state"] = "back"
	town._dirty = true
	town._log(t, "%s bought %s at the market for home with %d copper" % [str(rec.get("name", "")), _said(r[0]), int(r[1])])


# --- Barter (food plan 3.6, slice F5b): a producer at his stall whose home pantry is low buys his household's lack from another producer's
# stall at M; when that producer's pantry is low too, he takes his lack from this stall. The two buys settle as one coin sum: the one who
# owes more pays the difference into the other's till (as a player's trade window). Once a producer a day, with the first stall that sells
# him food (a stall stocked today). Producers buy on their purse's overdraft (Dave 22 Dec 2026: tradespeople, no limit).
# shortcut: the goods go straight into the home pantries (each carries them home at his stall's close).

# A stall holder's staff record: an own-account producer (rec.market) or a farm order's first worker.
static func _holder_rec(town, holder: Dictionary) -> Dictionary:
	if holder.has("role"):
		return holder

	var ws: Array = holder.get("workers", [])
	return town.staff.get(str(ws[0]), {}) if not ws.is_empty() else {}


# kcal his home pantry lacks of stock_days, 0 when it is not under low_days (or he has no built house).
static func _lack(town, t: Dictionary, rec: Dictionary) -> int:
	var w: String = home_of(town, t, str(rec.get("id", "")))

	if w == "":
		return 0

	var need: int = day_need(town, t, w)
	var have: int = pantry_kcal(town, t, w)
	return int(float(_c(town).get("stock_days", 3.0)) * float(need)) - have if have < int(float(_c(town).get("low_days", 1.5)) * float(need)) else 0


# Producer rec at his stocked stall `mine`: at most one barter a day. With no seller yet he looks again after market.look_h.
static func barter(town, t: Dictionary, rec: Dictionary, mine: int) -> void:
	var now: float = town._now()
	var day: int = town._day(now)

	if _c(town).is_empty() or int(rec.get("barter_day", -1)) == day or now < float(rec.get("barter_look_s", -1.0)):
		return

	rec["barter_look_s"] = now + float(TownMarketFood._c(town).get("look_h", 0.25)) * 3600.0
	var lack_a: int = _lack(town, t, rec)

	if lack_a <= 0:
		return

	var most_kg: float = float(TownMarketFood._c(town).get("carry_kg", 40.0))
	var big: int = 1 << 30   # the overdraft: no coin limit
	var home_a: String = home_of(town, t, str(rec.get("id", "")))

	for holder in TownMarketFood._holders(town, t):
		var m: Dictionary = holder.get("market", {})
		var other: Dictionary = _holder_rec(town, holder)

		if not m.has("stocked") or int(m.get("day", -1)) != day or int(m.get("stall", 0)) == mine or other.is_empty() or is_same(other, rec):
			continue   # not stocked, an old day's stall, his own, or no producer

		var want_a: Dictionary = _pick(town, int(m["stall"]), lack_a, big, most_kg)

		if want_a.is_empty():
			continue

		var lack_b: int = _lack(town, t, other) if home_of(town, t, str(other.get("id", ""))) != home_a else 0   # one house: one lack
		var a: Array = _take(town, int(m["stall"]), want_a)
		var b: Array = _take(town, mine, _pick(town, mine, lack_b, big, most_kg)) if lack_b > 0 else [{}, 0]
		_into(town, t, rec, a[0])
		_into(town, t, other, b[0])
		var net: int = int(a[1]) - int(b[1])   # > 0: he owes the other producer the difference

		if net > 0:
			_pay(town, t, rec, net, true)
			var dt: Dictionary = TownMarketFood._stall_data(town, int(m["stall"]))
			dt["till"] = int(dt.get("till", 0)) + net
		elif net < 0:
			_pay(town, t, other, -net, true)
			var dm: Dictionary = TownMarketFood._stall_data(town, mine)
			dm["till"] = int(dm.get("till", 0)) - net

		rec["barter_day"] = day
		_ledger(rec, day, a[0], b[0], -net)
		_ledger(other, day, b[0], a[0], net)
		town._dirty = true
		town._log(t, "%s and %s traded at the market: %s for %s, %d copper to %s" % [str(rec.get("name", "")), str(other.get("name", "")), _said(a[0]), _said(b[0]),
			absi(net), str(other.get("name", "")) if net > 0 else str(rec.get("name", ""))])
		return


# The trades ledger row's extra (TownTrades.ledger_day): the day's barter, what he got, gave and the coin (+ in, - out).
static func _ledger(rec: Dictionary, day: int, got: Dictionary, gave: Dictionary, coin: int) -> void:
	if not rec.has("ledger_extra"):
		rec["ledger_extra"] = {}

	rec["ledger_extra"]["barter"] = [day, _said(got), _said(gave), coin]


static func _into(town, t: Dictionary, rec: Dictionary, got: Dictionary) -> void:
	var w: String = home_of(town, t, str(rec.get("id", "")))

	if w == "":
		return

	var p: Dictionary = _pantry(t, w)

	for item in got:
		p[item] = int(p.get(item, 0)) + int(got[item])


# At home: what he bought into the pantry; the trip ends.
static func _drop(town, t: Dictionary, rec: Dictionary, b: Dictionary) -> void:
	var w: String = str(b.get("home", ""))

	if t.get("homes", {}).has(w):
		var p: Dictionary = _pantry(t, w)

		for item in b.get("got", {}):
			p[item] = int(p.get(item, 0)) + int(b["got"][item])

	rec.erase("home_buy")
	town._dirty = true
