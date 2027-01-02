#!/usr/bin/env python3
"""Dave's rulings as plain-number checks on the game's data (docs/RULINGS.md). No Godot: runs in merge_check.

Each check names its R- key. GODOT lists the Godot tests that guard rulings these checks cannot read from data;
the check fails if one of those test files is gone. A check on a ruling marked unverified only warns; a check on a suggestion only
prints a NOTE (Dave 26 Nov 2026, R-CORE-RULES-VS-SUGGESTIONS: only his explicit rules block; play-testing may show a suggestion wrong,
then the game follows play-testing and the line is changed by its procedure). Rule and unclear lines block. A failing check is a found bug: fix the game, or replace the
ruling by its procedure. Never loosen a check to make it pass. KNOWN_OPEN holds found bugs not fixed yet: they print
as OPEN and do not fail the merge; take a key out once its fix is in.
    python3 tools/check_dave_rules.py
"""
import json, math, pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
KNOWN_OPEN = {}
GODOT = {   # rulings checked by behaviour, not data: the test that guards each
    "R-HUD-INNER-VOICE-PICK": ["test_inner_voice_profile"],
    "R-BUILD-BLUEPRINT-ORDER": ["test_blueprint_order"],
    "R-BUILD-BLUEPRINT-BLOCKERS": ["test_placement_blockers"],
    "R-BUILD-STAIR-TOP": ["test_placement_rules"],
    "R-BUILD-SNAP-TOGGLE": ["test_placement_rules"],
    "R-BUILD-SAVED-PLANS": ["test_building_plans", "test_clear_sites"],
    "R-BUILD-BLUEPRINT-REACH": ["test_blueprint_kinds", "test_blueprints"],
    "R-BUILD-SNAP-ALL": ["test_placement_rules"],
    "R-RES-LOGS-STAY": ["test_server_items"],
    "R-SOUND-SOFT-STEPS": ["test_slot_sounds"],
    "R-BUILD-FIREPLACE-FIRE": ["test_lit_fixture"],
    "R-BUILD-FIREPLACE-CAMPFIRE": ["test_fireplace_hearth"],
    "R-ANIMAL-BEAR": ["test_bear_threat"],
    "R-ANIMAL-GOBLIN-RAIDERS": ["test_goblin_raiders"],
    "R-ANIMAL-BEAR-SPEED": ["test_bear_threat", "test_flee_lope"],
    "R-ANIMAL-FIRE": ["test_big_game", "test_wolf_pups"],
    "R-ANIMAL-HOB-HORSES": ["test_hob_wagon"],
    "R-ANIMAL-CHICKEN-COOP": ["test_chicken_coop", "test_trap_catch_up"],
    "R-HUNT-STICK-LIVE": ["test_stick_trap_live"],
    "R-ANIMAL-TAME-FEEDING": ["test_taming"],
    "R-ANIMAL-CAGES": ["test_cages"],
    "R-ANIMAL-CAVES": ["test_cave_animal_dens"],
    "R-ANIMAL-COOP-TIERS": ["test_chicken_coop", "test_cages"],
    "R-ANIMAL-COOP-BREEDING": ["test_coop_breeding"],
    "R-ANIMAL-RABBIT-BREEDING": ["test_rabbit_breeding"],
    "R-BUILD-TENT": ["test_model_files"],
    "R-BUILD-BRIDGES": ["test_bridges"],
    "R-SEA-LOG-RAFT": ["test_rafts"],
    "R-SEA-OUTRIGGED-CANOE": ["test_canoe"],
    "R-BUILD-ROOF-65": ["test_roof_panels"],
    "R-BUILD-GLASS-WINDOWS": ["test_metal_windows"],
    "R-BUILD-WINDOW-SHUTTERS": ["test_window_shutters"],
    "R-BUILD-WALL-SIZES": ["test_roof_panels", "test_placement_rules", "test_build_holds", "test_blueprints", "test_paid_cost", "test_building_wear", "test_walls_4m_load", "test_building_plans"],
    "R-BUILD-ROOF-INSIDE-CORNER": ["test_roof_panels"],
    "R-BUILD-WALL-COSTS": ["test_blueprints"],
    "R-BUILD-TIER-WEAR": ["test_building_wear"],
    "R-PLAYER-UNSTUCK": ["test_unstuck"],
    "R-BUILD-NO-WALL-IN": ["test_unstuck"],
    "R-CTRL-DOOR-EASY": ["test_door_aim"],
    "R-CTRL-TEAR-PIE": ["test_e_priority"],
    "R-WORLD-HOB-WAGON": ["test_hob_wagon"],
    "R-WORLD-GHOSTS": ["test_ruin_ghosts", "test_npc_view"],
    "R-WORLD-FLOATING-GROUND": ["test_ground_collapse"],
    "R-WORLD-STORMS": ["test_weather"],
    "R-WORLD-SNOW": ["test_weather", "test_rain_look", "test_snow_cover"],
    "R-WORLD-ON-GROUND": ["test_on_the_ground", "test_ground_landing", "test_animals_dug_ground", "test_animal_spawn_wiring", "test_log_dug_ground"],
    "R-BANDIT-TOLL-ON": ["test_bandit_sites"],
    "R-CORE-NO-DEATH": ["test_death"],
    "R-COMBAT-HIT-FELT": ["test_blow_knock"],
    "R-COMBAT-DODGE": ["test_dodge"],
    "R-COMBAT-SWORD": ["test_hit_numbers"],
    "R-CORE-FIRST-TIME": ["test_inventory_open_cost"],
    "R-ITEM-BACKPACKS": ["test_carrying", "test_backpack_carry"],
    "R-ITEM-PICKUP-WEIGHT": ["test_weights_loop"],
    "R-CORE-COLD": ["test_cold_pass_out"],
    "R-HUD-STATUS": ["test_status_strip"],
    "R-HUD-HEALTH-BAR": ["test_heartbeat"],
    "R-HUD-HEART-ON-LINE": ["test_heartbeat"],
    "R-HUD-SKILL-UP": ["test_skill_notice"],
    "R-HUD-INNER-VOICE-GUIDE": ["test_inner_voice_guide", "test_welcome_card"],
    "R-HUD-INNER-VOICE-HELLO": ["test_inner_voice_guide"],
    "R-RELEASE-NEW-FEATURES": ["test_inner_voice_guide", "test_self_update"],
    "R-HUD-INNER-VOICE-HINTS": ["test_inner_voice_guide", "test_fire_burn"],
    "R-HUD-INNER-VOICE-MISSING": ["test_inner_voice_guide"],
    "R-SOUND-HEART-POUND": ["test_heartbeat"],
    "R-HUD-NO-PASS-OUT-TEXT": ["test_server_items"],
    "R-FOOD-FIRE-OR-POT": ["test_apples_edible"],
    "R-HUD-INSPECT-PLUS": ["test_inspect_reticle"],
    "R-HUD-ANGLE-INSPECT": ["test_inspect_reticle"],
    "R-HUD-RETICLE-KEY": ["test_inspect_reticle", "test_welcome_card"],
    "R-HUD-INSPECT-HARVEST": ["test_season_fruit"],
    "R-FLORA-FRUIT-IN-SEASON": ["test_season_fruit"],
    "R-PLAYER-SWIM-REST": ["test_swim", "test_skills"],
    "R-HUD-JOURNAL-BOOK": ["test_goal_ui"],
    "R-HUD-HINT-BOX": ["test_hint_card"],
    "R-HUD-GOAL-NOTICES-OFF": ["test_hint_card"],
    "R-CTRL-E-CLOSEST": ["test_e_priority"],
    "R-CRAFT-KEPT-TOOL": ["test_server_items"],
    "R-CRAFT-AUTO-PARTS": ["test_auto_craft"],
    "R-CRAFT-SMALL-BY-HAND": ["test_campfire_both"],
    "R-CRAFT-CAMPFIRE-CHARCOAL": ["test_fire_charcoal"],
    "R-CRAFT-KILN-WOOD": ["test_station_storage"],
    "R-RES-LEAF-LITTER": ["test_server_items", "test_traps"],
    "R-RES-ROCK-PILES": ["test_pile_cost"],
    "R-ITEM-PILE-HEAP": ["test_pile_cost"],
    "R-RES-ALL-ROCKS-BREAK": ["test_rock_chunks"],
    "R-RES-BOULDER-ORE": ["test_rock_chunks"],
    "R-CRAFT-KILN-SIZE": ["test_forge_models"],
    "R-CRAFT-STATION-SMOKE": ["test_forge_models", "test_fire_smoke"],
    "R-FOOD-COOKED-FRESH": ["test_server_items", "test_cooking_route"],
    "R-HUNT-SNARE-CATCH": ["test_traps", "test_trap_collect_prompt"],
    "R-HUNT-TRAP-CATCH-UP": ["test_trap_catch_up", "test_fishing_loop"],
    "R-HUNT-BIRD-BAIT": ["test_trap_catch_up"],
    "R-HUNT-PIT-KITS": ["test_pit_trap"],
    "R-RES-MINE-SHAFTS": ["test_mine_shaft"],
    "R-NPC-TOWN-GATHERER": ["test_town"],
    "R-RES-TOWN-DIG-PITS": ["test_town"],
    "R-RES-LOG-PILES": ["test_log_piles"],
    "R-NPC-TOWN-STORES": ["test_log_piles", "test_trade", "test_town", "test_town_zones"],
    "R-NPC-TOWN-DAYS-OFF": ["test_town"],
    "R-NPC-TOWN-EARLY-MINING": ["test_town_account"],
    "R-NPC-TOWN-NEAREST-ROCK": ["test_town"],
    "R-NPC-TOWN-PLANT-PATHS": ["test_town", "test_survey_road"],
    "R-NPC-TOWN-CAMP-BENCHES": ["test_fire_benches"],
    "R-NPC-TOWN-DROPOFF-SALE": ["test_town_deposit"],
    "R-NPC-TOWN-CENTRE-LOGS": ["test_town_centre_logs"],
    "R-NPC-TOWN-BUILD-PARTS": ["test_town_fit", "test_town"],
    "R-NPC-SAME-RULES": ["test_town", "test_town_founding_items", "test_npc_walk_world"],
    "R-RES-COPPER-TIN": ["test_resource_landscape", "test_copper_rocks"],
    "R-PLAYER-CRAWL": ["test_crawl", "test_crawl_server", "test_animal_senses", "test_remote_players"],
    "R-CLOTH-STEALTH-GEAR": ["test_stealth_gear"],
    "R-PLAYER-NAME-HIDE": ["test_remote_players"],
    "R-HUNT-DEAD-NAME": ["test_carcass_look", "test_trap_collect_prompt"],
    "R-ANIMAL-SEEN-FAR": ["test_animals"],
    "R-SLEEP-NIGHT-SKIP": ["test_night_skip"],
    "R-WATER-SEA": ["test_drinking_water"],
    "R-WATER-DIG-LEVEL": ["test_sullivan_water_m3"],
    "R-FARM-GARDEN-LEVEL": ["test_farming"],
    "R-FARM-WILD-CARROT": ["test_garden_loop", "test_flora_density", "test_every_plant"],
    "R-FARM-SEED-CHANCE": ["test_garden_loop"],
    "R-FARM-PICK-GONE": ["test_grass_pick", "test_flora_density"],
    "R-JOIN-PASSWORD-ONCE": ["test_server_auth"],
    "R-JOIN-PLAYER-PASSWORDS": ["test_server_auth"],
    "R-SOUND-MENU-MUSIC": ["test_title_music"],
    "R-MOVE-RUN-STRIDE": ["test_run_speed"],
    "R-RES-BOULDER-PHYSICS": ["test_boulder_fall", "test_rock_fields"],
    "R-RES-BOULDER-HARM": ["test_boulder_fall"],
    "R-ANIMAL-ALLIGATOR": ["test_tail_drag"],
    "R-HUD-INVENTORY-WORN": ["test_you_column"],
    "R-CHAR-CREATOR-PAGES": ["test_creator_preview", "test_dynasty_body_3"],
    "R-CHAR-HAIR-FIT": ["test_hair_styles"],
    "R-CHAR-UPGRADE-OLD": ["check_character_store", "check_creator_logic"],
    "R-SURV-DRYING": ["test_body_weather", "test_status_strip"],
    "R-SURV-DRY-OPEN": ["test_body_weather", "test_warmth"],
    "R-SLEEP-WET": ["test_survival_loop"],
    "R-CLOTH-WET-WARMTH": ["test_clothes_warmth_loop", "test_clothing_layers"],
    "R-COMFORT": ["test_comfort"],
    "R-TRADE-BUYS-ALL": ["test_trade_buy_rules"],
    "R-TRADE-SHELF-MIN": ["test_trade"],
    "R-TRADE-BEAST-MASTER": ["test_beasts"],
    "R-BUILD-FISH-TRAP-WATER": ["test_placement_rules"],
    "R-BUILD-IN-WATER": ["test_placement_rules", "test_placement_notices"],
    "R-BUILD-SAWMILL-BASE": ["test_placement_rules"],
    "R-BUILD-FOUNDATION-SLOPE": ["test_foundation_wall_placement"],
    "R-BUILD-FURNITURE-FLUSH": ["test_placement_rules"],
    "R-BUILD-HAMMER-MENU": ["test_key_bindings", "test_roof_panels"],
    "R-BUILD-BLUEPRINT-AIM": ["test_hammer_aim_site", "test_e_priority", "test_build_stock"],
    "R-INV-E-EATS-ANYWHERE": ["test_pack_click_eat"],
    "R-ITEM-COPPER-TOOLS": ["test_copper_tools", "test_tier_better", "test_tool_ladder"],
    "R-FLORA-SOFTWOOD-HILLS": ["test_softwood_hills"],
    "R-BUILD-ROOF-COVER-DOWN": ["test_roof_panels", "test_shelter_walk"],
    "R-FARM-PLANT-NO-LIMIT": ["test_server_items"],
}

results = []   # (key, ok, what)


def data(rel):
    return json.loads((ROOT / rel).read_text(encoding="utf-8"))


def check(key, ok, what):
    results.append((key, bool(ok), what))


def player_run_mps():
    src = (ROOT / "scenes/terrain_client/terrain_client.gd").read_text(encoding="utf-8")
    return float(re.search(r"^const RUN_SPEED := ([0-9.]+)", src, re.M).group(1))


def bears(run):
    species = data("data/animals/animals.json")["species"]
    for sid in ("bear", "black_bear"):
        b = species[sid]
        flee = float(b["flee_mps"])
        lope = max(flee * float(b.get("trot_share", 0.5)), float(b.get("lope_mps", 0.0)))   # as server_animals.gd after the burst
        check("R-ANIMAL-BEAR", flee > run, f"{sid} flees at {flee} m/s, faster than the player's {run} m/s run")
        check("R-ANIMAL-BEAR-SPEED", lope < run and float(b.get("burst_s", 0.0)) <= 3.0, f"{sid} bolts for at most 3 s, then lumbers at {lope:.1f} m/s, under the player's {run} m/s (Dave 9 Dec 2026: runs away \"like hes a greyhound\")")
        check("R-ANIMAL-BEAR", b.get("defend", {}).get("trapped_fights") is True, f"{sid} fights when trapped or chased down")
        charge = float(b.get("defend", {})["charge_mps"])
        for what, mps in (("flees", flee), ("charges", charge)):   # R-ANIMAL-BEAR-SPEED: "just slightly faster than me"
            check("R-ANIMAL-BEAR-SPEED", run < mps <= run * 1.10 + 1e-6, f"{sid} {what} at {mps:.1f} m/s: above the player's {run} m/s run by no more than 10 percent")


def status_strip():
    rows = {r["id"]: r for r in data("data/ui/status_strip.json")["symbols"]}
    for rid in ("hunger", "thirst"):
        check("R-HUD-STATUS", rows[rid].get("show_below") == 10, f"{rid} shows only below 10% (show_below {rows[rid].get('show_below')})")
    comfort = [r for r in rows.values() if "comfort" in r["id"]]
    check("R-HUD-STATUS", comfort and all(r.get("always") for r in comfort), "comfort is always shown")
    check("R-HUD-STATUS", "strain" not in rows, "no over-exerted symbol: the exertion bar shows it (Dave 3 Dec 2026)")


def wet_rules():
    warm = data("data/items/warmth.json")
    rate = float(warm["dry_heat_cover_per_h"])
    check("R-SURV-DRYING", rate == 3.0, f"under cover near heat soaked to dry in {60.0 / rate * 2.5 / 60.0:.1f} real minutes, 2% a step (Dave 2 Dec 2026: 2% each time instead of 1, his own change to the locked speed; still locked; dry_heat_cover_per_h {rate} == 3.0)")
    body = warm.get("body_703", {})
    for name, rates in (("flag off", warm), ("body_703", body)):
        dry_open = float(rates.get("dry_open_per_h", 0.0))
        check("R-SURV-DRY-OPEN", 0.0 < dry_open < float(rates.get("dry_cover_per_h", 0.0)) < float(rates.get("dry_fire_per_h", 0.0)), f"{name}: wet in the open with no rain dries slowly, slower than cover, and a fire is faster (open {dry_open}, cover {rates.get('dry_cover_per_h')}, fire {rates.get('dry_fire_per_h')})")
    check("R-COMFORT", data("data/items/comfort.json")["meter"]["points"].get("wet") == -2, "wet clothes take 2 comfort points until dry")
    check("R-SLEEP-WET", "still wet" in data("data/items/sleep.json").get("say_wet", ""), "asking to sleep while wet says you are still wet")
    fabrics = warm["layers"]["fabrics"]
    cloth = {k: v for k, v in fabrics.items() if k in ("plant", "hide", "leather", "wool", "linen", "fur")}
    check("R-CLOTH-WET-WARMTH", max(cloth, key=lambda k: cloth[k]["wet_keep"]) == "wool", "wool keeps the most warmth wet of the cloths (wet_keep %s)" % {k: v["wet_keep"] for k, v in cloth.items()})
    caps = [float(fabrics[k].get("warmth_cap", warm["max_insulation"])) for k in ("hide", "leather", "wool", "fur")]
    check("R-CLOTH-WET-WARMTH", caps == sorted(caps) and len(set(caps)) == 4, f"the fabric warmth ceilings rise hide < leather < wool < fur ({caps}), so a hide set never reaches wool or fur")
    items = data("data/items/items.json")["items"]
    check("R-CLOTH-WET-WARMTH", float(items["oilcloth_cloak"].get("rain_shed", 0)) > 0.5 and float(items["hide_cloak"].get("rain_shed", 0)) > 0.5, "the oiled cloak and the hide cloak shed most rain")
    check("R-CLOTH-WET-WARMTH", all("rain_shed" not in v for v in fabrics.values()), "rain shedding is on the outerwear, not every piece of a fabric")
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-CLOTH-WET-WARMTH", re.search(r"_swimming\.get\(peer, false\)\):\n\t+soak = 1\.0", src) is not None, "swimming soaks you through whatever you wear")
    wade = warm.get("wade", {})
    check("R-CLOTH-WET-WARMTH", 0.0 < float(wade.get("dry_m", 0)) < float(wade.get("full_m", 0)) <= 1.0 and float(wade.get("soak_per_h", 0)) > 0, f"wading wets you: none to {wade.get('dry_m')} m over the feet, soaked through at {wade.get('full_m')} m")
    check("R-CLOTH-WET-WARMTH", "elif wade_to > soak:" in src and "set_wade(peer_id" in (ROOT / "scenes/terrain_server/terrain_server.gd").read_text(encoding="utf-8"), "the server reads the water over each player's feet and wets them by it, before any cloak's rain shed")


def tracking():
    signs = data("data/look/trail_signs.json")
    check("R-HUNT-GLOW", int(signs["halo_from"]) == 25, f"sign glow starts at Tracking 25 (halo_from {signs['halo_from']})")
    check("R-HUNT-TRAILS-MAP", int(data("data/map.json")["trails_tracking"]) == 10, "game trails go on the map at Tracking 10")


def sign_sound():
    """R-HUNT-SIGN-SOUND: the sign spot sound is much quieter and plays only with a hunting weapon, snare or trap in hand."""
    signs = data("data/look/trail_signs.json")
    slots = data("data/sound/batch3_slots.json")
    slot = slots.get("slots", slots)["sign_spot"]
    items = set()
    todo = [data("data/items/items.json")]
    while todo:   # every item row, at any depth (weapons sit in their own section)
        node = todo.pop()
        for k, v in node.items():
            if isinstance(v, dict):
                if "name" in v:
                    items.add(k)
                todo.append(v)
    gear = signs["sound_with"]
    check("R-HUNT-SIGN-SOUND", float(slot.get("play_db", 0.0)) <= -10.0, f"the sign sound plays at least 10 dB under its file (play_db {slot.get('play_db')})")
    check("R-HUNT-SIGN-SOUND", all(g in items for g in gear) and {"wooden_spear", "wooden_bow", "snare"} <= set(gear), f"sound_with names real hunting weapons, snares and traps ({len(gear)})")
    check("R-HUNT-SIGN-SOUND", not any(g in gear for g in ("fishing_spear", "fish_trap", "stone_axe", "torch")), "a fishing spear, fish trap, axe or torch does not sound signs")
    client = (ROOT / "scenes/terrain_client/terrain_client.gd").read_text(encoding="utf-8")
    on_spot = client[client.index("trail_signs.on_spot = func"):][:600]
    check("R-HUNT-SIGN-SOUND", "TrailSignsScript.sounds_with(trail_signs.cfg" in on_spot and on_spot.index("sounds_with") < on_spot.index('play("sign_spot"'), "the spot sound asks what is in hand first")


def pass_out():
    """R-CORE-PASS-OUT: passing out takes the body at once; a faint wakes calm."""
    ex = data("data/items/exertion.json")
    check("R-CORE-PASS-OUT", float(ex["blackout"]["fall_s"]) <= 3.0, f"passing out reaches full black within 3 s ({ex['blackout']['fall_s']} s)")
    check("R-CORE-PASS-OUT", float(ex["wake_strain"]) < float(ex["over_off"]), f"a faint wakes calm, not over-exerted (wake_strain {ex['wake_strain']} under over_off {ex['over_off']})")
    check("R-CORE-PASS-OUT", float(ex["faint_bpm"]["wake"]) <= 100, f"the heart is calm on waking ({ex['faint_bpm']['wake']} bpm)")
    inv = (ROOT / "src/client/inventory_view.gd").read_text(encoding="utf-8")
    check("R-CORE-PASS-OUT", "return strain_state >= 2 or passing_out" in inv and "if body_out() or forced_sleep:" in inv, "the client takes movement away while passing out, fainted or waking")
    client = (ROOT / "scenes/terrain_client/terrain_client.gd").read_text(encoding="utf-8")
    check("R-CORE-PASS-OUT", "items.body_out() and not (event is InputEventMouseMotion) and event.is_pressed()" in client, "no key or button reaches the world while passing out")
    check("R-CORE-PASS-OUT", "moving = false   # passing out" in client, "no footsteps while passing out, fainted or waking")
    held = (ROOT / "src/client/held_item.gd").read_text(encoding="utf-8")
    check("R-CORE-PASS-OUT", all(t in held for t in ("_right_held() or _body_out()", "func _start_swing() -> void:\n\tif _body_out():", "_swing_t >= 0.0 and _body_out()", 'hoe_mode != "smooth" or _body_out()')),
          "no swing, strike, drawn bow or hoe levelling while passing out")
    server = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-CORE-PASS-OUT", '(16 if strain_going(peer) or knock.down(peer) else 0)' in server and "and not strain_going(peer):" in server, "the server tells the client and refuses a stance while passing out")
    check("R-CORE-PASS-OUT", '_strain[peer] = {"s": 0.0, "state": 3, "t": 0.0, "rescued": true}' in server and 'if cause != "cave-in" and cause != "passed out":' in inv,
          "a cold or water pass-out wakes lying until the sight is back (waking stage, no fade of its own)")


def heart_and_faint():
    """R-SOUND-HEART-POUND, R-HUD-HEART-ON-LINE, R-HUD-NO-PASS-OUT-TEXT: the heart pounds before a faint, a beating heart on the line, no text warning."""
    heart = data("data/sound/heartbeat.json")
    ex = data("data/items/exertion.json")
    loudest = float(heart.get("loudest_bpm", heart["peak_bpm"]))
    check("R-SOUND-HEART-POUND", float(heart["peak_db"]) >= -3.0 and loudest <= float(heart["faint_bpm"]), f"the heart is at its loudest ({heart['peak_db']} dB) by the faint's rate ({loudest} <= {heart['faint_bpm']} bpm)")
    check("R-SOUND-HEART-POUND", float(heart["peak_db"]) - float(heart["rest_db"]) >= 20.0, f"and much louder than at rest ({heart['rest_db']} to {heart['peak_db']} dB)")
    bar = heart["bar"]
    check("R-HUD-HEART-ON-LINE", float(bar.get("heart_px", 0)) >= 10.0 and abs(float(bar.get("heart_grow", 0)) - 0.1) < 1e-6, f"a heart on the line ({bar.get('heart_px')} px), 10% bigger on each beat ({bar.get('heart_grow')})")
    said = [k for k in ex if k.startswith("say_")] + [k for k in data("data/items/energy.json") if k.startswith("say_")]
    check("R-HUD-NO-PASS-OUT-TEXT", not said, f"no text warning before a faint or collapse ({said or 'none'})")
    server = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-HUD-NO-PASS-OUT-TEXT", "say_over" not in server and '_energy_cfg.get("say_warn"' not in server, "the server says nothing on going over-exerted or running low")


def seeds():
    items = data("data/items/items.json")["items"]
    by_id = data("data/items/weights.json")["by_id"]
    found = [iid for iid in items if re.search(r"_seeds?$", iid)]
    check("R-ITEM-WEIGHTS", len(found) > 50, f"the seed items are found ({len(found)})")
    for iid in found:
        check("R-ITEM-WEIGHTS", iid in by_id, f"{iid} has its own real-world weight (not the default)")
        check("R-ITEM-WEIGHTS", float(by_id.get(iid, 0.0)) <= 1.0, f"{iid} weighs no more than a coconut ({by_id.get(iid)} kg)")


def berry_weights():
    """R-ITEM-BERRY-WEIGHTS: a blueberry weighs 0.5 g; a raspberry and the berries built like it (blackberry, cloudberry) 2 g."""
    by_id = data("data/items/weights.json")["by_id"]
    check("R-ITEM-BERRY-WEIGHTS", abs(float(by_id.get("blueberries", 0)) - 0.0005) < 1e-9, f"a blueberry weighs 0.5 g ({by_id.get('blueberries')} kg)")
    for iid in ("raspberries", "blackberries", "cloudberries"):
        check("R-ITEM-BERRY-WEIGHTS", abs(float(by_id.get(iid, 0)) - 0.002) < 1e-9, f"one of {iid} weighs 2 g ({by_id.get(iid)} kg)")


def one_honey():
    """R-FOOD-ONE-HONEY: one item Honey (honey), from a bee hive; every recipe that wants honey or nectar uses it; the old nectar row is retired into it."""
    items = data("data/items/items.json")["items"]
    gathered = data("data/items/gathered.json")["items"]
    live = [i for i, it in {**gathered, **items}.items() if str(it.get("name", "")).lower() in ("honey", "hive honey", "wild honey", "nectar") and not it.get("retired")]
    check("R-FOOD-ONE-HONEY", live == ["honey"], f"the only live item named Honey is honey ({live})")
    nectar = gathered.get("honeyspindle_nectar", {})
    check("R-FOOD-ONE-HONEY", bool(nectar.get("retired")) and data("data/items/renames.json")["renames"].get("honeyspindle_nectar") == "honey", "honeyspindle_nectar is retired and a saved one loads as honey (renames.json)")
    used = []
    for rel, top in (("data/items/recipes.json", "recipes"), ("data/items/dishes.json", "dishes")):
        for rid, r in data(rel)[top].items():
            if isinstance(r, dict) and not r.get("retired") and any(n[0] == "honeyspindle_nectar" or "nectar" in str(n[0]) for n in r.get("needs", [])):
                used.append(rid)
    check("R-FOOD-ONE-HONEY", not used, f"no live recipe or dish needs nectar ({used})")
    yields = [e["name"] for e in data("data/tables/flora.json")["entries"] if "honeyspindle_nectar" in e.get("yields", [])]
    yields += [c for c, row in data("data/items/crops.json")["crops"].items() if isinstance(row, dict) and any(y[0] == "honeyspindle_nectar" for y in row.get("yields", []))]
    check("R-FOOD-ONE-HONEY", not yields, f"no plant gives honey; it comes from a bee hive ({yields})")
    said = [i for rel, top in (("data/items/gathered.json", "items"), ("data/items/items.json", "items"), ("data/items/dishes.json", "dishes")) for i, r in data(rel)[top].items()
            if isinstance(r, dict) and not r.get("retired") and "nectar" in str(r.get("description", "")).lower() and "flowers heavy with nectar" not in str(r.get("description", "")).lower()]
    said += [h.get("id", "?") for h in data("data/items/hints.json").get("hints", []) if isinstance(h, dict) and "nectar" in str(h.get("text", "")).lower()]
    check("R-FOOD-ONE-HONEY", not said, f"no player text calls the sweetener nectar ({said})")
    hive_bp = data("data/items/blueprints.json")["blueprints"]["wooden_beehive"]
    check("R-FOOD-ONE-HONEY", sorted(r[0] for r in hive_bp["cost"]) == ["copper_nails", "honeycomb", "lumber", "queen_bee"], f"the homemade beehive is built from boards, copper nails, honeycomb and a queen bee ({hive_bp['cost']})")
    hive_row = data("data/items/structures.json")["structures"]["wooden_beehive"]["beehive"]
    check("R-FOOD-ONE-HONEY", float(hive_row["honey_every_h"]) == 24.0 and int(hive_row.get("honey_per_batch", 1)) == 1, "a beehive makes 1 Honey a game day before the garden bonus")


def names_and_storage():
    items = data("data/items/items.json")["items"]
    check("R-NAME-FIBRE-BACKPACK", any(it["name"] == "Fiber - Backpack" for it in items.values()), "an item is named Fiber - Backpack")
    pieces = data("data/items/structures.json")
    chests = {}

    def walk(x, key=""):
        if isinstance(x, dict):
            if "chest" in key and isinstance(x.get("slots"), int):
                chests[key] = x["slots"]
            for k, v in x.items():
                walk(v, k)

    walk(pieces)
    check("R-STORE", len(chests) >= 4, f"the chests are found ({len(chests)})")
    for cid, slots in chests.items():
        check("R-STORE", slots % 6 == 0, f"{cid} holds whole rows of 6 ({slots} slots)")


def hit_felt():
    """R-COMBAT-HIT-FELT: big animals knock down, medium ones stagger back, a safe moment after, and the hurt sound is not quiet."""
    k = data("data/animals/knock.json")
    size = {sp: s for s, kinds in k["kinds"].items() for sp in kinds}
    rows = k["sizes"]
    check("R-COMBAT-HIT-FELT", all(size.get(sp) == "big" for sp in ("moose", "elk", "bear", "boar")) and rows["big"]["down_s"] > 0 and rows["big"]["push_m"] > 0, "a moose, elk, bear or boar pushes back and knocks down")
    check("R-COMBAT-HIT-FELT", all(size.get(sp) == "medium" for sp in ("wolves", "lynx")) and rows["medium"]["push_m"] > 0 and rows["medium"]["down_s"] == 0, "wolves and a lynx stagger the player back, no knockdown")
    check("R-COMBAT-HIT-FELT", float(k["safe_s"]) >= 2.0, f"a safe moment after a knockdown (safe_s {k['safe_s']})")
    slots = data("data/sound/batch3_slots.json")
    check("R-COMBAT-HIT-FELT", float(slots.get("slots", slots)["player_hurt"].get("play_db", 0.0)) >= 0.0, "the hurt sound is not played under its file")


def dodge():
    """R-COMBAT-DODGE: Ctrl with a direction dodges about 2 m, slower than a run, with a cool-down and an effort on the heart."""
    d = data("data/items/exertion.json")["dodge"]
    check("R-COMBAT-DODGE", 1.5 <= float(d["distance_m"]) <= 2.5 and float(d["distance_m"]) / float(d["time_s"]) < 9.0, f"a {d['distance_m']} m step in {d['time_s']} s, under the run's 9 m/s")
    check("R-COMBAT-DODGE", float(d["cooldown_s"]) >= 0.5 and float(d["effort"]) >= 1.0, "a cool-down, and each dodge works the heart")
    keys = (ROOT / "src/client/key_bindings.gd").read_text(encoding="utf-8")
    check("R-COMBAT-DODGE", '["down", "Dodge' in keys and "KEY_CTRL" in keys.split('["down",')[1].split("]")[0], "the dodge is on Ctrl, the key settings' down row")
    goals = data("data/items/starter_goals.json")["goals"]
    check("R-COMBAT-DODGE", any(g.get("check", {}).get("event") == "dodge" for g in goals), "a goal teaches the dodge")


def sword():
    """R-COMBAT-SWORD: left click swings a sword's chain (right to left, left to right, stab); right click blocks; a block just in time may parry."""
    held = (ROOT / "src/client/held_item.gd").read_text(encoding="utf-8")
    check("R-COMBAT-SWORD", 'const COMBO_CLIPS := ["swing_fp", "swing_fp_back", "jab"]' in held, "the chain is right to left, left to right, then the stab")
    check("R-COMBAT-SWORD", "Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)" in held.split("var sword_guard: bool =")[1].split("\n")[0], "right click held with a sword blocks")
    server = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    window = int(server.split("const PARRY_WINDOW_MS := ")[1].split()[0])
    check("R-COMBAT-SWORD", 100 <= window <= 600, f"a small parry window ({window} ms)")


def godot_guards():
    rulings = (ROOT / "docs/RULINGS.md").read_text(encoding="utf-8")
    for key, tests in GODOT.items():
        check(key, f"**{key}**" in rulings, f"{key} is a live ruling")
        for t in tests:
            check(key, (ROOT / f"src/worldgen/tools/{t}.gd").is_file() or (ROOT / f"tools/{t}.gd").is_file(), f"guarded by {t}")


def e_prompts():
    """R-HUD-PROMPTS: every E action the client offers (an interactable's {"tap": ...}) carries a "prompt", and a written prompt names its key (E,
    or F for the F-key actions); a tap that only tells the player what to do instead (show_notice) is not an E action."""
    files = [p for p in list((ROOT / "src").rglob("*.gd")) + list((ROOT / "scenes").rglob("*.gd")) if "worldgen/tools" not in p.as_posix()]
    taps = 0
    for path in files:
        for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            for m in re.finditer(r'\{[^{}]*"tap"\s*:', line):
                taps += 1
                seg = line[m.start():]
                where = f"{path.relative_to(ROOT).as_posix()}:{n}"
                if '"prompt"' not in seg:
                    check("R-HUD-PROMPTS", False, f"{where}: an E action with no prompt")
                    continue
                text = re.search(r'"prompt"\s*:\s*(?:\(\s*)?"((?:[^"\\]|\\.)*)"', seg)
                if text and "show_notice" not in seg and not re.search(r"\b[EF]\b", text.group(1)):
                    check("R-HUD-PROMPTS", False, f"{where}: the prompt \"{text.group(1)}\" does not say which key")
    check("R-HUD-PROMPTS", taps >= 20, f"the E actions were found ({taps})")


def witness_glow():
    """R-FLORA-WITNESS-GLOW: only the violet veins of the witness tree's leaves glow; the canopy does not, and the tree sends no light."""
    rows = data("data/tables/flora.json")
    rows = rows.get("species", rows.get("entries")) if isinstance(rows, dict) else rows
    tree = next(e for e in rows if e.get("name") == "witness_tree")
    check("R-FLORA-WITNESS-GLOW", tree.get("leaf_glow") is True, "the witness tree's leaves glow at night (leaf_glow)")
    check("R-FLORA-WITNESS-GLOW", "glow" not in tree and "glow_energy" not in tree, "the witness tree sends no light of its own (no glow colour or energy: a light in the crown lit the whole canopy violet)")
    src = (ROOT / "src/flora/flora_view.gd").read_text(encoding="utf-8")
    foliage = src[src.index("const FOLIAGE_SHADER"):src.index("const BARK_SHADER")]
    emission = re.findall(r"^\s*EMISSION = (.+);", foliage, re.M)
    check("R-FLORA-WITNESS-GLOW", len(emission) == 1 and "* vein_mask" in emission[0] and "glow_energy" in emission[0], f"the leaf glow is masked to the veins (EMISSION = {emission})")
    check("R-FLORA-WITNESS-GLOW", re.search(r"uniform float glow_energy = 0\.0;", foliage), "every other species has no leaf glow (glow_energy 0 unless set)")
    check("R-FLORA-WITNESS-GLOW", 'set_shader_parameter("veins", _load_texture("res://assets/trees/leaf_witness_veins.png"))' in src, "the witness leaves get their vein mask")
    night = float(re.search(r"^const WITNESS_GLOW_NIGHT := ([0-9.]+)", src, re.M).group(1))
    day = float(re.search(r"^const WITNESS_GLOW_DAY := ([0-9.]+)", src, re.M).group(1))
    check("R-FLORA-WITNESS-GLOW", 0.0 < day <= 0.1 * night, f"the veins are barely seen by day ({day}) and glow at night ({night})")
    check("R-FLORA-WITNESS-GLOW", "set_shader_parameter(\"glow_energy\", lerpf(WITNESS_GLOW_NIGHT, WITNESS_GLOW_DAY" in src, "the vein glow follows the daylight")
    check("R-FLORA-WITNESS-GLOW", re.search(r"^\s*float vein_mask = texture\(veins, UV\)\.r;", foliage, re.M) and "uniform sampler2D veins : hint_default_black" in foliage,
          "the mask is the painted vein texture, black (no glow) where none is set")
    # 26 Nov 2026 "witness tree looks great" on the pass 5 picture: keep that look (colours and the vein mask's lit share).
    for want in ('set_shader_parameter("glow", Color(0.6, 0.04, 1.0))', 'set_shader_parameter("glow_core", Color(0.92, 0.78, 1.0))', 'set_shader_parameter("core_boost", 1.6)'):
        check("R-FLORA-WITNESS-GLOW", want in src, f"the approved witness night look is kept ({want})")
    try:
        from PIL import Image
        px = Image.open(ROOT / "assets/trees/leaf_witness_veins.png").convert("L").tobytes()
        lit = sum(1 for v in px if v >= 120) / len(px)
        check("R-FLORA-WITNESS-GLOW", 0.05 <= lit <= 0.075, f"the vein mask's lit share stays near the approved 0.063 ({lit:.3f})")
    except ImportError:
        pass
    for f in ("leaf_witness_veins.png", "leaf_witness_veins.png.import"):
        check("R-FLORA-WITNESS-GLOW", (ROOT / "assets/trees" / f).is_file() and (ROOT / "assets/trees" / f).stat().st_size > 1000 if f.endswith(".png") else (ROOT / "assets/trees" / f).is_file(), f"the witness leaf's vein mask is there ({f})")


def stealth():
    sen = data("data/animals/animals.json")["senses"]
    crouch, lie = float(sen["crouch_factor"]), float(sen["lie_factor"])
    check("R-PLAYER-CRAWL", 0.0 < lie < crouch <= 0.5, f"crouching ({crouch}) and crawling ({lie}) drastically cut how far animals sense you, crawling most")
    check("R-PLAYER-CRAWL", float(sen["brush_crawl_share"]) <= float(sen["brush_crouch_share"]) < 1.0, "crawling through brush is no louder than crouching, both quieter than walking")
    check("R-PLAYER-CRAWL", float(sen["lie_eye_m"]) < float(sen["low_eye_m"]) < 1.6, "a crawler is looked for lower than a croucher, a croucher lower than a stander")
    stance = (ROOT / "src/client/stance.gd").read_text(encoding="utf-8")
    check("R-PLAYER-CRAWL", re.search(r"^const SPEED := \[1\.0, [0-9.]+, 0\.0, CRAWL_MPS / 3\.2\]", stance, re.M), "lying off a bed moves (the crawl), sitting does not")


def stealth_skill():
    """R-SKILL-STEALTH: an open Stealth skill practised by sneaking; higher Stealth makes crouching, crawling and hearing work better;
    a calm animal sees only within its view and not through cover (server_animals._seen_share)."""
    sk = data("data/items/skills.json")
    row = sk["skills"]["stealth"]
    check("R-SKILL-STEALTH", not row.get("needs") and sk["actions"]["sneak"]["skill"] == "stealth", "Stealth is open at 1 and the sneak action practises it")
    sen = data("data/animals/animals.json")["senses"]
    check("R-SKILL-STEALTH", float(sen["stealth_crouch_factor"]) < float(sen["crouch_factor"]) and float(sen["stealth_lie_factor"]) < float(sen["lie_factor"]),
          "at Stealth 100 crouching and crawling are sensed from nearer than at 1")
    check("R-SKILL-STEALTH", 0.0 < float(sen["stealth_quiet"]) < 1.0 and 0.0 < float(sen["stealth_close_share"]) < 1.0, "higher Stealth is quieter and gets closer")
    check("R-SKILL-STEALTH", float(sen["view_deg"]) < 360.0 and float(sen["trunk_m"]) > 0.0 and float(sen["hide_reach_m"]) > 0.0,
          "an animal must look toward you, and trunks and rocks near you hide you")
    src = (ROOT / "src/stream/server_animals.gd").read_text(encoding="utf-8")
    check("R-SKILL-STEALTH", "_sneak_check(a, def_s" in src and "sneak_xp.call(pi)" in src, "sneaking near something that would have noticed you is practice")


def eyes_light():
    """R-ANIMAL-EYES-LIGHT: every animal kind has day, dusk and night eyes (senses.eyes), some better by day and some by night; a carried torch
    makes a player very visible at night (server_animals.eyes_in_light)."""
    a = data("data/animals/animals.json")
    eyes = a["senses"]["eyes"]
    kinds = eyes["kinds"]
    missing = [sp for sp in a["species"] if sp != "goblin" and eyes["species"].get(sp) not in kinds]
    check("R-ANIMAL-EYES-LIGHT", not missing, f"every animal kind has its day and night eyes (missing: {missing})")
    check("R-ANIMAL-EYES-LIGHT", all(0.0 < float(k[p]) <= 1.0 for k in kinds.values() for p in ("day", "dusk", "night")), "each kind's eyes are 0 to 1 by day, dusk and night")
    check("R-ANIMAL-EYES-LIGHT", any(float(k["night"]) > float(k["day"]) for k in kinds.values()) and any(float(k["night"]) < float(k["day"]) for k in kinds.values()),
          "some kinds see better by night and some better by day")
    check("R-ANIMAL-EYES-LIGHT", float(eyes["carried_light"]["night"]) > 1.0, "at night a torch bearer is seen from farther than by day")
    src = (ROOT / "src/stream/server_animals.gd").read_text(encoding="utf-8")
    check("R-ANIMAL-EYES-LIGHT", "return sight * eyes_in_light(" in src and "_lit = player_lit.call()" in src, "the eyes and the torch are read where an animal looks")


def dead_names():
    """R-HUNT-DEAD-NAME: every animal kind has a name for its body ("Dead " + name, carcass_look.gd dead_name), so none falls back to "Dead animal"
    or a bare "Carcass"; the duck's flock name ("Ducks") has its one-animal name."""
    species = data("data/animals/animals.json")["species"]
    for sid, row in species.items():
        one = str(row.get("one", row.get("name", "")))
        check("R-HUNT-DEAD-NAME", one != "" and "carcass" not in one.lower(), f"{sid} has a name for its body ({one!r})")
    check("R-HUNT-DEAD-NAME", species["duck"].get("one") == "Duck", "a dead duck is one duck, not \"Dead ducks\"")
    check("R-HUNT-DEAD-NAME", len(species) >= 40, f"the species were read ({len(species)})")


def seen_far():
    """R-ANIMAL-SEEN-FAR: big game (deer, elk, moose, bears, boar, pronghorn, horses) is sent out to 200 m, every other kind to 120 m."""
    cfg = data("data/animals/animals.json")
    check("R-ANIMAL-SEEN-FAR", float(cfg["big_game_send_m"]) == 200.0, f"big game is sent out to {cfg['big_game_send_m']} m (\"Let's try 200 m.\")")
    check("R-ANIMAL-SEEN-FAR", float(cfg["send_radius_m"]) == 120.0, f"every other kind to {cfg['send_radius_m']} m")
    want = {"deer", "elk", "moose", "bear", "black_bear", "boar", "pronghorn", "horse"}
    check("R-ANIMAL-SEEN-FAR", set(cfg["big_game"]) == want, f"the big game kinds are {sorted(cfg['big_game'])}")
    check("R-ANIMAL-SEEN-FAR", all(k in cfg["species"] for k in cfg["big_game"]), "every big game kind is a species")


def run_feet():
    """R-MOVE-RUN-STRIDE: the run clip plays at pace / its toes' own 8.6 m/s (about 3.7 steps a second at 9 m/s), and the footsteps take its 2.45 m step."""
    drv = (ROOT / "src/client/character/avatar_driver.gd").read_text(encoding="utf-8")
    m = re.search(r"^const RUN_CLIP_PACE := ([0-9.]+)", drv, re.M)
    check("R-MOVE-RUN-STRIDE", m is not None and float(m.group(1)) > 8.0, f"the run clip's own pace is its toes' speed ({m.group(1) if m else 'missing'} m/s), so long slow strides")
    check("R-MOVE-RUN-STRIDE", "return clampf(pace / RUN_CLIP_PACE, 0.55, 1.6)" in drv, "the run clip plays at pace / its own pace")
    for rel in ("scenes/terrain_client/terrain_client.gd", "src/client/player_view.gd"):
        m = re.search(r"^const STEP_M := \[([0-9.]+), ([0-9.]+)\]", (ROOT / rel).read_text(encoding="utf-8"), re.M)
        check("R-MOVE-RUN-STRIDE", m is not None and abs(float(m.group(2)) - 2.45) < 0.05, f"{rel} run footstep is the clip's 2.45 m step ({m.group(2) if m else 'missing'})")


def campfire_both():
    recipes = data("data/items/recipes.json")["recipes"]
    bps = data("data/items/blueprints.json")["blueprints"]
    items = data("data/items/items.json")["items"]
    by_hand = [rid for rid, r in recipes.items() if not r.get("retired") and r.get("gives", [None])[0] == "campfire_kit" and not r.get("station")]
    check("R-CRAFT-MAKING", by_hand, "the Campfire is crafted by hand in the pack (a live recipe with no station gives it)")
    hammer = [b for b in bps.values() if not b.get("retired") and b.get("known", True) and b.get("lays") == "campfire_kit"]
    check("R-CRAFT-MAKING", len(hammer) == 1 and int(hammer[0].get("hammer", 1)) == 1, "the Campfire is also a known hammer blueprint any hammer builds")
    check("R-CRAFT-MAKING", "kit" not in items["campfire_kit"]["name"].lower(), "the Campfire's name never says kit")
    traps = ["snare", "bird_trap", "fish_trap", "good_fish_trap", "quality_fish_trap", "pit_cover", "pit_large", "pit_huge", "pit_spiked", "pit_spiked_large", "pit_spiked_huge", "rope_net"]
    check("R-CRAFT-TRAPS-WORKBENCH", all(str(recipes.get(t, {}).get("station", "")) == "workbench" for t in traps), "every trap (snare, stick trap, fish trap, the pit traps, rope net) is made at the workbench, none by hand")
    twine_ways = sorted((int(r["number"]), r["needs"][0][0]) for r in recipes.values() if not r.get("retired") and r.get("gives", [None])[0] == "twine")
    check("R-CRAFT-AUTO-PARTS", bool(twine_ways) and twine_ways[0][1] == "plant_fibre", f"twine made on the way comes from fibre first: the fibre recipe has the lowest number ({twine_ways})")
    planner = (ROOT / "src/shared/craft_planner.gd").read_text(encoding="utf-8")
    check("R-CRAFT-AUTO-PARTS", "break   # the first way the stock affords is the one used" in planner and "Choose how to make" not in planner, "a chain with two ways to make a part uses the first in recipe order instead of asking")
    pot_bp = bps["campfire_pot"]
    pot = recipes["copper_pot"]
    check("R-FOOD-CAMPFIRE-POT-COPPER", sorted(map(tuple, pot_bp["cost"])) == [("copper_pot", 1), ("stick", 3)], "the Campfire pot on the hammer menu costs a Copper - Pot and 3 sticks")
    check("R-FOOD-CAMPFIRE-POT-COPPER", pot.get("known") and not pot.get("retired") and not pot.get("locked") and pot.get("station") == "forge" and [n[0] for n in pot["needs"]] == ["copper_ingot"], "the Copper - Pot is made from copper ingots at any smithy (station forge, level 1)")


def iron_look():
    """R-ITEM-IRON-LOOK: worn iron and mail are matt drab grey (little metallic, rough); steel stays shiny metal."""
    src = (ROOT / "src/client/worn_look.gd").read_text(encoding="utf-8")
    looks = {k: [float(x) for x in v.split(",")] for k, v in re.findall(r'"(\w+)": \[([0-9., ]+)\]', src)}
    check("R-ITEM-IRON-LOOK", '["iron", "iron"]' in src and '["mail", "iron"]' in src and '["steel", "metal"]' in src, "worn iron and mail use the iron look, steel the metal look")
    check("R-ITEM-IRON-LOOK", looks["iron"][2] >= 0.6 and looks["iron"][4] <= 0.4, f"the iron look is matt (roughness {looks['iron'][2]}, metallic {looks['iron'][4]})")
    check("R-ITEM-IRON-LOOK", looks["metal"][4] >= 0.6, f"steel's look is shiny metal (metallic {looks['metal'][4]})")


def softwood_hills():
    """R-FLORA-SOFTWOOD-HILLS: softwood mingles with the hardwoods on fertile flat land and holds the slopes, ridges and hills; pine to the
    sunny side, spruce and fir to the shaded side."""
    src = (ROOT / "src/worldgen/runtime/flora_placer.gd").read_text(encoding="utf-8")
    num = lambda name: float(re.search(r"^const " + name + r" := ([0-9.]+)", src, re.M).group(1))
    check("R-FLORA-SOFTWOOD-HILLS", 0.05 <= num("SOFT_FLAT") <= 0.3 and num("SOFT_HILL") >= 0.75, f"softwood share {num('SOFT_FLAT')} on the flat, {num('SOFT_HILL')} on hill ground")
    check("R-FLORA-SOFTWOOD-HILLS", num("SOFT_TALL_TO") >= 0.4, f"softwoods keep full height to slope {num('SOFT_TALL_TO')} (about 22 degrees or more)")
    rows = {e["name"]: e for e in data("data/tables/flora.json")["entries"]}
    check("R-FLORA-SOFTWOOD-HILLS", float(rows["scots_pine"]["sun_aspect"]) > 0 and float(rows["spruce"]["sun_aspect"]) < 0 and float(rows["balsam_fir"]["sun_aspect"]) < 0, "pine leans to the sunny side, spruce and fir to the shaded side")


def roof_cover_down():
    """R-BUILD-ROOF-COVER-DOWN: a roof keeps the rain off everything straight under it, however far down."""
    src = (ROOT / "src/shared/cover.gd").read_text(encoding="utf-8")
    floor = float(re.search(r"^const ROOF_FLOOR_Y := (-?[0-9.e]+)", src, re.M).group(1))
    structures = (ROOT / "data/items/structures.json").read_text(encoding="utf-8")
    check("R-BUILD-ROOF-COVER-DOWN", floor <= -100000.0 and "ROOF_FLOOR_Y, base.y" in src and '"cover_below_m"' not in structures, f"roof cover reaches all the way down (floor {floor})")


def blueprint_order():
    """R-BUILD-BLUEPRINT-ORDER: blueprints snap to blueprints; a hammer hit on one whose base is still a blueprint builds nothing."""
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    rows = src[src.find("func _foundation_rows"):src.find("func _ground_under")]
    repair = src[src.find("func _repair_struct"):src.find("func _repair_struct") + 2000]
    ghost = (ROOT / "src/client/held_item.gd").read_text(encoding="utf-8")
    ghost = ghost[ghost.find("func _update_blueprint"):ghost.find("func _update_blueprint") + 6000]
    check("R-BUILD-BLUEPRINT-ORDER", '"site"' not in rows and "_site_waits_on_base(it)" in repair and "_inv.site_on_ray(" in ghost, "sites snap to sites (_foundation_rows keeps them), the ghost's aim meets a blueprint, and the hammer waits on the base")


def stair_top():
    """R-BUILD-STAIR-TOP: snap tries a flight's top end on the landing above before the floor grid under its foot."""
    src = (ROOT / "src/shared/placement_rules.gd").read_text(encoding="utf-8")
    snap = src[src.find("static func snap("):src.find("static func ceiling_beside")]
    keeps = src[src.find("static func keeps_off("):src.find("static func _in_line(")]
    check("R-BUILD-STAIR-TOP", "stair_top_spot(" in snap and snap.find("stair_top_spot(") < snap.find("floor_grid_spot(") and '_parallel(yaw_deg + 90.0, other_yaw)' in keeps, "stairs snap their top end first, and a wall never blocks a flight")


def snap_toggle():
    """R-BUILD-SNAP-TOGGLE: a snap-off key, and the server snaps the same way the ghost did."""
    keys = (ROOT / "src/client/key_bindings.gd").read_text(encoding="utf-8")
    server = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-BUILD-SNAP-TOGGLE", '["snap_toggle",' in keys and "PlacementRules.FREE_PLACE_FLAG" in server and "clampi(lift_steps, 0, 1), free)" in server, "snap toggle key and the server's free snap")


def saved_plans():
    """R-BUILD-SAVED-PLANS: a saved plan sets down blueprint sites without the materials, and its far pieces are in reach."""
    held = (ROOT / "src/client/held_item.gd").read_text(encoding="utf-8")
    server = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-BUILD-SAVED-PLANS", "blueprints.can_afford(" not in held and "PlacementRules.PLAN_PLACE_FLAG" in held and "PlacementRules.place_reach_of(" in server, "a plan places as sites without the materials, far pieces in reach")
    check("R-BUILD-SAVED-PLANS", "_plan_batch_id(_items[other]) == batch" in server and "PlacementRules.PLAN_FIRST_FLAG" in held, "Remove blueprints takes the aimed plan only (plan batch; the first piece starts one)")
    check("R-BUILD-SAVED-PLANS", '_plan_queue.filter(func(piece): return not piece.has("yaw_f")) + pipes' in held, "a plan's pipes go after its pieces, so the first piece sent carries PLAN_FIRST_FLAG (a pipe-first plan joined the plan before it)")


def blueprint_reach():
    """R-BUILD-BLUEPRINT-REACH: a blueprint is placed without the hand reach; filling it keeps the hand reach."""
    rules = (ROOT / "src/shared/placement_rules.gd").read_text(encoding="utf-8")
    server = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    held = (ROOT / "src/client/held_item.gd").read_text(encoding="utf-8")
    check("R-BUILD-BLUEPRINT-REACH", "static func place_reach_of(" in rules and "PlacementRules.place_reach_of(not blueprint.is_empty(), from_plan" in server, "placing a blueprint uses the blueprint reach, not the hand reach")
    own = [(ROOT / ("src/stream/server_%s.gd" % k)).read_text(encoding="utf-8") for k in ("rafts", "mines", "bridges")]
    check("R-BUILD-BLUEPRINT-REACH", all("PlacementRules.place_reach_of(not blueprint.is_empty(), from_plan" in t for t in own) and "blueprint, from_plan)" in server and "place_reach_of(_blueprinting(), false, PLACE_REACH_M)" in held and "BLUEPRINT_REACH_M - 1.0 if _blueprinting() else BOAT_AIM_M" in held and "if is_nan(here) and _blueprinting():" in held, "rafts, mine shafts and bridges place a blueprint (and a plan's piece) from the blueprint reach too, and their ghosts aim that far")
    check("R-BUILD-BLUEPRINT-REACH", "BLUEPRINT_REACH_M if _blueprinting()" in held, "the ghost aims as far as a blueprint may go")
    check("R-BUILD-BLUEPRINT-REACH", "_site_reach_m(" in server and "the hammer cannot put materials in from 25 m" in (ROOT / "src/worldgen/tools/test_blueprint_kinds.gd").read_text(encoding="utf-8"), "materials go in only by a hammer hit within the hand reach (test_blueprint_kinds)")


def snap_all():
    """R-BUILD-SNAP-ALL: every building piece snaps to every other (slices 1 to 3)."""
    rules = (ROOT / "src/shared/placement_rules.gd").read_text(encoding="utf-8")
    check("R-BUILD-SNAP-ALL", "static func ceiling_on_pieces(" in rules and "static func wall_on_pieces(" in rules and 'piece_kind == "wall" and other == PILLAR_KIND' in rules, "ceilings and walls snap on other pieces, a wall end to a pillar (slice 1)")
    check("R-BUILD-SNAP-ALL", 'ceiling_on_pieces(cfg, def, spot, rows, gables) if piece_kind == "floor" else wall_on_pieces(cfg, def, spot, rows, gables)' in rules, "snap() offers the slice 1 joins")
    check("R-BUILD-SNAP-ALL", all(f"static func {name}(" in rules for name in ("foundation_under", "ladder_spot", "pillar_on_tops")), "a foundation under a piece, ladders on faces and edges, pillars on wall tops and beam ends (slices 2 and 3)")


def tier_materials():
    """R-BUILD-TIER-MATERIALS (B4, Dave 15 Dec 2026): each tier above Refined takes its own nails; no iron bands or wooden pins in its walls."""
    rows = data("data/items/blueprints.json")["blueprints"]
    nails = {"Sturdy": "copper_nails", "Superior": "bronze_nails", "Engineered": "nails"}
    keys = {"copper_nails", "bronze_nails", "nails", "steel_nails"}
    for row in rows.values():
        tier = row.get("name", "").split(" - ")[0]
        if row.get("retired") or tier not in ("Sturdy", "Superior", "Engineered", "Fortified") or "Door" in row.get("name", "").split(" - ")[-1]:
            continue
        used = {c[0] for c in row["cost"]}
        if tier in nails:
            check("R-BUILD-TIER-MATERIALS", not (used & keys - {nails[tier]}), f"{row['name']}: nails are {nails[tier]} only ({sorted(used & keys)})")
        check("R-BUILD-TIER-MATERIALS", not used & {"iron_band", "wooden_pin"}, f"{row['name']}: no iron bands or wooden pins ({sorted(used)})")
    wall = {c[0] for c in rows["engineered_wall"]["cost"]}
    check("R-BUILD-TIER-MATERIALS", {"lumber", "hardwood_board", "nails", "iron_ingot"} <= wall and {"lumber", "iron_ingot", "concrete"} <= {c[0] for c in rows["fortified_wall"]["cost"]}, "Engineered wall: planks, hardwood boards, iron nails, iron ingots; Fortified wall: planks, iron ingots, concrete")


def plant_no_limit():
    """R-FARM-PLANT-NO-LIMIT: no limit on how many plants a player plants; only the item-number ceiling, far above any play."""
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    ceiling = int(re.search(r"^const PLANTED_SLOTS_MAX := (\d+)", src, re.M).group(1))
    body = src[src.find("func _sapling_refusal"):src.find("func _plant_sapling")]
    check("R-FARM-PLANT-NO-LIMIT", ceiling >= 4096 and "SAPLINGS_PER_CHUNK" not in body and "Too many young plants" not in src, f"player planting has no cap (item-number ceiling {ceiling} a chunk)")


def pile_heap():
    """R-ITEM-PILE-HEAP: every pile is a heap (PileRules.is_cone true for any pile row but the special stacks); a heap row needs only colour and
    handful (the weight from weights.json, a default density when the row sets none)."""
    rules = (ROOT / "src/shared/pile_rules.gd").read_text(encoding="utf-8")
    special = re.search(r'^const SPECIAL_SHAPES := \[([^\]]*)\]', rules, re.M)
    shapes = sorted(x.strip().strip('"') for x in special.group(1).split(",")) if special else None
    check("R-ITEM-PILE-HEAP", shapes == ["boards", "logs"], f"only logs and boards keep their own pile look (SPECIAL_SHAPES {shapes})")
    check("R-ITEM-PILE-HEAP", 'not (str(pile.get("shape", "")) in SPECIAL_SHAPES)' in rules, "PileRules.is_cone is true for every pile row but the special stacks")
    dens = re.search(r'^const DEFAULT_DENSITY_KG_M3 := ([0-9.]+)', rules, re.M)
    check("R-ITEM-PILE-HEAP", dens is not None and float(dens.group(1)) > 0.0, f"a heap row with no density has a default (the 700 kg/m3 value is a thread pick, not checked) ({dens.group(1) if dens else 'missing'})")
    bad = []
    for rel in ("data/items/items.json", "data/items/gathered.json"):
        def walk(o, at):
            if isinstance(o, dict):
                pile = o.get("pile")
                if isinstance(pile, dict) and str(pile.get("shape", "")) not in ("", "cone", "logs", "boards"):
                    bad.append(f"{at} shape {pile.get('shape')}")
                elif isinstance(pile, dict) and str(pile.get("shape", "")) in ("", "cone") and not ("color" in pile and "handful" in pile):
                    bad.append(f"{at} has no colour or handful")
                for k, v in o.items():
                    walk(v, f"{at}/{k}")
            elif isinstance(o, list):
                for n, v in enumerate(o):
                    walk(v, f"{at}/{n}")
        walk(data(rel), rel)
    check("R-ITEM-PILE-HEAP", not bad, f"every pile row is a heap with a colour and a handful, or a log or board stack ({bad[:3]})")


def rocks_at_rest():
    """R-RES-BOULDER-PHYSICS: rocks are laid where they have long since settled, so no loose rock lies on ground steeper than loose rock
    rests on (about 35 degrees, rise 0.7 a metre); steeper ground takes only crags (bedrock)."""
    fields = data("data/items/boulders.json")["rock_fields"]
    check("R-RES-BOULDER-PHYSICS", float(fields["steepest"]) <= 0.71 and float(fields["scree_flat_max"]) <= 0.71, f"loose rock only on ground of rise 0.7 or less (steepest {fields['steepest']}, scree_flat_max {fields['scree_flat_max']})")


def no_gps():
    # the gone file's path is built from parts: merge_check reads a whole path as a use
    net = (ROOT / "src/stream/terrain_net.gd").read_text(encoding="utf-8")
    client = (ROOT / "scenes/terrain_client/terrain_client.gd").read_text(encoding="utf-8")
    check("R-MAP-NO-GPS", not (ROOT / "src/client" / ("map_" + "pointer.gd")).exists() and "map_pointer" not in client, "no HUD pointer to a map mark")
    check("R-MAP-NO-GPS", "PIN_POINT" not in net and "pointed" not in net[net.find("func map_pins"):net.find("func map_pins") + 200], "the server sends no pick to point to")


def map_every_rock():
    """R-MAP-LOOK: every rock a player has started goes on the Map, whatever it is (Dave 2 Jan 2027), not only ore rocks."""
    items = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    near = items[items.find("func map_marks_near"):items.find("func map_marks_near") + 1500]
    check("R-MAP-LOOK", "_map_rock_label(kind)" in near and "MAP_ORE_LABELS" not in items, "map_marks_near marks every started rock, not only a list of ores")


def bark_share():
    """R-MAP-BARK-SHARE: maps are shared only on a Bark map (a fixed square drawn on one Bark), never by clan; a read map is its own page."""
    cfg = data("data/map.json")
    clans = (ROOT / "src/stream/server_clans.gd").read_text(encoding="utf-8")
    smap = (ROOT / "src/stream/server_map.gd").read_text(encoding="utf-8")
    check("R-MAP-BARK-SHARE", float(cfg["bark_map_m"]) > 0 and int(cfg["pages_max"]) > 0 and "bark_map" in data("data/items/items.json")["items"], "a fixed Bark map square, a page limit and the Bark map item")
    check("R-MAP-BARK-SHARE", "server_map" not in clans and "map_knowledge" not in clans and "func merge_into" in smap, "no clan map sharing; a page merges only when its reader asks")


def all_rocks_break():
    """R-RES-ALL-ROCKS-BREAK: every rock a player can strike breaks: a blow on a chunk of a mountain rock's broken rock names its rock and
    chunk (held_item -> rock_struck), the server breaks that chunk like a boulder and keeps what is left of it in the save, and a worked-out
    bare rock patch says why it gave nothing."""
    held = (ROOT / "src/client/held_item.gd").read_text(encoding="utf-8")
    view = (ROOT / "src/client/inventory_view.gd").read_text(encoding="utf-8")
    srv = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    skirt = (ROOT / "src/shared/rock_skirt.gd").read_text(encoding="utf-8")
    check("R-RES-ALL-ROCKS-BREAK", "_inv.rock_struck(hit)" in held and "Vector3(float(int(rock[1]) + 1), 0.0, 0.0)" in held, "a blow on a rock sends the chunk it struck (held_item._strike)")
    check("R-RES-ALL-ROCKS-BREAK", 'chunk.set_meta("chunk", n)' in view and 'body.set_meta("rock_id", id)' in view and "RockSkirt.layout(" in view, "every chunk of a skirt is solid and names its rock and chunk, laid out by the shared RockSkirt")
    check("R-RES-ALL-ROCKS-BREAK", "func _hit_boulder(peer: int, inv, id: int, held_slot: int, chunk: int = -1)" in srv and "_chunk_worked(it, chunk" in srv, "the server breaks a struck chunk (server_items._hit_boulder)")
    check("R-RES-ALL-ROCKS-BREAK", '"skirts": _skirt_left.duplicate(true)' in srv and 'parsed.get("skirts", {})' in srv, "what is left of worked chunks is saved and loaded")
    check("R-RES-ROCKS-SHRINK", "float width = 0.015 + 0.06 * crack;" in view, "the crack lines keep their original width (Dave 12 Dec 2026: \"make the lines back to the original size\")")
    check("R-RES-ALL-ROCKS-BREAK", "_lay_foot_boulders(key, spot, radius" in srv and '"scatter": ckey, "boulder": row' in srv, "the foot band's boulder field is server rocks of their own (QA #77): they crack, shrink and stay put for every player")
    check("R-RES-ALL-ROCKS-BREAK", "func layout(variant: int)" in skirt and 'row["sv"] = RockSkirt.variant_for_key(key)' in srv, "a skirt's layout comes from its rock's key, the same after a restart")
    check("R-RES-ALL-ROCKS-BREAK", "worked out for now" in srv, "a worked-out bare rock patch says why it gave nothing (server_items._mine)")


def boulder_ore():
    """R-RES-BOULDER-ORE: plain rocks hold iron, copper and some tin (boulders.json trace_ore), tin least; copper and tin rocks richer than before."""
    cfg = data("data/items/boulders.json")
    share = cfg["trace_ore"]["share"]
    check("R-RES-BOULDER-ORE", float(share["iron"]) > 0.0 and float(share["copper"]) > 0.0 and 0.0 < float(share["tin"]) < min(float(share["iron"]), float(share["copper"])), f"plain rocks give iron, copper and some tin, tin least ({share})")
    check("R-RES-BOULDER-ORE", float(cfg["trace_ore"].get("field_x", 1.0)) >= 1.0, "the boulder fields are at least as rich as other rocks")
    check("R-RES-BOULDER-ORE", float(cfg["copper_rocks"]["grade_min"]) >= 0.35 and float(cfg["tin_rocks"]["grade_min"]) >= 0.2, "copper and tin rocks hold more ore than before 5 Dec 2026 (grade_min 0.2 and 0.15)")
    check("R-RES-BOULDER-ORE", "func _trace_ore(" in (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8"), "the server reads trace_ore (server_items._trace_ore)")


def lane_on_c():
    """R-TEAM-LANE-C-DRIVE: test tools default to C:\\DynastyLane and its own Godot, never to E: or the shared editor in GodotInstaller
    (Dave 26 Nov 2026: "only test from there"). Scans tools/ (top level) and art/playthrough/ (.sh .ps1 .py .gd .cmd, no extension).
    nightly_backup.py (its E: destination and its Godot default) is backup, not testing, and is left alone."""
    hits = []
    for f in sorted(list((ROOT / "tools").glob("*")) + list((ROOT / "art/playthrough").rglob("*"))):
        if not f.is_file() or f.suffix not in {".sh", ".ps1", ".py", ".gd", ".cmd", ""} or f.name in {"nightly_backup.py", "check_dave_rules.py"}:
            continue
        text = f.read_text(encoding="utf-8", errors="ignore")
        hits += [f"{f.relative_to(ROOT)}:{n}" for n, line in enumerate(text.splitlines(), 1) if re.search(r"\b[Ee]:[/\\]|(?<![\w.])/[Ee]/|GodotInstaller", line)]
    check("R-TEAM-LANE-C-DRIVE", not hits, "no test tool points at E: " + (str(hits[:5]) if hits else "(C:\\DynastyLane)"))


def lessons_block():
    """R-TEAM-LESSONS (Dave 18 Dec 2026): known mistakes block before merge. merge_check runs tools/check_lessons.py and fails on it,
    the Claude Code push hook runs it, and docs/ai-team/LESSONS.md lists the mistakes."""
    mc = (ROOT / "tools/merge_check.py").read_text(encoding="utf-8")
    hook = json.loads((ROOT / ".claude/settings.json").read_text(encoding="utf-8"))
    cmds = [h.get("command", "") for e in hook["hooks"]["PreToolUse"] for h in e.get("hooks", []) if "git push" in h.get("if", "")]
    check("R-TEAM-LESSONS", "tools/check_lessons.py" in mc and "WARNING: parse_scan" not in mc, "merge_check runs tools/check_lessons.py and blocks on it")
    check("R-TEAM-LESSONS", any("lessons_block.sh" in c for c in cmds), "the push hook in .claude/settings.json runs tools/hooks/lessons_block.sh")
    check("R-TEAM-LESSONS", (ROOT / "docs/ai-team/LESSONS.md").is_file(), "docs/ai-team/LESSONS.md lists the known mistakes")


def alligator():
    """R-ANIMAL-ALLIGATOR: Dave's alligator model never plays the dog walk ("ignore the dog walk its terrible"), drags its tail in every clip, crawls low with its legs bent out, and crawls slowly."""
    row = data("data/animals/models.json")["species"]["alligator"]
    clips = [c for look in [row] + row.get("variants", []) for v in look.get("clips", {}).values() for c in (v if isinstance(v, list) else [v])]
    check("R-ANIMAL-ALLIGATOR", "Walking" not in clips, f"no role plays the dog's Walking clip ({sorted(set(clips))})")
    check("R-ANIMAL-ALLIGATOR", len(row.get("tail_drag", [])) >= 2, f"the tail drags on the ground in every clip (tail_drag: {row.get('tail_drag')})")
    crawl = row.get("crawl", {})
    check("R-ANIMAL-ALLIGATOR", len(crawl.get("legs", [])) == 4 and "cat_walk" in crawl.get("clips", []), "the walk lets the body down with all four legs bent out (\"bend his legs more like a real alligator\")")
    walk = float(data("data/animals/animals.json")["species"]["alligator"]["walk_mps"])
    check("R-ANIMAL-ALLIGATOR", walk <= 0.5, f"it crawls at a real alligator's pace ({walk} m/s, \"slow down his walk\")")
    water = data("data/animals/animals.json")["species"]["alligator"].get("water", {})
    check("R-ANIMAL-ALLIGATOR", water.get("stays_in_water") is True and 0 < float(water.get("mouth_m", 0)) <= 500, f"it lives in a river a little way in from the sea and never leaves the water but to fight (mouth_m {water.get('mouth_m')}, stays_in_water {water.get('stays_in_water')}; Godot: test_swimmers.gd)")
    check("R-ANIMAL-ALLIGATOR", len(water.get("prey", [])) > 0 and float(water.get("town_keep_m", 0)) > 0, "it hunts the animals in its water, and none lives by the starter town")


def quiet_walk():
    """R-ANIMAL-QUIET-WALK: a walking horse, moose, deer or elk makes no step sound; a trotting or running one does. Most animals make none (26 Dec)."""
    species = data("data/animals/animals.json")["species"]
    for sp in ("horse", "moose", "deer", "elk"):
        row = species[sp]
        quiet = float(row.get("step_sound_min_mps", 0))
        trot = float(row["flee_mps"]) * float(row.get("trot_share", 0.5))
        check("R-ANIMAL-QUIET-WALK", float(row["walk_mps"]) + 1.0 < quiet < trot, f"a {sp}'s walk ({row['walk_mps']} m/s, drawn up to about 1 m/s more) is silent, its trot ({trot} m/s) heard (step_sound_min_mps {quiet})")
    client = (ROOT / "scenes/terrain_client/terrain_client.gd").read_text(encoding="utf-8")
    check("R-ANIMAL-QUIET-WALK", "AnimalViewScript.step_heard(kind, animal_view.last_step_mps)" in client, "the animal step sound asks step_heard before it plays")
    animals = data("data/animals/animals.json")
    view = (ROOT / "src/client/animal_view.gd").read_text(encoding="utf-8")
    check("R-ANIMAL-QUIET-WALK", float(animals.get("step_sound_default_mps", 0)) >= 50.0 and '_step_min.get(kind, _step_min.get("_default", 99.0))' in view, "an animal with no step_sound_min_mps row makes no step sound (Dave 26 Dec 2026: only their call)")
    loud = sorted(sp for sp, row in species.items() if isinstance(row, dict) and float(row.get("step_sound_min_mps", 99.0)) < 1.0)
    check("R-ANIMAL-QUIET-WALK", loud == ["goblin"] and 'if kind == "goblin_raider":' in view, f"only goblins (camp and roving) are heard stepping at a walk ({loud})")
    ride = (ROOT / "src/shared/ride_rules.gd").read_text(encoding="utf-8")
    for sp in ("horse", "donkey"):
        walk = re.search(r'"%s": \[([0-9.]+),' % sp, ride)
        check("R-ANIMAL-QUIET-WALK", walk is not None and float(species[sp].get("step_sound_min_mps", 0)) > float(walk.group(1)), f"a ridden {sp} at a walk is silent ({walk.group(1) if walk else 'missing'} m/s under step_sound_min_mps {species[sp].get('step_sound_min_mps')})")


def name_hide():
    """R-PLAYER-NAME-HIDE: another player's name tag is hidden while they crouch or crawl (not when asleep)."""
    code = (ROOT / "src/client/player_view.gd").read_text(encoding="utf-8")
    body = code[code.index("func _show_name("):code.index("\nfunc ", code.index("func _show_name(") + 1)]
    ok = "_show_name(b)" in code and all(t in body for t in ("StanceScript.CROUCH", "StanceScript.LIE", "ASLEEP", "label.visible"))
    check("R-PLAYER-NAME-HIDE", ok, "the name over a crouching or crawling player is hidden every frame, an asleep one's shown")


def hotbar_transfer():
    """R-CTRL-TRANSFER-HOTBAR: the Transfer key on a hotbar box moves its stack into the open container or station, by the player's binding."""
    code = (ROOT / "src/client/inventory_view.gd").read_text(encoding="utf-8")
    start = code.index('KeyBindings.matches(event, "transfer_item")')
    branch = code[start:code.index("return true", start)]
    check("R-CTRL-TRANSFER-HOTBAR", "hotbar_hover" in branch and "put_from_pack(key_slot(hotbar_hover))" in branch,
          "the Transfer key acts on the hovered hotbar box while a container is open")
    tip = code[code.index("func hotbar_tip("):code.index("\nfunc ", code.index("func hotbar_tip(") + 1)]
    check("R-CTRL-TRANSFER-HOTBAR", 'KeyBindings.label("transfer_item")' in tip,
          "a hotbar box's tip names the Transfer key from the player's bindings")


def inventory_worn():
    """R-HUD-INVENTORY-WORN: the inventory's You column has no character picture and a well for every worn position."""
    code = (ROOT / "src/client/ui/inventory/you_column.gd").read_text(encoding="utf-8")
    start = code.index("const GROUPS")
    groups = code[start:code.index("\n]\n", start)]
    missing = [p for p in data("data/items/clothing.json")["worn"] if f'"{p}"' not in groups]
    check("R-HUD-INVENTORY-WORN", not missing, f"every worn position has a well (missing: {missing})")
    check("R-HUD-INVENTORY-WORN", "SubViewport" not in code and "make_avatar" not in code, "no character picture in the inventory")


def dig_stones():
    """R-RES-DIG-STONES: every shovelful of soil, clay or gravel ground brings up at least one Stone, clay is not cut for it (R-CRAFT-CLAY-DIG), and loose stones lie everywhere."""
    dig = data("data/items/digging.json")
    grounds = {m: dig["yield"][m] for m in ("loam", "forest_humus", "silt", "alluvium", "stony_soil", "peat", "mud", "clay", "gravel")}   # gravel too (3 Dec 2026)
    grounds["default"] = dig["default"]
    short = [m for m, rows in grounds.items() if not any(r[0] == "stone" and int(r[1]) >= 1 for r in rows)]
    check("R-RES-DIG-STONES", not short, f"every soil and clay dig gives at least one stone (none in: {short})")
    clay = [r for r in dig["yield"]["clay"] if r[0] == "clay"]
    check("R-RES-DIG-STONES", clay and int(clay[0][1]) >= 2 and int(clay[0][2]) >= 4, f"clay ground still gives 2 to 4 clay ({clay})")
    scatter = data("data/items/drops.json")["ground_scatter"]   # 3 Dec 2026: "stones should really be spread out everywhere"
    check("R-RES-DIG-STONES", float(scatter["stones_flat"]) >= 3.5 and int(scatter["stones_max"]) >= 6, f"loose stones lie on flat ground everywhere, about 3 a 32 m cell (stones_flat {scatter['stones_flat']}, stones_max {scatter['stones_max']})")


def roofs():
    """R-BUILD-ROOF-65 and R-BUILD-ROOF-INSIDE-CORNER: every Roof 65 piece is the lower slope (26.6 degrees up from flat), and every tier with a Roof corner
    has a Roof 45 and a Roof 65 inside corner."""
    st = data("data/items/structures.json")["structures"]
    bp = data("data/items/blueprints.json")["blueprints"]
    roof = {k: v for k, v in st.items() if isinstance(v, dict) and v.get("piece_kind") in ("roof_panel", "roof_hip")}
    sixty_five = [k for k in roof if k.endswith("_65")]
    steep = [k for k in sixty_five if float(roof[k]["slope_deg"]) >= float(roof[k[:-3]]["slope_deg"])]
    check("R-BUILD-ROOF-65", len(sixty_five) >= 21 and not steep, f"every Roof 65 piece is lower than its Roof 45 ({len(sixty_five)} pieces; steeper: {steep})")
    check("R-BUILD-ROOF-65", all(abs(float(roof[k]["slope_deg"]) - 26.565) < 0.001 for k in sixty_five), "every Roof 65 piece rises 26.565 degrees from flat, exactly 1.0 m over its 2 m run (Dave 13 Dec 2026: 26.6 deg)")
    gables = {k: v for k, v in st.items() if isinstance(v, dict) and v.get("piece_kind") == "roof_gable"}
    check("R-BUILD-ROOF-65", all(abs(float(v["slope_deg"]) - (26.565 if "_65" in k else 45.0)) < 0.001 for k, v in gables.items()), "every Gable 65 (its old second-row shape too) is at 26.565 degrees")
    tiers = [k[: -len("_roof_corner")] for k in bp if k.endswith("_roof_corner")]
    missing = [f"{t}_roof_valley{s}" for t in tiers for s in ("", "_65") if not st.get(f"{t}_roof_valley{s}", {}).get("valley") or f"{t}_roof_valley{s}" not in bp]
    check("R-BUILD-ROOF-INSIDE-CORNER", len(tiers) == 7 and not missing, f"every tier with a Roof corner has both inside corners (missing: {missing})")


def wall_sizes():
    """R-BUILD-WALL-SIZES (PR 1: the small walls and the gables): every tier has a Wall 2x2 and a Wall 2x1 that copy the tier's wall, cost its area's share, and
    one gable for each slope (no second shape offered), 2.0 m for a Gable 45 and 1.0 m for a Gable 65."""
    st = data("data/items/structures.json")["structures"]
    bp = data("data/items/blueprints.json")["blueprints"]
    walls = {"thatch": "thatch_wall", "log": "log_wall", "wooden": "wall_section", "stone": "stone_wall", "brick": "brick_wall", "engineered": "engineered_wall", "fortified": "fortified_wall"}
    bad = []
    for pre, wall in walls.items():
        for label, height, share in (("2x2", 2.0, (5, 6)), ("2x1", 1.0, (5, 12))):
            row, base, plan = st.get(f"{pre}_wall_{label}", {}), st[wall], bp.get(f"{pre}_wall_{label}", {})
            if not row or float(row.get("height_m", 0)) != height or any(row.get(k) != base.get(k) for k in ("footprint_x", "footprint_z", "piece", "piece_kind", "variant_group", "blocks_walk", "material")):
                bad.append(f"{pre}_wall_{label} row")
            want = [[n, max(1, -(-int(c) * share[0] // share[1]))] for n, c in bp[wall].get("cost_was", bp[wall]["cost"])]   # a share of the OLD wall (the 4 m wall costs 5/3 of it)
            if plan.get("cost") != want or plan.get("hammer") != bp[wall].get("hammer", 1) or plan.get("known") != bp[wall].get("known", True):
                bad.append(f"{pre}_wall_{label} blueprint (want {want})")
    check("R-BUILD-WALL-SIZES", not bad, f"every tier has a Wall 2x2 (2.0 m) and a Wall 2x1 (1.0 m) like its wall, at 5/6 and 5/12 of its cost (wrong: {bad})")
    gables = {k: v for k, v in st.items() if isinstance(v, dict) and v.get("piece_kind") == "roof_gable"}
    wrong = [k for k, v in gables.items() if "slope_twin" in v or float(v.get("height_m", 0)) != (1.0 if "_65" in k else 2.0) * (2 if k.endswith("_2") else 1)]
    check("R-BUILD-WALL-SIZES", len(gables) == 28 and not wrong, f"one gable for each slope, no second shape offered, 2.0 m (Gable 45) and 1.0 m (Gable 65) tall (wrong: {wrong})")
    # PR 2 (newWallPlan.md section 8 item 2): every wall, doorway, window, pillar and stairs is one storey (4.0 m) and costs 5/3 of what it did (rounded up), the old
    # cost kept as cost_was; each tier has a Window 2x2 and a Pillar 2 m and 1 m at 5/6 and 5/12 of the old Window and Pillar.
    grown = [k for k, v in st.items() if isinstance(v, dict) and "height_m_was" in v]
    plans = {b["structure"]: (k, b) for k, b in bp.items() if isinstance(b, dict) and "structure" in b}
    slow = [k for k in grown if float(st[k].get("height_m", 0)) != 4.0 or k not in plans or plans[k][1].get("cost") != [[n, -(-int(c) * 5 // 3)] for n, c in plans[k][1].get("cost_was", [])]]
    check("R-BUILD-WALL-SIZES", len(grown) == 55 and not slow, f"the 55 walls, doorways, windows, pillars and stairs are 4.0 m tall and cost 5/3 of their old cost (wrong: {slow})")
    stairs = [k for k in grown if "stairs" in k]
    check("R-BUILD-WALL-SIZES", len(stairs) == 6 and all(float(st[k].get("footprint_z", 0)) == 4.0 for k in stairs), "the six stairs are 4.0 m long and 4.0 m up")
    small = []
    tiers = {"thatch": "Crude", "log": "Rustic", "wooden": "Refined", "stone": "Sturdy", "brick": "Superior", "engineered": "Engineered", "fortified": "Fortified"}
    windows = {"thatch": "thatch_window", "log": "log_window", "wooden": "window_section", "stone": "stone_window", "brick": "brick_window", "engineered": "engineered_window", "fortified": "fortified_window"}
    for pre, tier in tiers.items():
        whole = bp.get(windows[pre], {})
        for key, name, height, share in ((f"{pre}_window_2x2", "Window 2x2", 2.0, (5, 6)), (f"{pre}_pillar_2m", "Pillar 2 m", 2.0, (5, 6)), (f"{pre}_pillar_1m", "Pillar 1 m", 1.0, (5, 12))):
            parent = bp.get(windows[pre] if "window" in key else f"{pre}_pillar", {})
            want = [[n, -(-int(c) * share[0] // share[1])] for n, c in parent.get("cost_was", [])]
            row = bp.get(key, {})
            if not row or row.get("name") != f"{tier} - {name}" or row.get("cost") != want or float(st.get(key, {}).get("height_m", 0)) != height or row.get("hammer") != parent.get("hammer", 1):
                small.append(key)
    check("R-BUILD-WALL-SIZES", not small, f"every tier has a Window 2x2, a Pillar 2 m and a Pillar 1 m at 5/6, 5/6 and 5/12 of the old Window and Pillar (wrong: {small})")


def drink_fresh():
    """R-WATER-DRINK-FRESH: the player is told to "drink fresh water", not "drink at the water"."""
    goal = next(g for g in data("data/items/starter_goals.json")["goals"] if g["id"] == "drink")
    hint = next(h for h in data("data/items/hints.json")["hints"] if h["id"] == "drink")
    words = [goal["title"], goal["hint"], hint["text"]]
    check("R-WATER-DRINK-FRESH", all("drink fresh water" in w.lower() for w in words), f"the drink goal and hints say drink fresh water ({words})")


def goals_order():
    """R-GOALS-ORDER: the goals teach Dave's path in order: Inspect mode the very first goal (14 Dec 2026), fibre clothes first made (R-GOALS-CLOTHING-FIRST), a torch very early,
    the wooden tools before the stone ones, tools and their use on rock, food, the lean-to and bed before the traps (14 Dec 2026), the camp's kiln, smelter, smithy and kiln
    charcoal, then copper, boards and a chest, the copper set, then tin and bronze."""
    goals = [g for f in ("starter_goals.json", "camp_goals.json") for g in data("data/items/" + f)["goals"]]
    order = [g["id"] for g in goals]
    path = ["clothing", "torch_night", "hoe", "stone_tools", "fell", "rock_hammer", "rock_pick", "workbench", "shelter", "bed", "snare", "stick_trap", "hunt", "fish_trap", "kiln", "smelter",
            "smithy", "kiln_charcoal", "copper_ore", "copper_tool", "hardwood_boards", "small_chest", "copper_tools", "tin_ore", "bronze_ingot", "bronze_tools"]
    at = [order.index(i) if i in order else -1 for i in path]
    ok = -1 not in at and at[:14] == sorted(at[:14]) and max(at[:14]) < at[14] and at[14:] == sorted(at[14:]) and at[1] < 6
    check("R-GOALS-ORDER", ok, f"the goal list follows the clothes, tools, food, lean-to and bed, traps, kiln, copper, tin path ({dict(zip(path, at))})")
    first = goals[0] if goals else {}
    check("R-GOALS-ORDER", first.get("id") == "inspect" and first.get("check", {}).get("event") == "inspect_on" and "?" in first.get("hint", ""),
          f"the very first goal is the Inspect mode goal, done by turning it on with ? (first goal {first.get('id')})")
    tools = data("data/items/boulders.json")["tools"]
    tiers = ["stone", "copper", "bronze", "iron", "steel"]
    check("R-GOALS-ORDER", all(tools["pick"][t] > tools["hammer"][t] > tools["axe"][t] > 0 for t in tiers),
          f"on a boulder the pick breaks more a blow than the hammer, and the hammer more than the axe, at every tier ({tools})")


def clothing_first():
    """R-GOALS-CLOTHING-FIRST: the first goal that makes something is a fibre clothes goal, before twine, the torch and every tool, and every piece it counts is made by
    hand (no station, nothing kept) from plant fibre and twine alone."""
    goals = [g for f in ("starter_goals.json", "camp_goals.json") for g in data("data/items/" + f)["goals"]]
    makes = [g for g in goals if any(k.startswith("made_item") for k in g["check"])]
    first = makes[0] if makes else {}
    pieces = first.get("check", {}).get("made_item_any", [])
    recipes = data("data/items/recipes.json")["recipes"]
    by_hand = all(any(r.get("gives", [""])[0] == p and not r.get("station") and not r.get("keeps") and all(n[0] in ("plant_fibre", "twine") for n in r["needs"]) for r in recipes.values()) for p in pieces)
    check("R-GOALS-CLOTHING-FIRST", first.get("id") == "clothing" and bool(pieces) and by_hand,
          f"the first thing a goal asks the player to make is fibre clothing, by hand from fibre and twine (first made goal {first.get('id')}, pieces {pieces})")


def tool_care():
    """R-GOALS-TOOL-CARE: the stone axe goal says stone cannot be sharpened; a sharpen goal follows the first copper tool."""
    goals = [g for f in ("starter_goals.json", "camp_goals.json") for g in data("data/items/" + f)["goals"]]
    ids = [g["id"] for g in goals]
    by = {g["id"]: g for g in goals}
    axe = by.get("axe", {}).get("hint", "").lower()
    ok = "cannot be sharpened" in axe and "sharpen" in ids and ids.index("copper_tool") < ids.index("sharpen") and by["sharpen"]["check"].get("event") == "tool_sharpened" \
        and "durability" in by["sharpen"]["hint"].lower()
    check("R-GOALS-TOOL-CARE", ok, "the stone axe goal teaches that stone cannot be sharpened, and a sharpen goal (tool_sharpened) follows the first copper tool")


def campfire_charcoal():
    """R-CRAFT-CAMPFIRE-CHARCOAL: a campfire gives half a kiln's charcoal from firewood and logs, none from sticks or kindling, twice as fast."""
    left = data("data/items/cooking.json")["charcoal_left"]
    kilns = data("data/items/structures.json")["kilns"]
    check("R-CRAFT-CAMPFIRE-CHARCOAL", float(left["share_of_kiln"]) == 0.5, f"a campfire gives half the kiln's amount (share_of_kiln {left['share_of_kiln']})")
    check("R-CRAFT-CAMPFIRE-CHARCOAL", float(left["speed_of_kiln"]) == 2.0, f"a campfire makes it twice as fast as a kiln (speed_of_kiln {left['speed_of_kiln']})")
    check("R-CRAFT-CAMPFIRE-CHARCOAL", sorted(left["classes"]) == ["firewood", "log"], f"only firewood and logs give a campfire charcoal (classes {left['classes']})")
    weak = [w for w, c in data("data/items/cooking.json")["fuel_class"].items() if c == "weak"]
    check("R-CRAFT-CAMPFIRE-CHARCOAL", "stick" in weak and "kindling" in weak, f"sticks and kindling are the weak class, which gives none ({weak})")
    check("R-CRAFT-CAMPFIRE-CHARCOAL", int(kilns["yield"]["log"]) // 2 >= 12, f"one log on a campfire covers bronze's 12 charcoal ({int(kilns['yield']['log']) // 2})")


def kiln_rules():
    """R-CRAFT-KILN-WOOD, R-CRAFT-KILN-SIZE: the Primitive kiln takes logs and firewood only, and is drawn twice as wide and tall."""
    kiln = data("data/items/structures.json")["structures"]["kiln"]
    check("R-CRAFT-KILN-WOOD", sorted(kiln["takes"]) == ["firewood", "log"], f"the Primitive kiln takes only logs and firewood (takes {kiln['takes']})")
    size = data("data/stations/forge_sizes.json")["primitive_kiln"]
    check("R-CRAFT-KILN-SIZE", list(size)[:2] == [2.0, 2.0], f"the Primitive kiln twice as wide and twice as tall as Dave's file (forge_sizes {size})")
    check("R-CRAFT-KILN-SIZE", abs(float(kiln["footprint_x"]) - 1.96) < 0.01, f"its footprint is as wide as the drawn model (footprint_x {kiln['footprint_x']})")


def leaf_litter():
    """R-RES-LEAF-LITTER: leaves lie in piles beside sticks and on the forest floor, many to a pile."""
    leaves = data("data/items/drops.json")["ground_scatter"]["leaves"]
    check("R-RES-LEAF-LITTER", float(leaves["by_stick"]) >= 0.5 and int(leaves["count"][0]) >= 50, f"most loose sticks have a pile of 50 or more leaves beside them (by_stick {leaves['by_stick']}, count {leaves['count']})")
    check("R-RES-LEAF-LITTER", {8, 9, 12} <= {int(b) for b in leaves["forest_biomes"]} and int(leaves["forest_per_cell"][0]) >= 2, f"every temperate, mixed and boreal forest cell has leaf piles on its floor ({leaves['forest_biomes']}, {leaves['forest_per_cell']})")
    rake = data("data/items/drops.json")["rake"]
    items = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    batch = data("data/items/pickup_batch.json")["batch"]
    looks = data("data/items/looks.json")["items"]
    recipes = data("data/items/recipes.json")["recipes"]
    held = (ROOT / "src/client/held_item.gd").read_text(encoding="utf-8")
    metal = [f"{t}_rake" for t in ("copper", "bronze", "iron", "steel")]
    check("R-RES-LEAF-LITTER", all(looks.get(r, {}).get("shape") == "rake" for r in ["rake"] + metal) and all(r in recipes for r in metal) and "func _rake_repeat(" in held, "every rake has its own look, a rake for each metal tier, and holding the button keeps raking (Dave 13 Dec)")
    check("R-RES-LEAF-LITTER", int(rake["per_stroke"]) > 0 and "func _rake(" in items and "CoverScript.is_deciduous(str(tree[1]))" in items and int(batch.get("leaves", 0)) >= 100, "a rake heaps leaves near hardwood trees; E takes at least 100 (Dave 12 Dec)")


def rock_piles():
    """R-RES-ROCK-PILES: rock piles look spilled and rounded: a small pile is one loose layer, a big one a mound wider than the old cone, never a perfect cone."""
    look = (ROOT / "src/client/pile_look.gd").read_text(encoding="utf-8")
    rules = (ROOT / "src/shared/pile_rules.gd").read_text(encoding="utf-8")
    flat = re.search(r"^const FLAT_MAX := (\d+)", look, re.M)
    check("R-RES-ROCK-PILES", flat is not None and 10 <= int(flat.group(1)) <= 15, f"10 stones lie as one layer (FLAT_MAX {flat.group(1) if flat else 'missing'})")
    check("R-RES-ROCK-PILES", "cos(PI * clampf(t, 0.0, 1.0))" in rules and "func _wobble(" in look, "a pile is a rounded mound with a lopsided outline, not a cone")
    stone = data("data/items/items.json")["items"]["stone"]["pile"]
    check("R-RES-ROCK-PILES", "cairn" not in stone and float(stone["spill"]["rock_m"]) > 0.0, "the stone pile row draws a spill, not a cairn")


def cooked_fresh():
    """R-FOOD-COOKED-FRESH: a roast starts 100 % fresh, whatever the raw item's freshness."""
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    body = src[src.index("func _cooked_age("):].split("\n\n", 1)[0]
    check("R-FOOD-COOKED-FRESH", body.rstrip().endswith("return 0"), "a roast's age starts at 0 (server_items._cooked_age)")
    cook = data("data/items/cooking.json")
    check("R-FOOD-COOKED-FRESH", "cooked_life_mult" not in cook, "no cooked_life_mult carries the raw item's age over")
    heat = {"campfire", "campfire_pot", "clay_hearth", "griddle", "cooking_pot", "oven", "grill", "smoker"}
    check("R-FOOD-COOKED-FRESH", heat <= set(cook["fresh_stations"]), f"every heat station makes fresh food ({sorted(heat - set(cook['fresh_stations']))} missing)")
    check("R-FOOD-COOKED-FRESH", '_cooking.get("fresh_stations"' in src[src.index("func _made_age("):][:400], "crafted food at a fresh station starts at age 0 (server_items._made_age)")


def category_docs():
    """R-TEAM-CATEGORY-DOCS: every category listed in docs/design/categories/INDEX.md has its page, with the shared sections."""
    folder = ROOT / "docs/design/categories"
    pages = re.findall(r"^\| \[[^\]]+\]\(([A-Z_]+\.md)\) \|", (folder / "INDEX.md").read_text(encoding="utf-8"), re.M)
    heads = ("## Dave's thoughts", "## Decisions", "## Standing rulings", "## Open questions", "## To pull in")
    bad = [p for p in pages if not (folder / p).is_file() or not all(h in (folder / p).read_text(encoding="utf-8") for h in heads)]
    files = sorted(f.name for f in folder.glob("*.md") if f.name not in ("INDEX.md", "TEMPLATE.md"))
    keys = ruling_lines()
    gone = sorted({k for p in pages if (folder / p).is_file() for k in re.findall(r"^- (R-[A-Z0-9-]+)$", (folder / p).read_text(encoding="utf-8"), re.M)} - set(keys))
    check("R-TEAM-CATEGORY-DOCS", len(pages) >= 9 and not bad and sorted(pages) == files and not gone,
          f"{len(pages)} category documents, each in INDEX.md with its sections and live ruling keys ({bad or [f for f in files if f not in pages] or gone or 'all'})")


def skills_open():
    """R-SKILLS-OPEN: no skill is locked except magic skills (and the unbuilt placeholder moves, hidden until built)."""
    skills = data("data/items/skills.json")["skills"]
    shut = [k for k, v in skills.items() if v.get("needs") and not v.get("magic") and not v.get("placeholder")]
    check("R-SKILLS-OPEN", not shut, f"every non-magic skill starts open at 1 ({shut or 'all open'})")


def skills_train_at_top():
    """R-SKILLS: a trainer opens the next class only at its top (24, 49, 74); before that every trainer says the player is not ready yet."""
    sk = data("data/items/skills.json")["system"]
    check("R-SKILLS", int(sk["train_near_cap"]) == 1 and int(sk["step"]) == 25, "training only at cap minus 1: 24, 49, 74 (skills.json train_near_cap 1)")
    trainers = data("data/npcs/trainers.json")
    for npc in trainers["npcs"]:
        nodes = data(f"data/npcs/dialogue/{npc}.json")["nodes"]
        asks = {(c["if"]["trainer"], c.get("goto")) for n in nodes.values() for c in n.get("choices", []) if "trainer" in c.get("if", {})}
        check("R-SKILLS", {("ready", "lessons"), ("not_ready", "not_ready")} <= asks and nodes.get("not_ready", {}).get("text", "").startswith("You are not ready yet."),
              f"{npc} says 'not ready yet' when its lessons are asked too early ({sorted(asks)})")
    cooking_and_archery()


def cooking_and_archery():
    """R-SKILLS (5 Dec 2026): "Yes we need cooking skills and Archery skills will fall under weapons": an open Cooking skill under Trades and an
    open Archery skill under Fighting (the weapon skills), each practised by its own action; Archery is the bow skill."""
    sk = data("data/items/skills.json")
    rows, acts = sk["skills"], sk["actions"]
    check("R-SKILLS", "fighting" in rows["archery"]["parents"] and not rows["archery"].get("needs") and acts["shoot"]["skill"] == "archery",
          "Archery is a weapon skill under Fighting, open at 1, practised by a hit with an arrow, bolt or sling stone")
    check("R-SKILLS", "trades" in rows["cooking"]["parents"] and not rows["cooking"].get("needs") and acts["cook"]["skill"] == "cooking",
          "Cooking is a Trades skill, open at 1, practised by cooking")
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    held = (ROOT / "src/client/held_item.gd").read_text(encoding="utf-8")
    check("R-SKILLS", 'practice(int(ar["peer"]), "shoot")' in src and 'working_level(peer, "archery")' in src and 'skill_level_of("hunting")' not in held,
          "an arrow's hit practises Archery and the bow's aim reads Archery")
    check("R-SKILLS", src.count('practice(peer, "cook"') >= 2, "a roast on a fire and a dish at a heat station both practise Cooking")
    types = data("data/npcs/trainers.json")["types"]
    check("R-SKILLS", "archery" in types["weapons"]["skills"] and "cooking" in types["chef"]["skills"], "Archery is taught by the weapons trainers, Cooking by the chefs")


def athletics_physical():
    """R-SKILLS-ATHLETICS: Athleticism gains xp from anything physical (running, working, building, jumping, swimming, carrying)."""
    sk = data("data/items/skills.json")
    acts, athl = sk["actions"], sk["system"].get("athletics", {})
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-SKILLS-ATHLETICS", acts.get("exert", {}).get("skill") == "athletics" and acts.get("build", {}).get("skill") == "athletics"
          and acts.get("jump", {}).get("skill") == "jumping" and float(athl.get("every_s", 0)) > 0,
          "physical effort, a finished building piece and a jump all practise Athleticism (skills.json actions exert, build, jump)")
    check("R-SKILLS-ATHLETICS", "_train_athletics(peer, physical_effort_of(peer)" in src and 'practice(peer, "build")' in src and 'practice(peer, "jump")' in src,
          "the server feeds walking, running, swimming, tool work and carrying, building and jumping to Athleticism")


def swim_rest():
    """R-PLAYER-SWIM-REST: calm water floats at rest, a normal stroke is walking work, Swimming sets the pace and rises in the water."""
    sw = data("data/movement.json")["swim"]
    rest = float(data("data/items/exertion.json")["rest_effort"]) if (ROOT / "data/items/exertion.json").exists() else 0.52
    check("R-PLAYER-SWIM-REST", float(sw["normal_effort"]) < rest and float(sw["fast_effort"]) > rest,
          f"a normal stroke ({sw['normal_effort']}) is under the rest line ({rest}), swimming hard ({sw['fast_effort']}) over it")
    check("R-PLAYER-SWIM-REST", sw["pace_mps"][1] > sw["pace_mps"][0] and sw["fast_mps"][1] > sw["fast_mps"][0], "the Swimming skill raises the swim pace")
    sk = data("data/items/skills.json")
    check("R-PLAYER-SWIM-REST", sk["actions"].get("swim", {}).get("skill") == "swimming" and "athletics" in sk["skills"]["swimming"]["parents"],
          "a Swimming skill under Athleticism, practised by actions.swim")
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-PLAYER-SWIM-REST", "_train_swimming(peer, state < 2" in src and 'practice(peer, "swim")' in src, "the server practises Swimming for time in the water")


def angle_inspect():
    """R-HUD-ANGLE-INSPECT: the look-angle ruler shows only in Inspect mode."""
    src = (ROOT / "src/client/horizon_indicator.gd").read_text(encoding="utf-8")
    check("R-HUD-ANGLE-INSPECT", "return inspecting and (in_water or underground or flying)" in src and '"ruler"' not in (ROOT / "src/client/key_bindings.gd").read_text(encoding="utf-8"),
          "the ruler needs Inspect mode, and no key turns it on")


def skill_trainers():
    """R-SKILLS-TRAINERS: every skill falls under a trainer type with ranks Trainer, Expert, Master; Edda is the Weapons Trainer, Hob the Craftsman."""
    t = data("data/npcs/trainers.json")
    skills = data("data/items/skills.json")["skills"]
    types = t["types"]
    check("R-SKILLS-TRAINERS", [r["level"] for r in t["ranks"]] == [1, 2, 3] and all(len(v["names"]) == 3 for v in types.values()),
          "three ranks per type, opening Advanced, Expert and Master (trainers.json ranks)")
    want = {"weapons", "hunter", "fishing", "chef", "miner", "forager", "woodsman", "athletics", "craftsman"}
    check("R-SKILLS-TRAINERS", want <= set(types) and {"mining", "digging"} <= set(types["miner"]["skills"]), f"the trainer types, digging under the Miner ({sorted(want - set(types)) or 'all'})")
    taught = [s for v in types.values() for s in v["skills"]]
    general = {k for k, v in skills.items() if not v.get("parents") and any(k in (o.get("parents") or {}) for o in skills.values())}
    groups = {k for k, v in skills.items() if v.get("general")}   # Fighting: the weapons' general skill, rises by use (skill_web.cap_of)
    loose = [k for k, v in skills.items() if k not in taught and k not in general and k not in groups and not any(p in taught for p in ancestors(skills, k))]
    check("R-SKILLS-TRAINERS", len(taught) == len(set(taught)) and not (general & set(taught)) and not loose,
          f"every skill has one trainer type or is under one; general skills rise by use (untaught: {loose or 'none'})")
    npcs = t["npcs"]
    check("R-SKILLS-TRAINERS", npcs.get("edda", {}).get("type") == "weapons" and npcs.get("hob", {}).get("type") == "craftsman"
          and all(v.get("rank") == "trainer" for v in npcs.values()), "Edda is the Weapons Trainer and Hob the Craftsman (Dave 5 Dec 2026)")
    # Dave 5 Dec 2026: "Create a new character background with a name and stats/attributes for each Trainer ... they are all in the same Caravan
    # with Hobb and Edda ... Make a wagon of some sort for each one ... they are all also vendors"
    roster = {r["id"]: r for r in data("data/npcs/npcs.json")["npcs"]}
    shops = data("data/npcs/shops.json")
    voices = data("data/npcs/voices.json")["voices"]
    wagons = data("data/npcs/camp.json").get("caravan", {}).get("wagons", [])
    housed = {o for w in wagons for o in w["owners"]} | {"hob"}
    untyped = sorted(set(types) - {v["type"] for v in npcs.values()})
    check("R-SKILLS-TRAINERS", not untyped, f"every trainer type has a trainer ({untyped or 'all'})")
    bad = sorted(n for n in npcs if n not in roster or n not in shops or n not in housed or (n not in ("hob", "edda") and not roster[n].get("sheet", {}).get("attributes")))
    check("R-SKILLS-TRAINERS", not bad, f"each trainer is in the caravan with a wagon, sells from a shop and has a character sheet ({bad or 'all'})")
    used = {}
    for vid, v in voices.items():
        for base in [v["voice"]] + [b[0] for b in v.get("blend", [])]:
            used.setdefault(base, set()).add(vid)
    shared = sorted(f"{base}: {sorted(ids)}" for base, ids in used.items() if len(ids) > 1 and ids & set(npcs) - {"hob", "edda"})
    check("R-SKILLS-TRAINERS", not shared, f"each new trainer's voice is its own ({shared or 'none shared'})")


def ancestors(skills, skill):
    out, todo = [], [skill]
    while todo:
        for p in skills.get(todo.pop(), {}).get("parents") or {}:
            if p not in out:
                out.append(p)
                todo.append(p)
    return out


def skill_notice():
    """R-HUD-SKILL-UP: a skill rising shows "<Skill> +N" on the middle left and fades out over 3 seconds; it takes no input."""
    src = (ROOT / "src/client/skill_notice.gd").read_text(encoding="utf-8")
    check("R-HUD-SKILL-UP", re.search(r"^const FADE_SECONDS := 3(\.0)?$", src, re.M), "the notice fades over 3 seconds (skill_notice.gd FADE_SECONDS)")
    check("R-HUD-SKILL-UP", "PRESET_CENTER_LEFT" in src and src.count("MOUSE_FILTER_IGNORE") >= 2, "it sits on the middle left and takes no mouse input")
    check("R-HUD-SKILL-UP", '"%s +%d"' in src, "it reads like \"Stealth +1\"")
    tc = (ROOT / "scenes/terrain_client/terrain_client.gd").read_text(encoding="utf-8")
    check("R-HUD-SKILL-UP", "items.skill_gain_event = " in tc and "skill_notice.update(" in tc, "the game shows and fades it (terrain_client.gd)")


def inner_voice_guide():
    """R-HUD-INNER-VOICE-GUIDE: the inner voice says the next goal from the start of play, in every voice, and the welcome card explains it."""
    import hashlib
    voice = json.loads((ROOT / "data/items/inner_voice.json").read_text(encoding="utf-8"))
    guide = voice.get("guide", {})
    ids = [g["id"] for f in ("starter_goals.json", "camp_goals.json") for g in json.loads((ROOT / "data/items" / f).read_text(encoding="utf-8"))["goals"]]
    missing = [i for i in ids if not guide.get(i)]
    check("R-HUD-INNER-VOICE-GUIDE", not missing, f"every goal has a guide line in inner_voice.json (missing {missing[:5]})")
    sets = json.loads((ROOT / "data/items/inner_voice_sets.json").read_text(encoding="utf-8"))["families"]
    set_ids = [f"{fam}_{temp}_{n}" for fam, temps in sets.items() for temp, voices in temps.items() for n in range(len(voices))]
    unheard = [f"{s}/{i}" for i in ids if guide.get(i) for s in set_ids
               if not (ROOT / "assets/audio/inner_voice" / s / (hashlib.md5(guide[i].encode("utf-8")).hexdigest()[:8] + ".ogg")).exists()]
    check("R-HUD-INNER-VOICE-GUIDE", not unheard, f"every guide line is voiced in all {len(set_ids)} voice sets (missing {len(unheard)}, first {unheard[:3]})")
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    first = re.search(r"^const GUIDE_FIRST_S := ([0-9.]+)$", src, re.M)
    check("R-HUD-INNER-VOICE-GUIDE", first and float(first.group(1)) <= 60.0 and "_guide_check(peer)" in src, "it speaks from the beginning of play (GUIDE_FIRST_S, called each second)")
    card = (ROOT / "src/client/welcome_card.gd").read_text(encoding="utf-8")
    check("R-HUD-INNER-VOICE-GUIDE", "inner voice" in card and "what to do next" in card, "the welcome card explains the inner voice")


def inner_voice_hints():
    """R-HUD-INNER-VOICE-HINTS: body-state thoughts and the burn line, voiced in every set, said by the server; fire burns a whole hit a second."""
    import hashlib
    voice = json.loads((ROOT / "data/items/inner_voice.json").read_text(encoding="utf-8"))
    kinds = ["hint_thirst", "hint_hunger", "hint_cold", "hint_hot", "hint_wet", "hint_tired", "hint_stomach", "hint_sick", "hint_hurt", "hint_breath", "burn", "smoke"]
    check("R-HUD-INNER-VOICE-HINTS", all(voice.get(k) for k in kinds), "every body state has its lines in inner_voice.json")
    check("R-HUD-INNER-VOICE-HINTS", not any(ch.isdigit() for k in kinds for t in voice.get(k, []) for ch in t), "no body line gives a number")
    sets = json.loads((ROOT / "data/items/inner_voice_sets.json").read_text(encoding="utf-8"))["families"]
    set_ids = [f"{fam}_{temp}_{n}" for fam, temps in sets.items() for temp, voices in temps.items() for n in range(len(voices))]
    unheard = [f"{s}/{k}" for k in kinds for t in voice.get(k, []) for s in set_ids
               if not (ROOT / "assets/audio/inner_voice" / s / (hashlib.md5(t.encode("utf-8")).hexdigest()[:8] + ".ogg")).exists()]
    check("R-HUD-INNER-VOICE-HINTS", not unheard, f"every body line is voiced in all {len(set_ids)} sets (missing {unheard[:3]})")
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-HUD-INNER-VOICE-HINTS", "_body_check(peer)" in src and 'think(peer, "burn")' in src and "BURN_HP_S * float(hits)" in src, "the server says them (_body_check, the burn) and a fire burns in whole hits")


def inner_voice_missing():
    """R-HUD-INNER-VOICE-MISSING: a craft or build short of something has the voice name it; every line voiced in every set."""
    import hashlib
    lines = json.loads((ROOT / "data/items/inner_voice.json").read_text(encoding="utf-8")).get("missing", {})
    check("R-HUD-INNER-VOICE-MISSING", len(lines) > 100 and all(t.startswith("I'm missing the ") and t.endswith(" for that recipe.") for t in lines.values()), f"inner_voice.json has the missing lines ({len(lines)})")
    sets = json.loads((ROOT / "data/items/inner_voice_sets.json").read_text(encoding="utf-8"))["families"]
    set_ids = [f"{fam}_{temp}_{n}" for fam, temps in sets.items() for temp, voices in temps.items() for n in range(len(voices))]
    unheard = [f"{s}/{k}" for k, t in lines.items() for s in set_ids
               if not (ROOT / "assets/audio/inner_voice" / s / (hashlib.md5(t.encode("utf-8")).hexdigest()[:8] + ".ogg")).exists()]
    check("R-HUD-INNER-VOICE-MISSING", not unheard, f"every missing line is voiced in all {len(set_ids)} sets (missing {len(unheard)}, first {unheard[:3]})")
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-HUD-INNER-VOICE-MISSING", src.count("_think_missing(peer, ") >= 2 and 'const MISSING_LINE := "I\'m missing the %s for that recipe."' in src, "the server says it on a failed craft and a failed build")


def red_text():
    """R-HUD-RED-TEXT: shortfall red reads on every dark inventory panel (contrast 4.5 or more)."""
    src = (ROOT / "src/client/ui/art_kit.gd").read_text(encoding="utf-8")
    def colour(name):
        m = re.search(r'^const %s := Color\("#([0-9A-Fa-f]{6})"\)' % name, src, re.M)
        return tuple(int(m.group(1)[i:i + 2], 16) / 255 for i in (0, 2, 4)) if m else None
    def lum(c):
        f = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c]
        return 0.2126 * f[0] + 0.7152 * f[1] + 0.0722 * f[2]
    bad = colour("BAD")
    low = min((lum(bad) + 0.05) / (lum(colour(bg)) + 0.05) for bg in ("BACKDROP", "FIELD", "RAISED", "WELL", "LEATHER")) if bad else 0.0
    check("R-HUD-RED-TEXT", low >= 4.5, f"art_kit BAD has contrast 4.5 or more on every dark panel ({low:.1f})")


def inner_voice_hello():
    """R-HUD-INNER-VOICE-HELLO: a new character's first thoughts are the inner voice's hello, voiced in every set; no inner voice sounds like an NPC."""
    import hashlib
    voice = json.loads((ROOT / "data/items/inner_voice.json").read_text(encoding="utf-8"))
    hello = voice.get("hello", [])
    text = " ".join(hello).lower()
    check("R-HUD-INNER-VOICE-HELLO", len(hello) >= 3 and all(w in text for w in ("welcome to dynasty", "inner voice", "hints", "ideas", "feelings", "not to you", "skills", "instincts", "ambitious", "report bugs")),
          "the hello says every point of Dave's (welcome, inner voice, hints ideas feelings, the character's not yours, grows with skills, ambitious, read the text, report bugs and ideas)")
    sets = json.loads((ROOT / "data/items/inner_voice_sets.json").read_text(encoding="utf-8"))["families"]
    inner = {}
    for fam, temps in sets.items():
        for temp, voices in temps.items():
            for n, v in enumerate(voices):
                set_id = f"{fam}_{temp}_{n}"
                inner[set_id] = {b[0] for b in v.get("blend", [])} or {v["voice"]}
    unheard = [f"{s}/{i}" for i, line in enumerate(hello) for s in inner
               if not (ROOT / "assets/audio/inner_voice" / s / (hashlib.md5(line.encode("utf-8")).hexdigest()[:8] + ".ogg")).exists()]
    check("R-HUD-INNER-VOICE-HELLO", not unheard, f"every hello part is voiced in all {len(inner)} sets (missing {unheard[:3]})")
    npcs = json.loads((ROOT / "data/npcs/voices.json").read_text(encoding="utf-8"))["voices"]
    npc_used = {v["voice"] for v in npcs.values()} | {b[0] for v in npcs.values() for b in v.get("blend", [])}
    shared = sorted(f"{s}: {sorted(ids & npc_used)}" for s, ids in inner.items() if ids & npc_used)
    check("R-HUD-INNER-VOICE-HELLO", not shared, f"no inner voice uses a voice an NPC speaks with or blends in ({shared})")
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-HUD-INNER-VOICE-HELLO", "HELLO_KEY" in src and '_voice_lines().get("hello"' in src, "the server says the hello before the first goal (_guide_check)")


def ruling_lines():
    out = {}
    for line in (ROOT / "docs/RULINGS.md").read_text(encoding="utf-8").splitlines():
        m = re.match(r"^- \*\*(R-[A-Z0-9-]+)\*\*", line)
        if m:
            out[m.group(1)] = line
    return out


def station_open_quiet():
    """R-SOUND-NO-STATION-OPEN: opening or shutting a fire's or a station's window makes no sound; chests keep theirs."""
    inv = (ROOT / "src/client/inventory_view.gd").read_text(encoding="utf-8")
    calls = [inv[i - 200:i] for i in (inv.index('chest_event.call("open"'), inv.index('chest_event.call("close"'))]
    check("R-SOUND-NO-STATION-OPEN", all("not _station_store(" in c for c in calls), "the open and close sounds skip a fire's or a station's store")
    body = inv[inv.index("func _station_store("):][:400]
    check("R-SOUND-NO-STATION-OPEN", all(t in body for t in ("CAMPFIRE_STATES", '"station"', '"smelt", "kiln"', '"fuel"')), "campfires, stations, smelters, kilns and fuelled fires count as stations")
    rows = data("data/items/structures.json")["structures"]   # the same test as _station_store, on the data: which windows are quiet
    quiet = lambda k: bool(rows[k].get("station")) or rows[k].get("use") in ("smelt", "kiln") or "fuel" in rows[k]
    loud = [k for k in ("stone_forge", "large_forge", "kiln", "smelter", "saw_mill", "chopping_block") if not quiet(k)]
    check("R-SOUND-NO-STATION-OPEN", not loud, f"forges, kilns, smelters and stations are quiet when opened ({loud or 'all'})")
    lids = [k for k in ("chest", "plank_chest", "wooden_barrel", "storage_barrel", "wicker_basket", "wooden_crate") if quiet(k)]
    check("R-SOUND-NO-STATION-OPEN", not lids, f"chests, barrels, baskets and crates keep their open sound ({lids or 'all'})")
    cues = (ROOT / "src/stream/server_action_cues.gd").read_text(encoding="utf-8")
    check("R-SOUND-NO-STATION-OPEN", "if not lid and op <= STORE_CLOSE:\n\t\treturn" in cues, "others hear no station opening either")


def chicken_coop():
    """R-ANIMAL-CHICKEN-COOP: hens stay within 10 m of a coop that has seed; a Chicken coop for each of the seven building tiers; the stick
    trap catches wild chickens, taken out as a Live chicken."""
    coops = data("data/animals/coops.json")
    check("R-ANIMAL-CHICKEN-COOP", float(coops["keep_m"]) == 10.0, f"hens are kept within {coops['keep_m']} m (\"they will stay within 10 m of your chicken coop\")")
    rows = {k: v for k, v in data("data/items/structures.json")["structures"].items() if "coop" in v}
    bps = data("data/items/blueprints.json")["blueprints"]
    tiers = sorted(str(bps[k]["name"]).split(" - ")[0] for k in rows if k in bps)
    want = sorted(["Crude", "Rustic", "Refined", "Sturdy", "Superior", "Engineered", "Fortified"])
    check("R-ANIMAL-CHICKEN-COOP", tiers == want, f"a Chicken coop for each building tier ({tiers})")
    stick = data("data/animals/traps.json")["kinds"]["bird_trap_set"]
    check("R-ANIMAL-CHICKEN-COOP", "chicken" in stick["away_species"] and stick.get("live_items", {}).get("chicken") == "live_chicken", "the stick trap catches wild chickens, kept alive as a Live chicken")


def cages():
    """R-ANIMAL-CAGES: an Animal cage (the old Rabbit cage) takes any live small animal, rabbits fed on berries, vegetables or leaves and birds
    on seed; bird cages in more than one size fed on seed; live birds also go in chicken coops."""
    coops = data("data/animals/coops.json")
    items = data("data/items/items.json")["items"]
    rows = {k: v["cage"] for k, v in data("data/items/structures.json")["structures"].items() if "cage" in v}
    small = coops["live"].get("small", [])
    rabbit = [r for r in rows.values() if r.get("takes") == "small"]
    birds = sorted({int(r.get("room", 0)) for r in rows.values() if r.get("takes") == "birds"})
    check("R-ANIMAL-CAGES", rabbit and all(int(r["room"]) > 1 and r.get("feed") == "greens" for r in rabbit), "a large cage holds a few animals, its rabbits fed on greens (\"a large rabbit cage you can put a few rabbits in\")")
    check("R-ANIMAL-CAGES", all(k in small for k in coops["live"]["rabbits"] + coops["live"]["birds"]) and items["rabbit_cage"]["name"] == "Animal cage", "the Animal cage takes any live small animal (\"the rabbit cages should just be animal cages you can put any live small animal in it\")")
    check("R-ANIMAL-CAGES", coops["cage_feed"].get("rabbit") == "greens" and all(coops["cage_feed"].get(items[k]["live_of"]) == "seed" for k in coops["live"]["birds"]), "in an Animal cage rabbits eat greens and birds seed, each kind its own food")
    greens = coops["feeds"]["greens"]
    check("R-ANIMAL-CAGES", all(any(g == x or g.endswith(x) for x in greens["ids"] + greens["suffix"]) for g in ("berries", "carrot", "leaves")), "berries, vegetables and leaves feed them")
    check("R-ANIMAL-CAGES", len(birds) >= 2 and all(r.get("feed") == "seed" for r in rows.values() if r.get("takes") == "birds"), f"bird cages in different sizes ({birds}), fed on seed")
    check("R-ANIMAL-CAGES", "live_chicken" in coops["live"]["birds"] and len(coops["live"]["birds"]) > 1, "live birds also go in chicken coops (\"they can also go in chicken coops\")")


def bird_reuse():
    """R-ANIMAL-BIRD-REUSE: grouse, seabirds and songbirds are drawn from bird models we already have, on those models' own clips."""
    rows = data("data/animals/models.json")["species"]
    for kind, base in (("grouse", "guineafowl"), ("seabird", "goose"), ("songbird", "crow")):
        row, src = rows.get(kind, {}), rows.get(base, {})
        check("R-ANIMAL-BIRD-REUSE", row.get("scene") == src.get("scene") and set(row.get("clips", {}).values()) <= set(src.get("clips", {}).values()), f"the {kind} is the {base} model on its own clips")
    check("R-ANIMAL-BIRD-REUSE", rows.get("seabird", {}).get("flock_of"), "one seabird record is a standing flock drawn from the model")


def tier_looks():
    """R-BUILD-TIER-LOOKS: the Rustic wall is a cedar log home wall (no clay chinking); the Refined wall is smooth boards with trim."""
    src = (ROOT / "src/client/piece_look.gd").read_text(encoding="utf8")
    at = src.find("static func log_wall(")
    body = src[at:src.find("\nstatic func ", at + 10)]
    check("R-BUILD-TIER-LOOKS", "far, _cedar)" in body and "_cedar_dark)" in body and "_daub" not in body, "the Rustic log wall is drawn in cedar with no clay chinking")
    at = src.find("static func wall(")
    body = src[at:src.find("\nstatic func ", at + 10)]
    check("R-BUILD-TIER-LOOKS", 'skin("wall", mat)' in body and "_box(root, Vector3(1.8, 0.16, 0.18), Vector3(0.0, 0.08, 0.0), _frame)" in body and '["wall", "wood"]:\n\t\t\treturn _fine' in src, "the Refined wall is smooth boards with a skirting board")


def wall_costs():
    """R-BUILD-WALL-COSTS: Refined wall 48 Bronze nails or better, 2 Planks, 10 Hardwood boards; Rustic wall 42 Copper nails or better, 12 Planks; each tier's empty doorway frames cost one wall (double two)."""
    bps = data("data/items/blueprints.json")["blueprints"]
    want = {"bronze_nails": 48, "lumber": 2, "hardwood_board": 10}
    for kind, mult in (("wall_section", 1), ("doorway_section", 1), ("wood_arched_doorway", 1), ("double_doorway", 2), ("wood_double_arched_doorway", 2)):
        got = {str(c[0]): int(c[1]) for c in bps.get(kind, {}).get("cost_was", bps.get(kind, {}).get("cost", []))}   # the 4 m wall (newWallPlan.md) costs 5/3 of this: cost_was keeps it
        check("R-BUILD-WALL-COSTS", got == {k: v * mult for k, v in want.items()}, f"{kind} costs {mult}x the Refined wall (48 Bronze nails or better, 2 Planks, 10 Hardwood boards): {got}")
    rustic = {"copper_nails": 42, "lumber": 12}
    for kind, mult in (("log_wall", 1), ("log_doorway", 1), ("log_arched_doorway", 1), ("log_double_doorway", 2), ("log_double_arched_doorway", 2)):
        got = {str(c[0]): int(c[1]) for c in bps.get(kind, {}).get("cost_was", bps.get(kind, {}).get("cost", []))}
        check("R-BUILD-WALL-COSTS", got == {k: v * mult for k, v in rustic.items()}, f"{kind} costs {mult}x the Rustic wall (42 Copper nails or better, 12 Planks): {got}")


def barn_doors():
    """R-BUILD-BARN-DOORS: a Rustic - Barn doorway (a 4 m wall piece) and Rustic - Barn doors, like the double doors only larger, a medium barn door
    (about 10 to 12 ft) that a horse and the Small wagon drive through."""
    rows = data("data/items/structures.json")["structures"]
    bps = data("data/items/blueprints.json")["blueprints"]
    src = open("src/client/piece_look.gd", encoding="utf-8").read()
    w = float(re.search(r"const BARN_GAP_W := ([0-9.]+)", src).group(1))
    h = float(re.search(r"const BARN_GAP_H := ([0-9.]+)", src).group(1))
    wagon = rows["small_wagon"]
    check("R-BUILD-BARN-DOORS", rows["log_barn_doorway"]["opening"] == "barn" and float(rows["log_barn_doorway"]["footprint_x"]) == 4.0 and rows["rustic_barn_door"]["opening"] == "barn", "a 4 m barn doorway frame and barn doors that fit only it")
    check("R-BUILD-BARN-DOORS", all(bps[k].get("known") and int(bps[k].get("hammer", 1)) == 1 for k in ("log_barn_doorway", "rustic_barn_door")), "both are known hammer blueprints")
    check("R-BUILD-BARN-DOORS", 3.0 <= w <= 3.7 and 3.0 <= h <= 3.7 and w >= float(wagon.get("footprint_x", 1.4)) + 1.0, f"a medium barn door opening ({w} x {h} m: 10 to 12 ft), wide enough for the Small wagon")


def tent():
    """R-BUILD-TENT: a Tent, a camp shelter like the Lean-to, built with the hammer from materials (no kit), tall enough to stand on a bed inside."""
    row = data("data/items/structures.json")["structures"].get("tent", {})
    bp = [b for b in data("data/items/blueprints.json")["blueprints"].values() if b.get("structure") == "tent"]
    check("R-BUILD-TENT", row.get("shelter") and all(float(row.get(k, 0)) > 0 for k in ("half_x", "half_z", "height")), "the Tent is a shelter with a roof box (rain cover, bed spot)")
    check("R-BUILD-TENT", float(row.get("eave_m", 0)) >= 0.45 + 1.8 + 0.1 and float(row.get("height", 0)) >= float(row.get("eave_m", 0)), "a 1.8 m player standing on a bed (top 0.45 m) inside clears the eaves, the lowest of the roof (\"stand on top of the bed without hitting the your head on the roof\")")
    check("R-BUILD-TENT", len(bp) == 1 and bp[0].get("known") and not bp[0].get("retired") and any(c[0] == "hide" for c in bp[0]["cost"]), "a known hammer blueprint builds it from hides")


def bridges():
    """R-BUILD-BRIDGES: bridges as the design docs describe (building tiers plan s7, Dave 22 Oct 2026; his 24 Oct answer): a hammer blueprint
    that is a whole bridge, a deck 2 m wide and a 1 in 6 ramp at each end down to the ground, a ramp falling at most 5 m, cost by the metre."""
    rows = data("data/items/structures.json")["structures"]
    bridges = {k: r for k, r in rows.items() if isinstance(r, dict) and "bridge" in r}
    bps = [b for b in data("data/items/blueprints.json")["blueprints"].values() if isinstance(b, dict) and b.get("structure") in bridges]
    check("R-BUILD-BRIDGES", len(bridges) >= 1 and len(bps) == len(bridges) and all(b.get("known") and not b.get("retired") and b.get("per_m") for b in bps), "every bridge is a known hammer blueprint costed by the metre")
    check("R-BUILD-BRIDGES", all(float(r["bridge"]["width_m"]) == 2.0 and float(r["bridge"]["slope"]) == 6.0 and float(r["bridge"]["bury_m"]) == 1.0 for r in bridges.values()), "2 m wide, ramps 1 in 6 that run 1 m into the ground")
    check("R-BUILD-BRIDGES", all(float(r["bridge"]["max_drop_m"]) == 5.0 for r in bridges.values()), "\"make the poles 5 m long from the bottom of the bridge floor and make the ramps go down to whatever that same height is\"")
    sizes = {}
    for r in bridges.values():
        sizes.setdefault(r["bridge"]["tier"], set()).add(float(r["bridge"]["deck_m"]))
    check("R-BUILD-BRIDGES", all(sizes.get(t) == {5.0, 10.0, 20.0} for t in ("rustic", "refined", "sturdy")), "bridge blueprints in 5 m, 10 m and 20 m for each tier past Crude (the plan's sizes)")
    check("R-BUILD-BRIDGES", all(b.get("support_per_m") for b in bps if float(rows[b["structure"]]["bridge"]["deck_m"]) > float(rows[b["structure"]]["bridge"].get("max_free_m", 99.0))), "a bridge longer than its free span has supports, costed by the metre of their height")
    shared = (ROOT / "src/shared/bridge_rules.gd").read_text(encoding="utf-8")
    check("R-BUILD-BRIDGES", "under - g > float(c.get(\"max_drop_m\", 5.0))" in shared, "a support reaches at most 5 m below the deck (\"make the poles 5 m long from the bottom of the bridge floor\")")
    src = (ROOT / "src/stream/server_bridges.gd").read_text(encoding="utf-8")
    check("R-BUILD-BRIDGES", "BridgeRules.shape(c, at," in src and "_surface(at," in src, "the server works the ramps out from its own ground, never the client's")


def log_raft():
    """R-SEA-LOG-RAFT: the Log raft's speed is the wind's alone (no sprint): wind x hull drag x heading, capped about walking speed, nothing past
    45 degrees off downwind; X stops it at once, furls the sail and drops the anchor; placed with its anchor down; anchor up, it drifts."""
    rows = data("data/items/structures.json")["structures"]
    r = rows["log_raft"]["raft"]
    check("R-SEA-LOG-RAFT", float(r["max_off_wind_deg"]) == 45.0, "\"it can go across the wind upto 45deg from downwind\"")
    check("R-SEA-LOG-RAFT", 0.0 < float(r["hull_factor"]) < 1.0 and 2.5 <= float(r["top_mps"]) <= 4.0, "\"about the same as walking speed\": the hull cuts the wind's speed and the cap is about a walk")
    src = (ROOT / "src/stream/server_rafts.gd").read_text(encoding="utf-8")
    check("R-SEA-LOG-RAFT", "if absf(off) > float(c.get(\"max_off_wind_deg\", 45.0))" in src and "sprint" not in src.replace("no sprint", ""), "no speed but the wind's: no sprint, and nothing past 45 degrees off downwind")
    check("R-SEA-LOG-RAFT", "st[\"sail\"] = 0\n\t\t\t_live(id)[\"speed\"] = 0.0" in src, "\"pressing x instantly puts speed to zero, starts the animation of furling the sail and drops the anchor\"")
    check("R-SEA-LOG-RAFT", "\"raft\": {\"sail\": 0, \"anchor\": true}" in src, "\"when you place it the anchor is down so it doesnt float off\"")
    check("R-SEA-LOG-RAFT", "drift_share" in src and float(r["drift_share"]) > 0.0, "\"if the anchor is up it will drift\"")
    rules = (ROOT / "src/shared/placement_rules.gd").read_text(encoding="utf-8")
    held = (ROOT / "src/client/held_item.gd").read_text(encoding="utf-8")
    check("R-SEA-LOG-RAFT", "PlacementRules.boat_on_water(def, at," in src and "if is_nan(wet) or wet <= 0.0:" in rules and "PlacementRules.boat_on_water(raft_def, _blueprint_at," in held and "_blueprint.global_position.y = surface" in held, "\"it should be trying to place it on the waters surface and it should just need to be in water\": any depth, ghost on the surface")


def outrigged_canoe():
    """R-SEA-OUTRIGGED-CANOE: the canoe sails to within 45 degrees of the wind, much faster than the raft, is a hammer blueprint set on the water
    near the beach, and has its own store like a wagon and a deck to build on."""
    rows = data("data/items/structures.json")["structures"]
    c = rows["outrigged_canoe"]
    r = c["raft"]
    raft = rows["log_raft"]["raft"]
    check("R-SEA-OUTRIGGED-CANOE", float(r["max_off_wind_deg"]) == 135.0 and float(r["polar"][-1][0]) == 135.0, "\"this sail can sail 45 deg off that wind\" (135 degrees off downwind)")
    check("R-SEA-OUTRIGGED-CANOE", float(r["hull_factor"]) > float(raft["hull_factor"]) and float(r["top_mps"]) > float(raft["top_mps"]), "\"much faster than the raft because of its long sleek hull\"")
    check("R-SEA-OUTRIGGED-CANOE", float(r["near_land_m"]) > 0.0 and data("data/items/blueprints.json")["blueprints"]["outrigged_canoe"]["structure"] == "outrigged_canoe", "\"build this right on the water near the beach using a hammer to place the blueprint\"")
    check("R-SEA-OUTRIGGED-CANOE", int(c["slots"]) > 0 and float(r["store_kg"]) > 0.0, "\"it will actually have an inventory like a wagon\"")
    src = (ROOT / "src/stream/server_rafts.gd").read_text(encoding="utf-8")
    check("R-SEA-OUTRIGGED-CANOE", "polar_at(c[\"polar\"]" in src and "_land_near(at," in src, "the server uses the canoe's heading table and the near-the-beach rule")


def coop_tiers():
    """R-ANIMAL-COOP-TIERS: 30 slots and 5 more birds each of the seven tiers, the floor by the bird count; starving after 3 game days, one a day;
    pheasants and grouse lay; any plant food or worms feed a coop. R-ANIMAL-COOP-FORGIVING: a low-food warning."""
    coops = data("data/animals/coops.json")
    rows = data("data/items/structures.json")["structures"]
    tiers = coops["tiers"]
    check("R-ANIMAL-COOP-TIERS", [int(rows[k]["coop"]["hens"]) for k in tiers] == [5, 10, 15, 20, 25, 30, 35], "the seven tiers hold 5, 10, 15, 20, 25, 30 and 35 birds (\"5 more slots for birds\")")
    check("R-ANIMAL-COOP-TIERS", all(int(rows[k]["slots"]) == 30 for k in tiers), "every coop has 30 slots (\"it can just have 30 slots\")")
    first = rows[tiers[0]]["footprint_x"] * rows[tiers[0]]["footprint_z"]
    check("R-ANIMAL-COOP-TIERS", all(abs(rows[k]["footprint_x"] * rows[k]["footprint_z"] / first - (i + 1)) < 0.05 for i, k in enumerate(tiers)), "each tier's floor grows with its birds (\"by the math of bird numbers\")")
    check("R-ANIMAL-COOP-TIERS", all(1.0 <= float(rows[k]["coop"]["height"]) <= 1.5 for k in tiers), "the height grows only a little, at most 1.5 times (coordinator: a floor for the birds, not a tall coop)")
    check("R-ANIMAL-COOP-TIERS", int(coops["starve_h"]) == 72 and int(coops["die_every_h"]) == 24, "no food: after 3 game days one bird dies each game day")
    check("R-ANIMAL-COOP-TIERS", all(k in coops["lay"] for k in ("live_chicken", "live_pheasant", "live_grouse")), "chickens, pheasants and grouse lay (\"pheasant and grouse lay egss too\")")
    feed = coops["feeds"][coops["coop_feed"]]
    check("R-ANIMAL-COOP-TIERS", all(x in feed["ids"] for x in ("worm", "plant_fibre", "carrot", "berries")) and feed.get("gathered") is True and "_seed" in feed["suffix"], "worms, any seeds, plant materials, fruit and vegetables feed a coop")
    check("R-ANIMAL-COOP-FORGIVING", 0 < int(coops["low_food_h"]) <= int(coops["starve_h"]), "the owner is warned when a pen is low on food")


def coop_breeding():
    """R-ANIMAL-COOP-BREEDING: every bird has a sex (a hen and a male item of each kind), chicks and young birds never count against a coop's room,
    a game week (168 game hours) for each stage, every bird eats, grown birds over the room die one or two a game day."""
    coops = data("data/animals/coops.json")
    items = data("data/items/items.json")["items"]
    broods = coops["broods"]
    roles = ("hen", "male", "chick", "young_hen", "young_male")
    check("R-ANIMAL-COOP-BREEDING", all(broods[sp][r] in items and items[broods[sp][r]].get("live_of") == sp for sp in broods for r in roles), "each bird kind has a hen, a male, a chick and a young bird of each sex (\"they must have a sex like all birds\")")
    young = {broods[sp][r] for sp in broods for r in ("chick", "young_hen", "young_male")}
    check("R-ANIMAL-COOP-BREEDING", all(broods[sp]["male"] in coops["live"]["birds"] for sp in broods) and not young & set(coops["live"]["birds"]), "chicks and young birds never count against the coop's room (\"chicks are unlimited in coops\")")
    check("R-ANIMAL-COOP-BREEDING", int(coops["grow_h"]) == 168, "a chick is a young bird after one game week and grown after another (\"one week in game time\")")
    check("R-ANIMAL-COOP-BREEDING", 0 < float(coops["eat_share"]["chick"]) <= 1 and 0 < float(coops["eat_share"]["young"]) <= 1, "chicks and young birds eat too (\"they all also consume food\")")
    check("R-ANIMAL-COOP-BREEDING", int(coops["crowd_die_every_h"]) == 24 and 0 < float(coops["crowd_two_chance"]) <= 1, "over the room one or two die each game day (\"one or two dying each day\")")
    check("R-ANIMAL-COOP-BREEDING", "rabbit" not in broods, "rabbits have no sex: they breed by R-ANIMAL-RABBIT-BREEDING, not as birds")


def rabbit_breeding():
    """R-ANIMAL-RABBIT-BREEDING: rabbits breed in a cage with no sex, any two enough; the young eat and grow up; a full cage simply stops breeding."""
    coops = data("data/animals/coops.json")
    items = data("data/items/items.json")["items"]
    row = coops["litters"]["live_rabbit"]
    check("R-ANIMAL-RABBIT-BREEDING", row["young"] in items and items[row["young"]].get("live_of") == "rabbit" and "live_rabbit" in coops["live"]["rabbits"], "a rabbit cage's rabbits have young (Young rabbit)")
    check("R-ANIMAL-RABBIT-BREEDING", "live_rabbit_buck" not in items and not any(k.startswith("live_rabbit_") for k in items), "no sex for rabbits (\"we can leave sex out of the rabbits. you just need two of them\")")
    check("R-ANIMAL-RABBIT-BREEDING", int(row["every_h"]) > 0 and int(row["size"][0]) >= 1 and int(row["grow_h"]) > 0 and 0 < float(coops["eat_share"]["young"]) <= 1, "the young are born while fed, eat and grow up")
    check("R-ANIMAL-RABBIT-BREEDING", "crowd" not in json.dumps(row), "a full cage simply stops breeding: no deaths from crowding (coordinator's pick)")


def tame_feeding():
    """R-ANIMAL-TAME-FEEDING: every animal kind can be tamed by feeding (a row in taming.json, people excepted), and the kind sets how hard:
    a bear or moose takes at least 10 times the chicken's fed days; no row tames by force."""
    tame = data("data/animals/taming.json")
    kinds = tame["kinds"]
    species = data("data/animals/animals.json")["species"]
    missing = sorted(s for s in species if s not in kinds and s not in tame.get("never", {}))
    check("R-ANIMAL-TAME-FEEDING", not missing, f"every animal kind has a taming row (missing {missing})")
    hard = min(float(kinds[k]["days"]) for k in ("bear", "black_bear", "moose"))
    check("R-ANIMAL-TAME-FEEDING", hard >= 10.0 * float(kinds["chicken"]["days"]), f"a bear or moose takes 10x the chicken's fed days or more ({hard} vs {kinds['chicken']['days']})")
    check("R-ANIMAL-TAME-FEEDING", all(r.get("eats") for r in kinds.values()), "every kind is tamed by food it eats (Dave: \"I don't want to use violent taming\")")


def trade_buys_all():
    """R-TRADE-BUYS-ALL: Hob makes a deal for anything in the pack: he buys every item kind but coins, and every item a pack can hold has a
    price (structures are built, not carried; water and rotten food are worth nothing)."""
    worthless = {"water", "pilgrims_cup_water", "sea_water", "rotten_food"}
    rows = {**data("data/items/items.json")["items"], **data("data/items/gathered.json")["items"]}
    groups = set(data("data/items/wood_species.json")["ingredient_groups"])   # a recipe's "any of" id, never in a pack itself
    kinds = {r.get("kind") for r in rows.values()} - {"coin"}
    buys = set(data("data/npcs/shops.json")["hob"]["buys"])
    check("R-TRADE-BUYS-ALL", "all" in buys or kinds <= buys, f"Hob buys every kind but coins (missing {sorted(kinds - buys)})")
    unpriced = sorted(k for k, r in rows.items() if not r.get("retired") and r.get("kind") != "structure" and k not in worthless and k not in groups and int(r.get("value", 0)) <= 0)
    check("R-TRADE-BUYS-ALL", not unpriced, f"every item a pack holds has a price ({len(unpriced)} without: {unpriced[:8]})")
    gathered = data("data/items/gathered.json")["items"]
    trade = data("data/items/coins.json")["trade"]
    for berry, size in (("raspberries", 250), ("blueberries", 250), ("cherries", 20)):
        row = gathered[berry]
        value = int(row["value"])
        paid, asked = int(value * float(trade["buy_discount"]) + 0.0001), math.ceil(value * float(trade["sell_markup"]) * float(trade["stock"]["supply_min"]) - 0.0001)
        check("R-TRADE-BUYS-ALL", row.get("lot_name") == "bowl" and int(row["sell_lot"]) == size, f"{berry} go by the bowl of {size} (sell_lot {row.get('sell_lot')})")
        check("R-TRADE-BUYS-ALL", paid == 2 and asked == 5, f"Hob pays 2 copper a bowl of {berry} and asks 5 off a full shelf (pays {paid}, asks {asked})")
        check("R-TRADE-BUYS-ALL", berry in data("data/npcs/shops.json")["hob"]["stock"], f"Hob sells bowls of {berry}")


def trade_shelf_min():
    """R-TRADE-SHELF-MIN: every item a trader stocks holds at least 4 and refills at least 2 a game day (server_trade.gd _rule floors every row)."""
    stock = data("data/items/coins.json")["trade"]["stock"]
    check("R-TRADE-SHELF-MIN", int(stock.get("shelf_min", 0)) >= 4 and float(stock.get("shelf_min_per_day", 0)) >= 2, f"shelf floor 4, refill floor 2 a game day ({stock.get('shelf_min')}, {stock.get('shelf_min_per_day')})")
    hob = data("data/npcs/shops.json")["hob"]
    low = sorted(i for i, r in hob.get("stock_rules", {}).items() if int(r[0]) < 4)
    check("R-TRADE-SHELF-MIN", not low and "simple_backpack" in hob["stock"], f"Hob's own rows hold at least 4 and he sells the Simple backpack (below 4: {low})")
    items = data("data/items/items.json")
    items = items.get("items", items)
    live = {i for i, r in items.items() if isinstance(r, dict) and not r.get("retired")} | {i for i, r in data("data/items/gathered.json").get("items", {}).items() if isinstance(r, dict) and not r.get("retired")}
    dead = sorted(f"{k}:{i}" for k, v in data("data/npcs/shops.json").items() if isinstance(v, dict) for i in v.get("stock", []) if i not in live)
    check("R-TRADE-SHELF-MIN", not dead, f"every item a trader stocks is a live item, not retired or missing (#3007; found: {dead})")
    trade = data("data/items/coins.json")["trade"]
    check("R-TRADE-SHELF-MIN", float(trade["min_sell"]) > float(trade["max_buy"]), "the floor changes no price: his asking floor stays above his paying cap (min_sell > max_buy)")


def beast_master():
    """R-TRADE-BEAST-MASTER: one vendor is a beast master with her own work animals and 2 or 3 tame animals for sale in her pen."""
    shop = data("data/npcs/shops.json")["wren"]
    items = data("data/items/items.json")["items"]
    kinds = data("data/animals/taming.json")["kinds"]
    beasts = [i for i in shop["stock"] if "beast_of" in items.get(i, {})]
    start = sum(float(shop.get("start", {}).get(i, shop["stock_rules"][i][0])) for i in beasts)
    check("R-TRADE-BEAST-MASTER", "pen" in shop and 2 <= start <= 3, f"Wren's pen holds 2 or 3 animals for sale at first sight ({start})")
    check("R-TRADE-BEAST-MASTER", all(items[i]["beast_of"] in kinds and int(items[i].get("value", 0)) > 0 for i in beasts), f"every animal she sells can be tame and has a price ({beasts})")
    carts = [w for w in data("data/npcs/camp.json")["caravan"]["wagons"] if "wren" in w["owners"]]
    check("R-TRADE-BEAST-MASTER", bool(carts) and int(carts[0].get("draft_n", 0)) >= 1, "she has her own work animals at her cart")


def pit_kits():
    """R-HUNT-PIT-KITS: a pit trap is made at the workbench from a wooden shovel (used up), sticks, a lot of twine and thousands of leaves; set
    down it digs its own square pit; Small, Large and Huge, each also spiked (the spiked ones kill what falls in)."""
    recipes = data("data/items/recipes.json")["recipes"]
    kinds = data("data/animals/traps.json")["kinds"]
    sets = {"pit_cover": "pit_trap_set", "pit_large": "pit_large_set", "pit_huge": "pit_huge_set", "pit_spiked": "pit_spiked_set", "pit_spiked_large": "pit_spiked_large_set", "pit_spiked_huge": "pit_spiked_huge_set"}
    for kit, kind in sets.items():
        needs = dict((a, b) for a, b in recipes[kit]["needs"])
        check("R-HUNT-PIT-KITS", needs.get("wooden_shovel") == 1 and needs.get("stick", 0) > 0 and needs.get("twine", 0) >= 10 and needs.get("leaves", 0) >= 2000, f"{kit}: a wooden shovel (used up), sticks, twine and thousands of leaves ({needs})")
        row = {**kinds["pit_trap_set"], **kinds.get(kinds[kind].get("like", ""), {}), **kinds[kind]}
        check("R-HUNT-PIT-KITS", float(row.get("pit_w_m", 0)) > 0 and float(row.get("depth_min_m", 0)) <= float(row.get("pit_d_m", 0)) <= float(row.get("depth_max_m", 0)), f"{kind} digs its own pit, deep enough and no deeper than an animal will drop ({row.get('pit_w_m')} x {row.get('pit_d_m')} m)")
        check("R-HUNT-PIT-KITS", bool(row.get("spiked", False)) == ("spiked" in kit), f"{kind}: only the spiked pit traps kill what falls in")
    widths = [float({**kinds["pit_trap_set"], **kinds[k]}.get("pit_w_m", 0)) for k in ("pit_trap_set", "pit_large_set", "pit_huge_set")]
    check("R-HUNT-PIT-KITS", widths == sorted(widths) and len(set(widths)) == 3 and kinds["pit_huge_set"]["species_weight"].get("elephant", 0) > 0, f"three sizes, the Huge for elephants ({widths})")
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-HUNT-PIT-KITS", "func _dig_pit(" in src and "_traps.needs_dig(spot" in src and "func _pit_piles(" in src, "placing a pit trap digs its pit and lays the spoil in piles behind the player")


def log_piles():
    """R-RES-LOG-PILES: a log a player sets down with the reticle on a log or pile of its kind joins it (Dave 12 Dec); a run without limit."""
    cfg = data("data/items/drops.json")["log_pile"]
    check("R-RES-LOG-PILES", set(cfg) == {"aim_m"} and float(cfg["aim_m"]) >= 10.0, "no slope, still or reach rule: only the aim reach (drops.json log_pile, Dave 12 Dec)")
    pile = (ROOT / "src/shared/log_pile.gd").read_text(encoding="utf-8")
    check("R-RES-LOG-PILES", "return Vector3(0.0, r + float(g.y) * r * NEST, (float(g.x) + float(g.y) * 0.5) * 2.0 * r)" in pile and "const CAP := 60000" in pile, "the first log keeps its own spot; the rest lie beside it along its turn, a run without limit (Dave 10 Dec)")
    items = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-RES-LOG-PILES", "var joined: int = _join_aimed_log(peer, number, amount, aim, inv.inst_of(slot))" in items and "if _join_aimed_log(peer, number, 1, aim, inv.inst_of(slot)) == 0:" in items and "return _loose_log(it) and int(it[\"count\"]) < 2" in items, "a drop and a shoulder lay join the aimed log; a pile does not roll")
    view = (ROOT / "src/client/inventory_view.gd").read_text(encoding="utf-8")
    check("R-RES-LOG-PILES", view.count("_aimed_log(") >= 3, "the client sends the log or pile the reticle is on with a drop and a shoulder lay")


def mine_shafts():
    """R-RES-MINE-SHAFTS: a Mine shaft is a hammer piece (no kit shown), a guide you dig out by hand; the next snaps on turned and tilted up to 5
    degrees; side tunnels; finished at 10% or less left; its timbers hold the ground from placing (the Beam's support)."""
    bp = [r for r in data("data/items/blueprints.json")["blueprints"].values() if isinstance(r, dict) and r.get("structure") == "mine_shaft"]
    row = data("data/items/structures.json")["structures"]["mine_shaft"]
    mine = row["mine"]
    beam = data("data/items/structures.json")["structures"]["timber_set"]["support"]
    check("R-RES-MINE-SHAFTS", len(bp) == 1 and int(bp[0].get("hammer", 0)) >= 1 and "kit" not in bp[0]["name"].lower(), "placed with the hammer, named Mine shaft (no kit)")
    check("R-RES-MINE-SHAFTS", float(mine["turn_max_deg"]) == 5.0 and bool(mine["sides"]) and float(mine["done_left"]) == 0.1, "up to 5 degrees a section, side tunnels, done at 10% left")
    check("R-RES-MINE-SHAFTS", 0.0 < float(mine["pitch_max_deg"]) <= 35.0, "every tunnel is walkable: tilt capped well under the 45 degree slide slope")
    check("R-RES-MINE-SHAFTS", not any("ladder" in str(k).lower() or "vertical" in str(k).lower() for k in mine), "no straight-down ladder shafts (Dave 4 Dec 2026: no)")
    sup = dict(row.get("support", {}))
    check("R-RES-MINE-SHAFTS", {k: v for k, v in sup.items() if k != "reach_m"} == {k: v for k, v in beam.items() if k != "reach_m"} and float(sup.get("reach_m", 0)) >= float(mine["len_m"]),
          "its timbers hold the ground as a Beam does, from placing (DESIGN_IDEAS.md 11.2), over its whole length (QA #92: 20 m sections)")
    check("R-RES-MINE-SHAFTS", float(mine["len_m"]) >= 20.0 and float(mine["w_m"]) >= 6.0 and all(c[0] in ("lumber", "log") for c in bp[0]["cost"]),
          "a section at least 20 m long and 6 m wide, built from planks or logs only (Dave 8 Dec 2026, QA #92)")
    src = (ROOT / "src/stream/server_mines.gd").read_text(encoding="utf-8")
    check("R-RES-MINE-SHAFTS", "MineShaft.clamp_dig(" in src and "_rebuild_supports()" in src, "a dig in the guide is kept to the box; supports are filed at placing")
    items = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-RES-MINE-SHAFTS", items.count("_mines.guide_at(_peer_pos") == 2 and "_mines.recount_near(" in items, "the walls hold a dig only while the player stands in the guide; from outside it is ordinary digging")
    mv = data("data/items/boulders.json")["distribution"]["mine_veins"]
    check("R-RES-MINE-SHAFTS", abs(float(mv.get("ore_slower", 0)) - 0.2) < 1e-6 and "_mines.spare_ore(" in items and "func _slow_for_ore(" in src, "dirt and rock dig about 20% faster than ore; a shovel leaves the ore standing for a pick")


def copper_in_tin_layer():
    """R-RES-COPPER-TIN (Dave 4 Dec 2026): where tin is found there are lots of bigger copper boulders, and stone boulders bigger still."""
    b = data("data/items/boulders.json")
    dist, shared, layer = b["distribution"], b["ore_rocks"], b["copper_rocks"].get("tin_layer", {})
    check("R-RES-COPPER-TIN", bool(dist.get("copper_under_tin")) and float(dist.get("copper_tin_layer_sources", 1)) > 1.0, "copper's area holds all of tin's, and copper sources are commoner there")
    check("R-RES-COPPER-TIN", float(layer.get("chance_x", 1)) > 1.0 and float(layer.get("radius_max", 0)) > float(shared["radius_max"]), "copper rocks in the tin layer are commoner and bigger than elsewhere")
    sizes = b.get("rock_sizes", {})
    stone_top = 0.5 * float(sizes["d_max"][1]) if sizes.get("d_max") else float(b["radius_max"]) * float(dist["boulder_journey_size"][1])   # rock sizes by exposure (Dave 25 Dec 2026, ROCKS_PLAN.md 3.3)
    check("R-RES-COPPER-TIN", stone_top > float(layer.get("radius_max", 0)), f"stone boulders inland grow bigger still ({stone_top:.2f} m against copper {layer.get('radius_max')} m)")
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-RES-COPPER-TIN", 'cfg.get("tin_layer", {})' in src and "copper_under_tin" in (ROOT / "src/stream/resource_context.gd").read_text(encoding="utf-8"), "the server and the landscape read the tin layer")


def pit_fall():
    """R-HUNT-PIT-FALL: any animal that steps on a pit trap's cover falls in (no roll); big game breaks the cover, a small one falls through
    and the cover stays; a pit trap set down near an open pit goes over it and digs nothing."""
    kinds = data("data/animals/traps.json")["kinds"]
    check("R-HUNT-PIT-FALL", bool(kinds["pit_trap_set"].get("falls_in", False)), "a pit trap's cover takes whatever steps on it (falls_in)")
    src = (ROOT / "src/stream/server_traps.gd").read_text(encoding="utf-8")
    items = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-HUNT-PIT-FALL", "func find_hole(" in src and "_traps.find_hole(spot" in items, "a pit trap set down near an open pit goes over it")
    check("R-HUNT-PIT-FALL", "elif big:" in src, "only big game breaks the cover")


def stealth_gear():
    """R-CLOTH-STEALTH-GEAR: every fabric has a noise and look row; metal is loud, fibre quiet crawling, anything named stealth plain and
    quiet; the ghillie suit, soft boots, Stealthy (x0.8 protection) and Studded (x1.3) leather sets exist with their rows."""
    st = data("data/items/clothing.json")["stealth"]
    items = data("data/items/items.json")["items"]
    fabrics = {row.get("fabric") for row in items.values() if row.get("fabric")}
    check("R-CLOTH-STEALTH-GEAR", all(f in st["fabrics"] for f in fabrics), "every worn fabric has a stealth row")
    check("R-CLOTH-STEALTH-GEAR", st["fabrics"]["metal"][0] > 1.0 and st["fabrics"]["plant"][2] < 1.0 < st["fabrics"]["plant"][0], "metal is loud; fibre is loud walking and quiet crawling")
    check("R-CLOTH-STEALTH-GEAR", st["items"]["ghillie_suit"][2] < 1.0 < st["items"]["ghillie_suit"][0] and st["items"]["ghillie_suit"][3] < 1.0, "the ghillie suit: loud walking, quiet crawling, hard to see")
    check("R-CLOTH-STEALTH-GEAR", max(st["items"]["soft_boots"][:3]) < 1.0, "soft boots are quiet")
    for piece in ("jerkin", "cap", "trousers", "boots", "gloves"):
        base = items["leather_" + piece]["protect"]
        quiet, studs = items["stealthy_leather_" + piece], items["studded_leather_" + piece]
        check("R-CLOTH-STEALTH-GEAR", all(abs(quiet["protect"][m] - base[m] * 0.8) < 0.002 and abs(studs["protect"][m] - base[m] * 1.3) < 0.002 for m in base), "%s: stealthy x0.8, studded x1.3 of leather" % piece)
    for id_, row in items.items():
        if row.get("slot") and "stealth" in row.get("name", "").lower():
            values = st["items"].get(id_, [])
            check("R-CLOTH-STEALTH-GEAR", row.get("fabric") != "metal" and len(values) == 6 and max(values[:4]) <= 1.0 and values[5] <= 1.0, "%s is labelled stealth: plain and quiet" % id_)


def rabbit_size():
    """R-ANIMAL-RABBIT-SIZE: an adult rabbit is wild hare sized (50 to 70 cm long, a whole one 3 to 5 kg)."""
    models = data("data/animals/models.json")["species"]["rabbit"]
    check("R-ANIMAL-RABBIT-SIZE", 0.5 <= float(models["length_m"]) <= 0.7, "an adult rabbit is drawn 0.5 to 0.7 m long (%s)" % models["length_m"])
    check("R-ANIMAL-RABBIT-SIZE", 0.5 <= float(data("data/animals/carcass.json")["species"]["rabbit"]["len"]) <= 0.7, "the code-built rabbit body matches")
    check("R-ANIMAL-RABBIT-SIZE", 3.0 <= float(data("data/items/weights.json")["by_id"]["whole_rabbit"]) <= 5.0, "a whole rabbit weighs 3 to 5 kg")


def stick_live():
    """R-HUNT-STICK-LIVE: the stick trap gives live animals, two at most in hand, no tool while holding one, Use kills it."""
    live = data("data/animals/traps.json")["kinds"]["bird_trap_set"].get("live_items", {})
    items = data("data/items/items.json")["items"]
    check("R-HUNT-STICK-LIVE", all(sp in live for sp in ("rabbit", "pheasant", "grouse", "chicken")), "the stick trap keeps rabbits, pheasants, grouse and chickens alive")
    check("R-HUNT-STICK-LIVE", all(items.get(i, {}).get("live_of") == sp for sp, i in live.items()), "each live item names its animal (live_of)")
    check("R-HUNT-STICK-LIVE", all(items.get(items.get(i, {}).get("kill_to", ""), None) for sp, i in live.items() if sp != "chicken"), "each live catch is killed into a whole item (kill_to)")
    carry = (ROOT / "src/shared/carry_rules.gd").read_text(encoding="utf-8")
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-HUNT-STICK-LIVE", "const LIVE_MAX := 2" in carry, "two live animals at most, one in each hand")
    check("R-HUNT-STICK-LIVE", "CarryRules.live_count(inv, table) > 0" in src, "no tool or weapon works while a live animal is held")


def haul_sleighs():
    """R-HAUL-SLEIGHS: the Small sleigh hauls small goods and no logs; the Log sleigh holds 7 logs only (QA #127, 10 Dec) and shows each one."""
    st = data("data/items/structures.json")["structures"]
    small, logs = st["small_log_sled"], st["log_sleigh"]
    log_kg = float(data("data/items/weights.json")["by_id"]["log"])
    check("R-HAUL-SLEIGHS", data("data/items/items.json")["items"]["small_log_sled"]["name"] == "Small sleigh", "the small sled is called the Small sleigh")
    check("R-HAUL-SLEIGHS", "takes" not in small and 0 < float(small.get("each_max_kg", 0)) < log_kg, "the Small sleigh takes anything small (each_max_kg below a log's weight), so no logs")
    check("R-HAUL-SLEIGHS", logs.get("takes") == ["log"] and int(logs.get("max_units", 0)) == 7, "the Log sleigh holds only logs, 7 of them")
    check("R-HAUL-SLEIGHS", float(logs["footprint_z"]) > float(small["footprint_z"]) and float(logs["footprint_x"]) > float(small["footprint_x"]), "the Log sleigh is much bigger")
    items = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    look = (ROOT / "src/client/piece_look.gd").read_text(encoding="utf-8")
    check("R-HAUL-SLEIGHS", 'or int(bin_def.get("max_units", 0)) > 0' in items and "static func show_load(" in look, "the Log sleigh sends its fill and draws one log for each it holds")
    view = (ROOT / "src/client/inventory_view.gd").read_text(encoding="utf-8")
    check("R-HAUL-SLEIGHS", "return _load_shoulder(peer, inv, aim)" in items and "var aim: int = _aimed_vehicle()" in view, "Q with shoulder logs aimed at a sleigh or wagon loads them (Dave 12 Dec)")


def pickup_reticle():
    """R-CTRL-PICKUP-RETICLE: E picks up only what the reticle is on; nothing when it is on nothing; held E never sweeps what lies around."""
    view = (ROOT / "src/client/inventory_view.gd").read_text(encoding="utf-8")
    harvest = (ROOT / "src/client/harvest.gd").read_text(encoding="utf-8")
    check("R-CTRL-PICKUP-RETICLE", "return ids[aimed] if aimed >= 0 else 0" in view, "no reticle item: no pick-up (never the nearest)")
    check("R-CTRL-PICKUP-RETICLE", "func sweep_target(" not in view and "sweep_target(" not in harvest and "sweep_pick(" not in harvest, "held E has no sweep of the items around")
    check("R-CTRL-PICKUP-RETICLE", "for c in found:\n\t\tif c[\"ok\"]:\n\t\t\t_pick(c)" not in harvest, "tap never picks a plant beside the reticle")


def haul_no_breakaway():
    """R-HAUL-NO-BREAKAWAY: no vehicle has a slope cap; the handle never slips; a rise slows the cart by the puller's strength, fitness and Athleticism."""
    st = data("data/items/structures.json")["structures"]
    vehicles = {k: v["vehicle"] for k, v in st.items() if isinstance(v, dict) and isinstance(v.get("vehicle"), dict)}
    check("R-HAUL-NO-BREAKAWAY", vehicles and all("slope_max" not in v and float(v.get("climb_grade", 0)) > 0 for v in vehicles.values()), "no vehicle has slope_max; each has a climb_grade")
    carts = (ROOT / "src/stream/server_carts.gd").read_text(encoding="utf-8")
    client = (ROOT / "scenes/terrain_client/terrain_client.gd").read_text(encoding="utf-8")
    check("R-HAUL-NO-BREAKAWAY", "Too steep for the" not in carts and "You lose hold of the" not in carts, "the server never refuses a slope or slips the handle")
    check("R-HAUL-NO-BREAKAWAY", all(k in carts for k in ('"strength"', '"fitness"', '"athletics"', "static func climb_factor(")), "the climb uses strength, fitness and Athleticism")
    check("R-HAUL-NO-BREAKAWAY", "func _cart_tether(" in client, "the client holds the puller within the handle's reach")


def gather_from_view():
    """R-CTRL-GATHER-FROM-VIEW: held E off an item and auto pickup start where the view meets the ground (within 4 m of the eyes), else the feet, out to 2 m."""
    cfg = data("data/items/interact.json")
    client = (ROOT / "scenes/terrain_client/terrain_client.gd").read_text(encoding="utf-8")
    view = (ROOT / "src/client/inventory_view.gd").read_text(encoding="utf-8")
    check("R-CTRL-GATHER-FROM-VIEW", float(cfg.get("gather_radius_m", 0)) == 2.0, "the gather reaches 2 m from its start")
    check("R-CTRL-GATHER-FROM-VIEW", "const VIEW_GROUND_M := 4.0" in client and "func _view_ground(" in client, "the view's ground point counts within 4 m of the eyes")
    check("R-CTRL-GATHER-FROM-VIEW", "func gather_from(" in view and "gather_from(), Interact.gather_radius_m()" in view, "auto pickup starts from the same point")


def garden_level():
    """R-FARM-GARDEN-LEVEL: a garden is tilled only once its beds are level; one that cannot be levelled is not tilled."""
    items = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-FARM-GARDEN-LEVEL", "var off: String = _garden_off_level(job, worked)" in items, "the garden job checks its beds are level before tilling")
    check("R-FARM-GARDEN-LEVEL", "tilled as it lies" not in items, "no garden is tilled over unlevelled ground")


def wild_carrot():
    """R-FARM-WILD-CARROT: wild carrots and turnips in patches, 30 percent seed plants (the same look 20 percent bigger): fresh ones give food and no seed,
    seed ones 200 seed and no food; garden carrots and turnips left into a second year give 200 seed a plant."""
    flora = {e["name"]: e for e in data("data/tables/flora.json")["entries"]}
    drops = data("data/items/drops.json")
    crops = data("data/items/crops.json")["crops"]
    for seed_kind, food in (("wild_carrot", "wild_carrot_roots"), ("wild_turnip", "turnip")):
        old, young = flora[seed_kind], flora[seed_kind + "_young"]
        check("R-FARM-WILD-CARROT", old["patch"]["mix"][0] == seed_kind + "_young" and abs(float(old["patch"]["mix"][1]) - 0.7) < 0.01 and young.get("mixed_in") == seed_kind,
              f"{seed_kind}: 30 percent of a patch are seed plants")
        check("R-FARM-WILD-CARROT", young["model"] == old["model"] and abs(float(old["height_m"][1]) / float(young["height_m"][1]) - 1.2) < 0.03,
              f"{seed_kind}: a seed plant is the same look 20 percent bigger")
        check("R-FARM-WILD-CARROT", seed_kind + "_young" not in drops["seed_drops"] and drops["harvest_yield"][seed_kind + "_young"]["item"] == food,
              f"{seed_kind}: a fresh one gives {food} and no seed")
        row = drops["seed_drops"][seed_kind]
        check("R-FARM-WILD-CARROT", seed_kind not in drops["harvest_yield"] and not old["yields"] and row.get("always") and row["rows"][0][1] == 200,
              f"{seed_kind}: a seed plant gives 200 seed, always, and no food")
    sizes = flora["wild_carrot"]["patch"]["count_sizes"]
    check("R-FARM-WILD-CARROT", min(r[0] for r in sizes) <= 5 and 20 <= max(r[1] for r in sizes) <= 50, f"carrot patches of 2 to 50 plants ({sizes})")
    check("R-FARM-WILD-CARROT", flora["wild_carrot"]["per_hectare"].get("temperate_grassland", 0) > 5 * flora["wild_carrot"]["per_hectare"].get("temperate_forest", 0), "carrots mostly in meadows, very rare in dense forest")
    for crop in ("carrot", "turnip"):
        check("R-FARM-WILD-CARROT", crops[crop]["second_year"]["seeds_per_plant"] == 200, f"a garden {crop} left into its second year gives 200 seed a plant")


def seed_chance():
    """R-FARM-SEED-CHANCE: a wild plant has seed 30 percent of the time, shared by its neighbours; grains, fruit and berries always."""
    drops = data("data/items/drops.json")
    cfg = drops["seed_chance"]
    check("R-FARM-SEED-CHANCE", abs(float(cfg["chance"]) - 0.3) < 0.001 and 0.5 <= float(cfg["follow"]) < 1.0, f"30 percent, neighbours mostly agree ({cfg['chance']}, follow {cfg['follow']})")
    rows = drops["seed_drops"]
    fruit = set(drops.get("berry_yield", {})) | {"hawthorn", "sea_buckthorn", "wild_banana", "prickly_pear", "drakethorn", "sunberry", "sleetberry", "wild_rose"}
    for species in ["tall_grass", "flax"] + sorted(s for s in fruit if s in rows):
        check("R-FARM-SEED-CHANCE", rows[species].get("always") is True, f"{species} always seeds (grain or fruit)")
    check("R-FARM-SEED-CHANCE", not rows["dandelion"].get("always"), "an ordinary wild plant (dandelion) takes the chance")
    items = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-FARM-SEED-CHANCE", 'not bool(def.get("always", false)) and not has_seed(species_name, flora_key, at)' in items, "the server rolls the chance on wild seed rows")


def dig_level():
    """R-WATER-DIG-LEVEL: the live dig regions hold a water cell's surface through a dig or fill, so a dug river bed is deeper water, not a hole."""
    live = (ROOT / "src/sullivan_water/live/dig_windows.gd").read_text(encoding="utf-8")
    coord = (ROOT / "src/sullivan_water/freshwater/terrain_water_edit_coordinator.gd").read_text(encoding="utf-8")
    check("R-WATER-DIG-LEVEL", "coordinator.hold_level_m = LEVEL_M" in live, "the live dig regions hold the water's surface through digs")
    check("R-WATER-DIG-LEVEL", "_hold(held)" in coord, "the edit coordinator puts held cells back at their old surface")


def craft_quality():
    """R-ITEM-CRAFT-QUALITY: a crafted tool, weapon or armour piece rolls a percent bonus that rises with the Crafting skill (below zero for a beginner), applied to
    damage or armour, durability and sharpness."""
    c = data("data/items/smithing.json")["craft"]
    rules = (ROOT / "src/shared/smithing_rules.gd").read_text(encoding="utf-8")
    server = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-ITEM-CRAFT-QUALITY", set(c.get("roll_kinds", [])) == {"tool", "weapon"} and c.get("roll_points") == [[0, -50, -50], [24, -10, 10], [100, 50, 100]] and 'entry.get("protect"' in rules, "tools, weapons and armour roll -50 % at skill 0, -10 to +10 % at 24, +50 to +100 % at 100 (Dave 11 Dec)")
    check("R-ITEM-CRAFT-QUALITY", server.count("SmithingRules.qual_mult(") >= 3 and "qual_mult(item_inst)))" in rules, "the bonus raises damage, armour and slower dulling")
    check("R-ITEM-CRAFT-QUALITY", c.get("qual_value") == 0.75 and 'float(c.get("qual_value", 0.0)) * float(item_inst.get("qual", 0)) / 100.0' in rules, "people pay the bonus % x 0.75 (Dave 22 Dec)")


def sawmill_wheel():
    """R-CRAFT-SAWMILL-WHEEL: the first water wheel runs a sawmill: the Sawmill is a known hammer blueprint that costs a Water wheel, stands with
    its wheel over running water and saws logs into planks and boards."""
    bp = data("data/items/blueprints.json")["blueprints"]["saw_mill"]
    st = data("data/items/structures.json")["structures"]["saw_mill"]
    recipes = data("data/items/recipes.json")["recipes"]
    check("R-CRAFT-SAWMILL-WHEEL", bp.get("known") and not bp.get("retired") and any(c[0] == "water_wheel" for c in bp["cost"]) and "needs_running_water" in st, "the Sawmill is built with a Water wheel over running water")
    check("R-CRAFT-SAWMILL-WHEEL", all(recipes[k].get("station") == "saw_mill" and not recipes[k].get("retired") for k in ("lumber", "hardwood_board")), "it saws logs into planks and hardwood boards")
    w = st["needs_running_water"]
    check("R-CRAFT-SAWMILL-WHEEL", w["from"][0] == w["to"][0] and w["from"][1] != w["to"][1] and min(abs(w["from"][1]), abs(w["to"][1])) > st["footprint_z"] / 2, "its wheel stands beside the long side with its axle into the building (the span along z)")
    mid = (w["from"][1] + w["to"][1]) / 2
    check("R-CRAFT-SAWMILL-WHEEL", "wheel.position = Vector3(0.0, 1.0, %s)" % mid in (ROOT / "src/client/piece_look.gd").read_text(), "the drawn wheel stands on the middle of its water span")
    check("R-CRAFT-SAWMILL-WHEEL", "_process" in (ROOT / "src/client/mill_motion.gd").read_text() and "MillMotion" in (ROOT / "src/client/piece_look.gd").read_text(), "the wheel turns and the saw moves")


def comfort_rest():
    """R-COMFORT-REST: lying over a bed or sitting on a seat gives the comfort point."""
    src = (ROOT / "src/stream/server_items.gd").read_text()
    check("R-COMFORT-REST", '"Lying on a bed or resting in a chair", int(pts.get("on_bed", 1)), on_good_bed(peer) or _on_seat(peer)' in src, "the comfort line counts a bed or a seat")
    check("R-COMFORT-REST", "func _over_piece(" in src and "or _over_piece(it, here)) and d < best_d" in src, "a player anywhere over the bed is on it")


def dragon_talk():
    """R-CREATURE-DRAGON-TALK: the dragons talk, greet, never flee from players and scold a blow without fighting."""
    sp = data("data/animals/animals.json")["species"]
    voices = data("data/npcs/voices.json")["voices"]
    for k in ("gold_dragon", "silver_dragon"):
        t = sp[k].get("talker", {})
        tree = ROOT / "data/npcs/dialogue" / (t.get("id", "-") + ".json")
        check("R-CREATURE-DRAGON-TALK", t and t["id"] in voices and float(voices[t["id"]].get("pitch", 1.0)) < 0.85 and tree.exists(), "%s talks, with a deep voice of its own" % k)
        if tree.exists():
            barks = json.loads(tree.read_text())["barks"]
            check("R-CREATURE-DRAGON-TALK", barks.get("hello") and barks.get("scold"), "%s says hello and scolds" % k)
    gold = json.loads((ROOT / "data/npcs/dialogue/aurathrax.json").read_text())
    check("R-CREATURE-DRAGON-TALK", gold["roots"][0].get("if") == {"napping": True}, "the Gold talks properly when found napping")
    src = (ROOT / "src/stream/server_animals.gd").read_text()
    check("R-CREATURE-DRAGON-TALK", 'talkers.struck(' in src and 'never skittish of a player' in src, "a blow is scolded, not fought, and players never scare them")


def blueberry_bush():
    """R-FARM-BLUEBERRY: sown in autumn, first summer half, then 1500 to 6000 berries a bush in one pick."""
    b = data("data/items/crops.json")["crops"]["blueberry"]
    check("R-FARM-BLUEBERRY", b.get("sow_seasons", [b.get("sow_season")]) == ["autumn"] and b.get("perennial") and int(b.get("regrow_days", 0)) > 0, "a blueberry is sown in autumn and keeps its bush")
    check("R-FARM-BLUEBERRY", [r for r in b.get("yields", []) if r[0] == "blueberries"] == [["blueberries", 1500, 6000]], "a grown bush gives 1500 to 6000 berries")


def log_skid():
    """R-ANIMAL-LOG-SKID: a craftable Logging bridle on a tame horse or donkey; it hooks the nearest two logs and drags them; E on them drops."""
    sk = data("data/animals/taming.json").get("skid", {})
    items = data("data/items/items.json")["items"]
    recipes = data("data/items/recipes.json")["recipes"]
    check("R-ANIMAL-LOG-SKID", set(sk.get("kinds", [])) == {"horse", "donkey"} and int(sk.get("logs", 0)) == 2 and sk.get("item") in items, "a horse or donkey with the bridle hooks two logs")
    check("R-ANIMAL-LOG-SKID", any(r.get("gives", [None])[0] == sk.get("item") and not r.get("retired") for r in recipes.values()), "the Logging bridle is craftable")
    server = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-ANIMAL-LOG-SKID", items.get("logging_axe", {}).get("tool_class") == "axe" and "felled_trunk" in items and any(r.get("gives", [None])[0] == "logging_axe" for r in recipes.values()), "a craftable Logging axe fells a tree into one Felled trunk")
    check("R-ANIMAL-LOG-SKID", "SAW_CUT_M := {8: 2.44, 12: 3.66}" in server and '== "logging_axe"' in server, "a saw cuts 8 ft or 12 ft logs off the trunk; only the Logging axe fells whole")


def pickup_100():
    """R-ITEM-PICKUP-100: one E on a ground heap takes up to 100: every items.json pile handful, the default handful and the sticks/leaves batch."""
    items = data("data/items/items.json")["items"]
    low = [k for k, v in items.items() if isinstance(v, dict) and isinstance(v.get("pile"), dict) and int(v["pile"].get("handful", 100)) < 100]
    check("R-ITEM-PICKUP-100", not low, f"every pile handful is 100 ({low})")
    check("R-ITEM-PICKUP-100", all(int(n) >= 100 for n in data("data/items/pickup_batch.json")["batch"].values()), "sticks and leaves come up 100 a go")
    gathered = data("data/items/gathered.json")["items"]
    small = [k for k, v in list(items.items()) + list(gathered.items()) if isinstance(v, dict) and int(v.get("stack", 1)) not in (1, 10000)]
    check("R-ITEM-PICKUP-100", not small, f"every stackable item stacks to 10,000 ({small[:5]})")
    check("R-ITEM-PICKUP-100", "const PILE_HANDFUL := 100" in (ROOT / "src/stream/server_items.gd").read_text(), "the default handful is 100")


def screenshots():
    """R-UI-SCREENSHOTS: F12 takes three screenshots 750 ms apart into Pictures, named Dynasty_screenshot_<stamp>_01..03."""
    src = (ROOT / "src/client/screenshots.gd").read_text()
    keys = (ROOT / "src/client/key_bindings.gd").read_text()
    client = (ROOT / "scenes/terrain_client/terrain_client.gd").read_text()
    check("R-UI-SCREENSHOTS", "const SHOTS := 3" in src and "const GAP_S := 0.75" in src and "SYSTEM_DIR_PICTURES" in src and "Dynasty_screenshot_%s_%02d.png" in src, "three shots 750 ms apart to Pictures, numbered _01 to _03")
    check("R-UI-SCREENSHOTS", '["screenshot_diag", ' in keys and "KEY_F12, false, true" in keys and "static func diagnostic" in src and "Clipboard]::SetImage" in src and "_image_to_clipboard(path)" in src and "_on_notice(text, 5000)" in client, "Shift+F12: one shot with the diagnostic details, to Pictures and the clipboard, a 5 s message")
    check("R-UI-SCREENSHOTS", '["screenshot", ' in keys and "KEY_F12, false, false" in keys and 'KeyBindings.matches(event, "screenshot")' in client, "F12 by default, read in _input so any screen open still takes them")


def barrel_hammer():
    """R-BUILD-BARREL-HAMMER: the Water barrel is hammer only, from Hardwood board and Iron ingot; no barrel or cistern needs a chisel."""
    rows = data("data/items/blueprints.json")["blueprints"]
    water = rows["wooden_barrel"]
    cost = sorted(c[0] for c in water["cost"])
    check("R-BUILD-BARREL-HAMMER", cost == ["hardwood_board", "iron_ingot"] and water.get("tool", "hammer") == "hammer", f"the Water barrel is hammer built from Hardwood board and Iron ingot ({cost})")
    chisel = [k for k in ("wooden_barrel", "storage_barrel", "raised_cistern") if int(rows[k].get("chisel", 0) or 0) > 0]
    check("R-BUILD-BARREL-HAMMER", not chisel, f"no barrel or cistern needs a chisel ({chisel})")


def knife_small():
    """R-BUILD-KNIFE-SMALL: the knife builds only small carried or wall-hung things; every table, bench, chair, chest and station is the hammer's."""
    rows = data("data/items/blueprints.json")["blueprints"]
    knife = sorted(k for k, v in rows.items() if isinstance(v, dict) and v.get("tool") == "knife")
    check("R-BUILD-KNIFE-SMALL", knife == ["tool_rack", "wicker_basket", "wooden_shelf"], f"knife rows are the shelf, tool rack and basket ({knife})")


def no_admin_keys():
    """R-UI-NO-ADMIN-KEYS: the Controls page and the help text show no admin or debug keys."""
    page = (ROOT / "src/client/key_bindings_page.gd").read_text()
    client = (ROOT / "scenes/terrain_client/terrain_client.gd").read_text()
    help_text = client[client.index("const HELP_TEXT"):client.index('"""', client.index("const HELP_TEXT") + 25)]
    check("R-UI-NO-ADMIN-KEYS", "if row[2] == KeyBindings.ADMIN_GROUP:" in page and "Ctrl+Shift" not in help_text and "admin" not in help_text.lower(), "no admin or debug keys on the Controls page or in the help text")


def ui_scale():
    """R-UI-SCALE: Settings has UI size and Text size; text size reaches every screen; large is the default."""
    ui = (ROOT / "src/client/ui/ui_scale.gd").read_text()
    menu = (ROOT / "src/client/game_menu.gd").read_text()
    disp = (ROOT / "src/client/display_settings.gd").read_text()
    inv = (ROOT / "src/client/inventory_view.gd").read_text()
    check("R-UI-SCALE", '"UI size: change"' in menu and '"Text size: change"' in menu and "UI_SIZES := [0.9, 1.0, 1.15, 1.3]" in ui, "Esc > Settings > Display has UI size (90 to 130 %) and Text size")
    check("R-UI-SCALE", "var text_index: int = 2" in disp and "UiScale.set_text(scale)" in inv and "tree.node_added.connect(_on_added)" in ui, "large text by default; the text size reaches every screen's text")


def deconstruct():
    """R-ITEM-DECONSTRUCT: right-click a tool, weapon or armour piece > Deconstruct gives back its recipe's lasting inputs at full count."""
    c = data("data/items/smithing.json")["craft"]
    rules = (ROOT / "src/shared/smithing_rules.gd").read_text(encoding="utf-8")
    server = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    grid = (ROOT / "src/client/ui/inventory/pack_grid.gd").read_text(encoding="utf-8")
    check("R-ITEM-DECONSTRUCT", "twine" in c.get("keep_back", []) and "stick" not in c.get("keep_back", []) and "static func take_apart" in rules, "full counts back; only binding, glue, dye, rivets and nails are used up")
    check("R-ITEM-DECONSTRUCT", "Net.ACT_DECONSTRUCT" in server and "func _deconstruct" in server and '"Deconstruct (take it apart for its materials)"' in grid, "the pack's right-click menu offers Deconstruct and the server takes it apart")


def fish_gear():
    """R-FISH-GEAR-TIERS: a Primitive, Good and Quality fishing rod and fish trap; each tier catches at least as often, as big and as well at sea, and
    holds at least as many big fish, as the one below; primitive gear loses some big fish and does worse at sea; better traps hold more."""
    gear = data("data/items/fishing.json")["gear"]
    items = data("data/items/items.json")["items"]
    recipes = data("data/items/recipes.json")["recipes"]
    structs = data("data/items/structures.json")["structures"]
    for group, ladder in (("rods", ["fishing_rod", "good_fishing_rod", "quality_fishing_rod"]), ("traps", ["fish_trap_set", "good_fish_trap_set", "quality_fish_trap_set"])):
        rows = [gear[group].get(i, {}) for i in ladder]
        ok = all(rows) and all(float(rows[k][f]) <= float(rows[k + 1][f]) for k in range(2) for f in ("chance", "sea", "size", "big")) \
            and float(rows[0]["big"]) < 1.0 and float(rows[0]["sea"]) < 1.0 and [r["tier"] for r in rows] == ["primitive", "good", "quality"]
        check("R-FISH-GEAR-TIERS", ok, f"{group}: Primitive, Good and Quality, each at least as good as the one below; primitive loses big fish and does worse at sea")
    names = [items[i]["name"] for i in ("fishing_rod", "good_fishing_rod", "quality_fishing_rod", "fish_trap", "good_fish_trap", "quality_fish_trap")]
    check("R-FISH-GEAR-TIERS", names == ["Primitive fishing rod", "Good fishing rod", "Quality fishing rod", "Primitive fish trap", "Good fish trap", "Quality fish trap"], f"the tier names ({names})")
    kits = ["fish_trap", "good_fish_trap", "quality_fish_trap"]
    check("R-FISH-GEAR-TIERS", all(recipes[k].get("station") == "workbench" and not recipes[k].get("retired") for k in kits)
          and all(not recipes[r].get("station") and not recipes[r].get("retired") for r in ("fishing_rod", "good_fishing_rod", "quality_fishing_rod")), "the traps are made at the workbench, the rods by hand")
    slots = [int(structs[k + "_set"]["slots"]) for k in kits]
    check("R-FISH-GEAR-TIERS", slots == sorted(slots) and slots[0] < slots[2] and all(structs[k + "_set"].get("fish_trap") and structs[k + "_set"]["kit"] == k for k in kits), f"better traps hold more ({slots})")


def river_net():
    """R-FISH-RIVER-NET: a River net fishes like a trap but often, and every fish is hauled out by hand, one pull at a time, for energy."""
    st = data("data/items/structures.json")["structures"].get("river_net_set", {})
    gear = data("data/items/fishing.json")["gear"]["traps"].get("river_net_set", {})
    haul = st.get("haul", {})
    check("R-FISH-RIVER-NET", st.get("fish_trap") and float(st.get("min_water_m", 0)) > 0 and float(gear.get("chance", 0)) > 2.0 and float(gear.get("sea", 1)) == 0.0, "a River net is set in a stream and fishes more often than any trap, never at sea")
    check("R-FISH-RIVER-NET", float(haul.get("energy", 0)) > 0 and float(haul.get("every_s", 0)) > 0, "every fish is hauled out by hand: energy per pull, one pull at a time")
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-FISH-RIVER-NET", 'not haul.is_empty()' in src and '_haul_next[peer]' in src, "the server takes one fish per pull from a hauled net")


def trap_rope():
    """R-FISH-TRAP-ROPE: the Quality fish trap is lowered on its rope to the bed, keeps its rope and a float, and is hauled up at the float."""
    st = data("data/items/structures.json")["structures"].get("quality_fish_trap_set", {})
    check("R-FISH-TRAP-ROPE", st.get("fish_trap") and st.get("on_rope"), "the Quality fish trap goes on a rope (structures.json on_rope)")
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    rules = (ROOT / "src/shared/interact_rules.gd").read_text(encoding="utf-8")
    view = (ROOT / "src/client/inventory_view.gd").read_text(encoding="utf-8")
    check("R-FISH-TRAP-ROPE", "Interact.place_reach_point(" in src and "func place_reach_point(" in rules, "placing it is measured from straight over it, so deep water is no bar")
    check("R-FISH-TRAP-ROPE", 'return INF if bool(def.get("on_rope", false))' in rules and "Interact.rope_of(" in src and "Interact.rope_of(" in view, "its rope has no fixed length: it pays out as deep as the water is")
    check("R-FISH-TRAP-ROPE", 'entry["struct"]["rope_m"]' in src and '"muck", "rope_m"]' in src and "PieceLook.trap_float(" in view, "it keeps its rope (saved) and its float is drawn on the surface")
    check("R-FISH-TRAP-ROPE", "haul up the trap by its rope" in view and "Interact.place_reach_m(" in src, "E at the float hauls it up from where it was placed")


def trap_shellfish():
    """R-FISH-TRAP-SHELLFISH: the Quality fish trap at sea catches lobster and crab too; both cook at a fire."""
    fishing = data("data/items/fishing.json")
    items = data("data/items/items.json")["items"]
    cooks = data("data/items/cooking.json")["cooks_into"]
    traps = fishing["gear"]["traps"]
    kinds = [r[0] for r in fishing["trap"].get("shellfish", [])]
    check("R-FISH-TRAP-SHELLFISH", float(traps["quality_fish_trap_set"].get("shellfish", 0)) > 0 and sorted(kinds) == ["crab", "lobster"], "the Quality trap's catch at sea includes lobster and crab")
    check("R-FISH-TRAP-SHELLFISH", all(k in items and cooks.get(k) in items for k in kinds), "lobster and crab are items and cook into a cooked item")
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-FISH-TRAP-SHELLFISH", "_trap_shellfish(cfg, gear) if sea" in src, "the server puts a lobster or crab in a trap only in sea water")


def camp_wagons():
    """R-NPC-CAMP-WAGONS: camp NPCs sleep inside their wagons, sit on fixed chairs by their fires, and work only at real things."""
    src = (ROOT / "src/stream/server_npcs.gd").read_text(encoding="utf-8")
    view = (ROOT / "src/client/npc_view.gd").read_text(encoding="utf-8")
    camp = data("data/npcs/camp.json")
    check("R-NPC-CAMP-WAGONS", "_step_wagon_sleep" in src and 'bool(npc.get("inside", false))' in src and "hob" in camp["wagon"].get("owners", []), "a camp NPC sleeps inside its wagon and is not sent while in")
    check("R-NPC-CAMP-WAGONS", 'get_node("Chair").visible = false' in view and "NpcCamp.seat_of" in src and "_update_chairs" in (ROOT / "src/client/caravan_wagons.gd").read_text(encoding="utf-8"), "the chairs stay by the fires; none comes out with a sitter")
    check("R-NPC-CAMP-WAGONS", "wagon_share" in data("data/npcs/npcs.json")["camp_life"] and 'task["kind"] = "task"' in src, "work only at the wagon or the draught animals")


def fish_trap_water():
    """R-BUILD-FISH-TRAP-WATER: a fish trap goes in any water deep enough for fish, shallow margins included."""
    trap = data("data/items/structures.json")["structures"]["fish_trap_set"]
    check("R-BUILD-FISH-TRAP-WATER", 0.0 < float(trap["min_water_m"]) <= 0.5, f"a fish trap needs only a little water (min_water_m {trap['min_water_m']})")
    src = (ROOT / "src/shared/placement_rules.gd").read_text(encoding="utf-8")
    check("R-BUILD-FISH-TRAP-WATER", 'not def.has("min_water_m")' in src, "low wet ground never refuses a piece set in water")


def sawmill_base():
    """R-BUILD-SAWMILL-BASE: the Sawmill is one blueprint with its own foundation over the highest ground under it."""
    st = data("data/items/structures.json")["structures"]["saw_mill"]
    bp = data("data/items/blueprints.json")["blueprints"]["saw_mill"]
    src = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-BUILD-SAWMILL-BASE", float(st["needs_base_lift_m"]) > 0 and float(st["max_rise_m"]) + float(st["needs_base_lift_m"]) <= 3.0, "its floor stands over the ground and its 3 m base reaches the lowest corner")
    check("R-BUILD-SAWMILL-BASE", "PlacementRules.own_base_y(" in src and "PlacementRules.own_base_y(" in (ROOT / "src/client/held_item.gd").read_text(encoding="utf-8") and "It needs a tall foundation" not in src, "server and ghost set it on its own base; no separate foundation asked")
    check("R-BUILD-SAWMILL-BASE", any(c[0] == "stone" for c in bp["cost"]), "the blueprint pays for its foundation")


def foundation_slope():
    """R-BUILD-FOUNDATION-SLOPE: a foundation stands across 1.4 m of rise."""
    rows = data("data/items/structures.json")["structures"]
    check("R-BUILD-FOUNDATION-SLOPE", all(abs(float(r.get("max_rise_m", 0)) - 1.4) < 1e-6 for r in rows.values() if r.get("foundation")), "every foundation's max_rise_m is 1.4 m")


def build_in_water():
    """R-BUILD-IN-WATER: a building piece or foundation may stand in water; fires, stations and furniture may not."""
    src = (ROOT / "src/shared/placement_rules.gd").read_text(encoding="utf-8")
    body = src.split("static func over_water(", 1)[1].split("\nstatic func ", 1)[0]
    check("R-BUILD-IN-WATER", "if building_piece(def):\n\t\treturn false" in body, "over_water never refuses a building piece or foundation")
    check("R-BUILD-IN-WATER", "not building_piece(def)" in src.split("static func wet_ground(", 1)[1].split("\nstatic func ", 1)[0], "shore mud never refuses a building piece or foundation")
    rows = data("data/items/structures.json")["structures"]
    check("R-BUILD-IN-WATER", all(r.get("piece") for r in rows.values() if r.get("foundation")), "every foundation row is a building piece")


def furniture_flush():
    """R-BUILD-FURNITURE-FLUSH: a chest (and every other storage piece) goes right up to a wall: only boxes that meet keep it off, not the gap."""
    rows = data("data/items/structures.json")["structures"]
    stores = [k for k, v in rows.items() if "chest" in k and int(v.get("slots", 0)) > 0 and k != "remains"]
    check("R-BUILD-FURNITURE-FLUSH", stores and all(rows[k].get("snug") for k in stores), f"every chest is snug: {[k for k in stores if not rows[k].get('snug')]}")
    src = (ROOT / "src/shared/placement_rules.gd").read_text(encoding="utf-8")
    check("R-BUILD-FURNITURE-FLUSH", 'bool(def.get("snug", false)) or bool(other.get("snug", false))' in src, "a snug piece is kept off only by boxes that meet (keeps_off)")


def hammer_menu():
    """R-BUILD-HAMMER-MENU: the build screen opens on right click only; R turns the piece being placed."""
    keys = (ROOT / "src/client/key_bindings.gd").read_text(encoding="utf-8")
    client = (ROOT / "scenes/terrain_client/terrain_client.gd").read_text(encoding="utf-8")
    check("R-BUILD-HAMMER-MENU", '["blueprints",' not in keys and 'matches(event, "blueprints")' not in client, "no key opens or shuts the build screen (\"the hammer menu should only be right click. not R\")")
    check("R-BUILD-HAMMER-MENU", '["turn_piece",' in keys and "KEY_R" in keys.split('["turn_piece",')[1].split("\n")[0] and "held.turn_piece()" in client, "R turns the piece being placed")


def blueprint_aim():
    """R-BUILD-BLUEPRINT-AIM: the blueprint under the crosshair is the only target, near or far; its list shows; hold E take-down is R-CTRL-TEAR-PIE."""
    reach = data("data/items/interact.json")
    view = (ROOT / "src/client/inventory_view.gd").read_text(encoding="utf-8")
    held = (ROOT / "src/client/held_item.gd").read_text(encoding="utf-8")
    check("R-BUILD-BLUEPRINT-AIM", float(reach["site_hit_m"]) >= 2.5, f"the hammer reaches a blueprint out to one tunable number (site_hit_m {reach['site_hit_m']})")
    check("R-BUILD-BLUEPRINT-AIM", '"site_aimed"' in view and "Interact.site_hit_m(), true)" not in held and "Interact.site_hit_m()" in held and "3.5, true)" in held, "the crosshair's blueprint wins E, and the hammer never builds the blueprint nearest its hit")
    check("R-BUILD-BLUEPRINT-AIM", '"always_lines": true' in view, "a blueprint's name and green/red list show whenever it is aimed at")
    check("R-CTRL-TEAR-PIE", "TEAR_HOLD_MS := 5000" in view and "TEAR_AGAIN_MS := 2000" in view and "Release and press E again to remove" in view and "func(): ask_tear_down(id, tear)" in view, "hold E take-down: 5 s pie, then let go and E again within 2 s")


def e_eats_anywhere():
    """R-INV-E-EATS-ANYWHERE: Use (E) on food eats it in every inventory screen, a chest or station open too, and on a hotbar box."""
    view = (ROOT / "src/client/inventory_view.gd").read_text(encoding="utf-8")
    check("R-INV-E-EATS-ANYWHERE", "(not chest_mode or e_eats(slot)) and eat_slot(slot)" in view and "not chest_mode and eat_slot(slot)" not in view, "with a chest or station open, E on pack food still eats it")
    check("R-INV-E-EATS-ANYWHERE", "_hover < 0 and not e_eats(key_slot(hotbar_hover))" in view, "E on a hotbar box of food eats it instead of moving it to the pack")


def saw_metal():
    """R-ITEM-SAW-METAL: no stone saw; every live saw, and every member of the "Any saw" group, is metal (copper first)."""
    items = data("data/items/items.json")["items"]
    recipes = data("data/items/recipes.json")["recipes"]
    check("R-ITEM-SAW-METAL", items["stone_saw"].get("retired") is True and recipes["stone_saw"].get("retired") is True, "the Stone - Saw and its recipe are retired")
    check("R-ITEM-SAW-METAL", "tool_class" not in items["stone_saw"], "the retired Stone - Saw is not a saw-class tool, so it never serves a saw craft")
    metals = ("copper", "bronze", "iron", "steel")
    saws = [k for k, v in items.items() if isinstance(v, dict) and v.get("tool_class") == "saw" and not v.get("retired") and not v.get("future")]
    shown = ", ".join(f"{k} {items[k].get('material')}" for k in saws)
    check("R-ITEM-SAW-METAL", saws and all(items[k].get("material") in metals for k in saws), f"every live saw is metal ({shown})")
    group = data("data/items/wood_species.json")["ingredient_groups"]["saw"]
    check("R-ITEM-SAW-METAL", all(items[k].get("material") in metals and not items[k].get("retired") for k in group), f"the Any saw group is metal only ({group})")
    goals = json.dumps(data("data/items/starter_goals.json"))
    check("R-ITEM-SAW-METAL", "stone_saw" not in goals, "no starter goal asks for a stone saw")


def name_storage():
    """R-UI-NAME-STORAGE (Dave 22 Dec 2026, QA #146): N names a storage container, looking at it or with it open; owner or clan only."""
    keys = (ROOT / "src/client/key_bindings.gd").read_text()
    view = (ROOT / "src/client/inventory_view.gd").read_text()
    client = (ROOT / "scenes/terrain_client/terrain_client.gd").read_text()
    server = (ROOT / "src/stream/server_items.gd").read_text()
    check("R-UI-NAME-STORAGE", '["name_store",' in keys and "KEY_N, false, false, false]" in keys, "N is the name key")
    check("R-UI-NAME-STORAGE", "items.name_key()" in client and 'matches(event, "name_store") and chest_mode' in view, "N works looking at a container and with it open")
    ns = server[server.index("func name_store("):]
    check("R-UI-NAME-STORAGE", "_same_side(" in ns[:ns.index("\nfunc ", 10)], "the server lets only the owner or their clan name it")


def skill_titles():
    """R-SKILLS-TITLES (Dave 22 Dec 2026): a passed training in a trade skill gives a title under the player's name."""
    skills = data("data/items/skills.json")["skills"]
    web = (ROOT / "src/shared/skill_web.gd").read_text()
    players = (ROOT / "src/stream/server_players.gd").read_text()
    server = (ROOT / "scenes/terrain_server/terrain_server.gd").read_text()
    titled = [k for k, v in skills.items() if v.get("title")]
    check("R-SKILLS-TITLES", len(titled) == 11 and "woodcutting" in titled and "swordplay" not in titled, "the trade skills carry a title noun (skills.json title)")
    check("R-SKILLS-TITLES", 'const TITLE_RANKS := ["", "Expert ", "Master "]' in web and "static func title(" in web, "one, two, three trainings: Woodsman, Expert Woodsman, Master Woodsman")
    check("R-SKILLS-TITLES", "players.title_of = items.title_of" in server and "items.retitle = players.retitle" in server and 'title_of.call(peer)' in players, "the server sends the title under the name and again when it changes")


def favourites():
    """R-UI-FAVOURITE (Dave 22 Dec 2026, QA #174): Ctrl+left click marks a favourite, a blue box shows it, on the pack and the hotbar."""
    grid = (ROOT / "src/client/ui/inventory/pack_grid.gd").read_text()
    bar = (ROOT / "src/client/hotbar_strip.gd").read_text()
    slot = (ROOT / "src/client/ui/inventory/item_slot.gd").read_text()
    view = (ROOT / "src/client/inventory_view.gd").read_text()
    check("R-UI-FAVOURITE", grid.count("Input.is_key_pressed(KEY_CTRL)") >= 2 and bar.count("Input.is_key_pressed(KEY_CTRL)") >= 2, "Ctrl+click and a quick second Ctrl+click toggle a favourite on the pack and the hotbar, never use the item")
    check("R-UI-FAVOURITE", "FAV_BLUE" in slot and "draw_rect(Rect2(Vector2.ONE * line * 0.5, s - Vector2.ONE * line), FAV_BLUE, false, line)" in slot, "a favourite slot has a blue box round it")
    check("R-UI-FAVOURITE", "set_favourite(" in bar, "the hotbar shows the box too")
    fav = view[view.index("func _on_favourites"):]
    check("R-UI-FAVOURITE", "_queue_refresh()" in fav[:fav.index("\nfunc ", 10)], "the box shows as soon as the server answers")


def lanterns():
    """R-ITEM-NO-HORN-PANES and R-ITEM-HAND-LANTERNS (Dave 20 Dec 2026): no horn panes; hand lanterns all metal, candle dim and out in the rain, oil bright and lit in the rain, sold by Durgrim.
    R-ITEM-LANTERN-HOLD (Dave 21 Dec 2026): held by the ring, the arm out forward with a slight bend at the elbow (Godot: test_fp_lantern_arm)."""
    items = data("data/items/items.json")["items"]
    recipes = data("data/items/recipes.json")["recipes"]
    bps = data("data/items/blueprints.json")["blueprints"]
    check("R-ITEM-NO-HORN-PANES", items["horn_pane"].get("retired") is True and recipes["horn_pane"].get("retired") is True, "the Horn pane and its recipe are retired")
    named = [k for k, r in list(recipes.items()) + list(bps.items()) if isinstance(r, dict) and not r.get("retired") and "horn_pane" in json.dumps(r.get("needs", r.get("cost", [])))]
    check("R-ITEM-NO-HORN-PANES", not named, f"no live recipe or blueprint takes a horn pane ({named})")
    check("R-ITEM-NO-HORN-PANES", data("data/items/renames.json")["renames"].get("horn_pane") == "glass_pane", "a saved horn pane loads as a glass pane")
    hand = {k: recipes[k] for k in ("wooden_lantern", "iron_lantern")}
    check("R-ITEM-HAND-LANTERNS", all(n[0] not in ("glass_pane", "horn_pane", "lumber", "plank") for r in hand.values() for n in r["needs"]), "the hand lanterns are all metal: no glass, horn or wood")
    candle, oil = items["wooden_lantern"], items["iron_lantern"]
    check("R-ITEM-HAND-LANTERNS", candle["fuel"] == "candle" and oil["fuel"] == "lamp_oil", "one lantern burns candles, the other lamp oil")
    check("R-ITEM-HAND-LANTERNS", not candle.get("rain_douses") and not oil.get("rain_douses"), "both hand lanterns stay lit in the rain")
    check("R-ITEM-HAND-LANTERNS", oil["light_m"] >= 2 * candle["light_m"] and oil.get("light_energy", 0) > candle.get("light_energy", 0), "the oil lantern is much brighter than the candle lantern")
    stock = data("data/npcs/shops.json")["durgrim"]["stock"]
    check("R-ITEM-HAND-LANTERNS", all(k in stock for k in ("wooden_lantern", "iron_lantern", "candle", "lamp_oil")), "Durgrim sells both lanterns, candles and lamp oil")
    held = (ROOT / "src/client/held_item.gd").read_text(encoding="utf-8")
    vec = lambda name: [float(x) for x in re.search(r"const " + name + r" := Vector3\(([^)]*)\)", held).group(1).split(",")]
    sh, wr = vec("LANTERN_FP_SHOULDER"), vec("LANTERN_FP_WRIST")
    out = sum((a - b) ** 2 for a, b in zip(sh, wr)) ** 0.5 / (0.55 * 0.85)   # of the first-person arm's reach (ragdoll_body.gd 0.29 + 0.26, ARMS_SCALE)
    check("R-ITEM-LANTERN-HOLD", 0.85 <= out <= 0.98 and wr[2] - sh[2] < -0.3, f"first person, the lantern arm is out forward with a slight bend ({out:.2f} of full reach)")
    ring = vec("LANTERN_FP_REST")
    fp_scale = float(re.search(r"const LANTERN_FP_SCALE := ([0-9.]+)", held).group(1))
    check("R-ITEM-LANTERN-HOLD", ring[0] < -0.15 and 0.0 < ring[1] - 0.22 * fp_scale < 0.2 * -ring[2], "first person, the lantern is on the left, its body a little above eye level")
    check("R-ITEM-LANTERN-HOLD", "set_bone_pose_rotation(int(_ids[2]), Quaternion.IDENTITY)" in (ROOT / "src/client/character/fp_lantern_arm.gd").read_text(encoding="utf-8"), "the hand is in line with the forearm, the ring in its fist")


def sales_stall():
    """R-TRADE-SALES-STALL (Dave 21 Dec 2026): a player's sales stall with a large store, an awning look, built with the hammer; owner-only store,
    customer sale list and town buying in src/stream/server_stalls.gd (Godot: test_sales_stall)."""
    st = data("data/items/structures.json")["structures"]["sales_stall"]
    bp = data("data/items/blueprints.json")["blueprints"]["sales_stall"]
    check("R-TRADE-SALES-STALL", st.get("stall") is True and int(st.get("slots", 0)) >= 60 and not st.get("lockable"), "the stall is a store of 60 slots or more, flagged stall, not code-locked")
    check("R-TRADE-SALES-STALL", bp["structure"] == "sales_stall" and bp.get("known") and int(bp.get("hammer", 0)) == 1, "anyone builds it with a hammer")
    look = (ROOT / "src/client/look_table.gd").read_text(encoding="utf-8")
    check("R-TRADE-SALES-STALL", '"sales_stall": {"builder": "sales_stall"' in look, "it has its own look (counter, shelved back wall, canvas awning)")


def item_purpose():
    """R-ITEM-PURPOSE: the materials retired 5 Dec 2026 for having no purpose (no plant: Dave "keep all the plants") stay retired and are no longer gathered, dropped or made."""
    gone = ["fine_leather", "charcoal_wood", "cherry_wood", "everember_needles", "everember_sap", "everember_wood", "gum", "hearthwood_logs",
            "mirrorbark_bark", "mirrorbark_wood", "palm_fronds", "palm_wood", "walnut_husks", "wardpine_resin", "wardpine_wood", "witness_bark", "witness_leaves"]
    rows = dict(data("data/items/gathered.json")["items"], **data("data/items/items.json")["items"])
    live = [k for k in gone if not rows.get(k, {}).get("retired")]
    check("R-ITEM-PURPOSE", not live, f"the 17 purposeless materials are retired ({live})")
    yields = {y for e in data("data/tables/flora.json")["entries"] for y in e.get("yields", [])}
    trunk = json.dumps(data("data/items/drops.json")["trunk"])
    given = [k for k in gone if k in yields or f'"{k}"' in trunk]
    check("R-ITEM-PURPOSE", not given, f"no plant or felled tree gives one ({given})")
    check("R-ITEM-PURPOSE", data("data/items/recipes.json")["recipes"]["fine_leather"].get("retired") is True, "the Fine leather recipe is retired")
    live_recipes = [v for v in data("data/items/recipes.json")["recipes"].values() if isinstance(v, dict) and not v.get("retired")]
    fibre = sorted({n[0] for v in live_recipes if v.get("gives", [""])[0] == "plant_fibre" for n in v["needs"]})
    check("R-ITEM-PURPOSE", len(fibre) >= 8, f"plant fibre comes from many plants, not flax alone ({fibre})")
    models = [k for k in gone if k in data("data/look/model_files.json")["items"]]
    check("R-ITEM-PURPOSE", not models, f"no model row for a retired material ({models})")


def copper_tools():
    """R-ITEM-COPPER-TOOLS: copper tools work like stone a blow and last longer; stone tools are never mended; copper is mended at the smithy."""
    items = data("data/items/items.json")["items"]
    rock = data("data/items/boulders.json")["tools"]
    wood = data("data/items/drops.json")["wood_tools"]["speed"]
    knife = data("data/items/carcass.json")["knife_speed"]
    for cls, rates in list(rock.items()) + list(wood.items()) + [("knife", knife)]:
        check("R-ITEM-COPPER-TOOLS", rates.get("copper") == rates.get("stone"), f"a copper {cls} works like a stone one ({rates.get('copper')} against {rates.get('stone')})")
    melee = data("data/items/melee.json")["tool"]
    check("R-ITEM-COPPER-TOOLS", melee["tool_axe"].get("dull_as") == "tool_hammer", "a fully dull axe strikes like a hammer of its tier (melee.json tool_axe dull_as)")
    check("R-ITEM-COPPER-TOOLS", not items["stone_axe"].get("edge") and not items["stone_knife"].get("edge") and items["copper_axe"].get("edge") is True, "stone tools cannot be sharpened (no edge); the copper axe has an edge")
    for kind in ("axe", "pickaxe", "hammer", "knife"):
        stone, copper = items[f"stone_{kind}"], items[f"copper_{kind}"]
        check("R-ITEM-COPPER-TOOLS", int(copper.get("durability", 0)) > int(stone.get("durability", 0)), f"the Copper - {kind} lasts longer than the stone one ({copper.get('durability')} against {stone.get('durability')})")
    stones = [k for k, v in items.items() if isinstance(v, dict) and v.get("material") == "stone" and v.get("durability")]
    mended = [k for k in stones if items[k].get("repair") or items[k].get("repair_station")]
    check("R-ITEM-COPPER-TOOLS", stones and not mended, f"no stone tool can be mended ({mended})")
    coppers = [k for k, v in items.items() if isinstance(v, dict) and v.get("material") == "copper" and v.get("kind") == "tool" and v.get("durability") and not v.get("retired")]
    smithy = [str(s.get("station", "")) for s in data("data/items/structures.json")["structures"].values() if isinstance(s, dict) and s.get("anvil")]   # a smithy has an anvil (server_smithy.gd)
    bad = [k for k in coppers if not items[k].get("repair") or items[k].get("repair_station") not in smithy]
    check("R-ITEM-COPPER-TOOLS", coppers and not bad, f"every copper tool is mended at a smithy ({bad})")


def place_free():
    """R-BUILD-PLACE-FREE: no count cap of any kind in an area; near another player's permanent things only clan mates may build; the ghost asks."""
    code = "".join((ROOT / f).read_text() for f in ["src/stream/server_items.gd", "src/stream/server_bridges.gd", "src/stream/server_carts.gd", "src/shared/placement_rules.gd"])
    check("R-BUILD-PLACE-FREE", "cap_per_chunk" not in code and "Too many fires" not in code and "Too many of these" not in code, "no count cap in an area: placing never reads cap_per_chunk (Dave 10 Dec 2026)")
    items = (ROOT / "src/stream/server_items.gd").read_text()
    check("R-BUILD-PLACE-FREE", "func _others_near(" in items and "func _same_side(" in items and "var others_near_m: float = 10.0" in items, "a permanent piece is refused within 10 m of another player's permanent things unless they share a clan")
    check("R-BUILD-PLACE-FREE", "not PlacementRules.structure_of_kit(_placement, kit).is_empty()" in (ROOT / "src/client/held_item.gd").read_text(), "every structure's ghost asks the server, so a green ghost places")


def tier_wear():
    """R-BUILD-TIER-WEAR: every tier lasts the same and each tier up is stronger; a piece lasts about 3 real months in the open and a real year under a roof; rubble of half the materials."""
    tiers = data("data/items/building_wear.json")["tiers"]
    ladder = list(tiers["ladder"].values())
    check("R-BUILD-TIER-WEAR", list(tiers["ladder"]) == ["crude", "rustic", "refined", "sturdy", "superior", "engineered", "fortified"], "the ladder is the seven building tiers in order")
    check("R-BUILD-TIER-WEAR", all(b["upkeep_weeks"] == a["upkeep_weeks"] and b["hp"] > a["hp"] for a, b in zip(ladder, ladder[1:])), "every tier lasts about the same; each tier up has more hit points (Dave 12 Dec 2026)")
    crude_days = ladder[0]["upkeep_weeks"] * tiers["week_game_days"] / (1 - tiers["shows_wear_at"])
    check("R-BUILD-TIER-WEAR", 80 * 24 <= crude_days <= 100 * 24, f"no roof over it, a bottom-tier piece collapses after about 3 real months (Dave 12 Dec 2026; {crude_days / 24:.0f} real days)")
    check("R-BUILD-TIER-WEAR", 330 * 24 <= crude_days * tiers["shelter_x"] <= 400 * 24, f"under a roof it collapses after about a real year ({crude_days * tiers['shelter_x'] / 24:.0f} real days)")
    first_wear_days = ladder[0]["upkeep_weeks"] * tiers["week_game_days"] * tiers["shelter_x"] / 24
    check("R-BUILD-TIER-WEAR", 25 <= first_wear_days <= 35, f"under a roof the first wear shows after about a real month ({first_wear_days:.0f} real days)")
    items = (ROOT / "src/stream/server_items.gd").read_text()
    check("R-BUILD-TIER-WEAR", "is in good repair (%d percent" in items and "of %d hit points" in items, "the hammer shows the hit points and the condition percent")
    check("R-BUILD-TIER-WEAR", (1 - tiers["shows_wear_at"]) / (ladder[0]["upkeep_weeks"] * tiers["week_game_days"]) <= 0.02, "walls lose at most 2 points a day (Dave 8 Dec 2026, QA #88)")
    check("R-BUILD-TIER-WEAR", "roof" in tiers.get("skip_piece_kinds", []), "roofs never wear (Dave 8 Dec 2026, QA #88)")
    check("R-BUILD-TIER-WEAR", "floor" in tiers.get("skip_piece_kinds", []), "a Ceiling or flat roof never wears (Dave 12 Dec 2026)")
    check("R-BUILD-TIER-WEAR", tiers["rubble_share"] == 0.5, "a collapsed piece leaves half its materials as rubble")
    check("R-BUILD-TIER-WEAR", tiers["shelter_x"] > 1, "under a roof things wear slower")


def player_styles():
    """R-CHAR-STYLES: no dragon people among the player bodies (Dave 6 Dec 2026: "drop the dragon people"); NPC rows ("npc": true) are not player bodies."""
    src = (ROOT / "src/client/character/body_models.gd").read_text(encoding="utf-8")
    rows = src[src.index("const MODELS"):].split("\n}\n")[0]
    lines = [l.lower() for l in rows.splitlines() if not l.strip().startswith("#") and '"npc": true' not in l]
    bad = [w for w in ("dragon", "draconic") if any(w in l for l in lines)]
    check("R-CHAR-STYLES", not bad, f"no dragon-people body among the player bodies ({bad or 'none'})")
    prop = (ROOT / "src/client/character/dynasty_proportions.gd").read_text(encoding="utf-8")
    spans = {k: re.search(r'"%s": \[([0-9.]+), ([0-9.]+)\]' % k, prop) for k in ("arms", "legs", "torso")}
    wide = re.search(r'^const WIDE := \[([^\]]*)\]', (ROOT / "src/client/character/creator_logic.gd").read_text(encoding="utf-8"), re.M)
    check("R-CHAR-STYLES", all(m and abs(float(m.group(1)) - 0.8) < 0.03 and abs(float(m.group(2)) - 1.2) < 0.03 for m in spans.values())
          and wide and all(f'"{k}"' in wide.group(1) for k in ("arms", "legs", "torso", "build")),
          "arms, legs and torso reach about 20 percent either way and the creator lets arms, legs, torso and build run their whole range")


def hair_any_body():
    """R-CHAR-HAIR-STYLES: one lineup, no style tied to a body or a sex, no men's or women's label."""
    src = (ROOT / "src/client/character/hair_models.gd").read_text(encoding="utf-8")
    rows = [l for l in src[src.index("const STYLES"):].split("\n}\n")[0].splitlines()[1:] if l.strip().startswith('"')]
    tied = []
    for l in rows:
        fields = re.findall(r'"([a-z_]+)":', l.split(":", 1)[1])
        label = (re.search(r'"label": "([^"]*)"', l) or [None, ""])[1].lower()
        if set(fields) & {"body", "bodies", "sex", "gender", "male", "female"} or re.search(r"\b(men|mens|men's|women|womens|women's|male|female)\b", label):
            tied.append(l.split(":")[0].strip())
    check("R-CHAR-HAIR-STYLES", rows and not tied, f"{len(rows)} hair styles, none tied to a body or a sex ({tied or 'all open'})")


def no_remake():
    """R-ASSET-NO-REMAKE: the asset agent and its process forbid remaking any existing model; new ones only after approval."""
    for rel in (".claude/agents/asset-developer.md", "docs/assets/MESHY_PIPELINE.md", ".claude/skills/meshy-3d-generation/SKILL.md"):
        txt = (ROOT / rel).read_text(encoding="utf-8")
        check("R-ASSET-NO-REMAKE", "R-ASSET-NO-REMAKE" in txt and "never remake" in txt.lower(), f"{rel} forbids remaking a model already made (R-ASSET-NO-REMAKE)")
    for rel in (".claude/agents/asset-developer.md", "docs/assets/MESHY_PIPELINE.md"):
        txt = (ROOT / rel).read_text(encoding="utf-8")
        check("R-ART-STYLE", "photorealistic fantasy exaggerated" in txt, f"{rel} asks for Dave's style, photorealistic fantasy exaggerated (R-ART-STYLE)")


def install_folder():
    """R-PACK-INSTALL-FOLDER: the installer always shows the folder page (Dave 9 Dec 2026)."""
    iss = (ROOT / "deploy/client/dynasty.iss").read_text(encoding="utf-8")
    check("R-PACK-INSTALL-FOLDER", re.search(r"^DisableDirPage=no\s*$", iss, re.M) is not None, "the installer lets the player choose the install folder every time (DisableDirPage=no)")


def room_smoke():
    """R-BUILD-ROOM-SMOKE: a campfire under a roof fills a closed room with smoke; walls, windows, doorways and roof gaps decide; it never kills."""
    src = (ROOT / "src/shared/room_smoke.gd").read_text(encoding="utf-8")
    check("R-BUILD-ROOM-SMOKE", all(w in src for w in ['return "side"', 'return "window"', 'return "roof"']), "the room trace knows wall gaps, windows/doorways and roof gaps")
    server = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    body = server.split("func _room_smoke_tick(", 1)[1].split("\nfunc ", 1)[0]
    check("R-BUILD-ROOM-SMOKE", "maxf(float(v[\"health\"]) - RoomSmoke.HARM_HP, 1.0)" in body and 'think(peer, "smoke")' in body, "smoke hurts down to 1 health, never past it, and the inner voice warns")


def glass_windows():
    """R-BUILD-GLASS-WINDOWS: glass panes fired from sand with air (bellows or windmill); one Metal window goes into a window wall's opening or lays a Glass ceiling."""
    cfg = data("data/items/structures.json")
    job = cfg["smelting"]["jobs"].get("glass", {})
    makers = [k for k, r in cfg["structures"].items() if "glass" in r.get("smelt", {}).get("jobs", [])]
    check("R-BUILD-GLASS-WINDOWS", job.get("bellows") is True and job.get("out", [""])[0] == "glass_pane" and job.get("in", [[""]])[0][0] == "sand" and sorted(makers) == ["improved_smelter", "large_forge"], f"glass panes are fired from sand with air, in the Improved and Advanced smelters ({makers})")
    bps = data("data/items/blueprints.json")["blueprints"]
    placed = {k: bps.get(k, {}).get("cost") for k in ("metal_window_2x4", "metal_window_2x2", "glass_ceiling", "glass_roof", "glass_roof_65")}
    check("R-BUILD-GLASS-WINDOWS", all(c == [["metal_window", 1]] for c in placed.values()) and all(cfg["structures"][k].get("attach_to") == "window" for k in ("metal_window_2x4", "metal_window_2x2")) and cfg["structures"]["glass_ceiling"].get("piece_kind") == "floor" and all(cfg["structures"][k].get("piece_kind") == "roof_panel" for k in ("glass_roof", "glass_roof_65")), f"one Metal window sets a window's glass, a Glass ceiling or a Glass roof 45 or 65 ({placed})")
    recipe = data("data/items/recipes.json")["recipes"].get("metal_window", {})
    check("R-BUILD-GLASS-WINDOWS", sorted(n[0] for n in recipe.get("needs", [])) == ["glass_pane", "iron_window_frame"], "a Metal window is an Iron window frame and Glass panes")


def fireplace_chimney():
    """R-BUILD-FIREPLACE-FIRE: no chimney build piece; the fireplace's own chimney clears a 1-storey 45 degree roof and its smoke leaves from the top."""
    rows = data("data/items/structures.json")["structures"]
    check("R-BUILD-FIREPLACE-FIRE", not [k for k, r in rows.items() if "chimney" in k and r.get("piece")], "no chimney is a building piece")
    look = (ROOT / "src/client/piece_look.gd").read_text(encoding="utf-8")
    top = float(look.split("const FIREPLACE_CHIMNEY_TOP_M := ", 1)[1].split("\n", 1)[0])
    check("R-BUILD-FIREPLACE-FIRE", top >= 8.5, f"the fireplace chimney top ({top} m) clears an 8 m wide house's 45 degree ridge (8 m)")
    view = (ROOT / "src/client/inventory_view.gd").read_text(encoding="utf-8")
    check("R-BUILD-FIREPLACE-FIRE", "static func fireplace_chimney_top(" in look and "_fit_chimney(id)" in view and "_queue_chimney_refit()" in view, "the chimney grows past the highest roof or ceiling over it, and again when a roof near it changes (19 Dec 2026)")


def town_build_order():
    """R-NPC-TOWN-BUILD-ORDER (Dave 22 Dec 2026): what a town works needs is built before it; the build order ladder in town.json, and a saved
    town's build orders take the new prios on load."""
    works = data("data/npcs/town.json")["works"]
    listed = {str(r[0]): int(r[1]) for r in data("data/npcs/town.json").get("town_list", {}).get("rows", [])}   # the starter-town list sets the prios at load (TOWN_PLAN_REVIEW.md problem 8, 24 Dec 2026)
    rows = [int(r[1]) for r in data("data/npcs/town.json").get("town_list", {}).get("rows", [])]
    p = {w: listed.get(w, int(works[w]["prio"])) for w in ("wagon", "town_hall", "inn", "sawmill", "blacksmith", "kiln", "smelter", "pavilion", "warehouse", "smithy_shop", "blacksmithy", "improved_smelter", "gatherer_shop", "hunter_shop", "butcher_shop", "baker_shop", "temple", "job_board")}
    ladder = p["blacksmith"] < p["smelter"] < p["wagon"] < p["town_hall"] - 5 \
        and p["inn"] < p["sawmill"] < p["warehouse"] - 5 < p["warehouse"] < p["gatherer_shop"] - 5 < p["gatherer_shop"] < p["smithy_shop"] - 5 < p["smithy_shop"] < p["kiln"] < p["pavilion"] - 5 \
        and p["pavilion"] < p["blacksmithy"] < p["improved_smelter"] < p["hunter_shop"] < p["butcher_shop"] < p["baker_shop"] < p["temple"] - 5 < p["temple"] < 500 and p["baker_shop"] < p["job_board"] - 5 < p["job_board"] < 500   # the temple (G6) unlocks nothing: after the trades, before logging
    farm = data("data/npcs/town.json")["farm"]
    ladder = ladder and all(rows[i] < rows[i + 1] for i in range(len(rows) - 1))   # the list's prios rise down the list
    ladder = ladder and p["improved_smelter"] < listed.get("farm", int(farm["prio"])) - 5 and all(w in p for w in farm["after_works"])   # the farm's field after the works it needs (trade stage T3a)
    if "farmhouse" in works:   # the farmstead (T3c, T3e): the farmhouse, its barn, then the fence and root cellar
        ladder = ladder and listed.get("farm", int(farm["prio"])) < int(works["farmhouse"]["prio"]) < int(works["barn"]["prio"]) < int(farm["farmstead"]["prio"])
    src = (ROOT / "src/stream/server_town.gd").read_text(encoding="utf-8")
    early = works
    skip = bool(early["blacksmith"].get("early")) and bool(early["smelter"].get("early")) and not early["blacksmith"].get("near_lot") and '.get("early", false)):\n\t\treturn false' in src   # no yard road wait either (Lane A 8cc822eb)
    check("R-NPC-TOWN-BUILD-ORDER", ladder and skip and "_works_prio(t, job)" in src, f"smithy and smelter first after the centre (Dave 26 Dec 2026, by day 2; they skip the 100-log hold and the warehouse lot), wagon, hall, inn, sawmill, warehouse, gatherer's shop, smithy shop, kiln, pavilion, iron tier, other trade shops, temple, job board ({p})")


def town_stores():
    """R-NPC-TOWN-STORES (Dave 22 Dec 2026, 30 Dec 2026): players may not take from town stores (a place: centre, log lot, yard); loose goods outside it are anyone's; the keeper sells the warehouse's goods."""
    items = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    trade = (ROOT / "src/stream/server_trade.gd").read_text(encoding="utf-8")
    talk = data("data/npcs/town_talk.json")["roles"]["keeper"]["nodes"]
    shop = data("data/npcs/town.json")["works"]["warehouse"].get("shop", {})
    check("R-NPC-TOWN-STORES", "if _town_locked(it) and str(it[\"by\"]) != key_of(peer):" in items and "town_store_at.call(" in items and "and not _town_owned(it)   # a town's pile is never a player's stock" in items and "if _town_store(it):" in items,
          "E, crafting and building stock and containers refuse a town's piles and stores")
    check("R-NPC-TOWN-STORES", bool(shop.get("warehouse")) and any(e.get("open_shop") for e in talk.get("sell", {}).get("effects", [])) and "warehouse_paid.call(npc_id, cost)" in trade,
          "the keeper's \"What do you have for sale?\" opens the warehouse list; the coin goes to the town")


def town_days_off():
    """R-NPC-TOWN-DAYS-OFF (Dave 22 Dec 2026; staggered 27 Dec): each worker has his own 2 days off; the inn, the temples and the guards work every day; a shop is closed on its keeper's days off."""
    town = data("data/npcs/town.json")
    server = (ROOT / "scenes/terrain_server/terrain_server.gd").read_text(encoding="utf-8")
    check("R-NPC-TOWN-DAYS-OFF", sorted(town.get("days_off_work", [])) == ["guard", "innkeeper", "temple_keeper"] and bool(town.get("days_off")),
          "town.json days_off_work is the inn, the temple keeper and the guards (%s)" % sorted(town.get("days_off_work", [])))
    check("R-NPC-TOWN-DAYS-OFF", "town_work.trade_closed(str(npc_id))" in server, "the trade refusal asks ServerTown.trade_closed, so a town shop does not trade on a day off")
    week = (ROOT / "src/stream/town_week.gd").read_text(encoding="utf-8")
    src = (ROOT / "src/stream/server_town.gd").read_text(encoding="utf-8")
    check("R-NPC-TOWN-DAYS-OFF", town.get("stagger_days_off") is True and 'rec.get("slot"' in week and "static func pay_day(" in week,
          "town.json stagger_days_off is on; town_week.gd moves each worker's week by his slot and has pay_day (Dave 27 Dec 2026: staggered days off)")
    check("R-NPC-TOWN-DAYS-OFF", "town_week.gd\").pay_day(" in src and "_work_day(_now(), town_of(str(rec.get(\"town\", \"\"))), rec)" in src,
          "the pay loop pays only on a worker's own work day, and trade_closed reads the keeper's own week")


def town_roads():
    """R-NPC-TOWN-ROADS (Dave 24 Dec 2026): the fresh water road and the rock road come first; roads keep 15 m from water."""
    src = (ROOT / "src/stream/server_town.gd").read_text(encoding="utf-8")
    m = re.search(r'const ROAD_ORDER := \[([^\]]*)\]', src)
    order = [x.strip().strip('"') for x in m.group(1).split(",")] if m else []
    check("R-NPC-TOWN-ROADS", order[:2] == ["fresh", "mountain"], f"server_town ROAD_ORDER starts with River Rd and the rock road ({order})")
    check("R-NPC-TOWN-ROADS", float(data("data/npcs/town.json")["roads"].get("water_clear_m", 0)) >= 15.0, "town.json roads water_clear_m keeps roads 15 m or more from the water")


def town_plant_paths():
    """R-NPC-TOWN-PLANT-PATHS (Dave 1 Jan 2027): town loggers plant no tree within 3 m of any path (from its edge; built or planned)."""
    items = (ROOT / "src/stream/server_items.gd").read_text(encoding="utf-8")
    check("R-NPC-TOWN-PLANT-PATHS", "const CREW_PLANT_PATH_CLEAR_M := 3.0" in items and 'if _spawn_zones.kind_near(at.x, at.y, CREW_PLANT_PATH_CLEAR_M + PATH_TRAMPLE_M, _items, "path_patch"):' in items,
          "crew_plant_tree refuses a seed within 3 m of a built path patch's edge")
    logger = (ROOT / "src/stream/town_logger.gd").read_text(encoding="utf-8")
    check("R-NPC-TOWN-PLANT-PATHS", "const PLANT_PATH_CLEAR_M := 3.0" in logger and "and not _near_path(paths, p):" in logger and '_add_line(out, Vector2(float(pts[k][0]), float(pts[k][1]))' in logger,
          "the logger's replant grid keeps 3 m off every town road and path line, built or planned")


def town_nearest_rock():
    """R-NPC-TOWN-NEAREST-ROCK (Dave 28 Dec 2026): Mountain Rd goes straight from the camp to the nearest boulder field, no bridge."""
    src = (ROOT / "src/stream/town_rock_seek.gd").read_text(encoding="utf-8")
    check("R-NPC-TOWN-NEAREST-ROCK", 'var from: Vector2 = Vector2(float(t["x"]), float(t["z"]))' in src and "var at: Vector2 = from + Vector2.from_angle(" in src and "if dry_line(town, from, at):" in src,
          "town_rock_seek rings out from the camp and counts a pile only when the straight line to it crosses no water")
    check("R-NPC-TOWN-NEAREST-ROCK", 'd >= float(run["best"][2])' in src and 'run["best"] = [p.x, p.z, d]' in src and 't["rock_near"] = true' in src,
          "the nearest pile of the ring wins and Mountain Rd goes to it (rock_near)")
    town = (ROOT / "src/stream/server_town.gd").read_text(encoding="utf-8")
    check("R-NPC-TOWN-NEAREST-ROCK", 'preload("res://src/stream/town_rock_seek.gd").seek(self, t)' in town and 'preload("res://src/stream/town_rock_seek.gd").own_road(self, t, key)' in town,
          "server_town runs the survey (seek) for a new town and keeps its own road (own_road)")
    check("R-NPC-TOWN-NEAREST-ROCK", 'if key == "mountain" and places.has("rock") and (not places.has("mountain") or bool(t.get("rock_near", false))):' in town and 'places[key] = places["rock"]' in town,
          "with rock_near, Mountain Rd's end is the found pile, not the high ground")
    test = (ROOT / "src/worldgen/tools/test_town.gd").read_text(encoding="utf-8")
    check("R-NPC-TOWN-NEAREST-ROCK", "\n\t_test_rock_seek()" in test and "func _test_rock_seek() -> void:" in test, "test_town runs _test_rock_seek")


def town_no_hard_prices():
    """R-NPC-TOWN-NO-HARD-PRICES (Dave 30 Dec 2026): no winter price ramp; no food price that rises in winter or in hard times."""
    def body(rel, name):
        src = (ROOT / rel).read_text(encoding="utf-8")
        i = src.index(f"static func {name}(")
        m = re.search(r"^(static func|func) ", src[i + 1:], re.M)
        text = src[i:i + 1 + m.start()] if m else src[i:]
        return "\n".join(line.split("#")[0] for line in text.splitlines())   # code only: a comment may say "winter"
    words = ("season", "winter", "off_season", "hard_times", "TownHardTimes", "larder_days", "level(")
    for rel, name in (("src/stream/town_trades.gd", "buy_value"), ("src/stream/town_trades.gd", "town_price"), ("src/stream/town_market_food.gd", "lot_price"), ("src/stream/town_inn_wants.gd", "give")):
        hit = [w for w in words if w in body(rel, name)]
        check("R-NPC-TOWN-NO-HARD-PRICES", not hit, f"{rel} {name} (a town food price) reads no season or hard-times level ({hit})")
    trade = data("data/items/coins.json")["trade"]
    check("R-NPC-TOWN-NO-HARD-PRICES", "off_season" not in trade, "no out-of-season price multiple in coins.json trade (Dave 30 Dec 2026: no winter pricing)")
    winter = sorted(k for k, r in data("data/items/items.json")["items"].items() if isinstance(r, dict) and "winter_mult" in r)
    check("R-NPC-TOWN-NO-HARD-PRICES", not winter, f"no item has a winter price multiple (winter_mult: {winter})")
    prices = (ROOT / "src/shared/trade_prices.gd").read_text(encoding="utf-8")
    check("R-NPC-TOWN-NO-HARD-PRICES", "season_mult" not in prices and "winter" not in "\n".join(l.split("#")[0] for l in prices.splitlines()), "TradePrices has no season or winter price factor")


def main():
    steps = {"R-ANIMAL-BEAR": lambda: bears(player_run_mps()), "R-HUD-STATUS": status_strip, "R-HUNT-TRAILS-MAP": tracking, "R-ITEM-WEIGHTS": seeds, "R-ITEM-BERRY-WEIGHTS": berry_weights,
             "R-STORE": names_and_storage, "R-FOOD-ONE-HONEY": one_honey, "R-CORE-NEWER-WINS": godot_guards, "R-HUD-PROMPTS": e_prompts,
             "R-FLORA-WITNESS-GLOW": witness_glow, "R-PLAYER-CRAWL": stealth, "R-HUNT-DEAD-NAME": dead_names, "R-HUNT-SIGN-SOUND": sign_sound, "R-CORE-PASS-OUT": pass_out,
             "R-ANIMAL-SEEN-FAR": seen_far, "R-MOVE-RUN-STRIDE": run_feet, "R-CRAFT-MAKING": campfire_both, "R-TEAM-LANE-C-DRIVE": lane_on_c, "R-TEAM-LESSONS": lessons_block, "R-ITEM-IRON-LOOK": iron_look,
             "R-RES-BOULDER-PHYSICS": rocks_at_rest, "R-FLORA-SOFTWOOD-HILLS": softwood_hills, "R-BUILD-ROOF-COVER-DOWN": roof_cover_down, "R-BUILD-BLUEPRINT-ORDER": blueprint_order, "R-BUILD-STAIR-TOP": stair_top, "R-BUILD-SNAP-TOGGLE": snap_toggle, "R-BUILD-ROOM-SMOKE": room_smoke, "R-BUILD-GLASS-WINDOWS": glass_windows, "R-BUILD-FIREPLACE-FIRE": fireplace_chimney, "R-BUILD-SAVED-PLANS": saved_plans, "R-BUILD-BLUEPRINT-REACH": blueprint_reach, "R-BUILD-SNAP-ALL": snap_all, "R-BUILD-TIER-MATERIALS": tier_materials, "R-FARM-PLANT-NO-LIMIT": plant_no_limit, "R-ANIMAL-ALLIGATOR": alligator, "R-HUD-INVENTORY-WORN": inventory_worn, "R-WATER-DRINK-FRESH": drink_fresh,
             "R-RES-DIG-STONES": dig_stones, "R-CRAFT-CAMPFIRE-CHARCOAL": campfire_charcoal, "R-CRAFT-KILN-WOOD": kiln_rules, "R-RES-LEAF-LITTER": leaf_litter, "R-RES-ROCK-PILES": rock_piles, "R-ITEM-PILE-HEAP": pile_heap, "R-FOOD-COOKED-FRESH": cooked_fresh,
             "R-SOUND-NO-STATION-OPEN": station_open_quiet, "R-ANIMAL-QUIET-WALK": quiet_walk, "R-SKILLS-OPEN": skills_open, "R-SKILLS": skills_train_at_top, "R-SKILLS-TRAINERS": skill_trainers, "R-SKILLS-ATHLETICS": athletics_physical, "R-SURV-DRYING": wet_rules,
             "R-ANIMAL-CHICKEN-COOP": chicken_coop, "R-ANIMAL-TAME-FEEDING": tame_feeding, "R-ANIMAL-CAGES": cages, "R-ANIMAL-COOP-TIERS": coop_tiers, "R-ANIMAL-COOP-FORGIVING": coop_tiers, "R-ANIMAL-COOP-BREEDING": coop_breeding, "R-ANIMAL-RABBIT-BREEDING": rabbit_breeding, "R-ANIMAL-BIRD-REUSE": bird_reuse, "R-BUILD-TENT": tent, "R-BUILD-BARN-DOORS": barn_doors, "R-BUILD-WALL-COSTS": wall_costs, "R-BUILD-TIER-LOOKS": tier_looks, "R-BUILD-TIER-WEAR": tier_wear, "R-BUILD-PLACE-FREE": place_free, "R-SKILL-STEALTH": stealth_skill, "R-ANIMAL-EYES-LIGHT": eyes_light, "R-TRADE-BUYS-ALL": trade_buys_all, "R-TRADE-SHELF-MIN": trade_shelf_min, "R-TRADE-BEAST-MASTER": beast_master, "R-BUILD-FISH-TRAP-WATER": fish_trap_water, "R-BUILD-IN-WATER": build_in_water, "R-BUILD-SAWMILL-BASE": sawmill_base, "R-BUILD-FOUNDATION-SLOPE": foundation_slope, "R-BUILD-FURNITURE-FLUSH": furniture_flush, "R-FISH-GEAR-TIERS": fish_gear, "R-ITEM-DECONSTRUCT": deconstruct, "R-UI-SCALE": ui_scale, "R-UI-NO-ADMIN-KEYS": no_admin_keys, "R-BUILD-KNIFE-SMALL": knife_small, "R-BUILD-BARREL-HAMMER": barrel_hammer, "R-UI-SCREENSHOTS": screenshots, "R-ITEM-PICKUP-100": pickup_100, "R-CREATURE-DRAGON-TALK": dragon_talk, "R-COMFORT-REST": comfort_rest, "R-NPC-CAMP-WAGONS": camp_wagons, "R-NPC-TOWN-BUILD-ORDER": town_build_order, "R-NPC-TOWN-STORES": town_stores, "R-NPC-TOWN-DAYS-OFF": town_days_off, "R-NPC-TOWN-ROADS": town_roads, "R-NPC-TOWN-NEAREST-ROCK": town_nearest_rock, "R-NPC-TOWN-PLANT-PATHS": town_plant_paths, "R-NPC-TOWN-NO-HARD-PRICES": town_no_hard_prices, "R-FISH-RIVER-NET": river_net, "R-FISH-TRAP-ROPE": trap_rope, "R-FISH-TRAP-SHELLFISH": trap_shellfish, "R-BUILD-WALL-SIZES": wall_sizes, "R-ITEM-CRAFT-QUALITY": craft_quality, "R-CRAFT-SAWMILL-WHEEL": sawmill_wheel, "R-ANIMAL-LOG-SKID": log_skid, "R-FARM-BLUEBERRY": blueberry_bush, "R-BUILD-HAMMER-MENU": hammer_menu, "R-BUILD-BLUEPRINT-AIM": blueprint_aim, "R-INV-E-EATS-ANYWHERE": e_eats_anywhere, "R-BUILD-BRIDGES": bridges,
             "R-WATER-DIG-LEVEL": dig_level, "R-FARM-GARDEN-LEVEL": garden_level, "R-FARM-WILD-CARROT": wild_carrot, "R-FARM-SEED-CHANCE": seed_chance, "R-SOUND-HEART-POUND": heart_and_faint,
             "R-HUNT-PIT-KITS": pit_kits, "R-HUNT-PIT-FALL": pit_fall, "R-ANIMAL-RABBIT-SIZE": rabbit_size, "R-HUNT-STICK-LIVE": stick_live, "R-ITEM-SAW-METAL": saw_metal, "R-ITEM-COPPER-TOOLS": copper_tools, "R-ITEM-PURPOSE": item_purpose, "R-ITEM-NO-HORN-PANES": lanterns, "R-ITEM-HAND-LANTERNS": lanterns, "R-UI-FAVOURITE": favourites, "R-UI-NAME-STORAGE": name_storage, "R-SKILLS-TITLES": skill_titles, "R-TRADE-SALES-STALL": sales_stall,
             "R-ASSET-NO-REMAKE": no_remake, "R-CHAR-STYLES": player_styles, "R-CHAR-HAIR-STYLES": hair_any_body, "R-COMBAT-HIT-FELT": hit_felt, "R-COMBAT-DODGE": dodge, "R-COMBAT-SWORD": sword, "R-GOALS-ORDER": goals_order, "R-GOALS-TOOL-CARE": tool_care, "R-GOALS-CLOTHING-FIRST": clothing_first, "R-RES-MINE-SHAFTS": mine_shafts, "R-RES-LOG-PILES": log_piles, "R-HUD-SKILL-UP": skill_notice, "R-RES-COPPER-TIN": copper_in_tin_layer, "R-HAUL-SLEIGHS": haul_sleighs, "R-CTRL-PICKUP-RETICLE": pickup_reticle, "R-CTRL-GATHER-FROM-VIEW": gather_from_view, "R-HAUL-NO-BREAKAWAY": haul_no_breakaway, "R-BUILD-ROOF-65": roofs,
             "R-HUD-INNER-VOICE-GUIDE": inner_voice_guide, "R-HUD-INNER-VOICE-HELLO": inner_voice_hello, "R-HUD-INNER-VOICE-HINTS": inner_voice_hints, "R-HUD-INNER-VOICE-MISSING": inner_voice_missing, "R-HUD-RED-TEXT": red_text, "R-PLAYER-NAME-HIDE": name_hide, "R-CTRL-TRANSFER-HOTBAR": hotbar_transfer, "R-TEAM-CATEGORY-DOCS": category_docs, "R-CLOTH-STEALTH-GEAR": stealth_gear,
             "R-RES-ALL-ROCKS-BREAK": all_rocks_break, "R-RES-BOULDER-ORE": boulder_ore, "R-MAP-NO-GPS": no_gps, "R-MAP-BARK-SHARE": bark_share, "R-MAP-LOOK": map_every_rock, "R-PLAYER-SWIM-REST": swim_rest, "R-HUD-ANGLE-INSPECT": angle_inspect, "R-PACK-INSTALL-FOLDER": install_folder, "R-SEA-LOG-RAFT": log_raft, "R-SEA-OUTRIGGED-CANOE": outrigged_canoe}
    for key, step in steps.items():
        try:
            step()
        except (KeyError, TypeError, ValueError, AttributeError, OSError, StopIteration) as e:   # a row or key the check reads is gone: a failure, not a crash
            check(key, False, f"the data this check reads is missing or changed shape ({type(e).__name__}: {e})")
    rulings = ruling_lines()
    for key in {k for k, _, _ in results}:
        check(key, key in rulings, f"{key} is in docs/RULINGS.md")
    failed = 0
    for key in KNOWN_OPEN:
        if key not in rulings:
            failed += 1
            print(f"FAIL {key} is in KNOWN_OPEN but not in docs/RULINGS.md: settle it, then take it out")
    for key, ok, what in results:
        if ok:
            continue
        kind = re.match(r"^- \*\*R-[A-Z0-9-]+\*\* · [^·]+ · (rule|suggestion|unclear) · ", rulings.get(key, ""))
        if kind and kind.group(1) == "suggestion":
            print(f"NOTE {key}: {what} [a suggestion: if play-testing showed better, change the line and tell the coordinator; does not block]")
        elif "unverified" in rulings.get(key, ""):
            print(f"WARN {key}: {what} [the ruling is marked unverified: tell the coordinator, do not block]")
        elif key in KNOWN_OPEN:
            print(f"OPEN {key}: {what} [{KNOWN_OPEN[key]}]")
        else:
            failed += 1
            print(f"FAIL {key}: {what}")
    passed = sum(1 for _, ok, _ in results if ok)
    print(f"dave rules: {passed} pass, {failed} fail, {sum(1 for k, ok, _ in results if not ok and k in KNOWN_OPEN)} open (FAIL blocks a merge; OPEN, WARN and NOTE do not)")
    for key in KNOWN_OPEN:
        if all(ok for k, ok, _ in results if k == key):
            failed += 1
            print(f"FAIL {key} now passes: take it out of KNOWN_OPEN")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
