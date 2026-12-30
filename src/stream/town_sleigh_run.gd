extends RefCounted

# Town logistics, slice L3a: the town log sleigh at the player vehicle pace (plan /mnt/project-files/design/TOWN_LOGISTICS_PLAN.md v3.5,
# section 3.5.3-3.5.6; fault F-c, R-NPC-SAME-RULES).
# - A hauler on a haul order (kind "cart") drags the town's Log sleigh. He moves at its pace, as a player who pulls one does
#   (server_carts._note_pace): the vehicle's speed_mps x (1 - load_slow x load share) x climb x ground. The load share is the logs on the
#   sleigh (the order's "load", item number -> count) in kilograms over the sleigh's max_kg. The climb uses his pull power (server_carts
#   pull_power: strength 40%, fitness 30%, Athleticism 30%), so a hauler who grows stronger climbs faster with a load.
# - Skid trail (plan 3.5.3): the sleigh runs on the soil beside the road, so its runners do not drag on the laid road ("path" 0.7 is not
#   applied). In snow the runners are faster (rough "snow" 1.35).
# - The commute gait (town_logistics.gd, 3.2 m/s) does not apply to him: the sleigh's pace does.
# - Exert practice (plan 3.5.6): town.json npc_skills.actions "cart" and "haul" -> "exert" (data only).
# shortcut: the sleigh is still not drawn on the ground (the logs move with the hauler); the pace is the sleigh's. A drawn sleigh is later work.
# Thread picks, open to Dave: none (all numbers are the player's: structures.json log_sleigh, server_carts POWER_SHARES).

const STRUCTURES := "res://data/items/structures.json"
const ServerCarts := preload("res://src/stream/server_carts.gd")
const NpcSkills := preload("res://src/stream/npc_skills.gd")
const DONKEY_BP := "horse_log_sleigh"   # a donkey sleigh (L3c): the player's Horse log sleigh, 12 logs

static var _defs: Dictionary = {}


static func _c(town) -> Dictionary:
	return town.cfg.get("sleigh_run", {})


static func _row(row_bp: String) -> Dictionary:
	if _defs.is_empty():
		var f := FileAccess.open(STRUCTURES, FileAccess.READ)
		var got: Variant = JSON.parse_string(f.get_as_text()) if f != null else null
		_defs = got.get("structures", {}) if got is Dictionary else {}

	var row: Variant = _defs.get(row_bp, {})
	return row if row is Dictionary else {}


# The town sleigh's blueprint: town.json hauling.sleigh (log_sleigh).
static func bp(town) -> String:
	return str(town.cfg.get("hauling", {}).get("sleigh", "log_sleigh"))


# The sleigh of haul order `job`: a donkey sleigh (job.donkey, L3c: horse_log_sleigh) or the town's Log sleigh.
static func vehicle(town, job: Dictionary = {}) -> Dictionary:
	return _row(DONKEY_BP if bool(job.get("donkey", false)) else bp(town)).get("vehicle", {})


static func max_kg(town, job: Dictionary = {}) -> float:
	return maxf(float(_row(DONKEY_BP if bool(job.get("donkey", false)) else bp(town)).get("max_kg", 160.0)), 1.0)


# The logs on the sleigh in kilograms: the haul order's load (item number -> count).
static func load_kg(town, job: Dictionary) -> float:
	var kg: float = 0.0

	for kind in job.get("load", {}):
		kg += float(job["load"][kind]) * town.items.crew_item_kg(town.items.town_item_id(int(kind)))

	return kg


# The hauler's pull power, 0.5 to 1.5, as a player's (server_carts.pull_power): his strength, fitness (rec attrs, 0 to 100) and Athleticism.
static func power(town, rec: Dictionary) -> float:
	var athletics: float = NpcSkills.level(town, rec, "athletics")   # first: an old record gets its attrs rolled here (npc_skills.records)
	var attrs: Dictionary = rec.get("attrs", {})
	var shares: Dictionary = ServerCarts.POWER_SHARES
	var score: float = float(shares["strength"]) * float(attrs.get("strength", 50.0)) + float(shares["fitness"]) * float(attrs.get("fitness", 50.0)) + float(shares["athletics"]) * athletics
	return 0.5 + clampf(score / 100.0, 0.0, 1.0)


# The sleigh's pace in m/s with the order's load (a donkey sleigh: the donkey pulls, the hauler leads it), on `ground` ("" none) and a `rise` (metres up per metre ahead).
static func pace(town, rec: Dictionary, job: Dictionary, rise: float = 0.0, ground: String = "") -> float:
	var v: Dictionary = vehicle(town, job)
	var share: float = clampf(load_kg(town, job) / max_kg(town, job), 0.0, 1.0)
	var climb: float = ServerCarts.climb_factor(rise, v, ServerCarts.BEAST_POWER if bool(job.get("donkey", false)) else power(town, rec), share)   # a donkey pulls at BEAST_POWER
	var rough: float = float(v.get("rough", {}).get(ground, 1.0)) if ground != "" else 1.0
	return maxf(float(v.get("speed_mps", 2.6)) * (1.0 - float(v.get("load_slow", 0.4)) * share) * climb * rough, 0.3)   # never stopped dead (as the player's cart)


# The haul order (kind "cart") that `rec` holds, or {}.
static func held(town, rec: Dictionary) -> Dictionary:
	if str(rec.get("role", "")) != "worker":
		return {}

	var job: Dictionary = town.order_of(rec)   # the town's holder memo (ServerTown.order_of)
	return job if str(job.get("kind", "")) == "cart" else {}


# The plan answer `out` of a hauler who drags the sleigh to or from the piles: its walk speed set to the sleigh's pace in place. True when
# it did (town_logistics.commute then keeps it).
static func drag(town, rec: Dictionary, npc: Dictionary, out: Dictionary) -> bool:
	if _c(town).is_empty() or not bool(_c(town).get("on", true)) or not out.has("goal") or town.items == null or vehicle(town).is_empty():
		return false

	if not is_equal_approx(float(out.get("mps", 0.0)), 1.6):
		return false   # only the walk to the order's spot (the piles, the yard, the loop): ServerTown's work walk at 1.6 (review 042ad032 #5)

	var job: Dictionary = held(town, rec)

	if job.is_empty():
		return false

	var here: Vector2 = Vector2(npc["pos"].x, npc["pos"].z)
	var to: Vector2 = Vector2(out["goal"].x, out["goal"].z)
	var rise: float = 0.0
	var ground: String = ""

	if here.distance_to(to) > 4.0 and "ground_height" in town and (town.ground_height as Callable).is_valid():
		var ahead: Vector2 = here + (to - here).normalized() * 4.0
		rise = (float(town.ground_height.call(ahead.x, ahead.y)) - float(town.ground_height.call(here.x, here.y))) / 4.0

	if "ground_material" in town.items and (town.items.ground_material as Callable).is_valid():
		ground = str(town.items.ground_material.call(here.x, here.y))

	out["mps"] = pace(town, rec, job, rise, ground)
	return true


# --- Slice L3b (plan 3.5.7): haul hands follow the roadside piles. Each game hour Tom looks at the logs on the roadside piles that a haul
# order still has to bring in. When they take more than one shift of work for the sleighs the town has, and all of them stand, he wants one
# more (hauling.sleighs is the start; sleigh_run.most the end): the workers make it as now (_make_sleigh), and one more worker takes a haul
# order (one hauler a sleigh). Only after the town's roads are done: until then the road crew keeps its hands (plan 3.5.7). The number never
# falls (a made sleigh stays).

# The sleighs the town wants now (ServerTown._make_sleigh and BuildOrder.sleigh_goods_due read it in place of hauling.sleighs).
static func want(town, t: Dictionary) -> int:
	var base: int = int(town.cfg.get("hauling", {}).get("sleighs", 1))
	var c: Dictionary = _c(town)

	if c.is_empty() or not bool(c.get("on", true)) or (int(c.get("most", 0)) <= base and (c.get("donkey", {}) as Dictionary).is_empty()):
		return base

	var hour: int = floori(town._now() / 3600.0)
	var memo: Array = t.get("sleigh_want", [])

	if memo.size() == 2 and int(memo[0]) == hour:
		return int(memo[1])

	var n: int = maxi(base, int(memo[1]) if memo.size() == 2 else base)
	var have: int = int(t.get("sleighs", 0))

	var behind: float = backlog_s(town, t) / maxf(capacity_s(town, t), 1.0)   # shifts of hauling the piles hold

	if have >= n and n < int(c.get("most", 0)) and town._roads_done(t) and behind > 1.0:
		n += 1
		town._log(t, "Tom: the roadside log piles hold more than a day of hauling; the workers make sleigh %d and one more worker hauls" % n)

	t["sleigh_want"] = [hour, n]
	town._dirty = true
	_donkey(town, t, behind)
	return n


# One shift in game seconds.
static func shift_s(town, t: Dictionary) -> float:
	var sh: Array = town.shift_hours(t)
	return maxf(float(sh[1]) - float(sh[0]), 1.0) * 3600.0


# The game seconds one sleigh needs to bring in every log on the roadside piles that a haul order still has to fetch: for each pile, its
# trips (hauling.load logs a trip) x (out empty + home full at the sleigh's flat pace, x 24 game seconds a real second, + sleigh_run.load_h).
static func backlog_s(town, t: Dictionary) -> float:
	if not (t.get("yard") is Dictionary) or not t["yard"].has("x") or town.items == null or vehicle(town).is_empty():
		return 0.0   # no yard laid out yet (test_town keeper sale: a yard Dictionary with no spot)

	var yard: Vector2 = Vector2(float(t["yard"]["x"]), float(t["yard"]["z"]))
	var trip_logs: int = maxi(int(town.cfg.get("hauling", {}).get("load", 7)), 1)
	var empty_mps: float = pace(town, {}, {})
	var load_s: float = float(_c(town).get("load_h", 0.3)) * 3600.0
	var open: Dictionary = {}
	var total: float = 0.0

	for j in t.get("jobs", []):
		if str(j.get("kind", "")) == "cart" and str(j.get("state", "")) != "done":
			open[str(j.get("src", ""))] = true

	for src in t.get("jobs", []):
		if str(src.get("kind", "")) != "log" or not open.has(str(src["id"])):
			continue

		for key in src.get("pile_order", []):
			var spot: Variant = src.get("spots", {}).get(key)

			if spot == null:
				continue

			var at: Vector2 = Vector2(float(spot[0]), float(spot[1]))
			var number: int = int(str(key).substr(1).split("_")[0])
			var id: int = town.items.crew_pile_find(int(src.get("piles", {}).get(key, -1)), Vector3(at.x, 0.0, at.y), number, str(t["id"]))
			var pile_n: int = town.items.crew_pile_count(id, str(t["id"])) if id >= 0 else 0

			if pile_n <= 0:
				continue

			var d: float = at.distance_to(yard)
			var full_mps: float = pace(town, {}, {"load": {str(number): trip_logs}})   # a full sleigh of this kind
			total += ceilf(float(pile_n) / float(trip_logs)) * ((d / empty_mps + d / full_mps) * 24.0 + load_s)

	return total


# The game seconds of hauling the town's sleighs do in one shift: a log sleigh one shift, a donkey sleigh one shift x its load over a log
# sleigh's (12 / 7).
static func capacity_s(town, t: Dictionary) -> float:
	var log_load: float = maxf(float(town.cfg.get("hauling", {}).get("load", 7)), 1.0)
	var log_sleighs: int = maxi(int(t.get("sleighs", 0)) - preload("res://src/stream/town_mill_run.gd").sleighs_held(town, t), 0)   # the far mill's sawyer drags one (review 042ad032 #4)
	return shift_s(town, t) * (float(log_sleighs) + float(donkey_sleighs(t)) * float(_row(DONKEY_BP).get("max_units", 12)) / log_load)


# --- Slice L3c (plan 3.5.8): donkeys. When the roadside logs stay above sleigh_run.donkey.behind shifts (2) of hauling for donkey.days (2)
# days in a row, and the funds hold donkey.funds (300) copper plus donkey.floor_days (3) of growth.spend_floor, Tom buys one donkey from a
# trader (Wren sells beast_donkey; from afar, as the mill's sleigh horse), and Pax lays a Horse log sleigh site in the yard (works
# donkey_sleigh, donkey_sleigh2, ...; blueprint horse_log_sleigh: 12 logs, built with a hammer like a player). It repeats, one donkey at a
# time, each after the last one's sleigh stands, never more donkeys than log sleighs (each donkey sleigh needs a worker to lead it).
# A hauler who takes a haul order while a donkey sleigh stands free takes it (cap(): 12 logs a trip, the donkey pulls: BEAST_POWER).
# shortcut: the donkey is a count (t.donkeys) and is not drawn, as the mill's sleigh horse; it eats nothing.


static func donkey_sleighs(t: Dictionary) -> int:
	var n: int = 0

	for k in t.keys():
		if str(k).begins_with("donkey_sleigh") and t[k] is Dictionary and str(t[k].get("state", "")) == "built":
			n += 1

	return n


# The sleighs a hauler can take: the log sleighs and the donkey sleighs (ServerTown.cart board reads it).
static func count(t: Dictionary) -> int:
	return int(t.get("sleighs", 0)) + donkey_sleighs(t)


# The logs a trip on this haul order (ServerTown._cart_step): 12 on a donkey sleigh, else hauling.load. An empty order with no donkey sleigh
# yet takes a free one (built, not held by another hauler on a haul).
static func cap(town, t: Dictionary, job: Dictionary) -> int:
	var log_cap: int = int(town.cfg.get("hauling", {}).get("load", 7))

	if (job.get("load", {}) as Dictionary).is_empty():   # an empty sleigh: decided again each time (review 042ad032 #1: a flag kept over a shift end)
		var had: bool = bool(job.get("donkey", false))
		job.erase("donkey")
		var held_n: int = 0

		for j in t.get("jobs", []):
			if j != job and bool(j.get("donkey", false)) and str(j.get("state", "")) != "done" and (not (j.get("workers", []) as Array).is_empty() or not (j.get("load", {}) as Dictionary).is_empty()):
				held_n += 1   # held: a hauler on it, or logs still on it

		if held_n < donkey_sleighs(t):
			job["donkey"] = true

		if had != bool(job.get("donkey", false)):
			town._dirty = true

	return int(_row(DONKEY_BP).get("max_units", 12)) if bool(job.get("donkey", false)) else log_cap


static func _donkey(town, t: Dictionary, behind: float) -> void:
	var dc: Dictionary = _c(town).get("donkey", {})

	if dc.is_empty() or not bool(dc.get("on", true)):
		return

	var today: int = town._day(town._now())
	var days: Array = (t.get("haul_behind", []) as Array).map(func(d): return int(d))   # a save gives them back as floats (review 042ad032 #3)

	if behind > float(dc.get("behind", 2.0)) and not days.has(today):
		days.append(today)

	t["haul_behind"] = days.filter(func(d): return int(d) > today - int(dc.get("days", 2)) - 1)   # the last few days only
	var donkeys: int = int(t.get("donkeys", 0))

	if donkeys > donkey_sleighs(t):
		for k in range(1, donkeys + 1):
			if str((t.get("donkey_sleigh" if k <= 1 else "donkey_sleigh%d" % k, {}) as Dictionary).get("state", "")) != "built":
				_lay(town, t, k)   # the first donkey's sleigh not standing: its site, one try a game hour
				return

		return

	for d in range(int(dc.get("days", 2))):
		if not (t["haul_behind"] as Array).has(today - d):
			return   # not behind every day of the last donkey.days

	if donkeys >= int(t.get("sleighs", 0)) or town.trade == null:
		return   # one worker leads each donkey sleigh: never more donkeys than log sleighs

	var floor_copper: int = int(dc.get("funds", 300)) + town.growth.spend_floor(t, int(dc.get("floor_days", 3)))

	for offer in town._outside_first(town.trade.town_item_offers(str(dc.get("item", "beast_donkey")))):
		if int(t.get("funds_copper", 0)) - int(offer[2]) < floor_copper or not bool(town.trade.town_buy(str(offer[0]), str(offer[1]), int(offer[2]), int(offer[3]))):
			continue

		t["funds_copper"] = int(t["funds_copper"]) - int(offer[2])
		town._book(t, "buy", str(offer[1]), int(offer[3]), str(offer[0]), -int(offer[2]))
		t["donkeys"] = donkeys + 1
		t["haul_behind"] = []
		town._dirty = true
		town._log(t, "Tom: the roadside logs stay behind; he bought a donkey for a horse log sleigh from %s for %d copper; funds %d copper" % [str(offer[0]).capitalize(), int(offer[2]), int(t["funds_copper"])])
		_lay(town, t, donkeys + 1)
		return


# Donkey `k`'s sleigh site (works key donkey_sleigh, donkey_sleigh2, ...; ServerTown._place_in_yard reads the works.donkey_sleigh row).
static func _lay(town, t: Dictionary, k: int) -> void:
	var w: String = "donkey_sleigh" if k <= 1 else "donkey_sleigh%d" % k

	if not t.has("yard") or town.items == null:
		return

	if not (t.get(w) is Dictionary):
		t[w] = {"state": "site"}
		town._dirty = true

	if str(t[w].get("state", "")) == "site" and town._day(town._now()) >= int(t[w].get("retry_day", 0)):
		town._place_in_yard(t, w)
		town._dirty = true
