extends RefCounted

# The town butcher (Town trades design T4b, Dave 22 Dec 2026 04:40Z: "hunters and gatherers, bakers, butchers and each must have a shop"). All in
# person, on the server: he fetches the hunter's whole game from the yard, dresses it at his shop's work spot (carcass.json parts, the same
# rolls a player's knife gets), roasts the raw meat at the town fire (cooking.json: raw meat cooks into roast meat; raw meat does not keep),
# and carries the parts and the roast meat back to the yard's goods piles. Numbers: town.json "butcher", the thread's picks, open to Dave.
# Later slices (T4b plan): jerky, smoked meat, tallow, candles, sea salt.

const CARCASS_PATH := "res://data/items/carcass.json"

var town_ref: WeakRef   # the ServerTown (weak: no RefCounted cycle)
var town:
	get:
		return town_ref.get_ref() if town_ref != null else null

var _carcass: Dictionary = {}   # species -> carcass.json row (parts, blows), read once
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

	var raw: int = int(pack.get("raw_meat", 0))

	if raw > 0:   # 2. the raw meat roasted at the town fire, roast_s a piece
		var fire: Vector3 = town.fire_spot(rec)

		if _far(npc, fire, 0.8):
			return {"goal": town._via_road(rec, npc, fire), "mps": 1.3}

		if not b.has("until"):
			b["until"] = town._now() + float(bc.get("roast_s", 240.0)) * float(raw)
			town._dirty = true

		if town._now() >= float(b["until"]):
			pack.erase("raw_meat")
			pack["roast_meat"] = int(pack.get("roast_meat", 0)) + raw
			b.erase("until")
			town._dirty = true

		return {"work": true}

	if not t.has("yard"):
		return {}

	var y: Vector3 = town._v3(Vector2(float(t["yard"]["x"]), float(t["yard"]["z"])))
	var whole_left: Array = (bc.get("whole", {}) as Dictionary).keys().filter(func(id): return town._yard_count(t, str(id)) > 0)
	var raw_left: int = town._yard_count(t, "raw_meat")   # raw meat already on the yard (the hunter's pit game, dressed where it fell): roasted too

	if raw_left > 0 and not whole_left.has("raw_meat"):
		whole_left.append("raw_meat")

	if pack.is_empty() and whole_left.is_empty():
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

	var room: int = int(bc.get("carry", 5))

	for id in whole_left:
		if str(id) == "raw_meat":
			pack["raw_meat"] = int(pack.get("raw_meat", 0)) + town._yard_take(t, "raw_meat", int(bc.get("carry_meat", 30)))   # to the fire next
			continue

		var got: int = town._yard_take(t, str(id), room)
		room -= got

		for _i in got:
			hands.append(str(id))

	town._dirty = true
	return {"work": true}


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


func _far(npc: Dictionary, at: Vector3, m: float) -> bool:
	return Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > m
