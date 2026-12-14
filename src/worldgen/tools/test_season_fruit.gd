extends SceneTree

# Seasonal fruit and flowers (Kathleen, 2026-10-31): a berry bush shows berries only in its fruiting season (ripe_in from flora.json "season"), and a flower or herb row flagged
# "seasonal": true is not built at all out of season.
#   godot --headless --path . --script res://src/worldgen/tools/test_season_fruit.gd

const TreeBuilder := preload("res://src/flora/tree_builder.gd")
const GameClock := preload("res://src/shared/game_clock.gd")
const GatherRules := preload("res://src/shared/gather_rules.gd")
const HarvestScript := preload("res://src/client/harvest.gd")

var _failures: int = 0


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	_failures += 0 if ok else 1


func _verts(mesh: ArrayMesh) -> int:
	var n: int = 0

	for s in range(mesh.get_surface_count()):
		n += (mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()

	return n


# Vertices of the fruit surface (the one drawn with the "fruit" material) in a build_surfaces result: [arrays, material] pairs.
func _fruit_verts(surfaces: Array) -> int:
	return _surface_verts(surfaces, _fruit_mat)


func _surface_verts(surfaces: Array, material: Material) -> int:
	var n: int = 0

	for s in surfaces:
		if s[1] == material:
			n += (s[0][Mesh.ARRAY_VERTEX] as PackedVector3Array).size()

	return n


var _fruit_mat: StandardMaterial3D = StandardMaterial3D.new()


func _init() -> void:
	var rows: Dictionary = {}

	for row in JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json")).get("entries", []):
		rows[str(row["name"])] = row

	var mats: Dictionary = {"bark": StandardMaterial3D.new(), "broad": StandardMaterial3D.new(), "fruit": _fruit_mat}
	var blue: Dictionary = (rows["blueberry"] as Dictionary).duplicate()   # blueberry fruits in summer only
	var summer: int = _verts(TreeBuilder.build(blue, 1.0, 0, false, mats, "summer"))
	var winter: int = _verts(TreeBuilder.build(blue, 1.0, 0, false, mats, "winter"))
	print("blueberry vertices: summer %d, winter %d" % [summer, winter])
	_check(summer > winter, "a blueberry bush has berries in summer and fewer vertices in winter")
	# The owner-made blueberry bush (Dave 10 Dec 2026, R-FLORA-BLUEBERRY-MODEL): the berry clusters in season and unpicked only, sized to the plant, variant 1 turned.
	preload("res://src/flora/flora_view.gd").load_owner_bushes()
	_check(TreeBuilder.owner_bushes.has("blueberry"), "the blueberry bush model (assets/tree_meshes/blueberry_bush.glb) is read")

	if TreeBuilder.owner_bushes.has("blueberry"):
		var ripe: ArrayMesh = TreeBuilder.build(blue, 1.5, 0, false, mats, "summer")
		var owned_summer: int = _verts(ripe)
		var owned_picked: int = _verts(TreeBuilder.build(blue, 1.5, 0, false, mats, "summer", true))
		var owned_winter: int = _verts(TreeBuilder.build(blue, 1.5, 0, false, mats, "winter"))
		var owned_far: int = _verts(TreeBuilder.build(blue, 1.5, 0, true, mats, "summer"))
		var turned: ArrayMesh = TreeBuilder.build(blue, 1.5, 1, false, mats, "summer")
		print("owned blueberry vertices: summer %d, picked %d, winter %d, far %d; height %.2f" % [owned_summer, owned_picked, owned_winter, owned_far, ripe.get_aabb().end.y])
		_check(owned_summer > owned_picked and owned_picked == owned_winter and owned_winter > 0, "the model's berries show in summer only and not once picked bare")
		_check(owned_far > 0 and owned_far < owned_summer, "the far model is lighter than the near one")
		_check(absf(ripe.get_aabb().end.y - 1.5) < 0.05, "the model is scaled to the plant's height")
		_check(_verts(turned) == owned_summer and not ripe.get_aabb().is_equal_approx(turned.get_aabb()), "variant 1 is the same model turned")
		TreeBuilder.owner_bushes.clear()   # the rest of this test checks the built-in bushes
	var lav: Dictionary = (rows["lavender"] as Dictionary).duplicate()
	lav["seasonal"] = true
	var bloom: int = _verts(TreeBuilder.build(lav, 0.6, 0, false, mats, "summer"))
	var gone: int = _verts(TreeBuilder.build(lav, 0.6, 0, false, mats, "winter"))
	print("lavender (seasonal) vertices: summer %d, winter %d" % [bloom, gone])
	_check(bloom > 0 and gone == 0, "a seasonal lavender is drawn in summer and not at all in winter")
	var plain: int = _verts(TreeBuilder.build(rows["lavender"], 0.6, 0, false, mats, "winter"))
	_check(plain > 0, "without the seasonal flag a flower row keeps its winter model")
	# Dave, 4 Nov 2026: the game starts when there is food on the vines and trees. A new world's clock must land in a season
	# where the berry bushes and fruit trees near spawn can be picked.
	var start: String = GameClock.new().season()
	print("new world starts in %s" % start)
	_check(start == "summer", "a new world starts in summer")
	for name in ["raspberry", "bramble", "blueberry", "wild_strawberry", "wild_cherry", "apple_early", "plum"]:
		_check(GatherRules.in_season(rows[name], start), "%s can be picked on the first day" % name)
	# BUG-018: no raspberries in spring is right; Inspect says why (Dave 14 Dec 2026: "inspect is suppose to tell you if you can harvest a plant or not").
	_check(not GatherRules.in_season(rows["raspberry"], "spring") and GatherRules.in_season(rows["raspberry"], "summer"), "raspberries are out of season in spring and in season in summer")
	_check(HarvestScript.harvest_state(false, 10) == "Out of season", "Inspect's second line reads Out of season out of season")
	_check(HarvestScript.harvest_state(true, -1) == "Ripe: can pick" and HarvestScript.harvest_state(true, 5) == "Ripe: can pick", "Inspect's second line reads Ripe: can pick in season")
	_check(HarvestScript.harvest_state(true, 0) == "Picked: nothing left this season", "Inspect's second line reads Picked: nothing left this season when picked bare")
	# Fruit trees show fruit only while it can be picked (Dave 14 Dec 2026: "trees that are out of season shouldnt have fruit on them"; cherries seen in autumn).
	for pair in [["wild_cherry", "summer", "autumn"], ["wild_cherry", "summer", "winter"], ["apple_early", "summer", "autumn"], ["apple_autumn", "autumn", "summer"], ["apple_autumn", "autumn", "winter"], ["pear_autumn", "autumn", "summer"], ["orange", "winter", "summer"]]:
		var tree_row: Dictionary = rows[pair[0]]
		var ripe_n: int = _fruit_verts(TreeBuilder.build_surfaces(tree_row, 6.0, 0, false, mats, pair[1]))
		var off_n: int = _fruit_verts(TreeBuilder.build_surfaces(tree_row, 6.0, 0, false, mats, pair[2]))
		print("%s fruit vertices: %s %d, %s %d" % [pair[0], pair[1], ripe_n, pair[2], off_n])
		_check(ripe_n > 0 and off_n == 0, "%s shows fruit in %s and none in %s" % [pair[0], pair[1], pair[2]])
	# The evergreen fruit trees are built per season (flora.json "seasonal") so their fruit follows the pick season, and keep their leaves in winter.
	for name in TreeBuilder.EVERGREEN_FRUIT:
		_check(bool(rows[name].get("seasonal", false)), "%s is built per season (flora.json seasonal)" % name)
	var leaves_summer: int = _surface_verts(TreeBuilder.build_surfaces(rows["orange"], 6.0, 0, false, mats, "summer"), mats["broad"])
	var leaves_winter: int = _surface_verts(TreeBuilder.build_surfaces(rows["orange"], 6.0, 0, false, mats, "winter"), mats["broad"])
	print("orange leaf vertices: summer %d, winter %d" % [leaves_summer, leaves_winter])
	_check(leaves_summer > 0 and leaves_winter == leaves_summer, "an orange tree keeps its leaves in winter")
	print("season fruit test: %d failures" % _failures)
	quit(_failures)
