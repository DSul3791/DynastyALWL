extends Node

# The weather layer of the sound stage (client only; DESIGN_IDEAS "Weather sounds"):
# rain on the ground, on leaves and on water, a gale, thunder, and the hush of snow
# and fog. It only PLAYS a weather state; it does not decide the weather.
#
# Hooks (nothing drives them yet but the Esc > Settings "Sound test weather" button):
# - set_weather(kind, intensity): a later server/world weather system calls this.
#   Kinds: clear, drizzle, rain, storm, snow, blizzard, fog. Intensity 0 to 1 scales it.
#   Sounds fade over several seconds as the state changes.
# - `wind` (0 to 1) is read by sound_stage.gd and adds to the wind strength, which also
#   drives the grass sway; `hush` and `calls` quiet the nature layer (ambient_life.gd reads
#   `calls`, frogs get `frogs`).
# - signal lightning(at, distance_m): fired with each thunder roll, for a later sky flash.
#
# How the weather is meant to be chosen (owner, 2026-10-20, not built): by zone north to
# south, then season (dry zones stay dry, polar zones snow instead of rain), then the town
# spirit modifier (high spirit: mostly sun and light, warm nightly rain; low spirit: heavy
# storms, lightning, blizzards, days of rain, little sun), all in src/shared/weather.gd, a
# constant. The world's own weather (src/shared/weather.gd) now decides it; the client passes it to apply_state().
#
# Rain is quieter and duller where trees shelter you, with a patter on leaves instead; the
# water loop swells near ponds and rivers. Sounds: generated in assets/audio/weather/
# (make_weather.py); recordings in assets/audio/recorded/weather/ win.

const SoundStage := preload("res://src/client/sound_stage.gd")
const Sound3D := preload("res://src/client/sound_3d.gd")
const GENERATED_DIR := "res://assets/audio/weather/"
const RECORDED_DIR := "res://assets/audio/recorded/weather/"

# The strike event for the sky (Art direction): `lightning(at, distance_m)` fires at the moment of
# the flash, `at` being the strike's place relative to the player; the thunder sounds after
# distance / 343 m/s. strike(distance_m) makes one on demand (a script, a test, the weather system).
#
# Which strikes (Kathleen 9 Nov 2026, flags_sweep_9nov.md): the shared schedule, src/shared/thunder.gd Thunder.strikes, the same one the
# server's birds flush at (animals.json thunder.on), read with the world seed, the game clock and the weather. There is no random roll of
# its own any more, so a bird never startles at a clap nobody hears and every player hears the same storm. Every strike within
# THUNDER_HEARD_ALL_M is played (the birds flush within 1 km of a player); past it, out to THUNDER_REAL_MAX_M, the schedule has far more
# strikes than a storm should rumble (about one a real second over 15 km), so only a fixed share, THUNDER_FAR_KEEP, picked by a hash of
# the strike, is played as a far roll: about one a minute at the full storm, as the old roll gave.
signal lightning(at: Vector3, distance_m: float)

const FADE_PER_SEC := 0.15              # about 7 s from none to full
const ThunderScript := preload("res://src/shared/thunder.gd")
const RainAudio := preload("res://src/shared/rain_audio.gd")
const THUNDER_HEARD_ALL_M := 3000.0     # every shared strike this near is played (the server's birds flush within 1 km of a player)
const THUNDER_FAR_KEEP := 0.015         # the share of shared strikes past that played as far rolls (about one a minute at storm 1)
const THUNDER_CATCH_UP_S := 120.0       # game seconds; a longer gap (login, a clock jump) starts the schedule fresh, no backlog of claps
const THUNDER_NEAR_M := 500.0           # closer than this: sharp crack and thud
const THUNDER_FAR_M := 1800.0           # farther than this: a low grumble
# Real thunder (always on since Dave's 8 Nov ruling; docs/design/thunder_delay_design.md, Jamie #683 lesson 6): the full travel time, 3 s a km, so counting
# the seconds gives the distance; strikes out to 15 km, past 5 km a quiet low rumble only, and past 10 km lost in a wind.
const THUNDER_REAL_MAX_M := 15000.0
const THUNDER_QUIET_FROM_M := 5000.0     # past this the level follows spreading and air loss, not the near ramp
const THUNDER_AIR_DB_PER_KM := 0.6       # the low rumble left after 5 km loses little to the air
const THUNDER_WIND_LOST_FROM_M := 10000.0
const THUNDER_WIND_LOST_DB := 14.0       # at wind 1, past 10 km (Jamie: a faint grumble on a still evening, unheard in wind)
# Distant thunder is dulled by the air and by cover: air_bands.gd puts it on a low-passed child of Weather (one filter per band).
const AirBands := preload("res://src/client/air_bands.gd")
const OutdoorAir := preload("res://src/client/outdoor_air.gd")
const GameClock := preload("res://src/shared/game_clock.gd")
const FreezeWatchScript := preload("res://src/debug/freeze_watch.gd")
const SPEED_OF_SOUND := 343.0

# kind: rain (0 to 1), wind (0 to 1), hush (0 to 1, quiets the nature layer), thunder (0 or 1),
# calls (share of the birds and insects still calling), frogs (share of frog calls: more than 1 in
# light rain, which they like, none in storms, snow and blizzards; owner 2026-10-20).
const TICK_SEC := 0.05                 # the whole weather mix runs at 20 Hz on the accumulated time
const KINDS := {
	"clear": {"rain": 0.0, "wind": 0.0, "hush": 0.0, "thunder": 0.0, "calls": 1.0, "frogs": 1.0},
	"drizzle": {"rain": 0.3, "wind": 0.1, "hush": 0.1, "thunder": 0.0, "calls": 0.0, "frogs": 1.6},
	"rain": {"rain": 0.65, "wind": 0.25, "hush": 0.25, "thunder": 0.0, "calls": 0.0, "frogs": 1.2},
	"storm": {"rain": 1.0, "wind": 0.75, "hush": 0.4, "thunder": 1.0, "calls": 0.0, "frogs": 0.0},
	"snow": {"rain": 0.0, "wind": 0.05, "hush": 0.5, "thunder": 0.0, "calls": 0.4, "frogs": 0.0},
	"blizzard": {"rain": 0.0, "wind": 1.0, "hush": 0.3, "thunder": 0.0, "calls": 0.0, "frogs": 0.0},
	"fog": {"rain": 0.0, "wind": 0.0, "hush": 0.2, "thunder": 0.0, "calls": 0.8, "frogs": 0.8},
}
const LOOP_DB := {"rain_light": -14.0, "rain_heavy": -13.0, "rain_leaves": -15.0, "rain_woodroof_light": -14.0, "rain_woodroof_heavy": -13.0, "rain_water": -17.0, "wind_storm": -18.0,
	"rain_stone": -14.0, "rain_mud": -15.0, "rain_litter": -16.0, "rain_snow": -23.0}
# Rain on the ground under the player (open sky only; under a canopy the leaves take it): which loops play and how loud is RainAudio.layers.
const GROUND_EASE_SEC := 1.5
const THUNDER_DB := -4.0
# The ground remembers the weather (owner's job 17): it soaks in rain and dries slowly, snow settles
# while it snows and melts above freezing. The footsteps read ground_wet and ground_snow.
const WET_RISE_SEC := 25.0              # rain from 0.25: dry to soaked in this long
const WET_DRY_SEC := 240.0
const SNOW_RISE_SEC := 60.0
const SNOW_MELT_SEC := 120.0            # at SNOW_MELT_FAST_C and above
const SNOW_MELT_FAST_C := 8.0           # snow air (snow_c) from which lying snow melts in SNOW_MELT_SEC; between MELT_C and this it melts slower
const HUSH_EASE_SEC := 4.0              # the snow hush follows the snow over this long
const SNOW_STAY_SEC := 900.0            # below it, snow stays a long while
const MELT_C := 1.0
const ICE_C := -2.0                     # air this cold freezes still water
const ICE_RISE_SEC := 900.0             # freezing over (real seconds, at that cold)
const ICE_MELT_SEC := 300.0             # open again above MELT_C
const COVER_EVERY_SEC := 0.4
const DRY_UNDER_SEC := 4.0               # under a canopy the ground dries this fast
const DRIP_DB := -22.0
const DRIP_EVERY := [0.5, 2.2]          # seconds between drips under trees at full rain

var forced_cover: bool = false          # --covered on the command line: always under a canopy (headless check)
var forced_ground: String = ""          # --rain-ground=NAME on the command line: the rain falls on that ground (headless check)
var forced: bool = false                # --weather=KIND on the command line: the world weather is ignored
var kind: String = "clear"
var intensity: float = 1.0
var rain: float = 0.0                   # smoothed levels the sound stage and HUD read
var rain_heard: float = 0.0             # the same level for the rain layers and drops only: held at 0 until the world's rain is RainAudio.AUDIBLE_FROM (BUG-004)
var rain_audible: bool = true           # the world's rain has passed AUDIBLE_FROM (apply_state)
var wind: float = 0.0
var hush: float = 0.0
var calls: float = 1.0
var frogs: float = 1.0                  # share of frog calls in this weather (can top 1 in light rain)
var thunders_played: int = 0
var ground_wet: float = 0.0             # 0 dry .. 1 soaked: puddle splashes, mud
var snow_hush: float = 0.0             # 0..1 the quiet of snow: lying snow 0.8, plus 0.2 while it falls; eased over 4 s (sound_stage dulls wind, nature and steps by it)
var ground_snow: float = 0.0            # 0 bare .. 1 snow lies: footsteps crunch
var drips_played: int = 0
var temp_c: float = 10.0
var snow_c: float = 10.0                # the snow layer's air (Weather.state snow_c): lying snow melts by it, as it falls by it (Dave 16 Dec 2026)
var ice_cover: float = 0.0              # 0 open water .. 1 still water frozen over (ice_sounds.gd)
var roofed: float = 0.0                 # 0 no roof overhead, 1 under a roof (lean-to and the like; smoothed): its rain is the roof patter, not leaves
var snow_fresh: float = 0.0             # --sound-outdoors: 1 snow just fell .. 0 settled (outdoor_air.gd); the hush follows it, not the snow lying
var outdoors: bool = false
var covered: float = 0.0                # 0 open, 1 under a canopy (smoothed); the ground there stays dry
var in_rock: float = 0.0                # the cave's rock enclosure (cave_sounds.rock_enclosure, smoothed there): from IN_ROCK_DRY the ground underfoot is a cave's, dry in any rain
const IN_ROCK_DRY := 0.5                # cave_air.json deep_from_enclosure: the enclosure from which the player counts as inside rock
var last_thunder: String = ""
var world_wind: float = 0.35            # the world's wind (0.15 calm to 1 storm), smoothed: sets the wind sound

var _wind_target: float = 0.35
var _stage                              # SoundStage
var _ambient                            # AmbientLife (zone weights)
var _rng := RandomNumberGenerator.new()
var _loops: Dictionary = {}             # name -> AudioStreamPlayer
var _streams: Dictionary = {}
var thunder_between: Callable          # (t0, t1 game seconds, centre, reach m) -> Thunder.strikes; set by terrain_client (the same as the server's)
var game_seconds: Callable              # () -> the game clock's seconds
var _thunder_t: float = NAN             # game second the schedule was last read to
var ground_class: String = "soft"       # what the rain falls on under the player (HUD): stone, mud, litter, snow or soft
var _ground_w: Dictionary = {"stone": 0.0, "mud": 0.0, "litter": 0.0, "snow": 0.0}
var _pending: Array = []                # [seconds left, AudioStreamPlayer3D] thunder waiting for its delay
var _cover_in: float = 0.0
var _tick_acc: float = 0.0
var _cover_target: float = 0.0
var _roof_target: float = 0.0
var forced_roof: bool = false           # --roofed: a roof overhead (headless check)
var _drip_in: float = 1.0
var canopy_drip: float = 0.0            # the crowns' drip strength 0..1 (weather_look, rain_drips.gd), so drips go on after the rain
const DRIP_AFTER_DB := 2.0              # after the rain: fewer, heavier drops (Jamie #675: drops over 1.5 mm are drip)
const DRIP_AFTER_PITCH := 0.9
var _under: float = 1.0                 # 0 underwater, 1 in the air, smoothed


func setup(stage, ambient) -> void:
	_stage = stage
	_ambient = ambient
	_rng.randomize()
	outdoors = OS.get_cmdline_user_args().has("--sound-outdoors")
	SoundStage._make_bus("Weather")

	for arg in OS.get_cmdline_user_args():
		if arg == "--covered":
			forced_cover = true
		elif arg == "--roofed":
			forced_cover = true
			forced_roof = true

		if arg.begins_with("--rain-ground="):
			forced_ground = arg.get_slice("=", 1)

		if arg.begins_with("--weather="):
			forced = true
			set_weather(arg.get_slice("=", 1), 1.0)
			rain = float(KINDS[kind]["rain"]) * intensity
			rain_heard = rain
			wind = float(KINDS[kind]["wind"]) * intensity
			calls = float(KINDS[kind]["calls"])
			ground_wet = 1.0 if float(KINDS[kind]["rain"]) > 0.0 else 0.0
			ground_snow = 1.0 if kind in ["snow", "blizzard"] else 0.0
			frogs = float(KINDS[kind]["frogs"])

	for sound_name in LOOP_DB:
		if not SoundStage.clip_known([RECORDED_DIR, GENERATED_DIR], sound_name):
			continue

		var player: AudioStreamPlayer = AudioStreamPlayer.new()
		player.bus = "Wind" if sound_name.begins_with("wind") else "Weather"   # the storm wind follows the Wind slider, not Nature (Dave 24 Oct)
		player.volume_db = -80.0
		add_child(player)
		SoundStage.stream_later(player, [RECORDED_DIR, GENERATED_DIR], sound_name, _variants.bind(sound_name), true)   # no file read at the join
		_loops[sound_name] = player


# Share of birds and insects still calling: none at all while any rain falls (Dave's bug list 3 Nov, BUG-004), else the
# kind's share eased in by the intensity.
static func calls_for(weather_kind: String, weather_intensity: float) -> float:
	var share: float = float(KINDS.get(weather_kind, KINDS["clear"])["calls"])

	if share <= 0.0:
		return 0.0

	return lerpf(1.0, share, clampf(weather_intensity, 0.0, 1.0))


# The one hook a weather system calls. Unknown kinds are ignored.
func set_weather(new_kind: String, new_intensity: float = 1.0) -> void:
	if not KINDS.has(new_kind):
		return

	kind = new_kind
	intensity = clampf(new_intensity, 0.0, 1.0)
	rain_audible = true   # a kind set by hand (the sound test, --weather=) is heard as it is; apply_state sets it from the world's rain after this


# Plays the world's weather state (src/shared/weather.gd: rain, snow, storm, wind, each 0 to 1).
func apply_state(state: Dictionary) -> void:
	if forced:
		return

	_wind_target = float(state.get("wind", 0.35))
	temp_c = float(state.get("temp_c", temp_c))
	snow_c = float(state.get("snow_c", temp_c))
	var snow: float = float(state.get("snow", 0.0))
	var storm: float = float(state.get("storm", 0.0))
	var rain_level: float = float(state.get("rain", 0.0))
	var gale: float = float(state.get("wind", 0.0))

	if snow > 0.1:
		set_weather("blizzard" if snow > 0.5 and gale > 0.7 else "snow", clampf(snow * 1.5, 0.3, 1.0))
	elif storm > 0.4 and rain_level > 0.3:
		set_weather("storm", clampf(storm, 0.4, 1.0))
	elif rain_level > 0.5:
		set_weather("rain", clampf(rain_level, 0.5, 1.0))
	elif rain_level > 0.08:
		set_weather("drizzle", clampf(rain_level * 2.5, 0.3, 1.0))
	else:
		set_weather("clear", 1.0)

	rain_audible = RainAudio.state_audible(rain_level)   # the kind (birds and frogs stop for any rain) is as it was; the rain layers and drops wait for the sky to show it (BUG-004)


# Looping weather beds that are audible: [[name, volume_db]] (for the "what is that sound" list).
func active_loops() -> Array:
	var list: Array = []

	for sound_name in _loops:
		if _loops[sound_name].playing and not _loops[sound_name].stream_paused and _loops[sound_name].volume_db > -60.0:
			list.append([sound_name, _loops[sound_name].volume_db])

	return list


func voices_playing() -> int:
	var count: int = _pending.size()

	for sound_name in _loops:
		if _loops[sound_name].playing and not _loops[sound_name].stream_paused:
			count += 1

	return count


func update(frame_delta: float, body: CharacterBody3D, underwater: bool) -> void:
	_tick_acc += frame_delta

	if _tick_acc < TICK_SEC:
		return

	var delta: float = _tick_acc
	_tick_acc = 0.0
	var target: Dictionary = KINDS[kind]
	var step: float = FADE_PER_SEC * delta
	world_wind = move_toward(world_wind, maxf(_wind_target, wind) if forced else _wind_target, 0.1 * delta)
	rain = move_toward(rain, float(target["rain"]) * intensity, step)
	rain_heard = move_toward(rain_heard, float(target["rain"]) * intensity if rain_audible else 0.0, step)
	wind = move_toward(wind, float(target["wind"]) * intensity, step)
	hush = move_toward(hush, float(target["hush"]) * intensity, step)
	calls = move_toward(calls, calls_for(kind, intensity), step)
	frogs = move_toward(frogs, lerpf(1.0, float(target["frogs"]), intensity), step)
	_under = move_toward(_under, 0.12 if underwater else 1.0, delta * 3.0)
	_ambient.weather_calls = calls
	_ambient.weather_frogs = frogs
	_cover_in -= delta

	if _cover_in <= 0.0:
		_cover_in = COVER_EVERY_SEC
		_cover_target = 1.0 if forced_cover or _stage.interior.amount > 0.5 else _stage.under_cover(body)
		_roof_target = 1.0 if forced_roof or _roof_over(body.global_position) else 0.0
		ground_class = forced_ground if forced_ground != "" else _stage.rain_ground(body)

	covered = move_toward(covered, _cover_target, delta / 1.5)
	in_rock = float(_stage.cave.rock_enclosure) if _stage.get("cave") != null else 0.0
	roofed = move_toward(roofed, _roof_target, delta / 1.5)
	var cover: float = covered
	var roof: float = minf(roofed, cover)
	var water: float = float(_ambient.weights["water"])

	for key in _ground_w:
		_ground_w[key] = move_toward(_ground_w[key], 1.0 if ground_class == key else 0.0, delta / GROUND_EASE_SEC)

	var layers: Dictionary = RainAudio.layers(rain_heard, cover, roof, water, _ground_w)   # which rain sounds, by the rain the sky shows (BUG-004)

	for loop_name in layers:
		_loop(loop_name, layers[loop_name])

	_loop("wind_storm", clampf(wind - 0.2, 0.0, 1.0) / 0.8)
	_thunder(delta, body.global_position)
	_ground(delta)
	_drips(delta, body, cover)


# Is a roof (a lean-to and the like, Cover roofs) directly over this point? Trees do not count here (leaves, not a roof).
func _roof_over(pos: Vector3) -> bool:
	var flora = _stage._flora

	if flora == null or flora.get("cover") == null or not flora.cover.has_method("roofs_near"):
		return false

	for roof in flora.cover.roofs_near(pos.x, pos.z, 1.0):
		if pos.y < float(roof[6]) or pos.y > float(roof[7]):
			continue

		var dx: float = pos.x - float(roof[1])
		var dz: float = pos.z - float(roof[2])

		if int(roof[0]) == 1:
			if dx * dx + dz * dz <= float(roof[3]) * float(roof[3]):
				return true
		else:
			var c: float = cos(float(roof[5]))
			var sn: float = sin(float(roof[5]))

			if absf(dx * c - dz * sn) <= float(roof[3]) and absf(dx * sn + dz * c) <= float(roof[4]):   # turned as Cover._roof_covers
				return true

	return false


# The ground soaks and dries, snow settles and melts (slowly; a test kind forces temperature to cold).
func _ground(delta: float) -> void:
	if covered > 0.5 or in_rock >= IN_ROCK_DRY:
		ground_wet = move_toward(ground_wet, 0.0, delta / DRY_UNDER_SEC)         # the canopy, or a cave's rock overhead, keeps the ground dry (no mud steps in a cave in the rain)
	elif rain >= 0.25:
		ground_wet = move_toward(ground_wet, minf(rain * 1.5, 1.0), delta / WET_RISE_SEC)
	else:
		ground_wet = move_toward(ground_wet, 0.0, delta / WET_DRY_SEC)

	if kind == "snow" or kind == "blizzard":
		ground_snow = move_toward(ground_snow, 1.0, delta / SNOW_RISE_SEC)
	else:
		ground_snow = move_toward(ground_snow, 0.0, delta / snow_melt_sec(snow_c))

	# ice_cover is set by the client from Ice.cover (src/shared/ice.gd), the same number the walkable ice uses.
	var falling: float = 0.2 if kind == "snow" or kind == "blizzard" else 0.0

	if outdoors:          # sound_outdoors_design.md 3.5: fresh snow hushes for about two game days, not for as long as it lies
		snow_fresh = OutdoorAir.snow_fresh_step(snow_fresh, delta * GameClock.RATIO / 3600.0, falling > 0.0, temp_c, rain >= 0.1)
		snow_hush = move_toward(snow_hush, minf(0.8 * ground_snow * snow_fresh + falling, 1.0), delta / HUSH_EASE_SEC)
		return

	snow_hush = move_toward(snow_hush, minf(0.8 * ground_snow + falling, 1.0), delta / HUSH_EASE_SEC)


# Seconds for lying snow to go at this snow air (C): SNOW_STAY_SEC up to MELT_C, then faster to SNOW_MELT_SEC at SNOW_MELT_FAST_C.
# Before 16 Dec 2026 it read the plain air, which on the start coast is about 5 C over the snow air, so new snow was gone in 2 minutes.
static func snow_melt_sec(air_c: float) -> float:
	return lerpf(SNOW_STAY_SEC, SNOW_MELT_SEC, smoothstep(MELT_C, SNOW_MELT_FAST_C, air_c))


# Snow lies underfoot for the steps (sound_stage.step_ground): the ground's snow memory has reached `cover_from`, and, for the listener's
# own feet, the player is not inside a cave's rock, where no snow lies whatever falls outside. Another player's step (`own_feet` false)
# reads the snow outside: whether they are in a cave is not known here.
func snow_underfoot(cover_from: float, own_feet: bool = true) -> bool:
	return ground_snow >= cover_from and (not own_feet or in_rock < IN_ROCK_DRY)


# Under trees in rain: now and then a drop falls from a leaf nearby.
func _drips(delta: float, body: CharacterBody3D, cover: float) -> void:
	var after: bool = rain < 0.15 and canopy_drip > 0.05

	if (rain < 0.15 and not after) or cover < 0.5 or not _stage.has_room():
		return

	_drip_in -= delta * _ambient.time_scale

	if _drip_in > 0.0:
		return

	_drip_in = lerpf(DRIP_EVERY[1], DRIP_EVERY[0], clampf(maxf(rain, 0.8 * canopy_drip), 0.0, 1.0)) * _rng.randf_range(0.6, 1.4) / maxf(cover, 0.3)
	var list: Array = _variants("rain_drip")

	if list.is_empty():
		return

	var player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	player.stream = list[_rng.randi_range(0, list.size() - 1)]
	player.bus = "Weather"
	player.volume_db = DRIP_DB + _rng.randf_range(-4.0, 2.0) + linear_to_db(clampf(cover, 0.3, 1.0)) + (DRIP_AFTER_DB if after else 0.0)
	player.pitch_scale = _rng.randf_range(0.85, 1.2) * (DRIP_AFTER_PITCH if after else 1.0)
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.unit_size = 3.0
	player.max_distance = 20.0
	add_child(player)
	player.add_to_group("world_sounds")
	var angle: float = _rng.randf() * TAU
	player.global_position = body.global_position + Vector3(cos(angle), _rng.randf_range(-0.8, 1.5), sin(angle)) * _rng.randf_range(1.5, 7.0)
	player.finished.connect(player.queue_free)
	player.play()
	drips_played += 1


func _loop(sound_name: String, level: float) -> void:
	if not _loops.has(sound_name):
		return

	var player: AudioStreamPlayer = _loops[sound_name]

	if player.stream == null:
		return                                   # its clip is still loading (SoundStage.stream_later)

	level *= _under

	if level < 0.005:
		if player.playing:
			player.stream_paused = true

		player.volume_db = -80.0
		return

	player.stream_paused = false

	if not player.playing:
		player.play(_rng.randf() * 10.0)

	player.volume_db = float(LOOP_DB[sound_name]) + linear_to_db(level)


# Thunder in a storm: the shared strikes (src/shared/thunder.gd) near the player, each heard after the light.
func _thunder(delta: float, at: Vector3) -> void:
	for n in range(_pending.size() - 1, -1, -1):
		_pending[n][0] -= delta

		if _pending[n][0] <= 0.0:
			var voice: AudioStreamPlayer3D = _pending[n][1]

			# A real delay is up to 45 s: the player may have moved, so the roll still comes from the strike's side.
			var camera: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null

			if camera != null:
				voice.global_position = camera.global_position + (_pending[n][2] as Vector3)

			voice.play()
			_pending.remove_at(n)

	for due in due_strikes(at):
		strike(float(due[0]), float(due[1]))


# The shared strikes that fell since the last read and are heard at `at`, as [distance m, angle] (the angle from +x toward +z, as strike()
# takes it). The first read, or a jump either way over THUNDER_CATCH_UP_S, only starts the schedule. A clock that stood still or stepped
# back a little (a resync with the server) waits until it passes the last read again, so no strike is played twice.
func due_strikes(at: Vector3) -> Array:
	var due: Array = []

	if not thunder_between.is_valid() or not game_seconds.is_valid():
		return due

	var now_g: float = float(game_seconds.call())

	if is_nan(_thunder_t) or absf(now_g - _thunder_t) > THUNDER_CATCH_UP_S:
		_thunder_t = now_g
		return due

	if now_g <= _thunder_t:
		return due

	for found in thunder_between.call(_thunder_t, now_g, at, THUNDER_REAL_MAX_M):
		var point: Vector3 = found[0]
		var offset: Vector2 = Vector2(point.x - at.x, point.z - at.z)

		if heard(offset.length(), point, float(found[1])):
			due.append([maxf(offset.length(), 1.0), fposmod(atan2(offset.y, offset.x), TAU)])

	_thunder_t = now_g
	return due


# Whether a shared strike `distance_m` away is played: always within THUNDER_HEARD_ALL_M, past it a fixed share picked by a hash of the
# strike (its place and moment), so the same strikes are kept on every client. Static, checked on its own.
static func heard(distance_m: float, point: Vector3, at_s: float) -> bool:
	if distance_m <= THUNDER_HEARD_ALL_M:
		return true

	if distance_m > THUNDER_REAL_MAX_M:
		return false

	var pick: float = float(hash([roundi(point.x), roundi(point.z), roundi(at_s * 10.0)]) & 0xFFFF) / 65535.0
	return pick < THUNDER_FAR_KEEP


# The weather the shared schedule is read with: the world's, or, while the sounds are forced (--weather=KIND, the Esc "Sound test weather"),
# the kind playing now, so a forced storm still thunders (those strikes are this client's own; the server's birds follow the world's).
func thunder_state(world_state: Dictionary, test_weather: bool) -> Dictionary:
	if not forced and not test_weather:
		return world_state

	return {"storm": float(KINDS[kind]["thunder"]) * intensity, "rain": float(KINDS[kind]["rain"]) * intensity}


# One lightning strike `distance_m` away (in a random direction unless `angle` is given):
# emits `lightning` now and plays the thunder after the sound has travelled. Near strikes crack,
# far ones grumble. Returns false when no thunder sound exists.
func strike(distance_m: float, angle: float = -1.0) -> bool:
	var sound_name: String = "thunder_near" if distance_m < THUNDER_NEAR_M else ("thunder_far" if distance_m > THUNDER_FAR_M else "thunder")
	var list: Array = _variants(sound_name)

	if list.is_empty():
		list = _variants("thunder")

	if list.is_empty():
		return false

	# Directional: the thunder comes from the strike's side, panned only (its level and dulling already follow the distance, volume_db and the
	# band bus). A strike close overhead sounds from above, centred. Far thunder is darker still: the distance filter falls from 8 kHz to 2.5 kHz.
	var voice: AudioStreamPlayer3D = Sound3D.make(self, _thunder_bus(distance_m), 100.0, 0.0, lerpf(8000.0, 2500.0, clampf(distance_m / 400.0, 0.0, 1.0)), false, false)
	voice.stream = list[_rng.randi_range(0, list.size() - 1)]
	voice.volume_db = thunder_real_db(distance_m, wind) + _rng.randf_range(-2.0, 1.0)
	voice.pitch_scale = _rng.randf_range(0.9, 1.1)
	voice.finished.connect(voice.queue_free)

	if angle < 0.0:
		angle = _rng.randf() * TAU

	var camera: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
	var listener: Vector3 = camera.global_position if camera != null else Vector3.ZERO
	var offset: Vector3 = Vector3(cos(angle), 0.0, sin(angle)) * 100.0 if distance_m >= THUNDER_NEAR_M else Vector3(0.0, 60.0, 0.0)
	voice.global_position = listener + offset
	lightning.emit(Vector3(cos(angle) * distance_m, 0.0, sin(angle) * distance_m), distance_m)
	_pending.append([thunder_delay(distance_m), voice, offset])
	thunders_played += 1
	last_thunder = "%s %.0f m, %s, heard in %.1f s" % [sound_name, distance_m, voice.bus, thunder_delay(distance_m)]
	FreezeWatchScript.printer.line("sound rumble: thunder " + str(last_thunder))   # far thunder grumbles like a rumble (Dave 2 Nov 2026: cave-in rumbles nowhere near a cave)
	return true


# Seconds between the flash and the thunder for a strike this far away: the full travel time (3 s a km).
func thunder_delay(distance_m: float) -> float:
	return distance_m / SPEED_OF_SOUND


# The roll's level in dB. Up to 5 km today's ramp (a crack close by, then 1 dB lost per 400 m); past it spreading
# (6 dB a doubling) and a little air loss, so a 15 km roll is a faint grumble; past 10 km the wind drowns it.
static func thunder_real_db(distance_m: float, wind_level: float) -> float:
	var db: float = THUNDER_DB - minf(distance_m, THUNDER_QUIET_FROM_M) / 400.0 + (3.0 if distance_m < THUNDER_NEAR_M else 0.0)

	if distance_m > THUNDER_QUIET_FROM_M:
		db -= 20.0 * log(distance_m / THUNDER_QUIET_FROM_M) / log(10.0) + THUNDER_AIR_DB_PER_KM * (distance_m - THUNDER_QUIET_FROM_M) / 1000.0

	if distance_m > THUNDER_WIND_LOST_FROM_M:
		db -= THUNDER_WIND_LOST_DB * clampf(wind_level, 0.0, 1.0) * clampf((distance_m - THUNDER_WIND_LOST_FROM_M) / 2000.0, 0.0, 1.0)

	return db


# The bus a strike this far away plays on: the farther, and the more forest, roof or cave around, the darker the band.
func _thunder_bus(distance_m: float) -> String:
	var forest: float = float(_ambient.weights["forest"]) if _ambient != null else 0.0
	var enclosure: float = float(_stage.cave.enclosure) if _stage != null and _stage.get("cave") != null else 0.0
	var effective: float = distance_m * AirBands.stretch(distance_m, forest, false, roofed, enclosure)
	return AirBands.bus_for("thunder", AirBands.band_for("thunder", effective, 0))


func _variants(sound_name: String) -> Array:
	if _streams.has(sound_name):
		return _streams[sound_name]

	var list: Array = SoundStage._find(RECORDED_DIR, sound_name)

	if list.is_empty():
		list = SoundStage._find(GENERATED_DIR, sound_name)

	_streams[sound_name] = list
	return list


func _exit_tree() -> void:
	for sound_name in _loops:
		_loops[sound_name].stop()
		_loops[sound_name].stream = null

	_streams.clear()
