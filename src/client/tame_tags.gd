extends Node3D

# Bait taming on the client (Dave 10 Dec 2026, R-ANIMAL-TAME-BAIT; server_taming.gd tags_for, protocol 176). An animal being won at a Food
# bowl shows its trust as a coloured number over it: red low, orange low-mid, yellow just above half, neon green at 100 (tame, coming to
# greet); gone once it has greeted. The number is drawn in the world, so a spyglass reads it from afar. A tame one, looked at with
# inspection on, reads "name, kind, male/female, tamed" (never who tamed it). E on a tame one of yours with no name opens the naming window:
# its kind, sex and level, a name box and Submit (animal_act NAME). Hold E on a tame one of yours opens its command list (Dave 10 Dec 2026:
# "hold e on a tamed animal you control and a window pops up with a list of options you can scroll through with a mouse and pick. it can
# have categories"; no wheel): Movement, Posture, Food (protocol 177).

const COMMANDS := [
	["Movement", [["Follow me", "order", "follow"], ["Stay here", "order", "stay"], ["Come to me", "order", "come"], ["Go back to its bowl", "order", "home"]]],
	["Fight", [["Attack my target", "attack", ""]]],
	["Posture", [["Passive", "posture", "passive"], ["Defensive (defends me)", "posture", "defensive"], ["Aggressive (goes for threats)", "posture", "aggressive"]]],
	["Hitching", [["Hitch to the sleigh or wagon I hold", "hitch", ""]]],
	["Logging", [["Put on the logging bridle", "skid", "bridle"], ["Hook the nearest two logs", "skid", "attach"], ["Drop the logs", "skid", "drop"], ["Take off the logging bridle", "skid", "unbridle"]]],
	["Riding", [["Ride it", "ride", "mount"], ["Put on the saddle and bridle", "ride", "saddle"], ["Take off the saddle and bridle", "ride", "unsaddle"], ["Hang the saddlebags", "ride", "hang_bags"], ["Open the saddlebags", "ride", "open_bags"], ["Take off the saddlebags", "ride", "take_bags"]]],   # G1 riding (server_taming _ride_act; saddlebags: riding 2 S3)
	["Food", [["Feed it the food in my hand", "feed", ""]]],
	["Wool", [["Shear it (a sheep, with a knife in hand)", "feed", "shear"]]],   # TODO W4: server_taming.gd _shear, sent as a feed with "shear"
]

const LIFT_M := 1.6               # the number this far over the animal's feet
const NAMED_LIFT_M := 0.3         # a named beast's name this much higher (a bear's back is higher than a hen's)
const NAMED_RED := Color(0.9, 0.2, 0.15)   # a named beast: danger, not the green of tame
const PICK_DEG := 12.0            # E and inspection take the tagged animal within this angle of the look
const RED := Color(0.95, 0.15, 0.1)
const ORANGE := Color(1.0, 0.55, 0.05)
const YELLOW := Color(1.0, 0.92, 0.1)
const GREEN := Color(0.25, 1.0, 0.2)   # neon green: tame

var tags: Dictionary = {}         # animal id -> [share, name, kind name, sex, level, mine]
var drawn: Callable               # () -> [[id, position, rider], ...] of the animals drawn (animal_view.drawn_positions)
var on_name: Callable             # (animal id, name): the Submit button
var on_act: Callable              # (animal id, kind "order" / "posture" / "feed", text): a pick in the command list
var _labels: Dictionary = {}      # animal id -> Label3D
var _box: Variant = null          # the naming window while open: {"layer", "edit", "id"}


# The colour of a trust share 1..100 (Dave: "red low not tamed but taming, orange, low mid tame, yellow just above half tame, neon green
# 100% tamed").
static func colour(share: int) -> Color:
	if share >= 100:
		return GREEN

	if share >= 50:
		return YELLOW

	if share >= 25:
		return ORANGE

	return RED


# What inspection says of a tame animal (Dave: "its name, species, m/f, tamed and that it. not who its tamed by").
static func inspect_text(row: Array) -> String:
	var bits: PackedStringArray = PackedStringArray()

	if str(row[1]) != "":
		bits.append(str(row[1]))

	bits.append(str(row[2]))

	if str(row[3]) != "":
		bits.append("Male" if str(row[3]) == "m" else "Female")

	bits.append("Tamed")
	return ", ".join(bits)


func set_tags(rows: Array) -> void:
	tags = {}

	for r in rows:
		tags[int(r[0])] = (r as Array).slice(1)


func _process(_delta: float) -> void:
	var at: Dictionary = {}

	if drawn.is_valid():
		for row in drawn.call():
			if (row as Array).size() < 3 or int(row[2]) == 0:   # a ridden animal shows no number: it would float at its rider's hip (Lane B pictures on #2842)
				at[int(row[0])] = row[1]

	for id in _labels.keys():
		if not tags.has(id) or not at.has(id) or not _shows(tags[id]):
			(_labels[id] as Label3D).queue_free()
			_labels.erase(id)

	for id in tags:
		var share: int = int(tags[id][0])

		if not _shows(tags[id]) or not at.has(id):
			continue

		if not _labels.has(id):
			var label: Label3D = Label3D.new()
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.font_size = 64
			label.outline_size = 12
			label.pixel_size = 0.004
			add_child(label)
			_labels[id] = label

		var l: Label3D = _labels[id]

		if share == 0:   # G16 slice 2a: a named beast (server_taming tags_for), its name in red
			l.text = str(tags[id][1])
			l.modulate = NAMED_RED
			l.font_size = 48
			l.global_position = (at[id] as Vector3) + Vector3(0.0, LIFT_M + NAMED_LIFT_M, 0.0)
		else:
			l.text = str(share)
			l.modulate = colour(share)
			l.font_size = 64
			l.global_position = (at[id] as Vector3) + Vector3(0.0, LIFT_M, 0.0)


# A row draws a label: a trust number (share 1..100), or a named beast's name (share 0 with a name).
static func _shows(row: Array) -> bool:
	return int(row[0]) > 0 or (int(row[0]) == 0 and str(row[1]) != "")


# The tame animal (share -1 or 100) nearest the look within reach_m, or -1.
func aimed_tame(eye: Vector3, forward: Vector3, from: Vector3, reach_m: float) -> int:
	if not drawn.is_valid():
		return -1

	var best: int = -1
	var best_cos: float = cos(deg_to_rad(PICK_DEG))

	for row in drawn.call():
		var id: int = int(row[0])

		if not tags.has(id) or not (int(tags[id][0]) < 0 or int(tags[id][0]) >= 100):
			continue

		var p: Vector3 = row[1]

		if Vector2(p.x - from.x, p.z - from.z).length() > reach_m:
			continue

		var to: Vector3 = p + Vector3(0.0, 0.6, 0.0) - eye
		var c: float = forward.normalized().dot(to.normalized())

		if c > best_cos:
			best_cos = c
			best = id

	return best


func box_open() -> bool:
	return _box != null


# E on tame animal `id`: the naming window when it is yours and has no name yet. True when it opened.
func ask_name(id: int) -> bool:
	if _box != null or not tags.has(id) or not bool(tags[id][5]) or str(tags[id][1]) != "":
		return false

	var row: Array = tags[id]
	var rows: VBoxContainer = _window(id)

	for line in ["Name your animal", "Type: %s" % str(row[2]), "Sex: %s" % {"m": "Male", "f": "Female"}.get(str(row[3]), "Unknown"), "Level: %d" % maxi(int(row[4]), 1)]:
		var l: Label = Label.new()
		l.text = line
		rows.add_child(l)

	var edit: LineEdit = LineEdit.new()
	edit.placeholder_text = "Name"
	edit.max_length = 24
	edit.custom_minimum_size = Vector2(260.0, 0.0)
	rows.add_child(edit)
	var submit: Button = Button.new()
	submit.text = "Submit"
	rows.add_child(submit)
	submit.pressed.connect(_submit)
	edit.text_submitted.connect(func(_t: String) -> void: _submit())
	_box["edit"] = edit
	edit.grab_focus()
	return true


# Whether tame animal `id` is yours to command (its owner or their clan).
func is_mine(id: int) -> bool:
	return tags.has(id) and bool(tags[id][5]) and int(tags[id][0]) < 0


# Hold E on tame animal `id` of yours: its command list, by category, scrolled with the mouse; the current order and posture are marked.
func ask_commands(id: int) -> bool:
	if _box != null or not is_mine(id):
		return false

	var row: Array = tags[id]
	var rows: VBoxContainer = _window(id)
	var title: Label = Label.new()
	title.text = "%s (%s)" % [str(row[1]) if str(row[1]) != "" else str(row[2]), str(row[2])] if str(row[1]) != "" else str(row[2])
	rows.add_child(title)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(300.0, 260.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rows.add_child(scroll)
	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	for group in COMMANDS:
		var head: Label = Label.new()
		head.text = str(group[0])
		head.add_theme_color_override("font_color", Color(0.95, 0.8, 0.45))
		list.add_child(head)

		for pick in group[1]:
			var b: Button = Button.new()
			var now: bool = (str(pick[1]) == "order" and str(row[6]) == str(pick[2])) or (str(pick[1]) == "posture" and str(row[7]) == str(pick[2]))
			b.text = ("> " if now else "   ") + str(pick[0])
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			var kind: String = str(pick[1])
			var text: String = str(pick[2])
			b.pressed.connect(func() -> void:
				if on_act.is_valid():
					on_act.call(id, kind, text)

				close_box())
			list.add_child(b)

	var shut: Button = Button.new()
	shut.text = "Close"
	shut.pressed.connect(close_box)
	rows.add_child(shut)
	return true


# A centred window for animal `id`; its rows box is returned, the window is the open box.
func _window(id: int) -> VBoxContainer:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 90
	add_child(layer)
	var centre: CenterContainer = CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(centre)
	var panel: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.13, 0.15, 0.95)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(22.0)
	panel.add_theme_stylebox_override("panel", style)
	centre.add_child(panel)
	var rows: VBoxContainer = VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	panel.add_child(rows)
	_box = {"layer": layer, "id": id}
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return rows


func _submit() -> void:
	if _box == null:
		return

	if not _box.has("edit"):
		return

	var text: String = (_box["edit"] as LineEdit).text.strip_edges()

	if text != "" and on_name.is_valid():
		on_name.call(int(_box["id"]), text)

	close_box()


func close_box() -> void:
	if _box == null:
		return

	(_box["layer"] as CanvasLayer).queue_free()
	_box = null
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
