extends Node

# The picture on a Clan map frame (R-MAP-CLAN-WALL slice 2, QA #211; plan /mnt/project-files/design/CLAN_MAP_PLAN.md). The server sends a
# wall map to players within 25 m of its frame (protocol 202: blocks by map_page_block "wall:<id>", marks by map_wall); map_knowledge.gd
# keeps it in `walls`. Here each frame near the player gets a SubViewport with a read-only Map page (map_page.gd) on the wall map, centred
# on the frame and wall_view_m from top to bottom (data/map.json), shown on a quad over the frame's "Sheet". The viewport draws only for a
# short time after the wall map changes, then keeps its last picture. Far frames give their viewport back.

const MapPageScript := preload("res://src/client/map_page.gd")
const Sketch := preload("res://src/client/map_sketch.gd")
const SHEET := Vector2(1.84, 1.34)   # piece_look.gd clan_map: the bark sheet inside the frame
const KEEP_M := 30.0                 # a picture is given back past this distance (the server sends within clan_map.gd VIEW_M 25 m)
const FORGET_M := 40.0               # the wall map itself is forgotten past this (the server forgets what it sent at clan_map.gd FORGET_M 35 m)
const TICK_S := 0.3
const HOT_S := 1.5                   # draws this long after a change, and while the page still paints blocks

var knowledge = null                 # MapKnowledge: the player's own; its `walls` hold the wall maps sent
var frame_node: Callable             # (world item id) -> the frame's Node3D, or null while it is not drawn
var where: Callable                  # () -> Vector3, the player's position
var view_m: float = 600.0
var view_px: int = 512
var _views: Dictionary = {}          # world item id -> {"port": SubViewport, "page": MapPage, "quad": MeshInstance3D, "frame": Node3D, "hot": msec}
var _seen_at: Dictionary = {}        # world item id -> Vector3, where its frame was last drawn
var _wait: float = 0.0


func _ready() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/map.json"))

	if typeof(parsed) == TYPE_DICTIONARY:
		view_m = maxf(float(parsed.get("wall_view_m", view_m)), 50.0)
		view_px = clampi(int(parsed.get("wall_view_px", view_px)), 64, 2048)

	if knowledge != null:
		knowledge.wall_changed.connect(_on_wall_changed)


func _on_wall_changed(wall_id: int) -> void:
	if _views.has(wall_id):
		_heat(_views[wall_id])


func _process(delta: float) -> void:
	_wait -= delta

	if _wait > 0.0 or knowledge == null or not where.is_valid() or not frame_node.is_valid():
		return

	_wait = TICK_S
	var at: Vector3 = where.call()

	for wall_id in _views.keys():
		var view: Dictionary = _views[wall_id]
		var node: Variant = frame_node.call(wall_id)

		if not knowledge.walls.has(wall_id) or node != view["frame"] or not is_instance_valid(view["frame"]) or (view["frame"] as Node3D).global_position.distance_to(at) > KEEP_M:
			_drop(wall_id)
			continue

		var page = view["page"]

		if Time.get_ticks_msec() > int(view["hot"]) and not page.is_busy():
			if (view["port"] as SubViewport).render_target_update_mode == SubViewport.UPDATE_ALWAYS:
				(view["port"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE   # one last picture, then it keeps it
		elif page.is_busy():
			_heat(view)

	for wall_id in knowledge.walls.keys():
		if _views.has(wall_id):
			continue

		var node: Variant = frame_node.call(wall_id)

		if node is Node3D and is_instance_valid(node):
			_seen_at[wall_id] = (node as Node3D).global_position

		if _seen_at.has(wall_id) and (_seen_at[wall_id] as Vector3).distance_to(at) > FORGET_M:
			knowledge.walls.erase(wall_id)   # far, or the frame was taken down: the server sends it again when the player comes back
			_seen_at.erase(wall_id)
		elif node is Node3D and is_instance_valid(node) and (node as Node3D).global_position.distance_to(at) <= KEEP_M:
			_make(wall_id, node)


func _make(wall_id: int, node: Node3D) -> void:
	var sheet: Node = node.find_child("Sheet", true, false)

	if not (sheet is MeshInstance3D):
		return   # another look (a model without the sheet): no picture

	var aspect: float = SHEET.x / SHEET.y
	var port: SubViewport = SubViewport.new()
	port.size = Vector2i(view_px, maxi(roundi(float(view_px) / aspect), 16))
	port.disable_3d = true
	port.gui_disable_input = true
	port.transparent_bg = false
	add_child(port)
	var page = MapPageScript.new()
	page.knowledge = knowledge.walls[wall_id]
	page.editable = false
	page.show_you = false   # the frame hangs at the middle; a "you" stamp there would cover the clan's mark for its hall (laptop check 24 Dec)
	page.position = Vector2.ZERO
	page.size = Vector2(port.size)
	var hang: Vector3 = node.global_position
	page.where = func() -> Vector3: return hang
	port.add_child(page)
	page.follow = false
	var wall = knowledge.walls[wall_id]
	page.centre = Vector2(hang.x, hang.z) * float(Sketch.PX) / float(wall.cell_m)
	page.zoom = float(port.size.y) / (view_m * float(Sketch.PX) / float(wall.cell_m))   # wall_view_m of land from top to bottom
	var quad: MeshInstance3D = MeshInstance3D.new()
	var mesh: QuadMesh = QuadMesh.new()
	mesh.size = SHEET
	quad.mesh = mesh
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_texture = port.get_texture()
	mat.roughness = 1.0
	quad.material_override = mat
	quad.name = "Picture"
	quad.position = (sheet as Node3D).position + Vector3(0.0, 0.0, 0.007)   # just in front of the bark, behind the frame's edge
	(sheet as Node3D).get_parent().add_child(quad)
	var sketch: Node = node.find_child("Sketch", true, false)

	if sketch is Node3D:
		(sketch as Node3D).visible = false   # the placeholder charcoal lines give way to the wall map

	_views[wall_id] = {"port": port, "page": page, "quad": quad, "frame": node, "hot": 0}
	_heat(_views[wall_id])


func _heat(view: Dictionary) -> void:
	view["hot"] = Time.get_ticks_msec() + int(HOT_S * 1000.0)
	(view["port"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_ALWAYS


func _drop(wall_id: int) -> void:
	var view: Dictionary = _views[wall_id]
	_views.erase(wall_id)

	if is_instance_valid(view["quad"]):
		(view["quad"] as Node).queue_free()

	if is_instance_valid(view["frame"]):
		var sketch: Node = (view["frame"] as Node).find_child("Sketch", true, false)

		if sketch is Node3D:
			(sketch as Node3D).visible = true

	(view["port"] as Node).queue_free()


# The frame at this world item id (a test reads it): true while it shows its wall map.
func shows(wall_id: int) -> bool:
	return _views.has(wall_id)
