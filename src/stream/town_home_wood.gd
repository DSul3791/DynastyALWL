extends RefCounted
# Home firewood for the winter (Dave 30 Dec 2026 21:44Z, cmsg_01CXrz1MQazDDtx9aw4upYFp4aJkmPLm54UWGS4pnCzTKr: "they need enough firewood to
# keep the fireplace lit through the winter"; plan /mnt/project-files/design/WINTER_SAVINGS_PLAN.md v1.1 3.3, slice W2; coordinator
# approved the picks 30 Dec 22:00Z: households split their own logs).
# - Each built house keeps a woodpile (t.homes[w].wood, firewood). Its need: the winter days counted (TownWinterSave.days) x
#   (home_wood.burn_a_day + home_wood.cook_a_day). The Fireplace (structures.json fireplace: fuel firewood, fuel_s 7200 = 2 game days a
#   firewood, topped up to twice that) burns burn_a_day 0.5 a winter day.
# - The log trip: on his day off, in home_wood.trip_hours, outside winter while the woodpile is under the need (in winter only when it is
#   empty), one adult with a saw and an axe walks to a hardwood log pile in the yard (yard.hard: softwood stays for the builds), buys
#   one log there at R (TownTrades.town_price, purse then account as TownHomeFood), carries it home, saws it into 6 wooden blocks
#   (recipes.json saw_blocks) and splits each into 4 firewood (structures.json chopping_block firewood_per_block): gives 24, in split_s
#   game seconds. One trip a household a day. The home tools: home_tools() asks ServerTown._check_tools for a saw and an axe (patch).
# - The winter fire: on a winter evening (shift end to fire_until_h), one adult goes home and puts one firewood into the Fireplace as a
#   player's E (server_items crew_light_fuel; refused while it burns well, so no wood is wasted), once a day. No firewood and the fire
#   out: the house is cold that night (logged once; the notice counts cold houses).
# - Home cooking takes its batch firewood from the woodpile first (TownHomeFood._roast).
# - Logs kept: keep_logs() is the households' logs still to buy (Tom's over-quota log sale keeps them; hook by patch).
# shortcut: the town builds no chopping block or sawbuck (placed items, not blueprints the town builds): he cuts at the house.
# shortcut: the woodpile is data, as the pantry; the saw and axe do not wear for it.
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
	return ceili(float(TownWinterSave.days(town, t)) * (float(_c(town).get("burn_a_day", 0.5)) + float(_c(town).get("cook_a_day", 0.5))))


static func add(town, t: Dictionary, w: String, n: int) -> void:
	t["homes"][w]["wood"] = wood(t, w) + maxi(n, 0)   # a log's firewood all goes on the pile (it may pass the need by part of a log)
	town._dirty = true


# The tool classes a resident of a built house keeps for his woodpile (ServerTown._check_tools adds them by patch); [] when off.
static func home_tools(town, t: Dictionary, rec: Dictionary) -> Array:
	if not on(town) or _home_food().home_of(town, t, str(rec.get("id", ""))) == "":
		return []

	return _c(town).get("tools", ["saw", "axe"])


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


# The logs the town's houses still need for their woodpiles (whole logs).
static func keep_logs(town, t: Dictionary) -> int:
	if not on(town):
		return 0

	var gives: int = maxi(int(_c(town).get("gives", 24)), 1)
	var n: int = 0

	for w in t.get("homes", {}):
		if str(t.get(str(w), {}).get("state", "")) == "built":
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

		for cls in _c(town).get("tools", ["saw", "axe"]):
			if town.tools_of(rec, str(cls)) <= 0:
				return {}   # this adult lacks a tool; another adult of the house may go

		hh["wood_day"] = day   # one look a household a day: no log or no coin ends it until tomorrow
		var kind: String = _yard_log(town, t)
		var log_id: String = town.items.town_item_id(int(kind)) if kind != "" else ""

		if log_id == "" or not _home_food()._can_pay(town, rec, TownTrades.town_price(town, log_id)):
			return {}

		b = {"state": "go", "day": day, "kind": kind}
		rec["wood_trip"] = b
		town._dirty = true

	if int(b.get("day", -1)) != day:
		rec.erase("wood_trip")   # a new day: the trip ends (a log he bought is split: shortcut, no walk)
		if str(b.get("state", "")) != "go":
			add(town, t, w, int(_c(town).get("gives", 24)))
		return {}

	var reach: float = float(town.cfg.get("tools", {}).get("store_reach_m", 3.0)) - 0.5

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
	town._log(t, "%s cut a log into firewood for his house (woodpile %d)" % [str(rec.get("name", "")), wood(t, w)])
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
