extends Node3D

# Grass near the player (client only, never stored or synced; DESIGN_IDEAS
# Section 4 "Grass"). The ground around the player is cut into square cells.
# Each cell finds the ground with downward rays against the terrain's own
# collision, keeps spots on grass-bearing soil that are gentle, dry and not
# covered by ore or rock, and draws a tuft there. Tufts sway in the wind, fade
# to nothing toward the edge, and are drawn as painted-texture cards in muted
# storybook greens tinted by the soil, in three layers (ground cover, short
# grass, tall grass patches). Cells are built a few rays per frame so walking never stalls.

const Layout := preload("res://src/worldgen/runtime/terrain_layout.gd")
const FreezeWatchScript := preload("res://src/debug/freeze_watch.gd")   # its printer: lines printed on a worker (D-LAG-1)
const TrampleScript := preload("res://src/client/grass_trample.gd")
const GroundMaterial := preload("res://src/client/ground_material.gd")
const NearWater := preload("res://src/shared/near_water_growth.gd")
const Probe := preload("res://src/debug/frame_probe.gd")   # "grass: <part>" splits of the client's "grass" (Jason/Steve 5 Nov 2026: #374 found no gain)
const Puddles := preload("res://src/client/puddles.gd")
const TrailCodec := preload("res://src/shared/trail_codec.gd")   # ROUTE_BLOCK_M, the side of a routes block
const TrailSigns := preload("res://src/client/trail_signs.gd")   # beds_for: the deer beds pressed into the run map
const CELL_M := 6.0
const PLAYER_CLEAR_M := 1.4              # grass within this of the local player is cut down to PLAYER_KEEP of its height (soft edge) so the feet show in third person
const PLAYER_KEEP := 0.4               # Dave 2 Nov QA: standing in grass looked like "a weird green carpet" (it was 0.12 of height, in first person too); now gentler and third person only
const PLUME_THIN := 0.2                  # share of the ground grass kept round the tall-grass patches
const SEASONS_FILE := "res://data/look/seasons.json"
const RAYS_PER_FRAME := 40
const FLUSH_USEC := 2500                 # group buffers are re-joined and uploaded for at most this long a frame (at least one group); the rest wait a frame
const BUILD_USEC := 5000                 # cells are built for at most this long a frame (at least one)
const LOOKAHEAD_S := 1.5                 # the scan is centred this many seconds of movement ahead
const JUMP_M := 20.0                     # moved farther than this in one frame: a teleport or respawn, not movement
const MAX_SCAN_SPEED := 30.0             # m/s: the lookahead never runs ahead of this speed
const RESCAN_MSEC := 800                 # the scan also repeats this often while some cell is unbuilt, to retry cells
const IDLE_RESCAN_MSEC := 8000           # and this often when every cell in reach is built
const RETRY_MSEC := 500
const MIN_SLOPE_Y := 0.58                # surface normal y; steeper is bare rock
const COVER_FROM := 0.14                 # slope (1 - normal y) where grass starts to thin
const COVER_TO := 0.42                   # slope where it is gone, except in patches and on ledges
# Depth under a crown is 0 at the drip line (the whole crown radius, the same disc as the rain shelter) and 1 at the trunk. Dave 2026-10-21:
# litter and bare ground reach the canopy distance, the grass fading out over the outer fifth so there is no sharp circle.
const CROWN_GRASS_FROM := 0.0            # grass starts thinning at the drip line
const CROWN_GRASS_TO := 0.22             # ... and is nearly gone (4 percent left) a fifth of the way in
const CROWN_LITTER_FROM := 0.0           # litter starts getting denser at the drip line
const CROWN_LITTER_TO := 0.3             # ... and reaches its full depth here
const LITTER_DEEP_LEAVES := 5.0          # leaf cards per sample at full depth, times the normal count
const LITTER_DEEP_TWIGS := 4.0           # twigs likewise
const RIM_DROP_M := 0.8                  # ground this much lower beside a blade means a hole edge (see _drop_beside)
const RIM_CLEAR_M := 0.9                 # no blades this close to the edge of a dug hole (they lean over it)
const SCENERY_PEBBLES := true            # owner (2026-10-21): pebbles are decoration (not pickable, not harvestable, like a voxel texture); they vanish when the ground under them is dug (ground_changed)
# Lush growth by water (Dave 9 Nov 2026, src/shared/near_water_growth.gd): `lush` is 1 at the water's edge, falling to 0 at LUSH_M.
const LUSH_M := NearWater.REACH_M  # normal growth from this far from the water's edge
const LUSH_THICK := 1.0          # cards added at the edge, as a share of the normal count (1: twice as thick)
const LUSH_TALL := 0.5           # blades this much taller at the edge (0.5: half again as tall)
const LUSH_STEP_M := 1.0         # the wet spots round a near cell are looked for this far apart (twice that for far cells)
const SHORT_SOIL_LIFT := 1.9    # short grass: soil thickness times at most this, capped at 1 (0.5 becomes 0.95, 0.3 becomes 0.57)

# Soil ids that carry grass, with how thick (0 to 1).
const GRASS_SOILS := {3: 0.9, 4: 0.5, 5: 1.0, 6: 0.7, 7: 1.0, 8: 0.6, 9: 0.6, Layout.MATERIAL_FEN: 0.3, Layout.MATERIAL_BOG: 0.12}   # 9 stony soil 0.3 -> 0.6 (Dave 9 Nov 2026: a stony hillside still grows grass, only thinner; flora/hillside_cover_note.md). Fen and bog (Dave 21 Nov 2026: wetlands must stand out, "no clean grass"): thin, sedgy; swamp mud none
const WET_GRASS_TINT := {Layout.MATERIAL_FEN: Color(0.34, 0.36, 0.16), Layout.MATERIAL_BOG: Color(0.45, 0.32, 0.16)}   # what is left of the grass on fen and bog: olive sedge, rusty-brown

# The three layers, from the ground up. "reach" is the share of the grass
# radius the layer is drawn to; "per_point" is how many cards per ground sample.
const LAYERS := [
	{"name": "cover", "texture": "ground_cover", "width": 0.6, "height": 0.0, "per_point": 6, "reach": 0.4, "quads": 0, "wind": 0.0, "backlight": 0.0},
	{"name": "short", "texture": "grass_short", "width": 0.8, "height": 0.7, "per_point": 16, "reach": 1.0, "quads": 2, "wind": 1.0, "backlight": 0.0},
	{"name": "tall", "texture": "grass_tall", "width": 0.7, "height": 0.95, "per_point": 6, "reach": 1.0, "quads": 2, "wind": 1.4, "backlight": 0.35},
	# Forest floor under tree crowns (look only, nothing is stored, synced or pickable; section 24 of
	# ART_DIRECTION.md): fallen leaves and dead branches. Drawn within litter_m of the player.
	{"name": "leaves", "texture": "litter", "width": 0.9, "height": 0.0, "per_point": 2, "reach": 1.0, "quads": 0, "wind": 0.0, "backlight": 0.0, "litter": true},
	{"name": "branches", "texture": "", "width": 1.0, "height": 0.0, "per_point": 0.35, "reach": 1.0, "quads": 0, "wind": 0.0, "backlight": 0.0, "litter": true, "branch": true},
	# Shore (ART_DIRECTION.md section 26): pebbles on the banks and on the shallow bed seen through clear
	# water, and reeds where still water meets the land. Drawn within shore_m of the player.
	{"name": "pebbles", "texture": "", "width": 1.0, "height": 0.0, "per_point": 4, "reach": 1.0, "quads": 0, "wind": 0.0, "backlight": 0.0, "shore": true, "pebble": true},
	# Beach scenery (Kathleen, 2026-10-31; look only like the pebbles): scallop and cockle shells on the dry strand and a tangle of seaweed wrack at the tide line.
	{"name": "shells", "texture": "", "width": 1.0, "height": 0.0, "per_point": 0.5, "reach": 1.0, "quads": 0, "wind": 0.0, "backlight": 0.0, "shore": true, "pebble": true, "shell": true},
	{"name": "wrack", "texture": "", "width": 1.0, "height": 0.0, "per_point": 0.35, "reach": 1.0, "quads": 0, "wind": 0.0, "backlight": 0.0, "shore": true, "pebble": true, "wrack": true},
	{"name": "reeds", "texture": "grass_tall", "width": 0.5, "height": 1.5, "per_point": 0.8, "reach": 1.0, "quads": 3, "wind": 1.0, "backlight": 0.35, "shore": true, "reed": true},
	# Boulders (section 31): granite lumps on slopes, mossy on top and on their north side, clustered
	# at the base of slopes and along banks. Drawn within shore_m with the shore layers.
	{"name": "boulders", "texture": "", "width": 1.0, "height": 0.0, "per_point": 0.1, "reach": 1.0, "quads": 0, "wind": 0.0, "backlight": 0.0, "shore": true, "boulder": true},
]
# Distance bands (owner, 2026-10-20: grass 3 ft tall and everywhere, visible tens of metres out). A cell is
# built at one of three levels of detail by its distance from the player and rebuilt, the old cards swapped
# for the new in the same frame, when the player moves it into another band: 0 full samples, 1 half the
# samples per side with cards 1.5 times as wide, 2 two samples per side with cards 2.1 times as wide (no
# ground-cover cards beyond band 0).
const LOD_SCALE := [1.0, 2.0, 3.0, 4.0]       # card width by band: near, middle, far, very far (reach beyond 50 m)
const LOD_SCALE_SHORT := [1.0, 1.5, 2.1, 2.1] # the Low tier (reach 40 m)
const BAND_SHARE := [1.0, 1.0, 1.0, 1.0]      # cards built per band beyond 50 m: all of them now; the thinning is a smooth gradient in the shader (data/look/grass_far.json, Dave 3 Nov), not a step per band
const TALL_MAX_LOD := 2                       # tall grass (meadow patches) is not built in the very far band; the shader fades it out by 80 percent of the radius
const FAR_CONFIG := "res://data/look/grass_far.json"
const WORN_CONFIG := "res://data/look/worn_earth.json"   # worn earth on bare ground (TR-14), drawn by the ground shader from the run map
var fade_start_share: float = 0.5            # THE setting (grass_far.json): the thinning starts at this share of the grass radius
var far_share: float = 0.3                   # share of the grass cards kept at the edge
var tall_far_share: float = 0.0              # share of the tall grass kept at 80 percent of the radius
const NEAR_END_MIN := 14.0
const NEAR_END_MAX := 20.0
const CLOSURE_OFFSETS := [Vector2(0.0, 0.0), Vector2(4.0, 0.0), Vector2(-4.0, 0.0), Vector2(0.0, 4.0), Vector2(0.0, -4.0), Vector2(3.0, 3.0), Vector2(-3.0, -3.0)]
const LOD_HYSTERESIS_M := 3.0
const GRASS_LAYERS := 3                  # the first layers are grass; then forest litter, then the shore
const LITTER_END := 5                    # layers GRASS_LAYERS to LITTER_END - 1 are litter, the rest shore

# Dead branches: a thin weathered stick with one side twig, lying along x from 0 to 1.
const BRANCH_SHADER := """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
uniform float fade_start = 12.0;
uniform float fade_end = 18.0;
varying vec3 wood;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float fade = 1.0 - smoothstep(fade_start, fade_end, length(wp - CAMERA_POSITION_WORLD));
	VERTEX *= fade;
	wood = INSTANCE_CUSTOM.rgb;
}

void fragment() {
	ALBEDO = wood;
	ROUGHNESS = 1.0;
}
"""

# Boulders: grey granite with moss on the tops and the north side (north is -z); custom a is how mossy
# this rock is (damp ground, shade), custom rgb the stone colour.
const BOULDER_SHADER := """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
uniform float fade_start = 12.0;
uniform float fade_end = 18.0;
uniform vec3 moss_color : source_color = vec3(0.17, 0.27, 0.10);
varying vec3 stone;
varying vec3 world_normal;
varying float mossy;
varying vec3 world_pos;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float fade = 1.0 - smoothstep(fade_start, fade_end, length(wp - CAMERA_POSITION_WORLD));
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	VERTEX *= fade;
	stone = INSTANCE_CUSTOM.rgb;
	mossy = INSTANCE_CUSTOM.a;
	world_pos = wp;
}

void fragment() {
	// Mottle the stone with a soft pattern and lay moss where the face looks up or north, in patches.
	float mottle = 0.5 + 0.25 * sin(world_pos.x * 5.3 + world_pos.z * 3.1) * sin(world_pos.y * 7.7 + world_pos.x * 2.3) + 0.25 * sin(world_pos.z * 11.0 - world_pos.y * 4.0);
	float up = clamp(world_normal.y * 1.1, 0.0, 1.0);
	float north = clamp(-world_normal.z * 0.9, 0.0, 1.0);
	float moss = max(up, north * 0.7) * mossy * (0.6 + 0.8 * mottle);
	moss = smoothstep(0.2, 0.55, moss);
	ALBEDO = mix(stone * (0.85 + 0.3 * mottle), moss_color * (0.8 + 0.4 * mottle), moss);
	ROUGHNESS = 1.0;
}
"""

const SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
uniform sampler2D blades : source_color, filter_linear_mipmap, repeat_disable;
uniform float fade_start = 20.0;
uniform float fade_end = 30.0;
uniform float wind_strength = 0.12;
uniform float backlight = 0.0;
uniform sampler2D trample : filter_nearest, repeat_enable, hint_default_black;   // where the grass was trodden (grass_trample.gd)
uniform float trample_now = 0.0;
uniform sampler2D trail_map : filter_linear, repeat_enable, hint_default_black;   // worn game trails, R = strength, 4 m texels over 1024 m (set_trail_block)
uniform float trail_draw = 0.25;
uniform sampler2D run_map : filter_linear, repeat_disable, hint_default_black;   // trails between animal places, matted (set_trail_routes), RUN_TEXELS of RUN_TEXEL_M
uniform vec2 run_origin = vec2(0.0);    // the run map's south-west corner, world x, z
uniform float run_size = 128.0;         // metres it covers
uniform float run_flat = 1.0;           // 0 with the trails switched off
uniform float run_press = 0.6;          // a trail presses harder than one fresh footstep: this share of what the trample leaves stands goes too (worn_earth.json grass_press)
uniform float run_pale = 0.35;          // and the matted blades show paler, the straw of their undersides (worn_earth.json grass_pale)
uniform float recover_s = 300.0;        // data/look/grass_trample.json
uniform float trample_squash = 0.75;
uniform vec3 season_tint = vec3(1.0);   // data/look/seasons.json ground.grass tint_rgb for the season (set_season)
uniform float thin_start = 1.0e9;       // metres: grass thins from here (grass_far.json, set_radius)
uniform float thin_end = 2.0e9;
uniform float thin_min = 1.0;           // share of the cards kept at thin_end
uniform float season_blades = 1.0;      // share of blades kept (hashed per cell): winter thins the grass
uniform float trunk_squash = 0.2;       // the share of its height grass keeps under a trunk
uniform vec4 trunk_a[8];                // felled trunks near: start x, z, end x, z
uniform vec4 trunk_b[8];                // start radius, end radius, margin, edge softness (zero radius = unused)
uniform vec4 player_clear = vec4(0.0);  // the local player: x, z, clear radius, share of height kept inside it (radius 0 = off): the feet stay in view in third person
varying vec3 blade_color;
varying float tip;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float reach = length(wp - CAMERA_POSITION_WORLD);
	float fade = 1.0 - smoothstep(fade_start, fade_end, reach);
	tip = 1.0 - UV.y;
	float gust = sin(TIME * 1.7 + wp.x * 0.35 + wp.z * 0.21) + 0.5 * sin(TIME * 3.1 + wp.x * 0.9 + wp.z * 0.6);
	VERTEX.x += gust * wind_strength * tip * tip;
	VERTEX.z += gust * wind_strength * 0.5 * tip * tip;
	// Trodden grass lies down by how recently it was trodden and rises again over five minutes.
	vec4 trod = textureLod(trample, MODEL_MATRIX[3].xz / 256.0, 0.0);
	float flat_down = 0.0;
	if (trod.b > 0.5) {
		float age = mod(trample_now - (trod.r * 255.0 + trod.g * 255.0 * 256.0) + 65536.0, 65536.0);
		// Stays down most of the time (so the trail reads) and stands back up smoothly, fully only after recover_s.
		float q = clamp(age / recover_s, 0.0, 1.0);
		flat_down = 1.0 - q * q;
	}
	// Trails between animal places (Dave 22 Nov 2026): the grass on a run or a deer trail lies matted, as where someone walked, and stays so.
	vec2 run_uv = (MODEL_MATRIX[3].xz - run_origin) / run_size;
	float run = 0.0;
	if (run_uv.x > 0.0 && run_uv.y > 0.0 && run_uv.x < 1.0 && run_uv.y < 1.0) {
		run = textureLod(run_map, run_uv, 0.0).r * run_flat;
		flat_down = max(flat_down, run);
	}
	VERTEX.y *= 1.0 - trample_squash * flat_down;
	// Dave 23 Nov 2026 "making game trails actually visible": a trail lies flatter than a footstep and shows paler, so the line reads from standing.
	VERTEX.y *= 1.0 - run_press * run;
	// Game trails (Dave 2026-10-21): where animals pass again and again the grass grows low and thin and a little paler.
	float worn = smoothstep(trail_draw, trail_draw + 0.35, textureLod(trail_map, MODEL_MATRIX[3].xz / 1024.0, 0.0).r);
	VERTEX.y *= 1.0 - 0.6 * worn;
	// A felled trunk presses the grass flat under it and along both sides, soft at the edge (Dave 2026-10-21).
	vec2 root_xz = MODEL_MATRIX[3].xz;
	float pressed = 0.0;
	float inside = 0.0;
	for (int i = 0; i < 8; i++) {
		if (trunk_b[i].x > 0.0) {
			vec2 a = trunk_a[i].xy;
			vec2 ab = trunk_a[i].zw - a;
			float along = clamp(dot(root_xz - a, ab) / max(dot(ab, ab), 0.0001), 0.0, 1.0);
			float d = length(root_xz - (a + ab * along));
			float reach = mix(trunk_b[i].x, trunk_b[i].y, along) + trunk_b[i].z;
			pressed = max(pressed, 1.0 - smoothstep(reach, reach + trunk_b[i].w, d));
			float body = mix(trunk_b[i].x, trunk_b[i].y, along);
			inside = max(inside, 1.0 - smoothstep(body * 0.8, body * 1.15 + 0.15, d));   // no blade grows out of the log itself
		}
	}
	VERTEX.y *= mix(1.0, trunk_squash, pressed);
	VERTEX.y *= mix(player_clear.w, 1.0, clamp(smoothstep(player_clear.z * 0.4, max(player_clear.z, 0.001), length(root_xz - player_clear.xy)) + step(player_clear.z, 0.0), 0.0, 1.0));
	VERTEX *= 1.0 - inside;
	VERTEX *= fade;
	VERTEX *= step(fract(sin(dot(root_xz, vec2(12.9898, 78.233))) * 43758.5453), season_blades);
	// Far grass thins out smoothly (Dave 3 Nov).
	// The cards were already cut when the cell was built, with the share INSTANCE_CUSTOM.a (1 for a near card). The cut is only ever finer here:
	// a card is kept while its number is below the share left at this distance relative to the share it was built with.
	float share_now = mix(1.0, thin_min, smoothstep(thin_start, thin_end, reach));
	float ratio = mix(1.0, share_now / max(INSTANCE_CUSTOM.a, 0.001), step(thin_min, 0.9999));
	VERTEX *= step(fract(sin(dot(root_xz, vec2(39.3468, 11.135))) * 24634.6345), ratio);
	blade_color = mix(INSTANCE_CUSTOM.rgb, INSTANCE_CUSTOM.rgb * 0.85 + vec3(0.1, 0.085, 0.04), 0.7 * worn) * (1.0 - 0.12 * flat_down);
	blade_color = mix(blade_color, blade_color * 0.7 + vec3(0.17, 0.15, 0.08), run_pale * run);
}

void fragment() {
	vec4 t = texture(blades, UV);
	if (t.a < 0.5) {
		discard;
	}
	// Light every card as if it faced up, front or back, so the ground's lighting carries over.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	// The painted card already shades root to tip; a little more here, and light that shows through the blades.
	ALBEDO = t.rgb * blade_color * season_tint * mix(0.85, 1.05, tip);
	BACKLIGHT = ALBEDO * backlight;
	ROUGHNESS = 1.0;
}
"""

var radius_m: float = 30.0
var _season_table: Dictionary = {}
var _season: String = ""                  # the season the blades were last tinted for (set_season)
var season_tint: Vector3 = Vector3.ONE     # that season's tint_rgb
var ground_season: Vector4 = Vector4(1.0, 1.0, 1.0, 0.0)   # what the client sends the ground (ground_season_tint): tint_rgb and ground_straw, so grassy ground matches the blades
var _near_end: float = 14.0               # band limits in metres (set_radius): near, middle, far, very far
var _mid_end: float = 26.0
var _far_end: float = 40.0                # the very far band starts here and runs to radius_m
var points_per_side: int = 4
var density: float = 1.0                 # share of each layer's per_point cards drawn (quality)
var tufts: int = 0                       # cards drawn now
var cells_built: int = 0
var cleared: Array = []                  # Vector3 spots of placed items: no grass or litter within clear_m (set_cleared)
var clear_m: float = 5.0
var clear_edge_m: float = 1.5
var trunks: Array = []                   # felled trunks lying on the grass: [ax, az, bx, bz, radius at a, radius at b] (set_trunks)
var trunk_margin_m: float = 0.3
var _trunk_msec: int = -1
var bare: Dictionary = {}                # trodden path patches: bucket (2 m) -> [[spot, bare radius, edge], ...]; no blade grows inside BARE_M of one (set_bare)
var bare_spots: Array = []
const BARE_M := 0.6                     # no blade inside this of a path patch
const BARE_EDGE_M := 1.1                # thinning out to here, where the drawn brown fades away (it is fully gone by 1.25 m)
const BARE_BUCKET_M := 2.0
const ROAD_BARE_M := 3.0                # a surveyed road's patch: no blade inside this (its 1 m half width and 2 m either side, Dave 17 Nov 2026; PROVISIONAL SV-4)
const ROAD_BARE_EDGE_M := 3.4           # thinning out to here
var bare_wide: Dictionary = {}           # every bare spot -> true when it is a road's (ROAD_BARE_M round it)
var third_person: bool = false          # set by the client: only then is the grass lowered round the player
const TRUNK_EDGE_M := 0.45             # how far past the margin the pressed grass rises back
var trunk_squash: float = 0.2           # a blade under or beside a trunk keeps this share of its height
var litter_m: float = 0.0                # forest litter drawn this far (0 off), set by the client per quality
var litter_density: float = 0.0          # share of each litter layer's per_point drawn
var litter_cap: int = 1 << 30            # hard limit on leaf cards and branches drawn at once (Technical direction: Low 3k, Medium 20k, High 40k, Ultra 60k)
var litter_cards: int = 0                # leaf cards and branches drawn now
var shore_m: float = 0.0                 # pebbles and reeds drawn this far (0 off)
var shore_density: float = 0.0
var shore_cards: int = 0                 # pebbles and reeds drawn now

var _terrain: Node3D
var _trample = null                      # GrassTrample: where the grass is trodden down
const TRAIL_CELLS := 256                 # the trail map: 256 cells of 4 m, wrapping (1024 m); blocks are 64 cells (256 m)
const TRAIL_BLOCK := 64
const TRAIL_CONFIG := "res://data/animals/trails.json"
var _trail_blocks: Dictionary = {}       # Vector2i block -> {cell index: strength 0..1}, as the server sent them
var _trail_image: Image = null
var _trail_texture: ImageTexture = null
var _trail_block: Vector2i = Vector2i(1 << 30, 0)   # the player's block when the map was last built
var _trail_dirty: bool = false
var _trails_on: bool = true
var _trail_draw: float = 0.25
var _trail_msec: int = 0
var _trail_mult: float = 1.0
const RUN_TEXELS := 256                  # the run map: 256 texels of 0.5 m round the player (128 m; the near grass reaches about 30 m)
const RUN_TEXEL_M := 0.5
const RUN_WIDTH_M := [0.8, 1.2]           # a rabbit run, a deer trail (trail_codec.gd route kinds; TR-5): as wide as a walked path (trample 1.6 m), so a line reads through the tufts
const RUN_FADE_M := 0.5                    # the matting fades out over this past the half width
var _bed_cfg: Dictionary = {}              # data/look/trail_signs.json, read once: the deer beds' count, spread and size
const RUN_MOVE_M := 16.0                 # the map is laid again round the player after this walk
var _run_logged: String = ""         # the last "grass runs:" line, so it is printed only when it changes
var _run_log_msec: int = 0          # and at most once in 10 s
var _run_stamps: Dictionary = {}     # route kind -> its stamp (_run_stamp)
var _run_routes: Dictionary = {}         # Vector2i block -> [[kind, PackedVector2Array world x, z], ...], as the server sent them
var _run_image: Image = null
var _run_texture: ImageTexture = null
var _run_origin: Vector2 = Vector2(INF, INF)
var _ground_material: ShaderMaterial = null   # the terrain's ground material, for worn earth (set_ground_material)
var _run_laid: bool = false                   # a route has been laid on the run map at least once (worn earth binds after that)
var _run_laid_origin: Vector2 = Vector2.ZERO  # the corner the run map texture was last laid at
var _worn_cfg: Dictionary = {}
var _run_dirty: bool = false
var _sign_patches: Array = []        # [[Vector2 spot, radius m], ...] round the trail signs (set_sign_patches), pressed like the beds
var _run_msec: int = 0
var _flora
var _tables
var brook_spots: Callable = Callable()   # (x0, z0, x1, z1) -> PackedFloat32Array of (x, z, NAN): the record brooks and spring heads in the box (terrain_client)
var _brook_half: float = 1.5             # data/water/riparian.json brook_half_m: a brook spot is water this far round it
var _grass_under: float = 0.05           # riparian.json grass_under_m: grass grows to this far under the drawn water's surface
var _soil_color: Dictionary = {}         # soil id -> Color
var _meshes: Array = []                  # one card mesh per layer
var _materials: Array = []               # one material per layer
var _patch := FastNoiseLite.new()        # where tall grass grows
var _tint := FastNoiseLite.new()         # greener and yellower patches
var _cover := FastNoiseLite.new()        # breaks the grass up into patches on slopes
var _cells: Dictionary = {}              # Vector2i -> {"cell", "bufs" (layer -> card buffer), "retry", "busy", "built", "count"}
var merge_cells: int = 2                 # cells per side drawn by one MultiMesh per layer (set_merge): fewer draw calls (TD audit 2026-10-21)
var draw_nodes: int = 0                  # MultiMesh nodes drawn now
var _groups: Dictionary = {}             # Vector2i group -> {layer: MultiMeshInstance3D}
var _dirty: Dictionary = {}              # groups whose cards changed this frame (rebuilt once at the end of update)
var _pending: Array = []                 # cells waiting for rays, nearest first
var _scan_cell: Vector2i = Vector2i(1 << 30, 1 << 30)
var _scan_msec: int = 0
var _scan_active: bool = false           # a scan of the cells in reach is in progress (rows of cells a frame)
var _scan_row: int = 0
var _scan_cx: int = 0
var _scan_cz: int = 0
var _scan_span: int = 0
var _scan_at: Vector2 = Vector2.ZERO
var _scan_extra: float = 0.0
var _next_rescan: int = 0                 # msec: when the next scan is due without the player changing cell (when a waiting cell's retry falls due)
var _scan_next: int = 1 << 60
var _scan_now: int = 0
# Dave 4 Nov 2026 (build 826, "these rocks are floating in the air above a cave opening"): a cell's rays can land on the coarse ground collision that comes
# first while the ground loads (a coarse level has no cave mouths and fills a narrow gully), and the pebbles, litter and grass laid on it then hung in the
# air once the fine ground arrived, because a cell was only built again when the player came nearer or someone dug. Each new cell keeps a few of its
# ground hits and casts them again a little later (CHECK_TIMES); where the ground has moved the cell is built again from the new ground.
const ROOF_CHECK_M := 14.0                # rock or a roof this close above a cell's ground means it is a cave or a room: no grass or litter there
const CHECK_PROBES := 5                  # ground hits kept per cell
const CHECK_TIMES := [1500, 3000, 6000, 12000, 24000, 48000]   # ms after the build (and after each check) that the hits are cast again
# BUG-006 (BUGLIST-001): grass built on the coarse ground collision (LOD 1 and 2, 2 m and 4 m blocks) beyond the fine ground's reach was only looked at again
# in the first 94.5 s after its build (CHECK_TIMES are gaps: checks at 1.5, 4.5, 10.5, 22.5, 46.5 and 94.5 s), so a cell that waited longer dropped or rose
# in one jump when the player came near and a rebuild read the fine ground. A built cell is now also looked at again, on this ladder of gaps, the first
# time the player comes within FINE_GROUND_M of it. VoxelLodTerrain's lod_distance is not set in terrain_client.gd, so the fine level reaches the module's
# default (48 m, unverified on the PC); the ring is 56 m, so the checks (1, 4 and 12 s after crossing) land when the cell reaches 48 m at a run (about
# 1 s), a jog (about 1.5 s) and a walk (4 to 5 s), with the last one catching late blocks. Cost stays under CHECK_CELLS_PER_FRAME / CHECK_USEC.
const FINE_GROUND_M := 56.0
const FINE_CHECK_TIMES := [1000, 3000, 8000]
const CHECK_MOVE_M := 0.35               # a hit this far from its old height means the ground under the cell changed
const CHECK_CELLS_PER_FRAME := 3
const CHECK_USEC := 300                    # and at most this long a frame (Steve 5 Nov 2026, PC lag run #402: the check rays were still 0.81 ms a frame, the biggest grass part)
var _checks: Array = []                  # [cell, due msec, check number, ladder (CHECK_TIMES or FINE_CHECK_TIMES)]
# The earliest due time in _checks once a full pass has seen them all (0: not known, look). Steve 5 Nov 2026 (Dave's PC lag run, #401): "grass: check
# ground" was 56% of the grass time, 1.07 ms every frame, walking the whole list (thousands of cells) to find the few due ones.
var _checks_due: int = 0
# Where the last cut-short look stopped, and the earliest due time seen so far in this pass (22 Nov 2026, cloud lag run: "grass: check ground"
# 0.76 ms a frame on average and 94 ms worst. A look cut short by the cap began again at the start, walking every not-due cell before it
# reached the due ones, and the first cell's walk had no time cap at all). A look now goes on from where the last one stopped.
var _check_at: int = 0
var _check_pass_due: int = 0x7fffffffffffffff
var _scan_keep: Dictionary = {}
const SCAN_ROWS_PER_FRAME := 4
var _center: Vector3 = Vector3.ZERO
var _dug: Dictionary = {}                # cell -> [[centre Vector3, radius]] of digs touching it: no blade where a hit lies in a dug hollow or its mouth
var _edits: Array = []                   # [when msec, cells] ground changes waiting for their collision before cells are redrawn
var _last_position: Vector3 = Vector3.ZERO
var _last_msec: int = 0
var _velocity: Vector2 = Vector2.ZERO
var enabled: bool = true


func setup(terrain: Node3D, flora, tables) -> void:
	_terrain = terrain
	_flora = flora
	_tables = tables
	var riparian: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/water/riparian.json")) if FileAccess.file_exists("res://data/water/riparian.json") else null

	if typeof(riparian) == TYPE_DICTIONARY:
		_brook_half = float(riparian.get("brook_half_m", _brook_half))
		_grass_under = float(riparian.get("grass_under_m", _grass_under))

	for entry in tables.get_entries("soils"):
		var c: Array = entry["color"]
		_soil_color[int(entry["id"])] = Color(float(c[0]), float(c[1]), float(c[2]))

	_patch.seed = 41
	_patch.frequency = 0.035
	_tint.seed = 77
	_tint.frequency = 0.08
	_cover.seed = 113
	_cover.frequency = 0.45
	var shader: Shader = preload("res://src/client/shader_pool.gd").shared(SHADER)

	var branch_shader: Shader = preload("res://src/client/shader_pool.gd").shared(BRANCH_SHADER)

	var boulder_shader: Shader = preload("res://src/client/shader_pool.gd").shared(BOULDER_SHADER)

	for layer in LAYERS:
		if layer.get("boulder", false):
			_meshes.append(_make_boulder())
			var rock: ShaderMaterial = ShaderMaterial.new()
			rock.shader = boulder_shader
			_materials.append(rock)
			continue

		if layer.get("branch", false) or layer.get("pebble", false):
			_meshes.append(_make_branch() if layer.get("branch", false) else (_make_shell() if layer.get("shell", false) else (_make_wrack() if layer.get("wrack", false) else _make_pebble())))
			var wood: ShaderMaterial = ShaderMaterial.new()
			wood.shader = branch_shader
			_materials.append(wood)
			continue

		_meshes.append(_make_cards(float(layer["width"]), float(layer["height"]), int(layer["quads"])))
		var material: ShaderMaterial = ShaderMaterial.new()
		material.shader = shader
		material.set_shader_parameter("blades", _load_texture(str(layer["texture"])))
		material.set_shader_parameter("wind_strength", 0.12 * float(layer["wind"]))
		material.set_shader_parameter("backlight", float(layer["backlight"]))
		_materials.append(material)

	var far_cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string(FAR_CONFIG)) if FileAccess.file_exists(FAR_CONFIG) else null

	if far_cfg is Dictionary:
		fade_start_share = clampf(float(far_cfg.get("fade_start_share", 0.5)), 0.05, 0.95)
		far_share = clampf(float(far_cfg.get("far_share", 0.3)), 0.0, 1.0)
		tall_far_share = clampf(float(far_cfg.get("tall_far_share", 0.0)), 0.0, 1.0)

	_trample = TrampleScript.new()

	for n in range(_materials.size()):
		if not _is_solid(n):
			_materials[n].set_shader_parameter("trample", _trample.texture)
			_materials[n].set_shader_parameter("recover_s", _trample.recover_s)
			_materials[n].set_shader_parameter("trample_squash", _trample.squash)

	_trail_image = Image.create(TRAIL_CELLS, TRAIL_CELLS, false, Image.FORMAT_R8)
	_trail_texture = ImageTexture.create_from_image(_trail_image)
	var draw: float = _trail_draw
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TRAIL_CONFIG)) if FileAccess.file_exists(TRAIL_CONFIG) else null

	if parsed is Dictionary:
		draw = float(parsed.get("draw_threshold", 0.25))
		_trail_draw = draw

	_run_image = Image.create(RUN_TEXELS, RUN_TEXELS, false, Image.FORMAT_R8)
	_run_texture = ImageTexture.create_from_image(_run_image)

	for n in range(_materials.size()):
		if not _is_solid(n):
			_materials[n].set_shader_parameter("trail_map", _trail_texture)
			_materials[n].set_shader_parameter("trail_draw", draw)
			_materials[n].set_shader_parameter("run_map", _run_texture)
			_materials[n].set_shader_parameter("run_size", float(RUN_TEXELS) * RUN_TEXEL_M)
			_materials[n].set_shader_parameter("run_press", float(_worn_config().get("grass_press", 0.6)))
			_materials[n].set_shader_parameter("run_pale", float(_worn_config().get("grass_pale", 0.35)))

	set_radius(radius_m)


# One 256 m block of worn game trails from the server (protocol 65, net.trails_received): cells {index: strength 0..1}, index = x + z * 64
# from the block's south-west corner. Kept; the map is rebuilt from the blocks around the player (so a block far away never shows up
# again when the wrapped map comes round to it).
func set_trail_block(block_x: int, block_z: int, cells: Dictionary) -> void:
	_trail_blocks[Vector2i(block_x, block_z)] = cells
	_trail_dirty = true


# One block's trails between animal places (protocol 149, trail_codec.gd decode_routes): [[kind, world points], ...]. Kept per block;
# the run map is laid from the blocks round the player.
# The short, pale patches round the trail signs (trail_signs.gd patches_for: latrines, droppings, warrens), [[Vector2, radius m], ...].
func set_sign_patches(patches: Array) -> void:
	_sign_patches = patches
	_run_dirty = true


func set_trail_routes(block_x: int, block_z: int, routes: Array) -> void:
	_run_routes[Vector2i(block_x, block_z)] = routes
	_run_dirty = true

	if not routes.is_empty():
		# On a worker (lag lane 23 Nov 2026: in the PC standing plays each main-thread line here was followed by a 0.8-1.3 s freeze, D-LAG-1).
		FreezeWatchScript.printer.line("grass runs: block %d,%d came with %d routes" % [block_x, block_z, routes.size()])


# Lays the trails within the run map round the player: each route stepped every half metre (a texel), a footprint of the texels round each
# step (full on its middle, fading over RUN_FADE_M past the kind's half width, worked out once per kind) laid on the map, the stronger kept.
# About 150 m of trail in the window: a few hundred steps of 9 (run) to 13 (deer trail) writes, at most twice a second while it changes.
func _rebuild_runs(player: Vector3) -> void:
	var size: float = float(RUN_TEXELS) * RUN_TEXEL_M
	var centre: Vector2 = _run_origin + Vector2(size, size) * 0.5

	if _run_origin.x == INF or Vector2(player.x, player.z).distance_to(centre) > RUN_MOVE_M:
		_run_origin = (Vector2(player.x, player.z) - Vector2(size, size) * 0.5).snapped(Vector2(RUN_TEXEL_M, RUN_TEXEL_M))
		_run_dirty = true

	if not _run_dirty or Time.get_ticks_msec() < _run_msec:
		return

	_run_msec = Time.get_ticks_msec() + 500
	_run_dirty = false
	var data: PackedByteArray = PackedByteArray()
	data.resize(RUN_TEXELS * RUN_TEXELS)
	data.fill(0)
	var here: Vector2i = Vector2i(int(floor(player.x / TrailCodec.ROUTE_BLOCK_M)), int(floor(player.z / TrailCodec.ROUTE_BLOCK_M)))
	var window: Rect2 = Rect2(_run_origin, Vector2(size, size)).grow(2.0)
	var drawn: int = 0
	var texels: int = 0

	for key in _run_routes.keys():
		if absi(key.x - here.x) > 3 or absi(key.y - here.y) > 3:   # one block wider than the server forgets at (server_trails.gd updates_for): routes are sent once (protocol 158), so the client never drops a block the server still counts as sent
			_run_routes.erase(key)
			continue

		for route in _run_routes[key]:
			var footprint: PackedInt32Array = _run_stamp(clampi(int(route[0]), 0, RUN_WIDTH_M.size() - 1))
			var pts: PackedVector2Array = route[1]
			var last: int = -1
			drawn += 1

			for i in range(1, pts.size()):
				var a: Vector2 = pts[i - 1]
				var b: Vector2 = pts[i]

				if not window.has_point(a) and not window.has_point(b):
					continue

				var steps: int = maxi(int(ceil(a.distance_to(b) / RUN_TEXEL_M)), 1)

				for k in steps + 1:
					var p: Vector2 = a.lerp(b, float(k) / float(steps))
					var tx: int = int(floor((p.x - _run_origin.x) / RUN_TEXEL_M))
					var tz: int = int(floor((p.y - _run_origin.y) / RUN_TEXEL_M))

					if tx + tz * RUN_TEXELS == last:
						continue   # the same texel as the step before: its footprint is already laid

					last = tx + tz * RUN_TEXELS

					for e in range(0, footprint.size(), 3):
						var x: int = tx + footprint[e]
						var z: int = tz + footprint[e + 1]

						if x < 0 or z < 0 or x >= RUN_TEXELS or z >= RUN_TEXELS:
							continue

						var at: int = x + z * RUN_TEXELS

						if footprint[e + 2] > data[at]:
							texels += 1 if data[at] == 0 else 0
							data[at] = footprint[e + 2]

			if int(route[0]) == 1 and pts.size() >= 2 and window.has_point(pts[0]):
				texels += _press_beds(pts, data)

	texels += press_patches(_sign_patches, data, _run_origin)
	var line: String = "grass runs: %d routes near, %d texels matted (%.0f m2)" % [drawn, texels, float(texels) * RUN_TEXEL_M * RUN_TEXEL_M]

	if line != _run_logged and Time.get_ticks_msec() >= _run_log_msec:
		_run_logged = line
		_run_log_msec = Time.get_ticks_msec() + 10000
		FreezeWatchScript.printer.line(line + " round %.0f,%.0f" % [player.x, player.z])   # a lane confirms the runs reach the grass (at most one line in 10 s; on a worker, D-LAG-1)

	_run_image.set_data(RUN_TEXELS, RUN_TEXELS, false, Image.FORMAT_R8, data)
	_run_texture.update(_run_image)
	_run_laid_origin = _run_origin   # the corner the texture now holds (the ground gets this one, never a corner the map has not been laid at)
	_run_laid = _run_laid or texels > 0

	if _ground_material != null:
		GroundMaterial.put(_ground_material, "run_origin", _run_laid_origin)

	for n in range(_materials.size()):
		if not _is_solid(n):
			_materials[n].set_shader_parameter("run_origin", _run_origin)


# Round patches pressed into the run map, full inside and fading over the outer quarter, the stronger kept. Returns new texels.
static func press_patches(patches: Array, data: PackedByteArray, origin: Vector2) -> int:
	var added: int = 0

	for patch in patches:
		var centre: Vector2 = patch[0]
		var radius: float = float(patch[1])
		var span: int = int(ceil(radius / RUN_TEXEL_M)) + 1
		var tx0: int = int(floor((centre.x - origin.x) / RUN_TEXEL_M))
		var tz0: int = int(floor((centre.y - origin.y) / RUN_TEXEL_M))

		for dz in range(-span, span + 1):
			for dx in range(-span, span + 1):
				var x: int = tx0 + dx
				var z: int = tz0 + dz

				if x < 0 or z < 0 or x >= RUN_TEXELS or z >= RUN_TEXELS:
					continue

				var e: float = (origin + Vector2(float(x) + 0.5, float(z) + 0.5) * RUN_TEXEL_M).distance_to(centre) / radius
				var v: int = int(round(255.0 * (1.0 - smoothstep(0.75, 1.0, e))))
				var at: int = x + z * RUN_TEXELS

				if v > data[at]:
					added += 1 if data[at] == 0 else 0
					data[at] = v

	return added


# The beds by a deer trail's home (trail_signs.gd beds_for, the same spots the signs use) pressed into the run map as ovals of bed_size_m,
# full inside and fading over the last quarter: the grass lies flat there and the worn-earth ground bares the litter. Returns new texels.
func _press_beds(pts: PackedVector2Array, data: PackedByteArray) -> int:
	if _bed_cfg.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TrailSigns.CONFIG))
		_bed_cfg = parsed if parsed is Dictionary else {"bed_count": [0, 0]}

	return press_beds(pts, data, _run_origin, _bed_cfg)


# The ovals themselves, into a RUN_TEXELS square of RUN_TEXEL_M texels whose south-west corner is at origin (a test calls it directly).
static func press_beds(pts: PackedVector2Array, data: PackedByteArray, origin: Vector2, c: Dictionary) -> int:
	var size: Array = c.get("bed_size_m", [1.5, 0.8])
	var ax: float = float(size[0]) * 0.5
	var az: float = float(size[1]) * 0.5
	var added: int = 0

	for bed in TrailSigns.beds_for(pts[0], pts[1], c):
		var centre: Vector2 = bed[0]
		var along: Vector2 = Vector2(cos(float(bed[1])), sin(float(bed[1])))
		var span: int = int(ceil(ax / RUN_TEXEL_M)) + 1
		var tx0: int = int(floor((centre.x - origin.x) / RUN_TEXEL_M))
		var tz0: int = int(floor((centre.y - origin.y) / RUN_TEXEL_M))

		for dz in range(-span, span + 1):
			for dx in range(-span, span + 1):
				var x: int = tx0 + dx
				var z: int = tz0 + dz

				if x < 0 or z < 0 or x >= RUN_TEXELS or z >= RUN_TEXELS:
					continue

				var d: Vector2 = origin + Vector2(float(x) + 0.5, float(z) + 0.5) * RUN_TEXEL_M - centre
				var e: float = sqrt(pow(d.dot(along) / ax, 2.0) + pow(d.dot(along.orthogonal()) / az, 2.0))
				var v: int = int(round(255.0 * (1.0 - smoothstep(0.75, 1.0, e))))
				var at: int = x + z * RUN_TEXELS

				if v > data[at]:
					added += 1 if data[at] == 0 else 0
					data[at] = v

	return added


# The texels round a step for a route kind, as [dx, dz, value 1..255] triples: full within the half width, fading over RUN_FADE_M, measured
# from texel middle to texel middle (a step is placed to a texel; the line is off by at most a quarter metre). Worked out once per kind.
func _run_stamp(kind: int) -> PackedInt32Array:
	if _run_stamps.has(kind):
		return _run_stamps[kind]

	var half: float = float(RUN_WIDTH_M[kind]) * 0.5
	var reach: int = int(ceil((half + RUN_FADE_M) / RUN_TEXEL_M))
	var footprint: PackedInt32Array = PackedInt32Array()

	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var v: int = int(round(255.0 * (1.0 - smoothstep(half, half + RUN_FADE_M, Vector2(dx, dz).length() * RUN_TEXEL_M))))

			if v > 0:
				footprint.append_array([dx, dz, v])

	_run_stamps[kind] = footprint
	return footprint


func _rebuild_trails(player: Vector3) -> void:
	var here: Vector2i = Vector2i(int(floor(player.x / 256.0)), int(floor(player.z / 256.0)))

	if here != _trail_block:
		_trail_block = here
		_trail_dirty = true

	if not _trail_dirty or Time.get_ticks_msec() < _trail_msec:
		return

	_trail_msec = Time.get_ticks_msec() + 500
	_trail_dirty = false
	_trail_image.fill(Color(0, 0, 0, 1))

	for key in _trail_blocks.keys():
		if absi(key.x - here.x) > 2 or absi(key.y - here.y) > 2:
			_trail_blocks.erase(key)
			continue

		var cells: Dictionary = _trail_blocks[key]

		for idx in cells:
			var cx: int = posmod(key.x * TRAIL_BLOCK + int(idx) % TRAIL_BLOCK, TRAIL_CELLS)
			var cz: int = posmod(key.y * TRAIL_BLOCK + floori(float(idx) / TRAIL_BLOCK), TRAIL_CELLS)
			var v: float = float(cells[idx])
			_trail_image.set_pixel(cx, cz, Color(v, v, v, 1.0))

	_trail_texture.update(_trail_image)


# How much grass grows at a spot on soil `soil`, by the same rules the tufts
# are placed by: x is the thickness (0 none to 1 thick), y the share of it that
# is tall meadow grass. The sound stage uses it for the swish against the boots.
func grass_at(x: float, z: float, soil: int) -> Vector2:
	if not GRASS_SOILS.has(soil):
		return Vector2.ZERO

	var thick: float = float(GRASS_SOILS[soil])
	return Vector2(thick, clampf((_patch.get_noise_2d(x, z) - 0.05) * 3.0, 0.0, 1.0) * 0.9)


# Grass lies down under a foot at this position (the local player each step; other players and creatures
# the client can see call it too). It rises again over five minutes of real time (grass_trample.gd).
# Tracking skill (Dave 2026-10-21): a good tracker sees the grass stay down longer on their own client. Base recover_s times the multiplier.
func set_trail_multiplier(mult: float) -> void:
	var m: float = clampf(mult, 1.0, 6.0)

	if is_equal_approx(m, _trail_mult):
		return

	_trail_mult = m

	for n in range(_materials.size()):
		if not _is_solid(n):
			_materials[n].set_shader_parameter("recover_s", _trample.recover_s * m)


# Experiment switch (Esc > Advanced): the trample and the game trails off, drawn and stamped.
func set_trails_on(on: bool) -> void:
	_trails_on = on

	if _ground_material != null:
		GroundMaterial.put(_ground_material, "worn_earth", _worn_params())

	for n in range(_materials.size()):
		if not _is_solid(n):
			_materials[n].set_shader_parameter("trample_squash", _trample.squash if on else 0.0)
			_materials[n].set_shader_parameter("trail_draw", _trail_draw if on else 9.0)
			_materials[n].set_shader_parameter("run_flat", 1.0 if on else 0.0)


# Whether routes have come and the run map is laid round the player (the worn earth is bound to the ground then).
func has_runs() -> bool:
	return _run_texture != null and _run_laid


# The ground's material (puddles.gd binds it with the worn-trail map): the run map and its corner go to it too, for worn earth on bare ground.
# Bound once the first routes have been laid (the run map is black until then), so nothing about it happens in the first-join window.
func set_ground_material(material: ShaderMaterial) -> void:
	_ground_material = material
	GroundMaterial.put(material, "run_map", _run_texture)
	GroundMaterial.put(material, "run_size", float(RUN_TEXELS) * RUN_TEXEL_M)
	GroundMaterial.put(material, "run_origin", _run_laid_origin)
	var c: Dictionary = _worn_config()
	var soil: Array = c.get("soil_color", [0.16, 0.12, 0.085])
	GroundMaterial.put(material, "worn_soil", Vector4(float(soil[0]), float(soil[1]), float(soil[2]), float(c.get("smooth", 0.1))))
	GroundMaterial.put(material, "worn_earth", _worn_params())


func _worn_config() -> Dictionary:
	if _worn_cfg.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(WORN_CONFIG))
		_worn_cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {"draw_m": 30.0}

	return _worn_cfg


func _worn_params() -> Vector4:
	var c: Dictionary = _worn_config()
	return Vector4(1.0 if _trails_on else 0.0, float(c.get("draw_m", 30.0)), float(c.get("dark", 0.85)), float(c.get("litter_cut", 0.7)))


func trail_reach_m() -> float:
	return _trample.trail_reach_m


func trail_budget() -> int:
	return _trample.trail_budget


func stamp(from_position: Vector3) -> void:
	if enabled and _trample != null:
		_trample.stamp(from_position)


# A felled crown landed: the grass in its whole canopy circle lies down (Dave 10 Nov 2026), rising again like trodden grass.
func flatten(centre: Vector3, radius: float) -> void:
	if enabled and _trample != null:
		_trample.stamp_circle(centre, radius)


# The wind sways the grass with the same gusts the sound stage plays
# (strength about 0 calm to 1.6 for a strong gust high up).
# The per-season grass numbers of data/look/seasons.json, read once.
func _season_grass() -> Dictionary:
	if _season_table.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SEASONS_FILE))

		if typeof(parsed) == TYPE_DICTIONARY:
			_season_table = (parsed.get("ground", {}) as Dictionary).get("grass", {})

	return _season_table


# The game season for the blades (data/look/seasons.json ground.grass): a colour tint and the share of blades kept. Cheap: two shader parameters.
func set_season(season_name: String) -> void:
	if season_name == _season or season_name == "":
		return

	var table: Dictionary = (_season_grass().get(season_name, {}) as Dictionary)

	if table.is_empty():
		return

	_season = season_name
	var rgb: Array = table["tint_rgb"]
	season_tint = Vector3(float(rgb[0]), float(rgb[1]), float(rgb[2]))
	ground_season = Vector4(season_tint.x, season_tint.y, season_tint.z, float(table.get("ground_straw", 0.0)))

	for n in range(_materials.size()):
		if not _is_solid(n) and (str(LAYERS[n]["texture"]).begins_with("grass") or str(LAYERS[n]["name"]) == "cover"):   # the ground cover browns too (Lane A 14 Dec: green at 20 m)
			_materials[n].set_shader_parameter("season_tint", season_tint)
			_materials[n].set_shader_parameter("season_blades", float(table["blades"]))


func set_wind(strength: float) -> void:
	for n in range(GRASS_LAYERS):
		_materials[n].set_shader_parameter("wind_strength", 0.12 * float(LAYERS[n]["wind"]) * clampf(0.6 + 0.5 * strength, 0.6, 1.4))


# The painted texture, imported by the editor or else straight from the file.
static func _load_texture(sound_name: String) -> Texture2D:
	var path: String = "res://assets/grass/%s.png" % sound_name

	if ResourceLoader.exists(path):
		var imported: Texture2D = load(path) as Texture2D

		if imported != null:
			return imported

	var image: Image = Image.load_from_file(ProjectSettings.globalize_path(path))

	if image == null:
		image = Image.create(4, 4, false, Image.FORMAT_RGBA8)
		image.fill(Color(0.4, 0.6, 0.3, 1.0))

	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func set_radius(meters: float) -> void:
	radius_m = meters
	enabled = meters > 0.0
	_near_end = clampf(meters * 0.3, NEAR_END_MIN, NEAR_END_MAX)

	if meters > 50.0:
		_mid_end = meters * 0.5
		_far_end = meters * 0.8
	else:
		_mid_end = meters * 0.65
		_far_end = meters

	for n in range(GRASS_LAYERS):
		var reach: float = meters * float(LAYERS[n]["reach"])
		# The cards shrink to nothing over the last 12 m (no pop at the edge).
		_materials[n].set_shader_parameter("fade_start", maxf(reach - 12.0, 1.0))
		_materials[n].set_shader_parameter("fade_end", maxf(reach, 2.0))
		# The gradient (Dave 3 Nov): full from the player to fade_start_share of the radius, thinning to far_share at the edge; the tall grass to
		# tall_far_share by 80 percent of the radius (it is not built beyond that).
		var tall_layer: bool = n == 2
		_materials[n].set_shader_parameter("thin_start", meters * fade_start_share)
		_materials[n].set_shader_parameter("thin_end", meters * (0.8 if tall_layer else 1.0))
		_materials[n].set_shader_parameter("thin_min", tall_far_share if tall_layer else far_share)

	if not enabled:
		_clear_all()


# Forest litter range and amount per quality (0 meters or 0 density: none). A change rebuilds the cells.
func set_trample_rate(msec: int) -> void:
	if _trample != null:
		_trample.upload_msec = msec


func set_litter(meters: float, amount: float, cap: int = 1 << 30) -> void:
	var changed: bool = not is_equal_approx(meters, litter_m) or not is_equal_approx(amount, litter_density) or cap != litter_cap
	litter_cap = cap
	litter_m = meters
	litter_density = amount

	for n in range(GRASS_LAYERS, LITTER_END):
		_materials[n].set_shader_parameter("fade_start", maxf(meters - 5.0, 1.0))
		_materials[n].set_shader_parameter("fade_end", maxf(meters, 2.0))

	if changed and enabled:
		_clear_all()


# Crossed upright cards (2 or 3 of them, turned evenly), base at y = 0.
# UV y is 1 at the base and 0 at the tip (the shader sways by the tip).
static func _make_cards(width: float, height: float, quads: int) -> ArrayMesh:
	var vertices: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var indices: PackedInt32Array = PackedInt32Array()

	if quads == 0:
		# Flat card lying on the ground (ground cover seen from above).
		var half: float = width * 0.5
		var y: float = 0.03
		var flat: Array = []
		flat.resize(Mesh.ARRAY_MAX)
		flat[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-half, y, half), Vector3(half, y, half), Vector3(half, y, -half), Vector3(-half, y, -half)])
		flat[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)])
		flat[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
		var flat_mesh: ArrayMesh = ArrayMesh.new()
		flat_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, flat)
		return flat_mesh

	for n in range(quads):
		var angle: float = PI * float(n) / float(quads)
		var d: Vector3 = Vector3(cos(angle), 0.0, sin(angle)) * width * 0.5
		var first: int = vertices.size()
		vertices.append_array([-d, d, d + Vector3.UP * height, -d + Vector3.UP * height])
		uvs.append_array([Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)])
		indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3])

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# Shore range and amount per quality (0 meters or 0 density: none). A change rebuilds the cells.
func set_shore(meters: float, amount: float) -> void:
	var changed: bool = not is_equal_approx(meters, shore_m) or not is_equal_approx(amount, shore_density)
	shore_m = meters
	shore_density = amount

	for n in range(LITTER_END, LAYERS.size()):
		_materials[n].set_shader_parameter("fade_start", maxf(meters - 5.0, 1.0))
		_materials[n].set_shader_parameter("fade_end", maxf(meters, 2.0))

	if changed and enabled:
		_clear_all()


# Layers drawn as small solid meshes (branches, pebbles, boulders) rather than grass cards.
static func _is_solid(layer: int) -> bool:
	return LAYERS[layer].get("branch", false) or LAYERS[layer].get("pebble", false) or LAYERS[layer].get("boulder", false)


# A boulder: an icosphere split once (80 faces), each vertex pushed in or out, the bottom flattened,
# flat shaded, 1 m across before the per-card scale.
static func _make_boulder() -> ArrayMesh:
	var t: float = (1.0 + sqrt(5.0)) * 0.5
	var base: Array = [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0), Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t), Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	var faces: Array = [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8, 3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 31
	var points: Array = []

	for v in base:
		points.append((v as Vector3).normalized())

	var middles: Dictionary = {}
	var triangles: Array = []

	for f in range(0, faces.size(), 3):
		var ids: Array = [faces[f], faces[f + 1], faces[f + 2]]
		var mid: Array = []

		for e in range(3):
			var a: int = ids[e]
			var b: int = ids[(e + 1) % 3]
			var key: int = mini(a, b) * 100 + maxi(a, b)

			if not middles.has(key):
				middles[key] = points.size()
				points.append(((points[a] as Vector3) + (points[b] as Vector3)).normalized())

			mid.append(middles[key])

		triangles.append_array([ids[0], mid[0], mid[2], ids[1], mid[1], mid[0], ids[2], mid[2], mid[1], mid[0], mid[1], mid[2]])

	var shaped: Array = []

	for p in points:
		var d: Vector3 = p as Vector3
		var r: float = rng.randf_range(0.42, 0.56)
		var q: Vector3 = d * r
		# Wider than tall, flat underneath so it sits in the ground.
		q.y = maxf(q.y * 0.7, -0.12)
		shaped.append(q)

	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var indices: PackedInt32Array = PackedInt32Array()

	for f in range(0, triangles.size(), 3):
		var a: Vector3 = shaped[triangles[f]]
		var b: Vector3 = shaped[triangles[f + 1]]
		var c: Vector3 = shaped[triangles[f + 2]]
		var n: Vector3 = (b - a).cross(c - a).normalized()
		var first: int = vertices.size()
		vertices.append_array([a + Vector3(0.0, 0.12, 0.0), b + Vector3(0.0, 0.12, 0.0), c + Vector3(0.0, 0.12, 0.0)])
		normals.append_array([n, n, n])
		indices.append_array([first, first + 2, first + 1])   # Godot draws clockwise faces as the front

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# A pebble: a rounded lump (a twelve-point solid, jittered per vertex, flattened), 1 m across before the
# per-card scale.
static func _make_pebble() -> ArrayMesh:
	var t: float = (1.0 + sqrt(5.0)) * 0.5
	var base: Array = [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0), Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t), Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	var faces: Array = [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8, 3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var indices: PackedInt32Array = PackedInt32Array()
	var flat: PackedVector3Array = PackedVector3Array()

	for v in base:
		var d: Vector3 = (v as Vector3).normalized() * rng.randf_range(0.42, 0.55)
		flat.append(Vector3(d.x, d.y * 0.55, d.z))

	for f in range(0, faces.size(), 3):
		var a: Vector3 = flat[faces[f]]
		var b: Vector3 = flat[faces[f + 1]]
		var c: Vector3 = flat[faces[f + 2]]
		var n: Vector3 = (b - a).cross(c - a).normalized()
		var first: int = vertices.size()
		vertices.append_array([a + Vector3(0.0, 0.2, 0.0), b + Vector3(0.0, 0.2, 0.0), c + Vector3(0.0, 0.2, 0.0)])
		normals.append_array([n, n, n])
		indices.append_array([first, first + 2, first + 1])   # Godot draws clockwise faces as the front

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# A scallop-like shell: a fan of eight ribs raised above flat grooves, a small hinge at the back; 1 m across before the per-card scale.
static func _make_shell() -> ArrayMesh:
	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var indices: PackedInt32Array = PackedInt32Array()
	var ribs: int = 8
	var hinge: Vector3 = Vector3(0.0, 0.06, 0.45)

	for k in range(ribs):
		var a0: float = -1.1 + 2.2 * float(k) / float(ribs)
		var a1: float = -1.1 + 2.2 * float(k + 1) / float(ribs)
		var am: float = 0.5 * (a0 + a1)
		var p0: Vector3 = Vector3(sin(a0) * 0.9, 0.04, 0.45 - cos(a0) * 0.9)
		var p1: Vector3 = Vector3(sin(a1) * 0.9, 0.04, 0.45 - cos(a1) * 0.9)
		var pm: Vector3 = Vector3(sin(am) * 0.95, 0.1, 0.45 - cos(am) * 0.95)
		var n0: Vector3 = ((pm - hinge).cross(p0 - hinge)).normalized()
		var n1: Vector3 = ((p1 - hinge).cross(pm - hinge)).normalized()

		for tri in [[hinge, pm, p0, n0], [hinge, p1, pm, n1]]:
			var first: int = vertices.size()
			var nn: Vector3 = tri[3]
			nn = nn if nn.y > 0.0 else -nn
			vertices.append_array([tri[0], tri[1], tri[2]])
			normals.append_array([nn, nn, nn])
			indices.append_array([first, first + 1, first + 2] if ((tri[1] - tri[0]).cross(tri[2] - tri[0])).y < 0.0 else [first, first + 2, first + 1])

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# A wad of seaweed wrack: five long wavy ribbons lying roughly alike and crossing, a thick middle and thin ends, seen from either side, 1 m across before the per-card scale.
static func _make_wrack() -> ArrayMesh:
	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var indices: PackedInt32Array = PackedInt32Array()
	var steps: int = 4

	for r in range(5):
		var dir: float = 0.6 * (float(r) - 2.0) + 0.3 * sin(float(r) * 2.3)
		var along: Vector3 = Vector3(cos(dir), 0.0, sin(dir))
		var across: Vector3 = Vector3(-along.z, 0.0, along.x)
		var reach: float = 0.9 + 0.15 * float(r % 3)
		var shift: Vector3 = across * (0.09 * (float(r) - 2.0))

		for st in range(steps):
			var d0: float = reach * (float(st) / float(steps) - 0.5)
			var d1: float = reach * (float(st + 1) / float(steps) - 0.5)
			var w0: float = 0.12 * (1.0 - absf(float(st) / float(steps) - 0.5) * 1.2)
			var w1: float = 0.12 * (1.0 - absf(float(st + 1) / float(steps) - 0.5) * 1.2)
			var bend0: float = 0.1 * sin(float(st) * 1.4 + float(r) * 1.7)
			var bend1: float = 0.1 * sin(float(st + 1) * 1.4 + float(r) * 1.7)
			var y0: float = 0.03 + 0.02 * float(st % 2)
			var y1: float = 0.03 + 0.02 * float((st + 1) % 2)
			var a: Vector3 = shift + along * d0 + across * (bend0 - w0) + Vector3(0.0, y0, 0.0)
			var b: Vector3 = shift + along * d0 + across * (bend0 + w0) + Vector3(0.0, y0, 0.0)
			var c: Vector3 = shift + along * d1 + across * (bend1 + w1) + Vector3(0.0, y1, 0.0)
			var e: Vector3 = shift + along * d1 + across * (bend1 - w1) + Vector3(0.0, y1, 0.0)
			var first: int = vertices.size()
			vertices.append_array([a, b, c, e])
			normals.append_array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
			indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3, first, first + 2, first + 1, first, first + 3, first + 2])

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# A dead branch lying along +x from 0 to 1 (three-sided, tapered) with a side twig at 0.55.
static func _make_branch() -> ArrayMesh:
	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var indices: PackedInt32Array = PackedInt32Array()
	var limbs: Array = [
		[Vector3(0.0, 0.03, 0.0), Vector3(1.0, 0.03, 0.0), 0.035, 0.012],
		[Vector3(0.55, 0.03, 0.0), Vector3(0.9, 0.08, 0.26), 0.02, 0.006],
	]

	for limb in limbs:
		var from: Vector3 = limb[0]
		var to: Vector3 = limb[1]
		var axis: Vector3 = (to - from).normalized()
		var side: Vector3 = axis.cross(Vector3.UP).normalized()
		var up: Vector3 = side.cross(axis).normalized()
		var first: int = vertices.size()

		for end in range(2):
			var centre: Vector3 = from if end == 0 else to
			var radius: float = float(limb[2]) if end == 0 else float(limb[3])

			for k in range(3):
				var a: float = TAU * float(k) / 3.0
				var out: Vector3 = side * cos(a) + up * sin(a)
				vertices.append(centre + out * radius)
				normals.append(out)

		for k in range(3):
			var k2: int = (k + 1) % 3
			indices.append_array([first + k, first + k2, first + 3 + k2, first + k, first + 3 + k2, first + 3 + k])

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _free_cell_nodes(entry: Dictionary) -> void:
	if not entry.get("bufs", {}).is_empty():
		_dirty[_group_of(entry["cell"])] = true

	tufts -= int(entry.get("count", 0))
	litter_cards -= int(entry.get("litter", 0))
	shore_cards -= int(entry.get("shore", 0))
	entry["bufs"] = {}
	entry["count"] = 0
	entry["litter"] = 0
	entry["shore"] = 0


# The nearest dead branch lying within `radius` (flat distance) of `here`, or {} : {"pos", "d", "cell", "at"}. Branches are the litter layer
# after the leaves; a picked one is hidden by hide_branch.
func branch_near(here: Vector3, radius: float) -> Dictionary:
	var layer: int = GRASS_LAYERS + 1
	var best: Dictionary = {}
	var span: float = CELL_M

	for key in _cells:
		var entry: Dictionary = _cells[key]
		var bufs: Dictionary = entry.get("bufs", {})

		if not bufs.has(layer):
			continue

		var centre: Vector2 = Vector2((float(key.x) + 0.5) * span, (float(key.y) + 0.5) * span)

		if centre.distance_to(Vector2(here.x, here.z)) > radius + span:
			continue

		var buffer: PackedFloat32Array = bufs[layer]

		@warning_ignore("integer_division")
		var count: int = buffer.size() / 16

		for n in range(count):
			var o: int = n * 16
			var length: float = Vector2(buffer[o], buffer[o + 2]).length()

			if length < 0.01:
				continue

			# The branch lies along +x from its origin for `length`: its middle is half way along its own x axis.
			var mid: Vector3 = Vector3(buffer[o + 3] + buffer[o] * 0.5, buffer[o + 7], buffer[o + 11] + buffer[o + 2] * 0.5)
			var d: float = Vector2(mid.x - here.x, mid.z - here.z).length()

			if d <= radius and (best.is_empty() or d < float(best["d"])):
				best = {"pos": mid, "d": d, "cell": key, "at": n}

	return best


# A dead branch taken by anyone (protocol 160 ground_taken; this player's own pick too). Each client draws its own branches (where they
# lie follows the graphics tier and how the ground was built), so for each taken point this client hides its nearest branch within
# TAKEN_NEAR_M (its own pick: that very branch), and a point heard again within TAKEN_SAME_M is kept once. Kept by grass cell for that game day, and done again whenever
# a cell is built again; a branch's middle can lie in the next cell from its record's, so the cells round it are looked at.
const TAKEN_NEAR_M := 1.5
const TAKEN_SAME_M := 0.25
var today: int = 0                     # the game day (terrain_client sets it): taken branches of an earlier day have grown back
var _taken_branches: Dictionary = {}   # Vector2i grass cell -> [[point, game day], ...]


func take_branch(at: Vector3, day: int = -1, drawn: Array = []) -> void:
	var cell: Vector2i = _cell_at(at)
	var list: Array = (_taken_branches.get(cell, []) as Array).filter(func(r): return int(r[1]) >= today)

	if drawn.is_empty():
		for row in list:
			if (row[0] as Vector3).distance_to(at) <= TAKEN_SAME_M:
				_taken_branches[cell] = list
				return   # told again (a resend as this player walks): that point is in hand already

	var row: Array = [at, today if day < 0 else day, []]
	list.append(row)
	_taken_branches[cell] = list

	if drawn.is_empty():
		_take_one(row)
	else:   # this player's own pick: that very branch ([grass cell, record]), even when another taken point lies within TAKEN_SAME_M
		hide_branch(drawn[0], int(drawn[1]))
		row[2] = drawn


# An admin world reset: every branch is back (the cells redraw as they are next built).
func clear_taken() -> void:
	_taken_branches.clear()


func _cell_at(at: Vector3) -> Vector2i:
	return Vector2i(int(floor(at.x / CELL_M)), int(floor(at.z / CELL_M)))


# Every taken point round a cell just built, again (the build drew all its branches).
func _hide_taken(cell: Vector2i) -> void:
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			for row in _taken_branches.get(cell + Vector2i(dx, dz), []):
				if int(row[1]) >= today:
					_take_one(row)


# Hides the drawn branch nearest a taken row's point within TAKEN_NEAR_M that is not hidden already. The branch it hid
# is kept on the row ([cell, record]): while that record is still hidden the row is done, so building the cells round it again or
# hearing the point again hides no second branch (gate review 23 Nov 2026); a rebuild of that cell draws it again and the row matches anew.
func _take_one(row: Array) -> void:
	var layer: int = GRASS_LAYERS + 1
	var at: Vector3 = row[0]
	var held: Array = row[2]

	if not held.is_empty():
		var had: Dictionary = _cells.get(held[0], {})

		if not had.is_empty() and had.get("bufs", {}).has(layer):
			var had_buffer: PackedFloat32Array = had["bufs"][layer]
			var o0: int = int(held[1]) * 16

			if o0 + 2 < had_buffer.size() and Vector2(had_buffer[o0], had_buffer[o0 + 2]).length() < 0.01:
				return   # its branch is still hidden
		else:
			return   # its cell is not drawn now (out of range): the row waits for that cell to be built again, not a branch of the next cell

	var home: Vector2i = _cell_at(at)
	var best: Array = []
	var best_d: float = TAKEN_NEAR_M

	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var cell: Vector2i = home + Vector2i(dx, dz)
			var entry: Dictionary = _cells.get(cell, {})

			if entry.is_empty() or not entry.get("bufs", {}).has(layer):
				continue

			var buffer: PackedFloat32Array = entry["bufs"][layer]

			@warning_ignore("integer_division")
			for n in range(buffer.size() / 16):
				var o: int = n * 16
				var mid: Vector2 = Vector2(buffer[o + 3] + buffer[o] * 0.5, buffer[o + 11] + buffer[o + 2] * 0.5)   # as branch_near
				var d: float = mid.distance_to(Vector2(at.x, at.z))

				if Vector2(buffer[o], buffer[o + 2]).length() < 0.01:
					continue   # hidden already (a hidden record keeps only its start, so where its middle was is not known)

				if d < best_d:
					best_d = d
					best = [cell, n]

	if not best.is_empty():
		hide_branch(best[0], int(best[1]))
		row[2] = best


# Hides one dead branch (a stick was picked up): its record is scaled to nothing and the group redrawn.
func hide_branch(cell: Vector2i, at: int) -> void:
	var entry: Dictionary = _cells.get(cell, {})
	var layer: int = GRASS_LAYERS + 1

	if entry.is_empty() or not entry.get("bufs", {}).has(layer):
		return

	var buffer: PackedFloat32Array = entry["bufs"][layer]
	var o: int = at * 16

	if o + 16 > buffer.size():
		return

	for k in [0, 1, 2, 4, 5, 6, 8, 9, 10]:
		buffer[o + k] = 0.0

	entry["bufs"][layer] = buffer
	_dirty[_group_of(cell)] = true


# A drawn branch's basis floats (the nine hide_branch zeroes), so a pick the server refuses can put it back (show_branch); [] when not drawn.
func branch_basis(cell: Vector2i, at: int) -> PackedFloat32Array:
	var entry: Dictionary = _cells.get(cell, {})
	var layer: int = GRASS_LAYERS + 1

	if entry.is_empty() or not entry.get("bufs", {}).has(layer) or at * 16 + 16 > (entry["bufs"][layer] as PackedFloat32Array).size():
		return PackedFloat32Array()

	var buffer: PackedFloat32Array = entry["bufs"][layer]
	var out: PackedFloat32Array = PackedFloat32Array()

	for k in [0, 1, 2, 4, 5, 6, 8, 9, 10]:
		out.append(buffer[at * 16 + k])

	return out


# This player's own pick the server refused (silent-actions row 6, harvest.gd): the branch is drawn again and its taken row forgotten.
func show_branch(at_point: Vector3, cell: Vector2i, at: int, saved: PackedFloat32Array) -> void:
	var key: Vector2i = _cell_at(at_point)
	_taken_branches[key] = (_taken_branches.get(key, []) as Array).filter(func(r): return (r[0] as Vector3).distance_to(at_point) > TAKEN_SAME_M)
	var entry: Dictionary = _cells.get(cell, {})
	var layer: int = GRASS_LAYERS + 1

	if saved.size() != 9 or entry.is_empty() or not entry.get("bufs", {}).has(layer) or at * 16 + 16 > (entry["bufs"][layer] as PackedFloat32Array).size():
		return   # the cell was built again since: the build drew it (the taken row is gone)

	var buffer: PackedFloat32Array = entry["bufs"][layer]
	var n: int = 0

	for k in [0, 1, 2, 4, 5, 6, 8, 9, 10]:
		buffer[at * 16 + k] = saved[n]
		n += 1

	entry["bufs"][layer] = buffer
	_dirty[_group_of(cell)] = true


func _group_of(cell: Vector2i) -> Vector2i:
	return Vector2i(int(floor(float(cell.x) / float(merge_cells))), int(floor(float(cell.y) / float(merge_cells))))


# Cells per MultiMesh side (2 normally, 4 at Low): one draw call per layer and group instead of per cell. A change redraws all.
func set_merge(cells: int) -> void:
	cells = clampi(cells, 1, 8)

	if cells != merge_cells:
		merge_cells = cells
		_clear_all()


# Rebuilds the MultiMesh of every group whose cells changed: the layer's card buffers of its cells, end to end.
# Called at the end of update(), so a rebuilt cell still swaps its cards within the frame.
func _flush_groups() -> void:
	if _dirty.is_empty():
		return

	var span: float = float(merge_cells) * CELL_M
	var flush_start: int = Time.get_ticks_usec()
	var flushed: int = 0

	for g in _dirty.keys():
		# Dave 2 Nov (lag when grass and trees spawn in): every dirty group re-joins and re-uploads up to merge_cells squared cells of
		# buffers, so a burst of finished cells could cost many ms in one frame. Stop after FLUSH_USEC (at least one group) and leave the
		# rest dirty for the next frame; the cards of those cells appear a frame or two later.
		if flushed > 0 and Time.get_ticks_usec() - flush_start > FLUSH_USEC:
			break

		var group: Dictionary = _groups.get(g, {})

		for layer in range(LAYERS.size()):
			var merged: PackedFloat32Array = PackedFloat32Array()

			for dz in range(merge_cells):
				for dx in range(merge_cells):
					var entry = _cells.get(Vector2i(g.x * merge_cells + dx, g.y * merge_cells + dz))

					if entry != null and entry["bufs"].has(layer):
						merged.append_array(entry["bufs"][layer])

			var count: int = merged.size() >> 4
			var node = group.get(layer)

			if count == 0:
				if node != null:
					node.queue_free()
					group.erase(layer)
					draw_nodes -= 1

				continue

			if node == null:
				node = _make_group_node(layer, span)
				group[layer] = node
				draw_nodes += 1

			node.custom_aabb = AABB(Vector3(float(g.x) * span - 1.0, _center.y - 150.0, float(g.y) * span), Vector3(span, 300.0, span))
			var multi: MultiMesh = node.multimesh

			if multi.instance_count != count:
				multi.instance_count = count

			multi.buffer = merged

		if group.is_empty():
			_groups.erase(g)
		else:
			_groups[g] = group

		_dirty.erase(g)
		flushed += 1


func _make_group_node(layer: int, span: float) -> MultiMeshInstance3D:
	var multi: MultiMesh = MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_custom_data = true
	multi.mesh = _meshes[layer]
	var node: MultiMeshInstance3D = MultiMeshInstance3D.new()
	node.multimesh = multi
	node.material_override = _materials[layer]
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var seen_key: String = "grass layer %d" % layer

	if Probe.is_new(seen_key):
		Probe.first_shown(seen_key, seen_key)   # Lane A r4 Low: grass builds came with "pipelines built" in play; names which layer (BugsList 108)

	if layer >= GRASS_LAYERS:
		# Measured from the group's middle: the cards fade out in their shader at the litter or shore range, this only culls.
		node.visibility_range_end = (litter_m if layer < LITTER_END else shore_m) + span
		node.visibility_range_end_margin = 2.0

	add_child(node)
	return node


func _clear_all() -> void:
	for key in _cells:
		_free_cell_nodes(_cells[key])

	_flush_groups()

	for g in _groups.keys():
		for node in _groups[g].values():
			node.queue_free()

	_groups.clear()
	draw_nodes = 0
	_dirty.clear()
	_cells.clear()
	_pending.clear()
	_scan_active = false
	tufts = 0
	litter_cards = 0
	shore_cards = 0


# Call from the client's physics step with the player's position.
# The ground changed (a dig): the grass, litter and rocks standing there are redrawn from the new ground a
# moment later, once its collision has caught up (owner, 2026-10-21: pebbles and grass should vanish when
# anyone digs the voxel under them). Twice, the second time to catch a slow collision.
# The placed things of the world (a fire, a bench, a chest...): no grass or litter within radius of any, thinning over the last edge_m.
# The cells around a spot that was added or taken away are built again at once.
func set_cleared(spots: Array, radius: float, edge: float) -> void:
	var changed: Array = []

	for spot in spots:
		if not cleared.has(spot):
			changed.append(spot)

	for spot in cleared:
		if not spots.has(spot):
			changed.append(spot)

	cleared = spots
	clear_m = radius
	clear_edge_m = edge

	for spot in changed:
		var reach: float = radius + CLEAR_SLOPE_OUT_M + SCATTER_M   # a far cell's cards land up to SCATTER_M outside it; the grass slope reaches CLEAR_SLOPE_OUT_M past the radius
		var cells: Array = []

		for cz in range(int(floor((spot.z - reach) / CELL_M)), int(floor((spot.z + reach) / CELL_M)) + 1):
			for cx in range(int(floor((spot.x - reach) / CELL_M)), int(floor((spot.x + reach) / CELL_M)) + 1):
				cells.append(Vector2i(cx, cz))

		_edits.push_front([Time.get_ticks_msec() + 50, cells])


# Trodden hoe path patches (Dave 2 Nov 2026: "grass pops up on the path in the distance, and goes again when I walk back"). The shader presses
# only the eight nearest logs, so a long path lost its far patches. Every patch is now left out of the cells themselves (exact, any number, near
# or far), and the cells round a patch that was added or taken away are built again. A surveyed road's patches (`roads`, Dave 17 Nov 2026: the
# grass gone 2 m either side of the road) keep it off ROAD_BARE_M round each.
func set_bare(spots: Array, roads: Array = []) -> void:
	# Only the patches that came or went are taken out of or put into the buckets (Lane A #2751: a town at work sent a new list ten times a
	# second, and the whole bucket map was laid out again each time, 10-21 ms with a village's footprints).
	var fresh: Dictionary = {}   # spot -> true for a road's patch

	for spot in spots:
		fresh[spot] = false

	for spot in roads:
		fresh[spot] = true

	var changed: Array = []

	for spot in bare_wide:
		if not fresh.has(spot) or bool(fresh[spot]) != bool(bare_wide[spot]):
			changed.append(spot)
			_bare_bucket(spot, bool(bare_wide[spot]), false)

	for spot in fresh:
		if not bare_wide.has(spot) or bool(fresh[spot]) != bool(bare_wide[spot]):
			changed.append(spot)
			_bare_bucket(spot, bool(fresh[spot]), true)

	bare_wide = fresh
	bare_spots = fresh.keys()

	var cells: Dictionary = {}

	for spot in changed:
		var reach: float = ROAD_BARE_EDGE_M + SCATTER_M   # a far cell's cards land up to SCATTER_M outside it

		for cz in range(int(floor((spot.z - reach) / CELL_M)), int(floor((spot.z + reach) / CELL_M)) + 1):
			for cx in range(int(floor((spot.x - reach) / CELL_M)), int(floor((spot.x + reach) / CELL_M)) + 1):
				cells[Vector2i(cx, cz)] = true

	if not cells.is_empty():
		_edits.push_front([Time.get_ticks_msec() + 50, cells.keys()])


# Put a bare patch's entry into (add) or take it out of the buckets its edge reaches.
func _bare_bucket(spot: Vector3, wide: bool, add: bool) -> void:
	var edge: float = ROAD_BARE_EDGE_M if wide else BARE_EDGE_M

	for bz in range(int(floor((spot.z - edge) / BARE_BUCKET_M)), int(floor((spot.z + edge) / BARE_BUCKET_M)) + 1):
		for bx in range(int(floor((spot.x - edge) / BARE_BUCKET_M)), int(floor((spot.x + edge) / BARE_BUCKET_M)) + 1):
			var key: Vector2i = Vector2i(bx, bz)

			if add:
				if not bare.has(key):
					bare[key] = []

				bare[key].append([spot, ROAD_BARE_M if wide else BARE_M, edge])
				continue

			var list: Array = bare.get(key, [])

			for k in range(list.size() - 1, -1, -1):
				if list[k][0] == spot:
					list.remove_at(k)
					break

			if list.is_empty():
				bare.erase(key)


func _bare_at(x: float, z: float) -> bool:
	var list: Variant = bare.get(Vector2i(int(floor(x / BARE_BUCKET_M)), int(floor(z / BARE_BUCKET_M))))

	if list == null:
		return false

	for entry in list:
		var spot: Vector3 = entry[0]
		var d: float = Vector2(x - spot.x, z - spot.z).length()

		if d < float(entry[1]):
			return true

		if d < float(entry[2]):
			# The same fixed scatter as _cleared_at: the same spot always gives the same answer, thinning out over the fading edge.
			var scatter: float = fposmod(sin(floorf(x * 3.0) * 12.9898 + floorf(z * 3.0) * 78.233) * 43758.5453, 1.0)

			if smoothstep(float(entry[1]), float(entry[2]), d) <= scatter:
				return true

	return false


# Dave 19 Nov 2026 ("grass is regrowing into the paths in patches"): the path and clearing tests were made only at a cell's ground points, but each
# point scatters its clump of cards up to half the point spacing away (about 0.6 m near, up to 2.85 m in the farthest band). A point just outside a path
# dropped its clump onto it, and the 0.6 m bare patch of a trodden path is narrower than that reach. Every grass and litter card is now tested
# where it stands, in the cells a patch or clearing reaches (_cell_clears).


const SCATTER_M := 0.5 * CELL_M * 0.95    # the farthest a card lands from its ground point (one point per cell side, the farthest band)


# What a cell's cards must be kept off: {"bare": a path patch may reach them, "spots": the placed pieces whose clearing may}, or {} when
# nothing reaches. `margin` is how far its cards land outside the cell (half the point spacing, 0.95 of it). Built once per cell, so each
# card asks only the few spots near it.
func _cell_clears(cell: Vector2i, margin: float) -> Dictionary:
	var x0: float = float(cell.x) * CELL_M - margin
	var z0: float = float(cell.y) * CELL_M - margin
	var x1: float = float(cell.x + 1) * CELL_M + margin
	var z1: float = float(cell.y + 1) * CELL_M + margin
	var near_bare: bool = false

	if not bare.is_empty():
		# The buckets already hold every patch whose edge reaches them.
		for bz in range(int(floor(z0 / BARE_BUCKET_M)), int(floor(z1 / BARE_BUCKET_M)) + 1):
			for bx in range(int(floor(x0 / BARE_BUCKET_M)), int(floor(x1 / BARE_BUCKET_M)) + 1):
				if bare.has(Vector2i(bx, bz)):
					near_bare = true

	var spots: Array = []

	for spot in cleared:
		var nx: float = clampf(spot.x, x0, x1)
		var nz: float = clampf(spot.z, z0, z1)

		if Vector2(spot.x - nx, spot.z - nz).length() < clear_m + CLEAR_SLOPE_OUT_M:   # the grass slope reaches past the clearing (_clear_height)
			spots.append(spot)

	if not near_bare and spots.is_empty():
		return {}

	return {"bare": near_bare, "spots": spots}


# True when no card may stand at (x, z): on a path patch or inside a placed piece's clearing. `near` is the cell's _cell_clears.
func _kept_off(x: float, z: float, near: Dictionary) -> bool:
	return (bool(near["bare"]) and _bare_at(x, z)) or _cleared_in(near["spots"], x, z)


# Is (x, z) inside a placed item's circle (with the soft edge decided by a fixed scatter, so the same spot always gives the same answer).
func _cleared_at(x: float, z: float) -> bool:
	return _cleared_in(cleared, x, z)


# The same, for the given placed spots only.
func _cleared_in(spots: Array, x: float, z: float) -> bool:
	for spot in spots:
		var d: float = Vector2(x - spot.x, z - spot.z).length()

		if d >= clear_m:
			continue

		var keep: float = smoothstep(clear_m - clear_edge_m, clear_m, d)

		var scatter: float = fposmod(sin(floorf(x * 3.0) * 12.9898 + floorf(z * 3.0) * 78.233) * 43758.5453, 1.0)   # a fixed random number per third of a metre

		if keep <= scatter:
			return true

	return false


# How tall the grass may stand at (x, z) near the given placed spots, 1 outside every edge band (WORST_TEN item 7, 1 Jan 2027: the blades kept in
# the edge band stood at full height, so the grass ended in a wall round each bench and fire). In the band it slopes from CLEAR_LOW_MIN at the
# inner edge up to full height CLEAR_SLOPE_OUT_M past clear_m. The clearing rule itself (which blades stay) is unchanged.
# Lane pictures ee8a06a5 (2 Jan 2027): a slope that ended at clear_m still showed a wall, because the thin band's blades are few and the full grass
# starts at clear_m; the slope now runs on into the full grass.
const CLEAR_LOW_MIN := 0.25
const CLEAR_SLOPE_OUT_M := 1.5


func _clear_height(spots: Array, x: float, z: float) -> float:
	var low: float = 1.0

	for spot in spots:
		var d: float = Vector2(x - spot.x, z - spot.z).length()

		if d < clear_m + CLEAR_SLOPE_OUT_M:
			low = minf(low, lerpf(CLEAR_LOW_MIN, 1.0, smoothstep(clear_m - clear_edge_m, clear_m + CLEAR_SLOPE_OUT_M, d)))

	return low


# Felled trunks (Dave 2026-10-21): the grass under a lying trunk and trunk_margin_m out on each side is pressed flat (kept low, below
# the trunk's surface) for as long as the trunk lies there. The strip follows the trunk's real line, not a circle.
func set_trunks(list: Array, margin: float, squash: float) -> void:
	trunks = list
	trunk_margin_m = margin
	trunk_squash = squash
	_trunk_msec = 0       # pushed to the shader at the next update


# The nearest eight trunks go to the grass shader (the pressing is drawn per blade there, soft at the edge, so no cell is rebuilt).
func _push_trunks(center: Vector3) -> void:
	# The eight nearest in one pass (every boulder and stump in view is a segment now: sorting them all every 1.5 s was a hitch).
	var near: Array = []
	var dist: Array = []

	for t in trunks:
		var d: float = Vector2(float(t[0]) - center.x, float(t[1]) - center.z).length_squared()

		if near.size() < 8:
			near.append(t)
			dist.append(d)
			continue

		var worst: int = 0

		for k in range(1, 8):
			if float(dist[k]) > float(dist[worst]):
				worst = k

		if d < float(dist[worst]):
			near[worst] = t
			dist[worst] = d
	var a: PackedVector4Array = PackedVector4Array()
	var b: PackedVector4Array = PackedVector4Array()

	for i in range(8):
		if i < near.size():
			var t: Array = near[i]
			a.append(Vector4(t[0], t[1], t[2], t[3]))
			b.append(Vector4(t[4], t[5], trunk_margin_m, TRUNK_EDGE_M))
		else:
			a.append(Vector4.ZERO)
			b.append(Vector4.ZERO)

	for n in range(_materials.size()):
		if not _is_solid(n):
			_materials[n].set_shader_parameter("trunk_a", a)
			_materials[n].set_shader_parameter("trunk_b", b)
			_materials[n].set_shader_parameter("trunk_squash", trunk_squash)


# The local player's spot goes to the grass shader (blades are lowered per blade there, no cell is rebuilt, no extra draw).
func _push_player(at: Vector3) -> void:
	var v: Vector4 = Vector4(at.x, at.z, PLAYER_CLEAR_M if third_person else 0.0, PLAYER_KEEP)   # first person has no feet to show: the grass stays whole

	for n in range(_materials.size()):
		if not _is_solid(n):
			_materials[n].set_shader_parameter("player_clear", v)


# Is (x, z) under or within the margin of a lying trunk?
func _flat_at(x: float, z: float) -> bool:
	for t in trunks:
		var a: Vector2 = Vector2(t[0], t[1])
		var ab: Vector2 = Vector2(t[2], t[3]) - a
		var along: float = clampf((Vector2(x, z) - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		var d: float = (Vector2(x, z) - (a + ab * along)).length()

		if d < lerpf(t[4], t[5], along) + trunk_margin_m:
			return true

	return false


func ground_changed(center: Vector3, radius: float, filled: bool = false) -> void:
	var reach: float = radius + 1.0
	_note_dug(center, radius, reach, filled)
	var x0: int = int(floor((center.x - reach) / CELL_M))
	var x1: int = int(floor((center.x + reach) / CELL_M))
	var z0: int = int(floor((center.z - reach) / CELL_M))
	var z1: int = int(floor((center.z + reach) / CELL_M))
	var cells: Array = []

	for cz in range(z0, z1 + 1):
		for cx in range(x0, x1 + 1):
			cells.append(Vector2i(cx, cz))

	var now: int = Time.get_ticks_msec()
	_edits.append([now + 600, cells])
	_edits.append([now + 2500, cells])


func _note_dug(center: Vector3, radius: float, reach: float, filled: bool) -> void:
	for cz in range(int(floor((center.z - reach) / CELL_M)), int(floor((center.z + reach) / CELL_M)) + 1):
		for cx in range(int(floor((center.x - reach) / CELL_M)), int(floor((center.x + reach) / CELL_M)) + 1):
			var key: Vector2i = Vector2i(cx, cz)
			var list: Array = _dug.get(key, [])

			if filled:
				# A fill puts back the ground inside its sphere, so the digs it covers are forgotten.
				list = list.filter(func(d: Array) -> bool: return (d[0] as Vector3).distance_to(center) + float(d[1]) > radius + 0.05)
			else:
				list.append([center, radius])

			_dug[key] = list


# True when a ray hit lies in a dug hollow (its floor), at its mouth or on its rim. Blades are about 0.9 m tall and lean, so
# blades rooted on the rim hang over the hole (Dave, build 612, a dug pit at the surface): none are grown within 0.9 m of the
# hole's edge, measured sideways, at any height up to the rim.
static func _in_dug(list: Array, p: Vector3) -> bool:
	for d in list:
		var c: Vector3 = d[0]

		if p.y <= c.y + float(d[1]) * 0.7 and Vector2(p.x - c.x, p.z - c.z).length() <= float(d[1]) + RIM_CLEAR_M:
			return true

	return false


func update(from_position: Vector3) -> void:
	if not enabled or _meshes.is_empty():
		return

	while not _edits.is_empty() and Time.get_ticks_msec() >= int(_edits[0][0]):
		var due: Array = _edits.pop_front()

		for cell in due[1]:
			var entry = _cells.get(cell)

			if entry != null and entry["built"] and not entry["busy"]:
				entry["busy"] = true
				_pending.push_front(cell)

	_center = from_position
	var now: int = Time.get_ticks_msec()
	var t_part: int = Probe.start()
	_check_ground(now)
	Probe.stop("grass: check ground", t_part)
	t_part = Probe.start()
	# Each piece timed apart (Lane A 26 Nov 2026: "trample and trunks" 9-12 ms in slow frames, not said which).
	var t_one: int = Probe.start()
	_trample.flush()
	Probe.stop("grass trample: flush", t_one)
	t_one = Probe.start()
	_push_player(from_position)
	_rebuild_trails(from_position)   # the worn grid (it was kept but never laid into its map until 22 Nov 2026)
	Probe.stop("grass trample: player and trails", t_one)
	t_one = Probe.start()
	_rebuild_runs(from_position)
	Probe.stop("grass trample: game runs", t_one)

	if _trunk_msec == 0 or (_trunk_msec > 0 and now >= _trunk_msec):
		_trunk_msec = now + 1500
		t_one = Probe.start()
		_push_trunks(from_position)
		Probe.stop("grass trample: nearest trunks", t_one)

	Probe.stop("grass: trample and trunks", t_part)

	var clock: float = TrampleScript.now_s()

	for n in range(_materials.size()):
		if not _is_solid(n):
			_materials[n].set_shader_parameter("trample_now", clock)

	# Owner (2026-10-20, pauses while walking): the scan listed and sorted every cell in range
	# every 0.4 s. Now only when the player is in another cell, or every 1.5 s to retry cells.
	# Owner (2026-10-21, running): "the grass stops rendering while I am moving ... it pops into view as I step
	# on it". Three causes: cells were built only between scans, and at a run a new scan starts every cell
	# crossing so building was starved; the ray budget could not keep up with the cells that change band or
	# come into reach at a run; and cells whose ground collision was not loaded waited 1.5 s. Now: building
	# goes on during a scan, the budget grows while moving, the scan is centred a little ahead of the
	# movement, and retries are quicker.
	var moved: Vector3 = from_position - _last_position
	var dt: float = maxf(float(now - _last_msec) / 1000.0, 0.001)
	_last_position = from_position
	_last_msec = now
	var speed: float = clampf(Vector2(moved.x, moved.z).length() / dt, 0.0, 30.0)
	# Steve 3 Nov 2026 (lag run #242: "grass: rescan" 100-200 ms a frame after a jump of 144 m, a respawn or a teleport): the jump read as a speed of
	# thousands of m/s, so the scan was centred kilometres ahead and its reach grew to match (thousands of cells a row). A jump is not a speed:
	# it starts the smoothing again; a real speed is capped at MAX_SCAN_SPEED.
	var jump: bool = Vector2(moved.x, moved.z).length() > JUMP_M
	var step_velocity: Vector2 = Vector2.ZERO if jump or dt >= 0.5 else (Vector2(moved.x, moved.z) / dt).limit_length(MAX_SCAN_SPEED)
	_velocity = Vector2.ZERO if jump else _velocity.lerp(step_velocity, 0.2)
	var ahead: Vector3 = from_position + Vector3(_velocity.x, 0.0, _velocity.y) * LOOKAHEAD_S
	var here_cell: Vector2i = Vector2i(int(floor(ahead.x / CELL_M)), int(floor(ahead.z / CELL_M)))

	# Standing still costs nothing: a rescan only repeats (to retry cells whose ground was not ready) while
	# some cell is still unbuilt, otherwise every IDLE_RESCAN_MSEC (owner table 2026-10-21: the frame was CPU bound).
	t_part = Probe.start()
	if not _scan_active and (here_cell != _scan_cell or now >= _next_rescan):
		_scan_msec = now
		_scan_cell = here_cell
		_rescan_begin(ahead, now)

	# The scan runs a few rows a frame (the whole 160 m reach is 2000 cells; one pass took about 30 ms).
	if _scan_active:
		_rescan_step()

	Probe.stop("grass: scan", t_part)
	t_part = Probe.start()
	var rays: int = RAYS_PER_FRAME * (2 if speed > 2.5 and _pending.size() > 20 else 1)
	var started: int = Time.get_ticks_usec()

	# Steve 3 Nov 2026 (lag run #242: "grass" 650-850 ms once after the hoe strokes): the queue held 10 thousand stale cells (freed or already
	# built), each taken with pop_front, which moves the whole array: one frame popped them all. Walk it with an index and cut it once.
	var taken: int = 0

	while rays > 0 and taken < _pending.size():
		var cell: Vector2i = _pending[taken]
		taken += 1

		if not _cells.has(cell) or not _cells[cell]["busy"]:
			continue

		rays -= _build(cell)

		if Time.get_ticks_usec() - started > BUILD_USEC:
			break

	if taken > 0:
		_pending = _pending.slice(taken)

	Probe.stop("grass: build", t_part)
	t_part = Probe.start()
	_flush_groups()
	Probe.stop("grass: apply", t_part)


# The band of a cell by its distance: 0 near (full samples), 1 middle, 2 far, 3 very far (reach beyond 50 m).
# Limits come from set_radius. A cell keeps its band until it is LOD_HYSTERESIS_M past the boundary (builds
# up to 282 had this backwards, so a cell within 3 m of a boundary flipped between two bands at every
# rescan and the grass popped there; owner: "popping in and out of existence right in front of me").
func _lod_of(cell: Vector2i, held: int) -> int:
	var centre: Vector2 = (Vector2(cell) + Vector2(0.5, 0.5)) * CELL_M
	var d: float = centre.distance_to(Vector2(_center.x, _center.z))

	for band in range(3):
		# Held in this band or nearer: stay until past the limit; held farther: come back only when inside it.
		var slack: float = LOD_HYSTERESIS_M if held == band else (-LOD_HYSTERESIS_M if held > band else (LOD_HYSTERESIS_M if held >= 0 else 0.0))

		if d < (_near_end if band == 0 else (_mid_end if band == 1 else _far_end)) + slack:
			return band

	return 3 if radius_m > 50.0 else 2


# The share of the cards of a grass layer kept at `d` metres from the player (Dave 3 Nov 2026): 1 out to fade_start_share of the radius, then a
# smooth fall to far_share (tall grass: tall_far_share by 80 percent of the radius) at the edge. Cells are cut with this when built, so far grass
# costs less to build and to draw; the shader only thins them further as the player moves (the share is kept in each card's custom alpha).
func _far_share(d: float, layer: int) -> float:
	var tall: bool = layer == 2
	var start: float = radius_m * fade_start_share
	var end: float = radius_m * (0.8 if tall else 1.0)
	var t: float = clampf((d - start) / maxf(end - start, 0.001), 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	return lerpf(1.0, tall_far_share if tall else far_share, t)


func _lod_points(lod: int) -> int:
	if radius_m > 50.0:
		return [points_per_side, 3, 2, 1][lod]

	return [points_per_side, maxi(2, int(round(points_per_side * 0.5))), 2, 2][lod]


func _rescan_begin(from_position: Vector3, now: int) -> void:
	_scan_cx = int(floor(from_position.x / CELL_M))
	_scan_cz = int(floor(from_position.z / CELL_M))
	_scan_at = Vector2(from_position.x, from_position.z)
	# The scan is centred ahead of the player; its reach grows by that offset so nothing behind is dropped early.
	_scan_extra = _scan_at.distance_to(Vector2(_center.x, _center.z))
	_scan_span = int(ceil((radius_m + CELL_M + _scan_extra) / CELL_M))
	_scan_row = -_scan_span
	_scan_now = now
	_scan_keep = {}
	_scan_active = true


# A few rows of the scan: every cell in reach is kept, new ones queued, built ones whose band changed queued
# again; when the last row is done the queue is ordered nearest first and cells out of reach are freed.
func _rescan_step() -> void:
	var span: int = _scan_span
	var limit: float = radius_m + CELL_M + _scan_extra

	for r in range(SCAN_ROWS_PER_FRAME):
		if _scan_row > span:
			break

		var dz: int = _scan_row
		_scan_row += 1

		for dx in range(-span, span + 1):
			var cell: Vector2i = Vector2i(_scan_cx + dx, _scan_cz + dz)
			var centre: Vector2 = (Vector2(cell) + Vector2(0.5, 0.5)) * CELL_M

			if centre.distance_to(_scan_at) > limit:
				continue

			_scan_keep[cell] = true
			var entry = _cells.get(cell)

			if entry != null and not entry["built"] and not entry["busy"]:
				_scan_next = mini(_scan_next, int(entry["retry"]))

			if entry == null:
				_cells[cell] = {"cell": cell, "bufs": {}, "count": 0, "retry": 0, "busy": true, "built": false}
				_pending.append(cell)
			elif not entry["built"] and not entry["busy"] and _scan_now >= int(entry["retry"]):
				entry["busy"] = true
				_pending.append(cell)
			elif entry["built"] and not entry["busy"] and _lod_of(cell, int(entry.get("lod", 0))) != int(entry.get("lod", 0)):
				entry["busy"] = true
				entry["built"] = true
				_pending.append(cell)
			elif entry["built"] and not entry["busy"] and not entry.get("fine", true) and centre.distance_to(Vector2(_center.x, _center.z)) < FINE_GROUND_M:
				# First time in reach of the fine ground: its probes are cast again soon (BUG-006).
				entry["fine"] = true
				_checks.append([cell, _scan_now + int(FINE_CHECK_TIMES[0]), 0, FINE_CHECK_TIMES])
				_checks_due = mini(_checks_due, _scan_now + int(FINE_CHECK_TIMES[0]))

	if _scan_row <= span:
		return

	_scan_active = false
	_next_rescan = _scan_now + (RESCAN_MSEC if not _pending.is_empty() else clampi(_scan_next - _scan_now, RESCAN_MSEC, IDLE_RESCAN_MSEC))
	_scan_next = 1 << 60

	if _pending.size() > 1:
		# Nearest first, in one pass: a bucket per cell ring (sorting 2000 cells with a lambda took about 30 ms).
		var near: Vector2 = Vector2(_center.x, _center.z) / CELL_M      # nearest the player first
		var buckets: Array = []
		buckets.resize(span + 2)

		for n in range(buckets.size()):
			buckets[n] = []

		for cell in _pending:
			# Cells about to be freed (out of reach) or no longer waiting leave the queue here, so it never builds up stale entries.
			if not _scan_keep.has(cell) or not _cells.has(cell) or not _cells[cell]["busy"]:
				continue

			var ring: int = clampi(int((Vector2(cell) + Vector2(0.5, 0.5)).distance_to(near)), 0, span + 1)    # clamped: a NaN centre gave int min
			buckets[ring].append(cell)

		_pending.clear()

		for bucket in buckets:
			_pending.append_array(bucket)

	for cell in _cells.keys():
		if not _scan_keep.has(cell):
			_free_cell_nodes(_cells[cell])
			_cells.erase(cell)

	_scan_keep = {}


# True when ground within RIM_CLEAR_M of grid point (i, j) lies more than RIM_DROP_M lower: the edge of a hole or pit.
# Holes dug in earlier sessions are not in `_dug`, so this reads the rays themselves.
static func _drop_beside(heights: PackedFloat32Array, pps: int, i: int, j: int, reach: int) -> bool:
	var here: float = heights[j * pps + i]

	for dj in range(-reach, reach + 1):
		for di in range(-reach, reach + 1):
			var ni: int = i + di
			var nj: int = j + dj

			if ni < 0 or nj < 0 or ni >= pps or nj >= pps:
				continue

			var other: float = heights[nj * pps + ni]

			if not is_nan(other) and other < here - RIM_DROP_M:
				return true

	return false


# Casts the kept ground hits of the cells that are due again (a few cells a frame). A cell whose ground moved is built again; one whose ground held is
# looked at again later, until CHECK_TIMES runs out.
func _check_ground(now: int) -> void:
	if _checks.is_empty() or now < _checks_due:
		return

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var done: int = 0
	var n: int = _check_at if _check_at < _checks.size() else 0

	if n == 0:
		_check_pass_due = 0x7fffffffffffffff

	var started: int = Time.get_ticks_usec()

	while n < _checks.size() and done < CHECK_CELLS_PER_FRAME and Time.get_ticks_usec() - started < CHECK_USEC:
		var check: Array = _checks[n]
		var entry = _cells.get(check[0])

		if entry == null or not entry["built"] or entry["busy"]:
			_checks.remove_at(n)
			continue

		if now < int(check[1]):
			_check_pass_due = mini(_check_pass_due, int(check[1]))
			n += 1
			continue

		done += 1
		var probes: PackedFloat32Array = entry.get("probes", PackedFloat32Array())
		var moved: bool = false

		for k in range(0, probes.size(), 3):
			if ground_moved(space, probes[k], probes[k + 1], probes[k + 2]):
				moved = true
				break

		if moved:
			entry["busy"] = true
			_pending.push_front(check[0])
			_checks.remove_at(n)
			ground_rebuilds += 1
		elif int(check[2]) + 1 < (check[3] as Array).size():
			check[2] = int(check[2]) + 1
			check[1] = now + int((check[3] as Array)[check[2]])
			_check_pass_due = mini(_check_pass_due, int(check[1]))
			n += 1
		else:
			_checks.remove_at(n)

	# A full pass knows the earliest due time; one cut short by the per-frame caps goes on from here next frame.
	if n >= _checks.size():
		_check_at = 0
		_checks_due = _check_pass_due
	else:
		_check_at = n
		_checks_due = 0


var ground_rebuilds: int = 0             # cells built again because their ground moved after the first build (for the tests and the debug panel)


# True when a ray hit `collider` is the ground, where grass may grow (Dave 1 Jan 2027: "the grass is growing on top of the pile randomly").
# The terrain's collision belongs to the VoxelLodTerrain, which is not a CollisionObject3D. Every game body is one: a log pile's logs, a wagon, a
# boulder, a rock chunk, a building piece, the player. A tree trunk (species_ids) is not the ground either. No grass is laid on any of them.
static func is_ground(collider: Object) -> bool:
	return collider == null or not (collider is CollisionObject3D or collider.has_meta("species_ids"))


# True when the ground under (x, z) is no longer where a cell found it (old_y): the first solid thing below lies more than CHECK_MOVE_M away, or
# nothing is there any more. A trunk in the way says nothing about the ground.
static func ground_moved(space: PhysicsDirectSpaceState3D, x: float, z: float, old_y: float) -> bool:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(Vector3(x, old_y + 2.0, z), Vector3(x, old_y - 60.0, z))   # from just above: a cave roof or a bank above is not hit
	var found: Dictionary = space.intersect_ray(query)

	if found.is_empty():
		return true

	if found["collider"] != null and (found["collider"] as Object).has_meta("species_ids"):
		return false

	return absf(float((found["position"] as Vector3).y) - old_y) > CHECK_MOVE_M


# The height of the ground at (x, z) on the plane through a ground hit `point` with surface normal `normal` (BUG-006). A card is scattered up to half a sample
# spacing from the hit it was given (0.7 m near, up to 2.9 m in the very far band, where a 6 m cell has one ray), and laid at the hit's height it hung
# above the slope on one side and sank into it on the other: far hillsides drew as flat terraces that snapped onto the slope as finer cells replaced them.
# The plane is only a local guide: past a crest or into a gully it points the wrong way, and the caller has refused normals flatter than MIN_SLOPE_Y, so the
# raw lift could reach 4.9 m. It is limited to LIE_MAX_M: the exact lift on ground up to about 27 degrees (the grass thins from 30) at the 2.85 m reach of a
# far card, so ordinary hills are not touched, while a sharp ridge or gully errs by a bounded amount instead of several metres.
const LIE_MAX_M := 1.5
static func lie_y(point: Vector3, normal: Vector3, x: float, z: float) -> float:
	var lift: float = -(normal.x * (x - point.x) + normal.z * (z - point.z)) / maxf(normal.y, 0.01)
	return point.y + clampf(lift, -LIE_MAX_M, LIE_MAX_M)


# Rays for one cell; returns how many were cast.
func _build(cell: Vector2i) -> int:
	# Timers only (Jason, 5 Nov 2026; Steve's lag run after #417: a 106 ms HITCH frame held "grass: build" 48 ms): "grass build: <part>" splits one
	# build into setup (crown list, buffers), rays, and the point loop with its shore, litter and soil lookups summed per cell (the rest of
	# "points" is the card writing). Nothing else changes.
	var t_setup: int = Probe.start()
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var tool: VoxelTool = _terrain.get_voxel_tool()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash(cell)
	var entry: Dictionary = _cells[cell]
	var lod: int = _lod_of(cell, int(entry.get("lod", 0)) if entry["built"] else -1)
	var pps: int = _lod_points(lod)
	var width_scale: float = float((LOD_SCALE if radius_m > 50.0 else LOD_SCALE_SHORT)[lod])
	var big: bool = radius_m > 50.0
	var band_share: float = float(BAND_SHARE[lod]) if big else 1.0
	var spacing: float = CELL_M / float(pps)
	# Lag (Jason, 5 Nov 2026; PC lag run on #401: "grass: build" worst 42 ms): every grass point asked the cover index 8 times (crown depth and the
	# 7 closure spots), and each ask scanned every crown in 3 x 3 index cells of 16 m. The crowns that can reach this cell (plus the 4 m closure
	# reach) are gathered once here; the answers are the same.
	var reach: float = CLOSURE_REACH_M
	var crowns: PackedFloat32Array = _flora.cover.crowns_in(float(cell.x) * CELL_M - reach, float(cell.y) * CELL_M - reach,
			float(cell.x + 1) * CELL_M + reach, float(cell.y + 1) * CELL_M + reach)
	var roofs: bool = _flora.cover.roof_count() > 0
	# Cards are written straight into one MultiMesh buffer per layer: 12 floats of transform (rows of
	# the 3 x 4 matrix) and 4 of custom colour each (about half the cost of building Transform3D and
	# Color objects first).
	var buffers: Array = []
	var counts: Array = []
	# Cells are built once, as they come into grass range, so litter is made for all of them and the
	# engine culls the ones beyond litter_m (visibility_range_end below).
	var litter_here: bool = litter_m > 0.0 and litter_density > 0.0
	var shore_here: bool = shore_m > 0.0 and shore_density > 0.0

	for layer in range(LAYERS.size()):
		var cap: PackedFloat32Array = PackedFloat32Array()
		var share: float = density if layer < GRASS_LAYERS else (litter_density if layer < LITTER_END else shore_density)
		# Grass is drawn thicker by water (up to 1 + LUSH_THICK times the cards), so its buffers hold that many.
		var room: float = 1.0 + LUSH_THICK if layer < GRASS_LAYERS else (1.0 if layer >= LITTER_END else (LITTER_DEEP_TWIGS if LAYERS[layer].get("branch", false) else LITTER_DEEP_LEAVES))
		cap.resize(pps * pps * (int(ceil(float(LAYERS[layer]["per_point"]) * share * room)) + 1) * 16)
		buffers.append(cap)
		counts.append(0)

	var rays: int = 0
	var missed: int = 0
	var dug_here: Array = _dug.get(cell, [])

	# The water round the cell, for lush growth by water (LUSH_M): every wet spot of a grid over the cell and LUSH_M round it, 1 m apart for
	# the near cells and 2 m for the far ones (they have only a few ground points).
	var lush_step: float = LUSH_STEP_M if lod == 0 else 2.0 * LUSH_STEP_M
	var lush_side: int = int(round((CELL_M + 2.0 * LUSH_M) / lush_step)) + 1
	var wet_spots: PackedFloat32Array = PackedFloat32Array()

	for j in range(lush_side):
		for i in range(lush_side):
			var wx: float = float(cell.x) * CELL_M - LUSH_M + float(i) * lush_step
			var wz: float = float(cell.y) * CELL_M - LUSH_M + float(j) * lush_step
			var level: float = _flora.water_level_nearest(wx, wz)

			if not is_nan(level):
				wet_spots.append_array([wx, wz, level])

	# The record brooks and spring heads count as water too (Dave 10 Nov 2026: "all brooks and water ways"), with no level (NAN).
	if brook_spots.is_valid():
		var brook_reach: float = LUSH_M + _brook_half
		wet_spots.append_array(brook_spots.call(float(cell.x) * CELL_M - brook_reach, float(cell.y) * CELL_M - brook_reach, float(cell.x + 1) * CELL_M + brook_reach, float(cell.y + 1) * CELL_M + brook_reach))

	Probe.stop("grass build: setup", t_setup)
	var t_rays: int = Probe.start()
	# All rays first, so a blade can be refused when ground drops away beside it (the rim of a hole, old or new).
	var hits: Array = []
	var heights: PackedFloat32Array = PackedFloat32Array()
	heights.resize(pps * pps)

	for j in range(pps):
		for i in range(pps):
			var x: float = float(cell.x) * CELL_M + (float(i) + rng.randf()) * spacing
			var z: float = float(cell.y) * CELL_M + (float(j) + rng.randf()) * spacing
			var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(Vector3(x, _center.y + 80.0, z), Vector3(x, _center.y - 120.0, z))
			var found: Dictionary = space.intersect_ray(query)
			rays += 1
			hits.append([x, z, found])
			heights[j * pps + i] = NAN if found.is_empty() else float((found["position"] as Vector3).y)

			if found.is_empty():
				missed += 1

	Probe.stop("grass build: rays", t_rays)

	# Under a roof, no grass and no litter (Dave 7 Nov 2026, "leaves floating in the air" in a cave): the rays start 80 m above the player, which in a
	# hill over a deep cave is inside the rock, and a ray from inside rock passes through its back faces and lands on the cave floor, so grass and forest
	# litter were laid in caves, and where the floor under them was later refined they hung in the air. One ray up from a ground hit of the cell: rock or
	# a building roof within ROOF_CHECK_M above it means the cell is covered and gets nothing (a tree's collision does not count).
	var middle: int = (pps * pps) >> 1

	for probe in range(pps * pps):
		var at: int = (middle + probe) % (pps * pps)
		var probe_hit: Dictionary = hits[at][2]

		if probe_hit.is_empty():
			continue

		var floor_at: Vector3 = probe_hit["position"]
		var roof: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(floor_at + Vector3(0.0, 0.3, 0.0), floor_at + Vector3(0.0, ROOF_CHECK_M, 0.0)))

		if not roof.is_empty() and not (roof["collider"] as Object).has_meta("species_ids"):
			for k in hits.size():
				hits[k][2] = {}

		break

	var t_points: int = Probe.start()
	var clear_near: Dictionary = _cell_clears(cell, 0.5 * spacing * 0.95)   # a path patch or placed piece reaches this cell's cards: each is tested where it lands
	var shore_us: int = 0
	var litter_us: int = 0
	var soil_us: int = 0
	var edge_cells: int = int(ceil(RIM_CLEAR_M / spacing))

	for j in range(pps):
		for i in range(pps):
			var x: float = hits[j * pps + i][0]
			var z: float = hits[j * pps + i][1]
			var hit: Dictionary = hits[j * pps + i][2]

			if hit.is_empty():
				continue

			if _drop_beside(heights, pps, i, j, edge_cells):
				continue

			var collider = hit["collider"]

			if not is_ground(collider) or hit["normal"].y < MIN_SLOPE_Y:
				continue

			var point: Vector3 = hit["position"]

			if not dug_here.is_empty() and _in_dug(dug_here, point):
				continue

			var water: float = _flora.water_level_at(x, z)

			if shore_here:
				var t0: int = Time.get_ticks_usec()
				_put_shore(buffers, counts, rng, point, spacing, water)
				shore_us += Time.get_ticks_usec() - t0

			# No grass under the drawn water: the blended surface where it is drawn, else the nearest wet corner's level. (It skipped up to an 8 m
			# square from the water's highest corner + 0.3 m, so every bank had a bare strip: Dave 10 Nov 2026.)
			var surface: float = _flora.water_surface_at(x, z)

			if is_nan(surface):
				surface = _flora.water_level_nearest(x, z)

			if not is_nan(surface) and point.y < surface - _grass_under:
				continue

			if not clear_near.is_empty() and _cleared_in(clear_near["spots"], x, z):   # only the clearings that reach this cell (Hob's wagon keeps ~60 spots always)
				continue

			if not bare.is_empty() and _bare_at(x, z):
				continue

			# Owner (2026-10-21): under a big crown almost no grass except at the edge of its canopy footprint,
			# and a floor so covered in leaves and twigs that no ground shows. `under` is 0 at the drip line, 1 at the trunk.
			var under: float = crown_depth_in(crowns, Vector3(x, point.y + 1.0, z))

			if litter_here and under > 0.0 and litter_cards + int(counts[3]) + int(counts[4]) < litter_cap:
				var t1: int = Time.get_ticks_usec()
				_put_litter(buffers, counts, rng, point, spacing, under, clear_near)
				litter_us += Time.get_ticks_usec() - t1

			var t2: int = Time.get_ticks_usec()
			var soil: int = _grass_soil(tool, point - hit["normal"] * 0.4)
			soil_us += Time.get_ticks_usec() - t2

			if soil < 0:
				continue

			if Layout.is_wetland(soil) and Puddles.pool_at(x, z, soil, hit["normal"].y) > 0.3:
				continue                                                                       # no blades in a wetland's standing water

			var short_soil: float = minf(1.0 / float(GRASS_SOILS[soil]), SHORT_SOIL_LIFT)       # the short grass's soil share is lifted to near 1 (see the short layer below)
			var thick: float = float(GRASS_SOILS[soil]) * _cover_at(x, z, hit["normal"].y)
			# Owner (2026-10-20): in a closed forest the litter and shade under the trees stop the grass; in
			# open fields and sparse trees it grows right up to and under them. Closure thins it gradually.
			thick *= 1.0 - 0.95 * smoothstep(0.4, 0.9, _closure_in(crowns, roofs, x, point.y, z))
			thick *= 1.0 - 0.96 * smoothstep(CROWN_GRASS_FROM, CROWN_GRASS_TO, under)

			# The ground grass thins round a plumed tall-grass patch (Dave 2026-10-31: the patches must stand out): a third of it within about 2 m of a plant.
			if _flora.near_plume(x, z):
				thick *= PLUME_THIN

			if thick < 0.04:
				continue

			var base: Color = _soil_color.get(soil, Color(0.3, 0.4, 0.2))
			var green: Color = Color(0.46, 0.58, 0.28).lerp(base, 0.2)

			if WET_GRASS_TINT.has(soil):
				green = green.lerp(WET_GRASS_TINT[soil], 0.6)
			# Patches: yellower where the tint noise is high; tall grass where the patch noise is.
			var warm: float = clampf(_tint.get_noise_2d(x, z) * 1.4, 0.0, 1.0)
			green = green.lerp(Color(0.68, 0.64, 0.30), warm * 0.55)
			var meadow: float = _patch.get_noise_2d(x, z)

			# Wet ground (owner, 2026-10-20: the tall grass "needs to be thicker around water"; Dave 9 Nov 2026: all of it thicker and taller,
			# back to normal 6 m from the water): 1 at the water's edge, 0 from LUSH_M.
			var wet: float = lush(0.0, point.y - surface) if not is_nan(surface) and point.y < surface + 0.3 else lush_near(wet_spots, point, _brook_half)

			for layer in range(GRASS_LAYERS):
				if layer == 0 and lod > 0:
					continue

				if layer == 2 and lod > TALL_MAX_LOD:
					continue

				# Owner (2026-10-21): all the grass has the same draw distance, so the short grass is drawn in
				# the far bands too (it used to stop at 85 percent of the reach and drop out of the far bands).
				var want: float = float(LAYERS[layer]["per_point"]) * density * band_share * (1.0 + LUSH_THICK * wet)
				var count: int = int(want) + (1 if rng.randf() < want - floorf(want) else 0)
				var chance: float = thick

				if layer == 2:
					# Tall grass only in meadow patches, thinning toward their edges; by water it grows everywhere.
					chance = lerpf(thick * clampf((meadow - 0.05) * 3.0, 0.0, 1.0) * 0.9, thick, wet)
				elif layer == 1:
					# Owner (2026-10-21): the short grass should cover about 98 percent of the ground. Poor soils
					# no longer halve it (soil 4 was 0.5) and meadow patches thin it only a little.
					chance = thick * short_soil * (1.0 - clampf((meadow - 0.2) * 1.5, 0.0, 0.25))

				for k in range(count):
					if rng.randf() > chance:
						continue

					var ox: float = point.x + rng.randf_range(-0.5, 0.5) * spacing * 0.95
					var oz: float = point.z + rng.randf_range(-0.5, 0.5) * spacing * 0.95

					if not clear_near.is_empty() and _kept_off(ox, oz, clear_near):
						continue

					var kept: float = _far_share(Vector2(ox - _center.x, oz - _center.z).length(), layer) if layer >= 1 else 1.0

					if kept < 1.0 and rng.randf() > kept:
						continue

					var size: float = rng.randf_range(0.75, 1.15)
					var yaw: float = rng.randf() * TAU
					var sy: float = size * rng.randf_range(0.8, 1.15) * (1.0 + LUSH_TALL * wet)

					if not clear_near.is_empty():
						sy *= _clear_height(clear_near["spots"], ox, oz)   # the grass slopes down to a clearing, no wall
					var cy: float = cos(yaw) * size * width_scale
					var sny: float = sin(yaw) * size * width_scale
					var shade: float = rng.randf_range(0.82, 1.15)
					var buffer: PackedFloat32Array = buffers[layer]
					var o: int = int(counts[layer]) * 16
					counts[layer] = int(counts[layer]) + 1
					buffer[o] = cy
					buffer[o + 1] = 0.0
					buffer[o + 2] = sny
					buffer[o + 3] = ox
					buffer[o + 4] = 0.0
					buffer[o + 5] = sy
					buffer[o + 6] = 0.0
					buffer[o + 7] = lie_y(point, hit["normal"], ox, oz) - 0.03
					buffer[o + 8] = -sny
					buffer[o + 9] = 0.0
					buffer[o + 10] = cy
					buffer[o + 11] = oz
					# A slight hue shift per card keeps a field from looking stamped.
					buffer[o + 12] = green.r * shade * rng.randf_range(0.93, 1.07)
					buffer[o + 13] = green.g * shade
					buffer[o + 14] = green.b * shade * rng.randf_range(0.9, 1.1)
					buffer[o + 15] = kept
					buffers[layer] = buffer

	var now_us: int = Time.get_ticks_usec()
	Probe.stop("grass build: points", t_points)
	Probe.stop("grass build: shore", now_us - shore_us)
	Probe.stop("grass build: litter", now_us - litter_us)
	Probe.stop("grass build: soil", now_us - soil_us)
	entry["busy"] = false

	if missed * 2 > rays:
		# The ground collision is not ready here yet; try again later.
		# Back off: a cell with no ground collision (beyond its range) is tried again after 0.5, 1, 2, 4, 8 s.
		var fails: int = int(entry.get("fails", 0))
		entry["fails"] = mini(fails + 1, 4)
		entry["retry"] = Time.get_ticks_msec() + (RETRY_MSEC << fails)
		return rays

	entry["built"] = true
	entry["lod"] = lod
	cells_built += 1
	var probes: PackedFloat32Array = PackedFloat32Array()
	var step: int = maxi(1, int(float(hits.size()) / float(CHECK_PROBES)))

	for n in range(0, hits.size(), step):
		if not (hits[n][2] as Dictionary).is_empty() and probes.size() < CHECK_PROBES * 3:
			probes.append_array(PackedFloat32Array([hits[n][0], hits[n][1], heights[n]]))

	entry["probes"] = probes
	_checks.append([cell, Time.get_ticks_msec() + int(CHECK_TIMES[0]), 0, CHECK_TIMES])
	entry["fine"] = Vector2(_center.x, _center.z).distance_to((Vector2(cell) + Vector2(0.5, 0.5)) * CELL_M) < FINE_GROUND_M
	_checks_due = mini(_checks_due, Time.get_ticks_msec() + int(CHECK_TIMES[0]))
	_free_cell_nodes(entry)      # a rebuilt cell swaps its cards in the same frame

	for layer in range(LAYERS.size()):
		var count: int = int(counts[layer])

		if count == 0:
			continue

		var buffer: PackedFloat32Array = buffers[layer]
		buffer.resize(count * 16)
		entry["bufs"][layer] = buffer
		_dirty[_group_of(cell)] = true

		if layer >= LITTER_END:
			entry["shore"] = int(entry.get("shore", 0)) + count
			shore_cards += count
		elif layer >= GRASS_LAYERS:
			entry["litter"] = int(entry.get("litter", 0)) + count
			litter_cards += count
		else:
			entry["count"] += count
			tufts += count

	_hide_taken(cell)   # a branch someone took stays gone when its cell is built again (protocol 160)
	return rays


# Lush growth by water at distance_m from the water's edge, on ground above_m over it (near_water_growth.gd growth_near_water).
static func lush(distance_m: float, above_m: float) -> float:
	return NearWater.growth_near_water(distance_m, above_m)


# Lush growth at a ground point from the wet spots round its cell (x, z, water level triples): the nearest one sets the distance and the level.
# A spot with no level (NAN) is a record brook or a spring head: water brook_half_m round it, at any height.
static func lush_near(wet_spots: PackedFloat32Array, point: Vector3, brook_half: float = 0.0) -> float:
	var best: float = INF
	var level: float = NAN

	for k in range(0, wet_spots.size(), 3):
		var dx: float = wet_spots[k] - point.x
		var dz: float = wet_spots[k + 1] - point.z
		var d: float = sqrt(dx * dx + dz * dz) - (brook_half if is_nan(wet_spots[k + 2]) else 0.0)

		if d < best:
			best = d
			level = wet_spots[k + 2]

	return lush(maxf(best, 0.0), point.y - level) if best < INF else 0.0


# One ground sample at the water's edge (water is the surface level here or NAN): pebbles on the dry bank
# and on the shallow bed under clear water, reeds along still water only (ponds and lakes, not the current).
func _put_shore(buffers: Array, counts: Array, rng: RandomNumberGenerator, point: Vector3, spacing: float, water: float) -> void:
	var depth: float = -1.0           # metres of water over the ground here; negative: dry
	var edge: float = -1.0            # how far above the nearest water the dry ground lies; negative: no water near

	if not is_nan(water):
		depth = water - point.y
	else:
		edge = 99.0

		for d in [Vector2(2.5, 0.0), Vector2(-2.5, 0.0), Vector2(0.0, 2.5), Vector2(0.0, -2.5)]:
			var near: float = _flora.water_level_at(point.x + d.x, point.z + d.y)

			if not is_nan(near):
				edge = minf(edge, point.y - near)

		if edge > 1.0:
			return

	var still: bool = _flora.water_speed_at(point.x, point.z) < 0.35
	var bank: float = 1.0 - clampf(edge / 1.0, 0.0, 1.0) if depth < 0.0 else 1.0 - clampf(depth / 0.9, 0.0, 1.0)

	if bank <= 0.0:
		return

	for layer in range(LITTER_END, LAYERS.size()):
		if LAYERS[layer].get("boulder", false) or (LAYERS[layer].get("pebble", false) and not SCENERY_PEBBLES):
			continue

		var reed: bool = LAYERS[layer].get("reed", false)
		var shell: bool = LAYERS[layer].get("shell", false)
		var wrack: bool = LAYERS[layer].get("wrack", false)

		if (shell or wrack) and (depth >= 0.0 or edge > (0.7 if shell else 0.3)):
			continue   # beach scenery lies on the dry strand only; wrack at the very edge

		if reed and not (still and depth < 0.4 and (depth >= 0.0 or edge < 0.6)):
			continue

		var want: float = float(LAYERS[layer]["per_point"]) * shore_density * (1.0 if reed else bank)
		var count: int = int(want) + (1 if rng.randf() < want - floorf(want) else 0)

		for k in range(count):
			var ox: float = point.x + rng.randf_range(-0.5, 0.5) * spacing * 0.95
			var oz: float = point.z + rng.randf_range(-0.5, 0.5) * spacing * 0.95
			var yaw: float = rng.randf() * TAU
			var c: float = cos(yaw)
			var s: float = sin(yaw)
			var size: float = rng.randf_range(0.5, 1.3) if reed else (rng.randf_range(0.04, 0.09) if shell else (rng.randf_range(0.2, 0.45) if wrack else rng.randf_range(0.07, 0.22)))
			var tall: float = size * rng.randf_range(0.8, 1.2) if reed else size * rng.randf_range(0.5, 1.0)
			var shade: float = rng.randf_range(0.8, 1.1)
			var buffer: PackedFloat32Array = buffers[layer]
			var o: int = int(counts[layer]) * 16
			counts[layer] = int(counts[layer]) + 1
			buffer[o] = c * size
			buffer[o + 1] = 0.0
			buffer[o + 2] = s * size
			buffer[o + 3] = ox
			buffer[o + 4] = 0.0
			buffer[o + 5] = tall
			buffer[o + 6] = 0.0
			buffer[o + 7] = point.y - 0.04
			buffer[o + 8] = -s * size
			buffer[o + 9] = 0.0
			buffer[o + 10] = c * size
			buffer[o + 11] = oz

			if reed:
				buffer[o + 12] = 0.62 * shade
				buffer[o + 13] = 0.68 * shade
				buffer[o + 14] = 0.36 * shade
			elif shell:
				# Shells: cream, pink-white, blue-grey and a few rusty ones.
				var hue: float = rng.randf()
				buffer[o + 12] = (0.85 if hue < 0.5 else (0.78 if hue < 0.8 else 0.6)) * shade
				buffer[o + 13] = (0.8 if hue < 0.5 else (0.7 if hue < 0.8 else 0.62)) * shade
				buffer[o + 14] = (0.68 if hue < 0.5 else (0.68 if hue < 0.8 else 0.64)) * shade
			elif wrack:
				buffer[o + 12] = 0.24 * shade
				buffer[o + 13] = 0.22 * shade
				buffer[o + 14] = 0.1 * shade
			else:
				# Rounded river stones: pale grey, warm grey and brown, darker where wet.
				var wet: float = 0.8 if depth >= 0.0 else 1.0
				var warm: float = rng.randf()
				buffer[o + 12] = (0.42 + 0.14 * warm) * shade * wet
				buffer[o + 13] = (0.4 + 0.1 * warm) * shade * wet
				buffer[o + 14] = (0.37 + 0.04 * warm) * shade * wet

			buffer[o + 15] = 1.0
			buffers[layer] = buffer


# One ground sample under a crown: leaf cards and, now and then, a dead branch (layers GRASS_LAYERS on).
func _put_litter(buffers: Array, counts: Array, rng: RandomNumberGenerator, point: Vector3, spacing: float, under: float, clear_near: Dictionary) -> void:
	var deep: float = smoothstep(CROWN_LITTER_FROM, CROWN_LITTER_TO, under)
	var rim: float = smoothstep(0.0, 0.12, under)   # litter thins out to nothing at the drip line, no sharp circle

	for layer in range(GRASS_LAYERS, LITTER_END):
		# Deeper under the crown the floor gets up to LITTER_DEEP_LEAVES / LITTER_DEEP_TWIGS times the litter.
		var want: float = rim * float(LAYERS[layer]["per_point"]) * litter_density * (1.0 + deep * ((LITTER_DEEP_TWIGS if LAYERS[layer].get("branch", false) else LITTER_DEEP_LEAVES) - 1.0))
		var count: int = int(want) + (1 if rng.randf() < want - floorf(want) else 0)
		var branch: bool = LAYERS[layer].get("branch", false)

		for k in range(count):
			var ox: float = point.x + rng.randf_range(-0.5, 0.5) * spacing * 0.95
			var oz: float = point.z + rng.randf_range(-0.5, 0.5) * spacing * 0.95

			if not clear_near.is_empty() and _kept_off(ox, oz, clear_near):
				continue

			var yaw: float = rng.randf() * TAU
			var c: float = cos(yaw)
			var s: float = sin(yaw)
			var along: float = rng.randf_range(0.45, 1.3) if branch else rng.randf_range(0.8, 1.3)
			var across: float = rng.randf_range(0.8, 1.4) if branch else along
			var shade: float = rng.randf_range(0.75, 1.1)
			var buffer: PackedFloat32Array = buffers[layer]
			var o: int = int(counts[layer]) * 16
			counts[layer] = int(counts[layer]) + 1
			buffer[o] = c * along
			buffer[o + 1] = 0.0
			buffer[o + 2] = s * across
			buffer[o + 3] = ox
			buffer[o + 4] = 0.0
			buffer[o + 5] = 1.0
			buffer[o + 6] = 0.0
			# Leaf cards lie a hair apart so overlapping ones do not flicker.
			buffer[o + 7] = point.y - 0.03 + (0.0 if branch else rng.randf() * 0.025)
			buffer[o + 8] = -s * along
			buffer[o + 9] = 0.0
			buffer[o + 10] = c * across
			buffer[o + 11] = oz

			if branch:
				# Weathered grey-brown wood, dark and thin, unlike the pale sticks of loose world items.
				buffer[o + 12] = 0.2 * shade
				buffer[o + 13] = 0.15 * shade
				buffer[o + 14] = 0.11 * shade
			else:
				buffer[o + 12] = shade
				buffer[o + 13] = shade * rng.randf_range(0.9, 1.05)
				buffer[o + 14] = shade * rng.randf_range(0.85, 1.0)

			buffer[o + 15] = 1.0
			buffers[layer] = buffer


# How closed the canopy is around a spot, 0 (open field) to 1 (every sample under a crown): seven points
# within 4 m, tested against the shared cover index. Scattered trees give about 0.15 to 0.3, a forest 1.
const CLOSURE_REACH_M := 4.5             # the farthest CLOSURE_OFFSETS spot (4 m) plus a margin


# _closure from a cell's own crown list (Cover.Index.crowns_in); roofs still come from the index.
func _closure_in(crowns: PackedFloat32Array, roofs: bool, x: float, y: float, z: float) -> float:
	var covered: int = 0

	for d in CLOSURE_OFFSETS:
		var pos: Vector3 = Vector3(x + d.x, y + 1.0, z + d.y)

		if (roofs and _flora.cover.roofed(pos)) or covers_in(crowns, pos):
			covered += 1

	return float(covered) / float(CLOSURE_OFFSETS.size())


# Cover.Index.covers for crowns only, from a list of crown rows.
static func covers_in(crowns: PackedFloat32Array, pos: Vector3) -> bool:
	for n in range(0, crowns.size(), 4):
		var ox: float = pos.x - crowns[n]
		var oz: float = pos.z - crowns[n + 1]

		if ox * ox + oz * oz <= crowns[n + 2] * crowns[n + 2] and pos.y <= crowns[n + 3]:
			return true

	return false


# Cover.Index.crown_depth from a list of crown rows.
static func crown_depth_in(crowns: PackedFloat32Array, pos: Vector3) -> float:
	var best: float = 0.0

	for n in range(0, crowns.size(), 4):
		var ox: float = pos.x - crowns[n]
		var oz: float = pos.z - crowns[n + 1]
		var r2: float = crowns[n + 2] * crowns[n + 2]

		if ox * ox + oz * oz < r2 and pos.y <= crowns[n + 3]:
			best = maxf(best, 1.0 - sqrt((ox * ox + oz * oz) / r2))

	return best


func _closure(x: float, y: float, z: float) -> float:
	var covered: int = 0

	for d in CLOSURE_OFFSETS:
		if _flora.cover.covers(Vector3(x + d.x, y + 1.0, z + d.y)):
			covered += 1

	return float(covered) / float(CLOSURE_OFFSETS.size())


# Share of the grass that holds at a spot of the given slope: full on level ground, thinning
# toward steep faces in patches, nothing on rock. The ground shader fades the soil colour by
# the same rule (ground_material.gd), so grass and green ground agree; a ledge has a level
# surface of its own, so it keeps its grass on a steep face.
func _cover_at(x: float, z: float, normal_y: float) -> float:
	var slope: float = 1.0 - clampf(normal_y, 0.0, 1.0)
	var noise: float = _cover.get_noise_2d(x, z) * 0.5 + 0.5
	return 1.0 - smoothstep(COVER_FROM, COVER_TO, slope + (noise - 0.5) * 0.24)


# The soil id at a point if it carries grass, else -1 (rock, ore, sand, snow...).
func _grass_soil(tool: VoxelTool, point: Vector3) -> int:
	var cell: Vector3i = Vector3i(point.floor())
	tool.channel = Layout.CHANNEL_RESOURCE

	if tool.get_voxel(cell) > 0:
		return -1

	tool.channel = Layout.CHANNEL_MATERIAL
	var material: int = tool.get_voxel(cell)

	if GRASS_SOILS.has(material):
		return material

	return -1
