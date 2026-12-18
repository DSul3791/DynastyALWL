extends SceneTree

# A coop's birds on a foundation (Dave 18 Dec 2026, playing: "the animals in the chicken coop are not respecting the physics of the foundation.
# they are walking on the ground below it"). A pen's animal stands and walks on a building floor's top; a wild one is not changed.
#   godot --headless --path . --script res://src/worldgen/tools/test_coop_floor.gd

const AnimalsScript := preload("res://src/stream/server_animals.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += 0 if ok else 1


func _init() -> void:
	var a = AnimalsScript.new()
	a.ground_height = func(_x, _z): return 10.0
	a.blocked = func(_x, _z): return false
	a.setup()

	for s in a.cfg["species"]:
		a.cfg["species"][s]["target_per_player"] = 0

	# A 4 m foundation round (0, 0), its top 0.6 m over the ground (ServerItems._floor_top_below: a top at most 5 cm over `at`).
	a.floor_top = func(at: Vector3) -> float: return 10.6 if absf(at.x) < 2.0 and absf(at.z) < 2.0 and 10.6 <= at.y + 0.05 else NAN
	var id: int = a.spawn("chicken", 1.0, 1.0, true)
	var hen: Dictionary = a.animals[id]
	check(is_equal_approx(float(hen["pos"].y), 10.0), "spawn puts it on the ground (%.2f)" % float(hen["pos"].y))
	check(is_equal_approx(a.stand_height(hen, 1.0, 1.0), 10.0), "a wild hen is not lifted onto floors")
	hen["coop"] = 5
	check(is_equal_approx(a.stand_height(hen, 1.0, 1.0), 10.6), "a coop's hen over the foundation stands on its top (%.2f)" % a.stand_height(hen, 1.0, 1.0))
	check(is_equal_approx(a.stand_height(hen, 3.0, 1.0), 10.0), "off it she stands on the ground")
	hen["pos"] = Vector3(1.0, 10.6, 1.0)
	var ground: Callable = a._walk_moves(hen, a.species_def("chicken"))[0]
	check(is_equal_approx(float(ground.call(1.5, 1.0)), 10.6), "walking over it she walks its top")
	var r: Dictionary = a.walk_step(hen["pos"], Vector3(6.0, 10.0, 1.0), 1.5, 0.5, ground, a.blocked, 0.4, 0.0)
	check(not r["moved"] or (float(r["pos"].x) < 2.0 and is_equal_approx(float(r["pos"].y), 10.6)) or float(r["pos"].z) != 1.0, "she never steps off the top straight down to the ground under it")
	hen["pos"] = Vector3(2.3, 10.0, 1.0)
	check(is_equal_approx(float(ground.call(1.8, 1.0)), 10.6), "from the ground beside it the foundation is a step up, not ground to walk under")

	print("test_coop_floor: %s" % ("PASS" if failures == 0 else "%d FAILED" % failures))
	quit(1 if failures > 0 else 0)
