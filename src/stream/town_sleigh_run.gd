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

static var _defs: Dictionary = {}


static func _c(town) -> Dictionary:
	return town.cfg.get("sleigh_run", {})


static func _row(bp: String) -> Dictionary:
	if _defs.is_empty():
		var f := FileAccess.open(STRUCTURES, FileAccess.READ)
		var got: Variant = JSON.parse_string(f.get_as_text()) if f != null else null
		_defs = got.get("structures", {}) if got is Dictionary else {}

	var row: Variant = _defs.get(bp, {})
	return row if row is Dictionary else {}


# The town sleigh's blueprint: town.json hauling.sleigh (log_sleigh).
static func bp(town) -> String:
	return str(town.cfg.get("hauling", {}).get("sleigh", "log_sleigh"))


static func vehicle(town) -> Dictionary:
	return _row(bp(town)).get("vehicle", {})


static func max_kg(town) -> float:
	return maxf(float(_row(bp(town)).get("max_kg", 160.0)), 1.0)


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


# The sleigh's pace in m/s with the order's load, on `ground` ("" none) and a `rise` (metres up per metre ahead).
static func pace(town, rec: Dictionary, job: Dictionary, rise: float = 0.0, ground: String = "") -> float:
	var v: Dictionary = vehicle(town)
	var share: float = clampf(load_kg(town, job) / max_kg(town), 0.0, 1.0)
	var climb: float = ServerCarts.climb_factor(rise, v, power(town, rec), share)
	var rough: float = float(v.get("rough", {}).get(ground, 1.0)) if ground != "" else 1.0
	return maxf(float(v.get("speed_mps", 2.6)) * (1.0 - float(v.get("load_slow", 0.4)) * share) * climb * rough, 0.3)   # never stopped dead (as the player's cart)


# The haul order (kind "cart") that `rec` holds, or {}.
static func held(town, rec: Dictionary) -> Dictionary:
	if str(rec.get("role", "")) != "worker":
		return {}

	var id: String = str(rec.get("id", ""))

	for job in town.town_of(str(rec.get("town", ""))).get("jobs", []):
		if str(job.get("kind", "")) == "cart" and str(job.get("state", "")) != "done" and (job.get("workers", []) as Array).has(id):
			return job

	return {}


# The plan answer `out` of a hauler who drags the sleigh to or from the piles: its walk speed set to the sleigh's pace in place. True when
# it did (town_logistics.commute then keeps it).
static func drag(town, rec: Dictionary, npc: Dictionary, out: Dictionary) -> bool:
	if _c(town).is_empty() or not bool(_c(town).get("on", true)) or not out.has("goal") or town.items == null or vehicle(town).is_empty():
		return false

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
	job["pace"] = snappedf(float(out["mps"]), 0.01)
	return true
