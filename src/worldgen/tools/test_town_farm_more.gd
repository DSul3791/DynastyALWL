extends SceneTree

# The farm by need (food plan F8b-1; src/stream/town_farm_more.gd): the town's eaters in staff days want one field for each
# more_fields.per_eaters, up to most; Pax lays one more field beside the farm's fields (a wet spot or a spot on a field is skipped), its land
# goes onto the farmer's lease, and the farmer's blocks grow once its lot is done. Real town.json; a fake town.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_farm_more.gd

const More := preload("res://src/stream/town_farm_more.gd")
const TownFarmer := preload("res://src/stream/town_farmer.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeItems:
	func crew_sow_count(item: String) -> int:
		return 16 if item == "turnip_seeds" else 0

	func crew_till_block(_c: Vector2, _y: float, _turn: int, _town: String) -> int:
		return 0

	func crew_place_site(_bp: String, _at: Vector3, _turn: int, _town: String) -> Dictionary:
		return {"id": 77}

	func crew_store_count(id: int, item: String) -> int:
		return 40 if id == 77 and item == "turnip" else 0

	func crew_batch(_on: bool, _at: Vector3 = Vector3.ZERO, _r: float = 0.0) -> void:
		pass

	func crew_bp_kind(_bp: String) -> String:
		return ""   # no blueprint here: TownFarmer._cellar_id keeps the saved id

	func crew_refind(id: int, _kind: String, _town: String, _near: Vector3, _r: float, _built: int = -1) -> int:
		return id

	func town_item_number(item: String) -> int:
		return {"turnip_seeds": 7, "turnip": 8}.get(item, 0)


class FakeTown:
	var cfg: Dictionary = {}
	var items := FakeItems.new()
	var staff: Dictionary = {}
	var done: Dictionary = {}
	var wet: Array = []
	var logs: Array = []
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false

	func _now() -> float:
		return 0.0

	func _day(_s: float) -> int:
		return 5

	func _done(_t: Dictionary, id: String) -> bool:
		return bool(done.get(id, false))

	func _lot_on_road(_t: Dictionary, _rect: Dictionary, _r: float) -> bool:
		return false

	func _lot_box(rect: Dictionary) -> Rect2:
		var dir: Vector2 = Vector2.from_angle(float(rect["dir"]))
		var half: Vector2 = Vector2(absf(dir.x) * float(rect["half_l"]) + absf(dir.y) * float(rect["half_w"]), absf(dir.y) * float(rect["half_l"]) + absf(dir.x) * float(rect["half_w"]))
		return Rect2(Vector2(float(rect["x"]), float(rect["z"])) - half, half * 2.0)

	func _height_range(_p: Vector2, _r: float) -> Array:
		return [0.0, 0.5]

	func _wet_or_built(_t: Dictionary, rect: Dictionary) -> String:
		return "water" if wet.has(Vector2(float(rect["x"]), float(rect["z"]))) else ""

	func _lot_rect(t: Dictionary, w: String) -> Dictionary:
		for job in t.get("jobs", []):
			if str(job["id"]).begins_with("%s_%s_lot" % [t["id"], w]):
				return job["rect"]

		return {}

	func _level_lot(t: Dictionary, w: String, k: int, rect: Dictionary, what: String) -> void:
		t["jobs"].append({"id": "%s_%s_lot%d" % [t["id"], w, k], "kind": "lot", "name": what, "rect": rect, "state": "open", "prio": 425})

	func _role_count(t: Dictionary, role: String) -> int:
		return (t["staff"] as Array).filter(func(id): return str(staff.get(str(id), {}).get("role", "")) == role).size()

	var placed: Array = []

	func _place_plan(t: Dictionary, w: String) -> bool:
		placed.append(w)
		t[w]["state"] = "build"   # placed: its build order is laid
		return true

	func _mark_site(_job: Dictionary) -> void:
		pass

	func _order_ready(_job: Dictionary) -> void:
		pass

	func _larder_foods() -> Array:
		return ["turnip", "flatbread"]

	func _v3(p: Vector2) -> Vector3:
		return Vector3(p.x, 0.0, p.y)

	func _has_role(t: Dictionary, role: String) -> bool:
		return _role_count(t, role) > 0

	func _rows_of(_role: String) -> Array:
		return [{}]

	func _put_down(_t: Dictionary, job: Dictionary, id: String, _why: String) -> void:
		job["workers"].erase(id)

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)


func _init() -> void:
	preload("res://src/stream/town_food.gd")._vitals = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()   # food plan N2: town logic runs on pinned food kcal (town_food_pin.gd)
	var town := FakeTown.new()
	town.cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town.json"))
	town.staff = {"f": {"id": "f", "role": "farmer", "ledger_extra": {"lease_price": 500, "lease_paid": 0, "lease_left": 300}}}
	var f: Dictionary = {"rect": {"x": 200.0, "z": 0.0, "dir": 0.0, "half_l": 10.0, "half_w": 5.0}, "blocks": [], "last": {}}
	var t: Dictionary = {"id": "tt", "x": 0.0, "z": 0.0, "radius_m": 100.0, "staff": ["f", "a"], "people": {"k1": {}}, "jobs": [{"id": "tt_farm_lot0", "kind": "lot", "state": "done",
		"rect": f["rect"]}], "farms": [f]}
	check(More.want(town, t) == 1, "2 staff and a child (2.5 staff days of eaters): 1 field")
	More.tick(town, t)
	check(not f.has("more") and town.logs.is_empty(), "one field is enough: no field laid")

	t["staff"] = ["f", "a", "b", "c", "d", "e"]
	t["people"] = {"k1": {}, "k2": {}}
	check(More.want(town, t) == 3, "6 staff and 2 children (7 staff days): 3 fields (one for each 3)")
	town.wet = [Vector2(200.0, -20.0)]
	More.tick(town, t)
	check(not f.has("more"), "the farmhouse and the barn have no lots yet: they take their spots beside the field first")
	t["jobs"].append({"id": "tt_farmhouse_lot0", "kind": "lot", "state": "done", "rect": {"x": 174.0, "z": 0.0, "dir": 0.0, "half_l": 6.0, "half_w": 4.0}})
	t["jobs"].append({"id": "tt_barn_lot0", "kind": "lot", "state": "open", "rect": {"x": 200.0, "z": 45.0, "dir": 0.0, "half_l": 6.0, "half_w": 4.0}})
	t["drops"] = [{"x": 300.0, "z": 0.0, "r": 10.0}]
	check(More._refusal(town, t, {"x": 300.0, "z": 5.0, "dir": 0.0, "half_l": 10.0, "half_w": 5.0}) == "drop", "a spot on a drop-off site is refused")
	More.tick(town, t)
	check((f.get("more", []) as Array).size() == 1 and is_equal_approx(float(f["more"][0]["z"]), 20.0) and is_equal_approx(float(f["more"][0]["x"]), 200.0),
		"Pax skips the wet spot across the field and lays field 2 on the other side, 20 m across (%s)" % str(f.get("more", [])))
	check(str(t["jobs"].back()["id"]) == "tt_farm_lot100" and int(t["jobs"].back()["prio"]) == int(town.cfg["farm"]["prio"]) - 5, "its lot is tt_farm_lot100 at the farm's lot prio")
	check(int(town.staff["f"]["ledger_extra"]["lease_left"]) == 500 and int(town.staff["f"]["ledger_extra"]["lease_price"]) == 700,
		"its land (200 copper) goes onto the farmer's lease")
	check(TownFarmer._farm_centres(town, t, 0).size() == 2, "its lot is not done: the farmer works the first field's 2 blocks only")

	var n: int = t["jobs"].size()
	More.tick(town, t)
	check(t["jobs"].size() == n and (f["more"] as Array).size() == 1, "no third field while field 2's lot waits")

	town.done["tt_farm_lot100"] = true
	check(TownFarmer._farm_centres(town, t, 0).size() == 4 and (TownFarmer._farm_centres(town, t, 0)[2] as Vector2).is_equal_approx(Vector2(195.0, 20.0)),
		"field 2's lot done: 4 blocks, field 2's first block middle at 195, 20")
	More.tick(town, t)
	check((f["more"] as Array).size() == 2 and is_equal_approx(float(f["more"][1]["x"]), 226.0) and is_equal_approx(float(f["more"][1]["z"]), 0.0),
		"field 3: the wet spot and field 2's own place are skipped; 26 m along the first field (%s)" % str(f["more"]))

	town.done["tt_farm_lot101"] = true
	n = t["jobs"].size()
	More.tick(town, t)
	check(t["jobs"].size() == n and (f["more"] as Array).size() == 2 and TownFarmer._farm_centres(town, t, 0).size() == 6, "3 fields (most): no more; the farmer has 6 blocks")
	check(int(town.staff["f"]["ledger_extra"]["lease_left"]) == 700, "field 3's land is on his lease too (300 + 200 + 200)")
	var job: Dictionary = {"farm": 0, "stock": {"turnip_seeds": 600}, "pack": {}}
	TownFarmer._farm_keep(town, t, job, "turnip_seeds", 20000)
	TownFarmer._farm_keep(town, t, job, "turnip", 50)
	check(int(job["stock"]["turnip_seeds"]) == 9600 and int(job["pack"]["7"]) == 11000 and int(job["pack"]["8"]) == 50 and not job["stock"].has("turnip"),
		"seed for a sowing of each of the 3 fields stays with him (16 x 200 x 3 = 9,600); the rest and the turnips go in his pack (F8c-1)")

	# F8b-2: a second farm with its own farmer and lease.
	check(not More.wants_farm(town, t), "7 staff days want 3 fields: the first farm holds them, no second farm")
	t["staff"] = ["f", "a", "b", "c", "d", "e", "g", "h", "i", "j", "k"]
	check(More.want_all(town, t) == 4 and More.want(town, t, 0) == 3 and More.want(town, t, 1) == 1 and More.wants_farm(town, t),
		"12 staff days want 4 fields: the first farm has its 3, so Pax seeks a second farm")
	t["staff"] = ["f", "a", "b", "c", "d", "e", "g", "h", "i", "j", "k", "l", "m", "n"]
	check(More.want_all(town, t) == 5 and More.want(town, t, 1) == 2, "15 staff days: 5 fields, 2 of them on the second farm")
	t["farms"].append({"rect": {"x": 400.0, "z": 0.0, "dir": 0.0, "half_l": 10.0, "half_w": 5.0}, "blocks": [], "last": {}})
	town.done["tt_farm_lot1"] = true
	n = t["jobs"].size()
	More.tick(town, t)
	check(t["jobs"].size() == n and not More.wants_farm(town, t), "the second farm has no farmer yet: no field for it, and no third farm")
	town.staff["f2"] = {"id": "f2", "role": "farmer", "ledger_extra": {"lease_price": 400, "lease_paid": 0, "lease_left": 400}}
	t["staff"].append("f2")
	More.tick(town, t)
	check(not t["farms"][1].has("more"), "its farmhouse has no lot yet: it takes its spot beside the field first")
	t["jobs"].append({"id": "tt_farmhouse_2_lot0", "kind": "lot", "state": "open", "rect": {"x": 400.0, "z": 60.0, "dir": 0.0, "half_l": 6.0, "half_w": 4.0}})
	More.tick(town, t)
	check(not t["farms"][1].has("more"), "its barn has no lot yet either: it takes its spot first, as the first farm's")
	t["jobs"].append({"id": "tt_barn_2_lot0", "kind": "lot", "state": "open", "rect": {"x": 440.0, "z": 60.0, "dir": 0.0, "half_l": 6.0, "half_w": 4.0}})
	More.tick(town, t)
	var f1: Dictionary = t["farms"][1]
	check((f1.get("more", []) as Array).size() == 1 and str(t["jobs"].back()["id"]) == "tt_farm_lot200" and int(town.staff["f2"]["ledger_extra"]["lease_left"]) == 600
		and int(town.staff["f"]["ledger_extra"]["lease_left"]) == 700, "its farmer hired: field 2 of the second farm (lot tt_farm_lot200), its land onto his lease, not the first farmer's (%s)" % str(f1.get("more", [])))
	check(TownFarmer._farm_centres(town, t, 1).size() == 2 and TownFarmer._farm_centres(town, t, 0).size() == 6, "each farm's blocks are its own: 2 on the second (lot not done), 6 on the first")
	town.staff["p"] = {"id": "p", "role": "planner"}
	var t2: Dictionary = {"id": "tt", "x": 0.0, "z": 0.0, "radius_m": 100.0, "works": ["blacksmith"], "farms": [f], "people": {}, "farm_seek": {"retry_day": 99},
		"staff": ["f", "p", "a", "b", "c", "d", "e", "g", "h", "i", "j", "k"], "jobs": t["jobs"].filter(func(j): return str(j["id"]).begins_with("tt_farm_lot")) + [{"id": "tt_farm0", "kind": "farm",
		"farm": 0, "workers": [], "bee_go": "hive", "bee_go_day": 0}]}
	check(More.wants_farm(town, t2), "one farm with its 3 fields, 12 staff days: a second farm is wanted")
	TownFarmer._farm_tick(town, t2)
	check(not t2["jobs"].back().has("bee_go") and t2["farms"].size() == 1, "its seek waits for retry_day, but the farm's own work goes on: the stale bee errand is dropped (review F8b-2 #1)")
	var farm1: Dictionary = {"id": "tt_farm1", "kind": "farm", "farm": 1, "workers": ["f"]}
	check(TownFarmer.other_farm(town, t, town.staff["f"], farm1) and (farm1["workers"] as Array).is_empty(), "the first farmer does not work the second farm: he puts it down")
	check(not TownFarmer.other_farm(town, t, town.staff["f2"], farm1) and not TownFarmer.other_farm(town, t, town.staff["f"], {"kind": "farm", "farm": 0, "workers": []}),
		"each farmer takes his own farm (hire order)")

	# The second farm's farmhouse and root cellar (gap after F8b-2).
	check(TownFarmer.sfx_of(0) == "" and TownFarmer.sfx_of(1) == "_2", "farm keys: farmhouse / root_cellar, then farmhouse_2 / root_cellar_2")
	var mids: Array = []
	var yaws: Array = []
	TownFarmer._farm_house_spots(town, t, town.cfg["works"]["farmhouse_2"], mids, yaws)
	check(mids.size() == 4 and (mids[0] as Vector2).is_equal_approx(Vector2(422.0, 0.0)), "farmhouse_2's spots are beside the second farm's field (%s)" % str(mids))
	t["centre"] = {}
	t["works"] = []
	TownFarmer._farmstead_more(town, t, town.cfg["farm"], 1)
	check(str(t.get("farmhouse_2", {}).get("state", "")) == "build" and town.placed == ["farmhouse_2"], "its farmer hired: Pax places the second farmhouse")
	t["works"] = ["farmhouse_2"]
	t["farmhouse_2"] = {"state": "built", "home": [430.0, 0.0]}
	t["jobs"].append({"id": "tt_farmhouse_2_build", "kind": "build", "value_in": 150, "state": "done"})
	TownFarmer._farmstead_more(town, t, town.cfg["farm"], 1)
	check(town.placed == ["farmhouse_2", "barn_2"] and not t.has("root_cellar_2") and not t.has("farm_fence_2"), "the farmhouse stands: Pax places its barn first (%s)" % str(town.placed))
	TownFarmer._farmstead_more(town, t, town.cfg["farm"], 1)
	check(str(t.get("farm_fence_2", {}).get("state", "")) == "laying" and (t["farm_fence_2"]["sites"] as Array).size() == 6, "then the fence round its field, 6 pieces a tick")
	check(int(t.get("root_cellar_2", {}).get("id", 0)) == 77 and str(t["jobs"].back()["id"]) == "tt_root_cellar_2_build" and str(t["jobs"].back()["works"]) == "root_cellar_2",
		"the farmhouse stands: its root cellar is laid by it (%s)" % str(t["jobs"].back()))
	check(int(town.staff["f2"]["ledger_extra"]["lease_left"]) == 750 and int(town.staff["f"]["ledger_extra"]["lease_left"]) == 700, "the farmhouse's 150 copper go onto the second farmer's lease, not the first's")
	for _i in 5:
		TownFarmer._farmstead_more(town, t, town.cfg["farm"], 1)

	var fj: Dictionary = t["jobs"].back()
	check(str(t["farm_fence_2"].get("state", "")) == "build" and str(fj["id"]) == "tt_farm_fence_2_build" and str(fj["works"]) == "farm_fence_2" and (fj["sites"] as Array).size() == 32,
		"33 fence pieces round the second farm's field (the way in left out): one build order (%s)" % str(fj.get("id", "")))
	t["works"].append_array(["barn_2", "farm_fence_2"])
	t["jobs"].append({"id": "tt_barn_2_build", "kind": "build", "value_in": 250, "state": "done"})
	t["jobs"].append({"id": "tt_farm_fence_2_build", "kind": "build", "value_in": 60, "state": "done"})
	TownFarmer._farmstead_more(town, t, town.cfg["farm"], 1)
	check(int(town.staff["f2"]["ledger_extra"]["lease_left"]) == 1060 and int(town.staff["f"]["ledger_extra"]["lease_left"]) == 700, "its barn (250) and fence (60) go onto the second farmer's lease")
	t["root_cellar_2"] = {"state": "site"}   # its site was taken down
	var nj: int = t["jobs"].size()
	TownFarmer._farmstead_more(town, t, town.cfg["farm"], 1)
	check(t["jobs"].size() == nj + 1 and str(t["root_cellar_2"].get("state", "")) == "build", "a taken-down cellar site is laid again")
	t["works"].append("root_cellar_2")
	check(TownFarmer._cellar_of(town, t, {"farm": 1}) == 40 * 55 and TownFarmer._cellar_of(town, t, {"farm": 0}) == 0, "each farm counts its own root cellar")
	print("test_town_farm_more: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
