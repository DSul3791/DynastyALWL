extends Node3D

# QA #48. Two warm-ups while the client waits for the welcome, behind the Joining window.
# 1. EXP-48D: Godot recompiles the pipelines of every surface in the scene, hidden or not, in the frame where a renderer-wide feature is
#    first used (render_forward_clustered.cpp _update_dirty_geometry_pipelines: SSAO's normal-roughness pass, TAA's motion vectors, lamp
#    shadow cubemaps). A tiny stand-in scene with the game's look is drawn first, so the switch happens while almost no surface exists
#    (Lane A: the first world frame went from 4.9 to 0.9 s warm, 11.8 to 2.3 s cold).
# 2. EXP-48E: the shaders then moved into the welcome where each material is made (cold: the wind cue 3.7 s). The materials of the last
#    join are recorded (user://shader_warm/, textures replaced by a 1x1 stand-in, which keeps the shader the same) and drawn on the stand-in
#    one a frame before the welcome: a custom shader's compile lands in Godot's disk shader cache, and a standard or particle material's
#    shader is the very one the welcome's same-featured materials share (BaseMaterial3D's shader map), kept alive here until the first
#    world draw is done. Each frame's time and pipelines are printed.

const FreezeWatchScript := preload("res://src/debug/freeze_watch.gd")
const LookSettings := preload("res://src/client/look_settings.gd")
const ShaderPool := preload("res://src/client/shader_pool.gd")
const SkyClouds := preload("res://src/client/sky_clouds.gd")
const WindCueScript := preload("res://src/client/wind_cue.gd")
const DIR := "user://shader_warm/"
const SHIPPED_DIR := "res://assets/shader_warm/"   # a starting list made from a recorded join, so a first start replays too
const MAX_FILES := 600

var _frames: int = 0
var _last_msec: int = 0
var _seen: Array[int] = []
var _files: PackedStringArray = PackedStringArray()
var _next_file: int = 0
var _kept: Array = []                  # the replayed materials, alive until the first world draw is done
var _stopped: bool = false
var _box: MeshInstance3D
var _particles: GPUParticles3D
var _environment: Environment
var _target: Environment               # the game's look; the stand-in's environment takes its features one a frame
var _sun: DirectionalLight3D
var _lamp: OmniLight3D
var _quality: int = 0
var _feature_steps: Array[String] = ["sun shadows", "lamp shadows", "ssao", "glow", "taa", "look", "sky", "wind cue"]
var _last_what: String = "the first 3D frame"
var _features_drawn: bool = false      # every feature step is on and has been drawn once (features_on)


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
	FreezeWatchScript.printer.line("Terrain client: feature warm: %d recorded materials to draw" % _files.size())
	_last_msec = Time.get_ticks_msec()
	_counts()


# True once every renderer feature (shadows, SSAO, glow, TAA, the look, the sky, the wind cue) is on and drawn, or the warm has stopped.
func features_on() -> bool:
	return _features_drawn or _stopped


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
	FreezeWatchScript.printer.line("Terrain client: feature warm frame %d took %d ms after %s, pipelines built: %s" % [_frames, now - _last_msec, _last_what, _counts()])
	_last_msec = now

	if not _feature_steps.is_empty():
		_last_what = _feature_steps.pop_front()
		_switch_on(_last_what)
		return

	_features_drawn = true   # the last step's frame is drawn: the welcome may come (terrain_client _connect_after_warm)

	if _next_file >= _files.size():
		FreezeWatchScript.printer.line("Terrain client: feature warm: all %d recorded materials drawn" % _files.size())
		_stopped = true
		set_process(false)
		visible = false
		return

	var path: String = _files[_next_file]
	_next_file += 1
	var material: Material = load(path) as Material
	_last_what = path.get_file()

	if is_instance_valid(_particles):
		_particles.queue_free()   # a new one for each process material: one changed under a running system lost its uniform set (Lane A 48E)
		_particles = null

	if material == null:
		_last_what += " (unreadable)"
		return

	var mode: int = Shader.MODE_SPATIAL

	if material is ShaderMaterial:
		var code: String = str(material.get_meta("code", ""))

		if code == "":
			_last_what += " (no shader)"
			return

		(material as ShaderMaterial).shader = ShaderPool.shared(code)   # the same Shader the game's own material gets
		mode = (material as ShaderMaterial).shader.get_mode()
	elif material is ParticleProcessMaterial:
		mode = Shader.MODE_PARTICLES

	_kept.append(material)
	_last_what += " (%s, mode %d)" % [material.get_class(), mode]

	if mode == Shader.MODE_PARTICLES:
		_particles = GPUParticles3D.new()
		_particles.amount = 1
		_particles.draw_pass_1 = BoxMesh.new()
		_particles.position = Vector3(-1.0, 0.0, -4.0)
		_particles.process_material = material
		add_child(_particles)
	elif mode == Shader.MODE_SPATIAL:
		_box.material_override = material
	else:
		_last_what += " not drawn"   # sky, fog and 2D shaders: compiled where the game draws them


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

	var found: Dictionary = {}   # file name -> material
	var signed: Dictionary = {}  # material instance id -> true
	var stack: Array[Node] = [root]
	var look_warm: Node = root.get_tree().root.get_node_or_null("LookWarm")

	if look_warm != null:
		stack.append(look_warm)

	while not stack.is_empty():
		var node: Node = stack.pop_back()

		for child in node.get_children():
			stack.append(child)

		for material in _materials_of(node):
			if signed.has(material.get_instance_id()):
				continue   # most pieces share a few materials: each is signed once

			signed[material.get_instance_id()] = true
			var key: String = _signature(material)

			if key != "":
				found["%s.tres" % key.md5_text()] = material

	var written: int = 0

	for file in found:
		if have.has(file) or have.size() + written >= MAX_FILES:
			continue

		var copy: Material = _stand_in(found[file])

		if copy != null and ResourceSaver.save(copy, DIR + file) == OK:
			written += 1

	FreezeWatchScript.printer.line("Terrain client: feature warm: recorded %d new materials (%d seen, %d on file before) in %d ms" % [written, found.size(), have.size(), Time.get_ticks_msec() - t0])
	return written


static func _materials_of(node: Node) -> Array:
	var out: Array = []

	if node is VoxelLodTerrain:
		_add(out, (node as VoxelLodTerrain).material)
	elif node is WorldEnvironment and (node as WorldEnvironment).environment != null and (node as WorldEnvironment).environment.sky != null:
		_add(out, (node as WorldEnvironment).environment.sky.sky_material)
	elif node is GeometryInstance3D:
		var geometry: GeometryInstance3D = node as GeometryInstance3D
		_add(out, geometry.material_override)
		_add(out, geometry.material_overlay)

		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			for s in range((node as MeshInstance3D).mesh.get_surface_count()):
				_add(out, (node as MeshInstance3D).get_active_material(s))
		elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null:
			_add_mesh(out, (node as MultiMeshInstance3D).multimesh.mesh)
		elif node is GPUParticles3D:
			_add(out, (node as GPUParticles3D).process_material)

			for p in range((node as GPUParticles3D).draw_passes):
				_add_mesh(out, (node as GPUParticles3D).get_draw_pass_mesh(p))
		elif node is CPUParticles3D:
			_add_mesh(out, (node as CPUParticles3D).mesh)

	return out


static func _add_mesh(out: Array, mesh: Mesh) -> void:
	if mesh != null:
		for s in range(mesh.get_surface_count()):
			_add(out, mesh.surface_get_material(s))


static func _add(out: Array, material: Material) -> void:
	while material != null:
		out.append(material)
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
