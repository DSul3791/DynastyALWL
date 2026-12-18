extends RefCounted

# Angry bee swarms (Dave 18 Dec 2026, thread "Add wild bees and beehives": "if its high in a tree and you cut down the tree it should destroy
# the hive and the bees should attack the player the only way really to escape is to run long enough or go under water. at which point the
# bees will loose interest and leave. if the bees are an actual swarm item they will go find a new place to make a new hive").
# A swarm is one animal record of species bee_swarm (animals.json, its "swarm" row), let out by server_items (a hive tree felled, or a hive
# taken without a lit Bee smoker). It flies straight at the one player it is after, stings within sting_m every sting_s (never below
# floor_hp), and gives up when that player is give_up_m off, has run for chase_max_s, or has been under water (head under or swimming) for
# under_water_s. A swarm whose hive is still there goes home and is gone; a homeless one flies to a tree new_home_m off and makes a new hive
# there (new_hive). The record keeps its feet on the ground or the water (y); the client draws the cloud fly_y over it.

const CHASE := 2     # ServerAnimals.FLEE on the wire: the fast cloud
const FLY := 1       # ServerAnimals.HOP: flying off at a steady pace
const HOVER := 0     # ServerAnimals.GRAZE

var host                     # ServerAnimals
var peer_at: Callable        # (peer) -> Vector3, or Vector3.INF when that player is not in the game
var under_water: Callable    # (peer) -> bool: head under the water, or swimming
var hurt_player: Callable    # (peer, hp, from: Vector3) -> "hurt" | "dead" | ...
var tell: Callable           # (peer, text)
var new_hive: Callable       # (near: Vector3, min_m, max_m) -> Vector3: the foot of the tree a new hive was made on, Vector3.INF for none


func handles(a: Dictionary) -> bool:
	return host.species_def(str(a["sp"])).has("swarm")


# A swarm out of a hive at `at`, after `peer`. home: the hive it goes back to when it gives up (Vector3.INF: destroyed, it finds a new one).
func release(at: Vector3, peer: int, home: Vector3) -> int:
	var id: int = host.spawn("bee_swarm", at.x, at.z, true)

	if id == 0:
		return 0

	var a: Dictionary = host.animals[id]
	a["swarm_peer"] = peer
	a["swarm_home"] = home
	a["swarm_t"] = 0.0
	a["sting_cd"] = 0.0
	a["under_s"] = 0.0
	a["state"] = CHASE

	if tell.is_valid():
		tell.call(peer, "The bees pour out and come for you! Run, or get under water.")

	return id


func step(a: Dictionary, dt: float) -> void:
	var row: Dictionary = host.species_def(str(a["sp"]))["swarm"]
	a["perched"] = true   # in the air: no keeping off players' bodies, no trail worn, no trap walked into (ServerAnimals reads perched so)
	a["swarm_t"] = float(a.get("swarm_t", 0.0)) + dt

	if float(a["swarm_t"]) > float(row.get("life_s", 400.0)):
		_leave(a)
		return

	if a.has("swarm_goal"):
		_fly_to(a, row, a["swarm_goal"], float(row.get("home_mps", 4.0)), dt)

		if Vector2(a["pos"].x - a["swarm_goal"].x, a["pos"].z - a["swarm_goal"].z).length() < 1.5:
			_leave(a)   # home again, or settled where its new hive hangs

		return

	var peer: int = int(a.get("swarm_peer", -1))
	var p: Vector3 = peer_at.call(peer) if peer_at.is_valid() else Vector3.INF

	if p == Vector3.INF:
		_give_up(a, row)
		return

	var d: float = Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length()
	var under: bool = under_water.is_valid() and bool(under_water.call(peer))
	a["under_s"] = float(a.get("under_s", 0.0)) + dt if under else 0.0

	if float(a["under_s"]) >= float(row.get("under_water_s", 4.0)) or d > float(row.get("give_up_m", 40.0)) or float(a["swarm_t"]) > float(row.get("chase_max_s", 90.0)):
		if tell.is_valid():
			tell.call(peer, "The bees lose interest and fly off.")

		_give_up(a, row)
		return

	a["state"] = CHASE
	_fly_to(a, row, p, float(row.get("fly_mps", 6.5)), dt)
	a["sting_cd"] = maxf(float(a.get("sting_cd", 0.0)) - dt, 0.0)

	if not under and float(a["sting_cd"]) <= 0.0 and Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length() <= float(row.get("sting_m", 1.8)) and absf(p.y - a["pos"].y) < 3.0:
		a["sting_cd"] = float(row.get("sting_s", 1.5))

		if hurt_player.is_valid():
			hurt_player.call(peer, float(row.get("sting_hp", 3.0)), float(row.get("floor_hp", 10.0)), a["pos"])


# It stops chasing: home if its hive still hangs, else off to a new tree where it makes a new hive.
func _give_up(a: Dictionary, row: Dictionary) -> void:
	var home: Vector3 = a.get("swarm_home", Vector3.INF)

	if home == Vector3.INF and new_hive.is_valid():
		var span: Array = row.get("new_home_m", [40.0, 120.0])
		home = new_hive.call(a["pos"], float(span[0]), float(span[1]))

	if home == Vector3.INF:
		_leave(a)   # no tree near: the swarm flies off and is gone
		return

	a["swarm_goal"] = home
	a["state"] = FLY


func _fly_to(a: Dictionary, _row: Dictionary, to: Vector3, speed: float, dt: float) -> void:
	var off: Vector2 = Vector2(to.x - a["pos"].x, to.z - a["pos"].z)
	var go: float = minf(off.length(), speed * dt)

	if go < 0.01:
		return

	var dir: Vector2 = off.normalized()
	var x: float = a["pos"].x + dir.x * go
	var z: float = a["pos"].z + dir.y * go
	var y: float = float(host.ground_height.call(x, z)) if host.ground_height.is_valid() else a["pos"].y
	var water: float = float(host.water_level.call(x, z)) if host.water_level.is_valid() else NAN

	if not is_nan(water) and (is_nan(y) or water > y):
		y = water   # bees fly over water: the record rides its surface

	if is_nan(y):
		y = a["pos"].y

	a["pos"] = Vector3(x, y, z)
	a["heading"] = atan2(dir.x, dir.y)


func _leave(a: Dictionary) -> void:
	host.animals.erase(int(a["id"]))
