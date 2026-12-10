extends Node3D

# Bait taming on the client (Dave 10 Dec 2026, R-ANIMAL-TAME-BAIT; server_taming.gd tags_for, protocol 176). An animal being won at a Food
# bowl shows its trust as a coloured number over it: red low, orange low-mid, yellow just above half, neon green at 100 (tame, coming to
# greet); gone once it has greeted. The number is drawn in the world, so a spyglass reads it from afar. A tame one, looked at with
# inspection on, reads "name, kind, male/female, tamed" (never who tamed it). E on a tame one of yours with no name opens the naming window:
# its kind, sex and level, a name box and Submit (animal_act NAME).

const LIFT_M := 1.6               # the number this far over the animal's feet
const PICK_DEG := 12.0            # E and inspection take the tagged animal within this angle of the look
const RED := Color(0.95, 0.15, 0.1)
const ORANGE := Color(1.0, 0.55, 0.05)
const YELLOW := Color(1.0, 0.92, 0.1)
const GREEN := Color(0.25, 1.0, 0.2)   # neon green: tame

var tags: Dictionary = {}         # animal id -> [share, name, kind name, sex, level, mine]
var drawn: Callable               # () -> [[id, position], ...] of the animals drawn (animal_view.drawn_positions)
var on_name: Callable             # (animal id, name): the Submit button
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
			at[int(row[0])] = row[1]

	for id in _labels.keys():
		if not tags.has(id) or not at.has(id) or int(tags[id][0]) <= 0:
			(_labels[id] as Label3D).queue_free()
			_labels.erase(id)

	for id in tags:
		var share: int = int(tags[id][0])

		if share <= 0 or not at.has(id):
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
		l.text = str(share)
		l.modulate = colour(share)
		l.global_position = (at[id] as Vector3) + Vector3(0.0, LIFT_M, 0.0)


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
	_box = {"layer": layer, "edit": edit, "id": id}
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	edit.grab_focus()
	return true


func _submit() -> void:
	if _box == null:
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
