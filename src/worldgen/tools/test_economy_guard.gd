extends SceneTree

# Economy regression guard (Sal, 2026-10-31): no craft may be worth much more or much less than what it uses, so the "cook stew and sell it" exploit and the
# money-losing kits cannot come back through data. Value is the items.json/gathered.json `value` in copper (2 when a row has none, as the inventory sort treats it).
#   Batch value = value of what the recipe gives x how many. Input value = sum of value x count of its needs.
#   The caps count goods sold by the lot (sell_lot) at their share of a lot, both sides (audit 22 Dec 2026: 2 Clay at 1/20 copper each made
#   30 Bricks worth 4 each; counted at 1 copper a clay, the cap let it pass):
#   Foods:  batch <= 2.5 x inputs + craft_s / 4 + 4   (cooking is a small side income, never a profit engine)
#   Others: batch <= 8 x inputs + craft_s / 4 + 8      (processing and tools may add value, cheap raw inputs most of all)
#   All:    batch >= 0.4 x what the inputs sell for     (crafting should not lose money, kits least of all; cheap inputs by their sell_lot,
#                                                         so 400 linseed sold 100 a copper are 4 copper, Dave 2 Dec 2026 R-TRADE-BUYS-ALL)
#   godot --headless --path . --script res://src/worldgen/tools/test_economy_guard.gd

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _read(file: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/" + file))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


# k when recipe `rid` gives and needs exactly k times what another live recipe for the same item gives and needs (and nothing else), else 1.
func _batch_of_other(recipes: Dictionary, rid: String) -> int:
	var r: Dictionary = recipes[rid]

	for other_id in recipes:
		var o: Dictionary = recipes[other_id]

		if other_id == rid or bool(o.get("retired", false)) or o["gives"][0] != r["gives"][0] or int(o["gives"][1]) <= 0 or int(r["gives"][1]) % int(o["gives"][1]) != 0:
			continue

		var k: int = roundi(float(r["gives"][1]) / float(o["gives"][1]))
		var same: bool = k > 1 and (o["needs"] as Array).size() == (r["needs"] as Array).size()

		for i in (o["needs"] as Array).size():
			same = same and String(o["needs"][i][0]) == String(r["needs"][i][0]) and int(o["needs"][i][1]) * k == int(r["needs"][i][1])

		if same:
			return k

	return 1


func _init() -> void:
	var items: Dictionary = _read("items.json").get("items", {})
	var gathered: Dictionary = _read("gathered.json").get("items", {})
	var recipes: Dictionary = _read("recipes.json").get("recipes", {})
	var value_of := func(id: String) -> float:
		var entry: Dictionary = items.get(id, gathered.get(id, {}))
		return float(entry.get("value", 2))
	var lot_of := func(id: String) -> float:   # cheap goods sell by the lot (sell_lot): what selling one really brings
		return float(maxi(int(items.get(id, gathered.get(id, {})).get("sell_lot", 1)), 1))
	var checked: int = 0

	for rid in recipes:
		var r: Dictionary = recipes[rid]

		if bool(r.get("retired", false)):
			continue

		var out_id: String = String(r["gives"][0])

		if _batch_of_other(recipes, rid) > 1:
			continue   # k crafts of another recipe made at once (the Cooking pot's big stews): that recipe is the one checked

		var out_kind: String = String(items.get(out_id, gathered.get(out_id, {})).get("kind", ""))
		var batch: float = value_of.call(out_id) * float(r["gives"][1])
		var batch_sold: float = batch / lot_of.call(out_id)   # what selling the batch really brings
		var inputs_sold: float = 0.0   # what selling the inputs would bring

		for row in r["needs"]:
			inputs_sold += value_of.call(String(row[0])) * float(row[1]) / lot_of.call(String(row[0]))

		var craft: float = float(r.get("craft_s", 0.0)) / 4.0
		var cap: float = (2.5 * inputs_sold + craft + 4.0) if out_kind == "food" else (8.0 * inputs_sold + craft + 8.0)
		checked += 1
		check(batch_sold <= cap, "recipe %s makes %s worth %d for inputs worth %d (cap %d): a profit engine" % [rid, out_id, int(batch_sold), int(inputs_sold), int(cap)])
		check(batch >= 0.4 * inputs_sold, "recipe %s makes %s worth %d for inputs that sell for %d: it loses money" % [rid, out_id, int(batch), int(inputs_sold)])

	# A sale adds the lots' prices as fractions and rounds the deal once (audit 22 Dec 2026): 50 units worth 1 at half price pay 25, not 50,
	# and one unit worth under half a copper is not bought.
	var TradePrices = load("res://src/shared/trade_prices.gd")
	check(TradePrices.sale(1, 1, 50, 0.5, 1.0, 0.0, 0.3, 1.0, 1000) == [50, 25], "50 units worth 1 at x0.5 pay 25: %s" % str(TradePrices.sale(1, 1, 50, 0.5, 1.0, 0.0, 0.3, 1.0, 1000)))
	check(TradePrices.sale(1, 1, 1, 0.55, 1.0, 0.0, 0.3, 1.0, 1000) == [1, 1], "one unit worth 0.55 pays 1")
	check(TradePrices.sale(1, 1, 1, 0.4, 1.0, 0.0, 0.3, 1.0, 1000) == [0, 0], "one unit worth 0.4 is not bought")

	print("economy guard: %d recipes checked, %d failures" % [checked, failures])
	quit(1 if failures > 0 else 0)
