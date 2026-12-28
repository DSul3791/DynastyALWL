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
# Thread picks, open to Dave: the distances, the order's prio, at most road_camp.most_pairs pairs a site. Shortcut: no drop-off site is laid
# for a camp (plan 3.3.1: Pax lays one by the last done road piece); the camp waits for a mining area's site (L1c with the camp moves).


static func _c(town) -> Dictionary:
	return town.cfg.get("road_camp", {})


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

		while (camp["pairs"] as Array).size() < want:
			var pair: Dictionary = _lay_pair(town, t, d, (camp["pairs"] as Array).size())

			if pair.is_empty():
				break

			(camp["pairs"] as Array).append(pair)

		for pair in camp["pairs"]:
			_lay_beds(town, t, d, pair)

		camps[key] = camp
		town._dirty = true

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
static func _lay_beds(town, t: Dictionary, d: Dictionary, pair: Dictionary) -> void:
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
