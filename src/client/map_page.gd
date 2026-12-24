extends Control

# The Journal's Map page (docs/design/PLAYER_JOURNAL_GOALS_UI.md, PLAYER_CARTOGRAPHY_MAP_DESIGN.md s1.6): one paper surface showing the
# charcoal sketch of what THIS character has surveyed, nothing else. A fresh character sees a blank page. The Journal (journal_view.gd)
# puts this control in its Map panel and sets `knowledge` (map_knowledge.gd) and `where` (the body's position, for the small cross).
# The snares and Bird traps this character has set are marked on it (protocol 150, map_knowledge.traps). Mouse wheel zooms, dragging
# pans. The player's own marks (tester idea QA #36, protocol 173, map_knowledge.pins): a double-click on the paper places one, a click
# on one opens its box (name, remove), a right click on one removes it. They are on the map only: no HUD pointer (R-MAP-NO-GPS). Block sketches are cached and only changed blocks (and their neighbours,
# whose edges read them) are drawn again, one at a time on a worker thread (a block is about 55 ms of work, David4 14 Nov 2026: on the
# main thread every opening of a big map would stutter); the main thread only copies a block's cells out and makes the texture.

const Sketch := preload("res://src/client/map_sketch.gd")
const MapMarks := preload("res://src/client/map_marks.gd")
const DisplaySettings := preload("res://src/client/display_settings.gd")   # the Auto-map switches (map_hidden)
const LABELS_FROM_ZOOM := 1.0   # names are written from this zoom in; further out only the pictures

const Net := preload("res://src/stream/terrain_net.gd")   # the map_pin_act kinds (protocol 173)
const PAPER := Color(0.86, 0.81, 0.69)
const PIN_HIT_PX := 14.0   # a click this close to a mark's foot picks it
const LABEL_FONT := "res://assets/ui/fonts/EBGaramond-Regular.ttf"
const LABEL_PX := 17   # Lane A pictures 23 Nov 2026: 14 px read tiny at the default zoom
const LABEL_HALO_PX := 5   # paper round each letter, so a name over the woods' tree marks still reads (as a printed map clears ground for its names)
const ZOOM_MIN := 0.5
const ZOOM_MAX := 16.0   # Dave 23 Nov 2026: "I would also like to be able to zoom in more on the map" (it was 6: a 16 m cell 24 px; now 64 px)
const ZOOM_STEP := 1.2   # one wheel notch
const ZOOM_EASE := 14.0  # how fast the page glides to the zoom asked for (per second): smooth steps, not jumps

var knowledge = null: set = set_knowledge
var where: Callable                 # () -> Vector3, the body's position
var tracking: Callable              # () -> the character's Tracking level: at knowledge.trails_tracking and up the game trails are drawn
var pin_act: Callable               # (kind, id, x, z, text) -> net.map_pin_act (Net.PIN_*): the server changes the marks and sends them back
var editable: bool = true           # false on a Bark map's page of the map book: its marks are the drawer's, not to change (protocol 191)
var show_you: bool = true           # false on a clan wall map (R-MAP-CLAN-WALL): no "you" stamp, which would cover the clan's own marks at the hall
var bark_window: bool = false       # the Bark map window is out: a click on the paper moves it (R-MAP-BARK-SHARE)
var window_at: Vector2 = Vector2.ZERO   # the window's centre, world x/z
var _centre_on_data: bool = false   # a Bark map page: the page centres on its own ground once its blocks come, not on the reader
var turn_book: Callable             # (step) -> the left and right arrow keys turn the map book's pages (journal_view.gd)
var clan_land: Callable             # () -> [the Clan page's "land" row, the clan's name] (journal_view.gd): the clan's land, drawn on your own map page (G13)
var _trails_on: bool = false
var player_at: Vector3 = Vector3.ZERO
var zoom: float = 1.5               # screen pixels per sketch pixel
var _zoom_to: float = -1.0          # the zoom the wheel asked for, glided to in _process (-1: none)
var _zoom_about: Vector2 = Vector2.ZERO   # the page point that stays put while zooming (the mouse)
var centre: Vector2 = Vector2.ZERO  # the world sketch pixel at the middle of the page
var follow: bool = true             # stays on the player until the page is dragged

var _textures: Dictionary = {}      # Vector2i block -> {"wash": ImageTexture (one pixel a cell), "batches": the block's ink strokes (map_sketch.gd)}
var _label_font: Font = null        # the labels' hand: EB Garamond (assets/ui/fonts), else the theme's font
var _dirty: Dictionary = {}         # Vector2i block -> true
var _dragging: bool = false
var _press_at: Vector2 = Vector2.ZERO   # where the left button went down: a release near it is a click, not a drag
var _dragged: bool = false
var _selected: int = -1             # the mark whose box is open, -1 none
var _want_new: bool = false         # a mark was asked for: the next new id the server sends is opened
var _known_ids: Array = []          # the mark ids held before the last change (to tell which one is new)
var _box: PanelContainer = null     # the open mark's box, top right of the page
var _box_name: LineEdit = null
var _box_title: Label = null
var _job: int = -1                  # the WorkerThreadPool task drawing _job_block, -1 none
var _job_block: Vector2i = Vector2i.ZERO
var _job_out: Array = [null]        # the task's Image


func _ready() -> void:
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR   # the surveyed wash is one pixel a cell: smoothed, it fades out softly at its edge

	if ResourceLoader.exists(LABEL_FONT):
		_label_font = load(LABEL_FONT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visibility_changed.connect(func() -> void:
		_dragging = false   # a drag cut off by closing the Journal never carries over
		if is_visible_in_tree():
			follow = not _centre_on_data)   # a Bark map page stays on its own ground
	tree_exited.connect(func() -> void: _dragging = false)


func set_knowledge(store) -> void:
	if knowledge != null and knowledge.block_changed.is_connected(_on_block_changed):
		knowledge.block_changed.disconnect(_on_block_changed)

	if knowledge != null and knowledge.traps_changed.is_connected(queue_redraw):
		knowledge.traps_changed.disconnect(queue_redraw)

	if knowledge != null and knowledge.trails_changed.is_connected(queue_redraw):
		knowledge.trails_changed.disconnect(queue_redraw)

	if knowledge != null and knowledge.pins_changed.is_connected(_on_pins_changed):
		knowledge.pins_changed.disconnect(_on_pins_changed)

	knowledge = store
	_centre_on_data = false
	_textures.clear()
	_dirty.clear()
	_job_out = [null]   # a block still being drawn from the old store is dropped when it finishes
	_select(-1)

	if knowledge != null:
		knowledge.block_changed.connect(_on_block_changed)
		knowledge.traps_changed.connect(queue_redraw)
		knowledge.trails_changed.connect(queue_redraw)
		knowledge.pins_changed.connect(_on_pins_changed)
		_known_ids = _pin_ids()

		for block in knowledge.blocks:
			_dirty[block] = true

	queue_redraw()


# A Bark map page opens on its own ground (gate review 17 Dec 2026: the reader may stand far from it): the middle of its blocks.
func centre_on_blocks() -> void:
	follow = false
	_centre_on_data = true

	if knowledge == null or knowledge.blocks.is_empty():
		return   # its blocks are still coming: _on_block_changed centres when they do

	var sum: Vector2 = Vector2.ZERO

	for block in knowledge.blocks:
		sum += Vector2(block)

	var side: float = float(knowledge.block_cells * Sketch.PX)
	centre = (sum / float(knowledge.blocks.size()) + Vector2(0.5, 0.5)) * side
	queue_redraw()


# A changed block, and its eight neighbours: their edge pixels read its cells.
func _on_block_changed(block: Vector2i) -> void:
	if _centre_on_data:
		centre_on_blocks()

	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var b: Vector2i = block + Vector2i(dx, dz)

			if b == block or knowledge.blocks.has(b) or _textures.has(b):
				_dirty[b] = true

	queue_redraw()


func _world_to_sketch(at: Vector3) -> Vector2:
	var per_m: float = float(Sketch.PX) / knowledge.cell_m
	return Vector2(at.x * per_m, at.z * per_m)


func _process(delta: float) -> void:
	if knowledge == null or not is_visible_in_tree():
		return

	if _zoom_to > 0.0:
		var was: float = zoom
		zoom = _zoom_to if absf(_zoom_to - zoom) < 0.002 * _zoom_to else lerpf(zoom, _zoom_to, 1.0 - exp(-ZOOM_EASE * delta))

		if not follow:
			# The ground under the mouse stays under the mouse.
			var middle: Vector2 = size * 0.5
			centre += (_zoom_about - middle) / was - (_zoom_about - middle) / zoom

		if zoom == _zoom_to:
			_zoom_to = -1.0

		queue_redraw()

	var trails_on: bool = tracking.is_valid() and float(tracking.call()) >= float(knowledge.trails_tracking)

	if trails_on != _trails_on:
		_trails_on = trails_on
		queue_redraw()

	if where.is_valid():
		var at: Vector3 = where.call()

		if at.distance_squared_to(player_at) > 0.01:
			player_at = at
			queue_redraw()

	if follow:
		var want: Vector2 = _world_to_sketch(player_at)

		if want.distance_to(centre) > 0.5:
			centre = want
			queue_redraw()

	if _job >= 0:
		if not WorkerThreadPool.is_task_completed(_job):
			return

		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1

		if knowledge.blocks.has(_job_block) and _job_out[0] != null:
			var drawn: Dictionary = _job_out[0]
			_textures[_job_block] = {"wash": ImageTexture.create_from_image(drawn["wash"]), "batches": drawn["batches"]}
			queue_redraw()

	# The dirty block nearest the middle of the page next.
	var size_px: float = float(knowledge.block_cells * Sketch.PX)
	var mid: Vector2 = centre / size_px - Vector2(0.5, 0.5)

	while not _dirty.is_empty():
		var best: Vector2i = _dirty.keys()[0]

		for block in _dirty:
			if Vector2(block).distance_squared_to(mid) < Vector2(best).distance_squared_to(mid):
				best = block

		_dirty.erase(best)

		if not knowledge.blocks.has(best):
			_textures.erase(best)
			queue_redraw()
			continue

		var side: int = knowledge.block_cells * Sketch.PX
		var grid: Dictionary = Sketch.gather(knowledge, Vector2i(best.x * side, best.y * side), Vector2i(side, side))
		var out: Array = [null]
		_job_out = out
		_job_block = best
		_job = WorkerThreadPool.add_task(func() -> void: out[0] = Sketch.paint(grid), false, "map sketch")
		return


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _job >= 0:
		WorkerThreadPool.wait_for_task_completion(_job)   # a task is never left running on a freed page


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)

	if knowledge == null:
		return

	var size_px: float = float(knowledge.block_cells * Sketch.PX)
	var middle: Vector2 = size * 0.5
	var shown: Array = []   # blocks on the page

	# The ink is drawn in sketch pixels, scaled by the zoom (its widths divided by it, so a pen line stays a pen line at any zoom).
	draw_set_transform(middle - centre * zoom, 0.0, Vector2(zoom, zoom))

	for block in _textures:
		var rect: Rect2 = Rect2(middle + (Vector2(block) * size_px - centre) * zoom, Vector2(size_px, size_px) * zoom)

		if rect.intersects(Rect2(Vector2.ZERO, size)):
			shown.append(block)
			draw_texture_rect(_textures[block]["wash"], Rect2(Vector2(block) * size_px, Vector2(size_px, size_px)), false)

	for block in shown:
		for batch in _textures[block]["batches"]:
			draw_multiline(batch[0], Color(Sketch.INK, float(batch[2])), maxf(float(batch[1]), 0.6) / zoom, true)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if knowledge.is_empty():
		var font: Font = get_theme_default_font()
		var text: String = "Nothing mapped yet. Explore to fill this page."
		var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		draw_string(font, middle - Vector2(width * 0.5, 0.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(Sketch.INK, 0.6))

	# Game trails (Dave 23 Nov 2026), once Tracking reaches knowledge.trails_tracking: a thin dashed charcoal line, only where surveyed.
	if _trails_on:
		var page: Rect2 = Rect2(Vector2.ZERO, size).grow(8.0)

		var per_m: float = float(Sketch.PX) / knowledge.cell_m
		var view: Rect2 = Rect2((centre - middle / zoom) / per_m, size / zoom / per_m)   # the page in world metres

		for step in knowledge.surveyed_trail_steps(view):
			var a: Vector2 = middle + (_world_to_sketch(Vector3(step[0].x, 0.0, step[0].y)) - centre) * zoom
			var b: Vector2 = middle + (_world_to_sketch(Vector3(step[1].x, 0.0, step[1].y)) - centre) * zoom

			if page.has_point(a) or page.has_point(b):
				draw_dashed_line(a, b, Color(Sketch.INK, 0.55), 1.2, 4.0)

	# The clan's land (G13 clan land): a dashed charcoal circle with the clan's name, on your own map only (not on a Bark map's page).
	if editable and clan_land.is_valid():
		var got: Array = clan_land.call()
		var land: Array = got[0]

		if land.size() >= 5:
			var mid: Vector2 = middle + (_world_to_sketch(Vector3(float(land[3]), 0.0, float(land[4]))) - centre) * zoom
			var rim: Vector2 = middle + (_world_to_sketch(Vector3(float(land[3]) + float(land[0]), 0.0, float(land[4]))) - centre) * zoom
			var r_px: float = mid.distance_to(rim)

			if Rect2(Vector2.ZERO, size).grow(r_px).has_point(mid):
				var steps: int = 48

				for i in steps:
					if i % 2 == 0:
						draw_line(mid + Vector2.from_angle(TAU * i / steps) * r_px, mid + Vector2.from_angle(TAU * (i + 1) / steps) * r_px, Color(Sketch.INK, 0.6), 1.5, true)

				_write_label("Land of %s" % str(got[1]), mid + Vector2(0.0, -r_px - 6.0), [])

	# Landmarks this character has seen: a small inked picture each, with its name written under it once the page is close enough to read.
	var taken: Array = []   # label rects already written: a label that would sit on another is left off

	# The player's own marks first, so their names win a crowded spot: an inked flag, the open one bold.
	for pin in knowledge.pins:
		var foot: Vector2 = _pin_spot(pin)

		if Rect2(Vector2.ZERO, size).grow(30.0).has_point(foot):
			_draw_pin(foot, int(pin[0]) == _selected)
			_write_label(str(pin[2]), foot + Vector2(0.0, 17.0), taken)

	for block in knowledge.marks:
		var rect: Rect2 = Rect2(middle + (Vector2(block) * size_px - centre) * zoom, Vector2(size_px, size_px) * zoom).grow(40.0)

		if not rect.intersects(Rect2(Vector2.ZERO, size)):
			continue

		for mark in knowledge.marks[block]:
			var spot: Vector2 = middle + (_world_to_sketch(Vector3(mark[1].x, 0.0, mark[1].y)) - centre) * zoom

			if Rect2(Vector2.ZERO, size).grow(30.0).has_point(spot) and DisplaySettings.map_shows(str(mark[0])):   # Esc > Settings > Auto-map (R-MAP-AUTO)
				MapMarks.draw_mark(self, str(mark[0]), spot)

				if zoom >= LABELS_FROM_ZOOM and str(mark[2]) != "":
					_write_label(str(mark[2]), spot + Vector2(0.0, 23.0), taken)

	# The traps this character has set: a snare is a noose on its stake, a Bird trap a little cage.
	for trap in knowledge.traps:
		var spot: Vector2 = middle + (_world_to_sketch(Vector3(trap[0].x, 0.0, trap[0].y)) - centre) * zoom

		if Rect2(Vector2.ZERO, size).grow(12.0).has_point(spot):
			_draw_trap(spot, str(trap[1]))

	# Where you are: a little solid black person (Dave 23 Nov 2026: "a stamp of a little person"; "it needs to be simple and obvious"; "like a
	# little all black gingerbread shape"), the same size at every zoom, last on the page so nothing covers it.
	if show_you:
		_draw_person(middle + (_world_to_sketch(player_at) - centre) * zoom, 1.3)

	if bark_window:
		# The Bark map window: the fixed square a Bark map holds, a charcoal frame with its name on top.
		var half: float = knowledge.bark_map_m * 0.5
		var lo: Vector2 = middle + (_world_to_sketch(Vector3(window_at.x - half, 0.0, window_at.y - half)) - centre) * zoom
		var hi: Vector2 = middle + (_world_to_sketch(Vector3(window_at.x + half, 0.0, window_at.y + half)) - centre) * zoom
		var frame: Rect2 = Rect2(lo, hi - lo)
		draw_rect(frame, Color(Sketch.INK, 0.08))
		draw_rect(frame, Color(PAPER, 0.9), false, 5.0)
		draw_rect(frame, Color(Sketch.INK, 0.9), false, 2.0)
		_write_label("Bark map", frame.position + Vector2(frame.size.x * 0.5, -6.0), [])

	_draw_legend()


# The "you" stamp: a gingerbread figure in solid ink with a rim of paper round it, so it stands clear of woods and lines. About 26 px tall at 1.3.
const PERSON := [Vector2(-2.0, -3.0), Vector2(-7.0, -2.0), Vector2(-7.5, 0.5), Vector2(-2.6, 0.0), Vector2(-3.0, 4.5), Vector2(-5.2, 9.6),
	Vector2(-2.0, 10.0), Vector2(0.0, 5.6), Vector2(2.0, 10.0), Vector2(5.2, 9.6), Vector2(3.0, 4.5), Vector2(2.6, 0.0), Vector2(7.5, 0.5),
	Vector2(7.0, -2.0), Vector2(2.0, -3.0)]
const PERSON_HEAD := Vector2(0.0, -6.6)
const PERSON_HEAD_R := 3.6


func _draw_person(at: Vector2, scale_by: float) -> void:
	var body: PackedVector2Array = PackedVector2Array()

	for p in PERSON:
		body.append(at + p * scale_by)

	var rim: PackedVector2Array = body.duplicate()
	rim.append(body[0])
	var paper: Color = Color(PAPER, 0.95)
	draw_polyline(rim, paper, 4.0, true)
	draw_circle(at + PERSON_HEAD * scale_by, PERSON_HEAD_R * scale_by + 2.0, paper)
	draw_colored_polygon(body, Sketch.INK)
	draw_circle(at + PERSON_HEAD * scale_by, PERSON_HEAD_R * scale_by, Sketch.INK)


# A small key in the page's lower left corner (coordinator 23 Nov 2026: what the marks mean, on the map itself). The game-trail row only shows
# once the trails are drawn; the trap rows always (a tester reads what a mark will be before setting one).
const LEGEND_PX := 14
const LEGEND_ROW := 20.0


# True while blocks still wait to be painted (the wall map picture keeps drawing until this is false).
func is_busy() -> bool:
	return not _dirty.is_empty() or _job >= 0


func _draw_legend() -> void:
	var font: Font = get_theme_default_font()
	var rows: Array = [["you", "You"], ["pin", "Your mark"], ["snare_trap", "Snare"], ["bird_trap_set", "Stick trap"], ["pit_trap_set", "Pit trap"], ["net_trap_set", "Net trap"]]

	if not show_you:
		rows.pop_front()   # a wall map draws no person mark, so the legend lists no "You" (coordinator picture check 24 Dec)

	if _trails_on:
		rows.append(["trail", "Game trail"])

	var width: float = 0.0

	for row in rows:
		width = maxf(width, font.get_string_size(str(row[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, LEGEND_PX).x)

	width += 30.0   # the mark's column (the Journal's footer already says wheel to zoom, drag to move)
	var box: Rect2 = Rect2(Vector2(10.0, size.y - 10.0 - LEGEND_ROW * rows.size() - 8.0), Vector2(width + 16.0, LEGEND_ROW * rows.size() + 8.0))
	draw_rect(box, Color(PAPER.lightened(0.08), 0.92))
	draw_rect(box, Color(Sketch.INK, 0.35), false, 1.0)
	var ink: Color = Color(Sketch.INK, 0.85)

	for i in range(rows.size()):
		var y: float = box.position.y + 4.0 + LEGEND_ROW * (i + 0.5)
		var mark: Vector2 = Vector2(box.position.x + 16.0, y)
		match str(rows[i][0]):
			"you":
				_draw_person(mark + Vector2(0, 1), 0.75)
			"pin":
				_draw_pin(mark + Vector2(-2, 6), false)
			"trail":
				draw_dashed_line(mark + Vector2(-8, 0), mark + Vector2(8, 0), Color(Sketch.INK, 0.55), 1.2, 4.0)
			_:
				_draw_trap(mark + Vector2(0, -2), str(rows[i][0]))
		draw_string(font, Vector2(box.position.x + 32.0, y + LEGEND_PX * 0.35), str(rows[i][1]), HORIZONTAL_ALIGNMENT_LEFT, -1, LEGEND_PX, ink)


# A landmark's name, centred under its picture, unless it would sit on a name already written.
func _write_label(text: String, at: Vector2, taken: Array) -> void:
	var font: Font = _label_font if _label_font != null else get_theme_default_font()
	var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_PX).x
	var box: Rect2 = Rect2(at - Vector2(width * 0.5, LABEL_PX * 0.8), Vector2(width, LABEL_PX * 1.1))

	for other in taken:
		if box.intersects(other):
			return

	taken.append(box)
	draw_string_outline(font, Vector2(at.x - width * 0.5, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_PX, LABEL_HALO_PX, Color(PAPER, 0.9))
	draw_string(font, Vector2(at.x - width * 0.5, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_PX, Color(Sketch.INK, 0.9))


# One trap mark at `spot`.
func _draw_trap(spot: Vector2, kind: String) -> void:
	var ink: Color = Color(Sketch.INK, 0.9)

	if kind == "bird_trap_set":
		draw_polyline(PackedVector2Array([spot + Vector2(-5, 4), spot + Vector2(0, -5), spot + Vector2(5, 4), spot + Vector2(-5, 4)]), ink, 1.6)
		draw_line(spot + Vector2(0, -5), spot + Vector2(0, 4), ink, 1.2)
	elif kind == "net_trap_set":
		draw_arc(spot, 5.0, 0.0, PI, 10, ink, 1.6)   # a hanging net: a bag under its rope
		draw_line(spot + Vector2(0, -7), spot, ink, 1.2)
		draw_line(spot + Vector2(-3, 2), spot + Vector2(3, 2), ink, 1.0)
	elif kind == "pit_trap_set":
		draw_rect(Rect2(spot - Vector2(5, 5), Vector2(10, 10)), ink, false, 1.6)   # a square hole, crossed by its sticks
		draw_line(spot + Vector2(-5, 0), spot + Vector2(5, 0), ink, 1.2)
		draw_line(spot + Vector2(0, -5), spot + Vector2(0, 5), ink, 1.2)
	else:
		draw_arc(spot + Vector2(0, -2), 4.0, 0.0, TAU, 14, ink, 1.6)
		draw_line(spot + Vector2(0, 2), spot + Vector2(0, 8), ink, 2.0)


# A mark's foot on the page.
func _pin_spot(pin: Array) -> Vector2:
	var at: Vector2 = pin[1]
	return size * 0.5 + (_world_to_sketch(Vector3(at.x, 0.0, at.y)) - centre) * zoom


# The flag of a hand-placed mark, its foot at `foot`: a pole and a filled pennant, bolder while its box is open.
func _draw_pin(foot: Vector2, open: bool) -> void:
	var ink: Color = Color(Sketch.INK, 0.95)
	var wide: float = 2.4 if open else 1.6
	var flag: PackedVector2Array = PackedVector2Array([foot + Vector2(0, -14), foot + Vector2(9, -10.5), foot + Vector2(0, -7)])
	draw_line(foot + Vector2(0, -2), foot + Vector2(0, -14), Color(PAPER, 0.9), wide + 3.0)
	draw_colored_polygon(flag, ink)
	draw_polyline(PackedVector2Array([flag[0], flag[1], flag[2]]), Color(PAPER, 0.9), 1.0, true)
	draw_line(foot, foot + Vector2(0, -14), ink, wide)


# The id of the mark under a page point, or -1.
func _pin_at(point: Vector2) -> int:
	var best: int = -1
	var best_d: float = PIN_HIT_PX

	for pin in knowledge.pins:
		var d: float = minf(point.distance_to(_pin_spot(pin)), point.distance_to(_pin_spot(pin) + Vector2(3, -10)))   # the foot or the flag

		if d < best_d:
			best_d = d
			best = int(pin[0])

	return best


# The world x/z under a page point.
func _page_to_world(point: Vector2) -> Vector2:
	var per_m: float = float(Sketch.PX) / knowledge.cell_m
	return (centre + (point - size * 0.5) / zoom) / per_m


func _pin_ids() -> Array:
	return knowledge.pins.map(func(pin: Array) -> int: return int(pin[0])) if knowledge != null else []


func _act(kind: int, id: int, at: Vector2 = Vector2.ZERO, text: String = "") -> void:
	if pin_act.is_valid():
		pin_act.call(kind, id, at.x, at.y, text)


func _on_pins_changed() -> void:
	var ids: Array = _pin_ids()

	if _want_new:
		for id in ids:
			if not _known_ids.has(id):
				_want_new = false
				_select(int(id), true)   # the mark just placed opens, ready to be named
				break

	_known_ids = ids

	if _selected >= 0 and not ids.has(_selected):
		_select(-1)
	else:
		_fill_box()

	queue_redraw()


# Open the box of mark `id` (-1 closes it); `typing` puts the cursor in its name (a mark just placed).
func _select(id: int, typing: bool = false) -> void:
	if _box_name != null and _box_name.has_focus():
		_box_name.release_focus()   # its focus_exited sends the name typed for the mark that was open

	_selected = id

	if id < 0:
		if _box != null:
			_box.visible = false

		queue_redraw()
		return

	if _box == null:
		_make_box()

	_box.visible = true
	_fill_box()

	if typing:
		_box_name.grab_focus()
		_box_name.select_all()

	queue_redraw()


func _make_box() -> void:
	_box = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(PAPER.lightened(0.08), 0.96)
	style.border_color = Color(Sketch.INK, 0.4)
	style.set_border_width_all(1)
	style.set_content_margin_all(10)
	_box.add_theme_stylebox_override("panel", style)
	_box.mouse_filter = Control.MOUSE_FILTER_STOP
	var rows: VBoxContainer = VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	_box.add_child(rows)
	_box_title = Label.new()
	_box_title.add_theme_color_override("font_color", Color(Sketch.INK, 0.8))
	rows.add_child(_box_title)
	_box_name = LineEdit.new()
	_box_name.custom_minimum_size = Vector2(260, 0)
	_box_name.placeholder_text = "Name this mark"
	_box_name.text_submitted.connect(func(_typed: String) -> void: _box_name.release_focus())   # focus_exited sends it
	_box_name.focus_exited.connect(_rename)
	rows.add_child(_box_name)
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	rows.add_child(buttons)
	var remove: Button = Button.new()
	remove.text = "Remove"
	remove.focus_mode = Control.FOCUS_NONE
	remove.pressed.connect(func() -> void:
		if _selected >= 0:
			_act(Net.PIN_REMOVE, _selected))
	buttons.add_child(remove)
	var shut: Button = Button.new()
	shut.text = "Close"
	shut.focus_mode = Control.FOCUS_NONE
	shut.pressed.connect(func() -> void: _select(-1))
	buttons.add_child(shut)
	add_child(_box)
	_box.anchor_left = 1.0   # top right of the page, growing left
	_box.anchor_right = 1.0
	_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_box.offset_left = -12.0
	_box.offset_right = -12.0
	_box.offset_top = 12.0


func _fill_box() -> void:
	if _box == null or not _box.visible or knowledge == null:
		return

	var pin: Array = knowledge.pin_by_id(_selected)

	if pin.is_empty():
		return

	_box_title.text = "Your mark (%d of %d)" % [knowledge.pins.size(), knowledge.pins_max]

	if not _box_name.has_focus():
		_box_name.text = str(pin[2])

	_box_name.max_length = knowledge.pin_name_max


# The name typed in the open box, sent when it changed.
func _rename() -> void:
	if _selected < 0 or knowledge == null:
		return

	var pin: Array = knowledge.pin_by_id(_selected)
	var typed: String = _box_name.text.strip_edges()

	if not pin.is_empty() and typed != "" and typed != str(pin[2]):
		_act(Net.PIN_RENAME, _selected, Vector2.ZERO, typed)


# The Bark map window comes out in the middle of the page (Dave 17 Dec 2026: "fixed size selection window on your map page").
func start_window() -> void:
	if knowledge == null:
		return

	bark_window = true
	window_at = _page_to_world(size * 0.5)
	_select(-1)
	queue_redraw()


func stop_window() -> void:
	bark_window = false
	queue_redraw()


# Left and right arrow keys turn the map book's pages while the Map page shows (protocol 191), unless a mark's name is being typed.
func _unhandled_key_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey

	if key == null or not key.pressed or key.echo or not is_visible_in_tree() or not turn_book.is_valid():
		return

	if key.keycode == KEY_LEFT or key.keycode == KEY_RIGHT:
		turn_book.call(-1 if key.keycode == KEY_LEFT else 1)
		get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button: InputEventMouseButton = event

		if (button.button_index == MOUSE_BUTTON_WHEEL_UP or button.button_index == MOUSE_BUTTON_WHEEL_DOWN) and button.pressed:
			var from: float = _zoom_to if _zoom_to > 0.0 else zoom
			var step: float = ZOOM_STEP if button.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / ZOOM_STEP
			_zoom_to = clampf(from * step, ZOOM_MIN, ZOOM_MAX)
			_zoom_about = button.position
			accept_event()
		elif button.button_index == MOUSE_BUTTON_LEFT:
			if button.pressed and button.double_click and knowledge != null and editable and not bark_window:
				_dragging = false

				if _pin_at(button.position) < 0 and knowledge.pins.size() < knowledge.pins_max:
					_want_new = true   # placed with a plain name; its box opens to name it once the server has it
					_act(Net.PIN_ADD, -1, _page_to_world(button.position), "Mark %d" % (knowledge.pins.size() + 1))
			elif button.pressed:
				_dragging = true
				_dragged = false
				_press_at = button.position
			elif _dragging:
				_dragging = false

				if not _dragged and knowledge != null and bark_window:
					window_at = _page_to_world(button.position)   # a click puts the Bark map window there
					queue_redraw()
				elif not _dragged and knowledge != null and editable:
					_select(_pin_at(button.position))   # a click on a mark opens it; on bare paper closes the open one

			accept_event()
		elif button.button_index == MOUSE_BUTTON_RIGHT and button.pressed and knowledge != null and editable:
			var id: int = _pin_at(button.position)

			if id >= 0:
				_act(Net.PIN_REMOVE, id)

			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		if not _dragged and (event as InputEventMouseMotion).position.distance_to(_press_at) < 4.0:
			return   # a hand's wobble on a click is not a drag

		_dragged = true
		follow = false
		centre -= (event as InputEventMouseMotion).relative / zoom
		queue_redraw()
		accept_event()
