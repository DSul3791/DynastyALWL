extends RefCounted

# The Journal (docs/design/PLAYER_JOURNAL_GOALS_UI.md decisions 1, 2, 4, 5 and 6; GA-87): one window in the Inventory/Crafting look (the same backdrop,
# leather panels, brass title plates, raised rows and fonts, art_kit.gd), with four pages: the Index (its home, a table of contents), Goals, Skills and Map.
# J opens the Index, G opens Goals, O opens Skills, M opens Map; in the Journal J goes back to the Index and, from the Index, closes it; Esc closes.
# Dave 28 Nov 2026 (R-HUD-JOURNAL-BOOK): a book with pages: a row of tabs across the top, one per page with its key, the open page's tab gold-edged,
# and turn-the-page buttons at each end. The Index entries go to the same pages. One window: a page change swaps the panels' contents.
# Goals: every goal in the authored order, done and not done, in a scrolling list; selecting one shows its how-to, its reward (coins as the purse shows
# them) and its prerequisites as links ("Learn first", from the goal's `after`) and what it leads to. Selecting or following a link changes only what
# is shown: goals track and pay on the server whether or not they are looked at (decision 4). Back steps through the goals looked at.
# Map: the charcoal sketch of only the land this character has surveyed (PLAYER_CARTOGRAPHY_MAP_DESIGN.md; map_page.gd draws map_knowledge.gd, which
# the server fills, protocol 120). One map page lives as long as the Journal, so its drawn blocks are kept between openings.
# Skills (Dave 23 Nov 2026): a table of every skill, Name, Skill level and Class (Basic 1-24, Advanced 25-49, Expert 50-74, Master 75-100), in
# alphabetical order at first; clicking a heading sorts by it, again the other way (skill_table.gd). The table scrolls. Selecting a row shows
# that skill on the right: what it is, how to raise it and what it helps (skills.json about, raise, helps), its level and cap, what it needs next (training, with who teaches it, or the skill that opens it) and the four classes.
# O (or its tab, or the Index) opens it.

const ArtKit := preload("res://src/client/ui/art_kit.gd")
const MapPageScript := preload("res://src/client/map_page.gd")
const InventoryLook := preload("res://src/client/ui/inventory/inventory_look.gd")
const GoalBook := preload("res://src/client/ui/goals/goal_book.gd")
const KeyBindings := preload("res://src/client/key_bindings.gd")
const SkillTable := preload("res://src/client/ui/goals/skill_table.gd")
const HintCard := preload("res://src/client/hint_card.gd")
const NOTICES_ON := Color(0.35, 0.85, 0.4)   # the goal notices switch: green on, red off (Dave 1 Dec 2026)
const NOTICES_OFF := Color(0.9, 0.3, 0.25)
const INDEX := "index"
const GOALS := "goals"
const SKILLS := "skills"
const MAP := "map"
const CLAN := "clan"
const Net := preload("res://src/stream/terrain_net.gd")   # the clan_act kinds (protocol 172)
const LEFT := Rect2(24, 84, 690, 848)                  # the Pack panel's x and width, under the tab row; all end at y 932 over the hotbar
const RIGHT := Rect2(736, 84, 1160, 848)               # the You and Craft panels' span
const WHOLE := Rect2(24, 84, 1872, 848)                # the Map page: one panel
const TABS := Rect2(24, 18, 1872, 56)                  # the book's tabs and page-turn buttons
const PAGES := [INDEX, GOALS, SKILLS, MAP, CLAN]             # the book's page order, for the tabs and turning
const TAB_NAMES := {INDEX: ["Contents", "journal"], GOALS: ["Goals", "goals"], SKILLS: ["Skills", "skills"], MAP: ["Map", "map"], CLAN: ["Clan", "clan"]}
const TOP := 68.0                                       # under the title plate, as InventoryFrame.TOP

var open: bool = false
var page: String = INDEX
var selected: String = ""                               # the goal whose details show (view only)
var history: Array = []                                 # goals looked at before, for Back

var _items                                              # InventoryView: text sizing, coins, the layer's screen rules
var _layer: CanvasLayer
var _book                                               # GoalBook
var _root: Control
var _frame: JournalFrame
var _left: VBoxContainer
var _right: VBoxContainer
var _whole: VBoxContainer
var _tabs: HBoxContainer
var _list_scroll: ScrollContainer
var map_knowledge = null                                # MapKnowledge (terrain_client.gd sets it): what this character has surveyed
var clan: Dictionary = {}                               # the Clan page as the server last sent it (server_clans.gd page_of)
var clan_act: Callable                                  # (kind, who, text): net.clan_act
var notice: Callable                                    # (text): the game's on-screen notice (inventory_view.gd show_notice)
var map_pin_act: Callable                               # (kind, id, x, z, text): net.map_pin_act, the Map page's own marks (protocol 173)
var clan_note: String = ""                               # the server's last clan line (on_clan_note), shown on the Clan page
var _clan_name: LineEdit
var _map_page: MapPageScript                            # made at the first look and kept
var map_at: int = 0                                     # the map book page shown: 0 your own map, 1.. a Bark map read (protocol 191)
var wall_map = null                                     # Look closely (protocol 202, R-MAP-CLAN-WALL): the clan wall map shown in place of the book, read only
var wall_title: String = ""
var wall_at: Vector3 = Vector3.ZERO                     # where its frame hangs: the page opens there
var skill_sort: String = SkillTable.NAME                # the Skills table's column, and which way (view only)
var skill_descending: bool = false
var skill_selected: String = ""                         # the skill whose details show
var _skills_cfg: Dictionary = {}                        # skills.json, read at the first look
var _skill_scroll: ScrollContainer
var _level_px: float = 0.0                              # the Skill level and Class columns' widths, set by their headings
var _class_px: float = 0.0


class JournalFrame extends Control:
	var panels: Array = []                              # [rect, title]

	func _draw() -> void:
		ArtKit.draw_backdrop(self, Rect2(Vector2.ZERO, size))

		for p in panels:
			ArtKit.draw_panel(self, p[0])
			ArtKit.draw_title_plate(self, (p[0] as Rect2).position.x + 48.0, (p[0] as Rect2).position.y + 6.0, str(p[1]), false, (p[0] as Rect2).size.x - 96.0)


func setup(items, layer: CanvasLayer, book) -> void:
	_items = items
	_layer = layer
	_book = book
	_book.changed.connect(func() -> void:
		if open:
			_show())


# J: the Index; from the Index, close (decision 1).
func press_journal() -> void:
	if open and page == INDEX:
		close()
	else:
		show_page(INDEX)


# G, O and M (and the tabs and Index buttons): that page, opening the Journal if it is shut.
func show_page(which: String) -> void:
	page = which

	if not open:
		if _items.open:
			_items.toggle()   # one window at a time: the Journal replaces the inventory or the character screen

		if _items.character_open():
			_items.toggle_character()

		open = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if page == CLAN and clan_act.is_valid():
		clan_note = ""   # an old refusal is not shown on a fresh opening
		clan_act.call(Net.CLAN_ASK, "", "")   # the page fills in when the server answers

	if page == GOALS and (selected == "" or _book.row(selected).is_empty()):
		var first: Array = _book.unfinished(1)
		selected = str(first[0]["id"]) if not first.is_empty() else (str(_book.rows[0]["id"]) if not _book.rows.is_empty() else "")
		history.clear()

	_show()


# Look closely at a Clan map on the wall (protocol 202): the Map shows that wall map, read only, from its frame.
func show_wall(store, title: String, at: Vector3) -> void:
	wall_map = store
	wall_title = title
	wall_at = at
	show_page(MAP)


func close() -> void:
	if not open:
		return

	open = false
	wall_map = null   # the next M opens your own map book

	if _root != null and is_instance_valid(_root):
		_root.visible = false

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# Shows a goal's details. A link or a row pushes the goal shown before onto the Back list; nothing else changes (view only).
func select(id: String) -> void:
	if id == selected or _book.row(id).is_empty():
		return

	if selected != "":
		history.append(selected)

	selected = id
	_show()


func back() -> void:
	if history.is_empty():
		return

	selected = str(history.pop_back())
	_show()


# ------------------------------------------------------------------------------------------------ building

func _build() -> void:
	if _root != null and is_instance_valid(_root):
		return

	_root = Control.new()
	_root.name = "Journal"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP      # the world behind takes no clicks while the Journal is up
	_root.theme = _items._tooltip_theme()
	_frame = JournalFrame.new()
	_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_frame)
	_left = _column(LEFT)
	_right = _column(RIGHT)
	_whole = _column(WHOLE)
	_tabs = HBoxContainer.new()
	_tabs.position = TABS.position
	_tabs.size = TABS.size
	_tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	_tabs.add_theme_constant_override("separation", 12)
	_root.add_child(_tabs)
	_root.set_meta(&"ui_own_text", true)   # sizes its own text by the text size (ui_scale.gd)
	_root.set_meta(&"ui_own_scale", true)   # a full-canvas book laid out on fixed places: UI size leaves it whole (ui_scale.gd)
	_layer.add_child(_root)


func _column(panel: Rect2) -> VBoxContainer:
	var column: VBoxContainer = VBoxContainer.new()
	column.position = Vector2(panel.position.x + ArtKit.INSET, panel.position.y + TOP)
	column.size = Vector2(panel.size.x - 2.0 * ArtKit.INSET, panel.size.y - TOP - ArtKit.INSET)
	column.add_theme_constant_override("separation", 10)
	column.clip_contents = true
	_root.add_child(column)
	return column


func _show() -> void:
	_build()
	_root.visible = true
	var kept_scroll: int = _skill_scroll.scroll_vertical if page == SKILLS and _skill_scroll != null and is_instance_valid(_skill_scroll) else -1
	_skill_scroll = null

	for column in [_left, _right, _whole, _tabs]:
		for child in column.get_children():
			column.remove_child(child)

			if child != _map_page:
				child.queue_free()   # the map page is kept: its drawn blocks survive a page change

	_left.visible = page != MAP
	_right.visible = page != MAP
	_whole.visible = page == MAP

	if page == GOALS:
		_frame.panels = [[LEFT, "GOALS"], [RIGHT, "HOW TO"]]
		_show_goal_list()
		_show_details()
	elif page == SKILLS:
		_frame.panels = [[LEFT, "SKILLS"], [RIGHT, "SKILL"]]
		_show_skill_table()
		_show_skill_details()
	elif page == MAP:
		_frame.panels = [[WHOLE, "MAP"]]
		_show_map()
	elif page == CLAN:
		_frame.panels = [[LEFT, "CLAN"], [RIGHT, "CLAN BUSINESS"]]
		_show_clan()
	else:
		_frame.panels = [[LEFT, "JOURNAL"], [RIGHT, "INDEX"]]
		_show_index()

	_show_tabs()

	if kept_scroll > 0 and _skill_scroll != null:   # a refresh (the server's skills message) keeps the place in the table
		var scroll: ScrollContainer = _skill_scroll
		_layer.get_tree().process_frame.connect(func() -> void:
			if is_instance_valid(scroll):
				scroll.scroll_vertical = kept_scroll, CONNECT_ONE_SHOT)

	_frame.queue_redraw()


# The skills message arrived (inventory_view.gd _on_skills): a Skills page or the Index (Best line, your level) on show reads the new levels.
func refresh_skills() -> void:
	if open and page in [SKILLS, INDEX]:
		_show()


func _text(text: String, px: int, colour: Color, face: String = "garamond") -> Label:
	var label: Label = Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_override("font", ArtKit.font(face))
	label.add_theme_font_size_override("font_size", _items.text_px(px))
	label.add_theme_color_override("font_color", colour)
	return label


# A section head, as the recipe card's: Cinzel capitals in gold over a thin gold rule.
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


# A row as the recipe list's: a raised row, gold-edged when it is the chosen one.
func _row(text: String, chosen: bool, lit: bool, mark: Control, on_press: Callable) -> Button:
	var entry: Button = Button.new()
	entry.focus_mode = Control.FOCUS_NONE
	entry.alignment = HORIZONTAL_ALIGNMENT_LEFT
	entry.text = text
	entry.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # a long goal name at a big text size wraps onto a second line instead of being cut off (Dave 28 Nov 2026)
	entry.custom_minimum_size = Vector2(0.0, 44.0)
	entry.add_theme_font_override("font", ArtKit.font("garamond_semibold"))
	entry.add_theme_font_size_override("font_size", _items.text_px(22))
	entry.add_theme_color_override("font_color", ArtKit.CREAM if lit else ArtKit.DIM)
	entry.add_theme_color_override("font_hover_color", ArtKit.HEADING)
	InventoryLook.style_recipe_row(entry, lit, chosen, InventoryLook.unit_of(_items))

	if mark != null:
		var boxes: Array = []

		for look in ["normal", "hover", "pressed", "focus"]:
			var box: StyleBox = entry.get_theme_stylebox(look)

			if box != null and not boxes.has(box):   # hover and focus share one box
				boxes.append(box)
				box.content_margin_right += mark.custom_minimum_size.x + 10.0   # wrapped text keeps clear of the tick

		var holder: HBoxContainer = HBoxContainer.new()
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.set_anchors_preset(Control.PRESET_FULL_RECT)
		holder.alignment = BoxContainer.ALIGNMENT_END
		holder.add_child(mark)
		var air: Control = Control.new()
		air.custom_minimum_size = Vector2(10.0, 0.0)
		air.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(air)
		entry.add_child(holder)

	entry.pressed.connect(on_press)
	return entry


func _link(text: String, on_press: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # "Next: <a long goal>" wraps inside the panel at a big text size
	button.add_theme_font_override("font", ArtKit.font("garamond_semibold"))
	button.add_theme_font_size_override("font_size", _items.text_px(22))
	button.add_theme_color_override("font_color", ArtKit.HEADING)
	button.add_theme_color_override("font_hover_color", ArtKit.GOLD_BRIGHT)
	button.pressed.connect(on_press)
	return button


# ------------------------------------------------------------------------------------------------ pages

# The tab row: "<" turns back a page, a tab per page with the player's own key (the open one gold-edged), ">" turns on; no turning past either end.
func turn(step: int) -> void:
	var at: int = clampi(PAGES.find(page) + step, 0, PAGES.size() - 1)

	if PAGES[at] != page:
		show_page(PAGES[at])


func _show_tabs() -> void:
	var at: int = PAGES.find(page)
	_tabs.add_child(_tab("<  Page back", false, at > 0, func() -> void: turn(-1)))

	for which in PAGES:
		var named: Array = TAB_NAMES[which]
		_tabs.add_child(_tab("%s   %s" % [named[0], KeyBindings.label(str(named[1]))], which == page, true, func() -> void: show_page(which)))

	_tabs.add_child(_tab("Page on  >", false, at < PAGES.size() - 1, func() -> void: turn(1)))


func _tab(text: String, chosen: bool, can: bool, on_press: Callable) -> Button:
	var tab: Button = _row(text, chosen, can or chosen, null, on_press)
	tab.alignment = HORIZONTAL_ALIGNMENT_CENTER
	tab.autowrap_mode = TextServer.AUTOWRAP_OFF   # a tab sizes to its one line (rows wrap, tabs do not)
	tab.clip_text = false
	tab.disabled = not can
	tab.add_theme_stylebox_override("disabled", tab.get_theme_stylebox("normal"))   # a dim end button in the book's look, not the engine's grey
	tab.add_theme_color_override("font_disabled_color", ArtKit.DIM)
	tab.custom_minimum_size = Vector2(220.0, 48.0)
	return tab


func _show_index() -> void:
	_left.add_child(_section("Contents"))

	for entry in [[GOALS, "Goals", KeyBindings.label("goals")], [SKILLS, "Skills", KeyBindings.label("skills")], [MAP, "Map", KeyBindings.label("map")], [CLAN, "Clan", KeyBindings.label("clan")]]:
		var which: String = entry[0]
		_left.add_child(_row(("%s      %s" % [entry[1], entry[2]]).strip_edges(), false, true, null, func() -> void: show_page(which)))

	var filler: Control = Control.new()
	filler.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left.add_child(filler)
	_left.add_child(_text(_keys_line([["journal", "Index"], ["goals", "Goals"], ["skills", "Skills"], ["map", "Map"], ["clan", "Clan"]]), 18, ArtKit.DIM))
	_right.add_child(_section("Goals"))
	var total: int = _book.rows.size()
	_right.add_child(_text("%d of %d goals done." % [_book.done_count(), total] if total > 0 else "No goals have arrived yet.", 24, ArtKit.CREAM))

	for row in _book.unfinished(2):
		var id: String = str(row["id"])
		_right.add_child(_link("Next:  " + GoalBook.label(row), func() -> void:
			selected = id
			history.clear()
			show_page(GOALS)))

	_right.add_child(_section("Skills"))
	var best: Array = SkillTable.sorted(_skill_cfg(), SkillTable.rows(_skill_cfg(), _items.skill_rows), SkillTable.LEVEL, true)
	_right.add_child(_text("Best: %s %d, %s." % [best[0]["name"], int(best[0]["level"]), best[0]["class"]] if not best.is_empty() and int(best[0]["level"]) > 1 else "Nothing practised yet: you learn by doing.", 24, ArtKit.CREAM))
	_right.add_child(_text("Your level: %d (all your skill levels added up)." % SkillTable.level_of(best), 24, ArtKit.CREAM))   # R-PLAYER-LEVEL
	_right.add_child(_section("Map"))
	_right.add_child(_text("Not drawn yet: see the Map page.", 24, ArtKit.CREAM))


# ------------------------------------------------------------------------------------------------ the Clan page (R-SOCIAL-CLANS)

# The server's Clan page (protocol 172); a Clan page on show is drawn again.
func on_clan_page(new_page: Dictionary) -> void:
	var had: Array = (clan.get("invites", []) as Array).map(func(i) -> String: return str(i[0]))
	clan = new_page

	for invite in clan.get("invites", []):   # [clan id, clan name, inviter]: a new invite is said on screen, not only in the chat (Dave 6 Dec 2026)
		if not had.has(str(invite[0])) and notice.is_valid():
			notice.call("%s invites you to the clan %s. Press %s and Join." % [invite[2], invite[1], KeyBindings.label("clan")])

	if open and page == CLAN:
		_show()


# A link beside a name keeps to one line (a wrapping button in a row measures itself tall).
func _one_line(button: Button) -> Button:
	button.autowrap_mode = TextServer.AUTOWRAP_OFF
	return button


# A clan line from the server (a chat line with no speaker on the Clan channel): kept for the Clan page, where the chat's lines are hidden.
func on_clan_note(text: String) -> void:
	clan_note = text

	if open and page == CLAN:
		_show()


func _clan_do(kind: int, who: String = "", text: String = "") -> void:
	if clan_act.is_valid():
		clan_act.call(kind, who, text)


func _show_clan() -> void:
	var in_clan: bool = str(clan.get("clan", "")) != ""
	var elder: bool = bool(clan.get("elder", false))

	if clan_note != "":
		_right.add_child(_text(clan_note, 22, ArtKit.GOLD_BRIGHT))   # the server's last clan word (a refused name, an invite): the chat's lines are hidden under the Journal

	if not in_clan:   # how to found and how to join, on the page itself (Dave 4 Dec 2026: "its not clear how to found a clan or to join one", "On the clan page it should tell us")
		_left.add_child(_section("You are not in a clan"))
		_left.add_child(_text("There are two ways into a clan.", 24, ArtKit.CREAM))
		_left.add_child(_section("Found a clan"))
		_left.add_child(_text("Type a name for your clan in the box on the right (3 to 24 letters) and press Found the clan. You become its first elder, and you can invite other players.", 22, ArtKit.CREAM))
		_left.add_child(_section("Join a clan"))
		_left.add_child(_text("Clans take members by invite. Ask an elder of the clan to invite you while you are both playing: they press Invite beside your name on their own Clan page. Your invite then shows on the right of this page: press Join.", 22, ArtKit.CREAM))
	else:
		_left.add_child(_section(str(clan["clan"])))
		var list: VBoxContainer = VBoxContainer.new()
		list.add_theme_constant_override("separation", 6)
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var scroll: ScrollContainer = ScrollContainer.new()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.add_child(list)
		_left.add_child(scroll)

		for member in clan.get("members", []):   # [tag, name, elder, online, me]
			var line: HBoxContainer = HBoxContainer.new()
			line.add_theme_constant_override("separation", 14)
			var words: String = "%s%s%s" % [member[1], "  (you)" if bool(member[4]) else "", "  -  Elder" if bool(member[2]) else "  -  Member"]
			var label: Label = _text(words, 24, ArtKit.CREAM if bool(member[3]) else ArtKit.DIM)
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.autowrap_mode = TextServer.AUTOWRAP_OFF   # one line a member: a wrapping label beside the links measured itself tall (180 px gaps, Lane A 2 Dec 2026)
			label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			label.clip_text = true
			label.tooltip_text = "Online" if bool(member[3]) else "Offline"
			label.mouse_filter = Control.MOUSE_FILTER_PASS
			line.add_child(label)
			var tag: String = str(member[0])

			if elder and not bool(member[4]):
				if not bool(member[2]):
					line.add_child(_one_line(_link("Make elder", func() -> void: _clan_do(Net.CLAN_MAKE_ELDER, tag))))

				line.add_child(_one_line(_link("Vote to remove", func() -> void: _clan_do(Net.CLAN_VOTE_KICK, tag))))

			list.add_child(line)

		_left.add_child(_text("Grey names are offline. Elders invite, make elders and start a vote to remove someone; every other elder must agree.", 18, ArtKit.DIM))

	for vote in clan.get("votes", []):   # [tag, name, can vote, yes, needed]
		_right.add_child(_section("Vote: remove %s" % vote[1]))
		_right.add_child(_text("%d of %d elders have said yes. The vote ends when the last elder votes; all must agree." % [int(vote[3]), int(vote[4])], 22, ArtKit.CREAM))

		if bool(vote[2]):
			var tag: String = str(vote[0])
			var buttons: HBoxContainer = HBoxContainer.new()
			buttons.add_theme_constant_override("separation", 30)
			buttons.add_child(_one_line(_link("Yes, remove them", func() -> void: _clan_do(Net.CLAN_VOTE_YES, tag))))
			buttons.add_child(_one_line(_link("No, they stay", func() -> void: _clan_do(Net.CLAN_VOTE_NO, tag))))
			_right.add_child(buttons)

	if not in_clan:
		_right.add_child(_section("Your invites"))

		if (clan.get("invites", []) as Array).is_empty():
			_right.add_child(_text("No invites yet.", 22, ArtKit.DIM))

		for invite in clan.get("invites", []):   # [clan id, clan name, inviter]
			var id: String = str(invite[0])
			_right.add_child(_text("%s invites you to the clan %s." % [invite[2], invite[1]], 22, ArtKit.CREAM))
			var buttons: HBoxContainer = HBoxContainer.new()
			buttons.add_theme_constant_override("separation", 30)
			buttons.add_child(_one_line(_link("Join", func() -> void: _clan_do(Net.CLAN_ACCEPT, id))))   # _one_line: a wrapping link in a row was zero wide (12155: no Join button)
			buttons.add_child(_one_line(_link("Decline", func() -> void: _clan_do(Net.CLAN_DECLINE, id))))
			_right.add_child(buttons)

		_right.add_child(_section("Found a clan"))
		var typed: String = _clan_name.text if _clan_name != null and is_instance_valid(_clan_name) else ""   # a redraw (a refused name) keeps what was typed
		_clan_name = LineEdit.new()
		_clan_name.text = typed
		_clan_name.placeholder_text = "The clan's name"
		_clan_name.max_length = 24
		_clan_name.add_theme_font_size_override("font_size", _items.text_px(22))
		_right.add_child(_clan_name)
		var name_box: LineEdit = _clan_name
		var found_it: Callable = func() -> void: _clan_do(Net.CLAN_FOUND, "", name_box.text)
		_clan_name.text_submitted.connect(func(_typed: String) -> void: found_it.call())   # Enter in the box founds it too
		_right.add_child(_row("Found the clan", false, true, null, found_it))
		return

	if elder:
		_right.add_child(_section("Invite"))
		var loose: Array = clan.get("free", [])

		if loose.is_empty():
			_right.add_child(_text("Everyone playing now is in a clan or already invited.", 22, ArtKit.DIM))
		else:
			_right.add_child(_text("Players playing now who are not in a clan. Press one to invite them; they join from their own Clan page.", 20, ArtKit.DIM))

		for other in loose:   # [tag, name]
			var tag: String = str(other[0])
			_right.add_child(_link("Invite %s" % other[1], func() -> void: _clan_do(Net.CLAN_INVITE, tag)))

	_right.add_child(_section("Clan land"))   # G13 slice 1: [radius m, who claimed it, you stand on it]
	var land: Array = clan.get("land", [])

	if land.size() >= 3:
		_right.add_child(_text("%s claimed a circle of %d m for the clan. Only clan members build there.%s" % [land[1], int(land[0]), " You stand on it now." if bool(land[2]) else ""], 22, ArtKit.CREAM))

		_right.add_child(_text("The clan's hall is made." if land.size() >= 6 and bool(land[5]) else "No hall yet. An elder makes it from under a roof on the land; the land then grows.", 20, ArtKit.DIM))

		if land.size() >= 8:   # [6] days paid ahead, [7] copper a day (slice 3)
			_right.add_child(_text("Upkeep: %d copper a day. Paid for %d more days." % [int(land[7]), int(land[6])] if int(land[6]) > 0 else "Upkeep: %d copper a day. It is not paid: others may build on the land." % int(land[7]), 20, ArtKit.CREAM if int(land[6]) > 0 else ArtKit.GOLD_BRIGHT))
			var pay: HBoxContainer = HBoxContainer.new()
			pay.add_theme_constant_override("separation", 30)
			pay.add_child(_one_line(_link("Pay 7 days", func() -> void: _clan_do(Net.CLAN_PAY, "", "7"))))
			pay.add_child(_one_line(_link("Pay up to 30 days", func() -> void: _clan_do(Net.CLAN_PAY, "", "30"))))   # 30 = land_most_days: the server pays only the days left to it (plan pass 4)
			_right.add_child(pay)

		if elder and bool(land[2]):
			_right.add_child(_link("Make this our hall" if land.size() < 6 or not bool(land[5]) else "Move the hall here", func() -> void: _clan_do(Net.CLAN_HALL)))

		if elder:
			_right.add_child(_link("Give up the land", func() -> void: _clan_do(Net.CLAN_UNCLAIM)))
	else:
		_right.add_child(_text("The clan has no land. An elder claims the circle round where they stand; then only clan members build there.", 22, ArtKit.DIM if not elder else ArtKit.CREAM))

		if elder:
			_right.add_child(_link("Claim land here", func() -> void: _clan_do(Net.CLAN_CLAIM)))

	_right.add_child(_section("Leave"))
	_right.add_child(_link("Leave the clan", func() -> void: _clan_do(Net.CLAN_LEAVE)))


func _show_goal_list() -> void:
	_list_scroll = ScrollContainer.new()
	_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_left.add_child(_list_scroll)
	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 3)
	_list_scroll.add_child(list)
	var chosen_row: Control = null

	for row in _book.rows:
		var id: String = str(row["id"])
		var done: bool = bool(row["done"])
		var entry: Button = _row(GoalBook.label(row), id == selected, not done, InventoryLook.tick_mark(_items.text_px(22), done), func() -> void: select(id))
		entry.tooltip_text = "Done" if done else "Not done yet"
		list.add_child(entry)

		if id == selected:
			chosen_row = entry

	if chosen_row != null:
		var scroll: ScrollContainer = _list_scroll
		var reveal: Callable = func() -> void:
			if is_instance_valid(scroll) and is_instance_valid(chosen_row):
				scroll.ensure_control_visible(chosen_row)

		_layer.get_tree().process_frame.connect(reveal, CONNECT_ONE_SHOT)   # after the rows are laid out

	_left.add_child(_text("%d of %d done" % [_book.done_count(), _book.rows.size()], 18, ArtKit.DIM))
	_left.add_child(notices_switch())


# The goal notices switch under the list (R-HUD-GOAL-NOTICES-OFF): green on, red off; the same saved setting as the hint card's Shift+Enter.
func notices_switch() -> CheckButton:
	var switch: CheckButton = CheckButton.new()
	switch.focus_mode = Control.FOCUS_NONE
	switch.add_theme_font_size_override("font_size", _items.text_px(18) if _items != null else 18)
	var paint: Callable = func(on: bool) -> void:
		switch.text = "Goal notices: on" if on else "Goal notices: off"
		switch.modulate = NOTICES_ON if on else NOTICES_OFF

	switch.button_pressed = HintCard.notices_on()
	paint.call(switch.button_pressed)
	switch.toggled.connect(func(on: bool) -> void:
		HintCard.set_notices(on)
		paint.call(on))
	return switch


func _show_details() -> void:
	var row: Dictionary = _book.row(selected)

	if row.is_empty():
		_right.add_child(_text("No goals have arrived yet.", 24, ArtKit.CREAM))
		return

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_right.add_child(scroll)
	var card: VBoxContainer = VBoxContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_constant_override("separation", 10)
	scroll.add_child(card)
	card.add_child(_text(str(row["title"]), 34, ArtKit.HEADING, "cinzel_bold"))
	var open_text: String = "Not done yet: it counts on its own as you play."

	if int(row.get("need", 1)) > 1:   # the count, as the list row shows it beside the title
		open_text = "Not done yet: %d of %d so far. It counts on its own as you play." % [mini(int(row.get("have", 0)), int(row["need"])), int(row["need"])]

	card.add_child(_text("Done" if bool(row["done"]) else open_text, 22, ArtKit.WEAR_GOOD if bool(row["done"]) else ArtKit.CREAM))

	if not bool(row["done"]):   # track it on the Goals box's second line (Dave 3 Dec 2026, R-HUD-GOAL-TRACK); a change redraws this page through `changed`
		var id: String = selected
		card.add_child(_link("Stop tracking this goal" if _book.tracked == id else "Track this goal on the Goals box", func() -> void: _book.track("" if _book.tracked == id else id)))
	card.add_child(_section("Reward"))
	var reward: RichTextLabel = _items.make_coin_label(_items.text_px(24))
	reward.add_theme_color_override("default_color", ArtKit.CREAM)
	var segments: Array = []

	if int(row["copper"]) > 0:
		segments.append(int(row["copper"]))

	if str(row["item"]) != "" and int(row["item_n"]) > 0:
		var number: int = _items.table.number_of(str(row["item"]))
		segments.append(("  " if not segments.is_empty() else "") + "%d %s" % [int(row["item_n"]), _items.table.name_of(number) if number > 0 else str(row["item"])])

	if segments.is_empty():
		segments.append(0)

	_items.fill_coin_line(reward, segments)
	card.add_child(reward)
	card.add_child(_section("How to"))
	card.add_child(_text(KeyBindings.localize(str(row["howto"])) if str(row["howto"]) != "" else "No instructions yet.", 24, ArtKit.CREAM))   # the player's own keys
	var firsts: PackedStringArray = row["after"]

	if not firsts.is_empty():
		card.add_child(_section("Learn first"))

		for id in firsts:
			card.add_child(_goal_link(str(id)))

	var leads: Array = _book.rows.filter(func(r): return (r["after"] as PackedStringArray).has(selected))

	if not leads.is_empty():
		card.add_child(_section("Leads to"))

		for r in leads:
			card.add_child(_goal_link(str(r["id"])))

	if not history.is_empty():
		var back_to: Dictionary = _book.row(str(history[-1]))
		card.add_child(_link("Back to " + str(back_to.get("title", "the last goal")), back))


func _goal_link(id: String) -> Control:
	var row: Dictionary = _book.row(id)

	if row.is_empty():
		return _text(id, 22, ArtKit.DIM)

	return _link(("✓  " if bool(row["done"]) else "•  ") + GoalBook.label(row), func() -> void: select(id))


func _show_map() -> void:
	if _map_page == null or not is_instance_valid(_map_page):
		_map_page = MapPageScript.new()
		_map_page.name = "MapPage"
		_map_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_map_page.where = _items._player_position
		_map_page.tracking = func() -> float: return float(_items.skill_level_of("tracking"))
		_map_page.pin_act = func(kind: int, id: int, x: float, z: float, text: String) -> void:
			if map_pin_act.is_valid():
				map_pin_act.call(kind, id, x, z, text)
		_map_page.turn_book = turn_map
		_map_page.clan_land = func() -> Array: return [clan.get("land", []), str(clan.get("clan", ""))]   # G13: the clan's land on the map

		if map_knowledge != null:
			map_knowledge.pages_changed.connect(func() -> void:
				if open and page == MAP:
					_show())

	var pages: Array = map_knowledge.pages if map_knowledge != null else []
	map_at = clampi(map_at, 0, pages.size())
	var shown = map_knowledge if map_at == 0 else pages[map_at - 1][2]

	if wall_map != null:
		shown = wall_map

	if _map_page.knowledge != shown:
		_map_page.knowledge = shown
		_map_page.bark_window = false

	_map_page.editable = map_at == 0 and wall_map == null
	_map_page.show_you = wall_map == null   # Look closely: the wall map's own marks, no "you" stamp over the hall

	if wall_map != null:
		_map_page.follow = false
		_map_page.centre = _map_page._world_to_sketch(wall_at)   # the wall map opens on its frame, wherever its land lies
		_whole.add_child(_wall_row())
		_whole.add_child(_map_page)
		_whole.add_child(_text("Wheel  Zoom      Drag  Move      " + _keys_line([["journal", "Index"], ["goals", "Goals"]]), 18, ArtKit.DIM))
		return

	if map_at == 0:
		_map_page.follow = true   # each opening starts on where you stand
	else:
		_map_page.centre_on_blocks()   # a Bark map page starts on its own ground, wherever you stand
	_whole.add_child(_map_book_row(pages))
	_whole.add_child(_map_page)
	var page_keys: String = "Left, Right  Turn the page      " if not pages.is_empty() else ""

	if map_at == 0:
		_whole.add_child(_text("Double-click  Add a mark      Click a mark  Name, remove      Wheel  Zoom      Drag  Move      " + page_keys + _keys_line([["journal", "Index"], ["goals", "Goals"]]), 18, ArtKit.DIM))
	else:
		_whole.add_child(_text("Wheel  Zoom      Drag  Move      " + page_keys + _keys_line([["journal", "Index"], ["goals", "Goals"]]), 18, ArtKit.DIM))


# The map book line over the Map (Dave 15 and 17 Dec 2026, R-MAP-BARK-SHARE): which page shows, page turns, and the page's buttons. Your own
# page draws a Bark map of the square window; a Bark map's page merges into your own map or comes out of the book.
func _map_book_row(pages: Array) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var title: String = "Page 1 of %d: Your map" % (pages.size() + 1) if map_at == 0 else "Page %d of %d: Map of %s" % [map_at + 1, pages.size() + 1, str(pages[map_at - 1][1]) if str(pages[map_at - 1][1]) != "" else "an unknown hand"]

	if not pages.is_empty():
		row.add_child(_one_line(_link("<", func() -> void: turn_map(-1))))

	var label: Label = _text(title, 22, ArtKit.HEADING)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(label)

	if not pages.is_empty():
		row.add_child(_one_line(_link(">", func() -> void: turn_map(1))))

	var gap: Control = Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(gap)

	if map_at == 0 and _map_page.bark_window:
		row.add_child(_text("Click the map to move the window.", 18, ArtKit.DIM))
		row.add_child(_one_line(_link("Draw it on Bark", func() -> void:
			_map_page.stop_window()
			_page_act(Net.MAP_DRAW, 0, _map_page.window_at)
			_show())))
		row.add_child(_one_line(_link("Cancel", func() -> void:
			_map_page.stop_window()
			_show())))
	elif map_at == 0:
		row.add_child(_one_line(_link("Make a Bark map", func() -> void:
			_map_page.start_window()
			_show())))
	else:
		row.add_child(_one_line(_link("Merge into my map", func() -> void: _page_act(Net.MAP_MERGE, map_at))))
		row.add_child(_one_line(_link("Take out page", func() -> void: _page_act(Net.MAP_DROP, map_at))))

	return row


# The line over a clan wall map (Look closely): its name, and the way back to your own map book.
func _wall_row() -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var label: Label = _text("%s (on the wall)" % wall_title, 22, ArtKit.HEADING)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(label)
	var gap: Control = Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(gap)
	row.add_child(_one_line(_link("Back to my map", func() -> void:
		wall_map = null
		_show())))
	return row


func _page_act(kind: int, id: int, at: Vector2 = Vector2.ZERO) -> void:
	if map_pin_act.is_valid():
		map_pin_act.call(kind, id, at.x, at.y, "")


# Turns the map book a page (the arrow keys or the < > beside the page name); no turning past either end.
func turn_map(step: int) -> void:
	if wall_map != null:
		return   # the wall map is one sheet: no pages to turn (Back to my map leaves it)

	var count: int = map_knowledge.pages.size() + 1 if map_knowledge != null else 1
	var at: int = clampi(map_at + step, 0, count - 1)

	if at != map_at:
		map_at = at

		if _map_page != null:
			_map_page.bark_window = false

		_show()


# The key line at a page's foot, with the player's own keys: "J  Index      G  Goals      Esc  Close".
func _keys_line(actions: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()

	for action in actions:
		parts.append("%s  %s" % [KeyBindings.label(str(action[0])), str(action[1])])

	parts.append("Esc  Close")
	return "      ".join(parts)


func _skill_cfg() -> Dictionary:
	if _skills_cfg.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/skills.json"))
		_skills_cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {"skills": {}, "system": {}}

	return _skills_cfg


# A heading press: sort by that column; the column already sorted by turns the other way.
func sort_skills(column: String) -> void:
	skill_descending = not skill_descending if column == skill_sort else false
	skill_sort = column
	_show()


func select_skill(id: String) -> void:
	skill_selected = id
	_show()


# The three cells of a table line, the name taking the room left; the level and class columns are as wide at every text size as their text needs.
func _cells(controls: Array) -> HBoxContainer:
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", _items.text_px(12))

	for i in controls.size():
		var cell: Control = controls[i]
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL if i == 0 else Control.SIZE_SHRINK_END
		cell.custom_minimum_size.x = 0.0 if i == 0 else float(_items.text_px(130 if i == 1 else 140))

		if i > 0 and (_level_px if i == 1 else _class_px) > cell.custom_minimum_size.x:
			cell.custom_minimum_size.x = _level_px if i == 1 else _class_px   # as wide as its heading
		line.add_child(cell)

	return line


func _show_skill_table() -> void:
	var cfg: Dictionary = _skill_cfg()
	var rows: Array = SkillTable.sorted(cfg, SkillTable.rows(cfg, _items.skill_rows), skill_sort, skill_descending)

	if skill_selected == "" or not rows.any(func(r): return str(r["id"]) == skill_selected):
		skill_selected = str(rows[0]["id"]) if not rows.is_empty() else ""

	# The headings: buttons that sort, the sorted one marked with which way.
	var heads: Array = []

	for column in [[SkillTable.NAME, "Name"], [SkillTable.LEVEL, "Skill level"], [SkillTable.CLASS, "Class"]]:
		var which: String = column[0]
		var head: Button = Button.new()
		head.flat = true
		head.focus_mode = Control.FOCUS_NONE
		head.alignment = HORIZONTAL_ALIGNMENT_LEFT
		head.text = str(column[1]) + ((" ▼" if skill_descending else " ▲") if which == skill_sort else "")
		head.tooltip_text = "Sort by %s (click again for the other way)" % str(column[1]).to_lower()
		head.add_theme_font_override("font", ArtKit.font("cinzel"))
		head.add_theme_font_size_override("font_size", _items.text_px(20))
		head.add_theme_color_override("font_color", ArtKit.HEADING)
		head.add_theme_color_override("font_hover_color", ArtKit.GOLD_BRIGHT)
		head.pressed.connect(func() -> void: sort_skills(which))
		heads.append(head)

	var heading: HBoxContainer = _cells(heads)
	heading.name = "SkillHeadings"
	var heading_box: MarginContainer = MarginContainer.new()   # the same insets as a row's cells, so each heading sits over its column
	heading_box.add_theme_constant_override("margin_left", _items.text_px(14))
	heading_box.add_child(heading)
	_left.add_child(heading_box)
	_level_px = maxf(float(_items.text_px(130)), (heads[1] as Button).get_combined_minimum_size().x)
	_class_px = maxf(float(_items.text_px(140)), (heads[2] as Button).get_combined_minimum_size().x)

	for i in [1, 2]:
		(heads[i] as Control).custom_minimum_size.x = _level_px if i == 1 else _class_px
	_skill_scroll = ScrollContainer.new()
	_skill_scroll.name = "SkillTable"
	_skill_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_skill_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_left.add_child(_skill_scroll)
	heading_box.add_theme_constant_override("margin_right", _items.text_px(10) + int(_skill_scroll.get_v_scroll_bar().get_combined_minimum_size().x))   # the rows are narrower by the scroll bar
	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 3)
	_skill_scroll.add_child(list)

	for r in rows:
		list.add_child(_skill_line(r))

	if rows.is_empty():
		list.add_child(_text("No skills yet. What you learn by doing will be listed here.", 22, ArtKit.CREAM))

	_left.add_child(_text(_keys_line([["journal", "Index"]]), 18, ArtKit.DIM))


# One table line: a raised row (gold-edged when chosen) holding the three cells. A locked skill is dim and shows what opens it; a skill at the
# top of its class shows its level in blue, with "needs training to go further" in the tooltip and the details.
func _skill_line(r: Dictionary) -> Button:
	var id: String = str(r["id"])
	var lit: bool = str(r["locked"]) == ""
	var entry: Button = _row("", id == skill_selected, lit, null, func() -> void: select_skill(id))
	entry.name = "Skill_" + id
	entry.clip_text = false
	entry.tooltip_text = _skill_note(r)
	var px: int = 22
	var name_cell: Label = _text(str(r["name"]), px, ArtKit.CREAM if lit else ArtKit.DIM, "garamond_semibold")
	var level_cell: Label = _text(str(int(r["level"])) if lit else "locked", px, (Color(0.6, 0.85, 1.0) if bool(r["wall"]) else ArtKit.CREAM) if lit else ArtKit.DIM, "garamond_semibold")
	var class_cell: Label = _text(str(r["class"]) if lit else "", px, ArtKit.CREAM, "garamond_semibold")
	var cells: HBoxContainer = _cells([name_cell, level_cell, class_cell])

	for cell in [name_cell, level_cell, class_cell]:
		(cell as Label).autowrap_mode = TextServer.AUTOWRAP_OFF
		(cell as Label).vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		(cell as Label).mouse_filter = Control.MOUSE_FILTER_IGNORE

	cells.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cells.set_anchors_preset(Control.PRESET_FULL_RECT)
	cells.offset_left = float(_items.text_px(14))
	cells.offset_right = -float(_items.text_px(10))
	entry.add_child(cells)
	entry.custom_minimum_size.y = maxf(entry.custom_minimum_size.y, float(_items.text_px(px)) * 1.7)
	return entry


# What a skill needs next, in a few words: the tooltip of its line and the first line under its name.
func _skill_note(r: Dictionary) -> String:
	if bool(r["planned"]):
		return "Planned: nothing practises it yet."

	if str(r["locked"]) != "":
		return "Locked: needs %s." % str(r["locked"])

	if bool(r["wall"]):
		var who: Array = SkillTable.teachers_of(str(r["id"]))
		return "Needs training to go further" + (" (ask " + ", ".join(who) + ")." if not who.is_empty() else ".")

	if int(r["level"]) >= int(r["cap"]):
		return "At the top."

	return "Rises by use, up to %d." % _use_top(r)


# The highest level use reaches: one under the cap (a trainer opens the next class), the top itself in Master.
func _use_top(r: Dictionary) -> int:
	return int(r["cap"]) - (0 if int(r["cap"]) >= int(_skill_cfg().get("system", {}).get("max_value", 100)) else 1)


func _show_skill_details() -> void:
	var cfg: Dictionary = _skill_cfg()
	var rows: Array = SkillTable.rows(cfg, _items.skill_rows)
	var found: Array = rows.filter(func(r): return str(r["id"]) == skill_selected)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_right.add_child(scroll)
	var card: VBoxContainer = VBoxContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_constant_override("separation", 10)
	scroll.add_child(card)

	if not found.is_empty():
		var r: Dictionary = found[0]
		card.add_child(_text(str(r["name"]), 34, ArtKit.HEADING, "cinzel_bold"))
		# What the skill is, how it rises and what it does (Dave 2 Dec 2026: "Every skill should explain the skill and how to level it and what it helps with").
		var def: Dictionary = cfg.get("skills", {}).get(str(r["id"]), {})

		if str(def.get("about", "")) != "":
			card.add_child(_text(str(def["about"]), 24, ArtKit.CREAM))

		for part in [["How to raise it", "raise"], ["What it helps", "helps"]]:
			if str(def.get(str(part[1]), "")) != "":
				card.add_child(_section(str(part[0])))
				card.add_child(_text(str(def[str(part[1])]), 22, ArtKit.CREAM))

		card.add_child(_section("Your level"))

		if str(r["locked"]) == "":
			card.add_child(_text("Skill level %d of %d, %s." % [int(r["level"]), int(cfg.get("system", {}).get("max_value", 100)), str(r["class"])], 24, ArtKit.CREAM))

		card.add_child(_text(_skill_note(r), 22, Color(0.6, 0.85, 1.0) if bool(r["wall"]) else ArtKit.CREAM))
		var more: PackedStringArray = PackedStringArray()

		if str(r["locked"]) == "" and not bool(r["planned"]) and int(r["to_next"]) >= 0 and int(r["level"]) < _use_top(r):
			more.append("%d%% of the way to %d." % [int(r["to_next"]), int(r["level"]) + 1])

		if int(r["trained"]) > 0:
			more.append("Trained %d time%s." % [int(r["trained"]), "" if int(r["trained"]) == 1 else "s"])

		if bool(r["today"]):
			more.append("Practised today" + (", %d%% of the day's gain left." % int(r["day_left"]) if int(r["day_left"]) >= 0 else "."))

		if bool(r["rusty"]):
			more.append("Rusty: unused for a while. Practice brings it back quickly.")

		for line in more:
			card.add_child(_text(line, 22, ArtKit.CREAM))

		var lessons: Array = SkillTable.lessons_of(str(r["id"]))

		if not lessons.is_empty():
			card.add_child(_section("Lessons"))

			for lesson in lessons:
				card.add_child(_text(str(lesson), 22, ArtKit.CREAM))

	card.add_child(_section("Classes"))

	for line in SkillTable.class_lines(cfg):
		card.add_child(_text(line, 20, ArtKit.CREAM))

	card.add_child(_text("A trainer teaches you only at the top of a class (24, 49 or 74); the lesson starts you at the next.", 20, ArtKit.DIM))
