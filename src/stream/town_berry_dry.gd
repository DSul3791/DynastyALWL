extends RefCounted
# The gatherer dries fruit for the reserve (winter savings W5, /mnt/project-files/design/WINTER_SAVINGS_PLAN.md 3.6; Dave 30 Dec 2026 21:46Z:
# "The town needs to establish the warehouse and use proper food storage practices to extend how long food instores last").
# - When: summer and autumn, on his forage order between trips, while the reserve is under its target (TownReserve) and the town's drying rack
#   (works drying_rack, by the butcher's shop) stands. One look an hour (berry_dry.look_h).
# - What: the first recipe of berry_dry.recipes (recipes.json, drying rack) whose product the yard holds under berry_dry.keep, from larder
#   members of its need group that do not keep by themselves (not a reserve food: fresh berries keep 6 days, dried 40). Only out of the
#   larder's kcal surplus (TownFood.surplus_kcal), so the staff never go short. Up to berry_dry.batch sets.
# - How, in person: he takes the fruit at the yard, walks to the rack, works craft_s x berry_dry.time_x game seconds a set, carries the
#   product back to the yard's goods piles. The reserve keeper then moves it into the reserve crates (TownReserve.keep).
# - A job takes at most berry_dry.job_most_s game seconds (walks included); past it, or with the rack gone, he carries the fruit back.
# Shortcuts: the rack is not reserved (the butcher's jerky may share it); a job left over a night goes on the next day. Thread picks, open to Dave.

const TownFood := preload("res://src/stream/town_food.gd")
const TownReserve := preload("res://src/stream/town_reserve.gd")
const RECIPES_PATH := "res://data/items/recipes.json"

static var _recipes: Dictionary = {}


static func _c(town) -> Dictionary:
	return town.cfg.get("berry_dry", {})


static func _recipe(key: String) -> Dictionary:
	if _recipes.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(RECIPES_PATH))
		_recipes = parsed.get("recipes", {"none": {}}) if typeof(parsed) == TYPE_DICTIONARY else {"none": {}}   # Lane B 854f7ce1: the rows sit under "recipes"

	var r: Dictionary = _recipes.get(key, {})
	return {} if bool(r.get("retired", false)) else r


# The rack's spot, INF when it does not stand.
static func rack(town, t: Dictionary) -> Vector3:
	var s: Dictionary = t.get("drying_rack", {})
	var at: Array = s.get("spot", s.get("at", []))
	return town._v3(Vector2(float(at[0]), float(at[1]))) if str(s.get("state", "")) == "built" and at.size() >= 2 else Vector3.INF


# The gatherer's drying step: {} when he has none (he forages as before).
static func plan(town, t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	if not t.has("yard"):
		return {}

	var job: Dictionary = rec.get("dry", {})

	if job.is_empty():
		var yard: Vector3 = town._goods_spot(t["yard"], 0)

		if not bool(_c(town).get("on", false)) or Vector2(yard.x - npc["pos"].x, yard.z - npc["pos"].z).length() > 1.5:
			return {}   # off, or not at the yard's goods piles: he takes the fruit there in person

		job = _start(town, t, rec)

		if job.is_empty():
			return {}

	if str(job["state"]) != "home" and (rack(town, t) == Vector3.INF or (not job.has("until") and town._now() >= float(job.get("from", town._now())) + float(_c(town).get("job_most_s", 14400.0)))):   # the limit only before he starts at the rack: a batch drying overnight goes on
		job["state"] = "home"   # the rack gone, or the job too long: he carries the fruit back
		job["out"] = job["took"]
		job.erase("until")
		town._dirty = true

	var at: Vector3 = rack(town, t) if str(job["state"]) != "home" else town._goods_spot(t["yard"], 0)

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 1.2:
		return {"goal": town._via_road(rec, npc, at), "mps": 1.6}

	if str(job["state"]) == "home":
		var out: Dictionary = job.get("out", {str(job["gives"]): int(job["n"])})
		_put(town, t, out)

		if not job.has("out"):
			town._log(t, "%s dried %d %s for the town's stores" % [str(rec.get("name", "")), int(job["n"]), str(job["gives"])])

		rec.erase("dry")
		town._dirty = true
		return {"work": true}

	if not job.has("until"):
		job["until"] = town._now() + float(job["craft_s"]) * float(_c(town).get("time_x", 60.0)) * float(job["sets"])
		town._dirty = true

	if town._now() >= float(job["until"]):
		job["state"] = "home"
		town._dirty = true

	return {"face": at, "work": true}


# A new job: the fruit taken at the yard (he stands there between trips), or {}.
static func _start(town, t: Dictionary, rec: Dictionary) -> Dictionary:
	var now: float = town._now()

	if now < float(rec.get("dry_look_s", -1.0)) or not ["summer", "autumn"].has(TownFood.season(town, t)) or rack(town, t) == Vector3.INF:
		return {}

	rec["dry_look_s"] = now + float(_c(town).get("look_h", 1.0)) * 3600.0

	if not (t.get("works", []) as Array).has("warehouse") or TownReserve.kcal(town, t) >= TownReserve.target_kcal(town, t):
		return {}

	var room: int = TownFood.surplus_kcal(town, t)

	for key in _c(town).get("recipes", []):
		var r: Dictionary = _recipe(str(key))

		if (r.get("needs", []) as Array).size() != 1 or (r.get("gives", []) as Array).size() < 2 or str(r.get("station", "")) != "drying_rack":
			continue

		if town._yard_count(t, str(r["gives"][0])) >= int(_c(town).get("keep", 40)):
			continue

		var need: int = maxi(int(r["needs"][0][1]), 1)
		var fresh: Array = (town.items.town_fills(str(r["needs"][0][0])) as Array).filter(func(id): return not TownReserve.is_food(town, str(id)))
		var have: int = 0
		var room_left: int = room

		for id in fresh:
			var k: int = mini(town._yard_count(t, str(id)), _fits(town, str(id), room_left))
			have += k
			room_left -= k * maxi(TownFood.kcal_of(town, str(id)), 0)

		var sets: int = mini(int(_c(town).get("batch", 4)), floori(float(have) / float(need)))

		if sets <= 0:
			continue

		var left: int = sets * need
		var took: Dictionary = {}

		for id in fresh:
			if left <= 0:
				break

			var k: int = town._yard_take(t, str(id), mini(left, _fits(town, str(id), room)))
			took[str(id)] = int(took.get(str(id), 0)) + k
			left -= k
			room -= k * TownFood.kcal_of(town, str(id))

		if left > 0:   # the yard changed under him: what he took goes back
			_put(town, t, took)
			return {}

		var job: Dictionary = {"state": "dry", "sets": sets, "gives": str(r["gives"][0]), "n": sets * int(r["gives"][1]), "craft_s": float(r.get("craft_s", 10.0)), "took": took, "from": now}
		rec["dry"] = job
		town._dirty = true
		return job

	return {}


# How many of a larder food fit in kcal `room` (none when there is no kcal keep, room -1; any number for a food with no kcal).
static func _fits(town, id: String, room: int) -> int:
	var k: int = TownFood.kcal_of(town, id)

	if room < 0:
		return 0

	return 1 << 30 if k <= 0 else floori(float(room) / float(k))


static func _put(town, t: Dictionary, goods: Dictionary) -> void:
	for id in goods:
		if int(goods[id]) > 0:
			town._yard_goods(t, str(town.items.town_item_number(str(id))), int(goods[id]))
