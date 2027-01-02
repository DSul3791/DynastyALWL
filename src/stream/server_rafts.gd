extends RefCounted

# The Log raft (Dave 13 Dec 2026, docs/design/LOG_RAFT.md): the first boat. A structures.json row with a "raft" block. It is set on water with the
# hammer (a blueprint site, filled like any piece) and, finished, floats with its anchor down. One player at a time holds the tiller (the captain):
# W raises the sail one step, S lowers it, A and D steer, X stops it, furls the sail and drops the anchor (X again lifts it). The wind alone drives
# it: speed = sail share x min(wind m/s x hull_factor x cos(angle off downwind), top_mps), nothing past max_off_wind_deg off downwind, no sprint.
# With the anchor up and the sail furled it drifts straight downwind at drift_share of the wind. It stops where the water is shallower than
# min_water_m (aground). The raft's own state (struct "raft": sail step, anchor) is saved with it; its speed is not (a restart finds it still).
# The server moves it every step_s and sends the new spot to the players who know it (items_moved, as a pulled cart).
# Step 2: the deck is a floor (structures.json piece_kind "floor", top_m): stations, furniture and campfires stand on it as on a foundation. What
# stands on the deck (placed things and fires) moves and turns with the raft; players ride on their own clients (terrain_client _ride_deck).
# Any player on the deck may press X (LOG_RAFT.md A-33). shortcut: loose items dropped on the deck do not ride (they stay at sea); walls on the
# deck are not refiled in the animals' wall grid as it moves.
# Damage (design step 3, LOG_RAFT.md 5.10): the raft is a refined ladder piece (400 hit points, building_wear.json kind_tiers), so it wears and the
# hammer repairs it like a building. Running aground faster than hit_from_mps costs hit_per_mps for each m/s over it (struct "raft" "dmg", saved;
# server_items.piece_condition takes it off the condition). At 0, by a hit or by wear, it breaks apart (break_up): the captain lets go and swims,
# and rubble_share of its materials wash up on the nearest dry shore (loose things do not float in this game). hit() is the hook for later attackers.
# What stood on the deck is wrecked with it, but what it held (a chest, a fire's pot, a site's materials) washes up whole beside the rubble (A-28).

const Weather := preload("res://src/shared/weather.gd")
const PlacementRules := preload("res://src/shared/placement_rules.gd")
const NpcCamp := preload("res://src/shared/npc_camp.gd")

const OP_TAKE := 0        # ACT_RAFT b: take the tiller of raft a
const OP_LEAVE := 1       # let go of the tiller
const OP_SAIL_UP := 2     # raise the sail one step (W)
const OP_SAIL_DOWN := 3   # lower the sail one step (S)
const OP_STEER := 4       # a = -1 left, 0 straight, 1 right (A and D held)
const OP_ANCHOR := 5      # X: drop (stop, furl) or lift the anchor
const TELEPORT_M := 30.0  # a captain this far from the tiller moved by a jump (unstuck, a respawn): the tiller is let go

var host = null                 # the items module (server_items.gd)
var captain_of: Dictionary = {} # raft world id -> peer
var raft_of: Dictionary = {}    # peer -> raft world id
var live: Dictionary = {}       # raft world id -> {"speed": m/s, "steer": -1..1, "aground": bool}: rafts that may move (anchor up or a captain)
var _scanned: bool = false      # the saved rafts with their anchor up were found once
var _step_in: float = 0.0
var _rode: Dictionary = {}      # raft world id -> the ids that rode on it last step (_riders_now)
var _look_in: Dictionary = {}   # raft world id -> steps until the cells near are read again for new riders
const RIDER_LOOK_STEPS := 5     # every second at step_s 0.2 (what is set on a sailing deck is caught at once: _checked)
var _wash_in: Dictionary = {}  # raft world id -> seconds of rough sea under way toward the next wash (G12 boat trade: storm cargo loss; not saved)
var _warned: Dictionary = {}   # raft world id -> true once its people were told the sea is rough this trip (not saved)
var _washes: Dictionary = {}    # raft world id -> waves that broke over it so far (turns which stack the next one takes; not saved)
var _checked: Dictionary = {}   # raft world id -> the first world id made since it last looked for riders: new ids are checked every move


static func cfg_of(def: Dictionary) -> Dictionary:
	return def.get("raft", {})


func is_raft_kind(kind: String) -> bool:
	return not cfg_of(host._structures.get(kind, {})).is_empty()


func is_raft(it: Dictionary) -> bool:
	return it.has("struct") and not it["struct"].has("site") and is_raft_kind(str(it["struct"].get("kind", "")))


# The raft's saved state: {"sail": 0..sail_steps, "anchor": bool}. A new or old raft without one is anchored with its sail furled.
static func state_of(it: Dictionary) -> Dictionary:
	if not it["struct"].has("raft"):
		it["struct"]["raft"] = {"sail": 0, "anchor": true}

	return it["struct"]["raft"]


func extra_of(it: Dictionary, extra: Dictionary) -> void:
	var st: Dictionary = state_of(it)
	extra["raft"] = [int(st["sail"]), 1 if bool(st["anchor"]) else 0]


# What a restart keeps (server_items._save_copy writes it as row 24): the sail step and the anchor.
func saved_state(it: Dictionary) -> String:
	return JSON.stringify(state_of(it))


func restore_state(st: Dictionary, text: String) -> void:
	var kept: Variant = JSON.parse_string(text)

	if typeof(kept) == TYPE_DICTIONARY:
		st["raft"] = {"sail": 0, "anchor": bool(kept.get("anchor", true))}   # nobody holds the tiller after a restart: the sail is furled (A-15)

		if float(kept.get("dmg", 0.0)) > 0.0:
			st["raft"]["dmg"] = float(kept["dmg"])   # hit points lost to hits stay lost until a hammer repairs it


# The part of the world sync signature (server_items._sync_record) that changes with the sail step or the anchor.
func sync_part(it: Dictionary) -> int:
	var st: Dictionary = state_of(it)
	return 61 * (1 + int(st["sail"])) + (17 if bool(st["anchor"]) else 0)


# The speed the wind gives (m/s) before the sail share: the design's three steps (LOG_RAFT.md 5.1). heading and wind_dir are angles on (x, z):
# the raft's bow points (sin yaw, cos yaw), the wind blows toward (cos wind_dir, sin wind_dir).
static func wind_speed(c: Dictionary, wind_mps: float, yaw_deg: float, wind_dir: float) -> float:
	var bow: Vector2 = Vector2(sin(deg_to_rad(yaw_deg)), cos(deg_to_rad(yaw_deg)))
	var downwind: Vector2 = Vector2(cos(wind_dir), sin(wind_dir))
	var off: float = rad_to_deg(bow.angle_to(downwind))

	if absf(off) > float(c.get("max_off_wind_deg", 45.0)) + 0.001:
		return 0.0

	var heading: float = polar_at(c["polar"], absf(off)) if c.has("polar") else cos(deg_to_rad(off))
	return minf(maxf(wind_mps, 0.0) * float(c.get("hull_factor", 0.35)) * heading, float(c.get("top_mps", 3.2)))


# A boat's heading table (OutriggedCanoe.md 5.1): [[degrees off downwind, factor], ...] in rising order, straight lines between rows.
static func polar_at(rows: Array, off_deg: float) -> float:
	for k in range(1, rows.size()):
		var a: Array = rows[k - 1]
		var b: Array = rows[k]

		if off_deg <= float(b[0]):
			return lerpf(float(a[1]), float(b[1]), clampf((off_deg - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.001), 0.0, 1.0))

	return float((rows.back() as Array)[1]) if not rows.is_empty() else 0.0


# The speed it eases toward now: sailing (a sail step, anchor up), drifting (furled, anchor up) or still (anchor down).
static func target_speed(c: Dictionary, st: Dictionary, wind_mps: float, yaw_deg: float, wind_dir: float) -> float:
	if bool(st["anchor"]):
		return 0.0

	if int(st["sail"]) <= 0:
		return maxf(wind_mps, 0.0) * float(c.get("drift_share", 0.05))

	return float(st["sail"]) / float(c.get("sail_steps", 3)) * wind_speed(c, wind_mps, yaw_deg, wind_dir)


# The world point of the tiller (the captain's place) on a raft.
func tiller_pos(it: Dictionary) -> Vector3:
	var t: Array = cfg_of(host._structures.get(str(it["struct"]["kind"]), {})).get("tiller", [0.5, 0.36, -0.65])
	return it["pos"] + Basis(Vector3.UP, deg_to_rad(float(it["struct"]["yaw"]))) * Vector3(float(t[0]), float(t[1]), float(t[2]))


func action(peer: int, op: int, a: int) -> void:
	if op == OP_TAKE:
		_take(peer, a)
		return

	if op == OP_LEAVE:
		release(peer, "")
		return

	var id: int = int(raft_of.get(peer, 0))

	if id == 0 and op == OP_ANCHOR and is_raft(host._items.get(a, {})) and on_deck(peer, host._items[a]):
		id = a   # any player on the deck drops or lifts the anchor (A-33)

	if id == 0 or not host._items.has(id):
		return   # only the captain sails, steers and anchors (the client sends these only while it holds the tiller)

	var it: Dictionary = host._items[id]
	var st: Dictionary = state_of(it)
	var c: Dictionary = cfg_of(host._structures.get(str(it["struct"]["kind"]), {}))

	if op == OP_SAIL_UP:
		if bool(st["anchor"]):
			host._say(peer, "The anchor is down. Press X to lift it.")
			return

		st["sail"] = mini(int(st["sail"]) + 1, int(c.get("sail_steps", 3)))
	elif op == OP_SAIL_DOWN:
		st["sail"] = maxi(int(st["sail"]) - 1, 0)
	elif op == OP_STEER:
		_live(id)["steer"] = clampi(a, -1, 1)
		return
	elif op == OP_ANCHOR:
		if bool(st["anchor"]):
			st["anchor"] = false
			host._say(peer, "Anchor up.")
		else:
			st["anchor"] = true   # Dave 13 Dec 2026: "pressing x instantly puts speed to zero, starts the animation of furling the sail and drops the anchor"
			st["sail"] = 0
			_live(id)["speed"] = 0.0
			host._say(peer, "Anchor down.")
	else:
		return

	_live(id)
	_changed(id)


func _take(peer: int, id: int) -> void:
	var it: Dictionary = host._items.get(id, {})

	if not is_raft(it) or not host._peer_pos.has(peer):
		return

	var c: Dictionary = cfg_of(host._structures.get(str(it["struct"]["kind"]), {}))

	if (host._peer_pos[peer] as Vector3).distance_to(tiller_pos(it)) > float(c.get("tiller_reach_m", 3.0)):
		host._say(peer, "Go to the %s at the back of the %s." % [str(c.get("helm", "tiller")), str(c.get("noun", "raft"))])
		return

	if captain_of.has(id):
		host._say(peer, "Someone has the tiller." if int(captain_of[id]) != peer else "You already have the tiller.")
		return

	release(peer, "")
	captain_of[id] = peer
	raft_of[peer] = id
	_live(id)
	host._goal_event(peer, "raft_steered", str(it["struct"]["kind"]))   # the goal "Take the tiller of your boat"

	if host.send_raft_captain.is_valid():
		host.send_raft_captain.call(peer, id)


# Whether the player stands on the raft's deck (its footprint, from just under the deck top to 3 m over it).
func on_deck(peer: int, it: Dictionary) -> bool:
	if not host._peer_pos.has(peer):
		return false

	return _on_deck_at(it, host._peer_pos[peer], 1.0)


func _on_deck_at(it: Dictionary, p: Vector3, below_m: float) -> bool:
	var def: Dictionary = host._structures.get(str(it["struct"]["kind"]), {})
	var local: Vector3 = Basis(Vector3.UP, deg_to_rad(float(it["struct"]["yaw"]))).inverse() * (p - (it["pos"] as Vector3))
	var top: float = float(def.get("top_m", 0.36))
	return absf(local.x) <= float(def.get("footprint_x", 4.2)) * 0.5 and absf(local.z) <= float(def.get("footprint_z", 5.8)) * 0.5 and local.y >= top - below_m and local.y <= top + 3.0


# What rides on raft `id` now: placed things (sites too) and fires standing on its deck. Never another raft, a tree or a rock.
func riders_of(id: int, it: Dictionary) -> Array:
	return _riders_in(id, it, host._ids_near(it["pos"], 4.0))


func _riders_in(id: int, it: Dictionary, ids) -> Array:
	var out: Array = []

	for other in ids:
		if int(other) == id or not host._items.has(other):
			continue

		var o: Dictionary = host._items[other]

		if not (o.has("fire") or o.has("struct")) or o.has("tree") or o.has("boulder") or o.has("scatter"):
			continue

		if o.has("struct") and (is_raft_kind(str(o["struct"].get("kind", ""))) or host._structures.get(str(o["struct"].get("kind", "")), {}).has("bridge")):
			continue   # never another raft, nor a bridge the raft passes under

		if _on_deck_at(it, o["pos"], 0.1):
			out.append(int(other))

	return out


# The riders this step: those found near now and those that rode last step (the sync grid _ids_near reads is filed at the full sync, so a rider
# that moved with the raft since may sit in an old cell), each still on the deck.
func _riders_now(id: int, it: Dictionary) -> Array:
	var look: bool = int(_look_in.get(id, 0)) <= 0 or not _rode.has(id)
	_look_in[id] = RIDER_LOOK_STEPS if look else int(_look_in.get(id, 0)) - 1
	var out: Array = riders_of(id, it) if look else []   # the cells near are read every RIDER_LOOK_STEPS steps; between, the last riders ride on

	if not look:
		out = _riders_in(id, it, range(int(_checked.get(id, host._next_id)), host._next_id))   # but something set on the deck since this raft last looked rides at once

	for rider in _rode.get(id, []):
		if not out.has(rider) and host._items.has(rider) and _on_deck_at(it, host._items[rider]["pos"], 0.1):
			out.append(rider)

	_rode[id] = out
	_checked[id] = host._next_id
	return out


# Moves the raft to `to` turned `yaw_deg`, and what rides on it with it (kept where it stood on the deck, turned as much), and tells the
# players who know the raft (items_moved, as a pulled cart and its crates: server_carts._move).
func _move(id: int, it: Dictionary, to: Vector3, yaw_deg: float, riders: Array) -> void:
	var old: Transform3D = Transform3D(Basis(Vector3.UP, deg_to_rad(float(it["struct"]["yaw"]))), it["pos"])
	var lines: Array = _lines_on(it)   # rod lines cast from the deck, found before it moves
	it["pos"] = to
	it["struct"]["yaw"] = fposmod(yaw_deg, 360.0)
	var now: Transform3D = Transform3D(Basis(Vector3.UP, deg_to_rad(float(it["struct"]["yaw"]))), to)
	var turn: Transform3D = now * old.affine_inverse()
	var turned: float = rad_to_deg(angle_difference(old.basis.get_euler().y, now.basis.get_euler().y))
	var ids: PackedInt32Array = PackedInt32Array([id])
	var at: PackedVector3Array = PackedVector3Array([to])
	var yaws: PackedFloat32Array = PackedFloat32Array([it["struct"]["yaw"]])

	for rider in riders:
		var o: Dictionary = host._items[rider]
		o["pos"] = turn * (o["pos"] as Vector3)
		var o_yaw: float = 0.0

		if o.has("struct"):
			o["struct"]["yaw"] = fposmod(float(o["struct"].get("yaw", 0.0)) + turned, 360.0)
			o_yaw = float(o["struct"]["yaw"])

		ids.append(rider)
		at.append(o["pos"])
		yaws.append(o_yaw)
		host._refile(rider)

	for peer in lines:   # the line and its float go with the boat: an angler on a sailing deck trolls (TODO F1)
		var line: Dictionary = host._fishing[peer]
		line["spot"] = turn * (line["spot"] as Vector3)

		if line.has("float"):
			line["float"] = turn * (line["float"] as Vector3)

	host._dirty = true
	host._refile(id)

	if not host.send_items_moved.is_valid():
		return

	for peer in host._known:
		if (host._known[peer] as Dictionary).has(id):
			host.send_items_moved.call(peer, ids, at, yaws)


# The players whose rod line is in the water (waiting or biting) and was cast from this boat's deck. A thrown net is not here: it lies where
# it landed, so a boat that moves 2 m pulls the player off it (server_items._fish_tick net move_cancel_m).
func _lines_on(it: Dictionary) -> Array:
	var out: Array = []

	for peer in host._fishing:
		var line: Dictionary = host._fishing[peer]

		if str(line.get("phase", "")) in ["wait", "bite"] and _on_deck_at(it, line["spot"], 1.0):
			out.append(peer)

	return out


# Lets go of the tiller: the sail furls (LOG_RAFT.md A-15); with the anchor up it drifts. `why` is said to the captain ("" says nothing).
func release(peer: int, why: String) -> void:
	var id: int = int(raft_of.get(peer, 0))

	if id == 0:
		return

	raft_of.erase(peer)
	captain_of.erase(id)

	if host._items.has(id):
		var st: Dictionary = state_of(host._items[id])

		if int(st["sail"]) > 0:
			st["sail"] = 0
			_changed(id)

		if live.has(id):
			live[id]["steer"] = 0

	if why != "":
		host._say(peer, why)

	if host.send_raft_captain.is_valid():
		host.send_raft_captain.call(peer, 0)


func peer_left(peer: int) -> void:
	release(peer, "")


# The captain reported where they are: one far from the tiller was moved by a jump (unstuck, a respawn), not by sailing.
func follow(peer: int) -> void:
	var id: int = int(raft_of.get(peer, 0))

	if id == 0:
		return

	if not host._items.has(id) or (host._peer_pos[peer] as Vector3).distance_to(tiller_pos(host._items[id])) > TELEPORT_M:
		release(peer, "")


func _live(id: int) -> Dictionary:
	if not live.has(id):
		live[id] = {"speed": 0.0, "steer": 0, "aground": false}

	return live[id]


# The sail or anchor changed: saved, and the players near see it (the row's extra "raft").
func _changed(id: int) -> void:
	host._dirty = true
	host.save_soon([id])
	host._sync_world_items([id], [host._items[id]["pos"]])


func tick(delta: float) -> void:
	if not _scanned:
		_scanned = true

		for id in host._items:   # once: saved rafts left drifting (anchor up) keep drifting
			if is_raft(host._items[id]) and not bool(state_of(host._items[id])["anchor"]):
				_live(int(id))

	if live.is_empty():
		return

	_step_in += delta

	if _step_in < 0.2:
		return

	var dt: float = minf(_step_in, 1.0)
	_step_in = 0.0

	for id in live.keys():
		if not host._items.has(id) or not is_raft(host._items[id]):
			if captain_of.has(id):
				release(int(captain_of[id]), "")   # taken down with a captain at the tiller: the captain is let go, and told

			live.erase(id)
			_rode.erase(id)
			_look_in.erase(id)
			_checked.erase(id)
			_wash_in.erase(id)
			_warned.erase(id)
			_washes.erase(id)
			continue

		step(int(id), dt)

		if not host._items.has(id):
			live.erase(id)   # it broke apart in that step
			continue

		if not captain_of.has(id) and bool(state_of(host._items[id])["anchor"]):
			live.erase(id)   # anchored and nobody at the tiller: nothing to do until someone takes it
			_rode.erase(id)
			_look_in.erase(id)
			_checked.erase(id)
			_wash_in.erase(id)
			_warned.erase(id)
			_washes.erase(id)


# One step of `dt` seconds for raft `id`: ease the speed toward what the wind gives, steer, and move unless the water ahead is too shallow.
func step(id: int, dt: float) -> void:
	var it: Dictionary = host._items[id]
	var c: Dictionary = cfg_of(host._structures.get(str(it["struct"]["kind"]), {}))
	var st: Dictionary = state_of(it)
	var rec: Dictionary = _live(id)

	if host.water_tile_ready.is_valid() and not bool(host.water_tile_ready.call(it["pos"])):
		return   # its water is not in memory (no player near after a restart): it waits rather than read a tile on the tick

	var w: Dictionary = host._weather_here(it["pos"])
	var wind_mps: float = Weather.wind_mps(float(w.get("wind", 0.0)))
	var wind_dir: float = float(w.get("wind_dir", 0.0))
	var yaw: float = float(it["struct"]["yaw"])
	var target: float = target_speed(c, st, wind_mps, yaw, wind_dir)
	rec["speed"] = lerpf(float(rec["speed"]), target, 1.0 - exp(-3.0 * dt / maxf(float(c.get("ease_s", 10.0)), 0.1)))   # about ease_s to 95%

	if bool(st["anchor"]):
		rec["speed"] = 0.0
		_warned.erase(id)   # at anchor the sea takes nothing (the wave timer only stands still); the next trip warns again
		return

	_rough(id, it, c, w, rec, dt)

	if not host._items.has(id):
		return

	var turns: Array = c.get("turn_dps", [2.0, 12.0])
	var share: float = clampf(float(rec["speed"]) / maxf(float(c.get("top_mps", 3.2)), 0.01), 0.0, 1.0)
	yaw = fposmod(yaw + float(rec["steer"]) * lerpf(float(turns[0]), float(turns[1]), share) * dt, 360.0)   # a rudder steers better with way on
	var way: Vector2 = Vector2(sin(deg_to_rad(yaw)), cos(deg_to_rad(yaw)))

	if int(st["sail"]) <= 0:
		way = Vector2(cos(wind_dir), sin(wind_dir))   # drifting: straight downwind, whatever the bow points at

	var from: Vector3 = it["pos"]
	var to: Vector3 = from + Vector3(way.x, 0.0, way.y) * float(rec["speed"]) * dt

	if float(rec["speed"]) * dt > 0.001 and not _deep_enough(c, to, way):
		var was: float = float(rec["speed"])
		rec["speed"] = 0.0

		if not bool(rec["aground"]) and was > float(c.get("hit_from_mps", 1.0)) and _ahead_ready(to, way):   # a real bottom, not water still loading
			if hit(id, (was - float(c.get("hit_from_mps", 1.0))) * float(c.get("hit_per_mps", 25.0)), "The %s ran aground hard and broke apart." % str(c.get("noun", "raft"))):
				return

		if not bool(rec["aground"]) and captain_of.has(id):
			host._say(int(captain_of[id]), "The %s has run aground." % str(c.get("noun", "raft")))

		rec["aground"] = true
		to = from
	else:
		rec["aground"] = false

	if host.water_level_at.is_valid():
		var level: float = float(host.water_level_at.call(to))

		if not is_nan(level):
			to.y = level   # the raft's origin is its waterline

	if to.distance_to(from) < 0.001 and absf(angle_difference(deg_to_rad(yaw), deg_to_rad(float(it["struct"]["yaw"])))) < 0.0001:
		return

	_move(id, it, to, yaw, _riders_now(id, it))


func _ahead_ready(at: Vector3, way: Vector2) -> bool:
	return not host.water_tile_ready.is_valid() or bool(host.water_tile_ready.call(at + Vector3(way.x, 0.0, way.y) * 3.0))


# Raft `id` takes `hp` hit points of damage (running aground; later attackers call this too). True when it broke apart; `why` is said to its
# captain then. A hit that leaves it afloat tells the captain what is left.
func hit(id: int, hp: float, why: String) -> bool:
	var it: Dictionary = host._items.get(id, {})

	if not is_raft(it) or hp <= 0.0:
		return false

	var st: Dictionary = state_of(it)
	st["dmg"] = float(st.get("dmg", 0.0)) + hp
	host._dirty = true
	host.save_soon([id])
	var cond: float = host.piece_condition(id)

	if cond <= 0.0:
		break_up(id, why)
		return true

	var most: int = int(host._wear_rule(str(it["struct"]["kind"])).get("hp", 0))

	if captain_of.has(id) and most > 0:
		host._say(int(captain_of[id]), "The %s hit bottom hard: %d of %d hit points left. Mend it with a hammer." % [str(cfg_of(host._structures.get(str(it["struct"]["kind"]), {})).get("noun", "raft")), int(round(float(most) * cond)), most])

	return false


# The raft breaks apart (0 hit points, by a hit or by wear): its captain lets go, the raft is gone, and rubble_share of its blueprint materials
# wash up on the nearest dry shore. Nobody is hurt (R-CORE-NO-DEATH): whoever stood on it is in the water and swims.
func break_up(id: int, why: String) -> void:
	var it: Dictionary = host._items.get(id, {})

	if it.is_empty():
		return

	var kind: String = str(it["struct"]["kind"])
	var def: Dictionary = host._structures.get(kind, {})

	if captain_of.has(id):
		release(int(captain_of[id]), why)

	var deck: Array = riders_of(id, it)

	for rider in _rode.get(id, []):   # a rider that moved with it since the sync grid was filed
		if not deck.has(rider) and host._items.has(rider) and _on_deck_at(it, host._items[rider]["pos"], 0.1):
			deck.append(rider)

	live.erase(id)
	_rode.erase(id)
	_look_in.erase(id)
	_checked.erase(id)
	_wash_in.erase(id)
	_warned.erase(id)
	_washes.erase(id)
	host._wear_ids.erase(id)
	host._wear_told.erase(id)
	host._wear_retry.erase(id)
	var shore: Vector3 = host._dry_shore(it["pos"])   # no dry shore within its search: the rubble sinks where the raft was
	_spill(int(it["struct"].get("uid", 0)), shore)   # a boat's own store (the Outrigged Canoe) washes up too, whole (wear wipes nothing a player keeps)

	for rider in deck:   # what stood on the deck is wrecked, but what it held washes up whole (A-28)
		var o: Dictionary = host._items[rider]

		if o.has("fire"):
			o["pos"] = shore
			host._fire_spill_store(o, host.CLEARED_LIFETIME_S)   # its pot and wood (and a Campfire kit's parts) beside the rubble
			host._items.erase(rider)
		else:
			_spill(int(o["struct"].get("uid", 0)), shore)

			if o["struct"].has("site"):   # a building site: what was put into it
				var site: Dictionary = o["struct"]["site"]

				for key in site.get("have", {}):
					for pair in host._kinds_back(str(key), int(site["have"][key]), site.get("kinds", {})):
						host.drop_in_world(int(pair[0]), int(pair[1]), shore, 0, host.CLEARED_LIFETIME_S)

			host._remove_struct(rider, o, host._structures.get(str(o["struct"]["kind"]), {}))

	host._remove_struct(id, it, def)
	var blueprint: Dictionary = host._blueprints.get(int(host._blueprint_of_kit.get(str(def.get("kit", "")), 0)), {})

	for need in blueprint.get("cost", []):
		var left: int = int(floor(float(need[1]) * float(host._wear_cfg.get("tiers", {}).get("rubble_share", 0.5))))

		for pair in host._kinds_back(str(need[0]), left, it["struct"].get("kinds", {})):
			host.drop_in_world(int(pair[0]), int(pair[1]), shore, 0, host.CLEARED_LIFETIME_S)

	var owner: int = 0

	for peer in host._peer_key:
		if str(host._peer_key[peer]) == str(it["struct"].get("owner", "")):
			owner = int(peer)

	if owner != 0:
		var boat: String = host.table.in_sentence(host.table.name_of(int(it["number"])))   # a log raft, an outrigged canoe
		host._say(owner, ("Your %s broke apart. Half its materials washed up on the nearest shore." if shore != it["pos"] else "Your %s broke apart. Half its materials sank where it was.") % boat)

	host.save_soon([id])


# G12 boat trade (fun-stuff/G12_BOAT_TRADE_PLAN.md, Claude's picks open to Dave): under way on the sea in storm waves (Weather.wave_size at or
# over wash.from_waves), with someone aboard, every wash.every_s a wave takes wash.share of one stack from each open store on the boat. At
# anchor, aground, on a river or lake, or with nobody aboard (a disconnect, a restart) nothing is lost. Nobody is hurt (R-CORE-NO-DEATH).
func _rough(id: int, it: Dictionary, c: Dictionary, w: Dictionary, rec: Dictionary, dt: float) -> void:
	var cfg: Dictionary = c.get("wash", {})
	var pos: Vector3 = it["pos"]

	if cfg.is_empty() or Weather.wave_size(w) < float(cfg.get("from_waves", 0.5)):
		_wash_in.erase(id)   # calm: the next storm starts a fresh minute
		_warned.erase(id)
		return

	if bool(rec.get("aground", false)) or not _on_sea(pos) or not _manned(id, it):
		return   # the minute stands still (dropping the anchor and lifting it again never restarts it)

	if not _warned.has(id):
		_warned[id] = true
		_tell_aboard(id, it, "The sea is rough. Waves are breaking over the deck. Drop the anchor (X) to ride it out.")

	_wash_in[id] = float(_wash_in.get(id, 0.0)) + dt

	if float(_wash_in[id]) >= float(cfg.get("every_s", 60.0)):
		_wash_in[id] = 0.0
		wash_over(id, it, float(cfg.get("share", 0.25)))


func _on_sea(pos: Vector3) -> bool:
	return host.water_kind_at.is_valid() and str((host.water_kind_at.call(pos.x, pos.z) as Dictionary).get("kind", "")).begins_with("sea")


# A captain at the tiller or a player on the deck.
func _manned(id: int, it: Dictionary) -> bool:
	if captain_of.has(id):
		return true

	for peer in host._peer_pos:
		if on_deck(int(peer), it):
			return true

	return false


# The captain, everyone on the deck and the owner if online are told `text`.
func _tell_aboard(id: int, it: Dictionary, text: String) -> void:
	var told: Array = []

	if captain_of.has(id):
		told.append(int(captain_of[id]))

	for peer in host._peer_pos:
		if not told.has(int(peer)) and on_deck(int(peer), it):
			told.append(int(peer))

	for peer in host._peer_key:
		if str(host._peer_key[peer]) == str(it["struct"].get("owner", "")) and not told.has(int(peer)):
			told.append(int(peer))

	for peer in told:
		host._say(peer, text)


# One wave over the deck: from each open store on the boat (its own store and the chests standing on its deck) ceil(share) of one stack
# goes into the sea. A bag that holds things is skipped (the wave takes loose goods). -> [[number, count], ...] lost. Public for the tests.
# shortcut: every store on a boat is open to the sea (no covered hold); revisit in G12 slice 2.
func wash_over(id: int, it: Dictionary, share: float) -> Array:
	var uids: Array = [int(it["struct"].get("uid", 0))]
	var holders: Array = [id]   # the world id of the piece each store belongs to (for _push_box)
	var deck: Array = riders_of(id, it)

	for rider in _rode.get(id, []):   # a rider that moved with it since the sync grid was filed (as break_up)
		if not deck.has(rider) and host._items.has(rider) and _on_deck_at(it, host._items[rider]["pos"], 0.1):
			deck.append(rider)

	for rider in deck:
		var o: Dictionary = host._items[rider]

		if o.has("struct"):
			uids.append(int(o["struct"].get("uid", 0)))
			holders.append(int(rider))

	var lost: Array = []
	var turn: int = int(_washes.get(id, 0))

	for i in uids.size():
		var box = host._chests.get(uids[i])

		if box == null:
			continue

		var filled: Array = []

		for slot in box.slot_count:
			if box.numbers[slot] != 0 and box.counts[slot] > 0 and (box.inst_of(slot).get("bag", []) as Array).is_empty():
				filled.append(slot)

		if filled.is_empty():
			continue

		var slot: int = filled[turn % filled.size()]
		var got: Dictionary = box.take_from_slot(slot, int(ceil(float(box.counts[slot]) * share)))

		if int(got["count"]) > 0:
			lost.append([int(got["number"]), int(got["count"])])
			host._push_box(int(holders[i]), box)

	_washes[id] = turn + 1

	if lost.is_empty():
		return lost

	host.save_soon([id])
	var words: Array = []

	for pair in lost:
		words.append("%d %s" % [int(pair[1]), host.table.name_of(int(pair[0]))])

	_tell_aboard(id, it, "A wave broke over the deck: %s washed overboard." % ", ".join(words))
	return lost


# Everything in store `uid` (if there is one) dropped whole at `at`, never despawning; the store goes with its owner piece.
func _spill(uid: int, at: Vector3) -> void:
	var box = host._chests.get(uid)

	if box == null:
		return

	for slot in box.slot_count:
		if box.numbers[slot] != 0 and box.counts[slot] > 0:
			host.drop_in_world(box.numbers[slot], box.counts[slot], at, box.wear[slot], host.CLEARED_LIFETIME_S, NAN, NAN, "", box.inst_of(slot))


# Water at least min_water_m deep under the raft's bow (half its length ahead along the way it goes).
func _deep_enough(c: Dictionary, at: Vector3, way: Vector2) -> bool:
	if not host.water_depth_at.is_valid():
		return true

	if host.water_tile_ready.is_valid() and not bool(host.water_tile_ready.call(at + Vector3(way.x, 0.0, way.y) * 3.0)):
		return false   # the water ahead is not in memory: it waits there as if aground rather than read a tile on the tick

	var half: float = float(c.get("bow_m", float((c.get("deck_m", [4.0, 5.6]) as Array)[1]) * 0.5))   # the bow's distance from the middle (the canoe's horn reaches past its deck)

	var depth: float = float(host.water_depth_at.call(at + Vector3(way.x, 0.0, way.y) * half))   # the bow only: one set down in shallows sails out bow first (Dave 15 Dec 2026)
	return not is_nan(depth) and depth >= float(c.get("min_water_m", 0.5))


# Placing the blueprint with the hammer (server_items._place hands it over): on water of any depth under its middle and its four corners
# (PlacementRules.boat_on_water), its origin at the water's surface. Returns the refusal said to the player, "" when placed.
func place(peer: int, at: Vector3, yaw_deg: int, kind: String, blueprint: Dictionary, from_plan: bool = false) -> String:   # from_plan: a saved plan's piece, from PLAN_PIECE_REACH_M
	var def: Dictionary = host._structures.get(kind, {})
	var c: Dictionary = cfg_of(def)

	if not host._peer_pos.has(peer) or not at.is_finite():
		return _refuse(peer, "The game does not know where you are yet. Try again in a moment.")

	if (host._peer_pos[peer] as Vector3).distance_to(Vector3(at.x, (host._peer_pos[peer] as Vector3).y, at.z)) > PlacementRules.place_reach_of(not blueprint.is_empty(), from_plan, host.PLACE_REACH_M + 3.0):
		return _refuse(peer, "Too far to place that.")   # a raft is wide: its middle may be a little past the usual reach; a blueprint from BLUEPRINT_REACH_M (R-BUILD-BLUEPRINT-REACH)

	if host.water_depth_at.is_valid() and not PlacementRules.boat_on_water(def, at, deg_to_rad(float(yaw_deg)), func(x: float, z: float) -> float: return float(host.water_depth_at.call(Vector3(x, at.y, z)))):
		return _refuse(peer, "A %s must float on water: water under all of it." % str(c.get("noun", "raft")))   # any depth (Dave 15 Dec 2026)

	if float(c.get("near_land_m", 0.0)) > 0.0 and not _land_near(at, float(c["near_land_m"])):
		return _refuse(peer, "Build the %s near the beach: within %d m of the shore." % [str(c.get("noun", "raft")), int(c["near_land_m"])])   # OutriggedCanoe.md 5.7

	if NpcCamp.within_keep(at):
		return _refuse(peer, _sentence(PlacementRules.reason_text(NpcCamp.keep_reason(at))))

	var near: String = host._others_near(peer, kind, at)   # R-BUILD-CLAN-OWN

	if near != "":
		return _refuse(peer, near)

	if host.water_level_at.is_valid():
		var level: float = float(host.water_level_at.call(at))

		if not is_nan(level):
			at.y = level

	var entry: Dictionary = {"number": host.table.number_of(str(def.get("item", kind))), "count": 1, "pos": at, "left": 1.0e9,
		"struct": {"kind": kind, "yaw": float(posmod(yaw_deg, 360)), "owner": str(host._peer_key.get(peer, "")), "born": host._now_game_s(),
			"raft": {"sail": 0, "anchor": true}}}   # Dave 13 Dec 2026: "when you place it the anchor is down so it doesnt float off"

	if int(def.get("slots", 0)) > 0:   # a boat with its own store (the Outrigged Canoe), made as server_items._place makes any store
		entry["struct"]["uid"] = host._next_uid
		host._chests[host._next_uid] = host._new_store(kind)
		host._next_uid += 1

	if not blueprint.is_empty() and not host.free_build:
		entry["struct"]["site"] = {"bp": int(blueprint["number"]), "have": {}}

	var id: int = host._next_id
	host._items[id] = entry
	host._next_id += 1
	host._grid_add(id, entry)

	if entry["struct"].has("site"):
		host._say(peer, "%s blueprint down. Hit it with a hammer to add the materials." % str(c.get("noun", "raft")).capitalize())
	else:
		host._after_built(peer, entry, def)

	host._dirty = true
	host.save_soon([id])
	return ""


# Dry land (no water, or water too shallow to float in) within `reach_m` of `at`: 8 directions, every 5 m out.
# shortcut: 32 sample points can miss a very narrow spit, and the placing ghost does not know this rule (the server refuses with why).
func _land_near(at: Vector3, reach_m: float) -> bool:
	if not host.water_depth_at.is_valid():
		return true

	var r: float = 5.0

	while r <= reach_m + 0.01:
		for k in 8:
			var a: float = TAU * float(k) / 8.0
			var depth: float = float(host.water_depth_at.call(at + Vector3(cos(a), 0.0, sin(a)) * r))

			if is_nan(depth) or depth <= 0.05:
				return true

		r += 5.0

	return false


func _refuse(peer: int, words: String) -> String:
	host._say(peer, words)
	return words


static func _sentence(why: String) -> String:
	return why.left(1).to_upper() + why.substr(1) + "."
