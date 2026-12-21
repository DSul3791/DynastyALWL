extends SceneTree

# Hob's wagon and his two horses (Dave 1 Dec 2026; data/npcs/camp.json "wagon" and "horses", src/client/hob_wagon.gd,
# src/stream/server_hob_horses.gd). Checks, on the real code and data:
# - the wagon stands behind the camp tree (west, away from the fire), outside the tree's crown and inside the camp's keep, with its model there;
# - its grass clearing reaches every point within clear_m (each under 2 m from a clearing spot, so fully cleared) and nothing much past it;
# - the horses are made near Hob while a player is near, tame and friendly, with no foal;
# - over half an hour of play they stay within keep_m of Hob (20 m), off the fire and the wagon, mostly stand grazing with a little stepping
#   about (Dave 2 Dec 2026: "very little movement. they should seem relaxed and tame"), never jump;
# - a blow hurts nothing: the horse bolts, keeps off for its back time, then walks home inside the circle; it is never despawned.
#   godot --headless --path . --script res://src/worldgen/tools/test_hob_wagon.gd

const NpcCamp := preload("res://src/shared/npc_camp.gd")
const HobWagon := preload("res://src/client/hob_wagon.gd")
const AnimalsScript := preload("res://src/stream/server_animals.gd")
const HobHorsesScript := preload("res://src/stream/server_hob_horses.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	_wagon()
	_horses()
	print("hob wagon: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _wagon() -> void:
	var tree: Vector2 = NpcCamp.tree_spot()
	var fire: Vector2 = NpcCamp.fire_spot()
	var at: Vector2 = HobWagon.spot()
	var row: Dictionary = HobWagon.cfg()
	check(at.x != INF, "camp.json has the wagon")
	if NpcCamp.cfg().has("tree"):
		check(at.x < tree.x and fire.x > tree.x, "the wagon stands behind the tree, the fire in front (wagon x %.1f, tree %.1f, fire %.1f)" % [at.x, tree.x, fire.x])
		var half_wide: float = float(row["solid"][1][2]) * float(row["scale"])
		check(at.distance_to(tree) - half_wide >= float(NpcCamp.cfg()["tree"]["shelter_m"]), "its body is outside the tree's crown")
	else:   # the wagon circle (Dave 21 Dec 2026): Hob's wagon on the ring round the one large fire
		check(at.distance_to(fire) > 9.0 and at.distance_to(fire) < 15.0, "the wagon stands on the ring round the fire (%.1f m)" % at.distance_to(fire))

	check(at.distance_to(tree) <= float(NpcCamp.cfg().get("keep_m", 8.0)), "the wagon stands inside the camp's keep (nothing put down beside it)")
	check(ResourceLoader.exists(str(row.get("model", ""))), "the wagon's model is there (%s)" % str(row.get("model", "")))
	check(ResourceLoader.exists(str(row.get("model_low", ""))), "its light copy for Low is there (%s)" % str(row.get("model_low", "")))
	HobWagon.low = true
	check(HobWagon.model_path() == str(row.get("model_low", "")), "Low draws the light copy")
	HobWagon.low = false
	check(HobWagon.model_path() == str(row.get("model", "")), "Medium and High draw Dave's full model")
	_swap_height()
	# Its basket side (-z in the model) turned to the tree: the yaw takes -z to the east (+x).
	var faces: Vector3 = Basis(Vector3.UP, deg_to_rad(float(row["yaw"]))) * Vector3(0.0, 0.0, -1.0)
	check(faces.x > 0.99, "the baskets face the tree (%s)" % str(faces))
	var lamp: Array = row["lamp"]["at"]
	check(float(lamp[0]) < -0.5 and float(lamp[1]) > 0.2, "the lamp is on its back, over the door (-x, high)")

	var spots: Array = HobWagon.clear_spots()
	var clear_m: float = float(row.get("clear_m", 10.0))
	var worst: float = 0.0

	for ix in range(-20, 21):
		for iz in range(-20, 21):
			var p: Vector2 = Vector2(float(ix), float(iz)) * 0.5

			if p.length() > clear_m:
				continue

			var best: float = INF

			for s in spots:
				best = minf(best, Vector2(s.x - at.x - p.x, s.z - at.y - p.y).length())

			worst = maxf(worst, best)

	check(worst < 2.0, "no grass within %.0f m of the wagon (farthest point %.2f m from a clearing spot)" % [clear_m, worst])

	for s in spots:
		check(Vector2(s.x, s.z).distance_to(at) <= clear_m - 1.0 + 0.01, "no clearing spot past clear_m - 1")


func make(players: Array, fire: Vector3):
	var a = AnimalsScript.new()
	a.ground_height = func(_x, _z): return 10.0
	a.blocked = func(_x, _z): return false
	a.player_positions = func(): return players
	a.player_stances = func(): return [0]
	a.wind = func(): return {"wind": 0.0, "wind_dir": 0.0}
	a.fires = func(): return [fire]
	a.fire_radius = func(_at): return 20.0   # the camp's large fire (cooking.json protect_m)
	a.setup()
	a.traits = false   # levels and born temperaments need the island's town; make_hob sets the temper itself

	for sp in a.cfg["species"]:
		a.cfg["species"][sp]["target_per_player"] = 0

	a.rng.seed = 11
	return a


func _horses() -> void:
	var centre: Vector2 = HobHorsesScript.centre()
	var fire2: Vector2 = NpcCamp.fire_spot()
	var fire: Vector3 = Vector3(fire2.x, 10.0, fire2.y)
	var keep_m: float = float(HobHorsesScript.cfg().get("keep_m", 20.0))
	var avoid: Array = HobHorsesScript.avoid_spots()
	var caravan: int = NpcCamp.caravan_wagons().size()
	var hearths: int = NpcCamp.caravan_wagons().filter(func(w): return (w.get("fire", {}) as Dictionary).has("x")).size()
	check(keep_m <= 20.0 and avoid.size() == 2 + caravan + hearths, "a 20 m circle with the fire, the wagon, the %d caravan wagons and their %d fires kept clear (%.0f m, %d spots)" % [caravan, hearths, keep_m, avoid.size()])
	check(centre.x != INF, "camp.json has Hob's horses")
	var players: Array = [Vector3(centre.x + 6.0, 10.0, centre.y)]   # a player by the fire, as at the spawn
	var animals = make(players, fire)
	var horses = HobHorsesScript.new()
	horses.animals = animals
	horses.ground_ready = func(_x, _z): return true
	horses.tick(1.0, players)
	check(horses.ids.size() == 2, "two horses are made with a player near (%d)" % horses.ids.size())
	check(animals.animals.size() == 2, "and nothing else: no foal (%d animals)" % animals.animals.size())

	if horses.ids.size() < 2:
		return

	for id in horses.ids:
		var h: Dictionary = animals.animals[id]
		check(str(h["sp"]) == "horse" and float(h["tame"]) == 1.0 and animals.temper_of(h) == "friendly", "a tame, friendly horse")

	var last: Dictionary = {}
	var far: float = 0.0
	var moved: float = 0.0
	var jump: float = 0.0   # fastest speed between two of its steps (m/s): a step at a time, never faster than it can run
	var since: Dictionary = {}
	var in_fire: int = 0   # ticks on a no-go spot (the fire with Hob and Edda round it, the wagon)
	var grazing: int = 0   # horse-ticks standing grazing

	for id in horses.ids:
		last[id] = animals.animals[id]["pos"]
		since[id] = 0.0

	for n in 36000:   # 30 minutes at 20 ticks a second
		animals.tick(0.05)
		horses.tick(0.05, players)

		for id in horses.ids:
			var p: Vector3 = animals.animals[id]["pos"]
			far = maxf(far, Vector2(p.x, p.z).distance_to(centre))
			since[id] = float(since[id]) + 0.05

			if p.distance_to(last[id]) > 0.0001:
				jump = maxf(jump, p.distance_to(last[id]) / float(since[id]))
				since[id] = 0.0

			moved += p.distance_to(last[id])

			for spot in avoid:
				if Vector2(p.x, p.z).distance_to(spot[0]) < float(spot[1]) - 0.5:
					in_fire += 1

			if animals.animals[id]["state"] == AnimalsScript.GRAZE:
				grazing += 1

			last[id] = p

	check(far <= keep_m, "they stay within %.0f m of Hob (farthest %.1f m)" % [keep_m, far])
	check(moved > 5.0 and moved < 400.0, "they step about a little while grazing (%.0f m walked by the two in 30 minutes)" % moved)
	check(float(grazing) / 72000.0 > 0.85, "they mostly stand grazing (%.0f%% of the time)" % (100.0 * float(grazing) / 72000.0))
	var run_mps: float = float(animals.species_def("horse").get("flee_mps", 13.7)) * 1.1
	check(jump < run_mps, "no jump: never faster than it runs (%.1f m/s)" % jump)
	check(in_fire == 0, "never on the fire or the wagon (%d ticks)" % in_fire)
	check(horses.ids.size() == 2, "still two horses")

	# A blow: no hurt, it bolts and keeps off, then walks back.
	var id0: int = int(horses.ids[0])
	var hp: float = float(animals.animals[id0]["hp"])
	animals.animals[id0]["hob_back_s"] = [20.0, 20.0]
	var p0: Vector3 = animals.animals[id0]["pos"]
	animals.animals[id0]["heading"] = atan2(p0.z - centre.y, p0.x - centre.x)   # no striker known: it runs on the way it faces, here out from Hob
	var killed: bool = animals.damage(id0, 500.0, -1)
	check(not killed and animals.animals.has(id0), "a killing blow does not kill one of Hob's horses")
	check(float(animals.animals[id0]["hp"]) == hp, "nor hurt it")
	check(animals.animals[id0]["state"] == AnimalsScript.FLEE, "it bolts")
	var out_far: float = 0.0
	var back_at: float = -1.0
	var jump2: float = 0.0
	# Where it was a second ago: animals step a few times a second with their own elapsed time, so a second's way is the fair measure
	# (a snap home would be tens of metres at once).
	var was: Vector3 = animals.animals[id0]["pos"]

	for n in 12000:   # 10 minutes
		animals.tick(0.05)
		horses.tick(0.05, players)
		var p: Vector3 = animals.animals[id0]["pos"]
		if n % 20 == 19:
			jump2 = maxf(jump2, p.distance_to(was))   # metres in this second
			was = p
		var d: float = Vector2(p.x, p.z).distance_to(centre)
		out_far = maxf(out_far, d)

		if out_far > keep_m and d <= keep_m and back_at < 0.0:
			back_at = float(n) * 0.05

	check(out_far > keep_m, "it runs out of its circle (%.0f m from Hob)" % out_far)
	check(back_at >= 20.0, "and comes back inside it later (after %.0f s)" % back_at)
	check(jump2 < run_mps * 1.25, "running and walking back, no jump (%.1f m in a second at most)" % jump2)   # a step's own time may straddle the second
	var end0: Vector3 = animals.animals[id0]["pos"]
	check(animals._hob_ok(animals.animals[id0], end0), "and grazes inside its circle, off the fire and the wagon, again (%.1f m from Hob)" % Vector2(end0.x, end0.z).distance_to(centre))

	# A horse that a bolt left on a no-go spot (by the fire) walks off it (it is never stuck there).
	var id1: int = int(horses.ids[1])
	animals.animals[id1]["pos"] = Vector3(fire2.x + 3.0, 10.0, fire2.y)
	animals.animals[id1]["home"] = animals.animals[id1]["pos"]
	animals.animals[id1]["target"] = animals.animals[id1]["pos"]
	animals.animals[id1]["state"] = AnimalsScript.GRAZE
	animals.animals[id1]["timer"] = 1.0
	animals.animals[id1].erase("hob_away")

	for n in 6000:   # 5 minutes
		animals.tick(0.05)

	var left: Vector3 = animals.animals[id1]["pos"]
	check(animals._hob_ok(animals.animals[id1], left), "a horse left by the fire walks off it (%.1f m from it)" % Vector2(left.x, left.z).distance_to(fire2))

	# No player for a long way off: they are kept, not despawned.
	players[0] = Vector3(centre.x + 2000.0, 10.0, centre.y)

	for n in 200:
		animals.tick(0.05)

	check(animals.animals.has(int(horses.ids[0])) and animals.animals.has(int(horses.ids[1])), "never despawned with every player far off")


# A quality change swaps the wagon's model (hob_wagon.gd update): the new one stands where the old one stood. The ground is measured by a
# ray down that would hit a wagon still standing there (Lane A, 2 Dec 2026: the light wagon stood 3 m up, on the old one's roof); here the
# ground answers 3 m higher while a wagon is set down, as that ray did.
func _swap_height() -> void:
	var holder: Node3D = Node3D.new()
	var dummy: Node3D = Node3D.new()
	var packed: PackedScene = PackedScene.new()
	packed.pack(dummy)
	var wagon = HobWagon.new()
	holder.add_child(wagon)
	wagon.ground_below = func(_p: Vector3) -> float:
		for child in wagon.get_children():
			if str(child.name).begins_with("HobWagon"):
				return 13.0   # the old wagon's roof
		return 10.0
	var at: Vector2 = HobWagon.spot()
	var player: Vector3 = Vector3(at.x + 5.0, 10.0, at.y)
	HobWagon._scene = packed
	HobWagon._path = "full"
	wagon.update(player)
	var first_y: float = wagon._model.position.y if wagon._model != null else NAN
	HobWagon._path = "light"   # the light model is loaded (as _follow_quality and _fetch leave it)
	HobWagon._scene = packed

	for n in 3:
		wagon.update(player)

	var second_y: float = wagon._model.position.y if wagon._model != null else NAN
	check(not is_nan(first_y) and is_equal_approx(first_y, second_y), "a quality swap sets the wagon down at the same height (%.2f, then %.2f)" % [first_y, second_y])
	HobWagon._scene = null
	HobWagon._path = ""
	holder.free()
	dummy.free()
