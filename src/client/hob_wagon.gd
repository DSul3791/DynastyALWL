extends Node3D

# Hob's wagon (Dave 1 Dec 2026: "I just made this model for Hobbs Wagon. I want it placed right behind Hob's Tree just behind the twon NPCs there.
# I want it placed with the vendors baskets facing the tree. make it look like its there home ... the wagon should remove any grass in a 10m circle
# around it. there is a lamp on that back that should glow and cast light appropriately"). data/npcs/camp.json "wagon"; Dave's model
# assets/props/hobs_wagon/Hobbs_Wagon.glb (Git LFS). Scenery drawn by the client only, like the camp's tree: within draw_m it is loaded on a worker
# thread, set on the ground (its wheels' ground, ray cast once the ground's collision is there), given one solid box round its body and a warm
# shadowless lamp light (as the lanterns; fine on Low). The grass and small plants within clear_m are left out (clear_spots, terrain_client
# _sync_cleared). Nothing is put down near it: it stands inside the camp's keep_m (npc_camp.gd). The wagon's own frame: -x its back (Dave: the door
# with its steps, the lamp over the door), -z the side with the vendor's baskets; yaw turns that side toward the tree.

const NpcCamp := preload("res://src/shared/npc_camp.gd")
const FireWeather := preload("res://src/client/fire_weather.gd")
const FreezeWatch := preload("res://src/debug/freeze_watch.gd")   # its printer: the client's log lines, written on a worker
const LAMP_COLOR := Color(1.0, 0.66, 0.32)

var ground_below: Callable   # (Vector3) -> ground height under the point, NAN where the ground's collision is not there yet

var _model: Node3D = null
var _light: OmniLight3D = null
static var _scene: PackedScene = null   # the loaded model, kept for the run (new players start at the camp; coming back, or a Retry's new client, draws it at once)
static var _requested: bool = false   # the background load is asked for once, at connect (prewarm)
static var _asked_msec: int = 0
static var _path: String = ""   # the model asked for (model_path when asked)
static var low: bool = false   # Low quality: the light copy of the model (camp.json wagon model_low; Dave 2 Dec 2026: "can we make a cheaper model for the low settings fo hobs wagon?"), set by terrain_client before prewarm and at every quality change
static var _failed: bool = false   # the load failed: said once, no wagon this run
static var _spots: Array = []   # clear_spots, worked out once


# Starts the model's background load as the game connects (terrain_client, beside the sounds' prewarm), so the wagon stands before the
# connect window closes on a player who starts at the camp (coordinator 1 Dec 2026: no wagon popping in after the player arrives).
static func prewarm() -> void:
	var path: String = model_path()

	if DisplayServer.get_name() == "headless":
		return   # no window, no wagon: loader threads make meshes and textures (test_worker_resources; headless runs draw nothing)

	if not _requested and not _failed and path != "" and ResourceLoader.exists(path):
		_requested = ResourceLoader.load_threaded_request(path) == OK
		_path = path
		_asked_msec = Time.get_ticks_msec()
		_failed = not _requested   # a request refused: said once, never asked again
		FreezeWatch.printer.line("hob wagon: model load %s (%s)" % ["started" if _requested else "FAILED to start", path])


# True when nothing is left to wait for at `player`: the wagon stands, or the player is not at the camp (settle_m), or there is no model to load.
func settled(player: Vector3) -> bool:
	var at: Vector2 = spot()
	return _model != null or at.x == INF or (_scene == null and not _requested) or Vector2(player.x, player.z).distance_to(at) > float(cfg().get("settle_m", 40.0))   # only a player at the camp waits for it


# The model to draw: on Low the light copy (1k textures, tools/slim_glb.py) when it is there, else Dave's full model. A quality change
# loads the other one and swaps it in (_follow_quality).
static func model_path() -> String:
	var light: String = str(cfg().get("model_low", ""))

	if low and light != "" and ResourceLoader.exists(light):
		return light

	return str(cfg().get("model", ""))


static func cfg() -> Dictionary:
	return NpcCamp.cfg().get("wagon", {})


static func spot() -> Vector2:
	var row: Dictionary = cfg()
	return Vector2(float(row["x"]), float(row["z"])) if row.has("x") else Vector2(INF, INF)


# Spots for the grass and plant clearing (terrain_client _sync_cleared, placed_clearing.json radius_m 3 round each, the last edge_m 1 thinning):
# a triangle grid 3 m apart to clear_m - 2 and a ring 2 m apart at clear_m - 1, so every point within clear_m is under 2 m from a spot (fully
# cleared; worst 1.7 m at clear_m 10).
static func clear_spots() -> Array:
	if not _spots.is_empty():
		return _spots

	var at: Vector2 = spot()
	var out: Array = []

	if at.x == INF:
		return out

	var clear_m: float = float(cfg().get("clear_m", 10.0))
	var reach: float = clear_m - 2.0
	var step: float = 3.0
	var rows: int = int(ceil(reach / (step * 0.866)))

	for r in range(-rows, rows + 1):
		var shift: float = step * 0.5 if posmod(r, 2) == 1 else 0.0

		for c in range(-int(ceil(reach / step)) - 1, int(ceil(reach / step)) + 2):
			var p: Vector2 = Vector2(float(c) * step + shift, float(r) * step * 0.866)

			if p.length() <= reach:
				out.append(Vector3(snappedf(at.x + p.x, 0.01), 0.0, snappedf(at.y + p.y, 0.01)))

	var ring_m: float = clear_m - 1.0
	var around: int = int(ceil(TAU * ring_m / 2.0))

	for k in around:
		var p: Vector2 = Vector2.from_angle(TAU * float(k) / float(around)) * ring_m
		out.append(Vector3(snappedf(at.x + p.x, 0.01), 0.0, snappedf(at.y + p.y, 0.01)))

	_spots = out
	return out


# Each frame or so: drawn within draw_m of the player, freed past it (with some slack so the edge does not flicker).
func update(player: Vector3) -> void:
	var at: Vector2 = spot()

	if at.x == INF:
		return

	_follow_quality()
	var d: float = Vector2(player.x, player.z).distance_to(at)
	var draw_m: float = float(cfg().get("draw_m", 250.0))

	if _model != null and _scene != null and str(_model.get_meta("path", _path)) != _path:
		# The other quality's model is loaded: this one goes, out of the tree at once so its solid leaves the physics world, and the new one is
		# set down at the next update. Its ground is measured by a ray down: left standing, the old wagon's roof was taken for the ground and
		# the new one stood 3 m up in the tree (Lane A, 2 Dec 2026, 8b3cb238).
		remove_child(_model)
		_model.queue_free()
		_model = null
		_light = null
		return

	if _model != null:
		if d > draw_m + 30.0:
			_model.queue_free()
			_model = null
			_light = null
		elif _light != null:
			var t: float = float(Time.get_ticks_msec()) * 0.001
			_light.light_energy = float(_light.get_meta("base_energy")) * (1.0 + 0.04 * sin(t * 4.0) + 0.02 * sin(t * 9.1))   # a gentle lamp flicker

		if _scene == null:
			_fetch()   # a swap's load: the wagon standing stays until it is in

		return

	if d > draw_m:
		return

	if _scene == null and not _fetch():
		return

	if _place(_scene):
		_model.set_meta("path", _path)


# The asked-for model once its worker load is done: true with _scene set. False while it loads, or with no model (a clone without the LFS
# file) or a failed load (said once; no wagon this run).
static func _fetch() -> bool:
	prewarm()   # a game that skipped the connect (tests): asked for here

	if not _requested:
		return false

	var status: int = ResourceLoader.load_threaded_get_status(_path)

	if status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		FreezeWatch.printer.line("hob wagon: model load FAILED (status %d, %s)" % [status, _path])
		_requested = false
		_failed = true
		return false

	if status != ResourceLoader.THREAD_LOAD_LOADED:
		return false   # still loading on its worker

	_scene = ResourceLoader.load_threaded_get(_path) as PackedScene   # a load is fetched once: kept for the run
	FreezeWatch.printer.line("hob wagon: model loaded %.1f s after the load started (%s)" % [float(Time.get_ticks_msec() - _asked_msec) / 1000.0, _path])
	return _scene != null


# A quality change (F2, Esc > Settings, the picture rig's --quality) after the load was asked for: the other model is loaded on a worker and
# swapped in once it is there; until then the wagon standing stays.
static func _follow_quality() -> void:
	var want: String = model_path()

	if _failed or not _requested or want == _path or DisplayServer.get_name() == "headless":
		return

	if ResourceLoader.load_threaded_request(want) != OK:
		return

	FreezeWatch.printer.line("hob wagon: quality changed, model load started (%s)" % want)
	_path = want
	_scene = null
	_asked_msec = Time.get_ticks_msec()


# Sets the wagon down once the ground under all four wheels is there: level on their mean height, tilted to their slope. False while it waits.
func _place(scene: PackedScene) -> bool:
	if scene == null or not ground_below.is_valid():
		return false

	var row: Dictionary = cfg()
	var at: Vector2 = spot()
	var scale_m: float = float(row.get("scale", 1.0))
	var yaw: float = deg_to_rad(float(row.get("yaw", 0.0)))
	var turn: Basis = Basis(Vector3.UP, yaw)
	var half: Array = row.get("wheels", [0.75, 0.45])   # the wheels' spread in the model's own units: x either side, z either side
	var heights: Array = []

	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var off: Vector3 = turn * (Vector3(corner.x * float(half[0]), 0.0, corner.y * float(half[1])) * scale_m)
		var h: float = float(ground_below.call(Vector3(at.x + off.x, 0.0, at.y + off.z)))

		if is_nan(h):
			return false   # its ground is not in yet: the next update tries again

		heights.append(h)

	var mean: float = (heights[0] + heights[1] + heights[2] + heights[3]) * 0.25
	var len_x: float = 2.0 * float(half[0]) * scale_m
	var len_z: float = 2.0 * float(half[1]) * scale_m
	var pitch: float = atan2(((heights[1] + heights[3]) - (heights[0] + heights[2])) * 0.5, len_x)   # back end up when its ground is higher
	var roll: float = atan2(((heights[2] + heights[3]) - (heights[0] + heights[1])) * 0.5, len_z)
	var root: Node3D = Node3D.new()
	root.name = "HobWagon"
	root.position = Vector3(at.x, mean - float(row.get("foot_y", 0.0)) * scale_m, at.y)
	root.basis = turn * Basis(Vector3.FORWARD, -pitch) * Basis(Vector3.RIGHT, -roll)   # its +z side down when its ground there is lower
	var model: Node3D = scene.instantiate() as Node3D
	model.scale = Vector3.ONE * scale_m
	root.add_child(model)

	var body_box: Array = row.get("solid", [[-0.95, -0.56, -0.55], [0.95, 0.56, 0.55]])   # its body and wheels in the model's units: walked round, not through
	var lo: Vector3 = Vector3(float(body_box[0][0]), float(body_box[0][1]), float(body_box[0][2])) * scale_m
	var hi: Vector3 = Vector3(float(body_box[1][0]), float(body_box[1][1]), float(body_box[1][2])) * scale_m
	var solid: StaticBody3D = StaticBody3D.new()
	solid.set_meta("placed_structure", true)   # not rock: the cave module's enclosure rays skip it (BUG-027)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = hi - lo
	shape.shape = box
	shape.position = (lo + hi) * 0.5
	solid.add_child(shape)
	root.add_child(solid)

	var lamp: Dictionary = row.get("lamp", {})

	if lamp.has("at"):
		var lamp_at: Vector3 = Vector3(float(lamp["at"][0]), float(lamp["at"][1]), float(lamp["at"][2])) * scale_m
		# The lamp reads lit (coordinator 2 Dec 2026, Lane A's night picture: the lamp stayed dark): a hot core in the lantern and a soft warm
		# halo round it, wider than the lantern's own mesh so it shows through and round its glass. Additive, unshaded, no shadow.
		for layer in [[float(lamp.get("glow_m", 0.07)), Color(1.0, 0.85, 0.55, 1.0), 4.0], [float(lamp.get("halo_m", 0.2)), Color(1.0, 0.6, 0.25, 0.35), 1.5]]:
			var ball: SphereMesh = SphereMesh.new()
			ball.radius = float(layer[0])
			ball.height = ball.radius * 2.0
			ball.radial_segments = 12
			ball.rings = 6
			var hot: StandardMaterial3D = StandardMaterial3D.new()
			hot.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			hot.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			hot.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			hot.cull_mode = BaseMaterial3D.CULL_DISABLED
			hot.albedo_color = layer[1]
			hot.emission_enabled = true
			hot.emission = LAMP_COLOR
			hot.emission_energy_multiplier = float(layer[2])
			ball.material = hot
			var glow: MeshInstance3D = MeshInstance3D.new()
			glow.mesh = ball
			glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			glow.position = lamp_at
			root.add_child(glow)

		_light = OmniLight3D.new()
		_light.name = "Light"
		_light.light_color = LAMP_COLOR
		_light.omni_range = float(lamp.get("range_m", 9.0))
		_light.light_energy = float(lamp.get("energy", 1.4))
		_light.set_meta("base_energy", _light.light_energy)
		_light.set_meta("base_range", _light.omni_range)   # FireWeather scales the reach in fog and snow from this
		_light.omni_attenuation = 2.0   # the lanterns' falloff (building_look.gd LIGHT_FALLOFF)
		_light.shadow_enabled = false   # as every lantern and lit fixture: no shadow cost, on Low too
		_light.distance_fade_enabled = true
		_light.distance_fade_begin = 120.0
		_light.distance_fade_length = 30.0
		var light_at: Array = lamp.get("light_at", lamp["at"])   # a little behind and above the lantern: it lights the wagon's back and the ground behind
		_light.position = Vector3(float(light_at[0]), float(light_at[1]), float(light_at[2])) * scale_m
		FireWeather.fog_light(_light)
		root.add_child(_light)

	add_child(root)
	_model = root
	FreezeWatch.printer.line("hob wagon: set down at %s, %.1f s after the load started" % [str(root.position.snapped(Vector3.ONE * 0.01)), float(Time.get_ticks_msec() - _asked_msec) / 1000.0])
	return true
