extends SceneTree

# A picked small plant goes from view (Dave 1 Jan 2027: "I expect to always be able to pick grass if its there and visible and it should just
# disappear if I pick it"; thatch grass and sorrel: "they should all pick"). A harvest plant (drops.json harvest_yield: herbs, roots, mushrooms,
# thatching grass) is kept standing bare by the server until the season changes. The client must not draw it, and the pick prompt, Inspect and a
# sickle swing must skip it. Berry plants (berry_yield), shrubs and trees stay drawn (bare).
#   godot --headless --path . --script res://src/worldgen/tools/test_grass_pick.gd

const FloraView := preload("res://src/flora/flora_view.gd")
const GatherRules := preload("res://src/shared/gather_rules.gd")
const Harvest := preload("res://src/client/harvest.gd")
const TreeBuilder := preload("res://src/flora/tree_builder.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


# How many of `species` the chunk plan draws (as test_far_flowers).
func _drawn(plan: Dictionary, species_id: int) -> int:
	var total: int = 0

	for draw_plan in plan["draws"]:
		if int(draw_plan[0][0]) == species_id:
			total += int(draw_plan[1])

	return total


# Vertices in a TreeBuilder.build_surfaces result (surface arrays, as to_mesh takes them).
func _verts(surfaces: Array) -> int:
	var total: int = 0

	for surface in surfaces:
		var arrays: Array = surface[0]
		total += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()

	return total


func _init() -> void:
	var drops: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/drops.json"))
	var berries: Dictionary = {}

	for berry_name in (drops.get("berry_yield", {}) as Dictionary).keys():
		berries[str(berry_name)] = true

	var rows: Dictionary = {}

	for entry in JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json")).get("entries", []):
		rows[str(entry["name"])] = entry

	var kinds: Dictionary = {"tree": FloraView.KIND_TREE, "shrub": FloraView.KIND_SHRUB, "plant": FloraView.KIND_PLANT}

	# Every small harvest plant (the ones the server keeps standing bare) is hidden once picked; berry plants, shrubs and trees are not.
	var hidden: int = 0

	for plant_name in (drops.get("harvest_yield", {}) as Dictionary).keys():
		if not rows.has(str(plant_name)) or (drops.get("fruit_tree", {}) as Dictionary).has(str(plant_name)):
			continue

		var kind: int = int(kinds.get(str(rows[plant_name]["kind"]), -1))
		var gone: bool = FloraView.hidden_when_picked(kind, str(plant_name), berries)
		check(gone == (kind == FloraView.KIND_PLANT), "%s (%s) hidden once picked: %s" % [str(plant_name), str(rows[plant_name]["kind"]), str(gone)])
		hidden += 1 if gone else 0

	check(FloraView.hidden_when_picked(FloraView.KIND_PLANT, "thatch_grass", berries), "thatching grass is not drawn once picked")
	check(FloraView.hidden_when_picked(FloraView.KIND_PLANT, "sorrel", berries), "sorrel is not drawn once picked")
	check(FloraView.hidden_when_picked(FloraView.KIND_PLANT, "morel", berries), "a picked mushroom is still not drawn (#195)")
	check(not FloraView.hidden_when_picked(FloraView.KIND_PLANT, "wild_strawberry", berries), "a picked ground berry stays drawn, bare")
	check(not FloraView.hidden_when_picked(FloraView.KIND_SHRUB, "raspberry", berries), "a picked berry bush stays drawn, bare")
	check(hidden >= 30, "the small harvest plants were read (%d hidden)" % hidden)

	# The view: set_fruiting gives the berry plants; picked_gone only for a picked small non-berry plant.
	var view = FloraView.new()
	view.chunk_m = 256.0
	view.view_m = PackedFloat32Array([450.0, 45.0, 60.0])
	view.set_fruiting((drops.get("berry_yield", {}) as Dictionary).keys())
	var thatch_id: int = int(rows["thatch_grass"]["id"])
	var strawberry_id: int = int(rows["wild_strawberry"]["id"])
	var bush_id: int = int(rows["raspberry"]["id"])
	view._species[thatch_id] = {"kind": FloraView.KIND_PLANT, "name": "thatch_grass", "near": [null], "tinted": false, "height": 1.0,
		"season_row": {"kind": "plant", "shape": "grass", "season": []}}
	view._species[strawberry_id] = {"kind": FloraView.KIND_PLANT, "name": "wild_strawberry", "near": [null], "tinted": false, "height": 0.2,
		"season_row": {"kind": "plant", "shape": "berry", "season": []}}
	view._species[bush_id] = {"kind": FloraView.KIND_SHRUB, "name": "raspberry"}
	view._slugs[thatch_id] = "thatch_grass"
	view._slugs[strawberry_id] = "wild_strawberry"
	var chunk := Vector2i(3, 4)
	var grass_plant: int = (thatch_id << 16) | 7
	var berry_plant: int = (strawberry_id << 16) | 8
	var bush_plant: int = (bush_id << 16) | 9
	check(not view.picked_gone(chunk, grass_plant), "thatching grass not yet picked is there to pick")
	view.stripped[chunk] = {grass_plant: true, berry_plant: true, bush_plant: true}
	check(view.picked_gone(chunk, grass_plant), "thatching grass picked is gone (no prompt, no Inspect line, no swing)")
	check(not view.picked_gone(chunk, berry_plant), "a picked ground berry is not gone")
	check(not view.picked_gone(chunk, bush_plant), "a picked berry bush is not gone")
	view.stripped = {}   # the season changes: the bare set clears
	check(not view.picked_gone(chunk, grass_plant), "the new season brings the grass back, drawn and pickable together")

	# What is drawn (the chunk plan): a picked thatching grass is left out, its neighbour and the picked ground berry stay.
	view.season = ""
	var items: Dictionary = {
		"ids": PackedInt32Array([grass_plant, (thatch_id << 16) | 10, berry_plant]),
		"positions": PackedVector3Array([Vector3(10.0, 2.0, 20.0), Vector3(11.0, 2.0, 20.0), Vector3(12.0, 2.0, 20.0)]),
		"heights": PackedFloat32Array([1.0, 1.0, 0.2]),
		"yaws": PackedFloat32Array([0.0, 0.0, 0.0]),
	}
	check(_drawn(view._plan(items, 1 << FloraView.KIND_PLANT), thatch_id) == 2, "two unpicked thatching grasses are drawn")
	items["stripped"] = {grass_plant: true, berry_plant: true}
	check(_drawn(view._plan(items, 1 << FloraView.KIND_PLANT), thatch_id) == 1, "a picked thatching grass is not drawn, its neighbour is")
	check(_drawn(view._plan(items, 1 << FloraView.KIND_PLANT), strawberry_id) == 1, "a picked ground berry is still drawn (bare)")

	# Inspect and the E prompt find the nearest plant (instance_near): a hidden picked grass is skipped and its neighbour named.
	view._chunks[Vector2i(0, 0)] = {"items": items}
	view.stripped[Vector2i(0, 0)] = {grass_plant: true}
	var found: Array = view.instance_near(Vector3(10.0, 2.0, 20.0), 1.3)
	check(found.size() == 2 and int(found[1]) == (thatch_id << 16) | 10, "Inspect at a picked grass names the standing one beside it (%s)" % str(found))
	check(view.species_near(Vector3(10.0, 2.0, 20.0), 0.5) == -1, "nothing is named where only a picked grass stood")

	# A picked wildflower leaves no far dot (as test_far_flowers: summer, a summer flower).
	view.season = "summer"
	var flower_id: int = int(rows["chamomile"]["id"])
	view._species[flower_id] = {"kind": FloraView.KIND_PLANT, "name": "chamomile", "far_flower": Color(1.0, 1.0, 1.0),
		"season_row": {"kind": "plant", "shape": "flower", "season": ["summer"]}}
	view._slugs[flower_id] = "chamomile"
	var flowers: Dictionary = {
		"ids": PackedInt32Array([(flower_id << 16) | 1, (flower_id << 16) | 2]),
		"positions": PackedVector3Array([Vector3(10.0, 2.0, 20.0), Vector3(30.0, 2.0, 40.0)]),
		"heights": PackedFloat32Array([0.4, 0.4]),
		"yaws": PackedFloat32Array([0.0, 0.0]),
		"stripped": {(flower_id << 16) | 1: true},
	}
	var dots: int = 0

	for draw_plan in view._plan(flowers, FloraView.FAR_FLOWER_BIT)["draws"]:
		if int(draw_plan[0][4]) == FloraView.TIER_FAR_FLOWER:
			dots += int(draw_plan[1])

	check(dots == 1, "a picked chamomile leaves no far dot, the other one has its dot (%d)" % dots)
	view.free()

	# Follow-up (coordinator 1 Jan 2027): a visible grass or reed with a plain yield picks all year. Out of season it gives plant fibre only;
	# cotton grass tinder and stormreed stalks keep their season. A fern-shaped herb with no plain row keeps its season.
	var yes := func(_a): return true

	for grass in ["cotton_grass", "stormreed", "tussock_sedge", "cattail"]:
		check(bool(GatherRules.check(rows[grass], "plant", drops, "winter", yes, yes)["ok"]), "%s picks in winter" % grass)
		check(((drops["by_species"] as Dictionary).get(grass, []) as Array).any(func(r): return str(r[0]) == "plant_fibre"), "%s gives plant fibre (drops.json by_species)" % grass)

	check(not bool(GatherRules.check(rows["hushfern"], "plant", drops, "winter", yes, yes)["ok"]), "a fern-shaped herb with no plain yield still keeps its season")

	# Samphire and plantain look like grass tufts all year: out of season they pick for plain fibre (drops.json off_season) and are cut; their
	# food or medicine keeps its season (coordinator's pick, 1 Jan 2027).
	for tuft in ["samphire", "plantain"]:
		check(bool(GatherRules.check(rows[tuft], "plant", drops, "winter", yes, yes)["ok"]), "%s picks in winter" % tuft)
		var plain: Array = GatherRules.off_season_rows(rows[tuft], drops)
		check(plain.size() > 0 and plain.all(func(r): return str(r[0]) == "plant_fibre"), "%s out of season gives plant fibre only (%s)" % [tuft, str(plain)])

	check(GatherRules.off_season_rows(rows["comfrey"], drops).is_empty(), "a fern-shaped herb (comfrey) has no off-season yield")
	# Inspect says so: not "Out of season" (which reads as nothing to pick) but what E gives; picked bare says picked.
	check(Harvest.harvest_state(false, -1, "Samphire", false, "Plant fiber") == "Out of season: picks for Plant fiber", "Inspect on samphire out of season names the plant fibre pick")
	check(Harvest.harvest_state(false, 0, "Samphire", false, "Plant fiber") == Harvest.PICKED_LINE, "Inspect on picked samphire out of season says picked")
	check(Harvest.harvest_state(false, -1, "Raspberries") == Harvest.OUT_OF_SEASON_LINE, "a plant with no off-season pick still says Out of season")

	# A picked wild banana or prickly pear drops its fruit: both are built per season (flora.json "seasonal"), and the stripped model has fewer
	# vertices (no bunch, no red fruit). Rosemary waits for a new look.
	var materials: Dictionary = {}

	for key in ["bark", "birch_bark", "smooth_bark", "chrome", "ember", "greens", "twig", "fungus", "berry", "fruit", "petal", "broad", "conifer", "palm", "grass", "oak", "willow", "rowan", "maple", "witness", "fern", "herb"]:
		materials[key] = StandardMaterial3D.new()

	var seasonal: Dictionary = FloraView.seasonal_names([], rows.values(), false)

	for shrub in ["wild_banana", "prickly_pear"]:
		var full: int = _verts(TreeBuilder.build_surfaces(rows[shrub], 2.0, 0, false, materials, "summer", false))
		var bare: int = _verts(TreeBuilder.build_surfaces(rows[shrub], 2.0, 0, false, materials, "summer", true))
		check(seasonal.has(shrub) and bare < full, "a picked %s is drawn without its fruit (%d -> %d vertices; seasonal %s)" % [shrub, full, bare, str(seasonal.has(shrub))])

	print("test_grass_pick: %d failures" % failures)
	quit(1 if failures > 0 else 0)
