# Named beast bounties (docs/TODO.md G16: "Named bears and wolf pack leaders with big rewards, on top of Edda's bounties"; coordinator for
# Dave 22 Dec 2026, "start on the new fun stuff ... you make all decisions for me"). Plan: /mnt/project-files/fun-stuff/G16_NAMED_BEASTS_PLAN.md v2.
#
# A guard (bounties.json <npc>.named) names one beast at a time. The beast is a saved record (trade_state _jobs._named: name, kind, spot), not a
# live animal, because wild animals far from every player are taken off (server_animals despawn_m). When a player comes within wake_m of its spot,
# the beast is made there at a high level (a wolf: a whole pack, the first wolf its leader). A row with "named" is never taken off; far from
# players it freezes as any animal. The player whose blow kills it is owed the pay (saved by character), paid when he asks the guard again.
# After a kill the guard names the next kind (round robin) once rest_days have passed. A beast lost another way (a snare, wolves) wakes again.
# No protocol change: the beast looks like any of its kind. Its name shows over it within 30 m as a share-0 animal_tags row (G16 slice 2a,
# server_taming tags_for). shortcut: a bigger model waits for G10 slice 5 (animal size, a protocol bump).
extends RefCounted

const MineGuardsScript := preload("res://src/stream/server_mine_guards.gd")
const TICK_S := 2.0   # real seconds between looks
const SPOT_TRIES := 12
const COMPASS := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]   # +x east, +z south (server_bandits.gd)

var trade      # ServerTrade: _bounties (bounties.json), _state["_jobs"] (saved in trade_state.json), save(), items, npcs, _game_s(), _clock()
var animals    # ServerAnimals
var rng := RandomNumberGenerator.new()   # luck-exempt: where a named beast's spot is
var _next_s: float = 0.0
var mine_guards = MineGuardsScript.new()   # abandoned mines' guardians (docs/TODO.md G5 slice 2), ticked and told of deaths from here


func cfg(npc_id: String) -> Dictionary:
	return trade._bounties.get(npc_id, {}).get("named", {}) if trade._bounties.get(npc_id, {}) is Dictionary else {}


# The guard's saved record: {"next": the next kind's index, "rest_until": game s} plus, while a beast is named, name/sp/x/z/pay/what/id.
func record(npc_id: String) -> Dictionary:
	var jobs: Dictionary = trade._state.get("_jobs", {})
	var all: Dictionary = jobs.get("_named", {})

	if not all.has(npc_id):
		all[npc_id] = {"next": 0, "rest_until": 0.0}

	jobs["_named"] = all
	trade._state["_jobs"] = jobs
	return all[npc_id]


func _owed() -> Dictionary:
	var jobs: Dictionary = trade._state.get("_jobs", {})
	var owed: Dictionary = jobs.get("_named_owed", {})
	jobs["_named_owed"] = owed
	trade._state["_jobs"] = jobs
	return owed


# Every frame from the server (beside trade.watch_tick); looks every TICK_S.
func tick() -> void:
	var now_s: float = trade._clock()

	if now_s < _next_s or animals == null:
		return

	_next_s = now_s + TICK_S
	mine_guards.trade = trade
	mine_guards.animals = animals
	mine_guards.tick()

	for npc_id in trade._bounties:
		if not cfg(str(npc_id)).is_empty():
			tick_one(str(npc_id))


func tick_one(npc_id: String) -> void:
	var c: Dictionary = cfg(npc_id)
	var rec: Dictionary = record(npc_id)
	var post: Vector3 = trade._post_of(npc_id)

	if not post.is_finite():
		return

	if not rec.has("name"):
		if trade._game_s() >= float(rec.get("rest_until", 0.0)):
			_choose(npc_id, rec, c, post)

		return

	var id: int = int(rec.get("id", 0))

	if id != 0 and animals.animals.has(id) and str(animals.animals[id].get("named", "")) == str(rec["name"]):
		var at: Vector3 = animals.animals[id]["pos"]
		rec["x"] = at.x   # Edda's hint follows it (saved with the next world save)
		rec["z"] = at.z
		return

	rec["id"] = 0   # not alive now (never woken, a restart, a snare, wolves): it wakes at its spot when a player comes near
	var players: Array = animals.player_positions.call() if animals.player_positions.is_valid() else []

	for p in players:
		if Vector2((p as Vector3).x - float(rec["x"]), (p as Vector3).z - float(rec["z"])).length() <= float(c.get("wake_m", 250.0)):
			_wake(rec, c)
			return


# The next kind (round robin) that is about this season, on a dry spot min_m..max_m from the guard.
func _choose(_npc_id: String, rec: Dictionary, c: Dictionary, post: Vector3) -> void:
	var beasts: Array = c.get("beasts", [])
	var season: String = _season(post)

	for k in beasts.size():
		var n: int = posmod(int(rec.get("next", 0)) + k, beasts.size())
		var row: Dictionary = beasts[n]
		var def: Dictionary = animals.species_def(str(row.get("sp", "")))

		if def.is_empty() or (season == "winter" and def.has("winter")):   # a bear asleep in its den, a black bear away: not this winter
			continue

		var spot: Vector3 = _spot(post, c)

		if not spot.is_finite():
			return   # no dry ground found this time: try again next look

		rec["name"] = str(row["name"])
		rec["sp"] = str(row["sp"])
		rec["what"] = str(row.get("what", row["sp"]))
		rec["pay"] = int(row.get("pay", 100))
		rec["x"] = spot.x
		rec["z"] = spot.z
		rec["id"] = 0
		rec["next"] = posmod(n + 1, beasts.size())
		trade.save()
		return


func _spot(post: Vector3, c: Dictionary) -> Vector3:
	var lo: float = float(c.get("min_m", 600.0))
	var hi: float = maxf(float(c.get("max_m", 2500.0)), lo)

	for _try in SPOT_TRIES:
		var angle: float = rng.randf() * TAU   # luck-exempt: where a named beast's spot is (world layout, no player takes part)
		var d: float = rng.randf_range(lo, hi)   # luck-exempt: the same
		var x: float = post.x + cos(angle) * d
		var z: float = post.z + sin(angle) * d
		var wet: bool = animals.water_level.is_valid() and not is_nan(float(animals.water_level.call(x, z)))

		if not wet and not (animals.ground_height.is_valid() and is_nan(float(animals.ground_height.call(x, z)))) and not _blocked(x, z):
			return Vector3(x, 0.0, z)

	return Vector3.INF


# The season at `at` (Weather.season_at: half a year on across the equator), else the game clock's.
func _season(at: Vector3) -> String:
	if animals.season_at.is_valid():
		return str(animals.season_at.call(at))

	return str(animals.season_now.call()) if animals.season_now.is_valid() else "summer"   # starter-calendar: tests and a server with no weather


# No beast within no_spawn_m of anything a player put down (server_animals no_spawn_at); a wolf pack's ring too (4 m round its spot).
func _blocked(x: float, z: float) -> bool:
	for off in [Vector2.ZERO, Vector2(6.0, 0.0), Vector2(-6.0, 0.0), Vector2(0.0, 6.0), Vector2(0.0, -6.0)]:
		if animals.no_spawn_at(x + off.x, z + off.y):
			return true

	return false


# Make the beast at its spot: its level is its place's top level + level_add, its health from its kind's base health.
func _wake(rec: Dictionary, c: Dictionary) -> void:
	var sp: String = str(rec["sp"])
	var x: float = float(rec["x"])
	var z: float = float(rec["z"])
	var id: int = 0

	if _season(Vector3(x, 0.0, z)) == "winter" and animals.species_def(sp).has("winter"):
		return   # a bear sleeps in its den in winter, a black bear is away: it wakes in spring

	if _blocked(x, z):   # a player built near its spot since: it moves to a free spot near by
		var moved: bool = false

		for _try in SPOT_TRIES:
			var angle: float = rng.randf() * TAU   # luck-exempt: where a named beast's spot moves to
			var nx: float = x + cos(angle) * 120.0
			var nz: float = z + sin(angle) * 120.0

			if not _blocked(nx, nz) and not (animals.water_level.is_valid() and not is_nan(float(animals.water_level.call(nx, nz)))):
				x = nx
				z = nz
				rec["x"] = x
				rec["z"] = z
				moved = true
				break

		if not moved:
			return

	if sp == "wolf" and animals.wolves != null:
		var pid: int = int(animals.wolves.spawn_pack(x, z, true))
		var ids: Array = animals.wolves.packs.get(pid, {}).get("ids", []) if pid != 0 else []
		id = int(ids[0]) if not ids.is_empty() else 0   # the pack's first wolf leads it
	else:
		id = animals.spawn(sp, x, z, true)

	if id == 0 or not animals.animals.has(id):
		return

	var a: Dictionary = animals.animals[id]
	a["named"] = str(rec["name"])
	a.erase("starving")
	a["level"] = animals.level_span(x, z).y + int(c.get("level_add", 5))
	a["hp"] = float(animals.species_def(sp).get("health", 5.0)) * animals.level_x(a, "hp")
	rec["id"] = id


# server_animals died: `body` is last_dead (dead_body_of carries "named"). A player's blow: he is owed the pay and the guard rests.
func died(peer: int, body: Dictionary) -> void:
	var name: String = str(body.get("named", ""))

	if name == "":
		return

	if name.begins_with("mine_guard:"):
		mine_guards.trade = trade
		mine_guards.animals = animals
		mine_guards.died(peer, body)   # an abandoned mine's guardian (server_mine_guards.gd)
		return

	for npc_id in trade._bounties:
		var c: Dictionary = cfg(str(npc_id))

		if c.is_empty():
			continue

		var rec: Dictionary = record(str(npc_id))

		if str(rec.get("name", "")) != name:
			continue

		var key: String = str(trade.items._peer_key.get(peer, "")) if peer >= 0 else ""

		if key == "":
			rec["id"] = 0   # no player's kill: it wakes again at its spot
			return

		var owed: Dictionary = _owed()
		var mine: Array = owed.get(key, [])
		mine.append([name, int(rec.get("pay", 100)), str(npc_id)])
		owed[key] = mine

		for field in ["name", "sp", "what", "pay", "x", "z", "id"]:
			rec.erase(field)

		rec["rest_until"] = trade._game_s() + float(c.get("rest_days", 2.0)) * 86400.0
		trade.save()
		trade.items._say(peer, str(c.get("say_killed", "%s is dead. Tell the guard.")) % name)
		return


# "Any named beasts?": owed pay first, else where the beast was seen, else none now.
func ask(peer: int, npc_id: String) -> Array:
	var c: Dictionary = cfg(npc_id)
	var key: String = str(trade.items._peer_key.get(peer, ""))

	if c.is_empty() or key == "":
		return ["No."]

	var owed: Dictionary = _owed()
	var lines: Array = []

	for row in owed.get(key, []):
		if str(row[2]) != npc_id:
			continue

		trade.items.add_coins(peer, int(row[1]), "trade")
		trade.items.add_rep(peer, npc_id, int(c.get("rep", 3)))
		trade.items._goal_event(peer, str(c.get("event", "named_beast")))
		lines.append(str(c.get("say_paid", "%s is dead. Here is %s.")) % [str(row[0]), trade.items._coin_words(int(row[1]))])

	if not lines.is_empty():
		owed[key] = (owed[key] as Array).filter(func(row): return str(row[2]) != npc_id)

		if (owed[key] as Array).is_empty():
			owed.erase(key)

		trade.save()
		return lines

	var rec: Dictionary = record(npc_id)
	var post: Vector3 = trade._post_of(npc_id)

	if not rec.has("name") or not post.is_finite():
		return [str(c.get("say_none", "No beast worth a name now. Come back in a day or two."))]

	var dir: Vector2 = Vector2(float(rec["x"]) - post.x, float(rec["z"]) - post.z)
	var way: String = COMPASS[posmod(int(round(atan2(dir.y, dir.x) / (PI / 4.0))), 8)]
	var metres: int = maxi(int(round(dir.length() / 100.0)) * 100, 100)
	return [str(c.get("say_hint", "%s, %s, was seen about %d m %s of here. %s for it.")) % [str(rec["name"]), str(rec["what"]), metres, way, trade.items._coin_words(int(rec["pay"]))]]
