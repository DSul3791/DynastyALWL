extends SceneTree

# Town NPC needs (Dave 26 Dec 2026; NPC_NEEDS_PLAN 3.2, N4; src/stream/npc_needs.gd): they fall with time, sleep rests (a better bed more),
# a meal fills food once, a seat off shift fills company, work steps give purpose, money gives security; a long gap moves them at most
# clamp_h; the lowest need under its line is the "How are you?" word.
#   godot --headless --path . --script res://src/worldgen/tools/test_npc_needs.gd

const NpcNeeds := preload("res://src/stream/npc_needs.gd")
const H := 3600.0

var failures: int = 0


class FakeTown:
	var now_s: float = 100.0 * 86400.0 + 12.0 * 3600.0
	var meal: String = ""
	var inn: String = ""

	func _now() -> float:
		return now_s

	func _day(s: float) -> int:
		return int(s / 86400.0)

	func _meal_now(_rec: Dictionary, _s: float) -> String:
		return meal

	func town_of(_id: String) -> Dictionary:
		return {"inn": {"state": inn}}


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


# Steps the town clock by `hours` in looks of at most clamp_h, each with the plan `out`.
func _pass(town: FakeTown, rec: Dictionary, out: Dictionary, hours: float) -> void:
	var left: float = hours

	while left > 0.0:
		var dt: float = minf(left, 0.25)
		town.now_s += dt * H
		NpcNeeds.observe(town, rec, out)
		left -= dt


func _init() -> void:
	var town: FakeTown = FakeTown.new()
	var rec: Dictionary = {"id": "nn_npc3", "town": "nn", "account_copper": 63}
	NpcNeeds.observe(town, rec, {"work": true})
	var n: Dictionary = rec["needs"]
	check(is_equal_approx(float(n["food"]), 80.0) and is_equal_approx(float(n["rest"]), 80.0), "the first look starts the needs (needs.json start)")
	_pass(town, rec, {"work": true}, 2.0)
	check(absf(float(n["food"]) - 72.0) < 0.01 and absf(float(n["rest"]) - 72.0) < 0.01 and absf(float(n["social"]) - 54.0) < 0.01, "two hours of work: food -8, rest -8, company -6 (%s)" % str(n))
	town.now_s += 30.0 * H
	NpcNeeds.observe(town, rec, {"work": true})
	check(absf(float(n["food"]) - 71.0) < 0.01, "a 30 h gap moves them at most clamp_h (a restart never empties them) (%.1f)" % float(n["food"]))
	town.meal = "dinner"
	NpcNeeds.observe(town, rec, {"sit": true})
	_pass(town, rec, {"sit": true}, 0.5)
	check(float(n["food"]) >= 99.0, "dinner at the fire fills food (71 + 60, at most 100) (%.1f)" % float(n["food"]))
	var after_meal: float = float(n["food"])
	_pass(town, rec, {"sit": true}, 0.5)
	check(float(n["food"]) < after_meal, "the same dinner fills once")
	town.meal = ""
	var rest_was: float = float(n["rest"])
	_pass(town, rec, {"sleep": true}, 2.0)
	var camp_gain: float = float(n["rest"]) - rest_was
	n["rest"] = rest_was
	town.inn = "built"
	_pass(town, rec, {"sleep": true}, 2.0)
	check(camp_gain > 20.0 and float(n["rest"]) - rest_was > camp_gain, "sleep rests; an inn bed rests more than the camp bedroll (%.1f vs %.1f)" % [float(n["rest"]) - rest_was, camp_gain])
	var p: float = float(n["purpose"])

	for _k in 50:
		NpcNeeds.on_step(rec)

	check(float(n["purpose"]) > p + 4.0, "50 work steps give purpose (%.1f -> %.1f)" % [p, float(n["purpose"])])
	check(NpcNeeds.all_of(rec)["security"] == 100 and NpcNeeds.security({"account_copper": 21}) < 40.0, "3 days of food and bed on the account = secure; 1 day = worried")
	n["social"] = 10.0
	check(NpcNeeds.lowest(rec) == "social" and NpcNeeds.how_are_you(rec) == "Lonely.", "the lowest need under its line names the answer (%s)" % NpcNeeds.how_are_you(rec))
	check(NpcNeeds.mood(rec) >= 0 and NpcNeeds.mood(rec) <= 100, "mood is the mean, 0 to 100")
	print("test_npc_needs: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
