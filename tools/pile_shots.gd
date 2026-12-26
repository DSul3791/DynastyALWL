extends SceneTree

# Stills of ground piles as the client draws them (PileLook.mesh_for, the same call as inventory_view._refresh_pile), offline: no world, no
# grass, no server. For the heap look (R-ITEM-PILE-HEAP, PR #3104): one picture per pile, camera 3 m away and 30 degrees down, plus one of
# the whole row from 10 m. Grid lines on the ground are 0.5 m apart.
#   godot --path . --script res://tools/pile_shots.gd -- --out=C:/DynastyLane/logs/piles --piles=straw:100,stone:30,soil:200
# Each picture is <out>/<item>_<count>.png; the row is <out>/row.png.

const PileLookScript := preload("res://src/client/pile_look.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const CarryRules := preload("res://src/shared/carry_rules.gd")

const GAP_M := 4.0

var out: String = "user://pile_shots"
var piles: Array = []   # [item id, count]
var cam: Camera3D
var frames: int = 0
var shot: int = 0


func _init() -> void:
	var spec: String = "straw:100,stone:30,soil:200,blueberries:2000,potato:8,firewood:12,iron_ore:100"

	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--piles="):
			spec = a.trim_prefix("--piles=")

	for part in spec.split(",", false):
		var kv: PackedStringArray = part.split(":")
		piles.append([kv[0], int(kv[1]) if kv.size() > 1 else 100])

	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(900, 900)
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
	var length: float = GAP_M * float(piles.size()) + 4.0
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(length, 8.0)
	ground.mesh = plane
	ground.position = Vector3(GAP_M * float(piles.size() - 1) * 0.5, 0.0, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.36, 0.45, 0.28)
	ground.material_override = mat
	root.add_child(ground)

	for k in range(-8, 9):   # 0.5 m grid lines across the row, to read heights and widths
		var line := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(length, 0.004, 0.01)
		line.mesh = box
		line.position = Vector3(ground.position.x, 0.002, k * 0.5)
		root.add_child(line)

	var table = ItemTableScript.load_default()
	var carry_cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/weights.json"))

	for i in piles.size():
		var id: String = str(piles[i][0])
		var entry: Dictionary = table.entry(id)
		var node := MeshInstance3D.new()
		node.position = Vector3(GAP_M * float(i), 0.0, 0.0)
		root.add_child(node)

		if entry.is_empty() or not PileLookScript.is_pile(entry, int(piles[i][1])):
			print("pile_shots: %s x %d is not drawn as a pile (no items.json pile row, or too few)" % [id, int(piles[i][1])])
			continue

		node.mesh = PileLookScript.mesh_for(id, entry, int(piles[i][1]), 1000 + i, CarryRules.weight_of(id, carry_cfg))
		var aabb: AABB = node.mesh.get_aabb()
		print("pile_shots: %s x %d: top %.2f m, across %.2f x %.2f m" % [id, int(piles[i][1]), aabb.end.y, aabb.size.x, aabb.size.z])

	cam = Camera3D.new()
	root.add_child(cam)
	cam.current = true
	_aim(0)


# Camera for picture `n`: a pile from 3 m, 30 degrees down; past the last pile, the whole row from 10 m.
func _aim(n: int) -> void:
	if n < piles.size():
		var at := Vector3(GAP_M * float(n), 0.2, 0.0)
		cam.look_at_from_position(at + Vector3(0.0, 3.0 * sin(deg_to_rad(30.0)), 3.0 * cos(deg_to_rad(30.0))), at)
	else:
		var mid := Vector3(GAP_M * float(piles.size() - 1) * 0.5, 0.2, 0.0)
		cam.look_at_from_position(mid + Vector3(0.0, 10.0 * sin(deg_to_rad(30.0)), 10.0 * cos(deg_to_rad(30.0))), mid)


func _process(_delta: float) -> bool:
	frames += 1

	if frames < 4:
		return false

	var pic: String = "row" if shot >= piles.size() else "%s_%d" % [str(piles[shot][0]), int(piles[shot][1])]
	var path: String = "%s/%s.png" % [out, pic]
	root.get_texture().get_image().save_png(path)
	print("pile_shots: saved ", path)
	shot += 1

	if shot > piles.size():
		return true

	_aim(shot)
	frames = 0
	return false
