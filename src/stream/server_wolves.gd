extends RefCounted

# Wolves (Dave's wolf card answers, 2026-10-21; design items/WOLF_CARD.md; tuning data/animals/animals.json "wolves").
# A wolf is an ordinary animal record (species wolf, so rows, damage, blood and carcasses are shared); what is new is the pack
# brain: one decision per pack, wolves only follow it. A pack prowls its home; a player who comes within notice_m is stalked at
# stalk_m for 10 to 20 s (a long warning). A lone player who is hurt or carries raw meat is rushed; the pack maims first (health
# falls to maim_hp, no lower), backs off for retreat_s (5 real minutes) and, if the player is still around when it comes back,
# kills. A fire or a torch is a keep-out zone: wolves never step into its light, they circle just outside it (fires) or
# approach only through shadow and hover at the edge (torches). Two players together, a wolf killed or badly hurt, or a spear on
# the hotbar of a healthy player send the pack away. Prey (a deer) near a waiting pack draws it off: it feeds and forgets.
# Pure server code; the animals module calls tick() once per server tick and owns the records.

const ItemsScript := preload("res://src/stream/server_items.gd")
const WeatherScript := preload("res://src/shared/weather.gd")
const AnimalContact := preload("res://src/shared/animal_contact.gd")   # how near a wolf comes to a player (_make_way)

const STALK := 6      # wire states (animal rows): 0 graze, 1 hop, 6 stalk or circle, 7 attack
const ATTACK := 7
const ROLL := 8       # idle: rolling in the grass
const PLAY := 9       # idle: playing like dogs
const DAY_S := 86400.0
const GAME_PER_REAL := 24.0   # game seconds per real second (game_clock.gd RATIO)
const DENS_FILE := "wolf_dens.json"

var host                          # the animals module (animals, cfg, rng, ground_height, blocked, species_def, spawn, damage)
var take_meat: Callable           # (peer) -> int: takes every piece of meat out of the pack, returns how many
var player_info: Callable         # () -> Array of {peer, pos, stance, hp 0..1, meat bool, spear bool, torch bool}
var heard_of: Callable            # (peer) -> how far that player's loud work carries (server_animals heard_x of server_action_cues loud_of; 0.0 none): a chopping player is noticed farther
var fires: Callable               # () -> Array of Vector3, burning fires
var hurt_player: Callable         # (peer, damage, lethal, cause, from: the biter's position, for a raised shield) -> "hurt" | "maimed" | "dead"
var notice: Callable              # (peer, text)
var fire_radius: Callable         # (fire position) -> metres wolves keep from that fire (its tier's protect_m); invalid = animals.json fire_light_m
var is_day: Callable              # () -> bool, play only by day (invalid = always)
var events: Array = []            # sounds for the client/Mandy: {kind "growl"|"howl", pos}, newest last, capped
var game_seconds: Callable        # () -> game seconds (game_clock.seconds); pups' season and orphans' days
var store_dir: String = ""        # "" = dens not saved (tests)
var dens: Dictionary = {}         # saved per den (docs/design/wolf_packs_and_pups_design.md): den key -> {"rest_until_s", "orphan": {den [x,y,z], pups, since_s, trust}}
var _peer_speed: Dictionary = {}  # peer -> m/s over the last tick (pups hide from a moving player)
var _peer_last: Dictionary = {}
var _dens_dirty: bool = false

var packs: Dictionary = {}        # id -> {id, ids Array, phase, timer, target peer, home, maimed Dictionary, hurt, prey, point, bite Dictionary}
var cells: Dictionary = {}        # natural pack cells: "cx,cz" -> {pack id or 0, dead_until msec}
var _next_pack: int = 1
var _fire_cache: Array = []
var _fire_age: float = 99.0
var _natural_acc: float = 0.0
var _cell_notes: Dictionary = {}   # "cell|why" -> true: each reason a cell made no pack is logged once per server run (the PC check reads them)
var _clock: float = 0.0


func cfgw() -> Dictionary:
	return host.cfg.get("wolves", {})


# The town keep-out (coordinator for Dave, 22 Nov 2026): within town_keep_m of the starter town's markers (host.town, the middle of
# data/npcs/markers.json; never the spawn) no pack starts a stalk, rush or hunt and a rush or hunt breaks off. Behaviour only: dens stay
# where they are (a pack still defends a den with pups, _den_guard). No markers: host.town is INF and there is no keep-out.
func in_town(p: Vector3) -> bool:
	return host.town.x != INF and Vector2(p.x - host.town.x, p.z - host.town.y).length() < float(cfgw().get("town_keep_m", 300.0))


# Pack wolves only: pups and companion wolves are not counted against max_wolves.
func wolf_count() -> int:
	var n: int = 0

	for id in host.animals:
		n += 1 if host.animals[id]["sp"] == "wolf" and host.animals[id].has("pack") else 0

	return n


# True when a wild pack may not be made at this den: the den or any spot of the 4 m ring spawn_pack stands its wolves on is within
# no_spawn_m of something a player put down (checked at 8 points of the ring). Admin packs are not asked; pups ask for their own spots (_spawn_pup).
func _den_blocked(home: Vector2) -> bool:
	for p in [Vector2.ZERO, Vector2(4.0, 0.0), Vector2(-4.0, 0.0), Vector2(0.0, 4.0), Vector2(0.0, -4.0), Vector2(2.83, 2.83), Vector2(-2.83, 2.83), Vector2(2.83, -2.83), Vector2(-2.83, -2.83)]:
		if host.no_spawn_at(home.x + p.x, home.y + p.y):
			return true

	return false


# Admin and tests: a whole pack at once around (x, z). Returns the pack id or 0.
func spawn_pack(x: float, z: float, over_cap: bool = false) -> int:   # over_cap: a named beast's pack (server_named_beasts.gd)
	var size: Array = host.species_def("wolf").get("pack_size", [3, 5])
	var count: int = host.rng.randi_range(int(size[0]), int(size[1]))   # luck-exempt: how many wolves in a pack
	var pid: int = _next_pack
	_next_pack += 1
	var pack: Dictionary = {"id": pid, "ids": [], "pups": [], "key": "%d,%d" % [int(x), int(z)], "phase": "prowl", "timer": 0.0, "target": -1, "home": Vector3(x, 0.0, z), "maimed": {}, "hurt": false, "prey": 0, "den": Vector3(x, 0.0, z), "joined": false, "point": Vector3.INF, "bite": {}, "ignore": {}, "angle": 0.0, "sprint": 0.0, "stalk_s": 0.0, "hunger": float(cfgw().get("hunger_start", 0.4)), "for_meat": false, "meat_hits": 0}

	for k in count:
		var angle: float = TAU * float(k) / float(count)
		var id: int = host.spawn("wolf", x + cos(angle) * 4.0, z + sin(angle) * 4.0, over_cap)

		if id != 0:
			host.apply_size(id)   # G10 slice 5: each grown wolf its own size (pups are made by _spawn_pup and keep 1)
			host.animals[id]["pack"] = pid
			pack["ids"].append(id)

	if pack["ids"].is_empty():
		return 0

	pack["home"] = host.animals[pack["ids"][0]]["pos"]
	packs[pid] = pack
	return pid


# A wolf died (jab, bleeding out): the pack backs off; an emptied natural cell rests for respawn_s.
func on_death(id: int, pack_id: int) -> void:
	if not packs.has(pack_id):
		return

	var pack: Dictionary = packs[pack_id]
	pack["ids"].erase(id)
	pack["hurt"] = true

	if pack["ids"].is_empty():
		for key in cells:
			if int(cells[key].get("pack", 0)) == pack_id:
				cells[key]["pack"] = 0
				cells[key]["dead_until"] = _clock + float(cfgw().get("respawn_s", 7200.0))

		_orphan(pack)
		packs.erase(pack_id)


func on_hit(a: Dictionary) -> void:
	if packs.has(a.get("pack", 0)):
		packs[a["pack"]]["hurt"] = true


func tick(delta: float) -> void:
	_clock += delta
	_fire_age += delta
	var infos: Array = player_info.call() if player_info.is_valid() else []

	if _fire_age >= 1.0:
		_fire_cache = fires.call() if fires.is_valid() else []
		_fire_age = 0.0

	for info in infos:
		var was: Vector3 = _peer_last.get(info["peer"], info["pos"])
		_peer_speed[info["peer"]] = Vector2(info["pos"].x - was.x, info["pos"].z - was.z).length() / maxf(delta, 0.001)
		_peer_last[info["peer"]] = info["pos"]

	_tend_orphans(infos, delta)

	_natural_acc += delta   # wild packs are always on (Dave 8 Nov, decision 4; no switch since 9 Nov)

	if _natural_acc >= 5.0:
		_natural_acc = 0.0
		_natural(infos)

	for pid in packs.keys():
		if packs.has(pid):
			_think(packs[pid], delta, infos)


# --- light ---

# Whether a ground point is inside a fire's light or a torch carrier's (wolves will not enter).
func lit(x: float, z: float, infos: Array) -> bool:
	for f in _fire_cache:
		if Vector2(f.x - x, f.z - z).length() < _fire_m(f):
			return true

	var torch_m: float = float(cfgw().get("torch_light_m", 9.0))

	for info in infos:
		if bool(info.get("torch", false)) and Vector2(info["pos"].x - x, info["pos"].z - z).length() < torch_m:
			return true

	return false


# How far wolves keep from one fire: its tier's protection (a bigger fire holds them further off).
func _fire_m(f: Vector3) -> float:
	return float(fire_radius.call(f)) if fire_radius.is_valid() else float(cfgw().get("fire_light_m", 10.0))


# The nearest burning fire within r of a point, or Vector3.INF.
func fire_near(p: Vector3, r: float) -> Vector3:
	var best: Vector3 = Vector3.INF
	var best_d: float = r

	for f in _fire_cache:
		var d: float = Vector2(f.x - p.x, f.z - p.z).length()

		if d < best_d:
			best_d = d
			best = f

	return best


# --- the pack brain ---

# 0 far from the den .. 1 at the den: the closer a player is to it the braver the pack (longer notice, attacks healthier players).
func boldness(pack: Dictionary, p: Vector3) -> float:
	var den_m: float = float(cfgw().get("den_m", 300.0))
	return clampf(1.0 - Vector2(p.x - pack["den"].x, p.z - pack["den"].z).length() / den_m, 0.0, 1.0)


func _event(kind: String, pos: Vector3) -> void:
	events.append({"kind": kind, "pos": pos})

	while events.size() > 20:
		events.pop_front()


# A howl pulls the other prowling packs within howl_m toward the same player (at most howl_packs of them).
func _howl(pack: Dictionary, c: Vector3, target: int) -> void:
	_event("howl", c)
	var w: Dictionary = cfgw()
	var joined: int = 0

	for pid in packs:
		var other: Dictionary = packs[pid]

		if pid == pack["id"] or other["phase"] != "prowl" or joined >= int(w.get("howl_packs", 2)):
			continue

		var members: Array = _members(other)

		if members.is_empty() or _centre(members).distance_to(c) > float(w.get("howl_m", 1500.0)):
			continue

		other["phase"] = "stalk"
		other["target"] = target
		other["stalk_s"] = float(w.get("stalk_s", [10.0, 20.0])[1])
		other["angle"] = host.rng.randf() * TAU   # luck-exempt: which side a summoned pack circles from
		other["joined"] = true
		joined += 1


func _members(pack: Dictionary) -> Array:
	var out: Array = []

	for id in pack["ids"]:
		if host.animals.has(id):
			out.append(host.animals[id])

	return out


func _centre(members: Array) -> Vector3:
	var c: Vector3 = Vector3.ZERO

	for m in members:
		c += m["pos"]

	return c / float(maxi(members.size(), 1))


func _info_of(infos: Array, peer: int) -> Dictionary:
	for info in infos:
		if int(info["peer"]) == peer:
			return info

	return {}


# Does this pack want what the player carries? Raw meat always; cooked meat only when the pack is hungry (Dave 2026-10-21).
func wants_meat(pack: Dictionary, info: Dictionary) -> bool:
	if bool(info.get("meat", false)):
		return true

	return bool(info.get("meat_cooked", false)) and float(pack["hunger"]) >= float(cfgw().get("hungry_at", 0.6))


func _say_to(peer: int, text: String) -> void:
	if notice.is_valid() and peer >= 0:
		notice.call(peer, text)


func _think(pack: Dictionary, dt: float, infos: Array) -> void:
	var members: Array = _members(pack)

	if members.is_empty():
		packs.erase(pack["id"])
		return

	if str(pack["phase"]) in ["stalk", "rush"] and _info_of(infos, int(pack["target"])).is_empty():
		# The player it hunts is gone (left, or a dropped line parked 15 s: server_items is_absent): it lets go, here before the frozen check
		# below, so a pack frozen mid-rush does not take them up again on their return.
		pack["phase"] = "prowl"
		pack["target"] = -1

	var c: Vector3 = _centre(members)
	var active: float = float(host.cfg.get("active_radius_m", 200.0))
	var near_any: bool = false

	for info in infos:
		near_any = near_any or Vector2(info["pos"].x - c.x, info["pos"].z - c.z).length() <= active

	if not near_any:
		return   # frozen until a player comes within active_radius_m

	host._weather_for(c)   # the pack walks by the snow where it is, not the starter row's (weather and seasons walk, 23 Nov 2026)
	var w: Dictionary = cfgw()
	pack["timer"] -= dt
	pack["hunger"] = minf(float(pack["hunger"]) + dt / maxf(float(w.get("hunger_full_s", 3600.0)), 1.0), 1.0)

	# Prey draws a pack that is stalking or waiting (never one in the middle of a rush).
	# A player's dog draws a prowling pack too (dog_companion_design.md 11).
	if pack["phase"] in ["stalk", "wait", "prowl_target", "prowl"] and pack["phase"] != "feed" and float(pack.get("let_go_until", 0.0)) <= _clock:
		var prey: int = _prey_near(c, float(w.get("distract_m", 80.0))) if pack["phase"] != "prowl" else _dog_near(c, float(w.get("distract_m", 80.0)))

		if prey != 0:
			pack["phase"] = "feed"
			pack["prey"] = prey
			pack["timer"] = float(w.get("feed_s", 60.0))
			pack["target"] = -1
			pack["maimed"] = {}

	if pack["phase"] in ["prowl", "stalk", "wait", "prowl_target"]:
		_guard_check(pack, infos)

	match pack["phase"]:
		"den_guard":
			_den_guard(pack, members, c, dt, infos)
		"prowl":
			_prowl(pack, members, c, dt, infos)
		"stalk":
			_stalk(pack, members, c, dt, infos)
		"rush":
			_rush(pack, members, c, dt, infos)
		"wait":
			_wait(pack, members, c, dt, infos)
		"feed":
			_feed(pack, members, c, dt, infos)

	var now_ms: int = SimTime.msec()

	for m in members:
		var moved: bool = bool(m.get("moving", false))

		if m["pos"] == m.get("paced_pos") and pack["phase"] != "rush":
			_make_way(m, infos, dt)   # a resting or prowling wolf a player walked into steps out of them (robot play-testers 23 Nov 2026)

		pace(m, now_ms)
		if pack["phase"] == "rush":
			m["state"] = ATTACK if bool(m.get("lunge", false)) else STALK   # the battle ring: only the lunging wolf attacks, the rest circle
		elif pack["phase"] == "den_guard" and bool(pack.get("guard_rush", false)):
			m["state"] = ATTACK
		elif pack["phase"] in ["stalk", "den_guard"]:
			m["state"] = STALK
		elif float(m.get("play", 0.0)) > 0.0:
			m["state"] = int(m["play_kind"])
		else:
			m["state"] = 1 if moved else 0


# A pack wolf standing this think with a player inside its contact distance steps out (ServerAnimals.make_way; the pack brain moves wolves,
# so the per-animal tick that does it for the other animals never sees them).
func _make_way(m: Dictionary, infos: Array, dt: float) -> void:
	var cm: float = AnimalContact.contact_m(str(m["sp"]))

	for info in infos:
		var at: Vector3 = info["pos"]

		if Vector2(at.x - m["pos"].x, at.z - m["pos"].z).length() < cm and absf(at.y - m["pos"].y) < 2.0:
			host.make_way(m, at, dt, infos)
			return


# The pace stamps the other animals get from their own step (server_animals tick): when the pack brain moved this wolf (moved_ms), and
# whether it moved this think (moving), so rows_near sends the server's move times, and a standing wolf's row the send time (protocol 154),
# and the client draws a steady trot that stops dead, held where it stopped (stopped_ms).
func pace(m: Dictionary, now_ms: int) -> void:
	var was_moving: bool = bool(m.get("paced_moving", false))   # pace's own last word: the brain sets "moving" itself earlier in the think
	m["moving"] = m["pos"] != m.get("paced_pos")
	m["paced_moving"] = m["moving"]

	if was_moving and not bool(m["moving"]):
		m["stopped_ms"] = now_ms   # this think stopped it: its rows say it stops here (server_animals row_plan), as the tick does for the others

	if bool(m["moving"]):
		var was: Vector3 = m.get("paced_pos", m["pos"])
		m["paced_pos"] = m["pos"]
		m["moved_ms"] = now_ms
		host.note_past(m, was)   # where it was, for a blow judged when the player saw it (protocol 155)


# A player's dog within reach comes first (dog_companion_design.md 11, MikeW's DOG_REACTIONS.md: wolves go for the dog); otherwise the nearest deer or moose.
func _prey_near(c: Vector3, r: float) -> int:
	var best: int = _dog_near(c, r)
	var best_d: float = r

	if best != 0:
		return best

	for id in host.animals:
		var a: Dictionary = host.animals[id]

		if not (a["sp"] in ["deer", "moose"]) or a["state"] == host.HIDDEN or a.has("held") or a.has("hob") or a.has("named"):
			continue   # nor one in a player's pit or net (their catch), one tied to a place (a tame one: its bowl makes it again), or a named beast

		var d: float = Vector2(a["pos"].x - c.x, a["pos"].z - c.z).length()

		if d < best_d and not in_town(a["pos"]):   # nor hunted in the town keep-out
			best_d = d
			best = id

	return best


# The nearest player's dog within r of c (0 for none, or with wolves.dog_prey off).
func _dog_near(c: Vector3, r: float) -> int:
	var best: int = 0
	var best_d: float = r

	if not bool(cfgw().get("dog_prey", true)):
		return 0

	for dog in host._dogs:
		var dd: float = Vector2(dog[1].x - c.x, dog[1].z - c.z).length()

		if dd < best_d and not in_town(dog[1]):
			best_d = dd
			best = int(dog[0])

	return best


# Wolves in a snowfall (animals_in_weather_design.md 9, lesson 5): in animals.json weather.wolf_snow_from (0.3) snow or more the pack walks
# and trots wolf_snow.speed_x (0.6) as fast and prowls wolf_snow.roam_x (0.5) as far; the chase is unchanged. 1 otherwise.
func _snow_x(key: String) -> float:
	var r: Dictionary = host._wx_rules()

	if not host._wx_on() or float(host._wx.get("snow", 0.0)) < float(r.get("wolf_snow_from", 0.3)):
		return 1.0

	return float((r.get("wolf_snow", {}) as Dictionary).get(key, 0.6 if key == "speed_x" else 0.5))


func _walk(m: Dictionary, goal: Vector3, speed: float, dt: float, infos: Array) -> bool:
	var host_blocked: Callable = host.ice_blocked(host.blocked, host.ice_mass("wolf")) if host.ice_on() and not is_nan(host.ice_mass("wolf")) else host.blocked   # ice that holds a wolf is ground (animals_on_ice_server.md)
	var ground: Callable = host.ice_ground(host.ground_height, host.ice_mass("wolf")) if host.ice_on() and not is_nan(host.ice_mass("wolf")) else host.ground_height
	var me = self
	var shy: Callable = func(x, z): return (host_blocked.is_valid() and bool(host_blocked.call(x, z))) or me.lit(x, z, infos)
	host.plan(m, goal)   # where it is going: sent with its row (protocol 168, rows_near)
	var r: Dictionary = host.walk_step(m["pos"], goal, speed, dt, ground, shy, 0.5, m["heading"], host.crossing)
	m["moving"] = bool(r["moved"])

	if r["moved"]:
		var was: Vector3 = m["pos"]
		m["pos"] = r["pos"]
		m["heading"] = r["heading"]
		host.bend_plan(m, was, dt)   # going round something: its row's plan is the way it goes (protocol 168, step 2)

		if host.keep_off_players(m, was, infos) and m["pos"] == was:
			m["moving"] = false   # up against the player: it stands there and bites, not running on the spot (Dave 23 Nov 2026)

		_trap_pass(m, was)

	return bool(r["arrived"])


# A pack wolf's step past a player's set trap (traps.json lists the wolf in every pit): the main animal loop skips pack members, so the
# pack brain asks the traps itself (server_traps.on_pass, as ServerAnimals' tick does for every other walker). A wolf the trap takes
# leaves its pack: a pit's stakes killed it (its death left the pack already), or it is held, and then it is an ordinary held animal that
# the main loop steps (_step_held: it paces in the hole, dies there at held_max_s), never walked out of the hole by the pack brain.
func _trap_pass(m: Dictionary, was: Vector3) -> void:
	var id: int = int(m.get("id", 0))

	if not host.snare_pass.is_valid() or not host.animals.has(id) or m["pos"] == was:
		return

	host.snare_pass.call(id, str(m["sp"]), was, m["pos"])

	if host.animals.has(id) and m.has("held") and m.has("pack"):
		on_death(id, int(m["pack"]))   # gone from the pack (the pack backs off, an emptied den cell rests) as a killed wolf is
		m.erase("pack")
		m["moving"] = false


func _prowl(pack: Dictionary, members: Array, c: Vector3, dt: float, infos: Array) -> void:
	var w: Dictionary = cfgw()
	var def: Dictionary = host.species_def("wolf")

	# Notice: the nearest player as the leader perceives them (wind, crouch, cover) within notice_m starts a stalk.
	var lead: Dictionary = members[0]
	var best: Dictionary = {}
	var best_d: float = float(w.get("notice_m", 35.0))
	var calm: bool = true

	for info in infos:
		if pack["ignore"].has(info["peer"]) and float(pack["ignore"][info["peer"]]) > _clock:
			continue

		if in_town(info["pos"]):
			continue   # the town keep-out: a player in town is not stalked

		var heard: float = float(heard_of.call(int(info["peer"]))) if heard_of.is_valid() else 0.0
		var pi: int = host.player_index_at(info["pos"])   # their Stealth and cover (server_animals._sense_factor)

		for m in members:
			var d: float = Vector2(info["pos"].x - m["pos"].x, info["pos"].z - m["pos"].z).length()
			var seen: float = d / host._sense_factor(m, def, info["pos"], d, int(info.get("stance", 0)), 1.0, heard, pi) / (1.0 + boldness(pack, info["pos"]) * float(w.get("den_notice_gain", 1.0)))
			calm = calm and seen > float(w.get("notice_m", 35.0)) * 2.0

			if seen < best_d:
				best_d = seen
				best = info

	if not best.is_empty():
		pack["phase"] = "stalk"
		pack["target"] = int(best["peer"])
		pack["stalk_s"] = host.rng.randf_range(float(w.get("stalk_s", [10.0, 20.0])[0]), float(w.get("stalk_s", [10.0, 20.0])[1]))   # luck-exempt: how long a pack shadows a player
		pack["angle"] = host.rng.randf() * TAU   # luck-exempt: which side a pack circles from
		_say_to(int(best["peer"]), str(w.get("say_watched", "Something is watching you from the trees.")))
		_event("growl", c)

		for m2 in members:
			m2["play"] = 0.0

		if not pack["joined"] and host.rng.randf() < float(w.get("howl_chance", 0.5)):   # luck-exempt: whether the pack howls
			_howl(pack, c, int(best["peer"]))

		return

	# Calm and unaware by day: they roll in the grass and play like dogs (a quiet, downwind watcher can see it).
	var daytime: bool = not is_day.is_valid() or bool(is_day.call())

	if calm and daytime:
		var playing: bool = false

		for m3 in members:
			m3["play"] = float(m3.get("play", 0.0)) - dt
			playing = playing or float(m3["play"]) > 0.0

		if not playing and pack["timer"] <= 0.0 and host.rng.randf() < float(w.get("play_chance", 0.3)):   # luck-exempt: whether an unaware pack plays
			for k in members.size():
				members[k]["play"] = host.rng.randf_range(8.0, 15.0)   # luck-exempt: how long they play
				members[k]["play_kind"] = ROLL if k % 2 == 0 else PLAY
				members[k]["moving"] = false

		if playing:
			return

	# Wander the home area; at dawn and dusk, near the water the prey drink at (animals_at_water_server.md).
	var water: Vector3 = host.wolf_wait_point(pack["home"])
	var centre: Vector3 = pack["home"] if water == Vector3.INF else water
	var roam: float = float(w.get("prowl_m", 40.0)) * _snow_x("roam_x") if water == Vector3.INF else float(host._drink_cfg().get("wolf_ring_m", 12.0))

	for m in members:
		if pack["timer"] <= 0.0 or m["pos"].distance_to(m["target"]) < 1.0:
			var angle: float = host.rng.randf() * TAU   # luck-exempt: where a wolf prowls
			m["target"] = centre + Vector3(cos(angle), 0.0, sin(angle)) * host.rng.randf_range(2.0, roam)   # luck-exempt: as above

		_walk(m, m["target"], float(def.get("walk_mps", 2.0)) * _snow_x("speed_x"), dt, infos)

	if pack["timer"] <= 0.0:
		pack["timer"] = host.rng.randf_range(8.0, 20.0)   # luck-exempt: how long between prowl legs


func _stalk(pack: Dictionary, members: Array, c: Vector3, dt: float, infos: Array) -> void:
	var w: Dictionary = cfgw()
	var def: Dictionary = host.species_def("wolf")
	var info: Dictionary = _info_of(infos, int(pack["target"]))

	if not info.is_empty() and in_town(info["pos"]):
		pack["ignore"][int(pack["target"])] = _clock + float(w.get("town_ignore_s", 30.0))   # not watched again at each step over the line
		pack["phase"] = "prowl"
		pack["target"] = -1
		return

	if info.is_empty() or Vector2(info["pos"].x - c.x, info["pos"].z - c.z).length() > float(w.get("lose_m", 120.0)):
		pack["phase"] = "prowl"
		pack["target"] = -1
		return

	var p: Vector3 = info["pos"]
	var fire: Vector3 = Vector3.INF
	var fire_d: float = 1.0e9

	for f in _fire_cache:
		var d: float = Vector2(f.x - p.x, f.z - p.z).length()

		if d < _fire_m(f) + 3.0 and d < fire_d:
			fire_d = d
			fire = f

	var stalk_m: float = host.fog_stalk_m(float(w.get("stalk_m", 25.0)), p)   # closer in fog, to half the visibility (animals_in_fog_server.md 4.3)

	if fire != Vector3.INF:
		# Circle just outside the firelight, visible at its edge: each wolf on its own bearing, drifting round the fire.
		pack["angle"] += dt * float(w.get("circle_rad_s", 0.12))
		var ring: float = _fire_m(fire) + float(w.get("circle_gap_m", 1.5))

		for k in members.size():
			var ang: float = pack["angle"] + TAU * float(k) / float(members.size())
			var goal: Vector3 = fire + Vector3(cos(ang), 0.0, sin(ang)) * ring
			_walk(members[k], goal, float(def.get("trot_mps", 5.0)) * _snow_x("speed_x"), dt, infos)

		return   # while someone sits in firelight the pack never attacks

	# Shadow the player at stalk_m: close in when farther, hold when near (torch light keeps them out of the shadows' way).
	for k in members.size():
		var m: Dictionary = members[k]
		var ang2: float = pack["angle"] + TAU * float(k) / float(members.size())
		var goal2: Vector3 = p + Vector3(cos(ang2), 0.0, sin(ang2)) * stalk_m
		var d: float = Vector2(m["pos"].x - goal2.x, m["pos"].z - goal2.z).length()

		if d > 2.0:
			_walk(m, goal2, float(def.get("trot_mps", 5.0)) * _snow_x("speed_x"), dt, infos)
		else:
			m["moving"] = false
			m["heading"] = atan2(p.z - m["pos"].z, p.x - m["pos"].x)

	pack["stalk_s"] -= dt

	if pack["stalk_s"] > 0.0:
		return

	# Decide. Attack only a lone player who is hurt, carries raw meat, or was maimed already and is still here.
	var target: int = int(pack["target"])
	var others: int = 0

	for o in infos:
		if int(o["peer"]) != target and Vector2(o["pos"].x - p.x, o["pos"].z - p.z).length() <= float(w.get("group_m", 10.0)):
			others += 1

	var maimed: bool = pack["maimed"].has(target)
	var bold: float = boldness(pack, p)
	var meaty: bool = wants_meat(pack, info)
	var starving: bool = float(pack["hunger"]) >= float(w.get("starving_at", 0.9))
	var hurt_weak: bool = float(info.get("hp", 1.0)) < float(w.get("weak_hp", 0.6)) + bold * float(w.get("den_weak_gain", 0.5)) or maimed
	var weak: bool = hurt_weak or meaty or starving
	var armed: bool = bool(info.get("spear", false)) and float(info.get("hp", 1.0)) >= float(w.get("spear_ignore_hp", 0.3)) and not maimed and bold < float(w.get("den_spear_bold", 0.7))
	var torch: bool = bool(info.get("torch", false)) and not maimed

	if others > 0 or armed or torch or pack["hurt"] or not weak:
		pack["ignore"][target] = _clock + float(w.get("ignore_s", 180.0))
		pack["phase"] = "prowl"
		pack["target"] = -1
		pack["timer"] = 0.0
		return

	pack["phase"] = "rush"
	pack["sprint"] = 0.0
	pack["bite"] = {}
	pack.erase("ring")   # each rush takes its ring places afresh (_ring_turns)
	pack.erase("turn")
	pack["meat_hits"] = 0
	pack["for_meat"] = meaty and not hurt_weak and not starving   # only after the meat: dropping it ends the attack
	_say_to(target, str(w.get("say_rush", "The wolves are coming for you!")))
	_event("growl", c)


func _rush(pack: Dictionary, members: Array, c: Vector3, dt: float, infos: Array) -> void:
	var w: Dictionary = cfgw()
	var def: Dictionary = host.species_def("wolf")
	var target: int = int(pack["target"])
	var info: Dictionary = _info_of(infos, target)

	if info.is_empty():
		pack["phase"] = "prowl"
		return

	var p: Vector3 = info["pos"]
	var others: int = 0

	for o in infos:
		if int(o["peer"]) != target and Vector2(o["pos"].x - p.x, o["pos"].z - p.z).length() <= float(w.get("group_m", 10.0)):
			others += 1

	var lit_target: bool = lit(p.x, p.z, infos)
	var low: bool = false

	for m in members:
		low = low or float(m["hp"]) < float(def.get("health", 30.0)) * float(w.get("flee_hp_share", 0.4))

	if others > 0 or pack["hurt"] or low or lit_target or in_town(p):
		_retreat(pack, members, c, p, float(w.get("hurt_retreat_s", 45.0)), false)
		return

	# The player dropped the meat (or lost it): a pack that only came for the meat lets go.
	if bool(pack["for_meat"]) and not wants_meat(pack, info) and not pack["maimed"].has(target):
		pack["ignore"][target] = _clock + float(w.get("ignore_s", 180.0))
		_retreat(pack, members, c, p, float(w.get("hurt_retreat_s", 45.0)), false)
		return

	pack["sprint"] += dt
	var speed: float = float(def.get("sprint_mps", 10.5)) if pack["sprint"] <= float(def.get("sprint_s", 5.0)) else float(def.get("chase_mps", 7.0))
	_ring_turns(pack, members, p, dt)

	for m in members:
		var id: int = int(m["id"])
		pack["bite"][id] = float(pack["bite"].get(id, 0.0)) - dt

		if not _ring_step(pack, m, p, speed, dt, infos) or not (pack["ids"] as Array).has(id):
			continue   # circling, winding up or backing off: no bite this step; nor from one its lunge took into a pit trap (held or killed: on_death took it out of the pack)

		if Vector2(m["pos"].x - p.x, m["pos"].z - p.z).length() <= float(w.get("lunge_reach_m", 2.0)) and absf(m["pos"].y - p.y) < 3.0 and float(pack["bite"][id]) <= 0.0 and hurt_player.is_valid() and not host.blow_blocked(m["pos"], p):   # a ring lunge comes right in (robots 23 Nov 2026: biting from 3 m it was drawn just outside a spear's 3 m), never through a wall
			pack["bite"][id] = float(w.get("bite_every_s", 1.0))
			pack["turn"][id] = {"step": "recover", "t": 0.0}   # one bite a lunge, a moment standing in reach (the opening), then back to its place
			var result: String = str(hurt_player.call(target, float(w.get("bite", 8.0)) * host.level_x(m, "damage"), pack["maimed"].has(target), "wolves", m["pos"]))   # a higher-level wolf bites harder

			# Meat is the prize: a few bites in, the pack tears it out of the pack and runs (never in a fire's or torch's light).
			if result == "hurt" and bool(pack["for_meat"]) and not lit_target and take_meat.is_valid():
				pack["meat_hits"] = int(pack["meat_hits"]) + 1

				if int(pack["meat_hits"]) >= int(w.get("steal_bites", 3)) and int(take_meat.call(target)) > 0:
					pack["hunger"] = 0.0
					pack["ignore"][target] = _clock + float(w.get("stolen_ignore_s", 900.0))
					_say_to(target, str(w.get("say_stolen", "The wolves tear your meat away and run off with it.")))
					_retreat(pack, members, c, p, float(w.get("hurt_retreat_s", 45.0)), false)
					return

			if result == "maimed":
				pack["maimed"][target] = true
				_retreat(pack, members, c, p, float(w.get("retreat_s", 300.0)), true)
				return

			if result == "dead":
				pack["maimed"].erase(target)
				_retreat(pack, members, c, p, float(w.get("hurt_retreat_s", 45.0)), false)
				return


# The battle ring (Dave 23 Nov 2026: animals "so robotic", "not actually acting like animals"; RESEARCH_2026-11-23.md 7 and 9): in a rush each
# wolf keeps a place on a ring ring_m round the player, from the side it came, the places spread evenly and drifting round. Only
# lunge_at_once wolves attack at a time (one more for every extra_lunge_per in the pack): one is given a turn, stands and winds up (windup_s,
# the crouch you can read), lunges in for one bite (lunge_s at most), stands in reach recover_s (the opening to hit it), and backs off to
# its place (back_s); then the one that waited longest goes. The others circle and watch.
func _ring_turns(pack: Dictionary, members: Array, p: Vector3, dt: float) -> void:
	var w: Dictionary = cfgw()

	if not pack.has("ring") or not pack.has("turn"):
		pack["ring"] = {}
		pack["turn"] = {}
		pack["ring_dir"] = 1.0 if int(pack["id"]) % 2 == 0 else -1.0

	var ring: Dictionary = pack["ring"]
	var fresh: bool = false

	for m in members:
		if not ring.has(int(m["id"])):
			ring[int(m["id"])] = atan2(m["pos"].z - p.z, m["pos"].x - p.x)   # from the side it came (then spread evenly in that order)
			fresh = true

	if fresh:   # spread evenly in the order they stand round the player
		var order: Array = members.map(func(m): return int(m["id"]))
		order.sort_custom(func(x, y): return float(ring[x]) < float(ring[y]))
		var first: float = float(ring[order[0]])

		for k in order.size():
			ring[order[k]] = first + TAU * float(k) / float(order.size())

	for id in ring.keys():
		ring[id] = float(ring[id]) + float(pack["ring_dir"]) * float(w.get("ring_rad_s", 0.25)) * dt

	var turn: Dictionary = pack["turn"]

	for id in turn.keys():
		if not members.any(func(m): return int(m["id"]) == int(id)):
			turn.erase(id)

	if turn.size() >= mini(int(w.get("lunge_at_once", 1)) + int(members.size() / maxf(float(w.get("extra_lunge_per", 6)), 1.0)), members.size()):
		return

	var best: Dictionary = {}
	var best_wait: float = -1.0

	for m in members:
		var near_ring: bool = Vector2(m["pos"].x - p.x, m["pos"].z - p.z).length() <= float(w.get("ring_m", 6.0)) + 3.0
		var waited: float = _clock - float(m.get("turn_ended", -1000.0))

		if not turn.has(int(m["id"])) and near_ring and waited >= float(w.get("turn_gap_s", 1.5)) and waited > best_wait:
			best_wait = waited
			best = m

	if not best.is_empty():
		turn[int(best["id"])] = {"step": "windup", "t": 0.0}


# One wolf's step in the ring; true when it is lunging and may bite now.
func _ring_step(pack: Dictionary, m: Dictionary, p: Vector3, speed: float, dt: float, infos: Array) -> bool:
	var w: Dictionary = cfgw()
	var def: Dictionary = host.species_def("wolf")
	var id: int = int(m["id"])
	var place: Vector3 = p + Vector3(cos(float(pack["ring"][id])), 0.0, sin(float(pack["ring"][id]))) * float(w.get("ring_m", 6.0))
	var face: float = atan2(p.z - m["pos"].z, p.x - m["pos"].x)
	var t: Dictionary = pack["turn"].get(id, {})
	m["lunge"] = false

	if t.is_empty():   # circle: run to its place while far, trot round once there, always facing in when it stops
		var far: bool = Vector2(m["pos"].x - place.x, m["pos"].z - place.z).length() > 4.0
		_walk(m, place, speed if far else float(def.get("trot_mps", 5.0)) * _snow_x("speed_x"), dt, infos)

		if not bool(m.get("moving", false)):
			m["heading"] = face

		return false

	t["t"] = float(t["t"]) + dt

	if str(t["step"]) == "windup":   # stands, crouched and facing the player: the tell
		m["moving"] = false
		m["heading"] = face

		if float(t["t"]) < float(w.get("windup_s", 0.6)):
			return false

		t = {"step": "lunge", "t": 0.0}   # wound up: the lunge starts this same step (state 7 at once, no step of lag)
		pack["turn"][id] = t

	if str(t["step"]) == "lunge":
		m["lunge"] = true
		_walk(m, p, float(def.get("sprint_mps", 10.5)), dt, infos)

		if float(t["t"]) >= float(w.get("lunge_s", 1.5)):
			pack["turn"][id] = {"step": "back", "t": 0.0}

		return true

	if str(t["step"]) == "recover":   # after its bite it stands in reach, facing in, for recover_s: the opening to hit it (robots 23 Nov 2026: near only for the lunge)
		m["moving"] = false
		m["heading"] = face

		if float(t["t"]) >= float(w.get("recover_s", 0.9)):
			pack["turn"][id] = {"step": "back", "t": 0.0}

		return false

	_walk(m, place, float(def.get("trot_mps", 5.0)) * _snow_x("speed_x"), dt, infos)   # backing off to its place

	if float(t["t"]) >= float(w.get("back_s", 1.2)):
		pack["turn"].erase(id)
		m["turn_ended"] = _clock

	return false


# Whether any player stands within `reach` metres of `at` (flat distance).
func _player_within(at: Vector3, infos: Array, reach: float) -> bool:
	for info in infos:
		if _flat(info["pos"], at) <= reach:
			return true

	return false


# Back off away from the victim; `wait` is how long before the pack may come back (a maimed player is remembered).
func _retreat(pack: Dictionary, members: Array, c: Vector3, from: Vector3, wait_s: float, keep_target: bool) -> void:
	var w: Dictionary = cfgw()
	var away: Vector2 = Vector2(c.x - from.x, c.z - from.z)
	away = away.normalized() if away.length() > 0.1 else Vector2.RIGHT
	pack["point"] = c + Vector3(away.x, 0.0, away.y) * float(w.get("retreat_m", 120.0))
	pack["phase"] = "wait"
	pack["timer"] = wait_s
	pack["hurt"] = false
	pack.erase("ring")   # a fresh ring, from where they stand, when they come back
	pack.erase("turn")

	for m in members:
		m["lunge"] = false

	if not keep_target:
		pack["target"] = -1


func _wait(pack: Dictionary, members: Array, c: Vector3, dt: float, infos: Array) -> void:
	var w: Dictionary = cfgw()
	var def: Dictionary = host.species_def("wolf")

	for k in members.size():
		var m: Dictionary = members[k]
		var spot: Vector3 = pack["point"] + Vector3(cos(float(k)), 0.0, sin(float(k))) * 5.0

		if Vector2(m["pos"].x - spot.x, m["pos"].z - spot.z).length() > 3.0:
			# Backing off with a player close behind, a wolf lopes away faster than the player runs (lope_mps, ANIMAL_SCENARIOS.md gap 1);
			# with nobody near it trots. Deep snow slows both (speed_x, as for the rest of the pack).
			var lope: float = float(def.get("lope_mps", def.get("trot_mps", 5.0))) if _player_within(m["pos"], infos, float(def.get("safe_m", 60.0))) else float(def.get("trot_mps", 5.0))
			_walk(m, spot, lope * _snow_x("speed_x"), dt, infos)
		else:
			m["moving"] = false

	if pack["timer"] > 0.0:
		return

	var target: int = int(pack["target"])
	var info: Dictionary = _info_of(infos, target)

	if target < 0 or info.is_empty() or Vector2(info["pos"].x - c.x, info["pos"].z - c.z).length() > float(w.get("return_m", 250.0)) or in_town(info["pos"]):
		pack["maimed"].erase(target)
		pack["phase"] = "prowl"
		pack["target"] = -1
		pack["home"] = c
		return

	# The player is still around: the pack comes back for the kill.
	pack["phase"] = "rush"
	pack["sprint"] = 0.0
	pack["bite"] = {}
	pack.erase("ring")   # each rush takes its ring places afresh (_ring_turns)
	pack.erase("turn")
	_say_to(target, str(w.get("say_return", "The wolves are back.")))


func _feed(pack: Dictionary, members: Array, c: Vector3, dt: float, infos: Array) -> void:
	var def: Dictionary = host.species_def("wolf")
	var prey_id: int = int(pack["prey"])

	if prey_id != 0 and host.animals.has(prey_id) and in_town(host.animals[prey_id]["pos"]):
		pack["prey"] = 0   # the prey (a deer, a player's dog) went into town: the hunt ends at the keep-out
		pack["phase"] = "prowl"
		pack["home"] = c
		pack["timer"] = 0.0
		return

	if prey_id != 0 and host.animals.has(prey_id) and float(pack["timer"]) <= 0.0 and host.wall_between(c, host.animals[prey_id]["pos"]):
		pack["prey"] = 0   # walled off (a player's dog in its pen) for the whole feed time: the pack gives it up rather than wait at the pen for ever,
		pack["phase"] = "prowl"   # and takes no new prey for another feed time (else it picked the same dog again at once)
		pack["home"] = c
		pack["let_go_until"] = _clock + float(cfgw().get("feed_s", 60.0))
		return

	if prey_id != 0 and host.animals.has(prey_id) and (host.animals[prey_id].has("held") or host.animals[prey_id].has("hob")):
		pack["prey"] = 0   # its prey fell into a player's pit or net on the way (their catch), or was tied (tamed): the pack lets it be
		pack["phase"] = "prowl"
		pack["home"] = c
		pack["timer"] = 0.0
		return

	if prey_id != 0 and host.animals.has(prey_id):
		var prey: Dictionary = host.animals[prey_id]

		for m in members:
			_walk(m, prey["pos"], float(def.get("sprint_mps", 10.5)), dt, infos)

		members = members.filter(func(m): return (pack["ids"] as Array).has(int(m["id"])))   # one taken by a pit trap on the way is no longer the pack's

		if members.is_empty():
			return

		if Vector2(members[0]["pos"].x - prey["pos"].x, members[0]["pos"].z - prey["pos"].z).length() <= float(cfgw().get("reach_m", 3.0)) and not host.wall_between(members[0]["pos"], prey["pos"]):   # never through a wall or a shut gate (a dog in its pen)
			if prey.has("companion_id"):
				# A dog fights back and is bitten, a bite every dog_bite_s, through the one damage hook (its death is the companion's death).
				pack["dog_bite_in"] = float(pack.get("dog_bite_in", 0.0)) - dt

				if float(pack["dog_bite_in"]) <= 0.0:
					pack["dog_bite_in"] = float(cfgw().get("dog_bite_s", 1.0))

					if host.damage(prey_id, float(cfgw().get("dog_bite", 25.0)), -1, "bite") or not host.animals.has(prey_id):
						pack["hunger"] = 0.0
						pack["prey"] = 0

				return

			host.animals.erase(prey_id)   # a wolf kill leaves nothing to dress
			pack["hunger"] = 0.0
			pack["prey"] = 0
		return

	for m in members:
		m["moving"] = false

	if pack["timer"] <= 0.0:
		pack["phase"] = "prowl"
		pack["home"] = c
		pack["timer"] = 0.0


# --- natural packs: one home per 2 km x 2 km cell (about 4 sq km), decided by a hash of the cell ---

func _natural(infos: Array) -> void:
	var w: Dictionary = cfgw()
	var cell_m: float = float(w.get("cell_m", 2000.0))
	var ex: Array = w.get("exclude", [0.0, 0.0, 0.0])
	var active: float = float(host.cfg.get("active_radius_m", 200.0))

	if wolf_count() >= int(w.get("max_wolves", 15)):
		return

	for info in infos:
		var p: Vector3 = info["pos"]

		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				var cx: int = int(floor(p.x / cell_m)) + dx
				var cz: int = int(floor(p.z / cell_m)) + dz
				var key: String = "%d,%d" % [cx, cz]
				var rec: Dictionary = cells.get(key, {})

				if int(rec.get("pack", 0)) != 0 and packs.has(int(rec["pack"])):
					continue

				if float(rec.get("dead_until", 0.0)) > _clock:
					continue

				var h: int = hash(key + str(w.get("seed", 7)))   # JSON reads the seed as the float 7.0, so the key is "cx,cz7.0"; kept, since changing it moves every den (design_notes/wolf_den_seed_note.md)
				var home: Vector2 = Vector2((float(cx) + float(absi(h) % 1000) / 1000.0) * cell_m, (float(cz) + float(absi(h / 1000) % 1000) / 1000.0) * cell_m)

				# A wolf cave in the cell is the pack's den (Dave 19 Nov 2026: wolves may den in caves; TileTerrainData.animal_den_species), when its mouth is wolf ground.
				var cave: Vector2 = host.cave_den_in(Rect2(float(cx) * cell_m, float(cz) * cell_m, cell_m, cell_m), "wolf")

				if cave.x != INF and host._habitat_score(host.species_def("wolf"), cave.x, cave.y, p.y) >= 0.0:
					home = cave

				if absi(h / 1000000) % 100 >= int(float(w.get("cell_share", 1.0)) * 100.0):
					_cell_note(key, home, "a cell without a pack (cell_share)")
					continue

				if Vector2(home.x - float(ex[0]), home.y - float(ex[1])).length() < float(ex[2]):
					_cell_note(key, home, "inside the exclude circle")
					continue

				if _den_resting(key):
					_cell_note(key, home, "a killed pack's den, resting")
					continue   # a killed pack's den: its orphans live there, or it rests for respawn_s (saved across restarts)

				var d: float = Vector2(home.x - p.x, home.y - p.z).length()
				var near_m: float = float(host.cfg.get("spawn_min_m", 150.0)) * 0.9

				if d > active or d < near_m:
					_cell_note(key, home, "no player %.0f to %.0f m from the den" % [near_m, active])
					continue

				if _den_blocked(home):
					_cell_note(key, home, "something a player put down stands near the den spot")
					continue

				var score: float = host._habitat_score(host.species_def("wolf"), home.x, home.y, p.y)

				if score < 0.0:
					_cell_note(key, home, "the den spot is not wolf ground (too steep, by water, or too high)")
					continue

				var pid: int = spawn_pack(home.x, home.y)
				cells[key] = {"pack": pid, "dead_until": 0.0}

				if pid == 0:
					_cell_note(key, home, "the pack could not be placed")

				if pid != 0:
					packs[pid]["key"] = key
					var pups: int = make_pups(pid)
					print("wolves: a wild pack at its den %.0f,%.0f (cell %s), %d wolves, %d pups" % [home.x, home.y, key, _members(packs[pid]).size(), pups])

				return


# Logs once per server run, per cell and reason, why a cell near a player made no pack (with its den), so a check on the PC can find a den.
func _cell_note(key: String, home: Vector2, why: String) -> void:
	var note_key: String = key + "|" + why

	if _cell_notes.has(note_key):
		return

	_cell_notes[note_key] = true
	print("wolves: cell %s den %.0f,%.0f: no pack yet, %s" % [key, home.x, home.y, why])


# --- pups and orphans (docs/design/wolf_packs_and_pups_design.md, Dave 8 Nov 2026 decisions 3 and 4) ---

func _now_s() -> float:
	return float(game_seconds.call()) if game_seconds.is_valid() else 0.0


func pup_cfg() -> Dictionary:
	return cfgw().get("pups", {})


# Late spring to about 3 months on (pups.days, day of the year): pups are at the den.
# `den`: where the pups would be; its own row's day of the year (half a year on across the equator: Weather.day_of_year_at), else the calendar's.
func pup_season(den: Vector3 = Vector3.INF) -> bool:
	var days: Array = pup_cfg().get("days", [60, 150])
	var doy: int = int(floorf(_now_s() / DAY_S)) % 365   # starter-calendar: the fallback with no row

	if den.is_finite() and host.row_of.is_valid():
		doy = WeatherScript.day_of_year_at(_now_s(), int(host.row_of.call(den)), host.equator_row)

	return doy >= int(days[0]) and doy <= int(days[1])


# The pack's pups at its den: natural packs in pup season (forced: tests and admin). Returns how many the pack has.
func make_pups(pid: int, forced: bool = false) -> int:
	if not packs.has(pid) or (not forced and not pup_season(packs[pid]["den"])):
		return 0

	var pack: Dictionary = packs[pid]
	var span: Array = pup_cfg().get("count", [2, 5])
	var n: int = host.rng.randi_range(int(span[0]), int(span[1]))   # luck-exempt: how many pups in a litter

	for k in n:
		var id: int = _spawn_pup(pack["den"], k)

		if id != 0:
			host.animals[id]["pup_of"] = pid
			pack["pups"].append(id)

	return (pack["pups"] as Array).size()


func _spawn_pup(den: Vector3, k: int) -> int:
	var ang: float = TAU * float(k) / 5.0

	if host.no_spawn_at(den.x + cos(ang) * 2.0, den.z + sin(ang) * 2.0):
		return 0   # a den a player has built beside makes no more pups there

	var id: int = host.spawn("wolf", den.x + cos(ang) * 2.0, den.z + sin(ang) * 2.0)

	if id == 0:
		return 0

	var a: Dictionary = host.animals[id]
	a["num"] = int(a["num"]) + int(host.YOUNG_NUM)   # sent as young: the client draws it small
	a["hp"] = float(a["hp"]) * float(pup_cfg().get("hp_x", 0.25))
	a["den_at"] = Vector3(den.x, a["pos"].y, den.z)
	a["young"] = true
	return id


func _live_pups(pack: Dictionary) -> Array:
	var out: Array = []

	for id in pack.get("pups", []):
		if host.animals.has(id) and host.animals[id].has("pup_of"):
			out.append(id)

	return out


func _flat(p: Vector3, q: Vector3) -> float:
	return Vector2(p.x - q.x, p.z - q.z).length()


# A pup (wild or orphan): it keeps within play_m of the den and plays there by day; a player within hide_m who stands or moves sends it
# into the den (HIDDEN: not sent, not hunted); a crouched, still player it lets be.
func step_pup(a: Dictionary, dt: float) -> void:
	var pc: Dictionary = pup_cfg()
	var den: Vector3 = a.get("den_at", a["home"])
	var scared: bool = false

	for info in (player_info.call() if player_info.is_valid() else []):
		if _flat(info["pos"], den) <= float(pc.get("hide_m", 25.0)) and (int(info.get("stance", 0)) == 0 or float(_peer_speed.get(info["peer"], 0.0)) > 0.3):
			scared = true

	if scared:
		a["state"] = host.HIDDEN
		a["pos"] = den
		a["timer"] = 5.0
		a["playing"] = false
		return

	a["timer"] = float(a["timer"]) - dt

	if int(a["state"]) == host.HIDDEN and float(a["timer"]) > 0.0:
		return   # it waits a little before it comes out again

	if float(a["timer"]) <= 0.0:
		var ang: float = host.rng.randf() * TAU   # luck-exempt: where a pup potters
		a["target"] = den + Vector3(cos(ang), 0.0, sin(ang)) * host.rng.randf_range(0.5, float(pc.get("play_m", 8.0)))   # luck-exempt: as above
		a["timer"] = host.rng.randf_range(4.0, 10.0)   # luck-exempt: how long until it moves on
		a["playing"] = (not is_day.is_valid() or bool(is_day.call())) and host.rng.randf() < 0.4   # luck-exempt: whether it plays

	if bool(a.get("playing", false)):
		a["state"] = PLAY
		return

	host.plan(a, a["target"])   # where it is going: sent with its row (protocol 168, rows_near)
	var r: Dictionary = host.walk_step(a["pos"], a["target"], 1.0, dt, host.ground_height, host.blocked, 0.4, a["heading"], host.crossing)

	if r["moved"]:
		a["pos"] = r["pos"]
		a["heading"] = r["heading"]

	a["state"] = host.HOP if r["moved"] else host.GRAZE


# A player near the den while the pups are there: the pack comes home and warns (den_guard).
func _guard_check(pack: Dictionary, infos: Array) -> void:
	if _live_pups(pack).is_empty():
		return

	for info in infos:
		if _flat(info["pos"], pack["den"]) <= float(pup_cfg().get("guard_m", 40.0)):
			pack["phase"] = "den_guard"
			pack["target"] = int(info["peer"])
			pack["timer"] = float(pup_cfg().get("warn_s", 3.0))
			pack["guard_rush"] = false
			_event("growl", pack["den"])
			_say_to(int(info["peer"]), str(pup_cfg().get("say_warn", "Wolves snarl at you from near their den.")))
			return


# A pup hurt: its pack comes at the one who did it at once.
func pup_hurt(a: Dictionary, peer: int) -> void:
	var pack: Dictionary = packs.get(int(a.get("pup_of", 0)), {})

	if pack.is_empty() or peer < 0:
		return

	pack["phase"] = "den_guard"
	pack["target"] = peer
	pack["timer"] = 0.0
	pack["guard_rush"] = true
	pack["sprint"] = 0.0
	pack["bite"] = {}
	_event("growl", pack["den"])


# Fire keeps everything away from the players (Dave 25 Nov 2026), at the pack's den too: a torch bearer's light holds the pack there as a
# campfire does (it used to be lifted at the den).
func fire_lit(x: float, z: float) -> bool:
	for f in _fire_cache:
		if Vector2(f.x - x, f.z - z).length() < _fire_m(f):
			return true

	return false


func _walk_den(m: Dictionary, goal: Vector3, speed: float, dt: float, infos: Array) -> void:
	var host_blocked: Callable = host.ice_blocked(host.blocked, host.ice_mass("wolf")) if host.ice_on() and not is_nan(host.ice_mass("wolf")) else host.blocked
	var ground: Callable = host.ice_ground(host.ground_height, host.ice_mass("wolf")) if host.ice_on() and not is_nan(host.ice_mass("wolf")) else host.ground_height
	var me = self
	var shy: Callable = func(x, z): return (host_blocked.is_valid() and bool(host_blocked.call(x, z))) or me.fire_lit(x, z)
	host.plan(m, goal)   # where it is going: sent with its row (protocol 168, rows_near)
	var r: Dictionary = host.walk_step(m["pos"], goal, speed, dt, ground, shy, 0.5, m["heading"], host.crossing)
	m["moving"] = bool(r["moved"])

	if r["moved"]:
		var was: Vector3 = m["pos"]
		m["pos"] = r["pos"]
		m["heading"] = r["heading"]
		host.bend_plan(m, was, dt)   # going round something: its row's plan is the way it goes (protocol 168, step 2)

		if host.keep_off_players(m, was, infos) and m["pos"] == was:
			m["moving"] = false   # up against the player: it stands there and bites, not running on the spot (Dave 23 Nov 2026)

		_trap_pass(m, was)   # a guard rushing at a player crosses a pit cover as any wolf does


# The den guard: the pack stands between the den and the player for warn_s (circling, growling); a player who backs out past guard_m
# ends it; one still within rush_m after the warning is rushed. A torch or a campfire by the player, and a second player, hold it (Dave 25 Nov 2026).
func _den_guard(pack: Dictionary, members: Array, c: Vector3, dt: float, infos: Array) -> void:
	var w: Dictionary = cfgw()
	var pc: Dictionary = pup_cfg()
	var def: Dictionary = host.species_def("wolf")
	var target: int = int(pack["target"])
	var info: Dictionary = _info_of(infos, target)
	var den: Vector3 = pack["den"]

	if info.is_empty() or _live_pups(pack).is_empty():
		_end_guard(pack)
		return

	var p: Vector3 = info["pos"]
	var d: float = _flat(p, den)

	if d > float(pc.get("guard_m", 40.0)) + 5.0:
		_end_guard(pack)   # backed off: it is over
		return

	var others: int = 0

	for o in infos:
		if int(o["peer"]) != target and _flat(o["pos"], p) <= float(w.get("group_m", 10.0)):
			others += 1

	var low: bool = false

	for m in members:
		low = low or float(m["hp"]) < float(def.get("health", 30.0)) * float(w.get("flee_hp_share", 0.4))

	var held: bool = fire_lit(p.x, p.z)

	if others > 0 or low:
		pack["guard_rush"] = false
		_retreat(pack, members, c, p, float(w.get("hurt_retreat_s", 45.0)), false)
		return

	if not bool(pack.get("guard_rush", false)):
		var toward: Vector2 = Vector2(p.x - den.x, p.z - den.z).normalized()
		var side: Vector2 = Vector2(-toward.y, toward.x)

		for k in members.size():
			var spot: Vector2 = Vector2(den.x, den.z) + toward * minf(d * 0.5, 10.0) + side * (float(k) - float(members.size() - 1) * 0.5) * 2.5
			var m: Dictionary = members[k]

			if _flat(m["pos"], Vector3(spot.x, 0.0, spot.y)) > 1.0:
				_walk_den(m, Vector3(spot.x, m["pos"].y, spot.y), float(def.get("sprint_mps", 10.5)), dt, infos)
			else:
				m["moving"] = false
				m["heading"] = atan2(p.z - m["pos"].z, p.x - m["pos"].x)

		if float(pack["timer"]) <= 0.0 and d <= float(pc.get("rush_m", 25.0)) and not held:
			pack["guard_rush"] = true
			pack["sprint"] = 0.0
			pack["bite"] = {}
			_say_to(target, str(w.get("say_rush", "The wolves are coming for you!")))
			_event("growl", c)

		return

	if held or d > float(pc.get("rush_m", 25.0)) + 10.0:
		pack["guard_rush"] = false   # beside a campfire, or well back: it goes back to warning
		pack["timer"] = float(pc.get("warn_s", 3.0))
		return

	pack["sprint"] = float(pack.get("sprint", 0.0)) + dt
	var speed: float = float(def.get("sprint_mps", 10.5)) if float(pack["sprint"]) <= float(def.get("sprint_s", 5.0)) else float(def.get("chase_mps", 7.0))

	for m in members:
		_walk_den(m, p, speed, dt, infos)
		var id: int = int(m["id"])

		if not (pack["ids"] as Array).has(id):
			continue   # the rush took it into a pit trap (held or killed): no bite from the hole

		pack["bite"][id] = float(pack["bite"].get(id, 0.0)) - dt

		if _flat(m["pos"], p) <= float(w.get("reach_m", 3.0)) and absf(m["pos"].y - p.y) < 3.0 and float(pack["bite"][id]) <= 0.0 and hurt_player.is_valid() and not host.blow_blocked(m["pos"], p):   # never through a wall
			pack["bite"][id] = float(w.get("bite_every_s", 1.0))
			var result: String = str(hurt_player.call(target, float(w.get("bite", 8.0)) * host.level_x(m, "damage"), pack["maimed"].has(target), "wolves", m["pos"]))

			if result == "maimed" or result == "dead":
				if result == "maimed":
					pack["maimed"][target] = true

				pack["guard_rush"] = false
				_retreat(pack, members, c, p, float(w.get("hurt_retreat_s", 45.0)), false)
				return


func _end_guard(pack: Dictionary) -> void:
	pack["phase"] = "prowl"
	pack["target"] = -1
	pack["guard_rush"] = false
	pack["timer"] = 0.0


# The last adult of a pack died: its pups at the den are orphans (decision 3: only a killed pack leaves orphans). The den stays empty of
# packs while they live; with no pups it rests for respawn_s. Both are saved.
func _orphan(pack: Dictionary) -> void:
	var key: String = str(pack.get("key", ""))
	var pups: Array = _live_pups(pack)

	if pups.is_empty():
		dens[key] = {"rest_until_s": _now_s() + float(cfgw().get("respawn_s", 7200.0)) * GAME_PER_REAL}
		_dens_dirty = true
		return

	var den: Vector3 = host.animals[pups[0]].get("den_at", pack["den"])
	dens[key] = {"rest_until_s": 0.0, "orphan": {"den": [den.x, den.y, den.z], "pups": pups.size(), "since_s": _now_s(), "trust": {}}}

	for id in pups:
		host.animals[id].erase("pup_of")
		host.animals[id]["orphan"] = key

	_dens_dirty = true


func orphan_of(a: Dictionary) -> Dictionary:
	return dens.get(str(a.get("orphan", "")), {}).get("orphan", {})


func _den_resting(key: String) -> bool:
	var rec: Dictionary = dens.get(key, {})

	if rec.is_empty():
		return false

	if rec.has("orphan"):
		var o: Dictionary = rec["orphan"]

		if _now_s() < float(o["since_s"]) + float(cfgw().get("orphan_days", 5.0)) * DAY_S and int(o["pups"]) > 0:
			return true

		_end_orphans(key)
		return true

	return _now_s() < float(rec.get("rest_until_s", 0.0))


# The orphans of a den are gone (all taken or lost, or orphan_days passed): the den rests for respawn_s.
func _end_orphans(key: String) -> void:
	for id in host.animals.keys():
		if str(host.animals[id].get("orphan", "")) == key:
			host.animals.erase(id)

	dens[key] = {"rest_until_s": _now_s() + float(cfgw().get("respawn_s", 7200.0)) * GAME_PER_REAL}
	_dens_dirty = true


# One orphan fewer: tamed (taken) or killed (lost).
func orphan_gone(a: Dictionary) -> void:
	var key: String = str(a.get("orphan", ""))
	var o: Dictionary = orphan_of(a)
	a.erase("orphan")

	if o.is_empty():
		return

	o["pups"] = int(o["pups"]) - 1
	_dens_dirty = true

	if int(o["pups"]) <= 0:
		_end_orphans(key)


var _orphan_acc: float = 99.0


# Once a second: orphans past orphan_days are gone; a player near an orphans' den finds them there (made again from the record); dirty dens
# are saved.
func _tend_orphans(infos: Array, delta: float) -> void:
	_orphan_acc += delta

	if _orphan_acc < 1.0:
		return

	_orphan_acc = 0.0
	var active: float = float(host.cfg.get("active_radius_m", 200.0))

	for key in dens.keys():
		if not dens.has(key) or not dens[key].has("orphan"):
			continue

		var o: Dictionary = dens[key]["orphan"]

		if _now_s() >= float(o["since_s"]) + float(cfgw().get("orphan_days", 5.0)) * DAY_S:
			_end_orphans(key)
			continue

		var den: Vector3 = Vector3(float(o["den"][0]), float(o["den"][1]), float(o["den"][2]))
		var near: bool = false

		for info in infos:
			near = near or _flat(info["pos"], den) <= active

		if not near:
			continue

		var live: int = 0

		for id in host.animals:
			live += 1 if str(host.animals[id].get("orphan", "")) == key else 0

		for k in range(live, int(o["pups"])):
			var id: int = _spawn_pup(den, k)

			if id != 0:
				host.animals[id]["orphan"] = key

	if _dens_dirty:
		save_dens()


func save_dens() -> void:
	_dens_dirty = false

	if store_dir != "":
		ItemsScript._write_file(store_dir + "/" + DENS_FILE, JSON.stringify({"version": 1, "dens": dens}, "\t"))


func load_dens() -> void:
	if store_dir != "":
		ItemsScript.restore_missing(store_dir + "/" + DENS_FILE)

	if store_dir == "" or not FileAccess.file_exists(store_dir + "/" + DENS_FILE):
		return

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(store_dir + "/" + DENS_FILE))

	if typeof(parsed) == TYPE_DICTIONARY:
		dens = parsed.get("dens", {})


# A player's connection left: its speed marks go (a new connection has a new peer id).
func forget(peer: int) -> void:
	_peer_speed.erase(peer)
	_peer_last.erase(peer)
