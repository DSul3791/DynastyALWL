# The Game Wiki's A-Z item list (Dave 15 Dec 2026: "these sort of instructions need to be developed for all items in the game.
# we should have a dictionary like instruction list of items. Alphabetical. then we need to make sure its on the Wiki").
# One entry per item a player can get now: what it is, how to get it, what it is for, and the goal hint that teaches it.
# Made from the data, so it stays true when the data changes: recipes.json (hand and station crafts), blueprints.json (hammer and
# knife builds), the starter and camp goal hints, item_uses.json. World sources (gathered, mined, butchered, dug) come from the
# hand-written how_to_get lines in encyclopedia.json; its obtainable_now flag (tools/encyclopedia_reach.py) picks the items.
# Read by tools/make_wiki.py (table spec "howto").
import re

GOAL_FILES = ("starter_goals.json", "camp_goals.json")
MAX_USES = 12   # longer "Used in" lists are cut with "and N more"
# How to get an item that no recipe, blueprint or encyclopedia line covers (checked against the data 15 Dec 2026).
OWN_GET = {
	"carcass": "Kill an animal.",
	"crab_meat": "Gather it on the shore.",
	"driftwood": "Pick it up on river banks and shores.",
	"remains": "Found in the world.",
	"rotten_food": "Food goes rotten when you keep it too long.",
	"seaweed": "Gather it on the shore.",
	"seed_bundle": "Comes with a felled tree.",
	"shellfish": "Gather it on the shore.",
	"tree_roots": "Comes from the base of a felled tree.",
	"water": "Fill a water container at fresh water.",
}
SKIP = {"vegetable", "path_patch", "net_trap_set"}   # a recipe group name, trodden ground and a set trap: not items you get
NO_TIP = {"tin_ore"}   # the goal hint tells where a rare thing lies: keep the mystery (Dave 7 Dec 2026)
GROUND = {"soil", "sand", "gravel"}
# A how-to-get line that says how to make it, old ("Craft ...", "Build with ...") or as made_and_used writes it; any other line is a world source.
MADE_LINE = re.compile(r"(Craft|Build with|Make |Cook |Hold a (hammer|knife), right click and pick )")
TEAM_TEXT = re.compile(r"planned|retired|old saves|backlog|code|blueprint uses", re.I)   # item_uses lines meant for the team


def _station_names(items, structures):
	"""station -> {level: the placed piece's name}."""
	names = {}
	for st in structures.values():
		if not isinstance(st, dict) or not st.get("station"):
			continue
		name = items.get(st.get("item") or st.get("kit"), {}).get("name")
		if name:
			names.setdefault(st["station"], {}).setdefault(int(st.get("station_level", 1)), name)
	return names


def _station(names, station, level):
	"""The lowest piece that works the station at this level."""
	lv = names.get(station)
	if not lv:
		return station.replace("_", " ").capitalize()
	ok = [l for l in lv if l >= level]
	return lv[min(ok)] if ok else lv[max(lv)]


def _goal_hints(load, structures):
	"""item id -> the hint of the first goal that checks it."""
	hints = {}
	for f in GOAL_FILES:
		for g in load(f)["goals"]:
			chk = g.get("check") or {}
			ids = []
			for k in ("made_item", "got_item", "have_item", "or_have"):
				if isinstance(chk.get(k), str):
					ids.append(chk[k])
			for k in ("made_item_any", "made_item_all", "have_item_any", "what_any"):
				ids += [x for x in chk.get(k) or [] if isinstance(x, str)]
			if isinstance(chk.get("what"), str):
				w = chk["what"]
				st = structures.get(w)
				ids.append(st.get("item") if isinstance(st, dict) and st.get("item") else w)
			for i in ids:
				if g.get("hint"):
					hints.setdefault(i, g["hint"])
	return hints


def _amounts(pairs, items):
	return ", ".join(f'{n} {items[i]["name"] if i in items else i.replace("_", " ")}' for i, n in pairs)


def entries(load, items):
	"""Returns a list of {key, name, desc, get: [..], use: [..], tip, retired_ids} sorted A-Z. load(name) reads data/items/<name>."""
	items = dict(load("gathered.json")["items"], **items)   # plant yields live in their own table
	items.setdefault("water", {"name": "Water", "retired": True})   # drawn from a river or lake, never a pack item of its own
	structures = load("structures.json")["structures"]
	enc = load("encyclopedia.json")["items"]
	uses_note = load("item_uses.json")["uses"]
	cooking = load("cooking.json")
	crops = load("crops.json")["crops"]
	tips = _goal_hints(load, structures)
	made, used = made_and_used(load, items)
	fish = fish_of(cooking)
	return _rows(items, enc, made, used, uses_note, crops, fish, tips, data_uses(load, items))


def made_and_used(load, items):
	"""item id -> the lines that say how to make it (recipes, cooking, blueprints), and item id -> the names of what spends it.
	Also used by tools/sync_text_sources.py for encyclopedia.json, so the two never tell a player different things."""
	recipes = load("recipes.json")["recipes"]
	blueprints = load("blueprints.json")["blueprints"]
	structures = load("structures.json")["structures"]
	cooking = load("cooking.json")
	names = _station_names(items, structures)
	made, used = {}, {}
	def gone(i):
		return i not in items or (items[i].get("retired") and i != "water")
	for r in recipes.values():
		if r.get("retired") or r.get("locked") or any(gone(n[0]) for n in r["needs"] + r.get("keeps", [])):
			continue
		out = r["gives"][0]
		if r.get("station"):
			lvl = int(r.get("station_level", 0))
			where = "Make at the " + _station(names, r["station"], lvl)
		else:
			where = "Make by hand in the inventory (I)"
		line = f'{where}: {_amounts(r["needs"], items)}.'
		if r.get("keeps"):
			line += f' Keep {_amounts(r["keeps"], items)} in your pack (not used up).'
		if r["gives"][1] > 1:
			line += f' Makes {r["gives"][1]}.'
		made.setdefault(out, []).append(line)
		for need in r["needs"]:
			used.setdefault(need[0], []).append(r["name"])
	raws = {}
	for raw, cooked in cooking["cooks_into"].items():
		if not gone(raw):
			raws.setdefault(cooked, []).append(items[raw]["name"])
	for cooked, r in raws.items():
		made.setdefault(cooked, []).append(f'Cook {" or ".join(sorted(r))} on a lit campfire.')
	for b in blueprints.values():
		if b.get("retired") or b.get("locked") or b.get("removed") or any(gone(n[0]) for n in b["cost"]):
			continue
		st = structures.get(b["structure"])
		iid = st.get("item") if isinstance(st, dict) else None
		if not iid:
			continue
		tool = "knife" if b.get("tool") == "knife" else "hammer"
		made.setdefault(iid, []).append(f'Hold a {tool}, right click and pick {b["name"]}: {_amounts(b["cost"], items)}.')
		for need in b["cost"]:
			used.setdefault(need[0], []).append(b["name"])
	groups = {k: v for k, v in load("wood_species.json").get("ingredient_groups", {}).items() if isinstance(v, list)}
	for group, members in groups.items():   # a recipe asking for a group (berries, apples, log) is filled by any member: each member is used in it too
		for member in members:
			if member != group and group in used:
				used.setdefault(member, []).extend(n for n in used[group] if n not in used.get(member, []))
	return made, used


# What an item does, from the data, for items no recipe spends (encyclopedia gaps, coordinator 1 Jan 2027: "players cannot learn what those
# things are for"). Each line starts with one of DATA_LINE's words, so tools/sync_text_sources.py can make them again after a data change.
DATA_LINE = re.compile(r"(Poisonous: |Smelted:? |Worn on the |Eaten: |Kept in your pack |Weapon: |Shield: |Station: |Tool: |Carries |Built: |Placed: |Stores |Fire: |Medicine: |Ammunition: )")
# The one thing the data cannot say: what a tool class does in the world (each checked against server_items.gd, 1 Jan 2027).
TOOL_USE = {
	"axe": "fells trees and cuts up logs",
	"pick": "mines rock and ore",
	"shovel": "digs and fills the ground",
	"hoe": "makes garden beds, paths and level ground",
	"rake": "rakes fallen leaves into piles under hardwood trees",
	"sickle": "reaps grain and cuts plants",
	"scythe": "reaps grain, as a sickle does",
	"hammer": "builds blueprints and repairs placed pieces",
	"knife": "skins and butchers carcasses",
	"rod": "catches fish",
	"smoker": "calms a wild hive when lit, so you can take the hive",
}
# A placed piece's part of a building (structures.json piece_kind) and what E does on it (structures.json use; server_items.gd _use_structure).
PIECE_WORDS = {"wall": "wall", "door": "door", "roof_hip": "roof corner", "roof_gable": "gable", "roof_panel": "roof", "roof_tri": "triangle roof",
	"fence": "fence", "pillar": "pillar", "floor": "ceiling", "beam": "beam", "railing": "railing", "glass": "window", "wall_top": "wall top"}
USE_WORDS = {"sit": "sit on it with E", "light": "light it with E and its fuel in your pack; it lights the ground around it",
	"set_spawn": "sleep in it with E and you wake there after you die", "split_log": "split logs on it into firewood",
	"tap": "fill a water container at it", "unpile": "take its stones back with E"}
# Held by an open PR that writes their entries and lines itself (coordinator 1 Jan 2027): #3231 the rain cloaks, the fireplace thread's sand PR
# the sand and gravel lines. No data lines are added for them here or in tools/sync_text_sources.py. shortcut: drop a key when its PR merges.
HELD_ELSEWHERE = {"wool_cloak", "wool_coat", "oilcloth_cloak", "sand", "gravel"}
BAG_WORDS = {"any": "things", "small": "small things", "small_tool": "small tools", "arrow": "arrows", "consumable": "food or medicine", "blade": "blades"}   # bag_rules.gd bag_takes
SLOT_WORDS = {"body": "body", "legs": "legs", "feet": "feet", "head": "head", "hands": "hands", "waist": "waist", "back": "back", "neck": "neck", "shoulder": "shoulder", "strap": "shoulder strap"}


def _a(word):
	"""'a' or 'an' before a word: an axe, an elder, a wild rose."""
	return ("an " if word[:1].lower() in "aeiou" else "a ") + word


KIND_STORE_WORDS = {"clothing": "clothes", "gear": "gear", "medicine": "medicines", "container": "containers", "tool": "tools"}   # items.json kinds a store takes (structures.json takes_kinds)


def _things(n, one, many):
	return f"{n:g} {one if n == 1 else many}"


def _and(names, word="and"):
	names = list(names)
	return names[0] if len(names) == 1 else ", ".join(names[:-1]) + " " + word + " " + names[-1]


def _some(names):
	names = sorted(set(names))
	more = f" and {len(names) - MAX_USES} more" if len(names) > MAX_USES else ""
	return ", ".join(names[:MAX_USES]) + more


def _flora_entries():
	import json, pathlib
	return json.loads((pathlib.Path(__file__).resolve().parent.parent / "data" / "tables" / "flora.json").read_text(encoding="utf8"))["entries"]


def data_uses(load, items):
	"""item id -> the lines DATA_LINE marks: what it does, read from items.json, vitals.json, recipes.json, structures.json and blueprints.json."""
	recipes = load("recipes.json")["recipes"]
	structures = load("structures.json")["structures"]
	blueprints = load("blueprints.json")["blueprints"]
	vitals = load("vitals.json")
	food = vitals.get("food", {})
	cooking = load("cooking.json")
	bow = load("bow.json")
	shooters = {}
	for b, row in bow.get("bows", {}).items():
		for a in row.get("ammo", bow.get("ammo", [])) if isinstance(row, dict) else []:
			shooters.setdefault(a, []).append(items.get(b, {}).get("name", b))
	for a in bow.get("ammo", []):
		shooters.setdefault(a, ["a bow"])
	fuel_ids = set(cooking.get("fuel", {}))
	smelting = structures.get("smelting", {}) if isinstance(structures.get("smelting"), dict) else load("structures.json").get("smelting", {})
	smelt_in = {}   # ore -> its smelt lines (server_smelter.gd: a built smelter runs the jobs its structures.json "smelt".jobs lists)
	def _nm(i):
		return items.get(i, {}).get("name", i.replace("_", " "))
	for job_key, job in smelting.get("jobs", {}).items():
		at = sorted(_nm(st.get("item", k)) for k, st in structures.items() if isinstance(st, dict) and st.get("use") == "smelt" and not st.get("retired") and job_key in st.get("smelt", {}).get("jobs", []))
		if not at:
			continue
		ins = _and([f"{n:g} {_nm(i)}" for i, n in job.get("in", [])])
		line = f"Smelted: {ins} for {job['out'][1]:g} {_nm(job['out'][0])}, in {_and([_a(a) for a in at], 'or')}"
		if job.get("carbon"):
			line += f", with {job['carbon']:g} Coal or Charcoal as carbon"
		if job.get("bellows"):
			line += " (its bellows worked, or its windmill turning)"
		for i, _n in job.get("in", []):
			smelt_in.setdefault(i, []).append(line + ".")
	smelt_fuel = set(smelting.get("fuel", []))
	dig_suffix = str(load("drops.json").get("shrub_work", {}).get("dig_suffix", "_bush"))   # a shrub dug up whole, planted again (ACT_PLANT_BUSH)
	shrubs = {e["name"]: (e.get("display") or e["name"]).lower() for e in _flora_entries() if e.get("kind") != "tree"}
	tinder_ids = {cooking.get("tinder")} | set(cooking.get("tinder_also", []))
	comfort_cfg = load("comfort.json")
	comfort_r = float(comfort_cfg.get("radius_m", 9.0))
	comfort_kinds = {k.get("id") for k in comfort_cfg.get("kinds", []) if isinstance(k, dict) and k.get("class") not in ("bed", "fire")}   # beds and fires have their own point, not furniture's (comfort.json points_note)
	comfort_lit = {k.get("id") for k in comfort_cfg.get("kinds", []) if isinstance(k, dict) and k.get("needs_lit")}
	infection = load("sickness.json").get("infection", {})
	sick_odds = infection.get("odds", {}) if infection.get("enabled") else {}   # server_items._raw_sickness: these roll a chance, the rest always
	unfit = {y for e in _flora_entries() if "poison" in e.get("uses", []) for y in e.get("yields", [])}   # server_items._unfit: never feed anyone
	raw_sick = cooking.get("raw_sick", {})
	def sick_h(key):   # cooking.json raw_sick: by_id, else the first by_suffix the id ends with
		if key in raw_sick.get("by_id", {}):
			return raw_sick["by_id"][key]
		return next((v for sfx, v in raw_sick.get("by_suffix", {}).items() if key.endswith(sfx)), 0)
	def kcal(key):   # vitals_rules.gd food_value: by_id, else the first by_suffix the id ends with; 0 = not food
		if key in food.get("by_id", {}):
			return food["by_id"][key]
		return next((v for sfx, v in food.get("by_suffix", {}).items() if key.endswith(sfx)), 0)
	groups = {k: v for k, v in load("wood_species.json").get("ingredient_groups", {}).items() if isinstance(v, list)}
	member_of = {}
	for g, members in groups.items():
		for m in members:
			member_of.setdefault(m, []).append(g)
	live = [r for r in recipes.values() if not r.get("retired") and not r.get("locked")]
	kept = {}
	for r in live:
		for k in r.get("keeps", []):
			kept.setdefault(k[0], []).append(r["name"])
	out = {}
	for key, it in items.items():
		if it.get("retired"):
			continue
		lines = []
		if kcal(key) > 0 and key not in unfit:
			sick = sick_h(key)
			raw = (f" Eaten raw, it can make you sick for {sick:g} game hours, a day or more later." if key in sick_odds else f" Eaten raw, it makes you sick for {sick:g} game hours.") if sick else ""
			lines.append(f"Eaten: {kcal(key):g} kcal when fresh.{raw}")
		if it.get("kill_to") and it.get("live_of"):
			lines.append(f"Placed: use it (E) to kill it for a {items.get(it['kill_to'], {}).get('name', it['kill_to']).lower()}, or set it down to let it go.")
		if it.get("carcass_of"):
			lines.append(f"Placed: lay it on the ground and work it with a knife, as a {it['carcass_of'].replace('_', ' ')} carcass.")
		if key.endswith(dig_suffix) and key[: -len(dig_suffix)] in shrubs:
			lines.append(f"Placed: plant it in the ground to grow {_a(shrubs[key[: -len(dig_suffix)]])} there.")
		lines += smelt_in.get(key, [])
		if key in smelt_fuel:
			lines.append("Smelted with: it fuels a smelter's hopper, and gives steel its carbon.")
		if key in tinder_ids:
			lines.append("Fire: it takes a spark and lights a fire.")
		elif key in fuel_ids or key + "s" in fuel_ids:
			lines.append("Fire: it burns as fuel.")
		if key in unfit:
			lines.append("Poisonous: not food; eaten, it tastes bitter and you spit it out.")
		cure = {} if key in unfit else vitals.get("medicines", {}).get(key, {})
		if cure.get("cure_h"):
			lines.append(f"Medicine: it takes away {cure['cure_h']:g} game hours of sickness.")
		if vitals.get("energy_aids", {}).get(key, {}).get("energy") and key not in unfit:
			lines.append(f"Medicine: it gives {vitals['energy_aids'][key]['energy']:g} energy at once.")
		if vitals.get("heal", {}).get(key) and key not in unfit:
			lines.append(f"Medicine: it heals {vitals['heal'][key]:g} health.")
		if key in shooters:
			lines.append(f"Ammunition: shot from {_and(sorted(set(n if n == 'a bow' else 'a ' + n.lower() for n in shooters[key])), 'or')}.")
		slot = it.get("slot")
		if slot and it.get("kind") in ("clothing", "gear"):
			line = f"Worn on the {SLOT_WORDS.get(slot, slot)}"
			guard = [m for m, v in (it.get("protect") or {}).items() if v > 0]
			if guard:
				line += f"; it protects against {_and(guard)} blows"
			if it.get("bag_slots"):
				line += f"; it holds {_things(it['bag_slots'], 'stack', 'stacks')} of {BAG_WORDS.get(str(it.get('bag_takes', 'any')), 'things')}"
			lines.append(line + ".")
		if it.get("kind") == "weapon" and it.get("tool_class") == "shield":
			lines.append("Shield: held in the off hand to block blows.")
		elif it.get("kind") == "weapon":
			what = str(it.get("weapon_class") or "weapon").replace("_", " ")
			if it.get("damage"):
				lines.append(f"Weapon: {_a(what)}, {it['damage']:g} {it.get('damage_mode', '')} damage.".replace("  ", " "))
			else:
				lines.append(f"Weapon: {_a(what)}.")
		tc = it.get("tool_class")
		if tc in TOOL_USE and it.get("kind") == "tool":
			lines.append(f"Tool: it {TOOL_USE[tc]}.")
		if tc == "chisel":
			tier = int(it.get("tier", 1))
			n = [b["name"] for b in blueprints.values() if not b.get("retired") and not b.get("removed") and 0 < int(b.get("chisel", 0)) <= tier]
			if n:
				lines.append(f"Tool: keep it on the hand bar to build {len(n)} pieces with the hammer, such as {_and(sorted(n)[:2])}.")
		names = kept.get(key, []) + sum((kept.get(g, []) for g in member_of.get(key, []) if g != key), [])
		if names:
			lines.append(f"Kept in your pack (not used up) to make {_some(names)}.")
		for st in structures.values():
			if not isinstance(st, dict) or key not in (st.get("item"), st.get("kit")):
				continue
			if st.get("station"):
				works = dict(st.get("also", {}), **{st["station"]: int(st.get("station_level", 1))})   # server_items: a station also works its "also" stations up to their levels
				makes = sorted({r["name"] for r in live if r.get("station") in works and int(r.get("station_level", 0)) <= int(works[r["station"]])})
				if makes:
					lines.append(f"Station: makes {_and(makes)}." if len(makes) <= 3 else f"Station: makes {len(makes)} things, such as {_and(makes[:3])}.")
			if st.get("vehicle") and st.get("max_kg"):
				what = " logs" if st.get("takes") == ["log"] else ""
				lines.append(f"Carries up to {st['max_kg']:g} kg{what} in {st.get('slots', 0)} slots.")
			elif int(st.get("slots", 0)) >= 2 and not st.get("station") and not st.get("fish_trap") and not st.get("sap_tap") and not st.get("water") and st.get("use") not in ("smelt", "tap"):   # one slot: a mount, a platter, a tap; a smelter's or a barrel's slots are its work
				kinds = [KIND_STORE_WORDS.get(k, k) for k in st.get("takes_kinds", [])]   # store_rules.gd takes: items.json kinds, then ids or groups
				takes = kinds + [_nm(t) for t in st.get("takes", [])]
				lines.append(f"Stores {st['slots']} stacks of {_and(takes, 'or')}." if 0 < len(takes) <= 3 else (f"Stores {st['slots']} stacks, only of some things, such as {_and(takes[:3])}." if takes else f"Stores {st['slots']} stacks of things."))
			if st.get("floor_grid") and not st.get("piece") and float(st.get("height_m", 0)) > 0:
				lines.append(f"Built: stairs (or steps) that climb {st['height_m']:g} m.")
			if st.get("bridge"):
				lines.append("Built: a bridge across water or a gap.")
			if st.get("foundation"):
				lines.append("Built: a foundation for a building, set on the ground.")
			elif st.get("piece_kind") in PIECE_WORDS:
				lines.append(f"Built: a {PIECE_WORDS[st['piece_kind']]} piece of a building.")
			if st.get("use") in USE_WORDS:
				lines.append(f"Placed: {USE_WORDS[st['use']]}.")
			if st.get("fish_trap"):
				lines.append(f"Placed: set in water at least {st.get('min_water_m', 0.3):g} m deep, it catches fish.")
			if st.get("use") == "smelt" and st.get("takes"):
				lines.append(f"Station: smelts ore into metal; put ore and its fuel in its {st.get('slots', 0)} slots.")
			if st.get("drying"):
				lines.append("Station: dries the meat, fish, fruit, mushrooms, herbs and hides put in its store.")
			water = st.get("water") if isinstance(st.get("water"), dict) else {}
			if water.get("role") == "tank" and water.get("litres_max"):
				lines.append(f"Built: holds up to {water['litres_max']:g} litres of water from {'rain, ' if float(water.get('rain_m2', 0)) > 0 else ''}a channel or a pipe.")
			elif water.get("role") == "conduit" and water.get("cap_lpm"):
				lines.append(f"Built: carries up to {water['cap_lpm']:g} litres of water a minute to the next piece.")
			elif water.get("role") == "source" and water.get("ground_water"):
				lines.append(f"Placed: draws clean ground water, up to {water.get('yield_l_day', 0):g} litres a game day.")
			if st.get("use") == "water_gate":
				lines.append("Placed: open or shut it with E to let water through.")
			if st.get("plot"):
				lines.append("Placed: plant a seed or a plant in its soil.")
			support = st.get("support") if isinstance(st.get("support"), dict) else {}
			if support.get("reach_m"):
				lines.append(f"Built: holds up the ground of a mine within {support['reach_m']:g} m; it wears out in {support.get('wear_game_days', 0):g} game days.")
			if st.get("shelter"):
				lines.append("Placed: a shelter; under its roof you are out of the weather.")
			if st.get("trophy") and st.get("takes"):
				lines.append(f"Placed: hang one {'trophy head' if st['takes'] == ['trophy_head'] else 'fish'} on it to show it.")
			if st.get("use") == "serve":
				lines.append("Placed: set it on a table and put a platter dish on it to serve.")
			if st.get("sap_tap"):
				trees = _and(st.get("on_tree", []), "or")
				lines.append(f"Placed: set on a {trees} trunk, it drips sap, most in spring; it holds up to {st.get('sap_max', 0):g} sap.")
			if st.get("comfort") and st.get("comfort") in comfort_kinds:
				lit = " while it is lit" if st.get("comfort") in comfort_lit else ""
				lines.append(f"Placed: furniture; inside a shelter it adds to your comfort within {comfort_r:g} m{lit}.")
			break
		if lines:
			out[key] = lines
	return out


def own_get(key, crops, fish, has_get):
	"""The how-to-get line for an item the recipes and the world lines do not cover, or "" (also used by tools/sync_text_sources.py)."""
	if key in OWN_GET:
		return OWN_GET[key]
	if key in crops:
		return "Grow it in a garden from its seed. Harvest it when it is ripe."
	if key in fish and not has_get:
		return "Catch it by fishing."
	if key in GROUND:
		return "Dig it with a shovel."
	if key.startswith("log_"):
		return "Cut down a tree of this kind with an axe."
	return ""


def fish_of(cooking):
	return {raw for raw, cooked in cooking["cooks_into"].items() if cooked.startswith("roast_fish")}


def _rows(items, enc, made, used, uses_note, crops, fish, tips, data={}):
	rows, seen = [], set()
	for key, it in sorted(items.items(), key=lambda kv: (len(kv[0]), kv[0])):   # a state of an item (a set trap) has a longer id
		if it.get("retired") or it.get("future") or it["name"] in seen or key in SKIP:
			continue
		e = enc.get(key, {})
		if not e.get("obtainable_now"):
			continue
		seen.add(it["name"])
		twins = [k for k, v in items.items() if v["name"] == it["name"] and not v.get("retired")]   # a kit and its placed piece share a name
		world = [h if h.endswith(".") else h + "." for h in e.get("how_to_get", [])
			if not MADE_LINE.match(h) and not re.match(r"(No longer|Not yet)", h)]   # made lines come from the data (made_and_used)
		if key in NO_TIP:   # no "where" for a rare thing: cut the place clause
			world = [re.sub(r", which lies [^.]*", "", h) for h in world]
		get = list(dict.fromkeys(sum((made.get(k, []) for k in twins), []) + world))
		own = own_get(key, crops, fish, bool(get))
		if own and own not in get:
			get.append(own)
		if not get:
			continue   # no way to get it is written yet; tools/wiki_howto.py lists them with --gaps
		use = []
		u = sorted(set(sum((used.get(k, []) for k in twins), [])) - {it["name"]})
		if u:
			more = f" and {len(u) - MAX_USES} more" if len(u) > MAX_USES else ""
			use.append("Used to make " + ", ".join(u[:MAX_USES]) + more + ".")
		note = re.sub(r"\s*\([^)]*\)", "", uses_note.get(key, ""))   # a bracket holds team notes (dates, file names)
		if note and not TEAM_TEXT.search(note):
			use.append(note)
		use += [d for d in data.get(key, []) if d not in use and key not in HELD_ELSEWHERE]   # what it does, from the data (DATA_LINE)
		rows.append({"key": key, "name": it["name"], "desc": it.get("description", ""), "get": get, "use": use, "tip": "" if key in NO_TIP else tips.get(key, "")})
	rows.sort(key=lambda r: r["name"].lower())
	return rows
