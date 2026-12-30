extends RefCounted

# Town logistics, slice L1a (plan /mnt/project-files/design/TOWN_LOGISTICS_PLAN.md v3.4, sections 3.1 and 3.3.8; Dave 28 Dec 2026: "how we are
# going to move all the workers from the town each day to the mining area and back to town").
# 1. Commute gait (plan 3.1.1, R-NPC-SAME-RULES): a town staff member walks between places at the player walk (terrain_client WALK_SPEED
#    3.2 m/s), not the old 1.6 m/s out and 1.3 m/s home. Only the old walk speeds (town.json commute.walk_mps) change, only when the walk's
#    end is more than commute.min_m away: moves round the work spot, stairs and floors keep their pace. A walk that leads a vehicle (the
#    carter's wagon: plan key "lead") or a gatherer who pulls the town handcart keeps its pace: the vehicle's pace rule is slice L2. A hauler
#    on a haul order drags the log sleigh at its pace (town_sleigh_run.gd, slice L3a).
#    Walking effort stays the player's walk (npc_exertion walk_effort): at work he keeps his medium pace (R-NPC-EXERTION).
# 2. Far-front camp days off (plan 3.3.8, fault F-a): the camp asks whether the worker's own next shift is a work day (his staggered week,
#    R-NPC-TOWN-DAYS-OFF), not the town's. The town is open every day with staggered days off, so the old check kept him at the camp for good.
# Plan picks, open to Dave.


# The plan answer `out` of a town staff member, its walk speed raised to the commute gait in place when it is a walk between places.
static func commute(town, rec: Dictionary, npc: Dictionary, out: Dictionary) -> void:
	var c: Dictionary = town.cfg.get("commute", {})

	if c.is_empty() or rec.is_empty() or not out.has("goal") or bool(out.get("upstairs", false)) or out.has("floor_y") or bool(out.get("lead", false)):
		return

	if preload("res://src/stream/town_sleigh_run.gd").drag(town, rec, npc, out):
		return   # a hauler drags the town log sleigh: its pace, not the commute (logistics plan L3a)

	if not _old_walk(float(out.get("mps", 1.1)), c.get("walk_mps", [1.3, 1.6])):
		return

	if str(rec.get("role", "")) in c.get("cart_roles", []) and (town.town_of(str(rec.get("town", ""))).get("works", []) as Array).has("handcart"):
		return   # the handcart follows him (town_gatherer _cart_follow): its pace, not the commute

	if walk_left(town, rec, npc, out["goal"]) <= float(c.get("min_m", 20.0)):
		return

	out["mps"] = float(c.get("mps", 3.2))


# The metres from the walker to the end of his walk: the road way's end (ServerTown._via_road) when the goal is its next road point, else the goal.
static func walk_left(town, rec: Dictionary, npc: Dictionary, goal: Vector3) -> float:
	var me: Vector2 = Vector2(npc["pos"].x, npc["pos"].z)
	var to: Vector2 = Vector2(goal.x, goal.z)
	var way: Dictionary = town._ways.get(str(rec.get("id", "")), {})

	if not way.is_empty() and not (way["pts"] as Array).is_empty() and (way["pts"][0] as Vector2).distance_to(to) < 0.01:
		return me.distance_to(way["pts"][0]) + (way["pts"][0] as Vector2).distance_to(way["to"])   # at least this far: the road way bends

	return me.distance_to(to)


# True when the worker with a far-front camp stays there tonight: his own next shift (tomorrow's after the shift, today's before it) is one
# of his work days (town_week.gd with his record). False: he walks home (the evening before his days off).
static func camp_tonight(town, t: Dictionary, rec: Dictionary) -> bool:
	var now: float = town._now()
	var hour: float = fposmod(now, town.DAY_S) / 3600.0
	var next_shift: float = now + (town.DAY_S if hour >= float(town.shift_hours(t)[0]) else 0.0)
	return town._work_day(next_shift, t, rec)


static func _old_walk(mps: float, walks: Array) -> bool:
	for w in walks:
		if absf(mps - float(w)) < 0.001:
			return true

	return false
