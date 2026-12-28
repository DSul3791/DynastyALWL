extends RefCounted

# The far sawmill's lumber (coordinator 28 Dec 2026: the sawmill's lumber must reach the hall; SAWMILL_RUN.md in the project files). Pax
# puts the sawmill at the water by River Rd's end, often 200-470 m from the yard. With two logs on the shoulder a trip the far mill was slower
# than a yard bench, so the sawyer stayed there (hand_saw.gd mill_near) and the mill made nothing. With mill_run on:
# 1. Logs go by sleigh (TOWN_LOGISTICS_PLAN.md Q3: logs by sleigh only, not on the small wagon): the mill's sawyer drags one of the town's
#    log sleighs, hauling.load softwood logs a trip from the yard's piles to the mill, while the town has 2 or more (one stays for the
#    hauls). He saws them at the mill (the sawmill's work, lumber_a_log each) and lays the lumber at the mill (t.sawmill.lumber).
# 2. Lumber goes by wagon (a log sleigh takes logs only, R-HAUL-SLEIGHS): the carter drives to the mill empty, loads the lumber up to the
#    wagon's load_kg and drives it home to the yard's goods piles: empty on arrival, full on leaving (Dave 21 Dec 2026). A mill trip starts
#    when the mill holds min_lumber and no drop-off site waits, or every other trip when one does, and only when the trip there and back
#    fits the shift (TOWN_LOGISTICS_PLAN.md 3.4.2: the wagon never stands on the road at night; the mill is no halt).
# The wagon's pace and follow step stay the drop-off run's (works.wagon.drive_mps) until logistics slice L2 sets the vehicle pace; the plan
# answers carry "lead" so the commute gait (town_logistics.gd L1a) leaves the carter at the wagon's pace.
# shortcut: the mill's lumber is a count in t.sawmill.lumber, not a ground pile at the mill.

static func _cfg(town) -> Dictionary:
	return town.cfg.get("works", {}).get("sawmill", {}).get("mill_run", {})


# True when the mill stands farther than by_hand.mill_max_m from the yard's goods end and the run is on: logs by sleigh, lumber by wagon.
static func far(town, t: Dictionary) -> bool:
	if not bool(_cfg(town).get("on", false)) or not (t.get("works", []) as Array).has("sawmill") or not (t.get("sawmill", {}) as Dictionary).has("at"):
		return false

	var y: Dictionary = t.get("yard", {})

	if not y.has("half_l") or not town.has_method("_goods_spot"):
		return false

	var g: Vector3 = town._goods_spot(y, 0)
	var at: Array = t["sawmill"]["at"]
	return Vector2(g.x, g.z).distance_to(Vector2(float(at[0]), float(at[1]))) > float(town.cfg.get("works", {}).get("sawmill", {}).get("by_hand", {}).get("mill_max_m", 100.0))


# Sleighs the mill's sawyer holds: one while the mill is far and the town has 2 or more (ServerTown: fewer for the haul orders).
static func sleighs_held(town, t: Dictionary) -> int:
	return 1 if far(town, t) and int(t.get("sleighs", 0)) >= 2 else 0


# Logs the mill's sawyer takes off a yard pile a trip: a sleigh load to a far mill, else `shoulder` (hand_saw.gd logs_a_trip).
static func logs_a_trip(town, t: Dictionary, shoulder: int) -> int:
	return int(town.cfg.get("hauling", {}).get("load", 7)) if sleighs_held(town, t) > 0 else shoulder


# At a far mill: the sawn lumber is laid at the mill for the wagon. True when it took the lumber (the sawyer goes back for logs).
static func store(town, t: Dictionary, job: Dictionary) -> bool:
	if not far(town, t) or int(job.get("lumber", 0)) <= 0:
		return false

	t["sawmill"]["lumber"] = int(t["sawmill"].get("lumber", 0)) + int(job["lumber"])
	t["mill_sawn"] = int(t.get("mill_sawn", 0)) + int(job["lumber"])
	job["lumber"] = 0
	town._dirty = true
	return true


# Where the wagon stands at the mill: stand_m from the mill's spot toward the yard (dry ground, not in the wheel's water).
static func stand(town, t: Dictionary) -> Vector2:
	var at: Array = t["sawmill"]["at"]
	var m: Vector2 = Vector2(float(at[0]), float(at[1]))
	var y: Dictionary = t.get("yard", {})
	var home: Vector2 = Vector2(float(y.get("x", m.x)), float(y.get("z", m.y)))
	return m + (home - m).normalized() * float(_cfg(town).get("stand_m", 6.0)) if home.distance_to(m) > 1.0 else m


# The carter's mill trip (job.mill: "out" empty, "home" with lumber). {} when he is not on one and starts none (the drop-off run goes on);
# else his plan step ({"goal", "mps", "lead"} on the road, {"work"} at a stop).
static func drive(town, t: Dictionary, npc: Dictionary, job: Dictionary) -> Dictionary:
	if str(job.get("mill", "")) == "" and not _start(town, t, job, npc["pos"]):
		return {}

	var wc: Dictionary = town.cfg.get("works", {}).get("wagon", {})
	var me: Vector3 = npc["pos"]
	var home: bool = str(job["mill"]) == "home"
	var dest: Vector2 = town._yard_unload_spot(t["yard"]) if home else stand(town, t)

	if Vector2(dest.x - me.x, dest.y - me.z).length() > float(wc.get("reach_m", 2.5)):
		var next: Vector3 = town._via_road(town.staff.get(str(npc["id"]), {}), npc, town._v3(dest))
		var way: Vector2 = town._loop_way(town._wagon_loops(t), Vector2(me.x, me.z), Vector2(next.x, next.z), float(wc.get("loop_step_m", 8.0)))
		return {"goal": town._v3(way), "mps": float(wc.get("drive_mps", 1.6)), "lead": true}

	if home:
		town._wagon_unload(t, job)   # the lumber on the yard's goods piles (a wagon load)
		job.erase("mill")
		return {"work": true}

	_load(town, t, job)
	return {"work": true}


# At the yard, the wagon empty: a mill trip starts when the mill holds min_lumber, no drop-off site waits (or the last trip was one), and
# the trip there and back (at drive_mps, plus load_h) ends before the shift does. True when it started.
static func _start(town, t: Dictionary, job: Dictionary, me: Vector3) -> bool:
	if not far(town, t) or not (job.get("cargo", {}) as Dictionary).is_empty() or bool(job.get("full", false)) or job.has("site"):
		return false

	var c: Dictionary = _cfg(town)

	if int(t["sawmill"].get("lumber", 0)) < int(c.get("min_lumber", 60)):
		return false

	if not town._drop_to_fetch(t).is_empty() and bool(job.get("mill_last", false)):
		job["mill_last"] = false   # a drop-off site waits: this trip is the ore's, the next one the mill's
		return false

	var trip_s: float = 2.0 * Vector2(me.x, me.z).distance_to(stand(town, t)) / maxf(float(town.cfg.get("works", {}).get("wagon", {}).get("drive_mps", 1.6)), 0.1) \
			* float(c.get("game_s_a_s", 24.0)) + float(c.get("load_h", 0.5)) * 3600.0
	var hour: float = fposmod(town._now(), town.DAY_S) / 3600.0

	if hour + trip_s / 3600.0 > float(town.shift_hours(t)[1]):
		return false   # it would stand on the road after the shift: tomorrow

	job["mill"] = "out"
	job["mill_last"] = true
	town._dirty = true
	town._log(t, "the carter drives to the sawmill for %d lumber" % int(t["sawmill"]["lumber"]))
	return true


# At the mill: the lumber onto the wagon, up to load_kg; then home.
static func _load(town, t: Dictionary, job: Dictionary) -> void:
	var kind: String = str(town.items.town_item_number("lumber"))
	var kg: float = maxf(float(town.items.crew_item_kg("lumber")), 0.1)
	var n: int = mini(int(t["sawmill"].get("lumber", 0)), floori(float(town.cfg.get("works", {}).get("wagon", {}).get("load_kg", 300.0)) / kg))
	t["sawmill"]["lumber"] = int(t["sawmill"].get("lumber", 0)) - n
	var cargo: Dictionary = job.get("cargo", {})

	if n > 0:
		cargo[kind] = int(cargo.get(kind, 0)) + n

	job["cargo"] = cargo
	job["mill"] = "home"
	town._dirty = true
	town._log(t, "the carter leaves the sawmill with %d lumber (%d sawn at the mill in all)" % [n, int(t.get("mill_sawn", 0))])
