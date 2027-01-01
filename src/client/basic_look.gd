extends RefCounted

# Stage-one models (Kathleen, art/MODEL_PLAN.md): any loose item drawn from a small shape and a colour, so every item has a look before
# any item gets a good one. `data/items/looks.json` maps an item id to {shape, color, size}; `mesh()` returns one vertex-coloured ArrayMesh
# (a few hundred triangles, 1200 at most for a bowl of stew, one shared material) centred on its middle with the underside near y = -0.06 * size. Upgrading an item later means
# deleting its looks.json entry or giving it a real model; nothing here changes. A row with "model" is drawn from that .glb instead (_model_mesh: Dave's own mesh
# with its own textured material and up to his 5000 triangle cap), the procedural shape standing in until the file is imported.

const LOOKS_PATH := "res://data/items/looks.json"
const ModelFiles := preload("res://src/client/model_files.gd")
const BOW_HALF_M := 0.85       # a self bow: nock to nock about the archer's height, 1.7 m (the "bow" shape; held_item.gd places the hands and the string by these)
const BOW_BRACE_M := 0.16      # string to the back of the grip, braced
const BOW_STRING_R := 0.0009   # a real bowstring is about 2 mm thick (Dave 10 Nov 2026: the string was "way too thick")
const BOARD_M := Vector3(2.44, 0.025, 0.2)   # one sawn board, 8 ft long (Dave 21 Nov 2026: "they should look like 8ft long boards"); drawn at its real size on the ground

static var _table: Dictionary = {}
static var _loaded: bool = false
static var _material: StandardMaterial3D
static var _metal_mats: Dictionary = {}
const GLASS := -1.0   # _metal(parts, rough, GLASS): the glassy stone material (_glass_material) instead of metal (river tin)
static var _glass: ShaderMaterial


# The looks table, read once: item id -> {shape, color, size}. A missing or broken file means no entries (everything keeps its old look).
# Look overrides (Kathleen): item id -> {shape, color, size, bits}, used before looks.json, so the new items Sal lists in ITEM_ART_REQUESTS.md get a real look
# even while their looks.json row is still the grey placeholder chunk. Remove a row here once looks.json carries the same shape.
const ART_OVERRIDES := {
	"flint": {"shape": "flint", "color": "#4a4238", "size": 1.0},
	"spear": {"shape": "shaft", "color": "#7d7a74", "size": 1.0, "bits": ["stone"]},     # the early "Stone spear" ("a stone point on a long shaft"): looks.json drew it with the iron head
	"bandage": {"shape": "bandage", "color": "#d6c7a4", "size": 1.2},     # a rolled cloth strip, not the twisted twine coil; unbleached linen (picture check 4 Nov)
	"tree_roots": {"shape": "roots", "color": "#6a4a2e", "size": 1.0},     # dug roots, not the firewood rod bundle (Kathleen 3 Nov)
	"pyrite": {"shape": "pyrite", "color": "#d4ae33", "size": 1.0},
	"obsidian": {"shape": "obsidian", "color": "#101014", "size": 1.0},
	"processed_hide": {"shape": "leather", "color": "#d9c9a8", "size": 1.0},
	"leather": {"shape": "leather", "color": "#8a5a2e", "size": 1.0},
	"fine_leather": {"shape": "leather", "color": "#b07a3c", "size": 1.0, "bits": ["fine"]},
	"heavy_leather": {"shape": "leather", "color": "#4a2f19", "size": 1.0, "bits": ["thick"]},
	"rivets": {"shape": "rivets", "color": "#6b6e74", "size": 1.0},
	"copper_ingot": {"shape": "ingot", "color": "#b5683a", "size": 1.0},
	"tin_ingot": {"shape": "ingot", "color": "#a9adb3", "size": 1.0},
	"bronze_ingot": {"shape": "ingot", "color": "#a8803a", "size": 1.0},
	"flour": {"shape": "sack", "color": "#efe6d2", "size": 0.9},
	"salt": {"shape": "grit", "color": "#f4f4f0", "size": 0.8},
	"wooden_club": {"shape": "club", "color": "#5a3a1c", "size": 1.2},
	"stone_mace": {"shape": "mace", "color": "#46433e", "size": 1.0},
	"wicker_shield": {"shape": "shield", "color": "#b8924a", "size": 1.0},
	"leather_cap": {"shape": "helm", "color": "#6a4020", "size": 1.0},
	"bronze_helm": {"shape": "helm", "color": "#b5803a", "size": 1.0, "bits": ["metal"]},
	"iron_helm": {"shape": "helm", "color": "#6c6f75", "size": 1.0, "bits": ["metal"]},
	"steel_helm": {"shape": "helm", "color": "#9aa3ad", "size": 1.0, "bits": ["metal"]},
	"leather_jerkin": {"shape": "jerkin", "color": "#5a3418", "size": 1.0, "bits": ["leather"]},
	"gambeson": {"shape": "jerkin", "color": "#d8cbb0", "size": 1.0, "bits": ["padded"]},
	"mail_shirt": {"shape": "jerkin", "color": "#8c9099", "size": 1.0, "bits": ["mail"]},
	"plate_cuirass": {"shape": "jerkin", "color": "#9aa3ad", "size": 1.0, "bits": ["plate"]},
	"bronze_sword": {"shape": "sword", "color": "#b5803a", "size": 1.0, "bits": ["bronze"]},
	"apple_early": {"shape": "fruit", "color": "#e0a030", "size": 0.9},
	"apple_summer": {"shape": "fruit", "color": "#c0402a", "size": 0.95},
	"apple_autumn": {"shape": "fruit", "color": "#b02a22", "size": 1.0},
	"apple_keeping": {"shape": "fruit", "color": "#9a6030", "size": 0.95},
	"apple_cooking": {"shape": "fruit", "color": "#9ab832", "size": 1.15},
	"pear_summer": {"shape": "fruit", "color": "#b8c04a", "size": 1.0},
	"pear_autumn": {"shape": "fruit", "color": "#c8b04a", "size": 1.05},
	"pear_winter": {"shape": "fruit", "color": "#a08040", "size": 1.0},
	"plums": {"shape": "fruit", "color": "#5a2a5a", "size": 0.7},
	"night_plums": {"shape": "fruit", "color": "#33193f", "size": 0.6},
	"sour_night_plums": {"shape": "fruit", "color": "#4a3550", "size": 0.6},
	"damsons": {"shape": "fruit", "color": "#3a2a4a", "size": 0.55},
	"sour_cherries": {"shape": "fruit", "color": "#a0182a", "size": 0.5},
	"quince": {"shape": "fruit", "color": "#d0b830", "size": 1.2},
	"medlar": {"shape": "fruit", "color": "#7a5a30", "size": 0.8},
	"figs": {"shape": "fruit", "color": "#5a3a4a", "size": 0.7},
	"olives": {"shape": "fruit", "color": "#6a7a3a", "size": 0.4},
	"pomegranates": {"shape": "fruit", "color": "#b02a2a", "size": 1.0},
	"unripe_apples": {"shape": "fruit", "color": "#a77a77", "size": 1.0},     # the ripe apple_autumn look, muted like tree_builder _unripe_finish
	"unripe_pears": {"shape": "fruit", "color": "#d1c9a7", "size": 1.05},     # the ripe pear_autumn look, muted like tree_builder _unripe_finish
	"unripe_cherries": {"shape": "fruit", "color": "#9c6e74", "size": 0.5},     # the ripe sour_cherries look, muted like tree_builder _unripe_finish
	"unripe_plums": {"shape": "fruit", "color": "#857585", "size": 0.7},     # the ripe plums look, muted like tree_builder _unripe_finish
	"unripe_quinces": {"shape": "fruit", "color": "#d6cea0", "size": 1.2},     # the ripe quince look, muted like tree_builder _unripe_finish
	"unripe_medlars": {"shape": "fruit", "color": "#9c9284", "size": 0.8},     # the ripe medlar look, muted like tree_builder _unripe_finish
	"unripe_figs": {"shape": "fruit", "color": "#887e83", "size": 0.7},     # the ripe figs look, muted like tree_builder _unripe_finish
	"unripe_olives": {"shape": "fruit", "color": "#9ea38e", "size": 0.4},     # the ripe olives look, muted like tree_builder _unripe_finish
	"unripe_pomegranates": {"shape": "fruit", "color": "#a77a7a", "size": 1.0},     # the ripe pomegranates look, muted like tree_builder _unripe_finish
	"mangoes": {"shape": "fruit", "color": "#e8a030", "size": 1.2},
	"oranges": {"shape": "fruit", "color": "#e88a20", "size": 1.0},
	"lemons": {"shape": "fruit", "color": "#e8d838", "size": 0.9},
	"apple_pie": {"shape": "dish", "color": "#c89040", "size": 1.0, "bits": ["pie", "#d8c080"]},
	"apple_sauce": {"shape": "dish", "color": "#d8c890", "size": 1.0, "bits": ["mash"]},
	"dried_apples": {"shape": "dish", "color": "#c8a868", "size": 1.0, "bits": ["balls"]},
	"dried_figs": {"shape": "dish", "color": "#5a3a2a", "size": 1.0, "bits": ["balls"]},
	"plum_jam": {"shape": "dish", "color": "#6a2a50", "size": 1.0, "bits": ["pot"]},
	"blueberry_jam": {"shape": "dish", "color": "#3a2050", "size": 1.0, "bits": ["pot"]},
	"blueberry_compote": {"shape": "dish", "color": "#4a3070", "size": 1.0, "bits": ["soup", "#5a3a80", "#6a4a90"]},
	"stewed_pears": {"shape": "dish", "color": "#c8a860", "size": 1.0, "bits": ["soup", "#d8c070", "#e0d090"]},
	"preserved_damsons": {"shape": "dish", "color": "#4a2a50", "size": 1.0, "bits": ["pot"]},
	"quince_paste": {"shape": "dish", "color": "#b05a28", "size": 1.0, "bits": ["pot"]},
	"crab_apples": {"shape": "fruit", "color": "#7c9a34", "size": 0.55},
	"stewed_berries": {"shape": "dish", "color": "#7a2040", "size": 1.0, "bits": ["pot"]},   # retired (#3046): a crock like Berry jam, no longer a soup bowl
	"log_seat_kit": {"shape": "parcel", "color": "#6a4a2a", "size": 1.0, "bits": ["seat"]},
	"stool_kit": {"shape": "parcel", "color": "#7a5a30", "size": 0.8, "bits": ["stool"]},
	"bench_kit": {"shape": "parcel", "color": "#8a6a3a", "size": 1.0, "bits": ["plankbench"]},
	"chair_kit": {"shape": "parcel", "color": "#7a5a30", "size": 1.0, "bits": ["bench"]},
	"table_kit": {"shape": "parcel", "color": "#9a7a44", "size": 1.0, "bits": ["trestle"]},
	"hide_rug_kit": {"shape": "parcel", "color": "#5a3a22", "size": 1.0, "bits": ["roll"]},
	"wool_rug_kit": {"shape": "parcel", "color": "#a08a64", "size": 1.0, "bits": ["roll"]},
	"straw_bed_kit": {"shape": "parcel", "color": "#c8a84a", "size": 1.0, "bits": ["bed"]},
	"feather_bed_kit": {"shape": "parcel", "color": "#e6e0d0", "size": 1.0, "bits": ["featherbed"]},
	"canopy_bed_kit": {"shape": "parcel", "color": "#9a3a30", "size": 1.0, "bits": ["canopybed"]},
	"wall_torch_kit": {"shape": "parcel", "color": "#6a4a2a", "size": 1.0, "bits": ["prop"]},
	"chandelier_kit": {"shape": "parcel", "color": "#7a5a30", "size": 1.0, "bits": ["pot"]},
	"fireplace_kit": {"shape": "parcel", "color": "#a8482c", "size": 1.0, "bits": ["planks"]},
	"flower_pot_kit": {"shape": "parcel", "color": "#b8703a", "size": 1.0, "bits": ["pot"]},
	"antler_mount_kit": {"shape": "parcel", "color": "#c8b890", "size": 1.0, "bits": ["prop"]},
	"nettles": {"shape": "leaves", "color": "#4a8a3a", "size": 1.0},
	"nettle_tea": {"shape": "bottle", "color": "#5f8a2a", "size": 0.8},   # QA #220: a flask like the other teas (was a bowl of soup, "looks like a white pie")
	"wild_apples": {"shape": "fruit", "color": "#8aa83a", "size": 0.62, "bits": ["blush"]},
	"clay_jug": {"shape": "jug", "color": "#b8703a", "size": 1.0},
	"candle": {"shape": "candle", "color": "#d6c493", "size": 1.0},
	"bronze_pickaxe": {"shape": "pick", "color": "#b5803a", "size": 1.0, "bits": ["bronze"]},
	"bronze_axe": {"shape": "axe", "color": "#b5803a", "size": 1.6, "bits": ["bronze"]},
	"copper_pickaxe": {"shape": "pick", "color": "#b87333", "size": 1.0, "bits": ["copper"]},   # the pick look in copper (TIER_METAL)
	"copper_axe": {"shape": "axe", "color": "#b87333", "size": 1.6, "bits": ["copper"]},   # the axe look in copper (TIER_METAL)
	"bronze_hammer": {"shape": "hammer", "color": "#b5803a", "size": 1.0, "bits": ["bronze", "forged"]},
	"iron_hammer": {"shape": "hammer", "color": "#6c6f75", "size": 1.0, "bits": ["iron", "forged"]},
	"wooden_lantern": {"shape": "lantern", "color": "#d2d4cc", "size": 1.0},   # the Tin - Candle lantern (id kept for saves): bright tin sheet
	"iron_lantern": {"shape": "lantern", "color": "#2c2d30", "size": 1.0, "bits": ["metal"]},
	"wooden_lantern_dark": {"shape": "lantern", "color": "#d2d4cc", "size": 1.0, "bits": ["dark"]},   # the same lantern gone out (buildables plan B4): water or burned-out fuel
	"iron_lantern_dark": {"shape": "lantern", "color": "#2c2d30", "size": 1.0, "bits": ["metal", "dark"]},
	"horn_pane": {"shape": "pane", "color": "#d6ad6a", "size": 1.0},
	"lamp_oil": {"shape": "bottle", "color": "#9a7a32", "size": 1.0},
	"steel_hammer": {"shape": "hammer", "color": "#9aa3ad", "size": 1.0, "bits": ["steel", "forged"]},
	"bronze_knife": {"shape": "knife", "color": "#b5803a", "size": 1.35, "bits": ["bronze"]},
	"iron_sword": {"shape": "sword", "color": "#7d8087", "size": 1.0, "bits": ["iron"]},
	"steel_sword": {"shape": "sword", "color": "#b6bdc6", "size": 1.0, "bits": ["steel"]},
	"bronze_mace": {"shape": "flanged_mace", "color": "#b5803a", "size": 1.0, "bits": ["bronze"]},
	"iron_mace": {"shape": "flanged_mace", "color": "#6c6f75", "size": 1.0, "bits": ["iron"]},
	"steel_mace": {"shape": "flanged_mace", "color": "#9aa3ad", "size": 1.0, "bits": ["steel"]},
	"bronze_shield": {"shape": "metal_shield", "color": "#b5803a", "size": 1.0, "bits": ["bronze"]},
	"iron_shield": {"shape": "metal_shield", "color": "#6c6f75", "size": 1.0, "bits": ["iron"]},
	"steel_shield": {"shape": "metal_shield", "color": "#9aa3ad", "size": 1.0, "bits": ["steel"]},
	"plank_shield": {"shape": "plank_shield", "color": "#a07a45", "size": 1.0},
	"campfire_kit": {"shape": "parcel", "color": "#6a4a2a", "size": 1.0, "bits": ["fire"]},
	"log_wall_kit": {"shape": "parcel", "color": "#5a3c22", "size": 1.0, "bits": ["planks"]},
	"log_floor_kit": {"shape": "parcel", "color": "#6a4a2a", "size": 1.0, "bits": ["planks"]},
	"log_roof_kit": {"shape": "parcel", "color": "#4a3018", "size": 1.0, "bits": ["planks"]},
	"stone_wall_kit": {"shape": "parcel", "color": "#8a8880", "size": 1.0, "bits": ["planks"]},
	"stone_floor_kit": {"shape": "parcel", "color": "#a09c92", "size": 1.0, "bits": ["planks"]},
	"stone_roof_kit": {"shape": "parcel", "color": "#4a4f58", "size": 1.0, "bits": ["planks"]},
	"brick_wall_kit": {"shape": "parcel", "color": "#a8482c", "size": 1.0, "bits": ["planks"]},
	"brick_floor_kit": {"shape": "parcel", "color": "#8a3a24", "size": 1.0, "bits": ["planks"]},
	"brick_roof_kit": {"shape": "parcel", "color": "#b85a2c", "size": 1.0, "bits": ["planks"]},
	"stairs_wood_kit": {"shape": "parcel", "color": "#8a6a3a", "size": 1.0, "bits": ["ladder"]},
	"log_cabin_set_kit": {"shape": "parcel", "color": "#5a3c22", "size": 1.3, "bits": ["chest"]},
	"lean_to_kit": {"shape": "parcel", "color": "#5a8a38", "size": 1.0, "bits": ["leanto"]},
	"chest_kit": {"shape": "parcel", "color": "#8a6636", "size": 1.0, "bits": ["chest", "woven"]},
	"plank_chest_kit": {"shape": "parcel", "color": "#a07a45", "size": 1.0, "bits": ["plankchest"]},
	"workbench_kit": {"shape": "parcel", "color": "#8a6a3a", "size": 1.0, "bits": ["workbench"]},
	"tool_rack_kit": {"shape": "parcel", "color": "#7a5a35", "size": 1.0, "bits": ["bench", "rack"]},
	"vice_kit": {"shape": "parcel", "color": "#7a5a35", "size": 1.0, "bits": ["bench", "vice"]},
	"stone_forge_kit": {"shape": "parcel", "color": "#7d7a74", "size": 0.8, "bits": ["dome"]},
	"blacksmithy_kit": {"shape": "parcel", "color": "#6c6f75", "size": 0.95, "bits": ["dome"]},
	"large_forge_kit": {"shape": "parcel", "color": "#5c5f65", "size": 1.15, "bits": ["dome"]},
	"master_forge_kit": {"shape": "parcel", "color": "#44474d", "size": 1.25, "bits": ["dome", "master"]},
	"wall_section_kit": {"shape": "parcel", "color": "#9a7a45", "size": 1.0, "bits": ["planks"]},
	"floor_section_kit": {"shape": "parcel", "color": "#a98350", "size": 1.0, "bits": ["planks"]},
	"roof_section_kit": {"shape": "parcel", "color": "#6a4a2a", "size": 1.0, "bits": ["planks"]},
	"foundation_section_kit": {"shape": "parcel", "color": "#7d7a74", "size": 1.0, "bits": ["planks"]},
	"wood_foundation_kit": {"shape": "parcel", "color": "#9a7a45", "size": 1.0, "bits": ["planks"]},
	"doorway_section_kit": {"shape": "parcel", "color": "#8a6a3a", "size": 1.0, "bits": ["planks"]},
	"window_section_kit": {"shape": "parcel", "color": "#8a6a3a", "size": 1.0, "bits": ["planks", "window"]},
	"saw_mill_kit": {"shape": "parcel", "color": "#8a6a3a", "size": 1.0, "bits": ["sawmill"]},
	"woodworking_table_kit": {"shape": "parcel", "color": "#7a5430", "size": 1.0, "bits": ["bench", "table"]},
	"rough_bed_kit": {"shape": "parcel", "color": "#c9bb7a", "size": 1.0, "bits": ["bedframe"]},
	"thatch_wall_kit": {"shape": "parcel", "color": "#b8a46a", "size": 1.0, "bits": ["roll"]},
	"campfire_pot_kit": {"shape": "parcel", "color": "#4a3a2a", "size": 1.0, "bits": ["pot"]},
	"clay_hearth_kit": {"shape": "parcel", "color": "#9a6a4a", "size": 1.0, "bits": ["dome"]},
	"thatch_floor_kit": {"shape": "parcel", "color": "#b8a46a", "size": 1.0, "bits": ["bed"]},
	"thatch_roof_kit": {"shape": "parcel", "color": "#c9bb7a", "size": 1.0, "bits": ["roll"]},
	"thatch_doorway_kit": {"shape": "parcel", "color": "#a88d5a", "size": 1.0, "bits": ["roll"]},
	"oven_kit": {"shape": "parcel", "color": "#8a5a42", "size": 0.85, "bits": ["dome"]},
	"snare": {"shape": "parcel", "color": "#8a7040", "size": 1.0, "bits": ["snare"]},
	"log_workbench_kit": {"shape": "parcel", "color": "#6a4a2a", "size": 1.0, "bits": ["bench", "log"]},
	"timber_prop_kit": {"shape": "parcel", "color": "#7a5a35", "size": 1.0, "bits": ["prop"]},
	"timber_set_kit": {"shape": "parcel", "color": "#8a6a3a", "size": 1.0, "bits": ["prop"]},
	"ladder_kit": {"shape": "parcel", "color": "#9a7a45", "size": 1.0, "bits": ["ladder"]},
	"antler": {"shape": "antler", "color": "#c9b48a", "size": 1.0},
	"tusk": {"shape": "tusk", "color": "#efe6cf", "size": 1.0},
	"claw": {"shape": "claw", "color": "#2a2420", "size": 1.0},
	"quill": {"shape": "quill", "color": "#e8e0cc", "size": 1.0},
	"down": {"shape": "crumble", "color": "#f0ead8", "size": 1.0},
	"egg": {"shape": "egg", "color": "#e9dcc0", "size": 1.0},
	"boiled_egg": {"shape": "egg", "color": "#f4f0e4", "size": 1.0, "bits": ["boiled"]},
	"pheasant_egg": {"shape": "egg", "color": "#a8a07a", "size": 0.85},     # olive-brown, smaller than a hen's (R-ANIMAL-COOP-TIERS)
	"grouse_egg": {"shape": "egg", "color": "#c9a467", "size": 0.75},       # buff, the smallest
	"shellfish": {"shape": "shellfish", "color": "#2e3a4a", "size": 1.0},
	"roast_shellfish": {"shape": "shellfish", "color": "#2e3a4a", "size": 1.0, "bits": ["steamed"]},
	"crab_meat": {"shape": "crab", "color": "#e88a6a", "size": 1.0},
	"lobster": {"shape": "crustacean", "color": "#26384a", "size": 1.0, "bits": ["lobster"]},     # live: blue-black, cooked: red (refs: European lobster)
	"roast_lobster": {"shape": "crustacean", "color": "#c8381e", "size": 1.0, "bits": ["lobster"]},
	"crab": {"shape": "crustacean", "color": "#7a4a2a", "size": 1.0},     # refs: brown (edible) crab
	"roast_crab": {"shape": "crustacean", "color": "#c85a28", "size": 1.0},
	"seal_meat": {"shape": "slab", "color": "#6a1e1e", "size": 1.0},
	"roast_seal": {"shape": "slab", "color": "#7a4a24", "size": 1.0, "bits": ["roast"]},
	"seaweed": {"shape": "weed", "color": "#3a4a1e", "size": 1.0},
	"sea_salt": {"shape": "seedpile", "color": "#f4f4f0", "size": 1.0},
	"radish": {"shape": "radish", "color": "#c0304a", "size": 1.0, "bits": []},
	"radish_seeds": {"shape": "seedpile", "color": "#7a4a30", "size": 0.9, "bits": []},
	"lettuce": {"shape": "lettuce", "color": "#8fc060", "size": 1.0, "bits": []},
	"lettuce_seeds": {"shape": "seedpile", "color": "#c8b88a", "size": 0.9, "bits": []},
	"salmon": {"shape": "swimmer", "color": "#7d8a94", "size": 1.1, "bits": ["1.15", "#e8a090", "#4a4a52", "fork"]},
	"cod": {"shape": "swimmer", "color": "#8a7a58", "size": 1.0, "bits": ["1.1", "#d8d0b0", "#5a4a30", "fan"]},
	"eel": {"shape": "swimmer", "color": "#3a4a2a", "size": 1.0, "bits": ["1", "#c8c090", "", "eel"]},
	"herring": {"shape": "swimmer", "color": "#8a9aa8", "size": 1.0, "bits": ["0.8", "#e0e6ea", "", "fork"]},
	"mackerel": {"shape": "swimmer", "color": "#3a6a7a", "size": 1.0, "bits": ["0.9", "#d8e0e0", "#1a2a34", "fork"]},
	"smelt": {"shape": "swimmer", "color": "#b8c4c8", "size": 1.0, "bits": ["0.65", "#eef2f2", "", "fork"]},
	"tallow": {"shape": "tallow", "color": "#f0e8d0", "size": 1.0, "bits": []},
	"leather_strap": {"shape": "strap", "color": "#7a4a28", "size": 1.0, "bits": []},
	"soap": {"shape": "soap", "color": "#e8e4d8", "size": 1.0, "bits": []},
	"butter": {"shape": "butter", "color": "#f0d870", "size": 1.0, "bits": []},
	"cheese": {"shape": "cheese", "color": "#e8c860", "size": 1.0, "bits": []},
	"milk": {"shape": "stew", "color": "#c4c4a8", "size": 1.0, "bits": []},
	"oat_porridge": {"shape": "dish", "color": "#d8c8a0", "size": 1.0, "bits": ["porridge", "#7a2a3a"]},
	"barley_broth": {"shape": "dish", "color": "#b89a5a", "size": 1.0, "bits": ["soup", "#d8c88a", "#e08a30", "#5a8a3a"]},
	"rye_flatbread": {"shape": "dish", "color": "#8a6a44", "size": 1.0, "bits": ["flat"]},
	"pea_soup": {"shape": "dish", "color": "#7a9a3a", "size": 1.0, "bits": ["soup", "#a8c060", "#6a8a30"]},
	"turnip_mash": {"shape": "dish", "color": "#e8e0c0", "size": 1.0, "bits": ["mash"]},
	"baked_potato": {"shape": "dish", "color": "#b88a50", "size": 1.0, "bits": ["potato"]},
	"cabbage_stew": {"shape": "dish", "color": "#8aa050", "size": 1.0, "bits": ["soup", "#c0d080", "#e08a30", "#d8c0a0"]},
	"beet_roast": {"shape": "dish", "color": "#7a1830", "size": 1.0, "bits": ["halves", "#a02848", "#3a0a14"]},
	"onion_roast": {"shape": "dish", "color": "#b88a4a", "size": 1.0, "bits": ["halves", "#e8c880", "#5a3a14"]},
	"seaweed_soup": {"shape": "dish", "color": "#4a5a2a", "size": 1.0, "bits": ["soup", "#6a8a3a", "#2a3a1a"]},
	"mussel_stew": {"shape": "dish", "color": "#c8a060", "size": 1.0, "bits": ["shells"]},
	"crab_cakes": {"shape": "dish", "color": "#c8803a", "size": 1.0, "bits": ["cakes", "#e86a3a"]},
	"egg_nettle_fry": {"shape": "dish", "color": "#e8b020", "size": 1.0, "bits": ["fryup", "#4a7a28"]},
	"herb_omelette": {"shape": "dish", "color": "#d8b860", "size": 1.0, "bits": ["omelette", "#4a8a28"]},
	"seal_stew": {"shape": "dish", "color": "#6a3a28", "size": 1.0, "bits": ["soup", "#8a4a30", "#3a2018", "#c8a060"]},
	"venison_pie": {"shape": "dish", "color": "#c08a3a", "size": 1.0, "bits": ["pie", "#5a2a1c"]},
	"fish_pie": {"shape": "dish", "color": "#d0a050", "size": 1.0, "bits": ["pie", "#e8d8b0"]},
	"juniper_trout": {"shape": "dish", "color": "#a09070", "size": 1.0, "bits": ["fish", "#3a4a7a", "#4a6a30"]},
	"garlic_bread": {"shape": "dish", "color": "#d0a050", "size": 1.0, "bits": ["slices", "#e8e090"]},
	"oat_cakes": {"shape": "dish", "color": "#c8a868", "size": 1.0, "bits": ["cakes", "#a08040"]},
	"jerky": {"shape": "dish", "color": "#6a3a22", "size": 1.0, "bits": ["strips"]},
	"dried_berries": {"shape": "dish", "color": "#5a2a3a", "size": 1.0, "bits": ["balls"]},
	"hazelnut_butter": {"shape": "dish", "color": "#8a5a30", "size": 1.0, "bits": ["pot"]},
	"salted_fish": {"shape": "dish", "color": "#a09878", "size": 1.0, "bits": ["salted"]},
	"sauerkraut": {"shape": "dish", "color": "#d8d8a0", "size": 1.0, "bits": ["kraut"]},
	"banana_fritter": {"shape": "dish", "color": "#d8a040", "size": 1.0, "bits": ["fritters", "#f0d870"]},
	"cactus_fry": {"shape": "dish", "color": "#7a9a3a", "size": 1.0, "bits": ["cactus"]},
	"oats": {"shape": "sheaf", "color": "#d6c27a", "size": 1.0, "bits": ["oats"]},
	"rye": {"shape": "sheaf", "color": "#a89a6a", "size": 1.0, "bits": ["rye"]},
	"cabbage": {"shape": "cabbage", "color": "#8fb06a", "size": 1.0},
	"onion": {"shape": "onion", "color": "#b88a4a", "size": 1.0},
	"peas": {"shape": "peas", "color": "#6aa43a", "size": 1.0},
	"beet": {"shape": "beet", "color": "#7a1428", "size": 1.0},
	"oats_seeds": {"shape": "seedpile", "color": "#d8c88a", "size": 1.0, "bits": ["long"]},
	"rye_seeds": {"shape": "seedpile", "color": "#9a8a6a", "size": 1.0, "bits": ["long"]},
	"cabbage_seeds": {"shape": "seedpile", "color": "#5a4a3a", "size": 1.0},
	"onion_seeds": {"shape": "seedpile", "color": "#1c1c1e", "size": 1.0},
	"peas_seeds": {"shape": "seedpile", "color": "#9aa84a", "size": 1.0},
	"beet_seeds": {"shape": "seedpile", "color": "#6a4a30", "size": 1.0},
	"stone_wedge": {"shape": "stone_wedge", "color": "#7a7872", "size": 1.0},
	"fibre_arrow": {"shape": "arrow_fletched", "color": "#c9bb7a", "size": 1.0},
	"bone_arrow": {"shape": "arrow_fletched", "color": "#e8e2d0", "size": 1.0, "bits": ["bone"]},
	"hide_glue": {"shape": "pot_goo", "color": "#c98a2a", "size": 1.0},
	"herb_salve": {"shape": "pot_goo", "color": "#5a8a3a", "size": 1.0},
	"quern": {"shape": "quern", "color": "#8a8780", "size": 1.0},
	"compost": {"shape": "crumble", "color": "#4a3322", "size": 1.0, "bits": ["green"]},
	"splint": {"shape": "splint", "color": "#a07a45", "size": 1.0},
	"hide_tunic": {"shape": "garment", "color": "#8a6038", "size": 1.0, "bits": ["tunic"]},
	"hide_trousers": {"shape": "garment", "color": "#7a5430", "size": 1.0, "bits": ["trousers"]},
	"hide_gloves": {"shape": "garment", "color": "#8a6038", "size": 1.0, "bits": ["gloves"]},
	"wool_tunic": {"shape": "garment", "color": "#c9b99a", "size": 1.0, "bits": ["tunic"]},
	"wool_trousers": {"shape": "garment", "color": "#c9b99a", "size": 1.0, "bits": ["trousers"]},
	"wool_cap": {"shape": "garment", "color": "#c9b99a", "size": 1.0, "bits": ["cap"]},
	"wool_mittens": {"shape": "garment", "color": "#c9b99a", "size": 1.0, "bits": ["mittens"]},
	"linen_shirt": {"shape": "garment", "color": "#e6dcc2", "size": 1.0, "bits": ["shirt"]},
	"fur_cloak": {"shape": "garment", "color": "#4a3322", "size": 1.0, "bits": ["cloak"]},
	"fur_hat": {"shape": "garment", "color": "#4a3322", "size": 1.0, "bits": ["cap"]},
	"fur_boots": {"shape": "garment", "color": "#4a3322", "size": 1.0, "bits": ["boots"]},
	"wool": {"shape": "crumble", "color": "#d8ccae", "size": 1.0},
	"linen": {"shape": "cloth", "color": "#e6dcc2", "size": 1.0},
	"chopping_block": {"shape": "parcel", "color": "#6a4a2a", "size": 1.2, "bits": ["chopblock"]},
	"fibre_cloth": {"shape": "cloth", "color": "#b79f64", "size": 1.1},      # plant fibre woven flat: a folded coarse straw-brown cloth, darker and more open than the pale linen
	"wheat": {"shape": "sheaf", "color": "#c9983a", "size": 1.0, "bits": ["wheat"]},
	"barley": {"shape": "sheaf", "color": "#c9a850", "size": 1.0, "bits": ["barley"]},
	"flax": {"shape": "sheaf", "color": "#b8a46a", "size": 1.0, "bits": ["flax"]},
	"carrot": {"shape": "carrot", "color": "#e0782a", "size": 1.0},
	"turnip": {"shape": "turnip", "color": "#ece6d8", "size": 1.0},
	"potato": {"shape": "potato", "color": "#7d5f38", "size": 1.0},
	"wheat_seeds": {"shape": "seedpile", "color": "#d9bd6a", "size": 1.0, "bits": ["long"]},
	"barley_seeds": {"shape": "seedpile", "color": "#cdb36c", "size": 1.0, "bits": ["long"]},
	"carrot_seeds": {"shape": "seedpile", "color": "#8a6a3a", "size": 0.9},
	"potato_seeds": {"shape": "seedpile", "color": "#c9a878", "size": 1.1},
	"turnip_seeds": {"shape": "seedpile", "color": "#3a2a22", "size": 0.9},
	"flax_seeds": {"shape": "seedpile", "color": "#7a5230", "size": 0.9, "bits": ["long"]},
	"stone_pickaxe": {"shape": "pick", "color": "#7d7a74", "size": 1.0, "bits": ["stone"], "model": "res://assets/tools/starter/stone_pickaxe.glb", "model_turn": [[0, 0, 1], [1, 0, 0], [0, 1, 0]], "model_length_m": 0.6, "grip_from_end_m": 0.06},   # Meshy model approved by Dave 4 Dec 2026; length and grip PROVISIONAL
	"hide_scraper": {"shape": "scraper", "color": "#4a4238", "size": 1.0},
	"sickle": {"shape": "sickle", "color": "#8a8d92", "size": 1.0},
	"scythe": {"shape": "scythe", "color": "#8a8d92", "size": 1.0, "bits": ["metal", "iron"]},   # Iron - Scythe
	"steel_striker": {"shape": "striker", "color": "#3a3c40", "size": 1.0},
	"javelin": {"shape": "shaft", "color": "#b8bcc4", "size": 0.85, "bits": ["metal"]},
	"yeast": {"shape": "pot", "color": "#e6dbc0", "size": 0.5},
	"copper_ore": {"shape": "malachite", "color": "#176a4e", "size": 1.0},     # a small copper rock picked up by hand (Dave's photo, 16 Nov 2026)
	"tin_ore": {"shape": "tin_glass", "color": "#7a3a20", "size": 1.0},     # a glassy plum-sized river tin stone (Dave, 17 Nov 2026)
	"iron_ore": {"shape": "iron_stone", "color": "#6e3a22", "size": 1.0},     # a rounded red-brown river iron stone the size of an Iron ingot (Dave 21 Nov 2026)
	"iron_chunk": {"shape": "ore", "color": "#2e2c2b", "size": 0.9, "bits": ["#8a8d92", "#6b3a1e"]},   # a dark pitted meteorite lump with bright metal and rust (Dave 21 Nov 2026)
	"bog_iron_ore": {"shape": "bog_iron", "color": "#7a3a1c", "size": 1.0},     # a lumpy red-brown bog iron rock (Dave 19 Nov 2026)
	"coal": {"shape": "coal", "color": "#0e0e10", "size": 1.0},
	# The last grey and folded-cloth placeholders given looks of their own (Dave 3 Dec 2026: "no more blocks for everything mentality").
	"animal_fat": {"shape": "clump", "color": "#f1ead2", "size": 0.8},
	"fruit_leather": {"shape": "fruit_roll", "color": "#8a2418", "size": 0.8},     # a flat sheet of dried fruit, half rolled up
	"cobblestone": {"shape": "pebble", "color": "#8b8982", "size": 1.0},
	"sling_stone": {"shape": "pebble", "color": "#5e5a54", "size": 0.5, "bits": ["round"]},     # a small round dark river pebble, told from the cobblestone
	"limestone": {"shape": "ore", "color": "#d8d2bc", "size": 1.0, "bits": ["#efe9d6"]},
	"silver_ore": {"shape": "silver_ore", "color": "#26272a", "size": 0.9},     # dark rock, bright metallic silver flecks and veins (Lane A sheet: the pale ore rock read as limestone)
	"gold_nugget": {"shape": "nugget", "color": "#d4a52a", "size": 0.6},
	"amethyst": {"shape": "crystals", "color": "#8a5ab8", "size": 0.8},
	"garnet": {"shape": "crystals", "color": "#8a1c24", "size": 0.7},
	"agate": {"shape": "pebble", "color": "#c07a48", "size": 0.6},     # a rounded banded stone, not a crystal cluster
	"crystal_lens": {"shape": "lens", "color": "#dcebf0", "size": 1.0},
	"stone_shingle": {"shape": "shingle", "color": "#6d7076", "size": 1.0},
	"carved_stone_shingle": {"shape": "shingle", "color": "#7a7d84", "size": 1.0, "bits": ["carved"]},
	"wooden_shingle": {"shape": "shingle", "color": "#a07a4a", "size": 0.9, "bits": ["grain"]},
	"bark_shingle": {"shape": "bark", "color": "#6a4a32", "size": 0.8},
	"roast_joint": {"shape": "joint", "color": "#8a4a2a", "size": 1.0},
	"charcoal": {"shape": "charcoal", "color": "#060505", "size": 0.9},     # black sticks of burnt wood, the grain still showing
	"fuel": {"shape": "fuel", "color": "#08080a", "size": 1.0},     # a wooden scuttle of black coal lumps (the forge fuel; Lane A sheet: loose lumps read as rocks)
	"wool_cloth": {"shape": "bolt", "color": "#a8987a", "size": 1.0},     # a bolt of woven wool cloth
	"pitch": {"shape": "pot_goo", "color": "#3a2412", "size": 0.8},     # pine pitch kept in a small pot
	"horn": {"shape": "tusk", "color": "#5a4a3a", "size": 0.9},
	"leather_trousers": {"shape": "garment", "color": "#7a4a28", "size": 1.0, "bits": ["trousers"]},
	"leather_gloves": {"shape": "garment", "color": "#7a4a28", "size": 0.9, "bits": ["gloves"]},
	"straw_hat": {"shape": "garment", "color": "#d8c070", "size": 0.9, "bits": ["broad_brim"]},
	"bronze_scale_shirt": {"shape": "jerkin", "color": "#b0803a", "size": 1.0, "bits": ["scale", "bronze"]},
	"leather_belt": {"shape": "strap", "color": "#6a4024", "size": 0.7},
	"parsnip": {"shape": "carrot", "color": "#e0d6a8", "size": 1.0},
	"vegetable": {"shape": "turnip", "color": "#c07a3a", "size": 1.0},
	"fishing_bait": {"shape": "bait", "color": "#c06a6a", "size": 0.6},     # cut worms in a small bait pot
	"whetstone": {"shape": "whetstone", "color": "#6a6e72", "size": 1.0},
	"wooden_snowshoes": {"shape": "snowshoes", "color": "#9a7a4a", "size": 1.0},
	"whole_grouse": {"shape": "whole", "color": "#6b3a22", "size": 1.0, "bits": ["bird", "#8a5a3a"]},     # the catch itself, not a hide (Dave 3 Dec 2026)
	"whole_pheasant": {"shape": "whole", "color": "#b0602a", "size": 1.1, "bits": ["bird", "long_tail", "#c99a5e"]},
	"live_chicken": {"shape": "whole", "color": "#a36b3a", "size": 1.0, "bits": ["bird", "alive", "#e6d2b0"]},
	"whole_chicken": {"shape": "whole", "color": "#c98a4a", "size": 1.0, "bits": ["bird", "#e6d2b0"]},     # a hen dead in its coop (R-ANIMAL-COOP-TIERS)
	"live_pheasant": {"shape": "whole", "color": "#a0703e", "size": 1.1, "bits": ["bird", "hen_tail", "stripe", "alive", "#c99a5e"]},     # a stick trap's live catch (Dave 4 Dec 2026), a hen now: plain brown, the cock has the green head
	"live_grouse": {"shape": "whole", "color": "#6b3a22", "size": 1.0, "bits": ["bird", "alive", "#8a5a3a"]},
	# Breeding (R-ANIMAL-COOP-BREEDING): each sex and age its own look. "comb": a male's red comb or wattle; "chick": a downy ball with a big
	# head, no wing or tail; "hen_tail": a pheasant hen's long plain tail (no green head or red face); "stripe": a dark band down the back (pheasant
	# and grouse young: their mottling and barring).
	"live_rooster": {"shape": "whole", "color": "#a8461c", "size": 1.1, "bits": ["bird", "alive", "comb", "#2a3a2a"]},
	"live_pheasant_cock": {"shape": "whole", "color": "#c86a2a", "size": 1.2, "bits": ["bird", "long_tail", "alive", "comb", "#d9a860"]},
	"live_grouse_cock": {"shape": "whole", "color": "#4a2a1a", "size": 1.05, "bits": ["bird", "alive", "comb", "#3a2a20"]},
	"young_hen": {"shape": "whole", "color": "#e0c07a", "size": 0.75, "bits": ["bird", "alive", "#f4e8c8"]},
	"young_rooster": {"shape": "whole", "color": "#b05a2a", "size": 0.8, "bits": ["bird", "alive", "comb", "#5a4a3a"]},
	"young_pheasant_hen": {"shape": "whole", "color": "#9a6a3a", "size": 0.8, "bits": ["bird", "hen_tail", "stripe", "alive", "#c8a878"]},
	"young_pheasant_cock": {"shape": "whole", "color": "#b8682e", "size": 0.85, "bits": ["bird", "long_tail", "alive", "comb", "#d0a870"]},
	"young_grouse_hen": {"shape": "whole", "color": "#5e4632", "size": 0.7, "bits": ["bird", "stripe", "alive", "#8a7056"]},
	"young_grouse_cock": {"shape": "whole", "color": "#5a3a26", "size": 0.75, "bits": ["bird", "alive", "comb", "#4a3628"]},
	"chick": {"shape": "whole", "color": "#f4d83c", "size": 0.5, "bits": ["bird", "alive", "chick", "#faf0a0"]},
	"pheasant_chick": {"shape": "whole", "color": "#b88a4e", "size": 0.5, "bits": ["bird", "alive", "chick", "stripe", "#e0c890"]},
	"grouse_chick": {"shape": "whole", "color": "#6e5a40", "size": 0.45, "bits": ["bird", "alive", "chick", "stripe", "#a89070"]},
	"whole_rabbit": {"shape": "whole", "color": "#73593f", "size": 1.0, "bits": ["beast", "long_ears", "#ebe5d8"]},
	"live_rabbit": {"shape": "whole", "color": "#73593f", "size": 1.0, "bits": ["beast", "long_ears", "alive", "#ebe5d8"]},
	"young_rabbit": {"shape": "whole", "color": "#9a8060", "size": 0.6, "bits": ["beast", "alive", "#f2ece0"]},     # a kit: smaller, paler, short ears (R-ANIMAL-RABBIT-BREEDING)
	"whole_fox": {"shape": "whole", "color": "#b85620", "size": 1.3, "bits": ["beast", "brush", "#ede0cc"]},
	"obsidian_knife": {"shape": "knife", "color": "#141418", "size": 1.35, "bits": ["glass"]},     # it lay as the crate: no look row (3 Dec 2026 audit)
	"stone_adze": {"shape": "axe", "color": "#7d7a74", "size": 1.0, "bits": ["adze"]},
	"pit_cover": {"shape": "pitkit", "color": "#6a6a3a", "size": 0.9},
	"pit_large": {"shape": "pitkit", "color": "#6a6a3a", "size": 1.1, "bits": ["large"]},
	"pit_huge": {"shape": "pitkit", "color": "#6a6a3a", "size": 1.3, "bits": ["huge"]},
	"pit_spiked": {"shape": "pitkit", "color": "#6a6a3a", "size": 0.9, "bits": ["spiked"]},
	"pit_spiked_large": {"shape": "pitkit", "color": "#6a6a3a", "size": 1.1, "bits": ["large", "spiked"]},
	"pit_spiked_huge": {"shape": "pitkit", "color": "#6a6a3a", "size": 1.3, "bits": ["huge", "spiked"]},
	"amadou": {"shape": "felt", "color": "#a87a4e", "size": 0.8},
	"tinder_fungus": {"shape": "cap", "color": "#8a7a5a", "size": 0.9, "bits": ["#5a4a32"]},
	"gum": {"shape": "pebble", "color": "#c9a05a", "size": 0.5, "bits": ["round"]},
	"resin": {"shape": "pebble", "color": "#c98a2a", "size": 0.5, "bits": ["round"]},
	"wardpine_resin": {"shape": "pebble", "color": "#9aaa5a", "size": 0.5, "bits": ["round"]},
	"burrs": {"shape": "round_berries", "color": "#7a5a3a", "size": 0.8},
	"cactus_pads": {"shape": "leaves", "color": "#4f8a4a", "size": 0.9},
	"charcoal_wood": {"shape": "split_wood", "color": "#0a0908", "size": 1.0, "bits": ["charred"]},
	"kindling_duplicate": {"shape": "sticks", "color": "#a8845a", "size": 0.6},
	"clay_pipe": {"shape": "pipe", "color": "#b8703a", "size": 1.0},
	"wooden_pipe": {"shape": "pipe", "color": "#7a5a36", "size": 1.4},
	"copper_pipe": {"shape": "pipe", "color": "#b87333", "size": 1.2, "bits": ["metal"]},
	"spyglass": {"shape": "spyglass", "color": "#5a3a22", "size": 1.0},
	"hook": {"shape": "hook", "color": "#d8ccb0", "size": 0.6},
	"mangrove_propagules": {"shape": "pods", "color": "#5a7a3a", "size": 0.9},
	"hinges": {"shape": "hinge", "color": "#4f5359", "size": 0.8},
	"bronze_hinges": {"shape": "hinge", "color": "#8c6a3a", "size": 0.8},
	"iron_band": {"shape": "band", "color": "#55585e", "size": 0.8},
	"iron_battleaxe": {"shape": "axe", "color": "#6c6f75", "size": 1.9, "bits": ["metal", "iron", "double"]},     # big weapons told apart from the small ones (3 Dec 2026 audit)
	"iron_greataxe": {"shape": "axe", "color": "#6c6f75", "size": 2.4, "bits": ["metal", "iron", "double"]},
	"steel_battleaxe": {"shape": "axe", "color": "#9aa3ad", "size": 1.9, "bits": ["metal", "steel", "double"]},
	"steel_greataxe": {"shape": "axe", "color": "#9aa3ad", "size": 2.4, "bits": ["metal", "steel", "double"]},
	"iron_greatsword": {"shape": "sword", "color": "#6c6f75", "size": 1.5, "bits": ["iron", "great"]},
	"steel_greatsword": {"shape": "sword", "color": "#9aa3ad", "size": 1.5, "bits": ["steel", "great"]},
	"iron_warhammer": {"shape": "hammer", "color": "#6c6f75", "size": 1.4, "bits": ["iron", "forged", "spike"]},
	"steel_warhammer": {"shape": "hammer", "color": "#9aa3ad", "size": 1.4, "bits": ["steel", "forged", "spike"]},
	"steel_maul": {"shape": "hammer", "color": "#9aa3ad", "size": 2.0, "bits": ["steel", "forged", "maul"]},
	"iron_lance": {"shape": "shaft", "color": "#6c6f75", "size": 1.8, "bits": ["metal", "iron", "lance"]},
	"iron_pike": {"shape": "shaft", "color": "#6c6f75", "size": 1.6, "bits": ["metal", "iron", "pike"]},
	"iron_bolt": {"shape": "arrow", "color": "#6c6f75", "size": 0.85, "bits": ["iron", "bolt"]},
	"steel_bolt": {"shape": "arrow", "color": "#9aa3ad", "size": 0.85, "bits": ["steel", "bolt"]},
	"wooden_bolt": {"shape": "arrow", "color": "#d8b070", "size": 0.85, "bits": ["bolt"]},
	"iron_buckler": {"shape": "metal_shield", "color": "#6c6f75", "size": 0.6, "bits": ["iron", "buckler"]},
	"meat_skewer": {"shape": "skewer", "color": "#7a4424", "size": 0.8},
	"meatballs": {"shape": "round_berries", "color": "#7a4424", "size": 0.7},
	"iron_anvil_part": {"shape": "anvil_stump", "color": "#4a4c50", "size": 1.0},
	"steel_anvil_part": {"shape": "anvil_stump", "color": "#8f989f", "size": 1.0},
	"fish_trap": {"shape": "creel", "color": "#9a7a44", "size": 0.8},     # a wicker fish trap, not the kit box
	"good_fish_trap": {"shape": "creel", "color": "#7a5a34", "size": 1.0},     # the Good and Quality fish traps (R-FISH-GEAR-TIERS): bigger, darker wood
	"quality_fish_trap": {"shape": "creel", "color": "#4e3420", "size": 1.2},
	"bird_trap": {"shape": "parcel", "color": "#8a6a3a", "size": 0.8, "bits": ["snare"]},
	"rope_net": {"shape": "net", "color": "#b8a46a", "size": 0.9},
	"copper_tap": {"shape": "tap", "color": "#b87333", "size": 0.8},
	"copper_drip_head": {"shape": "tap", "color": "#b87333", "size": 0.7, "bits": ["drip"]},
	"mug": {"shape": "jug", "color": "#a0583a", "size": 0.6},     # a fired clay cup (the jug, small); it had no look and drew a coloured lump
}


# Seeds drawn as what they are (Dave 3 Dec 2026: "no more blocks for everything"; the seed items' looks.json rows were the chunk): the kind of seed
# each is, as the seed icons draw it (tools/paint_seed_icons.py TREES and CROP_SHAPES): nuts, cones, maple keys, pods, pips, fruit stones, down.
# Any other seed whose row is still the chunk is a heap of tiny seeds (SEED_TINY) beside its pouch.
const SEED_TINY := "#805e3a"
const SEED_LOOKS := {
	"birch_seeds": {"shape": "seedpile", "color": "#967a54"},
	"willow_seeds": {"shape": "fluff", "color": "#ece8dc"},
	"acacia_pods": {"shape": "pods", "color": "#785632"},
	"maple_keys": {"shape": "keys", "color": "#ba9654"},
	"wild_apple_seed": {"shape": "seedpile", "color": "#56341c", "bits": ["long"]},
	"wild_pear_seed": {"shape": "seedpile", "color": "#56341c", "bits": ["long"]},
	"wild_cherry_seed": {"shape": "pits", "color": "#c4a074"},
	"wardpine_seed": {"shape": "cones", "color": "#606878"},
	"hearthwood_seed": {"shape": "nut", "color": "#a04824"},
	"everember_seed": {"shape": "cones", "color": "#963c28"},
	"witness_tree_seed": {"shape": "nut", "color": "#b4aa8c"},
	"apple_early_seed": {"shape": "seedpile", "color": "#56341c", "bits": ["long"]},
	"apple_summer_seed": {"shape": "seedpile", "color": "#56341c", "bits": ["long"]},
	"apple_autumn_seed": {"shape": "seedpile", "color": "#56341c", "bits": ["long"]},
	"apple_keeping_seed": {"shape": "seedpile", "color": "#56341c", "bits": ["long"]},
	"apple_cooking_seed": {"shape": "seedpile", "color": "#56341c", "bits": ["long"]},
	"pear_summer_seed": {"shape": "seedpile", "color": "#56341c", "bits": ["long"]},
	"pear_autumn_seed": {"shape": "seedpile", "color": "#56341c", "bits": ["long"]},
	"pear_winter_seed": {"shape": "seedpile", "color": "#56341c", "bits": ["long"]},
	"sour_cherry_seed": {"shape": "pits", "color": "#c4a074"},
	"plum_seed": {"shape": "pits", "color": "#c4a074"},
	"damson_seed": {"shape": "pits", "color": "#c4a074"},
	"quince_seed": {"shape": "seedpile", "color": "#56341c", "bits": ["long"]},
	"medlar_seed": {"shape": "seedpile", "color": "#56341c", "bits": ["long"]},
	"olive_seed": {"shape": "pits", "color": "#c4a074"},
	"pomegranate_seed": {"shape": "seedpile", "color": "#be283c", "bits": ["long"]},
	"wild_apple_sweet_seed": {"shape": "seedpile", "color": "#56341c", "bits": ["long"]},
	"blackthorn_seed": {"shape": "pits", "color": "#c4a074"},
	"hawthorn_seed": {"shape": "pits", "color": "#c4a074"},
	"sea_buckthorn_seed": {"shape": "pits", "color": "#c4a074"},
	"wild_banana_seed": {"shape": "seedpile", "color": "#1e1a16", "bits": ["long"]},
	"prickly_pear_seed": {"shape": "seedpile", "color": "#3c2e1e", "bits": ["long"]},
	"cotton_grass_seed": {"shape": "fluff", "color": "#ece8dc"},
	"dandelion_seed": {"shape": "fluff", "color": "#ece8dc"},
	"cattail_seed": {"shape": "fluff", "color": "#ece8dc"},
	"moss_hummock_seed": {"shape": "seedpile", "color": "#78703e"},
	"wild_rose_seed": {"shape": "seedpile", "color": "#b0783c", "bits": ["long"]},
}


# A built piece carried loose (dropped on the ground, Dave 3 Dec 2026 "no more blocks for everything": they drew a plain crate): a small bundle of
# what it builds, as the kits draw it (the "parcel" families), chosen by the words in its id and tinted by its material. Cheap on purpose: one
# shared mesh per family and tint, the costliest 272 triangles (pot); never the placed model, which can run to thousands.
const LOOSE_FAMILIES := [
	[["bed", "rug", "mattress"], "featherbed"],
	[["chest", "crate", "cupboard", "cabinet", "wardrobe", "dresser", "bookcase", "_bin", "barrel", "jar", "sack", "basket", "cellar", "coop"], "plankchest"],
	[["table", "desk", "workbench", "shelf", "rack", "pallet", "vice", "station", "loom", "press", "mixer", "quern", "mortar", "bellows", "mount", "armour"], "trestle"],
	[["bench", "seat", "stool", "chair"], "plankbench"],
	[["forge", "smithy", "kiln", "oven", "smelter", "hearth", "fireplace", "brazier", "smoker", "well", "cistern"], "masonry"],
	[["pot", "crane", "grill", "griddle", "bowl", "platter"], "pot"],
	[["mill", "wagon", "cart", "sled", "grindstone", "sawbuck"], "sawmill"],
	[["trap", "snare", "net"], "snare"],
	[["torch", "lantern", "lamp", "sconce", "chandelier", "post", "prop", "pillar", "scarecrow", "sign", "trellis", "railing", "fence", "gate", "palisade", "pile", "timber"], "prop"],
]
const LOOSE_TINTS := [
	[["thatch", "straw", "reed", "hide", "wicker"], "#c8b068"],
	[["brick"], "#9a4a32"],
	[["stone", "cobble", "mason", "rock", "well", "kiln", "forge", "oven", "smelter", "smithy", "hearth", "fireplace", "cistern"], "#8a8780"],
	[["iron", "steel"], "#4a4c50"],
	[["fortified"], "#6a5a48"],
	[["log", "crude", "rustic", "lean_to", "timber"], "#6a4a2e"],
]


# Extra bits on a loose bundle: [family, words in the id, bit].
const LOOSE_EXTRAS := [
	["planks", ["window"], "window"],
	["masonry", ["kiln", "oven", "forge", "smithy", "smelter", "fireplace", "hearth", "smoker"], "chimney"],
	["masonry", ["smelter", "forge", "smithy"], "glow"],
	["plankchest", ["wardrobe", "cupboard", "cabinet", "bookcase", "dresser"], "tall"],
	["trestle", ["workbench", "vice"], "vice"],
	["trestle", ["loom"], "comb"],
	["prop", ["fence", "railing", "gate", "palisade"], "rail"],
	["prop", ["torch", "lantern", "lamp", "sconce", "chandelier"], "flame"],
]


static func loose_family(item_id: String) -> String:
	for row in LOOSE_FAMILIES:
		for word in row[0]:
			if item_id.contains(str(word)):
				return str(row[1])

	if item_id.contains("stone") or item_id.contains("brick"):
		return "masonry"   # a stone or brick wall, floor or roof: dressed blocks, not boards

	return "planks"   # walls, floors, roofs, doors, windows, foundations, stairs, planters: a tied stack of boards


static func loose_tint(item_id: String) -> Color:
	for row in LOOSE_TINTS:
		for word in row[0]:
			if item_id.contains(str(word)):
				return Color.html(str(row[1]))

	return Color.html("#9a7448")


static func loose_structure_mesh(item_id: String) -> Mesh:
	var family: String = loose_family(item_id)
	var tint: Color = loose_tint(item_id)

	var bits: Array = [family]

	for row in LOOSE_EXTRAS:   # one telling piece so families that share a bundle can be told apart (Lane A loose bake, 3 Dec 2026)
		if str(row[0]) == family and (row[1] as Array).any(func(w): return item_id.contains(str(w))):
			bits.append(str(row[2]))

	var key: String = "loose:%s:%s" % [tint.to_html(false), ",".join(PackedStringArray(bits))]

	if not _built.has(key):
		_built[key] = mesh("parcel", tint, 1.0, bits)

	return _built[key]


# An item's look row: base_entry, plus the fields of its approved model (data/look/model_files.json "held") when that file is in the project.
static var _with_model: Dictionary = {}


static func entry(item_id: String) -> Dictionary:
	var row: Dictionary = base_entry(item_id)
	var model: Dictionary = ModelFiles.held_look(item_id)   # cached; empty while the item has no model file here, so the look is the same as before

	if model.is_empty():
		return row

	if not _with_model.has(item_id):
		_with_model[item_id] = row.merged(model, true)

	return _with_model[item_id]


# An item's own look row (looks.json, the hand-made overrides, the seed looks), without an approved model's fields.
static func base_entry(item_id: String) -> Dictionary:
	if not _loaded:
		_loaded = true
		var file: FileAccess = FileAccess.open(LOOKS_PATH, FileAccess.READ)

		if file != null:
			var parsed = JSON.parse_string(file.get_as_text())

			if parsed is Dictionary:
				_table = parsed.get("items", {})

	if ART_OVERRIDES.has(item_id):   # the hand-made look always wins over a looks.json row (grey placeholder or the old kit box)
		return ART_OVERRIDES[item_id]

	var row: Dictionary = _table.get(item_id, {})

	if str(row.get("shape", "")) == "chunk" and (SEED_LOOKS.has(item_id) or item_id.ends_with("_seed") or item_id.ends_with("_seeds")):
		var drawn: Dictionary = SEED_LOOKS.get(item_id, {"shape": "seedpile", "color": SEED_TINY})
		return {"shape": drawn["shape"], "color": drawn["color"], "size": 0.9, "bits": drawn.get("bits", [])}

	return row


# The grey chunk that gen_looks.py and the item sessions write for an item that has no model yet.
static func _is_placeholder(row: Dictionary) -> bool:
	return str(row.get("shape", "")) == "chunk" and str(row.get("color", "")).to_lower() == "#8a8a8a"


static func has_look(item_id: String) -> bool:
	return not entry(item_id).is_empty()


# Each item's look is built once per run and shared (lag, 3 Nov 2026: a held tool or food was built again, part by part, every time it was taken in
# hand; the detailed looks take several ms each). Callers only draw the mesh, never change it.
static var _built: Dictionary = {}
static var _building: String = ""          # the item mesh_for is building now, for the warning in _surface_arrays
static var _short: bool = false            # a part came back without vertices during this build: not cached, built again next time


static func mesh_for(item_id: String) -> Mesh:
	if _built.has(item_id):
		return _built[item_id]

	var def: Dictionary = entry(item_id)

	if def.is_empty():
		return null

	if def.has("model"):
		var drawn: ArrayMesh = _model_mesh(item_id, def)

		if drawn != null:
			_built[item_id] = drawn
			return drawn

	_building = item_id
	_short = false
	var made: ArrayMesh = mesh(str(def.get("shape", "chunk")), Color.html(str(def.get("color", "#8a8a8a"))), float(def.get("size", 1.0)), def.get("bits", []))
	_building = ""

	if not _short:
		_built[item_id] = made

	return made


# The model looks' files (looks.json "model": Dave's handsaws), read ahead at the join so the first time one is taken in hand does not read the
# .glb and its textures on the main thread (20 Nov 2026: the saws' first builds took 56 ms and 248 ms on Dave's PC, 9 to 11 ms on later runs;
# most likely the file read, not measured apart).
# In a window they load on a loader thread; headless (tests, the dummy renderer, whose stores are not thread safe: test_worker_resources) on the
# main thread here, as DynastyBody.warm does. _model_mesh's load() then finds them in the resource cache.
static var _models_here: Dictionary = {}   # model path -> its PackedScene, read here headless and held so the cache keeps it (empty in a window: the loader holds it)


# The dropped and carried things' models (model_files.json "items", 700-odd) are not all read here: only those in `also`, the loose things every join
# sees (inventory_view: stone, flint, firewood, a felled trunk's and a broken rock's drops). The rest load when first drawn (one tester has a GTX 1050).
static func warm_models(also: Array = []) -> void:
	entry("")   # loads looks.json

	for id in _table.keys() + ART_OVERRIDES.keys():   # looks.json's own model looks (the handsaws); a tool or weapon model loads when it is in the pack (warm_item) or first drawn (Dave 12 Dec 2026: by need)
		if not ModelFiles.is_item_model(str(id)) and base_entry(str(id)).has("model"):
			_warm_file(str(base_entry(str(id))["model"]))

	for id in also:
		if ModelFiles.is_item_model(str(id)):
			_warm_file(str(entry(str(id)).get("model", "")))


# One item's model, queued for reading (inventory_view: an item that comes into the pack or hotbar).
static func warm_item(item_id: String) -> void:
	if DisplayServer.get_name() == "headless":
		return   # tests: drawn when first used, as before

	_warm_file(str(entry(item_id).get("model", "")))


static func _warm_file(path: String) -> void:
	if path == "" or _models_here.has(path) or not ResourceLoader.exists(path):
		return

	if DisplayServer.get_name() == "headless":
		_models_here[path] = load(path)
	elif ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE and not _warm_queue.has(path) and path != _warm_loading:
		_warm_queue.append(path)   # read one at a time once the world is drawn (pump_warm)


# The warm-up's files wait here and are read one at a time on a loader thread, only after the world's first draw (DynastyBody.queue_open), as
# the NPC bodies are (dynasty_body.gd). Release 13131 (Lane A, 12 Dec 2026): all of them asked at once as the client started, about 1,000 files
# with their textures, held every windowed cold join's main thread at frame 5 (16 s with the log flushed, for good without), the main thread
# reading loader work while it waited.
static var _warm_queue: Array[String] = []
static var _warm_loading: String = ""


# Every frame (inventory_view.gd): the next queued model file starts once the last one is read; `open` once the world is first drawn.
static func pump_warm(open: bool) -> void:
	if not open or DisplayServer.get_name() == "headless":
		return

	if _warm_loading != "" and ResourceLoader.load_threaded_get_status(_warm_loading) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return

	_warm_loading = ""

	while not _warm_queue.is_empty():
		var path: String = _warm_queue.pop_front()

		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE and ResourceLoader.load_threaded_request(path, "", false) == OK:
			_warm_loading = path
			return


# Whether an item's model is still waiting for its read (queued or on the loader thread): the loose warm-up waits for it rather than read it on the main thread.
static func model_waiting(item_id: String) -> bool:
	var path: String = str(entry(item_id).get("model", ""))
	return path != "" and DisplayServer.get_name() != "headless" and (ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS or _warm_queue.has(path) or path == _warm_loading)


# A look from one of Dave's own meshes (looks.json "model": a .glb holding one mesh, used as it is): turned by "model_turn" (where the file's x, y and z axes
# go, so it lies on the axes of its procedural "shape", which held_item.gd turns and grips by), centred, and scaled to "model_length_m" along x. Its own
# materials and textures are kept. Null while the file is missing or not imported yet: the procedural shape stands in.
static func _model_mesh(item_id: String, def: Dictionary) -> ArrayMesh:
	var path: String = str(def["model"])
	var packed: PackedScene = load(path) as PackedScene if ResourceLoader.exists(path) else null

	if packed == null:
		push_warning("basic_look: %s: model %s is missing or not imported; drawing the procedural %s" % [item_id, path, str(def.get("shape", ""))])
		return null

	var scene: Node = packed.instantiate()
	var found: Array = scene.find_children("*", "MeshInstance3D", true, false)
	var source: Mesh = (found[0] as MeshInstance3D).mesh if not found.is_empty() else null
	var materials: Array = []

	for surface in (source.get_surface_count() if source != null else 0):
		materials.append((found[0] as MeshInstance3D).get_active_material(surface))   # the surface's own material, or an override the import put on the node

	scene.free()

	if source == null:
		push_warning("basic_look: %s: model %s holds no mesh; drawing the procedural %s" % [item_id, path, str(def.get("shape", ""))])
		return null

	var axes: Array = def.get("model_turn", [[1, 0, 0], [0, 1, 0], [0, 0, 1]])
	var turn: Basis = Basis(Vector3(axes[0][0], axes[0][1], axes[0][2]), Vector3(axes[1][0], axes[1][1], axes[1][2]), Vector3(axes[2][0], axes[2][1], axes[2][2]))
	if not turn.is_conformal() or absf(turn.determinant() - 1.0) > 0.001:
		push_warning("basic_look: %s: model_turn is not a plain turn (axes must be unit, square to each other, right-handed); drawing the procedural %s" % [item_id, str(def.get("shape", ""))])
		return null

	var box: AABB = Transform3D(turn, Vector3.ZERO) * source.get_aabb()
	var scale: float = float(def.get("model_length_m", box.size.x)) / maxf(box.size.x, 0.001)
	var place: Transform3D = Transform3D(turn.scaled(Vector3.ONE * scale), -box.get_center() * scale)
	var out: ArrayMesh = ArrayMesh.new()

	for surface in source.get_surface_count():
		var arrays: Array = source.surface_get_arrays(surface)
		arrays[Mesh.ARRAY_VERTEX] = place * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)   # whole arrays at once in the engine, cheaper than a GDScript loop per vertex (test_look_build_cost 40 ms bar)

		if arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array:
			arrays[Mesh.ARRAY_NORMAL] = Transform3D(turn, Vector3.ZERO) * (arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array)

		if arrays[Mesh.ARRAY_TANGENT] is PackedFloat32Array:   # x, y, z and the bitangent sign, which a pure turn keeps
			var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]

			for i in range(0, tangents.size() - 3, 4):
				var t: Vector3 = turn * Vector3(tangents[i], tangents[i + 1], tangents[i + 2])
				tangents[i] = t.x
				tangents[i + 1] = t.y
				tangents[i + 2] = t.z

			arrays[Mesh.ARRAY_TANGENT] = tangents

		out.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays)
		out.surface_set_material(out.get_surface_count() - 1, materials[surface])

	return out


static func mesh(shape: String, color: Color, size: float = 1.0, bits: Array = []) -> ArrayMesh:
	var parts: Array = []

	if shape not in ["bone", "coil", "coin", "ingot", "malachite", "tin_glass"]:
		color = Color.from_hsv(color.h, minf(color.s * 1.35, 1.0), minf(color.v * 1.08, 1.0))      # bolder colours so loose items tell apart on the grass (Dave 2026-10-22)
	var dark: Color = color.darkened(0.35)
	var light: Color = color.lightened(0.25)

	match shape:
		"sack":
			# A tied cloth sack slumped on the ground (picture check 4 Nov: the old round body with even bands read as a ribbed clay jar): a soft belly
			# wider than it is tall, sagging out to one side, a cinched neck tied with cord and the cloth above the tie flaring into a ragged frill of
			# loose corners, a stitched seam and a sewn-on patch (Art_Direction: cloth that responds to weight, lived-in and mended), a spill at its foot.
			var cord: Color = Color(0.5, 0.38, 0.22)
			_sph(parts, 0.105, Vector3(1.15, 0.72, 1.0), Vector3(0.0, -0.045, 0.0), color)
			_sph(parts, 0.07, Vector3(1.0, 0.75, 1.1), Vector3(0.045, -0.07, 0.03), _tone(color, 2, 0.05))
			_sph(parts, 0.06, Vector3(1.0, 0.85, 1.0), Vector3(-0.008, 0.02, -0.004), _tone(color, 5, 0.04))
			_cyl(parts, 0.02, 0.035, Vector3(-0.01, 0.068, 0.0), Vector3(0.0, 0.0, 0.12), color.darkened(0.06))
			_torus(parts, 0.023, 0.006, Vector3(-0.01, 0.07, 0.0), cord)
			_box_rot(parts, Vector3(0.006, 0.05, 0.006), Vector3(0.022, 0.05, 0.012), Vector3(0.0, 0.0, -0.5), cord)      # the cord's loose end
			for k in 6:
				var a: float = TAU * float(k) / 6.0 + 0.35 * float(k % 2)
				var lean: float = 0.55 + 0.2 * float(k % 3)
				var tall: float = 0.032 + 0.008 * float(k % 2)
				var reach: float = 0.016 + 0.5 * tall * sin(lean)
				_box_rot(parts, Vector3(0.026, tall, 0.005), Vector3(-0.01 + cos(a) * reach, 0.086 + 0.5 * tall * cos(lean), sin(a) * reach), Vector3(lean, PI * 0.5 - a, 0.0), _tone(color, k + 7, 0.1))
			for k in 5:
				_box_rot(parts, Vector3(0.012, 0.004, 0.003), Vector3(-0.118, -0.07 + 0.016 * float(k), 0.0), Vector3(0.0, 0.0, 0.5 * float(k % 2 * 2 - 1)), dark)
			_box_rot(parts, Vector3(0.045, 0.035, 0.006), Vector3(0.01, -0.04, -0.1), Vector3(0.25, 0.0, 0.08), _tone(color, 5, 0.2).darkened(0.12))
			# A little spill at the foot of the sack: seeds (a few warm grains) or, for pale flour, a flat dusting.
			if color.v > 0.85:
				_sph(parts, 0.05, Vector3(1.3, 0.06, 0.9), Vector3(0.12, -0.115, 0.04), color.lightened(0.1), true)
			else:
				for k in 8:
					var sa: float = TAU * float(k) * 0.381966
					var sr: float = 0.012 + 0.03 * sqrt(float(k) / 8.0)
					_sph(parts, 0.008, Vector3(1.5, 0.7, 1.0), Vector3(0.14 + cos(sa) * sr, -0.11, 0.06 + sin(sa) * sr), _tone(Color(0.62, 0.47, 0.24), k, 0.15), true)
		"bag":
			# Small carried bags lying on the ground (bits[0]: shoulder_bag, satchel, pouch, tool_roll, pack_frame, scabbard, bandolier; the colour is the leather, fibre or wood).
			var bk: String = str(bits[0]) if bits.size() > 0 else "satchel"
			var brass: Color = Color.html("#b08d57").srgb_to_linear()

			match bk:
				"shoulder_bag":
					# A soft plant-fibre bag with a flap, its strap lying in a loop around it.
					_sph(parts, 0.1, Vector3(1.2, 0.4, 1.0), Vector3(0.0, 0.0, 0.0), color)
					_box_rot(parts, Vector3(0.2, 0.012, 0.09), Vector3(0.0, 0.035, -0.04), Vector3(0.15, 0.0, 0.0), dark)
					_torus(parts, 0.16, 0.007, Vector3(0.0, -0.03, 0.0), dark.darkened(0.1))
				"satchel":
					# A flat leather satchel: body, a flap over the top with two strap-and-buckle closures, the shoulder strap in a loop.
					_box(parts, Vector3(0.26, 0.07, 0.19), Vector3(0.0, 0.0, 0.0), color)
					_box(parts, Vector3(0.265, 0.012, 0.12), Vector3(0.0, 0.04, -0.035), dark)

					for side in [-1.0, 1.0]:
						_box(parts, Vector3(0.02, 0.014, 0.07), Vector3(side * 0.07, 0.041, 0.04), dark.darkened(0.2))
						_box(parts, Vector3(0.026, 0.018, 0.016), Vector3(side * 0.07, 0.044, 0.065), brass)
						_metal(parts, 0.5, 0.7)

					_torus(parts, 0.17, 0.007, Vector3(0.0, -0.032, 0.0), dark.darkened(0.1))
				"pouch":
					# A small belt pouch: a round body, a flap with a toggle and the belt loop at the back.
					_sph(parts, 0.06, Vector3(1.0, 0.75, 0.75), Vector3(0.0, 0.0, 0.0), color)
					_sph(parts, 0.05, Vector3(1.1, 0.3, 0.8), Vector3(0.0, 0.03, -0.012), dark, true)
					_cyl(parts, 0.006, 0.025, Vector3(0.0, 0.036, 0.03), Vector3(0.0, 0.0, PI * 0.5), Color(0.75, 0.68, 0.55))
					_box(parts, Vector3(0.04, 0.05, 0.008), Vector3(0.0, 0.0, -0.045), dark.darkened(0.2))
				"tool_roll":
					# A rolled leather case tied with two thongs, the ends of small tools showing at one end.
					_cyl(parts, 0.04, 0.26, Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), color)

					for x in [-0.07, 0.07]:
						_cyl(parts, 0.042, 0.012, Vector3(x, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), dark)

					for t in 3:
						var tool_at: Vector3 = Vector3(0.145, -0.012 + 0.012 * float(t), 0.016 * float(t - 1))
						_cyl(parts, 0.006, 0.04, tool_at, Vector3(0.0, 0.0, PI * 0.5), Color(0.55, 0.4, 0.22) if t != 1 else Color(0.45, 0.46, 0.48))
				"pack_frame":
					# A wooden pack frame lying flat: two rails, three cross bars, two hide shoulder straps and a lashing cord.
					for side in [-1.0, 1.0]:
						_box(parts, Vector3(0.03, 0.03, 0.5), Vector3(side * 0.12, 0.0, 0.0), color)
						_box(parts, Vector3(0.03, 0.012, 0.22), Vector3(side * 0.06, 0.02, -0.02), Color(0.35, 0.22, 0.12))

					for z in [-0.2, 0.0, 0.2]:
						_box(parts, Vector3(0.27, 0.025, 0.03), Vector3(0.0, 0.002, z), color.darkened(0.08))

					_box_rot(parts, Vector3(0.006, 0.01, 0.5), Vector3(0.0, 0.018, 0.0), Vector3(0.0, 0.45, 0.0), Color(0.6, 0.5, 0.32))
				"scabbard":
					# A leather sword scabbard: a long tapering sheath, a throat at the mouth, a chape on the tip and two belt loops.
					_cyl_taper(parts, 0.022, 0.012, 0.5, Vector3(0.0, 0.0, 0.0), color)
					_cyl_taper(parts, 0.025, 0.024, 0.04, Vector3(-0.245, 0.0, 0.0), brass)
					_metal(parts, 0.5, 0.7)
					_cyl_taper(parts, 0.014, 0.006, 0.05, Vector3(0.265, 0.0, 0.0), brass)
					_metal(parts, 0.5, 0.7)

					for x in [-0.18, -0.1]:
						_box(parts, Vector3(0.018, 0.012, 0.06), Vector3(x, 0.02, 0.0), dark)
				"bandolier":
					# A leather strap lying in a loop, a buckle at one side and small loops and pouches along it.
					_torus(parts, 0.17, 0.012, Vector3(0.0, 0.0, 0.0), color)
					_box(parts, Vector3(0.03, 0.02, 0.03), Vector3(0.17, 0.004, 0.0), brass)
					_metal(parts, 0.5, 0.7)

					for k in 6:
						var ba: float = PI * 0.25 + PI * 1.5 * float(k) / 5.0
						_box_rot(parts, Vector3(0.04, 0.03, 0.03), Vector3(cos(ba) * 0.17, 0.008, sin(ba) * 0.17), Vector3(0.0, -ba, 0.0), dark if k % 2 == 0 else color.darkened(0.15))
				_:
					_box(parts, Vector3(0.2, 0.06, 0.15), Vector3(0.0, 0.0, 0.0), color)
		"tack":
			# Horse tack, harness and cart parts lying on the ground (bits[0] names the piece; a tier bit colours any metal; the colour is the leather, rope, wood or cloth).
			var tk: String = str(bits[0]) if bits.size() > 0 else "saddle"
			var fitting: Color = tier_metal(bits, Color(0.36, 0.36, 0.38))
			var strap: Color = Color(0.3, 0.18, 0.09)

			match tk:
				"halter":
					# A rope halter: the crown loop and the noseband ring, with the lead rope lying out from under the chin.
					_torus(parts, 0.1, 0.01, Vector3(0.0, 0.0, -0.04), color)
					_torus(parts, 0.06, 0.01, Vector3(0.0, 0.0, 0.1), color.darkened(0.06))
					_box_rot(parts, Vector3(0.02, 0.018, 0.32), Vector3(0.06, -0.004, 0.3), Vector3(0.0, 0.35, 0.0), color.darkened(0.1))
					_sph(parts, 0.018, Vector3.ONE, Vector3(0.0, 0.004, 0.16), dark, true)
				"bridle":
					# A leather bridle: headstall and browband, cheek straps down to an iron bit with rings, and the reins lying in a long loop.
					_torus(parts, 0.09, 0.008, Vector3(0.0, 0.0, -0.06), color)
					_box(parts, Vector3(0.16, 0.014, 0.018), Vector3(0.0, 0.004, -0.11), dark)

					for side in [-1.0, 1.0]:
						_box(parts, Vector3(0.016, 0.012, 0.12), Vector3(side * 0.08, 0.0, 0.06), color)
						_box(parts, Vector3(0.008, 0.01, 0.045), Vector3(side * 0.08, 0.0, 0.13), fitting)
						_metal(parts, 0.5, 0.7)
						_box_rot(parts, Vector3(0.014, 0.008, 0.3), Vector3(side * 0.05, -0.004, 0.28), Vector3(0.0, -side * 0.2, 0.0), dark)

					_cyl(parts, 0.006, 0.16, Vector3(0.0, 0.0, 0.13), Vector3(0.0, 0.0, PI * 0.5), fitting)
					_metal(parts, 0.5, 0.7)
					_box(parts, Vector3(0.05, 0.008, 0.014), Vector3(0.0, -0.004, 0.43), dark)
				"saddle", "travellers_saddle", "war_saddle":
					# A saddle on its wooden tree: a dished seat between a raised pommel and cantle, flaps down both sides, iron stirrups on their leathers lying beside it.
					# A traveller's saddle adds a rolled blanket strapped behind the cantle; a war saddle a tall cantle and pommel, each faced with an iron plate.
					# (3 Dec 2026 audit: the round seat and round pommel read as a sitting bird.) A saddle cloth under a flat dished seat, the pommel an arched
					# fork at the front and the cantle a curved board standing up at the back, both well above the seat.
					var tall: float = 2.0 if tk == "war_saddle" else 1.0
					_box(parts, Vector3(0.4, 0.012, 0.5), Vector3(0.0, -0.035, 0.0), Color(0.55, 0.42, 0.28))
					_box(parts, Vector3(0.24, 0.035, 0.36), Vector3(0.0, 0.0, 0.0), color)
					_box(parts, Vector3(0.18, 0.01, 0.24), Vector3(0.0, 0.021, 0.02), color.lightened(0.1))

					for side in [-1.0, 1.0]:
						_box_rot(parts, Vector3(0.03, 0.09 * tall, 0.04), Vector3(side * 0.065, 0.05 + 0.02 * tall, -0.16), Vector3(0.0, 0.0, side * 0.45), color.darkened(0.12))

					_box(parts, Vector3(0.1, 0.03, 0.04), Vector3(0.0, 0.08 + 0.04 * tall, -0.16), color.darkened(0.12))
					_box_rot(parts, Vector3(0.24, 0.08 * tall, 0.025), Vector3(0.0, 0.05 + 0.03 * tall, 0.18), Vector3(-0.35, 0.0, 0.0), color.darkened(0.08))

					for side in [-1.0, 1.0]:
						_box_rot(parts, Vector3(0.12, 0.012, 0.26), Vector3(side * 0.16, -0.02, 0.0), Vector3(0.0, 0.0, -side * 0.6), dark)
						_box(parts, Vector3(0.1, 0.006, 0.014), Vector3(side * 0.27, -0.05, 0.0), strap)
						_box(parts, Vector3(0.01, 0.006, 0.07), Vector3(side * 0.36, -0.055, 0.0), fitting)
						_metal(parts, 0.5, 0.7)
						_box_rot(parts, Vector3(0.05, 0.006, 0.008), Vector3(side * 0.34, -0.055, -0.032), Vector3(0.0, -side * 0.3, 0.0), fitting)
						_metal(parts, 0.5, 0.7)
						_box_rot(parts, Vector3(0.05, 0.006, 0.008), Vector3(side * 0.34, -0.055, 0.032), Vector3(0.0, side * 0.3, 0.0), fitting)
						_metal(parts, 0.5, 0.7)

					if tk == "travellers_saddle":
						_cyl(parts, 0.04, 0.3, Vector3(0.0, 0.09, 0.27), Vector3(0.0, 0.0, PI * 0.5), Color(0.42, 0.34, 0.24))
						_box(parts, Vector3(0.31, 0.012, 0.016), Vector3(0.0, 0.13, 0.27), strap)
					elif tk == "war_saddle":
						for plate in [Vector3(0.0, 0.14, -0.185), Vector3(0.0, 0.12, 0.205)]:   # on the front of the pommel fork and the back of the cantle board
							_box(parts, Vector3(0.12, 0.05, 0.012), plate, fitting)
							_metal(parts, 0.5, 0.7)
				"pack_saddle":
					# A sawbuck pack saddle: two crossed wooden bucks joined by side boards, on a thick pad.
					_box(parts, Vector3(0.34, 0.04, 0.4), Vector3(0.0, -0.04, 0.0), Color(0.5, 0.42, 0.3))

					for z in [-0.15, 0.15]:
						_box_rot(parts, Vector3(0.03, 0.2, 0.03), Vector3(0.0, 0.06, z - 0.016), Vector3(0.0, 0.0, -0.45), color)
						_box_rot(parts, Vector3(0.03, 0.2, 0.03), Vector3(0.0, 0.06, z + 0.016), Vector3(0.0, 0.0, 0.45), color)

					for side in [-1.0, 1.0]:
						_box_rot(parts, Vector3(0.012, 0.08, 0.42), Vector3(side * 0.12, 0.02, 0.0), Vector3(0.0, 0.0, side * 0.5), color.darkened(0.1))
				"saddlebags":
					# A matched pair of leather bags joined by a wide strap, each with a buckled flap.
					_box(parts, Vector3(0.16, 0.014, 0.08), Vector3(0.0, 0.0, 0.0), dark)

					for side in [-1.0, 1.0]:
						_box(parts, Vector3(0.18, 0.08, 0.2), Vector3(side * 0.17, 0.0, 0.0), color)
						_box(parts, Vector3(0.185, 0.012, 0.12), Vector3(side * 0.17, 0.045, -0.04), dark)
						_box(parts, Vector3(0.024, 0.016, 0.018), Vector3(side * 0.17, 0.05, 0.03), Color.html("#b08d57").srgb_to_linear())
						_metal(parts, 0.5, 0.7)
				"panniers":
					# Two woven side baskets slung from one carrying bar.
					_box(parts, Vector3(0.5, 0.02, 0.03), Vector3(0.0, 0.1, 0.0), Color(0.4, 0.28, 0.14))

					for side in [-1.0, 1.0]:
						_cyl(parts, 0.1, 0.16, Vector3(side * 0.16, 0.02, 0.0), Vector3.ZERO, color)
						_cyl(parts, 0.085, 0.15, Vector3(side * 0.16, 0.032, 0.0), Vector3.ZERO, dark)
				"lashings":
					# A coiled rope with a pair of straps lying across it.
					_torus(parts, 0.1, 0.014, Vector3(0.0, 0.0, 0.0), color)
					_torus(parts, 0.075, 0.014, Vector3(0.0, 0.012, 0.0), color.darkened(0.08))

					for side in [-1.0, 1.0]:
						_box_rot(parts, Vector3(0.03, 0.01, 0.3), Vector3(side * 0.05, 0.03, 0.0), Vector3(0.0, side * 0.2, 0.0), strap)
				"breastcollar", "collar", "double_harness":
					# Draught harness: a breastcollar band (light) or a thick padded collar with iron hames (heavy), the traces lying out behind; a double harness is two
					# breastcollars side by side on one pair of shared reins.
					var bands: int = 2 if tk == "double_harness" else 1

					for b in bands:
						var bx: float = (float(b) - 0.5 * float(bands - 1)) * 0.3

						if tk == "collar":
							_torus(parts, 0.12, 0.035, Vector3(bx, 0.0, -0.08), color)
							_box_rot(parts, Vector3(0.02, 0.02, 0.2), Vector3(bx + 0.13, 0.03, -0.08), Vector3(0.0, 0.0, 0.0), fitting)
							_metal(parts, 0.5, 0.7)
							_box_rot(parts, Vector3(0.02, 0.02, 0.2), Vector3(bx - 0.13, 0.03, -0.08), Vector3(0.0, 0.0, 0.0), fitting)
							_metal(parts, 0.5, 0.7)
						else:
							_box_rot(parts, Vector3(0.2, 0.014, 0.05), Vector3(bx, 0.0, -0.12), Vector3(0.0, 0.0, 0.0), color)
							_box(parts, Vector3(0.016, 0.012, 0.1), Vector3(bx, 0.0, -0.2), color.darkened(0.08))

						for side in [-1.0, 1.0]:
							_box(parts, Vector3(0.018, 0.01, 0.4), Vector3(bx + side * 0.09, -0.004, 0.105), dark)

					if tk == "double_harness":
						_box(parts, Vector3(0.012, 0.008, 0.46), Vector3(0.0, 0.006, 0.1), strap)
				"ox_yoke":
					# A wooden double ox yoke: a carved beam with two neck bows of bent wood under it and an iron ring in the middle for the pole.
					_box(parts, Vector3(0.9, 0.07, 0.08), Vector3(0.0, 0.1, 0.0), color)

					for x in [-0.25, 0.25]:
						_torus_v(parts, 0.09, 0.012, Vector3(x, 0.04, 0.0), color.darkened(0.15))

					_torus_v(parts, 0.03, 0.007, Vector3(0.0, 0.06, 0.05), fitting)
					_metal(parts, 0.5, 0.7)
				"horseshoes":
					# A set of four iron horseshoes, each a U of five short bars, laid out in a square.
					for h in 4:
						var at: Vector3 = Vector3((float(h % 2) - 0.5) * 0.13, 0.004 * float(h), (floorf(float(h) * 0.5) - 0.5) * 0.13)

						for k in 5:
							var ha: float = PI * (-0.15 + 1.3 * float(k) / 4.0)
							_box_rot(parts, Vector3(0.018, 0.01, 0.04), at + Vector3(cos(ha) * 0.045, 0.0, -sin(ha) * 0.05), Vector3(0.0, ha, 0.0), color)
							_metal(parts, 0.55, 0.7)
				"blanket":
					# A padded blanket folded on the ground: quilted panels with stitch lines and a darker border.
					_box(parts, Vector3(0.42, 0.04, 0.3), Vector3(0.0, 0.0, 0.0), color)
					_box(parts, Vector3(0.44, 0.03, 0.025), Vector3(0.0, 0.004, 0.15), dark)
					_box(parts, Vector3(0.44, 0.03, 0.025), Vector3(0.0, 0.004, -0.15), dark)

					for k in 3:
						_box(parts, Vector3(0.006, 0.042, 0.28), Vector3(-0.1 + 0.1 * float(k), 0.001, 0.0), color.darkened(0.15))
				"feedbag":
					# A canvas nosebag: a round bag, a leather bottom and the head strap in a loop over the top.
					_cyl(parts, 0.09, 0.18, Vector3(0.0, 0.03, 0.0), Vector3.ZERO, color)
					_cyl(parts, 0.092, 0.03, Vector3(0.0, -0.045, 0.0), Vector3.ZERO, strap)
					_torus_v(parts, 0.1, 0.008, Vector3(0.0, 0.2, 0.0), strap)
				"grooming":
					# A grooming kit laid out together: a stiff brush with its bristles, an oval curry comb and a hooked iron hoof pick.
					_box(parts, Vector3(0.16, 0.025, 0.06), Vector3(-0.04, 0.012, -0.06), color)
					_box(parts, Vector3(0.15, 0.025, 0.05), Vector3(-0.04, -0.012, -0.06), Color(0.2, 0.16, 0.12))
					_sph(parts, 0.06, Vector3(1.2, 0.3, 0.9), Vector3(0.05, 0.0, 0.06), color.darkened(0.1), true)
					_cyl(parts, 0.006, 0.12, Vector3(-0.06, 0.0, 0.07), Vector3(0.0, 0.0, PI * 0.5), color)
					_box_rot(parts, Vector3(0.03, 0.008, 0.006), Vector3(0.005, 0.0, 0.075), Vector3(0.0, 0.0, 0.6), fitting)
					_metal(parts, 0.5, 0.7)
				"barding":
					# Horse armour laid out: the body piece, a neck piece and the face plate (chanfron); padded is quilted cloth, mail and plate take their tier's colour,
					# plate in overlapping lames.
					var armour: Color = tier_metal(bits, color) if has_tier(bits) else color
					_box(parts, Vector3(0.44, 0.03, 0.32), Vector3(0.0, 0.0, 0.04), armour)

					if has_tier(bits):
						_metal(parts, 0.45 if bits.has("steel") else 0.6, 0.75)

					_box_rot(parts, Vector3(0.14, 0.03, 0.2), Vector3(0.0, 0.006, -0.2), Vector3(0.0, 0.0, 0.0), armour.darkened(0.08))

					if has_tier(bits):
						_metal(parts, 0.45 if bits.has("steel") else 0.6, 0.75)

					_box(parts, Vector3(0.07, 0.03, 0.18), Vector3(0.28, 0.01, -0.12), tier_metal(bits, color.darkened(0.15)))

					if has_tier(bits):
						_metal(parts, 0.45 if bits.has("steel") else 0.6, 0.75)

					for k in 4:
						_box(parts, Vector3(0.445, 0.034, 0.008), Vector3(0.0, 0.001, -0.08 + 0.08 * float(k)), armour.darkened(0.25))
				"wheel":
					# A spoked wooden cart wheel lying flat: the felloe rim, eight spokes and a round hub with its iron hub band.
					_torus(parts, 0.21, 0.025, Vector3(0.0, 0.0, 0.0), color)

					for k in 8:
						var sa: float = TAU * float(k) / 8.0
						_box_rot(parts, Vector3(0.16, 0.022, 0.02), Vector3(cos(sa) * 0.11, 0.0, sin(sa) * 0.11), Vector3(0.0, -sa, 0.0), color.darkened(0.06))

					_cyl(parts, 0.045, 0.08, Vector3(0.0, 0.0, 0.0), Vector3.ZERO, color.darkened(0.12))
					_cyl(parts, 0.047, 0.016, Vector3(0.0, 0.03, 0.0), Vector3.ZERO, fitting)
					_metal(parts, 0.55, 0.7)
				"board_wheel":
					# A reinforced wagon wheel lying flat: a solid disc of hardwood boards with dark joints, an iron tyre, cross battens and an iron hub.
					_cyl(parts, 0.22, 0.05, Vector3(0.0, 0.0, 0.0), Vector3.ZERO, color)

					for k in 2:
						_box(parts, Vector3(0.006, 0.052, 0.42), Vector3(-0.07 + 0.14 * float(k), 0.0, 0.0), color.darkened(0.3))

					_box(parts, Vector3(0.36, 0.06, 0.04), Vector3(0.0, 0.004, 0.0), color.darkened(0.1))
					_torus(parts, 0.225, 0.016, Vector3(0.0, 0.0, 0.0), fitting)
					_metal(parts, 0.55, 0.7)
					_cyl(parts, 0.05, 0.09, Vector3(0.0, 0.01, 0.0), Vector3.ZERO, fitting)
					_metal(parts, 0.55, 0.7)
				"axle":
					# A wooden axle beam, square in the middle and round at the arms, with iron arm bands and a linchpin through each end.
					_box(parts, Vector3(0.5, 0.06, 0.06), Vector3(0.0, 0.0, 0.0), color)

					for side in [-1.0, 1.0]:
						_cyl(parts, 0.025, 0.18, Vector3(side * 0.34, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), color.darkened(0.06))
						_cyl(parts, 0.028, 0.02, Vector3(side * 0.26, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), fitting)
						_metal(parts, 0.55, 0.7)
						_box(parts, Vector3(0.008, 0.07, 0.008), Vector3(side * 0.41, 0.0, 0.0), fitting)
						_metal(parts, 0.55, 0.7)
				_:
					_box(parts, Vector3(0.3, 0.08, 0.3), Vector3(0.0, 0.0, 0.0), color)
		"cookware":
			# Cooking gear lying on the ground (bits[0]: griddle, spit, grate, pan, cauldron, crane; a tier bit makes the metal its tier's colour).
			var ck: String = str(bits[0]) if bits.size() > 0 else "pan"
			var iron_c: Color = tier_metal(bits, color)
			var oak: Color = Color(0.45, 0.31, 0.17)

			match ck:
				"griddle":
					# A round flat fired-clay griddle with a low rim and two lug handles.
					_cyl(parts, 0.15, 0.02, Vector3(0.0, 0.0, 0.0), Vector3.ZERO, color)
					_torus(parts, 0.145, 0.008, Vector3(0.0, 0.012, 0.0), color.darkened(0.12))

					for side in [-1.0, 1.0]:
						_box(parts, Vector3(0.04, 0.018, 0.035), Vector3(side * 0.165, 0.0, 0.0), color.darkened(0.06))
				"spit":
					# A roasting spit: an iron rod with a crank handle and a pair of meat prongs, and the two forked uprights it turns on.
					_cyl(parts, 0.006, 0.7, Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), iron_c)
					_metal(parts, 0.55, 0.7)
					_box(parts, Vector3(0.008, 0.008, 0.07), Vector3(0.35, 0.0, 0.035), iron_c)
					_metal(parts, 0.55, 0.7)
					_box(parts, Vector3(0.03, 0.01, 0.01), Vector3(0.335, 0.0, 0.07), oak)

					for x in [-0.05, 0.05]:
						_box(parts, Vector3(0.006, 0.006, 0.05), Vector3(x, 0.0, 0.0), iron_c)
						_metal(parts, 0.55, 0.7)

					for side in [-1.0, 1.0]:
						_box(parts, Vector3(0.025, 0.02, 0.36), Vector3(side * 0.25, -0.01, 0.21), oak)
						_box_rot(parts, Vector3(0.012, 0.018, 0.06), Vector3(side * 0.25 + 0.012, -0.01, 0.02), Vector3(0.0, -0.4, 0.0), oak.darkened(0.1))
						_box_rot(parts, Vector3(0.012, 0.018, 0.06), Vector3(side * 0.25 - 0.012, -0.01, 0.02), Vector3(0.0, 0.4, 0.0), oak.darkened(0.1))
				"grate":
					# An iron grill grate: an oblong frame of flat bar, seven bars across it and four short legs.
					for side in [-1.0, 1.0]:
						_box(parts, Vector3(0.36, 0.012, 0.016), Vector3(0.0, 0.0, side * 0.12), iron_c)
						_metal(parts, 0.6, 0.7)
						_box(parts, Vector3(0.016, 0.012, 0.25), Vector3(side * 0.18, 0.0, 0.0), iron_c)
						_metal(parts, 0.6, 0.7)

					for k in 7:
						_box(parts, Vector3(0.008, 0.008, 0.24), Vector3(-0.135 + 0.045 * float(k), 0.002, 0.0), iron_c.darkened(0.1))
						_metal(parts, 0.6, 0.7)

					for k in 4:
						_box(parts, Vector3(0.012, 0.05, 0.012), Vector3((float(k % 2) - 0.5) * 0.36, -0.03, (floorf(float(k) * 0.5) - 0.5) * 0.24), iron_c)
						_metal(parts, 0.6, 0.7)
				"pan":
					# A wrought-iron frying pan: a shallow round pan with sloped sides and a long flat handle with a hanging hole.
					_frustum(parts, 0.1, 0.12, 0.035, Vector3(0.0, 0.0, 0.0), iron_c)
					_metal(parts, 0.55, 0.7)
					_cyl(parts, 0.1, 0.004, Vector3(0.0, 0.016, 0.0), Vector3.ZERO, iron_c.darkened(0.3))
					_metal(parts, 0.55, 0.7)
					_box(parts, Vector3(0.24, 0.01, 0.03), Vector3(0.23, 0.01, 0.0), iron_c)
					_metal(parts, 0.55, 0.7)
					_cyl(parts, 0.008, 0.012, Vector3(0.33, 0.012, 0.0), Vector3.ZERO, Color(0.08, 0.07, 0.06))
				"cauldron":
					# A cast-iron cauldron: a round belly, a thick everted rim, three short legs and an iron bail handle.
					_sph(parts, 0.13, Vector3(1.0, 0.85, 1.0), Vector3(0.0, 0.05, 0.0), iron_c, true)
					_metal(parts, 0.6, 0.7)
					_cyl(parts, 0.11, 0.022, Vector3(0.0, 0.15, 0.0), Vector3.ZERO, iron_c.darkened(0.1))
					_metal(parts, 0.6, 0.7)
					_cyl(parts, 0.09, 0.004, Vector3(0.0, 0.162, 0.0), Vector3.ZERO, Color(0.05, 0.05, 0.05))

					for k in 3:
						var la: float = TAU * float(k) / 3.0
						_box(parts, Vector3(0.02, 0.05, 0.02), Vector3(cos(la) * 0.08, -0.045, sin(la) * 0.08), iron_c)
						_metal(parts, 0.6, 0.7)

					_torus_v(parts, 0.105, 0.005, Vector3(0.0, 0.16, 0.0), iron_c.darkened(0.2))
					_metal(parts, 0.6, 0.7)
				"crane":
					# A fireplace crane: an upright iron pivot bar with its two wall pins, the swinging arm out from the top with a diagonal brace, and a pot hook at the end.
					_box(parts, Vector3(0.025, 0.025, 0.5), Vector3(0.0, 0.0, 0.0), iron_c)
					_metal(parts, 0.6, 0.7)
					_box(parts, Vector3(0.5, 0.025, 0.025), Vector3(0.25, 0.0, -0.24), iron_c)
					_metal(parts, 0.6, 0.7)
					_box_rot(parts, Vector3(0.42, 0.018, 0.018), Vector3(0.15, 0.0, -0.09), Vector3(0.0, 0.78, 0.0), iron_c.darkened(0.08))
					_metal(parts, 0.6, 0.7)

					for z in [-0.18, 0.18]:
						_box(parts, Vector3(0.06, 0.015, 0.015), Vector3(-0.03, 0.0, z), iron_c.darkened(0.15))
						_metal(parts, 0.6, 0.7)

					_torus(parts, 0.022, 0.005, Vector3(0.48, 0.0, -0.2), iron_c)
					_metal(parts, 0.6, 0.7)
				_:
					_box(parts, Vector3(0.25, 0.05, 0.25), Vector3(0.0, 0.0, 0.0), color)
		"bench_pack":
			# A work table packed for carrying (the item before it is placed; bits[0]: prep, leather, tailor): the tabletop with the legs bundled beside it, and the tools of its trade on top.
			# prep = a cutting board, rolling pin and knife; leather = a hide offcut, an awl and a round knife; tailor = a folded cloth, shears and a spool of thread.
			var tool_steel: Color = Color(0.55, 0.56, 0.58)
			var handle: Color = Color(0.3, 0.2, 0.11)
			_box(parts, Vector3(0.44, 0.03, 0.24), Vector3(0.0, 0.0, 0.0), color)

			for k in 4:
				_box(parts, Vector3(0.38, 0.03, 0.03), Vector3(0.0, -0.005 + 0.03 * floorf(float(k) * 0.5), 0.15 + 0.032 * float(k % 2)), color.darkened(0.08))

			match str(bits[0]) if bits.size() > 0 else "prep":
				"leather":
					_box_rot(parts, Vector3(0.18, 0.008, 0.13), Vector3(-0.08, 0.02, 0.0), Vector3(0.0, 0.2, 0.0), Color(0.5, 0.3, 0.16))
					_cyl(parts, 0.012, 0.07, Vector3(0.1, 0.028, -0.05), Vector3(0.0, 0.0, PI * 0.5), handle)
					_cyl(parts, 0.003, 0.05, Vector3(0.16, 0.028, -0.05), Vector3(0.0, 0.0, PI * 0.5), tool_steel)
					_metal(parts, 0.4, 0.8)
					_cyl(parts, 0.035, 0.004, Vector3(0.12, 0.02, 0.06), Vector3.ZERO, tool_steel)
					_metal(parts, 0.4, 0.8)
					_box(parts, Vector3(0.012, 0.014, 0.05), Vector3(0.12, 0.024, 0.11), handle)
				"tailor":
					_box(parts, Vector3(0.16, 0.024, 0.12), Vector3(-0.09, 0.027, 0.0), Color(0.42, 0.5, 0.62))
					_box(parts, Vector3(0.16, 0.004, 0.02), Vector3(-0.09, 0.04, 0.03), Color(0.36, 0.44, 0.56))

					for side in [-1.0, 1.0]:
						_box_rot(parts, Vector3(0.12, 0.006, 0.012), Vector3(0.1, 0.02, -0.04 + side * 0.008), Vector3(0.0, side * 0.12, 0.0), tool_steel)
						_metal(parts, 0.4, 0.8)

					_cyl(parts, 0.02, 0.04, Vector3(0.12, 0.035, 0.06), Vector3.ZERO, Color(0.9, 0.86, 0.76))
					_cyl(parts, 0.026, 0.006, Vector3(0.12, 0.016, 0.06), Vector3.ZERO, handle)
				_:
					_box(parts, Vector3(0.2, 0.014, 0.14), Vector3(-0.08, 0.022, 0.0), color.lightened(0.15))
					_cyl(parts, 0.016, 0.22, Vector3(0.1, 0.03, -0.05), Vector3(0.0, 0.0, PI * 0.5), color.lightened(0.2))
					_box(parts, Vector3(0.12, 0.006, 0.022), Vector3(0.1, 0.02, 0.06), tool_steel)
					_metal(parts, 0.4, 0.8)
					_box(parts, Vector3(0.06, 0.012, 0.018), Vector3(0.18, 0.02, 0.06), handle)
		"backpack":
			# A hide rucksack: tall rounded body, a flap over the top with a buckle, two side pockets, two shoulder straps, a bedroll on top.
			_sph(parts, 0.12, Vector3(1.0, 1.25, 0.7), Vector3(0.0, 0.0, 0.0), color)
			_sph(parts, 0.12, Vector3(1.05, 0.5, 0.78), Vector3(0.0, 0.1, 0.0), dark)
			_box(parts, Vector3(0.03, 0.04, 0.012), Vector3(0.0, 0.03, -0.1), Color(0.85, 0.75, 0.3))
			_sph(parts, 0.05, Vector3(0.8, 1.0, 0.8), Vector3(0.12, -0.05, 0.0), dark)
			_sph(parts, 0.05, Vector3(0.8, 1.0, 0.8), Vector3(-0.12, -0.05, 0.0), dark)
			_cyl(parts, 0.032, 0.22, Vector3(0.0, 0.2, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.35, 0.3, 0.22))   # bedroll
			_box(parts, Vector3(0.03, 0.22, 0.01), Vector3(0.05, 0.0, 0.085), dark)
			_box(parts, Vector3(0.03, 0.22, 0.01), Vector3(-0.05, 0.0, 0.085), dark)
		"fibre":
			# A hank of plant fibre: a fan of long fine strands, frayed at both ends, tied in the middle with a twist of cord.
			for k in 14:
				var spread: float = (float(k) - 6.5) * 0.007
				var bend: float = (float(k % 3) - 1.0) * 0.05
				_box_rot(parts, Vector3(0.34 + 0.02 * float(k % 4), 0.004, 0.006), Vector3(0.0, 0.004 * float(k % 5), spread), Vector3(0.0, bend, 0.0), color.lightened(0.07 * float(k % 3)) if k % 2 == 0 else color.darkened(0.08))
			_cyl(parts, 0.04, 0.02, Vector3.ZERO, Vector3(0.0, 0.0, PI * 0.5), Color(0.45, 0.36, 0.2))
		"heap":
			# A loose heap of dried grass (bedding): a low dome of overlapping straw clumps, darker in the hollows, with many short strands lying across it following its curve (crossed every way),
			# a few long stray ones at the edge and a couple of dry leaves; about 0.3 m across and 0.08 m high.
			var straw_dark: Color = color.darkened(0.3)

			for k in 11:
				var ha: float = TAU * float(k) * 0.381966
				var hr: float = 0.012 + 0.085 * sqrt(float(k) / 11.0)
				var lift: float = 0.045 * (1.0 - pow(hr / 0.14, 2.0))
				_sph(parts, 0.06 - 0.012 * (hr / 0.1), Vector3(1.4, 0.55, 1.2), Vector3(cos(ha) * hr, -0.055 + lift, sin(ha) * hr), _tone(straw_dark if k % 2 == 0 else color.darkened(0.12), k, 0.12))

			for k in 54:
				var sa: float = TAU * float(k) * 0.381966
				var sr: float = 0.15 * sqrt(float((k * 7) % 54) / 54.0)
				var sh: float = -0.045 + 0.05 * (1.0 - pow(sr / 0.15, 2.0))
				var tint: Color = color.lightened(0.15) if k % 4 != 3 else color.darkened(0.1)
				_box_rot(parts, Vector3(0.14 + 0.04 * float(k % 3), 0.004, 0.006), Vector3(cos(sa) * sr, sh + 0.006 * float(k % 3), sin(sa) * sr), Vector3(0.0, sa * 2.3, 0.18 * float((k % 3) - 1)), _tone(tint, k, 0.15))

			for k in 5:
				var la: float = TAU * float(k) / 5.0 + 0.4
				_box_rot(parts, Vector3(0.2, 0.003, 0.005), Vector3(cos(la) * 0.15, -0.045, sin(la) * 0.15), Vector3(0.0, la + 1.2, 0.0), _tone(color.lightened(0.15), k, 0.1))

			for k in 2:
				_box_rot(parts, Vector3(0.05, 0.004, 0.028), Vector3(0.05 * float(k * 2 - 1), 0.005, 0.03 * float(1 - k * 2)), Vector3(0.0, 0.8 + 2.0 * float(k), 0.2), Color(0.45, 0.33, 0.15))
		"mace":
			# A stone mace (ovoid macehead on a haft; refs: Fitzwilliam and Penn museum macehead records, Late Neolithic to Early Bronze Age): a wooden haft with a wrapped grip at the thin end and a pear-shaped
			# pecked stone head slid on at the thick end, wedged and bound under the head, the haft tip showing through the top; chips and a drilled-hole collar mark the stone.
			_cyl_taper(parts, 0.016, 0.022, 0.46, Vector3(-0.07, 0.0, 0.0), _tone(Color(0.4, 0.27, 0.13), 1, 0.08))

			for k in 5:
				_cyl(parts, 0.0185, 0.014, Vector3(-0.27 + 0.019 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.24, 0.14, 0.07) if k % 2 == 0 else Color(0.16, 0.09, 0.05))

			_sph(parts, 0.07, Vector3(1.05, 1.0, 1.0), Vector3(0.15, 0.0, 0.0), _tone(color, 2, 0.08))
			_sph(parts, 0.05, Vector3(1.0, 0.95, 0.95), Vector3(0.205, 0.0, 0.0), _tone(color, 4, 0.08))
			_sph(parts, 0.032, Vector3(0.8, 1.0, 1.0), Vector3(0.245, 0.0, 0.0), color.lightened(0.06))
			_cyl(parts, 0.027, 0.02, Vector3(0.08, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.2, 0.12, 0.06))   # the lashing under the head
			_cyl(parts, 0.016, 0.02, Vector3(0.275, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.62, 0.46, 0.26))   # the haft tip through the head
			_box_rot(parts, Vector3(0.03, 0.012, 0.025), Vector3(0.14, 0.05, 0.03), Vector3(0.0, 0.5, 0.3), color.lightened(0.25))
			_box_rot(parts, Vector3(0.025, 0.012, 0.02), Vector3(0.19, -0.03, -0.04), Vector3(0.0, -0.6, 0.2), color.darkened(0.25))
		"shield":
			# A wicker shield (ref: British Museum on the Enderby Iron Age shield, a hazel rim, a woven willow dome boss and a flat handle): a round woven board, its willow rods in
			# alternating pale and dark rings out from the boss, radial stakes under them, a heavy rim of split hazel and a woven dome boss in the middle. Lying flat, about 0.55 m across.
			var wicker: Color = color
			_cyl(parts, 0.27, 0.02, Vector3(0.0, -0.03, 0.0), Vector3.ZERO, wicker.darkened(0.25))

			for k in 8:
				_box_rot(parts, Vector3(0.53, 0.012, 0.014), Vector3(0.0, -0.018, 0.0), Vector3(0.0, PI * float(k) / 8.0, 0.0), _tone(wicker.darkened(0.35), k, 0.1))

			for k in 5:
				_torus(parts, 0.07 + 0.04 * float(k), 0.011, Vector3(0.0, -0.014, 0.0), wicker if k % 2 == 0 else wicker.lightened(0.15))

			_torus(parts, 0.268, 0.022, Vector3(0.0, -0.025, 0.0), Color(0.34, 0.22, 0.12))
			_sph(parts, 0.075, Vector3(1.0, 0.55, 1.0), Vector3(0.0, -0.012, 0.0), wicker.lightened(0.1))
			_torus(parts, 0.05, 0.008, Vector3(0.0, 0.0, 0.0), wicker.darkened(0.2))
			_torus(parts, 0.03, 0.007, Vector3(0.0, 0.008, 0.0), wicker.lightened(0.2))
		"helm":
			# A helmet or cap lying on its crown (refs: Bronze Age and Iron Age helmets, Roman Coolus and Montefortino bronze helms; medieval leather cap): a dome with a brim band; metal ones get a nasal bar,
			# cheek plates, a centre ridge and rivets (bits "metal"), leather ones soft side flaps and darker stitched seams.
			var metal_helm: bool = bits.has("metal")
			_sph(parts, 0.1, Vector3(1.0, 0.85, 1.08), Vector3(0.0, 0.0, 0.0), color)
			_cyl(parts, 0.108, 0.014, Vector3(0.0, -0.05, 0.0), Vector3.ZERO, dark)
			_box_rot(parts, Vector3(0.012, 0.014, 0.13), Vector3(0.0, 0.088, 0.0), Vector3.ZERO, light if metal_helm else dark)      # the ridge over the crown, shorter than the dome so it does not stick out

			if metal_helm:
				_box(parts, Vector3(0.016, 0.075, 0.01), Vector3(0.0, -0.01, -0.108), dark)
				_box_rot(parts, Vector3(0.012, 0.07, 0.06), Vector3(0.1, -0.03, 0.02), Vector3(0.0, 0.0, 0.25), dark)
				_box_rot(parts, Vector3(0.012, 0.07, 0.06), Vector3(-0.1, -0.03, 0.02), Vector3(0.0, 0.0, -0.25), dark)

				for k in 6:
					var ra: float = TAU * float(k) / 6.0
					_sph(parts, 0.007, Vector3.ONE, Vector3(cos(ra) * 0.108, -0.045, sin(ra) * 0.108), light, true)

				_metal(parts)
			else:
				_sph(parts, 0.04, Vector3(0.35, 1.0, 0.8), Vector3(0.105, -0.04, 0.0), dark)
				_sph(parts, 0.04, Vector3(0.35, 1.0, 0.8), Vector3(-0.105, -0.04, 0.0), dark)

				for k in 4:   # stitched seams running over the crown
					_box(parts, Vector3(0.004, 0.004, 0.17), Vector3((float(k) - 1.5) * 0.04, 0.045 - absf(float(k) - 1.5) * 0.02, 0.0), dark.lightened(0.15))
		"jerkin":
			# A body garment lying flat (leather jerkin, quilted gambeson, mail shirt, plate cuirass), seen from the front: a torso panel with a neck opening, shoulder pieces, a belt and the
			# material told in the surface: bits "leather" smooth with lacing, "padded" a diamond of quilting lines, "mail" rows of rings (alternating tone), "plate" a cuirass with faulds and straps,
			# "brigandine" dyed cloth studded with rivet rows.
			var kind: String = str(bits[0]) if bits.size() > 0 else "leather"
			if kind in ["mail", "plate"]:
				color = tier_metal(bits, color)                                                                   # a metal tier's own colour (TIER_METAL)
				dark = color.darkened(0.35)
				light = color.lightened(0.25)

			if kind == "plate":
				# A plate cuirass lying on its back (Lane A pictures 22 Nov: the old domed lump read as a sack): a long breastplate with a raised middle ridge, a rolled neck edge and
				# arm cut-outs, a skirt of three overlapping fauld lames below the waist, leather shoulder straps with buckles and a row of rivets. bits "half" adds pauldrons (half plate);
				# "full" adds pauldrons, vambraces laid beside it and tassets (a full harness).
				var plate_r: float = 0.45 if bits.has("steel") else 0.6
				_sph(parts, 0.15, Vector3(1.0, 0.3, 1.2), Vector3(0.0, 0.0, -0.02), color)
				_metal(parts, plate_r, 0.75)
				_box(parts, Vector3(0.014, 0.012, 0.3), Vector3(0.0, 0.044, -0.02), light)
				_metal(parts, plate_r, 0.75)
				_box(parts, Vector3(0.13, 0.03, 0.022), Vector3(0.0, 0.018, -0.19), light)
				_metal(parts, plate_r, 0.75)

				for side in [-1.0, 1.0]:
					_sph(parts, 0.04, Vector3(0.8, 0.5, 1.2), Vector3(side * 0.14, 0.012, -0.12), Color(0.06, 0.05, 0.045), true)        # the arm cut-out
					_box(parts, Vector3(0.025, 0.012, 0.1), Vector3(side * 0.06, 0.03, -0.2), Color(0.32, 0.19, 0.09))                    # shoulder strap
					_box(parts, Vector3(0.03, 0.016, 0.016), Vector3(side * 0.06, 0.034, -0.16), Color(0.55, 0.42, 0.22))

				for k in 3:
					_box(parts, Vector3(0.26 + 0.02 * float(k), 0.022, 0.045), Vector3(0.0, -0.004 * float(k), 0.17 + 0.035 * float(k)), color.darkened(0.06 * float(k)))
					_metal(parts, plate_r, 0.75)

				for k in 6:
					_box(parts, Vector3(0.01, 0.014, 0.01), Vector3(-0.1 + 0.04 * float(k), 0.034, 0.15), dark)

				if bits.has("half") or bits.has("full"):
					for side in [-1.0, 1.0]:
						_sph(parts, 0.07, Vector3(1.0, 0.45, 1.1), Vector3(side * 0.21, 0.004, -0.15), color.darkened(0.05), true)
						_metal(parts, plate_r, 0.75)

				if bits.has("full"):
					for side in [-1.0, 1.0]:
						_box_rot(parts, Vector3(0.04, 0.04, 0.24), Vector3(side * 0.3, 0.0, 0.06), Vector3(0.0, side * 0.12, 0.0), color.darkened(0.08))   # vambrace
						_metal(parts, plate_r, 0.75)
						_box(parts, Vector3(0.11, 0.02, 0.1), Vector3(side * 0.07, -0.01, 0.3), color.darkened(0.12))                                    # tasset
						_metal(parts, plate_r, 0.75)
			elif kind == "scale":
				# A scale shirt (Bronze - Scale shirt; Lane A sheets 3 Dec: the plain panel under scales read as a mat): a shirt shape lying flat, a leather
				# body narrowing to the waist, short sleeves flaring out at the shoulders and a dark neck opening, covered in rows of overlapping bright bronze
				# scales (plain, not the metal surface, which the bake draws dark), each row shifted half a scale, laced at the hem with a leather edge.
				var hide: Color = Color(0.36, 0.22, 0.12)
				var bronze: Color = Color(0.82, 0.58, 0.28)
				_box(parts, Vector3(0.26, 0.02, 0.32), Vector3(0.0, 0.0, 0.0), hide)
				for side in [-1.0, 1.0]:
					_box_rot(parts, Vector3(0.14, 0.02, 0.1), Vector3(side * 0.17, 0.0, -0.11), Vector3(0.0, side * 0.45, 0.0), hide)      # short sleeve
					for k in 2:
						_box_rot(parts, Vector3(0.04, 0.008, 0.05), Vector3(side * (0.15 + 0.045 * float(k)), 0.014, -0.1 - 0.02 * float(k)), Vector3(-0.2, side * 0.45, 0.0), _tone(bronze, k + 7, 0.1))
				_box(parts, Vector3(0.08, 0.026, 0.06), Vector3(0.0, 0.002, -0.15), Color(0.05, 0.04, 0.035))                            # the neck opening
				for rz in 7:
					var shift: float = 0.019 if rz % 2 == 1 else 0.0
					var row_w: int = 6 if rz < 5 else 5                                                                                       # the waist
					for rx in row_w:
						_box_rot(parts, Vector3(0.036, 0.008, 0.046), Vector3(-0.095 + 0.038 * float(rx) + shift + (0.019 if rz >= 5 else 0.0), 0.016 + 0.002 * float(rz), -0.11 + 0.038 * float(rz)), Vector3(-0.22, 0.0, 0.0), _tone(bronze, rx * 3 + rz * 5, 0.12))
				_box(parts, Vector3(0.27, 0.024, 0.02), Vector3(0.0, 0.004, 0.16), hide.darkened(0.2))                                    # the laced hem
			elif kind == "brigandine":
				# A brigandine (Lane A pictures 22 Nov: the plain padded panel read as a brick tile): a dark dyed cloth coat with small iron plates riveted inside, shown as rows of
				# rivet heads on the outside, a neck opening, shoulder pieces and a belt.
				_box(parts, Vector3(0.3, 0.03, 0.34), Vector3(0.0, 0.0, 0.0), color)
				_box(parts, Vector3(0.1, 0.036, 0.08), Vector3(0.0, 0.0, -0.17), Color(0.05, 0.04, 0.035))

				for side in [-1.0, 1.0]:
					_box(parts, Vector3(0.09, 0.03, 0.1), Vector3(side * 0.16, 0.0, -0.13), color.darkened(0.08))

				_box(parts, Vector3(0.31, 0.034, 0.03), Vector3(0.0, 0.002, 0.11), Color(0.2, 0.12, 0.06))

				for rz in 5:
					for rx in 5:
						_box(parts, Vector3(0.012, 0.04, 0.012), Vector3(-0.1 + 0.05 * float(rx), 0.002, -0.1 + 0.045 * float(rz)), Color(0.55, 0.56, 0.58))
						_metal(parts, 0.5, 0.8)
			else:
				_box(parts, Vector3(0.3, 0.03, 0.34), Vector3(0.0, 0.0, 0.0), color)
				_box(parts, Vector3(0.1, 0.036, 0.1), Vector3(0.0, 0.0, -0.17), dark)
				_box_rot(parts, Vector3(0.09, 0.03, 0.12), Vector3(0.16, 0.0, -0.13), Vector3(0.0, 0.0, 0.0), color.darkened(0.08))
				_box_rot(parts, Vector3(0.09, 0.03, 0.12), Vector3(-0.16, 0.0, -0.13), Vector3(0.0, 0.0, 0.0), color.darkened(0.08))
				_box(parts, Vector3(0.31, 0.034, 0.03), Vector3(0.0, 0.002, 0.08), dark.lightened(0.05))

				if kind == "padded":
					for k in 5:
						_box_rot(parts, Vector3(0.005, 0.034, 0.36), Vector3(-0.12 + 0.06 * float(k), 0.001, 0.0), Vector3(0.0, 0.5, 0.0), color.darkened(0.25))
						_box_rot(parts, Vector3(0.005, 0.034, 0.36), Vector3(-0.12 + 0.06 * float(k), 0.001, 0.0), Vector3(0.0, -0.5, 0.0), color.darkened(0.25))
				elif kind == "mail":
					for rz in 10:   # rows of small rings, every other row shifted half a ring, tone varying ring by ring: it reads as mail and not as a chequerboard
						for rx in 9:
							var shift: float = 0.0165 if rz % 2 == 1 else 0.0
							_box(parts, Vector3(0.026, 0.034, 0.024), Vector3(-0.134 + 0.033 * float(rx) + shift, 0.002, -0.14 + 0.031 * float(rz)), _tone(color, rx * 3 + rz * 5, 0.16))

					_metal(parts)
				else:
					for k in 4:
						_box(parts, Vector3(0.02, 0.036, 0.004), Vector3(0.0, 0.002, -0.14 + 0.025 * float(k)), dark)
		"sword":
			# A straight sword lying flat (refs: Bronze Age leaf-bladed swords, Roman gladius, medieval arming sword): a long flat blade with a central fuller groove and a pointed tip, a crossguard, a wrapped grip and a round pommel.
			# A metal tier in bits takes its TIER_METAL colour. bits "curved" (a scimitar, ref: Ottoman kilij and Persian shamshir): the blade sweeps back in six segments to a point;
			# bits "thin" (a rapier, ref: 16th-century rapier): a narrow blade with a ring guard round the grip.
			color = tier_metal(bits, color)
			dark = color.darkened(0.35)
			var blade_w: float = 0.022 if bits.has("thin") else 0.046
			if bits.has("curved"):
				var at: Vector3 = Vector3(-0.045, 0.0, 0.0)
				for k in range(7):                                                                                   # each segment 7 cm, turning 0.07 rad further back than the last
					var bend: float = 0.07 * float(k)
					var along: Vector3 = Vector3(cos(bend), 0.0, -sin(bend))
					_box_rot(parts, Vector3(0.075, 0.008, blade_w * (1.0 - 0.11 * float(k))), at + along * 0.035, Vector3(0.0, bend, 0.0), color)
					_metal(parts)
					at += along * 0.07
				var tip: Vector3 = Vector3(cos(0.49), 0.0, -sin(0.49))                                           # a short point past the last segment, turned on the same curve
				_box_rot(parts, Vector3(0.05, 0.008, blade_w * 0.12), at + tip * 0.02, Vector3(0.0, 0.49, 0.0), color.lightened(0.1))   # narrow to a sliver: the point
				_metal(parts)
			else:
				_box(parts, Vector3(0.36, 0.008, blade_w), Vector3(0.13, 0.0, 0.0), color)
				_metal(parts)
				# The tip: two pieces, each turned in toward the blade's middle so their far ends meet in one point (Lane A pictures 22 Nov: the old turn splayed them into a fish-tail).
				# The turn scales with the blade's width so a narrow rapier blade tapers as gently as a broad one; each piece starts at its edge of the blade and crosses the middle.
				var taper: float = blade_w * 4.0
				_box_rot(parts, Vector3(0.09, 0.008, blade_w * 0.4), Vector3(0.35, 0.0, blade_w * 0.1), Vector3(0.0, taper, 0.0), color)
				_metal(parts)
				_box_rot(parts, Vector3(0.09, 0.008, blade_w * 0.4), Vector3(0.35, 0.0, -blade_w * 0.1), Vector3(0.0, -taper, 0.0), color)
				_metal(parts)
				_box(parts, Vector3(0.34, 0.01, blade_w * 0.22), Vector3(0.13, 0.001, 0.0), dark)
				_metal(parts)
			if bits.has("thin"):
				_torus(parts, 0.035, 0.004, Vector3(-0.07, 0.0, 0.0), dark)                                      # the ring guard
			var great: bool = bits.has("great")   # a greatsword (3 Dec 2026 audit: drawn as the shortsword): a wide crossguard and a long two-hand grip
			_box(parts, Vector3(0.022, 0.016, 0.22 if great else 0.14), Vector3(-0.055, 0.0, 0.0), dark)

			for k in (7 if great else 4):
				_cyl(parts, 0.014, 0.022, Vector3(-0.1 - 0.024 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.25, 0.15, 0.08) if k % 2 == 0 else Color(0.15, 0.09, 0.05))

			_sph(parts, 0.026 if great else 0.022, Vector3.ONE, Vector3(-0.282 if great else -0.21, 0.0, 0.0), dark)
		"flanged_mace":
			# A metal mace (refs: Bronze Age flanged maces, medieval flanged mace): a haft with a wrapped grip and a head of six radial flanges round a central core, a spike on the end.
			color = tier_metal(bits, color)
			dark = color.darkened(0.35)
			_cyl_taper(parts, 0.016, 0.02, 0.4, Vector3(-0.05, 0.0, 0.0), Color(0.42, 0.28, 0.14))

			for k in 4:
				_cyl(parts, 0.0185, 0.012, Vector3(-0.2 + 0.02 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.2, 0.12, 0.06))

			_cyl(parts, 0.03, 0.08, Vector3(0.19, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), dark)

			for k in 6:
				_box_rot(parts, Vector3(0.08, 0.07, 0.01), Vector3(0.19, sin(float(k) * PI / 3.0) * 0.03, cos(float(k) * PI / 3.0) * 0.03), Vector3(float(k) * PI / 3.0, 0.0, 0.0), color)

			_cone(parts, 0.022, 0.07, Vector3(0.26, 0.0, 0.0), color)
			_metal(parts)
		"metal_shield":
			# A round metal shield lying flat (refs: Bronze Age round bronze shields, Iron Age bossed shields): a thin disc with a raised rolled rim, a domed central boss, a ring of rivets and two crossed ribs.
			color = tier_metal(bits, color)
			dark = color.darkened(0.35)
			_cyl(parts, 0.25, 0.012, Vector3(0.0, -0.03, 0.0), Vector3.ZERO, color)
			_torus(parts, 0.246, 0.012, Vector3(0.0, -0.026, 0.0), color.lightened(0.1))
			_torus(parts, 0.16, 0.007, Vector3(0.0, -0.022, 0.0), color.darkened(0.12))
			if bits.has("buckler"):   # a buckler (3 Dec 2026 audit: drawn as the shield): a big round boss and nothing else on the face
				_sph(parts, 0.12, Vector3(1.0, 0.7, 1.0), Vector3(0.0, -0.01, 0.0), color.lightened(0.15))
				_metal(parts)
				return _combine(parts, size)

			_sph(parts, 0.07, Vector3(1.0, 0.6, 1.0), Vector3(0.0, -0.015, 0.0), color.lightened(0.15))

			for k in 8:
				var ra: float = TAU * float(k) / 8.0
				_sph(parts, 0.008, Vector3.ONE, Vector3(cos(ra) * 0.2, -0.022, sin(ra) * 0.2), dark, true)

			_box(parts, Vector3(0.46, 0.006, 0.02), Vector3(0.0, -0.022, 0.0), color.darkened(0.1))
			_box(parts, Vector3(0.02, 0.006, 0.46), Vector3(0.0, -0.022, 0.0), color.darkened(0.1))
			_metal(parts)
		"plank_shield":
			# A plank shield lying flat (ref: Viking and Anglo-Saxon round shields): five boards edge to edge cut to a circle, two iron bands across, an iron boss, and a leather-bound edge.
			for k in 5:
				var px: float = (float(k) - 2.0) * 0.1
				var chord: float = 2.0 * sqrt(maxf(0.25 * 0.25 - px * px, 0.0001))
				_box(parts, Vector3(0.096, 0.016, chord), Vector3(px, -0.03, 0.0), _tone(color, k, 0.1))

			_box(parts, Vector3(0.5, 0.02, 0.03), Vector3(0.0, -0.02, 0.12), Color(0.12, 0.12, 0.13))
			_box(parts, Vector3(0.5, 0.02, 0.03), Vector3(0.0, -0.02, -0.12), Color(0.12, 0.12, 0.13))
			_torus(parts, 0.248, 0.01, Vector3(0.0, -0.03, 0.0), Color(0.3, 0.19, 0.1))
			_sph(parts, 0.065, Vector3(1.0, 0.6, 1.0), Vector3(0.0, -0.012, 0.0), Color(0.22, 0.22, 0.24))
			_metal(parts)
		"sheaf":
			# A bundle of cereal or flax stalks (refs: harvested wheat sheaves, barley with its nodding awned ears, retted flax bundles; round 3 idea: the stalk bends over under the heavy ear): a dozen long
			# stalks lying together, tied with a twist of cord, a few narrow green-brown leaf blades at the foot; the upper stalk bends down at the ear (wheat a little, barley a lot) and the plump ear
			# hangs at its end; barley ears carry a brush of long awns; flax is pale bare stems ending in round capsules and a few blue petals.
			var kind: String = str(bits[0]) if bits.size() > 0 else "wheat"
			var stalk: Color = color.darkened(0.12) if kind != "flax" else color.lightened(0.08)
			var bend: float = {"wheat": 0.25, "barley": 0.55, "rye": 0.35, "oats": 0.3}.get(kind, 0.0)

			for k in 13:
				var ca: float = TAU * float(k) / 13.0
				var cr: float = 0.022 * (0.4 + 0.3 * float(k % 3))
				var cy: float = sin(ca) * cr
				var cz: float = cos(ca) * cr
				var low_len: float = 0.3 + 0.015 * float(k % 3)
				_cyl(parts, 0.005, low_len, Vector3(low_len * 0.5 - 0.18, cy, cz), Vector3(0.0, 0.0, PI * 0.5), _tone(stalk, k, 0.1))
				var tip_x: float = low_len - 0.18
				var up_len: float = 0.1 if kind != "flax" else 0.05
				var ux: float = tip_x + cos(bend) * up_len * 0.5
				var uy: float = cy * 2.4 - sin(bend) * up_len * 0.5
				_cyl(parts, 0.0042, up_len, Vector3(ux, uy, cz * 2.4), Vector3(0.0, 0.0, PI * 0.5 - bend), _tone(stalk, k, 0.1))
				var ex: float = tip_x + cos(bend) * up_len
				var ey: float = cy * 2.4 - sin(bend) * up_len

				if kind == "flax":
					_sph(parts, 0.009, Vector3.ONE, Vector3(ex, ey, cz * 2.4), Color(0.62, 0.5, 0.28), true)
					if k % 4 == 0:
						_sph(parts, 0.008, Vector3(0.4, 1.0, 1.0), Vector3(ex + 0.012, ey + 0.008, cz * 2.4), Color(0.4, 0.55, 0.92), true)
				else:
					if kind == "oats":   # an open panicle: thin branchlets each hanging a small oval grain
						for g in 4:
							var ga: float = TAU * float(g) / 4.0
							_box_rot(parts, Vector3(0.03, 0.002, 0.002), Vector3(ex + 0.012, ey + sin(ga) * 0.014, cz * 2.4 + cos(ga) * 0.014), Vector3(0.0, ga, 0.0), color.darkened(0.1))
							_sph(parts, 0.009, Vector3(1.0, 1.6, 1.0), Vector3(ex + 0.02, ey - 0.014 + sin(ga) * 0.014, cz * 2.4 + cos(ga) * 0.018), _tone(color, k + g, 0.1), true)
					else:
						_sph(parts, 0.016, Vector3(2.8 if kind != "rye" else 3.2, 0.85 if kind != "rye" else 0.6, 0.85 if kind != "rye" else 0.6), Vector3(ex + 0.025, ey - sin(bend) * 0.03, cz * 2.4), _tone(color, k * 2, 0.1), true)

					if kind == "barley" or kind == "rye":
						for a in 3:
							_box_rot(parts, Vector3(0.09, 0.0025, 0.0025), Vector3(ex + 0.085, ey - sin(bend) * 0.07 + 0.002 * float(a - 1), cz * 2.4 + 0.006 * float(a - 1)), Vector3(0.0, 0.12 * float(a - 1), -bend + 0.08 * float(a - 1)), color.lightened(0.2))

			for k in 3:   # leaf blades at the foot
				_box_rot(parts, Vector3(0.2, 0.002, 0.014), Vector3(-0.1, 0.01 * float(k - 1), 0.025 * float(k - 1)), Vector3(0.0, 0.1 * float(k - 1), 0.0), Color(0.5, 0.55, 0.28))

			_cyl(parts, 0.032, 0.012, Vector3(-0.05, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.5, 0.38, 0.2))
		"carrot":
			# A carrot (ref: garden carrots): a long orange taproot with faint ridge rings tapering to a thin tip, a fat crown at the top and a tuft of feathery green leaves.
			_cone(parts, 0.04, 0.22, Vector3(0.02, 0.0, 0.0), color)

			for k in 4:
				_cyl(parts, 0.04 * (1.0 - (-0.04 + 0.045 * float(k) + 0.09) / 0.22) + 0.0015, 0.0035, Vector3(-0.04 + 0.045 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), color.darkened(0.12))

			_sph(parts, 0.04, Vector3(0.6, 1.0, 1.0), Vector3(-0.092, 0.0, 0.0), color.lightened(0.05))

			for k in 5:
				var la: float = TAU * float(k) / 5.0
				_box_rot(parts, Vector3(0.14, 0.004, 0.016), Vector3(-0.17, sin(la) * 0.02, cos(la) * 0.02), Vector3(la, 0.15, 0.0), Color(0.3, 0.55, 0.2) if k % 2 == 0 else Color(0.22, 0.45, 0.15))
		"turnip":
			# A turnip (ref: garden purple-top turnips): a round white bulb with a purple flush over the top shoulder, a thin tap root and the cut stumps of the leaf stalks.
			_sph(parts, 0.055, Vector3(1.0, 0.9, 1.0), Vector3(0.0, 0.0, 0.0), color)
			_sph(parts, 0.054, Vector3(1.0, 0.5, 1.0), Vector3(0.0, 0.022, 0.0), Color(0.55, 0.3, 0.55))
			_cone(parts, 0.012, 0.05, Vector3(0.0, -0.075, 0.0), color.darkened(0.1))

			for k in 4:
				var ta: float = TAU * float(k) / 4.0 + 0.4
				_cyl(parts, 0.006, 0.05, Vector3(cos(ta) * 0.015, 0.075, sin(ta) * 0.015), Vector3(sin(ta) * 0.25, 0.0, cos(ta) * 0.25), Color(0.35, 0.55, 0.25))
		"potato":
			# Potatoes (ref: garden potatoes): four uneven, lumpy, flattened tubers of different sizes lying together, each with a few dark eyes and a knob.
			for k in 4:
				var pa: float = TAU * float(k) / 4.0 + 0.3
				var at: Vector3 = Vector3(cos(pa) * 0.05, -0.028 + 0.012 * float(k % 2), sin(pa) * 0.05)
				_sph(parts, 0.05 - 0.008 * float(k % 3), Vector3(1.25 - 0.15 * float(k % 2), 0.8, 0.95 + 0.1 * float(k % 3)), at, _tone(color, k, 0.14))
				_sph(parts, 0.022, Vector3(1.0, 0.7, 1.0), at + Vector3(0.03, 0.004, -0.02 + 0.01 * float(k)), _tone(color, k + 5, 0.14))
				_sph(parts, 0.008, Vector3(1.0, 0.6, 1.0), at + Vector3(-0.01, 0.022, 0.012), color.darkened(0.45), true)
				_sph(parts, 0.007, Vector3(1.0, 0.6, 1.0), at + Vector3(0.02, 0.02, -0.014), color.darkened(0.45), true)
		"seedpile":
			# A small heap of seed grains beside a closed cloth pouch (refs: seed packets and handfuls of grain): about 30 tiny grains in the item colour, a little tone variation; wheat and barley
			# grains elongated, turnip and flax round.
			for k in 30:
				var ga: float = TAU * float(k) * 0.381966
				var gr: float = 0.07 * sqrt(float(k) / 30.0)
				var gh: float = -0.05 + 0.03 * (1.0 - pow(gr / 0.07, 2.0))
				_sph(parts, 0.008, Vector3(1.7, 0.8, 0.8) if bits.has("long") else Vector3(1.0, 0.9, 1.0), Vector3(cos(ga) * gr, gh, sin(ga) * gr), _tone(color, k, 0.14), true)

			_sph(parts, 0.04, Vector3(1.0, 1.1, 1.0), Vector3(0.1, -0.02, -0.04), Color(0.72, 0.64, 0.45))
			_sph(parts, 0.022, Vector3(1.2, 0.5, 1.2), Vector3(0.1, 0.02, -0.04), Color(0.72, 0.64, 0.45).lightened(0.1))
			_cyl(parts, 0.015, 0.01, Vector3(0.1, 0.012, -0.04), Vector3.ZERO, Color(0.4, 0.3, 0.18))
		"cabbage":
			# A cabbage (ref: garden green cabbages): a tight round head of pale green, wrapped by four larger darker outer leaves that fold up round it, veins lighter.
			for k in 4:
				var la: float = TAU * float(k) / 4.0 + 0.4
				_sph(parts, 0.07, Vector3(1.0, 0.4, 0.85), Vector3(cos(la) * 0.045, -0.035, sin(la) * 0.045), color.darkened(0.2))

			_sph(parts, 0.06, Vector3(1.0, 0.95, 1.0), Vector3(0.0, -0.01, 0.0), color)
			_sph(parts, 0.04, Vector3(1.0, 0.8, 1.0), Vector3(0.0, 0.025, 0.0), color.lightened(0.15))

			for k in 4:
				_box(parts, Vector3(0.002, 0.003, 0.07), Vector3(cos(TAU * float(k) / 4.0 + 0.4) * 0.065, -0.02, sin(TAU * float(k) / 4.0 + 0.4) * 0.065), color.lightened(0.3))
		"onion":
			# An onion (ref: garden brown onions): a papery brown bulb, flattened, with a drawn-out dry tip and a tuft of white roots below; a second smaller bulb beside it.
			_sph(parts, 0.045, Vector3(1.0, 0.85, 1.0), Vector3(0.0, -0.02, 0.0), color)
			_cone(parts, 0.012, 0.045, Vector3(0.0, 0.03, 0.0), color.darkened(0.15))
			_sph(parts, 0.032, Vector3(1.0, 0.85, 1.0), Vector3(0.07, -0.03, 0.03), color.lightened(0.05))

			for k in 5:
				_box(parts, Vector3(0.002, 0.02, 0.002), Vector3(0.012 * float(k - 2), -0.058, 0.0), Color(0.9, 0.88, 0.8))
		"peas":
			# Peas (ref: garden pea pods): three plump green pods each a gently curved chain of seed bulges with a darker seam, a curly tendril, and a few loose round peas.
			for k in 3:
				for n in 5:
					_sph(parts, 0.016, Vector3(1.5, 0.9, 1.0), Vector3(-0.08 + 0.04 * float(n), -0.04 + 0.002 * float(n), -0.035 + 0.035 * float(k) + 0.006 * sin(float(n) * 0.9)), _tone(color, k * 5 + n, 0.08), true)

				_box(parts, Vector3(0.2, 0.003, 0.003), Vector3(0.0, -0.025, -0.035 + 0.035 * float(k)), color.darkened(0.25))

			for k in 3:
				_sph(parts, 0.011, Vector3.ONE, Vector3(0.1, -0.05, -0.05 + 0.04 * float(k)), color.lightened(0.1), true)
		"beet":
			# A beetroot (ref: garden beets): a deep red round root with a thin tap root and cut leaf stalks with red veins and a dark green leaf or two.
			_sph(parts, 0.05, Vector3(1.0, 0.9, 1.0), Vector3(0.0, -0.01, 0.0), color)
			_cone(parts, 0.01, 0.06, Vector3(0.0, -0.075, 0.0), color.darkened(0.25))

			for k in 3:
				var ba: float = TAU * float(k) / 3.0
				_cyl(parts, 0.006, 0.07, Vector3(cos(ba) * 0.012, 0.06, sin(ba) * 0.012), Vector3(sin(ba) * 0.3, 0.0, cos(ba) * 0.3), Color(0.55, 0.12, 0.18))
				_sph(parts, 0.03, Vector3(1.0, 0.25, 1.4), Vector3(cos(ba) * 0.035, 0.1, sin(ba) * 0.035), Color(0.2, 0.4, 0.15))
		"antler":
			# A shed deer antler (refs: red and fallow deer antlers): a thick burr at the base, a long beam curving back with four tines rising off it, tips paler, the base dark and rough.
			_sph(parts, 0.03, Vector3(1.0, 0.8, 1.0), Vector3(-0.16, 0.0, 0.0), color.darkened(0.3))
			_cyl_taper(parts, 0.024, 0.01, 0.34, Vector3(0.0, 0.0, 0.0), color)

			for k in 4:   # four tines, alternating sides, each leaning forward and out so they show from above
				var side: float = 1.0 if k % 2 == 0 else -1.0
				_cyl(parts, 0.011 - 0.0015 * float(k), 0.09 + 0.012 * float(k % 2), Vector3(-0.1 + 0.07 * float(k) + 0.015, 0.0, side * 0.04), Vector3(side * 1.25, 0.0, -0.35), color.lightened(0.1 * float(k) / 3.0))
		"tusk":
			# A curved ivory tusk (refs: boar and walrus tusks): a thick root end tapering round an arc to a sharp point, cream with a darker stain at the root.
			for k in 14:
				var ta: float = 0.1 * float(k)
				_sph(parts, 0.03 - 0.0018 * float(k), Vector3(1.3, 1.0, 1.0), Vector3(sin(ta) * 0.2 - 0.1, 0.0, (1.0 - cos(ta)) * 0.2 - 0.06), color if k > 2 else color.darkened(0.2))
		"claw":
			# A claw (bear or lynx): a hooked, tapering horn of dark brown, a pale root where it joined the toe.
			for k in 11:
				var ca: float = 0.14 * float(k)
				_sph(parts, 0.03 - 0.0024 * float(k), Vector3(1.3, 1.0, 1.0), Vector3(sin(ca) * 0.14 - 0.07, 0.0, (1.0 - cos(ca)) * 0.14), color)

			_sph(parts, 0.036, Vector3(1.0, 0.8, 1.0), Vector3(-0.08, 0.0, 0.0), Color(0.7, 0.62, 0.5))
		"quill":
			# A flight quill (refs: goose and eagle flight feathers): a pale hollow shaft with a long vane on each side, ragged at the edge, a dark tip on one vane.
			_cyl(parts, 0.004, 0.34, Vector3.ZERO, Vector3(0.0, 0.0, PI * 0.5), Color(0.92, 0.88, 0.76))

			for side in [-1.0, 1.0]:
				_box_rot(parts, Vector3(0.28, 0.002, 0.03), Vector3(0.03, 0.0, side * 0.02), Vector3(0.0, side * 0.08, 0.0), color)
				_box_rot(parts, Vector3(0.08, 0.002, 0.026), Vector3(0.16, 0.0, side * 0.018), Vector3(0.0, side * 0.2, 0.0), color.darkened(0.45))
		"egg":
			# Eggs (refs: hen and gull eggs): two smooth ovals, one pale with a few brown speckles; bits "boiled": a boiled egg cut in half: a white oval with a yellow yolk showing.
			if bits.has("boiled"):
				_sph(parts, 0.045, Vector3(1.2, 0.35, 1.0), Vector3(0.0, -0.03, 0.0), color)
				_sph(parts, 0.022, Vector3(1.0, 0.4, 1.0), Vector3(0.0, -0.016, 0.0), Color(0.95, 0.75, 0.15))
				_sph(parts, 0.04, Vector3(1.1, 0.5, 0.9), Vector3(0.09, -0.03, 0.02), color.darkened(0.04))
			else:
				_sph(parts, 0.04, Vector3(1.0, 1.28, 1.0), Vector3(0.0, -0.01, 0.0), color)
				_sph(parts, 0.036, Vector3(1.0, 1.28, 1.0), Vector3(0.07, -0.014, 0.03), color.darkened(0.06))

				for k in 5:
					_sph(parts, 0.004, Vector3.ONE, Vector3(0.012 * float(k - 2), 0.025, 0.036 - 0.008 * float(k % 2)), Color(0.45, 0.3, 0.18), true)
		"shellfish":
			# Shellfish (refs: blue mussels): two closed shells, dark blue-black with pale growth lines; bits "steamed": the shells fall open showing orange meat.
			for k in 2:
				var open: bool = bits.has("steamed")
				_sph(parts, 0.04, Vector3(1.5, 0.55, 1.0), Vector3(0.0, -0.03, -0.035 + 0.07 * float(k)), color, true)
				_sph(parts, 0.04, Vector3(1.4, 0.5, 0.9), Vector3(0.0, -0.025 + (0.025 if open else 0.0), -0.035 + 0.07 * float(k) + (0.035 if open else 0.0)), color.darkened(0.15), true)

				if open:
					_sph(parts, 0.028, Vector3(1.3, 0.5, 0.8), Vector3(0.0, -0.034, -0.035 + 0.07 * float(k) + 0.012), Color(0.95, 0.62, 0.25), true)

				for r in 3:
					_box(parts, Vector3(0.05 - 0.01 * float(r), 0.002, 0.003), Vector3(0.0, -0.005, -0.035 + 0.07 * float(k) - 0.01 + 0.01 * float(r)), color.lightened(0.25))
		"crab":
			# Crab meat (ref: picked brown and white crab): a heap of pale pink and white flaky chunks with a piece of orange-red shell and a claw tip.
			for k in 7:
				var ka: float = TAU * float(k) / 7.0
				_sph(parts, 0.022 - 0.002 * float(k % 3), Vector3(1.3, 0.7, 1.0), Vector3(cos(ka) * 0.04, -0.045 + 0.012 * float(k % 2), sin(ka) * 0.04), _tone(color, k, 0.15), true)

			_sph(parts, 0.03, Vector3(1.5, 0.3, 1.0), Vector3(0.07, -0.05, 0.05), Color(0.8, 0.28, 0.12), true)
			_cyl(parts, 0.008, 0.06, Vector3(-0.07, -0.04, 0.04), Vector3(0.0, 0.0, PI * 0.5 - 0.3), Color(0.8, 0.28, 0.12))
		"crustacean":
			# A whole crab (refs: brown crab) or, bits "lobster", a lobster (refs: European lobster): a shell, two big claws forward, four legs a side;
			# the lobster's shell is long with a segmented tail and a fan at the end. Colour: live dark, cooked red.
			var lob: bool = bits.has("lobster")

			if lob:
				_sph(parts, 0.035, Vector3(2.0, 0.8, 1.0), Vector3(0.03, -0.03, 0.0), color, true)

				for k in 4:
					_sph(parts, 0.026 - 0.003 * float(k), Vector3(1.0, 0.7, 1.0), Vector3(-0.05 - 0.035 * float(k), -0.035, 0.0), color.darkened(0.08 * float(k % 2)), true)

				_box_rot(parts, Vector3(0.03, 0.006, 0.05), Vector3(-0.19, -0.04, 0.0), Vector3.ZERO, color.darkened(0.1))
			else:
				_sph(parts, 0.07, Vector3(1.0, 0.45, 1.35), Vector3(0.0, -0.03, 0.0), color, true)

			var front: float = 0.1 if lob else 0.07

			for side in [-1.0, 1.0]:
				_cyl(parts, 0.008, 0.06, Vector3(front, -0.04, side * 0.04), Vector3(0.0, side * 0.5, PI * 0.5), color.darkened(0.1))
				_sph(parts, 0.022 if lob else 0.018, Vector3(1.8, 0.7, 1.0), Vector3(front + 0.05, -0.04, side * 0.06), color, true)

				for k in 4:
					_cyl(parts, 0.004, 0.07, Vector3(-0.02 * float(k), -0.05, side * (0.07 if not lob else 0.035)), Vector3(side * 1.2, 0.0, 0.0), color.darkened(0.2))
		"slab":
			# A slab of meat (seal meat raw: dark red with a white fat edge; bits "roast": a browned steak with dark grill bars): a thick rounded steak.
			_box(parts, Vector3(0.2, 0.04, 0.13), Vector3(0.0, -0.035, 0.0), color)
			_sph(parts, 0.065, Vector3(1.0, 0.3, 1.0), Vector3(0.1, -0.035, 0.0), color)
			_sph(parts, 0.065, Vector3(1.0, 0.3, 1.0), Vector3(-0.1, -0.035, 0.0), color)
			_box(parts, Vector3(0.2, 0.014, 0.014), Vector3(0.0, -0.016, -0.066), Color(0.95, 0.9, 0.8) if not bits.has("roast") else Color(0.35, 0.2, 0.1))

			if bits.has("roast"):
				for k in 4:
					_box_rot(parts, Vector3(0.012, 0.004, 0.14), Vector3(-0.07 + 0.045 * float(k), -0.012, 0.0), Vector3(0.0, 0.5, 0.0), Color(0.16, 0.08, 0.04))
		"weed":
			# Seaweed (ref: harvested bladderwrack and sea lettuce): a damp tangle of flat olive-green ribbons with a few round air bladders.
			for k in 9:
				var wa: float = TAU * float(k) / 9.0
				_box_rot(parts, Vector3(0.18, 0.003, 0.028), Vector3(cos(wa) * 0.03, -0.045 + 0.006 * float(k % 3), sin(wa) * 0.03), Vector3(0.0, wa + 0.4, 0.0), _tone(color, k, 0.2))

			for k in 4:
				_sph(parts, 0.011, Vector3.ONE, Vector3(0.04 * float(k - 2), -0.038, 0.03 * float(1 - k % 3)), color.lightened(0.25), true)
		"stone_wedge":
			# A stone splitting wedge (refs: flaked and pecked stone wedges and adzes): a thick triangular slab of grey stone with flake scars, a blunt striking top and a thin working edge.
			_wedge(parts, 0.07, 0.15, 0.09, Vector3(0.0, -0.02, 0.0), color)
			_box_rot(parts, Vector3(0.05, 0.012, 0.03), Vector3(0.0, 0.02, 0.02), Vector3(0.0, 0.5, 0.3), color.lightened(0.2))
			_box_rot(parts, Vector3(0.04, 0.012, 0.03), Vector3(0.02, 0.0, -0.03), Vector3(0.0, -0.6, -0.3), color.darkened(0.2))
			_sph(parts, 0.02, Vector3(1.4, 0.7, 1.0), Vector3(-0.05, 0.02, 0.0), color.darkened(0.1), true)
		"arrow_fletched":
			# An arrow (bits "bone": a sharpened white bone point; otherwise a fire-hardened plain point lashed with fibre): a thin straight shaft, a point at one end and three feather vanes with a notch at the other.
			var bone_point: bool = bits.has("bone")
			_cyl(parts, 0.005, 0.4, Vector3.ZERO, Vector3(0.0, 0.0, PI * 0.5), Color(0.62, 0.45, 0.25))
			_cone(parts, 0.011, 0.07, Vector3(0.235, 0.0, 0.0), Color(0.92, 0.9, 0.82) if bone_point else Color(0.5, 0.36, 0.2))
			_cyl(parts, 0.008, 0.02, Vector3(0.2, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.7, 0.6, 0.38))

			for k in 3:
				var fa: float = TAU * float(k) / 3.0
				_box_rot(parts, Vector3(0.07, 0.002, 0.016), Vector3(-0.16, sin(fa) * 0.01, cos(fa) * 0.01), Vector3(fa, 0.0, 0.0), Color(0.9, 0.88, 0.8) if k != 0 else Color(0.35, 0.3, 0.28))
		"pot_goo":
			# A small clay pot holding something (hide glue: an amber blob; herb salve: green paste under a lid cloth): a round-bellied pot, a rim, the contents domed in the mouth.
			_sph(parts, 0.07, Vector3(1.0, 0.85, 1.0), Vector3(0.0, -0.01, 0.0), Color(0.55, 0.36, 0.22))
			_cyl(parts, 0.05, 0.02, Vector3(0.0, 0.05, 0.0), Vector3.ZERO, Color(0.5, 0.32, 0.2))
			_sph(parts, 0.045, Vector3(1.0, 0.5, 1.0), Vector3(0.0, 0.058, 0.0), color)
			_torus(parts, 0.05, 0.006, Vector3(0.0, 0.05, 0.0), Color(0.45, 0.28, 0.17))
		"quern":
			# A hand quern (refs: saddle querns and rotary hand querns): a flat lower grinding stone with a worn dip and a smaller rubbing stone lying on it, a little flour spilled at the edge.
			_sph(parts, 0.13, Vector3(1.0, 0.3, 0.75), Vector3(0.0, -0.035, 0.0), color)
			_sph(parts, 0.11, Vector3(1.0, 0.12, 0.6), Vector3(0.0, -0.012, 0.0), color.darkened(0.15))
			_sph(parts, 0.06, Vector3(1.6, 0.5, 0.8), Vector3(0.03, 0.0, 0.0), color.lightened(0.12))
			_sph(parts, 0.035, Vector3(1.4, 0.3, 1.0), Vector3(-0.1, -0.02, 0.1), Color(0.93, 0.9, 0.82), true)
		"crumble":
			# A heap of crumbly material (compost: dark brown crumbs with a few green scraps; wool: a cream fleece tuft): a lumpy mound of many small balls.
			for k in 16:
				var ka: float = TAU * float(k) * 0.381966
				var kr: float = 0.07 * sqrt(float(k) / 16.0)
				_sph(parts, 0.028 - 0.002 * float(k % 3), Vector3(1.0, 0.8, 1.0), Vector3(cos(ka) * kr, -0.045 + 0.03 * (1.0 - kr / 0.08), sin(ka) * kr), _tone(color, k, 0.2), true)

			if bits.has("green"):
				for k in 3:
					_box_rot(parts, Vector3(0.03, 0.004, 0.015), Vector3(0.03 * float(k - 1), 0.0, 0.02 * float(1 - k)), Vector3(0.0, 0.7 * float(k), 0.0), Color(0.3, 0.5, 0.2))
		"splint":
			# A splint: two flat shaped sticks laid together, bound with three strips of cloth.
			for z in [-0.012, 0.012]:
				_box(parts, Vector3(0.3, 0.012, 0.022), Vector3(0.0, -0.03, z), Color(0.62, 0.45, 0.26))

			for k in 3:
				_box(parts, Vector3(0.018, 0.02, 0.06), Vector3(-0.09 + 0.09 * float(k), -0.026, 0.0), Color(0.9, 0.88, 0.8))
		"garment":
			# Clothing lying flat (bits[0]: tunic, shirt, trousers, skirt, dress, robe, coat, apron, tabard, gloves, mittens, cap, hood, headwrap, broad_brim, cloak, boots, shoes, sandals, socks, scarf; colour tells the material: hide brown, wool cream, linen pale, fur dark): simple readable silhouettes,
			# a collar or seam line for each.
			var gk: String = str(bits[0]) if bits.size() > 0 else "tunic"
			if has_tier(bits):                                                                                    # metal armour drawn as a garment (mail coif, gauntlets, greaves, chausses, sabatons): its tier's colour
				color = tier_metal(bits, color)
				dark = color.darkened(0.35)

			match gk:
				"tunic", "shirt":
					_box(parts, Vector3(0.22, 0.03, 0.3), Vector3(0.0, 0.0, 0.0), color)
					_box(parts, Vector3(0.1, 0.034, 0.08), Vector3(0.0, 0.0, -0.15), dark)
					_box_rot(parts, Vector3(0.16, 0.026, 0.07), Vector3(0.17, 0.0, -0.1), Vector3(0.0, -0.5, 0.0), color.darkened(0.05))
					_box_rot(parts, Vector3(0.16, 0.026, 0.07), Vector3(-0.17, 0.0, -0.1), Vector3(0.0, 0.5, 0.0), color.darkened(0.05))
					_box(parts, Vector3(0.23, 0.032, 0.025), Vector3(0.0, 0.002, 0.14), dark.lightened(0.1))
				"trousers":
					_box(parts, Vector3(0.22, 0.03, 0.06), Vector3(0.0, 0.0, -0.14), dark)
					_box_rot(parts, Vector3(0.09, 0.03, 0.34), Vector3(0.06, 0.0, 0.03), Vector3(0.0, -0.08, 0.0), color)
					_box_rot(parts, Vector3(0.09, 0.03, 0.34), Vector3(-0.06, 0.0, 0.03), Vector3(0.0, 0.08, 0.0), color.darkened(0.06))
				"gloves", "mittens":
					for side in [-1.0, 1.0]:
						_box(parts, Vector3(0.07, 0.025, 0.09), Vector3(side * 0.05, 0.0, 0.0), color)
						_box(parts, Vector3(0.075, 0.03, 0.03), Vector3(side * 0.05, 0.0, 0.06), dark)

						if gk == "gloves":
							for f in 4:
								_box(parts, Vector3(0.012, 0.02, 0.05), Vector3(side * 0.05 + (float(f) - 1.5) * 0.016, 0.0, -0.065), color)
						else:
							_sph(parts, 0.035, Vector3(1.0, 0.5, 1.2), Vector3(side * 0.05, 0.0, -0.075), color)

						_box_rot(parts, Vector3(0.025, 0.02, 0.05), Vector3(side * 0.095, 0.0, -0.02), Vector3(0.0, side * 0.6, 0.0), color)
				"cap":
					_sph(parts, 0.08, Vector3(1.0, 0.8, 1.1), Vector3(0.0, 0.0, 0.0), color)
					_torus(parts, 0.07, 0.014, Vector3(0.0, -0.04, 0.0), dark)
				"cloak":
					# A cloak folded once and laid down (Lane A pictures 22 Nov: the old round blob did not read): a wide drape, three long folds running down from the neck,
					# the hood lying at the top with its dark opening, a turned-back hem and a metal brooch at the throat.
					_sph(parts, 0.2, Vector3(1.15, 0.12, 1.0), Vector3(0.0, 0.0, 0.02), color)

					for k in 3:
						_sph(parts, 0.05, Vector3(0.5, 0.35, 3.0), Vector3(-0.09 + 0.09 * float(k), 0.016, 0.06), color.darkened(0.1 + 0.05 * float(k % 2)), true)

					_box(parts, Vector3(0.36, 0.02, 0.03), Vector3(0.0, 0.004, 0.2), dark)
					_sph(parts, 0.08, Vector3(1.0, 0.45, 0.8), Vector3(0.0, 0.02, -0.19), color.darkened(0.06), true)
					_sph(parts, 0.04, Vector3(1.0, 0.3, 0.7), Vector3(0.0, 0.045, -0.2), Color(0.06, 0.05, 0.045), true)
					_box(parts, Vector3(0.03, 0.012, 0.03), Vector3(0.0, 0.04, -0.13), Color.html("#b08d57").srgb_to_linear())
					_metal(parts, 0.5, 0.7)
				"greaves":
					# A pair of greaves (Lane A pictures 22 Nov: drawn as boots they read as blocks): each a long curved shin plate with a raised middle line, a flared ankle edge
					# and two leather straps with buckles.
					for side in [-1.0, 1.0]:
						_sph(parts, 0.05, Vector3(0.9, 0.55, 3.2), Vector3(side * 0.06, 0.0, 0.0), color, true)
						_metal(parts, 0.55, 0.75)
						_box(parts, Vector3(0.008, 0.012, 0.26), Vector3(side * 0.06, 0.026, 0.0), color.lightened(0.15))
						_metal(parts, 0.55, 0.75)
						_box(parts, Vector3(0.07, 0.012, 0.02), Vector3(side * 0.06, -0.004, 0.15), color.darkened(0.1))
						_metal(parts, 0.55, 0.75)

						for z in [-0.08, 0.06]:
							_box(parts, Vector3(0.1, 0.034, 0.016), Vector3(side * 0.06, 0.0, z), Color(0.3, 0.18, 0.09))
				"sabatons":
					# A pair of sabatons: armoured shoes of five overlapping lames over the foot to a pointed toe cap, a heel strap behind.
					for side in [-1.0, 1.0]:
						for k in 5:
							_box(parts, Vector3(0.075 - 0.006 * float(k), 0.035 - 0.004 * float(k), 0.035), Vector3(side * 0.055, -0.003 * float(k), -0.06 + 0.028 * float(k)), color.darkened(0.05 * float(k % 2)))
							_metal(parts, 0.55, 0.75)

						_sph(parts, 0.028, Vector3(1.0, 0.6, 1.6), Vector3(side * 0.055, -0.014, 0.1), color.lightened(0.05), true)
						_metal(parts, 0.55, 0.75)
						_box(parts, Vector3(0.07, 0.01, 0.06), Vector3(side * 0.055, -0.02, -0.1), Color(0.3, 0.18, 0.09))
				"chausses":
					# Mail chausses: a pair of long mail leggings lying side by side, tapering to the feet, the rings shown as bands of alternating tone and a leather tie at the top.
					for side in [-1.0, 1.0]:
						for k in 8:
							_box(parts, Vector3(0.085 - 0.005 * float(k), 0.022, 0.044), Vector3(side * 0.055, 0.0, -0.17 + 0.044 * float(k)), _tone(color, k * 3 + int(side + 1.0), 0.18))
							_metal(parts, 0.6, 0.75)

						_box(parts, Vector3(0.06, 0.02, 0.07), Vector3(side * 0.055 + side * 0.03, 0.0, 0.2), color.darkened(0.08))
						_metal(parts, 0.6, 0.75)
						_box(parts, Vector3(0.09, 0.028, 0.012), Vector3(side * 0.055, 0.002, -0.2), Color(0.3, 0.18, 0.09))
				"boots":
					if bits.has("tall"):   # riding boots (3 Dec 2026 audit: read as stacked blocks): a pair standing, each a round shaft to the knee with a turned-down cuff, the foot forward with a rounded toe, a sole and a heel. 2 x 144 triangles.
						for side in [-1.0, 1.0]:
							var bx: float = side * 0.05
							_cyl(parts, 0.033, 0.2, Vector3(bx, 0.13, 0.02), Vector3.ZERO, color)
							_box(parts, Vector3(0.076, 0.04, 0.076), Vector3(bx, 0.225, 0.02), color.lightened(0.12))
							_box(parts, Vector3(0.06, 0.05, 0.11), Vector3(bx, 0.03, -0.03), color)
							_sph(parts, 0.031, Vector3(0.95, 0.8, 1.2), Vector3(bx, 0.027, -0.085), color.darkened(0.04), true)
							_box(parts, Vector3(0.066, 0.012, 0.17), Vector3(bx, 0.0, -0.035), dark)
							_box(parts, Vector3(0.062, 0.025, 0.04), Vector3(bx, -0.012, 0.03), dark)

						return _combine(parts, size)

					for side in [-1.0, 1.0]:
						_box(parts, Vector3(0.07, 0.07, 0.12), Vector3(side * 0.05, 0.0, 0.0), color)
						_box(parts, Vector3(0.075, 0.045, 0.1), Vector3(side * 0.05, -0.02, -0.1), color.darkened(0.1))
						_box(parts, Vector3(0.078, 0.014, 0.2), Vector3(side * 0.05, -0.05, -0.04), dark)

				"skirt", "dress":
					# A skirt flares from its waistband to the hem in three widening tiers; a dress adds a fitted bodice with short sleeves above it.
					var waist_z: float = -0.14

					if gk == "dress":
						_box(parts, Vector3(0.15, 0.03, 0.13), Vector3(0.0, 0.0, -0.2), color)
						_box(parts, Vector3(0.07, 0.034, 0.03), Vector3(0.0, 0.0, -0.255), dark)
						_box_rot(parts, Vector3(0.07, 0.026, 0.05), Vector3(0.1, 0.0, -0.23), Vector3(0.0, -0.6, 0.0), color.darkened(0.05))
						_box_rot(parts, Vector3(0.07, 0.026, 0.05), Vector3(-0.1, 0.0, -0.23), Vector3(0.0, 0.6, 0.0), color.darkened(0.05))
						waist_z = -0.13

					_box(parts, Vector3(0.16, 0.034, 0.03), Vector3(0.0, 0.002, waist_z), dark)

					for t in 3:
						_box(parts, Vector3(0.18 + float(t) * 0.06, 0.03 - float(t) * 0.002, 0.11), Vector3(0.0, 0.0, waist_z + 0.07 + float(t) * 0.1), color.darkened(float(t) * 0.04))

					_box(parts, Vector3(0.31, 0.03, 0.02), Vector3(0.0, 0.002, waist_z + 0.29), dark.lightened(0.1))
				"robe", "coat":
					# A long body with long sleeves; a robe has a hood at the neck and a cord belt, a coat a front opening with buttons and a turned collar.
					var long_z: float = 0.46 if gk == "robe" else 0.38
					_box(parts, Vector3(0.24, 0.03, long_z), Vector3(0.0, 0.0, long_z * 0.5 - 0.17), color)
					_box_rot(parts, Vector3(0.24, 0.026, 0.07), Vector3(0.19, 0.0, -0.05), Vector3(0.0, -0.7, 0.0), color.darkened(0.05))
					_box_rot(parts, Vector3(0.24, 0.026, 0.07), Vector3(-0.19, 0.0, -0.05), Vector3(0.0, 0.7, 0.0), color.darkened(0.05))

					if gk == "robe":
						_sph(parts, 0.07, Vector3(1.2, 0.35, 0.8), Vector3(0.0, 0.012, -0.19), dark)
						_box(parts, Vector3(0.25, 0.036, 0.018), Vector3(0.0, 0.002, 0.0), dark.darkened(0.2))
						_box(parts, Vector3(0.014, 0.036, 0.12), Vector3(0.04, 0.002, 0.06), dark.darkened(0.2))
					else:
						_box(parts, Vector3(0.012, 0.034, long_z - 0.04), Vector3(0.0, 0.002, long_z * 0.5 - 0.15), dark)
						_box(parts, Vector3(0.16, 0.036, 0.04), Vector3(0.0, 0.003, -0.16), dark.lightened(0.08))

						for b in 4:
							_sph(parts, 0.009, Vector3(1.0, 0.6, 1.0), Vector3(0.016, 0.02, -0.08 + float(b) * 0.07), dark.darkened(0.3), true)
				"apron":
					# A bib and a wide skirt panel, neck strap and waist ties, and a front pocket.
					_box(parts, Vector3(0.13, 0.026, 0.11), Vector3(0.0, 0.0, -0.13), color)
					_box(parts, Vector3(0.22, 0.026, 0.22), Vector3(0.0, 0.0, 0.03), color.darkened(0.04))
					_box_rot(parts, Vector3(0.012, 0.02, 0.09), Vector3(0.05, 0.0, -0.22), Vector3(0.0, 0.4, 0.0), dark)
					_box_rot(parts, Vector3(0.012, 0.02, 0.09), Vector3(-0.05, 0.0, -0.22), Vector3(0.0, -0.4, 0.0), dark)
					_box_rot(parts, Vector3(0.12, 0.02, 0.012), Vector3(0.16, 0.0, -0.07), Vector3(0.0, 0.3, 0.0), dark)
					_box_rot(parts, Vector3(0.12, 0.02, 0.012), Vector3(-0.16, 0.0, -0.07), Vector3(0.0, -0.3, 0.0), dark)
					_box(parts, Vector3(0.13, 0.03, 0.06), Vector3(0.0, 0.002, 0.05), color.darkened(0.15))
				"tabard":
					# A long open-sided panel, front and back in one, wider at the shoulders, with a neck hole, a dagged hem and a household charge (a cross) in a bright dye down the front.
					_box(parts, Vector3(0.2, 0.026, 0.5), Vector3(0.0, 0.0, 0.03), color)
					_box(parts, Vector3(0.28, 0.026, 0.09), Vector3(0.0, 0.0, -0.17), color.darkened(0.04))                       # the shoulders, wider than the panel

					for k in 5:                                                                                                 # a dagged (scalloped) hem
						_box_rot(parts, Vector3(0.035, 0.03, 0.035), Vector3(-0.08 + 0.04 * float(k), 0.002, 0.28), Vector3(0.0, PI * 0.25, 0.0), dark)
					_sph(parts, 0.035, Vector3(1.0, 0.3, 0.8), Vector3(0.0, 0.012, -0.12), dark.darkened(0.3), true)
					var charge: Color = Color.html("#c8a040")
					_box(parts, Vector3(0.03, 0.03, 0.18), Vector3(0.0, 0.003, 0.08), charge)
					_box(parts, Vector3(0.12, 0.03, 0.03), Vector3(0.0, 0.003, 0.05), charge)
				"headwrap":
					# Cloth wound in a ring with a knot and a hanging tail.
					_torus(parts, 0.07, 0.024, Vector3(0.0, 0.0, 0.0), color)
					_sph(parts, 0.055, Vector3(1.0, 0.45, 1.0), Vector3(0.0, 0.006, 0.0), color.darkened(0.05), true)
					_sph(parts, 0.025, Vector3(1.2, 0.8, 1.0), Vector3(0.0, 0.02, 0.085), dark, true)
					_box_rot(parts, Vector3(0.04, 0.012, 0.11), Vector3(0.025, -0.01, 0.15), Vector3(0.0, -0.3, 0.0), color.darkened(0.08))
				"broad_brim":
					# A wide flat brim, a round crown and a band.
					_cyl(parts, 0.15, 0.012, Vector3(0.0, -0.02, 0.0), Vector3.ZERO, color)
					_cyl(parts, 0.07, 0.07, Vector3(0.0, 0.02, 0.0), Vector3.ZERO, color.darkened(0.06))
					_cyl(parts, 0.073, 0.016, Vector3(0.0, -0.006, 0.0), Vector3.ZERO, dark)
				"hood":
					# A hood laid flat (Dave 3 Dec 2026: clothing icons were folded blocks): a rounded crown with a dark face opening, a pointed tip behind and a short shoulder cape.
					_sph(parts, 0.15, Vector3(1.0, 0.14, 0.7), Vector3(0.0, -0.01, 0.07), color.darkened(0.05))
					_sph(parts, 0.09, Vector3(1.0, 0.5, 1.1), Vector3(0.0, 0.005, -0.03), color)
					_sph(parts, 0.05, Vector3(1.0, 0.3, 0.9), Vector3(0.0, 0.03, 0.01), dark.darkened(0.3), true)
					_box_rot(parts, Vector3(0.05, 0.03, 0.1), Vector3(0.0, 0.0, -0.14), Vector3(0.0, PI * 0.25, 0.0), color.darkened(0.08))
				"sandals":
					# A pair of woven soles, each with a toe strap, an ankle strap and the tie cords trailing.
					for side in [-1.0, 1.0]:
						_box(parts, Vector3(0.07, 0.014, 0.17), Vector3(side * 0.05, -0.02, 0.0), color)
						for k in range(4):   # the plaited weave across the sole
							_box(parts, Vector3(0.072, 0.003, 0.006), Vector3(side * 0.05, -0.012, -0.06 + 0.04 * float(k)), dark)
						_box(parts, Vector3(0.074, 0.018, 0.016), Vector3(side * 0.05, -0.006, -0.045), color.darkened(0.12))
						_box(parts, Vector3(0.074, 0.018, 0.016), Vector3(side * 0.05, -0.006, 0.035), color.darkened(0.12))
						_box_rot(parts, Vector3(0.008, 0.006, 0.08), Vector3(side * 0.095, -0.012, 0.07), Vector3(0.0, side * 0.5, 0.0), dark)
				"shoes":
					# A low pair: an upper with an opening, a rounded toe, a darker sole.
					for side in [-1.0, 1.0]:
						_box(parts, Vector3(0.065, 0.045, 0.13), Vector3(side * 0.05, 0.0, 0.0), color)
						_sph(parts, 0.033, Vector3(1.0, 0.7, 1.0), Vector3(side * 0.05, -0.004, -0.065), color.darkened(0.05), true)
						_box(parts, Vector3(0.045, 0.01, 0.05), Vector3(side * 0.05, 0.022, 0.03), dark.darkened(0.3))
						_box(parts, Vector3(0.07, 0.012, 0.17), Vector3(side * 0.05, -0.026, -0.01), dark)
				"socks":
					# A pair laid flat, each an L of leg and foot with a ribbed cuff.
					for side in [-1.0, 1.0]:
						_box(parts, Vector3(0.06, 0.022, 0.15), Vector3(side * 0.05, 0.0, -0.04), color)
						_box(parts, Vector3(0.06, 0.022, 0.09), Vector3(side * 0.05 + side * 0.03, 0.0, 0.06), color.darkened(0.04))
						_box(parts, Vector3(0.064, 0.026, 0.03), Vector3(side * 0.05, 0.001, -0.11), dark)
						_box(parts, Vector3(0.062, 0.025, 0.02), Vector3(side * 0.05 + side * 0.04, 0.001, 0.095), color.darkened(0.12))
				"scarf":
					# A long strip folded once, with stripes near the ends and fringed tips.
					_box(parts, Vector3(0.06, 0.02, 0.42), Vector3(-0.04, 0.0, 0.0), color)
					_box_rot(parts, Vector3(0.06, 0.02, 0.3), Vector3(0.03, 0.01, 0.06), Vector3(0.0, -0.25, 0.0), color.darkened(0.05))

					for z in [-0.16, 0.16]:
						_box(parts, Vector3(0.062, 0.024, 0.015), Vector3(-0.04, 0.001, z), dark)

					for f in 4:
						_box(parts, Vector3(0.006, 0.01, 0.03), Vector3(-0.062 + float(f) * 0.015, 0.0, 0.225), dark)
				_:
					_box(parts, Vector3(0.22, 0.03, 0.3), Vector3(0.0, 0.0, 0.0), color)
		"parcel":
			# A kit drawn as a small bundle of what it builds (guide F-27; bits[0] names the family, the colour tints it): fire = stones and a bundle of sticks, roll = a rolled roof or wall tied with cord,
			# planks = a tied stack of boards, bench = a tabletop with its legs bundled beside it, chest = a small chest, dome = a stone or brick dome with an arch, pot = a pot on a tripod of sticks,
			# bed = a thatch mat with stakes, snare = a bent stick with a twine loop, ladder = two rails and rungs, prop = a post with a cap, sawmill = a frame with a blade.
			var fam: String = str(bits[0]) if bits.size() > 0 else "planks"
			var cord: Color = Color(0.7, 0.6, 0.38)

			match fam:
				"fire":   # 252 triangles (was 756 with round stones and sticks; Lane A 3 Dec 2026): squared stones and sticks read the same at kit size
					for k in 7:
						var fa: float = TAU * float(k) / 7.0
						_box_rot(parts, Vector3(0.06, 0.045, 0.05), Vector3(cos(fa) * 0.1, -0.03, sin(fa) * 0.1), Vector3(0.3 * float(k % 3), fa, 0.2 * float(k % 2)), _tone(Color(0.52, 0.5, 0.47), k, 0.14))

					for k in 6:
						_box_rot(parts, Vector3(0.26, 0.016, 0.016), Vector3(0.0, -0.02 + 0.012 * float(k % 3), (float(k) - 2.5) * 0.018), Vector3(PI * 0.25, 0.0, 0.0), _tone(color, k, 0.12))

					_box(parts, Vector3(0.012, 0.06, 0.12), Vector3(0.0, -0.01, 0.0), cord)
					# A tuft of dry tinder grass tucked in the bundle, so it reads as a fire kit and not a bundle of sticks.
					for k in 7:
						var ta: float = (float(k) - 3.0) * 0.22
						_box_rot(parts, Vector3(0.004, 0.07, 0.004), Vector3(0.02 * float(k % 3 - 1), 0.025, (float(k) - 3.0) * 0.006), Vector3(ta, 0.0, 0.3 * float(k % 2 * 2 - 1)), _tone(Color(0.82, 0.7, 0.4), k, 0.12))
				"roll":
					_cyl(parts, 0.075, 0.32, Vector3.ZERO, Vector3(0.0, 0.0, PI * 0.5), color)
					_cyl(parts, 0.05, 0.325, Vector3.ZERO, Vector3(0.0, 0.0, PI * 0.5), color.darkened(0.2))

					for k in 3:
						_cyl(parts, 0.078, 0.016, Vector3(-0.1 + 0.1 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), cord)

					for k in 4:
						_cyl(parts, 0.006, 0.08, Vector3(0.17, (float(k % 2) - 0.5) * 0.04, (float(k / 2) - 0.5) * 0.04), Vector3(0.0, 0.0, PI * 0.5), Color(0.45, 0.32, 0.17))
				"planks":
					for k in 5:
						_box(parts, Vector3(0.34, 0.022, 0.15), Vector3(0.01 * float(k % 2), -0.045 + 0.024 * float(k), 0.0), _tone(color, k, 0.1))

					for x in [-0.09, 0.09]:
						_box(parts, Vector3(0.016, 0.13, 0.16), Vector3(x, 0.0, 0.0), cord)

					if bits.has("window"):
						_box(parts, Vector3(0.1, 0.03, 0.06), Vector3(0.05, 0.085, 0.0), Color(0.1, 0.12, 0.14))
				"bench":
					_box(parts, Vector3(0.36, 0.035, 0.2), Vector3(0.0, 0.0, 0.0), color)
					_box(parts, Vector3(0.36, 0.01, 0.025), Vector3(0.0, 0.022, 0.05), color.darkened(0.2))

					for k in 4:
						_cyl(parts, 0.012, 0.22, Vector3(-0.1 + 0.07 * float(k), -0.045, 0.14), Vector3(PI * 0.5, 0.0, 0.0), _tone(color.darkened(0.15), k, 0.1))

					_cyl(parts, 0.04, 0.014, Vector3(0.0, -0.045, 0.14), Vector3(0.0, 0.0, PI * 0.5), cord)

					if bits.has("vice") or bits.has("table"):   # two hardwood jaws and a screw on the top
						_box(parts, Vector3(0.07, 0.05, 0.02), Vector3(0.12, 0.04, -0.07), color.darkened(0.3))
						_box(parts, Vector3(0.07, 0.05, 0.02), Vector3(0.12, 0.04, -0.03), color.darkened(0.3))
						_cyl(parts, 0.006, 0.08, Vector3(0.12, 0.045, 0.0), Vector3(PI * 0.5, 0.0, 0.0), Color(0.15, 0.15, 0.16))

					if bits.has("rack"):   # a crossbar with pegs
						for k in 5:
							_cyl(parts, 0.007, 0.05, Vector3(-0.13 + 0.065 * float(k), 0.035, -0.06), Vector3.ZERO, color.darkened(0.3))

					if bits.has("log"):   # two round logs under the top
						_cyl(parts, 0.04, 0.36, Vector3(0.0, -0.035, -0.04), Vector3(0.0, 0.0, PI * 0.5), color.darkened(0.15))
						_cyl(parts, 0.04, 0.36, Vector3(0.0, -0.035, 0.05), Vector3(0.0, 0.0, PI * 0.5), color.darkened(0.25))
				"chest":
					_box(parts, Vector3(0.28, 0.1, 0.18), Vector3(0.0, -0.02, 0.0), color)
					_cyl(parts, 0.09, 0.28, Vector3(0.0, 0.03, 0.0), Vector3(0.0, 0.0, PI * 0.5), color.lightened(0.08))
					_box(parts, Vector3(0.02, 0.15, 0.19), Vector3(-0.08, 0.0, 0.0), dark)
					_box(parts, Vector3(0.02, 0.15, 0.19), Vector3(0.08, 0.0, 0.0), dark)
					_box(parts, Vector3(0.03, 0.04, 0.02), Vector3(0.0, 0.01, 0.1), Color(0.6, 0.55, 0.3))
					if bits.has("woven"):
						# The woven chest (item 22 is wicker, not boards): over-under withy bands round the body, upright stakes showing between them,
						# a plaited rim at the lid line and a twine loop catch in place of the brass hasp.
						# Sonny's picture check (4 Nov 2026): the bands were the body's own tone, so it read as a smooth blonde trunk. Now the withies alternate
						# light and dark (over-under), cover the body from base to rim, and the round lid is woven too: ribs of withy round it, every other one darker.
						for k in 6:
							var wy: float = -0.064 + 0.017 * float(k)
							var wt: Color = _tone(color, k, 0.1).darkened(0.4) if k % 2 == 0 else _tone(color, k, 0.1).lightened(0.12)
							_box(parts, Vector3(0.286, 0.013, 0.187), Vector3(0.005 * float(k % 2 * 2 - 1), wy, 0.0), wt)
						for k in 7:
							var sx: float = -0.12 + 0.04 * float(k)
							_box(parts, Vector3(0.009, 0.1, 0.19), Vector3(sx, -0.02, 0.0), color.darkened(0.4))
						for k in 13:
							var lx: float = -0.132 + 0.022 * float(k)
							_cyl(parts, 0.0925, 0.012, Vector3(lx, 0.03, 0.0), Vector3(0.0, 0.0, PI * 0.5), _tone(color, k, 0.1).darkened(0.4) if k % 2 == 0 else _tone(color, k, 0.1).lightened(0.1))
						_torus_v(parts, 0.012, 0.0035, Vector3(0.0, 0.0, 0.104), cord)
						_box(parts, Vector3(0.29, 0.012, 0.19), Vector3(0.0, 0.032, 0.0), color.darkened(0.15))
				"leanto":
					# The lean-to kit: a ridge pole on two forks with a row of sticks leaning on it, a few leaf cards laid on them, bound with cord (Kathleen 2026-10-31: the ten most-seen kits each look different).
					for x in [-0.15, 0.15]:
						_cyl(parts, 0.008, 0.2, Vector3(x, 0.0, 0.07), Vector3(0.0, 0.0, 0.0), Color(0.4, 0.28, 0.14))

					_cyl(parts, 0.009, 0.34, Vector3(0.0, 0.1, 0.07), Vector3(0.0, 0.0, PI * 0.5), Color(0.5, 0.36, 0.18))

					for k in 8:
						_cyl(parts, 0.007, 0.26, Vector3(-0.14 + 0.04 * float(k), 0.0, -0.03), Vector3(0.78, 0.0, 0.0), _tone(Color(0.46, 0.33, 0.17), k, 0.14))

					for k in 3:
						_box_rot(parts, Vector3(0.1, 0.004, 0.12), Vector3(-0.1 + 0.1 * float(k), 0.0, -0.045), Vector3(0.78, 0.0, 0.0), _tone(Color(0.3, 0.45, 0.16), k, 0.15))

					_cyl(parts, 0.012, 0.012, Vector3(0.0, 0.1, 0.07), Vector3(0.0, 0.0, PI * 0.5), cord)
				"seat":
					# A log seat kit: a short upright log with a pale sawn top and growth rings.
					_cyl(parts, 0.1, 0.16, Vector3(0.0, -0.01, 0.0), Vector3.ZERO, Color(0.36, 0.25, 0.14))
					_cyl(parts, 0.095, 0.006, Vector3(0.0, 0.072, 0.0), Vector3.ZERO, Color(0.74, 0.58, 0.38))
					_cyl(parts, 0.055, 0.007, Vector3(0.0, 0.074, 0.0), Vector3.ZERO, Color(0.6, 0.45, 0.28))
					_cyl(parts, 0.02, 0.008, Vector3(0.0, 0.076, 0.0), Vector3.ZERO, Color(0.4, 0.28, 0.16))
				"stool":
					# A three-legged stool kit: a round seat, three splayed legs.
					_cyl(parts, 0.1, 0.03, Vector3(0.0, 0.05, 0.0), Vector3.ZERO, Color(0.74, 0.58, 0.38))

					for k in 3:
						var sa: float = TAU * float(k) / 3.0 + 0.5
						_cyl(parts, 0.012, 0.13, Vector3(cos(sa) * 0.065, -0.025, sin(sa) * 0.065), Vector3(sin(sa) * 0.22, 0.0, -cos(sa) * 0.22), Color(0.46, 0.33, 0.17))
				"plankbench":
					# A bench kit: a long thick plank seat on two slab ends.
					_box(parts, Vector3(0.38, 0.03, 0.12), Vector3(0.0, 0.03, 0.0), color)

					for x in [-0.14, 0.14]:
						_box(parts, Vector3(0.025, 0.1, 0.11), Vector3(x, -0.03, 0.0), color.darkened(0.25))

					_box(parts, Vector3(0.3, 0.02, 0.02), Vector3(0.0, -0.035, 0.0), color.darkened(0.1))
				"trestle":
					# A table kit: a broad plank top lying on a side, two trestle ends and a stretcher stacked beside it.
					_box(parts, Vector3(0.36, 0.025, 0.22), Vector3(0.0, 0.0, 0.0), color)
					_box(parts, Vector3(0.36, 0.006, 0.012), Vector3(0.0, 0.015, 0.0), color.darkened(0.25))
					_box(parts, Vector3(0.36, 0.006, 0.012), Vector3(0.0, 0.015, 0.06), color.darkened(0.25))
					_box(parts, Vector3(0.36, 0.006, 0.012), Vector3(0.0, 0.015, -0.06), color.darkened(0.25))

					for x in [-0.1, 0.1]:
						_box_rot(parts, Vector3(0.02, 0.2, 0.16), Vector3(x, -0.07, 0.0), Vector3(0.0, 0.0, 1.35), color.darkened(0.3))

					if bits.has("vice"):   # a loose workbench: a front vice block and its iron screw (+60)
						_box(parts, Vector3(0.06, 0.05, 0.04), Vector3(0.15, 0.04, 0.12), color.darkened(0.35))
						_cyl(parts, 0.007, 0.08, Vector3(0.15, 0.04, 0.16), Vector3(PI * 0.5, 0.0, 0.0), Color(0.2, 0.2, 0.22))

					if bits.has("comb"):   # a loose loom: an upright beam with a comb of warp threads (+84)
						_box(parts, Vector3(0.36, 0.03, 0.02), Vector3(0.0, 0.09, -0.1), color.darkened(0.2))

						for k in 6:
							_box(parts, Vector3(0.004, 0.08, 0.004), Vector3(-0.15 + 0.06 * float(k), 0.04, -0.1), Color(0.9, 0.86, 0.74))
				"workbench":
					# A workbench kit: a thick top with a row of dog holes, a front vice, two trestle legs, a mallet on top.
					_box(parts, Vector3(0.38, 0.05, 0.16), Vector3(0.0, 0.02, 0.0), color)

					for k in 5:
						_cyl(parts, 0.007, 0.052, Vector3(-0.12 + 0.06 * float(k), 0.02, -0.04), Vector3.ZERO, Color(0.12, 0.09, 0.06))

					for x in [-0.14, 0.14]:
						_box(parts, Vector3(0.03, 0.1, 0.14), Vector3(x, -0.055, 0.0), color.darkened(0.25))

					_box(parts, Vector3(0.05, 0.04, 0.03), Vector3(0.16, 0.04, 0.09), color.darkened(0.35))
					_cyl(parts, 0.006, 0.07, Vector3(0.16, 0.04, 0.125), Vector3(PI * 0.5, 0.0, 0.0), Color(0.15, 0.15, 0.16))
					_cyl(parts, 0.011, 0.07, Vector3(-0.1, 0.07, 0.03), Vector3(0.0, 0.0, PI * 0.5), Color(0.36, 0.25, 0.13))
					_cyl(parts, 0.005, 0.1, Vector3(-0.02, 0.07, 0.03), Vector3(0.0, 0.0, PI * 0.5), Color(0.5, 0.36, 0.2))
				"bedframe":
					# A rough bed kit: a few crooked sticks forming a frame, with a loose heap of hay across it.
					for z in [-0.07, 0.07]:
						_cyl(parts, 0.009, 0.36, Vector3(0.0, -0.02, z), Vector3(0.0, 0.0, PI * 0.5 + 0.04 * z * 10.0), Color(0.4, 0.28, 0.14))

					for x in [-0.15, 0.15]:
						_cyl(parts, 0.008, 0.18, Vector3(x, -0.01, 0.0), Vector3(PI * 0.5, 0.0, 0.0), Color(0.46, 0.33, 0.17))

					_sph(parts, 0.1, Vector3(1.7, 0.45, 0.9), Vector3(0.0, 0.03, 0.0), Color(0.62, 0.52, 0.26))
					_sph(parts, 0.06, Vector3(1.5, 0.6, 1.0), Vector3(0.07, 0.06, 0.01), Color(0.46, 0.44, 0.22))

					for k in 5:
						_cyl(parts, 0.004, 0.14, Vector3(-0.1 + 0.05 * float(k), 0.04, 0.09 - 0.17 * float(k % 2)), Vector3(0.7 * (1.0 if k % 2 == 0 else -1.0), 0.0, PI * 0.5 + 0.2), Color(0.66, 0.56, 0.3))
				"featherbed":
					# A feather bed kit: a plump white mattress with a pillow and a stitched edge.
					_box(parts, Vector3(0.32, 0.06, 0.2), Vector3(0.0, -0.02, 0.0), Color(0.9, 0.87, 0.78))
					_sph(parts, 0.1, Vector3(1.5, 0.45, 0.9), Vector3(0.0, 0.03, 0.0), Color(0.96, 0.94, 0.88))
					_sph(parts, 0.055, Vector3(1.0, 0.55, 0.8), Vector3(-0.11, 0.06, 0.0), Color(1.0, 0.99, 0.95))
					_box(parts, Vector3(0.32, 0.008, 0.012), Vector3(0.0, 0.01, 0.1), Color(0.55, 0.45, 0.3))
				"canopybed":
					# A canopy bed kit: four posts, a red cloth lying over a frame, tassels.
					for x in [-0.14, 0.14]:
						for z in [-0.08, 0.08]:
							_cyl(parts, 0.01, 0.22, Vector3(x, 0.0, z), Vector3.ZERO, Color(0.34, 0.22, 0.12))

					_box(parts, Vector3(0.32, 0.008, 0.2), Vector3(0.0, 0.11, 0.0), Color(0.66, 0.16, 0.14))
					_box(parts, Vector3(0.3, 0.05, 0.18), Vector3(0.0, -0.09, 0.0), Color(0.9, 0.86, 0.74))

					for x in [-0.14, 0.14]:
						_sph(parts, 0.015, Vector3.ONE, Vector3(x, 0.1, 0.1), Color(0.85, 0.7, 0.2), true)
				"plankchest":
					# A plank chest kit: a boxy chest with a flat lid, two iron straps, a hasp and corner plates.
					_box(parts, Vector3(0.3, 0.14, 0.2), Vector3(0.0, -0.02, 0.0), color)
					_box(parts, Vector3(0.31, 0.03, 0.21), Vector3(0.0, 0.065, 0.0), color.lightened(0.1))

					for x in [-0.09, 0.09]:
						_box(parts, Vector3(0.02, 0.18, 0.215), Vector3(x, 0.0, 0.0), Color(0.18, 0.18, 0.2))

					_box(parts, Vector3(0.04, 0.05, 0.015), Vector3(0.0, 0.03, 0.108), Color(0.55, 0.5, 0.3))

					if bits.has("tall"):   # a loose wardrobe or cupboard: a tall door panel standing up behind the chest, split down the middle (+24)
						_box(parts, Vector3(0.3, 0.34, 0.03), Vector3(0.0, 0.1, -0.12), color.darkened(0.1))
						_box(parts, Vector3(0.006, 0.3, 0.035), Vector3(0.0, 0.1, -0.12), Color(0.18, 0.12, 0.07))
				"chopblock":
					# A chopping block: a broad squat log with a pale top scarred by axe cuts, bark sides and a few split chips lying beside it.
					_cyl(parts, 0.13, 0.15, Vector3(0.0, -0.01, 0.0), Vector3.ZERO, Color(0.34, 0.23, 0.13))
					_cyl(parts, 0.125, 0.008, Vector3(0.0, 0.068, 0.0), Vector3.ZERO, Color(0.66, 0.5, 0.32))
					_box_rot(parts, Vector3(0.2, 0.004, 0.012), Vector3(0.0, 0.074, 0.0), Vector3(0.0, 0.5, 0.0), Color(0.3, 0.2, 0.1))
					_box_rot(parts, Vector3(0.14, 0.004, 0.012), Vector3(0.02, 0.074, 0.03), Vector3(0.0, -0.4, 0.0), Color(0.3, 0.2, 0.1))
					_box_rot(parts, Vector3(0.1, 0.004, 0.012), Vector3(-0.03, 0.074, -0.04), Vector3(0.0, 1.2, 0.0), Color(0.3, 0.2, 0.1))

					for k in 3:
						_box_rot(parts, Vector3(0.06, 0.012, 0.025), Vector3(0.17 + 0.03 * float(k), -0.07, 0.04 * float(k) - 0.04), Vector3(0.2, 0.9 * float(k), 0.3), Color(0.6, 0.45, 0.27))
				"dome":
					_sph(parts, 0.15, Vector3(1.0, 0.75, 0.95), Vector3(0.0, -0.01, 0.0), color)
					_sph(parts, 0.04, Vector3(1.0, 1.4, 1.0), Vector3(0.0, 0.1, 0.06), color.darkened(0.15))
					_box(parts, Vector3(0.09, 0.07, 0.04), Vector3(0.0, -0.035, -0.145), Color(0.06, 0.05, 0.05))

					for k in 5:
						_sph(parts, 0.025, Vector3(1.3, 0.9, 1.0), Vector3(-0.1 + 0.05 * float(k), -0.06, -0.13), _tone(color.lightened(0.1), k, 0.14), true)

					if bits.has("master"):   # black iron set with gold bands and red gems
						_torus(parts, 0.13, 0.008, Vector3(0.0, 0.015, 0.0), Color(0.85, 0.7, 0.2))

						for k in 4:
							_sph(parts, 0.014, Vector3.ONE, Vector3(-0.045 + 0.03 * float(k), 0.04, -0.12), Color(0.8, 0.1, 0.1), true)
				"pot":
					_sph(parts, 0.07, Vector3(1.0, 0.85, 1.0), Vector3(0.0, 0.0, 0.0), Color(0.12, 0.1, 0.09))
					_cyl(parts, 0.06, 0.02, Vector3(0.0, 0.055, 0.0), Vector3.ZERO, Color(0.2, 0.17, 0.15))

					for k in 3:
						var pa: float = TAU * float(k) / 3.0
						_cyl(parts, 0.007, 0.26, Vector3(cos(pa) * 0.08, 0.04, sin(pa) * 0.08), Vector3(sin(pa) * 0.4, 0.0, -cos(pa) * 0.4), Color(0.4, 0.28, 0.14))
				"bed":
					_box(parts, Vector3(0.36, 0.05, 0.2), Vector3(0.0, -0.035, 0.0), color)

					for k in 12:
						_box_rot(parts, Vector3(0.1, 0.004, 0.006), Vector3(-0.15 + 0.03 * float(k % 6), -0.008, -0.07 + 0.14 * float(k / 6)), Vector3(0.0, 0.3 * float(k % 3), 0.0), _tone(color.lightened(0.15), k, 0.12))

					for sx in [-1.0, 1.0]:
						for sz in [-1.0, 1.0]:
							_cyl(parts, 0.008, 0.1, Vector3(sx * 0.18, 0.0, sz * 0.11), Vector3.ZERO, Color(0.42, 0.29, 0.15))
				"snare":
					_cyl(parts, 0.01, 0.34, Vector3(0.0, -0.03, 0.08), Vector3(0.0, 0.0, PI * 0.5 + 0.15), Color(0.42, 0.3, 0.16))
					_torus(parts, 0.07, 0.006, Vector3(0.12, -0.035, -0.02), cord)
					_cyl(parts, 0.005, 0.12, Vector3(0.05, -0.035, 0.03), Vector3(PI * 0.5, 0.0, 0.5), cord)
				"ladder":
					for z in [-0.045, 0.045]:
						_box(parts, Vector3(0.46, 0.025, 0.02), Vector3(0.0, -0.03, z), color)

					for k in 7:
						_cyl(parts, 0.008, 0.09, Vector3(-0.19 + 0.063 * float(k), -0.03, 0.0), Vector3(PI * 0.5, 0.0, 0.0), color.darkened(0.1))
				"prop":
					_cyl(parts, 0.04, 0.3, Vector3(0.0, -0.02, 0.0), Vector3(0.0, 0.0, PI * 0.5), color)
					_cyl(parts, 0.041, 0.01, Vector3(0.15, -0.02, 0.0), Vector3(0.0, 0.0, PI * 0.5), color.lightened(0.25))
					_box(parts, Vector3(0.04, 0.03, 0.2), Vector3(0.1, 0.03, 0.0), color.darkened(0.15))
					_cyl(parts, 0.044, 0.012, Vector3(-0.06, -0.02, 0.0), Vector3(0.0, 0.0, PI * 0.5), cord)

					if bits.has("rail"):   # a loose fence or gate: a second post and two rails across both (+72)
						_cyl(parts, 0.035, 0.3, Vector3(0.0, -0.02, 0.2), Vector3(0.0, 0.0, PI * 0.5), color.darkened(0.1))

						for x in [-0.08, 0.06]:
							_box(parts, Vector3(0.03, 0.025, 0.3), Vector3(x, 0.03, 0.1), color.lightened(0.1))

					if bits.has("flame"):   # a loose torch or lamp: a dark pitch head with a flame on it (+60)
						_box(parts, Vector3(0.05, 0.06, 0.06), Vector3(0.17, -0.02, 0.0), Color(0.12, 0.09, 0.07))
						_sph(parts, 0.04, Vector3(1.4, 1.0, 1.0), Vector3(0.21, -0.02, 0.0), Color(1.0, 0.55, 0.12), true)
				"sawmill":   # laid flat: two long posts, two cross rails, the blade between, and the log carriage under it
					for sz in [-1.0, 1.0]:
						_box(parts, Vector3(0.34, 0.025, 0.025), Vector3(0.0, -0.02, sz * 0.1), color)

					_box(parts, Vector3(0.025, 0.025, 0.24), Vector3(0.14, -0.02, 0.0), color)
					_box(parts, Vector3(0.025, 0.025, 0.24), Vector3(-0.14, -0.02, 0.0), color)
					_box(parts, Vector3(0.28, 0.006, 0.014), Vector3(0.0, 0.0, 0.0), Color(0.62, 0.64, 0.68))

					for k in 10:
						_box(parts, Vector3(0.012, 0.008, 0.012), Vector3(-0.13 + 0.029 * float(k), 0.0, 0.012), Color(0.62, 0.64, 0.68))

					_box(parts, Vector3(0.3, 0.025, 0.07), Vector3(0.0, -0.05, 0.0), color.darkened(0.25))
				"masonry":   # a loose stone- or brick-built piece (3 Dec 2026): three dressed blocks bound with a cord; 48 triangles
					_box(parts, Vector3(0.15, 0.07, 0.1), Vector3(-0.08, -0.05, 0.0), color)
					_box(parts, Vector3(0.15, 0.07, 0.1), Vector3(0.08, -0.05, 0.0), _tone(color, 1, 0.12))
					_box(parts, Vector3(0.15, 0.07, 0.1), Vector3(0.0, 0.02, 0.0), _tone(color, 2, 0.12))
					_box(parts, Vector3(0.012, 0.15, 0.11), Vector3(0.0, -0.015, 0.0), cord)

					if bits.has("chimney"):   # a loose kiln, oven or forge: a chimney stub on top (+12)
						_box(parts, Vector3(0.06, 0.12, 0.06), Vector3(0.05, 0.11, 0.0), color.darkened(0.15))

					if bits.has("glow"):   # a smelter or forge: a glowing mouth on the front block (+12)
						_box(parts, Vector3(0.06, 0.04, 0.01), Vector3(0.0, 0.02, 0.052), Color(1.0, 0.45, 0.1))
				_:
					_box(parts, Vector3(0.3, 0.12, 0.2), Vector3(0.0, -0.01, 0.0), color)
		"radish":
			# Radishes (ref: garden French Breakfast and round red radishes): three round red roots with a white tip and a thin white tail, each with a short tuft of green leaves on top.
			for k in 3:
				var ra: float = TAU * float(k) / 3.0 + 0.5
				var at: Vector3 = Vector3(cos(ra) * 0.045, -0.03, sin(ra) * 0.045)
				_sph(parts, 0.032, Vector3(1.0, 0.95, 1.0), at, color)
				_sph(parts, 0.016, Vector3(1.0, 0.7, 1.0), at + Vector3(0.0, -0.022, 0.0), Color(0.95, 0.92, 0.88))
				_cone(parts, 0.005, 0.03, at + Vector3(0.0, -0.05, 0.0), Color(0.95, 0.92, 0.88))

				for l in 3:
					var la: float = TAU * float(l) / 3.0 + float(k)
					_sph(parts, 0.022, Vector3(0.5, 0.15, 1.4), at + Vector3(cos(la) * 0.022, 0.03, sin(la) * 0.022), Color(0.32, 0.55, 0.22), true)
		"lettuce":
			# A lettuce (ref: garden butterhead and oakleaf): a loose head of wavy leaves, pale yellow-green in the heart and darker, wider leaves folding outward, frilled edges.
			for k in 8:
				var la: float = TAU * float(k) / 8.0
				var ring_r: float = 0.05 + 0.012 * float(k % 2)
				_sph(parts, 0.055, Vector3(1.0, 0.25, 0.85), Vector3(cos(la) * ring_r, -0.035 + 0.008 * float(k % 3), sin(la) * ring_r), _tone(color.darkened(0.12), k, 0.1), true)

			for k in 5:
				var ha: float = TAU * float(k) / 5.0 + 0.3
				_sph(parts, 0.045, Vector3(0.9, 0.7, 0.8), Vector3(cos(ha) * 0.022, -0.01, sin(ha) * 0.022), color.lightened(0.1 + 0.03 * float(k % 2)), true)

			_sph(parts, 0.03, Vector3(1.0, 0.9, 1.0), Vector3(0.0, 0.012, 0.0), color.lightened(0.28), true)
		"swimmer":
			# A fish lying on its side (refs: Atlantic salmon, cod, herring, mackerel, smelt, eel photographs). bits: [length factor, belly colour, mark colour or "" , "fork" or "fan" or "eel"].
			# Nose toward -x like the plain fish: a tapering body, a lighter belly, an eye, tail, dorsal fin, small side fin, and a pattern in the mark colour (stripes, spots or a lateral line).
			var elong: float = float(str(bits[0])) if bits.size() > 0 else 1.0
			var belly: Color = Color.html(str(bits[1])) if bits.size() > 1 else light
			var mark: String = str(bits[2]) if bits.size() > 2 else ""
			var tail_kind: String = str(bits[3]) if bits.size() > 3 else "fork"

			if tail_kind == "eel":
				for k in 11:
					var ex: float = -0.22 + 0.044 * float(k)
					var ez: float = 0.04 * sin(float(k) * 0.75)
					var er: float = 0.034 - 0.0016 * float(k)
					_sph(parts, er, Vector3(1.9, 0.9, 1.0), Vector3(ex, -0.04, ez), _tone(color, k, 0.06), true)
					_sph(parts, er * 0.75, Vector3(1.8, 0.4, 1.0), Vector3(ex, -0.055, ez), belly, true)
					_box_rot(parts, Vector3(0.05, 0.012, 0.004), Vector3(ex, -0.02, ez), Vector3(0.0, 0.0, 0.0), color.darkened(0.3))

				_sph(parts, 0.03, Vector3(1.4, 0.9, 1.0), Vector3(-0.255, -0.038, 0.0), color.darkened(0.1))
				_sph(parts, 0.006, Vector3.ONE, Vector3(-0.27, -0.028, 0.02), Color(0.9, 0.85, 0.5))
				_sph(parts, 0.006, Vector3.ONE, Vector3(-0.27, -0.028, -0.02), Color(0.9, 0.85, 0.5))
			else:
				_sph(parts, 0.085 * elong, Vector3(2.0, 0.62, 0.5), Vector3(0.0, -0.025, 0.0), color)
				_sph(parts, 0.07 * elong, Vector3(1.7, 0.3, 0.5), Vector3(0.0, -0.05, 0.0), belly)
				_sph(parts, 0.04, Vector3(1.5, 0.8, 0.6), Vector3(-0.15 * elong, -0.025, 0.0), color.darkened(0.12))
				_sph(parts, 0.008, Vector3.ONE, Vector3(-0.17 * elong, -0.015, 0.022), Color(0.05, 0.05, 0.05))
				_box_rot(parts, Vector3(0.06, 0.01, 0.045), Vector3(0.21 * elong, -0.025, 0.025), Vector3(0.0, 0.5 if tail_kind == "fork" else 0.1, 0.0), dark)
				_box_rot(parts, Vector3(0.06, 0.01, 0.045), Vector3(0.21 * elong, -0.025, -0.025), Vector3(0.0, -0.5 if tail_kind == "fork" else -0.1, 0.0), dark)
				_box_rot(parts, Vector3(0.1, 0.03, 0.006), Vector3(0.0, 0.015, 0.0), Vector3(0.0, 0.0, -0.1), dark)
				_box_rot(parts, Vector3(0.04, 0.008, 0.03), Vector3(-0.08, -0.04, 0.045), Vector3(0.0, -0.5, 0.0), dark)

				if mark != "":
					var mark_col: Color = Color.html(mark)

					for k in 6:
						var mx: float = (-0.1 + 0.045 * float(k)) * elong
						_box_rot(parts, Vector3(0.012, 0.004, 0.05), Vector3(mx, 0.0 + 0.004 * float(k % 2), 0.0), Vector3(0.0, 0.0, 0.0), mark_col)
		"dish":
			# A finished dish (Sal: one bowl or plate model, tinted by the main ingredient; refs: photographs of porridge, soup, roast roots, pies, flatbreads, oat cakes, omelettes and dried meat).
			# bits[0] is the kind; the rest are colours: tints of the food. The shared wooden bowl or plate sits under every kind.
			var kind: String = str(bits[0]) if bits.size() > 0 else "soup"
			var wood: Color = Color(0.5, 0.34, 0.19)
			var tints: Array = []

			for b in range(1, bits.size()):
				tints.append(Color.html(str(bits[b])))

			var t0: Color = tints[0] if tints.size() > 0 else color.lightened(0.1)
			var t1: Color = tints[1] if tints.size() > 1 else color.darkened(0.2)

			match kind:
				"porridge":
					_bowl(parts, wood)
					_sph(parts, 0.1, Vector3(1.0, 0.3, 1.0), Vector3(0.0, -0.002, 0.0), color)
					_sph(parts, 0.03, Vector3(1.4, 0.5, 1.2), Vector3(0.025, 0.022, 0.0), color.lightened(0.1))

					for k in 6:
						_sph(parts, 0.011, Vector3.ONE, Vector3(cos(float(k) * 1.9) * 0.06, 0.016, sin(float(k) * 1.9) * 0.06), t0, true)
				"soup":
					_bowl(parts, wood)
					_fill(parts, color, bits.slice(1), false)

					for k in 5:   # a skin of fat droplets on top
						_sph(parts, 0.012, Vector3(1.0, 0.1, 1.0), Vector3(cos(float(k) * 2.4) * 0.06, 0.004, sin(float(k) * 2.4) * 0.06), color.lightened(0.3), true)
				"mash":
					_bowl(parts, wood)
					_sph(parts, 0.1, Vector3(1.0, 0.5, 1.0), Vector3(0.0, 0.0, 0.0), color)
					_box_rot(parts, Vector3(0.05, 0.02, 0.04), Vector3(0.0, 0.04, 0.0), Vector3(0.0, 0.5, 0.0), Color(0.96, 0.84, 0.35))

					for k in 4:
						_box(parts, Vector3(0.1, 0.004, 0.006), Vector3(0.0, 0.03 + 0.003 * float(k % 2), -0.05 + 0.03 * float(k)), color.darkened(0.12))
				"kraut":
					_bowl(parts, wood)
					_sph(parts, 0.1, Vector3(1.0, 0.55, 1.0), Vector3(0.0, 0.0, 0.0), color)

					for k in 9:
						var ka: float = float(k) * 2.4
						_box_rot(parts, Vector3(0.07, 0.004, 0.008), Vector3(cos(ka) * 0.05, 0.035 + 0.01 * float(k % 3), sin(ka) * 0.05), Vector3(0.0, ka, 0.0), color.lightened(0.15))
				"halves":
					_cyl(parts, 0.13, 0.012, Vector3(0.0, -0.035, 0.0), Vector3.ZERO, wood)
					_torus(parts, 0.13, 0.008, Vector3(0.0, -0.03, 0.0), wood.lightened(0.12))

					for k in 3:
						var ha: float = TAU * float(k) / 3.0 + 0.4
						var at: Vector3 = Vector3(cos(ha) * 0.065, -0.005, sin(ha) * 0.065)
						_sph(parts, 0.04, Vector3(1.0, 0.7, 1.0), at, color)
						_sph(parts, 0.032, Vector3(1.0, 0.25, 1.0), at + Vector3(0.0, 0.016, 0.0), t0)
						_sph(parts, 0.012, Vector3(1.0, 0.4, 1.0), at + Vector3(0.012, 0.024, 0.0), t1, true)
				"potato":
					_cyl(parts, 0.13, 0.012, Vector3(0.0, -0.035, 0.0), Vector3.ZERO, wood)
					_torus(parts, 0.13, 0.008, Vector3(0.0, -0.03, 0.0), wood.lightened(0.12))

					for k in 2:
						var at: Vector3 = Vector3(-0.05 + 0.1 * float(k), -0.0, 0.02 - 0.04 * float(k))
						_sph(parts, 0.06, Vector3(1.25, 0.7, 0.9), at, color)
						_sph(parts, 0.048, Vector3(1.15, 0.2, 0.75), at + Vector3(0.0, 0.032, 0.0), Color(0.97, 0.92, 0.72))
						_box_rot(parts, Vector3(0.03, 0.014, 0.025), at + Vector3(0.0, 0.045, 0.0), Vector3(0.0, 0.4, 0.0), Color(0.97, 0.85, 0.35))
				"pie":
					_frustum(parts, 0.1, 0.125, 0.045, Vector3(0.0, -0.025, 0.0), Color(0.5, 0.5, 0.52))
					_sph(parts, 0.12, Vector3(1.0, 0.42, 1.0), Vector3(0.0, 0.0, 0.0), color)
					_sph(parts, 0.075, Vector3(1.0, 0.25, 1.0), Vector3(0.0, 0.03, 0.0), color.lightened(0.1))

					for k in 14:   # the crimped edge
						var ca: float = TAU * float(k) / 14.0
						_sph(parts, 0.015, Vector3(1.0, 0.6, 1.0), Vector3(cos(ca) * 0.115, -0.012, sin(ca) * 0.115), color.darkened(0.12), true)

					for k in 3:   # steam slits showing the filling
						_box_rot(parts, Vector3(0.05, 0.006, 0.01), Vector3(0.0, 0.044, -0.03 + 0.03 * float(k)), Vector3(0.0, 0.2 * float(k), 0.0), t0)

					_wedge(parts, 0.03, 0.08, 0.05, Vector3(0.09, -0.015, 0.0), t0.darkened(0.1))   # a slice cut out, showing the filling
				"flat":
					for k in 2:
						_cyl(parts, 0.13, 0.014, Vector3(0.01 * float(k), -0.03 + 0.016 * float(k), 0.01 * float(k)), Vector3.ZERO, color if k == 0 else color.lightened(0.06))

					for k in 11:   # char spots, bigger toward the edge
						var sa: float = float(k) * 2.4
						_sph(parts, 0.012 + 0.002 * float(k % 3), Vector3(1.3, 0.2, 1.0), Vector3(cos(sa) * 0.1 * sqrt(float(k + 1) / 11.0), 0.004, sin(sa) * 0.1 * sqrt(float(k + 1) / 11.0)), color.darkened(0.5), true)

					_torus(parts, 0.125, 0.007, Vector3(0.0, -0.016, 0.0), color.lightened(0.12))
				"slices":
					for k in 4:   # slices of bread leaning against each other
						_cyl(parts, 0.06, 0.02, Vector3(-0.05 + 0.05 * float(k), -0.01, 0.0), Vector3(0.0, 0.0, PI * 0.5 - 0.2), color)
						_sph(parts, 0.012, Vector3(1.0, 0.5, 1.0), Vector3(-0.04 + 0.05 * float(k), 0.0, 0.025), t0, true)
						_sph(parts, 0.01, Vector3(1.0, 0.5, 1.0), Vector3(-0.045 + 0.05 * float(k), -0.012, -0.02), t0.darkened(0.1), true)

					_cyl(parts, 0.13, 0.012, Vector3(0.0, -0.05, 0.0), Vector3.ZERO, wood)
				"cakes":
					_cyl(parts, 0.14, 0.012, Vector3(0.0, -0.05, 0.0), Vector3.ZERO, wood)

					for k in 3:
						var ca: float = TAU * float(k) / 3.0
						var at: Vector3 = Vector3(cos(ca) * 0.06, -0.03 + 0.01 * float(k), sin(ca) * 0.06)
						_cyl(parts, 0.06, 0.028, at, Vector3.ZERO, color)
						_sph(parts, 0.058, Vector3(1.0, 0.15, 1.0), at + Vector3(0.0, 0.016, 0.0), color.lightened(0.08))

						for s in 3:
							_sph(parts, 0.008, Vector3.ONE, at + Vector3(0.025 * float(s - 1), 0.028, 0.012 * float(1 - s)), t0, true)
				"omelette":
					_cyl(parts, 0.14, 0.012, Vector3(0.0, -0.05, 0.0), Vector3.ZERO, wood)
					_sph(parts, 0.1, Vector3(1.4, 0.35, 0.8), Vector3(0.0, -0.025, 0.0), color)
					_sph(parts, 0.08, Vector3(1.2, 0.3, 0.55), Vector3(0.0, -0.005, 0.0), color.lightened(0.1))

					for k in 6:
						var oa: float = float(k) * 1.1
						_box_rot(parts, Vector3(0.03, 0.004, 0.012), Vector3(cos(oa) * 0.07, 0.01, sin(oa) * 0.03), Vector3(0.0, oa, 0.0), t0)
				"fryup":
					_cyl(parts, 0.14, 0.012, Vector3(0.0, -0.05, 0.0), Vector3.ZERO, wood)

					for k in 6:   # wilted leaves
						var fa: float = float(k) * 1.1
						_sph(parts, 0.035, Vector3(1.3, 0.2, 0.8), Vector3(cos(fa) * 0.07, -0.032 + 0.006 * float(k % 2), sin(fa) * 0.06), _tone(t0, k, 0.1), true)

					_cyl(parts, 0.05, 0.008, Vector3(0.0, -0.025, 0.0), Vector3.ZERO, Color(0.97, 0.96, 0.9))   # a fried egg
					_sph(parts, 0.022, Vector3(1.0, 0.7, 1.0), Vector3(0.0, -0.014, 0.0), color)
				"fish":
					_cyl(parts, 0.15, 0.012, Vector3(0.0, -0.05, 0.0), Vector3.ZERO, wood)
					_sph(parts, 0.1, Vector3(2.2, 0.5, 0.65), Vector3(0.0, -0.025, 0.0), color)
					_sph(parts, 0.035, Vector3(1.4, 0.8, 0.7), Vector3(-0.16, -0.02, 0.0), color.darkened(0.12))
					_box_rot(parts, Vector3(0.06, 0.01, 0.06), Vector3(0.21, -0.03, 0.0), Vector3(0.0, 0.0, 0.0), color.darkened(0.2))

					for k in 3:
						_box_rot(parts, Vector3(0.012, 0.006, 0.07), Vector3(-0.05 + 0.06 * float(k), -0.0, 0.0), Vector3(0.0, 0.5, 0.0), color.darkened(0.4))

					for k in 3:   # juniper berries and sprigs
						_sph(parts, 0.012, Vector3.ONE, Vector3(-0.04 + 0.05 * float(k), 0.0, 0.05), t0, true)
						_box_rot(parts, Vector3(0.05, 0.004, 0.006), Vector3(-0.02 + 0.05 * float(k), 0.0, -0.05), Vector3(0.0, 0.5, 0.0), t1)
				"salted":
					_cyl(parts, 0.15, 0.012, Vector3(0.0, -0.05, 0.0), Vector3.ZERO, wood)
					_sph(parts, 0.1, Vector3(2.0, 0.4, 0.65), Vector3(0.0, -0.032, 0.0), color)

					for k in 12:   # a crust of salt crystals
						var sa: float = float(k) * 2.4
						_sph(parts, 0.008, Vector3.ONE, Vector3(-0.12 + 0.022 * float(k), -0.006, 0.03 * sin(sa)), Color(0.96, 0.96, 0.93), true)
				"strips":
					_box(parts, Vector3(0.28, 0.012, 0.18), Vector3(0.0, -0.05, 0.0), wood)

					for k in 5:
						_box_rot(parts, Vector3(0.24 - 0.02 * float(k % 2), 0.012, 0.028), Vector3(0.0, -0.036 + 0.002 * float(k % 2), -0.07 + 0.035 * float(k)), Vector3(0.0, 0.04 * float(k - 2), 0.0), _tone(color, k, 0.15))
				"balls":
					for k in 18:   # a dry handful of wrinkled berries
						var ba: float = float(k) * 2.4
						var br: float = 0.07 * sqrt(float(k) / 18.0)
						_sph(parts, 0.016, Vector3(1.0, 0.8, 1.0), Vector3(cos(ba) * br, -0.05 + 0.025 * (1.0 - br / 0.07), sin(ba) * br), _tone(color, k, 0.18), true)
				"fritters":
					_cyl(parts, 0.14, 0.012, Vector3(0.0, -0.05, 0.0), Vector3.ZERO, wood)

					for k in 3:
						var ca: float = TAU * float(k) / 3.0 + 0.3
						var at: Vector3 = Vector3(cos(ca) * 0.06, -0.025, sin(ca) * 0.06)
						_sph(parts, 0.05, Vector3(1.0, 0.5, 1.0), at, _tone(color, k, 0.12))
						_sph(parts, 0.012, Vector3(1.0, 0.5, 1.0), at + Vector3(0.015, 0.02, 0.0), color.darkened(0.3), true)

					_sph(parts, 0.02, Vector3(1.0, 0.25, 1.0), Vector3(0.0, -0.035, 0.0), t0, true)
				"cactus":
					_cyl(parts, 0.14, 0.012, Vector3(0.0, -0.05, 0.0), Vector3.ZERO, wood)

					for k in 7:
						var xa: float = float(k) * 0.9
						var xa2: float = 0.3 * float(k) - 0.9
						_box_rot(parts, Vector3(0.14, 0.012, 0.02), Vector3(0.0, -0.034 + 0.003 * float(k % 2), 0.0), Vector3(0.0, xa2, 0.0), _tone(color, k, 0.12))
						_sph(parts, 0.006, Vector3.ONE, Vector3(cos(xa2) * 0.05, -0.026, -sin(xa2) * 0.05), Color(0.95, 0.9, 0.7), true)
				"pot":
					_sph(parts, 0.075, Vector3(1.0, 0.8, 1.0), Vector3(0.0, -0.015, 0.0), Color(0.55, 0.36, 0.22))
					_cyl(parts, 0.055, 0.02, Vector3(0.0, 0.04, 0.0), Vector3.ZERO, Color(0.5, 0.32, 0.2))
					_sph(parts, 0.05, Vector3(1.0, 0.4, 1.0), Vector3(0.0, 0.045, 0.0), color)
					_box_rot(parts, Vector3(0.12, 0.006, 0.01), Vector3(0.0, 0.058, 0.0), Vector3(0.0, 0.3, 0.0), color.lightened(0.15))

					for k in 3:
						_sph(parts, 0.012, Vector3.ONE, Vector3(0.1, -0.05, 0.03 * float(k - 1)), Color(0.55, 0.38, 0.2), true)
				"shells":
					_bowl(parts, wood)
					_cyl(parts, 0.103, 0.012, Vector3(0.0, -0.004, 0.0), Vector3.ZERO, color)

					for k in 6:
						var sa: float = float(k) * 1.1
						_sph(parts, 0.028, Vector3(1.4, 0.5, 0.9), Vector3(cos(sa) * 0.06, 0.012, sin(sa) * 0.06), Color(0.14, 0.15, 0.24), true)
						_sph(parts, 0.015, Vector3(1.2, 0.4, 0.7), Vector3(cos(sa) * 0.06, 0.02, sin(sa) * 0.06), Color(0.95, 0.62, 0.25), true)
				"dough":
					# Raw flat dough (unbaked flatbreads): two pale rounds on a floured board, no char, a dusting of flour and finger dimples; t0 is a topping (wild garlic).
					_box(parts, Vector3(0.3, 0.014, 0.22), Vector3(0.0, -0.05, 0.0), wood)

					for k in 2:
						_cyl(parts, 0.085, 0.012, Vector3(-0.055 + 0.11 * float(k), -0.037, 0.01 * float(k)), Vector3.ZERO, color if k == 0 else color.lightened(0.05))

					for k in 3:
						_sph(parts, 0.012, Vector3(1.4, 0.2, 1.0), Vector3(-0.08 + 0.065 * float(k), -0.03, -0.02 + 0.015 * float(k % 2)), t0 if tints.size() > 0 else color.darkened(0.1), true)

					_box(parts, Vector3(0.06, 0.016, 0.05), Vector3(0.1, -0.042, -0.07), Color(0.96, 0.94, 0.9))
				"links":
					# A string of sausages in their casings lying on a board, twisted between links.
					_box(parts, Vector3(0.3, 0.014, 0.16), Vector3(0.0, -0.05, 0.0), wood)

					for k in 4:
						var at: Vector3 = Vector3(-0.1 + 0.067 * float(k), -0.025, 0.02 * float(k % 2) - 0.01)
						_sph(parts, 0.03, Vector3(1.1, 0.55, 0.55), at, _tone(color, k, 0.08), true)
						_box(parts, Vector3(0.012, 0.01, 0.01), at + Vector3(0.034, 0.0, 0.0), color.darkened(0.25))
				"platter":
					# A serving platter of several foods (one portion per piece): a round wooden platter with a cluster of pieces in each of the tints.
					_cyl(parts, 0.16, 0.016, Vector3(0.0, -0.05, 0.0), Vector3.ZERO, wood)
					var foods: Array = [color] + tints

					for k in mini(foods.size(), 4):
						var pa: float = TAU * float(k) / float(mini(foods.size(), 4)) + 0.4
						var at: Vector3 = Vector3(cos(pa) * 0.07, -0.025, sin(pa) * 0.07)
						var food_c: Color = foods[k]
						_sph(parts, 0.035, Vector3(1.2, 0.6, 0.9), at, food_c, true)
						_box_rot(parts, Vector3(0.04, 0.02, 0.025), at + Vector3(0.02, -0.004, 0.025), Vector3(0.0, pa, 0.0), food_c.darkened(0.12))
				"board":
					# A wooden serving board with a handle (charcuterie, ploughman's, tavern supper): long, with a cluster of pieces in each of the tints in a row.
					_box(parts, Vector3(0.32, 0.02, 0.18), Vector3(0.0, -0.05, 0.0), wood)
					_box(parts, Vector3(0.07, 0.02, 0.05), Vector3(0.19, -0.05, 0.0), wood.darkened(0.08))
					var spread: Array = [color] + tints

					for k in mini(spread.size(), 4):
						var at: Vector3 = Vector3(-0.11 + 0.075 * float(k), -0.03, 0.02 * float(k % 2) - 0.01)
						var piece_c: Color = spread[k]
						_sph(parts, 0.034, Vector3(1.0, 0.6, 1.1), at, piece_c, true)
						_box(parts, Vector3(0.04, 0.02, 0.03), at + Vector3(0.0, -0.004, 0.045), piece_c.darkened(0.12))
				_:
					_bowl(parts, wood)
					_fill(parts, color, [], false)
		"tallow":
			# A lump of rendered fat (ref: tallow blocks and candle-maker's suet cakes): a pale, waxy, slightly yellowed rounded slab with a smooth top, a flat poured base, a small chip knocked off one corner.
			_sph(parts, 0.09, Vector3(1.0, 0.5, 0.75), Vector3(0.0, -0.03, 0.0), color.darkened(0.06))
			_sph(parts, 0.085, Vector3(1.0, 0.38, 0.72), Vector3(0.0, -0.012, 0.0), color)
			_sph(parts, 0.03, Vector3(1.4, 0.3, 1.0), Vector3(0.02, 0.01, 0.01), color.lightened(0.15), true)
			_sph(parts, 0.018, Vector3(1.0, 0.6, 1.0), Vector3(0.08, -0.03, 0.05), color.darkened(0.18), true)
		"strap":
			# A rolled leather strap (ref: coiled belt leather and bridle straps): a flat brown strip rolled into a coil, a pale cut edge, a stitched line and a free end hanging out.
			for k in 4:
				_torus(parts, 0.045 + 0.011 * float(k), 0.007, Vector3(0.0, -0.03 + 0.012 * float(k), 0.0), _tone(color, k, 0.1))

			_cyl(parts, 0.04, 0.05, Vector3(0.0, -0.01, 0.0), Vector3.ZERO, color.darkened(0.25))
			_box_rot(parts, Vector3(0.14, 0.006, 0.022), Vector3(0.1, -0.04, 0.04), Vector3(0.0, 0.3, 0.0), color)
			_box_rot(parts, Vector3(0.14, 0.002, 0.004), Vector3(0.1, -0.036, 0.04), Vector3(0.0, 0.3, 0.0), color.lightened(0.4))
		"soap":
			# A bar of soap (ref: hand-made tallow and ash soap): an off-white rounded block with a stamped oval and a slightly translucent look, worn corners.
			_box(parts, Vector3(0.12, 0.04, 0.07), Vector3(0.0, -0.035, 0.0), color)
			_sph(parts, 0.03, Vector3(1.8, 0.7, 1.4), Vector3(0.0, -0.014, 0.0), color.lightened(0.1))
			_sph(parts, 0.018, Vector3(2.0, 0.2, 1.2), Vector3(0.0, -0.01, 0.0), color.darkened(0.2), true)
			_box(parts, Vector3(0.12, 0.006, 0.07), Vector3(0.0, -0.057, 0.0), color.darkened(0.12))
		"butter":
			# A block of butter (ref: hand-pressed butter on a board): a pale yellow brick with one slice cut off and a wavy pattern pressed in the top, resting on a small wooden board.
			_box(parts, Vector3(0.18, 0.012, 0.13), Vector3(0.0, -0.06, 0.0), Color(0.5, 0.34, 0.19))
			_box(parts, Vector3(0.12, 0.05, 0.07), Vector3(-0.015, -0.03, 0.0), color)
			_box(parts, Vector3(0.02, 0.05, 0.07), Vector3(0.07, -0.03, 0.0), color.lightened(0.08))

			for k in 4:
				_box(parts, Vector3(0.1, 0.003, 0.004), Vector3(-0.015, -0.003, -0.025 + 0.017 * float(k)), color.darkened(0.12))
		"cheese":
			# A wheel of cheese with a wedge cut out (ref: farmhouse hard cheeses): a thick round wheel with a darker rind, the cut face a paler yellow with a few holes, the wedge lying beside it.
			_cyl(parts, 0.09, 0.07, Vector3(0.0, -0.025, 0.0), Vector3.ZERO, color.darkened(0.15))
			_cyl(parts, 0.086, 0.074, Vector3(0.0, -0.025, 0.0), Vector3.ZERO, color)
			_wedge(parts, 0.07, 0.09, 0.07, Vector3(0.0, -0.025, 0.0), color.lightened(0.15))

			for k in 3:
				_sph(parts, 0.009, Vector3(1.0, 1.0, 0.4), Vector3(0.0, -0.03 + 0.012 * float(k % 2), 0.0), color.darkened(0.35), true)
		"crab_live":
			# A shore crab walking sideways (refs: Carcinus maenas photographs): a broad flat dark-green carapace, two stalked eyes, two raised claws held forward, four legs a side angled out and down, orange at the claws.
			_sph(parts, 0.05, Vector3(1.25, 0.42, 1.0), Vector3(0.0, -0.035, 0.0), color)
			_sph(parts, 0.04, Vector3(1.2, 0.3, 0.9), Vector3(0.0, -0.022, 0.0), color.lightened(0.15))

			for side in [-1.0, 1.0]:
				_sph(parts, 0.007, Vector3.ONE, Vector3(side * 0.02, -0.012, -0.045), Color(0.05, 0.05, 0.05), true)
				_box_rot(parts, Vector3(0.04, 0.006, 0.012), Vector3(side * 0.075, -0.02, -0.055), Vector3(0.0, side * -0.7, 0.0), color.darkened(0.1))
				_sph(parts, 0.022, Vector3(1.2, 0.8, 1.5), Vector3(side * 0.11, -0.018, -0.085), Color(0.75, 0.4, 0.18), true)

				for k in 4:
					_box_rot(parts, Vector3(0.055, 0.005, 0.008), Vector3(side * (0.085 + 0.004 * float(k)), -0.045, -0.02 + 0.02 * float(k)), Vector3(0.0, side * (0.3 + 0.1 * float(k)), side * -0.35), color.darkened(0.2))
		"nest":
			# A ground nest (refs: gull and wader scrapes lined with dry grass): a shallow ring of dry grass stems and bits of seaweed round a hollow, with three speckled pale eggs in it.
			for k in 12:
				var na: float = TAU * float(k) / 12.0
				_box_rot(parts, Vector3(0.1, 0.01, 0.014), Vector3(cos(na) * 0.075, -0.045 + 0.006 * float(k % 3), sin(na) * 0.075), Vector3(0.0, -na + PI * 0.5, 0.0), _tone(color, k, 0.2))

			_cyl(parts, 0.06, 0.01, Vector3(0.0, -0.058, 0.0), Vector3.ZERO, color.darkened(0.3))

			for k in (0 if bits.has("empty") else 3):   # bits "empty": an inland nest out of its laying season (nest_view.gd)
				var ea: float = TAU * float(k) / 3.0 + 0.4
				_sph(parts, 0.026, Vector3(1.0, 1.28, 1.0), Vector3(cos(ea) * 0.025, -0.04, sin(ea) * 0.025), Color(0.82, 0.78, 0.6), true)
				_sph(parts, 0.004, Vector3.ONE, Vector3(cos(ea) * 0.03, -0.022, sin(ea) * 0.02), Color(0.35, 0.27, 0.15), true)
		"jug":
			# A fired clay jug (refs: medieval and Roman one-handled jugs): a round belly narrowing to a short neck with a flared lip, a flat foot, a loop handle from lip to shoulder, a darker band at the shoulder,
			# the glaze-free orange-brown clay slightly mottled.
			_sph(parts, 0.085, Vector3(1.0, 1.05, 1.0), Vector3(0.0, -0.02, 0.0), color)
			_sph(parts, 0.07, Vector3(1.0, 0.7, 1.0), Vector3(0.0, 0.04, 0.0), _tone(color, 2, 0.08))
			_cyl(parts, 0.04, 0.07, Vector3(0.0, 0.1, 0.0), Vector3.ZERO, color.darkened(0.05))
			_torus(parts, 0.045, 0.012, Vector3(0.0, 0.14, 0.0), color.lightened(0.08))
			_cyl(parts, 0.06, 0.012, Vector3(0.0, -0.1, 0.0), Vector3.ZERO, dark)
			_torus(parts, 0.075, 0.007, Vector3(0.0, 0.045, 0.0), dark)

			for k in 5:   # the loop handle: a curve of small balls from the lip down to the shoulder
				var ha: float = PI * 0.5 * float(k) / 4.0
				_sph(parts, 0.014, Vector3.ONE, Vector3(0.05 + sin(ha) * 0.055, 0.13 - (1.0 - cos(ha)) * 0.1 - 0.0 * float(k), 0.0), color.darkened(0.1), true)
		"candle":
			# A dipped tallow candle (refs: hand-dipped tallow candles): a slightly tapering irregular cream column, drips frozen down one side, a short dark wick; bits "lit": a small flame on the wick.
			_cyl_taper(parts, 0.022, 0.016, 0.22, Vector3(0.0, 0.0, 0.0), color)
			_cyl(parts, 0.025, 0.012, Vector3(-0.1, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), color.darkened(0.08))
			_sph(parts, 0.008, Vector3(1.2, 0.8, 0.8), Vector3(0.0, 0.0, 0.016), color.lightened(0.12), true)
			_sph(parts, 0.006, Vector3(1.5, 0.7, 0.7), Vector3(0.05, 0.0, 0.015), color.lightened(0.1), true)
			_box(parts, Vector3(0.025, 0.003, 0.003), Vector3(0.122, 0.0, 0.0), Color(0.1, 0.07, 0.05))

			if bits.has("lit"):
				_sph(parts, 0.012, Vector3(1.9, 0.8, 0.8), Vector3(0.14, 0.0, 0.0), Color(1.0, 0.75, 0.2), true)
		"lantern":
			# A carried lantern (buildables plan B4), all metal with no glass (Dave 20 Dec 2026: "simple, hooded lanterns that are all metal and don't have any
			# glass. They can have shutters"; "they were called Paul Revere lanterns"): a pierced sheet-metal drum, a cone hood with a ring on top, a door
			# (the shutter) on the front and a base plate; the fist holds the ring. Tin, or iron (bits "metal"). Upright along y, about 0.3 m.
			# Lit, the punched holes show the flame as warm points; gone out (bits "dark"), the holes are black and the hood sooty.
			var unlit: bool = bits.has("dark")
			_cyl(parts, LANTERN_DRUM_R, 0.17, Vector3(0.0, 0.0, 0.0), Vector3.ZERO, color)   # the pierced drum
			_metal(parts, 0.7, 0.6 if bits.has("metal") else 0.25)   # iron dark and metallic; tin pale and duller, so the two differ at night (Lane A on #2727)
			var hole: Color = Color(0.05, 0.04, 0.035) if unlit else Color(1.0, 0.55, 0.1)   # lit: deep orange, so it shows on pale tin too

			for spot in (lantern_holes() if unlit else []):   # lit, held_item.gd draws the glowing holes; a look hole under them won over the glow (Lane A on #2727)
				var punched: BoxMesh = BoxMesh.new()
				punched.size = LANTERN_HOLE
				parts.append([punched, spot, hole])

			_box(parts, Vector3(0.07, 0.13, 0.008), Vector3(0.0, 0.0, 0.079), color.darkened(0.15))   # the door: the shutter on the front
			_box(parts, Vector3(0.006, 0.13, 0.012), Vector3(-0.036, 0.0, 0.08), color.darkened(0.4))   # its hinge
			_box(parts, Vector3(0.012, 0.012, 0.014), Vector3(0.03, 0.0, 0.086), color.darkened(0.4))   # its latch
			_cyl(parts, 0.08, 0.01, Vector3(0.0, -0.09, 0.0), Vector3.ZERO, color.darkened(0.2))   # the base plate
			_frustum(parts, 0.08, 0.012, 0.1, Vector3(0.0, 0.135, 0.0), color.darkened(0.5 if unlit else 0.1))   # the tall cone hood, pierced too
			_torus_v(parts, 0.025, 0.004, Vector3(0.0, 0.2, 0.0), color.darkened(0.2))   # the ring to carry or hang it

			if unlit:
				_cyl(parts, 0.077, 0.03, Vector3(0.0, 0.07, 0.0), Vector3.ZERO, Color(0.06, 0.05, 0.04))   # a band of soot under the hood
		"pane":
			# A horn pane (buildables plan B4): a thin scraped plate of horn, warm and cloudy, a little curled, with a darker rim.
			_box(parts, Vector3(0.12, 0.004, 0.16), Vector3(0.0, 0.0, 0.0), color)
			_box(parts, Vector3(0.124, 0.005, 0.008), Vector3(0.0, 0.0, 0.08), color.darkened(0.25))
			_box(parts, Vector3(0.124, 0.005, 0.008), Vector3(0.0, 0.0, -0.08), color.darkened(0.25))
		"bar":
			# A trail-mix bar: a bar of oats and syrup with nuts, raisins, seeds and dried fruit pressed into it.
			_box(parts, Vector3(0.2, 0.035, 0.07), Vector3(0.0, -0.04, 0.0), color)
			for k in bits.size() * 3:
				var at: Vector3 = Vector3(-0.08 + 0.027 * float(k % 7), -0.018, -0.025 + 0.025 * float(k % 3))
				_sph(parts, 0.016, Vector3(1.0, 0.8, 1.0), at, Color.html(str(bits[k % bits.size()])))
		"joint":
			# A roast joint on the bone: a browned, glazed lump of meat with the bone showing at each end.
			_sph(parts, 0.1, Vector3(1.3, 0.8, 0.9), Vector3(0.0, -0.02, 0.0), color)
			_sph(parts, 0.06, Vector3(1.2, 0.5, 0.8), Vector3(0.0, 0.03, 0.0), color.lightened(0.15))
			_cyl(parts, 0.014, 0.12, Vector3(-0.17, -0.02, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.9, 0.87, 0.78))
			_sph(parts, 0.025, Vector3.ONE, Vector3(-0.23, -0.02, 0.015), Color(0.9, 0.87, 0.78))
			_sph(parts, 0.025, Vector3.ONE, Vector3(-0.23, -0.02, -0.015), Color(0.9, 0.87, 0.78))
			_cyl(parts, 0.014, 0.1, Vector3(0.16, -0.02, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.9, 0.87, 0.78))
		"ingot":
			# A cast bar: a trapezoid block (wider on top than at the foot), a flat top face and a stamped mark.
			_box(parts, Vector3(0.15, 0.03, 0.05), Vector3(0.0, -0.045, 0.0), color)
			_box(parts, Vector3(0.14, 0.02, 0.06), Vector3(0.0, -0.02, 0.0), light)
			_box(parts, Vector3(0.05, 0.004, 0.02), Vector3(0.0, -0.008, 0.0), dark)
		"block":
			# A dressed stone block, 2:1:1: a chiselled lighter face with a darker border margin, a plinth line near the foot and a chipped corner.
			_box(parts, Vector3(0.2, 0.1, 0.1), Vector3(0.0, -0.02, 0.0), color)
			_box(parts, Vector3(0.208, 0.012, 0.108), Vector3(0.0, -0.06, 0.0), dark)
			_box(parts, Vector3(0.18, 0.012, 0.08), Vector3(0.0, 0.034, 0.0), light)
			_box(parts, Vector3(0.14, 0.004, 0.05), Vector3(0.0, 0.041, 0.0), _tone(color, 3, 0.1))
			_box(parts, Vector3(0.025, 0.025, 0.025), Vector3(0.095, 0.035, 0.045), dark)
		"brick":
			# A fired brick, about 3:1.4:1: a paler top face with the shallow hollow (frog) pressed into it, a darker burnt end and a rough sandy edge.
			_box(parts, Vector3(0.15, 0.05, 0.07), Vector3(0.0, -0.02, 0.0), color)
			_box(parts, Vector3(0.13, 0.008, 0.055), Vector3(0.0, 0.009, 0.0), light)
			_box(parts, Vector3(0.09, 0.004, 0.032), Vector3(0.0, 0.0125, 0.0), dark)
			_box(parts, Vector3(0.02, 0.05, 0.072), Vector3(0.07, -0.02, 0.0), dark)
		"pile":
			# A heap of loose small stuff (mortar, tar, rot): a low mound with a lumpy top, a few bigger lumps and crumbs scattered round the foot.
			_sph(parts, 0.15, Vector3(1.0, 0.42, 1.0), Vector3(0.0, -0.03, 0.0), color)
			_sph(parts, 0.09, Vector3(1.0, 0.6, 1.0), Vector3(0.0, 0.0, 0.0), _tone(color, 1, 0.1))
			_sph(parts, 0.06, Vector3(1.0, 0.7, 1.0), Vector3(0.07, 0.03, 0.03), light)
			_sph(parts, 0.05, Vector3(1.0, 0.7, 1.0), Vector3(-0.06, 0.02, -0.05), dark)
			for k in 6:
				var a: float = TAU * float(k) / 6.0 + 0.3
				_sph(parts, 0.016, Vector3(1.0, 0.7, 1.0), Vector3(cos(a) * 0.17, -0.06, sin(a) * 0.17), _tone(color, k, 0.15))
		"clump":
			# A fist-sized clump of earth (soil, clay): a few lumpy chunks pressed together in two shades, a few crumbs round the foot.
			var lumps: Array = [[0.0, 0.0, 0.0, 0.034, 0.8], [0.035, 0.0, 0.012, 0.026, 0.7], [-0.03, 0.0, 0.02, 0.028, 0.75], [0.008, 0.0, -0.034, 0.027, 0.7],
				[-0.022, 0.0, -0.024, 0.022, 0.8], [0.014, 0.024, 0.006, 0.024, 0.8], [-0.012, 0.022, 0.014, 0.02, 0.85]]

			for k in range(lumps.size()):
				var l: Array = lumps[k]
				var shade: Color = [color, dark, color.lightened(0.1), color.darkened(0.15), color.lightened(0.05)][k % 5]
				_sph(parts, float(l[3]), Vector3(1.0 + 0.12 * float(k % 3), float(l[4]), 1.0 - 0.1 * float(k % 2)), Vector3(float(l[0]), float(l[1]) - 0.015, float(l[2])), shade)

			for k in range(7):
				var a: float = float(k) * 2.4 + 0.5
				var r: float = 0.05 + 0.012 * float(k % 3)
				_sph(parts, 0.007 + 0.002 * float(k % 2), Vector3(1.0, 0.7, 1.0), Vector3(cos(a) * r, -0.026, sin(a) * r), dark if k % 2 == 0 else color)
		"grit":
			# A handful of sand or gravel: a low scatter of small grains or stones, no smooth dome.
			var stones: int = 34
			var gravel: bool = color.get_luminance() < 0.6

			if not gravel:
				_sph(parts, 0.05, Vector3(1.0, 0.18, 1.0), Vector3(0.0, -0.024, 0.0), color.darkened(0.1))

			for k in range(stones):
				var a: float = float(k) * 2.4
				var r: float = 0.01 + 0.045 * sqrt(float(k) / float(stones))
				var grain: float = (0.008 + 0.004 * float((k * 7) % 4)) if gravel else (0.006 + 0.002 * float((k * 5) % 3))
				var shade: Color = [color, dark, light, color.darkened(0.12), color.lightened(0.08)][(k * 3) % 5]
				var at: Vector3 = Vector3(cos(a) * r, -0.026 + grain * 0.5 + (0.012 if k < 6 else 0.0), sin(a) * r)

				if gravel:
					_box_rot(parts, Vector3(grain * 2.0, grain * 1.3, grain * 1.7), at, Vector3(float(k) * 0.7, float(k) * 1.3, float(k) * 0.4), shade)
				else:
					_sph(parts, grain, Vector3(1.0, 0.6, 1.0), at, shade)
		"chunk":
			# A lump: three or four irregular blobs of different sizes, a lighter top face and a dark shadowed side.
			_sph(parts, 0.08, Vector3(1.0, 0.8, 1.1), Vector3(0.0, -0.02, 0.0), color)
			_sph(parts, 0.055, Vector3(1.0, 0.8, 1.0), Vector3(0.08, -0.03, 0.04), dark)
			_sph(parts, 0.05, Vector3(1.0, 0.9, 1.0), Vector3(-0.05, -0.02, 0.07), light)
			_sph(parts, 0.04, Vector3(1.2, 0.7, 1.0), Vector3(0.02, 0.025, -0.04), _tone(color, 1, 0.12))
			_sph(parts, 0.03, Vector3(1.0, 0.8, 1.0), Vector3(-0.07, -0.04, -0.04), dark)
		"bundle":
			# A tied bundle of rods or roots: a bunch of parallel round stems with uneven ends, bound near each end with a twist of cord.
			for k in 7:
				var a: float = TAU * float(k) / 7.0
				var off_y: float = sin(a) * 0.03 if k < 6 else 0.0
				var off_z: float = cos(a) * 0.03 if k < 6 else 0.0
				_cyl(parts, 0.018, 0.34 + 0.03 * float(k % 3), Vector3(0.015 * float((k * 2) % 3 - 1), off_y, off_z), Vector3(0.0, 0.0, PI * 0.5), _tone(color, k, 0.1))

			_torus_v(parts, 0.04, 0.008, Vector3(-0.09, 0.0, 0.0), Color(0.72, 0.62, 0.38))
			_torus_v(parts, 0.04, 0.008, Vector3(0.09, 0.0, 0.0), Color(0.72, 0.62, 0.38))
		"wood_round":
			# A wooden block (Dave 4 Nov 2026, BUG-014: a short intact log section with bark, not firewood): a round of trunk lying on its side,
			# dark bark all round, pale end grain on both cut faces with a darker heart and one growth ring.
			_cyl(parts, 0.09, 0.2, Vector3.ZERO, Vector3(0.0, 0.0, PI * 0.5), color)
			var grain: Color = Color(0.76, 0.6, 0.4)
			for sx in [-1.0, 1.0]:
				_cyl(parts, 0.084, 0.006, Vector3(sx * 0.1, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), grain)
				_cyl(parts, 0.05, 0.008, Vector3(sx * 0.1, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), grain.darkened(0.12))
				_cyl(parts, 0.015, 0.01, Vector3(sx * 0.1, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), dark)
			# Bark ridges: dark furrows running along the round, uneven in length, so from above it reads as barked wood, not a smooth box (picture check 4 Nov).
			for k in 7:
				var turn: float = float(k) * TAU / 7.0 + 0.2
				var ridge: float = 0.16 + 0.03 * float((k * 3) % 3)
				_box_rot(parts, Vector3(ridge, 0.012, 0.014), Vector3(0.006 * float(k % 3 - 1), cos(turn) * 0.088, sin(turn) * 0.088), Vector3(turn, 0.0, 0.0), dark.darkened(0.1 * float(k % 2)))
			_sph(parts, 0.016, Vector3(1.2, 0.5, 1.0), Vector3(0.03, 0.087, 0.012), dark.darkened(0.25), true)   # a knot where a branch was

			if bits.has("large"):   # a large block (3 Dec 2026 audit: the small one scaled, so the icons matched): half as long again for its girth
				for k in parts.size():
					parts[k][1] = Transform3D(Basis.from_scale(Vector3(1.6, 1.0, 1.0)), Vector3.ZERO) * (parts[k][1] as Transform3D)
		"split_wood":
			# Split firewood: a small stack of wedge billets, bark on the rounded back, a pale cut face on the split side and on each end.
			for k in 6:
				var row: int = k / 3
				var col: int = k % 3
				var len_k: float = 0.36 + 0.03 * float((k * 2) % 3)
				var at: Vector3 = Vector3(0.012 * float((k * 2) % 3 - 1), -0.045 + 0.05 * float(row), (float(col) - 1.0) * 0.055 + 0.026 * float(row))
				if bits.has("charred"):   # charcoal wood (Lane A 3 Dec: the first try baked grey-brown): near-black billets with charcoal's silvery sheen, the grain as faint grey lines, broken lumpy ends
					_box(parts, Vector3(len_k, 0.045, 0.05), at, _tone(color, k, 0.25))
					_metal(parts, 0.55, 0.35)
					_box(parts, Vector3(len_k - 0.04, 0.003, 0.004), at + Vector3(0.0, 0.0235, 0.0), color.lightened(0.18))   # one grain line: 6 billets x 4 boxes = 288 triangles

					for end in [-1.0, 1.0]:
						_box_rot(parts, Vector3(0.03, 0.036, 0.04), at + Vector3(end * (len_k * 0.5 + 0.006), 0.003 * end, 0.004), Vector3(0.3 * end, 0.4, 0.25 * end), _tone(color, k + 3, 0.25))
						_metal(parts, 0.55, 0.35)

					continue

				_box(parts, Vector3(len_k, 0.045, 0.05), at, _tone(color, k, 0.1))
				_box(parts, Vector3(len_k - 0.01, 0.01, 0.046), at + Vector3(0.0, 0.026, 0.0), _tone(light, k, 0.05))
				_box(parts, Vector3(0.008, 0.043, 0.048), at + Vector3(len_k * 0.5, 0.0, 0.0), light)
		"sticks":
			# Kindling: a loose handful of thin dry sticks fanned a little, different lengths, no cord.
			for k in 9:
				var fan: float = (float(k) - 4.0) * 0.07
				var len_k: float = 0.3 + 0.04 * float((k * 5) % 4)
				_cyl(parts, 0.007 + 0.002 * float(k % 3), len_k, Vector3(0.01 * float((k * 2) % 3 - 1), 0.012 * float(k % 3) - 0.01, (float(k) - 4.0) * 0.012), Vector3(0.0, fan, PI * 0.5), _tone(color, k, 0.14))
			_cyl(parts, 0.008, 0.1, Vector3(-0.1, -0.025, 0.03), Vector3(0.0, 0.5, PI * 0.5), light)
		"bandage":
			# A herb bandage: a roll of unbleached linen lying on its side, the wound turns showing as rings on the ends, rounded rims, a long loose tail
			# unrolled across the ground with a frayed end, and a green herb stain soaked into the tail (picture check 4 Nov: the small pale roll
			# read as a white block; Art_Direction: soft cloth, lived-in).
			var cy: float = -0.024
			_cyl(parts, 0.036, 0.1, Vector3(0.0, cy, 0.0), Vector3(PI * 0.5, 0.0, 0.0), color)
			for side in [-1.0, 1.0]:
				_torus_v(parts, 0.033, 0.004, Vector3(0.0, cy, side * 0.049), color.darkened(0.05))
				for k in 3:
					_torus_v(parts, 0.009 + 0.008 * float(k), 0.0025, Vector3(0.0, cy, side * 0.0505), color.darkened(0.28))
			_box_rot(parts, Vector3(0.09, 0.004, 0.09), Vector3(0.075, -0.054, 0.0), Vector3(0.0, 0.0, -0.08), color.darkened(0.05))
			_box_rot(parts, Vector3(0.07, 0.004, 0.088), Vector3(0.15, -0.055, 0.01), Vector3(0.0, 0.2, 0.0), color.darkened(0.08))
			for k in 6:
				_box_rot(parts, Vector3(0.016, 0.003, 0.004), Vector3(0.19, -0.055, -0.03 + 0.013 * float(k)), Vector3(0.0, 0.3 * float(k % 3 - 1), 0.0), color.darkened(0.2))   # frayed threads
			_sph(parts, 0.018, Vector3(1.4, 0.15, 1.0), Vector3(0.1, -0.055, 0.012), Color(0.5, 0.6, 0.32), true)
		"roots":
			# A handful of dug roots tied at the crown: five wandering roots that taper from thumb-thick to a thread, each bending as it goes,
			# fine hair rootlets off the sides, pale knife-cut ends at the crown, clods of dark soil still clinging, a twist of cord round the knot
			# (Art_Direction: believable organic forms, lived-in imperfection, rich earthy colour rather than grey-brown).
			var cut_end: Color = Color(0.78, 0.64, 0.44)
			var soil: Color = Color(0.2, 0.14, 0.09)
			for k in 5:
				var fan: float = (float(k) - 2.0) * 0.32
				var wave: float = 0.6 + 0.35 * float(k % 3)
				var at: Vector3 = Vector3(-0.08, 0.004 * float(k % 2), (float(k) - 2.0) * 0.008)
				var thick: float = 0.016 - 0.002 * float(k % 2)
				var heading: float = fan
				_sph(parts, thick * 1.05, Vector3(0.4, 1.0, 1.0), at - Vector3(0.004, 0.0, 0.0), cut_end, true)
				for seg in 4:
					heading += sin(float(seg) * wave + float(k)) * 0.35
					var step: float = 0.075 - 0.01 * float(seg)
					var to: Vector3 = at + Vector3(cos(heading) * step, -0.004 * float(seg), sin(heading) * step)
					var front: float = thick * (1.0 - 0.24 * float(seg + 1))
					_root_seg(parts, thick * (1.0 - 0.24 * float(seg)), maxf(front, 0.0025), at, to, _tone(color, k * 4 + seg, 0.12))
					if seg > 0 and (k + seg) % 2 == 0:
						var side: float = 1.0 if (k + seg) % 4 == 0 else -1.0
						_root_seg(parts, 0.0025, 0.001, at, at + Vector3(cos(heading + side * 1.1) * 0.035, -0.003, sin(heading + side * 1.1) * 0.035), color.lightened(0.15))
					at = to
			_torus_v(parts, 0.026, 0.006, Vector3(-0.06, 0.002, 0.0), Color(0.72, 0.62, 0.38))
			for k in 4:
				_sph(parts, 0.016 + 0.004 * float(k % 2), Vector3(1.2, 0.6, 1.0), Vector3(-0.03 + 0.03 * float(k), -0.008, 0.03 * float(k % 3 - 1)), _tone(soil, k, 0.15), true)
		"board":
			# One sawn board lying flat at its real size (BOARD_M; the ground does not enlarge it): pale cut ends with growth-ring arcs and a few
			# darker grain streaks and a knot along the top face.
			var half: float = BOARD_M.x * 0.5
			var low: float = -0.12 + BOARD_M.y * 0.5   # the underside on the drawn ground: loose items are set 0.12 m over it (InventoryView._snap_loose)
			_box(parts, BOARD_M, Vector3(0.0, low, 0.0), color)

			for end in [-1.0, 1.0]:
				_box(parts, Vector3(0.004, BOARD_M.y - 0.002, BOARD_M.z - 0.004), Vector3(end * half, low, 0.0), light)
				_box(parts, Vector3(0.005, 0.004, BOARD_M.z * 0.45), Vector3(end * (half + 0.0015), low - 0.004, 0.02 * end), dark)

			for k in 3:
				_box(parts, Vector3(0.9 - 0.2 * float(k), 0.003, 0.008), Vector3(-0.5 + 0.55 * float(k), low + BOARD_M.y * 0.5, -0.06 + 0.06 * float(k)), _tone(dark, k, 0.1))

			_box(parts, Vector3(0.03, 0.003, 0.022), Vector3(0.35, low + BOARD_M.y * 0.5, 0.04), dark.darkened(0.25))
		"planks":
			# Sawn boards stacked in a neat pile, ends slightly staggered, a pale cut end and darker grain streaks on the top board.
			for k in 5:
				var len_k: float = 0.5 - 0.03 * float((k * 3) % 4)
				_box(parts, Vector3(len_k, 0.022, 0.13), Vector3(0.012 * float((k * 2) % 3 - 1), -0.05 + 0.025 * float(k), 0.0), _tone(color, k, 0.07))
				_box(parts, Vector3(0.012, 0.02, 0.125), Vector3(len_k * 0.5 + 0.012 * float((k * 2) % 3 - 1), -0.05 + 0.025 * float(k), 0.0), light)

			_box(parts, Vector3(0.3, 0.003, 0.012), Vector3(-0.04, 0.0615, 0.03), dark)
			_box(parts, Vector3(0.22, 0.003, 0.01), Vector3(0.05, 0.0615, -0.02), dark)
			# Real sawn wood: two dark knots with a pale ring on the top board, growth-ring arcs on the cut ends, and a thin bark edge (wane) left on one board.
			for kn in [[-0.12, 0.035], [0.1, -0.04]]:
				_sph(parts, 0.012, Vector3(1.4, 0.15, 1.0), Vector3(float(kn[0]), 0.0612, float(kn[1])), light.lerp(color, 0.5), true)
				_sph(parts, 0.007, Vector3(1.3, 0.2, 1.0), Vector3(float(kn[0]), 0.062, float(kn[1])), dark.darkened(0.25), true)
			for k in 5:
				var end_x: float = (0.5 - 0.03 * float((k * 3) % 4)) * 0.5 + 0.012 * float((k * 2) % 3 - 1) + 0.0065
				for ring_k in 2:
					_box(parts, Vector3(0.002, 0.004, 0.05 - 0.02 * float(ring_k)), Vector3(end_x, -0.05 + 0.025 * float(k) - 0.004 + 0.006 * float(ring_k), 0.02 * float(k % 2 * 2 - 1)), dark)
			_box(parts, Vector3(0.36, 0.02, 0.008), Vector3(0.0, -0.025, 0.066), Color(0.32, 0.22, 0.13))
		"beams":
			# Squared timbers, three in a stack with a fourth laid across the top, pale square ends, a little uneven in length.
			_box(parts, Vector3(0.58, 0.07, 0.07), Vector3(0.0, -0.035, -0.04), color)
			_box(parts, Vector3(0.52, 0.07, 0.07), Vector3(0.03, -0.035, 0.04), dark)
			_box(parts, Vector3(0.55, 0.07, 0.07), Vector3(-0.01, 0.035, 0.0), _tone(color, 1, 0.08))
			_box(parts, Vector3(0.012, 0.066, 0.066), Vector3(0.29, -0.035, -0.04), light)
			_box(parts, Vector3(0.012, 0.066, 0.066), Vector3(0.285, 0.035, 0.0), light)
			_box(parts, Vector3(0.012, 0.066, 0.066), Vector3(-0.23, -0.035, 0.04), light)
		"hide":
			# A skin laid flat: an irregular body, four leg flaps, a neck flap and a tail, darker at the edges and hair-coloured on top.
			_sph(parts, 0.14, Vector3(1.2, 0.08, 0.8), Vector3(0.0, -0.05, 0.0), color)
			_sph(parts, 0.1, Vector3(1.1, 0.09, 0.6), Vector3(0.02, -0.04, 0.0), dark)
			for k in 4:
				var sx: float = 1.0 if k < 2 else -1.0
				var sz: float = 1.0 if k % 2 == 0 else -1.0
				_sph(parts, 0.05, Vector3(1.4, 0.1, 0.8), Vector3(sx * 0.12, -0.05, sz * 0.1), color)
			_sph(parts, 0.05, Vector3(1.4, 0.1, 0.8), Vector3(-0.2, -0.05, 0.0), color)
			_sph(parts, 0.03, Vector3(1.8, 0.1, 0.5), Vector3(0.2, -0.05, 0.0), dark)
		"whole":
			# A trap's catch carried whole (Dave 3 Dec 2026: drawn as a flat hide, the grouse the same as the bedroll): the small animal itself lying on its
			# side, head to -x. bits "bird": a plump bird with a beak, a folded wing, a fanned tail and tucked feet; "beast": a furred body, ears, four
			# legs and a tail ("brush": the fox's thick one); "alive": a bird sitting up (the live chicken). Second colour in bits: belly or breast. Body 80 + belly 48 + head 48, bird +84 (260; a long tail +12, a comb +24: a pheasant cock 296; a chick 212), beast +72 and a 12 or 48 tail (296 with the brush).
			var bird: bool = bits.has("bird")
			var alive: bool = bits.has("alive")
			var under: Color = Color.html(str(bits[bits.size() - 1])) if bits.size() > 0 and str(bits[bits.size() - 1]).begins_with("#") else light
			var tilt: float = 0.0 if alive else 1.25
			var lie: Basis = Basis.from_euler(Vector3(tilt, 0.0, 0.0))
			_sph(parts, 0.1, Vector3(1.5, 1.0, 0.95), Vector3(0.0, 0.0, 0.0), color)
			_sph(parts, 0.07, Vector3(1.3, 0.8, 0.9), lie * Vector3(0.02, -0.03, 0.0), under, true)
			var long_tail: bool = bits.has("long_tail") or bits.has("hen_tail")   # a pheasant: a long barred tail, a cock's dark green head with a red face (the grouse's is short and plain)
			var cock_head: bool = bits.has("long_tail")
			_sph(parts, 0.075 if bits.has("chick") else 0.055, Vector3(1.0, 1.0, 0.95), lie * Vector3(-0.17, 0.05 if bird else 0.02, 0.0), Color(0.12, 0.28, 0.16) if cock_head else color, true)

			if bits.has("stripe"):   # a dark band down the back (12)
				_box_rot(parts, Vector3(0.18, 0.02, 0.035), lie * Vector3(0.0, 0.095, 0.0), Vector3(tilt, 0.0, 0.0), dark)

			if bird and bits.has("comb"):   # a male: a red comb on the crown and a wattle under the beak (12 + 12)
				_box_rot(parts, Vector3(0.05, 0.035, 0.012), lie * Vector3(-0.17, 0.115, 0.0), Vector3(tilt, 0.0, 0.0), Color(0.78, 0.1, 0.08))
				_box_rot(parts, Vector3(0.018, 0.03, 0.01), lie * Vector3(-0.22, 0.0, 0.0), Vector3(tilt, 0.0, 0.0), Color(0.78, 0.1, 0.08))

			if bird and bits.has("chick"):   # a chick: a downy ball with a beak and feet, no wing or tail
				_box_rot(parts, Vector3(0.03, 0.012, 0.014), lie * Vector3(-0.225, 0.045, 0.0), Vector3(tilt, 0.0, -0.3), Color(0.9, 0.62, 0.2))

				for z in [-0.03, 0.03]:
					_box_rot(parts, Vector3(0.012, 0.07, 0.012), lie * Vector3(0.0, -0.1, z), Vector3(tilt, 0.0, 0.3), Color(0.9, 0.62, 0.2))
			elif bird:
				_box_rot(parts, Vector3(0.035, 0.014, 0.016), lie * Vector3(-0.235, 0.045, 0.0), Vector3(tilt, 0.0, -0.3), Color(0.82, 0.66, 0.3))
				_box_rot(parts, Vector3(0.16, 0.025, 0.11), lie * Vector3(0.02, 0.03, 0.06), Vector3(tilt, 0.0, -0.1), dark)

				for k in 3:
					var tail_len: float = 0.3 if long_tail else 0.12
					_box_rot(parts, Vector3(tail_len, 0.012, 0.03), lie * Vector3(0.13 + tail_len * 0.5, 0.03, (float(k) - 1.0) * 0.022), Vector3(tilt, (float(k) - 1.0) * 0.12, 0.15), dark if k != 1 else color.lightened(0.15))

				if cock_head:
					_box_rot(parts, Vector3(0.03, 0.03, 0.035), lie * Vector3(-0.19, 0.06, 0.0), Vector3(tilt, 0.0, 0.0), Color(0.75, 0.12, 0.08))

				for z in [-0.03, 0.03]:
					_box_rot(parts, Vector3(0.012, 0.07, 0.012), lie * Vector3(0.0, -0.1, z), Vector3(tilt, 0.0, 0.3), Color(0.72, 0.6, 0.35))
			else:
				for z in [-0.022, 0.022]:
					_box_rot(parts, Vector3(0.025, 0.06 if not bits.has("long_ears") else 0.1, 0.015), lie * Vector3(-0.19, 0.1, z), Vector3(tilt, 0.0, 0.35), color)

				for x in [-0.08, 0.08]:
					for z in [-0.03, 0.03]:
						_box_rot(parts, Vector3(0.022, 0.1, 0.022), lie * Vector3(x, -0.1, z), Vector3(tilt, 0.0, 0.25 * signf(x)), dark)

				if bits.has("brush"):
					_sph(parts, 0.05, Vector3(2.4, 0.8, 0.8), lie * Vector3(0.24, 0.0, 0.0), color, true)
				else:
					_box_rot(parts, Vector3(0.04, 0.04, 0.04), lie * Vector3(0.15, 0.03, 0.0), Vector3(tilt, 0.4, 0.4), under)
		"sling":
			# A sling (Lane A 3 Dec 2026: drawn as a bundle of sticks): a cupped hide pouch in the middle, a long twisted cord out each side, a finger loop
			# at the end of one and a knot at the end of the other, lying in a loose curve. 264 triangles.
			var cord: Color = Color(0.62, 0.52, 0.34)
			_sph(parts, 0.04, Vector3(1.3, 0.35, 1.0), Vector3.ZERO, color, true)
			_sph(parts, 0.03, Vector3(1.2, 0.2, 0.9), Vector3(0.0, 0.009, 0.0), color.darkened(0.25), true)   # the hollow of the pouch

			for side in [-1.0, 1.0]:
				for k in 3:
					var a: float = side * (0.15 + 0.2 * float(k))
					var at: Vector3 = Vector3(side * (0.07 + 0.08 * float(k)), 0.0, 0.03 * float(k) * float(k) * 0.5)
					_box_rot(parts, Vector3(0.085, 0.006, 0.006), at, Vector3(0.0, -a * 0.5, 0.0), _tone(cord, k, 0.08))

			for k in 4:   # the finger loop: a small square of cord at the end of the right-hand cord
				var ang: float = TAU * float(k) / 4.0
				_box_rot(parts, Vector3(0.03, 0.006, 0.006), Vector3(0.3 + 0.015 * cos(ang), 0.0, 0.07 + 0.015 * sin(ang)), Vector3(0.0, ang + PI * 0.5, 0.0), cord.darkened(0.1))

			_sph(parts, 0.009, Vector3.ONE, Vector3(-0.28, 0.0, 0.065), cord.darkened(0.15), true)   # the knot at the end of the other cord
		"felt":
			# Amadou (Lane A 3 Dec: as bark it read as a shaggy bundle): a flat, soft pad of tan-brown felt peeled from a tinder fungus, its pale underside
			# showing at the rim, faint growth bands across the top and one edge curled up. 228 triangles.
			_sph(parts, 0.125, Vector3(1.0, 0.11, 0.78), Vector3(0.0, -0.068, 0.0), color.lightened(0.22), true)
			_sph(parts, 0.12, Vector3(1.0, 0.13, 0.74), Vector3(0.0, -0.064, 0.0), color, true)
			_cyl(parts, 0.016, 0.15, Vector3(0.115, -0.052, 0.0), Vector3(PI * 0.5, 0.0, 0.0), color.darkened(0.06))
			_cyl(parts, 0.01, 0.152, Vector3(0.115, -0.052, 0.0), Vector3(PI * 0.5, 0.0, 0.0), color.lightened(0.22))

			for k in 3:
				_box_rot(parts, Vector3(0.004, 0.003, 0.12 - 0.025 * float(k)), Vector3(-0.06 + 0.045 * float(k), -0.049, 0.0), Vector3(0.0, 0.1 * float(k - 1), 0.0), color.darkened(0.15))
		"pitkit":
			# A pit trap carried (Dave 3 Dec 2026: drawn as a plain kit box): its cover rolled up, a lattice of sticks with a mat of leaves on it, tied with
			# twine; "large" and "huge" carry a second bundle of leaves, "spiked" three sharpened stakes. At most 252 triangles.
			var cord: Color = Color(0.7, 0.6, 0.38)
			_sph(parts, 0.1, Vector3(1.6, 0.3, 1.2), Vector3(0.0, 0.0, 0.0), color, true)

			for k in 4:
				_box(parts, Vector3(0.34, 0.014, 0.014), Vector3(0.0, 0.025, -0.075 + 0.05 * float(k)), Color(0.42, 0.3, 0.17))

			for x in [-0.1, 0.1]:
				_box(parts, Vector3(0.014, 0.014, 0.2), Vector3(x, 0.035, 0.0), Color(0.36, 0.25, 0.14))

			_box(parts, Vector3(0.02, 0.06, 0.22), Vector3(0.0, 0.01, 0.0), cord)

			if bits.has("large") or bits.has("huge"):
				_sph(parts, 0.07, Vector3(1.3, 0.6, 1.0), Vector3(-0.06, 0.06, 0.03), color.lightened(0.12), true)

			if bits.has("spiked"):
				for k in 3:
					var at: Vector3 = Vector3(0.0, -0.02, 0.13 + 0.025 * float(k))
					_box(parts, Vector3(0.26, 0.018, 0.018), at, Color(0.5, 0.36, 0.2))
					_box_rot(parts, Vector3(0.03, 0.013, 0.013), at + Vector3(0.14, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.25), Color(0.62, 0.48, 0.3))
		"pipe":
			# A length of pipe (Dave 3 Dec 2026: wooden, clay and copper pipes were drawn as the fishing rod): a plain tube with its dark bore showing at
			# both ends. 144 triangles.
			_cyl(parts, 0.03, 0.5, Vector3.ZERO, Vector3(0.0, 0.0, PI * 0.5), color)

			if bits.has("metal"):
				_metal(parts, 0.35, 0.8)

			for x in [-0.251, 0.251]:
				_cyl(parts, 0.02, 0.004, Vector3(x, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.05, 0.04, 0.03))
		"spyglass":
			# A spyglass (it was drawn as the fishing rod): a leather-covered main tube, a narrower brass draw tube out of it, a brass ring at each joint and a
			# glass eye lens. 240 triangles.
			_cyl(parts, 0.022, 0.16, Vector3(-0.04, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), color)
			_cyl(parts, 0.016, 0.12, Vector3(0.09, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.78, 0.6, 0.3))
			_metal(parts, 0.3, 0.85)

			for x in [-0.12, 0.04]:
				_cyl(parts, 0.025, 0.012, Vector3(x, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.78, 0.6, 0.3))
				_metal(parts, 0.3, 0.85)

			_cyl(parts, 0.019, 0.004, Vector3(-0.129, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.55, 0.7, 0.8))
			_metal(parts, 0.1, GLASS)
		"hook":
			# A carved bone fish hook (it was drawn as a wooden pin, the same as the toggle): a straight shank with a lashing knob at the top, the bend
			# curving round to a point with a barb. 72 triangles.
			_box(parts, Vector3(0.012, 0.09, 0.012), Vector3(-0.03, 0.02, 0.0), color)
			_box(parts, Vector3(0.02, 0.014, 0.02), Vector3(-0.03, 0.068, 0.0), color.darkened(0.2))

			for k in 3:
				var a: float = PI * (0.15 + 0.3 * float(k))
				_box_rot(parts, Vector3(0.012, 0.03, 0.012), Vector3(-0.03 + 0.03 * (1.0 - cos(a)), -0.03 - 0.025 * sin(a), 0.0), Vector3(0.0, 0.0, a), color)

			_box_rot(parts, Vector3(0.008, 0.022, 0.008), Vector3(0.03, -0.012, 0.0), Vector3(0.0, 0.0, 0.5), color.lightened(0.1))
		"hinge":
			# A pair of strap hinges (they were drawn as a metal ingot): each two flat leaves on a round knuckle with its pin. 144 triangles.
			for z in [-0.05, 0.05]:
				_box(parts, Vector3(0.09, 0.006, 0.05), Vector3(-0.05, 0.0, z), color)
				_metal(parts, 0.5, 0.7)
				_box(parts, Vector3(0.05, 0.006, 0.04), Vector3(0.03, 0.0, z), color.darkened(0.1))
				_metal(parts, 0.5, 0.7)
				_cyl(parts, 0.008, 0.05, Vector3(0.0, 0.003, z), Vector3(PI * 0.5, 0.0, 0.0), color.lightened(0.1))
				_metal(parts, 0.4, 0.8)
		"band":
			# An iron band (it was drawn as an ingot): a forged hoop for a barrel or a wheel, lying flat. 100 triangles.
			_torus(parts, 0.12, 0.012, Vector3.ZERO, color)
			_metal(parts, 0.45, 0.75)
		"net":
			# A shore net, folded: a flat round of crossing twine strands (a grid of thin bars) with a ring of small stone weights round the rim.
			for k in 9:
				var off: float = (float(k) - 4.0) * 0.022
				_box(parts, Vector3(0.2, 0.006, 0.006), Vector3(0.0, -0.02, off), color)
				_box(parts, Vector3(0.006, 0.006, 0.2), Vector3(off, -0.02, 0.0), dark)

			for k in 10:
				var a: float = TAU * float(k) / 10.0
				_sph(parts, 0.014, Vector3(1.0, 0.8, 1.0), Vector3(cos(a) * 0.1, -0.015, sin(a) * 0.1), light)
		"basket":
			# A stick basket: a round open pot of woven sticks, three darker weave bands and a rim, a loop handle of one bent stick.
			_cyl(parts, 0.09, 0.14, Vector3(0.0, 0.0, 0.0), Vector3.ZERO, color)
			_cyl(parts, 0.075, 0.13, Vector3(0.0, 0.012, 0.0), Vector3.ZERO, dark)
			_torus(parts, 0.09, 0.012, Vector3(0.0, 0.07, 0.0), light)

			for k in 3:
				_torus(parts, 0.09, 0.008, Vector3(0.0, -0.045 + 0.045 * float(k), 0.0), dark)

			_torus(parts, 0.07, 0.01, Vector3(0.0, 0.09, 0.0), color)
		"coil":
			# A coiled cord: four turns in a flat spiral, a little uneven, the twist of the strands showing as dark slanted ticks on each turn,
			# two cross ties holding the hank, the free end lying out over the side with a frayed tip (Art_Direction: believable fibre, lived-in).
			for k in 4:
				var ring_r: float = 0.035 + 0.018 * float(k)
				var ring_at: Vector3 = Vector3(0.003 * float(k % 2), -0.03 + 0.004 * float(k % 2), -0.002 * float(k % 3))
				_torus(parts, ring_r, 0.014, ring_at, _tone(color, k, 0.1))
				var ticks: int = 7 + 3 * k
				for t in ticks:
					var ta: float = TAU * float(t) / float(ticks) + 0.3 * float(k)
					_box_rot(parts, Vector3(0.032, 0.032, 0.005), ring_at + Vector3(cos(ta) * ring_r, 0.0, sin(ta) * ring_r), Vector3(0.6, -ta, 0.0), dark)
			for side in [-1.0, 1.0]:
				_box_rot(parts, Vector3(0.008, 0.034, 0.064), Vector3(0.0, -0.03, side * 0.07), Vector3(0.0, 0.0, 0.0), dark.lerp(color, 0.4))
			_cyl(parts, 0.012, 0.1, Vector3(0.12, -0.02, 0.07), Vector3(0.0, 0.7, PI * 0.5), color)
			for k in 3:
				_box_rot(parts, Vector3(0.03, 0.003, 0.004), Vector3(0.162, -0.02 + 0.004 * float(k - 1), 0.035 + 0.004 * float(k - 1)), Vector3(0.0, 0.7 + 0.25 * float(k - 1), 0.0), light)
		"bone":
			_cyl(parts, 0.018, 0.22, Vector3.ZERO, Vector3(0.0, 0.0, PI * 0.5), color)
			_sph(parts, 0.035, Vector3.ONE, Vector3(-0.11, 0.0, 0.015), color)
			_sph(parts, 0.035, Vector3.ONE, Vector3(-0.11, 0.0, -0.015), color)
			_sph(parts, 0.035, Vector3.ONE, Vector3(0.11, 0.0, 0.015), color)
			_sph(parts, 0.035, Vector3.ONE, Vector3(0.11, 0.0, -0.015), color)
		"feather":
			# A feather: a pale quill, a long leaf-shaped vane either side of it, a few notches along the edge, the tip drawn out.
			_box(parts, Vector3(0.26, 0.008, 0.008), Vector3(0.0, -0.045, 0.0), light.lightened(0.3))
			_sph(parts, 0.1, Vector3(1.2, 0.05, 0.28), Vector3(0.03, -0.047, 0.015), color)
			_sph(parts, 0.1, Vector3(1.2, 0.05, 0.28), Vector3(0.03, -0.047, -0.015), dark)
			for k in 3:
				_box_rot(parts, Vector3(0.03, 0.005, 0.01), Vector3(-0.03 + 0.05 * float(k), -0.047, 0.04), Vector3(0.0, 0.5, 0.0), dark)
		"bark":
			# A strip of bark peeled off a trunk, lying as it falls, rough outer face up (picture check 4 Nov: seven straight staves with the pale inner
			# face up read as sawn planks): one long curled sheet, domed across and thicker in the middle, dark and furrowed on top with wavy ridges running
			# along it and a couple of cracks across, the ends torn ragged, the pale warm inner face showing only as a thin rim under the curled edges and at
			# the torn ends, lichen on the outside (Art_Direction: bark with texture, age and wear, warm colour).
			var outer: Color = color.darkened(0.1)
			var inner: Color = Color(0.7, 0.53, 0.35)
			_sph(parts, 0.15, Vector3(1.0, 0.13, 0.4), Vector3(0.0, -0.042, 0.0), inner)                    # the inner face, a hair larger: its rim shows
			_sph(parts, 0.148, Vector3(0.97, 0.17, 0.37), Vector3(0.0, -0.038, 0.0), outer)
			# Furrows: thin dark ridges laid on the dome (the lens surface at each point), wavering along the strip; two cracks across; torn flaps at the ends.
			var surface := func(x: float, z: float) -> float:
				return -0.038 + 0.148 * 0.17 * sqrt(maxf(1.0 - pow(x / (0.148 * 0.97), 2.0) - pow(z / (0.148 * 0.37), 2.0), 0.0))
			for k in 5:
				var z: float = (float(k) - 2.0) * 0.018
				for seg in 4:
					var x: float = -0.09 + 0.06 * float(seg)
					var zz: float = z + 0.005 * sin(float(seg) * 1.9 + float(k) * 2.3)
					if surface.call(x, zz) > -0.034:
						_box_rot(parts, Vector3(0.055, 0.003, 0.005), Vector3(x, surface.call(x, zz), zz), Vector3(0.0, 0.15 * sin(float(seg) + float(k)), 0.0), dark)
			for x in [-0.04, 0.07]:
				_box_rot(parts, Vector3(0.004, 0.003, 0.05), Vector3(x, surface.call(x, 0.0) - 0.001, 0.004), Vector3(0.0, 0.25, 0.0), dark.darkened(0.25))
			for end in [-1.0, 1.0]:
				for k in 3:
					_box_rot(parts, Vector3(0.022, 0.012, 0.016), Vector3(end * (0.136 + 0.006 * float(k % 2)), -0.044, -0.022 + 0.022 * float(k)), Vector3(0.0, 0.5 * float(k - 1), 0.0), inner.darkened(0.08))   # torn fibres
			_sph(parts, 0.016, Vector3(1.5, 0.3, 1.0), Vector3(-0.06, -0.016, 0.02), Color(0.6, 0.66, 0.4), true)
			_sph(parts, 0.011, Vector3(1.2, 0.3, 1.0), Vector3(0.05, -0.018, -0.03), Color(0.66, 0.7, 0.5), true)
		"leaves":
			# A little heap of picked leaves: nine pointed blades scattered on the golden angle at different sizes and headings (no flower ring),
			# each lying along its own direction and tipped a little, the lower ones darker, two of them turning yellow and russet for warmth,
			# a pale midrib and a short stalk on each top leaf (Art_Direction: rich natural colour, lived-in imperfection).
			for k in 9:
				var a: float = TAU * float(k) * 0.381966 + 0.4
				var r: float = 0.012 + 0.05 * sqrt(float(k) / 9.0)
				var heading: float = a + 0.6 * float(k % 3 - 1)
				var blade: float = 0.055 + 0.018 * float(k % 3)
				var y: float = -0.05 + 0.024 * (1.0 - float(k) / 9.0)
				var tint: Color = _tone(color, k, 0.14)
				if k == 4:
					tint = tint.lerp(Color(0.85, 0.66, 0.2), 0.7)
				elif k == 7:
					tint = tint.lerp(Color(0.66, 0.32, 0.14), 0.6)
				elif k > 5:
					tint = tint.darkened(0.15)
				var at: Vector3 = Vector3(cos(a) * r, y, sin(a) * r)
				var turn: Basis = Basis(Vector3.UP, -heading) * Basis(Vector3.RIGHT, 0.12 * float(k % 2 * 2 - 1))
				var leaf_mesh: SphereMesh = SphereMesh.new()
				leaf_mesh.radius = blade
				leaf_mesh.height = blade * 2.0
				leaf_mesh.radial_segments = 6
				leaf_mesh.rings = 3
				parts.append([leaf_mesh, Transform3D(turn * Basis.from_scale(Vector3(1.0, 0.08, 0.42)), at), tint])
				if k < 5:
					var dir: Vector3 = turn * Vector3.RIGHT
					parts.append([_rib_mesh(blade), Transform3D(turn, at + Vector3(0.0, blade * 0.085, 0.0)), tint.lightened(0.3)])
					_cyl(parts, 0.003, 0.03, at - dir * (blade + 0.012) + Vector3(0.0, 0.002, 0.0), Vector3(0.0, -heading, PI * 0.5), Color(0.42, 0.36, 0.2))
		"bottle":
			# A stoppered flask: round body, sloping shoulder, narrow neck, a cork, a pale label band, the liquid showing darker through the glass.
			_cyl(parts, 0.045, 0.1, Vector3(0.0, -0.02, 0.0), Vector3.ZERO, color)
			_sph(parts, 0.045, Vector3(1.0, 0.55, 1.0), Vector3(0.0, 0.03, 0.0), color)
			_sph(parts, 0.045, Vector3(1.0, 0.45, 1.0), Vector3(0.0, -0.07, 0.0), dark)
			_cyl(parts, 0.02, 0.07, Vector3(0.0, 0.085, 0.0), Vector3.ZERO, color.lightened(0.1))
			_cyl(parts, 0.024, 0.02, Vector3(0.0, 0.13, 0.0), Vector3.ZERO, color.lightened(0.1))
			_cyl(parts, 0.021, 0.03, Vector3(0.0, 0.15, 0.0), Vector3.ZERO, Color(0.6, 0.45, 0.28))
			_cyl(parts, 0.0465, 0.045, Vector3(0.0, -0.025, 0.0), Vector3.ZERO, Color(0.9, 0.86, 0.72))
		"loaf":
			# A round-ended loaf: a long domed crust with three slashes scored across the top, a pale crumb edge showing at the slashes and a darker base.
			_sph(parts, 0.1, Vector3(1.4, 0.6, 0.85), Vector3(0.0, -0.03, 0.0), dark)
			_sph(parts, 0.1, Vector3(1.35, 0.62, 0.82), Vector3(0.0, -0.015, 0.0), color)

			for k in 3:
				_box(parts, Vector3(0.01, 0.008, 0.07), Vector3(-0.06 + 0.06 * float(k), 0.034 - 0.006 * absf(float(k) - 1.0), 0.0), light.lightened(0.05))
		"fruit":
			# An apple or pear: a round body with a dip at the top, a short stalk and one small leaf, a darker underside.
			_sph(parts, 0.07, Vector3(1.0, 0.92, 1.0), Vector3(0.0, -0.01, 0.0), color)
			_sph(parts, 0.05, Vector3(1.0, 0.5, 1.0), Vector3(0.0, -0.045, 0.0), dark)
			if bits.has("blush"):
				_sph(parts, 0.045, Vector3(0.7, 0.9, 1.0), Vector3(0.045, 0.0, 0.03), Color(0.78, 0.2, 0.1), true)      # a red blush on the sun side of a green apple
			_sph(parts, 0.03, Vector3(1.0, 0.45, 1.0), Vector3(0.0, 0.05, 0.0), dark.darkened(0.2))
			_cyl(parts, 0.005, 0.04, Vector3(0.0, 0.065, 0.0), Vector3(0.0, 0.0, 0.2), Color(0.3, 0.22, 0.12))
			_sph(parts, 0.018, Vector3(1.8, 0.25, 0.9), Vector3(0.022, 0.08, 0.0), Color(0.3, 0.55, 0.2))
		"round_berries":
			# Wild blueberries (Dave's photos): a handful of round dusky-blue berries, each with a small dark star crown on top.
			var round_spots: Array = [[0.0, 0.0, 0.0], [0.03, 0.0, 0.0], [-0.03, 0.0, 0.0], [0.0, 0.0, 0.03], [0.0, 0.0, -0.03], [0.022, 0.0, 0.024], [-0.022, 0.0, 0.024], [0.022, 0.0, -0.024], [-0.022, 0.0, -0.024], [0.0, 0.03, 0.0], [0.016, 0.028, 0.012], [-0.016, 0.028, -0.012]]

			for spot in round_spots:
				var at: Vector3 = Vector3(float(spot[0]), float(spot[1]) + 0.02, float(spot[2]))
				_sph(parts, 0.018, Vector3.ONE, at, color)
				_sph(parts, 0.006, Vector3(1.0, 0.5, 1.0), at + Vector3(0.0, 0.016, 0.0), color.darkened(0.55))
		"berries":
			# A raspberry: a red dome of small round drupelets in rings, a few unripe yellow-green ones, a green cap of sepals on top.
			var ring: Array = [[0.0, 0.0, 1], [0.026, 0.016, 6], [0.04, -0.004, 9]]

			for row in ring:
				for k in range(int(row[2])):
					var a: float = TAU * float(k) / float(maxi(int(row[2]), 1)) + float(row[0]) * 40.0
					var unripe: bool = (k * 5 + int(row[2])) % 11 == 0
					_sph(parts, 0.016, Vector3.ONE, Vector3(cos(a) * float(row[0]), float(row[1]) + 0.012, sin(a) * float(row[0])), Color(0.85, 0.8, 0.35) if unripe else color)

			_sph(parts, 0.03, Vector3(1.0, 0.25, 1.0), Vector3(0.0, 0.052, 0.0), Color(0.3, 0.45, 0.2))
		"bowl":
			_bowl(parts, color)
		"mortar":
			# The Mortar and pestle (MORTAR_PESTLE.md MP-5): a heavy grey stone bowl about 30 cm across, its hollow dark with a smear of green herb mash,
			# and a short club-shaped stone pestle standing in it, its thick end down in the bowl and its handle leaning out over the rim.
			_frustum(parts, 0.12, 0.15, 0.14, Vector3(0.0, -0.01, 0.0), color)
			_torus(parts, 0.135, 0.018, Vector3(0.0, 0.06, 0.0), light)
			_cyl(parts, 0.12, 0.006, Vector3(0.0, 0.062, 0.0), Vector3.ZERO, color.darkened(0.55))
			_cyl(parts, 0.07, 0.005, Vector3(0.0, 0.066, 0.0), Vector3.ZERO, Color(0.3, 0.42, 0.18))
			_root_seg(parts, 0.032, 0.02, Vector3(-0.05, 0.03, 0.0), Vector3(0.14, 0.22, 0.03), light.darkened(0.08))
			_sph(parts, 0.022, Vector3.ONE, Vector3(0.14, 0.22, 0.03), light.darkened(0.08))
		"stew":
			_bowl(parts, Color(0.5, 0.34, 0.19))      # one shared wooden bowl under every soup and stew (Dave 2026-10-22)
			_fill(parts, color, bits, false)
			# A carved wooden spoon left in the bowl, its handle resting on the rim, and a lighter wet line where the broth meets the wood.
			_torus(parts, 0.1, 0.003, Vector3(0.0, 0.003, 0.0), color.lightened(0.18))
			_sph(parts, 0.028, Vector3(1.3, 0.3, 1.0), Vector3(0.025, 0.006, 0.01), Color(0.56, 0.4, 0.23))
			_root_seg(parts, 0.007, 0.009, Vector3(0.055, 0.008, 0.015), Vector3(0.19, 0.06, 0.05), Color(0.56, 0.4, 0.23))
		"comb_hive":
			# A wild honey bee nest on a trunk (Dave 23 Dec 2026, his photos of real open-air hives; it was a bowl of mash): seven flat wax combs hang
			# side by side, each a round-ended tongue standing out from the bark, 4.5 cm apart with a dark gap between, the middle ones longest. At
			# the 1.8 drop scale the nest is about a trunk wide (0.35 m), 0.25 m out from the bark and up to 0.85 m long. The back (-x) is on the
			# bark (the server hangs the row 0.12 m off the trunk: 0.067 here). Pale new combs at the sides, amber old ones in the middle; each
			# round lower end fresh white wax; bees cover most of the outer faces and the front edges. Lane A pictures 24 Dec: the first try was too
			# small, its combs fused into one oval, the ends were pointed and the dark top read as a lid.
			var combs: Array = ["#efdca0", "#e3bf62", "#c98e34", "#a8682a", "#c98e34", "#e3bf62", "#efdca0"]
			var long: Array = [0.30, 0.38, 0.44, 0.48, 0.42, 0.35, 0.28]
			var deep: Array = [0.10, 0.12, 0.135, 0.14, 0.135, 0.12, 0.10]
			var back: float = -0.067
			var top: float = 0.41   # the longest comb's round end at y -0.07, so a dropped hive (rested 0.12 m over the ground at the 1.8 scale) lies on the ground (review 24 Dec: two thirds buried); hung, inventory_view lowers it by HIVE_HANG_M round the row spot
			for k in 7:
				var z: float = (float(k) - 3.0) * 0.026
				var x1: float = back + float(deep[k])
				var bottom: float = top - float(long[k])
				var wax: Color = Color.html(combs[k]).srgb_to_linear()
				_tongue(parts, back, x1, top, bottom, z, 0.016, wax)
				_tongue(parts, back + 0.004, x1 - 0.004, bottom + (x1 - back) * 0.55, bottom + 0.004, z, 0.02, Color.html("#f6eccc").srgb_to_linear())   # the fresh white lower end
			_box(parts, Vector3(0.022, 0.012, 0.17), Vector3(back + 0.011, top + 0.004, 0.0), Color.html("#5a3a1a").srgb_to_linear())   # the propolis seam on the bark, no wider than the combs
			for k in 44:
				var outer: bool = k % 4 != 3
				var u: float = fposmod(float(k) * 0.618034, 1.0)
				var v: float = fposmod(float(k) * 0.381966 + 0.13, 1.0)
				var at: Vector3
				if outer:   # on an outer face, over its upper two thirds
					var side: float = 1.0 if k % 2 == 0 else -1.0
					at = Vector3(back + 0.015 + u * 0.08, top - 0.02 - v * 0.2, side * (3.0 * 0.026 + 0.01))
				else:   # along the front edges
					var ez: float = (u - 0.5) * 0.16
					at = Vector3(back + 0.135 - 0.5 * absf(ez), top - 0.03 - v * 0.26, ez)   # on the front edge, which is nearer the bark at the sides
				var bee: Color = Color.html("#3a2610") if k % 3 != 0 else Color.html("#6e4a16")
				_sph(parts, 1.0, Vector3(0.016, 0.022, 0.009) if outer else Vector3(0.012, 0.022, 0.016), at, bee.srgb_to_linear(), true)   # the bee cluster
		"mound":
			_bowl(parts, Color(0.5, 0.34, 0.19))
			_fill(parts, color, bits, true)
			if color.g > color.r * 1.2 and color.g > color.b * 1.2:
				# A green herb mash (the poultice): three whole bruised leaves pressed into the top and a sprig stalk, so it reads as herbs, not porridge.
				for k in 3:
					var la: float = TAU * float(k) / 3.0 + 0.5
					var turn: Basis = Basis(Vector3.UP, -la) * Basis(Vector3.FORWARD, 0.25)
					var leaf_mesh: SphereMesh = SphereMesh.new()
					leaf_mesh.radius = 0.03
					leaf_mesh.height = 0.06
					leaf_mesh.radial_segments = 6
					leaf_mesh.rings = 3
					parts.append([leaf_mesh, Transform3D(turn * Basis.from_scale(Vector3(1.0, 0.1, 0.45)), Vector3(cos(la) * 0.035, 0.05, sin(la) * 0.035)), _tone(Color(0.24, 0.45, 0.16), k, 0.12)])
				_root_seg(parts, 0.0025, 0.0018, Vector3(-0.01, 0.055, 0.0), Vector3(0.06, 0.07, 0.025), Color(0.36, 0.42, 0.2))
		"fish":
			# A fish lying on its side: a tapering body with a pale belly, a head with an eye, a forked tail, a dorsal fin and a pectoral fin. Nose toward -x.
			_sph(parts, 0.085, Vector3(2.0, 0.62, 0.5), Vector3(0.0, -0.025, 0.0), color)
			_sph(parts, 0.07, Vector3(1.7, 0.3, 0.5), Vector3(0.0, -0.05, 0.0), light)
			_sph(parts, 0.04, Vector3(1.5, 0.8, 0.6), Vector3(-0.15, -0.025, 0.0), color.darkened(0.12))
			_sph(parts, 0.008, Vector3.ONE, Vector3(-0.17, -0.015, 0.022), Color(0.05, 0.05, 0.05))
			_box_rot(parts, Vector3(0.06, 0.01, 0.045), Vector3(0.21, -0.025, 0.025), Vector3(0.0, 0.5, 0.0), dark)
			_box_rot(parts, Vector3(0.06, 0.01, 0.045), Vector3(0.21, -0.025, -0.025), Vector3(0.0, -0.5, 0.0), dark)
			_box_rot(parts, Vector3(0.1, 0.03, 0.006), Vector3(0.0, 0.015, 0.0), Vector3(0.0, 0.0, -0.1), dark)
			_box_rot(parts, Vector3(0.04, 0.008, 0.03), Vector3(-0.08, -0.04, 0.045), Vector3(0.0, -0.5, 0.0), dark)
		"meat":
			# A raw cut on the bone: a plump red muscle with a pale fat cap, a white bone knuckle sticking out of one end.
			_sph(parts, 0.09, Vector3(1.25, 0.7, 0.9), Vector3(0.0, -0.02, 0.0), color)
			_sph(parts, 0.06, Vector3(1.2, 0.35, 0.9), Vector3(0.01, 0.018, 0.0), Color(0.93, 0.85, 0.72))
			_sph(parts, 0.05, Vector3(1.0, 0.8, 1.0), Vector3(0.07, 0.0, 0.03), dark)
			_cyl(parts, 0.014, 0.1, Vector3(-0.13, -0.02, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.9, 0.87, 0.8))
			_sph(parts, 0.022, Vector3.ONE, Vector3(-0.185, -0.02, 0.012), Color(0.9, 0.87, 0.8))
			_sph(parts, 0.022, Vector3.ONE, Vector3(-0.185, -0.02, -0.012), Color(0.9, 0.87, 0.8))
		"skewer":
			_cyl(parts, 0.008, 0.4, Vector3.ZERO, Vector3(0.0, 0.0, PI * 0.5), Color(0.4, 0.28, 0.16))

			for k in 3:
				_sph(parts, 0.04, Vector3.ONE, Vector3(-0.09 + 0.09 * float(k), 0.0, 0.0), color if k != 1 else dark)
		"coin":
			# A coin on its edge-up flat: a thick disc with a raised rim, a smaller inner face and a stamped mark.
			_cyl(parts, 0.035, 0.008, Vector3(0.0, -0.05, 0.0), Vector3.ZERO, color)
			_torus(parts, 0.032, 0.004, Vector3(0.0, -0.045, 0.0), light)
			_cyl(parts, 0.027, 0.011, Vector3(0.0, -0.05, 0.0), Vector3.ZERO, light)
			_box(parts, Vector3(0.016, 0.003, 0.004), Vector3(0.0, -0.043, 0.0), dark)
			_box(parts, Vector3(0.004, 0.003, 0.016), Vector3(0.0, -0.043, 0.0), dark)
		"hand_net":
			_net(parts, color)
		"hand_net_hanging":
			_net(parts, color, true)
		"cloth":
			# Folded cloth: a stack of three folds with a different tone each, a visible pale selvedge edge and a dark border stripe.
			_box(parts, Vector3(0.26, 0.04, 0.2), Vector3(0.0, -0.04, 0.0), color)
			_box(parts, Vector3(0.24, 0.03, 0.18), Vector3(0.015, -0.005, 0.0), light)
			_box(parts, Vector3(0.2, 0.025, 0.14), Vector3(-0.01, 0.022, 0.005), color.lightened(0.08))
			_box(parts, Vector3(0.26, 0.006, 0.02), Vector3(0.0, -0.02, 0.09), dark)
			_box(parts, Vector3(0.018, 0.034, 0.2), Vector3(0.121, -0.04, 0.0), light.lightened(0.15))
			for k in range(6):   # the weave (Dave 1 Nov: "need texture and lines"): thin dark warp threads along the cloth and paler weft threads across it, standing a hair proud of the top fold
				_box(parts, Vector3(0.2, 0.004, 0.006), Vector3(-0.01, 0.0365, -0.055 + 0.022 * float(k)), dark)
			for k in range(8):
				_box(parts, Vector3(0.006, 0.0045, 0.14), Vector3(-0.095 + 0.025 * float(k), 0.0368, 0.005), light.lightened(0.1))
		"shaft":
			# A spear (Dave: it must be pointy): an ash shaft with a slight taper and a leather grip wrap. The wooden spear has a whittled, fire-hardened point of the same wood (darker tip);
			# the iron-headed spear (bits "metal") has a socket cone bound to the shaft and a flat leaf blade with a midrib, ending in a sharp point. Mesh axes: shaft along x, point at +x.
			var ash_spear: Color = Color(0.38, 0.25, 0.12)
			var metal_head: bool = bits.has("metal")
			_cyl_taper(parts, 0.0175, 0.0165, 0.45, Vector3(-0.225, 0.0, 0.0), _tone(ash_spear, 1, 0.08))
			_cyl_taper(parts, 0.0165, 0.0155, 0.45, Vector3(0.225, 0.0, 0.0), _tone(ash_spear, 2, 0.08))
			for k in range(3):                                                                                       # a leather grip wrap
				_cyl(parts, 0.0195, 0.014, Vector3(-0.08 + 0.02 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5 + 0.25), Color(0.1, 0.05, 0.025) if k != 1 else Color(0.16, 0.09, 0.045))

			if bits.has("stone"):
				# The stone spear: a knapped grey-brown flint point (a leaf plate with a ridge, matt, a little chipped) set in a split end of the shaft
				# and lashed with dark sinew turns and a pale twine whipping above them (Art_Direction: believable materials, no metal sheen).
				var flint_head: Color = Color(0.3, 0.27, 0.22)
				_cyl_taper(parts, 0.0155, 0.019, 0.06, Vector3(0.48, 0.0, 0.0), ash_spear.darkened(0.12))                 # the swollen split end that holds the point
				_plate(parts, 0.5, 0.22, 0.05, 0, 12, flint_head, true, false, 0.9, 0.0, Transform3D.IDENTITY, 3, 2.2)
				_box_rot(parts, Vector3(0.01, 0.012, 0.01), Vector3(0.6, 0.0, 0.02), Vector3(0.0, 0.6, 0.0), flint_head.darkened(0.25))   # a chipped flake scar on the edge
				for k in range(6):
					_cyl(parts, 0.0205, 0.009, Vector3(0.455 + 0.009 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5 + 0.3 * float(k % 2 * 2 - 1)), Color(0.16, 0.1, 0.05) if k < 4 else Color(0.6, 0.48, 0.28))
			elif bits.has("staff"):
				# A quarterstaff (ref: English quarterstaff, about 2 m of hardwood; the shaft is about 0.93 m at size 1, so its row is size 1.8): no head, both ends bound with an iron ferrule.
				for end in [-0.45, 0.45]:
					_cyl(parts, 0.018, 0.03, Vector3(end, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.1, 0.1, 0.11))
					_metal(parts, 0.6, 0.4)
			elif metal_head:
				var iron_head: Color = tier_metal(bits, Color(0.2, 0.19, 0.17) * 1.35) / 1.35   # a metal tier's own colour (TIER_METAL); the blade below is drawn 1.35x lighter
				_cyl_taper(parts, 0.0165, 0.024, 0.1, Vector3(0.5, 0.0, 0.0), iron_head * 0.8)                       # the socket cone
				_metal(parts, 0.5, 0.5)
				if bits.has("trident"):
					# A trident (ref: fishing and retiarius tridents): a crossbar on the socket and three barbed prongs forward.
					_box(parts, Vector3(0.02, 0.016, 0.12), Vector3(0.56, 0.0, 0.0), iron_head)
					_metal(parts, 0.5, 0.5)
					for z in [-0.05, 0.0, 0.05]:
						_cyl_taper(parts, 0.006, 0.001, 0.16, Vector3(0.65, 0.0, z), iron_head * 1.35)
						_metal(parts, 0.5, 0.5)
				else:
					_plate(parts, 0.545, 0.3, 0.07, 0, 12, iron_head * 1.35, true, true, 0.5, 0.5, Transform3D.IDENTITY, 3)   # a flat leaf blade with a ridge down the middle (the midrib) and a sharp point
				if bits.has("halberd"):
					# A halberd (ref: 15th-century Swiss halberd): an axe blade on one side below the point and a hook on the other, on the same socket.
					_box(parts, Vector3(0.1, 0.008, 0.12), Vector3(0.53, 0.0, 0.075), iron_head * 1.35)
					_metal(parts, 0.5, 0.5)
					_box_rot(parts, Vector3(0.07, 0.01, 0.018), Vector3(0.53, 0.0, -0.045), Vector3(0.0, 0.5, 0.0), iron_head * 1.1)
					_metal(parts, 0.5, 0.5)
				if bits.has("lance"):   # a lance (3 Dec 2026 audit: drawn as the spear): a round vamplate guarding the hand
					_cyl_taper(parts, 0.02, 0.07, 0.07, Vector3(0.0, 0.0, 0.0), iron_head * 1.2)
					_metal(parts, 0.5, 0.5)

				if bits.has("pike"):   # a pike: two long iron langets down the shaft from the head
					for z in [-0.017, 0.017]:
						_box(parts, Vector3(0.2, 0.012, 0.004), Vector3(0.36, 0.0, z), iron_head)
						_metal(parts, 0.5, 0.5)

				for k in range(5):                                                                                   # the twine binding below the socket: slanted turns in two tones, a visible wrap
					_cyl(parts, 0.0245, 0.014, Vector3(0.43 + 0.012 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5 + 0.35), Color(0.55, 0.4, 0.18) if k % 2 == 0 else Color(0.34, 0.24, 0.1))
			else:
				var stops: Array = [[0.45, 0.58, 0.0155, 0.0112, 0.1], [0.58, 0.7, 0.0112, 0.0062, 0.25], [0.7, 0.8, 0.0062, 0.0022, 0.42], [0.8, 0.84, 0.0022, 0.0004, 0.58]]   # the whittled point, darkening softly to a fire-hardened tip
				for stop in stops:
					_cyl_taper(parts, stop[2], stop[3], stop[1] - stop[0], Vector3(0.5 * (stop[0] + stop[1]), 0.0, 0.0), ash_spear.darkened(stop[4]))
		"axe":
			# A hafted stone axe (modelled on a real hafted stone felling axe, Dave 2026-10-25: tools to the pickaxe standard): a straight ash haft with weathered grain and a swollen
			# head end, a knapped stone wedge head lashed into it, thick at the poll and ground to a sharp edge that flares wider than the body, one chipped corner, and
			# five cross-lashing bands of leather thong either side of the head. Mesh axes: haft along x (grip at -x), head at x = 0.22, edge toward +z.
			var knapped: bool = not bits.has("metal") and not has_tier(bits)   # a stone head (Lane A 3 Dec 2026: the wedge read as a flat grey cleaver like the iron one): its own knapped shape, below
			color = tier_metal(bits, color if bits.has("metal") else Color(0.065, 0.058, 0.048))                      # dark flint-brown stone (the warm grey read pale in the sun, like the iron head); a metal head takes its tier's colour
			dark = color.darkened(0.3)
			light = color.lightened(0.1 if knapped else 0.18)                                                         # a ground stone edge only a little paler than the body
			var haft_wood: Color = Color(0.3, 0.2, 0.11)
			var thong: Color = Color(0.3, 0.17, 0.09)
			for k in range(10):                                                                                      # weathered grain along the haft
				_cyl(parts, 0.021, 0.05, Vector3(-0.25 + 0.05 * float(k) + 0.025, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), _tone(haft_wood, k, 0.06))
			_cyl(parts, 0.027, 0.1, Vector3(0.2, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), _tone(haft_wood, 2, 0.1))   # the haft swells where the head sits
			var head_from: int = parts.size()
			if knapped:   # a knapped stone head: a thick lens of stone, flake scars on both faces, a thin ground edge along the far end. 108 triangles.
				_sph(parts, 0.075, Vector3(0.85, 0.4, 1.0), Vector3(0.22, 0.0, 0.06), _tone(color, 4, 0.05), true)

				for k in 4:
					var face: float = 1.0 if k < 2 else -1.0
					_box_rot(parts, Vector3(0.035, 0.006, 0.03), Vector3(0.2 + 0.035 * float(k % 2), face * 0.026, 0.04 + 0.04 * float(k % 2)), Vector3(face * 0.15, 0.5 * float(k % 2) - 0.25, 0.0), _tone(color, 6 + k, 0.12))

				_box(parts, Vector3(0.1, 0.012, 0.016), Vector3(0.22, 0.0, 0.128), light)
			else:
				_wedge(parts, 0.065, 0.15, 0.115, Vector3(0.22, 0.0, 0.05), _tone(color, 4, 0.08))                      # the wedge: base 6.5 cm, 15 cm out, 11.5 cm of edge
				_wedge(parts, 0.026, 0.055, 0.15, Vector3(0.225, 0.0, 0.1), light)                                     # the ground edge, flared wider than the body
			# (the chipped-corner cube is gone: Dave 1 Nov, the grey cube at the end must not be there, the edge is one smooth blade across)
			if bits.has("double"):   # a battleaxe or greataxe (3 Dec 2026 audit: drawn as the plain axe): a second blade on the back of the head
				var back: Transform3D = Transform3D(Basis(Vector3.RIGHT, PI), Vector3.ZERO)

				for k in range(head_from, head_from + 2):
					parts.append([parts[k][0], back * (parts[k][1] as Transform3D), parts[k][2]])

			if bits.has("adze"):   # an adze (Dave 3 Dec 2026: the stone adze had no look): the same head turned across the haft, its edge square to it
				var turn: Transform3D = Transform3D(Basis.IDENTITY, Vector3(0.22, 0.0, 0.0)) * Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3.ZERO) * Transform3D(Basis.IDENTITY, Vector3(-0.22, 0.0, 0.0))   # about the head's own stem (z): the edge from along the haft to across it

				for k in range(head_from, parts.size()):
					parts[k][1] = turn * (parts[k][1] as Transform3D)

			for k in range(5):                                                                                       # leather thong lashing, five turns each side of the head
				_cyl(parts, 0.034, 0.012, Vector3(0.155 + 0.014 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), thong if k % 2 == 0 else thong.darkened(0.25))
				_cyl(parts, 0.034, 0.012, Vector3(0.262 + 0.014 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), thong if k % 2 == 1 else thong.darkened(0.25))
		"pick":
			# A pickaxe (Dave's reference rendering), mesh axes: haft along x (pommel at -x, head at x = 0.27), head along z. One straight iron head with both ends
			# curving toward the grip (-x, the pommel end, as in Dave's reference) in the haft-and-head plane: a long tapering pick at +z, a shorter flat-ended chisel at -z.
			# Nothing bends sideways (out of that plane). Held with the head vertical (points up and down); see HELD_LOOK_TURN.
			# Test: src/worldgen/tools/test_pick_axes.gd.
			var steel_head: bool = bits.has("steel")
			var stone_head: bool = bits.has("stone")
			var iron: Color = Color(0.13, 0.12, 0.1) if stone_head else (Color(0.085, 0.09, 0.1) if steel_head else Color(0.034, 0.036, 0.042))   # metallic charcoal, grey-black gunmetal (steel a lighter charcoal); vertex colours are linear, so these read as sRGB ~(85,88,95) and ~(52,54,59) on screen
			iron = tier_metal(bits, iron)                                                                        # a metal tier's own colour (TIER_METAL: copper, bronze, iron, steel)

			var wood: Color = Color(0.3, 0.2, 0.11)
			var leather: Color = Color(0.3, 0.17, 0.09)
			for k in range(12):                                                                                              # weathered grain: the haft in twelve slightly different tones
				_cyl(parts, 0.02, 0.05, Vector3(-0.33 + 0.05 * float(k) + 0.025, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), _tone(wood, k, 0.12))
			_cyl(parts, 0.03, 0.07, Vector3(-0.3, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), _tone(wood, 3, 0.1))              # the flared pommel
			for k in range(8):                                                                                               # the leather grip wrap: alternating bound bands
				_cyl(parts, 0.0235, 0.02, Vector3(-0.27 + 0.02 * float(k) + 0.01, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), _tone(leather, k, 0.22) if k % 2 == 0 else leather.darkened(0.3))
			_cyl(parts, 0.027, 0.012, Vector3(-0.115, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), leather.darkened(0.2))  # its top band
			_box(parts, Vector3(0.075, 0.06, 0.085), Vector3(0.27, 0.0, 0.0), iron * 0.75)                    # the iron eye block the haft passes into
			if not stone_head:
				_metal(parts)
			_box(parts, Vector3(0.02, 0.04, 0.04), Vector3(0.315, 0.0, 0.0), _tone(wood, 5, 0.1))                      # the haft's end, standing proud of the head
			for k in range(3):                                                                                               # the collar's leather lashing, three turns
				_cyl(parts, 0.028, 0.01, Vector3(0.2 + 0.014 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), leather if k != 1 else leather.darkened(0.25))
			_cyl(parts, 0.026, 0.01, Vector3(0.18, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), leather.darkened(0.2))
			var sweeps: Array = [[1.0, 0.28, 0.9, 10], [-1.0, 0.3, 0.72, 6]]                                             # side, sweep (rad), radius, segments: the long pick and the short chisel (twice the old segment count, same outline)
			if stone_head:   # a stone pick (Lane A 3 Dec 2026: drawn as the iron double pick, its head on the shiny metal surface, white in the sky's light): one short, thick knapped point, no chisel end
				sweeps = [[1.0, 0.22, 0.55, 6]]
			for side in sweeps:
				var dir: float = side[0]
				var count: int = side[3]
				for seg in range(count):
					var t: float = float(seg) / float(count)
					var phi0: float = side[1] * t
					var phi1: float = side[1] * float(seg + 1) / float(count)
					var mid: float = 0.5 * (phi0 + phi1)
					var thick: float = (0.045 * (1.0 - t * 0.8) + 0.004 if dir > 0.0 else 0.04 - 0.008 * t) * (1.5 if stone_head else 1.0)
					var length: float = side[2] * (phi1 - phi0) * 1.06
					var at: Vector3 = Vector3(0.27 - side[2] * (1.0 - cos(mid)), 0.0, dir * (0.04 + side[2] * sin(mid)))
					var tone: Color = _tone_mul(iron, seg + (0 if dir > 0.0 else 7), 0.3)                                     # hammered, pitted: each segment a little lighter or darker
					if seg >= count - 2 and not stone_head:
						tone = tone * 1.45                                                                              # the worked, bright points and edge
					_box_rot(parts, Vector3(thick, thick, length), at, Vector3(0.0, -dir * mid, 0.0), tone)
					if not stone_head:
						_metal(parts)
			if steel_head:
				_box(parts, Vector3(0.012, 0.012, 0.12), Vector3(0.302, 0.0, 0.0), iron * 1.7)                  # steel: a polished ridge along the top of the head
				_metal(parts)
				_cyl(parts, 0.032, 0.012, Vector3(0.245, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.72, 0.58, 0.22))   # and a brass band
		"shovel":
			# A digging shovel at real size for the large tier (size 1.0; the smaller tiers scale down): a 3.2 cm ash haft, a leather sleeve at the grip, a rounded D-grip loop about 15 by 10 cm
			# and 3 cm thick in the haft's own grain, a short socket cone with a rolled collar fused to a 28 by 19 cm blade plate (a real polygon plate, see _plate: square shoulders, rounded
			# tip, dished, turned-up side lips, a rolled lip along the top) and flat rivets. Mesh axes: haft along x (grip at -x, blade at +x), blade thin in y, wide in z.
			# Iron and steel (bits "metal") are on the metal surface: iron roughness 0.65 / metallic 0.3, steel a little shinier (0.45 / 0.45) but neutral grey, not blue.
			var metal_blade: bool = bits.has("metal")
			var steel_blade: bool = bits.has("steel")
			var blade: Color = color
			var ash: Color = Color(0.38, 0.24, 0.11)                                                                 # warm ash
			var rough: float = 0.3 if steel_blade else 0.65
			var sheen: float = 0.6 if steel_blade else 0.3

			if metal_blade:
				blade = tier_metal(bits, Color(0.26, 0.25, 0.225) if steel_blade else Color(0.11, 0.1, 0.082))   # the tier's metal (TIER_METAL); a row with no tier: steel mid-grey, iron dark charcoal (linear)
			elif absf(color.r - color.b) < 0.1:
				blade = Color(0.19, 0.16, 0.115)                                                               # stone: matt grey-brown
			else:
				blade = ash.darkened(0.15)                                                                      # wood: the same ash as the haft, a little darker

			var g: float = 0.12                                                                                     # the grip's flat side; the whole shovel is about 0.8 m
			var cuts: Array = [0.0, 0.3, 0.5]                                                      # the haft in uneven lengths: subtle grain-like tone changes, no hard seam
			for k in range(2):
				var x0: float = g + cuts[k] * (0.45 - g) / 0.5
				var x1: float = g + cuts[k + 1] * (0.45 - g) / 0.5
				_cyl_taper(parts, 0.0165 - 0.0007 * cuts[k] / 0.5, 0.0165 - 0.0007 * cuts[k + 1] / 0.5, x1 - x0, Vector3(0.5 * (x0 + x1), 0.0, 0.0), _tone(ash, 1 + k * 3, 0.11))
			for k in range(2):                                                                                       # a leather sleeve: three thin turns near the grip
				_cyl(parts, 0.0182, 0.012, Vector3(g + 0.09 + 0.016 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5 + 0.25), Color(0.1, 0.05, 0.025) if k != 1 else Color(0.16, 0.09, 0.045))

			var d_points: Array = []                                                                                 # the D-grip path in x and z: flat against the haft end, a half ellipse behind
			for k in range(9):
				var ang: float = -PI * 0.5 + PI * float(k) / 8.0
				d_points.append(Vector2(g - 0.1 * cos(ang), 0.075 * sin(ang)))

			for k in range(8):
				_tube(parts, d_points[k], d_points[k + 1], 0.012, _tone(ash, 6, 0.04), 8)
			_tube(parts, Vector2(g, -0.075), Vector2(g, 0.075), 0.009, _tone(ash, 6, 0.04), 8)                       # the flat side, against the haft

			_cyl_taper(parts, 0.02, 0.034, 0.06, Vector3(0.41, 0.0, 0.0), blade * 1.2 if metal_blade else ash.darkened(0.3))   # a short socket cone
			if metal_blade:
				_metal(parts, rough, sheen)
			_cyl(parts, 0.045, 0.014, Vector3(0.437, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), blade * 1.5 if metal_blade else Color(0.16, 0.09, 0.045))   # a raised round collar at the socket mouth
			if metal_blade:
				_metal(parts, rough, sheen)
			var blade_from: int = parts.size()
			_plate(parts, 0.44, 0.3, 0.2, 0, 12, blade, true, metal_blade, rough, sheen)                             # the blade plate, 30 by 20 cm, one piece with a symmetric arched tip
			_box(parts, Vector3(0.03, 0.01, 0.17), Vector3(0.46, 0.013, 0.0), blade * 1.5 if metal_blade else Color(0.16, 0.09, 0.045))   # the step plate across the shoulders (a leather strap on wood and stone)
			if metal_blade:
				_metal(parts, rough, sheen)
			for side in [-1.0, 1.0]:
				_sph(parts, 0.007, Vector3(1.0, 0.5, 1.0), Vector3(0.46, 0.019, side * 0.05), blade * 1.5 if metal_blade else Color(0.08, 0.05, 0.03), true)   # two round domed rivets
				if metal_blade:
					_metal(parts, rough, sheen)
			# Use (Art_Direction: lived-in, worn tools): dried earth caked on the lower blade on both faces, darker where it is still damp at the very tip.
			# Thin flat boxes (12 triangles each, 72 in all) to stay inside the 1200-triangle tool budget (the shovel was about 1100).
			# Plain surface, so a metal blade keeps its sheen where it is clean.
			var soil: Color = Color(0.3, 0.21, 0.13)
			for face in [-1.0, 1.0]:
				_box_rot(parts, Vector3(0.05, 0.003, 0.15), Vector3(0.665, face * 0.0065, -0.005), Vector3(0.0, 0.12, 0.0), _tone(soil, 1, 0.15))
				_box_rot(parts, Vector3(0.035, 0.003, 0.1), Vector3(0.695, face * 0.007, 0.012), Vector3(0.0, -0.2, 0.0), _tone(soil, 2, 0.15))
				_box(parts, Vector3(0.03, 0.003, 0.08), Vector3(0.718, face * 0.0075, 0.0), soil.darkened(0.3))

			var spread: float = 1.6 if bits.has("large") else (1.3 if bits.has("medium") else 1.0)   # medium and large shovels (3 Dec 2026 audit: the plain one scaled): a broader blade, the same length

			if spread > 1.0:
				var widen: Transform3D = Transform3D(Basis.IDENTITY, Vector3(0.44, 0.0, 0.0)) * Transform3D(Basis.from_scale(Vector3(1.0, 1.0, spread)), Vector3.ZERO) * Transform3D(Basis.IDENTITY, Vector3(-0.44, 0.0, 0.0))

				for k in range(blade_from, parts.size()):
					parts[k][1] = widen * (parts[k][1] as Transform3D)
		"saw":
			# A hand saw (modelled on a real panel saw): an ash pistol grip with a closed finger hole at -x, attached to the blade through a brass plate with three rivets (no gap), a thin
			# neutral-grey blade plate 50 cm long, 14 cm at the heel tapering to 5 cm at a rounded toe, a thin dark spine along the top (-z) and a row of fine teeth along the cutting edge (+z).
			var stone_saw: bool = bits.has("stone")   # a stone saw (Lane A 3 Dec 2026: it read as a steel saw): a wooden blade with knapped flint teeth set along its edge, no metal
			var steel_blade: Color = Color(0.3, 0.2, 0.11) if stone_saw else tier_metal(bits, Color(0.3, 0.285, 0.25))   # the tier's metal (TIER_METAL)
			var grip_wood: Color = Color(0.38, 0.25, 0.13)
			var brass: Color = Color(0.13, 0.115, 0.1)
			_box(parts, Vector3(0.025, 0.026, 0.13), Vector3(-0.3, 0.0, 0.0), _tone(grip_wood, 1, 0.1))                 # the rear of the grip, the bar the hand closes round
			_box(parts, Vector3(0.14, 0.026, 0.025), Vector3(-0.23, 0.0, -0.052), _tone(grip_wood, 2, 0.1))             # the top bar
			_box(parts, Vector3(0.14, 0.026, 0.025), Vector3(-0.23, 0.0, 0.052), _tone(grip_wood, 3, 0.1))              # the bottom bar, closing the finger hole against the blade
			_box(parts, Vector3(0.05, 0.007, 0.13), Vector3(-0.165, 0.0, 0.0), brass)                                    # the brass plate the grip is riveted to the blade through
			for k in range(3):
				_sph(parts, 0.008, Vector3.ONE, Vector3(-0.18 + 0.014 * float(k), 0.006, 0.0), brass.lightened(0.3), true)   # brass rivets
			_plate(parts, -0.17, 0.5, 0.14, 0, 12, steel_blade, true, not stone_saw, 0.65, 0.3, Transform3D(Basis.IDENTITY, Vector3.ZERO), 2)
			_box_rot(parts, Vector3(0.5, 0.007, 0.007), Vector3(0.08, 0.0, -0.0475), Vector3(0.0, -0.09, 0.0), Color(0.07, 0.07, 0.07))   # a thin dark spine along the top
			if not stone_saw:
				_metal(parts, 0.65, 0.3)
			for k in range(28 if not stone_saw else 12):                                                             # fine teeth along the cutting edge (a stone saw: twelve flint flakes)
				var t: float = (float(k) + 0.5) / (30.0 if not stone_saw else 13.0)
				_wedge(parts, 0.006 if not stone_saw else 0.012, 0.012 if not stone_saw else 0.02, 0.0155 if not stone_saw else 0.03, Vector3(-0.17 + 0.5 * t, 0.0, 0.07 * (1.0 - 0.64 * t) + 0.0055), steel_blade * 1.3 if not stone_saw else _tone(Color(0.13, 0.12, 0.1), k, 0.2))
				if not stone_saw:
					_metal(parts, 0.65, 0.3)
		"hammer":
			# A hafted hammer (modelled on a real stone club hammer; a wooden mallet when bits has "wood"): a short ash haft with weathered grain, a heavy blunt head across
			# the end with flat faces both sides (no edge), worn darker striking faces, and leather thong lashing either side of the head. Mesh axes: haft along x, head along z.
			# Bronze, iron and steel (bits "forged", buildables plan B0, forge-made): a forged cross-peen head with a punched eye on the haft end, no lashing.
			var mallet: bool = bits.has("wood")
			var forged: bool = bits.has("forged")
			var haft_wood: Color = Color(0.4, 0.27, 0.14)                                                            # wood brown, so the haft does not read dark grey in the hand
			var thong: Color = Color(0.5, 0.38, 0.2)                                                                 # rope / hide colour
			for k in range(9):
				_cyl(parts, 0.021, 0.05, Vector3(-0.225 + 0.05 * float(k) + 0.025, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), _tone(haft_wood, k, 0.06))
			_cyl(parts, 0.027, 0.1, Vector3(0.18, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), _tone(haft_wood, 2, 0.1))
			if mallet:
				var grain: Color = Color(0.42, 0.3, 0.17)                                                            # a turned wooden barrel head, banded with leather at both ends
				_cyl(parts, 0.05, 0.2, Vector3(0.2, 0.0, 0.0), Vector3(PI * 0.5, 0.0, 0.0), _tone(grain, 3, 0.1))
				for end in [-0.09, 0.09]:
					_cyl(parts, 0.053, 0.02, Vector3(0.2, 0.0, end), Vector3(PI * 0.5, 0.0, 0.0), thong.darkened(0.15))
			elif forged:
				color = tier_metal(bits, color)                                                                   # the tier's metal (TIER_METAL)
				_box_rot(parts, Vector3(0.042, 0.042, 0.075), Vector3(0.2, 0.0, 0.0375), Vector3.ZERO, color)          # the body round the eye, to the striking end
				_metal(parts, 0.45, 0.8)
				_box_rot(parts, Vector3(0.048, 0.048, 0.012), Vector3(0.2, 0.0, 0.081), Vector3.ZERO, color.lightened(0.18))   # the flared, worn-bright striking face
				_metal(parts, 0.35, 0.85)
				_box_rot(parts, Vector3(0.036, 0.04, 0.03), Vector3(0.2, 0.0, -0.015), Vector3.ZERO, color.darkened(0.08))     # the cheeks behind the eye
				_metal(parts, 0.45, 0.8)
				_box_rot(parts, Vector3(0.026, 0.04, 0.022), Vector3(0.2, 0.0, -0.041), Vector3.ZERO, color.darkened(0.08))     # the cross peen, stepping down
				_metal(parts, 0.45, 0.8)
				_box_rot(parts, Vector3(0.012, 0.04, 0.018), Vector3(0.2, 0.0, -0.061), Vector3.ZERO, color.darkened(0.12))     # to a blunt edge across the haft
				_metal(parts, 0.45, 0.8)
				_box_rot(parts, Vector3(0.012, 0.03, 0.006), Vector3(0.223, 0.0, 0.0), Vector3.ZERO, Color(0.2, 0.2, 0.22))    # the iron wedge in the haft's end
				_metal(parts, 0.5, 0.7)

				if bits.has("spike"):   # a warhammer (3 Dec 2026 audit: drawn as the hammer): a long spike forward off the top of the head
					_cone(parts, 0.014, 0.09, Vector3(0.265, 0.0, 0.0), color.lightened(0.1))
					_metal(parts, 0.4, 0.8)

				if bits.has("maul"):   # a maul: a heavy square block head, both faces flat
					_box(parts, Vector3(0.07, 0.07, 0.17), Vector3(0.2, 0.0, 0.0), color.darkened(0.05))
					_metal(parts, 0.45, 0.8)
			else:
				color = color if bits.has("bronze") else _warm_stone(color)
				dark = color.darkened(0.3)
				_box_rot(parts, Vector3(0.07, 0.06, 0.11), Vector3(0.2, 0.0, 0.0), Vector3(0.1, 0.15, 0.08), color)             # the head: a rough lump about half the old slab
				_box_rot(parts, Vector3(0.06, 0.05, 0.08), Vector3(0.205, 0.008, -0.01), Vector3(-0.2, -0.3, 0.12), _tone(color, 5, 0.12))   # a second, uneven face so the lump is not a clean block
				_box_rot(parts, Vector3(0.05, 0.05, 0.035), Vector3(0.2, 0.0, 0.065), Vector3(0.0, 0.0, 0.15), dark)    # a worn, darker striking face
				_box_rot(parts, Vector3(0.05, 0.05, 0.035), Vector3(0.2, 0.0, -0.065), Vector3(0.0, 0.0, -0.15), dark)
			for k in range(0 if forged else 4):                                                                      # leather thong lashing either side of the head
				_cyl(parts, 0.03, 0.01, Vector3(0.135 + 0.012 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), thong if k % 2 == 0 else thong.darkened(0.25))
				_cyl(parts, 0.03, 0.01, Vector3(0.255 + 0.012 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), thong if k % 2 == 1 else thong.darkened(0.25))
		"hoe":
			# A garden draw hoe (modelled on a real long-handled hoe; tools to the pickaxe standard): a 1.25 m ash haft with a slight taper, a darker patch where the hands go and a rounded
			# end, a socket cone, a goose-neck that bends down from it, and a thin trapezoid blade plate (a real polygon plate, dished, rolled edge) set a little back toward the grip.
			# Mesh axes: haft along x (grip at -x), blade hangs toward +z and is wide across y. Iron and steel (bits "metal") are on the metal surface like the shovels.
			var metal_blade: bool = bits.has("metal")
			var blade: Color = color
			var ash: Color = Color(0.42, 0.3, 0.17)
			var rough: float = 0.65

			if metal_blade:
				blade = tier_metal(bits, Color(0.25, 0.25, 0.25) if bits.has("steel") else Color(0.1, 0.095, 0.088))   # the tier's metal (TIER_METAL)
			elif absf(color.r - color.b) < 0.1:
				blade = Color(0.22, 0.175, 0.12)                                                               # stone: matt grey, rough, tied on with twine below
			else:
				blade = ash.darkened(0.15)                                                                      # wood: the same ash as the haft, a little darker

			_cyl_taper(parts, 0.0195, 0.0185, 0.42, Vector3(0.24, 0.0, 0.0), _tone(ash, 1, 0.1), 10)
			_cyl_taper(parts, 0.0185, 0.0195, 0.42, Vector3(-0.18, 0.0, 0.0), _tone(ash, 2, 0.1), 10)
			_cyl_taper(parts, 0.0195, 0.021, 0.42, Vector3(-0.6, 0.0, 0.0), _tone(ash, 3, 0.1), 10)
			_wrap(parts, -0.28, -0.12, 0.0202)                                                                        # a dark leather wrap with visible spiral turns where the hands go
			_sph(parts, 0.021, Vector3(0.8, 1.0, 1.0), Vector3(-0.815, 0.0, 0.0), _tone(ash, 4, 0.06))           # the rounded end
			var stone_blade: bool = bits.is_empty() and absf(color.r - color.b) < 0.1
			_cyl_taper(parts, 0.022, 0.034 if not stone_blade else 0.0195, 0.1, Vector3(0.4, 0.0, 0.0), blade * 1.5 if metal_blade else ash.darkened(0.15))   # the socket cone (a plain haft end for a stone head)
			if metal_blade:
				_metal(parts, rough, 0.3)

			_cyl_taper(parts, 0.03, 0.03, 0.02, Vector3(0.455, 0.0, 0.0), blade * 1.3 if metal_blade else ash.darkened(0.15))   # the small socket flange where the neck enters
			if metal_blade:
				_metal(parts, rough, 0.3)

			for k in range(3):                                                                                        # the goose-neck: a 70 degree bend toward +z
				var phi: float = (float(k) + 0.5) * deg_to_rad(70.0) / 3.0
				_box_rot(parts, Vector3(0.045, 0.024, 0.024), Vector3(0.45 + 0.08 * sin(phi), 0.0, 0.08 * (1.0 - cos(phi))), Vector3(0.0, -phi, 0.0), blade * 1.5 if metal_blade else ash.darkened(0.1))
				if metal_blade:
					_metal(parts, rough, 0.3)

			if bits.is_empty() and absf(color.r - color.b) < 0.1:
				for k in range(3):                                                                              # a stone blade is tied on: three turns of twine wound round the neck, slanted, in two tones
					var along: Vector3 = Vector3(cos(0.6), 0.0, sin(0.6))
					var turn: Basis = Basis(Vector3.UP, -0.6) * Basis.from_euler(Vector3(0.0, 0.0, -PI * 0.5 + 0.25))
					parts.append([_twine_band(), Transform3D(turn, Vector3(0.49, 0.0, 0.015) + along * 0.013 * float(k)), Color(0.55, 0.42, 0.2) if k % 2 == 0 else Color(0.38, 0.28, 0.13)])

			var frame: Transform3D = Transform3D(Basis(Vector3.UP, -0.2) * Basis(Vector3(0.0, 0.0, 1.0), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0)), Vector3(0.522, 0.0, 0.05))
			_plate(parts, 0.0, 0.13, 0.18, 0, 8, blade, true, metal_blade, rough, 0.3, frame, 1, 2.6 if stone_blade else 1.0)   # the blade plate, hanging toward +z, wide across y (a chunky stone head is thicker)
			_plate(parts, 0.0, 0.13, 0.18, 8, 12, Color(0.55, 0.55, 0.52) if bits.has("steel") else blade * 1.9, false, metal_blade, rough, 0.3, frame, 1)   # its bright, worn cutting edge
		"rake":
			# A garden rake (Dave 13 Dec 2026: "it needs a new model or procedurally made model because its just a hoe right now"): the hoe's 1.25 m ash haft, then a head
			# 0.42 m wide across y at its end with teeth pointing toward +z, held by two braces from the haft. Wood (no bits): a wooden head with fat round pegs; a metal tier
			# (bits "metal"): a socket, a thin forged bar with 12 slim tapered tines and rod braces in the tier's metal (TIER_METAL). Mesh axes as the hoe: haft along x, grip at -x.
			var metal_head: bool = bits.has("metal")
			var ash: Color = Color(0.42, 0.3, 0.17)
			var head: Color = tier_metal(bits, color) if metal_head else ash.darkened(0.12)
			var rough: float = 0.6
			_cyl_taper(parts, 0.0195, 0.0185, 0.42, Vector3(0.24, 0.0, 0.0), _tone(ash, 1, 0.1), 10)
			_cyl_taper(parts, 0.0185, 0.0195, 0.42, Vector3(-0.18, 0.0, 0.0), _tone(ash, 2, 0.1), 10)
			_cyl_taper(parts, 0.0195, 0.021, 0.42, Vector3(-0.6, 0.0, 0.0), _tone(ash, 3, 0.1), 10)
			_wrap(parts, -0.28, -0.12, 0.0202)
			_sph(parts, 0.021, Vector3(0.8, 1.0, 1.0), Vector3(-0.815, 0.0, 0.0), _tone(ash, 4, 0.06))
			var bar_x: float = 0.53
			var spread: float = 0.42
			var teeth: int = 12 if metal_head else 9
			if metal_head:
				_cyl_taper(parts, 0.021, 0.016, 0.09, Vector3(0.475, 0.0, 0.0), head * 0.8)                      # the socket over the haft end
				_metal(parts, rough, 0.6)
				_box(parts, Vector3(0.018, spread, 0.016), Vector3(bar_x, 0.0, 0.0), head)                        # the forged bar
				_metal(parts, rough, 0.6)
			else:
				_cyl_taper(parts, 0.0185, 0.017, 0.07, Vector3(0.48, 0.0, 0.0), _tone(ash, 6, 0.1), 10)           # the haft runs on into the beam
				_box(parts, Vector3(0.04, spread, 0.032), Vector3(bar_x, 0.0, 0.0), head)                         # the wooden head beam
			for brace in range(2):                                                                                # two braces from the haft to the head, a "bow" either side
				var side: float = -1.0 if brace == 0 else 1.0
				var from: Vector2 = Vector2(0.39, 0.0)
				var to: Vector2 = Vector2(bar_x, side * spread * 0.32)
				var mid: Vector2 = (from + to) * 0.5
				var thick: float = 0.01 if metal_head else 0.016
				_box_rot(parts, Vector3(from.distance_to(to), thick, thick), Vector3(mid.x, mid.y, 0.0), Vector3(0.0, 0.0, (to - from).angle()), head if metal_head else _tone(ash, 5 + brace, 0.08))
				if metal_head:
					_metal(parts, rough, 0.6)
			for k in range(teeth):                                                                                # the teeth, along y, pointing toward +z
				var y: float = lerpf(-spread * 0.46, spread * 0.46, float(k) / float(teeth - 1))
				if metal_head:
					var tine: CylinderMesh = CylinderMesh.new()
					tine.top_radius = 0.0025
					tine.bottom_radius = 0.0055
					tine.height = 0.075
					tine.radial_segments = 5
					tine.rings = 1
					parts.append([tine, Transform3D(Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)), Vector3(bar_x, y, 0.045)), head.darkened(0.05)])
					_metal(parts, rough, 0.6)
				else:
					_cyl(parts, 0.007, 0.07, Vector3(bar_x, y, 0.05), Vector3(PI * 0.5, 0.0, 0.0), _tone(ash.darkened(0.05), k, 0.08))
		"knife":
			# A stone knife (Dave 2026-10-25: tools to the pickaxe standard; review: matt stone, wrapped handle, leaf blade): a short ash handle wrapped in three dark hide bands,
			# a bound joint where the blade is set straight into it, and a leaf-shaped knapped stone blade, thick straight back along -z, curved cutting edge toward +z, slightly
			# chipped, about as long as the handle (about 23 cm overall). No sheen. Mesh axes: handle at -x, blade pointing +x.
			var stone: Color = Color(0.3, 0.26, 0.19)                                                                                                 # matt grey-brown stone (linear; about sRGB 120, 110, 95 on screen)
			var hide: Color = Color(0.22, 0.13, 0.07)
			if bits.has("glass"):                                                                                                                     # obsidian: black volcanic glass
				stone = Color(0.012, 0.012, 0.018)
			elif bits.has("metal"):
				stone = color   # a forged iron or steel blade in its looks.json colour (Mission 001 phase 2c)
			stone = tier_metal(bits, stone)                                                                                                           # a metal tier's own colour (TIER_METAL; knives and chisels)
			for k in range(4):
				_cyl(parts, 0.016, 0.03, Vector3(-0.1 + 0.03 * float(k) + 0.015, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), _tone(Color(0.38, 0.25, 0.13), k, 0.04))
			for k in range(2):
				_cyl(parts, 0.0185, 0.016, Vector3(-0.07 + 0.04 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.1, 0.06, 0.03))    # two darker rope stripes
			_cyl(parts, 0.0195, 0.016, Vector3(0.006, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), hide.darkened(0.1))                                      # the bound joint
			_plate(parts, 0.012, 0.125, 0.042, 0, 12, stone, true, false, 0.9, 0.0, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.0)), 3, 2.4)   # one flaked leaf blade (a real plate: a ridge down the middle, thin edges both sides, a pointed tip)
			_box(parts, Vector3(0.1, 0.014, 0.006), Vector3(0.06, 0.0, -0.0185), stone.darkened(0.12))                                                  # the thick straight back
			_box_rot(parts, Vector3(0.012, 0.012, 0.012), Vector3(0.05, 0.0, 0.021), Vector3(0.0, 0.5, 0.0), stone.darkened(0.2))                       # a chipped notch on the edge
		"needle":
			# A sewing needle: a thin steel shank with a flattened head carrying the eye (a tiny dark gap) and a sharp tapered point.
			_cyl_taper(parts, 0.004, 0.002, 0.12, Vector3(0.0, 0.0, 0.0), color)
			_box(parts, Vector3(0.016, 0.003, 0.008), Vector3(-0.06, 0.0, 0.0), color.lightened(0.15))
			_box(parts, Vector3(0.006, 0.0035, 0.003), Vector3(-0.062, 0.0, 0.0), dark)
		"rod":
			# A fishing rod (item 75) or a wooden pin (bits "pin", item 233). The rod: a tapering ash cane 1.6 m, a leather-wrapped handle at the butt (-x), a small reel on a seat below it,
			# three guide rings and a pale line running to the tip. The pin: a short tapered peg with a rounded head.
			var cane: Color = color if bits.has("own_cane") else Color(0.46, 0.3, 0.14)                              # the warm brown of the ground rod; the Good and Quality rods (R-FISH-GEAR-TIERS) their own wood
			if bits.has("pin"):
				_cyl_taper(parts, 0.011, 0.016, 0.1, Vector3(0.1, 0.0, 0.0), _tone(color, 1, 0.05), 14)
				_cyl_taper(parts, 0.004, 0.011, 0.18, Vector3(-0.04, 0.0, 0.0), _tone(color, 2, 0.05), 14)
				_sph(parts, 0.0175, Vector3(0.9, 1.0, 1.0), Vector3(0.155, 0.0, 0.0), _tone(color, 3, 0.05))
			else:
				for k in range(3):                                                                                   # the cane in three clear tones, thick at the butt and fine at the tip
					var x0: float = -0.55 + 0.45 * float(k)
					var x1: float = x0 + 0.45 if k < 2 else 0.8
					_cyl_taper(parts, _cane_r(x0), _cane_r(x1), x1 - x0, Vector3(0.5 * (x0 + x1), 0.0, 0.0), _tone(cane, [2, 5, 8][k], 0.16))
				_cyl(parts, 0.017, 0.06, Vector3(-0.6, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), cane.darkened(0.15))   # the butt under the wrap
				_wrap(parts, -0.8, -0.58, 0.019)                                                                      # the leather handle, one continuous spiral wrap
				_box(parts, Vector3(0.05, 0.012, 0.02), Vector3(-0.46, -0.0215, 0.0), cane.darkened(0.3))             # the reel seat on the cane
				_cyl(parts, 0.022, 0.02, Vector3(-0.46, -0.049, -0.012), Vector3(PI * 0.5, 0.0, 0.0), Color(0.16, 0.12, 0.09))   # a small dark iron reel drum, set toward the near side
				_cyl(parts, 0.027, 0.004, Vector3(-0.46, -0.049, -0.026), Vector3(PI * 0.5, 0.0, 0.0), Color(0.26, 0.2, 0.15))   # its side plate, facing the viewer
				var line: Array = [Vector2(-0.46, -0.027)]                                                           # the line: reel top, up to each guide, on to the tip
				for k in range(4):
					var gx: float = -0.1 + 0.28 * float(k) if k < 3 else 0.78
					var gy: float = -(_cane_r(gx) + 0.005)
					var ring: TorusMesh = TorusMesh.new()
					ring.inner_radius = 0.0055
					ring.outer_radius = 0.0075
					ring.rings = 6
					ring.ring_segments = 3
					parts.append([ring, Transform3D(Basis.from_euler(Vector3(0.0, 0.0, PI * 0.5)), Vector3(gx, gy, 0.0)), Color(0.3, 0.28, 0.25)])
					line.append(Vector2(gx, gy))
				line.append(Vector2(0.8, 0.0))

				for k in range(line.size() - 1):
					var from: Vector2 = line[k]
					var to: Vector2 = line[k + 1]
					var span: Vector2 = to - from
					_cyl(parts, 0.0014, span.length(), Vector3(0.5 * (from.x + to.x), 0.5 * (from.y + to.y), 0.0), Vector3(0.0, 0.0, atan2(span.y, span.x) - PI * 0.5), Color(0.85, 0.82, 0.72))
		"bow":
			# A simple homemade self bow (item 269), braced, at real size (Dave 10 Nov 2026: "the bow is also too small ... how big it should be for a simple homemade bow to actually work"):
			# a self bow is about the archer's height, 1.6 to 1.8 m nock to nock (shorter staves stack and break), so BOW_HALF_M each side of the grip, with a brace height
			# (string to the back of the grip) of BOW_BRACE_M. One stave of bent wood, thick at the grip and fine at the tips, curving toward +z with the straight string
			# along z = 0, a leather grip wrap round the middle and bone nocks at the tips. Mesh axes: limbs along x, the back of the bow toward +z (away from the archer), flat in y.
			# bits "held": no string (the hand's bow draws its own, which follows the drawing hand; held_item.gd).
			var stave: Color = Color(0.42, 0.28, 0.14)
			var pts: Array = []
			var steps: int = 16

			for k in range(steps + 1):
				var u: float = -1.0 + 2.0 * float(k) / float(steps)
				pts.append(Vector2(BOW_HALF_M * u, BOW_BRACE_M * (1.0 - u * u)))

			for k in range(steps):
				var mid: float = absf(-1.0 + (2.0 * float(k) + 1.0) / float(steps))
				_tube(parts, pts[k], pts[k + 1], 0.017 - 0.0095 * mid, _tone(stave, k, 0.03), 8)

			for k in range(4):
				_cyl(parts, 0.0195, 0.03, Vector3(-0.045 + 0.03 * float(k), 0.0, BOW_BRACE_M), Vector3(0.0, 0.0, PI * 0.5), Color(0.14, 0.08, 0.04) if k % 2 == 0 else Color(0.22, 0.13, 0.07))   # the leather grip wrap, 12 cm

			for end in [-1.0, 1.0]:
				_cone(parts, 0.009, 0.035, Vector3(end * (BOW_HALF_M + 0.012), 0.0, 0.0), Color(0.75, 0.7, 0.6))                  # a bone nock at each tip

			if not bits.has("held"):
				_cyl(parts, BOW_STRING_R, 2.0 * BOW_HALF_M, Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.85, 0.82, 0.72))   # the string
		"arrow":
			# An arrow (items 270 wooden, 271 stone-headed with bits ["stone"]), real size 0.7 m: a straight ash shaft, a nock at the back (-x), three feather vanes (one darker cock feather)
			# and a point at +x: the wooden arrow is sharpened and fire-hardened, the stone arrow has a flaked leaf head lashed on with twine.
			var shaft_wood: Color = Color(0.5, 0.36, 0.18)
			var bolt: bool = bits.has("bolt")   # a crossbow bolt (3 Dec 2026 audit): half the arrow's length, twice as thick, two leather vanes
			_cyl_taper(parts, 0.014 if bolt else 0.0056, 0.012 if bolt else 0.0056, 0.32 if bolt else 0.62, Vector3(0.11 if bolt else -0.04, 0.0, 0.0), _tone(shaft_wood, 1, 0.05), 8)

			for k in range(0 if bolt else 3):                                                                # the three feather vanes, 120 degrees apart (a bolt has its two leather ones)
				var ang: float = TAU * float(k) / 3.0
				_box_rot(parts, Vector3(0.08, 0.014, 0.0025), Vector3(-0.3, 0.011 * cos(ang), 0.011 * sin(ang)), Vector3(ang, 0.0, 0.0), Color(0.5, 0.4, 0.3) if k != 0 else Color(0.25, 0.19, 0.14))

			_box(parts, Vector3(0.024 if bolt else 0.012, 0.024 if bolt else 0.012, 0.024 if bolt else 0.012), Vector3(-0.055 if bolt else -0.355, 0.0, 0.0), Color(0.12, 0.08, 0.05))   # the nock

			if bolt:
				for y in [-1.0, 1.0]:
					_box(parts, Vector3(0.06, 0.026, 0.004), Vector3(-0.015, 0.022 * y, 0.0), Color(0.3, 0.2, 0.12))

			if bits.has("stone"):
				_plate(parts, 0.285, 0.1, 0.05, 0, 12, Color(0.3, 0.27, 0.22), true, false, 0.9, 0.0, Transform3D(Basis.IDENTITY, Vector3.ZERO), 4, 1.6)
				_cyl(parts, 0.0075, 0.012, Vector3(0.285, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5 + 0.3), Color(0.5, 0.36, 0.16))   # twine lashing under the head
				_cyl(parts, 0.0075, 0.012, Vector3(0.298, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5 + 0.3), Color(0.34, 0.24, 0.1))
			elif has_tier(bits):
				_cyl(parts, 0.015 if bolt else 0.0072, 0.03, Vector3(0.27, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), tier_metal(bits, Color.BLACK) * 0.8)   # a forged socket on the shaft (bronze, iron or steel: TIER_METAL)
				_metal(parts, 0.5, 0.5)
				_cone(parts, 0.017 if bolt else 0.009, 0.06, Vector3(0.31, 0.0, 0.0), tier_metal(bits, Color.BLACK))                       # a bodkin point
				_metal(parts, 0.5, 0.5)
			else:
				_cone(parts, 0.012 if bolt else 0.0056, 0.07, Vector3(0.3, 0.0, 0.0), shaft_wood.darkened(0.35))                         # the sharpened, fire-hardened point
		"crossbow":
			# A crossbow lying flat (refs: 13th-15th-century European crossbows): a wooden stock (tiller) along x with the butt at -x, a nut and trigger lever under it,
			# a prod across the front bowed toward +x in five segments (wood and horn; a metal tier in bits gives a steel prod, the heavy crossbow), the string
			# drawn back to the nut, and an iron stirrup at the very front for spanning it with the foot. About 0.7 m long at size 1.
			var stock: Color = Color(0.36, 0.22, 0.1)
			var prod: Color = tier_metal(bits, Color(0.42, 0.3, 0.16))
			var metal_prod: bool = has_tier(bits)
			_box(parts, Vector3(0.62, 0.04, 0.045), Vector3(-0.05, 0.0, 0.0), _tone(stock, 1, 0.08))                  # the tiller
			_box(parts, Vector3(0.14, 0.06, 0.05), Vector3(-0.32, -0.01, 0.0), _tone(stock, 3, 0.08))                  # the butt, a little deeper
			_box_rot(parts, Vector3(0.12, 0.008, 0.012), Vector3(-0.12, -0.03, 0.0), Vector3(0.0, 0.0, 0.25), Color(0.1, 0.1, 0.11))   # the trigger lever under the stock
			_cyl(parts, 0.014, 0.03, Vector3(0.0, 0.025, 0.0), Vector3(PI * 0.5, 0.0, 0.0), Color(0.75, 0.7, 0.6))     # the bone nut that holds the string
			var ends: Array = []
			for k in range(5):                                                                                       # the prod, bowed forward: each segment turned a little further back
				var t: float = (float(k) - 2.0) / 2.0
				var z: float = 0.07 * (float(k) - 2.0)
				_box_rot(parts, Vector3(0.025, 0.02, 0.075), Vector3(0.25 - 0.03 * t * t, 0.0, z), Vector3(0.0, -0.35 * t, 0.0), prod)
				if metal_prod:
					_metal(parts, 0.45, 0.6)
				if k == 0 or k == 4:
					ends.append(Vector3(0.25 - 0.03 - 0.01, 0.0, z * 1.2))
			for e in ends:
				_tube(parts, Vector2(e.x, e.z), Vector2(0.0, 0.0), 0.0015, Color(0.8, 0.75, 0.6), 4)                  # the string from each prod tip back to the nut
			_torus(parts, 0.04, 0.006, Vector3(0.31, 0.0, 0.0), Color(0.12, 0.12, 0.13))                             # the stirrup
			_metal(parts, 0.6, 0.4)
		"quiver":
			# A hide quiver (item 272), about 55 cm: a tapering leather tube with a darker rim and seam, a carrying strap loop and the feathered ends of four arrows standing out of the mouth.
			# Mesh axes: tube along x, mouth at +x.
			var hide_q: Color = Color(0.3, 0.17, 0.08)
			_cyl_taper(parts, 0.045, 0.06, 0.5, Vector3(0.0, 0.0, 0.0), _tone(hide_q, 1, 0.05), 12)
			_cyl_taper(parts, 0.063, 0.063, 0.02, Vector3(0.245, 0.0, 0.0), hide_q.darkened(0.3), 12)                      # the rim
			_cyl_taper(parts, 0.046, 0.046, 0.03, Vector3(-0.25, 0.0, 0.0), hide_q.darkened(0.2), 12)                    # the base cap
			_box(parts, Vector3(0.48, 0.004, 0.01), Vector3(0.0, 0.058, 0.0), hide_q.darkened(0.4))                      # the stitched seam
			_torus_v(parts, 0.1, 0.006, Vector3(0.05, 0.0, 0.0), Color(0.2, 0.12, 0.06))                                 # the carrying strap loop

			for k in range(4):
				var off: Vector2 = Vector2(cos(float(k) * 1.7), sin(float(k) * 1.7)) * 0.02
				_cyl(parts, 0.0035, 0.22, Vector3(0.34 + 0.01 * float(k), off.x, off.y), Vector3(0.0, 0.0, PI * 0.5), Color(0.5, 0.36, 0.18))
				_box_rot(parts, Vector3(0.07, 0.02, 0.003), Vector3(0.42 + 0.01 * float(k), off.x, off.y), Vector3(float(k) * 1.0, 0.0, 0.0), Color(0.85, 0.82, 0.74) if k != 2 else Color(0.35, 0.3, 0.26))   # fletching
		"torch":
			# Unlit: the stick with a wrapped head and twine bands, no flame. The vertex colours are linear, the held torch's materials are sRGB, so
			# the same look goes through _lin (held_item.gd's torch has these colours and proportions).
			_cyl_fine(parts, 0.016, 0.44, Vector3(-0.022, 0.0, 0.0), Color(0.42, 0.3, 0.17))                   # the stick
			_cyl_fine(parts, 0.0185, 0.17, Vector3(0.1, 0.0, 0.0), Color(0.2, 0.14, 0.09))                      # the grimy top of the stick
			_cyl_fine(parts, 0.045, 0.14, Vector3(0.17, 0.0, 0.0), Color(0.26, 0.17, 0.1))                      # the wrapped head
			_cyl_fine(parts, 0.0455, 0.047, Vector3(0.2115, 0.0, 0.0), Color(0.16, 0.1, 0.065))                 # the charred top third
			_cyl_fine(parts, 0.047, 0.015, Vector3(0.235, 0.0, 0.0), Color(0.1, 0.06, 0.04))                    # soot on the very top
			_cyl_fine(parts, 0.0475, 0.012, Vector3(0.125, 0.0, 0.0), Color(0.34, 0.26, 0.17))                  # dark rope bands
			_cyl_fine(parts, 0.0485, 0.012, Vector3(0.19, 0.0, 0.0), Color(0.34, 0.26, 0.17))
		"pot":
			# A clay cooking pot: round belly, narrow neck, flared rim and two small lug handles.
			_sph(parts, 0.11, Vector3(1.0, 0.85, 1.0), Vector3(0.0, -0.025, 0.0), color)
			_cyl(parts, 0.06, 0.04, Vector3(0.0, 0.06, 0.0), Vector3.ZERO, color.darkened(0.1))
			_torus(parts, 0.065, 0.014, Vector3(0.0, 0.082, 0.0), dark)
			_box(parts, Vector3(0.05, 0.025, 0.02), Vector3(0.115, 0.0, 0.0), dark)
			_box(parts, Vector3(0.05, 0.025, 0.02), Vector3(-0.115, 0.0, 0.0), dark)
			_cyl(parts, 0.05, 0.012, Vector3(0.0, 0.075, 0.0), Vector3.ZERO, Color(0.12, 0.08, 0.06))   # dark mouth
		"bucket":
			# A wooden stave bucket: tapering sides with the stave joints showing, two dark wooden hoops, a rope bail across the top.
			_frustum(parts, 0.085, 0.11, 0.2, Vector3.ZERO, color)
			var stave: Color = color.darkened(0.4)

			for n in 8:
				var turn: float = float(n) * TAU / 8.0
				_box_rot(parts, Vector3(0.006, 0.2, 0.006), Vector3(sin(turn) * 0.0985, 0.0, cos(turn) * 0.0985), Vector3(0.0, turn, 0.0), stave)

			_torus(parts, 0.1, 0.008, Vector3(0.0, -0.05, 0.0), Color(0.3, 0.2, 0.11))
			_torus(parts, 0.108, 0.008, Vector3(0.0, 0.06, 0.0), Color(0.3, 0.2, 0.11))
			_cyl(parts, 0.1, 0.01, Vector3(0.0, 0.085, 0.0), Vector3.ZERO, Color(0.07, 0.05, 0.04))     # dark inside
			_torus_v(parts, 0.1, 0.007, Vector3(0.0, 0.1, 0.0), Color(0.75, 0.62, 0.38))                  # the rope bail
		"skin":
			# A waterskin: a plump bag of hide, sewn seam down the side, a short neck bound with cord and a wooden stopper, a strap loop.
			_sph(parts, 0.09, Vector3(1.0, 1.25, 0.7), Vector3.ZERO, color)
			_sph(parts, 0.07, Vector3(1.0, 1.0, 0.5), Vector3(0.0, -0.01, 0.03), light)
			_cyl(parts, 0.02, 0.05, Vector3(0.0, 0.12, 0.0), Vector3.ZERO, dark)
			_torus(parts, 0.021, 0.005, Vector3(0.0, 0.105, 0.0), Color(0.7, 0.6, 0.38))
			_cyl(parts, 0.017, 0.025, Vector3(0.0, 0.155, 0.0), Vector3.ZERO, Color(0.55, 0.4, 0.22))
			_box(parts, Vector3(0.006, 0.18, 0.006), Vector3(0.0, 0.0, -0.062), dark)
			_torus_v(parts, 0.035, 0.005, Vector3(0.06, 0.08, 0.0), dark)
		"flint":
			# Flint (Sal's request, priority 1): a rounded, waxy dark grey-brown nodule with a chalky pale rind on one side and three glassy chip scars where flakes
			# came off (conchoidal fracture): the silhouette is a lumpy potato with flat bites taken out, so it cannot be mistaken for a smooth stone.
			var rind: Color = Color(0.78, 0.72, 0.6)
			_sph(parts, 0.075, Vector3(1.15, 0.7, 0.95), Vector3(0.0, -0.03, 0.0), color)
			_sph(parts, 0.05, Vector3(1.0, 0.75, 0.9), Vector3(0.06, -0.035, 0.02), _tone(color, 2, 0.1))
			_sph(parts, 0.045, Vector3(1.0, 0.7, 1.0), Vector3(-0.055, -0.03, -0.03), _tone(color, 5, 0.1))
			_sph(parts, 0.04, Vector3(1.3, 0.35, 1.0), Vector3(-0.03, -0.045, 0.06), rind)
			for k in 3:
				_box_rot(parts, Vector3(0.035, 0.006, 0.03), Vector3(-0.04 + 0.05 * float(k), 0.012 + 0.006 * float(k % 2), -0.02 + 0.02 * float(k)), Vector3(0.0, 0.6 * float(k), 0.35), color.lightened(0.28))
		"pyrite":
			# Pyrite, fool's gold (priority 1): a cluster of brass-yellow cubes, each a little different in size and turn, with a dark seam where they meet: a blocky
			# silhouette with straight edges and flat faces, nothing round, so it is told apart from gold nuggets and from flint at once.
			var brass: Color = Color(0.82, 0.68, 0.2)
			for k in 6:
				var a: float = TAU * float(k) / 6.0
				var sz: float = 0.045 + 0.012 * float(k % 3)
				_box_rot(parts, Vector3(sz, sz, sz), Vector3(cos(a) * 0.04, -0.04 + 0.02 * float(k % 2) + sz * 0.5, sin(a) * 0.04), Vector3(0.3 * float(k), 0.5 * float(k), 0.2 * float(k % 3)), _tone(brass, k, 0.12))
			_box(parts, Vector3(0.1, 0.03, 0.1), Vector3(0.0, -0.055, 0.0), Color(0.3, 0.27, 0.22))
			_box_rot(parts, Vector3(0.06, 0.06, 0.06), Vector3(0.0, 0.015, 0.0), Vector3(0.4, 0.8, 0.3), brass.lightened(0.15))
		"obsidian":
			# Obsidian (priority 1): volcanic glass, a black angular shard: a tall pointed slab with a smooth curved chip face (a shell-shaped scoop) and razor edges;
			# glossy and nearly black with pale grey highlights on the facets. The silhouette is a sharp triangle, unlike the rounded flint and the cubic pyrite.
			var glass: Color = Color(0.06, 0.06, 0.08)
			_wedge(parts, 0.07, 0.15, 0.09, Vector3(0.0, -0.02, 0.0), glass)
			_wedge(parts, 0.05, 0.11, 0.06, Vector3(0.035, -0.035, 0.03), glass.lightened(0.05))
			_box_rot(parts, Vector3(0.05, 0.1, 0.012), Vector3(-0.02, 0.01, 0.04), Vector3(0.0, 0.4, 0.35), Color(0.22, 0.24, 0.3))
			_box_rot(parts, Vector3(0.03, 0.06, 0.01), Vector3(0.02, 0.03, -0.04), Vector3(0.0, -0.5, -0.3), Color(0.3, 0.32, 0.4))
			_sph(parts, 0.03, Vector3(1.6, 0.25, 1.0), Vector3(-0.02, -0.05, 0.0), glass.lightened(0.1))
		"leather":
			# Leather (processed hide, leather, fine and heavy leather): a flat sheet folded once, a visible thick edge and a rolled corner; bits "thick" for heavy leather,
			# "fine" for smooth thin leather. The colour tells the grade.
			var th: float = 0.034 if bits.has("thick") else (0.014 if bits.has("fine") else 0.022)
			_box(parts, Vector3(0.24, th, 0.18), Vector3(0.0, -0.05 + th * 0.5, 0.0), color)
			_box(parts, Vector3(0.2, th, 0.16), Vector3(0.02, -0.05 + th * 1.5, 0.0), color.lightened(0.06))
			_cyl(parts, th * 0.7, 0.16, Vector3(-0.11, -0.05 + th * 2.2, 0.0), Vector3(PI * 0.5, 0.0, 0.0), dark)
			_box(parts, Vector3(0.012, th * 2.0, 0.17), Vector3(0.12, -0.05 + th, 0.0), color.darkened(0.2))
		"rivets":
			# Rivets: a small pile of iron pins with round flat heads, lying every way, a few heads up.
			for k in 9:
				var a2: float = TAU * float(k) / 9.0 + 0.3
				var at2: Vector3 = Vector3(cos(a2) * 0.035 * float(1 + k % 2), -0.05 + 0.012 * float(k % 3), sin(a2) * 0.035 * float(1 + k % 2))
				_cyl(parts, 0.004, 0.05, at2, Vector3(0.0, a2, PI * 0.5 + 0.3 * float(k % 3)), color)
				_cyl(parts, 0.011, 0.005, at2 + Vector3(cos(a2) * 0.024, 0.0, -sin(a2) * 0.024), Vector3(0.0, a2, PI * 0.5), color.lightened(0.15))
		"club":
			# A hardwood club: a stout shaft with a grip wrapped near the thin end and a heavy swollen striking end with a rounded head, a knot and a worn pale top.
			_cyl_taper(parts, 0.016, 0.034, 0.34, Vector3(-0.17, 0.0, 0.0), _tone(color, 1, 0.08))
			_cyl_taper(parts, 0.034, 0.05, 0.14, Vector3(0.07, 0.0, 0.0), _tone(color, 2, 0.1))
			_sph(parts, 0.05, Vector3(0.8, 1.0, 1.0), Vector3(0.15, 0.0, 0.0), color.lightened(0.08))
			for k in 4:
				_cyl(parts, 0.019, 0.012, Vector3(-0.28 + 0.02 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.28, 0.17, 0.09) if k % 2 == 0 else Color(0.18, 0.1, 0.05))
			_sph(parts, 0.012, Vector3.ONE, Vector3(0.06, 0.04, 0.03), dark)
		"scraper":
			# A hide scraper: a short wrapped wooden handle with a wide flat flint blade lashed to its end, broad edge across the end, chipped, with thong bands.
			for k in range(4):
				_cyl(parts, 0.017, 0.03, Vector3(-0.1 + 0.03 * float(k) + 0.015, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), _tone(Color(0.4, 0.27, 0.14), k, 0.06))
			for k in range(3):
				_cyl(parts, 0.0195, 0.012, Vector3(0.02 + 0.016 * float(k), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.24, 0.14, 0.07) if k % 2 == 0 else Color(0.14, 0.08, 0.04))
			var flint_dark: Color = Color(0.28, 0.25, 0.21)
			_box_rot(parts, Vector3(0.05, 0.012, 0.085), Vector3(0.085, 0.0, 0.0), Vector3(0.0, 0.0, 0.0), flint_dark)
			_box_rot(parts, Vector3(0.012, 0.013, 0.085), Vector3(0.112, 0.0, 0.0), Vector3(0.0, 0.0, 0.0), flint_dark.lightened(0.3))
			_box_rot(parts, Vector3(0.016, 0.014, 0.018), Vector3(0.1, 0.0, 0.04), Vector3(0.0, 0.5, 0.0), flint_dark.darkened(0.2))
		"sickle":
			# A sickle: a short grip handle and a blade that bends round in a half circle toward +z, thin steel-grey with a row of pale flint teeth along the inside edge
			# (the plain sickle only; a metal tier's blade is one edge of its metal).
			for k in range(3):
				_cyl(parts, 0.018, 0.045, Vector3(-0.085 + 0.045 * float(k) + 0.02, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), _tone(Color(0.4, 0.27, 0.14), k, 0.07))
			_cyl(parts, 0.02, 0.012, Vector3(-0.1, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.2, 0.12, 0.06))
			var sc_r: float = 0.11
			var sickle_blade: Color = tier_metal(bits, Color(0.4, 0.42, 0.45))                                 # the tier's metal (TIER_METAL)
			for k in range(10):
				var a0: float = 2.4 * float(k) / 10.0
				var a1: float = 2.4 * float(k + 1) / 10.0
				var m0: float = (a0 + a1) * 0.5
				var pt: Vector3 = Vector3(0.07 + sc_r * sin(m0), 0.0, sc_r - sc_r * cos(m0))
				_box_rot(parts, Vector3(0.036, 0.004, 0.02 - 0.012 * float(k) / 10.0), pt, Vector3(0.0, -m0, 0.0), sickle_blade)
				if k % 2 == 0 and k > 1 and not has_tier(bits):   # flint teeth on the plain (stone age) sickle only: on a cast or forged blade they read as white specks (picture checker, 26 Nov 2026)
					_box_rot(parts, Vector3(0.012, 0.006, 0.01), pt + Vector3(-sin(m0 + 1.57) * 0.0, 0.0, 0.0) + Vector3(-cos(m0) * 0.012, 0.0, -sin(m0) * 0.012), Vector3(0.0, -m0, 0.0), Color(0.75, 0.7, 0.58))
		"scythe":
			# A scythe: a tall bent haft with two short side grips and a long thin curved iron blade swept out sideways (+z) from its top, held out at the end of the haft.
			for k in range(20):
				_cyl(parts, 0.016, 0.055, Vector3(-0.55 + 0.055 * float(k) + 0.027, 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5), _tone(Color(0.45, 0.32, 0.17), k, 0.07))
			for gx in [-0.2, 0.08]:
				_cyl(parts, 0.012, 0.12, Vector3(gx, 0.0, 0.06), Vector3(PI * 0.5, 0.0, 0.0), Color(0.4, 0.28, 0.15))
			_box(parts, Vector3(0.05, 0.03, 0.03), Vector3(0.55, 0.0, 0.0), Color(0.12, 0.12, 0.13))
			var scythe_blade: Color = tier_metal(bits, Color(0.5, 0.52, 0.56))                               # the tier's metal (TIER_METAL)
			for k in range(14):
				var b0: float = 1.25 * float(k) / 14.0
				var b1: float = 1.25 * float(k + 1) / 14.0
				var bm: float = (b0 + b1) * 0.5
				var bp: Vector3 = Vector3(0.57 + 0.5 * sin(bm), 0.0, 0.5 * (1.0 - cos(bm)))
				_box_rot(parts, Vector3(0.1, 0.005, 0.055 - 0.035 * float(k) / 14.0), bp, Vector3(0.0, -bm, 0.0), scythe_blade)
			_metal(parts)
		"striker":
			# A steel striker for flint: a flat strip of dark steel bent into a C that fits the fingers, a notch at one end, plain and scuffed.
			for k in range(8):
				var s0: float = -1.1 + 2.2 * float(k) / 7.0
				_box_rot(parts, Vector3(0.016, 0.006, 0.014), Vector3(0.04 * sin(s0), 0.0, 0.04 * (1.0 - cos(s0)) * 1.6), Vector3(0.0, -s0 * 0.9, 0.0), Color(0.09, 0.09, 0.1) if k % 3 != 0 else Color(0.22, 0.22, 0.24))
			_metal(parts)
		"ore":
			# An ore lump (copper, tin, iron): a rough grey-brown rock of three blobs and a few flat chips, with speckles and thin veins of the metal's mineral colour
			# (bits[0], a hex colour: green for copper, dark brown for tin, rust red for iron) breaking out of the surface, so the rock is told from plain stone by its colour spots.
			var mineral: Color = Color.html(str(bits[0])) if bits.size() > 0 else Color(0.6, 0.5, 0.3)
			_sph(parts, 0.08, Vector3(1.1, 0.75, 0.95), Vector3(0.0, -0.03, 0.0), color)
			_sph(parts, 0.055, Vector3(1.0, 0.8, 1.0), Vector3(0.065, -0.04, 0.03), _tone(color, 3, 0.12))
			_sph(parts, 0.05, Vector3(1.0, 0.75, 1.0), Vector3(-0.05, -0.035, -0.04), dark)
			for k in 3:
				_box_rot(parts, Vector3(0.03, 0.008, 0.026), Vector3(-0.03 + 0.04 * float(k), 0.012, -0.03 + 0.03 * float(k % 2)), Vector3(0.0, 0.7 * float(k), 0.3), color.lightened(0.1))
			for k in 8:
				var a: float = TAU * float(k) / 8.0 + 0.4
				_sph(parts, 0.012 + 0.004 * float(k % 3), Vector3(1.0, 0.7, 1.0), Vector3(cos(a) * 0.06, -0.01 + 0.012 * float(k % 3), sin(a) * 0.055), _tone(mineral, k, 0.15))
			_box_rot(parts, Vector3(0.07, 0.006, 0.012), Vector3(0.0, 0.026, 0.0), Vector3(0.0, 0.6, 0.0), mineral)
		"iron_stone":
			# Iron ore (Dave 21 Nov 2026: "river iron rocks should be the same size as a rounded iron ingot"): a water-worn ironstone pebble the size of an
			# Iron ingot (15 x 6 x 5 cm), a long rounded lump of three overlapping ellipsoids, red-brown with darker hematite patches and rust-orange stains.
			var stain: Color = Color(0.72, 0.38, 0.14)
			_sph(parts, 0.04, Vector3(1.9, 0.6, 0.8), Vector3(0.0, -0.04, 0.0), color)
			_sph(parts, 0.032, Vector3(1.4, 0.62, 0.85), Vector3(0.035, -0.036, 0.004), _tone(color, 2, 0.1))
			_sph(parts, 0.03, Vector3(1.3, 0.6, 0.8), Vector3(-0.04, -0.037, -0.004), dark)
			for k in 5:
				_sph(parts, 0.009 + 0.003 * float(k % 2), Vector3(1.4, 0.4, 1.0), Vector3(-0.05 + 0.025 * float(k), -0.017 + 0.003 * float(k % 2), 0.012 * float(k % 3 - 1)), stain if k % 2 == 0 else dark)
		"bog_iron":
			# Bog iron ore (Dave 19 Nov 2026: "its own lumpy redbrown rock"): limonite, a knobbly cluster of small rounded nodules grown together,
			# red-brown (color) with rust-orange crusts and a few dark, almost black-brown knobs; no pale host rock, unlike the rock Iron ore.
			var rust: Color = Color(0.7, 0.36, 0.13)
			var deep: Color = Color(0.24, 0.1, 0.05)
			_sph(parts, 0.06, Vector3(1.15, 0.75, 1.0), Vector3(0.0, -0.035, 0.0), color)
			for k in 9:
				var a: float = TAU * float(k) / 9.0 + 0.2
				var r: float = 0.035 + 0.012 * float(k % 3)
				_sph(parts, 0.022 + 0.006 * float(k % 3), Vector3(1.0, 0.8, 1.0), Vector3(cos(a) * r, -0.03 + 0.012 * float(k % 2), sin(a) * r), deep if k % 4 == 0 else (rust if k % 3 == 1 else _tone(color, k, 0.15)))
			for k in 4:
				_sph(parts, 0.018, Vector3(1.0, 0.75, 1.0), Vector3(-0.02 + 0.014 * float(k), 0.006, 0.012 * float(k % 2) - 0.006), rust if k % 2 == 0 else _tone(color, k, 0.12))
		"malachite":
			# A small copper rock (Dave's photo, 16 Nov 2026): a rough lump of three blobs wholly coated in malachite, green to teal (color is the
			# green), dark blue-black patches and a few yellow-green flecks on top. Drawn without the colour boost below: the coat's own greens.
			var teal: Color = Color(0.07, 0.36, 0.4)
			var blue_black: Color = Color(0.05, 0.1, 0.12)
			_sph(parts, 0.07, Vector3(1.15, 0.72, 0.95), Vector3(0.0, -0.03, 0.0), color)
			_sph(parts, 0.05, Vector3(1.0, 0.8, 1.0), Vector3(0.055, -0.035, 0.03), teal)
			_sph(parts, 0.045, Vector3(1.0, 0.75, 1.1), Vector3(-0.05, -0.03, -0.03), _tone(color, 2, 0.12))
			for k in 6:
				var a: float = TAU * float(k) / 6.0 + 0.3
				_sph(parts, 0.016 + 0.004 * float(k % 3), Vector3(1.0, 0.6, 1.0), Vector3(cos(a) * 0.055, 0.0 + 0.008 * float(k % 2), sin(a) * 0.045), blue_black if k % 3 == 0 else (teal if k % 3 == 1 else _tone(color, k, 0.15)))
			for k in 4:
				_sph(parts, 0.008, Vector3.ONE, Vector3(-0.03 + 0.02 * float(k), 0.02, 0.01 * float(k % 2)), Color(0.46, 0.52, 0.22))
		"tin_glass":
			# A river tin stone (Dave 17 Nov 2026: "the river stream tin rocks should look like glass rocks shiny and reflective the size of plumbs"):
			# one smooth water-worn cassiterite pebble, dark red-brown and glassy (GLASS: _glass_material, a glint and sheen from each light plus the
			# sky's reflection in game), drawn about 7 cm across at the loose-item scale (inventory_view.BASIC_DROP_SCALE
			# 1.8). A finer sphere than _sph so the highlight stays round. Colour converted to linear: this material reads vertex colours as linear.
			# Pictures 17 Nov: roughness 0.06 metallic 0.2, then a clear coat, both drew matte; hence the written-out lighting.
			var glass: SphereMesh = SphereMesh.new()
			glass.radius = 0.019
			glass.height = 0.038
			glass.radial_segments = 16
			glass.rings = 8
			parts.append([glass, Transform3D(Basis.from_scale(Vector3(1.1, 0.82, 0.95)), Vector3(0.0, -0.074, 0.0)), color.srgb_to_linear()])
			_metal(parts, 0.3, GLASS)
		"creel":
			# A wicker fish trap: a long tapering cone of withies, open at the wide mouth, three binding bands round it; 176 triangles.
			var cone: CylinderMesh = CylinderMesh.new()
			cone.top_radius = 0.02
			cone.bottom_radius = 0.07
			cone.height = 0.3
			cone.radial_segments = 8
			cone.rings = 1
			cone.cap_top = false
			cone.cap_bottom = false
			parts.append([cone, Transform3D(Basis.from_euler(Vector3(0.0, 0.0, PI * 0.5)), Vector3(0.0, -0.02, 0.0)), color])
			for k in 3:
				_cyl(parts, 0.066 - 0.016 * float(k), 0.012, Vector3(0.12 - 0.1 * float(k), -0.02, 0.0), Vector3(0.0, 0.0, PI * 0.5), dark)
		"tap":
			# A copper tap: a short pipe body with a flange, a spout turned down and a lever handle; bits "drip" a drip head instead: a short pipe with a
			# perforated cap. 156 / 144 triangles.
			_cyl(parts, 0.022, 0.1, Vector3(0.0, -0.05, 0.0), Vector3(0.0, 0.0, PI * 0.5), color)
			_metal(parts, 0.4, 0.8)
			_cyl(parts, 0.034, 0.012, Vector3(-0.05, -0.05, 0.0), Vector3(0.0, 0.0, PI * 0.5), color.darkened(0.15))
			_metal(parts, 0.4, 0.8)
			if bits.has("drip"):
				for k in 4:   # four holes in the cap
					var hy: float = -0.008 if k % 2 == 0 else 0.008
					var hz: float = -0.008 if k < 2 else 0.008
					_box(parts, Vector3(0.006, 0.006, 0.006), Vector3(0.051, -0.05 + hy, hz), Color(0.08, 0.06, 0.05))
			else:
				_cyl(parts, 0.012, 0.05, Vector3(0.045, -0.07, 0.0), Vector3.ZERO, color)
				_metal(parts, 0.4, 0.8)
				_box(parts, Vector3(0.012, 0.05, 0.012), Vector3(0.0, -0.02, 0.0), dark)
		"charcoal":
			# Charcoal: black split sticks of burnt wood, the grain still showing as faint lines and a cracked end, a little black dust under them.
			for k in 4:
				var lie: Vector3 = Vector3(0.0, -0.35 + 0.3 * float(k), 0.0)
				var at: Vector3 = Vector3(-0.02 + 0.014 * float(k), -0.065 + 0.016 * float(k % 2), -0.03 + 0.02 * float(k))
				_box_rot(parts, Vector3(0.13 - 0.012 * float(k), 0.026, 0.028), at, lie, _tone(color, k, 0.25))
				_metal(parts, 0.55, 0.35)   # charcoal's dull silvery sheen; the metal surface also keeps the bake from lifting it to grey (Lane A sheets 3 Dec)
				_box_rot(parts, Vector3(0.11 - 0.012 * float(k), 0.003, 0.004), at + Vector3(0.0, 0.0135, 0.0), lie, color.lightened(0.18))
			_sph(parts, 0.06, Vector3(1.4, 0.12, 1.0), Vector3(0.0, -0.08, 0.0), color.lightened(0.06), true)
		"fruit_roll":
			# Fruit leather: a thin glossy sheet of dried fruit, deep red, laid flat with one end rolled up into a loose tube, a paper of waxed cloth under it.
			_box(parts, Vector3(0.16, 0.004, 0.12), Vector3(0.0, -0.08, 0.0), Color(0.86, 0.8, 0.66))
			_box(parts, Vector3(0.11, 0.006, 0.1), Vector3(-0.02, -0.075, 0.0), color)
			_cyl(parts, 0.016, 0.1, Vector3(0.045, -0.063, 0.0), Vector3(PI * 0.5, 0.0, 0.0), color.darkened(0.12))
			_cyl(parts, 0.009, 0.102, Vector3(0.045, -0.063, 0.0), Vector3(PI * 0.5, 0.0, 0.0), dark)
		"bolt":
			# A bolt of woven cloth: a fat roll of cloth lying on its side, the spiral of layers on the end, the weave as fine lines round it and a loose end hanging down.
			_cyl(parts, 0.05, 0.18, Vector3(0.0, -0.04, 0.0), Vector3(0.0, 0.0, PI * 0.5), color)
			for side in [-1.0, 1.0]:   # the dark layered end (5 cylinders of 48 triangles and the tail's 12: 252)
				_cyl(parts, 0.036, 0.004, Vector3(side * 0.091, -0.04, 0.0), Vector3(0.0, 0.0, PI * 0.5), dark)
			for k in 2:
				_cyl(parts, 0.0505, 0.004, Vector3(-0.03 + 0.06 * float(k), -0.04, 0.0), Vector3(0.0, 0.0, PI * 0.5), color.darkened(0.18))
			_box_rot(parts, Vector3(0.16, 0.006, 0.07), Vector3(0.0, -0.085, 0.06), Vector3(0.12, 0.0, 0.0), color.lightened(0.06))
		"bait":
			# Fishing bait: a small clay bait pot with cut worms in it and two pink worms hanging over its rim.
			_cyl(parts, 0.035, 0.04, Vector3(0.0, -0.06, 0.0), Vector3.ZERO, Color(0.55, 0.36, 0.24))
			_cyl(parts, 0.03, 0.004, Vector3(0.0, -0.039, 0.0), Vector3.ZERO, Color(0.24, 0.16, 0.1))
			for w in 2:
				var side: float = -1.0 if w == 0 else 1.0
				_box_rot(parts, Vector3(0.04, 0.011, 0.011), Vector3(side * 0.012, -0.034, 0.008 * side), Vector3(0.0, 0.0, 0.3 * side), color)   # worms as thin boxes: 96 + 72 = 168
				_box_rot(parts, Vector3(0.011, 0.03, 0.011), Vector3(side * 0.04, -0.05, 0.01 * side), Vector3(0.0, 0.0, side * 0.4), color.darkened(0.08))
				_box_rot(parts, Vector3(0.01, 0.025, 0.01), Vector3(side * 0.045, -0.072, 0.014 * side), Vector3.ZERO, color.lightened(0.05))
		"silver_ore":
			# Silver ore: a dark lump of rock (three blobs) with bright metallic silver flecks on its faces and a thin shining vein across the top.
			_sph(parts, 0.075, Vector3(1.15, 0.72, 0.95), Vector3(0.0, -0.035, 0.0), color)
			_sph(parts, 0.05, Vector3(1.0, 0.8, 1.0), Vector3(0.06, -0.045, 0.03), _tone(color, 2, 0.1), true)
			_sph(parts, 0.045, Vector3(1.0, 0.75, 1.0), Vector3(-0.055, -0.04, -0.035), dark, true)
			var shine: Color = Color(0.92, 0.94, 0.98)
			for k in 7:
				var a: float = TAU * float(k) / 7.0 + 0.2
				_box_rot(parts, Vector3(0.018, 0.008, 0.014), Vector3(cos(a) * 0.05, -0.012 + 0.006 * float(k % 2), sin(a) * 0.04), Vector3(0.3 * float(k), 0.7 * float(k), 0.2), shine)
				_metal(parts, 0.2, 1.0)
			_box_rot(parts, Vector3(0.1, 0.006, 0.01), Vector3(0.0, 0.016, 0.0), Vector3(0.0, 0.6, 0.0), shine)
			_metal(parts, 0.2, 1.0)
		"fuel":
			# Fuel for the forge: a low wooden scuttle heaped with black coal lumps, a few with a glinting facet.
			var wood: Color = Color(0.46, 0.3, 0.17)
			_box(parts, Vector3(0.18, 0.012, 0.12), Vector3(0.0, -0.08, 0.0), wood)
			for side in [-1.0, 1.0]:
				_box(parts, Vector3(0.012, 0.04, 0.12), Vector3(side * 0.084, -0.06, 0.0), wood.darkened(0.1))
				_box(parts, Vector3(0.18, 0.04, 0.012), Vector3(0.0, -0.06, side * 0.054), wood.darkened(0.05))
			for k in 7:
				var at: Vector3 = Vector3(-0.055 + 0.018 * float(k), -0.05 + 0.012 * float(k % 3), -0.025 + 0.025 * float(k % 3))
				_box_rot(parts, Vector3(0.04, 0.03, 0.035), at, Vector3(0.4 * float(k), 0.9 * float(k), 0.3), _tone(color, k, 0.1))
			for k in 2:
				_box_rot(parts, Vector3(0.022, 0.003, 0.018), Vector3(-0.02 + 0.04 * float(k), -0.022, 0.005), Vector3(0.1, 0.5 * float(k), 0.0), Color(0.36, 0.36, 0.42))
		"pits":
			# Fruit stones (cherry, plum, damson, olive, blackthorn): a few pale, pointed ovoid stones with a ridge round each, lying in a little group.
			for k in 4:   # 4 stones of 48 + 12 triangles: 240
				var a: float = TAU * float(k) / 4.0 + 0.5
				var at: Vector3 = Vector3(cos(a) * 0.026, -0.06 + 0.006 * float(k % 2), sin(a) * 0.024)
				_sph(parts, 0.014, Vector3(1.35, 0.9, 1.0), at, _tone(color, k, 0.12), true)
				_box_rot(parts, Vector3(0.036, 0.004, 0.003), at + Vector3(0.0, 0.004, 0.0), Vector3(0.0, a, 0.0), dark)
		"fluff":
			# Seed on down (willow, cattail, cotton grass, dandelion): three white puffs of fluff, each round a small dark seed.
			for k in 3:
				var a: float = TAU * float(k) / 3.0 + 0.3
				var at: Vector3 = Vector3(cos(a) * 0.035, -0.05 + 0.01 * float(k), sin(a) * 0.035)
				_sph(parts, 0.026, Vector3(1.0, 0.75, 1.0), at, _tone(color, k, 0.06), true)
				_box(parts, Vector3(0.012, 0.006, 0.006), at + Vector3(0.0, -0.018, 0.0), Color(0.36, 0.28, 0.18))
		"cones":
			# Two cones (pine, fir, wardpine, everember) lying on their sides: tapering bands of scales, darker in the gaps.
			for c in 2:
				var at: Vector3 = Vector3(-0.02 + 0.045 * float(c), -0.06 + 0.004 * float(c), -0.03 + 0.06 * float(c))
				var turn: Basis = Basis.from_euler(Vector3(0.0, 0.5 + 0.7 * float(c), PI * 0.5))
				for b in 3:
					var band: CylinderMesh = CylinderMesh.new()
					band.top_radius = 0.022 - 0.006 * float(b)
					band.bottom_radius = 0.026 - 0.006 * float(b)
					band.height = 0.024
					band.radial_segments = 8
					band.rings = 1
					parts.append([band, Transform3D(turn, at + turn * Vector3(0.0, 0.024 * float(b) - 0.012, 0.0)), color if b % 2 == 0 else dark])
		"keys":
			# Maple keys: two winged seeds joined at the seed end, each a round seed and a thin veined wing flaring out.
			for side in [-1.0, 1.0]:
				_sph(parts, 0.012, Vector3(1.2, 0.8, 1.0), Vector3(side * 0.012, -0.07, 0.0), dark, true)
				_box_rot(parts, Vector3(0.07, 0.003, 0.026), Vector3(side * 0.05, -0.072, side * 0.012), Vector3(0.0, side * 0.35, 0.0), color)
				_box_rot(parts, Vector3(0.06, 0.004, 0.003), Vector3(side * 0.048, -0.07, side * 0.006), Vector3(0.0, side * 0.35, 0.0), dark)
		"pods":
			# Seed pods (acacia, hardwood): two long flat pods, the seeds showing as bumps along each.
			for p in 2:
				var at: Vector3 = Vector3(0.0, -0.068 + 0.012 * float(p), -0.018 + 0.036 * float(p))
				_sph(parts, 0.05, Vector3(1.8, 0.2, 0.35), at, _tone(color, p, 0.1), true)
				for k in 2:
					_sph(parts, 0.011, Vector3(1.2, 0.6, 1.0), at + Vector3(-0.03 + 0.06 * float(k), 0.008, 0.0), dark, true)
		"pebble":
			# A smooth water-worn stone (cobblestone, sling stone; 3 Dec 2026, was the grey chunk): a rounded lump of overlapping ellipsoids, a lighter top, a darker foot.
			if bits.has("round"):   # a sling stone: one round smooth pebble, a lighter crown
				_sph(parts, 0.05, Vector3(1.0, 0.85, 1.0), Vector3(0.0, -0.045, 0.0), color)
				_sph(parts, 0.03, Vector3(1.0, 0.5, 1.0), Vector3(0.004, -0.012, -0.004), color.lightened(0.12), true)
			else:
				_sph(parts, 0.07, Vector3(1.25, 0.7, 1.0), Vector3(0.0, -0.035, 0.0), color)
				_sph(parts, 0.05, Vector3(1.2, 0.55, 0.95), Vector3(0.012, -0.012, -0.005), color.lightened(0.1))
				_sph(parts, 0.045, Vector3(1.1, 0.6, 1.0), Vector3(-0.045, -0.05, 0.02), dark, true)
		"nugget":
			# A gold nugget: a few smooth knobs of metal grown together round a bigger middle one, bright where the light catches.
			for k in 4:   # 4 low knobs (48 triangles each) and the middle (80): 272
				var a: float = TAU * float(k) / 4.0 + 0.3
				var r: float = 0.026 + 0.01 * float(k % 2)
				_sph(parts, 0.021 + 0.006 * float(k % 3), Vector3(1.0, 0.7, 1.0), Vector3(cos(a) * r, -0.032 + 0.008 * float(k % 2), sin(a) * r), _tone(color, k, 0.12), true)
			_sph(parts, 0.034, Vector3(1.15, 0.72, 1.0), Vector3(0.0, -0.022, 0.0), light)
			_metal(parts, 0.3, 0.9)
		"crystals":
			# A gem cluster (amethyst, garnet): six-sided crystal points of different length leaning out of a small grey rock, each with a paler tip.
			_sph(parts, 0.05, Vector3(1.3, 0.45, 1.1), Vector3(0.0, -0.055, 0.0), Color(0.42, 0.4, 0.38), true)
			for k in 5:
				var a: float = TAU * float(k) / 4.0 + 0.4
				var lean: float = 0.0 if k == 4 else 0.45
				var basis: Basis = Basis.from_euler(Vector3(lean * sin(a), 0.0, -lean * cos(a)))
				var up: Vector3 = basis * Vector3.UP
				var foot: Vector3 = Vector3(0.0, -0.045, 0.0) if k == 4 else Vector3(cos(a) * 0.018, -0.045, sin(a) * 0.018)
				var tall: float = 0.075 if k == 4 else 0.045 + 0.012 * float(k % 2)
				var prism: CylinderMesh = CylinderMesh.new()
				prism.top_radius = 0.013
				prism.bottom_radius = 0.013
				prism.height = tall
				prism.radial_segments = 6
				prism.rings = 1
				prism.cap_top = false      # hidden under the tip: 24 triangles a prism, 24 a tip, 48 the rock, 288 in all
				prism.cap_bottom = false   # sunk in the rock
				parts.append([prism, Transform3D(basis, foot + up * tall * 0.5), _tone(color, k, 0.12)])
				var tip: CylinderMesh = CylinderMesh.new()
				tip.top_radius = 0.0
				tip.bottom_radius = 0.013
				tip.height = 0.022
				tip.radial_segments = 6
				tip.rings = 1
				tip.cap_top = false
				tip.cap_bottom = false
				parts.append([tip, Transform3D(basis, foot + up * (tall + 0.011)), color.lightened(0.2)])
		"lens":
			# A crystal lens: a clear quartz disc worn smooth, thick in the middle and thin at the rim, glassy like the river tin stone (GLASS).
			var disc: SphereMesh = SphereMesh.new()
			disc.radius = 0.03
			disc.height = 0.06
			disc.radial_segments = 16
			disc.rings = 6
			parts.append([disc, Transform3D(Basis.from_scale(Vector3(1.0, 0.3, 1.0)), Vector3(0.0, -0.081, 0.0)), color.srgb_to_linear()])
			_metal(parts, 0.3, GLASS)
		"shingle":
			# Roof shingles (stone, carved stone, wooden): three thin flat tiles in a loose stack, the top one with its nail hole; bits "carved" a scalloped
			# lower edge, "grain" the wood grain along the tile.
			for k in 3:
				_box_rot(parts, Vector3(0.12, 0.012, 0.2), Vector3(0.022 * float(k) - 0.022, -0.05 + 0.012 * float(k), 0.012 * float(k)), Vector3(0.0, 0.22 * float(k) - 0.22, 0.0), _tone(color, k, 0.1))
			var top: Vector3 = Vector3(0.022, -0.019, 0.024)
			var turn: Basis = Basis.from_euler(Vector3(0.0, 0.22, 0.0))
			_cyl(parts, 0.007, 0.004, top + turn * Vector3(0.0, 0.0, -0.065), Vector3.ZERO, dark.darkened(0.3))
			if bits.has("carved"):
				for k in 3:
					_sph(parts, 0.02, Vector3(1.0, 0.25, 1.0), top + turn * Vector3(-0.04 + 0.04 * float(k), 0.0, 0.085), light, true)
			if bits.has("grain"):
				for k in 3:
					_box_rot(parts, Vector3(0.003, 0.002, 0.17), top + turn * Vector3(-0.035 + 0.035 * float(k), 0.0, 0.01), Vector3(0.0, 0.22, 0.0), dark)
		"whetstone":
			# A whetstone: a long flat honing stone with rounded ends, a worn hollow along the top face and a paler, finer face.
			_box(parts, Vector3(0.18, 0.025, 0.05), Vector3(0.0, -0.06, 0.0), color)
			for side in [-1.0, 1.0]:
				_cyl(parts, 0.025, 0.025, Vector3(side * 0.09, -0.06, 0.0), Vector3.ZERO, color)
			_box(parts, Vector3(0.14, 0.003, 0.03), Vector3(0.0, -0.047, 0.0), light)
		"snowshoes":
			# A pair of snowshoes: a bent wood oval frame, two cross bars and a lacing of hide thongs across it, a toe strap on each.
			for side in [-1.0, 1.0]:
				var frame: TorusMesh = TorusMesh.new()
				frame.inner_radius = 0.075
				frame.outer_radius = 0.085
				frame.rings = 8
				frame.ring_segments = 4
				parts.append([frame, Transform3D(Basis.from_scale(Vector3(0.6, 1.0, 1.25)), Vector3(side * 0.06, -0.06, 0.0)), color])
				for k in 2:
					_box(parts, Vector3(0.09, 0.008, 0.008), Vector3(side * 0.06, -0.06, -0.03 + 0.07 * float(k)), dark)
				for k in 2:
					_box(parts, Vector3(0.004, 0.004, 0.18), Vector3(side * 0.06 - 0.015 + 0.03 * float(k), -0.061, 0.0), Color(0.72, 0.62, 0.42))
				_box(parts, Vector3(0.05, 0.012, 0.016), Vector3(side * 0.06, -0.05, -0.02), Color(0.42, 0.28, 0.16))
		"anvil_stump":
			# An anvil on its banded log stump (Iron anvil, Steel anvil: the part an Advanced smithy is built with): a waisted body, a flat face and a horn
			# on top of a round of trunk held by two iron bands; color is the anvil's metal.
			var wood: Color = Color(0.42, 0.28, 0.16)
			_cyl(parts, 0.06, 0.1, Vector3(0.0, -0.04, 0.0), Vector3.ZERO, wood)
			_cyl(parts, 0.054, 0.003, Vector3(0.0, 0.011, 0.0), Vector3.ZERO, wood.lightened(0.2))
			for k in 2:
				_cyl(parts, 0.062, 0.01, Vector3(0.0, -0.07 + 0.055 * float(k), 0.0), Vector3.ZERO, Color(0.24, 0.24, 0.26))
			_box(parts, Vector3(0.05, 0.03, 0.04), Vector3(0.0, 0.028, 0.0), color.darkened(0.15))
			_metal(parts, 0.4, 0.8)
			_box(parts, Vector3(0.11, 0.025, 0.05), Vector3(-0.01, 0.055, 0.0), color)
			_metal(parts, 0.4, 0.8)
			_cone(parts, 0.022, 0.05, Vector3(0.068, 0.058, 0.0), color)
			_metal(parts, 0.4, 0.8)
		"coal":
			# A lump of coal: black, angular and blocky, a few flat shiny facets, one broken face a shade lighter, and crumbs of coal dust beside it.
			_box_rot(parts, Vector3(0.1, 0.075, 0.085), Vector3(0.0, -0.025, 0.0), Vector3(0.2, 0.5, 0.15), color)
			_box_rot(parts, Vector3(0.07, 0.06, 0.07), Vector3(0.05, -0.03, 0.03), Vector3(0.0, 1.0, 0.3), _tone(color, 2, 0.15))
			_box_rot(parts, Vector3(0.06, 0.05, 0.06), Vector3(-0.04, -0.035, -0.035), Vector3(0.3, 0.2, 0.1), color.lightened(0.04))
			_box_rot(parts, Vector3(0.05, 0.004, 0.04), Vector3(0.0, 0.012, 0.0), Vector3(0.1, 0.4, 0.0), Color(0.3, 0.3, 0.34))
			_box_rot(parts, Vector3(0.03, 0.02, 0.03), Vector3(-0.015, -0.015, 0.045), Vector3(0.2, 0.9, 0.1), color.lightened(0.12))
			for k in 4:
				_box_rot(parts, Vector3(0.012, 0.01, 0.012), Vector3(0.08 - 0.03 * float(k), -0.06, -0.07 + 0.035 * float(k % 2)), Vector3(0.3 * float(k), 0.6 * float(k), 0.2), color)
		"kit":
			_box(parts, Vector3(0.3, 0.12, 0.2), Vector3(0.0, -0.01, 0.0), color)
			_box(parts, Vector3(0.31, 0.02, 0.21), Vector3(0.0, 0.0, 0.0), dark)
			_box(parts, Vector3(0.02, 0.13, 0.21), Vector3(0.0, 0.0, 0.0), light)
			# An emblem on the lid (bits[0]) tells the kits apart: saw, table, bench, anvil, rack, vice. No bits: the plain box.
			var emblem: String = str(bits[0]) if bits.size() > 0 else ""
			var tag: Color = Color(0.82, 0.8, 0.76)

			match emblem:
				"saw":
					_box(parts, Vector3(0.2, 0.006, 0.05), Vector3(0.0, 0.053, 0.0), Color(0.62, 0.64, 0.68))
					for k in range(8):
						_box(parts, Vector3(0.012, 0.012, 0.012), Vector3(-0.085 + 0.024 * float(k), 0.054, 0.03), Color(0.62, 0.64, 0.68))
					_box(parts, Vector3(0.05, 0.012, 0.03), Vector3(-0.12, 0.056, 0.0), Color(0.34, 0.23, 0.13))
				"table":
					_box(parts, Vector3(0.18, 0.012, 0.1), Vector3(0.0, 0.076, 0.0), tag)
					for leg in [[-0.075, -0.04], [0.075, -0.04], [-0.075, 0.04], [0.075, 0.04]]:
						_box(parts, Vector3(0.012, 0.03, 0.012), Vector3(float(leg[0]), 0.056, float(leg[1])), tag)
				"bench":
					_cyl(parts, 0.008, 0.12, Vector3(0.0, 0.058, 0.0), Vector3(0.0, 0.0, PI * 0.5), Color(0.34, 0.23, 0.13))
					_box(parts, Vector3(0.05, 0.04, 0.04), Vector3(0.07, 0.06, 0.0), Color(0.5, 0.5, 0.52))
				"anvil":
					_box(parts, Vector3(0.14, 0.03, 0.06), Vector3(0.0, 0.07, 0.0), Color(0.3, 0.3, 0.32))
					_box(parts, Vector3(0.06, 0.04, 0.05), Vector3(0.0, 0.045, 0.0), Color(0.26, 0.26, 0.28))
					_cone(parts, 0.025, 0.07, Vector3(0.1, 0.07, 0.0), Color(0.3, 0.3, 0.32))
				"rack":
					for k in range(3):
						_cyl(parts, 0.006, 0.1, Vector3(-0.07 + 0.07 * float(k), 0.07, 0.0), Vector3(PI * 0.5, 0.0, 0.0), tag)
					_box(parts, Vector3(0.2, 0.012, 0.012), Vector3(0.0, 0.1, 0.0), Color(0.34, 0.23, 0.13))
				"vice":
					_box(parts, Vector3(0.1, 0.05, 0.04), Vector3(0.0, 0.07, 0.0), Color(0.4, 0.4, 0.42))
					_box(parts, Vector3(0.02, 0.05, 0.06), Vector3(0.06, 0.07, 0.0), Color(0.5, 0.5, 0.52))
		"flower":
			# A flower head on a short stem: three crossed flat petal blades, a centre and a green stem (about 80 triangles). bits[0] is the centre colour.
			var centre: Color = Color.html(str(bits[0])) if bits.size() > 0 else Color(0.88, 0.7, 0.12)
			_cyl(parts, 0.006, 0.12, Vector3(0.0, -0.01, 0.0), Vector3.ZERO, Color(0.3, 0.5, 0.2))

			for k in 3:
				var petal: BoxMesh = BoxMesh.new()
				petal.size = Vector3(0.07, 0.006, 0.022)
				parts.append([petal, Transform3D(Basis.from_euler(Vector3(0.0, PI * float(k) / 3.0, 0.0)), Vector3(0.0, 0.05, 0.0)), color])

			_box(parts, Vector3(0.022, 0.01, 0.022), Vector3(0.0, 0.056, 0.0), centre)
		"frond":
			# A small fan of five leaf blades lying on a short stem (about 70 triangles).
			_cyl(parts, 0.005, 0.12, Vector3(-0.06, -0.05, 0.0), Vector3(0.0, 0.0, PI * 0.5), dark)

			for k in 5:
				var leaf: BoxMesh = BoxMesh.new()
				leaf.size = Vector3(0.12, 0.004, 0.04)
				var turn: float = (float(k) - 2.0) * 0.4
				parts.append([leaf, Transform3D(Basis.from_euler(Vector3(0.0, turn, 0.04 * float(k % 2))), Vector3(0.05 * cos(turn), -0.04 + 0.004 * float(k % 2), 0.05 * sin(turn))), color.lightened(0.08 * float(k % 2))])
		"root":
			# Three tapering roots lying side by side, thick at the top and thin at the tip (about 60 triangles).
			for k in 3:
				var taper: CylinderMesh = CylinderMesh.new()
				taper.top_radius = 0.022
				taper.bottom_radius = 0.004
				taper.height = 0.2 - 0.03 * float(k)
				taper.radial_segments = 5
				taper.rings = 1
				parts.append([taper, Transform3D(Basis.from_euler(Vector3(0.0, 0.25 * float(k - 1), PI * 0.5)), Vector3(0.0, -0.04 + 0.03 * float(k % 2), 0.035 * float(k - 1))), color.lightened(0.1 * float(k % 2))])
		"nut":
			# Two nuts: a round body and a darker cap on top (acorn, hazelnut, chestnut) (about 110 triangles).
			for spot in [[0.0, 0.0], [0.045, 0.03]]:
				var at: Vector3 = Vector3(float(spot[0]), -0.03, float(spot[1]))
				_sph(parts, 0.022, Vector3(1.0, 1.15, 1.0), at, color, true)
				_cyl(parts, 0.018, 0.012, at + Vector3(0.0, 0.026, 0.0), Vector3.ZERO, dark)
		"cap":
			# A mushroom: a domed cap on a pale stem; two of them, one smaller (about 130 triangles). bits[0] is the stem colour.
			var stem: Color = Color.html(str(bits[0])) if bits.size() > 0 else Color(0.93, 0.9, 0.8)

			for spot in [[0.0, 0.0, 1.0], [0.07, 0.04, 0.65]]:
				var scale_v: float = float(spot[2])
				var base: Vector3 = Vector3(float(spot[0]), -0.04, float(spot[1]))
				_cyl(parts, 0.011 * scale_v, 0.07 * scale_v, base + Vector3(0.0, 0.02 * scale_v, 0.0), Vector3.ZERO, stem)
				_sph(parts, 0.05 * scale_v, Vector3(1.0, 0.55, 1.0), base + Vector3(0.0, 0.06 * scale_v, 0.0), color, true)
		_:
			_sph(parts, 0.08, Vector3.ONE, Vector3.ZERO, color)

	return _combine(parts, size)


# A colour scaled by a repeatable pseudo-random factor (1 +- spread): the same idea as _tone, but it keeps very dark colours dark (lightened() lerps toward white).
static func _tone_mul(color: Color, k: int, spread: float) -> Color:
	var n: float = fposmod(sin(float(k) * 12.9898 + 4.1) * 43758.5453, 1.0) * 2.0 - 1.0
	return Color(color.r * (1.0 + n * spread), color.g * (1.0 + n * spread), color.b * (1.0 + n * spread), color.a)


# A colour nudged lighter or darker by a repeatable pseudo-random amount (up to `spread`), for weathered grain and hammered iron.
static func _tone(color: Color, k: int, spread: float) -> Color:
	var n: float = fposmod(sin(float(k) * 12.9898 + 4.1) * 43758.5453, 1.0) * 2.0 - 1.0
	return color.lightened(n * spread) if n > 0.0 else color.darkened(-n * spread)


# Tool tier colours (D-TODO-4, 21 Nov 2026): every tool made in more than one metal draws its metal in that metal's own colour, on the
# ground, in the hand and on the baked icon, so the tier reads at a glance. A look row names its tier in bits ("copper", "bronze", "iron",
# "steel"); the shapes below use tier_metal() for the metal parts instead of their old fixed greys. sRGB here, vertex colours are linear.
# Copper red-orange (the Copper pickaxe icon's #b87333, BugsList 121), bronze a duller gold-brown, iron dark grey, steel a light cool grey
# (kept under test_tool_looks' "no blue tint" limit: blue at most 15 percent over red in linear terms).
const TIER_METAL := {"copper": "#b87333", "bronze": "#b08d57", "iron": "#5e5f62", "steel": "#a4a9ae"}


# The linear metal colour of the tier named in `bits`, or `fallback` when the row names no tier.
static func tier_metal(bits: Array, fallback: Color) -> Color:
	for tier in TIER_METAL:
		if bits.has(tier):
			return Color.html(TIER_METAL[tier]).srgb_to_linear()

	return fallback


# Whether `bits` names a metal tier (TIER_METAL).
static func has_tier(bits: Array) -> bool:
	for tier in TIER_METAL:
		if bits.has(tier):
			return true

	return false


# A stone head colour a little darker and warmer than the table grey (hands11 pictures: sunlit grey stone read pale blue-white).
static func _warm_stone(color: Color) -> Color:
	return color.darkened(0.33).lerp(Color(0.46, 0.38, 0.29), 0.42)
# A throw net (BUG-022, Dave: a cast net on a long rope, not a dip net on a pole). It stands as a round bell of mesh, the way a cast net sits when
# it is set down: the horn (where the line ties on) at the top, many twine strands bowing out and down to a wide round mouth, rings of mesh between
# them, and a lead line round the mouth hung with small stone sinkers all the way round. The hand line runs from the horn down to a coil at the
# origin (where the hand holds it). Reads as a round net from above and as a bell from the side. No pole, no bars.
# `hanging` (the net in the hand, Kathleen's check 4 Nov: it was held sideways and looked small): the coil stays at the origin, where the hand closes on it, and the
# line drops straight down to the horn, so the bell hangs under the hand mouth down. held_item.gd keeps it upright with the world (it hangs, it does not turn with the wrist).
static func _net(parts: Array, color: Color, hanging: bool = false) -> void:
	var line_tint: Color = Color(0.5, 0.39, 0.25)
	var mid: Vector3 = Vector3(0.0, -0.42, 0.0) if hanging else Vector3(0.42, 0.0, 0.0)
	# Lying loose (Sonny's picture check, 4 Nov 2026: it stood up rigid like a birdcage) a dropped throw net slumps: the crown falls to a hand's height,
	# a little off centre, and the mesh lies in loose folds between the sinkers. Hanging from the hand it keeps its full bell.
	var lift: float = 1.0 if hanging else 0.22
	var spread: float = 1.0 if hanging else 1.2
	var shoulders: Array = []
	var inners: Array = []
	var horn: Vector3 = mid + (Vector3(0.0, 0.25, 0.0) if hanging else Vector3(-0.035, 0.25 * lift, 0.02))
	var mouth_y: float = -0.035
	var rim: float = 0.175
	var spokes: int = 18

	for k in 3:
		_torus(parts, 0.05 - 0.008 * float(k), 0.006, Vector3(0.0, -0.035 + 0.011 * float(k), 0.0), line_tint if k % 2 == 0 else line_tint.lightened(0.1))

	var sag: Array = [Vector3(0.0, -0.04, 0.0), Vector3(0.012, -0.1, 0.006), horn] if hanging else [Vector3(0.05, -0.03, 0.0), Vector3(0.2, -0.03, 0.03), Vector3(0.33, 0.0, 0.015), horn]

	for k in sag.size() - 1:
		_net_line(parts, sag[k], sag[k + 1], 0.009, line_tint)

	_sph(parts, 0.02, Vector3(1.0, 0.8, 1.0), horn, Color(0.8, 0.74, 0.6), true)

	for k in spokes:
		var turn: float = float(k) * TAU / float(spokes)
		var dir: Vector3 = Vector3(cos(turn), 0.0, sin(turn))
		var wobble: float = 0.012 * float((k * 7) % 3 - 1)
		var fold: float = 0.0 if hanging else 0.018 * sin(turn * 3.0 + 0.7) + 0.01 * float(k % 2)       # loose folds in the lying mesh
		var shoulder: Vector3 = mid + dir * (rim * 0.62 * spread + wobble) + Vector3(0.0, 0.11 * lift + fold, 0.0)
		var foot: Vector3 = mid + dir * (rim + wobble * 0.5) + Vector3(0.0, mouth_y, 0.0)
		_net_line(parts, horn, shoulder, 0.005, color)
		_net_line(parts, shoulder, foot, 0.005, color.darkened(0.05))
		shoulders.append(shoulder)
		inners.append(horn.lerp(shoulder, 0.5) + Vector3(0.0, 0.008 * float(k % 3 - 1), 0.0))

	if hanging:
		_torus(parts, rim * 0.33, 0.004, mid + Vector3(0.0, 0.19, 0.0), color)
		_torus(parts, rim * 0.62, 0.004, mid + Vector3(0.0, 0.11, 0.0), color)
		_torus(parts, rim * 0.82, 0.004, mid + Vector3(0.0, 0.04, 0.0), color.darkened(0.06))
	else:
		# The mesh rows follow the folds (no perfect hoops: those made it read as a cage): each row joins the spokes where they lie.
		for k in spokes:
			var n: int = (k + 1) % spokes
			_net_line(parts, shoulders[k], shoulders[n], 0.004, color)
			_net_line(parts, inners[k], inners[n], 0.004, color)
			_net_line(parts, shoulders[k].lerp(mid + (shoulders[k] - mid).normalized() * rim, 0.55), shoulders[n].lerp(mid + (shoulders[n] - mid).normalized() * rim, 0.55), 0.004, color.darkened(0.06))
	_torus(parts, rim, 0.009, mid + Vector3(0.0, mouth_y, 0.0), line_tint.darkened(0.25))

	for k in 14:
		var turn: float = float(k) * TAU / 14.0 + 0.2
		_sph(parts, 0.015, Vector3(1.3, 1.0, 1.0), mid + Vector3(cos(turn) * rim, mouth_y - 0.004, sin(turn) * rim), Color(0.44, 0.42, 0.39).lightened(0.06 * float(k % 3)), true)


# A straight strand of twine or rope from `from` to `to`, `thick` metres square.
static func _net_line(parts: Array, from: Vector3, to: Vector3, thick: float, color: Color) -> void:
	var line: Vector3 = to - from
	var long: float = line.length()
	var basis: Basis = Basis(Quaternion(Vector3.RIGHT, line / long))
	parts.append([_net_box(Vector3(long, thick, thick)), Transform3D(basis, from + line * 0.5), color])


static func _net_box(dims: Vector3) -> BoxMesh:
	var box: BoxMesh = BoxMesh.new()
	box.size = dims
	return box


static func _net_ring(parts: Array, ring: float, tube: float, at_x: float, color: Color) -> void:
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = ring - tube
	torus.outer_radius = ring + tube
	torus.rings = 12
	torus.ring_segments = 4
	parts.append([torus, Transform3D(Basis.from_euler(Vector3(0.0, 0.0, PI * 0.5)), Vector3(at_x, 0.0, 0.0)), color])




static func _box(parts: Array, dims: Vector3, at: Vector3, color: Color) -> void:
	var box: BoxMesh = BoxMesh.new()
	box.size = dims
	parts.append([box, Transform3D(Basis.IDENTITY, at), color])


# The punched holes of a carried lantern (shape "lantern"), each a thin square lying flat on the metal (Lane A on #2727: cubes stood out like lumps): on
# the drum's eight flat sides (CylinderMesh corners at 0, 45, 90 ... degrees, so a side's middle is at 22.5 + 45 k, LANTERN_DRUM_R x cos 22.5 out), two
# columns a side in three staggered rings, the two sides behind the door left plain; and one ring on the cone hood's ten sides, tipped up with its slope.
# Each is the hole's place and turn, its +Z out of the metal. held_item.gd lights the same spots while it burns.
const LANTERN_DRUM_R := 0.075
const LANTERN_HOLE := Vector3(0.012, 0.012, 0.002)


static func lantern_holes() -> Array:
	var out: Array = []
	var flat: float = LANTERN_DRUM_R * cos(PI / 8.0) + 0.0005

	for side in 8:
		var turn: float = PI / 8.0 + float(side) * PI / 4.0

		if side == 0 or side == 7:
			continue   # the door's two sides

		var face: Basis = Basis(Vector3.UP, turn)

		for ring in 3:
			var across: float = 0.014 if ring % 2 == 0 else -0.014

			for col: float in [-1.0, 1.0]:
				var x: float = across * col if ring != 1 else 0.0

				if ring == 1 and col > 0.0:
					continue   # the middle ring one hole a side, between the others

				out.append(Transform3D(face, face * Vector3(x, -0.05 + 0.05 * float(ring), flat)))

	var hood: Basis
	var slope: float = atan2(0.068, 0.1)   # the hood: 0.08 to 0.012 across over 0.1 up

	for side in 10:
		var turn: float = PI / 10.0 + float(side) * PI / 5.0
		hood = Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, -slope)
		out.append(Transform3D(hood, Vector3(sin(turn), 0.0, cos(turn)) * (0.063 * cos(PI / 10.0) + 0.0005) + Vector3(0.0, 0.11, 0.0)))

	return out


# A round cylinder along X with its colour given as sRGB (like a StandardMaterial3D albedo), 16 sides.
static func _cyl_fine(parts: Array, radius: float, length: float, at: Vector3, color: Color) -> void:
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = length
	cyl.radial_segments = 16
	cyl.rings = 1
	parts.append([cyl, Transform3D(Basis.from_euler(Vector3(0.0, 0.0, PI * 0.5)), at), color.srgb_to_linear()])


static func _cyl(parts: Array, radius: float, height: float, at: Vector3, tilt: Vector3, color: Color) -> void:
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = height
	cyl.radial_segments = 8
	cyl.rings = 1
	parts.append([cyl, Transform3D(Basis.from_euler(tilt), at), color])


# A cone along x with its point at +x.
static func _cone(parts: Array, radius: float, length: float, at: Vector3, color: Color) -> void:
	var cone: CylinderMesh = CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = radius
	cone.height = length
	cone.radial_segments = 6
	cone.rings = 1
	parts.append([cone, Transform3D(Basis.from_euler(Vector3(0.0, 0.0, -PI * 0.5)), at), color])


# A wedge for an axe head: `base` wide (y), `out` long (z) from its base to the edge, `along` long (x, the length of the edge). Thick at z - out/2, edge at +z.
static func _wedge(parts: Array, base: float, out: float, along: float, at: Vector3, color: Color) -> void:
	var prism: PrismMesh = PrismMesh.new()
	prism.size = Vector3(base, out, along)
	prism.left_to_right = 0.5
	parts.append([prism, Transform3D(Basis(Vector3(0.0, 1.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(1.0, 0.0, 0.0)), at), color])


# A shovel blade as a real polygon plate (Dave 2026-10-25 review: stacked boxes always stair-step): `rows` outline rows along x from `x0` over `length`, 7 columns across, the
# half width flat to 45 percent of the length (square shoulders) then an elliptical taper to a rounded tip, dished across (the edges lift 1.4 cm), curving forward at the
# socket, 4 mm thin with a rolled (thicker) edge, smooth-shaded. `from_row` to `to_row` of 12 build one piece, so the tip can take its own colour.
static func _plate(parts: Array, x0: float, length: float, wide: float, from_row: int, to_row: int, color: Color, with_root: bool, metal: bool, rough: float, metallic: float, xform: Transform3D = Transform3D.IDENTITY, mode: int = 0, thick_scale: float = 1.0) -> void:
	var rows: int = 12
	var cols: int = 2 if mode == 0 else 3
	var tool: SurfaceTool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)

	var top: Array = []
	var bottom: Array = []

	for i in range(from_row, to_row + 1):
		var t: float = float(i) / float(rows)
		var half: float = 0.5 * wide * (1.0 - 0.15 * t / 0.6) if t < 0.6 else 0.5 * wide * 0.85 * sqrt(maxf(1.0 - pow((t - 0.6) / 0.4, 2.0), 0.0))   # a shovel blade: widest at the shoulders under the socket, gently tapering sides, a round arched tip

		if mode == 1:
			half = 0.5 * wide * (0.62 + 0.38 * t)                                                                     # a hoe blade: a trapezoid widening to a straight edge
		elif mode == 4:
			half = 0.5 * wide * pow(1.0 - t, 0.8) * (0.55 + 0.45 * smoothstep(0.0, 0.2, t))                               # an arrowhead: widest just above the base, tapering straight to a sharp point
		elif mode == 3:
			half = 0.5 * wide * pow(sin(PI * pow(t, 0.8)), 0.8)                                                             # a spear leaf: swelling, then a sharp point
		elif mode == 2:
			half = 0.5 * wide * (1.0 - 0.64 * t)                                                                      # a saw blade: 14 cm at the heel tapering to 5 cm at the toe

			if t > 0.9:
				half *= sqrt(maxf(1.0 - pow((t - 0.9) / 0.1, 2.0) * 0.9, 0.0))                                      # rounded toe

		half = maxf(half, 0.012)
		var forward: float = 0.006 * pow(1.0 - t, 2.0) if mode == 0 else 0.0
		var dish: float = (0.018 if mode == 0 else (0.008 if mode == 1 else (-0.007 if mode in [3, 4] else 0.0))) * half / (0.5 * wide)               # the dish follows the local width, so the narrow tip does not curl into a hook
		var base: float = 0.004 if mode == 0 else (0.005 if mode == 1 else (0.003 if mode in [3, 4] else 0.0025))

		if mode == 1:
			base += 0.007 * smoothstep(0.35, 0.7, t) * (1.0 - 0.8 * smoothstep(0.8, 1.0, t))                           # a hoe's edge thickens, then bevels to a thin cutting edge
		base *= thick_scale
		var rim: float = 0.006 if mode < 2 else 0.0
		var top_row: Array = []
		var bottom_row: Array = []

		for c in range(-cols, cols + 1):
			var u: float = float(c) / float(cols)
			var y: float = forward + dish * u * u
			var thick: float = base + rim * pow(absf(u), 6.0)
			top_row.append(Vector3(x0 + length * t, y, u * half))
			bottom_row.append(Vector3(x0 + length * t, y - thick, u * half))

		top.append(top_row)
		bottom.append(bottom_row)

	var width: int = cols * 2 + 1
	var last: int = top.size() - 1

	for r in range(last):
		for c in range(width - 1):
			_plate_quad(tool, top[r][c], top[r + 1][c], top[r + 1][c + 1], top[r][c + 1], Vector3.UP)
			_plate_quad(tool, bottom[r][c], bottom[r][c + 1], bottom[r + 1][c + 1], bottom[r + 1][c], Vector3.DOWN)

		_plate_quad(tool, top[r][0], bottom[r][0], bottom[r + 1][0], top[r + 1][0], Vector3(0.0, 0.0, -1.0))              # the rolled edge, both sides
		_plate_quad(tool, top[r][width - 1], top[r + 1][width - 1], bottom[r + 1][width - 1], bottom[r][width - 1], Vector3(0.0, 0.0, 1.0))

	for c in range(width - 1):                                                                                           # the end of the piece
		_plate_quad(tool, top[last][c], top[last][c + 1], bottom[last][c + 1], bottom[last][c], Vector3.RIGHT)

		if with_root:
			_plate_quad(tool, top[0][c], bottom[0][c], bottom[0][c + 1], top[0][c + 1], Vector3.LEFT)

	tool.index()
	tool.generate_normals()
	var piece: ArrayMesh = tool.commit()
	parts.append([piece, xform, color])

	if metal:
		_metal(parts, rough, metallic)


# A quad a, b, c, d wound clockwise (Godot's front face) as seen from `outward` (two triangles).
static func _plate_quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3) -> void:
	var normal: Vector3 = (b - a).cross(c - a) + (c - a).cross(d - a)
	var order: Array = [a, c, b, a, d, c] if normal.dot(outward) >= 0.0 else [a, b, c, a, c, d]

	for v in order:
		tool.add_vertex(v)


# A leather wrap on a haft from x0 to x1: slanted bands in two dark tones so the spiral turns read (shovel and hoe hand grips).
static func _wrap(parts: Array, x0: float, x1: float, radius: float) -> void:
	var count: int = int((x1 - x0) / 0.03)

	for k in range(count):
		var tone: Color = Color(0.1, 0.05, 0.025) if k % 2 == 0 else Color(0.16, 0.09, 0.045)
		_cyl(parts, radius, 0.032, Vector3(x0 + 0.03 * (float(k) + 0.5), 0.0, 0.0), Vector3(0.0, 0.0, PI * 0.5 + 0.3), tone)


# A round tube between two points in the x-z plane (the grip's D path), radius `radius`, six sided.
static func _tube(parts: Array, from: Vector2, to: Vector2, radius: float, color: Color, sides: int = 6) -> void:
	var along: Vector3 = Vector3(to.x - from.x, 0.0, to.y - from.y)
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = along.length() + radius * 0.8
	cyl.radial_segments = sides
	cyl.rings = 1
	var y_axis: Vector3 = along.normalized()
	var x_axis: Vector3 = Vector3.UP
	parts.append([cyl, Transform3D(Basis(x_axis, y_axis, x_axis.cross(y_axis)), Vector3(0.5 * (from.x + to.x), 0.0, 0.5 * (from.y + to.y))), color])


# One turn of twine round a neck (a short fat ring of cylinder).
static func _twine_band() -> CylinderMesh:
	var band: CylinderMesh = CylinderMesh.new()
	band.top_radius = 0.022
	band.bottom_radius = 0.022
	band.height = 0.012
	band.radial_segments = 8
	band.rings = 1
	return band


# The fishing rod's cane radius at x along the rod: a blank 1.5 times thicker than a thin cane, fine at the tip.
static func _cane_r(x: float) -> float:
	return 0.0155 - 0.0105 * (x + 0.55) / 1.35


# A cylinder along x (radius `back` at -x, `front` at +x) centred at `at`: a smooth tapering haft or socket cone.
static func _cyl_taper(parts: Array, back: float, front: float, length: float, at: Vector3, color: Color, sides: int = 8) -> void:
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = front
	cyl.bottom_radius = back
	cyl.height = length
	cyl.radial_segments = sides
	cyl.rings = 1
	parts.append([cyl, Transform3D(Basis.from_euler(Vector3(0.0, 0.0, -PI * 0.5)), at), color])


# A tapering round segment from `from` to `to` (radius `back` at `from`, `front` at `to`): roots, twigs, anything that wanders.
static func _root_seg(parts: Array, back: float, front: float, from: Vector3, to: Vector3, color: Color) -> void:
	var span: Vector3 = to - from
	var length: float = span.length()
	if length < 0.0001:
		return
	var y_axis: Vector3 = span / length
	var x_axis: Vector3 = y_axis.cross(Vector3.FORWARD if absf(y_axis.z) < 0.9 else Vector3.RIGHT).normalized()
	var z_axis: Vector3 = x_axis.cross(y_axis)
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = front
	cyl.bottom_radius = back
	cyl.height = length
	cyl.radial_segments = 6
	cyl.rings = 1
	parts.append([cyl, Transform3D(Basis(x_axis, y_axis, z_axis), (from + to) * 0.5), color])


# A box turned by `tilt` (Euler) in place.
static func _box_rot(parts: Array, dims: Vector3, at: Vector3, tilt: Vector3, color: Color) -> void:
	var box: BoxMesh = BoxMesh.new()
	box.size = dims
	parts.append([box, Transform3D(Basis.from_euler(tilt), at), color])


# A frustum (wider at the top): a bucket or a bowl.
static func _frustum(parts: Array, bottom: float, top: float, height: float, at: Vector3, color: Color) -> void:
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = top
	cyl.bottom_radius = bottom
	cyl.height = height
	cyl.radial_segments = 10
	cyl.rings = 1
	parts.append([cyl, Transform3D(Basis.IDENTITY, at), color])


# A ring standing on its edge (a bucket bail).
static func _torus_v(parts: Array, ring: float, tube: float, at: Vector3, color: Color) -> void:
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = ring - tube
	torus.outer_radius = ring + tube
	torus.rings = 10
	torus.ring_segments = 4
	parts.append([torus, Transform3D(Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)), at), color])


# The shared wooden bowl: a shallow flared bowl with a rim and a dark hollow.
static func _bowl(parts: Array, wood: Color) -> void:
	_frustum(parts, 0.055, 0.115, 0.07, Vector3(0.0, -0.035, 0.0), wood)
	_torus(parts, 0.115, 0.011, Vector3(0.0, 0.0, 0.0), wood.lightened(0.12))
	_cyl(parts, 0.105, 0.006, Vector3(0.0, -0.003, 0.0), Vector3.ZERO, wood.darkened(0.45))


# What is in a bowl: a surface of `broth` and chunky bits (small cubes and balls of the given colours) scattered over it, or a heaped mound.
static func _fill(parts: Array, broth: Color, bits: Array, mound: bool) -> void:
	if mound:
		_sph(parts, 0.1, Vector3(1.0, 0.55, 1.0), Vector3(0.0, 0.0, 0.0), broth)
	else:
		_cyl(parts, 0.103, 0.012, Vector3(0.0, -0.004, 0.0), Vector3.ZERO, broth)

	var count: int = 10 if bits.size() > 0 else 0

	for k in count:
		var angle: float = float(k) * 2.39996
		var radius: float = 0.085 * sqrt((float(k) + 0.5) / float(count))
		var at: Vector3 = Vector3(cos(angle) * radius, (0.045 if mound else 0.012) * (1.0 - radius / 0.12) + 0.008, sin(angle) * radius)
		var tint: Color = Color.html(str(bits[k % bits.size()]))

		if k % 2 == 0:
			_box_rot(parts, Vector3(0.03, 0.026, 0.03), at, Vector3(0.3 * float(k), 0.5 * float(k), 0.0), tint)
		else:
			_sph(parts, 0.017, Vector3.ONE, at, tint)


static func _sph(parts: Array, radius: float, scale_v: Vector3, at: Vector3, color: Color, low: bool = false) -> void:
	var sph: SphereMesh = SphereMesh.new()
	sph.radius = radius
	sph.height = radius * 2.0
	sph.radial_segments = 6 if low else 8
	sph.rings = 3 if low else 4
	parts.append([sph, Transform3D(Basis.from_scale(scale_v), at), color])


# A flat wax comb of a wild hive ("comb_hive"): a slab `thick` deep in z whose outline is a tongue: straight back edge on the bark at x0, front
# edge at x1, straight top at `top`, and a round end at `bottom` (a half circle as wide as the comb), so no corner reads as a point.
static func _tongue(parts: Array, x0: float, x1: float, top: float, bottom: float, z: float, thick: float, color: Color) -> void:
	var r: float = (x1 - x0) * 0.5
	var cy: float = minf(bottom + r, top)
	var outline: PackedVector2Array = PackedVector2Array([Vector2(x0, top), Vector2(x1, top)])
	for i in 13:
		var a: float = PI * float(i) / 12.0
		outline.append(Vector2(x0 + r + r * cos(a), cy - r * sin(a)))
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: float = thick * 0.5
	var mid: Vector2 = Vector2(x0 + r, (top + cy) * 0.5)
	for i in outline.size():
		var p: Vector2 = outline[i]
		var q: Vector2 = outline[(i + 1) % outline.size()]
		st.set_normal(Vector3.BACK)   # Godot's front faces wind clockwise; the outline runs clockwise seen from +z
		st.add_vertex(Vector3(mid.x, mid.y, z + h))
		st.add_vertex(Vector3(p.x, p.y, z + h))
		st.add_vertex(Vector3(q.x, q.y, z + h))
		st.set_normal(Vector3.FORWARD)
		st.add_vertex(Vector3(mid.x, mid.y, z - h))
		st.add_vertex(Vector3(q.x, q.y, z - h))
		st.add_vertex(Vector3(p.x, p.y, z - h))
		st.set_normal(Vector3(p.y - q.y, q.x - p.x, 0.0).normalized())   # outward: the outline's left side
		st.add_vertex(Vector3(p.x, p.y, z + h))
		st.add_vertex(Vector3(q.x, q.y, z - h))
		st.add_vertex(Vector3(q.x, q.y, z + h))
		st.add_vertex(Vector3(p.x, p.y, z + h))
		st.add_vertex(Vector3(p.x, p.y, z - h))
		st.add_vertex(Vector3(q.x, q.y, z - h))
	parts.append([st.commit_to_arrays(), Transform3D.IDENTITY, color])   # arrays, not a mesh: no upload and read-back per comb


# A thin flat midrib bar for a leaf blade, along the leaf's local +X.
static func _rib_mesh(blade: float) -> BoxMesh:
	var rib: BoxMesh = BoxMesh.new()
	rib.size = Vector3(blade * 1.7, 0.003, 0.004)
	return rib


static func _torus(parts: Array, ring: float, tube: float, at: Vector3, color: Color) -> void:
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = ring - tube
	torus.outer_radius = ring + tube
	torus.rings = 10
	torus.ring_segments = 5
	parts.append([torus, Transform3D(Basis.IDENTITY, at), color])


# Marks the part just added as metal: it goes on its own surface with the metallic material (the pickaxe head so far).
static func _metal(parts: Array, rough: float = 0.4, metallic: float = 0.8) -> void:
	(parts[parts.size() - 1] as Array).append(Vector2(rough, metallic))


static func _combine(parts: Array, size: float) -> ArrayMesh:
	var plain: Array = []
	var metal: Dictionary = {}                                                  # roughness -> parts: one surface per roughness (the pickaxe 0.4, shovels 0.55)

	for part in parts:
		if (part as Array).size() > 3:
			var kind: Vector2 = part[3]
			var group: Array = metal.get(kind, [])
			group.append(part)
			metal[kind] = group
		else:
			plain.append(part)

	var result: ArrayMesh = ArrayMesh.new()

	if not plain.is_empty() or metal.is_empty():
		var plain_arrays: Array = _surface_arrays(plain, size)

		if not (plain_arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, plain_arrays)
			result.surface_set_material(result.get_surface_count() - 1, _shared_material())

	for kind in metal:
		var metal_arrays: Array = _surface_arrays(metal[kind], size)

		if not (metal_arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, metal_arrays)
			var material: Material

			if (kind as Vector2).y == GLASS:
				material = _glass_material()
			else:
				material = _metal_material((kind as Vector2).x, (kind as Vector2).y)

			result.surface_set_material(result.get_surface_count() - 1, material)

	return result


static func _surface_arrays(parts: Array, size: float) -> Array:
	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var colors: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()

	for part in parts:
		var arrays: Array = part[0] if part[0] is Array else ((part[0] as ArrayMesh).surface_get_arrays(0) if part[0] is ArrayMesh else (part[0] as PrimitiveMesh).get_mesh_arrays())   # an Array part is surface arrays already (_tongue)

		# A part the renderer handed back no vertices for (the quick-key test, #772: a Nil vertex array) is left out, not a script error.
		if arrays.size() < Mesh.ARRAY_MAX or not (arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array):
			push_warning("basic_look: %s: a %s part came back without vertices (%d arrays); left out this time" % [_building, ("Array" if part[0] is Array else str(part[0].get_class())), arrays.size()])
			_short = true
			continue

		var xform: Transform3D = part[1]
		var color: Color = part[2]
		var first: int = vertices.size()
		var source: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var has_n: bool = arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array and (arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array).size() == source.size()
		var source_n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if has_n else PackedVector3Array()

		for i in source.size():
			vertices.append(xform * source[i] * size)
			normals.append((xform.basis * source_n[i]).normalized() if has_n else Vector3.UP)
			colors.append(color)

		if arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
			for index in arrays[Mesh.ARRAY_INDEX]:
				indices.append(first + int(index))
		else:
			for i in source.size():
				indices.append(first + i)

	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = vertices
	out[Mesh.ARRAY_NORMAL] = normals
	out[Mesh.ARRAY_COLOR] = colors
	out[Mesh.ARRAY_INDEX] = indices
	return out


# One shared metal material, built once: the vertex colour is the metal's colour, smooth and shiny.
static func _metal_material(rough: float = 0.4, metallic: float = 0.8) -> StandardMaterial3D:
	var key: Vector2 = Vector2(rough, metallic)

	if not _metal_mats.has(key):
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.roughness = rough

		material.metallic = metallic
		_metal_mats[key] = material

	return _metal_mats[key]


# The glassy river tin stone's material, built once (Dave 17 Nov 2026: "glass rocks shiny and reflective"). Lane A pictures of a plain
# low-roughness StandardMaterial3D (and then a clear coat) showed a matte stone: a sun highlight that small is under a pixel at play
# distance. Here the lighting is written out: soft diffuse, a sharp glint plus a wider sheen from each light (so it reads shiny at a few
# pixels and goes dark with the light at night, no glow), and a smooth surface so the game's sky shows in it (the engine adds the
# environment reflection from ROUGHNESS). Vertex colour is the body colour.
static func _glass_material() -> ShaderMaterial:
	if _glass == null:
		var shader: Shader = preload("res://src/client/shader_pool.gd").shared("""
shader_type spatial;
render_mode specular_schlick_ggx;

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.05;
	SPECULAR = 0.9;
}

void light() {
	float lit = max(dot(NORMAL, LIGHT), 0.0);
	DIFFUSE_LIGHT += lit * ATTENUATION * LIGHT_COLOR / PI;
	float h = max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0);
	SPECULAR_LIGHT += (pow(h, 300.0) * 3.0 + pow(h, 24.0) * 0.25) * lit * ATTENUATION * LIGHT_COLOR;
}
""")
		_glass = ShaderMaterial.new()
		_glass.shader = shader

	return _glass


static func _shared_material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.roughness = 1.0
		# Surface grain (Art_Direction.md: "wood should show grain, stone natural variation", no plastic look): a faint seamless noise
		# multiplied over the vertex colours in the item's own space, so a flat-coloured part reads as a material, not plastic.
		# Values 0.86 to 1.0, lifted back by the albedo colour so the average brightness stays where it was. One texture, built once.
		_material.albedo_texture = _grain_texture()
		_material.albedo_color = Color(1.07, 1.07, 1.07)
		_material.uv1_triplanar = true
		_material.uv1_scale = Vector3(5.0, 5.0, 5.0)

	return _material


# A 128 px seamless grey noise (built synchronously, so nothing shows unshaded on the first frame), mapped to 0.86..1.0.
static func _grain_texture() -> ImageTexture:
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = 1307
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.045
	noise.fractal_octaves = 3
	var image: Image = noise.get_seamless_image(128, 128)
	image.convert(Image.FORMAT_RGB8)

	for y in 128:
		for x in 128:
			var v: float = 0.86 + 0.14 * image.get_pixel(x, y).r
			image.set_pixel(x, y, Color(v, v, v))

	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
