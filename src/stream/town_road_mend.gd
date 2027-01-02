extends RefCounted

# Road mending (L1b; Dave 1 Jan 2027, live 16815: "this was a smooth path earlier and now its got lumps and bumps"; coordinator: the best
# cure for the live world is a road repair job that brings a damaged road back to its line, so the crew mends it by itself after a deploy).
# Once a game day (the pay day's work list) Pax looks over up to mend.checks finished road and path pieces, in turn (t.mend_next). On each
# he reads every mend.every_n-th station of each lane: the ground at the line against the smoothed height the road's own stations level to
# (ServerItems._road_section_height). A station more than mend.off_m off counts, unless a player's piece, a chest, a fire or a station
# stands there (ServerItems._edit_blocker: the road station leaves that ground anyway, so it never counts and never holds a mend open).
# The ends of a piece (mend.end_m) are not read: where two roads meet, each smooths to its own line, and they must not take turns.
# With mend.bad_min stations off, a mend order is laid: a copy of the piece (kind road, spur: no road stage or gate waits on it, no haul;
# mend: true) from its first damaged station, at mend.prio (after the building ladder, so the crew does not leave the hall for it). It goes
# through the road builders' own road station step (hoe, one edit a step, the player's path rules). One mend order at a time a town, and
# mend.tries a piece at most (job.mends), so a piece that will not come right stops being mended. A done mend order is taken off the board
# the next day. Numbers in town.json "mend" are the thread's picks.
# shortcut: a player's own dig on a finished road looks the same as damage, and the mend smooths it back, as it would a crew's.

static func _c(town) -> Dictionary:
	return town.cfg.get("mend", {})


# The stations of a piece that are off the smoothed line now, and the first of them: [count, first station index].
static func damage(town, job: Dictionary) -> Array:
	var items = town.items
	var c: Dictionary = _c(town)

	if items == null or not items.has_method("_road_section_height") or not items.has_method("_ground_top"):
		return [0, -1]

	var n: int = int(job.get("n", 0))
	var len_m: float = Vector2(float(job["b"][0]) - float(job["a"][0]), float(job["b"][1]) - float(job["a"][1])).length()
	var skip: int = ceili(float(c.get("end_m", 3.0)) / maxf(len_m / float(maxi(n - 1, 1)), 0.1))
	var every: int = maxi(int(c.get("every_n", 3)), 1)
	var off_m: float = float(c.get("off_m", 0.15))
	var bad: int = 0
	var first: int = -1

	for lane in job.get("lanes", [0.0]):
		var seg: Dictionary = town._seg(job, float(lane))

		for i in range(skip, n - skip, every):
			var tt: float = float(i) / float(maxi(n - 1, 1))
			var at: Vector3 = (seg["a"] as Vector3).lerp(seg["b"], tt)
			var h: float = float(items._ground_top(at.x, at.z))
			var want: float = float(items._road_section_height(seg["a"], seg["b"], tt))

			if is_nan(h) or absf(h - want) <= off_m:
				continue

			var wet: Variant = town.get("water_depth")

			if wet is Callable and (wet as Callable).is_valid() and float((wet as Callable).call(Vector3(at.x, want, at.z))) > 0.05:
				continue   # a ford: the road step never digs or fills in water (ServerItems._road_station), so a mend there does nothing (#3271 review)

			if items.has_method("_edit_blocker") and str(items._edit_blocker(Vector3(at.x, h, at.z), 0.9, h < want, false)) != "":
				continue

			bad += 1
			first = i if first < 0 else mini(first, i)

	return [bad, first]


# The daily look (ServerTown day block). Drops done mend orders, then lays at most one new one.
static func day(town, t: Dictionary) -> void:
	var c: Dictionary = _c(town)

	if not bool(c.get("on", false)):
		return

	t["jobs"] = (t.get("jobs", []) as Array).filter(func(j): return not (bool(j.get("mend", false)) and str(j.get("state", "")) == "done"))

	if (t["jobs"] as Array).any(func(j): return bool(j.get("mend", false))):
		return   # one at a time

	var pieces: Array = (t["jobs"] as Array).filter(_mendable.bind(int(c.get("tries", 3))))

	if pieces.is_empty():
		return

	var at: int = int(t.get("mend_next", 0))

	for k in mini(int(c.get("checks", 3)), pieces.size()):
		var piece: Dictionary = pieces[(at + k) % pieces.size()]
		var d: Array = damage(town, piece)

		if int(d[0]) >= int(c.get("bad_min", 3)):
			t["mend_next"] = (at + k + 1) % pieces.size()
			piece["mends"] = int(piece.get("mends", 0)) + 1
			var lanes: Array = piece.get("lanes", [0.0])
			t["jobs"].append({"id": "%s_mend%d" % [str(piece["id"]), int(piece["mends"])], "kind": "road", "name": "%s mending" % str(piece.get("name", "road")),
				"a": piece["a"], "b": piece["b"], "n": int(piece["n"]), "i": maxi(int(d[1]) - 1, 0) * lanes.size(), "lanes": lanes, "tries": 0,
				"prio": int(c.get("prio", 480)), "after": [], "spur": true, "mend": true, "workers": []})
			town._order_ready(t["jobs"].back())
			town._log(t, "Pax: %s has %d rough spots; the road builders mend it" % [str(piece.get("name", "a road")), int(d[0])])
			town._dirty = true
			return

	t["mend_next"] = (at + mini(int(c.get("checks", 3)), pieces.size())) % pieces.size()


# A finished road or path piece of the town's own plan (not a spur, a rock order or a mend) mended fewer than `tries` times.
static func _mendable(j: Dictionary, tries: int) -> bool:
	return str(j.get("kind", "")) in ["road", "path"] and str(j.get("state", "")) == "done" and j.has("a") and j.has("b") and int(j.get("n", 0)) > 0 \
		and not bool(j.get("spur", false)) and int(j.get("mends", 0)) < tries
