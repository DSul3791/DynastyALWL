extends SceneTree

# G17 inn life, slice 3c (22 Dec 2026): the week's winners at the inn's tables (src/stream/inn_week.gd, effect inn_week on the
# innkeeper's "Who won at the tables this week?"). Totals per player, ranked, top 5, last week's best, old weeks dropped, saved and loaded.
#   godot --headless --path . --script res://src/worldgen/tools/test_inn_week.gd

const InnWeekScript := preload("res://src/stream/inn_week.gd")

var failures: int = 0
var week_now: int = 100


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeItems:
	extends RefCounted
	var keys: Dictionary = {1: "k_ada", 2: "k_bran", 3: "k_cora", 4: "k_dag", 5: "k_eli", 6: "k_finn"}
	var names: Dictionary = {1: "Ada", 2: "Bran", 3: "Cora", 4: "Dag", 5: "Eli", 6: "Finn"}

	func key_of(peer: int) -> String:
		return str(keys.get(peer, ""))

	func _shown_name(peer: int) -> String:
		return str(names.get(peer, ""))


func _init() -> void:
	var dir: String = "user://test_inn_week"
	DirAccess.make_dir_recursive_absolute(dir)
	DirAccess.remove_absolute(dir + "/dice_week.json")
	var items: FakeItems = FakeItems.new()
	var w = InnWeekScript.new()
	w.now_week = func() -> int: return week_now
	w.setup(dir)

	check(w.board_line() == "No one has won at the tables this week.", "no wins: the innkeeper says so")

	w.note_win(items, 1, 5)
	w.note_win(items, 2, 10)
	w.note_win(items, 1, 10)
	w.note_win(items, 9, 10)   # no character on this connection: not counted
	w.note_win(items, 3, 0)    # nothing won: not counted
	check(w.board_line() == "This week at the tables: 1. Ada, 15 copper; 2. Bran, 10 copper.", "wins add up per player and rank high first: %s" % w.board_line())

	for p in [3, 4, 5, 6]:
		w.note_win(items, p, p)

	check(w.board_line().contains("5. Dag, 4 copper") and not w.board_line().contains("Cora"), "only the top 5 are named")

	week_now = 101
	w.note_win(items, 6, 1)
	check(w.board_line() == "This week at the tables: 1. Finn, 1 copper. Last week: Ada, 15 copper.", "a new week starts empty; last week's best is named: %s" % w.board_line())

	var again = InnWeekScript.new()
	again.now_week = func() -> int: return week_now
	again.setup(dir)
	check(again.board_line() == w.board_line(), "saved and loaded the same")

	week_now = 103
	w.note_win(items, 2, 3)
	check(w.board_line() == "This week at the tables: 1. Bran, 3 copper." and not w._weeks.has("100") and not w._weeks.has("101"), "weeks before last are dropped")

	DirAccess.remove_absolute(dir + "/dice_week.json")
	print("test_inn_week: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
