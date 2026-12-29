extends RefCounted

# The miner's instruction set (Dave 25 Dec 2026, R-NPC-JOB-SETS: one set a job title, never combined): his steps in the adit mine
# (shaft sections) and in the open pit, with the pick he digs with. Static functions; `town` is the ServerTown node. Moved out of
# server_town.gd as it was (no rule change). Also boulder mining (_mine_step) and the order close. Pax's mine and pit plans and the tunnel floor the walkers use stay there.

const TownOreFirst := preload("res://src/stream/town_ore_first.gd")

# One miner's step on a section: lay it, carry its timbers from the yard and put them in, dig the next grid point, or finish it.
static func _shaft_step(town, t: Dictionary, job: Dictionary) -> bool:
	if bool(job.get("deliver", false)) or int(job.get("blocked_day", -1)) >= town._day(town._now()):
		return false   # the pack is on its way, or no timbers in town until Tom's next buy

	if str(job["phase"]) == "lay":
		var o: Array = job["o"]
		var got: Dictionary = town.items.crew_shaft_lay(Vector3(float(o[0]), float(o[1]), float(o[2])), int(job["yaw"]), int(job["pitch"]), str(t["id"]))

		if not got.has("id"):
			return _mine_close(town, t, job, "section %d was refused (%s)" % [int(job["sec"]) + 1, str(got.get("why", "refused"))])

		job["site"] = int(got["id"])
		job["phase"] = "timber"
		town._dirty = true
		town._log(t, "%s is laid out" % str(job["name"]))
		return false

	if str(job["phase"]) == "timber":
		var need: Dictionary = town.items.crew_site_needs(int(job["site"]))

		if need.is_empty():
			return _mine_close(town, t, job, "section %d is gone" % (int(job["sec"]) + 1))

		if need.has("built"):
			job["phase"] = "dig"

			for store in ["carry", "spare"]:   # timbers left over (a player put some in) go in the pack, back to the yard with the ore
				for item in job.get(store, {}):
					var num: String = str(town.items.town_item_number(str(item)))
					job["pack"][num] = int(job["pack"].get(num, 0)) + int(job[store][item])

				job[store] = {}

			town._dirty = true
			return false

		var carry: Dictionary = job.get("carry", {})

		if not carry.is_empty():   # back at the section with the timbers: they go in
			for item in carry:
				var put: int = town.items.crew_site_add(int(job["site"]), str(item), int(carry[item]))

				if int(carry[item]) > put:
					var spare: Dictionary = job.get("spare", {})
					spare[item] = int(spare.get(item, 0)) + int(carry[item]) - put
					job["spare"] = spare

			job["carry"] = {}
			town._dirty = true
			return false

		if not bool(job.get("fetching", false)):
			job["fetching"] = true   # the miner walks to the yard for them (work_spot): no goods out of the air
			return false

		var room: int = int(town.cfg.get("mine", {}).get("carry", 20))

		for r in need["needs"]:   # at the yard: as much as he carries, from town stock
			var took: int = town._build_take(t, job, str(r[0]), mini(int(r[1]), room))

			if took > 0:
				carry[str(r[0])] = int(carry.get(str(r[0]), 0)) + took
				room -= took

			if room <= 0:
				break

		if carry.is_empty():
			job["blocked_day"] = town._day(town._now())
			town._log(t, "%s waits for its timbers: %s" % [str(job["name"]), ", ".join((need["needs"] as Array).map(func(r): return "%d %s" % [int(r[1]), str(r[0])]))])
			return false

		job["carry"] = carry
		job.erase("fetching")
		town._dirty = true
		return false

	var grid: int = town.items.crew_shaft_grid()

	if int(job["k"]) >= grid:
		if not (job.get("pack", {}) as Dictionary).is_empty():
			town._pack_off(t, job)
			return false

		if not town.items.crew_shaft_finish(int(job["site"])):
			job["finish_tries"] = int(job.get("finish_tries", 0)) + 1

			if int(job["finish_tries"]) > 3:
				return _mine_close(town, t, job, "%s will not finish" % str(job["name"]))

			job["phase"] = "timber"   # its timbers came out (a player): in again first
			return false

		_tunnel_add(town, t, job, float(town.items.crew_shaft_size()[0]))

		if bool(job.get("final", false)):
			town._finish(t, job, "%s is dug and timbered" % str(job["name"]))
			_mine_close(town, t, job, "it is worked to %s" % "its last section")
			return true

		return town._finish(t, job, "%s is dug and timbered" % str(job["name"]))

	var dug: Dictionary = town.items.crew_shaft_dig(int(job["site"]), int(job["k"]), _pick_material(town, job))

	if dug.has("goods") and not dug.has("open"):
		town._wear(t, job)   # the dig was a blow: only it wears the pick (a wait, a refusal or open ground does not, as a player's)

	if dug.has("wait"):
		town._ground_wait(t, job)
		return false

	job.erase("wait_ms")

	if dug.has("why"):
		if not (job.get("pack", {}) as Dictionary).is_empty():
			town._pack_off(t, job)   # what is in hand goes to the site or the yard first (no goods vanish)
			return false

		return _mine_close(town, t, job, "%s: %s" % [str(job["name"]), str(dug["why"])])

	var rows: int = maxi(floori(float(town.items.crew_shaft_grid()) / 3.0), 1)
	_tunnel_add(town, t, job, float(town.items.crew_shaft_size()[0]) * float(mini(int(job["k"]) + 1, rows)) / float(rows))   # the grid's first row runs the length
	job["k"] = int(job["k"]) + 1
	var face: Vector2 = _shaft_face(town, job)
	var goods: Dictionary = dug.get("goods", {})
	town._mine_goods(job, {"pos": Vector3(face.x, 0.0, face.y), "goods": goods.keys().map(func(kind): return [int(kind), int(goods[kind])])})
	town._dirty = true

	if town._pack_total(job) >= town._pack_size(job):
		town._pack_off(t, job)

	return false


# Where the miner of a section stands: at the dig face, the grid row he digs, in the open part of the tunnel.
static func _shaft_face(town, job: Dictionary) -> Vector2:
	var o: Array = job["o"]
	var size: Array = town.items.crew_shaft_size()
	var rows: int = maxi(floori(float(town.items.crew_shaft_grid()) / 3.0), 1)
	var dug_m: float = float(size[0]) * float(int(job["k"]) % rows) / float(rows) * cos(deg_to_rad(float(job["pitch"])))
	var fwd: Vector2 = Vector2(cos(deg_to_rad(float(job["yaw"]))), -sin(deg_to_rad(float(job["yaw"]))))
	return Vector2(float(o[0]), float(o[2])) + fwd * maxf(dug_m - 1.0, 0.0)


# The best pick material among the order's miners ("stone" when none is known).
static func _pick_material(town, job: Dictionary) -> String:   # the pick this step's blow is struck with (the one _wear wears after the dig), as a player's own pick (review of the ore refresh)
	var tool_id: String = _next_tool(town, job)
	var m: String = town.items.crew_tool_material(tool_id) if tool_id != "" else ""
	return m if m != "" else "stone"


# The tool a shaft or pit step's dig is struck with: the first unbroken one of its class held by the worker whose turn _wear takes next.
static func _next_tool(town, job: Dictionary) -> String:
	var ws: Array = job.get("workers", [])
	var rec: Dictionary = {} if ws.is_empty() else town.staff.get(str(ws[int(job.get("wear_i", 0)) % ws.size()]), {})
	return town._hand_tool(rec, town._tool_kind(rec, job))


# A section's dug length joins the town's tunnel (the NPCs' feet follow its floor: tunnel_floor), so the miner walks in to the face as it moves.
static func _tunnel_add(town, t: Dictionary, job: Dictionary, dug_m: float) -> void:
	var tunnel: Array = t.get("tunnel", [])

	for s in tunnel:
		if str(s.get("job", "")) == str(job["id"]):
			s["dug"] = maxf(float(s["dug"]), dug_m)
			town._dirty = true
			return

	tunnel.append({"job": str(job["id"]), "o": job["o"], "yaw": int(job["yaw"]), "pitch": int(job["pitch"]), "mouth": int(job["sec"]) == 0, "dug": dug_m})
	t["tunnel"] = tunnel
	var size: Array = town.items.crew_shaft_size()
	var o: Vector2 = Vector2(float(job["o"][0]), float(job["o"][2]))
	var reach: float = float(size[0]) + float(size[1])
	var box: Array = t.get("tunnel_box", [o.x - reach, o.x + reach, o.y - reach, o.y + reach])
	t["tunnel_box"] = [minf(float(box[0]), o.x - reach), maxf(float(box[1]), o.x + reach), minf(float(box[2]), o.y - reach), maxf(float(box[3]), o.y + reach)]
	t["tunnel_size"] = size
	town._dirty = true


# One miner's step on a pit layer: dig its next grid point (ore in the deposit, stone in rock, nothing from soil), or carry the pack off, or
# finish the layer. The floor the NPCs walk follows the rows dug (tunnel_floor).
static func _pit_step(town, t: Dictionary, job: Dictionary) -> bool:
	if bool(job.get("deliver", false)):
		return false

	var grid: int = int(job["nu"]) * int(job["nv"])

	if int(job["k"]) >= grid:
		if not (job.get("pack", {}) as Dictionary).is_empty():
			town._pack_off(t, job)
			return false

		_pit_done(town, t, job, int(job["layer"]) + 1, 0)

		if bool(job.get("final", false)) and job.has("dig"):
			return town._finish(t, job, "%s is dug; the %s pit is done" % [str(job["name"]), str(job["dig"])])

		if bool(job.get("final", false)):
			town._finish(t, job, "%s is dug" % str(job["name"]))
			_mine_close(town, t, job, "the pit is dug to the deposit's bottom")
			return true

		return town._finish(t, job, "%s is dug" % str(job["name"]))

	var p: Vector2 = _pit_point(job, int(job["k"]))
	var layer_m: float = float(job.get("layer_m", town.cfg.get("pit", {}).get("layer_m", 2.0)))
	var y: float = town._ground_at(p) - float(job["layer"]) * layer_m - layer_m * 0.5
	var tier: int = town.items.crew_tool_tier(_next_tool(town, job)) if job.has("dig") else 1   # the shovel's tier adds to the soil yield, as a player's (digging.json tier_extra)
	var dug: Dictionary = town.items.crew_pit_dig(Vector3(p.x, y, p.y), _pick_material(town, job), int(town.cfg.get("dig_pits", {}).get("digs_a_sphere", 3)) if job.has("dig") else 0, tier)   # a dig pit: shovel digs (server_mines takes no ore with a shovel)

	if dug.has("goods") and not dug.has("open"):
		town._wear(t, job)   # the dig was a blow: only it wears the pick or shovel (a wait, a refusal or open ground does not, as a player's)

	if dug.has("wait"):
		town._ground_wait(t, job)
		return false

	job.erase("wait_ms")

	if dug.has("why"):
		if not (job.get("pack", {}) as Dictionary).is_empty():
			town._pack_off(t, job)
			return false

		if job.has("dig"):
			return _dig_pit_close(town, t, job, str(dug["why"]))

		return _mine_close(town, t, job, "%s: %s" % [str(job["name"]), str(dug["why"])])

	job["k"] = int(job["k"]) + 1
	_pit_done(town, t, job, int(job["layer"]), floori(float(job["k"]) / float(maxi(int(job["nu"]), 1))))
	var goods: Dictionary = dug.get("goods", {})
	town._mine_goods(job, {"pos": Vector3(p.x, 0.0, p.y), "goods": goods.keys().map(func(kind): return [int(kind), int(goods[kind])])})
	town._dirty = true

	if town._pack_total(job) >= town._pack_size(job):
		town._pack_off(t, job)

	return false


# One miner's step: stones (now and then flint or ore) off the rock nearest the road piece into the job's pack. A full pack, or no rock left
# with a part pack, goes to the yard (work_spot; plan() lays it on the piles on arrival). No rock and an empty pack empty_tries times: done.
static func _mine_step(town, t: Dictionary, job: Dictionary) -> bool:
	if bool(job.get("deliver", false)):
		return false   # the pack is on its way to the yard (more steps of this tick wait)

	var mc: Dictionary = town.cfg.get("mining", {})
	var tool_id: String = town._blow_tool_id(job)

	# NPC same rules (coordinator 24 Dec 2026, review #3062): no blow from afar. A step with no rock chosen looks for the nearest rock within
	# mining.reach_m of the piece (crew_mine_find) and sends the miner to it (job.at: work_spot; _at_work counts his steps only there); the
	# next steps strike that rock where he stands (crew_mine within mining.hit_m of it). The pick wears only on a blow (DIG_WEAR_KINDS).
	if not job.has("rock"):
		if TownOreFirst.loose_step(town, t, job, float(mc.get("reach_m", 30.0))):
			return false   # a loose ore piece first (mining.ore_first, town_ore_first.gd)

		var found: Dictionary = town.items.crew_mine_find(TownOreFirst.seg(town, job), float(mc.get("reach_m", 30.0)), tool_id)

		if found.has("pos"):
			job["rock"] = [found["pos"].x, found["pos"].y, found["pos"].z]
			job["at"] = [found["pos"].x, found["pos"].z]
			job.erase("wait_ms")
			job["empty"] = 0
			return false

		if found.has("wait"):
			town._ground_wait(t, job)
			return false

		job.erase("wait_ms")
		return _mine_empty(town, t, job, mc) if not found.has("no_tool") else false

	var rock: Vector3 = Vector3(float(job["rock"][0]), float(job["rock"][1]), float(job["rock"][2]))
	var got: Dictionary = town.items.crew_mine({"a": rock, "b": rock}, float(mc.get("hit_m", 0.5)), tool_id)   # one blow with the miner's own pick, by the player's rules (Dave 23 Dec 2026)

	if got.has("wait"):
		town._ground_wait(t, job)
		return false   # no player near the piece: its rocks are not laid out

	job.erase("wait_ms")

	if got.has("no_tool"):
		return false   # no tool that breaks rock (a hand counts only with a pick, so this is rare)

	if got.is_empty():
		job.erase("rock")   # that rock is gone: the next step looks for another
		return false

	job["empty"] = 0
	town._wear(t, job)   # the blow landed: only it wears the pick

	if (got.get("goods", []) as Array).is_empty():
		return false   # the blow cracked the rock but broke nothing off yet (a soft pick: the fraction carries over)

	town._mine_goods(job, got)
	_note_vein(town, t, job, got)

	if town._pack_total(job) >= town._pack_size(job):
		town._pack_off(t, job)

	return false


# No rock near the piece: a full pack goes to the yard first; mining.empty_tries looks with none end the piece.
static func _mine_empty(town, t: Dictionary, job: Dictionary, mc: Dictionary) -> bool:
	if not (job.get("pack", {}) as Dictionary).is_empty():
		town._pack_off(t, job)
		return false

	job["empty"] = int(job.get("empty", 0)) + 1

	if int(job["empty"]) >= int(mc.get("empty_tries", 3)):
		return town._finish(t, job, "%s done: no rock left near the road" % str(job.get("name", "mining")))

	return false


# Ore vein plan stage 1 (Dave 21 Dec 2026, cmsg_01CXrz1MQazDDtx9aw4upYFpPP4CwxPEE2ZRFWg4YJ6vePg "make it so"; plan
# /mnt/project-files/mine-standards/Ore_Vein_Plan_v1.md sections 5 and 6). A miner who breaks a rock within veins.find_m of a mine vein's line
# (resource_context metal_veins: the source veins of copper, tin and iron) finds that vein. The town keeps the find (t["finds"]: its metal,
# the spot on the line nearest the rock, the distance from the flag, the day, the miner). Each ore rock broken is counted by its ore
# (t["ore_rocks"]). One distance test per vein near the rock: no scan.
static func _note_vein(town, t: Dictionary, job: Dictionary, got: Dictionary) -> void:
	var vc: Dictionary = town.cfg.get("veins", {})

	if vc.is_empty() or not got.has("pos"):
		return

	var ore: String = str(got.get("ore", ""))

	if ore != "":
		var rocks: Dictionary = t.get("ore_rocks", {})
		rocks[ore] = int(rocks.get(ore, 0)) + 1
		t["ore_rocks"] = rocks

	var pos: Vector3 = got["pos"]
	var finds: Array = t.get("finds", [])

	for v in town.items.crew_veins_near(pos, float(vc.get("find_m", 15.0))):
		if finds.any(func(f): return int(f["id"]) == int(v["id"])):
			continue   # found before

		var head: Vector2 = Vector2(float(v["x"]), float(v["z"]))
		var dir: Vector2 = v.get("dir", Vector2.RIGHT)
		var spot: Vector2 = head + dir * clampf((Vector2(pos.x, pos.z) - head).dot(dir), 0.0, float(v.get("length", 0.0)))   # a deposit: its middle
		var who: String = "a miner"

		for id in job.get("workers", []):
			who = str(town.staff.get(str(id), {}).get("name", who))
			break

		var dist: int = int(round(spot.distance_to(Vector2(float(t["x"]), float(t["z"])))))
		var kind: String = str(v.get("kind", "vein"))
		var found: Dictionary = {"id": int(v["id"]), "metal": str(v["metal"]), "kind": kind, "x": snappedf(spot.x, 0.1), "z": snappedf(spot.y, 0.1),
			"head": [snappedf(head.x, 0.1), snappedf(head.y, 0.1)], "dir": [snappedf(dir.x, 0.001), snappedf(dir.y, 0.001)], "length": snappedf(float(v.get("length", 0.0)), 0.1),
			"dist_m": dist, "day": town._day(town._now()), "by": who, "state": "found"}

		for key in ["a", "b", "yaw", "top", "thick"]:   # a deposit's shape (Pax lays the pit over it)
			if v.has(key):
				found[key] = snappedf(float(v[key]), 0.001)

		finds.append(found)
		t["finds"] = finds
		town._dirty = true
		town._log(t, "%s found the signs of a %s %s %d m from the flag, at %d, %d; Tom puts it on the town map" % [who, str(v["metal"]), "deposit" if kind == "deposit" else "vein", dist, int(spot.x), int(spot.y)])


# The town mine closes: its find is "mined" (or what stopped it is logged), the rest of its sections are dropped, and the miners go back to the
# boulders. True (the order is done).
static func _mine_close(town, t: Dictionary, job: Dictionary, why: String) -> bool:
	var m: Dictionary = t.get("mine", {})

	for f in t.get("finds", []):
		if int(f["id"]) == int(m.get("find", -1)):
			f["state"] = "mined"

	for j in t.get("jobs", []):
		if str(j.get("kind", "")) in ["shaft", "pit"] and str(j["id"]).begins_with("%s_%s_" % [t["id"], str(m.get("key", "-"))]) and str(j.get("state", "")) != "done":
			if not (j.get("pack", {}) as Dictionary).is_empty() and j != job:
				continue   # (a pack is carried off first: _shaft_step)

			j["done"] = true
			j["state"] = "done"
			j["workers"] = []

	var done_list: Array = t.get("mines_done", [])
	done_list.append({"n": int(m.get("n", 0)), "find": int(m.get("find", -1)), "day": town._day(town._now())})
	t["mines_done"] = done_list
	t.erase("mine")
	town._dirty = true
	town._log(t, "Tom: the town's mine closes: %s; the miners go back to the boulders" % why)
	return true


# A layer's grid point k: [x, z] (row by row along the long way).
static func _pit_point(job: Dictionary, k: int) -> Vector2:
	var nu: int = maxi(int(job["nu"]), 1)
	var nv: int = maxi(int(job["nv"]), 1)
	var u: float = lerpf(float(job["u0"]), float(job["u1"]), (float(k % nu) + 0.5) / float(nu))
	var v: float = lerpf(-float(job["w"]), float(job["w"]), (float(floori(float(k) / float(nu))) + 0.5) / float(nv))
	return Vector2(float(job["c"][0]), float(job["c"][1])) + Vector2(u, v).rotated(float(job["yaw"]))


# The pit's floor for the walkers: `done` layers dug, and `rows` rows of the next.
static func _pit_done(_town, t: Dictionary, job: Dictionary, done: int, rows: int) -> void:
	for pit in t.get("pits", []):
		if str(job["id"]).begins_with("%s_%s_p" % [t["id"], str(pit["key"])]):
			pit["done"] = done
			pit["rows"] = rows
			pit["cur"] = {"u0": job["u0"], "u1": job["u1"], "w": job["w"], "nu": job["nu"], "nv": job["nv"]}


# A dig pit that cannot go on (a building or a kept place in the way): its open layers end; the next day may lay another pit.
static func _dig_pit_close(town, t: Dictionary, job: Dictionary, why: String) -> bool:
	var key: String = str(job["id"]).substr(0, str(job["id"]).rfind("_p"))   # the later layers wait on this one ("after"): their packs are empty

	for j in t.get("jobs", []):
		if str(j.get("kind", "")) == "pit" and str(j["id"]).substr(0, str(j["id"]).rfind("_p")) == key and str(j.get("state", "")) != "done":
			j["done"] = true
			j["state"] = "done"
			j["workers"] = []

	town._dirty = true
	town._log(t, "Pax: %s stops: %s" % [str(job["name"]), why])
	return true
