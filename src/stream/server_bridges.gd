extends RefCounted

# Bridges on the server (Dave 5 Dec 2026; docs/design/BRIDGES.md; the shared shape in src/shared/bridge_rules.gd). A bridge is a hammer
# blueprint: placed, it is a blueprint site like any other piece, filled with the hammer. Its ramps are worked out here from the server's own ground
# (the saved digs and fills too), never taken from the client, and kept on it (struct "bridge": {"ra", "rb"}): every player is sent the same two
# lengths and draws the same bridge. It costs by the metre of deck and ramp (blueprints.json "per_m"), so a long ramp down a steep bank costs more.

const BridgeRules := preload("res://src/shared/bridge_rules.gd")
const NpcCamp := preload("res://src/shared/npc_camp.gd")
const PlacementRules := preload("res://src/shared/placement_rules.gd")

var host = null   # the items module (server_items.gd)


func is_bridge_kind(kind: String) -> bool:
	return host != null and BridgeRules.is_bridge(host._structures.get(kind, {}))


func is_bridge(it: Dictionary) -> bool:
	return it.has("struct") and (it["struct"] as Dictionary).has("bridge")


# The deck and both ramps, in metres (what it is paid for).
func metres(it: Dictionary) -> float:
	var b: Dictionary = it["struct"].get("bridge", {})
	return BridgeRules.metres(BridgeRules.cfg_of(host._structures.get(str(it["struct"]["kind"]), {})), float(b.get("ra", 0.0)), float(b.get("rb", 0.0)))


# A blueprint row's materials for this piece: a bridge's per-metre amounts times its length, any other piece its plain cost.
func cost_of(row: Dictionary, it: Dictionary) -> Array:
	if row.has("per_m") and is_bridge(it):
		return BridgeRules.bill(row, BridgeRules.cfg_of(host._structures.get(str(it["struct"]["kind"]), {})), it["struct"]["bridge"])

	return row.get("cost", [])


# The water over the ground at (x, z), in metres, measured from `ground` (dug and filled), the same ground the rule reads: water_depth_at gives
# the surface over the generated bed, so a dug bed holds more and a filled one less (none once filled over the surface). Unset in tests: none.
func _water(ground: Callable) -> Callable:
	if not host.water_depth_at.is_valid() or not host.ground_height.is_valid():
		return Callable()

	return func(x: float, z: float) -> float:
		var bed: float = float(host.ground_height.call(x, z))
		var depth: float = float(host.water_depth_at.call(Vector3(x, bed, z)))
		return 0.0 if is_nan(bed) or depth <= 0.0 else maxf(bed + depth - float(ground.call(x, z)), 0.0)


# How fast the water runs at (x, z), m/s, below 0 none (server_items.water_flow_at, WaterFlow.speed_at); unset in tests: not checked.
func _flow() -> Callable:
	if not host.water_flow_at.is_valid():
		return Callable()

	return func(x: float, z: float) -> float: return float(host.water_flow_at.call(Vector3(x, 0.0, z)))


# The ground under a spot as the placing checks read it: the generated surface with the saved digs and fills (server_items._place), read out
# past the far end of a deck `deck` m long and its ramp (up to 31 m more, a 5 m fall at 1 in 6 and 1 m into the ground).
func _surface(at: Vector3, deck: float) -> Callable:
	var edits: Array = (host.edits_near.call(at, host.PLACE_EDITS_REACH_M + 30.0 + deck) if host.edits_near.is_valid() else []) as Array
	return func(x: float, z: float) -> float: return float(host._edited_height(x, z, edits))


# Placing one with the hammer (server_items._place hands it over once the blueprint is known and allowed). at: the near end of the deck the
# ghost showed, yaw_deg the way it runs, lift the wheel's steps. Returns the refusal said to the player, "" when placed.
func place(peer: int, at: Vector3, yaw_deg: int, lift: int, kind: String, blueprint: Dictionary, from_plan: bool = false) -> String:   # from_plan: a saved plan's piece, from PLAN_PIECE_REACH_M
	var def: Dictionary = host._structures.get(kind, {})
	var c: Dictionary = BridgeRules.cfg_of(def)

	if not host._peer_pos.has(peer) or not at.is_finite():
		return _refuse(peer, "The game does not know where you are yet. Try again in a moment.")

	if (host._peer_pos[peer] as Vector3).distance_to(at) > PlacementRules.place_reach_of(not blueprint.is_empty(), from_plan, host.PLACE_REACH_M):   # a blueprint from BLUEPRINT_REACH_M (R-BUILD-BLUEPRINT-REACH)
		return _refuse(peer, "Too far to place that.")

	if not host.ground_height.is_valid():
		return _refuse(peer, "The ground there is not ready yet. Try again in a moment.")

	yaw_deg = BridgeRules.yaw_of_look(float(yaw_deg), c)
	var ground: Callable = _surface(at, BridgeRules.deck_m(c))
	var s: Dictionary = BridgeRules.shape(c, at, float(yaw_deg), lift, ground, _water(ground), _flow())

	if str(s["why"]) != "":
		return _refuse(peer, _sentence(PlacementRules.reason_text(str(s["why"]))))

	var room: Array = BridgeRules.room(c, at, float(yaw_deg), s)
	var far: Vector3 = at + BridgeRules.forward(float(yaw_deg)) * BridgeRules.deck_m(c)

	for p in [at, s["pos"], far]:
		if NpcCamp.within_keep(p):
			return _refuse(peer, _sentence(PlacementRules.reason_text(NpcCamp.keep_reason(p))))

	var ramp_a: Vector3 = at - BridgeRules.forward(float(yaw_deg)) * float(s["ra"])
	var ramp_b: Vector3 = far + BridgeRules.forward(float(yaw_deg)) * float(s["rb"])
	if peer != host.CREW_PEER:   # the ramps stand on the ground: they take the blockers of any piece (R-BUILD-BLUEPRINT-BLOCKERS); the deck spans
		for ramp in [[ramp_a, at], [far, ramp_b]]:
			var from: Vector3 = ramp[0]
			var to: Vector3 = ramp[1]
			var low: float = float(ground.call(from.x, from.z))
			var high: float = float(ground.call(to.x, to.z))
			var box: Array = [Vector2(from.x + to.x, from.z + to.z) * 0.5, Vector2(float(def.get("footprint_x", 2.0)), Vector2(to.x - from.x, to.z - from.z).length()) * 0.5,
					deg_to_rad(float(yaw_deg)), minf(low, high) - PlacementRules.BLOCK_UNDER_M, maxf(low, high) + PlacementRules.BLOCK_OVER_M]
			var blocked: String = host._footprint_refusal(kind, from.lerp(to, 0.5), yaw_deg, true, box)

			if blocked != "":
				return _refuse(peer, blocked)

	var steps: int = maxi(2, ceili(ramp_a.distance_to(ramp_b) / 5.0))
	var along: Array = [s["pos"]]   # the middle first (R-BUILD-CLAN-OWN asked here before), then every 5 m from ramp end to ramp end

	for i in steps + 1:
		along.append(ramp_a.lerp(ramp_b, float(i) / float(steps)))

	for p in along:   # no part of a bridge, ramps too, reaches onto another clan's land (G13 clan land)
		var near: String = host._others_near(peer, kind, p)   # R-BUILD-CLAN-OWN

		if near != "":
			return _refuse(peer, near)

	var blocker: String = _in_the_way(room)

	if blocker != "":
		return _refuse(peer, "%s is in the way of the bridge." % blocker)

	var entry: Dictionary = {"number": host.table.number_of(str(def.get("item", kind))), "count": 1, "pos": s["pos"], "left": 1.0e9,
		"struct": {"kind": kind, "yaw": float(yaw_deg), "owner": str(host._peer_key.get(peer, "")), "born": host._now_game_s(),
			"bridge": {"ra": float(s["ra"]), "rb": float(s["rb"]), "sup": s["sup"]}}}

	if not blueprint.is_empty() and not host.free_build:
		entry["struct"]["site"] = {"bp": int(blueprint["number"]), "have": {}}

	var id: int = host._next_id
	host._items[id] = entry
	host._next_id += 1
	host._grid_add(id, entry)

	if entry["struct"].has("site"):
		host._say(peer, "Bridge blueprint down, %d m end to end. Hit it with a hammer to add the materials." % int(round(metres(entry))))
	else:
		host._after_built(peer, entry, def)

	host._dirty = true
	host.save_soon([id])
	return ""


# The fewest wheel steps that lift a crew's bridge over the flood height and the banks (BridgeRules.shape's bridge_low, bridge_bank), as a player turns the wheel up
# until the ghost turns green (Lane A 40-day 870be9a0: the town crew placed at lift 0, so both Mountain Rd bridges were given up). 0 when no
# step clears it or another rule refuses first: the placing says why.
func crew_lift(at: Vector3, yaw_deg: int, kind: String) -> int:
	var c: Dictionary = BridgeRules.cfg_of(host._structures.get(kind, {}))

	if not host.ground_height.is_valid():
		return 0

	var ground: Callable = _surface(at, BridgeRules.deck_m(c))
	var water: Callable = _water(ground)
	var flow: Callable = _flow()
	var yaw: float = float(BridgeRules.yaw_of_look(float(yaw_deg), c))

	for lift in BridgeRules.lift_max(c) + 1:
		if not str(BridgeRules.shape(c, at, yaw, lift, ground, water, flow).get("why", "")) in ["bridge_low", "bridge_bank"]:
			return lift

	return 0


# The name of a structure or fire whose room meets the bridge's, "" for none (the ghost's own check, held_item._bridge_ghost). Trees and loose
# things are not checked.
# shortcut: a bridge is checked against standing pieces and fires only, not trunks; revisit if bridges are built through trees in play.
func _in_the_way(room: Array) -> String:
	var centre: Vector3 = Vector3((room[0] as Vector2).x, float(room[4]), (room[0] as Vector2).y)

	for id in host._ids_near(centre, (room[1] as Vector2).length() + 8.0):
		var it: Dictionary = host._items.get(id, {})
		var def: Dictionary = {}
		var yaw: float = 0.0

		if it.has("fire") and (it["fire"] as Dictionary).has("marks"):
			continue   # a bandit camp's boot prints stand in nobody's way (server_items._place_structure)
		elif it.has("fire"):
			def = {"footprint_x": 1.2, "footprint_z": 1.2, "height_m": 0.6}
		elif it.has("struct"):
			def = host._structures.get(str(it["struct"].get("kind", "")), {})
			yaw = float(it["struct"].get("yaw", 0.0))

			if def.is_empty() or def.has("attach_to") or str(it["struct"].get("kind", "")) in ["carcass", "path_patch"]:   # path_patch: trodden ground a ramp lands on (Lane A 870be9a0: "The path is in the way of the bridge", the town road's own path)
				continue
		else:
			continue

		if PlacementRules._boxes_meet(room, PlacementRules._box(def, it["pos"], yaw)):   # another bridge by its deck alone, as the ghost sees it
			return "The campfire" if it.has("fire") else "The " + host.table.sentence_name(int(it["number"]))

	return ""


func _refuse(peer: int, words: String) -> String:
	host._say(peer, words)
	return words


static func _sentence(why: String) -> String:
	return why.left(1).to_upper() + why.substr(1) + "."


# The row extras a bridge sends (server_items._struct_extra): its two ramp lengths and its supports' heights.
func extra_of(it: Dictionary, extra: Dictionary) -> void:
	extra["ra"] = float(it["struct"]["bridge"]["ra"])
	extra["rb"] = float(it["struct"]["bridge"]["rb"])
	extra["sup"] = (it["struct"]["bridge"].get("sup", []) as Array).duplicate()


# What a restart keeps of a bridge (server_items._save_copy writes it as row 24).
func saved_state(st: Dictionary) -> String:
	return JSON.stringify(st.get("bridge", {}))


# Puts a saved bridge's ramps back (server_items load, row 24).
func restore_state(st: Dictionary, text: String) -> void:
	var kept: Variant = JSON.parse_string(text)

	if typeof(kept) == TYPE_DICTIONARY:
		st["bridge"] = {"ra": float(kept.get("ra", 0.0)), "rb": float(kept.get("rb", 0.0)), "sup": (kept["sup"] as Array).map(func(h): return float(h)) if kept.get("sup") is Array else []}
