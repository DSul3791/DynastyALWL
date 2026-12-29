extends SceneTree

# A camp NPC that rests (on its fixed marker, no marker free, in its wagon, away, knocked out) steps at most hz_rest (server_npcs.gd tick),
# not 10 times a second. It still takes a freed chair, a new package and a raid call within a step or two.
#   godot --headless --path . --script res://src/worldgen/tools/test_npc_rest.gd

const NpcsScript := preload("res://src/stream/server_npcs.gd")

var failures: int = 0
var hour: float = 12.5
var players: Array = [Vector3(58401.0, 10.0, 71342.0)]   # by the camp fire (camp.json, 25 Dec 2026)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func run(npcs, seconds: float, step: float = 0.1) -> void:
	var t: float = 0.0

	while t < seconds - 0.0001:
		npcs.tick(step)
		t += step


func make(sitters: int):
	var npcs = NpcsScript.new()
	NpcsScript.test_hold_off = true
	npcs.hour_now = func(): return hour
	npcs.ground_height = func(_x, _z): return 10.0
	npcs.player_positions = func(): return players
	npcs.setup("")

	for n in sitters:
		npcs._add_npc({"id": "sitter%d" % n, "name": "S", "schedule": _rep("sit", 24)}, Vector3(58430.0 + float(n % 10), 0.0, 71335.0 + floorf(float(n) / 10.0)))

	return npcs


func _rep(name: String, n: int) -> Array:
	var out: Array = []

	for i in n:
		out.append(name)

	return out


func _steps(rest_off: bool) -> int:
	NpcsScript.rest_off = rest_off
	var npcs = make(20)
	run(npcs, 60.0)   # all placed (_activate puts the two chair sitters on their chairs)
	var from: int = npcs.ticks_run
	run(npcs, 10.0)
	NpcsScript.rest_off = false
	return npcs.ticks_run - from


func _init() -> void:
	# The steps: 20 sitters for 2 chairs, beside the camp's own people. With rest, the still ones step at most hz_rest.
	var off: int = _steps(true)
	var on: int = _steps(false)
	print("npc rest: %d steps in 10 s with rest, %d without" % [on, off])
	check(on > 0 and float(on) < float(off) * 0.6, "still NPCs step less often (%d with rest, %d without)" % [on, off])

	var npcs = make(6)
	run(npcs, 60.0)
	var holder: String = ""
	var chair: String = ""
	var waiting: Array = []

	for n in 6:
		var id: String = "sitter%d" % n
		var c: String = str(npcs.npcs[id]["claims"].get("chair", ""))

		if c != "" and holder == "":
			holder = id
			chair = c
		elif c == "":
			waiting.append(id)

	check(holder != "" and not waiting.is_empty(), "one sitter holds a chair, others wait (%s, %s)" % [holder, str(waiting)])
	check(waiting.all(func(id): return bool(npcs.npcs[id].get("rest", false)) and int(npcs.npcs[id]["state"]) == npcs.STAND), "a sitter with no chair free stands and rests")
	check(bool(npcs.npcs[holder].get("rest", false)) and int(npcs.npcs[holder]["state"]) == npcs.SIT, "the sitter in the chair sits and rests")

	# A new package: the holder's day changes; it lets go of its chair and a waiting sitter takes it within two rest steps.
	npcs.npcs[holder]["schedule"] = _rep("work", 24)
	run(npcs, 0.8)
	var taken_by: String = ""

	for id in waiting:
		if str(npcs.npcs[id]["claims"].get("chair", "")) == chair:
			taken_by = id

	check(str(npcs.npcs[holder]["claims"].get("chair", "")) == "" and taken_by != "", "the freed chair is taken within 0.8 s (%s)" % taken_by)
	check(int(npcs.npcs[taken_by]["state"]) == npcs.WALK if taken_by != "" else false, "and the new sitter walks to it at once")

	# A knock-out: a resting NPC lies down on the next tick, not up to 0.3 s later.
	var out_id: String = str(waiting[-1]) if not waiting.is_empty() else ""

	if out_id != "" and out_id != taken_by:
		npcs.tick(0.1)
		npcs.tick(0.1)
		check(bool(npcs.npcs[out_id].get("rest", false)), "the sitter with no chair rests before the blow")
		npcs.knock_out(out_id, 5.0)
		npcs.tick(0.1)
		check(int(npcs.npcs[out_id]["state"]) == npcs.SLEEP, "a knock-out lays a resting NPC down on the next tick")
		run(npcs, 6.0)

	# A raid call: no NPC rests while the alarm lasts; every near NPC steps on the next tick.
	run(npcs, 2.0)
	var near: int = 0

	for id in npcs.npcs:
		var npc: Dictionary = npcs.npcs[id]

		if not bool(npc["dormant"]) and Vector2(npc["pos"].x - players[0].x, npc["pos"].z - players[0].z).length() <= float(npcs.cfg.get("near_m", 60.0)):
			near += 1

	npcs.on_raid(players[0] + Vector3(30.0, 0.0, 0.0))
	var from: int = npcs.ticks_run
	npcs.tick(0.1)
	check(npcs.ticks_run - from >= near, "a raid call: all %d near NPCs step at once (%d)" % [near, npcs.ticks_run - from])

	print("npc rest: %d failures" % failures)
	quit(1 if failures > 0 else 0)
