#!/usr/bin/env python3
"""Live proof of the town wagon chain (#2761, TOWN_WORK_SYSTEM.md stage 8 part 2) from a server store's town.json.

A lane run from a new world never reaches the sawmill tier in a lane-sized run. So the proof starts from a kept store
whose town already has its sawmill (a seed), runs the server on it, and reads the store after the run.

Steps (Lane A, from C:\\DynastyLane only):
  1. Copy a kept store whose town has the sawmill to a new run folder.
  2. python tools/town_wagon_check.py --unhold <run store>   (a "held" order from an old watch patch becomes "open")
  3. Run the server on that store with the usual fast clock. Hold no orders.
  4. python tools/town_wagon_check.py <run store>   (exit 0: every link of the chain happened)

The chain, in order: sawmill built, wagon planned, wagon site laid, wagon built, horse bought, carter hired, wagon order,
at least one load to the yard. The first missing link is the fault to find. The town log lines about the wagon follow.
Run: python3 tools/town_wagon_check.py [--unhold] [--town <id>] <store dir or town.json>"""
import json, pathlib, shutil, sys

WORDS = ("wagon", "horse", "carter")


def _path(arg: str) -> pathlib.Path:
    p = pathlib.Path(arg)
    return p / "town.json" if p.is_dir() else p


def unhold(path: pathlib.Path) -> int:
    data = json.loads(path.read_text(encoding="utf-8"))
    n = 0
    for t in data.get("towns", []):
        for job in t.get("jobs", []):
            if job.get("state") == "held":
                job["state"] = "open"
                n += 1
    if n:
        shutil.copyfile(path, path.with_name(path.name + ".before_unhold"))
        path.write_text(json.dumps(data, indent="\t"), encoding="utf-8")
    print(f"unhold: {n} held orders set to open in {path}")
    return 0


def links(t: dict, staff: dict) -> list:
    works = t.get("works", [])
    wagon = t.get("wagon", {})
    jobs = t.get("jobs", [])
    build = [j for j in jobs if j.get("kind") == "build" and j.get("works") == "wagon"]
    carters = [s for s in staff.values() if s.get("town") == t.get("id") and s.get("role") == "carter"]
    return [
        ("sawmill built", "sawmill" in works, f"works {works}"),
        ("wagon planned", bool(wagon), f"wagon {wagon}"),
        ("wagon site laid", wagon.get("state", "site") not in ("site", "placing"),
         f"state {wagon.get('state')}, retry_day {wagon.get('retry_day')}"),
        ("wagon built", "wagon" in works,
         "build order " + ("; ".join(f"{j.get('id')} state {j.get('state')} stock {j.get('stock')} workers {j.get('workers')}" for j in build) or "none")),
        ("horse bought", int(t.get("horses", 0)) > 0, f"horses {t.get('horses', 0)}, funds {t.get('funds_copper')}"),
        ("carter hired", bool(carters), f"carters {[c.get('id') for c in carters]}"),
        ("wagon order", any(j.get("kind") == "wagon" for j in jobs), ""),
        ("a load reached the yard", int(t.get("wagon_loads", 0)) >= 1, f"wagon_loads {t.get('wagon_loads', 0)}"),
    ]


def diagnose(t: dict, staff: dict, day: int) -> None:
    """What the wagon waits on: the money, the carter's pay, the drop-off site orders and the roads before them."""
    jobs = {j.get("id"): j for j in t.get("jobs", [])}
    print(f"  why: funds {t.get('funds_copper')} copper, town paid_day {t.get('paid_day')}, game day {day}")
    for s in staff.values():
        if s.get("town") == t.get("id") and s.get("role") == "carter":
            print(f"  why: carter {s.get('id')} {s.get('name')} paid_day {s.get('paid_day')} wage {s.get('wage_copper')}")
    for j in jobs.values():
        if j.get("kind") == "wagon":
            print(f"  why: wagon order {j.get('id')} state {j.get('state')} workers {j.get('workers')} site {j.get('site')} full {j.get('full')} cargo {j.get('cargo')} hitched {j.get('hitched')}")
    for d in t.get("drops", []):
        j = jobs.get(f"{t.get('id')}_drop{int(float(d.get('id', 0)))}", {})   # JSON numbers load as floats: 1.0
        after = {a: jobs.get(a, {}).get("state", "gone") for a in j.get("after", [])}
        print(f"  why: drop {d.get('id')} area {d.get('area')} order {j.get('state', 'none')} prio {j.get('prio')} workers {j.get('workers')} row {j.get('row')}/{j.get('rows')} i {j.get('i')} tries {j.get('tries')} blocked_day {j.get('blocked_day')} after {after} held {d.get('held')}")
    roads = [j.get("id") for j in jobs.values() if j.get("kind") in ("road", "path") and j.get("state") != "done"]
    print(f"  why: road and path orders not done {len(roads)} {roads[:6]}; roads_todo {'roads_todo' in t}; miners_build {t.get('miners_build')}")
    for row in [r for r in t.get("log", []) if len(r) > 2 and any(w in str(r[2]) for w in ("wages paid", "stopped:", "drop", "carter", "wagon"))][-12:]:
        print(f"  why log day {r_day(row)}: {row[2]}")


def check(path: pathlib.Path, town_id: str) -> int:
    data = json.loads(path.read_text(encoding="utf-8"))
    towns = [t for t in data.get("towns", []) if not town_id or t.get("id") == town_id]
    if not towns:
        print(f"town wagon check: FAIL: no town{' ' + town_id if town_id else ''} in {path}")
        return 1
    staff = data.get("staff", {})
    bad = 0
    for t in towns:
        day = max([int(r[1]) for r in t.get("log", []) if len(r) > 1] or [0]) // 86400
        held = [j.get("id") for j in t.get("jobs", []) if j.get("state") == "held"]
        print(f"town {t.get('id')} (game day {day}):")
        first = ""
        for name, ok, detail in links(t, staff):
            print(f"  {'ok  ' if ok else 'MISS'} {name}" + (f"  ({detail})" if detail and not ok else ""))
            if not ok and not first:
                first = name
        if held:
            print(f"  seed fault: {len(held)} held orders (run --unhold first): {held[:8]}")
        if first:
            diagnose(t, staff, day)
        for row in [r for r in t.get("log", []) if len(r) > 2 and any(w in str(r[2]).lower() for w in WORDS)][-15:]:
            print(f"  log day {r_day(row)}: {row[2]}")
        print(f"  result: {'PASS' if not first and not held else 'FAIL at ' + (first or 'held orders')}")
        bad += 1 if first or held else 0
    print("town wagon check:", "FAIL" if bad else "PASS")
    return 1 if bad else 0


def r_day(row: list) -> int:
    return int(row[1]) // 86400


def main(argv: list) -> int:
    args = [a for a in argv if not a.startswith("--")]
    town_id = ""
    if "--town" in argv:
        i = argv.index("--town")
        town_id = argv[i + 1] if i + 1 < len(argv) else ""
        args = [a for a in args if a != town_id]
    if len(args) != 1:
        print(__doc__)
        return 2
    path = _path(args[0])
    if not path.is_file():
        print(f"town wagon check: FAIL: no file {path}")
        return 1
    return unhold(path) if "--unhold" in argv else check(path, town_id)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
