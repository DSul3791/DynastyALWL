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
const FEATURE_FRAMES := 4
const DIR := "user://shader_warm/"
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
var _last_what: String = "features"


func setup(quality: int) -> void:
	name = "FeatureWarm"
	_environment = Environment.new()
	_environment.background_mode = Environment.BG_COLOR
	_environment.background_color = Color.BLACK
	_environment.fog_enabled = true
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
	LookSettings.apply(_environment, sun, get_viewport() if is_inside_tree() else null, quality)
	var lamp: OmniLight3D = OmniLight3D.new()   # a kiln or fire's lamp with shadows (building_look.gd)
	lamp.shadow_enabled = true
	lamp.omni_range = 6.0
	lamp.position = Vector3(1.0, 2.0, -3.0)
	add_child(lamp)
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
	_particles = GPUParticles3D.new()
	_particles.amount = 1
	_particles.draw_pass_1 = BoxMesh.new()
	_particles.position = Vector3(-1.0, 0.0, -4.0)
	_particles.emitting = false
	add_child(_particles)
	var camera: Camera3D = Camera3D.new()
	camera.environment = _environment
	add_child(camera)
	camera.current = true
	_files = _list()
	FreezeWatchScript.printer.line("Terrain client: feature warm: %d recorded materials to draw" % _files.size())
	_last_msec = Time.get_ticks_msec()
	_counts()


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

	if _frames < FEATURE_FRAMES:
		return

	if _next_file >= _files.size():
		FreezeWatchScript.printer.line("Terrain client: feature warm: all %d recorded materials drawn" % _files.size())
		_stopped = true
		set_process(false)
		visible = false
		return

	var path: String = DIR + _files[_next_file]
	_next_file += 1
	var material: Material = load(path) as Material
	_last_what = _files[_next_file - 1]

	if material == null:
		_last_what += " (unreadable)"
		return

	_kept.append(material)

	if material is ParticleProcessMaterial or (material is ShaderMaterial and (material as ShaderMaterial).shader != null and (material as ShaderMaterial).shader.get_mode() == Shader.MODE_PARTICLES):
		_particles.process_material = material
		_particles.emitting = true
	elif material is ShaderMaterial and (material as ShaderMaterial).shader != null and (material as ShaderMaterial).shader.get_mode() == Shader.MODE_SKY:
		var sky: Sky = Sky.new()
		sky.sky_material = material
		_environment.sky = sky
		_environment.background_mode = Environment.BG_SKY
	elif material is ShaderMaterial and (material as ShaderMaterial).shader != null and (material as ShaderMaterial).shader.get_mode() != Shader.MODE_SPATIAL:
		_last_what += " (not drawn: %d)" % (material as ShaderMaterial).shader.get_mode()
	else:
		_box.material_override = material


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


static func _list() -> PackedStringArray:
	var names: PackedStringArray = PackedStringArray()

	for file in DirAccess.get_files_at(DIR):
		if file.ends_with(".res"):
			names.append(file)

	names.sort()
	return names


# Records every material the world under `root` draws with (and the looks made ahead in LookWarm), one file per distinct shader, for the
# next start's warm-up. Returns how many new files were written.
static func record(root: Node) -> int:
	if DisplayServer.get_name() == "headless" or root == null or not root.is_inside_tree():
		return 0

	var t0: int = Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(DIR)
	var have: Dictionary = {}

	for file in _list():
		have[file] = true

	var found: Dictionary = {}   # file name -> material
	var stack: Array[Node] = [root]
	var look_warm: Node = root.get_tree().root.get_node_or_null("LookWarm")

	if look_warm != null:
		stack.append(look_warm)

	while not stack.is_empty():
		var node: Node = stack.pop_back()

		for child in node.get_children():
			stack.append(child)

		for material in _materials_of(node):
			var key: String = _signature(material)

			if key != "":
				found["%s.res" % key.md5_text()] = material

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


# A copy to save: textures become one shared 1x1 picture (a filled slot is what changes a built-in material's shader), no next pass.
static func _stand_in(material: Material) -> Material:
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
