#!/usr/bin/env python3
"""Checks the tester site's report service (deploy/testersite/service/reports.py) against a fake GitHub, with no network.

  python3 tools/test_tester_site.py

Covers: a bug with a log becomes an issue with the bug form's headings, the tester's name and the log as comments; an idea;
the high-score counts and order (highest total, then alphabetical); a report made while GitHub is down is kept and sent later;
no login = refused; a post without the site's form header = refused; a picture is stored and served; a wrong picture is refused.
"""

import json
import os
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SERVICE = os.path.join(ROOT, "deploy", "testersite", "service", "reports.py")
PNG = b"\x89PNG\r\n\x1a\n" + b"\0" * 64


class FakeGitHub(BaseHTTPRequestHandler):
    issues, comments, up = [], [], True

    def log_message(self, *a):
        pass

    def do_POST(self):
        data = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if not FakeGitHub.up:
            self.send_response(503)
            self.end_headers()
            return
        assert self.headers["Authorization"] == "Bearer test-token", self.headers["Authorization"]
        if self.path == "/repos/o/qa/issues" and "REFUSE" in data["title"]:
            self.send_response(422)
            self.send_header("Content-Length", "2")
            self.end_headers()
            self.wfile.write(b"{}")
            return
        if self.path == "/repos/o/qa/issues":
            FakeGitHub.issues.append(data)
            n = len(FakeGitHub.issues)
            out = {"number": n, "html_url": f"https://github.com/o/qa/issues/{n}"}
        else:
            FakeGitHub.comments.append((self.path, data))
            out = {"id": len(FakeGitHub.comments)}
        body = json.dumps(out).encode()
        self.send_response(201)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


def multipart(fields, files):
    b = uuid.uuid4().hex
    out = b""
    for k, v in fields.items():
        out += f"--{b}\r\nContent-Disposition: form-data; name=\"{k}\"\r\n\r\n{v}\r\n".encode()
    for k, name, data in files:
        out += (f"--{b}\r\nContent-Disposition: form-data; name=\"{k}\"; filename=\"{name}\"\r\n"
                f"Content-Type: application/octet-stream\r\n\r\n").encode() + data + b"\r\n"
    return out + f"--{b}--\r\n".encode(), "multipart/form-data; boundary=" + b


def call(port, path, user="slayervegeta", fields=None, files=(), form_header=True):
    headers = {}
    if user:
        headers["X-Dynasty-User"] = user
    data = None
    if fields is not None:
        data, ctype = multipart(fields, files)
        headers["Content-Type"] = ctype
        if form_header:
            headers["X-Dynasty-Form"] = "1"
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", data=data, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if r.headers["Content-Type"] == "application/json" else raw)
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


def check_weeks():
    """Contest weeks close Tuesdays 10 PM Halifax, daylight time included (no service needed)."""
    sys.path.insert(0, os.path.dirname(SERVICE))
    import reports
    from datetime import datetime, timezone
    w = lambda s: [reports.iso(t) for t in reports.week_bounds(datetime.fromisoformat(s).replace(tzinfo=timezone.utc))]
    cases = [("2026-12-01T20:00:00", ["2026-12-01T19:57:00Z", "2026-12-09T02:00:00Z"]),
             ("2026-12-09T02:00:00", ["2026-12-09T02:00:00Z", "2026-12-16T02:00:00Z"]),
             ("2027-03-14T12:00:00", ["2027-03-10T02:00:00Z", "2027-03-17T01:00:00Z"]),
             ("2027-11-09T12:00:00", ["2027-11-03T01:00:00Z", "2027-11-10T02:00:00Z"])]
    bad = [(s, w(s), want) for s, want in cases if w(s) != want]
    print(("ok   " if not bad else "FAIL ") + "contest weeks close Tuesdays 10 PM Halifax " + (str(bad) if bad else ""))
    return not bad


def check_money():
    """Tally pays the week's prize by share once, payout subtracts, USD players see USD (in-process, a past week)."""
    import contextlib
    import io
    import reports
    from datetime import datetime, timezone
    with tempfile.TemporaryDirectory() as tmp:
        reports.DATA_DIR, reports._db = tmp, None
        reports.FIRST_START = datetime(2026, 1, 1, tzinfo=timezone.utc)
        reports.FIRST_END = datetime(2026, 1, 7, 2, 0, tzinfo=timezone.utc)
        for user, n in (("DungeonMaster", 3), ("slayervegeta", 1), ("HannibalSpecter", 5)):
            for _ in range(n):
                reports.query("INSERT INTO reports (kind, user, created, status, title) VALUES ('bug', ?, '2026-01-03T12:00:00Z', 'sent', 't')",
                              (user,), commit=True)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            reports.command(["tally", "2026-01-06"])
            reports.command(["tally", "2026-01-06"])
            reports.command(["payout", "DungeonMaster", "5"])
            reports.command(["payout", "Nobody", "5"])
            reports.command(["payout", "DungeonMaster", "-5"])
            reports.command(["tally", "2099-01-06"])
        dm, sv = reports.shown_balance("DungeonMaster"), reports.shown_balance("slayervegeta")
        ok = (dm == {"amount": "21.25", "currency": "CAD"} and sv == {"amount": f"{8.75 / 1.42:.2f}", "currency": "USD"}
              and "already tallied" in out.getvalue() and reports.balance_cad("HannibalSpecter") == 0
              and "No player called Nobody" in out.getvalue() and "positive" in out.getvalue() and "Tally after it has closed" in out.getvalue())
        print(("ok   " if ok else "FAIL ") + "tally pays by share once, payout subtracts, USD shown for USD players, admin gets nothing"
              + ("" if ok else f" {dm} {sv} {out.getvalue()}"))
        reports._db = None
        return ok


def main():
    gh_port, port = free_port(), free_port()
    gh = ThreadingHTTPServer(("127.0.0.1", gh_port), FakeGitHub)
    threading.Thread(target=gh.serve_forever, daemon=True).start()
    with tempfile.TemporaryDirectory() as tmp:
        token = os.path.join(tmp, "token")
        with open(token, "w") as f:
            f.write("test-token\n")
        env = dict(os.environ, GITHUB_REPO="o/qa", GITHUB_TOKEN_FILE=token, GITHUB_API=f"http://127.0.0.1:{gh_port}",
                   DATA_DIR=os.path.join(tmp, "data"), PORT=str(port), TESTERS="Zed,alice,slayervegeta", COOKIE_SECURE="0")
        proc = subprocess.Popen([sys.executable, SERVICE], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        failures = []

        def check(cond, what):
            print(("ok   " if cond else "FAIL ") + what)
            if not cond:
                failures.append(what)

        try:
            for _ in range(50):
                try:
                    if call(port, "/api/health", user=None)[0] == 200:
                        break
                except OSError:
                    time.sleep(0.1)

            code, j = call(port, "/api/scores")
            check(code == 200 and [p["user"] for p in j["players"]] == ["alice", "slayervegeta", "Zed"]
                  and all(p["total"] == 0 for p in j["players"]), "everyone listed at zero, alphabetical")

            log = ("line\n" * 30000 + "ERROR: the end ``` of the log @dave\n").encode()
            code, j = call(port, "/api/bug", fields={"build": "Build 9250", "title": "Froze in inventory",
                                                     "what": "It froze, ask @dave"},
                            files=[("files", "godot.log", log), ("files", "shot.png", PNG)])
            check(code == 200 and j["sent"] and j["issue_url"].endswith("/issues/1"), "bug filed straight away")
            check(j["score"] == {"bugs": 1, "ideas": 0, "total": 1, "share": 100.0}, "the answer carries the tester's week score and share")
            issue = FakeGitHub.issues[0]
            check(issue["title"] == "[Bug] Froze in inventory" and issue["labels"] == ["bug", "tester-site"], "bug title and labels")
            check("**slayervegeta**" in issue["body"] and "### What happened?" in issue["body"]
                  and "`godot.log`" in issue["body"] and "/api/pictures/1-1.png" in issue["body"], "bug body has the form's headings and the name")
            check("@​dave" in issue["body"], "@mentions cannot ping")
            logs = [c for c in FakeGitHub.comments if c[0] == "/repos/o/qa/issues/1/comments"]
            check(len(logs) == 6 and all(len(c[1]["body"]) < 65536 for c in logs)
                  and "ERROR: the end" in logs[-1][1]["body"], "log posted as comments under GitHub's size limit, end kept")

            code, j = call(port, "/api/bug", fields={"build": "", "what": "x"})
            check(code == 400 and "Build" in j["error"], "bug without a build is refused")
            code, _ = call(port, "/api/bug", user=None, fields={"build": "1", "what": "x"})
            check(code == 401, "no login is refused")
            code, _ = call(port, "/api/bug", fields={"build": "1", "what": "x"}, form_header=False)
            check(code == 403, "post from outside the site's form is refused")
            code, j = call(port, "/api/bug", fields={"build": "1", "what": "x"}, files=[("files", "x.zip", b"PK\x03\x04\x00\x01")])
            check(code == 400 and "x.zip" in j["error"], "a file that is neither text nor a picture is refused")

            FakeGitHub.up = False
            code, j = call(port, "/api/idea", user="alice", fields={"idea": "Name my horse"},
                            files=[("files", "a.png", PNG)])
            check(code == 200 and not j["sent"], "idea kept while GitHub is down")
            code, j = call(port, "/api/scores")
            check(j["waiting"] == 1 and [(p["user"], p["total"]) for p in j["players"]][:2] == [("alice", 1), ("slayervegeta", 1)],
                  "a waiting report already counts; equal totals alphabetical")
            code, pic = call(port, "/api/pictures/1-1.png")
            check(code == 200 and pic == PNG, "picture stored and served")
            FakeGitHub.up = True
            # The sender retries on a timer; nudge it with another report rather than wait two minutes.
            code, j = call(port, "/api/idea", user="Zed", fields={"idea": "More rivers"})
            for _ in range(40):
                if len(FakeGitHub.issues) >= 3:
                    break
                time.sleep(0.25)
            titles = [i["title"] for i in FakeGitHub.issues]
            check(titles[1:] == ["[Idea] Name my horse", "[Idea] More rivers"], "the waiting idea went first once GitHub was back")
            check("Screenshots" not in FakeGitHub.issues[1]["body"], "the idea form takes no files")
            code, j = call(port, "/api/scores")
            check(j["waiting"] == 0 and j["players"][0]["user"] == "alice" and len(j["recent"]) == 3, "scores and latest list")
            check(j["week"]["total"] == 3 and [p["share"] for p in j["players"]][:3] == [33.3, 33.3, 33.3], "each player's share of the week")
            n_admin = len(FakeGitHub.issues)
            code, j = call(port, "/api/bug", user="HannibalSpecter", fields={"build": "1", "what": "admin test"})
            for _ in range(40):
                if len(FakeGitHub.issues) > n_admin:
                    break
                time.sleep(0.25)
            code, j = call(port, "/api/scores")
            check(len(FakeGitHub.issues) == n_admin + 1 and j["week"]["total"] == 3
                  and all(p["user"] != "HannibalSpecter" for p in j["players"] + j["recent"]), "admin files to GitHub but never counts or shows")
            out = subprocess.run([sys.executable, SERVICE, "week"], env=env, capture_output=True, text=True).stdout
            check("Counted entries: 3." in out and "admin" in out, "week command lists the entries for the Tuesday review")
            subprocess.run([sys.executable, SERVICE, "remove", "1"], env=env, capture_output=True)
            code, j = call(port, "/api/scores")
            check(j["week"]["total"] == 2, "a removed entry leaves the week's count")
            code, j = call(port, "/api/me")
            check(j.get("balance") == {"amount": "0.00", "currency": "USD"}, "a USD player's own balance starts at $0.00 USD")
            code, j = call(port, "/api/me", user="HannibalSpecter")
            check("balance" not in j, "the admin has no balance")
            code, j = call(port, "/api/scores")
            check([(p["user"], p["total"]) for p in j["alltime"]][:1] == [("alice", 1)] and sum(p["total"] for p in j["alltime"]) == 2
                  and all(p["user"] != "HannibalSpecter" for p in j["alltime"]), "all-time table, admin left out")
            n_before = len(FakeGitHub.issues)
            call(port, "/api/idea", user="Zed", fields={"title": "REFUSE me", "idea": "x"})
            call(port, "/api/idea", user="Zed", fields={"idea": "After the refused one"})
            for _ in range(40):
                if len(FakeGitHub.issues) > n_before:
                    break
                time.sleep(0.25)
            check(FakeGitHub.issues[-1]["title"] == "[Idea] After the refused one",
                  "a report GitHub refuses (422) does not hold up the ones after it")
            code, j = call(port, "/api/me", user="DungeonMaster")
            check(j == {"user": "DungeonMaster", "must_change": False, "balance": {"amount": "0.00", "currency": "CAD"}}, "/api/me gives the login name and own balance in CAD")
            check_sign_in(port, env, check)
        finally:
            proc.terminate()
            out = proc.communicate(timeout=10)[0]
        gh.shutdown()
        if failures:
            print(out)
            print(f"{len(failures)} check(s) failed")
            return 1
        print("all tester-site checks passed")
        return 0


def raw(port, path, body=None, headers=None):
    """(code, headers, json or b"") without following a redirect."""
    class Keep(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, *a, **k):
            return None
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", data=None if body is None else json.dumps(body).encode(),
                                 headers=dict(headers or {}, **({"Content-Type": "application/json"} if body is not None else {})))
    try:
        r = urllib.request.build_opener(Keep).open(req, timeout=30)
    except urllib.error.HTTPError as e:
        r = e
    data = r.read()
    return r.status if hasattr(r, "status") else r.code, r.headers, (json.loads(data) if data[:1] == b"{" else data)


def check_sign_in(port, env, check):
    # Dave 5 Dec 2026 (R-SITE-OWN-PASSWORD): each tester's own password, chosen at the first sign-in; the account page's calls.
    subprocess.run([sys.executable, "-c", "import sys; sys.path.insert(0, sys.argv[1]); import reports; reports.set_password('alice', 'Start1', True)",
                    os.path.dirname(SERVICE)], env=env, check=True)
    form = {"X-Dynasty-Form": "1"}
    code, h, _ = raw(port, "/api/auth", headers={"X-Forwarded-Uri": "/"})
    check(code == 302 and h["Location"] == "/login.html", "not signed in: a page is sent to the sign-in page")
    code, _, _ = raw(port, "/api/auth", headers={"X-Forwarded-Uri": "/api/scores"})
    check(code == 401, "not signed in: a call is refused")
    code, _, j = raw(port, "/api/login", {"user": "alice", "password": "start1"}, form)
    check(code == 401 and "do not match" in j["error"], "a wrong password is refused")
    code, _, j = raw(port, "/api/login", {"user": "nobody", "password": "Start1"}, form)
    check(code == 401 and "do not match" in j["error"], "an unknown name gets the same answer")
    code, _, _ = raw(port, "/api/login", {"user": "alice", "password": "Start1"})
    check(code == 403, "a sign-in from outside the site's page is refused")
    code, h, j = raw(port, "/api/login", {"user": "ALICE", "password": "Start1"}, form)
    cookie = (h["Set-Cookie"] or "").split(";")[0]
    check(code == 200 and j["must_change"] and "HttpOnly" in h["Set-Cookie"] and cookie.startswith("dynasty_session="), "the starting password signs in (name not case sensitive)")
    me = dict(form, Cookie=cookie)
    code, h, _ = raw(port, "/api/auth", headers={"X-Forwarded-Uri": "/bug.html", "Cookie": cookie})
    check(code == 302 and h["Location"] == "/password.html", "until she chooses her own password, a page sends her to choose it")
    code, h, _ = raw(port, "/api/auth", headers={"X-Forwarded-Uri": "/password.html", "Cookie": cookie})
    check(code == 200 and h["X-Dynasty-User"] == "alice", "the choose page itself opens, with her name")
    code, _, j = raw(port, "/api/password", {"new": "abc"}, dict(me, **{"X-Dynasty-User": "alice"}))
    check(code == 400, "a password under 6 characters is refused")
    code, _, j = raw(port, "/api/password", {"new": "Start1"}, dict(me, **{"X-Dynasty-User": "alice"}))
    check(code == 200, "she may keep the same password (Dave: \"we don't care\")")
    code, h, _ = raw(port, "/api/auth", headers={"X-Forwarded-Uri": "/", "Cookie": cookie})
    check(code == 200 and h["X-Dynasty-User"] == "alice", "then every page opens")
    code, _, j = raw(port, "/api/password", {"current": "wrong!", "new": "Second2"}, dict(me, **{"X-Dynasty-User": "alice"}))
    check(code == 403, "a later change needs the current password")
    code, _, j = raw(port, "/api/password", {"current": "Start1", "new": "Second2"}, dict(me, **{"X-Dynasty-User": "alice"}))
    check(code == 200 and raw(port, "/api/login", {"user": "alice", "password": "Second2"}, form)[0] == 200, "the account page changes it")
    code, _, j = raw(port, "/api/mine?kind=idea", headers={"X-Dynasty-User": "alice"})
    check(code == 200 and [r["title"] for r in j["reports"]][:1] == ["[Idea] Name my horse"] and all("issue" not in str(r) for r in j["reports"]),
          "My ideas lists her own ideas, with no link off the site")
    code, _, j = raw(port, "/api/mine?kind=bug", headers={"X-Dynasty-User": "alice"})
    check(code == 200 and all(r["title"].startswith("[Bug]") for r in j["reports"]), "My bugs lists only bugs")
    raw(port, "/api/logout", {}, me)
    code, _, _ = raw(port, "/api/auth", headers={"X-Forwarded-Uri": "/api/me", "Cookie": cookie})
    check(code == 401, "after Sign out the old cookie no longer works")
    for _ in range(5):
        raw(port, "/api/login", {"user": "alice", "password": "guess"}, form)
    code, _, j = raw(port, "/api/login", {"user": "alice", "password": "Second2"}, form)
    check(code == 429, "five wrong passwords: that login waits ten minutes")
    import concurrent.futures
    subprocess.run([sys.executable, "-c", "import sys; sys.path.insert(0, sys.argv[1]); import reports; reports.set_password('bob', 'Start1', False)",
                    os.path.dirname(SERVICE)], env=env, check=True)
    with concurrent.futures.ThreadPoolExecutor(20) as pool:
        codes = list(pool.map(lambda _: raw(port, "/api/login", {"user": "bob", "password": "guess"}, form)[0], range(20)))
    check(codes.count(401) <= 5 and codes.count(429) >= 15, "twenty guesses at once: still only five are checked")


def check_history():
    # The update history page (tools/make_history_page.py) matches its data, and the site and install.sh carry it.
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    ok = subprocess.run([sys.executable, os.path.join(root, "tools", "make_history_page.py"), "--check"]).returncode == 0
    site = os.path.join(root, "deploy", "testersite", "site")
    for page in ("index.html", "bug.html", "idea.html"):
        with open(os.path.join(site, page), encoding="utf-8") as f:
            ok = ok and 'href="/history.html"' in f.read()
    with open(os.path.join(root, "deploy", "testersite", "service", "install.sh"), encoding="utf-8") as f:
        ok = ok and "history.html" in f.read()
    with open(os.path.join(site, "history.html"), encoding="utf-8") as f:
        page = f.read()
    ok = ok and "github.com" not in page and "HannibalSpecter" not in page
    print(("ok   " if ok else "FAIL ") + "history page up to date, linked, installed, no outside links, no admin name")
    return ok


def check_wiki():
    # The Game Wiki (tools/make_wiki.py) matches its notes and the data, the front page and install.sh carry it, and no page links out.
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    ok = subprocess.run([sys.executable, os.path.join(root, "tools", "make_wiki.py"), "--check"]).returncode == 0
    site = os.path.join(root, "deploy", "testersite", "site")
    with open(os.path.join(site, "index.html"), encoding="utf-8") as f:
        ok = ok and 'href="/wiki/"' in f.read()
    with open(os.path.join(root, "deploy", "testersite", "service", "install.sh"), encoding="utf-8") as f:
        ok = ok and "site/wiki/files.txt" in f.read()
    wiki = os.path.join(site, "wiki")
    with open(os.path.join(wiki, "files.txt"), encoding="utf-8") as f:
        names = f.read().split()
    for name in names:
        ok = ok and os.path.exists(os.path.join(wiki, name))
        if name.endswith((".html", ".json", ".js", ".css")):
            with open(os.path.join(wiki, name), encoding="utf-8") as f:
                text = f.read()
            ok = ok and "github" not in text.lower() and "http://" not in text and "https://" not in text and "HannibalSpecter" not in text
    with open(os.path.join(wiki, "index.html"), encoding="utf-8") as f:
        ok = ok and 'href="/history.html"' in f.read()
    sys.path.insert(0, os.path.join(root, "tools"))
    import make_wiki
    for bad in ("see github", "PR #12", "hannibalshouse.duckdns.org", "data/items.json", "ask the coordinator"):
        try:
            make_wiki.refuse("test", bad)
            ok = False
        except SystemExit:
            pass
    print(("ok   " if ok else "FAIL ") + "game wiki up to date, linked, installed, every listed file there, no outside links")
    return ok


if __name__ == "__main__":
    sys.exit(main() or (0 if check_weeks() and check_money() and check_history() and check_wiki() else 1))
