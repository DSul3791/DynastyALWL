# The tester site: front page, bug and idea forms, high scores

Dave asked on 23 Nov 2026 for his own tester pages on his web server, https://hannibalshouse.duckdns.org/ (Caddy in Docker on
dell-gameserver-01, container `game-web`, login for four testers over the whole site). The front page has three boxes: **Download
latest** (with the build number), **Submit a bug** and **Suggest an idea**, and a **high-score table** under them: every tester, bugs
reported, ideas, total score, sortable by any column. Testers need no GitHub account: the site files each report as an issue on
[DynastyALWL-QA](https://github.com/DSul3791/DynastyALWL-QA/issues) under their login name. Nothing is reported from inside the game.

**Status: tested in the cloud only** (`tools/test_tester_site_caddy.sh`: a copy of the server's set-up with Caddy, the login and a fake GitHub). Not yet run on Dave's server.

The rest of the site (the game zip, `/download/`, `images/hero.jpg`, `fonts/`, `latest.json`) comes from the packaging side: `tools/make_testplayers_site.ps1` builds the whole site folder, these pages included, and writes `latest.json`; `deploy/testplayers/SERVER.md` copies it up and runs this install once (#1621). Without `latest.json` the Build box is simply empty and the tester types it.

## How it works

| Part | Where | What it does |
|---|---|---|
| `site/index.html`, `bug.html`, `idea.html`, `css/`, `js/` | `/data/game-web/site/` | The pages. The build number comes from `/latest.json` (written by `tools/make_testplayers_site.ps1`). |
| `service/reports.py` | `/data/game-web/reports/`, container `dynasty-reports` | Takes a form, saves it, files the GitHub issue, keeps the counts. Python's standard library only, in the stock `python:3.12-alpine` image. |
| one `reverse_proxy` block | `/data/game-web/config/Caddyfile` | Sends `/api/...` to the service with the tester's login name. |

- **Sign-in (Dave 5 Dec 2026, `docs/RULINGS.md` R-SITE-OWN-PASSWORD):** each tester has their own password, kept by the service
  as a salted hash in `reports.db` (table `accounts`; never the password itself). Anyone not signed in is sent to `/login.html`.
  At the first sign-in with the starting password Dave set, every page sends the tester to `/password.html` to choose their own
  (the same one is allowed). A click on your name, top right, opens `/account.html`: username, credit balance (the contest balance
  the service already keeps: `tally` and `payout` below), Change password (asks the current one), My bugs and My ideas (popups of
  your own reports, no links off the site) and Sign out. Five wrong passwords for one name: it waits ten minutes. Sessions last 30
  days in a cookie only the site can read.
- **Who sent it:** Caddy asks the service about every page and call (`forward_auth` to `/api/auth`), then sends the login name in
  its own header, after removing any header of that name the browser sent. The service has no port on the server; only Caddy can
  reach it. So nobody can post as somebody else.
- **Never lost:** every report is saved on the server before it goes to GitHub. If GitHub cannot be reached (or the token is wrong),
  the report waits and is sent every two minutes until it gets through. It counts on the high-score table straight away.
- **The forms** are as short as possible (Dave: "ridiculously simple"): bug = Build (filled in), Short title, What happened, Attach files; idea = Build, Short title, Your idea. **The issue** uses the GitHub forms' headings for those boxes, "Sent from the tester site by **name**", and the
  labels `bug` or `idea` plus `tester-site`. A game log or crash report is posted as comments under the issue (the last 360,000
  characters, where the crash is). Screenshots stay on the server and the issue links to them (log in to see them).
- **Limits:** 20 reports per tester per hour, 30 MB per report, 4 pictures of 8 MB, 20,000 characters per box. An `@name` in a
  report does not notify anyone on GitHub. Forms only send from the site's own pages.
- **Score:** total = bugs + ideas, one point each. Default order: highest total first; equal totals (everyone at zero, too)
  alphabetical by name. All the testers in the Caddyfile's login list show, even at zero.
- **Service down:** the front page still shows the boxes and the download; the table says the scores are resting.

## Install (Dave, about 10 minutes, once)

### 1. Make the GitHub token (in a browser)

1. Open https://github.com/settings/personal-access-tokens/new (GitHub, Settings, Developer settings, Fine-grained tokens, Generate new token).
2. **Token name:** `Dynasty tester site`. **Expiration:** the longest it offers (a year, or "No expiration" if your account allows it).
3. **Repository access:** *Only select repositories*, then pick **DSul3791/DynastyALWL-QA** only.
4. **Permissions:** *Repository permissions*, **Issues: Read and write**. Leave everything else as it is (Metadata: Read-only is added by itself).
5. **Generate token** and copy it (it starts with `github_pat_`). Keep the page open until step 2 is done. Do not paste it anywhere else.

### 2. Install on the server (one paste)

Log in to the server (`ssh dave@dell-gameserver-01` from PowerShell) and paste:

```
sudo mkdir -p /data/game-web/reports && cd /data/game-web/reports && sudo curl -fsSLO https://raw.githubusercontent.com/DSul3791/DynastyALWL/dev/deploy/testersite/service/install.sh && sudo bash install.sh
```

When it asks, paste the token and press Enter (nothing shows while you paste). Then it asks for a **starting password for each
tester** (their current one is fine; nothing shows while you type; Enter alone skips one): they choose their own at their first
sign-in. It prints its steps and ends with **DONE**.
If it says **STOPPED**, it tells you why, and anything it changed in Caddy is put back as it was. Send the message to Claude.

What it changes: it adds `/data/game-web/reports/` (the service, the token readable only by root, the reports), copies the pages
into the site folder (the old `index.html` is kept as `index.before-reports.html`), and changes the Caddyfile (the old one is
kept as `Caddyfile.before-reports`): the /api/ block, and the sign-in, which takes Caddy's own `basic_auth` login out and puts the
service's check in its place. If no tester has a starting password yet it stops before that, and Caddy's login stays as it was.
The HTTPS certificate and Caddy's `compose.yaml` are not touched; `reports.db` keeps every report and balance.

### 3. Check (in a browser)

After the sign-in change (5 Dec 2026), check this first: open https://hannibalshouse.duckdns.org/ in a private window. It must show the **Sign in** page, not the front page. If it shows the front page or an error, put Caddy's login back (Later, "Back to Caddy's own login") and send the message to Claude.

1. Open https://hannibalshouse.duckdns.org/ and log in. The three boxes show the build number, and the high-score table shows all four testers at 0.
2. Press **Submit a bug**, fill in a test bug and send it. It should answer "Thank you, it is in!" with your score, and three
   buttons: Submit Bug, Suggest Idea, Home. (Dave 23 Nov: no link to GitHub anywhere on the tester pages.)
3. Open https://github.com/DSul3791/DynastyALWL-QA/issues yourself: the new issue says it was sent by your login name. Close it on GitHub, then take it off the table:
   `sudo docker exec dynasty-reports python /app/reports.py list`, then `sudo docker exec dynasty-reports python /app/reports.py remove <id>`.

## Later

- **Update the pages or the service:** run the same paste again. It keeps the token, the reports and the Caddy change.
- **Weekly contest (Dave 1 Dec 2026):** the table shows this week's entries and each player's share; weeks close Tuesdays 10 PM
  Halifax (first week ends 8 Dec). Admins (`ADMINS`, default HannibalSpecter) still file to GitHub but never count or show. Tuesday
  review: `sudo docker exec dynasty-reports python /app/reports.py week` lists every entry of the week with its id and issue link;
  take out a repeat, junk or fake one with `... reports.py remove <id>` and run `week` again for the final shares. Contest wording:
  `site/js/contest.js`. Balances (CAD, kept by the service): the timer below runs it at 10 PM; by hand, `... reports.py tally <Tuesday's date, YYYY-MM-DD>` splits
  the $35 CAD by share and adds it to each balance, once per week; `... reports.py payout <login> <CAD>` records a payout;
  `... reports.py balances` lists them. Each player sees only their own "Balance" by their name (USD players and the rate:
  `USD_PLAYERS`, `CAD_PER_USD` in reports.py).
- **Weekly close by itself (Dave 29 Dec 2026):** a systemd timer on the server runs `week`, `tally` and `balances` for the week that
  closed, every Tuesday at 22:00:30 Halifax, into `/data/game-web/reports/contest_tally.log`. Install or update it once:
  `cd /data/game-web/reports && sudo curl -fsSLO https://raw.githubusercontent.com/DSul3791/DynastyALWL/NPCs_Useful_Branch/deploy/testersite/service/contest_timer.sh && sudo bash contest_timer.sh`.
  A `remove` must now happen before Tuesday 10 PM. A missed run (server off) runs at the next start; a week is never paid twice.
  `sudo bash contest_timer.sh check` shows the week a run now would close; `sudo systemctl disable --now dynasty-contest-tally.timer` stops it.
- **A new build:** nothing to do here. The packaging script's `latest.json` gives the new number.
- **New token** (when the old one runs out; GitHub emails you first): `sudo rm /data/game-web/reports/github_token`, then the same paste.
  Reports sent meanwhile wait and go through once the new token is in.
- **A new tester, or a tester who forgot their password:** `sudo docker exec -it dynasty-reports python /app/reports.py setpass <login>`
  and type a starting password; they choose their own at the next sign-in. `... reports.py users` lists the logins, `... reports.py
  deluser <login>` removes one (their reports and balance stay).
- **Back to Caddy's own login** (if the sign-in ever misbehaves): `sudo cp /data/game-web/config/Caddyfile.before-reports
  /data/game-web/config/Caddyfile` and `sudo docker exec game-web caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile`.
- **See what happened:** `sudo docker logs --tail 50 dynasty-reports` and `sudo docker exec dynasty-reports python /app/reports.py list`.
- **Stop it:** `cd /data/game-web/reports && sudo docker compose down`. The pages then say the scores are resting; reports cannot be sent.
- **Back-up:** the reports are in `/data/game-web/reports/data/reports.db`; every one is also on GitHub.

## By hand (only if install.sh stops at step 6)

Inside the `hannibalshouse.duckdns.org { ... }` block of `/data/game-web/config/Caddyfile`, just above `file_server browse`:

```
	@signin_locked not path /login.html /api/login /api/health /css/* /js/* /fonts/* /art/* /latest.json /history.json /downloads/*
	route {
		request_header -X-Dynasty-User
		forward_auth @signin_locked dynasty-reports:8080 {
			uri /api/auth
			copy_headers X-Dynasty-User
		}
	}
	reverse_proxy /api/* dynasty-reports:8080 {
		header_up -Authorization
	}
```

and take out the `basic_auth { ... }` block (only after `reports.py users` shows the testers with starting passwords).

Then `sudo docker exec game-web caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile` and the same with `reload`.

## For developers

- `python3 tools/test_tester_site.py` checks the service against a fake GitHub (no network, no Docker).
- `sudo bash tools/test_tester_site_caddy.sh` checks install.sh against Caddy with a login and a fake GitHub (needs Docker).
- `install.sh` takes `SOURCE=<a local deploy/testersite folder>` instead of downloading, `BRANCH=<branch>` to download another
  branch, and keeps any extra line in `.env` (the cloud test sets `GITHUB_API` to a fake GitHub container there).
- The front page reads `/latest.json` at load, so it needs no filling in per build. If Caddy's `templates` is on for `/`
  (install.sh adds it, or SERVER.md step 3 by hand) the login name is filled in by Caddy; otherwise the page asks `/api/me`.
