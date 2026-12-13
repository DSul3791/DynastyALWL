extends SceneTree
# Headless check of the tool looks brought to the pickaxe standard (Dave 2026-10-25), one group per round. Shovels: a long straight haft along x with the blade at +x, wide in z
# and thin in y, metal tiers (iron, steel) on the metal surface, wood and stone tiers on one plain surface, the blade narrowing to a point.

const BasicLook := preload("res://src/client/basic_look.gd")
const ModelFiles := preload("res://src/client/model_files.gd")
const HeldItem := preload("res://src/client/held_item.gd")
const ItemTable := preload("res://src/shared/item_table.gd")

# The seven starter tools drawn from Meshy models (Dave 4 Dec 2026: "they all look great. put them in"). The procedural checks below test their stand-in
# shape (drawn while a model is missing or not imported) through _look; the models themselves are checked in their own block.
const STARTER_MODELS: Array[String] = ["stone_axe", "stone_pickaxe", "stone_knife", "stone_hammer", "wooden_shovel", "wooden_hoe", "torch"]
const HAND_HALF_M := 0.03   # from the middle of a closed hand to its front edge along the handle

var failures: int = 0


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok   ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	# Shovels at real size for the large tier (size 1.0): about 85 cm of haft plus the grip, a 28 by 19 cm blade, scaled down for the medium (0.85) and small (0.7) tiers.
	for tier in ["wooden", "stone", "iron", "steel"]:
		for size in ["", "_medium", "_large"]:
			var id: String = tier + "_shovel" + size
			var mesh: Mesh = _look(id)
			var metal: bool = tier in ["iron", "steel"]
			var box: AABB = mesh.get_aabb()
			var scale: float = float(BasicLook.entry(id).get("size", 1.0))
			_check(absf(scale - {"": 0.7, "_medium": 0.85, "_large": 1.0}[size]) < 0.001, id + ": size %.2f scales the real-size large shovel" % scale)
			_check(mesh.get_surface_count() == (2 if metal else 1), id + ": surfaces %d (metal tiers have the metal head surface)" % mesh.get_surface_count())
			_check(box.size.x > 0.68 * scale and box.size.x < 0.8 * scale, id + ": about 0.74 m overall at size 1, %.2f m (size %.2f)" % [box.size.x / scale, scale])
			_check(_y_extent(mesh, 0.52 * scale, 1.0, 1.0) < 0.045 * scale, id + ": the dished blade is shallow (y %.3f)" % (_y_extent(mesh, 0.52 * scale, 1.0, 1.0) / scale))
			_check(_y_extent(mesh, 0.6 * scale, 0.012 * scale, 0.012 * scale) < 0.008 * scale, id + ": a thin plate at the centre (%.4f m)" % (_y_extent(mesh, 0.6 * scale, 0.012 * scale, 0.012 * scale) / scale))
			var spread: float = {"": 1.0, "_medium": 1.3, "_large": 1.6}[size]   # the medium and large blades are broader (3 Dec 2026 audit)
			_check(_width_near(mesh, 0.6 * scale, 0.02 * scale) > 0.17 * scale * spread and _width_near(mesh, 0.6 * scale, 0.02 * scale) < 0.21 * scale * spread, id + ": blade about %d cm wide at the shoulders (%.3f)" % [int(19.0 * spread), _width_near(mesh, 0.6 * scale, 0.02 * scale) / scale])
			_check(_width_near(mesh, 0.74 * scale, 0.008 * scale) < 0.75 * _width_near(mesh, 0.6 * scale, 0.02 * scale), id + ": the blade ends in a narrower rounded tip")
			_check(_width_near(mesh, 0.05 * scale, 0.03 * scale) > 0.14 * scale and _width_near(mesh, 0.05 * scale, 0.03 * scale) < 0.2 * scale, id + ": a closed D-grip about 15 cm across (%.3f)" % (_width_near(mesh, 0.05 * scale, 0.03 * scale) / scale))

			var tris: int = 0

			for surface in mesh.get_surface_count():
				tris += int((mesh.surface_get_arrays(surface)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3.0)

			_check(tris <= 1200, id + ": %d triangles (budget 1200)" % tris)

	# Metal colours: no blue tint (blue not above red by more than 15 percent), iron darker than steel, shovel metal roughness 0.55 while the pickaxe stays 0.4.
	for id in ["iron_shovel_large", "steel_shovel_large"]:
		var mesh: Mesh = _look(id)
		var colours: PackedColorArray = mesh.surface_get_arrays(1)[Mesh.ARRAY_COLOR]
		var mean: Color = Color(0, 0, 0, 0)

		for c in colours:
			mean += c

		mean /= float(colours.size())
		_check(mean.b < mean.r * 1.15, id + ": no blue tint (mean r %.3f b %.3f)" % [mean.r, mean.b])
		var want_rough: float = 0.3 if id.begins_with("steel") else 0.65
		var want_metal: float = 0.6 if id.begins_with("steel") else 0.3
		var mat: StandardMaterial3D = mesh.surface_get_material(1) as StandardMaterial3D
		_check(absf(mat.roughness - want_rough) < 0.001 and absf(mat.metallic - want_metal) < 0.001, id + ": shovel metal roughness %.2f metallic %.2f (steel a little shinier than iron)" % [mat.roughness, mat.metallic])

	_check(absf((_look("iron_pickaxe").surface_get_material(1) as StandardMaterial3D).roughness - 0.4) < 0.001, "the locked pickaxe keeps metal roughness 0.4")
	_check(_look("iron_shovel_large").get_surface_count() == 2 and _look("iron_shovel_large").surface_get_material(1) != _look("iron_pickaxe").surface_get_material(1), "shovel and pickaxe use separate shared metal materials")

	# Carry in third person: a saw by the handle with the blade down and back about 30 degrees.
	var saw_dir: Vector3 = Basis(Vector3.RIGHT, deg_to_rad(HeldItem.THIRD_SAW_PITCH_DEG)) * HeldItem.HELD_LOOK_TURN["saw"] * Vector3(1.0, 0.0, 0.0)
	_check(saw_dir.z < -0.8 and saw_dir.y < -0.3, "the carried saw's blade points down and back (%.2f, %.2f)" % [saw_dir.y, saw_dir.z])

	# A hoe is carried upright on the hammer's line along the open hand (it lay 31 degrees off the hand and showed beside it), the hand down the haft so the
	# blade's far end is THIRD_STAFF_REACH_M away, the blade (model -Z) facing forward (+Y); a shovel hangs like a hammer.
	for id in ["wooden_hoe", "copper_hoe", "steel_hoe"]:
		var hoe: Node3D = HeldItem.look_tool_node(id)
		HeldItem.third_hold(hoe, "", "hoe")
		var haft: Vector3 = hoe.basis * Vector3.UP
		var hand_on: float = hoe.position.length()
		print("%s carried: haft %s, hand %.2f m from the model origin, blade end %.2f m from the hand" % [id, haft, hand_on, hand_on + float(hoe.get_meta("head_m"))])
		_check(haft.angle_to(HeldItem.third_hang_turn(0.0) * Vector3.UP) < 0.01, id + ": the haft hangs on the hammer's line")
		_check(absf(hand_on + float(hoe.get_meta("head_m")) - HeldItem.THIRD_STAFF_REACH_M) < 0.01 and hand_on > 0.02, id + ": the hand is on the haft, %.2f m from the blade end" % (hand_on + float(hoe.get_meta("head_m"))))
		_check((hoe.basis * Vector3.FORWARD).y > 0.5, id + ": the blade faces forward, away from the shins")
		hoe.free()

	# Axes and hammers: a straight haft along x with the head at its +x end, head wider in z than the haft is thick, all on one plain surface (no metal heads yet).
	for id in ["stone_axe", "stone_hammer"]:
		var mesh: Mesh = _look(id)
		var box: AABB = mesh.get_aabb()
		var scale: float = float(BasicLook.entry(id).get("size", 1.0))
		_check(mesh.get_surface_count() == 1, id + ": one plain surface")
		_check(box.size.x > 0.4 * scale and box.size.x < 0.9 * scale, id + ": haft along x, %.2f m long (size %.1f)" % [box.size.x, scale])
		_check(box.size.z > 0.1 * scale, id + ": the head is wide across the haft (z %.3f)" % box.size.z)
		_check(_width_near(mesh, 0.22 * scale, 0.1 * scale) > 0.1 * scale, id + ": the head sits at the haft's end (width %.3f near x 0.22)" % _width_near(mesh, 0.22 * scale, 0.1 * scale))
	# Hoes (size 1.0): a 1.25 m haft along x, the blade hanging toward +z, thin in x, wide across y, widening toward the edge; metal tiers on the metal surface.
	for tier in ["wooden", "iron", "steel"]:   # the Stone - Hoe retired 18 Nov 2026
		var id: String = tier + "_hoe"
		var mesh: Mesh = _look(id)
		var box: AABB = mesh.get_aabb()
		var tris: int = 0

		for surface in mesh.get_surface_count():
			tris += int((mesh.surface_get_arrays(surface)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3.0)

		_check(mesh.get_surface_count() == (2 if tier in ["iron", "steel"] else 1), id + ": surfaces %d" % mesh.get_surface_count())
		_check(box.size.x > 1.3 and box.size.x < 1.45, id + ": about 1.37 m overall (%.2f)" % box.size.x)
		_check(box.size.y > 0.15 and box.size.y < 0.19 and box.end.z > 0.15, id + ": the blade is wide across y (%.3f) and hangs toward +z (to %.3f)" % [box.size.y, box.end.z])
		_check(tris <= 1200, id + ": %d triangles" % tris)

	# The procedural hand saw (Steel - Saw, and the stand-in while a model is not imported): about 60 cm overall, a thin blade (z extent 11 cm at the heel), narrower at the toe, on the metal surface.
	var saw: Mesh = BasicLook.mesh("saw", Color.html("#8a8a90"), 1.0, [])
	_check(saw.get_surface_count() == 2, "procedural saw: wooden grip plus the metal blade surface")
	_check(saw.get_aabb().size.x > 0.55 and saw.get_aabb().size.x < 0.66, "procedural saw: about 60 cm overall (%.2f)" % saw.get_aabb().size.x)
	_check(_width_near(saw, -0.1, 0.02) > _width_near(saw, 0.25, 0.02) + 0.02, "procedural saw: the blade narrows toward the toe (%.3f to %.3f)" % [_width_near(saw, -0.1, 0.02), _width_near(saw, 0.25, 0.02)])
	_check(_width_near(saw, -0.1, 0.015) > 0.12 and _width_near(saw, -0.1, 0.015) < 0.16, "procedural saw: about 14 cm across at the heel (%.3f)" % _width_near(saw, -0.1, 0.015))
	_check(_width_near(saw, 0.32, 0.012) < 0.06, "procedural saw: about 5 cm or less at the rounded toe (%.3f)" % _width_near(saw, 0.32, 0.012))
	_check(_tris(saw) <= 1200, "procedural saw: %d triangles" % _tris(saw))
	_check(_y_extent(saw, 0.0, 0.02, 0.03) < 0.01, "procedural saw: a thin plate (%.4f)" % _y_extent(saw, 0.0, 0.02, 0.03))
	var saw_hand_x: float = -HeldItem.look_grip_y(_look("steel_saw"), BasicLook.entry("steel_saw"), 1.0) * HeldItem.third_choke("saw")
	_check(saw_hand_x < -0.17, "procedural saw: the third-person hand at x %.3f is behind the blade's heel (-0.17), in the grip" % saw_hand_x)

	# Dave's handsaw meshes (assets/tools/handsaws, 15 Nov 2026) for the Copper, Bronze and Iron saws: drawn from the file with its own textured material, on the
	# procedural saw's axes (handle at -x, blade toward +x, flat across y), copper the shortest, bronze a little longer, iron the longest.
	var lengths: Array = []

	for id in ["copper_saw", "bronze_saw", "hand_saw"]:
		var def: Dictionary = BasicLook.entry(id)
		var drawn: Mesh = _look(id)
		var box: AABB = drawn.get_aabb()
		var material: StandardMaterial3D = drawn.surface_get_material(0) as StandardMaterial3D
		lengths.append(box.size.x)
		_check(drawn.get_surface_count() == 1 and material != null and material.albedo_texture != null and material.normal_texture != null, id + ": drawn from %s with its own colour and normal textures (imported?)" % def.get("model", "?"))
		_check(absf(box.size.x - float(def.get("model_length_m", 0.0))) < 0.005, id + ": %.3f m overall (looks.json %.2f)" % [box.size.x, float(def.get("model_length_m", 0.0))])
		var blade_x: float = box.position.x + 0.8 * box.size.x
		_check(_y_extent(drawn, blade_x, 0.04 * box.size.x, 1.0) < 0.6 * _width_near(drawn, blade_x, 0.04 * box.size.x), id + ": the blade lies flat, thin across y (%.3f) and deep across z (%.3f)" % [_y_extent(drawn, blade_x, 0.04 * box.size.x, 1.0), _width_near(drawn, blade_x, 0.04 * box.size.x)])
		_check(absf(box.get_center().x) < 0.002 and absf(box.get_center().y) < 0.002 and absf(box.get_center().z) < 0.002, id + ": centred on its origin")
		var x0: float = box.position.x
		_check(_y_extent(drawn, x0 + 0.06 * box.size.x, 0.04 * box.size.x, 1.0) > 1.5 * _y_extent(drawn, x0 + 0.8 * box.size.x, 0.04 * box.size.x, 1.0), id + ": the thick handle is at -x and the thin blade toward +x (%.3f vs %.3f)" % [_y_extent(drawn, x0 + 0.06 * box.size.x, 0.04 * box.size.x, 1.0), _y_extent(drawn, x0 + 0.8 * box.size.x, 0.04 * box.size.x, 1.0)])
		var edge: Vector2i = _blade_edges(drawn, box)
		_check(edge.x > int(1.5 * float(edge.y)), id + ": the toothed edge is on +z, down when held (%d vertices on the +z edge, %d on the -z spine)" % [edge.x, edge.y])
		_check(_tris(drawn) <= 5000, id + ": %d triangles (Dave's 5000 cap)" % _tris(drawn))
		_check(_look(id) == drawn, id + ": built once and shared")
		# The hand closes on the handle, not the blade, in both views (Dave 17 Nov 2026: "it is stabbed right through his hand"): the grip point in third person
		# and first person, and the front of the fist, lie on the thick handle end.
		var held_x: float = -HeldItem.look_grip_y(drawn, def, 1.0)
		var third_x: float = held_x * HeldItem.third_choke("saw")
		var blade_t: float = _y_extent(drawn, x0 + 0.8 * box.size.x, 0.04 * box.size.x, 1.0)
		for hand_x in [held_x, third_x]:
			for at in [hand_x, hand_x + HAND_HALF_M]:   # the hand's middle and its front edge, toward the blade
				_check(_y_extent(drawn, at, 0.01, 1.0) > 1.5 * blade_t, id + ": the hand at x %.3f is on the handle at %.3f (thickness %.3f there, blade %.3f)" % [hand_x, at, _y_extent(drawn, at, 0.01, 1.0), blade_t])

	_check(lengths[0] < lengths[1] and lengths[1] < lengths[2], "copper saw shortest, bronze longer, iron longest (%.2f, %.2f, %.2f)" % lengths)

	# The starter tool models (assets/tools/starter, Meshy, Dave 4 Dec 2026): drawn from the file with its own textured material, at looks.json length,
	# centred, under Dave's 5000-triangle cap, built once and shared, and the hand on the handle (thicker there than at the head end is not true of every tool, so only the grip is checked).
	for id in STARTER_MODELS:
		var def: Dictionary = BasicLook.entry(id)
		var drawn: Mesh = BasicLook.mesh_for(id)
		var box: AABB = drawn.get_aabb()
		var material: StandardMaterial3D = drawn.surface_get_material(0) as StandardMaterial3D
		_check(def.has("model") and drawn.get_surface_count() == 1 and material != null and material.albedo_texture != null and material.normal_texture != null, id + ": drawn from %s with its own colour and normal textures (imported?)" % def.get("model", "?"))
		_check(absf(box.size.x - float(def.get("model_length_m", 0.0))) < 0.005, id + ": %.3f m overall (looks.json %.2f)" % [box.size.x, float(def.get("model_length_m", 0.0))])
		_check(absf(box.get_center().x) < 0.002 and absf(box.get_center().y) < 0.002 and absf(box.get_center().z) < 0.002, id + ": centred on its origin")
		_check(_tris(drawn) <= 5000, id + ": %d triangles (Dave's 5000 cap)" % _tris(drawn))
		_check(BasicLook.mesh_for(id) == drawn, id + ": built once and shared")
		var hand_x: float = -HeldItem.look_grip_y(drawn, def, 1.0)
		_check(hand_x < box.position.x + 0.3 * box.size.x, id + ": the hand at x %.3f is in the handle's third (from %.3f)" % [hand_x, box.position.x])

	# A shovel model is held by its handle, the blade at +x and its face across z (QA #41, 5 Dec 2026: the wooden shovel's file stands blade down and was
	# held by the spade). The blade end carries more of the surface than the handle end, and at the blade's middle it is wide across z and thin across y.
	for id in ["wooden_shovel", "wooden_shovel_medium", "wooden_shovel_large", "stone_shovel", "stone_shovel_medium", "stone_shovel_large", "copper_shovel", "bronze_shovel", "iron_shovel", "iron_shovel_medium", "iron_shovel_large", "steel_shovel", "steel_shovel_medium", "steel_shovel_large"]:
		if id != "wooden_shovel" and ModelFiles.held_look(id).is_empty():   # the metal and stone shovels' files, where imported (the built shape is checked above)
			continue

		var spade: Mesh = BasicLook.mesh_for(id)
		var skin: StandardMaterial3D = spade.surface_get_material(0) as StandardMaterial3D

		if skin == null or skin.albedo_texture == null:   # the built stand-in where the file is not imported (an LFS stub): checked above
			continue

		var span: AABB = spade.get_aabb()
		var blade_area: float = _area_beyond(spade, span.end.x - 0.3 * span.size.x, true)
		var handle_area: float = _area_beyond(spade, span.position.x + 0.3 * span.size.x, false)
		_check(blade_area > 1.3 * handle_area, id + ": the blade is at +x, away from the hand (surface %.3f at the +x end, %.3f at the grip end)" % [blade_area, handle_area])
		var blade_mid: float = span.end.x - 0.15 * span.size.x
		_check(_width_near(spade, blade_mid, 0.03) > 2.0 * _y_extent(spade, blade_mid, 0.03, 1.0), id + ": the blade's face is across z, thin across y (%.3f by %.3f)" % [_width_near(spade, blade_mid, 0.03), _y_extent(spade, blade_mid, 0.03, 1.0)])

	# Stone knife: about 23 cm overall at size 1, blade about as long as the handle, a leaf blade (widest in the middle, narrow at the tip), matt stone (not bright steel).
	var knife: Mesh = _look("stone_knife")
	var knife_scale: float = float(BasicLook.entry("stone_knife").get("size", 1.0))
	var length: float = knife.get_aabb().size.x / knife_scale
	_check(knife.get_surface_count() == 1, "stone_knife: one plain surface, no metal sheen")
	_check(length > 0.2 and length < 0.26, "stone_knife: about 23 cm overall (%.3f m)" % length)
	_check(_width_near(knife, 0.06 * knife_scale, 0.015 * knife_scale) > 2.0 * _width_near(knife, 0.14 * knife_scale, 0.008 * knife_scale), "stone_knife: leaf-shaped blade, wide in the middle and narrow at the tip")
	var brightest: float = 0.0

	for v in (knife.surface_get_arrays(0)[Mesh.ARRAY_COLOR] as PackedColorArray):
		brightest = maxf(brightest, v.get_luminance())

	_check(brightest < 0.4, "stone_knife: matt stone, no pale steel tones (brightest %.2f)" % brightest)
	_check(str(BasicLook.entry("stone_hammer").get("shape", "")) == "hammer", "stone_hammer is drawn as a hammer, not an axe")

	# Tool tier colours (D-TODO-4, 21 Nov 2026): every tool made in more than one metal names its tier in its look row and draws its metal in
	# that metal's colour. Tiers of one tool share the haft, so their mean colours differ only by the metal: copper redder than bronze, steel
	# lighter than iron, and no two tiers alike (a mean over the whole tool: the axe head is only about 4 percent of its vertices, so the gap bar is low). Saws are drawn through mesh() because three of them are Dave's models.
	var families: Dictionary = {"axe": ["copper_axe", "bronze_axe", "iron_axe", "steel_axe"], "pick": ["copper_pickaxe", "bronze_pickaxe", "iron_pickaxe", "steel_pickaxe"],
		"hammer": ["copper_hammer", "bronze_hammer", "iron_hammer", "steel_hammer"], "knife": ["copper_knife", "bronze_knife", "iron_knife", "steel_knife"],
		"chisel": ["copper_chisel", "bronze_chisel", "iron_chisel", "steel_chisel"], "hoe": ["copper_hoe", "bronze_hoe", "iron_hoe", "steel_hoe"],
		"shovel": ["copper_shovel", "bronze_shovel", "iron_shovel", "steel_shovel"], "sickle": ["copper_sickle", "bronze_sickle", "iron_sickle", "steel_sickle"],
		"scythe": ["copper_scythe", "bronze_scythe", "scythe", "steel_scythe"], "rake": ["copper_rake", "bronze_rake", "iron_rake", "steel_rake"]}
	var tiers: Array[String] = ["copper", "bronze", "iron", "steel"]

	for family in families:
		var means: Array[Color] = []

		for k in range(4):
			var id: String = str(families[family][k])
			_check((BasicLook.entry(id).get("bits", []) as Array).has(tiers[k]), "%s names its tier %s in its look row" % [id, tiers[k]])
			means.append(_mean_colour(_look(id)))

		_check(means[0].r - means[0].g > means[1].r - means[1].g, "%s: copper redder than bronze (%s, %s)" % [family, means[0], means[1]])
		_check(means[3].get_luminance() > means[2].get_luminance(), "%s: steel lighter than iron (%.3f, %.3f)" % [family, means[3].get_luminance(), means[2].get_luminance()])

		for a in range(4):
			for b in range(a + 1, 4):
				var gap: float = absf(means[a].r - means[b].r) + absf(means[a].g - means[b].g) + absf(means[a].b - means[b].b)
				_check(gap > 0.003, "%s: %s and %s tiers draw different colours (gap %.3f)" % [family, tiers[a], tiers[b], gap])

	var saws: Array[Color] = []

	for tier in tiers:
		saws.append(_mean_colour(BasicLook.mesh("saw", Color.html("#8a8a90"), 1.0, ["metal", tier])))

	_check(saws[0].r - saws[0].g > saws[1].r - saws[1].g and saws[3].get_luminance() > saws[2].get_luminance(), "saw: copper redder than bronze, steel lighter than iron")
	_check(str(BasicLook.entry("hand_saw").get("bits", [])) == str(["metal", "iron"]), "hand_saw (Iron - Saw) is the iron tier")

	# Placeholder looks 5a part 1 (21 Nov 2026): weapons, spears, arrows and bolts drawn from the existing shapes; each names its tier and builds a real mesh.
	for id in ["iron_shortsword", "steel_shortsword", "iron_greatsword", "steel_greatsword", "steel_rapier", "steel_scimitar", "iron_battleaxe", "steel_battleaxe",
			"iron_greataxe", "steel_greataxe", "iron_warhammer", "steel_warhammer", "steel_maul", "quarterstaff", "bronze_spear", "iron_spear", "steel_spear", "iron_pike",
			"iron_halberd", "steel_halberd", "iron_trident", "iron_buckler", "bronze_arrow", "iron_arrow", "steel_arrow", "wooden_bolt", "iron_bolt", "steel_bolt", "iron_lance"]:
		var row: Dictionary = BasicLook.entry(id)
		var tier: String = id.get_slice("_", 0)
		_check(str(row.get("shape", "chunk")) != "chunk", "%s has a shape of its own (%s)" % [id, str(row.get("shape", ""))])
		_check(tier not in ["iron", "steel", "bronze"] or (row.get("bits", []) as Array).has(tier), "%s names its tier in its look row" % id)
		var look: Mesh = _look(id)
		_check(look != null and look.get_surface_count() > 0, "%s builds a mesh" % id)
	_check(_mean_colour(_look("steel_spear")).get_luminance() > _mean_colour(_look("iron_spear")).get_luminance(), "steel spear head lighter than iron")
	var curved_z: float = BasicLook.mesh("sword", Color.html("#9aa3ad"), 1.0, ["steel", "curved"]).get_aabb().size.z
	var straight_z: float = BasicLook.mesh("sword", Color.html("#9aa3ad"), 1.0, ["steel"]).get_aabb().size.z
	_check(curved_z > straight_z + 0.03, "the scimitar's blade curves out past the guard (%.3f m across, straight %.3f)" % [curved_z, straight_z])
	_check(_look("quarterstaff").get_surface_count() == 2 and _look("quarterstaff").get_aabb().size.x > 1.5, "the quarterstaff is a long staff with iron ferrules (%.2f m)" % _look("quarterstaff").get_aabb().size.x)

	# Placeholder looks 5a part 2 (armour): drawn from the jerkin and garment shapes; metal pieces name their tier and take its colour.
	for id in ["iron_brigandine", "iron_breastplate", "iron_mail_hauberk", "steel_half_plate", "steel_plate_harness", "iron_mail_coif", "iron_gauntlets", "steel_gauntlets",
			"bronze_greaves", "iron_greaves", "steel_greaves", "iron_mail_chausses", "iron_sabatons", "steel_sabatons"]:
		var row: Dictionary = BasicLook.entry(id)
		var tier: String = id.get_slice("_", 0)
		_check(str(row.get("shape", "chunk")) in ["jerkin", "garment"], "%s is drawn as armour (%s)" % [id, str(row.get("shape", ""))])
		_check(id == "iron_brigandine" or (row.get("bits", []) as Array).has(tier), "%s names its tier in its look row" % id)
		var look: Mesh = _look(id)
		_check(look != null and look.get_surface_count() > 0, "%s builds a mesh" % id)
	_check(_mean_colour(_look("steel_greaves")).get_luminance() > _mean_colour(_look("iron_greaves")).get_luminance(), "steel greaves lighter than iron")
	var light_xbow: Mesh = _look("light_crossbow")
	var heavy_xbow: Mesh = _look("heavy_crossbow")
	_check(str(BasicLook.entry("light_crossbow").get("shape", "")) == "crossbow" and light_xbow != null and light_xbow.get_aabb().size.z > 0.25 and light_xbow.get_aabb().size.x > 0.6, "the light crossbow is a stock with a prod across it")
	_check(heavy_xbow != null and light_xbow != null and heavy_xbow.get_surface_count() > light_xbow.get_surface_count(), "the heavy crossbow has a steel prod (a metal surface the light one lacks)")

	# Placeholder looks 5b (clothing): each piece is a garment of its own kind, the new kinds under the 300 triangle cap, and the kinds read apart.
	var kinds := {"linen_trousers": "trousers", "linen_skirt": "skirt", "linen_dress": "dress", "wool_dress": "dress", "wool_cloak": "cloak", "wool_coat": "coat", "wool_robe": "robe",
			"oilcloth_cloak": "cloak", "linen_apron": "apron", "leather_apron": "apron", "tabard": "tabard", "linen_headwrap": "headwrap", "leather_broad_brim_hat": "broad_brim",
			"fur_mittens": "mittens", "leather_shoes": "shoes", "wool_socks": "socks", "wool_scarf": "scarf",
			"grass_skirt": "skirt", "grass_cloak": "cloak", "fibre_sandals": "sandals", "hide_cloak": "cloak", "hide_boots": "boots", "hide_hood": "hood",   # were folded cloth blocks (Dave 3 Dec 2026)
			"hide_mittens": "mittens", "hide_leggings": "trousers", "leather_boots": "boots"}

	for id in kinds:
		var row: Dictionary = BasicLook.entry(id)
		_check(str(row.get("shape", "")) == "garment" and (row.get("bits", []) as Array).has(kinds[id]), "%s is drawn as a %s" % [id, kinds[id]])
		var cloth: Mesh = _look(id)
		var tris: int = _tris(cloth) if cloth != null else 0

		if str(kinds[id]) not in ["trousers", "cloak", "mittens"]:                                                       # the new kinds; trousers, cloaks and mittens are older drawings
			_check(tris > 12 and tris <= 300, "%s: %d triangles (more than a plain box, at most 300)" % [id, tris])

	_check(_look("linen_dress").get_aabb().size.z > _look("linen_skirt").get_aabb().size.z + 0.05, "a dress is longer than a skirt (it has a bodice)")
	_check(_look("wool_robe").get_aabb().size.z > _look("wool_coat").get_aabb().size.z, "a robe is longer than a coat")
	_check(_look("leather_broad_brim_hat").get_aabb().size.x > 0.25, "the broad-brim hat has a wide brim (%.2f m)" % _look("leather_broad_brim_hat").get_aabb().size.x)
	_check(_mean_colour(_look("leather_apron")).get_luminance() < _mean_colour(_look("linen_apron")).get_luminance(), "a leather apron is darker than a linen one")

	# The last grey and folded-cloth placeholders (Dave 3 Dec 2026: "no more blocks for everything mentality"): each draws its own shape, under the 300 triangle cap.
	var own_shapes := {"animal_fat": "clump", "fruit_leather": "fruit_roll", "cobblestone": "pebble", "sling_stone": "pebble", "limestone": "ore", "silver_ore": "silver_ore",
			"gold_nugget": "nugget", "amethyst": "crystals", "garnet": "crystals", "agate": "pebble", "crystal_lens": "lens", "stone_shingle": "shingle",
			"carved_stone_shingle": "shingle", "wooden_shingle": "shingle", "bark_shingle": "bark", "roast_joint": "joint", "charcoal": "charcoal", "fuel": "fuel",
			"wool_cloth": "bolt", "pitch": "pot_goo", "horn": "tusk", "leather_trousers": "garment", "leather_gloves": "garment", "straw_hat": "garment",
			"bronze_scale_shirt": "jerkin", "leather_belt": "strap", "parsnip": "carrot", "vegetable": "turnip", "fishing_bait": "bait", "whetstone": "whetstone",
			"wooden_snowshoes": "snowshoes", "iron_anvil_part": "anvil_stump", "steel_anvil_part": "anvil_stump"}

	for id in own_shapes:
		_check(str(BasicLook.entry(id).get("shape", "")) == str(own_shapes[id]), "%s is drawn as its own %s, not a block" % [id, own_shapes[id]])
		var own: Mesh = _look(id)
		var own_tris: int = _tris(own) if own != null else 0
		_check(own_tris > 12, "%s: %d triangles (more than a plain box)" % [id, own_tris])

		if str(own_shapes[id]) in ["pebble", "nugget", "crystals", "lens", "shingle", "whetstone", "snowshoes", "anvil_stump", "charcoal", "fruit_roll", "bolt", "bait", "silver_ore", "fuel"]:   # the new shapes; the others are older drawings
			_check(own_tris <= 300, "%s: %d triangles (a new shape, at most 300)" % [id, own_tris])

	# Look audit 3 Dec 2026 (Dave: "find bottles or images that do not look like what they're supposed to represent"): each of these drew another
	# item's look (a hide, the fishing rod, an ingot, the kit box, the crate or the grey lump); now its own, the new shapes under the 300 cap.
	var audit := {"whole_grouse": "whole", "whole_pheasant": "whole", "live_chicken": "whole", "whole_chicken": "whole", "live_rabbit": "whole", "young_rabbit": "whole", "live_pheasant": "whole", "live_grouse": "whole", "live_rooster": "whole", "live_pheasant_cock": "whole", "live_grouse_cock": "whole", "young_hen": "whole", "young_rooster": "whole", "young_pheasant_hen": "whole", "young_pheasant_cock": "whole", "young_grouse_hen": "whole", "young_grouse_cock": "whole", "chick": "whole", "pheasant_chick": "whole", "grouse_chick": "whole", "whole_rabbit": "whole", "whole_fox": "whole",
			"obsidian_knife": "knife", "stone_adze": "axe", "pit_cover": "pitkit", "pit_huge": "pitkit", "pit_spiked_huge": "pitkit", "amadou": "felt",
			"tinder_fungus": "cap", "gum": "pebble", "resin": "pebble", "burrs": "round_berries", "cactus_pads": "leaves", "charcoal_wood": "split_wood",
			"clay_pipe": "pipe", "wooden_pipe": "pipe", "copper_pipe": "pipe", "spyglass": "spyglass", "hook": "hook", "mangrove_propagules": "pods",
			"hinges": "hinge", "iron_band": "band"}

	for id in audit:
		_check(str(BasicLook.entry(id).get("shape", "")) == str(audit[id]), "%s is drawn as its own %s" % [id, audit[id]])
		var fixed: Mesh = _look(id)
		var fixed_tris: int = _tris(fixed) if fixed != null else 0
		_check(fixed_tris > 12 and (str(audit[id]) not in ["whole", "pitkit", "pipe", "spyglass", "hook", "hinge", "band", "felt"] or fixed_tris <= 300), "%s: %d triangles" % [id, fixed_tris])

	_check(_look("whole_grouse") != _look("bedroll"), "a whole grouse is not drawn as the bedroll")
	_check(_look("hook") != _look("toggle"), "a hook is not drawn as the toggle")
	_check(_tris(_look("whole_pheasant")) != _tris(_look("whole_grouse")), "a pheasant has its long tail and red face, not the grouse's drawing")
	_check(_look("whole_pheasant").get_aabb().size.x > _look("whole_grouse").get_aabb().size.x * 1.15, "a pheasant is longer than a grouse (its tail)")
	_check(_mean_colour(_look("charcoal_wood")).get_luminance() < 0.2, "charcoal wood reads black (luminance %.2f)" % _mean_colour(_look("charcoal_wood")).get_luminance())
	_check(_look("iron_bolt").get_aabb().size.x < _look("iron_arrow").get_aabb().size.x * 0.75, "a bolt is much shorter than an arrow")

	# Audit point 4 (3 Dec 2026): pairs drawn as one look. Each differs in shape, not only in size, so their icons differ too.
	_check(_tris(_look("wooden_lantern_dark")) != _tris(_look("wooden_lantern")) and _tris(_look("iron_lantern_dark")) != _tris(_look("iron_lantern")), "a dark lantern is drawn gone out, not as the lit one")
	_check(_look("stone_pickaxe").get_surface_count() == 1 and _tris(_look("stone_pickaxe")) != _tris(_look("iron_pickaxe")), "a stone pickaxe has its own knapped stone head, not the iron double pick on the shiny metal surface (Lane A 3 Dec 2026)")
	_check(_tris(_look("copper_axe")) != _tris(_look("stone_axe")), "a copper axe keeps the metal wedge head, only the stone axe has the knapped stone head")
	_check(_look("stone_saw").get_surface_count() == 1, "a stone saw has no metal blade")
	_check(_head_luminance(_look("stone_axe"), 0.2 * 1.1) < 0.18, "a stone axe head is dark knapped stone (luminance %.2f; Lane A 3 Dec 2026: pale grey like the iron head)" % _head_luminance(_look("stone_axe"), 0.2 * 1.1))
	var block_s: AABB = _look("wooden_block").get_aabb()
	var block_l: AABB = _look("wooden_block_large").get_aabb()
	_check(block_l.size.x / block_l.size.y > block_s.size.x / block_s.size.y * 1.4, "a large wooden block is longer for its girth than the small one")

	for tier in ["wooden", "iron"]:
		var plain: AABB = _look(tier + "_shovel").get_aabb()
		var big: AABB = _look(tier + "_shovel_large").get_aabb()
		var mid: AABB = _look(tier + "_shovel_medium").get_aabb()
		_check(big.size.z / big.size.x > mid.size.z / mid.size.x and mid.size.z / mid.size.x > plain.size.z / plain.size.x * 1.1, "a %s shovel's blade is broader for each size up" % tier)
	_check(_look("stone_adze") != _look("stone_axe"), "the stone adze is not the stone axe")
	var adze_box: AABB = _look("stone_adze").get_aabb()
	var axe_box: AABB = _look("stone_axe").get_aabb()
	_check(adze_box.size.y > axe_box.size.y * 1.3, "the adze's edge stands across the haft (%.2f high, the axe %.2f)" % [adze_box.size.y, axe_box.size.y])

	for pair in [["iron_battleaxe", "iron_axe"], ["steel_greataxe", "steel_axe"], ["iron_greatsword", "iron_shortsword"], ["steel_warhammer", "steel_hammer"],
			["steel_maul", "steel_hammer"], ["iron_lance", "iron_spear"], ["iron_pike", "iron_spear"], ["iron_bolt", "iron_arrow"], ["wooden_bolt", "wooden_arrow"],
			["iron_buckler", "iron_shield"], ["meat_skewer", "meatballs"]]:
		var first: Mesh = _look(str(pair[0]))
		var second: Mesh = _look(str(pair[1]))
		_check(first != null and second != null and _tris(first) != _tris(second), "a %s is drawn differently from a %s (%d and %d triangles)" % [pair[0], pair[1], _tris(first) if first != null else 0, _tris(second) if second != null else 0])

	# Seeds (Dave 3 Dec 2026): no seed draws the chunk; the kinds of seed as the seed icons draw them, the new seed shapes under the 300 triangle cap.
	var seed_kinds := {"maple_keys": "keys", "acacia_pods": "pods", "wardpine_seed": "cones", "plum_seed": "pits", "willow_seeds": "fluff", "witness_tree_seed": "nut",
			"apple_early_seed": "seedpile", "nettle_seed": "seedpile", "parsnip_seeds": "seedpile"}

	for id in seed_kinds:
		_check(str(BasicLook.entry(id).get("shape", "")) == str(seed_kinds[id]), "%s is drawn as %s" % [id, seed_kinds[id]])
		var seed_mesh: Mesh = _look(id)
		var seed_tris: int = _tris(seed_mesh) if seed_mesh != null else 0
		_check(seed_tris > 12 and (str(seed_kinds[id]) in ["nut", "seedpile"] or seed_tris <= 300), "%s: %d triangles" % [id, seed_tris])

	# Kits and the mug (3 Dec 2026): their own looks, not the kit box or a lump; the new shapes under the 300 triangle cap.
	var own_kits := {"fish_trap": "creel", "bird_trap": "parcel", "rope_net": "net", "copper_tap": "tap", "copper_drip_head": "tap", "mug": "jug"}

	for id in own_kits:
		_check(str(BasicLook.entry(id).get("shape", "")) == str(own_kits[id]), "%s is drawn as %s, not the kit box" % [id, own_kits[id]])
		var kit_mesh: Mesh = _look(id)
		var kit_tris: int = _tris(kit_mesh) if kit_mesh != null else 0
		_check(kit_tris > 12 and (str(own_kits[id]) not in ["creel", "tap"] or kit_tris <= 300), "%s: %d triangles" % [id, kit_tris])

	# A built piece carried loose is a small bundle of what it builds, cheap (one shared mesh per family and tint, at most 300 triangles), never the crate.
	var loose := {"stone_wall": "masonry", "thatch_roof": "planks", "log_window": "planks", "chest": "plankchest", "feather_bed": "featherbed", "workbench": "trestle",
			"chair": "plankbench", "kiln": "masonry", "cooking_pot": "pot", "saw_mill": "sawmill", "snare_trap": "snare", "standing_torch": "prop", "wood_fence": "prop",
			"wardrobe": "plankchest", "large_forge": "masonry", "small_wagon": "sawmill", "oil_press": "trestle", "flower_pot": "pot"}

	for id in loose:
		var fam: String = BasicLook.loose_family(id)
		_check(fam == str(loose[id]), "a loose %s is drawn as a %s bundle (got %s)" % [id, loose[id], fam])
		var loose_tris: int = _tris(BasicLook.loose_structure_mesh(id))
		_check(loose_tris > 12 and loose_tris <= 300, "a loose %s: %d triangles (at most 300)" % [id, loose_tris])

	_check(BasicLook.loose_structure_mesh("chest") == BasicLook.loose_structure_mesh("plank_chest"), "loose pieces of one family and tint share one mesh")

	# Lane A loose bake (3 Dec 2026): bundles that shared one look get one telling piece each, and the campfire kit is under the cap.
	for pair in [["log_window", "log_wall"], ["wardrobe", "chest"], ["kiln", "stone_wall"], ["smelter", "kiln"], ["wood_fence", "standing_torch"], ["workbench", "table"], ["loom", "table"], ["loom", "workbench"]]:
		_check(BasicLook.loose_structure_mesh(str(pair[0])) != BasicLook.loose_structure_mesh(str(pair[1])), "a loose %s does not look like a loose %s" % pair)

	for id in ["wardrobe", "smelter", "wood_fence", "standing_torch", "workbench", "loom"]:
		var extra_tris: int = _tris(BasicLook.loose_structure_mesh(id))
		_check(extra_tris <= 300, "a loose %s: %d triangles (at most 300)" % [id, extra_tris])

	var fire_tris: int = _tris(_look("campfire_kit"))
	_check(fire_tris > 12 and fire_tris <= 300, "campfire_kit: %d triangles (at most 300)" % fire_tris)

	# Placeholder looks 5c (bags): each is drawn as its own kind of bag, the new kinds under the 300 triangle cap.
	var bag_kinds := {"fibre_shoulder_bag": "shoulder_bag", "leather_satchel": "satchel", "belt_pouch": "pouch", "tool_roll": "tool_roll", "wooden_pack_frame": "pack_frame",
			"weapon_scabbard": "scabbard", "utility_bandolier": "bandolier", "travellers_rucksack": "", "wicker_pack_basket": ""}

	for id in bag_kinds:
		var row: Dictionary = BasicLook.entry(id)
		var want: String = str(bag_kinds[id])
		_check(str(row.get("shape", "chunk")) != "chunk" and (want == "" or (str(row.get("shape", "")) == "bag" and (row.get("bits", []) as Array).has(want))), "%s is drawn as a bag (%s)" % [id, want])
		var bag: Mesh = _look(id)
		var tris: int = _tris(bag) if bag != null else 0

		if want != "":                                                                                                       # the retired rucksack and pack basket reuse older drawings
			_check(tris > 12 and tris <= 300, "%s: %d triangles (more than a plain box, at most 300)" % [id, tris])

	_check(_look("weapon_scabbard").get_aabb().size.x > 0.7, "the scabbard is sword length (%.2f m)" % _look("weapon_scabbard").get_aabb().size.x)
	_check(_look("weapon_scabbard").get_surface_count() == 2, "the scabbard has brass fittings on a metal surface")
	_check(_look("belt_pouch").get_aabb().size.x < _look("leather_satchel").get_aabb().size.x, "a belt pouch is smaller than a satchel")

	# Placeholder looks 5d (horse tack, harness, cart parts): each names its piece, stays under the 300 triangle cap, and metal fittings sit on a metal surface.
	var tack_kinds := {"rope_halter": "halter", "leather_bridle": "bridle", "riding_saddle": "saddle", "travellers_saddle": "travellers_saddle", "war_saddle": "war_saddle",
			"pack_saddle": "pack_saddle", "leather_saddlebags": "saddlebags", "wicker_panniers": "panniers", "cargo_lashings": "lashings", "light_draft_harness": "breastcollar",
			"heavy_collar_harness": "collar", "double_draft_harness": "double_harness", "double_ox_yoke": "ox_yoke", "iron_horseshoes": "horseshoes", "padded_horse_blanket": "blanket",
			"feedbag": "feedbag", "grooming_kit": "grooming", "padded_barding": "barding", "iron_mail_barding": "barding", "steel_plate_barding": "barding", "riding_boots": "boots",
			"wooden_cart_wheel": "wheel", "axle": "axle", "reinforced_wagon_wheel": "board_wheel"}

	for id in tack_kinds:
		var row: Dictionary = BasicLook.entry(id)
		_check(str(row.get("shape", "chunk")) in ["tack", "garment"] and (row.get("bits", []) as Array).has(tack_kinds[id]), "%s is drawn as a %s" % [id, tack_kinds[id]])
		var piece: Mesh = _look(id)
		var tris: int = _tris(piece) if piece != null else 0
		_check(tris > 12 and tris <= 300, "%s: %d triangles (more than a plain box, at most 300)" % [id, tris])

	for id in ["riding_saddle", "leather_bridle", "wooden_cart_wheel", "reinforced_wagon_wheel", "iron_mail_barding"]:
		var fitted: Mesh = _look(id)
		_check(fitted != null and fitted.get_surface_count() == 2, "%s has its iron on a metal surface" % id)

	_check(_look("padded_barding").get_surface_count() == 1, "padded barding is all cloth, no metal surface")
	_check(_mean_colour(_look("steel_plate_barding")).get_luminance() > _mean_colour(_look("iron_mail_barding")).get_luminance(), "steel plate barding is lighter than iron mail")
	_check(_look("reinforced_wagon_wheel").get_aabb().size.x > 0.9 and _look("wooden_cart_wheel").get_aabb().size.x > 0.9, "the wheels are about a metre across")
	_check(_look("war_saddle").get_aabb().size.y > _look("riding_saddle").get_aabb().size.y, "a war saddle has a taller pommel and cantle than a riding saddle")
	_check(_look("riding_boots").get_aabb().size.y > _look("riding_boots").get_aabb().size.x * 1.3, "riding boots stand up, their shafts to the knee (3 Dec 2026 audit: stacked blocks)")

	# Placeholder looks 5e and 5f (food, cooking gear, the work tables, thread): none draws the grey chunk; the new dish kinds, cookware and packed tables stay under 300 triangles.
	var food_ids: Array = ["unbaked_flatbread", "unbaked_rye_flatbread", "unbaked_garlic_flatbread", "unbaked_honey_loaf", "unbaked_trail_bread", "unbaked_oatcakes", "unbaked_chestnut_cakes",
			"unbaked_apple_pie", "unbaked_fish_pie", "unbaked_venison_pie", "uncooked_sausages", "uncooked_meat_skewers", "uncooked_mushroom_skewers", "uncooked_crab_cakes",
			"banana_fritter_batter", "uncooked_meatballs", "smoked_meat", "dried_mushrooms", "seafood_platter", "roast_platter", "mixed_grill_platter", "charcuterie_board",
			"harvest_platter", "tavern_supper_board", "breakfast_platter", "dessert_platter", "ploughmans_board", "food_preparation_table", "leatherworking_table", "tailors_table",
			"fireplace_cooking_crane", "clay_griddle", "campfire_roasting_spit", "iron_grill_grate", "iron_frying_pan", "iron_cauldron", "thread"]
	var capped_kinds: Array = ["dough", "links", "platter", "board"]

	for id in food_ids:
		var row: Dictionary = BasicLook.entry(id)
		var food_shape: String = str(row.get("shape", "chunk"))
		_check(food_shape != "chunk", "%s has a look of its own (%s)" % [id, food_shape])
		var food_mesh: Mesh = _look(id)
		_check(food_mesh != null and food_mesh.get_surface_count() > 0, "%s builds a mesh" % id)
		var bits: Array = row.get("bits", [])

		if food_mesh != null and (food_shape in ["cookware", "bench_pack"] or (food_shape == "dish" and bits.size() > 0 and str(bits[0]) in capped_kinds)):
			var tris: int = _tris(food_mesh)
			_check(tris > 12 and tris <= 300, "%s: %d triangles (more than a plain box, at most 300)" % [id, tris])

	for id in ["fireplace_cooking_crane", "campfire_roasting_spit", "iron_grill_grate", "iron_frying_pan", "iron_cauldron"]:
		_check(str(BasicLook.entry(id).get("shape", "")) == "cookware" and (BasicLook.entry(id).get("bits", []) as Array).has("iron"), "%s is iron cookware" % id)

	_check(_look("iron_grill_grate").get_surface_count() == 1, "the grill grate is all iron (one metal surface)")
	_check(_look("clay_griddle").get_surface_count() == 1, "the clay griddle has no metal")
	_check(_look("ploughmans_board").get_aabb().size.x > _look("ploughmans_board").get_aabb().size.z * 1.4, "a serving board is long, with a handle")
	_check(_mean_colour(_look("unbaked_apple_pie")).get_luminance() > _mean_colour(_look("apple_pie")).get_luminance(), "an unbaked pie is paler than a baked one")

	# Lane A pictures 22 Nov (fix forward): straight sword tips meet in a point, plate and brigandine read as armour, greaves, sabatons and chausses have shapes of their own.
	for id in ["iron_shortsword", "steel_shortsword", "iron_greatsword", "steel_greatsword", "steel_rapier"]:
		var blade: Mesh = _look(id)
		var tip_w: float = _z_width(blade, blade.get_aabb().end.x - 0.012, INF)
		var body_w: float = _z_width(blade, 0.0, blade.get_aabb().end.x - 0.06)                                     # the blade and the back of the tip, past the guard
		_check(tip_w < body_w * 0.75, "%s: the blade ends in a point, not a fork (%.3f m wide at the tip, %.3f mid-blade)" % [id, tip_w, body_w])

	_check((BasicLook.entry("iron_brigandine").get("bits", []) as Array).has("brigandine") and _look("iron_brigandine").get_surface_count() == 2, "the brigandine is cloth with riveted iron (a metal surface)")
	_check(_look("steel_plate_harness").get_aabb().size.x > _look("iron_breastplate").get_aabb().size.x + 0.15, "a full harness lays out pauldrons and vambraces beside the cuirass")

	for id in ["bronze_greaves", "iron_greaves", "steel_greaves", "iron_sabatons", "steel_sabatons", "iron_mail_chausses"]:
		var want_kind: String = "chausses" if id.ends_with("chausses") else ("sabatons" if id.ends_with("sabatons") else "greaves")
		_check((BasicLook.entry(id).get("bits", []) as Array).has(want_kind), "%s is drawn as %s" % [id, want_kind])
		_check(_look(id).get_surface_count() == 2, "%s has its metal on a metal surface and leather straps apart" % id)

	_check(_look("iron_greaves").get_aabb().size.z > _look("iron_sabatons").get_aabb().size.z, "greaves are longer than sabatons")

	# The picture checker's held sweep (26 Nov 2026): these ten were held as the grey box on a stick (a "hammer"); each is held as its own look now,
	# for the player and for others (held_item.gd holds_plain_look, player_view.gd held_model). A shape with its own hand pose keeps it.
	var items: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/items.json")) as Dictionary).get("items", {})

	for id in ["bone_club", "campfire_roasting_spit", "clay_griddle", "heavy_crossbow", "iron_grill_grate", "light_crossbow", "sewing_needle", "sling", "whetstone"]:   # not the retired stone wedge: its look is a flat wedge, longest across
		var kind: String = str((items.get(id, {}) as Dictionary).get("kind", ""))
		_check(HeldItem.holds_plain_look(id, kind), "%s (%s) is held as its own look, not the grey stick" % [id, kind])
		var node: Node3D = HeldItem.look_tool_node(id)
		var held_mesh: MeshInstance3D = node.get_child(0) as MeshInstance3D
		var long_axis: Vector3 = held_mesh.basis * Vector3(held_mesh.mesh.get_aabb().size.x, 0.0, 0.0)
		var box: Vector3 = held_mesh.mesh.get_aabb().size
		_check(box.x >= 0.8 * maxf(box.y, box.z), "%s: its mesh is longest along x, the axis laid along the hand (%s)" % [id, box])
		_check(node.has_meta("grip_y") and long_axis.length() <= HeldItem.HELD_LOOK_MAX_M + 0.001 and absf(long_axis.normalized().y) > 0.99, "%s lies along the hand's +Y, at most %.1f m (%.2f m)" % [id, HeldItem.HELD_LOOK_MAX_M, long_axis.length()])
		node.free()

	_check(not HeldItem.holds_plain_look("bucket", "container") and not HeldItem.holds_plain_look("clay_pot", "container"), "a bucket or pot is not laid along the hand (it stands up along its mesh +Y)")
	_check(not HeldItem.holds_plain_look("iron_axe", "tool") and not HeldItem.holds_plain_look("stone", "material"), "an axe keeps its own hand pose; a stone in hand is not a held tool look")

	# Metal sickles: no pale flint teeth (they read as white specks); the plain sickle keeps them.
	var plain_n: int = 0

	for surface in _look("sickle").get_surface_count():
		plain_n += (_look("sickle").surface_get_arrays(surface)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()

	for id in ["copper_sickle", "bronze_sickle", "iron_sickle", "steel_sickle"]:
		var n: int = 0

		for surface in _look(id).get_surface_count():
			n += (_look(id).surface_get_arrays(surface)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()

		_check(n < plain_n, "%s has no flint teeth (%d vertices, the plain sickle %d)" % [id, n, plain_n])

	# Third-person carry (BugsList 181): an axe, hammer, pick or mace hangs head-down outside the leg, its head no more than THIRD_HANG_DROP_M
	# below the hand; a blade points forward and a little down; all turn out to +X (the body's right, away from the thigh).
	var table: Variant = ItemTable.load_default()

	for row in [["stone_axe", "axe"], ["iron_axe", "axe"], ["stone_hammer", "hammer"], ["iron_pickaxe", "pick"], ["stone_mace", "mace"], ["iron_warhammer", "hammer"], ["steel_greataxe", "axe"], ["iron_shortsword", "sword"], ["iron_knife", "knife"], ["iron_sickle", "sickle"], ["copper_shovel", "shovel"], ["steel_shovel_large", "shovel"]]:
		var id: String = str(row[0])
		var carry_class: String = HeldItem.third_carry(id, str(table.entry(id).get("tool_class", "")))
		var node: Node3D = HeldItem.look_tool_node(id)
		HeldItem.third_hold(node, "", carry_class)
		var head_dir: Vector3 = node.basis * Vector3.UP
		var reach: float = node.position.length() + float(node.get_meta("head_m", 0.0))
		var head_end: Vector3 = node.basis * Vector3(0.0, reach, 0.0)
		print("%s carry_class %s: head %s, end %.2f m below the hand, %.2f out" % [id, carry_class, head_dir, -head_end.z, head_end.x])
		_check(carry_class == str(row[1]), "%s carries as %s (%s)" % [id, row[1], carry_class])
		_check(head_dir.x > 0.04 and head_dir.y > 0.2, "%s: the head points forward and out from the thigh (%s)" % [id, head_dir])

		if carry_class in HeldItem.THIRD_HANG_CARRIES:
			_check(-head_end.z <= HeldItem.THIRD_HANG_DROP_M + 0.01 and head_dir.z < -0.25, "%s hangs head-down, the head %.2f m below the hand (at most %.2f)" % [id, -head_end.z, HeldItem.THIRD_HANG_DROP_M])
		else:
			_check(head_dir.z < 0.0 and head_dir.z > -0.4, "%s points forward and only slightly down (%.2f)" % [id, head_dir.z])

		node.free()

	_check(HeldItem.third_hang_turn(0.3) * Vector3.UP == HeldItem.third_hang_turn(0.5) * Vector3.UP and (HeldItem.third_hang_turn(0.3) * Vector3.UP).z < -0.9, "a short tool hangs %.0f degrees forward of straight down" % HeldItem.THIRD_HANG_FWD_DEG)

	print("tool looks: %d failures" % failures)

	for id in ["spear", "wooden_spear", "fishing_rod", "wooden_pin"]:                                                  # spears, the fishing rod and the pin
		var tool_mesh: Mesh = _look(id)
		var tool_tris: int = 0

		for si in tool_mesh.get_surface_count():
			tool_tris += int(float((tool_mesh.surface_get_arrays(si)[Mesh.ARRAY_INDEX] as PackedInt32Array).size()) / 3.0)

		_check(tool_tris >= 100 and tool_tris <= 1200, id + ": %d triangles" % tool_tris)

	_check(_look("spear").get_aabb().size.x > 1.1 and _look("spear").get_aabb().size.x < 1.4, "spear: about 1.3 m")
	_check(_look("spear").get_surface_count() == 1, "stone spear: a matt knapped stone point, no metal surface (Kathleen 3 Nov: the item is the Stone spear)")
	_check(_look("wooden_spear").get_surface_count() == 1, "wooden spear: one plain surface")
	_check(_look("fishing_rod").get_aabb().size.x > 1.5 and _look("fishing_rod").get_aabb().size.x < 1.7, "fishing rod: about 1.6 m")
	_check(_look("wooden_pin").get_aabb().size.x < 0.15, "wooden pin: a short peg")


	for id in ["wooden_shovel", "stone_shovel_medium", "iron_shovel_large"]:                                              # the blade plate is present at every size (not collapsed or missing)
		var plate_mesh: Mesh = _look(id)
		var plate_scale: float = float(BasicLook.entry(id).get("size", 1.0))
		var plate_tris: int = 0
		var lo: Vector3 = Vector3(1e9, 1e9, 1e9)
		var hi: Vector3 = Vector3(-1e9, -1e9, -1e9)

		for si in plate_mesh.get_surface_count():
			var arrays: Array = plate_mesh.surface_get_arrays(si)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]

			for k in range(0, idx.size(), 3):
				var c: Vector3 = (verts[idx[k]] + verts[idx[k + 1]] + verts[idx[k + 2]]) / 3.0

				if c.x > 0.5 * plate_scale and absf(c.z) > 0.03 * plate_scale:      # the plate beyond the socket
					plate_tris += 1

			for v in verts:
				if v.x > 0.5 * plate_scale:
					lo = lo.min(v)
					hi = hi.max(v)

		print("plate ", id, ": ", plate_tris, " triangles beyond the socket, aabb size ", hi - lo)
		_check(plate_tris > 100, id + ": the blade plate has %d triangles beyond the socket" % plate_tris)
		_check(hi.z - lo.z > 0.17 * plate_scale and hi.x - lo.x > 0.2 * plate_scale and hi.y - lo.y > 0.008 * plate_scale, id + ": the plate is %.3f wide, %.3f long, %.3f deep" % [(hi.z - lo.z) / plate_scale, (hi.x - lo.x) / plate_scale, (hi.y - lo.y) / plate_scale])


	for id in ["wooden_bow", "wooden_arrow", "stone_arrow", "quiver"]:                                                 # bow, arrows and quiver (items 269-272)
		var bow_mesh: Mesh = _look(id)
		var bow_tris: int = 0

		for si in bow_mesh.get_surface_count():
			bow_tris += int(float((bow_mesh.surface_get_arrays(si)[Mesh.ARRAY_INDEX] as PackedInt32Array).size()) / 3.0)

		_check(bow_tris >= 100 and bow_tris <= 1200, id + ": %d triangles" % bow_tris)

	# Dave 10 Nov 2026: a simple homemade self bow is about the archer's height, 1.6 to 1.8 m nock to nock; braced about 16 cm string to grip.
	var bow_box: AABB = _look("wooden_bow").get_aabb()
	_check(bow_box.size.x > 1.65 and bow_box.size.x < 1.8, "wooden bow: %.2f m nock to nock (a self bow, 1.6 to 1.8 m)" % bow_box.size.x)
	_check(bow_box.size.z > 0.15 and bow_box.size.z < 0.22, "wooden bow: braced %.2f m deep (string to grip about 16 cm)" % bow_box.size.z)
	# Real size (Dave 10 Nov 2026: the bow was too small): the arrows were drawn at 0.55 of their 0.7 m from the days held looks were enlarged 1.8x.
	_check(_look("wooden_arrow").get_aabb().size.x > 0.65 and _look("wooden_arrow").get_aabb().size.x < 0.76, "wooden arrow: about 0.7 m at real size")
	_check(_look("stone_arrow").get_aabb().size.x > 0.65 and _look("stone_arrow").get_aabb().size.x < 0.76, "stone arrow: about 0.7 m at real size")
	# In hand (#2298 Lane A, 6 Dec 2026: the stone arrow model read as a club): only the built arrow's hairline shaft is drawn twice as thick; a model is drawn as made.
	for id in ["wooden_arrow", "stone_arrow", "iron_arrow"]:
		var held_arrow: Node3D = HeldItem.look_tool_node(id)
		var thick: float = (held_arrow.get_child(0) as MeshInstance3D).basis.get_scale().y
		held_arrow.free()
		_check(absf(thick - (1.0 if BasicLook.entry(id).has("model") else 2.0)) < 0.01, "%s in hand: shaft drawn x%.1f thick (%s)" % [id, thick, "model" if BasicLook.entry(id).has("model") else "built look"])

	quit(1 if failures > 0 else 0)


# The y extent of the vertices with x above `from_x` (an x window of `window` when it is small) and |z| below `z_limit`: how thick the blade is there.
func _y_extent(mesh: Mesh, from_x: float, window: float, z_limit: float) -> float:
	var low: float = 1e9
	var high: float = -1e9

	for surface in mesh.get_surface_count():
		for v in (mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
			if (v.x > from_x if window >= 1.0 else absf(v.x - from_x) < window) and absf(v.z) <= (z_limit if z_limit < 1.0 else 1e9):
				low = minf(low, v.y)
				high = maxf(high, v.y)

	return high - low


# Along the blade (the front 55 percent), in 20 slices: x = vertices within 8 percent of the blade depth of the slice's +z edge, y = of its -z edge. The teeth
# make the toothed edge much denser than the plain spine.
func _blade_edges(mesh: Mesh, box: AABB) -> Vector2i:
	var verts: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var from_x: float = box.position.x + 0.4 * box.size.x
	var step: float = 0.55 * box.size.x / 20.0
	var depth: float = box.size.z
	var slices: Array = []
	slices.resize(20)

	for k in 20:
		slices[k] = []

	for v in verts:
		var k: int = int(floorf((v.x - from_x) / step))

		if k >= 0 and k < 20:
			slices[k].append(v.z)

	var counts: Vector2i = Vector2i.ZERO

	for slice in slices:
		if slice.is_empty():
			continue

		var top: float = slice.max()
		var bottom: float = slice.min()

		for z in slice:
			counts.x += 1 if z > top - 0.08 * depth else 0
			counts.y += 1 if z < bottom + 0.08 * depth else 0

	return counts


func _tris(mesh: Mesh) -> int:
	var count: int = 0

	for surface in mesh.get_surface_count():
		count += int((mesh.surface_get_arrays(surface)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3.0)

	return count


# The surface area of the triangles whose middles lie beyond `at` along x (toward +x when `up`, else toward -x).
func _area_beyond(mesh: Mesh, at: float, up: bool) -> float:
	var faces: PackedVector3Array = mesh.get_faces()
	var total: float = 0.0

	for i in range(0, faces.size(), 3):
		var middle: float = (faces[i].x + faces[i + 1].x + faces[i + 2].x) / 3.0

		if (middle > at) if up else (middle < at):
			total += 0.5 * (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i]).length()

	return total


# The z extent of the vertices whose x is within `within` of `at`.
func _width_near(mesh: Mesh, at: float, within: float = 0.02) -> float:
	var low: float = 1e9
	var high: float = -1e9

	for surface in mesh.get_surface_count():
		for v in (mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
			if absf(v.x - at) < within:
				low = minf(low, v.z)
				high = maxf(high, v.z)

	return high - low


# The mean vertex colour luminance of a tool's head: the vertices past `from_x` along the haft and off it (|z| over 3 cm, past the lashing).
func _head_luminance(mesh: Mesh, from_x: float) -> float:
	var sum: float = 0.0
	var count: int = 0

	for surface in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(surface)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR]

		for i in verts.size():
			if verts[i].x > from_x and absf(verts[i].z) > 0.03 * 1.1 * 2.0:
				sum += cols[i].get_luminance()
				count += 1

	return sum / float(maxi(count, 1))


# The mean vertex colour of every surface of a mesh.
func _mean_colour(mesh: Mesh) -> Color:
	var sum: Color = Color(0, 0, 0, 0)
	var count: int = 0

	for surface in mesh.get_surface_count():
		for c in (mesh.surface_get_arrays(surface)[Mesh.ARRAY_COLOR] as PackedColorArray):
			sum += c
			count += 1

	return sum / float(maxi(count, 1))


# The width (z) of a mesh over the vertices with x between from_x and to_x: a pointed blade is narrow at its end, a forked one wide.
func _z_width(mesh: Mesh, from_x: float, to_x: float) -> float:
	var low: float = INF
	var high: float = -INF

	for surface in mesh.get_surface_count():
		for v in (mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
			if v.x >= from_x and v.x <= to_x:
				low = minf(low, v.z)
				high = maxf(high, v.z)

	return maxf(high - low, 0.0)


# A look's procedural shape: a starter tool's stand-in (its row's shape, colour, size and bits; drawn while its model is missing), any other item's look as drawn.
func _look(id: String) -> Mesh:
	if id not in STARTER_MODELS and ModelFiles.held_look(id).is_empty():   # the metal tools' approved models (data/look/model_files.json), once imported, are not these shapes
		return BasicLook.mesh_for(id)

	var def: Dictionary = BasicLook.base_entry(id)
	return BasicLook.mesh(str(def.get("shape", "")), Color.html(str(def.get("color", "#808080"))), float(def.get("size", 1.0)), def.get("bits", []))
