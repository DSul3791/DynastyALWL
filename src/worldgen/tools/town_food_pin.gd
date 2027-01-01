extends RefCounted

# Town logic tests pin food kcal (food plan N2, 31 Dec 2026). N2 put real kcal into data/items/vitals.json (a turnip 55 -> 88, a
# raw meat 250 -> 710). A town test checks the town's logic (meals, keeps, reserve, bowls), not the food data, so its fake item
# server reads these numbers: vitals.json food as it was before N2 (NPCs_Useful_Branch f724d704). The rest of vitals.json (the
# stomach cap and so on) is the live file. The food data itself is checked by tools/check_food_kcal.py and test_town_food.gd.

const BY_ID: Dictionary = {
	"wheat": 0, "barley": 0, "oats": 0, "rye": 0, "potato": 115, "onion": 60, "parsnip": 75, "radish": 3, "roast_forage": 400,
	"chestnuts_roasted": 215, "hazelnuts_roasted": 215, "walnuts_roasted": 215, "beechnuts_roasted": 215, "morels_roasted": 70,
	"bananas_roasted": 120, "fiddleheads_roasted": 50, "wild_pears_roasted": 145, "wild_apples_roasted": 130, "seed_bundle": 60,
	"suet_cake": 250, "raw_meat": 250, "nettles": 20, "crab_apples": 60, "wild_apples": 80, "stewed_berries": 10,
	"dried_apples": 280, "apple_sauce": 300, "apple_pie": 700, "berry_jam": 380, "berry_pie": 700, "berry_tart": 450,
	"plum_jam": 380, "blueberry_jam": 380, "blueberry_compote": 350, "stewed_pears": 360, "preserved_damsons": 400,
	"dried_figs": 320, "quince_paste": 360, "apple_early": 110, "apple_summer": 120, "apple_autumn": 125, "apple_keeping": 120,
	"apple_cooking": 110, "pear_summer": 105, "pear_autumn": 110, "pear_winter": 110, "sour_cherries": 75, "plums": 70,
	"night_plums": 70, "sour_night_plums": 45, "damsons": 65, "quince": 95, "medlar": 90, "figs": 100, "olives": 80,
	"pomegranates": 130, "unripe_apples": 45, "unripe_pears": 45, "unripe_cherries": 2, "unripe_plums": 25, "unripe_quinces": 40,
	"unripe_medlars": 35, "unripe_figs": 40, "unripe_olives": 30, "unripe_pomegranates": 50, "mangoes": 160, "oranges": 90,
	"lemons": 30, "salmon": 320, "herring": 240, "mackerel": 280, "smelt": 150, "eel": 300, "cod": 200, "milk": 140, "butter": 360,
	"cheese": 400, "oat_porridge": 600, "oat_porridge_berries": 650, "oat_porridge_nuts_berries": 750, "barley_broth": 520,
	"rye_flatbread": 420, "pea_soup": 480, "turnip_mash": 450, "baked_potato": 500, "cabbage_stew": 780, "beet_roast": 380,
	"onion_roast": 350, "seaweed_soup": 360, "mussel_stew": 520, "crab_cakes": 560, "egg_nettle_fry": 640, "herb_omelette": 540,
	"seal_stew": 800, "venison_pie": 900, "fish_pie": 850, "juniper_trout": 650, "garlic_bread": 520, "spring_greens": 320,
	"shore_greens": 380, "garden_stew": 1100, "cheese_onion_bread": 950, "hedgerow_cordial": 420, "rose_honey_cake": 900,
	"garden_salad": 340, "candied_angelica": 480, "oat_cakes": 600, "jerky": 500, "salted_fish": 480, "dried_berries": 260,
	"sauerkraut": 260, "hazelnut_butter": 480, "banana_fritter": 560, "cactus_fry": 400, "seaweed": 40, "shellfish": 120,
	"crab_meat": 130, "egg": 90, "pheasant_egg": 50, "grouse_egg": 35, "seal_meat": 280, "roast_shellfish": 360, "lobster": 250,
	"crab": 150, "roast_lobster": 600, "roast_crab": 380, "boiled_egg": 280, "roast_seal": 750, "roast_meat": 700,
	"fiddleheads": 40, "cabbage": 200, "carrot": 30, "turnip": 55, "peas": 80, "beet": 130, "comfrey_roots": 0, "tree_roots": 0,
	"wild_garlic_leaves": 40, "dandelion_leaves": 40, "lettuce": 15, "dandelion_flowers": 40, "hawthorn_blossom": 20,
	"rose_petals": 10, "brinebells": 20, "tideglass_fronds": 30, "sorrel_leaves": 40, "watercress": 40, "samphire": 40,
	"angelica_stems": 40, "trout": 220, "perch": 200, "carp": 260, "pike": 280, "roast_fish": 650, "berry_compote": 350,
	"nut_paste": 450, "roast_roots": 400, "acorn_mash": 380, "baked_apples": 420, "mushroom_skewer": 560, "herb_fish": 680,
	"flatbread": 420, "honey_loaf": 620, "roast_joint": 700, "garlic_meat": 760, "meatballs": 700, "fish_soup": 900,
	"pickled_vegetables": 360, "fruit_juice": 150, "sausage": 760, "meat_skewer": 720, "chestnut_cakes": 600, "fruit_leather": 520,
	"smoked_fish": 700, "hunters_stew": 900, "forager_stew": 850, "fish_stew": 880, "trail_bread": 950, "hearty_pottage": 1050,
	"feast_roast": 950, "smoked_meat": 1000, "dried_mushrooms": 200, "seafood_platter": 516, "roast_platter": 537,
	"mixed_grill_platter": 744, "charcuterie_board": 604, "harvest_platter": 422, "tavern_supper_board": 642,
	"breakfast_platter": 504, "dessert_platter": 522
}

const BY_SUFFIX: Dictionary = {
	"berries": 4, "nuts": 180, "roots": 150, "caps": 50, "morels": 60, "field_mushrooms": 80, "porcini": 80, "chanterelles": 80,
	"bulbs": 110, "greens": 45, "pears": 120, "apples": 120, "cherries": 90, "dates": 200, "coconuts": 250, "haws": 70, "hips": 60,
	"acorns": 150, "chestnuts": 200, "walnuts": 220, "beechnuts": 150, "hazelnuts": 200, "pods": 80, "wheat": 120, "sap": 50,
	"honey": 300, "honeycomb": 250
}


static func vitals() -> Dictionary:
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/vitals.json"))
	cfg["food"] = {"by_id": BY_ID.duplicate(), "by_suffix": BY_SUFFIX.duplicate()}
	return cfg
