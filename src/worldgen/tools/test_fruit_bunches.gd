extends SceneTree

# Grown fruit bunches (fruit looks plan, /mnt/project-files/world-looks/plants/FRUIT_LOOKS_PLAN.md, 2 Jan 2027): on Medium and up the cherry-model trees
# (TreeBuilder.BUNCH_FRUIT) and the bushes with a "bunch" look hang marked bunches (TreeBuilder._bunch, UV (r, -grow_max)) that the near fruit shaders grow
# with distance. Checks: the shared rng takes the same draws (tree and bush shapes unchanged), the fruit vertex count is unchanged, only bunch vertices are
# marked and each fruit's centre is exact, Low (low_wood) has no marks, crown variety moves a fruit without changing its size, and the shader variant.
#   godot --headless --path . --script res://src/worldgen/tools/test_fruit_bunches.gd

const TreeBuilder := preload("res://src/flora/tree_builder.gd")
const FloraViewScript := preload("res://src/flora/flora_view.gd")

var _failures: int = 0


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	_failures += 0 if ok else 1


func _marked(acc) -> int:
	var n: int = 0

	for k in range(acc.uv.size()):
		if acc.uv[k].y <= -1.0:
			n += 1

	return n


# Every 6 vertices of a bunch are one fruit: their centres (v - n * r) agree.
func _centres_exact(acc) -> bool:
	for k in range(0, acc.v.size(), 6):
		var c0: Vector3 = acc.v[k] - acc.n[k] * acc.uv[k].x

		for j in range(1, 6):
			if (acc.v[k + j] - acc.n[k + j] * acc.uv[k + j].x).distance_to(c0) > 0.0005:
				return false

	return true


func _tree(bunch_r: float) -> Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4242
	var bark = TreeBuilder.Acc.new()
	var smooth = TreeBuilder.Acc.new()
	var leaves = TreeBuilder.Acc.new()
	var twigs = TreeBuilder.Acc.new()
	var fruit = TreeBuilder.Acc.new()
	var berries = TreeBuilder.Acc.new()
	TreeBuilder._wild_apple(bark, smooth, leaves, twigs, rng, 8.0, 3.0, 0.3, 0, false, "summer", false, true, fruit, false, berries, true, false, false, bunch_r)
	return [leaves, bark, fruit, rng.randi()]


func _bush(look: Dictionary) -> Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 777
	var bark = TreeBuilder.Acc.new()
	var leaves = TreeBuilder.Acc.new()
	var berries = TreeBuilder.Acc.new()
	TreeBuilder._cane_shrub(look, bark, leaves, rng, 1.6, 1.4, false, {"fruit": true, "bloom": false, "bare": false, "legacy": false}, berries)
	return [leaves, bark, berries, rng.randi()]


func _init() -> void:
	TreeBuilder.low_wood = false

	# Cherry-model tree: old clusters vs bunches.
	var old_tree: Array = _tree(0.0)
	var new_tree: Array = _tree(0.015)
	_check(old_tree[0].v == new_tree[0].v and old_tree[1].v == new_tree[1].v, "cherry tree: leaves and bark the same with bunches (shared rng draws kept)")
	_check(old_tree[3] == new_tree[3], "cherry tree: the shared rng ends in the same state")
	_check(new_tree[2].v.size() == old_tree[2].v.size() and new_tree[2].v.size() > 0, "cherry tree: same fruit vertex count (%d vs %d)" % [new_tree[2].v.size(), old_tree[2].v.size()])
	_check(_marked(new_tree[2]) == new_tree[2].v.size(), "cherry tree: every bunch vertex is marked")
	_check(_marked(old_tree[2]) == 0, "cherry tree: old clusters carry no mark")
	_check(_centres_exact(new_tree[2]), "cherry tree: each fruit's centre is exact (v - n * r)")
	var grow_ok: bool = true

	for k in range(new_tree[2].uv.size()):
		var g: float = -new_tree[2].uv[k].y
		grow_ok = grow_ok and g >= 1.0 and absf(g - 0.2 * 0.36 / 0.015) < 0.01

	_check(grow_ok, "cherry tree: grow_max is the old bead size over r (4.8)")

	# Bushes: raspberry (SHRUB_LOOKS), elder and sea buckthorn (CANE_SHRUBS).
	for pair in [["raspberry", TreeBuilder.SHRUB_LOOKS], ["elder", TreeBuilder.CANE_SHRUBS], ["sea_buckthorn", TreeBuilder.CANE_SHRUBS]]:
		var look: Dictionary = pair[1][pair[0]]
		_check(look.has("bunch"), "%s: has a bunch size" % pair[0])
		var plain: Dictionary = look.duplicate()
		plain.erase("bunch")
		var old_bush: Array = _bush(plain)
		var new_bush: Array = _bush(look)
		_check(old_bush[0].v == new_bush[0].v and old_bush[1].v == new_bush[1].v and old_bush[3] == new_bush[3], "%s: leaves, canes and rng the same with bunches" % pair[0])
		_check(new_bush[2].v.size() == old_bush[2].v.size() and new_bush[2].v.size() > 0, "%s: same berry vertex count (%d vs %d)" % [pair[0], new_bush[2].v.size(), old_bush[2].v.size()])
		_check(_marked(new_bush[2]) == new_bush[2].v.size() and _marked(old_bush[2]) == 0, "%s: only bunch vertices are marked" % pair[0])
		_check(_centres_exact(new_bush[2]), "%s: each berry's centre is exact" % pair[0])

	# Low: no marks anywhere (old diamonds).
	var entry: Dictionary = {}

	for e in JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json"))["entries"]:
		if str(e["name"]) == "sour_cherry":
			entry = e

	var materials: Dictionary = {"bark": StandardMaterial3D.new(), "broad": StandardMaterial3D.new()}

	for low in [true, false]:
		TreeBuilder.low_wood = low
		var marks: int = 0

		for season in ["spring", "summer", "autumn"]:
			for surface in TreeBuilder.build_surfaces(entry, 8.0, 0, false, materials, season):
				var uv: PackedVector2Array = surface[0][Mesh.ARRAY_TEX_UV]

				for q in uv:
					if q.y <= -1.0:
						marks += 1

		if low:
			_check(marks == 0, "sour cherry on Low: no marked vertex")
		else:
			_check(marks > 0, "sour cherry on Medium and up: bunches are marked (%d)" % marks)

	TreeBuilder.low_wood = false

	# Crown variety moves a fruit's centre and keeps its size.
	var fruit = TreeBuilder.Acc.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 9
	TreeBuilder._bunch(fruit, rng, Vector3(1.0, 5.0, 0.5), 0.015, 3, Color(0.8, 0.1, 0.1), 0.5, 4.8)
	var leaves = TreeBuilder.Acc.new()
	leaves.card(Vector3(1.0, 5.0, 0.0), Vector3.RIGHT, Vector3.UP, 0.2, 0.2, Vector3.BACK, Color.WHITE)
	var before: PackedVector3Array = fruit.v.duplicate()
	var moved: bool = false
	var sized: bool = true

	for variant in range(12):
		fruit.v = before.duplicate()
		TreeBuilder._crown_variety({"name": "sour_cherry", "shape": "broadleaf", "model": "wild_cherry"}, leaves, TreeBuilder.Acc.new(), TreeBuilder.Acc.new(), variant, 8.0, 3.0, false, [fruit])
		moved = moved or fruit.v[0].distance_to(before[0]) > 0.001
		sized = sized and absf(fruit.v[0].distance_to(fruit.v[1]) - before[0].distance_to(before[1])) < 0.0001

	_check(moved, "crown variety moves the fruit with the leaves")
	_check(sized, "crown variety keeps each fruit's size")
	_check(_centres_exact(fruit), "crown variety keeps each fruit's centre exact")

	# The shader variant: the base shaders are unchanged; the near variant grows only marked vertices, from the eye_pos uniform.
	for name in ["FRUIT_SHADER", "BERRY_SHADER"]:
		var base: String = FloraViewScript.FRUIT_SHADER if name == "FRUIT_SHADER" else FloraViewScript.BERRY_SHADER
		var near: String = FloraViewScript.fruit_grow_code(base)
		_check(not base.contains("eye_pos"), "%s: the Low shader has no grow lines" % name)
		_check(near.contains("uniform vec3 eye_pos") and near.contains("UV.y <= -1.0") and near.contains("grow_s") and not near.contains("VIEW_MATRIX"), "%s: the near variant grows marked vertices from eye_pos" % name)
		_check(near.find("grow_s") < near.find("vec3 wp"), "%s: growth comes before the wind sway" % name)

	print("fruit bunches test: %d failures" % _failures)
	quit(_failures)
