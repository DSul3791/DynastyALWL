extends RefCounted
# G15 weekly world events, slice 1 (TODO.md Gameplay loops G15; data/creatures/world_events.json). Once a game week the week's event happens:
# now the dragon sighting (a living Gold or Silver dragon, R-CREATURE-DRAGON-TALK, is named to every player online, with the way from each).
# The last week told is saved through the items save set (world_events.json), so a restart never tells a week twice. Wild animals live only
# near players and are not saved, so each game hour the spot of each living dragon is kept (last_seen, saved): the sighting names a dragon
# alive now, else where one was last seen (review G15: a dragon met by nobody that evening is still "seen").

const BanditsScript := preload("res://src/stream/server_bandits.gd")   # way_words: "about 1.5 km north"
const Weather := preload("res://src/shared/weather.gd")   # season_of_row: a season line goes only where it is that season
const FILE := "world_events.json"
const VERSION := 1

var cfg: Dictionary = {}
var animals                       # ServerAnimals: .animals (id -> {sp, pos, ...}) and species_def(sp)
var game_seconds: Callable        # () -> float, the game clock
var peer_positions: Callable      # () -> {peer: Vector3}, the players online
var say: Callable                 # (peer, text): a line to one player
var told_week: int = -1           # the last game week whose event happened (or passed)
var told_year: int = -1           # the last game year whose Harvest Festival was told (G9)
var items                         # ServerItems (G15 slice 3 falling star): ground_height, water_depth_at, table, drop_in_world; unset: no star falls
var told_star: int = -1           # G15 slice 3: the last game week whose star fell (saved: never twice after a restart)
var star: Array = []              # G15 slice 3: [x, z, game hour] of the last fall (saved; for a later map mark or tests)
var star_fire: int = -1           # G15 slice 3: the world id of the fire at the last fall (not saved: a camp fire record is never saved; laid again)
var rng := RandomNumberGenerator.new()   # the star's spot and pieces (tests seed it)
var told_pedlar: int = -1        # G15 slice 2: the last game week whose pedlar arrival line was told (saved: never twice after a restart)
var told_lines: Dictionary = {}   # season line day_of_year (String) -> the last game year it was told (G9 winter warning)
var last_seen: Dictionary = {}    # dragon species -> [x, z, game hour]: where and when one lived at an hourly look (saved)
var save_soon: Callable           # () -> void: ask the items save set for a save soon (a week told is never told twice after a hard stop)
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
	_look_for_dragons()
	_harvest_festival(floori(hours / 24.0))
	_season_lines(floori(hours / 24.0))
	_pedlar_arrives(hours)
	if not _falling_star(hours):
		_star_glow(hours)
	var week_days: int = maxi(int(cfg.get("week_days", 7)), 1)
	var day: int = floori(hours / 24.0)
	var week: int = floori(float(day) / float(week_days))

	if week == told_week or posmod(day, week_days) != int(cfg.get("day", 0)):
		return

	if posmod(hours, 24) < int(cfg.get("hour", 18)):
		return

	if dragon_sighting() > 0 or posmod(hours, 24) == 23:
		told_week = week   # told, or the day is over with no dragon: the week passes

		if save_soon.is_valid():
			save_soon.call()


# Each game hour: the spot and game hour of each living dragon (one walk over the animals an hour). -> the species alive now.
func _look_for_dragons() -> Array:
	var alive: Array = []

	if animals == null:
		return alive

	var kinds: Array = cfg.get("dragons", [])
	var hour: float = floorf(float(game_seconds.call()) / 3600.0) if game_seconds.is_valid() else 0.0

	for id in animals.animals:
		var a: Dictionary = animals.animals[id]

		if kinds.has(str(a["sp"])) and not a.has("held"):
			last_seen[str(a["sp"])] = [snappedf((a["pos"] as Vector3).x, 0.1), snappedf((a["pos"] as Vector3).z, 0.1), hour]
			alive.append(str(a["sp"]))

	return alive


# The dragon sighting: the first dragon of cfg.dragons alive now or, failing that, the one seen last (last_seen), named to every player online with the
# way from each. -> the players told.
func dragon_sighting() -> int:
	if animals == null or not peer_positions.is_valid() or not say.is_valid():
		return 0

	var alive: Array = _look_for_dragons()   # alive now: its spot now
	var sp: String = ""

	for kind in cfg.get("dragons", []):
		if alive.has(str(kind)):
			sp = str(kind)   # a dragon alive now first (review G15)
			break

	if sp == "":
		for kind in last_seen:
			if sp == "" or float(last_seen[kind][2]) > float(last_seen[sp][2]):
				sp = str(kind)   # else the one seen last

	if sp == "":
		return 0   # no dragon seen yet on this server

	var def: Dictionary = animals.species_def(sp)
	var name: String = str(def.get("talker", {}).get("name", def.get("name", "a dragon")))
	var at: Vector2 = Vector2(float(last_seen[sp][0]), float(last_seen[sp][1]))
	var told: int = 0
	var where: Dictionary = peer_positions.call()

	for peer in where:
		var p: Vector3 = where[peer]
		say.call(int(peer), str(cfg.get("line", "Shepherds saw %s the %s in the sky, %s of you.")) % [name, str(def.get("name", "dragon")), BanditsScript.way_words(Vector2(p.x, p.z), at)])
		told += 1

	return told


# G9 the Harvest Festival (world_events.json harvest): on its day of the year, from the first hour with a player online, every player online hears
# the line; once a game year. The prices are TradePrices.festival_mult.
func _harvest_festival(day: int) -> void:
	var hv: Dictionary = cfg.get("harvest", {})
	var year: int = floori(day / 365.0)

	if hv.is_empty() or posmod(day, 365) != int(hv.get("day_of_year", -1)) or year == told_year or not peer_positions.is_valid() or not say.is_valid():   # starter-calendar: the festival is one island-wide calendar date, not a season by place (open to Dave)
		return

	var online: Variant = peer_positions.call()

	if online.is_empty():
		return   # survival audit 22 Dec 2026: nobody online at the day's first hour used up the year's line; the next hour of the day tries again

	told_year = year

	for peer in online:
		say.call(int(peer), str(hv.get("line", "Today is the Harvest Festival!")))

	if save_soon.is_valid():
		save_soon.call()


# G9 winter (world_events.json season_lines): on each line's day of the year, from the first hour the server sees, every player online hears
# it, once a game year: a week before winter, stock up; the first day of winter, the cold and the snow have come. A row's "season" keeps
# the line to players whose own place has that season (Weather.season_of_row by animals.row_of), not across the equator.
# shortcut: across the equator a player hears no winter line at all (one island-wide date); a line per row's own calendar waits for Dave.
func _season_lines(day: int) -> void:
	if not peer_positions.is_valid() or not say.is_valid():
		return

	var year: int = floori(day / 365.0)

	for row_v in cfg.get("season_lines", []):
		if not row_v is Dictionary:
			continue

		var row: Dictionary = row_v

		if posmod(day, 365) != int(row.get("day_of_year", -1)):   # starter-calendar: one island-wide date, as the Harvest Festival (open to Dave)
			continue

		var key: String = str(int(row["day_of_year"]))

		if int(told_lines.get(key, -1)) == year:
			continue

		var positions: Dictionary = peer_positions.call()

		if positions.is_empty():
			continue   # nobody online yet: the first player on that day still hears it

		told_lines[key] = year
		var game_s: float = float(game_seconds.call())

		for peer in positions:
			if _season_here(game_s, positions[peer]) == str(row.get("season", "")) or not row.has("season"):
				say.call(int(peer), str(row.get("line", "")))

		if save_soon.is_valid():
			save_soon.call()


# The season at a player's place: their tile row's own (animals.row_of, animals.equator_row); the starter calendar's with no row reader.
func _season_here(game_s: float, pos: Variant) -> String:
	if animals != null and pos is Vector3 and animals.get("row_of") is Callable and (animals.row_of as Callable).is_valid():
		return Weather.season_of_row(game_s, int(animals.row_of.call(pos)), int(animals.equator_row))

	return Weather.season_of(game_s)   # starter-calendar: tests and a server with no animals


# G15 slice 2 (plan fun-stuff/G15_S2_PEDLAR_PLAN.md, Claude's picks open to Dave): the travelling merchant visits the camp on day
# pedlar.day of each game week, game hours pedlar.from to pedlar.to. server_npcs asks this for a `visitor` NPC (away outside it).
func visiting(npc_id: String) -> bool:
	var p: Dictionary = cfg.get("pedlar", {})

	if npc_id != str(p.get("npc", "")) or not game_seconds.is_valid():
		return false

	return pedlar_window(float(game_seconds.call()))


func pedlar_window(game_s: float) -> bool:
	var p: Dictionary = cfg.get("pedlar", {})
	var hours: int = floori(game_s / 3600.0)
	var hour: int = posmod(hours, 24)
	var day: int = floori(hours / 24.0)
	return posmod(day, maxi(int(cfg.get("week_days", 7)), 1)) == int(p.get("day", 3)) and hour >= int(p.get("from", 8)) and hour < int(p.get("to", 20))


# At the start of his visit (once a game week, any hour of it after a restart), every player online hears the arrival line.
func _pedlar_arrives(hours: int) -> void:
	var p: Dictionary = cfg.get("pedlar", {})

	if p.is_empty() or not pedlar_window(float(hours) * 3600.0):
		return

	var week: int = floori(floori(hours / 24.0) / float(maxi(int(cfg.get("week_days", 7)), 1)))

	if week == told_pedlar:
		return

	told_pedlar = week

	if peer_positions.is_valid() and say.is_valid():
		for peer in peer_positions.call():
			say.call(int(peer), str(p.get("line", "")))

	if save_soon.is_valid():
		save_soon.call()


# G15 slice 3 the falling star (world_events.json star; fun-stuff/G15_S3_FALLING_STAR_PLAN.md): once a game week, at the first night hour of
# star.days with a player online, a star falls star.min_m..star.max_m from one player online (picked at random) on dry land. Every player online
# hears star.line with the way from each. The server lays star.chunks_min..chunks_max of star.item (meteorite iron, an Iron chunk works as an
# Iron ingot) in star.piles piles up to star.spread_m apart (a piece over water lies with the first); they lie star.lifetime_s as world content. A fire burns at the spot while a piece lies there (_star_glow). No dry spot in star.tries tries: try again next hour.
# Nobody online all night: the week passes. -> true when a star fell this hour.
func _falling_star(hours: int) -> bool:
	var c: Dictionary = cfg.get("star", {})

	if c.is_empty() or items == null or not peer_positions.is_valid():
		return false

	var week_days: int = maxi(int(cfg.get("week_days", 7)), 1)
	var day: int = floori(hours / 24.0)
	var hour: int = posmod(hours, 24)

	if floori(float(day) / float(week_days)) == told_star or not (c.get("days", []) as Array).any(func(d): return int(d) == posmod(day, week_days)):   # JSON numbers are floats
		return false

	if hour < int(c.get("from", 20)) and hour > int(c.get("to", 4)):
		return false   # day time: a falling star is seen only at night

	var where: Dictionary = peer_positions.call()

	if where.is_empty():
		return false

	var number: int = int(items.table.number_of(str(c.get("item", "iron_chunk"))))

	if number <= 0:
		return false

	var peers: Array = where.keys()
	var p: Vector3 = where[peers[rng.randi_range(0, peers.size() - 1)]]   # luck-exempt: which player the star falls near is a world roll, no player draws it
	var spot: Vector3 = Vector3.INF

	for i in int(c.get("tries", 12)):
		var bearing: float = rng.randf() * TAU   # luck-exempt: where a falling star lands is a world roll, no player draws it
		var dist: float = rng.randf_range(float(c.get("min_m", 400.0)), float(c.get("max_m", 900.0)))   # luck-exempt: where a falling star lands is a world roll, no player draws it
		var x: float = p.x + cos(bearing) * dist
		var z: float = p.z + sin(bearing) * dist
		var y: float = float(items.ground_height.call(x, z)) if items.ground_height.is_valid() else 0.0

		if y < float(c.get("land_m", 0.5)):
			continue   # the sea, or the beach at the tide line

		if items.water_depth_at.is_valid() and float(items.water_depth_at.call(Vector3(x, y, z))) > 0.05:
			continue   # a lake or a river

		spot = Vector3(x, y, z)
		break

	if spot == Vector3.INF:
		return false   # no dry land found: try again next hour

	spot = Vector3(snappedf(spot.x, 0.1), spot.y, snappedf(spot.z, 0.1))   # the fire's spot as saved (star, 0.1 m): the pieces' 1.5 m is measured from it (it was from the unsnapped point, so a piece could lie 1.43 m off)

	var left: int = rng.randi_range(int(c.get("chunks_min", 6)), int(c.get("chunks_max", 10)))   # luck-exempt: how many chunks a falling star leaves is a world roll, no player draws it
	var piles: int = maxi(int(c.get("piles", 3)), 1)

	for i in piles:
		var n: int = left if i == piles - 1 else ceili(float(left) / float(piles - i))
		var off: Vector2 = Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(1.5, float(c.get("spread_m", 6.0)))   # luck-exempt: a world roll, no player draws it; never in the fire at the spot
		var y: float = float(items.ground_height.call(spot.x + off.x, spot.z + off.y)) if items.ground_height.is_valid() else spot.y

		if y < float(c.get("land_m", 0.5)) or (items.water_depth_at.is_valid() and float(items.water_depth_at.call(Vector3(spot.x + off.x, y, spot.z + off.y))) > 0.05):
			off = Vector2(1.5, 0.0)   # this piece would land in water: it lies 1.5 m east of the fire
			y = spot.y

		items.drop_world_made(number, n, Vector3(spot.x + off.x, y, spot.z + off.y), float(c.get("lifetime_s", 25200.0)))   # world content: never merged into a player's pile, kept by a world reset
		left -= n

	if star_fire >= 0 and items.has_method("clear_bandit_camp"):
		items.clear_bandit_camp("star", [star_fire])   # the last fall's fire still burns: the new fall takes over (review G15 S3)

	star_fire = -1
	told_star = floori(float(day) / float(week_days))
	star = [snappedf(spot.x, 0.1), snappedf(spot.z, 0.1), float(hours)]

	if say.is_valid():
		for peer in where:
			var at: Vector3 = where[peer]
			say.call(int(peer), str(c.get("line", "A falling star lit the sky. It fell %s of you.")) % BanditsScript.way_words(Vector2(at.x, at.z), Vector2(spot.x, spot.z)))

	_star_glow(hours)

	if save_soon.is_valid():
		save_soon.call()

	return true


# Each game hour after a fall: the impact burns and smokes (seen from far at night) while a piece of the star lies there (coordinator pick
# 23 Dec 2026 for the find risk). No piece left there: the fire goes out and the fall is over. The pieces age out after star.lifetime_s (real seconds, 150 a game hour): the fire goes out then too. Needs ServerItems
# lay_star_glow / star_glow_there / count_near (else: no fire).
func _star_glow(hours: int) -> void:
	if star.size() != 3 or items == null or not items.has_method("lay_star_glow"):
		return

	var c: Dictionary = cfg.get("star", {})
	var at := Vector3(float(star[0]), 0.0, float(star[1]))

	if items.get("ground_ready") is Callable and (items.ground_ready as Callable).is_valid() and not bool(items.ground_ready.call(at.x, at.z)):
		return   # the ground there is read in the background: look again next hour (never a read on the main thread)

	at.y = float(items.ground_height.call(at.x, at.z)) if items.ground_height.is_valid() else 0.0
	var over: bool = float(hours) - float(star[2]) >= float(c.get("lifetime_s", 25200.0)) / 150.0   # the pieces aged out
	over = over or int(items.count_near(int(items.table.number_of(str(c.get("item", "iron_chunk")))), at, float(c.get("spread_m", 6.0)) + 2.0)) <= 0   # all world items are in memory: the last piece taken
	var there: bool = star_fire >= 0 and bool(items.star_glow_there(star_fire))

	if over:
		if there:
			items.clear_bandit_camp("star", [star_fire])

		star_fire = -1
		star = []   # the fall is over: no more looks

		if save_soon.is_valid():
			save_soon.call()
	elif not there:
		star_fire = int(items.lay_star_glow(at))


func save_state() -> Dictionary:
	return {"version": VERSION, "told_week": told_week, "told_year": told_year, "told_pedlar": told_pedlar, "told_star": told_star, "star": star.duplicate(), "told_lines": told_lines.duplicate(), "last_seen": last_seen.duplicate(true)}


func load_state(parsed: Variant) -> void:
	told_week = int(parsed.get("told_week", -1)) if parsed is Dictionary else -1
	told_year = int(parsed.get("told_year", -1)) if parsed is Dictionary else -1
	told_pedlar = int(parsed.get("told_pedlar", -1)) if parsed is Dictionary else -1
	told_star = int(parsed.get("told_star", -1)) if parsed is Dictionary else -1
	star = (parsed["star"] as Array).duplicate() if parsed is Dictionary and parsed.get("star") is Array and (parsed["star"] as Array).size() == 3 else []
	told_lines = {}

	if parsed is Dictionary and parsed.get("told_lines") is Dictionary:
		for key in parsed["told_lines"]:
			told_lines[str(key)] = int(parsed["told_lines"][key])
	last_seen = {}

	if parsed is Dictionary and parsed.get("last_seen") is Dictionary:
		for sp in parsed["last_seen"]:
			var row: Variant = parsed["last_seen"][sp]

			if row is Array and (row as Array).size() == 3 and (row as Array).all(func(v): return v is float or v is int):
				last_seen[str(sp)] = [float(row[0]), float(row[1]), float(row[2])]
