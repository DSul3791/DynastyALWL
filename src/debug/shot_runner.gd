extends Node

# Reference stills from the real world (cloud, lavapipe or a real GPU). The client creates this when
# started with --shots. Each shot: fly to a point, face a direction, freeze the game clock at an hour,
# optionally force the weather, wait for the ground and flora to stream in, save the 3D view as a PNG.
#
#   --shots="name:x,agl,z,yaw_deg,pitch_deg,hour[,weather];name2:..."   (weather: clear, storm, rain, snow, mist, seafog; live or any other name keeps the world's weather; empty fields are dropped)
#   an 8th number (m/s) shows the third-person body walking at that speed, seen from the side (e.g. 4 = walk, 8 = run)
#   agl is metres above the ground at x,z (a NEGATIVE y is an absolute height in metres instead): the runner asks the server where the ground is there, starts the
#   body 1 m above it (held, so unloaded ground cannot be fallen through), waits until the ground under it has collision, then goes to the ground height plus agl
#   --shot-dir=DIR      where the PNGs go (default user://shots)
#   --shot-wait=S       seconds after connecting before the first shot (default 60)
#   --shot-settle=S     seconds per shot for streaming after the move (default 25)
#   --shot-cost         also print primitives, draw calls and objects with the sun shadows off and the flora hidden
#   --shot-admin        show the F3 debug lines in the pictures
#   --shot-item=ITEM    a picture set of one item lying on the ground (id or name): give, drop, hide the player, HUD, grass and flora, then four views (front, side, top,
#                       diag) 0.2 to 1.5 m away aimed at it, each logged with the pose read back and the fill of the frame (FAILED under a third, exit code 1);
#                       --shot-item-at=X,Z drops it there instead of 1 m ahead of the shot position (item_cam.gd)
#   --shot-stance=NAME  hold a stance (stand, crouch, sit, lie) so the third-person body shows that pose (use with --cam left, --walk 0)
#   --shot-skill=SKILL:VALUE  an admin skill set 6 s after connecting (look rig --skill): e.g. tracking:5 to see the trail signs (data/look/trail_signs.json)
#   --shot-animals=bear,deer[,young_bear]  one animal of each in a row 4 m ahead of the player, built by the game's own animal view (a realistic
#                       model from data/animals/models.json when its files are there, else the code body; a young_ prefix draws it at young size), standing in its graze clip
#   --shot-animal-at=S  the --shot-animals row's clip held at S seconds in (a once clip otherwise ends on its last pose before the picture)
#   --shot-animal-role=R  (dead: each lies as its own dead body; carcass: the old hand-built body) the --shot-animals row plays role R's clip instead (21: the drink, docs/design/animals_drink_client_design.md; 3: alert; 10 the warn, 16 the jaw-pop;
#                       walk, trot or run: the gait clip a moving or fleeing animal plays), and logs which clip each played. The row hides grass and plants
#   --shot-bow=STATE[:DRAW]  hold a given bow in this pose: idle (ready to shoot, the string at rest), raised[:0 to 1] (the string drawn that far) or drawn (at the jaw);
#                       first person keeps the arms on and ten stone arrows are given too (the nocked arrow shows only with arrows in the pack);
#                       look rig --cam left|right shows the body with the bow at its side
#   --shot-draw         with a bow given (--shot-item=... bow): keep it up and drawing as if right were held, each frame (held_item rig_drawing), so the crosshair,
#                       the sway and arrows loosed into trunks can be pictured (the rig cannot hold the mouse; Dino 10 Nov 2026)
#   --shot-lit          with a torch or lantern given (--shot-give=wooden_lantern): its flame burns in every picture. Its fuel (candle, lamp oil) is given
#                       too, a dark one is lit, first person keeps the arms on so the flame hangs in the drawn hand (with the arms off it sat on the hidden
#                       body's hand, and a light under a hidden node gives no light: Dino's black lantern shots, 10 Nov 2026), the held light stays on beside a
#                       fire light at Low, and each picture logs the flame's state. Without it a dark one given (--shot-give=wooden_lantern_dark) stays dark
#   --shot-sway         let the drawn bow's sway turn the camera as in play (terrain_client shot_sway): the rig's shot_lock otherwise holds the view still
#   --shot-flora-gap=M  metres between the plants of a --flora row (default 1.5; trees 15); a --flora row also hides the NPCs
#   --shot-nograss      hide the grass; --shot-right puts the third-person camera on the body's right (look rig)
#   --shot-ride=horse   (or donkey; the server needs --open-admin) G1 riding: once landed, one is spawned 2 m ahead, tamed, saddled and mounted by
#                       the real taming code (ACT_ADMIN_RIDE), then ridden RIDE_WALK_M on at its walk; the pictures follow. One spot per ride run. Side view:
#                       look_rig.sh --cam right --dist 5. On a kept server each run leaves a tame animal and a Food bowl
#   --shot-ready=held   a held-item picture (look rig --give/--item): no fixed waits. The first shot starts once the ground under the player is in
#                       (--shot-wait is only the most it waits); the item is given as soon as the pack arrives and held as soon as it is in
#                       it; the settle ends once the voxel engine has no work left and the
#                       item is drawn in the hand (--shot-settle is only the most it waits). One "shot runner: timing" line per picture says where the time went.
#   --shot-plan=NAME    a saved hammer plan (user://building_plans.json, or --shot-plan-file=PATH) set down as blueprint sites at --shot-plan-at=X,Z, turned
#                       --shot-plan-yaw=DEG (0: its front faces +Z, south): a hammer is given, then every piece is sent as the hammer's plan placing sends it, and the
#                       shots wait 12 s for the sites; --shot-plan-rel=DX,DZ sets the anchor DX, DZ metres from the first shot's spot instead; a plan file of
#                       one plan ({"name", "pieces"}) is taken whatever the name; each piece and what the server said is printed (the office plan thread, 18 Dec 2026)
#   --shot-ghost=BP     the hammer's placing ghost of blueprint BP (data/items/blueprints.json key) shows in every shot (after --shot-plan's sites, if any):
#                       the hammer is held and BP picked, and each shot prints "shot runner: ghost BP at POS turned DEG snapped BOOL state S" (QA #241)
#   --shot-angles="name:deg:dist;..."  with a third-person shot: one picture per entry, all in one start, the camera deg round the body from its front
#                       (0 front, 90 its left, -90 its right, 180 behind) dist m away (under 2 m it aims at the held item); frames <name>_<angle>.png
#
# yaw 0 faces -Z (north), 90 faces -X, -90 faces +X (Godot rotation about Y). Quits after the last shot.

const Net := preload("res://src/stream/terrain_net.gd")
const FreezeWatch := preload("res://src/debug/freeze_watch.gd")   # its frame parts split the frametime line (scripts, draw, physics)
const GroundMaterial := preload("res://src/client/ground_material.gd")
const LookTable := preload("res://src/client/look_table.gd")
const ItemCam := preload("res://src/debug/item_cam.gd")
const AvatarDriver := preload("res://src/client/character/avatar_driver.gd")
const StanceScript := preload("res://src/client/stance.gd")
const BuildingLookScript := preload("res://src/client/building_look.gd")
const StructureLookScript := preload("res://src/shared/structure_look.gd")
const ModelFilesScript := preload("res://src/client/model_files.gd")
const NpcCamp := preload("res://src/shared/npc_camp.gd")

var client = null
var shots: Array = []
var dir: String = "user://shots"
var wait_s: float = 60.0
var settle_s: float = 25.0

var _index: int = -1
var bow_drawing: bool = false   # --shot-draw
var bow_sway: bool = false      # --shot-sway
var shot_lit: bool = false      # --shot-lit
var _started: bool = false         # the body stands at the shot's start, START_ABOVE_M over the ground (aerial and absolute shots: at their own height)
var _surface_y: float = NAN        # the server's ground height at the shot's x,z (protocol 45), NAN until it answers
var _surface_asked_msec: int = 0
var _placed: bool = false           # the body is at the shot's own height (the ground under the start had collision)
var _anchor_told_msec: int = 0        # when the kit-placing shot told the server where the player really is
var _landed: bool = false          # the camera stands where the shot wants it (checked once per spot); the settle time runs from here
var _land_failed: bool = false
var force_land_fail: bool = false  # --shot-force-land-fail: the wanted height is 50 m off what the body is given, so the landing check must report FAILED (a test of the check)
var _want_y: float = 0.0
var _placed_ground: float = NAN     # the ground reading the shot was placed on (relative heights only); re-read after each settle
var _ground_rechecks: int = 0       # how many times this shot was placed again on a newer ground reading (at most RECHECK_MAX)
var _ground_steady: bool = false    # the last re-read agreed with the one the shot stands on: no more re-reads for this shot
var _placed_msec: int = 0
var _ground_wait_msec: int = 0
var _moved_msec: int = 0
var _hour: float = 12.0
var _weather: String = ""
var _busy: bool = false
var costs: bool = false
var admin_text: bool = false
var no_grass: bool = false
var no_plants: bool = false        # subject shots (--shot-pieces, --shot-showroom, held items): the plant layer (trees, reeds, bushes) is hidden, so a reed bed cannot hide the subject (Lane A 20 Nov 2026 at the new spawn)
var spawn_facing: bool = false     # --shot-spawn-facing: the shot faces the way a character set down there faces (npc_camp.gd face_fire_yaw), not its yaw
var bow_pose: String = ""        # --shot-bow=STATE[:DRAW]
var item_mode: bool = false        # --shot-item (see the header)
var item_at: Vector2 = Vector2(INF, INF)
var _item_built: bool = false
var _item_spot: Vector3 = Vector3.ZERO
var _item_failed: bool = false
var _item_checked: int = 0         # item views judged; a run that ends with fewer than ITEM_VIEWS is a failure, not a silent pass
const ITEM_VIEWS := 4
const MINE_LEN_M := 20.0          # a Mine shaft section (structures.json mine_shaft mine: len_m, h_m)
const MINE_H_M := 2.4
const BODY_HALF_HEIGHT := 0.9      # half the standing capsule (stance.gd SHAPE_HEIGHT[STAND]): the body origin above the feet
var _item_box: AABB = AABB()
var _item_node: Node3D = null
var _item_tries: int = 0
var _item_views: Array = []
var drop_settle_ms: int = 3000
var place_it: bool = false
var light_it: bool = false
var _lit_sent: bool = false
var fell_mode: String = ""       # --shot-fell=flat|steep: fells the flattest (or steepest) loaded tree, then chops its stump; pictures fell_before, fell_falling, fell_resting, stump_chop, stump_gone
var _fell_step: int = 0
var _fell_t: int = 0
var _fell_tree: Array = []
var _fell_trunk: int = 0
var _fell_stump: int = 0
var _fell_extra: Dictionary = {}   # the fallen tree's stump extra (yaw, length, radius), kept
var _fell_up: Vector2 = Vector2.ZERO
var skill_set: String = ""      # --shot-skill=SKILL:VALUE: an admin skill set 6 s after connecting (e.g. tracking:5 for the trail signs)
var _skill_sent: bool = false
var mine_shot: String = ""      # --shot-mine=open|done[-vein]: a Mine shaft section laid into the ground 1 m ahead once the body has landed, its roof under the ground at its far end (the rig's server is open admin), grass and plants hidden, the views on it; open (its green guide) or dug out with its timbers; -vein lays it along the nearest mine vein the client holds, beside it, its middle height on the line (the ore colour on its side wall)
var _mine_sent: bool = false
var ride_kind: String = ""      # --shot-ride=horse|donkey (G1 riding): spawned 2 m ahead, tamed, saddled and mounted by the real code, ridden RIDE_WALK_M on
var _ride: Dictionary = {}      # the ride's progress: sent_msec, fwd, from (the spot it set off from)
const RIDE_WALK_M := 6.0
const RideRules := preload("res://src/shared/ride_rules.gd")
const FX_ONLY_ON := {"splashes": "hard open ground (rock, gravel, sand; turf a tenth as much)", "worn_earth": "bare ground, not meadow turf", "grass_reach": "meadow turf", "side_projections": "slopes and rock faces"}   # looks the ground check can only judge where they show
var ground_check: bool = false  # --shot-ground-check: each live ground look (wet, snow, cloud shadows, puddles, splashes, caustics, worn earth, the grass's reach, side projections, summit snow, bog rust, waterfall damp) set off and on in turn on the ground already drawn, the changed pixels counted: PASS proves it reaches every chunk (ground_material.gd GLOBALS)
var _ground_check_set: bool = false
var _fx_a: Image = null         # the ground check's "off" picture of the pair being taken
var _fx_noise: float = 0.0      # the share of pixels that change with nothing changed (wind, clouds): a look must beat it
var give_item: String = ""      # --shot-give=ITEM[:N]: an admin give 8 s after connecting (a large log goes onto the shoulder)
var give_count: int = 1
var _stance_msec: int = 0
var stance_index: int = -1      # --shot-stance=stand|crouch|sit|lie: holds that stance for the whole run (third-person body poses; the stance script is client.stance)
var _given: bool = false
var plan_name: String = ""          # --shot-plan=NAME: a saved plan placed before the shots
var ghost_bp: String = ""           # --shot-ghost=BP: the placing ghost of this blueprint shows in the shots (QA #241)
var _ghost_set: bool = false
var plan_file: String = "user://building_plans.json"
var plan_at: Vector2 = Vector2.ZERO
var plan_yaw: float = 0.0
var _plan_sent: Array = []         # the placements sent: [{bp, pos, yaw}], checked against the world's sites before the shots
var _plan_notices: Dictionary = {}  # server notice text -> how many times it came while the plan went in
var _plan_reported: bool = false
var _plan_seen: int = -1           # sites plus refusals last counted: the report waits until it stops changing (a 642-piece plan answers for longer than 12 s)
var _plan_quiet_msec: int = 0
var _plan_refusals: Array = []      # each refusal's text, in the order the server sent them (it answers the pieces in order)
const PLAN_QUIET_MSEC := 12000
var plan_clear: bool = false        # --shot-plan-clear: move the plan (and the camera with it) to the nearest spot with no tree or structure in its footprint and flat ground
var plan_rel: bool = false          # --shot-plan-rel=DX,DZ: plan_at is metres from the first shot's spot
var _plan_state: int = 0            # 0 not started, 1 hammer given, 2 moved by --shot-plan-clear and waiting, 3 anchor sent and waiting, 4 all sent
var _plan_pending: Array = []       # the pieces to send once the server knows the moved body (state 2)
const PLAN_MOVE_WAIT_MS := 8000     # after a --shot-plan-clear move: the server must have the new position before the pieces go, or they are "Too far to place that"
var _plan_msec: int = 0
var drop_it: bool = false      # --shot-drop: then drop all of it onto the ground 2.2 m ahead (a real drop)
var _dropped: bool = false
var _drop_msec: int = 0
var dig_steps: int = 0         # --shot-dig=N: dig N times (Dave's recipe: shovel in hand, look down, click, step forward, repeat), then turn round and look back along the trail
var _dig_i: int = 0
var _dig_next_msec: int = 0
var _dig_level: bool = false
var _dig_ballast: bool = false
var heavy: bool = false      # --shot-heavy: 400 stones in the pack first, so the dig yield spills onto the ground instead of going into the pack
var _dig_dropped: bool = false
var _dig_pitch0: float = 0.0
var look_down_deg: float = -50.0      # --shot-lookdown=DEG: the pitch for ground tests (drop, dig, seeded pile); the spot fills the middle of the picture (TEST_RECIPE.md)
var back_m: float = 1.0               # --shot-back=M: the short step back before the picture
var drop_dist_m: float = 1.0          # --shot-drop-dist=M: where a --shot-drop lands ahead of the player
var expect: String = ""               # --shot-expect="text": written to the log with the state line
var ground_test: bool = false         # set by --shot-drop, --shot-dig or --shot-ground: step back and look down before the picture
var _finish_done: bool = false
var _spin_i: int = 0
var _spin_next_msec: int = 0
var _selected: bool = false
const AnimalViewScript := preload("res://src/client/animal_view.gd")
const CarcassLookScript := preload("res://src/client/carcass_look.gd")
const AnimalGait := preload("res://src/client/animal_gait.gd")
var animal_names: PackedStringArray = PackedStringArray()   # --shot-animals=bear,deer: one animal of each in a row (_show_animals)
var animal_role: String = "0"     # --shot-animal-role=R: the row plays that role's clip (21 the drink), falling back to role 0 as the game does
var animal_at: float = -1.0       # --shot-animal-at=S: the row's clip held at S seconds in (mid-bite), not played on
var _animals_t: int = 0
var flora_names: PackedStringArray = PackedStringArray()    # --shot-flora=raspberry,bramble: one plant of each in a row with name tags
var _flora_t: int = 0
var frametime_s: float = 0.0             # --shot-frametime=SECONDS: once the first shot has landed, measure frame times this long and print one "shot runner: frametime" line
var quality_set: int = -1                # --shot-quality=0..3 (0 = Low): set before the measurement
var _frame_times: PackedFloat32Array = PackedFloat32Array()
var _frame_state: int = 0                # 0 waiting, 1 measuring, 2 printed
var _frame_start_msec: int = 0
var build_label: String = ""             # --shot-build=: the commit the numbers belong to (printed in the frametime line)
var run_mps: float = 0.0                 # --shot-run=M_PER_S: with --shot-frametime, run the way the shot faces at this speed while measuring (running lag, Dave's first complaint)
var _run_m: float = 0.0                  # metres run so far
var _run_no_ground: int = 0              # frames the runner had no ground collision under it (client.waiting_for_ground)
var _run_last: Vector3 = Vector3.INF
var piece_views: bool = false     # --shot-piece-views: the first named piece gets the four item views (front, side, top, diag) at 3 to 6 m instead of the row pictures
var _piece_built: bool = false
var _pieces_regrounded: bool = false
var piece_names: PackedStringArray = PackedStringArray()    # --shot-pieces=wall_section,chest: one building piece of each in a row with name tags (structures.json keys)
var pieces_yaw_deg: float = 0.0    # --shot-pieces-yaw=N: the whole row turned N degrees
var shadow_bias: Vector2 = Vector2(-1.0, -1.0)   # --shot-shadow-bias=B,N: the sun's shadow bias and normal bias for the piece pictures (outdoors 0.3 and 3.0 pull a thin thing's shadow off it)
var piece_extra: Dictionary = {}   # --shot-piece-extra=forge:2,lit:1,site:1: the pieces drawn as placed with these row extras (a smithy's coals or flare, a lit kiln, a blue blueprint site), not as the cold ghost
var _pieces_t: int = 0
var showroom_rows: PackedStringArray = PackedStringArray()   # --shot-showroom=all or row labels: one picture per admin showroom row (data/items/showroom.json)
var showroom_cam_height: float = -1.0    # --shot-showroom-height=M: the --showroom camera stands M m above the ground (default 1.6 + 0.25 x row length)
var showroom_look_down: float = 999.0    # --shot-showroom-look=DEG: its pitch (e.g. -35); default aims at the row from the height and distance
var showroom_per: int = 0                 # --shot-showroom-per=N: one picture per N items of a row, framed to those items (0 = the whole row in one picture)
var showroom_spread: bool = false        # --shot-showroom-spread: name tags staggered in three heights, so neighbours do not overlap
var _showroom_t: int = 0
var _showroom_rows_chosen: Array = []
var _showroom_tagged: bool = false
var _showroom_tags: Array = []           # the Label3D name tags of the chosen rows (for the overlap count)
var flora_scale: float = 1.0       # --shot-flora-scale=N: draw the row N times its natural size (a check that a small plant is only hard to see)
var flora_gap_m: float = 1.5         # --shot-flora-gap=M: metres between the plants of a --flora row (trees need 10 to 15, or their crowns stack)
var cam_above_m: float = -1.0       # --shot-cam-above=M: the camera stands M metres above the ground at the plant row (--flora); -1 keeps the --agl height
var views: Array = []                # --shot-views="name:dist:pitch:above;...": extra pictures of the same scene (see _parse_views)
var _view_i: int = 0
var _view_msec: int = 0              # when the current view was set up; 0 = not set up yet
var _subject: Vector3 = Vector3.ZERO # what the views look at: the middle of the --flora row, else 4 m ahead of the player
var _subject_set: bool = false
var flora_lift_m: float = 0.12     # --shot-flora: the row stands this far above the raycast ground (the drawn smooth ground can lie a little higher and hide a 0.2 m flower)
var summer: bool = false      # --shot-summer: the plant row in its species green (the game draws every hardwood in autumn colours)
var clip_name: String = ""       # --shot-clip=NAME: the body plays this clip (look rig, third person)
var lapse_frames: int = 0         # --shot-lapse=N,S: before the main picture, N pictures of the same camera S seconds apart (<name>_lapse_NN.png), to see water move
var lapse_gap_s: float = 1.0
var _lapse_state: int = 0
var chop_strip: bool = false     # --shot-chop: after the main picture, swing the held axe once and save a picture at each phase of the swing (<name>_chop_NN.png; first person)
var _chop_state: int = 0         # 0 not started, 1 running, 2 done
var side_dist: float = 2.8      # --shot-dist=M: third-person camera distance; under 2 m it aims at the held item
var side_deg: float = 90.0      # where the third-person camera stands round the body, degrees from its front: 90 its left, -90 its right (--shot-right)
var ready_held: bool = false    # --shot-ready=held (see the header)
var angles: Array = []          # --shot-angles: [{name, deg, dist}]
var _angle_i: int = 0
var _angle_msec: int = 0
var _idle_since_msec: int = 0   # the voxel engine has had no work since then (ready settle)
var _t_ready_msec: int = 0      # timing line: when the first shot could start
var _t_landed_msec: int = 0
var _give_msec: int = 0
var _give_tries: int = 0

const STORM := {"rain": 1.0, "snow": 0.0, "storm": 1.0, "cloud": 1.0, "sun": 0.0, "wind": 0.9, "wind_dir": 1.0, "temp_c": 8.0}
const RAIN := {"rain": 0.65, "snow": 0.0, "storm": 0.0, "cloud": 0.8, "sun": 0.0, "wind": 0.3, "wind_dir": 1.0, "temp_c": 9.0}
const SNOW := {"rain": 0.0, "snow": 0.6, "storm": 0.0, "cloud": 0.8, "sun": 0.0, "wind": 0.1, "wind_dir": 1.0, "temp_c": -3.0}
const CLEAR := {"rain": 0.0, "snow": 0.0, "storm": 0.0, "cloud": 0.15, "sun": 1.0, "wind": 0.1, "wind_dir": 1.0, "temp_c": 14.0}
const MIST := {"rain": 0.0, "snow": 0.0, "storm": 0.0, "cloud": 0.05, "sun": 1.0, "wind": 0.15, "wind_dir": 1.0, "temp_c": 6.0, "mist": 1.0, "mist_depth_m": 90.0}   # valley fog, top 90 m (docs/design/valley_fog.md)
const SEAFOG := {"rain": 0.0, "snow": 0.0, "storm": 0.0, "cloud": 0.1, "sun": 1.0, "wind": 0.35, "wind_dir": 1.0, "temp_c": 11.0, "sea_fog": 1.0, "sea_fog_land": 1.0, "sea_fog_top_m": 120.0}   # sea fog, top 120 m, over the land too (docs/design/fog_pools_and_sea_fog.md)


func setup(owner_client, args: Array) -> void:
	client = owner_client

	for argument in args:
		if argument.begins_with("--shots="):
			for part in argument.trim_prefix("--shots=").split(";", false):
				var pieces: PackedStringArray = part.split(":", false)
				var numbers: PackedStringArray = pieces[1].split(",", false)
				shots.append({"name": pieces[0], "pos": Vector3(float(numbers[0]), float(numbers[1]), float(numbers[2])),
					"yaw": float(numbers[3]), "pitch": float(numbers[4]), "hour": float(numbers[5]) if numbers.size() > 5 else 12.0,
					"weather": numbers[6] if numbers.size() > 6 else "", "walk": float(numbers[7]) if numbers.size() > 7 else -1.0})
		elif argument.begins_with("--shot-dir="):
			dir = argument.trim_prefix("--shot-dir=")
		elif argument == "--shot-cost":
			costs = true
		elif argument.begins_with("--shot-clip="):
			clip_name = argument.trim_prefix("--shot-clip=")
		elif argument == "--shot-chop":
			chop_strip = true
		elif argument == "--shot-draw":
			bow_drawing = true
		elif argument == "--shot-sway":
			bow_sway = true
		elif argument.begins_with("--shot-lapse="):
			var lapse_parts: PackedStringArray = argument.trim_prefix("--shot-lapse=").split(",")
			lapse_frames = int(lapse_parts[0])
			lapse_gap_s = float(lapse_parts[1]) if lapse_parts.size() > 1 else 1.0
		elif argument.begins_with("--shot-dist="):
			side_dist = float(argument.trim_prefix("--shot-dist="))
		elif argument == "--shot-right":
			side_deg = -90.0
		elif argument == "--shot-ready=held":
			ready_held = true
			no_plants = true
		elif argument == "--shot-spawn-facing":
			spawn_facing = true
		elif argument.begins_with("--shot-angles="):
			for part in argument.trim_prefix("--shot-angles=").split(";", false):
				var bits: PackedStringArray = part.split(":", false)

				if bits.size() == 3 and bits[1].is_valid_float() and bits[2].is_valid_float():
					angles.append({"name": bits[0], "deg": float(bits[1]), "dist": float(bits[2])})
				else:
					print("shot runner: --angles error: %s is not name:deg:dist" % part)
		elif argument.begins_with("--shot-frametime="):
			frametime_s = float(argument.trim_prefix("--shot-frametime="))
		elif argument.begins_with("--shot-run="):
			run_mps = maxf(0.0, float(argument.trim_prefix("--shot-run=")))
		elif argument.begins_with("--shot-build="):
			build_label = argument.trim_prefix("--shot-build=")
		elif argument.begins_with("--shot-quality="):
			quality_set = clampi(int(argument.trim_prefix("--shot-quality=")), 0, 3)
		elif argument.begins_with("--shot-views="):
			views = _parse_views(argument.trim_prefix("--shot-views="))
		elif argument.begins_with("--shot-flora-scale="):
			flora_scale = float(argument.trim_prefix("--shot-flora-scale="))
		elif argument.begins_with("--shot-flora-gap="):
			flora_gap_m = maxf(0.1, float(argument.trim_prefix("--shot-flora-gap=")))
		elif argument.begins_with("--shot-cam-above="):
			cam_above_m = float(argument.trim_prefix("--shot-cam-above="))
		elif argument.begins_with("--shot-showroom-height="):
			showroom_cam_height = float(argument.trim_prefix("--shot-showroom-height="))
		elif argument.begins_with("--shot-showroom-look="):
			showroom_look_down = float(argument.trim_prefix("--shot-showroom-look="))
		elif argument.begins_with("--shot-showroom-per="):
			showroom_per = int(argument.trim_prefix("--shot-showroom-per="))
		elif argument == "--shot-showroom-spread":
			showroom_spread = true
		elif argument.begins_with("--shot-showroom="):
			showroom_rows = argument.trim_prefix("--shot-showroom=").split(",", false)
			no_grass = true
			no_plants = true
		elif argument.begins_with("--shot-piece-extra="):
			for pair in argument.trim_prefix("--shot-piece-extra=").split(",", false):
				var kv: PackedStringArray = pair.split(":")

				if kv.size() == 2:
					piece_extra[kv[0]] = int(kv[1])
		elif argument.begins_with("--shot-pieces-yaw="):
			pieces_yaw_deg = float(argument.trim_prefix("--shot-pieces-yaw="))
		elif argument.begins_with("--shot-pieces="):
			piece_names = argument.trim_prefix("--shot-pieces=").split(",", false)
			no_grass = true
			no_plants = true

			if views.is_empty():
				views = [{"name": "wide", "dist": 9.0, "pitch": -8.0, "above": 1.5}, {"name": "close", "dist": 4.0, "pitch": -10.0, "above": 1.2}]
		elif argument.begins_with("--shot-animals="):
			animal_names = argument.trim_prefix("--shot-animals=").split(",", false)
			no_grass = true      # a subject shot: grass and plants hidden so the row is not lost in tall grass (Lane A, #1990 bear pictures)
			no_plants = true
		elif argument.begins_with("--shot-animal-role="):
			animal_role = argument.trim_prefix("--shot-animal-role=")
		elif argument.begins_with("--shot-animal-at="):
			animal_at = float(argument.trim_prefix("--shot-animal-at="))
		elif argument.begins_with("--shot-flora="):
			flora_names = argument.trim_prefix("--shot-flora=").split(",", false)
		elif argument == "--shot-summer":
			summer = true
		elif argument.begins_with("--shot-drop-settle="):
			drop_settle_ms = int(argument.trim_prefix("--shot-drop-settle="))      # how long after a drop or place the picture waits (a slow first world build streams the item late)
		elif argument == "--shot-light":
			light_it = true      # with --shot-place: 6 s after the fire is placed, give plant fibre and light it, so a lit fire can be photographed
		elif argument == "--shot-lit":
			shot_lit = true      # the held torch or lantern burns in the pictures (see the header)
		elif argument == "--shot-place":
			place_it = true      # with --shot-give=ITEM --shot-drop: place the item (a campfire kit becomes a fire) at the drop spot instead of dropping it
		elif argument.begins_with("--shot-fell="):
			fell_mode = argument.trim_prefix("--shot-fell=")
			print("shot runner: fell mode ", fell_mode)
		elif argument.begins_with("--shot-stance="):
			stance_index = ["stand", "crouch", "sit", "lie"].find(argument.trim_prefix("--shot-stance="))
		elif argument.begins_with("--shot-plan-file="):
			plan_file = argument.trim_prefix("--shot-plan-file=")
		elif argument.begins_with("--shot-plan-at="):
			plan_at = Vector2(float(argument.trim_prefix("--shot-plan-at=").get_slice(",", 0)), float(argument.trim_prefix("--shot-plan-at=").get_slice(",", 1)))
		elif argument == "--shot-plan-clear":
			plan_clear = true
		elif argument.begins_with("--shot-plan-rel="):
			plan_rel = true
			plan_at = Vector2(float(argument.trim_prefix("--shot-plan-rel=").get_slice(",", 0)), float(argument.trim_prefix("--shot-plan-rel=").get_slice(",", 1)))
		elif argument.begins_with("--shot-plan-yaw="):
			plan_yaw = float(argument.trim_prefix("--shot-plan-yaw="))
		elif argument.begins_with("--shot-ghost="):
			ghost_bp = argument.trim_prefix("--shot-ghost=")
		elif argument.begins_with("--shot-plan="):
			plan_name = argument.trim_prefix("--shot-plan=")
		elif argument.begins_with("--shot-give="):
			give_item = argument.trim_prefix("--shot-give=")

			if give_item.contains(":"):
				give_count = int(give_item.get_slice(":", 1))
				give_item = give_item.get_slice(":", 0)
		elif argument.begins_with("--shot-skill="):
			skill_set = argument.trim_prefix("--shot-skill=")
		elif argument == "--shot-ground-check":
			ground_check = true
			no_plants = true      # the ground itself, not the plants swaying on it
			no_grass = true
		elif argument.begins_with("--shot-mine="):
			mine_shot = argument.trim_prefix("--shot-mine=")
		elif argument.begins_with("--shot-ride="):
			ride_kind = argument.trim_prefix("--shot-ride=")
			no_plants = true      # a subject shot: no lavender clump or bush in front of the mouth
			no_grass = true
		elif argument == "--shot-piece-views":
			piece_views = true
		elif argument.begins_with("--shot-shadow-bias="):
			var biases: PackedStringArray = argument.trim_prefix("--shot-shadow-bias=").split(",")
			shadow_bias = Vector2(float(biases[0]), float(biases[1]) if biases.size() > 1 else 0.0)
		elif argument.begins_with("--shot-item-at="):
			var xz: PackedStringArray = argument.trim_prefix("--shot-item-at=").split(",")
			item_at = Vector2(float(xz[0]), float(xz[1]))
		elif argument.begins_with("--shot-item="):
			item_mode = true
			give_item = argument.trim_prefix("--shot-item=")
			give_count = 1
			drop_it = true
			no_grass = true
		elif argument == "--shot-drop":
			drop_it = true
			ground_test = true
		elif argument.begins_with("--shot-lookdown="):
			look_down_deg = float(argument.trim_prefix("--shot-lookdown="))
		elif argument.begins_with("--shot-back="):
			back_m = float(argument.trim_prefix("--shot-back="))
		elif argument.begins_with("--shot-drop-dist="):
			drop_dist_m = float(argument.trim_prefix("--shot-drop-dist="))
		elif argument.begins_with("--shot-expect="):
			expect = argument.trim_prefix("--shot-expect=")
		elif argument == "--shot-heavy":
			heavy = true
		elif argument == "--shot-ground":
			ground_test = true
		elif argument.begins_with("--shot-dig="):
			dig_steps = int(argument.trim_prefix("--shot-dig="))
			ground_test = true
		elif argument.begins_with("--shot-bow="):
			bow_pose = argument.trim_prefix("--shot-bow=")      # a held bow's pose: idle, raised[:DRAW] or drawn (held_item.gd _pose_bow); use with --shot-give=wooden_bow
		elif argument == "--shot-nograss":
			no_grass = true      # hide the grass so a hand-held item or the body is not hidden by blades
		elif argument == "--shot-admin":
			admin_text = true      # keep the HUD and show the F3 debug lines in the pictures (look rig, tools/look_rig.sh)
			client.debug_hud.enabled = true
		elif argument.begins_with("--shot-wait="):
			wait_s = float(argument.trim_prefix("--shot-wait="))
		elif argument == "--shot-force-land-fail":
			force_land_fail = true
		elif argument.begins_with("--shot-settle="):
			settle_s = float(argument.trim_prefix("--shot-settle="))

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))


func _process(delta: float) -> void:
	if client == null or client.body == null or client.connected_msec == 0 or client._first_draw_hold.busy:
		return   # (the world's first draw, a few materials a frame: terrain_client.gd _first_draw_hold, as a player's join)

	if stance_index >= 0 and client.shot_stance != stance_index:
		client.shot_stance = stance_index   # the runner flies the body, which stands it up, so the avatar clip is forced instead

	# A --test-respawn / --test-go-to-spawn run moves the player itself: the runner's own placing (to the shot's spot and height) would fight it (David3: standing at y 400).
	if client._spawn_test != "":
		return

	if frametime_s > 0.0 and _frame_state < 2:
		_measure_frames(delta)

	# Hold the hour and weather every frame, whatever the server says.
	if _index >= 0 and _index < shots.size():
		var seconds: float = floorf(client.game_clock.seconds / 86400.0) * 86400.0 + _hour * 3600.0
		client.game_clock.seconds = seconds
		client.game_clock._sync_msec = -1

		match _weather:
			"storm": client.weather = STORM.duplicate()
			"rain": client.weather = RAIN.duplicate()
			"snow": client.weather = SNOW.duplicate()
			"clear": client.weather = CLEAR.duplicate()
			"mist": client.weather = MIST.duplicate()
			"seafog": client.weather = SEAFOG.duplicate()

		# Prevailing wind (docs/design/prevailing_wind.md): a forced weather keeps its rain and cloud but takes the world's wind heading
		# for that hour, then the ground here bends it, as in play. Any other weather name ("live") keeps the world's weather, already
		# bent by the client.
		if _weather in ["storm", "rain", "snow", "clear", "mist"]:
			client.weather["wind_dir"] = client.world_wind_dir
			client.weather = client.wind_onto(client.weather)

		if not client.shot_run:
			client.body.velocity = Vector3.ZERO   # (a --shot-run keeps its velocity: the client's gravity builds on it)

		if no_grass and client.grass != null and client.grass.enabled:
			client.grass.set_radius(0.0)      # the grass view draws nothing (a quality change may turn it back on)

		if no_plants and client.flora != null and client.flora.visible and not _busy:
			client.flora.visible = false
			print("shot runner: plants hidden for %s (the subject is the picture)" % shots[_index]["name"])

		# No arms in the pictures, except a first-person bow shot: the bow is held in both hands of the arms (held_item.gd _pose_bow), and with the arms off it went
		# to the hidden body's hand and the pictures showed no bow (Dino, 10 Nov 2026).
		if client.held != null:
			client.held.set_first_person((bow_pose != "" or shot_lit) and float(shots[_index]["walk"]) < 0.0)

		if client._avatar != null and float(shots[_index]["walk"]) < 0.0:
			client._avatar.visible = false

	# A first-person shot (no 8th number, look rig --cam first) stays first person on every frame: no third-person or photo camera, the drawn camera on the eye.
	# Dino's cave picture (8 Nov 2026) was asked first person yet showed the body standing ahead of the camera.
	if _index >= 0 and _index < shots.size() and float(shots[_index]["walk"]) < 0.0:
		_hold_first_person()

	var now: int = Time.get_ticks_msec()

	# --shot-ready=held: the give goes 1.5 s after the welcome (the pack view exists from the welcome, so it is no sign the server has the player) and again
	# every 5 s while the item is not in the pack (a give that beat the hello is dropped by the server), at most 3 times.
	if ready_held and _given and not _selected and _give_tries < 3 and now - _give_msec > 5000 and client.items.inventory != null and not client.items.inventory.numbers.has(client.items.table.number_of(give_item)):
		_given = false
		print("shot runner: %s not in the pack %.1f s after the give; giving again" % [give_item, float(now - _give_msec) / 1000.0])

	if skill_set.contains(":") and not _skill_sent and client.items.inventory != null and now - client.connected_msec > 6000:
		_skill_sent = true
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/skills.json"))
		var index: int = ((parsed.get("skills", {}) as Dictionary).keys() if typeof(parsed) == TYPE_DICTIONARY else []).find(skill_set.get_slice(":", 0))
		client.items.net.inventory_action.rpc_id(1, Net.ACT_ADMIN_SKILL, index, 0, int(skill_set.get_slice(":", 1)), Vector3.ZERO)
		print("shot runner: skill %s set (skill %d)" % [skill_set, index])   # skill N: its place in skills.json "skills" (the admin action's index)

		if skill_set.begins_with("tracking") and client.trail_signs != null:
			client.trail_signs.glow_keep = true   # a spotted sign's glow stays lit for the pictures

	if give_item != "" and not _given and (now - client.connected_msec > 8000 or (ready_held and client.items.inventory != null and now - client.connected_msec > 1500)):
		_given = true
		_give_msec = now
		_give_tries += 1
		client.items.net.inventory_action.rpc_id(1, Net.ACT_ADMIN_GIVE, client.items.table.number_of(give_item), 0, give_count, Vector3.ZERO)

		if bow_pose != "":
			client.items.net.inventory_action.rpc_id(1, Net.ACT_ADMIN_GIVE, client.items.table.number_of("stone_arrow"), 0, 10, Vector3.ZERO)   # arrows in the pack, so one is nocked

		if shot_lit:
			_give_flame_fuel()

	if give_item != "" and _given and not _selected and not place_it and (now - client.connected_msec > 10000 or (ready_held and client.items.inventory != null and client.items.inventory.numbers.has(client.items.table.number_of(give_item)))) and client.held != null and (not _given_keyed() or _given_key() >= 0 or now - client.connected_msec > 90000):
		_selected = true
		# The hotbar slot the server put the given item in (a tool or weapon goes into the first empty one when it arrives). Wait for it: a left-hand item
		# (torch, lantern, shield) is chosen once, by what the key points at when it is selected, so selecting before the pack and keys arrived left
		# both hands empty (Dino 10 Nov 2026, "held id  ... lit nothing in hand"); the right hand follows its key later, which is why a bow worked.
		var key: int = _given_key()

		if key < 0 and _given_keyed() and client.items.inventory != null and client.items.inventory.numbers.has(client.items.table.number_of(give_item)):
			key = 0
			client.items.move_slot(client.items.inventory.numbers.find(client.items.table.number_of(give_item)), 0)   # in the backpack: move it to key 1

		print("shot runner: %s on key %d after %.1f s; pack %s; keys %s" % [give_item, key + 1, float(now - client.connected_msec) / 1000.0,
			str(client.items.inventory.numbers.slice(10, 22)) if client.items.inventory != null else "none", str(client.items.inventory.numbers.slice(0, 10)) if client.items.inventory != null else "none"])
		client.held.rig_keep_dark = not shot_lit and client.items.table.entry(give_item).has("relit_item")   # --give wooden_lantern_dark: picture it unlit
		client.held.select(maxi(key, 0))      # key index 0 = key 1: hold what was given
		client.held.bow_force = bow_pose
		client.held.rig_drawing = bow_drawing
		client.held.rig_lit = shot_lit
		client.shot_sway = bow_sway

	if drop_it and place_it and _given and not _dropped and _placed and _on_ground() and now - _moved_msec > 3000:
		# The server refuses a kit placed farther than its reach from where IT thinks the player is, and a shot that moves the body reports nothing (the flying anchor stays at the spawn):
		# tell it the real spot (the report goes out every 200 ms) and place a second later (Tyler 31 Oct 2026: the rig's kit placement did nothing for this reason).
		client._anchor = client.body.global_position
		client._anchor_set = true

		if _anchor_told_msec == 0:
			_anchor_told_msec = now

	if drop_it and _given and not _dropped and _placed and _on_ground() and now - _moved_msec > 3000 and (not place_it or (_anchor_told_msec > 0 and now - _anchor_told_msec > 1000)):      # only once the player stands on the real ground (a drop before that fell from the spawn height)
		_dropped = true
		_drop_msec = now
		var bp: Vector3 = client.body.global_position
		var gy: float = _ground(bp.x, bp.z - drop_dist_m)
		var at: Vector3 = Vector3(bp.x, bp.y - 1.0 if is_nan(gy) else gy, bp.z - drop_dist_m)

		if item_at.is_finite():
			var ig: float = _ground(item_at.x, item_at.y)
			at = Vector3(item_at.x, bp.y - 1.0 if is_nan(ig) else ig, item_at.y)

		_item_spot = at
		var kit_slot: int = maxi(client.items.inventory.numbers.find(client.items.table.number_of(give_item)), 0) if place_it else 0   # ACT_PLACE takes the slot holding the kit (a new item goes to the first free slot, not always slot 0)
		print("shot runner: place/drop slot %d at %s" % [kit_slot, str(at)])
		client.items.net.inventory_action.rpc_id(1, Net.ACT_PLACE if place_it else Net.ACT_DROP, kit_slot, 0, 1 if place_it else give_count, at)

	if light_it and _dropped and not _lit_sent and now - _drop_msec > 6000:
		var fire_id: int = 0

		for wid in client.items._world:
			if int(client.items._world[wid]["state"]) == 9:
				fire_id = wid

		if fire_id != 0:
			_lit_sent = true
			client.items.net.inventory_action.rpc_id(1, Net.ACT_ADMIN_GIVE, client.items.table.number_of("plant_fibre"), 0, 3, Vector3.ZERO)
			get_tree().create_timer(2.0).timeout.connect(func(): client.items.net.inventory_action.rpc_id(1, Net.ACT_LIGHT, fire_id, 0, 0, Vector3.ZERO))
			print("shot runner: lighting fire ", fire_id)

	if fell_mode != "" and _fell_step < 99:
		if now - client.connected_msec > 14000:
			_fell_tick(now)

		return

	# Dig rig: a heavy pack (so the yield spills onto the ground, as in play), then the dig-and-step loop.
	if dig_steps > 0 and heavy and not _dig_ballast and now - client.connected_msec > 9000:
		_dig_ballast = true
		client.items.net.inventory_action.rpc_id(1, Net.ACT_ADMIN_GIVE, client.items.table.number_of("stone"), 0, 400, Vector3.ZERO)

	if _busy:
		return

	if _index == -1:
		var scene_ready: bool = ready_held and _on_ground()   # asked directly, like the gate below; the item in the hand is waited for at the settle (it mounts on the third-person body only then)

		if not scene_ready and now - client.connected_msec < int(wait_s * 1000.0):
			return

		if ready_held and not scene_ready:
			print("shot runner: --wait cap of %.0f s reached before the ground under the player was in; going on" % wait_s)


		_next(now)
		return

	if _index >= shots.size():
		return

	var shot_pos: Vector3 = shots[_index]["pos"]
	_side_view(float(shots[_index]["walk"]))

	# An aerial shot (more than 40 m above the ground) is taken from a flier: it does not wait for collision, only for the nearby blocks to draw (the settle time) (Dave 25 Oct).
	var ground_here: float = _ground(shot_pos.x, shot_pos.z)
	var aerial: bool = (shot_pos.y > 40.0) or (shot_pos.y < 0.0 and not is_nan(ground_here) and -shot_pos.y - ground_here > 40.0)

	# Dave 20 Nov 2026: a shot starts 1 m above the real ground at its spot, never high in the air (from the old 400 m start the ground loaded slowly, then
	# the body dropped). The server says where the ground is (protocol 45, the generator's surface; the client's own reading if it does not answer); the
	# body is held there (flying: no gravity, so ground that has not loaded cannot be fallen through) and the client builds the ground under it first.
	if not _started:
		var start_ground: float = _surface_y if not is_nan(_surface_y) else ground_here

		# Asked again until it answers. The client's own reading is not used meanwhile: at a join it can come from coarse blocks (Lane A 20 Nov 2026,
		# --give at the spawn: 63.0 against the real 4.0, a 146 s landing). Only after SURFACE_GIVE_UP_MS without an answer, and then loudly.
		if shot_pos.y >= 0.0 and is_nan(_surface_y):
			if now - _surface_asked_msec >= SURFACE_ASK_MS:
				_surface_asked_msec = now
				client.net.request_surface.rpc_id(1, shot_pos.x, shot_pos.z)

			if now - _ground_wait_msec < SURFACE_GIVE_UP_MS:
				return

			print("shot runner: FAILED %s: the server gave no ground height at %.0f,%.0f in %.0f s; using %s" % [shots[_index]["name"], shot_pos.x, shot_pos.z, float(SURFACE_GIVE_UP_MS) * 0.001, "the client's own reading" if not is_nan(start_ground) else "the shot's height as absolute"])

		_started = true
		_placed_ground = start_ground if shot_pos.y >= 0.0 else NAN
		_want_y = -shot_pos.y if shot_pos.y < 0.0 else (shot_pos.y if is_nan(start_ground) else start_ground + shot_pos.y)
		var start_y: float = _want_y if (aerial or is_nan(_placed_ground)) else _placed_ground + START_ABOVE_M
		client.body.global_position = Vector3(shot_pos.x, start_y, shot_pos.z)
		client.body.velocity = Vector3.ZERO
		_placed_msec = now
		_moved_msec = now
		print("shot runner: %s starts at y %.1f (ground %s, %s); waiting for the ground under it" % [shots[_index]["name"], start_y, "?" if is_nan(_placed_ground) else "%.1f" % _placed_ground, "the server's" if not is_nan(_surface_y) else "no server answer"])
		return

	# Held at the start until the ground under it has collision (up to 120 s), then the body goes to the shot's height.
	if not _placed:
		if not aerial and not _on_ground() and now - _placed_msec < 120000:
			return

		_placed = true
		_landed = false
		_land_failed = false
		_placed_msec = now
		_moved_msec = now
		client.body.global_position = Vector3(shot_pos.x, _want_y, shot_pos.z)
		_want_y += 50.0 if force_land_fail else 0.0
		return

	# 25 Oct (David3: a picture taken at 64.7 m over forest): the settle time starts only when the camera has landed, i.e. the body is within
	# 0.5 m of the height the shot wants (the join gate above already waited for ground). Never landed in 90 s: the shot is saved as <name>_FAILED.png and the run goes on.
	if not _landed:
		var at: Vector3 = client.body.global_position
		# The shot flies (client.flying), so waiting_for_ground is a stale value from the last walking frame and there may be no collider under a flier: height only.
		var landed_ok: bool = absf(at.y - _want_y) <= 0.5 and (client.flying or not client.waiting_for_ground)

		if not landed_ok and now - _placed_msec < 90000:
			return

		_landed = true
		_t_landed_msec = now
		_land_failed = not landed_ok
		_moved_msec = now - int(settle_s * 1000.0) if _land_failed else now

		if _land_failed:
			print("shot runner: FAILED %s never landed (y %.1f, wanted %.1f)" % [shots[_index]["name"], at.y, _want_y])
		else:
			print("shot runner: landed %s at y %.1f (wanted %.1f) after %.1f s" % [shots[_index]["name"], at.y, _want_y, float(now - _placed_msec) * 0.001])
			print("shot runner: flags give=%s drop=%s place=%s light=%s ground_test=%s" % [give_item, drop_it, place_it, light_it, ground_test])

		return

	# --shot-frametime measures from here, standing at the shot (_measure_frames); the picture waits until its line is printed.
	if frametime_s > 0.0 and _frame_state < 2:
		return

	if now - _moved_msec < int(settle_s * 1000.0) and not (ready_held and _settled(now)):
		return

	if ready_held and not _ground_steady and not _land_failed and _ground_rechecks == 0 and not _held_ready():
		print("shot runner: --settle cap of %.0f s reached with the item not in the hand (%s); the picture may show an empty hand" % [settle_s, give_item])

	if ready_held and not _ground_steady and not _land_failed and _ground_rechecks == 0 and _idle_since_msec == 0:   # once per shot, at the first settle
		print("shot runner: --settle cap of %.0f s reached with the voxel engine still busy (%s); going on" % [settle_s, str(VoxelEngine.get_stats().get("tasks", {}))])

	# The ground under a shot is read once, when it is placed, and that reading can come from blocks still loading: on a steep face (the #802 spring
	# at x 54048 z 71413, ground 336.4 on the tile) it gave 383, so the camera stood 48 m up. After the settle the blocks are in: read it again, and
	# when it moved more than RECHECK_M, place the shot again on the new reading and wait out the landing and settle once more.
	# The reading can step more than once (Dino 9 Nov at that spot: 383, then 343 after the first settle, 335 at the save), so this repeats until
	# two readings a settle apart agree, at most RECHECK_MAX times.
	if not _ground_steady and not _land_failed and not force_land_fail and not is_nan(_placed_ground):
		var settled: float = _ground(shot_pos.x, shot_pos.z)

		if not is_nan(settled) and absf(settled - _placed_ground) > (RECHECK_M if is_nan(_surface_y) else RECHECK_SURFACE_M) and _ground_rechecks < RECHECK_MAX:
			_ground_rechecks += 1
			print("shot runner: ground under %s moved from %.1f to %.1f after the settle; placing it again (%d of at most %d)" % [shots[_index]["name"], _placed_ground, settled, _ground_rechecks, RECHECK_MAX])
			_placed_ground = settled
			_want_y = settled + shot_pos.y
			client.body.global_position = Vector3(shot_pos.x, _want_y, shot_pos.z)
			client.body.velocity = Vector3.ZERO
			_landed = false
			_placed_msec = now
			_moved_msec = now
			return

		_ground_steady = true

	if mine_shot != "" and not _mine_sent and _ground_steady and now - client.connected_msec > 10000:
		var on_vein: bool = mine_shot.ends_with("-vein")
		var vein_hit: Array = _nearest_vein_point(client.body.global_position) if on_vein else []

		if on_vein and vein_hit.is_empty() and now - client.connected_msec < 25000:
			return   # the vein rows come with the first world syncs

		_mine_sent = true
		var done: bool = mine_shot.begins_with("done")
		var look: Vector3 = -client.camera.global_transform.basis.z
		var flat: Vector3 = Vector3(look.x, 0.0, look.z).normalized() if Vector2(look.x, look.z).length() > 0.01 else Vector3(0.0, 0.0, -1.0)
		var mouth: Vector3

		if on_vein and vein_hit.is_empty():
			print("shot runner: FAIL mine shaft on a vein: no vein row reached the client within 25 s (%d held, vein_count %s); laid as a plain --mine" % [client.items.veins.size(), str(_vein_count())])

		if not vein_hit.is_empty():
			# Along the vein, beside it (coordinator, 4 Dec 2026: what a player sees): the finish cut keeps off the ore (no ore without a pick), so a
			# section laid across the vein stayed solid and the camera stood in the ground (Lane A 55d3479a: sky through the frame). Here the section
			# runs with the vein, its middle r + 1.5 m to one side and its middle height on the line: the rock is cut out in full and the side wall
			# toward the vein (the one the side views face) stands just off the ore, in the ore colour's band.
			var vp: Vector3 = vein_hit[0]
			var along: Vector3 = vein_hit[1]
			flat = Vector3(along.x, 0.0, along.z).normalized()
			var toward: Vector3 = Vector3(-flat.z, 0.0, flat.x)   # the side views face this way (side below)
			var mid: Vector3 = vp - toward * (float(vein_hit[3]) + 1.5)
			var other: Vector3 = vp + toward * (float(vein_hit[3]) + 1.5)

			if _ground(other.x, other.z) > _ground(mid.x, mid.z) + 0.5:
				# The higher side (Lane A 50d3776b: an iron spot laid on the low side, at the water's edge, showed no section): the section
				# turns round so its side views still face the vein.
				flat = -flat
				mid = other
			mouth = mid - flat * MINE_LEN_M * 0.5 + Vector3(0.0, -MINE_H_M * 0.5, 0.0)
			print("shot runner: mine shaft along the vein beside %s (%s, r %.1f, %.1f m from the body, the line %.1f m under the ground)" % [str(vp), str(vein_hit[2]), float(vein_hit[3]), Vector2(vp.x - client.body.global_position.x, vp.z - client.body.global_position.z).length(), _ground(vp.x, vp.z) - vp.y])
		else:
			# The section's back floor 1 m ahead, running the way the camera looks; laid deep enough that its roof is under the ground at its
			# far end too (coordinator, 4 Dec 2026: on a 16 degree slope a section 1 m in stood 1.5 m out like a hut).
			mouth = client.body.global_position + flat * 1.0
			var gy: float = _ground(mouth.x, mouth.z)
			var back: Vector3 = mouth + flat * MINE_LEN_M
			var gb: float = _ground(back.x, back.z)
			var top: float = mouth.y - BODY_HALF_HEIGHT if is_nan(gy) else gy
			mouth.y = minf(top - 1.0, (top if is_nan(gb) else gb) - MINE_H_M - 0.3)

		if vein_hit.is_empty() and absf(_ground(mouth.x, mouth.z) - _ground(mouth.x + flat.x * MINE_LEN_M, mouth.z + flat.z * MINE_LEN_M)) < 0.5:
			print("shot runner: WARN mine shaft on flat ground: laid with its roof under the ground, so the pictures show no cut (stand at a slope's foot: tools/mine_slope_spot.gd)")

		var yaw: int = int(round(fposmod(rad_to_deg(atan2(-flat.x, -flat.z)) + 90.0, 360.0)))
		client.items.net.inventory_action.rpc_id(1, Net.ACT_ADMIN_MINE, 0, 1 if done else 0, yaw, mouth)
		print("shot runner: mine shaft %s laid at %s, yaw %d" % [mine_shot, str(mouth), yaw])
		_subject = mouth + flat * MINE_LEN_M * 0.5 + Vector3(0.0, MINE_H_M * 0.5, 0.0)   # the views look at the section's middle, not 4 m north (coordinator, 4 Dec 2026)
		_subject_set = true
		_vein_report("mine")

		if done:
			# Two views from INSIDE the finished section at eye height (coordinator, 4 Dec 2026: the views from above showed only the roof): one
			# from the mouth along the tunnel (posts, cap beams, the floor and far wall), one at the middle facing a side wall (on a vein, the wall
			# the vein crosses: its ore band). A lamp at the middle stands in for a torch under the roof boards.
			var side: Vector3 = Vector3(-flat.z, 0.0, flat.x)
			var eye_y: float = mouth.y + 1.6   # the eye 1.6 m over the floor
			var along_at: Vector3 = mouth + flat * 0.85   # past the first cap beam (0.45 m in, 0.32 wide)
			var wall_at: Vector3 = mouth + flat * MINE_LEN_M * 0.5 - side * 0.5
			views.append({"name": "inside_along", "dist": 0.0, "pitch": -12.0, "above": 1.6, "cam_x": along_at.x, "cam_z": along_at.z, "cam": Vector3(along_at.x, eye_y, along_at.z), "yaw": rad_to_deg(atan2(-flat.x, -flat.z)), "first": true})
			views.append({"name": "inside_roof", "dist": 0.0, "pitch": 45.0, "above": 1.6, "cam_x": along_at.x, "cam_z": along_at.z, "cam": Vector3(along_at.x, eye_y, along_at.z), "yaw": rad_to_deg(atan2(-flat.x, -flat.z)), "first": true})   # up at the roof boards and cap beams (the eye-height views look down past them)
			views.append({"name": "inside_wall", "dist": 0.0, "pitch": -20.0, "above": 1.6, "cam_x": wall_at.x, "cam_z": wall_at.z, "cam": Vector3(wall_at.x, eye_y, wall_at.z), "yaw": rad_to_deg(atan2(-side.x, -side.z)), "first": true})

			if not vein_hit.is_empty():   # the same wall again with the ore painted magenta: a count of its pixels proves the colour reaches the ground
				views.append({"name": "vein_check", "dist": 0.0, "pitch": -20.0, "above": 1.6, "cam_x": wall_at.x, "cam_z": wall_at.z, "cam": Vector3(wall_at.x, eye_y, wall_at.z), "yaw": rad_to_deg(atan2(-side.x, -side.z)), "first": true, "vein_check": true})
			var lamp: OmniLight3D = OmniLight3D.new()
			lamp.omni_range = 6.0
			lamp.light_energy = 1.6
			lamp.light_color = Color(1.0, 0.86, 0.66)
			add_child(lamp)
			lamp.global_position = mouth + flat * MINE_LEN_M * 0.5 + Vector3(0.0, 1.9, 0.0)
			print("shot runner: mine shaft inside views at %s (along) and %s (side wall), a lamp at the middle" % [str(along_at), str(wall_at)])

	if not admin_text and client.items != null and client.items.get("goal_placard") != null and (client.items.goal_placard as Control).visible:
		(client.items.goal_placard as Control).visible = false   # a picture shows the scene, not a Goal Achieved placard (Lane A on #2842: it covered both ride shots)

	if ride_kind != "" and not _ground_steady and not _ride.has("sent_msec") and not bool(_ride.get("done", false)) and now - client.connected_msec > 60000:
		_ride["done"] = true
		print("shot runner: WARN ride: no steady ground after 60 s, no ride asked for; pictures taken on foot")

	if ride_kind != "" and _ground_steady and now - client.connected_msec > 10000 and not bool(_ride.get("done", false)):
		var fwd: Vector3 = -client.body.global_transform.basis.z
		fwd = Vector3(fwd.x, 0.0, fwd.z).normalized()

		if not _ride.has("sent_msec"):
			var at: Vector3 = client.body.global_position + fwd * 2.0
			var gy: float = _ground(at.x, at.z)
			at.y = client.body.global_position.y - BODY_HALF_HEIGHT if is_nan(gy) else gy
			client.items.net.inventory_action.rpc_id(1, Net.ACT_ADMIN_RIDE, 1 if ride_kind == "donkey" else 0, 0, 0, at)
			_ride = {"sent_msec": now, "fwd": fwd}
			print("shot runner: ride: a %s asked for at %s" % [ride_kind, str(at)])
			return

		if client.items.riding_id == 0:
			if now - int(_ride["sent_msec"]) < 10000:
				return   # the server spawns, tames, saddles and mounts it; the riding rpc comes back

			print("shot runner: WARN ride: not mounted (after 10 s, or thrown off on the way; is the server --open-admin?); pictures taken on foot")
			client.shot_run = false
			client._walk_dir = Vector3.ZERO
			client.run_speed = 0.0
			_ride["done"] = true
		elif not _ride.has("from"):
			_ride["from"] = client.body.global_position
			client.flying = false
			client._walk_dir = _ride["fwd"]
			client.run_speed = RideRules.pace(ride_kind, 1.0, false)   # its walk
			client.shot_run = true
			print("shot runner: ride: mounted animal %d; riding %.0f m on" % [client.items.riding_id, RIDE_WALK_M])
			return
		elif Vector2(client.body.global_position.x - (_ride["from"] as Vector3).x, client.body.global_position.z - (_ride["from"] as Vector3).z).length() < RIDE_WALK_M and now - int(_ride["sent_msec"]) < 30000:
			return
		else:
			client.shot_run = false
			client._walk_dir = Vector3.ZERO
			client.run_speed = 0.0
			_ride["done"] = true
			print("shot runner: ride: rode %.1f m; pictures next" % Vector2(client.body.global_position.x - (_ride["from"] as Vector3).x, client.body.global_position.z - (_ride["from"] as Vector3).z).length())

	if ground_check and not _ground_check_set and _ground_steady and now - client.connected_msec > 10000:
		_ground_check_set = true
		_add_ground_check_views()

	if dig_steps > 0 and now - client.connected_msec > 12000:
		if _dig_i < dig_steps:
			if now >= _dig_next_msec:
				# The shovel reaches 3 m: as the hole deepens the ray runs out, so a player looks steeper (a real player would too).
				var eye: Vector3 = client.camera.global_position
				var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(eye, eye - client.camera.global_transform.basis.z * 3.0)
				query.exclude = [client.body.get_rid()]
				var hit: Dictionary = client.camera.get_world_3d().direct_space_state.intersect_ray(query)

				if _dig_i == 0 and _dig_pitch0 == 0.0:
					_dig_pitch0 = client.pitch

				if hit.is_empty() and client.pitch <= deg_to_rad(-88.0) + 0.001:
					# The hole is deeper than the shovel reaches from here: one short step on to fresh ground (the 20 digs go on), looking as at the start.
					var fwd: Vector3 = -client.body.global_transform.basis.z
					var fx: float = client.body.global_position.x + fwd.x * 0.9
					var fz: float = client.body.global_position.z + fwd.z * 0.9
					var fg: float = _ground(fx, fz)
					client.body.global_position = Vector3(fx, client.body.global_position.y if is_nan(fg) else fg + shot_pos.y, fz)
					client.pitch = _dig_pitch0
					client.camera.rotation.x = client.pitch
					print("shot runner: dig %d: hole out of reach, stepped 0.9 m on (pitch %.0f)" % [_dig_i, rad_to_deg(client.pitch)])
					_dig_next_msec = now + 1500
					return

				if hit.is_empty() and client.pitch > deg_to_rad(-88.0):
					client.pitch = maxf(client.pitch - deg_to_rad(6.0), deg_to_rad(-88.0))
					client.camera.rotation.x = client.pitch
					print("shot runner: dig %d: nothing in reach, looking steeper (pitch %.0f)" % [_dig_i, rad_to_deg(client.pitch)])
					_dig_next_msec = now + 300
					return

				print("shot runner: dig %d: pitch %.0f, ray hit %s" % [_dig_i, rad_to_deg(client.pitch), str(hit["position"]) if not hit.is_empty() else "none"])
				var in_hand: int = client.held.held_slot
				var pick: bool = in_hand >= 0 and str(client.items.table.entry(client.items.table.id_of(client.items.inventory.numbers[in_hand])).get("tool_class", "")) == "pick"

				if pick:
					client.items.net.inventory_action.rpc_id(1, Net.ACT_MINE, client.held.held_slot + 1, 0, 0, hit["position"])   # a pick in hand: a pick stroke, as the held pick swings (held_item)
				else:
					client.held._dig_here()
				_dig_i += 1
				_dig_next_msec = now + 900

			return

		if not _dig_dropped:
			_vein_report("dig")
			# Dirt on the ground by a real drop: a stack of what the digs gave goes on the ground 1.2 m ahead, beside the hole (Dave 2026-10-23).
			_dig_dropped = true
			var inv = client.items.inventory
			var soil_slot: int = inv.numbers.find(client.items.table.number_of("soil"))
			var bp: Vector3 = client.body.global_position
			var ahead: Vector3 = -client.body.global_transform.basis.z
			var spot_x: float = bp.x + ahead.x * 1.2
			var spot_z: float = bp.z + ahead.z * 1.2
			var spot_ground: float = _ground(spot_x, spot_z)

			if soil_slot >= 0:
				client.items.net.inventory_action.rpc_id(1, Net.ACT_DROP, soil_slot, 0, int(inv.counts[soil_slot]), Vector3(spot_x, bp.y - 1.0 if is_nan(spot_ground) else spot_ground, spot_z))
			else:
				print("shot runner: no soil in the pack to drop")

			_dig_next_msec = now + 3000
			return

		if not _dig_level:
			if now < _dig_next_msec:
				return

			_dig_level = true
			var back: Vector3 = client.body.global_transform.basis.z      # a very short step back (back_m), then look down at the hole and the dirt
			var back_x: float = client.body.global_position.x + back.x * back_m
			var back_z: float = client.body.global_position.z + back.z * back_m
			var back_ground: float = _ground(back_x, back_z)
			client.body.global_position = Vector3(back_x, client.body.global_position.y if is_nan(back_ground) else back_ground + shot_pos.y, back_z)
			client.pitch = deg_to_rad(look_down_deg)      # look down, then spin a full turn with a picture every quarter
			client.camera.rotation.x = client.pitch
			_spin_next_msec = now + 4000
			_moved_msec = now
			return

		if _spin_i < 4:
			if now >= _spin_next_msec:
				var spin_image: Image = get_viewport().get_texture().get_image()
				spin_image.save_png("%s/%s_spin%d.png" % [dir, shots[_index]["name"], _spin_i])
				print("shot runner: saved spin %d" % _spin_i)
				_spin_i += 1
				client.body.rotation.y -= PI * 0.5
				_spin_next_msec = now + 2500

			return

		if _spin_i == 4:
			_spin_i = 5
			client.pitch = deg_to_rad(look_down_deg)
			client.camera.rotation.x = client.pitch
			_moved_msec = now
			return

	# A drop or a seeded pile: a short step back, then look down at the spot (TEST_RECIPE.md), settle, then the picture.
	if ground_test and dig_steps == 0 and not _finish_done and now - client.connected_msec > 13000 and (not drop_it or (_dropped and now - _drop_msec > drop_settle_ms)):
		_finish_done = true
		var behind: Vector3 = client.body.global_transform.basis.z
		var bx: float = client.body.global_position.x + behind.x * back_m
		var bz: float = client.body.global_position.z + behind.z * back_m
		var bg: float = _ground(bx, bz)
		client.body.global_position = Vector3(bx, client.body.global_position.y if is_nan(bg) else bg + shot_pos.y, bz)
		client.pitch = deg_to_rad(look_down_deg)
		client.camera.rotation.x = client.pitch
		_moved_msec = now
		return

	if ground_test and drop_it and dig_steps == 0 and not _finish_done:
		return      # a drop or a placement is still to happen (13 s after joining, then the settle time): never take the picture before it (the lit fire frame was blank)

	if item_mode:
		client.flora.visible = false

		if not _item_built:
			if _dropped and now - _drop_msec > drop_settle_ms:
				_build_item_views(now)

			return

	if not flora_names.is_empty() and _flora_t == 0:
		_show_flora(now)
		return

	if not animal_names.is_empty() and _animals_t == 0:
		_show_animals(now)
		return

	if _animals_t != 0 and now - _animals_t < 6000:
		return

	if plan_name != "" and _plan_state < 4:
		_place_plan(now)
		return

	if plan_name != "" and not _plan_reported and not _plan_quiet(now):
		return

	if plan_name != "" and not _plan_reported:
		_report_plan()

	if ghost_bp != "" and not _ghost_set and not _pick_ghost(now):
		return

	if not showroom_rows.is_empty() and _showroom_t == 0:
		_show_showroom(now)
		return

	if _showroom_t != 0 and now - _showroom_t < 9000:
		return

	if _showroom_t != 0 and not _showroom_tagged:
		_showroom_tagged = true
		_tag_showroom()
		return

	if not piece_names.is_empty() and _pieces_t == 0:
		_show_pieces(now)
		return

	if (_flora_t != 0 and now - _flora_t < 6000) or (_pieces_t != 0 and now - _pieces_t < 4000):
		return

	if _pieces_t != 0 and not _pieces_regrounded:
		_reground_pieces()

	if piece_views and not _piece_built:
		_build_piece_views()
		return

	if _view_i < views.size():
		_run_view(now)
		return

	if lapse_frames > 0 and _lapse_state != 2:
		if _lapse_state == 0:
			_lapse_state = 1
			_run_lapse()

		return

	if chop_strip and _chop_state != 2 and client.held != null:
		if _chop_state == 0:
			_chop_state = 1
			_run_chop_strip()

		return

	if _angle_i < angles.size() and float(shots[_index]["walk"]) >= 0.0:
		if _angle_msec == 0:
			side_deg = float(angles[_angle_i]["deg"])
			side_dist = float(angles[_angle_i]["dist"])
			_angle_msec = now
			return

		if now - _angle_msec < 300:   # a few frames with the camera at the new angle (it is placed every frame; nothing else moves)
			return

		var angle_path: String = "%s/%s_%s%s.png" % [dir, shots[_index]["name"], angles[_angle_i]["name"], "_FAILED" if _land_failed else ""]
		var angle_image: Image = get_viewport().get_texture().get_image()
		var angle_error: int = angle_image.save_png(angle_path)
		print("shot runner: %s %s (%dx%d) angle %.0f dist %.2f" % ["saved" if angle_error == OK else "FAILED to save (error %d)" % angle_error, angle_path, angle_image.get_width(), angle_image.get_height(), float(angles[_angle_i]["deg"]), side_dist])
		_angle_i += 1
		_angle_msec = 0

		if _angle_i < angles.size():
			return

	_print_state()
	_print_body_height()

	if not flora_names.is_empty():
		_print_flora_row()

	if ghost_bp != "" and client.held != null and client.held._blueprint != null:
		print("shot runner: ghost %s at %s turned %d snapped %s state %s" % [ghost_bp, str(client.held._blueprint_at.snapped(Vector3(0.01, 0.01, 0.01))), client.held._blueprint_yaw, str(client.held._ghost_on_base), client.held.blueprint_state])

	var image: Image = get_viewport().get_texture().get_image()
	var path: String = "%s/%s%s.png" % [dir, shots[_index]["name"], "_FAILED" if _land_failed else ""]

	var base_picture: bool = angles.is_empty() or float(shots[_index]["walk"]) < 0.0   # with --shot-angles the angle pictures are the shot's pictures
	var save_error: int = image.save_png(path) if base_picture else OK

	if save_error != OK:
		print("shot runner: FAILED to save %s (error %d)" % [path, save_error])

	print("shot runner: timing %s: ready %.1f s after joining, landed %.1f s later, picture %.1f s after landing" % [shots[_index]["name"], float(_t_ready_msec - client.connected_msec) / 1000.0, float(_t_landed_msec - _t_ready_msec) / 1000.0, float(now - _t_landed_msec) / 1000.0])
	var p: Vector3 = client.body.global_position
	if client.held != null and give_item != "":
		print("shot runner: held id %s holding %s model %s mounted %s" % [client.held.held_id(), str(client.held.holding), str(client.held._model != null), str(client.held._mounted)])
		var hm = client.held._model
		if hm != null:
			var aabb: AABB = AABB()
			for ch in hm.get_children():
				if ch is MeshInstance3D:
					aabb = (ch as MeshInstance3D).get_aabb()
			var mi: MeshInstance3D = hm as MeshInstance3D
			print("shot runner: held is MeshInstance3D %s mesh %s aabb %s scale %s" % [str(mi != null), str(mi.mesh) if mi != null else "-", str(mi.mesh.get_aabb().size) if mi != null and mi.mesh != null else "-", str(hm.scale)])
			var cam: Camera3D = client.camera
			print("shot runner: camera at %s forward %s, model offset from camera %s, dot with forward %.2f, view_cam at %s" % [str(cam.global_position), str(-cam.global_transform.basis.z), str(hm.global_position - cam.global_position), (hm.global_position - cam.global_position).dot(-cam.global_transform.basis.z), str(client.view_cam.global_position) if client.view_cam != null else "-"])
			print("shot runner: held model at %s visible %s in tree %s parent %s children %d first aabb %s; body at %s" % [str(hm.global_position), str(hm.visible), str(hm.is_visible_in_tree()), str(hm.get_parent().name), hm.get_child_count(), str(aabb.size), str(client.body.global_position)])

	if base_picture and save_error == OK:
		print("shot runner: saved %s (%dx%d) at %s, ground %.1f" % [path, image.get_width(), image.get_height(), str(p), _ground(p.x, p.z)])

	if shot_lit and client.held != null:
		print("shot runner: lit %s" % _flame_state())

	print("shot runner: " + client.wind_line(client.weather))

	# Ground guard (warning only): the voxel ground reading is flaky while a spot is still loading (31.0, then 15.0, then 63.0 at one spot in a test), so the camera is never moved
	# for it; but a camera inside solid ground, no floor under it, or a reading below the sea floor of a land spot, means the picture is probably from under the world: say so.
	# The floor is read from just above the camera, not from 1500 m: from the sky the ray stops on the hilltop over a cave and every cave shot warned (Sonny, 8 Nov 2026).
	var guard_ground: float = _ground(p.x, p.z, p.y + GUARD_ABOVE_M)
	var in_rock: bool = _solid_at(p)
	_print_view()

	if is_nan(guard_ground) or in_rock or p.y < guard_ground - 3.0 or guard_ground <= -30.0:
		print("shot runner: WARNING ground not loaded at (%.1f, %.1f): floor reading %.1f, camera y %.1f%s; the picture may be from under the world, raise --shot-settle (75 s worked)" % [p.x, p.z, guard_ground, p.y, ", the camera is inside solid ground" if in_rock else ""])
	var falls: Array = client.flora.fall_list()
	falls.sort_custom(func(a, b): return (a["base"] as Vector3).distance_to(p) < (b["base"] as Vector3).distance_to(p))

	for n in range(mini(falls.size(), 12)):
		var fall: Dictionary = falls[n]
		print("shot runner: fall %d top %s base %s flow %.1f width %.1f" % [n, str(fall["top"]), str(fall["base"]), float(fall["flow"]), float(fall["width"])])

	_cost_then_next(now)


# One line of facts so pass or fail is not by eye only: where the player is, what the pack holds, and every loose world item within 6 m
# with its height above the ground under it (a gap over 0.15 m is floating).

# The tree-fall rig (--shot-fell=flat|steep): picks a loaded tree on the flattest or steepest ground, stands on its downhill side, fells it with real axe blows
# (so the server's resting pose is what shows), photographs before, falling and resting (from the side), then chops the stump with pictures.
func _fell_snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, name])
	print("shot runner: saved fell picture %s" % name)


func _fell_face(from: Vector3, target: Vector3, pitch_deg: float) -> void:
	var v: Vector3 = target - from
	client.body.rotation.y = atan2(-v.x, -v.z)
	client.pitch = deg_to_rad(pitch_deg)
	client.camera.rotation.x = client.pitch
	client.body.velocity = Vector3.ZERO


func _fell_stand(at: Vector3) -> void:
	var g: float = _ground(at.x, at.z)
	client.body.global_position = Vector3(at.x, (client.body.global_position.y if is_nan(g) else g) + 0.1, at.z)
	client.body.velocity = Vector3.ZERO


func _fell_tick(now: int) -> void:
	var items = client.items
	var here: Vector3 = client.body.global_position

	if client.held != null:
		client.held.set_first_person(false)   # no arms or axe in the pictures

	if _fell_step == 0:
		items.net.inventory_action.rpc_id(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_axe"), 0, 1, Vector3.ZERO)
		var best_score: float = INF

		for chunk in client.flora._chunks:
			var held: Dictionary = client.flora._chunks[chunk]["items"]

			for n in range(held["ids"].size()):
				if int(client.flora._species.get(held["ids"][n] >> 16, {}).get("kind", 2)) != 0:
					continue

				var pos: Vector3 = held["positions"][n]

				if pos.distance_to(here) > 220.0 or float(held["heights"][n]) < 8.0:
					continue

				var up: Vector2 = Vector2.ZERO
				var rise: float = 0.0

				for k in 8:
					var a: float = TAU * float(k) / 8.0
					var d: Vector2 = Vector2(cos(a), sin(a))
					var g1: float = _ground(pos.x + d.x * 8.0, pos.z + d.y * 8.0)
					var g0: float = _ground(pos.x - d.x * 8.0, pos.z - d.y * 8.0)

					if not is_nan(g1) and not is_nan(g0) and (g1 - g0) / 16.0 > rise:
						rise = (g1 - g0) / 16.0
						up = d

				var score: float = rise if fell_mode == "flat" else -rise

				if up != Vector2.ZERO and score < best_score:
					best_score = score
					_fell_tree = [chunk, held["ids"][n], pos, float(held["heights"][n])]
					_fell_up = up

		if _fell_tree.is_empty():
			if now - client.connected_msec < 420000:
				return   # the flora is still loading (it follows the ground, minutes on a fresh world): look again next frame

			print("shot runner: fell: no tree loaded")
			_fell_step = 99
			return

		print("shot runner: fell tree %s at %s height %.1f, slope %.2f toward %s" % [str(_fell_tree[1]), str(_fell_tree[2]), _fell_tree[3], absf(best_score), str(_fell_up)])
		var tp: Vector3 = _fell_tree[2]
		var stand: Vector2 = Vector2(tp.x, tp.z) - _fell_up * 3.0
		_fell_stand(Vector3(stand.x, 0.0, stand.y))
		_fell_face(client.body.global_position, tp + Vector3(0.0, 4.0, 0.0), 22.0)
		_fell_t = now
		_fell_step = 1
		return

	if _fell_step == 1:
		if now - _fell_t > 4000:
			_fell_snap("fell_before")
			_fell_t = now
			_fell_step = 2

		return

	if _fell_step == 2:
		if now - _fell_t < 1500:
			return

		for id in items._world:
			if int(items._world[id]["state"]) == 4 and bool(items._world[id].get("extra", {}).get("fresh", false)):   # the stump of the tree coming down now (its logs fall round it)
				_fell_trunk = id
				_fell_stump = id
				_fell_extra = items._world[id].get("extra", {})

		if _fell_trunk != 0:
			_fell_t = now
			_fell_step = 3
			return

		var tree: Array = _fell_tree
		items.net.inventory_action.rpc_id(1, Net.ACT_HIT, tree[1], tree[0].x, tree[0].y, Vector3(float(items.inventory.numbers.find(items.table.number_of("stone_axe")) + 1), 0.0, 0.0))
		_fell_t = now - 800
		return

	if _fell_step == 3:
		if now - _fell_t > 500:
			_fell_snap("fell_falling")
			_fell_t = now
			_fell_step = 4

		return

	if _fell_step == 4:
		if now - _fell_t > 3500:
			var extra: Dictionary = items._world[_fell_trunk].get("extra", {}) if items._world.has(_fell_trunk) else _fell_extra
			print("shot runner: fell tree yaw %.3f pitch %.3f length %.1f radius %.2f" % [float(extra.get("yaw", 0.0)), float(extra.get("pitch", 0.0)), float(extra.get("length", 0.0)), float(extra.get("radius", 0.0))])
			var tp: Vector3 = _fell_tree[2]
			var dir: Vector2 = Vector2(sin(float(extra.get("yaw", 0.0))), cos(float(extra.get("yaw", 0.0))))
			var mid: Vector3 = tp + Vector3(dir.x, 0.0, dir.y) * float(extra.get("length", 10.0)) * 0.5
			var side: Vector2 = Vector2(-dir.y, dir.x)
			_fell_stand(Vector3(mid.x + side.x * 18.0, 0.0, mid.z + side.y * 18.0))
			client.body.global_position.y += 4.0      # a few metres up, looking down at the fallen logs from the side, so grass and the stump do not hide them
			_fell_face(client.body.global_position, mid + Vector3(0.0, 0.5, 0.0), -14.0)
			_fell_t = now
			_fell_step = 5

		return

	if _fell_step == 5:
		if now - _fell_t > 3500:
			_fell_snap("fell_resting")
			var tp2: Vector3 = _fell_tree[2]
			_fell_stand(Vector3(tp2.x + 1.6, 0.0, tp2.z))
			_fell_face(client.body.global_position, tp2 + Vector3(0.0, 0.3, 0.0), -35.0)
			_fell_t = now
			_fell_step = 6

		return

	if _fell_step == 6:
		if now - _fell_t < 2500:
			return

		if not items._world.has(_fell_stump):
			_fell_snap("stump_gone")
			_fell_step = 99
			return

		var blows: int = int(items._world[_fell_stump].get("blows", 0)) + 1
		items.net.inventory_action.rpc_id(1, Net.ACT_PROCESS, _fell_stump, 0, 0, Vector3(float(items.inventory.numbers.find(items.table.number_of("stone_axe")) + 1), 0.0, 0.0))   # the axe given at step 0 is the one in hand (protocol 115)
		_fell_t = now - 1900
		items._world[_fell_stump]["blows"] = blows

		if blows == 3:
			_fell_snap("stump_chop")

		return

func _print_state() -> void:
	if client.items == null:
		return

	var p: Vector3 = client.body.global_position
	var rows: PackedStringArray = PackedStringArray()

	for id in client.items._world:
		var it: Dictionary = client.items._world[id]
		var at: Vector3 = it["pos"]

		if Vector2(at.x - p.x, at.z - p.z).length() > 6.0:
			continue

		var floor_y: float = _ground(at.x, at.z)
		var drawn_y: float = (it["node"] as Node3D).position.y - float(it.get("snap_dy", 0.12))      # where the node is drawn (the client snaps loose items to the ground); loose nodes sit snap_dy (0.12, a natural stone or stick its own sink) above their ground
		var phys_y: float = client._ground_below(at + Vector3(0.0, 0.5, 0.0))      # what the client snaps to (the collision ground)
		rows.append("%s x%d server y %.2f drawn y %.2f collision ground %.2f voxel ground %s gap %s dist %.1f" % [client.items.table.id_of(int(it["number"])), int(it["count"]), at.y, drawn_y, phys_y, "?" if is_nan(floor_y) else "%.2f" % floor_y, "?" if is_nan(floor_y) else "%.2f" % (drawn_y - floor_y), Vector2(at.x - p.x, at.z - p.z).length()])

	print("shot runner: state: expect \"%s\"; player %s pitch %.0f; %d loose items within 6 m: %s" % [expect, str(p), rad_to_deg(client.pitch), rows.size(), "; ".join(rows)])
	# The nearest heap of loose stones (count 6 or more, QA #28), so a retake can stand 4 m south of it (--at x,z+4 --yaw 0) and look at it.
	var heap_d: float = INF
	var heap_at: Vector3 = Vector3.INF
	var heap_y: float = NAN

	for id in client.items._world:
		var heap: Dictionary = client.items._world[id]

		if int(heap["state"]) == 0 and int(heap["count"]) >= 6 and client.items.table.id_of(int(heap["number"])) == "stone" and Vector2(heap["pos"].x - p.x, heap["pos"].z - p.z).length() < heap_d:
			heap_d = Vector2(heap["pos"].x - p.x, heap["pos"].z - p.z).length()
			heap_at = heap["pos"]
			heap_y = (heap["node"] as Node3D).position.y

	print("shot runner: nearest stone heap: %s" % ("none" if heap_at == Vector3.INF else "%.1f,%.1f (y %.2f drawn y %.2f collision ground %.2f) %.1f m off" % [heap_at.x, heap_at.z, heap_at.y, heap_y, client._ground_below(heap_at + Vector3(0.0, 0.5, 0.0)), heap_d]))


# A labelled row of animals (MikeW, 7 Nov 2026): one of each named kind 4 m ahead of the player, built by the real animal view, so a
# realistic model (data/animals/models.json) shows as it does in the game. The bodies are the view's children but not in its live rows,
# so the server's animal updates leave them alone. Prints one "shot runner: animals row" line naming how each was drawn.
func _show_animals(now: int) -> void:
	var view = client._animal_view_node      # src/client/animal_view.gd (untyped: its own functions are called)
	_animals_t = now

	if view == null:
		print("shot runner: animals row: no animal view")
		return

	var p: Vector3 = client.body.global_position
	var n: int = animal_names.size()
	var spacing: float = 3.0
	var drawn: PackedStringArray = PackedStringArray()
	var middle: Vector3 = Vector3.ZERO
	var count: int = 0

	for i in range(n):
		var name_text: String = animal_names[i]
		var young: bool = name_text.begins_with("young_")
		var kind: String = name_text.trim_prefix("young_")
		var number: Variant = AnimalViewScript.KIND_OF_SPECIES.find_key(kind)

		if number == null:
			drawn.append("%s unknown" % name_text)
			continue

		# Dead bodies (BugsList 187): "dead" draws the animal's own dead body as a carcass row seen later does (animal_view dead_body: the
		# death clip's last pose, or tipped onto its side); "carcass" the old hand-built body (carcass_look.gd), for before-and-after pictures.
		var node: Node3D

		if animal_role == "dead":
			node = view.dead_body(kind, 900000 + i, int(number) + (AnimalViewScript.YOUNG_NUM if young else 0), Vector3.INF)
		elif animal_role == "carcass":
			node = CarcassLookScript.build(kind)
		else:
			node = view._make_for_species(int(number), 900000 + i, young)

		if node == null:
			drawn.append("%s not drawn" % name_text)
			continue

		var x: float = p.x + (float(i) - float(n - 1) * 0.5) * spacing
		var z: float = p.z - 4.0
		# The ground as drawn and walked on (a physics ray, client._ground_below, from 20 m over the player's height), not the voxel
		# reading: that is a whole cell at floor(x, z) and stood the row's first animal half under the ground in every picture (Lane A,
		# PR #1906, 25 Nov 2026: the sinking followed the left spot, not the animal). The voxel reading stays as the fallback, and says so.
		var g: float = client._ground_below(Vector3(x, p.y + 18.0, z)) if client.body != null and client.body.is_inside_tree() else NAN
		var voxel: bool = is_nan(g)

		if voxel:
			g = _ground(x, z)

		if is_nan(g):
			g = p.y - 1.5

		node.position = Vector3(x, g, z)
		node.rotation.y = PI * 0.5       # side on to the camera
		if young and not node.has_meta("young_model") and not animal_role in ["dead", "carcass"]:
			node.scale = Vector3.ONE * AnimalViewScript.YOUNG_SCALE

		view.add_child(node)

		if animal_role in ["dead", "carcass"]:
			drawn.append("%s %s" % [name_text, "dead body (own model)" if node.has_meta("dead_body") else "hand-built body"])
			middle += node.position
			count += 1
			continue

		if node.has_meta("player"):
			var player: AnimationPlayer = node.get_meta("player")
			var roles: Dictionary = player.get_meta("roles", {})
			# The role the animal view resolved (graze unless --shot-animal-role). A moving state (1 walk, 2 flee, 11 charge) has no role of its
			# own: the game picks its gait clip by pace (AnimalGait.moving_clip), so pass the gait (walk, trot or run) for those.
			var clip: String = AnimalGait.moving_clip(roles, animal_role) if animal_role in ["walk", "trot", "run"] else str(roles.get(animal_role, roles.get("0", "")))

			if clip != "" and player.has_animation(clip):
				player.play(clip)

				if animal_at >= 0.0:
					player.seek(minf(animal_at, player.get_animation(clip).length), true)
					player.pause()

			drawn.append("%s model, role %s plays %s%s" % [name_text, animal_role if roles.has(animal_role) or animal_role in ["walk", "trot", "run"] else "0 (no role %s)" % animal_role, clip, " (voxel ground)" if voxel else ""])
		else:
			drawn.append("%s %s%s" % [name_text, "model" if node.has_meta("model") else "code", " (voxel ground)" if voxel else ""])
		middle += node.position
		count += 1

	print("shot runner: animals row: %s" % ", ".join(drawn))

	if count > 0:
		_subject = middle / float(count)
		_subject_set = true


# A labelled row of plants (look rig): one of each named species 4 m ahead of the player, drawn by the real flora view.
func _show_flora(now: int) -> void:
	var table: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json"))
	var by_name: Dictionary = {}

	for entry in table["entries"]:
		by_name[str(entry["name"])] = entry

	if summer:
		for species_id in client.flora._species:
			client.flora._species[species_id]["hardwood"] = false

	var p: Vector3 = client.body.global_position
	var items: Dictionary = {"ids": PackedInt32Array(), "positions": PackedVector3Array(), "heights": PackedFloat32Array(), "yaws": PackedFloat32Array()}
	var n: int = flora_names.size()

	for i in range(n):
		var entry: Dictionary = by_name.get(flora_names[i], {})

		if entry.is_empty():
			continue

		var x: float = p.x + (float(i) - float(n - 1) * 0.5) * flora_gap_m
		var z: float = p.z - 2.4
		var g: float = _ground(x, z)

		if is_nan(g):
			g = p.y - 1.5

		var range_m: Variant = entry.get("height_m", 1.0)
		var h: float = (float(range_m[0]) + float(range_m[1])) * 0.5 if range_m is Array else float(range_m)
		items["ids"].append((int(entry["id"]) << 16) | (i + 1))   # species id << 16 | a number unique in the chunk (the flora view reads ids >> 16)
		items["positions"].append(Vector3(x, g + flora_lift_m, z))
		items["heights"].append(h * flora_scale)
		items["yaws"].append(0.0)
		var tag: Label3D = Label3D.new()
		tag.text = str(entry.get("display", flora_names[i]))
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.fixed_size = true
		tag.pixel_size = 0.0009
		tag.font_size = 40
		tag.outline_size = 10
		tag.no_depth_test = true
		tag.position = Vector3(x, g + h + 0.5, z)
		client.add_child(tag)

	client.flora.keep_all = true

	if client._npc_view != null:
		client._npc_view.visible = false      # the row is the picture: Hob and Edda at the spawn camp stood in the plum pictures (night life, 30 Nov 2026)

	print("shot runner: flora row: cleared spots %d, lying logs %d, species known %d" % [client.flora.cleared.size(), client.flora.trunks.size(), client.flora._species.size()])
	var here: Vector2i = Vector2i(int(floor(p.x / client.flora.chunk_m)), int(floor((p.z - 2.4) / client.flora.chunk_m)))
	var empty: Dictionary = {"ids": PackedInt32Array(), "positions": PackedVector3Array(), "heights": PackedFloat32Array(), "yaws": PackedFloat32Array()}

	for dz in range(-1, 2):
		for dx in range(-1, 2):
			if dx != 0 or dz != 0:
				client.flora.set_chunk(here + Vector2i(dx, dz), empty.duplicate(true), p)

			client.rig_flora_hold[here + Vector2i(dx, dz)] = true

	client.flora.set_chunk(here, items, p)
	_flora_t = now

	if not items["positions"].is_empty():
		var spots: PackedVector3Array = items["positions"]
		var middle: Vector3 = Vector3.ZERO

		for spot in spots:
			middle += spot

		_subject = middle / float(spots.size())
		_subject_set = true

	if cam_above_m >= 0.0 and not items["positions"].is_empty():
		var subject: Vector3 = items["positions"][0]
		client.body.global_position.y = subject.y - flora_lift_m + cam_above_m - client.camera.position.y


# The client's world root (the terrain's parent), where the items view puts every placed thing; the client itself if there is none yet.
func _world_root() -> Node:
	return client.terrain.get_parent() if client.terrain != null and client.terrain.get_parent() != null else client


# A labelled row of building pieces (look rig --pieces): one of each named structure (data/items/structures.json key) 4 m ahead of the player, built by the
# game's own ghost_model (the builder a placed piece and the placement ghost use), spaced by their size, each with a name tag. One "shot runner: piece"
# line per piece is the pass/fail source: a piece that draws nothing says FAIL. Unknown names were already refused by tools/look_rig.sh.
func _show_pieces(now: int) -> void:
	var table: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))
	var defs: Dictionary = table.get("structures", {}) if typeof(table) == TYPE_DICTIONARY else {}
	var models: Array = []
	var p: Vector3 = client.body.global_position

	for piece_name in piece_names:
		# "look:NAME" (look_rig --look / --looks): a look drawn straight from look_table.gd, no structure needed (a look nothing points at yet).
		if str(piece_name).begins_with("look:"):
			var look_name: String = str(piece_name).trim_prefix("look:")

			if not LookTable.has_look(look_name):
				print("shot runner: piece %s FAIL not in look_table.gd" % piece_name)
				continue

			var look_model: Node3D = LookTable.build(look_name)
			_world_root().add_child(look_model)
			look_model.set_meta("piece_name", str(piece_name))
			look_model.rotation.y = deg_to_rad(pieces_yaw_deg)
			models.append([str(piece_name), {"state": -1, "look": look_name}, look_model])
			continue

		var def: Dictionary = defs.get(piece_name, {})

		if def.is_empty():
			print("shot runner: piece %s FAIL not in structures.json" % piece_name)
			continue

		if bool(def.get("planned", false)):
			print("shot runner: piece %s skipped: planned, not built yet" % piece_name)
			continue

		var model: Node3D = client.items.ghost_model(int(def["state"])) if piece_extra.is_empty() else client.items._model_for_state(int(def["state"]), piece_extra)

		if model == null:
			print("shot runner: piece %s FAIL no model for state %d" % [piece_name, int(def["state"])])
			continue

		# Drawn as placed (--shot-piece-extra): in the game the row hands a burning fire's Light to the lights list (inventory_view), which the rig
		# does not run, so it is switched on here for a smithy's coals or flare (forge 1 or 2) or anything lit.
		var fire_light: Light3D = model.get_node_or_null("Light") as Light3D

		if fire_light != null and (int(piece_extra.get("forge", 0)) >= 1 or int(piece_extra.get("lit", 0)) >= 1):
			fire_light.visible = true
		elif fire_light == null and int(piece_extra.get("lit", 0)) >= 1 and bool(def.get("lights", false)):
			# A lit torch, lantern, lamp or brazier: in the game the world row adds its flame and light (inventory_view, BuildingLook.lit_fixture).
			var fixture: Node3D = BuildingLookScript.lit_fixture(StructureLookScript.look_of(int(def["state"])))
			fixture.position += ModelFilesScript.fixture_shift(int(def["state"]), model)   # on a model's own torch head or wick, as inventory_view
			model.add_child(fixture)
			client.items._fireplace_smoke(model, int(def["state"]))   # a lit fireplace's smoke at its chimney top, as the world rows draw it
			var lamp: Light3D = fixture.get_node_or_null("Light") as Light3D

			if lamp != null:
				lamp.visible = true   # in the game the lights list switches it on (inventory_view), which the rig does not run

			if lamp is OmniLight3D and float(def.get("light_m", 0.0)) > 0.0:
				(lamp as OmniLight3D).omni_range = float(def["light_m"])

		if int(piece_extra.get("site", 0)) >= 1:
			client.items._make_site_look(model)   # a blueprint site waiting for materials, drawn as the game draws one (inventory_view world rows)

		_world_root().add_child(model)   # under the world root as the items view puts placed things, so the game's looks reach it (snow cover)
		model.set_meta("piece_name", str(piece_name))
		model.rotation.y = deg_to_rad(pieces_yaw_deg)
		models.append([str(piece_name), def, model])

	var widths: Array = []
	var total: float = 0.0

	for entry in models:
		var box: AABB = _aabb_of(entry[2])
		var width: float = maxf(box.size.x, box.size.z) if box.size != Vector3.ZERO else 1.0
		widths.append(width)
		total += width + 1.0

	var x: float = p.x - (total - 1.0) * 0.5
	var z: float = p.z - 4.0
	var subject_y: float = p.y - 1.5

	for n in range(models.size()):
		var model: Node3D = models[n][2]
		x += float(widths[n]) * 0.5
		var g: float = _piece_ground(x, z)

		if is_nan(g):
			g = p.y - 1.5

		model.global_position = Vector3(x, g, z)
		var box: AABB = _aabb_of(model)
		var height: float = box.size.y
		var tag: Label3D = Label3D.new()
		tag.text = str(models[n][0])
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.fixed_size = true
		tag.pixel_size = 0.0009
		tag.font_size = 40
		tag.outline_size = 10
		tag.no_depth_test = true
		tag.position = Vector3(x, g + maxf(height, 0.4) + 0.5, z)
		client.add_child(tag)
		model.set_meta("piece_tag", tag)
		# the drawn model's lowest point against its placement height (its own sink or lift, not the ground: see the "clearance" line after the reground)
		print("shot runner: piece %s %s state %d look %s size %.2f x %.2f x %.2f at %s, lowest point %+.3f m from its placement height" % [models[n][0], "FAIL empty" if box.size == Vector3.ZERO else "ok", int(models[n][1]["state"]), str(models[n][1].get("look", "")), box.size.x, box.size.y, box.size.z, str(model.global_position), box.position.y - g])
		x += float(widths[n]) * 0.5 + 1.0
		subject_y = g

	_subject = Vector3(p.x, subject_y, z)
	_subject_set = true
	_pieces_t = now


func _set_shadow_bias() -> void:
	if shadow_bias.x >= 0.0 and client._sun != null:
		client._sun.shadow_bias = shadow_bias.x
		client._sun.shadow_normal_bias = shadow_bias.y
		print("shot runner: sun shadow bias %.2f, normal bias %.2f (was 0.3 and 3.0 outdoors)" % [shadow_bias.x, shadow_bias.y])


# The drawn model's lowest point against the collision ground under its box, at 9 probes (its corners, edge middles and middle): "from A to
# B" is lowest point minus the highest and the lowest ground there. Both below 0: sunk in everywhere; above 0 somewhere: it floats over that
# part (the gap seen in a picture can also be the outdoor sun's shadow bias, which moves thin things' shadows off them).
func _print_clearance(model: Node3D, skip: Array) -> void:
	var box: AABB = _aabb_of(model)

	if box.size == Vector3.ZERO:
		return

	var worst: float = INF
	var best: float = -INF

	for fx in [0.0, 0.5, 1.0]:
		for fz in [0.0, 0.5, 1.0]:
			var from: Vector3 = Vector3(box.position.x + box.size.x * fx, box.end.y + 5.0, box.position.z + box.size.z * fz)
			var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from - Vector3(0.0, 20.0, 0.0))
			query.exclude = skip
			var hit: Dictionary = client.body.get_world_3d().direct_space_state.intersect_ray(query)

			if not hit.is_empty():
				worst = minf(worst, box.position.y - float(hit["position"].y))
				best = maxf(best, box.position.y - float(hit["position"].y))

	if is_inf(worst):
		print("shot runner: piece %s clearance: no ground under it" % str(model.get_meta("piece_name")))
	else:
		print("shot runner: piece %s clearance: lowest point from %+.3f to %+.3f m against the ground under it (below 0 = in the ground)" % [str(model.get_meta("piece_name")), worst, best])

	_print_surface_check(str(model.get_meta("piece_name")), box.get_center(), skip)


# The drawn ground against the collision ground (the snare read as floating about 5 cm over the drawn ground while the probe had its feet in
# the collision ground, 22 Nov 2026). At the four whole-metre columns round the piece: "mesh" is where the fine ground's values cross zero
# up that column (the LOD 0 mesh has its vertices there: the mesher puts them on that crossing), "hits" every collider a ray down meets in
# turn, each with its height and node name (the first is what placement and the clearance line use). A first hit above the mesh by more than a
# centimetre or two means the collision there is not the drawn ground (another block's or level's collider, or another body).
func _print_surface_check(piece: String, at: Vector3, skip: Array) -> void:
	var tool = client.terrain.get_voxel_tool()
	tool.channel = VoxelBuffer.CHANNEL_SDF

	for corner in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		var cx: int = int(floor(at.x)) + corner.x
		var cz: int = int(floor(at.z)) + corner.y
		var mesh_y: float = NAN
		var below: float = float(tool.get_voxel_f(Vector3i(cx, int(floor(at.y)) + 4, cz)))

		for k in range(4, -6, -1):
			var y0: int = int(floor(at.y)) + k - 1
			var lower: float = float(tool.get_voxel_f(Vector3i(cx, y0, cz)))

			if below > 0.0 and lower <= 0.0:
				mesh_y = float(y0) + lower / (lower - below)   # open above, solid below: the crossing, linear as the mesher places it
				break

			below = lower

		var hits: PackedStringArray = []
		var left: Array = skip.duplicate()

		for _n in 3:
			var from: Vector3 = Vector3(float(cx), at.y + 3.0, float(cz))
			var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from - Vector3(0.0, 8.0, 0.0))
			query.exclude = left
			var hit: Dictionary = client.body.get_world_3d().direct_space_state.intersect_ray(query)

			if hit.is_empty():
				break

			var what: Object = hit.get("collider")
			hits.append("%.3f %s" % [float(hit["position"].y), str(what.get("name")) if what != null else "?"])
			left.append(hit["rid"])

		print("shot runner: piece %s surface at %d,%d: mesh %.3f, hits %s" % [piece, cx, cz, mesh_y, ", ".join(hits) if not hits.is_empty() else "none"])


# After the 4 s piece wait: each piece is stood again on the physics ground. When _show_pieces ran, the collider under a piece may not have been built yet, and
# then the voxel raycast placed it; that reading is a whole cell, so on 22 Nov the idle Primitive smithy (stone_forge forge:1) stood about 0.9 m into the
# ground and read as two broken fragments. A piece with still no collider under it keeps its first height and says so.
func _reground_pieces() -> void:
	_pieces_regrounded = true
	_set_shadow_bias()
	var last: Node3D = null

	for child in client.get_children():
		if not (child is Node3D and child.has_meta("piece_name")):
			continue

		var model: Node3D = child
		last = model
		var at: Vector3 = model.global_position
		# A forge or smithy carries its own box collider (inventory_view._forge_glb), so the ray skips the piece's own bodies as well as the player's.
		var skip: Array = [client.body.get_rid()]

		for body in model.find_children("*", "CollisionObject3D", true, false):
			skip.append((body as CollisionObject3D).get_rid())

		var from: Vector3 = Vector3(at.x, maxf(client.body.global_position.y, at.y) + 5.0, at.z)
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from - Vector3(0.0, 205.0, 0.0))
		query.exclude = skip
		var hit: Dictionary = client.body.get_world_3d().direct_space_state.intersect_ray(query)
		var phys: float = float(hit["position"].y) if not hit.is_empty() else NAN

		if is_nan(phys):
			print("shot runner: piece %s reground: no collider under it, height %.2f kept (voxel reading)" % [str(model.get_meta("piece_name")), at.y])
			continue

		var shift: float = phys - at.y

		if absf(shift) < 0.05:
			print("shot runner: piece %s reground: already on the collision ground (%+.2f m)" % [str(model.get_meta("piece_name")), shift])
			_print_clearance(model, skip)
			continue

		model.global_position = Vector3(at.x, phys, at.z)
		var tag: Label3D = model.get_meta("piece_tag", null) as Label3D

		if tag != null:
			tag.global_position += Vector3(0.0, shift, 0.0)

		print("shot runner: piece %s reground %+.2f m to the collision ground, now at %s" % [str(model.get_meta("piece_name")), shift, str(model.global_position)])
		_print_clearance(model, skip)

	# The row views look at the last piece's height, as _show_pieces set it.
	if last != null and _subject_set:
		_subject.y = last.global_position.y


# --shot-piece-views: after _show_pieces, the first piece gets the four item views fitted to its drawn box (3 to 6 m, a low piece seen from higher up); the normal
# view loop takes the pictures and _check_item_view judges each (fills a third of the frame, centred, all inside). A piece that drew nothing or is missing says so
# and the run ends with the row pictures only.
func _build_piece_views() -> void:
	_piece_built = true
	_set_shadow_bias()
	var wanted: String = str(piece_names[0]) if piece_names.size() > 0 else ""
	var node: Node3D = null

	for child in client.get_children():
		if child is Node3D and child.has_meta("piece_name") and str(child.get_meta("piece_name")) == wanted:
			node = child

	if node == null:
		print("shot runner: piece-views skipped for %s: no model was built (missing or planned piece)" % wanted)
		views = []
		return

	var box: AABB = _aabb_of(node)

	if box.size == Vector3.ZERO:
		print("shot runner: piece-views FAIL %s draws nothing" % wanted)
		_item_failed = true
		views = []
		return

	var centre: Vector3 = box.get_center()
	# Where the piece stands (re-grounded by _reground_pieces): a ray at the centre would land on the piece's own collider top (a forge's box).
	var ground: float = node.global_position.y
	var size: Vector2 = get_viewport().get_visible_rect().size
	var low: bool = box.size.y < 0.6 * maxf(box.size.x, box.size.z)
	_item_node = node
	_item_box = box
	views = ItemCam.views(box, client.camera.fov, box.position.y if is_nan(ground) else ground, size.x / maxf(size.y, 1.0), Vector2.ZERO, Vector3.ZERO, 6.0, low)
	_subject = centre
	_subject_set = true
	client.flying = true
	client.body.collision_mask = 0
	client.body.collision_layer = 0
	print("shot runner: piece %s at %s, box %s, %d views%s" % [wanted, str(centre), str(box.size), views.size(), " (low piece: higher orbit)" if low else ""])


# --showroom: turn Admin mode on so the server lays the showroom rows out as real world items, then one view per chosen row from the west side
# (the rows run north to south, start/step in metres east and south of the spawn point), looking east. _tag_showroom then puts a name tag over each
# item and prints one "shot runner: showroom row" line per row: how many of its items were found where they belong (world_item_name_near).
# A --showroom word picks rows in this order: a row whose whole label is that word ("Shovels"), else rows with that word as one of their words
# ("K1" is in "Kathleen K1 flowers" but not "Kathleen K10 wood and fibre"), else a part of a label (shovels finds "Big shovels"). Any case.
func _showroom_label_matches(label: String, want: String, rows: Array) -> bool:
	var word: String = want.to_lower()
	var low: String = label.to_lower()
	var whole: bool = false
	var by_word: bool = false

	for row in rows:
		var other: String = str(row.get("label", "")).to_lower()
		whole = whole or other == word
		by_word = by_word or other.replace(":", " ").split(" ", false).has(word)

	if whole:
		return low == word

	if by_word:
		return low.replace(":", " ").split(" ", false).has(word)

	return low.contains(word)


func _show_showroom(now: int) -> void:
	if client.showroom == null:
		return    # the client has not read the world's spawn yet: try again next frame

	var table: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/showroom.json"))
	var rows: Array = table.get("rows", []) if typeof(table) == TYPE_DICTIONARY else []
	var origin: Vector3 = client.showroom.origin
	var chosen: Array = []

	for row in rows:
		var label: String = str(row.get("label", ""))
		var take: bool = showroom_rows.has("all")

		for want in showroom_rows:
			if _showroom_label_matches(label, want, rows):
				take = true

		if take:
			chosen.append(row)

	if chosen.is_empty():
		var labels: PackedStringArray = PackedStringArray()

		for row in rows:
			labels.append(str(row.get("label", "")))

		print("shot runner: --showroom error: no row matches %s; rows: %s" % [str(showroom_rows), ", ".join(labels)])
		(Engine.get_main_loop() as SceneTree).quit(2)
		return

	client.items.admin_craft = true
	client.net.inventory_action.rpc_id(1, Net.ACT_ADMIN_MODE, 1, 0, 0, Vector3.ZERO)
	views = []

	for row in chosen:
		var start: Array = row.get("start", [0, 0])
		var step: Array = row.get("step", [0, 1.5])
		var items: Array = row.get("items", [])
		var per: int = showroom_per if showroom_per > 0 else maxi(items.size(), 1)
		var parts: int = int(ceil(float(items.size()) / float(per)))

		# One picture for the whole row, or (--showroom-per N) one per N items framed to those items: close enough to see a small item.
		for part in range(maxi(parts, 1)):
			var first: int = part * per
			var count: int = mini(per, items.size() - first)
			var length: float = Vector2(float(step[0]), float(step[1])).length() * float(maxi(count - 1, 1))
			var mid_x: float = origin.x + float(start[0]) + float(step[0]) * (float(first) + float(count - 1) * 0.5)
			var mid_z: float = origin.z + float(start[1]) + float(step[1]) * (float(first) + float(count - 1) * 0.5)
			var dist: float = (2.0 + length * 0.6) if showroom_per > 0 else 3.0 + length * 0.9
			var above: float = showroom_cam_height if showroom_cam_height > 0.0 else ((1.2 + length * 0.2) if showroom_per > 0 else 1.6 + length * 0.25)
			var view_name: String = str(row.get("label", "row")).to_lower().replace(" ", "_").replace(":", "")

			if parts > 1:
				view_name += "_part%d" % (part + 1)

			views.append({"name": view_name, "dist": dist, "pitch": showroom_look_down if showroom_look_down <= 90.0 else -rad_to_deg(atan2(above, dist)) + 3.0, "above": above, "cam_x": mid_x - dist, "cam_z": mid_z, "yaw": -90.0})

		_showroom_rows_chosen.append(row)

	_showroom_t = now


# How many pairs of name tags overlap on screen from the current camera (an estimate: a tag is about 0.45 x font size wide per letter, one font size
# high, drawn at fixed screen size). OVERLAP n = tags in the way of each other: raise --showroom-spread or the camera.
func _tag_overlaps() -> String:
	var boxes: Array = []
	var cam: Camera3D = client.camera

	for tag in _showroom_tags:
		var label: Label3D = tag
		var world: Vector3 = label.global_position

		if cam.is_position_behind(world):
			continue

		var at: Vector2 = cam.unproject_position(world)

		if not get_viewport().get_visible_rect().has_point(at):
			continue

		var size: Vector2 = Vector2(float(label.text.length()) * float(label.font_size) * 0.45, float(label.font_size))
		boxes.append(Rect2(at - size * 0.5, size))

	var pairs: int = 0

	for a in range(boxes.size()):
		for b in range(a + 1, boxes.size()):
			if (boxes[a] as Rect2).intersects(boxes[b]):
				pairs += 1

	return "%s (%d tags, %d overlapping pairs)" % ["ok" if pairs == 0 else "OVERLAP", boxes.size(), pairs]


func _tag_showroom() -> void:
	var origin: Vector3 = client.showroom.origin

	for row in _showroom_rows_chosen:
		var start: Array = row.get("start", [0, 0])
		var step: Array = row.get("step", [0, 1.5])
		var items: Array = row.get("items", [])
		var found: int = 0

		for n in range(items.size()):
			var x: float = origin.x + float(start[0]) + float(step[0]) * float(n)
			var z: float = origin.z + float(start[1]) + float(step[1]) * float(n)
			var g: float = _ground(x, z)

			if is_nan(g):
				g = origin.y

			if client.items.world_item_name_near(Vector3(x, g + 0.2, z), 0.9) != "":
				found += 1

			var tag: Label3D = Label3D.new()
			tag.text = str(items[n][0])
			tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			tag.fixed_size = true
			tag.pixel_size = 0.0007
			tag.font_size = 36
			tag.outline_size = 10
			tag.no_depth_test = true
			tag.position = Vector3(x, g + 0.9 + (float(n % 3) * 0.45 if showroom_spread else 0.0), z)
			client.add_child(tag)
			_showroom_tags.append(tag)

		print("shot runner: showroom row %s %s items %d found %d" % [str(row.get("label", "")), "ok" if found == items.size() else "FAIL missing", items.size(), found])


# The box round every mesh under `node`, in world space (an empty AABB when nothing draws).
func _aabb_of(node: Node) -> AABB:
	var box: AABB = AABB()
	var found: bool = false
	var stack: Array = [node]

	while not stack.is_empty():
		var current: Node = stack.pop_back()

		if current is MeshInstance3D and (current as MeshInstance3D).mesh != null:
			var world: AABB = (current as MeshInstance3D).global_transform * (current as MeshInstance3D).get_aabb()
			box = world if not found else box.merge(world)
			found = true

		stack.append_array(current.get_children())

	return box


# --shot-views="name:dist:pitch:above;name2:...": extra pictures of the placed scene from other cameras, all in one start. dist = metres from the
# subject (south of it, looking north), pitch = degrees, above = camera metres above the ground there. Names must be unique: the frames are
# <shot name>_<view name>.png. Anything wrong in the text stops the run with a clear line (exit code 2).
func _parse_views(text: String) -> Array:
	var list: Array = []
	var seen: Dictionary = {}

	for part in text.split(";", false):
		var pieces: PackedStringArray = part.split(":", false)
		var problem: String = ""

		if pieces.size() != 4:
			problem = "'%s' needs 4 parts name:dist:pitch:above" % part
		elif seen.has(pieces[0]):
			problem = "name '%s' is used twice" % pieces[0]
		elif not (pieces[1].is_valid_float() and pieces[2].is_valid_float() and pieces[3].is_valid_float()):
			problem = "'%s' dist, pitch and above must be numbers" % part
		elif float(pieces[1]) < 0.0 or float(pieces[3]) < 0.0:
			problem = "'%s' dist and above cannot be negative" % part

		if problem != "":
			print("shot runner: --views error: %s" % problem)
			(Engine.get_main_loop() as SceneTree).quit(2)
			return []

		seen[pieces[0]] = true
		list.append({"name": pieces[0], "dist": float(pieces[1]), "pitch": float(pieces[2]), "above": float(pieces[3])})

	return list


# --shot-item: finds the dropped item, measures it and makes the four views (the normal view loop then takes the pictures). Gives up (FAILED) after 25 s.
func _build_item_views(now: int) -> void:
	var best: Dictionary = {}
	var best_d: float = INF

	for id in client.items._world:
		var it: Dictionary = client.items._world[id]

		if client.items.table.id_of(int(it["number"])) != client.items.table.id_of(client.items.table.number_of(give_item)):
			continue

		var d: float = (it["pos"] as Vector3).distance_to(_item_spot)

		if d < best_d and it.get("node") != null:
			best = it
			best_d = d

	if best.is_empty() or best_d > 3.0:
		if now - _drop_msec > 25000:
			_item_failed = true
			_item_built = true
			print("shot runner: FAILED no ground at this spot: item %s never showed up on the ground near %s (water, or the ground there is not loaded)" % [give_item, str(_item_spot)])

		return

	_item_node = best["node"]
	_item_box = _node_aabb(_item_node)

	if _item_box.size == Vector3.ZERO:
		_item_box = AABB((best["pos"] as Vector3) - Vector3(0.1, 0.0, 0.1), Vector3(0.2, 0.2, 0.2))

	var centre: Vector3 = _item_box.get_center()
	var ground: float = _ground(centre.x, centre.z)
	var size: Vector2 = get_viewport().get_visible_rect().size
	views = ItemCam.views(_item_box, client.camera.fov, _item_box.position.y if is_nan(ground) else ground, size.x / maxf(size.y, 1.0), _blade_dir(_item_node, _item_box), _face_normal(_item_node))
	_item_views = views
	_subject = centre
	_subject_set = true
	_item_built = true
	client.flying = true
	client.body.collision_mask = 0       # nothing may push the camera body away from the exact pose (every pose miss so far was on the long-item side views)
	client.body.collision_layer = 0
	print("shot runner: item %s at %s, box %s, %d views" % [give_item, str(centre), str(_item_box.size), views.size()])


# The item may still have been settling when its box was first measured (it tumbles or snaps to the ground): each view measures the box again just before it is
# set up and aims at where the item really is now.
func _remake_item_view(view: Dictionary) -> Dictionary:
	_item_box = _node_aabb(_item_node)
	var centre: Vector3 = _item_box.get_center()
	var ground: float = _ground(centre.x, centre.z)
	var size: Vector2 = get_viewport().get_visible_rect().size
	var fresh: Array = ItemCam.views(_item_box, client.camera.fov, _item_box.position.y if is_nan(ground) else ground, size.x / maxf(size.y, 1.0), _blade_dir(_item_node, _item_box), _face_normal(_item_node))

	for v in fresh:
		if v["name"] == view["name"]:
			views[_view_i] = v
			return v

	return view


func _face_normal(node: Node) -> Vector3:
	return ItemCam.face_normal(_world_faces(node))


# The direction from the middle of a long tool to its heavy end (item_cam.heavy_end) from the world-space triangles of its drawn meshes.
func _blade_dir(node: Node, box: AABB) -> Vector2:
	return ItemCam.heavy_end(_world_faces(node), box)


# The triangles of every visible mesh under `node`, in world space.
func _world_faces(node: Node) -> PackedVector3Array:
	var faces: PackedVector3Array = PackedVector3Array()
	var stack: Array = [node]

	while not stack.is_empty():
		var n: Node = stack.pop_back()

		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null and (n as MeshInstance3D).is_visible_in_tree():
			var xf: Transform3D = (n as MeshInstance3D).global_transform

			for v in (n as MeshInstance3D).mesh.get_faces():
				faces.append(xf * v)

		stack.append_array(n.get_children())

	return faces


# Every other loose thing on the ground (leftovers of earlier runs, the showroom rows) is hidden, so the picture holds the one item.
func _hide_other_items() -> void:
	for id in client.items._world:
		var node: Variant = client.items._world[id].get("node")

		if node is Node3D and node != _item_node:
			(node as Node3D).visible = false


func _node_aabb(node: Node) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	var stack: Array = [node]

	while not stack.is_empty():
		var n: Node = stack.pop_back()

		if n is MeshInstance3D and (n as MeshInstance3D).is_visible_in_tree():
			var part: AABB = (n as MeshInstance3D).global_transform * (n as MeshInstance3D).get_aabb()
			box = part if first else box.merge(part)
			first = false

		stack.append_array(n.get_children())

	return box


# The pose the camera really has against the one asked for, and how much of the frame the item fills (a third at least). A miss marks the run failed.
func _check_item_view(view: Dictionary) -> void:
	var cam: Camera3D = client.camera
	var forward: Vector3 = -cam.global_transform.basis.z
	var want_pos: Vector3 = view["cam"]
	var pos_err: float = cam.global_position.distance_to(want_pos)
	var yaw_err: float = absf(wrapf(rad_to_deg(atan2(-forward.x, -forward.z)) - float(view["yaw"]), -180.0, 180.0)) if absf(float(view["pitch"])) < 80.0 else 0.0
	var pitch_err: float = absf(rad_to_deg(asin(clampf(forward.y, -1.0, 1.0))) - float(view["pitch"]))
	var size: Vector2 = get_viewport().get_visible_rect().size
	if _item_node != null and is_instance_valid(_item_node):
		_item_box = _node_aabb(_item_node)      # where the item is now, not where it was when the view was set up

	_item_checked += 1
	var stats: Dictionary = ItemCam.frame_stats(_item_box, cam.global_position, forward, cam.global_transform.basis.y, cam.fov, size.x / maxf(size.y, 1.0))
	var fill: float = stats["fill"]
	var off: float = stats["off"]
	var inside: bool = stats["inside"]
	var ok: bool = pos_err <= 0.1 and yaw_err <= 2.0 and pitch_err <= 2.0 and fill >= 0.32 and off <= 0.1 and inside

	if not ok:
		_item_failed = true

	if pos_err > 0.1:
		print("shot runner: item view %s pose: asked camera %s, camera is at %s, body at %s, ground there %s" % [view["name"], str(want_pos), str(cam.global_position), str(client.body.global_position), str(_ground(cam.global_position.x, cam.global_position.z))])

	print("shot runner: item view %s %s: pose off by %.2f m, yaw %.1f, pitch %.1f degrees; item fills %.0f %% of the frame, centre %.0f %% off, %s" % [view["name"], "ok" if ok else "FAILED", pos_err, yaw_err, pitch_err, fill * 100.0, off * 100.0, "all inside the frame" if inside else "PART OUTSIDE THE FRAME"])


# One view per call: set the camera, let it settle 2 s, save the frame, go on to the next; the normal picture follows the last view.
func _run_view(now: int) -> void:
	var view: Dictionary = views[_view_i]

	if _view_msec == 0 and item_mode and _item_node != null and is_instance_valid(_item_node):
		view = _remake_item_view(view)

	if _view_msec == 0 and item_mode:
		_hide_other_items()

	if _view_msec == 0:
		if not _subject_set and skill_set.begins_with("tracking") and client.trail_signs != null and client.trail_signs.last_spot != Vector3.INF:
			_subject = client.trail_signs.last_spot   # --skill tracking:N: the views look at the sign the player spotted (its glow kept lit)
			_subject_set = true
			print("shot runner: views aimed at the spotted sign at %s" % str(_subject))

		if not _subject_set and skill_set.begins_with("tracking"):
			print("shot runner: WARNING no sign spotted yet (none within spot_m of the player, or the settle was short): the views look 4 m north as usual")

		if not _subject_set:
			var p: Vector3 = client.body.global_position
			_subject = Vector3(p.x, _ground(p.x, p.z - 4.0), p.z - 4.0)
			_subject_set = true

		var cam_x: float = float(view["cam_x"]) if view.has("cam_x") else _subject.x
		var cam_z: float = float(view["cam_z"]) if view.has("cam_z") else _subject.z + float(view["dist"])
		var ground: float = _ground(cam_x, cam_z)
		client.body.rotation.y = deg_to_rad(float(view.get("yaw", 0.0)))
		var body_y: float = (_subject.y if is_nan(ground) else ground) + float(view["above"]) - client.camera.position.y

		if view.has("cam"):
			body_y = (view["cam"] as Vector3).y - client.camera.position.y      # an item view has an exact camera: the ground under the camera (a slope, a bank) must not move it (hoes: pose off by 1.00 m)

		client.body.global_position = Vector3(cam_x, body_y, cam_z)

		if bool(view.get("first", false)):
			_hold_first_person()   # a view from inside a mine section: the eye itself, no body or camera behind it in the rock

		if bool(view.get("vein_check", false)):
			_vein_check(true)

		if view.has("fx"):
			_fx_set(view["fx"])

		client.pitch = deg_to_rad(float(view["pitch"]))
		client.camera.rotation.x = client.pitch
		_view_msec = now
		return

	if now - _view_msec < 2000:
		return

	# An item that moved or settled since the camera was set (Mike's runs: the top view off by 50 to 71 %, different each run) is aimed at again from where it is now:
	# up to 4 more tries, each logged with the box, before the picture is taken and judged.
	if item_mode and _item_node != null and is_instance_valid(_item_node) and _item_tries < 4:
		_item_box = _node_aabb(_item_node)
		var cam_now: Camera3D = client.camera
		var size_now: Vector2 = get_viewport().get_visible_rect().size
		var live: Dictionary = ItemCam.frame_stats(_item_box, cam_now.global_position, -cam_now.global_transform.basis.z, cam_now.global_transform.basis.y, cam_now.fov, size_now.x / maxf(size_now.y, 1.0))

		var pose_miss: bool = cam_now.global_position.distance_to(view["cam"]) > 0.1

		if float(live["off"]) > 0.04 or not bool(live["inside"]) or float(live["extent"]) > 0.95 or pose_miss:
			_item_tries += 1
			print("shot runner: item view %s try %d: box at %s size %s is %.0f %% off centre%s, aiming again" % [view["name"], _item_tries, str(_item_box.get_center()), str(_item_box.size), float(live["off"]) * 100.0, "" if bool(live["inside"]) else ", part outside"])
			_view_msec = 0
			return

	var image: Image = get_viewport().get_texture().get_image()
	var path: String = "%s/%s_%s.png" % [dir, shots[_index]["name"], view["name"]]
	image.save_png(path)

	if bool(view.get("vein_check", false)):
		var magenta: int = _magenta_pixels(image)
		_vein_check(false)
		print("shot runner: vein check %s: %d magenta pixels of %d sampled (the ore colour %s the drawn ground)" % ["PASS" if magenta >= 50 else "FAIL", magenta, ((image.get_width() + 3) >> 2) * ((image.get_height() + 3) >> 2), "reaches" if magenta >= 50 else "does NOT reach"])

	if view.has("fx"):
		_fx_judge(view, image)

	if not flora_names.is_empty():
		_print_flora_row()   # the drawn pieces and vertex counts at this distance (near, mid, far models)

	if not _showroom_tags.is_empty():
		print("shot runner: tag overlap view %s %s" % [view["name"], _tag_overlaps()])

	if item_mode or piece_views:
		_check_item_view(view)

	print("shot runner: view %s saved %s build %d dist %.1f pitch %.0f above %.2f camera %s subject %s" % [view["name"], path, client.BUILD, float(view["dist"]), float(view["pitch"]), float(view["above"]), str(client.camera.global_position), str(_subject)])
	_view_i += 1
	_view_msec = 0
	_item_tries = 0


# Look rig diagnostics for --shot-flora: what the flora view holds for the row's chunk (level bits, drawn pieces and instances), per chunk.
func _print_flora_row() -> void:
	var p: Vector3 = _subject if _subject_set else client.body.global_position - Vector3(0.0, 0.0, 2.4)   # the row's own spot: the camera of a --views picture may stand far off
	var here: Vector2i = Vector2i(int(floor(p.x / client.flora.chunk_m)), int(floor(p.z / client.flora.chunk_m)))
	var entry: Dictionary = client.flora._chunks.get(here, {})

	if entry.is_empty():
		print("shot runner: flora row: chunk %s is not held" % str(here))
		return

	var node: Node3D = entry.get("node")
	var pieces: int = 0
	var instances: int = 0

	if node != null:
		for child in node.get_children():
			if child is MultiMeshInstance3D:
				pieces += 1
				var mmi: MultiMeshInstance3D = child as MultiMeshInstance3D
				instances += mmi.multimesh.instance_count
				var mesh: Mesh = mmi.multimesh.mesh
				var verts: int = 0

				for surface in range(mesh.get_surface_count()):
					verts += (mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()

				var first: Transform3D = mmi.multimesh.get_instance_transform(0)
				var cam: Vector3 = client.camera.global_position
				print("shot runner: flora piece: %s tier %s kind %s verts %d aabb %s instance0 at %s scale %s camera %s in tree %s range_end %.0f" % [str(mmi.get_meta("species", "")), str(mmi.get_meta("tier", -1)), str(mmi.get_meta("kind", -1)), verts, str(mesh.get_aabb()), str(first.origin), str(first.basis.get_scale()), str(cam), str(mmi.is_visible_in_tree()), mmi.visibility_range_end])

	print("shot runner: flora row: chunk %s items %d level %d ground %s visible %s pieces %d instances %d setup_done %s" % [str(here), (entry["items"]["ids"] as PackedInt32Array).size(), int(entry["level"]), str(entry.get("ground")), ("no node" if node == null else str(node.visible)), pieces, instances, str(client.flora._setup_done)])


# First person for a first-person shot: the client draws the body whenever its drawn camera stands more than half a metre behind the eye
# (terrain_client.gd _update_view: third person, or the K photo camera), so both are switched off and the drawn camera is put back on the eye.
func _hold_first_person() -> void:
	if client.third_person:
		client.third_person = false

	if client.photo != null and client.photo.active:
		client.photo.active = false

	client._view_now = 0.0

	if client.view_cam != null and not client.view_cam.top_level:
		client.view_cam.position = Vector3.ZERO

	if client._avatar != null:
		client._avatar.visible = false


# Where the picture was really taken from: the drawn camera (view_cam), its distance from the eye, and whether the body was drawn. A first-person shot
# whose drawn camera is off the eye, or whose body is visible, says so; a drawn camera inside solid ground says so too (the body can stand in open air
# while a third-person camera behind it is in the rock).
func _print_view() -> void:
	if client.view_cam == null or client.camera == null:
		return

	var eye: Vector3 = client.camera.global_position
	var drawn: Vector3 = client.view_cam.global_position
	var body_drawn: bool = client._avatar != null and client._avatar.visible
	var first: bool = _index >= 0 and _index < shots.size() and float(shots[_index]["walk"]) < 0.0
	print("shot runner: view: drawn camera at %s, %.2f m from the eye, third person %s, photo %s, body drawn %s" % [str(drawn), eye.distance_to(drawn), str(client.third_person), str(client.photo != null and client.photo.active), str(body_drawn)])

	if first and (eye.distance_to(drawn) > 0.05 or body_drawn):
		print("shot runner: WARNING first-person shot drawn from %.2f m off the eye%s" % [eye.distance_to(drawn), ", the body is in the picture" if body_drawn else ""])

	if drawn.distance_to(eye) > 0.05 and _solid_at(drawn):
		print("shot runner: WARNING the drawn camera is inside solid ground at %s" % str(drawn))

	# The cave measure the light reads (weather_look under_rock), on every picture: Dino's cave logs (8 Nov 2026) had no line saying it.
	if client.sound != null and client.sound.cave != null:
		var cave = client.sound.cave
		print("shot runner: cave: enclosure %.2f, rock %.2f, rays while flying %s, shot walk %s" % [cave.enclosure, cave.rock_enclosure, str(cave.measure_flying), str(shots[_index]["walk"]) if _index >= 0 and _index < shots.size() else "-"])


# A walking body from the side: the drawn camera 2.8 m to the body's left, level with its chest.
func _side_view(walk: float) -> void:
	client.debug_pace = walk
	client.debug_clip = clip_name

	# The rig's body flies (no floor), so the client's own pick was the air clip: legs mid-stride, "running on the spot" (Dave 17 Nov 2026). A body shot plays the
	# clip a body on the ground would at that pace: standing still (walk 0) the idle, else the gait; a torch in the left hand keeps its carry pose.
	if walk >= 0.0 and clip_name == "" and client._avatar != null and (client.items == null or client.items.riding_id == 0):   # a rider keeps the saddle clip (--shot-ride)
		var carrying: bool = client.items != null and client.items.shoulder_id != ""
		var clip: String = AvatarDriver.choose_clip(stance_index if stance_index >= 0 else StanceScript.STAND, walk, str(client._avatar.call("current")), carrying)
		var player: AnimationPlayer = client._avatar.get("animation_player") as AnimationPlayer

		if bool(client._avatar.get_meta("torch_left", false)) and player != null and player.has_animation(clip + "_torch"):
			clip += "_torch"

		client.debug_clip = clip

	if walk < 0.0 or client._avatar == null or client.view_cam == null:
		return

	client.third_person = true

	# The body flies at the shot's height over the voxel raycast's whole-number cell, so a body shot could stand up to a metre off the ground (PC 5 Nov: feet 0.37 m
	# under it, the sit cut off at the chest). Once landed, the flying body is set on the collision floor under it, feet on the ground as when walking.
	if _landed and _placed and not client.shot_run:   # a --shot-run leaves the body to the client's own walking
		var from: Vector3 = client.body.global_position + Vector3(0.0, 3.0, 0.0)
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from - Vector3(0.0, 8.0, 0.0))
		query.exclude = [client.body.get_rid()]
		var hit: Dictionary = client.body.get_world_3d().direct_space_state.intersect_ray(query)

		if not hit.is_empty():
			var stand_y: float = float((hit["position"] as Vector3).y) + BODY_HALF_HEIGHT
			client.body.global_position.y = stand_y
			_want_y = stand_y

	var origin: Vector3 = client._avatar.global_position + Vector3(0.0, 0.95, 0.0)
	var side: Vector3 = client.body.global_transform.basis * Vector3(-sin(deg_to_rad(side_deg)), 0.0, -cos(deg_to_rad(side_deg)))   # 90: the body's left (-x)
	var aim: Vector3 = origin

	if side_dist < 2.0 and client.held != null and client.held._model != null:
		aim = client.held._model.global_position

	client.view_cam.global_position = aim + side * side_dist + Vector3(0.0, 0.1, 0.0)
	client.view_cam.look_at(aim, Vector3.UP)


# What the frame draws, in the same units as the probe table (primitives include the shadow passes). With
# --shot-cost the runner also reads it with the sun's shadows off, the flora hidden, and both.
func _info(label: String) -> void:
	for i in range(3):
		await get_tree().process_frame

	var prims: int = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	var calls: int = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var objects: int = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
	print("shot runner: cost %s: %d k primitives, %d draw calls, %d objects" % [label, prims / 1000, calls, objects])


func _cost_then_next(now: int) -> void:
	_busy = true
	await _info("normal")

	if costs:
		_tally(client.flora, client.camera.global_position)
		client._sun.shadow_enabled = false
		await _info("sun shadows off")
		client._sun.shadow_enabled = true
		client.flora.visible = false
		await _info("flora hidden")
		client.flora.visible = true

	_busy = false
	_next(Time.get_ticks_msec())


# Instances in range by triangles per instance and shadow casting (sorted by chunk-centre distance, so approximate).
func _tally(root: Node, eye: Vector3) -> void:
	var buckets: Dictionary = {}
	var top: Array = []
	var stack: Array = [root]

	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children())

		if not (node is MultiMeshInstance3D) or not (node as Node3D).is_visible_in_tree():
			continue

		var mmi: MultiMeshInstance3D = node
		var mm: MultiMesh = mmi.multimesh

		if mm == null or mm.mesh == null or mmi.visibility_range_end <= 0.0 and false:
			continue

		var d: float = eye.distance_to(mmi.global_position + mmi.get_aabb().get_center())

		if mmi.visibility_range_end > 0.0 and d > mmi.visibility_range_end:
			continue

		var tris: int = 0

		for surface in range(mm.mesh.get_surface_count()):
			var arrays: Array = mm.mesh.surface_get_arrays(surface)
			var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			tris += index.size() / 3 if index.size() > 0 else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3

		var cls: String = ("tris/instance %5d+" % (1000 if tris >= 1000 else (200 if tris >= 200 else (30 if tris >= 30 else 0)))) + (" casts" if mmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF else " no-shadow") + (" kind%d" % int(mmi.get_meta("kind", -1)))
		buckets[cls] = buckets.get(cls, 0) + tris * mm.instance_count
		top.append([tris * mm.instance_count, "%s x%d at %d m, %d tris each, range %d, %s" % [mmi.get_parent().name, mm.instance_count, int(d), tris, int(mmi.visibility_range_end), "casts" if mmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF else "no-shadow"]])

	var keys: Array = buckets.keys()
	keys.sort()

	top.sort_custom(func(a, b): return a[0] > b[0])

	for n in range(mini(top.size(), 14)):
		print("shot runner: biggest %d k: %s" % [int(top[n][0]) / 1000, top[n][1]])

	for key in keys:
		print("shot runner: tally %s: %d k triangles in range (before shadow passes)" % [key, int(buckets[key]) / 1000])


# The ground height under x, z from the voxel data (no collision needed), NAN while it is not loaded.
# Where a building piece stands: the physics ground the game's own placement ghost uses, the voxel raycast only when no collider is built there yet.
func _piece_ground(x: float, z: float) -> float:
	var from_y: float = client.body.global_position.y
	return ItemCam.pick_ground(float(client._ground_below(Vector3(x, from_y, z))), _ground(x, z))


# --shot-stance: where the drawn body is against the collision ground under it (the sit read as sunk into the ground on 5 Nov; the pose puts the hips 0.14 m above the body's feet level).
func _print_body_height() -> void:
	if stance_index < 0 or client._avatar == null:
		return

	var avatar: Node3D = client._avatar
	var foot_y: float = avatar.global_position.y
	# The voxel raycast gives the hit voxel's whole-number cell, not the surface; the physics ray gives the collision floor exactly (the body excluded).
	var ground: float = NAN
	var from: Vector3 = avatar.global_position + Vector3(0.0, 3.0, 0.0)
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from - Vector3(0.0, 8.0, 0.0))
	query.exclude = [client.body.get_rid()]
	var hit: Dictionary = client.body.get_world_3d().direct_space_state.intersect_ray(query)

	if not hit.is_empty():
		ground = float((hit["position"] as Vector3).y)

	var hips_y: float = NAN
	var skeleton: Skeleton3D = avatar.get("skeleton") as Skeleton3D

	if skeleton != null and skeleton.find_bone("mixamorig_Hips") >= 0:
		hips_y = (skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("mixamorig_Hips"))).origin.y

	print("shot runner: body height: stance %d clip %s, feet level %.2f, collision ground %.2f (feet %+.2f m), hips %.2f (%+.2f m above the ground), body origin %.2f, on floor %s" % [stance_index, avatar.call("current"), foot_y, ground, foot_y - ground, hips_y, hips_y - ground, client.body.global_position.y, str(client.body.is_on_floor())])


# The ground under the player has collision: the client's own flag while walking, a direct ray while flying (the client stops updating the flag then).
func _on_ground() -> bool:
	return _collision_below(client.body.global_position) if client.flying else not client.waiting_for_ground


# Collision anywhere under p (the same ray as the client's own ground check, without its rescue lift).
func _collision_below(p: Vector3) -> bool:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(p + Vector3(0.0, 1.0, 0.0), p + Vector3(0.0, -3000.0, 0.0))
	query.exclude = [client.body.get_rid()]
	return not client.body.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


# --shot-ready=held: the item is in the hand, drawn (a holdable item mounts a model within a frame or two of being selected).
func _held_ready() -> bool:
	if client.held != null and client.held.off_holding and client.held._off_model != null and client.held._off_model.visible:
		return give_item == "" or _selected   # a lantern or torch goes in the left hand: no right-hand model (Lane A on #2756)

	if client.held == null or client.held._model == null or not client.held._mounted:
		return false

	return give_item == "" or _selected


# --shot-ready=held: the settle is over once the shot has stood a moment, the voxel engine has had no streaming, generation or meshing work for half
# a second (the near ground is drawn at its finest) and the item is in the hand.
func _settled(now: int) -> bool:
	var tasks: Dictionary = VoxelEngine.get_stats().get("tasks", {})
	var busy: int = int(tasks.get("streaming", 0)) + int(tasks.get("generation", 0)) + int(tasks.get("meshing", 0)) + int(tasks.get("main_thread", 0))

	if busy > 0:
		_idle_since_msec = 0
	elif _idle_since_msec == 0:
		_idle_since_msec = now

	return now - _moved_msec >= READY_STAND_MS and _idle_since_msec > 0 and now - _idle_since_msec >= READY_IDLE_MS and _held_ready()


const READY_STAND_MS := 1500
const READY_IDLE_MS := 500


# --shot-ghost: an iron hammer in hand (given when --shot-plan did not give one) and blueprint `ghost_bp` picked, so the placing ghost shows. True once set.
func _pick_ghost(now: int) -> bool:
	if client.items.inventory == null or client.held == null or now - client.connected_msec < 8000:
		return false

	var hammer: int = client.items.table.number_of("iron_hammer")
	var key: int = client.items.inventory.numbers.find(hammer)

	if key < 0:
		if _ghost_give_msec == 0:
			client.items.net.inventory_action.rpc_id(1, Net.ACT_ADMIN_GIVE, hammer, 0, 1, Vector3.ZERO)
			_ghost_give_msec = now

		return false

	if key > 9:
		if not _ghost_moved:
			client.items.move_slot(key, 0)   # in the backpack: to key 1, once (a swap each frame could put it back)
			_ghost_moved = true

		return false

	var rows: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json")) as Dictionary)["blueprints"]

	if not rows.has(ghost_bp):
		print("shot runner: ghost FAIL no blueprint %s" % ghost_bp)
		_ghost_set = true
		return true

	client.held.select(key)

	if client.held._build_tool() == "":
		return false   # the hammer is not in the hand yet: pick next frame

	# Set the list's tool first: held_item._sync_build_tool clears the pick when the tool in hand differs from blueprints.tool, so a pick made
	# before that sync was wiped the next frame and no ghost showed (Lane A 5ef2807b: "picked" printed, no "ghost ... turned" line).
	client.held.blueprints.tool = client.held._build_tool()
	client.held.blueprints.mode = "place"
	client.held.blueprints.plan_picked = -1
	client.held.blueprints.picked = int(rows[ghost_bp]["number"])

	if _ghost_pick_msec == 0:
		_ghost_pick_msec = now
		print("shot runner: ghost %s picked (blueprint %d), hammer on key %d" % [ghost_bp, int(rows[ghost_bp]["number"]), key + 1])

	if client.held._blueprint != null and client.held._blueprint.visible:
		_ghost_set = true   # the ghost shows: the shots may start
		return true

	if now - _ghost_pick_msec > 10000:
		print("shot runner: ghost FAIL %s picked but no ghost shows after 10 s" % ghost_bp)
		_ghost_set = true
		return true

	return false


var _ghost_give_msec: int = 0
var _ghost_moved: bool = false
var _ghost_pick_msec: int = 0   # when the pick was first made (the ghost may take a few frames to show)


# from_y: where the ray starts going down (the sky by default; the ground guard starts just above the camera, so in a cave it finds the floor).
# --shot-plan: a hammer, then the saved plan's pieces sent as held_item._plan_step sends them (ACT_PLACE_BLUEPRINT + PLAN_PLACE_FLAG), all at once
# (the line is reliable and in order, so the server takes them one after another as it would 0.15 s apart). The anchor stands on the ground at plan_at.
func _place_plan(now: int) -> void:
	if client.items.inventory == null or now - client.connected_msec < 8000:
		return

	if _plan_state == 0:
		client.items.net.inventory_action.rpc_id(1, Net.ACT_ADMIN_GIVE, client.items.table.number_of("iron_hammer"), 0, 1, Vector3.ZERO)
		_plan_state = 1
		_plan_msec = now
		return

	if _plan_state == 2:
		if now - _plan_msec >= PLAN_MOVE_WAIT_MS:
			_send_plan(_plan_pending)

		return

	if _plan_state == 3:
		_send_plan_rest(now)
		return

	if plan_rel and not shots.is_empty():
		plan_at += Vector2(float((shots[0]["pos"] as Vector3).x), float((shots[0]["pos"] as Vector3).z))
		plan_rel = false

	var ground: float = _ground(plan_at.x, plan_at.y)

	if now - _plan_msec < 3000 or is_nan(ground):
		return

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(plan_file))
	var plan: Dictionary = {}

	if typeof(parsed) == TYPE_DICTIONARY and (parsed as Dictionary).has("pieces"):
		plan = parsed   # a file of one plan ({"name", "pieces"}): --shot-plan names nothing then

	for p in (parsed as Dictionary).get("plans", []) if typeof(parsed) == TYPE_DICTIONARY else []:
		if str(p.get("name", "")) == plan_name:
			plan = p

	_plan_state = 4
	_plan_msec = now

	if plan.is_empty():
		print("shot runner: plan FAIL no plan named %s in %s" % [plan_name, plan_file])
		return

	var PlansScript = load("res://src/client/building_plans.gd")
	var moved: Vector2 = Vector2.ZERO

	if plan_clear:
		moved = _clear_plan_spot(PlansScript.placements(plan, Vector3(plan_at.x, ground, plan_at.y), plan_yaw))

		if moved != Vector2.ZERO:   # the plan and the camera move together, so every view keeps its framing
			plan_at += moved
			ground = _ground(plan_at.x, plan_at.y)
			client.body.global_position += Vector3(moved.x, 0.0, moved.y)

			for shot in shots:
				shot["pos"] = (shot["pos"] as Vector3) + Vector3(moved.x, 0.0, moved.y)

	var pieces: Array = PlansScript.placements(plan, Vector3(plan_at.x, ground, plan_at.y), plan_yaw)
	print("shot runner: plan %s: anchor at %s, turned %.0f" % [plan_name, str(Vector3(plan_at.x, ground, plan_at.y)), plan_yaw])

	if moved != Vector2.ZERO:   # the body moved with the plan: wait for the server to have it there
		_plan_pending = pieces
		_plan_state = 2
		return

	_send_plan(pieces)


# The plan's pieces sent as held_item._plan_step sends them. The anchor goes first (state 3); the rest follow once its site stands (_send_plan_rest).
func _send_plan(pieces: Array) -> void:
	_plan_state = 3
	_plan_msec = Time.get_ticks_msec()
	_plan_sent = pieces
	client.items.net.notice_received.connect(func(text: String) -> void:
		_plan_notices[text] = int(_plan_notices.get(text, 0)) + 1
		if not text.begins_with("Blueprint down"):   # the server's word for a placed site is no refusal
			_plan_refusals.append(text))
	_send_plan_piece(pieces[0])


# The anchor's site stands (or PLAN_ANCHOR_WAIT_MS passed): every other piece is moved up or down by the anchor's site's height less the height
# sent, then all are sent at once (state 4). The game's ghost sends the anchor already snapped, so there the two agree; here the anchor's height is
# the ground at its middle, which a foundation on a slope does not stand at (Lane A 19 Dec 2026: 0.35 m low, so loft walls took the wall top or the
# ceiling top by turns, the roof rings differed 0.12 m and a ridge corner fell to the loft floor).
const PLAN_ANCHOR_WAIT_MS := 5000


func _send_plan_rest(now: int) -> void:
	var anchor: Vector3 = _plan_sent[0]["pos"]
	var site_y: float = NAN

	for wid in client.items._world:
		var row: Dictionary = client.items._world[wid]

		if row.get("site") != null and Vector2((row["pos"] as Vector3).x - anchor.x, (row["pos"] as Vector3).z - anchor.z).length() < 0.7:
			site_y = (row["pos"] as Vector3).y

	if is_nan(site_y) and now - _plan_msec < PLAN_ANCHOR_WAIT_MS:
		return

	var dy: float = 0.0 if is_nan(site_y) else site_y - anchor.y
	_plan_state = 4
	_plan_msec = now

	for index in range(1, _plan_sent.size()):
		_plan_sent[index]["pos"] = (_plan_sent[index]["pos"] as Vector3) + Vector3(0.0, dy, 0.0)
		_send_plan_piece(_plan_sent[index])

	_plan_sent[0]["pos"] = anchor + Vector3(0.0, dy, 0.0)
	print("shot runner: plan %s: %d pieces sent, %.2f m %s the anchor's site%s" % [plan_name, _plan_sent.size(), absf(dy), "up to" if dy >= 0.0 else "down to", " (no site: none moved)" if is_nan(site_y) else ""])


func _send_plan_piece(piece: Dictionary) -> void:
	var Rules = load("res://src/shared/placement_rules.gd")

	if piece.has("yaw_f"):   # a pipe run or a tap, as held_item._plan_step sends it (Net.ACT_PLAN_PIPE)
		var code: int = int(round(float(piece["len"]) * 1000.0)) + 100000 * int(round((float(piece["pitch"]) + 90.0) * 100.0))
		client.items.net.inventory_action.rpc_id(1, Net.ACT_PLAN_PIPE, int(piece["bp"]), code, int(round(float(piece["yaw_f"]) * 100.0)) % 36000, piece["pos"])
		return

	client.items.net.inventory_action.rpc_id(1, Net.ACT_PLACE_BLUEPRINT, int(piece["bp"]), int(piece.get("lift", 0)) + Rules.PLAN_PLACE_FLAG, int(piece["yaw"]), piece["pos"])


# --shot-plan-clear: the plan's footprint (its pieces' spread, 7.5 m more each side) is tried where it was asked, then on rings 6 m apart out to
# 60 m: the first spot whose box from 1.5 m to 12 m above the ground meets no tree trunk or other solid (the ground itself left out) and whose
# ground varies under 1 m across it (a 5 x 5 grid of points). Gives the move in metres (x, z); zero when the asked spot is clear or none is.
const PLAN_CLEAR_RING_M := 6.0
const PLAN_CLEAR_MAX_M := 60.0
const PLAN_CLEAR_RISE_M := 1.0
const PLAN_CLEAR_GRID := 5


func _clear_plan_spot(pieces: Array) -> Vector2:
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)

	for piece in pieces:
		var at: Vector3 = piece["pos"]
		low = Vector2(minf(low.x, at.x), minf(low.y, at.z))
		high = Vector2(maxf(high.x, at.x), maxf(high.y, at.z))

	var middle: Vector2 = (low + high) * 0.5
	var half: Vector2 = (high - low) * 0.5 + Vector2(7.5, 7.5)
	var space: PhysicsDirectSpaceState3D = client.body.get_world_3d().direct_space_state
	var box := BoxShape3D.new()
	box.size = Vector3(half.x * 2.0, 10.5, half.y * 2.0)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.exclude = [client.body.get_rid()]
	var ring: float = 0.0

	while ring <= PLAN_CLEAR_MAX_M:
		var steps: int = 1 if ring == 0.0 else int(ceil(TAU * ring / PLAN_CLEAR_RING_M))

		for step in steps:
			var turn: float = TAU * float(step) / float(steps)
			var move := Vector2(sin(turn), cos(turn)) * ring
			var at: Vector2 = middle + move
			var heights: Array = []

			for gx in PLAN_CLEAR_GRID:   # a 5 x 5 grid: 5 points missed a falling back corner (Lane A 19 Dec 2026, barn foundation refused)
				for gz in PLAN_CLEAR_GRID:
					var u: float = -1.0 + 2.0 * float(gx) / float(PLAN_CLEAR_GRID - 1)
					var v: float = -1.0 + 2.0 * float(gz) / float(PLAN_CLEAR_GRID - 1)
					heights.append(_ground(at.x + u * half.x, at.y + v * half.y))

			if heights.any(func(h): return is_nan(h)) or heights.max() - heights.min() > PLAN_CLEAR_RISE_M:
				continue

			query.transform = Transform3D(Basis.IDENTITY, Vector3(at.x, float(heights.max()) + 1.5 + 5.25, at.y))
			var hits: Array = space.intersect_shape(query, 8)

			if hits.is_empty():
				if ring > 0.0:
					print("shot runner: plan moved %.0f m to a clear, flat spot (anchor %.1f,%.1f)" % [ring, plan_at.x + move.x, plan_at.y + move.y])

				return move

		ring += PLAN_CLEAR_RING_M

	print("shot runner: plan WARN no clear, flat spot within %.0f m; placed where asked" % PLAN_CLEAR_MAX_M)
	return Vector2.ZERO


# Before the shots: one line with how many of the plan's pieces stand as sites (a site within 0.7 m of where the piece was sent; the server
# re-snaps each), one line per piece with none (its index in the plan, blueprint number, spot), and one line per server notice with its count.
# Whether the server has stopped answering the plan: no new site and no new refusal for PLAN_QUIET_MSEC (counted every half second).
func _plan_quiet(now: int) -> bool:
	if now - _plan_quiet_msec < 500 and _plan_seen >= 0:
		return false

	var seen: int = 0
	var sites: int = 0

	for text in _plan_notices:   # every notice (refusals; plan pieces say no "Blueprint down" since QA #243, so new sites count below). The first sites can reach the client more than 12 s after the pieces go (Lane A 19 Dec 2026)
		seen += int(_plan_notices[text])

	for wid in client.items._world:
		if client.items._world[wid].get("site") != null:
			seen += 1
			sites += 1

	if seen != _plan_seen:
		_plan_seen = seen
		_plan_quiet_msec = now
		return false

	return now - _plan_quiet_msec >= PLAN_QUIET_MSEC and now - _plan_msec >= (PLAN_QUIET_MSEC if sites > 1 else 3 * PLAN_QUIET_MSEC)   # only the anchor site seen yet: wait longer for late sites


func _report_plan() -> void:
	_plan_reported = true
	var sites: Array = []

	for wid in client.items._world:
		if client.items._world[wid].get("site") != null:
			sites.append(client.items._world[wid]["pos"])

	var missing: Array = []

	for index in _plan_sent.size():   # one site to one piece: a door and its doorway, a window and its glass, stand at one spot (Lane A 19 Dec 2026: 167 counted for 164 placed)
		var at: Vector3 = _plan_sent[index]["pos"]
		var nearest: int = -1

		for n in sites.size():
			if (sites[n] as Vector3).distance_to(at) < 0.7 and (nearest < 0 or (sites[n] as Vector3).distance_to(at) < (sites[nearest] as Vector3).distance_to(at)):
				nearest = n

		if nearest < 0:
			missing.append(index)
		else:
			sites.remove_at(nearest)

	print("shot runner: plan placed %d of %d pieces as sites" % [_plan_sent.size() - missing.size(), _plan_sent.size()])

	var paired: bool = missing.size() == _plan_refusals.size()   # one refusal to each missing piece, both in send order: then each refusal names its piece

	for k in missing.size():
		var index: int = int(missing[k])
		print("shot runner: plan MISSING piece %d bp %d at %s yaw %d%s" % [index, int(_plan_sent[index]["bp"]), str(_plan_sent[index]["pos"]), int(_plan_sent[index]["yaw"]), (": " + str(_plan_refusals[k])) if paired else ""])

	if not paired:
		print("shot runner: plan %d refusals for %d missing pieces: not paired by number" % [_plan_refusals.size(), missing.size()])

	for text in _plan_notices:
		print("shot runner: plan notice x%d: %s" % [int(_plan_notices[text]), text])


func _ground(x: float, z: float, from_y: float = 1500.0) -> float:
	var tool = client.terrain.get_voxel_tool()
	tool.channel = VoxelBuffer.CHANNEL_SDF
	var hit = tool.raycast(Vector3(x, from_y, z), Vector3.DOWN, from_y + 500.0)
	# The hit's position is the whole voxel cell (up to 1 m under the drawn ground: at the spawn, ground 6.74, it read 6, so a flower row and a camera
	# 0.6 m "above" it stood under the ground); its distance along the ray is the smooth surface.
	return from_y - float(hit.distance) if hit != null else NAN


const GUARD_ABOVE_M := 1.0
const START_ABOVE_M := 1.0      # a shot starts this high over the ground at its spot while the ground there loads (Dave 20 Nov 2026)
const SURFACE_ASK_MS := 2000    # the ground height is asked of the server again this often until it answers
const SURFACE_GIVE_UP_MS := 300000  # no server answer this long: FAILED line, then the client's own reading (or the height as absolute)
const RECHECK_M := 1.0   # a shot's ground reading that moves more than this after the settle places the shot again
const RECHECK_SURFACE_M := 2.5   # the same against the server's exact height: the voxel reading is a whole cell at floor(x,z), so on a slope it is off by over 1 m without any change
const RECHECK_MAX := 4   # at most this many re-placements per shot: the reading can step down more than once as finer blocks load (383, 343, 335)


# True when the voxel at p is solid (SDF below zero): the camera is inside the ground.
func _solid_at(p: Vector3) -> bool:
	var tool = client.terrain.get_voxel_tool()
	tool.channel = VoxelBuffer.CHANNEL_SDF
	return float(tool.get_voxel_f(Vector3i(floori(p.x), floori(p.y), floori(p.z)))) < 0.0


# --shot-frametime: once the first shot has landed at its height (where a player stands, not while the ground loads under a start in the air), set the
# quality, then collect every frame time for frametime_s seconds and print the average, the 95th percentile and the worst frame in ms, and where it stood
# (the always-playable check: Low should stay under 33 ms).
func _measure_frames(delta: float) -> void:
	var now: int = Time.get_ticks_msec()

	if _frame_state == 0:
		if _index < 0 or _index >= shots.size() or not _landed:
			return

		if quality_set >= 0 and client.quality != quality_set:
			client.quality = quality_set
			client._apply_quality()

		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)   # vsync snaps frame times to 16.7 ms steps

		if run_mps > 0.0:
			# On foot, as a player runs: a flying body holds all ground and plant building while it moves (_update_anchor), which would read falsely good.
			var fwd: Vector3 = -client.body.global_transform.basis.z
			fwd.y = 0.0
			client.flying = false
			client._walk_dir = fwd.normalized()
			client.run_speed = run_mps
			client.shot_run = true

		_frame_state = 1
		_frame_start_msec = now
		FreezeWatch.window_reset()   # the frame's parts over the measurement (printed with the frametime line)

	_frame_times.append(delta * 1000.0)

	if run_mps > 0.0:
		var here: Vector3 = client.body.global_position
		_run_m += Vector2(here.x - _run_last.x, here.z - _run_last.z).length() if _run_last != Vector3.INF else 0.0
		_run_last = here
		_run_no_ground += 1 if client.waiting_for_ground else 0   # no collision under the runner yet: the client glides level, the running-lag symptom

	if now - _frame_start_msec >= int(frametime_s * 1000.0):
		_frame_state = 2

		if run_mps > 0.0:
			client.shot_run = false
			client._walk_dir = Vector3.ZERO
			_ground_steady = true   # the start spot is far behind: no re-read sends the body back there before the picture

		var sorted: PackedFloat32Array = _frame_times.duplicate()
		sorted.sort()
		var total: float = 0.0
		var over_50: int = 0
		var over_100: int = 0

		for value in sorted:
			total += value
			over_50 += 1 if value > 50.0 else 0
			over_100 += 1 if value > 100.0 else 0

		var p95: float = sorted[int(float(sorted.size()) * 0.95)]
		var p99: float = sorted[int(float(sorted.size()) * 0.99)]
		var verdict: String = "FAIL" if (p95 >= 33.0 or over_100 > 0) else ("WARN p99 over 50 ms" if p99 > 50.0 else "OK")
		var spot: Vector3 = client.body.global_position
		var spot_ground: float = _ground(spot.x, spot.z, spot.y + 2.0) if run_mps > 0.0 else (_placed_ground if not is_nan(_placed_ground) else _ground(spot.x, spot.z))   # the ground the shot stands on (the server's height)
		if run_mps > 0.0:
			print("shot runner: ran %.0f m on foot at %.1f m/s, no ground collision under the runner on %d frames" % [_run_m, run_mps, _run_no_ground])

		print("shot runner: frametime build %s quality %s spot %.0f,%.0f y %.1f (%s m above the ground) frames %d avg %.1f p95 %.1f p99 %.1f max %.1f ms over50 %d over100 %d [%s] machine: %s, %s, window %dx%d, vsync off" % [
			build_label, client.QUALITY_NAMES[client.quality], spot.x, spot.z, spot.y, "?" if is_nan(spot_ground) else "%.1f" % (spot.y - spot_ground), sorted.size(), total / float(sorted.size()), p95, p99, sorted[sorted.size() - 1], over_50, over_100, verdict,
			RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_driver_name(), get_window().size.x, get_window().size.y])
		var parts: PackedFloat64Array = FreezeWatch.win_parts
		var count: float = maxf(parts[6], 1.0)
		print("shot runner: frametime parts (ms a frame over %d drawn frames): scripts %.2f, deferred and engine %.2f, draw %.2f, present %.2f, physics step and poll %.2f" % [
			int(parts[6]), parts[1] / count, parts[2] / count, parts[3] / count, parts[4] / count, parts[5] / count])
		# What the last frame drew (primitives include the shadow passes): steadier than milliseconds for comparing two builds at one camera.
		print("shot runner: frametime draws %d calls, %d k primitives, %d objects" % [int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)),
			roundi(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0), int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))])


func _on_surface(x: float, z: float, y: float) -> void:
	if _index >= 0 and _index < shots.size() and absf(x - float(shots[_index]["pos"].x)) < 0.01 and absf(z - float(shots[_index]["pos"].z)) < 0.01:
		_surface_y = y


func _next(now: int) -> void:
	_index += 1

	if _index >= shots.size():
		if item_mode and not _item_failed and _item_checked < ITEM_VIEWS:
			_item_failed = true
			print("shot runner: FAILED only %d of %d item views were judged (the run ended early)" % [_item_checked, ITEM_VIEWS])

		print("shot runner: done%s" % (" (item pictures FAILED)" if _item_failed else ""))
		get_tree().quit(1 if _item_failed else 0)
		return

	var shot: Dictionary = shots[_index]
	client.flying = true

	# The rig flies the body to each spot, and the cave rays are skipped while flying (admin look-around), so every cave shot was lit and heard as open air
	# (HUD "open", Dino's cave pictures 8 Nov 2026). The pictures measure the rock as a walking player would.
	if client.sound != null and client.sound.cave != null:
		client.sound.cave.measure_flying = true

	# Likewise the grass: the client builds it round the body only while walking, so no rig picture ever had a blade of grass (Dino's lush_before/after
	# 9 Nov 2026, grass on at 120 m). It is built round the flying body as round a walking one; --shot-nograss still hides it (radius 0).
	client.grass_while_flying = true
	_started = false
	_surface_y = NAN
	_surface_asked_msec = 0
	_placed = false
	_landed = false
	_land_failed = false
	_ground_rechecks = 0
	_ground_steady = false
	_placed_ground = NAN
	_ground_wait_msec = now
	_t_ready_msec = now
	_angle_i = 0
	_angle_msec = 0
	_idle_since_msec = 0
	# The body stays where it is until the server says where the ground is at the shot's spot (_process), then starts 1 m above it.
	if not client.net.surface_received.is_connected(_on_surface):
		client.net.surface_received.connect(_on_surface)

	client.body.rotation = Vector3(0.0, NpcCamp.face_fire_yaw(Vector2(shot["pos"].x, shot["pos"].z)) if spawn_facing else deg_to_rad(float(shot["yaw"])), 0.0)
	client.pitch = deg_to_rad(float(shot["pitch"]))
	client.camera.rotation.x = client.pitch
	client.third_person = false
	_hour = float(shot["hour"])
	_weather = str(shot["weather"])
	_moved_msec = now

	if client.hud != null and not admin_text:
		client.hud.visible = false

	if client.compass != null:
		client.compass.visible = false

	if client.held != null and client.held._arms != null:
		client.held._arms.visible = false

	if client._avatar != null:
		client._avatar.visible = false

	for child in client.get_children():
		if child is CanvasLayer and not (admin_text and client.hud != null and child == client.hud.get_parent()):
			child.visible = false

	if client.hotbar_strip != null and client.hotbar_strip.has_method("hide"):
		client.hotbar_strip.hide()


# --shot-chop: one swing of the held axe, a picture at each phase (the times are seconds into the swing; the impact is HIT_AT x SWING_S).
func _run_lapse() -> void:
	for index in range(lapse_frames):
		await RenderingServer.frame_post_draw
		var path: String = "%s/%s_lapse_%02d.png" % [dir, shots[_index]["name"], index]
		get_viewport().get_texture().get_image().save_png(path)
		print("shot runner: lapse %d saved at t %.2f s" % [index, Time.get_ticks_msec() / 1000.0])
		await get_tree().create_timer(lapse_gap_s).timeout

	_lapse_state = 2


func _run_chop_strip() -> void:
	var held = client.held

	if not held.holding:
		held.select(0)

	var waited: int = 0

	while not (held.holding and held._arms != null and held._arms.visible) and waited < 300:
		waited += 1
		await get_tree().process_frame

	print("shot runner: chop strip: holding %s arms visible %s after %d frames" % [str(held.holding), str(held._arms != null and held._arms.visible), waited])
	held._start_swing()
	var times: Array = [0.05, 0.2, 0.3, 0.4, 0.46, 0.5, 0.56, 0.68, 0.85]

	for index in range(times.size()):
		while held._swing_t >= 0.0 and held._swing_t < float(times[index]):
			await get_tree().process_frame

		await RenderingServer.frame_post_draw
		var path: String = "%s/%s_chop_%02d.png" % [dir, shots[_index]["name"], index]
		get_viewport().get_texture().get_image().save_png(path)
		print("shot runner: chop phase %d at %.2f s (swing t %.2f) saved" % [index, float(times[index]), held._swing_t])

	_chop_state = 2


# --shot-lit: two of the given torch's or lantern's fuel (items.json "fuel" on it or on its lit twin: candle, lamp oil), so a dark one can be lit and a
# burnt-out one loads again. A torch has no fuel and gets none.
func _give_flame_fuel() -> void:
	var table = client.items.table
	var entry: Dictionary = table.entry(give_item)
	var fuel: String = str(entry.get("fuel", table.entry(str(entry.get("relit_item", ""))).get("fuel", "")))

	if fuel != "" and table.number_of(fuel) != 0:
		client.items.net.inventory_action.rpc_id(1, Net.ACT_ADMIN_GIVE, table.number_of(fuel), 0, 2, Vector3.ZERO)


# --shot-lit: what is in the left and right hands, whether each burns (items.json "flame"), and whether its light is drawn (visible in the tree), so a dark
# picture says why.
func _flame_state() -> String:
	var parts: PackedStringArray = PackedStringArray()

	for hand in [["left", client.held.off_id() if client.held.off_holding else "", client.held._off_model], ["right", client.held.held_id() if client.held.holding else "", client.held._model]]:
		if str(hand[1]) == "":
			continue

		var model: Node3D = hand[2] as Node3D
		var light: OmniLight3D = model.get_node_or_null("Light") as OmniLight3D if model != null else null
		parts.append("%s %s flame %s light %s, %s" % [hand[0], hand[1], str(bool(client.items.table.entry(str(hand[1])).get("flame", false))), "none" if light == null else ("drawn" if light.is_visible_in_tree() else "hidden"), _in_frame(model)])

	return ", ".join(parts) if not parts.is_empty() else "nothing in hand"


# Whether the given item goes on a key by itself when it arrives (server_items _autofills: tools and weapons, a torch or lantern included). Other
# gives (a log, a material) are selected at 10 s as before.
func _given_keyed() -> bool:
	return str(client.items.table.entry(give_item).get("kind", "")) in ["tool", "weapon"]


# The hotbar key (0 for key 1) holding the given item, or -1 while the pack has not arrived or it is in none.
func _given_key() -> int:
	if client.items.inventory == null:
		return -1

	var number: int = client.items.table.number_of(give_item)

	var key: int = client.items.inventory.numbers.slice(0, client.items.inventory.hotbar_slots).find(number)
	return key


# Where a held model is in the picture: "in frame at (x, y) px" from the drawn camera, "out of frame (below)" and the like, or "not drawn", so a picture
# with the lantern lit but not seen says where it hangs (Dino 10 Nov 2026, first person pitched -25 degrees showed only the lit sand).
func _in_frame(model: Node3D) -> String:
	var cam: Camera3D = client.view_cam if client.view_cam != null else client.camera

	if model == null or cam == null or not model.is_visible_in_tree():
		return "not drawn"

	var spot: Vector3 = model.global_position
	var local: Vector3 = cam.global_transform.affine_inverse() * spot

	if local.z > -0.01:
		return "behind the camera (%.2f m)" % local.z

	var px: Vector2 = cam.unproject_position(spot)
	var size: Vector2 = get_viewport().get_visible_rect().size

	if px.x < 0.0 or px.y < 0.0 or px.x > size.x or px.y > size.y:
		return "out of frame at (%.0f, %.0f) px of %.0fx%.0f, %.2f m %s" % [px.x, px.y, size.x, size.y, -local.z, "below" if px.y > size.y else ("above" if px.y < 0.0 else "to the side")]

	return "in frame at (%.0f, %.0f) px, %.2f m ahead" % [px.x, px.y, -local.z]


# [the point on the mine vein line nearest `at` that the client holds (inventory_view.veins), the line's direction, its metal, its radius], or [].
func _nearest_vein_point(at: Vector3) -> Array:
	var best: Array = []
	var best_d: float = INF

	for id in client.items.veins:
		var v: Dictionary = client.items.veins[id]
		var a: Vector3 = v["from"]
		var ab: Vector3 = (v["to"] as Vector3) - a
		var t: float = clampf((at - a).dot(ab) / maxf(ab.dot(ab), 0.0001), 0.0, 1.0)
		var p: Vector3 = a + ab * t
		var d: float = Vector2(p.x - at.x, p.z - at.z).length()

		if d < best_d:
			best_d = d
			best = [p, ab.normalized(), str(v.get("metal", "")), float(v.get("r", 1.5))]

	return best


func _vein_count() -> Variant:
	if client.terrain == null or not (client.terrain.material is ShaderMaterial):
		return null

	return int(GroundMaterial.vein_head(client.terrain.material as ShaderMaterial).x)


# The rig's ore self-check (coordinator, 4 Dec 2026: prove the ore colour without eyes): the shared vein texture's check flag makes the ground
# shader paint solid magenta wherever the ore colour reaches; on/off.
func _vein_check(on: bool) -> void:
	if client.terrain != null and client.terrain.material is ShaderMaterial:
		GroundMaterial.set_veins(client.terrain.material as ShaderMaterial, client.items.veins, client.body.global_position, on)


# The ground check's views (coordinator, 4 Dec 2026: a self-check per effect): from the player's spot, looking down at the ground ahead already
# drawn, a pair per look, off then on, after a first pair with nothing changed that measures what moves anyway. The game's own values are held
# back meanwhile (GroundMaterial.hold) and sent again after the last pair. Bog rust and waterfall damp are set on the spot looked at.
func _add_ground_check_views() -> void:
	var p: Vector3 = client.body.global_position
	var fwd: Vector3 = -client.body.global_transform.basis.z
	var at: Vector3 = p + Vector3(fwd.x, 0.0, fwd.z).normalized() * 5.0
	var gy: float = _ground(at.x, at.z)
	var gp: float = _ground(p.x, p.z)
	gy = p.y - BODY_HALF_HEIGHT if is_nan(gy) else gy
	gp = p.y - BODY_HALF_HEIGHT if is_nan(gp) else gp
	var dry: Dictionary = {"wet": 0.0, "wet_look": false, "snow": 0.0, "cloud_shade": Vector4(0.0, 0.0, 0.0, 0.5), "sun_toward": Vector3(0.0, 1.0, 0.0), "puddle_any": 0.0, "splash_rain": 0.0, "caustics": Vector3.ZERO, "worn_earth": Vector4(0.0, 30.0, 0.85, 0.7), "summit_snow": Vector2(0.0, 0.82), "grass_far": 40.0, "triplanar": true}
	var looks: Array = [
		["nothing", {}],
		["wet", {"wet": 1.0}],
		["snow", {"snow": 1.0}],
		["cloud_shadows", {"cloud_shade": Vector4(1.0, 0.0, 0.0, 0.2)}],
		["puddles", {"puddle_any": 1.0, "list_puddles": 1.0}],
		["splashes", {"splash_rain": 1.0, "puddle_origin": Vector2(floor(p.x / 60.0), floor(p.z / 60.0)) * 60.0}],
		["caustics", {"caustics": Vector3(gy + 3.0, 1.0, 9.0)}],
		["worn_earth", {"worn_earth": Vector4(1.0, 60.0, 0.5, 0.7), "run_map": _white(), "run_origin": Vector2(p.x - 500.0, p.z - 500.0), "run_size": 1000.0}],
		["grass_reach", {"grass_far": 4.0}],
		["side_projections", {"triplanar": false}],
		["summit_snow", {"summit_snow": Vector2(maxf(gy * 1.02, 2.0), 0.0)}],
		["bog_rust", {"list_bogs": 1, "bog_at": Vector3(at.x, gy, at.z)}],
		["fall_damp", {"list_falls": 1, "fall_at": Vector3(at.x, gy, at.z)}]]
	var yaw: float = rad_to_deg(atan2(-fwd.x, -fwd.z))

	for k in looks.size():
		var on: Dictionary = dry.duplicate()
		on.merge(looks[k][1], true)
		var base: Dictionary = {"dist": 0.0, "pitch": -45.0, "above": 1.6, "cam_x": p.x, "cam_z": p.z, "cam": Vector3(p.x, gp + 1.6, p.z), "yaw": yaw, "first": true, "fx_look": looks[k][0]}
		var off_view: Dictionary = base.duplicate()
		off_view.merge({"name": "fx_%s_off" % looks[k][0], "fx": dry, "fx_off": true})
		var on_view: Dictionary = base.duplicate()
		on_view.merge({"name": "fx_%s_on" % looks[k][0], "fx": on, "fx_last": k == looks.size() - 1})
		views.append(off_view)
		views.append(on_view)

	print("shot runner: ground check: %d looks off and on at %s, the ground %.1f" % [looks.size() - 1, str(at), gy])


func _fx_set(fx: Dictionary) -> void:
	if client.terrain == null or not (client.terrain.material is ShaderMaterial):
		return

	var mat: ShaderMaterial = client.terrain.material as ShaderMaterial
	GroundMaterial.hold(mat)

	for key in fx:
		if key in GroundMaterial.GLOBALS:
			GroundMaterial.send_now(key, fx[key])

	var bog: Vector3 = fx.get("bog_at", Vector3.ZERO)
	var fall: Vector3 = fx.get("fall_at", Vector3.ZERO)
	var bogs: int = int(fx.get("list_bogs", 0))
	var level: float = float(fx.get("list_puddles", 0.0))
	GroundMaterial.send_list_now(mat, GroundMaterial.LIST_BOG_SPOT, [Vector4(bog.x, bog.z, 4.0, 1.0)] if bogs > 0 else [])
	GroundMaterial.send_list_now(mat, GroundMaterial.LIST_BOG_FLOOR, [bog.y])
	GroundMaterial.send_list_now(mat, GroundMaterial.LIST_HEAD, [bogs, mini(int(fx.get("list_falls", 0)), 3)])
	GroundMaterial.send_list_now(mat, GroundMaterial.LIST_FALL_ZONE, [Vector4(fall.x, fall.z, 15.0, 1.0)] if int(fx.get("list_falls", 0)) > 0 else [])
	GroundMaterial.send_list_now(mat, GroundMaterial.LIST_FALL_HEIGHT, [Vector2(fall.y - 3.0, fall.y + 6.0)])
	GroundMaterial.send_list_now(mat, GroundMaterial.LIST_PUDDLE, [level, level, level, level, level, level, level, level])


# Off: kept. On: the share of sampled pixels that changed against the off picture; PASS when it beats the nothing pair's own change.
func _fx_judge(view: Dictionary, image: Image) -> void:
	if bool(view.get("fx_off", false)):
		_fx_a = image
	elif _fx_a != null:
		var share: float = _changed_share(_fx_a, image)

		if str(view["fx_look"]) == "nothing":
			_fx_noise = share
			print("shot runner: ground check nothing: %.2f %% of pixels change with nothing changed" % (share * 100.0))
		else:
			var pass_at: float = maxf(_fx_noise * 3.0, 0.0003)   # 0.03 %: splash flecks are sparse (Lane A 191910cb: 0.05 % on turf, nothing changed 0.00 %)
			var ok: bool = share >= pass_at
			var only: String = str(FX_ONLY_ON.get(str(view["fx_look"]), ""))

			if not ok and only != "":
				print("shot runner: ground check %s NOTE: %.2f %% of pixels changed; it shows only on %s, so this spot proves nothing either way" % [view["fx_look"], share * 100.0, only])
			else:
				print("shot runner: ground check %s %s: %.2f %% of pixels changed (needs %.2f %%; the look %s the ground already drawn)" % [view["fx_look"], "PASS" if ok else "FAIL", share * 100.0, pass_at * 100.0, "reaches" if ok else "does NOT reach"])

		_fx_a = null

	if bool(view.get("fx_last", false)) and client.terrain != null and client.terrain.material is ShaderMaterial:
		GroundMaterial.release(client.terrain.material as ShaderMaterial)


# The share of pixels, every 4th each way, whose colour moved more than 0.04 in any channel.
static func _changed_share(a: Image, b: Image) -> float:
	if a.get_size() != b.get_size():
		return 0.0

	var n: int = 0
	var changed: int = 0

	for y in range(0, a.get_height(), 4):
		for x in range(0, a.get_width(), 4):
			var ca: Color = a.get_pixel(x, y)
			var cb: Color = b.get_pixel(x, y)
			n += 1
			changed += 1 if maxf(absf(ca.r - cb.r), maxf(absf(ca.g - cb.g), absf(ca.b - cb.b))) > 0.04 else 0

	return float(changed) / float(maxi(n, 1))


static func _white() -> ImageTexture:
	var image: Image = Image.create(1, 1, false, Image.FORMAT_RGBA8)
	image.fill(Color(1.0, 1.0, 1.0, 1.0))
	return ImageTexture.create_from_image(image)


# Pixels of the check's magenta in a picture, every 4th pixel each way.
static func _magenta_pixels(image: Image) -> int:
	var n: int = 0

	for y in range(0, image.get_height(), 4):
		for x in range(0, image.get_width(), 4):
			var c: Color = image.get_pixel(x, y)
			n += 1 if c.r > 0.5 and c.b > 0.5 and c.g < minf(c.r, c.b) - 0.15 else 0   # lit or pale pink too (Lane A 50d3776b: a quarter of the picture pink, 30 counted)

	return n


# One line for the ore colour's evidence (coordinator, 4 Dec 2026: no ore showed and nothing said why): the vein rows the client holds, how many
# the ground shader was given, and the nearest vein line's distance and depth under the player.
func _vein_report(when: String) -> void:
	var hit: Array = _nearest_vein_point(client.body.global_position)
	var p: Vector3 = client.body.global_position - Vector3(0.0, BODY_HALF_HEIGHT, 0.0)
	var r: float = 1.5

	for id in client.items.veins:
		r = float(client.items.veins[id].get("r", 1.5))

	print("shot runner: veins at %s: %d rows held, vein_count %s; %s" % [when, client.items.veins.size(), str(_vein_count()),
		"none near" if hit.is_empty() else "nearest %s line %.1f m across, its line %.2f m below the feet (ore colour reaches %.2f m from it)" % [hit[2], Vector2((hit[0] as Vector3).x - p.x, (hit[0] as Vector3).z - p.z).length(), p.y - (hit[0] as Vector3).y, r + 0.35]])
