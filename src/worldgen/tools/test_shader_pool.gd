extends SceneTree

# QA #48 (R-CORE-FIRST-TIME): one Shader per code (shader_pool.gd), the same on every checkout, and the shipped starting list of materials
# (assets/shader_warm/, feature_warm.gd) readable, each one a material the replay can draw. Headless: nothing is compiled or drawn here.
# Run: godot --headless --path . --script res://src/worldgen/tools/test_shader_pool.gd

const ShaderPool := preload("res://src/client/shader_pool.gd")
const FeatureWarm := preload("res://src/client/feature_warm.gd")

var failures: int = 0


func check(ok: bool, text: String) -> void:
	if not ok:
		print("FAIL " + text)
		failures += 1


func _init() -> void:
	var code: String = "shader_type spatial;\nvoid fragment() {\n\tALBEDO = vec3(0.5);\n}\n"
	var a: Shader = ShaderPool.shared(code)
	check(a != null and a.code == code, "the pool makes a shader with the code")
	check(ShaderPool.shared(code) == a, "the same code gives the same Shader")
	check(ShaderPool.shared(code.replace("\n", "\r\n")) == a, "a Windows checkout's CRLF code gives the same Shader")
	check(ShaderPool.shared(code + "\n") != a, "other code gives another Shader")

	var files: PackedStringArray = FeatureWarm._list()
	check(files.size() >= 30, "the shipped starting list is there (%d files)" % files.size())
	var custom: int = 0

	for path in files:
		var material: Material = load(path) as Material
		check(material != null, "%s loads as a material" % path)

		if material is ShaderMaterial:
			custom += 1
			check(str(material.get_meta("code", "")).contains("shader_type"), "%s holds its shader's code" % path)
			check((material as ShaderMaterial).shader == null, "%s holds no Shader (it would compile twice)" % path)

	check(custom > 0, "the list has custom shaders")
	_check_shapes()
	_check_model_memory()
	print("test_shader_pool: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# #2791: a recorded material keeps the vertex format and primitive of the ArrayMesh surface it draws, and the replay's stand-in mesh is made
# with that very format (a surface's pipeline is keyed by it).
func _check_shapes() -> void:
	var points: PackedVector3Array = PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0)])
	var cases: Array = [
		[[Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV], 0, Mesh.PRIMITIVE_TRIANGLES],
		[[Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_INDEX], Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES, Mesh.PRIMITIVE_TRIANGLES],
		[[Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_CUSTOM0], Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT, Mesh.PRIMITIVE_TRIANGLES],
		[[Mesh.ARRAY_CUSTOM1], Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT, Mesh.PRIMITIVE_LINES],
	]
	var warm = FeatureWarm.new()

	for case in cases:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points if int(case[2]) == Mesh.PRIMITIVE_TRIANGLES else PackedVector3Array([points[0], points[1]])
		var n: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()

		for slot in case[0]:
			match int(slot):
				Mesh.ARRAY_NORMAL:
					var normals: PackedVector3Array = PackedVector3Array()
					normals.resize(n)
					normals.fill(Vector3(0, 0, 1))
					arrays[slot] = normals
				Mesh.ARRAY_TANGENT:
					var tangents: PackedFloat32Array = PackedFloat32Array()

					for _i in range(n):
						tangents.append_array(PackedFloat32Array([1.0, 0.0, 0.0, 1.0]))

					arrays[slot] = tangents
				Mesh.ARRAY_COLOR:
					var colors: PackedColorArray = PackedColorArray()
					colors.resize(n)
					arrays[slot] = colors
				Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2:
					var uvs: PackedVector2Array = PackedVector2Array()
					uvs.resize(n)
					arrays[slot] = uvs
				Mesh.ARRAY_CUSTOM0:
					var floats: PackedFloat32Array = PackedFloat32Array()
					floats.resize(4 * n)
					arrays[slot] = floats
				Mesh.ARRAY_CUSTOM1:
					var bytes: PackedByteArray = PackedByteArray()
					bytes.resize(4 * n)
					arrays[slot] = bytes
				Mesh.ARRAY_INDEX:
					var index: PackedInt32Array = PackedInt32Array()

					for i in range(n):
						index.append(i)

					arrays[slot] = index

		var mesh: ArrayMesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(int(case[2]), arrays, [], {}, int(case[1]))
		var piece: MeshInstance3D = MeshInstance3D.new()
		piece.mesh = mesh
		piece.material_override = StandardMaterial3D.new()
		var pairs: Array = FeatureWarm._materials_of(piece)
		check(pairs.size() == 1 and pairs[0][1] == [mesh.surface_get_format(0), int(case[2])], "the material is recorded with its surface's format and primitive (%s)" % str(case))

		if pairs.size() == 1 and (pairs[0][1] as Array).size() == 2:
			var made: ArrayMesh = warm._shape_mesh(int(pairs[0][1][0]), int(pairs[0][1][1]))
			check(made != null and made.surface_get_format(0) == mesh.surface_get_format(0) and made.surface_get_primitive_type(0) == mesh.surface_get_primitive_type(0),
				"the replay's mesh has the same format and primitive (%s: %d, made %d)" % [str(case), mesh.surface_get_format(0), made.surface_get_format(0) if made != null else -1])

		piece.free()

	var box: MeshInstance3D = MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.material_override = StandardMaterial3D.new()
	var plain: Array = FeatureWarm._materials_of(box)
	check(plain.size() == 1 and (plain[0][1] as Array).is_empty(), "a primitive mesh's material is recorded without a shape (drawn on the box)")
	box.free()
	warm.free()


# #2791: a model file the feature warm read is handed to ModelFiles and kept; one already looked up keeps what it has; read_files lists it.
func _check_model_memory() -> void:
	var ModelFiles = load("res://src/client/model_files.gd")
	var packed: PackedScene = PackedScene.new()
	check(not ModelFiles.has_scene("test_shader_pool_warm.glb"), "an unread file is not held")
	ModelFiles.remember("test_shader_pool_warm.glb", packed)
	check(ModelFiles.has_scene("test_shader_pool_warm.glb"), "a warm-read file is held")
	ModelFiles.remember("test_shader_pool_warm.glb", PackedScene.new())
	check(not ModelFiles.read_files().has("test_shader_pool_warm.glb"), "a warm-read file nothing drew from is not listed for the next join (the list ages out)")
	check(ModelFiles.scene("test_shader_pool_warm.glb") == packed, "it is given back, and a second remember kept the first")
	check(ModelFiles.read_files().has("test_shader_pool_warm.glb"), "a file drawn from is listed for the next join")
	check(FeatureWarm._model_list().has("furniture/log_bench.glb"), "the shipped model list is read: a first start warms the camp's log bench")
