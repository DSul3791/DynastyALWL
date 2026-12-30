extends RefCounted

# The Handcart, the Small log sled, the Small wagon and loaded crates as cargo (master s3.11 [D11] and s3.13 [D13]; STORAGE_WAREHOUSING_DESIGN.md s4 to s6; Mission 001 phase 10, M001-T17;
# TREE_WOOD_TOOLS_DESIGN.md W-14 to W-16: the sled and the wagon are more structures.json "vehicle" rows on this one controller, with a different pace, payload and cargo).
# The first persistent movable world entity. A cart is a placed structure with slots (its own cargo store, a chests.json entry by uid, like any chest)
# and a structures.json "vehicle" row. One player at a time holds its handle (the puller; s3.11 RECOMMEND: the player is the puller of the shared vehicle
# controller). Each position report of the puller moves the cart toward the point hitch_m from them on the line back to the cart, so it swings in behind
# like a towed trailer (wide turns) and is pushed when walked into; never faster than its pace (speed_mps, slowed by load, grade and rough ground, times
# pace_slack for network jitter), never into water deeper than water_max_m, through a wall or a heavy station (structure_blocks) or a tree trunk.
# No slope is too steep (Dave 12 Dec 2026, R-HAUL-NO-BREAKAWAY): uphill the load slows the cart, down to a stop where it is too heavy for the
# puller (climb_factor: the puller's strength, fitness and Athleticism). The handle never slips: when the cart cannot follow it waits, and the
# client holds its puller within the handle's reach (terrain_client _cart_tether). Only E (OP_RELEASE), disconnecting, dying or a jump of more
# than TELEPORT_M (unstuck, a respawn: never a walk) let go; the cart parks where it is. Nothing runs for a cart nobody pulls: the only per-report cost is one dictionary look-up.
# A loaded crate (structures.json "cargo": the Crate and the Warehouse crate) stays the same world record with its uid, owner, lock and contents. On a
# cart it carries struct "on" (the cart's uid) and "spot" (its place on the bed, vehicle crate_spots) and rides with the cart; it ages at the cart's
# place_mult and belongs to no storage view while it rides (the cart neither), and set down it joins the view that covers its new spot (views are
# location-derived, _view_boxes). Lifting, setting down and pulling a cart that carries a locked crate obey the lock (_may_access, s3.13 locked-crate rule).
# The cart's payload (its max_kg) counts its cargo store and every crate on it with the crate's own wood (its blueprint's materials) and contents.

const CarryRules := preload("res://src/shared/carry_rules.gd")
const Interact := preload("res://src/shared/interact_rules.gd")
const CAVE_PROBE_UP_M := 0.5   # a cart in a cave: its floor is looked for in the cave's air this far over its wheels (as terrain_generator and server_items CAVE_PROBE_UP_M)
const CAVE_WALL_M := 0.8   # ground ahead this far over a cart in a cave with no cave floor there is the cave's wall (lower: the end of a mouth's cut)
const CAVE_DROP_M := 1.0   # a cart in a cave goes no further where the floor falls more than this in one step (a spring pool's basin)
const OP_GRAB := 0      # ACT_CART b: take the handle of cart a
const OP_RELEASE := 1   # let go of the handle (a ignored)
const OP_LOAD := 2      # a = a crate's world id: lift it onto the nearest free cart within that cart's load_reach_m of it
const OP_UNLOAD := 3    # a = the world id of a crate on a cart: set it down beside the cart
const TELEPORT_M := 30.0   # a puller this far from the cart moved by a jump (unstuck, a respawn), not a walk: the handle is let go
# The puller's pull power (climb_factor): 0.5 for the weakest, 1.5 for the strongest; strength, fitness and Athleticism weigh in these shares
# (each 0 to 100). A hitched horse or donkey pulls at BEAST_POWER. Picks of the thread, open to Dave's change.
const POWER_SHARES := {"strength": 0.4, "fitness": 0.3, "athletics": 0.3}
const BEAST_POWER := 1.5

var host = null                  # the items module (server_items.gd)
var pulls: Dictionary = {}       # cart world id -> {"peer", "t": unix seconds of the last look, "cap": m/s, "sent": tenths of m/s last sent, "share": load share, "why": why it could not follow, "riders": [crate world ids]}
var puller_of: Dictionary = {}   # peer -> cart world id
var follow_usec: int = 0         # time spent following (the test reads it for the per-report cost)
var follows: int = 0


func vehicle_of(it: Dictionary) -> Dictionary:
	if not it.has("struct") or it["struct"].has("site"):
		return {}

	return host._structures.get(str(it["struct"]["kind"]), {}).get("vehicle", {})


func is_cargo(it: Dictionary) -> bool:
	return it.has("struct") and not it["struct"].has("site") and bool(host._structures.get(str(it["struct"]["kind"]), {}).get("cargo", false))


# The world id of the cart with this uid, 0 none.
func cart_of_uid(uid: int) -> int:
	for id in host._items:
		var it: Dictionary = host._items[id]

		if it.has("struct") and int(it["struct"].get("uid", 0)) == uid and not vehicle_of(it).is_empty():
			return id

	return 0


# The crates riding on a cart: their world ids by spot.
func riders_of(cart_id: int) -> Array:
	var uid: int = int(host._items.get(cart_id, {}).get("struct", {}).get("uid", 0))
	var out: Array = []

	if uid <= 0:
		return out

	for id in host._items:
		if host._items[id].has("struct") and int(host._items[id]["struct"].get("on", 0)) == uid:
			out.append(id)

	return out


# Kilograms a crate (or any placed container) weighs with its contents: its own wood (the materials of its blueprint; a made thing never weighs more
# than what went into it) plus what it holds.
func box_kg(id: int) -> float:
	var it: Dictionary = host._items.get(id, {})
	var kg: float = 0.0
	var def: Dictionary = host._structures.get(str(it.get("struct", {}).get("kind", "")), {})

	if host._blueprint_of_kit.has(str(def.get("kit", ""))):
		for need in host._blueprints[int(host._blueprint_of_kit[str(def["kit"])])].get("cost", []):
			kg += CarryRules.weight_of(str(need[0]), host._carry_cfg) * float(need[1])

	var box = host._chests.get(int(it.get("struct", {}).get("uid", 0)))
	return kg + (CarryRules.carried_kg(box, host.table, host._carry_cfg) if box != null else 0.0)


# The payload on a cart: its cargo store and every crate riding on it (`riders`: those crates when known, so a pulled cart does not look them up).
func load_kg(cart_id: int, riders: Variant = null) -> float:
	var it: Dictionary = host._items.get(cart_id, {})
	var box = host._chests.get(int(it.get("struct", {}).get("uid", 0)))
	var kg: float = CarryRules.carried_kg(box, host.table, host._carry_cfg) if box != null else 0.0

	for rider in (riders if riders != null else riders_of(cart_id)):
		if host._items.has(rider):
			kg += box_kg(rider)

	return kg


func payload_kg(cart: Dictionary) -> float:
	return float(host._structures.get(str(cart["struct"]["kind"]), {}).get("max_kg", 0.0))


# Kilograms more a container may take before the cart it is or rides on is full; INF for one not on a cart (storage has no weight limit of its own).
func room_kg(id: int) -> float:
	var cart_id: int = cart_for(id)

	if cart_id == 0:
		var boat: Dictionary = host._items.get(id, {})

		if host._rafts != null and host._rafts.is_raft(boat):   # a boat with its own store: its raft block's store_kg (the Outrigged Canoe, 600 kg), none: no limit
			var cap: float = float(host._rafts.cfg_of(host._structures.get(str(boat["struct"]["kind"]), {})).get("store_kg", 0.0))

			if cap > 0.0:
				return maxf(cap - load_kg(id, []), 0.0)

		return INF

	return maxf(payload_kg(host._items[cart_id]) - load_kg(cart_id), 0.0)


# The cart a container is or rides on, 0 for one not on a cart.
func cart_for(id: int) -> int:
	var it: Dictionary = host._items.get(id, {})

	if not it.has("struct"):
		return 0

	return id if not vehicle_of(it).is_empty() else (cart_of_uid(int(it["struct"]["on"])) if it["struct"].has("on") else 0)


# What a vehicle is called in what the player is told (its structures.json vehicle "noun": handcart, sled, wagon).
func noun_of(v: Dictionary) -> String:
	return str(v.get("noun", "cart"))


func noun_for(id: int) -> String:
	var boat: Dictionary = host._items.get(id, {})

	if host._rafts != null and host._rafts.is_raft(boat):
		return str(host._rafts.cfg_of(host._structures.get(str(boat["struct"]["kind"]), {})).get("noun", "boat"))   # a boat's own store when full

	return noun_of(vehicle_of(host._items.get(cart_for(id), {})))


# The place_mult kind a container ages at (spoilage.json): the cart's for a crate riding on one (s3.13: contents keep ageing in transit), else its own.
func place_kind(it: Dictionary, kind_of_uid: Dictionary) -> String:
	return str(kind_of_uid.get(int(it["struct"]["on"]), it["struct"]["kind"])) if it["struct"].has("on") else str(it["struct"]["kind"])


func action(peer: int, op: int, a: int) -> void:
	if op == OP_GRAB:
		_grab(peer, a)
	elif op == OP_RELEASE:
		release(peer, "")
	elif op == OP_LOAD:
		_load(peer, a)
	elif op == OP_UNLOAD:
		_unload(peer, a)


func _grab(peer: int, id: int) -> void:
	var cart: Dictionary = host._items.get(id, {})
	var v: Dictionary = vehicle_of(cart)

	if v.is_empty() or not host._peer_pos.has(peer) or (host._peer_pos[peer] as Vector3).distance_to(cart["pos"]) > Interact.server_reach_m():
		return

	if pulls.has(id):
		host._say(peer, "Someone else has the handle." if int(pulls[id]["peer"]) != peer else "You already have the handle.")
		return

	if cart["struct"].has("town"):
		host._say(peer, "It is the town's wagon: its driver takes it out.")   # server_town.gd wagon hauler (the town's horse is hitched to it)
		return

	if host.shoulder_of(peer) != "":
		host._say(peer, "Put your log down first (Q).")
		return

	var riders: Array = riders_of(id)

	for rider in riders:
		if not host._may_access(peer, host._items[rider]):
			host._say(peer, "A locked crate rides on it: only its owner or a player with access may move it.")
			return

	release(peer, "")   # one cart at a time (first, so the animal on the last one is free)
	var beast: int = 0

	if v.has("animal"):
		beast = _beast_for(peer, cart, v)

		if beast == 0 and bool(v.get("animal_needed", false)):
			host._say(peer, "It needs a horse or donkey you tamed, within %d m of it, to pull it." % int(v.get("animal_m", 30.0)))
			return

	pulls[id] = {"peer": peer, "t": host._unix(), "cap": 0.0, "sent": -1, "share": 0.0, "why": "", "riders": riders}

	if beast != 0:
		pulls[id]["beast"] = beast
		host.taming.animals.animals[beast]["hitched"] = id
		_lead(id, cart, v)
	puller_of[peer] = id
	var here: Vector3 = host._peer_pos[peer]
	pulls[id]["power"] = BEAST_POWER if beast != 0 else pull_power(peer)
	_note_pace(id, cart, v, _rise(cart["pos"], Vector2(here.x - cart["pos"].x, here.z - cart["pos"].z).normalized()))


# The puller's pull power, 0.5 to 1.5: their strength, fitness and Athleticism (an average new character about 0.85).
func pull_power(peer: int) -> float:
	var attrs: Dictionary = host.attributes_of(peer)
	var athletics: float = float(host.working_level(peer, "athletics"))
	var score: float = float(POWER_SHARES["strength"]) * float(attrs.get("strength", 50.0)) + float(POWER_SHARES["fitness"]) * float(attrs.get("fitness", 50.0)) + float(POWER_SHARES["athletics"]) * athletics
	return 0.5 + clampf(score / 100.0, 0.0, 1.0)


# The share of the cart's pace left on a rise (rise over run toward the puller; downhill and flat 1): falls in a straight line to 0 at the
# grade the puller can still haul this load up: the vehicle's climb_grade x their power, more with a lighter load (share of payload).
static func climb_factor(rise: float, v: Dictionary, power: float, share: float) -> float:
	var stop_grade: float = float(v.get("climb_grade", 0.9)) * power / (0.4 + 0.6 * clampf(share, 0.0, 1.0))
	return 1.0 - clampf(rise / maxf(stop_grade, 0.01), 0.0, 1.0)


# Lets go of the handle: the cart parks where it stands. `why` is said to the puller ("" says nothing).
func release(peer: int, why: String) -> void:
	var id: int = int(puller_of.get(peer, 0))

	if id == 0:
		return

	puller_of.erase(peer)
	var beast: int = int(pulls.get(id, {}).get("beast", 0))
	pulls.erase(id)
	_unhitch(beast)

	if why != "":
		host._say(peer, why)

	if host.send_cart_pull.is_valid():
		host.send_cart_pull.call(peer, 0, 0)

	host._dirty = true


func peer_left(peer: int) -> void:
	release(peer, "")   # disconnecting parks the cart where it is


# The puller reported where they are: the cart follows (server_items.report_position).
func follow(peer: int) -> void:
	var id: int = int(puller_of.get(peer, 0))

	if id == 0:
		return

	var t0: int = Time.get_ticks_usec()
	_follow(peer, id)
	follow_usec += Time.get_ticks_usec() - t0
	follows += 1


func _follow(peer: int, id: int) -> void:
	var cart: Dictionary = host._items.get(id, {})
	var v: Dictionary = vehicle_of(cart)
	var rec: Dictionary = pulls.get(id, {})

	if v.is_empty() or rec.is_empty() or not host._peer_pos.has(peer):
		release(peer, "")
		return

	var here: Vector3 = host._peer_pos[peer]
	var from: Vector3 = cart["pos"]
	var now: float = host._unix()
	var pace: float = float(rec["cap"]) * float(v.get("pace_slack", 1.3))
	# The cart may travel pace x elapsed time, not a fixed bit per report: a client sending reports faster gets no further (at most half a second saved up).
	rec["budget"] = minf(float(rec.get("budget", 0.0)) + pace * clampf(now - float(rec["t"]), 0.0, 1.0), pace * 0.5)
	rec["t"] = now
	var hitch: float = float(v.get("animal_hitch_m", 5.0)) if rec.has("beast") else float(v.get("hitch_m", 1.7))   # the player leads the animal in front
	var away: Vector2 = Vector2(from.x - here.x, from.z - here.z)

	if rec.has("beast") and away.length() < hitch:
		return   # an animal pulls, it never pushes back: the player walks on ahead to the reins

	if away.length() > TELEPORT_M:
		release(peer, "")   # unstuck or a respawn moved the puller: never a walk (the client holds a walker within the handle's reach)
		return

	for rider in rec["riders"]:   # a crate locked after the grab stops a player who may not open it (s3.13: only the owner or a player with access moves it)
		if host._items.has(rider) and not host._may_access(peer, host._items[rider]):
			release(peer, "A locked crate rides on it: only its owner or a player with access may move it.")
			return

	var goal: Vector2 = Vector2(here.x, here.z) + (away.normalized() if away.length() > 0.01 else Vector2(0.0, -1.0)) * hitch
	var step: Vector2 = goal - Vector2(from.x, from.z)

	var wanted: float = step.length()

	if step.length() > float(rec["budget"]):
		step = step.normalized() * float(rec["budget"])   # the cart goes no faster than its pace: it waits, the handle holds

	if step.length() < 0.02:
		if wanted >= 0.02:   # held back by its pace (stopped on a rise too steep for the load): the pace is read again for the way the puller now stands
			_note_pace(id, cart, v, _rise(from, Vector2(here.x - from.x, here.z - from.z).normalized()))

		return

	var to: Vector3 = Vector3(from.x + step.x, from.y, from.z + step.y)
	var heading: Vector2 = Vector2(here.x - to.x, here.z - to.z).normalized()
	var why: String = _blocked(from, to, heading, v)

	if why != "":
		if why != str(rec["why"]):
			host._say(peer, why)   # once: the cart waits, the handle holds

		rec["why"] = why
		return

	rec["why"] = ""
	rec["budget"] = float(rec["budget"]) - step.length()
	to.y = _rest_y(to, from.y)
	_move(id, cart, to, rad_to_deg(atan2(heading.x, heading.y)), rec["riders"])

	if rec.has("beast"):
		_lead(id, cart, v)

	if not rec["riders"].is_empty() and not rec.has("hauled"):
		rec["hauled"] = true   # ADD-15: once a grab (the record is new each time); a crate rides on the cart the puller moves
		host._goal_event(peer, "handcart_hauled")

	_note_pace(id, cart, v, _rise(to, heading))

	if float(rec["share"]) > 0.0 and not rec.has("load_hauled"):
		rec["load_hauled"] = true   # logging goals (docs/TODO.md L2): once a grab, any load (its own store or a crate) moved; what = the vehicle kind, so the logging goal names the Log sleigh
		host._goal_event(peer, "load_hauled", str(cart["struct"].get("kind", "")))


# Hitching (QA #127 idea, Dave 10 Dec 2026: "for right now we just wanna be able to hitch one horse to one waggon or to a Sleigh or a donkey",
# his own tame animal walking in front): a vehicle with "animal" takes the handle with one hitched when there is one (the Horse log sleigh,
# animal_needed, only then), and it pulls at the vehicle's pace with animal_hitch_m between player and vehicle. Yokes of two and log dragging
# are for later. The nearest horse
# or donkey (vehicle.animal) that `peer` tamed, within animal_m of the cart and not pulling another, or 0.
func _beast_for(peer: int, cart: Dictionary, v: Dictionary) -> int:
	if host.taming == null or host.taming.animals == null:
		return 0

	var best: int = 0
	var best_d: float = float(v.get("animal_m", 30.0))
	var me: String = host.key_of(peer)

	for aid in host.taming.animals.animals:
		var a: Dictionary = host.taming.animals.animals[aid]

		if not (v["animal"] as Array).has(str(a.get("sp", ""))) or not host.taming.is_owner(a, me) or not a.has("tame_bowl") or a.has("hitched") or a.has("rider"):
			continue   # a ridden one is not taken from under its rider (G1 riding)

		var d: float = Vector2(a["pos"].x - cart["pos"].x, a["pos"].z - cart["pos"].z).length()

		if d <= best_d:
			best = int(aid)
			best_d = d

	return best


# The command list's Hitch (Dave 10 Dec 2026, R-ANIMAL-TAME-BAIT): tame animal `aid` is put to the cart `peer` holds, when that cart takes
# its kind and has no animal yet. Returns what the player is told.
func hitch_to_held(peer: int, aid: int) -> String:
	var id: int = int(puller_of.get(peer, 0))
	var cart: Dictionary = host._items.get(id, {})
	var v: Dictionary = vehicle_of(cart)
	var a: Dictionary = host.taming.animals.animals.get(aid, {}) if host.taming != null and host.taming.animals != null else {}

	if id == 0 or v.is_empty():
		return "Take the handle of a sleigh or wagon first."

	if a.is_empty() or not (v.get("animal", []) as Array).has(str(a["sp"])):
		return "It cannot pull that."

	if pulls[id].has("beast") or a.has("hitched"):
		return "That one is already hitched."

	if Vector2(a["pos"].x - cart["pos"].x, a["pos"].z - cart["pos"].z).length() > float(v.get("animal_m", 30.0)):
		return "Bring it within %d m of it." % int(v.get("animal_m", 30.0))

	pulls[id]["beast"] = aid
	pulls[id]["power"] = BEAST_POWER   # the animal pulls now (R-HAUL-NO-BREAKAWAY climb_factor)
	a["hitched"] = id
	a.erase("order_peer")
	_lead(id, cart, v)
	return "Hitched."


# The animal pulling cart `id` stands animal_ahead_m in front of it, facing the way it goes (ServerAnimals leaves a hitched one to this).
func _lead(id: int, cart: Dictionary, v: Dictionary) -> void:
	var beast: int = int(pulls.get(id, {}).get("beast", 0))

	if beast == 0 or not host.taming.animals.animals.has(beast):
		return

	var yaw: float = deg_to_rad(float(cart["struct"].get("yaw", 0.0)))
	var fwd: Vector2 = Vector2(sin(yaw), cos(yaw))
	var at: Vector3 = cart["pos"] + Vector3(fwd.x, 0.0, fwd.y) * float(v.get("animal_ahead_m", 3.4))
	host.taming.animals.animals[beast]["hitch_at"] = Vector3(at.x, cart["pos"].y, at.z)


# Let go: the animal is its own again and walks back to its Food bowl's circle.
func _unhitch(beast: int) -> void:
	if beast != 0 and host.taming != null and host.taming.animals != null and host.taming.animals.animals.has(beast):
		host.taming.animals.animals[beast].erase("hitched")
		host.taming.animals.animals[beast].erase("hitch_at")


# Why the cart cannot go from `from` to `to` heading `heading` ("" when it can): no ground, deep water, a wall or a tree in the way. Never the slope.
func _blocked(from: Vector3, to: Vector3, _heading: Vector2, v: Dictionary) -> String:
	if not host.ground_height.is_valid() or is_nan(float(host.ground_height.call(to.x, to.z))):
		return "The %s cannot go there." % noun_of(v)

	if host.water_depth_at.is_valid() and float(host.water_depth_at.call(Vector3(to.x, float(host.ground_height.call(to.x, to.z)), to.z))) > float(v.get("water_max_m", 0.5)):
		return "The water is too deep for the %s." % noun_of(v)

	var fit: float = float(v.get("fit_m", 0.6))

	if _in_cave_air(from, from.y) and float(host.ground_height.call(to.x, to.z)) > from.y + 0.05:
		var cave_to: float = _cave_floor(to.x, from.y, to.z)

		# A cave wall: the cart stays in the cave's air. Where the ground ahead is less than CAVE_WALL_M over the wheels it is the end of a mouth's
		# cut rising to the surface (cave_floor_at reads no cave floor within CAVE_UNDER_M of the ground): the cart goes on out.
		if is_nan(cave_to) and float(host.ground_height.call(to.x, to.z)) - from.y > CAVE_WALL_M:
			return "The %s will not fit through there." % noun_of(v)

		if not is_nan(cave_to) and from.y - cave_to > CAVE_DROP_M:
			return "The %s cannot go there." % noun_of(v)   # the edge of a spring pool's 20 m basin (the water checks read the surface water only)

	if host.structure_blocks(to.x, to.z, fit) or host.structure_blocks_step(from.x, from.z, to.x, to.z, fit):   # the step too: a thin wall is never jumped
		return "The %s will not fit through there." % noun_of(v)

	if host.trunks_near.is_valid():
		for trunk in host.trunks_near.call(to, fit + 2.0):
			if Vector2(to.x - trunk[0].x, to.z - trunk[0].z).length() < fit + float(trunk[1]):
				return "The %s will not fit through there." % noun_of(v)

	return ""


# The height the cart rests at: the ground with its digs and fills (floor_below, as a dropped item comes to rest), from a metre over the
# generated surface or where the cart stood; the generated surface when that is not known.
# shortcut: floor_below steps down 5 cm at a time through the edits near it, one call per moving report; measured only with stand-ins (see
# T17_RESULTS.md); revisit with a cached column height if the slow-action line shows pulled carts.
func _rest_y(at: Vector3, was_y: float) -> float:
	var surface: float = float(host.ground_height.call(at.x, at.z))

	if host.floor_below.is_valid():
		var start: float = (was_y if _in_cave_air(at, was_y) else maxf(surface, was_y)) + 1.0   # in a cave from where it stood: the hill over it is not its ground
		var rest: float = float(host.floor_below.call(Vector3(at.x, start, at.z)))

		if not is_nan(rest):
			return rest

	return surface


# Whether a spot at height y (the cart's wheels) is under the generated surface in a cave's air (a passage, chamber or a mouth's cut).
func _in_cave_air(at: Vector3, y: float) -> bool:
	return host.cave_floor.is_valid() and y < float(host.ground_height.call(at.x, at.z)) - 0.05 and not is_nan(_cave_floor(at.x, y, at.z))


func _cave_floor(x: float, y: float, z: float) -> float:
	return float(host.cave_floor.call(Vector3(x, y + CAVE_PROBE_UP_M, z)))


# The ground's grade (rise over run, either way) along the heading.
func _grade(at: Vector3, heading: Vector2) -> float:
	return absf(_rise(at, heading))


# The ground's rise over run along the heading, across one metre of the cart's length (up positive, 0 where the ground is unknown). In a cave,
# the cave floor (the generated surface is the hill over it).
func _rise(at: Vector3, heading: Vector2) -> float:
	if not host.ground_height.is_valid():
		return 0.0

	var front: float = float(host.ground_height.call(at.x + heading.x * 0.5, at.z + heading.y * 0.5))
	var back: float = float(host.ground_height.call(at.x - heading.x * 0.5, at.z - heading.y * 0.5))

	if _in_cave_air(at, at.y):
		var cave_front: float = _cave_floor(at.x + heading.x * 0.5, at.y, at.z + heading.y * 0.5)
		var cave_back: float = _cave_floor(at.x - heading.x * 0.5, at.y, at.z - heading.y * 0.5)
		front = front if is_nan(cave_front) else cave_front
		back = back if is_nan(cave_back) else cave_back

	return 0.0 if is_nan(front) or is_nan(back) else front - back


# Moves the cart and the crates on it; the players who see them hear of it at once (items_moved), the rest at the next world sync.
func _move(id: int, cart: Dictionary, to: Vector3, yaw_deg: float, riders: Array) -> void:
	cart["pos"] = to
	cart["struct"]["yaw"] = fposmod(yaw_deg, 360.0)
	var ids: PackedInt32Array = PackedInt32Array([id])
	var at: PackedVector3Array = PackedVector3Array([to])
	var yaws: PackedFloat32Array = PackedFloat32Array([cart["struct"]["yaw"]])

	for rider in riders:
		if not host._items.has(rider):
			continue

		var crate: Dictionary = host._items[rider]
		crate["pos"] = spot_pos(cart, int(crate["struct"].get("spot", 0)))
		crate["struct"]["yaw"] = cart["struct"]["yaw"]
		ids.append(rider)
		at.append(crate["pos"])
		yaws.append(crate["struct"]["yaw"])

	host._dirty = true

	if not host.send_items_moved.is_valid():
		return

	for peer in host._known:
		if (host._known[peer] as Dictionary).has(id):
			host.send_items_moved.call(peer, ids, at, yaws)


# Where a crate at spot `spot` rides on the cart (vehicle crate_spots: right, up, forward in the cart's frame).
func spot_pos(cart: Dictionary, spot: int) -> Vector3:
	var spots: Array = vehicle_of(cart).get("crate_spots", [[0.0, 0.55, 0.0]])

	if spots.is_empty():   # a sled has no bed: nothing rides, so nothing asks, but never index an empty list
		return cart["pos"]

	var local: Array = spots[clampi(spot, 0, spots.size() - 1)]
	return cart["pos"] + Basis(Vector3.UP, deg_to_rad(float(cart["struct"]["yaw"]))) * Vector3(float(local[0]), float(local[1]), float(local[2]))


# The cart's pace now (m/s): speed_mps slowed by its load (load_slow at full payload), a rise (climb_factor, to 0) and rough ground (vehicle
# rough: the wheels drag on rock, sand, mud and snow; a sled's runners drag on rock and gravel and glide on snow and, in the rain, wet grass: vehicle wet). Sent to the puller, whose client walks no faster, when it changes by a tenth.
func _note_pace(id: int, cart: Dictionary, v: Dictionary, rise: float) -> void:
	var rec: Dictionary = pulls[id]
	var payload: float = maxf(payload_kg(cart), 1.0)
	rec["share"] = clampf(load_kg(id, rec["riders"]) / payload, 0.0, 1.0)
	var rough: float = 1.0

	if host.ground_material.is_valid():
		var ground: String = str(host.ground_material.call(cart["pos"].x, cart["pos"].z))
		var wet: Dictionary = v.get("wet", {})
		rough = float(v.get("rough", {}).get(ground, 1.0))

		# shortcut (W-16): "wet grass" is any rain at all over a soft grass soil (no per-cell wetness, and under a roof it still reads as rain); revisit with a wetness query.
		if not wet.is_empty() and host._rain_here(cart["pos"]) >= float(wet.get("rain", 0.2)):   # the rain where the cart is
			rough = float(wet.get("rough", {}).get(ground, rough))

	# A laid path or road (a path_patch within path_speed.json range_m near the puller: the server shares its one-second path look-up with the player, so the cart position is used only when that is stale) slows a vehicle with a "path" multiplier: the sled's runners drag on it.
	if v.has("path") and host._on_path(int(rec["peer"]), cart["pos"]):
		rough *= float(v["path"])

	var climb: float = climb_factor(rise, v, float(rec.get("power", 1.0)), float(rec["share"]))
	rec["cap"] = float(v.get("speed_mps", 3.2)) * (1.0 - float(v.get("load_slow", 0.4)) * float(rec["share"])) * climb * rough

	if climb <= 0.0 and not bool(rec.get("stuck", false)):
		host._say(int(rec["peer"]), "The %s is too heavy for you to pull up here." % noun_of(v))

	rec["stuck"] = climb <= 0.0
	var tenths: int = int(round(maxf(float(rec["cap"]), 0.3) * 10.0))   # the walker is never stopped dead: the handle's reach holds them (terrain_client)

	if tenths != int(rec["sent"]) and host.send_cart_pull.is_valid():
		rec["sent"] = tenths
		host.send_cart_pull.call(int(rec["peer"]), id, tenths)


# The extra effort of pulling (exertion): the vehicle's pull_effort times its load share.
func pull_effort(peer: int) -> float:
	var id: int = int(puller_of.get(peer, 0))

	if id == 0 or not pulls.has(id):
		return 0.0

	if pulls[id].has("beast"):
		return 0.0   # the hitched animal pulls; the player only leads it

	return float(vehicle_of(host._items.get(id, {})).get("pull_effort", 0.0)) * float(pulls[id]["share"])


# OP_LOAD: lift a crate onto the nearest cart within its load_reach_m, with everything in it, if the player may move it.
func _load(peer: int, crate_id: int) -> void:
	var crate: Dictionary = host._items.get(crate_id, {})

	if not is_cargo(crate) or crate["struct"].has("on") or not host._peer_pos.has(peer) or (host._peer_pos[peer] as Vector3).distance_to(crate["pos"]) > host.CHEST_REACH_M:
		return

	if not host._may_access(peer, crate):
		host._say(peer, "It is locked.")   # s3.13: only the owner or a player with access lifts or moves a locked crate
		host._send_lock_info(peer, crate_id)
		return

	var best: int = 0
	var best_d: float = INF

	for id in host._items:
		var v: Dictionary = vehicle_of(host._items[id])
		var d: float = (host._items[id]["pos"] as Vector3).distance_to(crate["pos"])

		if not v.is_empty() and not v.get("crate_spots", []).is_empty() and d <= float(v.get("load_reach_m", 3.0)) and d < best_d:   # a sled has no bed for a crate
			best = id
			best_d = d

	if best == 0:
		host._say(peer, "There is no cart close enough.")
		return

	if pulls.has(best):
		host._say(peer, "Someone has the handle: the %s must stand still to load." % noun_for(best))
		return

	var cart: Dictionary = host._items[best]
	var spots: int = vehicle_of(cart).get("crate_spots", []).size()
	var taken: Dictionary = {}

	for rider in riders_of(best):
		taken[int(host._items[rider]["struct"].get("spot", 0))] = true

	var spot: int = -1

	for s in spots:
		if spot < 0 and not taken.has(s):
			spot = s

	if spot < 0:
		host._say(peer, "The %s has no room for another crate." % noun_for(best))
		return

	if load_kg(best) + box_kg(crate_id) > payload_kg(cart):
		host._say(peer, "The crate is too heavy for the %s. Take some out first." % noun_for(best))
		return

	crate["struct"]["on"] = int(cart["struct"]["uid"])
	crate["struct"]["spot"] = spot
	crate["pos"] = spot_pos(cart, spot)
	crate["struct"]["yaw"] = cart["struct"]["yaw"]
	host._dirty = true


# OP_UNLOAD: set a crate down off its cart, beside it.
func _unload(peer: int, crate_id: int) -> void:
	var crate: Dictionary = host._items.get(crate_id, {})

	if not crate.has("struct") or not crate["struct"].has("on") or not host._peer_pos.has(peer) or (host._peer_pos[peer] as Vector3).distance_to(crate["pos"]) > host.CHEST_REACH_M:
		return

	if not host._may_access(peer, crate):
		host._say(peer, "It is locked.")
		host._send_lock_info(peer, crate_id)
		return

	var cart_id: int = cart_of_uid(int(crate["struct"]["on"]))

	if pulls.has(cart_id):
		host._say(peer, "The %s must stand still to unload: let go of the handle first." % noun_for(cart_id))
		return

	var spot: Vector3 = set_down_spot(cart_id, crate_id, false)

	if is_nan(spot.y):
		host._say(peer, "There is no room to set it down here.")
		return

	_set_down(crate, spot)


func _set_down(crate: Dictionary, spot: Vector3) -> void:
	crate["struct"].erase("on")
	crate["struct"].erase("spot")
	crate["pos"] = spot
	host._dirty = true


# Ground beside the cart for a crate: to its sides, then behind and before it; the first with ground, shallow water, no wall between it and the
# cart, and nothing standing within the crate's half size. `anywhere`: when nothing is free, the cart's own spot
# (it is being taken down, so its place comes free, so nothing is ever lost). NAN y when none.
func set_down_spot(cart_id: int, crate_id: int, anywhere: bool) -> Vector3:
	var cart: Dictionary = host._items.get(cart_id, {})

	if cart.is_empty():
		var lone: Vector3 = host._items[crate_id]["pos"]
		return Vector3(lone.x, float(host.ground_height.call(lone.x, lone.z)) if host.ground_height.is_valid() else lone.y, lone.z)

	var turn: Basis = Basis(Vector3.UP, deg_to_rad(float(cart["struct"]["yaw"])))
	var def: Dictionary = host._structures.get(str(host._items[crate_id]["struct"]["kind"]), {})
	var half: float = maxf(float(def.get("footprint_x", 1.0)), float(def.get("footprint_z", 1.0))) * 0.5
	var v: Dictionary = vehicle_of(cart)

	for local in [Vector3(1.5, 0.0, 0.0), Vector3(-1.5, 0.0, 0.0), Vector3(0.0, 0.0, -2.0), Vector3(0.0, 0.0, 2.0)]:
		var at: Vector3 = cart["pos"] + turn * local
		var y: float = float(host.ground_height.call(at.x, at.z)) if host.ground_height.is_valid() else NAN

		if is_nan(y) or (host.water_depth_at.is_valid() and float(host.water_depth_at.call(Vector3(at.x, y, at.z))) > float(v.get("water_max_m", 0.5))) or host.structure_blocks(at.x, at.z, half) or host.structure_blocks_step(cart["pos"].x, cart["pos"].z, at.x, at.z, 0.1):
			continue

		var clear: bool = true

		for other_id in host._items:
			var other: Dictionary = host._items[other_id]

			if other_id != cart_id and other_id != crate_id and other.has("struct") and not other["struct"].has("on") and Vector2(other["pos"].x - at.x, other["pos"].z - at.z).length() < half + 0.4:
				clear = false
				break

		if clear:
			return Vector3(at.x, _rest_y(Vector3(at.x, y, at.z), cart["pos"].y), at.z)

	if anywhere:
		var y0: float = float(host.ground_height.call(cart["pos"].x, cart["pos"].z)) if host.ground_height.is_valid() else cart["pos"].y
		return Vector3(cart["pos"].x, y0 if not is_nan(y0) else cart["pos"].y, cart["pos"].z)

	return Vector3(0.0, NAN, 0.0)


# Taking a cart down (server_items._take_down hands every vehicle here): it comes apart into its blueprint materials, all of them; the crates on it
# are set down on the ground with everything in them (so a locked one must be the player's to move), and its cargo goes into the pack, all or nothing (the pack's slots and the carry limit), so
# nothing is ever lost: when it does not fit, nothing happens and the player is told to empty the cart first.
func dismantle(peer: int, inv, id: int) -> void:
	var cart: Dictionary = host._items[id]

	if pulls.has(id) and int(pulls[id]["peer"]) != peer:
		host._say(peer, "Someone has the handle.")
		return

	for rider in riders_of(id):
		if not host._may_access(peer, host._items[rider]):
			host._say(peer, "A locked crate rides on it: only its owner or a player with access may set it down.")
			return

	var box = host._chests.get(int(cart["struct"].get("uid", 0)))
	var row: Dictionary = host._blueprints.get(int(host._blueprint_of_kit.get(str(host._structures[str(cart["struct"]["kind"])].get("kit", "")), -1)), {})

	if row.is_empty():
		return

	var logs: int = 0

	for slot in (box.slot_count if box != null else 0):
		if host.is_shoulder_item(box.numbers[slot]):
			logs += box.counts[slot]

	if host.shoulder_count(peer) + logs > CarryRules.shoulder_max(host._carry_cfg):   # two large logs at most, on the shoulder
		host._say(peer, "Take the large logs off the %s first: you can carry only two." % noun_for(id))
		return

	var cargo_kg: float = CarryRules.carried_kg(box, host.table, host._carry_cfg) if box != null and not host._carry_cfg.is_empty() else 0.0

	if cargo_kg > 0.0 and host.carried_kg_of(peer) + cargo_kg > CarryRules.cap_kg(host._carry_body(peer), host._carry_cfg):
		host._say(peer, "Empty the %s first: you cannot carry its load." % noun_for(id))
		return

	var trial = inv.copy()

	if not _unpack(trial, box, row, cart["struct"].get("kinds", {})):
		host._say(peer, "Make room in your pack first: the %s's load and its parts must all fit." % noun_for(id))
		return

	release(peer, "")
	_unpack(inv, box, row, cart["struct"].get("kinds", {}))

	for rider in riders_of(id):
		_set_down(host._items[rider], set_down_spot(id, rider, true))

	host._chests.erase(int(cart["struct"].get("uid", 0)))
	host._items.erase(id)
	host._dirty = true
	host._save_now(id)   # in the same save as the pack or store that gained the goods (a hard stop must not give them twice)


# Puts the cart's cargo and its blueprint materials into `inv`; false when something does not fit (inv is then partly filled: only call on a copy first).
func _unpack(inv, box, row: Dictionary, kinds: Dictionary = {}) -> bool:
	if box != null:
		for slot in box.slot_count:
			if box.numbers[slot] != 0 and inv.add(box.numbers[slot], box.counts[slot], box.wear[slot], box.inst_of(slot)) > 0:
				return false

	for need in row.get("cost", []):
		for pair in host._kinds_back(str(need[0]), int(need[1]), kinds):   # the items it was built from (server_items _note_kinds); an older cart: a group's lowest member
			if inv.add(int(pair[0]), int(pair[1])) > 0:
				return false

	return true


# After a load: a crate whose cart is gone (a damaged save) stands on the ground where it was, so it is never lost.
func after_load() -> void:
	var carts: Dictionary = {}

	for id in host._items:
		if not vehicle_of(host._items[id]).is_empty() and host._items[id]["struct"].has("uid"):
			carts[int(host._items[id]["struct"]["uid"])] = true

	for id in host._items:
		var it: Dictionary = host._items[id]

		if it.has("struct") and it["struct"].has("on") and not carts.has(int(it["struct"]["on"])):
			_set_down(it, set_down_spot(0, id, true))
			host._load_changed[id] = true   # its area file still has it on the cart
