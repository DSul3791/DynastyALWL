extends RefCounted

# The gatherer's instruction set (Dave 25 Dec 2026, R-NPC-JOB-SETS: one set a job title, never combined): foraging for the camp larder
# and clearing the road debris. Static functions; `town` is the ServerTown node. Moved out of server_town.gd as it was (no rule change).
# The camp larder itself (counts, meals) stays in server_town.gd: Tom, the staff meals and the ledger use it.

# The gatherer's plan on his forage order (Dave 22 Dec 2026: "gatherers probably use hand wagons to walk around and gather up sticks, rocks, ores,
# reeds, grasses, fibers, seeds etc. everything on the ground that is useful"): a trip out from the yard, one search a frame (all towns), the
# kinds of forage.kinds in turn ("food": harvest plants of forage.foods; else crew_gather_find's loose stones, sticks, fibre and straw plants),
# picking on near him until his load is full (the town's handcart's cart_kg once it stands and follows him, else carry_kg in his arms) or
# no kind is near, then back to the yard's goods piles. {} when there is nothing to pick today (he works at the yard).
# The road piece the gatherers clear now (Dave 25 Dec 2026: "the gathereres clear all the debris from the roads like sticks, leaves, seeds
# etc. everything that fell along side the road from the trees that were knocked down"; R-NPC-TOWN-ROAD-CLEAR, 26 Dec 2026: "anything the get
# for clearing the roads goes to the town stores"): from the harvest stage on, each finished main road piece in turn (River Rd, Mountain Rd,
# Quarry Rd, Sea Lane; a piece finished later too), searched within roads.clear_m for roads.clear_kinds ("debris": all that the crew's felling
# left there, crew_road in server_items: sticks, leaves, bark, seeds, firewood, kindling; the logs go by the road hauls). A cleared piece is kept
# in t.cleared and t.clear_at names the one now. INF when all are clear (then the usual foraging).
static func _clear_spot(town, t: Dictionary) -> Vector3:
	if not town._road_stage(t) in ["harvest", "town"]:
		return Vector3.INF

	var cleared: Dictionary = t.get("cleared", {})

	for job in t.get("jobs", []):
		if str(job.get("state", "")) == "done" and str(job.get("kind", "")) == "road" and town._piece_key(t, job) != "" and job.has("a") and job.has("b") and not cleared.has(str(job.get("id", ""))):
			t["clear_at"] = str(job["id"])
			return town._v3((Vector2(float(job["a"][0]), float(job["a"][1])) + Vector2(float(job["b"][0]), float(job["b"][1]))) * 0.5)

	if t.has("clear_at"):
		t.erase("clear_at")
		town._log(t, "The gatherers cleared the roads of the felling debris")
		town._dirty = true

	return Vector3.INF


static func _forage_hand(town, t: Dictionary, rec: Dictionary, npc: Dictionary, job: Dictionary) -> Dictionary:
	var fc: Dictionary = town.cfg.get("forage", {})
	var foods: Array = fc.get("foods", [])
	var kinds: Array = fc.get("kinds", ["food"])
	var id: String = str(rec["id"])
	var trips: Dictionary = job.get("trips", {})
	job["trips"] = trips
	var trip: Dictionary = trips.get(id, {})
	var bag: Dictionary = trip.get("bag", {})
	var now_ms: int = SimTime.msec()

	var at_yard: bool = town._yard_done(t) and t.has("yard")

	if not at_yard:
		kinds = ["food"]   # before the yard: food only, to the camp larder by the fire (Dave 24 Dec 2026)

	if kinds.is_empty() or not (at_yard or t.has("centre")):
		return {}

	_cart_follow(town, t, npc)

	if trip.is_empty() and at_yard:   # between trips: fruit dried for the reserve in summer and autumn (winter savings W5, town_berry_dry.gd)
		var dry: Dictionary = preload("res://src/stream/town_berry_dry.gd").plan(town, t, rec, npc)

		if not dry.is_empty():
			return dry

	var yard: Vector2 = town._forage_base(t)
	var room: float = _forage_room(town, t, bag)

	if bool(trip.get("home", false)):
		var spot: Vector3 = town._goods_spot(t["yard"], 0) if at_yard else town._camp_larder_spot(t, 0)

		if Vector2(spot.x - npc["pos"].x, spot.z - npc["pos"].z).length() > 1.5:
			return {"goal": town._via_road(rec, npc, spot), "mps": 1.6}

		var n: int = 0

		for item in bag:
			if at_yard:
				town._yard_goods(t, str(town.items.town_item_number(str(item))), int(bag[item]))   # on the yard's goods piles: food on the larder piles
			else:
				town._camp_put(t, str(item), int(bag[item]))   # on the camp larder by the fire

			n += int(bag[item])

		t["forage_gathered"] = int(t.get("forage_gathered", 0)) + n
		trips.erase(id)
		town._dirty = true
		return {"work": true}

	if trip.has("pos"):
		var at: Vector3 = Vector3(float(trip["pos"][0]), float(trip["pos"][1]), float(trip["pos"][2]))

		if now_ms < int(trip.get("ms", 0)) or int(trip.get("day", -1)) != town._day(town._now()):
			trip["ms"] = now_ms   # a restart, or a trip that slept over his time off: the clock starts again
			trip["day"] = town._day(town._now())

		if now_ms - int(trip["ms"]) > int(float(fc.get("trip_s", 180.0)) * 1000.0):
			var bad: Array = job.get("bad", [])
			bad.append(trip["key"] if trip.has("key") else int(trip.get("id", -1)))   # he cannot get to it (water, a cliff): never sent there again
			job["bad"] = bad.slice(-200)
			_forage_drop_target(trip)
			return {"work": false}

		if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 1.2:
			return {"goal": town._via_road(rec, npc, at), "mps": 1.6}

		var got: Array = _forage_take(town, trip, foods, room)
		_forage_drop_target(trip)

		if not got.is_empty() and int(got[1]) > 0:
			bag[str(got[0])] = int(bag.get(str(got[0]), 0)) + int(got[1])

			for sd in (town.items.get("crew_seeds") if town.items.get("crew_seeds") is Array else []):
				bag[str(sd[0])] = int(bag.get(str(sd[0]), 0)) + int(sd[1])   # the wild seeds beside the pick (grain from tall grass), as a player's pick: the larder

			trip["bag"] = bag

			if _forage_room(town, t, bag) <= 0.0:
				trip["home"] = true

		town._dirty = true
		return {"work": true}   # he bends and picks it up

	if bag.is_empty() and int(job.get("none_day", -1)) == town._day(town._now()):
		trips.erase(id)
		return {}   # nothing near the town today

	if town._find_frame == Engine.get_process_frames():
		return {"work": false}

	town._find_frame = Engine.get_process_frames()
	var skip: Array = (job.get("bad", []) as Array).duplicate()

	for other in trips.values():
		if other.has("key"):
			skip.append(str(other["key"]))
		elif other.has("id"):
			skip.append(int(other["id"]))

	var clear: Vector3 = _clear_spot(town, t) if at_yard else Vector3.INF   # Dave 25 Dec 2026: after Mountain Rd the gatherers clear the roads' debris

	if clear != Vector3.INF:
		kinds = town.cfg.get("roads", {}).get("clear_kinds", ["stick", "leaves"])

	if clear == Vector3.INF and at_yard and kinds.size() > 1 and kinds.has("food") \
			and preload("res://src/stream/town_money.gd").larder_portions(town, t) >= int(fc.get("meal_items", 4)) * (t.get("staff", []) as Array).size() * int(fc.get("full_days", 10)):
		kinds = kinds.filter(func(kd): return str(kd) != "food")   # the larder holds full_days of meals: the ground goods (Lane A 870be9a0: 74k food, 2 of 210 sticks)

	if clear == Vector3.INF and at_yard:
		var wanted: Dictionary = {}
		preload("res://src/stream/build_order.gd").sleigh_want(town, t, wanted)
		kinds = kinds.filter(func(kd): return wanted.has(str(kd))) + kinds.filter(func(kd): return not wanted.has(str(kd)))   # what the log sleigh waits for first (Lane A 8644956e: no twine d3-d7, the gatherers took sticks)

		if kinds.any(func(kd): return wanted.has(str(kd))) and int(trip.get("misses", 0)) == 0:
			trip["kind_i"] = 0   # the wanted good first on each new look, not only after a miss (review #3137)

	var k: int = int(trip.get("kind_i", 0))
	var kind: String = str(kinds[k % kinds.size()])
	var from: Vector3 = (town._v3(yard) if clear == Vector3.INF else clear) if bag.is_empty() else npc["pos"]
	var r: float = ((float(fc.get("gather_m", 150.0)) if kind == "food" else float(fc.get("loose_m", 60.0))) if clear == Vector3.INF else float(town.cfg.get("roads", {}).get("clear_m", 15.0))) if bag.is_empty() else float(fc.get("near_m", 30.0))   # loose things: fewer scatter cells laid out
	var found: Dictionary = town.items.crew_forage_find(from, r, foods, skip) if kind == "food" else (town.items.crew_gather_find(from, r, kind, skip) if town.items.has_method("crew_gather_find") else {})

	if found.has("wait"):
		return {"work": false}   # the loose stones and sticks there are being laid out

	if found.is_empty():
		trip["kind_i"] = k + 1   # the next kind next frame
		trip["misses"] = int(trip.get("misses", 0)) + 1

		if int(trip["misses"]) < kinds.size():
			trips[id] = trip
			return {"work": false}

		trip["misses"] = 0

		if clear != Vector3.INF:
			var cleared: Dictionary = t.get("cleared", {})
			cleared[str(t.get("clear_at", ""))] = true   # this piece of road is clear: the next one
			t["cleared"] = cleared
			town._dirty = true

			if not bag.is_empty():
				trip["home"] = true

			trips[id] = trip
			return {"work": false}

		if not bag.is_empty():
			trip["home"] = true   # none near: back with what he has
			trips[id] = trip
			return {"work": false}

		trips.erase(id)

		if int(job.get("none_day", -1)) != town._day(town._now()):
			job["none_day"] = town._day(town._now())
			town._log(t, "%s finds nothing to gather within %d m of the %s today" % [str(rec.get("name", "The gatherer")), int(fc.get("gather_m", 150.0) if kinds.has("food") else fc.get("loose_m", 60.0)), "yard" if at_yard else "camp"])

		return {}

	var p: Vector3 = found["pos"]
	trip["misses"] = 0
	trip["kind"] = str(found.get("kind", kind))   # "debris": the item it is
	trip["pos"] = [p.x, p.y, p.z]
	trip["ms"] = now_ms
	trip["day"] = town._day(town._now())

	if found.has("plant"):
		trip["plant"] = [int(found["plant"][0].x), int(found["plant"][0].y), int(found["plant"][1])]
		trip["name"] = str(found.get("name", ""))
		trip["key"] = str(found["key"])
		trip["h"] = float(found.get("h", -1.0))   # a fruit tree's height: its store
	else:
		trip["id"] = int(found["id"])

	trips[id] = trip
	town._dirty = true
	return {"work": false}


static func _forage_drop_target(trip: Dictionary) -> void:
	for key in ["pos", "plant", "name", "key", "id", "kind"]:
		trip.erase(key)


# What the gatherer picks at his target: [item id, count], [] when it is gone. Food: the harvest row (crew_forage_take); a loose stone or stick,
# or a fibre or straw plant: crew_gather_take, at most what still fits (`room` kg). The pick's wild seeds come in items.crew_seeds.
static func _forage_take(town, trip: Dictionary, foods: Array, room: float) -> Array:
	var kind: String = str(trip.get("kind", "food"))

	if kind == "food":
		return town.items.crew_forage_take({"plant": [Vector2i(int(trip["plant"][0]), int(trip["plant"][1])), int(trip["plant"][2])], "name": str(trip.get("name", "")),
			"key": str(trip.get("key", "")), "h": float(trip.get("h", -1.0))}, foods)

	var what: Dictionary = {"plant": [Vector2i(int(trip["plant"][0]), int(trip["plant"][1])), int(trip["plant"][2])], "name": str(trip.get("name", "")), "kind": kind,
		"key": str(trip.get("key", ""))} if trip.has("plant") else {"id": int(trip.get("id", -1))}
	var most: int = maxi(1, floori(room / maxf(_item_kg(town, kind), 0.01)))
	return [kind, int(town.items.crew_gather_take(what, most))]


static func _item_kg(town, item: String) -> float:
	return float(town.items.crew_item_kg(item)) if town.items.has_method("crew_item_kg") else 0.5


# The kilograms the gatherer can still load: the town's handcart's forage.cart_kg once it stands, else forage.carry_kg in his arms.
static func _forage_room(town, t: Dictionary, bag: Dictionary) -> float:
	var fc: Dictionary = town.cfg.get("forage", {})
	var cap: float = float(fc.get("cart_kg", 120.0)) if (t.get("works", []) as Array).has("handcart") else float(fc.get("carry_kg", 20.0))

	for item in bag:
		cap -= _item_kg(town, str(item)) * float(bag[item])

	return cap


# The town's handcart (works.handcart, built in the yard like the wagon) follows the gatherer, a hitch behind him (crew_wagon_follow, no
# horse). Gone (taken down): Pax plans a new one.
static func _cart_follow(town, t: Dictionary, npc: Dictionary) -> void:
	if not (t.get("works", []) as Array).has("handcart") or not town.items.has_method("crew_wagon_follow"):
		return

	var cid: int = town._vehicle_live(t, "handcart")

	if cid < 0 or not bool(town.items.crew_wagon_follow(cid, npc["pos"], -1, float(town.cfg.get("forage", {}).get("cart_step_m", 2.0)))):
		(t["works"] as Array).erase("handcart")
		t["handcart"] = {"state": "site"}
		town._dirty = true
		town._log(t, "the town's handcart is gone; Pax plans a new one")
		return

	var at: Vector3 = town.items.crew_item_pos(cid)
	t["handcart"]["pos"] = [snappedf(at.x, 0.1), snappedf(at.y, 0.1), snappedf(at.z, 0.1)]   # where to look for it after a restart (_vehicle_live)
