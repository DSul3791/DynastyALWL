extends SceneTree

# Structure looks are not changed by accident (Kathleen, 2026-10-31; the tier-look commit once pointed the lean-to at "log_wall"): every structure that existed before the tier pieces keeps the look it
# had (GOLDEN), the ten tier pieces name their own new looks (TIERS), and the new looks are in the look table (tools/check_look_names.py checks every structure's look name).
#   godot --headless --path . --script res://src/worldgen/tools/test_structure_looks.gd

const LookTable := preload("res://src/client/look_table.gd")

const GOLDEN := {
	"lean_to": "lean_to",
	"chest": "chest",
	"chopping_block": "chopping_block",
	"plank_chest": "chest",
	"remains": "remains",
	"workbench": "workbench",
	"tool_rack": "tool_rack",
	"vice": "vice",
	"log_workbench": "carpenters_bench",
	"saw_mill": "saw_mill",
	"woodworking_table": "woodworking_table",
	"stone_forge": "stone_forge",
	"blacksmithy": "blacksmithy",
	"carcass": "carcass",
	"large_forge": "big_forge",
	"master_forge": "big_forge",
	"wall_section": "wall",
	"floor_section": "ceiling",
	"roof_section": "roof",
	"foundation_section": "foundation",
	"doorway_section": "doorway_section",     # BUGLIST-002: the empty frame (look renamed from door_shut)
	"window_section": "window_wall",
	"timber_prop": "prop",
	"timber_set": "set",
	"ladder": "ladder",
	"path_patch": "trodden_path",
	"tilled_bed": "tilled_soil",
	"tilled_block": "tilled_block",
	"rough_bed": "rough_bed",
	"thatch_wall": "thatch_wall",
	"campfire_pot": "tripod_pot",
	"clay_hearth": "clay_hearth",
	"snare_trap": "snare_trap",
	"oven": "oven",
	"thatch_floor": "thatch_floor",
	"wood_foundation": "wood_foundation",
	"log_foundation": "log_foundation",
	"brick_foundation": "brick_foundation",
	"log_doorway": "log_doorway",
	"stone_doorway": "stone_doorway",
	"brick_doorway": "brick_doorway",
	"thatch_window": "thatch_window",
	"log_window": "log_window",
	"stone_window": "stone_window",
	"brick_window": "brick_window",
	"thatch_fence": "thatch_fence",
	"thatch_gate": "thatch_gate",
	"thatch_gate_open": "thatch_gate_open",
	"wood_fence": "wood_fence",
	"wood_gate": "wood_gate",
	"wood_gate_open": "wood_gate_open",
	"log_fence": "log_fence",
	"log_gate": "log_gate",
	"log_gate_open": "log_gate_open",
	"log_palisade": "log_palisade",
	"log_palisade_gate": "log_palisade_gate",
	"log_palisade_gate_open": "log_palisade_gate_open",
	"stone_fence": "stone_fence",
	"stone_gate": "stone_gate",
	"stone_gate_open": "stone_gate_open",
	"brick_fence": "brick_fence",
	"brick_gate": "brick_gate",
	"brick_gate_open": "brick_gate_open",
	"iron_fence": "iron_fence",
	"iron_gate": "iron_gate",
	"iron_gate_open": "iron_gate_open",
	"thatch_pillar": "thatch_pillar",
	"wooden_pillar": "wooden_pillar",
	"log_pillar": "log_pillar",
	"stone_pillar": "stone_pillar",
	"brick_pillar": "brick_pillar",
	"thatch_roof_corner": "thatch_roof_corner",
	"wooden_roof_corner": "wooden_roof_corner",
	"log_roof_corner": "log_roof_corner",
	"stone_roof_corner": "stone_roof_corner",
	"brick_roof_corner": "brick_roof_corner",
	"thatch_roof_corner_65": "thatch_roof_corner_65",       # GOALS-REPAIR A-37: each corner's 65 degree shape
	"wooden_roof_corner_65": "wooden_roof_corner_65",
	"log_roof_corner_65": "log_roof_corner_65",
	"stone_roof_corner_65": "stone_roof_corner_65",
	"brick_roof_corner_65": "brick_roof_corner_65",
	"engineered_roof_corner_65": "engineered_roof_corner_65",
	"fortified_roof_corner": "fortified_roof_corner",   # the Fortified corner (lead, 14 Nov 2026; cost A-40)
	"fortified_roof_corner_65": "fortified_roof_corner_65",
	"log_bench": "log_bench",
	"log_table": "log_table",
	"stone_bench": "stone_bench",
	"stone_table": "stone_table",
	"iron_bench": "iron_bench",
	"iron_chair": "iron_chair",
	"iron_table": "iron_table",
	"stone_workbench": "stone_workbench",
	"wooden_shelf": "wooden_shelf",
	"wooden_cupboard": "wooden_cupboard",
	"wooden_barrel": "wooden_barrel",
	"log_stairs": "log_stairs",
	"log_steps": "log_steps",
	"stone_stairs": "stone_stairs",
	"brick_stairs": "brick_stairs",
	"wooden_railing": "wooden_railing",
	"iron_railing": "iron_railing",
	"double_doorway": "double_doorway",
	"wooden_hanging_lantern": "wooden_hanging_lantern",
	"iron_hanging_lantern": "iron_hanging_lantern",
	"iron_wall_lantern": "iron_wall_lantern",
	"wooden_torch_post": "wooden_torch_post",
	"stone_torch_pillar": "stone_torch_pillar",
	"iron_torch_stand": "iron_torch_stand",
	"wooden_lamp_post": "wooden_lamp_post",
	"iron_lamp_post": "iron_lamp_post",
	"stone_lamp_post": "stone_lamp_post",
	"stone_brazier": "stone_brazier",
	"iron_brazier": "iron_brazier",
	"small_garden_plot": "small_garden_plot",
	"wooden_garden_plot": "wooden_garden_plot",
	"large_garden_plot": "large_garden_plot",
	"wooden_planter_box": "wooden_planter_box",
	"stone_planter": "stone_planter",
	"wooden_trellis": "wooden_trellis",
	"wooden_compost_bin": "wooden_compost_bin",
	"thatch_scarecrow": "thatch_scarecrow",
	"wooden_cold_frame": "wooden_cold_frame",
	"primitive_well": "primitive_well",
	"stone_well": "stone_well",
	"advanced_well": "advanced_well",
	"wooden_hand_pump": "wooden_hand_pump",
	"iron_hand_pump": "iron_hand_pump",
	"log_trough": "log_trough",
	"wooden_trough": "wooden_trough",
	"wooden_channel": "wooden_channel",
	"wooden_pipe": "wooden_pipe",   # laid from the hand since 19 Nov 2026 (PLUMBING_DESIGN s9); the elbow, tee and iron pieces were retired then and have no look
	"copper_pipe": "copper_pipe",
	"copper_tap": "copper_tap",
	"copper_drip_head": "copper_drip_head",
	"wooden_sluice_open": "wooden_sluice_open",
	"wooden_channel_corner": "wooden_channel_corner",
	"wooden_channel_tee": "wooden_channel_tee",
	"wooden_sluice": "wooden_sluice",
	"stone_trough": "stone_trough",
	"stone_channel": "stone_channel",
	"stone_channel_corner": "stone_channel_corner",
	"stone_channel_tee": "stone_channel_tee",
	"iron_deep_well_pump": "iron_deep_well_pump",
	"stone_cistern": "stone_cistern",
	"raised_cistern": "raised_cistern",
	"kiln": "primitive_kiln",      # the Primitive kiln: Dave's own model (21 Nov 2026); the Improved and Advanced kilns keep "kiln"
	"tanning_rack": "tanning_rack",
	"drying_rack": "drying_rack",
	"smoker": "smoker",
	"oil_press": "oil_press",
	"storage_jar": "storage_jar",
	"hide_sack": "hide_sack",
	"wicker_basket": "wicker_basket",
	"weapon_rack": "weapon_rack",
	"armour_stand": "armour_stand",
	"sign": "sign",
	"tusk_mount": "tusk_mount",
	"clay_bloomery": "clay_bloomery",
	"stonecutters_bench": "stonecutters_bench",
	"fish_trap_set": "fish_trap_set",
	"bird_trap_set": "bird_trap_set",
	"iron_anvil": "iron_anvil",
	"preserving_jar": "preserving_jar",
	"root_cellar": "root_cellar",
	"log_shelf": "log_shelf",
	"wooden_crate": "wooden_crate",
	"iron_chest": "iron_chest",
	"thatch_roof": "thatch_roof",
	"thatch_doorway": "thatch_doorway",
	"thatch_roof_65": "thatch_roof_65",
	"rock_pile": "rock_pile",
}
const TIERS := {
	"log_stairs_2x2": "log_stairs_2x2",
	"stone_stairs_2x2": "stone_stairs_2x2",
	"brick_stairs_2x2": "brick_stairs_2x2",
	"engineered_stairs_2x2": "engineered_stairs_2x2",
	"fortified_stairs_2x2": "fortified_stairs_2x2",
	"stairs_wood_2x2": "stairs_wood_2x2",
	"stairs_wood": "stairs",
	"log_wall": "log_wall",
	"log_floor": "log_floor",
	"log_roof": "log_roof",
	"log_roof_65": "log_roof_65",
	"stone_wall": "stone_wall",
	"stone_floor": "stone_floor",
	"stone_roof": "stone_roof",
	"stone_roof_65": "stone_roof_65",
	"brick_wall": "brick_wall",
	"brick_floor": "brick_floor",
	"brick_roof": "brick_roof",
	"brick_roof_65": "brick_roof_65",
	"roof_section_65": "roof_65",              # GOALS-REPAIR A-36: each tier roof's Roof 65 panel
	"engineered_roof": "engineered_roof",
	"engineered_roof_65": "engineered_roof_65",
	"fortified_roof": "fortified_roof",        # Dave 14 Nov 2026: every tier has a Roof 45 and a Roof 65
	"fortified_roof_65": "fortified_roof_65",
}

var _failures: int = 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL " + what)
		_failures += 1


func _init() -> void:
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))
	var rows: Dictionary = parsed.get("structures", parsed)

	for id in GOLDEN:
		_check(rows.has(id), "structure %s still exists" % id)

		if rows.has(id):
			_check(str(rows[id].get("look", "")) == str(GOLDEN[id]), "%s draws '%s' (it drew '%s' before the tier pieces)" % [id, str(rows[id].get("look", "")), str(GOLDEN[id])])

	for id in TIERS:
		_check(rows.has(id) and str(rows[id].get("look", "")) == str(TIERS[id]), "tier piece %s draws its own look '%s'" % [id, str(TIERS[id])])

	for look in TIERS.values():
		_check(LookTable.has_look(str(look)), "look '%s' is in the look table" % str(look))

	print("structure looks: %d originals, %d tier pieces, %d failures" % [GOLDEN.size(), TIERS.size(), _failures])
	quit(_failures)
