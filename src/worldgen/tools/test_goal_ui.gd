extends SceneTree

# The client side of the goals (protocol 119; docs/design/PLAYER_JOURNAL_GOALS_UI.md, GOALS-REPAIR WP-GUIDE-UI): the goal book keeps the server's list,
# a rejoin's list is silent and a goal_done announces once; the upper-right Goals box shows the first two unfinished titles in the authored order (one
# when one is left, hidden when none); the Goal Achieved placard queues completions one at a time, fits a long name, finds Dave's art and the fanfare,
# and takes no input; a goal with an amount shows its count after its title while unfinished (protocol 122, Dave 14 Nov 2026). Looks, motion and sound are for the eye and ear (NEEDS PLAYER VERIFICATION); this checks the logic.
#   godot --headless --path . --script res://src/worldgen/tools/test_goal_ui.gd

const GoalBook := preload("res://src/client/ui/goals/goal_book.gd")
const GoalsHud := preload("res://src/client/ui/goals/goals_hud.gd")
const GoalPlacard := preload("res://src/client/ui/goals/goal_placard.gd")
const Journal := preload("res://src/client/ui/goals/journal_view.gd")
const ViewScript := preload("res://src/client/inventory_view.gd")
const ArtKit := preload("res://src/client/ui/art_kit.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const Bindings := preload("res://src/client/key_bindings.gd")
const MapKnowledge := preload("res://src/client/map_knowledge.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func row(id: String, title: String, done: bool, after: Array = [], copper: int = 3, need: int = 1, have: int = 0) -> Array:
	return [id, title, "How to " + title, copper, "", 0, PackedStringArray(after), done, need, have]


func _key(code: int, ctrl: bool = false, shift: bool = false) -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code as Key
	event.ctrl_pressed = ctrl
	event.shift_pressed = shift
	event.pressed = true
	return event


# Every Label's and Button's text under `node`.
func _collect(node: Node, into: Array) -> void:
	for child in node.get_children():
		if (child is Label or child is Button) and child.is_visible_in_tree():
			into.append(str(child.text))

		_collect(child, into)


func _initialize() -> void:   # nodes added to root enter the tree only after a frame (as test_art_kit / test_inventory_frame wait); the Journal's text sizing reads the viewport
	var net: Node = Net.new()
	var methods: Array = net.get_method_list().map(func(m): return str(m["name"]))
	net.free()
	check(Net.PROTOCOL_VERSION >= 122 and methods.has("goals") and methods.has("goal_done") and methods.has("goal_progress"), "protocol 122 carries goals, goal_done and goal_progress (%d)" % Net.PROTOCOL_VERSION)

	# The book.
	var book = GoalBook.new()
	var heard: Array = []
	var changes: Array = [0]
	book.achieved.connect(func(r, copper): heard.append([r["id"], copper]))
	book.changed.connect(func(): changes[0] += 1)
	book.on_goals([row("drink", "Drink fresh water", true), row("fibre", "Gather plant fiber", false), row("twine", "Twist twine", false, ["fibre"]), row("axe", "Make a Stone - Axe", false, ["twine"])])
	check(book.rows.size() == 4 and heard.is_empty() and changes[0] == 1, "the join's list fills the book silently, done goals included")
	check(GoalsHud.titles(book) == PackedStringArray(["Gather plant fiber", "Twist twine"]), "the box shows the first two unfinished goals in the authored order (%s)" % str(GoalsHud.titles(book)))
	# Dave 3 Dec 2026 (R-HUD-GOAL-TRACK): the first line stays the next goal not done; a tracked goal is the second line until it is done.
	var before_track: int = changes[0]
	check(book.track("axe") and changes[0] == before_track + 1 and GoalsHud.titles(book) == PackedStringArray(["Gather plant fiber", "Make a Stone - Axe"]), "a tracked goal is the second line, the next goal not done stays first (%s)" % str(GoalsHud.titles(book)))
	check(not book.track("axe") and not book.track("drink") and book.tracked == "axe", "tracking it again, or a done goal, changes nothing")
	book.track("fibre")
	check(GoalsHud.titles(book) == PackedStringArray(["Gather plant fiber", "Twist twine"]), "tracking the first-line goal shows the next one second (%s)" % str(GoalsHud.titles(book)))
	book.track("axe")
	book.rows[3]["done"] = true   # the tracked goal finished: back to the original two lines
	check(GoalsHud.titles(book) == PackedStringArray(["Gather plant fiber", "Twist twine"]), "a finished tracked goal leaves the box as before (%s)" % str(GoalsHud.titles(book)))
	book.rows[3]["done"] = false
	check(book.track("") and book.tracked == "" and GoalsHud.titles(book) == PackedStringArray(["Gather plant fiber", "Twist twine"]), "stop tracking: back to the first two not done")
	Bindings.use_path("user://test_goal_ui_keys.json")   # no saved file here: the defaults
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_goal_ui_keys.json"))
	check(GoalsHud.howto_line(book) == "G: how to do these", "the box names the key for the how-to while few goals are done (%s)" % GoalsHud.howto_line(book))
	book.on_done("twine", 0)
	check(heard == [["twine", 0]] and bool(book.row("twine")["done"]), "a goal_done out of order marks it done and announces it")
	check(GoalsHud.titles(book) == PackedStringArray(["Gather plant fiber", "Make a Stone - Axe"]), "and the box moves on to the next unfinished one (%s)" % str(GoalsHud.titles(book)))
	book.on_done("twine", 0)
	check(heard.size() == 1, "a repeated goal_done is not announced again")
	book.on_goals([row("drink", "Drink fresh water", true), row("fibre", "Gather plant fiber", true), row("twine", "Twist twine", true, ["fibre"]), row("axe", "Make a Stone - Axe", false, ["twine"])])
	check(heard.size() == 1 and GoalsHud.titles(book) == PackedStringArray(["Make a Stone - Axe"]), "a rejoin's list replays nothing; one goal left shows one title")
	check(GoalsHud.howto_line(book) == "", "the how-to line goes once the first three goals are done")
	book.on_done("axe", 5)
	check(GoalsHud.titles(book).is_empty() and book.done_count() == 4, "with every goal done the box has nothing to show")
	book.on_done("unknown_goal", 2)
	check(heard[-1] == ["unknown_goal", 2], "a goal_done for a goal not in the list is still announced once (by its id)")
	check(book.row("twine")["after"] == PackedStringArray(["fibre"]) and str(book.row("twine")["howto"]) == "How to Twist twine", "a row keeps its how-to and the goals taught first (the Journal's links)")

	# Counts (Dave 14 Nov 2026: "Gather plant fiber 0/50" ... "for everything except single items like "Make a stone axe"").
	book.on_goals([row("fibre", "Gather plant fiber", false, [], 3, 12, 0), row("axe", "Make a Stone - Axe", false), row("twine", "Twist twine", false, [], 3, 2, 1)])
	check(GoalsHud.titles(book) == PackedStringArray(["Gather plant fiber 0/12", "Make a Stone - Axe"]), "a goal with an amount shows its count from 0; a single item shows its plain title (%s)" % str(GoalsHud.titles(book)))
	var moved: Array = [changes[0]]
	book.on_progress({"fibre": 5})
	check(GoalsHud.titles(book)[0] == "Gather plant fiber 5/12" and changes[0] == moved[0] + 1, "goal_progress moves the count and redraws (%s)" % GoalsHud.titles(book)[0])
	book.on_progress({"fibre": 5, "not_listed": 2})
	check(changes[0] == moved[0] + 1, "a count that did not move, or a goal not in the list, redraws nothing")
	book.on_progress({"twine": 40})
	check(GoalBook.label(book.row("twine")) == "Twist twine 2/2", "a count never shows past its amount (%s)" % GoalBook.label(book.row("twine")))
	book.on_done("fibre", 3)
	check(GoalBook.label(book.row("fibre")) == "Gather plant fiber", "a done goal shows its plain title")

	# The placard: in the tree, under a view that only lends its coin line and item table.
	var view = ViewScript.new()
	view.table = preload("res://src/shared/item_table.gd").load_default()
	var placard = GoalPlacard.new()
	root.add_child(placard)
	await process_frame
	check(placard.is_inside_tree(), "the placard is in the tree before it is used")
	placard.setup(view, book)
	check(placard.mouse_filter == Control.MOUSE_FILTER_IGNORE and placard._card.mouse_filter == Control.MOUSE_FILTER_IGNORE, "the placard takes no mouse input")
	check(placard.get_child(0).get_child(0).texture != null, "Dave's blank Goal Achieved art loads (%s)" % GoalPlacard.ART)
	check(placard._fanfare != null, "the fanfare is found (assets/audio/ui/ui_goal_0.ogg)")
	var credits: String = FileAccess.get_file_as_string("res://assets/audio/CREDITS.csv")
	check(credits.contains("ui/ui_goal_*") and credits.contains("own-made"), "the fanfare has its own-made credits row")
	book.on_goals([row("a", "First", false), row("b", "Second", false), row("c", "Third", false, [], 0)])
	book.rows[2]["item"] = "stick"
	book.rows[2]["item_n"] = 4
	book.on_done("a", 3)
	book.on_done("b", 12)
	book.on_done("c", 0)
	check(placard.showing and placard.shown_count == 1 and placard.queue.size() == 2, "three completions at once: one placard shows, two wait their turn (%d shown, %d waiting)" % [placard.shown_count, placard.queue.size()])
	check(placard._name.text == "First", "the placard names the goal (%s)" % placard._name.text)
	check(str(placard.queue[1][2]) == "4 " + view.table.name_of(view.table.number_of("stick")), "an item reward is written out (%s)" % str(placard.queue[1][2]))
	placard._next()
	check(placard.shown_count == 2 and placard._name.text == "Second" and placard.queue.size() == 1, "the next one shows only when the first has gone")
	placard._next()
	placard._next()
	check(not placard.showing and placard.queue.is_empty() and placard.shown_count == 3, "each completion was shown exactly once")
	var face: Font = ArtKit.font("garamond_semibold")
	var box: Vector2 = GoalPlacard.NAME_BOX.size * 0.4
	var short_px: int = GoalPlacard.fit_px(face, "Drink", box, 26, 12)
	var long_px: int = GoalPlacard.fit_px(face, "Cross the camp at night with a torch and fill your winter store before the first snow", box, 26, 12)
	check(short_px == 26 and long_px < short_px, "a long name steps its text down to fit the band (%d against %d)" % [long_px, short_px])
	placard.queue_free()

	# The Journal: one window, J / G / M pages, Esc closes, view-only selection with prerequisite links and Back.
	var layer: CanvasLayer = CanvasLayer.new()
	root.add_child(layer)
	await process_frame
	check(layer.is_inside_tree() and layer.get_viewport() != null, "the Journal's layer is in the tree with a viewport before it is shown")
	view._layer = layer
	var coins: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/coins.json"))
	view._coins_cfg = coins
	book.on_goals([row("drink", "Drink fresh water", true), row("fibre", "Gather plant fiber", false, [], 3, 12, 4), row("twine", "Twist twine", false, ["fibre"], 0),
		row("axe", "Make a Stone - Axe", false, ["twine"], 5)])
	var journal = Journal.new()
	journal.setup(view, layer, book)
	view.journal = journal
	journal.press_journal()
	check(journal.open and journal.page == Journal.INDEX and view.screen_open(), "J opens the Journal at its Index, and it counts as an open screen")
	var windows: int = layer.get_children().filter(func(c): return c.name == "Journal").size()
	journal.show_page(Journal.GOALS)
	check(journal.page == Journal.GOALS and journal.selected == "fibre", "G shows Goals with the first unfinished goal selected (%s)" % journal.selected)
	journal.show_page(Journal.MAP)
	check(journal.page == Journal.MAP and layer.get_children().filter(func(c): return c.name == "Journal").size() == windows and windows == 1, "M shows the Map in the same single window")
	journal.press_journal()
	check(journal.open and journal.page == Journal.INDEX, "J inside the Journal goes back to the Index")
	journal.press_journal()
	check(not journal.open and not view.screen_open(), "J on the Index closes it")
	journal.show_page(Journal.GOALS)
	view.close()
	check(not journal.open, "Esc (the view's close) closes the Journal")
	journal.show_page(Journal.GOALS)
	var done_before: int = book.done_count()
	var heard_before: int = heard.size()
	journal.select("axe")
	journal.select("twine")
	check(journal.selected == "twine" and journal.history == ["fibre", "axe"], "selecting goals and links changes only what is shown (%s)" % str(journal.history))
	check(book.done_count() == done_before and heard.size() == heard_before, "looking at goals completes and announces nothing")
	journal.back()
	check(journal.selected == "axe", "Back returns to the goal looked at before")
	var text: Array = []
	_collect(layer, text)
	check(text.has("LEARN FIRST") and text.any(func(t): return str(t).contains("Twist twine")) and text.any(func(t): return str(t).begins_with("How to Make a Stone")), "the details show the how-to and a Learn first link to Twist twine")
	check(text.has("LEADS TO") == false, "the last goal leads nowhere, so there is no Leads to section")
	journal.select("fibre")
	text.clear()
	_collect(layer, text)
	check(text.has("LEADS TO") and text.any(func(t): return str(t).contains("Twist twine")), "Gather plant fiber leads to Twist twine")
	check(text.any(func(t): return str(t).contains("Gather plant fiber 4/12")) and text.any(func(t): return str(t).contains("4 of 12 so far")), "the Journal shows the count in the list and on the card")
	check(not text.any(func(t): return str(t).contains("Make a Stone - Axe ")), "a single-item goal has no count in the Journal")
	journal.map_knowledge = MapKnowledge.new()
	journal.map_knowledge.set_block(Vector2i(0, 0), {0: [50, 10.0, 0, 2], 1: [50, 14.0, 0, 0], 32: [50, 12.0, 1, 0]})
	journal.show_page(Journal.MAP)
	var pages: Array = layer.find_children("MapPage", "", true, false)
	check(pages.size() == 1 and pages[0].knowledge == journal.map_knowledge and pages[0].is_visible_in_tree(), "M shows the charcoal map page, drawing this character's map knowledge")
	await process_frame
	check(pages.size() == 1 and pages[0].size.x > 100.0 and pages[0].size.y > 100.0, "the map page fills the Map panel (%s)" % (str(pages[0].size) if pages.size() == 1 else "none"))

	var waited_from: int = Time.get_ticks_msec()

	while pages.size() == 1 and not pages[0]._textures.has(Vector2i(0, 0)) and Time.get_ticks_msec() - waited_from < 10000:
		await process_frame   # the worker takes about 55 ms a block; headless frames can be far shorter

	check(pages.size() == 1 and pages[0]._textures.has(Vector2i(0, 0)), "the surveyed block is sketched off the main thread and shows on the page")
	journal.show_page(Journal.GOALS)
	journal.show_page(Journal.MAP)
	check(layer.find_children("MapPage", "", true, false) == pages, "the same map page comes back (its drawn blocks are kept)")

	# The Skills page (Dave 23 Nov 2026): a table, Name, Skill level, Class, alphabetical at first; every heading sorts, again the other way.
	# Rows: [index, working, rusty, cap, trained, practised today, effective, % to next, % of the day left] (server_items.gd _send_skills).
	view.skill_rows = [[0, 10, 0, 25, 0, 0, 10, 50, 100], [4, 30, 0, 50, 1, 0, 30, 0, 100], [5, 24, 0, 25, 0, 1, 24, 99, 40], [7, 60, 1, 75, 2, 0, 60, 10, 100], [8, 80, 0, 100, 3, 0, 80, 5, 100]]
	journal.show_page(Journal.INDEX)
	text.clear()
	_collect(layer, text)
	check(text.has("Skills      O") and text.has("Best: Mining 80, Master."), "the Index lists Skills with its key and names the best skill with its class")
	# R-PLAYER-LEVEL (Dave 22 Dec 2026): the level is every open skill's shown level added up (a locked one adds nothing).
	var table_script: GDScript = load("res://src/client/ui/goals/skill_table.gd")
	check(table_script.level_of([{"level": 30, "locked": ""}, {"level": 1, "locked": ""}, {"level": 9, "locked": "Fighting 15"}]) == 31, "the level adds up the open skills' levels")
	var level: int = table_script.level_of(table_script.rows(journal._skill_cfg(), view.skill_rows))
	check(level > 204 and text.has("Your level: %d (all your skill levels added up)." % level), "the Index shows the level (%d)" % level)
	check(text.any(func(t): return str(t).begins_with("J  Index      G  Goals      O  Skills      M  Map")), "the Index's key line names the bound keys")
	# The book's tabs (Dave 28 Nov 2026, R-HUD-JOURNAL-BOOK): one per page with its key, the open one marked; page-turn buttons at the ends.
	var tab_row: Array = journal._tabs.get_children().map(func(b): return [str(b.text), b.disabled])
	check(tab_row.map(func(t): return t[0]) == ["<  Page back", "Contents   J", "Goals   G", "Skills   O", "Map   M", "Clan   L", "Page on  >"], "the book shows a tab per page with its key, between the page-turn buttons (%s)" % str(tab_row))
	check(tab_row[0][1] and not tab_row[6][1], "on the first page only Page on can turn")
	journal.turn(1)
	check(journal.page == Journal.GOALS, "Page on turns from the Contents to Goals")
	journal.turn(1)
	journal.turn(1)
	journal.turn(1)
	journal.turn(1)
	check(journal.page == Journal.CLAN and journal._tabs.get_child(6).disabled and not journal._tabs.get_child(0).disabled, "the book stops at its last page, the Clan page (R-SOCIAL-CLANS)")
	journal.turn(-1)
	check(journal.page == Journal.MAP, "Page back turns from the Clan page to the Map")
	# The Clan page out of a clan says how to found one and how to join one (Dave 4 Dec 2026: "On the clan page it should tell us").
	var acts: Array = []
	journal.clan_act = func(kind: int, who: String, words: String) -> void: acts.append([kind, who, words])
	journal.show_page(Journal.CLAN)
	journal.on_clan_page({"clan": "", "elder": false, "members": [], "votes": [], "invites": [], "free": []})
	journal.on_clan_note("A clan's name needs at least 3 letters.")
	text.clear()
	_collect(layer, text)
	check(text.has("Found a clan") or text.has("FOUND A CLAN"), "the Clan page names Found a clan (%s)" % str(text))
	check(text.has("JOIN A CLAN") and text.any(func(t): return str(t).contains("Ask an elder of the clan to invite you")), "the Clan page says how to join")
	check(text.has("No invites yet.") and text.has("A clan's name needs at least 3 letters."), "no invites yet, and the server's last clan word shows on the page")
	journal._clan_name.text = "Oak Hall"
	journal._clan_name.text_submitted.emit("Oak Hall")
	check(acts.has([Net.CLAN_ASK, "", ""]) and acts.has([Net.CLAN_FOUND, "", "Oak Hall"]), "opening asks for the page; Enter in the name box founds the clan")
	# An invite (Dave 6 Dec 2026, live 12155: "it says hannibal invites you with no buttons"): said on screen once, and Join is a real button.
	var notices: Array = []
	journal.notice = func(words: String) -> void: notices.append(words)
	var invited: Dictionary = {"clan": "", "elder": false, "members": [], "votes": [], "invites": [["k1", "Hill Fort", "Hannibal"]], "free": []}
	journal.on_clan_page(invited)
	journal.on_clan_page(invited)
	check(notices.size() == 1 and str(notices[0]).contains("Hannibal invites you to the clan Hill Fort"), "a new invite is said on screen once (%s)" % str(notices))
	await process_frame
	var joins: Array = layer.find_children("", "Button", true, false).filter(func(b): return str(b.text) == "Join" and b.is_visible_in_tree())
	var word_w: float = joins[0].get_theme_font("font").get_string_size("Join", HORIZONTAL_ALIGNMENT_LEFT, -1, joins[0].get_theme_font_size("font_size")).x if joins.size() == 1 else 0.0
	check(joins.size() == 1 and word_w > 0.0 and joins[0].size.x >= word_w, "the Join button is as wide as its word, to be seen and pressed (%s, word %.0f)" % [str(joins[0].size) if joins.size() == 1 else "none", word_w])

	if joins.size() == 1:
		joins[0].pressed.emit()

	check(acts.has([Net.CLAN_ACCEPT, "k1", ""]), "Join sends the accept for that clan")
	journal.notice = Callable()
	journal.clan_act = Callable()
	journal.show_page(Journal.MAP)
	journal._tabs.get_child(1).pressed.emit()
	check(journal.page == Journal.INDEX, "a tab goes to its page")
	journal.show_page(Journal.SKILLS)
	await process_frame
	check(journal.page == Journal.SKILLS and layer.get_children().filter(func(c): return c.name == "Journal").size() == 1, "the Index opens the Skills page in the same window")
	var tables: Array = layer.find_children("SkillTable", "ScrollContainer", true, false)
	check(tables.size() == 1, "the table's rows sit in a scroll list")
	var read_table: Callable = func() -> Array:
		var lines: Array = []

		for line in layer.find_children("Skill_*", "Button", true, false):
			var cells: Array = line.find_children("*", "Label", true, false)
			lines.append([str(line.name).substr(6), str(cells[0].text), str(cells[1].text), str(cells[2].text), str(line.tooltip_text)])

		return lines

	var shown: Array = read_table.call()
	var names: Array = shown.map(func(l): return str(l[1]).to_lower())
	var abc: Array = names.duplicate()
	abc.sort()
	check(shown.size() >= 20 and names == abc, "every skill is listed, alphabetically at first (%d: %s)" % [shown.size(), str(names.slice(0, 4))])
	var by: Dictionary = {}

	for l in shown:
		by[l[0]] = l

	check(by["gathering"].slice(1, 4) == ["Gathering", "10", "Basic"] and by["athletics"].slice(1, 4) == ["Athleticism", "30", "Advanced"] and by["woodcutting"].slice(1, 4) == ["Woodcutting", "60", "Expert"] and by["mining"].slice(1, 4) == ["Mining", "80", "Master"], "each row shows Name, Skill level and Class")
	check(by["trades"].slice(1, 4) == ["Trades", "24", "Basic"] and str(by["trades"][4]).contains("Needs training to go further (ask Hob"), "a skill at the top of Basic says it needs training, and who teaches it")
	check(by["broadswords"].slice(1, 4) == ["Broadswords", "1", "Basic"] and by["spear"][2] == "1" and by["fighting"][2] != "locked", "no skill but magic is locked: an unpractised weapon skill shows 1, Basic (R-SKILLS-OPEN)")
	check(by.has("parry") and by["parry"][2] == "1", "the rapier moves are open from 1 and listed (TODO item 5, R-SKILLS-OPEN)")
	var heads: Array = layer.find_children("SkillHeadings", "HBoxContainer", true, false)[0].get_children().map(func(b): return str(b.text))
	check(heads == ["Name ▲", "Skill level", "Class"], "the headings, the sorted one marked (%s)" % str(heads))
	var levels: Callable = func(lines: Array) -> Array: return lines.map(func(l): return 0 if l[2] == "locked" else int(l[2]))
	journal.sort_skills("level")
	shown = read_table.call()
	var asc: Array = levels.call(shown)
	var sorted_asc: Array = asc.duplicate()
	sorted_asc.sort()
	check(asc == sorted_asc and journal.skill_descending == false, "Skill level sorts lowest first")
	journal.sort_skills("level")
	shown = read_table.call()
	check(shown[0][0] == "mining" and shown[1][0] == "woodcutting" and journal.skill_descending, "clicking it again sorts highest first (%s)" % str(shown.slice(0, 2).map(func(l): return l[0])))
	journal.sort_skills("class")
	shown = read_table.call()
	var ranks: Array = shown.map(func(l): return ["", "Basic", "Advanced", "Expert", "Master"].find(str(l[3])))
	var sorted_ranks: Array = ranks.duplicate()
	sorted_ranks.sort()
	check(ranks == sorted_ranks and shown[-1][0] == "mining" and not journal.skill_descending, "Class sorts Basic, Advanced, Expert, Master (locked first)")
	var basics: Array = shown.filter(func(l): return l[3] == "Basic").map(func(l): return str(l[1]))
	var basics_abc: Array = basics.duplicate()
	basics_abc.sort()
	check(basics == basics_abc, "rows in the same class stay alphabetical")
	journal.sort_skills("class")
	check(read_table.call()[0][0] == "mining", "and the other way, Master first")
	journal.sort_skills("name")
	check(read_table.call()[0][1] == "Archery" and not journal.skill_descending, "Name sorts A to Z again")
	journal.select_skill("trades")
	text.clear()
	_collect(layer, text)
	check(text.has("Skill level 24 of 100, Basic.") and text.has("LESSONS") and text.any(func(t): return str(t).begins_with("Hob, Craftsman: Crafting to 25, 3 stone")), "selecting a row shows its level, class and lessons")
	check(text.has("Basic  1 to 24: rises by use") and text.has("Advanced  25 to 49: a trainer opens it") and text.has("Expert  50 to 74: a trainer opens it") and text.has("Master  75 to 100: a trainer opens it"), "the four classes are listed with their ranges")
	check(text.has("Your general hand at making things.") and text.has("HOW TO RAISE IT") and text.has("Rises a little whenever you practise Crafting or Cooking.") and text.has("WHAT IT HELPS") and text.has("Each level adds a little to Crafting and Cooking."), "the page explains the skill: what it is, how to raise it and what it helps (skills.json)")
	view.skill_rows[2] = [5, 25, 0, 50, 1, 0, 25, 0, 100]
	journal.refresh_skills()
	text.clear()
	_collect(layer, text)
	check(journal.page == Journal.SKILLS and journal.skill_selected == "trades" and text.has("Skill level 25 of 100, Advanced."), "a new skills message refreshes the page in place, after training Advanced")
	journal.select_skill("mining")
	text.clear()
	_collect(layer, text)
	check(text.has("Rises by use, up to 100.") and text.has("5% of the way to 81."), "in Master use goes on to 100")
	await process_frame
	var head_cells: Array = layer.find_children("SkillHeadings", "HBoxContainer", true, false)[0].get_children()
	var row_cells: Array = layer.find_children("Skill_mining", "Button", true, false)[0].find_children("*", "Label", true, false)
	check(absf(head_cells[1].global_position.x - row_cells[1].global_position.x) < 2.0 and absf(head_cells[2].global_position.x - row_cells[2].global_position.x) < 2.0, "each heading sits over its column (%s / %s)" % [str(head_cells[1].global_position.x), str(row_cells[1].global_position.x)])
	journal.close()
	view.free()

	# The keys (after WP-KEYS freed plain J and G): plain J, G and M are the Journal's in the world; Ctrl+Shift+G stays Admin fly, plain G stays Store all on the inventory.
	Bindings.use_path("user://test_goal_ui_keys.json")   # no saved file here: the defaults
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_goal_ui_keys.json"))
	Bindings.forget_loaded()
	check(Bindings.matches(_key(KEY_J), "journal") and Bindings.matches(_key(KEY_G), "goals") and Bindings.matches(_key(KEY_M), "map"), "J, G and M are the Journal's keys")
	check(not Bindings.matches(_key(KEY_G, true, true), "goals") and Bindings.matches(_key(KEY_G, true, true), "fly"), "Ctrl+Shift+G is Admin fly, never Goals")
	check(not Bindings.matches(_key(KEY_J, true, true), "journal") and Bindings.matches(_key(KEY_G), "store_all"), "Ctrl+Shift+J is not the Journal; plain G is still Store all in the inventory context")
	check(Bindings.conflict("goals", KEY_G, false, false) == "" and Bindings.conflict("journal", KEY_J, false, false) == "" and Bindings.conflict("map", KEY_M, false, false) == "", "the Journal keys clash with no world action")
	print("goal ui: %d failures" % failures)
	quit(1 if failures > 0 else 0)
