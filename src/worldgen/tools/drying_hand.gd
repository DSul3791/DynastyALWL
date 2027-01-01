extends RefCounted
# Test helper: a player puts food on a Drying rack, the rack's clock runs for `game_hours`, and the player takes the dried food off
# (drying rack plan, 31 Dec 2026: the rack is a store, no menu; src/shared/drying_rack.gd). Needs the server_items drying hooks.

const Net := preload("res://src/stream/terrain_net.gd")
const Dry := preload("res://src/shared/drying_rack.gd")


# Puts `count` of `item_id` from peer's pack on rack `rack_id`, lets `game_hours` pass, takes every dried item off. Returns how many
# dried items came off.
static func dry(items, peer: int, rack_id: int, item_id: String, count: int, game_hours: float = 60.0) -> int:
	var number: int = items.table.number_of(item_id)
	var inv = items.inventory_of(peer)
	var slot: int = -1

	for s in inv.slot_count:
		if inv.numbers[s] == number:
			slot = s
			break

	if slot < 0:
		return 0

	items.report_position(peer, items._items[rack_id]["pos"] + Vector3(1.0, 0.0, 0.0))
	items.action(peer, Net.ACT_CHEST_OPEN, rack_id, 0, 0, Vector3.ZERO)
	items.action(peer, Net.ACT_CHEST_PUT, slot, rack_id, count, Vector3.ZERO)
	var box = items._chests[int(items._items[rack_id]["struct"]["uid"])]
	Dry.step(box, items.table, game_hours, items._season(), false, 0)   # only the rack's clock runs: a whole spoil tick would age the rest of the walkthrough's food (test_cooking_route 7k-7p covers the tick hook)
	var into: int = items.table.number_of(str(Dry.row_of(items.table, number).get("into", "")))
	var got: int = 0

	for s in box.slot_count:
		if into != 0 and box.numbers[s] == into:
			var n: int = box.counts[s]
			items.action(peer, Net.ACT_CHEST_TAKE, s, rack_id, n, Vector3.ZERO)
			got += n - (box.counts[s] if box.numbers[s] == into else 0)

	return got
