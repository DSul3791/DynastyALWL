extends SceneTree

# Town contests (NEW_LOOPS.md idea 2; src/stream/server_contests.gd): posting an hour ahead, entry and fee, the road race (start at the board,
# out to the road's end and back, riders out), the fishing match (heaviest fish in range), prizes 60/30/10 with town workers' shares back to
# the funds, a player behind both town workers paid nothing, low funds post nothing, and a restart paying fees back.
#   godot --headless --path . --script res://src/worldgen/tools/test_contests.gd

const ContestsScript := preload("res://src/stream/server_contests.gd")

var failures: int = 0
var unix: float = 1.0e9
var town: Dictionary = {"id": "town_1", "name": "Oakford", "x": 0.0, "z": 0.0, "radius_m": 200.0, "funds_copper": 500, "stage": 0,
	"jobs": [{"kind": "road", "state": "done", "a": [10.0, 0.0], "b": [150.0, 0.0]}, {"kind": "road", "state": "open", "a": [150.0, 0.0], "b": [250.0, 0.0]}]}
var keys: Dictionary = {1: "ka", 2: "kb", 3: "kc"}
var at: Dictionary = {1: Vector3(2.0, 0.0, 0.0), 2: Vector3(3.0, 0.0, 0.0), 3: Vector3(500.0, 0.0, 0.0)}
var playing: Array = [1, 2, 3]
var purse: Dictionary = {1: 100, 2: 100, 3: 100}
var heard: Array = []
var on_horse: Dictionary = {}
var reps: Array = []


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make():
	var c = ContestsScript.new()
	c.towns = func() -> Array: return [town]
	c.board_at = func(_t) -> Variant: return Vector3.ZERO
	c.stage_of = func(_t) -> String: return "settlement"
	c.day_wages = func(_t) -> int: return 100
	c.add_funds = func(t, n: int) -> void: t["funds_copper"] = int(t["funds_copper"]) + n
	c.online = func() -> Array: return playing
	c.key_of = func(peer) -> String: return str(keys.get(peer, ""))
	c.name_of = func(key: String) -> String: return {"ka": "Ana", "kb": "Bo", "kc": "Cy"}.get(key, "?")
	c.position_of = func(peer) -> Variant: return at.get(peer, null)
	c.say = func(peer, text: String) -> void: heard.append([peer, text])
	c.take_coins = func(peer, n: int) -> bool:
		if int(purse[peer]) < n:
			return false

		purse[peer] = int(purse[peer]) - n
		return true
	c.add_coins = func(peer, n: int) -> void: purse[peer] = int(purse[peer]) + n
	c.riding = func(peer) -> bool: return bool(on_horse.get(peer, false))
	c.admin_on = func(_peer) -> bool: return false
	c.rep_step = func(peer, _t) -> void: reps.append(peer)
	c.now_s = func() -> float: return unix
	return c


func step(c, seconds: float) -> void:
	unix += seconds
	c.tick(1.0)


func said_to(peer: int, part: String) -> bool:
	return heard.any(func(h) -> bool: return int(h[0]) == peer and str(h[1]).contains(part))


func _init() -> void:
	var c = make()

	# Posting: the first contest is posted at once, an hour ahead; it is a road race (a finished road 150 m out).
	step(c, 0.0)
	var on: Dictionary = c.state["town_1"]["on"]
	check(str(on.get("kind", "")) == "race" and is_equal_approx(float(on["start"]), unix + 3600.0), "a road race is posted an hour ahead")
	check(said_to(1, "road race") and not said_to(3, "road race"), "players in the town's circle hear the posting; one far away does not")
	check(Vector2(float(on["turn"][0]), float(on["turn"][1])).is_equal_approx(Vector2(150.0, 0.0)), "the turn is the farthest finished road point")

	# Entry.
	check(c.enter(1, town).contains("You enter") and int(purse[1]) == 95, "Ana enters for 5 copper")
	check(c.enter(1, town).contains("already") and int(purse[1]) == 95, "one entry a character")
	purse[2] = 3
	check(c.enter(2, town).contains("costs 5") and not (on["entrants"] as Dictionary).has("kb"), "Bo cannot pay the fee")
	purse[2] = 100
	c.enter(2, town)
	c.enter(3, town)
	check(c.notice_lines(town)[0].contains("road race"), "the board's notices show the open contest")

	# The race: Cy is far from the board at the start and is out; Bo rides and is out; Ana runs out and back.
	step(c, 3000.0)
	check(said_to(1, "starts in 10 minutes"), "a last call 10 minutes before")
	step(c, 600.0)
	check(str(on["phase"]) == "running" and bool(on["entrants"]["kc"]["out"]), "Cy was not at the board at the start: out")
	on_horse[2] = true
	step(c, 0.25)
	check(bool(on["entrants"]["kb"]["out"]), "Bo rides: out")
	for x in [12.0, 24.0, 36.0, 48.0, 60.0, 72.0, 84.0, 96.0, 108.0, 120.0, 132.0, 146.0]:
		at[1] = Vector3(x, 0.0, 0.0)
		step(c, 2.0)
	check(int(on["entrants"]["ka"]["leg"]) == 1, "Ana reaches the turn")
	for x in [134.0, 122.0, 110.0, 98.0, 86.0, 74.0, 62.0, 50.0, 38.0, 26.0, 14.0, 4.0]:
		at[1] = Vector3(x, 0.0, 0.0)
		step(c, 2.0)
	# 300 m in about 50 s: ahead of both town workers (300 m at 3.0 and 2.6 m/s), so first. The race ends when all are home or out.
	check(c.state["town_1"]["on"].is_empty(), "the race ends when every runner is home or out")
	var pot: int = 15 + 20
	check(int(purse[1]) == 95 + floori(pot * 0.6), "Ana wins 60%% of the pot (%d)" % int(purse[1]))
	check(int(town["funds_copper"]) == 500 - 20 + (pot - floori(pot * 0.6)), "the town workers' shares and the rest go back to the funds (%d)" % int(town["funds_copper"]))
	check(reps.has(1), "beating both town workers gives a reputation step")
	check(str(c.state["town_1"]["results"][0]).contains("1st Ana"), "the result goes on the board")

	# The next contest: posted 7 real hours after the last posting; a fishing match (the kinds take turns).
	at[1] = Vector3(2.0, 0.0, 0.0)
	at[3] = Vector3(20.0, 0.0, 0.0)
	unix = float(c.state["town_1"]["next"]) - 1.0
	step(c, 1.0)
	on = c.state["town_1"]["on"]
	check(str(on.get("kind", "")) == "fish", "the next contest is a fishing match")
	c.enter(1, town)
	c.enter(3, town)
	step(c, 3600.0)
	c.fish_caught(1, 800, Vector3(300.0, 0.0, 0.0))
	c.fish_caught(1, 2500, Vector3(1500.0, 0.0, 0.0))
	c.fish_caught(3, 1000, Vector3(100.0, 0.0, 0.0))
	check(int(on["entrants"]["ka"]["score"]) == 800 and int(on["entrants"]["kc"]["score"]) == 1000, "the heaviest fish within 1 km counts; one far away does not")
	c.fish_caught(1, 1500, Vector3(300.0, 0.0, 0.0))
	var before: Dictionary = purse.duplicate()
	step(c, 1801.0)
	# Brann 1200 g, Pell 900 g: Ana 1500 g first, Brann second, Cy 1000 g third (behind Brann but ahead of Pell).
	pot = 10 + 20
	check(int(purse[1]) == int(before[1]) + floori(pot * 0.6), "Ana's 1.5 kg wins the fishing match")
	check(int(purse[3]) == int(before[3]) + floori(pot * 0.1), "Cy is third and gets 10%")
	check(not reps.has(3), "Cy did not beat both town workers: no reputation step")

	# A player behind both town workers gets nothing (a fishing match: the kinds' turn is set so).
	unix = float(c.state["town_1"]["next"])
	c.state["town_1"]["n"] = 1
	step(c, 0.0)
	c.enter(1, town)
	step(c, 3600.0)
	c.fish_caught(1, 1, Vector3(10.0, 0.0, 0.0))
	var ana_before: int = int(purse[1])
	var funds_before: int = int(town["funds_copper"])
	step(c, 1801.0)
	check(int(purse[1]) == ana_before and int(town["funds_copper"]) == funds_before + 5, "a player behind both town workers is paid nothing; the town keeps the fee (%d)" % int(town["funds_copper"]))

	# Low funds: nothing is posted.
	town["funds_copper"] = 50
	unix = float(c.state["town_1"]["next"])
	step(c, 0.0)
	check(c.state["town_1"]["on"].is_empty(), "funds under one day of wages: no contest")

	# A restart during a contest pays the fees back on joining.
	town["funds_copper"] = 500
	unix = float(c.state["town_1"]["next"])
	step(c, 0.0)
	c.enter(2, town)
	var saved: Variant = JSON.parse_string(JSON.stringify(c.save_state()))
	var d = make()
	d.load_state(saved)
	check(d.state["town_1"]["on"].is_empty() and int(d.owed.get("kb", 0)) == 5, "a restart calls the contest off and owes Bo his fee")
	var bo_before: int = int(purse[2])
	d.joined(2)
	check(int(purse[2]) == bo_before + 5, "Bo gets the fee back when he comes in")

	# Nobody enters: nothing happens at the start.
	unix = float(d.state["town_1"]["next"])
	step(d, 0.0)
	step(d, 3601.0)
	check(d.state["town_1"]["on"].is_empty(), "nobody entered: the contest is called off quietly")

	print("test_contests: ", "PASS" if failures == 0 else "%d FAILURES" % failures)
	quit(1 if failures > 0 else 0)
