extends RefCounted

# The beast master (Dave 20 Dec 2026: "convert one of the Vendors into a beast master that buys and sells animals. They will usually have their
# own work animals and 2 or 3 for sale"). A trader whose shops.json row has a "pen" keeps live animals for sale grazing round it: one for each
# unit on the shelf of a stock item with beast_of (items.json). They graze like Hob's horses (the "hob" marks: a circle, long grazes, a blow
# hurts nothing). Bought in the trade window (server_trade.gd deal), that very animal is made tame to the buyer's own Food bowl, the taming
# rule's home (one of each kind a bowl), and follows the buyer. A player sells one back with the dialogue effect beast_sell: their tame animal
# of a kind she stocks, led within pen sell_m of her; it joins her pen. Pen animals are not saved: the shelf is, and they are made again from it.

const HobHorses := preload("res://src/stream/server_hob_horses.gd")

var animals                       # ServerAnimals
var items                         # ServerItems (its taming is server_taming.gd)
var trade                         # ServerTrade
var ground_ready: Callable        # (x, z) -> bool: the ground there is loaded (never read a tile on the main thread here)
var pen_of: Dictionary = {}       # animal id -> [trader id, item id]: the animals in a pen
var _wait: float = 0.0


func _pen(npc_id: String) -> Dictionary:
	return trade._shops[npc_id].get("pen", {}) if trade != null and trade.has_shop(npc_id) else {}   # shops.json also holds its "note" string


func _beast(item_id: String) -> String:
	return str(items.table.entry(item_id).get("beast_of", "")) if items != null else ""


# Once a second: each pen near a player holds as many of each kind as the shelf says (made when short, let go when over).
func tick(delta: float, players: Array) -> void:
	_wait -= delta

	if _wait > 0.0 or animals == null or trade == null:
		return

	_wait = 1.0

	for aid in pen_of.keys():
		if not animals.animals.has(aid) or not animals.animals[aid].has("beast_pen"):
			pen_of.erase(aid)

	for npc_id in trade._shops:
		var pen: Dictionary = _pen(str(npc_id))

		if pen.is_empty():
			continue

		var at := Vector2(float(pen["x"]), float(pen["z"]))
		var near: bool = false

		for p in players:
			if Vector2(p.x, p.z).distance_to(at) <= float(pen.get("wake_m", 300.0)):
				near = true
				break

		if not near:
			continue

		for id in trade._shops[npc_id].get("stock", []):
			if _beast(str(id)) != "":
				_fill(str(npc_id), str(id), at, pen)


func _in_pen(npc_id: String, item_id: String) -> Array:
	var out: Array = []

	for aid in pen_of:
		if animals.animals.has(aid) and pen_of[aid][0] == npc_id and pen_of[aid][1] == item_id:   # one gone since the last tick never counts
			out.append(aid)

	return out


func _fill(npc_id: String, item_id: String, at: Vector2, pen: Dictionary) -> void:
	var want: int = int(floor(float(trade.stock_of(npc_id, item_id)) + 0.001))
	var have: Array = _in_pen(npc_id, item_id)

	while have.size() > want:   # the shelf went down some other way (a reset): one walks off
		var aid: int = int(have.pop_back())
		pen_of.erase(aid)
		animals.animals.erase(aid)

	for k in range(have.size(), want):
		var dist: float = float(pen.get("spawn_m", 9.0))

		for turn in 8:   # round the pen, on dry land, off the fires and wagons
			var angle: float = TAU * float(pen_of.size()) / 5.0 + 0.7 + float(turn) * TAU / 8.0
			var x: float = at.x + cos(angle) * dist
			var z: float = at.y + sin(angle) * dist

			if ground_ready.is_valid() and not bool(ground_ready.call(x, z)):
				return   # its ground is still being read: the next second tries again

			if (animals.blocked.is_valid() and bool(animals.blocked.call(x, z))) or HobHorses._in_avoid(Vector2(x, z)):
				continue

			animals._spawning_young = true   # one grown animal, no young along
			var aid2: int = int(animals.spawn(_beast(item_id), x, z, true))
			animals._spawning_young = false

			if aid2 != 0:
				make_pen(aid2, npc_id, item_id)

			break


# Marks animal `aid` as one for sale in `npc_id`'s pen (also the tests' way in): it grazes the pen's circle, tame-tempered.
func make_pen(aid: int, npc_id: String, item_id: String) -> void:
	var a: Dictionary = animals.animals[aid]
	var pen: Dictionary = _pen(npc_id)
	a["beast_pen"] = npc_id
	a["hob"] = Vector3(float(pen["x"]), 0.0, float(pen["z"]))
	a["hob_m"] = float(pen.get("keep_m", 14.0))
	a["hob_avoid"] = HobHorses.avoid_spots()
	a["hob_graze_s"] = HobHorses.cfg().get("graze_s", [40.0, 120.0])
	a["hob_step_m"] = HobHorses.cfg().get("step_m", [1.0, 3.0])
	a["hob_back_s"] = HobHorses.cfg().get("back_s", [90.0, 180.0])
	a["tame"] = 1.0
	a["temper"] = "friendly"
	a["protective"] = false
	a.erase("starving")
	pen_of[aid] = [npc_id, item_id]


# The buyer's own Food bowl nearest them that has no tame animal of kind `sp` yet, or 0.
func _bowl_for(peer: int, sp: String) -> int:
	var key: String = items.key_of(peer)
	var p: Variant = items.position_of(peer)
	var best: int = 0
	var best_d: float = INF

	if key == "" or p == null:
		return 0

	for id in items.taming.bowls:
		var it: Dictionary = items._items.get(int(id), {})

		if items.taming._box(it) == null or str(it["struct"].get("owner", "")) != key or items.taming.state(int(id))["tame"].has(sp):   # a built bowl of theirs
			continue

		var d: float = Vector2(it["pos"].x - p.x, it["pos"].z - p.z).length()

		if d < best_d:
			best_d = d
			best = int(id)

	return best


# Why `peer` cannot take a `item_id` from `npc_id` now ("" when they can). Asked before any coin changes hands.
func check_buy(peer: int, npc_id: String, item_id: String) -> String:
	var sp: String = _beast(item_id)

	if _bowl_for(peer, sp) == 0:
		return "You need your own Food bowl with no %s at it yet. A tame animal eats there each day." % items.table.sentence_name(items.table.number_of(item_id))

	if _in_pen(npc_id, item_id).is_empty():
		return "It is not in the pen yet. Wait a moment."

	return ""


# Hands the pen animal over: tame to the buyer's bowl, following the buyer (check_buy said yes).
func give(peer: int, npc_id: String, item_id: String) -> void:
	var sp: String = _beast(item_id)
	var bowl: int = _bowl_for(peer, sp)
	var have: Array = _in_pen(npc_id, item_id)

	if bowl == 0 or have.is_empty():
		return

	var aid: int = int(have[0])
	var a: Dictionary = animals.animals[aid]
	var key: String = items.key_of(peer)
	pen_of.erase(aid)
	a.erase("beast_pen")
	a.erase("temper")   # cleared before tether stores it, so going wild (untie) gives back its kind's own temper
	a.erase("protective")
	var t: Dictionary = items.taming.state(bowl)
	t["trust"][sp] = [float(items.taming.row(sp).get("days", 1)), items.taming._today()]   # full trust, fed today: it eats at the bowl from tomorrow
	t["tame"][sp] = {"by": key, "hand": false, "greet": false, "sex": "m" if randi() % 2 == 0 else "f", "bought": true}   # luck-exempt: its sex
	items.taming.tether(a, bowl, items._items[bowl]["pos"], key)
	a["hand_tamed"] = false   # bought, not won by feeding

	if not items.taming.kept.has(bowl):
		items.taming.kept[bowl] = {}

	items.taming.kept[bowl][sp] = aid
	items.taming._order(a, "follow", peer)
	items._dirty = true


# Dialogue effect beast_sell: the player's tame animal of a kind `npc_id` stocks, nearest her within pen sell_m, sold into her pen.
func sell(peer: int, npc_id: String) -> String:
	var pen: Dictionary = _pen(npc_id)

	if pen.is_empty() or not trade.npcs.npcs.has(npc_id):
		return ""

	var key: String = items.key_of(peer)
	var her: Vector3 = trade.npcs.npcs[npc_id]["pos"]
	var kinds: Dictionary = {}   # species -> item id

	for id in trade._shops[npc_id].get("stock", []):
		if _beast(str(id)) != "":
			kinds[_beast(str(id))] = str(id)

	var best: Dictionary = {}
	var best_d: float = float(pen.get("sell_m", 12.0))

	for aid in animals.animals:
		var a: Dictionary = animals.animals[aid]

		if not a.has("tame_bowl") or a.has("companion_id") or not kinds.has(str(a["sp"])) or not items.taming.is_owner(a, key):
			continue

		var d: float = Vector2(a["pos"].x - her.x, a["pos"].z - her.z).length()

		if d <= best_d:
			best_d = d
			best = a

	if best.is_empty():
		return "Bring your tame animal close to me first."

	if best.has("hitched"):
		return "Unhitch it first."

	var item_id: String = kinds[str(best["sp"])]
	var st: Dictionary = trade._refresh(npc_id)

	if trade.stock_of(npc_id, item_id) >= int(trade._rule(npc_id, item_id)[0]):   # whole animals in the pen (the shelf refills a share a day: 0.3 of a horse is no horse)
		return "My pen has no room for another one now."

	var price: int = trade.price_to_get(int(items.table.entry(item_id).get("value", 0)), float(trade.multipliers(peer, npc_id)["get"]))

	if price <= 0 or float(st["purse"]) < float(price):
		return trade.PURSE_EMPTY_SAY

	st["purse"] = float(st["purse"]) - float(price)
	st["stock"][item_id] = float(st["stock"].get(item_id, 0.0)) + 1.0
	trade.save()
	var aid2: int = int(best["id"])
	var bridle: bool = bool(items.taming.state(int(best["tame_bowl"]))["tame"].get(str(best["sp"]), {}).get("bridle", false))   # kept with the bowl's record
	var saddle: bool = bool(items.taming.state(int(best["tame_bowl"]))["tame"].get(str(best["sp"]), {}).get("saddle", false))
	var saddle_kind: String = items.taming.saddle_kind_of(items.taming.state(int(best["tame_bowl"]))["tame"].get(str(best["sp"]), {}))   # G1 riding 2 S2: its own saddle back
	items.taming.state(int(best["tame_bowl"]))["tame"].get(str(best["sp"]), {}).erase("saddle")   # its riding tack goes back to the seller, not on the ground
	items.taming.state(int(best["tame_bowl"]))["tame"].get(str(best["sp"]), {}).erase("saddle_kind")
	var bags: Variant = items.taming.state(int(best["tame_bowl"]))["tame"].get(str(best["sp"]), {}).get("bags", null)   # G1 riding 2 S3: its saddlebags, with what they hold
	items.taming.state(int(best["tame_bowl"]))["tame"].get(str(best["sp"]), {}).erase("bags")
	items.taming._note_bowl(int(best["tame_bowl"]))   # the bags leave the bowl's record with the next save, never in two places
	items.taming.state(int(best["tame_bowl"]))["tame"].get(str(best["sp"]), {}).erase("bridle")   # and its Logging bridle (given back below), not dropped too
	best.erase("saddled")
	best.erase("saddle_kind")
	items.taming.forget(int(best["tame_bowl"]), str(best["sp"]))   # its bowl lets it go (untied: an ordinary animal again)

	if best.has("tame_bowl"):
		items.taming.untie(best)   # not the one its bowl kept (forget unties that one only)

	if animals.animals.has(aid2):
		make_pen(aid2, npc_id, item_id)

	items.add_coins(peer, price, "trade")

	if bridle:
		items.taming.give_tack(peer, items.table.number_of(str(items.taming.cfg.get("skid", {}).get("item", "logging_bridle"))))   # its Logging bridle back to the seller (no room: at the feet, never despawns)

	if saddle:
		items.taming.give_tack(peer, items.table.number_of(saddle_kind))   # its saddle and bridle too (no room: at the seller's feet)
		items.taming.give_tack(peer, items.table.number_of(str(items.taming.cfg.get("ride", {}).get("bridle", "leather_bridle"))))

	if bags is Dictionary:
		items.taming.give_tack(peer, items.taming.saddlebags_number(), bags)   # back to the seller with what they hold (no room: at the feet)
	return "Sold your %s for %s." % [items.table.sentence_name(items.table.number_of(item_id)), items._coin_words(price)]
