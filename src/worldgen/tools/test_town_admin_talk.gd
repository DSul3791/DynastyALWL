extends SceneTree

# Tom shows an admin the town ledger and the work list (Dave 24 Dec 2026; src/stream/town_admin_talk.gd): the two choices on Tom's first
# page with the condition admin, the pages through the {"board": what} effect, the rows, the paging, and no page for a key that is no admin.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_admin_talk.gd

const TownScript := preload("res://src/stream/server_town.gd")
const AdminTalk := preload("res://src/stream/town_admin_talk.gd")
const DIR := "user://test_town_admin_talk"
const DAY := 86400.0

var failures: int = 0
var clock: float = 0.0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp", "town_ledger.csv"]:
		DirAccess.remove_absolute(DIR.path_join(f))

	clock = 300.0 * DAY + 9.0 * 3600.0
	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	var today: int = town._day(clock)
	var t: Dictionary = {"id": "ad", "name": "Ashby", "staff": ["ad_tom", "ad_w"], "funds_copper": 412, "log": [], "hall": null, "x": 0.0, "z": 0.0,
		"ledger": [[today - 2, "Ivo", 30, 20, 2], [today - 1, "Ivo", 44, 20, 5]], "jobs": []}

	for k in 12:
		t["jobs"].append({"id": "ad_road%d" % k, "kind": "road", "name": "Sea Lane %d" % (k + 1), "state": "open", "workers": [], "after": [], "prio": 100 + k})

	t["jobs"][3]["prio"] = 5   # out of list order: shown first
	t["jobs"][3]["state"] = "working"
	t["jobs"][3]["workers"] = ["ad_w"]
	t["jobs"][4]["needs"] = [["copper_nails", 40]]
	t["jobs"][5]["parked"] = true
	t["jobs"].append({"id": "ad_done", "kind": "path", "name": "the square's path", "state": "done", "workers": [], "after": [], "prio": 0})
	town.towns = [t]
	town.staff = {"ad_tom": {"id": "ad_tom", "town": "ad", "name": "Tom", "role": "manager"}, "ad_w": {"id": "ad_w", "town": "ad", "name": "Ivo", "role": "worker"}}

	# 1. The choices: on Tom's first page, before "Goodbye.", each with the condition admin; not on a worker's.
	town.dialogue = TreeSink.new()
	town._talk = {"manager": {"roots": [{"node": "post"}], "nodes": {"post": {"text": "Hi.", "choices": [{"text": "About?", "goto": "post"}, {"text": "Goodbye.", "goto": "bye"}]},
		"bye": {"text": "Bye.", "end": true}}}, "worker": {"roots": [{"node": "post"}], "nodes": {"post": {"text": "Hi.", "choices": [{"text": "Goodbye.", "goto": "bye"}]},
		"bye": {"text": "Bye.", "end": true}}}}
	town._add_talk(town.staff["ad_tom"])
	town._add_talk(town.staff["ad_w"])
	var tree: Dictionary = town.dialogue.trees.get("ad_tom", {})
	var post: Array = tree.get("nodes", {}).get("post", {}).get("choices", [])
	var texts: Array = post.map(func(c): return str(c["text"]))
	var books_c: Array = post.filter(func(c): return str(c["text"]) == "Show me the town books.")
	check(texts.find("Show me the town books.") == texts.size() - 2 and str(texts.back()) == "Goodbye.", "Tom's first page: one admin choice, before Goodbye (%s)" % ", ".join(texts))
	check(not books_c.is_empty() and books_c[0].get("if", {}) == {"admin": true} and str(books_c[0]["goto"]) == "admin_books", "it shows only for an admin (condition admin)")
	var nodes: Dictionary = tree.get("nodes", {})
	check(nodes.has("admin_books") and str(nodes["admin_books"]["choices"][0]["goto"]) == "admin_ledger" and str(nodes["admin_books"]["choices"][1]["goto"]) == "admin_work"
		and str(nodes["admin_books"]["choices"][2]["goto"]) == "post", "the books page: the ledger, the work list, Back")
	check(nodes.has("admin_ledger") and (nodes["admin_ledger"]["effects"] as Array).has({"board": "ledger"}) and (nodes["admin_work_next"]["effects"] as Array).has({"board": "work_next"})
		and str(nodes["admin_work"]["choices"][0]["goto"]) == "admin_work_next" and str(nodes["admin_work"]["choices"][1]["goto"]) == "admin_books",
		"the page nodes: the board effect, Next page, Back to the books")
	var wpost: Array = town.dialogue.trees.get("ad_w", {}).get("nodes", {}).get("post", {}).get("choices", [])
	check(not wpost.any(func(c): return str(c["text"]).begins_with("Show me")), "a worker has no such choices")

	# 2. No admin: no page, whatever is asked.
	var items := FakeItems.new()
	town.items = items
	var sent: Array = []   # Tom's ledger book (protocol 207): [peer, pages] per send
	town.admin_talk.send_book = func(peer: int, pages: Dictionary) -> void: sent.append([peer, pages])
	check(town.board.effect(7, "ad_tom", "ledger") == AdminTalk.NOT_ADMIN, "not an admin: Tom shows nothing")
	town.items = RefCounted.new()
	check(town.board.effect(7, "ad_tom", "work") == AdminTalk.NOT_ADMIN, "no admin check on the server object: nothing shown")
	town.items = items
	items.admins = [7]
	check(sent.is_empty(), "not an admin: no ledger book sent")

	# 3. The ledger: the funds, the pay rows newest first.
	var page: String = town.board.effect(7, "ad_tom", "ledger")
	check(page.contains("Funds: 412 copper") and page.find("Day %d: Ivo, value 44" % today) >= 0 and page.find("Day %d: Ivo, value 44" % today) < page.find("Day %d: Ivo, value 30" % (today - 1))
		and page.contains("(page 1 of 1)"), "the ledger: funds and the pay rows, newest day first (%s)" % page)
	var book: Dictionary = sent[0][1] if sent.size() == 1 else {}
	check(sent.size() == 1 and int(sent[0][0]) == 7 and str(book.get("town", "")) == "Ashby" and int(book.get("day", 0)) == today + 1
		and int(book.get("accounts", {}).get("funds", 0)) == 412 and book.has("inventory") and book.has("buildings") and (book.get("staff", []) as Array).size() == 2,
		"the ledger also sends the book: ledger_pages of the town, its name and today (%s)" % str(book.keys()))
	t["ledger"] = []
	check(town.board.effect(7, "ad_tom", "ledger").contains("No pay day yet."), "no pay day yet: said so")

	# 4. The work list: not done orders, low prio first, hands and needs; done counted; 8 rows a page; Next after the last shows page 1.
	page = town.board.effect(7, "ad_tom", "work")
	var lines: PackedStringArray = page.split("\n")
	check(lines[0].contains("12 orders not done, 1 done") and lines[1] == "5. Sea Lane 4: working, 1 on it" and page.contains("(page 1 of 2)") and lines.size() == 10,
		"the work list: header, prio 5 first with its hand, 8 rows (%s)" % page)
	check(page.contains("104. Sea Lane 5: open, waits for: 40 copper nails") and page.contains("105. Sea Lane 6: open, parked") and not page.contains("square's path"),
		"an order's needs and a parked order shown; a done order not listed")
	page = town.board.effect(7, "ad_tom", "work_next")
	check(page.contains("(page 2 of 2)") and page.contains("111. Sea Lane 12: open"), "Next page: the rest (%s)" % page)
	page = town.board.effect(7, "ad_tom", "work_next")
	check(page.contains("(page 1 of 2)"), "Next after the last page: page 1 again")
	page = town.board.effect(7, "ad_tom", "ledger_next")
	check(page.contains("No pay day yet.") and str(town.admin_talk._pages[7]["what"]) == "ledger" and int(town.admin_talk._pages[7]["page"]) == 0, "Next on another list starts that list at page 1")
	check(sent.size() == 2, "the book is sent for the ledger's first page only, not for Next page or the work list (%d sends)" % sent.size())
	town.board.effect(7, "ad_tom", "work")
	items.admins = []
	check(town.board.effect(7, "ad_tom", "work_next") == AdminTalk.NOT_ADMIN and not town.admin_talk._pages.has(7), "a key taken out of admin.json: no next page")
	check(town.board.effect(7, "ad_nobody", "work") == AdminTalk.NOT_ADMIN, "checked before anything else")
	items.admins = [7]
	check(town.board.effect(7, "ad_nobody", "work") == "Not now, friend.", "not a town person: not now")

	print("test_town_admin_talk: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


class TreeSink:   # a dialogue server that keeps the trees added
	var trees: Dictionary = {}

	func add_tree(npc_id: String, tree: Dictionary) -> void:
		trees[npc_id] = tree


class FakeItems:   # the server's admin check (ServerItems.admin_ok)
	var admins: Array = []
	var admin_ok: Callable

	func _init() -> void:
		admin_ok = func(peer: int) -> bool: return admins.has(peer)
