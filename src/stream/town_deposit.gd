extends RefCounted

# The Store Master's deposit (design/TOWN_ROOT_CAUSES_PLAN.md R6; Dave 30 Dec 2026: "they can speak to the store master and say deposit or
# sell items to town and the store master will scoop up all the resources in the drop off area and pay for them, then add them to the town
# stores"; Dave 1 Jan 2027: "they should buy anything you drop in the drop off square. you put it in the square then go tell the storemaster
# with one option he buys everything in the square and gives the money to you"). A player drops goods in the drop-off square, then picks
# "Sell my goods in the drop-off" (town_talk.json keeper). He buys everything that player dropped there (never another player's goods):
# up to the town's want (StoreMaster.wants less what already waits on the square) at deposit.price_share (0.6) of the good's value, the rest
# at deposit.surplus_share (0.3). He flags each pile first and pays second (no good is paid twice), from his till (the funds over the
# reserve days); what the till cannot pay for stays the player's. A good with no value (it sells free on a shelf) is left. Both prices are
# under a shelf's price (TradePrices.lot_to_pay: at least the value), so nothing bought from a town shelf sells back at a profit. Closed on
# his day off. A worn tool or stale food pays by what is left of it, as in a shop (ServerItems._ground_worth); a worn or crafted tool is
# carried whole to the store square and keeps its wear (it lies there as a town item, not on a counted pile). After a deal the town's workers carry the bought goods from the square to the store (slice 5b: carry_order, carry_step).
# Static functions; `town` is ServerTown. ServerDialogue's effect {"deposit": true} calls deal().

const StoreMaster := preload("res://src/stream/town_store_master.gd")
const Zones := preload("res://src/stream/town_zones.gd")


static func _dc(town) -> Dictionary:
	return town.cfg.get("deposit", {})


# What lies on the square: {item id: count} of `key`'s drops (a player's key, or the town id for goods it took and has not hauled yet).
static func on_pad(town, t: Dictionary, key: String) -> Dictionary:
	var out: Dictionary = {}

	for row in _pad_rows(town, t, key):
		out[str(row[1])] = int(out.get(str(row[1]), 0)) + int(row[2])

	return out


static func _pad_rows(town, t: Dictionary, key: String) -> Array:
	var d: Dictionary = t.get("zones", {}).get("dropoff", {})

	if d.is_empty() or town.items == null or not town.items.has_method("crew_pad_goods"):
		return []

	var inside: Callable = func(x: float, z: float) -> bool: return Zones.in_dropoff(t, x, z)
	return town.items.crew_pad_goods(inside, Vector3(float(d["x"]), 0.0, float(d["z"])), float(d["half_m"]) * 1.5, key)


# One unit's deposit price in copper (fractional): the good's value over its sell lot, times price_share (wanted) or surplus_share.
static func each(town, item: String, wanted: bool = true) -> float:
	var row: Dictionary = town.items.table.entry(item)
	var share: float = float(_dc(town).get("price_share", 0.6)) if wanted else float(_dc(town).get("surplus_share", 0.3))
	return float(row.get("value", 0)) / float(maxi(int(row.get("sell_lot", 1)), 1)) * share


# The deal: what the Store Master `npc_id` says back to the player `peer`.
static func deal(town, npc_id: String, peer: int) -> String:
	if not bool(_dc(town).get("on", false)) or town.items == null or town.items.get("table") == null:
		return "Not now, friend."

	var t: Dictionary = town.town_of(str(town.staff.get(npc_id, {}).get("town", "")))

	if t.is_empty() or not t.get("zones", {}).has("dropoff"):
		return "We have no drop-off yet."

	var closed: String = town.trade_closed(npc_id) if town.has_method("trade_closed") else ""

	if closed != "":
		return closed

	var key: String = str(town.items.key_of(peer))
	var rows: Array = _pad_rows(town, t, key)

	if rows.is_empty():
		return "I see nothing of yours in the drop-off. Drop your goods in the chalk square by the road, then come back and say \"Sell my goods in the drop-off\"."

	var wants: Dictionary = StoreMaster.wants(town, npc_id)
	var waiting: Dictionary = on_pad(town, t, str(t["id"]))   # taken already, not yet carried in
	var till: float = float(StoreMaster.till(town, npc_id))
	var spent: float = 0.0
	var took: Dictionary = {}
	var short: bool = false   # the till could not pay for all of it
	var plan: Array = []   # [world id, item, n, copper]: worked out first, flagged only if the deal pays at least a copper

	for row in rows:
		var item: String = str(row[1])
		var room: int = maxi(int(wants.get(item, 0)) - int(waiting.get(item, 0)) - int(took.get(item, 0)), 0)
		var n_want: int = mini(int(row[2]), room)
		var n_all: int = 0
		var cost: float = 0.0
		var row_short: bool = false

		var worth: float = float(row[3]) if row.size() > 3 else 1.0   # a worn tool or stale food pays by what is left of it, as a shop (ServerItems._ground_worth)

		for part in [[n_want, each(town, item, true) * worth], [int(row[2]) - n_want, each(town, item, false) * worth]]:
			if row_short:
				break   # the till ran out on a wanted good: no wanted good is bought at the surplus price

			var price: float = float(part[1])
			var n: int = mini(int(part[0]), floori((till - spent - cost) / price + 0.0001)) if price > 0.0 else 0   # a good worth nothing is left
			row_short = price > 0.0 and n < int(part[0])
			short = short or row_short
			n_all += n
			cost += float(n) * price

		if n_all > 0:
			plan.append([int(row[0]), item, n_all, cost])
			took[item] = int(took.get(item, 0)) + n_all
			spent += cost

	took.clear()
	spent = 0.0

	if floori(_plan_copper(plan) + 0.0001) >= 1:
		for step in plan:
			var got: int = int(town.items.crew_flag(int(step[0]), int(step[2]), str(t["id"])))   # flag first...
			took[str(step[1])] = int(took.get(str(step[1]), 0)) + got
			spent += float(step[3]) * float(got) / float(maxi(int(step[2]), 1))

	var planned: Dictionary = {}   # world id -> how many of that pile the town takes

	for step in plan:
		planned[int(step[0])] = int(step[2])

	var left: bool = rows.any(func(r): return int(r[2]) > int(planned.get(int(r[0]), 0)))
	var pay: int = floori(spent + 0.0001)

	if took.is_empty():
		if not plan.is_empty():
			return "That is worth less than a copper to the town. Bring more."

		return "The town has no coin to spare today. Come back tomorrow." if short or till < 1.0 else "That is worth nothing to the town. It is still yours: take it back."

	if pay > 0:   # ...then pay
		t["funds_copper"] = int(t.get("funds_copper", 0)) - pay
		town.items.add_coins(peer, pay, "reward")

	var said: Array = []

	for item in took:
		said.append("%d %s" % [int(took[item]), item.replace("_", " ")])

	town._log(t, "%s took %s from the drop-off for %d copper" % [str(town.staff[npc_id].get("name", "the Store Master")), ", ".join(said), pay])
	town._dirty = true
	carry_order(town, t)
	var line: String = "Done. I bought %s: %d copper for you." % [", ".join(said), pay]

	if left:
		line += " The town cannot pay for the rest today; it is still yours in the square." if short else " The rest is worth nothing to the town; it is still yours."

	return line


static func _plan_copper(plan: Array) -> float:
	var out: float = 0.0

	for step in plan:
		out += float(step[3])

	return out


# Slice 5b (root-cause plan R6 step 8; coordinator 1 Jan 2027: the bought goods go from the square to the store piles, or the square fills
# and the goods are no use to the town). One carry order a town, opened after a deal: a haul order (kind "haul", so the loggers' loose-goods
# duty takes it before new felling, TownTitles.loose_job) that stands at the square. Each step carries deposit.carry_a_step units of one town
# pile off the square: logs onto the yard's log piles, other goods onto the yard's goods piles, where the town's stock counts them
# (ServerTown._yard_count, so StoreMaster.wants falls). Done when no town goods lie on the square. Thread pick: no new store hand trade yet;
# the loggers already own the loose goods.
static func carry_order(town, t: Dictionary) -> void:
	var d: Dictionary = t.get("zones", {}).get("dropoff", {})
	var id: String = "%s_dropoff_carry" % str(t["id"])   # not "_haul": the road-log haul code keys on that suffix
	var jobs: Array = t.get("jobs", [])

	if d.is_empty():
		return

	for job in jobs:
		if str(job.get("id", "")) == id and str(job.get("state", "")) != "done":
			return   # open already: it carries every town pile on the square

	jobs = jobs.filter(func(j): return str(j.get("id", "")) != id)
	var job: Dictionary = {"id": id, "kind": "haul", "dropoff": true, "name": "the drop-off goods to the store", "stops": [[snappedf(float(d["x"]), 0.1), snappedf(float(d["z"]), 0.1)]],
		"i": 0, "prio": int(town.cfg.get("roads", {}).get("haul_prio", 404)), "after": []}
	town._order_ready(job)
	jobs.append(job)
	t["jobs"] = jobs
	town._dirty = true


# One step of the carry order (ServerTown._haul_step hands a "dropoff" haul here). True when the square holds no town goods.
static func carry_step(town, t: Dictionary, job: Dictionary) -> bool:
	var tid: String = str(t["id"])
	var rows: Array = _pad_rows(town, t, tid)

	if rows.is_empty():
		return town._finish(t, job, "the drop-off goods are in the store")

	var row: Array = rows[0]
	var number: int = int(town.items.town_item_number(str(row[1])))

	if number <= 0:
		return town._finish(t, job, "")   # an item the table does not know: left where it lies (nothing is taken and lost)

	if row.size() > 4 and bool(row[4]) and town.items.has_method("crew_carry_item"):   # a worn or crafted tool keeps its wear: carried whole, never piled as new (ServerItems._keeps_self)
		var spot: Vector3 = town._goods_spot(t["yard"], (t["yard"].get("goods", []) as Array).size())

		if int(town.items.crew_carry_item(int(row[0]), tid, spot)) >= 0:
			job["carried"] = int(job.get("carried", 0)) + int(row[2])
			town._dirty = true

		return false
	var got: int = int(town.items.crew_pile_take(int(row[0]), tid, int(_dc(town).get("carry_a_step", 20)))[1])

	if got <= 0:
		return false

	job["carried"] = int(job.get("carried", 0)) + got   # the job changes each step: Tom's crew check sees progress (ServerTown step_s)

	if town.items.table.group_members(town.items.table.number_of("log")).has(number) or str(row[1]) == "log":
		town._yard_logs(t, number, got)
	else:
		town._yard_goods(t, str(number), got)

	town._dirty = true
	return false
