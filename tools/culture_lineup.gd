extends SceneTree

# One picture of every culture body (body_models.gd rows with a "painted_skin", Dave 6 Dec 2026, R-CHAR-STYLES) standing in a row, each in its culture's skin
# (Dave's painted skin for Hollvar humans, the first preset for the others), wearing the hair styles in turn (hair_models.gd, the new ones first), holding one
# game clip. For checking by eye that the grey is tinted, the undergarments and eyes are not, the hair sits on each head, and the borrowed clips stand each body
# on the ground. No world, no server. Needs a real renderer (a window on the PC).
#   godot --path . --script res://tools/culture_lineup.gd -- --out=C:/DynastyLane/logs/<job>/lineup.png [--clip=idle] [--t=0.4] [--yaw=180]
# yaw 180 looks at their fronts, 0 at their backs. Grid lines on the ground are 0.5 m apart; the bodies stand 1 m apart.

const DynastyBodyScript := preload("res://src/client/character/dynasty_body.gd")
const BodyModels := preload("res://src/client/character/body_models.gd")
const HairModels := preload("res://src/client/character/hair_models.gd")
const Cultures := preload("res://src/client/character/cultures.gd")
const Generator := preload("res://src/client/character/body_generator.gd")
const ShapesScript := preload("res://src/client/character/dynasty_shapes.gd")

const NEW_HAIR := ["short_mohawk", "long_mohawk", "long_loose", "single_braid", "top_knot", "undercut"]

var clip: String = "idle"
var out: String = "user://culture_lineup.png"
var at_s: float = 0.4
var yaw_deg: float = 180.0
var bodies: Array = []
var frames: int = 0


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--clip="):
			clip = a.trim_prefix("--clip=")
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--t="):
			at_s = float(a.trim_prefix("--t="))
		elif a.begins_with("--yaw="):
			yaw_deg = float(a.trim_prefix("--yaw="))

	root.size = Vector2i(3600, 1000)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.62, 0.74, 0.86)
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.6)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(32, 4)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.36, 0.45, 0.28)
	ground.material_override = mat
	root.add_child(ground)

	for k in range(-4, 5):
		var line := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(32.0, 0.004, 0.01)
		line.mesh = box
		line.position = Vector3(0.0, 0.002, k * 0.5)
		root.add_child(line)

	var ids: Array = BodyModels.ids().filter(func(id: Variant) -> bool: return BodyModels.grey_skin(str(id)))
	var styles: Array = NEW_HAIR + HairModels.STYLES.keys().filter(func(s: Variant) -> bool: return not NEW_HAIR.has(s))

	for i in range(ids.size()):
		var id: String = str(ids[i])
		var culture: String = BodyModels.culture(id)
		var g: Dictionary = Generator.make_genome("average", DynastyBodyScript.DEFAULT_SKIN if culture == Cultures.DEFAULT else Cultures.skins(culture)[0])
		g["hair_model"] = str(styles[i % styles.size()])
		var body: Node3D = DynastyBodyScript.new(id)
		body.position = Vector3((float(i) - 0.5 * float(ids.size() - 1)) * 1.0, 0.0, 0.0)
		body.rotation_degrees.y = yaw_deg      # the body faces -Z (body_pose_shot.gd: yaw 180 looks at the front); the camera stands at +Z
		root.add_child(body)
		body.set_proportions(g)
		bodies.append(body)
		print("%s (%s): skin %s, hair %s, model %s" % [id, Cultures.label(culture), g["skin"], g["hair_model"], body.get("model")])

	var cam := Camera3D.new()
	cam.fov = 40.0
	root.add_child(cam)
	# Far enough back for the whole row (28 bodies by 11 Dec 2026), each 1 m apart, plus 1 m each side.
	var half_w: float = atan(tan(deg_to_rad(cam.fov * 0.5)) * float(root.size.x) / float(root.size.y))
	var back: float = maxf(7.5, (0.5 * float(ids.size()) + 1.0) / tan(half_w))
	cam.look_at_from_position(Vector3(0.0, 1.1, back), Vector3(0.0, 0.9, 0.0))
	cam.current = true


func _process(_delta: float) -> bool:
	frames += 1

	if frames == 2:
		ShapesScript.wait()      # the shaped meshes (and the hair fitted to them) before the still

	if frames == 4:
		for body in bodies:
			body.play(clip, 1.0, 0.0)
			body.animation_player.seek(at_s, true)
			body.animation_player.pause()

	if frames == 14:
		root.get_texture().get_image().save_png(out)
		print("saved ", out)
		return true

	return false
