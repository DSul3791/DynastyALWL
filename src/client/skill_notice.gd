extends RefCounted

# Skill notices (Dave 4 Dec 2026, R-HUD-SKILL-UP): "when a skill increases it should give you a notice that appears and says something like
# "Stealth +1" in the middle left of the screen then it can fade over 3 seconds." Plain text like the pickup lines (pickup_feed.gd), which sit just
# under the middle; these sit just above it, so the two never cover each other. Only whole levels show (a skills row's working level going up),
# never progress inside a level. Several skills rising at once stack in a short column, newest at the bottom; the same skill again while its line
# still shows adds to that line and starts its fade again. The lines take no input.

const FADE_SECONDS := 3.0
const MAX_LINES := 5
const FONT_PX := 34
const COLOR := Color(1.0, 0.86, 0.5)   # a soft gold, told apart from the cream pickup lines below

var _items                              # InventoryView (text_px), or null in tests
var _box: VBoxContainer
var _lines: Array = []                  # {label, name, gain, age}


func setup(items, layer: CanvasLayer) -> void:
	_items = items
	_box = VBoxContainer.new()
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_box.grow_vertical = Control.GROW_DIRECTION_BEGIN   # the column grows up from just above the middle
	_box.offset_left = 24.0
	_box.offset_top = -8.0
	_box.offset_bottom = -8.0
	_box.add_theme_constant_override("separation", 4)
	_box.set_meta(&"ui_own_text", true)   # sizes its own text by the text size (ui_scale.gd)
	layer.add_child(_box)


# A skill rose by `gain` whole levels (InventoryView.skill_gain_event).
func push(skill_name: String, gain: int) -> void:
	if _box == null or gain <= 0:
		return

	for line in _lines:
		if line["name"] == skill_name:
			line["gain"] = int(line["gain"]) + gain
			line["age"] = 0.0
			_set_text(line)
			return

	var label: Label = Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", _items.text_px(FONT_PX) if _items != null else FONT_PX)
	label.add_theme_color_override("font_color", COLOR)
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	label.add_theme_constant_override("outline_size", 5)
	_box.add_child(label)
	var line: Dictionary = {"label": label, "name": skill_name, "gain": gain, "age": 0.0}
	_lines.append(line)
	_set_text(line)

	while _lines.size() > MAX_LINES:
		var oldest: Dictionary = _lines.pop_front()
		oldest["label"].queue_free()


func _set_text(line: Dictionary) -> void:
	line["label"].text = "%s +%d" % [line["name"], int(line["gain"])]
	line["label"].modulate.a = 1.0


# Fully shown when it appears, gone after FADE_SECONDS; eased so it stays easy to read for the first second or so.
static func alpha_at(age: float) -> float:
	var t: float = clampf(age / FADE_SECONDS, 0.0, 1.0)
	return 1.0 - t * t


func update(delta: float) -> void:
	for n in range(_lines.size() - 1, -1, -1):
		var line: Dictionary = _lines[n]
		line["age"] = float(line["age"]) + delta
		line["label"].modulate.a = alpha_at(float(line["age"]))

		if float(line["age"]) >= FADE_SECONDS:
			line["label"].queue_free()
			_lines.remove_at(n)


# What is on show, for tests: [text, alpha] per line, top to bottom.
func shown() -> Array:
	return _lines.map(func(line): return [str(line["label"].text), float(line["label"].modulate.a)])
