extends SceneTree

# G15 weekly world events, slice 1 (server_world_events.gd, data/creatures/world_events.json): once a game week, from the set hour of the set
# day, a living dragon is named to every player online with the way from each; no dragon: it tries each hour that day, then the week passes;
# the week told is saved, so a restart never tells it twice.
#   godot --headless --path . --script res://src/worldgen/tools/test_world_events.gd

const EventsScript := preload("res://src/stream/server_world_events.gd")
const TradePricesScript := preload("res://src/shared/trade_prices.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeAnimals extends RefCounted:
	var animals: Dictionary = {}

	func species_def(sp: String) -> Dictionary:
		return {"gold_dragon": {"name": "Gold dragon", "talker": {"name": "Aurathrax"}}}.get(sp, {"name": sp})


class RowAnimals extends FakeAnimals:
	var equator_row: int = 0
	var row_of: Callable = func(pos: Vector3) -> int: return floori(pos.z / 15360.0)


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
	var saves: Array = [0]
	ev.save_soon = func(): saves[0] += 1
	clock[0] = 7.0 * day + 22.0 * 3600.0
	ev.tick()
	clock[0] = 9.0 * day + 20.0 * 3600.0
	ev.tick()
	check(heard.size() == 2, "once a week: not again that day, nor on another day of the week")
	var copy = EventsScript.new()
	copy.setup()
	copy.load_state(JSON.parse_string(JSON.stringify(ev.save_state())))
	check(copy.told_week == 1 and str(copy.last_seen) == str({"gold_dragon": [2000.0, 0.0, 236.0]}), "the week told and where the dragon was last seen are saved and read back (%s)" % str(copy.last_seen))
	copy.load_state(null)
	check(copy.told_week == -1, "no file: no week told")
	fa.animals.clear()   # nobody near it any more: the wild dragon is gone from the server (animals live only near players)
	clock[0] = 14.0 * day + 18.0 * 3600.0   # week 2
	ev.tick()
	check(heard.size() == 4 and str(heard[2][1]) == "Shepherds saw Aurathrax the Gold dragon in the sky, about 2 km east of you." and ev.told_week == 2 and saves[0] == 1,
		"next week, no dragon near anyone: it is named where it was last seen, and a save is asked for (%s)" % str(heard.slice(2)))
	ev.last_seen["silver_dragon"] = [0.0, 3000.0, float(14 * 24 + 20)]   # a Silver seen after the Gold
	fa.animals[6] = {"id": 6, "sp": "silver_dragon", "pos": Vector3(0.0, 50.0, -1000.0)}
	ev.told_week = 1
	ev._tried_hour = -1
	ev.tick()
	check(heard.size() == 6 and str(heard[4][1]).ends_with("the silver_dragon in the sky, about 1 km north of you."), "a Silver alive now is named, though the Gold was seen before (%s)" % str(heard.slice(4)))
	fa.animals.clear()
	ev.last_seen["silver_dragon"] = [0.0, 3000.0, float(14 * 24 + 20)]
	ev.told_week = 1
	ev._tried_hour = -1
	ev.tick()
	check(heard.size() == 8 and str(heard[6][1]).ends_with("about 3 km south of you."), "none alive: the one seen last (the Silver), not the first in the list (%s)" % str(heard.slice(6)))
	var fresh = EventsScript.new()
	fresh.setup()
	fresh.animals = FakeAnimals.new()
	fresh.game_seconds = func(): return clock[0]
	fresh.peer_positions = ev.peer_positions
	fresh.say = ev.say
	clock[0] = 21.0 * day + 23.0 * 3600.0   # week 3, its last hour, no dragon ever seen on this server
	fresh.tick()
	check(heard.size() == 8 and fresh.told_week == 3, "no dragon ever seen: nothing told, and the week passes at 23:00")
	# G9 the Harvest Festival: its day (259 from 0, the HUD's 260) tells everyone once a game year; food trades at x1.25 that day only, both ways.
	var hv = EventsScript.new()
	hv.setup()
	var heard2: Array = []
	hv.game_seconds = func(): return clock[0]
	hv.peer_positions = ev.peer_positions
	hv.say = func(peer, text): heard2.append([int(peer), str(text)])
	clock[0] = (365.0 + 258.0) * day + 23.0 * 3600.0
	hv.tick()
	check(heard2.is_empty(), "the day before the festival: nothing")
	clock[0] = (365.0 + 259.0) * day + 3.0 * 3600.0
	hv.tick()
	clock[0] = (365.0 + 259.0) * day + 4.0 * 3600.0
	hv.tick()
	check(heard2.size() == 2 and str(heard2[0][1]) == "Today is the Harvest Festival! Food fetches a quarter more at every trader until midnight." and hv.told_year == 1, "the festival day: every player hears it once (%s)" % str(heard2))
	var hv2 = EventsScript.new()
	hv2.load_state(JSON.parse_string(JSON.stringify(hv.save_state())))
	check(hv2.told_year == 1, "the festival year told is saved")
	var hq = EventsScript.new()   # survival audit 22 Dec 2026: nobody online_q at the day's first hour must not use up the year's line
	hq.setup()
	var heard_q: Array = []
	var online_q: Array = [{}]
	hq.game_seconds = func(): return clock[0]
	hq.peer_positions = func(): return online_q[0]
	hq.say = func(peer, text): heard_q.append([int(peer), str(text)])
	clock[0] = (365.0 + 259.0) * day + 3.0 * 3600.0
	hq.tick()
	online_q[0] = {1: Vector3.ZERO}
	clock[0] = (365.0 + 259.0) * day + 9.0 * 3600.0
	hq.tick()
	check(heard_q.size() == 1 and hq.told_year == 1, "the festival day with nobody online at first: the first player on later that day hears it (%s)" % str(heard_q))
	var stew: Dictionary = {"kind": "food", "value": 8}
	var axe: Dictionary = {"kind": "tool", "value": 40}
	check(is_equal_approx(TradePricesScript.festival_mult(stew, (365.0 + 259.0) * day + 12.0 * 3600.0), 1.25) and is_equal_approx(TradePricesScript.festival_mult(stew, (365.0 + 260.0) * day), 1.0)
		and is_equal_approx(TradePricesScript.festival_mult(axe, 259.0 * day), 1.0), "food trades at x1.25 on the festival day only; a tool never")
	# G9 winter: a week before winter, and its first whole day, every player hears the season line once a game year; saved.
	var wl = EventsScript.new()
	wl.setup()
	wl.animals = RowAnimals.new()
	var heard3: Array = []
	wl.game_seconds = func(): return clock[0]
	var nobody: Array = [true]
	wl.peer_positions = func(): return {} if nobody[0] else {1: Vector3(0.0, 10.0, 71364.0), 2: Vector3(4000.0, 10.0, 71364.0), 3: Vector3(0.0, 10.0, -71364.0)}
	clock[0] = (365.0 + 266.0) * day
	wl.tick()
	check(heard3.is_empty() and not wl.told_lines.has("266"), "nobody online on the warning day: not yet told")
	nobody[0] = false
	wl.say = func(peer, text): heard3.append([int(peer), str(text)])
	clock[0] = (365.0 + 265.0) * day + 23.0 * 3600.0
	wl.tick()
	check(heard3.is_empty(), "the day before the winter warning: nothing")
	clock[0] = (365.0 + 266.0) * day + 1.0 * 3600.0
	wl.tick()
	clock[0] = (365.0 + 266.0) * day + 2.0 * 3600.0
	wl.tick()
	check(heard3.size() == 2 and str(heard3[0][1]).begins_with("The geese are flying south.") and int(wl.told_lines.get("266", -1)) == 1 and heard3.all(func(h): return int(h[0]) != 3), "a week before winter: every player in autumn hears it once, none across the equator (%s)" % str(heard3))
	var wl2 = EventsScript.new()
	wl2.setup()
	wl2.animals = RowAnimals.new()
	wl2.load_state(JSON.parse_string(JSON.stringify(wl.save_state())))
	wl2.game_seconds = func(): return clock[0]
	wl2.peer_positions = wl.peer_positions
	wl2.say = wl.say
	clock[0] = (365.0 + 266.0) * day + 3.0 * 3600.0
	wl2.tick()
	check(heard3.size() == 2, "the warning told is saved: a restart does not tell it again")
	clock[0] = (365.0 + 274.0) * day + 1.0 * 3600.0
	wl2.tick()
	check(heard3.size() == 4 and str(heard3[2][1]).begins_with("Winter has come."), "the first whole day of winter: every player in winter hears it, none across the equator")

	# G15 slice 2: the pedlar visits on day 3 of the week, 8 to 20; the arrival line once a week, saved.
	var pd = EventsScript.new()
	pd.setup()
	pd.animals = RowAnimals.new()
	pd.game_seconds = func(): return clock[0]
	var heard4: Array = []
	pd.peer_positions = func(): return {1: Vector3.ZERO, 2: Vector3(100.0, 0.0, 0.0)}
	pd.say = func(peer, text): heard4.append([int(peer), str(text)])
	var pedlar_line: String = str(pd.cfg.get("pedlar", {}).get("line", ""))
	clock[0] = 31.0 * day + 7.0 * 3600.0   # week 4, day 3, 07:00
	pd.tick()
	check(not pd.visiting("odran") and heard4.is_empty(), "07:00 on his day: not here yet, no line")
	clock[0] = 31.0 * day + 8.0 * 3600.0
	pd.tick()
	check(pd.visiting("odran") and not pd.visiting("hob") and heard4.size() == 2 and heard4.all(func(h): return str(h[1]) == pedlar_line and pedlar_line.contains("Odran")), "08:00: he is here, every player online hears it (%s)" % str(heard4))
	clock[0] = 31.0 * day + 12.0 * 3600.0
	pd.tick()
	var pd2 = EventsScript.new()
	pd2.setup()
	pd2.animals = RowAnimals.new()
	pd2.load_state(JSON.parse_string(JSON.stringify(pd.save_state())))
	pd2.game_seconds = func(): return clock[0]
	pd2.peer_positions = pd.peer_positions
	pd2.say = pd.say
	clock[0] = 31.0 * day + 13.0 * 3600.0
	pd2.tick()
	check(heard4.size() == 2 and pd2.told_pedlar == 4, "told once a week, also after a restart (%d)" % heard4.size())
	clock[0] = 31.0 * day + 20.0 * 3600.0
	check(not pd2.visiting("odran"), "20:00: gone")
	clock[0] = 32.0 * day + 10.0 * 3600.0
	check(not pd2.visiting("odran"), "the next day: gone")
	clock[0] = 38.0 * day + 9.0 * 3600.0   # week 5, day 3
	pd2.tick()
	check(pd2.visiting("odran") and heard4.size() == 4, "the next week: back, told again")
	print("world events: %d failures" % failures)
	quit(1 if failures > 0 else 0)
