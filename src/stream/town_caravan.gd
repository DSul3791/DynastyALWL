extends RefCounted
# Caravan guard (NEW_LOOPS idea 5; plan /mnt/project-files/design/CARAVAN_GUARD_PLAN.md, coordinator picks 22 Dec 2026, open to Dave).
# The town's ore wagon (works.wagon, ServerTown._drive) brings loads home from the crew drop-off sites. A full trip home near an awake
# bandit camp is watched: the camp's toll walkers stop the wagon and ask a wagon toll (server_bandits.gd wagon_toll).
# - Before the wagon leaves the yard for a watched site, Pax posts a guard job (Work Bulletin) and the carter waits a little for a guard.
# - A guard within guard_m at the ambush gets the Pay / Refuse window: pay from the town purse (half pay), or refuse and fight (full pay
#   when the bandits are driven off; a lost fight costs take_share of the cargo, into the camp stash, and pays lost_share).
# - No guard: the town pays the toll (funds short: the cargo share goes to the stash); a town guard NPC with the wagon halves it.
# - Tom pays the guards when the wagon is home; one not on line gets it at the job board later (kept pay_keep_days).
# Trip state in t.caravan {state posted|out|held, cell, fire, copper, pay, site, yard, posted_s, taken_s, guards [{peer, key, name}], met,
# result, held_s, npc, with [keys of the guards with the wagon]}; kept pay in t.caravan_book {key: [copper, day]}. Numbers: data/npcs/town_caravan.json.
# Read by src/stream/server_town.gd (member `caravan`); the callables are set by terrain_server.gd.

const CFG_PATH := "res://data/npcs/town_caravan.json"
const HOUR_S := 3600.0   # game seconds in a game hour

static var _cfg_cache: Dictionary = {}

var watch: Callable   # (Vector2 a, Vector2 b, reach_m) -> {"cell", "fire", "level", "copper"} or {}: server_bandits.wagon_watch
var toll: Callable    # (peer, cell [x, y], copper, done Callable) -> bool: server_bandits.wagon_toll
var stash: Callable   # (cell [x, y], pieces [{"id", "count"}]) -> void: server_bandits.wagon_stash
var pos_of: Callable  # (peer) -> Vector3, INF when not on line
var pay: Callable     # (peer, copper) -> bool: coins into the player's purse
var tell: Callable    # (peer, text) -> void
var name_of: Callable   # (peer) -> the player's shown name (server_players.name_of); never the character key
var mark: Callable    # (peers Array, on bool) -> void: server_bandits.wagon_guards (no toll of their own while with the wagon)

var _host: WeakRef   # ServerTown holds this helper: a weak link back, so the two never keep each other alive
var town:   # ServerTown
	get:
		return _host.get_ref()


func _init(host) -> void:
	_host = weakref(host)


func cfg() -> Dictionary:
	if _cfg_cache.is_empty() and FileAccess.file_exists(CFG_PATH):
		var got: Variant = JSON.parse_string(FileAccess.get_file_as_string(CFG_PATH))
		_cfg_cache = got if got is Dictionary else {}

	return _cfg_cache


func _v2(a: Variant) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))


func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


func _hall(t: Dictionary) -> Vector2:
	var h: Variant = t.get("hall")   # null until the hall is set
	return Vector2(float(h.get("x", t["x"])), float(h.get("z", t["z"]))) if h is Dictionary else Vector2(float(t["x"]), float(t["z"]))


func _at(peer: int) -> Vector3:
	return pos_of.call(peer) if pos_of.is_valid() else Vector3.INF


# The guards of this trip within guard_m of the wagon.
func _near(c: Dictionary, cart: Vector3) -> Array:
	var r: float = float(cfg().get("guard_m", 30.0))
	var out: Array = []

	for g in c.get("guards", []):
		var p: Vector3 = _at(int(g["peer"]))

		if p != Vector3.INF and _flat(p).distance_to(_flat(cart)) <= r:
			out.append(g)

	return out


# The wagon at the yard, about to drive to the drop-off site at `site`: true while it waits for a guard. Plans the trip once.
func hold(t: Dictionary, site: Vector2, yard: Vector2, cart: Vector3) -> bool:
	var cc: Dictionary = cfg()
	var c: Dictionary = t.get("caravan", {})
	var now: float = town._now()

	if not c.is_empty() and now - float(c.get("posted_s", now)) > 24.0 * HOUR_S:
		t.erase("caravan")   # a trip that never came home (the wagon taken down): forgotten after a game day
		c = {}

	if not c.is_empty() and str(c["state"]) != "posted":
		return false

	if c.is_empty():
		if site.distance_to(_hall(t)) < float(cc.get("min_trip_m", 300.0)) or not watch.is_valid():
			return false   # near the town: safe

		var w: Dictionary = watch.call(site, yard, float(cc.get("reach_m", 150.0)))

		if w.is_empty():
			return false

		var copper: int = int(w["copper"]) * int(cc.get("wagon_mult", 4))
		var pay_each: int = maxi(int(cc.get("pay_min", 30)), int(round(copper * float(cc.get("pay_mult", 1.5)))))
		var spare: int = int(t["funds_copper"]) - town.growth.cash_a_day(t, true) * int(cc.get("funds_days", 3))
		c = {"state": "posted", "cell": w["cell"], "fire": w["fire"], "copper": copper, "pay": pay_each, "site": [site.x, site.y], "yard": [yard.x, yard.y],
			"posted_s": now, "guards": [], "met": false, "result": ""}
		t["caravan"] = c
		town._dirty = true

		if spare < pay_each * int(cc.get("guards", 2)):
			c["state"] = "out"   # the town cannot pay a guard: the wagon goes alone
			town._log(t, "the ore wagon goes out alone: bandits watch the road near %d, %d" % [int(w["fire"][0]), int(w["fire"][1])])
			return false

		town._log(t, "Pax posts a job: guard the ore wagon, bandits watch the road near %d, %d; pay %d copper" % [int(w["fire"][0]), int(w["fire"][1]), pay_each])
		return true

	var wait: float = float(cc.get("wait_game_h", 1.0)) * HOUR_S

	if (c["guards"] as Array).is_empty():
		if now - float(c["posted_s"]) < wait:
			return true
	elif _near(c, cart).is_empty() and now - float(c.get("taken_s", now)) < wait:
		return true

	c["state"] = "out"
	c["with"] = _near(c, cart).map(func(g): return str(g["key"]))   # the guards who leave with it (only these are paid)

	if mark.is_valid():
		mark.call((c["guards"] as Array).map(func(g): return int(g["peer"])), true)
	c["npc"] = (c["guards"] as Array).is_empty() and town._has_role(t, "guard")
	town._dirty = true
	var names: Array = (c["guards"] as Array).filter(func(g): return (c["with"] as Array).has(str(g["key"]))).map(func(g): return str(g["name"]))
	town._log(t, "the ore wagon leaves for the drop-off site with %s" % (", ".join(names) if not names.is_empty() else ("a town guard" if bool(c["npc"]) else "no guard")))
	return false


# A player takes the posted guard job (the Work Bulletin). The answer to show him.
func take(t: Dictionary, peer: int, key: String, name: String = "") -> String:
	if name == "":
		name = str(name_of.call(peer)) if name_of.is_valid() else ""

	if name == "":
		name = "a guard"   # the shown name only: a character key is never written to the log

	var c: Dictionary = t.get("caravan", {})

	if c.is_empty() or str(c["state"]) != "posted":
		return "No guard job is open."

	for g in c["guards"]:
		if str(g["key"]) == key:
			g["peer"] = peer   # back on line with a new peer
			return "You already guard the wagon."

	if (c["guards"] as Array).size() >= int(cfg().get("guards", 2)):
		return "Enough guards already go with the wagon."

	if (c["guards"] as Array).is_empty():
		c["taken_s"] = town._now()

	(c["guards"] as Array).append({"peer": peer, "key": key, "name": name})
	town._dirty = true
	town._log(t, "%s takes the job to guard the ore wagon" % name)
	return "You take the job. Meet the wagon at the yard. The carter waits about %d minutes." % int(ceil(float(cfg().get("wait_game_h", 1.0)) * 2.5))


# The posted job, for the Work Bulletin: {} when none is open; else {"pay", "names", "left", "near" [x, z]}.
func offer(t: Dictionary) -> Dictionary:
	var c: Dictionary = t.get("caravan", {})

	if c.is_empty() or str(c["state"]) != "posted":
		return {}

	return {"pay": int(c["pay"]), "names": (c["guards"] as Array).map(func(g): return str(g["name"])), "left": int(cfg().get("guards", 2)) - (c["guards"] as Array).size(), "near": c["fire"]}


# Each drive step of the full trip home: true while the wagon stands stopped by the bandits.
func step(t: Dictionary, job: Dictionary, cart: Vector3) -> bool:
	var cc: Dictionary = cfg()
	var c: Dictionary = t.get("caravan", {})

	if c.is_empty():
		return false

	if str(c["state"]) == "held":
		if town._now() - float(c["held_s"]) <= float(cc.get("hold_game_h", 2.5)) * HOUR_S:
			return true

		c["state"] = "out"   # no end came (a restart lost the fight): the wagon goes on
		c["result"] = "none"
		town._dirty = true
		return false

	if str(c["state"]) != "out" or bool(c["met"]):
		return false

	var at: Vector2 = _flat(cart)

	if at.distance_to(_v2(c["fire"])) > float(cc.get("reach_m", 150.0)) or at.distance_to(_v2(c["site"])) < float(cc.get("end_clear_m", 150.0)) or at.distance_to(_v2(c["yard"])) < float(cc.get("end_clear_m", 150.0)):
		return false

	c["met"] = true
	town._dirty = true
	var still: Dictionary = watch.call(at, at, float(cc.get("reach_m", 150.0))) if watch.is_valid() else {}

	var cell: Array = still.get("cell", [])

	if cell.size() < 2 or int(cell[0]) != int(c["cell"][0]) or int(cell[1]) != int(c["cell"][1]):
		return false   # the camp was cleared (or sleeps) since the post: no ambush

	var near: Array = _near(c, cart)
	c["with"] = near.map(func(g): return str(g["key"]))   # at the ambush: only the guards there are paid

	if not near.is_empty():
		var done: Callable = func(result: String): _done(t, job, result)

		for g in near:
			if toll.is_valid() and bool(toll.call(int(g["peer"]), c["cell"], int(c["copper"]), done)):
				c["state"] = "held"
				c["held_s"] = town._now()
				return true

		c["result"] = "none"   # no bandit free to come: a quiet trip
		return false

	if bool(c.get("npc", false)):
		var half: int = mini(int(round(int(c["copper"]) * float(cc.get("npc_share", 0.5)))), int(t["funds_copper"]))
		t["funds_copper"] = int(t["funds_copper"]) - half
		c["result"] = "npc"
		town._log(t, "bandits stop the ore wagon; the town guard talks them down to %d copper" % half)
		return false

	_unguarded(t, job, c)
	return false


# No guard at the wagon: the town pays the toll, or (funds short) the bandits take the cargo share.
func _unguarded(t: Dictionary, job: Dictionary, c: Dictionary) -> void:
	if int(t["funds_copper"]) >= int(c["copper"]):
		t["funds_copper"] = int(t["funds_copper"]) - int(c["copper"])
		c["result"] = "toll"
		town._log(t, "bandits stop the ore wagon; the carter pays %d copper" % int(c["copper"]))
	else:
		c["result"] = "robbed"
		_take(t, job, c)

	town._dirty = true


# The wagon toll's end (server_bandits.gd calls it once).
func _done(t: Dictionary, job: Dictionary, result: String) -> void:
	var c: Dictionary = t.get("caravan", {})

	if c.is_empty() or str(c["state"]) != "held":
		return

	c["state"] = "out"
	c["result"] = result
	town._dirty = true

	match result:
		"paid":
			if int(t["funds_copper"]) >= int(c["copper"]):
				t["funds_copper"] = int(t["funds_copper"]) - int(c["copper"])
				town._log(t, "the wagon's guard pays the bandits %d copper from the town purse" % int(c["copper"]))
			else:
				_take(t, job, c)   # the purse cannot pay: they take cargo
		"won":
			town._log(t, "the wagon's guard drives the bandits off")
		"lost":
			_take(t, job, c)
		"left":
			_unguarded(t, job, c)


# take_share of each cargo kind (at least one piece of a cargo) into the camp's stash.
func _take(t: Dictionary, job: Dictionary, c: Dictionary) -> void:
	var cargo: Dictionary = job.get("cargo", {})
	var share: float = float(cfg().get("take_share", 0.25))
	var pieces: Array = []
	var most: String = ""

	for kind in cargo.keys():
		var n: int = int(floor(int(cargo[kind]) * share))

		if most == "" or int(cargo[kind]) > int(cargo[most]):
			most = str(kind)

		if n > 0:
			cargo[kind] = int(cargo[kind]) - n
			pieces.append({"id": town.items.town_item_id(int(kind)), "count": n})

	if pieces.is_empty() and most != "" and int(cargo[most]) > 0:
		cargo[most] = int(cargo[most]) - 1
		pieces.append({"id": town.items.town_item_id(int(most)), "count": 1})

	if pieces.is_empty():
		return

	if stash.is_valid():
		stash.call(c["cell"], pieces)

	town._dirty = true
	town._log(t, "bandits take %s from the ore wagon" % ", ".join(pieces.map(func(p): return "%d %s" % [int(p["count"]), str(p["id"])])))


# The wagon home with its load (before the unload): the guards are paid by the trip's end; the trip is over.
func home(t: Dictionary, _job: Dictionary) -> void:
	var cc: Dictionary = cfg()
	var c: Dictionary = t.get("caravan", {})

	if c.is_empty() or str(c["state"]) == "posted":
		return

	var shares: Dictionary = {"won": 1.0, "paid": float(cc.get("paid_share", 0.5)), "none": float(cc.get("paid_share", 0.5)), "": float(cc.get("paid_share", 0.5)), "lost": float(cc.get("lost_share", 0.25))}
	var share: float = float(shares.get(str(c["result"]), 0.0))
	var today: int = town._day(town._now())
	var book: Dictionary = t.get("caravan_book", {})
	var quiet: bool = str(c["result"]) in ["", "none"]

	if mark.is_valid():
		mark.call((c["guards"] as Array).map(func(g): return int(g["peer"])), false)

	for g in c["guards"]:
		if not (c.get("with", []) as Array).has(str(g["key"])):
			continue   # took the job but did not walk with the wagon

		var back: Vector3 = _at(int(g["peer"]))

		if quiet and (back == Vector3.INF or _flat(back).distance_to(_v2(c["yard"])) > float(cc.get("home_m", 60.0))):
			continue   # no ambush: paid only when he came home with it

		var amount: int = mini(int(round(int(c["pay"]) * share)), int(t["funds_copper"]))

		if amount <= 0:
			continue

		t["funds_copper"] = int(t["funds_copper"]) - amount
		var p: Vector3 = _at(int(g["peer"]))

		if p != Vector3.INF and pay.is_valid() and bool(pay.call(int(g["peer"]), amount)):
			_say(int(g["peer"]), "The wagon is home. Tom pays you %d copper for guarding it." % amount)
		else:
			var row: Array = book.get(str(g["key"]), [0, today])
			book[str(g["key"])] = [int(row[0]) + amount, today]   # he is not on line: Tom keeps it for him

		town._log(t, "%s guarded the ore wagon (%d copper)" % [str(g["name"]), amount])

	if not book.is_empty():
		t["caravan_book"] = book

	t.erase("caravan")
	town._dirty = true


# Opening the job board: kept guard pay is paid (gone after pay_keep_days). The copper paid.
func claim(t: Dictionary, peer: int, key: String) -> int:
	for g in t.get("caravan", {}).get("guards", []):
		if str(g["key"]) == key and int(g["peer"]) != peer:
			g["peer"] = peer   # back on line with a new peer: still this trip's guard
			town._dirty = true

	var book: Dictionary = t.get("caravan_book", {})

	if not book.has(key):
		return 0

	var row: Array = book[key]

	if town._day(town._now()) - int(row[1]) > int(cfg().get("pay_keep_days", 7)):
		book.erase(key)
		town._dirty = true
		return 0

	if not pay.is_valid() or not bool(pay.call(peer, int(row[0]))):
		return 0

	book.erase(key)
	town._dirty = true
	_say(peer, "Tom pays you %d copper he kept for guarding the wagon." % int(row[0]))
	return int(row[0])


func _say(peer: int, text: String) -> void:
	if tell.is_valid():
		tell.call(peer, text)
