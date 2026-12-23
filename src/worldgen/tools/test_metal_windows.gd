extends SceneTree

# Metal windows and Glass ceilings (Dave 18 Dec 2026, QA #181, thread "Add glass windows and glass roofs"): Glass panes are fired from Sand in a smelter
# with bellows (the Improved smelter worked, the Advanced smelter's windmill); an Iron window frame and 4 panes make a Metal window; the hammer sets it in
# a window wall's opening (structures.json attach_to "window", the frame's "glazing" size), as a door goes in a doorway, or lays it as a Glass ceiling.
#   data: every tier's Window 2x4 and Window 2x2 has its glazing; the glass pieces, their blueprints, the recipes and the smelting job;
#   rules: the window snaps to the frame's spot and turn; "nowindow", "mismatch" (the other size, in words), "taken" (glass in it already);
#   a doorway is no window and a window wall no doorway;
#   server: placed in a Window 2x4, the frame will not come down ("Take the window out first."), the window shuts the wall to smoke,
#   a second window is refused, the window comes out and then the frame comes down.
#   godot --headless --path . --script res://src/worldgen/tools/test_metal_windows.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Rules := preload("res://src/shared/placement_rules.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const LookTable := preload("res://src/client/look_table.gd")
const ModelFiles := preload("res://src/client/model_files.gd")

const FRAMES := {"2x4": ["thatch_window", "log_window", "window_section", "stone_window", "brick_window", "engineered_window", "fortified_window"],
	"2x2": ["thatch_window_2x2", "log_window_2x2", "wooden_window_2x2", "stone_window_2x2", "brick_window_2x2", "engineered_window_2x2", "fortified_window_2x2"]}
const GLASS := {"2x4": "metal_window_2x4", "2x2": "metal_window_2x2"}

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
	_server_checks(cfg)
	_height_checks()
	print("test_metal_windows: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _read(file: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/" + file))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func _data_checks(cfg: Dictionary) -> void:
	var structures: Dictionary = cfg["structures"]

	for size in FRAMES:
		for kind in FRAMES[size]:
			check(str(structures.get(kind, {}).get("glazing", "")) == size and str(structures[kind].get("piece_kind", "")) == "wall", "%s: a window wall with %s glazing" % [kind, size])

		var glass: Dictionary = structures.get(GLASS[size], {})
		check(str(glass.get("attach_to", "")) == Rules.WINDOW_ATTACH and str(glass.get("glazing", "")) == size and not glass.has("opening") and bool(glass.get("piece", false)), "%s: goes into a %s window, no doorway" % [GLASS[size], size])

	var ceiling: Dictionary = structures.get("glass_ceiling", {})
	check(str(ceiling.get("piece_kind", "")) == "floor" and float(ceiling.get("footprint_x", 0.0)) == 2.0 and float(ceiling.get("footprint_z", 0.0)) == 2.0, "glass_ceiling: a 2 by 2 m ceiling piece")

	for pair in [["glass_roof", 45.0], ["glass_roof_65", 26.565]]:
		var roof: Dictionary = structures.get(pair[0], {})
		check(str(roof.get("piece_kind", "")) == Rules.ROOF_PANEL_KIND and absf(float(roof.get("slope_deg", 0.0)) - float(pair[1])) < 0.001 and bool(roof.get("shelter", false)), "%s: a roof panel at %.1f degrees" % pair)

	var bps: Dictionary = _read("blueprints.json").get("blueprints", {})

	for kind in [GLASS["2x4"], GLASS["2x2"], "glass_ceiling", "glass_roof", "glass_roof_65"]:
		check(bps.has(kind) and str(bps[kind]["structure"]) == kind and JSON.stringify(bps[kind]["cost"]) == JSON.stringify([["metal_window", 1.0]]) and int(bps[kind]["hammer"]) == 1, "%s: the hammer builds it from one Metal window" % kind)

	var recipes: Dictionary = _read("recipes.json").get("recipes", {})
	check(recipes.has("metal_window") and JSON.stringify(recipes["metal_window"]["needs"]) == JSON.stringify([["iron_window_frame", 1.0], ["glass_pane", 4.0]]) and not recipes["metal_window"].has("station"), "Metal window: an Iron window frame and 4 Glass panes, by hand")
	check(recipes.has("iron_window_frame") and str(recipes["iron_window_frame"].get("station", "")) == "brick_forge", "Iron window frame: made at a smithy")
	var smelting: Dictionary = cfg.get("smelting", {})
	var job: Dictionary = smelting.get("jobs", {}).get("glass", {})
	check(bool(job.get("bellows", false)) and str(job.get("out", [""])[0]) == "glass_pane" and str(job.get("in", [[""]])[0][0]) == "sand", "the glass job: Sand to a Glass pane, with air from the bellows")

	for station in ["improved_smelter", "large_forge"]:
		check((structures[station]["smelt"]["jobs"] as Array).has("glass") and (structures[station]["takes"] as Array).has("sand"), "%s fires glass from Sand" % station)

	check(not (structures["smelter"]["smelt"]["jobs"] as Array).has("glass"), "the Primitive smelter (no bellows) does not")


func _rule_checks(cfg: Dictionary) -> void:
	var structures: Dictionary = cfg["structures"]
	var at: Vector3 = Vector3(300.0, 10.0, 300.0)

	for size in FRAMES:
		var kit: String = str(structures[GLASS[size]]["kit"])
		var other: String = "2x2" if size == "2x4" else "2x4"

		for frame in FRAMES[size]:
			var alone: Array = [{"pos": at, "state": int(structures[frame]["state"]), "yaw": 90.0}]
			var aim: Vector3 = at + Vector3(0.2, float(structures[frame].get("height_m", 4.0)) * 0.55, 0.1)
			var answer: Array = Rules.snap(cfg, kit, aim, 0, alone)
			check(bool(answer[2]) and (answer[0] as Vector3).is_equal_approx(at) and int(answer[1]) == 90 and Rules.blocked(cfg, kit, answer[0], alone) == "", "%s: aimed at the opening of a %s it snaps to its spot and turn" % [GLASS[size], frame])

		var rows: Array = [{"pos": at, "state": int(structures[FRAMES[size][0]]["state"]), "yaw": 0.0}]
		var glazed: Array = rows + [{"pos": at, "state": int(structures[GLASS[size]]["state"]), "yaw": 0.0}]
		check(Rules.blocked(cfg, kit, at, glazed) == "taken" and Rules.reason_text("taken", size) == "that window has glass in it already", "%s: a window with glass in it is taken" % GLASS[size])
		check(Rules.frame_holds(cfg, structures[FRAMES[size][0]], at, glazed) == "window" and Rules.frame_holds(cfg, structures[FRAMES[size][0]], at, rows) == "", "%s: the frame holds its window" % FRAMES[size][0])
		var wrong: Array = [{"pos": at, "state": int(structures[FRAMES[other][0]]["state"]), "yaw": 0.0}]
		check(Rules.blocked(cfg, kit, at, wrong) == "mismatch" and Rules.reason_text("mismatch", other) == "this window takes a Metal window " + other, "%s in a %s window: mismatch, '%s'" % [GLASS[size], other, Rules.reason_text("mismatch", other)])
		check(Rules.blocked(cfg, kit, at + Vector3(6.0, 0.0, 0.0), rows) == "nowindow" and Rules.reason_text("nowindow") != "", "%s: far from any window it is red, nowindow" % GLASS[size])

	var doorway: Array = [{"pos": at, "state": int(structures["thatch_doorway"]["state"]), "yaw": 0.0}]
	check(Rules.blocked(cfg, "metal_window_2x4", at + Vector3(0.0, 1.0, 0.1), doorway) == "nowindow", "a doorway is no window")
	var window: Array = [{"pos": at, "state": int(structures["thatch_window"]["state"]), "yaw": 0.0}]
	check(Rules.blocked(cfg, str(structures["crude_door"]["kit"]), at + Vector3(0.0, 1.0, 0.1), window) == "nodoorway", "a window wall is no doorway")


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


func _stand(items, at: Vector3) -> void:
	items.report_position(1, at + Vector3(0.0, 0.0, 2.0))


func _server_checks(_cfg: Dictionary) -> void:
	var items = _server("user://test_metal_windows")
	items.peer_connected_hello(1, "glasskey000001")
	var at: Vector3 = Vector3(100.0, 10.0, 100.0)
	_stand(items, at)
	items.place_piece(1, "window_section_kit", at, 90)
	var frame_id: int = _find(items, "window_section", at)
	check(frame_id != 0, "a Refined - Window 2x4 stands")
	items.place_piece(1, "metal_window_2x4", at + Vector3(0.15, 2.2, 0.1), 0)
	var glass_id: int = _find(items, "metal_window_2x4", at)
	check(glass_id != 0 and (items._items[glass_id]["pos"] as Vector3).is_equal_approx(at) and int(items._items[glass_id]["struct"]["yaw"]) == 90, "the Metal window sits in its opening, at the frame's spot and turn")
	said.clear()
	items.place_piece(1, "metal_window_2x4", at + Vector3(0.15, 2.2, 0.1), 0)
	var count: int = 0

	for id in items._items:
		if items._items[id].has("struct") and str(items._items[id]["struct"]["kind"]) == "metal_window_2x4":
			count += 1

	check(count == 1 and said.size() > 0 and str(said[-1]).contains("glass in it already"), "a second window is refused (%s)" % (str(said[-1]) if said.size() > 0 else "nothing said"))
	var open: bool = true

	for row in items._room_walls(at + Vector3(0.0, 0.5, 1.0)):
		if Vector2(float(row[0]) - at.x, float(row[1]) - at.z).length() < 0.1:
			open = bool(row[6])

	check(not open, "a window wall with glass in it is shut to smoke")
	said.clear()
	_stand(items, at)
	items.action(1, Net.ACT_PICKUP, frame_id, 0, 0, Vector3.ZERO)
	check(_find(items, "window_section", at) != 0 and said.size() > 0 and str(said[-1]) == "Take the window out first.", "the frame will not come down with its window in (%s)" % (str(said[-1]) if said.size() > 0 else "nothing said"))
	_stand(items, at)
	items.action(1, Net.ACT_PICKUP, glass_id, 0, 0, Vector3.ZERO)
	check(_find(items, "metal_window_2x4", at) == 0 and _find(items, "window_section", at) != 0, "the window comes out; the frame stays")
	_stand(items, at)
	items.action(1, Net.ACT_PICKUP, frame_id, 0, 0, Vector3.ZERO)
	check(_find(items, "window_section", at) == 0, "then the frame comes down")


# The glass fills its frame's hole at eye level (Dave 18 Dec 2026: "the window is too high. it should be at human viewable level"). Every Window 2x4
# is its 2.4 m look (hole 0.9 to 1.7 m) stretched to 3.0 m under a band, with or without its model file (look_table.gd WINDOW_LOOK_M): the hole
# 1.125 to 2.125 m. The Window 2x2 is the 2.4 m look squeezed to 2.0 m.
func _glass_span(look: String) -> Vector2:
	var drawn: Node3D = LookTable.build(look)   # not "root": SceneTree has one
	var span: Vector2 = Vector2(INF, -INF)

	for child in drawn.get_children():
		var mesh: MeshInstance3D = child as MeshInstance3D
		var mat: StandardMaterial3D = mesh.material_override as StandardMaterial3D if mesh != null else null

		if mat != null and mat.albedo_color.a < 1.0:   # the glass
			var half: float = (mesh.mesh as BoxMesh).size.y * 0.5
			span = Vector2(minf(span.x, mesh.position.y - half), maxf(span.y, mesh.position.y + half))

	drawn.free()
	return span


func _height_checks() -> void:
	var hole: Vector2 = Vector2(0.9, 1.7)   # piece_look.gd window_wall: _wall_with_gap(0.9, 1.7, ...), in the 2.4 m look
	var want: Vector2 = hole * (LookTable.WINDOW_LOOK_M / 2.4)
	check(want.x > 1.0 and want.y > 1.9 and want.y < 2.4, "the Window 2x4 hole is at eye level, %.2f to %.2f m" % [want.x, want.y])
	var got: Vector2 = _glass_span("metal_window_2x4")
	check(absf(got.x - want.x) < 0.05 and absf(got.y - want.y) < 0.05, "Metal window 2x4: the glass fills the Window 2x4 hole, %.2f to %.2f m (drawn %.2f to %.2f)" % [want.x, want.y, got.x, got.y])
	var model_rows: Dictionary = ModelFiles.data().get("placed", {})

	for frame in FRAMES["2x4"]:
		var row: Dictionary = model_rows.get(frame, {})
		var file_h: float = 4.0 / 1.6529 if frame == "log_window" else (2.5 if frame == "thatch_window" else 2.4)   # each window file's own height
		check(row.is_empty() or (absf(float(row["scale_xyz"][1]) * file_h - LookTable.WINDOW_LOOK_M) < 0.01 and is_equal_approx(float(row["above"]["at"][1]), LookTable.WINDOW_LOOK_M) and str(row["above"]["file"]).ends_with("_wall_2x1.glb")), "%s: its model file %.1f m tall under the tier's Wall 2x1 file" % [frame, LookTable.WINDOW_LOOK_M])

	var want_2x2: Vector2 = hole * (2.0 / 2.4)
	var got_2x2: Vector2 = _glass_span("metal_window_2x2")
	check(absf(got_2x2.x - want_2x2.x) < 0.05 and absf(got_2x2.y - want_2x2.y) < 0.05, "Metal window 2x2: the glass fills the Window 2x2 hole, %.2f to %.2f m (drawn %.2f to %.2f)" % [want_2x2.x, want_2x2.y, got_2x2.x, got_2x2.y])
