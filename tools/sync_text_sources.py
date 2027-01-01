#!/usr/bin/env python3
"""Keeps the copied text files in step with the files the game loads (coordinator 22 Dec 2026: "add a check so they cannot drift again").

Two files hold copies of text that the game reads from somewhere else:

1. data/items/gathered_text.json: the inspect texts that tools/gen_gathered_items.py merges into gathered.json. gathered.json is what
   the game loads, so it is the truth: a text edited there by hand is copied back here, or the next generator run would undo the edit.
2. data/items/encyclopedia.json: nothing in the game reads it, but the tester site's A-Z list (tools/wiki_howto.py) reads its world
   lines ("Found in...", "Dropped by..."). For each live item:
   - description = the item's own description (items.json or gathered.json);
   - the made lines in how_to_get (old "Craft ...", "Build with ..." lines) = the lines tools/wiki_howto.py makes from recipes.json,
     cooking.json and blueprints.json; the world lines stay as written;
   - the "Used in X" lines in used_for = one line for each live recipe or blueprint that spends it; other lines stay.
   Retired and planned entries are left alone.

Usage:
    python3 tools/sync_text_sources.py           # list what is out of step, change nothing (exit 1 when anything is)
    python3 tools/sync_text_sources.py --write   # rewrite the two files
tools/check_player_text.py calls drift() and fails on any line it returns.
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
D = ROOT / "data" / "items"
sys.path.insert(0, str(ROOT / "tools"))
import wiki_howto  # noqa: E402

MADE_LINE = wiki_howto.MADE_LINE
USED_LINE = re.compile(r"Used (in|to build) ")   # "Used to build X" is an older form of the same line
ADDON_LINE = re.compile(r"(Raises a .* one level|Opens at level \d+: )")   # a station add-on's lines (QA #236), made here from the data
DATA_LINE = wiki_howto.DATA_LINE   # what an item does, read from the data (wiki_howto.data_uses)
# Held by an open PR that writes their entries and lines itself (coordinator 1 Jan 2027): #3231 the rain cloaks, the fireplace thread's sand PR
# the sand and gravel lines. shortcut: drop a key from here when its PR merges.
HELD_ELSEWHERE = {"wool_cloak", "wool_coat", "oilcloth_cloak", "sand", "gravel"}


def _name(game, iid):
    return game.get(iid, {}).get("name", iid.replace("_", " ")).lower()


def world_lines(game):
    """item id -> a how-to-get line made from tools/encyclopedia_reach.py's first source, for an entry with no line yet (coordinator 1 Jan 2027:
    gaps filled from the data). The line is then a world line in encyclopedia.json and stays as written. "" when the source says nothing a
    player can use (the code hands it out)."""
    import encyclopedia_reach
    reach = encyclopedia_reach.Reach()
    reach.run()
    flora = reach.flora
    structures = _load("structures.json")["structures"]
    def place(kind):
        d = structures.get(kind, {})
        return _name(game, d.get("item") or d.get("kit") or kind) if isinstance(d, dict) else kind.replace("_", " ")
    rules = [
        (r"a flora yield$", lambda m, k: "Gather it from a wild %s." % wiki_howto._and(sorted({(e.get("display") or e["name"]).lower() for e in flora if k in e.get("yields", []) and e.get("kind") != "tree"})[:3], "or")),
        (r"a shrub dug up whole \((\w+)\)$", lambda m, k: "Dig up a wild %s whole with a %s." % (_name(game, k).replace(" bush", "").rstrip(), _name(game, m.group(1)).split(" - ")[-1] if " - " in _name(game, m.group(1)) else "pick")),
        (r"grown from (\w+) \((\w+)\)$", lambda m, k: "Grow it in a garden from %s, then reap it." % _name(game, m.group(1))),
        (r"a (\w+) hen's brood in a coop$", lambda m, k: "Hatched by a %s hen kept in a coop." % m.group(1)),
        (r"a young (\w+) grown in a coop$", lambda m, k: "A young %s grows into one in a coop." % m.group(1)),
        (r"a litter of a (\w+) kept in a cage$", lambda m, k: "Born to a %s kept in a cage." % _name(game, m.group(1))),
        (r"a live (\w+) from a (\w+)$", lambda m, k: "Caught alive in a %s." % place(m.group(2))),
        (r"a (\w+) taken whole from a snare$", lambda m, k: "Caught whole in a snare."),
        (r"a (\w+) killed \(Use\)$", lambda m, k: "Kill a %s you hold (use it)." % _name(game, m.group(1))),
        (r"smelted at the (\w+) \(job \w+\)$", lambda m, k: "Made at the %s." % place(m.group(1))),
        (r"a sap tap on a (.+)$", lambda m, k: "Drips from a sap tap set on a %s." % m.group(1)),
        (r"(\w+) dried on a (.+)$", lambda m, k: "Dry %s on a %s." % (m.group(1), m.group(2).lower())),
        (r"(\w+) roasted at a fire$", lambda m, k: "Roast %s at a fire." % m.group(1)),
    ]
    out = {}
    for iid, why in reach.why.items():
        for pat, make in rules:
            m = re.match(pat, str(why))
            if m:
                out[iid] = make(m, iid)
                break
    return out


def listed(key, it, groups, placed):
    """Whether an item should have an encyclopedia entry: a live item a player can hold. Not an ingredient group (a recipe's "any of"), a
    placed piece's own item (its kit has the entry), a beast sold as a live animal, a future placeholder or wiki_howto.SKIP."""
    return not (it.get("retired") or it.get("future") or it.get("beast_of") or key in groups or key in placed or key in wiki_howto.SKIP)


def _addon_lines():
    """item key -> the used_for lines of a station add-on (structures.json addon_of; QA #236 "what do vice and toolrack do?"): what it raises and,
    for each level it can reach, the recipes that level opens. Its kit item gets the same lines."""
    structures = _load("structures.json")["structures"]
    recipes = [r for r in _load("recipes.json")["recipes"].values() if isinstance(r, dict) and not r.get("retired")]
    out = {}
    for kind, d in structures.items():
        station = d.get("addon_of")
        if not station or d.get("adds_level", True) is False or d.get("retired"):
            continue
        reach = int(max((float(s.get("addon_reach_m", 5.0)) for s in structures.values() if s.get("station") == station), default=5.0))
        kinds = sum(1 for s in structures.values() if s.get("addon_of") == station and s.get("adds_level", True) is not False and not s.get("retired"))
        lines = ["Raises a %s within %d m one level (different add-ons add up, %d in all)" % (station, reach, kinds)]
        for level in range(2, 2 + kinds):
            names = sorted({r.get("name", "") for r in recipes if r.get("station") == station and int(r.get("station_level", 1)) == level})
            if names:
                lines.append("Opens at level %d: %s" % (level, ", ".join(names)))
        for key in (d.get("item", kind), d.get("kit")):
            if key:
                out[key] = lines
    return out


def _load(name):
    with open(D / name, encoding="utf8") as f:
        return json.load(f)


def _synced():
    """Returns (gathered_text, encyclopedia) as they should be, and the list of differences from the files on disk."""
    gathered = _load("gathered.json")["items"]
    items = _load("items.json")["items"]
    text = _load("gathered_text.json")
    enc = _load("encyclopedia.json")
    diffs = []

    for key, old in text["descriptions"].items():
        new = gathered.get(key, {}).get("description")
        if new and new != old:
            diffs.append("gathered_text.json %s: %r is not the game's %r" % (key, old, new))
            text["descriptions"][key] = new

    game = dict(gathered, **items)
    made, used = wiki_howto.made_and_used(_load, game)
    addon = _addon_lines()
    data = wiki_howto.data_uses(_load, game)
    crops = _load("crops.json")["crops"]
    fish = wiki_howto.fish_of(_load("cooking.json"))
    groups, placed = _groups_placed()
    uses_note = _load("item_uses.json")["uses"]
    for key, it in game.items():   # a live item with no entry gets one (its obtainable_now comes from tools/encyclopedia_reach.py --write)
        if key not in enc["items"] and key not in HELD_ELSEWHERE and listed(key, it, groups, placed):
            diffs.append("encyclopedia.json %s: no entry" % key)
            enc["items"][key] = {"name": it.get("name", key), "kind": it.get("kind", "material"), "description": it.get("description", ""), "how_to_get": [], "used_for": [], "obtainable_now": False}
    world_of = None
    for key, e in enc["items"].items():
        it = game.get(key)
        if it is None or it.get("retired") or e.get("status") in ("retired", "planned"):
            continue
        desc = it.get("description")
        if desc and e.get("description") != desc:
            diffs.append("encyclopedia.json %s description: %r is not the game's %r" % (key, e.get("description"), desc))
            e["description"] = desc
        twins = [k for k, v in items.items() if v.get("name") == it.get("name") and not v.get("retired")] or [key]
        lines = list(dict.fromkeys(sum((made.get(k, []) for k in twins), [])))
        world = [h for h in e.get("how_to_get", []) if not MADE_LINE.match(h) and not h.startswith("Not yet")]
        get = lines + world
        own = wiki_howto.own_get(key, crops, fish, bool(get)) if key not in HELD_ELSEWHERE else ""
        if own and not get:
            get = [own]
        if not get and key not in HELD_ELSEWHERE:
            world_of = world_of if world_of is not None else world_lines(game)
            if world_of.get(key):
                get = [world_of[key]]
        if get != e.get("how_to_get", []):
            diffs.append("encyclopedia.json %s how_to_get: %s is not %s" % (key, e.get("how_to_get"), get))
            e["how_to_get"] = get
        spent = sorted(set(sum((used.get(k, []) for k in twins), [])) - {it.get("name")})
        other = [u for u in e.get("used_for", []) if not USED_LINE.match(u) and not ADDON_LINE.match(u) and not DATA_LINE.match(u)]
        note = re.sub(r"\s*\([^)]*\)", "", uses_note.get(key, ""))   # item_uses.json, cleaned as the wiki shows it (wiki_howto._rows)
        if note and not wiki_howto.TEAM_TEXT.search(note) and note not in other:
            other.append(note)
        use = addon.get(key, []) + ["Used in " + n for n in spent] + ([] if key in HELD_ELSEWHERE else data.get(key, [])) + other
        if use != e.get("used_for", []):
            diffs.append("encyclopedia.json %s used_for: %s is not %s" % (key, e.get("used_for"), use))
            e["used_for"] = use
    return text, enc, diffs


def _groups_placed():
    groups = {k for k, v in _load("wood_species.json").get("ingredient_groups", {}).items() if isinstance(v, list)}
    placed = {d["item"] for d in _load("structures.json")["structures"].values() if isinstance(d, dict) and d.get("item") and d.get("kit") and d["item"] != d["kit"]}
    return groups, placed


def drift():
    return _synced()[2]


def gaps():
    """What a player cannot learn (coordinator 1 Jan 2027; tools/check_player_text.py fails on each): a live item with no entry, and an entry a
    player can reach (not planned or retired) with no how_to_get or no used_for line. Fix: write the data (a recipe, item_uses.json, a world
    line), then python3 tools/sync_text_sources.py --write and python3 tools/encyclopedia_reach.py --write."""
    items = dict(_load("gathered.json")["items"], **_load("items.json")["items"])
    enc = _load("encyclopedia.json")["items"]
    groups, placed = _groups_placed()
    out = []
    for key, it in sorted(items.items()):
        if key in HELD_ELSEWHERE or not listed(key, it, groups, placed):
            continue
        e = enc.get(key)
        if e is None:
            out.append("%s: no encyclopedia entry" % key)
            continue
        if e.get("status") in ("retired", "planned") or not e.get("obtainable_now"):
            continue
        for part in ("how_to_get", "used_for"):
            if not e.get(part):
                out.append("%s: no %s line" % (key, part))
    return out


# Gaps owed when the check came in (1 Jan 2027): each needs a fact the data does not hold (a use that is not built yet, a tool's world use
# that is not in TOOL_USE). check_player_text fails on any gap NOT in this list, so a new item without text fails; remove a line when it is filled.
KNOWN_GAPS = {
    "advanced_well: no used_for line",
    "bee_smoker_dark: no used_for line",
    "beeswax: no how_to_get line",
    "belladonna_leaves: no used_for line",
    "bellows: no used_for line",
    "bird_trap: no used_for line",
    "blueberry_pulp: no how_to_get line",
    "burrs: no used_for line",
    "cactus_pads: no used_for line",
    "carcass: no used_for line",
    "carved_stone_block: no used_for line",
    "chick: no used_for line",
    "clan_map: no used_for line",
    "clay_jug: no used_for line",
    "compost: no used_for line",
    "copper_drip_head: no used_for line",
    "crude_table: no used_for line",
    "deer_call: no used_for line",
    "dye: no used_for line",
    "echo_moss: no used_for line",
    "fallow_block: no used_for line",
    "fallow_soil: no used_for line",
    "feedbag: no used_for line",
    "felled_trunk: no used_for line",
    "fishing_bait: no used_for line",
    "fodder: no used_for line",
    "foxglove_leaves: no used_for line",
    "frostglass_petals: no used_for line",
    "gloaming_star: no used_for line",
    "gloomthistle_down: no used_for line",
    "gloomthistle_heads: no used_for line",
    "grindstone: no used_for line",
    "grouse_chick: no used_for line",
    "henbane_leaves: no used_for line",
    "henbane_seeds: no used_for line",
    "hide_scraper: no used_for line",
    "honey_flowers: no used_for line",
    "horn: no used_for line",
    "hushfern_fronds: no used_for line",
    "irrigation_trench: no used_for line",
    "lantern_dew: no used_for line",
    "large_bowl: no used_for line",
    "large_garden_plot: no used_for line",
    "lavender_flowers: no used_for line",
    "logging_bridle: no used_for line",
    "mine_shaft: no used_for line",
    "mournbloom_petals: no used_for line",
    "mug: no used_for line",
    "nightcrown_blooms: no used_for line",
    "oil: no used_for line",
    "ornate_table: no used_for line",
    "owlpetals: no used_for line",
    "pheasant_chick: no used_for line",
    "pilgrims_cup_pitchers: no used_for line",
    "pilgrims_cup_water: no used_for line",
    "pit_cover: no used_for line",
    "pit_huge: no used_for line",
    "pit_large: no used_for line",
    "pit_spiked: no used_for line",
    "pit_spiked_huge: no used_for line",
    "pit_spiked_large: no used_for line",
    "primitive_well: no used_for line",
    "quenchbell_heads: no used_for line",
    "quenching_trough: no used_for line",
    "rope_net: no used_for line",
    "sawbuck: no used_for line",
    "seeds: no used_for line",
    "sevenyear_blossoms: no used_for line",
    "shore_net: no used_for line",
    "small_garden_plot: no used_for line",
    "snare: no used_for line",
    "snowball: no how_to_get line",
    "snowball: no used_for line",
    "spines: no used_for line",
    "splint: no used_for line",
    "spyglass: no used_for line",
    "stillwater_petals: no used_for line",
    "stillwater_seeds: no used_for line",
    "storage_sign: no used_for line",
    "stuffing: no used_for line",
    "sunsilver_leaves: no used_for line",
    "tent: no used_for line",
    "tidecrown_pearls: no used_for line",
    "tilled_bed: no used_for line",
    "tilled_block: no used_for line",
    "warehouse_desk: no used_for line",
    "waterskin: no used_for line",
    "whetstone: no used_for line",
    "whisperfern_fronds: no used_for line",
    "wild_beehive: no how_to_get line",
    "window_shutters: no used_for line",
    "window_shutters_2x2: no used_for line",
    "wispbloom_heads: no used_for line",
    "wooden_bowl: no used_for line",
    "wooden_pipe: no used_for line",
}


def new_gaps():
    return [g for g in gaps() if g not in KNOWN_GAPS]


def main():
    text, enc, diffs = _synced()
    if "--write" in sys.argv:
        for name, table in (("gathered_text.json", text), ("encyclopedia.json", enc)):
            (D / name).write_text(json.dumps(table, indent="\t", ensure_ascii=False) + "\n", encoding="utf8")
        print("sync_text_sources: %d change(s) written" % len(diffs))
        return 0
    for d in diffs:
        print(d)
    print("sync_text_sources: %d difference(s)" % len(diffs))
    return 1 if diffs else 0


if __name__ == "__main__":
    sys.exit(main())
