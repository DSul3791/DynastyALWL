extends SceneTree

# E on a replanted bush (Dave play-test 30 Dec 2026: a raspberry bush dug up with a pickaxe and planted again showed berries and "press E";
# the gather sound played and nothing came). terrain_server _pick_flora reads a planted bush from the planted list; a bush planted in a
# freed slot (the same id as an old plant) is not held back by the old plant's marks. A moved berry bush bears from the next season (TODO W3).
#   godot --headless --path . --script res://src/worldgen/tools/test_replanted_bush_pick.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const PlacerScript := preload("res://src/worldgen/runtime/flora_placer.gd")
const Net := preload("res://src/stream/terrain_net.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var dir: String = "user://test_replanted_bush_pick"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	var said: Array = []
	items.send_notice = func(_p, text): said.append(text)
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return 5000000.0
	items.season_now = func(): return "summer"   # raspberries are a summer crop
	var stamp: Array = [0]   # the season count; a new count is a new season (each stays summer here)
	items.season_stamp = func(): return stamp[0]
	var shown_bare: Array = []
	items.strip_plant = func(_chunk, id): shown_bare.append(id)
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "replanted-bush-key-01")
	items.report_position(1, Vector3(10.0, 10.0, 10.0))
	var inv = items.inventory_of(1)

	var fake: FakeFlora = FakeFlora.new()

	for sp in ["raspberry", "gorse"]:
		var row: Dictionary = items._flora_by_name.get(sp, {})
		check(not row.is_empty(), "%s is a flora species" % sp)
		fake.placer._by_id[int(row.get("id", -1))] = {"kind": PlacerScript.KIND_SHRUB, "name": sp}

	var net: FakeNet = FakeNet.new()
	var host = load("res://scenes/terrain_server/terrain_server.gd").new()
	host.flora = fake
	host.items = items
	host.net = net

	# A raspberry bush planted from the pack stands bare this season (transplant shock, TODO W3); next season E picks its berries, and it stays, bare.
	var raspberries: int = items.table.number_of("raspberries")
	var rasp_id: int = _plant(items, inv, "raspberry_bush", Vector3(11.0, 10.0, 12.0))
	var home: Vector2i = Vector2i(0, 0)
	check(rasp_id >= 0 and not items.dynamic_shrub_info(home, rasp_id).is_empty(), "the raspberry bush is planted (id %d)" % rasp_id)
	check(said.has("A moved bush needs time to settle: it bears from next season.") and shown_bare.has(rasp_id), "the player is told it bears from next season, and the players near see it bare (%s)" % str(shown_bare))
	var before: int = inv.count_of(raspberries)
	items._last_gather.clear()
	check(not host._pick_flora(1, home, rasp_id) and inv.count_of(raspberries) == before, "the season it is planted, E gives nothing")
	stamp[0] = 1
	items._last_gather.clear()
	check(host._pick_flora(1, home, rasp_id), "next season E on the planted raspberry bush picks it")
	check(inv.count_of(raspberries) > before, "and gives raspberries (%d)" % (inv.count_of(raspberries) - before))
	check(net.stripped.has(rasp_id) and not items.dynamic_shrub_info(home, rasp_id).is_empty(), "the bush stays, bare (stripped %s)" % str(net.stripped))
	items._last_gather.clear()
	before = inv.count_of(raspberries)
	check(not host._pick_flora(1, home, rasp_id) and inv.count_of(raspberries) == before, "a second pick this season gives nothing")

	# Picked, dug up and planted again: no second crop this season. The new bush takes a new id (a client keeps the old id bare).
	check(items.remove_dynamic(home, rasp_id), "the bare bush is taken away")
	var again: int = _plant(items, inv, "raspberry_bush", Vector3(11.0, 10.0, 12.0))
	check(again >= 0 and again != rasp_id, "the new bush does not take the freed slot while the server runs (id %d, was %d)" % [again, rasp_id])
	items._last_gather.clear()
	before = inv.count_of(raspberries)
	check(not host._pick_flora(1, home, again) and inv.count_of(raspberries) == before, "a replanted bush gives no second crop this season")
	stamp[0] = 2
	items._last_gather.clear()
	check(host._pick_flora(1, home, again) and inv.count_of(raspberries) > before, "next season the new bush gives raspberries")

	# After a restart the freed slot is free again: a bush planted in it is not held back by the old plant's pick (3 game days).
	items._picked["0,0,%d" % rasp_id] = 5000000.0
	check(items.remove_dynamic(home, again), "the second bush is taken away")
	items._freed_slots.clear()
	var third: int = _plant(items, inv, "raspberry_bush", Vector3(11.0, 10.0, 12.0))
	check(third == rasp_id, "after a restart the new bush takes the first freed slot (id %d, was %d)" % [third, rasp_id])
	stamp[0] = 3
	items._last_gather.clear()
	before = inv.count_of(raspberries)
	check(host._pick_flora(1, home, third) and inv.count_of(raspberries) > before, "next season a bush in a slot picked before gives raspberries")

	# A bush with no berries (gorse): E picks it whole, and it goes from the planted list.
	var gorse_id: int = _plant(items, inv, "gorse_bush", Vector3(8.0, 10.0, 12.0))
	check(gorse_id >= 0, "the gorse bush is planted (id %d)" % gorse_id)
	items._last_gather.clear()
	var gave: bool = host._pick_flora(1, home, gorse_id)
	check(gave and items.dynamic_shrub_info(home, gorse_id).is_empty() and net.cut.has(gorse_id), "E picks the gorse bush, and it goes from the planted list (gave %s, cut %s)" % [str(gave), str(net.cut)])

	# A wild id that is not in the chunk and not planted: nothing.
	items._last_gather.clear()
	check(not host._pick_flora(1, home, (int(items._flora_by_name["raspberry"]["id"]) << 16) | 7), "an unknown plant id gives nothing")

	host.free()
	print("replanted bush pick: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# Plants one `item_id` (given first) at `spot`; returns the planted id, or -1.
func _plant(items, inv, item_id: String, spot: Vector3) -> int:
	var number: int = items.table.number_of(item_id)
	var count: int = items._saplings.size()
	items.action(1, Net.ACT_ADMIN_GIVE, number, 0, 1, Vector3.ZERO)
	items.action(1, Net.ACT_PLANT_BUSH, inv.numbers.find(number), 0, 0, spot)

	if items._saplings.size() != count + 1:
		return -1

	var planted: Dictionary = items._saplings[-1]
	return (int(planted["species"]) << 16) | (0xFFFF - int(planted["slot"]))


# A stand-in for the server's flora (server_flora.gd): chunk (0, 0) with no wild plants.
class FakePlacer:
	var chunk_m: float = 256.0
	var _by_id: Dictionary = {}

	func normalize(chunk: Vector2i) -> Vector2i:
		return chunk


class FakeFlora:
	var placer: FakePlacer = FakePlacer.new()

	func items_of(_chunk: Vector2i) -> Dictionary:
		return {"ids": PackedInt32Array(), "positions": PackedVector3Array(), "heights": PackedFloat32Array()}

	func cut(_chunk: Vector2i, _id: int) -> bool:
		return false


# A stand-in for terrain_net's flora RPCs: it keeps the ids sent.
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
