extends RefCounted
# Home firewood for the winter (Dave 30 Dec 2026 21:44Z, cmsg_01CXrz1MQazDDtx9aw4upYFp4aJkmPLm54UWGS4pnCzTKr: "they need enough firewood to
# keep the fireplace lit through the winter"; plan /mnt/project-files/design/WINTER_SAVINGS_PLAN.md v1.1 3.3, slice W2; coordinator
# approved the picks 30 Dec 22:00Z: households split their own logs).
# - Each built house keeps a woodpile (t.homes[w].wood, firewood). Its need: the winter days counted (TownWinterSave.days) x
#   (home_wood.burn_a_day + home_wood.cook_a_day). The Fireplace burns as a campfire (Dave 1 Jan 2027: a firewood burns cooking.json fuel
#   firewood, 8 game hours, no longer 2 game days), so the one firewood put in each winter evening is all burned by the next: burn_a_day 1.
# - The log trip: on his day off, in home_wood.trip_hours, outside winter while the woodpile is under the need (in winter only when it is
#   empty), one adult with a saw and an axe walks to a hardwood log pile in the yard (yard.hard: softwood stays for the builds), buys
#   one log there at R (TownTrades.town_price, purse then account as TownHomeFood), carries it home, saws it into 6 wooden blocks
#   (recipes.json saw_blocks) and splits each into 4 firewood (structures.json chopping_block firewood_per_block): gives 24, in split_s
#   game seconds. One trip a household a day.
# - His tools (home_wood.tools: a saw and an axe): an adult who lacks one walks on that trip to the first outside seller's stall instead
#   and buys the cheapest one for sale he can pay for, from his purse, then his account (NPC same rules: bought in person, as
#   hand_saw.gd; review 94d65ab4: _check_tools gives no saw to anyone but the sawyer).
# - A walk that takes over home_wood.walk_h game hours ends the trip (a pile or stall he cannot reach); a bought log is still cut.
# - The winter fire: on a winter evening (shift end to fire_until_h), one adult goes home and puts one firewood into the Fireplace as a
#   player's E (server_items crew_light_fuel: into the hearth fire's store, and lit), once a day. No firewood and the fire
#   out: the house is cold that night (logged once; the notice counts cold houses).
# - Home cooking takes its batch firewood from the woodpile first (TownHomeFood._roast).
# - Logs kept: while the houses still want logs (keep_logs), Tom's daily log sale leaves the hardwood piles alone (sale_order; hook by patch).
# shortcut: the town builds no chopping block or sawbuck (placed items, not blueprints the town builds): he cuts at the house.
# shortcut: the woodpile is data, as the pantry; the saw and axe do not wear for it.
# shortcut: guards and the innkeeper plan before TownHomeFood.plan (ServerTown off-shift steps), so they never fetch wood or tend the fire;
#   a house of only such adults stays cold, and Tom keeps no logs for it (keep_logs). The temple keeper tends the fire, but her days off
#   count as shift hours, so she almost never makes a trip: Tom keeps no logs for her alone either (reviews e80c4c15, 64cb3997, 8d5bc7b8).
# Numbers in town.json "home_wood" are the thread's picks; on false (the default) turns it off.

const TownTrades := preload("res://src/stream/town_trades.gd")
const TownFood := preload("res://src/stream/town_food.gd")
const TownWinterSave := preload("res://src/stream/town_winter_save.gd")


static func _c(town) -> Dictionary:
	return town.cfg.get("home_wood", {})


static func on(town) -> bool:
	return bool(_c(town).get("on", false))


static func wood(t: Dictionary, w: String) -> int:
	return int(t["homes"][w].get("wood", 0))


static func need(town, t: Dictionary) -> int:
	return ceili(float(TownWinterSave.days(town, t)) * (float(_c(town).get("burn_a_day", 1.0)) + float(_c(town).get("cook_a_day", 0.5))))


static func add(town, t: Dictionary, w: String, n: int) -> void:
	t["homes"][w]["wood"] = wood(t, w) + maxi(n, 0)   # a log's firewood all goes on the pile (it may pass the need by part of a log)
	town._dirty = true


# The first of home_wood.tools he has none of, or "".
static func _lacks(town, rec: Dictionary) -> String:
	for cls in _c(town).get("tools", ["saw", "axe"]):
		if town.tools_of(rec, str(cls)) <= 0:
			return str(cls)

	return ""


# The first outside seller's stall within reach (ServerTown._shop_walk's sellers): [seller id, stall]; [] none.
static func _seller(town, npc: Dictionary) -> Array:
	for seller in town.cfg.get("sell_to", []):
		if town.staff.has(str(seller)):
			continue   # a vendor who moved into the town is no outside seller

		var at: Vector3 = town._stall_of(str(seller))

		if at != Vector3.INF and Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() <= float(town.cfg.get("startup", {}).get("sell_reach_m", 1500.0)):
			return [str(seller), at]

	return []


# True when some trader sells a `cls` tool he can pay for (no walk for nothing; review e80c4c15).
static func _can_buy(town, t: Dictionary, rec: Dictionary, cls: String) -> bool:
	if town.trade == null:
		return false

	var money: int = _home_food()._money(town, t, rec)
	return (town.trade.town_tool_offers(cls) as Array).any(func(o): return int(o[2]) <= money)


# At the stall: the cheapest `cls` tool for sale he can pay for (purse, then account: the funds pay that part in coin). True when bought.
static func _buy_tool(town, t: Dictionary, rec: Dictionary, cls: String) -> bool:
	if town.trade == null:
		return false

	var offers: Array = town.trade.town_tool_offers(cls)
	offers.sort_custom(func(a, b): return int(a[2]) < int(b[2]))
	var money: int = _home_food()._money(town, t, rec)

	for offer in offers:
		if int(offer[2]) > money or not bool(town.trade.town_buy(str(offer[0]), str(offer[1]), int(offer[2]))):
			continue

		var from_purse: int = mini(maxi(int(rec.get("purse", 0)), 0), int(offer[2]))
		var from_account: int = int(offer[2]) - from_purse
		rec["purse"] = int(rec.get("purse", 0)) - from_purse

		if from_account > 0:
			rec["account_copper"] = int(rec.get("account_copper", 0)) - from_account
			rec["account_out"] = int(rec.get("account_out", 0)) + from_account
			t["funds_copper"] = int(t.get("funds_copper", 0)) - from_account
			town._book(t, "buy", str(offer[1]), 1, str(rec.get("name", "")), -from_account)

		var tools: Array = rec.get("tools", [])
		tools.append({"id": str(offer[1]), "class": cls, "uses": float(offer[3])})
		rec["tools"] = tools
		town._log(t, "%s bought a %s from %s for the woodpile, %d copper" % [str(rec.get("name", "")), str(offer[1]), str(offer[0]).capitalize(), int(offer[2])])
		return true

	return false


# Tom's daily log sale order: the yard's pile_order, less the hardwood piles while the houses still want logs.
static func sale_order(town, t: Dictionary) -> Array:
	var order: Array = t.get("yard", {}).get("pile_order", [])

	if keep_logs(town, t) <= 0:
		return order

	var hard: Array = t["yard"].get("hard", [])
	return order.filter(func(k): return not hard.has(k))


static func take(town, t: Dictionary, w: String, n: int) -> int:
	if not on(town):
		return 0

	var got: int = mini(wood(t, w), n)

	if got > 0:
		t["homes"][w]["wood"] = wood(t, w) - got
		town._dirty = true

	return got


# The yard's first hardwood log pile kind with a log on it, or "" (softwood stays for the builds' lumber).
static func _yard_log(town, t: Dictionary) -> String:
	for kind in t.get("yard", {}).get("hard", []):
		var pile: int = int(t["yard"]["piles"].get(kind, -1))

		if pile >= 0 and town.items.crew_pile_count(pile, str(t["id"])) > 0:
			return str(kind)

	return ""


# True when a staff member who can fetch wood lives in house w (not a guard, the innkeeper or the temple keeper: they never or hardly ever reach the wood step).
static func _fetcher(town, t: Dictionary, w: String) -> bool:
	for id in t["homes"][w].get("ids", []):
		var role: String = str(town.staff.get(str(id), {}).get("role", ""))

		if role != "" and not (_c(town).get("no_fetch_roles", ["guard", "innkeeper", "temple_keeper"]) as Array).has(role):
			return true

	return false


# The logs the town's houses still need for their woodpiles (whole logs).
static func keep_logs(town, t: Dictionary) -> int:
	if not on(town):
		return 0

	var gives: int = maxi(int(_c(town).get("gives", 24)), 1)
	var n: int = 0

	var winter: bool = TownFood.season(town, t) == "winter"

	for w in t.get("homes", {}):
		if str(t.get(str(w), {}).get("state", "")) == "built" and not (winter and wood(t, str(w)) > 0) and _fetcher(town, t, str(w)):   # in winter only an empty woodpile sends a trip
			n += ceili(float(maxi(need(town, t) - wood(t, str(w)), 0)) / float(gives))

	return n


# TownHomeFood (loaded, not preloaded: it preloads this file).
static func _home_food():
	return load("res://src/stream/town_home_food.gd")


# The off-shift step for wood: the log trip or the winter fire. {} for none. The Fireplace spot is read only when a step wants it.
static func plan(town, t: Dictionary, rec: Dictionary, npc: Dictionary, w: String) -> Dictionary:
	if not on(town):
		return {}

	var fire: Dictionary = _fire(town, t, rec, npc, w)
	return fire if not fire.is_empty() else _trip(town, t, rec, npc, w)


static func _hour(town) -> float:
	return fposmod(town._now(), 86400.0) / 3600.0


static func _walk(town, rec: Dictionary, npc: Dictionary, at: Vector3, reach: float) -> Dictionary:
	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > reach:
		return {"goal": town._via_road(rec, npc, at), "mps": 1.6}

	return {}


# The winter fire: once a winter evening, an adult at home lights the Fireplace from the woodpile.
static func _fire(town, t: Dictionary, rec: Dictionary, npc: Dictionary, w: String) -> Dictionary:
	var hh: Dictionary = t["homes"][w]
	var day: int = town._day(town._now())
	var h: float = _hour(town)
	var from_h: float = float(town.shift_hours(t)[1])

	if TownFood.season(town, t) != "winter" or h < from_h or h >= float(_c(town).get("fire_until_h", 22.0)) or int(hh.get("fire_day", -1)) == day \
			or int(hh.get("cold_day", -1)) == day or not town.staff.has(str(rec.get("id", ""))):
		return {}

	var fs: Array = _home_food().fire_spot(town, t, w)
	var id: int = town.items.crew_light_near(fs[1], 1.5, "firewood") if not fs.is_empty() else -1

	if id < 0:
		hh["fire_day"] = day   # no Fireplace built there: nothing to light today
		town._dirty = true
		return {}

	if wood(t, w) <= 0:
		if town.items.crew_light_left(id) <= 0.0:
			hh["cold_day"] = day
			town._log(t, "%s's house is cold tonight (no firewood)" % str(rec.get("name", "")))
		else:
			hh["fire_day"] = day   # still burning on what was put in before
		town._dirty = true
		return {}

	var go: Dictionary = _walk(town, rec, npc, fs[0], 0.6)

	if not go.is_empty():
		return go

	if town.items.crew_light_fuel(id, str(t["id"])) > 0:
		take(town, t, w, 1)

	hh["fire_day"] = day   # lit or topped up, or refused as burning well: once an evening
	town._dirty = true
	return {"work": true, "face": fs[1]}


# The log trip: start it, walk to the yard, buy a log, carry it home, split it.
static func _trip(town, t: Dictionary, rec: Dictionary, npc: Dictionary, w: String) -> Dictionary:
	var now: float = town._now()
	var day: int = town._day(now)
	var hh: Dictionary = t["homes"][w]
	var b: Dictionary = rec.get("wood_trip", {})

	if b.is_empty():
		var hours: Array = _c(town).get("trip_hours", [9.0, 16.0])
		var winter: bool = TownFood.season(town, t) == "winter"

		if not town.staff.has(str(rec.get("id", ""))) or town._work_day(now, t, rec) or int(hh.get("wood_day", -1)) == day \
				or _hour(town) < float(hours[0]) or _hour(town) >= float(hours[1]) or not t.has("yard") \
				or wood(t, w) >= need(town, t) or (winter and wood(t, w) > 0):
			return {}   # a work day, the household fetched today, out of hours, no yard, the woodpile full (in winter: not empty)

		var cls: String = _lacks(town, rec)

		if cls != "" and now < float(rec.get("wood_look_s", -1.0)):
			return {}   # looked for a tool a moment ago (the offers read every trader's stock)

		if cls != "":
			rec["wood_look_s"] = now + float(_c(town).get("look_h", 0.25)) * 3600.0
			var sel: Array = _seller(town, npc)

			if sel.is_empty() or not _can_buy(town, t, rec, cls):
				return {}   # no stall in reach, none for sale or no coin for one: no walk; another adult of the house may still go

			hh["wood_day"] = day
			rec["wood_trip"] = {"state": "tool", "day": day, "cls": cls, "seller": str(sel[0]), "from": now}
			town._dirty = true
			return {"goal": town._via_road(rec, npc, sel[1]), "mps": 1.6}

		hh["wood_day"] = day   # one look a household a day: no log or no coin ends it until tomorrow
		var kind: String = _yard_log(town, t)
		var log_id: String = town.items.town_item_id(int(kind)) if kind != "" else ""

		if log_id == "" or not _home_food()._can_pay(town, rec, TownTrades.town_price(town, log_id)):
			return {}

		b = {"state": "go", "day": day, "kind": kind, "from": now}
		rec["wood_trip"] = b
		town._dirty = true

	if int(b.get("day", -1)) != day:
		rec.erase("wood_trip")   # a new day: the trip ends (a log he bought is split: shortcut, no walk)
		if str(b.get("state", "")) == "home" or str(b.get("state", "")) == "split":
			add(town, t, w, int(_c(town).get("gives", 24)))
		return {}

	var reach: float = float(town.cfg.get("tools", {}).get("store_reach_m", 3.0)) - 0.5
	var late: bool = now - float(b.get("from", now)) > float(_c(town).get("walk_h", 2.0)) * 3600.0 and str(b["state"]) != "split"

	if late:   # a pile, stall or house he cannot reach: the trip ends; a log he bought is still cut (shortcut, no walk)
		rec.erase("wood_trip")
		if str(b["state"]) == "home":
			add(town, t, w, int(_c(town).get("gives", 24)))
		town._dirty = true
		return {}

	if str(b["state"]) == "tool":
		var at_stall: Vector3 = town._stall_of(str(b["seller"]))

		if at_stall != Vector3.INF:
			var go_stall: Dictionary = _walk(town, rec, npc, at_stall, float(town.cfg.get("startup", {}).get("sell_near_m", 3.0)) + 2.0)

			if not go_stall.is_empty():
				return go_stall

			_buy_tool(town, t, rec, str(b["cls"]))

		rec.erase("wood_trip")   # bought or not (none for sale, no coin): the log trip waits for his next day off
		town._dirty = true
		return {"work": true, "face": at_stall} if at_stall != Vector3.INF else {}

	if str(b["state"]) == "go":
		var pile: int = int(t["yard"]["piles"].get(str(b["kind"]), -1))
		var at: Vector3 = town.items.crew_item_pos(pile) if pile >= 0 else Vector3.INF

		if at != Vector3.INF:
			var go: Dictionary = _walk(town, rec, npc, at, reach)   # to the pile itself, not the yard's centre (review feeeeed8: piles lie 21 m out)

			if not go.is_empty():
				return go

		var log_id: String = town.items.town_item_id(int(b["kind"]))

		if at == Vector3.INF or int((town.items.crew_pile_take(pile, str(t["id"]), 1) as Array)[1]) <= 0:
			rec.erase("wood_trip")   # the pile went empty on the way
			town._dirty = true
			return {}

		_home_food()._pay_town(town, t, rec, TownTrades.town_price(town, log_id), log_id)
		b["state"] = "home"
		town._dirty = true
		return {"work": true}

	var fs: Array = _home_food().fire_spot(town, t, w)

	if fs.is_empty():
		add(town, t, w, int(_c(town).get("gives", 24)))   # no Fireplace spot to walk to: split where he stands (shortcut)
		rec.erase("wood_trip")
		return {}

	if str(b["state"]) == "home":
		var go: Dictionary = _walk(town, rec, npc, fs[0], reach)

		if not go.is_empty():
			return go

		b["state"] = "split"
		b["until"] = now + float(_c(town).get("split_s", 900.0))
		town._dirty = true

	if now < float(b.get("until", 0.0)):
		return {"work": true, "face": fs[1]}

	add(town, t, w, int(_c(town).get("gives", 24)))
	rec.erase("wood_trip")
	town._log(t, "%s cut a log into firewood for the house (woodpile %d)" % [str(rec.get("name", "")), wood(t, w)])
	return {}


# The notice line: in winter the cold houses tonight, else how many woodpiles are full (in TownWinterSave's show seasons).
static func lines(town, t: Dictionary) -> Array:
	if not on(town):
		return []

	var built: int = 0
	var full: int = 0
	var cold: int = 0
	var day: int = town._day(town._now())

	for w in t.get("homes", {}):
		if str(t.get(str(w), {}).get("state", "")) != "built":
			continue

		built += 1
		full += 1 if wood(t, str(w)) >= need(town, t) else 0
		cold += 1 if int(t["homes"][w].get("cold_day", -1)) == day else 0

	if built == 0:
		return []

	if TownFood.season(town, t) == "winter":
		return ["Cold houses tonight: %d." % cold] if cold > 0 else []

	return ["Woodpiles ready for winter: %d of %d houses." % [full, built]]
