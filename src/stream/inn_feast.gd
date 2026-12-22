extends RefCounted

# The Midwinter Feast at the inn (plan /mnt/project-files/design/MIDWINTER_FEAST_PLAN.md, 22 Dec 2026; coordinator picks, open to Dave).
# On the feast days of the year (data/npcs/inn_feast.json start_day and days, counted from 0) the innkeeper's "I brought a dish for the feast."
# takes one food (items.json kind "food") from the pack once a game day and gives the plate back (hearty pottage and herbal tea, both
# existing hot food). The dish goes on the inn kitchen's shelf when it stocks that item and has room (the town's food store), else it is
# eaten at the table. Every player within hear_m hears who brought what. ServerDialogue owns this (effect inn_feast).
# shortcut: who had a plate today is kept in memory; a restart can give one more plate that day.

const Inventory := preload("res://src/shared/inventory.gd")   # HOTBAR_KEYS: pack slots 0-9 are the hotbar

var _cfg: Dictionary = {}
var _plates: Dictionary = {}   # player key -> the game day of their last plate


func cfg() -> Dictionary:
	if _cfg.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/inn_feast.json"))

		if typeof(parsed) == TYPE_DICTIONARY:
			_cfg = parsed

	return _cfg


# True on a feast day: game day `day` (from 0) falls in start_day .. start_day + days - 1 of its 365-day year.
func feast_day(day: int) -> bool:
	var into: int = posmod(day, 365) - int(cfg().get("start_day", 312))   # starter-calendar: one island-wide calendar date, as the Harvest Festival (open to Dave)
	return into >= 0 and into < int(cfg().get("days", 24))


# The innkeeper `npc_id` serves player `peer` (character `key`); what the innkeeper says.
func serve(dlg, peer: int, key: String, npc_id: String) -> String:
	var items = dlg.items
	var c: Dictionary = cfg()
	var day: int = int(items._game_day()) if items != null else 0

	if items == null or key == "" or not feast_day(day):
		var first: int = int(c.get("start_day", 312)) + 1
		return str(c.get("line_off", "")) % [first, first + int(c.get("days", 24)) - 1]

	if int(_plates.get(key, -1)) == day:
		return str(c.get("line_had", ""))

	var dish: String = _first_food(items, peer)

	if dish == "" or not items.take_fill_from(peer, dish, 1):
		return str(c.get("line_no_food", ""))

	_plates[key] = day

	if dlg.trade != null:
		dlg.trade.shelf_add(npc_id, dish, 1)   # the kitchen keeps it when it stocks it and has room; else it is eaten at the table

	for row in c.get("plate", []):
		if dlg.trade != null:
			dlg.trade.shelf_take(npc_id, str(row[0]), int(row[1]))   # off the kitchen's shelf when it has them; the feast makes the rest

		items.give_to(peer, str(row[0]), int(row[1]))

	_tell_near(items, peer, str(c.get("line_heard", "%s brings %s to the feast table.")) % [str(items._shown_name(peer)), items.table.sentence_name(items.table.number_of(dish))])
	return str(c.get("line_thanks", ""))


# The first food (items.json kind "food") in the pack that can be handed over, "" for none. The pack's slots past the hotbar first, so
# the food kept to hand goes last. A Maturing stack (sauerkraut in its crock) or a unit with its own data (a caught fish and its weight) is
# never picked: take_fill_from takes plain units only.
func _first_food(items, peer: int) -> String:
	var inv = items.inventory_of(peer)

	if inv == null:
		return ""

	var n: int = inv.numbers.size()

	for k in n:
		var i: int = (k + Inventory.HOTBAR_KEYS) % n

		if int(inv.numbers[i]) != 0 and int(inv.counts[i]) > 0 and not inv.maturing_at(i) and (inv.inst[i] as Dictionary).is_empty():
			var id: String = items.table.id_of(int(inv.numbers[i]))

			if str(items.table.entry(id).get("kind", "")) == "food":
				return id

	return ""


func _tell_near(items, peer: int, line: String) -> void:
	var here: Variant = items.position_of(peer)
	var reach: float = float(cfg().get("hear_m", 15.0))

	for p in items._peer_key.keys():
		var at: Variant = items.position_of(int(p))

		if here != null and at != null and Vector2(at.x - here.x, at.z - here.z).length() <= reach:
			items._say(int(p), line)
