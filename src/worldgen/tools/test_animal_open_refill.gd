extends SceneTree

# Animals in open country (coordinator 3 Dec 2026, for the out-of-sight spawning): on flat open grassland, where every spot is in plain sight
# out to the draw distance, a new player still gets the same share of animals round them, about as fast as before: they are made out of
# sight and walk in (server_animals.gd _come_in_spot), so by 120 s as many stand within the 120 m small game is drawn at as before (by 60 s at least half, at a walk). The run is done twice
# from the same seed: once with the sight check (as played) and once with both off (send radii 0 and come_in_on false, which is how spawning behaved before).
# It prints where the animals were made and how many are near the player over time, and checks none was made within 120 m and the
# count within 120 m is at least half of before at 60 s and 90 % at 120 s.
#   godot --headless --path . --script res://src/worldgen/tools/test_animal_open_refill.gd

const AnimalsScript := preload("res://src/stream/server_animals.gd")
const TIMES := [10.0, 30.0, 60.0, 120.0]

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func make(sight: bool):
	var a = AnimalsScript.new()
	a.ground_height = func(_x, _z): return 10.0
	a.blocked = func(_x, _z): return false
	a.biome_at = func(_x, _z): return "temperate_grassland"
	a.hour_now = func(): return 12.0
	a.player_positions = func(): return [Vector3(0.0, 10.0, 0.0)]
	a.setup()
	a.traits = false
	a.town = Vector2(100000.0, 100000.0)
	a.rng.seed = 11

	if not sight:
		a.cfg["send_radius_m"] = 0.0
		a.cfg["big_game_send_m"] = 0.0
		a.come_in_on = false   # before: no sight check and no walk in

	return a


# [within 120 m, within 250 m] of the player now.
func near(a) -> Array:
	var n120: int = 0
	var n250: int = 0

	for id in a.animals:
		var d: float = Vector2(a.animals[id]["pos"].x, a.animals[id]["pos"].z).length()
		n120 += 1 if d <= 120.0 else 0
		n250 += 1 if d <= 250.0 else 0

	return [n120, n250]


func run_case(sight: bool) -> Dictionary:
	var a = make(sight)
	var out: Dictionary = {"at": {}, "made": [], "full_s": -1.0}
	var seen: Dictionary = {}
	var t: float = 0.0
	var cap: int = int(a.cfg.get("per_player_cap", 30))

	for when in TIMES:
		while t < float(when) - 0.001:
			a.tick(0.05)
			t += 0.05

			for id in a.animals:
				if not seen.has(id):
					seen[id] = true
					out["made"].append(Vector2(a.animals[id]["home"].x, a.animals[id]["home"].z).length())

			if float(out["full_s"]) < 0.0 and near(a)[1] >= cap:
				out["full_s"] = t

		out["at"][when] = near(a)

	return out


func _init() -> void:
	var before: Dictionary = run_case(false)
	var now: Dictionary = run_case(true)

	for case in [["before (no sight check)", before], ["now (out of sight)", now]]:
		var made: Array = case[1]["made"]
		var under_120: int = 0
		var under_200: int = 0

		for d in made:
			under_120 += 1 if float(d) <= 120.0 else 0
			under_200 += 1 if float(d) <= 200.0 else 0

		var line: String = "%s: %d made (%d within 120 m, %d within 200 m); share of %d met after %s" % [case[0], made.size(), under_120, under_200, 30,
			("%.1f s" % float(case[1]["full_s"])) if float(case[1]["full_s"]) >= 0.0 else "not in 120 s"]

		for when in TIMES:
			line += "; at %.0f s: %d within 120 m, %d within 250 m" % [when, case[1]["at"][when][0], case[1]["at"][when][1]]

		print(line)

	var made_near: int = 0

	for d in now["made"]:
		made_near += 1 if float(d) <= 120.0 else 0

	check(made_near == 0, "none is made within 120 m of the player on open ground (%d)" % made_near)

	check(int(now["at"][60.0][0]) >= int(floor(float(before["at"][60.0][0]) * 0.5)), "at 60 s at least half as many stand within 120 m as before, walking in (%d now, %d before)" % [now["at"][60.0][0], before["at"][60.0][0]])
	check(int(now["at"][120.0][0]) >= int(floor(float(before["at"][120.0][0]) * 0.9)), "at 120 s as many stand within 120 m as before, walked in (%d now, %d before)" % [now["at"][120.0][0], before["at"][120.0][0]])

	for when in [60.0, 120.0]:
		check(int(now["at"][when][1]) >= int(floor(float(before["at"][when][1]) * 0.9)), "at %.0f s the share within 250 m holds (%d now, %d before)" % [when, now["at"][when][1], before["at"][when][1]])

	print("test_animal_open_refill: ", "PASS" if failures == 0 else "%d FAILURES" % failures)
	quit(1 if failures > 0 else 0)
