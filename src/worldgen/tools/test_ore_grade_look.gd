extends SceneTree

# Ore rock grade (Dave 31 Dec 2026: "I am beating on a rock that is all green and I expect to get nothing but copper ... I just hit it 35 times
# and got 34 stone and 1 copper"): the rock's grade shows in its look label and in how much of it the ore covers.
#   godot --headless --path . --script res://src/worldgen/tools/test_ore_grade_look.gd

const OreRockLook := preload("res://src/client/ore_rock_look.gd")
const ViewScript := preload("res://src/client/inventory_view.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	# 1. Cover steps: river and source rocks (0.28..0.8) and vein rocks (0.12..0.55); no grade or a pure lump is fully covered, as before.
	check(is_equal_approx(OreRockLook.cover_of(-1.0), 1.0) and is_equal_approx(OreRockLook.cover_of(1.0), 1.0), "no grade or a pure ore lump: full cover")
	check(is_equal_approx(OreRockLook.cover_of(0.12), 0.25) and is_equal_approx(OreRockLook.cover_of(0.28), 0.25), "a poor rock (0.12, 0.28): a quarter cover")
	check(is_equal_approx(OreRockLook.cover_of(0.35), 0.5) and is_equal_approx(OreRockLook.cover_of(0.45), 0.75), "fair and good rocks: half and three quarters")
	check(is_equal_approx(OreRockLook.cover_of(0.5), 1.0) and is_equal_approx(OreRockLook.cover_of(0.75), 1.0) and is_equal_approx(OreRockLook.cover_of(0.29), 0.25), "a rich rock (0.5 and up): the photo look")

	# 2. One material per ore and step (a block draws at most COVER_STEPS materials an ore), sharing one shader.
	var poor: ShaderMaterial = OreRockLook.material("copper", 0.28)
	var rich: ShaderMaterial = OreRockLook.material("copper", 0.7)
	check(poor == OreRockLook.material("copper", 0.12) and poor != rich, "copper materials are cached per cover step")
	check(poor.shader == rich.shader, "every step of an ore shares its shader")
	check(is_equal_approx(float(poor.get_shader_parameter("cover")), 0.25) and is_equal_approx(float(rich.get_shader_parameter("cover")), 1.0), "the cover uniform is set from the grade")
	check(OreRockLook.material("copper") == rich, "a rock without a grade draws as before (full cover)")

	check(OreRockLook.COMMON.contains("uniform float cover"), "the shared shader part has the cover uniform")

	for ore in ["copper", "tin", "iron"]:
		check(str(OreRockLook.FRAGMENT[ore]).contains("(1.0 - cover)"), "%s look uses the cover" % ore)

	# 3. The look label names the ore and its grade in the same steps.
	var view = ViewScript.new()
	view._boulders = {1: {"ore": "", "grade": -1.0}, 2: {"ore": "copper", "grade": 0.28}, 3: {"ore": "copper", "grade": 0.7}, 4: {"ore": "tin", "grade": 0.35},
		5: {"ore": "iron", "grade": -1.0}, 6: {"ore": "limestone", "grade": 0.5}, 7: {"ore": "copper", "grade": 0.12}}
	check(view.boulder_label(1) == "Rock" and view.boulder_label(99) == "Rock", "a plain or unknown rock: Rock")
	check(view.boulder_label(2) == "Copper rock (poor)" and view.boulder_label(7) == "Copper rock (poor)", "a poor copper rock says so")
	check(view.boulder_label(3) == "Copper rock (rich)", "a rich copper rock says so")
	check(view.boulder_label(4) == "Tin rock (fair)", "tin uses the same steps")
	check(view.boulder_label(5) == "Iron rock", "an ore rock without a grade: its ore only")
	check(view.boulder_label(6) == "Limestone", "limestone is its own rock, no grade")
	view.free()

	print("ore grade look: %s" % ("PASS" if failures == 0 else "%d FAIL" % failures))
	quit(1 if failures > 0 else 0)
