extends RefCounted

# One climate per island (Sonny's record, docs/water/watershed_rebuild_design.md A4: record/climate.json, one object per island id),
# and the one air temperature everything reads (docs/design/one_temperature.md, coordinator 8 Nov 2026):
#   air at a place = sea_level_mean_c + seasonal_swing_c x cos(TAU (year phase - warmest_year_phase)) + the spell (spell_amplitude_c, spell_days)
#                    + daily_range_c / 2 x day_shape(hour) - lapse_c_per_km x height / 1000
# Weather (temp_c, so snow, breath, the HUD and the server's warmth), ice and snow all use it. The fields come from latitude (below).
# Static helpers only; thread safe.
#
# snow_bias_c (OVERNIGHT_DECISIONS_8NOV.md row 21, one_sky_design.md section 7) is read by the snow and ice layer alone: whether rain falls
# as snow, and the ice on still water, use the air plus snow_bias_c (starter -5.16 C, so for them the start island is the old 9 C island at
# sea level, and its ice and snow figures hold); everything else (the HUD, breath, warmth, fire, cold water, cave air, springs, temp_c)
# reads the plain air.

# Climate by latitude (R-WORLD-CLIMATE-LATITUDE, Dave 13 Dec 2026, choice C1: "its going to be a system wide thing with the temps, rainfall and weather strongly effected by the latitude from the equaitor"; plan doc
# https://claude.ai/artifact/H68zWNYmGHDT745zHqZwvT): every field is a smooth curve over |latitude| (0 at the equator, 1 at the pole),
# so the air changes smoothly as you travel north or south, with no jump at a row or zone edge. The year mean is world.json's
# temperature_by_abs_latitude (the curve the tiles are baked with). The other curves have a control point exactly at the starter row's
# centre (STARTER_ABS_LAT, row 4, 34.3 S), so the start area keeps its numbers (choice C2): mean 14.16, swing +-5, day range 8, spells
# +-4, snow_bias_c -5.16. Seasonal swing grows toward the poles, the day's range is widest in the dry equator rows (design: WORLD_FORMAT_SPEC
# "Seasonal swing by latitude"). snow_bias_c (choice C4, keep the start area's winter snow) is the snow and ice layer's offset over the
# temperate band, fading to 0 at the desert and arctic edges. Curve numbers other than the starter's are judged first values, tuned in play.
const STARTER_ABS_LAT := 4.0 / 10.5             # the starter row's centre in |latitude| (Climate.latitude_of_row(4) / 90)
const STARTER_SNOW_BIAS_C := -5.16
const SWING_BY_ABS_LAT := [[0.0, 0.0], [0.14, 2.0], [STARTER_ABS_LAT, 5.0], [0.71, 12.0], [1.0, 14.0]]   # 0 at the equator: the half-year flip there is no step
const DAY_RANGE_BY_ABS_LAT := [[0.0, 14.0], [0.14, 12.0], [STARTER_ABS_LAT, 8.0], [0.71, 6.0], [1.0, 5.0]]
const SPELL_BY_ABS_LAT := [[0.0, 3.0], [STARTER_ABS_LAT, 4.0], [1.0, 3.0]]
const SNOW_BIAS_BY_ABS_LAT := [[0.14, 0.0], [0.24, STARTER_SNOW_BIAS_C], [0.62, STARTER_SNOW_BIAS_C], [0.71, 0.0]]
# world.json temperature_by_abs_latitude, used only when world.json cannot be read.
const MEAN_BY_ABS_LAT := [[0.0, 30.0], [0.14, 26.0], [0.24, 20.0], [0.43, 13.0], [0.62, 6.0], [0.71, 0.0], [1.0, -18.0]]
const LAPSE_C_PER_KM := 6.5
const WARMEST_YEAR_PHASE := 0.375
const SPELL_DAYS := [3.0, 6.0]
const SPELL_STREAM := 31                         # one spell noise for the world (the starter's old stream, so its spells are unchanged)

# A caller that names only a zone group (no row) gets that group's middle row, on the starter's side of the equator (same seasons).
const ZONE_ROW := {"desert": 0.0, "transition": 2.0, "temperate": 4.0, "starter": 4.0, "arctic": 9.0}

# Cold and warm spells (coordinator and Sonny, 8 Nov 2026): a departure of the day's mean from the season, the same on server and client
# from the world seed and the island. Sonny's fields: spell_amplitude_c (the +- size; starter 4 C, judged so the coast gets air frosts on
# some winter nights like Fort William; a small ocean island about 2) and spell_days ([shortest, longest] spell). Two smooth noises, one on
# a grid of the longest and one of the shortest, mixed SPELL_LONG_SHARE to the rest: a bounded walk that always relaxes back to the
# season. spell_stream is ours (the noise stream per island). The record and the baked snow window use the climate WITHOUT spells
# (the long-run average); the live air adds them.
const SPELL_LONG_SHARE := 0.6

const DAY_COLDEST_HOUR := 5.0             # just before dawn (Met Office: the coolest air comes just before dawn)
const DAY_WARMEST_HOUR := 15.0            # mid afternoon


# Latitude comes from the world grid (Dave, 8 Nov): 21 x 21 tiles, the centre row (world.json `equator_tile_row`) is the equator.
# North is -Z, so a row with a larger number than the equator's lies south, and its latitude is negative. Read by the sun and moon
# (and the fog's sunrise).
# world_settings.gd latitude_for_z runs from 0 at the equator row's centre to 1 at the poles (the wrap seam half the world away), so
# latitude in degrees is that x 90 (Jamie, 8 Nov), and one row is 90 / 10.5 = 8.57 degrees: the starter row 4's centre is 34.3 S.
const TILES_Z := 21                       # worlds/base_world/world.json tiles_z
const DEG_PER_ROW := 90.0 / (float(TILES_Z) * 0.5)
const STARTER_ROW := 4                    # the starter island's tile row (world.json starter_tiles: [3, 4]; the cave tile 3,4)


const WORLD_PATH := "res://worlds/base_world/world.json"
const WorldSettingsScript := preload("res://src/worldgen/settings/world_settings.gd")
# Fractional rows are snapped to this step (960 m on a 15,360 m tile, under 0.3 C of air) so the server can cache by it and agrees with
# every client.
const ROW_STEP := 1.0 / 16.0

# world.json's mean curve and lapse, read once when the script loads (read-only afterwards, so thread safe).
static var _world: Dictionary = _from_world()

# The tile row a world z (metres) lies in: row 0 runs from z 0 to one tile south (+Z), as terrain_client's weather zone counts it.
static func row_of_z(z_m: float, tile_size_m: float) -> int:
	return floori(z_m / tile_size_m)


# One tile row in, its signed latitude in degrees out (south negative), held to the poles: latitude_for_z x 90 at the row's centre.
static func latitude_of_row(row: float, equator_row: int = 0) -> float:
	return clampf(-(row - float(equator_row)) * DEG_PER_ROW, -90.0, 90.0)


# The game calendar is the starter island's (day 0 its spring equinox, midsummer at phase 0.25), so the sun's declination takes the
# sign of the starter's hemisphere: -1 south of the equator, +1 north.
static func calendar_sign() -> float:
	return -1.0 if latitude_of_row(STARTER_ROW) < 0.0 else 1.0


# A row's own year phase (0 its spring equinox, 0.25 its midsummer) from the calendar's: half a year on across the equator from the
# starter's hemisphere, the same on its side and on the equator row itself. For season reads by place (Steve's season_at).
static func local_year_phase(year_phase: float, row: float, equator_row: int = 0) -> float:
	var lat: float = latitude_of_row(row, equator_row)
	var across: bool = lat != 0.0 and signf(lat) != calendar_sign()
	return fposmod(year_phase + (0.5 if across else 0.0), 1.0)


static func of_zone(group: String) -> Dictionary:
	return of_row(float(ZONE_ROW.get(group, STARTER_ROW)))


# The climate of a (fractional) tile row: of_latitude at its latitude.
static func of_row(row: float, equator_row: int = 0) -> Dictionary:
	return of_latitude(latitude_of_row(row, equator_row))


# The climate at a latitude in degrees (either hemisphere): the fields mean_c, air_c, spell_c and the rest read, each from its curve.
static func of_latitude(latitude_deg: float) -> Dictionary:
	var a: float = clampf(absf(latitude_deg) / 90.0, 0.0, 1.0)
	return {
		"sea_level_mean_c": WorldSettingsScript.sample_curve(_world["mean"], a),
		"seasonal_swing_c": WorldSettingsScript.sample_curve(SWING_BY_ABS_LAT, a),
		"warmest_year_phase": WARMEST_YEAR_PHASE,
		"daily_range_c": WorldSettingsScript.sample_curve(DAY_RANGE_BY_ABS_LAT, a),
		"lapse_c_per_km": float(_world["lapse"]),
		"spell_amplitude_c": WorldSettingsScript.sample_curve(SPELL_BY_ABS_LAT, a),
		"spell_days": SPELL_DAYS,
		"spell_stream": SPELL_STREAM,
		"snow_bias_c": WorldSettingsScript.sample_curve(SNOW_BIAS_BY_ABS_LAT, a),
	}


# The row to read for a caller that may name no row (NAN): its zone group's middle row (ZONE_ROW), else the row given.
static func row_or_zone(row: float, group: String) -> float:
	return float(ZONE_ROW.get(group, STARTER_ROW)) if is_nan(row) else row


# The fractional tile row of a world z (metres), centred like latitude_of_row (row r's centre is r), snapped to ROW_STEP: the row the
# server and the clients read a spot's air at.
static func row_f_of_z(z_m: float, tile_size_m: float) -> float:
	return snappedf(z_m / tile_size_m - 0.5, ROW_STEP)


# The ice row of a world z: row_f_of_z snapped to ICE_ROW_STEP (3.84 km). Pond, puddle and sea ice and the thaw moat read it on server and
# client: the ice follows the latitude, while its caches stay few (an hourly walk over the winter per answer).
const ICE_ROW_STEP := 0.25


static func ice_row_of_z(z_m: float, tile_size_m: float) -> float:
	return snappedf(z_m / tile_size_m - 0.5, ICE_ROW_STEP)


# world.json's mean curve and lapse ({"mean", "lapse"}); the constants above when it cannot be read.
static func _from_world() -> Dictionary:
	var out: Dictionary = {"mean": MEAN_BY_ABS_LAT, "lapse": LAPSE_C_PER_KM}
	var errors: Array = []
	var settings: WorldSettingsScript = WorldSettingsScript.load_from_file(WORLD_PATH, errors) if FileAccess.file_exists(WORLD_PATH) else null

	if settings == null or settings.temperature_points.is_empty():
		return out

	out["mean"] = settings.temperature_points
	out["lapse"] = settings.lapse_rate_c_per_km
	return out


# The spell (C) on this island at game time `game_s`: -spell_amplitude_c .. +spell_amplitude_c, smooth, the same for every caller with the same seed.
static func spell_c(climate: Dictionary, seed_value: int, game_s: float) -> float:
	var stream: int = int(climate.get("spell_stream", 31))
	var spell_days: Array = climate.get("spell_days", [3.0, 6.0])
	var day: float = game_s / 86400.0
	var long_part: float = _noise(seed_value, stream, day / float(spell_days[1]))
	var short_part: float = _noise(seed_value, stream + 100, day / float(spell_days[0]))
	var mix: float = SPELL_LONG_SHARE * long_part + (1.0 - SPELL_LONG_SHARE) * short_part
	return float(climate.get("spell_amplitude_c", 0.0)) * (2.0 * mix - 1.0)


# The day's mean air (C) at `altitude_m`: the season and the height, no day and night swing.
static func mean_c(climate: Dictionary, year_phase: float, altitude_m: float = 0.0) -> float:
	var seasonal: float = float(climate["seasonal_swing_c"]) * cos(TAU * (year_phase - float(climate["warmest_year_phase"])))
	return float(climate["sea_level_mean_c"]) + seasonal - float(climate["lapse_c_per_km"]) * maxf(altitude_m, 0.0) / 1000.0


# What the snow and ice layer adds to the air (C): the island's snow_bias_c (0 where it has none).
static func snow_bias_c(climate: Dictionary) -> float:
	return float(climate.get("snow_bias_c", 0.0))


# The year's mean air (C) at `altitude_m`: no season and no day and night swing. Still cave air sits at it (Jamie's caves page, #664).
static func year_mean_c(climate: Dictionary, altitude_m: float = 0.0) -> float:
	return float(climate["sea_level_mean_c"]) - float(climate["lapse_c_per_km"]) * maxf(altitude_m, 0.0) / 1000.0


# The air (C) at `altitude_m` at this hour: the day's mean plus half the day's range times day_shape.
static func air_c(climate: Dictionary, year_phase: float, hour: float, altitude_m: float = 0.0) -> float:
	return mean_c(climate, year_phase, altitude_m) + 0.5 * float(climate["daily_range_c"]) * day_shape(hour)


# -1 at the coldest hour, +1 at the warmest, between them a half cosine each way (rising over 10 hours, falling over 14), so the day's
# mean is 0.
static func day_shape(hour: float) -> float:
	var rise_h: float = DAY_WARMEST_HOUR - DAY_COLDEST_HOUR
	var since: float = fposmod(hour - DAY_COLDEST_HOUR, 24.0)

	if since < rise_h:
		return -cos(PI * since / rise_h)

	return cos(PI * (since - rise_h) / (24.0 - rise_h))


# Smooth value noise in 0..1 along one axis, per (seed, stream): the weather's own noise (weather.gd _noise), copied so this file needs no
# other script.
static func _noise(seed_value: int, stream: int, t: float) -> float:
	var i: int = int(floor(t))
	var f: float = t - float(i)
	f = f * f * (3.0 - 2.0 * f)
	return lerpf(_hash(seed_value, stream, i), _hash(seed_value, stream, i + 1), f)


static func _hash(seed_value: int, stream: int, i: int) -> float:
	var h: int = (seed_value * 73856093) ^ (stream * 19349663) ^ (i * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xFFFF) / 65535.0
