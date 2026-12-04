extends SceneTree

# Skill notices (R-HUD-SKILL-UP, Dave 4 Dec 2026): a skill's whole level rising shows "Stealth +1" just above the middle left of the screen and fades
# out over 3 seconds; several at once stack; the same skill again adds to its line; rust, new rows, progress inside a level and the first
# list after joining show nothing; the lines take no input and sit above the pickup lines, not over them.
#   godot --headless --path . --script res://src/worldgen/tools/test_skill_notice.gd

const ViewScript := preload("res://src/client/inventory_view.gd")
const NoticeScript := preload("res://src/client/skill_notice.gd")
const PickupFeedScript := preload("res://src/client/pickup_feed.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print("%s: %s" % ["pass" if ok else "FAIL", what])
	failures += 0 if ok else 1


func _initialize() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/skills.json"))
	var order: Array = (parsed as Dictionary)["skills"].keys()
	var stealth: int = order.find("stealth")
	var woodwork: int = order.find("woodwork")
	check(stealth >= 0 and woodwork >= 0, "skills.json has stealth and woodwork")

	# Which rows count as a rise.
	check(ViewScript.skill_rises([[stealth, 10, 0, 24, 0, 0, 10, 80]], [[stealth, 11, 0, 24, 0, 0, 11, 5]]) == [[stealth, 1]], "a whole level up is a rise of 1")
	check(ViewScript.skill_rises([[stealth, 10, 0, 24, 0, 0, 10, 10]], [[stealth, 10, 0, 24, 0, 0, 10, 90]]).is_empty(), "progress inside a level is not a rise")
	check(ViewScript.skill_rises([[stealth, 10, 0]], [[stealth, 9, 1]]).is_empty(), "rust (a drop) is not a rise")
	check(ViewScript.skill_rises([[stealth, 10, 0]], [[stealth, 10, 0], [woodwork, 3, 0]]).is_empty(), "a skill's first row is not a rise")
	check(ViewScript.skill_rises([[stealth, 10, 0], [woodwork, 24, 0]], [[stealth, 11, 0], [woodwork, 25, 0]]) == [[stealth, 1], [woodwork, 1]], "two skills rising together are both listed")
	check(ViewScript.skill_rose([[3, 10, 0]], [[3, 11, 0]]) and not ViewScript.skill_rose([[3, 10, 0]], [[3, 9, 1]]), "the tock's test still holds")

	# The view tells the notice: the skill's shown name and the levels gained; nothing on the first list after joining.
	var view = ViewScript.new()
	var heard: Array = []
	view.skill_gain_event = func(skill_name: String, gain: int) -> void: heard.append([skill_name, gain])
	view._on_skills(PackedInt32Array([50, 50]), [[stealth, 10, 0, 24, 0, 0, 10, 0]])
	check(heard.is_empty(), "the first skills list after joining shows no notice")
	view._on_skills(PackedInt32Array([50, 50]), [[stealth, 11, 0, 24, 0, 0, 11, 0]])
	check(heard == [["Stealth", 1]], "Stealth rising one level tells the notice \"Stealth\", 1 (%s)" % [heard])
	check(view.skill_name_at(-1) == "Skill" and view.skill_name_at(order.size()) == "Skill", "a row number outside the file gives a plain name")
	view.free()

	# The notice itself.
	var layer: CanvasLayer = CanvasLayer.new()
	root.add_child(layer)
	var feed = PickupFeedScript.new()
	feed.setup(null, layer)
	var notice = NoticeScript.new()
	notice.setup(null, layer)
	var box: Control = layer.get_child(layer.get_child_count() - 1)
	check(is_equal_approx(box.anchor_left, 0.0) and is_equal_approx(box.anchor_top, 0.5) and is_equal_approx(box.anchor_bottom, 0.5), "the notices hang on the middle left of the screen")
	check(box.grow_vertical == Control.GROW_DIRECTION_BEGIN and box.offset_bottom <= 0.0, "the column grows up from the middle, above the pickup lines (which grow down from below it)")
	check(box.mouse_filter == Control.MOUSE_FILTER_IGNORE, "the column takes no mouse input")
	check(is_equal_approx(NoticeScript.FADE_SECONDS, 3.0), "the fade is 3 seconds")

	notice.push("Stealth", 1)
	check(notice.shown() == [["Stealth +1", 1.0]], "\"Stealth +1\" shows fully at first (%s)" % [notice.shown()])
	check((box.get_child(0) as Label).mouse_filter == Control.MOUSE_FILTER_IGNORE, "a notice line takes no mouse input")
	notice.update(1.0)
	var a1: float = float(notice.shown()[0][1])
	notice.update(1.0)
	var a2: float = float(notice.shown()[0][1])
	check(a1 < 1.0 and a2 < a1 and a2 > 0.0, "it fades as it ages (%.2f then %.2f)" % [a1, a2])
	notice.push("Woodwork", 1)
	check(notice.shown().size() == 2 and notice.shown()[1][0] == "Woodwork +1", "a second skill stacks under the first")
	notice.push("Stealth", 1)
	check(notice.shown().size() == 2 and notice.shown()[0] == ["Stealth +2", 1.0], "the same skill again adds to its line and starts its fade again (%s)" % [notice.shown()])
	notice.update(2.9)
	check(notice.shown().size() == 2, "both are still showing just before 3 s")
	notice.update(0.2)
	check(notice.shown().is_empty(), "both are gone after 3 s")
	notice.push("Stealth", 0)
	check(notice.shown().is_empty(), "a gain of 0 shows nothing")

	for n in range(NoticeScript.MAX_LINES + 3):
		notice.push("Skill %d" % n, 1)

	check(notice.shown().size() == NoticeScript.MAX_LINES, "at most %d lines at once" % NoticeScript.MAX_LINES)
	layer.free()
	print("skill notice test: %d failures" % failures)
	quit(1 if failures > 0 else 0)
