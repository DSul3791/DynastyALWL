extends SceneTree

# The chat window (Dave 2 Dec 2026, R-SOCIAL-CHAT; src/client/ui/chat_box.gd): dragging the top right corner resizes it with the bottom left
# corner kept, and the size is saved; the three channel buttons and Tab; a closed window's lines hide while a screen (the Journal) is up.
#   godot --headless --path . --script res://src/worldgen/tools/test_chat_box.gd

const ChatBoxScript := preload("res://src/client/ui/chat_box.gd")
const SIZE_PATH := "user://test_chat_window.cfg"

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func mouse(button: bool, pressed: bool, at: Vector2) -> InputEvent:
	var event: InputEventMouse

	if button:
		var press: InputEventMouseButton = InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = pressed
		event = press
	else:
		event = InputEventMouseMotion.new()

	event.global_position = at
	event.position = at
	return event


func _init() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SIZE_PATH))
	var chat = ChatBoxScript.new()
	chat.size_path = SIZE_PATH
	root.add_child(chat)
	await process_frame

	var start: Vector2 = chat.box_size()
	var bottom: float = chat._box.position.y + start.y
	check(start == ChatBoxScript.DEFAULT_SIZE, "it starts at its default size")
	check(chat._box.position.x == ChatBoxScript.LEFT_PX and is_equal_approx(bottom, ChatBoxScript.BOTTOM_PX), "bottom left corner above the icons")
	chat.open_box()
	check(chat._grip.visible and chat._grip.mouse_filter == Control.MOUSE_FILTER_STOP and chat._grip.get_index() > chat._catcher.get_index(), "the corner grip is shown over the click catcher and takes the mouse")
	var corner: Vector2 = chat._grip.position + Vector2(10.0, 10.0)
	chat._grip_input(mouse(true, true, corner))
	chat._grip_input(mouse(false, false, corner + Vector2(120.0, -80.0)))
	chat._grip_input(mouse(true, false, corner + Vector2(120.0, -80.0)))
	check(chat.box_size() == start + Vector2(120.0, 80.0), "dragging the top right corner up and right grows it (%s)" % str(chat.box_size()))
	check(is_equal_approx(chat._box.position.y + chat.box_size().y, bottom) and chat._box.position.x == ChatBoxScript.LEFT_PX, "the bottom left corner stays put")
	var saved: ConfigFile = ConfigFile.new()
	check(saved.load(SIZE_PATH) == OK and float(saved.get_value("chat", "w", 0.0)) == start.x + 120.0, "the new size is saved")
	chat._grip_input(mouse(true, true, chat._grip.position))
	chat._grip_input(mouse(false, false, chat._grip.position + Vector2(-5000.0, 5000.0)))
	check(chat.box_size() == ChatBoxScript.MIN_SIZE, "it never shrinks past its smallest size")
	chat._grip_input(mouse(true, false, chat._grip.position))

	# Channels: the buttons and Tab.
	chat.set_channel(1)
	check(chat.channel == 1 and chat._buttons[1].button_pressed and not chat._buttons[0].button_pressed, "the Clan button picks the clan channel")
	check(chat._buttons[2].text == "50m", "the third button reads the near distance")
	var tab: InputEventKey = InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.pressed = true
	chat._input_key(tab)
	check(chat.channel == 2, "Tab moves to the next channel")
	var sent: Array = []
	chat.send_line = func(channel: int, text: String) -> void: sent.append([channel, text])
	chat._submit("  hello  ")
	check(sent == [[2, "hello"]] and not chat.typing, "Enter sends on the chosen channel and closes")

	# A closed window's new lines show, and hide while a screen is up.
	var screen_up: Array = [false]
	chat.covered = func() -> bool: return screen_up[0]
	chat.add_line(0, "Bob", "[b]not markup[/b]")
	check(chat._box.visible and chat._log.get_parsed_text().contains("[b]not markup[/b]"), "a new line shows, its words as typed")
	screen_up[0] = true
	chat._process(0.1)
	check(not chat._box.visible, "the lines hide while the Journal is open")
	screen_up[0] = false
	chat._process(20.0)
	check(not chat._box.visible, "and are gone after their time")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(SIZE_PATH))
	print("test_chat_box: ", "PASS" if failures == 0 else "%d FAILURES" % failures)
	quit(1 if failures > 0 else 0)
