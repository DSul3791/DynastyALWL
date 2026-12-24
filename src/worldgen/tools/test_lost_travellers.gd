extends SceneTree

# Lost travellers (src/stream/server_lost.gd, LOST_TRAVELLERS_PLAN.md v2): a search starts after the gap; the route is dry, in range and
# fixed pay 25 to 43; the prints are laid as marks; Edda tells the way; "Follow me" only from beside him; "Wait!" when the leader is far;
# "I cannot swim" at deep water; a rest after 10 min with no progress; the pay split with "I am with" players at home; prints taken
# away; an unled search ends at the time limit and he leaves only out of sight.
#   godot --headless --path . --script res://src/worldgen/tools/test_lost_travellers.gd

const LostScript := preload("res://src/stream/server_lost.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")
const TrailSignsScript := preload("res://src/client/trail_signs.gd")


class FakeTalk:
	var flags: Dictionary = {}   # key -> npc -> flag -> true
	var trees: Dictionary = {}

	func flags_of(key: String, npc_id: String) -> Dictionary:
		return flags.get(key, {}).get(npc_id, {})

	func set_flag(key: String, npc_id: String, flag: String) -> void:
		if not flags.has(key):
			flags[key] = {}

		if not flags[key].has(npc_id):
			flags[key][npc_id] = {}

		flags[key][npc_id][flag] = true

	func clear_flag(key: String, npc_id: String, flag: String) -> void:
		flags.get(key, {}).get(npc_id, {}).erase(flag)

	func add_tree(npc_id: String, tree: Dictionary) -> void:
		trees[npc_id] = tree


var failures: int = 0
var at: Dictionary = {1: Vector3(5.0, 0.0, 0.0), 2: Vector3(-5.0, 0.0, 0.0)}
var keys: Dictionary = {1: "ka", 2: "kb"}
var purse: Dictionary = {1: 0, 2: 0}
var heard: Array = []
var marks: Dictionary = {}
var water_x: Vector2 = Vector2(INF, INF)   # x band of deep water (none at first)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func said(peer: int, part: String) -> bool:
	for row in heard:
		if int(row[0]) == peer and str(row[1]).contains(part):
			return true

	return false


func _init() -> void:
	var npcs = NpcsScript.new()
	npcs.ground_height = func(_x, _z) -> float: return 0.0
	npcs.blocked = func(x, _z) -> bool: return float(x) >= water_x.x and float(x) <= water_x.y
	var talk: FakeTalk = FakeTalk.new()
	var l = LostScript.new()
	l.setup()
	l.cfg["gap_s"] = 10.0
	l.cfg["limit_s"] = 100000.0
	l.rng.seed = 7
	l.npcs = npcs
	l.dialogue = talk
	l.homes = func() -> Array: return [{"id": "camp", "x": 0.0, "z": 0.0, "r": 20.0, "teller": "Edda"}]
	l.online = func() -> Array: return [1, 2]
	l.key_of = func(peer) -> String: return str(keys.get(peer, ""))
	l.name_of = func(peer) -> String: return {1: "Ana", 2: "Bo"}.get(peer, "?")
	l.position_of = func(peer) -> Variant: return at.get(peer, null)
	l.say = func(peer, text: String) -> void: heard.append([peer, text])
	l.add_coins = func(peer, n: int) -> void: purse[peer] = int(purse[peer]) + n
	l.practice = func(_peer, _what) -> void: pass
	l.ground_ready = func(_x, _z) -> bool: return true
	l.height = func(_x, _z) -> float: return 0.0
	l.wet = func(_x, _z) -> bool: return false
	l.no_go = func(_x, _z) -> bool: return false
	l.lay_marks = func(key: String, rows: Array) -> void: marks[key] = rows
	l.clear_marks = func(key: String) -> void: marks.erase(key)

	# The start and the route.
	for _n in 100:
		l.tick(0.2)

	check(l.searches.has("lost_camp_1"), "a search starts after the gap")
	var s: Dictionary = l.searches.get("lost_camp_1", {})
	check(str(s.get("state", "")) == "out", "the route is laid and he is out (%s)" % str(s.get("state", "")))
	var route: PackedVector2Array = s.get("route", PackedVector2Array())
	var length: float = float(route.size() - 1) * 9.0
	check(length >= 250.0 and length < 709.0, "the route is 250 to 700 m (%.0f)" % length)
	check(int(s.get("pay", 0)) >= 25 and int(s.get("pay", 0)) <= 43, "the pay is 25 to 43 copper (%d)" % int(s.get("pay", 0)))
	var npc: Dictionary = npcs.npcs.get("lost_camp_1", {})
	check(not npc.is_empty() and npc.has("ghost") and bool(npc["placed"]) and not bool(npc.get("hidden", false)), "he is placed, flagged so nothing saves him")
	check(route.size() > 0 and Vector2(npc["pos"].x, npc["pos"].z).distance_to(route[route.size() - 1]) < 0.1, "he stands at the route's end")
	check(marks.has("lost_camp_1") and (marks["lost_camp_1"] as Array).size() == ceili(float(route.size()) / 15.0), "the prints are laid, a mark every 15 steps")
	check(said(1, "is not back"), "the camp hears he is lost")
	var far: float = 0.0

	for row in marks.get("lost_camp_1", []):
		for t in row[1]:
			far = maxf(far, Vector2(float(t[0]), float(t[2])).length())

	check(far < 100.0, "every print is within 100 m of its mark, so it is sent (%.0f m)" % far)
	check(talk.trees.has("lost_camp_1"), "he has a talk")

	# Edda tells the way.
	talk.set_flag("ka", "edda", "lost_ask")
	l.tick(0.2)
	check(said(1, "left by the") and s["asked"].has("ka"), "Edda tells the way and remembers who asked")
	check(not talk.flags_of("ka", "edda").has("lost_ask"), "Edda's flag is cleared")

	# The call, near him.
	var spot: Vector3 = npc["pos"]
	at[2] = spot + Vector3(60.0, 0.0, 0.0)
	s["called"] = -INF
	l.tick(0.2)
	check(said(2, "call for help to the west"), "a player 60 m east hears the call to the west")

	# "Follow me" from far away does nothing; from beside him it does.
	talk.set_flag("ka", "lost_camp_1", "lead")
	l.tick(0.2)
	check(int(s["leader"]) == 0, "an old 'Follow me' from far away does nothing")
	at[2] = spot + Vector3(-5.0, 0.0, 0.0)
	talk.set_flag("kb", "lost_camp_1", "with")
	l.tick(0.2)
	check(not s["with"].has("kb"), "'I am with' counts for nothing while nobody leads")
	at[1] = spot + Vector3(5.0, 0.0, 0.0)
	talk.set_flag("ka", "lost_camp_1", "lead")
	l.tick(0.2)
	check(int(s["leader"]) == 1, "'Follow me' from beside him makes Ana the leader")
	at[2] = spot + Vector3(-5.0, 0.0, 0.0)
	talk.set_flag("kb", "lost_camp_1", "with")
	l.tick(0.2)
	check(s["with"].has("kb"), "Bo is with Ana, far from home")

	# Far: "Wait!" and he does not move.
	at[1] = spot + Vector3(60.0, 0.0, 0.0)
	l.tick(0.2)
	check(said(1, "Wait!") and npc["pos"].distance_to(spot) < 0.5, "the leader 60 m off: he waits and calls")

	# Deep water between: he will not swim.
	at[1] = spot + Vector3(20.0, 0.0, 0.0)
	water_x = Vector2(spot.x + 1.0, spot.x + 30.0)
	s["path"] = []
	s["said"] = -INF
	l.tick(0.2)
	check(said(1, "I cannot swim"), "deep water: he says he cannot swim")
	water_x = Vector2(INF, INF)

	# No progress for 10 min: he rests and the lead ends.
	for _n in 610:
		l.tick(1.0)

	check(int(s["leader"]) == 0 and said(1, "I must rest"), "no progress for 10 min: he rests and the lead ends")

	# Lead him home: Ana walks to the camp at 3 m/s, Bo keeps near him.
	at[1] = npc["pos"] + Vector3(3.0, 0.0, 0.0)
	talk.set_flag("ka", "lost_camp_1", "lead")
	l.tick(0.2)
	check(int(s["leader"]) == 1, "the lead can be taken again")
	var start_d: float = Vector2(npc["pos"].x, npc["pos"].z).length()

	for _n in 4000:
		if str(s["state"]) != "out":
			break

		var p: Vector3 = at[1]
		var to_home: Vector2 = -Vector2(p.x, p.z)

		if to_home.length() > 5.0 and Vector2(p.x - npc["pos"].x, p.z - npc["pos"].z).length() < 15.0:
			var stepped: Vector2 = Vector2(p.x, p.z) + to_home.normalized() * 0.6
			at[1] = Vector3(stepped.x, 0.0, stepped.y)

		at[2] = npc["pos"] + Vector3(-4.0, 0.0, 0.0)
		l.tick(0.2)

	check(str(s["state"]) != "out", "he reaches home (from %.0f m, now %.0f m)" % [start_d, Vector2(npc["pos"].x, npc["pos"].z).length()])
	var share: int = floori(float(s["pay"]) / 2.0)
	check(int(purse[1]) == share and int(purse[2]) == share, "Ana and Bo each get half the pay (%d, %d of %d)" % [int(purse[1]), int(purse[2]), int(s["pay"])])
	check(said(1, "is home. Ana brought him"), "those who asked hear he is home")
	check(not marks.has("lost_camp_1"), "the prints are taken away")
	check(not bool(npc.get("hidden", false)), "he stays while players see him")
	at[1] = Vector3(500.0, 0.0, 500.0)
	at[2] = Vector3(500.0, 0.0, 500.0)
	l.tick(0.2)
	check(bool(npc.get("hidden", false)) and str(s["state"]) == "done", "out of sight he leaves the game")

	# The next search, never led: it ends at the time limit.
	at[1] = Vector3(5.0, 0.0, 0.0)
	at[2] = Vector3(-5.0, 0.0, 0.0)

	for _n in 100:
		l.tick(0.2)

	var s2: Dictionary = l.searches.get("lost_camp_1", {})
	check(str(s2.get("state", "")) == "out" and s2 != s, "a new search starts after the gap")
	talk.set_flag("kb", "edda", "lost_ask")
	l.tick(0.2)
	heard.clear()
	l.cfg["limit_s"] = 100.0

	for _n in 110:
		l.tick(1.0)

	check(said(2, "found his way back by himself"), "unled, the search ends at the time limit")
	check(purse[2] == share, "nobody is paid when he finds his own way")

	# Slice 2, a town with an inn: the route leaves the town's own ring; the innkeeper tells the way; the town remembers the rescuer.
	var reps: Array = []
	var t2 = LostScript.new()
	t2.setup()
	t2.cfg["gap_s"] = 10.0
	t2.rng.seed = 11
	t2.npcs = npcs
	t2.dialogue = talk
	t2.homes = func() -> Array: return [{"id": "town_1", "x": 5000.0, "z": 0.0, "r": 200.0, "teller": "Maud", "place": "town", "rep": "town:town_1"}]
	t2.online = func() -> Array: return [1, 2]
	t2.key_of = l.key_of
	t2.name_of = l.name_of
	t2.position_of = l.position_of
	t2.say = l.say
	t2.add_coins = l.add_coins
	t2.rep_step = func(peer, rep_key: String) -> void: reps.append([peer, rep_key])
	t2.ground_ready = l.ground_ready
	t2.height = l.height
	t2.wet = l.wet
	t2.no_go = func(x, z) -> bool: return Vector2(float(x) - 5000.0, float(z)).length() <= 230.0   # the town's own ring
	t2.lay_marks = l.lay_marks
	t2.clear_marks = l.clear_marks
	at[1] = Vector3(5010.0, 0.0, 0.0)

	for _n in 100:
		t2.tick(0.2)

	var s3: Dictionary = t2.searches.get("lost_town_1_1", {})
	check(str(s3.get("state", "")) == "out", "a man lost from a town: the route leaves the town's own ring (%s)" % str(s3.get("state", "")))
	check(t2.word_at("ka", Vector3(5020.0, 0.0, 0.0)).contains("the town's") and s3.get("asked", {}).has("ka"), "the innkeeper tells the way first")
	check(t2.word_at("ka", Vector3(0.0, 0.0, 0.0)) == "", "nothing at another place")
	var man: Dictionary = npcs.npcs["lost_town_1_1"]
	man["pos"] = Vector3(5210.0, 0.0, 0.0)
	at[1] = Vector3(5215.0, 0.0, 0.0)
	at[2] = Vector3(5205.0, 0.0, 0.0)
	s3["leader"] = 1
	s3["progress"] = 1.0e9
	talk.set_flag("kb", "lost_town_1_1", "with")
	t2.tick(0.2)
	check(not s3["with"].has("kb"), "'I am with' at the town's edge counts for nothing")
	t2._end(s3, [1], true)
	check(reps.size() == 1 and str(reps[0][1]) == "town:town_1", "the town remembers who brought him home")

	# The client (slice 1b): a mark's prints become boot signs, seen within the Tracking reach; gone with the mark.
	var signs = TrailSignsScript.new()
	signs.set_boots(7, [[Vector3(10.0, 0.0, 0.0), 0.0], [Vector3(40.0, 0.0, 0.0), 90.0]])
	var near: Array = TrailSignsScript.boots_near(signs.boots, Vector2.ZERO, TrailSignsScript.reach_m(1, signs.cfg))
	check(near.size() == 1 and str(near[0][0]) == "boot", "untrained, only the print within 15 m is a sign")
	check(TrailSignsScript.boots_near(signs.boots, Vector2.ZERO, TrailSignsScript.reach_m(100, signs.cfg) + 15.0).size() == 2, "a master tracker sees farther")
	check(absf(float(signs.boots[7][1][1])) < 0.01, "a print turned 90 degrees lies along +x")
	signs.ground_height = func(x, z) -> float: return -0.05 * float(x) - 0.05 * float(z)
	var laid: Dictionary = {"print": []}
	signs._lay("boot", Vector2(10.0, 4.0), 0.0, laid)
	check((laid["print"] as Array).size() == 1 and absf(float((laid["print"][0][0] as Vector3).y) - (-0.7 + TrailSignsScript.BOOT_LIFT_M)) < 0.001, "on a slope a boot print lies on the ground under it")
	signs.set_boots(7, [])
	check(signs.boots.is_empty(), "the prints go with their mark")
	signs.free()

	if failures == 0:
		print("test_lost_travellers: PASS")
	else:
		print("test_lost_travellers: FAIL (%d)" % failures)

	quit(1 if failures > 0 else 0)
