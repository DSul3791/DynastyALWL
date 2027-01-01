extends RefCounted

# The town butcher (Town trades design T4b, Dave 22 Dec 2026 04:40Z: "hunters and gatherers, bakers, butchers and each must have a shop"). All in
# person, on the server: he fetches the hunter's whole game from the yard, dresses it at his shop's work spot (carcass.json parts, the same
# rolls a player's knife gets), roasts the raw meat at the town fire (cooking.json: raw meat cooks into roast meat; raw meat does not keep),
# and carries the parts and the roast meat back to the yard's goods piles. Numbers: town.json "butcher", the thread's picks, open to Dave.
# Slice 2 (T4b plan section 5): at his shop's stations he makes the game's own recipes (recipes.json) from the yard's stock: tallow from fat,
# candles from tallow, sea salt from sea water he fills himself at the sea, smoked meat from raw meat and salt. Jerky: he puts raw meat on the
# Drying rack's store and later takes the jerky off (a "dry" row; drying rack plan, 31 Dec 2026: the rack has no recipes, it dries by itself).

const CARCASS_PATH := "res://data/items/carcass.json"
const TownHunt := preload("res://src/stream/town_hunt.gd")
const RECIPES_PATH := "res://data/items/recipes.json"
const DryingRack := preload("res://src/shared/drying_rack.gd")

var town_ref: WeakRef   # the ServerTown (weak: no RefCounted cycle)
var town:
	get:
		return town_ref.get_ref() if town_ref != null else null

var _carcass: Dictionary = {}   # species -> carcass.json row (parts, blows), read once
var _knife_speed: Dictionary = {}   # carcass.json knife_speed, read with _carcass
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
		if not b.has("until"):
			if not rec.has("knife") and not bool(rec.get("knife_kit", false)):
				rec["knife"] = "stone_knife"   # his own stone knife, the kit a hire brings (as the workers' stone tools, _start_tools)
				rec["knife_kit"] = true
			elif not rec.has("knife") and (town.hunt._fetch_for(b) == "knife" or (town.hunt._have(t, "stone") >= 1 and town.hunt._have(t, "stick") >= 1)):
				var got: Variant = town.hunt._fetch(t, rec, npc, b, TownHunt.KNIFE_NEEDS, "knife")   # his next stone knife by hand (recipes.json stone_knife): the goods taken at the piles by the fire in person

				if got is Dictionary:
					return got

				if bool(got):
					rec["knife"] = "stone_knife"
					town._log(t, "%s made a stone knife by the fire" % str(rec.get("name", "")))
			elif not rec.has("knife") and t.has("yard") and town._yard_count(t, "stone") >= 1 and town._yard_count(t, "stick") >= 1:
				var yd: Vector3 = town._v3(Vector2(float(t["yard"]["x"]), float(t["yard"]["z"])))   # or from the yard's goods, taken there in person

				if _far(npc, yd, 4.0):
					return {"goal": town._via_road(rec, npc, yd), "mps": 1.3}

				town._yard_take(t, "stone", 1)
				town._yard_take(t, "stick", 1)
				rec["knife"] = "stone_knife"
				town._log(t, "%s made a stone knife at the yard" % str(rec.get("name", "")))

			if not rec.has("knife"):   # no knife and nothing to make one from: the whole game waits in his hands
				if not pack.is_empty() and t.has("yard"):   # what he dressed before goes to the yard, carried in person (it does not wait with him)
					var yard: Vector3 = town._v3(Vector2(float(t["yard"]["x"]), float(t["yard"]["z"])))

					if _far(npc, yard, 4.0):
						return {"goal": town._via_road(rec, npc, yard), "mps": 1.3}

					_unpack(t, rec, pack)
					return {"work": true}

		var shop: Vector3 = work_spot(t)

		if shop == Vector3.INF:
			shop = town.fire_spot(rec)   # no shop (taken down): he dresses what he holds by the town fire

		if _far(npc, shop, 0.8):
			return {"goal": town._via_road(rec, npc, shop), "mps": 1.3}

		var species: String = str(bc.get("whole", {}).get(str(hands[0]), ""))

		if not b.has("until"):
			if not rec.has("knife"):
				return {"work": false}   # he waits at his shop with the game in hand

			var blows: int = TownHunt.knife_blows(town, rec, int(_row(species).get("blows", 2)), _knife_speed)   # NPC same rules: a knife in hand, its speed and wear
			b["until"] = town._now() + float(bc.get("dress_s", 300.0)) * float(blows)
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

	if not b.has("roast") and int(pack.get("raw_meat", 0)) > 0:   # what jerky and smoked meat want goes to the yard raw; the rest is roasted
		var raw: int = int(pack["raw_meat"]) - mini(int(pack["raw_meat"]), meat_wanted(t))

		if raw > 0:
			b["roast"] = raw   # fixed for this roast: its time and its count match (gate review #2830)
			town._dirty = true

	if b.has("roast"):   # 2. the raw meat roasted at the town fire, roast_s a piece
		var raw: int = int(b["roast"])
		var fire: Vector3 = town.fire_spot(rec)

		if _far(npc, fire, 0.8):
			return {"goal": town._via_road(rec, npc, fire), "mps": 1.3}

		if not b.has("until"):
			b["until"] = town._now() + float(bc.get("roast_s", 240.0)) * float(raw)
			town._dirty = true

		if town._now() >= float(b["until"]):
			raw = mini(raw, int(pack.get("raw_meat", 0)))
			pack["raw_meat"] = int(pack.get("raw_meat", 0)) - raw

			if int(pack["raw_meat"]) <= 0:
				pack.erase("raw_meat")

			pack["roast_meat"] = int(pack.get("roast_meat", 0)) + raw
			b.erase("until")
			b.erase("roast")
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
		_unpack(t, rec, pack)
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


# At the yard: his pack onto the goods piles.
func _unpack(t: Dictionary, rec: Dictionary, pack: Dictionary) -> void:
	for id in pack:
		town._yard_goods(t, str(town.items.town_item_number(str(id))), int(pack[id]))

	town._log(t, "%s brought in %s" % [str(rec.get("name", "")), ", ".join(pack.keys().map(func(id): return "%d %s" % [int(pack[id]), str(id).replace("_", " ")]))])
	pack.clear()
	town._dirty = true


# The first recipe of butcher.recipes he can make now: its station stands (or it needs none), its fuel and inputs are in stock (sea water:
# he has his bucket, or the stock the bucket's goods, and the town knows the sea), and its product on the yard is under its keep. {} for none.
func next_recipe(t: Dictionary, b: Dictionary) -> Dictionary:
	for row in town.cfg.get("butcher", {}).get("recipes", []):
		var r: Dictionary = _row_recipe(row)

		if r.is_empty() or (r.get("gives", []) as Array).size() < 2:
			continue

		if r.has("dry") and _can_work(t, row) and town.items.crew_store_count(_rack_id(t, row), str(r["gives"][0])) > 0:
			return {"row": row, "r": r, "sets": _sets(t, b, r, int(row.get("batch", 4))) if town._yard_count(t, str(r["gives"][0])) < int(row.get("keep", 20)) and not _rack_full(t, row) else 0}   # dried on the rack: he takes it off (and puts on more raw meat if the stock has it)

		if town._yard_count(t, str(r["gives"][0])) >= int(row.get("keep", 20)) or not _can_work(t, row) or _rack_full(t, row):
			continue

		var sets: int = _sets(t, b, r, int(row.get("batch", 4)))

		if sets > 0:
			return {"row": row, "r": r, "sets": sets}

	return {}


# Its station stands and its fuel is on the yard.
func _can_work(t: Dictionary, row: Dictionary) -> bool:
	return station_spot(t, str(row.get("work", ""))) != Vector3.INF and (str(row.get("fuel", "")) == "" or town._yard_count(t, str(row["fuel"])) >= 1)


# How many sets of r's needs the stock (and the sea) gives, up to `most`.
func _sets(t: Dictionary, b: Dictionary, r: Dictionary, most: int) -> int:
	var sets: int = most

	for need in r.get("needs", []):
		var item: String = str(need[0])
		var n: int = maxi(int(need[1]), 1)

		if item == "sea_water":
			if sea_spot(t) == Vector3.INF or not (bool(b.get("bucket", false)) or _bucket_goods(t)):
				return 0

			continue   # filled at the sea, as many as the batch wants

		sets = mini(sets, floori(float(_count(t, item)) / float(n)))

	return sets


func _bucket_goods(t: Dictionary) -> bool:
	for need in _recipe(str(town.cfg.get("butcher", {}).get("bucket_recipe", "bucket"))).get("needs", []):
		if _count(t, str(need[0])) < int(need[1]):
			return false

	return true


# The town's stock of `item`: the yard's goods piles; a raw good (stone, stick, plant fibre) on its camp pile too; twine from the town's kit,
# or twisted from the fibre pile (recipes.json twine), as the hunter's (gate review #2830: twine and fibre never reach the yard).
func _count(t: Dictionary, item: String) -> int:
	var n: int = town._yard_count(t, item)

	if town.RAW.has(item):
		n += town._camp_has(t, item)

	if item == "twine":
		n += int(t.get("kit", {}).get("twine", 0)) + floori(float(town._camp_has(t, "plant_fibre")) / float(town._twine_fibre()))

	return n


# What of `n` the yard (and the town's twine kit) gives now: taken. The rest the piles by the fire can give goes on `camp` as rows to fetch
# there in person (NPC same rules, Dave 23 Dec 2026: nothing taken from afar): a raw good from its pile, twine as plant fibre to twist.
func _take_yard(t: Dictionary, item: String, n: int, camp: Array, tag: String) -> int:
	var got: int = town._yard_take(t, item, n)

	if got < n and item == "twine":
		var kit: Dictionary = t.get("kit", {})
		var k: int = mini(int(kit.get("twine", 0)), n - got)
		kit["twine"] = int(kit.get("twine", 0)) - k
		t["kit"] = kit
		got += k

		var twists: int = mini(n - got, floori(float(town._camp_has(t, "plant_fibre")) / float(town._twine_fibre())))

		if twists > 0:
			camp.append([tag, "twine", "plant_fibre", twists * town._twine_fibre()])
	elif got < n and town.RAW.has(item) and town._camp_has(t, item) > 0:
		camp.append([tag, item, item, mini(n - got, town._camp_has(t, item))])

	return got


# At the piles by the fire: the job's camp rows taken in person, one pile at a time. {} when none is left; false when a pile ran short.
func _camp_fetch(t: Dictionary, rec: Dictionary, b: Dictionary, npc: Dictionary) -> Variant:
	var job: Dictionary = b["job"]
	var camp: Array = job.get("camp", [])

	while not camp.is_empty():
		var row: Array = camp[0]
		var at: Vector3 = town._camp_pile_spot(t, str(row[2]))

		if _far(npc, at, 2.0):
			return {"goal": town._via_road(rec, npc, at), "mps": 1.3}

		var got: int = town._camp_take(t, str(row[2]), int(row[3]))
		camp.pop_front()
		town._dirty = true

		if got < int(row[3]):
			if got > 0:
				town._camp_put(t, str(row[2]), got)   # a short pile: what he took goes back on it

			return false

		var n: int = got if str(row[1]) == str(row[2]) else floori(float(got) / float(town._twine_fibre()))   # twine twisted from the fibre

		var into: Dictionary = job["took"] if str(row[0]) == "job" else job.get("bucket_took", {})
		into[str(row[1])] = int(into.get(str(row[1]), 0)) + n   # recorded: a cancel gives it back
		job["bucket_took" if str(row[0]) != "job" else "took"] = into

	if bool(job.get("bucket_due", false)):
		job.erase("bucket_due")
		b["bucket"] = true
		town._log(t, "the butcher made his bucket")

	return {}


# The raw meat jerky and smoked meat can take now (station, fuel, salt in stock, under the keep; the salt shared between them): it stays raw.
func meat_wanted(t: Dictionary) -> int:
	var n: int = 0
	var salt_left: int = _count(t, "sea_salt")

	for row in town.cfg.get("butcher", {}).get("recipes", []):
		var r: Dictionary = _row_recipe(row)
		var meat: int = 0
		var salt: int = 0

		for need in r.get("needs", []):
			meat += int(need[1]) if str(need[0]) == "raw_meat" else 0
			salt += int(need[1]) if str(need[0]) == "sea_salt" else 0

		if meat == 0 or (r.get("gives", []) as Array).size() < 2 or not _can_work(t, row) or _rack_full(t, row):
			continue

		if town._yard_count(t, str(r["gives"][0])) >= int(row.get("keep", 20)):
			continue

		var sets: int = int(row.get("batch", 4)) if salt == 0 else mini(int(row.get("batch", 4)), floori(float(salt_left) / float(salt)))
		salt_left -= sets * salt
		n += sets * meat

	return n


# At the yard: the next recipe's inputs out of stock (the bucket made first when the salt wants it), into b.job with what was taken.
func start_recipe(t: Dictionary, b: Dictionary) -> void:
	var nx: Dictionary = next_recipe(t, b)

	if nx.is_empty():
		return

	var r: Dictionary = nx["r"]
	var row: Dictionary = nx["row"]
	var sets: int = int(nx["sets"])
	var sea: int = 0
	var took: Dictionary = {}
	var camp: Array = []   # [for, need item, pile item, count]: what the piles by the fire give, fetched there in person (make_step)

	for need in r.get("needs", []):
		if str(need[0]) == "sea_water":
			sea = int(need[1]) * sets
			continue

		took[str(need[0])] = _take_yard(t, str(need[0]), int(need[1]) * sets, camp, "job")

	var bucket_due: bool = sea > 0 and not bool(b.get("bucket", false))
	var bucket_took: Dictionary = {}

	if bucket_due:
		for need in _recipe(str(town.cfg.get("butcher", {}).get("bucket_recipe", "bucket"))).get("needs", []):
			bucket_took[str(need[0])] = _take_yard(t, str(need[0]), int(need[1]), camp, "bucket")   # his own bucket, made from the town's goods (no goods out of the air)

	if str(row.get("fuel", "")) != "":
		took[str(row["fuel"])] = int(took.get(str(row["fuel"]), 0)) + town._yard_take(t, str(row["fuel"]), 1)

	b["job"] = {"recipe": str(row.get("recipe", "jerky_on_the_rack" if row.has("dry") else "")), "dry": str(r.get("dry", "")), "into": str(r["gives"][0]), "work": str(row.get("work", "")), "sets": sets, "sea": sea, "filled": 0, "took": took, "camp": camp, "bucket_due": bucket_due, "bucket_took": bucket_took,
		"give_up": town._now() + float(town.cfg.get("butcher", {}).get("job_most_s", 14400.0)), "day": town._day(town._now())}   # day: a job started at the shift's last tick gets a new give-up the next morning
	town._dirty = true


# The job ends without its product (its station or the sea gone, its recipe retired, or past job_most_s): what he took goes back to the yard.
func _cancel_job(t: Dictionary, b: Dictionary, why: String) -> void:
	var took: Dictionary = (b.get("job", {}).get("took", {}) as Dictionary).duplicate()

	if bool(b.get("job", {}).get("bucket_due", false)):   # the bucket not made yet: its goods go back too
		var bt: Dictionary = b["job"].get("bucket_took", {})

		for id in bt:
			took[id] = int(took.get(id, 0)) + int(bt[id])

	for id in took:
		if int(took[id]) > 0:
			town._yard_goods(t, str(town.items.town_item_number(str(id))), int(took[id]))

	town._log(t, "the butcher stopped his %s (%s)" % [str(b.get("job", {}).get("recipe", "")).replace("_", " "), why])
	b.erase("job")
	town._dirty = true


# A recipe under way: to the sea for the sea water first (filled in one visit), then to its station, craft_s x time_x game seconds a set, then
# the products in his pack.
func make_step(t: Dictionary, rec: Dictionary, b: Dictionary, npc: Dictionary) -> Dictionary:
	var job: Dictionary = b.get("job", {})

	if job.is_empty():
		return {}

	if str(job.get("dry", "")) != "":
		return _dry_step(t, rec, b, npc, job)

	var bc: Dictionary = town.cfg.get("butcher", {})
	var r: Dictionary = _recipe(str(job.get("recipe", "")))

	if r.is_empty() or (r.get("gives", []) as Array).size() < 2:
		_cancel_job(t, b, "no such recipe")
		return {}

	var today: int = town._day(town._now())

	if int(job.get("day", today)) == today - 1:   # only the night just past: a job stuck longer still ends; a job left at the shift's end (town audit 22 Dec 2026: the night is longer than job_most_s, so it ended every morning)
		job["give_up"] = town._now() + float(bc.get("job_most_s", 14400.0))   # a new day's give-up time; a craft under way finished overnight

	job["day"] = today

	if town._now() >= float(job.get("give_up", INF)):
		_cancel_job(t, b, "it took too long")
		return {}

	var at: Vector3 = station_spot(t, str(job.get("work", "")))

	if at == Vector3.INF:
		_cancel_job(t, b, "its station is gone")
		return {}

	if not (job.get("camp", []) as Array).is_empty() or bool(job.get("bucket_due", false)):
		var fetch: Variant = _camp_fetch(t, rec, b, npc)

		if fetch is bool:
			_cancel_job(t, b, "the goods by the fire ran short")
			return {}

		if not (fetch as Dictionary).is_empty():
			return fetch

	if int(job.get("filled", 0)) < int(job.get("sea", 0)):
		var sea: Vector3 = sea_spot(t)

		if sea == Vector3.INF:
			_cancel_job(t, b, "no sea edge he can wade to")
			return {}

		if _far(npc, sea, 1.5):
			return {"goal": town._via_road(rec, npc, sea), "mps": 1.3}

		if not job.has("until"):
			job["until"] = town._now() + float(bc.get("fill_s", 20.0)) * float(job["sea"])

		if town._now() >= float(job["until"]):
			job["filled"] = int(job["sea"])
			job.erase("until")

		town._dirty = true
		return {"work": true}

	if _far(npc, at, 1.2):
		return {"goal": town._via_road(rec, npc, at), "mps": 1.3}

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


# A "dry" job at the Drying rack: he walks there, takes off what has dried (into his pack, for the yard), and puts the raw meat he took on
# the rack's store (server_items.crew_dry_put: the rack's weight and whole batches, its drying clock). What does not fit goes in his pack.
func _dry_step(t: Dictionary, rec: Dictionary, b: Dictionary, npc: Dictionary, job: Dictionary) -> Dictionary:
	var at: Vector3 = station_spot(t, str(job.get("work", "")))
	var id: int = _rack_id(t, job)

	if at == Vector3.INF or id < 0:
		_cancel_job(t, b, "its station is gone")
		return {}

	var today: int = town._day(town._now())

	if int(job.get("day", today)) == today - 1:   # a job left at the shift's end goes on the next day (as make_step)
		job["give_up"] = town._now() + float(town.cfg.get("butcher", {}).get("job_most_s", 14400.0))

	job["day"] = today

	if town._now() >= float(job.get("give_up", INF)):
		_cancel_job(t, b, "it took too long")
		return {}

	if _far(npc, at, 1.2):
		return {"goal": town._via_road(rec, npc, at), "mps": 1.3}

	var pack: Dictionary = b.get("pack", {})
	var raw: String = str(job["dry"])
	var into: String = str(job.get("into", ""))
	var got: int = town.items.crew_store_take(id, into, 1 << 20) if into != "" else 0
	town.items.crew_store_take(id, "rotten_food", 1 << 20)   # meat that rotted on the rack (rain paused it too long) goes out, so it never fills the rack for good   # shortcut: thrown away, not carried to a midden

	if got > 0:
		pack[into] = int(pack.get(into, 0)) + got

	var n: int = int(job.get("took", {}).get(raw, 0))
	var left: int = n - (int(town.items.crew_dry_put(id, raw, n)) if n > 0 else 0)

	if left > 0:
		pack[raw] = int(pack.get(raw, 0)) + left   # the rack is full: the raw meat goes back to the yard with him
		t[str(job.get("work", ""))]["full_until"] = town._now() + float(town.cfg.get("butcher", {}).get("rack_full_s", 14400.0))   # no more trips with meat until it has dried some

	b["pack"] = pack
	b.erase("job")
	town._dirty = true
	return {"work": true}


# A "dry" row's rack was full at his last put (works[w].full_until): no raw meat is kept for it until then.
func _rack_full(t: Dictionary, row: Dictionary) -> bool:
	return str(row.get("dry", "")) != "" and town._now() < float(t.get(str(row.get("work", "")), {}).get("full_until", -INF))


# The built store id of a row's (or job's) station: works[w].id, -1 when none.
func _rack_id(t: Dictionary, row: Dictionary) -> int:
	return int(t.get(str(row.get("work", "")), {}).get("id", -1))


# A butcher.recipes row's recipe: recipes.json, or for a "dry" row the Drying rack's rule (drying.json: need_of raw in, give_of dried out).
func _row_recipe(row: Dictionary) -> Dictionary:
	var raw: String = str(row.get("dry", ""))

	if raw == "":
		return _recipe(str(row.get("recipe", "")))

	var into: String = str(DryingRack.data().get("rows", {}).get(raw, {}).get("into", ""))
	return {} if into == "" else {"needs": [[raw, DryingRack.need_of(raw)]], "gives": [into, DryingRack.give_of(raw)], "dry": raw}


# Where a station of the shop stands (works[w].spot, or its build site's spot): Vector3.INF before it is built. "" = the shop's work spot.
func station_spot(t: Dictionary, w: String) -> Vector3:
	if w == "":
		return work_spot(t)

	var s: Dictionary = t.get(w, {})

	if str(s.get("state", "")) != "built":
		return Vector3.INF

	var at: Array = s.get("spot", s.get("at", []))
	return town._v3(Vector2(float(at[0]), float(at[1]))) if at.size() >= 2 else Vector3.INF


# The sea edge he fills at: from the town's sea place (the first sea sample the scan found, maybe some way out) back toward the centre, 1 m
# a look, to the first spot no deeper than wade_m (an NPC does not walk into deep water); found once and kept (t.butcher_sea). INF: none.
func sea_spot(t: Dictionary) -> Vector3:
	if t.has("butcher_sea"):
		var k: Array = t["butcher_sea"]
		return town._v3(Vector2(float(k[0]), float(k[1]))) if k.size() >= 2 else Vector3.INF

	var p: Array = t.get("places", {}).get("sea", [])

	if p.size() < 2:
		return Vector3.INF

	var sea: Vector2 = Vector2(float(p[0]), float(p[1]))
	var mid: Vector2 = Vector2(float(t.get("x", sea.x)), float(t.get("z", sea.y)))
	var dir: Vector2 = (mid - sea).normalized() if mid != sea else Vector2.ZERO
	var bc: Dictionary = town.cfg.get("butcher", {})
	var at: Vector2 = sea + dir * float(bc.get("sea_back_m", 3.0))
	var found: Array = []

	for _i in int(bc.get("sea_look_m", 40)):
		var y: Vector3 = town._v3(at)

		if not town.water_depth.is_valid() or float(town.water_depth.call(y)) <= float(bc.get("wade_m", 0.5)):
			found = [at.x, at.y]
			break

		at += dir

	t["butcher_sea"] = found
	town._dirty = true
	return Vector3.INF if found.is_empty() else town._v3(Vector2(float(found[0]), float(found[1])))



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
		var n: int = _rng.randi_range(int(part[1]), int(part[2]))   # luck-exempt: an NPC's own work, no player takes part

		if n > 0:
			out.append([str(part[0]), n])

	return out


func _row(species: String) -> Dictionary:
	if _carcass.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CARCASS_PATH))
		_carcass = parsed.get("species", {}) if typeof(parsed) == TYPE_DICTIONARY else {}
		_knife_speed = parsed.get("knife_speed", {}) if typeof(parsed) == TYPE_DICTIONARY else {}

	return _carcass.get(species, {})


func _recipe(key: String) -> Dictionary:
	if _recipes.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(RECIPES_PATH))
		_recipes = parsed.get("recipes", {}) if typeof(parsed) == TYPE_DICTIONARY else {}

	var r: Dictionary = _recipes.get(key, {})
	return {} if bool(r.get("retired", false)) else r


func _far(npc: Dictionary, at: Vector3, m: float) -> bool:
	return Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > m
