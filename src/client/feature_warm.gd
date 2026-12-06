extends Node3D

# QA #48 EXP-48D. Godot recompiles the pipelines of every surface in the scene, hidden or not, in the frame where a renderer-wide feature
# is first used (render_forward_clustered.cpp _update_dirty_geometry_pipelines: SSAO's normal-roughness pass, TAA's motion vectors, lamp
# shadow cubemaps). In the join that was the first world frame: about 78 pipelines, 5 s warm and 12 s cold, with every world piece hidden
# (EXP-48C). So while the client waits for the welcome, before any world material exists, a tiny stand-in scene with the game's look is
# drawn for a few frames: the features are switched on while there is almost nothing to recompile. Each frame's pipelines are printed.

const FreezeWatchScript := preload("res://src/debug/freeze_watch.gd")
const LookSettings := preload("res://src/client/look_settings.gd")
const FRAMES := 4

var _frames: int = 0
var _last_msec: int = 0
var _seen: Array[int] = []


func setup(quality: int) -> void:
	name = "FeatureWarm"
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.fog_enabled = true
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
	LookSettings.apply(environment, sun, get_viewport() if is_inside_tree() else null, quality)
	var lamp: OmniLight3D = OmniLight3D.new()   # a kiln or fire's lamp with shadows (building_look.gd)
	lamp.shadow_enabled = true
	lamp.omni_range = 6.0
	lamp.position = Vector3(1.0, 2.0, -3.0)
	add_child(lamp)
	var box: MeshInstance3D = MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.material_override = StandardMaterial3D.new()
	box.position = Vector3(0.0, 0.0, -4.0)
	add_child(box)
	var floor_piece: MeshInstance3D = MeshInstance3D.new()
	floor_piece.mesh = PlaneMesh.new()
	floor_piece.mesh.size = Vector2(8.0, 8.0)
	floor_piece.material_override = box.material_override
	floor_piece.position = Vector3(0.0, -0.5, -4.0)
	add_child(floor_piece)
	var camera: Camera3D = Camera3D.new()
	camera.environment = environment
	add_child(camera)
	camera.current = true
	_last_msec = Time.get_ticks_msec()
	_counts()


func _process(_delta: float) -> void:
	_frames += 1
	var now: int = Time.get_ticks_msec()
	FreezeWatchScript.printer.line("Terrain client: feature warm frame %d took %d ms, pipelines built: %s" % [_frames, now - _last_msec, _counts()])
	_last_msec = now

	if _frames >= FRAMES:
		set_process(false)
		queue_free()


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
