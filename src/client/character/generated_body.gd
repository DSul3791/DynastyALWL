extends Node3D

# A drop-in stand-in for the old RagdollBody (src/client/ragdoll_body.gd) built from the generated body of body_generator.gd (Sonny, plan 8 of
# CHARACTER_DESIGN_VISION.md Part 8). It offers the methods and properties the game uses on the player body: skeleton, body_mesh, animation_player, hand_mount_r,
# hand_mount_l, head_mount, play, current, is_one_shot_playing, dress, set_shoulder_log. The clips are the old rig clips, converted by clip_converter.gd.
# NOT used by the game unless the client is started with --generated-body (see terrain_client.gd `_make_avatar`); off by default and untested in the running game.
# Known gaps: worn clothing pieces (worn_look.gd addresses the old bone names) are not hung on this body; the first-person arms model is still the old one.

const Generator := preload("res://src/client/character/body_generator.gd")
const Converter := preload("res://src/client/character/clip_converter.gd")
const React := preload("res://src/client/character/motion_react.gd")
const Extra := preload("res://src/client/character/motion_extra.gd")
const RagdollScript := preload("res://src/client/ragdoll_body.gd")

const SHADER := """
shader_type spatial;
uniform vec3 skin_color : source_color = vec3(0.78, 0.62, 0.5);
uniform vec3 hair_color : source_color = vec3(0.25, 0.16, 0.09);
uniform vec3 lips_color : source_color = vec3(0.7, 0.4, 0.38);
uniform vec3 tunic_color : source_color = vec3(0.4, 0.34, 0.28);
uniform vec3 trouser_color : source_color = vec3(0.25, 0.22, 0.2);
uniform vec3 boot_color : source_color = vec3(0.14, 0.11, 0.09);
uniform float hem_dark = 0.7;         // colour factor at the very edge of a piece of cloth (1.0 turns the band off)
uniform float show_cloth = 1.0;      // 0: the tunic, trousers and boots regions show skin (a bare body, for fittings and the creator)
varying vec3 lp;
float h3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}
float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h3(i), h3(i + vec3(1.0, 0.0, 0.0)), f.x), mix(h3(i + vec3(0.0, 1.0, 0.0)), h3(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(h3(i + vec3(0.0, 0.0, 1.0)), h3(i + vec3(1.0, 0.0, 1.0)), f.x), mix(h3(i + vec3(0.0, 1.0, 1.0)), h3(i + vec3(1.0, 1.0, 1.0)), f.x), f.y), f.z);
}
void vertex() {
	lp = VERTEX;      // model-space metres after skinning: the grain is finer than a joint bends, so it barely drifts as the limbs move
}
void fragment() {
	// Materials are blended by weight: COLOR.rgb = hair, lips, tunic; UV = trousers, boots; skin is the rest. A vertex is one material, so a triangle on the edge between
	// two materials shows only those two (the id in alpha used to flash hair, lips or tunic colours on skin/boot and skin/trouser edges).
	float w_tunic = COLOR.b;
	float w_trousers = UV.x;
	float w_boots = UV.y;
	if (show_cloth < 0.5) { w_tunic = 0.0; w_trousers = 0.0; w_boots = 0.0; }
	float w_skin = clamp(1.0 - COLOR.r - COLOR.g - w_tunic - w_trousers - w_boots, 0.0, 1.0);
	float w_cloth = w_tunic + w_trousers;
	// UV2.x says how far inside its cloth the surface is: darker at hems, cuffs and collars
	float edge = mix(hem_dark, 1.0, smoothstep(0.0, 1.0, clamp(UV2.x, 0.0, 1.0)));
	// Surface detail by material (Kathreen, 3 Nov 2026; Art_Direction.md: real skin and cloth, nothing plastic): skin a faint warm mottle, hair strands running down
	// the head, cloth a woven nap, boots a hide grain. All in metres, so a child and a grown man share one grain size.
	float mottle = 0.93 + 0.14 * vnoise(lp * 38.0);
	float strands = 0.8 + 0.35 * vnoise(lp * vec3(600.0, 60.0, 600.0));
	float weave = 0.88 + 0.2 * (0.5 + 0.5 * sin(lp.x * 900.0 + 3.0 * vnoise(lp * 80.0)) * sin(lp.y * 900.0));
	float grain = 0.9 + 0.18 * vnoise(lp * 140.0);
	vec3 c = skin_color * mottle * w_skin + hair_color * strands * COLOR.r + lips_color * COLOR.g
		+ (tunic_color * w_tunic * weave + trouser_color * w_trousers * weave + boot_color * w_boots * grain) * edge;
	ALBEDO = c;
	// Skin and lips carry a soft sheen, hair a little more, cloth none, boots a worn leather shine.
	ROUGHNESS = w_skin * 0.62 + COLOR.r * 0.55 + COLOR.g * 0.42 + w_cloth * 0.96 + w_boots * 0.72;
	SPECULAR = w_skin * 0.35 + COLOR.r * 0.4 + COLOR.g * 0.45 + w_cloth * 0.08 + w_boots * 0.3;
	// Light through thin skin (ears, fingers, the edge of the face against the sun) glows warm.
	BACKLIGHT = (w_skin + COLOR.g) * skin_color * vec3(0.32, 0.14, 0.1);
}
"""

static var _shader: Shader
static var _library: AnimationLibrary       # the converted clips, built once and shared by every generated body

var arms_only: bool = false
var skeleton: Skeleton3D
var body_mesh: MeshInstance3D
var animation_player: AnimationPlayer
var hand_mount_r: Marker3D
var hand_mount_l: Marker3D
var head_mount: Marker3D
var genome: Dictionary = {}
var face: Node3D
var _material: ShaderMaterial
var _log: MeshInstance3D
var _log_two: MeshInstance3D   # the second log, beside it
var _near_mesh: ArrayMesh
var _far_mesh: ArrayMesh
var _far: bool = false
var _voxel: float = 0.04
var _fingers: bool = true
var _use_cache: bool = false


func _init(genome_in: Dictionary = {}, voxel: float = 0.04, fingers: bool = true, use_cache: bool = false) -> void:
	name = "GeneratedBody"
	genome = genome_in if not genome_in.is_empty() else Generator.make_genome("average")
	_voxel = voxel
	_fingers = fingers
	_use_cache = use_cache
	var made: Dictionary = Generator.make_node(genome, voxel, fingers, use_cache)
	var rig: Node3D = made["node"]
	skeleton = made["skeleton"]
	rig.remove_child(skeleton)
	rig.free()
	add_child(skeleton)
	body_mesh = skeleton.get_node("Body") as MeshInstance3D
	body_mesh.layers |= 1 << 19   # no ground decals on the body (piece_look.gd NO_DECAL_LAYER)
	face = skeleton.get_node("Face")
	set_meta("worn_fit", Generator.worn_fit(genome))
	set_meta("worn_measures", Generator.measures(genome))
	set_meta("worn_skip_builders", ["tunic", "trousers"])     # drawn by the body mesh itself (set_clothed, dress); a separate tunic or trousers piece would double the cloth
	_build_material()
	_build_mounts()
	_build_animations()


func _build_material() -> void:
	if _shader == null:
		_shader = preload("res://src/client/shader_pool.gd").shared(SHADER)

	_material = ShaderMaterial.new()
	_material.shader = _shader
	body_mesh.material_override = _material
	dress(genome["skin"], genome["tunic"], genome["trousers"], genome["boots"])
	_material.set_shader_parameter("hair_color", genome["hair"])
	_material.set_shader_parameter("lips_color", genome["lips"])


func _mount(bone: String, mount_name: String, offset: Vector3, axes: Basis) -> Marker3D:
	var attachment: BoneAttachment3D = BoneAttachment3D.new()
	attachment.name = "Attach_" + mount_name
	skeleton.add_child(attachment)
	attachment.bone_name = bone
	var marker: Marker3D = Marker3D.new()
	marker.name = mount_name
	marker.transform = Transform3D(axes, offset)
	attachment.add_child(marker)
	return marker


# A held tool origin is the grip, 7 cm below the wrist; its -Z points out along the fingers (the same as the old body, assets/character/README.md).
func _build_mounts() -> void:
	var grip: Basis = Basis(Vector3.RIGHT, -PI * 0.5)
	var hk: float = Generator.m(float(genome["hands"]), 0.8, 1.5)
	hand_mount_r = _mount("RightHand", "HandMount_R", Vector3(0.0, -0.07 * hk, 0.0), grip)
	hand_mount_l = _mount("LeftHand", "HandMount_L", Vector3(0.0, -0.07 * hk, 0.0), grip)
	var hs: float = Generator.m(float(genome["head"]), 0.85, 1.4)
	head_mount = _mount("Head", "HeadMount", Vector3(0.0, 0.14 * hs, 0.0), Basis.IDENTITY)


# The old clips (idle walk jog run crouch sit lie swing swing_fp jab throw use carry_idle carry_walk) converted to the generated skeleton. They come from a
# temporary old body, which is freed again. The hips position is in units of hips height; motion_scale turns it back into metres.
func _build_animations() -> void:
	if _library == null:
		var old: Node3D = RagdollScript.new()
		_library = Converter.convert_library(old.animation_player)
		old.free()
		var extra: AnimationLibrary = Extra.library(skeleton)      # plan 19: jump, fall, land, crouch_walk, walk_back, strafe_left, strafe_right

		var react: AnimationLibrary = React.library(skeleton)      # plan 21: panic_run, panic_clutch, startle, glance

		for lib in [extra, react]:
			for clip_name in (lib as AnimationLibrary).get_animation_list():
				_library.add_animation(clip_name, (lib as AnimationLibrary).get_animation(clip_name))


	skeleton.motion_scale = skeleton.get_bone_rest(skeleton.find_bone("Hips")).origin.y
	animation_player = AnimationPlayer.new()
	animation_player.name = "AnimationPlayer"
	add_child(animation_player)
	animation_player.add_animation_library("", _library)
	animation_player.play("idle")


# The animation to show; one-shot animations (swing jab throw use) run once and hold their last frame, which is the rest pose.
func play(animation: String, speed: float = 1.0, blend: float = 0.15) -> void:
	if animation_player != null and animation_player.has_animation(animation):
		animation_player.play(animation, blend, speed)


# A reaction (plan 21): "panic" runs away flailing for `seconds` (the driver holds the clip meanwhile), "clutch", "startle" and "glance" play once. `reaction_started`
# is the hook the slow-motion replay of Part 5.8 would listen to.
signal reaction_started(kind: String)


func react(kind: String, seconds: float = 3.0) -> void:
	reaction_started.emit(kind)

	if kind == "panic":
		set_meta("panic_t", seconds)
	elif kind == "clutch":
		play("panic_clutch", 1.0, 0.1)
	elif kind == "startle" or kind == "glance":
		play(kind, 1.0, 0.1)


func current() -> String:
	return String(animation_player.current_animation) if animation_player != null else ""


func is_one_shot_playing() -> bool:
	return animation_player != null and animation_player.is_playing() and animation_player.get_animation(animation_player.current_animation).loop_mode == Animation.LOOP_NONE


# The far level of detail (Plan 18): a coarser mesh of the same body (7 cm grid, no fingers, shared between bodies of the same genome when the body uses the cache)
# and no eyes or brows. The bones, skin and animation are the same, so switching costs one mesh swap; the far mesh is made the first time it is wanted.
func set_far(on: bool) -> void:
	if on == _far:
		return

	_far = on
	face.visible = not on

	if on:
		if _near_mesh == null:
			_near_mesh = body_mesh.mesh as ArrayMesh

		if _far_mesh == null:
			_far_mesh = Generator.mesh_for(genome, Generator.lod_voxel(2), false, _use_cache)["mesh"]

		body_mesh.mesh = _far_mesh
	elif _near_mesh != null:
		body_mesh.mesh = _near_mesh


func is_far() -> bool:
	return _far


# Shows or hides the clothes baked into the body (tunic, trousers, boots): false gives a bare body in skin colour.
func set_clothed(on: bool) -> void:
	_material.set_shader_parameter("show_cloth", 1.0 if on else 0.0)


# Paints the body: skin, coat (the tunic), trousers and shoes (boots), one shader material, as the dress method of the old body.
func dress(skin_color: Color, coat: Color, trousers: Color, shoes: Color = Color(0.14, 0.11, 0.09)) -> void:
	_material.set_shader_parameter("skin_color", skin_color)
	_material.set_shader_parameter("tunic_color", coat)
	_material.set_shader_parameter("trouser_color", trousers)
	_material.set_shader_parameter("boot_color", shoes)


# A large log across the right shoulder: shown or hidden, `length` and `radius` in metres. `second`: the colour of a second log carried beside it
# (TREE_WOOD_TOOLS_DESIGN.md s1.2, two logs at most), null for one.
func set_shoulder_log(length: float, radius: float, color: Color = Color(0.32, 0.23, 0.15), second: Variant = null) -> void:
	if length <= 0.0:
		if _log != null:
			_log.visible = false

		if _log_two != null:
			_log_two.visible = false

		return

	if _log == null:
		var attachment: BoneAttachment3D = BoneAttachment3D.new()
		attachment.name = "Attach_ShoulderLog"
		skeleton.add_child(attachment)
		attachment.bone_name = "Chest"
		_log = MeshInstance3D.new()
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.albedo_color = color
		_log.material_override = material
		attachment.add_child(_log)

	(_log.material_override as StandardMaterial3D).albedo_color = color
	var cyl: CylinderMesh = _log.mesh as CylinderMesh if _log.mesh != null else CylinderMesh.new()
	cyl.top_radius = radius * 0.8
	cyl.bottom_radius = radius
	cyl.height = length
	cyl.radial_segments = 12
	_log.mesh = cyl
	_log.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	_log.position = Vector3(0.18, 0.2, 0.15)
	_log.visible = true

	if not (second is Color):
		if _log_two != null:
			_log_two.visible = false

		return

	if _log_two == null:
		_log_two = MeshInstance3D.new()
		_log_two.material_override = StandardMaterial3D.new()
		_log.get_parent().add_child(_log_two)

	(_log_two.material_override as StandardMaterial3D).albedo_color = second
	_log_two.mesh = _log.mesh
	_log_two.rotation = _log.rotation
	_log_two.position = _log.position + Vector3(radius * 2.1, -radius * 0.4, 0.0)   # side by side, out over the arm
	_log_two.visible = true
