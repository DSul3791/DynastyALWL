extends RefCounted

# G17 inn life, slice 3c (plan /mnt/project-files/fun-stuff/G17_INN_GAMES_2_PLAN.md section 13; coordinator picks, open to Dave): the
# week's winners at the inn's tables. Every copper won at the tables (dice with the innkeeper, dice between players, Twenty-one and dice with
# a townsman) is added to the player's total for the week. The innkeeper's "Who won at the tables this week?" says the top `top` names
# and last week's best. A week is a real week (7 game days are 7 real hours: too short to mean anything). No prize; names only.
# Kept in <world>/dice_week.json (whole-file save), only this week and last week. ServerDialogue owns it.

const ItemsWriter := preload("res://src/stream/server_items.gd")   # _write_file: whole to a .tmp, then moved over

var top: int = 5
var _dir: String = ""
var _weeks: Dictionary = {}   # str(week number) -> {player key: [shown name, copper won]}
var now_week: Callable   # () -> the week number; a test sets it


func setup(dir: String) -> void:
	_dir = dir

	if _dir != "":
		ItemsWriter.restore_missing(_dir + "/dice_week.json")   # a hard stop between _write_file's moves leaves the last save as .prev

	if _dir != "" and FileAccess.file_exists(_dir + "/dice_week.json"):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(_dir + "/dice_week.json"))

		if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("weeks")) == TYPE_DICTIONARY:
			_weeks = parsed["weeks"]


func week() -> int:
	if now_week.is_valid():
		return int(now_week.call())

	return int(Time.get_unix_time_from_system() / 604800.0)


# A win at the tables: `copper` won (the other side's stake) by the player on this connection.
func note_win(items, peer: int, copper: int) -> void:
	var key: String = str(items.key_of(peer))

	if key == "" or copper <= 0:
		return

	var w: String = str(week())
	var rows: Dictionary = _weeks.get(w, {})
	var row: Array = rows.get(key, ["", 0])
	var name: String = str(row[0]) if str(row[0]) != "" else str(items._shown_name(peer))   # the week's first name stays (a win settled as the player leaves may find no name)
	rows[key] = [name, int(row[1]) + copper]
	_weeks[w] = rows

	for old in _weeks.keys():   # only this week and last week are kept
		if int(old) < week() - 1:
			_weeks.erase(old)

	_save()


func _ranked(w: int) -> Array:
	var out: Array = []

	for key in _weeks.get(str(w), {}):
		var row: Array = _weeks[str(w)][key]
		out.append([str(row[0]), int(row[1])])

	out.sort_custom(func(a, b): return int(a[1]) > int(b[1]) or (int(a[1]) == int(b[1]) and str(a[0]) < str(b[0])))
	return out


# What the innkeeper says.
func board_line() -> String:
	var this: Array = _ranked(week())
	var last: Array = _ranked(week() - 1)
	var line: String = "No one has won at the tables this week."

	if not this.is_empty():
		var names: PackedStringArray = PackedStringArray()

		for i in mini(top, this.size()):
			names.append("%d. %s, %d copper" % [i + 1, str(this[i][0]), int(this[i][1])])

		line = "This week at the tables: %s." % "; ".join(names)

	if not last.is_empty():
		line += " Last week: %s, %d copper." % [str(last[0][0]), int(last[0][1])]

	return line


func _save() -> void:
	if _dir == "":
		return

	ItemsWriter._write_file(_dir + "/dice_week.json", JSON.stringify({"version": 1, "weeks": _weeks}), false)

