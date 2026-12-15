#!/usr/bin/env python3
# Builds the tester site's Game Wiki (Dave 5-6 Dec 2026: "a wiki type page for how things are going to be in the future. it should cover
# every topic in our game design"; "it should also have our bug fix history and implemented ideas history").
# Source: docs/wiki/<topic>.md, one short note per topic in player words, and the game data for the tables (items, food, animals).
# Every line of a note carries a tag: [now] in the live build, [next] in dev for the next build, [coming] decided but not built.
# Table spec "howto": the A-Z item list (tools/wiki_howto.py). Table spec: "items kind=a,b match=x,y ids=p,q skip=z drop=exact_id piece=yes|no cols=kcal,durability" (kind AND match, or any of ids), or "species".
# Undecided ideas stay out (Dave 6 Dec: show only what is decided). Table rows get their tag from the data (docs/wiki/live_items.json).
# Output: deploy/testersite/site/wiki/ (index.html, <topic>.html, search.json, files.txt, img/<topic>.png icon sheets); wiki.css and
# wiki.js there are written by hand. install.sh copies every file named in files.txt.
# Run after editing a note or the data:   python tools/make_wiki.py
#   --check    exit 1 if a page is out of date (images are not compared)
#   --release  at a release: the data's live items become live_items.json, live_build is set from the history data, [next] becomes [now]
# No link may leave the site (Dave 23 Nov 2026), and team words, file names and addresses are refused (see FORBIDDEN).
import html
import json
import wiki_howto
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NOTES = ROOT / "docs" / "wiki"
OUT = ROOT / "deploy" / "testersite" / "site" / "wiki"
ICONS = ROOT / "assets" / "ui" / "item_icons"
DATA = ROOT / "data"
HISTORY = ROOT / "deploy" / "testersite" / "history"   # build numbers for --release
CSS_V = "2026-12-15a"
CELL = 40          # icon size on the sheet, px
SHEET_COLS = 16

TAGS = {"now": "In game", "next": "Next build", "coming": "Coming"}
FORBIDDEN = [
	(r"https?://|www\.", "a link out of the site"),
	(r"github", "GitHub"),
	(r"\bPR\b|#\d", "a PR or issue number"),
	(r"\bR-[A-Z]+-", "a ruling key"),
	(r"\.(md|gd|json|py|tscn|ps1|sh)\b", "a file name"),
	(r"\b\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}\b|duckdns|\.(org|com|net|ca)\b", "an address"),
	(r"\b(claude|coordinator|lane [abc]|meshy|password)", "a team word"),
]
ICON_STRIP = ["_kit", "_doused", "_medium", "_large", "_roasted"]     # as the game borrows icons (inventory_look.gd icon_ids)
ICON_SEED_ENDS = ["_seed", "_seeds", "_cones", "_keys", "_pods", "_propagules"]
ICON_WOOD = {"log_": "log", "lumber_": "lumber", "beam_": "beam_oak"}
e = html.escape


def load_json(p):
	return json.loads(Path(p).read_text(encoding="utf-8"))


def slug(text):
	return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")


def refuse(where, text):
	for pat, what in FORBIDDEN:
		m = re.search(pat, text, re.I)
		if m:
			raise SystemExit(f"{where}: {what} is not allowed on the wiki ('{m.group(0)}')")


# ---------- notes ----------

def read_note(path):
	text = path.read_text(encoding="utf-8")
	refuse(path.name, text)
	m = re.match(r"---\n(.*?)\n---\n(.*)", text, re.S)
	if not m:
		raise SystemExit(f"{path.name}: needs a --- header ---")
	meta = {"tables": []}
	for line in m.group(1).splitlines():
		key, _, val = line.partition(":")
		key, val = key.strip(), val.strip()
		if key == "table":
			title, _, spec = val.partition("|")
			meta["tables"].append((title.strip(), spec.strip()))
		elif key:
			meta[key] = val
	for need in ("title", "group", "blurb"):
		if not meta.get(need):
			raise SystemExit(f"{path.name}: header has no '{need}'")
	meta["key"] = path.stem
	meta["body"] = m.group(2)
	return meta


def inline(text, where, topics):
	out = e(text)
	out = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", out)

	def link(m):
		label, target = m.group(1), m.group(2)
		if target == "history":
			return f'<a href="/history.html">{label}</a>'
		if target not in topics:
			raise SystemExit(f"{where}: link to unknown topic '{target}' (use a topic name or 'history')")
		return f'<a href="/wiki/{target}.html">{label}</a>'
	return re.sub(r"\[([^\]]+)\]\(([a-z0-9_-]+)\)", link, out)


def plain(text):
	return re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text).replace("**", "")


def parse_body(note, topics):
	"""Blocks: ('h', text, id), ('p', html), ('ul', [(tag, html, plain)])."""
	where = note["key"] + ".md"
	blocks, para, items = [], [], []

	def flush():
		if para:
			txt = " ".join(para)
			blocks.append(("p", inline(txt, where, topics), plain(txt)))
			para.clear()
		if items:
			blocks.append(("ul", list(items)))
			items.clear()
	for raw in note["body"].splitlines():
		line = raw.rstrip()
		if not line.strip():
			flush()
		elif line.startswith("## "):
			flush()
			blocks.append(("h", line[3:].strip(), slug(line[3:])))
		elif line.startswith("- "):
			if para:
				flush()
			m = re.match(r"- \[(now|next|coming)\] (.+)", line)
			if not m:
				raise SystemExit(f"{where}: every list line starts with [now], [next] or [coming]: {line[:60]}")
			items.append((m.group(1), inline(m.group(2), where, topics), plain(m.group(2))))
		elif line.startswith("  ") and items:
			tag, h, txt = items[-1]
			items[-1] = (tag, h + " " + inline(line.strip(), where, topics), txt + " " + plain(line.strip()))
		else:
			if items:
				flush()
			para.append(line.strip())
	flush()
	return blocks


# ---------- data ----------

class Data:
	def __init__(self):
		self.items = load_json(DATA / "items" / "items.json")["items"]
		self.species = load_json(DATA / "animals" / "animals.json")["species"]
		self.taming = load_json(DATA / "animals" / "taming.json")
		vit = load_json(DATA / "items" / "vitals.json")["food"]
		self.kcal_id, self.kcal_end = vit["by_id"], vit["by_suffix"]
		self.pieces = {v["item"] for v in load_json(DATA / "items" / "structures.json")["structures"].values()
			if isinstance(v, dict) and v.get("piece") and v.get("item")}
		live = load_json(NOTES / "live_items.json")
		self.live_items, self.live_species = set(live["items"]), set(live["species"])

	def item_tag(self, key, row):
		if row.get("future"):
			return "coming"
		return "now" if key in self.live_items else "next"

	def kcal(self, key):
		if key in self.kcal_id:
			return self.kcal_id[key]
		for end, v in self.kcal_end.items():
			if key.endswith(end):
				return v
		return None


def icon_for(key):
	ids = [key]
	base = key
	for end in ICON_STRIP:
		base = base[: -len(end)] if base.endswith(end) else base
	if base != key:
		ids.append(base)
	for start, v in ICON_WOOD.items():
		if base.startswith(start):
			ids.append(v)
	if any(key.endswith(end) for end in ICON_SEED_ENDS):
		ids.append("seeds")
	for i in ids:
		if (ICONS / (i + ".png")).exists():
			return ICONS / (i + ".png")
	return None


NO_BOWL = {"duck", "seabird", "wolf"}   # taming note: a flock on the water and a pack wolf never come to a bowl
NATURE = {"passive": "Shy", "defensive": "Defends itself", "neutral": "Ignores you", "aggressive": "Can attack", "friendly": "Friendly"}


def species_rows(data):
	rows = []
	never = data.taming.get("never", {})
	for key, s in data.species.items():
		if key in never:
			continue
		temper = s.get("temperament") or {}
		nature = ("Mostly " + NATURE[max(temper, key=temper.get)].lower()) if temper else "-"
		act = s.get("active") or {}
		best = max(("day", "dusk", "night"), key=lambda k: act.get(k, 0)) if act else ""
		when = {"day": "By day", "dusk": "Dusk and dawn", "night": "At night"}.get(best, "-")
		biomes = s.get("biomes") or {}
		lives = ", ".join(b.replace("_", " ").capitalize() for b in sorted(biomes, key=lambda b: -biomes[b])[:2]) or "-"
		tame = None if key in NO_BOWL else data.taming.get("kinds", {}).get(key)
		tame_txt = f'{tame["days"]} game day{"s" if tame["days"] != 1 else ""} of feeding' if tame and "days" in tame else "-"
		tag = "coming" if s.get("needs_model") else ("now" if key in data.live_species else "next")
		rows.append({"key": key, "name": s.get("name", key), "cells": [nature, when, lives, tame_txt], "tag": tag, "icon": None})
	rows.sort(key=lambda r: r["name"].lower())
	return ["Nature", "Most about", "Lives in", "Taming"], rows


def item_rows(data, spec, where):
	bad = [p for p in spec.split()[1:] if "=" not in p]
	if bad:
		raise SystemExit(f"{where}: table option without '=': {bad[0]}")
	opts = dict(p.split("=", 1) for p in spec.split()[1:])
	kinds = set(opts.get("kind", "").split(",")) - {""}
	ids = opts.get("ids", "").split(",") if opts.get("ids") else []
	match = opts.get("match", "").split(",") if opts.get("match") else []
	cols = opts.get("cols", "").split(",") if opts.get("cols") else []
	skip = opts.get("skip", "").split(",") if opts.get("skip") else []
	drop = set(opts.get("drop", "").split(",")) - {""}   # exact ids left out
	piece = opts.get("piece")   # yes: building pieces only, no: no building pieces (structures.json "piece")
	if piece not in (None, "yes", "no"):
		raise SystemExit(f"{where}: piece= is yes or no")
	for i in ids + sorted(drop):
		if i not in data.items:
			raise SystemExit(f"{where}: no item '{i}'")
	rows, names = [], set()
	for key, it in sorted(data.items.items(), key=lambda kv: (len(kv[0]), kv[0])):   # a state of an item (a set trap, a dark lantern) has a longer id
		if it.get("retired") or it["name"] in names:
			continue
		picked = bool(kinds or match) and (not kinds or it.get("kind") in kinds) and (not match or any(m in key for m in match))
		if not (picked or key in ids) or (key not in ids and any(k in key for k in skip)) or key in drop:
			continue
		if piece and (key in data.pieces) != (piece == "yes"):
			continue
		cells = []
		for c in cols:
			if c == "kcal":
				k = data.kcal(key)
				cells.append(f"{k:,}" if k else "-")
			elif c == "durability":
				d = it.get("durability")
				cells.append(f"{d:,}" if isinstance(d, (int, float)) else "-")
			else:
				raise SystemExit(f"{where}: unknown column '{c}'")
		names.add(it["name"])
		rows.append({"key": key, "name": it["name"], "desc": it.get("description", ""), "cells": cells,
			"tag": data.item_tag(key, it), "icon": icon_for(key)})
	rows.sort(key=lambda r: r["name"].lower())
	heads = {"kcal": "Calories", "durability": "Lasts"}
	return ["What it is"] + [heads[c] for c in cols], rows


def howto_rows(data):
	rows = wiki_howto.entries(lambda name: load_json(DATA / "items" / name), data.items)
	for r in rows:
		r["tag"] = "now" if r["key"] in data.live_items or r["key"] not in data.items else "next"   # plant yields are not in live_items
		r["icon"] = icon_for(r["key"])
	return rows


def render_howto(title, rows, sheet_pos, key):
	letters = sorted({r["name"][0].upper() for r in rows})
	out = [f'      <h2 id="{slug(title)}">{e(title)}</h2>\n',
		'      <nav class="toc az" aria-label="Letters">' + " ".join(f'<a href="#az-{c}">{c}</a>' for c in letters) + "</nav>\n"]
	last = ""
	for r in rows:
		c = r["name"][0].upper()
		if c != last:
			if last:
				out.append("      </dl>\n")
			out.append(f'      <h3 id="az-{c}">{c}</h3>\n      <dl class="howto">\n')
			last = c
		pos = sheet_pos.get(r["key"]) if r.get("icon") else None
		pic = (f'<span class="ic" style="background-image:url(/wiki/img/{key}.png);background-position:-{pos[0]}px -{pos[1]}px"></span>'
			if pos else '<span class="ic none"></span>')
		out.append(f'        <dt id="i-{e(r["key"])}">{pic}{e(r["name"])} {tag_html(r["tag"])}</dt>\n        <dd>')
		if r["desc"]:
			out.append(f'<p>{e(r["desc"])}</p>')
		out.append("<p><b>How to get it:</b></p><ul>" + "".join(f"<li>{e(g)}</li>" for g in r["get"]) + "</ul>")
		if r["use"]:
			out.append("<p><b>What it is for:</b> " + e(" ".join(r["use"])) + "</p>")
		if r["tip"]:
			out.append(f'<p><b>Tip:</b> {e(r["tip"])}</p>')
		out.append("</dd>\n")
	out.append("      </dl>\n")
	return "".join(out)


# ---------- pages ----------

def head(title):
	return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{e(title)}</title>
<link rel="stylesheet" href="/css/dynasty.css?v=2026-12-05a">
<link rel="stylesheet" href="/wiki/wiki.css?v={CSS_V}">
<script src="/wiki/wiki.js?v={CSS_V}" defer></script>
</head>
<body>
  <div class="who"></div>
  <div class="hero short"><img src="/art/main.jpg" alt="" width="1672" height="941"></div>
  <div class="wiki">
"""


FOOT = """      <footer><span class="mark">Dynasty &middot; A Life Well Lived</span>Thank you for testing.</footer>
    </main>
  </div>
</body>
</html>
"""


def menu(groups, notes, here):
	out = ['    <nav class="side" aria-label="Game Wiki">\n',
		'      <form class="search" role="search" onsubmit="return false"><input type="search" id="wiki-q" placeholder="Search the wiki" '
		'aria-label="Search the wiki" autocomplete="off"><ol id="wiki-hits" hidden></ol></form>\n',
		'      <details class="menu"><summary>All topics</summary>\n',
		f'      <a class="home{" here" if here == "index" else ""}" href="/wiki/">Game Wiki home</a>\n']
	for g in groups:
		mine = [n for n in notes if n["group"] == g["key"]]
		if not mine:
			continue
		out.append(f'      <h2>{e(g["name"])}</h2>\n      <ul>\n')
		for n in mine:
			cls = ' class="here"' if n["key"] == here else ""
			out.append(f'        <li><a{cls} href="/wiki/{n["key"]}.html">{e(n["title"])}</a></li>\n')
		out.append("      </ul>\n")
	out.append('      <h2>Changes</h2>\n      <ul>\n        <li><a href="/history.html">Version History - Bug Fixes/Implemented Ideas</a></li>\n'
		'      </ul>\n      <a class="front" href="/">&larr; Front page</a>\n      </details>\n    </nav>\n')
	return "".join(out)


LEGEND = ('      <p class="tagkey"><span class="tag now">In game</span> on the live server now '
	'<span class="tag next">Next build</span> done, in the next build '
	'<span class="tag coming">Coming</span> decided, not built yet</p>\n')


def tag_html(t):
	return f'<span class="tag {t}">{TAGS[t]}</span>'


def render_table(title, heads, rows, sheet_pos, key):
	out = [f'      <h2 id="{slug(title)}">{e(title)}</h2>\n',
		f'      <div class="scroll"><table class="wt">\n        <thead><tr><th scope="col">Name</th>'
		+ "".join(f'<th scope="col">{e(h)}</th>' for h in heads) + '<th scope="col">Status</th></tr></thead>\n        <tbody>\n']
	for r in rows:
		pos = sheet_pos.get(r["key"]) if r.get("icon") else None
		pic = (f'<span class="ic" style="background-image:url(/wiki/img/{key}.png);background-position:-{pos[0]}px -{pos[1]}px"></span>'
			if pos else '<span class="ic none"></span>' if "desc" in r else "")
		desc = f'<td>{e(r["desc"])}</td>' if "desc" in r else ""
		cells = "".join(f"<td>{e(c)}</td>" for c in r["cells"])
		out.append(f'          <tr id="i-{e(r["key"])}"><td class="nm">{pic}{e(r["name"])}</td>{desc}{cells}<td>{tag_html(r["tag"])}</td></tr>\n')
	out.append("        </tbody>\n      </table></div>\n")
	if heads[1:] if heads and heads[0] == "What it is" else heads:
		out.append('      <p class="note">The figures are the current working numbers and may change with play-testing.</p>\n')
	return "".join(out)


def build(notes, groups, data):
	"""Returns {relative path: text}, {topic: [(item key, icon path)]} for the icon sheets, and the search entries."""
	pages, sheets, search = {}, {}, []
	topics = {n["key"] for n in notes} | {"history"}
	gname = {g["key"]: g["name"] for g in groups}
	for n in notes:
		if n["group"] not in gname:
			raise SystemExit(f'{n["key"]}.md: unknown group {n["group"]}')
		blocks = parse_body(n, topics)
		tables, icons = [], []
		for title, spec in n["tables"]:
			kind = spec.split()[0] if spec else ""
			if kind == "items":
				heads, rows = item_rows(data, spec, n["key"] + ".md")
			elif kind == "species":
				heads, rows = species_rows(data)
			elif kind == "howto":
				heads, rows = None, howto_rows(data)
			else:
				raise SystemExit(f'{n["key"]}.md: unknown table "{spec}"')
			tables.append((title, heads, rows))
			icons += [(r["key"], r["icon"]) for r in rows if r.get("icon") and r["key"] not in dict(icons)]
		slugs = [b[2] for b in blocks if b[0] == "h"] + [slug(t) for t, _, _ in tables]
		if len(slugs) != len(set(slugs)):
			raise SystemExit(f'{n["key"]}.md: two headings or tables share a name')
		pos = {k: ((i % SHEET_COLS) * CELL, (i // SHEET_COLS) * CELL) for i, (k, _) in enumerate(icons)}
		sheets[n["key"]] = icons
		url = f'/wiki/{n["key"]}.html'
		heads_list = [b for b in blocks if b[0] == "h"] + [(None, t, slug(t)) for t, _, _ in tables]
		p = [head(n["title"] + " - Game Wiki"), menu(groups, notes, n["key"]), '    <main class="wiki-main">\n      <section class="panel">\n',
			f'      <p class="crumbs"><a href="/wiki/">Game Wiki</a> &rsaquo; {e(gname[n["group"]])}</p>\n',
			f'      <h1>{e(n["title"])}</h1>\n      <p class="blurb">{e(n["blurb"])}</p>\n', LEGEND]
		if len(heads_list) > 2:
			p.append('      <nav class="toc" aria-label="On this page"><b>On this page:</b> '
				+ " &middot; ".join(f'<a href="#{h[2]}">{e(h[1])}</a>' for h in heads_list) + "</nav>\n")
		section = n["title"]
		search.append({"t": n["title"], "u": url, "x": n["blurb"]})
		for b in blocks:
			if b[0] == "h":
				section = b[1]
				p.append(f'      <h2 id="{b[2]}">{e(b[1])}</h2>\n')
			elif b[0] == "p":
				p.append(f"      <p>{b[1]}</p>\n")
				search.append({"t": n["title"], "s": section, "u": url, "x": b[2]})
			else:
				p.append('      <ul class="facts">\n')
				for tag, h, plain in b[1]:
					p.append(f"        <li>{tag_html(tag)} {h}</li>\n")
					search.append({"t": n["title"], "s": section, "u": url + (f"#{slug(section)}" if section != n["title"] else ""), "x": plain, "g": tag})
				p.append("      </ul>\n")
		for title, heads, rows in tables:
			if heads is None:
				p.append(render_howto(title, rows, pos, n["key"]))
				for r in rows:
					search.append({"t": n["title"], "u": f'{url}#i-{r["key"]}', "x": r["name"] + " - " + " ".join(r["get"]), "g": r["tag"]})
				continue
			p.append(render_table(title, heads, rows, pos, n["key"]))
			for r in rows:
				search.append({"t": n["title"], "s": title, "u": f'{url}#i-{r["key"]}', "x": r["name"] + (" - " + r["desc"] if r.get("desc") else ""), "g": r["tag"]})
		p.append("      </section>\n")
		p.append(FOOT)
		pages[f'{n["key"]}.html'] = "".join(p)
	pages["index.html"] = home(notes, groups)
	search.sort(key=lambda s: (s["t"], s.get("s", ""), s["x"]))
	pages["search.json"] = json.dumps(search, ensure_ascii=False, separators=(",", ":")) + "\n"
	for name, text in pages.items():   # the data's names and descriptions too, not only the notes
		refuse("wiki/" + name, re.sub(r'(href|src)="/[^"]*"|url\(/[^)]*\)', "", text))
	img = [f"img/{k}.png" for k, v in sorted(sheets.items()) if v]
	pages["files.txt"] = "\n".join(sorted(list(pages) + ["wiki.css", "wiki.js"] + img)) + "\n"
	return pages, sheets


def home(notes, groups):
	p = [head("Game Wiki"), menu(groups, notes, "index"), '    <main class="wiki-main">\n      <section class="panel">\n',
		'      <h1>Game Wiki</h1>\n',
		'      <p class="blurb">How Dynasty: A Life Well Lived works, and how it is going to be. Each page covers one part of the game; '
		'every line says whether it is in the game now, in the next build, or decided and still to come.</p>\n',
		'      <blockquote>&ldquo;The goal is to create a working fantasy society simulator that allows people to explore and interact in a '
		'fantasy world. Then to fill that fantasy world with fantasy like adventures.&rdquo; <cite>Dave, Game Director</cite></blockquote>\n',
		LEGEND, '      <div class="cards">\n']
	for g in groups:
		mine = [n for n in notes if n["group"] == g["key"]]
		links = "".join(f'<li><a href="/wiki/{n["key"]}.html">{e(n["title"])}</a> <span>{e(n["blurb"])}</span></li>' for n in mine)
		body = f"<ul>{links}</ul>" if mine else '<p class="soon">Pages being written.</p>'
		p.append(f'        <div class="card"><h2>{e(g["name"])}</h2><p class="gb">{e(g["blurb"])}</p>{body}</div>\n')
	p.append('        <div class="card hist"><h2>Changes</h2><p class="gb">Every build&rsquo;s bug fixes and the ideas put in.</p>'
		'<p><a href="/history.html">Version History - Bug Fixes/Implemented Ideas</a></p></div>\n')
	p.append("      </div>\n      </section>\n")
	p.append(FOOT)
	return "".join(p)


def write_sheets(sheets):
	try:
		from PIL import Image
	except ImportError:
		print("Pillow is not installed: the item pictures were not redrawn (pip install pillow)")
		return
	(OUT / "img").mkdir(parents=True, exist_ok=True)
	for key, icons in sheets.items():
		if not icons:
			continue
		rows = (len(icons) + SHEET_COLS - 1) // SHEET_COLS
		sheet = Image.new("RGBA", (SHEET_COLS * CELL, rows * CELL), (0, 0, 0, 0))
		for i, (_, path) in enumerate(icons):
			im = Image.open(path).convert("RGBA").resize((CELL, CELL), Image.LANCZOS)
			sheet.paste(im, ((i % SHEET_COLS) * CELL, (i // SHEET_COLS) * CELL))
		sheet.save(OUT / "img" / f"{key}.png", optimize=True)


def release():
	cfg_path = NOTES / "wiki.json"
	cfg = load_json(cfg_path)
	builds = [int(f.stem) for f in HISTORY.glob("*.json") if f.stem.isdigit()]
	cfg["live_build"] = max(builds)
	cfg_path.write_text(json.dumps(cfg, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
	items = load_json(DATA / "items" / "items.json")["items"]
	species = load_json(DATA / "animals" / "animals.json")["species"]
	live = load_json(NOTES / "live_items.json")
	live["items"] = sorted(k for k, v in items.items() if not v.get("retired") and not v.get("future"))
	live["species"] = sorted(k for k, v in species.items() if not v.get("needs_model"))
	(NOTES / "live_items.json").write_text(json.dumps(live, indent=0, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
	for f in NOTES.glob("*.md"):
		t = f.read_text(encoding="utf-8")
		f.write_text(t.replace("- [next] ", "- [now] "), encoding="utf-8", newline="\n")
	print(f"live build set to {cfg['live_build']}; [next] lines are now [now]")


def main():
	if "--release" in sys.argv[1:]:
		release()
	cfg = load_json(NOTES / "wiki.json")
	order = {g["key"]: i for i, g in enumerate(cfg["groups"])}
	notes = sorted((read_note(f) for f in NOTES.glob("*.md")), key=lambda n: (order.get(n["group"], 99), int(n.get("order", 50)), n["title"]))
	pages, sheets = build(notes, cfg["groups"], Data())
	if "--check" in sys.argv[1:]:
		stale = [name for name, text in pages.items() if not (OUT / name).exists() or (OUT / name).read_text(encoding="utf-8") != text]
		stale += [name for name in ("wiki.css", "wiki.js") if not (OUT / name).exists()]
		if stale:
			print("Game Wiki is out of date (" + ", ".join(stale) + "): run python tools/make_wiki.py")
			return 1
		print("Game Wiki is up to date")
		return 0
	OUT.mkdir(parents=True, exist_ok=True)
	keep = set(pages) | {"wiki.css", "wiki.js"}
	for old in OUT.glob("*.html"):
		if old.name not in keep:
			old.unlink()
	for old in (OUT / "img").glob("*.png") if (OUT / "img").exists() else []:
		if not sheets.get(old.stem):
			old.unlink()
	for name, text in pages.items():
		(OUT / name).write_text(text, encoding="utf-8", newline="\n")
	write_sheets(sheets)
	print(f"wrote {len(pages)} files in {OUT.relative_to(ROOT)}")
	return 0


if __name__ == "__main__":
	sys.exit(main())
