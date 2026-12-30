#!/usr/bin/env bash
# Weekly contest close, by itself (Dave 29 Dec 2026: "turn that into a script on the server itself that runs every tuesday night",
# "It must all run at 10pm"). A systemd timer on the game server runs it every Tuesday at 22:00:30 Halifax time (the week closes at 22:00).
#
# Install or update, from /data/game-web/reports (safe to run again; it does not touch the report service, the site or the game server):
#   sudo bash contest_timer.sh            installs the timer and shows when it runs next
#   sudo bash contest_timer.sh check      shows which week a run now would close (lists that week; pays nothing)
#   sudo bash contest_timer.sh run        what the timer runs: week, tally, balances for the last closed week, into contest_tally.log
#   sudo bash contest_timer.sh run YYYY-MM-DD   the same for an older week (its Tuesday), after a failed or missed run
#
# The week: the last Tuesday on or before (Halifax now - 22 h). At Tuesday 22:00:30 that is today; after a missed run (server off),
# systemd runs it at the next start (Persistent=true) and it still picks the newest week that closed (an older one: run <date>). reports.py `tally` refuses a week that
# has not closed and never pays a week twice, so a second run is harmless.
set -euo pipefail

NAME=dynasty-contest-tally
CONTAINER="${CONTAINER:-dynasty-reports}"
HERE="$(cd "$(dirname "$0")" && pwd)"
LOG="${LOG:-$HERE/contest_tally.log}"
UNIT_DIR="${UNIT_DIR:-/etc/systemd/system}"
ZONE=America/Halifax

die() { printf '\nSTOPPED: %s\n' "$*" >&2; exit 1; }

week_date() {  # the Tuesday (YYYY-MM-DD) of the last closed week; NOW_EPOCH overrides the clock (tests)
  local t d u
  t=$(( ${NOW_EPOCH:-$(date +%s)} - 22 * 3600 ))
  d="$(TZ=$ZONE date -d "@$t" +%F)"
  u="$(TZ=$ZONE date -d "@$t" +%u)"            # 1 = Monday ... 7 = Sunday; Tuesday = 2
  date -d "$d - $(( (u - 2 + 7) % 7 )) days" +%F
}

reports() { docker exec "$CONTAINER" python /app/reports.py "$@"; }

wait_for_service() {  # after a server start the container can take a moment
  local _
  for _ in $(seq 1 60); do
    [ "$(docker inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null)" = true ] && return 0
    sleep 2
  done
  return 1
}

case "${1:-install}" in
  date)
    week_date
    ;;
  check)
    D="$(week_date)"
    echo "A run now closes the week ending Tuesday $D, 10 PM Halifax. Entries of that week:"
    reports week "$D"
    ;;
  run)
    D="${2:-$(week_date)}"
    {
      echo "===== $(date -u +%FT%TZ) weekly contest close, week ending Tuesday $D 10 PM Halifax"
      if ! wait_for_service; then
        echo "STOPPED: container $CONTAINER is not running. Run by hand later: sudo bash $HERE/contest_timer.sh run $D"
        exit 1
      fi
      echo "--- week $D"
      reports week "$D"
      echo "--- tally $D"
      reports tally "$D" || { echo "STOPPED: tally failed. Run by hand later: sudo bash $HERE/contest_timer.sh run $D"; exit 1; }
      echo "--- balances"
      reports balances
      echo
    } 2>&1 | tee -a "$LOG"
    exit "${PIPESTATUS[0]}"
    ;;
  install)
    [ "$(id -u)" = 0 ] || die "run it with sudo:  sudo bash contest_timer.sh"
    command -v systemctl >/dev/null || die "no systemd here"
    command -v docker >/dev/null || die "docker is not installed here"
    [ -e "/usr/share/zoneinfo/$ZONE" ] || die "the time zone $ZONE is missing (sudo apt install tzdata)"
    docker inspect "$CONTAINER" >/dev/null 2>&1 || die "there is no container called $CONTAINER (install the report service first: INSTALL.md)"
    chmod 755 "$HERE/contest_timer.sh"
    cat > "$UNIT_DIR/$NAME.service" <<EOF
[Unit]
Description=Dynasty tester site: weekly contest close (week, tally, balances)
Wants=docker.service
After=docker.service

[Service]
Type=oneshot
ExecStart=/bin/bash $HERE/contest_timer.sh run
EOF
    cat > "$UNIT_DIR/$NAME.timer" <<EOF
[Unit]
Description=Dynasty tester site: weekly contest close, Tuesdays 22:00:30 $ZONE

[Timer]
OnCalendar=Tue *-*-* 22:00:30 $ZONE
AccuracySec=1s
Persistent=true

[Install]
WantedBy=timers.target
EOF
    systemd-analyze calendar "Tue *-*-* 22:00:30 $ZONE" >/dev/null 2>&1 || die "this systemd does not take a time zone in OnCalendar"
    systemctl daemon-reload
    systemctl enable --now "$NAME.timer" >/dev/null
    echo "Installed. The contest week closes by itself every Tuesday at 10 PM Halifax (runs 22:00:30)."
    echo "Next run:"
    systemctl list-timers "$NAME.timer" --no-pager | head -2
    echo "Results go to $LOG"
    echo "See it:   sudo tail -40 $LOG"
    echo "Run now:  sudo bash $HERE/contest_timer.sh run     (a week already paid is never paid twice)"
    echo "Installed on a Tuesday after 10 PM? The first timer run is next week: run the line above once for this week."
    echo "Stop it:  sudo systemctl disable --now $NAME.timer"
    ;;
  *)
    die "unknown command $1 (install, check, run)"
    ;;
esac
