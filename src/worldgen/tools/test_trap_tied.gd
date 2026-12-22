extends SceneTree

# Traps and tied animals (audit 22 Dec 2026, /mnt/project-files/audit/animals/FINDINGS.md 1, 3, 6). A tame, coop or cage animal or one of Hob's
# horses ("hob" or "penned": its bowl or pen makes it again at once) is never taken by a snare or held by a pit or net: no endless meat or
# Live chickens. A held animal that bleeds to death frees its trap (a net hangs empty, E sets it again). An animal taken out by another one's
# step in the same tick does not end the whole tick.
#   godot --headless --path . --script res://src/worldgen/tools/test_trap_tied.gd      Prints "Test done: N pass, N fail".

const AnimalsScript := preload("res://src/stream/server_animals.gd")
const AT := Vector3(50.0, 10.0, 50.0)

var passes: int = 0
var failures: int = 0


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
		print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var a = AnimalsScript.new()
	a.ground_height = func(_x, _z): return 10.0
	a.blocked = func(_x, _z): return false
	a.player_positions = func(): return [AT + Vector3(3.0, 0.0, 0.0)]
	a.hour_now = func(): return 12.0
	a.game_seconds = func(): return 12.0 * 3600.0
	a.setup()
	a.traits = false

	for sp in a.cfg["species"]:
		a.cfg["species"][sp]["target_per_player"] = 0

	var c: Dictionary = {"hold_m": 0.35, "trap": 7}

	# Finding 3: tied animals step over snares and pits.
	for tie in ["hob", "penned"]:
		var r: int = a.spawn("rabbit", AT.x, AT.z, true)
		a.animals[r][tie] = true
		check(not a.snare(r) and a.animals.has(r), "a snare does not take a %s rabbit" % tie)
		check(not a.hold(r, AT, c) and not a.animals[r].has("held"), "a pit does not hold a %s rabbit" % tie)
		a.animals.erase(r)

	var wild: int = a.spawn("rabbit", AT.x, AT.z, true)
	check(a.hold(wild, AT, c) and a.animals[wild].has("held"), "a wild rabbit is still held")

	# Findings 1 and 6: the held rabbit bleeds to death in a tick; its trap is told. That call takes out the others (as a bite or a charge
	# would): the tick goes on past their ids, no error.
	var freed: Array = []
	var others: Array = []

	for n in 6:
		others.append(a.spawn("rabbit", AT.x + 1.0 + n, AT.z, true))

	a.trap_freed = func(trap: int, torn: bool) -> void:
		freed.append([trap, torn])

		for id in others:
			a.animals.erase(id)

	a.animals[wild]["held"]["trap"] = 7
	a.animals[wild]["wound"] = true
	a.animals[wild]["bleed"] = 1000.0
	var late: int = a.spawn("rabbit", AT.x - 2.0, AT.z, true)
	var stepped: bool = false

	for n in 20:
		a.tick(0.1)
		stepped = stepped or not a.animals.has(wild)

	check(stepped and freed.size() == 1 and int(freed[0][0]) == 7 and not bool(freed[0][1]), "a net's catch that bleeds to death frees the net (%s)" % str(freed))
	check(a.animals.has(late), "the tick goes on after others were taken out in it (without the guard the missing key is a script error, which the test runner fails)")

	# A tied animal walking over a set trap does not spring it (a tame horse would break a pit cover or tear a net and be thrown out).
	var passed: Array = []
	a.snare_pass = func(id, _sp, _was, _now): passed.append(id)
	a.trap_freed = Callable()
	var tame: int = a.spawn("deer", AT.x + 20.0, AT.z, true)
	a.animals[tame]["hob"] = Vector3(AT.x + 20.0, 10.0, AT.z)   # its home spot (a bowl, a pen)
	var free_deer: int = a.spawn("deer", AT.x + 25.0, AT.z, true)

	for n in 200:
		for id in [tame, free_deer]:
			if a.animals.has(id):
				a.animals[id]["acc"] = 10.0   # step every tick

		a.tick(0.1)

	check(not passed.has(tame), "a tied animal's step does not roll the traps")
	check(passed.has(free_deer) or not a.animals.has(free_deer), "a wild one's step still does (%d passes)" % passed.size())
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
