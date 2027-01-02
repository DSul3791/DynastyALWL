extends RefCounted

# Town logistics, slice L1b: the road camp at a drop-off site (plan /mnt/project-files/design/TOWN_LOGISTICS_PLAN.md v3.4, section 3.3).
# Dave 28 Dec 2026 22:58Z: "some sort of a structure built at the work camp site just to give the workers a place out of the weather to sleep";
# 23:00Z: "without hunters the town doesnt have hides to make tents yet so leantos might work"; 23:01Z: "two leantos facing a campfire will cover
# two workers so set up a couple of campfires and place leantos facing either side"; "put a bed in each leanto".
# - At the shift's end (ServerTown._stop_orders): a worker with a far-front camp (rec camp_at, ServerTown._note_front) belongs to the nearest
#   done drop-off site within road_camp.drop_m of his front (rec camp_drop). No done site that near: the old ring off his front (no change).
# - Each site with camp workers gets one pair for each 2 of them: a Campfire with a Lean-to on each side, both open to the fire (the bandit
#   camp's turn rule, server_bandits.gd _plan). The pairs stand in a row past the loop's far side (away from the road), outside the wagon loop.
#   The fire and the lean-tos go in as one build order (blueprint sites, built with the hammer from the yard's goods as any town build:
#   R-NPC-SAME-RULES); once both lean-tos stand, a second order lays a Straw - Bed in each.
# - Off shift at the camp (ServerTown._front_camp): his bed in his lean-to; with no bed yet, his lean-to; with no lean-to yet, the ground by
#   his fire. Meals by his fire.
# Slice L1c (plan 3.3.1, 3.3.5-3.3.9):
# - No done drop-off site within drop_m of a camp worker's front: Pax lays one (ServerTown._plan_drop, area 200 + n) on the done road piece
#   nearest the front, at most one a road piece; the camp waits on the ground off his front until the workers make it.
# - Camp food: piles by the first fire (one a food). The day's meal charge (ServerTown._account_day) takes a day's kcal (TownFood) from them for a camp
#   worker: one charge, as now. Empty: the town larder, as before (his pack, paid as now).
# - Fill: at the shift's end, a camp under order_days of its crew's meals sends one worker to fetch: off shift (his own time) he walks to the
#   larder pile with the most food (the old camp's food first, after a move), takes carry_kg of it, walks back and piles it by the fire.
# - Moves: each shift's end puts each worker at the nearest done site to his front, so the camp follows the front; old fires, lean-tos and
#   beds stay (halts), and an old camp's food is fetched forward first.
# Slice L1d: a "Road camp" mark on a player's map near a camp in use (marks_near).
# Thread picks, open to Dave: the distances, the order's prio, at most road_camp.most_pairs pairs a site, order_days, carry_kg.
# Shortcuts: the food lies in piles, not a crate; the camp's food is not counted in the town larder (Tom's food buys); the handcart and the
# wagon do not bring camp food yet (slice L2).


const TownFood := preload("res://src/stream/town_food.gd")   # camp meals and the fetch by kcal (food plan F1b)


static func _c(town) -> Dictionary:
	return town.cfg.get("road_camp", {})


# A far-front camp hand's order (ServerTown._take_order; town thread, Lane A 7631744e: the last Mountain Rd piece had 1-2 hands a day d6-d11,
# mostly a new one each day after a 1.5 km walk, while the stage held the hall, logging and mining). A worker with a camp (rec camp_at) takes
# the open road piece nearest his camp, within front_camp.far_m of it: a free one first, else he helps the one with the fewest hands, up to
# road_camp.piece_hands (default 4). None near: `pick` (the board's usual pick).
static func front_pick(town, t: Dictionary, rec: Dictionary, pick: Dictionary) -> Dictionary:
	if not rec.has("camp_at") or str(rec.get("role", "")) != "worker" or (str(pick.get("kind", "")) == "road" and _near_camp(town, rec, pick) < INF):
		return pick

	var best: Dictionary = {}
	var best_key: Array = []

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) != "road" or str(job.get("state", "")) == "done" or (job.get("workers", []) as Array).size() >= int(_c(town).get("piece_hands", 4)):
			continue

		if town._is_mine_road(job) and town._road_stage(t) == "mountain":
			continue   # a mine road takes no Mountain Rd hand (ServerTown._take_order, Lane A 656d3011)

		var d: float = _near_camp(town, rec, job)

		if d == INF or int(job.get("blocked_day", -1)) >= town._day(town._now()) or float((rec.get("chk_hold", {}) as Dictionary).get(str(job.get("id", "")), -1.0)) > town._now():
			continue

		if town._waits_for_roads(t, job) or not town._claimable(t, job) or not town.has_tool(rec, town._tool_kind(rec, job)):
			continue

		var key: Array = [(job.get("workers", []) as Array).size(), d]

		if best.is_empty() or key < best_key:
			best = job
			best_key = key

	return pick if best.is_empty() else best


# How far road order `job` lies from camp hand `rec`'s front (rec camp_at); INF past front_camp.far_m or with no ends.
static func _near_camp(town, rec: Dictionary, job: Dictionary) -> float:
	if not job.has("a") or not job.has("b"):
		return INF

	var front: Vector2 = Vector2(float(rec["camp_at"][0]), float(rec["camp_at"][1]))
	var mid: Vector2 = (Vector2(float(job["a"][0]), float(job["a"][1])) + Vector2(float(job["b"][0]), float(job["b"][1]))) * 0.5
	var d: float = mid.distance_to(front)
	return d if d <= float(town.cfg.get("front_camp", {}).get("far_m", 300.0)) else INF


# At the shift's end: the camp workers to their sites; the pairs and beds each site needs laid.
static func plan(town, t: Dictionary) -> void:
	var c: Dictionary = _c(town)

	if c.is_empty() or town.items == null:
		return

	var crews: Dictionary = {}

	for id in t.get("staff", []):
		var rec: Dictionary = town.staff.get(str(id), {})

		if rec.is_empty():
			continue

		var d: Dictionary = _drop_near(town, t, rec) if rec.has("camp_at") else {}

		if d.is_empty() and rec.has("camp_at"):
			_drop_for_camp(town, t, rec)

		if d.is_empty():
			if rec.has("camp_drop"):
				rec.erase("camp_drop")
				town._dirty = true

			continue

		if int(rec.get("camp_drop", -1)) != int(d["id"]):
			rec["camp_drop"] = int(d["id"])
			town._dirty = true

		if not crews.has(str(d["id"])):
			crews[str(d["id"])] = []

		(crews[str(d["id"])] as Array).append(str(id))

	var camps: Dictionary = t.get("road_camps", {})

	for key in crews:
		var d: Dictionary = town._drop_of(t, int(key))
		var camp: Dictionary = camps.get(key, {"pairs": []})
		var want: int = mini(ceili(float((crews[key] as Array).size()) / 2.0), int(c.get("most_pairs", 6)))

		var today: int = town._day(town._now())

		while (camp["pairs"] as Array).size() < want and int(camp.get("fail_day", -1)) != today:   # live 16460 d133-135: one refused spot was tried 29,107 times
			var k: int = int(camp.get("skip", 0))   # the next spot along the row: a spot Pax could not use is passed over
			var used: Array = (camp["pairs"] as Array).map(func(p): return str(p.get("works", "")))

			if k >= int(c.get("most_pairs", 6)) * 2:
				camp["fail_day"] = today   # past the last spot: from the first spot again tomorrow
				camp["skip"] = 0
				break

			if used.has("rcamp%d_%d" % [int(d["id"]), k + 1]):
				camp["skip"] = k + 1   # a pair stands there already
				continue

			var pair: Dictionary = _lay_pair(town, t, d, k)

			camp["skip"] = k + 1

			if pair.is_empty():
				camp["fail_day"] = today   # refused: the next spot along the row tomorrow (one try a day, not each plan)
				break

			(camp["pairs"] as Array).append(pair)

		for pair in camp["pairs"]:
			_lay_beds(town, t, d, pair)

		camps[key] = camp
		town._dirty = true
		_order_food(town, t, key, camp, crews[key])

	if not camps.is_empty():
		t["road_camps"] = camps


# The nearest drop-off site the workers have made, within road_camp.drop_m of the worker's front; {} none.
static func _drop_near(town, t: Dictionary, rec: Dictionary) -> Dictionary:
	var front: Vector2 = Vector2(float(rec["camp_at"][0]), float(rec["camp_at"][1]))
	var best: Dictionary = {}
	var best_d: float = float(_c(town).get("drop_m", 300.0))

	for d in t.get("drops", []):
		if not town._done(t, "%s_drop%d" % [t["id"], int(d["id"])]):
			continue

		var dist: float = front.distance_to(Vector2(float(d["x"]), float(d["z"])))

		if dist <= best_d:
			best_d = dist
			best = d

	return best


# Pair k's fire: past the loop's far side (back_m beyond the track), the pairs along the row pair_gap_m apart (0, +1, -1, +2, ...).
static func fire_at(town, d: Dictionary, k: int) -> Vector2:
	var c: Dictionary = _c(town)
	var out: Vector2 = Vector2.from_angle(float(d["far"]))
	var row: Vector2 = out.orthogonal()
	var step: float = float(ceili(float(k) / 2.0)) * (1.0 if k % 2 == 1 else -1.0)
	return Vector2(float(d["x"]), float(d["z"])) + out * (float(d["r"]) + float(c.get("back_m", 9.0))) + row * step * float(c.get("pair_gap_m", 16.0))


# The two lean-tos of a fire, one each side along the row, each open to the fire: [[spot, yaw degrees], [spot, yaw degrees]]. Yaw as the
# bandit camps (server_bandits.gd _plan): the open side (+z, BuildingLook.leanto) turned to the fire.
static func lean_tos(town, d: Dictionary, fire: Vector2) -> Array:
	var row: Vector2 = Vector2.from_angle(float(d["far"])).orthogonal()
	var out: Array = []

	for s in [1.0, -1.0]:
		var angle: float = rad_to_deg((row * s).angle())
		out.append([fire + row * s * float(_c(town).get("lean_to_m", 5.0)), posmod(int(round(270.0 - angle)), 360)])

	return out


# Lays pair k (a fire and its two lean-tos) as blueprint sites and opens the build order for them. {} when the fire cannot be laid.
static func _lay_pair(town, t: Dictionary, d: Dictionary, k: int) -> Dictionary:
	var fire: Vector2 = fire_at(town, d, k)
	var rows: Array = _place(town, t, [["campfire", fire, 0]])   # the fire first: no lean-to sites without their fire

	if rows.is_empty():
		town._log(t, "Pax could not lay the road camp's fire %d at drop-off site %d" % [k + 1, int(d["id"])])
		return {}

	fire = Vector2(float(rows[0][1]), float(rows[0][2]))   # where it really went (a step aside round a tree)
	var want: Array = []

	for lt in lean_tos(town, d, fire):
		want.append(["lean_to", lt[0], int(lt[1])])

	rows.append_array(_place(town, t, want))

	var w: String = "rcamp%d_%d" % [int(d["id"]), k + 1]
	var tos: Array = []

	for r in rows:
		if str(r[4]) == "lean_to":
			tos.append([r[1], r[2], r[5]])

	_open(town, t, w, "the road camp %d, fire %d" % [int(d["id"]), k + 1], rows, ["%s_drop%d" % [t["id"], int(d["id"])]])
	town._log(t, "Pax: road camp at drop-off site %d, fire %d with %d lean-tos" % [int(d["id"]), k + 1, tos.size()])
	return {"fire": [snappedf(fire.x, 0.1), snappedf(fire.y, 0.1)], "tos": tos, "works": w, "beds": []}


# Once the pair's lean-tos stand: a Straw - Bed in each (a bed may lie inside a lean-to: PlacementRules.bed_in_shelter), as one build order.
static func _lay_beds(town, t: Dictionary, _d: Dictionary, pair: Dictionary) -> void:
	if not (pair.get("beds", []) as Array).is_empty() or str(t.get(str(pair["works"]), {}).get("state", "")) != "built" or (pair["tos"] as Array).is_empty():
		return

	var fire: Vector2 = Vector2(float(pair["fire"][0]), float(pair["fire"][1]))
	var want: Array = []

	for lt in pair["tos"]:
		want.append(["straw_bed", bed_at(town, fire, lt), int(lt[2])])

	var rows: Array = _place(town, t, want)

	if rows.is_empty():
		town._log(t, "Pax could not lay the beds of %s" % str(pair["works"]))
		return

	var w: String = "%s_beds" % str(pair["works"])
	_open(town, t, w, "the road camp beds (%s)" % str(pair["works"]), rows, [])

	for r in rows:
		(pair["beds"] as Array).append([r[1], r[2]])


# A bed's spot in a lean-to: its middle, bed_back_m further from the fire (under the roof).
static func bed_at(town, fire: Vector2, lt: Array) -> Vector2:
	var at: Vector2 = Vector2(float(lt[0]), float(lt[1]))
	return at + (at - fire).normalized() * float(_c(town).get("bed_back_m", 0.8))


# Blueprint sites for `want` ([blueprint id, spot, yaw]), each tried at the spot and a step aside (a tree in the way: as _plan_camp).
# Rows [world id, x, z, ground y, blueprint id, yaw] of those laid.
static func _place(town, t: Dictionary, want: Array) -> Array:
	var rows: Array = []

	for w in want:
		for nudge in [Vector2.ZERO, Vector2(1.5, 0.0), Vector2(-1.5, 0.0), Vector2(0.0, 1.5), Vector2(0.0, -1.5)]:
			var at: Vector2 = (w[1] as Vector2) + nudge
			var got: Dictionary = town.items.crew_place_site(str(w[0]), town._v3(at), int(w[2]), str(t["id"]))

			if got.has("id"):
				rows.append([int(got["id"]), snappedf(at.x, 0.1), snappedf(at.y, 0.1), float(got.get("y", 0.0)), str(w[0]), int(w[2])])
				break

	return rows


# A build order for the laid sites (the shape of the town camp's, town_camp.gd _plan_camp, without its camp-only goods rule).
static func _open(town, t: Dictionary, w: String, name: String, rows: Array, after: Array) -> void:
	var sites: Array = []

	for r in rows:
		sites.append([r[0], r[1], r[2], r[3]])

	var first: Array = sites.pop_front()
	t[w] = {"state": "placing"}
	(t["jobs"] as Array).append({"id": "%s_%s" % [t["id"], w], "kind": "build", "works": w, "name": name, "state": "open", "workers": [], "after": after,
		"prio": int(_c(town).get("prio", 300)), "site": int(first[0]), "at": [float(first[1]), float(first[2])], "y": float(first[3]), "sites": sites, "stock": {}, "spare": {}})


# Off shift at a far front: where the camp worker sleeps and which way he faces at meals. [spot Vector3, fire Vector3], or [] when his site
# has no pair for him (the old ring off his front).
static func camp_spot(town, t: Dictionary, rec: Dictionary) -> Array:
	if _c(town).is_empty() or not rec.has("camp_drop"):
		return []

	var pairs: Array = t.get("road_camps", {}).get(str(int(rec["camp_drop"])), {}).get("pairs", [])
	var crew: Array = (t.get("staff", []) as Array).filter(func(id): return int(town.staff.get(str(id), {}).get("camp_drop", -1)) == int(rec["camp_drop"]))
	var i: int = crew.find(str(rec["id"]))

	if i < 0 or floori(float(i) / 2.0) >= pairs.size():
		return []

	var pair: Dictionary = pairs[floori(float(i) / 2.0)]
	var fire: Vector2 = Vector2(float(pair["fire"][0]), float(pair["fire"][1]))
	var side: int = i % 2
	var beds: Array = pair.get("beds", [])
	var tos: Array = pair.get("tos", [])
	var spot: Vector2

	if side < beds.size() and str(t.get("%s_beds" % str(pair["works"]), {}).get("state", "")) == "built":
		spot = Vector2(float(beds[side][0]), float(beds[side][1]))   # his bed in his lean-to
	elif side < tos.size() and str(t.get(str(pair["works"]), {}).get("state", "")) == "built":
		spot = Vector2(float(tos[side][0]), float(tos[side][1]))   # under his lean-to, no bed yet
	else:
		var row: Vector2 = Vector2.from_angle(float(town._drop_of(t, int(rec["camp_drop"])).get("far", 0.0))).orthogonal()
		spot = fire + row * (1.0 if side == 0 else -1.0) * float(_c(town).get("ground_m", 2.5))   # the ground by his fire (the first nights)

	return [town._v3(spot), town._v3(fire)]


# --- L1c: a drop-off site for a camp; camp food. ---

# Pax lays a drop-off site for a camp worker's front with none near: on the done road piece whose end lies nearest the front, within drop_m.
# Once a road piece (t.camp_drop_tries "road:k"): a piece with no level ground is not tried again.
static func _drop_for_camp(town, t: Dictionary, rec: Dictionary) -> void:
	var front: Vector2 = Vector2(float(rec["camp_at"][0]), float(rec["camp_at"][1]))
	var tried: Dictionary = t.get("camp_drop_tries", {})
	var best: Array = []
	var best_d: float = float(_c(town).get("drop_m", 300.0))

	for road in t.get("roads", []):
		var pts: Array = road.get("points", [])

		for k in range(pts.size() - 1):
			var key: String = "%s:%d" % [str(road.get("to", "")), k]

			if tried.has(key) or not town._done(t, "%s_%s_%d" % [t["id"], str(road.get("to", "")), k + 1]):
				continue

			var dist: float = front.distance_to(Vector2(float(pts[k + 1][0]), float(pts[k + 1][1])))

			if dist <= best_d:
				best_d = dist
				best = [road, k, key]

	if best.is_empty():
		return

	tried[best[2]] = true
	t["camp_drop_tries"] = tried
	t["camp_drops"] = int(t.get("camp_drops", 0)) + 1
	town._plan_drop(t, best[0], int(best[1]), int(best[1]) + 1, 200 + int(t["camp_drops"]))
	town._dirty = true


# The food a camp holds, all kinds.
static func food_held(town, t: Dictionary, camp: Dictionary) -> int:
	var n: int = 0

	for item in camp.get("food", {}):
		n += town.items.crew_pile_count(int(camp["food"][item]), str(t["id"]))

	return n


# A camp worker's day of meals off his camp's piles by kcal (TownFood.day_kcal, the pile with the most kcal first; food plan F1b, was
# forage.meal_items items). False: too little there (the caller uses the town larder, as before).
static func camp_eat(town, t: Dictionary, rec: Dictionary) -> bool:
	var camp: Dictionary = t.get("road_camps", {}).get(str(int(rec.get("camp_drop", -1))), {})

	if _c(town).is_empty() or camp.is_empty() or town.items == null or not TownFood.eat_piles(town, t, camp.get("food", {}), TownFood.day_kcal(town)):
		return false   # a pile emptied mid-take (review #3145): no full meal charged

	t["camp_meals"] = int(t.get("camp_meals", 0)) + 1
	return true


# At the shift's end: a camp under order_days of its crew's meals, with no fetch on the way, sends its first worker to fetch food.
static func _order_food(town, t: Dictionary, _key: String, camp: Dictionary, crew: Array) -> void:
	var want: int = int(_c(town).get("order_days", 2)) * crew.size() * TownFood.day_kcal(town)   # in kcal (food plan F1b)

	if crew.is_empty() or want <= 0 or TownFood.piles_kcal(town, t, camp.get("food", {})) >= want:
		return

	for id in crew:
		if town.staff.get(str(id), {}).has("camp_fetch"):
			return

	town.staff[str(crew[0])]["camp_fetch"] = {"stage": "out"}
	town._dirty = true


# Where a fetch takes its food: [item, pile id, "camp:<key>" | "town" | "yard", spot Vector3], the larder food pile with the most kcal; an old camp
# (no crew now) first. [] none.
static func _food_source(town, t: Dictionary, rec: Dictionary) -> Array:
	var tid: String = str(t["id"])
	var mine: String = str(int(rec.get("camp_drop", -1)))
	var crewed: Dictionary = {}

	for id in t.get("staff", []):
		if town.staff.get(str(id), {}).has("camp_drop"):
			crewed[str(int(town.staff[str(id)]["camp_drop"]))] = true

	var camps: Dictionary = t.get("road_camps", {})

	for key in camps:
		if str(key) == mine or crewed.has(str(key)):
			continue

		for item in camps[key].get("food", {}):
			var pile: int = int(camps[key]["food"][item])

			if town.items.crew_pile_count(pile, tid) > 0:
				return [str(item), pile, "camp:%s" % str(key), town.items.crew_item_pos(pile)]

	var best: Array = []
	var best_n: int = 0

	for item in town._larder_foods():
		var pile: int = int(t.get("camp_piles", {}).get(str(item), -1))
		var n: int = town.items.crew_pile_count(pile, tid) * TownFood.kcal_of(town, str(item)) if pile >= 0 else 0   # the most kcal (food plan F1b)

		if n > best_n:
			best_n = n
			best = [str(item), pile, "town", town.items.crew_item_pos(pile)]

	if not best.is_empty():
		return best   # the piles by the town fire first (the older food), as the larder

	var y: Dictionary = t.get("yard", {})

	for kind in y.get("goods", []):
		var item: String = town.items.town_item_id(int(kind))
		var pile: int = int(y.get("piles", {}).get(kind, -1))
		var n: int = town.items.crew_pile_count(pile, tid) * TownFood.kcal_of(town, item) if pile >= 0 else 0

		if (town._larder_foods() as Array).has(item) and n > best_n:
			best_n = n
			best = [item, pile, "yard", town.items.crew_item_pos(pile)]

	return best


# Off shift at a far front, a worker sent to fetch food: to the source pile, takes carry_kg of it, back to his camp, piles it by the first
# fire. {} when he has no fetch (or it ended).
static func fetch_plan(town, t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var f: Dictionary = rec.get("camp_fetch", {})
	var camp: Dictionary = t.get("road_camps", {}).get(str(int(rec.get("camp_drop", -1))), {})

	if f.is_empty() or town.items == null:
		return {}

	if camp.is_empty() or (camp.get("pairs", []) as Array).is_empty():
		if str(f.get("stage", "")) == "out":
			rec.erase("camp_fetch")   # no camp to fill (he left it before he set off)
			town._dirty = true

		return {}   # a load in hand waits till he is back at a camp

	var me: Vector2 = Vector2(npc["pos"].x, npc["pos"].z)

	if str(f["stage"]) == "out":
		var src: Array = _food_source(town, t, rec)

		if src.is_empty():
			rec.erase("camp_fetch")
			town._log(t, "%s found no food for the road camp" % str(rec.get("name", rec["id"])))
			town._dirty = true
			return {}

		if me.distance_to(Vector2((src[3] as Vector3).x, (src[3] as Vector3).z)) > float(_c(town).get("take_m", 2.0)):
			return {"goal": town._via_road(rec, npc, src[3]), "mps": 1.6}   # the commute (town_logistics.gd) makes it the player walk

		var kg: float = maxf(town.items.crew_item_kg(str(src[0])), 0.01)
		var most: int = maxi(floori(float(_c(town).get("carry_kg", 20.0)) / kg), 1)
		var took: int = int(town.items.crew_pile_take(int(src[1]), str(t["id"]), most)[1])

		if took <= 0:
			return {"work": false}   # the pile went (someone took it): the next source on the next step

		rec["camp_fetch"] = {"stage": "back", "item": str(src[0]), "n": took}
		town._dirty = true
		return {"work": false}

	var home: Vector3 = food_spot(town, t, int(rec["camp_drop"]), str(f.get("item", "")))

	if me.distance_to(Vector2(home.x, home.z)) > float(_c(town).get("take_m", 2.0)):
		return {"goal": town._via_road(rec, npc, home), "mps": 1.6}

	var food: Dictionary = camp.get("food", {})
	food[str(f["item"])] = town.items.crew_pile_goods(int(food.get(str(f["item"]), -1)), home, town.items.town_item_number(str(f["item"])), int(f["n"]), str(t["id"]))
	camp["food"] = food
	rec.erase("camp_fetch")
	town._log(t, "%s brought %d %s to the road camp" % [str(rec.get("name", rec["id"])), int(f["n"]), str(f["item"])])
	town._dirty = true
	return {"work": false}


# A food's pile at a camp: food_m past the first fire, away from the loop; the kinds one metre apart along the row.
static func food_spot(town, t: Dictionary, key: int, item: String) -> Vector3:
	var camp: Dictionary = t["road_camps"][str(key)]
	var fire: Vector2 = Vector2(float(camp["pairs"][0]["fire"][0]), float(camp["pairs"][0]["fire"][1]))
	var out: Vector2 = Vector2.from_angle(float(town._drop_of(t, key).get("far", 0.0)))
	var food: Dictionary = camp.get("food", {})
	var k: int = (food.keys() as Array).find(item)
	k = food.size() if k < 0 else k
	return town._v3(fire + out * float(_c(town).get("food_m", 3.0)) + out.orthogonal() * float(k))


# --- L1d: the road camp on the map (plan 3.3.10). A player who surveys near a road camp in use (server_map look_round via terrain_server
# _map_landmarks) gets a "Road camp" mark at its first fire, drawn as a campfire (map_marks.gd "campfire"). A camp with no crew (the camp
# moved on) is not marked. [kind, x, z, label] rows. ---
static func marks_near(town, point: Vector3, radius: float) -> Array:
	var out: Array = []

	for t in town.towns:
		var crewed: Dictionary = {}

		for id in t.get("staff", []):
			if town.staff.get(str(id), {}).has("camp_drop"):
				crewed[str(int(town.staff[str(id)]["camp_drop"]))] = true

		var camps: Dictionary = t.get("road_camps", {})

		for key in camps:
			var pairs: Array = camps[key].get("pairs", [])

			if pairs.is_empty() or not crewed.has(str(key)):
				continue

			var fire: Array = pairs[0]["fire"]

			if Vector2(float(fire[0]) - point.x, float(fire[1]) - point.z).length() <= radius:
				out.append(["campfire:road_camp", float(fire[0]), float(fire[1]), "Road camp"])

	return out
