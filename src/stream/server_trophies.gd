extends RefCounted

# Island records (TODO G10 slice 1; data/items/trophies.json). Pure state: server_items calls fish() and kill() and says what they return.
# A leader is stored by character key (never sent) with the name shown at the time.

const PATH := "res://data/items/trophies.json"

var cfg: Dictionary = {}
var fish_best: Dictionary = {}    # species -> [grams, key, shown name, game day]
var kills: Dictionary = {}        # species -> {key: count}
var hunt_lead: Dictionary = {}    # species -> [key, shown name, count, game day this leader was told or -1]
var told_day: Dictionary = {}     # species -> the game day a hunt leader of it was last told to all
var slain: Array = []             # named beasts a player killed (G10 slice 4), oldest first: [name, species, key, shown name, game day]; slain_max kept
var recent: Array = []            # the record lines told to all, oldest first: [game day, line]; recent_max kept, for the town board's Notices
var big: Dictionary = {}          # G10 slice 5: species -> [kg, key, shown name, game day], the biggest animal of each size species a player's own blow killed


func _init() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH)) if FileAccess.file_exists(PATH) else null
	cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func load_state(saved: Variant) -> void:
	if typeof(saved) != TYPE_DICTIONARY:
		return

	fish_best = saved.get("fish", {}) if typeof(saved.get("fish", {})) == TYPE_DICTIONARY else {}
	kills = saved.get("kills", {}) if typeof(saved.get("kills", {})) == TYPE_DICTIONARY else {}
	hunt_lead = saved.get("lead", {}) if typeof(saved.get("lead", {})) == TYPE_DICTIONARY else {}
	told_day = saved.get("told", {}) if typeof(saved.get("told", {})) == TYPE_DICTIONARY else {}
	slain = saved.get("slain", []) if typeof(saved.get("slain", [])) == TYPE_ARRAY else []   # a save from before slice 4 has none: empty
	recent = saved.get("recent", []) if typeof(saved.get("recent", [])) == TYPE_ARRAY else []
	big = saved.get("big", {}) if typeof(saved.get("big", {})) == TYPE_DICTIONARY else {}   # a save from before slice 5 has none: empty


func save_state() -> Dictionary:
	# Still version 1: server_items reads trophies.json at version 1 and a newer version stops the load; the new lists are only added keys.
	return {"version": 1, "fish": fish_best.duplicate(true), "kills": kills.duplicate(true), "lead": hunt_lead.duplicate(true), "told": told_day.duplicate(),
		"slain": slain.duplicate(true), "recent": recent.duplicate(true), "big": big.duplicate(true)}


# A fish a player caught by hand. Returns the line for every player when it is a new record, else "".
func fish(key: String, shown: String, species: String, grams: int, day: int, words: String) -> String:
	if key == "" or grams <= 0:
		return ""

	var best: Array = fish_best.get(species, [])

	if not best.is_empty() and grams <= int(best[0]):
		return ""

	fish_best[species] = [grams, key, shown, day]
	return _told(day, str(cfg.get("say_fish", "%s caught a %s, a new island record.")) % [shown, words])


# A kill by a player. Returns the line for every player when a new leader passes hunt_min (once per species a game day), else "".
func kill(key: String, shown: String, species: String, kind: String, day: int) -> String:
	if key == "" or species == "":
		return ""

	if not kills.has(species):
		kills[species] = {}

	var n: int = int(kills[species].get(key, 0)) + 1
	kills[species][key] = n
	var lead: Array = hunt_lead.get(species, [])

	if not lead.is_empty() and str(lead[0]) != key and n <= int(lead[2]):
		return ""   # not ahead of the leader

	var told: int = int(lead[3]) if not lead.is_empty() and str(lead[0]) == key else -1   # a new leader has not been told yet
	hunt_lead[species] = [key, shown, n, told]

	if n < int(cfg.get("hunt_min", 5)) or told >= 0 or int(told_day.get(species, -1)) == day:
		return ""   # too few yet, this leader already told, or this species already told today

	hunt_lead[species][3] = day
	told_day[species] = day
	return _told(day, str(cfg.get("say_hunt", "%s is the island's top %s hunter, with %d kills.")) % [shown, kind, n])


# A named beast (G16) a player's blow killed (server_items make_carcass; never a mine guardian). Returns the line for every player.
func slain_kill(key: String, shown: String, beast: String, kind: String, day: int) -> String:
	if key == "" or beast == "":
		return ""

	slain.append([beast, kind, key, shown, day])

	if slain.size() > int(cfg.get("slain_max", 20)):
		slain = slain.slice(slain.size() - int(cfg.get("slain_max", 20)))

	return _told(day, str(cfg.get("say_slain", "%s killed %s the %s.")) % [shown, beast, kind])


# G10 slice 5: a player's own kill of a size species, `kg` its weight. Returns the line for every player when it is the biggest of its kind
# so far, else "". A tie keeps the first.
func big_kill(key: String, shown: String, species: String, kind: String, kg: int, day: int) -> String:
	if key == "" or kg <= 0 or not (cfg.get("size", {}).get("species", []) as Array).has(species):
		return ""

	var best: Array = big.get(species, [])

	if not best.is_empty() and kg <= int(best[0]):
		return ""

	big[species] = [kg, key, shown, day]
	return _told(day, str(cfg.get("say_big", "%s took a %s of %d kg, the biggest on the island.")) % [shown, kind, kg])


func _told(day: int, line: String) -> String:
	recent.append([day, line])

	if recent.size() > int(cfg.get("recent_max", 6)):
		recent = recent.slice(recent.size() - int(cfg.get("recent_max", 6)))

	return line


# True when the town board has something to show: a fish record, a hunt leader at hunt_min kills or more, or a named beast slain.
func has_records() -> bool:
	if not fish_best.is_empty() or not slain.is_empty() or not big.is_empty():
		return true

	for sp in hunt_lead:
		if int(hunt_lead[sp][2]) >= int(cfg.get("hunt_min", 5)):
			return true

	return false


# The record lines told in the last notice_days game days, newest first, at most notice_lines (the town board's Notices).
func news(today: int) -> Array:
	var out: Array = []

	for i in range(recent.size() - 1, -1, -1):
		if out.size() >= int(cfg.get("notice_lines", 3)):
			break

		if today - int(recent[i][0]) <= int(cfg.get("notice_days", 168)):
			out.append(str(recent[i][1]))

	return out


# What Tobin ("fish") or Cadoc ("hunt") says: a head line and the records, biggest first. name_of: (species) -> its name in a sentence.
# most > 0 (the town board): at most that many rows, and "" when there are none. "slain": the named beasts slain, newest first.
func lines(kind: String, name_of: Callable, most: int = 0) -> String:
	var rows: Array = []

	if kind == "slain":
		for i in slain.size():
			rows.append([i, str(cfg.get("slain_row", "%s the %s, by %s on day %d")) % [str(slain[i][0]), str(slain[i][1]), str(slain[i][3]), int(slain[i][4])]])
	elif kind == "big":
		for sp in big:
			rows.append([int(big[sp][0]), "%s: %d kg, %s" % [str(name_of.call(str(sp))).capitalize(), int(big[sp][0]), str(big[sp][2])]])
	elif kind == "fish":
		for sp in fish_best:
			rows.append([int(fish_best[sp][0]), "%s: %s, %s" % [str(name_of.call(str(sp))).capitalize(), _kg(int(fish_best[sp][0])), str(fish_best[sp][2])]])
	else:
		for sp in hunt_lead:
			if int(hunt_lead[sp][2]) >= int(cfg.get("hunt_min", 5)):
				rows.append([int(hunt_lead[sp][2]), "%s: %s, %d" % [str(name_of.call(str(sp))).capitalize(), str(hunt_lead[sp][1]), int(hunt_lead[sp][2])]])

	if rows.is_empty():
		return "" if most > 0 else str(cfg.get("none_" + kind, ""))

	rows.sort_custom(func(a, b): return int(a[0]) > int(b[0]))
	var out: PackedStringArray = PackedStringArray([str(cfg.get("head_" + kind, ""))])

	for row in rows.slice(0, most if most > 0 else int(cfg.get("most_lines", 8))):
		out.append(str(row[1]))

	return "\n".join(out)


static func _kg(grams: int) -> String:
	return "%d g" % grams if grams < 1000 else "%.2f kg" % (float(grams) / 1000.0)
