extends SceneTree

# The job board's town contest entry (town_board.gd; contests from server_contests.gd, NEW_LOOPS.md idea 2): the entry shows only while
# a contest is open for entry, its label, and the contest lines in the Notices. No contests object: no entry and no lines.
#   godot --headless --path . --script res://src/worldgen/tools/test_board_contests.gd

const TownScript := preload("res://src/stream/server_town.gd")


class FakeContests:
	var open: bool = true

	func open_for_entry(_t: Dictionary) -> bool:
		return open

	func notice_lines(_t: Dictionary) -> Array:
		return ["A road race starts at the board at noon."] if open else []

	func fee() -> int:
		return 5

	func enter(_peer: int, _t: Dictionary) -> String:
		return "You are in."


var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var town = TownScript.new()
	town.game_seconds = func(): return 100.0 * 86400.0 + 9.0 * 3600.0
	town.ground_height = func(_x, _z): return 10.0
	town.setup("")
	var t: Dictionary = {"id": "bk", "name": "Board Town", "founded_unix": 1, "staff": [], "jobs": [], "log": [], "funds_copper": 0}
	town.towns = [t]
	var board = town.board
	check(not board._entries(t).any(func(e): return str(e.get("kind", "")) == "contest"), "no contests object: no contest entry")
	var fake := FakeContests.new()
	board.contests = fake
	var list: Array = board._entries(t)
	var at: int = -1

	for k in list.size():
		if str(list[k].get("kind", "")) == "contest":
			at = k

	check(at >= 0 and at < list.size() - 1 and str(list.back().get("kind", "")) == "notices", "an open contest has an entry before the Notices (%s)" % str(list))
	check(at >= 0 and board._label(t, list[at]) == "Town contest", "its label")
	check(board.notices(t, 1).has("A road race starts at the board at noon."), "the contest line is in the Notices")
	fake.open = false
	check(not board._entries(t).any(func(e): return str(e.get("kind", "")) == "contest"), "a closed contest: no entry")
	print("test_board_contests: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
