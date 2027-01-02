extends SceneTree

# The Log raft (Dave 13 Dec 2026, docs/design/LOG_RAFT.md; src/stream/server_rafts.gd). The wind sum: speed = sail share x min(wind m/s x 0.35
# x cos(angle off downwind), 3.2 m/s), nothing past 45 degrees off downwind; furled with the anchor up it drifts at 5% of the wind. On the
# server: set with the hammer on water of any depth under all of it (Dave 15 Dec 2026), on the surface, anchor down; E at the tiller makes the captain;
# W with the anchor down is refused; X lifts the anchor, W sails it downwind at the wind's pace; X stops it at once, furls and drops the anchor;
# let go with the anchor up it drifts downwind; it stops aground where the water is too shallow.
# Damage (design step 3, LOG_RAFT.md 5.10): 400 hit points (refined); running aground faster than 1 m/s costs 25 hit points a m/s over it, slower
# costs nothing; the hammer mends hits and wear; at 0, by a hit or by wear, it breaks apart, the captain lets go, half its materials wash ashore.
#   godot --headless --path . --script res://src/worldgen/tools/test_rafts.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const RaftsScript := preload("res://src/stream/server_rafts.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const HeldTool := preload("res://src/worldgen/tools/held_tool.gd")
const PlacementRules := preload("res://src/shared/placement_rules.gd")
const RaftBob := preload("res://src/client/raft_bob.gd")
const RaftLook := preload("res://src/client/raft_look.gd")
const DIR := "user://test_rafts"
const OP_TAKE := 0
const OP_LEAVE := 1
const OP_SAIL_UP := 2
const OP_SAIL_DOWN := 3
const OP_STEER := 4
const OP_ANCHOR := 5

var passes: int = 0
var failures: int = 0
var said: Array = []
var captain_sent: Array = []
var rows_sent: Array = []
var weather: Dictionary = {"wind": 0.0, "wind_dir": PI * 0.5}   # wind_dir PI/2: the wind blows toward +Z


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	_shared()
	_server()
	_damage()
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


func _cfg() -> Dictionary:
	var rows: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]
	return RaftsScript.cfg_of(rows.get("log_raft", {}))


# The wind level (0..1) that gives `mps` (Weather.wind_mps: 20 x wind^1.3).
static func _wind_for(mps: float) -> float:
	return pow(mps / 20.0, 1.0 / 1.3)


func _shared() -> void:
	var c: Dictionary = _cfg()
	check(is_equal_approx(float(c.get("hull_factor", 0.0)), 0.35) and is_equal_approx(float(c.get("top_mps", 0.0)), 3.2) and is_equal_approx(float(c.get("max_off_wind_deg", 0.0)), 45.0), "the raft row: hull factor 0.35, top speed 3.2 m/s (walking), 45 degrees off downwind (%s)" % str(c))
	var down: float = PI * 0.5   # toward +Z, where a raft at yaw 0 points its bow
	check(is_equal_approx(RaftsScript.wind_speed(c, 6.0, 0.0, down), 2.1), "6 m/s straight downwind: 6 x 0.35 = 2.1 m/s (%s)" % RaftsScript.wind_speed(c, 6.0, 0.0, down))
	check(is_equal_approx(RaftsScript.wind_speed(c, 20.0, 0.0, down), 3.2), "a gale is capped at walking speed, 3.2 m/s, no sprint")
	check(absf(RaftsScript.wind_speed(c, 6.0, 30.0, down) - 2.1 * cos(deg_to_rad(30.0))) < 0.001, "30 degrees off downwind: cos 30 of it")
	check(absf(RaftsScript.wind_speed(c, 6.0, -44.0, down) - 2.1 * cos(deg_to_rad(44.0))) < 0.001, "44 degrees off the other way still sails")
	check(RaftsScript.wind_speed(c, 6.0, 50.0, down) == 0.0 and RaftsScript.wind_speed(c, 6.0, 180.0, down) == 0.0, "past 45 degrees off downwind, and upwind, the sail does not drive (Dave 13 Dec 2026)")
	check(RaftsScript.target_speed(c, {"sail": 3, "anchor": true}, 6.0, 0.0, down) == 0.0, "anchored: no speed")
	check(is_equal_approx(RaftsScript.target_speed(c, {"sail": 0, "anchor": false}, 6.0, 0.0, down), 0.3), "furled, anchor up: drifts at 5% of the wind, 0.3 m/s in 6 m/s")
	check(is_equal_approx(RaftsScript.target_speed(c, {"sail": 1, "anchor": false}, 6.0, 0.0, down), 0.7), "one sail step of three: a third of 2.1 m/s")

	# On the sea the drawn boat rides the drawn swell (Dave 18 Dec 2026: a raft blueprint "half underwater"); the deck solids rise with it, untilted.
	var look: Node3D = RaftLook.build(c, [0, 1])
	var deck_rise: Node3D = look.get_node_or_null("DeckRise") as Node3D
	var hull: Node3D = look.get_node_or_null("Hull") as Node3D
	check(deck_rise != null and hull != null and not bool(deck_rise.get("tilt")), "the raft's look: a rocking hull and an untilted deck that rises with it")
	RaftBob.sea_height = func(p: Vector3) -> float: return 0.3 + p.z * 0.01   # a swell 0.3 m up, rising toward +Z (the bow)

	if deck_rise != null and hull != null:
		hull.call("_process", 0.0)
		deck_rise.call("_process", 0.0)
		check(is_equal_approx(hull.position.y, 0.3) and is_equal_approx(deck_rise.position.y, 0.3), "on the sea both rise to the swell under the boat (%s, %s)" % [hull.position.y, deck_rise.position.y])
		check(hull.rotation.x < 0.0 and deck_rise.rotation.x == 0.0, "the hull tilts bow up on a rising swell; the deck solids do not tilt")

	RaftBob.sea_height = Callable()
	look.free()


func _rafts(items) -> Array:
	var out: Array = []

	for id in items._items:
		var it: Dictionary = items._items[id]

		if it.has("struct") and str(it["struct"].get("kind", "")) == "log_raft":
			out.append(int(id))

	return out


# Where `p` is on raft `it`'s deck: in the raft's own frame.
static func _local(it: Dictionary, p: Vector3) -> Vector3:
	return Basis(Vector3.UP, deg_to_rad(float(it["struct"]["yaw"]))).inverse() * (p - (it["pos"] as Vector3))


func _run(items, seconds: float) -> void:
	var t: float = 0.0

	while t < seconds:
		items._rafts.tick(0.2)
		t += 0.2


func _server() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, added, _r): rows_sent.append_array(added)
	items.send_notice = func(_p, text): said.append(str(text))
	items.send_raft_captain = func(_p, raft_id): captain_sent.append(int(raft_id))
	items.ground_height = func(_x, _z): return -3.0
	items.ground_now = func(_x, _z): return -3.0
	items.ground_material = func(_x, _z): return "sand"
	items.game_seconds = func(): return 12.0 * 3600.0
	items.rain_now = func(): return 0.0
	items.edits_near = func(_point, _radius): return []
	items.water_depth_at = func(pos: Vector3) -> float: return 3.0 if pos.x < 100.0 else (0.2 if pos.x < 200.0 else 0.0)   # open water, a sand bar from x 100 on, dry land from x 200
	items.water_level_at = func(_pos: Vector3) -> float: return 0.0
	items.weather_now = func() -> Dictionary: return weather
	items.setup(ItemTableScript.load_default(), DIR)
	items.peer_connected_hello(1, "raft-key-000001")
	items.report_position(1, Vector3(0.0, 0.5, 0.0))
	var bp: Dictionary = {}

	for number in items._blueprints:
		if str(items._blueprints[number].get("structure", "")) == "log_raft":
			bp = items._blueprints[number]

	check(not bp.is_empty() and str(bp["category"]) == "Boats" and int(bp.get("hammer", 0)) == 1, "the Log raft is a hammer blueprint under Boats (coordinator decision 13 Dec 2026)")
	var cost: Array = []

	for need in bp.get("cost", []):
		cost.append("%s %d" % [str(need[0]), int(need[1])])

	check(" ".join(cost) == "log 10 lumber 24 rope 12 fibre_cloth 6 stick 10", "its materials are the ones Dave approved (%s)" % " ".join(cost))

	if bp.is_empty():
		return

	var inv = items.inventory_of(1)
	inv.add(items.table.number_of("wooden_hammer"), 1)
	inv.move(inv.numbers.find(items.table.number_of("wooden_hammer")), 0)

	# Half on the beach: refused, with why. Only water under all of it counts, not its depth (Dave 15 Dec 2026: "it should just need to be in water").
	items.report_position(1, Vector3(199.0, 0.5, 0.0))
	said.clear()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 0, 0, Vector3(199.0, 0.0, 4.0))
	check(_rafts(items).is_empty() and said.size() > 0 and str(said[-1]).contains("must float on water"), "half on dry land it is refused with why (%s)" % str(said))
	var raft_row: Dictionary = items._structures.get("log_raft", {})
	var bar_depth := func(x: float, _z: float) -> float: return 0.2 if x < 200.0 else 0.0
	check(PlacementRules.boat_on_water(raft_row, Vector3(150.0, 0.0, 4.0), 0.0, bar_depth), "0.2 m of water under all of it is enough to set it down (ghost and server share the rule)")
	check(not PlacementRules.boat_on_water(raft_row, Vector3(199.0, 0.0, 4.0), 0.0, bar_depth), "a corner on dry land is not")

	# On open water: a blueprint site first, filled with the hammer like any piece.
	items.report_position(1, Vector3(-40.0, 0.5, 0.0))
	said.clear()
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 0, 0, Vector3(-40.0, 0.0, 4.0))
	var ids: Array = _rafts(items)
	check(ids.size() == 1 and items._items[ids[0]]["struct"].has("site") and not items._rafts.is_raft(items._items[ids[0]]), "on open water the blueprint goes down as a site, not yet a raft (%s)" % str(said))
	var site_ids: Array = ids.duplicate()
	# A saved plan's raft (Remove blueprints takes one plan, Dave 31 Dec 2026): its site joins the plan batch like any plan piece.
	items.report_position(1, Vector3(-80.0, 0.5, 0.0))
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), PlacementRules.PLAN_PLACE_FLAG + PlacementRules.PLAN_FIRST_FLAG, 0, Vector3(-80.0, 0.0, 4.0))
	var plan_raft: Array = _rafts(items).filter(func(x): return not site_ids.has(x))
	check(plan_raft.size() == 1 and ItemsScript._plan_batch_id(items._items[plan_raft[0]]) == int(plan_raft[0]), "a plan's raft site carries its plan batch (%s)" % str(said))

	for x in plan_raft:
		site_ids.append(x)

	items.report_position(1, Vector3(-40.0, 0.5, 0.0))

	for need in bp["cost"]:
		inv.add(items.table.number_of(str(need[0])), int(need[1]))

	check(ids.size() == 1 and HeldTool.hit_site(items, ids[0]) and items._rafts.is_raft(items._items[ids[0]]) and bool(items._items[ids[0]]["struct"]["raft"]["anchor"]), "hit with the hammer and its materials in, the site becomes a raft with its anchor down")

	# Placed whole (free build; the site's filling is the hammer's own test): it floats on the surface, its anchor down, its sail furled.
	items.free_build = true
	items.report_position(1, Vector3(0.0, 0.5, 0.0))
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp["number"]), 0, 0, Vector3(0.0, 0.0, 4.0))
	ids = _rafts(items).filter(func(x): return not site_ids.has(x))
	check(ids.size() == 1, "placed on open water (%s)" % str(said))

	if ids.is_empty():
		return

	var id: int = ids[0]
	var it: Dictionary = items._items[id]
	check(is_equal_approx(float((it["pos"] as Vector3).y), 0.0), "it floats at the water's surface, not on the bed (%s)" % str(it["pos"]))
	check(bool(it["struct"]["raft"]["anchor"]) and int(it["struct"]["raft"]["sail"]) == 0, "placed with its anchor down and its sail furled (Dave 13 Dec 2026)")
	check(str(items._struct_extra(it).get("raft", [])) == str([0, 1]), "its row sends the sail step and the anchor (%s)" % str(items._struct_extra(it)))
	weather["wind"] = _wind_for(6.0)
	var start: Vector3 = it["pos"]
	_run(items, 5.0)
	check((it["pos"] as Vector3).is_equal_approx(start), "anchored and nobody at the tiller, it stays put in the wind")

	# Step 2: the deck is a floor. A straw bed and a campfire go on it, at the deck's top (LOG_RAFT.md 5.7).
	var deck_top: float = float((it["pos"] as Vector3).y) + 0.36
	items.report_position(1, Vector3(0.0, deck_top + 0.9, 3.5))
	said.clear()
	var bed_id: int = items._next_id
	items.place_piece(1, "straw_bed_kit", Vector3(0.8, deck_top, 6.0), 0)
	check(items._items.has(bed_id) and absf(float(items._items[bed_id]["pos"].y) - deck_top) < 0.02, "a straw bed stands on the raft's deck, over the sea (%s)" % str(said))
	said.clear()
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("campfire_kit"), 0, 1, Vector3.ZERO)
	var fire_id: int = items._next_id
	items.place_item(1, items.table.number_of("campfire_kit"), Vector3(-1.3, deck_top, 1.8), 0, 0)
	check(items._items.has(fire_id) and absf(float(items._items[fire_id]["pos"].y) - deck_top) < 0.02, "a campfire lies on the raft's deck (%s)" % str(said))
	var bed_local: Vector3 = _local(it, items._items[bed_id]["pos"]) if items._items.has(bed_id) else Vector3.ZERO
	var fire_local: Vector3 = _local(it, items._items[fire_id]["pos"]) if items._items.has(fire_id) else Vector3.ZERO

	# The tiller: too far, then from beside it.
	items.report_position(1, Vector3(0.0, 0.5, 10.0))
	said.clear()
	items.action(1, Net.ACT_RAFT, id, OP_TAKE, 0, Vector3.ZERO)
	check(not items._rafts.raft_of.has(1) and str(said).contains("tiller"), "from 8 m off the tiller: go to the tiller (%s)" % str(said))
	var tiller: Vector3 = items._rafts.tiller_pos(it)
	items.report_position(1, tiller + Vector3(0.0, 0.9, 0.0))
	items.action(1, Net.ACT_RAFT, id, OP_TAKE, 0, Vector3.ZERO)
	check(int(items._rafts.raft_of.get(1, 0)) == id and captain_sent.has(id), "E at the tiller: the captain, and the client is told")
	check(int(items._goal_state_of(1).get("goal_counts", {}).get("event:raft_steered", 0)) >= 1, "taking the tiller counts for the goal \"Take the tiller of your boat\"")

	# W with the anchor down: refused; X lifts it; three W: full sail.
	said.clear()
	items.action(1, Net.ACT_RAFT, 0, OP_SAIL_UP, 0, Vector3.ZERO)
	check(int(it["struct"]["raft"]["sail"]) == 0 and str(said).contains("anchor"), "W with the anchor down: told to lift it (%s)" % str(said))
	items.action(1, Net.ACT_RAFT, 0, OP_ANCHOR, 0, Vector3.ZERO)
	check(not bool(it["struct"]["raft"]["anchor"]), "X lifts the anchor")

	for k in 4:
		items.action(1, Net.ACT_RAFT, 0, OP_SAIL_UP, 0, Vector3.ZERO)

	check(int(it["struct"]["raft"]["sail"]) == 3, "W raises the sail a step at a time, up to full (%d)" % int(it["struct"]["raft"]["sail"]))
	start = it["pos"]
	_run(items, 30.0)
	var moved: Vector3 = (it["pos"] as Vector3) - start
	var speed: float = float(items._rafts.live[id]["speed"])
	check(moved.z > 20.0 and absf(moved.x) < 0.01, "it sails downwind, the way the bow points (%s)" % str(moved))
	check(absf(speed - 2.1) < 0.1, "after 30 s it goes at what the wind gives, 2.1 m/s in 6 m/s (%s)" % speed)
	check(items._items.has(bed_id) and _local(it, items._items[bed_id]["pos"]).distance_to(bed_local) < 0.01, "the bed rides on the deck where it was put")
	check(items._items.has(fire_id) and _local(it, items._items[fire_id]["pos"]).distance_to(fire_local) < 0.01, "the campfire rides on the deck where it was put")

	# Steering: the bow turns, and a heading past 45 degrees off downwind slows it to a stop.
	items.action(1, Net.ACT_RAFT, 1, OP_STEER, 0, Vector3.ZERO)
	_run(items, 6.0)
	items.action(1, Net.ACT_RAFT, 0, OP_STEER, 0, Vector3.ZERO)
	var yaw: float = float(it["struct"]["yaw"])
	check(yaw > 30.0 and yaw < 80.0, "steering turns the bow (%s degrees)" % yaw)
	items.action(1, Net.ACT_RAFT, 1, OP_STEER, 0, Vector3.ZERO)
	_run(items, 20.0)
	items.action(1, Net.ACT_RAFT, 0, OP_STEER, 0, Vector3.ZERO)
	_run(items, 40.0)
	check(float(it["struct"]["yaw"]) > 50.0 and float(items._rafts.live[id]["speed"]) < 0.1, "turned past 45 degrees off downwind, it slows to a stop (%s degrees, %s m/s)" % [it["struct"]["yaw"], items._rafts.live[id]["speed"]])
	check(items._items.has(bed_id) and _local(it, items._items[bed_id]["pos"]).distance_to(bed_local) < 0.01 and absf(angle_difference(deg_to_rad(float(items._items[bed_id]["struct"]["yaw"])), deg_to_rad(float(it["struct"]["yaw"])))) < 0.01, "turned, the bed turns with the raft and keeps its place on the deck")
	it["struct"]["yaw"] = 0.0
	items._items[bed_id]["struct"]["yaw"] = 0.0
	items._items[bed_id]["pos"] = (it["pos"] as Vector3) + bed_local
	items._items[fire_id]["pos"] = (it["pos"] as Vector3) + fire_local
	_run(items, 30.0)

	# X: speed 0 at once, sail furled, anchor down; the players near are sent it (the captain beside the tiller, as the client keeps them).
	items.report_position(1, items._rafts.tiller_pos(it) + Vector3(0.0, 0.9, 0.0))
	items._sync_world_items()   # the full sync: the raft is known to the player with its sail set
	rows_sent.clear()
	items.action(1, Net.ACT_RAFT, 0, OP_ANCHOR, 0, Vector3.ZERO)
	check(bool(it["struct"]["raft"]["anchor"]) and int(it["struct"]["raft"]["sail"]) == 0 and float(items._rafts.live[id]["speed"]) == 0.0, "X stops it at once, furls the sail and drops the anchor (Dave 13 Dec 2026)")
	var furled_sent: bool = false

	for row in rows_sent:
		if int(row[0]) == id and row.size() > 5 and typeof(row[5]) == TYPE_DICTIONARY and str(row[5].get("raft", [])) == str([0, 1]):
			furled_sent = true

	check(furled_sent, "the players near are sent the furled sail and the anchor down, though it stands still (%d rows)" % rows_sent.size())
	start = it["pos"]
	_run(items, 5.0)
	check((it["pos"] as Vector3).is_equal_approx(start), "at anchor it holds its place")

	# Any player on the deck can press X, not only the captain (A-33); one off the deck cannot.
	items.peer_connected_hello(2, "raft-key-000002")
	items.report_position(2, (it["pos"] as Vector3) + Vector3(0.0, 1.3, 30.0))
	items.action(2, Net.ACT_RAFT, id, OP_ANCHOR, 0, Vector3.ZERO)
	check(bool(it["struct"]["raft"]["anchor"]), "a player in the water beside it cannot lift the anchor")
	items.report_position(2, (it["pos"] as Vector3) + Vector3(-1.0, 1.3, 0.5))
	items.action(2, Net.ACT_RAFT, id, OP_ANCHOR, 0, Vector3.ZERO)
	check(not bool(it["struct"]["raft"]["anchor"]), "a second player on the deck lifts the anchor with X")
	items.action(2, Net.ACT_RAFT, id, OP_ANCHOR, 0, Vector3.ZERO)
	check(bool(it["struct"]["raft"]["anchor"]) and float(items._rafts.live[id]["speed"]) == 0.0, "and drops it again")
	items.peer_left(2)

	# Anchor up, tiller let go: it drifts downwind.
	items.action(1, Net.ACT_RAFT, 0, OP_ANCHOR, 0, Vector3.ZERO)
	items.action(1, Net.ACT_RAFT, 0, OP_LEAVE, 0, Vector3.ZERO)
	check(not items._rafts.raft_of.has(1) and captain_sent[-1] == 0, "E again lets go of the tiller")
	start = it["pos"]
	_run(items, 30.0)
	check(((it["pos"] as Vector3) - start).z > 2.0 and int(it["struct"]["raft"]["sail"]) == 0, "with the anchor up and nobody at the tiller it drifts downwind (Dave 13 Dec 2026: \"if the anchor is up it will drift\") (%s)" % str((it["pos"] as Vector3) - start))

	# Aground: sailing east toward the sand bar it stops short of it.
	items.report_position(1, items._rafts.tiller_pos(it) + Vector3(0.0, 0.9, 0.0))
	items.action(1, Net.ACT_RAFT, id, OP_TAKE, 0, Vector3.ZERO)
	weather["wind_dir"] = 0.0   # toward +X
	it["struct"]["yaw"] = 90.0   # the bow east
	it["pos"] = Vector3(90.0, 0.0, (it["pos"] as Vector3).z)

	for k in 3:
		items.action(1, Net.ACT_RAFT, 0, OP_SAIL_UP, 0, Vector3.ZERO)

	said.clear()
	_run(items, 40.0)
	check(float((it["pos"] as Vector3).x) < 100.0 and float((it["pos"] as Vector3).x) > 95.0 and str(said).contains("aground"), "at the sand bar it runs aground and stops (%s, %s)" % [it["pos"], said])

	# Taken down with a captain at the tiller: the captain is let go and told.
	var spare: Array = site_ids.duplicate()

	if not spare.is_empty():
		var other: int = spare[0]
		items.report_position(1, items._rafts.tiller_pos(items._items[other]) + Vector3(0.0, 0.9, 0.0))
		items.action(1, Net.ACT_RAFT, other, OP_TAKE, 0, Vector3.ZERO)
		check(int(items._rafts.raft_of.get(1, 0)) == other, "the captain of the second raft")
		items._items.erase(other)
		items._rafts.tick(0.2)
		check(not items._rafts.raft_of.has(1) and captain_sent[-1] == 0, "the raft gone, its captain is let go and the client told")
		items.report_position(1, items._rafts.tiller_pos(it) + Vector3(0.0, 0.9, 0.0))

	# Saved and loaded: the anchor state comes back (up here: a new raft's default is down, so this proves it was kept).
	check(not bool(it["struct"]["raft"]["anchor"]), "the first raft still has its anchor up before the restart")
	items.save()
	items._finish_writer()   # the background write lands before the restart reads it
	var again = ItemsScript.new()
	again.send_full = func(_p, _b): pass
	again.send_slots = func(_p, _b): pass
	again.send_world_items = func(_p, _a, _r): pass
	again.setup(ItemTableScript.load_default(), DIR)
	var back: Dictionary = {}

	for other_id in again._items:   # ids are given again at load: found by kind
		var row: Dictionary = again._items[other_id]

		if row.has("struct") and str(row["struct"].get("kind", "")) == "log_raft" and not row["struct"].has("site"):
			back = row
	check(not back.is_empty() and back["struct"].has("raft") and not bool(back["struct"]["raft"].get("anchor", true)), "a restart keeps the raft with its anchor up: it drifts on (%s)" % str(back.get("struct", {}).get("raft")))


func _loose(items, key: String, min_x: float) -> int:
	var n: int = 0
	var number: int = items.table.number_of(key)

	for id in items._items:
		var it: Dictionary = items._items[id]

		if not it.has("struct") and int(it.get("number", 0)) == number and float((it["pos"] as Vector3).x) >= min_x:
			n += int(it["count"])

	return n


func _damage() -> void:
	var dir: String = DIR + "_damage"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(str(text))
	items.send_raft_captain = func(_p, raft_id): captain_sent.append(int(raft_id))
	items.ground_height = func(x, _z): return -3.0 if x < 110.0 else 1.0
	items.ground_now = func(x, _z): return -3.0 if x < 110.0 else 1.0
	items.ground_material = func(_x, _z): return "sand"
	items.game_seconds = func(): return 12.0 * 3600.0
	items.rain_now = func(): return 0.0
	items.edits_near = func(_point, _radius): return []
	items.water_depth_at = func(pos: Vector3) -> float: return 3.0 if pos.x < 100.0 else (0.2 if pos.x < 110.0 else 0.0)   # open water, a sand bar, then dry shore from x 110
	items.water_level_at = func(_pos: Vector3) -> float: return 0.0
	items.weather_now = func() -> Dictionary: return weather
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "raft-key-000002")
	items.free_build = true
	var rule: Dictionary = items._wear_rule("log_raft")
	check(int(rule.get("hp", 0)) == 400 and str(rule.get("tier", "")) == "refined", "the raft is a refined piece with 400 hit points (LOG_RAFT.md A-24) (%s)" % str(rule))
	var bp: int = 0

	for number in items._blueprints:
		if str(items._blueprints[number].get("structure", "")) == "log_raft":
			bp = int(number)

	items.report_position(1, Vector3(80.0, 0.5, 0.0))
	items.action(1, Net.ACT_PLACE_BLUEPRINT, bp, 0, 0, Vector3(80.0, 0.0, 4.0))
	var ids: Array = _rafts(items)
	check(ids.size() == 1, "a raft placed for the damage checks")

	if ids.is_empty():
		return

	var id: int = ids[0]
	var it: Dictionary = items._items[id]
	it["struct"]["yaw"] = 90.0   # the bow east, toward the sand bar
	weather["wind_dir"] = 0.0
	weather["wind"] = _wind_for(6.0)   # 2.1 m/s at full sail
	items.report_position(1, items._rafts.tiller_pos(it) + Vector3(0.0, 0.9, 0.0))
	items.action(1, Net.ACT_RAFT, id, OP_TAKE, 0, Vector3.ZERO)
	items.action(1, Net.ACT_RAFT, 0, OP_ANCHOR, 0, Vector3.ZERO)

	for k in 3:
		items.action(1, Net.ACT_RAFT, 0, OP_SAIL_UP, 0, Vector3.ZERO)

	said.clear()
	_run(items, 30.0)
	var lost: float = float(it["struct"]["raft"].get("dmg", 0.0))
	check(lost > 20.0 and lost < 30.0 and str(said).contains("hit points left"), "aground at about 2.1 m/s: about 27 hit points lost (25 a m/s over 1), and the captain is told (%s, %s)" % [lost, said])
	check(absf(items.piece_condition(id) - (1.0 - lost / 400.0)) < 0.001, "the condition falls by the hit points lost (%s)" % items.piece_condition(id))
	_run(items, 10.0)
	check(is_equal_approx(float(it["struct"]["raft"].get("dmg", 0.0)), lost), "lying aground costs nothing more")

	# Slow: under 1 m/s into the bar again costs nothing.
	it["pos"] = Vector3(96.0, 0.0, 4.0)
	items._rafts.live[id]["aground"] = false
	items._rafts.live[id]["speed"] = 0.0
	weather["wind"] = _wind_for(2.0)   # 0.7 m/s at full sail
	_run(items, 30.0)
	check(is_equal_approx(float(it["struct"]["raft"].get("dmg", 0.0)), lost) and bool(items._rafts.live[id]["aground"]), "aground at 0.7 m/s: no damage")

	# The restart keeps the hits.
	var st: Dictionary = {}
	items._rafts.restore_state(st, items._rafts.saved_state(it))
	check(is_equal_approx(float(st.get("raft", {}).get("dmg", 0.0)), lost), "a restart keeps the hit points lost (%s)" % str(st))

	# The hammer mends it.
	var inv = items.inventory_of(1)
	inv.add(items.table.number_of("wooden_hammer"), 1)
	inv.move(inv.numbers.find(items.table.number_of("wooden_hammer")), 0)

	for need in items._blueprints[bp]["cost"]:
		inv.add(items.table.number_of(str(need[0])), int(need[1]))

	items.report_position(1, it["pos"] + Vector3(1.5, 0.5, 0.0))
	said.clear()
	items.action(1, Net.ACT_REPAIR_STRUCT, id, HeldTool.slot_of(items, "hammer") + 1, 0, Vector3.ZERO)
	check(not it["struct"]["raft"].has("dmg") and is_equal_approx(items.piece_condition(id), 1.0), "the hammer in Repair mode mends the hits (%s)" % str(said))

	# G12 boat trade: a wave over the deck takes ceil(25 percent) of one stack from a chest standing on it; the raft takes no harm.
	var top: Vector3 = (it["pos"] as Vector3) + Vector3(0.0, 0.36, 0.0)
	items.report_position(1, top + Vector3(0.0, 0.9, 0.0))
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("chest_kit"), 0, 1, Vector3.ZERO)
	var chest_id: int = items._next_id
	items.place_item(1, items.table.number_of("chest_kit"), top + Vector3(1.3, 0.0, 0.0), 0, 0)
	items.free_build = true   # place_piece turns free building off after each piece; the second raft below needs it
	var rope: int = items.table.number_of("rope")
	var chest_box = items._chests.get(int(items._items.get(chest_id, {}).get("struct", {}).get("uid", 0)))
	check(chest_box != null, "a chest stands on the deck")

	if chest_box != null:
		chest_box.add(rope, 4)
		said.clear()
		var washed: Array = items._rafts.wash_over(id, it, 0.25)
		check(chest_box.count_of(rope) == 3 and washed.size() == 1 and int(washed[0][1]) == 1, "a wave takes 1 of 4 rope from the deck chest (%d left, %s)" % [chest_box.count_of(rope), str(washed)])
		check(not it["struct"]["raft"].has("dmg") and str(said).contains("washed overboard"), "the raft takes no harm and the owner is told (%s)" % str(said))
		chest_box.remove(rope, 3)

	# A hit to 0: it breaks apart, the captain lets go, half its materials wash up on the shore.
	items.report_position(1, top + Vector3(0.0, 0.9, 0.0))
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("campfire_kit"), 0, 1, Vector3.ZERO)
	var fire_id: int = items._next_id
	items.place_item(1, items.table.number_of("campfire_kit"), top + Vector3(-1.3, 0.0, 0.0), 0, 0)
	var flint: int = items.table.number_of("flint")

	if items._items.has(fire_id) and items._items[fire_id].has("fire"):
		items._chests[int(items._items[fire_id]["fire"]["uid"])].add(flint, 3)

	check(items._items.has(fire_id) and _loose(items, "flint", 105.0) == 0, "a campfire with 3 flints in its store on the deck")
	items.report_position(1, items._rafts.tiller_pos(it) + Vector3(0.0, 0.9, 0.0))
	items.action(1, Net.ACT_RAFT, id, OP_TAKE, 0, Vector3.ZERO)
	said.clear()
	check(items._rafts.hit(id, 400.0, "The raft broke apart."), "a 400 hit point blow breaks it")
	check(not items._items.has(id) and not items._rafts.raft_of.has(1) and captain_sent[-1] == 0 and str(said).contains("broke apart"), "the raft is gone and its captain let go, and told (%s)" % str(said))
	check(_loose(items, "log", 105.0) == 5 and _loose(items, "lumber", 105.0) == 12 and _loose(items, "rope", 105.0) == 6, "half its logs, planks and rope washed up on the dry shore (%d, %d, %d)" % [_loose(items, "log", 105.0), _loose(items, "lumber", 105.0), _loose(items, "rope", 105.0)])
	check(not items._items.has(fire_id) and _loose(items, "flint", 105.0) == 3, "the deck fire is wrecked, but its store washed up whole (%d of 3 flints)" % _loose(items, "flint", 105.0))
	_run(items, 1.0)
	check(not items._rafts.live.has(id), "nothing of it left to move")

	# Worn to nothing: the wear sweep breaks it up the same way, not onto the sea bed.
	items.report_position(1, Vector3(60.0, 0.5, 0.0))
	items.action(1, Net.ACT_PLACE_BLUEPRINT, bp, 0, 0, Vector3(60.0, 0.0, 4.0))
	ids = _rafts(items)
	check(ids.size() == 1, "a second raft placed")

	if ids.is_empty():
		return

	var worn: int = ids[0]
	items._items[worn]["struct"]["raft"]["dmg"] = 400.0
	var logs: int = _loose(items, "log", 105.0)
	check(items._wear_fall(worn, items._items[worn], 1) and not items._items.has(worn) and _loose(items, "log", 105.0) == logs + 5, "worn to 0, it breaks apart and its rubble washes ashore")
