extends RefCounted

# The miner's instruction set (Dave 25 Dec 2026, R-NPC-JOB-SETS: one set a job title, never combined): his steps in the adit mine
# (shaft sections) and in the open pit, with the pick he digs with. Static functions; `town` is the ServerTown node. Moved out of
# server_town.gd as it was (no rule change). Pax's mine and pit plans, the tunnel floor the walkers use and the order close stay there.

# One miner's step on a section: lay it, carry its timbers from the yard and put them in, dig the next grid point, or finish it.
static func _shaft_step(town, t: Dictionary, job: Dictionary) -> bool:
	if bool(job.get("deliver", false)) or int(job.get("blocked_day", -1)) >= town._day(town._now()):
		return false   # the pack is on its way, or no timbers in town until Tom's next buy

	if str(job["phase"]) == "lay":
		var o: Array = job["o"]
		var got: Dictionary = town.items.crew_shaft_lay(Vector3(float(o[0]), float(o[1]), float(o[2])), int(job["yaw"]), int(job["pitch"]), str(t["id"]))

		if not got.has("id"):
			return town._mine_close(t, job, "section %d was refused (%s)" % [int(job["sec"]) + 1, str(got.get("why", "refused"))])

		job["site"] = int(got["id"])
		job["phase"] = "timber"
		town._dirty = true
		town._log(t, "%s is laid out" % str(job["name"]))
		return false

	if str(job["phase"]) == "timber":
		var need: Dictionary = town.items.crew_site_needs(int(job["site"]))

		if need.is_empty():
			return town._mine_close(t, job, "section %d is gone" % (int(job["sec"]) + 1))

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
				return town._mine_close(t, job, "%s will not finish" % str(job["name"]))

			job["phase"] = "timber"   # its timbers came out (a player): in again first
			return false

		_tunnel_add(town, t, job, float(town.items.crew_shaft_size()[0]))

		if bool(job.get("final", false)):
			town._finish(t, job, "%s is dug and timbered" % str(job["name"]))
			town._mine_close(t, job, "it is worked to %s" % "its last section")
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

		return town._mine_close(t, job, "%s: %s" % [str(job["name"]), str(dug["why"])])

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

		town._pit_done(t, job, int(job["layer"]) + 1, 0)

		if bool(job.get("final", false)) and job.has("dig"):
			return town._finish(t, job, "%s is dug; the %s pit is done" % [str(job["name"]), str(job["dig"])])

		if bool(job.get("final", false)):
			town._finish(t, job, "%s is dug" % str(job["name"]))
			town._mine_close(t, job, "the pit is dug to the deposit's bottom")
			return true

		return town._finish(t, job, "%s is dug" % str(job["name"]))

	var p: Vector2 = town._pit_point(job, int(job["k"]))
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
			return town._dig_pit_close(t, job, str(dug["why"]))

		return town._mine_close(t, job, "%s: %s" % [str(job["name"]), str(dug["why"])])

	job["k"] = int(job["k"]) + 1
	town._pit_done(t, job, int(job["layer"]), floori(float(job["k"]) / float(maxi(int(job["nu"]), 1))))
	var goods: Dictionary = dug.get("goods", {})
	town._mine_goods(job, {"pos": Vector3(p.x, 0.0, p.y), "goods": goods.keys().map(func(kind): return [int(kind), int(goods[kind])])})
	town._dirty = true

	if town._pack_total(job) >= town._pack_size(job):
		town._pack_off(t, job)

	return false
