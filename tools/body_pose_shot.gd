extends SceneTree

# A still of the Dynasty body holding one clip, offline (no world, no server): for checking poses like the ground sit (BUG-020) without the PC.
# Needs a real renderer: in the cloud, Xvfb plus software Vulkan (project memory "cloud-rendering").
#   godot --path . --rendering-driver vulkan --script res://tools/body_pose_shot.gd -- --clip=sit --out=/tmp/sit.png [--yaw=90] [--t=0.5] [--worn=hide_tunic,gambeson,hide_gloves]
# --worn= dresses him in those worn items (data/items/worn.json ids, worn_look.gd), as another player sees them (QA #15, 25 Nov 2026: the chop's sleeves).
# --move=x,z gives him a velocity in his own frame (m/s, x right, z back: --move=3.2,0 walks right), so his legs turn toward it as in the game (dynasty_leg_turn.gd,
# foot slide 26 Nov 2026); --hold=<item id> puts that item in his hand as another player sees it (player_view.gd hold_in).
# --fist=ball draws the old ball fist round a held grip instead of his own hand closed on it (dynasty_grip.gd, BugsList 177: before and after pictures).
# --turn=deg turns him on the spot after the pose (+ to his left): under 40 degrees the feet stay planted, more and they step round (the still, 7 frames
# later, catches the step at whatever point it has reached).
# --log puts a 3 m log on his right shoulder, his right hand holding it (QA #143); use --clip=carry_idle or carry_walk.
# --ghost draws him as a ruin's ghost (npc_view.gd ghost_look: pale, see-through, its own faint light) against a night sky (RUIN_GHOSTS.md).
# --dist=m and --look-y=m move the camera back and aim it higher (defaults 1.8 and 0.4; --dist=3.4 --look-y=0.9 frames a whole standing body).
# --model=<id> draws that body model (body_models.gd: body_1 Body A, body_2 Body B, body_3 Body C) with no sliders.
# --npc=<id> draws that NPC's own body instead (npc_view.gd make_rig: data/npcs/npcs.json body, hair and sliders; Edda is Body B, 1 Dec 2026); dress her with --worn= (outfits.json).
# yaw 180 looks at his front, 0 at his back, 90 at his side. Grid lines on the ground are 0.5 m apart.

const WornShellScript := preload("res://src/client/worn_shell.gd")
const ShapesScript := preload("res://src/client/character/dynasty_shapes.gd")
const DynastyBodyScript := preload("res://src/client/character/dynasty_body.gd")
const WornLookScript := preload("res://src/client/worn_look.gd")
const AvatarDriverScript := preload("res://src/client/character/avatar_driver.gd")
const PlayerViewScript := preload("res://src/client/player_view.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const GripScript := preload("res://src/client/character/dynasty_grip.gd")
const NpcViewScript := preload("res://src/client/npc_view.gd")

var clip: String = "sit"
var out: String = "user://pose.png"
var yaw_deg: float = 90.0
var at_s: float = 0.5
var frames: int = 0
var dist: float = 1.8
var body: Node3D
var worn: Array = []
var ghost: bool = false
var move: Vector2 = Vector2.ZERO
var hold: String = ""
var shoulder_log: bool = false   # --log: a 3 m log on the right shoulder, the right hand on it (dynasty_log_arm.gd, QA #143)
var held: Array = []        # [model, kind] from hold_in
var turn_deg: float = 0.0
var npc: String = ""
var model: String = "body_1"
var look_y: float = 0.4


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--clip="):
			clip = a.trim_prefix("--clip=")
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--yaw="):
			yaw_deg = float(a.trim_prefix("--yaw="))
		elif a.begins_with("--t="):
			at_s = float(a.trim_prefix("--t="))
		elif a.begins_with("--worn="):
			worn = Array(a.trim_prefix("--worn=").split(",", false))
		elif a.begins_with("--move="):
			var xz: PackedFloat64Array = a.trim_prefix("--move=").split_floats(",", false)
			move = Vector2(xz[0], xz[1]) if xz.size() == 2 else Vector2.ZERO
		elif a.begins_with("--hold="):
			hold = a.trim_prefix("--hold=")
		elif a == "--log":
			shoulder_log = true
		elif a.begins_with("--turn="):
			turn_deg = float(a.trim_prefix("--turn="))
		elif a.begins_with("--dist="):
			dist = float(a.trim_prefix("--dist="))
		elif a.begins_with("--look-y="):
			look_y = float(a.trim_prefix("--look-y="))
		elif a.begins_with("--model="):
			model = a.trim_prefix("--model=")
		elif a.begins_with("--npc="):
			npc = a.trim_prefix("--npc=")
		elif a == "--ghost":
			ghost = true
		elif a == "--fist=ball":
			GripScript.closes = false   # the old ball fist round the grip, for a before picture (BugsList 177)

	root.size = Vector2i(900, 900)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.04, 0.05, 0.09) if ghost else Color(0.62, 0.74, 0.86)
	env.environment.ambient_light_color = Color(0.12, 0.13, 0.18) if ghost else Color(0.6, 0.6, 0.6)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	sun.light_energy = 0.12 if ghost else 1.0   # moonlight for the ghost
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(4, 4)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.36, 0.45, 0.28)
	ground.material_override = mat
	root.add_child(ground)

	for k in range(-4, 5):   # 0.5 m grid lines, to read heights and positions
		for along in [true, false]:
			var line := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(4.0, 0.004, 0.01) if along else Vector3(0.01, 0.004, 4.0)
			line.mesh = box
			line.position = Vector3(0.0, 0.002, k * 0.5) if along else Vector3(k * 0.5, 0.002, 0.0)
			root.add_child(line)

	body = NpcViewScript.make_rig(npc) if npc != "" else DynastyBodyScript.new(model)
	root.add_child(body)

	if not worn.is_empty():
		ShapesScript.wait()      # the body's shapes (dynasty_shapes.gd, the skin's tuck-in under clothes) made before he dresses, so the still never shows them half done
		print("worn pieces: ", WornLookScript.attach(body, worn))
		WornShellScript.wait()   # and the fitted layers over the shaped mesh, which the body hangs in its next frame

	if shoulder_log:
		body.set_shoulder_log(3.0, 0.14)
		var log_arm: Node = body.skeleton.get_node_or_null("LogArm")

		if log_arm != null:
			log_arm.set("weight", 1.0)   # held at once: the still is taken a few frames in, before the ease would finish

	if hold != "":
		var table = ItemTableScript.load_default()
		held = PlayerViewScript.hold_in(body, table.number_of(hold), table)
		print("held: ", hold, " ", held)
	var cam := Camera3D.new()
	var yaw: float = deg_to_rad(yaw_deg)
	root.add_child(cam)
	cam.look_at_from_position(Vector3(sin(yaw) * dist, look_y + 0.3, cos(yaw) * dist), Vector3(0.0, look_y, 0.0))
	cam.current = true


func _process(_delta: float) -> bool:
	frames += 1

	if frames == 3:
		body.play(clip, 1.0, 0.0)
		body.animation_player.seek(at_s, true)
		body.animation_player.pause()
		var backward: bool = move.y > 0.5 * move.length()
		body.set_meta("leg_local", move)
		body.set_meta("backward", backward)
		body.leg_turn.angle = AvatarDriverScript.leg_turn(clip, move, backward)
		print("legs turned %.1f degrees" % rad_to_deg(float(body.leg_turn.angle)))

		if ghost:
			NpcViewScript.ghost_look(body, 1.0)

	# --turn=deg turns him on the spot after the pose (+ to his left), as the mouse does standing still: under 40 degrees the feet stay planted and the hips
	# with them, the chest turns to the new facing (dynasty_leg_turn.gd _plant); more, and the feet step round over the next frames.
	if frames == 5 and turn_deg != 0.0:
		body.rotation.y += deg_to_rad(turn_deg)

	# A spear is aimed through the fist along the facing every frame after the pose, as player_view.gd does for another player (BugsList 164: placed once here,
	# before the body was in the tree, it was never aimed and lay along the fingers across the forearm in the stills).
	if frames >= 3 and held.size() == 2 and str(held[1]) == "spear":
		PlayerViewScript.aim_spear(held[0] as Node3D, body)

	if frames == 11 and shoulder_log:
		body.skeleton.skeleton_updated.connect(_print_log, CONNECT_ONE_SHOT)

	if frames == 12:
		root.get_texture().get_image().save_png(out)
		print("saved ", out)
		return true

	return false


# --log: the numbers behind the picture (Lane A 13 Dec: the pictures alone could not show whether dynasty_log_arm.gd ran). Read inside skeleton_updated, where
# the modifiers' pose is the drawn one. Body axes from the log arm (right, up, front), in centimetres from the right shoulder joint.
func _print_log() -> void:
	var s: Skeleton3D = body.skeleton
	var log_arm: Node = s.get_node_or_null("LogArm")

	if log_arm == null:
		print("LOG_SHOT: no LogArm modifier")
		return

	var axes: Array = log_arm.get("_axes")
	var at: Callable = func(bone: String) -> Vector3: return s.get_bone_global_pose(s.find_bone("mixamorig_" + bone)).origin
	var shoulder: Vector3 = at.call("RightArm")
	var rel: Callable = func(p: Vector3) -> String:
		var d: Vector3 = p - shoulder
		return "right %.1f up %.1f front %.1f" % [d.dot(axes[0]), d.dot(axes[1]), d.dot(axes[2])] if axes.size() == 3 else str(d)
	var log_node: Node3D = body.get("_log") as Node3D
	var log_at: Vector3 = s.global_transform.affine_inverse() * log_node.global_position
	var log_axis: Vector3 = (s.global_transform.affine_inverse().basis * log_node.global_transform.basis.y).normalized()
	var head: Vector3 = at.call("Head")
	var off: Vector3 = head - log_at
	var after: Array = s.get_children().slice(log_arm.get_index() + 1).filter(func(n: Node) -> bool: return n is SkeletonModifier3D)
	print("LOG_SHOT clip %s: weight %.2f, last modifier %s (children after it: %s)" % [clip, float(log_arm.get("weight")), after.is_empty(), s.get_children().slice(log_arm.get_index() + 1).map(func(n: Node) -> String: return "%s:%s" % [n.name, n.get_class()])])
	print("LOG_SHOT log middle %s, axis %s, head %s, head to log axis %.1f cm (radius %.1f)" % [rel.call(log_at), log_axis, rel.call(head), (off - log_axis * off.dot(log_axis)).length(), ((log_node as MeshInstance3D).mesh as CylinderMesh).bottom_radius * 100.0])
	print("LOG_SHOT elbow %s, wrist %s, target %s, wrist gap %.1f cm, fingers toward %s" % [rel.call(at.call("RightForeArm")), rel.call(at.call("RightHand")), rel.call(log_arm.get("target")), (at.call("RightHand") as Vector3).distance_to(log_arm.get("target")), rel.call(shoulder + s.get_bone_global_pose(s.find_bone("mixamorig_RightHand")).basis.y.normalized() * 10.0)])
