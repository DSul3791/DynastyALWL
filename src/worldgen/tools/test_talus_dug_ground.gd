extends SceneTree

# The broken rock round a big rock (its talus skirt or foot band boulder field, RockSkirt) comes down when the ground under it is dug or levelled
# away (Dave 6 Dec 2026: "boulders are not falling when I level the ground out from under them"; server_items _settle_skirt). Only the chunks
# whose middle lost its ground come down, onto the ground left; the rock itself, with ground still under its middle, stays; the drop rides on
# the row (sent to the players) and in the save, and a chunk's spot (where a blow finds it) follows it down.
#   godot --headless --path . --script res://src/worldgen/tools/test_talus_dug_ground.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const RockSkirt := preload("res://src/shared/rock_skirt.gd")

const CUT := Vector2(34.5, 30.0)   # the levelled ground: 1.5 m lower within CUT_R of here
const CUT_R := 2.5
var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var dir: String = "user://test_talus_dug_ground"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 11.5
	items.respawn_point = Vector3(500.0, 20.0, 500.0)
	items.setup(ItemTableScript.load_default(), dir)
	items.floor_below = func(p: Vector3) -> float: return 10.0 if Vector2(p.x, p.z).distance_to(CUT) <= CUT_R else minf(p.y, 11.5)

	# A foot band rock of radius 1 on flat ground at 11.5 (skirt plane at the ground), its field round it.
	var key: int = items.FIELD_KEY | items.BOULDER_KEY | 7
	var row: Dictionary = {"radius": 1.0, "yaw": 0.0, "total": 50, "field": 1, "skirt": [0.0, 0.0, 0.0, 1], "sv": 0}
	items._items[900001] = {"number": 0, "count": 50, "pos": Vector3(30.0, 11.5, 30.0), "left": 1.0e9, "scatter": key, "boulder": row}
	var v: int = RockSkirt.variant_of(row)
	var inside: Array = []
	var outside: Array = []

	for n in RockSkirt.chunk_count(v):
		var spot: Vector3 = RockSkirt.chunk_spot(Vector3(30.0, 11.5, 30.0), row, n)
		(inside if Vector2(spot.x, spot.z).distance_to(CUT) <= CUT_R else outside).append(n)

	check(not inside.is_empty() and not outside.is_empty(), "the cut takes the ground from under some of the field's chunks (%d of %d)" % [inside.size(), RockSkirt.chunk_count(v)])
	var sig_before: int = items._plain_sig(items._items[900001])
	items.settle_loose_near(Vector3(CUT.x, 10.0, CUT.y), CUT_R)
	var it: Dictionary = items._items[900001]
	check(inside.all(func(n): return absf(RockSkirt.drop_of(it["boulder"], n) - 1.5) < 0.06), "every chunk over the cut comes down onto it (%s)" % str(inside.map(func(n): return RockSkirt.drop_of(it["boulder"], n))))
	check(outside.all(func(n): return RockSkirt.drop_of(it["boulder"], n) == 0.0), "the chunks with ground still under them stay")
	check(inside.all(func(n): return absf(RockSkirt.chunk_spot(it["pos"], it["boulder"], n).y - 10.0) < 0.06), "a fallen chunk's spot is on the ground it came down to")
	check((it["pos"] as Vector3).is_equal_approx(Vector3(30.0, 11.5, 30.0)), "the rock itself, its ground still under it, stays")
	check(items._plain_sig(it) != sig_before, "every player near is sent the change")
	check((items._skirt_drops.get(key, {}) as Dictionary).size() == inside.size(), "the drops are kept for the save")

	# Laid out again (a restart, or the cell laid again): the drops come back from the save.
	var saved: Dictionary = JSON.parse_string(JSON.stringify({"skirt_drops": items._skirt_drops}))
	items._skirt_drops.clear()
	items._load_boulders_left(saved)
	check(inside.all(func(n): return absf(float((items._skirt_drops[key] as Dictionary).get(n, 0.0)) - 1.5) < 0.06), "read back from the save with their chunk numbers")

	# A second edit there changes nothing more.
	var sig_after: int = items._plain_sig(it)
	items.settle_loose_near(Vector3(CUT.x, 10.0, CUT.y), CUT_R)
	check(items._plain_sig(it) == sig_after, "a second edit over the same ground moves nothing")

	print("talus_dug_ground: %s" % ("PASS" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures > 0 else 0)
