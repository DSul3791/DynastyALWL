extends SceneTree

# Families and character (R-SOCIAL-REPUTATION, TODO.md G7 slice 6; plan fun-stuff/G7_SLICE6_PLAN.md), on the real ServerItems: a deed with
# a married townsperson moves the spouse's own view by half, rounded away from 0 (good once a game day per spouse, bad every time), never
# the town standing; the spouse tells the news in personal words; a Friend's generosity sets the gift (2, 1 or kind words).
#   godot --headless --path . --script res://src/worldgen/tools/test_reputation_ties.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TownStanding := preload("res://src/stream/town_standing.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var dir: String = "user://test_reputation_ties"
	DirAccess.make_dir_recursive_absolute(dir)

	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + f)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_reputation = func(_p, _i, _n, _pts): pass
	items.game_seconds = func(): return 100.0
	items.rep_town = func(id): return "town_1" if id in ["odo", "elsa", "brenna"] else ""
	items.npc_name = func(id): return {"odo": "Odo", "elsa": "Elsa"}.get(id, id)
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "ties1234")
	var town: Dictionary = {"id": "town_1", "funds_copper": 100}

	# Spouse share: half, rounded away from 0; good once a game day; bad every time; never the town standing.
	items.set_rep_own(1, "town:town_1", 0)
	TownStanding.share_deed(items, town, 1, "odo", 3, "elsa", 1)
	check(items._rep_own(1, "elsa") == 2, "a +3 deed with Odo gives Elsa +2 (%d)" % items._rep_own(1, "elsa"))
	TownStanding.share_deed(items, town, 1, "odo", 1, "elsa", 1)
	check(items._rep_own(1, "elsa") == 2, "a second good deed the same day: no second share")
	TownStanding.share_deed(items, town, 1, "odo", 1, "elsa", 2)
	check(items._rep_own(1, "elsa") == 3, "the next day: +1 (a +1 deed still shares 1)")
	TownStanding.share_deed(items, town, 1, "odo", -2, "elsa", 2)
	TownStanding.share_deed(items, town, 1, "odo", -2, "elsa", 2)
	check(items._rep_own(1, "elsa") == 1, "a blow shares -1 every time (%d)" % items._rep_own(1, "elsa"))
	check(items._rep_own(1, "town:town_1") == 0, "the town standing is not moved by the share")
	TownStanding.share_deed(items, town, 1, "odo", 3, "", 3)
	TownStanding.share_deed(items, town, 1, "town:town_1", 3, "elsa", 3)
	check(items._rep_own(1, "elsa") == 1, "no spouse, or a deed for the town: no share")

	# Spouse words.
	TownStanding.note_deed(town, items.key_of(1), "odo", true, 4)
	check(TownStanding.news_line(items, town, 1, "elsa", 4, "odo") == "Thank you for helping my Odo.", "the wife thanks for her husband")
	TownStanding.note_deed(town, items.key_of(1), "odo", false, 5)
	check(TownStanding.news_line(items, town, 1, "elsa", 5, "odo") == "Stay away from my Odo.", "and warns after a blow")
	TownStanding.note_deed(town, items.key_of(1), "odo", true, 6)
	check(TownStanding.news_line(items, town, 1, "brenna", 6, "") == "I heard you helped Odo. Good of you.", "anyone else: the usual news")

	# Generosity: 2, 1 or kind words.
	items.set_rep_own(1, "brenna", 8)
	var bread: int = items.count_fill_for(1, "trail_bread")
	check(TownStanding.gift(items, 1, "brenna", town, 10, 0, 80) == TownStanding.GIFT_SAY and items.count_fill_for(1, "trail_bread") == bread + 2, "a generous Friend gives 2")
	check(int(town["funds_copper"]) == 94, "and the town pays both (%d)" % int(town["funds_copper"]))
	TownStanding.gift(items, 1, "brenna", town, 11, 0, 50)
	check(items.count_fill_for(1, "trail_bread") == bread + 3, "an ordinary Friend gives 1")
	check(TownStanding.gift(items, 1, "brenna", town, 12, 0, 20) == TownStanding.STINGY_SAY and items.count_fill_for(1, "trail_bread") == bread + 3 and int(town["funds_copper"]) == 91, "a stingy Friend gives kind words only")

	print("test_reputation_ties: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)
