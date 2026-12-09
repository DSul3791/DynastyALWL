// The tester site's small script (deploy/testersite): login name, latest build, the sortable high-score table, sending forms.
// The front page still works with the report service down: the download box and the links stay, the table says so.
(function () {
  "use strict";
  var me = "";
  // Admins (Dave 1 Dec 2026): their reports still go to GitHub but never show or count on the high scores or the latest list.
  var ADMINS = ["hannibalspecter"];
  function isAdmin(name) { return ADMINS.indexOf(String(name || "").toLowerCase()) >= 0; }

  function $(sel) { return document.querySelector(sel); }
  function el(tag, cls, text) { var e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }
  function getJSON(url) {
    return fetch(url, { credentials: "same-origin", cache: "no-store" }).then(function (r) {
      if (!r.ok) throw new Error(url + " " + r.status);
      return r.json();
    });
  }

  // Login name, top right. Caddy's templates may already have filled it in; otherwise ask the service.
  // Login name and the player's own contest balance (Dave 1 Dec 2026: "Balance: $x.xx" by the name; admins have none).
  function showWho() {
    var who = $(".who");
    var filled = who && who.textContent.trim();
    if (filled && filled.indexOf("{") < 0) me = filled;
    return getJSON("/api/me").then(function (j) {
      me = j.user || me;
      if (!who) return;
      who.textContent = "";
      // Dave 5 Dec 2026: a click on your name opens your account page.
      var link = el("a", "me", me);
      link.href = "/account.html";
      link.title = "Your account";
      who.appendChild(link);
      if (me && !isAdmin(me)) {
        var b = j.balance || { amount: "0.00", currency: "" };
        who.appendChild(el("span", "bal", "Balance: $" + b.amount + (b.currency ? " " + b.currency : "")));
      }
    }).catch(function () { if (who && !filled) who.textContent = ""; });
  }

  // Latest build: the download box and the forms' Build boxes.
  function showBuild() {
    return getJSON("/latest.json").then(function (j) {
      document.querySelectorAll("[data-build]").forEach(function (e) { e.textContent = "Build " + j.build + (j.size_mb ? " · " + j.size_mb + " MB" : ""); });
      document.querySelectorAll("input[name=build]").forEach(function (e) { if (!e.value) e.value = "Build " + j.build; });
    }).catch(function () {});
  }

  // ---------------------------------------------------------------- high scores
  // Default order (Dave 23 Nov): highest total first; equal totals, everyone at zero included, alphabetical by name.
  var players = [], sortKey = "total", sortDir = -1;

  function drawScores() {
    var tbody = $("#scores tbody");
    if (!tbody) return;
    players.sort(function (a, b) {
      var x = a[sortKey], y = b[sortKey];
      if (sortKey === "user") return sortDir * x.toLowerCase().localeCompare(y.toLowerCase());
      return sortDir * (x - y) || (b.total - a.total) || a.user.toLowerCase().localeCompare(b.user.toLowerCase());
    });
    var ranked = players.slice().sort(function (a, b) { return b.total - a.total; });
    var top = Math.max(1, ranked.length ? ranked[0].total : 1);
    var weekTotal = players.reduce(function (n, p) { return n + p.total; }, 0);
    tbody.textContent = "";
    players.forEach(function (p) {
      var tr = el("tr", p.user === me ? "me" : "");
      var rank = ranked.filter(function (q) { return q.total > p.total; }).length + 1;
      tr.appendChild(el("td", "rank", p.total > 0 ? String(rank) : "–"));
      tr.appendChild(el("td", "player", p.user));
      tr.appendChild(el("td", "", String(p.bugs)));
      tr.appendChild(el("td", "", String(p.ideas)));
      tr.appendChild(el("td", "total", (weekTotal ? Math.round(1000 * p.total / weekTotal) / 10 : 0) + "%"));
      var bar = el("td", "bar"), track = el("div", "track");
      track.title = p.user + ": " + p.bugs + " bugs, " + p.ideas + " ideas this week";
      if (p.bugs) { var b = el("span", "b"); b.style.width = (p.bugs / top * 100) + "%"; track.appendChild(b); }
      if (p.ideas) { var i = el("span", "i"); i.style.width = (p.ideas / top * 100) + "%"; track.appendChild(i); }
      bar.appendChild(track);
      tr.appendChild(bar);
      tbody.appendChild(tr);
    });
    document.querySelectorAll("#scores th[data-key]").forEach(function (th) {
      if (th.dataset.key === sortKey) th.setAttribute("aria-sort", sortDir < 0 ? "descending" : "ascending");
      else th.removeAttribute("aria-sort");
    });
  }

  // All-time table (Dave 1 Dec): every bug and idea ever sent, highest total first. Hidden when the service does not send it.
  function drawAllTime(list) {
    var tbody = $("#alltime tbody");
    if (!tbody || !list) return;
    list = list.filter(function (p) { return !isAdmin(p.user); });
    tbody.textContent = "";
    list.forEach(function (p) {
      var tr = el("tr", p.user === me ? "me" : "");
      var rank = list.filter(function (q) { return q.total > p.total; }).length + 1;
      tr.appendChild(el("td", "rank", p.total > 0 ? String(rank) : "–"));
      tr.appendChild(el("td", "player", p.user));
      tr.appendChild(el("td", "", String(p.bugs)));
      tr.appendChild(el("td", "", String(p.ideas)));
      tr.appendChild(el("td", "total", String(p.total)));
      tbody.appendChild(tr);
    });
    $("#alltime-panel").hidden = !list.length;
  }

  // Contest Winners (Dave 8 Dec): Date, Name, Winnings, Total All-Time Winnings; newest week on top, most to least.
  // The service sends each amount already in the player's own currency (USD for the American testers, else CAD).
  function drawWinners(list) {
    var tbody = $("#winners tbody");
    if (!tbody || !list) return;
    tbody.textContent = "";
    list.forEach(function (w) {
      var tr = el("tr", w.user === me ? "me" : ""), when;
      try { when = new Date(w.date).toLocaleDateString("en-CA", { timeZone: "America/Halifax", year: "numeric", month: "short", day: "numeric" }); }
      catch (e) { when = String(w.date).slice(0, 10); }
      tr.appendChild(el("td", "", when));
      tr.appendChild(el("td", "player", w.user));
      tr.appendChild(el("td", "", w.winnings));
      tr.appendChild(el("td", "total", w.total));
      tbody.appendChild(tr);
    });
    $("#winners-panel").hidden = !list.length;
  }

  function showScores() {
    var table = $("#scores");
    if (!table) return;
    document.querySelectorAll("#scores th[data-key] button").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var key = btn.parentNode.dataset.key;
        if (key === sortKey) sortDir = -sortDir; else { sortKey = key; sortDir = key === "user" ? 1 : -1; }
        drawScores();
      });
    });
    getJSON("/api/scores").then(function (j) {
      players = (j.players || []).filter(function (p) { return !isAdmin(p.user); });
      drawScores();
      var note = $("#scores-note");
      if (note) note.textContent = j.waiting ? j.waiting + " report(s) saved and waiting to reach GitHub." : "";
      var wk = $("#week-note");
      if (wk && j.week) {
        var end = new Date(j.week.end), when;
        try { when = end.toLocaleString("en-CA", { timeZone: "America/Halifax", weekday: "long", day: "numeric", month: "long", hour: "numeric", minute: "2-digit" }); }
        catch (e) { when = end.toLocaleString(); }
        wk.textContent = "Week ends " + when + " Halifax time · " + j.week.total + " entries so far";
      }
      drawWinners(j.winners);
      drawAllTime(j.alltime);
      var list = $("#recent");
      if (list && j.recent && j.recent.length) {
        list.textContent = "";
        j.recent.filter(function (r) { return !isAdmin(r.user); }).forEach(function (r) {
          var li = el("li");
          li.appendChild(el("span", "tag", r.kind === "bug" ? "BUG" : "IDEA"));
          var t = el("span", "t");
          var title = (r.title || "").replace(/^\[(Bug|Idea)\]\s*/, "");
          t.textContent = title;
          li.appendChild(t);
          li.appendChild(el("span", "by", r.user));
          list.appendChild(li);
        });
        $("#recent-panel").hidden = !list.children.length;
      }
    }).catch(function () {
      var tbody = $("#scores tbody");
      tbody.textContent = "";
      var tr = el("tr"), td = el("td", "player", "The scores are resting for a moment. Downloads and the links above still work.");
      td.colSpan = 6;
      tr.appendChild(td);
      tbody.appendChild(tr);
    });
  }

  // ---------------------------------------------------------------- the bug and idea forms
  function wireForm() {
    var form = $("form[data-kind]");
    if (!form) return;
    var out = $("#result"), btn = form.querySelector("button[type=submit]");
    form.addEventListener("submit", function (ev) {
      ev.preventDefault();
      out.className = "result"; out.textContent = "";
      btn.disabled = true; btn.textContent = "Sending…";
      fetch("/api/" + form.dataset.kind, {
        method: "POST", body: new FormData(form), credentials: "same-origin", headers: { "X-Dynasty-Form": "1" }
      }).then(function (r) {
        return r.json().catch(function () { return { error: "The site answered " + r.status + "." }; }).then(function (j) { j._ok = r.ok; return j; });
      }).then(function (j) {
        if (!j._ok) throw new Error(j.error || "Something went wrong.");
        out.className = "result ok";
        out.appendChild(el("strong", "", "Thank you, it is in!"));
        if (j.score && !isAdmin(me)) out.appendChild(el("span", "big", "This week: " + j.score.total + " entries" +
          (j.score.share != null ? ", " + j.score.share + "% of the pool so far" : "")));
        // Dave 23 Nov: three buttons, and no link to GitHub anywhere on the tester pages.
        var links = el("div", "after");
        [["Submit Bug", "/bug.html"], ["Suggest Idea", "/idea.html"], ["Home", "/"]].forEach(function (b) {
          var a = el("a", "button small", b[0]); a.href = b[1]; links.appendChild(a);
        });
        out.appendChild(links);
        form.hidden = true;
      }).catch(function (e) {
        out.className = "result bad";
        out.textContent = (e && e.message && e.message !== "Failed to fetch") ? e.message
          : "The report service did not answer. Your text is still here; try again in a minute.";
      }).then(function () { btn.disabled = false; btn.textContent = btn.dataset.label; });
    });
  }

  document.addEventListener("DOMContentLoaded", function () {
    showBuild();
    wireForm();
    showWho().then(showScores);
  });
})();
