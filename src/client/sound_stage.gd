extends Node

const SettingsRead := preload("res://src/client/settings_read.gd")

# The first sound stage (client only; DESIGN_IDEAS Section 6.17, budget in
# ARCHITECTURE_BUDGET Section 9). Three things for now:
#
# - Wind: two looping layers, a broad low body and an airy top that whistles
#   in the gusts. Gust strength drifts slowly; the wind is louder up high,
#   softer among trees, rushes past while flying, and the grass sways with
#   the same gusts. Under water everything is muffled.
# - Footsteps: fired by the walking bob at each footfall (terrain_client.gd),
#   chosen by what is under the feet (the voxel's soil or rock, water depth),
#   heavier and louder when jogging or running, and a landing after a fall.
# - Grass: a soft swish against the boots with each step through grass,
#   louder in the tall patches and at speed.
#
# The sounds are made by assets/audio/make_sounds.py. Real recordings can
# replace them under the same names (name_N.ogg; every variant found is used).

const Layout := preload("res://src/worldgen/runtime/terrain_layout.gd")
const RainAudio := preload("res://src/shared/rain_audio.gd")
const AmbientScript := preload("res://src/client/ambient_life.gd")
const WeatherScript := preload("res://src/client/weather_sounds.gd")
const DigScript := preload("res://src/client/dig_sounds.gd")
const CaveScript := preload("res://src/client/cave_sounds.gd")
const SplashScript := preload("res://src/client/rain_splashes.gd")
const IceScript := preload("res://src/client/ice_sounds.gd")
const IceFeelScript := preload("res://src/client/ice_feel.gd")   # docs/design/ice_walk_feel.md
const CaveWaterScript := preload("res://src/client/cave_water_sounds.gd")
const WindHoleScript := preload("res://src/client/wind_structures.gd")
const HitScript := preload("res://src/client/hit_sounds.gd")
const TownScript := preload("res://src/client/town_sounds.gd")
const SwimScript := preload("res://src/client/swim_sounds.gd")
const UiScript := preload("res://src/client/ui_sounds.gd")
const EmitterScript := preload("res://src/client/emitters.gd")
const CreatureScript := preload("res://src/client/creature_sounds.gd")
const GearScript := preload("res://src/client/gear_sounds.gd")
const InsectScript := preload("res://src/client/insect_bed.gd")
const StepFxScript := preload("res://src/client/step_fx.gd")
const WetSoundsScript := preload("res://src/client/wet_sounds.gd")
const LandingScript := preload("res://src/client/landing_sounds.gd")
const StanceScript := preload("res://src/client/stance_sounds.gd")
const InteriorScript := preload("res://src/client/interior_sounds.gd")
const SlotSoundsScript := preload("res://src/client/slot_sounds.gd")
const AmbienceSlotsScript := preload("res://src/client/ambience_slots.gd")
const SpearScript := preload("res://src/client/spear_sounds.gd")
const PlacedScript := preload("res://src/client/placed_sounds.gd")
const TreeWindScript := preload("res://src/client/tree_wind.gd")
const HarvestFxScript := preload("res://src/client/harvest_sounds.gd")
const WorkshopScript := preload("res://src/client/workshop_sounds.gd")
const FlameScript := preload("res://src/client/flame_sounds.gd")
const BreathScript := preload("res://src/client/breath_sounds.gd")
const TreeScript := preload("res://src/client/tree_sounds.gd")
const FireScript := preload("res://src/client/fire_sounds.gd")
const ItemScript := preload("res://src/client/item_sounds.gd")
const InnerVoiceScript := preload("res://src/client/inner_voice_sounds.gd")
const AirBands := preload("res://src/client/air_bands.gd")
const OcclusionScript := preload("res://src/client/sound_occlusion.gd")
const Sound3D := preload("res://src/client/sound_3d.gd")
const WaterSoundsScript := preload("res://src/client/water_sounds.gd")
const AUDIO_DIR := "res://assets/audio/"
const FLOORS_DIR := "res://assets/audio/floors/"   # generated built-floor steps (make_floors.py)
const RECORDED_DIR := "res://assets/audio/recorded/"
# Audio budget per quality tier Low, Mid, High (ARCHITECTURE_BUDGET.md section 9).
const WaterVolume := preload("res://src/shared/water_volume.gd")
const CoverScript := preload("res://src/shared/cover.gd")
const Probe := preload("res://src/debug/frame_probe.gd")   # "sound setup: <part>" splits of the join step (Steve, 4 Nov 2026: 0.87 s on Dave's PC)
const Presets := preload("res://src/client/sound_presets.gd")   # the per-tier mixer limits (voices, memory, layers)
const FreezeWatchScript := preload("res://src/debug/freeze_watch.gd")
const VOICES := 6                       # footstep and swish players, reused in turn
# Other players' footsteps (step_at): heard where the foot lands, as loud at OTHER_STEP_UNIT_M as the own step is at the own ears, falling
# 6 dB per doubling past it (a walk on grass is lost by about 15 m, a run on gravel carries to 30 m or more), none past OTHER_STEP_REACH_M.
const OTHER_STEP_UNIT_M := 2.0
const OTHER_STEP_REACH_M := 45.0
const OTHER_STEP_VOICES := 6           # other players' steps sounding at once (judged: three players running close by)
# Other players' blows, picks and craft work (other_action, protocol 156): cue numbers as server_action_cues.gd sends them.
const CUE_BLOW := 1
const CUE_PICK := 2
const CUE_CRAFT := 3
const CUE_STORE := 4                    # server_action_cues.gd: detail = op (0 open, 1 close, 2 put, 3 take) + 4 for a chest's lid
const CUE_HURT := 5                     # detail = the health lost: the gasp at the head
const CUE_DRINK := 6                    # a mouthful of water at the mouth
const CUE_PICKUP := 7                   # detail = the item number (terrain_client passes its id): picked up off the ground where it lay
const CUE_KNOCK := 8                    # to the struck player alone (server_action_cues.gd): detail = KNOCK_SCALE * push cm + knockdown ms, at = the attacker
const KNOCK_SCALE := 10000
const CUE_PARRY := 9                    # to the parrying player alone (server_action_cues.gd): at = the attacker
const KNIFE_CUT_STRENGTH := 0.35       # a knife cut on a carcass: the flesh hit clip, soft (held_item.gd plays the own; other_action material 5)
const OTHER_WORK_UNIT_M := 1.5         # craft work is as loud at 1.5 m as the own is at the own ears (item_sounds WORK_DB, flat)
const OTHER_WORK_REACH_M := 25.0
const OTHER_WORK_DB := -18.0
const FEET_M := 0.9                     # player origin to the soles (capsule half height)

# Soil ids (data/tables/soils.json) to footstep surfaces. Rock (MATERIAL_ROCK
# and above) is stone; water deeper than WATER_STEP_M splashes, a thinner
# film at the waterline sounds damp (mud).
const SOIL_SURFACE := {
	0: "stone", 1: "sand", 2: "gravel", 3: "dirt", 4: "dirt", 5: "dirt", 6: "mud", 7: "dirt",
	8: "leaves", 9: "gravel", 10: "dirt", 11: "snow", 12: "stone", 13: "sand", 14: "sand", 15: "sand",
	16: "mud", 29: "mud", 30: "mud", 31: "mud",   # 29 to 31 the fen, bog and swamp looks (terrain_layout.gd MATERIAL_FEN ...): they squelch
}
const SURFACE_DB := {
	"grass": -15.0, "dirt": -10.0, "sand": -11.0, "gravel": -9.0, "stone": -8.0,
	"leaves": -6.0, "mud": -16.0, "snow": -11.0, "ice": -9.0, "water": -16.0,
	"grass_tall": -14.0, "bushes": -13.0,
}
# Exposed rock under the soles (rock id = material - MATERIAL_ROCK; data/tables/rocks.json):
# [surface, dB, pitch]. Soft rock scuffs like loose ground, dense hard rock rings a little.
const ROCK_STEP := {
	1: ["gravel", -2.0, 0.95], 2: ["gravel", -1.0, 1.0], 3: ["stone", -1.0, 1.0], 4: ["stone", -4.0, 0.88],
	5: ["stone", 1.0, 1.03], 6: ["stone", 0.0, 1.05], 7: ["stone", 1.0, 1.02], 8: ["gravel", -3.0, 0.98],
	9: ["stone", 1.0, 1.05], 10: ["sand", -4.0, 0.95], 11: ["gravel", -3.0, 0.92],
}
# Ore showing in that rock (data/tables/resources.json ids): metals and gems ring, coal is dull,
# salt crunches, clay is sticky.
const ORE_STEP := {1: ["stone", -3.0, 0.9], 10: ["sand", 0.0, 1.05], 12: ["mud", 0.0, 1.0], 29: ["mud", -2.0, 0.9]}
const ORE_METAL := [2, 3, 4, 5, 6, 7, 8, 9, 15, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27]
# Soils with their own character: [dB, pitch] on top of their surface (data/tables/soils.json).
const SOIL_TUNE := {3: [-1.0, 0.95], 4: [0.0, 0.97], 12: [2.0, 1.1], 13: [0.0, 1.06], 14: [-3.0, 0.9], 29: [0.0, 0.94], 30: [1.0, 0.9], 31: [1.0, 0.88]}   # bog and swamp a deeper, wetter squelch
const POOL_PACE := 0.85                 # share of the pace left wading a wetland's ankle-deep pool (Dave 21 Nov 2026: "slow you a little"; provisional)
const RAIN_SOAK := 0.5                  # ground wetness from which loose dirt and leaves turn to wet mud steps
const SNOW_COVER := 0.35                # snow on the ground from which steps crunch
const PUDDLE_WET := 0.6                 # ground wetness from which steps on firm ground splash
const SNOW_SURFACES := ["grass", "grass_tall", "dirt", "leaves", "sand", "gravel", "bushes", "mud", "path"]
# Built floors (hooks for the building system): plank, slab (stone slabs), carpet, thatch, path (a gravel path).
const FLOOR_SURFACES := {"plank": -9.0, "slab": -8.0, "carpet": -13.0, "thatch": -11.0, "path": -9.0}
const PUDDLE_SURFACES := ["grass", "grass_tall", "stone", "gravel", "sand", "bushes", "path", "slab"]
const PUDDLE_DB := -4.0                # the puddle splash, under the footstep it joins (Dave 3 Dec 2026: water and mud steps "sounds like an airgun")
# Esc > Settings mixer groups: name -> the buses it sets. Shares step through VOLUME_STEPS.
const MIX_GROUPS := {"wind": ["Wind"], "surf": ["Surf"], "nature": ["Nature", "Weather"], "steps": ["Foley"]}
const SETTINGS_PATH := "user://sound_settings.cfg"
const EXPOSURE_RING_M := 70.0           # ground is read on this ring around the player
const EXPOSURE_FULL_M := 40.0           # this far above or below the ring's average is a full ridge or valley
const EXPOSURE_GAIN := 0.45             # ridge wind is this much stronger (valley this much weaker)
const EXPOSURE_EVERY_FRAMES := 10       # one ring point per this many frames
const GRASS_MIN := 0.35                 # grass thickness from which a step sounds like grass
const WATER_STEP_M := 0.12              # water above the soles that turns steps into splashes
const DAMP_M := 0.03                    # shallower film at the waterline: a damp, muddy step
const SWIM_M := 1.3                     # deeper than this: no footsteps
# Walk quiet, jog a little louder, run loud (owner 2026-10-19: build 47's run
# level was a bit too loud for running).
const GAIT_DB := [-25.0, -19.0, -13.0]   # walk, jog, run (owner 2026-10-20: a little quieter again, 3 dB down)
const GAIT_PITCH := [1.0, 1.03, 1.06]
# Step loudness can be tweaked without code: data/sound/step_levels.json overrides SURFACE_DB, FLOOR_SURFACES values,
# GAIT_DB, GAIT_PITCH and PUDDLE_DB at start (job 76). The constants stay as the built-in fallback.
const STEP_LEVELS_PATH := "res://data/sound/step_levels.json"
var surface_db: Dictionary = SURFACE_DB.duplicate()
var floor_db: Dictionary = FLOOR_SURFACES.duplicate()
var gait_db: Array = GAIT_DB.duplicate()
var gait_pitch: Array = GAIT_PITCH.duplicate()
var surface_gait_db: Dictionary = {}     # surface -> [walk, jog, run] extra dB
var puddle_db: float = PUDDLE_DB
var puddles                             # Puddles (puddles.gd), set by the client: where the feet splash; null keeps the old chance
var step_levels_source: String = "built-in"
const VOLUME_STEPS := [1.0, 0.75, 0.5, 0.25, 0.0]
# Dave 24 Oct: with Nature at 0 and Wind at the top he heard no wind at all (the two base loops sit at about -49 to -35 dB).
# The Wind slider alone must give audible wind, so the two loops are lifted this much; retune here if it is too much.
const WIND_LIFT_DB := 8.0
# Owner (2026-10-20, a slight pause about once a second while moving): the shelter count
# was a sphere query of up to 64 trunks every second (3 to 10 ms a call). The wind shelter
# moves slowly, so it is asked for less often and stops counting at 16 trunks (14 is full shelter).
const SHELTER_MSEC := 2500
const SHELTER_HITS := 16

var steps_played: Dictionary = {}       # surface -> count (for the headless walk check)
var others_steps: int = 0               # other players' footsteps played (step_at)
var others_actions: int = 0             # other players' blows, picks and craft work played (other_action)
var _other_step_voices: Array = []      # their voices still sounding (other_step_room)
var swishes_played: int = 0
var puddles_played: int = 0
var surface: String = ""                # what the feet were last on
var _stable: String = ""                # the surface being sounded (changes only after two steps)
var _pending: String = ""
var floor_surface: String = ""          # a built floor under the feet (set_floor), "" for natural ground
var floor_under: Callable               # optional: (feet Vector3) -> floor surface name or "" (the building system sets it)
var last_step: String = ""              # for the HUD: ground, soil id, water depth, file played
# Dave 2 Nov 2026: at a campfire in the forest on a clear night the surf or the wind was louder than anything near. The wind is damped under a canopy
# (a share of the trunk shelter) and both the wind and the surf drop while a lit fire is close, so the crackle stays on top.
const ROOF_WIND_CUT_DB := 4.0          # the wind loops are this much quieter under a roof (a lean-to: dulled, not a room; weather.roofed eases it in)
const CANOPY_WIND_CUT_DB := 14.0        # wind loops lose this much at full shelter (14 or more trunks within 18 m)
const FIRE_DUCK_DB := -9.0              # wind and surf lose this much right at a lit fire
const FIRE_DUCK_NEAR_M := 6.0           # full duck inside this distance, none from FIRE_DUCK_FAR_M
const FIRE_DUCK_FAR_M := 25.0
var fire_duck_db: float = 0.0           # 0 or less: how far the wind and the surf are pulled down by a lit fire near the player (eased)
var canopy_wind_db: float = 0.0         # 0 or less: the wind loops' canopy cut now
var wind_strength: float = 0.0          # the wind loudness measure now (HUD)
var exposure: float = 0.0               # -1 valley floor .. +1 ridge or hilltop (height against the ground around)
var gust: float = 0.0                   # 0 calm .. 1 strongest gust
var volume_index: int = 0
var levels: Dictionary = {"master": 1.0, "effects": 1.0, "ambient": 1.0, "interface": 1.0, "music": 1.0, "voice": 1.0}   # Esc > Settings sliders, 0 to 1 (music: the menu song, title_music.gd; voice: the inner voice)
# The inner voice's bus at full slider: half (-6 dB). At 0 dB it came in loud over the world (Dave 5 Dec 2026: "a loud voice just started saying random stuff").
const INNER_SHARE := 0.5
var mix_level: Dictionary = {"wind": 1.0, "surf": 1.0, "nature": 1.0, "steps": 1.0}   # per group, 0 to 1 (Esc > Settings > Sound sliders)
var tier: int = 2                       # quality index (0 Low); set_quality()
var voice_cap: int = 96                 # preset["voices"]
var preset: Dictionary = Presets.row(2) # this tier's mixer row (sound_presets.gd); layers read their limits here
var shed_count: int = 0                 # sounds cut to stay inside the voice cap (farthest and quietest first)
var voices_peak: int = 0                # most sounds playing together so far (HUD)
var _voice_count: int = 0               # sounds playing at the last count
var _count_left: float = 0.0
static var loaded_bytes: int = 0        # sound files read from disk so far (each counted once)
static var _loaded_paths: Dictionary = {}
static var memory_cap_bytes: int = 600 * 1048576
static var refused_loads: int = 0

var _terrain: VoxelLodTerrain
var _flora
var _grass
var _tool: VoxelTool
var _height_tool: VoxelTool             # ray tool for the ground height ring (exposure)
var _ring_frames: int = 0
var _ring_at: int = 0
var _ring_heights: Dictionary = {}      # ring point -> ground height there
var _streams: Dictionary = {}           # sound name -> Array of AudioStream variants
var _last_variant: Dictionary = {}
var _recorded: Dictionary = {}          # sound names that come from assets/audio/recorded/
var _voices: Array = []
var _next_voice: int = 0
var _wind_low: AudioStreamPlayer
var _wind_gust: AudioStreamPlayer
var _wind_filter: AudioEffectLowPassFilter
var _muffle: AudioEffectLowPassFilter
var _gust_noise := FastNoiseLite.new()
var _time: float = 0.0
var _shelter: float = 0.0               # 0 open .. 1 deep in the trees
var _shelter_target: float = 0.0
var _shelter_msec: int = 0
var _air_time: float = 0.0
var _air_top: float = 0.0              # highest point of the current fall (landing_sounds.gd)
var _rng := RandomNumberGenerator.new()
var ambient                             # AmbientLife: birds, crickets, frogs by zone
var water                               # WaterSounds: brooks, rivers, pond shores, waterfalls
var weather                             # WeatherSounds: rain, gale, thunder, snow hush (set_weather)
var occlusion                           # SoundOcclusion: hills and forest muffle distant sounds
var hits                                # HitSounds: axe, pick, hammer, shovel on wood, stone, soil (hit, hit_ground)
var flame                               # FlameSounds: the torch or lantern in the hand (set_held)
var breath                              # BreathSounds: the heartbeat (always heard, the Daggorath pulse loaded at setup), exertion and the faint (set_exertion, stand-in follows the body)
var trees                               # TreeSounds: felling (watch the world rows, fall(), chips())
var fire                                # FireSounds: campfire loops by size, lit, put out, rain sizzle (set_fires)
var under_land: Callable = Callable()    # terrain_client sets this: true under the island, where below 0 m is no sea (unset: all below 0 m is sea)
var ground_below: Callable = Callable()   # terrain_client sets this: ground height under a point (NAN when not loaded)
var itemfx                              # ItemSounds: inventory cues (watch(items) every frame)
var inner                               # InnerVoiceSounds: the character's thoughts in the headset (speak(line_id, kind))
var workshop                            # WorkshopSounds: chopping block, plank drop and saw mill loops (hooks until workshops exist)
var harvestfx                           # HarvestSounds: plant picks (twist, pull, pluck, snap, snip) and the plant rustling; harvest.gd calls pick(row, at)
var treewind                            # TreeWind: pine hiss, leaf rustle, dry autumn leaves, bare winter branches by the trees near the player
var placed                              # PlacedSounds: lean-to and chest place/pick up, container, tool break and repair (hooks, watch_world)
var spear                               # SpearSounds: jab, throw, flight, hits on wood, stone, soil, flesh
var interior                            # InteriorSounds: inside a building, doors, chests, furniture (set_inside, object)
var stance                              # StanceSounds: crouch, sit, lie, rise and settle cloth sounds (set_stance); crouching softens steps
var gear                                # GearSounds: armour and clothing layers on the footsteps (set_worn, step_at)
var insects                             # InsectBed: summer insect chirring over meadows and water edges
var stepfx                              # StepFx: wet-shoe squelch and cloth rustle under footsteps
var slots                               # SlotSounds: Kathleen's batch 1 slots by name (doors by material, ladder, table, creature steps, water wheel; data/sound/batch1_slots.json)
var ambience                            # AmbienceSlots: Kathleen's batch 2 beds and one-shots by tags (data/sound/batch2_slots.json)
var wet                                 # WetSounds: drips and a trickle in a tunnel under water; the client feeds it the rock gap (drip_view.gap_m)
var landing                             # LandingSounds: thud and hard landing by fall height; signal hurt is the fall damage hook
var emitters                            # Emitters: sounds for server-owned entities (emit, sync); sound/EMITTER_API.md
var creatures                           # CreatureSounds: deer, rabbit, fox, wolf, bear calls (call_at, call_in_zone; wild = natural far calls)
var ui                                  # UiSounds: menu click, toggle and quality cues (play(name))
var swim                                # SwimSounds: splash, strokes, diving, the hum under water (driven by the body)
var ice_break_event: String = ""      # "", "skim", "film" or "plunge" for the last footstep (terrain_client reads it)
var pool_pace: float = 1.0             # share of the pace left: POOL_PACE while the last step landed in a wetland pool (terrain_client reads it)
var _wading_ice: bool = false          # the last water step was through skim or film (the next film step is no plunge)
var town                                # TownSounds: fire, hammering, crowd, bell hooks (set_sources, ring_bell)
var cavewater                          # CaveWaterSounds: the water inside spring caves (stream along the passage, spring pool, more springs = more water)
var windhole                           # WindStructures: whistle through a lean-to gap, moan at a cave mouth
var ice                                # IceSounds: frozen ponds (steps, cracks, groans)
var splashes                           # RainSplashes: single rain drops near the player, by ground
var cave                                # CaveSounds: reverb, muffling and drips under rock
var dig                                 # DigSounds: the sound of what is dug (dug(center, radius, listener))
var _sphere: PhysicsShapeQueryParameters3D


func setup(terrain: VoxelLodTerrain, flora, grass) -> void:
	_load_step_levels()
	_terrain = terrain
	_flora = flora
	_grass = grass
	_tool = terrain.get_voxel_tool()
	_height_tool = terrain.get_voxel_tool()
	_height_tool.channel = VoxelBuffer.CHANNEL_SDF
	_rng.randomize()
	_gust_noise.seed = 9
	_gust_noise.frequency = 0.02
	_gust_noise.fractal_octaves = 2
	_make_bus("Surf")                      # the sea surf bed has its own bus and slider (Dave 2 Nov 2026)
	var t_prewarm: int = Probe.start()
	prewarm()                              # Dave 3 Nov 2026: sound is always async; every clip starts loading on worker threads now
	Probe.stop("sound setup: prewarm", t_prewarm)
	var wind_bus: int = _make_bus("Wind")
	_wind_filter = AudioEffectLowPassFilter.new()
	_wind_filter.cutoff_hz = 4000.0
	AudioServer.add_bus_effect(wind_bus, _wind_filter)
	_make_bus("Foley")
	_make_bus("Nature")
	_make_bus("Weather")
	_muffle = AudioEffectLowPassFilter.new()
	_muffle.cutoff_hz = 20000.0
	AudioServer.add_bus_effect(0, _muffle)

	var t_wind: int = Probe.start()
	_wind_low = _player("Wind", "wind_low")
	_wind_gust = _player("Wind", "wind_gust")
	Probe.stop("sound setup: wind", t_wind)

	for player in [_wind_low, _wind_gust]:
		if player.stream is AudioStreamOggVorbis:
			player.stream.loop = true

	for n in range(VOICES):
		var voice: AudioStreamPlayer = AudioStreamPlayer.new()
		voice.bus = "Foley"
		add_child(voice)
		_voices.append(voice)

	ambient = AmbientScript.new()
	ambient.name = "Ambient"
	add_child(ambient)
	var t_ambient: int = Probe.start()
	ambient.setup(self, _terrain, _flora, _grass)
	Probe.stop("sound setup: ambient", t_ambient)
	water = WaterSoundsScript.new()
	water.name = "Water"
	add_child(water)
	var t_water: int = Probe.start()
	water.setup(_flora, _terrain)
	Probe.stop("sound setup: water", t_water)
	weather = WeatherScript.new()
	weather.name = "Weather"
	add_child(weather)
	var t_weather: int = Probe.start()
	weather.setup(self, ambient)
	Probe.stop("sound setup: weather", t_weather)
	dig = DigScript.new()
	dig.name = "Dig"
	add_child(dig)
	var t_dig: int = Probe.start()
	dig.setup(self)
	Probe.stop("sound setup: dig", t_dig)
	town = TownScript.new()
	town.name = "Town"
	add_child(town)
	var t_town: int = Probe.start()
	town.setup(self)
	Probe.stop("sound setup: town", t_town)
	flame = FlameScript.new()
	flame.name = "Flame"
	add_child(flame)
	var t_flame: int = Probe.start()
	flame.setup(self)
	Probe.stop("sound setup: flame", t_flame)
	breath = BreathScript.new()
	breath.name = "Breath"
	add_child(breath)
	var t_breath: int = Probe.start()
	breath.setup(self)
	Probe.stop("sound setup: breath", t_breath)
	trees = TreeScript.new()
	trees.name = "Trees"
	add_child(trees)
	var t_trees: int = Probe.start()
	trees.setup(self)
	Probe.stop("sound setup: trees", t_trees)
	fire = FireScript.new()
	fire.name = "Fire"
	add_child(fire)
	var t_fire: int = Probe.start()
	fire.setup(self)
	Probe.stop("sound setup: fire", t_fire)
	itemfx = ItemScript.new()
	itemfx.name = "ItemFx"
	add_child(itemfx)
	var t_itemfx: int = Probe.start()
	itemfx.setup(self)
	Probe.stop("sound setup: itemfx", t_itemfx)
	inner = InnerVoiceScript.new()
	inner.name = "InnerVoice"
	add_child(inner)
	var t_inner: int = Probe.start()
	inner.setup(self)
	_apply_buses()   # the new Inner bus takes its level now, not at full until the next change
	Probe.stop("sound setup: inner", t_inner)
	spear = SpearScript.new()
	spear.name = "Spear"
	add_child(spear)
	var t_spear: int = Probe.start()
	spear.setup(self)
	Probe.stop("sound setup: spear", t_spear)
	placed = PlacedScript.new()
	placed.name = "Placed"
	add_child(placed)
	var t_placed: int = Probe.start()
	placed.setup(self)
	Probe.stop("sound setup: placed", t_placed)
	treewind = TreeWindScript.new()
	treewind.name = "TreeWind"
	add_child(treewind)
	var t_treewind: int = Probe.start()
	treewind.setup(self)
	Probe.stop("sound setup: treewind", t_treewind)
	harvestfx = HarvestFxScript.new()
	harvestfx.name = "HarvestFx"
	add_child(harvestfx)
	var t_harvestfx: int = Probe.start()
	harvestfx.setup(self)
	Probe.stop("sound setup: harvestfx", t_harvestfx)
	workshop = WorkshopScript.new()
	workshop.name = "Workshop"
	add_child(workshop)
	var t_workshop: int = Probe.start()
	workshop.setup(self)
	Probe.stop("sound setup: workshop", t_workshop)
	interior = InteriorScript.new()
	interior.name = "Interior"
	add_child(interior)
	var t_interior: int = Probe.start()
	interior.setup(self)
	Probe.stop("sound setup: interior", t_interior)
	gear = GearScript.new()
	gear.name = "Gear"
	add_child(gear)
	var t_gear: int = Probe.start()
	gear.setup(self)
	Probe.stop("sound setup: gear", t_gear)
	stance = StanceScript.new()
	stance.name = "Stance"
	add_child(stance)
	var t_stance: int = Probe.start()
	stance.setup(self)
	Probe.stop("sound setup: stance", t_stance)
	creatures = CreatureScript.new()
	creatures.name = "Creatures"
	add_child(creatures)
	var t_creatures: int = Probe.start()
	creatures.setup(self)
	Probe.stop("sound setup: creatures", t_creatures)
	insects = InsectScript.new()
	insects.name = "Insects"
	add_child(insects)
	var t_insects: int = Probe.start()
	insects.setup(self)
	Probe.stop("sound setup: insects", t_insects)
	stepfx = StepFxScript.new()
	stepfx.name = "StepFx"
	add_child(stepfx)
	var t_stepfx: int = Probe.start()
	stepfx.setup(self)
	Probe.stop("sound setup: stepfx", t_stepfx)
	slots = SlotSoundsScript.new()
	slots.name = "SlotSounds"
	add_child(slots)
	var t_slots: int = Probe.start()
	slots.setup(self)
	Probe.stop("sound setup: slots", t_slots)
	ambience = AmbienceSlotsScript.new()
	ambience.name = "AmbienceSlots"
	add_child(ambience)
	var t_ambience: int = Probe.start()
	ambience.setup(self)
	Probe.stop("sound setup: ambience", t_ambience)
	wet = WetSoundsScript.new()
	wet.name = "WetSounds"
	add_child(wet)
	var t_wet: int = Probe.start()
	wet.setup(self)
	Probe.stop("sound setup: wet", t_wet)
	landing = LandingScript.new()
	landing.name = "Landing"
	add_child(landing)
	var t_landing: int = Probe.start()
	landing.setup(self)
	Probe.stop("sound setup: landing", t_landing)
	emitters = EmitterScript.new()
	emitters.name = "Emitters"
	add_child(emitters)
	var t_emitters: int = Probe.start()
	emitters.setup(self)
	Probe.stop("sound setup: emitters", t_emitters)
	ui = UiScript.new()
	ui.name = "Ui"
	add_child(ui)
	var t_ui: int = Probe.start()
	ui.setup(self)
	Probe.stop("sound setup: ui", t_ui)
	swim = SwimScript.new()
	swim.name = "Swim"
	add_child(swim)
	var t_swim: int = Probe.start()
	swim.setup(self)
	Probe.stop("sound setup: swim", t_swim)
	splashes = SplashScript.new()
	splashes.name = "Splashes"
	add_child(splashes)
	var t_splashes: int = Probe.start()
	splashes.setup(self)
	Probe.stop("sound setup: splashes", t_splashes)
	ice = IceScript.new()
	ice.name = "Ice"
	add_child(ice)
	var t_ice: int = Probe.start()
	ice.setup(self)
	Probe.stop("sound setup: ice", t_ice)
	windhole = WindHoleScript.new()
	windhole.name = "WindHole"
	add_child(windhole)
	var t_windhole: int = Probe.start()
	windhole.setup(self)
	Probe.stop("sound setup: windhole", t_windhole)
	hits = HitScript.new()
	hits.name = "Hits"
	add_child(hits)
	var t_hits: int = Probe.start()
	hits.setup(self)
	Probe.stop("sound setup: hits", t_hits)
	cave = CaveScript.new()
	cave.name = "Cave"
	add_child(cave)
	var t_cave: int = Probe.start()
	cave.setup(self)
	Probe.stop("sound setup: cave", t_cave)
	cavewater = CaveWaterScript.new()
	cavewater.name = "CaveWater"
	add_child(cavewater)
	var t_cavewater: int = Probe.start()
	cavewater.setup(self)
	Probe.stop("sound setup: cavewater", t_cavewater)
	occlusion = OcclusionScript.new()
	occlusion.name = "Occlusion"
	add_child(occlusion)
	var t_occlusion: int = Probe.start()
	occlusion.setup(self, _terrain)
	Probe.stop("sound setup: occlusion", t_occlusion)

	_load_settings()
	_build_warm_list()

	# The wind loops start silent: until the first update sets their level they played at 0 dB, about 40 dB over their real level, through the
	# long first frames of a join (the "old tv static" at load, Dave 24 Nov 2026).
	_wind_low.volume_db = -80.0
	_wind_gust.volume_db = -80.0

	if loading:
		_load_hush = 1.0
		_load_applied = 1.0
		_apply_buses()

	if _wind_low.stream != null:
		_wind_low.play()

	if _wind_gust.stream != null:
		_wind_gust.play(_rng.randf() * 20.0)


# Samples the ground height on a ring around the player, one point every few frames, and
# eases `exposure` toward how far the player stands above (+) or below (-) its average.
func _sample_exposure(delta: float, body: CharacterBody3D, flying: bool) -> void:
	if flying:
		exposure = move_toward(exposure, 0.0, delta * 0.3)
		return

	_ring_frames += 1

	if _ring_frames % EXPOSURE_EVERY_FRAMES == 0:
		var points: int = int(preset["exposure_points"])
		_ring_at = (_ring_at + 1) % points
		var angle: float = TAU * float(_ring_at) / float(points)
		var at: Vector3 = body.global_position + Vector3(cos(angle), 0.0, sin(angle)) * EXPOSURE_RING_M
		var hit = _height_tool.raycast(at + Vector3(0.0, 120.0, 0.0), Vector3.DOWN, 400.0)

		if hit != null:
			_ring_heights[_ring_at] = at.y + 120.0 - float(hit.distance)

	var total: float = 0.0
	var count: int = 0

	for value in _ring_heights.values():
		total += float(value)
		count += 1

	if count >= 3:
		var target: float = clampf((body.global_position.y - total / float(count)) / EXPOSURE_FULL_M, -1.0, 1.0)
		exposure = move_toward(exposure, target, delta * 0.3)


# Each frame: wind loudness and colour, landing thumps, the underwater muffle.
var _slow_acc: float = 0.0
var _slow_skip: bool = false


# --sound-log=N (verification without ears, Dave 31 Oct 2026): for N seconds, once a second, one line per sound that is playing: its name (the stream file), its distance from the
# listener in metres (3D players), its volume in dB and the bus. Printed as "SOUND LOG t=12 name=... dist=... db=... bus=..." and written to the telemetry when it is running.
var sound_log_until_msec: int = 0
var _sound_log_start_msec: int = 0
var _sound_log_next_msec: int = 0


func enable_sound_log(seconds: float) -> void:
	_sound_log_start_msec = Time.get_ticks_msec()
	sound_log_until_msec = _sound_log_start_msec + int(seconds * 1000.0)
	_sound_log_next_msec = 0


func sound_log_lines(listener: Vector3, t_seconds: int) -> Array:
	var lines: Array = []
	collect_players(self, listener, t_seconds, lines)
	return lines


static var assume_playing: bool = false   # tests: a headless run has no audio driver, so players never report playing


static func collect_players(node: Node, listener: Vector3, t_seconds: int, lines: Array) -> void:
	for child in node.get_children():
		if child is AudioStreamPlayer3D or child is AudioStreamPlayer:
			if (child.playing or assume_playing) and not child.stream_paused and child.stream != null and child.volume_db > -70.0:
				var file: String = String(child.stream.resource_path).get_file()
				var dist: float = listener.distance_to(child.global_position) if child is AudioStreamPlayer3D else 0.0
				# a copied stream has no path: the player's name says what it is (QA #40)
				lines.append("SOUND LOG t=%d name=%s dist=%.1f db=%.1f bus=%s node=%s" % [t_seconds, file if file != "" else "%s (%s)" % [str(child.name), str(child.stream.get_class())], dist, child.volume_db, str(child.bus), str(child.get_path()).get_slice("/", 3) if str(child.get_path()).count("/") >= 3 else str(child.name)])

		collect_players(child, listener, t_seconds, lines)


func _sound_log_tick(body: CharacterBody3D) -> void:
	var now: int = Time.get_ticks_msec()

	if sound_log_until_msec <= 0 or now < _sound_log_next_msec:
		return

	_sound_log_next_msec = now + 1000

	if now > sound_log_until_msec:
		sound_log_until_msec = 0
		FreezeWatchScript.printer.line("SOUND LOG finished")
		return

	for line in sound_log_lines(body.global_position, int(float(now - _sound_log_start_msec) / 1000.0)):
		FreezeWatchScript.printer.line(str(line))

	FreezeWatchScript.printer.line("SOUND LOG mix: " + ambient_dump(body).replace("\n", " | "))


func update(delta: float, body: CharacterBody3D, flying: bool, underwater: bool) -> void:
	_fill_later()
	_sound_log_tick(body)
	_count_left -= delta

	if _count_left <= 0.0:
		_count_left = 0.25
		_voice_count = voices_playing()
		voices_peak = maxi(voices_peak, _voice_count)

		if _voice_count > voice_cap:
			_shed(body, _voice_count - voice_cap)

	if track_peaks:
		_track_peaks()

	# TD (2026-10-21, 1050-class pass): at Low the slow-moving sound pieces (ambience, weather, timers, ramps)
	# run every second frame with the time of both frames; the ones that answer to the player at once
	# (steps, swimming, breath, spear, dig, fire, torch, falls) still run every frame.
	var slow_delta: float = delta
	var slow_now: bool = true

	if tier == 0:
		_slow_acc += delta
		_slow_skip = not _slow_skip
		slow_now = not _slow_skip
		slow_delta = _slow_acc

		if slow_now:
			_slow_acc = 0.0

	if slow_now:
		ambient.update(slow_delta, body, flying)
		ambience.update(slow_delta, body)
		insects.update(slow_delta, underwater)
		weather.update(slow_delta, body, underwater)

	water.update(delta, body, underwater)

	splashes.update(delta, body, underwater)

	if slow_now:
		ice.update(slow_delta, body, underwater)
		windhole.update(slow_delta, underwater)

	dig.update(delta)

	if slow_now:
		cave.update(slow_delta, body, flying)
		cavewater.update(slow_delta, body)
		town.update(slow_delta, body)

	swim.update(delta, body, flying, underwater)

	if slow_now:
		creatures.update(slow_delta)
		interior.update(slow_delta)

	spear.update(delta)
	fire.update(delta, body)

	if slow_now:
		treewind.update(slow_delta, body)
		workshop.update(slow_delta, body)
		trees.update(slow_delta)

	breath.follow_body(delta, body, flying, swim.swimming)
	breath.update(delta, underwater)
	stance.update(delta)
	stepfx.update(delta)
	flame.update(delta, body)

	if slow_now:
		occlusion.update(slow_delta, body, flying)

	_warm_one(delta)
	_time += delta
	gust = clampf(0.5 + 0.8 * _gust_noise.get_noise_1d(_time), 0.0, 1.0)
	var position: Vector3 = body.global_position
	var now: int = Time.get_ticks_msec()

	if now >= _shelter_msec:
		_shelter_msec = now + SHELTER_MSEC
		_shelter_target = clampf(float(_trunks_near(body, 18.0)) / 14.0, 0.0, 1.0)

	_shelter = move_toward(_shelter, _shelter_target, delta * 0.5)
	var height: float = clampf((position.y - 10.0) / 300.0, 0.0, 1.0)   # higher is windier
	var rush: float = clampf(body.velocity.length() / 80.0, 0.0, 1.0) if flying else 0.0
	_sample_exposure(delta, body, flying)
	# The world's wind (src/shared/weather.gd, 0.15 calm to 1 storm) sets the mean and how much
	# the gusts add; a ridge or hilltop is windier than the valley floor (exposure -1 to +1).
	var wind: float = weather.world_wind
	var open: float = 1.0 + EXPOSURE_GAIN * exposure
	var strength: float = clampf((0.25 + 0.55 * wind + (0.3 + 0.5 * wind) * gust) * open + 0.2 * height - 0.45 * _shelter + rush, 0.05, 1.6)
	# A calm day (owner, 2026-10-19: the first version sounded like a storm by the sea).
	# Owner 2026-10-19, twice: still a windstorm. Now a faint breeze that only rises a little in gusts.
	# Build 51: the low layer still sounded like surf nearby; it is lower again.
	wind_strength = strength
	canopy_wind_db = -CANOPY_WIND_CUT_DB * clampf(_shelter, 0.0, 1.0) - ROOF_WIND_CUT_DB * clampf(float(weather.roofed), 0.0, 1.0)
	fire_duck_db = move_toward(fire_duck_db, fire_duck_target(float(fire.nearest_lit_m)), 12.0 * delta)
	# Build 79: still like a river; lower again and the loops now have deep lulls between the swells.
	_wind_low.volume_db = WIND_LIFT_DB + canopy_wind_db + fire_duck_db + linear_to_db(0.8 * (0.0035 + 0.006 * strength))   # x0.8: the softer loops are 2 dB louder in RMS (Dave, build 789)
	_wind_gust.volume_db = WIND_LIFT_DB + canopy_wind_db + fire_duck_db + linear_to_db(0.8 * (0.0025 + 0.012 * pow(strength, 1.6)))
	_wind_filter.cutoff_hz = lerpf(1500.0, 7000.0, clampf(strength - 0.2 * _shelter, 0.0, 1.0)) * (1.0 + 0.25 * exposure)   # whistles on a ridge, hushed in a valley
	_muffle.cutoff_hz = 500.0 if underwater else 20000.0
	_wind_filter.cutoff_hz *= 1.0 - SNOW_HUSH_WIND_CUT * weather.snow_hush

	_load_hush = 1.0 if loading else move_toward(_load_hush, 0.0, delta / LOAD_FADE_S)

	if absf(weather.snow_hush - _hush_applied) > 0.02 or absf(breath.world_mute - _faint_applied) > 0.02 or (breath.world_mute == 0.0 and _faint_applied != 0.0) or absf(_load_hush - _load_applied) > 0.02 or (_load_hush == 0.0 and _load_applied != 0.0):
		_hush_applied = weather.snow_hush
		_faint_applied = breath.world_mute
		_load_applied = _load_hush
		_apply_buses()

	if _grass != null:
		_grass.set_wind(strength)

	# A landing after a short fall sounds like a heavy step.
	if flying or not body.is_on_floor():
		if _air_time == 0.0:
			_air_top = body.global_position.y

		_air_top = maxf(_air_top, body.global_position.y)
		_air_time += delta
	else:
		if _air_time > 0.45:
			landing.land(body, _air_top - body.global_position.y)

		_air_time = 0.0


# Forget the height the body fell from (arrival at a new place): the next landing is measured from here.
func forget_fall(body: CharacterBody3D) -> void:
	_air_top = body.global_position.y
	_air_time = 0.0


# Sets the audio budget for a quality tier (0 Low, 1 Mid, 2 High).
func set_quality(quality: int) -> void:
	tier = clampi(quality, 0, Presets.ROWS.size() - 1)
	preset = Presets.row(tier)
	voice_cap = int(preset["voices"])
	memory_cap_bytes = int(preset["memory_mb"]) * 1048576
	ambient.max_voices = int(preset["nature_calls"])
	cave.set_tier(tier)
	town.set_tier(tier)
	creatures.set_tier(tier)
	emitters.set_tier(tier)


# Over the voice cap (loops and steps always play, so optional sounds can pile up): cuts the one-shot
# 3D sounds with the lowest priority, `count` of them. Order: far ambience first (Nature, Weather and
# Wind buses), then other world sounds, farthest and quietest first; the player's own actions (any
# Foley sound within OWN_M of the player: gear, hits, harvest, tools) go last. Danger cues (a threat
# call, the crow alarm) carry the meta "keep" and are never cut. The player's own footsteps, breath,
# heartbeat and the interface are not in the group world_sounds, so they are never candidates.
const OWN_M := 4.0
const AMBIENT_BUSES := ["Nature", "Weather", "Wind", "Surf"]

func _shed(body: CharacterBody3D, count: int) -> void:
	var candidates: Array = []

	for player in get_tree().get_nodes_in_group("world_sounds"):
		if not is_instance_valid(player) or not player.playing or player.has_meta("keep"):
			continue

		if player.stream is AudioStreamOggVorbis and player.stream.loop:
			continue

		candidates.append([_shed_rank(player, body), player])

	candidates.sort_custom(func(a, b): return a[0] > b[0])

	for n in range(mini(count, candidates.size())):
		candidates[n][1].stop()
		candidates[n][1].queue_free()
		shed_count += 1


# Higher rank is cut sooner.
func _shed_rank(player: AudioStreamPlayer3D, body: CharacterBody3D) -> float:
	var distance: float = player.global_position.distance_to(body.global_position)
	var rank: float = distance - player.volume_db * 4.0              # far and quiet sorts last
	var bus: String = AirBands.parent_of(String(player.bus).trim_prefix(Sound3D.REAR_PREFIX))   # a voice behind the ears ranks as its own bus

	if bus in AMBIENT_BUSES:
		rank += 1000.0
	elif bus == "Foley" and distance < OWN_M:
		rank -= 1000.0

	return rank


# Headless check (--voice-priority): fills the stage with far ambience and the player's own sounds,
# lowers the cap under what is playing and reports what survived the shed.
func test_priority(body: CharacterBody3D) -> String:
	var made: Array = []

	for k in range(10):
		var player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		player.stream = AudioStreamGenerator.new()
		player.bus = "Nature" if k < 6 else "Foley"
		var own: bool = k >= 8
		add_child(player)
		player.add_to_group("world_sounds")
		player.global_position = body.global_position + Vector3(1.5 if own else 400.0 + k, 0.0, 0.0)
		player.volume_db = -20.0 if own else -6.0                       # the own sounds are the quiet ones
		player.play()
		made.append(player)

	var before: int = shed_count
	_shed(body, 6)
	var alive_own: int = 0
	var alive_ambient: int = 0

	for k in range(made.size()):
		if is_instance_valid(made[k]) and not made[k].is_queued_for_deletion():
			if k >= 8:
				alive_own += 1
			elif k < 6:
				alive_ambient += 1

	for player in made:
		if is_instance_valid(player):
			player.queue_free()

	return "shed %d of 10, own kept %d of 2, ambience left %d of 6" % [shed_count - before, alive_own, alive_ambient]


# Every sound playing right now, all layers (the budget counts these).
func voices_playing() -> int:
	var count: int = 0

	for player in [_wind_low, _wind_gust] + _voices:
		if player.playing:
			count += 1

	# Every positioned sound is in the group world_sounds (calls, water, town, tools, digging, creatures, drips).
	for player in get_tree().get_nodes_in_group("world_sounds"):
		if is_instance_valid(player) and player.playing:
			count += 1

	return count + weather.voices_playing() + swim.voices_playing() + interior.voices_playing() + treewind.voices_playing() + workshop.loops_playing + insects.voices_playing() + cavewater.voices_playing()


# True while another optional sound (a call, a flush) fits in the voice budget.
func has_room() -> bool:
	return _voice_count < voice_cap


# The loudest sounds playing now, for the "what is that sound" Debug details list: one line per sound with
# its file name (recorded or generated), distance (flat sounds say "here") and level in dB at the source.
# Sorted loudest first (level minus 6 dB per doubling of distance from 2 m), at most `limit` lines.
func heard_text(body: CharacterBody3D, limit: int = 8) -> String:
	var rows: Array = []

	for player in [_wind_low, _wind_gust]:
		if player.playing and player.stream != null:
			rows.append([player.stream.resource_path.get_file().get_basename(), -1.0, player.volume_db, tag(player.stream)])

	for entry in weather.active_loops():
		rows.append([entry[0], -1.0, entry[1], "loop"])

	for player in get_tree().get_nodes_in_group("world_sounds"):
		if not is_instance_valid(player) or not player.playing or player.stream == null:
			continue

		var distance: float = player.global_position.distance_to(body.global_position)
		rows.append([player.stream.resource_path.get_file().get_basename(), distance, player.volume_db, tag(player.stream)])

	for row in rows:
		var d: float = maxf(float(row[1]), 2.0) if float(row[1]) >= 0.0 else 2.0
		row.append(float(row[2]) - 6.0 * log(d / 2.0) / log(2.0))

	rows.sort_custom(func(a, b): return a[4] > b[4])
	var lines: PackedStringArray = []

	for n in range(mini(limit, rows.size())):
		var row: Array = rows[n]
		lines.append("  %s %s %.0f dB %s" % [row[0], "here" if float(row[1]) < 0.0 else "%.0f m" % float(row[1]), float(row[2]), row[3]])

	return "sounds heard (%d):\n%s" % [rows.size(), "\n".join(lines)]


# The duck for a lit fire this far away (m): FIRE_DUCK_DB inside FIRE_DUCK_NEAR_M, 0 from FIRE_DUCK_FAR_M, smooth between.
static func fire_duck_target(distance_m: float) -> float:
	if is_inf(distance_m):
		return 0.0

	return FIRE_DUCK_DB * (1.0 - smoothstep(FIRE_DUCK_NEAR_M, FIRE_DUCK_FAR_M, distance_m))


# The admin dump of every ambient source at the player's spot ("what is that sound", Dave 2 Nov 2026): the mix inputs (sea, water, forest weights, world wind,
# canopy shelter, nearest lit fire, the ducks) and then each audible player under the stage or in the world_sounds group, loudest first, with its bus, level
# at the source, distance (flat beds say "here") and the level heard after the distance drop. Also printed with the F4 text and by --sound-log.
func ambient_dump(body: CharacterBody3D, limit: int = 14) -> String:
	var w: Dictionary = ambient.weights
	var lines: PackedStringArray = []
	lines.append("ambient mix at %s: sea %.2f water %.2f forest %.2f meadow %.2f | world wind %.2f strength %.2f shelter %.2f (canopy cut %.1f dB) | nearest lit fire %s (duck %.1f dB) | surf trim %.1f dB" % [
		str(body.global_position.snapped(Vector3(0.1, 0.1, 0.1))), ambient.sea_weight, float(w.get("water", 0.0)), float(w.get("forest", 0.0)), float(w.get("meadow", 0.0)),
		weather.world_wind, wind_strength, _shelter, canopy_wind_db, "none" if is_inf(float(fire.nearest_lit_m)) else "%.1f m" % float(fire.nearest_lit_m), fire_duck_db, ambience.surf_db])
	var ear_at: Vector3 = body.global_position
	var rows: Array = []
	var seen: Dictionary = {}
	var players: Array = find_children("*", "AudioStreamPlayer*", true, false)
	players.append_array(get_tree().get_nodes_in_group("world_sounds"))

	for player in players:
		if not is_instance_valid(player) or seen.has(player.get_instance_id()) or not player.playing or player.stream == null or player.stream_paused or player.volume_db <= -70.0:
			continue

		seen[player.get_instance_id()] = true
		var distance: float = -1.0
		var heard: float = player.volume_db

		if player is AudioStreamPlayer3D:
			distance = player.global_position.distance_to(ear_at)

			if player.max_distance > 0.0 and distance > player.max_distance:
				continue

			heard -= 20.0 * log(maxf(distance / maxf(player.unit_size, 0.1), 1.0)) / log(10.0)

		var bus_db: float = AudioServer.get_bus_volume_db(AudioServer.get_bus_index(player.bus)) if AudioServer.get_bus_index(player.bus) >= 0 else 0.0
		var sound_name: String = player.stream.resource_path.get_file().get_basename()
		rows.append([sound_name if sound_name != "" else str(player.name), str(player.bus), player.volume_db, distance, heard + bus_db])   # a copied stream has no path: name the player

	rows.sort_custom(func(a, b): return a[4] > b[4])

	for n in range(mini(limit, rows.size())):
		var row: Array = rows[n]
		lines.append("  %-28s %-8s %6.1f dB at source, %s, heard %6.1f dB" % [row[0], row[1], float(row[2]), "here" if float(row[3]) < 0.0 else "%.0f m" % float(row[3]), float(row[4])])

	lines.append("  (%d audible sources)" % rows.size())
	return "\n".join(lines)


# The Debug details sound block (heard list, ambient mix dump, bus meters), rebuilt at most every DEBUG_TEXT_SEC: each part walks all the players under the stage
# and the world_sounds group, which cost milliseconds when it ran on every frame with Debug details on (audio lag review, Dave 2 Nov 2026).
const DEBUG_TEXT_SEC := 0.5
var _debug_text_cache: String = ""
var _debug_text_msec: int = -100000


func debug_sound_text(body: CharacterBody3D) -> String:
	var now: int = Time.get_ticks_msec()

	if now - _debug_text_msec >= int(DEBUG_TEXT_SEC * 1000.0):
		_debug_text_msec = now
		_debug_text_cache = heard_text(body) + "\n" + ambient_dump(body, 8) + "\n" + meters_text()

	return _debug_text_cache


func wind_text() -> String:
	return "wind %.2f (world %.2f, exposure %+.2f: -1 valley, +1 ridge)" % [wind_strength, weather.world_wind, exposure]


func budget_text() -> String:
	return "sounds %d/%d playing (peak %d), %.1f/%d MB loaded (%s)" % [_voice_count, voice_cap, voices_peak, float(loaded_bytes) / 1048576.0, int(preset["memory_mb"]), Presets.NAMES[tier]]


# Hook for the building system: the built floor the player stands on ("plank", "slab", "carpet", "thatch",
# "path"), "" back on natural ground. Or set `floor_under` to a Callable(feet) -> name for a per-step query.
func set_floor(sound_name: String) -> void:
	floor_surface = sound_name if FLOOR_SURFACES.has(sound_name) else ""


# Below 0 m at p is the sea, not a dry tunnel under the island (under_land).
func sea_below(p: Vector3) -> bool:
	return not (under_land.is_valid() and bool(under_land.call(p)))


# One footfall at gait 0 walk, 1 jog, 2 run; `boost_db` makes it louder (landings).
# `foot` is "left" or "right" (recorded sets have one of each).
func footstep(body: CharacterBody3D, gait: int, boost_db: float = 0.0, foot: String = "left") -> void:
	boost_db += stance.step_db()                                  # crouched steps are softer, and the gear with them
	pool_pace = 1.0
	var feet: Vector3 = body.global_position - Vector3(0.0, FEET_M, 0.0)
	var depth: float = _step_depth(feet)

	if depth > SWIM_M:
		return

	var ground: Dictionary = step_ground(feet, depth, floor_surface)
	var soil: int = int(ground["soil"])
	var tune: Array = ground["tune"]
	var built: String = str(ground["built"])
	surface = str(ground["surface"])

	# Steady ground: a different surface must show on two steps in a row before the sound
	# changes, so one odd sample (a bush, a patch edge) never flips it back and forth.
	if _stable == "":
		_stable = surface
	elif surface == _stable:
		_pending = ""
	elif surface == _pending:
		_stable = surface
		_pending = ""
	else:
		_pending = surface

	surface = _stable
	# Sets without their own sounds borrow one (generated grass for tall grass and bushes).
	var sound_name: String = "step_" + surface

	if _variants(sound_name).is_empty() and _variants(sound_name + "_" + foot).is_empty():
		sound_name = "step_grass"

	var recorded: bool = _recorded.has(sound_name + "_" + foot) or _recorded.has(sound_name)
	var pitch: float = float(gait_pitch[gait]) * _rng.randf_range(0.96, 1.04) * tune[1]
	last_step = "%s (soil %d, water %.2f m, %s)" % [surface, soil, depth, sound_name + "_" + foot if recorded else sound_name + " generated"]
	var step_db: float = step_level_db(surface, gait) + float(tune[0]) + boost_db + SNOW_HUSH_STEP_DB * _hush_applied + _rng.randf_range(-1.5, 1.0)
	step_db += gear.SOFT_SOLE_DB if gear != null and gear.soft_soles else 0.0   # boots or shoes: softer steps (QA #76)
	_play(sound_name, step_db, pitch, foot)
	steps_played[surface] = int(steps_played.get(surface, 0)) + 1
	gear.step(gait, boost_db, surface)
	stepfx.step(gait, step_db, surface, 0.0 if surface == "ice" else depth)

	if wet.stage_now > 0:
		wet.step(body.global_position)

	if surface == "ice":
		ice.step(feet, gait, boost_db, body.velocity)

	# Ice walk feel (ice_walk_feel.md section 3): wading through skim or film on a pond breaks it; the first such step from the bank or a sheet
	# is the plunge. terrain_client reads ice_break_event after the step (the patch in the look, the eye jolt, the wading speed).
	ice_break_event = ""

	if surface == "water" and weather != null and water.still_near():
		var band: int = IceFeelScript.band_of(weather.ice_cover)

		if band == IceFeelScript.Band.SKIM or band == IceFeelScript.Band.FILM:
			var first: bool = not _wading_ice
			ice.skim_step(feet, band, first)
			ice_break_event = "plunge" if band == IceFeelScript.Band.FILM and first else IceFeelScript.BAND_NAMES[band]
			_wading_ice = true
		else:
			_wading_ice = false
	elif surface != "water":
		_wading_ice = false

	# Puddles (art_weather_light.md 8.1.1): the splash plays when the foot lands in a puddle the ground draws (puddles.gd reads the
	# same hollows and shows the splash). Without it (tests), a splash joins most steps on wet firm ground by chance, as before.
	var splash: bool = false

	if puddles != null:
		splash = depth <= DAMP_M and built == "" and surface != "snow" and puddles.foot_in(feet, soil, body.get_floor_normal().y if body.is_on_floor() else 1.0, gait)
	elif weather != null and weather.ground_wet >= PUDDLE_WET and surface in PUDDLE_SURFACES and _rng.randf() < weather.ground_wet * 0.7:
		splash = true

	pool_pace = POOL_PACE if splash and Layout.is_wetland(soil) else 1.0

	if splash:
		puddles_played += 1
		_play("step_water", step_db + puddle_db + _rng.randf_range(-2.0, 1.0), _rng.randf_range(0.95, 1.15) * float(gait_pitch[gait]), foot)

	# The recorded grass, tall grass and bush steps carry the swish of the blades themselves.


# One footfall of another player (player_view.stepped), heard where it lands: the ground under that foot as the own step reads it, at the
# own step's level for that ground and gait (crouched softer), positional. Deep water has no step. Counted in others_steps (HUD, tests).
func step_at(feet: Vector3, gait: int, crouched: bool = false) -> bool:
	var depth: float = _step_depth(feet)

	if depth > SWIM_M or not other_step_room():
		return false

	var ground: Dictionary = step_ground(feet, depth, "", false)
	return play_other_step(feet, str(ground["surface"]), ground["tune"], gait, crouched)


# True while another player's step may start: the voice budget has room and fewer than OTHER_STEP_VOICES of them are sounding
# (a crowd of runners would otherwise fill the budget between its 0.25 s counts and push out calls and drips).
func other_step_room() -> bool:
	_other_step_voices = _other_step_voices.filter(func(p) -> bool: return is_instance_valid(p) and not p.is_queued_for_deletion())
	return has_room() and _other_step_voices.size() < OTHER_STEP_VOICES


# The positional voice of another player's step on ground `kind` (step_ground's surface and [dB, pitch] tune).
func play_other_step(feet: Vector3, kind: String, tune: Array, gait: int, crouched: bool) -> bool:
	var sound_name: String = "step_" + kind
	var list: Array = _variants(sound_name)

	if list.is_empty():
		list = _variants(sound_name + "_left")

	if list.is_empty():
		list = _variants("step_grass")

	if list.is_empty():
		return false

	var player: AudioStreamPlayer3D = Sound3D.make(self, "Foley", OTHER_STEP_UNIT_M, OTHER_STEP_REACH_M)
	player.stream = list[_rng.randi_range(0, list.size() - 1)]
	player.volume_db = step_level_db(kind, gait) + float(tune[0]) + (StanceScript.CROUCH_STEP_DB if crouched else 0.0) + _rng.randf_range(-1.5, 1.0)
	player.pitch_scale = float(gait_pitch[clampi(gait, 0, 2)]) * _rng.randf_range(0.96, 1.04) * float(tune[1])
	player.global_position = feet
	player.finished.connect(player.queue_free)
	player.play()
	count_other_step(player)
	others_steps += 1
	return true


# Another player's step or swimming stroke now sounding: other_step_room counts it against OTHER_STEP_VOICES.
func count_other_step(player: AudioStreamPlayer3D) -> void:
	_other_step_voices.append(player)


# Another player's work heard where it happened (protocol 156 action_cue, server_action_cues.gd): cue 1 a blow (detail = tool * 8 + material; 5 a knife on a carcass),
# 2 a plant gathered (`flora_row` is its species row, harvest.gd's flora list), 3 a craft being worked (`recipe` is its recipe row; sent again as each clip ends),
# 4 a container opened, shut, filled or emptied (a chest's lid creaks), 5 the player hurt (the own gasp, louder for a bigger blow), 6 a mouthful
# of water, 7 a thing picked up off the ground (`item_id` its id, for the material). The same clips
# and levels as the own blow, pick and craft work, positional. False when nothing played (an unknown cue, no room). Counted in others_actions.
func other_action(cue: int, detail: int, at: Vector3, flora_row: Dictionary = {}, recipe: Dictionary = {}, item_id: String = "") -> bool:
	if not has_room() or not at.is_finite():
		return false

	var done: bool = false

	match cue:
		CUE_BLOW:
			@warning_ignore("integer_division")
			var tool: String = "pick" if detail / 8 == 1 else "axe"
			var material: int = detail % 8

			if material == 5:
				done = spear != null and spear.hit("flesh", at, KNIFE_CUT_STRENGTH)
			elif material == 3:
				done = hits != null and hits.hit_ground(tool, at, 1.0)
			elif material in [0, 1, 2, 4]:
				done = hits != null and hits.hit(tool, ["wood", "stone", "soil", "", "wood"][material], at, 0.7 if material == 4 else 1.0)
		CUE_PICK:
			done = harvestfx != null and harvestfx.pick(flora_row, at)
		CUE_CRAFT:
			done = _other_work(recipe, at)
		CUE_STORE:
			var op: int = detail % 4

			if placed != null and op <= 1:
				done = detail >= 4 and placed.chest(op == 0, at)   # a lid; a barrel or crate opening makes no sound of its own (nor for the one opening it)
			elif placed != null and op <= 3:
				done = placed.container(op == 2, at)
		CUE_HURT:
			if spear != null:
				spear.hit("flesh", at - Vector3(0.0, 0.5, 0.0), 0.8)   # the blow's impact on the body, heard by the others too (R-COMBAT-HIT-FELT)

			done = slots != null and slots.play("player_hurt", at, Vector3.INF, clampf(float(detail) / 25.0, 0.6, 1.0))
		CUE_DRINK:
			done = itemfx != null and itemfx.other_at("", at)
		CUE_PICKUP:
			done = itemfx != null and item_id != "" and itemfx.other_at(item_id, at)

	if done:
		others_actions += 1

	return done


# One craft's work sound (item_sounds.gd work_type: knap, twine, carve ...) at another player's hands: quiet, close by.
func _other_work(recipe: Dictionary, at: Vector3) -> bool:
	if itemfx == null or recipe.is_empty():
		return false

	var list: Array = itemfx._variants("craft_" + str(itemfx.work_type(recipe)))

	if list.is_empty():
		list = itemfx._variants("craft_knap")

	if list.is_empty():
		return false

	var player: AudioStreamPlayer3D = Sound3D.make(self, "Foley", OTHER_WORK_UNIT_M, OTHER_WORK_REACH_M)
	player.stream = list[_rng.randi_range(0, list.size() - 1)]
	player.volume_db = OTHER_WORK_DB + _rng.randf_range(-1.0, 1.0)
	player.pitch_scale = _rng.randf_range(0.97, 1.03)
	player.global_position = at
	player.finished.connect(player.queue_free)
	player.play()
	return true


# The water over the soles at `feet` (the sea counts below sea level), -1 on dry ground.
func _step_depth(feet: Vector3) -> float:
	var water_here: float = _flora.water_surface_at(feet.x, feet.z)

	if feet.y < 0.0 and (is_nan(water_here) or water_here < 0.0) and sea_below(feet):
		water_here = 0.0                                              # the sea

	return water_here - feet.y if not is_nan(water_here) else -1.0


# What a foot landing at `feet` sounds on, for the own steps and other players' (step_at): {"surface", "tune" [dB, pitch], "soil", "built"}.
# `own_floor` is the own built floor (set_floor); otherwise the floor ray (floor_under) is asked at the feet.
func step_ground(feet: Vector3, depth: float, own_floor: String = "", own_feet: bool = true) -> Dictionary:
	var soil: int = _ground_under(feet)
	var kind: String = ""
	var tune: Array = [0.0, 1.0]                                 # dB and pitch for this ground's character
	var thick: float = 0.0
	var tall: float = 0.0

	if _grass != null and soil >= 0 and soil < Layout.MATERIAL_ROCK:
		var grass: Vector2 = _grass.grass_at(feet.x, feet.z, soil)
		thick = grass.x
		tall = grass.y

	if depth > DAMP_M and ice.walkable():
		kind = "ice"                                          # a frozen pond bears the step
		thick = 0.0
	elif depth > WATER_STEP_M:
		kind = "water"
		thick = 0.0
	elif depth > DAMP_M:
		kind = "mud"                                          # wet ground at the waterline
		thick = 0.0
	elif soil < 0:
		kind = "stone"
	elif soil >= Layout.MATERIAL_ROCK:
		var rock: Array = ROCK_STEP.get(soil - Layout.MATERIAL_ROCK, ["stone", 0.0, 1.0])
		var ore: int = _ore_under(feet)
		var found: Array = ORE_STEP.get(ore, ["stone", 1.0, 1.07] if ore in ORE_METAL else rock)
		kind = found[0]
		tune = [found[1], found[2]]
	elif _in_bush(feet):
		kind = "bushes"
	elif Layout.is_wetland(soil):
		kind = "mud"                                          # fen, bog and swamp squelch underfoot, grass or not
		tune = SOIL_TUNE.get(soil, [0.0, 1.0])
	elif thick >= GRASS_MIN and soil != 8:
		kind = "grass_tall" if tall > 0.35 else "grass"
	else:
		kind = str(SOIL_SURFACE.get(soil, "dirt"))
		tune = SOIL_TUNE.get(soil, [0.0, 1.0])

		if kind in ["dirt", "leaves"] and weather != null and weather.ground_wet >= RAIN_SOAK:
			kind = "mud"                                      # soaked ground
			tune = [-2.0, 1.0]

	# A built floor under the soles replaces the ground (not in water).
	var built: String = own_floor

	if built == "" and floor_under.is_valid():
		built = str(floor_under.call(feet))

	if built != "" and FLOOR_SURFACES.has(built) and depth <= DAMP_M:
		kind = built
		tune = [0.0, 1.0]

	# Snow lying on the ground (it fell, and has not melted): any loose ground crunches; not under the listener's own feet inside a cave
	# (weather_sounds.snow_underfoot).
	if weather != null and weather.snow_underfoot(SNOW_COVER, own_feet) and kind in SNOW_SURFACES:
		kind = "snow"
		tune = [0.0, 1.0]

	return {"surface": kind, "tune": tune, "soil": soil, "built": built}


# Reads data/sound/step_levels.json over the built-in numbers; a missing or broken file leaves them as they were.
func _load_step_levels(path: String = STEP_LEVELS_PATH) -> void:
	if not FileAccess.file_exists(path):
		return

	var data = JSON.parse_string(FileAccess.get_file_as_string(path))

	if not data is Dictionary:
		push_warning("step_levels.json is not a table; using the built-in step levels")
		return

	for key in ["surface_db", "floor_db"]:
		if data.get(key) is Dictionary:
			var target: Dictionary = surface_db if key == "surface_db" else floor_db

			for sound_name in data[key]:
				target[str(sound_name)] = float(data[key][sound_name])

	if data.get("gait_db") is Array and data["gait_db"].size() == 3:
		gait_db = data["gait_db"].map(func(v): return float(v))

	if data.get("gait_pitch") is Array and data["gait_pitch"].size() == 3:
		gait_pitch = data["gait_pitch"].map(func(v): return float(v))

	if data.get("surface_gait_db") is Dictionary:
		surface_gait_db = data["surface_gait_db"].duplicate()

	if data.has("puddle_db"):
		puddle_db = float(data["puddle_db"])

	step_levels_source = "data/sound/step_levels.json"


# The level of one step (before boosts, tune and randomness): surface or built floor plus gait plus the table's extra.
func step_level_db(surface_kind: String, gait: int) -> float:
	var g: int = clampi(gait, 0, 2)
	var base: float = float(surface_db.get(surface_kind, floor_db.get(surface_kind, -9.0)))
	var extra: Array = surface_gait_db.get(surface_kind, [0.0, 0.0, 0.0])
	return base + float(gait_db[g]) + float(extra[g] if extra.size() == 3 else 0.0)


# Esc > Settings mixer: sets one group (wind, nature, steps) to a share from 0 to 1. Saved for the next run.
func set_mix(group: String, value: float) -> void:
	if not mix_level.has(group):
		return

	mix_level[group] = clampf(value, 0.0, 1.0)
	_apply_mix(group)
	_save_settings()


# Headless loudness table (job 67, --mix-levels): the highest peak seen on each bus since tracking began.
const MIX_BUSES := ["Master", "Wind", "Surf", "Foley", "Nature", "Weather", "Interface", "Body"]
var track_peaks: bool = false
var bus_peaks: Dictionary = {}          # bus -> highest peak in dB
var bus_sums: Dictionary = {}           # bus -> [sum of peak dB while above -60, samples]


func _track_peaks() -> void:
	for bus_name in MIX_BUSES:
		var index: int = AudioServer.get_bus_index(bus_name)

		if index < 0:
			continue

		var peak: float = maxf(AudioServer.get_bus_peak_volume_left_db(index, 0), AudioServer.get_bus_peak_volume_right_db(index, 0))
		bus_peaks[bus_name] = maxf(float(bus_peaks.get(bus_name, -200.0)), peak)

		if peak > -60.0:
			var sums: Array = bus_sums.get(bus_name, [0.0, 0])
			bus_sums[bus_name] = [float(sums[0]) + peak, int(sums[1]) + 1]


# F3 meters (job 86): one line per bus, a bar from -60 to 0 dB, the peak now and the highest in the last HOLD_SEC. Built only when
# Debug details is shown (terrain_client._debug_text), so it costs nothing otherwise: one bus peak read per bus per call.
const METER_BUSES := ["Master", "Wind", "Surf", "Foley", "Nature", "Weather", "Interface", "Body", "World"]
const METER_CELLS := 20
const HOLD_SEC := 3.0
var meters_calls: int = 0
var _meter_hold: Dictionary = {}        # bus -> [peak dB, msec when set]


func meters_text() -> String:
	meters_calls += 1
	var now: int = Time.get_ticks_msec()
	var lines: Array = ["sound meters (peak dB, bar -60..0, hold %d s):" % int(HOLD_SEC)]

	for bus_name in METER_BUSES:
		var index: int = AudioServer.get_bus_index(bus_name)

		if index < 0:
			continue

		var peak: float = maxf(AudioServer.get_bus_peak_volume_left_db(index, 0), AudioServer.get_bus_peak_volume_right_db(index, 0))
		var held: Array = _meter_hold.get(bus_name, [-200.0, now])

		if peak >= float(held[0]) or float(now - int(held[1])) > HOLD_SEC * 1000.0:
			held = [peak, now]

		_meter_hold[bus_name] = held
		var filled: int = clampi(int(round((clampf(peak, -60.0, 0.0) + 60.0) / 60.0 * METER_CELLS)), 0, METER_CELLS)
		lines.append("  %-9s [%s%s] %6.1f  hold %6.1f%s" % [bus_name, "#".repeat(filled), ".".repeat(METER_CELLS - filled), maxf(peak, -99.9), maxf(float(held[0]), -99.9), "  CLIPPING" if peak > -0.5 else ""])

	lines.append("  " + loudest_text("Nature"))
	lines.append("  " + loudest_text("Wind"))
	lines.append("  audio output latency %.0f ms, mix rate %d Hz" % [AudioServer.get_output_latency() * 1000.0, int(AudioServer.get_mix_rate())])
	return "\n".join(lines)


# F3: the loudest playing voice on a bus at the listener, so "what is that noise" has a name. 3D voices are rated by their own
# volume less the distance fall-off (unit_size, inverse distance; out of max_distance they are silent); the 2D beds by volume.
func loudest_text(bus_name: String) -> String:
	var ear_at: Vector3 = get_viewport().get_camera_3d().global_position if get_viewport().get_camera_3d() != null else Vector3.ZERO
	var best_db: float = -200.0
	var best: String = "none"
	var voices: Array = get_tree().get_nodes_in_group("world_sounds")
	voices.append_array(find_children("*", "AudioStreamPlayer", true, false))

	for player in voices:
		if not is_instance_valid(player) or not player.playing or player.stream == null or str(player.bus).trim_prefix(Sound3D.REAR_PREFIX) != bus_name:
			continue

		var db: float = player.volume_db
		var where: String = ""

		if player is AudioStreamPlayer3D:
			var d: float = player.global_position.distance_to(ear_at)

			if d > player.max_distance and player.max_distance > 0.0:
				continue

			db -= 20.0 * log(maxf(d / maxf(player.unit_size, 0.1), 1.0)) / log(10.0)
			where = " %.0f m" % d

		if db > best_db:
			best_db = db
			best = "%s%s %.0f dB" % [player.stream.resource_path.get_file().get_basename(), where, db]

	return "loudest %s: %s" % [bus_name, best]


func mix_table() -> String:
	var parts: Array = []

	for bus_name in MIX_BUSES:
		var sums: Array = bus_sums.get(bus_name, [0.0, 0])
		var mean: float = float(sums[0]) / float(sums[1]) if int(sums[1]) > 0 else -99.0
		parts.append("%s peak %.1f mean %.1f" % [bus_name, float(bus_peaks.get(bus_name, -99.0)), mean])

	return "; ".join(parts)


func _apply_mix(_group: String = "") -> void:
	_apply_buses()


# Esc > Settings sliders (build 151): master, effects (footsteps, tools, items, fire, town), ambient
# (wind, nature, weather) and interface, each 0 to 1, saved in the same file as the mixer steps.
# A bus plays at its slider times its mixer step (wind, nature, steps) and Master also times the
# old stepped volume. 0 mutes the bus.
func set_level(sound_name: String, value: float) -> void:
	if not levels.has(sound_name):
		return

	levels[sound_name] = clampf(value, 0.0, 1.0)
	_apply_buses()
	_save_settings()


# Snow hush (job 51): at full hush wind is 3 dB and nature 4 dB quieter, the wind filter closes 30 percent and
# steps lose 3 dB (snow steps are already the soft crunch). Eases with `weather.snow_hush` (4 s).
const SNOW_HUSH_BUS_DB := {"Wind": -3.0, "Nature": -4.0, "Surf": -4.0}
const SNOW_HUSH_STEP_DB := -3.0
const SNOW_HUSH_WIND_CUT := 0.3
var _hush_applied: float = 0.0

# A faint (breath.world_mute 0..1): these buses fade to silence, the "Body" bus (heartbeat) stays.
const FAINT_BUSES := ["Wind", "Surf", "Foley", "Nature", "Weather", "Interface"]
const FAINT_BUS_DB := -60.0
var _faint_applied: float = 0.0

# While the world loads (Dave 24 Nov 2026: "when you first load it has a 1 second blast of what sounds like old tv static"): the world's buses
# are silent, then fade in over LOAD_FADE_S once the client says the world is ready (terrain_client _world_loading). Off by default, so a
# headless check that never sets it hears everything as before. The menus (Interface) and the heartbeat (Body) are never hushed.
const LOAD_BUSES := ["Wind", "Surf", "Foley", "Nature", "Weather"]
const LOAD_BUS_DB := -60.0
const LOAD_FADE_S := 2.0
var loading: bool = false
var _load_hush: float = 0.0       # 1 silent .. 0 full, eased toward 0 over LOAD_FADE_S once loading ends
var _load_applied: float = 0.0


func _apply_buses() -> void:
	var shares: Dictionary = {
		"Master": float(levels["master"]) * float(VOLUME_STEPS[volume_index]),
		"Foley": float(levels["effects"]) * float(mix_level["steps"]),
		"Wind": float(levels["ambient"]) * float(mix_level["wind"]),
		"Surf": float(levels["ambient"]) * float(mix_level["surf"]),
		"Nature": float(levels["ambient"]) * float(mix_level["nature"]),
		"Weather": float(levels["ambient"]) * float(mix_level["nature"]),
		"Interface": float(levels["interface"]),
		"Inner": float(levels["voice"]) * INNER_SHARE,   # the bus exists once inner_voice_sounds.gd setup has run
		"Body": float(levels["effects"]) * float(mix_level["steps"]),
		"Music": float(levels["music"]),   # the bus exists once the menu music has played (title_music.gd); skipped below when it does not
	}

	for bus_name in shares:
		var index: int = AudioServer.get_bus_index(bus_name)

		if index >= 0:
			var share: float = shares[bus_name]
			AudioServer.set_bus_mute(index, share <= 0.001)
			AudioServer.set_bus_volume_db(index, linear_to_db(maxf(share, 0.001)) + float(SNOW_HUSH_BUS_DB.get(bus_name, 0.0)) * _hush_applied + (FAINT_BUS_DB if bus_name in FAINT_BUSES else 0.0) * _faint_applied + (LOAD_BUS_DB if bus_name in LOAD_BUSES else 0.0) * _load_applied)


# Sound files are loaded the first time a layer needs them, which cost 5 to 20 ms frames (first rain, first
# creak). After the first WARM_START_SEC the common ones are loaded one per frame instead.
const WARM_START_SEC := 3.0
const EARLY_STEP_SURFACES := ["grass", "dirt", "leaves", "grass_tall", "bushes", "stone", "gravel", "sand", "mud", "water"]   # grounds met in the first half hour (spawn is a forest pond shore)
var _warm: Array = []                   # [module, name] still to load
var _warm_wait: float = 0.0


func _build_warm_list() -> void:
	for event in ambient.EVENTS:
		_warm.append([ambient, str(event["name"])])

	for kind in water.KINDS:
		_warm.append([water, str(water.KINDS[kind]["file"])])

	for tool in hits.TOOLS:
		for material in hits.MATERIALS:
			_warm.append([hits, "hit_%s_%s" % [tool, material]])

	for sound_name in ["fire_small", "fire_large", "fire_rain", "fire_light", "fire_out"]:
		_warm.append([fire, sound_name])

	for sound_name in ["flame_torch", "flame_lantern"]:
		_warm.append([flame, sound_name])

	for sound_name in ["tree_crash", "stump_chips"]:
		_warm.append([trees, sound_name])

	for sound_name in ["item_pickup", "item_drop", "inv_open", "inv_close", "item_swap", "craft_done"]:
		_warm.append([itemfx, sound_name])

	for sound_name in ["water_brook", "water_river", "water_pond"]:
		_warm.append([cavewater, sound_name])         # the spring cave loops load in the background like every other sound, not as the player walks in

	# The sounds of the first minutes (audio lag review, Dave 3 Nov 2026) go to the FRONT of the list: the first steps on each ground, picking plants, the craft
	# work sounds and cues, eating and drinking, the stance cues. Each loads on first use otherwise, a 5 to 20 ms hitch at the moment the player first walks, picks or crafts.
	var early: Array = []

	for surface in EARLY_STEP_SURFACES:
		for foot in ["left", "right"]:
			early.append([self, "step_%s_%s" % [surface, foot]])

	for sound_name in ["pick_pluck", "pick_pull", "pick_snap", "pick_snip", "pick_twist", "plant_rustle_leaves", "plant_rustle_reeds"]:
		early.append([harvestfx, sound_name])

	for sound_name in ["craft_start", "craft_twine", "craft_knap", "craft_bind", "craft_carve", "craft_stack", "craft_pound", "craft_wrap", "item_reject", "hotbar_tick", "drink_gulp"]:
		early.append([itemfx, sound_name])

	for slot in ["bed_forest_day", "bed_night", "bed_crickets", "bed_surf", "bed_forest_winter"]:
		early.append([ambience, slot])

	_warm = early + _warm


# Loads the sounds in the warm list one entry at a time, never more than one entry per WARM_GAP_SEC, so ~80 files (each about 30 ms, and several variants per entry)
# are spread over seconds instead of landing on consecutive frames (31 Oct 2026: on a loaded PC consecutive loads starved the main thread and tripped the 15 s
# hung-watchdog). An entry that took longer than WARM_SLOW_MS makes the next wait four times as long.
const WARM_GAP_SEC := 0.15
const WARM_SLOW_MS := 40
var _warm_gap: float = 0.0


func _warm_one(delta: float) -> void:
	_warm_wait += delta
	_warm_gap -= delta

	if _warm_wait < WARM_START_SEC or _warm.is_empty() or _warm_gap > 0.0:
		return

	var entry: Array = _warm.pop_front()
	var begun: int = Time.get_ticks_msec()
	entry[0]._variants(entry[1])
	_warm_gap = WARM_GAP_SEC * (4.0 if Time.get_ticks_msec() - begun > WARM_SLOW_MS else 1.0)


func _load_settings() -> void:
	var file: ConfigFile = ConfigFile.new()

	if file.load(SETTINGS_PATH) == OK:
		for group in MIX_GROUPS:
			var old_step: int = clampi(SettingsRead.whole(file, "mixer", group, 0), 0, VOLUME_STEPS.size() - 1)   # the old 100/75/50/25/off steps
			mix_level[group] = clampf(SettingsRead.number(file, "mixer_level", group, VOLUME_STEPS[old_step]), 0.0, 1.0)

		for sound_name in levels:
			levels[sound_name] = clampf(SettingsRead.number(file, "levels", sound_name, 1.0), 0.0, 1.0)

	_apply_buses()


func _save_settings() -> void:
	var file: ConfigFile = ConfigFile.new()

	for group in MIX_GROUPS:
		file.set_value("mixer_level", group, float(mix_level[group]))

	for sound_name in levels:
		file.set_value("levels", sound_name, float(levels[sound_name]))

	file.save(SETTINGS_PATH)


# Tree trunks within `radius` metres (their colliders, which exist near the
# player): the shelter from the wind.
func _trunks_near(body: CharacterBody3D, radius: float) -> int:
	if _sphere == null:
		_sphere = PhysicsShapeQueryParameters3D.new()
		var shape: SphereShape3D = SphereShape3D.new()
		shape.radius = radius
		_sphere.shape = shape

	_sphere.transform = Transform3D(Basis.IDENTITY, body.global_position)
	_sphere.exclude = [body.get_rid()]
	var count: int = 0

	for hit in body.get_world_3d().direct_space_state.intersect_shape(_sphere, SHELTER_HITS):
		if hit["collider"] != null and hit["collider"].has_meta("species_ids"):
			count += 1

	return count


# What the rain falls on under the player, for the rain loops: "snow" when snow lies, "stone" on rock, a
# built stone, plank or path floor, "mud" on mud and soaked loose soil, "litter" on leaf litter, else "soft".
# The ground a rain drop near the player lands on, for rain_splashes.gd: stone, gravel, grass, dirt, sand, mud or litter;
# "" while snow lies (no drops).
func splash_ground(body: CharacterBody3D) -> String:
	if weather.ground_snow >= SNOW_COVER:
		return ""

	if floor_surface in ["slab", "plank", "path"]:
		return "stone"

	var feet: Vector3 = body.global_position - Vector3(0.0, FEET_M, 0.0)
	var soil: int = _ground_under(feet)

	if soil < 0 or soil >= Layout.MATERIAL_ROCK:
		return "stone"

	var surface_kind: String = str(SOIL_SURFACE.get(soil, "dirt"))

	if _rain_mud(feet, soil, surface_kind, body):
		return "mud"

	if surface_kind == "dirt" and _grass != null and _grass.grass_at(feet.x, feet.z, soil).x > 0.3:
		return "grass"

	return {"leaves": "litter", "stone": "stone", "sand": "sand", "gravel": "gravel"}.get(surface_kind, "dirt")


# Is the loose ground under the feet soaked mud for the rain sounds? True mud soil always; soaked dirt or leaves only where a puddle is drawn at the feet (puddles.gd water_under, RainAudio.is_mud).
# Without puddles (headless checks) soaked ground counts as standing water, as before. The puddle test reads nothing when no puddle is shown (BUG-004).
func _rain_mud(feet: Vector3, soil: int, surface_kind: String, body: CharacterBody3D) -> bool:
	var soaked: bool = weather.ground_wet >= RAIN_SOAK
	var standing: float = 0.0

	if surface_kind in ["dirt", "leaves"] and soaked:
		if puddles == null:
			standing = 1.0
		elif puddles.shown > 0.001:
			standing = puddles.water_under(feet, soil, body.get_floor_normal().y if body.is_on_floor() else 1.0)

	return RainAudio.is_mud(surface_kind, soaked, standing)


func rain_ground(body: CharacterBody3D) -> String:
	if weather.ground_snow >= SNOW_COVER:
		return "snow"

	if floor_surface in ["slab", "plank", "path"]:
		return "stone"

	var feet: Vector3 = body.global_position - Vector3(0.0, FEET_M, 0.0)
	var soil: int = _ground_under(feet)

	if soil < 0 or soil >= Layout.MATERIAL_ROCK:
		return "stone"

	var ground: String = str(SOIL_SURFACE.get(soil, "dirt"))

	if ground == "stone":
		return "stone"

	if _rain_mud(feet, soil, ground, body):
		return "mud"

	if ground == "leaves":
		return "litter"

	return "soft"


# 1.0 when the player stands under a tree's canopy, else 0.0 (owner 2026-10-20: any spot under a canopy
# counts, any tree): the shared Cover.at query (src/shared/cover.gd, tech/COVER_QUERY.md) on the flora's
# crown index. Rain, leaf drips and a dry ground all read this one function.
func under_cover(body: CharacterBody3D) -> float:
	if _flora == null or _flora.get("cover") == null:
		return 0.0

	return CoverScript.at(body.global_position, _flora.cover)


# The draw-material id under the soles: a soil id, MATERIAL_ROCK + rock id for
# bare rock, or -1 when the ground is not loaded.
func ground_at(feet: Vector3) -> int:
	return _ground_under(feet)


# The soil or rock id (CHANNEL_MATERIAL) at a point, -1 where the ground is not loaded.
func material_at(point: Vector3) -> int:
	_tool.channel = Layout.CHANNEL_MATERIAL
	var cell: Vector3i = Vector3i(point.floor())
	return _tool.get_voxel(cell) if _tool.is_area_editable(AABB(Vector3(cell), Vector3.ONE)) else -1


# The ore id (CHANNEL_RESOURCE) at a point, 0 when none.
func resource_at(point: Vector3) -> int:
	_tool.channel = Layout.CHANNEL_RESOURCE
	var cell: Vector3i = Vector3i(point.floor())
	return _tool.get_voxel(cell) if _tool.is_area_editable(AABB(Vector3(cell), Vector3.ONE)) else 0


# The water surface height above a point (NAN when there is no water there).
func water_level_at(point: Vector3) -> float:
	return _flora.water_surface_at(point.x, point.z)


# Water depth over the ground at a point by the shared WaterVolume rules (0 under MIN_DEPTH_M: a film is wet ground).
func water_depth_at(point: Vector3) -> float:
	var surface_kind: float = water_level_at(point)
	var ground: float = ground_below.call(point) if ground_below.is_valid() else NAN
	var depth: float = WaterVolume.depth(surface_kind, ground)
	return depth if depth >= WaterVolume.MIN_DEPTH_M else 0.0


# The ore id showing in the rock under the soles, 0 when none.
func _ore_under(feet: Vector3) -> int:
	_tool.channel = Layout.CHANNEL_RESOURCE

	for drop in [0.3, 0.8]:
		var cell: Vector3i = Vector3i((feet - Vector3(0.0, drop, 0.0)).floor())

		if _tool.is_area_editable(AABB(Vector3(cell), Vector3.ONE)):
			var ore: int = _tool.get_voxel(cell)

			if ore > 0:
				return ore

	return 0


func _ground_under(feet: Vector3) -> int:
	_tool.channel = Layout.CHANNEL_MATERIAL

	for drop in [0.3, 0.8]:
		var cell: Vector3i = Vector3i((feet - Vector3(0.0, drop, 0.0)).floor())

		if _tool.is_area_editable(AABB(Vector3(cell), Vector3.ONE)):
			return _tool.get_voxel(cell)

	return -1


# A shrub within reach of the feet (walking through a bush).
func _in_bush(feet: Vector3) -> bool:
	var id: int = _flora.species_near(feet, 0.9)
	return id >= 0 and int(_flora._species.get(id, {}).get("kind", -1)) == _flora.KIND_SHRUB


# Plays a variant of `name`; with `foot`, the foot's own set (name_left_N) when there is one.
func _play(sound_name: String, volume_db: float, pitch: float, foot: String = "") -> void:
	var list: Array = _variants(sound_name + "_" + foot) if foot != "" else []

	if list.is_empty():
		list = _variants(sound_name)

	if list.is_empty():
		return

	# A different variant from last time, so steps never repeat back to back.
	var pick: int = _rng.randi_range(0, list.size() - 1)

	if list.size() > 1 and pick == int(_last_variant.get(sound_name, -1)):
		pick = (pick + 1) % list.size()

	_last_variant[sound_name] = pick
	var voice: AudioStreamPlayer = _voices[_next_voice]
	_next_voice = (_next_voice + 1) % _voices.size()
	voice.stream = list[pick]
	voice.volume_db = volume_db
	voice.pitch_scale = pitch
	voice.play()


func _player(bus: String, sound_name: String) -> AudioStreamPlayer:
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.bus = bus
	var list: Array = _variants(sound_name)
	player.stream = list[0] if not list.is_empty() else null
	add_child(player)
	return player


# Every variant of a sound: name.ogg, or name_0.ogg, name_1.ogg ... Real
# recordings in assets/audio/recorded/ win over the generated ones in
# assets/audio/ (assets/audio/README.md says where to get them).
func _variants(sound_name: String) -> Array:
	if _streams.has(sound_name):
		return _streams[sound_name]

	var list: Array = _find(RECORDED_DIR, sound_name)

	if list.is_empty():
		list = _find(AUDIO_DIR, sound_name)

		if list.is_empty() and sound_name.begins_with("step_"):
			list = _find(FLOORS_DIR, sound_name)
	else:
		_recorded[sound_name] = true

	_streams[sound_name] = list
	return list


# "recorded" or "generated" for a loaded sound, for the last-sound line.
static func tag(stream: Resource) -> String:
	return "recorded" if stream != null and stream.resource_path.contains("/recorded/") else "generated"


static func _find(folder: String, sound_name: String) -> Array:
	var single: AudioStream = _load(folder, sound_name)

	if single != null:
		return [single]

	var list: Array = []

	while true:
		var stream: AudioStream = _load(folder, "%s_%d" % [sound_name, list.size()])

		if stream == null:
			break

		list.append(stream)

	return list


# The imported sound, or else straight from the file (headless runs have no imports).
# Takes name.ogg, or name.wav for a recording dropped in as it came.
# Memory audit (--load-all-sounds): loads one file the way a layer would, counting it against the cap.
func load_for_audit(folder: String, sound_name: String) -> AudioStream:
	return _load(folder, sound_name)


func audit_text() -> String:
	return "%.1f MB read from disk, %d refused (cap %d MB at %s)" % [float(loaded_bytes) / 1048576.0, refused_loads, int(preset["memory_mb"]), Presets.NAMES[tier]]


# Called with a text when a first load of a sound file took long (the crash report names it; set by the client). Dave 2026-10-21: audit of
# anything that could block the main thread: every sound is a prepared file read from disk, nothing is synthesized while playing.
static var slow_load: Callable = Callable()
const SLOW_LOAD_MS := 25


# Dave 3 Nov 2026: "sounds should always be async". Every sound file under assets/audio is requested on the loader's worker threads at
# start (prewarm), so a sound playing for the first time takes the ready stream from the cache instead of reading and decoding the
# file on the main thread mid-game. Walks the folders once at load time; exported builds list name.ogg.import / .remap, which are
# mapped back to the resource path.
const AUDIO_ROOT := "res://assets/audio/"
static var _prewarmed: Dictionary = {}       # path -> true once its threaded load was requested
static var warm_requested: int = 0
# Every clip path under AUDIO_ROOT, seen by the prewarm walk. Once it is built, a name with no file there (the name_0, name_1 ...
# probes of _find, the .wav try of every .ogg, the recorded/ try of every generated clip) is answered from it, without the
# ResourceLoader.exists / FileAccess.file_exists disk checks that each cost about a millisecond on a Windows disk (join lag, 4 Nov 2026).
static var _clip_index: Dictionary = {}
static var _clip_index_ready: bool = false


# Lag run 5 Nov: the walk cost 181 ms of the welcome frame (1123 clips). The client now starts it when it begins connecting,
# so the setup's call finds it done.
static var _walked: bool = false


static func prewarm(folder: String = AUDIO_ROOT) -> void:
	if folder == AUDIO_ROOT:
		if _walked:
			return

		_walked = true

	var dir: DirAccess = DirAccess.open(folder)

	if dir == null:
		return

	if folder == AUDIO_ROOT:
		_index_clips(dir, folder)

	for sub in dir.get_directories():
		if not sub.begins_with(".") and sub != "__pycache__":
			prewarm(folder + sub + "/")

	for file_name in dir.get_files():
		var clip_name: String = file_name.trim_suffix(".import").trim_suffix(".remap")

		if not (clip_name.ends_with(".ogg") or clip_name.ends_with(".wav")):
			continue

		var path: String = folder + clip_name

		if _prewarmed.has(path) or not ResourceLoader.exists(path):
			continue                                                 # headless runs without imports read the file on first use instead

		if ResourceLoader.load_threaded_request(path, "AudioStream", false, ResourceLoader.CACHE_MODE_REUSE) == OK:
			_prewarmed[path] = true
			warm_requested += 1


# Steve 5 Nov 2026 (Dave's PC lag run: "sound setup" 2.1 s of the join, weather 790, water 463, treewind 259, interior 179 ms): the setups read
# their loop clips on the main thread while the prewarm still had them queued. A loop player now gets its stream once that load is done
# (stream_later; update hands them out), so the join never waits on a sound file.
static var _later: Array = []               # [player, folders, sound name, getter (the layer's own _variants), loop]


# True while the prewarm's threaded load of this clip (name or name_0, in any of the folders) is still running.
static func still_loading(folders: Array, sound_name: String) -> bool:
	for folder in folders:
		for stem in [sound_name, sound_name + "_0"]:
			for extension in ["ogg", "wav"]:
				var path: String = "%s%s.%s" % [folder, stem, extension]

				if _prewarmed.has(path) and ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
					return true

	return false


# False only when the prewarm's index is built and holds no clip of this name (or name_0) in any of the folders.
static func clip_known(folders: Array, sound_name: String) -> bool:
	if not _clip_index_ready:
		return true

	for folder in folders:
		for stem in [sound_name, sound_name + "_0"]:
			for extension in ["ogg", "wav"]:
				if _clip_index.has("%s%s.%s" % [folder, stem, extension]):
					return true

	return false


# Gives the player the first clip of getter.call() now, or once the prewarm has loaded it. A layer skips a player whose stream is null.
static func stream_later(player: Node, folders: Array, sound_name: String, getter: Callable, loop: bool) -> void:
	if still_loading(folders, sound_name):
		_later.append([player, folders, sound_name, getter, loop])
	else:
		_give_stream(player, getter, loop)


static func _give_stream(player: Node, getter: Callable, loop: bool) -> void:
	if not is_instance_valid(player) or player.get("stream") != null:
		return

	var list: Array = getter.call()

	if list.is_empty():
		return

	var stream: AudioStream = list[0]

	if loop and stream is AudioStreamOggVorbis:
		stream.loop = true

	player.set("stream", stream)


static func _fill_later() -> void:
	if _later.is_empty():
		return

	var still: Array = []

	for item in _later:
		if not is_instance_valid(item[0]):
			continue

		if still_loading(item[1], item[2]):
			still.append(item)
		else:
			_give_stream(item[0], item[3], item[4])

	_later = still


static func _index_clips(dir: DirAccess, folder: String) -> void:
	_clip_index.clear()
	_index_folder(dir, folder)
	_clip_index_ready = true


static func _index_folder(dir: DirAccess, folder: String) -> void:
	for sub in dir.get_directories():
		if not sub.begins_with("."):
			var child: DirAccess = DirAccess.open(folder + sub + "/")

			if child != null:
				_index_folder(child, folder + sub + "/")

	for file_name in dir.get_files():
		var clip_name: String = file_name.trim_suffix(".import").trim_suffix(".remap")

		if clip_name.ends_with(".ogg") or clip_name.ends_with(".wav"):
			_clip_index[folder + clip_name] = true


# False only when the index is built and says no file of that path exists under AUDIO_ROOT.
static func might_exist(path: String) -> bool:
	return not _clip_index_ready or not path.begins_with(AUDIO_ROOT) or _clip_index.has(path)


static func _load(folder: String, sound_name: String) -> AudioStream:
	var started: int = Time.get_ticks_msec()
	var stream: AudioStream = _load_file(folder, sound_name)
	var took: int = Time.get_ticks_msec() - started

	if took >= SLOW_LOAD_MS and slow_load.is_valid():
		slow_load.call("SLOW AUDIO LOAD: %s%s took %d ms" % [folder, sound_name, took])

	return stream


static func _load_file(folder: String, sound_name: String) -> AudioStream:
	for extension in ["ogg", "wav"]:
		var path: String = folder + sound_name + "." + extension

		if not might_exist(path):
			continue

		if not _loaded_paths.has(path) and loaded_bytes >= memory_cap_bytes and (ResourceLoader.exists(path) or FileAccess.file_exists(path)):
			refused_loads += 1                                       # over the tier's memory budget
			return null

		if not _loaded_paths.has(path) and FileAccess.file_exists(path):
			_loaded_paths[path] = true
			var file: FileAccess = FileAccess.open(path, FileAccess.READ)

			if file != null:
				loaded_bytes += file.get_length()

		if _prewarmed.has(path):
			_prewarmed.erase(path)                                    # load_threaded_get may be called once per request

			# Steve 3 Nov 2026 (lag run #242: "welcome: sound setup" 6-10 s): load_threaded_get WAITS for the request's turn in the queue of
			# 1100 clips, and the setup asks for dozens. A plain load() of a clip still queued reads that one clip at once (a few ms; measured: 6 ms
			# against 613 ms for the last clip in the queue), after which load_threaded_get returns at once and frees the request.
			if ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_FAILED:
				if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
					load(path)

				var warmed: AudioStream = ResourceLoader.load_threaded_get(path) as AudioStream

				if warmed != null:
					return warmed

		if ResourceLoader.exists(path):
			var imported: AudioStream = load(path) as AudioStream

			if imported != null:
				return imported

		if FileAccess.file_exists(path):
			if extension == "ogg":
				return AudioStreamOggVorbis.load_from_file(path)
			return AudioStreamWAV.load_from_file(path)

	return null


static func _make_bus(sound_name: String) -> int:
	var index: int = AudioServer.get_bus_index(sound_name)

	if index >= 0:
		return index

	AudioServer.add_bus()
	index = AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, sound_name)
	AudioServer.set_bus_send(index, "Master")
	return index


# The buses and filters live in the audio server, which outlasts this scene.
func _exit_tree() -> void:
	for player in [_wind_low, _wind_gust] + _voices:
		player.stop()
		player.stream = null

	_streams.clear()
	_later.clear()

	AirBands.remove_all()
	Sound3D.remove_rear_buses()

	for sound_name in ["Wind", "Surf", "Foley", "Nature", "Weather", "World"]:
		var index: int = AudioServer.get_bus_index(sound_name)

		if index >= 0:
			AudioServer.remove_bus(index)

	for n in range(AudioServer.get_bus_effect_count(0) - 1, -1, -1):
		if AudioServer.get_bus_effect(0, n) == _muffle:
			AudioServer.remove_bus_effect(0, n)
