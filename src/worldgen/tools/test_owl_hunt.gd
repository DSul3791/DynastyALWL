extends SceneTree

# The tawny owl (Dave 30 Nov 2026, night animals; docs/design/NIGHT_LIFE.md): at night it sits up in a tree, drops onto prey 8 to 25 m off,
# eats it on the ground and flies up to a tree again unasked; by day it roosts and does not come down; a player within 25 m at night is the
# "Spot a tawny owl at night" sighting (ServerAnimals.sighted), 30 m off is not; its call is the ke-wick on a look-up, never a natural call
# (the far night hooting is ambient_life.gd's owl_hoot); it has a goal, a carcass row and a step slot.
#   godot --headless --path . --script res://src/worldgen/tools/test_owl_hunt.gd

const AnimalsScript := preload("res://src/stream/server_animals.gd")
const AnimalViewScript := preload("res://src/client/animal_view.gd")
const CreatureSounds := preload("res://src/client/creature_sounds.gd")

const GROUND := 10.0

var failures: int = 0
var hour: float = 23.0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func flat(p: Vector3, q: Vector3) -> float:
	return Vector2(p.x - q.x, p.z - q.z).length()


func fly_until_down(a, b: Dictionary, limit_s: float) -> void:
	var t: float = 0.0

	while b.has("fly") and t < limit_s:
		a._step(b, 0.1, INF, Vector3.INF, INF, Vector3.INF)
		t += 0.1


func _init() -> void:
	var a = AnimalsScript.new()
	a.ground_height = func(_x, _z): return GROUND
	a.blocked = func(_x, _z): return false
	a.hour_now = func(): return hour
	a.setup()
	a.traits = false
	a.rng.seed = 5
	a.canopy = func(_p): return true   # woods everywhere
	var owl: Dictionary = a.animals[a.spawn("tawny_owl", 0.0, 0.0)]

	# 1. At night, its meal on the ground done, it flies up to a tree by itself and sits 6 m up.
	owl["state"] = 0
	owl["timer"] = 0.0
	a._step(owl, 0.1, INF, Vector3.INF, INF, Vector3.INF)
	check(owl.has("fly"), "its graze over, the owl takes off with nobody near")
	fly_until_down(a, owl, 60.0)
	check(bool(owl.get("perched", false)) and absf(owl["pos"].y - GROUND - 6.0) < 0.5, "it sits 6 m up in a tree (%.1f m up)" % (owl["pos"].y - GROUND))

	# 2. Its watch over, it drops onto prey 8 to 25 m off and lands on the ground.
	var perch: Vector3 = owl["pos"]
	owl["timer"] = 0.0
	a._step(owl, 0.1, INF, Vector3.INF, INF, Vector3.INF)
	check(owl.has("fly") and int(owl["state"]) == 17, "at night it glides down from its perch (state %d)" % int(owl["state"]))
	fly_until_down(a, owl, 30.0)
	check(not bool(owl.get("perched", false)) and absf(owl["pos"].y - GROUND) < 0.01, "it lands on the ground (%.1f m up)" % (owl["pos"].y - GROUND))
	check(flat(owl["pos"], perch) >= 7.9 and flat(owl["pos"], perch) <= 25.1, "it drops 8 to 25 m from its tree (%.1f m)" % flat(owl["pos"], perch))

	# 3. It flies up again unasked (the hunt goes on), not walking off like a crow.
	owl["timer"] = 0.0
	a._step(owl, 0.1, INF, Vector3.INF, INF, Vector3.INF)
	fly_until_down(a, owl, 60.0)
	check(bool(owl.get("perched", false)), "after eating it flies up to another tree")

	# 4. By day it roosts: its perch time over, it stays up.
	hour = 12.0
	owl["timer"] = 0.0

	for _k in 10:
		a._step(owl, 0.5, INF, Vector3.INF, INF, Vector3.INF)

	check(bool(owl.get("perched", false)) and not owl.has("fly") and float(owl["timer"]) > 20.0, "by day it roosts in its tree (timer %.0f s)" % float(owl["timer"]))

	# 5. The sighting goal: within 25 m, at night only.
	var near: Vector3 = owl["pos"] + Vector3(20.0, 0.0, 0.0)
	var far: Vector3 = owl["pos"] + Vector3(30.0, 0.0, 0.0)
	check(a.sighted(near) == ["owl_seen", true], "a player 20 m off sees it (%s)" % str(a.sighted(near)))
	check(a.sighted(far) == [], "a player 30 m off does not (%s)" % str(a.sighted(far)))
	var goals: Array = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/starter_goals.json")) as Dictionary)["goals"]
	var goal: Array = goals.filter(func(g: Dictionary) -> bool: return str(g.get("id", "")) == "tawny_owl")
	check(goal.size() == 1 and str(goal[0].get("check", {}).get("event", "")) == "owl_seen", "the goals list has 'Spot a tawny owl at night' on the owl_seen event")

	# 6. Its client wiring: a species number, its own model row, a carcass row, a step slot, and only the alarm call near the player.
	check(str(AnimalViewScript.KIND_OF_SPECIES.get(53, "")) == "tawny_owl", "species 53 draws as the tawny owl")
	var models: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/models.json")) as Dictionary)["species"]
	check(models.has("tawny_owl") and str(models["tawny_owl"].get("clips", {}).get("17", "")) == "Flying_Gliding", "the owl glides with its own model's glide clip")
	var carcass: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/carcass.json"))["species"]
	check(carcass.has("tawny_owl") and (carcass["tawny_owl"] as Dictionary).has("blows"), "the owl has a carcass row with its own blows")
	var slots: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sound/batch1_slots.json"))
	check(slots.has("tawny_owl_step"), "the owl has a step slot")
	var kind: Dictionary = CreatureSounds.KINDS["tawny_owl"]
	check((kind["zones"] as Dictionary).is_empty(), "the owl makes no natural calls of its own (ambient_life's owl_hoot is the far hooting)")
	var voices = CreatureSounds.new()
	check("tawny_owl" in CreatureSounds.ALARM_KINDS and voices.mood_for("tawny_owl", 3) == "alert", "a look-up gives its ke-wick")
	check(voices.mood_for("tawny_owl", 2) == "", "its flight is silent")
	voices.free()
	check(FileAccess.file_exists("res://assets/audio/creatures/tawny_kewick_0.ogg") and FileAccess.file_exists("res://assets/audio/creatures/tawny_hoot_0.ogg"), "its calls are on disk")

	print("test_owl_hunt: ", "PASS" if failures == 0 else "%d FAILURES" % failures)
	quit(1 if failures > 0 else 0)
