extends SceneTree

# E on a replanted bush (Dave play-test 30 Dec 2026: a raspberry bush dug up with a pickaxe and planted again showed berries and "press E";
# the gather sound played and nothing came). terrain_server _pick_flora reads a planted bush from the planted list; a bush planted in a
# freed slot (the same id as an old plant) is not held back by the old plant's marks. A bush picked bare, dug up and planted again stays bare
# until the season changes (TODO W3).
#   godot --headless --path . --script res://src/worldgen/tools/test_replanted_bush_pick.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const PlacerScript := preload("res://src/worldgen/runtime/flora_placer.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const HeldTool := preload("res://src/worldgen/tools/held_tool.gd")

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
	items.shrub_info = func(chunk, id) -> Dictionary: return items.dynamic_shrub_info(chunk, id)   # the pickaxe digs up planted bushes
	items.cut_tree = func(chunk, id) -> bool: return items.remove_dynamic(chunk, id)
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

	# A raspberry bush planted from the pack (Dave's play-test): E picks its berries, and it stays, bare.
	var raspberries: int = items.table.number_of("raspberries")
	var rasp_id: int = _plant(items, inv, "raspberry_bush", Vector3(11.0, 10.0, 12.0))
	var home: Vector2i = Vector2i(0, 0)
	check(rasp_id >= 0 and not items.dynamic_shrub_info(home, rasp_id).is_empty(), "the raspberry bush is planted (id %d)" % rasp_id)
	check(not shown_bare.has(rasp_id), "a bush dug up unpicked bears at once")
	var before: int = inv.count_of(raspberries)
	items._last_gather.clear()
	check(host._pick_flora(1, home, rasp_id), "E on the planted raspberry bush picks it")
	check(inv.count_of(raspberries) > before, "and gives raspberries (%d)" % (inv.count_of(raspberries) - before))
	check(net.stripped.has(rasp_id) and not items.dynamic_shrub_info(home, rasp_id).is_empty(), "the bush stays, bare (stripped %s)" % str(net.stripped))
	items._last_gather.clear()
	before = inv.count_of(raspberries)
	check(not host._pick_flora(1, home, rasp_id) and inv.count_of(raspberries) == before, "a second pick this season gives nothing")

	# Transplant shock (TODO W3): the bare bush dug up and planted again gives no second crop this season. The new bush takes a new id (a client
	# keeps the old id bare).
	var bush: int = items.table.number_of("raspberry_bush")
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_pickaxe"), 0, 1, Vector3.ZERO)
	_dig(items, rasp_id)
	check(items.dynamic_shrub_info(home, rasp_id).is_empty() and inv.count_of(bush) == 1, "the pickaxe digs the bare bush up whole (%d in the pack)" % inv.count_of(bush))
	var again: int = _plant_from_pack(items, inv, "raspberry_bush", Vector3(11.0, 10.0, 12.0))
	check(again >= 0 and again != rasp_id, "the new bush does not take the freed slot while the server runs (id %d, was %d)" % [again, rasp_id])
	check(shown_bare.has(again) and said.has("That bush was picked this season: no crop from it until the next."), "planted again it is bare, and the player is told why")
	items._last_gather.clear()
	before = inv.count_of(raspberries)
	check(not host._pick_flora(1, home, again) and inv.count_of(raspberries) == before, "a picked bush replanted gives no second crop this season")
	stamp[0] = 1
	items._last_gather.clear()
	check(host._pick_flora(1, home, again) and inv.count_of(raspberries) > before, "next season the replanted bush gives raspberries")

	# Picked last season, dug up and planted this season: it bears at once.
	stamp[0] = 2
	_dig(items, again)
	var moved: int = _plant_from_pack(items, inv, "raspberry_bush", Vector3(11.0, 10.0, 12.0))
	items._last_gather.clear()
	before = inv.count_of(raspberries)
	check(moved >= 0 and not shown_bare.has(moved) and host._pick_flora(1, home, moved) and inv.count_of(raspberries) > before, "a bush picked last season, moved this season, bears at once")

	# Picked bare and dug up in one season, planted in the next: it bears (a dig counts only in its own season).
	_dig(items, moved)
	stamp[0] = 3
	var later: int = _plant_from_pack(items, inv, "raspberry_bush", Vector3(11.0, 10.0, 12.0))
	items._last_gather.clear()
	before = inv.count_of(raspberries)
	check(later >= 0 and not shown_bare.has(later) and host._pick_flora(1, home, later) and inv.count_of(raspberries) > before, "a bush picked bare and dug up last season, planted this season, bears")

	# After a restart the freed slot is free again: a bush planted in it is not held back by the old plant's pick (3 game days).
	items._picked["0,0,%d" % rasp_id] = 5000000.0
	items._stripped["0,0"][rasp_id] = 2
	check(items.remove_dynamic(home, later), "the moved bush is taken away")
	items._freed_slots.clear()
	var third: int = _plant(items, inv, "raspberry_bush", Vector3(11.0, 10.0, 12.0))
	check(third == rasp_id, "after a restart the new bush takes the first freed slot (id %d, was %d)" % [third, rasp_id])
	items._last_gather.clear()
	before = inv.count_of(raspberries)
	check(host._pick_flora(1, home, third) and inv.count_of(raspberries) > before, "a bush in a slot picked bare before gives raspberries at once")

	# A bush with no berries (gorse): E picks it whole, and it goes from the planted list.
	var gorse_id: int = _plant(items, inv, "gorse_bush", Vector3(8.0, 10.0, 12.0))
	check(gorse_id >= 0, "the gorse bush is planted (id %d)" % gorse_id)
	items._last_gather.clear()
	var gave: bool = host._pick_flora(1, home, gorse_id)
	check(not shown_bare.has(gorse_id), "a bush with no crop is never marked bare")
	check(gave and items.dynamic_shrub_info(home, gorse_id).is_empty() and net.cut.has(gorse_id), "E picks the gorse bush, and it goes from the planted list (gave %s, cut %s)" % [str(gave), str(net.cut)])

	# A wild id that is not in the chunk and not planted: nothing.
	items._last_gather.clear()
	check(not host._pick_flora(1, home, (int(items._flora_by_name["raspberry"]["id"]) << 16) | 7), "an unknown plant id gives nothing")

	# Picked bare, dug up, and the player leaves and joins again: planted the same season, it stays bare (the mark goes by the player, not the connection).
	_dig(items, third)
	check(inv.count_of(bush) == 1, "the bare bush is dug up into the pack")
	items.peer_left(1)
	items.peer_connected_hello(2, "replanted-bush-key-01")
	items.report_position(2, Vector3(10.0, 10.0, 10.0))
	var inv2 = items.inventory_of(2)
	var planted_before: int = items._saplings.size()
	items.action(2, Net.ACT_PLANT_BUSH, inv2.numbers.find(bush), 0, 0, Vector3(11.0, 10.0, 12.0))
	check(items._saplings.size() == planted_before + 1, "after joining again the bush is planted from the saved pack")

	if items._saplings.size() == planted_before + 1:
		var rejoined: Dictionary = items._saplings[-1]
		check(shown_bare.has((int(rejoined["species"]) << 16) | (0xFFFF - int(rejoined["slot"]))), "and it stays bare: leaving and joining again gives no second crop")

	host.free()
	print("replanted bush pick: %d failures" % failures)
	quit(1 if failures > 0 else 0)


# Digs planted bush `id` up with the pickaxe (two blows).
func _dig(items, id: int) -> void:
	for _blow in 2:
		items._last_hit.clear()
		items.action(1, Net.ACT_HIT_SHRUB, id, 0, 0, Vector3(float(HeldTool.slot_of(items, "pick") + 1), 0.0, 0.0))


# Plants one `item_id` from the pack at `spot`; returns the planted id, or -1.
func _plant_from_pack(items, inv, item_id: String, spot: Vector3) -> int:
	var number: int = items.table.number_of(item_id)
	var count: int = items._saplings.size()
	items.action(1, Net.ACT_PLANT_BUSH, inv.numbers.find(number), 0, 0, spot)

	if items._saplings.size() != count + 1:
		return -1

	var planted: Dictionary = items._saplings[-1]
	return (int(planted["species"]) << 16) | (0xFFFF - int(planted["slot"]))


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
