#!/bin/bash
# Claude Code hook (.claude/settings.json): before a git push, run tools/check_lessons.py. A known mistake BLOCKS the push
# (exit 2; Claude Code shows the FAIL lines to the agent). Dave 18 Dec 2026, R-TEAM-LESSONS. The warn-only checks stay in warn.sh.
# No Python on the machine: the push goes on (exit 0); merge_check on GitHub still blocks the PR.
cd "${CLAUDE_PROJECT_DIR:-.}" 2>/dev/null || exit 0
[ -f tools/check_lessons.py ] || exit 0
for py in python3 python py; do
	if "$py" -c 1 >/dev/null 2>&1; then   # a real Python, not the Windows Store stub
		out=$("$py" -I tools/check_lessons.py 2>&1)
		[ $? -eq 1 ] || exit 0   # clear, or the check itself broke (merge_check on GitHub reports that)
		echo "Push blocked: a known mistake (docs/ai-team/LESSONS.md). Fix it, commit, then push again." >&2
		echo "$out" >&2
		exit 2
	fi
done
exit 0
