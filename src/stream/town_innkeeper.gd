extends RefCounted

const TownRestock := preload("res://src/stream/town_restock.gd")
const TownMarketFood := preload("res://src/stream/town_market_food.gd")
const TownInnCache := preload("res://src/stream/town_inn_cache.gd")

# The innkeeper's instruction set (Dave 25 Dec 2026, R-NPC-JOB-SETS: one set a job title, never combined): his place at the counter
# and his cooking (the fire's fuel, the larder batches). Static functions; `town` is the ServerTown node. Moved out of server_town.gd
# as it was (no rule change). The inn's rooms, beds, shifts and seats stay there: guests, staff and families use them.

# The innkeeper and the helper take turns (inn_staff.shifts, the first row the first shift), every day: the inn has no days off. On his shift
# he stands at the counter by the kitchen door (inn_staff.work_at in the inn plan's frame); off it he is away, asleep in the inn.
static func _innkeeper_plan(town, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var t: Dictionary = town.town_of(str(rec["town"]))
	var ic: Dictionary = town.cfg.get("inn_staff", {})
	var counter: Vector3 = town._inn_spot(t, ic.get("work_at", [0.0, 0.0]))

	if counter == Vector3.INF:
		return {"away": true}

	if not town.inn_shift_now(t, str(rec["id"]), town._now()):
		if town._home_of(t, str(rec["id"])) != "":
			return town._night(t, rec, npc)   # NPC families H2: a married innkeeper sleeps at home and walks to the inn for the shift

		var rest: Vector3 = town._inn_spot(t, ic.get("rest_at", [0.0, 0.0]))   # off shift he walks off to the stairs (the rooms upstairs), then is away there

		if Vector2(rest.x - npc["pos"].x, rest.z - npc["pos"].z).length() > 0.8 and Vector2(counter.x - npc["pos"].x, counter.z - npc["pos"].z).length() < 20.0:
			return {"goal": rest, "mps": 1.1}

		return {"away": true}

	TownInnCache.day(town, t)   # once a day: the inn's own stores topped up from the town (winter savings W3)
	var cooking: Dictionary = _inn_cook_plan(town, t, rec, npc)   # a batch due: he cooks it in person in the inn's kitchen (T5)

	if not cooking.is_empty():
		return cooking

	var market: Dictionary = TownMarketFood.inn_plan(town, t, rec, npc)   # the morning market: his kitchen's lack bought at the stalls, in person (food plan F4c)

	if not market.is_empty():
		return market

	var stocking: Dictionary = TownRestock.plan(town, t, rec, npc, counter)   # the shelf's rows the town does not cook: from the yard, or bought outside, in person

	if not stocking.is_empty():
		return stocking

	if Vector2(counter.x - npc["pos"].x, counter.z - npc["pos"].z).length() > 0.6:
		return {"goal": town._via_road(rec, npc, counter), "mps": 1.3}

	return {"face": town._inn_spot(t, ic.get("face_at", [0.0, 0.0])), "work": false}


# The innkeeper's cooking in person (T5): with a batch due and room on his shelf, he walks to the row's station in the inn's kitchen
# (inn_staff.kitchen), takes the needs and the fuel from the town's stock there, works craft_s x game_s_a_craft_s game seconds, then puts the
# batch on his shelf. {} when he has nothing to cook (he stands at his counter).
static func _inn_cook_plan(town, t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var ic: Dictionary = town.cfg.get("inn_staff", {})
	var kc: Dictionary = ic.get("kitchen", {})
	var rows: Dictionary = ic.get("rows", {})

	if kc.is_empty() or town.trade == null or not town.trade.has_method("shelf_add") or town.items == null:
		return {}

	var ck: Dictionary = rec.get("inn_cook", {})

	if ck.is_empty():
		var due: Dictionary = t.get("inn_due", {})

		for item in due:
			var due_row: Dictionary = rows.get(item, {})

			if int(due[item]) > 0 and not due_row.is_empty() and town.trade.shelf_room(str(rec["id"]), str(item)) >= int(due_row.get("gives", 1)) \
					and _inn_batch_ok(town, t, due_row["needs"]) and (str(due_row.get("station", "fire")) != "fire" or _inn_fuel_ok(town, t)):
				ck = {"item": str(item), "state": "walk"}
				rec["inn_cook"] = ck
				town._dirty = true
				break

		if ck.is_empty():
			return {}

	var row: Dictionary = rows.get(str(ck["item"]), {})
	var station: String = str(row.get("station", "fire"))
	var at: Vector3 = town._inn_spot(t, kc.get(station + "_at", [0.0, 0.0]))

	if row.is_empty() or at == Vector3.INF:
		rec.erase("inn_cook")
		return {}

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 0.6:
		return {"goal": town._via_road(rec, npc, at), "mps": 1.3}

	if str(ck["state"]) == "walk":
		if not _inn_batch_ok(town, t, row["needs"]) or (station == "fire" and not _inn_fuel_take(town, t)):
			rec.erase("inn_cook")   # the stock went while he walked: back to the counter
			town._dirty = true
			return {}

		for need in row["needs"]:
			_inn_take(town, t, str(need[0]), int(need[1]))

		ck["state"] = "cook"
		ck["until"] = town._now() + float(row.get("craft_s", 10.0)) * float(kc.get("game_s_a_craft_s", 24.0))
		town._dirty = true

	if town._now() >= float(ck.get("until", 0.0)):
		var put: int = town.trade.shelf_add(str(rec["id"]), str(ck["item"]), int(row.get("gives", 1)))
		var due: Dictionary = t.get("inn_due", {})
		due[str(ck["item"])] = int(due.get(str(ck["item"]), 1)) - 1
		rec.erase("inn_cook")
		town._dirty = true
		town._log(t, "%s cooked %d %s in the inn's kitchen from the town's larder" % [str(rec.get("name", rec["id"])), put, str(ck["item"])])
		return {}

	return {"face": town._inn_spot(t, kc.get(station + "_face", [0.0, 0.0])), "work": true}


# True when the inn's fire has fuel for one more batch: its fuel left (t.inn.fuel_batches), a yard log, a log of its own stores or a spare stick.
static func _inn_fuel_ok(town, t: Dictionary) -> bool:
	return int(t.get("inn", {}).get("fuel_batches", 0)) > 0 or _inn_yard_log(town, t) != "" or int(t.get("inn", {}).get("cache_logs", 0)) > 0 \
		or town._camp_has(t, "stick") > town._sticks_kept(t)


# Fuel for one batch at the inn's fire: from its fuel left, else one yard log (log_batches batches), else one log of the inn's own stores
# (winter savings W3: only when the yard has none), else one spare stick (one batch). Each batch counts in the inn's day of use.
static func _inn_fuel_take(town, t: Dictionary) -> bool:
	var ok: bool = _inn_fuel_next(town, t)

	if ok:
		TownInnCache.burned(town, t)

	return ok


static func _inn_fuel_next(town, t: Dictionary) -> bool:
	var inn: Dictionary = t["inn"]

	if int(inn.get("fuel_batches", 0)) > 0:
		inn["fuel_batches"] = int(inn["fuel_batches"]) - 1
		return true

	var kind: String = _inn_yard_log(town, t)

	if (kind != "" and int((town.items.crew_pile_take(int(t["yard"]["piles"][kind]), str(t["id"]), 1) as Array)[1]) > 0) or TownInnCache.take_log(town, t):
		inn["fuel_batches"] = int(town.cfg.get("inn_staff", {}).get("kitchen", {}).get("log_batches", 4)) - 1
		return true

	return town._camp_has(t, "stick") > town._sticks_kept(t) and town._camp_take(t, "stick", 1) > 0


# The first yard log pile kind with a log on it, or "".
static func _inn_yard_log(town, t: Dictionary) -> String:
	for kind in t.get("yard", {}).get("pile_order", []):
		var pile: int = int(t["yard"]["piles"].get(kind, -1))

		if pile >= 0 and town.items.crew_pile_count(pile, str(t["id"])) > 0:
			return str(kind)

	return ""


# True when the larder and the inn's own stores hold one batch of these needs (an ingredient group counts all its members).
static func _inn_batch_ok(town, t: Dictionary, needs: Array) -> bool:
	for need in needs:
		var have: int = 0

		for id in town.items.town_fills(str(need[0])):
			have += town._yard_count(t, str(id)) + TownInnCache.count(t, str(id))

		if have < int(need[1]):
			return false

	return true


# Takes n of a need, member by member of its group: the inn's own lots past half their shelf life first, then the larder, then the rest of
# its own stores (winter savings W3). The take counts in the inn's day of use.
static func _inn_take(town, t: Dictionary, item: String, n: int) -> void:
	TownInnCache.used(town, t, item, n)
	var ids: Array = town.items.town_fills(item)

	for id in ids:
		n -= TownInnCache.take(town, t, str(id), n, true) if n > 0 else 0

	for id in ids:
		n -= town._yard_take(t, str(id), n) if n > 0 else 0

	for id in ids:
		n -= TownInnCache.take(town, t, str(id), n, false) if n > 0 else 0


# True when this staff NPC stands at the inn's counter.
static func _at_counter(town, t: Dictionary, id: String) -> bool:
	var counter: Vector3 = town._inn_spot(t, town.cfg.get("inn_staff", {}).get("work_at", [0.0, 0.0]))
	var npc: Dictionary = town.npcs.npcs.get(id, {}) if town.npcs != null else {}
	return counter != Vector3.INF and npc.has("pos") and Vector2(counter.x - npc["pos"].x, counter.z - npc["pos"].z).length() < 2.0
