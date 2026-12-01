// The weekly bug and idea contest (Dave 1 Dec 2026): the front page's banner text, the "How the contest works" popup, and the
// optional balances list. ALL the contest wording is in CONTEST below; change it here and nowhere else.
// Balances: Dave keeps /balances.json on his web server himself, beside index.html (it is not shipped with the site, so a new
// release never overwrites it). Shape: {"updated": "Tuesday 2 December", "balances": {"PlayerName": "$4.20 CAD", ...}}.
// No file = no balances panel.
(function () {
  "use strict";

  var CONTEST = {
    title: "The Bug and Idea Contest",
    tagline: "$35 CAD (about $25 USD) shared every week among everyone who sends in bugs and ideas.",
    sections: [
      ["How to enter", [
        "Send one bug or one idea per entry, with the Submit a bug or Suggest an idea buttons on this page.",
        "Found a bug someone else already reported? Report it too. A second report confirms the bug, and it counts. We are all friends here, so we trust your honesty.",
        "Every entry still goes to the team, exactly as before."
      ]],
      ["How it pays", [
        "Each week there is a prize pool of $35 CAD (about $25 USD).",
        "The pool is shared by everyone who entered that week, by their share of the week's entries. Example: two players send in 25 each, and each gets half. If three players send 50, 30 and 20, they get 50%, 30% and 20%.",
        "The week closes and winnings are tallied every Tuesday at 10 PM Halifax time."
      ]],
      ["Your balance", [
        "Winnings stay on your Dynasty balance and build up week after week.",
        "Ask for a payout any time: cash by PayPal, or Steam or another online purchase that can be paid with PayPal."
      ]],
      ["How long", [
        "The contest runs every week until we say it ends."
      ]]
    ]
  };

  function $(sel) { return document.querySelector(sel); }
  function el(tag, cls, text) { var e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }

  function fill() {
    document.querySelectorAll('[data-contest="title"]').forEach(function (e) { e.textContent = CONTEST.title; });
    document.querySelectorAll('[data-contest="tagline"]').forEach(function (e) { e.textContent = CONTEST.tagline; });
    var body = $('[data-contest="body"]');
    if (body) {
      body.textContent = "";
      CONTEST.sections.forEach(function (s) {
        body.appendChild(el("h3", "", s[0]));
        var ul = el("ul");
        s[1].forEach(function (line) { ul.appendChild(el("li", "", line)); });
        body.appendChild(ul);
      });
    }
    var dlg = $("#contest"), open = $("#contest-open");
    if (dlg && open) {
      open.addEventListener("click", function () {
        if (dlg.showModal) dlg.showModal(); else dlg.setAttribute("open", "");
      });
      // A click on the dark area outside the popup closes it too.
      dlg.addEventListener("click", function (ev) { if (ev.target === dlg) dlg.close ? dlg.close() : dlg.removeAttribute("open"); });
    }
  }

  function balances() {
    var panel = $("#balances-panel");
    if (!panel) return;
    fetch("/balances.json", { credentials: "same-origin", cache: "no-store" }).then(function (r) {
      if (!r.ok) throw new Error("none");
      return r.json();
    }).then(function (j) {
      var list = $("#balances"), names = Object.keys(j.balances || {});
      if (!names.length) return;
      names.sort(function (a, b) { return a.toLowerCase().localeCompare(b.toLowerCase()); });
      list.textContent = "";
      names.forEach(function (n) {
        var li = el("li");
        li.appendChild(el("span", "t", n));
        li.appendChild(el("span", "by", String(j.balances[n])));
        list.appendChild(li);
      });
      if (j.updated) $("#balances-updated").textContent = "Tallied " + j.updated;
      panel.hidden = false;
    }).catch(function () {});
  }

  document.addEventListener("DOMContentLoaded", function () { fill(); balances(); });
})();
