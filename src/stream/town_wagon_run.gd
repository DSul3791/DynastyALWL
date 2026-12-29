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
# - Supplies by wagon (L2d, plan 3.4.5, fault F-e): supply_ask(), supply_step().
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
		_defs = got.get("structures", {}) if got is Dictionary else {}   # the rows sit under "structures" (Lane B 1b6d5df2: 1.6 from no row)

	var bp: String = str(town.cfg.get("works", {}).get("wagon", {}).get("bp", "small_wagon"))
	var row: Variant = _defs.get(bp, {})
	return (row as Dictionary).get("vehicle", {}) if row is Dictionary else {}


static func max_kg(town) -> float:
	var bp: String = str(town.cfg.get("works", {}).get("wagon", {}).get("bp", "small_wagon"))
	vehicle(town)
	var row: Variant = _defs.get(bp, {})
	return maxf(float((row as Dictionary).get("max_kg", 300.0)) if row is Dictionary else 300.0, 1.0)


# The order's load in kilograms: its cargo (item number -> count) and its supplies (L2d).
static func load_kg(town, job: Dictionary) -> float:
	var kg: float = 0.0

	for kind in job.get("cargo", {}):
		kg += float(job["cargo"][kind]) * town.items.crew_item_kg(town.items.town_item_id(int(kind)))

	kg += float((job.get("riders", []) as Array).size()) * float(_c(town).get("rider_kg", 70.0))   # riders (L2f): 70 kg a seat, the same pace rule

	var sup: Dictionary = job.get("supplies", {})

	if not sup.is_empty():
		kg += float(sup.get("n", 0)) * town.items.crew_item_kg(str(sup.get("item", "")))   # the supplies ride apart from the cargo, but weigh the same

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
				if job.get("leg_held", []) != to:   # once a leg (review #3145: a new leg while held is said again)
					town._log(t, "the carter keeps the wagon at its halt: the leg (%d m) would not end before the shift does" % int(here.distance_to(dest) * float(c.get("road_x", 1.3))))
					job["leg_held"] = to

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



# --- L2d: big build orders by wagon (plan 3.4.5, fault F-e; Dave 25 Dec 2026: "delivered if its a big order on a wagon by horse"). When the
# Store Master sends a build order's supplies by wagon (town_store_master.gd supply_mode "wagon"), the builders no longer carry the wagon's
# load themselves: the order asks the wagon (t.wagon_supplies), and the carter, empty at the yard, loads it (ServerTown._build_take: the
# order's stock, then the yard), drives it to the site at the wagon's pace and leg rule, and puts it in the order's load; the builders build
# from that. One good a trip, at most the wagon's max_kg (a 400-unit ask goes as several trips). The supplies ride in job.supplies, apart from
# the cargo, so the caravan and the yard unload do not see them. Not on its way within supply_wait_h game hours: the builders carry, as
# before, for the rest of that game day. ---

# The build order `bjob` wants `n` of `item` by wagon. True: the wagon brings it (asked now, waiting, or on its way): the builders wait. False:
# no wagon run, or the ask waited too long today: the builders fetch it by hand as before.
static func supply_ask(town, t: Dictionary, bjob: Dictionary, item: String, n: int) -> bool:
	if _c(town).is_empty() or not town._wagon_runs(t) or n <= 0 or int(bjob.get("supply_late_day", -1)) == town._day(town._now()):
		return false

	var id: String = str(bjob.get("id", ""))

	for j in t.get("jobs", []):
		var sup: Dictionary = j.get("supplies", {}) if str(j.get("kind", "")) == "wagon" else {}

		if str(sup.get("job", "")) == id and str(sup.get("item", "")) == item:
			return true   # on its way

	var q: Array = t.get("wagon_supplies", [])

	for r in q:
		if str(r["job"]) == id and str(r["item"]) == item:
			if town._now() - float(r["since"]) <= float(_c(town).get("supply_wait_h", 3.0)) * 3600.0:
				return true

			q.erase(r)
			bjob["supply_late_day"] = town._day(town._now())
			town._log(t, "the wagon did not come for %s's %s: the builders carry it today" % [str(bjob.get("name", "the building")), item])
			town._dirty = true
			return false

	var most: int = maxi(floori(max_kg(town) / maxf(town.items.crew_item_kg(item), 0.01)), 1)
	q.append({"job": id, "item": item, "n": mini(n, most), "since": town._now()})
	t["wagon_supplies"] = q
	town._log(t, "the Store Master asks the wagon for %d %s for %s" % [mini(n, most), item, str(bjob.get("name", "the building"))])
	town._dirty = true
	return true


static func _job_of(t: Dictionary, id: String) -> Dictionary:
	for j in t.get("jobs", []):
		if str(j.get("id", "")) == id:
			return j

	return {}


# One step of a supplies trip for the carter's wagon order `job` (the wagon at `cart`). {} when he has none and starts none (the drop-off
# run goes on); else his plan step.
static func supply_step(town, t: Dictionary, npc: Dictionary, job: Dictionary, cart: Vector3) -> Dictionary:
	if _c(town).is_empty():
		return {}

	var sup: Dictionary = job.get("supplies", {})

	if sup.is_empty():
		var q: Array = t.get("wagon_supplies", [])

		if q.is_empty() or not (job.get("cargo", {}) as Dictionary).is_empty() or bool(job.get("full", false)) or str(job.get("mill", "")) != "" or not _in_yard(town, t, Vector2(cart.x, cart.z)):
			return {}

		var r: Dictionary = q.pop_front()
		var src_job: Dictionary = _job_of(t, str(r["job"]))
		var got: int = 0
		var take: int = 1

		while got < int(r["n"]) and take > 0 and not src_job.is_empty() and str(src_job.get("state", "")) != "done":
			take = town._build_take(t, src_job, str(r["item"]), int(r["n"]) - got)   # each store in turn (review #3145: one store a call)
			got += take

		town._dirty = true

		if got <= 0:
			if not src_job.is_empty():
				src_job["supply_late_day"] = town._day(town._now())   # nothing to load: the builders carry it today (review #3145: no new 3 h wait)
				town._log(t, "the wagon found no %s for %s: the builders carry it today" % [str(r["item"]), str(src_job.get("name", "the building"))])

			return {}

		busy(job)   # a supplies trip: the wagon is not idle (review #3145)

		sup = {"job": str(r["job"]), "item": str(r["item"]), "n": got}
		job["supplies"] = sup
		town._log(t, "the carter loads %d %s for %s" % [got, str(r["item"]), str(src_job.get("name", "the building"))])

	var bjob: Dictionary = _job_of(t, str(sup["job"]))
	var back: bool = bjob.is_empty() or str(bjob.get("state", "")) == "done"
	var dest: Vector2 = town._yard_unload_spot(t["yard"]) if back else Vector2(float(bjob["at"][0]), float(bjob["at"][1]))
	var me: Vector3 = npc["pos"]

	if Vector2(dest.x - me.x, dest.y - me.z).length() > float(_c(town).get("site_reach_m", 5.0)):
		var run: Dictionary = drive(town, t, job, cart, dest)

		if run.has("wait"):
			return {"work": false}

		var wc: Dictionary = town.cfg.get("works", {}).get("wagon", {})
		var next: Vector3 = town._via_road(town.staff.get(str(npc["id"]), {}), npc, town._v3(run.get("to", dest)))
		var way: Vector2 = town._loop_way(town._wagon_loops(t), Vector2(me.x, me.z), Vector2(next.x, next.z), float(wc.get("loop_step_m", 8.0)))
		return {"goal": town._v3(way), "mps": float(run["mps"]), "lead": true}

	if back:
		town._yard_goods(t, str(town.items.town_item_number(str(sup["item"]))), int(sup["n"]))   # the order is gone: back on the yard's piles
	else:
		var held: Dictionary = bjob.get("load", {})
		held[str(sup["item"])] = int(held.get(str(sup["item"]), 0)) + int(sup["n"])
		bjob["load"] = held   # the builders build from the wagon's load (Dave 25 Dec 2026)
		town._log(t, "the wagon brought %d %s to %s" % [int(sup["n"]), str(sup["item"]), str(bjob.get("name", "the building"))])

	job.erase("supplies")
	town._dirty = true
	return {"work": true}


static func _in_yard(town, t: Dictionary, at: Vector2) -> bool:
	var y: Dictionary = t.get("yard", {})
	return y.has("x") and at.distance_to(Vector2(float(y["x"]), float(y["z"]))) <= maxf(float(y.get("half_l", 25.0)), float(y.get("half_w", 25.0))) + float(_c(town).get("halt_m", 10.0))


# Stone top-up (logistics L2e, plan 3.4.7): on its way home with room left, the wagon takes the roadside stone heaps it passes (t.stone_piles,
# Pax's rock stone beside the road: town_road_rocks._roadside) within topup_m of the wagon. Same rules as any load: the kg count in the pace.
# The carter fills it from the heap at once (shortcut: no stop for the loading time; a heap is 5 m beside the lane, as near as a drop-off spot).
static func top_up(town, t: Dictionary, job: Dictionary, cart: Vector3) -> void:
	if _c(town).is_empty() or not bool(job.get("full", false)):
		return

	var room: float = max_kg(town) - load_kg(town, job)
	var at: Vector2 = Vector2(cart.x, cart.z)
	var piles: Dictionary = t.get("stone_piles", {})

	for piece in piles:
		var mine: Dictionary = piles[piece]

		if room <= 0.0 or not mine.has("at") or at.distance_to(Vector2(float(mine["at"][0]), float(mine["at"][1]))) > float(_c(town).get("topup_m", 12.0)):
			continue

		for kind in mine:
			var kg: float = maxf(town.items.crew_item_kg(town.items.town_item_id(int(kind))), 0.01) if kind != "at" else 0.0

			if kind == "at" or room < kg:
				continue

			var got: int = int(town.items.crew_pile_take(int(mine[kind]), str(t["id"]), floori(room / kg))[1])

			if got <= 0:
				continue

			var cargo: Dictionary = job.get("cargo", {})
			cargo[str(kind)] = int(cargo.get(str(kind), 0)) + got
			job["cargo"] = cargo
			room -= float(got) * kg
			town._log(t, "the carter tops up the wagon with %d %s off the roadside heap" % [got, town.items.town_item_id(int(kind))])
			town._dirty = true


# Rider runs, part 1 (logistics L2f, plan 3.4.11; Dave 28 Dec 2026: the wagon takes the crew out in the morning and back at night). Seats:
# wagon_run.seats (4 on the small wagon). A rider's weight counts in the pace (load_kg). The wagon order is the town's "wagon" job.
static func wagon_job(t: Dictionary) -> Dictionary:
	for j in t.get("jobs", []):
		if str(j.get("kind", "")) == "wagon" and str(j.get("state", "")) != "done" and str(j.get("wkey", "wagon")) == "wagon":   # the first wagon (t.wagon) only: riders follow its pos (review #3145)
			return j

	return {}


# rec gets on the wagon: true when a seat is free (or he already rides).
static func board(town, t: Dictionary, rec: Dictionary) -> bool:
	var job: Dictionary = wagon_job(t)

	if _c(town).is_empty() or job.is_empty() or not town._wagon_runs(t):
		return false

	var riders: Array = job.get("riders", [])
	var id: String = str(rec["id"])

	if riders.has(id):
		return true

	if riders.size() >= int(_c(town).get("seats", 4)) or load_kg(town, job) + float(_c(town).get("rider_kg", 70.0)) > max_kg(town):
		return false

	riders.append(id)
	job["riders"] = riders
	rec["ride"] = str(job["id"])
	town._dirty = true
	return true


static func alight(town, t: Dictionary, rec: Dictionary) -> void:
	var job: Dictionary = wagon_job(t)

	if not job.is_empty():
		(job.get("riders", []) as Array).erase(str(rec["id"]))

	rec.erase("ride")
	town._dirty = true


# The rider's plan step: on the seat beside the wagon (wagon_run.seat_m), at the wagon's pace or the commute pace, the higher. {} when he does
# not ride (the wagon order is gone: he gets off). Shortcut: no seat pose; he moves with the wagon as one of its riders.
static func ride_step(town, t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	if not rec.has("ride"):
		return {}

	var job: Dictionary = wagon_job(t)

	if job.is_empty() or str(job["id"]) != str(rec["ride"]) or not (job.get("riders", []) as Array).has(str(rec["id"])) or not t.get("wagon", {}).has("pos"):
		alight(town, t, rec)
		return {}

	var p: Array = t["wagon"]["pos"]
	var k: int = (job["riders"] as Array).find(str(rec["id"]))
	var side: Vector2 = Vector2.from_angle(float(k) * PI * 0.5) * float(_c(town).get("seat_m", 1.0))
	var goal: Vector3 = Vector3(float(p[0]) + side.x, float(p[1]), float(p[2]) + side.y)
	var me: Vector3 = npc["pos"]
	var mps: float = maxf(pace(town, job), float(town.cfg.get("commute", {}).get("mps", 3.2)))

	if Vector2(goal.x - me.x, goal.z - me.z).length() <= float(_c(town).get("seat_reach_m", 1.5)):
		return {"work": false}   # seated: he rides on

	return {"goal": goal, "mps": mps}


# Rider runs, part 2: who rides (plan 3.4.11). Called on a staff member's plan answer `out` (ServerTown.plan, before the commute gait).
# A walker on a long walk (more than ride_min_m left) gets on when the wagon is within board_m of him and the wagon's next stop (its drop-off
# site out, the yard home) is within ride_near_m of his walk's end. A rider gets off once the wagon is within alight_m of his walk's end, or
# once it starts to pull away from it (alight_m past its nearest). The carter and the guards on a watched trip do not ride. Shortcut: the
# wagon does not wait for riders (plan 3.4.11 (a) and (c): it leaves with the crew on board first); a rider takes the trip it makes.
static func ride(town, t: Dictionary, rec: Dictionary, npc: Dictionary, out: Dictionary) -> void:
	if _c(town).is_empty() or rec.is_empty() or str(rec.get("role", "")) in ["carter", "guard"] or _drives(t, str(rec.get("id", ""))):
		return

	if rec.has("ride"):
		var to: Vector2 = Vector2(float(rec.get("ride_to", [0.0, 0.0])[0]), float(rec.get("ride_to", [0.0, 0.0])[1]))
		var wp: Array = t.get("wagon", {}).get("pos", [])
		var gap: float = to.distance_to(Vector2(float(wp[0]), float(wp[2]))) if wp.size() >= 3 else 0.0
		var best: float = minf(float(rec.get("ride_best", gap)), gap)
		rec["ride_best"] = best

		if rec.get("ride_at", []) != wp:
			rec["ride_at"] = wp.duplicate()
			rec["ride_still"] = town._now()   # the wagon moved: since when it stands

		var still: float = town._now() - float(rec.get("ride_still", town._now()))
		var on: Dictionary = wagon_job(t)
		var driven: bool = not on.is_empty() and not (on.get("workers", []) as Array).is_empty()

		if wp.size() < 3 or gap <= float(_c(town).get("alight_m", 20.0)) or gap > best + float(_c(town).get("alight_m", 20.0)) or not driven or still >= float(_c(town).get("still_s", 900.0)):   # also off when the wagon has no driver or stood still still_s game seconds (review #3145)
			alight(town, t, rec)

			for k in ["ride_to", "ride_best", "ride_still", "ride_at"]:
				rec.erase(k)

			return   # off: he walks the rest

		var step: Dictionary = ride_step(town, t, rec, npc)

		if not step.is_empty():
			out.clear()
			out.merge(step)
			out["lead"] = true   # the wagon's pace, not the commute gait (town_logistics.commute)

		return

	if not out.has("goal") or not t.get("wagon", {}).has("pos") or bool(out.get("upstairs", false)) or out.has("floor_y"):
		return

	var end: Vector2 = _walk_end(town, rec, out["goal"])
	var me: Vector2 = Vector2(npc["pos"].x, npc["pos"].z)
	var job: Dictionary = wagon_job(t)
	var stop: Vector2 = wagon_stop(town, t, job)
	var p: Array = t["wagon"]["pos"]

	if me.distance_to(end) <= float(_c(town).get("ride_min_m", 150.0)) or stop == Vector2.INF or stop.distance_to(end) > float(_c(town).get("ride_near_m", 60.0)):
		return

	if me.distance_to(Vector2(float(p[0]), float(p[2]))) > float(_c(town).get("board_m", 20.0)) or bool(job.get("full", false)) and t.has("caravan"):
		return

	if board(town, t, rec):
		rec["ride_to"] = [snappedf(end.x, 0.1), snappedf(end.y, 0.1)]
		town._log(t, "%s rides the wagon" % str(rec.get("name", rec["id"])))
		var step: Dictionary = ride_step(town, t, rec, npc)

		if not step.is_empty():
			out.clear()
			out.merge(step)
			out["lead"] = true


# Where the wagon order goes next: the yard (full) or its drop-off site; Vector2.INF none.
static func wagon_stop(town, t: Dictionary, job: Dictionary) -> Vector2:
	if job.is_empty():
		return Vector2.INF

	if bool(job.get("full", false)) and t.get("yard") is Dictionary:
		return town._yard_unload_spot(t["yard"])

	var d: Dictionary = town._drop_of(t, int(job.get("site", 0)))
	return Vector2(float(d["x"]), float(d["z"])) if not d.is_empty() else Vector2.INF


# The end of a walk: the road way's end when the goal is its next point (ServerTown._via_road), else the goal.
static func _walk_end(town, rec: Dictionary, goal: Vector3) -> Vector2:
	var way: Dictionary = town._ways.get(str(rec.get("id", "")), {})

	if not way.is_empty() and not (way["pts"] as Array).is_empty() and (way["pts"][0] as Vector2).distance_to(Vector2(goal.x, goal.z)) < 0.01:
		return way["to"]

	return Vector2(goal.x, goal.z)


# More wagons when the town runs short (logistics L4a, plan 3.7.1-3.7.3; Dave 28 Dec 2026: "if we keep running out of resources because the
# wagons arent moving enough resources then put another wagon on"). A short day: a builder, the smith or the sawyer waits for `item`, which the
# yard does not hold, while more than one wagon load of it (max_kg) lies on the done drop-off sites: the wagons, not the miners or loggers, are
# the cause. The far sawmill's lumber counts as goods at a loading site. Called where the wait starts; noted once a day (t.wagon_short,
# the last short_days_look days).
static func note_short(town, t: Dictionary, item: String) -> void:
	if _c(town).is_empty() or town.items == null:
		return

	var day: int = town._day(town._now())
	var days: Array = t.get("wagon_short", [])

	if days.has(day):
		return

	var kind: String = str(town.items.town_item_number(item))
	var held: int = 0

	for d in t.get("drops", []):
		if town._done(t, "%s_drop%d" % [t["id"], int(d["id"])]):
			held += int(d.get("held", {}).get(kind, 0))

	if item == "lumber" and str(t.get("sawmill", {}).get("state", "")) == "built":
		held += int(t["sawmill"].get("lumber", 0))   # the far sawmill's lumber waits for the wagon too (hall thread mill run: t.sawmill.lumber)

	if float(held) * town.items.crew_item_kg(item) <= max_kg(town):
		return   # not a wagon load out there: the diggers are short, not the wagons

	days.append(day)
	days = days.filter(func(x): return int(x) > day - int(_c(town).get("short_days_look", 3)))
	t["wagon_short"] = days
	town._log(t, "the town runs short of %s: %d lie at the drop-off sites, and the wagons have not brought them" % [item, held])
	town._dirty = true


# True after short_days (2) short days within the last short_days_look (3) days, today counted: the town wants one more wagon (L4b acts).
static func wants_wagon(town, t: Dictionary) -> bool:
	if _c(town).is_empty():
		return false

	var day: int = town._day(town._now())
	var n: int = 0

	for x in t.get("wagon_short", []):
		if int(x) > day - int(_c(town).get("short_days_look", 3)):
			n += 1

	return n >= int(_c(town).get("short_days", 2))


# More wagons, part 2 (logistics L4b, plan 3.7.2-3.7.4). The first wagon is t.wagon; each one more is t.wagon2, t.wagon3, ... (the same
# record: state, id, home, horse), with its own "wagon" order (its key in the order's "wkey") and its own carter.
static func extra_keys(t: Dictionary) -> Array:
	var out: Array = []
	var n: int = 2

	while t.has("wagon%d" % n):
		out.append("wagon%d" % n)
		n += 1

	return out


# The extra wagons that stand (built).
static func extra_built(t: Dictionary) -> int:
	return extra_keys(t).filter(func(k): return str(t[k].get("state", "")) == "built").size()


# Once a day at most: after 2 short days in 3 (wants_wagon), with every wagon built and driven, below wagon_run.most_wagons, and the funds
# above the spend floor holding the wagon's parts and its horse (more_copper) and more_days of a carter's wage: Pax plans one more wagon.
# Returns its key, "" none.
static func more_wagon(town, t: Dictionary) -> String:
	var c: Dictionary = _c(town)

	if c.is_empty() or not wants_wagon(town, t) or str(t.get("wagon", {}).get("state", "")) != "built" or int(t.get("more_wagon_day", -1)) == town._day(town._now()):
		return ""

	t["more_wagon_day"] = town._day(town._now())
	var keys: Array = extra_keys(t)

	if 1 + keys.size() >= int(c.get("most_wagons", 4)) or keys.any(func(k): return str(t[k].get("state", "")) != "built") or int(t.get("horses", 0)) < 1 + keys.size():
		return ""   # one at a time: the last one stands and has its horse first

	var wage: int = 30

	for row in town._rows_of("carter"):
		wage = int(row.get("wage_copper", wage))

	var need: int = int(c.get("more_copper", 837)) + int(c.get("more_days", 5)) * wage + town.growth.spend_floor(t, 3)

	if int(t.get("funds_copper", 0)) < need:
		return ""

	var key: String = "wagon%d" % (keys.size() + 2)
	t[key] = {"state": "site"}
	t.erase("wagon_short")
	town._log(t, "Pax: the town runs short because the wagons move too little; it builds one more wagon (%d in all)" % (keys.size() + 2))
	town._dirty = true
	return key


# The key of a built extra wagon with no order yet, its horse bought (one horse a wagon): it wants its carter. "" none.
static func carter_due(t: Dictionary) -> String:
	var keys: Array = extra_keys(t)

	for i in keys.size():
		if str(t[keys[i]].get("state", "")) != "built" or int(t.get("horses", 0)) < i + 2:
			continue

		var has: bool = false

		for j in t.get("jobs", []):
			if str(j.get("kind", "")) == "wagon" and str(j.get("wkey", "wagon")) == keys[i] and str(j.get("state", "")) != "done":
				has = true

		if not has:
			return keys[i]

	return ""


# An idle wagon parks (logistics L4c, plan 3.7.5): a wagon with no goods to haul (no drop-off site to fetch from, no cargo, no supplies) for
# idle_days game days parks at the yard: its carter puts its order down and does a worker's orders. It is not sold. Goods to haul again
# (a site to fetch from, supplies asked, the far sawmill's lumber up to its min_lumber): the order is claimable again and he drives it.
# Called where the wagon stands at home with nothing to fetch (ServerTown._drive).
static func note_idle(town, t: Dictionary, job: Dictionary) -> void:
	if _c(town).is_empty() or bool(job.get("idle_parked", false)) or not (job.get("cargo", {}) as Dictionary).is_empty() or job.has("supplies"):
		return

	var day: int = town._day(town._now())

	if not job.has("idle_since"):
		job["idle_since"] = day
		town._dirty = true
		return

	if day - int(job["idle_since"]) < int(_c(town).get("idle_days", 5)):
		return

	job["idle_parked"] = true   # its own key: "parked" is Tom's crew check (_claimable, _unpark; review #3147)
	var holders: Array = (job.get("workers", []) as Array).duplicate()
	var by: Array = holders.duplicate()

	for id in t.get("staff", []):   # every carter with no wagon to drive, not only the one on it now (review #3145: the relief driver parked it)
		if str(town.staff.get(str(id), {}).get("role", "")) == "carter" and not by.has(str(id)) and not _drives_other(t, job, str(id)):
			by.append(str(id))

	job["parked_by"] = by

	for id in holders:
		town._put_down(t, job, str(id), "the wagon parks at the yard: nothing to haul for %d days" % int(_c(town).get("idle_days", 5)))

	town._log(t, "%s parks at the yard: nothing to haul for %d days; its carter takes a worker's orders" % [str(job.get("name", "the wagon")), int(_c(town).get("idle_days", 5))])


# The wagon has goods to haul again (ServerTown._drive found a site): no longer idle or parked.
static func busy(job: Dictionary) -> void:
	job.erase("idle_since")
	job.erase("idle_parked")
	job.erase("parked_by")


# True while `job` is a parked wagon order with still nothing to haul: take_order passes it over.
static func parked_skip(town, t: Dictionary, job: Dictionary) -> bool:
	return str(job.get("kind", "")) == "wagon" and bool(job.get("idle_parked", false)) and not _haul_waits(town, t)


# True when rec is the carter of a parked wagon with still nothing to haul: he may take a worker's orders.
static func parked_carter(town, t: Dictionary, rec: Dictionary) -> bool:
	if str(rec.get("role", "")) != "carter":
		return false

	var key: String = "parked_carter:" + str(rec["id"])
	var memo: bool = "_board_memo" in town and bool(town.get("_in_take"))

	if memo and (town._board_memo as Dictionary).has(key):
		return bool(town._board_memo[key])   # once a take_order call, not once an order (review #3147)

	var out: bool = false

	for j in t.get("jobs", []):
		if parked_skip(town, t, j) and (j.get("parked_by", []) as Array).has(str(rec["id"])):
			out = true

	if memo:
		town._board_memo[key] = out

	return out


static func _haul_waits(town, t: Dictionary) -> bool:
	if not town._drop_to_fetch(t).is_empty() or not (t.get("wagon_supplies", []) as Array).is_empty():
		return true

	var mr: Dictionary = town.cfg.get("works", {}).get("sawmill", {}).get("mill_run", {})
	return not mr.is_empty() and int(t.get("sawmill", {}).get("lumber", 0)) >= int(mr.get("min_lumber", 60))


# The carter of a parked wagon on a worker's order when there are goods to haul again: he puts it down (take_order then gives him his wagon).
static func back_to_wagon(town, t: Dictionary, rec: Dictionary, job: Dictionary) -> bool:
	if str(rec.get("role", "")) != "carter" or str(job.get("kind", "")) == "wagon" or not (job.get("workers", []) as Array).has(str(rec["id"])) or parked_carter(town, t, rec):
		return false

	town._put_down(t, job, str(rec["id"]), "his wagon has goods to haul again")
	return true


static func _drives_other(t: Dictionary, job: Dictionary, id: String) -> bool:
	for j in t.get("jobs", []):
		if j != job and str(j.get("kind", "")) == "wagon" and str(j.get("state", "")) != "done" and (j.get("workers", []) as Array).has(id):
			return true

	return false


# True when rec holds a wagon order (its driver: the carter or the relief driver): he leads it and never rides it (review #3145).
static func _drives(t: Dictionary, id: String) -> bool:
	for j in t.get("jobs", []):
		if str(j.get("kind", "")) == "wagon" and str(j.get("state", "")) != "done" and (j.get("workers", []) as Array).has(id):
			return true

	return false


# The riders' kg on the order (ServerTown._wagon_load leaves room for them: review #3145, cargo plus riders at most the wagon's load).
static func rider_kg(town, job: Dictionary) -> float:
	return 0.0 if _c(town).is_empty() else float((job.get("riders", []) as Array).size()) * float(_c(town).get("rider_kg", 70.0))


# A town vehicle found again after a restart (ServerTown._vehicle_live): the stale id first, as before; but with more than one wagon, an
# item that stands nearer another wagon's last spot than this one's is that wagon's, so the nearest of the kind to this one's spot is taken
# instead (review #3147: two wagons could resolve to one).
static func refind(town, t: Dictionary, w: String, old: int, kind: String, near: Vector3, r: float) -> int:
	var live: int = town.items.crew_refind(old, kind, str(t["id"]), near, r, 1)

	if live < 0 or not w.begins_with("wagon") or extra_keys(t).is_empty():
		return live

	var at: Vector3 = town.items.crew_item_pos(live)
	var mine: float = Vector2(at.x - near.x, at.z - near.z).length()

	for k in ["wagon"] + extra_keys(t):
		var last: Array = t[k].get("pos", t[k].get("home", [])) if k != w and t.get(k) is Dictionary else []

		if last.size() >= 2 and Vector2(at.x - float(last[0]), at.z - float(last[last.size() - 1])).length() < mine - 1.0:
			return town.items.crew_refind(-1, kind, str(t["id"]), near, r, 1)   # not ours: the nearest to our own spot

	return live
