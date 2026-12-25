extends RefCounted
# Tom shows an admin the town's books (Dave 24 Dec 2026: "as an admin when I talk to Tom the town manager he should give me the option to
# look at the town ledger. and the town work list"). Plan: TOM_LEDGER_WORKLIST_PLAN.md in the project files (design/).
# - Tom's first talk page gets "Show me the town books." (then "The town ledger." or "The work list."), only for an admin key (dialogue condition
#   {"admin": true}: ServerItems.admin_ok, the server's admin.json). The page text comes from the existing {"board": what} effect
#   (town_board.gd effect hands what it does not know to effect here), so the dialogue server needs no new effect.
# - The ledger: the funds, the pay ledger rows (newest day first) and the trades ledger sums, as in the admin town report.
# - The work list: every order on the job board that is not done, low prio first (the order the workers take them), with its state, its
#   hands and what it waits for; done orders are counted.
# - ROWS_A_PAGE rows a page (the talk window has no scroll bar); "Next page." after the last page shows the first again.
# - "The town ledger." also sends the four ledger pages (ServerTown.ledger_pages) as a book: send_book, shown by src/client/town_book.gd.
# - Every page checks the key again (ServerItems.admin_ok; admin.json is read at server start).
# Read by src/stream/server_town.gd. Numbers are the thread's picks, open to Dave.

const TownTrades := preload("res://src/stream/town_trades.gd")   # the trades ledger sums (said)

const ROWS_A_PAGE := 8
const NOT_ADMIN := "That is for the town's officers, friend."

var _host: WeakRef   # ServerTown holds this helper: a weak link back, so the two never keep each other alive
var town:   # ServerTown
	get:
		return _host.get_ref()
var _pages: Dictionary = {}   # peer -> {"what": "ledger" or "work", "page": index shown}
var send_book: Callable   # (peer, pages Dictionary): Tom's ledger as a book (terrain_net town_book, protocol 207); invalid: text pages only


func _init(host) -> void:
	_host = weakref(host)


# The admin choice on Tom's first page (before "Goodbye."), the books page and the page nodes. Shown only when the condition admin holds.
func add_choices(role: String, tree: Dictionary) -> void:
	var node: Dictionary = tree.get("nodes", {}).get("post", {})

	if role != "manager" or node.is_empty():
		return

	var choices: Array = node.get("choices", [])
	var at: int = maxi(choices.size() - 1, 0)   # one choice on the first page (the talk window holds MAX_CHOICES 9; Tom's page is near it), the two books behind it
	choices.insert(at, {"text": "Show me the town books.", "goto": "admin_books", "if": {"admin": true}})
	node["choices"] = choices
	tree["nodes"]["admin_books"] = {"text": "Which book?", "choices": [{"text": "The town ledger.", "goto": "admin_ledger"}, {"text": "The work list.", "goto": "admin_work"},
		{"text": "Back.", "goto": "post"}]}

	for what in ["ledger", "work"]:
		for next in [false, true]:
			tree["nodes"]["admin_%s%s" % [what, "_next" if next else ""]] = {"text": "Here.", "effects": [{"board": what + ("_next" if next else "")}],
				"choices": [{"text": "Next page.", "goto": "admin_%s_next" % what}, {"text": "Back.", "goto": "admin_books"}, {"text": "Goodbye.", "goto": "bye"}]}


# Whether this effect is one of these pages ({"board": what} for town_board.gd effect).
static func handles(what: String) -> bool:
	return what in ["ledger", "ledger_next", "work", "work_next"]


# The page Tom says for {"board": what}: "ledger" or "work" shows page 1, "ledger_next" or "work_next" the next one.
func effect(peer: int, npc_id: String, what: String) -> String:
	var ok: Variant = town.items.get("admin_ok") if town.items != null else null   # ServerItems.admin_ok (a test fake may have none)

	if not (ok is Callable) or not (ok as Callable).is_valid() or not bool((ok as Callable).call(peer)):
		_pages.erase(peer)
		return NOT_ADMIN

	var rec: Dictionary = town.staff.get(npc_id, {})
	var t: Dictionary = town.town_of(str(rec.get("town", "")))

	if t.is_empty():
		return "Not now, friend."

	var kind: String = what.trim_suffix("_next")
	var page: Dictionary = _pages.get(peer, {})
	var at: int = int(page.get("page", -1)) + 1 if what.ends_with("_next") and str(page.get("what", "")) == kind else 0
	var head: String = ""
	var rows: Array = []

	if what == "ledger" and send_book.is_valid():   # the book opens over the talk; the text pages stay behind it
		var book: Dictionary = town.ledger_pages(t)
		book["town"] = str(t.get("name", "the town"))
		book["day"] = town._day(town._now()) + 1
		send_book.call(peer, book)

	if kind == "ledger":
		head = "The ledger of %s. Funds: %d copper." % [str(t.get("name", "the town")), int(t.get("funds_copper", 0))]
		rows = ledger_rows(t)
	else:
		var counted: Dictionary = {}
		rows = work_rows(t, counted)
		head = "The work list of %s: %d orders not done, %d done." % [str(t.get("name", "the town")), rows.size(), int(counted.get("done", 0))]

	var pages: int = maxi(ceili(float(rows.size()) / float(ROWS_A_PAGE)), 1)
	at = at % pages
	_pages[peer] = {"what": kind, "page": at}

	if rows.is_empty():
		return head + "\n" + ("No pay day yet." if kind == "ledger" else "No orders on the board.")

	return "%s\n%s\n(page %d of %d)" % [head, "\n".join(rows.slice(at * ROWS_A_PAGE, (at + 1) * ROWS_A_PAGE)), at + 1, pages]


# The ledger's rows: the pay ledger, newest day first (Day | Worker | Value of resources | Salary | Bonus), then the trades ledger sums.
func ledger_rows(t: Dictionary) -> Array:
	town._trim_ledger(t)
	var out: Array = []
	var book: Array = t.get("ledger", [])

	for k in range(book.size() - 1, -1, -1):
		var row: Array = book[k]
		out.append("Day %d: %s, value %d, salary %d, bonus %d" % [int(row[0]) + 1, str(row[1]), int(row[2]), int(row[3]), int(row[4])])

	for line in TownTrades.said(town, t).split("\n"):
		if line.strip_edges() != "":
			out.append(line)

	return out


# The work list's rows: each order not done, low prio first, "prio. name: state, N on it, waits for: goods". counted gets "done".
func work_rows(t: Dictionary, counted: Dictionary) -> Array:
	var open: Array = []

	for job in t.get("jobs", []):
		if _state(job) == "done":
			counted["done"] = int(counted.get("done", 0)) + 1
		else:
			open.append(job)

	open.sort_custom(func(x, y): return _prio(x) < _prio(y))   # as the workers take them
	var out: Array = []

	for job in open:
		var hands: int = (job.get("workers", []) as Array).size()
		var waits: Array = []

		for need in job.get("needs", []):
			if typeof(need) == TYPE_ARRAY and (need as Array).size() >= 2:
				waits.append("%d %s" % [int(need[1]), str(need[0]).replace("_", " ")])

		var stuck: String = ", parked" if bool(job.get("parked", false)) else (", held today" if int(job.get("day_hold", -1)) >= town._day(town._now()) else "")   # as the report's "Jobs not getting done"
		out.append("%d. %s: %s%s%s%s" % [_prio(job), str(job.get("name", job.get("kind", "order"))), _state(job), stuck,
			", %d on it" % hands if hands > 0 else "", ", waits for: " + ", ".join(waits) if not waits.is_empty() else ""])

	return out


# An order's state as ServerTown._order_ready reads it (an old save's order may have none yet); nothing is written.
static func _state(job: Dictionary) -> String:
	return str(job.get("state", "done" if bool(job.get("done", false)) else "open"))


static func _prio(job: Dictionary) -> int:
	return int(job.get("prio", {"path": 0, "road": 1, "yard": 2, "haul": 3}.get(str(job.get("kind", "")), 9)))


func peer_left(peer: int) -> void:
	_pages.erase(peer)
