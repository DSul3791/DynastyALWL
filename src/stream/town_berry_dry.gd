extends RefCounted
# The gatherer dries forage for the reserve (winter savings W5, /mnt/project-files/design/WINTER_SAVINGS_PLAN.md 3.6; Dave 30 Dec 2026 21:46Z:
# "The town needs to establish the warehouse and use proper food storage practices to extend how long food instores last").
# Drying rack plan (31 Dec 2026, Dave: the rack is a store, no menu): he puts the fresh food on the rack's store; it dries there by itself.
# - When: summer and autumn, on his forage order between trips, while the reserve is under its target (TownReserve) and the town's drying rack
#   (works drying_rack, by the butcher's shop) stands. One look an hour (berry_dry.look_h).
# - What: for each raw id or group of berry_dry.dries (data/items/drying.json rows) whose dried item the yard holds under berry_dry.keep, the
#   larder members that do not keep by themselves (not a reserve food), in whole drying batches (drying.json need), up to berry_dry.carry
#   items. Only out of the larder's kcal surplus (TownFood.surplus_kcal), so the staff never go short.
# - How, in person: he takes the food at the yard, walks to the rack, takes off what has dried (only the dried items of his rows), puts the
#   fresh food on (server_items.crew_dry_put: the rack's weight and batch rules, the drying clock), and carries the dried food and anything the
#   full rack did not take back to the yard's goods piles. A trip only to take dried food off goes when the rack holds some.
# - A job takes at most berry_dry.job_most_s game seconds (walks included); past it, or with the rack gone, he carries the food back.
# Shortcuts: the rack is not reserved (the butcher's jerky shares it). Thread picks, open to Dave.

const TownFood := preload("res://src/stream/town_food.gd")
const TownReserve := preload("res://src/stream/town_reserve.gd")
const DryingRack := preload("res://src/shared/drying_rack.gd")


static func _c(town) -> Dictionary:
	return town.cfg.get("berry_dry", {})


# The rack's spot, INF when it does not stand.
static func rack(town, t: Dictionary) -> Vector3:
	var s: Dictionary = t.get("drying_rack", {})
	var at: Array = s.get("spot", s.get("at", []))
	return town._v3(Vector2(float(at[0]), float(at[1]))) if str(s.get("state", "")) == "built" and at.size() >= 2 else Vector3.INF


# The rack's built store id, -1 when none.
static func rack_id(t: Dictionary) -> int:
	return int(t.get("drying_rack", {}).get("id", -1))


# The dried items of berry_dry.dries (drying.json rows), each once.
static func dried_items(town) -> Array:
	var out: Array = []

	for key in _c(town).get("dries", []):
		var into: String = str(DryingRack.data().get("rows", {}).get(str(key), {}).get("into", ""))

		if into != "" and not out.has(into):
			out.append(into)

	return out


# The gatherer's drying step: {} when he has none (he forages as before).
static func plan(town, t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	if not t.has("yard"):
		return {}

	var job: Dictionary = rec.get("dry", {})

	if job.is_empty():
		var yard: Vector3 = town._goods_spot(t["yard"], 0)

		if not bool(_c(town).get("on", false)) or Vector2(yard.x - npc["pos"].x, yard.z - npc["pos"].z).length() > 1.5:
			return {}   # off, or not at the yard's goods piles: he takes the food there in person

		job = _start(town, t, rec)

		if job.is_empty():
			return {}

	if str(job["state"]) != "home" and (rack(town, t) == Vector3.INF or rack_id(t) < 0 or town._now() >= float(job.get("from", town._now())) + float(_c(town).get("job_most_s", 14400.0))):
		job["state"] = "home"   # the rack gone, or the job too long: he carries the food back
		job["out"] = job["took"]
		town._dirty = true

	var at: Vector3 = rack(town, t) if str(job["state"]) != "home" else town._goods_spot(t["yard"], 0)

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 1.2:
		return {"goal": town._via_road(rec, npc, at), "mps": 1.6}

	if str(job["state"]) == "home":
		var out: Dictionary = job.get("out", {str(job["gives"]): int(job.get("n", 0))} if job.has("gives") else {})   # a job saved by the old recipe build: its product
		_put(town, t, out)
		var dried: int = 0

		for into in dried_items(town):
			dried += int(out.get(into, 0))

		if dried > 0:
			town._log(t, "%s brought %d dried food from the drying rack for the town's stores" % [str(rec.get("name", "")), dried])

		rec.erase("dry")
		town._dirty = true
		return {"work": true}

	var id: int = rack_id(t)
	var out2: Dictionary = {}

	for into in dried_items(town):   # what has dried: off the rack, for the yard
		var got: int = int(town.items.crew_store_take(id, str(into), 1 << 20))

		if got > 0:
			out2[str(into)] = got

	town.items.crew_store_take(id, "rotten_food", 1 << 20)   # food that rotted on the rack goes out, so it never fills the rack for good   # shortcut: thrown away, not carried to a midden

	var took: Dictionary = job.get("took", {})
	var put_on: int = 0

	for item in took:
		var n: int = int(took[item])
		var put: int = int(town.items.crew_dry_put(id, str(item), n)) if n > 0 else 0
		put_on += put

		if n - put > 0:
			out2[str(item)] = int(out2.get(str(item), 0)) + n - put   # the rack is full: back to the yard

	if put_on > 0:
		town._log(t, "%s put %d fresh food on the drying rack" % [str(rec.get("name", "")), put_on])

	job["state"] = "home"
	job["out"] = out2
	town._dirty = true
	return {"face": at, "work": true}


# A new job: the food taken at the yard (he stands there between trips), or a trip to take dried food off, or {}.
static func _start(town, t: Dictionary, rec: Dictionary) -> Dictionary:
	var now: float = town._now()

	if now < float(rec.get("dry_look_s", -1.0)) or rack(town, t) == Vector3.INF or rack_id(t) < 0:
		return {}

	rec["dry_look_s"] = now + float(_c(town).get("look_h", 1.0)) * 3600.0
	var took: Dictionary = {}

	if ["summer", "autumn"].has(TownFood.season(town, t)) and (t.get("works", []) as Array).has("warehouse") and TownReserve.kcal(town, t) < TownReserve.target_kcal(town, t):
		took = _take(town, t)

	var ready: bool = false

	for into in dried_items(town):
		ready = ready or int(town.items.crew_store_count(rack_id(t), str(into))) > 0

	if took.is_empty() and not ready:
		return {}

	var job: Dictionary = {"state": "go", "took": took, "from": now}
	rec["dry"] = job
	town._dirty = true
	return job


# The fresh food for the rack, taken off the yard: whole drying batches, within the kcal surplus and berry_dry.carry items.
static func _take(town, t: Dictionary) -> Dictionary:
	var room: int = TownFood.surplus_kcal(town, t)
	var carry: int = int(_c(town).get("carry", 24))
	var took: Dictionary = {}

	for key in _c(town).get("dries", []):
		var row: Dictionary = DryingRack.data().get("rows", {}).get(str(key), {})

		if row.is_empty() or row.has("keeps") or town._yard_count(t, str(row.get("into", ""))) >= int(_c(town).get("keep", 40)):
			continue

		for id in (town.items.town_fills(str(key)) as Array):
			if str(id) == str(row["into"]) or (str(id) == str(key) and (town.items.town_fills(str(key)) as Array).size() > 1) or TownReserve.is_food(town, str(id)) or carry <= 0:   # the group's own item does not dry (drying_rack.gd row_of)
				continue

			var need: int = DryingRack.need_of(str(id))
			var k: int = mini(mini(town._yard_count(t, str(id)), _fits(town, str(id), room)), carry)
			@warning_ignore("integer_division")
			k = k / need * need if need > 1 else k

			if k <= 0:
				continue

			k = town._yard_take(t, str(id), k)
			took[str(id)] = int(took.get(str(id), 0)) + k
			carry -= k
			room -= k * maxi(TownFood.kcal_of(town, str(id)), 0)

	return took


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
