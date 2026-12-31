extends RefCounted

# What this character knows when inspecting things (the ? key, Shift+/). A placeholder
# until the skills and attributes system exists: the stats below stand in for
# the character sheet, and the notebook is saved as a small file per character.
#
# The first time the character looks at a kind of thing:
#   1. Memory check: the thing's base familiarity (0 to 100 percent, from its
#      table: high for everyday and for famous things, low for obscure ones)
#      plus 5 percent per point of memory. On success they remember it and it
#      is kept as known.
#   2. Otherwise a second check: d20 + skill + the better of wisdom and
#      intelligence against FIGURE_OUT_DC. On success they know they don't
#      know: "Unknown" (asked again after a while). On failure the game makes
#      up a wrong guess ("Might be Nightshade") that is kept and shown until
#      a later look passes the memory check (at most once a UNKNOWN_RETRY_MSEC)
#      or the character is corrected.
#
# Keys are strings like "f12" (flora species), "i1175" item, "s3" soil, "r5" rock, "o1" ore.
#
# Dave 31 Dec 2026 ("when I look at yarrow it says it s yarrow but when I lookk in my inventory it says might be something else. then when I try
# to make yarrow poultice it say you dont know what yarrow is"): a plant and what it yields are linked (link_yields): knowing the plant knows its
# items, and an item that only one plant yields knows that plant. A wrong guess is no longer kept for ever: each later look after
# UNKNOWN_RETRY_MSEC takes the memory check again, and a pass puts it right.

const SAVE_PATH := "user://character_knowledge.json"
const FIGURE_OUT_DC := 10
const UNKNOWN_RETRY_MSEC := 60000
const FLORA_PATH := "res://data/tables/flora.json"
const DROPS_PATH := "res://data/items/drops.json"

# Placeholder character sheet; skills belong to the coming skills system.
var stats: Dictionary = {"memory": 1, "wisdom": 1, "intelligence": 0, "horticulture": 0, "geology": 0}
var admin: bool = false          # admin look-around (flying): sees the truth, remembers nothing
var _notebook: Dictionary = {}   # key -> {"state": "known"} or {"state": "wrong", "guess": "Nightshade"}
var _unknown_until: Dictionary = {}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var links: Dictionary = {}       # key -> the keys whose knowledge also knows it (link_yields)
var save_path: String = SAVE_PATH   # "" keeps the notebook in memory only (tests)


func _init() -> void:
	_rng.randomize()
	_load()


# The text to show for a thing: `true_label` when known, "Unknown", or a wrong
# guess. `familiarity` is the base percent chance of already knowing it (any
# inspectable thing: plant, animal, rock, ore, later items and places), `skill`
# names the stat that helps
# ("horticulture" or "geology"), `guesses` are display names to mistake it for.
func reveal(key: String, true_label: String, familiarity: int, skill: String, guesses: Array) -> String:
	if admin:
		return true_label

	var note: Dictionary = _notebook.get(key, {})

	if note.get("state", "") == "known":
		return true_label

	if _linked_known(key):
		correct(key)
		return true_label

	var now: int = Time.get_ticks_msec()

	if note.get("state", "") == "wrong":
		if now >= int(_unknown_until.get(key, 0)):
			_unknown_until[key] = now + UNKNOWN_RETRY_MSEC

			if _rng.randi_range(1, 100) <= familiarity + 5 * int(stats["memory"]):
				correct(key)
				return true_label

		return "Might be %s" % str(note["guess"])

	if now < int(_unknown_until.get(key, 0)):
		return "Unknown"

	if _rng.randi_range(1, 100) <= familiarity + 5 * int(stats["memory"]):
		_notebook[key] = {"state": "known"}
		_save()
		return true_label

	var mind: int = maxi(int(stats["wisdom"]), int(stats["intelligence"]))

	if _rng.randi_range(1, 20) + int(stats.get(skill, 0)) + mind >= FIGURE_OUT_DC or guesses.is_empty():
		_unknown_until[key] = now + UNKNOWN_RETRY_MSEC
		return "Unknown"

	var guess: String = str(guesses[_rng.randi_range(0, guesses.size() - 1)])
	_notebook[key] = {"state": "wrong", "guess": guess}
	_unknown_until[key] = now + UNKNOWN_RETRY_MSEC   # looked at again after this, the memory check is taken again
	_save()
	return "Might be %s" % guess


# Does the character know this thing for certain (no roll, no change)? Used to gate using herbs.
func is_known(key: String) -> bool:
	return admin or _notebook.get(key, {}).get("state", "") == "known" or _linked_known(key)


func _linked_known(key: String) -> bool:
	for other in links.get(key, []):
		if _notebook.get(other, {}).get("state", "") == "known":
			return true

	return false


# Links each wild plant with the items it gives: flora.json "yields" and what it is picked for (drops.json berry_yield and harvest_yield, by
# the plant's name, every season's item). `number_of` is (item id) -> item number, 0 when none. An item is known once any plant that gives it
# is known; a plant is known from its item only when no other plant gives that item. `rows` defaults to flora.json, `drops` to drops.json.
func link_yields(number_of: Callable, rows: Array = [], drops: Dictionary = {}) -> void:
	if rows.is_empty():
		rows = (_json(FLORA_PATH) as Dictionary).get("entries", [])
		drops = _json(DROPS_PATH)

	var growers: Dictionary = {}   # item key -> plant keys

	for row in rows:
		if typeof(row) != TYPE_DICTIONARY or not (row as Dictionary).has("id") or bool((row as Dictionary).get("retired", false)):
			continue

		var gives: Array = (row as Dictionary).get("yields", []).duplicate()

		for table in ["berry_yield", "harvest_yield"]:
			var picked: Dictionary = (drops.get(table, {}) as Dictionary).get(str(row.get("name", "")), {})

			for one in [picked] + (picked.get("by_season", {}) as Dictionary).values():
				if typeof(one) == TYPE_DICTIONARY and (one as Dictionary).has("item") and not gives.has(str(one["item"])):
					gives.append(str(one["item"]))

		for id in gives:
			var number: int = int(number_of.call(str(id)))

			if number > 0:
				var item: String = "i%d" % number
				var plant: String = "f%d" % int(row["id"])
				growers[item] = (growers.get(item, []) as Array) + [plant]

	for item in growers:
		var plants: Array = growers[item]
		links[item] = (links.get(item, []) as Array) + plants

		if plants.size() == 1:
			links[plants[0]] = (links.get(plants[0], []) as Array) + [item]


# A plant whose ripe product the look already names (harvest.product_name_at: "Yarrow" from the item table, not from the notebook): the
# character has it right in front of them, so it is kept as known. The admin look remembers nothing.
func learn(key: String) -> void:
	if not admin and _notebook.get(key, {}).get("state", "") != "known":   # its own row, even when one of its items already knows it
		correct(key)


static func _json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


# Puts right a wrong belief (a teacher, a book, a reference): the thing is now known.
func correct(key: String) -> void:
	_notebook[key] = {"state": "known"}
	_save()


func _load() -> void:
	if save_path == "" or not FileAccess.file_exists(save_path):
		return

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(save_path))

	if typeof(parsed) == TYPE_DICTIONARY:
		_notebook = parsed


func _save() -> void:
	if save_path == "":
		return

	var file: FileAccess = FileAccess.open(save_path, FileAccess.WRITE)

	if file != null:
		file.store_string(JSON.stringify(_notebook))
		file.close()
