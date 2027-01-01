extends Node3D

# QA #48. Two warm-ups while the client waits for the welcome, behind the Joining window.
# 1. EXP-48D: Godot recompiles the pipelines of every surface in the scene, hidden or not, in the frame where a renderer-wide feature is
#    first used (render_forward_clustered.cpp _update_dirty_geometry_pipelines: SSAO's normal-roughness pass, TAA's motion vectors, lamp
#    shadow cubemaps). A tiny stand-in scene with the game's look is drawn first, so the switch happens while almost no surface exists
#    (Lane A: the first world frame went from 4.9 to 0.9 s warm, 11.8 to 2.3 s cold).
# 2. EXP-48E: the shaders then moved into the welcome where each material is made (cold: the wind cue 3.7 s). The materials of the last
#    join are recorded (user://shader_warm/, textures replaced by a 1x1 stand-in, which keeps the shader the same) and drawn on the stand-in
#    before the welcome (a batch a frame, point 3): a custom shader's compile lands in Godot's disk shader cache, and a standard or particle material's
#    shader is the very one the welcome's same-featured materials share (BaseMaterial3D's shader map), kept alive here until the first
#    world draw is done. Each frame's time and pipelines are printed.
# 3. #2791 (Lane A 22 Dec 2026, 613134a8: "first draw frame 1" 1899 ms, empty frame, 36 surface pipelines): the client now connects only
#    when the replay is done (warm_done), and a frame draws a batch of materials, not one: a local welcome came a few frames after the
#    features, before most of the list was drawn. A surface's pipeline is keyed by its mesh's vertex format and primitive as well as its
#    shader, so a material on the box warmed the shader but not the world surface's pipeline. A material is now recorded with the format
#    and primitive of each ArrayMesh surface it is drawn on (meta "shape"), and replayed on a small mesh made with that same format.
# 4. #2791 (Lane A 5b26e5fb join 2: first draw frame 14 1106 ms, "inventory: world items 1073", first shown log_bench near the spawn): the
#    last join's model files (MODEL_LIST) are read on a loader thread, one at a time, while the features and materials are drawn, and handed
#    to ModelFiles, so a placed piece near the spawn reads no .glb on the main thread.
# 5. #2791 (Lane A 36f2d5f1 join 2: first draw frame 4 1048 ms, "npcs 941"): the first NPC body of a run paid its first-time costs (the
#    body scene, outfit, label, chair and bed, their materials, and a wait for a body or hair file the NPC view starts reading only at the
#    welcome) in a world frame. A stand-in NPC view is made at setup (its _ready starts the NPCs' body and hair files on loader threads), and
#    once they are read the camp's NPCs (WARM_NPCS) are made and drawn here, so the world's first NPCs find that work done.

const FreezeWatchScript := preload("res://src/debug/freeze_watch.gd")
const LookSettings := preload("res://src/client/look_settings.gd")
const ShaderPool := preload("res://src/client/shader_pool.gd")
const SkyClouds := preload("res://src/client/sky_clouds.gd")
const WindCueScript := preload("res://src/client/wind_cue.gd")
const DIR := "user://shader_warm/"
const SHIPPED_DIR := "res://assets/shader_warm/"   # a starting list made from a recorded join, so a first start replays too
const MAX_FILES := 600
const MODEL_LIST := DIR + "model_files.json"   # the model files the last joins read (ModelFiles.read_files), newest kept
const MAX_MODELS := 80
const ModelFiles := preload("res://src/client/model_files.gd")
const DynastyBodyScript := preload("res://src/client/character/dynasty_body.gd")
const NpcViewScript := preload("res://src/client/npc_view.gd")

var _frames: int = 0
var _last_msec: int = 0
var _seen: Array[int] = []
var _files: PackedStringArray = PackedStringArray()
var _next_file: int = 0
var _batch: int = 4                    # recorded materials drawn in one frame: doubled after a quick frame, halved after a slow one
var _pieces: Array[Node] = []          # the last batch's pieces, freed when the next batch is drawn
var _shape_meshes: Dictionary = {}     # "format primitive" -> ArrayMesh made with that vertex format (null: could not be made)
var _shaped: int = 0                   # replayed materials drawn on their own vertex format
var _kept: Array = []                  # the replayed materials, alive until the first world draw is done
var _stopped: bool = false             # the welcome came (stop): nothing more is drawn or read
var _materials_done: bool = false      # every feature step and every recorded material drawn
var _model_files: PackedStringArray = PackedStringArray()
var _next_model: int = 0
var _model_file: String = ""           # the file a loader thread reads now
var _model_path: String = ""
var _models_read: int = 0
var _models_done: bool = false
var _models_msec: int = 0
var _model_since: int = 0              # when the file now read was asked for
var _model_copy: Node                  # the last model copy drawn by the warm (one at a time)
var _npc_done: bool = false            # the stand-in NPC body is made (or cannot be: no body file, headless)
var _npc_view: Node3D                  # a stand-in NPC view: its _ready starts the NPC body and hair files
var _box: MeshInstance3D
var _environment: Environment
var _target: Environment               # the game's look; the stand-in's environment takes its features one a frame
var _sun: DirectionalLight3D
var _lamp: OmniLight3D
var _quality: int = 0
var _feature_steps: Array[String] = ["sun shadows", "lamp shadows", "ssao", "glow", "taa", "look", "sky", "wind cue"]
var _last_what: String = "the first 3D frame"


func setup(quality: int) -> void:
	name = "FeatureWarm"
	_quality = quality
	_environment = Environment.new()
	_environment.background_mode = Environment.BG_COLOR
	_environment.background_color = Color.BLACK
	_target = Environment.new()
	LookSettings.apply(_target, null, null, quality)
	get_viewport().use_taa = false   # switched on in its own frame below; the welcome sets the game's own again
	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	add_child(_sun)
	_lamp = OmniLight3D.new()   # a kiln or fire's lamp with shadows (building_look.gd)
	_lamp.omni_range = 6.0
	_lamp.position = Vector3(1.0, 2.0, -3.0)
	add_child(_lamp)
	_box = MeshInstance3D.new()
	_box.mesh = BoxMesh.new()
	_box.material_override = StandardMaterial3D.new()
	_box.position = Vector3(0.0, 0.0, -4.0)
	add_child(_box)
	var floor_piece: MeshInstance3D = MeshInstance3D.new()
	floor_piece.mesh = PlaneMesh.new()
	floor_piece.mesh.size = Vector2(8.0, 8.0)
	floor_piece.material_override = StandardMaterial3D.new()
	floor_piece.position = Vector3(0.0, -0.5, -4.0)
	add_child(floor_piece)
	var camera: Camera3D = Camera3D.new()
	camera.environment = _environment
	add_child(camera)
	camera.current = true
	_files = _list()
	_model_files = _model_list()

	if not DynastyBodyScript.headless() and ResourceLoader.exists(DynastyBodyScript.GLB):
		_npc_view = NpcViewScript.new()
		_npc_view.name = "NpcWarm"
		add_child(_npc_view)
		_npc_view.set_process(false)   # its bodies are made by _npc_step only
	else:
		_npc_done = true
	_models_msec = Time.get_ticks_msec()
	FreezeWatchScript.printer.line("Terrain client: feature warm: %d recorded materials to draw" % _files.size())
	_last_msec = Time.get_ticks_msec()
	_counts()


# True once every renderer feature (shadows, SSAO, glow, TAA, the look, the sky, the wind cue) is on and drawn, every recorded material
# has been drawn once and the listed model files are read, or the warm has stopped (terrain_client _connect_after_warm).
func warm_done() -> bool:
	return _stopped or (_materials_done and _models_done and _npc_done)


# The welcome came: nothing more is drawn; the replayed materials stay until done() (the welcome's own share their shaders).
func stop() -> void:
	if _stopped:
		return

	_stopped = true
	set_process(false)
	visible = false
	FreezeWatchScript.printer.line("Terrain client: feature warm stopped at the welcome: %d of %d recorded materials drawn" % [mini(_next_file, _files.size()), _files.size()])


func _process(_delta: float) -> void:
	_frames += 1
	var now: int = Time.get_ticks_msec()
	var took: int = now - _last_msec

	if not _materials_done:   # once only the model files are read, no line a frame
		FreezeWatchScript.printer.line("Terrain client: feature warm frame %d took %d ms after %s, pipelines built: %s" % [_frames, took, _last_what, _counts()])

	_last_msec = now
	_model_step()

	if _materials_done:
		_npc_step()

		if _models_done and _npc_done:
			set_process(false)

		return

	if not _feature_steps.is_empty():
		_last_what = _feature_steps.pop_front()
		_switch_on(_last_what)
		return

	_free_pieces()

	if _next_file >= _files.size():
		FreezeWatchScript.printer.line("Terrain client: feature warm: all %d recorded materials drawn (%d on their own mesh format)" % [_files.size(), _shaped])
		_materials_done = true
		visible = is_instance_valid(_model_copy)   # a copy added this frame must still be drawn once
		return

	if took < 100:
		_batch = mini(_batch * 2, 32)
	elif took > 400:
		_batch = maxi(_batch >> 1, 1)

	var first: int = _next_file

	while _next_file < _files.size() and _next_file - first < _batch:
		_draw_file(_files[_next_file], _next_file - first)
		_next_file += 1

	_last_what = "recorded materials %d to %d of %d" % [first + 1, _next_file, _files.size()]


# Once the NPC body and hair files are read: the camp's NPCs as the world makes them (npc_view.gd _make_body, WARM_NPCS: their body,
# hair and outfit), one a frame, each drawn in front of the camera for at least one frame (warm_done waits for that) until the warm is freed.
# The world's NPCs then share their scenes, clips, outfit models and materials. A body whose own file is not read yet is left out.
const WARM_NPCS := [["hob", "merchant"], ["edda", "guard"]]   # data/npcs/npcs.json: Hob (Body A, merchant), Edda (body_2, hair, guard)
var _npc_next: int = 0


func _npc_step() -> void:
	if _npc_done:
		return

	if DynastyBodyScript.warm_busy():
		return   # a body or hair file is still read: making a body now would wait for it on this thread

	if _npc_next >= WARM_NPCS.size():
		_npc_done = true   # the last body was made last frame and has been drawn once
		return

	var id: String = WARM_NPCS[_npc_next][0]
	_npc_next += 1
	var model: String = _npc_view.call("_body_model", id)

	if not DynastyBodyScript.ready_to_make(model):
		FreezeWatchScript.printer.line("Terrain client: feature warm: %s's body file (%s) is not read yet, not made" % [id, model])
		return

	var t0: int = Time.get_ticks_msec()
	_npc_view.set("roster", {id: {"name": id, "outfit": WARM_NPCS[_npc_next - 1][1]}})
	var body: Node3D = _npc_view.call("_make_body", id)
	body.position = Vector3(0.8 + 0.8 * float(_npc_next), -0.5, -3.5)
	_npc_view.add_child(body)
	visible = true   # the body is drawn, so its materials' pipelines are built here too
	FreezeWatchScript.printer.line("Terrain client: feature warm: %s's body (%s) made in %d ms" % [id, model, Time.get_ticks_msec() - t0])


# One loader-thread read at a time (no sub-threads: dynasty_body.gd, the join hang); a read file goes to ModelFiles.
func _model_step() -> void:
	if _models_done:
		return

	if DisplayServer.get_name() == "headless":   # the dummy renderer's stores are not thread safe (test_worker_resources; setup is not called headless)
		_models_done = true
		return

	if _model_path != "":
		var status: int = ResourceLoader.load_threaded_get_status(_model_path)

		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return

		if status == ResourceLoader.THREAD_LOAD_LOADED or status == ResourceLoader.THREAD_LOAD_FAILED:
			var packed: PackedScene = ResourceLoader.load_threaded_get(_model_path) as PackedScene   # a failed one is fetched too, so its request ends

			if packed != null:
				ModelFiles.remember(_model_file, packed)
				_models_read += 1
				# One copy made and drawn here (#2791 Lane A febbeeb8: with the file read, the first log_bench still took "model 1246 ms",
				# pipelines built: mesh 9, in a world frame): its first copy's work and its meshes' pipelines are done behind the Joining window.
				var t_copy: int = Time.get_ticks_msec()
				var copy: Node = packed.instantiate()

				if is_instance_valid(_model_copy):
					_model_copy.queue_free()   # its pipelines are built; one copy at a time keeps the warm frames cheap

				_model_copy = null

				if copy is Node3D:
					_model_copy = copy
					(copy as Node3D).position = Vector3(-1.5 + 1.5 * float(_models_read % 3), -0.5, -5.0)
					add_child(copy)
					visible = true   # drawn at least once: the next file is asked for next frame
				elif copy != null:
					copy.free()

				FreezeWatchScript.printer.line("Terrain client: feature warm: model %s read in %d ms, first copy made in %d ms" % [_model_file, t_copy - _model_since, Time.get_ticks_msec() - t_copy])
				_model_path = ""
				return

		_model_path = ""

	while _next_model < _model_files.size():
		var file: String = _model_files[_next_model]
		_next_model += 1
		var path: String = ModelFiles.path_of(file)

		if ModelFiles.has_scene(file) or not ResourceLoader.exists(path):
			continue

		if ResourceLoader.load_threaded_request(path, "", false) == OK:
			_model_file = file
			_model_path = path
			_model_since = Time.get_ticks_msec()
			return

	_models_done = true
	FreezeWatchScript.printer.line("Terrain client: feature warm: %d of %d model files read in %d ms" % [_models_read, _model_files.size(), Time.get_ticks_msec() - _models_msec])


func _free_pieces() -> void:
	for piece in _pieces:
		if is_instance_valid(piece):
			piece.queue_free()   # a new particle system for each process material: one changed under a running system lost its uniform set (Lane A 48E)

	_pieces.clear()


# One recorded material, drawn as piece `slot` of this frame's batch: on a mesh with its recorded vertex format, else on a box.
func _draw_file(path: String, slot: int) -> void:
	var material: Material = load(path) as Material

	if material == null:
		FreezeWatchScript.printer.line("Terrain client: feature warm: %s unreadable" % path.get_file())
		return

	var mode: int = Shader.MODE_SPATIAL

	if material is ShaderMaterial:
		var code: String = str(material.get_meta("code", ""))

		if code == "":
			return

		(material as ShaderMaterial).shader = ShaderPool.shared(code)   # the same Shader the game's own material gets
		mode = (material as ShaderMaterial).shader.get_mode()
	elif material is ParticleProcessMaterial:
		mode = Shader.MODE_PARTICLES

	_kept.append(material)
	@warning_ignore("integer_division")
	var place: Vector3 = Vector3(-2.0 + 0.5 * float(slot % 8), -0.6 + 0.45 * float(slot / 8), -3.5)

	if mode == Shader.MODE_PARTICLES:
		var particles: GPUParticles3D = GPUParticles3D.new()
		particles.amount = 1
		particles.draw_pass_1 = _box.mesh
		particles.position = place
		particles.process_material = material
		add_child(particles)
		_pieces.append(particles)
	elif mode == Shader.MODE_SPATIAL:
		var piece: MeshInstance3D = MeshInstance3D.new()
		var shape: Array = material.get_meta("shape", [])
		var mesh: Mesh = _shape_mesh(int(shape[0]), int(shape[1])) if shape.size() == 2 else null

		if mesh != null:
			_shaped += 1
		else:
			mesh = _box.mesh

		piece.mesh = mesh
		piece.material_override = material
		piece.scale = Vector3(0.3, 0.3, 0.3)
		piece.position = place
		add_child(piece)
		_pieces.append(piece)
	# sky, fog and 2D shaders: compiled where the game draws them


# A six-vertex mesh with the vertex format and primitive of a recorded surface (ArrayMesh.surface_get_format): the pipeline Godot builds for
# a surface is keyed by these as well as by the shader. Null when the format cannot be made here (_shape_of leaves out skinned and 2D ones).
func _shape_mesh(format: int, primitive: int) -> ArrayMesh:
	var key: String = "%d %d" % [format, primitive]

	if _shape_meshes.has(key):
		return _shape_meshes[key]

	var mesh: ArrayMesh = null

	if (format & Mesh.ARRAY_FORMAT_VERTEX) != 0 and primitive >= Mesh.PRIMITIVE_POINTS and primitive <= Mesh.PRIMITIVE_TRIANGLE_STRIP:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		var points: PackedVector3Array = PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(0, 1, 0)])
		var n: int = points.size()
		arrays[Mesh.ARRAY_VERTEX] = points
		var flags: int = format & (Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES | Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE)

		if (format & Mesh.ARRAY_FORMAT_NORMAL) != 0:
			var normals: PackedVector3Array = PackedVector3Array()
			normals.resize(n)
			normals.fill(Vector3(0, 0, 1))
			arrays[Mesh.ARRAY_NORMAL] = normals

		if (format & Mesh.ARRAY_FORMAT_TANGENT) != 0:
			var tangents: PackedFloat32Array = PackedFloat32Array()

			for _i in range(n):
				tangents.append_array(PackedFloat32Array([1.0, 0.0, 0.0, 1.0]))

			arrays[Mesh.ARRAY_TANGENT] = tangents

		if (format & Mesh.ARRAY_FORMAT_COLOR) != 0:
			var colors: PackedColorArray = PackedColorArray()
			colors.resize(n)
			colors.fill(Color.WHITE)
			arrays[Mesh.ARRAY_COLOR] = colors

		for uv in [[Mesh.ARRAY_FORMAT_TEX_UV, Mesh.ARRAY_TEX_UV], [Mesh.ARRAY_FORMAT_TEX_UV2, Mesh.ARRAY_TEX_UV2]]:
			if (format & int(uv[0])) != 0:
				var uvs: PackedVector2Array = PackedVector2Array()

				for p in points:
					uvs.append(Vector2(p.x, p.y))

				arrays[int(uv[1])] = uvs

		for c in range(4):
			if (format & (Mesh.ARRAY_FORMAT_CUSTOM0 << c)) == 0:
				continue

			var shift: int = Mesh.ARRAY_FORMAT_CUSTOM_BASE + c * Mesh.ARRAY_FORMAT_CUSTOM_BITS
			var custom: int = (format >> shift) & Mesh.ARRAY_FORMAT_CUSTOM_MASK
			flags |= custom << shift

			if custom >= Mesh.ARRAY_CUSTOM_R_FLOAT:   # 1 to 4 floats a vertex
				var floats: PackedFloat32Array = PackedFloat32Array()
				floats.resize((custom - Mesh.ARRAY_CUSTOM_R_FLOAT + 1) * n)
				arrays[Mesh.ARRAY_CUSTOM0 + c] = floats
			else:   # bytes: RGBA8 and RG half 4 a vertex, RGBA half 8
				var bytes: PackedByteArray = PackedByteArray()
				bytes.resize((8 if custom == Mesh.ARRAY_CUSTOM_RGBA_HALF else 4) * n)
				arrays[Mesh.ARRAY_CUSTOM0 + c] = bytes

		if (format & Mesh.ARRAY_FORMAT_INDEX) != 0:
			arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 3, 4, 5])

		mesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(primitive, arrays, [], {}, flags)

		if mesh.get_surface_count() != 1:
			mesh = null

	_shape_meshes[key] = mesh
	return mesh


func _switch_on(feature: String) -> void:
	match feature:
		"sun shadows":
			_sun.shadow_enabled = true
		"lamp shadows":
			_lamp.shadow_enabled = true
		"ssao":
			_environment.ssao_enabled = _target.ssao_enabled
		"glow":
			_environment.glow_enabled = _target.glow_enabled
		"taa":
			get_viewport().use_taa = _quality >= LookSettings.TAA_FROM
		"look":
			LookSettings.apply(_environment, _sun, get_viewport(), _quality)
		"sky":   # the welcome's sky takes the same shader (sky_clouds.gd shader_for): 0.8 s of the cold welcome (Lane A 48F)
			_environment.sky = SkyClouds.make_sky(_quality)
			_environment.background_mode = Environment.BG_SKY
		"wind cue":   # a real one, drawn: 3.7 s of the cold welcome and 1 s with only the shader cache emptied, not covered by the replay (48F)
			var cue: Node3D = WindCueScript.new()
			add_child(cue)
			cue.setup()

			for child in cue.get_children():
				if child is GPUParticles3D:
					(child as GPUParticles3D).emitting = true


func _counts() -> String:
	var monitors: Array = [["surface", Performance.PIPELINE_COMPILATIONS_SURFACE], ["mesh", Performance.PIPELINE_COMPILATIONS_MESH],
		["specialization", Performance.PIPELINE_COMPILATIONS_SPECIALIZATION], ["draw", Performance.PIPELINE_COMPILATIONS_DRAW],
		["canvas", Performance.PIPELINE_COMPILATIONS_CANVAS]]
	_seen.resize(monitors.size())
	var parts: PackedStringArray = PackedStringArray()

	for i in range(monitors.size()):
		var total: int = int(Performance.get_monitor(monitors[i][1]))

		if total != _seen[i]:
			parts.append("%s %d" % [monitors[i][0], total - _seen[i]])

		_seen[i] = total

	return "none" if parts.is_empty() else ", ".join(parts)


# The recorded materials' paths: this computer's own and the shipped starting list, one per file name (exported games list a text
# resource as name.tres.remap).
static func _list() -> PackedStringArray:
	var by_name: Dictionary = {}

	for dir in [SHIPPED_DIR, DIR]:
		if not DirAccess.dir_exists_absolute(dir):
			continue

		for file in DirAccess.get_files_at(dir):
			var plain: String = file.trim_suffix(".remap")

			if plain.ends_with(".tres"):
				by_name[plain] = dir + plain

	var names: Array = by_name.keys()
	names.sort()
	var paths: PackedStringArray = PackedStringArray()

	for file in names:
		paths.append(by_name[file])

	return paths


# Records every material the world under `root` draws with (and the looks made ahead in LookWarm), one file per distinct shader, for the
# next start's warm-up. Returns how many new files were written.
static func record(root: Node) -> int:
	if DisplayServer.get_name() == "headless" or root == null or not root.is_inside_tree():
		return 0

	var t0: int = Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(DIR)
	var have: Dictionary = {}

	for path in _list():
		have[path.get_file()] = true

	var found: Dictionary = {}   # file name -> [material, shape]
	var signed: Dictionary = {}  # "material instance id shape" -> true
	var stack: Array[Node] = [root]
	var look_warm: Node = root.get_tree().root.get_node_or_null("LookWarm")

	if look_warm != null:
		stack.append(look_warm)

	while not stack.is_empty():
		var node: Node = stack.pop_back()

		for child in node.get_children():
			stack.append(child)

		_note_node(node, signed, found)

	var written: int = 0

	for file in found:
		if have.has(file) or have.size() + written >= MAX_FILES:
			continue

		if _save_pair(file, found[file]):
			written += 1

	_passes_on = true
	_pass_next_msec = Time.get_ticks_msec() + PASS_EVERY_MS
	var models: int = _record_models()
	FreezeWatchScript.printer.line("Terrain client: feature warm: recorded %d new materials (%d seen, %d on file before), %d model files, in %d ms" % [written, found.size(), have.size(), models, Time.get_ticks_msec() - t0])
	return written


# One node's [material, shape] pairs, each signed once into `found` (file name -> pair).
static func _note_node(node: Node, signed: Dictionary, found: Dictionary) -> void:
	for pair in _materials_of(node):
		var material: Material = pair[0]
		var shape: Array = pair[1]
		var seen: String = "%d %s" % [material.get_instance_id(), str(shape)]

		if signed.has(seen):
			continue   # most pieces share a few materials and meshes: each pair is signed once

		signed[seen] = true
		var key: String = _signature(material)

		if key != "":
			if not shape.is_empty():
				key += " | shape %d %d" % [shape[0], shape[1]]

			found["%s.tres" % key.md5_text()] = pair


static func _save_pair(file: String, pair: Array) -> bool:
	var copy: Material = _stand_in(pair[0])

	if copy != null and not (pair[1] as Array).is_empty():
		copy.set_meta("shape", pair[1])

	return copy != null and ResourceSaver.save(copy, DIR + file) == OK


# Later record passes (perf thread 1 Jan 2027, /mnt/project-files/lane2/perf/WORLD_LOAD_STUTTER.md): record() runs once, at the first world
# draw, so the materials and model files of a town reached later in a run were never drawn behind the next join's Joining window: their
# shaders compiled in a world frame when the town came into view. Every PASS_EVERY_MS of play the world is walked again, PASS_USEC a frame,
# then the new materials are written one a frame and the model list is written again (the run's files first). Nothing is drawn here.
const PASS_EVERY_MS := 120000
const PASS_USEC := 500
static var _passes_on: bool = false   # record() ran: the world's first draw is done
static var _pass_next_msec: int = 0
static var _pass_stack: Array = []    # nodes still to walk (a node freed meanwhile is skipped)
static var _pass_signed: Dictionary = {}
static var _pass_found: Dictionary = {}
static var _pass_write: PackedStringArray = PackedStringArray()   # new file names still to write
static var _pass_have: int = 0
static var _pass_written: int = 0


# The client leaves the world (to the menus, a rejoin, a retry): the passes stop, and the materials a pass held are let go. The next world's
# record() starts them again.
static func pass_reset() -> void:
	_passes_on = false
	_pass_next_msec = 0
	_pass_stack = []
	_pass_signed = {}
	_pass_found = {}
	_pass_write = PackedStringArray()
	_pass_written = 0


# Called every frame by the client; does nothing until record() ran, and between passes.
static func record_step(root: Node) -> void:
	if not _passes_on or root == null or not root.is_inside_tree():
		return

	if _pass_stack.is_empty() and _pass_write.is_empty():
		if Time.get_ticks_msec() < _pass_next_msec:
			return

		_pass_next_msec = Time.get_ticks_msec() + PASS_EVERY_MS
		_pass_have = _list().size()

		if _pass_have >= MAX_FILES:
			_record_models()
			return

		_pass_stack = [root]
		_pass_signed = {}
		_pass_found = {}
		_pass_written = 0
		return

	var t0: int = Time.get_ticks_usec()

	if not _pass_stack.is_empty():
		while not _pass_stack.is_empty() and Time.get_ticks_usec() - t0 < PASS_USEC:
			var node: Variant = _pass_stack.pop_back()

			if not is_instance_valid(node):
				continue

			for child in (node as Node).get_children():
				_pass_stack.append(child)

			_note_node(node as Node, _pass_signed, _pass_found)

		if _pass_stack.is_empty():
			var have: Dictionary = {}

			for path in _list():
				have[path.get_file()] = true

			for file in _pass_found:
				if not have.has(file):
					_pass_write.append(str(file))

			_pass_signed = {}

			if _pass_write.is_empty():
				_pass_found = {}
				_record_models()

		return

	var out_name: String = _pass_write[_pass_write.size() - 1]
	_pass_write.remove_at(_pass_write.size() - 1)

	if _pass_have + _pass_written < MAX_FILES and _save_pair(out_name, _pass_found[out_name]):
		_pass_written += 1

	if _pass_write.is_empty():
		_pass_found = {}
		var models: int = _record_models()
		FreezeWatchScript.printer.line("Terrain client: feature warm: a later pass recorded %d new materials, %d model files" % [_pass_written, models])


# The model files drawn from this run go first in MODEL_LIST (the newest read first), then the older ones, at most MAX_MODELS. Returns how many are listed.
static func _record_models() -> int:
	var files: PackedStringArray = ModelFiles.read_files()
	files.reverse()   # the newest first: a later pass keeps the town the player walked to (the next join starts where the player left)

	for file in _model_list():
		if not files.has(file):
			files.append(file)

	files = files.slice(0, MAX_MODELS)
	var out: FileAccess = FileAccess.open(MODEL_LIST, FileAccess.WRITE)

	if out == null:
		return 0

	out.store_string(JSON.stringify(Array(files)))
	out.close()
	return files.size()


# The last joins' list, then the shipped one's files not in it (#2791 Lane A deb798a2: a first start after an import had no list, and the
# camp's log_bench was read on the main thread in a world frame, 16966 ms).
static func _model_list() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()

	for list in [MODEL_LIST, SHIPPED_DIR + "model_files.json"]:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(list)) if FileAccess.file_exists(list) else null

		if parsed is Array:
			for file in parsed:
				if not out.has(str(file)):
					out.append(str(file))

	return out


# [material, shape] pairs: shape is [format, primitive] of the ArrayMesh surface the material draws (_shape_of), or [] (replayed on the box).
static func _materials_of(node: Node) -> Array:
	var out: Array = []

	if node is VoxelLodTerrain:
		_add(out, (node as VoxelLodTerrain).material)
	elif node is WorldEnvironment and (node as WorldEnvironment).environment != null and (node as WorldEnvironment).environment.sky != null:
		_add(out, (node as WorldEnvironment).environment.sky.sky_material)
	elif node is GeometryInstance3D:
		var geometry: GeometryInstance3D = node as GeometryInstance3D
		var mesh: Mesh = null

		if node is MeshInstance3D:
			mesh = (node as MeshInstance3D).mesh
		elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null:
			mesh = (node as MultiMeshInstance3D).multimesh.mesh

		if mesh != null:
			for s in range(mesh.get_surface_count()):
				var shape: Array = _shape_of(mesh, s)
				var material: Material = geometry.material_override

				if material == null:
					material = (node as MeshInstance3D).get_active_material(s) if node is MeshInstance3D else mesh.surface_get_material(s)

				_add(out, material, shape)
				_add(out, geometry.material_overlay, shape)
		else:
			_add(out, geometry.material_override)
			_add(out, geometry.material_overlay)

		if node is GPUParticles3D:
			_add(out, (node as GPUParticles3D).process_material)

			for p in range((node as GPUParticles3D).draw_passes):
				_add_mesh(out, (node as GPUParticles3D).get_draw_pass_mesh(p))
		elif node is CPUParticles3D:
			_add_mesh(out, (node as CPUParticles3D).mesh)

	return out


# An ArrayMesh surface's vertex format and primitive, [] for other meshes and for skinned, blend-shape and 2D surfaces (drawn another way).
static func _shape_of(mesh: Mesh, surface: int) -> Array:
	if not (mesh is ArrayMesh) or (mesh as ArrayMesh).get_blend_shape_count() > 0:
		return []

	var format: int = (mesh as ArrayMesh).surface_get_format(surface)

	if (format & (Mesh.ARRAY_FORMAT_BONES | Mesh.ARRAY_FORMAT_WEIGHTS | Mesh.ARRAY_FLAG_USE_2D_VERTICES)) != 0 or (format & Mesh.ARRAY_FORMAT_VERTEX) == 0:
		return []

	return [format, int((mesh as ArrayMesh).surface_get_primitive_type(surface))]


static func _add_mesh(out: Array, mesh: Mesh) -> void:
	if mesh != null:
		for s in range(mesh.get_surface_count()):
			_add(out, mesh.surface_get_material(s), _shape_of(mesh, s))


static func _add(out: Array, material: Material, shape: Array = []) -> void:
	while material != null:
		out.append([material, shape])
		material = material.next_pass


# What decides the material's shader: a custom shader's code, or a built-in material's switches and which texture slots are filled.
static func _signature(material: Material) -> String:
	if material is ShaderMaterial:
		var shader: Shader = (material as ShaderMaterial).shader
		return "" if shader == null or shader.code == "" else "shader " + shader.code

	if not (material is BaseMaterial3D or material is ParticleProcessMaterial):
		return ""

	var parts: PackedStringArray = PackedStringArray([material.get_class()])

	for property in material.get_property_list():
		if (int(property["usage"]) & PROPERTY_USAGE_STORAGE) == 0 or str(property["name"]) == "next_pass":
			continue

		var value: Variant = material.get(property["name"])

		if typeof(value) == TYPE_BOOL or typeof(value) == TYPE_INT:
			parts.append("%s=%s" % [property["name"], str(value)])
		elif typeof(value) == TYPE_OBJECT:
			parts.append("%s=%s" % [property["name"], "set" if value != null else "-"])

	return ",".join(parts)


# A copy to save: textures become one shared 1x1 picture (a filled slot is what changes a built-in material's shader), no next pass. A
# custom shader is kept as its code only (a Shader in the file would be compiled once more on loading).
static func _stand_in(material: Material) -> Material:
	if material is ShaderMaterial:
		var bare: ShaderMaterial = ShaderMaterial.new()
		bare.set_meta("code", (material as ShaderMaterial).shader.code)
		return bare

	var copy: Material = material.duplicate()
	copy.next_pass = null
	var pixel: ImageTexture = ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))

	for property in copy.get_property_list():
		if (int(property["usage"]) & PROPERTY_USAGE_STORAGE) == 0:
			continue

		var value: Variant = copy.get(property["name"])

		if value is Texture2D:
			copy.set(property["name"], pixel)
		elif value is Texture or (value is Resource and not (value is Shader) and not (value is Curve) and not (value is Gradient)):
			copy.set(property["name"], null)

	return copy
