#!/usr/bin/env python3
# Writes the tester site's Version History page (Dave 4 Dec 2026): one section per build, newest first, with a table of bug fixes
# ("- Fix:") and a table of ideas put in ("- How:"), each row credited to the site login that reported it first ("*Dev" for our own).
# Data: deploy/testersite/history/<build>.json, one file per build: {"build", "date", "note"?, "new_features": ["line", ...]?, "fixes": [{by, what, how}],
# "ideas": [...]}. new_features (Dave 11 Dec 2026): one short line per new thing to try ("Tool deconstruction: right-click a tool to recycle it."), no bug
# fixes; the inner voice says them on each character's first join on that build (server_items.gd _features_due). Every release fills it.
# The build not out yet is next.json with "build": "next" (shown first as "Next build"); at release rename it to <build>.json and set the number.
# Run after adding or editing a build's file:  python tools/make_history_page.py   (--check: exit 1 if any of the three outputs is out of date)
import html
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "deploy" / "testersite" / "history"
PAGE = ROOT / "deploy" / "testersite" / "site" / "history.html"
# The same list for the game's after-update window (scenes/update/update.gd; Dave 11 Dec 2026): released builds only, newest first.
JSON_OUT = ROOT / "deploy" / "testersite" / "site" / "history.json"
# The whole list, "next" too, inside the game (Dave 11 Dec 2026): the inner voice's new features and Esc > Settings > Features list / Bug Fixes.
GAME_OUT = ROOT / "data" / "update_history.json"
KEYS = ("build", "date", "note", "new_features", "fixes", "ideas")

HEAD = """<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Version History</title>
<!-- Made by tools/make_history_page.py from deploy/testersite/history/*.json; edit those, not this page. -->
<link rel="stylesheet" href="/css/dynasty.css?v=2026-12-15a">
<script src="/js/tester.js?v=2026-12-09a" defer></script>
<style>
.hist { width: 100%; border-collapse: collapse; margin: 0 0 18px; }
.hist th { text-align: left; font: 700 0.8rem/1.2 "Cinzel", Georgia, serif; letter-spacing: 0.08em; color: var(--muted); padding: 6px 10px; }
.hist td { vertical-align: top; padding: 8px 10px; border-top: 1px solid var(--line); font-size: 1.02rem; }
.hist td.by { width: 1%; white-space: nowrap; font-weight: 600; color: var(--ink); }
.hist b { color: var(--red); }
.build-date { font-weight: 400; color: var(--muted); }
@media (max-width: 560px) { .hist td.by { font-size: 0.85rem; } .hist td { padding: 7px 5px; font-size: 0.98rem; } }
</style>
</head>
<body>
  <!-- Top bar (Dave 15 Dec 2026): the Dynasty crest on the left goes to the front page; the login name on the right opens your account. -->
  <header class="topbar"><a class="brand" href="/"><img src="/art/crest.png" alt="" width="22" height="24"><span>Dynasty</span></a><div class="who"></div></header>
  <div class="hero short"><img src="/art/main.jpg" alt="" width="1672" height="941"></div>
  <main class="form-page">
    <section class="panel">
      <a class="back" href="/">&larr; Front page</a>
      <h1>Version History</h1>
      <p class="note">Every build's bug fixes and the ideas we put in, newest first. The name is whoever reported it first; *Dev is the team.</p>
    </section>
"""

FOOT = """    <footer><span class="mark">Dynasty &middot; A Life Well Lived</span>Thank you for testing.</footer>
  </main>
</body>
</html>
"""


def load():
	builds = []
	for f in sorted(DATA.glob("*.json")):
		d = json.loads(f.read_text(encoding="utf-8"))
		if f.stem != str(d.get("build")) or (f.stem != "next" and not f.stem.isdigit()):
			raise SystemExit(f"{f.name}: file name must be the build number ({d.get('build')})")
		feats = d.get("new_features", [])
		if not isinstance(feats, list) or not all(isinstance(t, str) and t.strip() and len(t) <= 120 for t in feats):
			raise SystemExit(f"{f.name}: new_features must be a list of short lines (120 characters at most)")
		for kind in ("fixes", "ideas"):
			for row in d.get(kind, []):
				for key in ("by", "what", "how"):
					if not str(row.get(key, "")).strip():
						raise SystemExit(f"{f.name}: a {kind} row has no '{key}'")
		builds.append(d)
	return sorted(builds, key=lambda d: 10**9 if d["build"] == "next" else d["build"], reverse=True)


def table(rows, label, head, word):
	if not rows:
		return ""
	e = html.escape
	out = [f'      <table class="hist">\n        <caption class="sr">{label}</caption>\n'
		f'        <thead><tr><th scope="col">Name</th><th scope="col">{head}</th></tr></thead>\n        <tbody>\n']
	for r in rows:
		out.append(f'          <tr><td class="by">{e(r["by"])}</td><td>{e(r["what"])} <b>- {word}:</b> {e(r["how"])}</td></tr>\n')
	out.append("        </tbody>\n      </table>\n")
	return "".join(out)


def render():
	parts = [HEAD]
	for d in load():
		e = html.escape
		parts.append(f'    <section class="panel" id="build-{d["build"]}">\n'
			f'      <h1>{"Next build" if d["build"] == "next" else "Build " + str(d["build"])} <small class="build-date">{e(d.get("date", ""))}</small></h1>\n')
		if d.get("note"):
			parts.append(f'      <p class="note">{e(d["note"])}</p>\n')
		if d.get("new_features"):
			parts.append('      <h2>New features to try</h2>\n      <ul>\n' + "".join(f"        <li>{e(t)}</li>\n" for t in d["new_features"]) + "      </ul>\n")
		parts.append('      <h2>Updates and bug fixes</h2>\n')
		parts.append(table(d.get("fixes", []), "Updates and bug fixes", "Bug - Fix", "Fix") or '      <p class="note">None in this build.</p>\n')
		parts.append('      <h2>Wishes and ideas put in</h2>\n')
		parts.append(table(d.get("ideas", []), "Wishes and ideas put in", "Idea - How", "How") or '      <p class="note">None in this build.</p>\n')
		parts.append("    </section>\n")
	parts.append(FOOT)
	return "".join(parts)


def render_json(with_next=False):
	rows = [{k: d[k] for k in KEYS if k in d} for d in load() if with_next or d["build"] != "next"]
	return json.dumps({"builds": rows}, ensure_ascii=False, indent=1) + "\n"


def main():
	outs = ((PAGE, render()), (JSON_OUT, render_json()), (GAME_OUT, render_json(True)))
	if "--check" in sys.argv[1:]:
		stale = [f.name for f, text in outs if not f.exists() or f.read_text(encoding="utf-8") != text]
		if stale:
			print(", ".join(stale) + " out of date: run python tools/make_history_page.py")
			return 1
		print("history.html, history.json and update_history.json are up to date")
		return 0
	for f, text in outs:
		f.write_text(text, encoding="utf-8", newline="\n")
		print(f"wrote {f.relative_to(ROOT)}")
	return 0


if __name__ == "__main__":
	sys.exit(main())
