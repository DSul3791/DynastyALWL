# Mine guardians (docs/TODO.md G5 slice 2: "Dungeons and caves with loot. Each has a boss"; coordinator for Dave 22 Dec 2026, "make your own
# picks"). Plan: /mnt/project-files/fun-stuff/G5_SLICE2_GUARDIAN_PLAN.md. Slice 1 put an old chest (the hoard) at each abandoned mine's far end.
#
# Each abandoned mine has a strong bear (the place's top level + LEVEL_ADD) that dens at the hoard: its den walk (tile animal_den_paths["mine"],
# TileTerrainData._add_mine_guard_walk) runs from the doorstep outside the mouth along the mine floor to the hoard's room. It beds down there by
# the ordinary den rules and defends its den by the cave rules (server_goblins _step_cave); when it is up it ranges round the mouth.
# It is made when a player comes within WAKE_M of the doorstep or the hoard, never within CLEAR_M of a player, never where a player has built.
# It carries "named" ("mine_guard:<door key>"), so the server's died hook reaches it (server_named_beasts died routes it here) and the general
# despawn never takes it; this file takes it off, with its young, once no player is within GONE_M. Killed by a player's blow: no guardian for
# the hoard's refill_days game days (saved in trade_state.json _jobs._mine_guards). Lost another way: it comes back on the next approach.
# No protocol change: it looks like any bear.
# G5 slice 3 (plan /mnt/project-files/fun-stuff/G5_SLICE3_PLAN.md): each bear cave whose den is joined to its mouth has a guardian too, on the
# bear's own den walk (tile animal_den_paths["bear"]; door keys "cave:x,z"). An ordinary bear already holding that den becomes the guardian.
# In its own den room a guardian is cornered and ignores fire (Dave 22 Dec 2026; server_goblins _step_cave).
extends RefCounted

const SP := "bear"
const LEVEL_ADD := 5
const WAKE_M := 150.0    # a player this near the doorstep or the hoard wakes it
const CLEAR_M := 60.0    # never made with a player this near its doorstep or the hoard (no bear appearing on a player)
const GONE_M := 300.0    # server_animals despawn_m: taken off with no player this near its doorstep, its hoard or itself

var trade      # ServerTrade: _state["_jobs"] (saved in trade_state.json), save(), items, _game_s()
var animals    # ServerAnimals: spawn, cave_den_mouths / cave_den_path (key "mine"), dens_now, _go_in_den
var _live: Dictionary = {}   # door key -> live animal id (not saved: after a restart it is made again on the next approach)


func _records() -> Dictionary:
	var jobs: Dictionary = trade._state.get("_jobs", {})
	var all: Dictionary = jobs.get("_mine_guards", {})
	jobs["_mine_guards"] = all
	trade._state["_jobs"] = jobs
	return all


static func key_of(door: Vector2) -> String:
	return "%d,%d" % [roundi(door.x), roundi(door.y)]


func _rest_days() -> float:
	return float(trade.items._structures.get("old_chest", {}).get("hoard", {}).get("refill_days", 7.0))


# From server_named_beasts.tick, every TICK_S: take off the far ones, then wake the mines near each player.
func tick() -> void:
	if animals == null or not animals.player_positions.is_valid() or not animals.cave_den_mouths.is_valid() or not animals.cave_den_path.is_valid():
		return

	var players: Array = animals.player_positions.call()

	for live_key in _live.keys():
		_keep_or_take_off(str(live_key), players)

	var seen: Dictionary = {}

	for p in players:
		for kind in ["mine", "bear"]:
			for door in animals.cave_den_mouths.call((p as Vector3).x, (p as Vector3).z, kind):
				var key: String = key_of(door) if kind == "mine" else "cave:" + key_of(door)

				if seen.has(key) or _live.has(key):
					continue

				seen[key] = true
				var walk: PackedVector3Array = animals.cave_den_path.call(door.x, door.y, kind)

				if walk.size() >= 2:
					_try_wake(key, door, walk, players)


func _near(players: Array, at: Vector3, metres: float) -> bool:
	for p in players:
		if Vector2((p as Vector3).x - at.x, (p as Vector3).z - at.z).length() <= metres:
			return true

	return false


func _try_wake(key: String, door: Vector2, walk: PackedVector3Array, players: Array) -> void:
	var hoard: Vector3 = walk[walk.size() - 1]
	var door3: Vector3 = Vector3(door.x, 0.0, door.y)

	if trade._game_s() < float(_records().get(key, {}).get("rest_until", 0.0)):
		return

	if not (_near(players, door3, WAKE_M) or _near(players, hoard, WAKE_M)):
		return

	if _den_bear(door, true) != 0:
		return   # the den's bear is in a player's trap: no guardian, and never a second bear

	var holder: int = _den_bear(door)

	if holder != 0:
		_make_guard(key, holder, door, walk)   # an ordinary bear already holds this den: it becomes the guardian (no second bear)
		return

	if _near(players, door3, CLEAR_M) or _near(players, hoard, CLEAR_M):
		return

	if animals.no_spawn_at(door.x, door.y) or animals.no_spawn_at(hoard.x, hoard.z):
		return   # a player built at the mouth or in the hoard's room: the mine is theirs now

	var id: int = animals.spawn(SP, door.x, door.y, true)

	if id == 0 or not animals.animals.has(id):
		return

	_make_guard(key, id, door, walk)
	var a: Dictionary = animals.animals[id]
	var def: Dictionary = animals.species_def(SP)

	if animals.goblins != null and animals.dens_now(a, def):
		animals._go_in_den(a, true)   # bedding down now: made asleep at the hoard


# Bear `id` becomes the guardian of `key`: strong (top level + LEVEL_ADD, its wounds kept as a share), named, on the den walk.
func _make_guard(key: String, id: int, door: Vector2, walk: PackedVector3Array) -> void:
	var a: Dictionary = animals.animals[id]
	var def: Dictionary = animals.species_def(SP)
	var share: float = clampf(float(a.get("hp", 1.0)) / maxf(float(def.get("health", 5.0)) * animals.level_x(a, "hp"), 0.001), 0.05, 1.0)
	a["named"] = "mine_guard:" + key
	a.erase("starving")
	a["level"] = animals.level_span(door.x, door.y).y + LEVEL_ADD
	a["hp"] = float(def.get("health", 5.0)) * animals.level_x(a, "hp") * share

	if a.has("hp_max"):
		a["hp_max"] = float(def.get("health", 5.0)) * animals.level_x(a, "hp")   # a den bear wounded before: its health share stays right on clients

	if not a.has("den_path"):
		var den: PackedVector3Array = walk.duplicate()
		den[0] = a.get("den", walk[0])   # the doorstep on the ground, where it was made (server_animals spawn sets a bear's den there)
		a["den_path"] = den

	_live[key] = id


# An ordinary wild bear that holds the den at `door` (its den walk starts there, or it was made there), or 0.
# held: find one that is in a player's trap instead.
func _den_bear(door: Vector2, held: bool = false) -> int:
	for id in animals.animals:
		var a: Dictionary = animals.animals[id]

		if str(a.get("sp", "")) != SP or a.has("named") or a.has("tamed_by") or a.has("held") != held or a.has("tame_bowl") or a.has("mother"):
			continue

		var home: Vector3 = a["den_path"][0] if a.has("den_path") else a.get("den", Vector3.INF)

		if home.is_finite() and Vector2(home.x - door.x, home.z - door.y).length() <= 2.0:
			return int(id)

	return 0


# A live guardian stays while a player is within GONE_M of its doorstep, its hoard or itself; else it goes with its young. One a player has
# tamed or is luring is no guardian any more; one in a trap stays the guardian: it keeps living as an ordinary bear.
func _keep_or_take_off(key: String, players: Array) -> void:
	var id: int = int(_live[key])

	if not animals.animals.has(id) or str(animals.animals[id].get("named", "")) != "mine_guard:" + key:
		_live.erase(key)
		return

	var a: Dictionary = animals.animals[id]

	if a.has("held"):
		return   # in a player's trap or net: still the guardian, never taken off there (a kill there rests the mine like any other)

	if a.has("tamed_by") or a.has("tame_bowl"):
		a.erase("named")
		_live.erase(key)
		return

	var walk: PackedVector3Array = a.get("den_path", PackedVector3Array())
	var door: Vector3 = walk[0] if walk.size() > 0 else a["pos"]
	var hoard: Vector3 = walk[walk.size() - 1] if walk.size() > 0 else a["pos"]

	if _near(players, door, GONE_M) or _near(players, hoard, GONE_M) or _near(players, a["pos"], GONE_M):
		return

	for gone in [id] + Array(a.get("young", [])):
		if animals.animals.has(gone):
			if animals.trails != null:
				animals.trails.forget(gone)

			animals.animals.erase(gone)

	_live.erase(key)


# server_named_beasts died: `body` is last_dead with "named" "mine_guard:<key>". A player's blow: no guardian for the hoard's refill days.
func died(peer: int, body: Dictionary) -> void:
	var key: String = str(body.get("named", "")).trim_prefix("mine_guard:")
	_live.erase(key)

	if peer < 0 or str(trade.items._peer_key.get(peer, "")) == "":
		return   # a trap, wolves: it comes back on the next approach

	var rec: Dictionary = _records().get(key, {})
	rec["rest_until"] = trade._game_s() + _rest_days() * 86400.0
	_records()[key] = rec
	trade.save()
	trade.items._say(peer, "You killed the bear that guarded this cave." if key.begins_with("cave:") else "You killed the bear that guarded this old mine.")
