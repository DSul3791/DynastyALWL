extends RefCounted

# QA #48 (R-CORE-FIRST-TIME, 1 Dec 2026: a first-time cost is judged against 1 s). The first frame that drew the 3D world built the render
# pipelines of every material in it at once: Lane A 6 Dec 2026, a draw of 10.6 s cold and 4.1 s warm. Holding all 3D back until the
# workers were idle did not help (EXP-48A: about 50 to 60 pipelines are only built when something is really drawn, shadows included), and
# hiding the world from the camera only did not either (#1393: the sun's shadow pass still drew it). So from the welcome every 3D piece of
# the world is hidden itself, and behind the Joining window the pieces come back a few new materials a frame (fewer after a slow frame),
# each frame building only what it shows. Pieces added while this runs (plants streaming in) wait their turn the same way. A piece whose
# visibility the game changes meanwhile is left to the game. Each reveal is printed with the time of the frame that drew it.

const FreezeWatchScript := preload("res://src/debug/freeze_watch.gd")
const MAX_MSEC := 90000                # whatever is still hidden then is shown at once, as before
const DONE_QUIET_MSEC := 500           # nothing new to show for this long: done
const FAST_FRAME_MS := 150             # a frame quicker than this shows 8 groups next (was 100)
const EMPTY_FRAMES := 1                # first one frame with no world piece at all (sky, light, shadow pass alone)
const PIPELINE_MONITORS := [["surface", Performance.PIPELINE_COMPILATIONS_SURFACE], ["mesh", Performance.PIPELINE_COMPILATIONS_MESH],
	["specialization", Performance.PIPELINE_COMPILATIONS_SPECIALIZATION], ["draw", Performance.PIPELINE_COMPILATIONS_DRAW],
	["canvas", Performance.PIPELINE_COMPILATIONS_CANVAS]]

var busy: bool = false
var hidden_count: int = 0

var _root: Node
var _groups: Dictionary = {}           # material key -> Array of nodes hidden for it
var _order: Array[String] = []         # keys in the order they were met
var _shown: Dictionary = {}            # material key -> true once shown
var _labels: Dictionary = {}           # material key -> the first piece's name, for the log
var _hidden: Dictionary = {}           # node instance id -> node, while hidden by this
var _started_msec: int = 0
var _last_msec: int = 0
var _quiet_since_msec: int = 0
var _frames: int = 0
var _last_shown: String = ""           # what the previous frame showed, printed with the time that frame then took
var _pipelines_seen: Array[int] = []


func start(root: Node) -> void:
	if busy or root == null or not root.is_inside_tree():
		return

	busy = true
	_root = root
	_started_msec = Time.get_ticks_msec()
	_last_msec = _started_msec
	_quiet_since_msec = _started_msec
	_pipelines_text()
	_hide_under(root)
	root.get_tree().node_added.connect(_on_node_added)
	FreezeWatchScript.printer.line("Terrain client: first draw: %d 3D pieces hidden at the welcome in %d material groups (%d ms)" % [hidden_count, _order.size(), Time.get_ticks_msec() - _started_msec])


# Every frame while busy: shows the next groups; true on the frame everything is shown.
func step() -> bool:
	if not busy:
		return false

	_frames += 1
	var now: int = Time.get_ticks_msec()
	var frame_ms: int = now - _last_msec
	_last_msec = now

	var built: String = _pipelines_text()

	if frame_ms >= 200:
		FreezeWatchScript.printer.line("Terrain client: first draw frame %d took %d ms after showing %s, pipelines built: %s" % [_frames - 1, frame_ms, _last_shown if _last_shown != "" else "nothing", built])

	_last_shown = ""

	if _frames <= EMPTY_FRAMES:
		_quiet_since_msec = now
		_last_shown = "nothing (empty frame)"
		return false

	if now - _started_msec >= MAX_MSEC:
		finish("cap reached")
		return true

	# How many material groups this frame shows: many after a quick frame, or after a slow one that built no pipeline (its time was the
	# join's own loading: animals, NPCs, physics; Lane A #2772 join, 22 Dec 2026: frames of 260-656 ms with no pipeline built still showed
	# one group each, so 487 pieces took 38 frames and 11 s); few after a slow frame that did build them.
	var count: int = 8 if frame_ms < FAST_FRAME_MS else (4 if built == "none" else (2 if frame_ms < 300 else 1))
	var names: PackedStringArray = PackedStringArray()

	while count > 0 and not _order.is_empty():
		var key: String = _order.pop_front()
		var shown_nodes: int = _show_group(key)

		if shown_nodes > 0:
			count -= 1
			names.append("%s x%d" % [_labels.get(key, key), shown_nodes])

	if not names.is_empty():
		_last_shown = ", ".join(names)
		_quiet_since_msec = now
	elif now - _quiet_since_msec >= DONE_QUIET_MSEC:
		finish("all shown")
		return true

	return false


func finish(why: String) -> void:
	if not busy:
		return

	busy = false

	if is_instance_valid(_root) and _root.is_inside_tree() and _root.get_tree().node_added.is_connected(_on_node_added):
		_root.get_tree().node_added.disconnect(_on_node_added)

	var left: int = 0

	for key in _order:
		left += _show_group(key)

	_order.clear()
	_groups.clear()
	_labels.clear()
	FreezeWatchScript.printer.line("Terrain client: first draw done after %d ms and %d frames (%s): %d pieces hidden in all, %d shown at the end" % [Time.get_ticks_msec() - _started_msec, _frames, why, hidden_count, left])


func _hide_under(node: Node) -> void:
	for child in node.get_children():
		if child is SubViewport or child is CanvasLayer:
			continue   # previews and the HUD: their own views

		_consider(child)
		_hide_under(child)


func _on_node_added(node: Node) -> void:
	if busy and (node is GeometryInstance3D or node is VoxelLodTerrain) and is_instance_valid(_root) and _root.is_ancestor_of(node) and not _in_own_view(node):
		_consider.call_deferred(node)   # once its mesh and materials are set; deferred calls run before this frame's draw


# Under a SubViewport or CanvasLayer (previews, the HUD): their own views, never held, as at the welcome (_hide_under).
func _in_own_view(node: Node) -> bool:
	var up: Node = node.get_parent()

	while up != null and up != _root:
		if up is SubViewport or up is CanvasLayer:
			return true

		up = up.get_parent()

	return false


func _consider(node: Node) -> void:
	if not busy or not is_instance_valid(node) or not node.is_inside_tree() or _hidden.has(node.get_instance_id()):
		return

	if not (node is GeometryInstance3D or node is VoxelLodTerrain) or not (node as Node3D).visible:
		return

	var key: String = _key(node)

	if _shown.has(key):
		return   # its materials are built already

	(node as Node3D).visible = false
	_hidden[node.get_instance_id()] = node
	(node as Node3D).visibility_changed.connect(_on_game_changed.bind(node), CONNECT_ONE_SHOT)
	hidden_count += 1

	if not _groups.has(key):
		_groups[key] = []
		_labels[key] = "%s %s" % [node.get_class(), node.name]
		_order.append(key)

	(_groups[key] as Array).append(node)


# The game showed or hid a piece itself while it waited: it is the game's again.
func _on_game_changed(node: Node) -> void:
	if is_instance_valid(node):
		_hidden.erase(node.get_instance_id())


func _show_group(key: String) -> int:
	_shown[key] = true
	var shown_nodes: int = 0

	for node in _groups.get(key, []):
		if not is_instance_valid(node) or not _hidden.has(node.get_instance_id()):
			continue

		_hidden.erase(node.get_instance_id())
		var callback: Callable = _on_game_changed.bind(node)

		if (node as Node3D).visibility_changed.is_connected(callback):
			(node as Node3D).visibility_changed.disconnect(callback)

		(node as Node3D).visible = true
		shown_nodes += 1

	_groups.erase(key)
	return shown_nodes


# Pipelines built since the last call, as "surface 3, mesh 1" ("none" when none).
func _pipelines_text() -> String:
	if _pipelines_seen.size() != PIPELINE_MONITORS.size():
		_pipelines_seen.resize(PIPELINE_MONITORS.size())
		_pipelines_seen.fill(0)

	var parts: PackedStringArray = PackedStringArray()

	for i in range(PIPELINE_MONITORS.size()):
		var total: int = int(Performance.get_monitor(PIPELINE_MONITORS[i][1]))

		if total != _pipelines_seen[i]:
			parts.append("%s %d" % [PIPELINE_MONITORS[i][0], total - _pipelines_seen[i]])

		_pipelines_seen[i] = total

	return "none" if parts.is_empty() else ", ".join(parts)


# The piece's kind and the materials it draws with: pieces with the same key need the same pipelines.
static func _key(node: Node) -> String:
	var ids: PackedStringArray = PackedStringArray()

	if node is VoxelLodTerrain:
		_add_material(ids, (node as VoxelLodTerrain).material)
	else:
		var geometry: GeometryInstance3D = node as GeometryInstance3D
		_add_material(ids, geometry.material_override)
		_add_material(ids, geometry.material_overlay)

		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			for s in range((node as MeshInstance3D).mesh.get_surface_count()):
				_add_material(ids, (node as MeshInstance3D).get_active_material(s))
		elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null:
			_add_mesh(ids, (node as MultiMeshInstance3D).multimesh.mesh)
		elif node is GPUParticles3D:
			for p in range((node as GPUParticles3D).draw_passes):
				_add_mesh(ids, (node as GPUParticles3D).get_draw_pass_mesh(p))

	ids.sort()
	return "%s|%s" % [node.get_class(), ",".join(ids)]   # no node name: streamed pieces get made-up names


static func _add_mesh(ids: PackedStringArray, mesh: Mesh) -> void:
	if mesh == null:
		return

	for s in range(mesh.get_surface_count()):
		_add_material(ids, mesh.surface_get_material(s))


static func _add_material(ids: PackedStringArray, material: Material) -> void:
	while material != null:
		ids.append(str(material.get_instance_id()))
		material = material.next_pass
