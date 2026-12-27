extends RefCounted
# Town growth in stages (Dave 22 Dec 2026: "town expansion per town planner"; R-NPC-TOWN-GROWTH: "growth you can see but not tied to
# players doing stuff ... growth is not locked"). Two parts, both game rules (Tom and Pax decisions, an AI later):
# 1. Tom's stage check at the wage pay: settlement -> hamlet -> village -> town -> city -> grand city (cfg expand.stages, the D-TODO-5
#    ladder in Design_Ideas_Unapproved.md). The next stage needs its residents, buildings and works, and Tom's upgrade gate (money,
#    staff, guards: ServerTown._upgrade_ok). Then the circle (t.radius_m) grows to the stage's radius. A stage never goes down.
# 2. Pax's side streets: once the inn stands and the warehouse is laid out (the trade quarter is by the warehouse, Town_Trades_Design
#    v1.11), Pax keeps expand.streets.min_free free house lots. With fewer, he lays one more side street off Sea Lane or River Rd (not
#    the logging road), on the world's quarter lines so the lots and the houses lie square, with lots both sides (t.lots). The house
#    code (_house_spots, the town thread's houses) puts house_spots first and calls take_lot when it makes a house's lot order. A street path order carries "street": true, so
#    _roads_done leaves it out: a new street never holds the town's land orders (R-NPC-TOWN-BUILD-ORDER).
# Read by src/stream/server_town.gd. Numbers are the thread's picks, open to Dave.

var _host: WeakRef   # ServerTown holds this helper: a weak link back, so the two never keep each other alive
var town:   # ServerTown
	get:
		return _host.get_ref()
var _cands: Dictionary = {}   # town id -> {"r": radius it was made for, "list": [[road point, along, side]]} (not saved: made again)


func _init(host) -> void:
	_host = weakref(host)


func _ec() -> Dictionary:
	return town.cfg.get("expand", {})


func _sc() -> Dictionary:
	return _ec().get("streets", {})


# --- 1. Stages ---

# The coin the town pays out a day for its staff (the funds checks: hires, houses, the stage). A wage on the town account (pay.account, Dave
# 24 Dec 2026) is credit, not coin: its cash-outs (and outside meals when the larder is empty: not counted here) leave the funds, so it counts pay.account_cash_share of the day's wage (Lane A runs:
# the cash-outs were about 20 percent of the account wages in the first days, 4 percent over 40 days; thread pick 0.25). Any other wage
# (a tradesperson's purse, pay.account off) counts in full. Before this, every check counted the full wages, so the checks rose with each
# hire while the funds did not drop: the houses (5 days) and the hires stopped once the inn stood and the innkeeper and guards came.
# paid: the wage as paid (_day_wage: base and pieces on output), as the growth hires counted it; else wage_copper (as _wages_a_day).
func cash_wage(rec: Dictionary, paid: bool = false) -> int:
	var wage: int = town._day_wage(rec) if paid else int(rec.get("wage_copper", 0))
	return ceili(float(wage) * float(town.cfg.get("pay", {}).get("account_cash_share", 0.25))) if town._on_account(rec) else wage


# What a spend must leave in the funds: `days` of the day's coin, but never less than the tools reserve of full wages (_buy_reserve after
# the first sale), so a buy never takes the coin the cash-outs and Tom's buys wait on (review #3124). Account off: as days of wages.
func spend_floor(t: Dictionary, days: int, paid: bool = false) -> int:
	return maxi(cash_a_day(t, paid) * days, town._wages_a_day(t) * int(town.cfg.get("tools", {}).get("tool_reserve_days", 1)))


func cash_a_day(t: Dictionary, paid: bool = false) -> int:
	var n: int = 0

	for id in t.get("staff", []):
		n += cash_wage(town.staff.get(str(id), {}), paid)

	return n


func stage_name(t: Dictionary) -> String:
	var stages: Array = _ec().get("stages", [])
	var k: int = int(t.get("stage", 0))
	return str(stages[k].get("name", "settlement")) if k < stages.size() else "settlement"


# The built works that count as buildings (not the wagon); a house is a works too ("house_N").
func buildings(t: Dictionary) -> int:
	var skip: Array = _ec().get("not_buildings", ["wagon"])
	return (t.get("works", []) as Array).filter(func(w): return not skip.has(str(w))).size()


# Growth past the hamlet (plan /mnt/project-files/design/TOWN_GROWTH_PAST_HAMLET_PLAN.md, G1): staff and the town's people (NPC families,
# t.people from F2) live there. Players do not count yet (no player home record).
func residents(t: Dictionary) -> int:
	return (t.get("staff", []) as Array).size() + (t.get("people", {}) as Dictionary).size()


# The most houses the town builds at its stage: expand.stages[k].houses, else houses.max (old configs).
func houses_max(t: Dictionary) -> int:
	var stages: Array = _ec().get("stages", [])
	var k: int = int(t.get("stage", 0))
	var base: int = int(town.cfg.get("houses", {}).get("max", 12))
	return int(stages[k].get("houses", base)) if k < stages.size() else base


# The next stage's resident need (0 at the last stage).
func residents_needed(t: Dictionary) -> int:
	var stages: Array = _ec().get("stages", [])
	var k: int = int(t.get("stage", 0)) + 1
	return int(stages[k].get("residents", 0)) if k < stages.size() else 0


# Plan rule 7, the settler hire: True on the pay day when a worker should be hired for room alone. A bed was free on settler_days pay days
# in a row (this one too), the town is a hamlet or more, and the next stage still needs residents. The caller checks the funds, hires and calls
# settled(); while the funds are short the wait keeps counting, so the hire comes on the first pay day with funds. No free bed: it starts again.
func settler_due(t: Dictionary, bed_free: bool) -> bool:
	if int(t.get("stage", 0)) < 1 or not bed_free or residents(t) >= residents_needed(t):   # from the hamlet on: the early crew grows by its work
		t.erase("settler_wait")
		return false

	t["settler_wait"] = int(t.get("settler_wait", 0)) + 1
	return int(t["settler_wait"]) >= int(_ec().get("settler_days", 2))


func settled(t: Dictionary) -> void:
	t.erase("settler_wait")


# What the next stage still lacks ("" = nothing): residents, buildings, works, then Tom's upgrade gate.
func short_of(t: Dictionary) -> String:
	var stages: Array = _ec().get("stages", [])
	var k: int = int(t.get("stage", 0))

	if k + 1 >= stages.size():
		return "the last stage"

	var s: Dictionary = stages[k + 1]
	var name: String = str(s.get("name", ""))

	if residents(t) < int(s.get("residents", 0)):
		var fam: int = (t.get("people", {}) as Dictionary).size()
		var have: String = "%d" % residents(t) if fam == 0 else "%d: %d staff, %d family" % [residents(t), residents(t) - fam, fam]
		return "%s needs %d residents (%s)" % [name, int(s["residents"]), have]

	if buildings(t) < int(s.get("buildings", 0)):
		return "%s needs %d buildings (%d)" % [name, int(s["buildings"]), buildings(t)]

	for w in s.get("works", []):
		if not (t.get("works", []) as Array).has(str(w)):
			return "%s needs %s" % [name, str(town.cfg.get("works", {}).get(str(w), {}).get("name", w))]

	if int(t.get("funds_copper", 0)) < cash_a_day(t) * int(_ec().get("upgrade_days", 3)):
		return "%s needs %d days of wages in the funds" % [name, int(_ec().get("upgrade_days", 3))]

	if not town._upgrade_ok(t):
		return "%s needs a worker for each works and enough guards" % name

	return ""


# Tom, at the wage pay: the next stage when nothing is short. True when the town went up a stage.
func day(t: Dictionary) -> bool:
	var why: String = short_of(t)
	t["stage_short"] = why

	if why != "":
		return false

	var k: int = int(t.get("stage", 0)) + 1
	var s: Dictionary = (_ec().get("stages", []) as Array)[k]
	t["stage"] = k
	t["radius_m"] = minf(maxf(float(s.get("radius_m", t["radius_m"])), float(t["radius_m"])), float(t["reserve_m"]))   # never smaller than now
	t.erase("streets_full")   # the wider circle has room for new streets
	t["street_i"] = 0
	town._log(t, "Tom: %s is now a %s; the circle grows to %d m" % [str(t["name"]), str(s.get("name", "")), int(t["radius_m"])])
	town._dirty = true
	return true


# For the town report: "hamlet (village needs 100 residents (14))".
func stage_said(t: Dictionary) -> String:
	var why: String = str(t.get("stage_short", ""))
	return stage_name(t) + (" (%s)" % why if why != "" and why != "the last stage" else "")


# --- 2. Side streets and house lots ---

# Pax may lay streets: the inn stands, the warehouse is laid out (or found no spot), and the main roads are planned.
func _ready(t: Dictionary) -> bool:
	if not t.has("centre") or t.has("roads_todo") or str(t.get("inn", {}).get("state", "")) != "built":
		return false

	var wh: Dictionary = t.get("warehouse", {})
	return wh.has("home") or (str(wh.get("state", "")) == "site" and wh.has("retry_day"))   # laid out, or no spot for it now


func free_lots(t: Dictionary, use: String = "house") -> Array:
	return (t.get("lots", []) as Array).filter(func(l): return str(l.get("state", "")) == "free" and str(l.get("use", "")) == use)


# Pax, one try a tick at most: one more street when fewer than min_free lots are free.
func plan_streets(t: Dictionary) -> void:
	if not _ready(t) or free_lots(t).size() >= int(_sc().get("min_free", 2)) or bool(t.get("streets_full", false)):
		return

	var list: Array = _candidates(t)
	var i: int = int(t.get("street_i", 0))

	if i >= list.size():
		t["streets_full"] = true
		town._log(t, "Pax: no room for a new street in the %d m circle; he waits for the town to grow" % int(t["radius_m"]))
		town._dirty = true
		return

	t["street_i"] = i + 1
	town._dirty = true
	_try_street(t, list[i])


# The street mouths: along Sea Lane and River Rd (expand.streets.roads), every every_m from start_m past the centre's edge, both sides,
# the nearest the founding stone first. Made again when the circle grows.
func _candidates(t: Dictionary) -> Array:
	var got: Dictionary = _cands.get(str(t["id"]), {})

	if float(got.get("r", -1.0)) == float(t["radius_m"]):
		return got["list"]

	var sc: Dictionary = _sc()
	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var from_m: float = float(t["centre"]["half_m"]) + float(sc.get("start_m", 30.0))
	var to_m: float = float(t["radius_m"]) - float(sc.get("length_m", 56.0)) - 5.0
	var every: float = float(sc.get("every_m", 40.0))
	var out: Array = []
	var mountain: Dictionary = town._mountain_road(t)

	for road in t.get("roads", []):
		if not (sc.get("roads", ["sea", "fresh"]) as Array).has(str(road["to"])) or (not mountain.is_empty() and str(mountain.get("name", "")) == str(road["name"])):
			continue   # not the logging road (its strips are replanted) and not the wagons' way

		var pts: Array = road.get("points", [])
		var run: float = 0.0
		var next: float = every

		for k in range(1, pts.size()):
			var a: Vector2 = Vector2(float(pts[k - 1][0]), float(pts[k - 1][1]))
			var b: Vector2 = Vector2(float(pts[k][0]), float(pts[k][1]))
			var piece: float = a.distance_to(b)

			while next <= run + piece and piece > 0.0:
				var p: Vector2 = a.lerp(b, (next - run) / piece)
				var d: float = p.distance_to(stone)

				if d >= from_m and d <= to_m:
					for side in [1.0, -1.0]:
						out.append([d + (0.0 if side > 0.0 else 0.01), p, (b - a).normalized(), side])

				next += every

			run += piece

	out.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
	var list: Array = out.map(func(x): return [x[1], x[2], x[3]])
	_cands[str(t["id"])] = {"r": float(t["radius_m"]), "list": list}
	return list


# The quarter line nearest to the road's side direction (the lots lie square to the world, as the town buildings' quarter turns).
static func _quarter(v: Vector2) -> Vector2:
	return Vector2(signf(v.x), 0.0) if absf(v.x) >= absf(v.y) else Vector2(0.0, signf(v.y))


# One street at mouth c = [road point, along, side]: its path order and its lots, or nothing when the ground or the lots do not fit.
func _try_street(t: Dictionary, c: Array) -> bool:
	var sc: Dictionary = _sc()
	var p: Vector2 = c[0]
	var dir: Vector2 = _quarter((c[1] as Vector2).orthogonal() * float(c[2]))
	var length: float = float(sc.get("length_m", 56.0))
	var end: Vector2 = p + dir * length
	var town_c: Vector2 = Vector2(float(t["x"]), float(t["z"]))

	if end.distance_to(town_c) > float(t["radius_m"]):
		return false

	for f in [0.0, 0.5, 1.0]:
		if town._wet(p + dir * length * f):
			return false

	if town.ground_height.is_valid():
		var h0: float = float(town.ground_height.call(p.x, p.y))
		var grade: float = 1.0 / float(town.cfg.get("roads", {}).get("max_slope_in", 8.0))

		for f in [0.5, 1.0]:
			var q: Vector2 = p + dir * length * f

			if absf(float(town.ground_height.call(q.x, q.y)) - h0) > grade * length * f:
				return false

	var clear: float = float(sc.get("road_clear_m", 8.0))
	var u: float = clear

	while u <= length:
		if town._near_road(t, p + dir * u, float(sc.get("cross_m", 4.0))) or _on_lot(t, p + dir * u):
			return false   # it would run into another road or path, or across a building's lot (a roadside house)

		u += 4.0

	var w: float = float(sc.get("lot_w_m", 15.0))
	var dpt: float = float(sc.get("lot_d_m", 16.0))
	var off: float = float(sc.get("lot_off_m", 3.0))
	var n: int = int(sc.get("lots_a_side", 3))
	var street: int = int(t.get("streets_n", 0)) + 1
	var sid: String = "%s_street%d" % [t["id"], street]
	var lots: Array = []

	for i in n:
		for s in [1.0, -1.0]:
			var mid: Vector2 = p + dir * (clear + w * (float(i) + 0.5)) + dir.orthogonal() * s * (off + dpt * 0.5)
			var rect: Dictionary = {"x": snappedf(mid.x, 0.1), "z": snappedf(mid.y, 0.1), "dir": dir.angle(), "half_l": w * 0.5, "half_w": dpt * 0.5}

			if not lot_fits(t, rect):
				continue

			var face: Vector2 = -dir.orthogonal() * s   # the front toward the street
			lots.append({"street": sid, "rect": rect, "mid": [rect["x"], rect["z"]], "yaw": posmod(int(round(rad_to_deg(atan2(face.x, face.y)) / 90.0)) * 90, 360),
				"use": "house", "state": "free"})

	if lots.size() < int(sc.get("min_lots", 3)):
		return false

	t["streets_n"] = street
	var job: Dictionary = {"id": sid, "kind": "path", "street": true, "name": "street %d" % street, "a": [snappedf(p.x, 0.1), snappedf(p.y, 0.1)],
		"b": [snappedf(end.x, 0.1), snappedf(end.y, 0.1)], "n": int(ceil(length / float(town.cfg.get("road_station_m", 0.7)))) + 1, "i": 0,
		"prio": int(sc.get("prio", 468)), "after": []}
	(t["jobs"] as Array).append(job)
	town._order_ready(job)
	var all: Array = t.get("lots", [])

	for l in lots:
		l["id"] = "%s_hlot%d" % [t["id"], all.size() + 1]
		all.append(l)

	t["lots"] = all
	t["house_try"] = 0   # the next house looks through the street lots from the first again (a taken one is skipped by its lot order)
	var streets: Array = t.get("streets", [])
	streets.append({"id": sid, "a": job["a"], "b": job["b"]})
	t["streets"] = streets
	town._log(t, "Pax lays out street %d at %d, %d with %d house lots" % [street, int(p.x), int(p.y), lots.size()])
	return true


# Whether p lies on a building's lot or a drop-off site (a job rect, lot_gap_m round it) or the yard: no street runs across it.
func _on_lot(t: Dictionary, p: Vector2) -> bool:
	var gap: float = float(town.cfg.get("lot_gap_m", 1.0))

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) in ["lot", "drop"] and job.has("rect") and town._lot_box(job["rect"]).grow(gap).has_point(p):   # not the centre's clearing
			return true

	return t.has("yard") and town._lot_box(t["yard"]).grow(gap).has_point(p)


# Whether a lot fits: dry, rise within lot_rise_m, clear of the roads, every other lot and the yard, works and drop sites, and outside the
# trade quarter (trade_clear_m round the warehouse).
func lot_fits(t: Dictionary, rect: Dictionary) -> bool:
	var sc: Dictionary = _sc()
	var c: Vector2 = Vector2(float(rect["x"]), float(rect["z"]))
	var box: Rect2 = town._lot_box(rect)
	var lo: float = INF
	var hi: float = -INF

	for q in [box.position, box.end, Vector2(box.position.x, box.end.y), Vector2(box.end.x, box.position.y), c]:
		if town._wet(q):
			return false

		if town.ground_height.is_valid():
			var h: float = float(town.ground_height.call(q.x, q.y))
			lo = minf(lo, h)
			hi = maxf(hi, h)

	if hi - lo > float(sc.get("lot_rise_m", 3.0)):
		return false

	if town._lot_on_road(t, rect, float(sc.get("edge_clear_m", 2.0))):
		return false

	var grown: Rect2 = box.grow(float(town.cfg.get("lot_gap_m", 1.0)))

	for job in t.get("jobs", []):
		if job.has("rect") and grown.intersects(town._lot_box(job["rect"])):
			return false   # a building's lot, a drop-off site

	for l in t.get("lots", []):
		if grown.intersects(town._lot_box(l["rect"])):
			return false

	if t.has("yard") and grown.intersects(town._lot_box(t["yard"])):
		return false

	var wh: Dictionary = t.get("warehouse", {})

	if wh.has("home") and c.distance_to(Vector2(float(wh["home"][0]), float(wh["home"][1]))) < float(sc.get("trade_clear_m", 60.0)):
		return false   # the trade quarter (Dave 22 Dec 2026: the trade shops close to the warehouse)

	for w in town.cfg.get("works", {}):
		var b: Dictionary = t.get(w, {}) if t.get(w) is Dictionary else {}

		for key in ["home", "at", "anchor"]:
			if b.has(key) and c.distance_to(Vector2(float(b[key][0]), float(b[key][-1]))) < float(sc.get("works_clear_m", 20.0)):
				return false   # a town works with no lot order (the sawmill at the water, a station)

	return true


# The house code's spots (_house_spots): every street house lot in a fixed order (the order Pax laid them, the nearest streets first), free or
# not, so a spot index (t.house_try) keeps its meaning; a taken lot is refused by its house's lot order (_lot_taken). The roadside spots
# follow them.
func house_spots(t: Dictionary, mids: Array, yaws: Array) -> void:
	for l in t.get("lots", []):
		if str(l.get("use", "")) == "house":
			mids.append(Vector2(float(l["mid"][0]), float(l["mid"][1])))
			yaws.append(int(l["yaw"]))


# The house code takes the street lot under its lot rect (when it makes the lot order) for works `owner` ("house_N"). False when the rect
# is on no free street lot (a roadside spot).
func take_lot(t: Dictionary, rect: Dictionary, owner: String) -> bool:
	var l: Dictionary = lot_under(t, rect)

	if l.is_empty() or str(l.get("state", "")) != "free":
		return false

	free_lot(t, owner)   # a house holds one street lot: an older one (its spot dropped) is free again
	l["state"] = "taken"
	l["owner"] = owner
	town._dirty = true
	return true


# The street lot of works `owner` is free again: its house order went to the next spot or was dropped (bug hunt #2807: the lot stayed taken).
func free_lot(t: Dictionary, owner: String) -> void:
	for l in t.get("lots", []):
		if str(l.get("owner", "")) == owner and str(l.get("state", "")) == "taken":
			l["state"] = "free"
			l.erase("owner")
			town._dirty = true


# The street lot that a building's own lot rect sits on (its middle within 1 m): _lot_taken does not count it against that building.
func lot_under(t: Dictionary, rect: Dictionary) -> Dictionary:
	var c: Vector2 = Vector2(float(rect["x"]), float(rect["z"]))

	for l in t.get("lots", []):
		if Vector2(float(l["mid"][0]), float(l["mid"][1])).distance_to(c) < 1.0:
			return l

	return {}


# Whether p is on a street lot or within street_keep_m of a street line: no tree is planted there (_plant_grid).
func built_up(t: Dictionary, p: Vector2) -> bool:
	for l in t.get("lots", []):
		if town._lot_box(l["rect"]).has_point(p):
			return true

	for s in t.get("streets", []):
		if Geometry2D.get_closest_point_to_segment(p, Vector2(float(s["a"][0]), float(s["a"][1])), Vector2(float(s["b"][0]), float(s["b"][1]))).distance_to(p) < float(_sc().get("street_keep_m", 4.0)):
			return true

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "lot" and job.has("rect") and town._lot_box(job["rect"]).has_point(p):
			return true   # a town building's lot

	return false
