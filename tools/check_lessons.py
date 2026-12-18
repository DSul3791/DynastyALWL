#!/usr/bin/env python3
"""Lessons check: blocks the known mistakes listed in docs/ai-team/LESSONS.md (Dave 18 Dec 2026, R-TEAM-LESSONS:
"I wanted to block the mistake from being made before it even gets to merge").
    python3 -I tools/check_lessons.py        (from the repo root; exit 0 = clear, exit 1 = FAIL lines printed)
Runs in tools/merge_check.py (GitHub PR checks and the dev gate) and in the Claude Code push hook (tools/hooks/lessons_block.sh).
No Godot, a few seconds. Each check names its lesson (L1, L2...) as LESSONS.md lists it. A new lesson with a cheap check adds it here.
"""
import json, os, pathlib, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
fails = []


def fail(lesson, msg):
    fails.append("FAIL %s: %s" % (lesson, msg))


# L1. a GDScript name clash or a name defined twice (Godot will not load the file): #2302, #2389
parse = subprocess.run([sys.executable, "-I", str(ROOT / "tools" / "parse_scan.py")], cwd=ROOT, capture_output=True, text=True)
if parse.returncode != 0:
    fail("L1", "tools/parse_scan.py finds a GDScript name problem:\n" + parse.stdout.strip()[-1500:])


# L2. next_number not raised, or a number used twice, in blueprints.json, recipes.json or gathered.json (merge_check 3 checks items.json):
# #2426, #2542, #2543, #2579. gathered.json shares items.json's numbers (validate_items), so its next_number is above both.
def numbers(rel):
    out = []

    def walk(x):
        if isinstance(x, dict):
            if isinstance(x.get("number"), int):
                out.append((x["number"], x.get("name", "?")))
            for v in x.values():
                walk(v)
        elif isinstance(x, list):
            for v in x:
                walk(v)

    table = json.load(open(ROOT / rel, encoding="utf-8"))
    walk(table)
    return table, out


tables = [("data/items/blueprints.json", False), ("data/items/recipes.json", False),
          ("data/items/gathered.json", True)]
item_nums = [n for n, _ in numbers("data/items/items.json")[1]] if (ROOT / "data/items/items.json").is_file() else []
for rel, shared in tables:
    if not (ROOT / rel).is_file():
        continue
    try:
        table, nums = numbers(rel)
    except ValueError as e:
        fail("L2", "%s does not parse (%s)" % (rel, str(e)[:80]))
        continue
    if not shared:
        seen = {}
        for n, name in nums:
            if n in seen:
                fail("L2", "%s: number %d used twice (%s and %s)" % (rel, n, seen[n], name))
            seen[n] = name
    top = max([n for n, _ in nums] + (item_nums if shared else []) + [0])
    nxt = table.get("next_number")
    if isinstance(nxt, int) and top > 0 and nxt <= top:
        fail("L2", "%s next_number is %s but the highest number is %d (set it to %d)" % (rel, nxt, top, top + 1))

if fails:
    print("\n".join(fails))
    print("check_lessons: %d known mistake(s); see docs/ai-team/LESSONS.md" % len(fails))
    sys.exit(1)
print("check_lessons: clear")
