extends RefCounted
# Town buildings: structure first, fittings after (Dave 1 Jan 2027: "buildings should prioritize getting the foundations, walls, ceilings,
# stairs, roofs then doors, windows, chairs etc"). Coordinator's reading: a missing fitting never stops the structure, and a building whose
# structure stands does not hold up the next building or its use; a part still needs what holds it up.
# - sort_sites: a plan's sites go structure first (foundations, walls with their door and window frames, ceilings, stairs, roofs), then the
#   fittings (doors, metal windows, shutters, lights, furniture, stations, storage); each group from the ground up, in the plan's order.
# - wait_fit: a fitting that waits for goods goes to the back while structure is left; once only fittings are left the building stands
#   (t.works) and its build order goes on with the fittings (they stay on Tom's buy list).
# - inputs_ok: a part the smith makes counts as made in town only when its own goods have a source (Lane A / live 16460: the Improved smithy
#   made metal windows "made in town" while their glass and iron had no source, so the hall waited 20 days for one window). A fit_later good
#   (metal windows: Tom never buys them) needs goods the town makes or has.
# All static: the town (ServerTown) is passed in. server_town.gd calls each in one line.

const FIT_CATS := ["Furniture", "Lights and decoration", "Storage and shelter", "Workshops and stations", "Garden", "Water"]

static var _cat: Dictionary = {}   # structure kind -> blueprint category (blueprints.json, read once)
static var _kind_of: Dictionary = {}   # blueprint number -> structure kind


static func _load() -> void:
	if not _cat.is_empty():
		return

	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json"))
	var rows: Dictionary = d.get("blueprints", {}) if d is Dictionary else {}

	for key in rows:
		var r: Dictionary = rows[key]
		var kind: String = str(r.get("structure", key))
		_cat[kind] = str(r.get("category", ""))
		_kind_of[int(r.get("number", -1))] = kind


# True for a fitting: a door leaf (not a doorway), a metal window or shutters, or a piece of a fitting category; frames and walls are structure.
static func fitting(kind: String) -> bool:
	_load()

	if kind == "" or not _cat.has(kind):
		return false

	if kind.contains("bed"):
		return false   # a bed is the building's use (inn rooms, homes): it goes in with the structure, as before

	if FIT_CATS.has(str(_cat[kind])):
		return true

	return (kind.contains("_door") and not kind.contains("doorway")) or kind.begins_with("metal_window") or kind.contains("shutters")


static func _kind(town, site: int) -> String:
	return str(town.items.crew_item_kind(site)) if town.items != null and town.items.has_method("crew_item_kind") else ""


static func fitting_bp(bp: int) -> bool:
	_load()
	return fitting(str(_kind_of.get(bp, "")))


# Plan sites [id, x, z, height, piece index]: structure first, then fittings; each from the ground up; at one height in the plan's order.
static func sort_sites(sites: Array, pieces: Array) -> void:
	sites.sort_custom(func(p, q): return _key(p, pieces) < _key(q, pieces))


static func _key(r: Array, pieces: Array) -> Array:
	return [1 if fitting_bp(int((pieces[int(r[4])] as Dictionary).get("bp", -1))) else 0, snappedf(float(r[3]), 0.1), int(r[4])]


# The wait of a plan building's site for goods (ServerTown._build_step): a fitting goes to the back while any structure site is left (true:
# the next site is set). With only fittings left the building stands (t.works, once) and the order waits for its goods as before (false).
# Only a building from a plan (works[w].plan): camp and bed orders keep their own rules (review 1be753da #4).
static func wait_fit(town, t: Dictionary, job: Dictionary, site: int) -> bool:
	var wc: Dictionary = town.cfg.get("works", {}).get(str(job.get("works", "")), {})

	if not job.has("sites") or str(wc.get("plan", "")) == "" or not fitting(_kind(town, site)):
		return false

	var sites: Array = job["sites"]

	if sites.any(func(r): return not fitting(_kind(town, int(r[0])))):
		sites.append([site, float(job["at"][0]), float(job["at"][1]), float(job.get("y", 0.0))])
		var waiting: Array = job.get("waiting", [])
		var low: float = INF

		for r in waiting:
			low = minf(low, float(r[3]))

		if not waiting.is_empty() and float(sites[0][3]) > low + float(wc.get("layer_m", 1.0)):
			sites = waiting + sites   # the layer rule still holds (review 1be753da #2): no ceiling over a wall that waits; the lowest first
			job["waiting"] = []

		job["sites"] = sites
		town._next_site(job, sites.pop_front())
		town._dirty = true
		return true

	if not (job.get("waiting", []) as Array).any(func(r): return not fitting(_kind(town, int(r[0])))):
		stands(town, t, job)   # only fittings left (structure waiting for goods goes round the layer rule as before)

	return false


# The building's structure stands: it counts as built for the ladder and its use (t.works); the fittings follow as their goods come.
static func stands(town, t: Dictionary, job: Dictionary) -> void:
	var w: String = str(job.get("works", ""))
	var works: Array = t.get("works", [])

	if w == "" or works.has(w) or bool(job.get("bridge", false)):
		return

	works.append(w)
	t["works"] = works

	if t.get(w) is Dictionary:
		t[w]["state"] = "built"   # its use goes on: the inn's keeper, the shop's trade, the hall ends camp days (review 1be753da #3)
	town._log(t, "%s stands; its fittings follow as their goods come" % str(job.get("name", "the building")))
	town._dirty = true


# True when `item` is not a smith's part, or its recipe's goods all have a source (see the header). depth: the recipe chain, at most 3 deep.
static func inputs_ok(town, t: Dictionary, item: String, depth: int = 0) -> bool:
	if not town._smith_makes(t, item):
		return true

	var r: Dictionary = town._part_recipe(item)

	if (r.get("needs", []) as Array).is_empty():
		return false   # no recipe: the smith cannot make it

	var strict: bool = (town.cfg.get("fit_later", []) as Array).has(item)   # never bought: its goods must be the town's own

	for need in r["needs"]:
		var n: String = str(need[0])

		if n in ["lumber", "log"] or n.begins_with("log_") or (town.cfg.get("free_goods", []) as Array).has(n) or town._yard_count(t, n) > 0:
			continue

		if town._town_makes(t, n) and (depth >= 3 or inputs_ok(town, t, n, depth + 1)):
			continue

		if not strict and town.trade != null and town.trade.town_item_stocked(n):
			continue

		return false

	return true
