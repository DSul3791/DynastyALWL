#!/usr/bin/env python3
"""Dynasty tester reports: the small service behind the tester site's bug and idea forms (deploy/testersite/INSTALL.md).

Sign-in (Dave 5 Dec 2026, R-SITE-OWN-PASSWORD): this service keeps each tester's own password (salted PBKDF2 hashes in reports.db).
Caddy asks /api/auth about every page and call except the sign-in page and its css/js (forward_auth); a good session cookie answers
with the login name in the X-Dynasty-User header, which Caddy passes on (it removes any header of that name the browser sent, so
nobody can post as somebody else). A tester whose password Dave set is sent to /password.html first to choose their own. This service:
  - saves every report in a SQLite file first, so a report is never lost if GitHub cannot be reached,
  - files it as an issue on the QA repo (same headings as its bug.yml / idea.yml forms) with the tester's name in it,
    and posts an attached game log or crash report as comments under the issue,
  - keeps the counts for the front page's high-score table.

Python standard library only (no pip installs). Settings come from environment variables (compose.yaml):
  GITHUB_REPO        owner/name of the QA repo                     default DSul3791/DynastyALWL-QA
  GITHUB_TOKEN_FILE  file holding a fine-grained token (Issues: read and write on that repo only)
  GITHUB_API         default https://api.github.com (the tests point it at a fake)
  DATA_DIR           where reports.db and pictures/ live (never inside the web site folder)
  SITE_URL           public address, used for picture links in issues
  TESTERS            comma-separated login names always shown on the high-score table, even at zero
  ADMINS             comma-separated logins whose reports go to GitHub but never count or show (default HannibalSpecter)
  PORT               default 8080

Commands (docker exec dynasty-reports python /app/reports.py <command>):
  list               the last 30 reports and whether each reached GitHub
  remove <id>|#<n>   take a report (site id, or #<GitHub issue number>) off the high-score table (the GitHub issue is not touched); a junk, fake or repeated entry
  week [YYYY-MM-DD]  the contest week holding that day (default: this week): each player's entries and share, for the Tuesday review
  tally YYYY-MM-DD   after that day's week has closed: split the prize by share and add it to each balance (once per week only)
  payout <login> <CAD>  record a payout (subtracted from that player's balance)
  balances           every player's balance, in CAD and in the currency their page shows
  setpass <login>    set a tester's starting password (typed, not shown); they choose their own at their next sign-in. Adds the login if new
  users              every login and whether it still has to choose its own password
  deluser <login>    remove a login (their reports and balance stay)
Waiting reports are retried every two minutes, and at once after `docker restart dynasty-reports`.
"""

import email.parser
import getpass
import hashlib
import hmac
import secrets
import email.policy
import json
import os
import re
import sqlite3
import sys
import threading
import time
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

REPO = os.environ.get("GITHUB_REPO", "DSul3791/DynastyALWL-QA")
TOKEN_FILE = os.environ.get("GITHUB_TOKEN_FILE", "/run/secrets/github_token")
API = os.environ.get("GITHUB_API", "https://api.github.com").rstrip("/")
DATA_DIR = os.environ.get("DATA_DIR", "/data")
SITE_URL = os.environ.get("SITE_URL", "https://hannibalshouse.duckdns.org").rstrip("/")
TESTERS = [t.strip() for t in os.environ.get("TESTERS", "").split(",") if t.strip()]
ADMINS = {a.strip().lower() for a in os.environ.get("ADMINS", "HannibalSpecter").split(",") if a.strip()}
PORT = int(os.environ.get("PORT", "8080"))
COOKIE_SECURE = os.environ.get("COOKIE_SECURE", "1") != "0"   # the tests run over plain http
COOKIE = "dynasty_session"
SESSION_DAYS = 30
PBKDF2_ROUNDS = 600000             # OWASP's figure for PBKDF2-SHA256
MIN_PASSWORD = 6
LOGIN_TRIES = 5                      # wrong passwords for one login within LOGIN_WAIT seconds, then it waits
LOGIN_WAIT = 600
# Asked while a tester still has to choose their own password: only the change-password page and what it needs.
WHILE_CHANGING = ("/password.html", "/api/password", "/api/logout", "/api/me")
USER_HEADER = "X-Dynasty-User"
FORM_HEADER = "X-Dynasty-Form"  # pages send it; another web site cannot without the browser asking first (stops forged posts)

MAX_REQUEST = 30 * 1024 * 1024       # whole form, pictures included
MAX_TEXT = 20000                     # one text box
MAX_TITLE = 120
MAX_LOG_CHARS = 360000               # keep the end of a long log: that is where the crash is
COMMENT_CHARS = 30000                # GitHub's limit is 65536 per comment; fence() can grow text by 7/4
MAX_PICTURES = 4
MAX_PICTURE = 8 * 1024 * 1024
PER_HOUR = 20                        # reports per tester per hour
RETRY_SECONDS = 120

FORMS = {
    # kind: (title prefix, label, [(field, heading, required)], takes files). Dave 23 Nov: "ridiculously simple".
    "bug": ("[Bug] ", "bug", [
        ("build", "Build", True),
        ("what", "What happened?", True),
    ], True),
    "idea": ("[Idea] ", "idea", [
        ("build", "Build", False),
        ("idea", "Your idea", True),
    ], False),
}
MAX_TEXT_FILES = 3                   # logs and crash reports from the one "Attach files" box
PICTURE_TYPES = {b"\x89PNG": "png", b"\xff\xd8\xff": "jpg", b"GIF8": "gif", b"RIFF": "webp"}

DB_LOCK = threading.Lock()
WAKE = threading.Event()
_db = None


def now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def db():
    global _db
    if _db is None:
        os.makedirs(os.path.join(DATA_DIR, "pictures"), exist_ok=True)
        _db = sqlite3.connect(os.path.join(DATA_DIR, "reports.db"), check_same_thread=False)
        _db.row_factory = sqlite3.Row
        _db.execute("PRAGMA journal_mode=WAL")
        _db.execute("""CREATE TABLE IF NOT EXISTS reports (
            id INTEGER PRIMARY KEY, kind TEXT, user TEXT, created TEXT, title TEXT, body TEXT,
            comments TEXT, comments_sent INTEGER DEFAULT 0, status TEXT DEFAULT 'waiting',
            issue_number INTEGER, issue_url TEXT, tries INTEGER DEFAULT 0, last_error TEXT)""")
        # Contest money (Dave 1 Dec 2026): one row per prize or payout; a balance is the sum of a player's rows, in CAD.
        _db.execute("""CREATE TABLE IF NOT EXISTS ledger (
            id INTEGER PRIMARY KEY, user TEXT, created TEXT, kind TEXT, week_end TEXT, cad REAL, note TEXT)""")
        # Sign-in (Dave 5 Dec 2026): one row per tester; sessions keep only a hash of the cookie.
        _db.execute("""CREATE TABLE IF NOT EXISTS accounts (
            user TEXT PRIMARY KEY COLLATE NOCASE, salt TEXT, hash TEXT, must_change INTEGER DEFAULT 1, changed TEXT)""")
        _db.execute("CREATE TABLE IF NOT EXISTS sessions (token TEXT PRIMARY KEY, user TEXT, expires TEXT)")
        _db.commit()
    return _db


def query(sql, args=(), commit=False):
    with DB_LOCK:
        cur = db().execute(sql, args)
        rows = cur.fetchall()
        if commit:
            db().commit()
        return rows, cur.lastrowid


# ---------------------------------------------------------------- building the issue

def no_mentions(text):
    # A zero-width space after @ stops GitHub notifying whoever a tester happens to name.
    return re.sub(r"@(?=\w)", "@\u200b", text)


def clean(text, limit):
    text = (text or "").replace("\r\n", "\n").replace("\x00", "").strip()
    return no_mentions(text[:limit])


def fence(text):
    return "````text\n" + text.replace("````", "` ` ` `") + "\n````"


def build_issue(kind, user, fields, files, picture_names):
    prefix, label, spec, _ = FORMS[kind]
    lines = [f"_Sent from the tester site by **{user}** on {now()}._", ""]
    for name, heading, _req in spec:
        value = fields.get(name) or "_No response_"
        lines += [f"### {heading}", "", value, ""]
    if kind == "bug":
        lines += ["### Your game log", "", ("Attached below as comments: " + ", ".join(f"`{n}`" for n in files) + ".")
                  if files else "_No response_", ""]
    if picture_names:
        lines += ["### Screenshots", "", "On the tester site (log in with a tester name to see them):", ""]
        lines += [f"- {SITE_URL}/api/pictures/{p}" for p in picture_names]
        lines.append("")
    first = fields.get("title") or (fields.get("what") or fields.get("idea") or "").split("\n")[0]
    title = prefix + (first[:MAX_TITLE].strip() or "(no title)")
    comments = []
    for fname, text in files.items():
        cut = len(text) > MAX_LOG_CHARS
        text = text[-MAX_LOG_CHARS:]
        parts = [text[i:i + COMMENT_CHARS] for i in range(0, len(text), COMMENT_CHARS)]
        for n, part in enumerate(parts, 1):
            head = f"**`{fname}`**, part {n} of {len(parts)}"
            if cut and n == 1:
                head += " (the start was cut; this is the last part of the file)"
            comments.append(head + "\n\n" + fence(part))
    return title, "\n".join(lines), comments, label


# ---------------------------------------------------------------- sending to GitHub

def token():
    with open(TOKEN_FILE, encoding="utf-8") as f:
        return f.read().strip()


def github(method, path, payload):
    req = urllib.request.Request(API + path, data=json.dumps(payload).encode(), method=method, headers={
        "Authorization": "Bearer " + token(), "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28", "User-Agent": "dynasty-tester-site", "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read() or b"{}")


def send_one(row):
    rid = row["id"]
    number, url = row["issue_number"], row["issue_url"]
    if number is None:
        label = FORMS[row["kind"]][1]
        issue = github("POST", f"/repos/{REPO}/issues",
                       {"title": row["title"], "body": row["body"], "labels": [label, "tester-site"]})
        number, url = issue["number"], issue["html_url"]
        query("UPDATE reports SET issue_number=?, issue_url=? WHERE id=?", (number, url, rid), commit=True)
    comments = json.loads(row["comments"] or "[]")
    for i in range(row["comments_sent"], len(comments)):
        github("POST", f"/repos/{REPO}/issues/{number}/comments", {"body": comments[i]})
        query("UPDATE reports SET comments_sent=? WHERE id=?", (i + 1, rid), commit=True)
    # A report taken off the table (remove) still reaches GitHub and stays off the table.
    query("UPDATE reports SET status=CASE WHEN status='removed' THEN 'removed' ELSE 'sent' END, last_error=NULL WHERE id=?",
          (rid,), commit=True)


def send_waiting():
    rows, _ = query("SELECT * FROM reports WHERE status='waiting' OR (status='removed' AND title IS NOT NULL "
                    "AND (issue_number IS NULL OR comments_sent < json_array_length(COALESCE(comments, '[]')))) ORDER BY id")
    for row in rows:
        try:
            send_one(row)
        except Exception as e:  # keep the report either way
            detail, permanent = str(e), False
            if isinstance(e, urllib.error.HTTPError):
                detail = f"GitHub said {e.code}: {e.read()[:300].decode(errors='replace')}"
                # GitHub refused this report itself (not the token, not busy): stop retrying it, carry on with the rest.
                permanent = 400 <= e.code < 500 and e.code not in (401, 403, 408, 429)
            query("UPDATE reports SET tries=tries+1, last_error=?, status=CASE WHEN status='removed' THEN 'removed' ELSE ? END "
                  "WHERE id=?", (detail[:500], "failed" if permanent else "waiting", row["id"]), commit=True)
            print(f"report {row['id']} {'refused by GitHub' if permanent else 'not sent yet'}: {detail}", flush=True)
            if not permanent:
                return  # GitHub is down or the token is wrong; the rest wait too


def sender():
    while True:
        WAKE.clear()  # before sending, so a report saved meanwhile wakes the next round
        try:
            send_waiting()
        except Exception as e:
            print("sender:", e, flush=True)
        WAKE.wait(RETRY_SECONDS)


# ---------------------------------------------------------------- reading the form

def parse_form(content_type, body):
    msg = email.parser.BytesParser(policy=email.policy.HTTP).parsebytes(
        b"Content-Type: " + content_type.encode() + b"\r\n\r\n" + body)
    fields, uploads = {}, {}
    if not msg.is_multipart():
        return fields, uploads
    for part in msg.iter_parts():
        name = part.get_param("name", header="content-disposition")
        if not name:
            continue
        data = part.get_payload(decode=True) or b""
        if part.get_filename() is not None:
            if data:
                uploads.setdefault(name, []).append((part.get_filename(), data))
        else:
            fields[name] = data.decode("utf-8", errors="replace")
    return fields, uploads


def looks_like_text(data):
    sample = data[:4096]
    if b"\x00" in sample:
        return False
    try:
        sample.decode("utf-8")
        return True
    except UnicodeDecodeError as e:
        return e.start >= len(sample) - 4  # a character cut at the sample's end


def picture_ext(data):
    for magic, ext in PICTURE_TYPES.items():
        if data.startswith(magic) and (ext != "webp" or data[8:12] == b"WEBP"):
            return ext
    return None


def take_report(kind, user, fields, uploads):
    """Checks and saves one report. Returns (status code, answer)."""
    _, _, spec, takes_files = FORMS[kind]
    values = {"title": clean(fields.get("title"), MAX_TITLE)}
    for name, heading, required in spec:
        values[name] = clean(fields.get(name), 200 if name == "build" else MAX_TEXT)
        if required and not values[name]:
            return 400, {"error": f"Please fill in \"{heading}\"."}
    # One "Attach files" box: pictures are kept on the server, logs and crash reports go under the issue as text.
    files, pictures = {}, []
    for fname, data in (uploads.get("files") or []) if takes_files else []:
        fname = re.sub(r"[^\w.\- ]", "_", os.path.basename(fname or "file"))[:80] or "file"
        if picture_ext(data):
            if len(data) > MAX_PICTURE:
                return 400, {"error": f"{fname} is too big; pictures can be 8 MB at most."}
            pictures.append(data)
        elif looks_like_text(data):
            files[fname if fname not in files else f"{len(files) + 1}-{fname}"] = \
                data.decode("utf-8", errors="replace").replace("\x00", "")
        else:
            return 400, {"error": f"{fname} cannot be attached. Logs, crash reports (text) and pictures can."}
    if len(pictures) > MAX_PICTURES or len(files) > MAX_TEXT_FILES:
        return 400, {"error": f"Attach at most {MAX_PICTURES} pictures and {MAX_TEXT_FILES} log files."}
    hour_ago = datetime.fromtimestamp(time.time() - 3600, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    rows, _ = query("SELECT COUNT(*) AS n FROM reports WHERE user=? AND created>?", (user, hour_ago))
    if rows[0]["n"] >= PER_HOUR:
        return 429, {"error": "That is a lot of reports in one hour. Please wait a little and send the rest."}

    _, rid = query("INSERT INTO reports (kind, user, created) VALUES (?, ?, ?)", (kind, user, now()), commit=True)
    names = []
    for n, p in enumerate(pictures, 1):
        name = f"{rid}-{n}.{picture_ext(p)}"
        with open(os.path.join(DATA_DIR, "pictures", name), "wb") as f:
            f.write(p)
        names.append(name)
    title, body, comments, _ = build_issue(kind, user, values, files, names)
    query("UPDATE reports SET title=?, body=?, comments=? WHERE id=?", (title, body, json.dumps(comments), rid), commit=True)
    WAKE.set()
    # Give GitHub a moment so the tester usually sees the issue link straight away.
    for _ in range(40):
        time.sleep(0.25)
        rows, _ = query("SELECT status, issue_url, tries FROM reports WHERE id=?", (rid,))
        if rows[0]["status"] == "sent" or rows[0]["tries"] > 0:
            break
    row = rows[0]
    mine = next((p for p in scores()["players"] if p["user"] == user), {"bugs": 0, "ideas": 0, "total": 0, "share": 0.0})
    return 200, {"id": rid, "sent": row["status"] == "sent", "issue_url": row["issue_url"],
                 "score": {k: mine[k] for k in ("bugs", "ideas", "total", "share")}}


# ---------------------------------------------------------------- the weekly contest (Dave 1 Dec 2026)
# Weeks close Tuesdays 10 PM Halifax time. The first week runs from Dave's "starts now" to Tuesday 8 Dec 10 PM.
FIRST_START = datetime(2026, 12, 1, 19, 57, tzinfo=timezone.utc)
FIRST_END = datetime(2026, 12, 9, 2, 0, tzinfo=timezone.utc)


def _halifax_offset(local_or_utc, is_utc):
    """Hours from UTC in Halifax: -3 from the 2nd Sunday of March to the 1st Sunday of November (2 AM local), else -4."""
    y = local_or_utc.year
    march = datetime(y, 3, 8) + timedelta(days=(6 - datetime(y, 3, 8).weekday()) % 7, hours=2)
    nov = datetime(y, 11, 1) + timedelta(days=(6 - datetime(y, 11, 1).weekday()) % 7, hours=2)
    t = local_or_utc.replace(tzinfo=None)
    if is_utc:
        march, nov = march + timedelta(hours=4), nov + timedelta(hours=3)
    return -3 if march <= t < nov else -4


# Money (Dave 1 Dec 2026). Balances are kept in CAD; a player's page shows their own balance in their currency.
PRIZE_CAD = 35.00
CAD_PER_USD = 1.42
USD_PLAYERS = ("slayervegeta", "shenan", "shennan")   # lower case; a login starting with one of these sees USD. Everyone else sees CAD.


def balance_cad(user):
    rows, _ = query("SELECT COALESCE(SUM(cad), 0) AS c FROM ledger WHERE lower(user) = lower(?)", (user,))
    return round(rows[0]["c"], 2)


def shown_balance(user):
    """The player's own balance as their page shows it: {"amount": "12.34", "currency": "CAD"}."""
    cad = balance_cad(user)
    if user.lower().startswith(USD_PLAYERS):
        return {"amount": f"{cad / CAD_PER_USD:.2f}", "currency": "USD"}
    return {"amount": f"{cad:.2f}", "currency": "CAD"}


def shown_money(user, cad):
    """A CAD amount as that player's pages show it: "$7.31 CAD", or "$5.15 USD" for the USD players."""
    if user.lower().startswith(USD_PLAYERS):
        return f"${cad / CAD_PER_USD:.2f} USD"
    return f"${cad:.2f} CAD"


def winners():
    """Contest Winners table (Dave 8 Dec 2026): newest week first, most to least; total = every prize the player has won."""
    rows, _ = query("SELECT user, week_end, cad FROM ledger WHERE kind='prize' AND user != '' AND cad > 0 ORDER BY week_end DESC, cad DESC")
    ever = {}
    for r in rows:
        ever[r["user"].lower()] = ever.get(r["user"].lower(), 0) + r["cad"]
    return [{"date": r["week_end"], "user": r["user"], "winnings": shown_money(r["user"], r["cad"]),
             "total": shown_money(r["user"], round(ever[r["user"].lower()], 2))} for r in rows if r["user"].lower() not in ADMINS]


def week_bounds(at=None):
    """(start, end) in UTC of the contest week holding `at` (default now)."""
    at = at or datetime.now(timezone.utc)
    if at < FIRST_END:
        return FIRST_START, FIRST_END
    local = at.replace(tzinfo=None) + timedelta(hours=_halifax_offset(at, True))
    end = datetime(local.year, local.month, local.day, 22) + timedelta(days=(1 - local.weekday()) % 7)
    if end <= local:
        end += timedelta(days=7)
    start = end - timedelta(days=7)
    to_utc = lambda t: (t - timedelta(hours=_halifax_offset(t, False))).replace(tzinfo=timezone.utc)
    return to_utc(start), to_utc(end)


def iso(t):
    return t.strftime("%Y-%m-%dT%H:%M:%SZ")


def testers():
    """TESTERS and every sign-in login, once each (TESTERS' spelling first)."""
    rows, _ = query("SELECT user FROM accounts")
    names = {t.lower(): t for t in [r["user"] for r in rows] + TESTERS}
    return list(names.values())


def scores():
    """This contest week's table: bugs, ideas and each player's share of the week's entries. Admins never count or show."""
    start, end = week_bounds()
    rows, _ = query("SELECT user, kind, COUNT(*) AS n FROM reports WHERE status != 'removed' AND created >= ? AND created < ? "
                    "GROUP BY user, kind", (iso(start), iso(end)))
    table = {t: {"user": t, "bugs": 0, "ideas": 0} for t in testers() if t.lower() not in ADMINS}
    for r in rows:
        if r["user"].lower() in ADMINS:
            continue
        entry = table.setdefault(r["user"], {"user": r["user"], "bugs": 0, "ideas": 0})
        entry["bugs" if r["kind"] == "bug" else "ideas"] += r["n"]
    players = list(table.values())
    week_total = sum(p["bugs"] + p["ideas"] for p in players)
    for p in players:
        p["total"] = p["bugs"] + p["ideas"]
        p["share"] = round(100.0 * p["total"] / week_total, 1) if week_total else 0.0
    players.sort(key=lambda p: (-p["total"], p["user"].lower()))
    # All time (Dave 1 Dec): every bug and idea each player has ever sent, below the weekly table.
    rows, _ = query("SELECT user, kind, COUNT(*) AS n FROM reports WHERE status != 'removed' GROUP BY user, kind")
    ever = {t: {"user": t, "bugs": 0, "ideas": 0} for t in testers() if t.lower() not in ADMINS}
    for r in rows:
        if r["user"].lower() not in ADMINS:
            ever.setdefault(r["user"], {"user": r["user"], "bugs": 0, "ideas": 0})["bugs" if r["kind"] == "bug" else "ideas"] += r["n"]
    alltime = list(ever.values())
    for p in alltime:
        p["total"] = p["bugs"] + p["ideas"]
    alltime.sort(key=lambda p: (-p["total"], p["user"].lower()))
    recent, _ = query("SELECT kind, user, created, title, issue_url FROM reports "
                      "WHERE status != 'removed' AND title IS NOT NULL ORDER BY id DESC LIMIT 40")
    recent = [dict(r) for r in recent if r["user"].lower() not in ADMINS][:8]
    waiting, _ = query("SELECT user FROM reports WHERE status='waiting'")
    return {"players": players, "recent": recent, "waiting": sum(1 for r in waiting if r["user"].lower() not in ADMINS),
            "week": {"start": iso(start), "end": iso(end), "total": week_total}, "alltime": alltime, "winners": winners()}


# ---------------------------------------------------------------- sign-in (Dave 5 Dec 2026, R-SITE-OWN-PASSWORD)
_fails = {}   # lower-case login -> [times of wrong passwords]


def hash_password(password, salt):
    return hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), bytes.fromhex(salt), PBKDF2_ROUNDS).hex()


def set_password(user, password, must_change):
    salt = secrets.token_hex(16)
    query("INSERT INTO accounts (user, salt, hash, must_change, changed) VALUES (?, ?, ?, ?, ?) "
          "ON CONFLICT(user) DO UPDATE SET salt=excluded.salt, hash=excluded.hash, must_change=excluded.must_change, changed=excluded.changed",
          (user, salt, hash_password(password, salt), 1 if must_change else 0, now()), commit=True)


def account(user):
    rows, _ = query("SELECT user, salt, hash, must_change FROM accounts WHERE user = ?", (user,))
    return rows[0] if rows else None


def password_ok(user, password):
    row = account(user)
    if row is None:
        hash_password(password, "00" * 16)   # the same time as a real check, so a wrong name cannot be told from a wrong password
        return None
    return row if hmac.compare_digest(hash_password(password, row["salt"]), row["hash"]) else None


def waiting(user):
    """Counts this try before the hash is checked (so parallel guesses cannot all slip past) and refuses past LOGIN_TRIES."""
    t = time.time()
    with DB_LOCK:
        if len(_fails) > 1000:   # many made-up names: forget the stale ones, so the table cannot grow without end
            for name in [n for n, times in _fails.items() if not times or t - times[-1] >= LOGIN_WAIT]:
                del _fails[name]
        recent = [f for f in _fails.get(user.lower(), []) if t - f < LOGIN_WAIT]
        if len(recent) >= LOGIN_TRIES:
            _fails[user.lower()] = recent
            return True
        _fails[user.lower()] = recent + [t]
        return False


def token_hash(token):
    return hashlib.sha256(token.encode()).hexdigest()


def new_session(user):
    token = secrets.token_urlsafe(32)
    expires = (datetime.now(timezone.utc) + timedelta(days=SESSION_DAYS)).strftime("%Y-%m-%dT%H:%M:%SZ")
    query("DELETE FROM sessions WHERE expires < ?", (now(),), commit=True)
    query("INSERT INTO sessions (token, user, expires) VALUES (?, ?, ?)", (token_hash(token), user, expires), commit=True)
    return token


def session_user(token):
    if not token:
        return None
    rows, _ = query("SELECT s.user AS user, a.must_change AS must_change FROM sessions s JOIN accounts a ON a.user = s.user "
                    "WHERE s.token = ? AND s.expires > ?", (token_hash(token), now()))
    return rows[0] if rows else None


def cookie_header(token, max_age):
    return f"{COOKIE}={token}; Path=/; Max-Age={max_age}; HttpOnly; SameSite=Lax" + ("; Secure" if COOKIE_SECURE else "")


def mine(user, kind):
    """The tester's own bugs or ideas, newest first: no GitHub link (Dave: no link on a tester page leaves the site)."""
    rows, _ = query("SELECT id, created, title, status FROM reports WHERE lower(user) = lower(?) AND kind = ? AND status != 'removed' "
                    "ORDER BY id DESC", (user, kind))
    return [{"id": r["id"], "created": r["created"], "title": r["title"] or "(no title)",
             "status": "on the list" if r["status"] == "sent" else "waiting to be filed"} for r in rows]


# ---------------------------------------------------------------- the web side

class Handler(BaseHTTPRequestHandler):
    server_version = "dynasty-reports"

    def log_message(self, fmt, *args):
        print(f"{self.address_string()} {self.headers.get(USER_HEADER, '-')} " + fmt % args, flush=True)

    def answer(self, code, payload, ctype="application/json", extra=None):
        data = payload if isinstance(payload, bytes) else json.dumps(payload).encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(data)

    def user(self):
        name = (self.headers.get(USER_HEADER) or "").strip()
        return name if 0 < len(name) <= 64 and "{" not in name else None

    def cookie(self):
        for part in (self.headers.get("Cookie") or "").split(";"):
            k, _, v = part.strip().partition("=")
            if k == COOKIE:
                return v
        return ""

    def auth(self):
        """Caddy's forward_auth asks here about every page and call (the original path is in X-Forwarded-Uri)."""
        wanted = (self.headers.get("X-Forwarded-Uri") or "/").split("?")[0]
        api = wanted.startswith("/api/")
        who = session_user(self.cookie())
        if who is None:
            if api:
                return self.answer(401, {"error": "Please sign in again."})
            return self.answer(302, b"", "text/plain", {"Location": "/login.html"})
        if who["must_change"] and wanted not in WHILE_CHANGING:
            if api:
                return self.answer(403, {"error": "Choose your own password first."})
            return self.answer(302, b"", "text/plain", {"Location": "/password.html"})
        return self.answer(200, b"", "text/plain", {USER_HEADER: who["user"]})

    def json_body(self):
        length = int(self.headers.get("Content-Length") or 0)
        if length <= 0 or length > 4096:
            return None
        try:
            data = json.loads(self.rfile.read(length))
        except ValueError:
            return None
        return data if isinstance(data, dict) else None

    def sign_in(self):
        data = self.json_body() or {}
        user, password = str(data.get("user", "")).strip(), str(data.get("password", ""))
        if not user or not password or len(user) > 64:
            return self.answer(400, {"error": "Type your name and password."})
        if waiting(user):
            return self.answer(429, {"error": "Too many wrong passwords. Wait ten minutes and try again."})
        row = password_ok(user, password)
        if row is None:
            return self.answer(401, {"error": "That name and password do not match."})
        with DB_LOCK:
            _fails.pop(user.lower(), None)
        token = new_session(row["user"])
        return self.answer(200, {"ok": True, "must_change": bool(row["must_change"])},
                           extra={"Set-Cookie": cookie_header(token, SESSION_DAYS * 86400)})

    def change_password(self, user):
        data = self.json_body() or {}
        new, current = str(data.get("new", "")), str(data.get("current", ""))
        row = account(user)
        if row is None:
            return self.answer(401, {"error": "Please sign in again."})
        if not row["must_change"]:   # the first change follows the sign-in just made; a later one needs the current password
            if waiting(user):
                return self.answer(429, {"error": "Too many wrong passwords. Wait ten minutes and try again."})
            if password_ok(user, current) is None:
                return self.answer(403, {"error": "Your current password is not right."})
            with DB_LOCK:
                _fails.pop(user.lower(), None)
        if len(new) < MIN_PASSWORD or len(new) > 200:
            return self.answer(400, {"error": f"Use {MIN_PASSWORD} to 200 characters."})
        set_password(row["user"], new, False)
        query("DELETE FROM sessions WHERE user = ? AND token != ?", (row["user"], token_hash(self.cookie())), commit=True)
        return self.answer(200, {"ok": True})

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/api/health":
            return self.answer(200, {"ok": True})
        if path == "/api/auth":
            return self.auth()
        user = self.user()
        if not user:
            return self.answer(401, {"error": "No tester login came through."})
        if path == "/api/me":
            me = {"user": user}
            row = account(user)
            me["must_change"] = bool(row["must_change"]) if row else False
            if user.lower() not in ADMINS:
                me["balance"] = shown_balance(user)
            return self.answer(200, me)
        if path == "/api/mine":
            kind = (self.path.split("?", 1) + [""])[1]
            kind = {"kind=bug": "bug", "kind=idea": "idea"}.get(kind)
            if not kind:
                return self.answer(400, {"error": "Ask for kind=bug or kind=idea."})
            return self.answer(200, {"reports": mine(user, kind)})
        if path == "/api/scores":
            return self.answer(200, scores())
        m = re.fullmatch(r"/api/pictures/(\d+-\d\.(png|jpg|gif|webp))", path)
        if m:
            fn = os.path.join(DATA_DIR, "pictures", m.group(1))
            if os.path.isfile(fn):
                with open(fn, "rb") as f:
                    kind = {"jpg": "jpeg"}.get(m.group(2), m.group(2))
                    return self.answer(200, f.read(), "image/" + kind)
        return self.answer(404, {"error": "Not found."})

    def do_POST(self):
        path = self.path.split("?")[0]
        if path in ("/api/login", "/api/password", "/api/logout"):
            if self.headers.get(FORM_HEADER) != "1":
                return self.answer(403, {"error": "Please use the tester site's own page."})
            if path == "/api/login":
                return self.sign_in()
            if path == "/api/logout":
                query("DELETE FROM sessions WHERE token = ?", (token_hash(self.cookie()),), commit=True)
                return self.answer(200, {"ok": True}, extra={"Set-Cookie": cookie_header("", 0)})
            user = self.user()
            return self.change_password(user) if user else self.answer(401, {"error": "Please sign in again."})
        kind = {"/api/bug": "bug", "/api/idea": "idea"}.get(path)
        if not kind:
            return self.answer(404, {"error": "Not found."})
        user = self.user()
        if not user:
            return self.answer(401, {"error": "No tester login came through."})
        if self.headers.get(FORM_HEADER) != "1":
            return self.answer(403, {"error": "Please send reports from the tester site's own form."})
        length = int(self.headers.get("Content-Length") or 0)
        if length <= 0 or length > MAX_REQUEST:
            return self.answer(413, {"error": "That is too big to send (30 MB at most, pictures included)."})
        body = self.rfile.read(length)
        ctype = self.headers.get("Content-Type", "")
        if not ctype.startswith("multipart/form-data"):
            return self.answer(400, {"error": "Unexpected form."})
        fields, uploads = parse_form(ctype, body)
        code, payload = take_report(kind, user, fields, uploads)
        return self.answer(code, payload)


def command(args):
    if args[0] == "list":
        rows, _ = query("SELECT id, kind, user, created, status, issue_url, last_error FROM reports ORDER BY id DESC LIMIT 30")
        for r in rows:
            print(f"{r['id']:>5} {r['created']} {r['kind']:4} {r['user']:<24} {r['status']:<8} "
                  f"{r['issue_url'] or ''} {r['last_error'] or ''}")
    elif args[0] == "remove" and len(args) == 2:
        # remove 12 = the site's report id; remove #99 = the report that became GitHub issue 99.
        col, val = ("issue_number", int(args[1][1:])) if args[1].startswith("#") else ("id", int(args[1]))
        found, _ = query(f"SELECT id FROM reports WHERE {col}=?", (val,))
        query(f"UPDATE reports SET status='removed' WHERE {col}=?", (val,), commit=True)
        print(f"Report {args[1]} is off the high-score table." if found else f"No report {args[1]}.")
    elif args[0] == "tally" and len(args) == 2:
        start, end = week_bounds(datetime.strptime(args[1], "%Y-%m-%d").replace(hour=12, tzinfo=timezone.utc))
        if end > datetime.now(timezone.utc):
            print(f"That week closes at {iso(end)} (UTC). Tally after it has closed.")
            return
        rows, _ = query("SELECT user, COUNT(*) AS n FROM reports WHERE status != 'removed' AND created >= ? AND created < ? "
                        "GROUP BY user", (iso(start), iso(end)))
        counted = sorted(((r["user"], r["n"]) for r in rows if r["user"].lower() not in ADMINS), key=lambda kv: (-kv[1], kv[0].lower()))
        total = sum(n for _, n in counted)
        pay = [(u, n, round(PRIZE_CAD * n / total, 2)) for u, n in counted] if total else []
        if pay:  # the rounding remainder (a cent or two) goes to the top player, so the week pays exactly the prize
            u, n, cad = pay[0]
            pay[0] = (u, n, round(cad + PRIZE_CAD - sum(c for _, _, c in pay), 2))
        with DB_LOCK:  # one transaction: a crash or a second run can never pay part of a week, or a week twice
            con = db()
            with con:
                if con.execute("SELECT COUNT(*) FROM ledger WHERE kind='prize' AND week_end=?", (iso(end),)).fetchone()[0]:
                    print(f"The week ending {iso(end)} was already tallied; nothing paid twice. See: balances")
                    return
                con.execute("INSERT INTO ledger (user, created, kind, week_end, cad, note) VALUES ('', ?, 'prize', ?, 0, ?)",
                            (now(), iso(end), f"week tallied, {total} entries"))
                for u, n, cad in pay:
                    con.execute("INSERT INTO ledger (user, created, kind, week_end, cad, note) VALUES (?, ?, 'prize', ?, ?, ?)",
                                (u, now(), iso(end), cad, f"{n} of {total} entries"))
        if not total:
            print("No entries that week; nothing to pay.")
            return
        print(f"Week {iso(start)} to {iso(end)}: {total} entries, prize ${PRIZE_CAD:.2f} CAD")
        for u, n, cad in pay:
            b = shown_balance(u)
            print(f"  {u:<20} {n:>4} entries {100.0 * n / total:5.1f}%  +${cad:.2f} CAD   balance now ${b['amount']} {b['currency']}")
    elif args[0] == "payout" and len(args) == 3:
        try:
            cad = round(float(args[2]), 2)
        except ValueError:
            cad = float("nan")
        known, _ = query("SELECT 1 FROM reports WHERE lower(user)=lower(?) UNION SELECT 1 FROM ledger WHERE lower(user)=lower(?) LIMIT 1",
                         (args[1], args[1]))
        if not (cad > 0 and cad < 1e6):
            print("The amount must be a positive number of CAD, like 12.50.")
            return
        if not known and args[1].lower() not in {t.lower() for t in TESTERS}:
            print(f"No player called {args[1]}. Check the spelling with: balances")
            return
        if cad > balance_cad(args[1]) + 0.005:
            print(f"{args[1]} has only ${balance_cad(args[1]):.2f} CAD.")
            return
        query("INSERT INTO ledger (user, created, kind, cad, note) VALUES (?, ?, 'payout', ?, 'paid out')",
              (args[1], now(), -cad), commit=True)
        b = shown_balance(args[1])
        print(f"Paid {args[1]} ${cad:.2f} CAD. Balance now ${balance_cad(args[1]):.2f} CAD (shown as ${b['amount']} {b['currency']}).")
    elif args[0] == "setpass" and len(args) == 2:
        name = args[1].strip()
        if not re.fullmatch(r"[A-Za-z0-9_.-]{1,64}", name):
            print("A login is 1 to 64 letters, numbers, dots, - or _.")
            return
        first = getpass.getpass(f"Starting password for {name} (not shown): ")
        if len(first) < MIN_PASSWORD or getpass.getpass("Type it again: ") != first:
            print(f"Not set: the two did not match, or it is under {MIN_PASSWORD} characters.")
            return
        name = account(name)["user"] if account(name) else name   # the account's own spelling: sessions are kept under it
        set_password(name, first, True)
        query("DELETE FROM sessions WHERE user = ?", (name,), commit=True)
        print(f"{name} can sign in with it once, then chooses their own password.")
    elif args[0] == "setshared" and len(args) == 2:
        # One starting password for every listed login that has no account yet (Dave 7 Dec 2026: every tester starts on the password they
        # use today, "then they can change them if they want"): kept as their own (must_change off), so nobody is made to change it; they
        # can from the account page. Logins that already have an account are left alone. Asked once, never shown or logged.
        names = [n.strip() for n in args[1].split(",") if re.fullmatch(r"[A-Za-z0-9_.-]{1,64}", n.strip())]
        names = [n for n in names if not account(n)]
        if not names:
            print("Every tester already has a login; nothing to set.")
            return
        first = getpass.getpass(f"One starting password for {', '.join(names)} (not shown; Enter alone asks for each instead): ")
        if not first:
            sys.exit(3)
        if len(first) < MIN_PASSWORD or getpass.getpass("Type it again: ") != first:
            print(f"Not set: the two did not match, or it is under {MIN_PASSWORD} characters.")
            sys.exit(3)
        for n in names:
            set_password(n, first, False)
        print(f"{len(names)} testers can sign in with it and keep it; each can change it on their account page.")
    elif args[0] == "users":
        rows, _ = query("SELECT user, must_change, changed FROM accounts ORDER BY user COLLATE NOCASE")
        for r in rows:
            print(f"  {r['user']:<24} {'has not chosen their own password yet' if r['must_change'] else 'own password'}  ({r['changed']})")
        if not rows:
            print("No logins yet. Add one with: setpass <login>")
    elif args[0] == "deluser" and len(args) == 2:
        query("DELETE FROM sessions WHERE user = (SELECT user FROM accounts WHERE user = ?)", (args[1],), commit=True)
        query("DELETE FROM accounts WHERE user = ?", (args[1],), commit=True)
        print(f"{args[1]} can no longer sign in (their reports and balance stay).")
    elif args[0] == "balances":
        rows, _ = query("SELECT user FROM ledger WHERE user != '' GROUP BY lower(user)")
        names = sorted({r["user"] for r in rows} | {t for t in TESTERS if t.lower() not in ADMINS}, key=str.lower)
        for u in names:
            b = shown_balance(u)
            print(f"  {u:<20} ${balance_cad(u):>8.2f} CAD   shown as ${b['amount']} {b['currency']}")
    elif args[0] == "week" and len(args) <= 2:
        at = datetime.strptime(args[1], "%Y-%m-%d").replace(hour=12, tzinfo=timezone.utc) if len(args) == 2 else None
        start, end = week_bounds(at)
        rows, _ = query("SELECT id, kind, user, created, status, title, issue_url FROM reports WHERE created >= ? AND created < ? "
                        "ORDER BY user COLLATE NOCASE, id", (iso(start), iso(end)))
        counted = {}
        print(f"Contest week {iso(start)} to {iso(end)} (UTC). Admins not counted: {', '.join(sorted(ADMINS)) or 'none'}.")
        for r in rows:
            admin = r["user"].lower() in ADMINS
            if not admin and r["status"] != "removed":
                counted[r["user"]] = counted.get(r["user"], 0) + 1
            mark = "admin" if admin else ("REMOVED" if r["status"] == "removed" else "")
            print(f"{r['id']:>5} {r['created']} {r['kind']:4} {r['user']:<20} {mark:<7} {r['title'] or ''} {r['issue_url'] or ''}")
        total = sum(counted.values())
        print(f"Counted entries: {total}. Remove a junk, fake or repeated one with: remove <id>, then run week again.")
        for u, n in sorted(counted.items(), key=lambda kv: (-kv[1], kv[0].lower())):
            print(f"  {u:<20} {n:>4}  {100.0 * n / total:5.1f}%")
    else:
        print(__doc__)


def main():
    if len(sys.argv) > 1:
        return command(sys.argv[1:])
    db()
    if not os.path.isfile(TOKEN_FILE):
        print(f"No GitHub token at {TOKEN_FILE}: reports are saved and wait until it is there.", flush=True)
    threading.Thread(target=sender, daemon=True).start()
    print(f"dynasty-reports on port {PORT}, filing issues on {REPO}", flush=True)
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()


if __name__ == "__main__":
    main()
