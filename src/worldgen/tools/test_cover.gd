extends SceneTree

# Cover query checks (COVER_QUERY.md).
#   godot --headless --path . --script res://src/worldgen/tools/test_cover.gd

const Cover := preload("res://src/shared/cover.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


# Built roofs come from structures.json alone (Cover.structure_roof), the same box on client and server (Dave 10 Nov 2026: rain put his torch out
# in a lean-to; the client's hard-coded lean-to box was 1.5 m tall, so his eye was outside it). Every structure with a height and half extents
# is a roof; standing inside a lean-to covers the feet and the eye; and the client no longer builds a box of its own.
# A roof box turns as Godot turns the piece (rotation.y = yaw; Dave 16 Dec 2026: a fire under the ridge of a closed log house set at an angle went out
# in the rain). Four 2 x 2 m panels of a house turned 30 degrees cover the point where they meet, and a long box covers along its own +X.
func _turned_roof_checks() -> void:
	var index = Cover.Index.new()
	var yaw: float = deg_to_rad(30.0)
	var basis: Basis = Basis(Vector3.UP, yaw)
	var corner: Vector3 = Vector3(300.0, 5.0, 300.0)

	for offset in [Vector3(1.0, 0.0, 1.0), Vector3(-1.0, 0.0, 1.0), Vector3(1.0, 0.0, -1.0), Vector3(-1.0, 0.0, -1.0)]:
		var mid: Vector3 = corner + basis * offset
		index.add_roof(Cover.box_roof(Vector2(mid.x, mid.z), 1.0, 1.0, yaw, -1.0e6, 10.0))

	check(Cover.at(corner, index) == 1.0, "four turned panels cover the point where they meet")

	for offset in [Vector3(0.9, 0.0, 0.0), Vector3(0.0, 0.0, 1.9), Vector3(-1.9, 0.0, -1.9)]:
		check(Cover.at(corner + basis * offset, index) == 1.0, "a turned house's roof covers its own floor at %s" % str(offset))

	var long_index = Cover.Index.new()
	long_index.add_roof(Cover.box_roof(Vector2(0.0, 0.0), 6.0, 0.5, yaw, -1.0e6, 10.0))
	check(Cover.at(basis * Vector3(5.0, 1.0, 0.0), long_index) == 1.0, "a turned long box covers along its own +X")
	check(Cover.at(basis * Vector3(0.0, 1.0, 3.0), long_index) == 0.0, "and not across its own Z beyond its half width")


func _structure_roof_checks() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))
	var structures: Dictionary = parsed.get("structures", {}) if typeof(parsed) == TYPE_DICTIONARY else {}
	var lean: Dictionary = structures.get("lean_to", {})
	var roofs: int = 0

	for kind in structures:
		var def: Dictionary = structures[kind]

		if str(def.get("piece_kind", "")) in ["roof_panel", "roof_hip"] or kind == "lean_to":   # the roof panels of every tier (GOALS-REPAIR A-35/A-36) and the corners at both slopes (A-37)
			check(not Cover.structure_roof(def, Vector3.ZERO, 0.0).is_empty(), "%s has a roof box (structures.json height, half_x, half_z)" % kind)
			roofs += 1

	check(roofs >= 10, "the lean-to and the tier roofs were read (%d)" % roofs)
	check(Cover.structure_roof(structures.get("campfire", {"state": 1}), Vector3.ZERO, 0.0).is_empty(), "a structure without a roof has no box")
	var shelter_index = Cover.Index.new()
	var base: Vector3 = Vector3(300.0, 20.0, 300.0)
	shelter_index.add_roof(Cover.structure_roof(lean, base, deg_to_rad(90.0)))
	check(Cover.at(base, shelter_index) == 1.0, "standing in a lean-to the feet are covered")
	check(Cover.at(base + Vector3(0.0, 1.7, 0.0), shelter_index) == 1.0, "and the eye (1.7 m up)")
	check(Cover.at(base + Vector3(1.9, 1.7, 0.0), shelter_index) == 1.0, "near the open front too (turned 90 degrees)")
	check(Cover.at(base + Vector3(0.0, float(lean.get("height", 2.4)) + 0.5, 0.0), shelter_index) == 0.0, "on top of it is open")
	var view_src: String = FileAccess.get_file_as_string("res://src/client/inventory_view.gd")
	check(view_src.find("box_roof(") < 0 and view_src.find("structure_roof(") >= 0, "the client takes its roof boxes from structures.json, not a box of its own")


func _init() -> void:
	var index = Cover.Index.new()
	# species 3: a tree with a 10 m crown (5 m radius), reference height 20 m.
	var info: Callable = func(species_id: int) -> Array: return [0, 10.0, 20.0] if species_id == 3 else ([1, 2.0, 2.0] if species_id == 4 else [])
	var items: Dictionary = {
		"ids": PackedInt32Array([(3 << 16) | 1, (3 << 16) | 2, (4 << 16) | 3, (9 << 16) | 4]),
		"positions": PackedVector3Array([Vector3(100.0, 50.0, 100.0), Vector3(130.0, 50.0, 100.0), Vector3(200.0, 50.0, 200.0), Vector3(300.0, 50.0, 300.0)]),
		"heights": PackedFloat32Array([20.0, 17.0, 2.0, 5.0]),
		"yaws": PackedFloat32Array([0.0, 0.0, 0.0, 0.0]),
	}
	Cover.add_chunk(index, Vector2i(0, 0), items, info)
	check(index.trees == 2, "only trees are indexed (%d)" % index.trees)
	check(Cover.at(Vector3(100.0, 52.0, 100.0), index) == 1.0, "under the crown is covered")
	check(Cover.at(Vector3(104.0, 52.0, 100.0), index) == 1.0, "inside the radius is covered")
	check(Cover.at(Vector3(109.5, 52.0, 100.0), index) == 1.0 and Cover.at(Vector3(110.5, 52.0, 100.0), index) == 0.0, "the sheltered radius is the full crown_m (10 m for a 10 m crown)")
	check(Cover.at(Vector3(111.0, 52.0, 100.0), index) == 0.0, "outside the radius is open")
	check(Cover.at(Vector3(100.0, 80.0, 100.0), index) == 0.0, "above the treetop is open")
	# The smaller grown tree (height 17 of 20, scale 0.85): radius 10 * 0.85 = 8.5 m.
	check(Cover.at(Vector3(138.4, 52.0, 100.0), index) == 1.0 and Cover.at(Vector3(138.6, 52.0, 100.0), index) == 0.0, "crown grows with the tree's size")
	# A sapling (3 m, under SHELTER_MIN_HEIGHT_M) gives no shelter at all (Dave 2026-10-30).
	var young: Dictionary = {"ids": PackedInt32Array([(3 << 16) | 8]), "positions": PackedVector3Array([Vector3(400.0, 50.0, 400.0)]), "heights": PackedFloat32Array([3.0]), "yaws": PackedFloat32Array([0.0])}
	Cover.add_chunk(index, Vector2i(2, 2), young, info)
	check(Cover.at(Vector3(400.0, 52.0, 400.0), index) == 0.0, "a sapling gives no shelter")
	# Dave 10 Nov 2026: an oak of 13 m (two thirds of its species' 19.5 m average) is a tree to stand under, as a 6 m apple tree is: both shelter.
	var oak_info: Callable = func(species_id: int) -> Array: return [0, 9.0, 19.5, true] if species_id == 0 else [0, 3.0, 7.0, false]
	var pair: Dictionary = {"ids": PackedInt32Array([(0 << 16) | 1, (40 << 16) | 2]), "positions": PackedVector3Array([Vector3(500.0, 30.0, 500.0), Vector3(520.0, 30.0, 500.0)]), "heights": PackedFloat32Array([13.0, 6.0]), "yaws": PackedFloat32Array([0.0, 0.0])}
	Cover.add_chunk(index, Vector2i(3, 3), pair, oak_info)
	check(Cover.at(Vector3(502.0, 31.0, 500.0), index) == 1.0, "a 13 m oak shelters")
	check(Cover.at(Vector3(520.5, 31.0, 500.0), index) == 1.0, "and so does a 6 m apple tree")
	index.remove_chunk(Vector2i(3, 3))
	check(Cover.at(Vector3(200.0, 52.0, 200.0), index) == 0.0, "shrubs give no cover")
	check(Cover.at(Vector3(100.0, 52.0, 100.0), null) == 0.0, "no index means open")

	# A crown crossing a cell border is found from the next cell.
	var edge: Dictionary = {"ids": PackedInt32Array([(3 << 16) | 7]), "positions": PackedVector3Array([Vector3(159.0, 0.0, 10.0)]), "heights": PackedFloat32Array([20.0]), "yaws": PackedFloat32Array([0.0])}
	Cover.add_chunk(index, Vector2i(1, 0), edge, info)
	check(Cover.at(Vector3(163.0, 2.0, 10.0), index) == 1.0, "crown across a cell border")

	check(index.discs_near(130.0, 100.0, 10.0).size() == 1, "discs near (%d)" % index.discs_near(130.0, 100.0, 10.0).size())
	check(index.discs_near(1000.0, 1000.0, 10.0).is_empty(), "no discs far away")

	# Felling and dropping chunks.
	index.remove_item(Vector2i(0, 0), (3 << 16) | 1)
	check(Cover.at(Vector3(100.0, 52.0, 100.0), index) == 0.0, "felled tree opens the ground")
	check(Cover.at(Vector3(130.0, 52.0, 100.0), index) == 1.0, "the others stay")
	index.remove_chunk(Vector2i(0, 0))
	check(Cover.at(Vector3(130.0, 52.0, 100.0), index) == 0.0, "dropped chunk is open")
	check(Cover.at(Vector3(163.0, 2.0, 10.0), index) == 1.0, "other chunks stay")
	index.remove_chunk(Vector2i(1, 0))
	check(index.trees == 0, "index empty again (%d)" % index.trees)

	# Lag while running (21 Nov 2026): the server works the crown rows out before its flora lock and drops a chunk cell by cell without a
	# Callable per tree. The rows are what add_chunk indexes, and two chunks sharing a 16 m cell keep each other's trees when one goes.
	check(Cover.tree_rows(items, info).size() == 2, "tree_rows keeps only the trees (%d)" % Cover.tree_rows(items, info).size())
	var shared: Dictionary = {"ids": PackedInt32Array([(3 << 16) | 11]), "positions": PackedVector3Array([Vector3(705.0, 50.0, 705.0)]), "heights": PackedFloat32Array([20.0]), "yaws": PackedFloat32Array([0.0])}
	var neighbour: Dictionary = {"ids": PackedInt32Array([(3 << 16) | 12]), "positions": PackedVector3Array([Vector3(708.0, 50.0, 708.0)]), "heights": PackedFloat32Array([20.0]), "yaws": PackedFloat32Array([0.0])}
	index.set_chunk(Vector2i(7, 7), Cover.tree_rows(shared, info))
	Cover.add_chunk(index, Vector2i(8, 7), neighbour, info)
	check(index.trees == 2, "two chunks in one cell (%d)" % index.trees)
	Cover.add_chunk(index, Vector2i(7, 7), shared, info)
	check(index.trees == 2 and index.discs_near(705.0, 705.0, 2.0).size() == 2, "a chunk made again replaces its own trees, not adds (%d)" % index.trees)
	index.remove_chunk(Vector2i(7, 7))
	check(index.trees == 1 and Cover.at(Vector3(708.0, 52.0, 708.0), index) == 1.0, "dropping one keeps the other's tree in the shared cell")
	check(index.discs_near(705.0, 705.0, 2.0).size() == 1, "and only that one (%d)" % index.discs_near(705.0, 705.0, 2.0).size())
	index.remove_chunk(Vector2i(8, 7))
	check(index.trees == 0 and Cover.at(Vector3(708.0, 52.0, 708.0), index) == 0.0, "both gone")
	# The bare-in-winter flags stay with their own trees when a shared cell is filtered: three trees in one cell, the kept middle one bare.
	var mixed_info: Callable = func(species_id: int) -> Array: return [0, 10.0, 20.0, species_id == 5]
	var first: Dictionary = {"ids": PackedInt32Array([(6 << 16) | 21]), "positions": PackedVector3Array([Vector3(805.0, 50.0, 805.0)]), "heights": PackedFloat32Array([20.0]), "yaws": PackedFloat32Array([0.0])}
	var middle: Dictionary = {"ids": PackedInt32Array([(5 << 16) | 22]), "positions": PackedVector3Array([Vector3(806.0, 50.0, 806.0)]), "heights": PackedFloat32Array([20.0]), "yaws": PackedFloat32Array([0.0])}
	Cover.add_chunk(index, Vector2i(9, 9), first, mixed_info)
	Cover.add_chunk(index, Vector2i(10, 9), middle, mixed_info)
	Cover.add_chunk(index, Vector2i(11, 9), first.duplicate(true), mixed_info)
	index.remove_chunk(Vector2i(9, 9))
	index.remove_chunk(Vector2i(11, 9))
	check(index.trees == 1 and Cover.at(Vector3(806.0, 52.0, 806.0), index) == 1.0, "the middle tree of a shared cell stays (%d)" % index.trees)
	index.leafless = true
	check(Cover.at(Vector3(806.0, 52.0, 806.0), index) == 0.0, "and keeps its bare flag: in winter it shelters nothing")
	index.leafless = false
	index.remove_chunk(Vector2i(10, 9))
	check(index.trees == 0, "shared cell empty again (%d)" % index.trees)

	# Roofs: a yawed box spanning several cells and a disc.
	var roof_index = Cover.Index.new()
	var box: int = roof_index.add_roof(Cover.box_roof(Vector2(500.0, 500.0), 20.0, 3.0, PI * 0.5, 10.0, 14.0))
	check(Cover.at(Vector3(500.0, 12.0, 515.0), roof_index) == 1.0, "under a turned box, far along its length")
	check(Cover.at(Vector3(505.0, 12.0, 515.0), roof_index) == 0.0, "beside the box")
	check(Cover.at(Vector3(500.0, 15.0, 500.0), roof_index) == 0.0, "standing on the roof is not covered")
	check(Cover.at(Vector3(500.0, 9.0, 500.0), roof_index) == 0.0, "below the roof floor is open")
	var disc: int = roof_index.add_roof(Cover.disc_roof(Vector2(0.0, 0.0), 6.0, 0.0, 5.0))
	check(Cover.at(Vector3(4.0, 2.0, 0.0), roof_index) == 1.0, "under the disc")
	check(roof_index.roofs_near(0.0, 0.0, 5.0).size() == 1, "roofs near")
	roof_index.remove_roof(box)
	check(Cover.at(Vector3(500.0, 12.0, 515.0), roof_index) == 0.0, "removed box opens the ground")
	roof_index.remove_roof(disc)
	check(roof_index.roof_count() == 0, "roofs gone")
	_structure_roof_checks()
	_turned_roof_checks()

	# Bare broadleaves in winter (docs/design/cover_by_season_design.md): an oak (species 5) shelters nothing in winter, a
	# spruce (species 6) still does; the oak covers in summer and without the switch; its crown depth (litter) stays; felling keeps step.
	var season_info: Callable = func(species_id: int) -> Array: return [0, 10.0, 20.0, species_id == 5] if species_id in [5, 6] else []
	var wood: Dictionary = {"ids": PackedInt32Array([(5 << 16) | 1, (6 << 16) | 2, (5 << 16) | 3]),
		"positions": PackedVector3Array([Vector3(600.0, 50.0, 600.0), Vector3(640.0, 50.0, 600.0), Vector3(680.0, 50.0, 600.0)]),
		"heights": PackedFloat32Array([20.0, 20.0, 20.0]), "yaws": PackedFloat32Array([0.0, 0.0, 0.0])}
	Cover.add_chunk(index, Vector2i(4, 4), wood, season_info)
	var oak_spot: Vector3 = Vector3(602.0, 52.0, 600.0)
	var spruce_spot: Vector3 = Vector3(642.0, 52.0, 600.0)
	check(Cover.is_deciduous("oak") and not Cover.is_deciduous("spruce"), "oak is deciduous, spruce is not")
	index.leafless = Cover.leafless_for("summer")
	check(Cover.at(oak_spot, index) == 1.0 and Cover.at(spruce_spot, index) == 1.0, "in summer the oak and the spruce both shelter")
	var depth_summer: float = index.crown_depth(oak_spot)
	index.leafless = Cover.leafless_for("winter")
	check(index.leafless and Cover.at(oak_spot, index) == 0.0, "in winter the bare oak shelters nothing")
	check(Cover.at(spruce_spot, index) == 1.0, "and the spruce still does")
	check(is_equal_approx(index.crown_depth(oak_spot), depth_summer) and depth_summer > 0.0, "the bare oak keeps its crown depth (litter stays)")
	check(index.discs_near(640.0, 600.0, 50.0).size() == 1, "the rain mask leaves the bare oaks out (%d discs)" % index.discs_near(640.0, 600.0, 50.0).size())
	index.remove_item(Vector2i(4, 4), (6 << 16) | 2)
	check(Cover.at(spruce_spot, index) == 0.0 and Cover.at(Vector3(682.0, 52.0, 600.0), index) == 0.0, "felling the spruce keeps the bare flags in step (the other oak still bare)")
	index.leafless = false
	check(Cover.at(Vector3(682.0, 52.0, 600.0), index) == 1.0, "and that oak shelters again in spring")
	check(not Cover.leafless_for("spring") and not Cover.leafless_for("autumn"), "only winter is leafless")
	index.remove_chunk(Vector2i(4, 4))

	# Cost: 25k trees in a chunk-sized spread, 10k queries.
	var many: Array = []

	for n in range(25000):
		many.append([n, float(n % 500) * 2.0, float(n / 500) * 2.0, 4.0, 40.0])

	index.set_chunk(Vector2i(5, 5), many)
	var started: int = Time.get_ticks_usec()

	for n in range(10000):
		Cover.at(Vector3(float(n % 400) * 2.5, 1.0, float(n / 400) * 2.5), index)

	print("cover: 10000 queries over 25000 trees took %d ms" % [(Time.get_ticks_usec() - started) / 1000])
	print("cover: %d failures" % failures)
	quit(1 if failures > 0 else 0)
