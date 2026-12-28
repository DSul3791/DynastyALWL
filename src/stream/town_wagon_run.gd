extends RefCounted

# Town logistics, slice L2a: the town wagon at the player vehicle pace and the leg rule (plan /mnt/project-files/design/TOWN_LOGISTICS_PLAN.md
# v3.4, sections 3.4.1-3.4.2; faults F-d and F-b).
# - Pace (F-d, R-NPC-SAME-RULES): the wagon moves as a player's would (server_carts.gd): the vehicle's speed_mps x (1 - load_slow x load share)
#   x climb (ServerCarts.climb_factor) x ground (its rough table). The load share is the order's cargo kilograms over the wagon's max_kg: the
#   town load rides in the order, not in the wagon box. The carter leads at that pace; the wagon follows up to pace x step_s a step, so a far
#   wagon (stepped every 2 s) keeps up.
# - Leg rule (F-b, mine standards 11.3): the carter starts a leg from a halt (the yard or a done drop-off loop) only if he can reach its end
#   before the shift ends (the straight line x road_x, at the leg's flat pace). Else the wagon stays at the halt: it never stands on the road at
#   night. A leg started away from a halt (a restart mid-road) always goes on. The mill run (town_mill_run.gd) drives through drive() too:
#   one wagon scheduler, one pace and leg rule; the built sawmill is a halt.
# - Part legs (L2b, plan 3.4.3): a leg too long for today goes as far as the halt nearest its end that the wagon reaches before the shift ends
#   (and nearer the end than where it stands); it stays the night there and goes on next shift. None: it waits where it is. A watched trip
#   home (town_caravan.gd, t.caravan) never takes a part leg: a guard job never spans a night.
# - Relief driver (L2c, plan 3.4.9): relief().
# Thread picks, open to Dave: road_x, step_s, halt_m, mill_halt_m, via_reach_m.

const STRUCTURES := "res://data/items/structures.json"
static var _defs: Dictionary = {}


static func _c(town) -> Dictionary:
	return town.cfg.get("wagon_run", {})


# The town wagon's vehicle row (structures.json works.wagon.bp "vehicle"), {} none.
static func vehicle(town) -> Dictionary:
	if _defs.is_empty():
		var f := FileAccess.open(STRUCTURES, FileAccess.READ)
		var got: Variant = JSON.parse_string(f.get_as_text()) if f != null else null
		_defs = got if got is Dictionary else {}

	var bp: String = str(town.cfg.get("works", {}).get("wagon", {}).get("bp", "small_wagon"))
	var row: Variant = _defs.get(bp, {})
	return (row as Dictionary).get("vehicle", {}) if row is Dictionary else {}


static func max_kg(town) -> float:
	var bp: String = str(town.cfg.get("works", {}).get("wagon", {}).get("bp", "small_wagon"))
	vehicle(town)
	var row: Variant = _defs.get(bp, {})
	return maxf(float((row as Dictionary).get("max_kg", 300.0)) if row is Dictionary else 300.0, 1.0)


# The order's load in kilograms: its cargo (item number -> count).
static func load_kg(town, job: Dictionary) -> float:
	var kg: float = 0.0

	for kind in job.get("cargo", {}):
		kg += float(job["cargo"][kind]) * town.items.crew_item_kg(town.items.town_item_id(int(kind)))

	return kg


# The pace in m/s on flat ground of `ground` ("" none) with the order's load; with `rise` (metres up per metre ahead) the climb too.
static func pace(town, job: Dictionary, rise: float = 0.0, ground: String = "") -> float:
	var v: Dictionary = vehicle(town)

	if v.is_empty():
		return float(town.cfg.get("works", {}).get("wagon", {}).get("drive_mps", 1.6))

	var share: float = clampf(load_kg(town, job) / max_kg(town), 0.0, 1.0)
	var climb: float = preload("res://src/stream/server_carts.gd").climb_factor(rise, v, 1.0, share)
	var rough: float = float(v.get("rough", {}).get(ground, 1.0)) if ground != "" else 1.0
	return maxf(float(v.get("speed_mps", 2.8)) * (1.0 - float(v.get("load_slow", 0.4)) * share) * climb * rough, 0.3)   # never stopped dead (as the player's cart)


# True when `at` is a halt: within the yard, by the built sawmill (the mill run), or near a done drop-off loop.
static func at_halt(town, t: Dictionary, at: Vector2) -> bool:
	var y: Dictionary = t.get("yard", {})

	if y.has("x") and at.distance_to(Vector2(float(y["x"]), float(y["z"]))) <= maxf(float(y.get("half_l", 25.0)), float(y.get("half_w", 25.0))) + float(_c(town).get("halt_m", 10.0)):
		return true

	var mill: Dictionary = t.get("sawmill", {}) if t.get("sawmill") is Dictionary else {}

	if str(mill.get("state", "")) == "built" and (mill.get("at", []) as Array).size() >= 2 and at.distance_to(Vector2(float(mill["at"][0]), float(mill["at"][1]))) <= float(_c(town).get("mill_halt_m", 20.0)):
		return true   # the far sawmill (town_mill_run.gd): the wagon stands there while the logs are sawn

	for d in t.get("drops", []):
		if town._done(t, "%s_drop%d" % [t["id"], int(d["id"])]) and at.distance_to(Vector2(float(d["x"]), float(d["z"]))) <= 2.0 * float(d.get("r", 12.0)) + float(_c(town).get("halt_m", 10.0)):
			return true

	return false


# One step of the carter's drive toward `dest` (the wagon at `cart`): {"wait": true} when the leg must not start today (the wagon stays at its
# halt), else {"mps": the pace now}, with "to": the halt he drives to instead tonight (a part leg; the caller heads there). Notes the leg
# (job.leg_to, job.leg_via) and the pace (job.pace, the wagon's follow step: step_m).
static func drive(town, t: Dictionary, job: Dictionary, cart: Vector3, dest: Vector2) -> Dictionary:
	var c: Dictionary = _c(town)
	var here: Vector2 = Vector2(cart.x, cart.z)
	var to: Array = [snappedf(dest.x, 0.5), snappedf(dest.y, 0.5)]

	var via: Vector2 = dest

	if not c.is_empty() and job.has("leg_via"):
		via = Vector2(float(job["leg_via"][0]), float(job["leg_via"][1]))

		if here.distance_to(via) <= float(c.get("via_reach_m", 6.0)):
			job.erase("leg_via")   # at the halt for the night: tomorrow's leg from here is weighed again
			job.erase("leg_to")
			via = dest

	if not c.is_empty() and not job.has("leg_via") and job.get("leg_to", []) != to:
		if at_halt(town, t, here) and not fits_today(town, t, job, here, dest):
			var part: Vector2 = Vector2.INF if (bool(job.get("full", false)) and t.has("caravan")) else part_halt(town, t, job, here, dest)   # a watched trip home goes whole or waits (a guard job never spans a night)

			if part == Vector2.INF:
				if not bool(job.get("leg_held", false)):
					town._log(t, "the carter keeps the wagon at its halt: the leg (%d m) would not end before the shift does" % int(here.distance_to(dest) * float(c.get("road_x", 1.3))))
					job["leg_held"] = true

				return {"wait": true}

			job["leg_via"] = [snappedf(part.x, 0.1), snappedf(part.y, 0.1)]
			via = part
			town._log(t, "the carter drives the wagon as far as the halt at %d, %d tonight" % [int(part.x), int(part.y)])

		job["leg_to"] = to
		job.erase("leg_held")

	if c.is_empty():
		return {"mps": float(town.cfg.get("works", {}).get("wagon", {}).get("drive_mps", 1.6))}   # no wagon_run block: as before

	var rise: float = 0.0
	var ground: String = ""
	var ahead: Vector2 = here + (via - here).normalized() * 4.0

	if "ground_height" in town and (town.ground_height as Callable).is_valid() and here.distance_to(via) > 4.0:
		rise = (float(town.ground_height.call(ahead.x, ahead.y)) - float(town.ground_height.call(here.x, here.y))) / 4.0

	if town.items != null and "ground_material" in town.items and (town.items.ground_material as Callable).is_valid():
		ground = str(town.items.ground_material.call(cart.x, cart.z))

	var mps: float = pace(town, job, rise, ground)
	job["pace"] = snappedf(mps, 0.01)
	return {"mps": mps} if via == dest else {"mps": mps, "to": via}


# The wagon's follow step in metres: the pace x step_s (at least works.wagon.follow_step_m).
static func step_m(town, job: Dictionary) -> float:
	var wc: Dictionary = town.cfg.get("works", {}).get("wagon", {})
	var mps: float = float(job.get("pace", wc.get("drive_mps", 1.6))) if not _c(town).is_empty() else float(wc.get("drive_mps", 1.6))
	return maxf(float(wc.get("follow_step_m", 4.0)), mps * float(_c(town).get("step_s", 2.5)))


# True when a leg from `here` to `dest` ends before today's shift does, at the leg's flat pace on the road (straight line x road_x), in game
# seconds.
static func fits_today(town, t: Dictionary, job: Dictionary, here: Vector2, dest: Vector2) -> bool:
	var left_s: float = (float(town.shift_hours(t)[1]) - fposmod(town._now(), town.DAY_S) / 3600.0) * 3600.0
	var need_s: float = here.distance_to(dest) * float(_c(town).get("road_x", 1.3)) / pace(town, job) * preload("res://src/shared/game_clock.gd").RATIO   # m/s is real time; the clock runs RATIO times faster
	return need_s <= left_s


# The halts the wagon may stand at: the yard's middle, each done drop-off loop's middle, the built sawmill's spot.
static func halts(town, t: Dictionary) -> Array:
	var out: Array = []
	var y: Dictionary = t.get("yard", {})

	if y.has("x"):
		out.append(Vector2(float(y["x"]), float(y["z"])))

	var mill: Dictionary = t.get("sawmill", {}) if t.get("sawmill") is Dictionary else {}

	if str(mill.get("state", "")) == "built" and (mill.get("at", []) as Array).size() >= 2:
		out.append(Vector2(float(mill["at"][0]), float(mill["at"][1])))

	for d in t.get("drops", []):
		if town._done(t, "%s_drop%d" % [t["id"], int(d["id"])]):
			out.append(Vector2(float(d["x"]), float(d["z"])))

	return out


# A part leg's end: of the halts the wagon reaches from `here` before the shift ends, nearer `dest` than `here` by more than via_reach_m, the
# nearest to `dest`. Vector2.INF none.
static func part_halt(town, t: Dictionary, job: Dictionary, here: Vector2, dest: Vector2) -> Vector2:
	var best: Vector2 = Vector2.INF
	var best_d: float = here.distance_to(dest) - float(_c(town).get("via_reach_m", 6.0))

	for h in halts(town, t):
		var d: float = (h as Vector2).distance_to(dest)

		if d < best_d and fits_today(town, t, job, here, h):
			best_d = d
			best = h

	return best


# --- L2c: the relief driver (plan 3.4.9, R-NPC-JOB-SETS). On the carter's own day off (his staggered week, town_week.gd) the worker who works
# today with the next hire slot after his takes the wagon order; holding it, he drives by the carter's instruction set (ServerTown._drive, by
# the order's kind). The carter back at work: the order is his again (orders are put down at each shift's end). ---
static func relief(town, t: Dictionary, rec: Dictionary) -> bool:
	if _c(town).is_empty() or str(rec.get("role", "")) != "worker":
		return false

	var now: float = town._now()
	var carter: Dictionary = {}

	for id in t.get("staff", []):
		if str(town.staff.get(str(id), {}).get("role", "")) == "carter":
			carter = town.staff[str(id)]
			break

	if carter.is_empty() or town._work_day(now, t, carter):
		return false

	var best: String = ""
	var best_k: int = 1 << 30

	for id in t.get("staff", []):
		var r: Dictionary = town.staff.get(str(id), {})

		if str(r.get("role", "")) != "worker" or not town._work_day(now, t, r):
			continue

		var k: int = posmod(int(r.get("slot", 0)) - int(carter.get("slot", 0)), 1 << 16)

		if k < best_k:
			best_k = k
			best = str(id)

	return best == str(rec.get("id", ""))
