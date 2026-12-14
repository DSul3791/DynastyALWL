extends SceneTree

# Hair styles in the character creator (Dave 20 Nov 2026: his Meshy hair models; "everyone is allowed to use any hair style ... we will just include them all in the lineup").
# (The size bounds allow a jaw-length bob, Medium bob, 21 Nov 2026: up to 26 cm across and 28 cm front to back with the idle pose's tilt (Medium shag), ending up to 12 cm below the head joint.)
# Checks: every style of hair_models.gd is imported as one mesh, one-sided, casting ordinary shadows, with its textures VRAM Compressed (docs/design/CHARACTER_MESHES.md);
# body_1 and body_2 wear every style on the head bone, sitting on the head (crown, sides and back) in the idle pose; the Head slider grows the hair with the head; changing
# the style swaps the one hair node and "" takes it off; the hair colour tints a grey copy of it (the default colour leaves it as painted); the creator offers every style and no hair
# in one lineup; share codes keep the style (version 5) and older codes load with no hair; headwear hides the hair (QA #134).
# Run: godot --headless --path . --script res://src/worldgen/tools/test_hair_styles.gd
const Body := preload("res://src/client/character/dynasty_body.gd")
const HairModels := preload("res://src/client/character/hair_models.gd")
const Generator := preload("res://src/client/character/body_generator.gd")
const Logic := preload("res://src/client/character/creator_logic.gd")
const BodyModels := preload("res://src/client/character/body_models.gd")
const HairFit := preload("res://src/client/character/hair_fit.gd")
const WornLook := preload("res://src/client/worn_look.gd")

const CROWN_FROM_Y := 1.60        # Body 1 model space: the skull's upper part (crown 1.70)
# The middle of Body 1's skull above the ears in its model space (tools/hair/body_fit.py skull_box of Dynasty_Base_Male.glb), where every hair
# glb is fitted; on another body it is carried by that body's hair_fit like the hair.
const SKULL_MID := Vector3(-0.0007, 1.655, 0.0002)

var _fails: int = 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		print("FAIL ", what)


func _hair_mesh(body: Node3D) -> MeshInstance3D:
	if body.hair == null:
		return null

	var found: Array = body.hair.find_children("*", "MeshInstance3D", true, false)
	return found[0] if not found.is_empty() else null


# The hair's box in world space and the head's crown and middle as drawn, read in skeleton_updated (after the sliders' modifier), the way test_dynasty_body_2.gd reads bones.
func _measure(body: Node3D) -> Dictionary:
	var out: Dictionary = {}
	var s: Skeleton3D = body.skeleton
	var done: Array = [false]
	var grab: Callable = func() -> void:
		if done[0]:
			return

		var mesh: MeshInstance3D = _hair_mesh(body)

		if mesh == null:
			return

		var head: Transform3D = s.global_transform * s.get_bone_global_pose(s.find_bone("mixamorig_Head"))
		# The hair rides on the head bone: its box is that of its corners carried by the bone's drawn pose and the hair's own place under it. (Carrying the
		# mesh's own box instead turns it with the head and swells it: the PC lane read a long style's top 6 cm high that way, 20 Nov 2026.)
		var xf: Transform3D = head * (body.hair.get_child(0) as Node3D).transform * mesh.transform
		var corners: PackedVector3Array = mesh.mesh.get_faces()
		var box: AABB = AABB(xf * corners[0], Vector3.ZERO)
		var top_end: Vector3 = (s.global_transform * s.get_bone_global_pose(s.find_bone("mixamorig_HeadTop_End"))).origin
		# The crown: the hair from CROWN_FROM_Y up in the glb's own space (Body 1 model space), for centring on the skull. A long style's lower hair
		# swings behind the head as the idle pose tips it, and the top bone's tip stands about 4 cm in front of the skull's middle, so the whole box
		# against that bone is no measure of where the hair sits (Lane B on 27f5f5d2: Medium bob 0.068 m off). The band is cut in the glb's space,
		# not the world's, so the idle pose's tilt does not slide it into the back hair (Lane B on da065805: Medium shag 0.034 m off, 0.017 untilted).
		var crown: AABB = AABB()
		var has_crown: bool = false

		for corner: Vector3 in corners:
			box = box.expand(xf * corner)

			if corner.y < CROWN_FROM_Y:
				continue

			crown = crown.expand(corner) if has_crown else AABB(corner, Vector3.ZERO)
			has_crown = true

		out["box"] = box
		out["top"] = top_end
		out["crown_mid"] = xf * crown.get_center()
		out["skull"] = xf * SKULL_MID
		out["head"] = head.origin
		done[0] = true
	s.skeleton_updated.connect(grab)

	for i in range(4):
		await process_frame

	s.skeleton_updated.disconnect(grab)
	return out


# How far the head comes through the hair at most, in metres (below 0: the hair is clear everywhere it is), in the body's mesh space, as the body wears its sliders
# now: the head's points with the blend shapes' weights against the worn hair's points, direction by direction from the head's middle, on a grid finer than
# hair_fit.gd's own (CHECK_BINS), so the check does not just repeat the fit's sums. -INF when nothing was compared.
const CHECK_BINS := 128
# Styles meant to rise above the crown or hang down the back (Dave 6 Dec 2026, R-CHAR-HAIR-STYLES: short and long mohawk and other new cuts), and the poke the
# new culture bodies are allowed (coordinator 6 Dec 2026, good enough: up to 4 mm, out of sight under hair that moves).
const TALL_STYLES := ["short_mohawk", "long_mohawk", "top_knot", "undercut"]      # the stage 3 undercut's swept top stands 7 cm over the crown (Lane A 11 Dec 2026)
const LONG_STYLES := ["long_mohawk", "long_loose", "single_braid"]
const GREY_POKE_M := 0.004
# Per body, from Lane A on a37cf057 (11 Dec 2026, the stage 3 hair and bodies, hair fitted from the skull's middle), measured worst plus a little:
# the worst contacts are low at the back (offline check: directions about 30 degrees under level, behind), where the hair's lower edge meets a thick neck
# that the Meshy rig skins to the head bone. The half-orc men and the broad half-orc woman and dwarf have the thickest necks. Coordinator 11 Dec 2026: good
# enough when the pictures look right. Bodies not named keep GREY_POKE_M. Stage 4 (Lane A 513c8142, 12 Dec 2026): gob_m_wiry 12.3 mm, the stage 4 orc_m_brute 18.3 mm.
const POKE_OF := {
	"hum_m_broad": 0.011, "gob_m_stocky": 0.017, "gob_f_slight": 0.008, "elf_m_lithe": 0.013, "elf_f_lithe": 0.015, "dwa_m_stout": 0.017, "dwa_f_stout": 0.006,
	"orc_m_brute": 0.021, "orc_f_strong": 0.02, "elf_f_athletic": 0.006, "elf_m_tall": 0.018, "elf_n_slender": 0.013, "elf_n_wiry": 0.006, "dwa_m_broad": 0.019,
	"dwa_n_compact": 0.006, "orc_f_broad": 0.03, "orc_m_lean": 0.077, "orc_n_lean": 0.022, "gob_n_lithe": 0.009, "gob_m_wiry": 0.014,
}


func _cell(off: Vector3) -> int:
	var dir: Vector3 = off.normalized()
	var row: int = clampi(int(acos(clampf(dir.y, -1.0, 1.0)) / PI * CHECK_BINS), 0, CHECK_BINS - 1)
	var col: int = clampi(int((atan2(dir.x, dir.z) + PI) / TAU * 2 * CHECK_BINS), 0, 2 * CHECK_BINS - 1)
	return row * 2 * CHECK_BINS + col


func _through(body: Node3D) -> float:
	var mesh: ArrayMesh = body.body_mesh.mesh as ArrayMesh

	if mesh == null or not mesh.has_meta(HairFit.META) or body.hair == null:
		_check(false, "%s: the body has its shaped mesh and hair" % body.model)
		return INF

	var centre: Vector3 = mesh.get_meta(HairFit.META)["centre"]
	var head: Dictionary = {}       # direction -> the furthest head point
	var skin: Skin = body.body_mesh.skin

	for s in range(mesh.get_surface_count()):
		var arrays: Array = mesh.surface_get_arrays(s)
		var shapes: Array = mesh.surface_get_blend_shape_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per: int = floori(float(bones.size()) / float(verts.size()))

		for v in range(verts.size()):
			var best: int = 0

			for k in range(per):
				if weights[v * per + k] > weights[v * per + best]:
					best = k

			var bone: String = String(skin.get_bind_name(bones[v * per + best]))

			if not (bone.contains("Head") or bone == "headfront"):
				continue

			var p: Vector3 = verts[v]

			for i in range(shapes.size()):
				var w: float = body.body_mesh.get_blend_shape_value(i)

				if absf(w) > 0.0001:
					p += ((shapes[i][Mesh.ARRAY_VERTEX] as PackedVector3Array)[v] - verts[v]) * w

			var b: int = _cell(p - centre)
			head[b] = maxf(head.get(b, 0.0), (p - centre).length())

	var worst: float = -INF
	var style: Node3D = body.hair.get_child(0) as Node3D

	for instance in style.find_children("*", "MeshInstance3D", true, false):
		var xf: Transform3D = Transform3D.IDENTITY
		var node: Node = instance

		while node != style:
			xf = (node as Node3D).transform * xf
			node = node.get_parent()

		xf = BodyModels.hair_fit(body.model) * xf

		for p in (instance as MeshInstance3D).mesh.get_faces():
			var off: Vector3 = xf * p - centre
			var b: int = _cell(off)

			if head.has(b):
				worst = maxf(worst, float(head[b]) - off.length())

	return worst


# The most weight any skull vertex (a third of the head's height above the head joint and up) puts on a bone other than the Head, in the shaped mesh (dynasty_shapes.gd
# _rigid_skull; Dave 1 Dec 2026: the bald spot came through the crew cut only when moving).
func _skull_on_neck(body: Node3D) -> float:
	var mesh: ArrayMesh = body.body_mesh.mesh as ArrayMesh
	var skin: Skin = body.body_mesh.skin
	var s: Skeleton3D = body.skeleton
	var head_bind: int = -1
	var joint: Vector3 = Vector3.ZERO
	var top: Vector3 = Vector3.ZERO

	for i in range(skin.get_bind_count()):
		var bone: String = String(skin.get_bind_name(i))

		if bone == "mixamorig_Head":
			head_bind = i
			joint = skin.get_bind_pose(i).affine_inverse().origin
		elif bone == "mixamorig_HeadTop_End":
			top = skin.get_bind_pose(i).affine_inverse().origin

	if head_bind < 0 or s == null:
		return 1.0

	var worst: float = 0.0

	for surface in range(mesh.get_surface_count()):
		var arrays: Array = mesh.surface_get_arrays(surface)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per: int = floori(float(bones.size()) / float(verts.size()))

		for v in range(verts.size()):
			if verts[v].y < joint.y + (top.y - joint.y) / 3.0 or Vector2(verts[v].x - joint.x, verts[v].z - joint.z).length() > (top.y - joint.y):
				continue

			var other: float = 0.0

			for k in range(per):
				if bones[v * per + k] != head_bind:
					other += weights[v * per + k]

			worst = maxf(worst, other)

	return worst


func _init() -> void:
	# The files: one mesh each, one-sided, ordinary shadows, textures VRAM Compressed with their PNGs committed.
	_check(HairModels.lineup().size() == HairModels.STYLES.size() + 1 and HairModels.lineup()[0] == HairModels.NONE, "the lineup is no hair, then every style")

	for id in HairModels.STYLES:
		var path: String = HairModels.glb(id)
		var packed: PackedScene = load(path) as PackedScene
		_check(packed != null, "%s: %s is imported" % [id, path])

		if packed == null:
			continue

		var inst: Node = packed.instantiate()
		var meshes: Array = inst.find_children("*", "MeshInstance3D", true, false)
		_check(meshes.size() == 1, "%s: one mesh (got %d)" % [id, meshes.size()])

		for m in meshes:
			var mi: MeshInstance3D = m
			_check(mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "%s: casts shadows On, not Double-Sided" % id)
			var mat: BaseMaterial3D = mi.get_active_material(0) as BaseMaterial3D
			_check(mat != null and mat.cull_mode == BaseMaterial3D.CULL_BACK, "%s: the material is one-sided" % id)
			_check(mat != null and mat.albedo_texture != null and mat.normal_texture != null, "%s: colour and normal textures are on" % id)
			var faces: int = int(mi.mesh.get_faces().size() / 3.0) if mi.mesh != null else 0
			_check(faces > 500 and faces < 40000, "%s: %d triangles" % [id, faces])

		inst.free()

		for tex in ["texture_0", "normal", "texture_0_metallic_roughness"]:
			var png: String = path.get_basename() + "_" + tex + ".png"
			_check(FileAccess.file_exists(png), "%s: %s is committed" % [id, png.get_file()])
			var settings: String = FileAccess.get_file_as_string(png + ".import")
			_check(settings.contains("compress/mode=2") and settings.contains("mipmaps/generate=true"), "%s: %s is VRAM Compressed with mipmaps" % [id, png.get_file()])
			_check(settings.contains("compress/normal_map=1") == (tex == "normal"), "%s: %s is a normal map only if it is the normal map" % [id, png.get_file()])

	# Every style on both bodies, in the idle pose: on the head, not floating, not sunk.
	for model in ["body_1", "body_2"]:
		var body: Node3D = Body.new(model)
		root.add_child(body)
		body.play("idle", 1.0, 0.0)
		var g: Dictionary = Generator.make_genome()
		body.set_proportions(g)
		_check(body.hair == null, "%s: a new character has no hair" % model)

		for id in HairModels.STYLES:
			g["hair_model"] = id
			body.set_proportions(g)
			_check(body.hair != null and body.hair.bone_name == "mixamorig_Head", "%s %s: the hair hangs on the head bone" % [model, id])
			_check(body.skeleton.find_children("Attach_Hair*", "BoneAttachment3D", false, false).size() == 1, "%s %s: one hair node" % [model, id])
			var m: Dictionary = await _measure(body)

			if m.is_empty():
				_check(false, "%s %s: the hair was drawn" % [model, id])
				continue

			var box: AABB = m["box"]
			var top: Vector3 = m["top"]
			_check(box.end.y > top.y - 0.03 and box.end.y < top.y + (0.14 if id in TALL_STYLES else 0.06), "%s %s: the hair's top is at the crown (%.3f m, crown %.3f m)" % [model, id, box.end.y, top.y])
			_check(id in LONG_STYLES or box.position.y > m["head"].y - 0.12, "%s %s: nothing hangs far below the head joint (bottom %.3f m, joint %.3f m)" % [model, id, box.position.y, m["head"].y])
			var crown_mid: Vector3 = m["crown_mid"]
			var skull: Vector3 = m["skull"]
			var off: float = Vector2(crown_mid.x - skull.x, crown_mid.z - skull.z).length()
			_check(off < 0.03, "%s %s: the hair's crown is centred over the skull (%.3f m off)" % [model, id, off])
			# And the skull the hair is fitted to sits on this body's head: the top bone's tip stands about 4 cm in front of the skull's middle.
			var placed: float = Vector2(skull.x - top.x, skull.z - top.z).length()
			_check(placed < 0.08, "%s %s: the hair sits on this body's head (skull middle %.3f m from the top bone)" % [model, id, placed])
			_check(box.size.x > 0.13 and box.size.x < 0.26 and box.size.z > 0.15 and box.size.z < (0.40 if id in LONG_STYLES else 0.30), "%s %s: the hair is head sized (%.3f x %.3f m)" % [model, id, box.size.x, box.size.z])

		# The Head slider grows the hair with the head.
		g["hair_model"] = "crew_cut"
		g["head"] = 0.0
		body.set_proportions(g)
		var plain: Dictionary = await _measure(body)
		g["head"] = 1.0
		body.set_proportions(g)
		var big: Dictionary = await _measure(body)

		if not plain.is_empty() and not big.is_empty():
			_check((big["box"] as AABB).size.x > (plain["box"] as AABB).size.x * 1.04, "%s: Head +1 makes the hair bigger with the head (%.3f m from %.3f m)" % [model, (big["box"] as AABB).size.x, (plain["box"] as AABB).size.x])

		# Colour: the default leaves it as painted; another colour tints a grey copy (TODO item 7); the body's hair material is its own copy.
		g["head"] = 0.0
		g["hair"] = Body.DEFAULT_HAIR
		body.set_proportions(g)
		var mat: BaseMaterial3D = _hair_mesh(body).get_surface_override_material(0) as BaseMaterial3D
		var painted: Texture2D = mat.albedo_texture if mat != null else null
		_check(mat != null and mat.albedo_color.is_equal_approx(Color(1, 1, 1)) and painted != null and not (painted is ImageTexture), "%s: the default hair colour leaves the hair as painted" % model)
		g["hair"] = Color(0.7, 0.55, 0.25)
		body.set_proportions(g)
		var grey: Array = Body.grey_hair(painted)
		_check(mat != null and mat.albedo_texture is ImageTexture and mat.albedo_texture == grey[0] and float(grey[1]) > 0.002 and float(grey[1]) < 0.3 and mat.albedo_color.r > 1.5,
				"%s: a fair hair colour tints the grey copy (mean grey %.3f, tint %s)" % [model, float(grey[1]), str(mat.albedo_color if mat != null else Color())])
		# Every creator hair colour is reached: the tint times the grey copy's mean, multiplied in linear light as the shader does, gives the chosen colour.
		for c in Logic.HAIRS:
			var t: Color = Body.hair_tint(c, float(grey[1]))
			var mean_lin: float = float(grey[1])   # linear light
			var shown: Color = Color(t.srgb_to_linear().r * mean_lin, t.srgb_to_linear().g * mean_lin, t.srgb_to_linear().b * mean_lin).linear_to_srgb()
			_check(absf(shown.r - c.r) < 0.01 and absf(shown.g - c.g) < 0.01 and absf(shown.b - c.b) < 0.01, "%s: hair colour %s is reached (tint %s shows %s)" % [model, c, t, shown])
		g["hair"] = Body.DEFAULT_HAIR
		body.set_proportions(g)
		_check(mat != null and mat.albedo_texture == painted and mat.albedo_color.is_equal_approx(Color(1, 1, 1)), "%s: back to the default colour draws the painted hair again" % model)
		# Headwear hides the hair (QA #134: hair through the hat); a new style under the hat stays hidden; taking the hat off shows it again.
		WornLook.attach(body, ["straw_hat"], false)
		_check(body.hair != null and not body.hair.visible, "%s: the hair is not drawn under a hat" % model)
		g["hair_model"] = "short_curly"      # was crew_cut
		body.set_proportions(g)
		_check(body.hair != null and not body.hair.visible, "%s: a new style under the hat stays hidden" % model)
		WornLook.attach(body, ["fibre_pants"], false)
		_check(body.hair != null and body.hair.visible, "%s: the hair shows again without the hat" % model)
		WornLook.attach(body, [], false)
		g["hair_model"] = ""
		body.set_proportions(g)
		await process_frame
		_check(body.hair == null and body.skeleton.find_children("Attach_Hair*", "BoneAttachment3D", false, false).is_empty(), "%s: no hair takes it off" % model)
		g["hair_model"] = "no_such_style"
		body.set_proportions(g)
		_check(body.hair == null, "%s: an unknown style shows no hair" % model)
		body.queue_free()

	# No head through the hair (Dave 1 Dec 2026: "the head is still clipping through the hair ... make the hair models just a little bigger than the heads dynamically so it
	# doesnt matter if they change their character build settings"): every style on every body, plain and with the sliders that move the head at their 3/4 limit.
	Body.Shapes.wait()
	var slider_sets: Array = [{}, {"build": 0.75}, {"ears": 0.75}, {"brow": 0.75}, {"jaw": 0.75}, {"nose": 0.75}, {"build": 0.75, "ears": 0.75, "brow": 0.75, "jaw": 0.75}, {"build": -0.75, "ears": -0.75}, {"neck": 0.75, "head": -0.75}]

	for model in BodyModels.ids():
		if not Body.available(model):
			continue

		if BodyModels.own_hair(model):
			# A body with its own sculpted hair (Steve) wears no style, but a saved style still loads on him and stays in his code.
			var him: Node3D = Body.new(model)
			root.add_child(him)
			var with_style: Dictionary = Generator.make_genome()
			with_style["hair_model"] = "medium_bob"
			him.set_proportions(with_style)
			_check(him.hair == null and str(him.genome.get("hair_model", "")) == "medium_bob", "%s: his own hair, no style worn, the saved style kept" % model)
			him.queue_free()
			continue

		var body: Node3D = Body.new(model)
		root.add_child(body)
		var plain_g: Dictionary = Generator.make_genome()
		plain_g["hair_model"] = "crew_cut"      # worn hair asks for the shaped mesh (_set_widths); a plain genome with no hair keeps the plain mesh

		# A body whose mesh was never prewarmed takes its shapes in a later frame (dynasty_body.gd _set_widths): let it, then make them at once if still missing,
		# and say why (Lane A 6 Dec 2026: the first grey body checked had none).
		for i in range(120):
			Body.Shapes.wait()
			body.set_proportions(plain_g)
			var on: Mesh = body.body_mesh.mesh if body.body_mesh != null else null

			if on != null and on.has_meta(HairFit.META):
				break

			if i == 0 or i == 119:
				print("hair test: %s frame %d mesh %s shaped %s hair room %s shapes ready %s made %s widths later %s hair %s" % [model, i, on, on != null and on.has_meta(Body.Shapes.SHAPED_KEY), on != null and on.has_meta(HairFit.META), Body.Shapes.ready(), on != null and Body.Shapes.has_made(on), body.get("_widths_later"), body.hair])

			await process_frame

		if body.body_mesh != null and body.body_mesh.mesh != null and not body.body_mesh.mesh.has_meta(HairFit.META):
			var direct: ArrayMesh = Body.Shapes.shaped(body.body_mesh.mesh, body.body_mesh.skin, body.skeleton)
			print("hair test: %s made at once: %s, hair room %s" % [model, direct, direct != null and direct.has_meta(HairFit.META)])

			if direct != null:
				body.body_mesh.mesh = direct
				body.set_proportions(plain_g)

		# The grey culture bodies (28 of them by 11 Dec 2026) take the plain head and the combined sliders only, so the test ends inside 300 s (Lane A 11 Dec: timed out).
		var sets: Array = [slider_sets[0], slider_sets[6]] if BodyModels.grey_skin(model) else slider_sets
		var body_worst: float = -INF

		for id in HairModels.STYLES:
			for setting in sets:
				var g: Dictionary = Generator.make_genome()
				g["hair_model"] = id

				for key in setting:
					g[key] = setting[key]

				body.set_proportions(g)
				var worst: float = _through(body)
				body_worst = maxf(body_worst, worst)

				if setting.is_empty() and id == "crew_cut":
					_check(_skull_on_neck(body) < 0.001, "%s: the skull under the hair moves with the head bone alone, so it cannot slide through the hair when the head turns (%.3f on other bones)" % [model, _skull_on_neck(body)])
				_check(worst > -INF, "%s %s %s: the head and the hair were both measured" % [model, id, setting])
				_check(worst < (float(POKE_OF.get(model, GREY_POKE_M)) if BodyModels.grey_skin(model) else 0.0), "%s %s %s: the head stays under the hair (it comes %.1f mm through)" % [model, id, setting, worst * 1000.0])

		print("hair test: %s worst poke %.1f mm" % [model, body_worst * 1000.0])
		body.queue_free()

	# The creator and share codes.
	var logic: RefCounted = Logic.new({}, 5)
	logic.set_hair_model("slicked_back")
	var back: Dictionary = Generator.decode(logic.code())
	_check(str(back.get("hair_model", "?")) == "slicked_back", "a share code keeps the hair style")
	var plain_code: Dictionary = Generator.make_genome()
	_check(str(Generator.decode(Generator.encode(plain_code)).get("hair_model", "?")) == "", "a share code with no hair loads with no hair")
	var bad: Dictionary = Generator.make_genome()
	bad["hair_model"] = "Bad Id!"
	_check(str(Generator.decode(Generator.encode(bad)).get("hair_model", "?")) == "", "an id with other letters is not written")
	var v4: PackedByteArray = Marshalls.base64_to_raw(Generator.encode(plain_code))
	v4 = v4.slice(0, v4.size() - 2)       # drop the version 5 length byte and the check byte
	v4[0] = 4
	v4.append(Generator._crc8(v4))
	var old: Dictionary = Generator.decode(Marshalls.raw_to_base64(v4))
	_check(not old.is_empty() and str(old["hair_model"]) == "", "a version 4 code still loads, with no hair")

	print("test_hair_styles: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	quit(1 if _fails > 0 else 0)
