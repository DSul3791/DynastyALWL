extends RefCounted
# The harvest's orders are laid out when the harvest can start (coordinator 28 Dec 2026; thread "Speed up Mountain Rd building"). Lane A
# 7873c876: 122 log orders, 122 cart orders and 141 road log hauls stood open on the board for all 7 days, held by Dave's road order (River
# Rd, then Mountain Rd, then the harvest: server_town _waits_for_roads), while every NPC plan read the whole board (take_order; town tick p99
# 1.3 ms on d1, 11-14 ms on d7). Pax still plans the roads as before; at the end of the roads plan the road hauls not begun are taken off and
# the logging and the hauls wait (t.lay_later). When no River Rd or Mountain Rd piece is open, or no open piece can be worked (TownRoute.road_stuck,
# as _waits_for_roads lets the harvest work go then), the plan tick lays them out: Pax's logging along Mountain Rd (plan_logging) and a haul
# for each built main road piece (_road_hauls); the carting follows from the log orders (server_town plan_carting). While t.lay_later holds,
# _road_stage stays "mountain" so the harvest clock (_harvest_holds) starts only with its hauls on the board. A saved town (no t.lay_later)
# keeps its orders. town.json roads.harvest_orders_later false: the old way. Static, no state of its own.


# At the end of Pax's roads plan: hold the harvest's orders for later. Takes off the road hauls no one began.
static func defer(town, t: Dictionary) -> void:
	if not bool(town.cfg.get("roads", {}).get("harvest_orders_later", true)) or t.has("harvest_laid"):
		return

	t["lay_later"] = true
	t["jobs"] = (t.get("jobs", []) as Array).filter(func(j): return not (str(j.get("kind", "")) == "haul" and str(j.get("id", "")).ends_with("_haul")
			and str(j.get("state", "open")) in ["open", ""] and int(j.get("i", 0)) == 0 and (j.get("workers", []) as Array).is_empty()))
	town._dirty = true


# True while the harvest's orders wait (_road_hauls and _plan_logging_on lay none; _road_stage stays "mountain").
static func later(t: Dictionary) -> bool:
	return t.has("lay_later")


# Each plan tick: once the harvest can start, lays its orders out.
static func tick(town, t: Dictionary) -> void:
	if not t.has("lay_later") or t.has("roads_todo") or not ready(town, t):
		return

	t.erase("lay_later")
	t["harvest_laid"] = true
	town.plan_logging(t)
	town._road_hauls(t)
	town._dirty = true


# No River Rd or Mountain Rd piece open, or none of them can be worked now.
static func ready(town, t: Dictionary) -> bool:
	var open: Dictionary = town._open_roads(t)

	if open.has("fresh"):
		return preload("res://src/stream/town_route.gd").road_stuck(town, t, "fresh")

	if open.has("mountain") or open.has("quarry"):
		return preload("res://src/stream/town_route.gd").road_stuck(town, t, "mountain")

	return true
