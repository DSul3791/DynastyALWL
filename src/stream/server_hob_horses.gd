extends RefCounted

# Hob's two horses (Dave 2 Dec 2026: "lets shrink that circle to 20m", "change their ai to graze and eat grass. very little movement. they should
# seem relaxed and tame"; before, Dave 1 Dec 2026: "add two tamed horses that stay within 40m of Hobb oat all times unless something attacks them then they
# will run away and return later. that will be Hobbs horse. I want them to wander in their assigned circle and eat grass"). data/npcs/camp.json
# "horses". Two ordinary horses (the animal AI: walk, graze, the horse's model and clips) marked "hob" with the centre of their circle: tame (tame
# value 1, friendly temper, so they never kick and only amble over to look at a player), no foal, never despawned or sent off for the night.
# ServerAnimals grazes them a long while on each spot and steps them a metre or three to the next, inside the circle and off the camp's no-go
# spots (_hob_graze_spot; used to Hob's fire, its keep-off does not apply to them), and makes a blow hurt nothing: they bolt and stay off back_s seconds, then walk home. They
# are made while a player is within wake_m of Hob and made again if a world reset clears them. Never saved (made again at every start).

const NpcCamp := preload("res://src/shared/npc_camp.gd")

var animals                       # ServerAnimals
var ground_ready: Callable        # (x, z) -> bool: the ground there is loaded (never read a tile on the main thread here)
var ids: Array = []               # the horses made, animal ids
var _wait: float = 0.0


static func cfg() -> Dictionary:
	return NpcCamp.cfg().get("horses", {})


# The centre of their circle (Hob's post), Vector2(INF, INF) with no horses row.
static func centre() -> Vector2:
	var row: Dictionary = cfg()
	return Vector2(float(row["x"]), float(row["z"])) if row.has("x") else Vector2(INF, INF)


# Once a second: make the horses that are missing while a player is within wake_m of Hob.
func tick(delta: float, players: Array) -> void:
	_wait -= delta

	if _wait > 0.0 or animals == null:
		return

	_wait = 1.0
	var at: Vector2 = centre()

	if at.x == INF:
		return

	ids = ids.filter(func(id): return animals.animals.has(id) and animals.animals[id].has("hob"))
	var row: Dictionary = cfg()
	var count: int = int(row.get("count", 2))

	if ids.size() >= count:
		return

	var near: bool = false

	for p in players:
		if Vector2(p.x, p.z).distance_to(at) <= float(row.get("wake_m", 300.0)):
			near = true
			break

	if not near:
		return

	var have: int = ids.size()

	for k in range(have, count):
		var dist: float = float(row.get("spawn_m", 13.0))   # inside the circle, off the fire and the wagon
		var x: float = INF
		var z: float = INF

		for turn in 8:   # spread round Hob, away from each other; on dry land
			var angle: float = TAU * float(k) / float(count) + 1.0 + float(turn) * TAU / 8.0
			var try_x: float = at.x + cos(angle) * dist
			var try_z: float = at.y + sin(angle) * dist

			if ground_ready.is_valid() and not bool(ground_ready.call(try_x, try_z)):
				return   # its ground is still being read: the next second tries again

			if not (animals.blocked.is_valid() and bool(animals.blocked.call(try_x, try_z))) and not _in_avoid(Vector2(try_x, try_z)):
				x = try_x
				z = try_z
				break

		if x == INF:
			continue

		var id: int = int(animals.spawn("horse", x, z, true))

		if id == 0:
			continue

		make_hob(id, at)
		ids.append(id)


# Marks animal `id` as one of Hob's horses with its circle round `at` (also the tests' way in).
func make_hob(id: int, at: Vector2) -> void:
	var a: Dictionary = animals.animals[id]
	a["hob"] = Vector3(at.x, 0.0, at.y)
	a["hob_m"] = float(cfg().get("keep_m", 20.0))
	a["hob_avoid"] = avoid_spots()
	a["hob_graze_s"] = cfg().get("graze_s", [40.0, 120.0])
	a["hob_step_m"] = cfg().get("step_m", [1.0, 3.0])
	a["hob_back_s"] = cfg().get("back_s", [90.0, 180.0])
	a["tame"] = 1.0
	a["temper"] = "friendly"
	a["protective"] = false
	a.erase("starving")

	for other in animals.animals.keys():   # no foal follows one of Hob's horses
		if int(animals.animals[other].get("mother", -1)) == id:
			animals.animals.erase(other)


# The camp's no-go spots for the horses, [Vector2 centre, radius m] (camp.json horses avoid: "fire" is the camp fire, Hob and Edda round it;
# "wagon" Hob's wagon; "caravan" every trainers' caravan wagon; "caravan_fire" each caravan household's fire).
static func avoid_spots() -> Array:
	var out: Array = []

	for row in cfg().get("avoid", []):
		var at: Vector2 = NpcCamp.fire_spot()

		if str(row.get("of", "")) == "caravan":   # each of the trainers' caravan wagons (camp.json caravan)
			for w in NpcCamp.caravan_wagons():
				out.append([Vector2(float(w["x"]), float(w["z"])), float(row.get("m", 0.0))])

			continue

		if str(row.get("of", "")) == "caravan_fire":   # each caravan household's own camp fire (R-WORLD-VENDOR-SHELTER)
			for w in NpcCamp.caravan_wagons():
				if (w.get("fire", {}) as Dictionary).has("x"):
					out.append([Vector2(float(w["fire"]["x"]), float(w["fire"]["z"])), float(row.get("m", 0.0))])

			continue

		if str(row.get("of", "")) == "wagon":
			var w: Dictionary = NpcCamp.cfg().get("wagon", {})
			at = Vector2(float(w.get("x", INF)), float(w.get("z", INF)))

		if at.x != INF:
			out.append([at, float(row.get("m", 0.0))])

	return out


static func _in_avoid(p: Vector2) -> bool:
	for spot in avoid_spots():
		if p.distance_to(spot[0]) < float(spot[1]):
			return true

	return false
