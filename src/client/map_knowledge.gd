extends RefCounted

# The client's copy of THIS character's map knowledge (protocol 120, net.map_block_received; the server keeps the record, server_map.gd).
# It only ever holds what the server sent: the cells this character surveyed, heights already rounded to each cell's own skill step.
# The Journal's Map page (map_page.gd) draws from here and redraws only the blocks this says changed.

const Codec := preload("res://src/shared/map_codec.gd")
const TrailCodec := preload("res://src/shared/trail_codec.gd")

signal block_changed(block: Vector2i)
signal traps_changed
signal trails_changed
signal pins_changed
signal pages_changed
signal wall_changed(wall_id: int)

const TRAP_KINDS := ["snare_trap", "bird_trap_set", "pit_trap_set", "net_trap_set"]   # the kinds the Map page has a mark for (data/animals/traps.json)

var cell_m: float = 16.0
var block_cells: int = 32
var blocks: Dictionary = {}   # Vector2i block -> {cell index: [q, height, water, trees]}
var traps: Array = []         # [[Vector2 world x/z, kind], ...]: the traps this character has set (protocol 150, net.trap_marks_received)
var trails: Dictionary = {}   # Vector2i trail block -> [[kind, PackedVector2Array world x/z], ...]: game trails this character was near (protocol 152)
var trails_tracking: int = 10 # the Tracking level from which the Map draws them (data/map.json trails_tracking)
var marks: Dictionary = {}    # Vector2i block -> [[kind, Vector2 world x/z, label], ...]: landmarks this character has seen there (protocol 166)
var paths: Dictionary = {}    # Vector2i block -> {cell index: 1 path, 2 road}
var pins: Array = []          # [[id, Vector2 world x/z, name], ...]: the marks this character placed by hand (protocol 173, tester idea QA #36), on the map only
var pins_max: int = 50        # data/map.json pins_max (the server holds the real limit)
var pin_name_max: int = 24
var pages: Array = []         # [[map id, who drew it, MapKnowledge], ...]: the Bark maps read into the map book, after this own map (protocol 191)
var bark_map_m: float = 512.0 # data/map.json bark_map_m: the side of the square a Bark map holds
var walls: Dictionary = {}    # world item id -> MapKnowledge: the clan wall maps sent while near their frame (protocol 202, R-MAP-CLAN-WALL)
var _steps: Dictionary = {}   # Vector2i trail block -> its surveyed steps (surveyed_trail_steps), dropped when its routes or a map block over it change


func _init() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/map.json"))

	if typeof(parsed) == TYPE_DICTIONARY:
		cell_m = float(parsed.get("cell_m", cell_m))
		block_cells = int(parsed.get("block_cells", block_cells))
		trails_tracking = int(parsed.get("trails_tracking", trails_tracking))
		pins_max = int(parsed.get("pins_max", pins_max))
		pin_name_max = int(parsed.get("pin_name_max", pin_name_max))
		bark_map_m = float(parsed.get("bark_map_m", bark_map_m))


# net.map_block_received: a block replaces what was held for it, its landmarks and path cells with it.
func receive(block_x: int, block_z: int, bytes: PackedByteArray, block_marks: Array = [], block_paths: PackedInt32Array = PackedInt32Array()) -> void:
	set_block(Vector2i(block_x, block_z), Codec.decode(bytes), block_marks, block_paths)


func set_block(block: Vector2i, cells: Dictionary, block_marks: Array = [], block_paths: PackedInt32Array = PackedInt32Array()) -> void:
	if cells.is_empty():
		blocks.erase(block)
	else:
		blocks[block] = cells

	var kept: Array = []

	for row in block_marks:
		if not cells.is_empty() and typeof(row) == TYPE_ARRAY and row.size() >= 4 and typeof(row[1]) in [TYPE_FLOAT, TYPE_INT] and typeof(row[2]) in [TYPE_FLOAT, TYPE_INT]:
			kept.append([str(row[0]), Vector2(float(row[1]), float(row[2])), str(row[3]).left(40)])

	if kept.is_empty():
		marks.erase(block)
	else:
		marks[block] = kept

	var cells_paths: Dictionary = {}

	for v in block_paths:
		if cells.has(v >> 2) and (v & 3) > 0:
			cells_paths[v >> 2] = v & 3

	if cells_paths.is_empty():
		paths.erase(block)
	else:
		paths[block] = cells_paths

	# Trail blocks whose routes may run over this map block (a route can reach a block side past its own) are worked out again.
	var side: float = TrailCodec.ROUTE_BLOCK_M
	var area: Rect2 = Rect2(Vector2(block) * cell_m * float(block_cells), Vector2.ONE * cell_m * float(block_cells)).grow(side)

	for trail_block in _steps.keys():
		if area.intersects(Rect2(Vector2(trail_block) * side, Vector2(side, side))):
			_steps.erase(trail_block)

	block_changed.emit(block)


# net.map_pins_received: the whole set of this character's own marks replaces the last one (protocol 173). A bad row is dropped.
func set_pins(rows: Array) -> void:
	var kept: Array = []

	for row in rows:
		if typeof(row) == TYPE_ARRAY and row.size() >= 4 and typeof(row[1]) in [TYPE_FLOAT, TYPE_INT] and typeof(row[2]) in [TYPE_FLOAT, TYPE_INT]:
			kept.append([int(row[0]), Vector2(float(row[1]), float(row[2])), str(row[3]).left(pin_name_max)])

	pins = kept
	pins_changed.emit()


# net.map_pages_received (protocol 191, R-MAP-BARK-SHARE): the map book's pages after this own map, [[map id, by, pins], ...]. A page already
# held keeps its blocks; one no longer listed is dropped.
func set_pages(rows: Array) -> void:
	var kept: Array = []

	for row in rows:
		if typeof(row) != TYPE_ARRAY or row.size() < 3 or typeof(row[2]) != TYPE_ARRAY:
			continue

		var held = page_of(str(row[0]))

		if held == null:
			held = get_script().new()

		held.set_pins(row[2])
		kept.append([str(row[0]), str(row[1]).left(32), held])

	pages = kept
	pages_changed.emit()


# The page knowledge of a Bark map by its id, or null.
func page_of(map_id: String):
	for page in pages:
		if str(page[0]) == map_id:
			return page[2]

	return null


# net.map_page_block_received: one block of a page; a block for a page not listed is dropped.
func receive_page(map_id: String, block_x: int, block_z: int, bytes: PackedByteArray, block_marks: Array, block_paths: PackedInt32Array) -> void:
	if map_id.begins_with("wall:") and map_id.substr(5).is_valid_int():   # a clan wall map's block (protocol 202), not a page of the book
		var wall_id: int = int(map_id.substr(5))
		wall_of(wall_id, true).receive(block_x, block_z, bytes, block_marks, block_paths)
		wall_changed.emit(wall_id)
		return

	var held = page_of(map_id)

	if held != null:
		held.receive(block_x, block_z, bytes, block_marks, block_paths)


# net.map_wall_received (protocol 202): the marks of clan wall map `wall_id`.
func set_wall_pins(wall_id: int, rows: Array) -> void:
	wall_of(wall_id, true).set_pins(rows)
	wall_changed.emit(wall_id)


# The clan wall map on frame `wall_id`, or null when none was sent (`make`: an empty one is made for it).
func wall_of(wall_id: int, make: bool = false):
	if not walls.has(wall_id) and make:
		walls[wall_id] = get_script().new()

	return walls.get(wall_id)


# The mark with this id ([id, Vector2, name]), or [] when there is none.
func pin_by_id(id: int) -> Array:
	for pin in pins:
		if int(pin[0]) == id:
			return pin

	return []


# net.trap_marks_received: the whole set of this character's traps replaces the last one. A row the page has no mark for is dropped.
func set_traps(rows: Array) -> void:
	var kept: Array = []

	for row in rows:
		if typeof(row) == TYPE_ARRAY and row.size() >= 3 and typeof(row[0]) in [TYPE_FLOAT, TYPE_INT] and typeof(row[1]) in [TYPE_FLOAT, TYPE_INT] and str(row[2]) in TRAP_KINDS:
			kept.append([Vector2(float(row[0]), float(row[1])), str(row[2])])

	traps = kept
	traps_changed.emit()


# net.map_trails_received: one trail block's routes replace what was held for it.
func set_trails(block_x: int, block_z: int, routes: PackedByteArray) -> void:
	var decoded: Array = TrailCodec.decode_routes(routes, Vector2i(block_x, block_z), TrailCodec.ROUTE_BLOCK_M)

	if decoded.is_empty():
		trails.erase(Vector2i(block_x, block_z))
	else:
		trails[Vector2i(block_x, block_z)] = decoded

	_steps.erase(Vector2i(block_x, block_z))

	trails_changed.emit()


# The trail pieces the Map draws: [[a, b], ...] world x/z, each step of a route whose middle lies in a cell this character has surveyed;
# only trail blocks touching `view` (world x/z) when it has a size. Worked out once per trail block and kept until it changes.
func surveyed_trail_steps(view: Rect2 = Rect2()) -> Array:
	var out: Array = []
	var side: float = TrailCodec.ROUTE_BLOCK_M

	for block in trails:
		if view.has_area() and not view.grow(side).intersects(Rect2(Vector2(block) * side, Vector2(side, side))):  # routes spill past their block side
			continue

		if not _steps.has(block):
			var steps: Array = []

			for route in trails[block]:
				var pts: PackedVector2Array = route[1]

				for i in range(1, pts.size()):
					var mid: Vector2 = (pts[i - 1] + pts[i]) * 0.5

					if not cell_at(Vector2i(floori(mid.x / cell_m), floori(mid.y / cell_m))).is_empty():
						steps.append([pts[i - 1], pts[i]])

			_steps[block] = steps

		out.append_array(_steps[block])

	return out


# A cell by its world cell coordinate (any block), [] where nothing is known.
func cell_at(cell: Vector2i) -> Array:
	var block: Vector2i = Vector2i(int(floor(float(cell.x) / float(block_cells))), int(floor(float(cell.y) / float(block_cells))))
	var cells: Dictionary = blocks.get(block, {})

	if cells.is_empty():
		return []

	return cells.get((cell.x - block.x * block_cells) + (cell.y - block.y * block_cells) * block_cells, [])


# 1 path, 2 road, 0 none at a world cell.
func path_at(cell: Vector2i) -> int:
	var block: Vector2i = Vector2i(int(floor(float(cell.x) / float(block_cells))), int(floor(float(cell.y) / float(block_cells))))
	return int(paths.get(block, {}).get((cell.x - block.x * block_cells) + (cell.y - block.y * block_cells) * block_cells, 0))


func is_empty() -> bool:
	return blocks.is_empty()
