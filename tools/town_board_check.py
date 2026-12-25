#!/usr/bin/env python3
"""Why nobody works an order: reads a server store's town.json and names, for each order that is not done, what holds it.

Dave 22 Dec 2026: find build-order faults (an order chain that never reaches its last step) everywhere. The live run on #2768 ended
with the mine road's piece 2 "stopped" and no worker on it. A "stopped" order with no workers is the normal shift end
(server_town._stop_orders), so this tool looks at what the board would let each role take next, the same way as _take_order.

Holds it names, in order:
  after     an "after" order is not done (the first one not done, followed down to the order that holds the chain)
  blocked   blocked_day is today or later (a site with nothing to build with until Tom's next buy)
  roads     the kind is in roads_first and a road or path order is not done
  no staff  no staff member of the order's role
  outranked every staff member of the role holds (or would take) an order with a lower prio number
Run: python3 tools/town_board_check.py [--town <id>] [--all] <store dir or town.json>
  --all also lists orders that a worker holds now. Exit 1 when an order chain waits on an order that nobody can take."""
import json, pathlib, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
ROLES = {"mine": "miner", "shaft": "miner", "pit": "miner", "dig": "miner", "saw": "sawyer", "wagon": "carter", "smith": "smith",
         "farm": "farmer", "reap": "farmer", "forage": "gatherer", "bake": "baker"}   # as server_town._job_role


def role_of(kind: str) -> str:
    return ROLES.get(kind, "worker")


def is_mine_road(j: dict) -> bool:
    """A piece of a mine's own road (server_town._is_mine_road): the miners lay it too."""
    if j.get("mine_road"):
        return True
    parts = str(j.get("id", "")).rsplit("_", 2)
    return bool(j.get("spur")) and str(j.get("kind")) == "road" and len(parts) == 3 and parts[1].startswith("mine") \
        and parts[1][4:].isdigit() and parts[2].isdigit()


def main(argv: list) -> int:
    args = [a for a in argv if not a.startswith("--")]
    town_id = ""
    if "--town" in argv:
        town_id = argv[argv.index("--town") + 1]
        args = [a for a in args if a != town_id]
    if len(args) != 1:
        print(__doc__)
        return 2
    path = pathlib.Path(args[0])
    path = path / "town.json" if path.is_dir() else path
    data = json.loads(path.read_text(encoding="utf-8"))
    cfg = json.loads((ROOT / "data/npcs/town.json").read_text(encoding="utf-8"))
    roads_first = cfg.get("roads_first", [])
    bad = 0
    for t in data.get("towns", []):
        if town_id and t.get("id") != town_id:
            continue
        jobs = t.get("jobs", [])
        by_id = {str(j.get("id")): j for j in jobs}
        day = max([int(r[1]) for r in t.get("log", []) if len(r) > 1] or [0]) // 86400
        staff = [s for s in data.get("staff", {}).values() if s.get("town") == t.get("id")]
        roles = {}
        for s in staff:
            roles.setdefault(str(s.get("role", "worker")), []).append(str(s.get("id")))
        roads_open = [str(j.get("id")) for j in jobs if j.get("kind") in ("road", "path") and j.get("state") != "done"]

        def done(i: str) -> bool:
            return i not in by_id or by_id[i].get("state") == "done"   # an "after" id that does not exist counts as done (_done)

        def root(j: dict, seen: set) -> dict:
            for i in j.get("after", []):
                if not done(str(i)) and str(i) not in seen:
                    seen.add(str(i))
                    return root(by_id[str(i)], seen)
            return j

        def holds(j: dict) -> list:
            out = []
            first = next((str(i) for i in j.get("after", []) if not done(str(i))), "")
            if first:
                r = root(j, {str(j.get("id"))})
                out.append(f"after {first} ({by_id[first].get('state')})" + (f", chain held by {r.get('id')}" if r is not by_id[first] else ""))
            if int(j.get("blocked_day", -1)) >= day:
                out.append(f"blocked to day {j.get('blocked_day')}")
            if j.get("kind") in roads_first and not j.get("camp") and roads_open:
                out.append(f"roads first ({len(roads_open)} open: {roads_open[:3]})")
            role = role_of(str(j.get("kind", "")))
            if j.get("kind") != "tools" and not roles.get(role) and not (is_mine_road(j) and roles.get("miner")):
                out.append(f"no {role} hired")
            return out

        def ready(j: dict) -> bool:
            return j.get("state") in ("open", "stopped", "claimed", "working") and not holds(j)

        print(f"town {t.get('id')} (game day {day}), staff {', '.join(f'{k} {len(v)}' for k, v in sorted(roles.items()))}:")
        stuck = []
        for j in sorted(jobs, key=lambda j: int(j.get("prio", 9))):
            if j.get("state") == "done" or (j.get("workers") and "--all" not in argv):
                continue
            why = holds(j)
            if not why:
                role = role_of(str(j.get("kind", "")))
                better = [o for o in jobs if o is not j and role_of(str(o.get("kind", ""))) == role and ready(o) and int(o.get("prio", 9)) < int(j.get("prio", 9))]
                takers = len(roles.get(role, [])) + (len(roles.get("miner", [])) if is_mine_road(j) else 0)   # the miners lay their mine's road too
                if len(better) >= takers:
                    why.append(f"outranked: {len(better)} {role} orders come first ({', '.join(str(o.get('id')) for o in better[:3])})")
                else:
                    why.append("free: the next free " + role + " takes it")
            print(f"  {j.get('id')} [{j.get('kind')} prio {j.get('prio')} {j.get('state')} workers {j.get('workers', [])}]: {'; '.join(why)}")
            if any(w.startswith("no ") for w in why):
                stuck.append(str(j.get("id")))
        for row in t.get("log", [])[-12:]:
            print(f"  log day {int(row[1]) // 86400}: {row[2] if len(row) > 2 else row}")
        if stuck:
            print(f"  STUCK: nobody can take {stuck[:8]}")
            bad += 1
    print("town board check:", "FAIL" if bad else "PASS")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
