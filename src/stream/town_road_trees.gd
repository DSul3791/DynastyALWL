extends RefCounted
# Trees that grew on a built road (the town's loggers replanted on the roads until R-NPC-TOWN-PLANT-PATHS, #3217; Dave 1 Jan 2027: the road
# crew clears the trees that already stand on roads). Each morning (ServerTown._routines): a done main road piece with a grown planted tree
# within its clear strip gets one clearing order, a log order along the piece that fells only the trees within strip_m of its line (the
# loggers, with their own axes: the section routine, then stumps, litter and the replanting off the road). A done clearing order is dropped
# the next morning once its haul is done (both go), so it does not rest and regrow as a road's logging order does. The id holds "_log", so
# its haul order's id (_add_carts: "_log" -> "_cart") differs from it.
# Placer trees were cleared when the piece was built and do not grow back; a planted tree is the one that can stand there now.

const ServerItems := preload("res://src/stream/server_items.gd")
const EDGE_M := 1.5   # past the outer lane: a path patch's brown (1.25 m, town_logger.gd PATH_HALF_M) and a trunk


static func day(town, t: Dictionary) -> void:
	if town.items == null or not ("_saplings" in town.items):
		return

	_drop_done(town, t)
	var jobs: Array = t.get("jobs", [])
	var open: Dictionary = {}
	var pieces: Array = []
	var box: Rect2 = Rect2()

	for j in jobs:
		if bool(j.get("road_clear", false)):
			open[str(j.get("clear_of", ""))] = true

	for j in jobs:
		if str(j.get("kind", "")) != "road" or str(j.get("state", "")) != "done" or town._piece_key(t, j) == "" or open.has(str(j.get("id", ""))):
			continue

		var strip: float = EDGE_M

		for lane in j.get("lanes", [0.0]):
			strip = maxf(strip, absf(float(lane)) + EDGE_M)

		var a: Vector2 = Vector2(float(j["a"][0]), float(j["a"][1]))
		var b: Vector2 = Vector2(float(j["b"][0]), float(j["b"][1]))
		var r: Rect2 = Rect2(a, Vector2.ZERO).expand(b).grow(strip)
		box = r if pieces.is_empty() else box.merge(r)
		pieces.append([j, a, b, strip])

	if pieces.is_empty():
		return

	var counts: Array = []
	counts.resize(pieces.size())
	counts.fill(0)
	var now: float = town._now()

	for sp in town.items._saplings:   # review 832b1aa8 #7: only the saplings round the town's done pieces
		var p: Vector2 = Vector2(float(sp["pos"].x), float(sp["pos"].z))

		if now - float(sp.get("planted_at", now)) < ServerItems.SAPLING_GROWN_S or not box.has_point(p):
			continue

		var near: Array = range(pieces.size()).filter(func(k): return Geometry2D.get_closest_point_to_segment(p, pieces[k][1], pieces[k][2]).distance_to(p) <= float(pieces[k][3]))

		if near.is_empty() or not _may_fell(town, sp):
			continue

		for k in near:
			counts[k] = int(counts[k]) + 1

	for k in pieces.size():
		if int(counts[k]) > 0:
			add(town, t, pieces[k][0], float(pieces[k][3]), int(counts[k]))


# A grown planted tree the loggers would fell (review 832b1aa8 #3): a flora "tree" (ServerItems.dynamic_tree_info: not a bush) that _may_cut
# allows (not a food or magic tree, not in water). A sapling they refuse would bring the order back each morning and fell nothing.
# dynamic_tree_info reads planted trees only: it never places a flora chunk (round 3: ServerItems.tree_info can, on the main thread).
static func _may_fell(town, sp: Dictionary) -> bool:
	if not town.items.has_method("dynamic_tree_info"):
		return false

	var info: Dictionary = town.items.dynamic_tree_info(Vector2i(int(sp["chunk"][0]), int(sp["chunk"][1])), (int(sp["species"]) << 16) | (0xFFFF - int(sp["slot"])))
	return not info.is_empty() and town._may_cut(info)


# A done clearing order goes with its haul order once that is done too (review 832b1aa8 #2: the haul lost its logs when the clearing went
# first), and its tree list goes with them (#4: a reused id kept the old list).
static func _drop_done(town, t: Dictionary) -> void:
	var state: Dictionary = {}

	for j in t.get("jobs", []):
		state[str(j.get("id", ""))] = str(j.get("state", ""))

	var drop: Dictionary = {}

	for j in t.get("jobs", []):
		var id: String = str(j.get("id", ""))

		if not bool(j.get("road_clear", false)) or state[id] != "done":
			continue

		var cart: String = id.replace("_log", "_cart")

		if state.get(cart, "done") == "done":
			drop[id] = true
			drop[cart] = true

	if drop.is_empty():
		return

	t["jobs"] = (t.get("jobs", []) as Array).filter(func(j): return not drop.has(str(j.get("id", ""))))

	for id in drop:
		town._segs.erase(id)

	town._dirty = true


# The clearing order for road piece `piece`: `strip` metres each side of its line.
static func add(town, t: Dictionary, piece: Dictionary, strip: float, n: int) -> void:
	var job: Dictionary = {"id": "%s_log_rclear_%s" % [t["id"], str(piece["id"]).trim_prefix(str(t["id"]) + "_")], "kind": "log", "name": "the trees on %s" % str(piece.get("name", "the road")),
		"a": piece["a"], "b": piece["b"], "n": 2, "prio": int(town.cfg.get("logging", {}).get("prio", 500)) - 1, "after": [], "felled": 0, "empty": 0, "piles": {}, "pile_order": [],
		"road_clear": true, "clear_of": str(piece["id"]), "strip_m": snappedf(strip, 0.1)}
	(t["jobs"] as Array).append(job)
	town._order_ready(job)

	if t.has("carting"):
		town._add_carts(t, [job])   # its logs go to the yard as a road logging order's do

	town._log(t, "Pax: %d grown trees stand on %s; the loggers clear them" % [n, str(piece.get("name", "the road"))])
	town._dirty = true
