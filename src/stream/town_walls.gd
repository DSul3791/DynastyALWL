extends RefCounted
# The town wall (TODO.md G4 slice 2, 22 Dec 2026: "Players and guards defend walls and gates"; coordinator picks for Dave, open to his change).
# - Pax lays a ring of Palisade pieces round the founding stone once the town is rich enough to draw a goblin raid (due), as one build
#   order the workers build from the yard's goods (the field fence's pattern, ServerTown._lay_farm_fence). Placed with snap off, so the
#   ring keeps its shape. Where a road crosses the ring the piece is a Palisade gate; with no road, one gate toward the hall.
# - The guards shut every built gate at the end of the work shift and open them at its start (a player may still use E on them).
# - A town band (server_raiders.gd) batters the shut gate nearest its den: gate_blows blows force it open; it is shut again at dusk, free.
#   No goblin inside the ring at the end and not driven off: the wall held (held: no loss, no loot).
# Ring state in t.wall_ring {state, c, r_mid, r_in, n, todo, sites, gates [[id, x, z, out x, out z]], blows, night, set}; the build order's
# state in t.town_wall (ServerTown's build-job end sets it "built", or "site" when its site was taken down). Numbers: data/npcs/town_walls.json.
# Read by src/stream/server_town.gd (member `walls`).

const CFG_PATH := "res://data/npcs/town_walls.json"
const TownDefence := preload("res://src/stream/town_defence.gd")   # Defend the town: players brace and mend a battered gate, Tom thanks them

static var _cfg_cache: Dictionary = {}

var _host: WeakRef   # ServerTown holds this helper: a weak link back, so the two never keep each other alive
var town:   # ServerTown
	get:
		return _host.get_ref()


var defence = null   # TownDefence


func _init(host) -> void:
	_host = weakref(host)
	defence = TownDefence.new(host, self)


func cfg() -> Dictionary:
	if _cfg_cache.is_empty() and FileAccess.file_exists(CFG_PATH):
		var got: Variant = JSON.parse_string(FileAccess.get_file_as_string(CFG_PATH))
		_cfg_cache = got if got is Dictionary else {}

	return _cfg_cache


func _today() -> int:
	return town._day(town._now())


# Pax may lay the wall: the town's stage, its funds at the raid floor, and the works in `after` laid out (the temple too once it is due),
# so the ring goes round them.
func due(t: Dictionary) -> bool:
	var c: Dictionary = cfg()

	if c.is_empty() or not t.has("centre") or int(t.get("stage", 0)) < int(c.get("min_stage", 1)) or int(t.get("funds_copper", 0)) < int(c.get("funds_min", 600)):
		return false

	var need: Array = (c.get("after", []) as Array).duplicate()

	if town.temple.due(t):
		need.append("temple")

	for w in need:
		if not t.has(w) or str(t[w].get("state", "")) in ["site", "placing"]:
			return false

	return true


func tick(t: Dictionary) -> void:
	if cfg().is_empty() or not t.has("centre"):
		return

	if not t.has("wall_ring"):
		if not due(t):
			return

		t["wall_ring"] = plan(t)
		town._dirty = true

	var ring: Dictionary = t["wall_ring"]
	var state: String = str(t.get("town_wall", {}).get("state", ""))

	if str(ring.get("state", "")) == "laying":
		_lay(t, ring)
	elif str(ring.get("state", "")) == "build" and state == "built":
		ring["state"] = "built"
		town._dirty = true
	elif str(ring.get("state", "")) == "build" and state == "site":   # the order's site was taken down: the ring is laid again later
		t.erase("town_wall")
		ring["state"] = "wait"
		ring["day"] = _today() + int(cfg().get("retry_days", 2))
		town._dirty = true
	elif str(ring.get("state", "")) == "wait" and _today() >= int(ring.get("day", 0)):
		var fresh: Dictionary = plan(t)
		fresh["gates"] = ring.get("gates", [])   # shortcut: a gate still a site when the ring is laid again is not found again (its spot is refused); revisit if gates go missing
		var c: Vector2 = Vector2(float(fresh["c"][0]), float(fresh["c"][1]))

		for g in fresh["gates"]:   # an old gate keeps its spot: no second gate beside it
			fresh["used"][str(posmod(floori(fposmod((Vector2(float(g[1]), float(g[2])) - c).angle(), TAU) / TAU * float(fresh["n"])), int(fresh["n"])))] = true

		t["wall_ring"] = fresh
		ring = fresh
		town._dirty = true

	if str(ring.get("state", "")) == "built":
		_ladders(t, ring)

	_gates_tick(t, ring)


# --- The ring ---

# The ring's radius: the furthest core lot corner from the founding stone plus clear_m, within [min_m, max_m].
func radius(t: Dictionary) -> float:
	var c: Dictionary = cfg()
	var stone: Vector2 = _stone(t)
	var far: float = 0.0

	if t.get("hall") is Dictionary:
		far = maxf(far, Vector2(float(t["hall"]["x"]), float(t["hall"]["z"])).distance_to(stone) + float(c.get("hall_r_m", 10.0)))

	for w in c.get("core", []):
		var rect: Dictionary = town._lot_rect(t, str(w))

		if not rect.is_empty():
			far = maxf(far, Vector2(float(rect["x"]), float(rect["z"])).distance_to(stone) + Vector2(float(rect["half_l"]), float(rect["half_w"])).length())
		elif t.get(w) is Dictionary and (t[w] as Dictionary).has("anchor"):
			var an: Array = t[w]["anchor"]
			far = maxf(far, Vector2(float(an[0]), float(an[2])).distance_to(stone) + float(c.get("anchor_r_m", 10.0)))

	return clampf(far + float(c.get("clear_m", 3.0)), float(c.get("min_m", 18.0)), float(c.get("max_m", 40.0)))


# A new ring: n piece spots, the gate spots first (each with its neighbours to try when it is refused), then the wall spots.
func plan(t: Dictionary) -> Dictionary:
	var c: Dictionary = cfg()
	var piece: float = float(c.get("piece_m", 2.0))
	var n: int = maxi(int(round(TAU * radius(t) / piece)), 8)
	var r_mid: float = piece * 0.5 / tan(PI / float(n))   # pieces piece_m long meet end to end round the circle
	var stone: Vector2 = _stone(t)
	var todo: Array = []
	var gate_at: Array = gate_spots(t, stone, r_mid, n)

	for i in gate_at:
		todo.append([int(i), true, [posmod(int(i) + 1, n), posmod(int(i) - 1, n), posmod(int(i) + 2, n), posmod(int(i) - 2, n)]])

	for i in n:
		if not gate_at.has(i):
			todo.append([i, false, []])

	return {"state": "laying", "c": [stone.x, stone.y], "r_mid": r_mid, "r_in": r_mid - 0.7, "n": n, "todo": todo, "sites": [], "gates": [], "used": {}, "blows": {}}


# The spot indices that are gates: where a road crosses the ring (one each), else the one toward the hall (else the first).
func gate_spots(t: Dictionary, stone: Vector2, r: float, n: int) -> Array:
	var out: Array = []

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) != "road" or not job.has("a") or not job.has("b"):
			continue

		var a: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1])) - stone
		var d: Vector2 = Vector2(float(job["b"][0]), float(job["b"][1])) - stone - a
		var qa: float = d.dot(d)

		if qa < 0.01:
			continue

		var qb: float = 2.0 * a.dot(d)
		var disc: float = qb * qb - 4.0 * qa * (a.dot(a) - r * r)

		if disc < 0.0:
			continue

		for s in [-1.0, 1.0]:
			var u: float = (-qb + s * sqrt(disc)) / (2.0 * qa)

			if u >= 0.0 and u <= 1.0:
				var hit: Vector2 = a + d * u
				var i: int = posmod(floori(fposmod(hit.angle(), TAU) / TAU * float(n)), n)

				if not out.has(i):
					out.append(i)

	if out.is_empty():
		var toward: float = 0.0

		if t.get("hall") is Dictionary:
			toward = (Vector2(float(t["hall"]["x"]), float(t["hall"]["z"])) - stone).angle()

		out.append(posmod(floori(fposmod(toward, TAU) / TAU * float(n)), n))

	return out


# Spot i of the ring: [x, z, yaw, out x, out z] (a piece's long side along the ring; yaw as the field fence's, ServerTown._farm_fence_spots).
static func spot(c: Vector2, r_mid: float, n: int, i: int) -> Array:
	var ang: float = (float(i) + 0.5) * TAU / float(n)
	var out: Vector2 = Vector2.from_angle(ang)
	var at: Vector2 = c + out * r_mid
	var along: Vector2 = out.orthogonal()
	var yaw: int = posmod(int(round(rad_to_deg(atan2(along.x, along.y)))) - 90, 360)
	return [snappedf(at.x, 0.01), snappedf(at.y, 0.01), yaw, snappedf(out.x, 0.001), snappedf(out.y, 0.001)]


func _in_a_lot(t: Dictionary, p: Vector2) -> bool:
	var m: float = float(cfg().get("lot_margin_m", 0.5))

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) != "lot" or not job.has("rect"):
			continue

		var r: Dictionary = job["rect"]
		var dir: Vector2 = Vector2.from_angle(float(r.get("dir", 0.0)))
		var off: Vector2 = p - Vector2(float(r["x"]), float(r["z"]))

		if absf(off.dot(dir)) <= float(r["half_l"]) + m and absf(off.dot(dir.orthogonal())) <= float(r["half_w"]) + m:
			return true

	return false


# lay_a_tick spots a tick (a gate refused tries its neighbours), then one build order of all the sites.
func _lay(t: Dictionary, ring: Dictionary) -> void:
	var c: Dictionary = cfg()
	var todo: Array = ring["todo"]
	var sites: Array = ring["sites"]
	var used: Dictionary = ring["used"]
	var centre: Vector2 = Vector2(float(ring["c"][0]), float(ring["c"][1]))
	var n: int = int(ring["n"])
	var left: int = maxi(int(c.get("lay_a_tick", 6)), 1)

	if not todo.is_empty():
		town.items.crew_batch(true, town._v3(centre), float(ring["r_mid"]) + 10.0)   # the rows near the ring read once

		while left > 0 and not todo.is_empty():
			var job: Array = todo.pop_front()

			if bool(job[1]) and used.has(str(int(job[0]))):
				continue   # a gate already stands there (a ring laid again)

			var tries: Array = [int(job[0])] + (job[2] as Array)

			for i in tries:
				if used.has(str(int(i))):   # str of an int: a reloaded save gives floats
					continue

				left -= 1
				var sp: Array = spot(centre, float(ring["r_mid"]), n, int(i))
				var at: Vector2 = Vector2(float(sp[0]), float(sp[1]))

				if _in_a_lot(t, at):
					continue

				var got: Dictionary = town.items.crew_place_free(str(c.get("gate_bp" if bool(job[1]) else "wall_bp", "log_palisade")), town._v3(at), int(sp[2]), str(t["id"]))

				if got.has("id"):
					used[str(int(i))] = true
					sites.append([int(got["id"]), snappedf(at.x, 0.1), snappedf(at.y, 0.1), snappedf(float(got["y"]), 0.1)])

					if bool(job[1]):
						ring["gates"].append([int(got["id"]), at.x, at.y, float(sp[3]), float(sp[4])])

					break

		town.items.crew_batch(false)
		town._dirty = true

	if not todo.is_empty():
		return

	ring.erase("todo")
	ring.erase("used")

	if sites.is_empty():
		ring["state"] = "built" if not (ring["gates"] as Array).is_empty() else "wait"
		ring["day"] = _today() + int(c.get("retry_days", 2))
		ring["sites"] = []
		town._log(t, "Pax: no wall piece goes round the town" if ring["state"] == "wait" else "Pax: the town wall is whole")
		return

	var first: Array = sites.pop_front()
	ring["sites"] = []
	ring["state"] = "build"
	t["town_wall"] = {"state": "build", "id": int(first[0]), "home": [first[1], first[2]], "at": [first[1], first[2]]}
	t["jobs"].append({"id": "%s_town_wall_build" % t["id"], "kind": "build", "works": "town_wall", "name": "the town wall", "site": int(first[0]), "at": [first[1], first[2]],
		"sites": sites, "y": float(first[3]), "built_n": 0, "prio": int(c.get("prio", 497)), "after": [], "stock": {}, "spare": {}})
	town._order_ready(t["jobs"].back())
	town._dirty = true
	town._log(t, "Pax: a wall round the town, %d pieces and %d gates; the workers build it" % [sites.size() + 1, (ring["gates"] as Array).size()])


# --- The ladders (Defend the town slice 2) ---

# Once the ring is built and the town has a sawmill (the Ladder needs lumber), Pax lays a Ladder inside the ring against the wall piece on
# each side of each gate: a player on it shoots over the Palisade. lay_a_tick spots a tick, then one build order (works "town_ladders").
# State: ring.ladders {state "laying"/"build"/"wait", todo [[x, z, yaw]], sites, day}; the order's state in t.town_ladders.
func _ladders(t: Dictionary, ring: Dictionary) -> void:
	var lc: Dictionary = cfg().get("ladders", {})

	if lc.is_empty() or not (t.get("works", []) as Array).has(str(lc.get("needs_works", "sawmill"))):
		return

	var lad: Dictionary = ring.get("ladders", {})
	var state: String = str(t.get("town_ladders", {}).get("state", ""))

	if lad.is_empty():
		ring["ladders"] = {"state": "laying", "todo": ladder_spots(t, ring), "sites": []}
		town._dirty = true
		return

	if str(lad["state"]) == "laying":
		_lay_ladders(t, ring, lad, lc)
	elif str(lad["state"]) == "build" and state == "built":
		lad["state"] = "built"
		(t.get("works", []) as Array).erase("town_ladders")   # ladders are no building: they do not count toward the town's next stage (town_growth.gd)
		town._dirty = true
	elif str(lad["state"]) == "build" and state == "site":   # the order's sites were taken down: laid again later
		t.erase("town_ladders")
		ring["ladders"] = {"state": "wait", "day": _today() + int(cfg().get("retry_days", 2))}
		town._dirty = true
	elif str(lad["state"]) == "wait" and _today() >= int(lad.get("day", 0)):
		ring["ladders"] = {"state": "laying", "todo": ladder_spots(t, ring), "sites": []}   # shortcut: a ladder site left from the last try refuses its spot; revisit if ladders go missing
		town._dirty = true


# [x, z, yaw] for each Ladder: in_m inside the ring at the wall spots on each side of each gate (a spot in a lot has no wall piece: none).
func ladder_spots(t: Dictionary, ring: Dictionary) -> Array:
	var lc: Dictionary = cfg().get("ladders", {})
	var c: Vector2 = Vector2(float(ring["c"][0]), float(ring["c"][1]))
	var n: int = int(ring["n"])
	var r_mid: float = float(ring["r_mid"])
	var out: Array = []

	for g in ring.get("gates", []):
		var i: int = posmod(floori(fposmod((Vector2(float(g[1]), float(g[2])) - c).angle(), TAU) / TAU * float(n)), n)

		for side in [-1, 1]:
			var wall: Array = spot(c, r_mid, n, posmod(i + side, n))

			if _in_a_lot(t, Vector2(float(wall[0]), float(wall[1]))):
				continue

			var sp: Array = spot(c, r_mid - float(lc.get("in_m", 0.4)), n, posmod(i + side, n))
			out.append([float(sp[0]), float(sp[1]), int(sp[2])])

	return out


func _lay_ladders(t: Dictionary, ring: Dictionary, lad: Dictionary, lc: Dictionary) -> void:
	var todo: Array = lad["todo"]
	var sites: Array = lad["sites"]
	var left: int = maxi(int(cfg().get("lay_a_tick", 6)), 1)

	if not todo.is_empty():
		town.items.crew_batch(true, town._v3(Vector2(float(ring["c"][0]), float(ring["c"][1]))), float(ring["r_mid"]) + 10.0)   # the rows near the ring read once

	while left > 0 and not todo.is_empty():
		var sp: Array = todo.pop_front()
		left -= 1
		var got: Dictionary = town.items.crew_place_free(str(lc.get("bp", "ladder")), town._v3(Vector2(float(sp[0]), float(sp[1]))), int(sp[2]), str(t["id"]))

		if got.has("id"):
			sites.append([int(got["id"]), snappedf(float(sp[0]), 0.1), snappedf(float(sp[1]), 0.1), snappedf(float(got["y"]), 0.1)])

	town.items.crew_batch(false)
	town._dirty = true

	if not todo.is_empty():
		return

	lad.erase("todo")

	if sites.is_empty():
		ring["ladders"] = {"state": "wait", "day": _today() + int(cfg().get("retry_days", 2))}
		return

	var first: Array = sites.pop_front()
	lad["sites"] = []
	lad["state"] = "build"
	t["town_ladders"] = {"state": "build", "id": int(first[0]), "home": [first[1], first[2]], "at": [first[1], first[2]]}
	t["jobs"].append({"id": "%s_town_ladders_build" % t["id"], "kind": "build", "works": "town_ladders", "name": "the ladder work by the gates", "site": int(first[0]), "at": [first[1], first[2]],
		"sites": sites, "y": float(first[3]), "built_n": 0, "prio": int(lc.get("prio", 498)), "after": [], "stock": {}, "spare": {}})
	town._order_ready(t["jobs"].back())
	town._log(t, "Pax: %d ladders inside the wall by the gates, to shoot over it; the workers build them" % (sites.size() + 1))


# --- The gates ---

func _night(t: Dictionary) -> bool:   # the town's own shift (its latitude's sunrise and sunset, #2907)
	var hour: float = fposmod(town._now(), town.DAY_S) / 3600.0
	var hours: Array = town.shift_hours(t)
	return hour < float(hours[0]) or hour >= float(hours[1])


# The guards shut the gates at the end of the shift and open them at its start: each built gate once a turn (a gate built during the turn
# too); a player's E after that is left alone. Blows on a gate are forgotten at dawn.
func _gates_tick(t: Dictionary, ring: Dictionary) -> void:
	if (ring.get("gates", []) as Array).is_empty():
		return

	var night: bool = _night(t)

	if not ring.has("night") or bool(ring["night"]) != night:
		ring["night"] = night
		ring["set"] = []

		if not night:
			ring["blows"] = {}

		town._dirty = true

	var done: Array = ring["set"]

	for g in ring["gates"]:
		if done.has(str(int(g[0]))):   # kept as strings: a reloaded save gives floats
			continue

		if town.items.crew_gate(int(g[0]), 1 if night else 0) >= 0:
			done.append(str(int(g[0])))
			town._dirty = true


# The built gates: [{id, pos, out (outward, flat), shut}].
func gates(t: Dictionary) -> Array:
	var out: Array = []

	for g in t.get("wall_ring", {}).get("gates", []):
		var state: int = town.items.crew_gate(int(g[0]), -1)

		if state >= 0:
			out.append({"id": int(g[0]), "pos": town._v3(Vector2(float(g[1]), float(g[2]))), "out": Vector2(float(g[3]), float(g[4])), "shut": state == 1})

	return out


# Where night guard k stands once the wall is built (plan design/GATE_GUARDS_PLAN.md): night guard j = k / 2 takes gate j mod the gates,
# gate_guard.in_m inside it and side_m to the side (beside the cart path; the next guard at the same gate on the other side, then 2 x side_m
# ...); he faces out through the gate. The first two stand within defence.brace_m 3 of the gate and brace it; a third (3.6 m) is the back-up.
# {pos, face}, or {} when the ring is not built or has no built gate (then the old post by the founding stone).
func gate_post(t: Dictionary, k: int) -> Dictionary:
	if str(t.get("wall_ring", {}).get("state", "")) != "built":
		return {}

	var gs: Array = gates(t)

	if gs.is_empty():
		return {}

	var gc: Dictionary = cfg().get("gate_guard", {})
	var j: int = int(k / 2.0)
	var g: Dictionary = gs[j % gs.size()]
	var out: Vector2 = (g["out"] as Vector2).normalized()
	var at: Vector2 = Vector2((g["pos"] as Vector3).x, (g["pos"] as Vector3).z) - out * float(gc.get("in_m", 3.0))
	var nth: int = int(j / float(gs.size()))   # 0 the first guard at this gate, 1 the next ...
	var side: float = float(int(nth / 2.0) + 1) * (1.0 if nth % 2 == 0 else -1.0)   # +1, -1, +2, -2 ...
	at += out.orthogonal() * float(gc.get("side_m", 1.5)) * side

	return {"pos": town._v3(at), "face": town._v3(at + out * 10.0)}


# A goblin's blow on a shut gate: gate_blows of them force it open. True when the gate stands open now.
func hit_gate(t: Dictionary, id: int) -> bool:
	if t.is_empty() or not t.has("wall_ring") or town.items.crew_gate(id, -1) != 1:
		return true

	var blows: Dictionary = t["wall_ring"].get("blows", {})
	var g: Array = gates(t).filter(func(row): return int(row["id"]) == id)
	var add: float = defence.blow(t, g[0], float(blows.get(str(id), 0.0))) if not g.is_empty() else 1.0   # players bracing it count it less; a mend takes blows off
	blows[str(id)] = maxf(float(blows.get(str(id), 0.0)) + add, 0.0)
	t["wall_ring"]["blows"] = blows

	if float(blows[str(id)]) < float(cfg().get("gate_blows", 24)):
		return false

	blows.erase(str(id))
	town.items.crew_gate(id, 0)
	town._dirty = true
	town._log(t, "the goblins forced a gate of the town wall")
	return true


# For a town band (ServerTown.raid_targets "wall"): {} with no built gate; else the ring (c, r: inside is nearer than r) and Callables for
# its gates (gates()), a blow on one (hit(id) -> true when it stands open) and a player's hit on a band goblin (credit(peer, kill)).
func raid_info(t: Dictionary) -> Dictionary:
	if str(t.get("wall_ring", {}).get("state", "")) != "built" or gates(t).is_empty():
		return {}   # a ring still building (its gates come first) is no wall yet

	var id: String = str(t["id"])
	var me = self
	var ring: Dictionary = t["wall_ring"]
	return {"c": town._v3(Vector2(float(ring["c"][0]), float(ring["c"][1]))), "r": float(ring["r_in"]),
		"gates": func() -> Array: return me.gates(me.town.town_of(id)),
		"hit": func(g: int) -> bool: return me.hit_gate(me.town.town_of(id), g),
		"credit": func(peer: int, kill: bool) -> void: me._credit(id, peer, kill)}


# A player hurt (or killed) a goblin of the band at this town: points for the thanks (town_defence.gd hit; server_raiders.gd _credit).
func _credit(id: String, peer: int, kill: bool) -> void:
	var t: Dictionary = town.town_of(id)

	if not t.is_empty() and town.items != null:
		defence.hit(t, peer, kill)


# A town raid ended with no goblin inside the ring and the band not driven off (ServerTown.raid_end "held"): no loss, no loot.
func held(t: Dictionary, n: int) -> int:
	town._dirty = true
	town._log(t, "a band of %d goblins battered the town wall and went off with nothing; the wall held" % n)
	defence.thank(t, n, false)   # Tom thanks the defenders from the town funds (not loot on the ground: nothing to return)
	return 0


func _stone(t: Dictionary) -> Vector2:
	return Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
