extends SceneTree

# The town job board is wired to the server's talk (town audit 23 Dec 2026): merge a36407023 dropped the three lines, the board opened
# nothing, and test_town (which sets its own stubs) did not see it. This reads terrain_server.gd for them.
#   godot --headless --path . --script res://src/worldgen/tools/test_board_wired.gd

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var src: String = FileAccess.get_file_as_string("res://scenes/terrain_server/terrain_server.gd")
	check(src.contains("dialogue.board_talk = town_work.board.talk"), "the board's page is wired (dialogue.board_talk)")
	check(src.contains("dialogue.board_effect = town_work.board.effect"), "board jobs handed to staff are wired (dialogue.board_effect)")
	check(src.contains("town_work.board.peer_left(peer_id)"), "a player who leaves is dropped from the board")
	print("board wired: %d failures" % failures)
	quit(1 if failures > 0 else 0)
