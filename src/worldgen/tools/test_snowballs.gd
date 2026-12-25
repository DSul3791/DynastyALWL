extends SceneTree

# Snowballs (winter life plan, /mnt/project-files/design/SNOWBALL_PLAN.md, 23 Dec 2026): E packs one in winter only; a thrown snowball does no
# damage, bursts on the first other player on its path and wets them a little (never past the cap), leaves no item where it lands, and melts
# 10 real minutes after packing unless the air is below 0 C.
#   godot --headless --path . --script res://src/worldgen/tools/test_snowballs.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")

var failures: int = 0
var items
var season: Array = ["summer"]


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func balls(peer: int) -> int:
	return items.inventory_of(peer).count_of(items.table.number_of("snowball"))


func _init() -> void:
	var dir: String = "user://test_snowballs"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 20.0
	items.game_seconds = func(): return 0.0
	items.season_now = func(): return season[0]
	items.water_kind_at = func(_x, _z): return {"kind": "", "depth": 0.0}
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "snowtest0001")
	items.peer_connected_hello(2, "snowtest0002")
	items.report_position(1, Vector3(0.0, 20.0, 0.0))
	items.report_position(2, Vector3(0.0, 20.0, -8.0))
	items.vitals_of(1)["weight"] = 2000.0
	check(items.table.has_id("snowball"), "the Snowball item exists")

	items.action(1, Net.ACT_GATHER_EDGE, 0, ItemsScript.SNOWBALL_PACK, 0, Vector3.ZERO)
	check(balls(1) == 0, "no snowball outside winter")
	season[0] = "winter"
	items.action(1, Net.ACT_GATHER_EDGE, 0, ItemsScript.SNOWBALL_PACK, 0, Vector3.ZERO)
	items.action(1, Net.ACT_GATHER_EDGE, 0, ItemsScript.SNOWBALL_PACK, 0, Vector3.ZERO)
	check(balls(1) == 1, "in winter E packs one snowball; packing again at once waits (%d)" % balls(1))

	# A throw at player 2, 8 m north: it bursts on them, no damage, a little wetter, no item left.
	var health: float = float(items.vitals_of(2).get("health", 100.0))
	var slot: int = items.inventory_of(1).numbers.find(items.table.number_of("snowball"))
	items.action(1, Net.ACT_THROW, slot, 0, 0, Vector3(0.0, 0.0, -1.0))
	check(balls(1) == 0, "the thrown snowball leaves the pack")

	for n in 120:
		items._fly(1.0 / 60.0)

	check(items._flights.is_empty(), "the snowball is no longer in the air")
	check(is_equal_approx(float(items._soak.get(2, 0.0)), ItemsScript.SNOWBALL_SOAK), "the hit wets player 2 by SNOWBALL_SOAK (%.2f)" % float(items._soak.get(2, 0.0)))
	check(float(items.vitals_of(2).get("health", 100.0)) == health, "the hit does no damage")
	check(items._items.values().filter(func(w): return int(w.get("number", 0)) == items.table.number_of("snowball")).is_empty(), "no snowball item on the ground")

	for n in 20:
		items._snowball_hit(1, 2)

	check(is_equal_approx(float(items._soak[2]), ItemsScript.SNOWBALL_SOAK_CAP), "a pile-on stops at SNOWBALL_SOAK_CAP")
	items._soak[2] = 0.9
	items._snowball_hit(1, 2)
	check(is_equal_approx(float(items._soak[2]), 0.9), "a snowball never dries a soaked player")

	# A throw at nobody lands and leaves no item.
	items._snow_packed.erase(1)
	items.action(1, Net.ACT_GATHER_EDGE, 0, ItemsScript.SNOWBALL_PACK, 0, Vector3.ZERO)
	slot = items.inventory_of(1).numbers.find(items.table.number_of("snowball"))
	items._last_throw.erase(1)   # the throw cooldown is real time
	items.action(1, Net.ACT_THROW, slot, 0, 0, Vector3(1.0, 0.2, 0.0))
	check(balls(1) == 0 and items._flights.size() == 1, "a second snowball is thrown")

	for n in 600:
		items._fly(1.0 / 60.0)

	check(items._flights.is_empty() and items._items.values().filter(func(w): return int(w.get("number", 0)) == items.table.number_of("snowball")).is_empty(), "a snowball that lands leaves no item")

	# Melt: below 0 C it keeps; at 0 C or more it melts after SNOWBALL_MELT_MS.
	items._snow_packed.erase(1)
	items.action(1, Net.ACT_GATHER_EDGE, 0, ItemsScript.SNOWBALL_PACK, 0, Vector3.ZERO)
	items._feels_c[1] = 5.0
	items._snow_melt_next = 0
	items._melt_snowballs()
	check(balls(1) == 1, "a fresh snowball does not melt")
	items._snow_packed[1] = Time.get_ticks_msec() - ItemsScript.SNOWBALL_MELT_MS - 1000
	items._feels_c[1] = -3.0
	items._snow_melt_next = 0
	items._melt_snowballs()
	check(balls(1) == 1, "below 0 C an old snowball keeps")
	items._feels_c[1] = 2.0
	items._snow_melt_next = 0
	items._melt_snowballs()
	check(balls(1) == 0, "at 0 C or more an old snowball melts")

	items._finish_writer()
	print("test_snowballs: ", "FAIL (%d)" % failures if failures > 0 else "ok")
	quit(1 if failures > 0 else 0)
