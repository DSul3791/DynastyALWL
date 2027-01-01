#!/usr/bin/env python3
"""R-NPC-JOB-SETS guard (Dave 25 Dec 2026: "make sure to compartmentalize the instruction sets different jobs use ... do not combine any
instruction sets. they are very specific to job titles"). A job title's NPC logic lives in its own file, src/stream/town_<job>.gd. The
shared town file src/stream/server_town.gd may only shrink as the older roles move out: it may not grow past the line count in
MAX_LINES below (lower MAX_LINES when a role moves out). Each moved role's file must exist. Prints problems and exits 1; no Godot needed. Run by merge_check.py (warn-only) and counted by warn_watch.py (blocks on the 3rd flagged change)."""
import os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SHARED = "src/stream/server_town.gd"
MAX_LINES = 10900   # 30 Dec 2026: Pax's dig pit seeking moved to town_dig_pits.gd (10849 lines after; 51 kept for hooks). 29 Dec 2026: Tom's trade code moved to town_manager.gd (316 lines), then the logistics, hire and G1 hooks. 25 Dec 2026: after the tanner, fisher, farmer, logger, gatherer, miner, innkeeper, guard and smith moved out (town_<job>.gd), and the live repairs (town_repair.gd) the crossings (town_route.gd) and the town camp (town_camp.gd); lower it with each role moved
JOB_FILES = ["src/stream/town_store_master.gd", "src/stream/town_manager.gd", "src/stream/town_tanner.gd", "src/stream/town_fisher.gd", "src/stream/town_farmer.gd", "src/stream/town_logger.gd", "src/stream/town_gatherer.gd", "src/stream/town_miner.gd", "src/stream/town_innkeeper.gd", "src/stream/town_guard.gd", "src/stream/town_smith.gd", "src/stream/town_hunt.gd", "src/stream/town_butcher.gd",
             "src/stream/town_temple.gd", "src/stream/town_healer.gd", "src/stream/town_camp_cook.gd", "src/stream/town_dig_pits.gd", "src/stream/town_home_food.gd", "src/stream/town_hard_times.gd", "src/stream/town_farm_more.gd"]

def main():
    problems = []
    with open(os.path.join(ROOT, SHARED), encoding="utf-8") as f:
        n = sum(1 for _ in f)
    if n > MAX_LINES:
        problems.append("%s has %d lines, over %d: put new job logic in its job's own file, src/stream/town_<job>.gd (R-NPC-JOB-SETS)" % (SHARED, n, MAX_LINES))
    for path in JOB_FILES:
        if not os.path.exists(os.path.join(ROOT, path)):
            problems.append("job instruction set missing: %s" % path)
    for p in problems:
        print("check_job_sets: " + p)
    print("check_job_sets: %s (%s %d of %d lines)" % ("FAIL" if problems else "ok", SHARED, n, MAX_LINES))
    return 1 if problems else 0

if __name__ == "__main__":
    sys.exit(main())
