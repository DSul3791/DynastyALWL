extends SceneTree

# The camp cook (food plan F7a; src/stream/town_camp_cook.gd): hired for a road camp of 6 sleeping workers once the funds hold 3 days of his
# wage; between meals he fetches the yard's raw meat to the camp's piles; in the hour before the shift ends he roasts it at the first fire
# (cooking.json cooks_into) onto the camp's piles; his nights follow the camp rules; his day off hands him to the plain plan.
# Real town.json, vitals.json, cooking.json; a fake town and pile server.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_camp_cook.gd

const C := preload("res://src/stream/town_camp_cook.gd")
const DAY := 86400.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeTable:
	func entry(id: String) -> Dictionary:
		return {"roast_meat": {"value": 6, "sell_lot": 1}}.get(id, {})


class FakeItems:
	var table := FakeTable.new()
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false
	var coins: int = 20
	var vit: Dictionary = {"fed": 0.0}

	func vitals_of(_peer: int) -> Dictionary:
		return vit

	func _sync_vitals(_peer: int, _now: bool) -> void:
		pass

	func take_coins(_peer: int, copper: int) -> bool:
		if coins < copper:
			return false
		coins -= copper
		return true

	func add_coins(_peer: int, copper: int, _source: String = "pickup") -> void:
		coins += copper

	@warning_ignore("unused_private_class_variable")
	var _vitals_cfg: Dictionary = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()
	var piles: Dictionary = {}   # id -> {by, number, count, pos}
	var next_id: int = 100
	const NUM := {"turnip": 1, "raw_meat": 3, "roast_meat": 5}

	func town_item_number(item: String) -> int:
		return NUM.get(item, 0)

	func town_item_id(number: int) -> String:
		for k in NUM:
			if NUM[k] == number:
				return k
		return ""

	func crew_item_kg(item: String) -> float:
		return 0.5 if item.ends_with("meat") else 0.2

	func crew_pile_count(id: int, tid: String) -> int:
		return int(piles[id]["count"]) if piles.has(id) and str(piles[id]["by"]) == tid else 0

	func crew_pile_take(id: int, tid: String, most: int) -> Array:
		var got: int = mini(crew_pile_count(id, tid), most)

		if got > 0:
			piles[id]["count"] = int(piles[id]["count"]) - got

			if int(piles[id]["count"]) <= 0:   # as server_items: an emptied pile is gone
				piles.erase(id)

		return [0, got]

	func crew_pile_goods(id: int, at: Vector3, number: int, n: int, tid: String) -> int:
		if piles.has(id):
			piles[id]["count"] = int(piles[id]["count"]) + n
			return id

		next_id += 1
		piles[next_id] = {"by": tid, "number": number, "count": n, "pos": at}
		return next_id

	func crew_item_pos(id: int) -> Vector3:
		return piles[id]["pos"] if piles.has(id) else Vector3.INF


class FakeTown:
	var cfg: Dictionary = {}
	var items := FakeItems.new()
	var staff: Dictionary = {}
	var clock: float = 100.0 * 86400.0
	var logs: Array = []
	var working: bool = true
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false

	func _now() -> float:
		return clock

	func _day(s: float) -> int:
		return int(floor(s / 86400.0))

	func _work_day(_seconds: float, _t: Dictionary, _rec: Dictionary = {}) -> bool:
		return working

	func shift_hours(_t: Dictionary) -> Array:
		return [7.0, 17.0]

	func _front_camp(_t: Dictionary, _rec: Dictionary, _npc: Dictionary) -> Dictionary:
		return {"sleep": true}

	func _via_road(_rec: Dictionary, _npc: Dictionary, goal: Vector3) -> Vector3:
		return goal

	func _v3(p: Vector2) -> Vector3:
		return Vector3(p.x, 0.0, p.y)

	func _drop_of(_t: Dictionary, _key: int) -> Dictionary:
		return {"far": 0.0}

	func _larder_foods() -> Array:
		return []

	func _rows_of(role: String) -> Array:
		return (cfg["staff"] as Array).filter(func(r): return str(r.get("role", "")) == role)

	func _hire_role(t: Dictionary, role: String) -> Dictionary:
		var id: String = "tt_npc%d" % ((t["staff"] as Array).size() + 1)
		var rec: Dictionary = {"id": id, "town": "tt", "name": "Hale", "role": role, "wage_copper": int(_rows_of(role)[0]["wage_copper"])}
		staff[id] = rec
		t["staff"].append(id)
		return rec

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)

	var books: Array = []

	func _book(_t: Dictionary, kind: String, item: String, n: int, who: String, copper: int) -> void:
		books.append([kind, item, n, who, copper])


func _init() -> void:
	preload("res://src/stream/town_food.gd")._vitals = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()   # food plan N2: town logic runs on pinned food kcal (town_food_pin.gd)
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town.json"))
	var town := FakeTown.new()
	town.cfg = cfg
	var cc: Dictionary = cfg["camp_cook"]
	check(int(cc["min_crew"]) == 6 and C.cooks_into("raw_meat") == "roast_meat" and C.cooks_into("turnip") == "roast_roots" and C.cooks_into("rabbit_hide") == "",
		"town.json camp_cook block; cooking.json: raw meat roasts into roast meat, a turnip into roast roots, a hide does not cook")
	var t: Dictionary = {"id": "tt", "staff": [], "funds_copper": 1000, "road_camps": {"201": {"pairs": [{"fire": [100.0, 0.0], "works": "tt_rc1"}], "food": {}}}, "tt_rc1": {"state": "site"},
		"yard": {"goods": ["3"], "piles": {"3": 50}}}
	town.items.piles[50] = {"by": "tt", "number": 3, "count": 20, "pos": Vector3(0.0, 0.0, 0.0)}

	for i in 5:
		var id: String = "w%d" % i
		town.staff[id] = {"id": id, "role": "worker", "camp_drop": 201, "camp_at": [105.0, 0.0]}
		t["staff"].append(id)

	C.hire(town, t)
	check((t["staff"] as Array).size() == 5, "5 workers sleep at the camp: no cook")
	town.staff["w5"] = {"id": "w5", "role": "worker", "camp_drop": 201, "camp_at": [105.0, 0.0]}
	t["staff"].append("w5")
	t["funds_copper"] = 3 * 24 - 1
	C.hire(town, t)
	check((t["staff"] as Array).size() == 6, "6 workers, but the funds hold under 3 days of his wage (72): no cook yet")
	t["funds_copper"] = 1000
	C.hire(town, t)
	check((t["staff"] as Array).size() == 6, "the camp's first fire is still a site: no cook yet")
	t["tt_rc1"]["state"] = "built"
	C.hire(town, t)
	var cook: Dictionary = town.staff.get("tt_npc7", {})
	check(str(cook.get("role", "")) == "camp_cook" and str(cook.get("cook_camp", "")) == "201", "6 workers and the funds: Tom hires a camp cook for the camp (%s)" % str(town.logs))
	C.hire(town, t)
	check((t["staff"] as Array).size() == 7, "one cook a camp")
	# 10:00: the piles are short: the fetch run to the yard's raw meat.
	town.clock = 100.0 * DAY + 10.0 * 3600.0
	var npc: Dictionary = {"pos": Vector3(100.0, 0.0, 5.0)}
	var p: Dictionary = C.plan(town, t, cook, npc)
	check(p.get("goal", Vector3.ONE) == Vector3.ZERO and int(cook["camp_drop"]) == 201 and (cook["camp_at"] as Array)[0] == 100.0, "10:00, the camp's piles empty: he walks to the yard's raw meat; his camp is his home (%s)" % str(p))
	npc["pos"] = Vector3.ZERO
	C.plan(town, t, cook, npc)
	check(str(cook["cook"]["fetch"]["stage"]) == "back" and int(cook["cook"]["fetch"]["n"]) == 20 and town.items.crew_pile_count(50, "tt") == 0, "he takes the 20 raw meat (10 kg, under carry_kg 25)")
	p = C.plan(town, t, cook, npc)
	var home: Vector3 = Vector3(103.0, 0.0, 0.0)
	check(p.get("goal", Vector3.ZERO) == home, "back to the camp's food row (%s)" % str(p))
	npc["pos"] = home
	C.plan(town, t, cook, npc)
	var food: Dictionary = t["road_camps"]["201"]["food"]
	check(not cook["cook"].has("fetch") and town.items.crew_pile_count(int(food.get("raw_meat", -1)), "tt") == 20, "the raw meat piled by the first fire (%s)" % str(food))
	t["yard"]["goods"] = []
	# 16:10: the hour before the shift ends: he roasts at the first fire.
	town.clock = 100.0 * DAY + 16.17 * 3600.0
	p = C.plan(town, t, cook, npc)
	check(p.get("goal", Vector3.ZERO) == Vector3(101.5, 0.0, 0.0), "16:10: to the first fire to cook (%s)" % str(p))
	npc["pos"] = Vector3(101.5, 0.0, 0.0)
	p = C.plan(town, t, cook, npc)
	check(p.get("work", false) and int(cook["cook"]["n"]) == 12 and town.items.crew_pile_count(int(food["raw_meat"]), "tt") == 8, "12 raw meat on the fire, roast_s a piece")
	town.clock += 12.0 * 240.0 + 1.0
	C.plan(town, t, cook, npc)
	check(town.items.crew_pile_count(int(food.get("roast_meat", -1)), "tt") == 12 and not cook["cook"].has("until"), "the roast meat onto the camp's piles (%s)" % str(town.logs.back()))
	# Food plan N2 (cooking.json cooks_need): one roast takes 8 radishes; a pile under 8 does not roast.
	var radish: int = town.items.crew_pile_goods(-1, Vector3(103.0, 0.0, 1.0), 0, 7, "tt")
	check(C.cooks_need("radish") == 8 and C.cooks_need("raw_meat") == 1 and C._raw(town, t, {"food": {"radish": radish}}).is_empty(), "7 radishes are short of one roast (cooks_need 8)")
	town.items.crew_pile_goods(radish, Vector3.ZERO, 0, 1, "tt")
	check(C._raw(town, t, {"food": {"radish": radish}}) == ["radish", radish], "8 radishes make one roast")
	town.items.crew_pile_goods(radish, Vector3.ZERO, 0, 12, "tt")
	var rcamp: Dictionary = {"food": {"radish": radish}}
	npc["pos"] = Vector3(101.5, 0.0, 0.0)
	C._roast(town, t, cook, npc, rcamp, "201", Vector2(100.0, 0.0))
	check(int(cook["cook"].get("n", 0)) == 2 and town.items.crew_pile_count(radish, "tt") == 4, "20 radishes: 2 roasts take 16, 4 stay on the pile (n %s)" % str(cook["cook"].get("n")))
	town.clock += 2.0 * 240.0 + 1.0
	C._roast(town, t, cook, npc, rcamp, "201", Vector2(100.0, 0.0))
	check(town.items.crew_pile_count(int(rcamp["food"].get("roast_roots", -1)), "tt") == 2 and C._raw(town, t, rcamp).is_empty(), "2 Roast roots onto the pile; 4 radishes do not roast")
	# cooks_give: an unweighed cod roasts into 3 fish steaks.
	var cod: int = town.items.crew_pile_goods(-1, Vector3(103.0, 0.0, 2.0), 0, 1, "tt")
	var ccamp: Dictionary = {"food": {"cod": cod}}
	C._roast(town, t, cook, npc, ccamp, "201", Vector2(100.0, 0.0))
	town.clock += 240.0 + 1.0
	C._roast(town, t, cook, npc, ccamp, "201", Vector2(100.0, 0.0))
	check(C.cooks_give("cod") == 3 and town.items.crew_pile_count(int(ccamp["food"].get("roast_fish_large", -1)), "tt") == 3, "one cod roasts into 3 large fish steaks (cooks_give)")
	town.clock = 100.0 * DAY + 23.0 * 3600.0
	check(C.plan(town, t, cook, npc).get("sleep", false), "23:00: his bed at the camp")
	town.clock = 101.0 * DAY + 0.5 * 3600.0
	check(C.plan(town, t, cook, npc).get("sleep", false) and cook.has("camp_at"), "0:30, before the day's pay: still his bed at the camp (his work week, not the pay)")
	town.clock = 101.0 * DAY + 10.0 * 3600.0
	town.items.crew_pile_take(int(food["raw_meat"]), "tt", 99)
	town.items.crew_pile_take(int(food["roast_meat"]), "tt", 99)
	var logs0: int = town.logs.size()
	C.plan(town, t, cook, npc)
	p = C.plan(town, t, cook, npc)
	check(int(cook["cook"].get("no_food_day", -1)) == 101 and not cook["cook"].has("fetch") and town.logs.size() == logs0 + 1 and p.has("face"),
		"no food anywhere: one log line, he stays by his fire and looks again tomorrow (%s)" % str(p))
	# F7b: a player's bowl at the camp.
	var tree: Dictionary = {"nodes": {"post": {"choices": [{"text": "Goodbye.", "goto": "bye"}]}}}
	C.add_choices("worker", tree)
	check((tree["nodes"]["post"]["choices"] as Array).size() == 1, "a worker's talk: no bowl choice")
	C.add_choices("camp_cook", tree)
	check(str(tree["nodes"]["post"]["choices"][0]["text"]) == C.BOWL_CHOICE and tree["nodes"]["camp_bowl"]["effects"][0] == {"temple": "camp_bowl"}, "the cook's talk: \"A bowl, please.\" first, through the temple talk effect")
	food["blueberries"] = town.items.crew_pile_goods(-1, Vector3.ZERO, 7, 1, "tt")   # 4 kcal: the crew check below holds
	check(C.bowl(town, t, cook, 1) == "Nothing is cooked yet. Come back at mealtime.", "berries on the piles but nothing cooked: no bowl (only a roast is sold)")
	food["roast_meat"] = town.items.crew_pile_goods(int(food.get("roast_meat", -1)), Vector3.ZERO, 5, 24, "tt")
	var funds0: int = int(t["funds_copper"])
	check(C.bowl(town, t, cook, 1).begins_with("The crew eats first") and town.items.crew_pile_count(int(food["roast_meat"]), "tt") == 24,
		"24 roast meat (16,800 kcal) is the day of the crew of 6 and the cook: nothing to spare")
	town.items.crew_pile_goods(int(food["roast_meat"]), Vector3.ZERO, 5, 1, "tt")
	var said: String = C.bowl(town, t, cook, 1)
	check(said.contains("8 copper") and town.items.coins == 12 and int(t["funds_copper"]) == funds0 + 8 and float(town.items.vit["fed"]) == 700.0 and town.items.crew_pile_count(int(food["roast_meat"]), "tt") == 24,
		"one over the crew's day: a bowl of roast meat at R (W 6 x 1.2 = 8 copper) into the funds, 700 kcal eaten (%s)" % said)
	check(town.books.back() == ["sell", "camp bowl", 1, "a visitor", 8], "booked as a sale")
	town.items.crew_pile_goods(int(food["roast_meat"]), Vector3.ZERO, 5, 1, "tt")
	town.items.coins = 3
	check(C.bowl(town, t, cook, 1) == "A bowl is 8 copper, friend." and town.items.crew_pile_count(int(food["roast_meat"]), "tt") == 25, "3 copper: no bowl, nothing taken")
	town.items.vit["fed"] = 2400.0
	town.items.coins = 20
	check(C.bowl(town, t, cook, 1).begins_with("You are not hungry"), "a full stomach: no bowl")
	town.working = false
	check(C.plan(town, t, cook, npc).is_empty() and not cook.has("camp_at"), "his day off: the plain plan (home)")
	print("test_town_camp_cook: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
