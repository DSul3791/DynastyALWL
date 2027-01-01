extends SceneTree

# The evening at the town fire and "Today in town" (town_fire_evening.gd; plan TOWN_HALL_TO_DAY21_PLAN.md E1, E2, PR-B; coordinator picks
# 1 Jan 2027 21:20Z): nobody sits at the fire in rain or a storm; once a game day Tom (or Pax) says one line to the players near him: what rose
# today, else what the town waits for and one good a player can bring; never the same sentence two evenings running; the Notices show it.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_fire_evening.gd

const FE := preload("res://src/stream/town_fire_evening.gd")
const DAY_S := 86400.0

var failures: int = 0


class FakeItems:
	extends RefCounted
	var weather: Dictionary = {}
	var peers: Dictionary = {}   # peer -> position
	var said: Array = []         # [peer, text]
	var needs: Dictionary = {}   # site id -> {"needs": [[item, n]]}

	func _weather_here(_pos: Vector3) -> Dictionary:
		return weather

	func peer_ids() -> Array:
		return peers.keys()

	func position_of(peer: int) -> Variant:
		return peers.get(peer)

	func _say(peer: int, text: String) -> void:
		said.append([peer, text])

	func crew_site_needs(id: int) -> Dictionary:
		return needs.get(id, {})


class FakeTown:
	extends RefCounted
	var cfg: Dictionary = {"evening": {"out_max_h": 4.0, "rain_from": 0.4, "storm_from": 0.5, "news_m": 15.0}}
	var items: FakeItems = FakeItems.new()
	var now: float = 0.0
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false
	var yard: Dictionary = {}

	func _yard_count(_t: Dictionary, item: String) -> int:
		return int(yard.get(item, 0))

	func _now() -> float:
		return now

	func _day(s: float) -> int:
		return int(floor(s / DAY_S))

	func shift_hours(_t: Dictionary = {}) -> Array:
		return [7.0, 18.0]


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)


func _init() -> void:
	var town: FakeTown = FakeTown.new()
	var t: Dictionary = {"id": "tf", "centre": {"stone": [0.0, 0.0]}, "log": [], "jobs": []}
	var tom: Dictionary = {"id": "tom", "name": "Tom", "role": "manager"}
	var kel: Dictionary = {"id": "kel", "name": "Kellan", "role": "worker"}
	town.items.peers = {1: Vector3(5.0, 0.0, 5.0), 2: Vector3(40.0, 0.0, 0.0)}

	# Rain and storm: nobody sits at the fire.
	check(not FE.wet(town, t), "dry weather: the fire is open")
	town.items.weather = {"rain": 0.5}
	check(FE.wet(town, t), "rain 0.5 (rain_from 0.4): nobody sits at the fire")
	town.items.weather = {"rain": 0.1, "storm": 0.6}
	check(FE.wet(town, t), "a storm: nobody sits at the fire")
	town.items.weather = {"rain": 0.2}
	check(not FE.wet(town, t), "light rain 0.2: the fire stays open")

	# Day 3, 19:00: the hall stood today. Only Tom or Pax speaks, once a day, to the players within news_m.
	town.now = 3.0 * DAY_S + 19.0 * 3600.0
	t["log"].append([0, int(3.0 * DAY_S + 11.0 * 3600.0), "the town hall stands; its fittings follow as their goods come"])
	t["log"].append([0, int(2.0 * DAY_S + 11.0 * 3600.0), "Mountain Rd section 4 built"])   # yesterday: not today's news
	t["log"].append([0, int(3.0 * DAY_S + 8.0 * 3600.0), "Tom hires a sawyer: lumber by hand in the yard until the sawmill stands"])   # not a building that stood
	t["log"].append([0, int(3.0 * DAY_S + 9.0 * 3600.0), "tf_saw stopped: the sawmill stands: his own duties"])
	check(FE.news(town, t, kel, Vector3.ZERO) == "", "a worker says no news")
	var line: String = FE.news(town, t, tom, Vector3.ZERO)
	check(line == "Tom: Today in town: the town hall.", "Tom names what rose today (%s)" % line)
	check(town.items.said.size() == 1 and int(town.items.said[0][0]) == 1, "only the player within 15 m hears it (%s)" % str(town.items.said))
	check(FE.news(town, t, tom, Vector3.ZERO) == "", "once a game day")
	check(FE.notice_line(town, t) == "Today in town: the town hall.", "the Notices show today's line")

	# Day 4: nothing built; the hall waits for glass panes: Tom names the good and where to bring it. Outside the evening: no line.
	town.now = 4.0 * DAY_S + 12.0 * 3600.0
	check(FE.news(town, t, tom, Vector3.ZERO) == "", "no line outside the evening window")
	check(FE.notice_line(town, t) == "", "yesterday's line is gone from the Notices")
	town.now = 4.0 * DAY_S + 18.5 * 3600.0
	t["log"].append([0, int(4.0 * DAY_S + 10.0 * 3600.0), "the town hall waits for 4 glass_pane, 60 lumber"])
	line = FE.news(town, t, tom, Vector3.ZERO)
	check(line.find("waits for glass pane") > 0 and line.find("Store Master") > 0, "nothing built: what the town waits for, and where a player brings it (%s)" % line)

	# Day 5: the same wait again: a different sentence (never the same two evenings running).
	town.now = 5.0 * DAY_S + 18.5 * 3600.0
	t["log"].append([0, int(5.0 * DAY_S + 10.0 * 3600.0), "the town hall waits for 4 glass_pane, 60 lumber"])
	var line5: String = FE.news(town, t, {"id": "pax", "name": "Pax", "role": "planner"}, Vector3.ZERO)
	check(line5 != "" and line5.get_slice(": ", 1) != line.get_slice(": ", 1) and line5.find("glass pane") > 0, "the same wait: another sentence, said by Pax (%s)" % line5)

	# Day 6: no log lines today: the first open build's first missing good.
	town.now = 6.0 * DAY_S + 18.5 * 3600.0
	t["jobs"] = [{"kind": "build", "state": "open", "site": 77, "prio": 435, "name": "the inn"}, {"kind": "build", "state": "done", "site": 78, "prio": 400}]
	town.items.needs = {77: {"needs": [["lumber", 60]]}}
	town.items.needs = {77: {"needs": [["stone", 10], ["lumber", 60]]}}
	town.yard = {"stone": 50, "lumber": 5}
	line = FE.news(town, t, tom, Vector3.ZERO)
	check(line.find("lumber") > 0 and line.find("stone") < 0, "no wait logged: the first need the yard is short of, not stone it holds (%s)" % line)

	# Day 7: nothing at all: a steady day, and the next evening another sentence.
	town.now = 7.0 * DAY_S + 18.5 * 3600.0
	t["jobs"] = []
	var a: String = FE.news(town, t, tom, Vector3.ZERO)
	town.now = 8.0 * DAY_S + 18.5 * 3600.0
	var b: String = FE.news(town, t, tom, Vector3.ZERO)
	check(a != "" and b != "" and a != b, "quiet days: two different sentences (%s / %s)" % [a, b])

	# Part 4 P4-3: on a quiet day Tom names the next building on the ladder that is neither built nor laid.
	town.cfg["town_list"] = {"rows": [["inn", 435, "", ""], ["town_hall", 430, "", ""], ["warehouse", 445, "", ""]]}
	town.cfg["works"] = {"town_hall": {"name": "the town hall"}, "inn": {"name": "the inn"}, "warehouse": {"name": "the warehouse"}}
	t["works"] = ["town_hall"]
	t["jobs"] = [{"id": "tf_inn_lot0", "kind": "lot", "state": "open"}]   # a real lot order: no works key (town_lots.gd)
	check(FE.next_building(town, t) == "the warehouse", "the hall built, the inn's lot laid: the next is the warehouse (%s)" % FE.next_building(town, t))
	t["jobs"] = []
	town.now = 9.0 * DAY_S + 18.5 * 3600.0
	var c: String = FE.news(town, t, tom, Vector3.ZERO)
	check(c.contains("Next the town builds the inn"), "a quiet day: Tom names the next building, the inn (%s)" % c)

	print("town fire evening: %d failures" % failures)
	quit(1 if failures > 0 else 0)
