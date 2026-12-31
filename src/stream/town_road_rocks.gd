extends RefCounted
# Rocks on a town road (R-NPC-TOWN-ROAD-CLEAR, Dave 26 Dec 2026: "road workers should be using a pickaxe to clear any rocks/boulders that are in the
# middle of roads and if they respawn then they should mine them again"; "anything the get for clearing the roads goes to the town stores").
# A road or path order's crew mines each boulder within roads.rock_m of the lane before it works the station there: the worker walks to the
# rock and strikes it with his own pickaxe (tools.main.rocks: the workers carry a pick), one blow a step by the player's rules (crew_mine). The
# stones go in the order's pack and to the yard (the town stores) when it is full or the rock is gone; far from the yard, on a pile beside the
# road that the stone haul brings in after the main roads. Each morning (day) Pax looks along a few
# finished road pieces (roads.rock_checks); a rock on one gets a small order of its own ("rocks_only", a spur road order: no road stage waits
# on it), worked the same way. All static: the town (ServerTown) is passed in. server_town.gd calls busy, spot and day in one line each.


# True while this step of the road or path order goes to a rock on the road or to the yard with the stones; the station then waits.
static func busy(town, t: Dictionary, job: Dictionary, seg: Dictionary) -> bool:
	if bool(job.get("stone_haul", false)):
		return _haul(town, t, job)

	if bool(job.get("deliver", false)):
		return _held(job)   # the pack is on its way to the yard

	var rc: Dictionary = town.cfg.get("roads", {})
	var only: bool = bool(job.get("rocks_only", false))
	var tool_id: String = town._hand_tool(town._step_hand(job), "rocks")

	if not job.has("rock"):
		if not only and int(job.get("rock_look", -1)) == int(job["i"]):
			return false   # this station was looked along: no rock on it

		if in_field(town, t, _stretch(job, seg)):
			if only:
				town._finish(t, job, "Pax: %s ends in the boulder field: its rocks are the miners' work" % str(job.get("name", "the road")))
				return true

			return false   # the boulder field at the road's end is the miners' work (Lane A f203b5eb: Mountain Rd's last piece took 81 hand-hours of boulders, Sea Lane never opened)

		var found: Dictionary = town.items.crew_mine_find(_stretch(job, seg), float(job.get("reach", rc.get("rock_m", 2.0))), tool_id)

		if found.has("wait") and int(job.get("rock_wait", 0)) < int(rc.get("rock_waits", 30)):
			job["rock_wait"] = int(job.get("rock_wait", 0)) + 1
			return _held(job)   # the rocks round the station are not laid out yet (no player near)

		job.erase("rock_wait")

		if found.has("pos"):
			job["rock"] = [found["pos"].x, found["pos"].y, found["pos"].z]
			return _held(job)

		job["rock_look"] = int(job["i"])

		if not (job.get("pack", {}) as Dictionary).is_empty():
			_to_stores(town, t, job)
			return _held(job)

		if only:
			town._finish(t, job, "Pax: %s is clear of rocks" % str(job.get("name", "the road")) if not found.has("no_tool") else "Pax: no pickaxe to clear the rock on %s" % str(job.get("name", "the road")))
			return true

		return false   # no rock on the station, or no pick in hand (the path patch then goes round the rock, as before)

	var rock: Vector3 = Vector3(float(job["rock"][0]), float(job["rock"][1]), float(job["rock"][2]))
	var got: Dictionary = town.items.crew_mine({"a": rock, "b": rock}, float(town.cfg.get("mining", {}).get("hit_m", 0.5)), tool_id)   # one blow with his own pick

	if got.has("wait"):
		return _held(job)

	if got.is_empty() or got.has("no_tool"):
		job.erase("rock")   # the rock is gone (or his pick broke): look along the station again
		job.erase("rock_look")
		return _held(job)

	town._wear(t, job, float(town.cfg.get("tools", {}).get("uses_a_step", {}).get("rocks", 1.0)), "pick")   # the blow landed: it wears the pick

	if not (got.get("goods", []) as Array).is_empty():
		town._mine_goods(job, got)

		if town._pack_total(job) >= town._pack_size(job):
			_to_stores(town, t, job)

	return _held(job)


# Where the crew works while a rock or the pack is the work (work_spot): the yard's goods, else the rock, else `at` (the station).
static func spot(town, t: Dictionary, job: Dictionary, at: Vector2) -> Vector2:
	if bool(job.get("deliver", false)):
		var g: Vector3 = town._goods_spot(t["yard"], 0)
		return Vector2(g.x, g.z)

	if job.has("rock"):
		return Vector2(float(job["rock"][0]), float(job["rock"][2]))

	return at


# Each morning (_routines): Pax looks along roads.rock_checks finished road pieces in turn; a rock on one gets a rocks_only order. One such
# order at a time; a done one is dropped first.
static func day(town, t: Dictionary) -> void:
	var rc: Dictionary = town.cfg.get("roads", {})
	var jobs: Array = t.get("jobs", [])

	for j in jobs.duplicate():
		if bool(j.get("rocks_only", false)) and str(j.get("state", "")) == "done":
			jobs.erase(j)

	if t.get("yard", null) == null or jobs.any(func(j): return bool(j.get("rocks_only", false))):
		return

	if not (t.get("stone_piles", {}) as Dictionary).is_empty() and (town._can_build(t) or preload("res://src/stream/town_titles.gd").on(town)):   # the main roads are done (with job titles: at once, root-cause R2): the roadside stone to the stores
		var piles: Array = []

		for piece in t["stone_piles"]:
			var mine: Dictionary = t["stone_piles"][piece]

			for kind in mine:
				if kind != "at":
					piles.append([int(mine[kind]), str(kind), float(mine["at"][0]), float(mine["at"][1])])

		if not piles.is_empty():
			t.erase("stone_piles")   # the heaps go with the order; stone piled after this waits for the next haul
			t["stone_haul"] = true   # _heaps reads the board for its piles
			jobs.append({"id": "%s_stonehaul" % str(t["id"]), "kind": "road", "name": "the roadside stone", "a": [piles[0][2], piles[0][3]], "b": [piles[0][2] + 1.0, piles[0][3]], "n": 1, "i": 0,
				"prio": int(town.cfg.get("roads", {}).get("haul_prio", 404)), "spur": true, "rocks_only": true, "stone_haul": true, "piles": piles})
			town._log(t, "Pax: the roadside stone (%d heaps) goes to the stores" % piles.size())
			town._dirty = true
			return

	var done: Array = jobs.filter(func(j): return str(j.get("kind", "")) == "road" and str(j.get("state", "")) == "done")

	if done.is_empty():
		return

	var pick: String = str(town.cfg.get("tools", {}).get("start", {}).get("pick", "stone_pickaxe"))   # a look only: any pick finds the rock
	var k: int = int(t.get("rock_check", 0))

	for _n in mini(int(rc.get("rock_checks", 8)), done.size()):
		var piece: Dictionary = done[k % done.size()]
		k += 1
		var reach: float = float(rc.get("rock_m", 2.0)) + _lanes_m(piece)

		var found: Dictionary = town.items.crew_mine_find(town._seg(piece), reach, pick)

		if bool(found.get("wait", false)):
			k -= 1   # its cells are not laid out yet (no player near; laid on a worker thread): the same piece again at the next retry
			t["rock_wait"] = town._now()   # retry() asks again later today (review #3121: a far piece was always "wait" once a morning)
			break

		if not found.has("pos"):
			continue   # no rock on it: looked at again on its next turn

		jobs.append({"id": "%s_rocks" % str(piece["id"]), "kind": "road", "name": str(piece.get("name", "the road")), "a": piece["a"], "b": piece["b"], "n": 1, "i": 0,
			"prio": int(piece.get("prio", 400)), "spur": true, "rocks_only": true, "reach": reach})
		town._log(t, "Pax: a rock lies on %s; the road crew mines it" % str(piece.get("name", "the road")))
		break

	t["rock_check"] = k

	town._dirty = true


# Each plan tick: a morning check that stopped on a piece whose rocks were not laid out ("wait") asks again every roads.rock_retry_h game hours
# the same day, until the answer is not "wait". The next morning's day() starts fresh.
static func retry(town, t: Dictionary) -> void:
	if not t.has("rock_wait"):
		return

	var since: float = float(t["rock_wait"])

	if town._day(since) != town._day(town._now()):
		t.erase("rock_wait")
		return

	if town._now() - since < float(town.cfg.get("roads", {}).get("rock_retry_h", 0.25)) * 3600.0:
		return

	t.erase("rock_wait")
	day(town, t)


# The pack to the yard: the town stores (Dave 26 Dec 2026), never a drop-off site. Farther than roads.stone_pile_m from the yard's goods, the
# stones go on a town pile beside the road instead (coordinator 27 Dec 2026, Lane A 6908271a: each 20-stone walk to the yard took near a game
# hour and River Rd waited till day 3-4); the stone haul (day) carries those piles to the yard after the main roads, so the yield still reaches
# the stores.
static func _to_stores(town, t: Dictionary, job: Dictionary) -> void:
	var rc: Dictionary = town.cfg.get("roads", {})

	if not bool(job.get("stone_haul", false)) and t.get("yard") is Dictionary and job.has("at") and job.has("a") and job.has("b"):
		var at: Vector2 = Vector2(float(job["at"][0]), float(job["at"][1]))
		var g: Vector3 = town._goods_spot(t["yard"], 0)

		if at.distance_to(Vector2(g.x, g.z)) > float(rc.get("stone_pile_m", 40.0)):
			_roadside(town, t, job, at)
			return

	town._to_yard(job)
	job.erase("deliver_to")


# The pack on the road piece's own pile of each kind, roads.stone_pile_side_m beside the lane at the rock (a visible heap of the town's).
static func _roadside(town, t: Dictionary, job: Dictionary, at: Vector2) -> void:
	var a: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1]))
	var b: Vector2 = Vector2(float(job["b"][0]), float(job["b"][1]))
	var piece: String = str(job["id"]).trim_suffix("_rocks")
	var piles: Dictionary = t.get("stone_piles", {})
	var mine: Dictionary = piles.get(piece, {})
	var heap_at: Vector2 = Geometry2D.get_closest_point_to_segment(at, a, b) + (b - a).normalized().orthogonal() * (float(town.cfg.get("roads", {}).get("stone_pile_side_m", 5.0)) + _lanes_m(job))

	if mine.has("at"):
		heap_at = Vector2(float(mine["at"][0]), float(mine["at"][1]))   # one heap a piece: the first spot

	var pack: Dictionary = job.get("pack", {})

	for kind in pack:
		if int(pack[kind]) > 0:
			mine[str(kind)] = town.items.crew_pile_goods(int(mine.get(str(kind), -1)), town._v3(heap_at), int(kind), int(pack[kind]), str(t["id"]))

	if not mine.has("at"):
		mine["at"] = [snappedf(heap_at.x, 0.1), snappedf(heap_at.y, 0.1)]
		town._log(t, "Pax: the rock stone of %s goes on a pile beside the road; it is hauled to the yard after the main roads" % str(job.get("name", "the road")))

	piles[piece] = mine
	t["stone_piles"] = piles
	job["pack"] = {}
	town._dirty = true


# The stone haul's step (a rocks_only order with stone_haul; piles: [[pile id, kind, x, z], ...]): to the next pile, its stones into the pack,
# a full pack (or the last pile's stones) to the yard; no pile left: done. Always true (the station waits on it).
static func _haul(town, t: Dictionary, job: Dictionary) -> bool:
	if bool(job.get("deliver", false)):
		return _held(job)

	var piles: Array = job.get("piles", [])

	while not piles.is_empty() and int(town.items.crew_pile_count(int(piles[0][0]), str(t["id"]))) <= 0:
		piles.pop_front()   # gone (taken, or emptied)

	if piles.is_empty():
		if town._pack_total(job) > 0:
			_to_stores(town, t, job)
			return _held(job)

		town._finish(t, job, "the roadside stone is in the yard")
		return true

	var p: Array = piles[0]
	job["rock"] = [float(p[2]), 0.0, float(p[3])]   # spot(): the crew walks to the heap
	var got: Array = town.items.crew_pile_take(int(p[0]), str(t["id"]), maxi(town._pack_size(job) - town._pack_total(job), 1))
	var pack: Dictionary = job.get("pack", {})
	pack[str(p[1])] = int(pack.get(str(p[1]), 0)) + int(got[1])
	job["pack"] = pack

	if town._pack_total(job) >= town._pack_size(job):
		job.erase("rock")
		_to_stores(town, t, job)

	return _held(job)


# A step spent on the rocks: the station's tries start again after it.
static func _held(job: Dictionary) -> bool:
	job["tries"] = 0
	return true


# True when this part of the lane is within quarry.cluster_m + roads.rock_m of the boulder field's near rock (places.rock).
static func in_field(town, t: Dictionary, part: Dictionary) -> bool:
	var r: Array = (t.get("places", {}) as Dictionary).get("rock", [])

	if r.size() < 2:
		return false

	var mid: Vector3 = (part["a"] + part["b"]) * 0.5
	var reach: float = float(town.cfg.get("quarry", {}).get("cluster_m", 16.0)) + float(town.cfg.get("roads", {}).get("rock_m", 2.0))
	return Vector2(mid.x, mid.z).distance_to(Vector2(float(r[0]), float(r[1]))) <= reach


# The part of the lane this station covers (half a station each way); the whole piece for a one-station order.
static func _stretch(job: Dictionary, seg: Dictionary) -> Dictionary:
	var n: int = int(job.get("n", 1))

	if n <= 1:
		return seg

	var k: float = floorf(float(job["i"]) / float((job.get("lanes", [0.0]) as Array).size()))
	var a: Vector3 = seg["a"]
	var b: Vector3 = seg["b"]
	return {"a": a.lerp(b, clampf((k - 0.5) / float(n - 1), 0.0, 1.0)), "b": a.lerp(b, clampf((k + 0.5) / float(n - 1), 0.0, 1.0))}


# The farthest lane line from the centre of a road piece (a main road has two lanes), 0 for one lane.
static func _lanes_m(piece: Dictionary) -> float:
	var most: float = 0.0

	for side in piece.get("lanes", [0.0]):
		most = maxf(most, absf(float(side)))

	return most


# The town's roadside stone heaps of `item` with stones left: [[pile id, x, z], ...] (t.stone_piles, and those a stone haul still carries).
static func _heaps(town, t: Dictionary, item: String) -> Array:
	var out: Array = []

	for piece in t.get("stone_piles", {}):
		var mine: Dictionary = t["stone_piles"][piece]

		for kind in mine:
			if kind != "at" and town.items.town_item_id(int(kind)) == item and int(town.items.crew_pile_count(int(mine[kind]), str(t["id"]))) > 0:
				out.append([int(mine[kind]), float(mine["at"][0]), float(mine["at"][1])])

	for j in (t.get("jobs", []) if t.has("stone_haul") else []):   # the board only while a stone haul runs (a fetch is often)
		if bool(j.get("stone_haul", false)) and str(j.get("state", "")) != "done":
			for p in j.get("piles", []):
				if town.items.town_item_id(int(p[1])) == item and int(town.items.crew_pile_count(int(p[0]), str(t["id"]))) > 0:
					out.append([int(p[0]), float(p[2]), float(p[3])])

	return out


# The nearest roadside heap of `item` to the order's site (builders fetch: _fetch_spot, after the crates and the yard piles; town thread review
# 27 Dec 2026: stone feeds the hall, the inn and the shops); Vector3.INF none.
static func heap_pos(town, t: Dictionary, job: Dictionary, item: String) -> Vector3:
	var near: Vector2 = Vector2(float(job.get("at", [0.0, 0.0])[0]), float(job.get("at", [0.0, 0.0])[1]))
	var best: Array = []

	for h in _heaps(town, t, item):
		if best.is_empty() or near.distance_to(Vector2(h[1], h[2])) < near.distance_to(Vector2(best[1], best[2])):
			best = h

	return town.items.crew_item_pos(int(best[0])) if not best.is_empty() else Vector3.INF


# Up to `want` of `item` off the roadside heaps (_build_take, after the crates and the yard piles).
static func heap_take(town, t: Dictionary, item: String, want: int) -> int:
	var got: int = 0

	for h in _heaps(town, t, item):
		if got >= want:
			break

		got += int(town.items.crew_pile_take(int(h[0]), str(t["id"]), want - got)[1])

	return got
