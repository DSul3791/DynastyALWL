extends SceneTree

# Placement refusals say why (Dave 31 Oct 2026: the ghost just did nothing) and a rough bed can go INSIDE a lean-to (the bigger lean-to, 2.6 x 2.4 m, covered box 1.3 x 1.2 half).
# Each refusal sends one plain notice: too far, ground too wet, off the ground, too close to another fire, something in the way, too many fires; the bed inside the lean-to's box is
# placed, the same bed 0.9 m to the side of it (within the 1 m gap) is refused, and the lean-to covers the bed.
#   godot --headless --path . --script res://src/worldgen/tools/test_placement_notices.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const Rules := preload("res://src/shared/placement_rules.gd")

var failures: int = 0
var items
var said: Array = []
var ground: Array = [10.0]


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func give(id: String, n: int) -> void:
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of(id), 0, n, Vector3.ZERO)


func place(kit: String, at: Vector3, yaw: int = 0) -> void:
	said.clear()

	if at.distance_to(Vector3(0.0, 10.0, 0.0)) < 30.0:
		items.report_position(1, Vector3(at.x - 1.0, ground[0] + 0.0, at.z - 1.0) if at.y < 5.0 else Vector3(at.x - 1.0, at.y, at.z - 1.0))   # stand beside the spot (near reach)

	var number: int = items.table.number_of(kit)

	if items.is_dead_kit(number):
		items.place_item(1, number, at, 0, yaw)
		return

	var slot: int = items.inventory_of(1).numbers.find(number)
	items.action(1, Net.ACT_PLACE, slot, yaw, 0, at)


func rows(kind_item: String) -> int:
	var n: int = 0

	for k in items._items:
		n += 1 if int(items._items[k].get("number", 0)) == items.table.number_of(kind_item) else 0

	return n


func _init() -> void:
	var dir: String = "user://test_placement_notices"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, t): said.append(str(t))
	items.ground_height = func(_x, _z): return ground[0]
	items.setup(ItemTableScript.load_default(), dir)
	items._goals_loaded = true   # no goals here: a goal's own coins or line ("Goal done" for a bed) would change what this test checks; test_goals covers goals (protocol 119 lifted the `after` lock)
	items.peer_connected_hello(1, "placenotice01")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	items.vitals_of(1)["weight"] = 2000.0
	give("campfire_kit", 4)
	give("lean_to_kit", 2)
	give("rough_bed_kit", 3)

	place("campfire_kit", Vector3(40.0, 10.0, 0.0))
	check(said.has("Too far to place that.") and rows("campfire_kit") == 0, "too far: told so (%s)" % str(said))
	ground[0] = 0.5
	place("campfire_kit", Vector3(2.0, 0.5, 0.0))
	check(said.has("The ground is too wet here."), "wet low ground: told so (%s)" % str(said))
	ground[0] = NAN
	place("campfire_kit", Vector3(2.0, 10.0, 0.0))
	check(said.has("The ground there is not ready yet. Try again in a moment.") and rows("campfire_kit") == 0, "ground not streamed in: told so (%s)" % str(said))
	ground[0] = 10.0
	place("campfire_kit", Vector3(2.0, 14.0, 0.0))
	check(said.has("You cannot place that there: it is too far above or below the ground."), "a point 4 m off its ground: told so (%s)" % str(said))
	place("campfire_kit", Vector3(2.0, 10.0, 0.0))
	check(rows("campfire_kit") == 1 and said.is_empty(), "a good spot places the fire with no complaint")
	place("campfire_kit", Vector3(2.5, 10.0, 0.5))
	check(said.has("Too close to another fire."), "a second fire beside it: told so (%s)" % str(said))
	var gap_was: float = items._fire_gap_m
	items._fire_gap_m = 0.1
	place("campfire_kit", Vector3(2.0, 10.0, 2.0))
	check(rows("campfire_kit") == 2, "no count cap: a second fire past the gap places (Dave 10 Dec 2026, R-BUILD-NO-COUNT-CAPS) (%s)" % str(said))
	items._fire_gap_m = gap_was
	give("chest_kit", 1)
	place("chest_kit", Vector3(2.6, 10.0, 0.5))   # 0.78 m from the fire, inside the 1 m gap (Dave 9 Dec)
	check(said.has("Something is in the way: a fire."), "a chest within the gap of a fire: told so, and what is in the way (QA #243) (%s)" % str(said))

	# Lean-to and bed.
	place("lean_to_kit", Vector3(8.0, 10.0, 6.0))
	var lean: Dictionary = {}

	for k in items._items:
		if items._items[k].has("struct") and str(items._items[k]["struct"]["kind"]) == "lean_to":
			lean = items._items[k]

	check(not lean.is_empty(), "the lean-to is placed")
	place("rough_bed_kit", Vector3(8.0, 10.0, 6.0), 37)
	check(rows("rough_bed") == 1 and said.is_empty(), "a rough bed goes inside the lean-to (%s)" % str(said))
	place("rough_bed_kit", Vector3(8.9, 10.0, 6.0))
	check(rows("rough_bed") == 1 and said.has("Something is in the way: %s." % items.table.name_of(items.table.number_of("rough_bed"))), "a second bed 0.9 m to the side, within the 1 m gap, is refused (%s)" % str(said))
	var bed_row: Dictionary = {}

	for k in items._items:
		if items._items[k].has("struct") and str(items._items[k]["struct"]["kind"]) == "rough_bed":
			bed_row = items._items[k]

	check(not bed_row.is_empty() and is_equal_approx(float(bed_row["struct"]["yaw"]), float(lean["struct"]["yaw"])), "the bed lies along the lean-to (yaw %s against %s)" % [str(bed_row["struct"].get("yaw")), str(lean["struct"]["yaw"])])
	var def: Dictionary = items._structures.get("lean_to", {})
	check(float(def.get("half_x", 0.0)) >= 1.3 and float(def.get("half_z", 0.0)) >= 1.2, "the lean-to is big enough for a bed: covered box %.1f x %.1f m half-sizes" % [float(def.get("half_x", 0.0)), float(def.get("half_z", 0.0))])
	# Water, steep ground and a pot with no fire: every refusal gives a reason (Dino #8, Steve 2 Nov 2026).
	give("chest_kit", 3)
	items.water_depth_at = func(_p): return 2.0
	place("chest_kit", Vector3(20.0, 10.0, 10.0))
	check(said.has("That cannot stand in water."), "a chest over 2 m of water: told so (%s)" % str(said))
	items.water_depth_at = Callable()
	items.ground_height = func(x, _z): return 10.0 + (float(x) - 20.0) * 4.0
	place("chest_kit", Vector3(20.0, 10.0, 10.0))
	check(said.has("The ground is too steep there: dig or fill it level first."), "a chest on a 4 m per metre slope: told so (%s)" % str(said))
	items.ground_height = func(_x, _z): return ground[0]
	give("campfire_pot_kit", 1)
	place("campfire_pot_kit", Vector3(-20.0, 10.0, -10.0))
	check(said.has("The campfire pot hangs over a small fire. Lay a fire first."), "a pot with no fire near: told so (%s)" % str(said))
	# A fire on a foundation (Dave 10 Nov 2026: "its green but when I press to place it says something is in the way"): it is laid on the top.
	var base_at: Vector3 = Vector3(-10.0, 10.3, 20.0)   # a foundation standing 0.3 m proud of the 10 m ground
	items._items[items._next_id] = {"number": items.table.number_of("foundation_section"), "count": 1, "pos": base_at, "left": 1.0e9, "wear": 0, "struct": {"kind": "foundation_section", "yaw": 0.0}}
	items._next_id += 1
	var fires_before: int = rows("campfire_kit")
	give("campfire_kit", 1)
	place("campfire_kit", Vector3(-9.5, 10.6, 20.5))
	var laid: Dictionary = {}

	for k in items._items:
		if items._items[k].has("fire") and Vector2(items._items[k]["pos"].x + 9.5, items._items[k]["pos"].z - 20.5).length() < 0.1:
			laid = items._items[k]

	check(rows("campfire_kit") == fires_before + 1 and not said.any(func(s): return str(s).begins_with("Something is in the way")), "a fire on a foundation is laid (%s)" % str(said))
	var top_m: float = float(items._structures["foundation_section"].get("top_m", 0.3))
	check(not laid.is_empty() and absf(float(laid["pos"].y) - (base_at.y + top_m)) < 0.01, "on the foundation's top, %.2f m (%s)" % [base_at.y + top_m, str(laid.get("pos", "none"))])
	# R-BUILD-PLACE-FREE (Dave 10 Dec 2026): near another player's permanent things only a clan mate builds; the ghost's ask says the same.
	var theirs: Vector3 = Vector3(60.0, 10.0, 60.0)
	items._items[items._next_id] = {"number": items.table.number_of("foundation_section"), "count": 1, "pos": theirs, "left": 1.0e9, "wear": 0, "struct": {"kind": "foundation_section", "yaw": 0.0, "owner": "someoneelse99"}}
	items._next_id += 1
	check(items._others_near(1, "foundation_section", theirs + Vector3(4.0, 0.0, 0.0)) != "", "a foundation 4 m from another player's: refused")
	check(items._others_near(1, "foundation_section", theirs + Vector3(15.0, 0.0, 0.0)) == "", "15 m away: free")
	check(items._others_near(1, "campfire", theirs + Vector3(4.0, 0.0, 0.0)) == "", "a campfire is not permanent: free")
	items.same_clan = func(_a: String, _b: String) -> bool: return true
	check(items._others_near(1, "foundation_section", theirs + Vector3(4.0, 0.0, 0.0)) == "" and items._same_side("someoneelse99", "placenotice01"), "a clan mate builds beside it and it is theirs too")
	items.same_clan = Callable()
	# G13 clan land: another clan's land refuses first (also with the 10 m rule off); a town crew is refused too (G13 review pick); others_in finds another's things.
	items.land_why = func(_key: String, _at: Vector3) -> String: return "That is the Oak clan's land."
	var land_far: String = items._others_near(1, "foundation_section", theirs + Vector3(40.0, 0.0, 0.0))
	var crew_land: String = items._others_near(items.CREW_PEER, "foundation_section", theirs + Vector3(40.0, 0.0, 0.0))
	var keep_m: float = items.others_near_m
	items.others_near_m = 0.0
	var land_off: String = items._others_near(1, "foundation_section", theirs + Vector3(40.0, 0.0, 0.0))
	items.others_near_m = keep_m
	# The ghost's ask hears that refusal from a blueprint's reach (review of #3201): 20 m off it answers why; past BLUEPRINT_REACH_M, and a plain no-wheel
	# kit past the hand reach, get no answer.
	var heard: Array = []
	items.send_wheel_share = func(_p: int, _at: Vector3, _yaw: int, percent: int, why: String) -> void: heard.append([percent, why])
	var stood: Vector3 = items._peer_pos[1]
	items.report_position(1, theirs + Vector3(40.0, 0.0, 20.0))
	items._wheel_ask(1, 0, items.table.number_of("foundation_section_kit"), theirs + Vector3(40.0, 0.0, 0.0))
	items._wheel_ask(1, 0, items.table.number_of("foundation_section_kit"), theirs + Vector3(40.0, 0.0, 20.0 + Rules.BLUEPRINT_REACH_M + 5.0))
	items.land_why = Callable()
	items._wheel_ask(1, 0, items.table.number_of("foundation_section_kit"), theirs + Vector3(40.0, 0.0, 0.0))
	items.send_wheel_share = Callable()
	items.report_position(1, stood)
	check(heard.size() == 1 and int(heard[0][0]) == -1 and str(heard[0][1]).contains("Oak"), "the ghost hears the refusal 20 m off, not past the blueprint reach, and no plain answer past the hand reach (%s)" % str(heard))
	check(land_far.contains("Oak") and crew_land.contains("Oak") and land_off.contains("Oak"), "another clan's land refuses; a town crew is refused too; with the 10 m rule off it still refuses (%s / %s / %s)" % [land_far, crew_land, land_off])
	items._items[items._next_id] = {"number": items.table.number_of("foundation_section"), "count": 1, "pos": theirs + Vector3(100.0, 0.0, 0.0), "left": 1.0e9, "wear": 0, "struct": {"kind": "foundation_section", "yaw": 0.0, "owner": "town_1"}}
	items._next_id += 1
	check(not items.others_in("placenotice01", theirs + Vector3(100.0, 0.0, 0.0), 8.0), "a town's own thing does not stop a claim")
	check(items.others_in("placenotice01", theirs + Vector3(4.0, 0.0, 0.0), 8.0) and not items.others_in("placenotice01", theirs + Vector3(40.0, 0.0, 0.0), 8.0), "others_in finds another player's foundation within 8 m, not 40 m away")
	# QA #243: the refusal names what is in the way: a fire, the piece, or the blueprint of the piece. A saved plan's pieces (one each 150 ms) say no
	# "Blueprint down", so the next piece does not hide a refusal; a hand blueprint still says it.
	var piece_name: String = items.table.name_of(items.table.number_of(str(items._structures["foundation_section"].get("item", "foundation_section"))))
	check(items._in_the_way({"fire": {}, "pos": Vector3.ZERO}) == "a fire", "a fire is named \"a fire\"")
	check(items._in_the_way({"struct": {"kind": "foundation_section"}}) == piece_name, "a piece is named by its item name (%s)" % piece_name)
	check(items._in_the_way({"struct": {"kind": "foundation_section", "site": {}}}) == "the blueprint of " + piece_name, "a site is \"the blueprint of\" its piece")
	check(items._in_the_way({"struct": {"kind": "no_such_piece"}}) == "no such piece", "an unknown kind falls back to its key with spaces")
	var bps: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json")) as Dictionary)["blueprints"]
	var lot: Vector3 = Vector3(-20.0, 10.0, -20.0)
	give("stone_hammer", 1)
	items.report_position(1, Vector3(lot.x, 10.0, lot.z + 2.0))
	said.clear()
	var hand_id: int = items._next_id
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bps["log_foundation"]["number"]), 0, 0, lot)
	check(items._items.has(hand_id) and said.has("Blueprint down. Hit it with a hammer to add the materials."), "a hand blueprint says Blueprint down (%s)" % str(said))
	said.clear()
	var plan_id: int = items._next_id
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bps["log_workbench"]["number"]), Rules.PLAN_PLACE_FLAG + Rules.PLAN_FIRST_FLAG, 0, lot + Vector3(8.0, 0.0, 0.0))
	check(items._items.has(plan_id) and items._items[plan_id]["struct"].has("site") and not said.any(func(s): return str(s).begins_with("Blueprint down")), "a plan piece is placed with no Blueprint down line (%s)" % str(said))
	said.clear()
	var bench_name: String = items.table.name_of(items.table.number_of("log_workbench"))
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bps["log_workbench"]["number"]), Rules.PLAN_PLACE_FLAG, 0, lot + Vector3(8.3, 0.0, 0.0))   # two stations keep gap_m ("close")
	check(said.has("Something is in the way: the blueprint of %s." % bench_name), "a plan piece beside another station's site names the blueprint in the way (%s)" % str(said))
	print("placement notices: %d failures" % failures)
	items._finish_writer()
	quit(1 if failures > 0 else 0)
