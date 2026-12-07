extends SceneTree

# Every rock breaks (Dave 5 Dec 2026, R-RES-ALL-ROCKS-BREAK: "many of the boulders are making noise when I hit them but not giving any rock. all
# boulders and rocks should be destructible"): the big broken boulders and chunks round a mountain rock (its skirt, src/shared/rock_skirt.gd)
# were drawn and solid but gave nothing. A blow on one now names its rock and chunk; the server breaks that chunk like a boulder, keeps what is
# left of it on the rock's row and in the save, and the client shrinks it and takes it away when it is gone. Plain rocks hold some iron,
# copper and tin (R-RES-BOULDER-ORE, boulders.json trace_ore).
#   godot --headless --path . --script res://src/worldgen/tools/test_rock_chunks.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const RockSkirt := preload("res://src/shared/rock_skirt.gd")

const ROCK := 900001
const SPOT := Vector3(5.0, 10.0, 5.0)

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make(dir_name: String, tool_id: String):
	var dir: String = "user://" + dir_name
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, _t): pass
	items.send_reject = func(_p, _r): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items._boulder_cfg["luck_extra"] = 0.0
	items._boulder_cfg["flint"] = {}
	items.peer_connected_hello(1, "rockchunk001")
	items.vitals_of(1)["weight"] = 5000.0
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of(tool_id), 0, 1, Vector3.ZERO)
	return items


# A mountain rock of radius 2 with a foot field round it, as _lay_out_rock_fields lays it: its key's variant, total by its size.
func lay_rock(items, start: int = -1) -> Dictionary:
	var key: int = items.FIELD_KEY | items.BOULDER_KEY | 77
	var row: Dictionary = {"radius": 2.0, "yaw": 0.0, "field": 1, "skirt": [0.0, 0.0, 0.0, 1], "sv": RockSkirt.variant_for_key(key)}
	row["total"] = items._boulder_stones(2.0)
	items._items[ROCK] = {"number": 0, "count": row["total"] if start < 0 else start, "pos": SPOT, "left": 1.0e9, "scatter": key, "boulder": row}
	return row


func in_hand(items) -> int:
	var inv = items.inventory_of(1)

	for slot in range(inv.slot_count):
		if str(items.table.entry(items.table.id_of(inv.numbers[slot])).get("tool_class", "")) in ["pick", "axe", "hammer"]:
			return slot + 1

	return 0


func blow(items, chunk: int) -> void:
	items._last_hit.clear()
	items.action(1, Net.ACT_HIT, ROCK, Net.HIT_BOULDER, in_hand(items), Vector3(float(chunk + 1), 0.0, 0.0))


func count(items, id: String) -> int:
	return items.inventory_of(1).count_of(items.table.number_of(id))


func _init() -> void:
	# The layout: the same every call, the foot field big, the variant fixed by the key (not the server's running id).
	var foot: Dictionary = RockSkirt.layout(RockSkirt.VARIANTS)
	check((foot["chunks"] as Array).size() > RockSkirt.SKIRT_CHUNKS, "a foot field has many big chunks (%d)" % (foot["chunks"] as Array).size())
	check(RockSkirt.layout(RockSkirt.VARIANTS)["chunks"] == foot["chunks"], "the layout is the same every time")
	check(RockSkirt.variant_for_key(12345) == RockSkirt.variant_for_key(12345) and RockSkirt.variant_for_key(12345) < RockSkirt.VARIANTS, "a rock's skirt variant comes from its key")

	# 1. A pick on a chunk of the broken rock gives stone and wears that chunk, not the rock.
	var a = make("test_rock_chunks_pick", "stone_pickaxe")
	var row: Dictionary = lay_rock(a)
	var v: int = RockSkirt.variant_of(row)
	var n: int = 3
	var at: Vector3 = RockSkirt.chunk_spot(SPOT, row, n)
	check(v >= RockSkirt.VARIANTS and at.is_finite() and Vector2(at.x - SPOT.x, at.z - SPOT.z).length() > 2.0, "chunk %d lies out round the rock (%s)" % [n, str(at)])
	a.report_position(1, at + Vector3(1.0, 1.5, 0.0))
	var whole: int = int(a._items[ROCK]["count"])
	var sig_whole: int = a._plain_sig(a._items[ROCK])

	for k in 6:
		blow(a, n)

	var worked: Array = RockSkirt.worked(a._items[ROCK]["boulder"], n)
	check(count(a, "stone") > 0, "a pick on a chunk of broken rock gives stone (%d)" % count(a, "stone"))
	check(worked.size() == 2 and int(worked[0]) < int(worked[1]) and int(worked[1]) == a._boulder_stones(RockSkirt.chunk_radius(v, 2.0, n)), "the chunk keeps its own stones by its size (%s)" % str(worked))
	check(int(a._items[ROCK]["count"]) == whole, "the rock itself is untouched")
	check(int(worked[1]) - int(worked[0]) == count(a, "stone"), "every stone came out of the chunk")
	check(a._skirt_left.has(int(a._items[ROCK]["scatter"])) and (a._skirt_left[int(a._items[ROCK]["scatter"])] as Dictionary).has(n), "what is left of the chunk is noted for the save")
	check(a._plain_sig(a._items[ROCK]) != sig_whole, "a worked chunk changes its rock's sync signature, so the row is sent again")

	# A blow on a chunk far out of reach is refused.
	a.report_position(1, SPOT + Vector3(40.0, 1.5, 0.0))
	var before: int = count(a, "stone")
	blow(a, n)
	check(count(a, "stone") == before, "a chunk out of reach gives nothing")

	# 2. The rock broken up keeps its row while any of its broken rock is left; the last chunk takes it away.
	var b = make("test_rock_chunks_last", "stone_pickaxe")
	var small: Dictionary = lay_rock(b, 1)
	b.report_position(1, SPOT + Vector3(0.0, 1.5, 1.0))
	blow(b, -1)
	check(b._items.has(ROCK) and int(b._items[ROCK]["count"]) == 0, "a rock broken up stays while its broken rock is there (count 0)")
	check(b._skirt_left.has(int(b._items[ROCK]["scatter"])), "and the save keeps it laid")
	var stones_before: int = count(b, "stone")
	blow(b, -1)
	check(count(b, "stone") == stones_before, "a blow on a rock already broken up gives nothing more")

	small["chunks"] = {}

	for k in RockSkirt.chunk_count(RockSkirt.variant_of(small)):
		small["chunks"][k] = [0, 10] if k > 0 else [1, 10]

	b.report_position(1, RockSkirt.chunk_spot(SPOT, small, 0) + Vector3(1.0, 1.5, 0.0))
	blow(b, 0)
	check(not b._items.has(ROCK), "the last chunk broken takes the rock's row away")

	# 3. The save keeps worked chunks and a rock broken up with its broken rock left; it comes back as it was.
	var c = make("test_rock_chunks_save", "stone_pickaxe")
	lay_rock(c, 0)
	c._chunk_worked(c._items[ROCK], 5, 40, 100)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(c._item_job()["world"]))   # as written to world_items.json
	var d = make("test_rock_chunks_load", "stone_pickaxe")
	d._load_boulders_left(saved)
	var key: int = int(c._items[ROCK]["scatter"])
	check(d._skirt_left.has(key) and RockSkirt.worked({"chunks": d._skirt_left[key]}, 5) == [40, 100], "a worked chunk comes back from the save (%s)" % str(d._skirt_left.get(key, {})))

	# 4. Plain rocks hold some ore (R-RES-BOULDER-ORE): with no landscape (a test) a plain rock gives stone only; trace_ore is in the data.
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/boulders.json"))
	var share: Dictionary = (cfg.get("trace_ore", {}) as Dictionary).get("share", {})
	check(float(share.get("iron", 0.0)) > 0.0 and float(share.get("copper", 0.0)) > 0.0 and float(share.get("tin", 0.0)) > 0.0, "boulders.json gives plain rocks iron, copper and tin (%s)" % str(share))
	check(a._trace_ore({}, SPOT, a.table.entry("stone_pickaxe"), 0.5).is_empty(), "with no resource landscape there is no trace ore (tests keep their counts)")

	# 5. The client: a worked chunk shrinks, a gone one has no shape, and a ray on a chunk names its rock and chunk.
	var view = load("res://src/client/inventory_view.gd").new()
	var holder: Node3D = Node3D.new()
	view._root = holder
	view._queue_rock_hulls()
	var extra: Dictionary = {"radius": 2.0, "yaw": 0.0, "total": 1000, "field": 1, "skirt": [0.0, 0.0, 0.0, 1], "sv": 1}
	view._show_boulder(ROCK, [ROCK, 0, 1000, SPOT, view.BOULDER_STATE, extra])
	var entry: Dictionary = view._boulders[ROCK]
	check(entry["node"] != null and (entry["node"] as Node3D).get_meta("rock_id", 0) == ROCK, "a rock's body names it")
	var chunk_count: int = RockSkirt.chunk_count(int(entry["variant"]))
	check((entry["chunk_shapes"] as Dictionary).size() == chunk_count, "every chunk is solid (%d of %d)" % [(entry["chunk_shapes"] as Dictionary).size(), chunk_count])
	var full_points: PackedVector3Array = ((entry["chunk_shapes"][2] as CollisionShape3D).shape as ConvexPolygonShape3D).points
	var extra2: Dictionary = extra.duplicate(true)
	extra2["chunks"] = {2: [10, 100], 4: [0, 100]}
	extra2["ctaken"] = 190
	view._show_boulder(ROCK, [ROCK, 0, 0, SPOT, view.BOULDER_STATE, extra2])
	var small_points: PackedVector3Array = ((entry["chunk_shapes"][2] as CollisionShape3D).shape as ConvexPolygonShape3D).points
	check(span(small_points) < span(full_points) * 0.6, "a worked chunk's shape shrinks with it (%.2f of %.2f)" % [span(small_points), span(full_points)])
	check(not (entry["chunk_shapes"] as Dictionary).has(4), "a broken-up chunk has no shape")
	var cracks: Dictionary = entry.get("chunk_cracks", {})
	check(cracks.has(2) and not cracks.has(4) and float((cracks[2] as MeshInstance3D).get_instance_shader_parameter("crack")) >= 0.2, "a worked chunk shows cracks from its first blow, a gone one none (Dave 7 Dec 2026: no cracks seen) (%s)" % str(cracks.keys()))
	check((entry["shape"] as CollisionShape3D).disabled and not (entry["lump"] as MeshInstance3D).visible, "a rock broken up has no shape or look of its own")
	var owners: Array = (entry["node"] as CollisionObject3D).get_shape_owners()
	var chunk_shape_index: int = -1

	for o in owners:
		if (entry["node"] as CollisionObject3D).shape_owner_get_owner(o) == entry["chunk_shapes"][2]:
			chunk_shape_index = (entry["node"] as CollisionObject3D).shape_owner_get_shape_index(o, 0)

	var struck: Array = view.rock_struck({"collider": entry["node"], "shape": chunk_shape_index, "position": SPOT})
	check(struck == [ROCK, 2], "a ray on chunk 2 names the rock and chunk 2 (%s)" % str(struck))
	view._rock_refill(view._rock_block_of(view._rock_cell_of(entry)))
	view._rock_unbody(ROCK)
	view._boulders.erase(ROCK)

	for child in holder.get_children():
		child.free()

	holder.free()
	view.free()

	print("test_rock_chunks: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func span(points: PackedVector3Array) -> float:
	var box: AABB = AABB(points[0], Vector3.ZERO)

	for p in points:
		box = box.expand(p)

	return box.size.length()
