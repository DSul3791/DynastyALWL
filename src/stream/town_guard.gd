extends RefCounted

# The guard's instruction set (Dave 25 Dec 2026, R-NPC-JOB-SETS: one set a job title, never combined): his patrol, his weapon
# (fetched from the yard, or made) and his place among the guards. Static functions; `town` is the ServerTown node. Moved out of
# server_town.gd as it was (no rule change). Tom's weapon buys for the guards and the guard count stay there.

# A guard's duty (thread picks, open to Dave): guards take turns, the first a day shift (work_hours), the next a night shift, and so on. On a
# day shift he walks the main roads: from the founding stone to the far end of each finished road and back (on the roads, keep right). On a
# night shift he stands by the founding stone. Off his shift, or unpaid, he is away. A fight near him comes first (server_npcs, the guards'
# defence).
static func _guard_plan(town, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var t: Dictionary = town.town_of(str(rec["town"]))
	var hour: float = fposmod(town._now(), town.DAY_S) / 3600.0
	var hours: Array = town.shift_hours(t)
	var day: bool = hour >= float(hours[0]) and hour < float(hours[1])
	var k: int = _guard_index(town, t, str(rec["id"]))

	var pay_day: int = town._day(town._now()) - (1 if hour < float(hours[0]) else 0)   # the night after midnight belongs to the day he was paid (wages come at 7:00)

	for _i in int(town.cfg.get("week_days", 7)):   # no wages on a day off, but the guards work it (Dave 22 Dec 2026): the last work day's pay holds
		if town._work_day((float(pay_day) + 0.5) * town.DAY_S, t):
			break

		pay_day -= 1

	var paid: bool = int(rec.get("paid_day", -1)) >= pay_day

	if t.is_empty() or not t.has("centre"):
		return {"away": true}

	if not paid or day != (k % 2 == 0):   # off duty (Lane A #2738: an off-duty guard went "away" 64 m out and vanished): the camp, as the others
		if str(t.get("inn", {}).get("state", "")) == "built":
			var pack: Dictionary = town._camp_pack_up(t, rec, npc)
			return pack if not pack.is_empty() else town._night(t, rec, npc)

		return town._camp_night(t, rec, npc)

	if rec.has("store_due"):
		var fetch: Dictionary = town._store_walk(t, rec, npc)

		if not fetch.is_empty():
			return fetch   # on duty: to the smithy's store for the weapon the smith made him first

	var bought: Dictionary = _guard_fetch(town, t, rec, npc)

	if not bought.is_empty():
		return bought   # on duty: to the yard's goods end for the weapon Tom bought him

	var make: Dictionary = _guard_make_weapon(town, t, rec, npc)

	if not make.is_empty():
		return make

	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var stops: Array = _patrol_stops(town, t, stone) if day else []

	var gate: Dictionary = {} if day else town.walls.gate_post(t, k)

	if not gate.is_empty():   # night, the wall built: inside a gate, facing out (gate guards plan, town_walls.gd gate_post)
		if Vector2(gate["pos"].x - npc["pos"].x, gate["pos"].z - npc["pos"].z).length() > 0.8:
			return {"goal": town._via_road(rec, npc, gate["pos"]), "mps": 1.3}

		return {"face": gate["face"], "work": false}

	if stops.is_empty():   # night, or no finished road yet: by the stone, a few metres out by turn
		var post: Vector3 = town._v3(stone + Vector2.from_angle(float(k) * TAU / 4.0) * float(town.cfg.get("guards", {}).get("post_m", 6.0)))

		if Vector2(post.x - npc["pos"].x, post.z - npc["pos"].z).length() > 0.8:
			return {"goal": town._via_road(rec, npc, post), "mps": 1.3}

		return {"face": town._v3(stone + (Vector2(post.x, post.z) - stone) * 3.0), "work": false}   # watching outward

	var i: int = posmod(int(rec.get("patrol", 0)), stops.size())
	var at: Vector3 = town._v3(stops[i])

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() <= float(town.cfg.get("guards", {}).get("stop_m", 3.0)):
		rec["patrol"] = i + 1
		town._dirty = true
		at = town._v3(stops[posmod(i + 1, stops.size())])

	return {"goal": town._via_road(rec, npc, at), "mps": float(town.cfg.get("guards", {}).get("patrol_mps", 1.3))}


# A guard with no weapon before the town's first yard sale makes his own (coordinator 22 Dec 2026: the founding funds are kept back for the
# wages then, so Tom buys none): on duty, when the piles by the fire hold the goods of guards.make (stone, stick above the tools' share,
# twine made or its fibre), he walks to his bench seat, works there guards.make_s game seconds and takes the goods: he has the weapon. {} otherwise.
static func _guard_make_weapon(town, t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var gc: Dictionary = town.cfg.get("guards", {})
	var item: String = str(gc.get("make", ""))

	if item == "" or str(rec.get("weapon", "")) != "" or bool(t.get("goods_sold", false)) or town.items == null or not t.has("camp"):
		rec.erase("make_s")
		return {}

	var needs: Array = town.items.crew_recipe(item).get("needs", [])
	var fibre: int = 0

	if needs.is_empty():
		return {}   # no such recipe: no weapon out of the air

	for need in needs:
		var n: int = int(need[1])
		var have: int = town._tool_have(t, str(need[0]))

		if str(need[0]) == "stick":
			have -= town._sticks_kept(t)

		if str(need[0]) == "twine" and have < n:
			fibre = (n - have) * town._twine_fibre()   # twisted at the bench from the fibre on its pile
			have = n if town._camp_has(t, "plant_fibre") >= fibre else have

		if have < n:
			rec.erase("make_s")
			return {}   # not enough by the fire: Tom buys one when the money allows (_arm_guard)

	var seat: Vector3 = town._bench_seat(t, rec)

	if Vector2(seat.x - npc["pos"].x, seat.z - npc["pos"].z).length() > 0.8:
		rec.erase("make_s")
		return {"goal": town._via_road(rec, npc, seat), "mps": 1.3}

	if not rec.has("make_s"):
		rec["make_s"] = town._now()

	if town._now() - float(rec["make_s"]) < float(gc.get("make_s", 600.0)):
		return {"face": town._v3(Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))), "work": true}

	rec.erase("make_s")

	if fibre > 0:
		town._camp_take(t, "plant_fibre", fibre)
		var kit: Dictionary = t.get("kit", {})
		kit["twine"] = int(kit.get("twine", 0)) + floori(float(fibre) / float(town._twine_fibre()))
		t["kit"] = kit

	for need in needs:
		if town.RAW.has(str(need[0])):
			town._camp_take(t, str(need[0]), int(need[1]))
		else:
			t["kit"][str(need[0])] = int(t["kit"].get(str(need[0]), 0)) - int(need[1])

	rec["weapon"] = item
	town._dirty = true
	town._log(t, "%s made himself a %s at the fire from the town's stock" % [str(rec.get("name", rec["id"])), item.replace("_", " ")])
	return {"face": town._v3(Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))), "work": false}


static func _guard_index(town, t: Dictionary, id: String) -> int:
	var k: int = 0

	for sid in t.get("staff", []):
		if str(sid) == id:
			return k

		if str(town.staff.get(str(sid), {}).get("role", "")) == "guard":
			k += 1

	return k


# The patrol: the stone, then the far end of each main road's finished pieces (from the stone out, unbroken), the stone again between roads.
static func _patrol_stops(_town, t: Dictionary, stone: Vector2) -> Array:
	var done: Dictionary = {}

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "road" and bool(job.get("done", false)):
			done[str(job["id"])] = true

	var stops: Array = []

	for road in t.get("roads", []):
		var pts: Array = road.get("points", [])
		var far: int = -1

		for k in range(pts.size() - 1):
			if not done.has("%s_%s_%d" % [t["id"], str(road["to"]), k + 1]):
				break

			far = k + 1

		if far > 0:
			stops.append(stone)
			stops.append(Vector2(float(pts[far][0]), float(pts[far][1])))

	return stops


# A guard whose bought weapon waits at the yard's goods end walks there on duty and takes it (NPC same rules, Dave 23 Dec 2026: nothing
# handed over from afar). {} when none waits for him, or he gave up the walk today (tools.store_walk_s, as _store_walk).
static func _guard_fetch(town, t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var item: String = town._guard_buy_of(t, rec)
	var y: Dictionary = t.get("yard", {})

	if item == "" or not y.has("half_l") or int(rec.get("buy_skip", -1)) == town._day(town._now()):
		return {}

	var at: Vector3 = town._goods_spot(y, 0)

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > float(town.cfg.get("tools", {}).get("store_reach_m", 3.0)) - 0.5:
		var since: float = float(rec.get("buy_from", town._now()))

		if town._day(since) != town._day(town._now()):
			since = town._now()   # a walk cut off on an earlier day: the time starts again

		rec["buy_from"] = since

		if town._now() - since > float(town.cfg.get("tools", {}).get("store_walk_s", 14400.0)):
			town._log(t, "%s could not reach the yard for the %s Tom bought him; he tries again tomorrow" % [str(rec.get("name", rec.get("id", ""))), item])
			rec.erase("buy_from")
			rec["buy_skip"] = town._day(town._now())
			town._dirty = true
			return {}

		return {"goal": town._via_road(rec, npc, at), "mps": 1.6}

	rec.erase("buy_from")
	rec.erase("buy_skip")

	var waiting: Array = t.get("guard_buys", [])

	for k in waiting.size():
		if str(waiting[k][0]) == str(rec["id"]):
			waiting.remove_at(k)
			break

	if town._weapon_rank(item) > town._weapon_rank(str(rec.get("weapon", ""))):
		if str(rec.get("weapon", "")) != "":
			var old: Array = t.get("weapon_store", [])
			old.append(str(rec["weapon"]))   # the lesser one he took meanwhile goes into the store, as at the forge
			t["weapon_store"] = old

		rec["weapon"] = item
	else:
		var ws: Array = t.get("weapon_store", [])
		ws.append(item)   # he got a better one meanwhile: this one into the store
		t["weapon_store"] = ws

	town._log(t, "%s took the %s Tom bought him at the yard" % [str(rec["name"]), item])
	town._dirty = true
	return {"work": true, "face": at}
