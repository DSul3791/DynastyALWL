extends SceneTree

# Every look in src/client/look_table.gd builds a model, and a piece stays under the near triangle budget (Tyler, 300; log walls and the
# sawmill are drawn with more cylinders, so they get their own larger cap here).
#   godot --headless --path . --script res://src/worldgen/tools/test_look_table.gd

const LookTable := preload("res://src/client/look_table.gd")
const NEAR_TRIANGLES := 300
const BIG := {"rock_pile": 900, "rough_bed": 1300, "log_wall": 1500, "saw_mill": 1500, "water_wheel": 800, "woodworking_table": 600, "foundation": 600, "clay_hearth": 600, "oven": 450, "thatch_floor": 300, "thatch_doorway": 400, "log_seat": 400, "wool_rug": 950, "hide_rug": 520, "straw_bed": 400, "feather_bed": 500, "canopy_bed": 1150, "chandelier": 600, "flower_pot": 720, "mortar_pestle": 400, "snare_trap": 5000, "river_net_set": 400, "quality_fish_trap_rope": 400, "sales_stall": 600}   # the comfort furniture (Kathleen, 2026-10-31); the Mortar and pestle station draws the loose item's bowl and pestle (MP-5, 372 triangles); the Simple snare is Dave's mesh cut to 5,000 (tools/items/prepare_item_model.py); the River net, 4 m long, about 350 (R-FISH-RIVER-NET); the Quality fish trap with its rope and float, about 340 (R-FISH-TRAP-ROPE); the Sales stall, Dave's picture, 43 boxes (516, R-TRADE-SALES-STALL)
# Buildables B1a (Kathleen, 10 Nov 2026): each new piece gets the cap of the piece it matches. The log foundation the stone foundation's (600); the thatch
# window the thatch doorway's (400); the log doorway and window are log courses split either side of a gap, so nearly
# twice a log wall's logs (log_wall itself 1500), 800; the stone and brick doorways and windows are masonry_wall with jamb blocks or a brick arch,
# 450 (the oven's).
const B1A := {"log_foundation": 600, "thatch_window": 400, "log_doorway": 800, "log_window": 800,
	"stone_doorway": 450, "brick_doorway": 450, "stone_window": 450, "brick_window": 450}
# Buildables B1b to B6 (Kathleen, 10 Nov 2026), again the cap of the piece each matches. The log stairs are the stone stairs' ten steps (240) on two log
# stringers, 350. The thatch and log roof corners are their straight roofs (log 300)
# with a third eave or a fascia and a corner post, 400 (the thatch doorway's). A fence section or gate is a 2 m wall piece between two shared
# eight-sided posts, 600 (door_double's); the log palisade is six whole sharpened stakes, a log wall stood upright, 900 (under log_wall's 1500). The
# barrel, the stone well and the deep well pump are round builds like the clay hearth and flower pot, 500 (the well 550); the stone torch pillar
# and the lamp posts are a round pillar or iron standard with a lantern on it, 450 (the oven's; the chandelier is 600). The garden plots'
# tiers are gone (Dave 14 Nov 2026: one Gardening plot).
const FENCES := ["thatch_fence", "thatch_gate", "thatch_gate_open", "wood_fence", "wood_gate", "wood_gate_open", "log_fence", "log_gate", "log_gate_open",
	"stone_fence", "stone_gate", "stone_gate_open", "brick_fence", "brick_gate", "brick_gate_open", "iron_fence", "iron_gate", "iron_gate_open",
	"engineered_fence", "engineered_gate", "engineered_gate_open", "fortified_fence"]   # GOALS-REPAIR A-40: the brick fence and gate builders
const B1B_B6 := {"log_stairs": 520,
	"log_palisade": 900, "log_palisade_gate": 900, "log_palisade_gate_open": 900,
	"wooden_barrel": 500, "stone_well": 550, "primitive_well": 700, "advanced_well": 700, "iron_deep_well_pump": 500, "stone_torch_pillar": 450, "wooden_lamp_post": 450, "iron_lamp_post": 450,
	"stone_lamp_post": 450}
# The tier roofs: the straight roofs are panels since GOALS-REPAIR A-35/A-36 (tier_panel, 132 to 240 triangles with the Fortified iron straps) and the corners hips over the corner
# square since A-37 (roof_hip: two faces, a cap, two eaves), all under the default cap.
# The Fortified set proper (Kathleen, 10 Nov 2026): the doorway is the stone doorway's family with bolted bands, 450.
const FORTIFIED := {"fortified_doorway": 450}
# BUGLIST-002 (13 Nov 2026): the new empty doorway frames. The double is the single's wall twice as wide, so the single's cap; an arched frame adds the wall steps and
# a ring of voussoirs, bent sticks or timbers round the curve (measured with tools/look_runtime.py at 252 to 1056). A door is one parametric builder: a single leaf
# 180 to 744 triangles, a double leaf pair twice that (Fortified double arched 1488); the open look is the same leaf swung.
const DOOR_FRAMES := {"thatch_double_doorway": 400, "thatch_arched_doorway": 700, "thatch_double_arched_doorway": 700,
	"log_double_doorway": 800, "log_barn_doorway": 1500, "log_arched_doorway": 1150, "log_double_arched_doorway": 1150,
	"double_doorway": 450, "wood_arched_doorway": 550, "wood_double_arched_doorway": 550,
	"stone_double_doorway": 450, "stone_arched_doorway": 800, "stone_double_arched_doorway": 800,
	"brick_double_doorway": 500, "brick_arched_doorway": 700, "brick_double_arched_doorway": 700,
	"engineered_arched_doorway": 500, "engineered_double_arched_doorway": 550,
	"fortified_arched_doorway": 800, "fortified_double_arched_doorway": 850}
# The Rustic - Barn doorway (Dave 20 Dec 2026): 13 courses, 24 logs either side of and over its 3.2 m gap: log_wall's cap (1500).
# Wall 2x2 and Wall 2x1 (Dave 13 Dec 2026, newWallPlan.md): the built look is the tier wall's look cut to 2 m or 1 m, so the log ones get log_wall's cap
# (1500; Lane B measured 396). The model files draw fewer (196 and 122 triangles, tools/cut_wall_models.py).
const WALL_FILLERS := {"log_wall_2x2": 1500, "log_wall_2x1": 1500}
# Walls, doorways and windows, Pillar 4 m and Stairs at 4.0 m (newWallPlan.md PR 2, 14 Dec 2026): a wall look with "tall" adds the one box of the band from
# 2.4 to 4.0 m (12 triangles) to its old cap; a stair has 16 steps of 0.25 m (a tread and a riser each, 24 triangles a step) where it had 10, so 420; the log
# stairs' steps are a log and a split face each, with two log stringers, so 520.
const TALL_BAND_TRIANGLES := 12
const STAIRS_4M := {"stairs": 420, "stone_stairs": 420, "brick_stairs": 420, "engineered_stairs": 420, "fortified_stairs": 420}
# Window 2x2 (newWallPlan.md PR 2): the tier window's look squeezed to 2 m, the same triangles, so the cap of the tier window (B1A; Lane B measured 360, 528 and 348).
const WINDOWS_2X2 := {"thatch_window_2x2": 400, "log_window_2x2": 800, "stone_window_2x2": 450, "brick_window_2x2": 450}
const DOOR_SINGLE := 800
const DOOR_DOUBLE := 1600

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _triangles(node: Node) -> int:
	var total: int = 0

	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		total += floori(float((node as MeshInstance3D).mesh.get_faces().size()) / 3.0)

	for child in node.get_children():
		total += _triangles(child)

	return total


func _cap(look: String) -> int:
	if look in FENCES:
		return 600

	if ("_door" in look) and not ("doorway" in look):      # a door (shut or open): one leaf, or two for a double
		return DOOR_DOUBLE if "double" in look or "barn" in look else DOOR_SINGLE   # the barn doors: two leaves

	var base: int = int(BIG.get(look, B1A.get(look, B1B_B6.get(look, FORTIFIED.get(look, DOOR_FRAMES.get(look, WALL_FILLERS.get(look, STAIRS_4M.get(look, WINDOWS_2X2.get(look, NEAR_TRIANGLES)))))))))
	return base + (TALL_BAND_TRIANGLES if (LookTable.LOOKS[look] as Dictionary).has("tall") or (LookTable.LOOKS[look] as Dictionary).has("low_tall") else 0)


func _init() -> void:
	for look in LookTable.LOOKS:
		var model: Node3D = LookTable.build(look)
		var tris: int = _triangles(model)
		check(model != null and model.get_child_count() > 0, "look %s builds a model" % look)
		check(tris <= _cap(look), "look %s stays under its triangle cap (%d)" % [look, tris])
		model.free()

	var unknown: Node3D = LookTable.build("no_such_look_name")
	check(unknown.get_child_count() == 1, "an unknown look draws a placeholder box")
	unknown.free()
	print("look table: %d looks, %d failures" % [LookTable.LOOKS.size(), failures])
	quit(failures)
