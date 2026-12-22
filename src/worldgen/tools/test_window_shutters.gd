extends SceneTree

# Working window shutters (QA #173, Dave 22 Dec 2026: "we should have working shutters for the windows"). The hammer hangs Window shutters 2x4 or
# 2x2 on a window wall of that size (structures.json attach_to "shutters", the frame's "glazing"), on the face aimed at, turned to face out from it
# (PlacementRules.doorway_fit). Shut, they close the window for room smoke as a Metal window does; open, the smoke gets out. Warmth is unchanged.
#   data: both sizes, shut and open, with blueprints and items;
#   rules: the snap to the face aimed at (either side), "noshutters", "shutmismatch" (the other size, in words), "shuttaken"; glass and shutters
#   share a window; the frame holds its shutters;
#   server: hung on a Window 2x4, the wall is shut to smoke while they are shut and open once E opens them; the frame will not come down first;
#   look: each size's leaves cover its window's opening.
#   godot --headless --path . --script res://src/worldgen/tools/test_window_shutters.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Rules := preload("res://src/shared/placement_rules.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const LookTable := preload("res://src/client/look_table.gd")

const FRAMES := {"2x4": ["thatch_window", "window_section", "fortified_window"], "2x2": ["thatch_window_2x2", "wooden_window_2x2", "fortified_window_2x2"]}
const SHUTTERS := {"2x4": "window_shutters", "2x2": "window_shutters_2x2"}
const HOLES := {"2x4": Vector2(1.125, 2.125), "2x2": Vector2(0.75, 1.417)}   # look_table.gd WINDOW_HOLE and the Metal window 2x2's opening

var failures: int = 0
var said: Array = []


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _initialize() -> void:
	var cfg: Dictionary = Rules.load_config()
	_data_checks(cfg)
	_rule_checks(cfg)
	_server_checks()
	_look_checks()
	print("test_window_shutters: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _read(file: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/" + file))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func _data_checks(cfg: Dictionary) -> void:
	var structures: Dictionary = cfg["structures"]
	var bps: Dictionary = _read("blueprints.json").get("blueprints", {})

	for size in SHUTTERS:
		var kind: String = SHUTTERS[size]

		for k in [kind, kind + "_open"]:
			var def: Dictionary = structures.get(k, {})
			check(str(def.get("attach_to", "")) == Rules.SHUTTERS_ATTACH and str(def.get("glazing", "")) == size and str(def.get("item", "")) == kind and str(def.get("use", "")) == "door" and not bool(def.get("blocks_walk", false)), "%s: hangs on a Window %s, E turns it, never blocks the way" % [k, size])

		check(str(structures[kind].get("toggle", "")) == kind + "_open" and str(structures[kind + "_open"].get("toggle", "")) == kind, "%s: E shuts and opens it" % kind)
		check(bps.has(kind) and str(bps[kind]["structure"]) == kind and str(bps[kind]["name"]) == "Window shutters " + size and int(bps[kind]["hammer"]) == 1, "%s: the hammer builds Window shutters %s" % [kind, size])


func _rule_checks(cfg: Dictionary) -> void:
	var structures: Dictionary = cfg["structures"]
	var at: Vector3 = Vector3(300.0, 10.0, 300.0)

	for size in FRAMES:
		var kind: String = SHUTTERS[size]
		var other: String = "2x2" if size == "2x4" else "2x4"

		for frame in FRAMES[size]:
			var half: float = float(structures[frame].get("footprint_z", 0.25)) * 0.5

			for side in [1.0, -1.0]:   # yaw 90: the wall runs along z; its faces look along +x and -x
				var alone: Array = [{"pos": at, "state": int(structures[frame]["state"]), "yaw": 90.0}]
				var aim: Vector3 = at + Vector3(side * 0.3, float(structures[frame].get("height_m", 4.0)) * 0.4, 0.2)
				var answer: Array = Rules.snap(cfg, kind, aim, 0, alone)
				var want: Vector3 = at + Vector3(side * half, 0.0, 0.0)
				var face_yaw: int = 90 if side > 0.0 else 270
				check(bool(answer[2]) and (answer[0] as Vector3).is_equal_approx(want) and int(answer[1]) == face_yaw and Rules.blocked(cfg, kind, answer[0], alone) == "", "%s on a %s, aimed from %s: on that face (%s, turn %d; want %s, %d)" % [kind, frame, "+x" if side > 0.0 else "-x", str(answer[0]), int(answer[1]), str(want), face_yaw])
				var out: Vector3 = Basis(Vector3.UP, deg_to_rad(float(answer[1]))) * Vector3(0.0, 0.0, 1.0)
				check(out.x * side > 0.9, "%s on a %s: its front (+z) looks out from the face it hangs on (%s)" % [kind, frame, str(out)])

			var one: Array = [{"pos": at, "state": int(structures[frame]["state"]), "yaw": 90.0}]
			var first: Array = Rules.snap(cfg, kind, at + Vector3(0.3, 1.0, 0.2), 0, one)
			var both: Array = one + [{"pos": first[0], "state": int(structures[kind]["state"]), "yaw": float(first[1])}]
			var second: Vector3 = Rules.snap(cfg, kind, at + Vector3(-0.3, 1.0, 0.2), 0, both)[0]
			check(Rules.blocked(cfg, kind, second, both) == "shuttaken", "%s on a %s: one set a window, the other face is taken too" % [kind, frame])
			var high: float = float(structures[frame].get("height_m", 4.0))
			var stack: Array = [{"pos": at, "state": int(structures[frame]["state"]), "yaw": 90.0}, {"pos": at + Vector3(0.0, high, 0.0), "state": int(structures[frame]["state"]), "yaw": 90.0}]
			var upper: Array = Rules.snap(cfg, kind, at + Vector3(0.3, high + 1.0, 0.2), 0, stack)
			var again: Array = Rules.snap(cfg, kind, upper[0], int(upper[1]), stack)
			check(is_equal_approx((upper[0] as Vector3).y, at.y + high) and (again[0] as Vector3).is_equal_approx(upper[0]), "%s on a %s stacked on another: the upper window keeps them when snapped again (%s, %s)" % [kind, frame, str(upper[0]), str(again[0])])

		var rows: Array = [{"pos": at, "state": int(structures[FRAMES[size][0]]["state"]), "yaw": 0.0}]
		var face: Vector3 = Rules.snap(cfg, kind, at + Vector3(0.0, 1.0, 0.3), 0, rows)[0]
		var hung: Array = rows + [{"pos": face, "state": int(structures[kind]["state"]), "yaw": 0.0}]
		check(Rules.blocked(cfg, kind, face, hung) == "shuttaken" and Rules.reason_text("shuttaken", size) == "that window has shutters already", "%s: a window with shutters on it is taken" % kind)
		check(Rules.frame_holds(cfg, structures[FRAMES[size][0]], at, hung) == "shutters" and Rules.frame_holds(cfg, structures[FRAMES[size][0]], at, rows) == "", "%s: the frame holds its shutters" % FRAMES[size][0])
		var glazed: Array = rows + [{"pos": at, "state": int(structures["metal_window_" + size]["state"]), "yaw": 0.0}]
		check(Rules.blocked(cfg, kind, face, glazed) == "", "%s: a window with glass in it still takes shutters" % kind)
		check(Rules.blocked(cfg, "metal_window_" + size, at, hung) == "", "metal_window_%s: a window with shutters on it still takes glass" % size)
		var wrong: Array = [{"pos": at, "state": int(structures[FRAMES[other][0]]["state"]), "yaw": 0.0}]
		check(Rules.blocked(cfg, kind, at + Vector3(0.0, 1.0, 0.3), wrong) == "shutmismatch" and Rules.reason_text("shutmismatch", other) == "this window takes Window shutters " + other, "%s on a %s window: '%s'" % [kind, other, Rules.reason_text("shutmismatch", other)])
		check(Rules.blocked(cfg, kind, at + Vector3(6.0, 0.0, 0.0), rows) == "noshutters" and Rules.reason_text("noshutters") != "", "%s: far from any window it is red, noshutters" % kind)

	var doorway: Array = [{"pos": at, "state": int(structures["thatch_doorway"]["state"]), "yaw": 0.0}]
	check(Rules.blocked(cfg, "window_shutters", at + Vector3(0.0, 1.0, 0.3), doorway) == "noshutters", "a doorway takes no shutters")


func _server(dir: String):
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items.send_notice = func(_p, text): said.append(str(text))
	return items


func _find(items, kind: String, near: Vector3) -> int:
	for id in items._items:
		if items._items[id].has("struct") and str(items._items[id]["struct"]["kind"]) == kind and (items._items[id]["pos"] as Vector3).distance_to(near) < 1.0:
			return id

	return 0


func _open_to_smoke(items, at: Vector3) -> bool:
	var open: bool = false

	for row in items._room_walls(at + Vector3(0.0, 0.5, 1.0)):
		if Vector2(float(row[0]) - at.x, float(row[1]) - at.z).length() < 0.1:
			open = bool(row[6])

	return open


func _server_checks() -> void:
	var items = _server("user://test_window_shutters")
	items.peer_connected_hello(1, "shutterkey0001")
	var at: Vector3 = Vector3(100.0, 10.0, 100.0)
	items.report_position(1, at + Vector3(0.0, 0.0, 2.0))
	items.place_piece(1, "window_section_kit", at, 0)
	var frame_id: int = _find(items, "window_section", at)
	check(frame_id != 0 and _open_to_smoke(items, at), "a bare Refined - Window 2x4 lets smoke out")
	items.place_piece(1, "window_shutters", at + Vector3(0.1, 1.5, 0.4), 0)
	var shut_id: int = _find(items, "window_shutters", at)
	check(shut_id != 0 and (items._items[shut_id]["pos"] as Vector3).is_equal_approx(at + Vector3(0.0, 0.0, 0.125)) and int(items._items[shut_id]["struct"]["yaw"]) == 0, "the shutters hang on the window's face the player aimed at (%s)" % (str(items._items[shut_id]["pos"]) if shut_id != 0 else "none"))
	check(not _open_to_smoke(items, at), "shut shutters close the window to smoke")
	items.report_position(1, at + Vector3(0.0, 0.0, -2.0))
	items.place_piece(1, "window_shutters", at + Vector3(0.1, 1.5, -0.4), 0)
	var sets: int = 0

	for id in items._items:
		if items._items[id].has("struct") and str(items._items[id]["struct"]["kind"]).begins_with("window_shutters"):
			sets += 1

	check(sets == 1, "a second set on the window's other face is refused (%d sets)" % sets)
	items.report_position(1, at + Vector3(0.0, 0.0, 2.0))
	items.action(1, Net.ACT_USE_STRUCT, shut_id, 0, 0, Vector3.ZERO)
	check(str(items._items[shut_id]["struct"]["kind"]) == "window_shutters_open" and _open_to_smoke(items, at), "E opens them, and the smoke gets out (%s)" % str(items._items[shut_id]["struct"]["kind"]))
	said.clear()
	items.report_position(1, at + Vector3(0.0, 0.0, 2.0))
	items.action(1, Net.ACT_PICKUP, frame_id, 0, 0, Vector3.ZERO)
	check(_find(items, "window_section", at) != 0 and said.size() > 0 and str(said[-1]) == "Take the shutters out first.", "the frame will not come down with its shutters on (%s)" % (str(said[-1]) if said.size() > 0 else "nothing said"))
	# Shutters hung free near a window before 22 Dec 2026 (build 13758): shut, they close it too.
	items._items[shut_id]["pos"] = at + Vector3(0.4, 0.0, 0.2)
	items._items[shut_id]["struct"]["kind"] = "window_shutters"
	check(not _open_to_smoke(items, at), "older shutters hung free beside the window's middle still close it")


# Each size's leaves cover its window's opening, a little past it on every side.
func _look_checks() -> void:
	for size in SHUTTERS:
		var drawn: Node3D = LookTable.build(SHUTTERS[size])
		var span: Vector2 = Vector2(INF, -INF)

		for child in drawn.get_children():
			var mesh: MeshInstance3D = child as MeshInstance3D

			if mesh != null and mesh.mesh is BoxMesh:
				var half: float = (mesh.mesh as BoxMesh).size.y * 0.5
				span = Vector2(minf(span.x, mesh.position.y - half), maxf(span.y, mesh.position.y + half))

		drawn.free()
		var hole: Vector2 = HOLES[size]
		check(span.x <= hole.x and span.x > hole.x - 0.1 and span.y >= hole.y and span.y < hole.y + 0.1, "%s: the leaves cover the Window %s opening %.2f to %.2f m (drawn %.2f to %.2f)" % [SHUTTERS[size], size, hole.x, hole.y, span.x, span.y])
