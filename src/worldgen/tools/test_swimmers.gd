extends SceneTree

# Swimmers (docs/design/ALLIGATOR_SWIMMING.md, Dave 8 Nov 2026): a species whose row has "water": {"swim": true} lives in fresh water
# and on the bank, rides the surface surface_sink_m low, and crosses water no other animal enters. A world: water west of x = 0
# (surface 9.5 m), a bank rising gently east of it and a lake bed falling west of it, marsh biome; the sea (ocean biome) west of x = -200, so
# the water from -200 to 0 is a river mouth (the alligator's home, Dave 29 Nov 2026).
#   godot --headless --path . --script res://src/worldgen/tools/test_swimmers.gd

const AnimalsScript := preload("res://src/stream/server_animals.gd")
const Steering := preload("res://src/shared/steering.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make():
	var a = AnimalsScript.new()
	a.ground_height = func(x, _z): return 9.5 + 0.05 * x      # the lake bed deepens westward, the bank rises eastward
	a.water_level = func(x, _z): return 9.5 if x < 0.0 else NAN
	a.blocked = func(x, _z): return x < 0.0
	a.biome_at = func(x, _z): return "ocean" if x < -200.0 else "marsh"
	a.player_positions = func(): return [Vector3(200.0, 10.0, 0.0)]
	a.setup()
	a.traits = false

	for sp in a.cfg["species"]:
		a.cfg["species"][sp]["target_per_player"] = 0      # only what this test puts down

	return a


func _init() -> void:
	var a = make()
	var gator: Dictionary = a.species_def("alligator")
	var deer: Dictionary = a.species_def("deer")
	check(a.swims(gator), "the alligator row swims")
	check(not a.swims(deer), "the deer row does not swim")

	# Where it may live (Dave 29 Nov 2026, R-ANIMAL-ALLIGATOR): "near rivers where they meet the ocean", "a spawn point in the river a little
	# bit in from the ocean but not far": river water with the sea within mouth_m; never the sea itself, the bank, far up a river or by the town.
	check(a.stays_wet(gator), "the alligator stays in the water")
	check(a._habitat_score(gator, -10.0, 0.0, 10.0) == 2.0, "river water 190 m in from the sea suits the alligator")
	check(a._habitat_score(gator, -300.0, 0.0, 10.0) == -1.0, "the sea itself is no home")
	check(a._habitat_score(gator, 3.0, 0.0, 10.0) == -1.0, "nor the bank (it never leaves the water but to fight)")
	check(a._habitat_score(gator, 60.0, 0.0, 10.0) == -1.0, "nor 60 m inland")
	var upriver = make()
	upriver.biome_at = func(x, _z): return "ocean" if x < -1000.0 else "marsh"
	check(upriver._habitat_score(gator, -10.0, 0.0, 10.0) == -1.0, "nor river water 990 m from the sea")
	a.town = Vector2(-10.0, 400.0)
	check(a._habitat_score(gator, -10.0, 0.0, 10.0) == -1.0, "nor water within town_keep_m of the starter town (the game does not want a new player dead)")
	a.town = Vector2(INF, INF)
	a.blocked = func(x, _z): return x < 0.0
	a.cfg["species"]["alligator"]["target_per_player"] = 1
	a.cfg["species"]["alligator"]["spawn_share"] = 1.0
	a.player_positions = func(): return [Vector3(150.0, 10.0, 0.0)]
	a.cfg["spawn_min_m"] = 150.0
	a.cfg["spawn_max_m"] = 200.0

	for _n in 40:
		a._top_up([Vector3(150.0, 10.0, 0.0)], 0)

	var made: Array = a.animals.values().filter(func(r: Dictionary) -> bool: return str(r["sp"]) == "alligator")
	check(made.size() > 0 and made.all(func(r: Dictionary) -> bool: return float(r["pos"].x) < 0.0 and float(r["pos"].x) > -200.0), "every alligator made is put down in the river mouth's water (%d made)" % made.size())

	for r in made:
		a.animals.erase(int(r["id"]))

	a.cfg["species"]["alligator"]["target_per_player"] = 0
	a.player_positions = func(): return [Vector3(200.0, 10.0, 0.0)]
	check(a._habitat_score(deer, -10.0, 0.0, 10.0) != 2.0, "water never scores 2 for a deer")

	# Put down in water it rides the surface, surface_sink_m low.
	var id: int = a.spawn("alligator", -10.0, 0.0)
	check(id > 0, "an alligator can be put down in water")
	var sink: float = float(gator["water"].get("surface_sink_m", 0.25))
	check(id > 0 and absf(float(a.animals[id]["pos"].y) - (9.5 - sink)) < 0.001, "it sits at the water surface less %.2f m (y %.2f)" % [sink, float(a.animals[id]["pos"].y) if id > 0 else NAN])

	# It walks from the bank into the water (nothing blocks it), and the water blocks a deer the same way it always did.
	var ground_for: Callable = func(x: float, z: float) -> float: return a.swim_height(gator, x, z)
	var pos: Vector3 = Vector3(2.0, 9.6, 0.0)

	for _n in 200:
		var r: Dictionary = Steering.step(pos, Vector3(-8.0, 0.0, 0.0), 2.0, 0.05, ground_for, Callable(), 0.4, PI)

		if not r["moved"]:
			break

		pos = r["pos"]

	check(pos.x < -5.0, "the alligator swims out from the bank (x %.1f)" % pos.x)
	check(absf(pos.y - (9.5 - sink)) < 0.001, "in the water it rides the surface (y %.2f)" % pos.y)
	var deer_r: Dictionary = Steering.step(Vector3(0.5, 9.525, 0.0), Vector3(-8.0, 0.0, 0.0), 2.0, 0.5, a.ground_height, a.blocked, 0.4, PI)
	check(not deer_r["moved"] or float(deer_r["pos"].x) >= 0.0, "a deer still cannot step into deep water")

	# It roams its water only, flees through it, and after a fight goes back to it keeping its home (Dave: "they never leave the water unless
	# fighting", "they won't go to far from there").
	var rec: Dictionary = a.animals[id]
	var goal: Vector3 = a.wet_goal(rec, gator, Vector3(40.0, 10.0, 0.0))
	check(a.in_water(gator, goal), "a walk picked up the bank is turned back into the water (%s)" % str(goal))
	check(a.wet_goal(rec, gator, Vector3(-60.0, 9.0, 5.0)) == Vector3(-60.0, 9.0, 5.0), "a walk in the water stands")

	for _n in 30:
		rec["state"] = a.GRAZE
		rec["timer"] = 0.0
		rec["alert"] = 0.0
		a._step(rec, 0.1, INF, Vector3.INF, INF, Vector3.INF)
		check(rec["target"].x < 0.0, "its wander stays in the water (target %s)" % str(rec["target"]))

	rec["pos"] = Vector3(3.0, 9.65, 0.0)   # up the bank after a fight
	a.big_game._calm(rec, gator["defend"])
	check(rec["home"].x < 0.0 and a.in_water(gator, rec["target"]) and int(rec["state"]) == a.HOP, "after a fight it heads straight back into the water and keeps its home (home %s, state %d)" % [str(rec["home"]), int(rec["state"])])
	rec["pos"] = Vector3(-3.0, 9.25, 0.0)
	rec["home"] = rec["pos"]
	rec["state"] = a.GRAZE
	rec["cool"] = 0.0

	# It hunts what comes to its water's edge (Dave: "they will attack other animals in their territory for food"): a hiss (the warning) first,
	# then the lunge and the bite; a deer out of reach, a player and a companion are not hunted this way.
	var far_deer: int = a.spawn("deer", 30.0, 0.0)
	check(a._prey_in_reach(rec, gator) == 0, "a deer 33 m off is not hunted")
	var deer_id: int = a.spawn("deer", 2.0, 0.0)
	a.animals[deer_id]["companion_id"] = 9
	check(a._prey_in_reach(rec, gator) == 0, "a player's companion is never its prey")
	a.animals[deer_id].erase("companion_id")
	check(a._hunt(rec, gator), "a deer at the edge, 5 m off, is taken on")
	check(int(rec["state"]) == a.WARN and int(rec.get("foe_dog", 0)) == deer_id, "it hisses (warns) at the deer first (state %d)" % int(rec["state"]))

	for _n in 100:
		if not a.animals.has(deer_id) or not a.big_game.handles(rec):
			break

		a.big_game.step(rec, 0.05)

	check(not a.animals.has(deer_id), "the lunge's bite kills the deer")

	for _n in 400:
		if not a.big_game.handles(rec):
			break

		a.big_game.step(rec, 0.05)

	check(rec["home"].x < 0.0 and a.in_water(gator, rec["target"]), "and it goes back into its water (target %s)" % str(rec["target"]))
	a.animals.erase(far_deer)

	# Beaver, goose and moose swim too; the moose and goose keep their land habitat (lives_on_land), the beaver stays near the bank.
	for sp in ["beaver", "goose", "moose"]:
		check(a.swims(a.species_def(sp)), "%s swims" % sp)

	check(a._habitat_score(a.species_def("beaver"), 60.0, 0.0, 10.0) == -1.0, "a beaver never lives 60 m from water")
	check(a._habitat_score(a.species_def("moose"), -10.0, 0.0, 10.0) == 1.0, "water is open to a moose (score 1)")
	check(a._habitat_score(a.species_def("moose"), 60.0, 0.0, 10.0) != -1.0 or not a.swims(a.species_def("moose")), "a moose still lives inland by its own rules")

	# Nothing that keeps out of deep water picks a walk across it (robots' roam 23 Nov 2026: frogs and bears stood at the bank facing water).
	var frog_def: Dictionary = a.species_def("frog")
	check(a.dry_line(frog_def, Vector3(5.0, 10.0, 0.0), Vector3(1.0, 10.0, 3.0)), "a frog may walk along the bank")
	check(not a.dry_line(frog_def, Vector3(5.0, 10.0, 0.0), Vector3(-2.0, 10.0, 0.0)), "a frog may not walk into the lake")
	check(not a.dry_line(frog_def, Vector3(5.0, 10.0, 0.0), Vector3(5.0, 10.0, 0.0) + Vector3(-12.0, 0.0, 0.5)), "nor across it")
	check(a.dry_line(gator, Vector3(5.0, 10.0, 0.0), Vector3(-20.0, 10.0, 0.0)), "a swimmer may")

	# A herd leader whose drift points into the lake turns back: its home never goes out over the water.
	var frog_id: int = a.spawn("frog", 1.0, 0.0)
	a.animals[frog_id]["herd"] = 77
	a._herds[77] = [frog_id]
	a.animals[frog_id]["drift_dir"] = PI      # due west, into the water
	var wettest: float = INF

	for _n in 30:
		a._group_target(a.animals[frog_id], frog_def)
		wettest = minf(wettest, float(a.animals[frog_id]["home"].x))

	check(wettest >= 0.0, "a herd's drift never takes its home into the lake (westmost home x %.1f)" % wettest)
	a.animals.erase(frog_id)
	a._herds.erase(77)

	# A bear on the bank forages and fishes only where it can walk to without crossing the lake.
	var bear_id: int = a.spawn("bear", 3.0, 0.0)
	var bear: Dictionary = a.animals[bear_id]
	bear["den"] = Vector3(3.0, 10.0, 0.0)
	var bear_wet: int = 0

	for _n in 60:
		var spot: Vector3 = a._den_target(bear, a.species_def("bear"))

		if not a.dry_line(a.species_def("bear"), bear["pos"], spot):
			bear_wet += 1

	check(bear_wet == 0, "a bear never picks a spot across the lake (%d of 60 did)" % bear_wet)
	a.animals.erase(bear_id)

	# Every swimmer with a model has a swim look: its own clip, or a hand-made gait (the alligator's file has none; without one it walked
	# its crawl at the surface). The alligator's swim gait moves only bones its row already names (tail and spine), holding the rest.
	var models: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/models.json")) as Dictionary)["species"]

	for sp in a.cfg["species"]:
		var row: Dictionary = models.get(sp, {})

		if a.swims(a.species_def(sp)) and not row.is_empty():
			check((row.get("clips", {}) as Dictionary).has("swim") or (row.get("gait", {}) as Dictionary).has("swim"), "%s swims but has no swim clip or swim gait" % sp)

	var gator_look: Dictionary = models["alligator"]
	var swim: Dictionary = gator_look["gait"]["swim"]
	var named: Array = (gator_look["tail_drag"] as Array) + (gator_look["crawl"]["spine"] as Array)
	var tail_swings: Array = []

	for bone in swim["bones"]:
		check(named.has(bone), "the alligator's swim moves a bone its row names (%s)" % bone)
		check(str(swim["bones"][bone][2]) == "y", "the alligator's swim turns %s side to side (about its up axis)" % bone)

	for bone in gator_look["tail_drag"]:
		tail_swings.append(float(swim["bones"].get(bone, [0.0, 0.0])[1]))

	check(bool(swim.get("rest_all", false)) and tail_swings.min() > 0.0 and tail_swings[tail_swings.size() - 1] > tail_swings[0],
		"the alligator swims with its legs at rest and every tail bone sweeping, more toward the tip (%s)" % str(tail_swings))

	print("swimmers: %d checks failed" % failures)
	print("Test done: ", "FAIL" if failures > 0 else "PASS")
	quit(1 if failures > 0 else 0)
