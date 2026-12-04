extends SceneTree

# The ground's live looks reach every chunk (coordinator, 4 Dec 2026, after Lane A found the mine ore never showed): VoxelLodTerrain draws each
# ground chunk with its own copy of the ground material, made when the chunk is, so a uniform set later reached only chunks made after it.
# Every look that changes while playing is a Godot global shader uniform (ground_<key>, project.godot [shader_globals]) or a row of the lists
# texture every chunk's copy shares; none is left a plain uniform set at run time.
#   godot --headless --path . --script res://src/worldgen/tools/test_ground_globals.gd

const GroundMaterial := preload("res://src/client/ground_material.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var code: String = GroundMaterial.SHADER
	var project: String = FileAccess.get_file_as_string("res://project.godot")

	for key in GroundMaterial.GLOBALS:
		var global_name: String = "ground_" + str(key)
		check(RegEx.create_from_string("global uniform \\w+ %s\\b" % global_name).search(code) != null, "%s is a global uniform in the ground shader" % global_name)
		check(project.contains("\n%s={" % global_name), "%s is in project.godot [shader_globals] (a global the project does not hold is not drawn)" % global_name)
		check(RegEx.create_from_string("(?m)^uniform \\w+ %s\\b" % str(key)).search(code) == null, "%s is not left a plain uniform" % str(key))

	for array in ["fall_zone", "fall_height", "puddle_level", "wet_layer", "bog_spot", "bog_floor", "bog_count"]:
		check(not code.contains("uniform vec4 %s[" % array) and not code.contains("uniform float %s[" % array) and not code.contains("uniform vec2 %s[" % array) and not code.contains("uniform int %s" % array), "%s is in the shared lists texture, not a uniform array" % array)

	for key in GroundMaterial.DEFAULTS:
		check(key in GroundMaterial.GLOBALS, "the reset value %s is a live look" % str(key))

	check(code.contains("uniform sampler2D ground_lists") and code.contains("texelFetch(ground_lists"), "the lists texture is read by the shader")

	# Values: kept on the material for tests and the rig, sent only when they change.
	var shader: Shader = Shader.new()
	shader.code = code
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = shader
	GroundMaterial.start_live(mat)   # as make does, before any chunk copies it
	check(GroundMaterial.value_of(mat, "canopy") is ImageTexture and GroundMaterial.value_of(mat, "run_map") is ImageTexture, "the maps start black, not unset (a global sampler with nothing reads white)")
	check(FileAccess.get_file_as_string("res://src/client/ground_material.gd").contains("\tstart_live(material)"), "make starts the live looks")
	GroundMaterial.put(mat, "wet", 0.7)
	check(is_equal_approx(float(GroundMaterial.value_of(mat, "wet")), 0.7), "put keeps the value it sent")
	GroundMaterial.put(mat, "triplanar", false)
	check(GroundMaterial.value_of(mat, "triplanar") == false, "Low turns the side projections off for every chunk")
	GroundMaterial.set_grass_far(mat, 2.0)
	check(is_equal_approx(float(GroundMaterial.value_of(mat, "grass_far")), 4.0), "the grass's reach, at least 4 m")
	var lists: Variant = mat.get_shader_parameter("ground_lists")
	check(lists is ImageTexture, "the lists texture is made with the material, before any chunk copies it")

	# Lists: falls, then held by the rig's check and given back.
	GroundMaterial.set_falls(mat, [{"base": Vector3(10.0, 2.0, 0.0), "top": Vector3(10.0, 12.0, 0.0), "flow": 20.0, "width": 4.0}], Vector3.ZERO)
	var zone: Color = GroundMaterial.list_at(mat, 0, GroundMaterial.LIST_FALL_ZONE)
	check(is_equal_approx(zone.r, 10.0) and is_equal_approx(zone.a, 1.0) and is_equal_approx(GroundMaterial.list_at(mat, 0, GroundMaterial.LIST_FALL_HEIGHT).g, 12.0), "the nearest fall: base, strength and top height (%s)" % str(zone))
	check(mat.get_shader_parameter("ground_lists") == lists, "the same lists texture, updated in place")
	check(is_equal_approx(GroundMaterial.list_at(mat, 1, GroundMaterial.LIST_HEAD).r, 1.0), "one fall counted (no fall near: the shader reads no fall rows)")
	GroundMaterial.set_bogs(mat, {}, Vector3.ZERO)
	check(is_equal_approx(GroundMaterial.list_at(mat, 1, GroundMaterial.LIST_HEAD).r, 1.0), "the bogs' count leaves the falls' count")
	GroundMaterial.hold(mat)
	GroundMaterial.send_list_now(mat, GroundMaterial.LIST_FALL_ZONE, [])
	GroundMaterial.set_falls(mat, [{"base": Vector3(30.0, 2.0, 0.0), "top": Vector3(30.0, 12.0, 0.0), "flow": 20.0, "width": 4.0}], Vector3.ZERO)
	check(is_zero_approx(GroundMaterial.list_at(mat, 0, GroundMaterial.LIST_FALL_ZONE).r), "while the check holds, the game's lists wait")
	GroundMaterial.put(mat, "wet", 0.2)
	GroundMaterial.release(mat)
	check(not GroundMaterial.held and is_equal_approx(GroundMaterial.list_at(mat, 0, GroundMaterial.LIST_FALL_ZONE).r, 30.0), "released: the game's newest lists are drawn again")
	check(is_equal_approx(float(GroundMaterial.value_of(mat, "wet")), 0.2), "and its newest values")

	# The callers: every live ground look goes through put or the lists.
	for path in ["res://src/client/weather_look.gd", "res://src/client/puddles.gd", "res://src/client/grass_view.gd", "res://src/client/underwater_look.gd"]:
		var src: String = FileAccess.get_file_as_string(path)

		for key in GroundMaterial.GLOBALS:
			for target in ["material", "_ground_material", "ground"]:
				# the whole name only: weather_look's _rain_material is the rain's own shader, and its one plain "material" with canopy is the rain mesh's
				var hits: int = RegEx.create_from_string('(?<![\\w.])%s\\.set_shader_parameter\\("%s",' % [target, str(key)]).search_all(src).size()
				check(hits == 0 or (path.ends_with("weather_look.gd") and str(key) == "canopy" and target == "material" and hits == 1), "%s sets %s through GroundMaterial.put, not on one material (%d)" % [path.get_file(), str(key), hits])

	print("test_ground_globals: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
