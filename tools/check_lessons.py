#!/usr/bin/env python3
"""Lessons check: blocks the known mistakes listed in docs/ai-team/LESSONS.md (Dave 18 Dec 2026, R-TEAM-LESSONS:
"I wanted to block the mistake from being made before it even gets to merge").
    python3 -I tools/check_lessons.py        (from the repo root; exit 0 = clear, exit 1 = FAIL lines printed)
Runs in tools/merge_check.py (GitHub PR checks and the dev gate) and in the Claude Code push hook (tools/hooks/lessons_block.sh).
No Godot, a few seconds. Each check names its lesson (L1, L2...) as LESSONS.md lists it. A new lesson with a cheap check adds it here.
"""
import json, os, pathlib, re, subprocess, sys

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

# L3. a local name (var, const, for) that shadows a built-in function or an Object method: Godot adds a warning (SHADOWED_GLOBAL_IDENTIFIER and
# like it) and the count goes over the baseline. Seen in 10 PRs in the week to 23 Dec 2026 (tr, ease, tan, round, snapped...). Counted per file
# and name against tools/lessons_shadow_baseline.json: a count may fall, never rise. Only var, const and for names (not parameters).
SHADOW_NAMES = set("""abs absf absi acos acosh angle_difference asin asinh atan atan2 atanh bezier_derivative bezier_interpolate bytes_to_var ceil ceilf ceili clamp clampf clampi cos cosh cubic_interpolate db_to_linear deg_to_rad ease error_string exp floor floorf floori fmod fposmod hash instance_from_id inverse_lerp is_equal_approx is_finite is_inf is_instance_valid is_nan is_same is_zero_approx lerp lerp_angle lerpf linear_to_db log max maxf maxi min minf mini move_toward nearest_po2 pingpong posmod pow print randf randi range remap rotate_toward round roundf roundi seed sign signf signi sin sinh smoothstep snapped sqrt step_decimals str tan tanh type_convert typeof weakref wrap wrapf wrapi char len load print_debug convert""".split()) | {"tr", "tr_n", "get", "set", "call", "emit_signal", "connect", "notification"}
shadow_pat = re.compile(r"^\s+(?:var|const)\s+([A-Za-z_]\w*)|^\s+for\s+([A-Za-z_]\w*)\s*(?::\s*[\w.\[\], ]+?)?\s+in\b")


def shadow_counts(lines):
    counts = {}
    for line in lines:
        m = shadow_pat.match(line)
        if m and (m.group(1) or m.group(2)) in SHADOW_NAMES:
            n = m.group(1) or m.group(2)
            counts[n] = counts.get(n, 0) + 1
    return counts


# self-test (the check must fail when it breaks): var, typed for, plain for, a comment, a top-level member, a non-built-in name
_t = shadow_counts(["\tvar ease: float = 1.0", "\tfor sign: int in range(3):", "\t\tfor tr in rows:", "\t# var round = 2", "var tan := 1", "\tvar easy := 1"])
if _t != {"ease": 1, "sign": 1, "tr": 1}:
    fail("L3", "the shadow-name self-test is broken: %s" % _t)
shadow_base = json.load(open(ROOT / "tools" / "lessons_shadow_baseline.json", encoding="utf-8"))["files"]
for top in ("src", "scenes"):
    for gd in sorted((ROOT / top).rglob("*.gd")):
        counts = shadow_counts(gd.read_text(encoding="utf-8", errors="ignore").splitlines())
        rel = gd.relative_to(ROOT).as_posix()
        for n, c in counts.items():
            if c > shadow_base.get(rel, {}).get(n, 0):
                fail("L3", "%s: a local named \"%s\" shadows a built-in (Godot warns); rename it" % (rel, n))


# L4. a new server-only script not listed in the export filter (the client pack would carry it, export_check red on the base): #2857 after
# #2848, #2889 after #2877, and two more in the week to 23 Dec 2026. export_check ran only in the CI merge-check; now also before the push.
exp = subprocess.run([sys.executable, "-I", str(ROOT / "tools" / "export_check.py")], cwd=ROOT, capture_output=True, text=True)
if exp.returncode != 0:
    fail("L4", "tools/export_check.py fails (a server-only script: fix with python3 tools/export_check.py --write):\n" + exp.stdout.strip()[-1500:] + exp.stderr.strip()[-300:])


# L5. a release run off the deploy checklist (Dave 23 Dec 2026: "add a rule ... that forces the ai to follow it whenever we deploy"). Build 15208:
# the box used -Ground Prebuild (needs a console Godot Dave's PC lacks) and the release clone was never imported. Keep the rule wired in.
if not (ROOT / "docs" / "DEPLOY_CHECKLIST.md").is_file():
    fail("L5", "docs/DEPLOY_CHECKLIST.md is missing (every release follows it)")
for rel in ("CLAUDE.md", "docs/ai-team/MAIN_GATE.md"):
    if "DEPLOY_CHECKLIST.md" not in (ROOT / rel).read_text(encoding="utf-8"):
        fail("L5", "%s no longer names DEPLOY_CHECKLIST.md (the rule that every release follows it)" % rel)
dep = ROOT / "tools" / "deploy_release.ps1"
if dep.is_file() and not re.search(r'\[string\]\$Ground\s*=\s*"Use"', dep.read_text(encoding="utf-8-sig")):
    fail("L5", "tools/deploy_release.ps1: -Ground default must stay \"Use\" (the ground pack is built by Lane A before the box)")


if fails:
    print("\n".join(fails))
    print("check_lessons: %d known mistake(s); see docs/ai-team/LESSONS.md" % len(fails))
    sys.exit(1)
print("check_lessons: clear")
