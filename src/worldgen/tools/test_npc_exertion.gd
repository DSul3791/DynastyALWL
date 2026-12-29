extends SceneTree

# Town staff exertion (Dave 26 Dec 2026: no waiting unless exertion is in the orange, then lie down; a medium work pace; npc_exertion.gd).
# A hand at his spot builds strain at pace_effort by the player's rule; at over_on he lies down; lying recovers lie_fall_mult faster; he
# gets up at up_at; on his feet off the spot he rests slowly.
#   godot --headless --path . --script res://src/worldgen/tools/test_npc_exertion.gd

const NpcExertion := preload("res://src/stream/npc_exertion.gd")

var failures: int = 0


class FakeTown:
	var cfg: Dictionary = {}
	var staff: Dictionary = {}

	func town_of(_id: String) -> Dictionary:
		return {}

	func _log(_t: Dictionary, _text: String) -> void:
		pass


func check(ok: bool, what: String) -> void:
	if ok:
		print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var town := FakeTown.new()
	var f := FileAccess.open("res://data/npcs/town.json", FileAccess.READ)
	town.cfg = JSON.parse_string(f.get_as_text())
	var c: Dictionary = town.cfg["npc_exertion"]
	var e: Dictionary = NpcExertion.ex()
	check(float(c["pace_effort"]) > float(e["rest_effort"]) and float(c["pace_effort"]) < float(e["tool_effort"]["axe"]), "the pace is medium: over rest, under a held-down axe")
	var rec: Dictionary = {"id": "w1"}
	town.staff["w1"] = rec
	var now: float = 1000.0
	var step_h: float = 1.0 / 150.0   # one real second
	var secs: int = 0

	while not NpcExertion.lying(rec) and secs < 3000:
		now += 1.0
		rec["at_s"] = now
		NpcExertion.tick(town, now, step_h)
		secs += 1

	check(NpcExertion.lying(rec) and secs > 300 and secs < 600, "a hand at his spot reaches the orange after about 2-4 game hours at the medium pace (%d real s), then lies down" % secs)
	var lie: int = 0

	while NpcExertion.lying(rec) and lie < 600:
		now += 1.0
		rec["at_s"] = now   # lying: not worked, even if marked
		NpcExertion.tick(town, now, step_h)
		lie += 1

	check(not NpcExertion.lying(rec) and lie < 30 and float(rec["strain"]) <= float(c["up_at"]), "lying down he is back in the green in a few seconds (%d s) and gets up" % lie)
	var before: float = float(rec["strain"])
	now += 1.0
	NpcExertion.tick(town, now, step_h * 10.0)
	check(float(rec["strain"]) < before, "on his feet off the spot (walking) he rests slowly")
	var fr: Dictionary = {"id": "w2"}   # server frames: 1/60 real s a step (review #3121: a rounded strain never rose at this step)
	town.staff.erase("w1")
	town.staff["w2"] = fr
	var frames: int = 0

	while not NpcExertion.lying(fr) and frames < 60 * 3000:
		now += 1.0 / 60.0
		fr["at_s"] = now
		NpcExertion.tick(town, now, step_h / 60.0)
		frames += 1

	check(NpcExertion.lying(fr) and frames > 300 * 60 and frames < 600 * 60, "in 1/60 s frames a hand also reaches the orange (%.0f real s)" % (frames / 60.0))
	town.staff.erase("w2")
	town.staff["w1"] = rec
	town.cfg["npc_exertion"]["off"] = true
	rec["strain"] = 0.9
	NpcExertion.tick(town, now + 1.0, step_h)
	check(float(rec["strain"]) == 0.9, "npc_exertion.off: no change")
	print("test_npc_exertion: %d failures" % failures)
	quit(1 if failures > 0 else 0)
