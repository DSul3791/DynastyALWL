extends SceneTree

# World looks WORST_TEN items 4, 5 and 10 (1 Jan 2027): logs not peach, sticks not pale, name plates half size and fading.
# Run: godot --headless --script res://src/worldgen/tools/test_town_looks.gd

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if ok:
		print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var inv: Dictionary = (load("res://src/client/inventory_view.gd") as GDScript).get_script_constant_map()
	var lift: Vector3 = inv.get("FELLED_LIFT", Vector3(3.0, 2.0, 1.3))
	check(lift.x / lift.z < 1.4 and lift.x <= 2.0, "felled bark lift is warm, not peach (red/blue %.2f, red %.2f)" % [lift.x / lift.z, lift.x])
	var body_src: String = FileAccess.get_file_as_string("res://src/client/character/dynasty_body.gd")
	var inv_src: String = FileAccess.get_file_as_string("res://src/client/inventory_view.gd")
	var lift_text: String = "Vector3(1.5, 1.35, 1.2)"
	check(inv_src.contains("const FELLED_LIFT := " + lift_text) and body_src.contains("\"lift\", " + lift_text + ")"), "a carried log uses the same lift as a felled one")
	check(inv_src.contains("lit.vertex_color_is_srgb = true"), "the natural pickup models read their vertex colours as sRGB (sticks brown, not pale)")
	var npc: Dictionary = (load("res://src/client/npc_view.gd") as GDScript).get_script_constant_map()
	var label: Label3D = Label3D.new()
	(load("res://src/client/npc_view.gd") as GDScript).plate_look(label)
	check(is_equal_approx(label.pixel_size, 0.004) and is_equal_approx(label.visibility_range_end, float(npc["PLATE_FADE_M"])) and label.visibility_range_fade_mode == GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF, "an NPC plate is half size and fades out by %.0f m" % float(npc["PLATE_FADE_M"]))
	check(float(npc["PLATE_FADE_M"]) <= 25.0, "NPC plates are gone by about 20 m")
	label.free()
	var pv: Dictionary = (load("res://src/client/player_view.gd") as GDScript).get_script_constant_map()
	check(is_equal_approx(float(pv["NAME_PIXEL_M"]), 0.004) and float(pv["NAME_FADE_M"]) > float(npc["PLATE_FADE_M"]), "a player's name is half size and fades farther than an NPC's")
	var view = (load("res://src/client/player_view.gd") as GDScript).new()
	var plate: Label3D = Label3D.new()
	view._looks[7] = {"name": "Dana"}
	view._looks[8] = {"name": "Rook"}
	view._bodies[7] = {"label": plate}
	view.on_clan_page({"members": [["t1", "Dana", false, true, false], ["t2", "Me", true, true, true]]})
	check(is_equal_approx(plate.visibility_range_end, float(pv["CLAN_NAME_FADE_M"])), "a clan mate's name reads to %.0f m" % float(pv["CLAN_NAME_FADE_M"]))
	check(plate.fixed_size and plate.pixel_size < float(pv["NAME_PIXEL_M"]), "a clan mate's plate keeps one screen size (fixed_size)")
	var other: Label3D = Label3D.new()
	view._name_label(other, 8)
	check(is_equal_approx(other.visibility_range_end, float(pv["NAME_FADE_M"])), "a player outside the clan fades at %.1f m" % float(pv["NAME_FADE_M"]))
	view.on_clan_page({"members": []})
	check(is_equal_approx(plate.visibility_range_end, float(pv["NAME_FADE_M"])) and not plate.fixed_size and is_equal_approx(plate.pixel_size, float(pv["NAME_PIXEL_M"])), "after leaving the clan the name fades and scales as anyone's")
	plate.free()
	other.free()
	view.free()
	print("test_town_looks: %d failures" % failures)
	quit(1 if failures > 0 else 0)
