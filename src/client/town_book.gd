extends RefCounted

# Tom's ledger as a book (Dave 24 Dec 2026: "a ledger kept by tom... accounts page... town inventory page"; "a page listing all the building
# with a status column"; TOWN_PLAN_REVIEW.md slice 4, D5 admin reader). The server sends ServerTown.ledger_pages(t) by town_book (protocol 207)
# when an admin picks "The town ledger." at Tom (town_admin_talk.gd). The book is a window over the talk: four page buttons (Accounts,
# Inventory, Buildings, Staff, in Dave's order), a scrolled table, Back (to the talk) and Close. Data format: design/TOM_LEDGER_DATA.md in the
# project files. rows_of() makes each page's text rows (pure, tested by test_town_book.gd); the window only lays them out.
# Read by src/client/dialogue_view.gd.

const PAGES := ["Accounts", "Inventory", "Buildings", "Staff"]
const FONT_PX := 20

var panel: PanelContainer = null
var on_back: Callable = Callable()   # () -> void: the talk window again
var on_close: Callable = Callable()  # () -> void: the talk ends
var name_of: Callable = Callable()   # (item id) -> display name; invalid: the id with spaces
var _pages: Dictionary = {}
var _page: int = 0
var _title: Label
var _table: GridContainer
var _tabs: Array = []
var _close: Button


# One page as rows of cells. The first row is the header. Each row has the same number of cells as the header.
static func rows_of(pages: Dictionary, page: int, names: Callable = Callable()) -> Array:
	var out: Array = []

	match page:
		0:
			var a: Dictionary = pages.get("accounts", {})
			out.append(["Funds", "%d copper" % int(a.get("funds", 0)), "", "", "", ""])
			out.append(["Staff accounts", "%d copper" % int(a.get("accounts_total", 0)), "", "", "", ""])
			out.append(["Town cost", "%d copper" % int(a.get("town_cost", 0)), "", "", "", ""])
			var totals: Dictionary = a.get("totals", {})

			if not totals.is_empty():
				out.append(["Since the founding", ", ".join(totals.keys().map(func(k): return "%s %+d" % [str(k), int(totals[k])])), "", "", "", ""])

			out.append(["Day", "Kind", "Item", "Count", "Who", "Copper"])
			var book: Array = a.get("book", [])

			if book.is_empty():
				out.append(["-", "No coin rows yet.", "", "", "", ""])

			for k in range(book.size() - 1, -1, -1):   # newest first
				var r: Array = book[k]

				if r.size() < 6:
					continue

				out.append([str(int(r[0]) + 1), str(r[1]), _item(str(r[2]), names), str(int(r[3])) if int(r[3]) > 0 else "", str(r[4]), "%+d" % int(r[5])])

			out.append(["Name", "Role", "Balance", "Credited", "Spent", "Cashed out"])

			for r in a.get("staff", []):
				if (r as Array).size() >= 6:
					out.append([str(r[0]), str(r[1]), str(int(r[2])), str(int(r[3])), str(int(r[4])), str(int(r[5]))])

			return out
		1:
			out.append(["Good", "Have", "Quota", "State"])
			var inv: Array = pages.get("inventory", [])

			if inv.is_empty() or int((inv[0] as Array)[2]) < 0:
				out.append(["-", "", "", "No morning count yet."])

			for r in inv:
				if (r as Array).size() >= 4:
					var quota: int = int(r[2])
					out.append([_item(str(r[0]), names), str(int(r[1])), str(quota) if quota >= 0 else "-", str(r[3]) if quota >= 0 else "-"])

			return out
		2:
			out.append(["Building", "Status", "Done", "Of"])

			for r in pages.get("buildings", []):
				if (r as Array).size() >= 4:
					out.append([str(r[0]), str(r[1]), str(int(r[2])), str(int(r[3])) if int(r[3]) > 0 else "-"])

			return out
		3:
			out.append(["Name", "Role", "Order", "Home", "Balance"])

			for r in pages.get("staff", []):
				if (r as Array).size() >= 5:
					out.append([str(r[0]), str(r[1]), str(r[2]) if str(r[2]) != "" else "-", str(r[3]), str(int(r[4]))])

			return out

	return out


static func _item(id: String, names: Callable) -> String:
	if id == "":
		return ""

	if id.begins_with("hire: ") or not names.is_valid():
		return id.replace("_", " ")

	var said: String = str(names.call(id))
	return said if said != "" else id.replace("_", " ")


func build(layer: CanvasLayer, bottom: float) -> void:
	panel = PanelContainer.new()
	panel.visible = false
	panel.anchor_left = 0.1
	panel.anchor_right = 0.9
	panel.anchor_top = 0.06
	panel.anchor_bottom = bottom
	var back: StyleBoxFlat = StyleBoxFlat.new()
	back.bg_color = Color(0.16, 0.12, 0.08, 0.96)   # a brown ledger page
	back.set_corner_radius_all(10)
	back.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel", back)
	var box: VBoxContainer = VBoxContainer.new()
	panel.add_child(box)
	var head: HBoxContainer = HBoxContainer.new()
	box.add_child(head)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", FONT_PX + 6)
	_title.add_theme_color_override("font_color", Color(1.0, 0.9, 0.6))
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	var back_button: Button = Button.new()
	back_button.text = "Back"
	back_button.add_theme_font_size_override("font_size", FONT_PX)
	back_button.pressed.connect(func(): if on_back.is_valid(): on_back.call())
	head.add_child(back_button)
	_close = Button.new()
	_close.add_theme_font_size_override("font_size", FONT_PX)
	_close.pressed.connect(func(): if on_close.is_valid(): on_close.call())
	head.add_child(_close)
	var tabs: HBoxContainer = HBoxContainer.new()
	box.add_child(tabs)

	for i in PAGES.size():
		var tab: Button = Button.new()
		tab.text = PAGES[i]
		tab.toggle_mode = true
		tab.add_theme_font_size_override("font_size", FONT_PX)
		var at: int = i
		tab.pressed.connect(func(): show_page(at))
		tabs.add_child(tab)
		_tabs.append(tab)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_table = GridContainer.new()
	_table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_table.add_theme_constant_override("h_separation", 24)
	scroll.add_child(_table)
	layer.add_child(panel)


# The book as the server sent it; it opens on the Accounts page.
func open(pages: Dictionary, close_label: String) -> void:
	_pages = pages
	_close.text = close_label
	_title.text = "Tom's ledger: %s, day %d" % [str(pages.get("town", "the town")), int(pages.get("day", 0))]
	show_page(0)
	panel.visible = true


func show_page(page: int) -> void:
	_page = clampi(page, 0, PAGES.size() - 1)

	for i in _tabs.size():
		(_tabs[i] as Button).button_pressed = i == _page

	for child in _table.get_children():
		child.queue_free()

	var rows: Array = rows_of(_pages, _page, name_of)
	var width: int = (rows[0] as Array).size() if not rows.is_empty() else 1
	_table.columns = width

	for r in rows:
		var head: bool = r.size() == width and _is_head(r)

		for cell in r:
			var label: Label = Label.new()
			label.text = str(cell)
			label.add_theme_font_size_override("font_size", FONT_PX)

			if head:
				label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.6))

			_table.add_child(label)


# A header row: one of the pages' column header rows.
static func _is_head(r: Array) -> bool:
	return str(r[0]) in ["Day", "Name", "Good", "Building"] and str(r[1]) in ["Kind", "Role", "Have", "Status"]


func is_open() -> bool:
	return panel != null and panel.visible


func hide() -> void:
	if panel != null:
		panel.visible = false
