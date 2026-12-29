extends SceneTree

# Snow blanket on placed things (Dave 16 Dec 2026, R-WORLD-SNOW: "it should accumulate making a snow blanket on everything"): the cover goes
# on the world root's placed meshes while snow lies and comes off when it melts; flames, glows, the torch layer, rock cracks and the
# skipped children (ground, plants, sea, player) keep their own looks; under a roof no snow lies (canopy_map.gd roof tops).
#   godot --headless --path . --script res://src/worldgen/tools/test_snow_cover.gd

const SnowCover := preload("res://src/client/snow_cover.gd")
const CanopyMap := preload("res://src/client/canopy_map.gd")
const Cover := preload("res://src/shared/cover.gd")

var failures: int = 0


class FakeFlora:
	var canopy_version: int = 1
	var cover = preload("res://src/shared/cover.gd").Index.new()

	func canopy_discs(_x: float, _z: float, _r: float) -> Array:
		return []


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _mesh(shadow: bool) -> MeshInstance3D:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mesh


func _init() -> void:
	# The roof map: a 2 x 2 m roof whose top is 4 m up, over (10, 10).
	var flora: FakeFlora = FakeFlora.new()
	flora.cover.add_roof(Cover.box_roof(Vector2(10.0, 10.0), 1.0, 1.0, 0.0, Cover.ROOF_FLOOR_Y, 4.0))
	var canopy = CanopyMap.new()
	canopy.update(flora, Vector2(10.0, 10.0))
	check(is_equal_approx(canopy.roof_top_at(10.2, 10.3), 4.0) and canopy.roof_top_at(20.0, 20.0) == -INF, "the canopy map keeps the roof's top where the roof is, none in the open")
	check(canopy.roof_texture != null and canopy._roof_image.get_format() == Image.FORMAT_RF, "the roof tops go to the shader as a float texture")

	# The cover on placed things.
	var world: Node3D = Node3D.new()
	var ground: Node3D = Node3D.new()
	var ground_mesh: MeshInstance3D = _mesh(true)
	ground.add_child(ground_mesh)
	world.add_child(ground)
	var hut: Node3D = Node3D.new()
	var wall: MeshInstance3D = _mesh(true)
	var glow: MeshInstance3D = _mesh(false)
	var torch: MeshInstance3D = _mesh(true)
	torch.layers = 2
	var cracked: MeshInstance3D = _mesh(true)
	cracked.material_overlay = StandardMaterial3D.new()
	var flames: GPUParticles3D = GPUParticles3D.new()
	var coals: MeshInstance3D = _mesh(true)   # a fire's coal bed: shadow on, but drawn unshaded (building_look.gd)
	var coal_material: StandardMaterial3D = StandardMaterial3D.new()
	coal_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	coals.material_override = coal_material
	var coal_shader: ShaderMaterial = ShaderMaterial.new()
	coal_shader.shader = Shader.new()
	coal_shader.shader.code = "shader_type spatial;\nrender_mode unshaded;\nvoid fragment() { ALBEDO = vec3(1.0, 0.3, 0.0); }\n"
	var embers: MeshInstance3D = _mesh(true)
	embers.material_override = coal_shader

	for node in [wall, glow, torch, cracked, flames, coals, embers]:
		hut.add_child(node)

	world.add_child(hut)
	var cover = SnowCover.new()
	cover.setup(world, [ground])
	cover.update(0.0, canopy)
	check(not cover.on and wall.material_overlay == null, "no snow lying: no cover, nothing drawn twice")
	cover.update(0.5, canopy)
	check(cover.on and wall.material_overlay == cover.material and cover.covered == 1, "snow lying: the placed mesh is covered (%d covered)" % cover.covered)
	check(glow.material_overlay == null and torch.material_overlay == null and coals.material_overlay == null and embers.material_overlay == null and not (cracked.material_overlay is ShaderMaterial) and ground_mesh.material_overlay == null, "glows, fire coals, the torch layer, rock cracks and the ground keep their own looks")
	check(is_equal_approx(float(cover.material.get_shader_parameter("snow")), 0.5) and cover.material.get_shader_parameter("roof_top") == canopy.roof_texture, "the cover reads the lying snow and the roof map")
	cover.update(0.0, canopy)
	check(not cover.on and wall.material_overlay == null and cracked.material_overlay is StandardMaterial3D, "melted: the cover comes off, other overlays stay")
	# A node freed while it waits in the queue (Lane A log 26 Dec: "Trying to assign invalid previously freed instance", snow_cover.gd _work):
	# it is skipped, and the rest of the queue is still looked at.
	cover.update(0.5, canopy)
	var gone: MeshInstance3D = _mesh(true)
	var later: MeshInstance3D = _mesh(true)
	cover._pending.clear()   # only the two test nodes in the queue
	cover._pending.append(later)
	cover._pending.append(gone)
	gone.free()
	var before: int = cover.covered
	cover._work(4)
	check(cover.covered == before + 1 and later.material_overlay == cover.material and cover._pending.is_empty(), "a node freed in the queue is skipped, the next one is still covered")
	later.free()
	cover.update(0.0, canopy)
	check(SnowCover.SHADER.contains("world_pos.y < top - roof_bias - roof_skin") and SnowCover.SHADER.contains("0.75 * texture(canopy"), "no snow under a roof, a quarter under a crown, as on the ground")
	world.free()

	print("test_snow_cover: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
