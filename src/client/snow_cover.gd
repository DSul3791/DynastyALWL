extends RefCounted

# Snow blanket on placed things (Dave 16 Dec 2026 play test, R-WORLD-SNOW: "it should accumulate making a snow blanket on everything").
# The ground already turns white by its own shader (ground_material.gd ground_snow). This puts the same lying snow on the things in the
# world root: buildings, roofs, stations, logs, rocks and items. One shared overlay material (GeometryInstance3D.material_overlay)
# whitens faces that look up, by the ground's snow memory (weather_sounds.gd ground_snow). It is put on only while snow lies and taken
# off when it has melted, so a dry world draws nothing extra. No physics, no new geometry: one extra draw of each covered mesh.
# Shelter: under a roof (canopy_map.gd roof_texture: a face lower than the highest roof's top less ROOF_SKIN_M) no snow lies; under a
# tree crown a quarter lies, as on the ground.
# Skipped: particles (flames, smoke), meshes that cast no shadow (glows, halos, blueprint ghosts), the torch layer (2), meshes drawn
# unshaded or glowing (fire coals, forge beds) and meshes that already have an overlay of their own (rock cracks: a rock's wear
# update sets its own overlay or none, so a worn rock loses its snow; small, left).

const ON_FROM := 0.02          # lying snow from which the cover goes on
const OFF_UNDER := 0.005       # and under which it comes off again
const ROOF_SKIN_M := 1.25      # a roof panel's middle is its cover top (Cover.structure_roof, height 0): a 45 degree panel's low edge is 1.0 m under it
const COVER_PER_FRAME := 400   # nodes looked at a frame when the snow starts: a big base is covered over a few frames, not in one
const UP_FROM := Vector2(0.2, 0.55)   # world normal y from which snow starts to lie, and fully (about 78 and 57 degrees from level). Was 0.45..0.8: Lane A at #2621 saw tent and lean-to faces stay brown

const SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

uniform float snow = 0.0;
uniform sampler2D canopy : filter_nearest, hint_default_black;
uniform sampler2D roof_top : filter_nearest, hint_default_black;
uniform vec3 canopy_box = vec3(0.0, 0.0, 128.0);
uniform float roof_bias = 10000.0;
uniform float roof_skin = 1.0;
uniform vec2 up_from = vec2(0.2, 0.55);

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

float speck(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = fract(sin(dot(i, vec2(127.1, 311.7))) * 43758.5453);
	float b = fract(sin(dot(i + vec2(1.0, 0.0), vec2(127.1, 311.7))) * 43758.5453);
	float c = fract(sin(dot(i + vec2(0.0, 1.0), vec2(127.1, 311.7))) * 43758.5453);
	float d = fract(sin(dot(i + vec2(1.0, 1.0), vec2(127.1, 311.7))) * 43758.5453);
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	float up = smoothstep(up_from.x, up_from.y, normalize(world_normal).y);
	vec2 cuv = (world_pos.xz - canopy_box.xy) / canopy_box.z;
	float shelter = 0.0;

	if (cuv.x >= 0.0 && cuv.y >= 0.0 && cuv.x < 1.0 && cuv.y < 1.0) {
		float top = texture(roof_top, cuv).r;

		if (top > 0.0) {
			shelter = world_pos.y < top - roof_bias - roof_skin ? 1.0 : 0.0;
		} else {
			shelter = 0.75 * texture(canopy, cuv).r;
		}
	}

	float lying = snow * up * (1.0 - shelter);
	// A broken edge as it builds up: thin snow lies first on some spots, not as an even veil.
	float patchy = speck(world_pos.xz * 2.3) * 0.6 + speck(world_pos.xz * 7.1) * 0.4;
	ALBEDO = vec3(0.92, 0.94, 0.97);
	ROUGHNESS = 0.9;
	SPECULAR = 0.3;
	ALPHA = clamp(smoothstep(0.0, 0.5, lying) * smoothstep(-0.2, 0.5, lying * 1.4 - patchy * 0.5), 0.0, 1.0);

	if (ALPHA <= 0.004) {
		discard;   // walls, undersides and sheltered faces: no lighting work
	}
}
"""

var material: ShaderMaterial
var on: bool = false
var covered: int = 0                   # meshes with the cover now (for checks)
var _root: Node
var _skip: Array = []                  # root children that are not placed things (terrain, flora, grass, sea, the player...)
var _lying_sent: float = -1.0
var _pending: Array = []               # nodes still to look at, COVER_PER_FRAME a frame


func _init() -> void:
	var shader: Shader = Shader.new()
	shader.code = SHADER
	material = ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("roof_skin", ROOF_SKIN_M)
	material.set_shader_parameter("up_from", UP_FROM)


# `root`: the client's world root, where the items view puts every placed thing. `skip`: its children that are not placed things.
func setup(root: Node, skip: Array) -> void:
	_root = root
	_skip = skip


# Once a frame from weather_look: the lying snow (0..1) and the canopy map (its roof and crown textures and box).
func update(lying: float, canopy) -> void:
	if _root == null:
		return

	if absf(lying - _lying_sent) > 0.005:
		_lying_sent = lying
		material.set_shader_parameter("snow", lying)

	if not on and lying >= ON_FROM:
		_switch(true)
	elif on and lying < OFF_UNDER:
		_switch(false)

	if on and not _pending.is_empty():
		_work(COVER_PER_FRAME)

	if on:
		material.set_shader_parameter("canopy", canopy.texture)
		material.set_shader_parameter("roof_top", canopy.roof_texture)
		material.set_shader_parameter("canopy_box", Vector3(canopy.origin.x, canopy.origin.y, canopy.METRES))
		material.set_shader_parameter("roof_bias", canopy.ROOF_BIAS_M)


func _switch(turn_on: bool) -> void:
	on = turn_on

	if turn_on:
		covered = 0
		_root.child_entered_tree.connect(_on_child)

		for child in _root.get_children():
			if not _skip.has(child):
				_pending.append(child)
	else:
		_pending.clear()

		if _root.child_entered_tree.is_connected(_on_child):
			_root.child_entered_tree.disconnect(_on_child)

		for child in _root.get_children():
			if not _skip.has(child):
				_uncover(child)

		covered = 0


func _on_child(child: Node) -> void:
	if not _skip.has(child):
		_pending.append(child)   # looked at in a later update: its own children may still be coming


# Whether a node takes the cover: a mesh that casts a shadow, not on the torch layer, with no overlay of its own.
static func takes_cover(node: Node) -> bool:
	if not (node is MeshInstance3D or node is MultiMeshInstance3D):
		return false

	var geometry: GeometryInstance3D = node as GeometryInstance3D
	if geometry.material_overlay != null or geometry.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF or (geometry.layers & 2) != 0:
		return false

	var surface: Material = geometry.material_override

	if surface == null:
		var mesh: Mesh = (node as MeshInstance3D).mesh if node is MeshInstance3D else ((node as MultiMeshInstance3D).multimesh.mesh if (node as MultiMeshInstance3D).multimesh != null else null)

		if node is MeshInstance3D:
			surface = (node as MeshInstance3D).get_active_material(0)
		elif mesh != null and mesh.get_surface_count() > 0:
			surface = mesh.surface_get_material(0)

	return not glows(surface)


# A material drawn unshaded or glowing: fire coals, forge beds, embers (building_look.gd). Snow never lies on them.
static func glows(surface: Material) -> bool:
	if surface is BaseMaterial3D:
		var base: BaseMaterial3D = surface as BaseMaterial3D
		return base.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED or base.emission_enabled

	if surface is ShaderMaterial and (surface as ShaderMaterial).shader != null:
		return (surface as ShaderMaterial).shader.code.contains("unshaded") or (surface as ShaderMaterial).shader.code.contains("EMISSION")

	return false


# Looks at up to `budget` nodes from the queue: covers the ones that take it, queues their children.
func _work(budget: int) -> void:
	while budget > 0 and not _pending.is_empty():
		budget -= 1
		var item: Variant = _pending.pop_back()   # untyped first: a node freed while queued cannot be assigned to a Node variable (Lane A log, 26 Dec)

		if not is_instance_valid(item):
			continue

		var node: Node = item

		if takes_cover(node):
			(node as GeometryInstance3D).material_overlay = material
			covered += 1

		_pending.append_array(node.get_children())


func _uncover(node: Node) -> void:
	if node is GeometryInstance3D and (node as GeometryInstance3D).material_overlay == material:
		(node as GeometryInstance3D).material_overlay = null

	for child in node.get_children():
		_uncover(child)
