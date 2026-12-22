extends RefCounted

# UI size and text size for every screen (Dave 11 Dec 2026, R-UI-SCALE: "an option in settings to increase UI scale/size and also the text size.
# Ui should adjust everything together, text size should just effect the text relative to the ui").
# The UI is drawn on the fixed 1920x1080 canvas (display_settings.gd BASE), with fixed places for the hotbar and the inventory's three columns,
# so an engine content scale would push them off the canvas. Instead:
#   - UI size: each window or HUD piece on a CanvasLayer grows around the point that keeps it where it sits (a centred window around its
#     centre, the hotbar around its bottom middle), and never past the canvas edge. Plain full-canvas holders are passed through to their
#     children; a full-canvas screen (the inventory) already fills the canvas and stays as it is.
#   - Text size: every label, button and text box changes its font size by the text size against "large" (1.0). Screens that size their own
#     text and boxes by the text size (the inventory and its parts) carry the meta OWN_TEXT and are left to do it themselves.
# install(tree) once; set_ui() and set_text() from the settings.
# Assumed: a script that sets its own Control.scale or pivot (an animation) marks the node with OWN_SCALE.

const OWN_TEXT := &"ui_own_text"       # meta on a node: it and everything under it size their own text
const OWN_SCALE := &"ui_own_scale"     # meta on a node: UI size leaves it (and everything under it) alone
const BASE_KEY := &"ui_base_px"        # meta: [font size the code asked for, size this file last set]
const ANCHOR := &"ui_anchor"           # meta Vector2: a canvas point the piece grows about with its group, at the full UI size (the hotbar,
                                       # health bar, status symbols and comfort badge are placed against each other, so they grow as one)
const WATCHED := &"ui_watched"         # meta: its text signal is connected
const WATCHED_RECT := &"ui_watched_rect"  # meta: its move and resize signal is connected
const WATCHED_BOX := &"ui_watched_box"  # meta: a child of a centring box; its changes rescale the box
const SCALED := &"ui_scaled"           # meta: this file set its scale (taken off again when it stops being a piece)
const FONT_KEYS := [&"font_size", &"normal_font_size", &"bold_font_size", &"italics_font_size", &"mono_font_size"]
const HOTBAR_ANCHOR := Vector2(960.0, 1080.0)   # the hotbar group's ANCHOR: the canvas's bottom middle
const HOTBAR_GROUP := &"ui_hotbar_group"         # its pieces, found by set_hotbar_cap without a tree walk
const UI_SIZES := [0.9, 1.0, 1.15, 1.3]
const UI_NAMES := ["90 %", "100 %", "115 %", "130 %"]
const MIN_FONT_PX := 16               # Dave's readability floor on the 1920x1080 canvas (inventory_view FONT_FLOOR_PX); a smaller asked size stays as asked

static var ui: float = 1.0
static var hotbar_cap: float = INF   # the inventory window open: the hotbar group stays under its panels (set_hotbar_cap)
static var text: float = 1.0
static var _tree: SceneTree
static var _busy: bool = false
static var _setting: bool = false


static func install(tree: SceneTree) -> void:
	if _tree != null:
		return

	_tree = tree
	tree.node_added.connect(_on_added)


static func set_ui(value: float) -> void:
	ui = value

	if _tree != null:
		_refresh_all()


# The full inventory window ends its panels at y 932 with the hotbar group under them; a bigger group would cover the panels' bottom rows
# (Lane A pictures, 22 Dec 2026, UI size 115 and 130 %). While it is open the group keeps at most `cap` (1.0: its own size), else INF.
static func set_hotbar_cap(cap: float) -> void:
	var was: float = minf(ui, hotbar_cap)
	hotbar_cap = cap

	if _tree != null and minf(ui, cap) != was:   # at UI size 100 % or less opening the window changes nothing: no walk
		for piece in _tree.get_nodes_in_group(HOTBAR_GROUP):   # only the hotbar group: no whole-tree walk, no text pass
			_scale_piece(piece)


static func set_text(value: float) -> void:
	text = value

	if _tree != null:
		_refresh_all()


static func _refresh_all() -> void:
	for node in _tree.root.find_children("*", "Control", true, false):
		_fit_text(node as Control)

	for layer in _tree.root.find_children("*", "CanvasLayer", true, false):
		for child in layer.get_children():
			_scale_piece(child)


static func _on_added(node: Node) -> void:
	if not (node is Control):
		return

	var control: Control = node

	if _is_text(control):
		_fit_text(control)

		if not control.has_meta(WATCHED):   # a node taken out and put back keeps its connections
			control.set_meta(WATCHED, true)
			control.theme_changed.connect(_fit_text.bind(control))   # the code changed its font size later: that becomes the new asked size

	if _is_piece(control):
		if not control.has_meta(WATCHED_RECT):   # only pieces: a list of a thousand rows is never watched
			control.set_meta(WATCHED_RECT, true)
			control.item_rect_changed.connect(_scale_piece.bind(control))   # moved or resized: a new pivot and fit

		_scale_piece.call_deferred(control)


static func _rescale_box(child: Control) -> void:
	if is_instance_valid(child) and child.get_parent() is Control:
		_scale_piece(child.get_parent())


static func _is_text(control: Control) -> bool:
	return control is Label or control is Button or control is LineEdit or control is RichTextLabel or control is TextEdit


static func _is_piece(control: Control) -> bool:
	return control.get_parent() is CanvasLayer or _in_holder(control)


static func _marked(node: Node, key: StringName) -> bool:
	var at: Node = node

	while at != null and not (at is Viewport):
		if at.has_meta(key):
			return true

		at = at.get_parent()

	return false


# ---- text size ----

static func _fit_text(control: Control) -> void:
	if _busy or not is_instance_valid(control) or not control.is_inside_tree():
		return

	if not _is_text(control):
		return

	if _marked(control, OWN_TEXT):
		return

	_busy = true
	var bases: Dictionary = control.get_meta(BASE_KEY, {})

	for key in FONT_KEYS:
		if not control.has_theme_font_size(key):
			continue

		var now: int = control.get_theme_font_size(key)
		var pair: Array = bases.get(key, [])
		var asked: int = int(pair[0]) if pair.size() == 2 and int(pair[1]) == now else now   # a size this file did not set is the code's own ask
		var want: int = maxi(roundi(float(asked) * text), mini(asked, MIN_FONT_PX))
		bases[key] = [asked, want]

		if want != now:
			control.add_theme_font_size_override(key, want)

	control.set_meta(BASE_KEY, bases)
	_busy = false


# ---- UI size ----

static func _full(control: Control) -> bool:
	var view: Vector2 = control.get_viewport_rect().size
	return control.size.x >= view.x - 2.0 and control.size.y >= view.y - 2.0


# A plain Control (no script) that covers the canvas only holds pieces: its children are scaled, not it.
static func _holder(node: Node) -> bool:
	return node != null and node.get_class() == "Control" and node.get_script() == null and _full(node as Control)


static func _in_holder(control: Control) -> bool:
	var parent: Node = control.get_parent()
	return _holder(parent) and (parent.get_parent() is CanvasLayer or _in_holder(parent as Control))


static func _scale_piece(node: Node) -> void:
	if not (node is Control) or not is_instance_valid(node) or not (node as Control).is_inside_tree():
		return

	var control: Control = node

	if not _is_piece(control) or _marked(control, OWN_SCALE):
		if control.has_meta(SCALED):   # moved into a box (the comfort badge into the status strip): its host places and sizes it now
			control.remove_meta(SCALED)
			control.scale = Vector2.ONE
			control.pivot_offset = Vector2.ZERO

		return

	if _holder(control):
		for child in control.get_children():
			_scale_piece(child)

		return

	if _setting:
		return

	_setting = true   # a new scale or pivot moves the piece's rect: not a change to act on again

	var parent: Node = control.get_parent()
	var at: Vector2 = control.position + ((parent as Control).global_position if parent is Control else Vector2.ZERO)   # on the canvas
	var view: Vector2 = control.get_viewport_rect().size

	control.set_meta(SCALED, true)

	if control.has_meta(ANCHOR):
		var anchor: Vector2 = control.get_meta(ANCHOR)

		if anchor == HOTBAR_ANCHOR and not control.is_in_group(HOTBAR_GROUP):
			control.add_to_group(HOTBAR_GROUP)

		control.pivot_offset = anchor - at
		control.scale = Vector2.ONE * (minf(ui, hotbar_cap) if anchor == HOTBAR_ANCHOR else ui)
	elif _full(control):
		# A full-canvas piece: a backdrop or shade stays as it is; a box that centres a window (the Esc menu) grows about the canvas
		# centre as far as its window fits; one whose contents fill the canvas (the inventory) stays as it is.
		control.pivot_offset = view * 0.5 - at
		control.scale = Vector2.ONE * (centred_scale(control, view, ui) if control is Container else 1.0)

		if control is Container:
			for child in control.get_children():   # a new page in the box changes how far it may grow (the Esc menu's pages)
				if child is Control and not child.has_meta(WATCHED_BOX):
					child.set_meta(WATCHED_BOX, true)
					(child as Control).item_rect_changed.connect(_rescale_box.bind(child))
	elif control.size == Vector2.ZERO:
		control.scale = Vector2.ONE   # nothing to measure it by (it draws or holds things outside its box)
	else:
		control.pivot_offset = pivot(at, control.size, view)
		control.scale = Vector2.ONE * piece_scale(at, control.size, view, ui)

	_setting = false


# The scale for a full-canvas box about the canvas centre: `want`, but no shown child past the canvas edge; 1 when a child fills the canvas.
static func centred_scale(box: Control, view: Vector2, want: float) -> float:
	var fit: float = want
	var middle: Vector2 = view * 0.5

	for child in box.get_children():
		if not (child is Control) or not (child as Control).visible:
			continue

		var rect: Rect2 = Rect2((child as Control).position, (child as Control).size)

		if rect.size.x >= view.x - 2.0 and rect.size.y >= view.y - 2.0:
			return 1.0

		if want > 1.0:
			for axis in [0, 1]:
				var reach: float = maxf(middle[axis] - rect.position[axis], rect.end[axis] - middle[axis])

				if reach > 0.0:
					fit = minf(fit, middle[axis] / reach)

	return maxf(fit, 1.0) if want > 1.0 else want


# The point that stays put: as far across the piece as the piece's centre is across the canvas (a centred window grows from its centre,
# the hotbar from its bottom middle, a top-left box from near its top-left corner).
static func pivot(at: Vector2, size: Vector2, view: Vector2) -> Vector2:
	var centre: Vector2 = at + size * 0.5
	var share: Vector2 = Vector2(clampf(centre.x / maxf(view.x, 1.0), 0.0, 1.0), clampf(centre.y / maxf(view.y, 1.0), 0.0, 1.0))
	return size * share


# The scale for a piece at `at` of `size` on a canvas of `view`: `want`, but never so big that the piece leaves the canvas (a piece already
# too big for it stays at 1, or at `want` when that is smaller).
static func piece_scale(at: Vector2, size: Vector2, view: Vector2, want: float) -> float:
	if want <= 1.0 or size.x <= 0.0 or size.y <= 0.0:
		return want

	var p: Vector2 = pivot(at, size, view)
	var g: Vector2 = at + p
	var fit: float = want

	for axis in [0, 1]:
		if p[axis] > 0.0:
			fit = minf(fit, g[axis] / p[axis])

		if size[axis] - p[axis] > 0.0:
			fit = minf(fit, (view[axis] - g[axis]) / (size[axis] - p[axis]))

	return maxf(fit, 1.0)
