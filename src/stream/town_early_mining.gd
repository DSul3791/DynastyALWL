extends RefCounted
# The early mining crew (Dave 27 Dec 2026: "yes a mining crew can start anytime harvesting any rocks, stones or ores they can find before
# the mountain road is finished"). Before the harvest stage, Tom hires up to early_mining.miners miners once the yard is done (their goods go
# there), and Pax gives them one "mine" order a built River Rd piece, the town's end first: a miner mines the nearest rock within
# mining.reach_m of the piece, as a player mines, and carries the stone and ore to the yard. The copper ore makes the hall's and the inn's
# nails (HALL_INN_COST.md in the project files: about 400 ore). The Mountain Rd mining (plan_mining) still waits for the harvest stage.
# Static, no state of its own: t.early_mining {"day", "orders"} records the plan. Numbers are thread picks.


# True while the early crew may grow: the switch is on, the town is not yet at the harvest, its yard is done, and it has fewer than
# early_mining.miners miners. Plans the River Rd mine orders once, the first time it is true.
static func ready(town, t: Dictionary) -> bool:
	var ec: Dictionary = town.cfg.get("early_mining", {})

	if not bool(ec.get("on", false)) or not (town._road_stage(t) in ["plan", "fresh", "mountain"]) or not town._yard_done(t):
		return false

	if not t.has("early_mining") and plan(town, t) == 0:
		return false   # no River Rd yet: no early miner without orders (review)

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

	for k in mini(points.size() - 1, most):
		var job: Dictionary = {"id": "%s_freshmine%d" % [t["id"], k + 1], "kind": "mine", "name": "%s mining %d" % [str(road.get("name", "River Rd")), k + 1],
			"a": points[k], "b": points[k + 1], "n": 2, "prio": int(mc.get("prio", 600)) + k, "after": ["%s_fresh_%d" % [t["id"], k + 1], "%s_yard1" % t["id"]],
			"empty": 0, "pack": {}, "early": true}
		t["jobs"].append(job)
		town._order_ready(job)
		n += 1

	t["early_mining"] = {"day": town._day(town._now()), "orders": n}
	town._log(t, "Pax: an early mining crew along %s in %d pieces, before Mountain Rd is done (Dave 27 Dec 2026)" % [str(road.get("name", "River Rd")), n])
	town._dirty = true
	return n
