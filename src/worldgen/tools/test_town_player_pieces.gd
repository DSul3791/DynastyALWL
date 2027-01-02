extends SceneTree

# A town never digs through or builds over a player's piece (coordinator 1 Jan 2027, first-hour review cure 9: "prove it first").
# With the real ServerItems and flat ground with a 1 m rise round the spot: a player's lean-to stands on a town road line and on a lot.
# - The road crew's stations (crew_road_station, the player's road rule) never dig under the lean-to (a fill that stays below its foot is
#   allowed: ServerItems._edit_blocker skips edits 0.9 m or more below a piece), and lay no path patch at its middle
#   (ServerItems blocks a patch within 1 m of a piece only; patches at its edges are existing behaviour). A control road 30 m off digs there.
# - A town building piece placed on the lean-to (crew_place_site, the player's placing rule) is refused.
#   (ServerItems._crew_over_player: a town foundation is held off any player's piece under its plan box, at any height.)
# - A lot over it is seen as built (crew_built_near, read by ServerTown._wet_or_built when Pax picks a lot).
#   godot --headless --path . --script res://src/worldgen/tools/test_town_player_pieces.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const DIR := "user://test_town_player_pieces"

var failures: int = 0
var digs: Array = []   # [centre, kind]


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)
	else:
		print("ok ", what)


# 1 m higher within 1 m of x = 0 (the lean-to sits on the bump), so a road wants to dig under its footprint.
func _ground(x: float, _z: float) -> float:
	return 11.0 if absf(x) < 1.0 else 10.0


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = _ground
	items.dig_ground = func(at: Vector3, _r: float): digs.append([at, "dig"])
	items.fill_ground = func(at: Vector3, _r: float, _soil: int): digs.append([at, "fill"])
	items.setup(ItemTableScript.load_default(), DIR)

	var lean: int = items.dev_place("lean_to@0,0,0")
	check(lean != 0, "setup: a lean-to stands at 0, 0 (%d)" % lean)

	if lean == 0:
		quit(1)
		return

	items._items[lean]["struct"]["owner"] = "player0001"   # a player's piece
	var def: Dictionary = items._structures.get("lean_to", {})
	var half: float = maxf(float(def.get("footprint_x", 3.0)), float(def.get("footprint_z", 3.0))) * 0.5

	# The lot check first (the road's own patches would count as built): the lean-to is seen, open ground is not.
	check(items.crew_built_near(Vector3(2.0, 0.0, 2.0), 4.0, "town_1"), "a lot over the lean-to is seen as built (Pax moves the lot)")
	check(not items.crew_built_near(Vector3(60.0, 0.0, -60.0), 4.0, "town_1"), "control: a lot on open ground is not seen as built")

	# Control road 30 m off, the same bump: it digs inside the footprint's x range, so the guard below is what stops the dig.
	var ctl: Dictionary = {"a": Vector3(-20.0, 10.0, 30.0), "b": Vector3(20.0, 10.0, 30.0), "n": 41}

	for i in 41:
		for k in 6:
			if items.crew_road_station(ctl, i, 3):
				break

	var ctl_in: Array = digs.filter(func(d): return str(d[1]) == "dig" and absf((d[0] as Vector3).x) <= half and absf((d[0] as Vector3).z - 30.0) <= half)
	check(not ctl_in.is_empty(), "control: a road over the bump with no piece digs within the footprint's x range (%d edits)" % ctl_in.size())
	digs.clear()

	# The road: a town line straight through the lean-to, every station, a player's whole station of edits each.
	var seg: Dictionary = {"a": Vector3(-20.0, 10.0, 0.0), "b": Vector3(20.0, 10.0, 0.0), "n": 41}

	for i in 41:
		for k in 6:
			if items.crew_road_station(seg, i, 3):
				break

	var under: Array = digs.filter(func(d): return str(d[1]) == "dig" and absf((d[0] as Vector3).x) <= half and absf((d[0] as Vector3).z) <= half)
	check(under.is_empty(), "no road dig under the lean-to's footprint (%s)" % str(under))
	var patch_on: bool = false

	for id in items._items:
		var it: Dictionary = items._items[id]

		if it.has("struct") and str(it["struct"].get("kind", "")) == "path_patch" and (it["pos"] as Vector3).distance_to(items._items[lean]["pos"]) < 1.0:
			patch_on = true

	check(not patch_on, "no road patch laid on the lean-to")
	check(items._items.has(lean), "the lean-to still stands after the road crew passed")

	# A lot: a town building piece put on the lean-to is refused, and the lot check sees a player's building.
	var got: Dictionary = items.crew_place_site("log_foundation", Vector3(0.0, 0.0, 0.0), 0, "town_1")
	check(got.has("why") and not got.has("id"), "a town foundation on the lean-to is refused: %s" % str(got))
	var free: Dictionary = items.crew_place_site("log_foundation", Vector3(0.0, 0.0, -30.0), 0, "town_1")
	check(free.has("id"), "control: the same foundation on the same bump, 30 m off, is placed, so the refusal is the lean-to's: %s" % str(free))
	check(items._items.has(lean), "the lean-to still stands after the town tried to build on it")
	# The guard's own bounds (_crew_over_player): a foundation only (it levels the ground), a player's piece only (not a town's).
	check(items._crew_over_player("log_foundation", Vector3.ZERO, 0, "town_1"), "guard: a town foundation over the player's lean-to is held off")
	check(not items._crew_over_player("wall_section", Vector3.ZERO, 0, "town_1"), "guard: a wall is not (keeps_off's heights decide)")
	items._items[lean]["struct"]["owner"] = "town_2"
	check(not items._crew_over_player("log_foundation", Vector3.ZERO, 0, "town_1"), "guard: another town's lean-to is not a player's")
	items._items[lean]["struct"]["owner"] = "player0001"

	print("test_town_player_pieces: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)
