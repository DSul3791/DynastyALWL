// Game Wiki search (tools/make_wiki.py writes /wiki/search.json; this file is written by hand). Every word typed must appear.
(function () {
  "use strict";
  var q = document.getElementById("wiki-q"), list = document.getElementById("wiki-hits"), data = null, LABEL = { now: "In game", next: "Next build", coming: "Coming" };
  var menu = document.querySelector(".menu");
  if (menu && window.matchMedia("(min-width: 821px)").matches) menu.open = true;   // the topic list is folded away only on a phone
  if (!q || !list) return;
  function load() {
    if (data) return data;
    data = fetch("/wiki/search.json", { credentials: "same-origin" }).then(function (r) { return r.json(); })
      .then(function (j) { return j.map(function (s) { s.l = (s.t + " " + (s.s || "") + " " + s.x).toLowerCase(); return s; }); })
      .catch(function (err) { data = null; throw err; });
    return data;
  }
  function el(tag, text) { var e = document.createElement(tag); if (text != null) e.textContent = text; return e; }
  function show() {
    var words = q.value.toLowerCase().split(/\s+/).filter(Boolean);
    list.textContent = "";
    if (!words.length) { list.hidden = true; return; }
    var asked = q.value;
    load().then(function (all) {
      if (q.value !== asked) return;   // a newer search is on its way
      var hits = all.filter(function (s) { return words.every(function (w) { return s.l.indexOf(w) >= 0; }); }).slice(0, 40);
      list.textContent = "";
      if (!hits.length) { var n = el("li", "Nothing found."); n.className = "none"; list.appendChild(n); }
      hits.forEach(function (s) {
        var li = el("li"), a = el("a"), x = s.x.length > 140 ? s.x.slice(0, 137) + "..." : s.x;
        a.href = s.u;
        a.appendChild(el("b", s.t + (s.s && s.s !== s.t ? " › " + s.s : "") + (s.g ? " · " + LABEL[s.g] : "")));
        a.appendChild(document.createTextNode(x));
        a.addEventListener("click", function () { list.hidden = true; });
        li.appendChild(a); list.appendChild(li);
      });
      list.hidden = false;
    }).catch(function () { list.textContent = ""; list.appendChild(el("li", "Search is not available right now.")); list.hidden = false; });
  }
  q.addEventListener("input", show);
  q.addEventListener("keydown", function (ev) { if (ev.key === "Escape") { q.value = ""; show(); } });
  document.addEventListener("click", function (ev) { if (!ev.target.closest || !ev.target.closest(".search")) list.hidden = true; });
}());
