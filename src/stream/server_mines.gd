extends RefCounted

# Mine shafts on the server (Dave 4 Dec 2026; docs/design/MINE_SHAFTS.md; the shared rules in src/shared/mine_shaft.gd). A Mine shaft is a
# hammer blueprint: placed, it is a guide box (and a blueprint site for its timbers, filled with the hammer like any other). A shovel or pick dig
# aimed into an open guide takes only ground inside it and gives what it dug (ore where it cuts a mine vein, stone in rock, the ground's own
# yield near the surface). Each dig counts the share of the box still solid ("left", 0..100 on the row, shown over a shovel in the status strip
# while you stand in it). With done_left or less left and its timbers in, the rest is cut to the shape and it is drawn timbered ("done").
# Its timbers hold the ground from the moment it is placed (Dave 4 Dec 2026: "Once the tunnel is placed the supports provide stability as we
# previously discussed in our design documentation"; DESIGN_IDEAS.md 11.2): structures.json mine_shaft "support", the Beam's numbers.

const MineShaft := preload("res://src/shared/mine_shaft.gd")
const NpcCamp := preload("res://src/shared/npc_camp.gd")
const PlacementRules := preload("res://src/shared/placement_rules.gd")
const KIND := "mine_shaft"
const PITCH_OFFSET := 0           # the placing action's b carries the pitch in whole signed degrees (+ PITCH_OFFSET); 0, as a saved plan or a test sends, is level
const WORD_GAP_MS := 8000         # a "needs a pick" word is said at most this often to one player
const VEIN_STATE := 900           # world-row state of a mine vein's look row (no structure may take it; BOG_STATE 229 is the bog iron's)
const VEIN_ID_BASE := 1900000000  # mine vein look rows count down from here (int32, below the bog ids, far above _next_id)
const MIN_DIG_R_M := 0.25         # a dig kept off the ore smaller than this is not dug at all

var host = null                   # the items module (server_items.gd)
var _open: Dictionary = {}        # id -> true: the guides not yet done (stale ids dropped when read)
var _open_built: bool = false
var _vein_y: Dictionary = {}      # mine vein id -> where its line starts (y), from the generated ground at its source, once a run
var _vein_ids: Dictionary = {}    # mine vein id -> its look row id, one per vein per run
var _told_ms: Dictionary = {}     # peer -> when they were last told their tool breaks ore to stone


func cfg() -> Dictionary:
	return (host._structures.get(KIND, {}) as Dictionary).get("mine", {})


func is_mine(kind: String) -> bool:
	return kind == KIND


static func pitch_of_code(b: int) -> float:
	return float(b - PITCH_OFFSET)


# Every section standing, as MineShaft.snap reads them.
func rows() -> Array:
	var out: Array = []

	for id in host._items:
		var it: Dictionary = host._items[id]

		if it.has("struct") and str(it["struct"].get("kind", "")) == KIND:
			out.append({"pos": it["pos"], "yaw": float(it["struct"]["yaw"]), "pitch": float(it["struct"].get("pitch", 0.0))})

	return out


# The row extras a section sends (server_items._struct_extra): its tilt, the share left to dig in percent, done.
func extra_of(it: Dictionary, extra: Dictionary) -> void:
	var st: Dictionary = it["struct"]
	extra["pitch"] = float(st.get("pitch", 0.0))
	extra["left"] = int(round(100.0 * _share_left(st)))
	extra["done"] = bool(st.get("done", false))


# What a restart keeps of a section (server_items._save_copy writes it as row 24; the fixed columns hold only its spot and turn).
func saved_state(st: Dictionary) -> String:
	return JSON.stringify({"pitch": float(st.get("pitch", 0.0)), "mine": st.get("mine", {}), "done": bool(st.get("done", false))})


# Puts a saved section's tilt, share left and done back (server_items load, row 24).
func restore_state(st: Dictionary, text: String) -> void:
	var kept: Variant = JSON.parse_string(text)

	if typeof(kept) != TYPE_DICTIONARY:
		return

	st["pitch"] = float(kept.get("pitch", 0.0))
	st["done"] = bool(kept.get("done", false))

	if typeof(kept.get("mine", null)) == TYPE_DICTIONARY:
		st["mine"] = {"full": int(kept["mine"].get("full", 0)), "left": int(kept["mine"].get("left", 0)), "site": bool(kept["mine"].get("site", false))}


# The part of a section's sync signature (server_items._sync_record) that changes as it is dug: the percent left and done, so the strip's number
# and the timbers reach every player.
func sync_part(it: Dictionary) -> int:
	return 313 * int(round(100.0 * _share_left(it["struct"]))) + (7919 if bool(it["struct"].get("done", false)) else 0)


func _share_left(st: Dictionary) -> float:
	var m: Dictionary = st.get("mine", {})
	return 0.0 if int(m.get("full", 0)) <= 0 else clampf(float(m.get("left", 0)) / float(m["full"]), 0.0, 1.0)


# Placing one with the hammer (server_items._place hands it over once the blueprint is known and allowed). at: the ghost's spot, yaw_deg its
# turn (section yaw), code: pitch + PITCH_OFFSET. Snapped again here from the sections standing, so the client's ghost only proposes. Returns the refusal said to the player, "" when placed. any_reach: the look rig's (admin_lay), no reach limit.
func place(peer: int, at: Vector3, yaw_deg: int, code: int, blueprint: Dictionary, any_reach: bool = false, from_plan: bool = false) -> String:   # from_plan: a saved plan's piece, from PLAN_PIECE_REACH_M
	var c: Dictionary = cfg()

	if not host._peer_pos.has(peer) or not at.is_finite():
		var refused: String = "The game does not know where you are yet. Try again in a moment."
		host._say(peer, refused)
		return refused

	if not any_reach and (host._peer_pos[peer] as Vector3).distance_to(at) > PlacementRules.place_reach_of(not blueprint.is_empty(), from_plan, host.PLACE_REACH_M):   # a blueprint from BLUEPRINT_REACH_M (R-BUILD-BLUEPRINT-REACH)
		var refused: String = "Too far to place that."
		host._say(peer, refused)
		return refused

	var spot: Array = MineShaft.snap(c, rows(), at, float(yaw_deg), pitch_of_code(code))
	var origin: Vector3 = spot[0]
	var yaw: float = float(spot[1])
	var pitch: float = float(spot[2])
	var middle: Vector3 = MineShaft.middle(c, origin, yaw, pitch)

	if host.water_depth_at.is_valid() and float(host.water_depth_at.call(origin + Vector3(0.0, 0.1, 0.0))) > 0.05:
		var refused: String = "You cannot dig a mine shaft under water."
		host._say(peer, refused)
		return refused

	var standing: String = host._edit_blocker(middle, MineShaft.half_diagonal(c), false)

	if standing != "":
		var refused: String = "%s stands there: a mine shaft needs open ground." % standing
		host._say(peer, refused)
		return refused

	var mouth: bool = not host.ground_height.is_valid() or origin.y >= float(host.ground_height.call(origin.x, origin.z)) - PlacementRules.BLOCK_UNDER_M

	if mouth and peer != host.CREW_PEER:   # a section that starts at the surface takes the blockers of any piece (R-BUILD-BLUEPRINT-BLOCKERS), not a deeper one
		var blocked: String = host._footprint_refusal(KIND, origin, int(round(yaw)), true, PlacementRules.clear_box(host._structures_cfg, KIND, origin, yaw, true))

		if blocked != "":
			host._say(peer, blocked)
			return blocked

	if NpcCamp.within_keep(origin) or NpcCamp.within_keep(middle):
		var why: String = PlacementRules.reason_text(NpcCamp.keep_reason(middle if NpcCamp.within_keep(middle) else origin))
		var refused: String = why.left(1).to_upper() + why.substr(1) + "."   # the camp keep, as every other piece (server_items._place)
		host._say(peer, refused)
		return refused

	var on_vein: bool = float(_vein_near(middle)[0]) <= LAND_VEIN_M   # a shaft into a vein or deposit passes clan land (G13 review: a claim never locks an ore vein)

	for p in [origin, middle]:   # near another player's building, or on another clan's land (R-BUILD-PLACE-FREE, G13), as every other piece
		var near: String = host._others_near(peer, KIND, p)

		if near != "" and on_vein and host.land_why.is_valid() and near == str(host.land_why.call(host.key_of(peer), p)):
			continue   # only the land refused it: the vein is open to all (the 10 m rule round another's building still holds)

		if near != "":
			host._say(peer, near)
			return near

	var full: int = _solid_now(c, origin, yaw, pitch)

	if full <= 0 and host.ground_height.is_valid():
		var refused: String = "There is no ground to dig there: a mine shaft goes into the ground."
		host._say(peer, refused)
		return refused

	var def: Dictionary = host._structures.get(KIND, {})
	var entry: Dictionary = {"number": host.table.number_of(str(def.get("item", KIND))), "count": 1, "pos": origin, "left": 1.0e9,
		"struct": {"kind": KIND, "yaw": yaw, "pitch": pitch, "owner": str(host._peer_key.get(peer, "")), "born": host._now_game_s(),
			"mine": {"full": full, "left": full}}}

	if not blueprint.is_empty() and not host.free_build:
		entry["struct"]["site"] = {"bp": int(blueprint["number"]), "have": {}}
		entry["struct"]["mine"]["site"] = true   # its timbers come by the hammer: finishing the site raises the "placed" goal (_after_built)

	var id: int = host._next_id
	host._items[id] = entry
	host._next_id += 1
	host._grid_add(id, entry)
	_open[id] = true
	host._rebuild_supports()   # its timbers hold the ground from now (Dave 4 Dec 2026)

	if host.support_changed.is_valid():
		host.support_changed.call(origin)

	host._say(peer, "Mine shaft down. Dig out the green guide; hit it with a hammer to add its timbers.")
	host._dirty = true
	host.save_soon([id])
	try_finish(peer, id)   # placed in the open air: nothing to dig
	return ""


# The look rig's section (ACT_ADMIN_MINE, admin only): one level section at `at` turned `yaw_deg`, with its timbers (free build); `dug`
# cuts it out at once, rough walls, floor and timbers, as a finished one stands in the ground.
func admin_lay(peer: int, at: Vector3, yaw_deg: int, dug: bool) -> void:
	var was: bool = bool(host.free_build)
	host.free_build = true
	var refused: String = place(peer, at, yaw_deg, 0, {}, true)   # the rig lays it where the vein is, not within arm's reach (Lane A 191910cb: "Too far to place that")
	host.free_build = was

	if refused != "":
		print("server mines: the look rig's section at %s was refused: %s" % [str(at), refused])   # in the rig's log (Lane A 50d3776b: an iron spot showed no section and nothing said why)
		return

	if not dug:
		return

	for id in host._items:
		var it: Dictionary = host._items[id]

		if it.has("struct") and str(it["struct"].get("kind", "")) == KIND and not bool(it["struct"].get("done", false)) and (it["pos"] as Vector3).distance_to(at) < 0.5:
			(it["struct"]["mine"] as Dictionary)["left"] = 0
			try_finish(peer, int(id))
			return


# The open guide whose walls hold a dig, or -1: the one the player stands in (Dave 4 Dec 2026: "When inside the guide box the box translucent
# walls act like a ruler to stop you excavating material outside the box. But if you are outside the box you can still manipulate the terrain").
# feet: the player's position. Standing outside every guide, a dig is an ordinary dig, even into a guide's ground (recount_near keeps its number).
func guide_at(feet: Vector3) -> int:
	if host == null:
		return -1

	_build_open()
	var c: Dictionary = cfg()
	var near: float = MineShaft.len_m(c) + MineShaft.half_diagonal(c) + MineShaft.STAND_PAD_M   # the origin is at the back end: no guide farther off holds the feet
	var ids: Array = []
	var rows_in: Array = []

	for id in _open.keys():
		var it: Dictionary = host._items.get(id, {})

		if not it.has("struct") or str(it["struct"].get("kind", "")) != KIND or bool(it["struct"].get("done", false)):
			_open.erase(id)
			continue

		if (it["pos"] as Vector3).distance_to(feet) <= near:
			ids.append(int(id))
			rows_in.append({"pos": it["pos"], "yaw": float(it["struct"]["yaw"]), "pitch": float(it["struct"].get("pitch", 0.0))})

	var k: int = MineShaft.stand_pick(c, rows_in, feet)

	if k >= 0:
		return int(ids[k])

	return -1


# An ordinary dig at `centre` (radius r) by a player outside every guide: any open guide it reached counts its ground again, and finishes when dug
# out (server_items._dig).
func recount_near(peer: int, centre: Vector3, r: float) -> void:
	if host == null:
		return

	_build_open()
	var c: Dictionary = cfg()
	var reach: float = MineShaft.half_diagonal(c) + r

	for id in _open.keys():
		var it: Dictionary = host._items.get(id, {})

		if it.has("struct") and (it["pos"] as Vector3).distance_to(centre) <= reach + MineShaft.len_m(c) and MineShaft.middle(c, it["pos"], float(it["struct"]["yaw"]), float(it["struct"].get("pitch", 0.0))).distance_to(centre) <= reach:
			count_left(id)
			try_finish(peer, id)


# The mine veins a player near `here` can see, as world rows for the client's look (inventory_view _note_vein, ground_material.gd set_veins:
# the ore's own colour in cut ground, so ore left standing is seen to be ore; Dave 4 Dec 2026):
#   [id, 0, 0, its line's start, VEIN_STATE, {"to": its line's end, "r": its radius, "metal": "iron" | "copper" | "tin"}]
# A vein is one straight dipping line (resource_context._metal_veins), so one row draws all of it. Not sent until its start is known
# (_vein_start: never a tile read on the main thread).
func vein_rows_near(here: Vector3) -> Array:
	var out: Array = []

	if host == null or host.resource_context == null:
		return out

	var seen: float = float((host._boulder_cfg.get("distribution", {}) as Dictionary).get("mine_veins", {}).get("seen_m", 60.0))

	for v in host.resource_context.call("metal_veins_near", here.x, here.z, seen):
		var y0: float = _vein_start(v)

		if is_nan(y0):
			continue

		var dir: Vector2 = v["dir"]
		var length: float = float(v["length"])
		var from: Vector3 = Vector3(float(v["x"]), y0, float(v["z"]))
		var to: Vector3 = Vector3(from.x + dir.x * length, y0 - length * float(v["dip"]), from.z + dir.y * length)
		if not _vein_ids.has(int(v["id"])):
			_vein_ids[int(v["id"])] = VEIN_ID_BASE - _vein_ids.size()

		out.append([int(_vein_ids[int(v["id"])]), 0, 0, from, VEIN_STATE, {"to": to, "r": float(v["r"]), "metal": str(v["metal"])}])

	return out


# The guides not yet done, listed once after a load (place adds each new one).
func _build_open() -> void:
	if _open_built:
		return

	_open_built = true

	for id in host._items:
		var it: Dictionary = host._items[id]

		if it.has("struct") and str(it["struct"].get("kind", "")) == KIND and not bool(it["struct"].get("done", false)):
			_open[id] = true


# One dig into guide `id` with the tool in pack slot `slot` (a shovel or a pick, already checked and paced by the caller): the sphere is kept
# inside the box, worn and paid as a dig, and the share left is counted again.
func dig(peer: int, inv, id: int, at: Vector3, slot: int, radius: float) -> void:
	var c: Dictionary = cfg()
	var it: Dictionary = host._items[id]
	var st: Dictionary = it["struct"]
	var kept: Array = MineShaft.clamp_dig(c, it["pos"], float(st["yaw"]), float(st.get("pitch", 0.0)), at - Vector3(0.0, host.DIG_DEPTH_M, 0.0), radius)
	var centre: Vector3 = kept[0]
	var r: float = float(kept[1])
	var standing: String = host._edit_blocker(centre, r, false)

	if standing != "":
		host._say(peer, "%s stands there: digging here would undermine it." % standing)   # a piece built over the guide since it was placed
		return

	var held: Dictionary = host.table.entry(host.table.id_of(inv.numbers[slot]))
	r = spare_ore(peer, centre, r, held)   # a shovel or too soft a pick clears round the ore and leaves it standing

	if r <= 0.0:
		return

	host._wear_slot(peer, inv, slot, "dig")
	var dug: Variant = host.dig_ground.call(centre, r)

	if typeof(dug) == TYPE_BOOL and not bool(dug):
		if host.dig_refusal.is_valid():
			host._say(peer, str(host.dig_refusal.call()))

		count_left(id)
		try_finish(peer, id)
		return

	give_yield(peer, centre, r, held, int(held.get("tier", 1)))
	_slow_for_ore(peer, centre, r, held)
	host._fell_undermined(peer, centre + Vector3(0.0, host.DIG_DEPTH_M, 0.0))   # a tree over the guide falls, as an ordinary dig fells it (server_items._dig)
	host._break_undermined_stumps(centre + Vector3(0.0, host.DIG_DEPTH_M, 0.0))
	host._open_pockets(peer, centre + Vector3(0.0, host.DIG_DEPTH_M, 0.0), r)   # gold, silver and gems along their veins (distribution veins)
	host._goal_event(peer, "dug_under")
	host.settle_loose_near(centre, r + host.DIG_DEPTH_M)
	count_left(id)
	try_finish(peer, id)
	host._dirty = true


# A pick outside every guide, struck at a mine vein's ore (Dave 4 Dec 2026: a shovel leaves "an ore structure that needs a pickaxe"): a pick that
# takes the ore digs it out as a shovel digs dirt, ore up; false (nothing done) when the stroke is not at ore this pick takes, so the swing goes on
# as an ordinary pick swing (a stone off bare rock).
func pick_vein(peer: int, inv, at: Vector3, slot: int, radius: float) -> bool:
	var centre: Vector3 = at - Vector3(0.0, host.DIG_DEPTH_M, 0.0)
	var near: Array = _vein_near(centre)
	var held: Dictionary = host.table.entry(host.table.id_of(inv.numbers[slot]))

	if float(near[0]) >= 0.5 * radius or not _takes(str((near[1] as Dictionary).get("metal", "")), held):
		return false   # only a stroke that cuts well into the ore (give_yield's own test: ore comes up): its hole is in the ore, so it shows the ore's colour (Lane A 4 Dec 2026: a stroke 0.4 m off the vein dug plain rock)

	var standing: String = host._edit_blocker(centre, radius, false)

	if standing != "":
		host._say(peer, "%s stands there: digging here would undermine it." % standing)
		return true

	var dug: Variant = host.dig_ground.call(centre, radius)

	if typeof(dug) == TYPE_BOOL and not bool(dug):
		if host.dig_refusal.is_valid():
			host._say(peer, str(host.dig_refusal.call()))

		return true

	host._wear_slot(peer, inv, slot, "dig")
	give_yield(peer, centre, radius, held, int(held.get("tier", 1)))
	_slow_for_ore(peer, centre, radius, held)
	host._fell_undermined(peer, at)
	host._break_undermined_stumps(at)
	if host.dug_at.is_valid():
		host.dug_at.call(peer, at)   # a ruin's buried thing, as a shovel finds it (server_items._dig)

	host._open_pockets(peer, at, radius)

	if host.ground_height.is_valid() and float(host.ground_height.call(at.x, at.z)) - at.y > 2.5:
		host._goal_event(peer, "dug_under")   # only a dig under a ceiling warns about roof supports, as server_items._dig

	host.settle_loose_near(centre, radius + host.DIG_DEPTH_M)
	recount_near(peer, centre, radius)   # a guide this cut reaches into keeps its number
	host._dirty = true
	return true


# What one dig at `centre` (radius r) gives (boulders.json distribution mine_veins): ore when the dig cuts well into a mine vein with a tool that
# takes it (boulders.json ore tool_classes, pick_only and needs_material: copper and tin a pick, iron a bronze or better pick), stone in rock
# deeper than soil_m, else the ground's own shovel yield. A tool that cannot take the ore never reaches it (spare_ore).
func give_yield(peer: int, centre: Vector3, r: float, held: Dictionary, tier: int) -> void:
	if host._dig_back_fill(peer, centre, 1) > 0:
		return   # ground a shovel raised in the shaft gives back what went into it, not stone or ore (QA #45)

	var vc: Dictionary = (host._boulder_cfg.get("distribution", {}) as Dictionary).get("mine_veins", {})
	var near: Array = _vein_near(centre)
	var metal: String = str((near[1] as Dictionary).get("metal", "")) if float(near[0]) < 0.5 * r and _takes(str((near[1] as Dictionary).get("metal", "")), held) else ""

	if metal == "":
		var top: float = float(host.ground_height.call(centre.x, centre.z)) if host.ground_height.is_valid() else NAN

		if vc.is_empty() or is_nan(top) or top - centre.y < float(vc.get("soil_m", 1.5)):
			host._give_dig_yield(peer, centre, tier, 1)
			return

	var ore: int = host.table.number_of(host._ore_item_of(metal)) if metal != "" else 0
	var row: Array = vc.get("ore_per_dig", [6, 10]) if ore > 0 else vc.get("stone_per_dig", [1, 2])
	var number: int = ore if ore > 0 else host.table.number_of("stone")
	var amount: int = host.roll_amount(peer, host._fate_rng, int(row[0]), int(row[1]))

	if number > 0 and amount > 0:
		host.give(peer, number, amount)   # what does not fit lands at the feet (give's own rule)

	host.practice(peer, "mine_rock" if str(held.get("tool_class", "")) == "pick" else "dig")


# Whether `held` takes `metal`'s ore (boulders.json ore tool_classes, pick_only, needs_material).
func _takes(metal: String, held: Dictionary) -> bool:
	if metal == "":
		return false

	var ore_cfg: Dictionary = host._boulder_cfg.get("ore", {})
	var mats: Array = (ore_cfg.get("needs_material", {}) as Dictionary).get(metal, [])
	var cls: String = str(held.get("tool_class", ""))
	return (ore_cfg.get("tool_classes", ["pick"]) as Array).has(cls) and not ((ore_cfg.get("pick_only", []) as Array).has(metal) and cls != "pick") and (mats.is_empty() or mats.has(str(held.get("material", ""))))


# [metres to the nearest mine vein's surface (0 or less inside; INF none), its row].
const LAND_VEIN_M := 3.0   # a shaft whose middle is this near a vein or deposit counts as on it for clan land (G13)


func _vein_near(centre: Vector3) -> Array:
	if host.resource_context == null:
		return [INF, {}]

	var near: Array = MineShaft.vein_gap(host.resource_context.call("metal_veins_near", centre.x, centre.z, 6.0), centre, _vein_start)

	if not host.resource_context.has_method("pods_near"):
		return near

	for p in host.resource_context.call("pods_near", centre.x, centre.z, 6.0):   # a deposit (ore vein stage 4): every vein rule holds in it
		var gap: float = _pod_gap(p, centre)

		if gap < float(near[0]):
			near = [gap, p]

	return near


# How far `p` is from a deposit's surface (0 or less inside; INF when its middle's ground is not in memory): a flat oval slab, half-axes a and b
# turned yaw, from top under the ground at its middle down thick metres.
func _pod_gap(pod: Dictionary, p: Vector3) -> float:
	var top: float = _vein_start({"id": int(pod["id"]), "x": pod["x"], "z": pod["z"], "top": pod["top"]})

	if is_nan(top):
		return INF

	var rel: Vector2 = Vector2(p.x - float(pod["x"]), p.z - float(pod["z"])).rotated(-float(pod["yaw"]))
	var a: float = float(pod["a"])
	var b: float = float(pod["b"])
	var across: float = (Vector2(rel.x / a, rel.y / b).length() - 1.0) * minf(a, b)   # about the metres to the oval's edge
	var bottom: float = top - float(pod["thick"])
	var up: float = p.y - top if p.y > top else (bottom - p.y if p.y < bottom else -minf(top - p.y, p.y - bottom))

	if across > 0.0 and up > 0.0:
		return Vector2(across, up).length()

	return maxf(across, up)


# True when a mine vein's ore reaches into the sphere at `centre` (ground that falls in leaves a vein standing for a pick: _collapse_floating).
func ore_in(centre: Vector3, r: float) -> bool:
	return float(_vein_near(centre)[0]) < r


# The radius a dig at `centre` may take (Dave 4 Dec 2026: "Dirt and normal rock should break and excavate faster than metals and ores. By a
# small margin say 20% so it's possible to break dirt without breaking the ore leaving an ore structure that needs a pickaxe"): a tool that
# cannot take a vein's ore digs only up to its surface, so the ore is left standing; too close to dig at all, 0 with a word. The server's
# ground holds no ore material, so the vein's shape is this rule; its look is the ground shader's ore colour (vein_rows_near).
func spare_ore(peer: int, centre: Vector3, r: float, held: Dictionary) -> float:
	var near: Array = _vein_near(centre)
	var metal: String = str((near[1] as Dictionary).get("metal", ""))

	if float(near[0]) >= r or metal == "" or _takes(metal, held):
		return r

	if float(near[0]) >= MIN_DIG_R_M:
		return float(near[0])

	if SimTime.msec() - int(_told_ms.get(peer, -WORD_GAP_MS)) >= WORD_GAP_MS:
		_told_ms[peer] = SimTime.msec()
		var ore_name: String = host.table.name_of(host.table.number_of(host._ore_item_of(metal)))
		host._say(peer, ("That is %s: it needs a bronze or better pick." if metal == "iron" else "That is %s: it needs a pick.") % ore_name)

	return 0.0


# A dig that cuts into ore with a tool that takes it is slower than one in dirt or rock by ore_slower (boulders.json mine_veins, 0.2: Dave's
# "say 20%"): the next stroke or swing waits that much longer.
func _slow_for_ore(peer: int, centre: Vector3, r: float, held: Dictionary) -> void:
	var near: Array = _vein_near(centre)

	if float(near[0]) >= r or not _takes(str((near[1] as Dictionary).get("metal", "")), held):
		return

	var more: int = int(float(host.DIG_COOLDOWN_MS) * float((host._boulder_cfg.get("distribution", {}) as Dictionary).get("mine_veins", {}).get("ore_slower", 0.2)))

	if host._last_dig.has(peer):
		host._last_dig[peer] = int(host._last_dig[peer]) + more

	if host._last_mine.has(peer):
		host._last_mine[peer] = int(host._last_mine[peer]) + more


func _vein_start(v: Dictionary) -> float:
	var vid: int = int(v["id"])

	if not _vein_y.has(vid):
		if host.ground_ready.is_valid() and not bool(host.ground_ready.call(float(v["x"]), float(v["z"]))):
			return NAN   # its source's ground is not in memory: never read a tile on the main thread (it is fetched now; this swing gives stone)

		var top: float = float(host.ground_height.call(float(v["x"]), float(v["z"]))) if host.ground_height.is_valid() else NAN

		if is_nan(top):
			return NAN

		_vein_y[vid] = top - float(v.get("top", 1.0))

	return float(_vein_y[vid])


# The points of the box still solid now, through every saved dig and fill near it.
func _solid_now(c: Dictionary, origin: Vector3, yaw: float, pitch: float) -> int:
	if not host.ground_height.is_valid():
		return 0

	var ops: Array = host.edits_near.call(MineShaft.middle(c, origin, yaw, pitch), MineShaft.half_diagonal(c) + 1.0) if host.edits_near.is_valid() else []
	return MineShaft.solid_count(MineShaft.sample_points(c, origin, yaw, pitch), host.ground_height, ops)


func count_left(id: int) -> void:
	var it: Dictionary = host._items[id]
	var st: Dictionary = it["struct"]
	(st["mine"] as Dictionary)["left"] = _solid_now(cfg(), it["pos"], float(st["yaw"]), float(st.get("pitch", 0.0)))


# Done when its timbers are in (no site) and done_left or less of its ground is left: the rest is cut to the shape (its ore and stone paid to
# whoever finished it, one dig's worth per sample point's share) and it is drawn timbered.
func try_finish(peer: int, id: int) -> void:
	var it: Dictionary = host._items.get(id, {})

	if not it.has("struct") or str(it["struct"].get("kind", "")) != KIND or bool(it["struct"].get("done", false)) or typeof(it["struct"].get("mine")) != TYPE_DICTIONARY:
		return   # only a mine shaft (server_items._gather_site calls this for every finished site)

	var st: Dictionary = it["struct"]
	var c: Dictionary = cfg()

	if _share_left(st) > float(c.get("done_left", 0.1)):
		return

	if st.has("site"):
		if not bool(st.get("told_dug", false)):
			st["told_dug"] = true
			host._say(peer, "Dug out. Hit it with a hammer to put in its timbers.")

		return

	var yaw: float = float(st["yaw"])
	var pitch: float = float(st.get("pitch", 0.0))
	var spheres: Array = MineShaft.finish_spheres(c, it["pos"], yaw, pitch)
	var left: int = int((st["mine"] as Dictionary).get("left", 0))

	var unsure: bool = false   # a vein near whose source ground is not in memory yet (cold after a restart) is not known: no finish cut then, the
	# section is done as dug (90% or more), so no ore is cut unseen and no section waits for a fetch nobody retries
	var mid: Vector3 = MineShaft.middle(c, it["pos"], yaw, pitch)

	if host.resource_context != null:
		for v in host.resource_context.call("metal_veins_near", mid.x, mid.z, MineShaft.half_diagonal(c) + 2.0):
			unsure = unsure or is_nan(_vein_start(v))

	var maker_was: int = host.ground_maker
	host.ground_maker = host.town_number(str(it["struct"].get("owner", "")))   # a town's shaft: the finish cut is the town's work (TOWN_RESET_PLAN.md 4.1)

	for s in ([] if unsure else spheres):   # never into a vein's ore: no pick took it, so it is left standing for one (Dave 4 Dec 2026; coordinator: no ore lost without a yield)
		var r: float = minf(float(s[1]), float(_vein_near(s[0])[0]))

		if r >= MIN_DIG_R_M:
			host.dig_ground.call(s[0], r)

	host.ground_maker = maker_was

	if left > 0 and host._peer_pos.has(peer):
		give_yield(peer, mid, 1.0, {"tool_class": "pick", "material": "bronze"}, 1)   # the last of it: one dig's worth, as a pick that takes any ore

	st["done"] = true
	st.erase("told_dug")
	(st["mine"] as Dictionary)["left"] = 0
	_open.erase(id)
	host.settle_loose_near(mid, MineShaft.half_diagonal(c))
	host._say(peer, "The mine shaft is done.")
	if not bool((st["mine"] as Dictionary).get("site", false)):
		host._goal_event(peer, "placed", KIND)   # a hammered site raised it already when its timbers went in (_after_built)

	host._dirty = true
	host.save_soon([id])


# --- A town's miners (ore vein plan stage 2, Dave 21 Dec 2026; server_town _shaft_step). They lay sections as a player's hammer does (the same
# snap, ground, water, building and camp checks) and dig them on a fixed grid, one sphere a call. ---

const CREW_PEER := -5   # server_items.CREW_PEER: the stand-in builder

# Lays one section for town `town_id`: origin `at` (the floor's middle at its back end), turned yaw_deg, tilted pitch_deg (whole degrees), as a
# blueprint site (its timbers by the builders). {"id": world id} or {"why": what refused it}.
func crew_lay(at: Vector3, yaw_deg: int, pitch_deg: int, town_id: String) -> Dictionary:
	var bp: Dictionary = {}

	for n in host._blueprints:
		if str(host._blueprints[n].get("structure", "")) == KIND:
			bp = host._blueprints[n]

	var notice: Callable = host.send_notice
	host._crew_said = ""
	host.send_notice = host._crew_hear
	host._peer_pos[CREW_PEER] = at
	host._peer_key[CREW_PEER] = town_id
	var first: int = host._next_id
	var was: bool = bool(host.free_build)
	host.free_build = false
	var refused: String = place(CREW_PEER, at, yaw_deg, pitch_deg + PITCH_OFFSET, bp, true)
	host.free_build = was
	host._peer_pos.erase(CREW_PEER)
	host._peer_key.erase(CREW_PEER)
	host.send_notice = notice

	if refused != "" or not host._items.has(first):
		return {"why": refused if refused != "" else "refused"}

	host._items[first]["struct"]["town"] = town_id
	host.save_soon([first])
	return {"id": first}


# The dig grid of a section: centres on its middle height, `across` columns and as many rows along as dig_r_m spheres need to cover it.
func crew_grid_size() -> int:
	var c: Dictionary = cfg()
	return _grid_along(c) * 3


func _grid_along(c: Dictionary) -> int:
	return maxi(ceili(MineShaft.len_m(c) / (float(c.get("dig_r_m", 1.2)) * 1.33)), 2)


# One dig of grid point k (along first, then across) of section `id` by a town miner whose pick is `material`. A vein's ore the pick takes comes up
# (ore_per_dig); a pick too soft for it digs only up to the ore and leaves it standing; rock gives stone_per_dig, topsoil nothing. Returns
# {"goods": {item number: count}} (empty when nothing came up), {"wait": true} while the ground or the veins there are not in memory, or
# {"why": what refused it} for a dig the ground keeps (a protected spot).
func crew_dig(id: int, k: int, material: String) -> Dictionary:
	var it: Dictionary = host._items.get(id, {})

	if not it.has("struct") or str(it["struct"].get("kind", "")) != KIND:
		return {"why": "the section is gone"}

	var c: Dictionary = cfg()
	var st: Dictionary = it["struct"]
	var r: float = minf(float(c.get("dig_r_m", 1.2)), MineShaft.h_m(c) * 0.5)
	var along: int = _grid_along(c)
	var i: int = k % along
	var j: int = floori(float(k) / float(along))
	var local: Vector3 = Vector3(MineShaft.len_m(c) * (float(i) + 0.5) / float(along), MineShaft.h_m(c) * 0.5, (float(j) - 1.0) * (MineShaft.w_m(c) * 0.5 - r))
	var centre: Vector3 = MineShaft.to_world(it["pos"], float(st["yaw"]), float(st.get("pitch", 0.0)), local)
	return _crew_dig_at(centre, r, material)


# A town miner's dig of a pit (ore vein stage 4, server_town _pit_step): one sphere of dig_r_m at `centre`, as a shaft's grid dig. Ground already
# open (air over a hollow) gives nothing and is no refusal; kept ground is a refusal, so the walkers' floor never drops below ground still there. `ground` > 0: a town dig pit (clay, dirt, worms; sand on a beach): its soil gives
# the shovel's ground yield, `ground` shovel digs a sphere (server_items crew_ground_yield).
func crew_pit_dig(centre: Vector3, material: String, ground: int = 0, tier: int = 1) -> Dictionary:
	return _crew_dig_at(centre, float(cfg().get("dig_r_m", 1.2)), material, ground, tier)


func _crew_dig_at(centre: Vector3, r: float, material: String, ground: int = 0, tier: int = 1) -> Dictionary:
	if (host.ground_ready.is_valid() and not bool(host.ground_ready.call(centre.x, centre.z))) or not host._resources_ready():
		return {"wait": true}

	var held: Dictionary = {"tool_class": "shovel" if ground > 0 else "pick", "material": material}   # a dig pit is dug with a shovel: an ore vein's ore stays for a pick, as a player's shovel leaves it
	var near: Array = _vein_near(centre)
	var metal: String = str((near[1] as Dictionary).get("metal", ""))

	if float(near[0]) < r and metal != "" and not _takes(metal, held):
		r = float(near[0]) if float(near[0]) >= MIN_DIG_R_M else 0.0   # the ore stays standing for a harder pick

	if r <= 0.0:
		return {"goods": {}, "open": true}   # no blow struck: the tool does not wear

	if host._edit_blocker(centre, r, false) != "":
		return {"why": "%s stands there" % host._edit_blocker(centre, r, false)}

	var dug: Variant = host.dig_ground.call(centre, r)

	if typeof(dug) == TYPE_BOOL and not bool(dug):
		var why: String = str(host.dig_refusal.call()) if host.dig_refusal.is_valid() else "the ground there is kept"

		if why.contains("already open"):
			return {"goods": {}, "open": true}   # a player's dig, a hollow or open air over a pit's slope: nothing to dig, the next grid point (gate review #3018)

		return {"why": why}

	var vc: Dictionary = (host._boulder_cfg.get("distribution", {}) as Dictionary).get("mine_veins", {})
	var goods: Dictionary = {}
	var top: float = float(host.ground_height.call(centre.x, centre.z)) if host.ground_height.is_valid() else NAN

	if host._dig_back_fill(CREW_PEER, centre, maxi(ground, 1), goods) > 0:
		pass   # ground a shovel filled back gives back what went into it, not fresh ore, stone or soil (as give_yield; #3018 review)
	elif float(near[0]) < 0.5 * r and _takes(metal, held):
		var row: Array = vc.get("ore_per_dig", [6, 10])
		goods[host.table.number_of(host._ore_item_of(metal))] = host.roll_amount(CREW_PEER, host._fate_rng, int(row[0]), int(row[1]))   # the player's roll; the crew's luck is neutral
	elif not is_nan(top) and top - centre.y >= float(vc.get("soil_m", 1.5)):
		var row: Array = vc.get("stone_per_dig", [1, 2])
		goods[host.table.number_of("stone")] = host.roll_amount(CREW_PEER, host._fate_rng, int(row[0]), int(row[1]))   # the player's roll; the crew's luck is neutral
	elif ground > 0:
		goods = host.crew_ground_yield(centre, ground, tier)

	var up: Vector3 = centre + Vector3(0.0, host.DIG_DEPTH_M, 0.0)
	host._fell_undermined(CREW_PEER, up)
	host._break_undermined_stumps(up)
	host.settle_loose_near(centre, r + host.DIG_DEPTH_M)
	host._dirty = true
	return {"goods": goods}


# The grid is dug: the section is counted once, and cut to its shape and drawn timbered (try_finish) when its timbers are in. What a round dig
# left in the corners counts as dug (the finish cuts it). True when it is done.
func crew_finish(id: int) -> bool:
	var it: Dictionary = host._items.get(id, {})

	if not it.has("struct") or str(it["struct"].get("kind", "")) != KIND:
		return false

	if bool(it["struct"].get("done", false)):
		return true

	count_left(id)
	(it["struct"]["mine"] as Dictionary)["left"] = 0   # the corners: the finish cuts them square
	var notice: Callable = host.send_notice
	host.send_notice = host._crew_hear
	try_finish(CREW_PEER, id)
	host.send_notice = notice
	return bool(it["struct"].get("done", false))


# The town's finished sections as rows for an NPC's feet: {"pos", "yaw", "pitch"} of each done section of town `town_id`.
func crew_done_rows(town_id: String) -> Array:
	var out: Array = []

	for id in host._items:
		var it: Dictionary = host._items[id]

		if it.has("struct") and str(it["struct"].get("kind", "")) == KIND and str(it["struct"].get("town", "")) == town_id and bool(it["struct"].get("done", false)):
			out.append({"pos": it["pos"], "yaw": float(it["struct"]["yaw"]), "pitch": float(it["struct"].get("pitch", 0.0))})

	return out


# A player's connection left: its last "breaks ore to stone" word time goes (a new connection has a new peer id).
func forget(peer: int) -> void:
	_told_ms.erase(peer)
