extends SceneTree

# The island records on the town job board (TODO G10 slice 4; plan fun-stuff/G10_S4_RECORDS_BOARD_PLAN.md, trophies.json): the "Island
# records" entry shows only with something to read; its page has the fish, hunt and slain parts, records_lines rows each; a player's kill of
# a named beast is told to all and kept (never a mine guardian's, never a kill with no player), newest slain_max; the lines told to all stay
# in the Notices notice_days game days, newest notice_lines; the lists survive the world save set at version 1; with 6 jobs and an open
# contest the page still fits the talk window.
#   godot --headless --path . --script res://src/worldgen/tools/test_records_board.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TownScript := preload("res://src/stream/server_town.gd")
const Trophies := preload("res://src/stream/server_trophies.gd")

const HERE := Vector3(0.0, 10.0, 0.0)


class FakeContests:
	func open_for_entry(_t: Dictionary) -> bool:
		return true

	func notice_lines(_t: Dictionary) -> Array:
		return []


var failures: int = 0
var said: Array = []
var day_s: float = 100.0 * 86400.0 + 9.0 * 3600.0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func make(dir: String):
	var it = ItemsScript.new()
	it.send_full = func(_p, _b): pass
	it.send_slots = func(_p, _b): pass
	it.send_world_items = func(_p, _a, _r): pass
	it.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	it.send_reject = func(_p, _r): pass
	it.send_notice = func(p, text): said.append([p, str(text)])
	it.game_seconds = func(): return day_s
	it.ground_height = func(_x, _z): return 10.0
	it.maker_name = func(p): return "Ann" if p == 1 else ("Bo" if p == 2 else "")
	it.setup(ItemTableScript.load_default(), dir)
	it.admin_mode_on = func(_p): return false
	it.peer_connected_hello(1, "records-key-01")
	it.peer_connected_hello(2, "records-key-02")
	return it


func kinds(list: Array) -> Array:
	return list.map(func(e): return str(e.get("kind", "")))


func _init() -> void:
	var dir: String = "user://test_records_board"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = make(dir)
	var town = TownScript.new()
	town.game_seconds = func(): return day_s
	town.ground_height = func(_x, _z): return 10.0
	town.setup("")
	town.items = items
	var t: Dictionary = {"id": "rb", "name": "Record Town", "founded_unix": 1, "staff": [], "jobs": [], "log": [], "funds_copper": 0}
	town.towns = [t]
	var board = town.board

	# 1. No records, or one kill under hunt_min: no entry.
	check(not kinds(board._entries(t)).has("records"), "1a. no records: no Island records entry")
	items.trophy_kill(1, "deer")
	check(not kinds(board._entries(t)).has("records"), "1b. one deer kill (under hunt_min): still no entry")

	# 2. A fish record: the entry, its label, its page with the fish head line from trophies.json.
	said.clear()
	items._trophy_fish(2, "trout", {"g": 1300})
	var list: Array = board._entries(t)
	var at: int = kinds(list).find("records")
	check(at >= 0 and at == list.size() - 2 and str(list.back()["kind"]) == "notices", "2a. a fish record: the entry, just before the Notices (%s)" % str(kinds(list)))
	check(at >= 0 and board._label(t, list[at]) == "Island records", "2b. its label")
	var page: String = items.trophy_page()
	check(page.begins_with(str(items.trophies.cfg["head_fish"])) and page.contains("1.30 kg, Bo") and not page.contains(str(items.trophies.cfg["none_hunt"])), "2c. the page has the fish part only (%s)" % page)
	check(board.notices(t, 1).any(func(s): return str(s).contains("Bo caught a") and str(s).contains("new island record")), "2d. the record line is in the Notices (%s)" % str(board.notices(t, 1)))

	# 3. A player's named kill: told to all, on the page; a mine guardian and a kill with no player: nothing.
	said.clear()
	items.make_carcass("bear", HERE + Vector3(4.0, 0.0, 4.0), 1, {"named": "Ironhide"})
	var told: Array = said.filter(func(row): return str(row[1]) == "Ann killed Ironhide the bear.")
	check(told.size() == 1 and int(told[0][0]) == 2, "3a. Ann's kill of Ironhide is told to Bo; Ann keeps the guard's line (%s)" % str(said))
	items.make_carcass("bear", HERE + Vector3(-4.0, 0.0, 4.0), 1, {"named": "mine_guard:abc"})
	items.make_carcass("wolf", HERE + Vector3(-4.0, 0.0, -4.0), -1, {"named": "Old Greyjaw"})
	check(items.trophies.slain.size() == 1, "3b. no row for a mine guardian or a kill with no player (%s)" % str(items.trophies.slain))
	page = items.trophy_page()
	check(page.contains("Beasts slain:\nIronhide the bear, by Ann on day 100") and not page.contains("records-key"), "3c. the page names Ironhide, Ann and the day, never a key (%s)" % page)
	items._dirty = true
	items.save()
	items._finish_writer()
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/trophies.json"))
	check(typeof(saved) == TYPE_DICTIONARY and int(saved.get("version", 0)) == 1, "3d. the save stays at version 1")
	var again = make(dir)
	check(again.trophies.slain.size() == 1 and again.trophies.recent.size() == 2 and again.trophy_page().contains("Ironhide the bear, by Ann"), "3e. after a restart the slain row and the news are still there")
	var old = Trophies.new()
	old.load_state({"version": 1, "fish": {}, "kills": {}, "lead": {}, "told": {}})
	check(old.slain.is_empty() and old.recent.is_empty() and not old.has_records(), "3f. a save from before slice 4 loads with empty lists")

	# 4. Notices: at most notice_lines, newest first, only notice_days game days.
	for n in 4:
		items._trophy_fish(1, "pike", {"g": 2000 + n * 100})

	var news: Array = items.trophy_news()
	check(news.size() == 3 and str(news[0]).contains("2.30 kg"), "4a. at most 3 lines, newest first (%s)" % str(news))
	day_s += (float(items.trophies.cfg.get("notice_days", 168)) + 1.0) * 86400.0
	check(items.trophy_news().is_empty() and not board.notices(t, 1).any(func(s): return str(s).contains("island record")), "4b. after notice_days game days: gone from the Notices")
	check(items.trophy_page().contains("Pike"), "4c. the record itself stays on the page")

	# 5. Six jobs and an open contest: the records, contest, Notices and Leave keep their places; at most MAX_CHOICES.
	board.contests = FakeContests.new()

	for n in 8:
		board._book(t)["jobs"].append({"id": "d%d" % n, "kind": "deliver", "item": "stick", "want": 5, "got": 0})

	list = board._entries(t)
	check(kinds(list).has("records") and kinds(list).has("contest") and str(list.back()["kind"]) == "notices" and list.size() + 1 <= board.MAX_CHOICES, "5. with a full board the list fits (%d + Leave): %s" % [list.size(), str(kinds(list))])

	# 6. More than slain_max named kills keep the newest; the page shows records_lines a part.
	var recs = Trophies.new()

	for n in 25:
		recs.slain_kill("k1", "Ann", "Beast%d" % n, "wolf", n)

	var rows: PackedStringArray = recs.lines("slain", func(sp): return sp, 5).split("\n")
	check(recs.slain.size() == 20 and str(recs.slain[0][0]) == "Beast5", "6a. 20 rows kept, the oldest gone")
	check(rows.size() == 6 and rows[1].begins_with("Beast24 the wolf"), "6b. the page part: the head line and 5 rows, newest first (%s)" % str(rows))
	check(recs.recent.size() == int(recs.cfg.get("recent_max", 6)), "6c. the news list keeps recent_max lines")

	print("test_records_board: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
