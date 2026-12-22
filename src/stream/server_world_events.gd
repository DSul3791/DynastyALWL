extends RefCounted
# G15 weekly world events, slice 1 (TODO.md Gameplay loops G15; data/creatures/world_events.json). Once a game week the week's event happens:
# now the dragon sighting (a living Gold or Silver dragon, R-CREATURE-DRAGON-TALK, is named to every player online, with the way from each).
# The last week told is saved through the items save set (world_events.json), so a restart never tells a week twice.

const BanditsScript := preload("res://src/stream/server_bandits.gd")   # way_words: "about 1.5 km north"
const FILE := "world_events.json"
const VERSION := 1

var cfg: Dictionary = {}
var animals                       # ServerAnimals: .animals (id -> {sp, pos, ...}) and species_def(sp)
var game_seconds: Callable        # () -> float, the game clock
var peer_positions: Callable      # () -> {peer: Vector3}, the players online
var say: Callable                 # (peer, text): a line to one player
var told_week: int = -1           # the last game week whose event happened (or passed)
var _tried_hour: int = -1         # the game hour of the last try (not saved: one try an hour)


func setup(path: String = "res://data/creatures/world_events.json") -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	cfg = parsed if parsed is Dictionary else {}


# Called on the server tick; the work is one compare until the week's day and hour come.
func tick() -> void:
	if not game_seconds.is_valid():
		return

	var hours: int = floori(float(game_seconds.call()) / 3600.0)

	if hours == _tried_hour:
		return

	_tried_hour = hours
	var week_days: int = maxi(int(cfg.get("week_days", 7)), 1)
	var day: int = floori(hours / 24.0)
	var week: int = floori(float(day) / float(week_days))

	if week == told_week or posmod(day, week_days) != int(cfg.get("day", 0)):
		return

	if posmod(hours, 24) < int(cfg.get("hour", 18)):
		return

	if dragon_sighting() > 0 or posmod(hours, 24) == 23:
		told_week = week   # told, or the day is over with no dragon: the week passes


# The dragon sighting: the first living dragon of cfg.dragons, named to every player online with the way from each. -> the players told.
func dragon_sighting() -> int:
	if animals == null or not peer_positions.is_valid() or not say.is_valid():
		return 0

	var found: Dictionary = {}

	for sp in cfg.get("dragons", []):
		for id in animals.animals:
			var a: Dictionary = animals.animals[id]

			if str(a["sp"]) == str(sp) and not a.has("held"):
				found = a
				break

		if not found.is_empty():
			break

	if found.is_empty():
		return 0

	var def: Dictionary = animals.species_def(str(found["sp"]))
	var name: String = str(def.get("talker", {}).get("name", def.get("name", "a dragon")))
	var at: Vector3 = found["pos"]
	var told: int = 0
	var where: Dictionary = peer_positions.call()

	for peer in where:
		var p: Vector3 = where[peer]
		say.call(int(peer), str(cfg.get("line", "Shepherds saw %s the %s in the sky, %s of you.")) % [name, str(def.get("name", "dragon")), BanditsScript.way_words(Vector2(p.x, p.z), Vector2(at.x, at.z))])
		told += 1

	return told


func save_state() -> Dictionary:
	return {"version": VERSION, "told_week": told_week}


func load_state(parsed: Variant) -> void:
	told_week = int(parsed.get("told_week", -1)) if parsed is Dictionary else -1
