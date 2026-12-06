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
	print("test_shader_pool: %d failures" % failures)
	quit(1 if failures > 0 else 0)
