#!/usr/bin/env bash
# Installs or updates the tester site's report service and pages on Dave's game server (deploy/testersite/INSTALL.md).
# Run it from /data/game-web/reports:   sudo bash install.sh
# It is safe to run again (an update): it keeps the token, the reports and every other setting.
#
# What it does, in order:
#   1. fetches reports.py, compose.yaml and the site pages from the game repo on GitHub (branch $BRANCH, default dev)
#   2. asks once for the GitHub token and keeps it in ./github_token (only root can read it; never in the site folder)
#   3. finds Caddy's Docker network and the tester login names (from the Caddyfile's basic_auth lines, else the last run's) and writes ./.env
#   4. starts the service (container dynasty-reports, no port of its own on the server)
#   4b. sign-in (Dave 5 Dec 2026, R-SITE-OWN-PASSWORD): asks for a starting password for each tester who has none in the service yet;
#      each tester chooses their own at their first sign-in. Enter alone skips a name (add it later: reports.py setpass <login>)
#   5. copies the pages into the site folder (index, bug, idea, history, login, password, account pages, css/, js/, wiki/), keeping a copy of the old index.html
#   6. changes the Caddyfile (once, with a backup): the /api/ reverse_proxy block, `templates` for the pages that show the login name,
#      and the sign-in: Caddy's basic_auth block is taken out and every page and call but the sign-in page is checked by the service
#      (forward_auth). Checks it and reloads Caddy; if Caddy does not accept it, the old Caddyfile is put back and nothing else changes
#   7. checks that Caddy can reach the service
set -euo pipefail

BRANCH="${BRANCH:-dev}"
RAW="https://raw.githubusercontent.com/DSul3791/DynastyALWL/${BRANCH}/deploy/testersite"
SOURCE="${SOURCE:-}"                     # a local deploy/testersite folder instead of GitHub (used by the tests)
WEB_DIR="${WEB_DIR:-/data/game-web}"
SITE="$WEB_DIR/site"
CADDYFILE="$WEB_DIR/config/Caddyfile"
CADDY="${CADDY:-game-web}"
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"

say() { printf '\n== %s\n' "$*"; }
die() { printf '\nSTOPPED: %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" = 0 ] || die "run it with sudo:  sudo bash install.sh"
command -v docker >/dev/null || die "docker is not installed here"
docker inspect "$CADDY" >/dev/null 2>&1 || die "there is no container called $CADDY (the web server)"
[ -f "$CADDYFILE" ] || die "no Caddyfile at $CADDYFILE"
[ -d "$SITE" ] || die "no site folder at $SITE"
case "$HERE" in "$SITE"*) die "this folder is inside the web site; use $WEB_DIR/reports" ;; esac

say "1. Getting the files (branch $BRANCH)"
fetch() {  # fetch <path inside deploy/testersite> <where to put it>
  mkdir -p "$(dirname "$2")"
  if [ -n "$SOURCE" ]; then cp "$SOURCE/$1" "$2.new"; else curl -fsSL "$RAW/$1" -o "$2.new"; fi
  mv "$2.new" "$2"
}
fetch service/reports.py reports.py
fetch service/compose.yaml compose.yaml
mkdir -p pages
for f in index.html bug.html idea.html history.html history.json login.html password.html account.html css/dynasty.css js/tester.js js/contest.js js/account.js art/main.jpg art/main_tall.jpg art/crest.png; do fetch "site/$f" "pages/$f"; done
# The Game Wiki (tools/make_wiki.py): its page list names every file in site/wiki/.
rm -rf pages/wiki
fetch site/wiki/files.txt pages/wiki/files.txt
while read -r f; do
  case "$f" in "") continue ;; /*|*..*) die "bad name in wiki/files.txt: $f" ;; esac
  fetch "site/wiki/$f" "pages/wiki/$f"
done < pages/wiki/files.txt
if command -v python3 >/dev/null; then
  python3 -c 'import ast; ast.parse(open("reports.py").read())' 2>/dev/null || die "reports.py did not download properly"
else
  grep -q "^def main" reports.py || die "reports.py did not download properly"
fi
echo "ok"

say "2. GitHub token"
if [ -s github_token ]; then
  echo "Keeping the token already in $HERE/github_token"
else
  echo "Paste the GitHub token (it starts with github_pat_), then press Enter. Nothing shows while you paste."
  read -rs TOKEN </dev/tty
  echo
  case "$TOKEN" in github_pat_*|ghp_*) ;; *) die "that does not look like a GitHub token; run this again" ;; esac
  umask 077
  printf '%s\n' "$TOKEN" > github_token
  unset TOKEN
fi
chmod 600 github_token
echo "ok"

say "3. Settings"
NET="$(docker inspect -f '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$CADDY" | awk '{print $1}')"
[ -n "$NET" ] || die "could not find the Docker network of $CADDY"
[ "$NET" != host ] || die "$CADDY uses the host network; ask for the other set-up in INSTALL.md"
TESTERS="$(grep -E '^[[:space:]]*[^#[:space:]]+[[:space:]]+\$2[aby]\$' "$CADDYFILE" | awk '{print $1}' | sort -u | paste -sd, - || true)"
touch .env
[ -n "$TESTERS" ] || TESTERS="$(grep -E '^TESTERS=' .env | tail -1 | cut -d= -f2- || true)"   # basic_auth is gone after the sign-in change
grep -vE '^(WEB_NETWORK|TESTERS)=' .env > .env.new || true
printf 'WEB_NETWORK=%s\nTESTERS=%s\n' "$NET" "$TESTERS" >> .env.new
mv .env.new .env
echo "Caddy's network: $NET"
echo "Testers on the high-score table: ${TESTERS:-none found (they appear once they send something)}"

say "4. Starting the report service"
mkdir -p data
chmod 700 data            # reports and pictures: root only
docker compose up -d --force-recreate
echo "ok"

say "4b. Sign-in: each tester's own password"
for _ in 1 2 3 4 5 6 7 8 9 10; do docker exec dynasty-reports python /app/reports.py users >/dev/null 2>&1 && break; sleep 1; done
HAVE="$(docker exec dynasty-reports python /app/reports.py users 2>/dev/null | awk '{print tolower($1)}')"
MISSING=""
for name in ${TESTERS//,/ }; do
  printf '%s\n' "$HAVE" | grep -qxF "$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')" || MISSING="${MISSING:+$MISSING,}$name"
done
# One password for them all, kept as theirs (Dave 7 Dec 2026: the one they use today, "then they can change them if they want");
# Enter alone falls back to one starting password each, which they change at their first sign-in.
if [ -n "$MISSING" ] && docker exec -it dynasty-reports python /app/reports.py setshared "$MISSING" </dev/tty; then MISSING=""; fi
for name in ${MISSING//,/ }; do
  if printf '%s\n' "$HAVE" | grep -qxF "$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')"; then continue; fi
  echo "Starting password for $name (they choose their own at their first sign-in; their current one is fine). Enter alone skips."
  docker exec -it dynasty-reports python /app/reports.py setpass "$name" </dev/tty || true
done
COUNT="$(docker exec dynasty-reports python /app/reports.py users 2>/dev/null | grep -c 'password' || true)"
echo "$COUNT logins can sign in."

say "5. Copying the pages into $SITE"
OWNER="$(stat -c %U:%G "$SITE")"
if [ -f "$SITE/index.html" ] && ! grep -q 'id="scores"' "$SITE/index.html"; then
  cp -p "$SITE/index.html" "$SITE/index.before-reports.html"
  echo "The old front page is kept as index.before-reports.html"
fi
rm -rf "$SITE/wiki"   # a page taken out of the wiki leaves the site too
cp -r pages/. "$SITE/"
PAGES=("$SITE/index.html" "$SITE/bug.html" "$SITE/idea.html" "$SITE/history.html" "$SITE/history.json" "$SITE/login.html" "$SITE/password.html" "$SITE/account.html" "$SITE/css" "$SITE/js" "$SITE/art" "$SITE/wiki")
chown -R "$OWNER" "${PAGES[@]}"
chmod -R a+rX "${PAGES[@]}"
echo "ok"

say "6. Caddy: /api/ to the report service, the login name on the pages, and the sign-in"
NEED_API=1; NEED_TPL=1; NEED_SIGNIN=1; NEED_OPEN=1
grep -q 'reverse_proxy /api/\* dynasty-reports:8080' "$CADDYFILE" && NEED_API=0
grep -qE '^[[:space:]]*templates' "$CADDYFILE" && NEED_TPL=0
grep -qE '^[[:space:]]*forward_auth @signin_locked' "$CADDYFILE" && NEED_SIGNIN=0
# The game's auto-update reads /latest.json and the zip with no sign-in (Dave 11 Dec 2026, card: "Open update files only").
grep -qE '^[[:space:]]*@signin_locked .*/history\.json' "$CADDYFILE" && NEED_OPEN=0
[ "$NEED_SIGNIN" = 1 ] && NEED_OPEN=0   # the new sign-in block below already leaves them open
NEED_HOME=$NEED_TPL
grep -qE '^[[:space:]]*@home[[:space:]]' "$CADDYFILE" && NEED_HOME=0   # a matcher from SERVER.md step 3 done by hand
if [ "$NEED_SIGNIN" = 1 ] && [ "${COUNT:-0}" = 0 ]; then
  die "no tester has a sign-in password yet, so Caddy's login is left as it is. Run this again and type the starting passwords"
fi
if [ "$NEED_API$NEED_TPL$NEED_SIGNIN$NEED_OPEN" = "0000" ]; then
  echo "Already there; nothing to change."
else
  grep -qE '^[[:space:]]*file_server' "$CADDYFILE" || die "no file_server line in the Caddyfile; see INSTALL.md, 'By hand'"
  cp -p "$CADDYFILE" "$CADDYFILE.before-reports"
  awk -v api="$NEED_API" -v tpl="$NEED_TPL" -v home="$NEED_HOME" -v signin="$NEED_SIGNIN" -v open="$NEED_OPEN" '
    # the sign-in change: Caddy'"'"'s own login (the basic_auth block) goes, and the login name now comes from the service
    signin == 1 && skip { o = gsub(/\{/, "{"); c = gsub(/\}/, "}"); depth += o - c; if (depth <= 0) skip = 0; next }
    signin == 1 && /^[[:space:]]*basic_?auth([[:space:]].*)?\{[[:space:]]*$/ { skip = 1; depth = 1; next }
    signin == 1 && /header_up X-Dynasty-User/ { next }
    open == 1 && /^[[:space:]]*@signin_locked not path / { sub(/ \/latest\.json \/downloads\/\*$/, ""); $0 = $0 " /latest.json /history.json /downloads/*" }
    !done && /^[[:space:]]*file_server/ {
      match($0, /^[[:space:]]*/); pad = substr($0, 1, RLENGTH)
      if (tpl == 1) {
        print pad "# Tester site (deploy/testersite/INSTALL.md): Caddy writes the login name into these pages."
        if (home == 1) print pad "@home path / /index.html /download/ /download/index.html"
        print pad "templates @home"
      }
      if (signin == 1) {
        print pad "# Tester site sign-in (deploy/testersite/INSTALL.md): the report service checks every page and call but the sign-in page"
        print pad "# and its css/js/art and the game update files, and gives the login name in X-Dynasty-User (any such header from the browser is removed first)."
        print pad "@signin_locked not path /login.html /api/login /api/health /css/* /js/* /fonts/* /art/* /latest.json /history.json /downloads/*"
        print pad "route {"
        print pad "\trequest_header -X-Dynasty-User"
        print pad "\tforward_auth @signin_locked dynasty-reports:8080 {"
        print pad "\t\turi /api/auth"
        print pad "\t\tcopy_headers X-Dynasty-User"
        print pad "\t}"
        print pad "}"
      }
      if (api == 1) {
        print pad "# Tester site report service: the login name (from the sign-in above) goes with every /api/ request."
        print pad "reverse_proxy /api/* dynasty-reports:8080 {"
        print pad "\theader_up -Authorization"
        print pad "}"
      }
      done = 1
    }
    { print }' "$CADDYFILE.before-reports" > "$HERE/Caddyfile.new"
  # Write into the same file (not a new one), so the container, which mounts this exact file, sees the change.
  cat "$HERE/Caddyfile.new" > "$CADDYFILE"
  rm -f "$HERE/Caddyfile.new"
  if docker exec "$CADDY" caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null 2>&1 \
     && docker exec "$CADDY" caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null 2>&1; then
    CHANGED=1
    echo "Added, checked and loaded. The old file is $CADDYFILE.before-reports"
  else
    cat "$CADDYFILE.before-reports" > "$CADDYFILE"
    die "Caddy did not accept the change, so the old Caddyfile is back as it was. The pages are copied; /api/ is not connected."
  fi
fi

say "7. Checking"
ok=""
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if docker exec "$CADDY" wget -qO- http://dynasty-reports:8080/api/health 2>/dev/null | grep -q '"ok"'; then ok=1; break; fi
  sleep 1
done
if [ -z "$ok" ]; then
  if [ "${CHANGED:-0}" = 1 ]; then   # the sign-in needs the service: without it nobody could open a page, so Caddy's old login goes back
    cat "$CADDYFILE.before-reports" > "$CADDYFILE"
    docker exec "$CADDY" caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null 2>&1 || true
    die "Caddy cannot reach the report service, so the old Caddyfile (and its login) is back. Run: sudo docker logs --tail 50 dynasty-reports"
  fi
  die "Caddy cannot reach the report service. Run: sudo docker logs --tail 50 dynasty-reports"
fi
echo "Caddy reaches the report service."
echo
echo "DONE. Open https://hannibalshouse.duckdns.org/ and log in: the high-score table shows under the three boxes."
echo "Send a test bug from the Submit a bug page, then check https://github.com/DSul3791/DynastyALWL-QA/issues"
