extends RefCounted
# The early mining crew (Dave 27 Dec 2026: "yes a mining crew can start anytime harvesting any rocks, stones or ores they can find before
# the mountain road is finished"). Before the harvest stage, Tom hires up to early_mining.miners miners once the yard is done (their goods go
# there), and Pax gives them one "mine" order a built River Rd piece, the river end first: a miner mines the nearest rock within
# mining.reach_m of the piece, as a player mines, and carries the stone and ore to the yard. The copper ore makes the hall's and the inn's
# nails (HALL_INN_COST.md in the project files: about 400 ore). The Mountain Rd mining (plan_mining) still waits for the harvest stage.
# The river bank first (Lane A 5b93b701: 2 River Rd pieces gave stone and flint, no ore, and the hall's nails waited for Skritch's 4 copper ore
# a day): boulders.json ore_rocks lays copper and tin rocks along every river, within bank_reach_m of the water. Pax gives the crew
# early_mining.bank_pieces orders of bank_piece_m along the bank through River Rd's end (square to the way to t.places.fresh), the nearest first, then the
# River Rd pieces from the river end. Static, no state of its own: t.early_mining {"day", "orders", "bank"} records the plan. Numbers are
# thread picks.


# Tom may hire a miner (server_town _hire_due): with a miners' road (_mountain_road), at the harvest stage or later or while the early
# crew may grow; with no rock road (t.rock_none, TownRockSeek: no dry pile and water before the high ground) only the early crew, at any
# stage (review of the rock reach fix: the old gate hired no miner at all there).
static func hire_ok(town, t: Dictionary) -> bool:
	if t.has("rock_none"):
		return ready(town, t)

	return not town._mountain_road(t).is_empty() and (town._road_stage(t) in ["harvest", "town"] or ready(town, t))


# True while the early crew may grow: the switch is on, the town is not yet at the harvest (or has no rock road: rock_none), its yard is
# done, and it has fewer than
# early_mining.miners miners. Plans the River Rd mine orders once, the first time it is true.
static func ready(town, t: Dictionary) -> bool:
	var ec: Dictionary = town.cfg.get("early_mining", {})

	if not bool(ec.get("on", false)) or not (town._road_stage(t) in ["plan", "fresh", "mountain"] or t.has("rock_none")) or not town._yard_done(t):
		return false

	if not t.has("early_mining") and plan(town, t) == 0:
		return false   # no River Rd yet: no early miner without orders (review)

	if not (t["early_mining"] as Dictionary).has("bank"):
		plan_bank(town, t)   # a town planned before the bank orders gets them once

	return town._role_count(t, "miner") < int(ec.get("miners", 2))


# One mine order a River Rd piece (each after its piece and the yard), at the Mountain Rd mining's prio, at most early_mining.pieces.
static func plan(town, t: Dictionary) -> int:
	var road: Dictionary = town._fresh_road(t)
	var points: Array = road.get("points", [])
	var mc: Dictionary = town.cfg.get("mining", {})
	var most: int = int(town.cfg.get("early_mining", {}).get("pieces", 40))
	var n: int = 0

	if points.size() < 2:
		return 0   # no River Rd planned yet: Pax looks again on the next hire check

	var pieces: int = mini(points.size() - 1, most)

	for k in pieces:   # the river end first: its rocks lie nearest the water
		var job: Dictionary = {"id": "%s_freshmine%d" % [t["id"], k + 1], "kind": "mine", "name": "%s mining %d" % [str(road.get("name", "River Rd")), k + 1],
			"a": points[k], "b": points[k + 1], "n": 2, "prio": int(mc.get("prio", 600)) + pieces - 1 - k, "after": ["%s_fresh_%d" % [t["id"], k + 1], "%s_yard1" % t["id"]],
			"empty": 0, "pack": {}, "early": true}
		t["jobs"].append(job)
		town._order_ready(job)
		n += 1

	t["early_mining"] = {"day": town._day(town._now()), "orders": n}
	town._log(t, "Pax: an early mining crew along %s in %d pieces, before Mountain Rd is done (Dave 27 Dec 2026)" % [str(road.get("name", "River Rd")), n])
	plan_bank(town, t)
	town._dirty = true
	return n


# The bank orders: early_mining.bank_pieces pieces of bank_piece_m on the line square to the way from River Rd's end to the water spot (the road meets the water about
# square to the bank), through River Rd's end (bank_out_m nearer the water; the end is dry ground), out from it on both sides by turns, each after River Rd's last piece and the yard,
# ahead of the River Rd pieces. The miner mines the nearest rock within mining.reach_m of the piece, ore or stone, as on the road. How many it
# planned (0: no fresh water spot or no River Rd; t.early_mining.bank is set either way, so a town asks once).
static func plan_bank(town, t: Dictionary) -> int:
	var ec: Dictionary = town.cfg.get("early_mining", {})
	var mc: Dictionary = town.cfg.get("mining", {})
	var points: Array = town._fresh_road(t).get("points", [])
	var spot: Array = t.get("places", {}).get("fresh", [])
	var most: int = int(ec.get("bank_pieces", 8))
	var piece_m: float = float(ec.get("bank_piece_m", 40.0))
	t["early_mining"]["bank"] = 0

	if points.size() < 2 or spot.size() < 2 or most <= 0 or piece_m <= 0.0:
		return 0

	var spot_v: Vector2 = Vector2(float(spot[0]), float(spot[1]))
	var end: Vector2 = Vector2(float(points[-1][0]), float(points[-1][1]))
	var to_water: Vector2 = spot_v - end if spot_v.distance_to(end) >= 1.0 else end - Vector2(float(points[0][0]), float(points[0][1]))

	if to_water.length() < 0.001:
		return 0

	var along: Vector2 = Vector2(-to_water.y, to_water.x).normalized()
	var w: Vector2 = end + to_water.normalized() * float(ec.get("bank_out_m", 0.0))   # from River Rd's end (each piece end is moved to dry ground, _dry): Lane A 656d3011, a line bank_back_m before the deep water spot started in the river, and the miner never reached the piece's start (5 "no progress" call-backs)
	var last: String = "%s_fresh_%d" % [t["id"], points.size() - 1]

	for k in most:
		var side: float = 1.0 if k % 2 == 0 else -1.0
		var step: int = floori(k / 2.0)
		var a: Vector2 = _dry(town, w + along * side * piece_m * float(step), -to_water.normalized())
		var b: Vector2 = _dry(town, w + along * side * piece_m * float(step + 1), -to_water.normalized())
		var job: Dictionary = {"id": "%s_bankmine%d" % [t["id"], k + 1], "kind": "mine", "name": "the river bank mining %d" % (k + 1),
			"a": [a.x, a.y], "b": [b.x, b.y], "n": 2, "prio": int(mc.get("prio", 600)) - most + k, "after": [last, "%s_yard1" % t["id"]],
			"empty": 0, "pack": {}, "early": true}
		t["jobs"].append(job)
		town._order_ready(job)

	t["early_mining"]["bank"] = most
	t["early_mining"]["orders"] = int(t["early_mining"].get("orders", 0)) + most
	town._log(t, "Pax: the early mining crew starts on the river bank, %d pieces of %d m (copper and tin rocks lie by the water)" % [most, int(piece_m)])
	town._dirty = true
	return most


# A piece end on dry ground (review #3136: where the river bends, a point along the straight line lies in the water and the miner never
# reaches it): while p is wet, back toward the town in steps of 5 m, at most 8.
static func _dry(town, p: Vector2, back: Vector2) -> Vector2:
	var at: Vector2 = p

	for _i in 8:
		if not town._wet(at):
			return at

		at += back * 5.0

	return at
