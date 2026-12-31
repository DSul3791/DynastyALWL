#!/usr/bin/env python3
"""Gives every gathered item (data/items/gathered.json) a trader price, so a trader can buy anything a player picks (R-TRADE-BUYS-ALL).

A row that already has a "value" is left alone (a hand-set price wins). The rest are priced by weight: the copper a kilogram of its kind is
worth (RATE: food and remedies a fair price, bulk stuff and wood as cheap as items.json sticks and logs) times its weight (weights.json by_id; a kind's own typical weight when the item has none, since the 0.05 kg default would
price a rowan berry like a plum). Worth a copper or more: that "value", one at a time. Less: "value" 1 and "sell_lot" the units that make
a copper, rounded to a plain number (the first-day lot rule, docs/ECONOMY_FIRST_DAY.md). Water is never priced: it is free at any river.
Berries go by the bowl (Dave 2 Dec 2026: "hobb will buy them for 2 cp per /250 berries and sells a bowl of 250 for 5cp"; "cherries are much
larger so can only fit say 20 in a bowl"): a berry up to BOWL_SMALL_KG fills a bowl at 250, a bigger one at 20; a bowl is worth BOWL_VALUE
copper, which Hob's usual rates (coins.json trade) turn into about 2 paid and 5 asked for raspberries. Each berry row also gets the
"seasons" it is picked in (no price change out of season: Dave 30 Dec 2026, no winter pricing). Bowls are set again on every run.
Run from the repo root after tools/gen_gathered_items.py adds yields:  python3 tools/price_gathered.py
"""
import json, math

RATE = {"fruit": 20, "mushroom": 30, "herb": 20, "root": 30, "poison": 10, "rare": 60, "made": 30, "bulk": 1, "wood": 0.5}   # copper a kg
TYPICAL_KG = {"fruit": 0.005, "mushroom": 0.05, "herb": 0.02, "root": 0.1, "poison": 0.02, "rare": 0.02, "made": 0.05, "bulk": 0.05, "wood": 2.0}
NICE = [1, 2, 3, 4, 5, 6, 8, 10, 12, 15, 20, 25, 30, 40, 50, 60, 75, 100, 150, 200, 250, 300, 400, 500]
NEVER = {"water", "pilgrims_cup_water"}
SEEDS = {"seeds", "linseed", "henbane_seeds", "stillwater_seeds"}   # sold by the hundred, as items.json seeds
HAND = {"pine_tar": 2, "chanterelles": 2}   # five pine tar make one Tar (value 10); chanterelles are a prized find
MADE_FROM = {"kindling": 200}   # a lot no richer than what it is made of: 1 stick (a lot of 60) splits into 3 kindling
BOWL = {"small": 250, "large": 20}   # berries to a bowl
UNITS = {"bowl": 1}   # the selling units of fruit, in bowls; Dave 2 Dec 2026 "ultimately": a bushel (36 L) sold in bulk from a barrel, later
BOWL_SMALL_KG = 0.005   # a raspberry (2 g, R-ITEM-BERRY-WEIGHTS) or smaller; a cherry (8 g) is large; a berry with no weight of its own is small
# A bowl's value: x buy_discount 0.55 = what Hob pays, x sell_markup 1.3 off a full shelf (x 0.85) = what he asks. Dave's own: raspberries,
# blueberries and cherries 4 (2 paid, 5 asked); the rest "priced similar but different": 3 (1 / 4) for watery or bitter ones, 5 (2 / 6)
# for tart keeping ones, 6 (3 / 7) for the frost and sun berries, 8 (4 / 9) for prized cloudberries and rare drakethorn.
BOWL_VALUE = {"raspberries": 4, "blueberries": 4, "cherries": 4, "blackberries": 4, "strawberries": 4,
              "crowberries": 3, "elderberries": 3, "rowan_berries": 3, "haws": 3, "sloes": 3, "belladonna_berries": 3,
              "cranberries": 5, "lingonberries": 5, "juniper_berries": 5, "rose_hips": 5, "sea_buckthorn_berries": 5,
              "sunberries": 6, "sleetberries": 6, "cloudberries": 8, "drakethorn_berries": 8}
BERRIES = set(BOWL_VALUE)
NO_SPRING = {"elderberries", "haws", "rose_hips"}   # seasons.json lists the plant's spring flowers with them; the fruit comes later
KIND = {
    "fruit": "acorns bananas beechnuts blackberries blueberries cherries chestnuts cloudberries coconuts crab_apples cranberries crowberries dates "
             "elderberries haws hazelnuts juniper_berries lingonberries prickly_pears raspberries rose_hips rowan_berries sea_buckthorn_berries "
             "sloes strawberries sunberries sleetberries walnuts wild_pears honeyspindle_pods food",
    "mushroom": "chanterelles morels porcini field_mushrooms puffball",
    "herb": "aloe_gel angelica_stems arnica_flowers chamomile_flowers comfrey_leaves dandelion_flowers dandelion_leaves elderflowers feverfew "
            "fiddleheads greens hawthorn_blossom herbs honey_flowers lavender_flowers marjoram meadowsweet_flowers mint mugwort plantain_leaves "
            "raspberry_leaves rose_petals rosemary sage samphire sorrel_leaves st_johns_wort staunchmoss thyme watercress wild_garlic_leaves "
            "yarrow brinebells duskmallow_flowers quenchbell_heads cactus_pads",
    "root": "angelica_roots burdock_roots comfrey_roots dandelion_roots duskmallow_roots emberroots heartroots marrowroots valerian_roots "
            "wild_carrot_roots wild_garlic_bulbs sevenyear_bulbs",
    "poison": "belladonna_berries belladonna_leaves fly_agaric_caps foxglove_leaves henbane_leaves hushfern_fronds wolfsbane_roots "
              "cinderfoot_caps lumencap_caps mirrorcap_caps rimecap_caps mournbloom_petals witness_leaves gloomthistle_heads",
    "rare": "drakethorn_berries echo_moss everember_needles frostglass_petals gloaming_star lantern_dew nightcrown_blooms owlpetals "
            "sevenyear_blossoms stillwater_petals sunsilver_leaves tidecrown_pearls tideglass_fronds truthsage_leaves whisperfern_fronds "
            "wispbloom_heads",
    "made": "amadou dye everember_sap gum honeyspindle_nectar oil pine_tar potash resin sap tinder_fungus wardpine_resin walnut_husks "
            "birch_bark hagwillow_bark mirrorbark_bark tannin_bark willow_bark witness_bark",
    "bulk": "bedding burrs fibre fodder gloomthistle_down hagwillow_withies kindling palm_fronds banana_leaves pilgrims_cup_pitchers reed_stems "
            "riverbraid_stems spines stormreed_stalks straw stuffing tanglewort_vines thatch thorny_canes tinder withies",
    "wood": "charcoal_wood cherry_wood everember_wood fine_wood hard_wood hardwood hearthwood_logs mirrorbark_wood palm_wood poles softwood "
            "thorny_wood timber wardpine_wood wood",
}
KIND_OF = {i: k for k, ids in KIND.items() for i in ids.split()}


def nice(n):
    return min(NICE, key=lambda x: abs(math.log(x / n)))


def main():
    path = "data/items/gathered.json"
    table = json.load(open(path))
    kg_of = json.load(open("data/items/weights.json"))["by_id"]
    cal = json.load(open("data/items/seasons.json"))
    seasons = {}   # item -> the seasons its plant bears it (seasons.json forage parts and fruit_and_nuts)
    for plant in cal["forage"].values():
        for part in plant.get("parts", []):
            seasons.setdefault(part, set()).update(plant["seasons"])
    for item, fruit in cal["fruit_and_nuts"].items():
        seasons.setdefault(item, set()).add(fruit["season"])
    for name, row in table["items"].items():
        if name in BERRIES:
            size = "small" if float(kg_of.get(name, 0.0)) <= BOWL_SMALL_KG else "large"
            row["value"], row["sell_lot"], row["lot_name"] = BOWL_VALUE[name] * UNITS["bowl"], BOWL[size], "bowl"
            row["seasons"] = sorted(seasons.get(name, {"summer", "autumn"}) - ({"spring"} if name in NO_SPRING else set()))   # the seasons it is picked in (no off-season price: Dave 30 Dec 2026)
            print(name, "bowl of", BOWL[size], "value", row["value"], row["seasons"])
            continue
        if int(row.get("value", 0)) > 0 or name in NEVER:
            continue
        if name in HAND:
            row["value"] = HAND[name]
            continue
        if name in SEEDS or name in MADE_FROM:
            row["value"], row["sell_lot"] = 1, MADE_FROM.get(name, 100)
            continue
        kind = KIND_OF.get(name, "herb")   # a new yield nobody sorted yet: priced as a herb until it is
        worth = RATE[kind] * float(kg_of.get(name, TYPICAL_KG[kind]))
        if worth >= 1.0:
            row["value"] = int(round(worth))
        else:
            row["value"], row["sell_lot"] = 1, nice(1.0 / worth)
        print(name, kind, row["value"], row.get("sell_lot", 1))
    json.dump(table, open(path, "w"), indent="\t", ensure_ascii=False)


if __name__ == "__main__":
    main()
