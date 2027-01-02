extends SceneTree

# L1b road mending (src/stream/town_road_mend.gd): a rough finished road piece gets one mend order (a spur road copy from its first rough
# station, at the mend prio); a smooth one none; ground a player's piece holds and the piece's ends do not count; one mend at a time; a
# done mend leaves the board; a piece is mended mend.tries times at most; a mended road lays no new order (it settles).
#   godot --headless --path . --script res://src/worldgen/tools/test_town_road_mend.gd

const Mend := preload("res://src/stream/town_road_mend.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeItems:
	extends RefCounted
	var bumps: Array = []   # [x, z, r, dh]: a round bump (or dip) on flat ground at 0
	var held: Array = []    # [x, z]: a player's piece stands here (_edit_blocker)

	func _ground_top(x: float, z: float) -> float:
		var h: float = 0.0

		for b in bumps:
			if Vector2(x - float(b[0]), z - float(b[1])).length() <= float(b[2]):
				h += float(b[3])

		return h

	func _road_section_height(a: Vector3, b: Vector3, t: float) -> float:   # as ServerItems: the mean of 7 reads over 3 m of line
		var length: float = Vector2(b.x - a.x, b.z - a.z).length()
		var total: float = 0.0

		for k in range(-3, 4):
			var tt: float = clampf(t + float(k) * 0.5 / maxf(length, 0.01), 0.0, 1.0)
			total += _ground_top(lerpf(a.x, b.x, tt), lerpf(a.z, b.z, tt))

		return total / 7.0

	func _edit_blocker(centre: Vector3, radius: float, _fill: bool, _buildings: bool) -> String:
		for h in held:
			if Vector2(centre.x - float(h[0]), centre.z - float(h[1])).length() <= radius + 1.0:
				return "The chest"

		return ""


class FakeTown:
	extends RefCounted
	var items: FakeItems = FakeItems.new()
	var cfg: Dictionary = {"mend": {"on": true, "checks": 3, "every_n": 3, "end_m": 3.0, "off_m": 0.15, "bad_min": 3, "tries": 3, "prio": 480}}
	var _dirty: bool = false
	var said: Array = []
	var water_depth: Callable   # (Vector3) -> metres of water; unset: no water

	func dirty() -> bool:
		return _dirty

	func _seg(job: Dictionary, side_m: float = 0.0) -> Dictionary:
		var a: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1]))
		var b: Vector2 = Vector2(float(job["b"][0]), float(job["b"][1]))
		var side: Vector2 = Vector2(-(b - a).normalized().y, (b - a).normalized().x) * side_m
		return {"a": Vector3(a.x + side.x, 0.0, a.y + side.y), "b": Vector3(b.x + side.x, 0.0, b.y + side.y), "n": int(job["n"])}

	static func _order_ready(_job: Dictionary) -> void:
		pass

	func _log(_t: Dictionary, text: String) -> void:
		said.append(text)


func _mends(t: Dictionary) -> Array:
	return (t["jobs"] as Array).filter(func(j): return bool(j.get("mend", false)))


func _init() -> void:
	var town: FakeTown = FakeTown.new()
	var road: Dictionary = {"id": "m_road1", "kind": "road", "name": "River Rd", "a": [0.0, 0.0], "b": [70.0, 0.0], "n": 101, "state": "done", "lanes": [0.0]}
	var t: Dictionary = {"id": "m", "jobs": [road]}

	Mend.day(town, t)
	check(_mends(t).is_empty(), "a smooth finished road: no mend order")

	var lumps: Array = [[20.0, 0.0, 0.6, 0.5], [35.0, 0.0, 0.6, 0.5], [50.0, 0.0, 0.6, 0.5]]   # three 0.5 m lumps 1.2 m across on the line
	town.items.bumps = lumps
	var d: Array = Mend.damage(town, road)
	check(int(d[0]) >= 3 and int(d[1]) >= 25 and int(d[1]) <= 32, "three lumps: %d rough stations, the first at %d (x 20 m is station 28.6)" % [int(d[0]), int(d[1])])
	Mend.day(town, t)
	var m: Array = _mends(t)
	check(m.size() == 1 and str(m[0]["kind"]) == "road" and bool(m[0]["spur"]) and int(m[0]["prio"]) == 480 and int(m[0]["i"]) == int(d[1]) - 1 and int(road["mends"]) == 1,
		"one mend order: a spur road copy from the first rough station, at prio 480 (%s)" % str(m))
	check(str(town.said.back()).contains("River Rd") and str(town.said.back()).contains("mend"), "Pax says it: %s" % str(town.said.back()))
	check(town.dirty(), "laying a mend order marks the town to be saved")

	Mend.day(town, t)
	check(_mends(t).size() == 1, "one mend at a time")

	m[0]["state"] = "done"
	town.items.bumps = []   # the crew smoothed it
	Mend.day(town, t)
	check(_mends(t).is_empty(), "the next day: the done mend leaves the board, and the mended road lays no new one (it settles)")

	town.items.bumps = [[1.0, 0.0, 0.6, 0.5], [69.0, 0.0, 0.6, 0.5]]   # lumps only at the ends, where another road may meet it
	check(int(Mend.damage(town, road)[0]) == 0, "lumps within 3 m of the ends do not count (two roads that meet do not take turns)")

	town.items.bumps = lumps
	town.items.held = [[20.0, 0.0], [35.0, 0.0], [50.0, 0.0]]
	check(int(Mend.damage(town, road)[0]) == 0, "ground a player's piece holds does not count")
	town.items.held = []

	town.water_depth = func(p: Vector3) -> float: return 0.4 if p.x > 15.0 and p.x < 55.0 else 0.0   # a ford over the three lumps
	town.items.bumps = lumps
	check(int(Mend.damage(town, road)[0]) == 0, "lumps in a ford do not count: the road step never digs or fills in water")
	town.water_depth = Callable()

	road["mends"] = 3
	Mend.day(town, t)
	check(_mends(t).is_empty(), "a piece mended 3 times: no more mends")
	road["mends"] = 0

	var spur: Dictionary = {"id": "m_rocks", "kind": "road", "a": [0.0, 0.0], "b": [70.0, 0.0], "n": 101, "state": "done", "spur": true}
	t["jobs"] = [spur]
	Mend.day(town, t)
	check(_mends(t).is_empty(), "a spur (rock order, mine road, a mend) is never mended")

	town.cfg["mend"]["on"] = false
	t["jobs"] = [road]
	Mend.day(town, t)
	check(_mends(t).is_empty(), "mend.on false: nothing")

	print("test_town_road_mend: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
