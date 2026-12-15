extends SceneTree

# The approved Meshy models' switch (src/client/model_files.gd, data/look/model_files.json): every row names a real piece or item and a file in a
# known group; with no model files (Lane B, cloud clones) every look is the code-built one, unchanged; with a model (a small scene made here, so the
# test needs no files) the code-built meshes go, its solids and hooks stay, doors take one copy a leaf (a double's second mirrored), and gates,
# lids and cage doors open.
#   godot --headless --path . --script res://src/worldgen/tools/test_model_files.gd

const ModelFiles := preload("res://src/client/model_files.gd")
const LookTable := preload("res://src/client/look_table.gd")
const BasicLook := preload("res://src/client/basic_look.gd")
const PieceLook := preload("res://src/client/piece_look.gd")
const ItemTable := preload("res://src/shared/item_table.gd")

const RAISED := ["wall_torch", "chandelier"]   # the wall torch's backplate at 1.5 m on the wall, the chandelier from its hook at 2.3 m

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)


func _init() -> void:
	var data: Dictionary = ModelFiles.data()
	var structures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json")).get("structures", {})
	var groups: Dictionary = data.get("import", {})
	var placed: Dictionary = data.get("placed", {})
	var held: Dictionary = data.get("held", {})
	check(placed.size() > 200 and held.size() > 60, "the manifest lists the placed pieces (%d) and held items (%d)" % [placed.size(), held.size()])

	for kind in placed:
		var row: Dictionary = placed[kind]
		check(structures.has(kind), "placed %s is a structures.json kind" % kind)
		check((groups.has(str(row["file"]).get_slice("/", 0)) or str(row["file"]).begins_with("res://")) and str(row["file"]).ends_with(".glb"), "placed %s: %s is a .glb in an import group or already in the game" % [kind, row["file"]])
		check(row.get("fixture_shift", [0, 0, 0]).size() == 3, "placed %s: a fixture shift is x, y, z" % kind)
		check(row.get("embers", [0, 0, 0, 1, 1]).size() == 5 and float(row.get("embers", [0, 0, 0, 1, 1])[3]) > 0.0, "placed %s: embers are x, y, z, width, depth" % kind)
		# Nothing standing on the ground is lifted off it (Lane A 4 Dec 2026: the standing torch drawn from the hand torch floated 0.28 m up); only a
		# piece on a wall or hanging from its hook is raised, and the files stand with their foot at y = 0.
		check(float(row.get("at", [0, 0, 0])[1]) <= 0.0 or kind in RAISED, "placed %s: its model is not lifted off the ground" % kind)
		check(str(row.get("kind", "whole")) in ["whole", "door", "gate", "lid", "lift_lid", "cage", "mill"], "placed %s: a known kind of moving part" % kind)
		check(bool(row.get("open", false)) == str(kind).ends_with("_open"), "placed %s: open only for an open look" % kind)
		var backing_ok: bool = true

		for box in row.get("backing", []):   # plain boxes under a model with slits: size and centre, all within the 4 m piece
			backing_ok = backing_ok and box.size() == 6 and float(box[0]) > 0.0 and float(box[1]) > 0.0 and float(box[2]) > 0.0 and absf(float(box[3])) <= 2.0 and absf(float(box[5])) <= 2.0

		check(backing_ok, "placed %s: each backing box is size x, y, z and centre x, y, z inside the piece" % kind)

	for id in held:
		check(groups.has(str(held[id]["file"]).get_slice("/", 0)), "held %s: %s is in an import group" % [id, held[id]["file"]])
		check(float(held[id].get("model_length_m", 0.0)) > 0.0, "held %s: a real length" % id)

	# The dropped and carried things (Dave 5 Dec 2026 "ok push all models"): each a real item, in an import group, a real length, a plain turn,
	# never also a held row, and read when first drawn, not at the join (a GTX 1050 must not load 700 files at once).
	var items: Dictionary = data.get("items", {})
	var table = ItemTable.load_default()
	check(items.size() > 700, "the manifest lists the dropped and carried things (%d)" % items.size())

	for id in items:
		var row: Dictionary = items[id]
		check(table.has_id(str(id)), "items %s is an item" % id)
		check(not held.has(id), "items %s is not also a held row" % id)
		check(groups.has(str(row["file"]).get_slice("/", 0)) and str(row["file"]).ends_with(".glb"), "items %s: %s is a .glb in an import group" % [id, row["file"]])
		check(float(row.get("model_length_m", 0.0)) > 0.0 and float(row.get("model_length_m", 0.0)) < 4.0, "items %s: a real length" % id)
		var axes: Array = row.get("model_turn", [[1, 0, 0], [0, 1, 0], [0, 0, 1]])
		var turn: Basis = Basis(Vector3(axes[0][0], axes[0][1], axes[0][2]), Vector3(axes[1][0], axes[1][1], axes[1][2]), Vector3(axes[2][0], axes[2][1], axes[2][2]))
		check(turn.is_conformal() and absf(turn.determinant() - 1.0) < 0.001, "items %s: model_turn is a plain turn" % id)
		check(ModelFiles.is_item_model(str(id)), "items %s: read when first drawn, not at the join" % id)

		if ModelFiles.scene(str(row["file"])) == null:   # with the models imported (Lane A) this reads every file once: a PC test
			check(ModelFiles.held_look(str(id)).is_empty() and BasicLook.entry(str(id)) == BasicLook.base_entry(str(id)), "%s: no model file, its look is unchanged" % id)
			continue

		# The file is here: drawn at its real length along x, centred, and a long thing (a shovel, an arrow, a rod) lies along x, never metres long.
		var item_mesh: Mesh = BasicLook.mesh_for(str(id))
		var item_box: AABB = item_mesh.get_aabb() if item_mesh != null else AABB()
		check(item_mesh != null and absf(item_box.size.x - float(row["model_length_m"])) < 0.01 and item_box.get_center().length() < 0.01, "%s: drawn from its model, %.3f m along x (row %.3f), centred" % [id, item_box.size.x, float(row["model_length_m"])])

		if str(BasicLook.base_entry(str(id)).get("shape", "")) in ["shovel", "hoe", "hammer", "torch", "rod", "arrow"]:
			check(item_box.size.x >= maxf(item_box.size.y, item_box.size.z), "%s: a long thing lies along x (%.2f x %.2f x %.2f m)" % [id, item_box.size.x, item_box.size.y, item_box.size.z])

	check(not ModelFiles.is_item_model("bronze_axe"), "a held tool's model is still read ahead at the join")

	# No model files in this clone: nothing changes. (On a machine with the models imported, only the rows whose file is here are skipped.)
	for kind in placed:
		var state: int = int(structures[kind].get("state", -1))

		if str(placed[kind]["file"]).begins_with("res://") or ModelFiles.scene(str(placed[kind]["file"])) != null:   # a model already in the game (an LFS stub where models are left out)
			continue

		var look: String = str(structures[kind].get("look", ""))

		if not LookTable.has_look(look):
			continue

		var built: Node3D = LookTable.build(look)
		var before: int = _count(built, "MeshInstance3D")
		check(ModelFiles.dress(state, built) == built and _count(built, "MeshInstance3D") == before and built.get_node_or_null(ModelFiles.MODEL_NODE) == null, "%s: no model file, the code-built look is drawn unchanged" % kind)
		built.free()

	# The Tent (Dave 4 Dec 2026, R-BUILD-TENT): a wall tent, solid at its walls, back and roof and open at the front; the server's roof box is the
	# drawn tent. Dave: "Make sure the tent is tall enough that if you have a bed inside, you can stand on top of the bed without hitting the your head
	# on the roof": a 1.8 m player (the standing capsule) on the top of every bed has 0.1 m or more under the eaves, the lowest of the roof.
	var tent: Node3D = LookTable.build("tent")
	var tent_def: Dictionary = structures["tent"]
	check(tent.find_children("*", "StaticBody3D", true, false).size() == 7, "tent: its walls, back, gables and roof are solid")
	check(is_equal_approx(float(tent_def["half_x"]), PieceLook.TENT_HALF_X) and is_equal_approx(float(tent_def["half_z"]), PieceLook.TENT_HALF_Z) and is_equal_approx(float(tent_def["height"]), PieceLook.TENT_RIDGE_Y) and is_equal_approx(float(tent_def["eave_m"]), PieceLook.TENT_EAVE_Y), "tent: structures.json's roof box and eaves are the drawn tent")
	tent.free()

	for bed in ["rough_bed", "straw_bed", "feather_bed", "canopy_bed"]:
		var built_bed: Node3D = LookTable.build(str(structures[bed]["look"]))
		var bed_top: float = 0.0

		for body in built_bed.find_children("*", "CollisionShape3D", true, false):
			var box_shape: BoxShape3D = (body as CollisionShape3D).shape as BoxShape3D

			if box_shape != null:
				bed_top = maxf(bed_top, (body as CollisionShape3D).position.y + box_shape.size.y * 0.5)

		check(bed_top > 0.2 and bed_top + 1.8 + 0.1 <= PieceLook.TENT_EAVE_Y, "tent: standing on a %s (its top %.2f m) a 1.8 m player clears the eaves at %.2f m" % [bed, bed_top, PieceLook.TENT_EAVE_Y])
		built_bed.free()

	check(ModelFiles.fixture_shift(int(structures["wall_torch"]["state"]), PieceLook.wall_torch(false)) == Vector3.ZERO, "a code-built wall torch's flames do not move")
	var cold: Node3D = PieceLook.wall()
	cold.name = "FireBase"
	var ring: Node3D = Node3D.new()
	ring.add_child(cold)

	if ModelFiles.scene(str(placed["campfire"]["file"])) == null:
		check(ModelFiles.dress_part(ring, "campfire", "FireBase") == ring and ring.get_node_or_null("FireBase") == cold, "no campfire model file: the stone ring stays")

	ring.free()

	for id in held:
		if ModelFiles.scene(str(held[id]["file"])) == null:
			check(ModelFiles.held_node(str(id)) == null, "%s: no model file, no held model node" % id)

		if ModelFiles.held_look(str(id)).is_empty():
			check(BasicLook.entry(str(id)) == BasicLook.base_entry(str(id)), "%s: no model file, its look row is unchanged" % id)

	# A model made here: a body, a lid on a hinge and a gate leaf.
	var fake: PackedScene = _fake_model()

	# A single door: one copy on its one leaf, at the leaf's hinge; the leaf's solid kept.
	var door: Node3D = PieceLook.door_look("crude", "single", false)
	var solids: int = _count(door, "CollisionShape3D")
	ModelFiles.dress_as(door, {"file": "x.glb", "kind": "door"}, fake)
	check(_count(door, "CollisionShape3D") == solids, "door: its solids are kept")
	check(_models(door).size() == 1, "single door: one model")
	check(_drawn_meshes(door) == _count(_models(door)[0], "MeshInstance3D"), "single door: only the model's meshes are drawn")
	door.free()

	# A double door, open: one copy on each swung leaf, the second mirrored in x.
	var pair: Node3D = PieceLook.door_look("crude", "double", true)
	ModelFiles.dress_as(pair, {"file": "x.glb", "kind": "door", "open": true}, fake)
	var leaves: Array = _models(pair)
	check(leaves.size() == 2 and (leaves[0] as Node3D).scale.x > 0.0 and (leaves[1] as Node3D).scale.x < 0.0, "double door: two models, the second mirrored")
	check(leaves.size() == 2 and absf((leaves[0] as Node3D).get_parent().rotation.y) > 1.0, "open double door: the models sit on the swung leaves")
	pair.free()

	# A gate: shut it stands in line, open its leaf turns 90 degrees about its hinge, as the code-built gate.
	var gate: Node3D = PieceLook.gate("wood", true)
	var gate_solids: int = _count(gate, "CollisionShape3D")
	ModelFiles.dress_as(gate, {"file": "x.glb", "kind": "gate", "open": true}, fake)
	var leaf: Node3D = gate.get_node(ModelFiles.MODEL_NODE).get_node("leaf_001")
	check(absf(leaf.rotation.y - deg_to_rad(ModelFiles.GATE_OPEN_DEG)) < 0.01, "open gate: the model's leaf turned %.2f" % leaf.rotation.y)
	check(_count(gate, "CollisionShape3D") == gate_solids, "gate: its solids are kept")
	check(ModelFiles.set_open(gate, false) and leaf.rotation.length() < 0.001, "gate: shuts again")
	gate.free()

	# A chest lid turns back about x and comes back; a lift-off lid rises; a cage door turns about y.
	var chest: Node3D = Node3D.new()
	ModelFiles.dress_as(chest, {"file": "x.glb", "kind": "lid"}, fake)
	var lid: Node3D = chest.get_node(ModelFiles.MODEL_NODE).get_node("lid")
	var shut: Transform3D = lid.transform
	check(ModelFiles.set_open(chest, true) and absf(lid.rotation.x - deg_to_rad(ModelFiles.LID_OPEN_DEG)) < 0.01 and lid.position == shut.origin, "chest: the lid turns open on its hinge")
	check(ModelFiles.set_open(chest, false) and lid.transform.is_equal_approx(shut), "chest: the lid shuts")
	chest.free()
	var crate: Node3D = Node3D.new()
	ModelFiles.dress_as(crate, {"file": "x.glb", "kind": "lift_lid"}, fake)
	var top: Node3D = crate.get_node(ModelFiles.MODEL_NODE).get_node("lid")
	var low: float = top.position.y
	check(ModelFiles.set_open(crate, true) and absf(top.position.y - low - ModelFiles.LIFT_M) < 0.001, "crate: the lid lifts off")
	crate.free()
	var whole: Node3D = Node3D.new()
	ModelFiles.dress_as(whole, {"file": "x.glb"}, fake)
	check(not ModelFiles.set_open(whole, true), "a whole piece has nothing to open")
	whole.free()

	# A station keeps its named hooks (the fire's Flames) while its meshes go; a scale and offset from the row are used.
	var station: Node3D = PieceLook.wall()
	var flames: Node3D = Node3D.new()
	flames.name = "Flames"
	var coal: MeshInstance3D = MeshInstance3D.new()
	coal.mesh = BoxMesh.new()
	flames.add_child(coal)
	station.add_child(flames)
	ModelFiles.dress_as(station, {"file": "x.glb", "scale": 1.6, "at": [0.0, 1.5, 0.0]}, fake)
	var drawn: Node3D = station.get_node(ModelFiles.MODEL_NODE)
	check(is_instance_valid(coal) and coal.get_parent() == flames and coal.mesh != null, "a named hook and its meshes are kept")
	check(absf(drawn.scale.x - 1.6) < 0.001 and absf(drawn.position.y - 1.5) < 0.001, "the row's scale and offset are used")
	station.free()

	# A chicken coop's tier (R-ANIMAL-COOP-TIERS): its floor scaled by its birds, its height less (scale_xyz).
	var coop: Node3D = PieceLook.chicken_coop("sturdy", 2.0, 1.25)
	ModelFiles.dress_as(coop, {"file": "x.glb", "scale_xyz": [2.0, 1.25, 2.0]}, fake)
	var coop_model: Node3D = coop.get_node(ModelFiles.MODEL_NODE)
	check(coop_model.scale.is_equal_approx(Vector3(2.0, 1.25, 2.0)), "a coop's model is scaled by its row's scale_xyz (%s)" % coop_model.scale)
	coop.free()

	# The wooden ceiling's backing (data/look/model_files.json floor_section): its boxes under the model, one shared material, no light through.
	var ceiling: Node3D = Node3D.new()
	ModelFiles.dress_as(ceiling, ModelFiles.data()["placed"]["floor_section"], fake)
	var backing: MeshInstance3D = ceiling.get_node_or_null(ModelFiles.MODEL_NODE + "/Backing") as MeshInstance3D
	check(backing != null and backing.mesh != null and backing.mesh.get_surface_count() == 1 and backing.mesh.surface_get_material(0) != null, "the wooden ceiling's model has its backing, one mesh with one material")

	if backing != null and backing.mesh != null:
		var span: AABB = backing.mesh.get_aabb()
		check(absf(span.size.x - 2.0) < 0.001 and absf(span.size.z - 2.0) < 0.001 and absf(span.end.y - 0.095) < 0.001 and absf(span.position.y) < 0.001, "the backing fills the 2 m piece from the joists' foot to inside its boards (%s)" % span)
		var again: Node3D = Node3D.new()
		ModelFiles.dress_as(again, ModelFiles.data()["placed"]["floor_section"], fake)
		check((again.get_node(ModelFiles.MODEL_NODE + "/Backing") as MeshInstance3D).mesh == backing.mesh, "every wooden ceiling shares the one backing mesh")
		again.free()

	ceiling.free()
	# The Rustic log wall's plate down its middle (its notched log ends leave gaps where two walls meet in a line).
	var log_wall: Node3D = Node3D.new()
	ModelFiles.dress_as(log_wall, ModelFiles.data()["placed"]["log_wall"], fake)
	var plate: MeshInstance3D = log_wall.get_node_or_null(ModelFiles.MODEL_NODE + "/Backing") as MeshInstance3D
	check(plate != null and plate.mesh != null and absf(plate.mesh.get_aabb().size.x - 2.0) < 0.001 and absf(plate.mesh.get_aabb().size.y * (log_wall.get_node(ModelFiles.MODEL_NODE) as Node3D).scale.y - 4.0) < 0.05 and plate.mesh.get_aabb().size.z < 0.05, "the log wall has its 2 m by 4 m plate down its middle (the 2.4 m plate scaled with the 2.42 m file to its 4.0 m top: 3.97 m)")
	log_wall.free()

	# A campfire: only its stone ring goes, the flames and light stay, the model at the fire's size; a lit fixture moves by the row's shift.
	var fire: Node3D = Node3D.new()
	var stones: MeshInstance3D = MeshInstance3D.new()
	stones.name = "FireBase"
	stones.mesh = BoxMesh.new()
	fire.add_child(stones)
	var tongue: MeshInstance3D = MeshInstance3D.new()
	tongue.mesh = BoxMesh.new()
	fire.add_child(tongue)
	ModelFiles._scenes["test/campfire.glb"] = fake
	var saved: Dictionary = (ModelFiles.data()["placed"] as Dictionary).get("campfire", {})
	ModelFiles.data()["placed"]["campfire"] = {"file": "test/campfire.glb"}
	ModelFiles.dress_part(fire, "campfire", "FireBase", 1.3)
	ModelFiles.data()["placed"]["campfire"] = saved
	check(fire.get_node_or_null("FireBase") == null and is_instance_valid(tongue) and tongue.get_parent() == fire, "campfire: the ring goes, the flames stay")
	check(absf((fire.get_node(ModelFiles.MODEL_NODE) as Node3D).scale.x - 1.3) < 0.001, "campfire: the model at the fire's size")
	fire.free()

	print("model files: %d placed, %d held, %d failures" % [placed.size(), held.size(), failures])
	quit(failures)


# A small stand-in for an imported .glb: a body, a lid on its hinge and a gate leaf named as Blender's copies import ("leaf.001" -> "leaf_001").
func _fake_model() -> PackedScene:
	var top: Node3D = Node3D.new()

	for part in ["body", "lid", "leaf_001"]:
		var mesh: MeshInstance3D = MeshInstance3D.new()
		mesh.name = part
		mesh.mesh = BoxMesh.new()
		mesh.position = Vector3(-0.9, 0.3, -0.25) if part != "body" else Vector3.ZERO
		top.add_child(mesh)
		mesh.owner = top

	var packed: PackedScene = PackedScene.new()
	packed.pack(top)
	top.free()
	return packed


func _count(node: Node, type: String) -> int:
	return node.find_children("*", type, true, false).size()


func _models(node: Node) -> Array:
	return node.find_children(ModelFiles.MODEL_NODE, "Node3D", true, false)


func _drawn_meshes(node: Node) -> int:
	return node.find_children("*", "MeshInstance3D", true, false).filter(func(m: Node) -> bool: return (m as MeshInstance3D).mesh != null).size()
