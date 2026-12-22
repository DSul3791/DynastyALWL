extends RefCounted

# Sales stalls (Dave 21 Dec 2026, R-TRADE-SALES-STALL): "a vendors display table or shelf that we can put stuff in to tell the npcs around us that
# stuff is for sale. it would only open its normal inventory for the person that made it. for a customer it would open like a simple dialogue
# showing whats for sale and a price. npcs or players can agree to buy it and it just puts the money in the sales stall and gives the customer the
# item. can only sell whatever is in the inventory and it would need a large inventory." Look: "the old time vendors tables at a fair like a
# lemonade stand with an awning".
# A stall is a store (structures.json "stall": true, 60 slots). Its owner alone opens the store as a chest and set a price
# for each item in it; anyone else gets the sale list (stall_list) and buys from it. Prices are per sale lot (items.json sell_lot, 1 for most
# goods), as a trader's shelf. An item with no set price sells at what a trader asks for it (value x coins.json trade.sell_markup). The coin goes
# into the stall's till (struct "stall".till) and is paid into the owner's purse when they open the stall or take it down.
# Town folk buy from a stall that stands inside a town (server_town's tools, packs and build goods, through server_trade town_*_offers), but only at
# up to the most a trader could ask (sell_markup x the shelf supply_max): they never pay more than at a vendor.

const TradePrices := preload("res://src/shared/trade_prices.gd")
const PRICE_MAX := 1000000          # copper a lot: 100 gold
const SHOP_PREFIX := "stall:"       # a town offer's shop name for a stall: "stall:<world id>"
const LIST_EVERY_S := 30.0          # how often the list of stall world ids is made again (town buying reads it)

var host = null                     # ServerItems
var send_list: Callable             # (peer, id, mine, numbers, counts, prices, lots, till): the stall_list message
var in_town: Callable               # (x, z) -> bool: the spot is inside a town (ServerTown.town_at); unset: town folk never buy from stalls
var _ids: Array = []                # world ids of the stalls (made again every LIST_EVERY_S)
var _ids_ms: int = -1000000
var _resend: Dictionary = {}        # Vector2i(peer, world id) -> true: price lists to send once the current action is done (a Take all moves many slots)


func is_stall(it: Dictionary) -> bool:
	return it.has("struct") and bool(host._structures.get(str(it["struct"].get("kind", "")), {}).get("stall", false)) and not it["struct"].has("site")


# Its maker only (Dave: "it would only open its normal inventory for the person that made it"; not their clan). A stall with no owner yet
# belongs to its first opener (ServerItems _chest_action).
func mine(peer: int, it: Dictionary) -> bool:
	var owner: String = str(it["struct"].get("owner", ""))
	return owner == "" or owner == str(host._peer_key.get(peer, ""))


func _data(it: Dictionary) -> Dictionary:
	if typeof(it["struct"].get("stall")) != TYPE_DICTIONARY:
		it["struct"]["stall"] = {"prices": {}, "till": 0}

	return it["struct"]["stall"]


# A saved row's stall data, checked field by field (world_items column 27).
static func clean(raw: Variant) -> Dictionary:
	var out: Dictionary = {"prices": {}, "till": 0}

	if typeof(raw) != TYPE_DICTIONARY:
		return out

	out["till"] = clampi(int(raw.get("till", 0)), 0, 100000000) if typeof(raw.get("till")) in [TYPE_INT, TYPE_FLOAT] else 0

	if typeof(raw.get("prices")) == TYPE_DICTIONARY:
		for id in raw["prices"]:
			if typeof(raw["prices"][id]) in [TYPE_INT, TYPE_FLOAT]:
				out["prices"][str(id)] = clampi(int(raw["prices"][id]), 1, PRICE_MAX)

	return out


# What a trader asks for one lot of item_id: the price a stall shows until its owner sets one.
func trader_price(item_id: String) -> int:
	var row: Dictionary = host.table.entry(item_id)
	return maxi(TradePrices.lot_to_pay(TradePrices.shelf_value(row), float(host._coins_cfg.get("trade", {}).get("sell_markup", 1.2))), 1)


# The most town folk pay for one lot: the dearest a trader's shelf can be (sell_markup x supply_max).
func npc_cap(item_id: String) -> int:
	var trade_cfg: Dictionary = host._coins_cfg.get("trade", {})
	var supply_max: float = float(trade_cfg.get("stock", {}).get("supply_max", 1.2))
	return maxi(TradePrices.lot_to_pay(TradePrices.shelf_value(host.table.entry(item_id)), float(trade_cfg.get("sell_markup", 1.2)) * supply_max), 1)


func price_of(it: Dictionary, item_id: String) -> int:
	return int(_data(it)["prices"].get(item_id, trader_price(item_id)))


func _chest(it: Dictionary):
	return host._chests.get(int(it["struct"].get("uid", 0)))


# How many of item number `number` the stall holds.
func _count(chest, number: int) -> int:
	var n: int = 0

	for slot in chest.slot_count:
		if chest.numbers[slot] == number:
			n += chest.counts[slot]

	return n


# Sends the sale list of stall `id` to `peer`: each item it holds once, in slot order, with its count, its price a lot and the lot.
func send(peer: int, id: int) -> void:
	var it: Dictionary = host._items.get(id, {})
	var chest = _chest(it) if not it.is_empty() else null

	if chest == null or not send_list.is_valid():
		return

	var numbers: PackedInt32Array = PackedInt32Array()
	var counts: PackedInt32Array = PackedInt32Array()
	var prices: PackedInt32Array = PackedInt32Array()
	var lots: PackedInt32Array = PackedInt32Array()

	for slot in chest.slot_count:
		var number: int = chest.numbers[slot]

		if number == 0 or numbers.has(number):
			continue

		var item_id: String = host.table.id_of(number)
		numbers.append(number)
		counts.append(_count(chest, number))
		prices.append(price_of(it, item_id))
		lots.append(TradePrices.shelf_lot(host.table.entry(item_id)))

	var own: bool = mine(peer, it)
	send_list.call(peer, id, own, numbers, counts, prices, lots, int(_data(it)["till"]) if own else 0)


# The owner's price list after their goods moved: once, after the action, however many slots it moved.
func send_soon(peer: int, id: int) -> void:
	if _resend.is_empty():
		_flush_resend.call_deferred()

	_resend[Vector2i(peer, id)] = true


func _flush_resend() -> void:
	var due: Array = _resend.keys()
	_resend = {}

	for key: Vector2i in due:
		send(key.x, key.y)


func _near(peer: int, it: Dictionary) -> bool:
	return host._peer_pos.has(peer) and (host._peer_pos[peer] as Vector3).distance_to(it["pos"]) <= host.CHEST_REACH_M


# The till into the owner's purse (opening the stall, taking it down).
func pay_till(peer: int, it: Dictionary) -> void:
	var data: Dictionary = _data(it)
	var till: int = int(data["till"])

	if till <= 0:
		return

	data["till"] = 0
	host._dirty = true

	for pair in host.purse_breakdown(till):
		host._add_coin(peer, str(pair[0]), int(pair[1]), "trade")

	host._say(peer, "You take %s from the stall's till." % host._coin_words(till))


# ACT_CHEST_OPEN on a stall: the owner takes the till and opens the store as a chest (returns false: ServerItems goes on);
# anyone else gets the sale list instead (returns true: nothing more to do).
func open(peer: int, id: int) -> bool:
	var it: Dictionary = host._items.get(id, {})

	if it.is_empty() or not is_stall(it) or not _near(peer, it):
		return false

	if mine(peer, it):
		if typeof(it["struct"].get("stall")) != TYPE_DICTIONARY:
			it["struct"]["keep_out"] = true   # first opening: its goods are for sale, kept out of the owner's crafting (the owner may untick it)

		_data(it)
		pay_till(peer, it)
		return false   # ServerItems _chest_action opens the store, then sends the price list (send)

	send(peer, id)
	return true


# ACT_STALL_PRICE: the owner sets the price of a lot of item `number` (1 to PRICE_MAX copper).
func set_price(peer: int, id: int, number: int, copper: int) -> void:
	var it: Dictionary = host._items.get(id, {})

	if it.is_empty() or not is_stall(it) or not _near(peer, it) or number <= 0 or host.table.id_of(number) == "":
		return

	if not mine(peer, it):
		host._say(peer, "Only the owner sets the prices.")
		return

	_data(it)["prices"][host.table.id_of(number)] = clampi(copper, 1, PRICE_MAX)
	host._dirty = true
	send(peer, id)


# ACT_STALL_BUY: a customer buys `lots` lots of item `number` (whole stall stock at most). The coin goes into the till. `seen`: the price a lot
# on the buyer's list (0: none sent); a price changed since then refuses the buy, so the owner cannot raise it under a customer's click.
func buy(peer: int, inv, id: int, number: int, lots: int, seen: int = 0) -> void:
	var it: Dictionary = host._items.get(id, {})
	var chest = _chest(it) if not it.is_empty() else null

	if chest == null or not is_stall(it) or number <= 0 or lots <= 0:
		return

	if not _near(peer, it):
		host._say(peer, "Go closer to the stall to buy.")
		return

	if mine(peer, it):
		host._say(peer, "This is your own stall. Open it to take things out.")
		return

	var item_id: String = host.table.id_of(number)
	var lot: int = TradePrices.shelf_lot(host.table.entry(item_id))
	var each: int = price_of(it, item_id)
	var want: int = mini(lots * lot, _count(chest, number))

	if seen > 0 and seen != each:
		host._say(peer, "The price changed. Check it and buy again.")
		send(peer, id)
		return

	if want <= 0:
		host._say(peer, "That is sold out.")
		send(peer, id)
		return

	if host.coins_of(peer) < TradePrices.total_to_pay(each, lot, want):
		host._say(peer, "You cannot afford that.")
		return

	var got: int = 0

	for slot in chest.slot_count:
		if got >= want:
			break

		if chest.numbers[slot] == number:
			var moved: int = host._box_take(peer, inv, chest, slot, want - got)
			got += moved

			if moved == 0:
				break   # the pack is full or too heavy (_box_take said so)

	if got <= 0:
		return

	var cost: int = TradePrices.total_to_pay(each, lot, got)
	host.take_coins(peer, cost)
	_data(it)["till"] = int(_data(it)["till"]) + cost
	host._dirty = true
	host._push_box(id, chest, peer)   # the owner with it open sees the stock go
	host._say(peer, "Bought %d %s for %s." % [got, host.table.sentence_name(number), host._coin_words(cost)])
	send(peer, id)


# --- Town folk (server_trade town_tool_offers, town_item_offers, town_buy) ---

func _town_stalls() -> Array:
	if Time.get_ticks_msec() - _ids_ms >= int(LIST_EVERY_S * 1000.0):
		_ids_ms = Time.get_ticks_msec()
		_ids = []

		for id in host._items:
			if host._items[id].has("struct") and is_stall(host._items[id]):
				_ids.append(id)   # shortcut: one walk over every world item each LIST_EVERY_S; a kept index if stalls get many or the walk shows in the tick

	var out: Array = []

	for id in _ids:
		var it: Dictionary = host._items.get(id, {})

		if not it.is_empty() and is_stall(it) and _chest(it) != null and in_town.is_valid() and bool(in_town.call(float(it["pos"].x), float(it["pos"].z))):
			out.append(id)

	return out


# Lots of item_id on town stalls at no more than npc_cap: [[shop, item id, copper a lot, units a lot]], as town_item_offers.
func item_offers(item_id: String) -> Array:
	var out: Array = []
	var number: int = host.table.number_of(item_id)
	var lot: int = TradePrices.shelf_lot(host.table.entry(item_id))

	if number <= 0:
		return out

	for id in _town_stalls():
		var it: Dictionary = host._items[id]
		var price: int = price_of(it, item_id)

		if _count(_chest(it), number) >= lot and price <= npc_cap(item_id):
			out.append([SHOP_PREFIX + str(id), item_id, price, lot])

	return out


# Tools of tool_class on town stalls at no more than npc_cap: [[shop, item id, copper, durability, value]], as town_tool_offers.
func tool_offers(tool_class: String) -> Array:
	var out: Array = []

	for id in _town_stalls():
		var it: Dictionary = host._items[id]
		var chest = _chest(it)
		var seen: Dictionary = {}

		for slot in chest.slot_count:
			var number: int = chest.numbers[slot]

			if number == 0 or seen.has(number):
				continue

			seen[number] = true
			var item_id: String = host.table.id_of(number)
			var row: Dictionary = host.table.entry(item_id)

			if String(row.get("tool_class", "")) == tool_class and price_of(it, item_id) <= npc_cap(item_id):
				out.append([SHOP_PREFIX + str(id), item_id, price_of(it, item_id), int(row.get("durability", 0)), int(row.get("value", 0))])   # shortcut: a worn tool counts at full durability; revisit if town folk buy worn tools from stalls

	return out


# Town folk buy `count` units of item_id from stall `shop` for `copper` (an offer above): the units leave the store, the coin goes into the till.
func npc_buy(shop: String, item_id: String, copper: int, count: int) -> bool:
	var id: int = int(shop.trim_prefix(SHOP_PREFIX))
	var it: Dictionary = host._items.get(id, {})
	var number: int = host.table.number_of(item_id)

	if it.is_empty() or not is_stall(it) or _chest(it) == null or number <= 0 or count <= 0 or _count(_chest(it), number) < count:
		return false

	var chest = _chest(it)
	var left: int = count

	for slot in chest.slot_count:
		if left <= 0:
			break

		if chest.numbers[slot] == number:
			var n: int = mini(left, chest.counts[slot])
			chest.take_from_slot(slot, n)
			left -= n

	_data(it)["till"] = int(_data(it)["till"]) + maxi(copper, 0)
	host._dirty = true
	host._push_box(id, chest)
	return true
