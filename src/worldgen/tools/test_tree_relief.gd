extends SceneTree

# World looks W5 (WORLD_LOOKS_PLAN.md 4.3): photo bark and leaf cards with normal maps. Checks that every bark and leaf material gets its normal
# map, that the normal maps switch off on Low (the GTX 1050 Ti rule) and on at Medium, that pines and spruces wear the pine bark and oaks do not,
# and that the textures keep their sizes (never smaller than before: NEVER downgrade models or textures).
#   godot --headless --path . --script res://src/worldgen/tools/test_tree_relief.gd

const FloraView := preload("res://src/flora/flora_view.gd")
const TreeBuilder := preload("res://src/flora/tree_builder.gd")
const InventoryView := preload("res://src/client/inventory_view.gd")

var _failures: int = 0


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	_failures += 0 if ok else 1


func _entry(rows: Array, tree_name: String) -> Dictionary:
	for row in rows:
		if str(row.get("name", "")) == tree_name:
			return row

	return {}


func _init() -> void:
	var constants: Dictionary = (load("res://src/flora/flora_view.gd") as Script).get_script_constant_map()

	var bark: String = str(constants.get("BARK_SHADER", ""))
	_check(bark.contains("uniform float bump = 0.0;") and bark.contains("vec3 relief("), "BARK_SHADER has the relief (bump 0 by default)")
	_check(bark.contains("if (bump > 0.0)"), "BARK_SHADER reads the normal map only when bump > 0")
	var foliage: String = str(constants.get("FOLIAGE_SHADER", ""))
	_check(foliage.contains("uniform float bump = 0.0;") and foliage.contains("vec3 relief_d("), "FOLIAGE_SHADER has the relief (bump 0 by default)")
	_check(foliage.contains("float near = bump *") and foliage.contains("if (near > 0.0)"), "FOLIAGE_SHADER reads the normal map only when bump > 0 and the card is within RELIEF_FAR")
	_check(foliage.find("vec3 dp1 = dFdx(VERTEX);") > 0 and foliage.find("vec3 dp1 = dFdx(VERTEX);") < foliage.find("if (near > 0.0)") and foliage.contains("textureGrad(leaf_normal"), "the leaf slopes are taken outside the distance branch; the map read inside it uses them")
	_check(foliage.find("if (mip_keep > 0.0 || bump > 0.0)") > 0 and foliage.find("if (mip_keep > 0.0 || bump > 0.0)") < foliage.find("vec2 duv1 = dFdx(UV);"), "W5 Ultra cost: only the W5 cards (uniform test) take screen slopes; the older cards pay nothing")
	_check(bark.find("vec3 dp1 = dFdx(VERTEX);") > 0 and bark.find("vec3 dp1 = dFdx(VERTEX);") < bark.find("if (near > 0.0)") and bark.contains("textureGrad(bark_normal"), "the bark slopes are taken outside the distance branch; the map read inside it uses them")
	_check(foliage.contains("const float RELIEF_FAR = 20.0;") and bark.contains("const float BARK_RELIEF_FAR = 30.0;"), "W5 Ultra cost: leaf relief stops at 20 m, bark relief at 30 m")
	_check(bool(constants.has("NO_RELIEF_ARG")), "Lane A A/B switch --no-tree-relief exists")
	_check(foliage.find("n = relief_d(") > 0 and foliage.find("n = relief_d(") < foliage.find("discard;"), "the leaf relief (screen slopes) comes before the discard")
	_check(foliage.contains("uniform float mip_keep = 0.0;") and foliage.find("t.a *= 1.0 + level * mip_keep;") > 0 and foliage.find("t.a *= 1.0 + level * mip_keep;") < foliage.find("discard;"), "far cards keep their cover: the alpha rises by mip level before the cut")
	var mip_keep: Array = constants.get("LEAF_MIPMAPS", [])
	var files: Dictionary = {"broad": "leaf_broad", "conifer": "leaf_conifer", "palm": "leaf_palm", "oak": "leaf_oak", "willow": "leaf_willow", "rowan": "leaf_rowan", "maple": "leaf_maple"}
	var mipped: bool = not mip_keep.is_empty()

	for card in mip_keep:
		var text: String = FileAccess.get_file_as_string("res://assets/trees/%s.png.import" % files.get(card, "?"))
		mipped = mipped and text.contains("mipmaps/generate=true")

	_check(mipped, "every card with mip_keep is imported with mipmaps (%d cards)" % mip_keep.size())

	for shader_name in ["FOLIAGE_SHADER", "BARK_SHADER"]:
		_check(str(constants.get(shader_name, "")).contains("float s = sign(dot(dp1, p2));"), "%s turns the frame by the screen's handedness" % shader_name)

	# Sizes: the new bark 512x1024, the new leaf cards 512, each with a normal map of the same size (W5 round 3: only these are new).
	var sizes: Dictionary = {
		"bark": Vector2i(512, 1024), "bark_pine": Vector2i(512, 1024),
		"leaf_oak": Vector2i(512, 512), "leaf_maple": Vector2i(512, 512),
	}
	# The older pictures the game keeps (round 3) have no normal map and no mipmaps, so no shader reads a map that does not match them.
	for kept in ["leaf_broad", "leaf_conifer", "leaf_palm", "leaf_willow", "leaf_rowan", "twig_birch", "bark_birch", "bark_smooth"]:
		_check(not FileAccess.file_exists("res://assets/trees/%s_normal.png" % kept), "%s has no normal map (older picture kept)" % kept)
		_check(not FileAccess.get_file_as_string("res://assets/trees/%s.png.import" % kept).contains("mipmaps/generate=true"), "%s has no mipmaps (older picture kept)" % kept)

	for tex_name in sizes:
		for suffix in ["", "_normal"]:
			var tex: Texture2D = FloraView._load_texture("res://assets/trees/%s%s.png" % [tex_name, suffix])
			var got: Vector2i = Vector2i(tex.get_width(), tex.get_height()) if tex != null else Vector2i.ZERO
			_check(got == sizes[tex_name], "%s%s.png is %dx%d (%dx%d)" % [tex_name, suffix, sizes[tex_name].x, sizes[tex_name].y, got.x, got.y])

	# Materials: each bark and each card with a map gets it; Low turns the relief off, Medium on.
	var view = FloraView.new()
	view._make_tree_materials()

	for key in FloraView.BARK_RELIEF:
		var material: ShaderMaterial = view._tree_materials.get(key) as ShaderMaterial
		_check(material != null and material.get_shader_parameter("bark_normal") is Texture2D, "%s has its bark normal map" % key)

	for key in FloraView.LEAF_NORMALS:
		var material: ShaderMaterial = view._tree_materials.get(key) as ShaderMaterial
		_check(material != null and material.get_shader_parameter("leaf_normal") is Texture2D, "%s card has its normal map" % key)

	view.set_quality(0)
	var low_off: bool = true

	for key in view._tree_materials:
		var material: ShaderMaterial = view._tree_materials[key] as ShaderMaterial

		if material != null and material.get_shader_parameter("bump") != null:
			low_off = low_off and float(material.get_shader_parameter("bump")) == 0.0

	_check(low_off, "Low: every bump is 0 (no normal map reads)")
	view.set_quality(1)
	var med_on: bool = true

	for key in FloraView.BARK_RELIEF.keys() + FloraView.LEAF_NORMALS:
		var material: ShaderMaterial = view._tree_materials.get(key) as ShaderMaterial
		med_on = med_on and material != null and float(material.get_shader_parameter("bump")) > 0.0

	_check(med_on, "Medium: every bark and mapped leaf card has bump > 0")
	var fern: ShaderMaterial = view._tree_materials.get("fern") as ShaderMaterial
	_check(fern != null and float(fern.get_shader_parameter("bump") if fern.get_shader_parameter("bump") != null else 0.0) == 0.0, "a card with no normal map (fern) keeps bump 0")

	# Pine bark: the pines and spruces draw their trunks with it; the oak keeps the rough bark.
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json"))
	var rows: Array = parsed["entries"] if parsed is Dictionary else []
	var pine: Material = view._tree_materials["pine_bark"]
	var rough: Material = view._tree_materials["bark"]

	for tree_name in ["scots_pine", "spruce", "oak"]:
		var entry: Dictionary = _entry(rows, tree_name)
		_check(not entry.is_empty(), "%s is a flora.json species" % tree_name)

		if entry.is_empty():
			continue

		var on_pine: bool = false
		var on_rough: bool = false

		for surface in TreeBuilder.build_surfaces(entry, 12.0, 0, false, view._tree_materials):
			on_pine = on_pine or surface[1] == pine
			on_rough = on_rough or surface[1] == rough

		if tree_name == "oak":
			_check(on_rough and not on_pine, "oak: rough bark, no pine bark")
		else:
			_check(on_pine and not on_rough, "%s: pine bark, no rough-bark surface (same draw count as before)" % tree_name)

	# Felled trunks, stumps and logs (coordinator 1 Jan 2027: a log matches the tree it came from): the same bark, normal map and Low rule.
	var inv = InventoryView.new()
	view.set_quality(2)

	for pair in [["scots_pine", "bark_pine"], ["spruce", "bark_pine"], ["oak", "bark"]]:
		var felled: ShaderMaterial = inv._felled_bark(pair[0], 0.3, 3.0) as ShaderMaterial
		var tex: Texture2D = felled.get_shader_parameter("bark") as Texture2D
		var nor: Texture2D = felled.get_shader_parameter("bark_normal") as Texture2D
		_check(tex != null and tex.resource_path.ends_with("/%s.png" % pair[1]) and nor != null and nor.resource_path.ends_with("/%s_normal.png" % pair[1]), "felled %s: %s and its normal map" % [pair[0], pair[1]])
		_check(float(felled.get_shader_parameter("bump")) > 0.0, "felled %s: relief on at High" % pair[0])

	# Birch and beech keep the older bark pictures with no normal map (W5 round 3): no map read, bump 0.
	for pair in [["birch", "bark_birch"], ["beech", "bark_smooth"]]:
		var old: ShaderMaterial = inv._felled_bark(pair[0], 0.3, 3.0) as ShaderMaterial
		var old_tex: Texture2D = old.get_shader_parameter("bark") as Texture2D
		_check(old_tex != null and old_tex.resource_path.ends_with("/%s.png" % pair[1]) and old.get_shader_parameter("bark_normal") == null, "felled %s: %s and no normal map" % pair)
		_check(float(old.get_shader_parameter("bump")) == 0.0, "felled %s: bump 0 (no map)" % pair[0])

	var early: ShaderMaterial = inv._felled_bark("oak", 0.3, 3.0) as ShaderMaterial
	view.set_quality(0)
	_check(float((inv._felled_bark("oak", 0.3, 3.0) as ShaderMaterial).get_shader_parameter("bump")) == 0.0, "felled oak: relief off on Low")
	_check(float(early.get_shader_parameter("bump")) == 0.0, "a log made on High turns its relief off when the quality drops to Low (log meshes are cached)")
	view.set_quality(1)
	_check(float(early.get_shader_parameter("bump")) > 0.0, "and on again at Medium")
	inv.free()
	view.free()
	print("tree relief: %s" % ("PASS" if _failures == 0 else "%d FAIL" % _failures))
	quit(1 if _failures > 0 else 0)
