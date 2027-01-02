extends SceneTree

# The town's zone map (town_zones.gd; design/TOWN_ROOT_CAUSES_PLAN.md slice 1, Dave 30 Dec 2026): the store square, the works ring and
# Dave's 5 x 5 m drop-off on the centre; the log lot beside Mountain Rd, dry, off the roads, near the town.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_zones.gd

const Zones := preload("res://src/stream/town_zones.gd")
const Rocks := preload("res://src/stream/town_road_rocks.gd")

var failures: int = 0


class FakeItems:
	extends RefCounted
	var wet_x_below: float = -INF   # every point with x under this is a river
	var water_kind_at: Callable

	func _init() -> void:
		water_kind_at = wet

	func wet(x: float, _z: float) -> Dictionary:
		return {"kind": "river", "depth": 2.0} if x < wet_x_below else {"kind": "", "depth": 0.0}


class FakeTable:
	extends RefCounted
	var rows: Dictionary = {}

	func number_of(id: String) -> int:
		return int(rows.get(id, 0))


# Items that can lay a ground mark (slice 5: the drop-off's chalk line).
class FakeMarkItems:
	extends FakeItems
	var table := FakeTable.new()
	var marks: Array = []

	func crew_place_mark(kind: String, at: Vector3, yaw_deg: float, town_id: String = "") -> int:
		marks.append([kind, at, yaw_deg, town_id])
		return 900 + marks.size()


class FakeTown:
	extends RefCounted
	var items := FakeItems.new()
	var ground_height: Callable = func(_x: float, _z: float) -> float: return 10.0
	var cfg: Dictionary = {"zones": {"on": true, "ring_works": ["blacksmith"], "store_out_share": 0.45, "store_half_share": 0.25, "works_in_m": 8.0, "works_spots": 5, "works_step_deg": 30.0,
		"dropoff_half_m": 2.5, "dropoff_in_m": 1.0, "log_lot": {"half_l": 15.0, "half_w": 10.0, "max_m": 120.0, "road_clear_m": 4.0, "step_m": 5.0, "max_rise_m": 4.0, "retry_days": 1}}}
	var day: int = 3
	var logs: Array = []
	var towns: Dictionary = {}

	func town_of(id: String) -> Dictionary:
		return towns.get(id, {})

	func _now() -> float:
		return 0.0

	func _day(_s: float) -> int:
		return day

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _town() -> Dictionary:
	# Mountain to the east (+x); Mountain Rd runs east from the centre's edge (40 m) out to 300 m.
	return {"id": "t1", "centre": {"layout": "square", "half_m": 40.0, "dir": 0.0, "stone": [0.0, 0.0]},
		"roads": [{"name": "Mountain Rd", "to": "mountain", "points": [[40.0, 0.0], [100.0, 0.0], [300.0, 0.0]]}]}


func _init() -> void:
	var town := FakeTown.new()
	var t: Dictionary = _town()
	t["roads_todo"] = ["mountain"]
	Zones.catch_up(town, t)
	var z: Dictionary = t.get("zones", {})
	check(z.has("store") and z.has("works") and z.has("dropoff"), "the centre zones are set as soon as the centre is")
	check(not z.has("log_lot"), "no log lot while the main roads are still being planned")
	var store: Vector2 = Vector2(float(z["store"]["x"]), float(z["store"]["z"]))
	check(absf(store.length() - 18.0) < 0.1 and is_equal_approx(float(z["store"]["half_m"]), 10.0), "store square: 18 m off the stone, 20 m across (half 40 m centre)")
	check(absf(store.x) < 0.01, "store square to the side of the mountain line, off the hall and the well")
	var drop: Dictionary = z["dropoff"]
	check(is_equal_approx(float(drop["half_m"]), 2.5), "drop-off: Dave's 5 x 5 m square")
	var drop_at: Vector2 = Vector2(float(drop["x"]), float(drop["z"]))
	check(absf(drop_at.length() + 2.5 - 39.0) < 0.1, "drop-off: its outer side 1 m inside the circle road")
	check(drop_at.dot(store) > 0.0, "drop-off on the store's side")
	check(Zones.in_dropoff(t, drop_at.x, drop_at.y + 2.4) and Zones.in_dropoff(t, drop_at.x + 2.4, drop_at.y) and not Zones.in_dropoff(t, drop_at.x, drop_at.y + 2.6), "in_dropoff: in the square, not outside its line")
	# The chalk line: laid once the item row is there, once only, its sides along the drop-off's dir.
	var mk_town := FakeTown.new()
	var mk_items := FakeMarkItems.new()
	mk_town.items = mk_items
	var tm: Dictionary = _town()
	tm["roads_todo"] = ["mountain"]
	Zones.catch_up(mk_town, tm)
	check(mk_items.marks.is_empty() and not tm["zones"]["dropoff"].has("mark"), "chalk line waits for its item row")
	mk_items.table.rows["town_dropoff"] = 1836
	Zones.catch_up(mk_town, tm)
	Zones.catch_up(mk_town, tm)
	var dm: Dictionary = tm["zones"]["dropoff"]
	check(mk_items.marks.size() == 1 and int(dm.get("mark", -1)) == 901, "chalk line laid once, its id kept")
	check(mk_items.marks.size() == 1 and str(mk_items.marks[0][3]) == str(tm["id"]), "chalk line is the town's (its id, TOWN_RESET_PLAN.md 4.2)")
	check(mk_items.marks.size() == 1 and str(mk_items.marks[0][0]) == "town_dropoff" and absf((mk_items.marks[0][1] as Vector3).x - float(dm["x"])) < 0.01, "chalk line on the drop-off square")
	var mk_yaw: float = deg_to_rad(float(mk_items.marks[0][2])) if not mk_items.marks.is_empty() else 0.0
	var side_x: Vector3 = Basis(Vector3.UP, mk_yaw) * Vector3.RIGHT
	check(Vector2(side_x.x, side_x.z).distance_to(Vector2.from_angle(float(dm["dir"]))) < 0.01, "chalk line turned to the drop-off's dir")
	var works: Array = z["works"]
	check(works.size() == 5, "five works spots")
	var all_in: bool = true

	for w in works:
		var at: Vector2 = Vector2(float(w[0]), float(w[1]))
		all_in = all_in and absf(at.length() - 32.0) < 0.1 and at.dot(store) < 0.0   # spots are kept to 0.1 m

	check(all_in, "works spots on the ring 8 m inside the circle road, on the side away from the store")
	t.erase("roads_todo")
	Zones.catch_up(town, t)
	var lot: Dictionary = z.get("log_lot", {})
	check(not lot.is_empty(), "the log lot once Mountain Rd is planned")
	var lot_at: Vector2 = Vector2(float(lot.get("x", 0.0)), float(lot.get("z", 0.0)))
	check(lot_at.length() <= 120.0, "log lot within 120 m of the stone")
	check(absf(absf(lot_at.y) - 14.5) < 0.1, "log lot beside the road: 4 m clear (+0.5 m spare), its 10 m half width out")
	check(lot_at.distance_to(Vector2.ZERO) - Vector2(15.0, 10.0).length() >= 44.0, "log lot off the centre")
	# Water on the near ground: the lot moves out along the road; none within 120 m: no lot, Pax looks again tomorrow.
	var t2: Dictionary = _town()
	town.items.wet_x_below = 70.0
	Zones.catch_up(town, t2)
	var lot2: Dictionary = t2["zones"].get("log_lot", {})
	check(not lot2.is_empty() and float(lot2["x"]) - 15.0 >= 70.0, "water near the centre: the lot further out, on dry ground")
	var t3: Dictionary = _town()
	town.items.wet_x_below = 1000.0
	Zones.catch_up(town, t3)
	check(not t3["zones"].has("log_lot") and int(t3["zones"]["log_lot_try"]) == 4, "no dry ground within 120 m: no lot, look again after a day")
	town.items.wet_x_below = -INF
	Zones.catch_up(town, t3)
	check(not t3["zones"].has("log_lot"), "not before the retry day")
	town.day = 4
	Zones.catch_up(town, t3)
	check(t3["zones"].has("log_lot") and not t3["zones"].has("log_lot_try"), "on the retry day: the lot")
	# A steep slope: no lot.
	var t4: Dictionary = _town()
	town.ground_height = func(x: float, _z: float) -> float: return x * 0.5
	Zones.catch_up(town, t4)
	check(not t4["zones"].has("log_lot"), "a slope of 1 in 2 across the lot: not open ground")
	# A side road through the near ground between its points: the lot keeps clear of it.
	var t6: Dictionary = _town()
	town.ground_height = func(_x: float, _z: float) -> float: return 10.0
	t6["roads"].append({"name": "Side St", "to": "street", "points": [[70.0, -60.0], [70.0, 60.0]]})
	Zones.catch_up(town, t6)
	var lot6: Dictionary = t6["zones"].get("log_lot", {})
	check(not lot6.is_empty() and absf(float(lot6["x"]) - 70.0) >= 19.0, "a road crossing between its points: the lot keeps 4 m clear of it")
	# Ring works (slice 2, R4): the smithy on the works ring, its front to the stone; the k-th try the k-th spot; others not.
	var spot: Dictionary = Zones.works_at(town, t, "blacksmith", 1)
	check(not spot.is_empty() and Vector2(float(z["works"][1][0]), float(z["works"][1][1])).distance_to(spot["at"]) < 0.01, "the smithy's 2nd try: the ring's 2nd spot")
	check(not spot.is_empty() and (spot["dir"] as Vector2).dot(-(spot["at"] as Vector2).normalized()) > 0.99, "the smithy faces the founding stone")
	check(Zones.works_at(town, t, "blacksmith", 5).is_empty(), "every spot tried: none")
	check(Zones.works_at(town, t, "wagon", 0).is_empty() and not Zones.ring_ok(town, t, "wagon"), "the wagon is no ring works")
	# A path through the ring's first spot (Lane A e06d849a: the smithy stood on a road): that spot is skipped, the next taken.
	var w0: Vector2 = Vector2(float(z["works"][0][0]), float(z["works"][0][1]))
	var w1: Vector2 = Vector2(float(z["works"][1][0]), float(z["works"][1][1]))
	t["jobs"] = [{"id": "t1_path_x", "kind": "path", "a": [0.0, 0.0], "b": [w0.x * 1.5, w0.y * 1.5]}]
	var off_path: Dictionary = Zones.works_at(town, t, "blacksmith", 0)
	check(not off_path.is_empty() and (off_path["at"] as Vector2).distance_to(w1) < 0.01 and Zones.near_road(t, w0, 6.0), "a path on the first spot: the smithy goes on the next")
	t.erase("jobs")
	# A courtyard is 2/3 as wide: the store, works and drop-off lie inside its path ring.
	var tc: Dictionary = _town()
	tc["centre"]["layout"] = "courtyard"
	tc["centre"]["half_m"] = 30.0
	tc["roads_todo"] = ["mountain"]
	Zones.catch_up(town, tc)
	var drop_c: Dictionary = tc["zones"]["dropoff"]
	check(Vector2(float(drop_c["x"]), float(drop_c["z"])).length() + 2.5 <= 20.0 - 0.9 and Vector2(float(tc["zones"]["works"][0][0]), float(tc["zones"]["works"][0][1])).length() < 20.0 - 6.0,
		"courtyard: drop-off and works spots inside its 20 m half width")
	check(Zones.ring_ok(town, t, "blacksmith") and not Zones.ring_ok(town, {}, "blacksmith"), "ring_ok: once the ring is planned, no yard needed")
	var town_json: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town.json"))
	var kiln: Dictionary = town_json["works"]["kiln"]
	check(str(kiln["near"]) == "blacksmith" and bool(kiln["early"]) and kiln["after_works"] == ["blacksmith"], "town.json: the kiln beside the smithy from the start (Dave 30 Dec 2026)")
	check(float(town_json["centre"]["square"]["half_m"]) == 40.0 and float(town_json["centre"]["roundabout"]["half_m"]) == 30.0, "town.json: the centre twice the size (Dave 30 Dec 2026)")
	check(float(town_json["zones"]["dropoff_half_m"]) == 2.5, "town.json: Dave's 5 x 5 m drop-off")
	# Slice 4: a fresh yard's goods piles go to the store square, its log piles to the log lot; a yard with piles keeps them.
	t["yard"] = {"x": 300.0, "z": 0.0, "dir": 0.0, "half_l": 25.0, "half_w": 25.0}
	Zones.catch_up(town, t)
	check(t["yard"].has("store") and t["yard"].has("log_lot"), "a fresh yard: goods to the store square, logs to the log lot")
	var sq: Dictionary = t["yard"]["store"]
	var inside: bool = true

	for k in 40:
		var p: Vector2 = Zones.slot(sq, k, 4.0, 4.0)
		var rel: Vector2 = (p - Vector2(float(sq["x"]), float(sq["z"]))).rotated(-float(sq["dir"]))
		inside = inside and absf(rel.x) <= float(sq["half_l"]) and absf(rel.y) <= float(sq["half_w"])

	check(inside, "40 goods kinds: every pile inside the store square")
	check(Zones.slot(sq, 0, 4.0, 4.0).distance_to(Zones.slot(sq, 1, 4.0, 4.0)) > 3.9, "goods piles 4 m apart")
	var lot_r: Dictionary = t["yard"]["log_lot"]
	var lp: Vector2 = Zones.slot(lot_r, 3, 4.0, 5.0)
	check(lp.distance_to(Vector2(float(lot_r["x"]), float(lot_r["z"]))) < Vector2(15.0, 10.0).length(), "a log pile inside the log lot")
	var t7: Dictionary = _town()
	t7["yard"] = {"x": 300.0, "z": 0.0, "dir": 0.0, "half_l": 25.0, "half_w": 25.0, "goods": ["27"], "pile_order": ["5"]}
	Zones.catch_up(town, t7)
	check(not t7["yard"].has("store") and not t7["yard"].has("log_lot"), "a yard that has piles keeps them where they are")
	# Slice 5 (R5): a town pile is the town's only in its store area: the centre circle, the log lot, the yard.
	town.towns["t1"] = t
	check(Zones.store_at("t1", Vector3(0.0, 0.0, -20.0), town), "a pile on the store square: the town's (locked)")
	check(Zones.store_at("t1", Vector3(lot_at.x, 0.0, lot_at.y), town), "a pile in the log lot: the town's")
	check(Zones.store_at("t1", Vector3(300.0, 0.0, 10.0), town), "a pile in the yard: the town's")
	check(not Zones.store_at("t1", Vector3(200.0, 0.0, 0.0), town), "a pile by Mountain Rd 200 m out: a world good anyone may take")
	check(Zones.store_at("t9", Vector3(200.0, 0.0, 0.0), town), "a town without a zone map: locked everywhere, as before")
	# Switched off: nothing.
	var t5: Dictionary = _town()
	town.cfg["zones"]["on"] = false
	Zones.catch_up(town, t5)
	check(not t5.has("zones"), "switched off: no zone map")
	# The boulder field at Mountain Rd's end is the miners' work (town_road_rocks.gd; Lane A f203b5eb: 81 hand-hours on the last piece).
	var ft := FakeTown.new()
	ft.cfg["quarry"] = {"cluster_m": 16.0}
	var rt: Dictionary = {"places": {"rock": [100.0, 200.0, 500.0]}}
	check(Rocks.in_field(ft, rt, Vector3(90, 0, 200)), "a boulder 10 m from the field's near rock is the miners'")
	check(not Rocks.in_field(ft, rt, Vector3(80, 0, 200)), "a rock 20 m out is the road crew's")
	check(not Rocks.in_field(ft, {}, Vector3(100, 0, 200)), "no boulder field: every rock on the road is the road crew's")
	print("test_town_zones: %d failures" % failures)
	quit(1 if failures > 0 else 0)
