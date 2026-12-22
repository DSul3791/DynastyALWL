extends RefCounted

# The town butcher (Town trades design T4b, Dave 22 Dec 2026 04:40Z: "hunters and gatherers, bakers, butchers and each must have a shop"). All in
# person, on the server: he fetches the hunter's whole game from the yard, dresses it at his shop's work spot (carcass.json parts, the same
# rolls a player's knife gets), roasts the raw meat at the town fire (cooking.json: raw meat cooks into roast meat; raw meat does not keep),
# and carries the parts and the roast meat back to the yard's goods piles. Numbers: town.json "butcher", the thread's picks, open to Dave.
# Slice 2 (T4b plan section 5): at his shop's stations he makes the game's own recipes (recipes.json) from the yard's stock: tallow from fat,
# candles from tallow, sea salt from sea water he fills himself at the sea, jerky and smoked meat from raw meat and salt.

const CARCASS_PATH := "res://data/items/carcass.json"
const RECIPES_PATH := "res://data/items/recipes.json"

var town_ref: WeakRef   # the ServerTown (weak: no RefCounted cycle)
var town:
	get:
		return town_ref.get_ref() if town_ref != null else null

var _carcass: Dictionary = {}   # species -> carcass.json row (parts, blows), read once
var _recipes: Dictionary = {}   # recipe key -> recipes.json row, read once
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func plan(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var bc: Dictionary = town.cfg.get("butcher", {})
	var b: Dictionary = rec.get("butcher", {})
	rec["butcher"] = b
	var hands: Array = b.get("hands", [])   # whole game he carries, by item id
	var pack: Dictionary = b.get("pack", {})   # item id -> count: parts and roast meat to take to the yard
	b["hands"] = hands
	b["pack"] = pack

	if not hands.is_empty():   # 1. dress each whole catch at his shop
		var shop: Vector3 = work_spot(t)

		if shop == Vector3.INF:
			shop = town.fire_spot(rec)   # no shop (taken down): he dresses what he holds by the town fire

		if _far(npc, shop, 0.8):
			return {"goal": town._via_road(rec, npc, shop), "mps": 1.3}

		var species: String = str(bc.get("whole", {}).get(str(hands[0]), ""))

		if not b.has("until"):
			b["until"] = town._now() + float(bc.get("dress_s", 300.0)) * float(maxi(int(_row(species).get("blows", 2)), 1))
			town._dirty = true

		if town._now() >= float(b["until"]):
			for part in dress(species):
				pack[str(part[0])] = int(pack.get(str(part[0]), 0)) + int(part[1])

			hands.pop_front()
			b.erase("until")
			b["dressed"] = int(b.get("dressed", 0)) + 1
			town._dirty = true

		return {"work": true}

	var made: Dictionary = make_step(t, rec, b, npc)   # 1b. a recipe under way at its station (slice 2)

	if not made.is_empty():
		return made

	var raw: int = int(pack.get("raw_meat", 0)) - mini(int(pack.get("raw_meat", 0)), meat_wanted(t))   # what jerky and smoked meat want goes to the yard raw

	if raw > 0:   # 2. the raw meat roasted at the town fire, roast_s a piece
		var fire: Vector3 = town.fire_spot(rec)

		if _far(npc, fire, 0.8):
			return {"goal": town._via_road(rec, npc, fire), "mps": 1.3}

		if not b.has("until"):
			b["until"] = town._now() + float(bc.get("roast_s", 240.0)) * float(raw)
			town._dirty = true

		if town._now() >= float(b["until"]):
			pack["raw_meat"] = int(pack.get("raw_meat", 0)) - raw

			if int(pack["raw_meat"]) <= 0:
				pack.erase("raw_meat")

			pack["roast_meat"] = int(pack.get("roast_meat", 0)) + raw
			b.erase("until")
			town._dirty = true

		return {"work": true}

	if not t.has("yard"):
		return {}

	var y: Vector3 = town._v3(Vector2(float(t["yard"]["x"]), float(t["yard"]["z"])))
	var whole_left: Array = (bc.get("whole", {}) as Dictionary).keys().filter(func(id): return town._yard_count(t, str(id)) > 0)
	var raw_left: int = town._yard_count(t, "raw_meat") - meat_wanted(t)   # raw meat already on the yard (the hunter's pit game, dressed where it fell): roasted too, past what jerky and smoked meat want

	if raw_left > 0 and not whole_left.has("raw_meat"):
		whole_left.append("raw_meat")

	if pack.is_empty() and whole_left.is_empty() and next_recipe(t, b).is_empty():
		var stand: Vector3 = work_spot(t)

		if stand == Vector3.INF or not _far(npc, stand, 0.8):
			return {"work": false}   # nothing to cut: he waits at his shop

		return {"goal": town._via_road(rec, npc, stand), "mps": 1.3}

	if _far(npc, y, 4.0):   # 3. to the yard: the pack onto the goods piles, the next whole game into his hands
		return {"goal": town._via_road(rec, npc, y), "mps": 1.3}

	if not pack.is_empty():
		for id in pack:
			town._yard_goods(t, str(town.items.town_item_number(str(id))), int(pack[id]))

		town._log(t, "%s brought in %s" % [str(rec.get("name", "")), ", ".join(pack.keys().map(func(id): return "%d %s" % [int(pack[id]), str(id).replace("_", " ")]))])
		pack.clear()
		raw_left = town._yard_count(t, "raw_meat") - meat_wanted(t)   # the salt he brought keeps more raw meat for jerky
		whole_left = whole_left.filter(func(id): return str(id) != "raw_meat" or raw_left > 0)

	var room: int = int(bc.get("carry", 5))

	for id in whole_left:
		if str(id) == "raw_meat":
			var meat: int = town._yard_take(t, "raw_meat", mini(int(bc.get("carry_meat", 30)), raw_left))   # to the fire next

			if meat > 0:
				pack["raw_meat"] = int(pack.get("raw_meat", 0)) + meat

			continue

		var got: int = town._yard_take(t, str(id), room)
		room -= got

		for _i in got:
			hands.append(str(id))

	if hands.is_empty() and not pack.has("raw_meat"):
		start_recipe(t, b)   # no game to dress and no meat to roast: a recipe from the yard's stock

	town._dirty = true
	return {"work": true}


# The first recipe of butcher.recipes he can make now: its station stands (or it needs none), its fuel and inputs are on the yard (sea water:
# he has his bucket, or the yard the bucket's goods, and the town knows the sea), and its product on the yard is under its keep. {} for none.
func next_recipe(t: Dictionary, b: Dictionary) -> Dictionary:
	for row in town.cfg.get("butcher", {}).get("recipes", []):
		var r: Dictionary = _recipe(str(row.get("recipe", "")))

		if r.is_empty() or (r.get("gives", []) as Array).size() < 2:
			continue

		var out: String = str(r["gives"][0])

		if town._yard_count(t, out) >= int(row.get("keep", 20)):
			continue

		if station_spot(t, str(row.get("work", ""))) == Vector3.INF:
			continue

		if str(row.get("fuel", "")) != "" and town._yard_count(t, str(row["fuel"])) < 1:
			continue

		var sets: int = _sets(t, b, r, int(row.get("batch", 4)))

		if sets > 0:
			return {"row": row, "r": r, "sets": sets}

	return {}


# How many sets of r's needs the yard (and the sea) gives, up to `most`.
func _sets(t: Dictionary, b: Dictionary, r: Dictionary, most: int) -> int:
	var sets: int = most

	for need in r.get("needs", []):
		var item: String = str(need[0])
		var n: int = maxi(int(need[1]), 1)

		if item == "sea_water":
			if not t.get("places", {}).has("sea") or not (bool(b.get("bucket", false)) or _bucket_goods(t)):
				return 0

			continue   # filled at the sea, as many as the batch wants

		sets = mini(sets, town._yard_count(t, item) / n)

	return sets


func _bucket_goods(t: Dictionary) -> bool:
	for need in _recipe(str(town.cfg.get("butcher", {}).get("bucket_recipe", "bucket"))).get("needs", []):
		if town._yard_count(t, str(need[0])) < int(need[1]):
			return false

	return true


# The raw meat jerky and smoked meat can take now (salt on the yard, a station, under the keep): it stays raw.
func meat_wanted(t: Dictionary) -> int:
	var n: int = 0

	for row in town.cfg.get("butcher", {}).get("recipes", []):
		var r: Dictionary = _recipe(str(row.get("recipe", "")))
		var meat: int = 0
		var salt: int = 0

		for need in r.get("needs", []):
			meat += int(need[1]) if str(need[0]) == "raw_meat" else 0
			salt += int(need[1]) if str(need[0]) == "sea_salt" else 0

		if meat == 0 or station_spot(t, str(row.get("work", ""))) == Vector3.INF or (r.get("gives", []) as Array).size() < 2:
			continue

		if town._yard_count(t, str(r["gives"][0])) >= int(row.get("keep", 20)):
			continue

		var sets: int = int(row.get("batch", 4)) if salt == 0 else mini(int(row.get("batch", 4)), town._yard_count(t, "sea_salt") / salt)
		n += sets * meat

	return n


# At the yard: the next recipe's inputs off the piles (the bucket made first when the salt wants it), into b.job.
func start_recipe(t: Dictionary, b: Dictionary) -> void:
	var nx: Dictionary = next_recipe(t, b)

	if nx.is_empty():
		return

	var r: Dictionary = nx["r"]
	var row: Dictionary = nx["row"]
	var sets: int = int(nx["sets"])
	var sea: int = 0

	for need in r.get("needs", []):
		if str(need[0]) == "sea_water":
			sea = int(need[1]) * sets
			continue

		town._yard_take(t, str(need[0]), int(need[1]) * sets)

	if sea > 0 and not bool(b.get("bucket", false)):
		for need in _recipe(str(town.cfg.get("butcher", {}).get("bucket_recipe", "bucket"))).get("needs", []):
			town._yard_take(t, str(need[0]), int(need[1]))

		b["bucket"] = true   # his own bucket, made from the yard's goods (no goods out of the air)
		town._log(t, "the butcher made his bucket")

	if str(row.get("fuel", "")) != "":
		town._yard_take(t, str(row["fuel"]), 1)

	b["job"] = {"recipe": str(row["recipe"]), "work": str(row.get("work", "")), "sets": sets, "sea": sea, "filled": 0}
	town._dirty = true


# A recipe under way: to the sea for the sea water first, then to its station, craft_s x time_x game seconds a set, then the products in his pack.
func make_step(t: Dictionary, rec: Dictionary, b: Dictionary, npc: Dictionary) -> Dictionary:
	var job: Dictionary = b.get("job", {})

	if job.is_empty():
		return {}

	var bc: Dictionary = town.cfg.get("butcher", {})

	if int(job.get("filled", 0)) < int(job.get("sea", 0)):
		var sea: Vector3 = sea_spot(t)

		if sea == Vector3.INF:
			b.erase("job")   # the sea is not known any more (the salt recipe takes nothing off the yard but its fuel)
			return {}

		if _far(npc, sea, 1.5):
			return {"goal": town._via_road(rec, npc, sea), "mps": 1.3}

		if not job.has("until"):
			job["until"] = town._now() + float(bc.get("fill_s", 20.0)) * float(job["sea"])

		if town._now() >= float(job["until"]):
			job["filled"] = int(job["sea"])   # the bucket filled at the sea edge, a trip at a time
			job.erase("until")

		town._dirty = true
		return {"work": true}

	var at: Vector3 = station_spot(t, str(job.get("work", "")))

	if at == Vector3.INF:
		at = work_spot(t)

	if at == Vector3.INF:
		b.erase("job")
		return {}

	if _far(npc, at, 1.2):
		return {"goal": town._via_road(rec, npc, at), "mps": 1.3}

	var r: Dictionary = _recipe(str(job["recipe"]))

	if not job.has("until"):
		job["until"] = town._now() + float(r.get("craft_s", 10.0)) * float(bc.get("time_x", 60.0)) * float(job["sets"])
		town._dirty = true

	if town._now() >= float(job["until"]):
		var pack: Dictionary = b.get("pack", {})
		var out: String = str(r["gives"][0])
		pack[out] = int(pack.get(out, 0)) + int(r["gives"][1]) * int(job["sets"])
		b["pack"] = pack
		b.erase("job")
		town._dirty = true

	return {"work": true}


# Where a station of the shop stands (works[w].spot, or its build site's spot): Vector3.INF before it is built. "" = the shop's work spot.
func station_spot(t: Dictionary, w: String) -> Vector3:
	if w == "":
		return work_spot(t)

	var s: Dictionary = t.get(w, {})

	if str(s.get("state", "")) != "built":
		return Vector3.INF

	var at: Array = s.get("spot", s.get("at", []))
	return town._v3(Vector2(float(at[0]), float(at[1]))) if at.size() >= 2 else Vector3.INF


# The sea edge he fills at: the town's sea place (the first sea cell the scan found), sea_back_m back toward the town's centre.
func sea_spot(t: Dictionary) -> Vector3:
	var p: Array = t.get("places", {}).get("sea", [])

	if p.size() < 2:
		return Vector3.INF

	var sea: Vector2 = Vector2(float(p[0]), float(p[1]))
	var mid: Vector2 = Vector2(float(t.get("x", sea.x)), float(t.get("z", sea.y)))
	var back: Vector2 = (mid - sea).normalized() * float(town.cfg.get("butcher", {}).get("sea_back_m", 3.0)) if mid != sea else Vector2.ZERO
	return town._v3(sea + back)


# The work spot of the built butcher's shop (its lot's work spot), Vector3.INF before it stands.
func work_spot(t: Dictionary) -> Vector3:
	var w: Dictionary = t.get(str(town.cfg.get("butcher", {}).get("shop", "butcher_shop")), {})

	if str(w.get("state", "")) != "built":
		return Vector3.INF

	var at: Array = w.get("at", w.get("home", []))
	return town._v3(Vector2(float(at[0]), float(at[1]))) if at.size() >= 2 else Vector3.INF


# The parts a carcass of `species` gives (carcass.json: each part a roll between its min and max, as a player's knife gets them).
func dress(species: String) -> Array:
	var out: Array = []

	for part in _row(species).get("parts", []):
		var n: int = _rng.randi_range(int(part[1]), int(part[2]))

		if n > 0:
			out.append([str(part[0]), n])

	return out


func _row(species: String) -> Dictionary:
	if _carcass.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CARCASS_PATH))
		_carcass = parsed.get("species", {}) if typeof(parsed) == TYPE_DICTIONARY else {}

	return _carcass.get(species, {})


func _recipe(key: String) -> Dictionary:
	if _recipes.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(RECIPES_PATH))
		_recipes = parsed.get("recipes", {}) if typeof(parsed) == TYPE_DICTIONARY else {}

	var r: Dictionary = _recipes.get(key, {})
	return {} if bool(r.get("retired", false)) else r


func _far(npc: Dictionary, at: Vector3, m: float) -> bool:
	return Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > m
