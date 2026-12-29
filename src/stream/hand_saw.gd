extends RefCounted

# The early sawyer (Dave 26 Dec 2026: "npcs with saws should be making planks and boards like crazy by day 3"; NPC_NEEDS_PLAN 3.13, thread
# picks): once the yard holds softwood logs and before the sawmill stands, the town hires its sawyer, who saws softwood logs into lumber by hand at a
# bench spot in the yard (works.sawmill.by_hand), as a player's Planks by hand (recipes.json lumber_by_hand: a saw kept, one softwood log,
# 6 lumber; a slower saw takes longer, saw_speed). Tom buys his saw at a vendor's stall with the town funds (give_saw); each log takes one use off it. When the mill
# stands, his order moves there (the mill's step, no hand saw). Static funcs on the town (server_town.gd keeps the hooks).

const Boards := preload("res://src/stream/town_boards.gd")   # Hardwood boards while the builds want them
const MillRun := preload("res://src/stream/town_mill_run.gd")


static func _cfg(town) -> Dictionary:
	return town.cfg.get("works", {}).get("sawmill", {}).get("by_hand", {})


static func _mill_stands(t: Dictionary) -> bool:
	return (t.get("works", []) as Array).has("sawmill") and (t.get("sawmill", {}) as Dictionary).has("at")


# Lumber rate (coordinator 28 Dec 2026: 2,306 lumber for the hall's pass line by d7; HALL_LUMBER_RATE.md in the project files). The mill
# saws a log in one step, but its sawyer walks to the yard's log piles and back to the yard's goods end for each load: about 2 x the
# mill's distance from the yard a load. Past by_hand.mill_max_m that is slower than sawing by hand at the yard bench, so the sawyer stays
# there until logs are laid at the mill (later). True when the mill stands within mill_max_m of the yard's goods end (no yard: true).
static func mill_near(town, t: Dictionary) -> bool:
	if not _mill_stands(t):
		return false

	var y: Dictionary = t.get("yard", {})

	if not y.has("half_l") or not town.has_method("_goods_spot"):
		return true

	var g: Vector3 = town._goods_spot(y, 0)
	var at: Array = t["sawmill"]["at"]
	return Vector2(g.x, g.z).distance_to(Vector2(float(at[0]), float(at[1]))) <= float(_cfg(town).get("mill_max_m", 100.0))


# Logs a sawyer carries a trip (by_hand.logs_a_trip): on the shoulder, two at most as a player (weights.json shoulder_logs_max).
static func logs_a_trip(town) -> int:
	return clampi(int(_cfg(town).get("logs_a_trip", 1)), 1, 2)


# Each hire check: a by-hand saw order moves to the mill once it stands. True when the town may hire its sawyer now: the mill stands,
# or (by_hand set) the yard is laid out and holds softwood logs.
static func tick(town, t: Dictionary) -> bool:
	if mill_near(town, t) or MillRun.far(town, t):   # a far mill with mill_run on: logs by sleigh, lumber by wagon (town_mill_run.gd)
		for job in t.get("jobs", []):
			if str(job.get("id", "")) == "%s_saw" % t["id"] and bool(job.get("by_hand", false)):   # the first sawyer; the others stay by hand
				job["at"] = t["sawmill"]["at"]
				job.erase("by_hand")
				job.erase("cuts")
				job.erase("go")
				town._log(t, "the sawyer moves to the sawmill")
				town._dirty = true

	if town._rows_of("sawyer").is_empty():
		return false

	var n: int = town._role_count(t, "sawyer")   # by_hand.sawyers sawyers by hand (each his own bench and saw); the first may go to the mill

	if n == 0 and (t.get("works", []) as Array).has("sawmill"):
		return true

	if _cfg(town).is_empty() or not (t.get("yard", {}) as Dictionary).has("half_l") or _softwood_pile(town, t) < 0:
		return false

	return n < int(_cfg(town).get("sawyers", 1)) or _by_need(town, t, n)


# More hand sawyers by need (coordinator 28 Dec 2026; HALL_FINISH_ESTIMATE.md in the project files: the hall shell about d25 with 3 sawyers,
# about d17 with 5): past by_hand.sawyers, up to by_hand.need.most and the staff rows, one a day, while the yard's softwood logs pile up
# (need.logs_a_sawyer for each sawyer hired) and the builds lack lumber (build_keep over the yard's lumber), and the funds stay above the
# spend floor for need.funds_days with his wage too, with a camp bed free. Thread picks: the numbers.
static func _by_need(town, t: Dictionary, n: int) -> bool:
	var nc: Dictionary = _cfg(town).get("need", {})
	var rows: Array = town._rows_of("sawyer")
	var today: int = town._day(town._now())

	if n >= mini(int(nc.get("most", 0)), rows.size()) or today <= int(t.get("saw_need_day", -1)) or town.growth == null or town._beds_free(t) <= 0:   # a free camp bed (Lane A 7873c876: full beds stopped the worker hires)
		return false

	var logs: int = preload("res://src/stream/town_softwood.gd").yard_softwood(town, t)
	var lack: int = preload("res://src/stream/town_store_master.gd").build_keep(town, t, "lumber") - town._yard_count(t, "lumber")
	var days: int = int(nc.get("funds_days", 3))

	if logs < int(nc.get("logs_a_sawyer", 10)) * n or lack <= 0 or int(t.get("funds_copper", 0)) < town.growth.spend_floor(t, days) + days * int(rows[n].get("wage_copper", 60)):
		return false

	t["saw_need_day"] = today
	town._log(t, "Tom: %d softwood logs wait in the yard and the builds lack %d lumber; he hires another sawyer" % [logs, lack])
	return true


# The pile slot of the first yard softwood log pile that holds a log, or -1 (no items, no piles, no softwood: Tom pays no sawyer to wait).
static func _softwood_pile(town, t: Dictionary) -> int:
	var y: Dictionary = t.get("yard", {})
	var order: Array = y.get("pile_order", [])

	if town.items == null or not town.items.has_method("crew_pile_count") or not ("table" in town.items) or town.items.table == null:
		return -1

	for k in order.size():
		if town.items.table.is_softwood_log(int(order[k])) and int(town.items.crew_pile_count(int(y.get("piles", {}).get(order[k], -1)), str(t["id"]))) > 0:
			return k

	return -1


# The saw order: at the mill when it stands, else by hand at the yard bench (beside the softwood log piles).
static func saw_job(town, t: Dictionary) -> Dictionary:
	var k: int = 1

	while _has_job(t, "%s_saw" % t["id"] if k == 1 else "%s_saw%d" % [t["id"], k]):
		k += 1

	var job: Dictionary = {"id": "%s_saw" % t["id"] if k == 1 else "%s_saw%d" % [t["id"], k], "kind": "saw", "name": "sawing" if k == 1 else "sawing %d" % k, "prio": 0, "after": []}

	if k == 1 and (mill_near(town, t) or MillRun.far(town, t)):
		job["at"] = t["sawmill"]["at"]
		return job

	var c: Dictionary = _cfg(town)
	var y: Dictionary = t["yard"]
	var dir: Vector2 = Vector2.from_angle(float(y["dir"]))
	var p: Vector2 = Vector2(float(y["x"]), float(y["z"])) + dir * (float(y["half_l"]) - float(c.get("bench_back_m", 10.0))) \
			+ dir.orthogonal() * (-float(y["half_w"]) + float(c.get("bench_side_m", 6.0)) + float(c.get("bench_gap_m", 4.0)) * float(k - 1))
	job["at"] = [snappedf(p.x, 0.1), snappedf(p.y, 0.1)]
	job["by_hand"] = true
	town._log(t, "Tom hires a sawyer: lumber by hand in the yard until the sawmill stands" if k == 1 else "Tom hires sawyer %d: lumber by hand at the next bench" % k)
	return job


static func _has_job(t: Dictionary, id: String) -> bool:
	for job in t.get("jobs", []):
		if str(job.get("id", "")) == id:
			return true

	return false


# The sawyer's saw (review #3121, coordinator picks: no tool from nothing; bought in person, NPC same rules): Tom buys one at a vendor's stall
# on his buy round (_sell_round's buy leg calls buy_round; town._at_stalls) with the town funds above the tools reserve (_buy_reserve):
# by_hand.saw (a copper saw) first, else the cheapest saw for sale he can pay for. Away from the stalls it puts a buy round on today
# (t.buy_due). None for sale, or no funds: no saw yet (saw_step asks again each by_hand.saw_try_h game hours). Returns rec.
static func give_saw(town, t: Dictionary, rec: Dictionary) -> Dictionary:
	if rec.is_empty() or (rec.get("tools", []) as Array).any(func(tool): return str(tool.get("class", "")) == "saw" and float(tool.get("uses", 0.0)) > 0.0) or town.trade == null:
		return rec

	if not bool(town._at_stalls):
		t["buy_due"] = town._day(town._now())   # Tom walks to the stalls for it (his buy round)
		t["buy_reserve"] = town._buy_reserve(t)
		return rec

	var want: String = str(_cfg(town).get("saw", "copper_saw"))
	var offers: Array = town.trade.town_tool_offers("saw")
	offers.sort_custom(func(a, b): return (str(a[1]) == want and str(b[1]) != want) or (str(a[1]) == want) == (str(b[1]) == want) and int(a[2]) < int(b[2]))
	var spare: int = int(t.get("funds_copper", 0)) - int(town._buy_reserve(t))

	for offer in offers:
		if int(offer[2]) > spare or not bool(town.trade.town_buy(str(offer[0]), str(offer[1]), int(offer[2]))):
			continue

		t["funds_copper"] = int(t.get("funds_copper", 0)) - int(offer[2])
		town._book(t, "buy", str(offer[1]), 1, str(offer[0]), -int(offer[2]))
		var tools: Array = (rec.get("tools", []) as Array).filter(func(tool): return str(tool.get("class", "")) != "saw")   # a worn-out saw is dropped
		tools.append({"id": str(offer[1]), "class": "saw", "uses": float(offer[3])})
		rec["tools"] = tools
		town._log(t, "Tom bought a %s from %s for the sawyer, %d copper; funds %d copper" % [str(offer[1]), str(offer[0]).capitalize(), int(offer[2]), int(t["funds_copper"])])
		return rec

	return rec


# At the vendors' stalls on Tom's buy round: a saw for each sawyer without one.
static func buy_round(town, t: Dictionary) -> void:
	for id in t.get("staff", []):
		if str(town.staff.get(str(id), {}).get("role", "")) == "sawyer":
			give_saw(town, t, town.staff[str(id)])


# The sawyer's saw with uses left, or {}.
static func _saw_of(town, job: Dictionary) -> Dictionary:
	for id in job.get("workers", []):
		for tool in town.staff.get(str(id), {}).get("tools", []):
			if str(tool.get("class", "")) == "saw" and float(tool.get("uses", 0.0)) > 0.0:
				return tool

	return {}


# Steps one log takes by hand with this saw: by_hand.steps_a_log is for a saw of saw_speed 1 (an Iron saw), a slower saw takes longer.
static func steps_a_log(town, saw_id: String) -> int:
	var speed: float = 1.0

	if town.items != null and "table" in town.items and town.items.table != null:
		speed = float(town.items.table.entry(saw_id).get("saw_speed", 1.0))

	return maxi(int(ceil(float(_cfg(town).get("steps_a_log", 5)) / maxf(speed, 0.1))), 1)


# One by-hand saw step (ServerTown._saw_step's by-hand branch; NPC same rules: no goods out of the air): to a softwood log pile for one
# log, back to the bench, the cuts (steps_a_log), then the lumber to the yard's goods end. No saw: he waits at the bench (logged once).
static func saw_step(town, t: Dictionary, job: Dictionary) -> bool:
	var y: Dictionary = t.get("yard", {})
	var go: Dictionary = job.get("go", {})
	job.erase("go")

	if str(go.get("to", "")) == "goods":
		if int(job.get("lumber", 0)) > 0:
			town._yard_goods(t, str(town.items.town_item_number("lumber")), int(job["lumber"]))
			job["lumber"] = 0
		if int(job.get("boards", 0)) > 0: town._yard_goods(t, str(town.items.town_item_number("hardwood_board")), int(job["boards"])); job["boards"] = 0

		_next_pile(town, t, job)
		town._dirty = true
		return false

	if str(go.get("to", "")) == "pile":
		var kind: String = str(go.get("kind", ""))

		job["log"] = int(town.items.crew_pile_take(int(y.get("piles", {}).get(kind, -1)), str(t["id"]), logs_a_trip(town))[1])   # one or two on the shoulder

		town._dirty = true
		return false

	if int(job.get("log", 0)) > 0:
		var saw: Dictionary = _saw_of(town, job)

		if saw.is_empty() and town._now() - float(job.get("saw_try_s", -1.0e9)) >= float(_cfg(town).get("saw_try_h", 2.0)) * 3600.0:
			job["saw_try_s"] = town._now()

			for id in job.get("workers", []):
				give_saw(town, t, town.staff.get(str(id), {}))   # none for sale or no funds on the last round: Tom walks to the stalls again

			saw = _saw_of(town, job)

		if saw.is_empty():
			if not bool(job.get("no_saw", false)):
				job["no_saw"] = true
				town._log(t, "the sawyer has no saw (none for sale, or no funds): he waits at the bench")

			return false

		job.erase("no_saw")
		job["cuts"] = int(job.get("cuts", 0)) + 1

		if int(job["cuts"]) < steps_a_log(town, str(saw.get("id", ""))):
			return false   # still cutting this log

		saw["uses"] = float(saw["uses"]) - 1.0
		job["cuts"] = 0
		job["log"] = int(job["log"]) - 1

		var made: int = int(town.cfg.get("works", {}).get("sawmill", {}).get("lumber_a_log", 6)) if not bool(job.get("hardwood", false)) else 0

		if made == 0:   # a hardwood log: Hardwood boards by hand (town_boards.gd)
			job["boards"] = int(job.get("boards", 0)) + Boards.saw(town, t, 1, "hardwood_board_by_hand")
		else:
			job["lumber"] = int(job.get("lumber", 0)) + made
			t["lumber_sawn"] = int(t.get("lumber_sawn", 0)) + made

		if made > 0 and (floori(float(t["lumber_sawn"]) / 60.0) > floori(float(int(t["lumber_sawn"]) - made) / 60.0) or int(t["lumber_sawn"]) == made):
			town._log(t, "the sawyer saws planks by hand: %d planks in all" % int(t["lumber_sawn"]))   # the first log, then every 60 planks

		if int(job["log"]) > 0:
			return false   # the next log he carried: sawn at the bench before the lumber goes

	if int(job.get("lumber", 0)) + int(job.get("boards", 0)) > 0 and y.has("half_l"):
		var g: Vector3 = town._goods_spot(y, 0)
		job["go"] = {"to": "goods", "at": [g.x, g.y, g.z]}
		town._dirty = true
	else:
		_next_pile(town, t, job)

	return false


# The next log: a hardwood one while the builds want boards (town_boards.gd), else softwood.
static func _next_pile(town, t: Dictionary, job: Dictionary) -> void:
	if not Boards.go_pile(town, t, job):
		go_pile(town, t, job)


# Sends the sawyer to the first yard pile of softwood logs that holds a log (Planks by hand takes a softwood log); none: no walk.
static func go_pile(town, t: Dictionary, job: Dictionary) -> void:
	var k: int = _softwood_pile(town, t)

	if k >= 0:
		var y: Dictionary = t["yard"]
		var p: Vector3 = town._pile_spot(y, k)
		job["go"] = {"to": "pile", "kind": str(y["pile_order"][k]), "at": [p.x, p.y, p.z]}
		job.erase("no_softwood")
		town._dirty = true
	elif not bool(job.get("no_softwood", false)):
		job["no_softwood"] = true   # once until a softwood log comes (Lane A 7873c876: the sawyer stood idle d5-d7 with 98 hardwood logs in the yard, no word)
		town._log(t, "the sawyer waits at the bench: no softwood log in the yard (pine, spruce or a plain log)")
		town._dirty = true
