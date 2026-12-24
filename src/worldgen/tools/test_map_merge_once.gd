extends SceneTree

# Client audit (23 Dec 2026): merging a Bark map never adds a mark the map already has (your own marks drawn onto the bark, or the same
# map merged twice), so the 50-mark limit does not fill with copies.
#   godot --headless --path . --script res://src/worldgen/tools/test_map_merge_once.gd

const MapScript := preload("res://src/stream/server_map.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var dir: String = "user://test_map_merge_once"
	DirAccess.make_dir_recursive_absolute(dir.path_join("maps"))
	var m = MapScript.new()
	m.setup(dir)
	var rec: Dictionary = m._record("merge-key-01")

	if not rec.has("blocks"):
		rec["blocks"] = {}

	rec["pins"] = [[1, 100.0, 100.0, "Camp"]]
	rec["pin_next"] = 2
	var page: Dictionary = m._record(MapScript.DRAWN + "abcdef0123456789")

	if not page.has("blocks"):
		page["blocks"] = {}

	page["pins"] = [[1, 100.3, 99.8, "Camp"], [2, 300.0, 300.0, "Ford"]]
	m.merge_into(rec, "abcdef0123456789")
	m.merge_into(rec, "abcdef0123456789")
	var names: Array = (rec["pins"] as Array).map(func(p): return str(p[3]))
	check(names.count("Camp") == 1, "a mark already on the map is not added again (%s)" % str(names))
	check(names.count("Ford") == 1, "a new mark comes once, even merged twice (%s)" % str(names))
	print("map merge once: %d failures" % failures)
	quit(1 if failures > 0 else 0)
