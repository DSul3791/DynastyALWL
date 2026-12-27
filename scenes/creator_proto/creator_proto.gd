extends Control

# PROTOTYPE (Sonny, 2026-10-30), plan 14 of CHARACTER_DESIGN_VISION.md Part 8: the character creator screen. Sliders for the 18 body and face values, colours for skin and hair,
# a lock on every value, a dice for everything and one per section, undo and redo, a reset, a share code box and a preview of the body that turns only when dragged and zooms to the part being changed.
# Dave 28 Nov 2026 (R-CHAR-CREATOR-PAGES): "start with a different page that say pick your Archtype and show all our Base Player Character models for people to choose", "remove the preset
# button. make a reset button and remove the body drop down". So the page opens on Pick your Archetype (one card per body_models.gd row, each its own turning-free preview); picking one
# opens the editor on that body, and the editor's Archetype button goes back to the cards. The sliders reach 3/4 as far as before (creator_logic.gd LIMIT), arms, legs, torso and build all the way (WIDE).
# Not connected to the game, the server or any account: it only edits a genome and shows the body. The rules live in src/client/character/creator_logic.gd.
#   godot --path . res://scenes/creator_proto/creator_proto.tscn        (a window opens)

const Logic := preload("res://src/client/character/creator_logic.gd")
const Generator := preload("res://src/client/character/body_generator.gd")
const GeneratedBody := preload("res://src/client/character/generated_body.gd")
const DynastyBody := preload("res://src/client/character/dynasty_body.gd")
const Store := preload("res://src/client/character/character_store.gd")
const Record := preload("res://src/client/character/character_record.gd")
const BodyModels := preload("res://src/client/character/body_models.gd")
const HairModels := preload("res://src/client/character/hair_models.gd")
const Cultures := preload("res://src/client/character/cultures.gd")
const Style := preload("res://src/client/character/page_style.gd")
const VoiceProfile := preload("res://src/shared/inner_voice_profile.gd")

const SELECT_SCENE := "res://scenes/character_select/character_select.tscn"
const PREVIEW_VOXEL := 0.05
const REBUILD_DELAY_S := 0.35
const REBUILD_DELAY_DYNASTY_S := 0.03     # reshaping Dave's body is a few bone scales, not a rebuild
# The preview (Dave 20 Nov 2026): "I dont want the body to spin around ... unless I use the mouse to move it", "only turn right to left", and "when adjusting each part of the body it
# should just zoom to that part". A view is a height on the body and how tall a slice of it fills the picture; the camera eases there (his motion ruling: fluid and smooth).
const TURN_DEG_PER_PX := 0.5
const VIEW_EASE := 6.0           # per second: about half a second to settle
const WHEEL_STEP := 0.8          # each wheel notch in shows this much of the slice before
const VIEW_MIN_TALL_M := 0.35
const VIEW_LOW_M := 0.1          # the wheel keeps the middle of the view between the feet and the top of the head
const VIEW_HIGH_M := 1.85
const FULL_VIEW := {"y": 0.95, "tall": 2.9}     # the whole body standing on its patch of ground (the view the page always had)
# A part: the bones it centres on (as drawn, so it follows the sliders and either body), metres up from them, the slice it shows, and a height for a body without bones.
const PARTS := {
	"head": {"bones": ["Head"], "up": 0.08, "tall": 0.55, "y": 1.65},
	"chest": {"bones": ["Spine2"], "up": 0.0, "tall": 0.8, "y": 1.3},
	"torso": {"bones": ["Spine1"], "up": 0.0, "tall": 1.15, "y": 1.15},
	"hips": {"bones": ["Hips"], "up": 0.0, "tall": 0.9, "y": 0.95},
	"legs": {"bones": ["LeftLeg", "RightLeg"], "up": 0.0, "tall": 1.3, "y": 0.5},
	"hands": {"bones": ["LeftHand", "RightHand"], "up": -0.06, "tall": 0.6, "y": 0.8},
	"feet": {"bones": ["LeftFoot", "RightFoot"], "up": 0.08, "tall": 0.5, "y": 0.15},
}
# Slider -> part. Height, build and muscle change the whole body, so they show all of it.
const SLIDER_PART := {"head": "head", "jaw": "head", "nose": "head", "brow": "head", "ears": "head", "neck": "head", "chest": "chest", "bust": "chest",
	"shoulders": "chest", "belly": "torso", "torso": "torso", "arms": "torso", "hips": "hips", "legs": "legs", "hands": "hands", "feet": "feet"}
const SECTION_PART := {"Head and face": "head", "Hair": "head"}     # opening one of these zooms there; any other section shows the whole body

var logic: RefCounted = Logic.new()
var _sliders: Dictionary = {}       # slider name -> HSlider
var _values: Dictionary = {}        # slider name -> Label
var _locks: Dictionary = {}         # name -> CheckBox
var _sections: Dictionary = {}      # section title -> {head: Button, body: Control}; one is open at a time
var _pickers: Dictionary = {}       # "skin" / "hair" -> ColorPickerButton
var _code: LineEdit
var _status: Label
var _undo_button: Button
var _redo_button: Button
var _wild: CheckBox
var _body_model: String = BodyModels.DEFAULT
var _frame: String = Record.DEFAULT_FRAME
var _name_field: LineEdit
var _editor: Control            # the creator itself
var _archetypes: Control        # the first page: Pick your Archetype
var _hair_buttons: Dictionary = {}      # hair_models.gd id -> its lineup Button
var _name_dialog: ConfirmationDialog
var _name_message: Label
var _name_edit: LineEdit
var _voice_pick: String = ""          # the inner voice set picked in About you, "" for the one compiled from the body (QA #219)
var _voice_button: Button
var _voice_player: AudioStreamPlayer
var _preview: SubViewport
var _body: Node3D
var _turn: float = 180.0      # 180 faces the camera (the select page uses the same); it opened on the back at 25 (guide, 31 Oct 2026)
var _rebuild_in: float = -1.0
var _updating: bool = false
var _dragging: bool = false
var _holder: SubViewportContainer
var _cam: Camera3D
var _part: String = ""          # the part the view follows; "" = the whole body or a wheel view
var _aim: Dictionary = FULL_VIEW.duplicate()     # where the view is going: {y, tall}
var _view: Dictionary = FULL_VIEW.duplicate()    # where it is now
var _drawn_y: Dictionary = {}   # bone name -> height as last drawn (skeleton_updated)
var _watched: Node3D


func _ready() -> void:
	load("res://src/client/title_music.gd").start(get_tree())   # keeps the menu music going (title_music.gd)
	logic.apply_frame(_frame)       # the even frame to start with; not an undo step
	logic.clear_history()
	_build_ui()
	_build_archetypes()
	_refresh_controls()
	_rebuild_body()
	show_archetypes(true)


# Esc goes back to the title page (Dave 5 Nov 2026), which then shows the next painting of the story.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		get_tree().change_scene_to_file("res://scenes/title/title.tscn")


func _process(delta: float) -> void:
	_ease_view(delta)

	if _rebuild_in >= 0.0:
		_rebuild_in -= delta

		if _rebuild_in < 0.0:
			_rebuild_body()


# ---------------------------------------------------------------- screen

func _build_ui() -> void:
	theme = Style.make_theme()      # the name box (a child of this page) keeps the page's look
	_editor = Control.new()
	var page: VBoxContainer = Style.page(_editor)      # anchored before it joins the tree, so it fills the window (anchoring a control in the tree keeps its size, here 0)
	add_child(_editor)
	_build_bar(page)
	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 8)
	page.add_child(split)
	var left: PanelContainer = PanelContainer.new()
	left.custom_minimum_size = Vector2(480, 0)
	split.add_child(left)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pad: MarginContainer = MarginContainer.new()

	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 7)

	left.add_child(pad)
	pad.add_child(scroll)
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 6)
	scroll.add_child(column)

	_build_about(_add_accordion(column, "About you"))

	for section in Logic.SECTIONS:
		var body: VBoxContainer = _add_accordion(column, section)
		_build_sliders(body, section)

		if section == "Hair":
			_build_hair_style(body)

	_build_colors(_add_accordion(column, "Colours"))
	_build_code(_add_accordion(column, "Share code"))
	_open_section("About you")
	var holder: SubViewportContainer = SubViewportContainer.new()
	holder.stretch = true
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.mouse_default_cursor_shape = Control.CURSOR_DRAG
	holder.gui_input.connect(_preview_input)
	split.add_child(holder)
	_holder = holder
	_preview = SubViewport.new()
	_preview.own_world_3d = true
	_preview.size = Vector2i(900, 800)
	_preview.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE      # not drawn while the Archetype page is up
	holder.add_child(_preview)
	_build_preview_world()


# The bar across the top: everything a person needs to finish: randomise, save and play, play, undo, redo.
func _build_bar(page: VBoxContainer) -> void:
	var bar: PanelContainer = PanelContainer.new()
	page.add_child(bar)
	var box: VBoxContainer = VBoxContainer.new()
	bar.add_child(box)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	var title: Label = Label.new()
	title.text = "Create your character"
	title.add_theme_font_size_override("font_size", Style.FONT_TITLE)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(title)
	var archetype_button: Button = Style.big_button("Archetype", Style.FONT_BUTTON, Style.NEUTRAL)
	archetype_button.pressed.connect(func() -> void: show_archetypes(true))
	row.add_child(archetype_button)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var dice: Button = Style.big_button("Randomise everything", Style.FONT_BUTTON, Style.ACCENT)
	dice.pressed.connect(func() -> void:
		logic.dice_all()
		_changed("Rolled everything (locked values kept)"))
	row.add_child(dice)
	var play: Button = Style.big_button("Save and play", Style.FONT_TITLE, Style.PRIMARY)
	play.pressed.connect(_press_save)
	row.add_child(play)
	_undo_button = Style.big_button("Undo", Style.FONT_BUTTON, Style.NEUTRAL)
	_undo_button.pressed.connect(func() -> void:
		if logic.undo():
			_changed("Undone"))
	row.add_child(_undo_button)
	_redo_button = Style.big_button("Redo", Style.FONT_BUTTON, Style.NEUTRAL)
	_redo_button.pressed.connect(func() -> void:
		if logic.redo():
			_changed("Redone"))
	row.add_child(_redo_button)
	var reset: Button = Style.big_button("Reset", Style.FONT_BUTTON, Style.DANGER)
	reset.pressed.connect(press_reset)
	row.add_child(reset)
	var info: HBoxContainer = HBoxContainer.new()
	box.add_child(info)
	_status = Label.new()
	_status.text = "Press Randomise everything, or open a section and drag a slider. Lock what you like."
	_status.add_theme_color_override("font_color", Color(0.75, 0.8, 0.7))
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(_status)
	_wild = CheckBox.new()
	_wild.text = "Wild dice"
	_wild.toggled.connect(func(on: bool) -> void: logic.wild = on)
	info.add_child(_wild)


# The About you section: the name (the body model is picked on the Archetype page). The character has no gender (Dave 17 Nov 2026). No Frame buttons (Dave 28 Nov 2026:
# "get ride of the frame buttons"): every character starts on the even frame (Record.DEFAULT_FRAME), and the archetype is the starting shape.
func _build_about(body: VBoxContainer) -> void:
	var name_row: HBoxContainer = HBoxContainer.new()
	body.add_child(name_row)
	var name_label: Label = Label.new()
	name_label.text = "Name"
	name_label.custom_minimum_size = Vector2(120, 0)
	name_row.add_child(name_label)
	_name_field = LineEdit.new()
	_name_field.max_length = Record.NAME_MAX
	_name_field.placeholder_text = "Up to %d letters" % Record.NAME_MAX
	_name_field.custom_minimum_size = Vector2(0, 44)
	_name_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(_name_field)
	# The inner voice (QA #219, Dave 27 Dec 2026: "should be a part of character creation"): here in About you, so Save and play never skips it.
	# Each press steps to the next voice and plays a sample; it can be changed later under Esc > Settings > Inner voice.
	var voice_row: HBoxContainer = HBoxContainer.new()
	_voice_button = Button.new()
	_voice_button.text = _voice_text()
	_voice_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_voice_button.pressed.connect(_next_voice)
	voice_row.add_child(_voice_button)
	var listen: Button = Button.new()
	listen.text = "Listen"
	listen.pressed.connect(_play_voice)
	voice_row.add_child(listen)
	body.add_child(voice_row)
	_voice_player = AudioStreamPlayer.new()
	add_child(_voice_player)
	var note: Label = Label.new()

	if _use_dynasty():      # Dave's body (3 Nov 2026): say plainly what it does not show yet, so a slider that does nothing does not read as a bug
		note.text = "This body is still being finished: height, limbs, build, muscle, belly, hips, chest, bust, jaw, nose, brow, ears, skin colour, hair style and hair colour show now."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", Color(0.75, 0.8, 0.7))
	body.add_child(note)


# Save and play: a name typed in the About you section is used; without one the name box is asked for.
func _press_save() -> void:
	var typed: String = _name_field.text.strip_edges()

	if Store.name_ok(typed):
		_finish(typed)
	else:
		_ask_name("Every character needs a name." if typed == "" else "That name will not do (1 to %d characters)." % Record.NAME_MAX)


# Save and play: asks for a name, saves the character, makes it the active one and goes on into the game (the only way in).
func _ask_name(message: String = "") -> void:
	if _name_dialog == null:
		_name_dialog = ConfirmationDialog.new()
		_name_dialog.title = "Name your character"
		_name_dialog.ok_button_text = "Save and play"
		_name_dialog.cancel_button_text = "Back"
		_name_dialog.min_size = Vector2i(640, 220)
		var box: VBoxContainer = VBoxContainer.new()
		_name_message = Label.new()
		box.add_child(_name_message)
		_name_edit = LineEdit.new()
		_name_edit.max_length = Record.NAME_MAX
		_name_edit.placeholder_text = "Name (up to %d letters)" % Record.NAME_MAX
		_name_edit.custom_minimum_size = Vector2(0, 44)
		_name_edit.text_submitted.connect(func(_text: String) -> void: _name_dialog.get_ok_button().pressed.emit())
		box.add_child(_name_edit)
		_name_dialog.add_child(box)
		_name_dialog.confirmed.connect(func() -> void: _finish(_name_edit.text.strip_edges()))
		add_child(_name_dialog)

	_name_message.text = message if message != "" else "Every character needs a name."
	_name_edit.text = _name_field.text.strip_edges()
	_name_dialog.popup_centered()
	_name_edit.grab_focus()


func _finish(chosen: String) -> void:
	_name_field.text = chosen
	var id: String = Store.add(chosen, logic.code(), _body_model, _frame, _heard_voice())

	if id == "":
		_ask_name("That name will not do (1 to %d characters). Try another." % Record.NAME_MAX)
		return

	Store.set_active(id)
	Engine.set_meta("creator_done", true)
	get_tree().change_scene_to_file("res://scenes/launcher.tscn")


func _voice_text() -> String:
	return "Inner voice: %s (change)" % ("from my character" if _voice_pick == "" else VoiceProfile.label(_voice_pick))


func _next_voice() -> void:
	var choices: Array = [""] + Array(VoiceProfile.all_set_ids())
	_voice_pick = str(choices[(choices.find(_voice_pick) + 1) % choices.size()])
	_voice_button.text = _voice_text()
	_play_voice()


# The voice set the player hears with Listen: the pick, or for "from my character" the set the body gives (the new character has no id yet, so an empty id).
# The character is saved with this set, so the voice in the game is the voice heard here.
func _heard_voice() -> String:
	return VoiceProfile.chosen({"inner_voice": _voice_pick, "body": _body_model, "id": ""})


func _play_voice() -> void:
	var path: String = VoiceProfile.sample_path(_heard_voice())

	if _voice_player != null and ResourceLoader.exists(path):
		_voice_player.stream = load(path)
		_voice_player.play()


# A section header button with its content below it; only one section is open at a time. Returns the content box.
func _add_accordion(column: VBoxContainer, title: String) -> VBoxContainer:
	var head: Button = Style.big_button("", Style.FONT_SECTION, Color(0.24, 0.28, 0.36))
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	column.add_child(head)
	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 7)
	body.visible = false
	column.add_child(body)
	_sections[title] = {"head": head, "body": body}
	head.text = "+  " + title
	head.pressed.connect(func() -> void: _open_section("" if body.visible else title))
	return body


func _open_section(title: String) -> void:
	for key in _sections:
		var shown: bool = key == title
		(_sections[key]["body"] as Control).visible = shown
		(_sections[key]["head"] as Button).text = ("-  " if shown else "+  ") + String(key)

	look_at_part(str(SECTION_PART.get(title, "")))     # closing every section shows the whole body again


func _build_sliders(body: VBoxContainer, section: String) -> void:
	var dice: Button = Button.new()
	dice.text = "Dice: " + section
	dice.custom_minimum_size = Vector2(0, 44)
	dice.pressed.connect(func() -> void:
		logic.dice_section(section)
		_changed("Rolled " + section))
	body.add_child(dice)

	for key in Logic.SECTIONS[section]:
		var row: HBoxContainer = HBoxContainer.new()
		body.add_child(row)
		var name_label: Label = Label.new()
		name_label.text = String(key).replace("_", " ").capitalize()
		name_label.custom_minimum_size = Vector2(120, 0)
		row.add_child(name_label)
		var slider: HSlider = HSlider.new()
		slider.min_value = Logic.low(key)
		slider.max_value = Logic.high(key)
		slider.step = 0.01
		slider.custom_minimum_size = Vector2(180, 32)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.drag_started.connect(func() -> void:
			_dragging = true
			look_at_part(str(SLIDER_PART.get(key, "")))
			logic.begin_edit())
		slider.focus_entered.connect(func() -> void: look_at_part(str(SLIDER_PART.get(key, ""))))     # a click or Tab onto it
		slider.drag_ended.connect(func(_changed_value: bool) -> void: _dragging = false)
		slider.value_changed.connect(func(v: float) -> void: _slider_moved(key, v))
		row.add_child(slider)
		_sliders[key] = slider
		var value: Label = Label.new()
		value.custom_minimum_size = Vector2(52, 0)
		row.add_child(value)
		_values[key] = value
		row.add_child(_lock_box(key))


# The hair style lineup (Dave 20 Nov 2026: every style for every body, no male or female labels, all in one lineup on the hair page): No hair, then every row
# of hair_models.gd, as buttons, with a lock. The hair colour (Colours) tints the style.
func _build_hair_style(body: VBoxContainer) -> void:
	var head: HBoxContainer = HBoxContainer.new()
	body.add_child(head)
	var label: Label = Label.new()
	label.text = "Style"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(label)
	head.add_child(_lock_box("hair_model"))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	body.add_child(grid)
	var group: ButtonGroup = ButtonGroup.new()

	for id in HairModels.lineup():
		var b: Button = Button.new()
		b.text = HairModels.label(id)
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size = Vector2(0, 44)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void:
			logic.set_hair_model(id)
			_changed("Hair style: " + HairModels.label(id)))
		grid.add_child(b)
		_hair_buttons[id] = b

	_show_hair_model()


func _show_hair_model() -> void:
	var id: String = str(logic.genome.get("hair_model", HairModels.NONE))

	var own: bool = BodyModels.own_hair(_body_model)      # a body with its own sculpted hair wears no style (body_models.gd)

	for key in _hair_buttons:
		(_hair_buttons[key] as Button).set_pressed_no_signal(key == id and not own)
		(_hair_buttons[key] as Button).disabled = own


func _lock_box(key: String) -> CheckBox:
	var lock: CheckBox = CheckBox.new()
	lock.text = "Lock"
	lock.toggled.connect(func(on: bool) -> void: logic.set_lock(key, on))
	_locks[key] = lock
	return lock


# QA #56: the Dynasty bodies wear only the loincloth at creation and their dress() ignores the coat and shoes colours, so the Tunic and Boots rows changed nothing.
# They show only on the old generated body, which paints them (generated_body.gd dress). The genome keeps both colours for that body and for old saves.
const DYNASTY_HIDDEN_COLOURS := ["Tunic", "Boots"]


func _build_colors(body: VBoxContainer) -> void:
	for section in Logic.COLOR_SECTIONS:
		if _use_dynasty() and DYNASTY_HIDDEN_COLOURS.has(section):
			continue

		for key in Logic.COLOR_SECTIONS[section]:
			var row: HBoxContainer = HBoxContainer.new()
			body.add_child(row)
			var label: Label = Label.new()
			label.text = String(section) + " colour"
			label.custom_minimum_size = Vector2(130, 0)
			row.add_child(label)
			var picker: ColorPickerButton = ColorPickerButton.new()
			picker.custom_minimum_size = Vector2(120, 44)
			picker.color_changed.connect(func(c: Color) -> void: _color_picked(key, c))
			row.add_child(picker)
			_pickers[key] = picker
			var dice: Button = Button.new()
			dice.text = "Dice"
			dice.custom_minimum_size = Vector2(0, 44)
			dice.pressed.connect(func() -> void:
				logic.dice_section(section)
				_changed("Rolled " + section + " colour"))
			row.add_child(dice)
			row.add_child(_lock_box(key))


func _build_code(body: VBoxContainer) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	body.add_child(row)
	_code = LineEdit.new()
	_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code.custom_minimum_size = Vector2(0, 44)
	_code.placeholder_text = "paste a code and press Load"
	row.add_child(_code)
	var load_button: Button = Button.new()
	load_button.text = "Load"
	load_button.custom_minimum_size = Vector2(90, 44)
	load_button.pressed.connect(func() -> void:
		if logic.load_code(_code.text):
			_changed("Code loaded")
		else:
			_status.text = "That is not a valid code (nothing changed).")
	row.add_child(load_button)


func _build_preview_world() -> void:
	Style.add_preview_world(_preview)       # warm sky, sun and fill, a patch of ground (page_style.gd)
	_cam = Camera3D.new()
	_cam.fov = 30.0
	_preview.add_child(_cam)
	_place_camera()


# ---------------------------------------------------------------- preview view

# Left drag on the picture turns the body about its upright axis only; the wheel zooms toward the point under the pointer and back out to the whole body.
func _preview_input(event: InputEvent) -> void:
	var motion: InputEventMouseMotion = event as InputEventMouseMotion

	if motion != null and (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		turn_preview(motion.relative.x)
		_holder.accept_event()
		return

	var button: InputEventMouseButton = event as InputEventMouseButton

	if button == null or not button.pressed:
		return

	if button.button_index == MOUSE_BUTTON_WHEEL_UP or button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		zoom_preview(button.button_index == MOUSE_BUTTON_WHEEL_UP, button.position.y / maxf(1.0, _holder.size.y))
		_holder.accept_event()
	elif button.button_index == MOUSE_BUTTON_LEFT:
		_holder.accept_event()


func turn_preview(dx_px: float) -> void:
	_turn = fposmod(_turn + dx_px * TURN_DEG_PER_PX, 360.0)

	if _body != null:
		_body.rotation_degrees.y = _turn


# `part` is a key of PARTS; anything else is the whole body.
func look_at_part(part: String) -> void:
	_part = part if PARTS.has(part) else ""

	if _part == "":
		_aim = FULL_VIEW.duplicate()


# `at` is the pointer's height on the picture, 0 at the top and 1 at the bottom. In: the point under the pointer stays put while the slice shrinks. Out: back toward the whole body,
# reaching it at the widest step.
func zoom_preview(zoom_in: bool, at: float) -> void:
	var y: float = float(_aim["y"])
	var tall: float = float(_aim["tall"])
	var full_y: float = float(FULL_VIEW["y"])
	var full_tall: float = float(FULL_VIEW["tall"])
	_part = ""

	if zoom_in:
		var under: float = y + (0.5 - clampf(at, 0.0, 1.0)) * tall
		var fewer: float = maxf(VIEW_MIN_TALL_M, tall * WHEEL_STEP)
		_aim = {"y": clampf(under + (y - under) * fewer / tall, VIEW_LOW_M, VIEW_HIGH_M), "tall": fewer}     # never off the body into the sky or the ground
		return

	var more: float = minf(full_tall, tall / WHEEL_STEP)
	var left: float = (full_tall - more) / (full_tall - tall) if full_tall - tall > 0.001 else 0.0
	_aim = {"y": full_y + (y - full_y) * left, "tall": more}


func _ease_view(delta: float) -> void:
	_watch_body()

	if _part != "":
		var part: Dictionary = PARTS[_part]
		var sum: float = 0.0
		var n: int = 0

		for bone in part["bones"]:
			if _drawn_y.has(bone):
				sum += float(_drawn_y[bone])
				n += 1

		_aim = {"y": (sum / n if n > 0 else float(part["y"])) + float(part["up"]), "tall": float(part["tall"])}

	var k: float = 1.0 - exp(-VIEW_EASE * delta)
	_view = {"y": lerpf(float(_view["y"]), float(_aim["y"]), k), "tall": lerpf(float(_view["tall"]), float(_aim["tall"]), k)}
	_place_camera()


# The camera stands back just far enough for the slice to fill the picture height, a little above its middle (5.4 m back and 1 m up for the whole body, as before).
func _place_camera() -> void:
	if _cam == null:
		return

	var y: float = float(_view["y"])
	var back: float = float(_view["tall"]) / (2.0 * tan(deg_to_rad(_cam.fov) * 0.5))
	_cam.look_at_from_position(Vector3(0.0, y + back * 0.0093, back), Vector3(0.0, y, 0.0))


# Bone heights are read when the skeleton has drawn them: the slider shapes are applied only during its update (see test_dynasty_body_2.gd). A new body (another model, or the
# generated one) is watched from the frame it appears; a body without a skeleton uses the heights in PARTS.
func _watch_body() -> void:
	if _body == _watched:
		return

	_watched = _body
	_drawn_y.clear()
	var skeleton: Skeleton3D = _body.get("skeleton") as Skeleton3D if _body != null else null

	if skeleton != null:
		skeleton.skeleton_updated.connect(_read_bones.bind(skeleton))


func _read_bones(skeleton: Skeleton3D) -> void:
	if not is_instance_valid(_watched) or not _watched.is_ancestor_of(skeleton):     # an old body still drawing before it is freed
		return

	if not skeleton.is_inside_tree():
		return   # a body made but not yet shown: its global transform is not there (Dave's play logs, 1 Dec 2026: ten "!is_inside_tree()" errors a join); the next update reads it

	for part in PARTS.values():
		for bone in part["bones"]:
			var index: int = skeleton.find_bone(DynastyBody.P + str(bone))

			if index >= 0:
				_drawn_y[bone] = (skeleton.global_transform * skeleton.get_bone_global_pose(index)).origin.y


# ---------------------------------------------------------------- reactions

func _slider_moved(key: String, value: float) -> void:
	if _updating:
		return

	if not _dragging:
		logic.begin_edit()       # a keyboard step is its own undo step

	logic.set_slider_live(key, value)
	(_values[key] as Label).text = "%+.2f" % value
	_schedule_rebuild()


func _color_picked(key: String, color: Color) -> void:
	if _updating:
		return

	logic.set_color(key, color)
	_schedule_rebuild()


func _changed(message: String) -> void:
	_status.text = message
	_refresh_controls()
	_schedule_rebuild()


func _schedule_rebuild() -> void:
	_rebuild_in = REBUILD_DELAY_DYNASTY_S if _use_dynasty() else REBUILD_DELAY_S
	_code.text = logic.code()
	_undo_button.disabled = not logic.can_undo()
	_redo_button.disabled = not logic.can_redo()


func _refresh_controls() -> void:
	_updating = true

	_show_hair_model()

	for key in _sliders:
		(_sliders[key] as HSlider).value = float(logic.genome[key])
		(_values[key] as Label).text = "%+.2f" % float(logic.genome[key])

	for key in _pickers:
		(_pickers[key] as ColorPickerButton).color = logic.genome[key]

	for key in _locks:
		(_locks[key] as CheckBox).button_pressed = logic.is_locked(key)

	_updating = false
	_code.text = logic.code()
	_undo_button.disabled = not logic.can_undo()
	_redo_button.disabled = not logic.can_redo()


# Dave's body (dynasty_body.gd) is the preview when the game wears it (Dave's QA answer, 2 Nov 2026: "use our new character mesh and allow us to adjust his proportions"): it is made
# once and the sliders reshape it in place (dynasty_proportions.gd), so a slider move shows at once. The skin colour tints it (dynasty_body.gd dress); its clothes are baked into Dave's
# texture, so the clothes colours and the face sliders do not show on it yet. The width sliders are blend shapes (dynasty_shapes.gd). Without Dave's glb (or with the old body chosen) the generated body is rebuilt as before.
func _use_dynasty() -> bool:
	return DynastyBody.available()


# The body model: the preview changes to it at once, keeping the sliders.
func _pick_body(id: String) -> void:
	_body_model = id
	logic.culture = BodyModels.culture(id)
	_rebuild_body()
	_show_hair_model()


# Reset: back to the plain body of the picked archetype and frame; the name stays. Undo brings the old look back.
func press_reset() -> void:
	logic.reset(_frame)
	_changed("Reset to the plain body")


# ---------------------------------------------------------------- Pick your Archetype

# Back from the first page: to the character list when there are characters, else to the title page.
func _add_back(row: HBoxContainer) -> void:
	if Store.count() > 0:
		var back_button: Button = Style.big_button("Back to my characters", Style.FONT_BUTTON, Style.NEUTRAL)
		back_button.pressed.connect(func() -> void: get_tree().change_scene_to_file(SELECT_SCENE))
		row.add_child(back_button)
	elif Engine.has_meta("title_done"):
		# Came from New Game on the title page with no character yet: Back returns there.
		var title_button: Button = Style.big_button("Back", Style.FONT_BUTTON, Style.NEUTRAL)
		title_button.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/title/title.tscn"))
		row.add_child(title_button)


# One card per body model: its preview standing facing the viewer and a Choose button under it; a click on either picks it. No name on the card (Dave 28 Nov 2026:
# "dont put names on them. they or body a or body b leave them blank").
func _build_archetypes() -> void:
	_archetypes = Control.new()
	var page: VBoxContainer = Style.page(_archetypes)
	add_child(_archetypes)
	var bar: PanelContainer = PanelContainer.new()
	page.add_child(bar)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	bar.add_child(row)
	var title: Label = Label.new()
	title.text = "Pick your Archetype"
	title.add_theme_font_size_override("font_size", Style.FONT_TITLE)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(title)
	_add_back(row)
	# The bodies grouped by culture (Dave 6 Dec 2026, R-CHAR-STYLES), each group under its culture's name, in cultures.gd order; a culture with no body is not shown.
	# The cards themselves still carry no name (R-CHAR-CREATOR-PAGES).
	# Dave 7 Dec 2026: "the archetypes dont fit on the screen and dont scroll": the cards wrap to the width (HFlowContainer) at a fixed size and the page scrolls
	# down by the wheel, the bar, or keyboard focus (follow_focus); the cards and their Choose buttons pass the wheel to the page.
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	page.add_child(scroll)
	var groups: VBoxContainer = VBoxContainer.new()
	groups.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	groups.add_theme_constant_override("separation", 12)
	scroll.add_child(groups)

	for culture in Cultures.ids():
		var members: Array = BodyModels.ids().filter(func(id: Variant) -> bool: return BodyModels.culture(str(id)) == culture)

		if members.is_empty():
			continue

		var heading: Label = Label.new()
		heading.text = Cultures.label(culture)
		heading.add_theme_font_size_override("font_size", Style.FONT_BUTTON)
		heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		groups.add_child(heading)
		var cards: HFlowContainer = HFlowContainer.new()
		cards.alignment = FlowContainer.ALIGNMENT_CENTER
		cards.add_theme_constant_override("h_separation", 16)
		cards.add_theme_constant_override("v_separation", 12)
		groups.add_child(cards)

		for id in members:
			cards.add_child(_archetype_card(str(id)))


func _archetype_card(id: String) -> Control:
	var card: VBoxContainer = VBoxContainer.new()
	card.custom_minimum_size = Vector2(240, 0)
	var holder: SubViewportContainer = SubViewportContainer.new()
	holder.stretch = true
	holder.custom_minimum_size = Vector2(240, 400)
	holder.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	holder.mouse_filter = Control.MOUSE_FILTER_PASS      # the wheel over a card still scrolls the page of cultures
	holder.gui_input.connect(func(event: InputEvent) -> void:      # a click on the body picks it
		var click: InputEventMouseButton = event as InputEventMouseButton

		if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			pick_archetype(id))
	card.add_child(holder)
	var view: SubViewport = SubViewport.new()
	view.own_world_3d = true
	view.size = Vector2i(400, 700)
	view.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	holder.add_child(view)
	Style.add_preview_world(view)
	var cam: Camera3D = Camera3D.new()
	cam.fov = 30.0
	view.add_child(cam)
	var tall: float = float(FULL_VIEW["tall"])
	var back: float = tall / (2.0 * tan(deg_to_rad(cam.fov) * 0.5))
	cam.look_at_from_position(Vector3(0.0, float(FULL_VIEW["y"]) + back * 0.0093, back), Vector3(0.0, float(FULL_VIEW["y"]), 0.0))

	if DynastyBody.available(id):
		var body: Node3D = DynastyBody.new(id)
		view.add_child(body)
		body.rotation_degrees.y = 180.0
		body.play("idle", 1.0, 0.0)

		if BodyModels.grey_skin(id):      # a grey culture body shows in a skin of its culture (R-CHAR-STYLES): Dave's painted skin for humans, else the first preset
			var culture: String = BodyModels.culture(id)
			body.set_proportions(Generator.make_genome("average", DynastyBody.DEFAULT_SKIN if culture == Cultures.DEFAULT else Cultures.skins(culture)[0]))

	var pick: Button = Style.big_button("Choose", Style.FONT_BUTTON, Style.PRIMARY)      # no body name on the card (Dave 28 Nov 2026: "dont put names on them")
	pick.pressed.connect(func() -> void: pick_archetype(id))
	pick.mouse_filter = Control.MOUSE_FILTER_PASS      # the wheel over the button still scrolls the page
	card.add_child(pick)
	return card


# Picking a card opens the editor on that body.
func pick_archetype(id: String) -> void:
	if not BodyModels.has(id):
		return

	if id != _body_model:
		var culture_before: String = BodyModels.culture(_body_model)
		_pick_body(id)

		# A card of another culture starts in that culture's first skin colour unless the skin is already one of its presets (R-CHAR-STYLES). Only on a
		# click here, so a saved character opened for editing keeps its own colour.
		if logic.culture != culture_before and not logic.is_locked("skin") and not Cultures.is_preset(logic.culture, logic.genome.get("skin", Color.BLACK)):
			logic.set_color("skin", Cultures.skins(logic.culture)[0])
			_refresh_controls()
			_schedule_rebuild()

	show_archetypes(false)
	_status.text = "Open a section and drag a slider, or press Randomise everything."


func show_archetypes(on: bool) -> void:
	_archetypes.visible = on
	_editor.visible = not on


func _rebuild_body() -> void:
	var t0: int = Time.get_ticks_usec()

	if _use_dynasty():
		if _body == null or not _body.has_method("set_proportions") or str(_body.get("model")) != (_body_model if DynastyBody.available(_body_model) else BodyModels.DEFAULT):
			if _body != null:
				_body.queue_free()

			_body = DynastyBody.new(_body_model)      # the picked body model (body_models.gd), so the preview shows the body the character will wear
			_preview.add_child(_body)
			_body.rotation_degrees.y = _turn
			_body.play("idle", 1.0, 0.0)

		_body.set_proportions(logic.genome)
		_rebuild_in = -1.0
		return

	var fresh: Node3D = GeneratedBody.new(logic.genome, PREVIEW_VOXEL, true, false)
	var yaw: float = _body.rotation_degrees.y if _body != null else _turn

	if _body != null:
		_body.queue_free()

	_body = fresh
	_preview.add_child(_body)
	_body.rotation_degrees.y = yaw
	_rebuild_in = -1.0
	print("creator preview rebuilt in %.0f ms" % [float(Time.get_ticks_usec() - t0) / 1000.0])
