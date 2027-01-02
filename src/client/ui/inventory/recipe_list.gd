extends RefCounted

# The Craft column of the crafting and inventory screen (step 1 of docs/design/INVENTORY_CRAFTING_REPORT.md: inventory_view.gd split into four parts):
# the recipe search and category tabs, the recipe list, the Admin kits, and the chosen recipe's needs with the quantity box and Craft button.
# What can be made (_can_craft, _station_ok, _parts_plan) and the craft request (_start_craft) stay on the view; this part only shows them.

const RecipeFilter := preload("res://src/client/recipe_filter.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const InventoryLook := preload("res://src/client/ui/inventory/inventory_look.gd")
const DynastyTheme := preload("res://src/client/ui/dynasty_theme.gd")
const ArtKit := preload("res://src/client/ui/art_kit.gd")
const ItemSlot := preload("res://src/client/ui/inventory/item_slot.gd")
const SmithingRules := preload("res://src/shared/smithing_rules.gd")
const HammerBlueprints := preload("res://src/client/hammer_blueprints.gd")
const TAB_PX := 48.0                       # the category tabs: a column of 48 px glyph tabs (redesign 4.3)
const LIST_PX := 226.0                     # the recipe list's width (196 cut about 47 of 338 names at text scale 1.2; 226 cuts about 11, 9 Nov 2026)
const CARD_ICON_PX := 96.0                 # the made item's well on the recipe card
const NEED_PX := 80.0                      # a requirement well

var view            # the InventoryView that owns this part (src/client/inventory_view.gd): the state it shows, the text sizes and the network
var root: Control   # the top control this part built
var _recipe_category: String = ""        # "" = All
var _category_buttons: Dictionary = {}   # category name -> its tab button
var _detail: VBoxContainer                # the chosen recipe: its needs, the quantity box, Made at and Used in (scrolls)
var _footer: VBoxContainer                # under it, never scrolled away: the brass Craft button and Pin
var _quantity: SpinBox                    # the How many box (null while no recipe is shown)
var _qty: int = 1                         # the last quantity chosen, kept between refreshes
var _variant: int = 0                     # the variant chosen on the card (SmithingRules code: Tempered, +1, +2), kept between refreshes
var store_holder: VBoxContainer           # right of the recipe list, over the card: a crafting station's own store sits here (container_panel.set_compact)
var level_line: Label                      # QA #236: "Level 2 of 3: Wooden - Workbench + Vice" over a station's list (view.bench_level_line)


func _init(owner_view) -> void:
	view = owner_view


# The Craft column (redesign section 4.3): the category tabs as a column of glyphs, the recipe search and list with the queue
# (`queue_root`) under it, and the recipe card on the right. The column's name is the frame's brass "CRAFT" plate (inventory_frame.gd).
# STUB(step 2-4): with a station open the plate will name it, once Steve's station context lands.
func build(queue_root: Control) -> Control:
	var columns: HBoxContainer = HBoxContainer.new()
	columns.add_theme_constant_override("separation", 8)
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(_build_tabs())
	var left: VBoxContainer = VBoxContainer.new()
	left.custom_minimum_size = Vector2(LIST_PX, 0.0)
	left.add_theme_constant_override("separation", 8)
	level_line = Label.new()   # QA #236: a station's level and the add-ons that raise it, over its list
	level_line.visible = false
	level_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	level_line.add_theme_font_override("font", ArtKit.font("garamond_semibold"))
	level_line.add_theme_font_size_override("font_size", view._px(18))
	level_line.add_theme_color_override("font_color", ArtKit.CREAM)
	left.add_child(level_line)
	left.add_child(_build_recipe_filter())
	var list_scroll: ScrollContainer = ScrollContainer.new()
	list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER   # a long name is cut, never widens the column
	list_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	list_scroll.custom_minimum_size = Vector2(LIST_PX, 0.0)
	left.add_child(list_scroll)
	left.add_child(queue_root)
	view._recipe_list = VBoxContainer.new()
	view._recipe_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view._recipe_list.add_theme_constant_override("separation", 3)
	list_scroll.add_child(view._recipe_list)
	columns.add_child(left)

	# The recipe card: a raised plate one step lighter than the panel; its contents scroll if a large text size needs it, while the
	# Craft button and Pin stay at its foot, always in view.
	var card: PanelContainer = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var plate: StyleBox = ArtKit.stylebox_raised(0).duplicate()
	plate.content_margin_left = 14.0
	plate.content_margin_right = 12.0
	plate.content_margin_top = 12.0
	plate.content_margin_bottom = 12.0
	card.add_theme_stylebox_override("panel", plate)
	var right: VBoxContainer = VBoxContainer.new()   # a crafting station's store over the card (Dave 17 Nov 2026: the list on the left, its inventory beside it)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	store_holder = VBoxContainer.new()
	store_holder.visible = false
	right.add_child(store_holder)
	right.add_child(card)
	columns.add_child(right)
	var stack: VBoxContainer = VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	card.add_child(stack)
	var detail_scroll: ScrollContainer = ScrollContainer.new()
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	detail_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	stack.add_child(detail_scroll)
	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.add_theme_constant_override("separation", 10)
	detail_scroll.add_child(_detail)
	_footer = VBoxContainer.new()
	_footer.add_theme_constant_override("separation", 4)
	stack.add_child(_footer)

	root = columns
	return root


# Opening the inventory stalled for seconds (Dave 14 Nov 2026: "I would prefer it opened the inventory immediately and asynchronously did the check
# and caught up"): working out what about 490 recipes can make (each with its auto-make plan and station checks) and building a row for each ran in
# the one frame the window opened. Now refresh() starts a pass that step() carries on, a slice of at most SLICE_USEC each frame, on the main
# thread (no threads: the rows build controls and styleboxes). The pass first works out what each recipe can do, then brings the list on screen
# up to date in place, a row at a time: a row whose state is unchanged keeps its button (only moved if its place changed), a changed one is made
# again, rows no longer listed go last. Nothing is done to all rows in one frame (David4, 14 Nov: swapping 417 rows in at once took 50 to 60 ms).
# A refresh asked while a pass runs (a pickup, the server's craft stock answer) lets that pass finish and starts one more, so a steady stream of
# pickups never starves it.
const SLICE_USEC := 4000

var _pass: Dictionary = {}       # the running pass: rows to sort, how far it got, the groups, the rows built so far; {} while none runs
var _again: bool = false         # a refresh came in while a pass ran: run one more when it ends
var _rows: Dictionary = {}       # recipe number -> its row on screen {"button", "makeable", "ready", "two_line", "lit"}
var _waiting: Label              # "Looking over what you can make" while the very first pass runs
var _all_by_name: Array = []     # every recipe, alphabetical by name (sorted once)
var _admin_nodes: Array = []     # the Admin heading and kit rows at the foot of the list (Admin mode), made again at the end of each pass

# What the hammer and the knife make, listed in the inventory Make list too (Dave 24 Dec 2026: "we need to add hammer items and knife items listed as
# build with hammer or built with knife"; plan /mnt/project-files/fun-stuff/CRAFT_MENU_TOOL_ROWS_PLAN.md). After the recipe rows: a heading per tool,
# then one dim row per blueprint with the tool line under its name. A click shows its card (costs as have / need and how to build it); a build row
# never crafts. Station menus do not list them. The rows are made again only when the tab or the typed words change, a slice at a time, as recipe rows.
# shortcut: the build rows sit after all the recipes, not in their alphabetical order.
const BUILD_TOOLS := {"hammer": "Build with hammer", "knife": "Make with knife"}
var _builds = null               # a HammerBlueprints with no screen: the blueprint book (loaded at the first list)
var _build_nodes: Array = []     # the build headings and rows on screen
var _build_buttons: Dictionary = {}   # blueprint id -> its row button
var _build_key: String = ""      # the filter the build rows on screen were made for ("" = none made)
var _picked_build: Dictionary = {}    # the build row whose card is shown; {} while a recipe's card is


func running() -> bool:
	return not _pass.is_empty()


# Picks a category tab from outside the list (left click with a saw opens Carpenter's); refresh() lights its tab and the pass picks its first card.
func show_category(category: String) -> void:
	_recipe_category = category if RecipeFilter.CATEGORIES.has(category) else ""
	view._selected_recipe = 0   # the card shows the tab's first recipe (the next pass picks it), not one from another tab


func refresh() -> void:
	if view._station_screen != 0:
		_picked_build = {}   # a station's menu lists no build rows, so it shows no build card

	if level_line != null and is_instance_valid(level_line):
		level_line.text = view.bench_level_line()
		level_line.visible = level_line.text != ""

	var typing: bool = view._recipe_search != null and view._recipe_search.text.strip_edges() != ""   # words typed search every tab, so none is lit

	for tab_name in _category_buttons:
		(_category_buttons[tab_name] as Button).button_pressed = not typing and str(tab_name) == _recipe_category

	var rows: Array = []
	var numbers: PackedInt32Array = PackedInt32Array()

	for number in view.recipes.numbers():
		var r: Dictionary = view.recipes.recipe(number)

		if (not r["known"] and not view._free_craft()) or not _recipe_shown(r):
			continue

		rows.append(r)
		numbers.append(int(number))

	if running() and numbers == _pass["numbers"]:
		_again = true   # the same rows: this pass ends, then one more catches up with what changed
		_refresh_detail()   # the card's have / need counts follow at once
		return

	stop()   # a new search or tab: the rows the running pass works on are not the ones asked for now
	_pass = {"rows": rows, "numbers": numbers, "at": 0, "can": {}, "reach": {}, "shown": [], "ready": 0, "built": 0, "ordered": false, "gone": [], "cleared": 0}

	if view._recipe_list.get_child_count() == 0 and _waiting == null:
		_waiting = _text("Looking over what you can make...", view.BODY_PX - 12, ArtKit.CREAM)
		_waiting.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # at extra large text it wraps instead of losing its last word (Lane A, 22 Dec 2026)
		_waiting.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		view._recipe_list.add_child(_waiting)

	_refresh_detail()   # the card's have / need counts follow at once; the list catches up
	step()   # a short list (a search, one tab) is done in this frame


# One slice of the running pass. Called by refresh() and every frame by the view while running().
func step() -> void:
	if not running():
		return

	var t0: int = Time.get_ticks_usec()
	var rows: Array = _pass["rows"]

	# First what each recipe can do here (the slow part: plans and station checks), then the rows in their order.
	while int(_pass["at"]) < rows.size():
		var r: Dictionary = rows[int(_pass["at"])]
		var can: bool = view._can_craft(int(r["number"]))
		_pass["can"][int(r["number"])] = can
		_pass["reach"][int(r["number"])] = can and view.station_in_reach(r)
		_pass["at"] = int(_pass["at"]) + 1

		if Time.get_ticks_usec() - t0 > SLICE_USEC:
			return

	if not bool(_pass["ordered"]):
		if _all_by_name.size() != view.recipes.numbers().size():   # every recipe in name order, sorted once (names do not change): a pass only picks its rows out
			_all_by_name = RecipeFilter.by_name(view.recipes.numbers().map(func(n): return view.recipes.recipe(n)))
			return

		var in_order: Array = _all_by_name.filter(func(r): return (_pass["can"] as Dictionary).has(int(r["number"])))
		var groups: Array = RecipeFilter.groups_of(in_order, func(r): return bool(_pass["can"][int(r["number"])]), func(r): return bool(_pass["reach"][int(r["number"])]))
		_pass["ready"] = (groups[0] as Array).size() + (groups[1] as Array).size()
		_pass["shown"] = groups[0] + groups[1] + groups[2]
		_pass["ordered"] = true

		if view._selected_recipe == 0 or view.recipes.recipe(view._selected_recipe).is_empty() or not view.station_makes(view.recipes.recipe(view._selected_recipe)):   # a station opened: not a card it does not list
			view._selected_recipe = _pass["shown"][0]["number"] if not (_pass["shown"] as Array).is_empty() else 0
			_refresh_detail()   # the first recipe's card, now that there is one

		if _waiting != null and is_instance_valid(_waiting):
			view._recipe_list.remove_child(_waiting)   # the rows come in from the top now
			_waiting.queue_free()

		_waiting = null
		return   # sorting is a step of its own

	var shown: Array = _pass["shown"]
	var list: VBoxContainer = view._recipe_list

	while int(_pass["built"]) < shown.size():
		var k: int = int(_pass["built"])
		var r: Dictionary = shown[k]
		var number: int = int(r["number"])
		var ready: bool = k < int(_pass["ready"])
		var makeable: bool = ready or (bool(_pass["can"][number]) and view._station_ok(r))
		var two_line: bool = not view._station_ok(r) and not ready
		var hint: String = "" if ready else view.addon_hint(r)   # QA #236: the add-on line changes with the window (a bench or your own), not only the state
		var row: Dictionary = _rows.get(number, {})

		if row.is_empty() or not is_instance_valid(row["button"]) or bool(row["makeable"]) != makeable or bool(row["ready"]) != ready or bool(row["two_line"]) != two_line or str(row.get("hint", "")) != hint:
			if not row.is_empty() and is_instance_valid(row["button"]):
				_drop_row(number, row["button"])

			row = {"button": _make_row(r, ready, makeable), "makeable": makeable, "ready": ready, "two_line": two_line, "hint": hint, "lit": number == view._selected_recipe}
			_rows[number] = row
			list.add_child(row["button"])

		(row["button"] as Button).tooltip_text = _row_tip(r, ready, makeable)

		if (row["button"] as Node).get_index() != k:
			list.move_child(row["button"], k)

		_pass["built"] = k + 1

		if Time.get_ticks_usec() - t0 > SLICE_USEC:
			return

	# Rows no longer listed (a search, a tab) are taken away, a slice at a time like the rest.
	if (_pass["gone"] as Array).is_empty() and int(_pass["cleared"]) == 0:
		for number in _rows:
			if not (_pass["numbers"] as PackedInt32Array).has(int(number)):
				_pass["gone"].append(number)

		_pass["cleared"] = -1 if (_pass["gone"] as Array).is_empty() else 1

	while not (_pass["gone"] as Array).is_empty():
		var number: int = int(_pass["gone"].pop_back())
		var row: Dictionary = _rows.get(number, {})
		_rows.erase(number)

		if not row.is_empty() and is_instance_valid(row["button"]):
			_drop_row(number, row["button"])

		if Time.get_ticks_usec() - t0 > SLICE_USEC:
			return

	if not _builds_step(t0):
		return

	if int(_pass["cleared"]) != 2:
		_pass["cleared"] = 2   # the last part, the selection and the Admin kits, gets a step of its own
		return

	_finish_pass()


# Runs the pass to its end at once (the headless checks, which count rows right after a refresh).
func finish_now() -> void:
	while running():
		step()


# The window shut: the pass is dropped (the next open starts a new one; the rows it already brought up to date stay).
func stop() -> void:
	_pass = {}
	_again = false


# The panel is freed and built again (a new text size): its rows, the card's quantity box and any running pass belong to the old one.
func panel_gone() -> void:
	stop()
	_rows.clear()
	_admin_nodes.clear()
	_build_nodes.clear()
	_build_buttons.clear()
	_build_key = ""
	_waiting = null
	_quantity = null


# A row's button leaves the list. A freed button sends no mouse_exited, so a hover on it is forgotten (E over a recipe crafts the hovered one).
func _drop_row(number: int, button: Node) -> void:
	if view._hover_recipe == number:
		view._hover_recipe = 0

	view._recipe_list.remove_child(button)
	button.queue_free()


# The pass is done: the selection lit on the right row, the Admin kits at the foot (the card was drawn when the pass started, and again by a click).
func _finish_pass() -> void:
	_pass = {}

	for number in _rows:   # a recipe clicked while the rows were being made: light the right one
		var row: Dictionary = _rows[number]

		if bool(row["lit"]) != (int(number) == view._selected_recipe):
			_style_row(row["button"], int(number), bool(row["makeable"]), bool(row["ready"]))
			row["lit"] = int(number) == view._selected_recipe

	for node in _admin_nodes:
		if is_instance_valid(node):
			view._recipe_list.remove_child(node)
			node.queue_free()

	_admin_nodes.clear()
	_add_admin_builds()

	if _again:
		_again = false
		refresh()


# One recipe row (redesign 4.3): the made item's 32 px icon and its name; a recipe that needs a station you are not at has a second dim line,
# "Make at camp bench" (short: the dim row already says it can't be made here). A line too long for the 226 px list ends in "...".
func _make_row(r: Dictionary, ready: bool, makeable: bool) -> Button:
	var entry: Button = Button.new()
	var hint: String = "" if ready else view.addon_hint(r)   # QA #236: a row one level above the open bench says which add-on raises it
	entry.text = str(r["name"]) + (("\n" + hint) if hint != "" else ("\nMake at %s" % view._station_label(r)) if not view._station_ok(r) and not ready else "")   # Dave 24 Dec 2026: "Include stations", said as the tool rows are
	entry.alignment = HORIZONTAL_ALIGNMENT_LEFT
	entry.clip_text = true
	entry.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	entry.icon = InventoryLook.icon_for(view.table.id_of(int(r["gives"][0]))) if not (r["gives"] as Array).is_empty() else null
	entry.expand_icon = false
	entry.add_theme_constant_override("icon_max_width", 32)
	entry.custom_minimum_size = Vector2(0.0, 64.0 if not view._station_ok(r) and not ready else 44.0)
	entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view._style(entry, view.BODY_PX - 12)
	_style_row(entry, int(r["number"]), makeable, ready)

	entry.pressed.connect(func(): row_clicked(int(r["number"]), Input.is_key_pressed(KEY_SHIFT)))
	entry.mouse_entered.connect(func(): view._hover_recipe = int(r["number"]))
	entry.mouse_exited.connect(func(): view._hover_recipe = 0 if view._hover_recipe == int(r["number"]) else view._hover_recipe)
	return entry


# A row's tooltip: where a station craft takes you, or what a dim row still needs (it follows the pack, so every pass sets it).
func _row_tip(r: Dictionary, ready: bool, makeable: bool) -> String:
	var hint: String = "" if ready else view.addon_hint(r)

	if hint != "":
		return hint + ": each one raises the bench a level"

	if not makeable and view._station_ok(r):
		return missing_text(r)

	if ready and str(r.get("station", "")) != "" and not view.station_near(str(r["station"]), int(r.get("station_level", 1))):
		return "Crafting this takes you to the %s nearby" % view._station_label(r)

	return ""


# Look doc section 9: a makeable row has the gold bar on its left, the chosen one is lit; the others are dim and say what they still need.
func _style_row(entry: Button, number: int, makeable: bool, ready: bool) -> void:
	InventoryLook.style_recipe_row(entry, makeable, number == view._selected_recipe and _picked_build.is_empty(), InventoryLook.unit_of(view))

	if ready:
		InventoryLook.glow_recipe_row(entry, ItemSlot.glow_cfg(), InventoryLook.unit_of(view))


# The search box and the category tabs at the top of the Make list (Dave 25 Oct). Search matches the recipe's name and what it makes (RecipeFilter);
# a tab shows one category, and words typed search every category (Dave 19 Nov 2026). The same list is the crafting table, forge and every other station's menu.
func _build_recipe_filter() -> Control:
	var holder: VBoxContainer = VBoxContainer.new()
	# A real search box (Dave 4 Nov): a field background and border, a magnifying glass on the left, and no words in it.
	var field: PanelContainer = PanelContainer.new()
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(0.09, 0.08, 0.07, 0.95)
	box.border_color = Color(0.62, 0.55, 0.42)
	box.set_border_width_all(maxi(1, view._px(2)))
	box.set_corner_radius_all(view._px(8))
	box.content_margin_left = view._px(10)
	box.content_margin_right = view._px(6)
	box.content_margin_top = view._px(4)
	box.content_margin_bottom = view._px(4)
	field.add_theme_stylebox_override("panel", box)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", view._px(8))
	field.add_child(row)
	var glass: Control = Control.new()
	glass.custom_minimum_size = Vector2(view._px(26), view._px(26))
	glass.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glass.draw.connect(func():
		var colour: Color = Color(0.78, 0.72, 0.58)
		var unit: float = glass.size.x
		glass.draw_arc(Vector2(unit * 0.42, unit * 0.42), unit * 0.28, 0.0, TAU, 32, colour, maxf(1.5, unit * 0.1), true)
		glass.draw_line(Vector2(unit * 0.63, unit * 0.63), Vector2(unit * 0.9, unit * 0.9), colour, maxf(1.5, unit * 0.12), true))
	row.add_child(glass)
	view._recipe_search = LineEdit.new()
	view._recipe_search.clear_button_enabled = true
	view._recipe_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bare: StyleBoxEmpty = StyleBoxEmpty.new()
	for state in ["normal", "focus", "read_only"]:
		view._recipe_search.add_theme_stylebox_override(state, bare)
	view._style(view._recipe_search, view.BODY_PX - 12)
	view._recipe_search.text_changed.connect(func(_typed: String): view._refresh())
	row.add_child(view._recipe_search)
	holder.add_child(field)
	return holder


# The category tabs (redesign 4.3): All and the 11 recipe categories (Carpenter's, what a saw makes, since 17 Nov 2026) as a column of 48 px raised tabs, each an engraved glyph;
# the chosen tab is lit with a gold glyph. The category's name is the tab's tooltip.
func _build_tabs() -> Control:
	var tabs: VBoxContainer = VBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	tabs.custom_minimum_size = Vector2(TAB_PX, 0.0)
	_category_buttons.clear()

	for label in [""] + RecipeFilter.CATEGORIES:
		var tab: Button = Button.new()
		tab.toggle_mode = true
		tab.tooltip_text = "All" if label == "" else str(label)
		tab.custom_minimum_size = Vector2(TAB_PX, TAB_PX)
		tab.focus_mode = Control.FOCUS_NONE

		for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
			tab.add_theme_stylebox_override(state, StyleBoxEmpty.new())

		var glyph: String = str(ArtKit.TAB_GLYPH.get("All" if label == "" else str(label), "all"))
		tab.draw.connect(func() -> void:
			var r: Rect2 = Rect2(Vector2.ZERO, tab.size)
			ArtKit.draw_raised(tab, r, tab.button_pressed or tab.is_hovered(), false)
			var cut_colour: Color = ArtKit.RAISED_LIT if (tab.button_pressed or tab.is_hovered()) else ArtKit.RAISED
			ArtKit.draw_glyph(tab, glyph, Rect2(r.get_center() - Vector2(14.0, 14.0), Vector2(28.0, 28.0)), ArtKit.HEADING if tab.button_pressed else ArtKit.CREAM, cut_colour))
		tab.mouse_entered.connect(tab.queue_redraw)
		tab.mouse_exited.connect(tab.queue_redraw)
		tab.toggled.connect(func(_on: bool) -> void: tab.queue_redraw())
		tab.pressed.connect(func():
			_recipe_category = str(label)
			if view._recipe_search != null:
				view._recipe_search.text = ""   # a tab click shows that tab whole (the search covers every tab, Dave 19 Nov 2026)
			view._refresh())
		tabs.add_child(tab)
		_category_buttons[str(label)] = tab

	return tabs


func _recipe_shown(r: Dictionary) -> bool:
	return view.station_makes(r) and RecipeFilter.shown(r, _recipe_category, view._recipe_search.text if view._recipe_search != null else "", view.table)


# A click on a recipe row (Dave 12 Nov 2026, PLAYTEST-001 TEST-005): it selects the recipe and shows its card, and never crafts; the Craft button
# makes the quantity in the box. Shift-click makes exactly one at once. (Replaces decisions row 24 (7): a 0.4 s hold made all the stock allowed,
# the runaway crafts of TEST-001.)
func row_clicked(number: int, shift: bool) -> void:
	if shift:
		view._start_craft(number, 1)

	_select_recipe(number)


# Choosing a recipe restyles the old and the new row and redraws the card; the list itself is not worked out again.
func _select_recipe(number: int) -> void:
	var was: int = view._selected_recipe
	view._selected_recipe = number
	var build_was: Dictionary = _picked_build
	_picked_build = {}
	_style_build(_build_buttons.get(str(build_was.get("id", "")), null), build_was)

	for chosen in [was, number]:
		var row: Dictionary = _rows.get(chosen, {})

		if not row.is_empty() and is_instance_valid(row["button"]):
			_style_row(row["button"], chosen, bool(row["makeable"]), bool(row["ready"]))
			row["lit"] = chosen == number

	_refresh_detail()


# Queue the chosen recipe `quantity` times. The server takes the ingredients now and makes the crafts in order.
func craft_selected(count: int = 0) -> void:
	if view._selected_recipe == 0 or not _picked_build.is_empty():   # a build row's card crafts nothing
		return

	view._start_craft(view._selected_recipe, count if count > 0 else chosen_quantity(), chosen_variant())


# The second Craft button's words for the Make box's number: "" at 1 (the first button already says "Craft 1").
static func many_words(count: int, each_s: float) -> String:
	return "Craft %d  (%s)" % [count, time_words(each_s * count)] if count > 1 else ""


# The second Craft button set for `words`: with none it is held clear (invisible, no click, no focus), its place kept so "Craft 1" never moves
# under the pointer; `can`: that many can be made here now.
static func show_many(many: Button, words: String, can: bool) -> void:
	var shown: bool = words != ""
	many.text = words
	many.tooltip_text = words
	many.disabled = not shown or not can
	many.modulate.a = 1.0 if shown else 0.0
	many.mouse_filter = Control.MOUSE_FILTER_STOP if shown else Control.MOUSE_FILTER_IGNORE
	many.focus_mode = Control.FOCUS_ALL if shown else Control.FOCUS_NONE


# A craft time in words short enough for a half-width button: "8 s" under a minute, "2:40" from one minute up. The space is a no-break
# space, so a wrapped button never leaves the "s" alone on its line.
static func time_words(seconds: float) -> String:
	var whole: int = int(round(seconds))
	return "%d\u00a0s" % whole if whole < 60 else "%d:%02d" % [floori(whole / 60.0), whole % 60]


# Whether the stock in reach covers `count` crafts of recipe `number` (CB-2). A recipe that one craft cannot cover from stock alone (logs, parts
# made first) is left to the server, which refuses what is short.
# `needs` are the card's needs for the variant chosen (made_as).
func _covers(number: int, needs: Array, count: int) -> bool:
	if view._free_craft() or not view._stock_can_make(number):
		return true

	for need in needs:
		if view.stock_fill(int(need[0])) < int(need[1]) * count:
			return false

	return true


# One brass Craft button, half the footer wide; long words trim with "..." rather than spill past the column.
func _craft_button(words: String, off: bool) -> Button:
	var make: Button = Button.new()
	make.text = words
	make.tooltip_text = words
	make.disabled = off
	make.custom_minimum_size = Vector2(0.0, 58.0)
	make.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	make.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # a long count and time go onto a second line, never trimmed (at the largest text size, 1.2, two buttons side by side cut "Craft 12 (1:36)" short with "...")
	make.add_theme_font_override("font", ArtKit.font("cinzel_bold"))
	make.add_theme_font_size_override("font_size", view._px(view.BODY_PX - 6))

	for state in ["normal", "hover", "focus"]:
		make.add_theme_stylebox_override(state, ArtKit.stylebox_brass(false))

	make.add_theme_stylebox_override("pressed", ArtKit.stylebox_brass(true))
	var dull: StyleBox = ArtKit.stylebox_brass(true).duplicate()

	if dull is StyleBoxFlat:
		(dull as StyleBoxFlat).bg_color = ArtKit.darker(ArtKit.BRASS, 0.45)

	make.add_theme_stylebox_override("disabled", dull)

	for colour_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		make.add_theme_color_override(colour_name, ArtKit.INK)

	make.add_theme_color_override("font_disabled_color", Color(ArtKit.INK, 0.6))
	return make


# The variant chosen on the card when the stations here still allow it, else plain.
func chosen_variant() -> int:
	return _variant if view.craft_variants(view.recipes.recipe(view._selected_recipe)).has(_variant) else 0


# The quantity box's number, counting digits typed but not yet confirmed with Enter (BUG-025).
func chosen_quantity() -> int:
	if _quantity == null:
		return 1

	_quantity.apply()
	return clampi(int(_quantity.value), 1, 20)


# The blueprint book, loaded once (no screen and no saved plans: the build screen in held_item.gd keeps those).
func build_book() -> Array:
	if _builds == null:
		_builds = HammerBlueprints.new()
		_builds.setup(view.table, view.inventory, null, "")

	return _builds.book()


func _build_filter_key() -> String:
	return "%d|%s|%s" % [int(view._station_screen), _recipe_category, view._recipe_search.text.strip_edges().to_lower() if view._recipe_search != null else ""]


# The build rows the list shows now: none at a station; hammer rows first, then knife rows, each in the book's order; a search matches the shown
# name ("Wall - Sturdy") and the catalog name ("Sturdy - Wall"), a tab shows the rows whose group maps to it (RecipeFilter.build_tab).
func build_rows_wanted() -> Array:
	if int(view._station_screen) != 0:
		return []

	var typed: String = view._recipe_search.text if view._recipe_search != null else ""
	var out: Array = []

	for tool in BUILD_TOOLS:
		for row in build_book():
			if str(row["tool"]) != str(tool) or bool(row.get("plan_only", false)):
				continue   # plan_only: set down only by a saved plan (the build screen leaves it out too)

			if typed.strip_edges() != "":
				if not RecipeFilter.matches("%s %s" % [row["shown_name"], row["name"]], typed):
					continue
			elif _recipe_category != "" and RecipeFilter.build_tab(str(row["category"])) != _recipe_category:
				continue

			out.append(row)

	return out


# The pass's build part: when the filter changed, the old build rows go and the new ones are made, a slice at a time. True when done.
# The key is set only once all are made, so a pass stopped half way has the next one start them again.
func _builds_step(t0: int) -> bool:
	var key: String = _build_filter_key()

	if key == _build_key and not _pass.has("build_rows"):
		return true

	if not _pass.has("build_rows"):
		_drop_builds()
		_pass["build_rows"] = build_rows_wanted()
		_pass["build_at"] = 0
		_pass["build_key"] = key

	var rows: Array = _pass["build_rows"]

	while int(_pass["build_at"]) < rows.size():
		var k: int = int(_pass["build_at"])
		var row: Dictionary = rows[k]

		if k == 0 or str(rows[k - 1]["tool"]) != str(row["tool"]):
			var head: Control = _section(str(BUILD_TOOLS[str(row["tool"])]))
			_build_nodes.append(head)
			view._recipe_list.add_child(head)

		var entry: Button = _make_build_row(row)
		_build_nodes.append(entry)
		_build_buttons[str(row["id"])] = entry
		view._recipe_list.add_child(entry)
		_pass["build_at"] = k + 1

		if Time.get_ticks_usec() - t0 > SLICE_USEC:
			return false

	_build_key = str(_pass["build_key"])
	_pass.erase("build_rows")

	if not _picked_build.is_empty() and not _build_buttons.has(str(_picked_build.get("id", ""))):
		_picked_build = {}   # a tab or a search took its row away: the recipe card comes back (town review should-fix)
		_refresh_detail()

	return true


func _drop_builds() -> void:
	for node in _build_nodes:
		if is_instance_valid(node):
			view._recipe_list.remove_child(node)
			node.queue_free()

	_build_nodes.clear()
	_build_buttons.clear()
	_build_key = ""


# A build row: the kit's icon, the build screen's name and the tool line under it, as dim as a recipe away from its station (64 px).
func _make_build_row(row: Dictionary) -> Button:
	var entry: Button = Button.new()
	entry.text = "%s\n%s" % [row["shown_name"], BUILD_TOOLS[str(row["tool"])]]
	entry.alignment = HORIZONTAL_ALIGNMENT_LEFT
	entry.clip_text = true
	entry.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	entry.icon = InventoryLook.icon_for(str(row.get("kit", "")))
	entry.expand_icon = false
	entry.add_theme_constant_override("icon_max_width", 32)
	entry.custom_minimum_size = Vector2(0.0, 64.0)
	entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view._style(entry, view.BODY_PX - 12)
	_style_build(entry, row)
	entry.pressed.connect(func(): select_build(row))
	return entry


func _style_build(entry, row: Dictionary) -> void:
	if entry != null and is_instance_valid(entry):
		InventoryLook.style_recipe_row(entry, false, not _picked_build.is_empty() and str(_picked_build.get("id", "")) == str(row.get("id", "")), InventoryLook.unit_of(view))


# A click on a build row: its card replaces the recipe card (the recipe row is unlit); a click on a recipe row brings that back.
func select_build(row: Dictionary) -> void:
	var was: Dictionary = _picked_build
	_picked_build = row
	_style_build(_build_buttons.get(str(was.get("id", "")), null), was)
	_style_build(_build_buttons.get(str(row["id"]), null), row)
	var recipe_row: Dictionary = _rows.get(view._selected_recipe, {})

	if not recipe_row.is_empty() and is_instance_valid(recipe_row["button"]):
		_style_row(recipe_row["button"], view._selected_recipe, bool(recipe_row["makeable"]), bool(recipe_row["ready"]))

	_refresh_detail()


# Which hammer a blueprint needs, in words (the same tier rule as the server's _hammers_for: a hammer's "tier" against the blueprint's "hammer"): "Any hammer" for hammer 1, else the lowest-tier hammer that is strong enough ("Needs a Bronze hammer or better").
func hammer_words(level: int) -> String:
	if level <= 1:
		return "Any hammer"

	var best: String = ""
	var best_tier: int = 1 << 30

	for id in view.table.ids():
		var entry: Dictionary = view.table.entry(str(id))

		if str(entry.get("tool_class", "")) == "hammer" and not bool(entry.get("retired", false)) and int(entry.get("tier", 1)) >= level and int(entry.get("tier", 1)) < best_tier:
			best_tier = int(entry.get("tier", 1))
			best = str(id)

	return "Needs a %s or better" % view.table.sentence_name(view.table.number_of(best)) if best != "" else "Needs a better hammer"


# A build row's card: the kit in a lit well, its name, group and tool; Needs as have / need wells (the pack and the craft stock in reach, as the
# build screen counts); then how to build it. No quantity box and no Craft button: the hammer or the knife builds it in the world.
func _build_card(row: Dictionary) -> void:
	var tool: String = str(row["tool"])
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	_detail.add_child(head)
	var kit: int = view.table.number_of(str(row.get("kit", "")))

	if kit != 0:
		var icon_slot = InventoryLook.make_slot(view, -1)
		icon_slot.set_unit(CARD_ICON_PX / ItemSlot.SLOT_PX)
		icon_slot.focus_mode = Control.FOCUS_NONE
		icon_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		InventoryLook.show_stack(view, icon_slot, kit, 1, 0, "")
		icon_slot.set_marked(ItemSlot.MARK_GOLD)
		head.add_child(icon_slot)

	var names: VBoxContainer = VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_theme_constant_override("separation", 0)
	head.add_child(names)
	var heading: Label = _text(str(row["shown_name"]), 30, ArtKit.HEADING, "cinzel_bold")
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	names.add_child(heading)
	names.add_child(_text(str(row.get("category", "")), 18, ArtKit.DIM))
	names.add_child(_text(str(BUILD_TOOLS[tool]) + ("  ·  " + hammer_words(int(row.get("hammer", 1))) if tool == "hammer" else ""), 18, ArtKit.DIM))
	_detail.add_child(_section("Needs"))
	var wells: HFlowContainer = HFlowContainer.new()
	wells.add_theme_constant_override("h_separation", 16)
	wells.add_theme_constant_override("v_separation", 10)
	_detail.add_child(wells)

	for need in row.get("cost", []):
		var number: int = view.table.number_of(str(need[0]))

		if number != 0:
			wells.add_child(_need_well(number, int(need[1]), view.stock_fill(number), false))

	var how: Label = _text("Hold a %s and right click to open its build list. Pick %s there, then left click to place it." % [tool, row["shown_name"]], 18, ArtKit.CREAM)
	how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.add_child(how)


# The Admin heading at the bottom of the list (Dave 2026-10-22): the building pieces to test plus the other placeables, free and unlocked. Click one to get it; put it in a quick key
# and it is the usual placement blueprint (left click places one). Shown while Admin mode is on (Dave 11 Nov 2026), which only an admin on this server can switch on:
# the client turns it off when the server says this player is not an admin (protocol admin_status, server/client split A5), and the server refuses the give anyway.
func _add_admin_builds() -> void:
	if not view.admin_craft:
		return

	var typed: String = view._recipe_search.text if view._recipe_search != null else ""
	var listed: int = 0
	var admin_ids: Array = ["foundation_section_kit", "wall_section_kit", "doorway_section_kit", "window_section_kit", "floor_section_kit", "roof_section_kit", "ladder_kit", "campfire_kit", "lean_to_kit", "chest_kit", "workbench_kit", "rough_bed_kit", "thatch_wall_kit", "campfire_pot_kit", "clay_hearth_kit", "oven_kit"]
	admin_ids.sort_custom(func(a, b): return view.table.name_of(view.table.number_of(str(a))).naturalnocasecmp_to(view.table.name_of(view.table.number_of(str(b)))) < 0)

	for id in admin_ids:
		var number: int = view.table.number_of(id)

		if number == 0 or bool(view.table.entry(str(id)).get("retired", false)):   # a retired kit cannot be placed (Dave 5 Nov 2026: the admin Woven chest did nothing): the hammer's blueprints build those
			continue

		if not RecipeFilter.matches(view.table.name_of(number), typed):   # the search box filters the kits by name too (Dave 10 Nov)
			continue

		if listed == 0:
			_admin_nodes.append(_section("Admin"))   # no Admin heading over an empty list
			view._recipe_list.add_child(_admin_nodes[-1])

		listed += 1
		# The same row as a recipe's (44 px, its icon and name), gold-lettered: a click gives the kit.
		var entry: Button = Button.new()
		entry.text = view.table.name_of(number)
		entry.alignment = HORIZONTAL_ALIGNMENT_LEFT
		entry.clip_text = true
		entry.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		entry.icon = InventoryLook.icon_for(str(id))
		entry.expand_icon = false
		entry.add_theme_constant_override("icon_max_width", 32)
		entry.custom_minimum_size = Vector2(0.0, 44.0)
		entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		entry.flat = true
		view._style(entry, view.BODY_PX - 12)
		entry.add_theme_color_override("font_color", ArtKit.HEADING)
		entry.pressed.connect(func(): view.net.inventory_action.rpc_id(1, Net.ACT_ADMIN_GIVE, number, 0, 1, Vector3.ZERO))
		_admin_nodes.append(entry)
		view._recipe_list.add_child(entry)


# The recipe card (redesign 4.3): the made item in a lit well with its name, kind and time; its description and stats; Needs as
# wells with have / need; Make (quantity); the shortfall line; Made at; Used in; the queue sits under the list; then the brass Craft button.
func _refresh_detail() -> void:
	for child in _detail.get_children() + _footer.get_children():
		child.queue_free()

	_quantity = null

	if not _picked_build.is_empty():
		_build_card(_picked_build)
		return

	var r: Dictionary = view.recipes.recipe(view._selected_recipe)

	if r.is_empty():
		return

	# The variant chosen in Make as (catalog Phase 2c): its needs (more materials for +1/+2) are what the wells, the shortfall line and the
	# Craft button show, so a variant the stock cannot cover is never offered as craftable.
	var variants: Array = view.craft_variants(r)
	var variant: int = _variant if variants.has(_variant) else 0
	var made_as: Dictionary = r

	if variant != 0:
		made_as = r.duplicate()
		made_as["needs"] = SmithingRules.scaled_needs(r["needs"], variant)

	var gives: Array = r.get("gives", [0, 0])
	var made: int = int(gives[0]) if not gives.is_empty() else 0
	var entry: Dictionary = view.table.entry(view.table.id_of(made)) if made != 0 else {}
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	_detail.add_child(head)
	var icon_slot = InventoryLook.make_slot(view, -1)
	icon_slot.set_unit(CARD_ICON_PX / ItemSlot.SLOT_PX)
	icon_slot.focus_mode = Control.FOCUS_NONE
	icon_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	InventoryLook.show_stack(view, icon_slot, made, int(gives[1]) if gives.size() > 1 else 1, 0, "")
	icon_slot.set_marked(ItemSlot.MARK_GOLD)
	head.add_child(icon_slot)
	var names: VBoxContainer = VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_theme_constant_override("separation", 0)
	head.add_child(names)
	var heading: Label = _text(str(r["name"]), 30, ArtKit.HEADING, "cinzel_bold")
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	names.add_child(heading)
	var where: String = "By hand" if str(r.get("station", "")) == "" else view._station_label(r).capitalize()
	names.add_child(_text(str(r.get("category", "")), 18, ArtKit.DIM))
	names.add_child(_text("%s  ·  %.0f s" % [where, float(r["craft_s"])], 18, ArtKit.DIM))

	# A station's own store sits over the card (container_panel.set_compact), so the card is short: the description and stats are left off and
	# Needs, with its have / need wells and Short line, shows straight under the name as in the pack (QA #75, 7 Dec 2026).
	var short_card: bool = store_holder != null and store_holder.visible

	if str(entry.get("description", "")) != "" and not short_card:
		var about: Label = _text(str(entry["description"]), 18, ArtKit.CREAM)
		about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail.add_child(about)

	for stat in ([] if short_card else _stats_of(entry, variant)):
		_detail.add_child(_stat_row(str(stat[0]), str(stat[1])))

	_detail.add_child(_section("Needs"))
	var parts: Dictionary = view._parts_plan(view._selected_recipe) if variant == 0 else {"ok": false, "ambiguous": 0}   # the server plans parts for plain crafts only

	if bool(parts["ok"]):
		var made_first: Array = (parts["made"] as Array).map(func(m): return "%d %s" % [m[1], view.table.sentence_name(m[0])])
		# The helper (look doc section 9): one press queues the recipe, and the server makes the parts first.
		var helper: Button = _hint_button("Make it  (makes %s first)" % " and ".join(made_first))
		var helper_number: int = view._selected_recipe
		helper.pressed.connect(func() -> void: view._start_craft(helper_number, 1))
		_detail.add_child(helper)
	elif int(parts["ambiguous"]) != 0:
		var choose_line: Label = _text(str(parts["msg"]), 18, ArtKit.HEADING)
		choose_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail.add_child(choose_line)

	var wells: HFlowContainer = HFlowContainer.new()
	wells.add_theme_constant_override("h_separation", 16)
	wells.add_theme_constant_override("v_separation", 10)
	_detail.add_child(wells)

	for need in made_as["needs"] + made_as["keeps"]:
		var kept: bool = made_as["keeps"].has(need)
		var have: int = view.stock_fill(need[0])   # the pack, loose stacks within 3 m and own containers within 12 m (craft_stock)
		wells.add_child(_need_well(int(need[0]), int(need[1]), have, kept))

	# Make: the quantity, then the shortfall line in red, only when something is short.
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_detail.add_child(row)
	row.add_child(_text("Make", 18, ArtKit.CREAM))
	_quantity = SpinBox.new()
	_quantity.min_value = 1
	_quantity.max_value = 20
	_quantity.value = _qty
	_quantity.value_changed.connect(func(v): _qty = int(v))
	_quantity.get_line_edit().add_theme_font_size_override("font_size", view._px(view.BODY_PX - 8))
	row.add_child(_quantity)
	# Make as (catalog Phase 2c): the variants the stations beside you allow, Plain first, each with what it costs over the plain craft.
	if variants.size() > 1:
		var as_row: HBoxContainer = HBoxContainer.new()
		as_row.add_theme_constant_override("separation", 12)
		_detail.add_child(as_row)
		as_row.add_child(_text("Make as", 18, ArtKit.CREAM))
		var pick: OptionButton = OptionButton.new()
		pick.add_theme_font_size_override("font_size", view._px(view.BODY_PX - 8))

		for code in variants:
			var mats: float = float(SmithingRules.cfg().get("craft", {}).get("materials", [1.0, 1.0, 1.0])[SmithingRules.craft_in(code)])
			pick.add_item("%s%s" % [SmithingRules.label(code), "" if code == 0 else "  (x%s materials, x%s time)" % [str(snappedf(mats, 0.1)), str(snappedf(SmithingRules.time_mult(code), 0.1))]], code)

		pick.select(maxi(variants.find(variant), 0))
		pick.item_selected.connect(func(index: int) -> void:
			_variant = pick.get_item_id(index)
			view._refresh())
		as_row.add_child(pick)

	var short: String = missing_text(made_as)

	if short != "":
		var shortfall: Label = _text("Short: " + short.trim_prefix("needs ") + ".", 18, ArtKit.BAD)
		shortfall.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail.add_child(shortfall)

	_detail.add_child(_section("Made at"))
	var station: String = str(r.get("station", ""))
	var at_text: String = "By hand, anywhere" if station == "" else (view._station_label(r).capitalize() + (", you are near one" if view._station_ok(r) else ", none in reach"))
	_detail.add_child(_text(at_text, 18, ArtKit.CREAM if station == "" or view._station_ok(r) else ArtKit.HEADING))
	var addon_words: String = view.addon_hint(r)   # QA #236: what raises this bench to the recipe's level

	if addon_words != "":
		var addon_label: Label = _text(addon_words + ".", 18, ArtKit.HEADING)
		addon_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail.add_child(addon_label)
	var users: Array = used_in(made)

	if not users.is_empty():
		_detail.add_child(_section("Used in"))
		var links: HFlowContainer = HFlowContainer.new()
		links.add_theme_constant_override("h_separation", 14)
		_detail.add_child(links)

		for k in mini(users.size(), 2):
			var link: Button = _hint_button(str(users[k]["name"]))
			link.add_theme_color_override("font_color", ArtKit.HEADING)
			var number: int = int(users[k]["number"])
			link.pressed.connect(func() -> void: _select_recipe(number))
			links.add_child(link)

		if users.size() > 2:
			links.add_child(_text("+%d more" % (users.size() - 2), 18, ArtKit.DIM))

	# Two Craft buttons side by side (Dave 17 Nov 2026): "Craft 1" makes one, "Craft x" makes the Make box's number and follows it as it changes.
	# With 1 in the box the second would say "Craft 1" too: its place is kept empty until the box says 2 or more (coordinator 1 Jan 2027).
	# Cast brass, the word engraved; dim when that amount cannot be made here now (provisional CB-1..CB-3, craft_list_order_design.md).
	var each_s: float = float(r["craft_s"]) * SmithingRules.time_mult(variant)
	var one_ok: bool = view._can_craft(view._selected_recipe) and (variant == 0 or view._free_craft() or short == "") and view._station_ok(r)   # a variant also needs what the plain craft needs (the tool; silent-actions row 18: Craft 1 was on and did nothing)
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	_footer.add_child(buttons)
	var one: Button = _craft_button("Craft 1  (%s)" % time_words(each_s), not one_ok)
	one.pressed.connect(func() -> void: craft_selected(1))
	buttons.add_child(one)
	var many: Button = _craft_button("", true)
	buttons.add_child(many)
	var many_number: int = view._selected_recipe
	var many_needs: Array = made_as["needs"]
	var set_many: Callable = func(count: int) -> void:
		show_many(many, many_words(count, each_s), one_ok and _covers(many_number, many_needs, count))   # at 1 it would be a second "Craft 1"
	set_many.call(_qty)
	_quantity.value_changed.connect(func(v) -> void: set_many.call(int(v)))
	many.pressed.connect(func() -> void: craft_selected())

	# Pin (Morgan's report): the recipe stays on screen as a checklist, window open or shut. A key hint, not a boxed button.
	var pinned: bool = view._pinned_part.number == view._selected_recipe
	var pin: Button = _hint_button("Unpin" if pinned else "Pin")
	pin.tooltip_text = "Keep this recipe on screen as a checklist that ticks as you gather"
	var pin_number: int = view._selected_recipe
	pin.pressed.connect(func() -> void:
		if view._pinned_part.number == pin_number:
			view._pinned_part.unpin()
		else:
			view._pinned_part.pin(pin_number)

		view._refresh())
	_footer.add_child(pin)


# The recipes (known, not retired) that take item `number` as a need or keep it as their tool, by name.
func used_in(number: int) -> Array:
	var users: Array = []

	if number == 0:
		return users

	for other in view.recipes.numbers():
		var r: Dictionary = view.recipes.recipe(other)

		if bool(r.get("retired", false)) or (not bool(r.get("known", true)) and not view._free_craft()):
			continue

		for need in r.get("needs", []) + r.get("keeps", []):
			if int(need[0]) == number:
				users.append(r)
				break

	users.sort_custom(func(a, b): return str(a["name"]).naturalnocasecmp_to(str(b["name"])) < 0)
	return users


# The made item's stats for the card: what it does, how long it lasts and what mends it (from items.json).
# `variant`: the Make as choice; Lasts shows the maximum durability a Tempered or +1/+2 craft is made with (SmithingRules.made_inst).
func _stats_of(entry: Dictionary, variant: int = 0) -> Array:
	var stats: Array = []

	if int(entry.get("durability", 0)) > 0:
		stats.append(["Lasts", "%d uses" % SmithingRules.max_of(entry, SmithingRules.made_inst(entry, variant))])

	var mends: PackedStringArray = PackedStringArray()

	for cost in entry.get("repair", []):
		mends.append(view.table.cost_sentence(view.table.number_of(str(cost[0]))))

	if not mends.is_empty():
		stats.append(["Mends with", ", ".join(mends)])

	if float(entry.get("warmth", 0.0)) > 0.0:
		stats.append(["Warmth", "%d %%" % int(round(float(entry["warmth"]) * 100.0))])

	if float(entry.get("rain_shed", 0.0)) > 0.0:   # QA #196: how much rain the piece keeps off (src/shared/rain_gear_text.gd)
		stats.append(["Sheds rain", "%d %%" % preload("res://src/shared/rain_gear_text.gd").shed_percent(entry)])

	if int(entry.get("capacity_ml", 0)) > 0:
		stats.append(["Holds", view._litres(int(entry["capacity_ml"]))])

	return stats


func _stat_row(label: String, value: String) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	var name_label: Label = _text(label, 18, ArtKit.DIM)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	row.add_child(_text(value, 18, ArtKit.CREAM, "garamond_semibold"))
	return row


# A section head on the card: the name in Cinzel small caps, gold, with a gold rule under it.
func _section(title: String) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.add_child(_text(title.to_upper(), 22, ArtKit.HEADING, "cinzel"))
	var rule: ColorRect = ColorRect.new()
	rule.color = Color(ArtKit.GOLD_LINE, 0.67)
	rule.custom_minimum_size = Vector2(0.0, 1.0)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(rule)
	return box


# A label at `px` (through the view's text size) in the art kit's colour and font.
func _text(text: String, px: int, colour: Color, face: String = "garamond") -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_override("font", ArtKit.font(face))
	label.add_theme_font_size_override("font_size", view._px(px))
	label.add_theme_color_override("font_color", colour)
	return label


# A key-hint style button: plain text on the card, gold under the pointer.
func _hint_button(text: String) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.flat = true
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.add_theme_font_override("font", ArtKit.font("garamond_semibold"))
	button.add_theme_font_size_override("font_size", view._px(18))
	button.add_theme_color_override("font_color", ArtKit.CREAM)
	button.add_theme_color_override("font_hover_color", ArtKit.HEADING)
	return button


# What a recipe still needs, for its dim row: "needs 5 twine (have 2)" (the first short ingredient, and how many more are short).
# A kept tool is named first (QA #68, 7 Dec 2026): a missing part can be made for you, a missing tool cannot, so the Wooden hoe with no Stone
# said "twine 0 / 1" and read as if the Twine would not be made first.
func missing_text(r: Dictionary) -> String:
	var short: Array = []

	var hand_tool: String = view.hand_tool_short(int(r.get("number", 0)))

	for need in r["keeps"] + r["needs"]:
		var have: int = view.stock_fill(int(need[0]))

		if have < int(need[1]) and view.table.cost_sentence(int(need[0])) != hand_tool:   # a tool named as wanted in hand is said once
			short.append("%d %s (have %d)" % [int(need[1]), view.table.cost_sentence(int(need[0])), have])   # need first, then have: "15 / 2" read as a cost of 15 (Dave 1 Jan 2027)

	if hand_tool != "":
		short.push_front("%s in your pack" % hand_tool)   # first, so the card says it even when a log is short too (a broken one does not count)

	if short.is_empty():
		return ""

	return "needs " + str(short[0]) + (" and %d more" % (short.size() - 1) if short.size() > 1 else "")


# One requirement (redesign 4.3): an 80 px well with the item, greyed while short; its name under it, then "need N" and "have N"
# (red while short); "kept" for a tool the recipe keeps; the chest mark when some of it comes from your chests in reach.
func _need_well(number: int, need: int, have: int, kept: bool) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.custom_minimum_size = Vector2(NEED_PX, 0.0)
	var slot = InventoryLook.make_slot(view, -1)
	slot.set_unit(NEED_PX / ItemSlot.SLOT_PX)
	slot.focus_mode = Control.FOCUS_NONE
	InventoryLook.show_stack(view, slot, number, 1, 0, view.table.cost_name(number))
	slot.set_greyed(have < need)
	box.add_child(slot)
	var in_pack: int = view.inventory.count_fill(number) if view.inventory != null else 0

	if have > in_pack:
		var mark: Control = InventoryLook.chest_mark(22)
		mark.position = Vector2(NEED_PX - 26.0, 4.0)
		slot.add_child(mark)

	var item_name: Label = _text(view.table.cost_name(number) if view.table.has_group_label(number) else view._item_label(number), 18, ArtKit.CREAM)
	item_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	item_name.clip_text = true
	item_name.custom_minimum_size = Vector2(NEED_PX, 0.0)
	box.add_child(item_name)
	# Need, then have, each on its own line: "15 / 2" read as a cost of 15 stones (Dave 1 Jan 2027).
	var count: Label = _text("need %d%s" % [need, " kept" if kept else ""], 18, ArtKit.CREAM, "garamond_semibold")
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(count)
	var held: Label = _text("have %d" % have, 18, ArtKit.CREAM if have >= need else ArtKit.BAD, "garamond_semibold")
	held.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(held)
	return box
