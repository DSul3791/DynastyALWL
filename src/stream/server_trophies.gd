extends RefCounted

# Island records (TODO G10 slice 1; data/items/trophies.json). Pure state: server_items calls fish() and kill() and says what they return.
# A leader is stored by character key (never sent) with the name shown at the time.

const PATH := "res://data/items/trophies.json"

var cfg: Dictionary = {}
var fish_best: Dictionary = {}    # species -> [grams, key, shown name, game day]
var kills: Dictionary = {}        # species -> {key: count}
var hunt_lead: Dictionary = {}    # species -> [key, shown name, count, game day this leader was told or -1]
var told_day: Dictionary = {}     # species -> the game day a hunt leader of it was last told to all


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


func save_state() -> Dictionary:
	return {"version": 1, "fish": fish_best.duplicate(true), "kills": kills.duplicate(true), "lead": hunt_lead.duplicate(true), "told": told_day.duplicate()}


# A fish a player caught by hand. Returns the line for every player when it is a new record, else "".
func fish(key: String, shown: String, species: String, grams: int, day: int, words: String) -> String:
	if key == "" or grams <= 0:
		return ""

	var best: Array = fish_best.get(species, [])

	if not best.is_empty() and grams <= int(best[0]):
		return ""

	fish_best[species] = [grams, key, shown, day]
	return str(cfg.get("say_fish", "%s caught a %s, a new island record.")) % [shown, words]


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
	return str(cfg.get("say_hunt", "%s is the island's top %s hunter, with %d kills.")) % [shown, kind, n]


# What Tobin ("fish") or Cadoc ("hunt") says: a head line and the records, biggest first. name_of: (species) -> its name in a sentence.
func lines(kind: String, name_of: Callable) -> String:
	var rows: Array = []

	if kind == "fish":
		for sp in fish_best:
			rows.append([int(fish_best[sp][0]), "%s: %s, %s" % [str(name_of.call(str(sp))).capitalize(), _kg(int(fish_best[sp][0])), str(fish_best[sp][2])]])
	else:
		for sp in hunt_lead:
			if int(hunt_lead[sp][2]) >= int(cfg.get("hunt_min", 5)):
				rows.append([int(hunt_lead[sp][2]), "%s: %s, %d" % [str(name_of.call(str(sp))).capitalize(), str(hunt_lead[sp][1]), int(hunt_lead[sp][2])]])

	if rows.is_empty():
		return str(cfg.get("none_" + kind, ""))

	rows.sort_custom(func(a, b): return int(a[0]) > int(b[0]))
	var out: PackedStringArray = PackedStringArray([str(cfg.get("head_" + kind, ""))])

	for row in rows.slice(0, int(cfg.get("most_lines", 8))):
		out.append(str(row[1]))

	return "\n".join(out)


static func _kg(grams: int) -> String:
	return "%d g" % grams if grams < 1000 else "%.2f kg" % (float(grams) / 1000.0)
