// Sign-in, choose-a-password and account pages (Dave 5 Dec 2026, R-SITE-OWN-PASSWORD; deploy/testersite/INSTALL.md).
(function () {
  "use strict";
  function $(sel) { return document.querySelector(sel); }
  function say(text) { var e = $("#error"); if (e) e.textContent = text || ""; }
  function post(url, data) {
    return fetch(url, { method: "POST", credentials: "same-origin", headers: { "Content-Type": "application/json", "X-Dynasty-Form": "1" },
                        body: JSON.stringify(data) }).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (j) { j._ok = r.ok; return j; });
    });
  }
  function getJSON(url) {
    return fetch(url, { credentials: "same-origin", cache: "no-store" }).then(function (r) {
      if (!r.ok) throw new Error(r.status);
      return r.json();
    });
  }
  function samePair(form) {
    if (form.new.value !== form.again.value) { say("The two new passwords are not the same."); return false; }
    return true;
  }

  var signin = $("#signin");
  if (signin) signin.addEventListener("submit", function (ev) {
    ev.preventDefault();
    say("");
    post("/api/login", { user: signin.user.value, password: signin.password.value }).then(function (j) {
      if (!j._ok) { say(j.error || "Could not sign in."); signin.password.value = ""; return; }
      location.href = j.must_change ? "/password.html" : "/";
    }).catch(function () { say("The site did not answer. Try again in a minute."); });
  });

  var choose = $("#choose");
  if (choose) choose.addEventListener("submit", function (ev) {
    ev.preventDefault();
    if (!samePair(choose)) return;
    post("/api/password", { "new": choose.new.value }).then(function (j) {
      if (!j._ok) { say(j.error || "Could not save it."); return; }
      location.href = "/";
    }).catch(function () { say("The site did not answer. Try again in a minute."); });
  });

  // Top bar (Dave 15 Dec 2026): the login name on the right opens the account page.
  var who = $(".topbar .who");
  if (who) getJSON("/api/me").then(function (j) {
    var a = document.createElement("a");
    a.className = "me"; a.href = "/account.html"; a.title = "Your account"; a.textContent = j.user || "";
    who.appendChild(a);
  }).catch(function () {});

  if (!$("#acct-user")) return;
  getJSON("/api/me").then(function (j) {
    $("#acct-user").textContent = j.user;
    var b = j.balance;
    $("#acct-balance").textContent = b ? "$" + b.amount + (b.currency ? " " + b.currency : "") : "None (admin)";
  }).catch(function () { say("Could not load your account. Try again in a minute."); });

  var change = $("#change");
  $("#show-change").addEventListener("click", function () { change.hidden = !change.hidden; if (!change.hidden) change.current.focus(); });
  change.addEventListener("submit", function (ev) {
    ev.preventDefault();
    if (!samePair(change)) return;
    post("/api/password", { current: change.current.value, "new": change.new.value }).then(function (j) {
      if (!j._ok) { say(j.error || "Could not save it."); return; }
      change.reset();
      change.hidden = true;
      say("Your new password is saved.");
    }).catch(function () { say("The site did not answer. Try again in a minute."); });
  });

  $("#signout").addEventListener("click", function () {
    post("/api/logout", {}).then(function () { location.href = "/login.html"; });
  });

  // My bugs / My ideas: a popup of everything you have sent (own reports only; no links off the site).
  document.querySelectorAll("[data-mine]").forEach(function (btn) {
    btn.addEventListener("click", function () {
      var kind = btn.getAttribute("data-mine");
      var list = $("#mine-list");
      $("#mine-title").textContent = kind === "bug" ? "My bugs" : "My ideas";
      list.textContent = "Loading…";
      $("#mine").showModal();
      getJSON("/api/mine?kind=" + kind).then(function (j) {
        list.textContent = "";
        if (!j.reports.length) { list.textContent = kind === "bug" ? "No bugs sent yet." : "No ideas sent yet."; return; }
        j.reports.forEach(function (r) {
          var li = document.createElement("li");
          li.textContent = r.title.replace(/^\[(Bug|Idea)\] /, "");
          var small = document.createElement("small");
          small.textContent = r.created.slice(0, 10) + " · " + r.status;
          li.appendChild(small);
          list.appendChild(li);
        });
      }).catch(function () { list.textContent = "Could not load them. Try again in a minute."; });
    });
  });
})();
