extends CanvasLayer

# The chat window (Dave 2 Dec 2026, R-SOCIAL-CHAT; QA #22). T (for talk) opens it: three buttons across the top pick the channel (Public,
# Clan, and the Near channel named by its distance, data/chat.json near_m: "50m"), the lines, and a line to type in. Enter sends and closes,
# Esc or a click outside closes, Tab moves to the next channel. Its bottom left corner sits just above the status icons left of the hotbar;
# dragging its top right corner resizes it (kept on this PC). Closed, it shows nothing, except new lines, plain on the screen, for FADE_S.

const DynastyTheme := preload("res://src/client/ui/dynasty_theme.gd")
const ArtKit := preload("res://src/client/ui/art_kit.gd")
const CFG_PATH := "res://data/chat.json"
const SIZE_CONFIG := "user://chat_window.cfg"
const LEFT_PX := 24.0
const BOTTOM_PX := ArtKit.HOTBAR_STRIP.position.y - 40.0   # above the status icons and the names they show for a moment
const DEFAULT_SIZE := Vector2(560.0, 300.0)
const MIN_SIZE := Vector2(320.0, 160.0)
const MAX_SIZE := Vector2(1400.0, 860.0)
const GRIP_PX := 22.0
const FADE_S := 10.0
const KEEP_LINES := 100
const CHANNEL_COLOURS := [Color(0.96, 0.9, 0.74), Color(0.55, 0.85, 0.45), Color(1.0, 0.8, 0.45)]
const NOTICE_COLOUR := Color(0.7, 0.8, 0.65)

var typing: bool = false
var channel: int = 0
var send_line: Callable            # (channel, text): net.chat_say
var covered: Callable              # () -> true while the Journal, inventory or another screen is up: the closed window's lines hide under it
var size_path: String = SIZE_CONFIG   # the tests point it elsewhere

var _catcher: Control              # the rest of the screen while typing: a click there closes the window
var _box: PanelContainer
var _buttons: Array = []
var _top: HBoxContainer
var _log: RichTextLabel
var _input: LineEdit
var _grip: Control
var _shown_s: float = 0.0          # seconds a closed window still shows its new lines
var _drag_from: Vector2 = Vector2.ZERO
var _drag_size: Vector2 = Vector2.ZERO
var _dragging: bool = false
var _panel_style: StyleBox
var _names: Array = ["Public", "Clan", "50m"]


func _ready() -> void:
	layer = 20
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CFG_PATH))

	if typeof(parsed) == TYPE_DICTIONARY:
		_names[2] = "%dm" % int(round(float(parsed.get("near_m", 50.0))))

	_catcher = Control.new()
	_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_catcher.visible = false
	_catcher.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			close_box())
	add_child(_catcher)
	_box = PanelContainer.new()
	_box.theme = DynastyTheme.make()
	_panel_style = DynastyTheme.panel_style()
	_box.set_meta(&"ui_anchor", Vector2(LEFT_PX, BOTTOM_PX))   # the box and its grip grow as one about the box's bottom left (ui_scale.gd)
	add_child(_box)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	_box.add_child(column)
	_top = HBoxContainer.new()
	_top.add_theme_constant_override("separation", 6)
	column.add_child(_top)

	for i in 3:
		var button: Button = Button.new()
		button.text = _names[i]
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(90.0, 0.0)
		button.pressed.connect(func() -> void: set_channel(i))
		_top.add_child(button)
		_buttons.append(button)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.add_child(spacer)
	_log = RichTextLabel.new()
	_log.scroll_following = true
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.add_theme_font_size_override("normal_font_size", 20)
	_log.add_theme_constant_override("outline_size", 5)
	_log.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.8))
	_log.focus_mode = Control.FOCUS_NONE
	column.add_child(_log)
	_input = LineEdit.new()
	_input.max_length = 200
	_input.placeholder_text = "Enter sends, Tab changes channel, Esc closes"
	_input.text_submitted.connect(_submit)
	_input.gui_input.connect(_input_key)
	column.add_child(_input)
	_grip = Control.new()   # the top right corner, dragged to resize
	_grip.mouse_default_cursor_shape = Control.CURSOR_BDIAGSIZE
	_grip.custom_minimum_size = Vector2(GRIP_PX, GRIP_PX)
	_grip.gui_input.connect(_grip_input)
	_grip.draw.connect(func() -> void:
		for k in 3:
			var d: float = 6.0 + 5.0 * k
			_grip.draw_line(Vector2(GRIP_PX - d, 2.0), Vector2(GRIP_PX - 2.0, d), DynastyTheme.GOLD, 2.0))
	_grip.set_meta(&"ui_anchor", Vector2(LEFT_PX, BOTTOM_PX))
	add_child(_grip)   # on the layer, over the window's corner (a PanelContainer would stretch it)
	_place(_read_size())
	set_channel(0)
	_show_mode()


func set_channel(which: int) -> void:
	channel = clampi(which, 0, 2)

	for i in _buttons.size():
		(_buttons[i] as Button).set_pressed_no_signal(i == channel)

	if typing:
		_input.grab_focus()


func open_box() -> void:
	typing = true
	_show_mode()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_input.grab_focus()


func close_box() -> void:
	if not typing:
		return

	typing = false
	_input.release_focus()
	_input.text = ""
	_dragging = false
	_show_mode()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# A line from the server (net.chat): from "" is a clan notice.
func add_line(which: int, from_name: String, text: String) -> void:
	var colour: Color = CHANNEL_COLOURS[clampi(which, 0, 2)] if from_name != "" else NOTICE_COLOUR
	_log.push_color(colour)
	_log.add_text("[%s] %s" % [_names[clampi(which, 0, 2)], (from_name + ": " + text) if from_name != "" else text])   # add_text: a player's words are never read as markup
	_log.pop()
	_log.newline()

	while _log.get_paragraph_count() > KEEP_LINES:
		_log.remove_paragraph(0)

	_shown_s = FADE_S
	_show_mode()


func _process(delta: float) -> void:
	if typing or _shown_s <= 0.0:
		return

	_shown_s -= delta
	_box.visible = _shown_s > 0.0 and not _covered()
	_box.modulate.a = clampf(_shown_s / 2.0, 0.0, 1.0)   # the last two seconds fade


func _covered() -> bool:
	return covered.is_valid() and bool(covered.call())


func _show_mode() -> void:
	_catcher.visible = typing
	_top.visible = typing
	_input.visible = typing
	_grip.visible = typing
	_box.visible = typing or (_shown_s > 0.0 and not _covered())
	_box.modulate.a = 1.0
	_box.mouse_filter = Control.MOUSE_FILTER_STOP if typing else Control.MOUSE_FILTER_IGNORE
	_log.mouse_filter = Control.MOUSE_FILTER_PASS if typing else Control.MOUSE_FILTER_IGNORE
	_box.add_theme_stylebox_override("panel", _panel_style if typing else StyleBoxEmpty.new())


func _submit(text: String) -> void:
	if text.strip_edges() != "" and send_line.is_valid():
		send_line.call(channel, text.strip_edges())

	close_box()


func _input_key(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed:
		return

	if event.keycode == KEY_TAB:
		set_channel((channel + 1) % 3)
		_input.accept_event()
	elif event.keycode == KEY_ESCAPE:
		close_box()
		_input.accept_event()


func _grip_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		_drag_from = event.global_position
		_drag_size = _box.size

		if not event.pressed:
			_save_size()
	elif event is InputEventMouseMotion and _dragging:
		var moved: Vector2 = event.global_position - _drag_from
		_place(_drag_size + Vector2(moved.x, -moved.y))   # the bottom left corner stays put


func box_size() -> Vector2:
	return _box.size


func _place(want: Vector2) -> void:
	var size_now: Vector2 = want.clamp(MIN_SIZE, MAX_SIZE)
	_box.size = size_now
	_box.position = Vector2(LEFT_PX, BOTTOM_PX - size_now.y)
	_grip.position = _box.position + Vector2(size_now.x - GRIP_PX - 4.0, 4.0)
	_grip.size = Vector2(GRIP_PX, GRIP_PX)


func _read_size() -> Vector2:
	var file: ConfigFile = ConfigFile.new()

	if file.load(size_path) != OK:
		return DEFAULT_SIZE

	return Vector2(float(file.get_value("chat", "w", DEFAULT_SIZE.x)), float(file.get_value("chat", "h", DEFAULT_SIZE.y)))


func _save_size() -> void:
	var file: ConfigFile = ConfigFile.new()
	file.set_value("chat", "w", _box.size.x)
	file.set_value("chat", "h", _box.size.y)
	file.save(size_path)
