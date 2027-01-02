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
	var staff: Dictionary = {}
	var shift: bool = false

	func on_shift(_s: float, _t: Dictionary = {}) -> bool:
		return shift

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
	var stander: Dictionary = {"id": "nn_npc4", "town": "nn"}
	NpcNeeds.observe(town, stander, {"work": false, "sit": false, "at_fire": true})
	_pass(town, stander, {"work": false, "sit": false, "at_fire": true}, 0.25)
	check(stander.get("sat") is Array and is_equal_approx(float(stander["sat"][0]), town.now_s), "at the fire with no bench (after the hall) he still counts as seated for company and gifts (PR-C)")
	rec["fed"] = false   # food plan F1 (TownFood.fed): the day's meal charge found no food
	town.meal = "breakfast"
	var unfed_was: float = float(n["food"])
	_pass(town, rec, {"sit": true}, 0.5)
	check(float(n["food"]) < unfed_was, "not fed: a seat at breakfast fills no food (%.1f)" % float(n["food"]))
	rec["fed"] = true
	_pass(town, rec, {"sit": true}, 0.5)
	check(float(n["food"]) >= 99.0, "fed: the same breakfast fills food (%.1f)" % float(n["food"]))
	rec.erase("fed")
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
	var boss: Dictionary = {"id": "nn_tom", "town": "nn", "role": "manager", "account_copper": 200}
	NpcNeeds.observe(town, boss, {"goal": Vector3.ZERO})
	var bp: float = float(boss["needs"]["purpose"])
	town.shift = true
	_pass(town, boss, {"goal": Vector3.ZERO}, 2.0)
	town.shift = false
	check(float(boss["needs"]["purpose"]) > bp, "Tom on shift, walking his rounds (no work steps): purpose rises (Lane A 6908271a: it fell to 0) (%.1f -> %.1f)" % [bp, float(boss["needs"]["purpose"])])
	# N7 friendships: two staff seated at the fire in the same looks grow liking; 60 = friends; a day apart fades it; talk names the friend.
	var ft := FakeTown.new()
	var corin: Dictionary = {"id": "t_c", "town": "t", "name": "Corin Ashvale", "traits": {"sociability": 60}, "account_copper": 200}
	var mira: Dictionary = {"id": "t_m", "town": "t", "name": "Mira Thornfield", "traits": {"sociability": 64}, "account_copper": 200}
	var oth: Dictionary = {"id": "u_x", "town": "u", "name": "Odo Fenwick", "traits": {"sociability": 60}}
	ft.staff = {"t_c": corin, "t_m": mira, "u_x": oth}
	NpcNeeds.observe(ft, corin, {"sit": true})
	NpcNeeds.observe(ft, mira, {"sit": true})
	NpcNeeds.observe(ft, oth, {"sit": true})
	for _i in 40:
		ft.now_s += 0.25 * H
		NpcNeeds.observe(ft, corin, {"sit": true})
		NpcNeeds.observe(ft, mira, {"sit": true})
		NpcNeeds.observe(ft, oth, {"sit": true})
	var like: float = float(corin.get("known", {}).get("t_m", [0.0])[0])
	check(like >= 60.0 and not corin.get("known", {}).has("u_x") and mira.get("known", {}).has("t_c"), "10 h seated together at the fire: friends (%.1f); staff of another town are not met" % like)
	check(NpcNeeds.how_are_you(corin, ft).contains("Mira Thornfield"), "How are you? names his friend (%s)" % NpcNeeds.how_are_you(corin, ft))
	corin["brain"] = {"block": "%d:evening" % (ft._day(ft.now_s) - 1), "pick": "inn"}
	ft.inn = "built"
	check(preload("res://src/stream/npc_friends.gd").place_of(ft, corin) == "inn", "a stale pick from last night is not used: breakfast at the inn once it stands (review 6908271a)")
	corin["brain"] = {"block": "%d:evening" % ft._day(ft.now_s), "pick": "fire"}
	check(preload("res://src/stream/npc_friends.gd").place_of(ft, corin) == "fire", "tonight's pick is his place")
	ft.inn = ""
	corin.erase("brain")
	ft.now_s += 3.0 * 86400.0
	NpcNeeds.observe(ft, corin, {"work": true})
	check(float(corin["known"]["t_m"][0]) < like and float(corin["known"]["t_m"][0]) >= 10.0, "days apart: liking fades, never below 10 (%.1f)" % float(corin["known"]["t_m"][0]))
	for k in 12:
		preload("res://src/stream/npc_friends.gd").add(corin, {"id": "n%d" % k, "traits": {}}, float(k), 0)
	check((corin["known"] as Dictionary).size() == 8, "he keeps at most 8 known people (%d)" % (corin["known"] as Dictionary).size())
	print("test_npc_needs: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
