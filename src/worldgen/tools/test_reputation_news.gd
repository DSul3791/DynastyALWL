extends SceneTree

# Word gets round (R-SOCIAL-REPUTATION, TODO.md G7 slice 5; plan fun-stuff/G7_SLICE5_PLAN.md), on the real ServerItems: a deed with one
# townsperson is told by the next one met, not by the one it was with; once a game day; it fades after news_days; bad news of a day
# stays over good news of that day; a deed for the town itself has its own line; add_rep calls the deed_done hook.
#   godot --headless --path . --script res://src/worldgen/tools/test_reputation_news.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TownStanding := preload("res://src/stream/town_standing.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var dir: String = "user://test_reputation_news"
	DirAccess.make_dir_recursive_absolute(dir)

	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + f)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_reputation = func(_p, _i, _n, _pts): pass
	items.game_seconds = func(): return 100.0
	items.rep_town = func(id): return "town_1" if id in ["tom", "ann", "odo"] else ""
	items.npc_name = func(id): return {"tom": "Tom", "ann": "Ann", "odo": "Odo"}.get(id, id)
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "news1234")
	var ck: String = items.key_of(1)
	var town: Dictionary = {"id": "town_1", "news": [{"day": 1, "text": "A wedding."}]}   # the job board's family notices (town_family.gd) share the town row

	# The hook: every deed through add_rep.
	var deeds: Array = []
	items.deed_done = func(p, id, pts): deeds.append([p, id, pts])
	items.add_rep(1, "tom", 1)
	items.add_rep(1, "town:town_1", 1)
	check(deeds.size() == 2 and str(deeds[0][1]) == "tom" and str(deeds[1][1]) == "town:town_1", "add_rep calls deed_done for a person and for the town (%s)" % str(deeds))

	# A good deed with Tom: Ann tells it, Tom does not; once a day.
	TownStanding.note_deed(town, ck, "tom", true, 5)
	check(TownStanding.news_line(items, town, 1, "tom", 5) == "", "the one helped does not repeat it")
	check(TownStanding.news_line(items, town, 1, "ann", 5) == "I heard you helped Tom. Good of you.", "the next townsperson tells it")
	check(TownStanding.news_line(items, town, 1, "odo", 5) == "", "once a game day")
	check(TownStanding.news_line(items, town, 1, "odo", 6) != "", "told again the next day")
	check(TownStanding.news_line(items, town, 1, "odo", 8) == "", "old news after 2 game days")

	# Bad news of a day stays over good news of that day; a new day's good deed replaces it.
	TownStanding.note_deed(town, ck, "odo", false, 10)
	TownStanding.note_deed(town, ck, "tom", true, 10)
	check(TownStanding.news_line(items, town, 1, "ann", 10) == "I heard about you and Odo. Keep the peace here.", "bad news travels faster")
	TownStanding.note_deed(town, ck, "tom", true, 11)
	check(TownStanding.news_line(items, town, 1, "ann", 11) == "I heard you helped Tom. Good of you.", "a new day's good deed is the news")

	# A deed for the town itself.
	TownStanding.note_deed(town, ck, "town", true, 12)
	check(TownStanding.news_line(items, town, 1, "tom", 12) == TownStanding.NEWS_TOWN, "the job board line")
	TownStanding.note_deed(town, ck, "town", false, 13)
	check(str(town["word"][ck]["who"]) == "town" and bool(town["word"][ck]["good"]), "a town standing loss is not news by itself")
	check(TownStanding.news_line(items, {}, 1, "tom", 12) == "", "no town: no news")
	check(typeof(town["news"]) == TYPE_ARRAY and (town["news"] as Array).size() == 1, "the family notices are untouched")
	TownStanding.note_deed(town, ck, "tom", true, 20)
	check(TownStanding.news_line(items, town, 1, "ann", 22) != "", "two game days old: still told")

	print("test_reputation_news: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)
