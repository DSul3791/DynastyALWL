extends SceneTree

# A drift flower picked with E on the real server path (W6, PR #3242; coordinator 1 Jan 2027: the lane cannot press E, so a headless pick):
# terrain_server _pick_flora -> server_items gather. A drift yarrow gives 1 flower and no seed, is sent bare (the client hides a picked small
# plant: FloraView.hidden_when_picked), gives nothing on a second pick, and stays picked after a save and a load. A patch yarrow at the same
# spots gives its full count and, over 16 spots, some seed (the 30% seed chance). The old-client read: the chunk list a server sends with drift
# plants decodes to the same ids, positions and heights (PlacerScript.encode/decode, unchanged by W6), so a client on the previous build draws
# and picks them as any yarrow. No live old-client join was run (the lane holds one build).
#   godot --headless --path . --script res://src/worldgen/tools/test_drift_pick.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const PlacerScript := preload("res://src/worldgen/runtime/flora_placer.gd")
const FloraView := preload("res://src/flora/flora_view.gd")
const SPOTS := 16

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _items(dir: String):
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _text): pass
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return 5000000.0
	items.season_now = func(): return "summer"
	items.season_stamp = func(): return 7
	items.strip_plant = func(_chunk, _id): pass
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "drift-pick-key-01")
	items.report_position(1, Vector3(10.0, 10.0, 10.0))
	return items


func _host(items, fake):
	var host = load("res://scenes/terrain_server/terrain_server.gd").new()
	host.flora = fake
	host.items = items
	host.net = FakeNet.new()
	return host


func _init() -> void:
	var dir: String = "user://test_drift_pick"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = _items(dir)
	var yarrow: Dictionary = items._flora_by_name.get("yarrow", {})
	check(yarrow.has("drift"), "yarrow is a drift species")
	var sp: int = int(yarrow.get("id", -1))
	var fake: FakeFlora = FakeFlora.new()
	fake.placer._by_id[sp] = {"kind": PlacerScript.KIND_PLANT, "name": "yarrow"}
	var drift_ids: Array = []
	var patch_ids: Array = []

	for n in range(SPOTS):
		var x: float = 8.0 + 15.5 * n   # one spot a 16 m seed cell
		drift_ids.append((sp << 16) | (300 + n))
		fake.add(drift_ids[-1], Vector3(x, 10.0, 20.0), 0.5)
		patch_ids.append((sp << 16) | (PlacerScript.STAND_BASE + n))
		fake.add(patch_ids[-1], Vector3(x, 10.0, 60.0), 0.5)

	var host = _host(items, fake)
	var inv = items.inventory_of(1)
	var flower: int = items.table.number_of("yarrow")
	var seed_id: int = items.table.number_of("yarrow_seed")
	var home := Vector2i(0, 0)
	var ones: bool = true

	for id in drift_ids:
		var before: int = inv.count_of(flower)
		items._last_gather.clear()
		ones = host._pick_flora(1, home, id) and inv.count_of(flower) - before == 1 and ones

	check(ones, "each of %d drift yarrow picks gives 1 flower" % SPOTS)
	check(inv.count_of(seed_id) == 0, "no drift pick gives a seed (%d)" % inv.count_of(seed_id))
	check(host.net.stripped.size() == SPOTS and drift_ids.all(func(id): return host.net.stripped.has(id)), "every picked drift plant is sent bare to the clients")
	check(FloraView.hidden_when_picked(PlacerScript.KIND_PLANT, "yarrow", {}), "a client hides a picked yarrow (it vanishes)")
	items._last_gather.clear()
	var before_again: int = inv.count_of(flower)
	check(not host._pick_flora(1, home, drift_ids[0]) and inv.count_of(flower) == before_again, "a second pick of a drift plant this season gives nothing")
	var patch_gave: int = 0
	var patch_each: bool = true

	for id in patch_ids:
		var before: int = inv.count_of(flower)
		items._last_gather.clear()
		var got: bool = host._pick_flora(1, home, id)
		patch_each = patch_each and got and inv.count_of(flower) - before > 1
		patch_gave += inv.count_of(flower) - before

	check(patch_each, "each patch yarrow pick gives its full count (%d flowers from %d picks)" % [patch_gave, SPOTS])
	check(inv.count_of(seed_id) > 0, "patch picks give seed at the seed chance (%d seeds): only drift plants give none" % inv.count_of(seed_id))

	# Save and load: the drift plants picked stay picked.
	items._dirty = true
	items.save()
	items._finish_writer()
	var again = _items(dir)
	var host2 = _host(again, fake)
	var inv2 = again.inventory_of(1)
	var still: bool = true

	for id in drift_ids:
		again._last_gather.clear()
		var before: int = inv2.count_of(flower)
		still = still and not host2._pick_flora(1, home, id) and inv2.count_of(flower) == before

	check(still, "after a save and a load, no picked drift plant can be picked again this season")
	check(((again._stripped.get("0,0", {}) as Dictionary).size()) >= SPOTS, "the load holds the picked drift plants (%d)" % (again._stripped.get("0,0", {}) as Dictionary).size())

	# The old-client read: a server's chunk list with drift plants decodes unchanged.
	var list: Dictionary = {"ids": PackedInt32Array(fake.ids), "positions": PackedVector3Array(fake.positions), "heights": PackedFloat32Array(fake.heights), "yaws": PackedFloat32Array(fake.yaws)}
	var back: Dictionary = PlacerScript.decode(PlacerScript.encode(list, Vector2.ZERO), Vector2.ZERO)
	var same: bool = back["ids"] == list["ids"]

	for n in range(list["ids"].size()):
		same = same and (back["positions"][n] as Vector3).distance_to(list["positions"][n]) < 0.01 and absf(float(back["heights"][n]) - float(list["heights"][n])) < 0.011

	check(same, "a chunk list with drift plants decodes to the same ids, positions and heights (the client's read, unchanged by W6)")
	print("test_drift_pick: %d failures" % failures)
	quit(1 if failures > 0 else 0)


class FakePlacer:
	var chunk_m: float = 256.0
	var _by_id: Dictionary = {}

	func normalize(chunk: Vector2i) -> Vector2i:
		return chunk


# The server's flora for chunk (0, 0): the wild plants given.
class FakeFlora:
	var placer: FakePlacer = FakePlacer.new()
	var ids: Array = []
	var positions: Array = []
	var heights: Array = []
	var yaws: Array = []

	func add(id: int, at: Vector3, h: float) -> void:
		ids.append(id)
		positions.append(at)
		heights.append(h)
		yaws.append(0.0)

	func items_of(_chunk: Vector2i) -> Dictionary:
		return {"ids": PackedInt32Array(ids), "positions": PackedVector3Array(positions), "heights": PackedFloat32Array(heights)}

	func cut(_chunk: Vector2i, _id: int) -> bool:
		return false


class FakeRpc:
	var ids: Array = []

	func rpc(_chunk = null, a = null, _b = null) -> void:
		if a is PackedInt32Array:
			ids.append_array(Array(a))
		elif a is int:
			ids.append(a)


class FakeNet:
	var flora_stripped_rpc: FakeRpc = FakeRpc.new()
	var flora_cut_rpc: FakeRpc = FakeRpc.new()
	var flora_fruit_rpc: FakeRpc = FakeRpc.new()
	var stripped: Array:
		get: return flora_stripped_rpc.ids
	var cut: Array:
		get: return flora_cut_rpc.ids
	var flora_stripped: FakeRpc:
		get: return flora_stripped_rpc
	var flora_cut: FakeRpc:
		get: return flora_cut_rpc
	var flora_fruit: FakeRpc:
		get: return flora_fruit_rpc
