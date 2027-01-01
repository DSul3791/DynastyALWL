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
	fish = {raw for raw, cooked in cooking["cooks_into"].items() if cooked.startswith("roast_fish")}
	return _rows(items, enc, made, used, uses_note, crops, fish, tips)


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


def _rows(items, enc, made, used, uses_note, crops, fish, tips):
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
		if key in OWN_GET:
			get.append(OWN_GET[key])
		elif key in crops:
			get.append("Grow it in a garden from its seed. Harvest it when it is ripe.")
		elif key in fish and not get:
			get.append("Catch it by fishing.")
		elif key in GROUND:
			get.append("Dig it with a shovel.")
		elif key.startswith("log_"):
			get.append("Cut down a tree of this kind with an axe.")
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
		rows.append({"key": key, "name": it["name"], "desc": it.get("description", ""), "get": get, "use": use, "tip": "" if key in NO_TIP else tips.get(key, "")})
	rows.sort(key=lambda r: r["name"].lower())
	return rows
