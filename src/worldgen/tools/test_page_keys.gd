extends SceneTree

# The key that opens a screen also closes it (Dave 2 Jan 2027: "if I am on a page like Map or Skills and I used a key like m to open it then m
# should also close it", "I should do the same for inventory"). A search box clicked once kept the focus, so I typed "i" into it and Tab moved
# the focus instead of reaching the game. inventory_view._input gives the keys back:
#   1. Tab in a focused search box leaves the box (the key goes on to terrain_client, which swaps or closes the screen);
#   2. Enter leaves the box;
#   3. a click outside the box leaves it; the wheel does not;
#   4. a letter still types (the box keeps the focus), and nothing happens while no screen is open.
#   godot --headless --path . --script res://src/worldgen/tools/test_page_keys.gd

const InventoryViewScript := preload("res://src/client/inventory_view.gd")
const Bindings := preload("res://src/client/key_bindings.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func key(code: int, typed: int = 0) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = code as Key
	ev.unicode = typed
	ev.pressed = true
	return ev


func focused(view) -> bool:
	return view.get_viewport().gui_get_focus_owner() == view._search


func _initialize() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_page_keys_keys.json"))
	Bindings.use_path("user://test_page_keys_keys.json")   # no saved file here: the default keys (Tab the character screen, I the inventory)
	var view = InventoryViewScript.new()
	root.add_child(view)
	var box: LineEdit = LineEdit.new()
	box.position = Vector2(10.0, 10.0)
	box.size = Vector2(200.0, 30.0)
	root.add_child(box)
	view._search = box
	await process_frame   # nodes added to root enter the tree after a frame
	view.set_process(false)   # no setup(): its frame work needs the game round it
	view.open = true

	box.grab_focus()
	view._input(key(KEY_I, 105))
	check(focused(view), "a letter in the search box still types: the box keeps the focus")
	view._input(key(KEY_TAB))
	check(not focused(view), "Tab leaves the search box, so it reaches the game and closes or swaps the screen")

	box.grab_focus()
	view._input(key(KEY_ENTER))
	check(not focused(view), "Enter leaves the search box: I closes the inventory again")

	box.grab_focus()
	var wheel: InputEventMouseButton = InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	box.position = Vector2(5000.0, 5000.0)
	view._input(wheel)
	check(focused(view), "the wheel scrolls the list: the search box keeps the focus")
	box.position = Vector2(10.0, 10.0)

	box.grab_focus()
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	box.position = Vector2(5000.0, 5000.0)   # the box moved away from the pointer (a headless run cannot place the mouse): the click lands outside it
	view._input(click)
	check(not focused(view), "a click outside the search box leaves it")
	box.position = Vector2(10.0, 10.0)

	box.grab_focus()
	view.open = false
	view._input(key(KEY_TAB))
	check(focused(view), "no screen open: the keys are left alone")

	print("test_page_keys: %d failures" % failures)
	quit(1 if failures > 0 else 0)
