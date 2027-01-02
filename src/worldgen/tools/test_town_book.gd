extends SceneTree

# Tom's ledger book on the client (src/client/town_book.gd rows_of; data format design/TOM_LEDGER_DATA.md): the four pages in Dave's order,
# coin rows newest first with day + 1 and signed copper, quota -1 as "-", "No morning count yet." with no quota rows, item names by the
# client's table, and the window opens on Accounts. Also: dialogue_view.gd opens the book on town_book (protocol 207).
#   godot --headless --path . --script res://src/worldgen/tools/test_town_book.gd

const Book := preload("res://src/client/town_book.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var pages: Dictionary = {"town": "Ashby", "day": 12,
		"accounts": {"funds": 412, "town_cost": 9, "accounts_total": 130, "totals": {"sale": 60, "meals": -12},
			"book": [[9, "sale", "stone_axe", 2, "Bryn Miller", 30], [10, "meals", "", 0, "Ivo", -4], [10, "other", "", 0, "", 7], [10, "buy", "hire: wood crew", 1, "a player", -20]],
			"staff": [["Ivo", "worker", 40, 60, 20, 0]]},
		"inventory": [["firewood", 30, 50, "short"], ["stone", 90, 40, "over"], ["sticks", 12, -1, ""]],
		"buildings": [["Woodcutter's hut", "under construction", 2, 5], ["Well", "planned", 0, 0], ["Sea Lane", "built", 9, 9]],
		"staff": [["Tom", "manager", "", "inn", 0], ["Ivo", "worker", "Gather firewood", "camp", 40]]}
	var names: Callable = func(id: String) -> String: return {"stone_axe": "Stone axe", "firewood": "Firewood"}.get(id, "")

	check(Book.PAGES == ["Accounts", "Inventory", "Buildings", "Staff"], "the pages in Dave's order")

	# 1. Accounts: the sums, the coin rows newest first, the staff accounts.
	var acc: Array = Book.rows_of(pages, 0, names)
	check(acc[0] == ["Funds", "412 copper", "", "", "", ""] and acc[1][1] == "130 copper" and acc[2][1] == "9 copper", "the funds, staff accounts and town cost (%s)" % str(acc.slice(0, 3)))
	check(str(acc[3][1]).contains("sale +60") and str(acc[3][1]).contains("meals -12"), "the totals since the founding, signed")
	var head: int = acc.find(["Day", "Kind", "Item", "Count", "Who", "Copper"])
	check(head == 4, "the coin rows' header after the sums (at %d)" % head)
	check(acc[head + 1] == ["11", "buy", "hire: wood crew", "1", "a player", "-20"] and acc[head + 4] == ["10", "sale", "Stone axe", "2", "Bryn Miller", "+30"],
		"coin rows newest first, day + 1, item names, signed copper (%s, %s)" % [str(acc[head + 1]), str(acc[head + 4])])
	check(acc[head + 2] == ["11", "other", "", "", "", "+7"] and acc[head + 3] == ["11", "meals", "", "", "Ivo", "-4"], "an empty item and a 0 count stay blank")
	check(acc[head + 5] == ["Name", "Role", "Balance", "Credited", "Spent", "Cashed out"] and acc[head + 6] == ["Ivo", "worker", "40", "60", "20", "0"], "the staff accounts after the coin rows")
	check(acc.all(func(r): return (r as Array).size() == 6), "every accounts row has 6 cells (one table)")
	var bare: Array = Book.rows_of({}, 0)
	check(bare.has(["-", "No coin rows yet.", "", "", "", ""]), "no coin rows: said so")

	# 2. Inventory: quota goods first as sent, quota -1 shown as "-".
	var inv: Array = Book.rows_of(pages, 1, names)
	check(inv[0] == ["Good", "Have", "Quota", "State"] and inv[1] == ["Firewood", "30", "50", "short"] and inv[2] == ["stone", "90", "40", "over"] and inv[3] == ["sticks", "12", "-", "-"],
		"inventory rows: names, quota and state; no quota shows - (%s)" % str(inv))
	check(not inv.has(["-", "", "", "No morning count yet."]), "quota rows: no 'no count' line")
	var nocount: Array = Book.rows_of({"inventory": [["sticks", 12, -1, ""]]}, 1)
	check(nocount[1] == ["-", "", "", "No morning count yet."] and nocount[2] == ["sticks", "12", "-", "-"], "no quota rows: no morning count yet")

	# 3. Buildings and 4. Staff.
	var bld: Array = Book.rows_of(pages, 2)
	check(bld == [["Building", "Status", "Done", "Of"], ["Woodcutter's hut", "under construction", "2", "5"], ["Well", "planned", "0", "-"], ["Sea Lane", "built", "9", "9"]],
		"buildings with their status and steps (%s)" % str(bld))
	var st: Array = Book.rows_of(pages, 3)
	check(st == [["Name", "Role", "Order", "Home", "Balance"], ["Tom", "manager", "-", "inn", "0"], ["Ivo", "worker", "Gather firewood", "camp", "40"]], "staff with order, home, balance (%s)" % str(st))
	check(Book.rows_of(pages, 9).is_empty(), "no such page: no rows")

	# 5. The window: opens on Accounts with the town and day; a page button shows its page.
	var layer: CanvasLayer = CanvasLayer.new()
	root.add_child(layer)
	var book = Book.new()
	book.name_of = names
	book.build(layer, 0.85)
	check(not book.is_open(), "built hidden")
	book.open(pages, "Close (E)")
	check(book.is_open() and book._title.text == "Tom's ledger: Ashby, day 12" and book._page == 0 and (book._tabs[0] as Button).button_pressed, "opens on Accounts with the town and day")
	check(book._table.columns == 6 and book._table.get_child_count() == acc.size() * 6, "the accounts table: 6 columns, every cell")
	book.show_page(2)
	check(book._page == 2 and (book._tabs[2] as Button).button_pressed and not (book._tabs[0] as Button).button_pressed and book._table.columns == 4, "Buildings: its button pressed, 4 columns")
	book.hide()
	check(not book.is_open(), "hide closes it")

	# 6. The talk window opens the book on town_book and closes it with the talk (source checks: the view needs the whole client).
	var view: String = FileAccess.get_file_as_string("res://src/client/dialogue_view.gd").replace("\r\n", "\n")   # a Windows checkout has CRLF (.gitattributes text=auto): the "\n" check below failed on Lane A
	check(view.contains("net.town_book_received.connect(_on_book)") and view.contains("_panel.visible = not _book.is_open()") and view.contains("\t_book.hide()\n"),
		"dialogue_view: town_book opens the book, Tom's line waits behind it, closing the talk closes the book")
	var net: String = FileAccess.get_file_as_string("res://src/stream/terrain_net.gd").replace("\r\n", "\n")
	check(net.contains("func town_book(pages: Dictionary) -> void:") and net.contains("signal town_book_received(pages: Dictionary)"), "terrain_net: the town_book rpc and its signal")
	layer.queue_free()

	print("test_town_book: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
