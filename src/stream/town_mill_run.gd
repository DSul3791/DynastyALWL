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
#    fits the shift (TOWN_LOGISTICS_PLAN.md 3.4.2: the wagon never stands on the road at night).
# The wagon's pace and leg rule are every wagon trip's (town_wagon_run.gd, logistics plan L2a: the built sawmill is a halt); the plan
# answers carry "lead" so the commute gait (town_logistics.gd L1a) leaves the carter at the wagon's pace.
# 3. The horse log sleigh (coordinator pick 28 Dec 2026; Dave 28 Dec: horses when they have a purpose): while the mill run is on, Tom buys
#    a horse for it on his buy round (the funds above the reserve, after the wagon's horse); the builders build a Horse log sleigh at a yard
#    site with a hammer (works.horse_sleigh; blueprints.json: 6 logs, 16 sticks, 12 twine; R-HAUL-SLEIGHS: 12 logs, a horse in front). Then
#    the mill's sawyer takes 12 logs a trip on it and leaves the log sleighs to the hauls.
# All of it waits for the wagon (ServerTown._wagon_runs: built, its horse, a carter): before that the far mill makes no lumber.
# shortcut: the mill's lumber is a count in t.sawmill.lumber, not a ground pile at the mill; the sleighs and the sleigh horse are not drawn.

const WagonRun := preload("res://src/stream/town_wagon_run.gd")


static func _cfg(town) -> Dictionary:
	return town.cfg.get("works", {}).get("sawmill", {}).get("mill_run", {})


# True when the mill stands farther than by_hand.mill_max_m from the yard's goods end and the run is on: logs by sleigh, lumber by wagon.
static func far(town, t: Dictionary) -> bool:
	if not bool(_cfg(town).get("on", false)) or not (t.get("works", []) as Array).has("sawmill") or not (t.get("sawmill", {}) as Dictionary).has("at"):
		return false

	var y: Dictionary = t.get("yard", {})

	if not y.has("half_l") or not town.has_method("_goods_spot") or (town.has_method("_wagon_runs") and not town._wagon_runs(t)):
		return false   # no wagon with its horse and carter yet: the sawyer stays at his bench, no lumber waits at the mill (review split32326a38)

	var g: Vector3 = town._goods_spot(y, 0)
	var at: Array = t["sawmill"]["at"]
	return Vector2(g.x, g.z).distance_to(Vector2(float(at[0]), float(at[1]))) > float(town.cfg.get("works", {}).get("sawmill", {}).get("by_hand", {}).get("mill_max_m", 100.0))


# Log sleighs the mill's sawyer holds: one while the mill is far, the town has 2 or more and no horse sleigh (ServerTown: fewer for the hauls).
static func sleighs_held(town, t: Dictionary) -> int:
	return 1 if far(town, t) and int(t.get("sleighs", 0)) >= 2 and not horse_sleigh(t) else 0


# True when the town's horse log sleigh runs: made, and its horse bought.
static func horse_sleigh(t: Dictionary) -> bool:
	return (t.get("works", []) as Array).has("horse_sleigh") and int(t.get("sleigh_horses", 0)) > 0


# Logs the mill's sawyer takes off a yard pile a trip: the horse sleigh's load (12) or a log sleigh's (7) to a far mill, else `shoulder`.
static func logs_a_trip(town, t: Dictionary, shoulder: int) -> int:
	if far(town, t) and horse_sleigh(t):
		return int(_hs(town).get("load", 12))

	return int(town.cfg.get("hauling", {}).get("load", 7)) if sleighs_held(town, t) > 0 else shoulder


static func _hs(town) -> Dictionary:
	return _cfg(town).get("horse_sleigh", {})


# True while the mill run wants its horse sleigh: the run is on (a far mill), horse_sleigh.on, and none made yet.
static func horse_due(town, t: Dictionary) -> bool:
	return bool(_hs(town).get("on", false)) and far(town, t) and not (t.get("works", []) as Array).has("horse_sleigh")


# Tom's buy round (StoreMaster.buy_trip, after the wagon's horse): the sleigh's horse, only from the funds above `reserve`. The sleigh's own
# goods come as any town build's (its yard site, BuildOrder.buy_now). 1 when he bought it.
static func buy(town, t: Dictionary, reserve: int) -> int:
	if town.trade == null or not horse_due(town, t) or int(t.get("sleigh_horses", 0)) > 0:
		return 0

	for offer in town._outside_first(town.trade.town_item_offers(str(_hs(town).get("horse", "beast_horse")))):
		if int(offer[2]) > int(t.get("funds_copper", 0)) - reserve or not bool(town.trade.town_buy(str(offer[0]), str(offer[1]), int(offer[2]), int(offer[3]))):
			continue

		t["funds_copper"] = int(t["funds_copper"]) - int(offer[2])
		town._book(t, "buy", str(offer[1]), int(offer[3]), str(offer[0]), -int(offer[2]))
		t["sleigh_horses"] = 1
		town._dirty = true
		town._log(t, "Tom bought a horse for the horse log sleigh to the sawmill from %s for %d copper; funds %d copper" % [str(offer[0]).capitalize(), int(offer[2]), int(t["funds_copper"])])
		return 1

	return 0


# Once its horse is bought, Pax lays the Horse log sleigh site in the yard (works.horse_sleigh, blueprint horse_log_sleigh: 6 logs, 16 sticks,
# 12 twine, hammer 1), one try a game hour; the builders build it like a player (Same rules 6, as the Log sleigh). True when it laid the site.
static func make(town, t: Dictionary) -> bool:
	if not horse_due(town, t) or int(t.get("sleigh_horses", 0)) < 1 or not t.has("yard"):
		return false

	var hour: int = floori(town._now() / 3600.0)

	if int(t.get("horse_sleigh_h", -1)) >= hour:
		return false

	t["horse_sleigh_h"] = hour

	if not (t.get("horse_sleigh") is Dictionary):
		t["horse_sleigh"] = {"state": "site"}
		town._dirty = true

	if str(t["horse_sleigh"].get("state", "")) == "site" and town._day(town._now()) >= int(t["horse_sleigh"].get("retry_day", 0)):
		town._place_in_yard(t, "horse_sleigh")
		town._dirty = true
		return true

	return false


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
static func drive(town, t: Dictionary, npc: Dictionary, job: Dictionary, cart: Vector3) -> Dictionary:
	if str(job.get("mill", "")) == "" and not _start(town, t, job, npc["pos"]):
		return {}

	var wc: Dictionary = town.cfg.get("works", {}).get("wagon", {})
	var me: Vector3 = npc["pos"]
	var home: bool = str(job["mill"]) == "home"
	var dest: Vector2 = town._yard_unload_spot(t["yard"]) if home else stand(town, t)

	if Vector2(dest.x - me.x, dest.y - me.z).length() > float(wc.get("reach_m", 2.5)):
		var run: Dictionary = WagonRun.drive(town, t, job, cart, dest)   # one pace and leg rule for every wagon trip (logistics plan L2a; the mill is a halt)

		if run.has("wait"):
			return {"work": false}

		var next: Vector3 = town._via_road(town.staff.get(str(npc["id"]), {}), npc, town._v3(run.get("to", dest)))   # tonight's halt on a part leg (review #3147)
		var way: Vector2 = town._loop_way(town._wagon_loops(t), Vector2(me.x, me.z), Vector2(next.x, next.z), float(wc.get("loop_step_m", 8.0)))
		return {"goal": town._v3(way), "mps": float(run["mps"]), "lead": true}

	if home:
		town._wagon_unload(t, job)   # the lumber on the yard's goods piles (a wagon load)
		job.erase("mill")
		return {"work": true}

	_load(town, t, job)
	return {"work": true}


# At the yard, the wagon empty: a mill trip starts when the mill holds min_lumber, no drop-off site waits (or the last trip was one), and
# no drop-off site waits (or the last trip was one). The leg rule is the wagon's (town_wagon_run.gd). True when it started.
static func _start(town, t: Dictionary, job: Dictionary, _me: Vector3) -> bool:
	if not far(town, t) or not (job.get("cargo", {}) as Dictionary).is_empty() or bool(job.get("full", false)) or job.has("site"):
		return false

	if not WagonRun._c(town).is_empty() and WagonRun.after_shift(town, t):
		return false   # the shift is over: the carter brings the wagon home, no new trip (Dave 29 Dec 2026)

	var c: Dictionary = _cfg(town)

	if int(t["sawmill"].get("lumber", 0)) < int(c.get("min_lumber", 60)):
		return false

	if not town._drop_to_fetch(t).is_empty() and bool(job.get("mill_last", false)):
		job["mill_last"] = false   # a drop-off site waits: this trip is the ore's, the next one the mill's
		return false

	job["mill"] = "out"
	job["mill_last"] = true
	WagonRun.busy(job)   # a mill trip: the wagon is not idle (review #3147)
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
