extends RefCounted

# The Store Master's deposit (design/TOWN_ROOT_CAUSES_PLAN.md R6; Dave 30 Dec 2026: "they can speak to the store master and say deposit or
# sell items to town and the store master will scoop up all the resources in the drop off area and pay for them, then add them to the town
# stores"). A player drops goods in the drop-off square (Drop all behind a cart or wagon), then asks him. He takes, of what that player
# dropped there, each good up to the town's want (StoreMaster.wants less what already waits on the square), flags it in place first and pays
# second (no good is paid twice), at deposit.price_share (0.6) of the good's value, from his till (the funds over the reserve days). Goods past
# the want stay the player's. The store hand carries the flagged goods to the store (slice 5b). Closed on his day off.
# Static functions; `town` is ServerTown. The talk choice that calls deal() is hooked in the Store Master's tree (after #3199).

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


# One unit's deposit price in copper (fractional): the good's value over its sell lot, times price_share.
static func each(town, item: String) -> float:
	var row: Dictionary = town.items.table.entry(item)
	return float(row.get("value", 0)) / float(maxi(int(row.get("sell_lot", 1)), 1)) * float(_dc(town).get("price_share", 0.6))


static func spent_of(plan: Array) -> float:
	var out: float = 0.0

	for step in plan:
		out += float(step[2]) * float(step[3])

	return out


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
		return "I see nothing of yours in the drop-off. Unload in the chalk square by the road, then talk to me."

	var wants: Dictionary = StoreMaster.wants(town, npc_id)
	var waiting: Dictionary = on_pad(town, t, str(t["id"]))   # taken already, not yet carried in
	var till: float = float(StoreMaster.till(town, npc_id))
	var spent: float = 0.0
	var took: Dictionary = {}
	var left: Dictionary = {}
	var plan: Array = []   # [world id, item, n, price]: worked out first, flagged only if the deal pays at least a copper

	for row in rows:
		var item: String = str(row[1])
		var price: float = each(town, item)
		var room: int = maxi(int(wants.get(item, 0)) - int(waiting.get(item, 0)) - int(took.get(item, 0)), 0)
		var n: int = mini(int(row[2]), mini(room, floori((till - spent) / price + 0.0001))) if price > 0.0 else 0   # a good worth nothing is not taken

		if n > 0:
			plan.append([int(row[0]), item, n, price])
			took[item] = int(took.get(item, 0)) + n
			spent += float(n) * price

	took.clear()
	spent = 0.0

	if floori(spent_of(plan) + 0.0001) >= 1:
		for step in plan:
			var got: int = int(town.items.crew_flag(int(step[0]), int(step[2]), str(t["id"])))   # flag first...
			took[str(step[1])] = int(took.get(str(step[1]), 0)) + got
			spent += float(got) * float(step[3])

	var planned: Dictionary = {}   # world id -> how many of that pile the town takes

	for step in plan:
		planned[int(step[0])] = int(step[2])

	for row in rows:
		if int(row[2]) > int(planned.get(int(row[0]), 0)):
			left[str(row[1])] = true

	var pay: int = floori(spent + 0.0001)

	if took.is_empty():
		if not plan.is_empty():
			return "That is worth less than a copper to the town. Bring more."

		return "The town needs none of that now. It is still yours: take it back." if till > 0.0 else "The town has no coin to spare today. Come back tomorrow."

	if pay > 0:   # ...then pay
		t["funds_copper"] = int(t.get("funds_copper", 0)) - pay
		town.items.add_coins(peer, pay, "reward")

	var said: Array = []

	for item in took:
		said.append("%d %s" % [int(took[item]), item.replace("_", " ")])

	town._log(t, "%s took %s from the drop-off for %d copper" % [str(town.staff[npc_id].get("name", "the Store Master")), ", ".join(said), pay])
	town._dirty = true
	var line: String = "Good. I take %s: %d copper." % [", ".join(said), pay]

	if not left.is_empty():
		line += " The rest the town does not need now. It is still yours."

	return line
