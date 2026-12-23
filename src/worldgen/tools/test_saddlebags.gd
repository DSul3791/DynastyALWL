extends SceneTree

# Saddlebags (G1 riding 2 S3, fun-stuff/G1_RIDING_2_PLAN.md rules 13-18; taming.json ride.saddlebags; protocol 201). Leather - Saddlebags hang
# on a saddled tame horse and open as container SADDLEBAG_ID: what they hold stays with them; at most 40 kg; a full pack refuses them; reach,
# owner and clan checks on each put and take; one viewer; the tack drop and Wren's buy-back keep the contents; no unsaddling while hung; no War
# saddle; food in them ages.
#   godot --headless --path . --script res://src/worldgen/tools/test_saddlebags.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const AnimalsScript := preload("res://src/stream/server_animals.gd")
const RideRules := preload("res://src/shared/ride_rules.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const CarryRules := preload("res://src/shared/carry_rules.gd")
const DIR := "user://test_saddlebags"
const KEY := "bags-key-00000001"
const KEY2 := "bags-key-00000002"
const GROUND := 10.0
const BAGS := RideRules.SADDLEBAG_ID

var passes: int = 0
var failures: int = 0
var said: Array = []
var clans: Dictionary = {}


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
		print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = _server(true)
	var an = AnimalsScript.new()
	an.ground_height = func(_x, _z): return GROUND
	an.blocked = func(_x, _z): return false
	an.player_positions = func(): return []
	an.setup()
	an.traits = false
	an.hour_now = func(): return 12.0
	items.taming.animals = an
	an.taming = items.taming
	var taming = items.taming
	var at: Vector3 = Vector3(100.0, GROUND, 100.0)
	items.report_position(1, at + Vector3(0.0, 0.9, 0.0))
	taming.admin_ride(1, at, "horse")
	var aid: int = int(taming.rider_of.get(1, 0))
	check(aid != 0, "the test horse is saddled and ridden")

	if aid == 0:
		_done()
		return

	var horse: Dictionary = an.animals[aid]
	var bowl: int = int(horse["tame_bowl"])
	var rec: Dictionary = taming.state(bowl)["tame"]["horse"]
	var bag_n: int = items.table.number_of("leather_saddlebags")
	var inv = items.inventory_of(1)
	items.give(1, bag_n, 1)

	# 1. Hang: on foot, beside it, with a Riding saddle.
	check(taming.act(1, "ride", aid, "hang_bags") == "Get off first.", "in the saddle: get off first")
	taming.dismount(1, "")
	_stand(items, 1, horse["pos"] + Vector3(1.0, 0.0, 0.0))
	rec["saddle_kind"] = "war_saddle"
	check(taming.act(1, "ride", aid, "hang_bags") == "Saddlebags do not hang on a War saddle.", "no saddlebags on a War saddle")
	rec.erase("saddle_kind")
	check(taming.act(1, "ride", aid, "hang_bags").begins_with("The saddlebags hang") and rec.has("bags") and inv.count_of(bag_n) == 0, "the saddlebags hang on the saddle, out of the pack")
	check(taming.act(1, "ride", aid, "unsaddle") == "Take the saddlebags off first.", "no unsaddling while they hang")

	# 2. Open, put and take: the contents stay with them.
	var bread: int = items.table.number_of("bread") if items.table.number_of("bread") > 0 else items.table.number_of("raspberries")
	items.give(1, bread, 3)
	taming.act(1, "ride", aid, "open_bags")
	items.action(1, Net.ACT_CHEST_OPEN, BAGS, 0, 0, Vector3.ZERO)
	check(int(items._chest_viewer.get(1, 0)) == BAGS, "they open as container SADDLEBAG_ID")
	items.action(1, Net.ACT_CHEST_PUT, Array(inv.numbers).find(bread), BAGS, 3, Vector3.ZERO)
	check(_held(items, rec, bread) == 3 and inv.count_of(bread) == 0, "food put in is kept on the horse's record (%d)" % _held(items, rec, bread))
	items.action(1, Net.ACT_CHEST_TAKE, 0, BAGS, 1, Vector3.ZERO)
	check(_held(items, rec, bread) == 2 and inv.count_of(bread) == 1, "one taken back out")

	# 3. At most 40 kg.
	var ingot: int = items.table.number_of("iron_ingot")
	items.give(1, ingot, 200)
	items.action(1, Net.ACT_CHEST_PUT, Array(inv.numbers).find(ingot), BAGS, 200, Vector3.ZERO)
	var kg: float = _bag_kg(items, rec)
	check(_held(items, rec, ingot) > 0 and kg <= 40.0 + 0.01, "the saddlebags hold at most 40 kg (%.1f kg, %d ingots)" % [kg, _held(items, rec, ingot)])
	said.clear()
	items.action(1, Net.ACT_CHEST_PUT, Array(inv.numbers).find(ingot), BAGS, 1, Vector3.ZERO)
	check(said.any(func(t): return str(t).contains("they hold 40 kg")), "full: told they hold 40 kg (%s)" % str(said))

	# 4. Reach, owner, clan and one viewer, on every put and take.
	_stand(items, 1, horse["pos"] + Vector3(5.0, 0.0, 0.0))
	var held_before: int = _held(items, rec, bread)
	items.action(1, Net.ACT_CHEST_TAKE, 0, BAGS, 1, Vector3.ZERO)
	check(_held(items, rec, bread) == held_before, "out of reach: nothing taken")
	_stand(items, 1, horse["pos"] + Vector3(1.0, 0.0, 0.0))
	_stand(items, 2, horse["pos"] + Vector3(-1.0, 0.0, 0.0))
	taming.bag_animal[2] = aid
	items.action(2, Net.ACT_CHEST_OPEN, BAGS, 0, 0, Vector3.ZERO)
	check(int(items._chest_viewer.get(2, 0)) != BAGS, "a stranger cannot open them")
	clans[KEY] = "c1"
	clans[KEY2] = "c1"
	said.clear()
	items.action(2, Net.ACT_CHEST_OPEN, BAGS, 0, 0, Vector3.ZERO)
	check(int(items._chest_viewer.get(2, 0)) != BAGS and said.has("Someone is in the saddlebags."), "a clan mate waits while the owner has them open (%s)" % str(said))
	check(taming.act(2, "ride", aid, "take_bags") == "Someone is in the saddlebags.", "no taking them off while another player is in them")
	_stand(items, 1, horse["pos"] + Vector3(6.0, 0.0, 0.0))
	items.action(2, Net.ACT_CHEST_OPEN, BAGS, 0, 0, Vector3.ZERO)
	check(int(items._chest_viewer.get(2, 0)) == BAGS, "a viewer who walked off holds no lock: the clan mate opens them")
	items.action(2, Net.ACT_CHEST_CLOSE, 0, 0, 0, Vector3.ZERO)
	_stand(items, 1, horse["pos"] + Vector3(1.0, 0.0, 0.0))
	items.action(1, Net.ACT_CHEST_CLOSE, 0, 0, 0, Vector3.ZERO)
	items.action(2, Net.ACT_CHEST_OPEN, BAGS, 0, 0, Vector3.ZERO)
	check(int(items._chest_viewer.get(2, 0)) == BAGS, "closed: the clan mate opens them")
	clans.clear()   # player 2 leaves the clan with the window still open: the next put is refused
	var stone: int = items.table.number_of("stone")
	items.give(2, stone, 1)
	var held_stone: int = _held(items, rec, stone)
	items.action(2, Net.ACT_CHEST_PUT, Array(items.inventory_of(2).numbers).find(stone), BAGS, 1, Vector3.ZERO)
	check(_held(items, rec, stone) == held_stone and items.inventory_of(2).count_of(stone) == 1, "out of the clan: a put is refused, checked on every put")
	items.action(2, Net.ACT_CHEST_CLOSE, 0, 0, 0, Vector3.ZERO)

	# The carry limit holds when taking out: a horse's saddlebags are not a load already carried.
	items.action(1, Net.ACT_CHEST_OPEN, BAGS, 0, 0, Vector3.ZERO)
	items.vitals_of(1)["weight"] = 1.0   # a tiny body: nothing more fits
	var ingots_in: int = _held(items, rec, ingot)
	var ingot_slot: int = -1
	var rows: Array = rec["bags"].get("bag", [])

	for r in rows.size():
		if int(rows[r][0]) == ingot:
			ingot_slot = r

	items.action(1, Net.ACT_CHEST_TAKE, ingot_slot, BAGS, ingots_in, Vector3.ZERO)
	check(_held(items, rec, ingot) == ingots_in, "taking out obeys the carry limit (%d of %d left in)" % [_held(items, rec, ingot), ingots_in])
	items.vitals_of(1)["weight"] = 5000.0
	items.action(1, Net.ACT_CHEST_CLOSE, 0, 0, 0, Vector3.ZERO)

	# Kept over a restart.
	items._dirty = true
	items.save()
	items._finish_writer()
	var again = _server(false)
	var bowl_again: Dictionary = {}

	for id in again._items:
		if str(again._items[id].get("struct", {}).get("kind", "")) == "food_bowl":
			bowl_again = again._items[id]

	var rec_again: Dictionary = bowl_again.get("struct", {}).get("taming", {}).get("tame", {}).get("horse", {})
	check(_held(again, rec_again, ingot) == ingots_in and _held(again, rec_again, bread) == _held(items, rec, bread), "the saddlebags and what they hold survive a restart (%d/%d ingots, bowl %s)" % [_held(again, rec_again, ingot), ingots_in, str(bowl_again.get("struct", {}).get("kind", "none"))])

	# 5. Take them off: the contents come along; a full pack refuses.
	items.vitals_of(1)["weight"] = 1.0   # a tiny body: nothing more fits
	check(taming.act(1, "ride", aid, "take_bags") == "No room in your pack.", "a full pack refuses the saddlebags")
	items.vitals_of(1)["weight"] = 5000.0
	check(taming.act(1, "ride", aid, "take_bags").begins_with("You take the saddlebags") and not rec.has("bags") and inv.count_of(bag_n) == 1, "taken off into the pack")
	var slot: int = Array(inv.numbers).find(bag_n)
	check(slot >= 0 and (inv.inst_of(slot).get("bag", []) as Array).size() > 0, "they keep what they hold in the pack")

	# 6. Never lost, never doubled: forget (starved, struck) and a bowl that goes drop exactly one.
	taming.act(1, "ride", aid, "hang_bags")
	var before_forget: Array = items._items.keys()
	taming.forget(bowl, "horse")
	var forgot: Array = items._items.keys().filter(func(k): return not before_forget.has(k) and int(items._items[k]["number"]) == bag_n)
	check(forgot.size() == 1, "forgotten by its bowl: one copy of the saddlebags drops (%d)" % forgot.size())
	if forgot.size() > 0:
		items._items.erase(forgot[0])

	items.give(1, bag_n, 1)
	var it_bowl: Dictionary = items._items[bowl]
	it_bowl["struct"]["taming"]["tame"]["donkey_test"] = {"saddle": true, "bags": {"bag": [[stone, 1, 0]]}}
	var before_gone: Array = items._items.keys()
	taming.bowl_gone(bowl, it_bowl)
	var gone: Array = items._items.keys().filter(func(k): return not before_gone.has(k) and int(items._items[k]["number"]) == bag_n)
	check(gone.size() == 1 and (items._items[gone[0]].get("inst", {}).get("bag", []) as Array).size() == 1, "a bowl that goes: one copy drops, with what it holds (%d)" % gone.size())
	it_bowl["struct"]["taming"]["tame"].erase("donkey_test")

	# 7. The tack drop keeps the contents.
	taming.tether(horse, bowl, items._items[bowl]["pos"], KEY)
	taming.state(bowl)["tame"]["horse"] = {"saddle": true, "by": KEY, "fed_day": taming._today()}   # forgotten above: a fresh record, saddled
	rec = taming.state(bowl)["tame"]["horse"]
	horse["saddled"] = true
	taming.act(1, "ride", aid, "hang_bags")
	rec["bags"] = {"bag": [[stone, 1, 0]]}   # the fresh bags hold a stone
	var before_drop: Array = items._items.keys()
	taming.untie(horse)
	var dropped: Array = items._items.keys().filter(func(k): return not before_drop.has(k) and int(items._items[k]["number"]) == bag_n)
	check(dropped.size() == 1 and (items._items[dropped[0]].get("inst", {}).get("bag", []) as Array).size() > 0 and float(items._items[dropped[0]].get("left", 0.0)) >= float(items.CLEARED_LIFETIME_S) - 1.0, "gone wild: the saddlebags drop with what they hold and never despawn (%d dropped, hung %s)" % [dropped.size(), str(rec.has("bags"))])

	# 8. Food in them ages.
	var spoil_rec: Dictionary = {"bags": {"bag": [[bread, 2, 0]]}}
	var spoil_bowl: int = bowl
	taming.state(spoil_bowl)["tame"]["mule_test"] = spoil_rec
	var aged: bool = taming.spoil_saddlebags(func(_place, _at): return 50)
	taming.state(spoil_bowl)["tame"].erase("mule_test")
	check(aged and int((spoil_rec["bags"]["bag"] as Array)[0][2]) > 0, "food in saddlebags ages as in a pack (%s)" % str(spoil_rec["bags"]))
	_done()


func _server(_fresh: bool):
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_chest = func(_p, _id, _b): pass
	items.send_notice = func(_p, t): said.append(str(t))
	items.ground_height = func(_x, _z): return GROUND
	items.game_seconds = func(): return 10.0 * 3600.0 + 50.0 * 86400.0
	items.rain_now = func(): return 0.0
	items.same_clan = func(a: String, b: String) -> bool: return clans.has(a) and clans.get(a) == clans.get(b)
	items.setup(ItemTableScript.load_default(), DIR)
	items.peer_connected_hello(1, KEY)
	items.peer_connected_hello(2, KEY2)
	return items


func _stand(items, peer: int, at: Vector3) -> void:
	items.report_position(peer, Vector3(at.x, GROUND + 0.9, at.z))


func _held(_items, rec: Dictionary, number: int) -> int:
	var n: int = 0

	for row in rec.get("bags", {}).get("bag", []):
		if int(row[0]) == number:
			n += int(row[1])

	return n


func _bag_kg(items, rec: Dictionary) -> float:
	var kg: float = 0.0

	for row in rec.get("bags", {}).get("bag", []):
		kg += CarryRules.weight_of(items.table.id_of(int(row[0])), items._carry_cfg) * float(row[1])

	return kg


func _done() -> void:
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
