// The weekly bug and idea contest (Dave 1 Dec 2026): the front page's banner text, the "How the contest works" popup, and the
// table's weekly window (set in service/reports.py, week_bounds). ALL the contest wording is in CONTEST below; change it here and nowhere else.
(function () {
  "use strict";

  var CONTEST = {
    title: "The Bug and Idea Contest",
    tagline: "$35 CAD (about $25 USD) shared every week among everyone who sends in bugs and ideas.",
    // First week: from 1 December to Tuesday 8 December, 10 PM Halifax time.
    sections: [
      ["How to enter", [
        "Send one bug or one idea per entry, with the Submit a bug or Suggest an idea buttons on this page.",
        "Found a bug someone else already reported? Report it too. Your report confirms the bug, and it counts. We are all friends here, so we trust your honesty.",
        "Reporting your own bug again does not count twice: only your first report of it counts.",
        "Every Tuesday evening the week's entries are reviewed before the tally. Repeats, junk and fake reports are taken out.",
        "Every entry still goes to the team, exactly as before."
      ]],
      ["How it pays", [
        "Each week there is a prize pool of $35 CAD (about $25 USD).",
        "The pool is shared by everyone who entered that week, by their share of the week's entries. Example: two players send in 25 each, and each gets half. If three players send 50, 30 and 20, they get 50%, 30% and 20%.",
        "The week closes and winnings are tallied every Tuesday at 10 PM Halifax time. The first week ends Tuesday 8 December.",
        "The contest table on this page starts fresh each week and shows each player's share of the week so far. The all-time table below it keeps every bug and idea you have ever sent."
      ]],
      ["Your balance", [
        "Winnings stay on your Dynasty balance and build up week after week. Your balance shows by your name at the top of the page.",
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
      dlg.addEventListener("click", function (ev) {
        var r = dlg.getBoundingClientRect();
        if (ev.target === dlg && (ev.clientX < r.left || ev.clientX > r.right || ev.clientY < r.top || ev.clientY > r.bottom)) {
          if (dlg.close) dlg.close(); else dlg.removeAttribute("open");
        }
      });
    }
  }

  document.addEventListener("DOMContentLoaded", function () { fill(); });
})();
