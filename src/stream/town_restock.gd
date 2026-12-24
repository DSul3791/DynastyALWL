extends RefCounted
# NPC same rules, item 9 (Dave 23 Dec 2026: NPCs follow the same rules and physics as players; coordinator 24 Dec 2026: town shops and inn
# rows stock from real goods). No town shelf row refills from nothing. A town shopkeeper (a vendor who moved into the town, or the innkeeper)
# fills his own shelf in person, once a game day at the start of his shift:
# - Yard goods: rows whose goods the yard holds above trades.shelf_keep. He walks to the yard's goods end, takes what fits his carry limit
#   and the shelf's room, walks back to his counter and puts it on the shelf.
# - Outside buy: rows the town cannot fill (no yard stock, no maker in town, the shelf below half its most). He walks to the stall of the
#   cheapest outside seller in reach (a vendor not in the town; never the warehouse), buys with his shop's purse at the seller's shelf price
#   (the coin goes into the seller's purse), walks back and puts it on the shelf.
# Static functions; `town` is the ServerTown node, `t` its town record, `rec` the shopkeeper's staff record (his shop id is rec.id).
# rec.restock: {"state": "yard"|"crate"|"buy"|"back", "rows": {item: count}, "got": {item: count}, "seller": id, "from": s, "skip": day}.
# rec.shelf_hold: {item: count} he carries that did not fit the shelf (it filled meanwhile); it goes on with his next load.
# - Warehouse goods: when the yard's piles have none to spare, rows the warehouse crates hold above trades.shelf_keep (the town's whole
#   stock counts): he walks to each good's crate in the warehouse and takes it there (as a player opens a chest at reach).
# Shortcuts: the load is not drawn; players' sales stalls are not visited (their stall has no walk spot here yet).

const CarryRules := preload("res://src/shared/carry_rules.gd")
const TownTrades := preload("res://src/stream/town_trades.gd")
const GAME_S_A_REAL_S := 24.0   # the game clock: 24 game seconds a real second


# Where the moved vendor `rec` serves: the "at" spot of the built works of his trade (the gatherer's shop, the baker's shop). INF when none.
static func shop_counter(town, t: Dictionary, rec: Dictionary) -> Vector3:
	for w in town.cfg.get("works", {}):
		if str(town.cfg["works"][w].get("trade", "")) == str(rec.get("role", "")) and str(t.get(w, {}).get("state", "")) == "built" and t[w].has("at"):
			return town._v3(Vector2(float(t[w]["at"][0]), float(t[w]["at"][1])))

	return Vector3.INF


# The shopkeeper's restock plan this tick: a walk goal, work at a spot, or {} (nothing to do now).
# counter: his shop counter; INF for a moved vendor: shop_counter, looked up only when there is work.
static func plan(town, t: Dictionary, rec: Dictionary, npc: Dictionary, counter: Vector3 = Vector3.INF) -> Dictionary:
	var trade = town.trade
	var id: String = str(rec["id"])

	if trade == null or not trade.has_method("pay_out") or not trade.has_shop(id):
		return {}

	var today: int = town._day(town._now())
	var rs: Dictionary = rec.get("restock", {})

	if rs.is_empty():
		var mark: int = today * 2 + int(town.on_shift(town._now(), t))

		if int(rec.get("restock_day", -1)) == mark:
			return {}   # one look while the stalls are closed and one while they are open, a day (the callers run this only in his shift)

		rec["restock_day"] = mark
		rs = _pick(town, t, rec, npc)
		var hold: Dictionary = rec.get("shelf_hold", {})

		if not hold.is_empty():
			rec.erase("shelf_hold")
			rs = rs if not rs.is_empty() else {"state": "back", "rows": {}}
			rs["got"] = hold.duplicate()   # what he still carries goes with this load

		if rs.is_empty():
			return {}

		rec["restock"] = rs
		town._dirty = true

	if counter == Vector3.INF:
		counter = shop_counter(town, t, rec)

	if counter == Vector3.INF:
		return {}

	if int(rs.get("skip", -1)) == today:
		return {}

	match str(rs["state"]):
		"yard":
			return _at_yard(town, t, rec, npc, rs)
		"crate":
			return _at_crate(town, t, rec, npc, rs)
		"buy":
			return _at_seller(town, t, rec, npc, rs)

	return _at_shop(town, t, rec, npc, rs, counter)


# The day's work: yard rows first, else the rows to buy from one outside seller. {} when the shelf needs nothing it can get.
static func _pick(town, t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var trade = town.trade
	var id: String = str(rec["id"])
	var keep: int = int(town.cfg.get("trades", {}).get("shelf_keep", 20))
	var yard_rows: Dictionary = {}
	var crate_rows: Dictionary = {}
	var buy_rows: Array = []
	var hold: Dictionary = rec.get("shelf_hold", {})

	for item in trade._shops[id].get("stock", []):
		var room: int = trade.shelf_room(id, str(item)) - int(hold.get(str(item), 0))   # what he still carries goes on first

		if room <= 0:
			continue

		var held: int = town._pile_count(t, str(item)) if t.get("yard", {}).has("half_l") else 0
		var spare: int = town._yard_count(t, str(item)) - keep   # the town keeps shelf_keep over the piles and the crates together

		if spare > 0 and held > 0 and t.get("yard", {}).has("half_l"):
			yard_rows[str(item)] = mini(mini(held, spare), room)
		elif spare > 0 and town._crate_count(t, str(item)) > 0:
			crate_rows[str(item)] = mini(mini(town._crate_count(t, str(item)), spare), room)
		elif town._yard_count(t, str(item)) <= 0 and not _town_makes(town, t, rec, str(item)) and trade.stock_of(id, str(item)) * 2 < trade.shelf_most(id, str(item)):
			buy_rows.append(str(item))

	if not yard_rows.is_empty():
		return {"state": "yard", "rows": yard_rows, "got": {}}

	if not crate_rows.is_empty():
		return {"state": "crate", "rows": crate_rows, "got": {}}

	if not town.on_shift(town._now(), t):
		return {}   # the sellers' stalls open in the work hours of a work day (Dave 22 Dec 2026: "on days off the stalls are closed"): the night innkeeper buys nothing

	var walk_m: float = float(town.cfg.get("tools", {}).get("store_walk_s", 14400.0)) / GAME_S_A_REAL_S * 1.6 * 0.5
	var reach: float = minf(float(town.cfg.get("startup", {}).get("sell_reach_m", 1500.0)), walk_m)   # no seller farther than the walk's give-up time covers, on a road way up to twice the straight line (roads.detour_x 2)
	var sellers: Array = town.cfg.get("sell_to", [])
	var purse: int = int(trade.purse_of(id))

	for item in buy_rows:
		for offer in trade.town_item_offers(item):
			var seller: String = str(offer[0])

			if not sellers.has(seller) or town.staff.has(seller):
				continue   # the outside sellers only (Tom's sell_to: the beach and caravan vendors), never one who moved into a town

			if int(offer[3]) > trade.shelf_room(id, item) - int(hold.get(item, 0)) or int(offer[2]) > purse:
				continue   # a lot bigger than the shelf's room, or more than the purse holds: no trip for nothing

			var at: Vector3 = town._stall_of(seller)

			if at == Vector3.INF or Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > reach:
				continue

			var rows: Dictionary = {}

			for other in buy_rows:   # everything this seller has that the shelf needs, in one trip
				if trade.stock_of(seller, str(other)) > 0:
					rows[str(other)] = trade.shelf_room(id, str(other)) - int(hold.get(str(other), 0))

			return {"state": "buy", "seller": seller, "rows": rows, "got": {}}

	return {}


# Whether the town makes `item` for this shelf: an inn row the innkeeper cooks while its trade is in the town (feed_inn_rows), or a bake
# recipe's good while the baker is in the town. Those wait for the maker (make before buy, Dave 20 Dec 2026).
static func _town_makes(town, t: Dictionary, rec: Dictionary, item: String) -> bool:
	var row: Dictionary = town.cfg.get("inn_staff", {}).get("rows", {}).get(item, {})

	if str(rec.get("role", "")) == "innkeeper" and not row.is_empty() and town._role_count(t, str(row.get("trade", ""))) > 0:
		return true

	if town._role_count(t, "baker") <= 0:
		return false

	for rid in town.cfg.get("trades", {}).get("bake", []):
		var r: Dictionary = TownTrades.recipe(str(rid))

		if not r.is_empty() and str(r["gives"][0]) == item:
			return true

	return false


# A walk toward `at`, with the errands' give-up after tools.store_walk_s (the time starts again each day). {} after a give-up: he tries
# again tomorrow, the load kept.
static func _walk(town, t: Dictionary, rec: Dictionary, npc: Dictionary, rs: Dictionary, at: Vector3, why: String) -> Dictionary:
	var since: float = float(rs.get("from", town._now()))

	if town._day(since) != town._day(town._now()):
		since = town._now()

	rs["from"] = since

	if town._now() - since > float(town.cfg.get("tools", {}).get("store_walk_s", 14400.0)):
		town._log(t, "%s could not reach %s to stock the shelf; tries again tomorrow" % [str(rec.get("name", rec["id"])), why])
		rs.erase("from")
		rs["skip"] = town._day(town._now())

		if (rs.get("got", {}) as Dictionary).is_empty():
			rec.erase("restock")   # nothing carried: tomorrow he picks afresh (shortcut: the same cheapest seller again; reach keeps a far one out)
		elif str(rs.get("state", "")) != "back":
			rs["state"] = "back"   # goods in hand from an earlier crate or stall: tomorrow he takes them to his shop (review: no daily retry of a far crate)

		town._dirty = true
		return {}

	return {"goal": town._via_road(rec, npc, at), "mps": 1.6}


static func _near(npc: Dictionary, at: Vector3, m: float) -> bool:
	return Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() <= m


# Kilograms of the load (item id -> count).
static func _load_kg(got: Dictionary, cc: Dictionary) -> float:
	var kg: float = 0.0

	for item in got:
		kg += float(got[item]) * CarryRules.weight_of(str(item), cc)

	return kg


# How many of `item` still fit his carry limit on top of the load (a player's limit: CarryRules, his body weight).
static func _fits(town, rec: Dictionary, got: Dictionary, item: String, count: int) -> int:
	var cc: Dictionary = town.hunt._carry_cfg()
	return CarryRules.fit_count(item, count, _load_kg(got, cc), town.hunt._body_kg(rec), cc)


static func _at_yard(town, t: Dictionary, rec: Dictionary, npc: Dictionary, rs: Dictionary) -> Dictionary:
	var y: Dictionary = t.get("yard", {})

	if not y.has("half_l"):
		rec.erase("restock")
		return {}

	var at: Vector3 = town._goods_spot(y, 0)

	if not _near(npc, at, float(town.cfg.get("tools", {}).get("store_reach_m", 3.0)) - 0.5):
		return _walk(town, t, rec, npc, rs, at, "the yard")

	rs.erase("from")
	var got: Dictionary = rs["got"]

	var keep: int = int(town.cfg.get("trades", {}).get("shelf_keep", 20))

	for item in rs["rows"]:
		var n: int = _fits(town, rec, got, str(item), mini(mini(int(rs["rows"][item]), town._pile_count(t, str(item))), town._yard_count(t, str(item)) - keep))   # the yard may have been used meanwhile: shelf_keep stays
		var took: int = town._pile_take(t, str(item), n) if n > 0 else 0

		if took > 0:
			got[str(item)] = int(got.get(str(item), 0)) + took

	rs["state"] = "back"
	town._dirty = true
	return {"work": true, "face": at}


# Walks to each row's crate in the warehouse in turn and takes it there (rows done go to rs.done). A crate gone: that row is dropped.
static func _at_crate(town, t: Dictionary, rec: Dictionary, npc: Dictionary, rs: Dictionary) -> Dictionary:
	var done: Array = rs.get("done", [])
	var keep: int = int(town.cfg.get("trades", {}).get("shelf_keep", 20))
	var reach: float = float(town.cfg.get("tools", {}).get("store_reach_m", 3.0)) - 0.5

	for item in rs["rows"]:
		if done.has(str(item)):
			continue

		var crate: int = town._crate_of(t, str(item), false) if t.has("crates") else -1
		var at: Vector3 = town.items.crew_item_pos(crate) if crate >= 0 else Vector3.INF

		if at == Vector3.INF:
			done.append(str(item))
			continue

		if not _near(npc, at, reach):
			rs["done"] = done
			return _walk(town, t, rec, npc, rs, at, "the warehouse")

		rs.erase("from")
		var got: Dictionary = rs["got"]
		var n: int = _fits(town, rec, got, str(item), mini(mini(int(rs["rows"][item]), town._crate_count(t, str(item))), town._yard_count(t, str(item)) - keep))
		var took: int = town._crate_take(t, str(item), n) if n > 0 else 0

		if took > 0:
			got[str(item)] = int(got.get(str(item), 0)) + took

		done.append(str(item))
		rs["done"] = done
		town._dirty = true
		return {"work": true, "face": at}   # one crate a tick, as a player at a chest

	rs.erase("done")
	rs["state"] = "back"
	town._dirty = true
	return {}


static func _at_seller(town, t: Dictionary, rec: Dictionary, npc: Dictionary, rs: Dictionary) -> Dictionary:
	var trade = town.trade
	var seller: String = str(rs.get("seller", ""))
	var at: Vector3 = town._stall_of(seller)

	if at == Vector3.INF:
		rs["state"] = "back"   # the seller left: he goes back with what he has (nothing)
		return {}

	if not _near(npc, at, float(town.cfg.get("startup", {}).get("sell_near_m", 3.0)) + 2.0):
		return _walk(town, t, rec, npc, rs, at, seller.capitalize() + "'s stall")

	rs.erase("from")
	var id: String = str(rec["id"])
	var got: Dictionary = rs["got"]
	var spent: int = 0

	for item in rs["rows"]:
		for offer in trade.town_item_offers(str(item)):
			if str(offer[0]) != seller:
				continue

			var cost: int = int(offer[2])
			var lot: int = maxi(int(offer[3]), 1)
			var lots: int = floori(float(mini(int(rs["rows"][item]), _fits(town, rec, got, str(item), int(rs["rows"][item])))) / float(lot))

			while lots > 0 and trade.pay_out(id, cost):
				if not trade.town_buy(seller, str(item), cost, lot):
					trade.pay_in(id, cost)   # his shelf ran short: the coin back
					break

				got[str(item)] = int(got.get(str(item), 0)) + lot
				spent += cost
				lots -= 1

			break

	if spent > 0:
		town._log(t, "%s bought %s from %s for %d copper for the shelf" % [str(rec.get("name", id)), str(got), seller.capitalize(), spent])

	rs["state"] = "back"
	town._dirty = true
	return {"work": true, "face": at}


static func _at_shop(town, t: Dictionary, rec: Dictionary, npc: Dictionary, rs: Dictionary, counter: Vector3) -> Dictionary:
	if not _near(npc, counter, 1.5):
		return _walk(town, t, rec, npc, rs, counter, "the shop")

	var got: Dictionary = rs.get("got", {})
	var left: Dictionary = {}
	var put_any: bool = false

	for item in got:
		var put: int = town.trade.shelf_add(str(rec["id"]), str(item), int(got[item]))
		put_any = put_any or put > 0

		if put < int(got[item]):
			left[str(item)] = int(got[item]) - put   # the shelf filled meanwhile (the innkeeper cooked): he keeps the rest until it has room

	town._dirty = true
	rec.erase("restock")

	if not left.is_empty():
		rec["shelf_hold"] = left   # he keeps it and brings it with his next load; the other rows are not held up (review)

	if put_any:
		rec.erase("restock_day")   # a carry-limited trip: he looks again (bounded by the shelf's room and the yard's spare)

	return {"work": true, "face": counter}
