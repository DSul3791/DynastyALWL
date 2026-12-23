extends SceneTree

# The Midwinter Feast at the inn (22 Dec 2026, plan /mnt/project-files/design/MIDWINTER_FEAST_PLAN.md): on the feast days the innkeeper's
# "I brought a dish for the feast." (town_talk.json node "feast", effect inn_feast) takes one food once a game day and gives a hot plate.
#   godot --headless --path . --script res://src/worldgen/tools/test_inn_feast.gd

const FeastScript := preload("res://src/stream/inn_feast.gd")
const DialogueScript := preload("res://src/stream/server_dialogue.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeTable:
	extends RefCounted
	var ids: Array = ["", "hare_roasted", "stone", "hearty_pottage", "herbal_tea"]
	var kinds: Dictionary = {"hare_roasted": "food", "stone": "material", "hearty_pottage": "food", "herbal_tea": "food"}

	func id_of(number: int) -> String:
		return str(ids[number]) if number > 0 and number < ids.size() else ""

	func number_of(id: String) -> int:
		return ids.find(id)

	func entry(id: String) -> Dictionary:
		return {"kind": kinds.get(id, "")}

	func sentence_name(number: int) -> String:
		return id_of(number).replace("_", " ")


class FakeInv:
	extends RefCounted
	var numbers: Array = [2, 1, 0]
	var counts: Array = [5, 3, 0]
	var maturing: Array = []   # slots holding a Maturing stack
	var inst: Array = [{}, {}, {}]   # per-slot instance data (a caught fish carries {"g": grams})

	func maturing_at(i: int) -> bool:
		return maturing.has(i)

	func take_from_slot(slot: int, n: int) -> Dictionary:
		if slot < 0 or slot >= numbers.size() or int(numbers[slot]) == 0:
			return {"number": 0, "count": 0}

		var take: int = mini(n, int(counts[slot]))
		var number: int = int(numbers[slot])
		counts[slot] = int(counts[slot]) - take

		if int(counts[slot]) == 0:
			numbers[slot] = 0
			inst[slot] = {}

		return {"number": number, "count": take}


class FakeItems:
	extends RefCounted
	var table: FakeTable = FakeTable.new()
	var inv: FakeInv = FakeInv.new()
	var day: int = 312
	var given: Array = []
	var heard: Array = []
	var _peer_key: Dictionary = {1: "ada", 2: "bran", 3: "cai"}
	var pos: Dictionary = {1: Vector3.ZERO, 2: Vector3(10, 0, 0), 3: Vector3(30, 0, 0)}

	func _game_day() -> int:
		return day

	func inventory_of(_peer: int):
		return inv

	var sent: int = 0   # _send_changes calls

	func _snapshot(_inv) -> Array:
		return []

	func _send_changes(_peer: int, _inv, _before: Array) -> void:
		sent += 1

	func give_to(_peer: int, id: String, n: int) -> void:
		given.append([id, n])

	func position_of(peer: int) -> Variant:
		return pos.get(peer, null)

	func _shown_name(peer: int) -> String:
		return str(_peer_key.get(peer, "")).capitalize()

	func _say(peer: int, text: String) -> void:
		heard.append([peer, text])


class FakeTrade:
	extends RefCounted
	var shelf: Dictionary = {"herbal_tea": 1}
	var stocks: Array = ["hare_roasted", "hearty_pottage", "herbal_tea"]

	var most: int = 3

	func shelf_add(_npc: String, id: String, n: int) -> int:
		if not stocks.has(id):
			return 0

		var put: int = mini(n, most - int(shelf.get(id, 0)))
		shelf[id] = int(shelf.get(id, 0)) + put
		return put

	func shelf_take(_npc: String, id: String, n: int) -> int:
		var take: int = mini(n, int(shelf.get(id, 0)))
		shelf[id] = int(shelf.get(id, 0)) - take
		return take


class FakeDlg:
	extends RefCounted
	var items = null
	var trade = null


func _init() -> void:
	var items: FakeItems = FakeItems.new()
	var dlg: FakeDlg = FakeDlg.new()
	dlg.items = items
	dlg.trade = FakeTrade.new()
	var feast = FeastScript.new()
	check(int(feast.cfg().get("start_day", 0)) == 312 and int(feast.cfg().get("days", 0)) == 24, "data/npcs/inn_feast.json is read")
	check(feast.feast_day(312) and feast.feast_day(335) and not feast.feast_day(336) and not feast.feast_day(311) and feast.feast_day(365 + 320), "feast days 312 to 335 of every year")

	items.day = 100
	check(str(feast.serve(dlg, 1, "ada", "inn_a")).contains("days 313 to 336") and items.given.is_empty(), "not a feast day: the innkeeper names the feast days, nothing taken")

	items.day = 312
	var said: String = feast.serve(dlg, 1, "ada", "inn_a")
	check(said.contains("Here is your plate") and int(items.inv.counts[1]) == 2 and int(items.inv.counts[0]) == 5, "a feast day: one food is taken (not the stone): %s" % said)
	check(items.given.has(["hearty_pottage", 1]) and items.given.has(["herbal_tea", 1]), "the plate: hearty pottage and herbal tea (%s)" % str(items.given))
	check(int(dlg.trade.shelf["hare_roasted"]) == 1 and int(dlg.trade.shelf["herbal_tea"]) == 0, "the dish goes on the kitchen shelf; the tea came off it (%s)" % str(dlg.trade.shelf))
	check(items.heard.any(func(h): return int(h[0]) == 2 and str(h[1]) == "Ada brings hare roasted to the feast table."), "a player 10 m off hears who brought what")
	check(not items.heard.any(func(h): return int(h[0]) == 3), "a player 30 m off does not")

	items.given.clear()
	check(str(feast.serve(dlg, 1, "ada", "inn_a")).contains("had your plate") and items.given.is_empty(), "one plate a game day")
	items.day = 313
	check(str(feast.serve(dlg, 1, "ada", "inn_a")).contains("Here is your plate"), "the next game day: another plate")

	items.day = 314
	items.inv.numbers = [2, 0, 0]
	items.inv.counts = [5, 0, 0]
	items.given.clear()
	check(str(feast.serve(dlg, 1, "ada", "inn_a")).contains("Bring any food") and items.given.is_empty(), "no food in the pack: nothing given")

	items.day = 315
	items.inv.numbers = [1, 3, 0]
	items.inv.counts = [2, 2, 0]
	items.inv.maturing = [1]
	check(str(feast.serve(dlg, 1, "ada", "inn_a")).contains("Here is your plate") and int(items.inv.counts[0]) == 1 and int(items.inv.counts[1]) == 2, "a Maturing stack (slot 1) is passed over; the hare in slot 0 is taken")
	check(items.sent > 0, "the pack change is sent to the player")
	items.inv.maturing = []
	check(feast.food_slot(items, items.inv) == 1, "the pack's slots are asked in order past the hotbar")

	items.day = 317
	items.inv.numbers = [2, 3, 0]
	items.inv.counts = [1, 1, 0]
	items.inv.inst = [{}, {"cook": 10}, {}]
	check(str(feast.serve(dlg, 1, "ada", "inn_a")).contains("Here is your plate") and int(items.inv.numbers[1]) == 0, "a good cook's dish (its own data) is taken as the dish")
	items.inv.inst = [{}, {}, {}]

	var hot: FakeInv = FakeInv.new()
	hot.numbers.resize(12)
	hot.counts.resize(12)
	hot.numbers.fill(0)
	hot.counts.fill(0)
	hot.inst.resize(12)
	hot.inst.fill({})
	hot.numbers[0] = 3   # pottage on the hotbar
	hot.counts[0] = 1
	hot.numbers[11] = 1   # a hare in the pack
	hot.counts[11] = 1
	var keep: FakeInv = items.inv
	items.inv = hot
	check(feast.food_slot(items, hot) == 11, "the pack past the hotbar is asked first")
	items.inv = keep
	dlg.trade.shelf["hare_roasted"] = 3
	items.day = 316
	items.inv.numbers = [1, 0, 0]
	items.inv.counts = [1, 0, 0]
	feast.serve(dlg, 1, "ada", "inn_a")
	check(int(dlg.trade.shelf["hare_roasted"]) == 3, "a full shelf row: the dish is eaten at the table, no overfill")

	var real = DialogueScript.new()
	real.items = items
	items.inv.numbers = [1, 0, 0]
	items.inv.counts = [1, 0, 0]
	items.day = 320
	real._line_over = ""
	real._apply(1, "bran", "inn_a", [{"inn_feast": true}])
	check(str(real._line_over).contains("Here is your plate"), "the inn_feast effect says the innkeeper's answer in place of the node's text")

	var talk: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town_talk.json"))
	var inn: Dictionary = talk["roles"]["innkeeper"]["nodes"]
	check((inn["post"]["choices"] as Array).any(func(c): return str(c.get("goto", "")) == "feast") and (inn["feast"]["effects"] as Array).any(func(e): return e.has("inn_feast")), "the innkeeper offers \"I brought a dish for the feast.\"")

	var ev: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/creatures/world_events.json"))
	check((ev["season_lines"] as Array).any(func(r): return int(r.get("day_of_year", -1)) == 312 and str(r.get("line", "")).contains("Midwinter Feast")), "world_events.json announces the feast on day 312")

	print("inn feast: %d failures" % failures)
	quit(1 if failures > 0 else 0)
