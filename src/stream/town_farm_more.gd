extends RefCounted

const TownFood := preload("res://src/stream/town_food.gd")   # day_kcal: the town's eaters in staff days
const TownHardTimes := preload("res://src/stream/town_hard_times.gd")   # eaters_kcal (food plan F8a)

# The farm by need (food plan F8b-1; Dave 29 Dec 2026 approved the plan: the farm grows with the town). Part of the farmer's instruction set
# (R-NPC-JOB-SETS); static functions, `town` is the ServerTown node. Settings: town.json farm.more_fields.
# The town's eaters, in staff days (TownHardTimes.eaters_kcal / TownFood.day_kcal), want one field for each per_eaters, up to most fields.
# When the farm has fewer, and no extra field waits for its lot, Pax looks for one more field beside the farm's fields (the first field's
# size and turn; across_m across or along_m along from a field's middle: a 10 m way across, 6 m along, clear of the first field's fence).
# The workers clear and level it as the first field's lot. Its land (farm.lease.field_copper) goes onto the farmer's lease when Pax lays it.
# The same farmer works it: its blocks follow the first field's in the farm's one order (blocks, f.last by block number).
# shortcut: the fence goes round the first field only; an extra field has no fence and no fence gap.
# shortcut: one farmer for all fields (F8b-2 adds a second farmer with his own lease).
# shortcut: the plan adds a field when the winter forecast falls short; no forecast yet, so the start pick (1 field per 3 eaters) alone.
# Pax lays an extra field only once the farmhouse and the barn have their lots (the barn's spots are beside the first field too: review F8b #2).
# shortcut: a barn lot refused after levelling still counts as laid; a barn that never finds a spot holds back the extra fields (its log says why).

const LOT_BASE := 100   # an extra field's lot is <town>_farm_lot<100 + n>: never the first field's farm_lot0


static func _c(town) -> Dictionary:
	return town.cfg.get("farm", {}).get("more_fields", {})


# Fields the town wants now: 1 for each per_eaters staff days of eaters, at least 1, at most most.
static func want(town, t: Dictionary) -> int:
	var eaters: float = float(TownHardTimes.eaters_kcal(town, t)) / float(maxi(TownFood.day_kcal(town), 1))
	return clampi(ceili(eaters / maxf(float(_c(town).get("per_eaters", 3.0)), 1.0)), 1, maxi(int(_c(town).get("most", 3)), 1))


static func lot_id(t: Dictionary, n: int) -> String:
	return "%s_farm_lot%d" % [t["id"], LOT_BASE + n]


# The farm's field rects the farmer works now: the first field, then each extra field whose lot is done.
static func rects(town, t: Dictionary, f: Dictionary) -> Array:
	var out: Array = [f["rect"]]
	var more: Array = f.get("more", [])

	for n in more.size():
		if town._done(t, lot_id(t, n)):
			out.append(more[n])

	return out


# Once a tick from TownFarmer._farm_tick, with the farmer hired: one more field when the town wants it (a few spots a tick, as the first).
static func tick(town, t: Dictionary) -> void:
	var farms: Array = t.get("farms", [])

	if farms.is_empty() or _c(town).is_empty():
		return

	var f: Dictionary = farms[0]
	var more: Array = f.get("more", [])

	if 1 + more.size() >= want(town, t) or (not more.is_empty() and not town._done(t, lot_id(t, more.size() - 1))):
		return   # enough fields, or the last extra field's lot is not done yet

	for w in ["farmhouse", "barn"]:
		if town.cfg.get("works", {}).has(w) and town._lot_rect(t, w).is_empty():
			return   # the farmhouse and the barn take their spots beside the field first

	var seek: Dictionary = f.get("more_seek", {})

	if town._day(town._now()) < int(seek.get("retry_day", 0)):
		return

	var spots: Array = _spots(town, f)
	var i: int = int(seek.get("i", 0))

	for _n in int(town.cfg.get("farm", {}).get("looks_a_tick", 3)):
		if i >= spots.size():
			f["more_seek"] = {"retry_day": town._day(town._now()) + int(town.cfg.get("farm", {}).get("retry_days", 2))}
			town._dirty = true
			town._log(t, "Pax found no place for another farm field (%d spots looked at); he looks again on day %d" % [spots.size(), int(f["more_seek"]["retry_day"]) + 1])
			return

		var rect: Dictionary = spots[i]
		i += 1

		if _refusal(town, t, f, rect) != "":
			continue

		_lay(town, t, f, rect)
		return

	f["more_seek"] = {"i": i}
	town._dirty = true


# The spots beside every field of the farm (the first and the extra ones): across on both sides, then along at both ends.
static func _spots(town, f: Dictionary) -> Array:
	var out: Array = []

	for r in [f["rect"]] + (f.get("more", []) as Array):
		var dir: Vector2 = Vector2.from_angle(float(r["dir"]))
		var mid: Vector2 = Vector2(float(r["x"]), float(r["z"]))
		var across: float = float(_c(town).get("across_m", 20.0))
		var along: float = float(_c(town).get("along_m", 26.0))

		for off in [dir.orthogonal() * across, -dir.orthogonal() * across, dir * along, -dir * along]:
			out.append({"x": mid.x + off.x, "z": mid.y + off.y, "dir": float(r["dir"]), "half_l": float(r["half_l"]), "half_w": float(r["half_w"])})

	return out


# Why a spot will not do ("" when it does): the first field's tests (TownFarmer._farm_spot_refusal), but clear_m from the town's other lots
# is more_fields.clear_m (the farmhouse and the barn stand beside the field), and the farm's own field lots do not count.
static func _refusal(town, t: Dictionary, f: Dictionary, rect: Dictionary) -> String:
	var fc: Dictionary = town.cfg.get("farm", {})

	if town._lot_on_road(t, rect, float(fc.get("road_clear_m", 4.0))):
		return "road"

	var box: Rect2 = town._lot_box(rect)
	var mine: Rect2 = box.grow(float(_c(town).get("clear_m", 4.0)))

	for r in [f["rect"]] + (f.get("more", []) as Array):
		if box.intersects(town._lot_box(r)):
			return "field"

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "lot" and job.has("rect") and not str(job["id"]).begins_with("%s_farm_lot" % t["id"]) and mine.intersects(town._lot_box(job["rect"])):
			return "lot"

	for l in t.get("lots", []):
		if mine.intersects(town._lot_box(l["rect"])):
			return "house lot"

	if t.has("yard") and mine.intersects(town._lot_box(t["yard"])):
		return "yard"

	for pit in t.get("pits", []):   # an ore or dig pit (as server_town._lot_taken)
		var b: Array = pit["box"]

		if mine.intersects(Rect2(float(b[0]), float(b[2]), float(b[1]) - float(b[0]), float(b[3]) - float(b[2]))):
			return "pit"

	for d in t.get("drops", []):   # a drop-off site
		var r: float = float(d.get("r", 10.0))

		if mine.intersects(Rect2(float(d["x"]) - r, float(d["z"]) - r, r * 2.0, r * 2.0)):
			return "drop"

	var c: Vector2 = Vector2(float(rect["x"]), float(rect["z"]))

	if c.distance_to(Vector2(float(t["x"]), float(t["z"]))) < float(t.get("radius_m", town.cfg.get("radius_m", 100.0))) + maxf(float(rect["half_l"]), float(rect["half_w"])):
		return "in town"

	var hr: Array = town._height_range(c, maxf(float(rect["half_l"]), float(rect["half_w"])))

	if float(hr[1]) - float(hr[0]) > float(fc.get("max_slope_m", 1.5)):
		return "steep"

	return town._wet_or_built(t, rect)


# Pax lays the extra field: its lot (the first field's prio), and its land onto the farmer's lease.
static func _lay(town, t: Dictionary, f: Dictionary, rect: Dictionary) -> void:
	var fc: Dictionary = town.cfg.get("farm", {})
	var more: Array = f.get("more", [])
	var n: int = more.size()
	more.append(rect)
	f["more"] = more
	f.erase("more_seek")
	town._level_lot(t, "farm", LOT_BASE + n, rect, "farm field %d" % (n + 2))
	t["jobs"].back()["prio"] = int(fc.get("prio", 485)) - 5   # the field is no town works: its lot takes the farm's own prio
	var land: int = int(fc.get("lease", {}).get("field_copper", 0))

	for id in t.get("staff", []):
		var rec: Dictionary = town.staff.get(str(id), {})

		if str(rec.get("role", "")) == "farmer" and land > 0:
			var ex: Dictionary = rec.get("ledger_extra", {})
			ex["lease_price"] = int(ex.get("lease_price", 0)) + land
			ex["lease_left"] = int(ex.get("lease_left", 0)) + land
			rec["ledger_extra"] = ex
			break

	town._dirty = true
	town._log(t, "Pax laid out farm field %d at %d, %d for %d eaters; %d copper of land onto the farmer's lease" % [n + 2, int(rect["x"]), int(rect["z"]),
		ceili(float(TownHardTimes.eaters_kcal(town, t)) / float(maxi(TownFood.day_kcal(town), 1))), land])
