#!/usr/bin/env python3
"""Checks the weekly contest timer's week choice (deploy/testersite/service/contest_timer.sh `date`) against reports.py week_bounds.

  python3 tools/test_contest_timer.py

For each clock time, the Tuesday the timer picks must name the newest week that has closed (week_bounds of that Tuesday ends at or
before the time, and the next week has not closed yet). Covers 10 PM edges, the following days, and the weeks after both DST changes.
"""

import importlib.util
import os
import subprocess
import sys
from datetime import datetime, timedelta, timezone

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SERVICE = os.path.join(ROOT, "deploy", "testersite", "service")
spec = importlib.util.spec_from_file_location("reports", os.path.join(SERVICE, "reports.py"))
reports = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reports)

# (UTC clock time, Tuesday the timer must pick)
CASES = [
    ("2026-12-30T01:59:59", "2026-12-22"),  # Tue 29 Dec 21:59:59 AST: this week is still open
    ("2026-12-30T02:00:00", "2026-12-29"),  # 22:00:00 AST
    ("2026-12-30T02:00:30", "2026-12-29"),  # 22:00:30 AST: the timer's run
    ("2026-12-30T13:00:00", "2026-12-29"),  # Wed morning (catch-up)
    ("2027-01-04T15:00:00", "2026-12-29"),  # the following Monday
    ("2027-01-05T14:00:00", "2026-12-29"),  # next Tue 10 AM: next week still open
    ("2027-03-17T01:00:30", "2027-03-16"),  # Tue 16 Mar 22:00:30 ADT (DST began Sun 14 Mar)
    ("2027-03-17T00:59:00", "2027-03-09"),  # 21:59 ADT
    ("2027-11-10T02:00:30", "2027-11-09"),  # Tue 9 Nov 22:00:30 AST (DST ended Sun 7 Nov)
    ("2027-11-10T01:59:00", "2027-11-02"),  # 21:59 AST
]

fails = 0
for clock, want in CASES:
    t = datetime.strptime(clock, "%Y-%m-%dT%H:%M:%S").replace(tzinfo=timezone.utc)
    got = subprocess.run(["bash", os.path.join(SERVICE, "contest_timer.sh"), "date"], capture_output=True, text=True,
                         env=dict(os.environ, NOW_EPOCH=str(int(t.timestamp())))).stdout.strip()
    _, end = reports.week_bounds(datetime.strptime(got or "1970-01-01", "%Y-%m-%d").replace(hour=12, tzinfo=timezone.utc))
    _, next_end = reports.week_bounds(end + timedelta(seconds=1))
    ok = got == want and end <= t < next_end
    fails += not ok
    print(f"{'ok  ' if ok else 'FAIL'} {clock}Z -> {got} (want {want}; week ends {reports.iso(end)})")
print("PASS" if not fails else f"{fails} FAILED")
sys.exit(1 if fails else 0)
