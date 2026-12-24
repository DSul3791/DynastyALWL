extends SceneTree

# G15 weekly world events, slice 1 (server_world_events.gd, data/creatures/world_events.json): once a game week, from the set hour of the set
# day, a living dragon is named to every player online with the way from each; no dragon: it tries each hour that day, then the week passes;
# the week told is saved, so a restart never tells it twice.
#   godot --headless --path . --script res://src/worldgen/tools/test_world_events.gd

const EventsScript := preload("res://src/stream/server_world_events.gd")
const BanditsScript := preload("res://src/stream/server_bandits.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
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


class FakeTable extends RefCounted:
	func number_of(id: String) -> int:
		return 1517 if id == "iron_chunk" else 0


class FakeItems extends RefCounted:
	var table := FakeTable.new()
	var dry: bool = false   # false: every spot is sea
	var lake: bool = false  # true: dry ground, but under a lake
	var dropped: Array = []   # [number, count, position, lifetime]
	var ground_height: Callable
	var water_depth_at: Callable

	func _init() -> void:
		ground_height = _ground
		water_depth_at = _water

	func _ground(_x: float, _z: float) -> float:
		return 12.0 if dry else -4.0

	var water_asks: int = 0

	func _water(_at: Vector3) -> float:
		water_asks += 1
		return 1.5 if lake else 0.0

	var fires: Dictionary = {}   # world id -> position
	var next_fire: int = 900
	var left_near: int = -1      # count_near answer; -1: the sum of what was dropped

	func lay_star_glow(at: Vector3) -> int:
		next_fire += 1
		fires[next_fire] = at
		return next_fire

	func star_glow_there(id: int) -> bool:
		return fires.has(id)

	func clear_bandit_camp(key: String, ids: Array) -> void:
		if key == "star":
			for id in ids:
				fires.erase(id)

	func count_near(number: int, _at: Vector3, _r: float) -> int:
		if left_near >= 0:
			return left_near

		var n: int = 0

		for d in dropped:
			n += int(d[1]) if int(d[0]) == number else 0

		return n

	func drop_world_made(number: int, count: int, position: Vector3, lifetime_s: float = 0.0) -> bool:
		dropped.append([number, count, position, lifetime_s])
		return true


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
	check(heard2.size() == 2 and str(heard2[0][1]) == "Today is the Harvest Festival! Food fetches more at every trader until midnight." and hv.told_year == 1, "the festival day: every player hears it once (%s)" % str(heard2))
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
	# Town audit 2 T3: what a trader pays on the festival day stays under the cheapest a shelf asks on a normal day (1.05 x 0.85 = 0.8925).
	var fday: float = (365.0 + 259.0) * day + 12.0 * 3600.0
	check(0.87 * TradePricesScript.festival_get_mult(stew, fday, 0.87) < 0.8925 and is_equal_approx(TradePricesScript.festival_get_mult(stew, fday, 0.55), 1.25)
		and is_equal_approx(TradePricesScript.festival_get_mult(stew, fday, 0.9), 1.0) and is_equal_approx(TradePricesScript.festival_get_mult(stew, fday + day, 0.87), 1.0),
		"festival pay: top standing (0.87) is capped under the cheapest shelf (food bought the day before sells at no gain); a low standing (0.55) keeps the full x1.25; never below x1")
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
	# G15 slice 3: the falling star. Night hours of days 5 and 6 of the week, at the first with a player online; dry land 400..900 m from one
	# player; 6..10 Iron chunks in 3 piles, 7 game days; the way to every player; once a week, saved.
	var st = EventsScript.new()
	st.setup()
	st.rng.seed = 7
	var fi: FakeItems = FakeItems.new()
	st.items = fi
	st.game_seconds = func(): return clock[0]
	var heard5: Array = []
	var online: Dictionary = {1: Vector3(1000.0, 10.0, 1000.0), 2: Vector3(3000.0, 10.0, 1000.0)}
	st.peer_positions = func(): return online
	st.say = func(peer, text): heard5.append([int(peer), str(text)])
	fi.dry = true

	for at in [[32.0, 21.0], [33.0, 5.0], [33.0, 12.0], [33.0, 19.0]]:   # day 4 night; day 5 at 05:00, noon, 19:00
		clock[0] = float(at[0]) * day + float(at[1]) * 3600.0
		st.tick()

	check(fi.dropped.is_empty() and heard5.is_empty(), "never on another day of the week, nor by day on its day (05:00, noon, 19:00)")
	fi.dry = false
	clock[0] = 33.0 * day + 20.0 * 3600.0
	st.tick()
	check(fi.dropped.is_empty() and heard5.is_empty() and st.told_star != 4, "20:00 but only sea round the player: no star, the week stays open")
	fi.dry = true
	fi.lake = true
	clock[0] = 33.0 * day + 21.0 * 3600.0
	st.tick()
	check(fi.dropped.is_empty() and st.told_star != 4, "never into a lake or a river")
	check(fi.water_asks >= 12, "the lake spots were looked at and refused (%d)" % fi.water_asks)
	fi.lake = false
	clock[0] = 33.0 * day + 22.0 * 3600.0
	st.tick()
	var total: int = 0
	var centre: Vector3 = Vector3(float(st.star[0]), 12.0, float(st.star[1])) if st.star.size() == 3 else Vector3.ZERO   # the spot (the fire); the pieces lie round it
	var near_one: bool = false

	for d in fi.dropped:
		total += int(d[1])

	for peer in online:
		var dist: float = Vector2(centre.x - online[peer].x, centre.z - online[peer].z).length()
		near_one = near_one or (dist >= 400.0 and dist <= 900.0)

	check(fi.dropped.size() == 3 and total >= 6 and total <= 10 and fi.dropped.all(func(d): return int(d[0]) == 1517 and is_equal_approx(float(d[3]), 25200.0) and Vector2(d[2].x - centre.x, d[2].z - centre.z).length() <= 6.01 and is_equal_approx(d[2].y, 12.0)), "22:00 on dry land: 6..10 Iron chunks in 3 piles up to 6 m apart, on the ground, 7 game days (%s)" % str(fi.dropped))
	check(near_one, "the star falls 400..900 m from one player online")
	var star_line: String = str(st.cfg.get("star", {}).get("line", ""))
	var ways_ok: bool = heard5.size() == 2

	for h in heard5:
		var at: Vector3 = online[int(h[0])]
		ways_ok = ways_ok and str(h[1]) == star_line % BanditsScript.way_words(Vector2(at.x, at.z), Vector2(centre.x, centre.z))

	check(ways_ok and str(heard5[0][1]) != str(heard5[1][1]), "every player online hears it with the way from that player (%s)" % str(heard5))
	check(st.told_star == 4 and st.star.size() == 3, "the week is told and the spot kept")
	check(fi.fires.size() == 1 and Vector2(fi.fires.values()[0].x - centre.x, fi.fires.values()[0].z - centre.z).length() < 0.2, "a fire burns at the impact (seen from far at night)")
	var st2 = EventsScript.new()
	st2.setup()
	st2.load_state(JSON.parse_string(JSON.stringify(st.save_state())))
	st2.items = fi
	st2.game_seconds = st.game_seconds
	st2.peer_positions = st.peer_positions
	st2.say = st.say
	clock[0] = 34.0 * day + 21.0 * 3600.0   # week 4, day 6, night
	st2.tick()
	check(fi.dropped.size() == 3 and heard5.size() == 2 and st2.told_star == 4 and st2.star.size() == 3 and is_equal_approx(float(st2.star[0]), float(st.star[0])) and is_equal_approx(float(st2.star[2]), float(st.star[2])), "once a week, also after a restart (%d %d %d %s %s)" % [fi.dropped.size(), heard5.size(), st2.told_star, str(st2.star), str(st.star)])
	check(fi.fires.size() == 2 and st2.star_fire > 0 and fi.fires.has(st2.star_fire), "after a restart the fire is laid again (the old one was not saved)")
	fi.fires.erase(st.star_fire)
	var old_online: Dictionary = online.duplicate()
	online.clear()
	online[1] = Vector3(centre.x + 100.0, 10.0, centre.z)
	clock[0] = 34.0 * day + 22.0 * 3600.0
	st2.tick()
	check(fi.fires.size() == 1 and st2.star.size() == 3, "a player 100 m off, pieces left: the fire burns on")
	fi.left_near = 0
	online[1] = Vector3(centre.x + 900.0, 10.0, centre.z)
	clock[0] = 34.0 * day + 23.0 * 3600.0
	st2.tick()
	check(fi.fires.is_empty() and st2.star.is_empty() and st2.star_fire == -1, "the last piece taken (the player gone again): the fire goes out, the fall is over")
	online.clear()   # nobody online: no new fall in week 5 from st3
	var st3 = EventsScript.new()
	st3.setup()
	st3.load_state(JSON.parse_string(JSON.stringify(st.save_state())))
	st3.items = fi
	st3.game_seconds = st.game_seconds
	st3.peer_positions = st.peer_positions
	fi.left_near = -1   # pieces still lie there: only the age ends the fall
	clock[0] = st3.star[2] * 3600.0 + 1.0 * 3600.0
	st3.tick()
	check(fi.fires.size() == 1 and fi.fires.has(st3.star_fire), "an hour after the fall, pieces left: the fire burns")
	clock[0] = st3.star[2] * 3600.0 + 168.0 * 3600.0
	st3.tick()
	check(fi.fires.is_empty() and st3.star.is_empty(), "7 game days on (the pieces age out): no fire, the fall is over")
	fi.left_near = -1
	for k in old_online:
		online[k] = old_online[k]
	online.clear()
	clock[0] = 40.0 * day + 21.0 * 3600.0   # week 5, day 5, night: nobody online
	st2.tick()
	check(fi.dropped.size() == 3 and st2.told_star == 4, "nobody online: no star")
	online[1] = Vector3(1000.0, 10.0, 1000.0)
	clock[0] = 41.0 * day + 3.0 * 3600.0   # week 5, day 6, 03:00: still the night
	st2.tick()
	check(fi.dropped.size() == 6 and heard5.size() == 3 and st2.told_star == 5, "the first night hour with a player online: the star falls")
	check(fi.dropped.slice(3).all(func(d): return Vector2(d[2].x - st2.star[0], d[2].z - st2.star[1]).length() >= 1.49), "no piece lies in the fire (1.5 m or more from the spot)")
	# A new fall while the last one still burns: the old fire goes out, the new one is lit.
	var old_fire: int = st2.star_fire
	fi.left_near = -1
	clock[0] = 47.0 * day + 21.0 * 3600.0   # week 6, day 5
	st2.tick()
	check(fi.dropped.size() == 9 and not fi.fires.has(old_fire) and fi.fires.size() == 1 and fi.fires.has(st2.star_fire), "a new fall: the last fire goes out, the new one burns (%s)" % str(fi.fires))

	# The ServerItems side (owner patch G15_S3_server_items_glow.patch): checked only once it is in.
	var real = ItemsScript.new()

	if real.has_method("lay_star_glow"):
		DirAccess.make_dir_recursive_absolute("user://world_events_star")
		real.send_full = func(_p, _b): pass
		real.send_slots = func(_p, _b): pass
		real.send_world_items = func(_p, _a, _r): pass
		real.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
		real.send_notice = func(_p, _t): pass
		real.send_reject = func(_p, _r): pass
		real.ground_height = func(_x, _z): return 10.0
		real.setup(ItemTableScript.load_default(), "user://world_events_star")
		var chunk: int = real.table.number_of("iron_chunk")
		var spot := Vector3(500.0, 10.0, 500.0)
		var fire_id: int = real.lay_star_glow(spot)
		real.drop_world_made(chunk, 4, spot + Vector3(2.0, 0.0, 0.0), 25200.0)
		real.drop_world_made(chunk, 3, spot + Vector3(-4.0, 0.0, 1.0), 25200.0)
		check(real.star_glow_there(fire_id) and int(real._fire_extra(real._items[fire_id]).get("camp", 0)) == 3, "the star's fire: a camp fire row with camp 3")
		check(real.count_near(chunk, spot, 8.0) == 7 and real.count_near(chunk, spot + Vector3(100.0, 0.0, 0.0), 8.0) == 0, "count_near counts the pieces round the spot only")
		check(not real.campfires().any(func(f): return (f[0] as Vector3).distance_to(spot) < 0.5), "the cave rescue never names the star's fire a camp")
		real.clear_bandit_camp("star", [fire_id])
		check(not real.star_glow_there(fire_id), "clear_bandit_camp takes the star's fire away")
	print("world events: %d failures" % failures)
	quit(1 if failures > 0 else 0)
