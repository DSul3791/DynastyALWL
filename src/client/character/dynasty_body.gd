extends Node3D

# Dave's own character (assets/character/Humanoid/Dynasty_Base_Male.glb, 1 Nov 2026) as a drop-in stand-in for the player body (Kathleen). It offers what terrain_client.gd,
# held_item.gd and avatar_driver.gd use on the avatar: skeleton, body_mesh, animation_player, hand_mount_r, hand_mount_l, head_mount, play, current, is_one_shot_playing, dress,
# set_shoulder_log. The glb is a skinned Mixamo rig (24 bones, 55 thousand triangles, one baked material, two 4096 px textures) with 84 clips; the game's clip names are mapped onto
# Dave's clips (CLIP_MAP below) and every clip stays available under its own name too.
# The player's body since 1 Nov 2026, and the only one since 8 Nov (the old-body switches are gone); the NPCs wear it too (npc_view.gd).
# Known gaps (docs/DYNASTY_BODY.md): worn clothing is not hung (the worn pieces are written for other bones), the skin and clothes colours are baked into the texture, the log on the
# shoulder does not raise the arm, the lie clip is the nearest of Dave's, the first-person arms stay the ragdoll arms.

const BodyModels := preload("res://src/client/character/body_models.gd")
# Each body wears the model its character picked (body_models.gd; NPCs wear the default). GLB is the default model's file, which NPCs need.
# shortcut: every model's first-person arms are the default model's parts (ARMS_GLB); a model with its own "parts_glb" would need dynasty_arms.gd to load it.
const GLB := BodyModels.DEFAULT_GLB
const ARMS_GLB := BodyModels.DEFAULT_PARTS_GLB   # dynasty_arms.gd PARTS_GLB, warmed with the body
const P := "mixamorig_"
static var _loaded_here: Dictionary = {}   # path -> Resource: the files warm() read on the main thread (headless only)
const WornLook := preload("res://src/client/worn_look.gd")
const WornShell := preload("res://src/client/worn_shell.gd")
const Proportions := preload("res://src/client/character/dynasty_proportions.gd")
const Shapes := preload("res://src/client/character/dynasty_shapes.gd")
const Breath := preload("res://src/client/character/dynasty_breath.gd")
const LegTurn := preload("res://src/client/character/dynasty_leg_turn.gd")
const Grip := preload("res://src/client/character/dynasty_grip.gd")
const LogArm := preload("res://src/client/character/dynasty_log_arm.gd")
const HairModels := preload("res://src/client/character/hair_models.gd")
const HairFit := preload("res://src/client/character/hair_fit.gd")
const LoinclothShader := preload("res://src/client/character/loincloth_tint.gdshader")
const FreezeWatchScript := preload("res://src/debug/freeze_watch.gd")

# The game's clip name -> [Dave's clip, from s, to s (-1 = the end), loop, retime]. `retime` multiplies the clip's time: the gait clips are in place, so they are slowed or sped until the
# planted foot moves at the game's natural walk, jog and run speeds (1.4, 3.2 m/s; the run is set by its toes, 8.6 m/s: avatar_driver.gd `speed_scale`); tools/dynasty_gait.gd measures the clips' real speeds.
const CLIP_MAP := {
	"idle": ["Idle", 0.0, -1.0, true, 1.0],   # QA #15 (25 Nov 2026, "character still looking around too much"): Dave's Idle looks back over each shoulder in turn every 4 s (the head turns 56 degrees on the neck, the hips 55); it is now held on its first frame, still, and breathes (dynasty_breath.gd). Its hands are the pose every held tool was fitted to; Idle_02 (upright, calm) hangs a bow 38 cm lower, Idle_10 is a low wide stance. Coordinator's call, Dave may ask for the old idle back
	"walk": ["Walking", 0.0, -1.0, true, 0.82],         # 1.15 m/s in place, 1.4 wanted
	"jog": ["Running", 0.0, -1.0, true, 1.22],           # 3.9 m/s in place, 3.2 wanted
	"run": ["RunFast", 0.0, -1.0, true, 1.22],           # the toes 10.9 m/s in place, 8.9 as retimed (avatar_driver RUN_CLIP_PACE); the ankles 7.3
	# The standing directional gaits (QA #58, Dave 8 Dec 2026: "never a reversed forward-running animation"), from their own files (EXTRA_CLIPS): Walk_Backward travels
	# 1.3 m/s, retimed to avatar_driver speed_scale's 1.1; Walk_Left / Walk_Right 0.6 m/s, retimed to the walk's 1.4; Run_Back is in place, played at 1 at the 5.4 m/s back run.
	"walk_back": ["Walk_Backward", 0.0, -1.0, true, 1.18],
	"walk_left": ["Walk_Left", 0.0, -1.0, true, 0.43],
	"walk_right": ["Walk_Right", 0.0, -1.0, true, 0.43],
	"run_back": ["Run_Back", 0.0, -1.0, true, 1.0],
	# Run_Left / Run_Right (a mirror) cross the feet in a sideways shuffle, 1.04 m a 1 s cycle: at 7.2 m/s that would be 7 cycles a second, so they play about 3.3 (retime 0.3)
	# and the feet slide some; the thread's pick, Dave judges it in play.
	"run_left": ["Run_Left", 0.0, -1.0, true, 0.3],
	"run_right": ["Run_Right", 0.0, -1.0, true, 0.3],
	"crouch": ["CrouchLookAroundBow", 0.0, -1.0, true, 1.0],     # Dave's own crouch (hips 0.46 m), a slow look around
	# Crouched movement: the stride is retimed to 0.9 m/s (avatar_driver.gd CROUCH_CLIP_PACE) and speed_scale plays it at pace / 0.9, about 3.1x at the 2.8 m/s crouch (R-MOVE-CROUCH-PACE): one
	# loop of 1.38 m (two steps of 0.69 m) in 0.5 s, about 4 steps a second; in place speeds 1.22, 0.87, 0.99 and 0.84 m/s.
	"crouch_walk": ["Cautious_Crouch_Walk_Forward", 0.0, -1.0, true, 1.36],
	"crouch_walk_back": ["Cautious_Crouch_Walk_Backward", 0.0, -1.0, true, 0.97],
	"crouch_walk_left": ["Cautious_Crouch_Walk_Left", 0.0, -1.0, true, 1.1],
	"crouch_walk_right": ["Cautious_Crouch_Walk_Right", 0.0, -1.0, true, 0.93],
	# The same with a torch in the hand (Dave's own clips): in place speeds 1.07, 1.03 and 1.11 m/s, retimed to 0.9; there is no backward torch clip, so backwards stays the plain one.
	"crouch_walk_torch": ["Crouch_Walk_with_Torch", 0.0, -1.0, true, 1.19],
	"crouch_walk_left_torch": ["Crouch_Walk_Left_with_Torch", 0.0, -1.0, true, 1.14],
	"crouch_walk_right_torch": ["Crouch_Walk_Right_with_Torch", 0.0, -1.0, true, 1.23],
	# Jumping (bug 10, 2 Nov 2026): Dave's only jump is Jump_Run (2.03 s; hips 0.0-0.3 s the take-off squat, 0.3-0.5 s the spring, 0.5-0.8 s in the air, then a run). Cut into the game's three air clips:
	# jump = the spring and the top (played once when the body is rising), fall = the air pose held as a short loop, land = the squat and recovery (played after a fall of 0.4 s or more).
	# QA #15 (25 Nov 2026, "jumping animation odd"): read again from the hips and both feet in the glb (cm, model space): 0.0 s standing (hips 99.5), 0.05-0.25 s down
	# into the squat (hips 64 at 0.2 s, both feet on the ground), 0.3-0.5 s the spring, 0.5-0.6 s the only time both feet are off the ground (hips 96.7, the
	# feet 32-43 cm up), then from 0.65 s a run. The old cuts put the squat's rise in the air (the body bent low mid-jump), looped 0.55-0.8 s (the legs ran in
	# the air four times a second) and landed with 0.1-0.5 s (down into the squat and up into a second spring). Now: jump = the feet leaving the ground,
	# fall = the air pose held still (_hold_first), land = down into the squat and back up, feet on the ground.
	"jump": ["Jump_Run", 0.4, 0.55, false, 1.0],
	"fall": ["Jump_Run", 0.55, 0.6, true, 1.0],
	"land": ["Jump_Run", 0.0, 0.35, false, 1.0],
	"sit": ["Chair_Sit_Idle_M", 0.0, -1.0, true, 1.0],   # post-processed into cross-legged ground sitting by _ground_sit (BUG-020: there is no floor-sit clip)
	# Sitting ON a seat (E on a chair, stool, log seat or bench; Dave 5 Nov 2026 "we need a sitting on a chair action"): the same chair clip held on its first frame
	# (_hold_first), not turned into the ground sit. Its hips are 0.51 m up, about 0.28 m behind the feet, hands on the thighs: the seats are all 0.45 m high (piece_look.gd).
	"sit_chair": ["Chair_Sit_Idle_M", 0.0, -1.0, true, 1.0],
	# In the saddle (G1 riding; Lane A on #2842: the chair clip sat side-saddle with one knee drawn up): the chair clip's first frame with both
	# legs aimed astride (_ride_aim), the same on each side.
	"ride": ["Chair_Sit_Idle_M", 0.0, -1.0, true, 1.0],
	"lie": ["Sleep_Normally", 0.0, -1.0, true, 1.0],     # lying at rest only: on a bed, asleep or fainted (avatar_driver.gd lie_rest)
	# The stealthy crawl, lying off a bed (Dave, QA #10, 25 Nov 2026). Dave's set has no low belly crawl and no prone idle; both glbs hold only Crawl_Backward and
	# Crawl_and_Look_Back, both on hands and knees. Checked offline (bone positions from the files, tools/clip_slide.py): Crawl_Backward's hands and left knee barely move
	# against the body while it travels 0.3 m a loop, so it slides and is not used. Crawl_and_Look_Back between 0.83 and 1.63 s is one stride (the looking back left out);
	# retimed 1.4 its planted hand moves at about the crawl's 0.4 m/s (stance.gd CRAWL_MPS; avatar_driver.gd speed_scale follows the real pace); backwards is the same stride
	# played backwards (REVERSED_CLIPS). Lying still ("prone") is the last frame of Dead: flat on the belly, head toward the facing, arms and legs on the ground. Lane A's
	# picture of the first prone (Crawl_Backward's first frame, 25 Nov 2026) floated, arms raised; Dead's last frame also sits 12 cm up (its lowest joint, a foot), so its
	# hips are lowered PRONE_DROP_CM to put that joint 3 cm up, as the standing Idle's toes are. Dave, 26 Nov 2026, told there is no low or belly crawl in his files:
	# "use those". The crawl stride also floats (its wrists never below 12 cm), so it is lowered CRAWL_DROP_CM; its feet still move 10 to 28 cm while low.
	"crawl": ["Crawl_and_Look_Back", 0.833, 1.633, true, 1.4],
	"crawl_back": ["Crawl_and_Look_Back", 0.833, 1.633, true, 1.4],
	"prone": ["Dead", 2.95, -1.0, true, 1.0],
	# Heavy_Hammer_Swing is 1.83 s and holds ONE blow, read from the hand's height in the playing clip (1 Nov 2026): the stance dips at 0.46 s, the hands rise from 0.5 s to the top at 1.2 s, and
	# the strike comes down from 1.4 s, fastest at 1.53 s, hands lowest at 1.73 s; the clip ends at 1.83 s. (The speed peak at 0.73 s is the rise, not a blow.) The game wants the blow at 0.5 s
	# of 0.95 s (0.52 of 1.0 for the pick, held_item.gd HIT_AT), so the rise is squeezed before the impact (taken at 1.68 s, the hands nearly at their lowest) and the short follow-through is
	# stretched after it. The last element is [impact in the source, new length, new impact time].
	"swing": ["Heavy_Hammer_Swing", 0.5, -1.0, false, 1.0, [1.68, 0.7, 0.37]],
	"swing_fp": ["Heavy_Hammer_Swing", 0.5, -1.0, false, 1.0, [1.68, 0.95, 0.5]],
	# The chop (an axe on a trunk, a hammer on a site, every tool but the pick) lands at waist height: impact at 1.47 s (the hands at the hips' height
	# coming down, the head 0.26 m lower than standing) and cut at 1.53 s. Taken at 1.68 s, the source's sledge into the ground, the body was bent double
	# with the head at the knees through the whole second half (Lane A pictures S5 and S7, 23 Nov 2026: "reads as stooping or picking something up").
	"chop": ["Heavy_Hammer_Swing", 0.5, 1.53, false, 1.0, [1.47, 0.95, 0.5]],
	"pick_overhead": ["Heavy_Hammer_Swing", 0.5, -1.0, false, 1.0, [1.68, 1.0, 0.52]],
	"jab": ["Right_Jab_from_Guard", 0.0, -1.0, false, 0.4],
	"throw": ["Charged_Spell_Cast", 0.0, -1.0, false, 0.4],
	"use": ["Push_Forward_and_Stop", 0.0, -1.0, false, 0.5],
	"carry_idle": ["Idle", 0.0, -1.0, true, 1.0],
	"carry_walk": ["Walking", 0.0, -1.0, true, 0.95],    # 1.15 m/s in place, 1.1 wanted
	# Not played by the game yet (needs a state hook, docs/DYNASTY_BODY.md): swimming, drinking, sitting down and standing up, waking.
	"swim": ["Swim_Forward", 0.0, -1.0, true, 1.0],
	"swim_idle": ["Swim_Idle", 0.0, -1.0, true, 1.0],
	"drink": ["Stand_and_Drink", 0.0, -1.0, false, 1.0],
	"sit_down": ["Stand_to_Sit_Transition_M", 0.0, -1.0, false, 1.0],
	"stand_up": ["Sit_to_Stand_Transition_M", 0.0, -1.0, false, 1.0],
	"wake_up": ["Wake_Up_and_Look_Up", 0.0, -1.0, false, 1.0],
}

const CRAWL_DROP_CM := 8.0   # the crawl stride lowered so the planted wrists sit about 4 cm up (CLIP_MAP "crawl"; Dave's body: wrists 12 cm at their lowest, toes 14.5)
const PRONE_DROP_CM := 9.4   # Dead's last frame lowered to the ground (CLIP_MAP "prone"; both glbs: lowest joint 12.4 cm up, the standing Idle's 3 cm)
const REVERSED_CLIPS := ["crawl_back"]   # game clips made by playing their source backwards (crawling backwards: the forward stride reversed)

static var _scenes: Dictionary = {}            # model id -> its PackedScene, once available() found it usable
static var _checked: Dictionary = {}           # model id -> false (the glb cannot be used) or true; missing: not tried yet
static var force_unavailable: bool = false     # tests: pretend the glb is not imported
static var clips_on_worker: bool = false       # the game client in a window turns it on (terrain_client.gd): the clips are made on a worker; headless runs, tools and menus make them at once
static var _failed: Dictionary = {}            # model id -> true: its clip worker made nothing this run
static var _library_jobs: Dictionary = {}      # model id -> {job, out, rests, since}: its clips being made on a worker (_build_animations)
static var _libraries: Dictionary = {}         # model id -> AnimationLibrary of the game's names and the file's own names, built once per run and shared by that model's bodies

var model: String = BodyModels.DEFAULT        # body_models.gd id this body wears

var arms_only: bool = false
var genome: Dictionary = {}
var skeleton: Skeleton3D
var body_mesh: MeshInstance3D
var animation_player: AnimationPlayer
var hand_mount_r: Marker3D
var hand_mount_l: Marker3D
var head_mount: Marker3D
var hair: BoneAttachment3D                    # the worn hair style (hair_models.gd) on the head bone, or null with no hair
var _hair_id: String = HairModels.NONE
var _hair_hidden: bool = false               # headwear is worn (worn_look.gd hide_hair): the hair is not drawn
var _hair_material: BaseMaterial3D
var _hair_painted: Texture2D                     # the style's own painted texture, kept while a grey copy is drawn
var _log: MeshInstance3D
var _log_two: MeshInstance3D   # the second log, beside it
var _model: Node3D
var proportions: SkeletonModifier3D           # dynasty_proportions.gd, made by set_proportions
var breath: SkeletonModifier3D               # dynasty_breath.gd, made with the body
var leg_turn: SkeletonModifier3D             # dynasty_leg_turn.gd, made with the body
var grip: SkeletonModifier3D                 # dynasty_grip.gd, made with the body: a hand closed on what it holds
var log_arm: SkeletonModifier3D              # dynasty_log_arm.gd, made with the body: the right hand on the shoulder log, last of all
var _mount_base: Dictionary = {}              # Marker3D -> its transform with the creator's hand scale taken back (dynasty_grip.gd scales it on from here)
var _mount_rest: Dictionary = {}              # Marker3D -> its transform before set_proportions scaled the body


# True when Dave's glb is imported and holds a skeleton, a mesh and an AnimationPlayer. Checked once per run; when it is not (a fresh checkout before `godot --import`) one line says so and the
# game keeps the body it wore before (my_character.gd make_avatar), so the player is never bodiless.
# Dave 3 Nov 2026 (log: a 3 s freeze at the welcome): the body file (two 4096 textures) and the arm parts file (365 thousand triangles) were read on
# the main thread when the player was made. warm() starts both on loader threads as the client starts, long before the welcome; load_warm()
# takes the finished one (waiting only if it is still loading), or reads it the old way when nothing was started.
# Headless (the lane's smokes and tests) loads them on the main thread instead: the headless renderer's mesh, material and texture stores are not thread
# safe in Godot 4.7.2 (servers/rendering/dummy/storage: RID_Owner without THREAD_SAFE; the GLES3 and Vulkan stores are), and the loader threads making
# meshes while the main thread made its own broke the store ("Attempting to initialize the wrong RID", "m" is null, signal 11; David4 smokes, 14 Nov 2026).
# `models`: more body model ids to warm, the player's own (my_character.gd body_model()); the default model is always warmed (NPCs wear it).
# `hairs`: hair style ids to warm (hair_models.gd), the player's own; NPCs wear none.
static func warm(models: Array = [], hairs: Array = []) -> void:
	var paths: Array = [GLB, ARMS_GLB]

	for id in models:
		if not paths.has(BodyModels.glb(str(id))):
			paths.append(BodyModels.glb(str(id)))

	for id in hairs:
		if HairModels.has(str(id)):
			paths.append(HairModels.glb(str(id)))

	for path in paths:
		if not ResourceLoader.exists(path):
			continue

		if headless():
			if not _loaded_here.has(path):
				var t0: int = Time.get_ticks_msec()
				_loaded_here[path] = load(path)
				FreezeWatchScript.printer.line("dynasty body: %s read on the main thread (headless) in %d ms" % [path.get_file(), Time.get_ticks_msec() - t0])
		elif ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ResourceLoader.load_threaded_request(path, "", false)   # one loader task per file (sub-threads: the join hang below)

			if not _warmed.has(path):
				_warmed.append(path)


static var _warmed: Array[String] = []   # the files warm() asked loader threads for


# True while a file warm() asked for is still being read (feature_warm.gd makes its stand-in NPC body after them, so it never waits on one).
static func warm_busy() -> bool:
	for path in _warmed:
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return true

	return false


# The NPCs' own bodies (the trainers', the ghosts') are not warmed with the rest: every one of them read at once on loader threads, with
# sub-threads, right at the welcome froze every windowed join after an import (Lane A, 6 Dec 2026, dev 57443e74: the whole game stopped for
# 20 minutes, the watch thread too, amid those loads and the first shader compiles). They are queued here instead and read one at a time once
# queue_open (the world's first draw done, terrain_client.gd), the one an NPC in sight waits for first (ready_to_make).
static var queue_open: bool = false
static var _queue: Array[String] = []
static var _queue_loading: String = ""


static func warm_later(models: Array) -> void:
	for id in models:
		var path: String = BodyModels.glb(str(id))

		if BodyModels.has(str(id)) and ResourceLoader.exists(path) and not _queue.has(path) and path != _queue_loading:
			_queue.append(path)


# True when the body `model_id` can be made now without the main thread waiting for its file (load_warm); otherwise false, and its file is
# put first in the queue.
static func ready_to_make(model_id: String) -> bool:
	if force_unavailable or headless() or not BodyModels.has(model_id) or _checked.has(model_id):
		return true

	var path: String = BodyModels.glb(model_id)

	if not ResourceLoader.exists(path) or _loaded_here.get(path) != null:
		return true

	var status: int = ResourceLoader.load_threaded_get_status(path)

	if status == ResourceLoader.THREAD_LOAD_LOADED or status == ResourceLoader.THREAD_LOAD_FAILED:
		return true

	if status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE and path != _queue_loading:
		_queue.erase(path)
		_queue.push_front(path)

	return false


# Every frame (npc_view.gd): the next queued body file starts once the last one is read.
static func pump() -> void:
	if not queue_open or headless():
		return

	if _queue_loading != "" and ResourceLoader.load_threaded_get_status(_queue_loading) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return

	_queue_loading = ""

	while not _queue.is_empty():
		var path: String = _queue.pop_front()

		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE and ResourceLoader.load_threaded_request(path, "", false) == OK:
			_queue_loading = path
			FreezeWatchScript.printer.line("dynasty body: reading %s (%d more queued)" % [path.get_file(), _queue.size()])
			return


# The same test ground_material.start_early uses: no window, the dummy renderer.
static func headless() -> bool:
	return DisplayServer.get_name() == "headless"


# The load state of a warmed file as ResourceLoader.load_threaded_get_status gives it; a file warm() read on the main thread (headless) counts as loaded.
static func load_status(path: String) -> int:
	if _loaded_here.get(path) != null:
		return ResourceLoader.THREAD_LOAD_LOADED

	return ResourceLoader.load_threaded_get_status(path)


static func load_warm(path: String) -> Resource:
	if _loaded_here.get(path) != null:
		var got_here: Resource = _loaded_here[path]
		_loaded_here.erase(path)     # taken, as load_threaded_get takes a threaded load: load_status then says what it says in a window
		return got_here

	var status: int = ResourceLoader.load_threaded_get_status(path)

	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS or status == ResourceLoader.THREAD_LOAD_LOADED:
		var got: Resource = ResourceLoader.load_threaded_get(path)

		if got != null:
			return got

	return load(path)


static func available(model_id: String = BodyModels.DEFAULT) -> bool:
	if force_unavailable or not BodyModels.has(model_id):
		return false

	if not _checked.has(model_id):
		_checked[model_id] = false
		var path: String = BodyModels.glb(model_id)

		if ResourceLoader.exists(path):
			var packed: PackedScene = load_warm(path) as PackedScene

			if packed != null:
				var probe: Node = packed.instantiate()
				var clips_in: bool = not probe.find_children("*", "AnimationPlayer", true, false).is_empty() or BodyModels.borrow(model_id) != ""   # a body with no clips of its own plays its donor's (the trainers' bodies)
				var skeletons: Array = probe.find_children("*", "Skeleton3D", true, false)
				var ok: bool = not skeletons.is_empty() and (skeletons[0] as Skeleton3D).find_bone(P + "Hips") >= 0 and not probe.find_children("*", "MeshInstance3D", true, false).is_empty() and clips_in   # the game's bone names, or the mounts and clips find nothing
				probe.free()

				if ok:
					_scenes[model_id] = packed
					_checked[model_id] = true

		if not _checked[model_id]:
			FreezeWatchScript.printer.line("dynasty body: %s is not imported or has no skeleton, mesh or animations: %s this run (run godot --import once)" % [path, "using the previous body" if model_id == BodyModels.DEFAULT else "wearing %s instead" % (BodyModels.stand_in(model_id) if BodyModels.stand_in(model_id) != "" else "the default body")])

	return bool(_checked[model_id])


# `model_id`: the body model to wear (body_models.gd); one that is unknown or not imported wears the default.
func _init(model_id: String = BodyModels.DEFAULT) -> void:
	name = "DynastyBody"
	var stand_in: String = BodyModels.stand_in(model_id)
	model = model_id if available(model_id) else (stand_in if stand_in != "" and available(stand_in) else BodyModels.DEFAULT)   # an NPC's own body not imported yet wears its stand-in

	if not available(model):
		_make_empty()
		return

	# Dave's rig faces +Z; the game faces -Z.
	_model = Node3D.new()
	_model.name = "Model"
	_model.rotation.y = PI
	add_child(_model)
	var inst: Node = (_scenes[model] as PackedScene).instantiate()
	_model.add_child(inst)
	skeleton = inst.find_children("*", "Skeleton3D", true, false)[0]
	body_mesh = inst.find_children("*", "MeshInstance3D", true, false)[0]
	body_mesh.layers |= 1 << 19   # no ground decals on the body (piece_look.gd NO_DECAL_LAYER)
	_wear_albedo()
	var players: Array = inst.find_children("*", "AnimationPlayer", true, false)

	if players.is_empty():   # a body with no clips of its own (available() let it in for its donor's): a player for them
		var made: AnimationPlayer = AnimationPlayer.new()
		made.name = "AnimationPlayer"
		inst.add_child(made)
		players = [made]

	animation_player = players[0]
	Shapes.prewarm(body_mesh.mesh, body_mesh.skin, skeleton)      # the width and face shapes, on a worker thread, ready before an NPC or a slider needs them (dynasty_shapes.gd)
	WornShell.prewarm(body_mesh.mesh, body_mesh.skin, skeleton)   # and the sleeved garments' fitted layers, ready before the first one is worn (worn_shell.gd)
	_build_mounts()
	set_meta("worn_frames", _worn_frames())      # worn clothing (worn_look.gd) hangs on these frames, so nothing is skipped any more (docs/DYNASTY_BODY.md gap 1)
	set_meta("worn_shell", true)                 # and a sleeved garment adds a fitted layer skinned like body_mesh (worn_shell.gd, QA #15)
	_build_animations()
	var b := Breath.new()       # breathing on the still sit frame (dynasty_breath.gd)
	b.name = "Breath"
	b.player = animation_player
	skeleton.add_child(b)
	breath = b
	var legs := LegTurn.new()   # the legs turned toward the travel, the chest kept on the look (dynasty_leg_turn.gd)
	legs.name = "LegTurn"
	legs.player = animation_player
	legs.body = self
	skeleton.add_child(legs)
	leg_turn = legs
	var hold := Grip.new()      # a hand closed on what it holds, instead of the ball fist (dynasty_grip.gd, BugsList 177)
	hold.name = "Grip"
	hold.body = self
	skeleton.add_child(hold)
	grip = hold
	var holder := LogArm.new()   # the right hand on the shoulder log (dynasty_log_arm.gd, QA #143)
	holder.name = "LogArm"
	holder.body = self
	skeleton.add_child(holder)
	log_arm = holder


# A mount on a bone, in the bone's rest frame turned so that its -Z points out along the bone (the fingers) and its +Y points to the front of the body, the same grip the old
# bodies give (assets/character/README.md). The skeleton is in centimetres under a 0.01 scale, so the marker is scaled back up: whatever is parented to it is in metres.
func _mount(bone: String, mount_name: String, offset_m: Vector3, along: Vector3, front: Vector3) -> Marker3D:
	var attachment: BoneAttachment3D = BoneAttachment3D.new()
	attachment.name = "Attach_" + mount_name
	skeleton.add_child(attachment)
	attachment.bone_name = P + bone
	var rest: Basis = skeleton.get_bone_global_rest(skeleton.find_bone(P + bone)).basis.orthonormalized()
	var z: Vector3 = -along.normalized()
	var y: Vector3 = (front - z * front.dot(z)).normalized()
	var x: Vector3 = y.cross(z)
	var wanted: Basis = Basis(x, y, z)
	var marker: Marker3D = Marker3D.new()
	marker.name = mount_name
	marker.transform = Transform3D((rest.inverse() * wanted).scaled(Vector3.ONE * 100.0), (rest.inverse() * (offset_m * 100.0)))
	attachment.add_child(marker)
	return marker


# A mount's transform before dynasty_grip.gd closes the hand: as built, or as set_proportions scaled it back.
func mount_base(marker: Marker3D) -> Transform3D:
	if not _mount_base.has(marker):
		_mount_base[marker] = marker.transform

	return _mount_base[marker]


# The hand bone's own scale from the creator's sliders (dynasty_proportions.gd writes hands / arms on it), 1 with none.
func hand_scale() -> float:
	if proportions == null or (proportions.get("factors") as Dictionary).is_empty():
		return 1.0

	var f: Dictionary = proportions.get("factors")
	return float(f["hands"]) / float(f["arms"])


func _bone_dir(bone: String, child: String) -> Vector3:
	var a: Vector3 = skeleton.get_bone_global_rest(skeleton.find_bone(P + bone)).origin
	var b: Vector3 = skeleton.get_bone_global_rest(skeleton.find_bone(P + child)).origin
	return (b - a).normalized()


# Where a held handle crosses the hand, down from the wrist. Dave's hand mesh runs 0 to 19 cm from the wrist joint (its middle at 13 cm, read from the glb's skin weights).
# 7 cm put the handle across the wrist, above the hanging hand, so the axe seemed to float by the hip (PC shot 5 Nov, axe_right.png). 11 cm is where the fingers meet the
# palm; the hand has no finger bones, so it cannot close round the handle, but the handle now runs through it.
const GRIP_FROM_WRIST_M := 0.11
# And off the hand's line onto the palm (Dave, 27 Nov 2026: "the tools should be on the inside of the hand on the palm. same orientation"). Read from the glb's skin: the
# palm faces the hand bone's rest +Z, its skin 3.5 to 4.5 cm off the bone's line at the grip, so a handle (about 1.5 cm thick) centred 5 cm off lies on the palm.
const GRIP_PALM_M := 0.05
const GRIP_BONE := Grip.GRIP_BONE   # P + side + this: the bone each hand mount hangs on (dynasty_grip.gd)


func _build_mounts() -> void:
	# Fingers point along the forearm; the grip is GRIP_FROM_WRIST_M into the hand, and the front is model +Z. Offsets are given in model space, turned by `rest` inside _mount.
	var front: Vector3 = Vector3(0.0, 0.0, 1.0)
	var right_dir: Vector3 = _bone_dir("RightForeArm", "RightHand")
	var left_dir: Vector3 = _bone_dir("LeftForeArm", "LeftHand")
	# Each hand mount hangs on a bone of its own under the hand (GRIP_BONE, at the wrist, no turn of its own): dynasty_grip.gd draws the hand shorter while it
	# holds and undoes that scale on this bone, so the mount never carries it, even when code reads the hand before the frame's modifiers ran (player_view follow_hand).
	for side in ["Right", "Left"]:
		if skeleton.find_bone(P + side + GRIP_BONE) < 0:
			var grip_bone: int = skeleton.get_bone_count()
			skeleton.add_bone(P + side + GRIP_BONE)
			skeleton.set_bone_parent(grip_bone, skeleton.find_bone(P + side + "Hand"))
			skeleton.set_bone_rest(grip_bone, Transform3D.IDENTITY)

	skeleton.force_update_all_bone_transforms()   # the new bones' global rests are read at once (_mount)

	var right_palm: Vector3 = skeleton.get_bone_global_rest(skeleton.find_bone(P + "RightHand")).basis.z.normalized()
	var left_palm: Vector3 = skeleton.get_bone_global_rest(skeleton.find_bone(P + "LeftHand")).basis.z.normalized()
	hand_mount_r = _mount("Right" + GRIP_BONE, "HandMount_R", right_dir * GRIP_FROM_WRIST_M + right_palm * GRIP_PALM_M, right_dir, front)
	hand_mount_l = _mount("Left" + GRIP_BONE, "HandMount_L", left_dir * GRIP_FROM_WRIST_M + left_palm * GRIP_PALM_M, left_dir, front)
	head_mount = _mount("Head", "HeadMount", Vector3(0.0, 0.1, 0.0), Vector3(0.0, -1.0, 0.0), front)

	for marker in [hand_mount_r, hand_mount_l, head_mount]:   # as built, before dynasty_grip.gd or set_proportions turns them
		_mount_rest[marker] = marker.transform
		_mount_base[marker] = marker.transform


# Worn clothing on Dave's body (Kathreen, 3 Nov 2026; docs/DYNASTY_BODY.md gap 1). worn_look.gd writes its pieces in the old ragdoll's bone frames: every frame upright and
# square to the body (X right, Y up, Z back, the body facing -Z) at that body's joints, limbs hanging along -Y. Here each old bone gets one of Dave's bones and a frame under it:
# the same axes in the game's facing (Dave's rig faces +Z, so game X and Z are his -X and -Z), down the bone for a limb, standing at the old joint's place on his body, and
# stretched along the limb by his length over the old one, so a sleeve or a legging ends at his elbow or knee. In centimetres like the skeleton: the pieces stay in metres.
# Widths are left at 1: his chest, hips, thighs, shins, arms and head measure within a centimetre or two of the pieces' sizes (measured from the glb's rest mesh).
# old bone: [Dave's bone, "limb" (down the bone to the named child), "after" (on along the line from the named parent: his hands have no finger bones) or "upright",
# that bone, the old body's length of the limb in metres (0: no stretch)].
const WORN_BONES := {
	"hips": ["Hips", "upright", "", 0.0], "chest": ["Spine1", "upright", "", 0.0], "head": ["Head", "upright", "", 0.0],
	"arm_r": ["RightArm", "limb", "RightForeArm", 0.29], "forearm_r": ["RightForeArm", "limb", "RightHand", 0.26], "hand_r": ["RightHand", "after", "RightForeArm", 0.0],
	"arm_l": ["LeftArm", "limb", "LeftForeArm", 0.29], "forearm_l": ["LeftForeArm", "limb", "LeftHand", 0.26], "hand_l": ["LeftHand", "after", "LeftForeArm", 0.0],
	"thigh_r": ["RightUpLeg", "limb", "RightLeg", 0.45], "shin_r": ["RightLeg", "limb", "RightFoot", 0.4], "foot_r": ["RightFoot", "upright", "", 0.0],
	"thigh_l": ["LeftUpLeg", "limb", "LeftLeg", 0.45], "shin_l": ["LeftLeg", "limb", "LeftFoot", 0.4], "foot_l": ["LeftFoot", "upright", "", 0.0],
}


func _worn_frames() -> Dictionary:
	var frames: Dictionary = {}
	var back: Vector3 = Vector3(0.0, 0.0, -1.0)        # the game's +Z (the back of the body) in Dave's rig
	var upright: Basis = Basis(Vector3(-1.0, 0.0, 0.0), Vector3.UP, back)
	var neck: Vector3 = _rest_origin("Neck")
	var top: Vector3 = _rest_origin("HeadTop_End")

	for old in WORN_BONES:
		var row: Array = WORN_BONES[old]
		var index: int = skeleton.find_bone(P + str(row[0]))

		if index < 0:
			continue

		var rest: Transform3D = skeleton.get_bone_global_rest(index)
		rest.basis = rest.basis.orthonormalized()
		var axes: Basis = upright
		var at: Vector3 = rest.origin
		var stretch: float = 1.0

		if str(row[1]) != "upright" and skeleton.find_bone(P + str(row[2])) >= 0:
			var along: Vector3 = (_rest_origin(str(row[2])) - rest.origin) if str(row[1]) == "limb" else (rest.origin - _rest_origin(str(row[2])))
			var y: Vector3 = -along.normalized()
			var z: Vector3 = (back - y * back.dot(y)).normalized()
			axes = Basis(y.cross(z), y, z)

			if float(row[3]) > 0.0:
				stretch = along.length() / 100.0 / float(row[3])

		match old:
			"chest":
				at = Vector3(neck.x, neck.y - 22.0, neck.z - back.z * 100.0 * BodyModels.worn_torso_forward(model))        # the old chest joint stood 22 cm under the neck: the collar of a tunic lands at his neck
			"hips":
				at.z -= back.z * 100.0 * BodyModels.worn_torso_forward(model)      # a body whose spine is set back in it (body_models.gd worn_torso_forward)
			"head":
				at = Vector3(rest.origin.x, top.y - 24.0, rest.origin.z)      # the old head's top was 27 cm over its joint; 24 here so a hood shell covers his crown in the idle pose, where his head dips
			"foot_r", "foot_l":
				at = Vector3(rest.origin.x, 5.0, rest.origin.z)    # the old ankle was 5 cm up; his is higher, so the sole of a boot would float

		var frame: Transform3D = Transform3D(Basis(axes.x * 100.0, axes.y * 100.0 * stretch, axes.z * 100.0), at)
		frames[old] = [P + str(row[0]), rest.affine_inverse() * frame]

	return frames


# A model's own recoloured texture (body_models.gd "albedo"), on this body's own copy of the material; dress() then tints that copy's copy.
func _wear_albedo() -> void:
	var path: String = BodyModels.albedo(model)
	var painted: Material = body_mesh.get_active_material(0)

	if path == "" or not (painted is BaseMaterial3D) or not ResourceLoader.exists(path):
		return

	var recoloured: BaseMaterial3D = painted.duplicate() as BaseMaterial3D
	recoloured.albedo_texture = load(path) as Texture2D
	body_mesh.set_surface_override_material(0, recoloured)


func _rest_origin(bone: String) -> Vector3:
	var index: int = skeleton.find_bone(P + bone)
	return skeleton.get_bone_global_rest(index).origin if index >= 0 else Vector3.ZERO


# The game's names and the file's own names, shared by every body of this model. Hips travel is taken out of every clip (the game moves the body), see _clip.
# They are made once per model per run (CLIP_MAP with the torch, bow and shield copies). In a window the
# first body hands the making to a worker thread (Lane A Low route 26 Nov 2026: 143 clips took 276 ms on the main thread in the join's first-body
# frame); that body and any made meanwhile wear the clips a frame or a few later, in _process (_clips_later). Headless runs, the picture tools
# and the menus (clips_on_worker off) make them here, as before.
func _build_animations() -> void:
	if not _libraries.has(model) and not _library_jobs.has(model) and not (clips_on_worker and _failed.has(model)):
		var lists: Array = animation_player.get_animation_library_list()
		var own: Dictionary = {}       # clip name -> its source Animation, on this rig

		if not lists.is_empty():
			var own_library: AnimationLibrary = animation_player.get_animation_library(lists[0])

			for clip in own_library.get_animation_list():
				own[String(clip)] = own_library.get_animation(clip)

		var root: Node = animation_player.get_node_or_null(animation_player.root_node)

		if BodyModels.borrow_all(model):
			own.clear()      # its file's clips were only a rig check (body_models.gd "borrow_all"): every clip comes from the donor

		_borrow_clips(own, model, skeleton, String(root.get_path_to(skeleton)) if root != null else "")
		_extra_clips(own, skeleton, String(root.get_path_to(skeleton)) if root != null else "")

		if not clips_on_worker:
			var t0: int = Time.get_ticks_msec()
			_libraries[model] = _make_library(own, skeleton, BodyModels.clips(model))
			FreezeWatchScript.printer.line("dynasty body: %s clips for %s made in %d ms" % [_libraries[model].get_animation_list().size(), model, Time.get_ticks_msec() - t0])
		else:
			_start_library(model, own, _rest_copy(skeleton), BodyModels.clips(model))   # the worker reads only bone rests, from its own copy: the body's skeleton is animated on the main thread meanwhile

	if clips_on_worker and _failed.has(model):
		return   # its worker made nothing (the error was printed once): the file's own clips stay on

	if not _libraries.has(model):
		animation_player.stop()   # nothing of the file's own plays meanwhile (its clips travel the hips)
		_clips_later = true
		set_process(true)
		return

	_wear_library()


# Started from a static function, so the worker's Callable holds no body (one freed meanwhile is no matter).
static func _start_library(model_id: String, own: Dictionary, rests: Skeleton3D, swap: Dictionary) -> void:
	var out: Array = []
	var job: int = WorkerThreadPool.add_task(_fill_library.bind(own, rests, swap, out), true, "dynasty body clips")   # high priority: every body of this model waits on it, and the join's ground work fills the pool
	_library_jobs[model_id] = {"job": job, "out": out, "rests": rests, "since": Time.get_ticks_msec()}


# On the worker: the library, handed back in `out` (read on the main thread only after the task has finished).
static func _fill_library(own: Dictionary, rests: Skeleton3D, swap: Dictionary, out: Array) -> void:
	out.append(_make_library(own, rests, swap))


# Waits for any clip worker still running and takes its clips (the game's exit, terrain_client.gd _exit_tree): no task outlives the program and no bone
# copy is left over.
static func finish_clips() -> void:
	for model_id in _library_jobs.keys():
		_finish_library(model_id)


# True once the clips of `model_id` are made: no worker is making them (made, or never started).
static func clips_ready(model_id: String) -> bool:
	return not _library_jobs.has(model_id) or WorkerThreadPool.is_task_completed(int(_library_jobs[model_id]["job"]))


# Takes the worker's finished clips into _libraries (waiting only if it has not finished).
static func _finish_library(model_id: String) -> void:
	if not _library_jobs.has(model_id):
		return

	var row: Dictionary = _library_jobs[model_id]
	WorkerThreadPool.wait_for_task_completion(int(row["job"]))
	_library_jobs.erase(model_id)
	(row["rests"] as Skeleton3D).free()
	var out: Array = row["out"]

	if out.is_empty() or out[0] == null:
		push_error("dynasty body: the clip worker for %s made nothing" % model_id)
		_failed[model_id] = true   # no retry for every later body of this model
		return

	_libraries[model_id] = out[0]
	FreezeWatchScript.printer.line("dynasty body: %s clips for %s made on a worker, in %d ms" % [(out[0] as AnimationLibrary).get_animation_list().size(), model_id, Time.get_ticks_msec() - int(row["since"])])


func _wear_library() -> void:
	_clips_later = false

	for library_name in animation_player.get_animation_library_list():
		animation_player.remove_animation_library(library_name)

	animation_player.add_animation_library("", _libraries[model])
	animation_player.play("idle")


# A bare skeleton with `skel`'s bone names and rests, for a worker thread to read (_make_library reads only find_bone and get_bone_rest).
static func _rest_copy(skel: Skeleton3D) -> Skeleton3D:
	var copy: Skeleton3D = Skeleton3D.new()

	for i in range(skel.get_bone_count()):
		copy.add_bone(skel.get_bone_name(i))
		copy.set_bone_rest(i, skel.get_bone_rest(i))

	return copy


# The game's library from the file's own clips (`own`: clip name -> Animation, only read) and `skel`'s bone rests. `swap`: game name -> the model's own
# clip to cut it from instead of CLIP_MAP's (body_models.gd "clips"). Static and touching no node in the tree, so it runs on a worker thread.
static func _make_library(own: Dictionary, skel: Skeleton3D, swap: Dictionary = {}) -> AnimationLibrary:
	var library: AnimationLibrary = AnimationLibrary.new()

	for clip in own:
		library.add_animation(clip, _clip(own[clip], 0.0, -1.0, true, 1.0))

	for game_name in CLIP_MAP:
		var row: Array = _row(game_name, swap)
		var source: String = str(row[0])

		if not own.has(source):
			continue        # a model whose file lacks the clip: the game's name is left out, play() skips it

		var made: Animation = _clip(own[source], float(row[1]), float(row[2]), bool(row[3]), float(row[4]), row[5] if row.size() > 5 else [])

		if game_name == "crawl" or game_name == "crawl_back":
			_lower_hips(made, CRAWL_DROP_CM)

		if game_name in REVERSED_CLIPS and not swap.has(game_name):     # a model's own backward clip plays as it is
			made = _reversed(made)
		elif game_name == "prone":
			_hold_first(made)
			_lower_hips(made, PRONE_DROP_CM)

		if game_name == "sit":
			_hold_first(made)
			_ground_sit(made, own.get("Idle", made), skel)
		elif game_name == "sit_chair":
			_hold_first(made)
		elif game_name == "ride":
			_hold_first(made)
			_ride_aim(made, skel)
		elif game_name == "fall" or game_name == "idle" or game_name == "carry_idle":
			_hold_first(made, false)   # held whole, head too: the air pose; Idle's first frame (QA #15)

		library.add_animation(game_name, made)

		# Carrying a torch in the left hand (Dave's infographic, 6 Nov 2026): the same gait with the left arm held up in the carry pose; the legs, the body and the
		# right arm keep the clip, so the right arm still swings opposite the legs.
		if game_name in TORCH_CARRY_CLIPS:
			var carry: Animation = made.duplicate(true)
			_torch_carry(carry, skel)
			library.add_animation(game_name + "_torch", carry)

		# The bow raised and drawn (protocol 162, other players' archers looked idle): the same gait, both arms held in the aim.
		if game_name in BOW_AIM_CLIPS:
			for pose in ["bow_raised", "bow_drawn"]:
				var aim: Animation = made.duplicate(true)
				_bow_aim(aim, skel, pose == "bow_drawn")
				library.add_animation(game_name + "_" + pose, aim)

		# The shield raised (B held, the more byte's shield flag): the same gait, the left forearm across before the chest (Lane A S3, 23 Nov 2026: it hung at the hip).
		if game_name in SHIELD_UP_CLIPS:
			var guard: Animation = made.duplicate(true)
			_shield_up(guard, skel)
			library.add_animation(game_name + "_shield_up", guard)

	return library


# CLIP_MAP's row for `game_name`, or the model's own (`swap`, body_models.gd "clips"): a whole row, or a clip name keeping CLIP_MAP's cut and timing.
static func _row(game_name: String, swap: Dictionary) -> Array:
	var row: Array = CLIP_MAP[game_name]
	var mine: Variant = swap.get(game_name)

	if mine is Array:
		return mine

	if mine is String:
		return [mine] + row.slice(1)

	return row


# A model with a "borrow" row (body_models.gd; Dave 28 Nov 2026 of Slayer Steve: "transplant the moves into him. they should be the same hooks"): every source clip
# the game plays that its own file lacks is taken from the other model's file and carried onto this rig (_transplant), added to `own` under its own name. Main thread.
# `skel_path`: the skeleton's path from the player's root, for a body with no clips of its own to read it from.
static func _borrow_clips(own: Dictionary, model_id: String, skel: Skeleton3D, skel_path: String = "") -> void:
	var donor: String = BodyModels.borrow(model_id)

	if donor == "" or donor == model_id or not available(donor) or (own.is_empty() and skel_path == ""):
		return

	var swap: Dictionary = BodyModels.clips(model_id)
	var wanted: Array = []

	for game_name in CLIP_MAP:
		var source: String = str(_row(game_name, swap)[0])

		if not own.has(source) and not wanted.has(source):
			wanted.append(source)

	if not own.has("Idle"):
		wanted.append("Idle")      # the ground sit is shaped from Idle (_ground_sit)

	var prefix: String = skel_path      # this file's skeleton path, as its own clips name it (or as its player reaches it, with none)

	for t in range((own.values()[0] as Animation).get_track_count() if not own.is_empty() else 0):
		var path: String = String((own.values()[0] as Animation).track_get_path(t))

		if path.contains(":" + P):
			prefix = path.get_slice(":", 0)
			break

	if prefix == "":
		return
	var inst: Node = (_scenes[donor] as PackedScene).instantiate()
	var from: Skeleton3D = inst.find_children("*", "Skeleton3D", true, false)[0]
	var player: AnimationPlayer = inst.find_children("*", "AnimationPlayer", true, false)[0]

	for source in wanted:
		if player.has_animation(source):
			own[source] = _transplant(player.get_animation(source), from, skel, prefix)

	inst.free()


# Clips that come in their own files on Body A's rig (QA #58's directional gaits: one clip each, no mesh), for every body: carried onto its rig as a borrowed clip
# is. A missing file is skipped (its game name is then left out and the old way plays: avatar_driver.gd gait_dir_clip).
const EXTRA_CLIPS := {"Walk_Backward": "Walk_Back.glb", "Walk_Left": "Walk_Left.glb", "Walk_Right": "Walk_Right.glb", "Run_Back": "Run_Back.glb", "Run_Left": "Run_Left.glb", "Run_Right": "Run_Right.glb"}
const EXTRA_CLIPS_DIR := "res://assets/character/Clips/"
static var _extra_scenes: Dictionary = {}       # file -> PackedScene, loaded once per run


static func _extra_clips(own: Dictionary, skel: Skeleton3D, skel_path: String = "") -> void:
	var prefix: String = skel_path

	for t in range((own.values()[0] as Animation).get_track_count() if not own.is_empty() else 0):
		var path: String = String((own.values()[0] as Animation).track_get_path(t))

		if path.contains(":" + P):
			prefix = path.get_slice(":", 0)
			break

	if prefix == "":
		return

	for source in EXTRA_CLIPS:
		var file: String = EXTRA_CLIPS_DIR + str(EXTRA_CLIPS[source])

		if own.has(source) or not ResourceLoader.exists(file):
			continue

		if not _extra_scenes.has(file):
			_extra_scenes[file] = load(file)

		var inst: Node = (_extra_scenes[file] as PackedScene).instantiate()
		var from: Array = inst.find_children("*", "Skeleton3D", true, false)
		var player: Array = inst.find_children("*", "AnimationPlayer", true, false)

		if not from.is_empty() and not player.is_empty() and (player[0] as AnimationPlayer).has_animation(source):
			own[source] = _transplant((player[0] as AnimationPlayer).get_animation(source), from[0], skel, prefix)

		inst.free()


# `src` (on the `from` rig) carried onto the `to` rig, whose skeleton the clips name `prefix`. Each bone keeps its turn away from its own rest: to's rest * from's rest
# inverse * the key, so a bone whose rest leans differently (his feet and toes, 11 to 26 degrees) keeps its own lean. The hips travel is scaled by the hips' rest
# heights (his 0.82 of body_1's); every other bone keeps its own length (its position keys become its rest).
static func _transplant(src: Animation, from: Skeleton3D, to: Skeleton3D, prefix: String) -> Animation:
	var out: Animation = src.duplicate(true)
	var hips_from: int = from.find_bone(P + "Hips")
	var hips_to: int = to.find_bone(P + "Hips")
	var hips_scale: float = 1.0

	if hips_from >= 0 and hips_to >= 0 and from.get_bone_rest(hips_from).origin.length() > 0.0001:
		hips_scale = to.get_bone_rest(hips_to).origin.length() / from.get_bone_rest(hips_from).origin.length()

	for t in range(out.get_track_count() - 1, -1, -1):
		var bone: String = String(out.track_get_path(t)).get_slice(":", 1)
		var fi: int = from.find_bone(bone)
		var ti: int = to.find_bone(bone)

		if fi < 0 or ti < 0:
			out.remove_track(t)      # not a bone both rigs have (or a node track): left out, so nothing else moves
			continue

		out.track_set_path(t, NodePath(prefix + ":" + bone))

		var type: int = out.track_get_type(t)

		if type == Animation.TYPE_ROTATION_3D:
			var turn: Quaternion = to.get_bone_rest(ti).basis.get_rotation_quaternion() * from.get_bone_rest(fi).basis.get_rotation_quaternion().inverse()

			for k in range(out.track_get_key_count(t)):
				out.track_set_key_value(t, k, (turn * (out.track_get_key_value(t, k) as Quaternion)).normalized())
		elif type == Animation.TYPE_POSITION_3D:
			for k in range(out.track_get_key_count(t)):
				out.track_set_key_value(t, k, (out.track_get_key_value(t, k) as Vector3) * hips_scale if ti == hips_to else to.get_bone_rest(ti).origin)

	return out


# A copy of `src` between `from` and `to` seconds, its time multiplied by `retime`, looping or not. The hips travel on the ground is replaced by its deviation from a straight line, so
# a clip with root motion stays on the spot and a loop stays a loop.
static func _clip(src: Animation, from: float, to: float, loop: bool, retime: float, shape: Array = []) -> Animation:
	var end: float = src.length if to < 0.0 else minf(to, src.length)
	var out: Animation = Animation.new()
	out.length = maxf((end - from) * retime, 0.05)

	# `shape` = [impact in the source, new length, new impact time]: the time before the impact and the time after it are scaled separately.
	var impact: float = float(shape[0]) if shape.size() == 3 else -1.0
	var first_scale: float = 1.0
	var second_scale: float = 1.0

	if impact > 0.0:
		first_scale = float(shape[2]) / (impact - from)
		second_scale = (float(shape[1]) - float(shape[2])) / maxf(end - impact, 0.01)
		out.length = float(shape[1])
	out.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE

	for t in range(src.get_track_count()):
		var type: int = src.track_get_type(t)

		if type != Animation.TYPE_POSITION_3D and type != Animation.TYPE_ROTATION_3D and type != Animation.TYPE_SCALE_3D:
			continue

		var track: int = out.add_track(type)
		out.track_set_path(track, src.track_get_path(t))
		var times: Array = [from]

		if impact > 0.0:
			times.append(impact)

		for k in range(src.track_get_key_count(t)):
			var kt: float = src.track_get_key_time(t, k)

			if kt > from + 0.0001 and kt < end - 0.0001:
				times.append(kt)

		times.append(end)
		var hips: bool = type == Animation.TYPE_POSITION_3D and String(src.track_get_path(t)).ends_with(P + "Hips")
		var first: Vector3 = Vector3.ZERO
		var last: Vector3 = Vector3.ZERO

		if hips:
			first = src.position_track_interpolate(t, from)
			last = src.position_track_interpolate(t, end)

		for kt in times:
			var when: float = (float(kt) - from) * retime

			if impact > 0.0:
				when = (float(kt) - from) * first_scale if float(kt) <= impact else float(shape[2]) + (float(kt) - impact) * second_scale

			if type == Animation.TYPE_POSITION_3D:
				var p: Vector3 = src.position_track_interpolate(t, float(kt))

				if hips and end > from:
					var f: float = (float(kt) - from) / (end - from)
					var line: Vector3 = first.lerp(last, f)
					p.x -= line.x
					p.z -= line.z

				out.position_track_insert_key(track, when, p)
			elif type == Animation.TYPE_ROTATION_3D:
				out.rotation_track_insert_key(track, when, src.rotation_track_interpolate(t, float(kt)))
			else:
				out.scale_track_insert_key(track, when, src.scale_track_interpolate(t, float(kt)))

	return out


# A copy of `anim` played backwards: every key at time t moves to length - t (the hips travel was already taken out by _clip, so the copy stays on the spot; a hand
# planted on the ground then moves forward under the body, as it must going backwards).
static func _reversed(anim: Animation) -> Animation:
	var out: Animation = Animation.new()
	out.length = anim.length
	out.loop_mode = anim.loop_mode

	for t in range(anim.get_track_count()):
		var type: int = anim.track_get_type(t)
		var track: int = out.add_track(type)
		out.track_set_path(track, anim.track_get_path(t))

		for k in range(anim.track_get_key_count(t)):
			var when: float = anim.length - anim.track_get_key_time(t, k)

			if type == Animation.TYPE_POSITION_3D:
				out.position_track_insert_key(track, when, anim.track_get_key_value(t, k))
			elif type == Animation.TYPE_ROTATION_3D:
				out.rotation_track_insert_key(track, when, anim.track_get_key_value(t, k))
			else:
				out.scale_track_insert_key(track, when, anim.track_get_key_value(t, k))   # _clip makes only position, rotation and scale tracks

	return out


# Turns the chair clip into sitting cross-legged on the ground (Dave QA BUG-020: X sat him as if on a chair). Dave's set has no floor-sit clip, so the chair pose is changed in place:
# the hips drop to about 14 cm off the ground, each thigh swings out sideways (the model faces +Z, its right is -X) and each shin folds back under the other leg. The turns are
# made in the parent bone's frame, which for this Mixamo rig is close to the model's own axes. Angles are a first guess, not yet seen in the game: rate by picture (--shot-stance=sit).
const SIT_THIGH_OUT_DEG := 85.0      # tools/sit_pose_sim.py (offline, from the glb): 85 and a fold of 85 put the knees out at the sides 10 cm up and the feet crossed under them, toes on the ground
const SIT_SHIN_FOLD_DEG := 85.0      # 135 lifted the feet 41 cm off the ground (picture 4 Nov), 50 pushed them below it
const SIT_HIPS_M := 0.14
const SIT_PELVIS_BACK_DEG := 3.0      # the chair clip tips the pelvis forward (the picture of #315: torso bent over at the hips): the Hips turn back this much and the thighs turn the other way, so the legs stay where they were
const SIT_SPINE_BACK_DEG := 0.3       # each of Spine, Spine1 and Spine2 leans back this much more (3 until 5 Nov; now about 8 degrees further forward in all, so the hands reach the knees)


# The chair clip is not still: over its 10.7 s the hips turn up to 28 degrees, the spine 31 and the thighs 25 (shifting on the chair, leaning to a desk). With the legs swung out for
# the ground sit those turns became a lunge with the body off the ground (PC shot 5 Nov, main 60eadc63, read at a random time in the loop). The ground sit holds the clip's first
# frame (the one tools/sit_pose_sim.py and tools/body_pose_shot.gd checked) on every key; only the neck and head keep half of their motion, so he still looks about.
const SIT_LOOK_KEEP := 0.5


# The hips moved down `cm` centimetres (the skeleton is in centimetres) in every key: a held pose that sits above the ground put on it.
static func _lower_hips(anim: Animation, cm: float) -> void:
	for t in range(anim.get_track_count()):
		if anim.track_get_type(t) == Animation.TYPE_POSITION_3D and String(anim.track_get_path(t)).ends_with(P + "Hips"):
			for k in range(anim.track_get_key_count(t)):
				anim.track_set_key_value(t, k, (anim.track_get_key_value(t, k) as Vector3) - Vector3(0.0, cm, 0.0))


static func _hold_first(anim: Animation, keep_look: bool = true) -> void:
	for t in range(anim.get_track_count()):
		if anim.track_get_key_count(t) < 2:
			continue

		var bone: String = String(anim.track_get_path(t)).get_slice(":", 1)
		var first: Variant = anim.track_get_key_value(t, 0)
		var look: bool = keep_look and anim.track_get_type(t) == Animation.TYPE_ROTATION_3D and (bone == P + "Neck" or bone == P + "Head")

		for k in range(1, anim.track_get_key_count(t)):
			var v: Variant = (first as Quaternion).slerp(anim.track_get_key_value(t, k) as Quaternion, SIT_LOOK_KEEP) if look else first
			anim.track_set_key_value(t, k, v)


static func _ground_sit(anim: Animation, idle: Animation, skel: Skeleton3D = null) -> void:
	for t in range(anim.get_track_count()):
		var path: String = String(anim.track_get_path(t))
		var type: int = anim.track_get_type(t)

		if type == Animation.TYPE_POSITION_3D and path.ends_with(P + "Hips"):
			for k in range(anim.track_get_key_count(t)):
				var v: Vector3 = anim.track_get_key_value(t, k)
				v.y = SIT_HIPS_M * 100.0       # the skeleton is in centimetres
				anim.track_set_key_value(t, k, v)

			continue

		if type != Animation.TYPE_ROTATION_3D:
			continue

		# Arms hang as in the standing idle, not reaching down to the chair's desk or knees (the #315 picture: the left hand on the ground).
		if "Arm" in path.get_file() or "Shoulder" in path.get_file() or "Hand" in path.get_file():
			var idle_track: int = idle.find_track(anim.track_get_path(t), Animation.TYPE_ROTATION_3D)

			if idle_track >= 0:
				var hang: Quaternion = idle.track_get_key_value(idle_track, 0)

				for k in range(anim.track_get_key_count(t)):
					anim.track_set_key_value(t, k, hang)

			continue

		var pelvis: Quaternion = Quaternion(Vector3.RIGHT, deg_to_rad(-SIT_PELVIS_BACK_DEG))

		if path.ends_with(P + "Hips"):
			for k in range(anim.track_get_key_count(t)):
				anim.track_set_key_value(t, k, (anim.track_get_key_value(t, k) as Quaternion) * pelvis)

			continue

		if path.ends_with(P + "Spine") or path.ends_with(P + "Spine1") or path.ends_with(P + "Spine2"):
			var back: Quaternion = Quaternion(Vector3.RIGHT, deg_to_rad(-SIT_SPINE_BACK_DEG))

			for k in range(anim.track_get_key_count(t)):
				anim.track_set_key_value(t, k, (anim.track_get_key_value(t, k) as Quaternion) * back)

			continue

		var extra: Quaternion = Quaternion.IDENTITY
		var right: bool = path.ends_with(P + "RightUpLeg") or path.ends_with(P + "RightLeg")

		if path.ends_with("UpLeg"):
			extra = Quaternion(Vector3.UP, deg_to_rad(-SIT_THIGH_OUT_DEG if right else SIT_THIGH_OUT_DEG))
		elif path.ends_with("Leg"):
			extra = Quaternion(Vector3.RIGHT, deg_to_rad(SIT_SHIN_FOLD_DEG))
		else:
			continue

		for k in range(anim.track_get_key_count(t)):
			var q: Quaternion = anim.track_get_key_value(t, k)
			anim.track_set_key_value(t, k, (pelvis.inverse() * extra * q) if path.ends_with("UpLeg") else (q * extra))

	_sit_aim(anim, skel)


# Cross-legged with the hands on the knees (PC shot 5 Nov, main 3e22bde4: the thighs turned 85 degrees out put the knees straight out at the sides, level with the hips,
# so from the side the legs were one round shape and the hands hung in the air). Each thigh is now aimed forward and out, each shin across under the other leg (the left
# one behind, the right one in front), the spine leans forward a little and each arm reaches its knee by two-bone IK. Directions are in the skeleton's space (left +X,
# up +Y, front +Z), worked out on the clip's first key (the sit holds one frame). Checked offline with the same maths on the glb: knees 0.23 m out and 0.2 m forward,
# 9 cm up; feet crossed under the other knee, 7 cm up; hands 9 cm over the knees (tools/sit_pose_sim.py --ik).
const SIT_KNEE_DIR := Vector3(0.62, 0.0, 0.78)        # the left thigh (x mirrored for the right)
const SIT_SHIN_DIR := Vector3(-0.95, -0.04, 0.0)      # the left shin, across to the right; z per side below
const SIT_SHIN_Z := [-0.08, 0.12]                     # left shin a little back, right shin a little forward, so they cross without meeting
const SIT_HAND_OVER_KNEE := Vector3(-0.03, 0.06, -0.03)    # metres from the knee joint, x toward the middle (mirrored)
const SIT_ELBOW_POLE := Vector3(1.0, 0.0, -0.6)       # elbows out and back (x mirrored)


static func _sit_aim(anim: Animation, skel: Skeleton3D) -> void:
	if skel == null:
		return

	for side in ["Left", "Right"]:
		var s: float = 1.0 if side == "Left" else -1.0
		_aim_bone(anim, skel, ["Hips", side + "UpLeg"], side + "Leg", Vector3(SIT_KNEE_DIR.x * s, SIT_KNEE_DIR.y, SIT_KNEE_DIR.z))
		_aim_bone(anim, skel, ["Hips", side + "UpLeg", side + "Leg"], side + "Foot", Vector3(SIT_SHIN_DIR.x * s, SIT_SHIN_DIR.y, float(SIT_SHIN_Z[0 if side == "Left" else 1])))

	for side in ["Left", "Right"]:
		var s: float = 1.0 if side == "Left" else -1.0
		var knee: Vector3 = _joint(anim, skel, ["Hips", side + "UpLeg", side + "Leg"])
		var hand_at: Vector3 = knee + Vector3(SIT_HAND_OVER_KNEE.x * s, SIT_HAND_OVER_KNEE.y, SIT_HAND_OVER_KNEE.z) * 100.0      # the skeleton is in centimetres
		var chain: Array = ["Hips", "Spine", "Spine1", "Spine2", side + "Shoulder", side + "Arm"]
		var shoulder: Vector3 = _joint(anim, skel, chain)
		var upper: float = _offset(anim, skel, side + "ForeArm").length()
		var lower: float = _offset(anim, skel, side + "Hand").length()
		var to_hand: Vector3 = hand_at - shoulder
		var reach: float = minf(to_hand.length(), upper + lower - 0.01)
		var along: Vector3 = to_hand.normalized()
		var bend: float = acos(clampf((upper * upper + reach * reach - lower * lower) / (2.0 * upper * maxf(reach, 0.01)), -1.0, 1.0))
		var pole: Vector3 = Vector3(SIT_ELBOW_POLE.x * s, SIT_ELBOW_POLE.y, SIT_ELBOW_POLE.z)
		var out: Vector3 = (pole - along * pole.dot(along)).normalized()
		var elbow_dir: Vector3 = along * cos(bend) + out * sin(bend)
		_aim_bone(anim, skel, chain, side + "ForeArm", elbow_dir)
		var elbow: Vector3 = shoulder + elbow_dir * upper
		_aim_bone(anim, skel, chain + [side + "ForeArm"], side + "Hand", (shoulder + along * reach - elbow).normalized())


# Astride (G1 riding): each thigh out, a little down and forward round the animal's barrel, each shin down, a little out and back, the feet
# under the knees; the two sides mirror each other. Skeleton space: left +X, up +Y, front +Z (as _sit_aim). The thigh puts the knee about
# 0.29 m out from the middle and 0.12 m under the hips (Lane B pictures on #2842, 23 Dec: at 0.22 m out and 0.17 m down the thighs sank into
# a donkey's back and the knees did not show out), clear of a barrel about 0.55 m across.
const RIDE_THIGH_DIR := Vector3(0.9, -0.3, 0.4)
const RIDE_SHIN_DIR := Vector3(0.1, -0.95, -0.28)
const RIDE_FOOT_DIR := Vector3(0.05, -0.35, 0.94)    # the foot level and forward, as in a stirrup
const RIDE_HAND_AT := Vector3(0.12, 0.22, 0.32)      # each hand on the reins: metres from the hips joint (x out, mirrored), over the pommel
const RIDE_ELBOW_POLE := Vector3(0.6, -0.4, -1.0)    # elbows down and back by the body (x mirrored)


static func _ride_aim(anim: Animation, skel: Skeleton3D) -> void:
	if skel == null:
		return

	for side in ["Left", "Right"]:
		var s: float = 1.0 if side == "Left" else -1.0
		_aim_bone(anim, skel, ["Hips", side + "UpLeg"], side + "Leg", Vector3(RIDE_THIGH_DIR.x * s, RIDE_THIGH_DIR.y, RIDE_THIGH_DIR.z))
		_aim_bone(anim, skel, ["Hips", side + "UpLeg", side + "Leg"], side + "Foot", Vector3(RIDE_SHIN_DIR.x * s, RIDE_SHIN_DIR.y, RIDE_SHIN_DIR.z))
		_aim_bone(anim, skel, ["Hips", side + "UpLeg", side + "Leg", side + "Foot"], side + "ToeBase", Vector3(RIDE_FOOT_DIR.x * s, RIDE_FOOT_DIR.y, RIDE_FOOT_DIR.z))

	var hips: Vector3 = _joint(anim, skel, ["Hips"])

	for side in ["Left", "Right"]:
		var s: float = 1.0 if side == "Left" else -1.0
		_reach(anim, skel, side, hips + Vector3(RIDE_HAND_AT.x * s, RIDE_HAND_AT.y, RIDE_HAND_AT.z) * 100.0, Vector3(RIDE_ELBOW_POLE.x * s, RIDE_ELBOW_POLE.y, RIDE_ELBOW_POLE.z))   # the skeleton is in centimetres


# Two-bone IK: the arm on `side` reaches `hand_at` (skeleton space, first key), its elbow bent toward `pole` (as _sit_aim's hands on the knees).
static func _reach(anim: Animation, skel: Skeleton3D, side: String, hand_at: Vector3, pole: Vector3) -> void:
	var chain: Array = ["Hips", "Spine", "Spine1", "Spine2", side + "Shoulder", side + "Arm"]
	var shoulder: Vector3 = _joint(anim, skel, chain)
	var upper: float = _offset(anim, skel, side + "ForeArm").length()
	var lower: float = _offset(anim, skel, side + "Hand").length()
	var to_hand: Vector3 = hand_at - shoulder
	var reach: float = minf(to_hand.length(), upper + lower - 0.01)
	var along: Vector3 = to_hand.normalized()
	var bend: float = acos(clampf((upper * upper + reach * reach - lower * lower) / (2.0 * upper * maxf(reach, 0.01)), -1.0, 1.0))
	var out: Vector3 = (pole - along * pole.dot(along)).normalized()
	var elbow_dir: Vector3 = along * cos(bend) + out * sin(bend)
	_aim_bone(anim, skel, chain, side + "ForeArm", elbow_dir)
	var elbow: Vector3 = shoulder + elbow_dir * upper
	_aim_bone(anim, skel, chain + [side + "ForeArm"], side + "Hand", (shoulder + along * reach - elbow).normalized())


# The first key's rotation of a bone (identity when the clip has no track for it).
static func _key_rot(anim: Animation, bone: String) -> Quaternion:
	var t: int = _rot_track(anim, bone)
	return (anim.track_get_key_value(t, 0) as Quaternion) if t >= 0 and anim.track_get_key_count(t) > 0 else Quaternion.IDENTITY


# A bone's offset from its parent: the clip's first key when it moves the bone, else the rest.
static func _offset(anim: Animation, skel: Skeleton3D, bone: String) -> Vector3:
	for t in range(anim.get_track_count()):
		if anim.track_get_type(t) == Animation.TYPE_POSITION_3D and String(anim.track_get_path(t)).ends_with(P + bone) and anim.track_get_key_count(t) > 0:
			return anim.track_get_key_value(t, 0)

	var i: int = skel.find_bone(P + bone)
	return skel.get_bone_rest(i).origin if i >= 0 else Vector3.ZERO


# The joint of the last bone of `chain` (which starts at Hips), in skeleton space, at the first key.
static func _joint(anim: Animation, skel: Skeleton3D, chain: Array) -> Vector3:
	var at: Vector3 = _offset(anim, skel, str(chain[0]))
	var turn: Quaternion = _key_rot(anim, str(chain[0]))

	for n in range(1, chain.size()):
		at += turn * _offset(anim, skel, str(chain[n]))
		turn = turn * _key_rot(anim, str(chain[n]))

	return at


# Turns the last bone of `chain` (which starts at Hips) so that its child `child` lies along `dir` (skeleton space); every key of its track gets the new rotation.
static func _aim_bone(anim: Animation, skel: Skeleton3D, chain: Array, child: String, dir: Vector3) -> void:
	var bone: String = str(chain[chain.size() - 1])
	var t: int = _rot_track(anim, bone)

	if t < 0:
		return

	var parent: Quaternion = Quaternion.IDENTITY

	for n in range(chain.size() - 1):
		parent = parent * _key_rot(anim, str(chain[n]))

	var whole: Quaternion = parent * _key_rot(anim, bone)
	var now: Vector3 = whole * _offset(anim, skel, child)

	if now.length() < 0.0001 or dir.length() < 0.0001:
		return

	var turned: Quaternion = (parent.inverse() * Quaternion(now.normalized(), dir.normalized()) * whole).normalized()

	for k in range(anim.track_get_key_count(t)):
		anim.track_set_key_value(t, k, turned)


static func _rot_track(anim: Animation, bone: String) -> int:
	for t in range(anim.get_track_count()):
		if anim.track_get_type(t) == Animation.TYPE_ROTATION_3D and String(anim.track_get_path(t)).ends_with(P + bone):
			return t

	return -1


# The torch carry (docs/knowledge/torches-fire.md, Dave's torch carry infographic, 6 Nov 2026): the torch in the LEFT hand in a firm full grip, the upper arm down and a
# little out and forward, the elbow bent about 95 degrees (Dave: 90 to 120), the forearm forward and a little up so the hand is about 1.2 m up, 35 cm in front of
# the shoulder and clear of the body, the wrist neutral (the clip's own first key), the shoulder left as the clip has it (relaxed, level). The torch itself is
# stood upright in the world by held_item.gd, so the flame rides above head height a little forward and to the left, lighting the path without blocking the view.
# Directions are skeleton space (left +X, up +Y, front +Z), on the clip's first key; the arm then rides the torso's own sway.
const TORCH_CARRY_CLIPS := ["idle", "walk", "jog", "run", "walk_back", "walk_left", "walk_right", "run_back", "run_left", "run_right"]   # with the directional gaits (QA #58)
const TORCH_UPPER_DIR := Vector3(0.45, -0.82, 0.35)      # shoulder to elbow
const TORCH_FORE_DIR := Vector3(0.1, 0.38, 0.92)         # elbow to wrist


static func _torch_carry(anim: Animation, skel: Skeleton3D) -> void:
	if skel == null:
		return

	var chain: Array = ["Hips", "Spine", "Spine1", "Spine2", "LeftShoulder", "LeftArm"]
	_aim_bone(anim, skel, chain, "LeftForeArm", TORCH_UPPER_DIR)
	_aim_bone(anim, skel, chain + ["LeftForeArm"], "LeftHand", TORCH_FORE_DIR)
	var wrist: int = _rot_track(anim, "LeftHand")

	if wrist >= 0 and anim.track_get_key_count(wrist) > 0:
		var still: Variant = anim.track_get_key_value(wrist, 0)

		for k in range(1, anim.track_get_key_count(wrist)):
			anim.track_set_key_value(wrist, k, still)


# The bow in the aim (no bow clip in Dave's file; 23 Nov 2026, so another player's archer no longer looks idle): the LEFT arm straight out ahead at
# shoulder height holding the grip, the RIGHT hand on the string, before the chest while raised, back at the jaw with the elbow high behind
# at full draw. Skeleton space (left +X, up +Y, front +Z) on the clip's first key, as _torch_carry; the wrists held still.
const BOW_AIM_CLIPS := ["idle", "walk"]
const BOW_LEFT_UPPER := Vector3(0.2, 0.05, 0.98)
const BOW_LEFT_FORE := Vector3(0.12, 0.05, 0.99)
const BOW_RIGHT_UPPER_RAISED := Vector3(-0.35, -0.35, 0.87)
const BOW_RIGHT_FORE_RAISED := Vector3(0.55, 0.3, 0.78)
const BOW_RIGHT_UPPER_DRAWN := Vector3(-0.6, 0.12, -0.79)
const BOW_RIGHT_FORE_DRAWN := Vector3(0.55, 0.2, 0.81)


# The shield up: the LEFT upper arm forward and a little out, the elbow bent so the forearm lies across before the chest at shoulder height,
# the fist to the right of the body's middle; the shield (player_view.gd) faces ahead from the fist. Skeleton space as _torch_carry; the wrist held still.
const SHIELD_UP_CLIPS := ["idle", "walk", "jog", "run", "walk_back", "walk_left", "walk_right", "run_back", "run_left", "run_right"]
const SHIELD_UPPER := Vector3(0.35, -0.25, 0.9)
const SHIELD_FORE := Vector3(-0.8, 0.35, 0.48)


static func _shield_up(anim: Animation, skel: Skeleton3D) -> void:
	if skel == null:
		return

	var chain: Array = ["Hips", "Spine", "Spine1", "Spine2", "LeftShoulder", "LeftArm"]
	_aim_bone(anim, skel, chain, "LeftForeArm", SHIELD_UPPER)
	_aim_bone(anim, skel, chain + ["LeftForeArm"], "LeftHand", SHIELD_FORE)
	var wrist: int = _rot_track(anim, "LeftHand")

	if wrist >= 0 and anim.track_get_key_count(wrist) > 0:
		var still: Variant = anim.track_get_key_value(wrist, 0)

		for k in range(1, anim.track_get_key_count(wrist)):
			anim.track_set_key_value(wrist, k, still)


static func _bow_aim(anim: Animation, skel: Skeleton3D, drawn: bool) -> void:
	if skel == null:
		return

	var spine: Array = ["Hips", "Spine", "Spine1", "Spine2"]
	_aim_bone(anim, skel, spine + ["LeftShoulder", "LeftArm"], "LeftForeArm", BOW_LEFT_UPPER)
	_aim_bone(anim, skel, spine + ["LeftShoulder", "LeftArm", "LeftForeArm"], "LeftHand", BOW_LEFT_FORE)
	_aim_bone(anim, skel, spine + ["RightShoulder", "RightArm"], "RightForeArm", BOW_RIGHT_UPPER_DRAWN if drawn else BOW_RIGHT_UPPER_RAISED)
	_aim_bone(anim, skel, spine + ["RightShoulder", "RightArm", "RightForeArm"], "RightHand", BOW_RIGHT_FORE_DRAWN if drawn else BOW_RIGHT_FORE_RAISED)

	for wrist_bone in ["LeftHand", "RightHand"]:
		var wrist: int = _rot_track(anim, wrist_bone)

		if wrist >= 0 and anim.track_get_key_count(wrist) > 0:
			var still: Variant = anim.track_get_key_value(wrist, 0)

			for k in range(1, anim.track_get_key_count(wrist)):
				anim.track_set_key_value(wrist, k, still)


# A harmless stand-in when the glb cannot be used, so nothing that holds this body meets a null (my_character.gd make_avatar never picks it; this is the last guard).
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		Shapes.wait()          # the prewarm task (started by the first body) never outlives the bodies
		WornShell.wait()       # nor the fitted clothing layers' (worn_shell.gd)


func _make_empty() -> void:
	skeleton = Skeleton3D.new()
	add_child(skeleton)
	body_mesh = MeshInstance3D.new()
	add_child(body_mesh)
	animation_player = AnimationPlayer.new()
	add_child(animation_player)
	animation_player.add_animation_library("", AnimationLibrary.new())
	hand_mount_r = Marker3D.new()
	hand_mount_l = Marker3D.new()
	head_mount = Marker3D.new()
	add_child(hand_mount_r)
	add_child(hand_mount_l)
	add_child(head_mount)


func play(animation: String, speed: float = 1.0, blend: float = 0.15) -> void:
	if animation_player != null and animation_player.has_animation(animation):
		animation_player.play(animation, blend, speed)


func current() -> String:
	return String(animation_player.current_animation) if animation_player != null else ""


func is_one_shot_playing() -> bool:
	return animation_player != null and animation_player.is_playing() and animation_player.get_animation(animation_player.current_animation).loop_mode == Animation.LOOP_NONE


# The creator's body sliders on this body (dynasty_proportions.gd): height scales the whole model, legs, torso, arms, shoulders, neck, head, hands and feet scale their bones. The
# mounts are scaled back so a held tool keeps its size. Safe to call again whenever the genome changes (the creator preview does on every slider move).
func set_proportions(g: Dictionary) -> void:
	genome = g

	if _model == null or skeleton == null:
		return

	if proportions == null:
		proportions = Proportions.new()
		proportions.name = "Proportions"
		skeleton.add_child(proportions)

		if breath != null:
			skeleton.move_child(breath, -1)      # breathing after the reshape

		if leg_turn != null:
			skeleton.move_child(leg_turn, -1)    # and the legs' turn last

		if grip != null:
			skeleton.move_child(grip, -1)        # the hands after the Proportions hand scale, which grip writes again whole

		if log_arm != null:
			skeleton.move_child(log_arm, -1)     # the arm reaches for the log on the final spine and arm lengths
	proportions.set_genome(g)
	_set_widths(g)
	dress(DEFAULT_SKIN, Color.WHITE, Color.WHITE)       # the skin colour of the genome; the other colours are unused on this body
	_set_hair(g)
	var height: float = Proportions.factor(g, "height")
	_model.scale = Vector3.ONE * height
	var hand: float = height * Proportions.factor(g, "hands")
	var head: float = height * Proportions.factor(g, "head")

	for spec in [[hand_mount_r, hand], [hand_mount_l, hand], [head_mount, head]]:
		var marker: Marker3D = spec[0]

		if not _mount_rest.has(marker):
			_mount_rest[marker] = marker.transform

		var rest: Transform3D = _mount_rest[marker]
		marker.transform = Transform3D(rest.basis * (1.0 / float(spec[1])), rest.origin)
		_mount_base[marker] = marker.transform


var _widths_later: bool = false     # the widths wait for the shapes worker (dynasty_shapes.gd ready)
var _clips_later: bool = false      # the clips wait for their worker (_build_animations)
var _shells_later: bool = false     # a worn garment's fitted layer waits for its worker (worn_shell.gd)


func _ready() -> void:
	set_process(_widths_later or _shells_later or _clips_later)      # the engine turns _process on at the ready; only a body still waiting for its shapes or layers needs it


# worn_shell.gd hang: a layer was hung before its worker finished; it is filled in here, a frame or a few later.
func wait_for_shells() -> void:
	_shells_later = true
	set_process(true)


func _process(_delta: float) -> void:
	if _clips_later and clips_ready(model):
		_finish_library(model)

		if _libraries.has(model):
			_wear_library()
		else:
			_clips_later = false   # the worker failed (its error is printed): this body keeps the file's own clips

	if _shells_later:
		_shells_later = WornShell.refresh(self)

	if _widths_later and Shapes.ready():
		_set_widths(genome)
		dress(DEFAULT_SKIN, Color.WHITE, Color.WHITE)      # a new mesh drops the skin colour override (_set_widths); put it back

	if not _widths_later and not _shells_later and not _clips_later:
		set_process(false)


# worn_look.gd attach: headwear is worn, so the hair style is not drawn under it (QA #134, 13 Dec 2026: "hair clipping through hat").
func hide_hair(on: bool) -> void:
	_hair_hidden = on

	if hair != null:
		hair.visible = not on


var _covered: Array = []      # the cover groups (dynasty_shapes.gd COVERS) whose skin sits in under worn clothes


# worn_look.gd attach: tuck the skin in under the worn pieces on these bone groups (dynasty_shapes.gd COVERS, BugsList 187); [] when nothing is worn.
func cover(groups: Array) -> void:
	if groups == _covered:
		return

	_covered = groups.duplicate()

	if _model == null or skeleton == null or body_mesh == null or body_mesh.mesh == null:
		return

	var was: Mesh = body_mesh.mesh
	_set_widths(genome)

	if body_mesh.mesh != was:
		dress(DEFAULT_SKIN, Color.WHITE, Color.WHITE)      # a new mesh drops the skin colour override (_set_widths); put it back


# dynasty_grip.gd: a hand holds a tool, so the body needs the shaped mesh for its fist shapes (dynasty_shapes.gd FISTS, QA #63, #193) even with every width at 0,
# no hair and nothing worn. Once on, the shaped mesh stays (as after a width slider).
var wants_fist: bool = false


func need_fist() -> void:
	if wants_fist:
		return

	wants_fist = true

	if body_mesh != null and body_mesh.mesh != null and not body_mesh.mesh.has_meta(Shapes.SHAPED_KEY):
		var was: Mesh = body_mesh.mesh
		_set_widths(genome)

		if body_mesh.mesh != was:
			dress(DEFAULT_SKIN, Color.WHITE, Color.WHITE)      # a new mesh drops the skin colour override (_set_widths); put it back


# The width sliders (dynasty_shapes.gd): the shared shaped mesh is put on this body the first time a width is not 0, then each slider is a blend shape weight.
func _set_widths(g: Dictionary) -> void:
	var any: bool = not _covered.is_empty() or _worn_hair(g) != HairModels.NONE or wants_fist      # worn hair needs the shaped mesh's head measure (hair_fit.gd); a held tool its fist shape (QA #63)

	for key in Shapes.NAMES:
		if absf(Shapes.shape_weight(g, key)) > 0.001:
			any = true

	if not any and not body_mesh.mesh.has_meta(Shapes.SHAPED_KEY):
		_widths_later = false      # nothing left to wait for (a cover or width taken off before the shapes were ready)
		return       # the plain body keeps Dave's own mesh

	if not Shapes.ready():
		_widths_later = true      # the shared shapes are still being made on a worker: wear the plain mesh until _process sees them done
		set_process(true)
		return

	if not Shapes.has_made(body_mesh.mesh):   # another model's mesh (Edda's Body B among Body A NPCs, 1 Dec 2026) was never prewarmed: make it on the worker too, never here
		Shapes.wait()
		Shapes.prewarm(body_mesh.mesh, body_mesh.skin, skeleton)

		if not Shapes.ready():
			_widths_later = true
			set_process(true)
			return

	_widths_later = false
	var shaped: ArrayMesh = Shapes.shaped(body_mesh.mesh, body_mesh.skin, skeleton)

	if shaped == null:
		return

	if body_mesh.mesh != shaped:
		body_mesh.mesh = shaped
		WornShell.prewarm(shaped, body_mesh.skin, skeleton)      # the fitted clothing layers over the shaped mesh, on a worker, once for every body that shares it
		_skin_material = null          # a new mesh drops the override: dress makes it again
		_wear_albedo()                 # a recoloured model (body_models.gd "albedo") keeps its texture on the shaped mesh

	for key in Shapes.NAMES:
		var i: int = body_mesh.find_blend_shape_by_name(key)      # MeshInstance3D has the lookup; ArrayMesh does not

		if i >= 0:
			body_mesh.set_blend_shape_value(i, Shapes.shape_weight(g, key))

	for group in Shapes.COVERS:
		var i: int = body_mesh.find_blend_shape_by_name("cover_" + group)

		if i >= 0:
			body_mesh.set_blend_shape_value(i, 1.0 if group in _covered else 0.0)

	if WornShell.refresh(self):      # a worn garment's fitted layer takes the new mesh (made on a worker: until then it keeps the old one) and widths
		wait_for_shells()

	_fit_hair()      # the hair sized to the head as it now is (hair_fit.gd)


# Skin colour (Kathreen 3 Nov 2026): Dave's texture has the skin and the loincloth painted in one map, in the same warm hue (the loincloth only darker), so the creator's skin colour
# tints the whole albedo by skin / DEFAULT_SKIN. The default creator skin leaves Dave's look exactly as painted; a darker or paler skin keeps every painted crease and the loincloth
# stays a darker shade of it. The skin comes from the genome (set_proportions), not from the argument, so a body without a genome is never tinted by the old bodies' fixed SKIN.
# Clothes colours are baked in and not painted yet (worn clothing is gap 1 of docs/DYNASTY_BODY.md).
const DEFAULT_SKIN := BodyModels.PAINTED_SKIN     # body_generator.gd make_genome's default skin = Dave's painted skin
const TINT_MAX := 1.3                              # a much paler skin than Dave's brightens the texture at most this much per channel
const GREY_TINT_MAX := 2.5                         # a body drawn from grey (body_models.gd "painted_skin", R-CHAR-STYLES) is brightened up to this, so a pale skin reaches it
const PAINTED_CLOTH := Color(0.8, 0.75, 0.68)      # a genome without the loincloth colour keeps the cloth about as painted
var _skin_material: BaseMaterial3D


# The tint for a skin colour on a body ("" = Dave's painted bodies, and the first-person arms, which are Body A's parts).
static func skin_tint(skin: Color, model_id: String = "") -> Color:
	var painted: Color = BodyModels.painted_skin(model_id) if model_id != "" else DEFAULT_SKIN
	var most: float = GREY_TINT_MAX if model_id != "" and BodyModels.grey_skin(model_id) else TINT_MAX
	return Color(clampf(skin.r / painted.r, 0.05, most), clampf(skin.g / painted.g, 0.05, most), clampf(skin.b / painted.b, 0.05, most))


func dress(_skin_color: Color, _coat: Color, _trousers: Color, _shoes: Color = Color(0.14, 0.11, 0.09)) -> void:
	if body_mesh == null or body_mesh.mesh == null or not genome.has("skin"):
		return

	if _skin_material == null:
		var painted: Material = body_mesh.get_active_material(0)

		if not (painted is BaseMaterial3D):
			return

		_skin_material = painted.duplicate() as BaseMaterial3D       # each body its own copy: the glb's material is shared by every body
		_spare_untinted(_skin_material)
		body_mesh.set_surface_override_material(0, _skin_material)

	_skin_material.albedo_color = skin_tint(genome["skin"], model)

	if _skin_material.next_pass is ShaderMaterial:
		(_skin_material.next_pass as ShaderMaterial).set_shader_parameter("tint", genome.get("trousers", PAINTED_CLOTH))


# A grey body's undergarments and eyes keep their paint (R-CHAR-STYLES; body_models.gd "untinted_mask", tools/character/untint_mask.py): the material's detail
# layer draws the untinted texture over the tinted one where the mask is white (detail blend Mix, its alpha 1), so the skin colour (albedo_color) tints only the skin.
func _spare_untinted(material: BaseMaterial3D) -> void:
	var path: String = BodyModels.untinted_mask(model)

	if path == "":
		return

	if material.albedo_texture == null or not ResourceLoader.exists(path):
		FreezeWatchScript.printer.line("dynasty body: %s has no untinted mask (%s), undergarments take the skin tint" % [model, path.get_file()])
		return

	material.detail_enabled = true
	material.detail_mask = load(path) as Texture2D
	material.detail_albedo = material.albedo_texture
	material.detail_normal = material.normal_texture
	material.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	material.detail_uv_layer = BaseMaterial3D.DETAIL_UV_1

	# The loincloth in the creator's colour (QA #55; the genome's "trousers" colour, which the creator calls Loincloth): the painted cloth redrawn over it, tinted.
	var cloth: String = BodyModels.cloth_mask(model)

	if ResourceLoader.exists(cloth):
		var pass_material: ShaderMaterial = ShaderMaterial.new()
		pass_material.shader = LoinclothShader
		pass_material.set_shader_parameter("painted", material.albedo_texture)
		pass_material.set_shader_parameter("cloth_mask", load(cloth) as Texture2D)
		pass_material.set_shader_parameter("roughness", material.roughness)
		material.next_pass = pass_material


# Hair (Dave 20 Nov 2026: hair styles in the character creator, any style on any body). The style's glb is in body_1 model space (tools/hair/prepare_hair.py fitted it
# to body_1's head); this body's hair_fit (body_models.gd) carries it onto its own head. It hangs on the head bone, so it turns and nods with the head and grows with the
# Head slider (dynasty_proportions.gd scales that bone). The skeleton is in centimetres under a 0.01 scale, hence the 100. The creator's default hair colour leaves the
# painted texture as it is. Any other colour tints a grey copy of it (TODO item 7: the painted hues, multiplied up, drew grey hair blue-black and white hair green).
const DEFAULT_HAIR := Color(0.25, 0.16, 0.09)      # body_generator.gd make_genome's default hair: it leaves the painted texture as it is
const HAIR_ROUGHNESS := 0.9                        # hair scatters light: matte, a soft sheen at most
const HAIR_SPECULAR := 0.2
const HAIR_TINT_MAX := 128.0                      # in linear light: the painted hair averages about 0.012 linear grey, and the creator's palest hair (0.85, 0.82, 0.75) needs about 60 on red


# The albedo_color that draws a grey texture of mean `mean_grey` (linear light) at `colour` on average. The ratio is taken in linear light, where the
# shader multiplies, and handed back sRGB-encoded, as albedo_color is read (source_color).
static func hair_tint(colour: Color, mean_grey: float) -> Color:
	var c: Color = colour.srgb_to_linear()
	var m: float = maxf(mean_grey, 0.0001)
	return Color(clampf(c.r / m, 0.01, HAIR_TINT_MAX), clampf(c.g / m, 0.01, HAIR_TINT_MAX), clampf(c.b / m, 0.01, HAIR_TINT_MAX)).linear_to_srgb()


# The grey copy of a painted hair texture (luminance and alpha) and its mean grey over the drawn strands, in linear light as the shader averages: [ImageTexture, mean], made once per
# texture and shared by every body. [null, 0.0] when the texture cannot be read; the hair then stays as painted.
static var _grey_hair: Dictionary = {}


static func grey_hair(painted: Texture2D) -> Array:
	if _grey_hair.has(painted):
		return _grey_hair[painted]

	var out: Array = [null, 0.0]
	var img: Image = painted.get_image() if painted != null else null

	if img != null and not img.is_empty():
		if img.is_compressed():
			img.decompress()

		img.clear_mipmaps()
		img.convert(Image.FORMAT_LA8)   # the grey: luminance, alpha kept
		img.convert(Image.FORMAT_RGBA8)   # drawn as RGBA8, which the sampler reads as sRGB like the painted texture
		var step: int = maxi(1, img.get_width() >> 7)   # about 128 x 128 samples: the mean, at a few ms once per texture
		var sum: float = 0.0
		var weight: float = 0.0

		for y in range(0, img.get_height(), step):
			for x in range(0, img.get_width(), step):
				var px: Color = img.get_pixel(x, y)
				sum += Color(px.r, px.r, px.r).srgb_to_linear().r * px.a
				weight += px.a

		if weight > 0.0:
			img.generate_mipmaps()
			out = [ImageTexture.create_from_image(img), sum / weight]

	_grey_hair[painted] = out
	return out


# The hair style this body wears for the genome: none for an unknown style, and none on a body with its own sculpted hair (body_models.gd own_hair).
func _worn_hair(g: Dictionary) -> String:
	var id: String = str(g.get("hair_model", HairModels.NONE))
	return id if HairModels.has(id) and not BodyModels.own_hair(model) else HairModels.NONE


func _set_hair(g: Dictionary) -> void:
	var id: String = _worn_hair(g)

	if id != _hair_id:
		_hair_id = id
		_hair_material = null
		_hair_painted = null
		_hair_fitted = ""      # a new hair node: fit it again

		if hair != null:
			skeleton.remove_child(hair)      # out of the tree now, so the new style's node keeps the plain name
			hair.queue_free()
			hair = null

		var packed: PackedScene = load_warm(HairModels.glb(id)) as PackedScene if id != HairModels.NONE and ResourceLoader.exists(HairModels.glb(id)) else null

		if packed != null:
			hair = BoneAttachment3D.new()
			hair.name = "Attach_Hair"
			skeleton.add_child(hair)
			hair.bone_name = P + "Head"
			var rest: Transform3D = skeleton.get_bone_global_rest(skeleton.find_bone(P + "Head"))
			var style: Node3D = packed.instantiate()
			style.transform = rest.affine_inverse() * Transform3D(Basis.from_scale(Vector3.ONE * 100.0), Vector3.ZERO) * BodyModels.hair_fit(model)
			hair.add_child(style)
			hair.visible = not _hair_hidden

			for mesh in style.find_children("*", "MeshInstance3D", true, false):
				(mesh as MeshInstance3D).layers |= 1 << 19      # no ground decals, as the body

				if _hair_material == null and (mesh as MeshInstance3D).get_active_material(0) is BaseMaterial3D:
					_hair_material = (mesh as MeshInstance3D).get_active_material(0).duplicate() as BaseMaterial3D      # each body its own copy, for its own colour
					(mesh as MeshInstance3D).set_surface_override_material(0, _hair_material)
					# Matte, not plastic (Dave 12 Dec 2026: "why does all the hair look like plastic and shiny"): the Meshy roughness maps are about 0.5.
					_hair_material.roughness_texture = null
					_hair_material.roughness = HAIR_ROUGHNESS
					_hair_material.metallic = 0.0
					_hair_material.metallic_specular = HAIR_SPECULAR
					_hair_painted = _hair_material.albedo_texture

	if _hair_material != null and g.has("hair"):
		var colour: Color = g["hair"]
		var grey: Array = grey_hair(_hair_painted) if not colour.is_equal_approx(DEFAULT_HAIR) else [null, 0.0]
		_hair_material.albedo_texture = grey[0] if grey[0] != null else _hair_painted
		_hair_material.albedo_color = hair_tint(colour, float(grey[1])) if grey[0] != null else Color(1, 1, 1)

	_fit_hair()


# The worn hair sized to this body's head with its sliders (Dave 1 Dec 2026: "make the hair models just a little bigger than the heads dynamically so it doesnt matter if they
# change their character build settings"): hair_fit.gd pushes every hair point the head would come through out to just above the head. Worked out from the sliders each
# time, nothing saved, so every saved character is fitted the same way. Waits for the shaped mesh (dynasty_shapes.gd), which carries the head's measure.
static var _hair_preps: Dictionary = {}      # "style|model|mesh index" -> hair_fit.gd prepare(), shared by every body
var _hair_fitted: String = ""                # what the hair was last fitted to, so a repeat call does nothing


func _fit_hair() -> void:
	if hair == null or hair.get_child_count() == 0 or body_mesh == null or body_mesh.mesh == null or not body_mesh.mesh.has_meta(HairFit.META):
		return

	var room: Dictionary = body_mesh.mesh.get_meta(HairFit.META)
	var weights: Dictionary = {}

	for shape_name in room["moves"]:
		var i: int = body_mesh.find_blend_shape_by_name(shape_name)

		if i >= 0:
			weights[shape_name] = snappedf(body_mesh.get_blend_shape_value(i), 0.001)

	var fitted_to: String = "%s|%s|%s" % [_hair_id, model, weights]

	if fitted_to == _hair_fitted:
		return

	_hair_fitted = fitted_to
	var grid: PackedFloat32Array = HairFit.head_grid(room, weights)
	var style: Node3D = hair.get_child(0) as Node3D
	var meshes: Array = style.find_children("*", "MeshInstance3D", true, false)

	for k in range(meshes.size()):
		var instance: MeshInstance3D = meshes[k]
		var key: String = "%s|%s|%d" % [_hair_id, model, k]

		if not _hair_preps.has(key):
			if not (instance.mesh is ArrayMesh):
				continue

			var xf: Transform3D = Transform3D.IDENTITY      # the mesh's place in the style's glb
			var node: Node = instance

			while node != style:
				xf = (node as Node3D).transform * xf
				node = node.get_parent()

			var lods: Array = []

			for s in range(instance.mesh.get_surface_count()):
				lods.append(Shapes.source_lods(instance.mesh as ArrayMesh, s))

			_hair_preps[key] = HairFit.prepare(instance.mesh as ArrayMesh, BodyModels.hair_fit(model) * xf, room["centre"], lods)

		var paint: Material = instance.get_surface_override_material(0)
		instance.mesh = HairFit.fitted(_hair_preps[key], grid)

		if paint != null:
			instance.set_surface_override_material(0, paint)      # the hair colour stays on the fitted copy


func set_far(_on: bool) -> void:
	pass


func is_far() -> bool:
	return false


func set_clothed(_on: bool) -> void:
	pass


# A large log across the right shoulder: shown or hidden, `length` and `radius` in metres (the right hand holds it: dynasty_log_arm.gd). `second`: the colour of a second
# log carried beside it (TREE_WOOD_TOOLS_DESIGN.md s1.2, two logs at most), null for one.
func set_shoulder_log(length: float, radius: float, color: Color = Color(0.32, 0.23, 0.15), second: Variant = null) -> void:
	if length <= 0.0:
		if _log != null:
			_log.visible = false

		if _log_two != null:
			_log_two.visible = false

		return

	if _log == null:
		var attachment: BoneAttachment3D = BoneAttachment3D.new()
		attachment.name = "Attach_ShoulderLog"
		skeleton.add_child(attachment)
		attachment.bone_name = P + "Spine2"
		_log = MeshInstance3D.new()
		_log.material_override = _log_bark()
		_log.scale = Vector3.ONE * 100.0
		attachment.add_child(_log)

	# The trees' own bark (flora_view.gd BARK_SHADER, as a felled trunk in inventory_view.gd draws it), tinted by the species: a carried log was a plain plastic-brown cylinder.
	_tint_log(_log, color, radius, length)
	var cyl: CylinderMesh = _log.mesh as CylinderMesh if _log.mesh != null else CylinderMesh.new()
	cyl.top_radius = radius * 0.8
	cyl.bottom_radius = radius
	cyl.height = length
	cyl.radial_segments = 12
	_log.mesh = cyl
	_log.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	_log.position = Vector3(-17.0, 24.0, -4.0)      # on top of the right shoulder beside the head (TEST-010, Dave 12 Nov 2026: it rode at chest height): the shoulder joint is 18.7 cm right and 1.6 cm above Spine2, the log's 14 cm radius rests on the muscle above it (model space: right is -X, front +Z), in centimetres
	_log.visible = true

	if not (second is Color):
		if _log_two != null:
			_log_two.visible = false

		return

	if _log_two == null:
		_log_two = MeshInstance3D.new()
		_log_two.material_override = _log_bark()
		_log_two.scale = Vector3.ONE * 100.0
		_log.get_parent().add_child(_log_two)

	_tint_log(_log_two, second, radius, length)
	_log_two.mesh = _log.mesh
	_log_two.rotation = _log.rotation
	_log_two.position = _log.position + Vector3(-radius * 210.0, -radius * 40.0, 0.0)   # side by side, out over the arm (model space: right is -X, centimetres)
	_log_two.visible = true


func _tint_log(node: MeshInstance3D, color: Color, radius: float, length: float) -> void:
	var bark: ShaderMaterial = node.material_override as ShaderMaterial
	bark.set_shader_parameter("tint", Vector3(color.r, color.g, color.b))
	bark.set_shader_parameter("uv_scale", Vector2(maxf(radius * 4.0, 1.0), maxf(length / 1.6, 1.0)))


static var _log_shader: Shader


func _log_bark() -> ShaderMaterial:
	if _log_shader == null:
		_log_shader = preload("res://src/client/shader_pool.gd").shared((load("res://src/flora/flora_view.gd") as GDScript).get_script_constant_map()["BARK_SHADER"])

	var bark: ShaderMaterial = ShaderMaterial.new()
	bark.shader = _log_shader
	bark.set_shader_parameter("bark", load("res://assets/trees/bark.png"))
	bark.set_shader_parameter("sway", 0.0)                   # it rides the shoulder; the trees' wind bend would bend it
	bark.set_shader_parameter("foot_offset", 10.0)          # far from the ground: no foot moss or ground shade
	bark.set_shader_parameter("lift", Vector3(3.0, 2.0, 1.3))   # the felled trunk's lift (inventory_view.gd _felled_bark), so log, trunk and pile match
	return bark
