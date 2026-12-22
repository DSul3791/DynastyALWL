extends SceneTree

# G15 weekly world events, slice 1 (server_world_events.gd, data/creatures/world_events.json): once a game week, from the set hour of the set
# day, a living dragon is named to every player online with the way from each; no dragon: it tries each hour that day, then the week passes;
# the week told is saved, so a restart never tells it twice.
#   godot --headless --path . --script res://src/worldgen/tools/test_world_events.gd

const EventsScript := preload("res://src/stream/server_world_events.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeAnimals extends RefCounted:
	var animals: Dictionary = {}

	func species_def(sp: String) -> Dictionary:
		return {"gold_dragon": {"name": "Gold dragon", "talker": {"name": "Aurathrax"}}}.get(sp, {"name": sp})


func _init() -> void:
	var ev = EventsScript.new()
	ev.setup()
	check(int(ev.cfg.get("week_days", 0)) == 7 and int(ev.cfg.get("hour", -1)) == 18 and (ev.cfg.get("dragons", []) as Array).has("gold_dragon"), "the data loads: a 7-day week, from hour 18, the dragons")
	var fa: FakeAnimals = FakeAnimals.new()
	ev.animals = fa
	var clock: Array = [0.0]
	var heard: Array = []
	ev.game_seconds = func(): return clock[0]
	ev.peer_positions = func(): return {1: Vector3(0.0, 10.0, 0.0), 2: Vector3(4000.0, 10.0, 0.0)}
	ev.say = func(peer, text): heard.append([int(peer), str(text)])
	var day: float = 86400.0
	clock[0] = 7.0 * day + 17.0 * 3600.0   # week 1, day 0, 17:00
	ev.tick()
	check(heard.is_empty() and ev.told_week == -1, "before the hour: nothing")
	clock[0] = 7.0 * day + 18.0 * 3600.0
	ev.tick()
	check(heard.is_empty() and ev.told_week == -1, "no dragon alive at 18:00: nothing told, the week stays open")
	fa.animals[5] = {"id": 5, "sp": "gold_dragon", "pos": Vector3(2000.0, 50.0, 0.0)}
	ev.tick()
	check(heard.is_empty(), "the same hour: no second try")
	clock[0] = 7.0 * day + 19.0 * 3600.0
	ev.tick()
	check(heard.size() == 2 and str(heard[0][1]) == "Shepherds saw Aurathrax the Gold dragon in the sky, about 2 km east of you."
		and str(heard[1][1]) == "Shepherds saw Aurathrax the Gold dragon in the sky, about 2 km west of you." and ev.told_week == 1,
		"the next hour, a dragon lives: each player hears its name and the way from them (%s)" % str(heard))
	clock[0] = 7.0 * day + 22.0 * 3600.0
	ev.tick()
	clock[0] = 9.0 * day + 20.0 * 3600.0
	ev.tick()
	check(heard.size() == 2, "once a week: not again that day, nor on another day of the week")
	var copy = EventsScript.new()
	copy.setup()
	copy.load_state(JSON.parse_string(JSON.stringify(ev.save_state())))
	check(copy.told_week == 1, "the week told is saved and read back")
	copy.load_state(null)
	check(copy.told_week == -1, "no file: no week told")
	fa.animals.clear()
	clock[0] = 14.0 * day + 23.0 * 3600.0   # week 2, its last hour, still no dragon
	ev.tick()
	check(heard.size() == 2 and ev.told_week == 2, "no dragon all the day: the week passes untold at 23:00")
	print("world events: %d failures" % failures)
	quit(1 if failures > 0 else 0)
