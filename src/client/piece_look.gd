extends RefCounted
# The look of the building pieces (Radar, 2026-10-22; Dave: a full wall, floor and roof kit so players design their own houses).
# Timber look (Mandy_002): generated board textures, no files. Shapes: a plank wall 2 m wide and 2.4 m high, a plank floor 2 by 2 m, a sloped roof panel 2 m wide
# with no posts (tier_panel). Each piece is solid (a StaticBody3D box) so you walk round a wall and stand on a floor. Pieces turn in
# quarter circles and sit on a 1 m grid (placement_rules.gd snap), so neighbours meet edge to edge.

const RockLook := preload("res://src/client/rock_look.gd")
const BasicLook := preload("res://src/client/basic_look.gd")
const MillMotion := preload("res://src/client/mill_motion.gd")
const WOOD := Color(0.5, 0.36, 0.21)
const WOOD_DARK := Color(0.3, 0.2, 0.11)
const CEDAR := Color(0.64, 0.39, 0.21)     # the Rustic tier (Dave 5 Dec 2026: "look up what cedar log homes look like"): milled cedar, warm honey to red-brown, no bark
const CEDAR_DARK := Color(0.29, 0.18, 0.09)   # the shadow line between coped cedar logs
const FINE := Color(0.55, 0.39, 0.23)        # smooth Refined boards
const TEX := 128                 # texture side in pixels: small and cheap at every quality setting

static var _planks: StandardMaterial3D
static var _frame: StandardMaterial3D
static var _roof: StandardMaterial3D
static var _earth: StandardMaterial3D
static var _stone: StandardMaterial3D
static var _tar: StandardMaterial3D
static var _steel: StandardMaterial3D
static var _log: StandardMaterial3D
static var _cedar: StandardMaterial3D        # milled cedar logs and boards: the Rustic tier
static var _cedar_dark: StandardMaterial3D   # the tight shadow line between coped cedar logs, and their notches
static var _fine: StandardMaterial3D         # smooth, tight-fitted hardwood boards, no knots: the Refined wall
static var _thatch: StandardMaterial3D
static var _clay: StandardMaterial3D
static var _pot: StandardMaterial3D
static var _meshes: Dictionary = {}      # shared log meshes by variant key, built once
static var _blocks: StandardMaterial3D        # cut stone blocks, 40 by 20 cm with clay mortar
static var _bricks: StandardMaterial3D        # fired brick, 22 by 7 cm with pale mortar
static var _logs: StandardMaterial3D          # whole logs stacked, bark on
static var _daub: StandardMaterial3D          # clay plaster over woven sticks


# The pictures of the building materials (_materials, _more_materials) and the trodden path are drawn pixel by pixel in script: about 170 ms on the main thread at
# the first building piece or hoe stroke (Steve, lag run 4 Nov 2026). prewarm() draws all of them on a worker while the world loads (inventory_view prewarm), so the
# main thread only makes the small textures and materials. A picture asked for before then, or not in PREWARM, is drawn where it is asked for, as before.
const PREWARM := [
	["board", [WOOD, 8, 11, true]], ["board", [WOOD_DARK, 2, 23, false]], ["board", [Color(0.36, 0.25, 0.15), 10, 37, false]], ["board", [Color(0.42, 0.29, 0.17), 1, 71, false]],
	["blocks", [Color(0.33, 0.25, 0.17), 1, 41, 0.35]], ["blocks", [Color(0.5, 0.49, 0.46), 4, 53, 0.22]], ["blocks", [Color(0.07, 0.065, 0.06), 1, 61, 0.3]],
	["blocks", [Color(0.58, 0.36, 0.24), 1, 91, 0.3]], ["blocks", [Color(0.1, 0.09, 0.085), 1, 97, 0.2]],
	["blocks", [Color(0.62, 0.3, 0.2), 12, 101, 0.28]], ["blocks", [Color(0.3, 0.32, 0.35), 6, 103, 0.3]], ["blocks", [Color(0.7, 0.36, 0.2), 8, 107, 0.25]],
	["blocks", [Color(0.52, 0.5, 0.46), 2, 109, 0.3]], ["blocks", [Color(0.62, 0.6, 0.55), 1, 113, 0.2]], ["blocks", [Color(0.6, 0.59, 0.56), 3, 127, 0.1]],
	["masonry", [Color(0.52, 0.5, 0.46), Color(0.45, 0.38, 0.28), 26, 13, 61, 0.14]], ["masonry", [Color(0.62, 0.3, 0.2), Color(0.72, 0.7, 0.66), 28, 10, 67, 0.12]],
	["organic", ["logs", Color(0.4, 0.28, 0.16), 73]], ["organic", ["daub", Color(0.74, 0.64, 0.48), 79]],
	["straw", [Color(0.74, 0.6, 0.3), 83]], ["trod", []], ["tilled", ["albedo"]], ["tilled", ["normal"]], ["tilled", ["block_albedo"]], ["tilled", ["block_normal"]], ["fallow", []],
	["board", [Color(0.54, 0.35, 0.2), 1, 151, false]], ["board", [Color(0.34, 0.19, 0.1), 1, 157, false]], ["board", [Color(0.5, 0.36, 0.21), 1, 161, true]],     # the doors' boards (BUGLIST-002)
	["board", [Color(0.4, 0.29, 0.17), 1, 163, true]], ["board", [Color(0.3, 0.22, 0.14), 1, 167, true]],
	["board", [CEDAR, 1, 72, false]], ["board", [CEDAR_DARK, 1, 74, false]], ["board", [FINE, 14, 19, false]],     # the Rustic cedar and the Refined boards (5 Dec 2026)
]
static var _drawn: Dictionary = {}       # var_to_str([kind, args]) -> Image, from the worker
static var _draw_task: int = -1
static var _worker_drawn: Dictionary = {}
static var drawn_here: int = 0           # pictures drawn on the calling thread (a test checks this stays 0 after prewarm)


static func prewarm() -> void:
	if _draw_task >= 0 or not _drawn.is_empty():
		return

	_draw_task = WorkerThreadPool.add_task(func() -> void:
		var out: Dictionary = {}

		for spec in PREWARM:
			out[var_to_str(spec)] = _picture(str(spec[0]), spec[1])

		_worker_drawn = out, false, "building pictures")


# Waits for the prewarm worker and keeps its pictures: the inventory view calls it when it is freed, so the task never outlives the program (a pool task still running
# at exit aborts the engine, exit code 134 in the gates).
static func finish_prewarm() -> void:
	if _draw_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_draw_task)
		_draw_task = -1
		_drawn = _worker_drawn
		_worker_drawn = {}


static func prewarm_done() -> bool:
	return _draw_task < 0 or WorkerThreadPool.is_task_completed(_draw_task)


static func _draw(kind: String, args: Array) -> Image:
	finish_prewarm()     # started at the welcome, done long before the first piece; waits only if one is drawn in the first second

	var key: String = var_to_str([kind, args])

	if _drawn.has(key):
		return _drawn[key]

	drawn_here += 1
	return _picture(kind, args)


# Plain Image, noise and random number work only (no node, resource cache or server), so it runs on a worker.
static func _picture(kind: String, a: Array) -> Image:
	match kind:
		"board":
			return _board_image(a[0], a[1], a[2], a[3])
		"blocks":
			return _blocks_image(a[0], a[1], a[2], a[3])
		"masonry":
			return _masonry_image(a[0], a[1], a[2], a[3], a[4], a[5])
		"organic":
			return _organic_image(a[0], a[1], a[2])
		"straw":
			return _straw_image(a[0], a[1])
		"trod":
			return _trod_pixels()
		"fallow":
			return _fallow_pixels()
		"tilled":
			return _tilled_block_pixels(str(a[0]) == "block_normal") if str(a[0]).begins_with("block") else _tilled_pixels(str(a[0]) == "normal")

	return null


# Boards from a little noise, drawn once: `boards` boards across, dark seams between them, long grain along y, a per-board tint, a few knots.
static func _board_texture(base: Color, boards: int, seed_value: int, knots: bool) -> ImageTexture:
	return ImageTexture.create_from_image(_draw("board", [base, boards, seed_value, knots]))


static func _board_image(base: Color, boards: int, seed_value: int, knots: bool) -> Image:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var grain: FastNoiseLite = FastNoiseLite.new()
	grain.seed = seed_value
	grain.frequency = 0.5
	var image: Image = Image.create(TEX, TEX, true, Image.FORMAT_RGB8)
	var width: int = floori(float(TEX) / float(maxi(boards, 1)))
	var tint: Array = []

	for k in boards:
		tint.append(rng.randf_range(0.82, 1.1))

	for y in TEX:
		for x in TEX:
			var k: int = mini(floori(float(x) / float(width)), boards - 1)
			var along: float = grain.get_noise_2d(float(x) * 3.0, float(y) * 0.35) * 0.5 + 0.5
			var shade: float = float(tint[k]) * (0.78 + 0.4 * along)

			if x % width <= 1:
				shade *= 0.45                      # the seam between two boards

			image.set_pixel(x, y, Color(base.r * shade, base.g * shade, base.b * shade))

	if knots:
		for n in boards:
			var kx: int = n * width + floori(float(width) * 0.5)
			var ky: int = rng.randi_range(8, TEX - 8)

			for dy in range(-3, 4):
				for dx in range(-2, 3):
					if dx * dx * 2 + dy * dy <= 9 and kx + dx < TEX and ky + dy < TEX:
						image.set_pixel(kx + dx, ky + dy, Color(base.r * 0.4, base.g * 0.4, base.b * 0.4))

	image.generate_mipmaps()
	return image


# Mottled stone or earth: `blocks` rows of blocks with dark joints (1 = none), noise colour variation of `mottle`.
static func _blocks_material(base: Color, blocks: int, seed_value: int, mottle: float) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(_draw("blocks", [base, blocks, seed_value, mottle]))
	m.roughness = 1.0
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.5, 0.5, 0.5)
	return m


static func _blocks_image(base: Color, blocks: int, seed_value: int, mottle: float) -> Image:
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.08
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var image: Image = Image.create(TEX, TEX, true, Image.FORMAT_RGB8)
	var row_h: int = floori(float(TEX) / float(blocks))

	for y in TEX:
		var row: int = floori(float(y) / float(row_h))
		var offset: int = (row % 2) * 16

		for x in TEX:
			var shade: float = 1.0 - mottle * 0.5 + mottle * (noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5) * 1.4 + rng.randf_range(-0.04, 0.04)

			if blocks > 1 and ((y % row_h) <= 1 or ((x + offset) % 32) <= 1):
				shade *= 0.45          # the joint between two stones

			image.set_pixel(x, y, Color(base.r * shade, base.g * shade, base.b * shade))

	image.generate_mipmaps()
	return image


# Courses of cut units with mortar joints, drawn once. `unit_w` by `row_h` pixels per unit (joints included), staggered by half a unit each row.
static func _masonry_material(base: Color, mortar: Color, unit_w: int, row_h: int, seed_value: int, mottle: float, scale: float) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(_draw("masonry", [base, mortar, unit_w, row_h, seed_value, mottle]))
	m.roughness = 1.0
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(scale, scale, scale)
	return m


static func _masonry_image(base: Color, mortar: Color, unit_w: int, row_h: int, seed_value: int, mottle: float) -> Image:
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.12
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var image: Image = Image.create(TEX, TEX, true, Image.FORMAT_RGB8)
	var tint: Dictionary = {}

	for y in TEX:
		var row: int = floori(float(y) / float(row_h))
		var offset: int = (row % 2) * floori(float(unit_w) * 0.5)

		for x in TEX:
			var col: int = floori(float(x + offset) / float(unit_w))
			var key: int = row * 64 + col

			if not tint.has(key):
				tint[key] = rng.randf_range(1.0 - mottle, 1.0 + mottle * 0.6)

			var shade: float = float(tint[key]) * (0.92 + 0.16 * (noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5))
			var colour: Color = Color(base.r * shade, base.g * shade, base.b * shade)

			if (y % row_h) <= 1 or ((x + offset) % unit_w) <= 1:
				colour = mortar

			image.set_pixel(x, y, colour)

	image.generate_mipmaps()
	return image


# Straw, logs or plaster by `style`: thatch = long strands in bound rows, logs = horizontal rounds shaded like cylinders, daub = mottled plaster with sticks.
static func _organic_material(style: String, base: Color, seed_value: int, scale: float) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(_draw("organic", [style, base, seed_value]))
	m.roughness = 1.0
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(scale, scale, scale)
	return m


static func _organic_image(style: String, base: Color, seed_value: int) -> Image:
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = seed_value
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var image: Image = Image.create(TEX, TEX, true, Image.FORMAT_RGB8)
	var log_h: int = 21

	for y in TEX:
		for x in TEX:
			var shade: float = 1.0

			match style:
				"thatch":
					noise.frequency = 0.9
					shade = 0.7 + 0.5 * (noise.get_noise_2d(float(x) * 1.6, float(y) * 0.12) * 0.5 + 0.5)

					if y % 16 <= 1:
						shade *= 0.55                    # the binding at each row
				"logs":
					noise.frequency = 0.4
					var across: float = float(y % log_h) / float(log_h)
					shade = (0.55 + 0.5 * sin(across * PI)) * (0.85 + 0.3 * (noise.get_noise_2d(float(x) * 0.25, float(y) * 2.0) * 0.5 + 0.5))

					if y % log_h <= 1:
						shade *= 0.4                     # the gap between two logs
				_:
					noise.frequency = 0.07
					shade = 0.85 + 0.3 * (noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5) + rng.randf_range(-0.04, 0.04)

			image.set_pixel(x, y, Color(base.r * shade, base.g * shade, base.b * shade))

	image.generate_mipmaps()
	return image


static func _textured(base: Color, boards: int, seed_value: int, knots: bool) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = _board_texture(base, boards, seed_value, knots)
	m.roughness = 1.0
	m.uv1_triplanar = true                       # object space: the boards turn with the piece, one tile per 2 m
	m.uv1_scale = Vector3(0.5, 0.5, 0.5)
	return m


# Straw (Mike's picture 24 Oct: the thatch read as golden planks): fine uneven strands running across the piece, each its own shade, a few dark gaps and bright ends.
static func _straw(base: Color, seed_value: int) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(_draw("straw", [base, seed_value]))
	m.roughness = 1.0
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(1.2, 1.2, 1.2)
	return m


static func _straw_image(base: Color, seed_value: int) -> Image:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var image: Image = Image.create(TEX, TEX, true, Image.FORMAT_RGB8)
	var strand: PackedFloat32Array = PackedFloat32Array()

	for y in TEX:
		strand.append(rng.randf_range(0.7, 1.25))

	for y in TEX:
		for x in TEX:
			var shade: float = strand[y] * (0.9 + 0.2 * sin(float(x) * 0.35 + float(y) * 1.7)) + rng.randf_range(-0.08, 0.08)

			if rng.randf() < 0.012:
				shade *= 0.45         # a dark gap between bundles

			if rng.randf() < 0.01:
				shade *= 1.3          # a bright straw end

			image.set_pixel(x, y, Color(clampf(base.r * shade, 0.0, 1.0), clampf(base.g * shade, 0.0, 1.0), clampf(base.b * shade, 0.0, 1.0)))

	image.generate_mipmaps()
	return image


static func _materials() -> void:
	if _planks != null:
		return

	_planks = _textured(WOOD, 8, 11, true)       # 25 cm boards
	_frame = _textured(WOOD_DARK, 2, 23, false)  # squared timbers: wide, long grain
	_roof = _textured(Color(0.36, 0.25, 0.15), 10, 37, false)   # split boards laid close
	_earth = _blocks_material(Color(0.33, 0.25, 0.17), 1, 41, 0.35)      # packed earth: mottled, no seams
	_stone = _blocks_material(Color(0.5, 0.49, 0.46), 4, 53, 0.22)       # fitted stone: courses of blocks with dark joints
	_tar = _blocks_material(Color(0.07, 0.065, 0.06), 1, 61, 0.3)        # tarred roofing: near-black, rough, mottled
	_steel = StandardMaterial3D.new()
	_steel.albedo_color = Color(0.58, 0.6, 0.62)
	_steel.metallic = 0.7
	_steel.roughness = 0.45
	_log = _textured(Color(0.42, 0.29, 0.17), 1, 71, false)              # bark-brown round logs
	_cedar = _textured(CEDAR, 1, 72, false)
	_cedar_dark = _textured(CEDAR_DARK, 1, 74, false)
	_fine = _textured(FINE, 14, 19, false)          # 14 boards a tile, no knots
	_thatch = _straw(Color(0.74, 0.6, 0.3), 83)                           # straw: many fine strands, uneven, with dark gaps between bundles
	_clay = _blocks_material(Color(0.58, 0.36, 0.24), 1, 91, 0.3)        # fired clay: warm, mottled, no seams
	_pot = _blocks_material(Color(0.1, 0.09, 0.085), 1, 97, 0.2)         # blackened clay or iron pot
	_blocks = _masonry_material(Color(0.52, 0.5, 0.46), Color(0.45, 0.38, 0.28), 26, 13, 61, 0.14, 0.5)     # tile 2 m: 40 by 20 cm blocks
	_bricks = _masonry_material(Color(0.62, 0.3, 0.2), Color(0.72, 0.7, 0.66), 28, 10, 67, 0.12, 1.0)       # tile 1 m: 22 by 7 cm bricks
	_logs = _organic_material("logs", Color(0.4, 0.28, 0.16), 73, 0.5)       # 30 cm rounds
	_daub = _organic_material("daub", Color(0.74, 0.64, 0.48), 79, 0.5)


static var _brick_skin: StandardMaterial3D


# The brick walls' surface for a model drawn from someone else's mesh (the Brick - Forge, item system 10 Nov 2026: Dave's medium forge reskinned,
# brick body, the hood shape and iron straps kept). Projected in world space, so the courses stay level and 22 by 7 cm whatever the model's own
# axes (Dave's meshes are Z up) or the share of its size it is drawn at (data/stations/forge_sizes.json).
static func brick_skin() -> StandardMaterial3D:
	if _brick_skin == null:
		_materials()
		_brick_skin = _bricks.duplicate() as StandardMaterial3D
		_brick_skin.uv1_world_triplanar = true

	return _brick_skin


# The surfaces a piece can be built in (BUILDING_PLAN.md): wood (the default), log, daub, stone (cut blocks), brick, thatch (a roof only).
# `part` is "wall", "floor", "roof" or "frame"; a material that does not suit a part falls back to wood.
static func skin(part: String, material: String) -> StandardMaterial3D:
	_materials()

	match [part, material]:
		["wall", "log"]:
			return _cedar
		["wall", "wood"]:
			return _fine     # the Refined wall: smooth, knot-free boards (R-BUILD-TIER-LOOKS)
		["wall", "daub"], ["wall", "thatch"]:
			return _daub
		["wall", "stone"]:
			return _blocks
		["wall", "brick"]:
			return _bricks
		["floor", "stone"]:
			return _blocks
		["floor", "brick"]:
			return _bricks
		["roof", "thatch"]:
			return _thatch
		["frame", "stone"], ["frame", "brick"]:
			return _blocks
		["frame", "log"]:
			return _cedar

	return {"wall": _planks, "floor": _planks, "roof": _roof, "frame": _frame}.get(part, _planks)


static func _box(parent: Node3D, size: Vector3, at: Vector3, material: StandardMaterial3D) -> void:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var shape: BoxMesh = BoxMesh.new()
	shape.size = size
	mesh.mesh = shape
	mesh.material_override = material
	mesh.position = at
	parent.add_child(mesh)


static func _solid(parent: Node3D, size: Vector3, at: Vector3, rotation: Vector3 = Vector3.ZERO) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.set_meta("placed_structure", true)   # a roof you stand under is not ground over your head (the elevation ruler skips it)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at
	shape.rotation = rotation
	body.add_child(shape)
	parent.add_child(body)


# 2 m wide along X, 0.2 m thick, 2.4 m high, with a frame post at each end and a rail across the top. Wood (the Refined wall): smooth knot-free boards and a skirting board.
static func wall(mat: String = "wood") -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(2.0, 2.4, 0.14), Vector3(0.0, 1.2, 0.0), skin("wall", mat))

	for x in [-0.95, 0.95]:
		_box(root, Vector3(0.1, 2.4, 0.2), Vector3(x, 1.2, 0.0), skin("frame", mat))

	_box(root, Vector3(2.0, 0.1, 0.2), Vector3(0.0, 2.35, 0.0), skin("frame", mat))

	if mat == "wood":   # the Refined wall (Dave 5 Dec 2026: "the refined looks more refined"): a skirting board along the foot as neat trim
		_box(root, Vector3(1.8, 0.16, 0.18), Vector3(0.0, 0.08, 0.0), _frame)

	_solid(root, Vector3(2.0, 2.4, 0.2), Vector3(0.0, 1.2, 0.0))
	return root


# 2 by 2 m, 0.12 m thick, its top 0.12 m above the ground (a step you walk up).
static func floor_piece(mat: String = "wood") -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(2.0, 0.12, 2.0), Vector3(0.0, 0.06, 0.0), skin("floor", mat))

	for x in [-0.66, 0.0, 0.66]:
		_box(root, Vector3(0.02, 0.125, 2.0), Vector3(x, 0.06, 0.0), _frame)

	_solid(root, Vector3(2.0, 0.12, 2.0), Vector3(0.0, 0.06, 0.0))
	return root


# A foundation (Radar: 4 by 4 m, top 0.3 m above its spot, 2 m deep, solid; the other pieces click onto it): a fitted-stone course round a packed-earth top.
static func foundation() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	# Dave 4 Nov 2026: a foundation is at least 1 m thick top to bottom, not a thin slab. The body runs from 0.3 m above the spot down 1.7 m below it
	# (2 m in all), so it stays solid down into the ground even when the wheel lifts it 1 m off the ground.
	_box(root, Vector3(4.0, 2.0, 4.0), Vector3(0.0, -0.7, 0.0), _stone)
	_box(root, Vector3(3.6, 0.02, 3.6), Vector3(0.0, 0.305, 0.0), _earth)      # the packed earth top inside the stone rim
	_solid(root, Vector3(4.0, 2.0, 4.0), Vector3(0.0, -0.7, 0.0))
	return root


# A wall with an opening: `jamb` is the width of wall left on each side of the gap, the gap runs from `low` to `high` metres up (a doorway from 0, a window from 0.9).
static func _wall_with_gap(low: float, high: float, jamb: float, mat: String = "wood") -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	var half: float = 1.0
	var side_x: float = half - jamb * 0.5

	for x in [-side_x, side_x]:
		_box(root, Vector3(jamb, 2.4, 0.14), Vector3(x, 1.2, 0.0), skin("wall", mat))
		_solid(root, Vector3(jamb, 2.4, 0.2), Vector3(x, 1.2, 0.0))

	var gap_w: float = 2.0 * (half - jamb)
	_box(root, Vector3(gap_w, 2.4 - high, 0.14), Vector3(0.0, (high + 2.4) * 0.5, 0.0), skin("wall", mat))
	_solid(root, Vector3(gap_w, 2.4 - high, 0.2), Vector3(0.0, (high + 2.4) * 0.5, 0.0))

	if low > 0.0:
		_box(root, Vector3(gap_w, low, 0.14), Vector3(0.0, low * 0.5, 0.0), skin("wall", mat))
		_solid(root, Vector3(gap_w, low, 0.2), Vector3(0.0, low * 0.5, 0.0))
		_box(root, Vector3(gap_w + 0.1, 0.06, 0.24), Vector3(0.0, low + 0.03, 0.0), skin("frame", mat))   # the sill

	for x in [-0.95, 0.95]:
		_box(root, Vector3(0.1, 2.4, 0.2), Vector3(x, 1.2, 0.0), skin("frame", mat))

	_box(root, Vector3(2.0, 0.1, 0.2), Vector3(0.0, 2.35, 0.0), skin("frame", mat))
	return root


# A window wall: an opening one metre wide from 0.9 to 1.7 m up.
static func window_wall(mat: String = "wood") -> Node3D:
	return _wall_with_gap(0.9, 1.7, 0.5, mat)


# A timber prop: a squared log on end, 2.4 m, with a flat cap plate; solid.
static func prop() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(0.18, 2.4, 0.18), Vector3(0.0, 1.2, 0.0), _frame)
	_box(root, Vector3(0.4, 0.06, 0.4), Vector3(0.0, 2.43, 0.0), _planks)
	_solid(root, Vector3(0.18, 2.4, 0.18), Vector3(0.0, 1.2, 0.0))
	return root


# A timber set: two posts and a cap beam across, 2 m wide and 2.4 m high; the posts are solid, the opening between them is walkable.
static func timber_set() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()

	for x in [-0.9, 0.9]:
		_box(root, Vector3(0.18, 2.4, 0.18), Vector3(x, 1.2, 0.0), _frame)
		_solid(root, Vector3(0.18, 2.4, 0.18), Vector3(x, 1.2, 0.0))

	_box(root, Vector3(2.1, 0.2, 0.22), Vector3(0.0, 2.3, 0.0), _planks)
	return root


# A ladder: two rails and rungs every 30 cm, 4.0 m tall (one storey, newWallPlan.md section 3), leaning-free (set flat against a wall). Walkable collision is Steve's climb job.
const LADDER_HEIGHT_M := 4.0

static func ladder() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()

	for x in [-0.25, 0.25]:
		_box(root, Vector3(0.07, LADDER_HEIGHT_M, 0.07), Vector3(x, LADDER_HEIGHT_M * 0.5, 0.0), _frame)

	for i in 13:
		_box(root, Vector3(0.5, 0.05, 0.05), Vector3(0.0, 0.2 + 0.3 * float(i), 0.0), _planks)

	return root


# A trodden hoe path (Dave 2 Nov 2026): a round soft patch of brown earth PROJECTED onto the ground with a Decal, so it follows every bump of the
# terrain (a flat disc laid on the voxel ground was cut into stair steps where the ground rose through it). Strong brown for the middle half metre,
# fading to see-through by 1.25 m so it merges with whatever is round it and with the next patch along a drag. Small stones are scattered at random,
# not on a grid; the brown is smooth noise, not tiles. The texture is made once and shared by every patch. No collision.
# Decals (the trodden path) skip anything on this render layer, so they paint the ground only, not a body lying on it (Dave 3 Nov 2026). Character body meshes add it to their layers.
const NO_DECAL_LAYER := 1 << 19
# Better still, when the voxel terrain can be put on its own render layer, the path decal paints ONLY that layer, so it never touches rocks, trees, items or bodies
# (Dave 3 Nov 2026: it painted on a boulder and on a lying body). terrain_client.gd calls use_terrain_only_decals() when it has done so.
const TERRAIN_DECAL_LAYER := 1 << 18
static var _decal_mask: int = 0xFFFFF & ~NO_DECAL_LAYER


static func use_terrain_only_decals() -> void:
	_decal_mask = TERRAIN_DECAL_LAYER


const TROD_PX := 128
const TROD_SPAN_M := 2.5
const TROD_CORE_M := 0.5
const TROD_EDGE_M := 1.25
static var _trod_texture: ImageTexture


static func _trod_image() -> ImageTexture:
	if _trod_texture == null:
		_trod_texture = ImageTexture.create_from_image(_draw("trod", []))

	return _trod_texture


static func _trod_pixels() -> Image:
	var image: Image = Image.create(TROD_PX, TROD_PX, false, Image.FORMAT_RGBA8)
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = 77
	noise.frequency = 0.09
	var earth: Color = Color(0.30, 0.215, 0.13)
	var half: float = float(TROD_PX) * 0.5

	for y in TROD_PX:
		for x in TROD_PX:
			var dx: float = (float(x) + 0.5 - half) / half * (TROD_SPAN_M * 0.5)
			var dz: float = (float(y) + 0.5 - half) / half * (TROD_SPAN_M * 0.5)
			var r: float = sqrt(dx * dx + dz * dz)
			var a: float = 1.0 - smoothstep(TROD_CORE_M, TROD_EDGE_M, r)
			var shade: float = 0.9 + 0.2 * (noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5)
			image.set_pixel(x, y, Color(earth.r * shade, earth.g * shade, earth.b * shade, a * 0.97))

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 9

	for k in 70:   # small stones at random spots inside the brown, each a few pixels across, a little lighter
		var ang: float = rng.randf() * TAU
		var dist: float = sqrt(rng.randf()) * 0.95
		var cx: float = half + cos(ang) * dist / (TROD_SPAN_M * 0.5) * half
		var cy: float = half + sin(ang) * dist / (TROD_SPAN_M * 0.5) * half
		var rad: float = rng.randf_range(0.8, 1.9)
		var tone: float = rng.randf_range(0.45, 0.62)

		for y in range(int(cy - 3.0), int(cy + 4.0)):
			for x in range(int(cx - 3.0), int(cx + 4.0)):
				if x < 0 or y < 0 or x >= TROD_PX or y >= TROD_PX:
					continue

				if Vector2(float(x) + 0.5 - cx, float(y) + 0.5 - cy).length() > rad:
					continue

				var under: Color = image.get_pixel(x, y)

				if under.a > 0.35:
					image.set_pixel(x, y, Color(tone, tone * 0.96, tone * 0.88, under.a))

	image.generate_mipmaps()
	return image


static func trodden_path() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	var decal: Decal = Decal.new()
	decal.size = Vector3(TROD_SPAN_M, 1.2, TROD_SPAN_M)
	decal.texture_albedo = _trod_image()
	decal.position = Vector3(0.0, 0.0, 0.0)
	decal.cull_mask = _decal_mask
	decal.upper_fade = 0.3
	decal.lower_fade = 0.3
	decal.distance_fade_enabled = true   # far patches drop out (a long road is many decals)
	decal.distance_fade_begin = 35.0
	decal.distance_fade_length = 10.0
	root.add_child(decal)
	return root


# A tilled bed (Dave 14 Nov 2026: "when you till the soil, it gets a bumpy texture and looks dark and rich, just like a real garden"): dark, moist soil
# PROJECTED onto the ground with a Decal like the trodden path, so it follows the ground, with furrows across it and crumbly clods drawn into its colour
# and a normal map, so the light picks out the bumps. No collision. Our own art.
# Dave 14 Dec 2026 (QA #142 thread): "no reason for the soil to get strange black squares ... apply a tilled soil like rough texture to the whole area of the
# garden": each bed is exactly its 1 m with no faded edge and the furrows run on across beds, so a garden reads as one tilled surface; brown, not near-black.
const TILLED_PX := 128
const TILLED_SPAN_M := 1.0     # exactly the 1 m bed: beds side by side join with no seam or overlap
const TILLED_FURROWS := 4      # ridges across a bed
static var _tilled_albedo: ImageTexture
static var _tilled_normal: ImageTexture


# The soil's height at a pixel, 0 to 1: furrow ridges plus clods (the same for the colour and the normal map).
static func _tilled_height(x: float, y: float, noise: FastNoiseLite, clods: FastNoiseLite) -> float:
	var ridge: float = 0.5 + 0.5 * sin(y / float(TILLED_PX) * TAU * float(TILLED_FURROWS))
	return clampf(0.6 * ridge + 0.25 * (_wrapped(noise, x, y) * 0.5 + 0.5) + 0.15 * maxf(_wrapped(clods, x, y), 0.0) * 2.0, 0.0, 1.0)


# Noise that repeats every TILLED_PX both ways (four reads cross-faded), so beds and the metres of a block join with no seam.
static func _wrapped(noise: FastNoiseLite, x: float, y: float) -> float:
	var p: float = float(TILLED_PX)
	var u: float = fposmod(x, p) / p
	var v: float = fposmod(y, p) / p
	var x0: float = fposmod(x, p)
	var y0: float = fposmod(y, p)
	return lerpf(lerpf(noise.get_noise_2d(x0, y0), noise.get_noise_2d(x0 - p, y0), u), lerpf(noise.get_noise_2d(x0, y0 - p), noise.get_noise_2d(x0 - p, y0 - p), u), v)


static func _tilled_pixels(normal_map: bool) -> Image:
	var image: Image = Image.create(TILLED_PX, TILLED_PX, false, Image.FORMAT_RGBA8)
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = 131
	noise.frequency = 0.12
	var clods: FastNoiseLite = FastNoiseLite.new()
	clods.seed = 137
	clods.frequency = 0.3
	var soil: Color = Color(0.27, 0.19, 0.12)   # rich, damp loam (was 0.17, 0.11, 0.07: read as black squares on the grass)

	for y in TILLED_PX:
		for x in TILLED_PX:
			var h: float = _tilled_height(float(x), float(y), noise, clods)

			if normal_map:
				var dx: float = _tilled_height(float(x + 1), float(y), noise, clods) - _tilled_height(float(x - 1), float(y), noise, clods)
				var dy: float = _tilled_height(float(x), float(y + 1), noise, clods) - _tilled_height(float(x), float(y - 1), noise, clods)
				var n: Vector3 = Vector3(-dx * 3.0, -dy * 3.0, 1.0).normalized()
				image.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5, 1.0))
				continue

			var shade: float = 0.7 + 0.55 * h   # the furrow bottoms darker, the ridge tops and clods lighter
			image.set_pixel(x, y, Color(soil.r * shade, soil.g * shade, soil.b * shade, 1.0))

	image.generate_mipmaps()
	return image


static func tilled_soil() -> Node3D:
	if _tilled_albedo == null:
		_tilled_albedo = ImageTexture.create_from_image(_draw("tilled", ["albedo"]))
		_tilled_normal = ImageTexture.create_from_image(_draw("tilled", ["normal"]))

	var root: Node3D = Node3D.new()
	var decal: Decal = Decal.new()
	decal.size = Vector3(TILLED_SPAN_M, 1.2, TILLED_SPAN_M)
	decal.texture_albedo = _tilled_albedo
	decal.texture_normal = _tilled_normal
	decal.cull_mask = _decal_mask
	decal.upper_fade = 0.3
	decal.lower_fade = 0.3
	decal.distance_fade_enabled = true
	decal.distance_fade_begin = 45.0
	decal.distance_fade_length = 10.0
	root.add_child(decal)
	return root


# A big garden's 10 m tilled block (FarmRules.BLOCK_SIDE, Dave 10 Dec 2026): the bed's soil laid ten by ten in one decal (a smaller picture a metre,
# TILLED_BLOCK_PX), edge to edge like a bed, so blocks side by side read as one garden. PLACEHOLDER look.
const TILLED_BLOCK_PX := 48      # pixels a metre in a block
static var _block_albedo: ImageTexture
static var _block_normal: ImageTexture


static func _tilled_block_pixels(normal_map: bool) -> Image:
	var tile: Image = _tilled_pixels(normal_map)
	tile.clear_mipmaps()
	tile.resize(TILLED_BLOCK_PX, TILLED_BLOCK_PX, Image.INTERPOLATE_BILINEAR)
	var side: int = TILLED_BLOCK_PX * 10
	var image: Image = Image.create(side, side, false, Image.FORMAT_RGBA8)

	for bx in 10:
		for by in 10:
			image.blit_rect(tile, Rect2i(0, 0, TILLED_BLOCK_PX, TILLED_BLOCK_PX), Vector2i(bx * TILLED_BLOCK_PX, by * TILLED_BLOCK_PX))

	image.generate_mipmaps()
	return image


static func tilled_block() -> Node3D:
	if _block_albedo == null:
		_block_albedo = ImageTexture.create_from_image(_draw("tilled", ["block_albedo"]))
		_block_normal = ImageTexture.create_from_image(_draw("tilled", ["block_normal"]))

	var root: Node3D = Node3D.new()
	var decal: Decal = Decal.new()
	decal.size = Vector3(10.0, 1.6, 10.0)
	decal.texture_albedo = _block_albedo
	decal.texture_normal = _block_normal
	decal.cull_mask = _decal_mask
	decal.upper_fade = 0.3
	decal.lower_fade = 0.3
	decal.distance_fade_enabled = true
	decal.distance_fade_begin = 60.0
	decal.distance_fade_length = 15.0
	root.add_child(decal)
	return root


# Fallow soil (R-FARM-TILLED-STAYS, Dave 14 Dec 2026): a tilled bed or block a Level stroke turned back into normal soil, until the land takes it back
# after a game month. Plain, paler, dry soil with no furrows, edge to edge like the tilled soil; `side_m` 1 (a bed) or 10 (a block). PLACEHOLDER look.
static var _fallow_albedo: ImageTexture


static func _fallow_pixels() -> Image:
	var image: Image = Image.create(TILLED_PX, TILLED_PX, false, Image.FORMAT_RGBA8)
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = 139
	noise.frequency = 0.08
	var soil: Color = Color(0.38, 0.29, 0.2)   # dry, levelled earth: paler than tilled soil

	for y in TILLED_PX:
		for x in TILLED_PX:
			var shade: float = 0.85 + 0.25 * _wrapped(noise, float(x), float(y))
			image.set_pixel(x, y, Color(soil.r * shade, soil.g * shade, soil.b * shade, 1.0))

	image.generate_mipmaps()
	return image


static func fallow_soil(side_m: float) -> Node3D:
	if _fallow_albedo == null:
		_fallow_albedo = ImageTexture.create_from_image(_draw("fallow", []))

	var root: Node3D = Node3D.new()
	var decal: Decal = Decal.new()
	decal.size = Vector3(side_m, 1.6, side_m)
	decal.texture_albedo = _fallow_albedo
	decal.cull_mask = _decal_mask
	decal.upper_fade = 0.3
	decal.lower_fade = 0.3
	decal.distance_fade_enabled = true
	decal.distance_fade_begin = 45.0 if side_m <= 1.0 else 60.0
	decal.distance_fade_length = 10.0 if side_m <= 1.0 else 15.0
	root.add_child(decal)
	return root


# An irrigation trench (garden moisture stage 2, 19 Nov 2026): PLACEHOLDER look, the tilled soil's furrows laid as a 2 m by 0.5 m decal along the piece's
# x and darkened like wet earth. No water surface is drawn.
static func irrigation_trench() -> Node3D:
	var root: Node3D = tilled_soil()
	var decal: Decal = root.get_child(0) as Decal
	decal.size = Vector3(2.0, 1.2, 0.5)
	decal.modulate = Color(0.55, 0.5, 0.48)
	return root


# A rock pile: a mound of about a dozen faceted stones (the coarse loose-stone mesh of rock_look.gd, RockLook.pile_mesh, turned and scaled one by one), big ones at the
# foot and smaller ones heaped on top, about 1.2 m across. The solid box under it is the collision.
static func rock_pile() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 33
	var rocks: Array = [[Vector3(0.0, 0.1, 0.0), 3.6], [Vector3(0.38, 0.08, 0.2), 2.8], [Vector3(-0.34, 0.08, 0.25), 3.0], [Vector3(0.12, 0.08, -0.38), 3.1], [Vector3(-0.3, 0.07, -0.25), 2.6],
		[Vector3(0.45, 0.07, -0.2), 2.4], [Vector3(-0.1, 0.24, 0.12), 2.6], [Vector3(0.2, 0.22, -0.1), 2.4], [Vector3(-0.2, 0.22, -0.12), 2.2], [Vector3(0.0, 0.36, 0.0), 2.2], [Vector3(0.28, 0.18, 0.3), 1.8], [Vector3(-0.42, 0.06, 0.0), 2.0]]

	for rock in rocks:
		var node: MeshInstance3D = MeshInstance3D.new()
		node.mesh = RockLook.pile_mesh()
		node.position = rock[0]
		node.rotation = Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(0.0, TAU), rng.randf_range(-0.3, 0.3))
		var k: float = float(rock[1])
		node.scale = Vector3(k, k * rng.randf_range(0.9, 1.3), k * rng.randf_range(0.85, 1.1))
		root.add_child(node)

	_solid(root, Vector3(1.0, 0.5, 1.0), Vector3(0.0, 0.25, 0.0))
	return root


# A sawmill, 5 m by 3.4 m (the model's shed, Dave 11 Dec 2026): an open shed (six posts, a plank floor 0.25 m up, a roof) over a frame saw whose rails
# run along x, and the water wheel beside the long side at z -2.45 with its axle running into the building (Dave: the wheel's face parallel to the
# wall), over water running along x. "Wheel" turns, "Sash" saws up and down and "SawLog" slides through while the mill works (MillMotion, the
# world row's "saw"). Its own stone foundation ("Base") runs 3 m down from the floor (Dave 15 Dec 2026). The model files draw over this (ModelFiles.dress,
# kind "mill"); the solids and the Base stay.
const SAW_MILL_BASE_M := 3.0   # its foundation's depth: needs_base_lift_m 0.5 + structures.json saw_mill max_rise_m 2.0, with 0.5 m to spare

static func saw_mill() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	var iron: StandardMaterial3D = StandardMaterial3D.new()
	iron.albedo_color = Color(0.46, 0.46, 0.48)
	iron.metallic = 0.5
	iron.roughness = 0.5

	var base: Node3D = Node3D.new()   # its own stone foundation under the floor, 3 m deep: it reaches the ground on a bank (R-BUILD-SAWMILL-BASE)
	base.name = "Base"
	_box(base, Vector3(5.0, SAW_MILL_BASE_M, 3.36), Vector3(0.0, -SAW_MILL_BASE_M * 0.5, 0.0), _stone)
	root.add_child(base)
	_solid(root, Vector3(5.0, SAW_MILL_BASE_M, 3.36), Vector3(0.0, -SAW_MILL_BASE_M * 0.5, 0.0))

	for x in [-2.4, 0.0, 2.4]:
		for z in [-1.58, 1.58]:
			_box(root, Vector3(0.2, 2.0, 0.2), Vector3(x, 1.0, z), _frame)
			_solid(root, Vector3(0.2, 2.0, 0.2), Vector3(x, 1.0, z))

	_box(root, Vector3(5.0, 0.25, 3.36), Vector3(0.0, 0.125, 0.0), _planks)       # the floor
	_solid(root, Vector3(5.0, 0.25, 3.36), Vector3(0.0, 0.125, 0.0))
	_box(root, Vector3(5.0, 0.12, 3.36), Vector3(0.0, 2.1, 0.0), _planks)         # the roof
	_box(root, Vector3(3.5, 0.2, 0.5), Vector3(0.0, 0.5, 0.0), _planks)           # the rails and carriage
	_box(root, Vector3(0.18, 1.4, 0.18), Vector3(0.0, 1.0, -0.9), _frame)          # the gate posts
	_box(root, Vector3(0.18, 1.4, 0.18), Vector3(0.0, 1.0, 0.9), _frame)
	_box(root, Vector3(0.2, 0.16, 2.0), Vector3(0.0, 1.66, 0.0), _frame)
	var sash: Node3D = Node3D.new()
	sash.name = "Sash"
	sash.position = Vector3(0.0, 1.29, 0.0)
	_box(sash, Vector3(0.2, 0.55, 0.03), Vector3(0.0, 0.0, -0.08), iron)
	_box(sash, Vector3(0.2, 0.55, 0.03), Vector3(0.0, 0.0, 0.08), iron)
	root.add_child(sash)
	_solid(root, Vector3(3.5, 1.0, 2.0), Vector3(0.0, 0.75, 0.0))
	_log_at(root, 2.4, 0.36, Vector3(0.0, 0.77, 0.0), false)
	var log_node: Node3D = root.get_child(root.get_child_count() - 1)
	log_node.name = "SawLog"
	log_node.visible = false
	var wheel: Node3D = water_wheel()
	wheel.name = "Wheel"
	wheel.position = Vector3(0.0, 1.0, -2.45)
	root.add_child(wheel)
	_solid(root, Vector3(2.4, 2.4, 1.6), Vector3(0.0, 1.0, -2.45))   # the wheel blocks where it is drawn (its axle 1.5 m)
	var motion: Node3D = MillMotion.new()
	motion.name = "MillMotion"
	root.add_child(motion)
	return root


# A water wheel 2 m across, lying with its axle along z: a long axle, two wheel frames (ten spokes each, joined by a rim of ten
# segments) and ten angled paddle boards between them. The old one was a hub with eight spokes and a paddle on each, which read as a star.
static func water_wheel() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(0.14, 0.14, 1.5), Vector3.ZERO, _frame)       # the axle, poking out of both frames

	for side in [-0.42, 0.42]:
		_box(root, Vector3(0.3, 0.3, 0.12), Vector3(0.0, 0.0, side), _frame)           # a hub block on the axle

		for i in 10:
			var angle: float = TAU * float(i) / 10.0
			var spoke: Node3D = Node3D.new()
			spoke.rotation = Vector3(0.0, 0.0, angle)
			_box(spoke, Vector3(0.07, 0.86, 0.08), Vector3(0.0, 0.5, side), _frame)
			var rim: Node3D = Node3D.new()
			rim.rotation = Vector3(0.0, 0.0, angle + PI / 10.0)
			_box(rim, Vector3(0.64, 0.09, 0.09), Vector3(0.0, 0.93, side), _frame)   # a rim segment between two spoke ends
			root.add_child(spoke)
			root.add_child(rim)

	for i in 10:
		var paddle: Node3D = Node3D.new()
		paddle.rotation = Vector3(0.0, 0.0, TAU * float(i) / 10.0)
		var slant: Node3D = Node3D.new()
		slant.position = Vector3(0.0, 0.98, 0.0)
		slant.rotation = Vector3(0.0, 0.0, deg_to_rad(18.0))                               # slanted, so it scoops
		_box(slant, Vector3(0.1, 0.34, 0.9), Vector3.ZERO, _planks)
		paddle.add_child(slant)
		root.add_child(paddle)

	return root


# A shared log along x, `length` m long and `thick` m across (5-sided when far), made once per variant and reused by every piece.
static func _log_mesh(length: float, thick: float, far: bool) -> CylinderMesh:
	var key: String = "log_%.2f_%.2f_%s" % [length, thick, far]

	if not _meshes.has(key):
		var m: CylinderMesh = CylinderMesh.new()
		m.top_radius = thick * 0.5
		m.bottom_radius = thick * 0.5
		m.height = length
		m.radial_segments = 5 if far else 6
		m.rings = 1
		_meshes[key] = m

	return _meshes[key]


static func _log_at(parent: Node3D, length: float, thick: float, at: Vector3, far: bool, mat: StandardMaterial3D = null) -> void:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.mesh = _log_mesh(length, thick, far)
	mesh.material_override = mat if mat != null else _log
	mesh.rotation = Vector3(0.0, 0.0, PI * 0.5)
	mesh.position = at
	parent.add_child(mesh)


# A cedar log wall 2 m wide, 8 courses of 0.3 m milled logs (2.4 m): every log stays inside the piece, no ends poke out. Odd courses are 0.3 m shorter so a saddle-notch gap is left
# at each end where a connecting wall's logs pass; a dark notch block marks it. Length and tone vary a little per course from a fixed seed (never changes between frames).
# About 290 triangles near (6-sided logs and notch blocks), 160 far (5-sided logs, no notch blocks).
static func log_wall(far: bool = false) -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4242

	for course in 8:
		var y: float = 0.15 + 0.3 * float(course)
		var odd: bool = course % 2 == 1
		var length: float = (1.7 if odd else 2.0) - rng.randf_range(0.0, 0.04)
		_log_at(root, length, 0.3, Vector3(0.0, y, 0.0), far, _cedar)

		if odd and not far:
			for x in [-0.93, 0.93]:
				_box(root, Vector3(0.14, 0.12, 0.3), Vector3(x, y, 0.0), _cedar_dark)

	# A cedar log home wall (Dave 5 Dec 2026): milled logs coped tight on each other, no clay chinking. The core behind them, the wall's full 2 x 2.4 m, is the dark
	# shadow line where two logs meet (round logs touch only along a line; physical world audit round 5, 23 Nov 2026: daylight showed through every join without it).
	_box(root, Vector3(2.0, 2.4, 0.12), Vector3(0.0, 1.2, 0.0), _cedar_dark)
	_solid(root, Vector3(2.0, 2.4, 0.3), Vector3(0.0, 1.2, 0.0))
	return root


# A woodworking table, 2 m by 1 m: a heavy plank top on thick legs with a side vice at one end and a row of clamps along the back.
static func woodworking_table() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(2.0, 0.12, 0.9), Vector3(0.0, 0.9, 0.0), _planks)

	for x in [-0.85, 0.85]:
		for z in [-0.35, 0.35]:
			_box(root, Vector3(0.14, 0.86, 0.14), Vector3(x, 0.43, z), _frame)

	_box(root, Vector3(1.7, 0.08, 0.1), Vector3(0.0, 0.25, 0.0), _frame)
	_box(root, Vector3(0.12, 0.2, 0.3), Vector3(1.05, 0.88, 0.0), _frame)
	_box(root, Vector3(0.1, 0.1, 0.5), Vector3(1.2, 0.9, 0.0), _planks)

	for k in 3:
		_box(root, Vector3(0.06, 0.2, 0.06), Vector3(-0.6 + 0.4 * float(k), 1.06, -0.38), _frame)

	_solid(root, Vector3(2.0, 1.0, 0.9), Vector3(0.0, 0.5, 0.0))
	return root


# A ceiling piece 2 by 2 m: planks seen from below and above with three joists under them (0.1 m thick plus the joists, 0.2 m in all); about 50 triangles.
static func ceiling() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(2.0, 0.08, 2.0), Vector3(0.0, 0.0, 0.0), _planks)

	for x in [-0.66, 0.0, 0.66]:
		_box(root, Vector3(0.12, 0.12, 2.0), Vector3(x, -0.1, 0.0), _frame)

	_solid(root, Vector3(2.0, 0.2, 2.0), Vector3(0.0, -0.04, 0.0))
	return root


# A flat tarred roof 2 m square: a thin slab in rough tar-black material with a low lip round the edge; about 60 triangles.
static func flat_roof() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(2.0, 0.1, 2.0), Vector3(0.0, 0.0, 0.0), _tar)

	for z in [-0.97, 0.97]:
		_box(root, Vector3(2.0, 0.07, 0.06), Vector3(0.0, 0.08, z), _tar)

	for x in [-0.97, 0.97]:
		_box(root, Vector3(0.06, 0.07, 1.88), Vector3(x, 0.08, 0.0), _tar)

	_solid(root, Vector3(2.0, 0.15, 2.0), Vector3(0.0, 0.02, 0.0))
	return root


# A split-log brace along the bottom edge of a wall or ceiling piece: a quarter of a log (a square-ish timber turned 45 degrees) `length` m long (small 1, medium 2, large 3).
# Wood only: never put it on a stone piece.
static func brace(length: float = 2.0) -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	var timber: MeshInstance3D = MeshInstance3D.new()
	var shape: BoxMesh = BoxMesh.new()
	shape.size = Vector3(length, 0.12, 0.12)
	timber.mesh = shape
	timber.material_override = _log
	timber.rotation = Vector3(PI * 0.25, 0.0, 0.0)
	timber.position = Vector3(0.0, 0.08, 0.0)
	root.add_child(timber)
	return root


# A stick or log rotated to run from `a` to `b` (a thin box; local to the piece).
static func _rod(parent: Node3D, a: Vector3, b: Vector3, thick: float, material: StandardMaterial3D) -> void:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var shape: BoxMesh = BoxMesh.new()
	var length: float = a.distance_to(b)
	shape.size = Vector3(thick, length, thick)
	mesh.mesh = shape
	mesh.material_override = material
	mesh.position = (a + b) * 0.5
	var up: Vector3 = (b - a).normalized()
	var axis: Vector3 = Vector3.UP.cross(up)

	if axis.length() > 0.0001:
		mesh.basis = Basis(axis.normalized(), Vector3.UP.angle_to(up))

	parent.add_child(mesh)


# A crooked pole between two points (a four-sided stick with caps: cheap), for the rough bed's frame of sticks and branches.
static func _pole(parent: Node3D, a: Vector3, b: Vector3, radius: float, material: StandardMaterial3D, sides: int = 4) -> void:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var shape: CylinderMesh = CylinderMesh.new()
	shape.top_radius = radius * 0.8
	shape.bottom_radius = radius
	shape.height = a.distance_to(b)
	shape.radial_segments = sides
	shape.rings = 1
	mesh.mesh = shape
	mesh.material_override = material
	mesh.position = (a + b) * 0.5
	var up: Vector3 = (b - a).normalized()
	var axis: Vector3 = Vector3.UP.cross(up)

	if axis.length() > 0.0001:
		mesh.basis = Basis(axis.normalized(), Vector3.UP.angle_to(up))

	parent.add_child(mesh)


# A rough bed (Dave 24 Oct; reworked 2026-10-31: "sticks and branches, bedding very rough like a manger"), about 2.0 by 0.9 m, walk-over height 0.45 m: a low frame of crooked sticks and forked branches
# (irregular lengths, thin sticks lashed across, nothing machined), and a loose uneven heap of straw, dry grass and fern fronds overflowing the frame like hay in a manger, stalks sticking out over the edges
# and a few loose bits on the ground, in dull yellow-brown and green-brown. No cloth, no blanket, no neat mattress (those are for the straw and feather beds).
static func rough_bed() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 77
	var bark: StandardMaterial3D = _tone_mat(Color(0.34, 0.24, 0.15))
	var bark_pale: StandardMaterial3D = _tone_mat(Color(0.46, 0.34, 0.2))
	var twine: StandardMaterial3D = _tone_mat(Color(0.7, 0.62, 0.38))
	var hay: Array = [_thatch, _tone_mat(Color(0.42, 0.4, 0.2)), _thatch, _tone_mat(Color(0.36, 0.38, 0.2))]      # two lumps with the striped straw texture (stalks show), two flat green-brown (fern and leaves)

	for sx in [-1.0, 1.0]:   # forked branches for legs: a stem with a short side fork, a little out of true
		for sz in [-1.0, 1.0]:
			var foot: Vector3 = Vector3(sx * (0.85 + rng.randf_range(-0.04, 0.04)), 0.0, sz * (0.38 + rng.randf_range(-0.03, 0.03)))
			var top: Vector3 = foot + Vector3(rng.randf_range(-0.04, 0.04), 0.3 + rng.randf_range(-0.02, 0.03), rng.randf_range(-0.04, 0.04))
			_pole(root, foot, top, 0.032, bark)
			_pole(root, foot.lerp(top, 0.55), top + Vector3(sx * 0.1, 0.07, 0.0), 0.02, bark_pale)

	for sz in [-1.0, 1.0]:   # two long crooked rails, each two sticks meeting in a bend, of different length
		var z0: float = sz * 0.4 + rng.randf_range(-0.03, 0.03)
		var bend: Vector3 = Vector3(rng.randf_range(-0.3, 0.3), 0.3 + rng.randf_range(-0.03, 0.05), z0 + rng.randf_range(-0.04, 0.04))
		_pole(root, Vector3(-1.05 + rng.randf_range(0.0, 0.1), 0.29, z0), bend, 0.034, bark)
		_pole(root, bend, Vector3(1.0 + rng.randf_range(-0.1, 0.05), 0.3, z0 + rng.randf_range(-0.03, 0.03)), 0.03, bark_pale)

	for sx in [-1.0, 1.0]:   # the end rails across, sticking out a little past the long rails
		_pole(root, Vector3(sx * 0.9, 0.3, -0.5 + rng.randf_range(0.0, 0.06)), Vector3(sx * 0.9 + rng.randf_range(-0.04, 0.04), 0.3, 0.5 - rng.randf_range(0.0, 0.06)), 0.03, bark)

	for k in 6:   # thin sticks laid across the frame as the base, lashed
		var x: float = -0.8 + 0.32 * float(k) + rng.randf_range(-0.04, 0.04)
		_pole(root, Vector3(x, 0.34, -0.46 - rng.randf_range(0.0, 0.07)), Vector3(x + rng.randf_range(-0.05, 0.05), 0.34, 0.46 + rng.randf_range(0.0, 0.07)), 0.014, bark_pale)

	for sx in [-0.9, 0.9]:   # twine wraps at the corners
		for sz in [-0.4, 0.4]:
			_cyl(root, 0.045, 0.025, Vector3(sx, 0.3, sz), twine, 5)

	# The bedding: a loose heap in dull yellow-brown and green-brown, lumpy, higher at the head, spilling over both long rails.
	_dome(root, 0.58, Vector3(0.0, 0.3, 0.0), Vector3(1.75, 0.55, 0.85), hay[0], 8, 3)
	_dome(root, 0.34, Vector3(-0.2, 0.33, 0.0), Vector3(1.3, 0.55, 0.9), hay[1], 6, 3)

	for k in 5:
		var p: Vector3 = Vector3(rng.randf_range(-0.8, 0.8), 0.38 + rng.randf_range(0.0, 0.12), rng.randf_range(-0.38, 0.38))
		_dome(root, rng.randf_range(0.2, 0.3), p, Vector3(rng.randf_range(1.0, 1.6), rng.randf_range(0.5, 0.9), rng.randf_range(0.8, 1.2)), hay[k % 4], 6, 3)

	_dome(root, 0.3, Vector3(0.7, 0.4, 0.0), Vector3(0.8, 0.8, 1.6), hay[2], 7, 3)         # a bigger pile at the head end

	for k in 4:   # a few fern fronds laid on top: long thin leaves in green-brown
		_box_rot(root, Vector3(0.45, 0.01, 0.1), Vector3(-0.6 + 0.4 * float(k), 0.5, rng.randf_range(-0.2, 0.2)), Vector3(0.0, rng.randf() * TAU, 0.15), hay[1 + (k % 2) * 2])

	for k in 12:   # stalks sticking out over the edges (and a few over the ends)
		var side: float = 1.0 if k % 2 == 0 else -1.0
		var x: float = -0.9 + 1.8 * fposmod(float(k) * 0.37, 1.0)
		var length: float = rng.randf_range(0.35, 0.7)
		_box_rot(root, Vector3(0.012, 0.012, length), Vector3(x, 0.38 - rng.randf_range(0.0, 0.1), side * (0.5 + length * 0.3)), Vector3(side * 0.35, rng.randf_range(-0.4, 0.4), 0.0), hay[k % 4])

	for k in 8:   # loose bits on the ground round the bed
		var ang: float = TAU * float(k) / 8.0 + 0.3
		_box_rot(root, Vector3(rng.randf_range(0.25, 0.5), 0.01, 0.014), Vector3(cos(ang) * (1.0 + rng.randf_range(0.0, 0.2)), 0.008, sin(ang) * (0.62 + rng.randf_range(0.0, 0.2))), Vector3(0.0, rng.randf() * TAU, 0.0), hay[k % 4])

	# Dave 4 Nov 2026: the bed was too short to lie on. Drawn 1.15 times longer (2.3 m), and turned so its long side runs along z like its
	# footprint, the head pile toward +z where the lie pose puts the head (E on the bed lays the player along it).
	var outer: Node3D = Node3D.new()
	root.scale = Vector3(1.15, 1.0, 1.0)
	root.rotation.y = -PI * 0.5
	outer.add_child(root)
	_solid(outer, Vector3(0.9, 0.45, 2.3), Vector3(0.0, 0.225, 0.0))
	return outer


# A thatch wall piece (Dave 24 Oct: 20 twine, 50 thatch, 15 sticks), 2 m by 2.4 m, 0.25 m thick: a frame of sticks and rails filled with thick courses of straw bundles,
# each course a little out of line with the next, bound with twine bands. Shaggy at the top edge.
static func thatch_wall() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()

	for x in [-0.95, 0.95]:
		_box(root, Vector3(0.1, 2.4, 0.18), Vector3(x, 1.2, 0.0), _frame)

	_box(root, Vector3(2.0, 0.1, 0.18), Vector3(0.0, 2.35, 0.0), _frame)

	for k in 8:
		var y: float = 0.15 + 0.3 * float(k)
		var shift: float = 0.04 * float((k * 5) % 3 - 1)
		_box(root, Vector3(1.9, 0.3, 0.25 + 0.02 * float(k % 2)), Vector3(shift, y, 0.0), _thatch)

	for y in [0.6, 1.5]:
		_box(root, Vector3(1.96, 0.03, 0.27), Vector3(0.0, y, 0.0), _frame)        # twine band, dark against the straw

	for k in 5:
		_box(root, Vector3(0.12, 0.2, 0.2), Vector3(-0.8 + 0.4 * float(k), 2.45, 0.0), _thatch)    # shaggy top edge

	_solid(root, Vector3(2.0, 2.4, 0.25), Vector3(0.0, 1.2, 0.0))
	return root


# A tripod pot (cooking station tier 1, Dave 24 Oct): three sticks lashed at the top over the fire, a round blackened pot hanging on a chain, a ring of stones under it.
# Sized for the firewood fire (Dave 1 Nov): its flames are 0.8 m tall, so the pot's base hangs at 0.8 m and the tips lick it; over the stick fire it simply hangs high.
static func tripod_pot() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	var top: Vector3 = Vector3(0.0, 1.75, 0.0)

	for k in 3:
		var a: float = TAU * float(k) / 3.0 + 0.3
		_rod(root, Vector3(cos(a) * 0.85, 0.0, sin(a) * 0.85), top + Vector3(cos(a) * 0.04, 0.0, sin(a) * 0.04), 0.06, _log)

	_box(root, Vector3(0.12, 0.08, 0.12), Vector3(0.0, 1.75, 0.0), _frame)           # the lashing
	_rod(root, Vector3(0.0, 1.71, 0.0), Vector3(0.0, 1.2, 0.0), 0.02, _pot)          # chain

	var pot: MeshInstance3D = MeshInstance3D.new()
	var bowl: SphereMesh = SphereMesh.new()
	bowl.radius = 0.24
	bowl.height = 0.4
	bowl.radial_segments = 10
	bowl.rings = 5
	pot.mesh = bowl
	pot.material_override = _pot
	pot.position = Vector3(0.0, 1.0, 0.0)
	root.add_child(pot)
	_box(root, Vector3(0.4, 0.04, 0.4), Vector3(0.0, 1.19, 0.0), _pot)             # the rim

	for k in 7:
		var a: float = TAU * float(k) / 7.0
		_box(root, Vector3(0.16, 0.1, 0.16), Vector3(cos(a) * 0.36, 0.05, sin(a) * 0.36), _stone)

	_solid(root, Vector3(0.9, 0.6, 0.9), Vector3(0.0, 0.3, 0.0))
	return root


static func _cyl(parent: Node3D, radius: float, height: float, at: Vector3, material: StandardMaterial3D, sides: int = 14, top_radius: float = -1.0) -> MeshInstance3D:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var shape: CylinderMesh = CylinderMesh.new()
	shape.top_radius = radius if top_radius < 0.0 else top_radius
	shape.bottom_radius = radius
	shape.height = height
	shape.radial_segments = sides
	shape.rings = 1
	mesh.mesh = shape
	mesh.material_override = material
	mesh.position = at
	parent.add_child(mesh)
	return mesh


# A clay dome: the upper half of a sphere squashed to `scale`, resting on y = at.y.
static func _dome(parent: Node3D, radius: float, at: Vector3, scale: Vector3, material: StandardMaterial3D, segments: int = 16, rings: int = 6) -> void:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var shape: SphereMesh = SphereMesh.new()
	shape.radius = radius
	shape.height = radius
	shape.is_hemisphere = true
	shape.radial_segments = segments
	shape.rings = rings
	mesh.mesh = shape
	mesh.material_override = material
	mesh.position = at
	mesh.scale = scale
	parent.add_child(mesh)


# --- BUGLIST-002 (Dave 13 Nov 2026): a doorway is an empty frame, a door a separate piece that fills it. The openings, shared by the frames below, the doors at the end of
# this file and the server's door rules: single 1.0 x 2.0 m clear in a 2 m piece, double 2.0 x 2.0 m in a 4 m piece (a piece is twice as wide as its gap). An arched
# opening keeps that envelope with a rounded top: the single a semicircle (radius 0.5 m), the double one segmental arch over the 2 m span (radius 1.25 m), both springing
# at 1.5 m with the crown at 2.0 m. Frame and door collision follow the curve in steps; no solid stands inside the clear opening.
const ARCH_SPRING := 1.5
const ARCH_CROWN := 2.0
const ARCH_STEPS := 6        # collision steps up each side of an arch (a step is about 8 cm high)
const ARCH_FILL := 12        # steps of the drawn wall between the curve and the corners (finer: the arch ring covers what is left)


static func _gap_of(opening: String) -> float:
	return 2.0 if opening in ["double", "double_arched"] else 1.0


static func _is_arched(opening: String) -> bool:
	return opening in ["single_arched", "double_arched"]


# The radius of the arch over a gap `gap` wide, 0.5 m from the springing to the crown.
static func _arch_radius(gap: float) -> float:
	var half: float = gap * 0.5
	var rise: float = ARCH_CROWN - ARCH_SPRING
	return (half * half + rise * rise) / (2.0 * rise)


# Half the clear width at height y: the gap's half up to the springing, then the arch, nothing over the crown.
static func _arch_half(gap: float, y: float) -> float:
	var half: float = gap * 0.5

	if y <= ARCH_SPRING:
		return half

	if y >= ARCH_CROWN:
		return 0.0

	var r: float = _arch_radius(gap)
	var d: float = y - (ARCH_CROWN - r)
	return minf(half, sqrt(maxf(r * r - d * d, 0.0)))


# The height of the arch's underside at x (the springing beyond the gap's half).
static func _arch_top(gap: float, x: float) -> float:
	var r: float = _arch_radius(gap)

	if absf(x) >= gap * 0.5:
		return ARCH_SPRING

	return ARCH_CROWN - r + sqrt(maxf(r * r - x * x, 0.0))


# The solid parts of a doorway wall piece `thick` deep: the two side blocks (each half the gap wide), the wall over the opening and, for an arch, the steps between the curve
# and the corners. Each step stops at the widest the opening is within it, so no solid stands in the clear passage.
static func _frame_solids(root: Node3D, opening: String, thick: float) -> void:
	var gap: float = _gap_of(opening)
	var half: float = gap * 0.5

	for s in [-1.0, 1.0]:
		_solid(root, Vector3(half, 2.4, thick), Vector3(s * gap * 0.75, 1.2, 0.0))

	_solid(root, Vector3(gap, 2.4 - ARCH_CROWN, thick), Vector3(0.0, (ARCH_CROWN + 2.4) * 0.5, 0.0))

	if _is_arched(opening):
		_arch_steps(root, gap, ARCH_STEPS, thick, null)


# The wall between an arch and the square corners above the springing as `steps` stacked boxes on each side. A box spans from the opening's width at its foot (never inside
# the opening) to the gap's half. With no material it is `thick` deep collision. Drawn (material given) it is the wall's own surface and uses the opening's width at the
# box's head instead, so it meets the curve and the ring over the join covers the little it overlaps.
static func _arch_steps(root: Node3D, gap: float, steps: int, thick: float, material: StandardMaterial3D) -> void:
	var half: float = gap * 0.5
	var rise: float = (ARCH_CROWN - ARCH_SPRING) / float(steps)

	for k in steps:
		var y0: float = ARCH_SPRING + rise * float(k)
		var w: float = _arch_half(gap, y0 + (rise if material != null else 0.0))
		var wide: float = half - w

		if wide < 0.01:
			continue

		for s in [-1.0, 1.0]:
			if material == null:
				_solid(root, Vector3(wide, rise, thick), Vector3(s * (w + half) * 0.5, y0 + rise * 0.5, 0.0))
			else:
				_box(root, Vector3(wide, rise, thick), Vector3(s * (w + half) * 0.5, y0 + rise * 0.5, 0.0), material)


# The arch's ring: `segs` boxes laid along the curve, `band` m radially (reaching `inset` m inside the clear curve), `depth` m through the wall, alternating `a` and `b`
# (voussoirs, bent timbers), from one springing over the crown to the other.
static func _arch_ring(root: Node3D, gap: float, segs: int, band: float, inset: float, depth: float, a: StandardMaterial3D, b: StandardMaterial3D) -> void:
	var half: float = gap * 0.5
	var r: float = _arch_radius(gap)
	var cy: float = ARCH_CROWN - r
	var a0: float = atan2(half, ARCH_SPRING - cy)
	var rm: float = r + band * 0.5 - inset
	var long: float = 2.0 * rm * sin(a0 / float(segs)) * 1.06

	for k in segs:
		var ang: float = lerpf(-a0, a0, (float(k) + 0.5) / float(segs))
		var at: Vector3 = Vector3(rm * sin(ang), cy + rm * cos(ang), 0.0)
		_box_rot(root, Vector3(long, band, depth), at, Vector3(0.0, 0.0, -ang), a if k % 2 == 0 else b)


# A thatch doorway (Dave 24 Oct: the thatch wall with a gap), 2.4 m high and 0.25 m thick, a 2 m piece with a one metre gap (a double: 4 m, 2 m gap): straw courses either side
# of the gap and over it, and a timber frame round the gap. An empty frame with no door (BUG-010, Dave 12 Nov 2026: a doorway is a framed opening, the door a separate item;
# BUGLIST-002): the solids stand only beside and over the gap (_frame_solids), so a player walks straight through it. An arched gap is rounded off with straw steps and
# a ring of bent sticks lashed together.
static func thatch_frame(opening: String = "single") -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	var gap: float = _gap_of(opening)
	var half: float = gap * 0.5
	var arched: bool = _is_arched(opening)
	var jamb: float = ARCH_SPRING if arched else 2.0

	for x in [-(gap - 0.05), gap - 0.05]:
		_box(root, Vector3(0.1, 2.4, 0.18), Vector3(x, 1.2, 0.0), _frame)

	for x in [-half, half]:
		_box(root, Vector3(0.1, jamb, 0.2), Vector3(x, jamb * 0.5, 0.0), _frame)         # the gap's jambs

	_box(root, Vector3(gap * 2.0, 0.1, 0.18), Vector3(0.0, 2.35, 0.0), _frame)

	for k in 8:
		var y: float = 0.15 + 0.3 * float(k)
		var shift: float = 0.04 * float((k * 5) % 3 - 1)
		var depth: float = 0.25 + 0.02 * float(k % 2)

		if y < 2.0:
			for s in [-1.0, 1.0]:
				_box(root, Vector3(half - 0.1, 0.3, depth), Vector3(s * (half + gap - 0.05) * 0.5 + shift * 0.5, y, 0.0), _thatch)        # the straw either side
		else:
			_box(root, Vector3(gap * 2.0 - 0.1, 0.3, depth), Vector3(shift, y, 0.0), _thatch)                        # and over the gap

	if arched:
		_box(root, Vector3(gap, 0.1, 0.24), Vector3(0.0, 2.05, 0.0), _thatch)
		_arch_steps(root, gap, ARCH_FILL, 0.24, _thatch)
		_arch_ring(root, gap, 10 if gap < 1.5 else 8, 0.1, 0.045, 0.27, _log, _frame)     # bent sticks, lashed
	else:
		_box(root, Vector3(gap, 0.1, 0.22), Vector3(0.0, 2.05, 0.0), _frame)            # the lintel

	_frame_solids(root, opening, 0.25)
	return root


# A thatch roof panel (Crude - Roof 45 and 65, BUG-011): a sloped panel only, no posts or legs, 2 m wide (a wall's length) over a 2 m horizontal run, rising
# `slope_deg` from its low edge. The piece's spot is its middle and it rises toward -Z, so its low edge's middle is (0, -rise / 2, +1) and its high edge's
# (0, +rise / 2, -1), the two ends that rest on a wall top, a ceiling edge or another panel (placement_rules.gd roof_panel_spot). Straw bundles laid down the
# slope over three rafters of sticks, a shaggy row along the low eave, and a slab collider as thick as the thatch, tilted with it.
static func thatch_roof(slope_deg: float = 45.0) -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	var tilt: float = deg_to_rad(slope_deg)
	var length: float = 2.0 / cos(tilt)         # down the slope, for a 2 m run

	_box_rot(root, Vector3(2.0, 0.16, length), Vector3.ZERO, Vector3(tilt, 0.0, 0.0), _thatch)               # the slab of straw bundles

	for x in [-0.85, 0.0, 0.85]:
		_box_rot(root, Vector3(0.1, 0.1, length), Vector3(x, 0.0, 0.0) + _roof_off(tilt, -0.1), Vector3(tilt, 0.0, 0.0), _frame)   # a rafter under it

	for k in 6:
		_box_rot(root, Vector3(0.16, 0.18, 0.14), Vector3(-0.85 + 0.34 * float(k), 0.0, 0.0) + _roof_along(tilt, length * 0.5), Vector3(tilt, 0.0, 0.0), _thatch)   # the shaggy low eave

	_solid(root, Vector3(2.0, 0.16, length), Vector3.ZERO, Vector3(tilt, 0.0, 0.0))
	return root


# A point `d` metres down the slope of a panel tilted `tilt` about X (its +Z end is the low one), and `d` metres off its face, in the panel's own space.
static func _roof_along(tilt: float, d: float) -> Vector3:
	return Vector3(0.0, -sin(tilt) * d, cos(tilt) * d)


static func _roof_off(tilt: float, d: float) -> Vector3:
	return Vector3(0.0, cos(tilt) * d, sin(tilt) * d)


# A thatch foundation (tier 1, Dave and Tyler 24 Oct). Dave 10 Nov 2026: it works exactly like the stone foundation, so it has the same body, 4 m square
# and 2 m deep, from 0.3 m above the spot down 1.7 m below it. Only the look differs: woven sticks round the sides, straw bundles laid side by side on
# top (each a little out of line), a log along every top edge and a stake at each corner.
static func thatch_floor() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(3.96, 2.0, 3.96), Vector3(0.0, -0.7, 0.0), _logs)                # the packed stick body

	for k in 8:
		var z: float = -1.75 + 0.5 * float(k)
		var shift: float = 0.04 * float((k * 5) % 3 - 1)
		_box(root, Vector3(3.8, 0.06 + 0.01 * float(k % 2), 0.5), Vector3(shift, 0.31, z), _thatch)

	for z in [-1.96, 1.96]:
		_box(root, Vector3(4.0, 0.12, 0.1), Vector3(0.0, 0.26, z), _log)

	for x in [-1.96, 1.96]:
		_box(root, Vector3(0.1, 0.12, 3.82), Vector3(x, 0.26, 0.0), _log)

	for x in [-1.96, 1.96]:
		for z in [-1.96, 1.96]:
			_box(root, Vector3(0.14, 2.1, 0.14), Vector3(x, -0.67, z), _frame)

	_solid(root, Vector3(4.0, 2.0, 4.0), Vector3(0.0, -0.7, 0.0))
	return root


# The Refined - Foundation (Dave 10 Nov 2026): works exactly like the stone foundation, the same body 4 m square and 2 m deep from 0.3 m above the spot.
# Seven-tier ladder: sawn planks, not logs (logs are the Rustic tier): closed in with boards on a squared-timber frame, a post at each corner and a rail
# round the middle, boards laid across the top and a squared timber along every top edge.
static func wood_foundation() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(3.96, 2.0, 3.96), Vector3(0.0, -0.7, 0.0), _planks)              # the boarded sides

	for x in [-1.96, 1.96]:
		for z in [-1.96, 1.96]:
			_box(root, Vector3(0.16, 2.0, 0.16), Vector3(x, -0.7, z), _frame)            # the corner posts

	_box(root, Vector3(4.0, 0.12, 4.0), Vector3(0.0, -0.6, 0.0), _frame)                 # the rail round the middle

	for k in 8:
		_box(root, Vector3(3.8, 0.05, 0.47), Vector3(0.0, 0.305, -1.75 + 0.5 * float(k)), _planks)

	for z in [-1.94, 1.94]:
		_box(root, Vector3(4.0, 0.14, 0.14), Vector3(0.0, 0.24, z), _frame)

	for x in [-1.94, 1.94]:
		_box(root, Vector3(0.14, 0.14, 3.74), Vector3(x, 0.24, 0.0), _frame)

	_solid(root, Vector3(4.0, 2.0, 4.0), Vector3(0.0, -0.7, 0.0))
	return root


# A clay hearth (cooking station tier 2), about 1.2 m by 0.9 m, 0.6 m high: a round bowl of fired clay on a ring of stones with a sooty hollow and ash for the fire,
# and a curved clay back wall behind it.
static func clay_hearth() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	_cyl(root, 0.5, 0.12, Vector3(0.0, 0.06, 0.0), _stone, 12)                           # the stone base
	_cyl(root, 0.46, 0.22, Vector3(0.0, 0.23, 0.0), _clay, 12, 0.4)                       # the clay bowl, narrowing up
	var rim: MeshInstance3D = MeshInstance3D.new()
	var ring: TorusMesh = TorusMesh.new()
	ring.inner_radius = 0.3
	ring.outer_radius = 0.44
	ring.rings = 12
	ring.ring_segments = 5
	rim.mesh = ring
	rim.material_override = _clay
	rim.position = Vector3(0.0, 0.36, 0.0)
	root.add_child(rim)                                                                   # the rolled rim
	_cyl(root, 0.33, 0.02, Vector3(0.0, 0.34, 0.0), _tar, 14)                              # the soot-black hollow
	_cyl(root, 0.2, 0.02, Vector3(0.0, 0.355, 0.0), _earth, 10)                            # the ash bed

	for k in 7:
		var a: float = TAU * float(k) / 7.0 + 0.2
		_stone_at(root, Vector3(cos(a) * 0.52, 0.07, sin(a) * 0.52), a)

	for k in 3:
		var a: float = PI * (1.25 + 0.25 * float(k))
		_box_rot(root, Vector3(0.4, 0.5, 0.12), Vector3(cos(a) * 0.45, 0.62, sin(a) * 0.45), Vector3(0.0, -a - PI * 0.5, 0.0), _clay)   # the curved back wall, three flat facets

	_solid(root, Vector3(1.2, 0.6, 0.9), Vector3(0.0, 0.3, 0.0))
	return root


const SIMPLE_SNARE_MODEL := "res://assets/traps/simple_snare.glb"
static var _simple_snare: PackedScene = null   # loaded once, the first time a snare is drawn
static var _simple_snare_looked: bool = false   # whether that load was tried (the file may be missing)
# The posts pushed into the ground, as a real snare's stakes are: the model's three feet (x -0.24, 0, +0.23) all end on its y 0, so the frame
# is sunk this far and they stay in the ground on a slight slope or bump under its 0.62 m. At 3 cm the gate pictures (22 Nov 2026) still showed
# a gap between the feet and their shadows; the cause is not proven (the outdoor sun's shadow bias also pulls thin things' shadows off them),
# so 5 cm, which is how far a real stake goes in, and the rig's "clearance" line measures the feet against the ground.
# The noose's bottom is at y 0.11 to 0.12 in the model, so it hangs 6 to 7 cm above the ground: three to four fingers, as snarers set it for rabbits.
const SIMPLE_SNARE_SINK_M := 0.05


# A set Simple snare: Dave's model (22 Nov 2026, tools/items/prepare_item_model.py: 0.62 m wide, 0.5 m high, floor on y 0, the
# noose's bottom 11 cm above its floor; the model is sunk 5 cm; 5,000 triangles), standing across the run so a rabbit coming along it (along z) puts its
# head through. The stub below stands in while the file is missing or not imported yet. The carried item keeps its parcel look.
static func snare_trap() -> Node3D:
	if not _simple_snare_looked:
		_simple_snare_looked = true
		_simple_snare = load(SIMPLE_SNARE_MODEL) as PackedScene if ResourceLoader.exists(SIMPLE_SNARE_MODEL) else null

	if _simple_snare != null:
		var model: Node3D = _simple_snare.instantiate() as Node3D

		if model != null:
			var root: Node3D = Node3D.new()   # the placed piece's transform goes on this root, so the model's own sink below stays
			model.position.y = -SIMPLE_SNARE_SINK_M
			root.add_child(model)
			return root

	return _snare_stub()


# The old stub look (a bent stick with a twine loop), 0.4 m wide, 0.55 m high.
static func _snare_stub() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	_rod(root, Vector3(-0.2, 0.0, 0.0), Vector3(-0.2, 0.55, 0.0), 0.02, _log)             # the bent stick
	_rod(root, Vector3(-0.2, 0.55, 0.0), Vector3(0.2, 0.35, 0.0), 0.012, _frame)           # the arm over the path
	_rod(root, Vector3(-0.2, 0.0, 0.0), Vector3(-0.2, 0.06, 0.0), 0.05, _log)              # the peg driven into the ground
	var ring: int = 10

	for k in ring:   # the wire loop hanging in the path: ten short rods round a circle 22 cm across
		var a0: float = TAU * float(k) / float(ring)
		var a1: float = TAU * float(k + 1) / float(ring)
		_rod(root, Vector3(0.2 + cos(a0) * 0.11, 0.3 + sin(a0) * 0.11, 0.0), Vector3(0.2 + cos(a1) * 0.11, 0.3 + sin(a1) * 0.11, 0.0), 0.008, _steel)

	_rod(root, Vector3(0.2, 0.19, 0.0), Vector3(0.2, 0.0, 0.0), 0.012, _frame)             # the stake it is tied to
	return root


static func _stone_at(parent: Node3D, at: Vector3, angle: float) -> void:
	_box_rot(parent, Vector3(0.2, 0.14, 0.14), at, Vector3(0.0, -angle, 0.0), _stone)


static func _box_rot(parent: Node3D, size: Vector3, at: Vector3, rotation: Vector3, material: StandardMaterial3D) -> void:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var shape: BoxMesh = BoxMesh.new()
	shape.size = size
	mesh.mesh = shape
	mesh.material_override = material
	mesh.position = at
	mesh.rotation = rotation
	parent.add_child(mesh)


# A flat chip or shaving lying on a surface: one quad (two triangles) seen from above, turned `yaw` about its middle.
static func _chip(parent: Node3D, size: Vector2, at: Vector3, yaw: float, material: StandardMaterial3D) -> void:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var shape: PlaneMesh = PlaneMesh.new()
	shape.size = size
	mesh.mesh = shape
	mesh.material_override = material
	mesh.position = at
	mesh.rotation = Vector3(0.0, yaw, 0.0)
	parent.add_child(mesh)


# A brick oven (cooking station tier 3), 1.8 m by 1.4 m, 1.2 m high: a base of fitted stone, a clay dome over it, an arched dark mouth with a stone surround at the front,
# and a round stone flue on top at the back.
static func oven() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(1.8, 0.5, 1.4), Vector3(0.0, 0.25, 0.0), _stone)
	_box(root, Vector3(1.86, 0.06, 1.46), Vector3(0.0, 0.53, 0.0), _stone)                 # a lip round the top of the base
	_dome(root, 0.7, Vector3(0.0, 0.56, 0.0), Vector3(1.2, 0.95, 0.95), _clay)             # the clay dome
	_box(root, Vector3(0.62, 0.34, 0.1), Vector3(0.0, 0.76, 0.66), _tar)                   # the mouth
	_box_rot(root, Vector3(0.3, 0.3, 0.1), Vector3(0.0, 0.92, 0.66), Vector3(0.0, 0.0, PI * 0.25), _tar)   # its rounded top, a turned square
	_box(root, Vector3(0.82, 0.07, 0.14), Vector3(0.0, 0.57, 0.66), _stone)                # the sill
	_box(root, Vector3(0.1, 0.45, 0.14), Vector3(-0.38, 0.76, 0.65), _stone)              # the jambs
	_box(root, Vector3(0.1, 0.45, 0.14), Vector3(0.38, 0.76, 0.65), _stone)
	_cyl(root, 0.13, 0.4, Vector3(0.35, 1.1, -0.25), _stone, 10)                           # the flue
	_cyl(root, 0.09, 0.02, Vector3(0.35, 1.31, -0.25), _tar, 10)
	_solid(root, Vector3(1.8, 1.1, 1.4), Vector3(0.0, 0.55, 0.0))
	return root


# --- Building tiers (Sal's F-22 pieces: stairs, log, stone and brick walls, floors and roofs; Kathleen, 2026-10-31) ---
# Same footprints and heights as the wood pieces (wall 2 x 2.4 m, floor 2 x 2 m, roof slab 2.4 m square 2.5 m up) so they snap and stack the same way.
static var _brick: StandardMaterial3D
static var _slate: StandardMaterial3D
static var _tile: StandardMaterial3D
static var _flag: StandardMaterial3D
static var _mortar: StandardMaterial3D
static var _concrete: StandardMaterial3D      # Engineered and Fortified (seven-tier ladder): cast concrete, pale grey, board-form lines


static func _tier_materials() -> void:
	_materials()

	if _brick != null:
		return

	_brick = _blocks_material(Color(0.62, 0.3, 0.2), 12, 101, 0.28)      # fired brick: red-brown, twelve courses a tile, dark mortar joints
	_slate = _blocks_material(Color(0.3, 0.32, 0.35), 6, 103, 0.3)       # slate: blue-grey overlapping courses
	_tile = _blocks_material(Color(0.7, 0.36, 0.2), 8, 107, 0.25)        # clay roof tiles: orange-red courses
	_flag = _blocks_material(Color(0.52, 0.5, 0.46), 2, 109, 0.3)        # flagstones: big slabs, wide joints
	_mortar = _blocks_material(Color(0.62, 0.6, 0.55), 1, 113, 0.2)
	_concrete = _blocks_material(Color(0.6, 0.59, 0.56), 3, 127, 0.1)


# A straight flight of stairs 1 m wide and 4.0 m long (z) rising 4.0 m (one storey, newWallPlan.md 10 item 5): sixteen treads of 0.25 m, two side stringers.
# Mesh runs from z = +2.0 (the foot, on the ground) to z = -2.0 (the top). Collision is the stepped blocks themselves (a step of 0.25 m is under the 0.5 m
# step-up). Walking up it needs the climb code (structures.json note).
# `width` and `steps` (Stairs 2x2, Dave 31 Dec 2026, design/STAIRS_2X2_PLAN.md): 2 m wide, eight 0.25 m steps, 2 m long and 2 m up; the defaults are the 4 m flight.
const STAIR_STEPS := 16
const STAIR_STEP_M := 0.25
const STAIRS_2X2_STEPS := 8
const STAIRS_2X2_WIDTH_M := 2.0

static func stairs(width: float = 1.0, steps: int = STAIR_STEPS) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var half: float = STAIR_STEP_M * float(steps) * 0.5
	var rise: float = STAIR_STEP_M * float(steps)

	for i in steps:
		var top: float = STAIR_STEP_M * float(i + 1)
		var z: float = half - STAIR_STEP_M * float(i)
		_box(root, Vector3(width - 0.1, 0.06, 0.27), Vector3(0.0, top - 0.03, z - 0.125), _planks)      # the tread
		_box(root, Vector3(width - 0.1, 0.2, 0.03), Vector3(0.0, top - 0.16, z - 0.005), _frame)      # the riser
		_solid(root, Vector3(width - 0.1, STAIR_STEP_M, STAIR_STEP_M), Vector3(0.0, top - 0.125, z - 0.125))

	for x in [-(width * 0.5 - 0.03), width * 0.5 - 0.03]:
		var stringer: MeshInstance3D = MeshInstance3D.new()
		var plank: BoxMesh = BoxMesh.new()
		plank.size = Vector3(0.06, 0.2, rise * 1.4142)
		stringer.mesh = plank
		stringer.material_override = _frame
		stringer.position = Vector3(x, rise * 0.5, 0.0)
		stringer.rotation = Vector3(atan2(rise, rise), 0.0, 0.0)
		root.add_child(stringer)

	return root


# A wall of one material (stone, brick) 2 m wide, 0.25 m thick, 2.4 m high with a coping slab on top and a corner block course at each end, so it reads as masonry and not a textured plank wall.
static func masonry_wall(material: String = "stone") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var body: StandardMaterial3D = _stone if material == "stone" else _brick
	_box(root, Vector3(2.0, 2.3, 0.25), Vector3(0.0, 1.15, 0.0), body)

	for k in 6:   # corner blocks at each end, alternating long and short courses
		var long: bool = k % 2 == 0
		for x in [-1.0, 1.0]:
			_box(root, Vector3(0.3 if long else 0.2, 0.36, 0.29), Vector3(x * (0.85 if long else 0.9), 0.2 + 0.38 * float(k), 0.0), _mortar if material == "stone" else _brick)

	_box(root, Vector3(2.04, 0.1, 0.33), Vector3(0.0, 2.35, 0.0), _flag if material == "stone" else _mortar)
	_solid(root, Vector3(2.0, 2.4, 0.3), Vector3(0.0, 1.2, 0.0))
	return root


# A ceiling 2 x 2 m, 0.12 m thick (like the plank floor), the floor of the storey above. Rustic to Superior (Kathleen, 10 Nov 2026): three sawn plank
# joists along X carry the tier's floor on top, so from below every timber-framed storey shows its joists. `kind` "log" (split logs side by side,
# flat faces up), "stone" (boards, a mortar bed and four big flagstones), "brick" (brick laid on boards); "concrete" (Engineered) is one cast slab
# with no joists.
static func tier_floor(kind: String = "stone") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	if kind != "concrete":
		for x in [-0.7, 0.0, 0.7]:
			_box(root, Vector3(0.12, 0.06, 2.0), Vector3(x, 0.03, 0.0), _frame)

	match kind:
		"log":
			for k in 7:   # seven split logs across the full 2 m (they spanned 1.96 m: a 4 cm gap of sky at every join of two log ceilings, round 5)
				_box(root, Vector3(2.0 / 7.0, 0.11, 2.0), Vector3(-1.0 + 2.0 / 7.0 * (float(k) + 0.5), 0.055, 0.0), _cedar)   # down to its spot: on a wall top no slit under it
				_box(root, Vector3(0.24, 0.01, 1.96), Vector3(-1.0 + 2.0 / 7.0 * (float(k) + 0.5), 0.115, 0.0), _planks)
		"stone":
			_box(root, Vector3(2.0, 0.02, 2.0), Vector3(0.0, 0.07, 0.0), _planks)
			_box(root, Vector3(2.0, 0.03, 2.0), Vector3(0.0, 0.095, 0.0), _mortar)

			for ix in 2:
				for iz in 2:
					_box(root, Vector3(0.94, 0.04, 0.94), Vector3(-0.49 + 0.98 * float(ix), 0.12, -0.49 + 0.98 * float(iz)), _flag)
		"concrete":
			_box(root, Vector3(2.0, 0.12, 2.0), Vector3(0.0, 0.06, 0.0), _concrete)
			_box(root, Vector3(2.0, 0.01, 0.02), Vector3(0.0, 0.125, 0.0), _pot)                # the cast joint across the slab
		_:
			_box(root, Vector3(2.0, 0.02, 2.0), Vector3(0.0, 0.07, 0.0), _planks)
			_box(root, Vector3(2.0, 0.04, 2.0), Vector3(0.0, 0.1, 0.0), _brick)
			_box(root, Vector3(2.0, 0.01, 0.03), Vector3(0.0, 0.125, 0.0), _mortar)

	_solid(root, Vector3(2.0, 0.12, 2.0), Vector3(0.0, 0.06, 0.0))
	return root


# A tier roof panel (GOALS-REPAIR A-35, A-36; Dave 14 Nov 2026: every tier has a Roof 45 and a Roof 65): Rustic, Refined, Sturdy, Superior, Engineered and
# Fortified - Roof 45 and 65 are the Crude panel's shape (thatch_roof: no posts, 2 m wide over a 2 m run, the spot its middle, rising toward -Z) in the
# tier's own cover from ROOF_SPEC: `kind` "log", "wood", "stone", "brick", "engineered" or "fortified". Boards under the cover, the cover in courses across
# the slope (each course's low edge stands proud of the next), a rib down the slope every 0.24 m on the clay tile tiers, iron straps across the Fortified
# tiles, three rafters under it, a fascia board along the low eave, and the same tilted slab collider as the Crude panel.
static func tier_panel(kind: String = "stone", slope_deg: float = 45.0) -> Node3D:
	_tier_materials()
	var spec: Array = ROOF_SPEC.get(kind, ROOF_SPEC["wood"])
	var cover_mat: StandardMaterial3D = _tone_mat(spec[0])
	var rows: int = spec[1]
	var thick: float = spec[2]
	var tilt: float = deg_to_rad(slope_deg)
	var length: float = 2.0 / cos(tilt)         # down the slope, for a 2 m run
	var turn: Vector3 = Vector3(tilt, 0.0, 0.0)
	var course: float = length / float(rows)
	var root: Node3D = Node3D.new()

	_box_rot(root, Vector3(2.0, 0.06, length), _roof_off(tilt, -0.05), turn, _roof_mat(spec[3]))      # the boards under the cover

	for k in rows:
		var t: float = thick * (0.75 + 0.25 * float((k * 7) % 3)) if kind == "log" else thick         # bark shingles vary in thickness
		var at: Vector3 = _roof_along(tilt, -length * 0.5 + course * (float(k) + 0.5)) + _roof_off(tilt, t * 0.5)
		_box_rot(root, Vector3(2.0, t, course + 0.02), at, Vector3(tilt - atan(t / course), 0.0, 0.0), cover_mat)   # a course, its low edge proud

	if spec[4] == "round":
		for i in 8:
			_box_rot(root, Vector3(0.07, 0.03, length), Vector3(-0.84 + 0.24 * float(i), 0.0, 0.0) + _roof_off(tilt, thick + 0.015), turn, cover_mat)   # a rib of tile

	if kind == "fortified":
		for f in [-0.3, 0.3]:
			_box_rot(root, Vector3(2.02, 0.02, 0.08), _roof_along(tilt, length * f) + _roof_off(tilt, thick + 0.04), turn, _iron_mat())   # an iron strap over the ribs

	for x in [-0.85, 0.0, 0.85]:
		_box_rot(root, Vector3(0.1, 0.1, length), Vector3(x, 0.0, 0.0) + _roof_off(tilt, -0.13), turn, _roof_mat(spec[5]))   # a rafter under it

	_box_rot(root, Vector3(2.0, 0.14, 0.04), _roof_along(tilt, length * 0.5), turn, _roof_mat(spec[6]))   # the fascia along the low eave
	_solid(root, Vector3(2.0, 0.16, length), Vector3.ZERO, turn)
	return root


# --- Tier roofs (seven-tier ladder, Kathleen 10 Nov 2026; Dave: a roof is its own weatherproof cover, not the wall material). Every roof above Crude is a
# sloped panel (tier_panel, GOALS-REPAIR A-35/A-36) and every corner a hip over a corner square (roof_hip, A-37), in the tier's own cover from this table.
#   kind: [cover, courses, course thickness, boards under the cover, ridge style ("round": a rib of tile down the slope every 0.24 m), rafters, fascia]
const ROOF_SPEC := {
	"log": [Color(0.29, 0.26, 0.23), 6, 0.04, "_cedar", "log", "_cedar", "_cedar"],               # Rustic: bark shingles on split-log boards
	"wood": [Color(0.58, 0.43, 0.26), 9, 0.03, "_planks", "boards", "_frame", "_frame"],      # Refined: split wooden shakes on sawn boards
	"stone": [Color(0.3, 0.32, 0.35), 7, 0.03, "_planks", "slab", "_frame", "_flag"],         # Sturdy: slates on boards, a stone ridge
	"brick": [Color(0.7, 0.36, 0.2), 5, 0.04, "_planks", "round", "_frame", "_tile"],         # Superior: fired clay tiles, round ridge tiles
	"engineered": [Color(0.55, 0.24, 0.15), 5, 0.04, "_planks", "round", "_frame", "_tile"],   # Engineered: deeper red clay tiles on planks (#972: no concrete roof)
	"fortified": [Color(0.47, 0.22, 0.15), 5, 0.04, "_planks", "round", "_frame", "_tile"],    # Fortified: the Engineered tiles, darker, strapped with iron
}


static func _roof_mat(name: String) -> StandardMaterial3D:
	return {"_cedar": _cedar, "_planks": _planks, "_frame": _frame, "_flag": _flag, "_tile": _tile}.get(name, _frame)


# One triangle facing `out` (Godot's front face is clockwise seen from the front).
static func _tri_out(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, out: Vector3) -> void:
	if (b - a).cross(c - a).dot(out) > 0.0:
		st.add_vertex(a)
		st.add_vertex(c)
		st.add_vertex(b)
	else:
		st.add_vertex(a)
		st.add_vertex(b)
		st.add_vertex(c)


static func _mesh_of(root: Node3D, st: SurfaceTool, material: StandardMaterial3D) -> void:
	st.generate_normals()
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.mesh = st.commit()
	mesh.material_override = material
	root.add_child(mesh)




# --- Comfort furniture (Dave's comfort feature; Kathleen, 2026-10-31). References: Viking Age stools, benches and chairs (https://www.vikingage.org/wiki/wiki/Stools,_Benches_%26_Chairs), the Sala Hytta low table
# (https://sites.google.com/site/svenskildbiter/home/how-to-reproductions/viking-table), the Oseberg chair and Lejre chair amulet (https://sites.google.com/site/thasthimindunna/home/recreations/chair),
# the Trondheim 11th-century stool (https://sagy.vikingove.cz/en/stool-from-trondheim-norway-11th-century/). Cheap: boxes and a few rounded parts, shared textures.
# A chair: four splayed square legs, a plank seat, a low back of two uprights, two rails and a carved-looking top board; 0.5 m wide, 0.5 m deep, 0.45 m seat, 0.95 m high. Faces -z (the back is at +z).
static func chair() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for x in [-0.2, 0.2]:
		for z in [-0.2, 0.2]:
			var leg: MeshInstance3D = MeshInstance3D.new()
			var shape: BoxMesh = BoxMesh.new()
			shape.size = Vector3(0.06, 0.45, 0.06)
			leg.mesh = shape
			leg.material_override = _frame
			leg.position = Vector3(x * 1.08, 0.225, z * 1.08)
			leg.rotation = Vector3(-z * 0.25, 0.0, x * 0.25)      # splayed outward
			root.add_child(leg)

	_box(root, Vector3(0.5, 0.05, 0.5), Vector3(0.0, 0.46, 0.0), _planks)                    # the seat
	_box(root, Vector3(0.44, 0.03, 0.04), Vector3(0.0, 0.22, -0.2), _frame)                  # stretcher rails between the legs
	_box(root, Vector3(0.44, 0.03, 0.04), Vector3(0.0, 0.22, 0.2), _frame)

	for x in [-0.21, 0.21]:
		_box(root, Vector3(0.05, 0.5, 0.05), Vector3(x, 0.74, 0.22), _frame)                  # the back uprights

	_box(root, Vector3(0.42, 0.1, 0.03), Vector3(0.0, 0.62, 0.22), _planks)                  # a back rail
	_box(root, Vector3(0.5, 0.14, 0.04), Vector3(0.0, 0.94, 0.22), _planks)                  # the top board
	_solid(root, Vector3(0.5, 0.95, 0.5), Vector3(0.0, 0.475, 0.0))
	return root


# A low table after the Sala Hytta find: a 1.4 by 0.7 m plank top 0.72 m up on two trestle ends (slab legs with a foot and a through-pin) joined by a stretcher.
static func table() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(1.4, 0.05, 0.7), Vector3(0.0, 0.7, 0.0), _planks)

	for k in 2:   # two dark gaps between the three boards of the top
		_box(root, Vector3(1.4, 0.052, 0.01), Vector3(0.0, 0.7, -0.115 + 0.23 * float(k)), _frame)

	for x in [-0.55, 0.55]:
		_box(root, Vector3(0.06, 0.66, 0.5), Vector3(x, 0.34, 0.0), _frame)                   # the slab end
		_box(root, Vector3(0.1, 0.06, 0.64), Vector3(x, 0.03, 0.0), _frame)                   # its foot

	_box(root, Vector3(1.1, 0.05, 0.05), Vector3(0.0, 0.36, 0.0), _planks)                   # the stretcher through both ends
	_box(root, Vector3(0.04, 0.04, 0.08), Vector3(-0.58, 0.36, 0.0), _frame)                 # the wedge pins
	_box(root, Vector3(0.04, 0.04, 0.08), Vector3(0.58, 0.36, 0.0), _frame)
	_solid(root, Vector3(1.4, 0.72, 0.7), Vector3(0.0, 0.36, 0.0))
	return root


# Station looks of their own (Dave 3 Dec 2026, "no more blocks for everything": these stood as a plain table, a tool rack or a chopping block).
# A worktable with its trade on top: the table above, and what the trade leaves lying on it.
static func work_table(trade: String) -> Node3D:
	var root: Node3D = table()

	match trade:
		"tailor":   # a bolt of cloth, a folded length, shears and a spool of thread
			_cyl(root, 0.09, 0.5, Vector3(-0.35, 0.815, -0.12), _tone_mat(Color(0.72, 0.64, 0.5)), 10).rotation = Vector3(0.0, 0.0, PI * 0.5)
			_box(root, Vector3(0.42, 0.04, 0.3), Vector3(0.2, 0.745, 0.08), _tone_mat(Color(0.36, 0.4, 0.52)))
			_box_rot(root, Vector3(0.18, 0.012, 0.025), Vector3(0.5, 0.731, -0.18), Vector3(0.0, 0.5, 0.0), _iron_mat())
			_box_rot(root, Vector3(0.18, 0.012, 0.025), Vector3(0.5, 0.731, -0.18), Vector3(0.0, -0.3, 0.0), _iron_mat())
			_cyl(root, 0.035, 0.07, Vector3(-0.05, 0.76, 0.2), _tone_mat(Color(0.62, 0.22, 0.16)), 8)
		"food":   # a cutting board with a knife, a cabbage and a few carrots
			_box(root, Vector3(0.45, 0.03, 0.3), Vector3(-0.2, 0.74, 0.0), _tone_mat(Color(0.66, 0.5, 0.3)))
			_box_rot(root, Vector3(0.22, 0.008, 0.03), Vector3(-0.2, 0.76, 0.05), Vector3(0.0, 0.4, 0.0), _iron_mat())
			_dome(root, 0.11, Vector3(0.3, 0.725, -0.1), Vector3(1.0, 0.9, 1.0), _tone_mat(Color(0.45, 0.62, 0.3)), 8, 3)
			for k in 3:
				_box_rot(root, Vector3(0.03, 0.03, 0.16), Vector3(0.12 + 0.05 * float(k), 0.74, 0.18), Vector3(0.0, 0.2 * float(k), 0.0), _tone_mat(Color(0.86, 0.45, 0.14)))
		"leather":   # a tanned hide spread across the top, an awl and a round knife
			_box(root, Vector3(0.9, 0.01, 0.55), Vector3(0.0, 0.73, 0.0), _tone_mat(Color(0.55, 0.36, 0.2)))
			_box_rot(root, Vector3(0.3, 0.012, 0.22), Vector3(0.48, 0.73, 0.12), Vector3(0.0, 0.6, 0.0), _tone_mat(Color(0.5, 0.32, 0.18)))   # a corner hanging past the edge
			_cyl(root, 0.012, 0.12, Vector3(-0.55, 0.74, 0.25), _frame, 6).rotation = Vector3(0.0, 0.0, PI * 0.5)
			_cyl(root, 0.06, 0.008, Vector3(-0.55, 0.733, -0.2), _iron_mat(), 12)
	return root


# A forge bellows: two wooden boards hinged at the nozzle with dark leather between, a handle at the back, on a low trestle.
static func bellows() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var leather: StandardMaterial3D = _tone_mat(Color(0.24, 0.15, 0.09))
	_box(root, Vector3(0.56, 0.06, 0.06), Vector3(0.02, 0.15, -0.15), _frame)                # the trestle
	_box(root, Vector3(0.56, 0.06, 0.06), Vector3(0.02, 0.15, 0.15), _frame)
	for x in [-0.2, 0.25]:
		_box(root, Vector3(0.06, 0.15, 0.36), Vector3(x, 0.075, 0.0), _frame)
	_box(root, Vector3(0.5, 0.04, 0.4), Vector3(0.05, 0.2, 0.0), _planks)                   # the lower board
	_box_rot(root, Vector3(0.5, 0.04, 0.4), Vector3(0.05, 0.33, 0.0), Vector3(0.0, 0.0, -0.18), _planks)   # the upper board, raised at the back
	_box_rot(root, Vector3(0.45, 0.12, 0.36), Vector3(0.07, 0.26, 0.0), Vector3(0.0, 0.0, -0.09), leather)  # the leather sides
	_cyl(root, 0.035, 0.16, Vector3(-0.3, 0.22, 0.0), _iron_mat(), 8, 0.02).rotation = Vector3(0.0, 0.0, PI * 0.5)   # the iron nozzle
	_cyl(root, 0.018, 0.18, Vector3(0.33, 0.4, 0.0), _frame, 6).rotation = Vector3(PI * 0.5, 0.0, 0.0)               # the handle
	_solid(root, Vector3(0.8, 0.45, 0.5), Vector3(0.0, 0.225, 0.0))
	return root


# A grindstone: a round sandstone wheel on an iron axle in a wooden frame, a crank on one side and a little water trough under the wheel.
static func grindstone() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	for z in [-0.14, 0.14]:
		_box(root, Vector3(0.8, 0.07, 0.07), Vector3(0.0, 0.035, z), _frame)                 # the sills
		_box(root, Vector3(0.07, 0.62, 0.07), Vector3(0.0, 0.31, z), _frame)                 # the uprights holding the axle
	_box(root, Vector3(0.36, 0.1, 0.18), Vector3(0.0, 0.16, 0.0), _planks)                  # the trough
	_box(root, Vector3(0.3, 0.02, 0.12), Vector3(0.0, 0.205, 0.0), _tone_mat(Color(0.32, 0.38, 0.4)))   # water in it
	var wheel: MeshInstance3D = _cyl(root, 0.3, 0.1, Vector3(0.0, 0.52, 0.0), _tone_mat(Color(0.66, 0.6, 0.5)), 14)
	wheel.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	_cyl(root, 0.025, 0.42, Vector3(0.0, 0.52, 0.0), _iron_mat(), 8).rotation = Vector3(PI * 0.5, 0.0, 0.0)   # the axle
	_box(root, Vector3(0.03, 0.2, 0.03), Vector3(0.0, 0.43, 0.21), _iron_mat())            # the crank arm
	_cyl(root, 0.02, 0.08, Vector3(0.0, 0.34, 0.25), _frame, 6).rotation = Vector3(PI * 0.5, 0.0, 0.0)   # its wooden grip
	_solid(root, Vector3(0.9, 0.82, 0.6), Vector3(0.0, 0.41, 0.0))
	return root


# A fireplace cooking crane: an iron post with a swinging arm, a hook chain and a pot hanging from it.
static func cooking_crane() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var iron: StandardMaterial3D = _iron_mat()
	_box(root, Vector3(0.1, 0.04, 0.2), Vector3(-0.22, 0.02, 0.0), iron)                   # the foot plate
	_box(root, Vector3(0.05, 1.2, 0.05), Vector3(-0.22, 0.6, 0.0), iron)                   # the post
	_box(root, Vector3(0.44, 0.04, 0.04), Vector3(-0.02, 1.12, 0.0), iron)                 # the arm
	_box_rot(root, Vector3(0.04, 0.3, 0.03), Vector3(-0.12, 0.99, 0.0), Vector3(0.0, 0.0, -0.75), iron)   # its brace
	_box(root, Vector3(0.015, 0.4, 0.015), Vector3(0.14, 0.9, 0.0), iron)                  # the hook chain
	_cyl(root, 0.12, 0.18, Vector3(0.14, 0.61, 0.0), _pot, 12, 0.13)                       # the pot
	_cyl(root, 0.14, 0.02, Vector3(0.14, 0.7, 0.0), _pot, 12)                              # its rim
	return root


# Smelters (Dave 3 Dec 2026: they stood as the smithy's forge; a smelter is a furnace, not a forge: no anvil, no hood).
# tier 0, the Primitive smelter: a squat clay bowl furnace on a stone ring, its mouth at the front, a crucible and a charcoal heap beside it and a hand bellows (under the 300 triangle cap).
# tier 1, the Improved smelter: a square stone-cased shaft with a clay top, a tapping arch over an ingot mould at the front and a leather bellows on a frame.
# The fire (inventory_view adds the flames and smoke at SMELTER_FIRE and SMELTER_SMOKE) shows only while it is lit.
# The fire is a glow at the mouth, not a bonfire (Lane A pictures 3 Dec 2026: the campfire-sized flames stood taller than the furnace): small coals
# and low tongues on the sill of the mouth (or tapping arch), at SMELTER_FX of add_hooks' campfire size; the smoke rises from the top.
const SMELTER_FIRE := [Vector3(0.0, 0.12, 0.44), Vector3(0.0, 0.13, 0.6)]   # the tier 1 spot clear of the arch lintel
const SMELTER_FX := [0.17, 0.22]
const SMELTER_SMOKE := [Vector3(0.0, 0.85, 0.0), Vector3(0.0, 1.75, 0.0)]


static func smelter(tier: int) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var leather: StandardMaterial3D = _tone_mat(Color(0.24, 0.15, 0.09))

	if tier == 0:
		_cyl(root, 0.5, 0.12, Vector3(0.0, 0.06, 0.0), _stone, 8)                           # the stone ring
		_dome(root, 0.42, Vector3(0.0, 0.1, 0.0), Vector3(1.0, 1.5, 1.0), _clay, 8, 4)       # the clay bowl furnace
		_cyl(root, 0.12, 0.08, Vector3(0.0, 0.78, 0.0), _pot, 8)                             # its sooted top vent
		_box(root, Vector3(0.24, 0.2, 0.06), Vector3(0.0, 0.22, 0.4), _pot)                  # the mouth
		_cyl(root, 0.07, 0.12, Vector3(0.38, 0.06, 0.4), _tone_mat(Color(0.52, 0.42, 0.34)), 5, 0.09)   # a clay crucible
		_dome(root, 0.16, Vector3(-0.38, 0.0, 0.38), Vector3(1.0, 0.7, 1.0), _tone_mat(Color(0.1, 0.09, 0.09)), 6, 2)   # charcoal
		_box_rot(root, Vector3(0.26, 0.08, 0.16), Vector3(-0.42, 0.12, -0.12), Vector3(0.0, 0.5, 0.0), leather)   # the hand bellows
		_box_rot(root, Vector3(0.2, 0.05, 0.05), Vector3(-0.32, 0.12, 0.02), Vector3(0.0, 0.5, 0.0), _clay)        # the clay pipe into the furnace
		_solid(root, Vector3(1.0, 0.8, 1.0), Vector3(0.0, 0.4, 0.0))
		return root

	_box(root, Vector3(1.0, 0.9, 1.0), Vector3(0.0, 0.45, 0.0), _stone)                       # the stone case
	_cyl(root, 0.36, 0.7, Vector3(0.0, 1.25, 0.0), _clay, 10, 0.24)                           # the clay shaft
	_cyl(root, 0.26, 0.06, Vector3(0.0, 1.63, 0.0), _pot, 8, 0.24)                            # its sooted mouth
	_box(root, Vector3(0.36, 0.34, 0.06), Vector3(0.0, 0.3, 0.52), _pot)                      # the tapping arch
	_box(root, Vector3(0.46, 0.08, 0.12), Vector3(0.0, 0.5, 0.53), _flag)                     # its lintel
	_box(root, Vector3(0.36, 0.06, 0.16), Vector3(0.0, 0.03, 0.6), _iron_mat())               # the ingot mould
	for x in [-0.08, 0.08]:
		_box(root, Vector3(0.1, 0.02, 0.12), Vector3(x, 0.065, 0.6), _tone_mat(Color(0.12, 0.11, 0.1)))
	_box(root, Vector3(0.06, 0.5, 0.06), Vector3(-0.62, 0.25, -0.2), _frame)                  # the bellows frame
	_box(root, Vector3(0.06, 0.5, 0.06), Vector3(-0.62, 0.25, 0.2), _frame)
	_box_rot(root, Vector3(0.14, 0.2, 0.36), Vector3(-0.6, 0.55, 0.0), Vector3(0.0, 0.0, 0.2), leather)   # the leather bellows
	_cyl(root, 0.04, 0.16, Vector3(-0.5, 0.55, 0.0), _iron_mat(), 6).rotation = Vector3(0.0, 0.0, PI * 0.5)   # its nozzle into the case
	_solid(root, Vector3(1.0, 1.65, 1.0), Vector3(0.0, 0.825, 0.0))
	return root


# Chests beside the woven Chest: the Small chest a plain nailed board box with rope handles; the Fine chest a dark hardwood chest with a rounded
# lid, iron bands and corners, a brass lock plate and little feet.
static func small_chest() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(0.74, 0.36, 0.46), Vector3(0.0, 0.18, 0.0), _planks)                   # the box
	_box(root, Vector3(0.78, 0.05, 0.5), Vector3(0.0, 0.385, 0.0), _frame)                    # the flat lid
	for x in [-0.385, 0.385]:
		_cyl(root, 0.012, 0.16, Vector3(x, 0.26, 0.0), _tone_mat(Color(0.62, 0.52, 0.34)), 6).rotation = Vector3(PI * 0.5, 0.0, 0.0)   # rope handles
	_box(root, Vector3(0.06, 0.08, 0.02), Vector3(0.0, 0.33, 0.24), _iron_mat())               # a plain hasp
	_solid(root, Vector3(0.8, 0.41, 0.52), Vector3(0.0, 0.205, 0.0))
	return root


static func fine_chest() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var wood: StandardMaterial3D = _tone_mat(Color(0.3, 0.17, 0.09))
	var iron: StandardMaterial3D = _iron_mat()
	for x in [-0.4, 0.4]:
		for z in [-0.24, 0.24]:
			_box(root, Vector3(0.08, 0.06, 0.08), Vector3(x, 0.03, z), wood)                   # the feet
	_box(root, Vector3(0.9, 0.4, 0.56), Vector3(0.0, 0.26, 0.0), wood)                        # the body
	var lid: MeshInstance3D = _cyl(root, 0.28, 0.9, Vector3(0.0, 0.46, 0.0), wood, 10)        # the rounded lid (half shows above the body)
	lid.rotation = Vector3(0.0, 0.0, PI * 0.5)
	lid.scale = Vector3(0.55, 1.0, 1.0)   # flatten the arch (local x is up after the turn), the full depth kept
	for x in [-0.3, 0.0, 0.3]:
		_box(root, Vector3(0.05, 0.42, 0.58), Vector3(x, 0.26, 0.0), iron)                   # iron bands round the body
	for x in [-0.44, 0.44]:
		for z in [-0.27, 0.27]:
			_box(root, Vector3(0.05, 0.42, 0.05), Vector3(x, 0.26, z), iron)                  # the iron corners
	_box(root, Vector3(0.12, 0.14, 0.02), Vector3(0.0, 0.4, 0.29), _tone_mat(Color(0.72, 0.56, 0.24)))   # the brass lock plate
	_solid(root, Vector3(0.96, 0.62, 0.63), Vector3(0.0, 0.31, 0.0))
	return root


# A flat colour material (cached by colour) for small decorative parts.
static var _flat_mats: Dictionary = {}


static func _tone_mat(c: Color) -> StandardMaterial3D:
	var key: String = c.to_html()

	if not _flat_mats.has(key):
		var m: StandardMaterial3D = StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 1.0
		_flat_mats[key] = m

	return _flat_mats[key]


# A rag rug 1.6 by 1.0 m (rounded ends of shorter strips): woven stripes in four tones across the width and a fringe at each short end; 1.5 cm high, no collision.
static func rug() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var tones: Array = [Color(0.42, 0.2, 0.15), Color(0.62, 0.52, 0.36), Color(0.26, 0.31, 0.38), Color(0.5, 0.44, 0.32)]   # undyed wool and madder red, woad blue: muted
	var widths: Array = [0.14, 0.08, 0.2, 0.08, 0.14, 0.08, 0.2, 0.08]
	var z: float = -0.5

	for k in widths.size():
		var w: float = float(widths[k])
		var m: StandardMaterial3D = StandardMaterial3D.new()
		m.albedo_color = tones[k % 4]
		m.roughness = 1.0
		var length: float = 1.6 - (0.12 if k == 0 or k == widths.size() - 1 else 0.0)
		_box(root, Vector3(length, 0.015, w - 0.006), Vector3(0.0, 0.0075, z + w * 0.5), m)

		for j in 5:   # weft flecks: short slightly lighter strips across the stripe, so it is woven rags and not paint
			_box(root, Vector3(0.09, 0.0165, w - 0.012), Vector3(-0.7 + 0.35 * float(j) + 0.06 * float((k + j) % 3), 0.0083, z + w * 0.5), _tone_mat(tones[k % 4].lightened(0.12)))
		z += w

	var fringe: StandardMaterial3D = StandardMaterial3D.new()
	fringe.albedo_color = Color(0.85, 0.78, 0.6)
	fringe.roughness = 1.0

	for end in [-1.0, 1.0]:
		for k in 14:
			_box(root, Vector3(0.07, 0.006, 0.012), Vector3(end * 0.835, 0.004, -0.46 + 0.07 * float(k)), fringe)

	return root


# --- Seats (Dave's comfort feature: the first comfort items players make; Kathleen, 2026-10-31). All seat height 0.45 m (the sit stance). ---
# A log seat: an upright log 0.5 m wide and 0.45 m high with a flat sawn top (pale wood, darker heart, a few growth rings), bark on the sides, a splayed foot, and a notch where the saw started.
static func log_seat() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_cyl(root, 0.26, 0.45, Vector3(0.0, 0.225, 0.0), _log, 10, 0.24)
	var top: StandardMaterial3D = _tone_mat(Color(0.7, 0.55, 0.36))
	var ring: StandardMaterial3D = _tone_mat(Color(0.56, 0.42, 0.26))
	var heart: StandardMaterial3D = _tone_mat(Color(0.4, 0.27, 0.15))
	_cyl(root, 0.235, 0.008, Vector3(0.0, 0.452, 0.0), top, 10)
	_cyl(root, 0.15, 0.01, Vector3(0.0, 0.453, 0.0), ring, 10)
	_cyl(root, 0.085, 0.012, Vector3(0.0, 0.454, 0.0), top, 10)
	_cyl(root, 0.03, 0.014, Vector3(0.0, 0.455, 0.0), heart, 8)

	for k in 4:   # root flare at the foot
		var a: float = TAU * float(k) / 4.0 + 0.4
		_box_rot(root, Vector3(0.14, 0.1, 0.07), Vector3(cos(a) * 0.25, 0.04, sin(a) * 0.25), Vector3(0.0, -a, 0.0), _log)

	_box(root, Vector3(0.02, 0.02, 0.14), Vector3(0.16, 0.45, 0.0), heart)                    # the saw's start notch
	_solid(root, Vector3(0.5, 0.45, 0.5), Vector3(0.0, 0.225, 0.0))
	return root


# A three-legged stool (after the Lund and Trondheim stools): a round plank seat 0.36 m across, three splayed round legs pegged through it, a pale top.
static func stool() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_cyl(root, 0.19, 0.05, Vector3(0.0, 0.425, 0.0), _planks, 12)

	for k in 3:
		var a: float = TAU * float(k) / 3.0 + 0.5
		var leg: MeshInstance3D = _cyl(root, 0.03, 0.46, Vector3(cos(a) * 0.12, 0.22, sin(a) * 0.12), _frame, 6, 0.024)
		leg.rotation = Vector3(-sin(a) * 0.22, 0.0, cos(a) * 0.22)
		_cyl(root, 0.018, 0.012, Vector3(cos(a) * 0.14, 0.452, sin(a) * 0.14), _tone_mat(Color(0.28, 0.18, 0.1)), 6)   # the wedge peg in the top

	_solid(root, Vector3(0.4, 0.45, 0.4), Vector3(0.0, 0.225, 0.0))
	return root


# A plank bench 2.0 m long and 0.34 m deep for two or three people: a thick seat plank on two slab ends, a stretcher with wedge pins, the front edge rounded off by a darker line.
static func bench() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(2.0, 0.06, 0.34), Vector3(0.0, 0.42, 0.0), _planks)
	_box(root, Vector3(2.0, 0.062, 0.02), Vector3(0.0, 0.42, 0.17), _frame)                  # the dark front edge line

	for x in [-0.8, 0.8]:
		_box(root, Vector3(0.07, 0.4, 0.3), Vector3(x, 0.2, 0.0), _frame)                    # the slab end
		_box(root, Vector3(0.1, 0.05, 0.36), Vector3(x, 0.025, 0.0), _frame)                 # its foot

	_box(root, Vector3(1.7, 0.05, 0.05), Vector3(0.0, 0.2, 0.0), _planks)                     # the stretcher through both ends
	_box(root, Vector3(0.04, 0.04, 0.08), Vector3(-0.86, 0.2, 0.0), _frame)                   # the wedge pins
	_box(root, Vector3(0.04, 0.04, 0.08), Vector3(0.86, 0.2, 0.0), _frame)
	_solid(root, Vector3(2.0, 0.45, 0.34), Vector3(0.0, 0.225, 0.0))
	return root


# The log benches (TREE_WOOD_TOOLS_DESIGN.md s1.7, W-10 and W-17; Dave's pictures in art/references/wood_system_2026-11-15/): a thick half-log slab seat 0.45 m up, flat on
# top with a rough bark edge, on two short round log sections laid on their sides and set in from the ends. `length` is 1.2 (single), 2.2 (double) or 1.5 with `backed`: a
# live-edge back slab on two round posts leaning a little back, about 0.9 m high; it faces -Z and the back is at +Z. PLACEHOLDER-quality look (boxes and eight-sided logs).
static func slab_bench(length: float = 1.2, backed: bool = false) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var wood: StandardMaterial3D = _tone_mat(Color(0.72, 0.4, 0.2))               # fresh-cut orange wood, as in Dave's picture
	var heart: StandardMaterial3D = _tone_mat(Color(0.42, 0.2, 0.1))
	var deep: float = 0.4
	var mid: float = -0.1 if backed else 0.0                                       # a backed seat sits forward of the middle, so the back slab stays inside the footprint
	_box(root, Vector3(length - 0.02, 0.12, deep), Vector3(0.0, 0.39, mid), wood)  # the slab: seat top at 0.45 m
	_box(root, Vector3(length * 0.8, 0.08, 0.04), Vector3(length * 0.05, 0.4, mid - deep * 0.5 - 0.005), _log)   # the rough bark edge, front
	_box(root, Vector3(length * 0.7, 0.07, 0.04), Vector3(-length * 0.08, 0.4, mid + deep * 0.5 + 0.005), _log)  # and back

	for x in [-1.0, 1.0]:
		var foot: MeshInstance3D = _cyl(root, 0.17, 0.36, Vector3(x * (length * 0.5 - 0.22), 0.17, mid), wood, 8)   # a round log section on its side
		foot.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		var end: MeshInstance3D = _cyl(root, 0.06, 0.012, Vector3(x * (length * 0.5 - 0.22), 0.17, mid + 0.181), heart, 6)   # its heart on the +Z end
		end.rotation = Vector3(PI * 0.5, 0.0, 0.0)

	_solid(root, Vector3(length, 0.45, deep + 0.02), Vector3(0.0, 0.225, mid))

	if backed:
		for x in [-1.0, 1.0]:
			_rod(root, Vector3(x * (length * 0.5 - 0.3), 0.42, 0.13), Vector3(x * (length * 0.5 - 0.3), 0.78, 0.2), 0.08, _log)   # the two round posts
		_box_rot(root, Vector3(length - 0.05, 0.3, 0.07), Vector3(0.0, 0.74, 0.215), Vector3(0.15, 0.0, 0.0), wood)              # the back slab, leaning back
		_box_rot(root, Vector3(length * 0.5, 0.05, 0.08), Vector3(-length * 0.12, 0.885, 0.225), Vector3(0.15, 0.0, 0.0), _log)  # its rough top edge
		_box_rot(root, Vector3(length * 0.6, 0.04, 0.08), Vector3(length * 0.06, 0.6, 0.205), Vector3(0.15, 0.0, 0.0), _log)     # and bottom edge
		_solid(root, Vector3(length - 0.1, 0.5, 0.12), Vector3(0.0, 0.65, 0.22))

	return root


# --- Comfort furniture, second batch (docs/COMFORT_DESIGN.md: hide rug, wall torch, straw, feather and canopy beds, chandelier, fireplace, flower pot, antler mount; Kathleen, 2026-10-31) ---
static func _torus_at(parent: Node3D, ring: float, tube: float, at: Vector3, material: StandardMaterial3D) -> void:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var shape: TorusMesh = TorusMesh.new()
	shape.inner_radius = ring - tube
	shape.outer_radius = ring + tube
	shape.rings = 12
	shape.ring_segments = 5
	mesh.mesh = shape
	mesh.material_override = material
	mesh.position = at
	parent.add_child(mesh)


# A hide rug 1.7 by 1.1 m: the flattened shape of a whole hide with four leg stubs and a ragged edge, brown on top with a darker fur rim, 3 cm thick, no collision.
# A Serving Platter on a table top (catalog phase 8): a flat board with a raised rim. shortcut: the same board full or empty, no food on it
# (NOT visually complete); the world row carries the board and portions (inventory_view _note_platter) for Art to draw the fullness.
static func serving_platter() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(0.5, 0.025, 0.35), Vector3(0.0, 0.0125, 0.0), _planks)

	for z in [-0.165, 0.165]:
		_box(root, Vector3(0.5, 0.04, 0.02), Vector3(0.0, 0.02, z), _frame)

	return root


static func hide_rug() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var fur: StandardMaterial3D = _tone_mat(Color(0.36, 0.24, 0.15))
	var pale: StandardMaterial3D = _tone_mat(Color(0.5, 0.36, 0.22))
	var rim: StandardMaterial3D = _tone_mat(Color(0.26, 0.17, 0.1))
	_dome(root, 0.8, Vector3(0.0, 0.0, 0.0), Vector3(1.0, 0.04, 0.6), rim, 14, 2)
	_dome(root, 0.74, Vector3(0.0, 0.004, 0.0), Vector3(1.0, 0.042, 0.56), fur, 14, 2)
	_dome(root, 0.4, Vector3(-0.05, 0.012, 0.0), Vector3(1.0, 0.03, 0.5), pale, 12, 2)      # the paler belly-side patch of the pelt

	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_dome(root, 0.2, Vector3(sx * 0.66, 0.0, sz * 0.44), Vector3(1.0, 0.08, 0.55), rim, 8, 2)      # a leg stub at each corner

	_dome(root, 0.16, Vector3(0.9, 0.0, 0.0), Vector3(1.0, 0.08, 0.5), rim, 8, 2)                  # the neck end
	return root


# A wall torch: a wooden backplate and an arm standing out from the wall (the wall is at z = 0, the torch leans out toward +z), a bound stick with an oiled-rag head. `lit` adds a flame (the light itself is code).
static func wall_torch(lit: bool = false) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(0.14, 0.34, 0.04), Vector3(0.0, 1.7, 0.02), _frame)
	_box_rot(root, Vector3(0.06, 0.05, 0.3), Vector3(0.0, 1.62, 0.17), Vector3(0.0, 0.0, 0.0), _frame)                  # the arm
	_box(root, Vector3(0.1, 0.03, 0.03), Vector3(0.0, 1.66, 0.28), _frame)                                             # the front hoop
	var stick: MeshInstance3D = _cyl(root, 0.028, 0.55, Vector3(0.0, 1.88, 0.27), _planks, 6, 0.022)
	stick.rotation = Vector3(0.2, 0.0, 0.0)
	var head: MeshInstance3D = _cyl(root, 0.05, 0.15, Vector3(0.0, 2.19, 0.33), _tone_mat(Color(0.18, 0.13, 0.09)), 7, 0.06)
	head.rotation = Vector3(0.2, 0.0, 0.0)
	_box(root, Vector3(0.07, 0.015, 0.07), Vector3(0.0, 2.1, 0.31), _tone_mat(Color(0.5, 0.4, 0.25)))                    # the binding

	if lit:
		var flame: MeshInstance3D = _cyl(root, 0.0, 0.3, Vector3(0.0, 2.38, 0.35), _tone_mat(Color(1.0, 0.65, 0.15)), 6, 0.06)
		flame.rotation = Vector3(0.2, 0.0, 0.0)
		flame.scale = Vector3(1.0, 1.0, 1.0)

	return root


# A torch placed from the hand on a wall (Dave, 4 Nov 2026): the wall torch's backplate, arm and torch with the backplate's middle at the origin, where the player aimed
# (the wall is at z = 0, the torch leans out toward +z).
static func torch_sconce(lit: bool = false) -> Node3D:
	var root: Node3D = wall_torch(lit)

	for child in root.get_children():
		(child as Node3D).position.y -= 1.7

	return root


# A torch pushed into the ground from the hand (Dave, 4 Nov 2026): the held torch's stick, soot-dark at the top, a bound rag head about 0.8 m up, leaning a little.
static func standing_torch(lit: bool = false) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var lean: Vector3 = Vector3(0.08, 0.0, 0.0)
	var stick: MeshInstance3D = _cyl(root, 0.022, 0.85, Vector3(0.0, 0.33, 0.0), _tone_mat(Color(0.42, 0.3, 0.17)), 7, 0.018)
	stick.rotation = lean
	var soot: MeshInstance3D = _cyl(root, 0.024, 0.18, Vector3(0.0, 0.66, 0.026), _tone_mat(Color(0.24, 0.17, 0.1)), 7, 0.02)
	soot.rotation = lean
	var head: MeshInstance3D = _cyl(root, 0.05, 0.15, Vector3(0.0, 0.8, 0.064), _tone_mat(Color(0.26, 0.17, 0.1)), 7, 0.04)
	head.rotation = lean
	var band: MeshInstance3D = _cyl(root, 0.052, 0.014, Vector3(0.0, 0.75, 0.06), _tone_mat(Color(0.34, 0.26, 0.17)), 7, 0.052)
	band.rotation = lean
	var char_top: MeshInstance3D = _cyl(root, 0.052, 0.04, Vector3(0.0, 0.87, 0.07), _tone_mat(Color(0.16, 0.1, 0.065)), 7, 0.05)
	char_top.rotation = lean

	if lit:
		var flame: MeshInstance3D = _cyl(root, 0.0, 0.3, Vector3(0.0, 1.03, 0.08), _tone_mat(Color(1.0, 0.65, 0.15)), 6, 0.06)
		flame.rotation = lean

	return root


# One bed builder for the comfort beds (Dave's comfort feature): `kind` "straw" (a log frame, a flat straw mattress, a flat pillow band), "feather" (a plank frame, a flat white
# linen mattress, a flat pillow band, a flat blue wool blanket) or "canopy" (the feather bed with four turned posts, a top frame and a curtain on each long side). 1.0 x 2.0 m like the rough bed
# (long axis along x, head at -x), top of the mattress 0.44 m up, its solid the same height so a sleeper lies on it.
static func comfort_bed(kind: String = "straw") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var feather: bool = kind != "straw"
	var frame: StandardMaterial3D = _planks if feather else _log
	var straw: StandardMaterial3D = _thatch
	var linen: StandardMaterial3D = _tone_mat(Color(0.86, 0.82, 0.7))
	var wool: StandardMaterial3D = _tone_mat(Color(0.28, 0.34, 0.5) if feather else Color(0.55, 0.4, 0.25))
	var pillow: StandardMaterial3D = _tone_mat(Color(0.9, 0.87, 0.78) if feather else Color(0.62, 0.52, 0.34))

	for z in [-0.42, 0.42]:
		_box(root, Vector3(2.0, 0.14, 0.1), Vector3(0.0, 0.26, z), frame)

	for x in [-0.95, 0.95]:
		_box(root, Vector3(0.1, 0.14, 0.94), Vector3(x, 0.26, 0.0), frame)

	for x in [-0.9, 0.9]:
		for z in [-0.4, 0.4]:
			_box(root, Vector3(0.12, 0.2, 0.12), Vector3(x, 0.1, z), _frame)

	# A plain flat bed (Dave 18 Nov 2026: "it should just be a flat bed like in minecraft or ark", the old heaped tick, folded blanket and round pillows read as stuff on top):
	# one flat mattress filling the frame, a flat pillow band at the head (-X, where the lie pose puts the head) and, on the feather bed, a flat blanket over the foot end.
	_box(root, Vector3(1.8, 0.12, 0.8), Vector3(0.0, 0.36, 0.0), linen if feather else straw)
	_box(root, Vector3(0.36, 0.02, 0.78), Vector3(-0.7, 0.43, 0.0), pillow)

	if feather:
		_box(root, Vector3(1.1, 0.02, 0.82), Vector3(0.35, 0.43, 0.0), wool)

	if kind == "canopy":
		for x in [-0.95, 0.95]:
			for z in [-0.45, 0.45]:
				_cyl(root, 0.04, 2.0, Vector3(x, 1.0, z), _frame, 8)
				_dome(root, 0.06, Vector3(x, 2.0, z), Vector3(1.0, 1.0, 1.0), _frame, 8, 3)

		for z in [-0.45, 0.45]:
			_box(root, Vector3(2.0, 0.06, 0.06), Vector3(0.0, 2.0, z), _frame)

		for x in [-0.95, 0.95]:
			_box(root, Vector3(0.06, 0.06, 0.96), Vector3(x, 2.0, 0.0), _frame)

		_box(root, Vector3(2.0, 0.04, 0.96), Vector3(0.0, 2.04, 0.0), _tone_mat(Color(0.5, 0.2, 0.18)))                     # the canopy cloth
		var curtain: StandardMaterial3D = _tone_mat(Color(0.55, 0.22, 0.2))

		for k in 6:   # curtain folds: tall thin boxes along the back long side (the near long side is left open)
			_box(root, Vector3(0.3, 1.5, 0.03 + 0.012 * float(k % 2)), Vector3(-0.8 + 0.32 * float(k), 1.25, -0.47), curtain)

		for x in [-0.95, 0.95]:
			for k in 2:
				_box(root, Vector3(0.03, 1.5, 0.22), Vector3(x + (-0.01 if x > 0.0 else 0.01), 1.25, -0.3 + 0.55 * float(k) + (0.1 if k == 1 else 0.0)), curtain)

	_solid(root, Vector3(2.0, 0.44, 1.0), Vector3(0.0, 0.22, 0.0))
	return root


# A candle chandelier hung from the ceiling (origin at the hook, 0 m; the ring hangs 0.5 m below): a wooden hoop with six candles, three ropes to a ring at the top and a hanging cross of two boards under it.
static func chandelier() -> Node3D:
	_tier_materials()
	var outer: Node3D = Node3D.new()
	var root: Node3D = Node3D.new()
	root.position = Vector3(0.0, 2.3, 0.0)
	outer.add_child(root)
	var wax: StandardMaterial3D = _tone_mat(Color(0.88, 0.82, 0.62))
	_torus_at(root, 0.34, 0.03, Vector3(0.0, -0.55, 0.0), _frame)
	_box(root, Vector3(0.68, 0.04, 0.05), Vector3(0.0, -0.55, 0.0), _frame)
	_box(root, Vector3(0.05, 0.04, 0.68), Vector3(0.0, -0.55, 0.0), _frame)

	for k in 6:
		var a: float = TAU * float(k) / 6.0
		_cyl(root, 0.022, 0.16, Vector3(cos(a) * 0.34, -0.45, sin(a) * 0.34), wax, 6)
		_box(root, Vector3(0.012, 0.03, 0.012), Vector3(cos(a) * 0.34, -0.36, sin(a) * 0.34), _tone_mat(Color(0.1, 0.07, 0.05)))      # the wick
		_box(root, Vector3(0.04, 0.012, 0.04), Vector3(cos(a) * 0.34, -0.53, sin(a) * 0.34), _tone_mat(Color(0.3, 0.2, 0.12)))      # the drip dish

	for k in 3:
		var a: float = TAU * float(k) / 3.0
		_rod(root, Vector3(cos(a) * 0.34, -0.55, sin(a) * 0.34), Vector3(0.0, 0.0, 0.0), 0.015, _tone_mat(Color(0.5, 0.4, 0.25)))

	_box(root, Vector3(0.08, 0.05, 0.08), Vector3(0.0, 0.0, 0.0), _frame)
	return outer


# A brick fireplace with a chimney (a wall piece 1.8 m wide, 0.6 m deep, 2.4 m to the top of the breast, the stack's foot above it; fireplace_chimney carries the stack up; the back at z = 0 against the wall, opening toward +z):
# a stone hearth slab in front, two jambs, a lintel beam and a brick breast, a sooty back, two firedogs with a log laid on them (unlit; the fire itself is code).
static func fireplace() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var soot: StandardMaterial3D = _tone_mat(Color(0.12, 0.1, 0.09))
	_box(root, Vector3(2.0, 0.1, 1.0), Vector3(0.0, 0.05, 0.5), _flag)                                  # the hearth slab, projecting into the room
	_box(root, Vector3(0.4, 1.7, 0.6), Vector3(-0.7, 0.85, 0.3), _brick)                                # the jambs
	_box(root, Vector3(0.4, 1.7, 0.6), Vector3(0.7, 0.85, 0.3), _brick)
	_box(root, Vector3(1.8, 0.2, 0.62), Vector3(0.0, 1.8, 0.3), _frame)                                 # the lintel beam
	_box(root, Vector3(1.8, 0.7, 0.55), Vector3(0.0, 2.25, 0.28), _brick)                               # the breast
	_box(root, Vector3(1.0, 1.7, 0.05), Vector3(0.0, 0.85, 0.03), soot)                                 # the sooty back
	_box(root, Vector3(1.0, 0.04, 0.5), Vector3(0.0, 0.12, 0.28), _tone_mat(Color(0.2, 0.17, 0.15)))   # the ash bed

	_box(root, Vector3(1.0, 0.5, 0.45), Vector3(0.0, 2.6, 0.25), _brick)   # the stack's foot on the breast; fireplace_chimney carries it up through the roof

	for x in [-0.3, 0.3]:   # the firedogs
		_box(root, Vector3(0.06, 0.28, 0.06), Vector3(x, 0.24, 0.15), _tone_mat(Color(0.12, 0.12, 0.13)))
		_box(root, Vector3(0.06, 0.06, 0.4), Vector3(x, 0.14, 0.32), _tone_mat(Color(0.12, 0.12, 0.13)))

	_log_at(root, 0.7, 0.14, Vector3(0.0, 0.36, 0.2), true)
	_solid(root, Vector3(2.0, 2.4, 0.7), Vector3(0.0, 1.2, 0.3))
	return root


# The fireplace's own chimney (Dave 18 Dec 2026: "No chimneys are built out of pieces by players. Or they come in some items like the fireplace.
# We need the fireplace to have a chimney high enough to clear a 1 storey house with a 45deg roof"). A brick stack from the breast up to its top,
# with a capping course. A storey is 4 m of wall; a 45 degree roof (2 m rise a 2 m panel) over a house 8 m across, two panels a side, peaks 4 m
# above that (8 m), so the FIREPLACE_CHIMNEY_TOP_M stack clears that ridge by 1 m. Dynamic (Dave 19 Dec 2026, "Sure" to one fireplace whose chimney
# repeats sections until it is above the highest ceiling or roof over it): under a taller building the stack grows in whole
# FIREPLACE_CHIMNEY_SECTION_M sections (fireplace_chimney_top), never lower than FIREPLACE_CHIMNEY_TOP_M. Added to the code-built look and to the
# model (the model's own stack ends near 3 m); z is the stack's middle, toward the wall at the back. Look only: no collision above the breast,
# so it never blocks a roof piece.
const FIREPLACE_CHIMNEY_TOP_M := 9.0
const FIREPLACE_CHIMNEY_FROM_M := 2.6
const FIREPLACE_CHIMNEY_Z := 0.25
const FIREPLACE_CHIMNEY_SECTION_M := 1.0     # the stack grows by whole sections
const FIREPLACE_CHIMNEY_CLEAR_M := 1.0       # the top stands this far above the highest roof surface near it
const FIREPLACE_ROOF_HALF_RISE_M := 1.0      # a roof row's cover box top is its panel's middle; its high edge is at most this above (a 45 panel)
const FIREPLACE_ROOF_REACH_M := 1.0          # roofs and ceilings over the stack or this far round it count


# The chimney's top above the hearth for the highest roof or ceiling near it, `roof_up_m` above the hearth (from Cover.Index.highest_roof_over;
# -INF when there is none): whole sections up to FIREPLACE_CHIMNEY_CLEAR_M over that roof's high edge, never below FIREPLACE_CHIMNEY_TOP_M.
static func fireplace_chimney_top(roof_up_m: float) -> float:
	if is_inf(roof_up_m) or is_nan(roof_up_m):
		return FIREPLACE_CHIMNEY_TOP_M

	var need: float = roof_up_m + FIREPLACE_ROOF_HALF_RISE_M + FIREPLACE_CHIMNEY_CLEAR_M - FIREPLACE_CHIMNEY_FROM_M
	var top: float = FIREPLACE_CHIMNEY_FROM_M + ceilf(need / FIREPLACE_CHIMNEY_SECTION_M - 0.001) * FIREPLACE_CHIMNEY_SECTION_M
	return maxf(FIREPLACE_CHIMNEY_TOP_M, top)


# Draws the stack (a "Chimney" child) up to `top_m`; a stack already there is replaced (the world draws it again when a roof near it changes).
static func fireplace_chimney(root: Node3D, z: float = FIREPLACE_CHIMNEY_Z, top_m: float = FIREPLACE_CHIMNEY_TOP_M) -> void:
	_tier_materials()
	var old: Node = root.get_node_or_null("Chimney")

	if old != null:
		root.remove_child(old)
		old.queue_free()

	var stack: Node3D = Node3D.new()
	stack.name = "Chimney"
	root.add_child(stack)
	var rise: float = top_m - FIREPLACE_CHIMNEY_FROM_M
	_box(stack, Vector3(0.8, rise, 0.4), Vector3(0.0, FIREPLACE_CHIMNEY_FROM_M + rise * 0.5, z), _brick)
	_box(stack, Vector3(0.95, 0.15, 0.55), Vector3(0.0, top_m - 0.2, z), _brick)   # the capping course
	_box(stack, Vector3(0.5, 0.02, 0.2), Vector3(0.0, top_m + 0.005, z), _tone_mat(Color(0.08, 0.07, 0.06)))   # the sooty flue mouth


# A flower pot: a clay pot 0.22 m across with a soil top and a small plant in it: a few stems with leaves and five blossoms (yellow, white and pink). 0.55 m tall, no collision.
static func flower_pot() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_cyl(root, 0.12, 0.22, Vector3(0.0, 0.11, 0.0), _clay, 10, 0.16)
	_torus_at(root, 0.16, 0.02, Vector3(0.0, 0.22, 0.0), _clay)
	_cyl(root, 0.15, 0.02, Vector3(0.0, 0.2, 0.0), _tone_mat(Color(0.2, 0.14, 0.1)), 10)
	var leaf: StandardMaterial3D = _tone_mat(Color(0.3, 0.5, 0.2))
	var petals: Array = [Color(0.95, 0.85, 0.25), Color(0.95, 0.95, 0.9), Color(0.9, 0.45, 0.6), Color(0.95, 0.85, 0.25), Color(0.95, 0.95, 0.9)]

	for k in 5:
		var a: float = TAU * float(k) / 5.0 + 0.3
		var top: Vector3 = Vector3(cos(a) * 0.07, 0.42 + 0.05 * float(k % 3), sin(a) * 0.07)
		_rod(root, Vector3(cos(a) * 0.02, 0.21, sin(a) * 0.02), top, 0.008, leaf)
		_dome(root, 0.04, top, Vector3(1.0, 0.7, 1.0), _tone_mat(petals[k]), 8, 3)
		_box_rot(root, Vector3(0.08, 0.008, 0.035), Vector3(cos(a) * 0.05, 0.3, sin(a) * 0.05), Vector3(0.0, -a, 0.4), leaf)

	return root


# Window shutters (QA #173): two board leaves hung on the wall over a window (a Window 2x4's opening is 1 m wide, 1.125 to 2.125 m up, look_table.gd
# WINDOW_HOLE).
# Shut, they cover the opening; open, they lie flat against the wall either side of it. The origin is on the floor at the wall's face, as for the
# other wall-hung pieces (antler_mount); since 22 Dec 2026 the hammer hangs them there on the window (PlacementRules.doorway_fit, SHUTTERS_ATTACH).
# hole_low, hole_high: the window's opening (look_table.gd: a Window 2x4's WINDOW_HOLE, or a Window 2x2's 0.75 to 1.417 m); the leaves reach 0.04 m past it.
static func window_shutters(open: bool = false, hole_low: float = 1.125, hole_high: float = 2.125) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var leaf_w: float = 0.56
	var low: float = hole_low - 0.04
	var high: float = hole_high + 0.04
	var mid_y: float = (low + high) * 0.5

	for side in [-1.0, 1.0]:
		var cx: float = side * (leaf_w * 0.5 if not open else leaf_w * 1.5)

		for k in 3:
			_box(root, Vector3(leaf_w / 3.0 - 0.01, high - low, 0.035), Vector3(cx + (float(k) - 1.0) * leaf_w / 3.0, mid_y, 0.03), _planks)

		for y in [low + 0.14, high - 0.14]:
			_box(root, Vector3(leaf_w - 0.04, 0.08, 0.03), Vector3(cx, y, 0.065), _frame)   # the battens

	return root


static var _glass: StandardMaterial3D


# Window glass (Dave 18 Dec 2026): pale, see-through, a little shiny, seen from both sides.
static func _glass_mat() -> StandardMaterial3D:
	if _glass == null:
		_glass = StandardMaterial3D.new()
		_glass.albedo_color = Color(0.78, 0.88, 0.9, 0.25)
		_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass.metallic = 0.2
		_glass.roughness = 0.05
		_glass.cull_mode = BaseMaterial3D.CULL_DISABLED

	return _glass


# A Metal window (Dave 18 Dec 2026) in a window wall's opening, 1 m wide from `low` to `high` m up, the wall at z = 0: four glass panes in an iron
# frame with a cross of glazing bars. Solid: the opening is shut. 7 boxes, 84 triangles.
static func metal_window(low: float, high: float) -> Node3D:
	var root: Node3D = Node3D.new()
	var iron: StandardMaterial3D = _iron_mat()
	var span: float = high - low
	var mid: float = (low + high) * 0.5
	_box(root, Vector3(0.96, span - 0.04, 0.01), Vector3(0.0, mid, 0.0), _glass_mat())

	for x in [-0.48, 0.0, 0.48]:
		_box(root, Vector3(0.04, span, 0.05), Vector3(x, mid, 0.0), iron)

	for y in [low + 0.02, mid, high - 0.02]:
		_box(root, Vector3(1.0, 0.04, 0.05), Vector3(0.0, y, 0.0), iron)

	_solid(root, Vector3(1.0, span, 0.05), Vector3(0.0, mid, 0.0))
	return root


# A Glass ceiling (Dave 18 Dec 2026), 2 by 2 m as a Ceiling: glass on an iron grid of three bars each way and a rim; solid as the Ceiling, so it is
# walked on and holds the rain off. 9 boxes, 108 triangles.
static func glass_ceiling() -> Node3D:
	var root: Node3D = Node3D.new()
	var iron: StandardMaterial3D = _iron_mat()
	_box(root, Vector3(2.0, 0.02, 2.0), Vector3(0.0, 0.0, 0.0), _glass_mat())

	for k in [-0.97, -0.33, 0.33, 0.97]:
		_box(root, Vector3(0.06, 0.08, 2.0), Vector3(k, -0.02, 0.0), iron)
		_box(root, Vector3(2.0, 0.08, 0.06), Vector3(0.0, -0.02, k), iron)

	_solid(root, Vector3(2.0, 0.2, 2.0), Vector3(0.0, -0.04, 0.0))
	return root


# A Glass roof 45 or 65 (Dave 18 Dec 2026): the tier_panel shape (2 m wide over a 2 m run, rising toward -Z) in glass on iron bars. Three iron rafters
# down the slope and four iron bars across it hold the glass. The same tilted slab collider as tier_panel.
static func glass_panel(slope_deg: float = 45.0) -> Node3D:
	var tilt: float = deg_to_rad(slope_deg)
	var length: float = 2.0 / cos(tilt)         # down the slope, for a 2 m run
	var turn: Vector3 = Vector3(tilt, 0.0, 0.0)
	var iron: StandardMaterial3D = _iron_mat()
	var root: Node3D = Node3D.new()
	_box_rot(root, Vector3(2.0, 0.02, length), Vector3.ZERO, turn, _glass_mat())

	for x in [-0.97, 0.0, 0.97]:
		_box_rot(root, Vector3(0.06, 0.08, length), Vector3(x, 0.0, 0.0) + _roof_off(tilt, -0.03), turn, iron)   # a rafter down the slope

	for f in [-0.48, -0.16, 0.16, 0.48]:
		_box_rot(root, Vector3(2.0, 0.06, 0.05), _roof_along(tilt, length * f) + _roof_off(tilt, -0.02), turn, iron)   # a bar across the slope

	_solid(root, Vector3(2.0, 0.16, length), Vector3.ZERO, turn)
	return root


# An antler mount on the wall (the wall at z = 0): a wooden shield plaque 0.4 by 0.34 m, a skull cap, and a pair of branched antlers sweeping up and out, four tines each.
static func antler_mount() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var horn: StandardMaterial3D = _tone_mat(Color(0.68, 0.6, 0.45))
	_box(root, Vector3(0.4, 0.34, 0.04), Vector3(0.0, 1.9, 0.02), _planks)
	_box(root, Vector3(0.44, 0.04, 0.05), Vector3(0.0, 2.08, 0.022), _frame)
	_dome(root, 0.1, Vector3(0.0, 1.88, 0.04), Vector3(1.0, 1.0, 0.8), _tone_mat(Color(0.82, 0.78, 0.68)), 8, 3)      # the skull cap

	for side in [-1.0, 1.0]:
		var base: Vector3 = Vector3(side * 0.07, 1.98, 0.08)
		var tip: Vector3 = Vector3(side * 0.55, 2.42, 0.2)
		_rod(root, base, base + Vector3(side * 0.2, 0.2, 0.1), 0.022, horn)
		_rod(root, base + Vector3(side * 0.2, 0.2, 0.1), tip, 0.016, horn)

		for k in 4:
			var from: Vector3 = base.lerp(tip, 0.25 + 0.2 * float(k))
			_rod(root, from, from + Vector3(side * 0.03, 0.15 - 0.02 * float(k), 0.03), 0.01, horn)

	return root


# Fish mount (TODO G10 slice 2): an oval board flush on the wall (snug: the wall's face is 7 cm behind the origin, at z -0.07) with a peg. Its "Load"
# node holds the fish, shown while the mount holds one (structures.json max_units 1, the server's fill; show_load), so one look serves empty and full.
static func fish_mount() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var scales: StandardMaterial3D = _tone_mat(Color(0.5, 0.56, 0.46))
	var belly: StandardMaterial3D = _tone_mat(Color(0.78, 0.76, 0.62))
	_box(root, Vector3(0.6, 0.28, 0.03), Vector3(0.0, 1.6, -0.055), _planks)
	_box(root, Vector3(0.64, 0.03, 0.035), Vector3(0.0, 1.755, -0.05), _frame)
	_box(root, Vector3(0.64, 0.03, 0.035), Vector3(0.0, 1.445, -0.05), _frame)
	_rod(root, Vector3(0.0, 1.6, -0.04), Vector3(0.0, 1.6, 0.0), 0.012, _frame)   # the peg the fish hangs on
	var held: Node3D = Node3D.new()
	held.name = "Load"
	root.add_child(held)
	var fish: Node3D = Node3D.new()
	fish.name = "Fish"
	fish.visible = false
	held.add_child(fish)
	_oval(fish, Vector3(0.4, 0.12, 0.06), Vector3(0.02, 1.6, -0.005), scales)          # the body, head to the right
	_oval(fish, Vector3(0.3, 0.06, 0.05), Vector3(0.03, 1.575, 0.0), belly)             # the pale belly
	_box(fish, Vector3(0.08, 0.13, 0.01), Vector3(-0.21, 1.6, -0.01), scales)          # the tail
	_box(fish, Vector3(0.1, 0.03, 0.01), Vector3(0.0, 1.665, -0.01), scales)           # the back fin
	_oval(fish, Vector3(0.022, 0.022, 0.012), Vector3(0.17, 1.61, 0.022), _frame, 4, 2)      # the eye
	return root


# Clan map (QA #211, R-MAP-CLAN-WALL): a 2 x 1.5 m board frame flush on the wall (snug: the wall's face at z -0.07, as the Fish mount) round a
# bark sheet drawn in charcoal. The "Sheet" mesh is the bark the wall map is drawn on (wall_map_view.gd sets its picture once it has one).
static func clan_map() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var bark: StandardMaterial3D = _tone_mat(Color(0.74, 0.64, 0.48))
	var ink: StandardMaterial3D = _tone_mat(Color(0.16, 0.14, 0.12))
	var sheet: MeshInstance3D = MeshInstance3D.new()
	var face: BoxMesh = BoxMesh.new()
	face.size = Vector3(1.84, 1.34, 0.01)
	sheet.mesh = face
	sheet.material_override = bark
	sheet.position = Vector3(0.0, 1.6, -0.05)
	sheet.name = "Sheet"
	root.add_child(sheet)
	_box(root, Vector3(2.0, 0.08, 0.05), Vector3(0.0, 2.31, -0.045), _frame)    # the frame: top, bottom, left, right
	_box(root, Vector3(2.0, 0.08, 0.05), Vector3(0.0, 0.89, -0.045), _frame)
	_box(root, Vector3(0.08, 1.5, 0.05), Vector3(-0.96, 1.6, -0.045), _frame)
	_box(root, Vector3(0.08, 1.5, 0.05), Vector3(0.96, 1.6, -0.045), _frame)
	var lines: Node3D = Node3D.new()
	lines.name = "Sketch"   # a few charcoal lines on a sheet with no picture yet (hidden when the wall map is drawn on it)
	root.add_child(lines)
	_box(lines, Vector3(1.1, 0.012, 0.004), Vector3(-0.15, 1.85, -0.043), ink)    # a coast
	_box(lines, Vector3(0.012, 0.7, 0.004), Vector3(0.35, 1.45, -0.043), ink)     # a river
	_box(lines, Vector3(0.5, 0.012, 0.004), Vector3(0.05, 1.3, -0.043), ink)      # a road
	_box(lines, Vector3(0.05, 0.05, 0.004), Vector3(0.0, 1.6, -0.043), ink)       # the hall: where the frame hangs
	return root


# Head mount (TODO G10 slice 3): a shield board flush on the wall (snug: the wall's face at z -0.07, as the Fish mount). Its "Load" node holds
# an empty "Head" node that show_head fills from the row extras (the head's animal, a named beast drawn larger).
static func head_mount() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(0.5, 0.5, 0.03), Vector3(0.0, 1.7, -0.055), _planks)
	_box(root, Vector3(0.36, 0.12, 0.03), Vector3(0.0, 1.4, -0.055), _planks)      # the shield's point
	_box(root, Vector3(0.54, 0.04, 0.035), Vector3(0.0, 1.97, -0.05), _frame)
	var held: Node3D = Node3D.new()
	held.name = "Load"
	root.add_child(held)
	var head: Node3D = Node3D.new()
	head.name = "Head"
	head.visible = false
	held.add_child(head)
	return root


const HEADS_PATH := "res://data/items/trophies.json"
static var _head_looks: Dictionary = {}   # animal -> look group (trophies.json heads), read once


# Draws a Head mount's head for `animal` (its trophies.json heads look group) under its Load/Head node, a named beast's 1.25 times larger;
# an empty `animal` clears it. Drawn again only when the animal or the named flag changed (the node keeps the last as meta).
static func show_head(node: Node3D, animal: String, named: bool) -> void:
	var head: Node3D = node.get_node_or_null("Load/Head") as Node3D

	if head == null:
		return

	var key: String = "%s|%s" % [animal, named]

	if str(head.get_meta("head", "")) == key:
		return

	head.set_meta("head", key)

	for child in head.get_children():
		child.queue_free()

	if _head_looks.is_empty() and FileAccess.file_exists(HEADS_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(HEADS_PATH))

		for sp in (parsed.get("heads", {}) if typeof(parsed) == TYPE_DICTIONARY else {}):
			_head_looks[str(sp)] = str(parsed["heads"][sp].get("look", "wolf"))

	if animal == "":
		return

	_tier_materials()
	var group: String = str(_head_looks.get(animal, "wolf"))
	var shape: Node3D = Node3D.new()
	shape.position = Vector3(0.0, 1.7, 0.0)
	shape.scale = Vector3.ONE * (1.25 if named else 1.0)
	head.add_child(shape)
	_head_shape(shape, group)
	head.visible = true


# One head look group, facing out of the wall (+z) from the board's centre. Few segments: with the board (36) each stays under 300 triangles.
static func _head_shape(root: Node3D, group: String) -> void:
	var fur: StandardMaterial3D = _tone_mat({"bear": Color(0.3, 0.2, 0.13), "tusked": Color(0.28, 0.22, 0.18), "short_snout": Color(0.62, 0.5, 0.36), "wolf": Color(0.45, 0.43, 0.4)}.get(group, Color(0.52, 0.38, 0.24)))
	var dark: StandardMaterial3D = _tone_mat(Color(0.08, 0.07, 0.06))
	var horn: StandardMaterial3D = _tone_mat(Color(0.68, 0.6, 0.45))
	var snout_len: float = {"antlered": 0.2, "wide_antlered": 0.26, "tusked": 0.22, "bear": 0.14, "wolf": 0.2, "short_snout": 0.08}.get(group, 0.18)
	var skull: float = {"wide_antlered": 0.26, "bear": 0.26, "short_snout": 0.16}.get(group, 0.2)
	_oval(root, Vector3(0.22, 0.26, 0.16), Vector3(0.0, -0.02, 0.06), fur, 6, 2)                               # the neck and cape
	_oval(root, Vector3(skull, skull * 0.85, skull), Vector3(0.0, 0.04, 0.16), fur, 6, 2)                      # the skull
	_oval(root, Vector3(skull * 0.5, skull * 0.45, snout_len * 1.6), Vector3(0.0, -0.01, 0.2 + snout_len * 0.6), fur, 6, 2)   # the snout
	_box(root, Vector3(0.04, 0.03, 0.03), Vector3(0.0, 0.0, 0.2 + snout_len * 1.4), dark)                     # the nose

	for side in [-1.0, 1.0]:
		_box(root, Vector3(0.025, 0.025, 0.015), Vector3(side * skull * 0.32, 0.07, 0.16 + skull * 0.42), dark)   # an eye

		match group:
			"antlered", "wide_antlered":
				var base: Vector3 = Vector3(side * 0.06, 0.14, 0.14)
				var tip: Vector3 = base + Vector3(side * (0.5 if group == "wide_antlered" else 0.3), 0.36, -0.04)
				_rod(root, base, tip, 0.022, horn)

				if group == "wide_antlered":
					_box(root, Vector3(0.3, 0.14, 0.02), base.lerp(tip, 0.7), horn)   # a moose's broad palm
				else:
					for k in 3:
						var from: Vector3 = base.lerp(tip, 0.3 + 0.25 * float(k))
						_rod(root, from, from + Vector3(side * 0.03, 0.12, 0.04), 0.012, horn)
			"tusked":
				var root_at: Vector3 = Vector3(side * 0.05, -0.04, 0.2 + snout_len)
				_rod(root, root_at, root_at + Vector3(side * 0.04, 0.08, 0.03), 0.015, horn)   # a tusk
				_box(root, Vector3(0.04, 0.06, 0.02), Vector3(side * 0.08, 0.14, 0.14), fur)   # an ear
			"bear":
				_oval(root, Vector3(0.07, 0.07, 0.03), Vector3(side * 0.1, 0.16, 0.12), fur, 6, 2)   # a round ear
			_:
				_rod(root, Vector3(side * 0.06, 0.1, 0.14), Vector3(side * 0.08, 0.22, 0.12), 0.05 if group == "wolf" else 0.04, fur)   # a pointed ear

				if group == "short_snout":
					_rod(root, Vector3(side * 0.08, 0.22, 0.12), Vector3(side * 0.08, 0.27, 0.12), 0.008, dark)   # a lynx's ear tuft


# A whole ellipsoid `size` across (x, y, z), centred at `at`. Few segments: the look's triangle cap (test_look_table, 300).
static func _oval(parent: Node3D, size: Vector3, at: Vector3, material: StandardMaterial3D, segments: int = 8, rings: int = 3) -> void:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var shape: SphereMesh = SphereMesh.new()
	shape.radius = 0.5
	shape.height = 1.0
	shape.radial_segments = segments
	shape.rings = rings
	mesh.mesh = shape
	mesh.scale = size
	mesh.position = at
	mesh.material_override = material
	parent.add_child(mesh)


# --- Buildables B1a (buildables_plan.md, 10 Nov 2026): the missing foundations, doorways and windows of the live tiers. Same grid as the pieces they match:
# foundations are the 4 m square, 2 m deep body of the stone foundation (top 0.3 m above the spot), doorways and windows are 2 m by 2.4 m wall pieces with a
# one metre gap. Each tier keeps its own surfaces and joints (Kathleen's look vocabulary): log and thatch are lashed and crooked, stone has a timber lintel
# and a stone sill, brick has a brick arch.

# A round log lying along X (along_z false) or Z, `thick` across.
static func _log_along(parent: Node3D, length: float, thick: float, at: Vector3, along_z: bool) -> void:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.mesh = _log_mesh(length, thick, false)
	mesh.material_override = _cedar
	mesh.rotation = Vector3(PI * 0.5, 0.0, 0.0) if along_z else Vector3(0.0, 0.0, PI * 0.5)
	mesh.position = at
	parent.add_child(mesh)


# The Rustic - Foundation (Dave, 10 Nov 2026: a log cabin raised in the woods; logs only): the same 4 x 4 m body as the stone foundation, top 0.3 m up and 2 m
# deep, built as a log frame: four log legs, criss-cross log bracing on every side, round log sills along the top edges crossing at the corners, and a deck
# of whole logs laid across the top.
static func log_foundation() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for x in [-1.75, 1.75]:
		for z in [-1.75, 1.75]:
			_cyl(root, 0.17, 2.0, Vector3(x, -0.7, z), _cedar, 6)                      # the four log legs, from 1.7 m down to the deck

	for side in [-1.0, 1.0]:                                                    # criss-cross log bracing on all four sides
		_rod(root, Vector3(-1.7, -1.55, side * 1.78), Vector3(1.7, 0.0, side * 1.78), 0.14, _cedar)
		_rod(root, Vector3(-1.7, 0.0, side * 1.78), Vector3(1.7, -1.55, side * 1.78), 0.14, _cedar)
		_rod(root, Vector3(side * 1.78, -1.55, -1.7), Vector3(side * 1.78, 0.0, 1.7), 0.14, _cedar)
		_rod(root, Vector3(side * 1.78, 0.0, -1.7), Vector3(side * 1.78, -1.55, 1.7), 0.14, _cedar)

	for z in [-1.85, 1.85]:
		_log_along(root, 4.0, 0.3, Vector3(0.0, 0.15, z), false)                 # sills along X

	for x in [-1.85, 1.85]:
		_log_along(root, 3.4, 0.28, Vector3(x, 0.14, 0.0), true)                 # and along Z, between them (the corner joint)

	for z in [-1.85, 1.85]:   # the sills hewn flat on top, where the walls stand (round 5: the round sill tops left a slit of daylight under every wall's foot)
		_box(root, Vector3(4.0, 0.05, 0.3), Vector3(0.0, 0.275, z), _cedar)

	for x in [-1.85, 1.85]:
		_box(root, Vector3(0.3, 0.05, 4.0), Vector3(x, 0.275, 0.0), _cedar)

	for k in 12:   # the deck: logs laid across the top, hewn flat on top, their heights a little uneven; side by side out to the sills (round 5: 2 cm slits showed the ground)
		_box(root, Vector3(0.3, 0.24, 3.4), Vector3(-1.65 + 0.3 * float(k), 0.16 + 0.008 * float(k % 3), 0.0), _cedar)

	_solid(root, Vector3(4.0, 2.0, 4.0), Vector3(0.0, -0.7, 0.0))
	return root


# A brick foundation: the same body as the stone foundation, built as a brick plinth: brick sides, a stone base course wider by a hand at the ground line,
# a stone coping round the top edge and brick paving inside it.
static func brick_foundation() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(4.0, 2.0, 4.0), Vector3(0.0, -0.7, 0.0), _bricks)
	_box(root, Vector3(4.08, 0.2, 4.08), Vector3(0.0, -0.1, 0.0), _flag)            # the base course at the ground line
	_box(root, Vector3(4.04, 0.08, 4.04), Vector3(0.0, 0.27, 0.0), _mortar)         # coping round the top
	_box(root, Vector3(3.7, 0.02, 3.7), Vector3(0.0, 0.305, 0.0), _brick)           # paving inside it
	_solid(root, Vector3(4.0, 2.0, 4.0), Vector3(0.0, -0.7, 0.0))
	return root


# The solid parts of a wall piece with a one metre gap from `low` to `high` (0 for a doorway): the two sides, the part over the gap and the part under it.
static func _gap_solids(root: Node3D, low: float, high: float, thick: float) -> void:
	for x in [-0.75, 0.75]:
		_solid(root, Vector3(0.5, 2.4, thick), Vector3(x, 1.2, 0.0))

	_solid(root, Vector3(1.0, 2.4 - high, thick), Vector3(0.0, (high + 2.4) * 0.5, 0.0))

	if low > 0.0:
		_solid(root, Vector3(1.0, low, thick), Vector3(0.0, low * 0.5, 0.0))


# A log wall piece with a gap from `low` to `high` (a doorway: 0 and 2.1, a window 0.9 and 1.8: on the 0.3 m courses). `opening` is the doorway's (a window is single).
# The courses either side stop at a squared jamb post, full logs run over the gap, and a window has a split-log sill. An arched doorway's courses stop short of the curve, the
# wall between is filled in and a ring of bent timbers is laid round the arch.
static func _log_gap(low: float, high: float, opening: String = "single") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4243
	var gap: float = _gap_of(opening)
	var half: float = gap * 0.5
	var arched: bool = _is_arched(opening)

	for course in 8:
		var y: float = 0.15 + 0.3 * float(course)
		var odd: bool = course % 2 == 1
		var trim: float = rng.randf_range(0.0, 0.03)

		if y > low and y < high:
			var inner: float = _arch_half(gap, y - 0.15) if arched else half
			var outer: float = gap - (0.15 if odd else 0.0) - trim
			for s in [-1.0, 1.0]:
				_log_along(root, outer - inner, 0.3, Vector3(s * (inner + outer) * 0.5, y, 0.0), false)
		else:
			_log_along(root, gap * 2.0 - (0.3 if odd else 0.0) - trim, 0.3, Vector3(0.0, y, 0.0), false)

		if odd:
			for x in [-(gap - 0.07), gap - 0.07]:
				_box(root, Vector3(0.14, 0.12, 0.3), Vector3(x, y, 0.0), _cedar_dark)

	var jamb: float = ARCH_SPRING if arched else high - low

	for x in [-(half + 0.03), half + 0.03]:
		_box(root, Vector3(0.08, jamb, 0.32), Vector3(x, low + jamb * 0.5, 0.0), _frame)    # the jambs

	if low > 0.0:
		_box(root, Vector3(gap + 0.12, 0.06, 0.36), Vector3(0.0, low + 0.03, 0.0), _cedar)                 # the sill
		_gap_solids(root, low, high, 0.3)
	else:
		_box(root, Vector3(gap, 0.1, 0.3), Vector3(0.0, 2.05, 0.0), _frame)     # a header board over the gap, up to the course line

		if arched:
			_arch_steps(root, gap, ARCH_FILL, 0.28, _cedar)
			_arch_ring(root, gap, 10 if gap < 1.5 else 8, 0.12, 0.045, 0.34, _frame, _cedar)

		_frame_solids(root, opening, 0.3)

	return root


static func log_frame(opening: String = "single") -> Node3D:
	return _log_gap(0.0, 2.1, opening)


static func log_window() -> Node3D:
	return _log_gap(0.9, 1.8)


# The Rustic - Barn doorway (Dave 20 Dec 2026, warehouse: "medium size barn doors ... like our double doors only larger", a horse and wagon drive through):
# a 4 m wide, 4 m high log wall piece with a BARN_GAP_W x BARN_GAP_H opening (a medium barn door, about 10.5 x 11 ft). 13 courses: short logs either
# side of the gap, full logs over it, squared jambs and a header board. The solids stand only beside and over the gap.
const BARN_GAP_W := 3.2
const BARN_GAP_H := 3.4

static func log_barn_frame() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var half: float = BARN_GAP_W * 0.5
	var course: float = STOREY_M / 13.0

	for k in 13:
		var y: float = course * (float(k) + 0.5)

		if y < BARN_GAP_H:
			for s in [-1.0, 1.0]:
				_log_along(root, 2.0 - half - (0.08 if k % 2 == 1 else 0.0), course, Vector3(s * (half + 2.0) * 0.5, y, 0.0), false)
		else:
			_log_along(root, 4.0 - (0.3 if k % 2 == 1 else 0.0), course, Vector3(0.0, y, 0.0), false)

	for x in [-(half + 0.03), half + 0.03]:
		_box(root, Vector3(0.08, BARN_GAP_H, 0.32), Vector3(x, BARN_GAP_H * 0.5, 0.0), _frame)   # the jambs

	_box(root, Vector3(BARN_GAP_W + 0.14, 0.12, 0.32), Vector3(0.0, BARN_GAP_H + 0.06, 0.0), _frame)   # the header board

	for s in [-1.0, 1.0]:
		_solid(root, Vector3(2.0 - half, STOREY_M, 0.3), Vector3(s * (half + 2.0) * 0.5, STOREY_M * 0.5, 0.0))

	_solid(root, Vector3(BARN_GAP_W, STOREY_M - BARN_GAP_H, 0.3), Vector3(0.0, (BARN_GAP_H + STOREY_M) * 0.5, 0.0))
	return root


# A masonry (stone or brick) wall piece like masonry_wall with a gap from `low` to `high`: the same corner blocks and coping. Stone: dressed jamb blocks and a timber lintel
# over the gap, a projecting stone sill under a window. Brick: a flat brick arch of wedged bricks over the gap, a brick sill. `opening` is the doorway's (a window is single).
# An arched doorway has a ring of voussoirs round the curve instead (stone alternating with lighter dressed stone, brick with mortar-pale headers) and wall steps between.
static func _masonry_gap(material: String, low: float, high: float, opening: String = "single") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var stone: bool = material == "stone"
	var body: StandardMaterial3D = _stone if stone else _brick
	var gap: float = _gap_of(opening)
	var half: float = gap * 0.5
	var arched: bool = _is_arched(opening)
	var top: float = ARCH_SPRING if arched else high     # where the jamb ends and the lintel or arch begins

	for s in [-1.0, 1.0]:      # 3 mm short of the piece's end: the corner blocks' end faces sat on the wall's and flickered in stripes
		_box(root, Vector3(half - 0.003, 2.3, 0.25), Vector3(s * (gap * 0.75 - 0.0015), 1.15, 0.0), body)

	_box(root, Vector3(gap, 2.3 - (ARCH_CROWN if arched else high), 0.25), Vector3(0.0, ((ARCH_CROWN if arched else high) + 2.3) * 0.5, 0.0), body)

	if low > 0.0:
		_box(root, Vector3(gap, low, 0.25), Vector3(0.0, low * 0.5, 0.0), body)
		_box(root, Vector3(gap + 0.16, 0.07, 0.33), Vector3(0.0, low + 0.035, 0.0), _flag if stone else _brick)   # the sill

	for k in 6:   # corner blocks at each end, as masonry_wall
		var long: bool = k % 2 == 0
		for x in [-1.0, 1.0]:
			_box(root, Vector3(0.3 if long else 0.2, 0.36, 0.29), Vector3(x * (gap - (0.15 if long else 0.1)), 0.2 + 0.38 * float(k), 0.0), _mortar if stone else _brick)

	if stone:
		var rows: int = int(ceil((top - low) / 0.36))
		for k in rows:   # dressed jamb blocks, alternately long and short into the wall
			var y: float = low + 0.18 + 0.36 * float(k)
			if y < top:
				for s in [-1.0, 1.0]:      # 3 mm into the gap: a face shared with the wall's flickered in stripes (z-fighting)
					_box(root, Vector3(0.22 if k % 2 == 0 else 0.14, minf(0.34, top - y + 0.17), 0.28), Vector3(s * (half - 0.003 + (0.11 if k % 2 == 0 else 0.07)), y, 0.0), _mortar)

	if arched:
		_arch_steps(root, gap, ARCH_FILL, 0.24, body)
		_arch_ring(root, gap, 11 if gap < 1.5 else 13, 0.22, 0.045, 0.29, _flag if stone else _brick, _mortar)
	elif stone:
		_box(root, Vector3(gap + 0.4, 0.16, 0.27), Vector3(0.0, high + 0.08, 0.0), _frame)    # the timber lintel
	else:
		var chord: float = half + 0.05            # a flat segmental arch (0.18 m rise) springing from the gap's top corners, its bricks' lower ends on the gap top
		var radius: float = (chord * chord + 0.0324) / 0.36
		var reach: float = atan2(chord, sqrt(radius * radius - chord * chord))
		var count: int = int(round(chord * 20.0))

		for k in count:
			var a: float = lerpf(-reach, reach, float(k) / float(count - 1))
			var centre: Vector3 = Vector3(0.0, high + 0.11 - radius * cos(reach), 0.0)
			var at: Vector3 = centre + Vector3(sin(a), cos(a), 0.0) * radius
			_box_rot(root, Vector3(0.09, 0.22, 0.27), at, Vector3(0.0, 0.0, -a), _brick if k % 2 == 0 else _mortar)

	_box(root, Vector3(gap * 2.0 + 0.04, 0.1, 0.33), Vector3(0.0, 2.35, 0.0), _flag if stone else _mortar)

	if low > 0.0:
		_gap_solids(root, low, high, 0.3)
	else:
		_frame_solids(root, opening, 0.3)

	return root


static func masonry_frame(material: String, opening: String = "single") -> Node3D:
	return _masonry_gap(material, 0.0, 2.0, opening)


static func stone_window() -> Node3D:
	return _masonry_gap("stone", 0.9, 1.7)


static func brick_window() -> Node3D:
	return _masonry_gap("brick", 0.9, 1.7)


# A thatch window: the thatch wall with a one metre gap from 0.9 to 1.8 m (on the straw courses), a frame of lashed sticks round it (sill, lintel, jambs)
# and the twine bands either side of it.
static func thatch_window() -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	var low: float = 0.9
	var high: float = 1.8

	for x in [-0.95, 0.95]:
		_box(root, Vector3(0.1, 2.4, 0.18), Vector3(x, 1.2, 0.0), _frame)

	_box(root, Vector3(2.0, 0.1, 0.18), Vector3(0.0, 2.35, 0.0), _frame)

	for k in 8:
		var y: float = 0.15 + 0.3 * float(k)
		var shift: float = 0.04 * float((k * 5) % 3 - 1)
		var depth: float = 0.25 + 0.02 * float(k % 2)

		if y > low and y < high:
			for x in [-0.725, 0.725]:
				_box(root, Vector3(0.45, 0.3, depth), Vector3(x + shift * 0.5, y, 0.0), _thatch)
		else:
			_box(root, Vector3(1.9, 0.3, depth), Vector3(shift, y, 0.0), _thatch)

	for x in [-0.53, 0.53]:
		_box(root, Vector3(0.06, high - low + 0.1, 0.2), Vector3(x, (low + high) * 0.5, 0.0), _log)   # stick jambs

	for y in [low, high]:
		_box(root, Vector3(1.16, 0.06, 0.22), Vector3(0.0, y, 0.0), _log)                            # sill and lintel sticks

		for x in [-0.53, 0.53]:
			_box(root, Vector3(0.09, 0.09, 0.24), Vector3(x, y, 0.0), _frame)                        # the lashing at each corner

	_box(root, Vector3(1.96, 0.03, 0.27), Vector3(0.0, 0.6, 0.0), _frame)                            # twine band under the gap

	for x in [-0.725, 0.725]:
		_box(root, Vector3(0.5, 0.03, 0.27), Vector3(x, 1.5, 0.0), _frame)                           # and either side of it

	for k in 5:
		_box(root, Vector3(0.12, 0.2, 0.2), Vector3(-0.8 + 0.4 * float(k), 2.45, 0.0), _thatch)      # shaggy top edge

	_gap_solids(root, low, high, 0.25)
	return root


# --- Buildables B1b and B1c (buildables_plan.md, 10 Nov 2026): stairs, railings and the extra doorways; pillars and roof corners. ---
static var _iron: StandardMaterial3D


# Wrought iron: dark, a little metallic, rough (straps, bars, frames, hinges).
static func _iron_mat() -> StandardMaterial3D:
	if _iron == null:
		_iron = StandardMaterial3D.new()
		_iron.albedo_color = Color(0.25, 0.25, 0.27)
		_iron.metallic = 0.5
		_iron.roughness = 0.7

	return _iron


# Stairs of a tier, the wooden stairs' size and steps (1 m wide, sixteen 0.25 m steps from z = +2.0 at the foot to z = -2.0 at the top, 4.0 m up), each step solid.
# "log": split-log treads, flat face up, on two round log stringers. "stone" and "brick": solid stepped masonry down to the ground, a stone tread on each step.
# `width` and `steps`: a Stairs 2x2 (Dave 31 Dec 2026) is 2 m wide with eight steps (2 m long, 2 m up); the defaults are the 4 m flight.
static func tier_stairs(kind: String = "stone", width: float = 1.0, steps: int = STAIR_STEPS) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var rise: float = STAIR_STEP_M * float(steps)

	for i in steps:
		var top: float = STAIR_STEP_M * float(i + 1)
		var z: float = rise * 0.5 - STAIR_STEP_M * float(i) - 0.125

		if kind == "log":
			_box(root, Vector3(width - 0.06, 0.12, 0.27), Vector3(0.0, top - 0.06, z), _cedar)
			_box(root, Vector3(width - 0.1, 0.02, 0.23), Vector3(0.0, top - 0.005, z), _planks)                 # the split face
			_solid(root, Vector3(width - 0.1, STAIR_STEP_M, STAIR_STEP_M), Vector3(0.0, top - 0.125, z))
		else:
			var body: StandardMaterial3D = {"stone": _stone, "concrete": _concrete}.get(kind, _brick)
			_box(root, Vector3(width, top - 0.04, STAIR_STEP_M), Vector3(0.0, (top - 0.04) * 0.5, z), body)
			_box(root, Vector3(width + 0.04, 0.04, 0.28), Vector3(0.0, top - 0.02, z - 0.015), _concrete if kind == "concrete" else _flag)   # the tread, its nose proud of the riser
			_solid(root, Vector3(width, top, STAIR_STEP_M), Vector3(0.0, top * 0.5, z))

	if kind == "log":
		var xs: Array = [-0.38, 0.38] if width <= 1.0 else [-(width * 0.5 - 0.12), 0.0, width * 0.5 - 0.12]   # under the treads; a wide flight gets a middle one too
		for x in xs:
			var stringer: MeshInstance3D = MeshInstance3D.new()
			stringer.mesh = _log_mesh(rise * 1.4142 - 0.3, 0.2, false)
			stringer.material_override = _log
			stringer.position = Vector3(x, rise * 0.5 - 0.05, 0.0)
			stringer.rotation = Vector3(PI * 0.5 + atan2(rise, rise), 0.0, 0.0)
			root.add_child(stringer)

	return root


# Rustic - Steps (Dave 19 Dec 2026, town hall): 2 m wide (X), three 0.2 m steps from z = +0.6 at the foot to z = -0.6 at the top, 0.6 m up, so a
# foundation lifted 0.3 m (top 0.6 m) is reached from the ground. Each step a split-log tread on a solid log riser down to the ground, each step solid.
static func log_steps() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for i in 3:
		var top: float = 0.2 * float(i + 1)
		var z: float = 0.4 - 0.4 * float(i)
		_box(root, Vector3(1.96, top - 0.1, 0.38), Vector3(0.0, (top - 0.1) * 0.5, z), _cedar)     # the riser block under the tread
		_box(root, Vector3(2.0, 0.1, 0.42), Vector3(0.0, top - 0.05, z + 0.01), _cedar)             # the tread, its nose proud of the riser
		_box(root, Vector3(1.94, 0.02, 0.36), Vector3(0.0, top - 0.005, z + 0.01), _planks)         # the split face
		_solid(root, Vector3(2.0, top, 0.4), Vector3(0.0, top * 0.5, z))

	_box(root, Vector3(1.96, 0.6, 1.18), Vector3(0.0, -0.3, 0.0), _cedar)   # the skirt under the bottom step: the top is set flush with the landing, so on low ground it fills down to the earth
	return root


# A railing 2 m long (X), 1 m high, 0.1 m thick, for a ceiling or stair edge; end posts so sections share a post end to end. Solid to the top rail.
# "wood": squared posts, a top and a middle rail, pegged balusters. "iron": thin square bars between a top and a bottom rail, a round knob on each post.
static func railing(kind: String = "wood") -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	var iron: bool = kind == "iron"
	var mat: StandardMaterial3D = _iron_mat() if iron else _frame

	for x in [-0.96, 0.96]:
		_box(root, Vector3(0.05 if iron else 0.08, 1.0, 0.05 if iron else 0.08), Vector3(x, 0.5, 0.0), mat)

		if iron:
			_cyl(root, 0.03, 0.06, Vector3(x, 1.03, 0.0), mat, 8)

	_box(root, Vector3(2.0, 0.05 if iron else 0.07, 0.06 if iron else 0.09), Vector3(0.0, 0.97, 0.0), mat)     # the top rail
	_box(root, Vector3(1.92, 0.04 if iron else 0.06, 0.04 if iron else 0.06), Vector3(0.0, 0.08 if iron else 0.5, 0.0), mat)   # bottom (iron) or middle rail

	var bars: int = 12 if iron else 9

	for k in bars:
		var x: float = -0.84 + 1.68 * float(k) / float(bars - 1)
		_box(root, Vector3(0.02, 0.86, 0.02) if iron else Vector3(0.04, 0.88, 0.04), Vector3(x, 0.52, 0.0), mat if iron else _planks)

	_solid(root, Vector3(2.0, 1.0, 0.1), Vector3(0.0, 0.5, 0.0))
	return root


# The Refined doorway frames: plank walls round an empty opening (no door: BUGLIST-002). "single" is the 2 m piece with a one metre gap; "double" is two wall cells (4 m
# wide, 2.4 m high), the plank wall either side of a 2 m gap, a heavy lintel and a post at each jamb; the arched ones round the gap off with plank steps and a ring of bent
# timbers (posts stop at the springing).
static func plank_frame(opening: String = "single") -> Node3D:
	if opening == "single":
		return _wall_with_gap(0.0, 2.0, 0.5)

	_materials()
	var root: Node3D = Node3D.new()
	var gap: float = _gap_of(opening)
	var half: float = gap * 0.5
	var arched: bool = _is_arched(opening)
	var jamb: float = ARCH_SPRING if arched else 2.4

	for s in [-1.0, 1.0]:
		_box(root, Vector3(half, 2.4, 0.14), Vector3(s * gap * 0.75, 1.2, 0.0), _fine)

	_box(root, Vector3(gap, 0.4, 0.14), Vector3(0.0, 2.2, 0.0), _fine)

	for s in [-1.0, 1.0]:
		_box(root, Vector3(0.1, 2.4, 0.2), Vector3(s * (gap - 0.05), 1.2, 0.0), _frame)
		_box(root, Vector3(0.1, jamb, 0.2), Vector3(s * half, jamb * 0.5, 0.0), _frame)

	_box(root, Vector3(gap * 2.0, 0.1, 0.2), Vector3(0.0, 2.35, 0.0), _frame)

	if arched:
		_arch_steps(root, gap, ARCH_FILL, 0.13, _fine)
		_arch_ring(root, gap, 8 if gap < 1.5 else 10, 0.1, 0.045, 0.22, _frame, _frame)
	else:
		_box(root, Vector3(gap + 0.3, 0.14, 0.22), Vector3(0.0, 2.07, 0.0), _frame)       # the lintel

	_frame_solids(root, opening, 0.2)
	return root


# A pillar of a tier, standing on the spot, 2.6 m high (foundation or ceiling to the roof). Solid.
# "thatch": five sticks lashed into a bundle with twine bands. "wood": a squared post with a base block and a cap plate. "log": a round log with a sawn cap.
# "stone": blocks laid in alternate courses on a wider plinth under a cap slab. "brick": a brick shaft on a stone base under a stone cap.
static func pillar(kind: String = "wood") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var half: float = 0.25 if kind in ["stone", "brick"] else 0.2

	match kind:
		"thatch":
			for k in 5:
				var a: float = TAU * float(k) / 5.0
				_cyl(root, 0.035, 2.6, Vector3(cos(a) * 0.08, 1.3, sin(a) * 0.08), _log, 6).rotation = Vector3(0.02 * float(k % 3 - 1), 0.0, 0.02 * float((k + 1) % 3 - 1))
			for y in [0.4, 1.4, 2.4]:
				_cyl(root, 0.13, 0.05, Vector3(0.0, y, 0.0), _frame, 6)           # twine lashing
		"wood":
			_box(root, Vector3(0.36, 0.2, 0.36), Vector3(0.0, 0.1, 0.0), _frame)
			_box(root, Vector3(0.2, 2.3, 0.2), Vector3(0.0, 1.35, 0.0), _frame)
			_box(root, Vector3(0.4, 0.1, 0.4), Vector3(0.0, 2.55, 0.0), _planks)
		"log":
			_cyl(root, 0.15, 2.5, Vector3(0.0, 1.25, 0.0), _cedar, 8)
			_cyl(root, 0.13, 0.02, Vector3(0.0, 2.51, 0.0), _planks, 8)            # the sawn end grain
			_box(root, Vector3(0.4, 0.08, 0.4), Vector3(0.0, 2.56, 0.0), _frame)
		"stone":
			_box(root, Vector3(0.5, 0.25, 0.5), Vector3(0.0, 0.125, 0.0), _flag)
			for k in 6:   # 0.25 to 2.47 m, up to the cap (0.34 m blocks stopped at 2.29 and left the cap floating)
				_box(root, Vector3(0.4 if k % 2 == 0 else 0.36, 0.37, 0.36 if k % 2 == 0 else 0.4), Vector3(0.0, 0.435 + 0.37 * float(k), 0.0), _stone)
			_box(root, Vector3(0.5, 0.14, 0.5), Vector3(0.0, 2.53, 0.0), _flag)
		_:
			_box(root, Vector3(0.5, 0.2, 0.5), Vector3(0.0, 0.1, 0.0), _flag)
			_box(root, Vector3(0.4, 2.26, 0.4), Vector3(0.0, 1.33, 0.0), _bricks)
			_box(root, Vector3(0.5, 0.14, 0.5), Vector3(0.0, 2.53, 0.0), _mortar)

	_solid(root, Vector3(half * 2.0, 2.6, half * 2.0), Vector3(0.0, 1.3, 0.0))
	return root


# A square timber beam as in barn framing (Dave 19 Dec 2026), 0.25 m square and `length` m long, of squared timber (_frame). Upright: its foot at the
# spot, up the y axis (it stands like a pillar). Flat: its underside at the spot, along x from -length / 2 to +length / 2 (placement_rules beam_spot).
const BEAM_SIDE_M := 0.25

static func timber_beam(length: float, upright: bool) -> Node3D:
	_materials()
	var root: Node3D = Node3D.new()
	var size: Vector3 = Vector3(BEAM_SIDE_M, length, BEAM_SIDE_M) if upright else Vector3(length, BEAM_SIDE_M, BEAM_SIDE_M)
	var at: Vector3 = Vector3(0.0, length * 0.5 if upright else BEAM_SIDE_M * 0.5, 0.0)
	_box(root, size, at, _frame)
	_solid(root, size, at)
	return root


# Triangle foundations and ceilings (Dave 19 Dec 2026, R-BUILD-TRIANGLES): an equilateral prism, side `side`, its spot the middle (centroid), one side
# facing +z and the apex toward -z (placement_rules.gd corners_of). The top face in `top_mat`, the sides and the underside in `side_mat`; one convex collider.
static func _tri_prism(root: Node3D, side: float, bottom: float, top: float, top_mat: StandardMaterial3D, side_mat: StandardMaterial3D) -> void:
	var r: float = side / (2.0 * sqrt(3.0))
	var pts: Array = [Vector2(0.0, -2.0 * r), Vector2(side * 0.5, r), Vector2(-side * 0.5, r)]   # apex, right, left: clockwise seen from above
	var cap: SurfaceTool = SurfaceTool.new()
	cap.begin(Mesh.PRIMITIVE_TRIANGLES)
	cap.set_normal(Vector3.UP)

	for p in pts:
		cap.set_uv(p * 0.5)
		cap.add_vertex(Vector3(p.x, top, p.y))

	var body: SurfaceTool = SurfaceTool.new()
	body.begin(Mesh.PRIMITIVE_TRIANGLES)
	body.set_normal(Vector3.DOWN)

	for i in [0, 2, 1]:
		body.set_uv(pts[i] * 0.5)
		body.add_vertex(Vector3(pts[i].x, bottom, pts[i].y))

	for i in 3:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % 3]
		var out: Vector2 = Vector2(b.y - a.y, a.x - b.x).normalized()
		body.set_normal(Vector3(out.x, 0.0, out.y))

		for v in [[a, top, 0.0], [a, bottom, 0.0], [b, bottom, side], [a, top, 0.0], [b, bottom, side], [b, top, side]]:
			body.set_uv(Vector2(float(v[2]) * 0.5, float(v[1]) * 0.5))
			body.add_vertex(Vector3((v[0] as Vector2).x, float(v[1]), (v[0] as Vector2).y))

	for pair in [[cap, top_mat], [body, side_mat]]:
		var mesh: MeshInstance3D = MeshInstance3D.new()
		mesh.mesh = (pair[0] as SurfaceTool).commit()
		mesh.material_override = pair[1]
		root.add_child(mesh)

	var body_solid: StaticBody3D = StaticBody3D.new()
	body_solid.set_meta("placed_structure", true)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
	var corners: PackedVector3Array = PackedVector3Array()

	for p in pts:
		corners.append(Vector3(p.x, top, p.y))
		corners.append(Vector3(p.x, bottom, p.y))

	hull.points = corners
	shape.shape = hull
	body_solid.add_child(shape)
	root.add_child(body_solid)


# A triangle foundation of tier `kind` (thatch, log, wood, stone, brick, engineered, fortified): side 4 m, the square foundation's body (0.3 m above the
# spot to 1.7 m below it) in the tier's skin.
static func tri_foundation(kind: String = "stone") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var skins: Dictionary = {"thatch": [_thatch, _logs], "log": [_cedar, _cedar], "wood": [_planks, _planks], "stone": [_earth, _stone], "brick": [_brick, _bricks], "engineered": [_concrete, _concrete], "fortified": [_concrete, _concrete]}
	var pair: Array = skins.get(kind, skins["stone"])
	_tri_prism(root, 4.0, -1.7, 0.3, pair[0], pair[1])
	return root


# A triangle ceiling of tier `kind` (log, wood, stone, brick, engineered, fortified): side 2 m, 0.12 m thick from its spot up (tier_floor).
static func tri_ceiling(kind: String = "stone") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var skins: Dictionary = {"log": _cedar, "wood": _planks, "stone": _flag, "brick": _brick, "engineered": _concrete, "fortified": _concrete}
	var mat: StandardMaterial3D = skins.get(kind, _planks)
	_tri_prism(root, 2.0, 0.0, 0.12, mat, _frame if kind in ["log", "wood"] else mat)
	return root


# A triangle roof of tier `kind` (thatch, log, wood, stone, brick, engineered, fortified; Dave 20 Dec 2026, R-BUILD-TRIANGLES): the plan of a 4 m
# triangle foundation, its spot the middle at the eave's height, its low side (the eave) along +z, rising at `slope_deg` to the apex at -z. A slab of
# the tier's roof cover (ROOF_SPEC; thatch for Crude) 0.16 m thick over boards, with a fascia along the eave; one convex collider.
static func tri_roof(kind: String = "stone", slope_deg: float = 45.0) -> Node3D:
	_materials()
	_tier_materials()
	var root: Node3D = Node3D.new()
	var side: float = 4.0
	var r: float = side / (2.0 * sqrt(3.0))
	var rise: float = 3.0 * r * tan(deg_to_rad(slope_deg))
	var spec: Array = ROOF_SPEC.get(kind, ROOF_SPEC["wood"])
	var cover_mat: StandardMaterial3D = _thatch if kind == "thatch" else _tone_mat(spec[0])
	var under_mat: StandardMaterial3D = _thatch if kind == "thatch" else _roof_mat(str(spec[3]))
	var fascia_mat: StandardMaterial3D = _frame if kind == "thatch" else _roof_mat(str(spec[6]))
	var low: PackedVector3Array = PackedVector3Array([Vector3(-side * 0.5, 0.0, r), Vector3(side * 0.5, 0.0, r), Vector3(0.0, rise, -2.0 * r)])   # eave left, eave right, apex
	var normal: Vector3 = (low[1] - low[0]).cross(low[2] - low[0]).normalized()

	if normal.y < 0.0:
		normal = -normal

	var top: PackedVector3Array = PackedVector3Array()

	for p in low:
		top.append(p + normal * 0.16)   # the cover's thickness

	var cover: SurfaceTool = SurfaceTool.new()
	cover.begin(Mesh.PRIMITIVE_TRIANGLES)
	_tri_out(cover, top[0], top[1], top[2], normal)
	_mesh_of(root, cover, cover_mat)
	var body: SurfaceTool = SurfaceTool.new()
	body.begin(Mesh.PRIMITIVE_TRIANGLES)
	_tri_out(body, low[0], low[1], low[2], -normal)
	var middle: Vector3 = (low[0] + low[1] + low[2]) / 3.0

	for i in 3:
		var j: int = (i + 1) % 3
		var out: Vector3 = (low[i] + low[j]) * 0.5 - middle
		_tri_out(body, low[i], low[j], top[j], out)
		_tri_out(body, low[i], top[j], top[i], out)

	_mesh_of(root, body, under_mat)
	_box_rot(root, Vector3(side, 0.14, 0.04), Vector3(0.0, 0.0, r + 0.02), Vector3.ZERO, fascia_mat)   # the fascia along the eave
	var solid: StaticBody3D = StaticBody3D.new()
	solid.set_meta("placed_structure", true)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
	var points: PackedVector3Array = low.duplicate()
	points.append_array(top)
	hull.points = points
	shape.shape = hull
	solid.add_child(shape)
	root.add_child(solid)
	return root


# A roof corner (GOALS-REPAIR A-37; placement_rules.gd roof_hip_pick): the 2 m square at a building's corner, no posts, two sloped faces meeting along a
# hip, each the continuation of the panels on one side (tier_panel and thatch_roof, at `slope_deg` 45 or 65). Its spot is the square's middle, its faces
# rise toward -Z and -X: the outer corner (+1, -rise / 2, +1) is low, the inner (-1, +rise / 2, -1) high. Each face is a slab 0.16 m thick round the plane
# a panel's middle lies on, so it meets the panel beside it flush; a hip cap along the meeting line and, for thatch, the shaggy eave along both low edges.
# `kind` is "thatch" or a ROOF_SPEC kind ("wood", "log", "stone", "brick", "engineered", "fortified"). One convex collider per face.
# `valley` draws the inside corner (Dave 5 Dec 2026): the same faces rising the same ways, but meeting in a valley, so the corners at (-1, +1) and
# (+1, -1) are high, the low outer corner sits where the two wall tops meet, and a valley board runs up the meeting line; no eave.
static func roof_hip(kind: String = "wood", slope_deg: float = 45.0, valley: bool = false) -> Node3D:
	_tier_materials()
	_materials()
	var root: Node3D = Node3D.new()
	var tilt: float = deg_to_rad(slope_deg)
	var r: float = 2.0 * tan(tilt)
	var off: Vector3 = Vector3(0.0, 0.08 / cos(tilt), 0.0)          # half the slab's 0.16 m, measured straight up
	var outer: Vector3 = Vector3(1.0, -r * 0.5, 1.0)
	var inner: Vector3 = Vector3(-1.0, r * 0.5, -1.0)
	var side: float = r * 0.5 if valley else -r * 0.5   # the height of the two side corners: low on a hip, high on an inside corner
	var faces: Array = [[outer, Vector3(-1.0, side, 1.0), inner], [outer, inner, Vector3(1.0, side, -1.0)]]   # a hip's faces rise toward -Z and -X
	if valley:
		faces = [[outer, Vector3(1.0, side, -1.0), inner], [outer, inner, Vector3(-1.0, side, 1.0)]]   # rising toward -Z, toward -X, meeting in the valley
	var cover_mat: StandardMaterial3D = _thatch if kind == "thatch" else _tone_mat(ROOF_SPEC.get(kind, ROOF_SPEC["wood"])[0])
	var under_mat: StandardMaterial3D = _frame if kind == "thatch" else _roof_mat(ROOF_SPEC.get(kind, ROOF_SPEC["wood"])[3])
	var cover: SurfaceTool = SurfaceTool.new()
	cover.begin(Mesh.PRIMITIVE_TRIANGLES)
	var under: SurfaceTool = SurfaceTool.new()
	under.begin(Mesh.PRIMITIVE_TRIANGLES)

	for face in faces:
		var top: Array = []
		var low: Array = []

		for p in face:
			top.append((p as Vector3) + off)
			low.append((p as Vector3) - off)

		_tri_out(cover, top[0], top[1], top[2], Vector3.UP)
		_tri_out(under, low[0], low[1], low[2], Vector3.DOWN)

		for k in 3:   # the slab's three edges
			var a: int = k
			var b: int = (k + 1) % 3
			var out: Vector3 = ((top[a] as Vector3) + (top[b] as Vector3) - 2.0 * (((top[0] as Vector3) + (top[1] as Vector3) + (top[2] as Vector3)) / 3.0))
			_tri_out(cover, top[a], top[b], low[b], out)
			_tri_out(cover, top[a], low[b], low[a], out)

		var body: StaticBody3D = StaticBody3D.new()
		body.set_meta("placed_structure", true)
		var shape: CollisionShape3D = CollisionShape3D.new()
		var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
		hull.points = PackedVector3Array(top + low)
		shape.shape = hull
		body.add_child(shape)
		root.add_child(body)

	_mesh_of(root, cover, cover_mat)
	_mesh_of(root, under, under_mat)
	_rod(root, outer + off * (0.6 if valley else 1.4), inner + off * (0.6 if valley else 1.4), 0.07, _thatch if kind == "thatch" else cover_mat)   # the hip cap, or the valley board

	if kind != "thatch":   # the tier panel's pattern on both faces (Lane A 5 Dec 2026): course edges across the slope, and tile ribs down it on the clay tiers
		var spec: Array = ROOF_SPEC.get(kind, ROOF_SPEC["wood"])
		var rises: Array = [Vector3(0.0, 0.0, -1.0), Vector3(-1.0, 0.0, 0.0)]   # face 0 rises toward -Z, face 1 toward -X, hip and inside corner alike

		for f in 2:
			var rise: Vector3 = rises[f]
			var across: Vector3 = Vector3(-rise.z, 0.0, -rise.x)
			var lift: Vector3 = off + Vector3(0.0, 0.005, 0.0)   # low, so a level course strip does not stand off the slope at its downhill edge (review)

			for k in range(1, int(spec[1])):   # a course edge every run / courses, from the low eave
				var at: Vector3 = rise * (-1.0 + 2.0 * float(k) / float(spec[1]))
				_face_line(root, faces[f], at, across, lift, 0.03, cover_mat)

			if spec[4] == "round":
				for i in 6:   # six ribs a face, not the panel's eight: a corner keeps under its 300 triangle cap (test_look_table)
					_face_line(root, faces[f], across * (-0.8 + 0.32 * float(i)), rise, lift + Vector3(0.0, 0.01, 0.0), 0.06, cover_mat)

	if kind == "thatch" and not valley:
		for k in 6:   # the shaggy low eave along both outer edges
			var t: float = -0.85 + 0.34 * float(k)
			_box_rot(root, Vector3(0.16, 0.18, 0.14), Vector3(t, -r * 0.5, 1.0), Vector3(tilt, 0.0, 0.0), _thatch)
			_box_rot(root, Vector3(0.14, 0.18, 0.16), Vector3(1.0, -r * 0.5, t), Vector3(0.0, 0.0, -tilt), _thatch)

	return root


# A thin strip on the sloped triangle `tri` (three Vector3 corners): the part of the level line through `at` along `dir` that lies over the triangle,
# lifted onto the face by its plane and then by `lift`. Nothing when the line misses the triangle. Used for the courses and tile ribs of roof_hip.
static func _face_line(root: Node3D, tri: Array, at: Vector3, dir: Vector3, lift: Vector3, thick: float, material: StandardMaterial3D) -> void:
	var lo: float = INF
	var hi: float = -INF

	for e in 3:
		var a: Vector3 = tri[e]
		var b: Vector3 = tri[(e + 1) % 3]
		var ex: float = b.x - a.x
		var ez: float = b.z - a.z
		var den: float = dir.x * ez - dir.z * ex

		if absf(den) < 0.000001:
			continue

		var t: float = ((a.x - at.x) * ez - (a.z - at.z) * ex) / den
		var u: float = ((a.x - at.x) * dir.z - (a.z - at.z) * dir.x) / den

		if u >= -0.0001 and u <= 1.0001:
			lo = minf(lo, t)
			hi = maxf(hi, t)

	if hi - lo < 0.05:
		return

	var p0: Vector3 = tri[0]
	var n: Vector3 = ((tri[1] as Vector3) - p0).cross((tri[2] as Vector3) - p0)
	var ends: Array = []

	for t in [lo + 0.02, hi - 0.02]:
		var q: Vector3 = at + dir * float(t)
		q.y = p0.y - (n.x * (q.x - p0.x) + n.z * (q.z - p0.z)) / n.y
		ends.append(q + lift)

	_rod(root, ends[0], ends[1], thick, material)


# A gable end (the gable ends, 5 Dec 2026; placement_rules.gd roof_gable_pick): upright on a wall top or under a roof panel's side, in that plane, 2 m wide
# (x -1 to +1) and as thick as the tier's wall (z -0.125 to +0.125, Fortified 0.15), its spot the middle of its foot. It rises toward -X under the roof row
# `row` at `slope_deg`: its top runs from (row - 1) rises at x = +1 to `row` rises at x = -1 (a triangle for row 1, the one shape since Dave 13 Dec 2026, D3;
# row 2 is the old second-row shape, still drawn where one stands). `kind` is the tier: "thatch" (daub), "log", "wood", "stone",
# "brick", "engineered" or "fortified" (concrete, an iron band along the top). One convex collider, the slab itself.
static func gable(kind: String = "wood", slope_deg: float = 45.0, row: int = 1) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var r: float = 2.0 * tan(deg_to_rad(slope_deg))
	var low: float = r * float(row - 1)
	var high: float = r * float(row)
	var half: float = 0.15 if kind == "fortified" else 0.125
	var face: Array = [Vector3(1.0, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0), Vector3(-1.0, high, 0.0)]
	if low > 0.001:
		face.append(Vector3(1.0, low, 0.0))
	var mats: Dictionary = {"thatch": _daub, "log": _logs, "wood": _planks, "stone": _blocks, "brick": _bricks, "engineered": _concrete, "fortified": _concrete}
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var front: Array = []
	var back: Array = []
	for p in face:
		front.append((p as Vector3) + Vector3(0.0, 0.0, half))
		back.append((p as Vector3) - Vector3(0.0, 0.0, half))

	for k in range(1, face.size() - 1):
		_tri_out(st, front[0], front[k], front[k + 1], Vector3.BACK)
		_tri_out(st, back[0], back[k], back[k + 1], Vector3.FORWARD)

	var middle: Vector3 = Vector3(0.0, high * 0.4, 0.0)

	for k in face.size():   # the edges round it
		var a: int = k
		var b: int = (k + 1) % face.size()
		var out: Vector3 = (((face[a] as Vector3) + (face[b] as Vector3)) * 0.5 - middle)
		_tri_out(st, front[a], front[b], back[b], out)
		_tri_out(st, front[a], back[b], back[a], out)

	_mesh_of(root, st, mats.get(kind, _planks))
	var body: StaticBody3D = StaticBody3D.new()
	body.set_meta("placed_structure", true)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
	hull.points = PackedVector3Array(front + back)
	shape.shape = hull
	body.add_child(shape)
	root.add_child(body)

	if kind == "fortified":
		_rod(root, Vector3(1.0, low + 0.03, 0.0), Vector3(-1.0, high + 0.03, 0.0), 0.04, _iron_mat())   # an iron band along the top

	return root


# A Wall 2x2 or Wall 2x1 (newWallPlan.md, Dave 13 Dec 2026, D1): the tier's wall look (`tier`: "thatch", "log", "wood", "stone", "brick", "engineered" or
# "fortified") drawn `height` m tall, 2 m wide, its spot the foot. The meshes of the 2.4 m wall are squeezed to the height under one node (a look only, never a
# physics body) and its solid is one box of its own height and thickness. Without model files (the model files draw the real cut of the tier's wall) it is
# the wall look shorter.
# shortcut: the courses of a squeezed log or brick wall are thinner than the tier's wall; the model files give the right courses, revisit if Dave complains.
static func short_wall(tier: String, height: float) -> Node3D:
	var full: Node3D
	match tier:
		"thatch":
			full = thatch_wall()
		"log":
			full = log_wall()
		"stone", "brick":
			full = masonry_wall(tier)
		"engineered":
			full = concrete_wall(false)
		"fortified":
			full = concrete_wall(true)
		_:
			full = wall("wood")

	var root: Node3D = Node3D.new()
	var visual: Node3D = Node3D.new()
	visual.scale = Vector3(1.0, height / 2.4, 1.0)
	root.add_child(visual)
	var thick: float = 0.25

	for child in full.get_children():
		full.remove_child(child)

		if child is StaticBody3D:
			for shape in child.find_children("*", "CollisionShape3D", true, false):
				var box: BoxShape3D = (shape as CollisionShape3D).shape as BoxShape3D

				if box != null:
					thick = maxf(thick, box.size.z)

			child.free()
		else:
			visual.add_child(child)

	full.free()
	_solid(root, Vector3(2.0, height, thick), Vector3(0.0, height * 0.5, 0.0))
	return root


# A wall, doorway or window of a tier drawn one storey tall (newWallPlan.md, D2, D7, D8: every wall, doorway and window is 4.0 m tall now): `root` is the
# piece as its 2.4 m look builds it (the opening, the doors and the hang-ups stay as they were) and over it a band of the tier's wall, `width` m wide, up to
# STOREY_M, solid. A look only; the model files draw the joined 4.0 m model (tools/cut_wall_models.py).
# shortcut: the band is one plain box of the tier's wall colour, without the course lines; the model files give them, revisit if Dave complains.
const STOREY_M := 4.0       # one storey: the height of a wall, doorway, window, pillar and stair (was 2.4)
const OLD_WALL_M := 2.4     # the height the wall looks above are built to

static func tall(root: Node3D, tier: String, width: float, base: float = OLD_WALL_M) -> Node3D:
	var rise: float = STOREY_M - base
	var thick: float = 0.3 if tier in ["fortified", "log"] else 0.25
	_box(root, Vector3(width, rise, thick - 0.06), Vector3(0.0, base + rise * 0.5, 0.0), _band_material(tier))
	_solid(root, Vector3(width, rise, thick), Vector3(0.0, base + rise * 0.5, 0.0))
	return root


static func _band_material(tier: String) -> StandardMaterial3D:
	_tier_materials()

	match tier:
		"thatch":
			return _thatch
		"log":
			return _cedar
		"stone":
			return _stone
		"brick":
			return _bricks
		"engineered", "fortified":
			return _concrete

	return _planks


# `model` (any look built to `from_h` m tall) drawn `to_h` m tall: its meshes squeezed or stretched under one node, its box solids resized the same way
# (a Window 2x2 or a Pillar 4 m, 2 m or 1 m from the old 2.4 m window or the 2.6 m pillar). A look only; the model files draw the real cut.
# A Window 2x2's opening moves with the squeeze (0.75 to 1.42 m), as its model file does. A Window 2x4's opening moves up with the stretch to 3.0 m
# (1.125 to 2.125 m, look_table.gd WINDOW_LOOK_M, Dave 18 Dec 2026: eye level).
static func stretched(model: Node3D, from_h: float, to_h: float) -> Node3D:
	var s: float = to_h / from_h
	var root: Node3D = Node3D.new()
	var visual: Node3D = Node3D.new()
	visual.scale = Vector3(1.0, s, 1.0)
	root.add_child(visual)

	for child in model.get_children():
		model.remove_child(child)

		if child is StaticBody3D:
			for shape in child.find_children("*", "CollisionShape3D", true, false):
				var box: BoxShape3D = (shape as CollisionShape3D).shape as BoxShape3D

				if box != null:
					var at: Vector3 = (shape as CollisionShape3D).position
					_solid(root, Vector3(box.size.x, box.size.y * s, box.size.z), Vector3(at.x, at.y * s, at.z), (shape as CollisionShape3D).rotation)

			child.free()
		else:
			visual.add_child(child)

	model.free()
	return root


# --- Buildables B2 (buildables_plan.md, 10 Nov 2026): fences and gates. A section is 2 m long along X with a post at each end (x = -1 and +1) that the next
# section shares (placement_rules.gd fence_ends; sections turn in 45 degree steps). Every post and pier is eight-sided, so two sections meeting at 0, 45 or
# 90 degrees draw the same post in the same place. A gate is the fence's two posts with a leaf between them on a hinge at the -X post; open, the leaf
# stands swung a quarter turn out to +Z.

const FENCE_SPEC := {
	# kind: [height, post radius, depth]
	"thatch": [1.0, 0.05, 0.2],
	"wood": [1.1, 0.06, 0.15],
	"log": [1.1, 0.1, 0.2],
	"palisade": [2.6, 0.14, 0.4],
	"stone": [1.0, 0.2, 0.4],
	"stone_gate": [1.2, 0.2, 0.4],
	"brick": [1.1, 0.15, 0.3],
	"brick_gate": [1.2, 0.15, 0.3],
	"iron": [1.4, 0.04, 0.1],
}


# The post reaches POST_FOOT_M into the ground: a piece stands at the ground under its middle, so on a slope the downhill post of a 2 m section
# hung in the air (up to half of a fence's 1 m rise). Only the drawn post goes down; its solid starts at the ground as before.
const POST_FOOT_M := 0.5


static func _post(root: Node3D, x: float, radius: float, height: float, material: StandardMaterial3D) -> void:
	_cyl(root, radius, height + POST_FOOT_M, Vector3(x, (height - POST_FOOT_M) * 0.5, 0.0), material, 8)
	_solid(root, Vector3(radius * 1.6, height, radius * 1.6), Vector3(x, height * 0.5, 0.0))


# The posts or piers of a section, with their tops: a lashing (thatch), a peg (log), a point (palisade), a cap stone (stone, brick), a knob (iron).
static func _fence_posts(root: Node3D, kind: String, height: float, radius: float) -> void:
	for x in [-1.0, 1.0]:
		match kind:
			"thatch":
				_post(root, x, radius, height + 0.05, _log)
				_cyl(root, radius + 0.015, 0.05, Vector3(x, height - 0.1, 0.0), _frame, 8)
			"wood":
				_post(root, x, radius, height, _frame)
			"log":
				_post(root, x, radius, height, _cedar)
				_cyl(root, radius - 0.02, 0.01, Vector3(x, height + 0.005, 0.0), _planks, 8)
			"palisade":
				_post(root, x, radius, height - 0.3, _log)
				_cyl(root, radius, 0.3, Vector3(x, height - 0.15, 0.0), _log, 8, 0.0)
			"stone":
				_post(root, x, radius, height - 0.08, _stone)
				_cyl(root, radius + 0.03, 0.08, Vector3(x, height - 0.04, 0.0), _flag, 8)
			"brick":
				_cyl(root, radius + 0.02, 0.16, Vector3(x, 0.08, 0.0), _flag, 8)
				_post(root, x, radius, height - 0.06, _bricks)
				_cyl(root, radius + 0.025, 0.06, Vector3(x, height - 0.03, 0.0), _mortar, 8)
			_:
				_post(root, x, radius, height - 0.05, _iron_mat())
				_cyl(root, radius * 0.9, 0.06, Vector3(x, height - 0.03, 0.0), _iron_mat(), 8)


# The fill between the posts, `w` m wide centred on x = 0, `height` high: the same for a fence and for a gate leaf (a gate adds its frame).
static func _fence_fill(root: Node3D, kind: String, w: float, height: float, leaf: bool) -> void:
	match kind:
		"thatch":
			for k in 3:
				_cyl(root, 0.025, height - 0.05, Vector3(lerpf(-w * 0.5 + 0.2, w * 0.5 - 0.2, float(k) / 2.0), (height - 0.05) * 0.5, 0.0), _log, 6)   # sails
			for k in 7:
				var y: float = 0.15 + 0.12 * float(k)
				_box(root, Vector3(w, 0.05, 0.04), Vector3(0.0, y, 0.025 * (1.0 if k % 2 == 0 else -1.0)), _log)            # woven rods, in and out
			if leaf:
				for y in [0.1, height - 0.08]:
					_box(root, Vector3(w, 0.05, 0.06), Vector3(0.0, y, 0.0), _log)
		"wood":
			for y in [0.3, height - 0.25]:
				_box(root, Vector3(w, 0.08, 0.04), Vector3(0.0, y, 0.04), _frame)                                             # rails
			var pickets: int = int(floor(w / 0.2))
			for k in pickets:
				var x: float = -w * 0.5 + 0.075 + (w - 0.15) * float(k) / float(maxi(pickets - 1, 1))
				_box(root, Vector3(0.08, height - 0.12, 0.025), Vector3(x, (height - 0.12) * 0.5 + 0.02, 0.0), _planks)
				_box_rot(root, Vector3(0.057, 0.057, 0.025), Vector3(x, height - 0.1, 0.0), Vector3(0.0, 0.0, PI * 0.25), _planks)   # the pointed top
			if leaf:
				var brace_angle: float = atan2(height - 0.55, w - 0.1)
				_box_rot(root, Vector3(sqrt(pow(w - 0.1, 2.0) + pow(height - 0.55, 2.0)), 0.07, 0.04), Vector3(0.0, height * 0.5 - 0.01, 0.04), Vector3(0.0, 0.0, brace_angle), _frame)   # the Z brace
		"log":
			var rails: Array = [0.45, 0.9] if not leaf else [0.2, 0.55, 0.9]
			for y in rails:
				_box(root, Vector3(w + (0.0 if leaf else 0.12), 0.14, 0.1), Vector3(0.0, y, 0.0), _cedar)                       # split rails, into the posts
				_box(root, Vector3(w, 0.02, 0.08), Vector3(0.0, y + 0.07, 0.0), _planks)
			if leaf:
				for x in [-w * 0.5 + 0.06, w * 0.5 - 0.06]:
					_box(root, Vector3(0.1, 0.95, 0.1), Vector3(x, 0.55, 0.0), _cedar)
				_box_rot(root, Vector3(sqrt(pow(w - 0.12, 2.0) + 0.49), 0.1, 0.08), Vector3(0.0, 0.55, 0.06), Vector3(0.0, 0.0, atan2(0.7, w - 0.12)), _cedar)
			else:
				for x in [-0.94, 0.94]:
					for y in rails:
						_cyl(root, 0.02, 0.24, Vector3(x, y, 0.0), _frame, 6).rotation = Vector3(PI * 0.5, 0.0, 0.0)          # the pegs through the posts
		"palisade":
			var stakes: int = int(round(w / 0.28))
			for k in stakes:
				var x: float = -w * 0.5 + w * (float(k) + 0.5) / float(stakes)
				var top: float = height - 0.3 - 0.06 * float((k * 7) % 3)
				_cyl(root, 0.13, top, Vector3(x, top * 0.5, 0.0), _log, 7)
				_cyl(root, 0.13, 0.3, Vector3(x, top + 0.15, 0.0), _log, 7, 0.0)                                                # sharpened
			for y in [0.6, 1.9]:
				_box(root, Vector3(w + (0.0 if leaf else 0.2), 0.12, 0.06), Vector3(0.0, y, -0.17), _frame)                   # rails on the inside
			if leaf:
				_box_rot(root, Vector3(sqrt(pow(w - 0.2, 2.0) + 1.69), 0.12, 0.06), Vector3(0.0, 1.25, -0.17), Vector3(0.0, 0.0, atan2(1.3, w - 0.2)), _frame)
		"stone":
			if not leaf:
				_box(root, Vector3(w + 0.1, 0.6, 0.4), Vector3(0.0, 0.3, 0.0), _stone)                                         # the batter, wide at the foot
				_box(root, Vector3(w + 0.1, 0.24, 0.32), Vector3(0.0, 0.72, 0.0), _stone)
				var copes: int = int(floor(w / 0.17))
				for k in copes:   # capstones on edge, each leaning a little
					var x: float = -w * 0.5 + 0.085 + (w - 0.17) * float(k) / float(maxi(copes - 1, 1))
					_box_rot(root, Vector3(0.12, 0.16, 0.36), Vector3(x, height - 0.09, 0.0), Vector3(0.0, 0.0, 0.08 * float((k * 5) % 3 - 1)), _stone if k % 2 == 0 else _flag)
		"brick":
			if not leaf:
				_box(root, Vector3(w + 0.1, 0.16, 0.3), Vector3(0.0, 0.08, 0.0), _flag)                                        # the stone plinth
				_box(root, Vector3(w + 0.1, height - 0.26, 0.22), Vector3(0.0, 0.16 + (height - 0.26) * 0.5, 0.0), _bricks)
				_box(root, Vector3(w + 0.1, 0.1, 0.28), Vector3(0.0, height - 0.05, 0.0), _mortar)                             # coping
		_:
			if not leaf:
				_box(root, Vector3(w + 0.06, 0.25, 0.1), Vector3(0.0, 0.125, 0.0), _brick)                                     # the brick plinth
			var base: float = 0.05 if leaf else 0.25
			for y in [base + 0.12, height - 0.15]:
				_box(root, Vector3(w, 0.03, 0.03), Vector3(0.0, y, 0.0), _iron_mat())
			var bars: int = int(floor(w / 0.16))
			for k in bars:
				var x: float = -w * 0.5 + 0.06 + (w - 0.12) * float(k) / float(maxi(bars - 1, 1))
				_box(root, Vector3(0.018, height - base - 0.08, 0.018), Vector3(x, base + (height - base - 0.08) * 0.5, 0.0), _iron_mat())
				_box_rot(root, Vector3(0.03, 0.03, 0.018), Vector3(x, height - 0.07, 0.0), Vector3(0.0, 0.0, PI * 0.25), _iron_mat())   # spear tips

	if kind in ["stone", "brick"] and leaf:   # a timber leaf between the piers: boards, two rails and a brace
		var boards: int = int(floor(w / 0.16))
		for k in boards:
			_box(root, Vector3(0.15, height - 0.2, 0.04), Vector3(-w * 0.5 + 0.08 + (w - 0.16) * float(k) / float(maxi(boards - 1, 1)), (height - 0.2) * 0.5 + 0.05, 0.0), _planks)
		for y in [0.3, height - 0.35]:
			_box(root, Vector3(w, 0.1, 0.04), Vector3(0.0, y, 0.04), _frame)
		_box_rot(root, Vector3(sqrt(pow(w - 0.1, 2.0) + pow(height - 0.75, 2.0)), 0.08, 0.04), Vector3(0.0, height * 0.5 - 0.02, 0.04), Vector3(0.0, 0.0, atan2(height - 0.75, w - 0.1)), _frame)


# A fence section (B2): `kind` "thatch" (stake and wattle), "wood" (picket), "log" (split rail), "palisade" (sharpened stakes, 2.6 m), "stone" (dry-stone
# wall with capstones on edge), "brick" (brick on a stone plinth), "iron" (railing on a brick plinth). Solid between the posts.
static func fence(kind: String = "wood") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var spec: Array = FENCE_SPEC[kind]
	var height: float = spec[0]
	var w: float = 2.0 - 2.0 * float(spec[1]) * 0.9
	_fence_posts(root, kind, height, spec[1])
	_fence_fill(root, kind, w, height, false)
	_solid(root, Vector3(w, height, minf(float(spec[2]), 0.3)), Vector3(0.0, height * 0.5, 0.0))
	return root


# A gate (B2): the section's two posts (stone and brick: piers, 1.2 m) and a leaf hung on the -X post. Shut, it blocks the gap; open, it stands swung out to +Z.
static func gate(kind: String = "wood", open: bool = false) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var spec: Array = FENCE_SPEC.get(kind + "_gate", FENCE_SPEC[kind])
	var height: float = spec[0]
	var w: float = 2.0 - 2.0 * float(spec[1]) - 0.04
	_fence_posts(root, kind, height, spec[1])
	var hinge: Node3D = Node3D.new()
	hinge.position = Vector3(-w * 0.5, 0.0, 0.0)
	root.add_child(hinge)
	var leaf: Node3D = Node3D.new()
	leaf.position = Vector3(w * 0.5, 0.0, 0.0)
	hinge.add_child(leaf)
	_fence_fill(leaf, kind, w, height - (0.15 if kind in ["stone", "brick"] else 0.0), true)
	_solid(leaf, Vector3(w, height, 0.08), Vector3(0.0, height * 0.5, 0.0))
	var strap: StandardMaterial3D = _frame if kind == "thatch" else _iron_mat()

	for y in [0.25, height - 0.3]:
		_cyl(hinge, 0.03, 0.08, Vector3(0.0, y, 0.0), strap, 6)                                  # the hinges (twine loops on a thatch hurdle)

	if open:
		hinge.rotation = Vector3(0.0, -PI * 0.5, 0.0)

	return root


# --- Buildables B3 (buildables_plan.md, 10 Nov 2026): furniture tiers, work benches and storage. Free-placed, centred on the footprint, standing on y = 0.
# Seats face -Z (the back of a chair at +Z, as chair()); shelves, cupboards and racks have their back at -Z and open toward +Z.

# A bench of a tier, 2.0 x 0.4 x 0.45 like the wooden bench. "stone": a stone slab on two dressed blocks. "iron" (any other kind): a plank seat bound with iron
# straps on two iron frame ends. The log benches are slab_bench.
static func tier_bench(kind: String = "stone") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	match kind:
		"stone":
			_box(root, Vector3(2.0, 0.12, 0.4), Vector3(0.0, 0.39, 0.0), _flag)
			for x in [-0.7, 0.7]:
				_box(root, Vector3(0.3, 0.33, 0.34), Vector3(x, 0.165, 0.0), _stone)
		_:
			_box(root, Vector3(2.0, 0.06, 0.36), Vector3(0.0, 0.42, 0.0), _planks)
			for x in [-0.8, -0.3, 0.3, 0.8]:
				_box(root, Vector3(0.05, 0.065, 0.37), Vector3(x, 0.42, 0.0), _iron_mat())                 # straps round the seat
			for x in [-0.82, 0.82]:
				for z in [-0.15, 0.15]:
					_box(root, Vector3(0.035, 0.39, 0.035), Vector3(x, 0.195, z), _iron_mat())
				_box(root, Vector3(0.035, 0.035, 0.34), Vector3(x, 0.1, 0.0), _iron_mat())

	_solid(root, Vector3(2.0, 0.45, 0.4), Vector3(0.0, 0.225, 0.0))
	return root


# A table of a tier. "log": 1.4 x 0.7 x 0.8, a hand-hewn top of two split logs on crossed log trestles. "stone": 1.4 x 0.8 x 0.85, a thick plank top on two
# stone pedestals. "iron": 1.4 x 0.7 x 0.8, a plank top in an iron frame on four iron legs with corner brackets.
static func tier_table(kind: String = "log") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var high: float = 0.85 if kind == "stone" else 0.8
	var deep: float = 0.8 if kind == "stone" else 0.7

	match kind:
		"log":
			for z in [-0.175, 0.175]:
				_box(root, Vector3(1.4, 0.1, 0.35), Vector3(0.0, 0.75, z), _log)
				_box(root, Vector3(1.38, 0.02, 0.31), Vector3(0.0, 0.8 - 0.01, z), _planks)
			for x in [-0.5, 0.5]:
				for s in [-1.0, 1.0]:
					_box_rot(root, Vector3(0.08, 0.86, 0.08), Vector3(x, 0.39, 0.0), Vector3(s * 0.55, 0.0, 0.0), _log)   # an X trestle
		"stone":
			_box(root, Vector3(1.4, 0.1, 0.8), Vector3(0.0, 0.8, 0.0), _planks)
			_box(root, Vector3(1.42, 0.03, 0.82), Vector3(0.0, 0.74, 0.0), _frame)
			for x in [-0.48, 0.48]:
				_box(root, Vector3(0.3, 0.12, 0.6), Vector3(x, 0.06, 0.0), _flag)
				_box(root, Vector3(0.22, 0.62, 0.44), Vector3(x, 0.43, 0.0), _stone)
		_:
			_box(root, Vector3(1.36, 0.05, 0.66), Vector3(0.0, 0.775, 0.0), _planks)
			_box(root, Vector3(1.4, 0.06, 0.03), Vector3(0.0, 0.77, 0.335), _iron_mat())
			_box(root, Vector3(1.4, 0.06, 0.03), Vector3(0.0, 0.77, -0.335), _iron_mat())
			_box(root, Vector3(0.03, 0.06, 0.7), Vector3(0.685, 0.77, 0.0), _iron_mat())
			_box(root, Vector3(0.03, 0.06, 0.7), Vector3(-0.685, 0.77, 0.0), _iron_mat())
			for x in [-0.65, 0.65]:
				for z in [-0.3, 0.3]:
					_box(root, Vector3(0.04, 0.74, 0.04), Vector3(x, 0.37, z), _iron_mat())
					_box_rot(root, Vector3(0.025, 0.2, 0.025), Vector3(x - signf(x) * 0.06, 0.68, z), Vector3(0.0, 0.0, signf(x) * 0.8), _iron_mat())   # a bracket

	_solid(root, Vector3(1.4, high, deep), Vector3(0.0, high * 0.5, 0.0))
	return root


# An iron chair, 0.6 x 0.6 x 0.9, facing -Z: an iron frame, a stretched hide seat and a plank back between two iron uprights.
static func iron_chair() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var hide: StandardMaterial3D = _tone_mat(Color(0.42, 0.29, 0.18))

	for x in [-0.24, 0.24]:
		for z in [-0.24, 0.24]:
			_box(root, Vector3(0.035, 0.45, 0.035), Vector3(x, 0.225, z), _iron_mat())
		_box(root, Vector3(0.035, 0.45, 0.035), Vector3(x, 0.675, 0.25), _iron_mat())          # the back uprights
		_box(root, Vector3(0.035, 0.035, 0.5), Vector3(x, 0.15, 0.0), _iron_mat())

	_box(root, Vector3(0.5, 0.03, 0.5), Vector3(0.0, 0.46, 0.0), _iron_mat())
	_box(root, Vector3(0.46, 0.035, 0.46), Vector3(0.0, 0.47, 0.0), hide)
	_box(root, Vector3(0.48, 0.22, 0.03), Vector3(0.0, 0.72, 0.25), _planks)
	_box(root, Vector3(0.52, 0.03, 0.04), Vector3(0.0, 0.88, 0.25), _iron_mat())
	_solid(root, Vector3(0.6, 0.48, 0.6), Vector3(0.0, 0.24, 0.0))
	return root


# A stone work bench, 2.0 x 1.0 x 0.9 (the work bench ladder is Wooden, Log, Stone): a flagstone top on two dressed stone piers, a plank shelf between
# them and a tool board along the back (the tool rack and vice add-ons stand beside it).
static func stone_workbench() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(2.0, 0.1, 1.0), Vector3(0.0, 0.85, 0.0), _flag)

	for x in [-0.75, 0.75]:
		_box(root, Vector3(0.4, 0.8, 0.85), Vector3(x, 0.4, 0.0), _stone)

	_box(root, Vector3(1.1, 0.05, 0.8), Vector3(0.0, 0.3, 0.0), _planks)
	_box(root, Vector3(1.9, 0.2, 0.04), Vector3(0.0, 1.0, -0.47), _planks)       # the tool board

	for k in 6:
		_box(root, Vector3(0.03, 0.03, 0.08), Vector3(-0.75 + 0.3 * float(k), 1.04, -0.42), _frame)   # pegs

	_solid(root, Vector3(2.0, 0.9, 1.0), Vector3(0.0, 0.45, 0.0))
	return root


# The Carpenter's bench (the level-2 workbench, replacing the Log - Workbench; seven-tier ladder 10 Nov 2026), 2.0 x 1.0: a thick top of sawn planks on
# four squared legs joined by stretchers, a wooden leg vise with its screw and handle at the left end, a planing stop and a row of bench-dog holes, a
# plane and a hand saw on the top, and boards stacked on the shelf underneath.
static func carpenters_bench() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(2.0, 0.12, 0.8), Vector3(0.0, 0.84, 0.0), _planks)                    # the top

	for x in [-0.85, 0.85]:
		for z in [-0.3, 0.3]:
			_box(root, Vector3(0.12, 0.78, 0.12), Vector3(x, 0.39, z), _frame)               # the legs
		_box(root, Vector3(0.1, 0.1, 0.6), Vector3(x, 0.2, 0.0), _frame)                    # the end stretchers

	_box(root, Vector3(1.6, 0.04, 0.6), Vector3(0.0, 0.26, 0.0), _planks)                    # the shelf
	_box(root, Vector3(1.4, 0.08, 0.5), Vector3(0.0, 0.32, 0.0), _planks)                    # boards stacked on it
	_box(root, Vector3(0.14, 0.7, 0.08), Vector3(-0.85, 0.5, 0.44), _frame)                  # the leg vise's chop
	_cyl(root, 0.03, 0.1, Vector3(-0.85, 0.7, 0.47), _frame, 6).rotation = Vector3(PI * 0.5, 0.0, 0.0)   # its screw
	_box(root, Vector3(0.3, 0.03, 0.03), Vector3(-0.85, 0.7, 0.5), _frame)                   # its handle
	_box(root, Vector3(0.06, 0.04, 0.06), Vector3(0.9, 0.92, -0.25), _frame)                 # the planing stop

	for k in 5:
		_box(root, Vector3(0.03, 0.005, 0.03), Vector3(-0.5 + 0.3 * float(k), 0.902, 0.3), _pot)   # bench-dog holes

	_box(root, Vector3(0.3, 0.08, 0.08), Vector3(0.2, 0.94, -0.1), _frame)                   # the plane
	_box(root, Vector3(0.06, 0.03, 0.03), Vector3(0.2, 0.995, -0.1), _planks)                # its tote
	_box_rot(root, Vector3(0.5, 0.005, 0.12), Vector3(-0.35, 0.905, -0.15), Vector3(0.0, 0.3, 0.0), _steel)   # the hand saw's blade
	_box_rot(root, Vector3(0.12, 0.03, 0.08), Vector3(-0.08, 0.915, -0.23), Vector3(0.0, 0.3, 0.0), _frame)   # and its handle
	_solid(root, Vector3(2.0, 0.9, 0.8), Vector3(0.0, 0.45, 0.0))
	return root


# A wooden shelf, 1.2 x 0.3 x 1.2, its back at -Z: two side boards, four shelf boards and a back board.
static func shelf() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for x in [-0.58, 0.58]:
		_box(root, Vector3(0.04, 1.2, 0.3), Vector3(x, 0.6, 0.0), _planks)

	for y in [0.04, 0.42, 0.8, 1.18]:
		_box(root, Vector3(1.12, 0.03, 0.28), Vector3(0.0, y, 0.0), _planks)

	_box(root, Vector3(1.12, 1.16, 0.02), Vector3(0.0, 0.6, -0.14), _frame)
	_solid(root, Vector3(1.2, 1.2, 0.3), Vector3(0.0, 0.6, 0.0))
	return root


# The Sales stall (Dave 21 Dec 2026, R-TRADE-SALES-STALL; his picture): 2.0 x 1.0, the front at +Z. Four braced posts hold a plain canvas awning that slopes
# to the front, its front edge tied with rope. A plank back wall carries two shelves on brackets. A deep plank counter stands on a plank front panel with iron corner plates.
static func sales_stall() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var canvas: StandardMaterial3D = _tone_mat(Color(0.74, 0.62, 0.44))
	var rope: StandardMaterial3D = _tone_mat(Color(0.82, 0.72, 0.5))
	var iron: StandardMaterial3D = _iron_mat()
	var run: float = 1.25          # the awning, back (z -0.5, y 2.5) to front (z 0.75, y 2.3)
	var drop: float = 0.2
	var slope: float = atan2(drop, run)
	var length: float = sqrt(run * run + drop * drop)
	var knee: float = atan2(0.32, 0.36)

	_box(root, Vector3(2.0, 0.06, 0.52), Vector3(0.0, 0.95, 0.21), _planks)          # the counter top
	_box(root, Vector3(1.9, 0.86, 0.04), Vector3(0.0, 0.49, 0.47), _planks)          # the front panel
	_box(root, Vector3(2.0, 0.08, 0.06), Vector3(0.0, 0.04, 0.48), _frame)           # the base rail
	_box(root, Vector3(1.86, 2.25, 0.03), Vector3(0.0, 1.225, -0.47), _planks)       # the back wall

	for y in [1.45, 1.78]:
		_box(root, Vector3(1.6, 0.03, 0.16), Vector3(0.0, y, -0.38), _frame)          # a shelf
		for x in [-0.7, 0.7]:
			_box(root, Vector3(0.03, 0.08, 0.12), Vector3(x, y - 0.055, -0.4), _frame)  # its brackets

	for s in [-1.0, 1.0]:
		_box(root, Vector3(0.03, 0.86, 0.5), Vector3(s * 0.94, 0.49, 0.22), _planks)    # a counter side
		_box(root, Vector3(0.1, 2.3, 0.1), Vector3(s * 0.96, 1.15, 0.45), _frame)       # a front post
		_box(root, Vector3(0.1, 2.46, 0.1), Vector3(s * 0.96, 1.23, -0.45), _frame)     # a back post
		_box_rot(root, Vector3(0.48, 0.07, 0.07), Vector3(s * 0.78, 2.06, 0.45), Vector3(0.0, 0.0, -s * knee), _frame)   # a knee brace
		_box(root, Vector3(0.14, 0.14, 0.01), Vector3(s * 0.92, 0.1, 0.495), iron)      # the iron corner plates
		_box(root, Vector3(0.1, 0.1, 0.01), Vector3(s * 0.92, 0.84, 0.495), iron)
		_box(root, Vector3(0.1, 0.1, 0.01), Vector3(s * 0.88, 2.25, -0.45), iron)
		_box_rot(root, Vector3(0.02, 0.14, length), Vector3(s * 1.1, 2.33, 0.125), Vector3(slope, 0.0, 0.0), canvas)   # a side flap

	_box(root, Vector3(2.0, 0.08, 0.08), Vector3(0.0, 2.27, 0.45), _frame)            # the front beam
	_box(root, Vector3(2.0, 0.08, 0.08), Vector3(0.0, 2.42, -0.45), _frame)           # the back beam

	for x in [-0.96, -0.32, 0.32, 0.96]:
		_box_rot(root, Vector3(0.07, 0.07, length), Vector3(x, 2.34, 0.125), Vector3(slope, 0.0, 0.0), _frame)   # a rafter

	_box_rot(root, Vector3(2.2, 0.03, length), Vector3(0.0, 2.4, 0.125), Vector3(slope, 0.0, 0.0), canvas)   # the canvas
	_box(root, Vector3(2.2, 0.16, 0.02), Vector3(0.0, 2.23, 0.76), canvas)            # its front flap

	for k in 7:
		_box(root, Vector3(0.025, 0.22, 0.025), Vector3(-0.9 + 0.3 * float(k), 2.22, 0.775), rope)   # a rope tie

	_solid(root, Vector3(2.0, 0.98, 1.0), Vector3(0.0, 0.49, 0.0))
	return root


# A cupboard, 1.0 x 0.5 x 1.8, its back at -Z: a plank carcass on a plinth under a cornice, two doors on the front with iron hinges and handles.
static func cupboard() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(1.0, 0.1, 0.5), Vector3(0.0, 0.05, 0.0), _frame)
	_box(root, Vector3(0.96, 1.62, 0.46), Vector3(0.0, 0.91, 0.0), _planks)
	_box(root, Vector3(1.0, 0.08, 0.5), Vector3(0.0, 1.76, 0.0), _frame)

	for s in [-1.0, 1.0]:
		_box(root, Vector3(0.45, 1.5, 0.03), Vector3(s * 0.235, 0.91, 0.235), _planks)        # a door
		_box(root, Vector3(0.42, 0.06, 0.035), Vector3(s * 0.235, 0.45, 0.24), _frame)
		_box(root, Vector3(0.42, 0.06, 0.035), Vector3(s * 0.235, 1.37, 0.24), _frame)
		_box(root, Vector3(0.02, 0.12, 0.03), Vector3(s * 0.04, 0.95, 0.26), _iron_mat())     # its handle
		for y in [0.4, 1.42]:
			_box(root, Vector3(0.1, 0.04, 0.02), Vector3(s * 0.43, y, 0.255), _iron_mat())   # its hinges

	_solid(root, Vector3(1.0, 1.8, 0.5), Vector3(0.0, 0.9, 0.0))
	return root


# A barrel, 0.7 m across and 0.9 m high: two tapering halves of staves meeting at a bulge, three iron hoops, a lid and a spout toward +Z.
static func barrel() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_cyl(root, 0.3, 0.45, Vector3(0.0, 0.225, 0.0), _planks, 12, 0.35)
	_cyl(root, 0.35, 0.45, Vector3(0.0, 0.675, 0.0), _planks, 12, 0.3)

	for at in [[0.08, 0.31], [0.45, 0.352], [0.82, 0.31]]:
		_cyl(root, float(at[1]) + 0.005, 0.05, Vector3(0.0, float(at[0]), 0.0), _iron_mat(), 12)

	_cyl(root, 0.28, 0.02, Vector3(0.0, 0.89, 0.0), _frame, 12)
	_cyl(root, 0.03, 0.1, Vector3(0.0, 0.15, 0.33), _frame, 6).rotation = Vector3(PI * 0.5, 0.0, 0.0)   # a pegged spout at the foot (it is also the rain barrel, B6a)
	_solid(root, Vector3(0.6, 0.9, 0.6), Vector3(0.0, 0.45, 0.0))
	return root


# --- Buildables B4 (buildables_plan.md, 10 Nov 2026): lanterns, torch posts and stands, lamp posts, braziers. Each stands up from y = 0; the flames and the light
# of a lit one are building_look.gd lit_fixture's, at the spots this file draws them (LIGHT_SPOTS), in the one flame colour. Glass panes (Dave 20 Dec 2026:
# no horn panes, "use glass"): the Metal window's clear glass.


# A lantern 0.3 m tall with its base at `at`: a frame (wood or iron) round four glass panes, a base plate, a pointed cap with a ring on top, and a candle stub
# (wood) or an oil cup (iron) inside.
static func _lantern(root: Node3D, at: Vector3, iron: bool) -> void:
	var frame: StandardMaterial3D = _iron_mat() if iron else _frame
	_box(root, Vector3(0.18, 0.025, 0.18), at + Vector3(0.0, 0.0125, 0.0), frame)
	_box(root, Vector3(0.15, 0.18, 0.15), at + Vector3(0.0, 0.115, 0.0), _glass_mat())

	for x in [-0.08, 0.08]:
		for z in [-0.08, 0.08]:
			_box(root, Vector3(0.02, 0.2, 0.02), at + Vector3(x, 0.115, z), frame)

	_box(root, Vector3(0.18, 0.02, 0.18), at + Vector3(0.0, 0.215, 0.0), frame)
	_cyl(root, 0.12, 0.06, at + Vector3(0.0, 0.255, 0.0), frame, 4, 0.02).rotation = Vector3(0.0, PI * 0.25, 0.0)   # the cap
	_box(root, Vector3(0.05, 0.04, 0.012), at + Vector3(0.0, 0.3, 0.0), frame)                  # the ring

	if iron:
		_cyl(root, 0.03, 0.03, at + Vector3(0.0, 0.04, 0.0), _iron_mat(), 6)                      # the oil cup
	else:
		_cyl(root, 0.018, 0.06, at + Vector3(0.0, 0.055, 0.0), _tone_mat(Color(0.85, 0.8, 0.65)), 6)   # the candle stub


# A hanging lantern (B4), 0.3 x 0.3 x 0.4: the lantern on a short chain, the chain's ring at the top (0.4 m) for the hook. No collision.
static func hanging_lantern(kind: String = "wood") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var iron: bool = kind == "iron"
	_lantern(root, Vector3.ZERO, iron)

	for k in 3:
		_box(root, Vector3(0.012 if k % 2 == 0 else 0.024, 0.024, 0.024 if k % 2 == 0 else 0.012), Vector3(0.0, 0.33 + 0.025 * float(k), 0.0), _iron_mat() if iron else _frame)   # the chain's links

	return root


# An iron wall lantern (B4), 0.3 x 0.3 x 0.5, the wall at z = 0: an iron backplate, a bracket arm out to +Z and the lantern hanging from its end.
static func wall_lantern() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(0.1, 0.2, 0.02), Vector3(0.0, 0.38, 0.01), _iron_mat())
	_box(root, Vector3(0.025, 0.025, 0.2), Vector3(0.0, 0.46, 0.11), _iron_mat())
	_rod(root, Vector3(0.0, 0.3, 0.02), Vector3(0.0, 0.45, 0.17), 0.015, _iron_mat())      # the brace under the arm
	_lantern(root, Vector3(0.0, 0.13, 0.17), true)
	return root


# A torch post, stand or pillar (B4). "wood": a 2.2 m pole, a pitch-soaked head bound on top. "stone": an eight-sided stone pillar with an iron bowl at 1.6 m and
# a hood on three rods over it, 2.0 m in all (rain-shielded). "iron": a 1.8 m iron stand on three splayed feet with a cup holding the torch head.
static func torch_post(kind: String = "wood") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var pitch: StandardMaterial3D = _tone_mat(Color(0.18, 0.13, 0.09))

	match kind:
		"wood":
			_cyl(root, 0.06, 2.0, Vector3(0.0, 1.0, 0.0), _log, 7, 0.045)
			_cyl(root, 0.075, 0.2, Vector3(0.0, 2.08, 0.0), pitch, 8, 0.085)
			for y in [1.98, 2.13]:
				_cyl(root, 0.08, 0.015, Vector3(0.0, y, 0.0), _tone_mat(Color(0.5, 0.4, 0.25)), 8)   # the bindings
			_solid(root, Vector3(0.12, 2.2, 0.12), Vector3(0.0, 1.1, 0.0))
		"stone":
			_cyl(root, 0.25, 0.2, Vector3(0.0, 0.1, 0.0), _flag, 8)
			_cyl(root, 0.17, 1.25, Vector3(0.0, 0.825, 0.0), _stone, 8)
			_cyl(root, 0.22, 0.1, Vector3(0.0, 1.5, 0.0), _flag, 8)
			_cyl(root, 0.2, 0.12, Vector3(0.0, 1.61, 0.0), _iron_mat(), 10, 0.24)              # the bowl
			_cyl(root, 0.18, 0.02, Vector3(0.0, 1.65, 0.0), _pot, 10)                          # its pitch and tallow
			for k in 3:
				var a: float = TAU * float(k) / 3.0
				_rod(root, Vector3(cos(a) * 0.2, 1.65, sin(a) * 0.2), Vector3(cos(a) * 0.12, 1.92, sin(a) * 0.12), 0.012, _iron_mat())
			_cyl(root, 0.24, 0.06, Vector3(0.0, 1.95, 0.0), _iron_mat(), 10, 0.04)                   # the hood
			_solid(root, Vector3(0.4, 2.0, 0.4), Vector3(0.0, 1.0, 0.0))
		_:
			for k in 3:
				var a: float = TAU * float(k) / 3.0 + 0.5
				_rod(root, Vector3(cos(a) * 0.14, 0.0, sin(a) * 0.14), Vector3(0.0, 0.35, 0.0), 0.02, _iron_mat())   # the feet
			_cyl(root, 0.018, 1.3, Vector3(0.0, 0.95, 0.0), _iron_mat(), 8)
			_cyl(root, 0.05, 0.1, Vector3(0.0, 1.62, 0.0), _iron_mat(), 8, 0.065)              # the cup
			_cyl(root, 0.06, 0.12, Vector3(0.0, 1.72, 0.0), pitch, 8, 0.07)
			_solid(root, Vector3(0.12, 1.8, 0.12), Vector3(0.0, 0.9, 0.0))

	return root


# A lamp post (B4), a lantern hung from an arm at the top, out toward +Z. "wood": a squared post 3.0 m with a hook arm and a wooden lantern. "iron": a
# 3.4 m iron post on a stepped base, a scrolled arm and an iron lantern. "stone": an eight-sided stone post 3.0 m with a cap, an iron arm and an iron lantern.
static func lamp_post(kind: String = "wood") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var high: float = 3.4 if kind == "iron" else 3.0

	match kind:
		"wood":
			_box(root, Vector3(0.12, 3.0, 0.12), Vector3(0.0, 1.5, 0.0), _frame)
			_box(root, Vector3(0.06, 0.06, 0.4), Vector3(0.0, 2.85, 0.17), _frame)
			_rod(root, Vector3(0.0, 2.55, 0.05), Vector3(0.0, 2.82, 0.3), 0.04, _frame)
		"iron":
			_cyl(root, 0.14, 0.12, Vector3(0.0, 0.06, 0.0), _iron_mat(), 8)
			_cyl(root, 0.08, 0.2, Vector3(0.0, 0.22, 0.0), _iron_mat(), 8, 0.05)
			_cyl(root, 0.035, 3.08, Vector3(0.0, 1.86, 0.0), _iron_mat(), 8)
			_cyl(root, 0.05, 0.04, Vector3(0.0, 3.38, 0.0), _iron_mat(), 8)
			_box(root, Vector3(0.025, 0.025, 0.4), Vector3(0.0, 3.25, 0.18), _iron_mat())
			_rod(root, Vector3(0.0, 3.0, 0.03), Vector3(0.0, 3.24, 0.3), 0.02, _iron_mat())   # the brace under the arm
		_:
			_cyl(root, 0.25, 0.2, Vector3(0.0, 0.1, 0.0), _flag, 8)
			_cyl(root, 0.17, 2.6, Vector3(0.0, 1.5, 0.0), _stone, 8)
			_cyl(root, 0.22, 0.2, Vector3(0.0, 2.9, 0.0), _flag, 8)
			_box(root, Vector3(0.025, 0.025, 0.35), Vector3(0.0, 2.75, 0.33), _iron_mat())

	var hook_z: float = 0.35 if kind != "stone" else 0.44
	var top: float = 2.85 if kind == "wood" else (3.25 if kind == "iron" else 2.75)
	_lantern(root, Vector3(0.0, top - 0.42, hook_z), kind != "wood")
	_box(root, Vector3(0.01, 0.1, 0.01), Vector3(0.0, top - 0.07, hook_z), _iron_mat())         # the hook
	var post: float = 0.17 if kind == "stone" else 0.06
	_solid(root, Vector3(post * 2.0, high, post * 2.0), Vector3(0.0, high * 0.5, 0.0))
	return root


# A brazier (B4). "stone": 0.8 x 0.8 x 0.7, a wide eight-sided stone bowl on a short stone foot, sooty inside. "iron": 0.7 x 0.7 x 0.8, an iron basket bowl on
# three legs. The fire in it is lit_fixture's flames.
static func brazier(kind: String = "stone") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	if kind == "stone":
		_cyl(root, 0.24, 0.3, Vector3(0.0, 0.15, 0.0), _stone, 8)
		_cyl(root, 0.26, 0.4, Vector3(0.0, 0.5, 0.0), _stone, 8, 0.4)
		_cyl(root, 0.35, 0.02, Vector3(0.0, 0.69, 0.0), _pot, 8)
		_solid(root, Vector3(0.6, 0.7, 0.6), Vector3(0.0, 0.35, 0.0))
	else:
		for k in 3:
			var a: float = TAU * float(k) / 3.0
			_rod(root, Vector3(cos(a) * 0.3, 0.0, sin(a) * 0.3), Vector3(cos(a) * 0.18, 0.55, sin(a) * 0.18), 0.03, _iron_mat())
		_cyl(root, 0.2, 0.25, Vector3(0.0, 0.67, 0.0), _iron_mat(), 10, 0.33)
		_torus_at(root, 0.33, 0.015, Vector3(0.0, 0.795, 0.0), _iron_mat())
		_cyl(root, 0.3, 0.02, Vector3(0.0, 0.77, 0.0), _pot, 10)
		_solid(root, Vector3(0.5, 0.8, 0.5), Vector3(0.0, 0.4, 0.0))

	return root


# Where lit_fixture draws the flames of each lit B4 light ([centre, scale] per flame card) and its light (light_at); the range comes from structures.json light_m.
const LIGHT_SPOTS := {
	"wooden_hanging_lantern": {"spots": [[Vector3(0.0, 0.12, 0.0), Vector3(0.25, 0.25, 0.25)]], "light_at": Vector3(0.0, 0.15, 0.0)},
	"iron_hanging_lantern": {"spots": [[Vector3(0.0, 0.1, 0.0), Vector3(0.3, 0.3, 0.3)]], "light_at": Vector3(0.0, 0.15, 0.0)},
	"iron_wall_lantern": {"spots": [[Vector3(0.0, 0.23, 0.17), Vector3(0.3, 0.3, 0.3)]], "light_at": Vector3(0.0, 0.28, 0.17)},
	"wooden_torch_post": {"spots": [[Vector3(0.0, 2.3, 0.0), Vector3(0.9, 0.72, 0.9)], [Vector3(0.05, 2.28, 0.02), Vector3(0.5, 0.45, 0.5)]], "light_at": Vector3(0.0, 2.45, 0.0)},
	"stone_torch_pillar": {"spots": [[Vector3(0.0, 1.78, 0.0), Vector3(1.0, 0.8, 1.0)], [Vector3(0.06, 1.75, 0.03), Vector3(0.6, 0.5, 0.6)]], "light_at": Vector3(0.0, 1.85, 0.0)},
	"iron_torch_stand": {"spots": [[Vector3(0.0, 1.9, 0.0), Vector3(0.9, 0.72, 0.9)], [Vector3(0.05, 1.88, 0.02), Vector3(0.5, 0.45, 0.5)]], "light_at": Vector3(0.0, 2.0, 0.0)},
	"wooden_lamp_post": {"spots": [[Vector3(0.0, 2.55, 0.35), Vector3(0.25, 0.25, 0.25)]], "light_at": Vector3(0.0, 2.58, 0.35)},
	"iron_lamp_post": {"spots": [[Vector3(0.0, 2.93, 0.35), Vector3(0.3, 0.3, 0.3)]], "light_at": Vector3(0.0, 2.98, 0.35)},
	"stone_lamp_post": {"spots": [[Vector3(0.0, 2.43, 0.44), Vector3(0.3, 0.3, 0.3)]], "light_at": Vector3(0.0, 2.48, 0.44)},
	"stone_brazier": {"spots": [[Vector3(0.0, 0.85, 0.0), Vector3(1.2, 0.9, 1.2)], [Vector3(0.12, 0.82, 0.06), Vector3(0.8, 0.6, 0.8)]], "light_at": Vector3(0.0, 1.0, 0.0)},
	"iron_brazier": {"spots": [[Vector3(0.0, 0.95, 0.0), Vector3(1.1, 0.85, 1.1)], [Vector3(0.1, 0.92, 0.05), Vector3(0.7, 0.55, 0.7)]], "light_at": Vector3(0.0, 1.1, 0.0)},
}


# --- Buildables B5 (buildables_plan.md, 10 Nov 2026): garden plots, planters, trellis, compost bin, scarecrow, cold frame. Plots fill one 2 m grid cell with
# a framed bed of tilled soil (the crops are the farming code's, on the soil); everything stands up from y = 0.
static var _soil: StandardMaterial3D


static func _soil_mat() -> StandardMaterial3D:
	if _soil == null:
		_soil = _blocks_material(Color(0.24, 0.17, 0.11), 1, 131, 0.4)    # dark tilled earth, mottled

	return _soil


# A gardening plot `side` m square (Dave 14 Nov 2026: no tiers, Small 1 m, Medium 2 m, Large 3 m, planks and nails): soil heaped inside a plank raised
# bed 0.4 m tall, with corner posts.
static func garden_plot(side: float = 2.0) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var high: float = 0.4
	var thick: float = 0.06
	var half: float = side * 0.5
	_box(root, Vector3(side - 2.0 * thick, high - 0.06, side - 2.0 * thick), Vector3(0.0, (high - 0.06) * 0.5, 0.0), _soil_mat())
	var furrows: int = maxi(int(round(side * 3.5)), 3)

	for k in furrows:   # furrows in the soil, 0.24 m apart over the inside
		_box(root, Vector3(side - 0.2 - 2.0 * thick, 0.03, 0.08), Vector3(0.0, high - 0.06, -(float(furrows - 1) * 0.12) + 0.24 * float(k)), _soil_mat())

	for s in [-1.0, 1.0]:
		_box(root, Vector3(side, high, thick), Vector3(0.0, high * 0.5, s * (half - thick * 0.5)), _planks)
		_box(root, Vector3(thick, high, side - 2.0 * thick), Vector3(s * (half - thick * 0.5), high * 0.5, 0.0), _planks)
		_box(root, Vector3(side, 0.015, thick + 0.004), Vector3(0.0, high * 0.5, s * (half - thick * 0.5)), _frame)   # the seam between two boards
		_box(root, Vector3(thick + 0.004, 0.015, side - 2.0 * thick), Vector3(s * (half - thick * 0.5), high * 0.5, 0.0), _frame)

	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			_box(root, Vector3(0.08, high + 0.04, 0.08), Vector3(x * (half - 0.04), (high + 0.04) * 0.5, z * (half - 0.04)), _frame)

	_solid(root, Vector3(side, high, side), Vector3(0.0, high * 0.5, 0.0))
	return root


# A planter. "wood": a window box 0.8 x 0.3 x 0.3, plank sides on two little feet, soil inside. "stone": a big eight-sided stone pot 0.8 m across, 0.6 m high.
static func planter(kind: String = "wood") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	if kind == "wood":
		_box(root, Vector3(0.8, 0.26, 0.3), Vector3(0.0, 0.17, 0.0), _planks)
		_box(root, Vector3(0.74, 0.02, 0.24), Vector3(0.0, 0.29, 0.0), _soil_mat())
		_box(root, Vector3(0.82, 0.03, 0.32), Vector3(0.0, 0.285, 0.0), _frame)
		for x in [-0.34, 0.34]:
			_box(root, Vector3(0.06, 0.04, 0.28), Vector3(x, 0.02, 0.0), _frame)
		_solid(root, Vector3(0.8, 0.3, 0.3), Vector3(0.0, 0.15, 0.0))
	else:
		_cyl(root, 0.28, 0.1, Vector3(0.0, 0.05, 0.0), _flag, 8)
		_cyl(root, 0.3, 0.46, Vector3(0.0, 0.33, 0.0), _stone, 8, 0.4)
		_cyl(root, 0.4, 0.04, Vector3(0.0, 0.58, 0.0), _flag, 8)
		_cyl(root, 0.35, 0.02, Vector3(0.0, 0.59, 0.0), _soil_mat(), 8)
		_solid(root, Vector3(0.6, 0.6, 0.6), Vector3(0.0, 0.3, 0.0))

	return root


# A trellis, 1.6 x 0.1 x 2.0: two stakes and a lattice of sticks lashed where they cross, for climbing crops. Not solid (you reach through it).
static func trellis() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for x in [-0.78, 0.78]:
		_cyl(root, 0.03, 2.0, Vector3(x, 1.0, 0.0), _log, 6)

	for k in 5:
		_box(root, Vector3(1.56, 0.025, 0.025), Vector3(0.0, 0.3 + 0.4 * float(k), 0.0), _log)

	for k in 4:
		var x: float = -0.48 + 0.32 * float(k)
		_box(root, Vector3(0.025, 1.85, 0.025), Vector3(x, 1.02, 0.025), _log)

		for j in [0, 4]:
			_box(root, Vector3(0.035, 0.035, 0.06), Vector3(x, 0.3 + 0.4 * float(j), 0.012), _frame)   # lashing where an upright meets the top and bottom rods

	return root


# A compost bin, 1.0 x 1.0 x 0.8: four corner posts, slatted plank sides with gaps for air, a dark heap of compost inside, open on top.
static func compost_bin() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for x in [-0.46, 0.46]:
		for z in [-0.46, 0.46]:
			_box(root, Vector3(0.08, 0.8, 0.08), Vector3(x, 0.4, z), _frame)

	for k in 3:
		var y: float = 0.12 + 0.26 * float(k)
		for s in [-1.0, 1.0]:
			_box(root, Vector3(0.92, 0.16, 0.025), Vector3(0.0, y, s * 0.47), _planks)
			_box(root, Vector3(0.025, 0.16, 0.92), Vector3(s * 0.47, y, 0.0), _planks)

	_dome(root, 0.44, Vector3(0.0, 0.3, 0.0), Vector3(1.0, 0.6, 1.0), _tone_mat(Color(0.16, 0.12, 0.08)), 8, 3)
	_box(root, Vector3(0.88, 0.3, 0.88), Vector3(0.0, 0.15, 0.0), _tone_mat(Color(0.16, 0.12, 0.08)))
	_solid(root, Vector3(1.0, 0.8, 1.0), Vector3(0.0, 0.4, 0.0))
	return root


# A scarecrow, 0.6 x 0.6 x 2.0: a stake and a cross arm, a straw-stuffed sack body tied at the waist, straw tufts at the cuffs, a sack head and a brimmed straw hat.
static func scarecrow() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var sack: StandardMaterial3D = _tone_mat(Color(0.55, 0.45, 0.3))
	_cyl(root, 0.035, 1.8, Vector3(0.0, 0.9, 0.0), _log, 6)
	_box(root, Vector3(1.0, 0.05, 0.05), Vector3(0.0, 1.45, 0.0), _log)
	_box(root, Vector3(0.36, 0.5, 0.2), Vector3(0.0, 1.2, 0.0), sack)
	_box(root, Vector3(0.38, 0.04, 0.22), Vector3(0.0, 1.0, 0.0), _frame)                   # the tied waist
	_box(root, Vector3(0.9, 0.12, 0.14), Vector3(0.0, 1.43, 0.0), sack)                     # the sleeves

	for s in [-1.0, 1.0]:
		_box_rot(root, Vector3(0.1, 0.16, 0.1), Vector3(s * 0.48, 1.38, 0.0), Vector3(0.0, 0.0, s * 0.4), _thatch)   # straw at the cuffs

	_box(root, Vector3(0.2, 0.18, 0.1), Vector3(0.0, 0.88, 0.0), _thatch)                   # straw out of the hem
	_dome(root, 0.13, Vector3(0.0, 1.68, 0.0), Vector3(1.0, 1.2, 1.0), sack, 8, 3)
	_cyl(root, 0.26, 0.03, Vector3(0.0, 1.84, 0.0), _thatch, 10)                            # the hat's brim
	_cyl(root, 0.12, 0.14, Vector3(0.0, 1.92, 0.0), _thatch, 8, 0.09)
	_solid(root, Vector3(0.1, 2.0, 0.1), Vector3(0.0, 1.0, 0.0))
	return root


# A cold frame, 1.0 x 1.0 x 0.5: a plank box higher at the back (-Z, 0.5 m) than the front (0.3 m) under a lid of four glass panes in a timber frame, sloping
# to the front; soil inside.
static func cold_frame() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(0.92, 0.12, 0.92), Vector3(0.0, 0.06, 0.0), _soil_mat())
	_box(root, Vector3(1.0, 0.3, 0.04), Vector3(0.0, 0.15, 0.48), _planks)
	_box(root, Vector3(1.0, 0.46, 0.04), Vector3(0.0, 0.23, -0.48), _planks)

	for x in [-0.48, 0.48]:
		_box(root, Vector3(0.04, 0.38, 0.92), Vector3(x, 0.19, 0.0), _planks)

	var tilt: float = atan2(0.16, 1.0)
	var lid: Node3D = Node3D.new()
	lid.position = Vector3(0.0, 0.4, 0.0)
	lid.rotation = Vector3(-tilt, 0.0, 0.0)   # higher at the back (-Z)
	root.add_child(lid)
	_box(lid, Vector3(1.0, 0.03, 1.0), Vector3.ZERO, _glass_mat())

	for x in [-0.49, 0.0, 0.49]:
		_box(lid, Vector3(0.04, 0.05, 1.01), Vector3(x, 0.0, 0.0), _frame)

	for z in [-0.49, 0.0, 0.49]:
		_box(lid, Vector3(1.01, 0.05, 0.04), Vector3(0.0, 0.0, z), _frame)

	_solid(root, Vector3(1.0, 0.45, 1.0), Vector3(0.0, 0.225, 0.0))
	return root


# --- Buildables B6 (buildables_plan.md, 10 Nov 2026; flow rules Sonny's): the well, pumps, troughs, channels, sluice, pipes, tap and cisterns (the rain
# barrel is the B3 barrel).
# Conduits fill one 2 m cell: a straight piece runs along X with its ports at x = -1 and +1; a corner's ports are at -X (x = -1, z = 0) and +Z (x = 0, z = +1);
# a tee's at -X, +X and +Z (the branch). Pump spouts face +Z. The water in them is the water code's; the looks draw the empty vessel and still water only in
# the well shaft and the cisterns, which are never seen empty.
static func _still_water() -> StandardMaterial3D:
	return _tone_mat(Color(0.12, 0.2, 0.24))


# A stone well, 1.6 m across, 1.1 m high: a round fitted-stone curb 0.8 m high with a flat coping, dark water down the shaft, two posts carrying a windlass
# roller with a crank, rope and a bucket hanging over the shaft. The deep-well pump stands on its coping.
static func stone_well() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_cyl(root, 0.78, 0.8, Vector3(0.0, 0.4, 0.0), _stone, 12)
	_cyl(root, 0.8, 0.08, Vector3(0.0, 0.84, 0.0), _flag, 12)
	_cyl(root, 0.52, 0.02, Vector3(0.0, 0.875, 0.0), _tone_mat(Color(0.05, 0.05, 0.05)), 12)   # the shaft's mouth
	_cyl(root, 0.5, 0.02, Vector3(0.0, 0.3, 0.0), _still_water(), 12)

	for x in [-0.66, 0.66]:
		_box(root, Vector3(0.08, 0.3, 0.08), Vector3(x, 0.98, 0.0), _frame)

	_cyl(root, 0.05, 1.36, Vector3(0.0, 1.05, 0.0), _log, 8).rotation = Vector3(0.0, 0.0, PI * 0.5)   # the roller
	_box(root, Vector3(0.03, 0.03, 0.18), Vector3(0.72, 1.05, 0.09), _iron_mat())                     # the crank
	_box(root, Vector3(0.03, 0.12, 0.03), Vector3(0.72, 1.0, 0.18), _iron_mat())
	_box(root, Vector3(0.01, 0.3, 0.01), Vector3(0.0, 0.88, 0.05), _frame)                          # rope
	_cyl(root, 0.08, 0.12, Vector3(0.0, 0.66, 0.05), _planks, 10, 0.09)                              # the bucket
	_solid(root, Vector3(1.6, 0.88, 1.6), Vector3(0.0, 0.44, 0.0))
	return root


# Primitive - Well (plumbing PR 1), 1.6 m square, 1.1 m high: a curb of four courses of logs laid crib-fashion round the shaft (ends crossing at the
# corners), dark water down it, two forked log posts carrying a log windlass with a crank, rope and a clay pot over the shaft.
static func primitive_well() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for course in 4:
		var y: float = 0.09 + 0.17 * float(course)
		var along_x: bool = course % 2 == 0

		for s in [-0.66, 0.66]:
			var log_mesh: MeshInstance3D = _cyl(root, 0.09, 1.6, Vector3(0.0, y, s) if along_x else Vector3(s, y, 0.0), _log, 6)
			log_mesh.rotation = Vector3(0.0, 0.0, PI * 0.5) if along_x else Vector3(PI * 0.5, 0.0, 0.0)

	_box(root, Vector3(1.12, 0.02, 1.12), Vector3(0.0, 0.7, 0.0), _tone_mat(Color(0.05, 0.05, 0.05)))   # the shaft's mouth
	_box(root, Vector3(1.1, 0.02, 1.1), Vector3(0.0, 0.25, 0.0), _still_water())

	for x in [-0.66, 0.66]:
		_cyl(root, 0.06, 0.5, Vector3(x, 0.98, 0.0), _log, 6)
		_box(root, Vector3(0.04, 0.1, 0.16), Vector3(x, 1.24, 0.0), _frame)                            # the fork

	_cyl(root, 0.05, 1.36, Vector3(0.0, 1.2, 0.0), _log, 8).rotation = Vector3(0.0, 0.0, PI * 0.5)   # the roller
	_box(root, Vector3(0.03, 0.03, 0.18), Vector3(0.74, 1.2, 0.09), _frame)                           # the crank, a pegged stick
	_box(root, Vector3(0.03, 0.12, 0.03), Vector3(0.74, 1.15, 0.18), _frame)
	_box(root, Vector3(0.01, 0.4, 0.01), Vector3(0.0, 0.98, 0.05), _frame)                            # rope
	_cyl(root, 0.08, 0.14, Vector3(0.0, 0.72, 0.05), _clay, 10, 0.06)                                 # the clay pot it hauls with
	_solid(root, Vector3(1.6, 0.76, 1.6), Vector3(0.0, 0.38, 0.0))
	return root


# Advanced - Well (plumbing PR 1), 3.2 m across, 3.3 m high: a wide round curb of fitted stone 0.9 m high with a flagstone coping, dark water down the
# shaft, four squared posts at the corners carrying a plank frame and a four-sided pyramid roof of shingles with a finial, a long windlass roller between
# two of the posts with a crank, rope and a bucket over the shaft.
static func advanced_well() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_cyl(root, 1.5, 0.9, Vector3(0.0, 0.45, 0.0), _stone, 16)
	_cyl(root, 1.56, 0.1, Vector3(0.0, 0.95, 0.0), _flag, 16)
	_cyl(root, 1.1, 0.02, Vector3(0.0, 1.005, 0.0), _tone_mat(Color(0.05, 0.05, 0.05)), 12)   # the shaft's mouth (12 sides: inside the 16-sided wall it reads round, and keeps the look under its 700 cap)
	_cyl(root, 1.08, 0.02, Vector3(0.0, 0.35, 0.0), _still_water(), 12)

	for x in [-1.3, 1.3]:
		for z in [-1.3, 1.3]:
			_box(root, Vector3(0.14, 2.3, 0.14), Vector3(x, 2.05, z), _frame)                      # a corner post, standing on the coping's edge

	for s in [-1.3, 1.3]:
		_box(root, Vector3(2.76, 0.12, 0.12), Vector3(0.0, 3.2, s), _frame)                         # the plate beams under the eaves
		_box(root, Vector3(0.12, 0.12, 2.76), Vector3(s, 3.2, 0.0), _frame)

	var pitch: float = 0.62
	for side in 4:
		var face: Node3D = Node3D.new()
		face.rotation = Vector3(0.0, PI * 0.5 * float(side), 0.0)
		root.add_child(face)
		_box_rot(face, Vector3(3.3, 0.05, 1.95), Vector3(0.0, 3.82, 0.82), Vector3(pitch, 0.0, 0.0), _roof)   # one face of the pyramid, its eave over the post line

	_cyl(root, 0.08, 0.3, Vector3(0.0, 4.48, 0.0), _frame, 6, 0.02)                                 # the finial
	_cyl(root, 0.07, 2.5, Vector3(0.0, 2.2, -1.3), _log, 8).rotation = Vector3(0.0, 0.0, PI * 0.5)  # the roller, between the two back posts
	_box(root, Vector3(0.04, 0.04, 0.24), Vector3(1.42, 2.2, -1.18), _iron_mat())                   # the crank
	_box(root, Vector3(0.04, 0.16, 0.04), Vector3(1.42, 2.13, -1.06), _iron_mat())
	_box(root, Vector3(0.015, 1.1, 0.015), Vector3(0.0, 1.65, -1.25), _frame)                       # rope
	_cyl(root, 0.11, 0.16, Vector3(0.0, 1.05, -1.0), _planks, 10, 0.12)                             # the bucket on the coping

	_solid(root, Vector3(3.2, 1.0, 3.2), Vector3(0.0, 0.5, 0.0))
	return root


# A hand pump, 0.5 x 0.5 x 1.1, its spout to +Z and its handle back over -Z. "wood": the old lever pump, a squared bored log on a plank base, a spout pegged
# into its side, a long handle on a forked pivot. "iron": the cast-iron pitcher pump, a round body on a stone plinth, a lipped spout and a curved handle.
static func hand_pump(kind: String = "wood") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	if kind == "wood":
		_box(root, Vector3(0.5, 0.08, 0.5), Vector3(0.0, 0.04, 0.0), _planks)
		_box(root, Vector3(0.22, 0.86, 0.22), Vector3(0.0, 0.51, 0.0), _log)
		_box(root, Vector3(0.24, 0.04, 0.24), Vector3(0.0, 0.96, 0.0), _frame)
		_cyl(root, 0.04, 0.24, Vector3(0.0, 0.7, 0.15), _log, 6).rotation = Vector3(PI * 0.5 - 0.2, 0.0, 0.0)   # the spout
		for x in [-0.05, 0.05]:
			_box(root, Vector3(0.025, 0.12, 0.05), Vector3(x, 1.02, -0.06), _frame)                    # the pivot's fork
		_box_rot(root, Vector3(0.04, 0.04, 0.36), Vector3(0.0, 1.07, -0.08), Vector3(-0.25, 0.0, 0.0), _frame)   # the handle
		_box(root, Vector3(0.03, 0.12, 0.03), Vector3(0.0, 0.97, 0.06), _frame)                       # the plunger rod
	else:
		_box(root, Vector3(0.44, 0.2, 0.44), Vector3(0.0, 0.1, 0.0), _flag)
		_cyl(root, 0.07, 0.5, Vector3(0.0, 0.45, 0.0), _iron_mat(), 10)
		_cyl(root, 0.1, 0.24, Vector3(0.0, 0.82, 0.0), _iron_mat(), 10, 0.09)                           # the cylinder
		_cyl(root, 0.105, 0.03, Vector3(0.0, 0.95, 0.0), _iron_mat(), 10)
		_cyl(root, 0.035, 0.2, Vector3(0.0, 0.76, 0.14), _iron_mat(), 6, 0.045).rotation = Vector3(PI * 0.5 + 0.25, 0.0, 0.0)   # the spout
		_box(root, Vector3(0.025, 0.1, 0.025), Vector3(0.0, 1.0, -0.06), _iron_mat())
		_box_rot(root, Vector3(0.03, 0.03, 0.3), Vector3(0.0, 1.04, -0.12), Vector3(-0.35, 0.0, 0.0), _iron_mat())   # the curved handle
		_cyl(root, 0.02, 0.06, Vector3(0.0, 0.99, -0.25), _iron_mat(), 6)

	_solid(root, Vector3(0.3, 1.0, 0.3), Vector3(0.0, 0.5, 0.0))
	return root


# The Handcart (Mission 001 phase 10, master s3.11), 1.2 x 2.0, pulled from +Z (server_carts: the puller stands hitch_m ahead on local +Z): a plank
# box bed on an axle with two board wheels, two shafts reaching forward to a hand bar, and two short legs under the front so it stands level.
# About 264 triangles, under the look table's 300 cap: 12-sided wheels, everything else boxes.
static func handcart() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(0.9, 0.06, 1.3), Vector3(0.0, 0.45, -0.1), _planks)                # the bed's floor (crates ride at 0.55)

	for x in [-0.43, 0.43]:
		_box(root, Vector3(0.04, 0.26, 1.3), Vector3(x, 0.58, -0.1), _planks)              # the side boards

	for z in [-0.73, 0.53]:
		_box(root, Vector3(0.9, 0.26, 0.04), Vector3(0.0, 0.58, z), _planks)               # the end boards

	_box(root, Vector3(1.12, 0.06, 0.06), Vector3(0.0, 0.4, -0.2), _iron_mat())            # the axle

	for x in [-0.52, 0.52]:
		_cyl(root, 0.4, 0.07, Vector3(x, 0.4, -0.2), _frame, 12).rotation = Vector3(0.0, 0.0, PI * 0.5)   # a board wheel

	for x in [-0.36, 0.36]:
		_box(root, Vector3(0.06, 0.06, 1.75), Vector3(x, 0.4, 0.1), _frame)                 # the shafts, under the bed and out in front
		_box(root, Vector3(0.06, 0.4, 0.06), Vector3(x, 0.2, 0.5), _frame)                  # a leg under the front

	_box(root, Vector3(0.78, 0.05, 0.05), Vector3(0.0, 0.4, 0.96), _frame)                 # the hand bar
	_solid(root, Vector3(1.16, 0.8, 1.3), Vector3(0.0, 0.4, -0.1))
	return root


# The Small sleigh (look id small_log_sled; Dave 4 Dec 2026, R-HAUL-SLEIGHS: "a Toboggan with a wooden box on top"), 0.8 x 2.0, pulled from +Z:
# a flat toboggan board curled up at the front, two rails along its sides, and an open plank box on it for small goods. 11 boxes, 132 triangles.
# PLACEHOLDER until the Meshy model (data/look/model_files.json small_log_sled) is in the project.
static func small_log_sled() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(0.66, 0.04, 1.6), Vector3(0.0, 0.02, -0.15), _planks)                 # the toboggan board
	_box_rot(root, Vector3(0.66, 0.04, 0.3), Vector3(0.0, 0.095, 0.76), Vector3(-0.5, 0.0, 0.0), _planks)    # its curl, rising at the front
	_box_rot(root, Vector3(0.66, 0.04, 0.2), Vector3(0.0, 0.27, 0.9), Vector3(-1.3, 0.0, 0.0), _planks)     # the curl's top, turned back over
	_box(root, Vector3(0.7, 0.05, 0.05), Vector3(0.0, 0.34, 0.93), _frame)                    # the bar across the curl, where the rope ties

	for x in [-0.34, 0.34]:
		_box(root, Vector3(0.04, 0.05, 1.6), Vector3(x, 0.05, -0.15), _frame)               # a rail along the board's side

	_box(root, Vector3(0.6, 0.03, 1.3), Vector3(0.0, 0.065, -0.2), _planks)                  # the box's floor

	for x in [-0.29, 0.29]:
		_box(root, Vector3(0.03, 0.4, 1.3), Vector3(x, 0.28, -0.2), _planks)                # a side board of the box

	for z in [-0.84, 0.44]:
		_box(root, Vector3(0.61, 0.4, 0.03), Vector3(0.0, 0.28, z), _planks)                # an end board of the box

	_solid(root, Vector3(0.76, 0.48, 1.9), Vector3(0.0, 0.24, -0.05))
	return root


# The Log sleigh (Dave 4 Dec 2026, R-HAUL-SLEIGHS: "much bigger with larger runners/metal skies underneath and with wooden framing around it like a
# backwards dogsled. It should only hold 4 logs"), 1.4 x 3.6, pulled from +Z: two long iron-shod runners turned up at the front, three bunks across
# them on four posts, a side rail each side, and a dogsled's tall bow at the front where the puller walks. Its "Load" node holds Load1 to Load7, a 3 m
# log each (4 on the bunks, 3 nested on top; QA #127 10 Dec 2026: 7 logs), shown one by one as it is loaded (show_load). 13 boxes, 156 triangles.
# The Load spots are empty here: the game draws the loose log's own round mesh in each (inventory_view _dress_load_logs; Dave 14 Dec 2026: "4 round
# logs ... no mater what type they are"). PLACEHOLDER frame until its Meshy model is here.
static func log_sleigh() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var tip: float = 0.6

	for x in [-0.6, 0.6]:
		_box(root, Vector3(0.12, 0.08, 3.1), Vector3(x, 0.04, -0.2), _steel)                # an iron-shod runner, a metal ski
		_box_rot(root, Vector3(0.12, 0.08, 0.4), Vector3(x, 0.04 + 0.2 * sin(tip), 1.35 + 0.2 * cos(tip)), Vector3(-tip, 0.0, 0.0), _steel)   # its turned-up tip

		_box(root, Vector3(0.07, 0.52, 0.07), Vector3(x, 0.34, -1.3), _frame)                # a post from the runner up to the rail (the bow upright holds the front)

		_box(root, Vector3(0.06, 0.06, 2.4), Vector3(x, 0.63, -0.25), _frame)               # the side rail
		_box_rot(root, Vector3(0.07, 0.95, 0.07), Vector3(x, 0.55, 1.2), Vector3(0.25, 0.0, 0.0), _frame)   # the front bow's upright, leaning out

	for z in [-1.3, 0.8]:
		_box(root, Vector3(1.26, 0.08, 0.1), Vector3(0.0, 0.23, z), _frame)                 # a bunk the logs lie on, its top at 0.27 m as on the model

	_box(root, Vector3(1.3, 0.07, 0.07), Vector3(0.0, 1.0, 1.32), _frame)                   # the bow's bar across the top
	var logs: Node3D = Node3D.new()
	logs.name = "Load"
	root.add_child(logs)
	var i: int = 0

	for at in [Vector2(-0.15, 0.42), Vector2(0.15, 0.42), Vector2(-0.45, 0.42), Vector2(0.45, 0.42), Vector2(0.0, 0.68), Vector2(-0.3, 0.68), Vector2(0.3, 0.68)]:   # the middle two first; 5 to 7 nest on top (QA #127: 7 logs)
		i += 1
		_load_spot(logs, "Load%d" % i, Vector3(at.x, at.y, -0.6), LOAD_LOG_R)   # on the bunks (the Meshy model's bunk tops are at 0.27 m); 0.6 m back: the log ends (z 0.9) stop about 0.3 m behind the bow arms at log height (model and code: z 1.19 and up; Lane A 14 Dec 2026)

	_solid(root, Vector3(1.36, 0.7, 3.4), Vector3(0.0, 0.35, -0.1))
	return root


# The Horse log sleigh (QA #127 idea, Dave 10 Dec 2026), 1.4 x 4.4, pulled from +Z by a tame horse or donkey: two long iron-shod runners, three
# bunks across them, and an upright stake at each end of each bunk that holds the load in (Dave 14 Dec 2026: "beams that stick up on both sides to
# keep the logs in and each row gets 4 round logs ... 4 per row 3 rows makes 12 logs"). Load1 to Load12: 3 rows of 4, each row straight on the one
# below, bottom row first. 11 boxes, 132 triangles; the game draws the loose log's own round mesh in each spot (inventory_view _dress_load_logs).
static func horse_log_sleigh() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for x in [-0.6, 0.6]:
		_box(root, Vector3(0.12, 0.1, 4.2), Vector3(x, 0.05, 0.0), _steel)                  # a runner

	for z in [-1.4, 0.0, 1.4]:   # the end stakes 0.1 m inside the 3 m logs' ends, so no log end passes through a stake
		_box(root, Vector3(1.4, 0.17, 0.14), Vector3(0.0, 0.185, z), _frame)                # a bunk, its top at 0.27 m

		for x in [-0.665, 0.665]:
			_box(root, Vector3(0.07, 1.0, 0.1), Vector3(x, 0.7, z), _frame)                  # a stake up from the bunk's end, 1.2 m high: the logs stay between

	var logs: Node3D = Node3D.new()
	logs.name = "Load"
	root.add_child(logs)
	var i: int = 0

	for row in 3:
		for x in [-0.15, 0.15, -0.45, 0.45]:   # the middle two first
			i += 1
			_load_spot(logs, "Load%d" % i, Vector3(x, 0.27 + LOAD_LOG_R * float(1 + 2 * row), 0.0), LOAD_LOG_R)

	_solid(root, Vector3(1.4, 1.2, 4.4), Vector3(0.0, 0.6, 0.0))
	return root


# A sleigh log's radius: 4 side by side fill the 1.2 m between the Horse log sleigh's stakes and the Log sleigh's rails.
const LOAD_LOG_R := 0.15


# An empty, hidden load spot: a log lies along the spot's own x (turned onto the sleigh's length), `r` its middle radius (meta log_r).
static func _load_spot(logs: Node3D, spot_name: String, at: Vector3, r: float) -> void:
	var spot: Node3D = Node3D.new()
	spot.name = spot_name
	spot.position = at
	spot.rotation = Vector3(0.0, PI * 0.5, 0.0)
	spot.visible = false
	spot.set_meta("log_r", r)
	logs.add_child(spot)


# Shows the first `count` of a loaded look's Load spots (the sleighs' logs) and hides the rest; a dressed model keeps the same nodes.
static func show_load(node: Node3D, count: int) -> void:
	var logs: Node = node.get_node_or_null("Load")

	if logs == null:
		return

	for i in logs.get_child_count():
		(logs.get_child(i) as Node3D).visible = i < count


# The Small wagon (TREE_WOOD_TOOLS_DESIGN.md W-14, W-24), 1.4 x 2.6, pulled from +Z: a boarded plank bed long enough for its two crates (crate_spots
# at z -0.6 and 0.6, y 0.6), on two axle beams with four board wheels, and a draw pole out of the front under the bed. 8-sided wheels keep it under
# the look table's 300 cap: 8 boxes and 4 wheels, about 288 triangles. The pole ends at the footprint's edge, so it stays short.
static func small_wagon() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(1.1, 0.06, 2.14), Vector3(0.0, 0.5, 0.0), _planks)                   # the bed's floor

	for x in [-0.55, 0.55]:
		_box(root, Vector3(0.04, 0.3, 2.18), Vector3(x, 0.68, 0.0), _planks)                # the side boards

	for z in [-1.07, 1.07]:
		_box(root, Vector3(1.14, 0.3, 0.04), Vector3(0.0, 0.68, z), _planks)                # the end boards

	for z in [-0.65, 0.65]:
		_box(root, Vector3(1.3, 0.14, 0.1), Vector3(0.0, 0.4, z), _frame)                   # an axle beam under the bed

		for x in [-0.63, 0.63]:
			_cyl(root, 0.4, 0.07, Vector3(x, 0.4, z), _frame, 8).rotation = Vector3(0.0, 0.0, PI * 0.5)   # a board wheel

	_box(root, Vector3(0.07, 0.07, 1.0), Vector3(0.0, 0.4, 0.83), _frame)                   # the draw pole, from the front axle out past the bed
	_solid(root, Vector3(1.34, 0.85, 2.18), Vector3(0.0, 0.425, 0.0))
	return root


# A trough. "log": a hollowed log 1.6 x 0.5 x 0.5 on two chocks. "wood": a plank trough 2.0 x 0.6 x 0.5 on splayed legs. "stone": a carved stone trough
# 2.0 x 0.7 x 0.6. The hollow is dark and empty; its water is the water code's.
static func trough(kind: String = "wood") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var hollow: StandardMaterial3D = _tone_mat(Color(0.14, 0.1, 0.07))

	match kind:
		"log":
			_cyl(root, 0.24, 1.6, Vector3(0.0, 0.26, 0.0), _log, 10).rotation = Vector3(0.0, 0.0, PI * 0.5)
			_box(root, Vector3(1.4, 0.02, 0.34), Vector3(0.0, 0.5, 0.0), hollow)
			_box(root, Vector3(1.6, 0.02, 0.36), Vector3(0.0, 0.49, 0.0), _planks)    # the cut face round the hollow
			for x in [-0.6, 0.6]:
				_box(root, Vector3(0.12, 0.06, 0.5), Vector3(x, 0.03, 0.0), _frame)
			_solid(root, Vector3(1.6, 0.5, 0.5), Vector3(0.0, 0.25, 0.0))
		"wood":
			_box(root, Vector3(2.0, 0.28, 0.6), Vector3(0.0, 0.34, 0.0), _planks)
			_box(root, Vector3(1.88, 0.02, 0.48), Vector3(0.0, 0.485, 0.0), hollow)
			for x in [-0.8, 0.8]:
				for z in [-0.22, 0.22]:
					_box_rot(root, Vector3(0.06, 0.24, 0.06), Vector3(x, 0.125, z * 1.1), Vector3(-z * 0.6, 0.0, 0.0), _frame)   # splayed, its foot on the ground
			for x in [-1.0, 1.0]:
				_box(root, Vector3(0.04, 0.3, 0.62), Vector3(x * 0.98, 0.35, 0.0), _frame)       # the end boards
			_solid(root, Vector3(2.0, 0.5, 0.6), Vector3(0.0, 0.25, 0.0))
		_:
			_box(root, Vector3(2.0, 0.56, 0.7), Vector3(0.0, 0.28, 0.0), _stone)
			_box(root, Vector3(1.8, 0.02, 0.5), Vector3(0.0, 0.565, 0.0), hollow)
			for z in [-0.31, 0.31]:
				_box(root, Vector3(2.04, 0.05, 0.12), Vector3(0.0, 0.575, z), _flag)              # the capstones, a rim round the hollow
			for x in [-0.96, 0.96]:
				_box(root, Vector3(0.12, 0.05, 0.5), Vector3(x, 0.575, 0.0), _flag)
			_solid(root, Vector3(2.0, 0.6, 0.7), Vector3(0.0, 0.3, 0.0))

	return root


# One run of conduit along X from x0 to x1, at its trestle height. "wood": an open plank flume (a floor and two sides) on a trestle at each end. "stone": a cut
# channel of stone blocks on the ground. "iron": a thin iron pipe on low saddles. "log": a bored
# log pipe on the ground, lashed at each joint (Wooden - Pipe, plumbing PR 2).
static func _conduit_run(root: Node3D, kind: String, x0: float, x1: float) -> void:
	var length: float = x1 - x0
	var mid: float = (x0 + x1) * 0.5

	match kind:
		"wood":
			_box(root, Vector3(length, 0.03, 0.3), Vector3(mid, 0.215, 0.0), _planks)
			for s in [-1.0, 1.0]:
				_box(root, Vector3(length, 0.1, 0.03), Vector3(mid, 0.265, s * 0.165), _planks)
		"stone":
			_box(root, Vector3(length, 0.12, 0.5), Vector3(mid, 0.06, 0.0), _stone)
			for s in [-1.0, 1.0]:
				_box(root, Vector3(length, 0.18, 0.12), Vector3(mid, 0.21, s * 0.19), _stone)
			_box(root, Vector3(length, 0.01, 0.26), Vector3(mid, 0.125, 0.0), _tone_mat(Color(0.3, 0.29, 0.27)))


# The supports and joints at a conduit's port or joint at `at` (a trestle, a collar or a saddle), turned `yaw` about Y.
static func _conduit_joint(root: Node3D, kind: String, at: Vector3, yaw: float) -> void:
	var holder: Node3D = Node3D.new()
	holder.position = at
	holder.rotation = Vector3(0.0, yaw, 0.0)
	root.add_child(holder)

	match kind:
		"wood":
			for s in [-1.0, 1.0]:
				_box_rot(holder, Vector3(0.04, 0.22, 0.04), Vector3(0.0, 0.115, s * 0.14), Vector3(s * 0.25, 0.0, 0.0), _frame)   # a trestle leg, its foot on the ground
			_box(holder, Vector3(0.06, 0.04, 0.38), Vector3(0.0, 0.18, 0.0), _frame)


# A conduit piece (B6). `kind` "wood" (channel) or "stone" (channel) (pipes are laid runs: pipe_run); `shape` "straight" (ports -X, +X), "corner" (-X, +Z) or
# "tee" (-X, +X, +Z). Solid along the runs (low: you step over a pipe, not a flume on trestles).
static func conduit(kind: String = "wood", shape: String = "straight") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var high: float = 0.3
	var width: float = {"wood": 0.4, "stone": 0.5}.get(kind, 0.3)

	if shape == "straight":
		_conduit_run(root, kind, -1.0, 1.0)
		_solid(root, Vector3(2.0, high, width), Vector3(0.0, high * 0.5, 0.0))
	else:
		var reach: float = 1.0 if shape == "tee" else width * 0.5
		_conduit_run(root, kind, -1.0, reach)
		var branch: Node3D = Node3D.new()
		branch.rotation = Vector3(0.0, -PI * 0.5, 0.0)          # its +X runs along world +Z
		root.add_child(branch)
		_conduit_run(branch, kind, width * 0.5, 1.0)
		_solid(root, Vector3(1.0 + reach, high, width), Vector3((reach - 1.0) * 0.5, high * 0.5, 0.0))
		_solid(root, Vector3(width, high, 1.0 - width * 0.5), Vector3(0.0, high * 0.5, 0.5 + width * 0.25))

	for joint in ([[Vector3(-0.95, 0.0, 0.0), 0.0], [Vector3(0.95, 0.0, 0.0), 0.0]] if shape != "corner" else [[Vector3(-0.95, 0.0, 0.0), 0.0]]):
		_conduit_joint(root, kind, joint[0], joint[1])

	if shape != "straight":
		_conduit_joint(root, kind, Vector3(0.0, 0.0, 0.95), PI * 0.5)
		if kind == "wood":
			_box(root, Vector3(width, 0.03, width), Vector3(0.0, 0.215, 0.0), _planks)    # the flume's floor where the runs meet

	return root


# A sluice (B6a), 2.0 x 0.4 x 0.6: a wooden channel with a grooved frame across its middle and a gate board in it; shut the board is down in the flume, open it
# stands raised in the frame. E toggles it (the open look).
static func sluice(open: bool = false) -> Node3D:
	_tier_materials()
	var root: Node3D = conduit("wood", "straight")

	for z in [-0.19, 0.19]:
		_box(root, Vector3(0.1, 0.6, 0.04), Vector3(0.0, 0.3, z), _frame)

	_box(root, Vector3(0.1, 0.05, 0.42), Vector3(0.0, 0.575, 0.0), _frame)
	_box(root, Vector3(0.04, 0.2, 0.31), Vector3(0.0, 0.45 if open else 0.3, 0.0), _planks)
	_box(root, Vector3(0.03, 0.1, 0.06), Vector3(0.0, (0.45 if open else 0.3) + 0.15, 0.0), _frame)   # the lifting handle
	return root


# A pipe run laid from the hand (PLUMBING_DESIGN s9, Dave 19 Nov 2026): one straight pipe `length` metres along +X, centred on the origin (its axis is
# the run's own line; the row's pitch and yaw turn it). Wood is a bored log 15 cm (6 in) across with a darker bore at each end; copper a 6 cm tube.
# No collision: a pipe goes through anything and never blocks a walker (the client picks one by its line, PipeRules.ray_nearest).
static func pipe_run(kind: String = "wood", length: float = 2.0) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var length_m: float = maxf(length, 0.05)

	if kind == "copper":
		_cyl(root, 0.03, length_m, Vector3.ZERO, _copper_mat(), 10).rotation = Vector3(0.0, 0.0, PI * 0.5)
		return root

	_cyl(root, 0.075, length_m, Vector3.ZERO, _log, 10).rotation = Vector3(0.0, 0.0, PI * 0.5)

	for s in [-1.0, 1.0]:
		_cyl(root, 0.03, 0.01, Vector3(s * length_m * 0.5, 0.0, 0.0), _tone_mat(Color(0.12, 0.09, 0.06)), 8).rotation = Vector3(0.0, 0.0, PI * 0.5)   # the bore

	return root


static var _copper: StandardMaterial3D


static func _copper_mat() -> StandardMaterial3D:
	if _copper == null:
		_copper = StandardMaterial3D.new()
		_copper.albedo_color = Color(0.72, 0.45, 0.2)
		_copper.metallic = 0.8
		_copper.roughness = 0.35

	return _copper


# A Copper - Tap (PLUMBING_DESIGN s9), about 0.15 m: fitted on a pipe's open end at the origin, a valve body hanging under it, a cross handle on top
# and a spout pointing down to 0.12 m below the pipe end.
static func copper_tap() -> Node3D:
	var root: Node3D = Node3D.new()
	_cyl(root, 0.035, 0.08, Vector3(0.0, -0.04, 0.0), _copper_mat(), 8)
	_cyl(root, 0.01, 0.05, Vector3(0.0, 0.025, 0.0), _copper_mat(), 6)
	var handle: Node3D = Node3D.new()
	handle.position = Vector3(0.0, 0.055, 0.0)
	root.add_child(handle)
	_box(handle, Vector3(0.09, 0.012, 0.012), Vector3.ZERO, _copper_mat())
	_box(handle, Vector3(0.012, 0.012, 0.09), Vector3.ZERO, _copper_mat())
	_cyl(root, 0.012, 0.05, Vector3(0.0, -0.1, 0.0), _copper_mat(), 6)
	return root


# A Copper - Drip head (PLUMBING_DESIGN s9): a small copper cap on a pipe's open end, pierced round its rim.
static func drip_head() -> Node3D:
	var root: Node3D = Node3D.new()
	_cyl(root, 0.04, 0.05, Vector3(0.0, -0.025, 0.0), _copper_mat(), 10, 0.025)

	for n in 6:
		var a: float = TAU * float(n) / 6.0
		_cyl(root, 0.006, 0.01, Vector3(cos(a) * 0.033, -0.04, sin(a) * 0.033), _tone_mat(Color(0.1, 0.08, 0.06)), 4)

	return root


# The deep-well force pump (B6b), 0.8 x 0.8 x 1.6, on a well's coping: an iron base plate, a tall iron barrel, an air chamber dome beside it, a long two-man
# lever across the top (X) on a pivot post and an outlet stub for a pipe toward +Z.
static func deep_well_pump() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(0.7, 0.06, 0.7), Vector3(0.0, 0.03, 0.0), _iron_mat())
	_cyl(root, 0.13, 1.1, Vector3(0.0, 0.61, 0.0), _iron_mat(), 12)
	_cyl(root, 0.15, 0.06, Vector3(0.0, 1.19, 0.0), _iron_mat(), 12)
	_cyl(root, 0.09, 0.4, Vector3(0.22, 0.26, -0.12), _iron_mat(), 10)
	_dome(root, 0.09, Vector3(0.22, 0.46, -0.12), Vector3.ONE, _iron_mat(), 10, 4)
	_box(root, Vector3(0.06, 0.3, 0.06), Vector3(0.0, 1.37, -0.12), _iron_mat())
	_box_rot(root, Vector3(0.78, 0.05, 0.05), Vector3(0.0, 1.52, -0.12), Vector3(0.0, 0.0, 0.12), _frame)
	_cyl(root, 0.06, 0.25, Vector3(0.0, 0.4, 0.22), _iron_mat(), 8).rotation = Vector3(PI * 0.5, 0.0, 0.0)   # the outlet
	_cyl(root, 0.075, 0.03, Vector3(0.0, 0.4, 0.34), _iron_mat(), 8).rotation = Vector3(PI * 0.5, 0.0, 0.0)
	_solid(root, Vector3(0.4, 1.6, 0.4), Vector3(0.0, 0.8, 0.0))
	return root


# A stone cistern (B6b), 2.0 x 2.0: a stone tank 1.0 m high, flagstone coping, still water inside, an overflow lip at +X.
static func cistern() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for s in [-1.0, 1.0]:
		_box(root, Vector3(2.0, 0.9, 0.2), Vector3(0.0, 0.45, s * 0.9), _stone)
		_box(root, Vector3(0.2, 0.9, 1.6), Vector3(s * 0.9, 0.45, 0.0), _stone)
		_box(root, Vector3(2.0, 0.08, 0.24), Vector3(0.0, 0.94, s * 0.9), _flag)
		_box(root, Vector3(0.24, 0.08, 1.6), Vector3(s * 0.9, 0.94, 0.0), _flag)

	_box(root, Vector3(1.6, 0.1, 1.6), Vector3(0.0, 0.05, 0.0), _stone)
	_box(root, Vector3(1.6, 0.02, 1.6), Vector3(0.0, 0.8, 0.0), _still_water())
	_box(root, Vector3(0.12, 0.06, 0.3), Vector3(0.98, 0.9, 0.0), _flag)              # the overflow lip
	_solid(root, Vector3(2.0, 1.0, 2.0), Vector3(0.0, 0.5, 0.0))
	return root


# The Raised cistern, 2.0 x 2.0 and 3.0 m high (Dave 20 Nov 2026: "copper lined and the frame can be made of wood and iron nails", "just big tanks"):
# a timber frame of four posts with a diagonal brace on every face (Dave 21 Nov 2026: front and back too, opposite faces slanting opposite ways)
# carries a thick plank deck 2 m up; on it an open plank tank 0.95 m deep, banded with iron and lined with copper, still water inside. A copper
# downpipe runs from the tank floor down the +Z side to the foot, where pipes join. Kept under the 300-triangle cap of a near piece
# (test_look_table): boxes and one six-sided pipe.
static func raised_cistern() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for x in [-0.86, 0.86]:
		for z in [-0.86, 0.86]:
			_box(root, Vector3(0.16, 2.0, 0.16), Vector3(x, 1.0, z), _frame)            # the posts

	for s in [-1.0, 1.0]:
		_box_rot(root, Vector3(0.08, 2.3, 0.06), Vector3(s * 0.9, 1.0, 0.0), Vector3(s * 0.82, 0.0, 0.0), _frame)   # the side braces, slanting opposite ways
		_box_rot(root, Vector3(0.06, 2.3, 0.08), Vector3(0.0, 1.0, s * 0.9), Vector3(0.0, 0.0, -s * 0.82), _frame)  # the front and back braces, likewise
		_box(root, Vector3(2.0, 0.95, 0.08), Vector3(0.0, 2.525, s * 0.96), _planks)        # the tank's plank walls
		_box(root, Vector3(0.08, 0.95, 1.84), Vector3(s * 0.96, 2.525, 0.0), _planks)
		_box(root, Vector3(2.02, 0.06, 0.02), Vector3(0.0, 2.6, s * 1.0), _iron_mat())      # the iron band
		_box(root, Vector3(0.02, 0.06, 2.02), Vector3(s * 1.0, 2.6, 0.0), _iron_mat())

	_box(root, Vector3(2.0, 0.14, 2.0), Vector3(0.0, 1.98, 0.0), _planks)                  # the deck on the posts
	_box(root, Vector3(1.84, 0.85, 1.84), Vector3(0.0, 2.475, 0.0), _copper_mat())         # the copper lining, 2.05 to 2.9 m, a hand of plank wall above it
	_box(root, Vector3(1.7, 0.02, 1.7), Vector3(0.0, 2.905, 0.0), _still_water())          # its water shown full (700 L at 2.9 m), a copper edge round it
	_cyl(root, 0.035, 2.0, Vector3(0.0, 1.1, 0.98), _copper_mat(), 6)                      # the downpipe to the foot
	_solid(root, Vector3(2.0, 3.0, 2.0), Vector3(0.0, 1.5, 0.0))
	return root


# --- Item system C2 stations (item_system.md draft 7, Jamie's #934, 10 Nov 2026). Free-placed on the footprint in structures.json, standing on y = 0,
# the working side toward +Z (the front of every station here, as the forges). Each is solid over its footprint.

# The Kiln, 1.6 x 1.6 (the Improved and Advanced kilns; the Primitive kiln has its own model, inventory_view._make_primitive_kiln): one brick beehive kiln (30 Brick, 8 Clay, 4 Clay mortar). A square brick base with a stone sill, a brick dome over it with a
# short chimney, the arched firing mouth low at the front and a stoke hole above it, both sooted.
static func kiln() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(1.6, 0.1, 1.6), Vector3(0.0, 0.05, 0.0), _flag)
	_box(root, Vector3(1.5, 0.5, 1.5), Vector3(0.0, 0.35, 0.0), _bricks)
	_dome(root, 0.74, Vector3(0.0, 0.6, 0.0), Vector3(1.0, 1.0, 1.0), _bricks, 10, 4)
	_cyl(root, 0.14, 0.4, Vector3(0.0, 1.4, 0.0), _bricks, 8)                         # the chimney
	_cyl(root, 0.1, 0.02, Vector3(0.0, 1.61, 0.0), _pot, 8)                           # its sooted mouth
	_box(root, Vector3(0.46, 0.34, 0.06), Vector3(0.0, 0.32, 0.74), _pot)                # the firing mouth
	_box(root, Vector3(0.56, 0.08, 0.1), Vector3(0.0, 0.52, 0.74), _brick)               # its brick arch
	_box(root, Vector3(0.26, 0.2, 0.06), Vector3(0.0, 0.9, 0.62), _pot)                  # the stoke hole in the dome
	_solid(root, Vector3(1.6, 1.3, 1.6), Vector3(0.0, 0.65, 0.0))
	return root


# The Tanning rack, 2.0 x 0.6 (6 Log, 4 Twine): two log posts on splayed feet, a top and a bottom rail, and a hide laced into the frame with twine.
static func tanning_rack() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var hide: StandardMaterial3D = _tone_mat(Color(0.7, 0.56, 0.38))

	for x in [-0.9, 0.9]:
		_cyl(root, 0.06, 1.7, Vector3(x, 0.85, 0.0), _log, 6)
		_box(root, Vector3(0.1, 0.08, 0.56), Vector3(x, 0.04, 0.0), _log)                  # its foot

	for y in [0.3, 1.6]:
		_box(root, Vector3(1.86, 0.08, 0.08), Vector3(0.0, y, 0.0), _log)

	_box(root, Vector3(1.4, 1.06, 0.02), Vector3(0.0, 0.95, 0.0), hide)                   # the stretched hide
	_box(root, Vector3(1.0, 0.7, 0.025), Vector3(0.05, 0.93, 0.0), _tone_mat(Color(0.6, 0.46, 0.3)))   # its scraped middle, darker

	for k in 3:                                                                           # the lacing, out to the posts and rails
		var y: float = 0.6 + 0.35 * float(k)
		_rod(root, Vector3(-0.7, y, 0.0), Vector3(-0.87, y + 0.05, 0.0), 0.012, _frame)
		_rod(root, Vector3(0.7, y, 0.0), Vector3(0.87, y + 0.05, 0.0), 0.012, _frame)

	for x in [-0.4, 0.4]:
		_rod(root, Vector3(x, 1.48, 0.0), Vector3(x, 1.56, 0.0), 0.012, _frame)
		_rod(root, Vector3(x, 0.42, 0.0), Vector3(x, 0.34, 0.0), 0.012, _frame)

	_solid(root, Vector3(2.0, 1.7, 0.3), Vector3(0.0, 0.85, 0.0))
	return root


# The Drying rack, 1.6 x 0.6 (8 Stick, 4 Twine): two lashed stick A-frames and three poles between them, strips of meat and bundles of herbs hung over them.
static func drying_rack() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var meat: StandardMaterial3D = _tone_mat(Color(0.42, 0.16, 0.12))
	var herb: StandardMaterial3D = _tone_mat(Color(0.36, 0.46, 0.22))

	for x in [-0.75, 0.75]:
		for z in [-0.26, 0.26]:
			_rod(root, Vector3(x, 0.0, z), Vector3(x, 1.32, 0.0), 0.04, _log)
		_box(root, Vector3(0.07, 0.07, 0.07), Vector3(x, 1.28, 0.0), _frame)                # the lashing at the top

	for at in [Vector3(0.0, 1.25, 0.0), Vector3(0.0, 0.85, -0.13), Vector3(0.0, 0.85, 0.13)]:
		_box(root, Vector3(1.56, 0.035, 0.035), at, _log)

	for k in 5:                                                                           # strips of meat over the top pole
		_box(root, Vector3(0.06, 0.32, 0.015), Vector3(-0.56 + 0.28 * float(k), 1.08, 0.02 * float(k % 2)), meat)

	for k in 3:                                                                           # herb bundles, heads down, off the front pole
		var x: float = -0.45 + 0.45 * float(k)
		_box(root, Vector3(0.012, 0.08, 0.012), Vector3(x, 0.8, 0.13), _frame)
		_box(root, Vector3(0.14, 0.22, 0.1), Vector3(x, 0.65, 0.13), herb)

	_solid(root, Vector3(1.6, 1.32, 0.6), Vector3(0.0, 0.66, 0.0))
	return root


# The Sawbuck, 1.4 x 0.8 (8 Planks, 16 Wooden pins; TREE_WOOD_TOOLS_DESIGN.md W-4): two X-shaped leg frames joined by a rail, a log lying in the
# crotches ready for the saw. PLACEHOLDER look until an art pass.
static func sawbuck() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for x in [-0.55, 0.55]:
		_rod(root, Vector3(x, 0.0, -0.36), Vector3(x, 0.95, 0.24), 0.035, _planks)          # the two legs of the X
		_rod(root, Vector3(x, 0.0, 0.36), Vector3(x, 0.95, -0.24), 0.035, _planks)

	_box(root, Vector3(1.2, 0.05, 0.05), Vector3(0.0, 0.3, 0.0), _planks)                   # the rail between the frames
	_rod(root, Vector3(-0.7, 0.74, 0.0), Vector3(0.7, 0.74, 0.0), 0.12, _log)               # the log in the crotches
	_solid(root, Vector3(1.4, 0.95, 0.8), Vector3(0.0, 0.48, 0.0))
	return root


# The Wood carving station, 1.9 x 1.1 (2 Wooden blocks; TREE_WOOD_TOOLS_DESIGN.md W-6, Dave 15 Nov 2026): the log bench (slab_bench, 1.2 m) sitting beside a chopping
# block, with wood shavings all over the ground round them. The look only: the cost is two blocks. PLACEHOLDER quality, under the 300 triangle cap (348 measured with 24 shavings and a cut-top disc; both trimmed).
static func carving_station() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var seat: Node3D = slab_bench(1.2)
	seat.position = Vector3(-0.35, 0.0, 0.0)
	root.add_child(seat)
	_cyl(root, 0.22, 0.62, Vector3(0.62, 0.31, 0.05), _log, 8)                                # the chopping block, upright, 0.62 m (clears the 0.6 m look-height check)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 443
	var pale: StandardMaterial3D = _tone_mat(Color(0.82, 0.64, 0.4))
	var dark: StandardMaterial3D = _tone_mat(Color(0.68, 0.48, 0.28))

	for k in 12:                                                                              # shavings and chips, all over the ground round both
		var at: Vector3 = Vector3(rng.randf_range(-0.85, 0.85), 0.006, rng.randf_range(-0.47, 0.47))
		_chip(root, Vector2(rng.randf_range(0.07, 0.2), rng.randf_range(0.03, 0.07)), at, rng.randf_range(0.0, PI), pale if k % 3 != 0 else dark)

	_solid(root, Vector3(0.46, 0.62, 0.46), Vector3(0.62, 0.31, 0.05))
	return root


# The Smoker, 1.2 x 1.2 (32 Stone, 6 Clay): a small stone smokehouse, a clay-sealed slab roof with a short flue, a plank door at the front and the low
# firebox mouth under it, smoke-blackened round its edges.
static func smoker() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(1.1, 1.1, 1.1), Vector3(0.0, 0.55, 0.0), _stone)
	_box(root, Vector3(1.2, 0.1, 1.2), Vector3(0.0, 1.15, 0.0), _clay)                   # the clay-sealed roof slab
	_box(root, Vector3(1.0, 0.12, 1.0), Vector3(0.0, 1.26, 0.0), _clay)
	_box(root, Vector3(0.24, 0.3, 0.24), Vector3(0.0, 1.47, -0.15), _stone)              # the flue
	_box(root, Vector3(0.18, 0.02, 0.18), Vector3(0.0, 1.63, -0.15), _pot)
	_box(root, Vector3(0.5, 0.56, 0.04), Vector3(0.0, 0.7, 0.56), _planks)               # the door
	_box(root, Vector3(0.04, 0.12, 0.03), Vector3(0.18, 0.7, 0.59), _frame)              # its pull
	_box(root, Vector3(0.4, 0.22, 0.04), Vector3(0.0, 0.16, 0.56), _pot)                 # the firebox mouth
	_box(root, Vector3(0.6, 0.06, 0.02), Vector3(0.0, 1.06, 0.555), _pot)                # soot over the door
	_solid(root, Vector3(1.2, 1.3, 1.2), Vector3(0.0, 0.65, 0.0))
	return root


# --- Cooking stations (Dave 17 Nov 2026: "We dont use things like pots pans and griddles we use cooking stations"; docs/design/COOKING_STATIONS.md).
# Free-placed on the footprint in structures.json, standing on y = 0, worked from +Z. First looks from boxes and cylinders until Art draws them.

# The Grill, 1.6 x 1.0 (Dave: "a classic brick/grill looking BBQ"): a waist-high brick box open at the front for the coals, a bed of glowing embers,
# an iron grate of bars across the top and a brick chimney stub at the back.
static func grill() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var iron: StandardMaterial3D = _iron_mat()
	_box(root, Vector3(1.5, 0.75, 0.16), Vector3(0.0, 0.375, -0.42), _brick)            # the back wall
	_box(root, Vector3(0.16, 0.75, 0.9), Vector3(-0.67, 0.375, 0.0), _brick)            # the side walls
	_box(root, Vector3(0.16, 0.75, 0.9), Vector3(0.67, 0.375, 0.0), _brick)
	_box(root, Vector3(1.5, 0.3, 0.12), Vector3(0.0, 0.15, 0.42), _brick)               # the low front wall under the fire mouth
	_box(root, Vector3(1.18, 0.12, 0.7), Vector3(0.0, 0.42, 0.0), _flag)                # the fire bed
	_box(root, Vector3(1.0, 0.05, 0.56), Vector3(0.0, 0.5, 0.0), _pot)                  # the coals
	_box(root, Vector3(0.9, 0.02, 0.46), Vector3(0.0, 0.53, 0.0), _tone_mat(Color(0.75, 0.28, 0.08)))   # the glow on them

	for k in 9:   # the grate: nine bars front to back on two cross bars
		_rod(root, Vector3(-0.52 + 0.13 * float(k), 0.76, -0.36), Vector3(-0.52 + 0.13 * float(k), 0.76, 0.36), 0.025, iron)

	_rod(root, Vector3(-0.6, 0.74, -0.3), Vector3(0.6, 0.74, -0.3), 0.03, iron)
	_rod(root, Vector3(-0.6, 0.74, 0.3), Vector3(0.6, 0.74, 0.3), 0.03, iron)
	_box(root, Vector3(0.34, 0.6, 0.3), Vector3(0.45, 1.05, -0.38), _brick)             # the chimney stub
	_box(root, Vector3(0.2, 0.02, 0.16), Vector3(0.45, 1.36, -0.38), _pot)
	_solid(root, Vector3(1.6, 0.8, 1.0), Vector3(0.0, 0.4, 0.0))
	return root


# The Cooking pot, 1.4 x 1.4 (Dave: "like a caldron hanging on a chain from some metal frame work"): an iron A-frame each side joined by a top bar, a chain
# from its middle down to a round-bellied iron pot, and a ring of four stones with a fire under it.
static func cooking_pot() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var iron: StandardMaterial3D = _iron_mat()

	for x in [-0.6, 0.6]:   # the two A-frames
		_rod(root, Vector3(x, 0.0, -0.45), Vector3(x, 1.4, 0.0), 0.05, iron)
		_rod(root, Vector3(x, 0.0, 0.45), Vector3(x, 1.4, 0.0), 0.05, iron)

	_rod(root, Vector3(-0.65, 1.4, 0.0), Vector3(0.65, 1.4, 0.0), 0.06, iron)          # the top bar
	_rod(root, Vector3(0.0, 1.4, 0.0), Vector3(0.0, 0.9, 0.0), 0.024, iron)            # the chain
	_cyl(root, 0.34, 0.42, Vector3(0.0, 0.6, 0.0), _pot, 10, 0.3)                       # the pot, narrowing to its rim
	_cyl(root, 0.26, 0.16, Vector3(0.0, 0.33, 0.0), _pot, 6)                            # its rounded belly underneath
	_cyl(root, 0.29, 0.02, Vector3(0.0, 0.81, 0.0), _tone_mat(Color(0.42, 0.3, 0.16)), 6)   # the stew in it
	_rod(root, Vector3(-0.3, 0.82, 0.0), Vector3(0.0, 0.95, 0.0), 0.016, iron)         # the bail handle to the chain
	_rod(root, Vector3(0.3, 0.82, 0.0), Vector3(0.0, 0.95, 0.0), 0.016, iron)
	_box(root, Vector3(0.3, 0.03, 0.3), Vector3(0.0, 0.03, 0.0), _tone_mat(Color(0.75, 0.28, 0.08)))   # the embers

	for k in 4:   # a ring of four stones round the fire (kept under the 300-triangle near cap)
		var a: float = TAU * (float(k) + 0.5) / 4.0
		_stone_at(root, Vector3(cos(a) * 0.4, 0.07, sin(a) * 0.4), a)

	_solid(root, Vector3(1.3, 1.4, 1.0), Vector3(0.0, 0.7, 0.0))
	return root


# The Griddle, 1.4 x 1.0 (Dave: "a flat iron griddle with metal legs standing over an open fire ... an ancient version of a blackstone griddle"): a wide flat
# iron plate with a raised lip on four iron legs, a fire of split wood burning on the ground under it.
static func griddle() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var iron: StandardMaterial3D = _iron_mat()
	_box(root, Vector3(1.2, 0.04, 0.8), Vector3(0.0, 0.8, 0.0), _pot)                   # the plate
	_box(root, Vector3(1.2, 0.05, 0.03), Vector3(0.0, 0.84, -0.385), iron)              # its lip, back and sides
	_box(root, Vector3(0.03, 0.05, 0.8), Vector3(-0.585, 0.84, 0.0), iron)
	_box(root, Vector3(0.03, 0.05, 0.8), Vector3(0.585, 0.84, 0.0), iron)

	for x in [-0.55, 0.55]:
		for z in [-0.35, 0.35]:
			_rod(root, Vector3(x * 1.08, 0.0, z * 1.1), Vector3(x, 0.79, z), 0.04, iron)   # the legs, splayed a little

	for k in 4:   # the split wood burning under it
		var a: float = PI * 0.25 * float(k)
		_rod(root, Vector3(cos(a) * -0.3, 0.05, sin(a) * -0.18), Vector3(cos(a) * 0.3, 0.05, sin(a) * 0.18), 0.08, _log)

	_cyl(root, 0.2, 0.03, Vector3(0.0, 0.04, 0.0), _tone_mat(Color(0.75, 0.28, 0.08)), 8)   # the embers
	_solid(root, Vector3(1.3, 0.86, 0.9), Vector3(0.0, 0.43, 0.0))
	return root


# The Hand mill, 0.9 x 0.9 (Dave 17 Nov 2026: a placed station, "two heavy millstones"): a squat stone base, the lower and upper millstones on it, a wooden
# handle standing up from the top stone's edge and a little flour spilled round the foot.
static func hand_mill() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(0.7, 0.4, 0.7), Vector3(0.0, 0.2, 0.0), _stone)                  # the base
	_cyl(root, 0.32, 0.12, Vector3(0.0, 0.46, 0.0), _flag, 12)                          # the lower stone
	_cyl(root, 0.3, 0.1, Vector3(0.0, 0.57, 0.0), _flag, 12)                            # the upper stone
	_cyl(root, 0.05, 0.02, Vector3(0.0, 0.63, 0.0), _pot, 6)                            # the feed hole
	_rod(root, Vector3(0.22, 0.62, 0.0), Vector3(0.22, 0.86, 0.0), 0.04, _log)          # the handle
	_cyl(root, 0.4, 0.01, Vector3(0.0, 0.005, 0.0), _tone_mat(Color(0.86, 0.82, 0.72)), 8)   # spilled flour
	_solid(root, Vector3(0.75, 0.65, 0.75), Vector3(0.0, 0.33, 0.0))
	return root


# The Mortar and pestle, 0.4 x 0.4 (MORTAR_PESTLE.md MP-1, MP-5): the same stone bowl and pestle as the loose item (basic_look.gd "mortar"), standing on y = 0.
static func mortar_pestle() -> Node3D:
	var root: Node3D = Node3D.new()
	var bowl: MeshInstance3D = MeshInstance3D.new()
	bowl.mesh = BasicLook.mesh_for("mortar_pestle")
	bowl.position = Vector3(0.0, -bowl.mesh.get_aabb().position.y, 0.0)
	root.add_child(bowl)
	_solid(root, Vector3(0.32, 0.16, 0.32), Vector3(0.0, 0.08, 0.0))
	return root


# The Oil press, 1.2 x 1.2 (24 Stone, 4 Log): a round stone basin with a press stone in it, a heavy log beam pivoting on a post at the back and weighted
# with a stone at its far end, and a spout at the front over a small pot.
static func oil_press() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_cyl(root, 0.42, 0.5, Vector3(0.0, 0.25, 0.05), _stone, 10)                          # the basin
	_cyl(root, 0.32, 0.02, Vector3(0.0, 0.5, 0.05), _tone_mat(Color(0.5, 0.42, 0.18)), 8)    # the oil and mash in it
	_cyl(root, 0.28, 0.14, Vector3(0.0, 0.58, 0.05), _flag, 8)                           # the press stone
	_box(root, Vector3(0.18, 1.0, 0.18), Vector3(-0.5, 0.5, -0.42), _log)                # the beam's post
	_box_rot(root, Vector3(1.15, 0.14, 0.14), Vector3(0.0, 0.85, -0.18), Vector3(0.0, -0.3, -0.2), _log)   # the beam, its far end down over the press stone
	_box(root, Vector3(0.24, 0.2, 0.22), Vector3(0.4, 0.9, -0.02), _stone)               # the weight on its end
	_cyl(root, 0.03, 0.18, Vector3(0.0, 0.35, 0.5), _stone, 6).rotation = Vector3(PI * 0.5, 0.0, 0.0)   # the spout
	_cyl(root, 0.1, 0.16, Vector3(0.0, 0.08, 0.5), _clay, 8, 0.08)                       # the pot under it
	_solid(root, Vector3(1.2, 0.7, 1.2), Vector3(0.0, 0.35, 0.0))
	return root


# --- Item system C3 and C4 (item_system.md draft 7, Jamie's #936 and #938, 10 Nov 2026): first stores, racks and wall pieces, the Clay bloomery and the
# Stonecutter's bench. Free-placed on the footprint in structures.json, standing on y = 0; racks and stands have their back at -Z, stations work from +Z.
# Wall pieces (the Sign's board, the Tusk mount) hang like the Antler mount, at 1.9 m.

# The Storage jar, 0.5 x 0.5: a tall fired clay jar swelling to its shoulder, a short neck, a blackened lid with a knob, and a twine tie under the lip.
static func storage_jar() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_cyl(root, 0.15, 0.32, Vector3(0.0, 0.16, 0.0), _clay, 10, 0.23)                    # the belly
	_cyl(root, 0.23, 0.3, Vector3(0.0, 0.47, 0.0), _clay, 10, 0.11)                     # the shoulder
	_cyl(root, 0.11, 0.08, Vector3(0.0, 0.66, 0.0), _clay, 8, 0.12)                     # the neck
	_cyl(root, 0.125, 0.025, Vector3(0.0, 0.6, 0.0), _frame, 8)                         # the twine tie
	_cyl(root, 0.135, 0.04, Vector3(0.0, 0.72, 0.0), _pot, 8)                           # the lid
	_box(root, Vector3(0.06, 0.05, 0.06), Vector3(0.0, 0.765, 0.0), _pot)                # its knob
	_solid(root, Vector3(0.44, 0.74, 0.44), Vector3(0.0, 0.37, 0.0))
	return root


# The Hide - Sack, 0.5 x 0.4: a hide bag slumped on the ground, gathered at the neck under a twine tie, the mouth flared above it.
static func hide_sack() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var hide: StandardMaterial3D = _tone_mat(Color(0.56, 0.4, 0.26))
	_cyl(root, 0.23, 0.34, Vector3(0.0, 0.17, 0.0), hide, 9, 0.2).scale = Vector3(1.0, 1.0, 0.82)
	_dome(root, 0.2, Vector3(0.0, 0.34, 0.0), Vector3(1.0, 0.65, 0.82), hide, 9, 3)       # the shoulders
	_cyl(root, 0.06, 0.1, Vector3(0.0, 0.5, 0.0), hide, 7)                              # the gathered neck
	_cyl(root, 0.07, 0.03, Vector3(0.0, 0.5, 0.0), _frame, 7)                           # the tie
	_cyl(root, 0.05, 0.08, Vector3(0.0, 0.58, 0.0), _tone_mat(Color(0.5, 0.35, 0.22)), 7, 0.1)   # the flared mouth
	_solid(root, Vector3(0.46, 0.5, 0.36), Vector3(0.0, 0.25, 0.0))
	return root


# The Basket, 0.6 x 0.6: a round basket of woven sticks widening to its rim, two darker twined bands, a thick rim, the dark inside, two rope handles.
static func wicker_basket() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var wicker: StandardMaterial3D = _tone_mat(Color(0.62, 0.47, 0.27))
	var band: StandardMaterial3D = _tone_mat(Color(0.44, 0.32, 0.18))
	_cyl(root, 0.23, 0.4, Vector3(0.0, 0.2, 0.0), wicker, 8, 0.28)
	_cyl(root, 0.247, 0.035, Vector3(0.0, 0.12, 0.0), band, 8, 0.252)                   # twined bands round the weave
	_cyl(root, 0.267, 0.035, Vector3(0.0, 0.28, 0.0), band, 8, 0.272)
	_cyl(root, 0.29, 0.04, Vector3(0.0, 0.41, 0.0), band, 8)                            # the rim
	_cyl(root, 0.25, 0.01, Vector3(0.0, 0.425, 0.0), _pot, 8)                           # the inside, in shadow

	for s in [-1.0, 1.0]:
		_box(root, Vector3(0.03, 0.1, 0.12), Vector3(s * 0.28, 0.46, 0.0), _frame)        # the rope handles

	_solid(root, Vector3(0.56, 0.43, 0.56), Vector3(0.0, 0.215, 0.0))
	return root


# The Rabbit cage, 1.2 x 0.7 (Dave 4 Dec 2026: "a large rabbit cage you can put a few rabbits in"): a plank floor and lid on four corner posts,
# slatted on every side with gaps between the slats, so the rabbits in it (server animals held in place, server_coops.gd) show through.
static func rabbit_cage() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(1.2, 0.03, 0.7), Vector3(0.0, 0.015, 0.0), _planks)                    # the floor
	_box(root, Vector3(1.24, 0.04, 0.74), Vector3(0.0, 0.62, 0.0), _planks)                   # the lid

	for x in [-0.58, 0.58]:
		for z in [-0.33, 0.33]:
			_box(root, Vector3(0.05, 0.6, 0.05), Vector3(x, 0.3, z), _frame)                     # the corner posts

	for i in 6:   # 24 boxes in all: under the 300-triangle cap of a small structure
		var x: float = -0.45 + 0.18 * float(i)

		for z in [-0.34, 0.34]:
			_box(root, Vector3(0.03, 0.58, 0.02), Vector3(x, 0.31, z), _frame)                   # the front and back slats

	for i in 3:
		var z: float = -0.17 + 0.17 * float(i)

		for x in [-0.59, 0.59]:
			_box(root, Vector3(0.02, 0.58, 0.03), Vector3(x, 0.31, z), _frame)                   # the end slats

	_solid(root, Vector3(1.2, 0.64, 0.7), Vector3(0.0, 0.32, 0.0))
	return root


# A Wooden beehive (Dave 18 Dec 2026): a low stand, two stacked boxes, a small entrance and a sloped lid. 12 boxes: under the small-structure cap.
static func wooden_beehive() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for x in [-0.22, 0.22]:
		for z in [-0.18, 0.18]:
			_box(root, Vector3(0.05, 0.3, 0.05), Vector3(x, 0.15, z), _frame)                      # the stand legs

	_box(root, Vector3(0.56, 0.04, 0.48), Vector3(0.0, 0.32, 0.0), _planks)                      # the stand top
	_box(root, Vector3(0.48, 0.26, 0.42), Vector3(0.0, 0.47, 0.0), _planks)                      # the brood box
	_box(root, Vector3(0.48, 0.02, 0.42), Vector3(0.0, 0.61, 0.0), _frame)                       # the joint
	_box(root, Vector3(0.48, 0.22, 0.42), Vector3(0.0, 0.73, 0.0), _planks)                      # the honey box
	_box(root, Vector3(0.18, 0.025, 0.02), Vector3(0.0, 0.36, -0.215), _tone_mat(Color(0.08, 0.06, 0.03)))   # the entrance slot
	_box(root, Vector3(0.58, 0.05, 0.52), Vector3(0.0, 0.87, 0.0), _frame)                       # the lid
	_box(root, Vector3(0.5, 0.04, 0.44), Vector3(0.0, 0.915, 0.0), _frame)                       # the lid top
	_solid(root, Vector3(0.56, 0.94, 0.5), Vector3(0.0, 0.47, 0.0))
	return root


# A Bird cage (Dave 4 Dec 2026: "there can be different sizes and qulities of bird cages"): wicker 0.7 x 0.7 for one bird, wooden 1.0 x 0.8
# for two, iron 1.4 x 1.0 for four. A base, a roof, corner posts and bars all round (closer and thinner on the smaller cages), the birds in it (server_coops.gd) seen between them.
static func bird_cage(tier: String = "wooden") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var size: Vector3 = Vector3(0.7, 0.8, 0.7)
	var bars: StandardMaterial3D = _tone_mat(Color(0.62, 0.47, 0.27))
	var frame: StandardMaterial3D = _tone_mat(Color(0.44, 0.32, 0.18))
	var gap: float = 0.12   # bar spacing: at most 16 bars, so the cage stays under the 300-triangle cap of a small structure
	var thick: float = 0.015

	match tier:
		"wooden":
			size = Vector3(1.0, 1.0, 0.8)
			bars = _frame
			frame = _planks
			gap = 0.17
			thick = 0.02
		"iron":
			size = Vector3(1.4, 1.3, 1.0)
			bars = _iron_mat()
			frame = _iron_mat()
			gap = 0.24
			thick = 0.025

	_box(root, Vector3(size.x, 0.04, size.z), Vector3(0.0, 0.02, 0.0), frame)                 # the base
	_box(root, Vector3(size.x + 0.04, 0.04, size.z + 0.04), Vector3(0.0, size.y - 0.02, 0.0), frame)   # the roof

	for x in [-0.5, 0.5]:
		for z in [-0.5, 0.5]:
			_box(root, Vector3(0.04, size.y, 0.04), Vector3(x * (size.x - 0.04), size.y * 0.5, z * (size.z - 0.04)), frame)   # the corner posts

	if tier != "wicker":   # the bigger cages: a bottom rail all round that every bar stands on (the bars read as reaching the floor; 24 boxes in all)
		for z in [-0.5, 0.5]:
			_box(root, Vector3(size.x - 0.04, 0.06, thick + 0.02), Vector3(0.0, 0.07, z * (size.z - 0.02)), frame)

		for x in [-0.5, 0.5]:
			_box(root, Vector3(thick + 0.02, 0.06, size.z - 0.04), Vector3(x * (size.x - 0.02), 0.07, 0.0), frame)

	var across: int = int(size.x / gap)
	var deep: int = int(size.z / gap)

	for i in range(1, across):
		var x: float = -size.x * 0.5 + size.x * float(i) / float(across)

		for z in [-0.5, 0.5]:
			_box(root, Vector3(thick, size.y - 0.06, thick), Vector3(x, size.y * 0.5, z * (size.z - 0.02)), bars)   # the front and back bars

	for i in range(1, deep):
		var z: float = -size.z * 0.5 + size.z * float(i) / float(deep)

		for x in [-0.5, 0.5]:
			_box(root, Vector3(thick, size.y - 0.06, thick), Vector3(x * (size.x - 0.02), size.y * 0.5, z), bars)   # the side bars

	_solid(root, size, Vector3(0.0, size.y * 0.5, 0.0))
	return root


# The Tent (Dave 4 Dec 2026, R-BUILD-TENT: "Do you want a tent added to the game?" "yes"; then "Make sure the tent is tall enough that if you have a
# bed inside, you can stand on top of the bed without hitting the your head on the roof"): a hide wall tent (a medieval pavilion), a camp shelter
# like the lean-to. Upright walls TENT_EAVE_Y high round a 2 x TENT_HALF_X by 2 x TENT_HALF_Z floor, a pitched roof to a ridge pole TENT_RIDGE_Y up
# along z, a closed back and the open front (+z, the lean-to's open side) under a closed gable, its two door flaps tied back; guy lines to stakes
# before and behind. Standing on any bed (its top about 0.45 m) anywhere inside, a 1.8 m player keeps clear of the eaves: TENT_EAVE_Y is the
# highest bed top (0.45 m) + 1.8 m + 0.1 m with 5 cm to spare (test_model_files.gd), and the roof only rises from there. Solid: the walls, the
# back, both gables and the roof.
const TENT_RIDGE_Y := 3.2
const TENT_EAVE_Y := 2.4
const TENT_HALF_X := 1.5
const TENT_HALF_Z := 1.6


static func tent() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var hide_mat: StandardMaterial3D = _tone_mat(Color(0.46, 0.38, 0.28))
	var seam: StandardMaterial3D = _tone_mat(Color(0.32, 0.24, 0.16))
	var cord: StandardMaterial3D = _tone_mat(Color(0.62, 0.55, 0.4))
	var h: float = TENT_RIDGE_Y
	var y: float = TENT_EAVE_Y
	var w: float = TENT_HALF_X
	var d: float = TENT_HALF_Z
	var top_f: Vector3 = Vector3(0.0, h, d)
	var top_b: Vector3 = Vector3(0.0, h, -d)
	# [corners, solid]
	var panels: Array = [
		[[Vector3(-w, 0.0, -d), Vector3(-w, 0.0, d), Vector3(-w, y, d), Vector3(-w, y, -d)], true],      # the left wall
		[[Vector3(w, 0.0, -d), Vector3(w, 0.0, d), Vector3(w, y, d), Vector3(w, y, -d)], true],          # the right wall
		[[Vector3(-w, y, -d), Vector3(-w, y, d), top_f, top_b], true],                                   # the left roof
		[[Vector3(w, y, -d), Vector3(w, y, d), top_f, top_b], true],                                     # the right roof
		[[Vector3(-w, 0.0, -d), Vector3(w, 0.0, -d), Vector3(w, y, -d), Vector3(-w, y, -d)], true],      # the back wall
		[[Vector3(-w, y, -d), Vector3(w, y, -d), top_b], true],                                          # the back gable
		[[Vector3(-w, y, d), Vector3(w, y, d), top_f], true],                                            # the front gable, over the open door
		[[Vector3(-w, y, d), Vector3(-w, 0.0, d), Vector3(-w + 0.1, 0.0, d + 0.45)], false],             # the door flaps, tied back at the corners
		[[Vector3(w, y, d), Vector3(w, 0.0, d), Vector3(w - 0.1, 0.0, d + 0.45)], false],
	]
	var sheet: SurfaceTool = SurfaceTool.new()
	sheet.begin(Mesh.PRIMITIVE_TRIANGLES)
	sheet.set_smooth_group(-1)      # flat faces: each panel is drawn twice back to back, and shared smooth normals would cancel to nothing
	var middle: Vector3 = Vector3(0.0, y * 0.5, 0.0)

	for panel in panels:
		var p: Array = panel[0]
		var a: Vector3 = p[0]
		var b: Vector3 = p[1]
		var c: Vector3 = p[2]
		var e: Vector3 = p[3] if p.size() == 4 else c
		var out: Vector3 = (b - a).cross(c - a).normalized()

		if out.dot((a + b + c) / 3.0 - middle) < 0.0:   # the face's own normal, turned away from the middle of the tent
			out = -out

		_tri_out(sheet, a, b, c, out)
		_tri_out(sheet, a, c, b, -out)      # the inside face: hide seen from within

		if p.size() == 4:
			_tri_out(sheet, a, c, e, out)
			_tri_out(sheet, a, e, c, -out)

		if bool(panel[1]):   # a slab 4 cm thick round the drawn face
			var points: PackedVector3Array = PackedVector3Array()

			for q in p:
				points.append((q as Vector3) + out * 0.02)
				points.append((q as Vector3) - out * 0.02)

			var body: StaticBody3D = StaticBody3D.new()
			body.set_meta("placed_structure", true)
			var shape: CollisionShape3D = CollisionShape3D.new()
			var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
			hull.points = points
			shape.shape = hull
			body.add_child(shape)
			root.add_child(body)

	_mesh_of(root, sheet, hide_mat)

	for side in [-1.0, 1.0]:   # the seam where the hides are sewn, down the middle of each roof side (one each: the 300-triangle cap of a small structure)
		_rod(root, Vector3(0.0, h + 0.01, 0.0), Vector3(side * (w + 0.01), y, 0.0), 0.025, seam)

	_pole(root, Vector3(0.0, 0.0, d + 0.02), Vector3(0.0, h + 0.12, d + 0.02), 0.045, _frame, 5)     # the front upright
	_pole(root, Vector3(0.0, 0.0, -d - 0.02), Vector3(0.0, h + 0.12, -d - 0.02), 0.045, _frame, 5)   # the back upright
	_pole(root, Vector3(0.0, h + 0.03, -d - 0.12), Vector3(0.0, h + 0.03, d + 0.12), 0.04, _frame, 5)   # the ridge pole

	for sx in [-1.0, 1.0]:   # the corner poles carrying the eaves
		for sz in [-1.0, 1.0]:
			_pole(root, Vector3(sx * (w + 0.02), 0.0, sz * (d + 0.02)), Vector3(sx * (w + 0.02), y + 0.05, sz * (d + 0.02)), 0.035, _frame, 4)

	for end in [-1.0, 1.0]:   # a guy line from each upright to its stake
		var stake: Vector3 = Vector3(0.0, 0.0, end * (d + 0.7))
		_rod(root, Vector3(0.0, h + 0.08, end * (d + 0.02)), stake + Vector3(0.0, 0.12, 0.0), 0.015, cord)
		_box(root, Vector3(0.04, 0.2, 0.04), stake + Vector3(0.0, 0.08, 0.0), _frame)

	return root


# The Weapon rack, 1.2 x 0.3, its back at -Z: two plank uprights on feet, a notched top rail and a footboard, holding two spears, a bow and a sword.
static func weapon_rack() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var steel_edge: StandardMaterial3D = _tone_mat(Color(0.6, 0.62, 0.64))

	for x in [-0.55, 0.55]:
		_box(root, Vector3(0.08, 1.5, 0.08), Vector3(x, 0.75, -0.1), _planks)
		_box(root, Vector3(0.1, 0.06, 0.3), Vector3(x, 0.03, 0.0), _frame)               # its foot

	_box(root, Vector3(1.2, 0.08, 0.12), Vector3(0.0, 1.3, -0.06), _frame)               # the top rail
	_box(root, Vector3(1.1, 0.06, 0.2), Vector3(0.0, 0.2, -0.04), _planks)               # the footboard

	for x in [-0.38, -0.18]:                                                             # two spears, butts on the footboard
		_rod(root, Vector3(x, 0.23, -0.02), Vector3(x, 1.44, -0.02), 0.03, _frame)
		_box(root, Vector3(0.05, 0.14, 0.015), Vector3(x, 1.51, -0.02), steel_edge)

	_rod(root, Vector3(0.08, 0.24, 0.0), Vector3(0.15, 0.8, 0.0), 0.03, _log)            # a bow, strung
	_rod(root, Vector3(0.15, 0.8, 0.0), Vector3(0.08, 1.36, 0.0), 0.03, _log)
	_rod(root, Vector3(0.08, 0.24, 0.0), Vector3(0.08, 1.36, 0.0), 0.008, _tone_mat(Color(0.8, 0.74, 0.6)))
	_box(root, Vector3(0.045, 0.7, 0.012), Vector3(0.38, 0.62, 0.0), steel_edge)          # a sword, point down, its hilt over the rail
	_box(root, Vector3(0.18, 0.03, 0.03), Vector3(0.38, 1.0, 0.0), _iron_mat())
	_box(root, Vector3(0.03, 0.16, 0.03), Vector3(0.38, 1.1, 0.0), _tone_mat(Color(0.36, 0.22, 0.13)))
	_box(root, Vector3(0.05, 0.04, 0.04), Vector3(0.38, 1.2, 0.0), _iron_mat())
	_solid(root, Vector3(1.2, 1.5, 0.3), Vector3(0.0, 0.75, 0.0))
	return root


# The Armour stand, 0.6 x 0.6: a plank figure on a cross foot (a post, a shoulder bar and a block head) dressed in a leather jerkin and belt, a cap on its head.
static func armour_stand() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var leather: StandardMaterial3D = _tone_mat(Color(0.45, 0.28, 0.16))
	_box(root, Vector3(0.56, 0.06, 0.1), Vector3(0.0, 0.03, 0.0), _frame)                 # the cross foot
	_box(root, Vector3(0.1, 0.06, 0.56), Vector3(0.0, 0.03, 0.0), _frame)
	_box(root, Vector3(0.07, 1.5, 0.07), Vector3(0.0, 0.81, 0.0), _planks)                # the post
	_box(root, Vector3(0.5, 0.06, 0.08), Vector3(0.0, 1.46, 0.0), _planks)                # the shoulder bar
	_box(root, Vector3(0.14, 0.18, 0.14), Vector3(0.0, 1.62, 0.0), _planks)               # the head
	_dome(root, 0.1, Vector3(0.0, 1.68, 0.0), Vector3(1.0, 0.9, 1.0), leather, 8, 3)      # a leather cap
	_box(root, Vector3(0.44, 0.52, 0.2), Vector3(0.0, 1.18, 0.0), leather)                # the jerkin
	_box(root, Vector3(0.16, 0.12, 0.22), Vector3(-0.2, 1.38, 0.0), leather)              # its shoulders
	_box(root, Vector3(0.16, 0.12, 0.22), Vector3(0.2, 1.38, 0.0), leather)
	_box(root, Vector3(0.02, 0.4, 0.01), Vector3(0.0, 1.2, 0.105), _tone_mat(Color(0.3, 0.18, 0.1)))   # the lacing down the front
	_box(root, Vector3(0.46, 0.06, 0.22), Vector3(0.0, 0.94, 0.0), _frame)               # the belt
	_box(root, Vector3(0.06, 0.06, 0.02), Vector3(0.0, 0.94, 0.115), _iron_mat())         # its buckle
	_solid(root, Vector3(0.5, 1.75, 0.3), Vector3(0.0, 0.875, 0.0))
	return root


# The Sign, 0.6 x 0.1: a plank board on a stick driven into the ground, its far end cut to a point, three charcoal marks on its face.
static func sign_post() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_cyl(root, 0.035, 1.3, Vector3(0.0, 0.65, 0.0), _log, 6)                              # the stick
	_box(root, Vector3(0.4, 0.24, 0.03), Vector3(0.02, 1.12, 0.03), _planks)              # the board
	_box_rot(root, Vector3(0.15, 0.15, 0.03), Vector3(0.22, 1.12, 0.03), Vector3(0.0, 0.0, PI * 0.25), _planks)   # its point
	_box(root, Vector3(0.04, 0.04, 0.035), Vector3(0.0, 1.12, 0.045), _frame)             # the peg through it

	for k in 3:
		_box(root, Vector3(0.08, 0.025, 0.005), Vector3(-0.1 + 0.1 * float(k), 1.12 + 0.03 * float(k % 2), 0.047), _pot)   # the marks

	_solid(root, Vector3(0.1, 1.3, 0.1), Vector3(0.0, 0.65, 0.0))
	return root


# The Tusk mount, 0.44 wide, hung on a wall like the Antler mount: a plank shield under a dark top bar, two boar tusks curving out and up from a
# hide-bound root between them.
static func tusk_mount() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var ivory: StandardMaterial3D = _tone_mat(Color(0.88, 0.84, 0.72))
	_box(root, Vector3(0.36, 0.28, 0.04), Vector3(0.0, 1.9, 0.02), _planks)
	_box(root, Vector3(0.4, 0.04, 0.05), Vector3(0.0, 2.06, 0.022), _frame)

	for s in [-1.0, 1.0]:
		var at: Array = [Vector3(s * 0.04, 1.84, 0.06), Vector3(s * 0.13, 1.83, 0.1), Vector3(s * 0.19, 1.91, 0.12), Vector3(s * 0.17, 2.01, 0.12)]
		for k in 3:
			_rod(root, at[k], at[k + 1], 0.04 - 0.01 * float(k), ivory)

	_box(root, Vector3(0.12, 0.06, 0.06), Vector3(0.0, 1.84, 0.06), _tone_mat(Color(0.5, 0.35, 0.22)))   # the binding
	return root


# The Clay bloomery, 1.2 x 1.2: a clay shaft furnace narrowing to a sooted mouth on a stone footing, a clay tuyere at the -X side with a hide bellows
# behind it, the tapping arch at the front with slag run out before it, and a heap of charcoal at the +X front corner.
static func clay_bloomery() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_cyl(root, 0.46, 0.14, Vector3(0.0, 0.07, 0.0), _stone, 8)                            # the footing
	_cyl(root, 0.4, 1.2, Vector3(0.0, 0.74, 0.0), _clay, 10, 0.24)                         # the shaft
	_cyl(root, 0.26, 0.06, Vector3(0.0, 1.37, 0.0), _pot, 8, 0.24)                         # its sooted mouth
	_cyl(root, 0.05, 0.3, Vector3(-0.47, 0.3, 0.0), _clay, 6).rotation = Vector3(0.0, 0.0, PI * 0.5)   # the tuyere
	_box(root, Vector3(0.2, 0.18, 0.3), Vector3(-0.48, 0.12, 0.0), _tone_mat(Color(0.5, 0.35, 0.22)))   # the bellows
	_box(root, Vector3(0.24, 0.24, 0.06), Vector3(0.0, 0.26, 0.37), _pot)                  # the tapping arch
	_box(root, Vector3(0.32, 0.05, 0.2), Vector3(0.0, 0.025, 0.52), _tone_mat(Color(0.16, 0.14, 0.13)))   # slag run out of it
	_dome(root, 0.2, Vector3(0.36, 0.0, 0.36), Vector3(1.0, 0.7, 1.0), _tone_mat(Color(0.1, 0.09, 0.09)), 6, 2)   # charcoal
	_solid(root, Vector3(1.0, 1.4, 1.0), Vector3(0.0, 0.7, 0.0))
	return root


# The Stonecutter's bench, 2.0 x 1.0: a thick stone slab on two stone blocks, a block being squared on it with a chisel and mallet beside it and a set
# square laid flat, finished blocks stacked underneath and chips on the ground at the front.
static func stonecutters_bench() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(1.9, 0.2, 0.9), Vector3(0.0, 0.7, 0.0), _stone)                    # the slab

	for x in [-0.65, 0.65]:
		_box(root, Vector3(0.45, 0.6, 0.8), Vector3(x, 0.3, 0.0), _stone)

	_box(root, Vector3(0.5, 0.3, 0.36), Vector3(0.05, 0.95, 0.0), _flag)                  # the block being squared
	_box(root, Vector3(0.3, 0.2, 0.3), Vector3(-0.58, 0.9, -0.12), _flag)                 # a finished one
	_box_rot(root, Vector3(0.2, 0.025, 0.025), Vector3(0.48, 0.82, 0.22), Vector3(0.0, 0.5, 0.0), _iron_mat())   # the chisel
	_box_rot(root, Vector3(0.03, 0.03, 0.3), Vector3(0.62, 0.83, -0.05), Vector3(0.0, 0.3, 0.0), _frame)        # the mallet's handle
	_box_rot(root, Vector3(0.16, 0.11, 0.11), Vector3(0.66, 0.855, -0.2), Vector3(0.0, 0.3, 0.0), _planks)      # and its head
	_box(root, Vector3(0.3, 0.012, 0.03), Vector3(-0.3, 0.806, 0.3), _iron_mat())         # the set square
	_box(root, Vector3(0.03, 0.012, 0.2), Vector3(-0.44, 0.806, 0.21), _iron_mat())

	for x in [-0.2, 0.2]:
		_box(root, Vector3(0.36, 0.2, 0.3), Vector3(x, 0.1, 0.0), _flag)                  # finished blocks underneath

	_box(root, Vector3(0.36, 0.2, 0.3), Vector3(0.0, 0.3, 0.0), _flag)

	for k in 4:
		_box_rot(root, Vector3(0.07, 0.04, 0.06), Vector3(-0.3 + 0.2 * float(k), 0.02, 0.44), Vector3(0.0, 0.7 * float(k), 0.0), _stone)   # chips

	_solid(root, Vector3(2.0, 0.8, 1.0), Vector3(0.0, 0.4, 0.0))
	return root


# --- Traps (item system, Jamie's #941 and Steve's #944, 10 Nov 2026): the set pieces fish_trap_set and bird_trap_set, placed from their kits
# (fish_trap, bird_trap) like the snare. Free-placed, standing on y = 0, not solid.

# The Fish trap, 0.8 x 0.5 and 0.4 high, set on the bed in 0.3 m of water or more: a cone of woven sticks lying along X with its wide mouth at +X
# (the funnel inside it dark) and its narrow tail at -X tied off, two hoops round it, and two stakes either side holding it against the current
# with a cord from one of them. The Good and Quality fish traps (Dave 5 Dec 2026, R-FISH-GEAR-TIERS) are the same trap drawn `grow` times as big in
# darker wood (`tone` 1 and 2); the Quality one has a ballast stone under its tail. The look's size lives one level down, like the Stick trap's.
static func fish_trap(grow: float = 1.0, tone: int = 0) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var wicker: StandardMaterial3D = _tone_mat([Color(0.56, 0.43, 0.25), Color(0.44, 0.32, 0.18), Color(0.3, 0.2, 0.12)][tone])
	var band: StandardMaterial3D = _tone_mat([Color(0.4, 0.29, 0.16), Color(0.32, 0.22, 0.12), Color(0.22, 0.15, 0.09)][tone])
	var cone: Node3D = Node3D.new()
	cone.position = Vector3(0.0, 0.13, 0.0)
	cone.rotation = Vector3(0.0, 0.0, 0.22)                                                         # tipped so the cone's underside lies on the bed
	root.add_child(cone)
	_cyl(cone, 0.06, 0.62, Vector3.ZERO, wicker, 8, 0.2).rotation = Vector3(0.0, 0.0, -PI * 0.5)    # the cone, wide end at +X
	_cyl(cone, 0.05, 0.18, Vector3(0.23, 0.0, 0.0), _pot, 8, 0.14).rotation = Vector3(0.0, 0.0, -PI * 0.5)   # the funnel in its mouth
	_cyl(cone, 0.07, 0.04, Vector3(-0.32, 0.0, 0.0), band, 6).rotation = Vector3(0.0, 0.0, -PI * 0.5)      # the tie at the tail

	for at in [[-0.1, 0.112], [0.15, 0.168]]:
		_cyl(cone, float(at[1]), 0.035, Vector3(float(at[0]), 0.0, 0.0), band, 8).rotation = Vector3(0.0, 0.0, -PI * 0.5)   # the hoops

	for x in [-0.2, 0.2]:
		_cyl(root, 0.022, 0.42, Vector3(x, 0.21, 0.21), _log, 4)                                    # the stakes
	_rod(root, Vector3(-0.2, 0.38, 0.21), Vector3(-0.08, 0.2, 0.1), 0.012, _frame)                   # the cord

	if tone >= 2:
		_box(root, Vector3(0.12, 0.05, 0.2), Vector3(-0.3, 0.025, 0.0), _tone_mat(Color(0.46, 0.45, 0.42)))   # the ballast stone under its tail (one box: the 300 triangle cap)

	if grow == 1.0:
		return root

	root.scale = Vector3.ONE * grow   # about y = 0, so it still stands on the bed
	var holder: Node3D = Node3D.new()
	holder.add_child(root)
	return holder


# The rope and float of a trap on a rope (R-FISH-TRAP-ROPE, Dave 14 Dec 2026: "lowered with a rope and have a float"), as a creel is worked: a
# rope from the trap's top straight up `rope_m` to a round cork float on the surface, a short marker stick standing out of it so it is seen
# from the shore. Drawn in the trap's own frame (inventory_view adds it to the placed trap); about 60 triangles. Named TrapFloat.
static func trap_float(rope_m: float) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	root.name = "TrapFloat"
	var cork: StandardMaterial3D = _tone_mat(Color(0.72, 0.56, 0.32))
	var top: float = maxf(rope_m, 0.5)
	_rod(root, Vector3(0.0, 0.35, 0.0), Vector3(0.0, top - 0.04, 0.0), 0.012, _frame)   # the rope
	_cyl(root, 0.14, 0.12, Vector3(0.0, top, 0.0), cork, 8)                                 # the float, half under the surface
	_cyl(root, 0.015, 0.45, Vector3(0.0, top + 0.26, 0.0), _log, 4)                         # the marker stick
	return root


# The Quality fish trap with `rope_m` of rope up to its float, for the look rig (look_table quality_fish_trap_rope): a picture of the float.
static func fish_trap_on_rope(rope_m: float) -> Node3D:
	var root: Node3D = fish_trap(1.5, 2)
	root.add_child(trap_float(rope_m))
	return root


# A River net (R-FISH-RIVER-NET, QA #125): 4 m of twine net hung from a float line between two stakes driven into the bed, its foot weighted
# down. The mesh is one dark panel (the net seen from a few metres), the float line, a row of cork floats and the two stakes. About 350 triangles.
static func river_net() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var twine: StandardMaterial3D = _tone_mat(Color(0.42, 0.38, 0.3))
	var cork: StandardMaterial3D = _tone_mat(Color(0.7, 0.55, 0.32))

	for x in [-1.95, 1.95]:
		_cyl(root, 0.035, 1.3, Vector3(x, 0.65, 0.0), _log, 5)                                     # the stakes
	_box(root, Vector3(3.8, 0.7, 0.02), Vector3(0.0, 0.55, 0.0), twine)                           # the net
	_rod(root, Vector3(-1.95, 0.92, 0.0), Vector3(1.95, 0.92, 0.0), 0.012, _frame)               # the float line
	_rod(root, Vector3(-1.95, 0.2, 0.0), Vector3(1.95, 0.2, 0.0), 0.015, _frame)                 # the weighted foot line

	for k in 7:
		_cyl(root, 0.04, 0.06, Vector3(-1.5 + 0.5 * float(k), 0.92, 0.0), cork, 6).rotation = Vector3(PI * 0.5, 0.0, 0.0)   # the floats
	return root


# The Bird trap, 0.6 x 0.6 and 0.35 high: a square cage of sticks laid log-cabin fashion and lashed, two sticks across its top, its back edge on the
# ground and its front edge propped up on a figure-4 trigger, a little heap of grain under it for the bait.
# Dave 1 Dec 2026: "the bird trap looks good but scale it up 100% just for looks". Only the drawing: footprint, gap and catch numbers are unchanged.
const BIRD_TRAP_LOOK_SCALE := 2.0


static func bird_trap() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var cage: Node3D = Node3D.new()
	cage.position = Vector3(0.0, 0.0, -0.25)
	cage.rotation = Vector3(-0.3, 0.0, 0.0)                                                         # its front raised on the trigger
	root.add_child(cage)

	for k in 4:
		var half: float = 0.25 - 0.02 * float(k)
		var y: float = 0.02 + 0.06 * float(k)
		for z in [0.25 - half, 0.25 + half]:
			_box(cage, Vector3(half * 2.0 + 0.04, 0.035, 0.035), Vector3(0.0, y, z), _log)
		for x in [-half, half]:
			_box(cage, Vector3(0.035, 0.035, half * 2.0 + 0.04), Vector3(x, y + 0.035, 0.25), _log)

	for x in [-0.08, 0.08]:
		_box(cage, Vector3(0.035, 0.035, 0.4), Vector3(x, 0.235, 0.25), _log)                     # the top

	_rod(root, Vector3(0.0, 0.0, 0.2), Vector3(0.0, 0.15, 0.2), 0.025, _frame)                      # the trigger's upright
	_rod(root, Vector3(-0.12, 0.04, 0.24), Vector3(0.06, 0.16, 0.18), 0.02, _frame)                 # its diagonal
	_rod(root, Vector3(0.0, 0.1, 0.2), Vector3(0.0, 0.09, 0.0), 0.02, _frame)                       # its bait stick, into the cage
	_dome(root, 0.07, Vector3(0.0, 0.0, 0.0), Vector3(1.0, 0.5, 1.0), _tone_mat(Color(0.82, 0.68, 0.36)), 6, 2)   # the grain
	root.scale = Vector3.ONE * BIRD_TRAP_LOOK_SCALE   # about y = 0, so it still stands on the ground; the caught bird lies at the trap's spot, under the cage
	var holder: Node3D = Node3D.new()                 # the caller may set the returned node's own scale; the look's size lives one level down
	holder.add_child(root)
	return holder


# The Pit trap (Dave 30 Nov 2026), 1.6 x 1.6, its y 0 the hole's rim: sticks laid across the hole one way and then the other, their ends on
# the ground either side, and a mat of dead leaves over them in a few low heaps, so from a step away it reads as forest litter. `wide`: the
# Large (3 m) and Huge (5.5 m) pit traps (Dave 3 Dec 2026) are the same cover stretched across, as thin as the small one (a spiked pit's
# stakes are under it, out of sight).
static func pit_trap(wide: float = 1.6) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var leaf: StandardMaterial3D = _tone_mat(Color(0.42, 0.34, 0.2))
	var leaf_dark: StandardMaterial3D = _tone_mat(Color(0.33, 0.3, 0.17))

	for k in 5:
		_box(root, Vector3(1.9, 0.04, 0.04), Vector3(0.0, 0.02, -0.6 + 0.3 * float(k)), _log)        # the sticks across
	for k in 4:
		_box(root, Vector3(0.035, 0.035, 1.8), Vector3(-0.54 + 0.36 * float(k), 0.055, 0.0), _log)   # and over them the other way

	_box(root, Vector3(1.5, 0.03, 1.5), Vector3(0.0, 0.085, 0.0), leaf)                            # the leaf mat
	for at in [Vector3(-0.4, 0.09, -0.35), Vector3(0.35, 0.09, -0.2), Vector3(0.05, 0.09, 0.4), Vector3(-0.3, 0.09, 0.3), Vector3(0.45, 0.09, 0.45)]:
		_dome(root, 0.3, at, Vector3(1.0, 0.18, 0.8), leaf_dark, 6, 2)                              # its heaps

	if wide > 1.6:
		root.scale = Vector3(wide / 1.6, 1.0, wide / 1.6)

	return root


# The Net trap (Dave 30 Nov 2026), 1.4 x 1.4: a square rope net, its four corners gathered to one rope that runs up out of it toward the branch
# it hangs from, a coil of spare rope by it. A caught animal hangs in the tree; the net piece stays drawn here. Drawn 1.5 m across, held a hand
# off the ground on five short pegs, its ropes 3.5 cm thick so it reads from a few steps away (Dave 3 Dec 2026: "almost in the ground and hard
# to see"; looks only, the footprint and what it catches unchanged).
const NET_LIFT_M := 0.12
static func net_trap() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var rope: StandardMaterial3D = _tone_mat(Color(0.62, 0.53, 0.36))
	var half: float = 0.75
	var line: float = 0.035

	for at in [Vector3(-0.65, 0.0, -0.65), Vector3(0.65, 0.0, -0.65), Vector3(-0.65, 0.0, 0.65), Vector3(0.65, 0.0, 0.65), Vector3.ZERO]:
		_box(root, Vector3(0.05, NET_LIFT_M, 0.05), at + Vector3(0.0, NET_LIFT_M * 0.5, 0.0), _frame)   # the pegs it rests on (boxes: under the 420-triangle cap)

	for k in 7:
		var at: float = -half + 0.25 * float(k)
		_box(root, Vector3(half * 2.0, line, line), Vector3(0.0, NET_LIFT_M + line * 0.5, at), rope)            # the mesh one way
		_box(root, Vector3(line, line, half * 2.0), Vector3(at, NET_LIFT_M + line * 1.5, 0.0), rope)            # and over it the other

	_rod(root, Vector3(half, NET_LIFT_M + line, half), Vector3(0.0, 1.6, 0.0), 0.025, rope)        # the lift rope, from a corner up to the branch
	_cyl(root, 0.14, 0.07, Vector3(0.95, 0.035, 0.4), rope, 10)                                    # the coil
	return root


# The Iron - Anvil (#950), 0.6 x 0.4: the add-on beside the Brick - Forge for steel. The forges' anvil (building_look.gd _anvil: a foot, a waist,
# the face with its horn to +X and the heel block) on a log stump bound with two iron bands, a hammer laid across the face.
static func iron_anvil() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var warm: StandardMaterial3D = _tone_mat(Color(0.32, 0.27, 0.24))
	_cyl(root, 0.19, 0.5, Vector3(0.0, 0.25, 0.0), _log, 8)                                       # the stump
	_cyl(root, 0.2, 0.04, Vector3(0.0, 0.1, 0.0), _iron_mat(), 8)                                 # its bands
	_cyl(root, 0.2, 0.04, Vector3(0.0, 0.42, 0.0), _iron_mat(), 8)
	_box(root, Vector3(0.34, 0.06, 0.2), Vector3(-0.08, 0.54, 0.0), _iron_mat())                  # the anvil's foot
	_box(root, Vector3(0.18, 0.1, 0.13), Vector3(-0.08, 0.62, 0.0), warm)                         # its waist
	_box(root, Vector3(0.42, 0.09, 0.17), Vector3(-0.08, 0.71, 0.0), _iron_mat())                 # its face
	_cyl(root, 0.075, 0.22, Vector3(0.23, 0.71, 0.0), _iron_mat(), 6, 0.015).rotation = Vector3(0.0, 0.0, -PI * 0.5)   # the horn
	_box(root, Vector3(0.06, 0.07, 0.15), Vector3(-0.31, 0.71, 0.0), warm)                        # the heel
	_box_rot(root, Vector3(0.3, 0.025, 0.025), Vector3(-0.1, 0.77, 0.04), Vector3(0.0, 0.5, 0.0), _frame)    # the hammer's handle
	_box_rot(root, Vector3(0.05, 0.05, 0.11), Vector3(0.02, 0.78, -0.03), Vector3(0.0, 0.5, 0.0), _iron_mat())   # and its head
	_solid(root, Vector3(0.6, 0.76, 0.4), Vector3(0.0, 0.38, 0.0))
	return root


# The Preserving jar (#955), 0.5 x 0.5: a squat wide-mouthed crock, not the tall narrow Storage jar: a broad belly, a thick rim with a dark
# water-seal groove, a wooden lid on it with a knob, and two lug handles.
static func preserving_jar() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_cyl(root, 0.16, 0.22, Vector3(0.0, 0.11, 0.0), _clay, 10, 0.22)                    # the belly
	_cyl(root, 0.22, 0.14, Vector3(0.0, 0.29, 0.0), _clay, 10, 0.19)                    # the shoulder, barely narrowing to the wide mouth
	_cyl(root, 0.205, 0.05, Vector3(0.0, 0.385, 0.0), _pot, 10)                         # the rim and its water-seal groove
	_dome(root, 0.17, Vector3(0.0, 0.41, 0.0), Vector3(1.0, 0.35, 1.0), _planks, 10, 2)   # the wooden lid
	_box(root, Vector3(0.06, 0.05, 0.06), Vector3(0.0, 0.48, 0.0), _frame)               # its knob
	_box(root, Vector3(0.05, 0.05, 0.08), Vector3(-0.215, 0.3, 0.0), _clay)             # the lug handles
	_box(root, Vector3(0.05, 0.05, 0.08), Vector3(0.215, 0.3, 0.0), _clay)
	_solid(root, Vector3(0.44, 0.48, 0.44), Vector3(0.0, 0.24, 0.0))
	return root


# The Root cellar (#955), 2.0 x 2.0: a low turfed mound with a ring of kerb stones round its foot, and high on its front slope a stone-lined
# opening under a plank hatch, two battens and an iron pull across it. The stone collar is deep, its foot sunk into the mound, so no edge hangs
# over the slope (laptop picture check, 30 Nov 2026); its top stands at least 3 cm over the mound's facets, at most about 14 cm on the downhill side.
static func root_cellar() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var tilt: float = 0.2                                                               # the hatch leans with the slope just in front of the top
	var up: Vector3 = Vector3(0.0, cos(tilt), sin(tilt))                                # out of the hatch
	var down: Vector3 = Vector3(0.0, -sin(tilt), cos(tilt))                             # down the slope
	var top: Vector3 = Vector3(0.0, 0.467, 0.3)                                         # the middle of the collar's top face
	var turn: Vector3 = Vector3(tilt, 0.0, 0.0)
	_dome(root, 0.95, Vector3(0.0, 0.0, 0.0), Vector3(1.0, 0.5, 1.0), _tone_mat(Color(0.4, 0.44, 0.26)), 12, 4)   # the turfed mound

	for i in 6:
		var a: float = TAU * (float(i) + 0.5) / 6.0
		_box_rot(root, Vector3(0.34, 0.2, 0.22), Vector3(cos(a) * 0.84, 0.1, sin(a) * 0.84), Vector3(0.0, -a + PI * 0.5, 0.0), _stone)   # a kerb stone

	_box_rot(root, Vector3(0.76, 0.22, 0.7), top - up * 0.11, turn, _stone)              # the stone collar round the opening
	_box_rot(root, Vector3(0.6, 0.05, 0.55), top + up * 0.025, turn, _planks)           # the plank hatch
	_box_rot(root, Vector3(0.07, 0.03, 0.5), top + up * 0.065 + Vector3(-0.18, 0.0, 0.0), turn, _frame)   # its battens
	_box_rot(root, Vector3(0.07, 0.03, 0.5), top + up * 0.065 + Vector3(0.18, 0.0, 0.0), turn, _frame)
	_box_rot(root, Vector3(0.14, 0.04, 0.04), top + up * 0.07 + down * 0.16, turn, _iron_mat())   # the iron pull, on the hatch's downhill end
	_solid(root, Vector3(1.8, 0.46, 1.8), Vector3(0.0, 0.23, 0.0))
	return root


# The Log - Shelf (B3b, progression: the Log tier), 1.2 x 0.3 x 1.2, its back at -Z: two round log uprights with three split-log shelves lashed
# across them, the lashing a twine wrap under each shelf end.
static func log_shelf() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for x in [-0.52, 0.52]:
		_cyl(root, 0.06, 1.2, Vector3(x, 0.6, -0.08), _log, 6)                                  # the uprights

	for y in [0.2, 0.6, 1.0]:
		_box(root, Vector3(1.2, 0.07, 0.28), Vector3(0.0, y, 0.0), _log)                        # a split-log shelf
		for x in [-0.52, 0.52]:
			_cyl(root, 0.075, 0.05, Vector3(x, y - 0.05, -0.08), _frame, 5)                       # its lashing

	_solid(root, Vector3(1.2, 1.2, 0.3), Vector3(0.0, 0.6, 0.0))
	return root


# The Iron - Chest (B3b, item system: the iron age), 1.0 x 0.6: dark planks under iron, not the Wooden - Chest with straps: an iron plate over
# the whole lid, three straps over it and down the sides, a band round the body, iron corners, and a big lock plate with its hasp at the front (+Z).
static func iron_chest() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var dark: StandardMaterial3D = _tone_mat(Color(0.3, 0.2, 0.13))
	_box(root, Vector3(0.98, 0.44, 0.58), Vector3(0.0, 0.22, 0.0), dark)
	_box(root, Vector3(0.98, 0.12, 0.58), Vector3(0.0, 0.5, 0.0), dark)                       # the lid
	_box(root, Vector3(1.0, 0.04, 0.6), Vector3(0.0, 0.58, 0.0), _iron_mat())                # its iron plate
	_box(root, Vector3(1.0, 0.02, 0.6), Vector3(0.0, 0.44, 0.0), _iron_mat())                # the lid's seam

	for x in [-0.36, 0.0, 0.36]:
		_box(root, Vector3(0.07, 0.56, 0.6), Vector3(x, 0.28, 0.0), _iron_mat())              # straps over the top and down the sides

	_box(root, Vector3(1.0, 0.06, 0.6), Vector3(0.0, 0.2, 0.0), _iron_mat())                 # the band round the body

	for x in [-0.475, 0.475]:
		for z in [-0.275, 0.275]:
			_box(root, Vector3(0.05, 0.6, 0.05), Vector3(x, 0.3, z), _iron_mat())               # corners

	_box(root, Vector3(0.2, 0.16, 0.02), Vector3(0.0, 0.34, 0.305), _iron_mat())              # the lock plate
	_box(root, Vector3(0.06, 0.12, 0.03), Vector3(0.0, 0.45, 0.31), dark)                     # the hasp
	_solid(root, Vector3(1.0, 0.6, 0.6), Vector3(0.0, 0.3, 0.0))
	return root


# --- Engineered and Fortified (seven-tier ladder, Dave 10 Nov 2026): one cast-concrete model; Fortified adds iron bands. Engineered is a building tier
# (foundation, wall, doorway, window, pillar, stairs, ceiling; its roof is clay tile, not concrete); Fortified is defensive (foundation, wall, doorway, gate,
# pillar, wall top). Footprints copy the Superior twins; Fortified walls are 0.3 m deep and its pillar 0.6 m.

# Iron bands round a box of `size` centred at `at`: one band per height in `ys`, each a hand proud of the face.
static func _iron_bands(root: Node3D, size: Vector3, at: Vector3, ys: Array) -> void:
	for y in ys:
		_box(root, Vector3(size.x + 0.04, 0.09, size.z + 0.04), Vector3(at.x, float(y), at.z), _iron_mat())


# Bolt heads on a band at height `y`: one on each face of the band (its surface at z = -face and +face, the heads standing 0.02 proud) at every x in `xs`.
# `turned` puts them on the x faces instead (xs are then z).
static func _bolts(root: Node3D, xs: Array, y: float, face: float, turned: bool = false) -> void:
	var dark: StandardMaterial3D = _tone_mat(Color(0.16, 0.16, 0.17))

	for x in xs:
		for side in [-1.0, 1.0]:
			if turned:
				_box(root, Vector3(0.04, 0.07, 0.07), Vector3(side * face, y, float(x)), dark)
			else:
				_box(root, Vector3(0.07, 0.07, 0.04), Vector3(float(x), y, side * face), dark)


# A concrete foundation, 4 x 4 m, top 0.3 m up and 2 m deep like every foundation: a cast block on a wider footing at the ground line, a chamfered top edge
# and the slab's cast joints. Banded (Fortified): a second footing step, iron bands round it with bolt heads along the top one, and iron angle plates down
# the four corners.
static func concrete_foundation(banded: bool = false) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(4.0, 2.0, 4.0), Vector3(0.0, -0.7, 0.0), _concrete)
	_box(root, Vector3(4.12, 1.7, 4.12), Vector3(0.0, -0.85, 0.0), _concrete)          # the footing, from the ground line down to the body's foot: no ledge to read as a gap on a slope
	_box(root, Vector3(4.04, 0.05, 4.04), Vector3(0.0, 0.28, 0.0), _flag)              # the chamfered top edge
	_box(root, Vector3(4.0, 0.01, 0.03), Vector3(0.0, 0.306, 0.0), _pot)              # the cast joints
	_box(root, Vector3(0.03, 0.01, 4.0), Vector3(0.0, 0.306, 0.0), _pot)

	if banded:
		_iron_bands(root, Vector3(4.12, 0.0, 4.12), Vector3.ZERO, [0.12])
		_box(root, Vector3(4.24, 1.5, 4.24), Vector3(0.0, -0.95, 0.0), _concrete)          # a second, wider footing step, battered out and running down to the body's foot
		_iron_bands(root, Vector3(4.24, 0.0, 4.24), Vector3.ZERO, [-0.5])                   # the lower band rides the wider step
		_bolts(root, [-1.2, 0.0, 1.2], 0.12, 2.08)
		_bolts(root, [-1.2, 0.0, 1.2], 0.12, 2.08, true)

		for x in [-2.04, 2.04]:
			for z in [-2.04, 2.04]:
				_box(root, Vector3(0.16, 0.6, 0.16), Vector3(x, 0.0, z), _iron_mat())   # angle plates on the corners

	_solid(root, Vector3(4.0, 2.0, 4.0), Vector3(0.0, -0.7, 0.0))
	return root


# A concrete wall, 2 m wide and 2.4 m high (0.25 m thick; banded 0.3): the cast body with two board-form tie lines across it and a cast coping on top.
# Banded (Fortified): thicker, a plinth course at the foot, two iron bands across both faces bolted through, and an iron strap up each end.
static func concrete_wall(banded: bool = false) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var thick: float = 0.3 if banded else 0.25
	_box(root, Vector3(2.0, 2.3, thick), Vector3(0.0, 1.15, 0.0), _concrete)

	for y in [0.78, 1.54]:
		_box(root, Vector3(2.0, 0.02, thick + 0.01), Vector3(0.0, y, 0.0), _pot)           # board-form tie lines

	_box(root, Vector3(2.04, 0.1, thick + 0.08), Vector3(0.0, 2.35, 0.0), _flag)          # the coping

	if banded:
		_iron_bands(root, Vector3(2.0, 0.0, thick), Vector3.ZERO, [0.5, 1.9])
		_box(root, Vector3(2.0, 0.2, thick + 0.04), Vector3(0.0, 0.1, 0.0), _flag)                # a heavier plinth course at the foot

		for x in [-0.94, 0.94]:
			_box(root, Vector3(0.1, 2.3, thick + 0.04), Vector3(x, 1.15, 0.0), _iron_mat())   # end straps

		for y in [0.5, 1.9]:
			_bolts(root, [-0.6, 0.0, 0.6], y, thick * 0.5 + 0.02)

	_solid(root, Vector3(2.0, 2.4, thick), Vector3(0.0, 1.2, 0.0))
	return root


# A concrete wall with a gap from `low` to `high` (a doorway from 0, a window from 0.9): the cast sides, a cast lintel over the gap (and a sill under a window), the coping.
# An empty frame (BUGLIST-002). Banded (Fortified), the gap is framed in iron and the bolted bands run either side of it. `opening` is the doorway's (a window is single); an
# arched doorway has a cast arch ring (banded: with an iron band riding it) and the wall steps between the curve and the corners.
static func concrete_gap(banded: bool, low: float, high: float, opening: String = "single") -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var thick: float = 0.3 if banded else 0.25
	var gap: float = _gap_of(opening)
	var half: float = gap * 0.5
	var arched: bool = _is_arched(opening)
	var top: float = ARCH_SPRING if arched else high
	var over: float = ARCH_CROWN if arched else high

	for s in [-1.0, 1.0]:
		_box(root, Vector3(half, 2.3, thick), Vector3(s * gap * 0.75, 1.15, 0.0), _concrete)

	_box(root, Vector3(gap, 2.3 - over, thick), Vector3(0.0, (over + 2.3) * 0.5, 0.0), _concrete)

	if not arched:
		_box(root, Vector3(gap + 0.2, 0.18, thick + 0.04), Vector3(0.0, high + 0.09, 0.0), _flag)      # the cast lintel

	if low > 0.0:
		_box(root, Vector3(gap, low, thick), Vector3(0.0, low * 0.5, 0.0), _concrete)
		_box(root, Vector3(gap + 0.16, 0.06, thick + 0.1), Vector3(0.0, low - 0.03, 0.0), _flag)  # the sill

	_box(root, Vector3(gap * 2.0 + 0.04, 0.1, thick + 0.08), Vector3(0.0, 2.35, 0.0), _flag)

	if banded:
		for s in [-1.0, 1.0]:
			_iron_bands(root, Vector3(half, 0.0, thick), Vector3(s * gap * 0.75, 0.0, 0.0), [0.5, 1.9])
			_box(root, Vector3(0.05, top, thick + 0.04), Vector3(s * (half + 0.02), top * 0.5, 0.0), _iron_mat())   # the iron frame round the gap

		for y in [0.5, 1.9]:
			_bolts(root, [-gap * 0.75, gap * 0.75], y, thick * 0.5 + 0.02)

	if arched:
		_arch_steps(root, gap, ARCH_FILL, thick - 0.02, _concrete)
		_arch_ring(root, gap, 9 if gap < 1.5 else 11, 0.18, 0.045, thick + 0.04, _flag, _flag)

		if banded:
			_arch_ring(root, gap, 9 if gap < 1.5 else 11, 0.06, 0.045, thick + 0.08, _iron_mat(), _iron_mat())     # the iron band riding the arch

	if low > 0.0:
		_gap_solids(root, low, high, thick)
	else:
		_frame_solids(root, opening, thick)

	return root


static func concrete_frame(banded: bool, opening: String = "single") -> Node3D:
	return concrete_gap(banded, 0.0, 2.0, opening)


static func engineered_window() -> Node3D:
	return concrete_gap(false, 0.9, 1.7)


# A concrete pillar, 2.6 m: a square cast column on a wider footing with a cap (0.5 m square; banded 0.6 m, with three iron bands, a bolt head on every face).
static func concrete_pillar(banded: bool = false) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var w: float = 0.6 if banded else 0.5
	_box(root, Vector3(w, 0.2, w), Vector3(0.0, 0.1, 0.0), _flag)
	_box(root, Vector3(w - 0.1, 2.26, w - 0.1), Vector3(0.0, 1.33, 0.0), _concrete)
	_box(root, Vector3(w, 0.14, w), Vector3(0.0, 2.53, 0.0), _flag)

	if banded:
		_iron_bands(root, Vector3(w - 0.1, 0.0, w - 0.1), Vector3.ZERO, [0.6, 1.3, 2.0])

		for y in [0.6, 1.3, 2.0]:
			_bolts(root, [0.0], y, (w - 0.06) * 0.5)
			_bolts(root, [0.0], y, (w - 0.06) * 0.5, true)

	_solid(root, Vector3(w, 2.6, w), Vector3(0.0, 1.3, 0.0))
	return root


# The Fortified - Gate, 2.0 x 0.3: two banded concrete piers 2.4 m high, bolted through the upper band, joined by a cast lintel, and between them a heavy plank leaf bound in iron
# (three bands, two stiles and a diagonal brace, both faces), hung on two iron pintles on the -X pier. Shut it closes the gap; open it stands swung out
# to +Z.
static func fortified_gate(open: bool = false) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for x in [-0.8, 0.8]:
		_box(root, Vector3(0.36, 2.4, 0.3), Vector3(x, 1.2, 0.0), _concrete)
		_iron_bands(root, Vector3(0.32, 0.0, 0.3), Vector3(x, 0.0, 0.0), [0.5, 1.9])

		_bolts(root, [x], 1.9, 0.17)

	_box(root, Vector3(2.0, 0.24, 0.3), Vector3(0.0, 2.52, 0.0), _concrete)                     # the cast lintel over the gateway
	_box(root, Vector3(2.04, 0.08, 0.34), Vector3(0.0, 2.68, 0.0), _flag)                       # its coping
	_iron_bands(root, Vector3(2.0, 0.0, 0.3), Vector3.ZERO, [2.5])

	for y in [0.4, 1.8]:
		_box(root, Vector3(0.08, 0.08, 0.1), Vector3(-0.6, y, 0.0), _iron_mat())                # the pintles

	var w: float = 1.22
	var hinge: Node3D = Node3D.new()
	hinge.position = Vector3(-w * 0.5, 0.0, 0.0)
	root.add_child(hinge)
	var leaf: Node3D = Node3D.new()
	leaf.position = Vector3(w * 0.5, 0.0, 0.0)
	hinge.add_child(leaf)
	_box(leaf, Vector3(w, 2.2, 0.1), Vector3(0.0, 1.12, 0.0), _planks)

	for y in [0.35, 1.12, 1.9]:
		_box(leaf, Vector3(w, 0.1, 0.14), Vector3(0.0, y, 0.0), _iron_mat())                # the iron bands across the leaf

	for x in [-0.5, 0.5]:
		_box(leaf, Vector3(0.09, 2.2, 0.13), Vector3(x, 1.12, 0.0), _iron_mat())             # the stiles

	_box_rot(leaf, Vector3(0.08, 1.0, 0.12), Vector3(0.0, 0.74, 0.0), Vector3(0.0, 0.0, -1.0), _iron_mat())   # the brace between the lower bands
	_solid(leaf, Vector3(w, 2.2, 0.1), Vector3(0.0, 1.12, 0.0))

	for side in [-0.8, 0.8]:
		_solid(root, Vector3(0.36, 2.4, 0.3), Vector3(side, 1.2, 0.0))

	_solid(root, Vector3(2.0, 0.24, 0.3), Vector3(0.0, 2.52, 0.0))

	if open:
		hinge.rotation = Vector3(0.0, -PI * 0.5, 0.0)

	return root


# The Fortified - Wall top (battlement), 2.0 x 0.4, 0.8 m: a banded, bolted concrete parapet course with a string course along its foot, and on it two
# merlons 0.6 m wide with an arrow slit through each and a capping slab. The rhythm is one merlon and one crenel every metre, half a crenel at each end,
# so wall tops side by side keep the same rhythm across the joint. Set on top of a wall (for now placed like a fence; a wall-top snap is Steve's).
static func fortified_wall_top() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(2.0, 0.3, 0.4), Vector3(0.0, 0.15, 0.0), _concrete)
	_box(root, Vector3(2.0, 0.06, 0.4), Vector3(0.0, 0.03, 0.0), _flag)                       # the string course along the foot

	for x in [-0.5, 0.5]:
		_box(root, Vector3(0.6, 0.46, 0.36), Vector3(x, 0.53, 0.0), _concrete)                # a merlon
		_box(root, Vector3(0.64, 0.06, 0.4), Vector3(x, 0.77, 0.0), _flag)                    # its capping slab
		_box(root, Vector3(0.06, 0.28, 0.38), Vector3(x, 0.54, 0.0), _pot)                    # the arrow slit through it

	_iron_bands(root, Vector3(2.0, 0.0, 0.4), Vector3.ZERO, [0.2])
	_bolts(root, [-0.75, -0.25, 0.25, 0.75], 0.2, 0.22)
	_solid(root, Vector3(2.0, 0.3, 0.4), Vector3(0.0, 0.15, 0.0))

	for x in [-0.5, 0.5]:
		_solid(root, Vector3(0.6, 0.5, 0.36), Vector3(x, 0.55, 0.0))

	return root


# The Mixer (Engineered gate, 1.2 x 0.8): a plank mixing trough on four short legs, grey wet concrete in it, a long mixing hoe leaning in it, and a sack of
# lime powder beside it.
static func mixer() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for x in [-0.45, 0.45]:
		for z in [-0.2, 0.2]:
			_box(root, Vector3(0.07, 0.3, 0.07), Vector3(x - 0.1, 0.15, z), _frame)            # the legs

	_box(root, Vector3(1.0, 0.06, 0.6), Vector3(-0.1, 0.33, 0.0), _planks)                    # the trough's floor
	for z in [-0.28, 0.28]:
		_box(root, Vector3(1.0, 0.3, 0.04), Vector3(-0.1, 0.48, z), _planks)                 # its sides
	for x in [-0.58, 0.38]:
		_box(root, Vector3(0.04, 0.3, 0.6), Vector3(x, 0.48, 0.0), _planks)                  # and ends
	_box(root, Vector3(0.92, 0.04, 0.52), Vector3(-0.1, 0.52, 0.0), _concrete)               # the wet mix
	_box_rot(root, Vector3(1.0, 0.035, 0.035), Vector3(-0.05, 0.75, 0.05), Vector3(0.0, 0.3, 0.5), _frame)   # the hoe's handle
	_box_rot(root, Vector3(0.04, 0.12, 0.2), Vector3(-0.47, 0.56, 0.0), Vector3(0.0, 0.3, 0.0), _iron_mat())  # its blade, in the mix
	_cyl(root, 0.13, 0.36, Vector3(0.48, 0.18, 0.1), _tone_mat(Color(0.82, 0.8, 0.74)), 8, 0.09)   # the lime sack
	_solid(root, Vector3(1.0, 0.63, 0.6), Vector3(-0.1, 0.315, 0.0))
	return root


# --- C7 future placeholders (item system, 10 Nov 2026): looks ready before their rows, so each has its icon and a model when its system lands.
# Footprints are first guesses, written on each; the rows can change them.

# The Chicken coop, 1.6 x 1.2: a hen house on four short legs, a ridge roof over it, a little door at the front (+Z) and a slatted ramp down from it.
# One shape for every building tier (Dave 2 Dec 2026: "a chicken coop for each building tier"); `tier` picks the walls and the roof, `k` its
# floor (Dave 4 Dec 2026: bigger "by the math of bird numbers", R-ANIMAL-COOP-TIERS) and `h` its height (up to 1.5 times at Fortified).
static func chicken_coop(tier: String = "refined", k: float = 1.0, h: float = 1.0) -> Node3D:   # k, h: the tier's floor and height scale (structures.json coop)
	_tier_materials()
	var root: Node3D = Node3D.new()
	var walls: StandardMaterial3D = _planks
	var roof: StandardMaterial3D = _thatch
	var g: Vector3 = Vector3(k, h, k)   # the floor grows with the birds, the height only a little

	match tier:
		"crude":
			walls = _daub
		"rustic":
			walls = _logs
		"sturdy":
			walls = _stone
			roof = _slate
		"superior":
			walls = _bricks
			roof = _tile
		"engineered":
			walls = _concrete
			roof = _concrete
		"fortified":
			walls = _concrete
			roof = _slate

	for x in [-0.6, 0.6]:
		for z in [-0.4, 0.4]:
			_box(root, Vector3(0.08, 0.35, 0.08) * g, Vector3(x, 0.175, z) * g, _frame)                 # the legs

	_box(root, Vector3(1.4, 0.65, 1.0) * g, Vector3(0.0, 0.67, 0.0) * g, walls)                        # the house
	_box(root, Vector3(0.28, 0.32, 0.02) * g, Vector3(0.3, 0.58, 0.51) * g, _pot)                      # its door, dark inside

	for side in [-1.0, 1.0]:
		_box_rot(root, Vector3(1.6 * k, 0.12 * h, Vector2(0.585 * k, 0.42 * h).length()), Vector3(0.0, 1.17, side * 0.3) * g, Vector3(side * atan2(0.42 * h, 0.585 * k), 0.0, 0.0), roof)   # the roof, its pitch kept true when the height grows less than the floor

	_box(root, Vector3(1.62, 0.1, 0.12) * g, Vector3(0.0, 1.38, 0.0) * g, roof)                       # the ridge
	_box_rot(root, Vector3(0.24 * k, 0.03 * h, Vector2(0.454 * k, 0.423 * h).length()), Vector3(0.3, 0.216, 0.735) * g, Vector3(atan2(0.423 * h, 0.454 * k), 0.0, 0.0), _planks)    # the ramp: from the door sill (0.42 m up) down to the ground 0.45 m out in front

	if tier == "fortified":
		for x in [-0.5, 0.5]:
			_box(root, Vector3(0.05, 0.67, 1.02) * g, Vector3(x, 0.67, 0.0) * g, _iron_mat())    # the iron bands

	_solid(root, Vector3(1.4, 1.0, 1.0) * g, Vector3(0.0, 0.5, 0.0) * g)
	return root


# The Fodder trough, 1.6 x 0.5: a plank V trough on two trestle ends, hay heaped in it (named so no one takes it for the water troughs).
static func fodder_trough() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()

	for x in [-0.7, 0.7]:
		_box(root, Vector3(0.08, 0.4, 0.46), Vector3(x, 0.2, 0.0), _frame)                     # the trestle ends

	for side in [-1.0, 1.0]:
		_box_rot(root, Vector3(1.5, 0.3, 0.04), Vector3(0.0, 0.42, side * 0.11), Vector3(side * 0.6, 0.0, 0.0), _planks)    # the V sides

	_dome(root, 0.6, Vector3(0.0, 0.44, 0.0), Vector3(1.15, 0.22, 0.28), _thatch, 10, 3)        # the hay
	_solid(root, Vector3(1.5, 0.5, 0.46), Vector3(0.0, 0.25, 0.0))
	return root


# The Food bowl, 0.6 x 0.6 (Dave 2 Dec 2026: "some sort of a food bowl that you leave out for the foxes or the dogs"): a wide, shallow bowl
# hollowed from a log, sitting on the ground, a little food showing in it. Animals come to eat from it (server_taming.gd).
static func food_bowl() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_cyl(root, 0.2, 0.14, Vector3(0.0, 0.07, 0.0), _planks, 12, 0.28)                          # the bowl, wider at the rim
	_dome(root, 0.22, Vector3(0.0, 0.12, 0.0), Vector3(1.0, 0.25, 1.0), _thatch, 8, 2)          # the food in it
	_solid(root, Vector3(0.6, 0.15, 0.6), Vector3(0.0, 0.075, 0.0))
	return root


# The Large bowl, 0.6 x 0.6 (Dave 19 Dec 2026: "a sink can just be a bowl on a table ... scale up a bowl"): a wide wooden wash bowl on a table top,
# a little water standing in it. Not solid: it sits on the table.
static func large_bowl() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_cyl(root, 0.2, 0.16, Vector3(0.0, 0.08, 0.0), _planks, 14, 0.3)                           # the bowl, wider at the rim
	_cyl(root, 0.27, 0.015, Vector3(0.0, 0.12, 0.0), _still_water(), 14)                      # the water in it, below the rim
	return root


# The Tub, 1.4 x 0.8: a long coopered wooden bathtub with two iron hoops, water standing in it.
static func tub() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var body: MeshInstance3D = _cyl(root, 0.36, 0.55, Vector3(0.0, 0.275, 0.0), _planks, 12, 0.4)
	body.scale = Vector3(1.7, 1.0, 1.0)

	for y in [0.12, 0.45]:
		var hoop: MeshInstance3D = _cyl(root, 0.39 if y > 0.3 else 0.37, 0.05, Vector3(0.0, y, 0.0), _iron_mat(), 12)
		hoop.scale = Vector3(1.7, 1.0, 1.0)

	var water: MeshInstance3D = _cyl(root, 0.36, 0.02, Vector3(0.0, 0.55, 0.0), _still_water(), 12)   # level with the rim, so it shows
	water.scale = Vector3(1.7, 1.0, 1.0)
	_solid(root, Vector3(1.36, 0.55, 0.8), Vector3(0.0, 0.275, 0.0))
	return root


# The Sap tap, 0.3 x 0.3, set on a tree trunk (its back at Z = 0, the bark): a wooden spout driven in at 1.1 m and a small bucket hung on it to catch the
# sap. Not solid: it hangs on the tree.
static func sap_tap() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(0.04, 0.04, 0.2), Vector3(0.0, 1.1, 0.1), _frame)                         # the spout
	_box(root, Vector3(0.012, 0.18, 0.012), Vector3(0.0, 1.0, 0.19), _iron_mat())               # the bucket's hook
	_cyl(root, 0.1, 0.18, Vector3(0.0, 0.84, 0.17), _planks, 8, 0.12)                           # the bucket
	_cyl(root, 0.115, 0.025, Vector3(0.0, 0.88, 0.17), _frame, 8)                               # its hoop
	return root


# The Cheese press, 0.8 x 0.6: a plank base with a drip lip, two uprights and a crossbeam, a wooden screw down through the beam onto a follower board,
# a round cheese mould under it, and a long lever arm through the screw's head.
static func cheese_press() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box(root, Vector3(0.8, 0.12, 0.6), Vector3(0.0, 0.06, 0.0), _planks)                     # the base
	_box(root, Vector3(0.1, 0.04, 0.06), Vector3(0.0, 0.1, 0.3), _frame)                      # its drip lip

	for x in [-0.33, 0.33]:
		_box(root, Vector3(0.1, 1.2, 0.12), Vector3(x, 0.66, 0.0), _frame)                    # the uprights

	_box(root, Vector3(0.8, 0.14, 0.16), Vector3(0.0, 1.2, 0.0), _frame)                       # the crossbeam
	_cyl(root, 0.17, 0.2, Vector3(0.0, 0.22, 0.0), _planks, 10)                                 # the cheese mould
	_cyl(root, 0.16, 0.05, Vector3(0.0, 0.345, 0.0), _frame, 10)                                # the follower
	_cyl(root, 0.04, 0.95, Vector3(0.0, 0.85, 0.0), _planks, 8)                                 # the screw
	_box(root, Vector3(0.6, 0.04, 0.04), Vector3(0.0, 1.32, 0.0), _frame)                       # its lever
	_solid(root, Vector3(0.8, 1.3, 0.6), Vector3(0.0, 0.65, 0.0))
	return root


# The Spinning wheel, 1.0 x 0.5: a slanted bench on three legs, a spoked wheel standing on two posts at one end, the flyer and bobbin on the other, a
# treadle under it.
static func spinning_wheel() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	_box_rot(root, Vector3(0.95, 0.08, 0.26), Vector3(0.0, 0.42, 0.0), Vector3(0.0, 0.0, 0.08), _planks)   # the bench

	for leg in [Vector3(-0.38, 0.2, -0.1), Vector3(-0.38, 0.2, 0.1), Vector3(0.38, 0.2, 0.0)]:
		_rod(root, leg - Vector3(0.0, 0.2, 0.0), leg + Vector3(0.0, 0.2, 0.0), 0.05, _frame)   # its legs

	for z in [-0.07, 0.07]:
		_box(root, Vector3(0.05, 0.36, 0.04), Vector3(-0.2, 0.62, z), _frame)                 # the wheel's posts

	var hub: Vector3 = Vector3(-0.2, 0.78, 0.0)
	for k in 10:
		var a0: float = TAU * float(k) / 10.0
		var a1: float = TAU * float(k + 1) / 10.0
		_rod(root, hub + Vector3(cos(a0), sin(a0), 0.0) * 0.3, hub + Vector3(cos(a1), sin(a1), 0.0) * 0.3, 0.04, _planks)   # the rim

	for k in 2:
		var a: float = PI * float(k) / 2.0 + 0.4
		_rod(root, hub - Vector3(cos(a), sin(a), 0.0) * 0.28, hub + Vector3(cos(a), sin(a), 0.0) * 0.28, 0.02, _frame)   # spokes

	_box(root, Vector3(0.06, 0.24, 0.06), Vector3(0.3, 0.58, 0.0), _frame)                     # the mother-of-all upright
	_box(root, Vector3(0.24, 0.05, 0.05), Vector3(0.3, 0.7, 0.0), _frame)                      # the flyer
	_cyl(root, 0.035, 0.12, Vector3(0.3, 0.7, 0.0), _tone_mat(Color(0.86, 0.82, 0.72)), 6).rotation = Vector3(0.0, 0.0, PI * 0.5)   # the wool on the bobbin
	_box_rot(root, Vector3(0.3, 0.03, 0.14), Vector3(-0.05, 0.08, 0.0), Vector3(0.0, 0.0, 0.25), _planks)   # the treadle
	_solid(root, Vector3(0.95, 0.5, 0.3), Vector3(0.0, 0.25, 0.0))
	return root


# The Loom, 1.6 x 0.8: a warp-weighted loom leaning back against its frame: two uprights, the cloth beam across the top with woven cloth rolled on it,
# the warp threads hanging down, the heddle bar across them and a row of clay loom weights at the foot.
static func loom() -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var lean: Vector3 = Vector3(-0.18, 0.0, 0.0)                                               # the frame leans back (-Z)

	for x in [-0.7, 0.7]:
		_box_rot(root, Vector3(0.1, 1.76, 0.1), Vector3(x, 0.9, -0.11), lean, _frame)          # the uprights
		_box(root, Vector3(0.08, 0.08, 0.7), Vector3(x, 0.04, -0.05), _frame)                 # their feet

	_cyl(root, 0.08, 1.5, Vector3(0.0, 1.7, -0.26), _frame, 8).rotation = Vector3(0.0, 0.0, PI * 0.5)    # the cloth beam
	_box_rot(root, Vector3(1.3, 0.4, 0.03), Vector3(0.0, 1.48, -0.21), lean, _tone_mat(Color(0.72, 0.62, 0.46)))   # the woven cloth
	_box_rot(root, Vector3(1.3, 1.0, 0.012), Vector3(0.0, 0.8, -0.08), lean, _tone_mat(Color(0.86, 0.82, 0.72)))  # the warp threads
	_box_rot(root, Vector3(1.4, 0.04, 0.04), Vector3(0.0, 1.0, -0.05), lean, _frame)           # the heddle bar

	for k in 7:
		_box(root, Vector3(0.09, 0.11, 0.06), Vector3(-0.54 + 0.18 * float(k), 0.26, 0.02), _clay)   # the loom weights

	_solid(root, Vector3(1.5, 1.8, 0.3), Vector3(0.0, 0.9, -0.1))
	return root


# The Wooden - Crate (B3b, item system: per buildables B3), a 0.8 m cube: plank sides with a frame along every edge and a diagonal brace on
# each side.
static func crate(size: Vector3 = Vector3(0.8, 0.8, 0.8)) -> Node3D:
	_tier_materials()   # `size` is the whole box with its frame: the wooden crate is 0.8 m cube; the crude and large wooden chests borrow it at their own sizes
	var root: Node3D = Node3D.new()
	var hx: float = size.x * 0.5 - 0.025
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5 - 0.025
	_box(root, Vector3(size.x - 0.04, size.y - 0.04, size.z - 0.04), Vector3(0.0, hy, 0.0), _planks)

	for a in [Vector3(hx, 0.0, hz), Vector3(-hx, 0.0, hz), Vector3(hx, 0.0, -hz), Vector3(-hx, 0.0, -hz)]:
		_box(root, Vector3(0.05, size.y, 0.05), a + Vector3(0.0, hy, 0.0), _frame)                 # upright edges

	for y in [0.025, size.y - 0.025]:
		for z in [-hz, hz]:
			_box(root, Vector3(size.x, 0.05, 0.05), Vector3(0.0, y, z), _frame)
		for x in [-hx, hx]:
			_box(root, Vector3(0.05, 0.05, size.z), Vector3(x, y, 0.0), _frame)

	var front: float = sqrt(size.x * size.x + size.y * size.y) - 0.18   # a brace corner to corner, front and back and on the ends
	var side: float = sqrt(size.z * size.z + size.y * size.y) - 0.18
	for z in [-hz - 0.01, hz + 0.01]:
		_box_rot(root, Vector3(front, 0.05, 0.03), Vector3(0.0, hy, z), Vector3(0.0, 0.0, atan2(size.y, size.x)), _frame)
	for x in [-hx - 0.01, hx + 0.01]:
		_box_rot(root, Vector3(0.03, 0.05, side), Vector3(x, hy, 0.0), Vector3(atan2(size.y, size.z), 0.0, 0.0), _frame)

	_solid(root, size, Vector3(0.0, hy, 0.0))
	return root


# PLACEHOLDER look (GOALS-REPAIR R6, until the art pipeline draws the resource bins): an open plank bin `side` m square, its walls
# bin_wall_m(side) high with a frame post at each corner and no lid, so the resource surface (inventory_view._note_bin) shows inside.
static func resource_bin(side: float) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var h: float = bin_wall_m(side)
	var half: float = side * 0.5 - 0.02
	_box(root, Vector3(side - 0.04, 0.04, side - 0.04), Vector3(0.0, 0.02, 0.0), _planks)   # the floor

	for z in [-half, half]:
		_box(root, Vector3(side, h, 0.04), Vector3(0.0, h * 0.5, z), _planks)
	for x in [-half, half]:
		_box(root, Vector3(0.04, h, side - 0.08), Vector3(x, h * 0.5, 0.0), _planks)

	for a in [Vector3(half, 0.0, half), Vector3(-half, 0.0, half), Vector3(half, 0.0, -half), Vector3(-half, 0.0, -half)]:
		_box(root, Vector3(0.06, h + 0.04, 0.06), a + Vector3(0.0, (h + 0.04) * 0.5, 0.0), _frame)   # corner posts

	_solid(root, Vector3(side, h, side), Vector3(0.0, h * 0.5, 0.0))
	return root


# A resource bin's wall height for its side (0.7 m for the 1 m Small bin, 0.8 m Medium, 0.9 m Large). PLACEHOLDER (R6).
static func bin_wall_m(side: float) -> float:
	return 0.5 + 0.2 * side


# --- Bog iron lumps (water_flow_rules s11.3). Dave 21 Nov 2026: "it shouldnt just be a big bullseye. it should be the actual color of the ground
# so change the grounds color and when I dig it the color goes away as I get the ore." The rust is the ground's own colour (ground_material.gd
# set_bogs); here only the few red-brown lumps of ore half sunk in it, `count` of them (inventory_view: fewer as the ore is dug, none when it is
# gone), within `spread` metres of the patch centre. Nothing is solid; a few dozen triangles. `ground` (x, z) -> the ground's height there above
# the patch's own origin, in the patch's frame: each lump sits on it. Unset: flat ground.
static func _on_ground(ground: Callable, p: Vector3) -> Vector3:
	return p + Vector3(0.0, float(ground.call(p.x, p.z)), 0.0) if ground.is_valid() else p


static func bog_iron_lumps(count: int = 4, spread: float = 1.6, ground: Callable = Callable()) -> Node3D:
	var root: Node3D = Node3D.new()
	var ore: StandardMaterial3D = _tone_mat(Color(0.4, 0.15, 0.07))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 814

	for k in count:
		var a: float = rng.randf_range(0.0, TAU)
		var r: float = rng.randf_range(0.15, 1.0) * spread
		_dome(root, rng.randf_range(0.1, 0.18), _on_ground(ground, Vector3(cos(a) * r, -0.02, sin(a) * r)), Vector3(1.3, 0.6, 1.0), ore, 5, 1)

	return root

# --- BUGLIST-002: the doors. One builder for the 28 doors (7 tiers x 4 configurations) and their open twins: `tier`, `opening` (as the frames), `open`. A door is placed in an
# empty frame of the same opening (any tier or wall): it stands in the frame's plane at the frame's spot and yaw, +Z being its outside, and fills the opening exactly (1.0 or
# 2.0 m wide, 2.0 m clear; an arched door's top follows the arch, a double arched door's two leaves carry half of the one arch each). A double door is two leaves meeting in the
# middle, hinged at the jambs; a single leaf is hinged at the +X jamb. Shut, its solids fill the opening (stepped boxes under an arch, none above it); open, each leaf is
# swung 90 degrees out of the opening against its jamb with its own small solid and the passage is clear.
# Boards read as 6 inch (0.15 m): a leaf is divided into boards of 0.143 m, the Plank (rough) 4 in = 0.10 m thick, the Hardwood board (smooth, shiny) 2 in = 0.05 m.

# A wood surface for a door: "hard" (Hardwood board, smooth and shiny), "rich" (Superior's darker hardwood), "rough" (Plank), "heavy" (Sturdy's darker Plank), "eng" (Engineered).
# One board's face with long grain; the seams are the gaps between the boards themselves.
static func _wood_mat(kind: String) -> StandardMaterial3D:
	var key: String = "wood_" + kind

	if not _flat_mats.has(key):
		var m: StandardMaterial3D

		match kind:
			"hard":
				m = _textured(Color(0.54, 0.35, 0.2), 1, 151, false)
				m.roughness = 0.28
				m.metallic_specular = 0.8
			"rich":
				m = _textured(Color(0.34, 0.19, 0.1), 1, 157, false)
				m.roughness = 0.25
				m.metallic_specular = 0.9
			"rough":
				m = _textured(Color(0.5, 0.36, 0.21), 1, 161, true)
			"heavy":
				m = _textured(Color(0.4, 0.29, 0.17), 1, 163, true)
			_:
				m = _textured(Color(0.3, 0.22, 0.14), 1, 167, true)

		_flat_mats[key] = m

	return _flat_mats[key]


# Brass: finished nail heads, handles and ornate hinge ends.
static func _brass_mat() -> StandardMaterial3D:
	if not _flat_mats.has("brass"):
		var m: StandardMaterial3D = StandardMaterial3D.new()
		m.albedo_color = Color(0.76, 0.6, 0.26)
		m.metallic = 0.85
		m.roughness = 0.3
		_flat_mats["brass"] = m

	return _flat_mats["brass"]


# A leaf's thickness in metres: sticks 0.08, Plank 4 in, Hardwood board 2 in, Superior's two layers of 2 in, Fortified's plate.
static func _door_thick(tier: String) -> float:
	match tier:
		"crude":
			return 0.08
		"refined":
			return 0.05
		"fortified":
			return 0.08

	return 0.1


# The height of the leaf's top at distance u from its hinge: 2 m, or the arch.
static func _leaf_top(d: Dictionary, u: float) -> float:
	if not d["arched"]:
		return 2.0

	return _arch_top(d["gap"], d["hx"] + d["dir"] * u)


# The leaf's width at height ytop as distances (x, y) from the hinge: all of it, or what is inside the arch.
static func _leaf_span(d: Dictionary, ytop: float) -> Vector2:
	var xa: float = d["hx"]
	var xb: float = d["hx"] + d["dir"] * d["lw"]
	var lo: float = minf(xa, xb)
	var hi: float = maxf(xa, xb)

	if d["arched"]:
		var w: float = _arch_half(d["gap"], ytop)
		lo = maxf(lo, -w)
		hi = minf(hi, w)

	if d["dir"] > 0.0:
		return Vector2(lo - d["hx"], hi - d["hx"])

	return Vector2(d["hx"] - hi, d["hx"] - lo)


# A box on the leaf from u0 to u1 (from the hinge) and y0 to y1, at z, `depth` thick.
static func _lbox(leaf: Node3D, d: Dictionary, u0: float, u1: float, y0: float, y1: float, z: float, depth: float, mat: StandardMaterial3D) -> void:
	_box(leaf, Vector3(u1 - u0, y1 - y0, depth), Vector3(d["dir"] * (u0 + u1) * 0.5, (y0 + y1) * 0.5, z), mat)


# A horizontal band across the whole leaf from y0 to y1 (as much of it as is inside the arch).
static func _lband(leaf: Node3D, d: Dictionary, y0: float, y1: float, z: float, depth: float, mat: StandardMaterial3D) -> void:
	var span: Vector2 = _leaf_span(d, y1)

	if span.y - span.x > 0.03:
		_lbox(leaf, d, span.x, span.y, y0, y1, z, depth, mat)


# The leaf's top rail: a band `band` high under the top edge, one box or, on an arched leaf, boxes laid along the curve.
static func _lrail(leaf: Node3D, d: Dictionary, band: float, z: float, depth: float, mat: StandardMaterial3D) -> void:
	if not d["arched"]:
		_lbox(leaf, d, 0.0, d["lw"], 2.0 - band, 2.0, z, depth, mat)
		return

	var m: int = 6

	for k in m:
		var u0: float = d["lw"] * float(k) / float(m)
		var u1: float = d["lw"] * float(k + 1) / float(m)
		var y0: float = _leaf_top(d, u0) - band * 0.5
		var y1: float = _leaf_top(d, u1) - band * 0.5
		var dx: float = d["dir"] * (u1 - u0)
		var long: float = sqrt(dx * dx + (y1 - y0) * (y1 - y0)) * 1.08
		_box_rot(leaf, Vector3(long, band, depth), Vector3(d["dir"] * (u0 + u1) * 0.5, (y0 + y1) * 0.5, z), Vector3(0.0, 0.0, atan2(y1 - y0, dx)), mat)


# The leaf as upright boards `depth` thick at z, each as high as the leaf is at its middle, a hair apart.
static func _boards(leaf: Node3D, d: Dictionary, mat: StandardMaterial3D, z: float, depth: float) -> void:
	var count: int = int(round(d["lw"] / 0.15))
	var bw: float = d["lw"] / float(count)

	for i in count:
		var top: float = _leaf_top(d, (float(i) + 0.5) * bw)
		_lbox(leaf, d, bw * float(i) + 0.002, bw * float(i + 1) - 0.002, 0.0, top, z, depth, mat)


# A nail head in every board along height y (where the board is high enough).
static func _nails(leaf: Node3D, d: Dictionary, y: float, z: float, mat: StandardMaterial3D) -> void:
	var count: int = int(round(d["lw"] / 0.15))
	var bw: float = d["lw"] / float(count)

	for i in count:
		var u: float = (float(i) + 0.5) * bw

		if _leaf_top(d, u) > y + 0.08:
			_lbox(leaf, d, u - 0.014, u + 0.014, y - 0.014, y + 0.014, z, 0.014, mat)


# A strap hinge: a strap `length` m long from the hinge edge at height y and a barrel at the edge.
static func _hinge(leaf: Node3D, d: Dictionary, y: float, length: float, high: float, z: float, depth: float, mat: StandardMaterial3D) -> void:
	_lbox(leaf, d, 0.0, length, y - high * 0.5, y + high * 0.5, z, depth, mat)
	_cyl(leaf, high * 0.38, high + 0.05, Vector3(0.0, y, z), mat, 6)


# A pull handle at the free edge: a bar on a back plate, on the front face (`face` 1) or the back (-1) at z.
# The back plate reaches back to the boards' face (t/2), so it never stands off the leaf: seen edge-on, an open leaf's handles hung in the doorway.
static func _handle(leaf: Node3D, d: Dictionary, z: float, face: float, mat: StandardMaterial3D) -> void:
	var u: float = d["lw"] - 0.11
	var back: float = float(d["t"]) * 0.5 * face
	var front: float = z + 0.008 * face
	_lbox(leaf, d, u - 0.035, u + 0.035, 0.84, 1.16, (back + front) * 0.5, absf(front - back), mat)
	_lbox(leaf, d, u - 0.015, u + 0.015, 0.88, 1.12, z + 0.023 * face, 0.03, mat)


# The height of the top hinge: 1.7 m, lower where an arch comes down to the hinge edge.
static func _hinge_top(d: Dictionary) -> float:
	return 1.4 if d["arched"] else 1.7


# The Crude leaf: irregular upright sticks and split branches, a little out of line, lashed with twine at three heights, one diagonal cross-brace, a pole at the hinge edge
# pivoting in a rope loop; rough gaps between the sticks.
static func _leaf_crude(leaf: Node3D, d: Dictionary) -> void:
	var t: float = d["t"]
	var twine: StandardMaterial3D = _tone_mat(Color(0.74, 0.62, 0.38))
	var count: int = int(round(d["lw"] / 0.14))
	var step: float = d["lw"] / float(count)

	for i in count:
		var u: float = (float(i) + 0.5) * step
		var top: float = _leaf_top(d, u) - 0.03 - 0.025 * float((i * 7) % 3)
		var lean: float = 0.012 * float((i * 5) % 3 - 1)
		var z: float = 0.012 * float((i * 3) % 3 - 1)
		_rod(leaf, Vector3(d["dir"] * u, 0.0, z), Vector3(d["dir"] * (u + lean), top, z), 0.085 - 0.01 * float(i % 2), _log if i % 2 == 0 else _frame)

	for y in [0.3, 1.0, _hinge_top(d) - 0.08]:
		_lband(leaf, d, y - 0.03, y + 0.03, 0.0, t + 0.035, twine)               # the twine lashings

	var run: float = d["lw"] - 0.12
	var lift: float = _hinge_top(d) - 0.45
	_box_rot(leaf, Vector3(sqrt(run * run + lift * lift), 0.07, 0.07), Vector3(d["dir"] * d["lw"] * 0.5, 0.25 + lift * 0.5, t * 0.5 + 0.04), Vector3(0.0, 0.0, atan2(lift, d["dir"] * run)), _log)   # the cross-brace
	_rod(leaf, Vector3(0.0, -0.04, 0.0), Vector3(0.0, _leaf_top(d, 0.0) + 0.06, 0.0), 0.11, _frame)             # the pole the door pivots on
	_box(leaf, Vector3(0.14, 0.07, 0.14), Vector3(0.0, 0.3, 0.0), twine)                                       # and its rope loops
	_box(leaf, Vector3(0.14, 0.07, 0.14), Vector3(0.0, _hinge_top(d) - 0.08, 0.0), twine)
	_lbox(leaf, d, d["lw"] - 0.13, d["lw"] - 0.07, 0.9, 1.1, t * 0.5 + 0.03, 0.04, twine)                       # a rope loop to pull by


# The Rustic leaf: rough Planks (6 in wide, 4 in thick), two battens and a diagonal brace across the face, WOODEN hinges (blocks on a long dowel) and a wooden pull. No metal.
static func _leaf_rustic(leaf: Node3D, d: Dictionary) -> void:
	var t: float = d["t"]
	var fz: float = t * 0.5 + 0.02
	_boards(leaf, d, _wood_mat("rough"), 0.0, t)
	_lband(leaf, d, 0.24, 0.36, fz, 0.04, _frame)
	_lband(leaf, d, 1.64, 1.76, fz, 0.04, _frame)
	var run: float = d["lw"] - 0.16
	var rise: float = _hinge_top(d) - 0.3
	_box_rot(leaf, Vector3(sqrt(run * run + rise * rise), 0.12, 0.04), Vector3(d["dir"] * d["lw"] * 0.5, 0.3 + rise * 0.5, fz), Vector3(0.0, 0.0, atan2(rise, d["dir"] * run)), _frame)   # the brace

	for y in [0.3, _hinge_top(d)]:
		_lbox(leaf, d, 0.0, 0.16, y - 0.09, y + 0.09, t * 0.5 + 0.035, 0.07, _frame)       # the wooden hinge blocks
		_lbox(leaf, d, 0.0, 0.16, y - 0.09, y + 0.09, -t * 0.5 - 0.035, 0.07, _frame)

	_cyl(leaf, 0.028, 2.1, Vector3(0.0, 1.0, 0.0), _frame, 6)                                  # the wooden pivot dowel
	_lbox(leaf, d, d["lw"] - 0.13, d["lw"] - 0.09, 0.9, 1.14, fz + 0.03, 0.05, _frame)         # the wooden pull


# The Refined leaf: Hardwood boards (6 in wide, 2 in thick), smooth and shiny, neatly fitted; two thin rails with a nail head in every board, two metal strap hinges and a small
# iron latch.
static func _leaf_refined(leaf: Node3D, d: Dictionary) -> void:
	var t: float = d["t"]
	var iron: StandardMaterial3D = _iron_mat()
	_boards(leaf, d, _wood_mat("hard"), 0.0, t)

	for y in [0.3, _hinge_top(d)]:
		_lband(leaf, d, y - 0.06, y + 0.06, t * 0.5 + 0.008, 0.016, _wood_mat("hard"))
		_nails(leaf, d, y, t * 0.5 + 0.02, iron)
		_hinge(leaf, d, y, 0.4, 0.07, t * 0.5 + 0.014, 0.012, iron)

	_handle(leaf, d, t * 0.5 + 0.01, 1.0, iron)
	_handle(leaf, d, -t * 0.5 - 0.01, -1.0, iron)


# The Sturdy leaf: Planks again, rough and 4 in thick (twice Refined), braced firmly: three battens and a diagonal brace, nails in them, heavy metal strap hinges and an iron pull.
static func _leaf_sturdy(leaf: Node3D, d: Dictionary) -> void:
	var t: float = d["t"]
	var fz: float = t * 0.5 + 0.02
	var iron: StandardMaterial3D = _iron_mat()
	_boards(leaf, d, _wood_mat("heavy"), 0.0, t)

	for y in [0.3, 1.0, _hinge_top(d)]:
		_lband(leaf, d, y - 0.07, y + 0.07, fz, 0.04, _frame)
		_nails(leaf, d, y, fz + 0.026, iron)

	var run: float = d["lw"] - 0.16
	var rise: float = _hinge_top(d) - 0.3
	_box_rot(leaf, Vector3(sqrt(run * run + rise * rise), 0.12, 0.04), Vector3(d["dir"] * d["lw"] * 0.5, 0.3 + rise * 0.5, fz), Vector3(0.0, 0.0, atan2(rise, d["dir"] * run)), _frame)   # the brace

	for y in [0.3, _hinge_top(d)]:
		_hinge(leaf, d, y, 0.6, 0.1, fz + 0.04, 0.024, iron)

	_handle(leaf, d, fz + 0.03, 1.0, iron)
	_handle(leaf, d, -fz - 0.03, -1.0, iron)


# The Superior leaf: two layers of smooth, shiny Hardwood boards (upright in front, laid across behind), about 4 in thick; carefully aligned raised panels, decorative edging,
# finished brass nail heads, ornate hinges with scrolled ends and a handsome brass handle. The most elegant of the wooden doors.
static func _leaf_superior(leaf: Node3D, d: Dictionary) -> void:
	var t: float = d["t"]
	var brass: StandardMaterial3D = _brass_mat()
	var iron: StandardMaterial3D = _iron_mat()
	var lw: float = d["lw"]
	var fz: float = t * 0.5
	_boards(leaf, d, _wood_mat("rich"), t * 0.25, t * 0.5)                                    # the front layer, upright
	var rows: int = 7

	for k in rows:
		var y0: float = 2.0 * float(k) / float(rows)
		var y1: float = 2.0 * float(k + 1) / float(rows)
		var span: Vector2 = _leaf_span(d, y1)

		if span.y - span.x > 0.03:
			_lbox(leaf, d, span.x, span.y, y0 + 0.003, y1 - 0.003, -t * 0.25, t * 0.5, _wood_mat("hard"))       # the back layer, laid across

	_lrail(leaf, d, 0.1, fz + 0.012, 0.024, _wood_mat("hard"))                                 # the decorative edging
	_lbox(leaf, d, 0.0, 0.09, 0.0, _leaf_top(d, 0.045) - 0.0, fz + 0.012, 0.024, _wood_mat("hard"))
	_lbox(leaf, d, lw - 0.09, lw, 0.0, _leaf_top(d, lw - 0.045), fz + 0.012, 0.024, _wood_mat("hard"))
	var upper: float = 1.45 if d["arched"] else 1.7

	for pair in [[0.2, 0.86], [1.0, upper]]:                                                   # two raised panels in a darker moulding
		_lbox(leaf, d, 0.16, lw - 0.16, float(pair[0]) - 0.025, float(pair[1]) + 0.025, fz + 0.01, 0.02, _wood_mat("hard"))
		_lbox(leaf, d, 0.19, lw - 0.19, float(pair[0]), float(pair[1]), fz + 0.025, 0.02, _wood_mat("rich"))

	for y in [0.15, 0.55, 0.95, 1.35]:
		for u in [0.045, lw - 0.045]:
			_lbox(leaf, d, u - 0.016, u + 0.016, y - 0.016, y + 0.016, fz + 0.028, 0.012, brass)          # the finished nail heads

	for y in [0.3, (0.3 + _hinge_top(d)) * 0.5, _hinge_top(d)]:
		_hinge(leaf, d, y, 0.45, 0.06, fz + 0.02, 0.014, iron)
		_lbox(leaf, d, 0.45, 0.52, y - 0.045, y + 0.045, fz + 0.02, 0.016, brass)                    # the scroll end
		_lbox(leaf, d, 0.1, 0.16, y - 0.07, y + 0.07, fz + 0.02, 0.016, brass)

	_handle(leaf, d, fz + 0.03, 1.0, brass)
	_handle(leaf, d, -fz - 0.03, -1.0, brass)


# The Engineered leaf: thick, fitted dark Planks (4 in) with clearly more iron than any wooden door before it: three iron straps across both faces, iron stiles up both edges,
# corner brackets, big hinge plates on heavy barrels, rivets and a heavy iron pull.
static func _leaf_engineered(leaf: Node3D, d: Dictionary) -> void:
	var t: float = d["t"]
	var iron: StandardMaterial3D = _iron_mat()
	var dark: StandardMaterial3D = _tone_mat(Color(0.16, 0.16, 0.17))
	var lw: float = d["lw"]
	var fz: float = t * 0.5 + 0.012
	_boards(leaf, d, _wood_mat("eng"), 0.0, t)

	for y in [0.3, (0.3 + _hinge_top(d)) * 0.5, _hinge_top(d)]:
		_lband(leaf, d, y - 0.07, y + 0.07, fz, 0.024, iron)
		_lband(leaf, d, y - 0.07, y + 0.07, -fz, 0.024, iron)

	for y in [0.3, (0.3 + _hinge_top(d)) * 0.5, _hinge_top(d)]:
		for u in [0.18, lw * 0.5, lw - 0.18]:
			if _leaf_top(d, u) > y + 0.1:
				_lbox(leaf, d, u - 0.02, u + 0.02, y - 0.02, y + 0.02, fz + 0.02, 0.02, dark)         # rivets on the straps

	for u in [0.0, lw - 0.07]:
		_lbox(leaf, d, u, u + 0.07, 0.0, _leaf_top(d, u + 0.035), fz, 0.024, iron)                  # the stiles

	_lrail(leaf, d, 0.07, fz, 0.024, iron)

	for y in [0.3, (0.3 + _hinge_top(d)) * 0.5, _hinge_top(d)]:
		_hinge(leaf, d, y, 0.42, 0.18, fz + 0.016, 0.03, iron)                                    # the heavy hinge plates

	_handle(leaf, d, fz + 0.026, 1.0, iron)
	_handle(leaf, d, -fz - 0.026, -1.0, iron)
	_lbox(leaf, d, lw - 0.14, lw - 0.08, 0.7, 1.3, fz + 0.06, 0.03, iron)                           # a heavy bar pull


# The Fortified leaf: all metal and no wood: an iron framework (heavy edge stiles, a bottom, middle and top rail) round steel plate panels, rivets along every member,
# reinforced edges and heavy hinges.
static func _leaf_fortified(leaf: Node3D, d: Dictionary) -> void:
	var t: float = d["t"]
	var iron: StandardMaterial3D = _iron_mat()
	var rivet: StandardMaterial3D = _tone_mat(Color(0.13, 0.13, 0.14))
	var lw: float = d["lw"]
	var fz: float = t * 0.5
	var low: float = ARCH_SPRING if d["arched"] else 2.0
	_lbox(leaf, d, 0.0, lw, 0.0, low, 0.0, t, _steel)                                               # the steel plate below the arch

	if d["arched"]:
		var rise: float = (ARCH_CROWN - ARCH_SPRING) / 10.0

		for k in 10:
			var span: Vector2 = _leaf_span(d, ARCH_SPRING + rise * float(k + 1))

			if span.y - span.x > 0.03:
				_lbox(leaf, d, span.x, span.y, ARCH_SPRING + rise * float(k), ARCH_SPRING + rise * float(k + 1), 0.0, t, _steel)

	_lband(leaf, d, 0.0, 0.14, 0.0, t + 0.05, iron)                                                 # the bottom rail
	_lband(leaf, d, 0.96, 1.08, 0.0, t + 0.05, iron)                                                # the middle rail
	_lrail(leaf, d, 0.12, 0.0, t + 0.05, iron)                                                      # the top rail, on the curve for an arch

	for u in [0.0, lw - 0.12]:
		_lbox(leaf, d, u, u + 0.12, 0.0, _leaf_top(d, u + 0.06), 0.0, t + 0.07, iron)               # the reinforced edge stiles

	for y in [0.3, 0.6, 0.9, 1.2, 1.45]:
		for u in [0.06, lw - 0.06]:
			_lbox(leaf, d, u - 0.02, u + 0.02, y - 0.02, y + 0.02, fz + 0.04, 0.026, rivet)          # rivets down both stiles
			_lbox(leaf, d, u - 0.02, u + 0.02, y - 0.02, y + 0.02, -fz - 0.04, 0.026, rivet)

	for u in [0.3, 0.5, 0.7]:
		if u < lw - 0.15:
			_lbox(leaf, d, u - 0.02, u + 0.02, 0.05, 0.09, fz + 0.04, 0.026, rivet)                  # and along the rails
			_lbox(leaf, d, u - 0.02, u + 0.02, 1.0, 1.04, fz + 0.04, 0.026, rivet)

	for y in [0.3, (0.3 + _hinge_top(d)) * 0.5, _hinge_top(d)]:
		_hinge(leaf, d, y, 0.4, 0.18, fz + 0.06, 0.04, iron)                                      # the heavy hinges

	_handle(leaf, d, fz + 0.06, 1.0, iron)
	_handle(leaf, d, -fz - 0.06, -1.0, iron)


# The Rustic - Barn doors (Dave 20 Dec 2026: "like our double doors only larger"): the Rustic double door's two leaves scaled to fill the barn doorway
# (BARN_GAP_W x BARN_GAP_H), shut or `open`. The leaves stay the root's plain children with the origin on the hinge (ModelFiles dresses each with the door
# file, scaled with it); the solids are made unscaled: across the gap when shut, along each swung leaf when open.
static func barn_door_look(open: bool = false) -> Node3D:
	var root: Node3D = door_look("rustic", "double", open)
	var sx: float = BARN_GAP_W / _gap_of("double")
	var sy: float = BARN_GAP_H / 2.0

	for body in root.find_children("*", "StaticBody3D", true, false):
		body.get_parent().remove_child(body)
		body.free()

	for child in root.get_children():
		var leaf: Node3D = child as Node3D
		leaf.position.x *= sx
		leaf.scale = Vector3(sx, sy, 1.0)

		if open:
			_solid(root, Vector3(0.1, BARN_GAP_H, BARN_GAP_W * 0.5), Vector3(leaf.position.x, BARN_GAP_H * 0.5, BARN_GAP_W * 0.25))

	if not open:
		_solid(root, Vector3(BARN_GAP_W, BARN_GAP_H, 0.1), Vector3(0.0, BARN_GAP_H * 0.5, 0.0))

	return root


# A door of `tier` for an opening (single, double, single_arched, double_arched), shut or `open`. See the notes above.
static func door_look(tier: String, opening: String, open: bool = false) -> Node3D:
	_tier_materials()
	var root: Node3D = Node3D.new()
	var gap: float = _gap_of(opening)
	var half: float = gap * 0.5
	var arched: bool = _is_arched(opening)
	var leaves: int = 2 if opening in ["double", "double_arched"] else 1
	var t: float = _door_thick(tier)
	var rise: float = (ARCH_CROWN - ARCH_SPRING) / float(ARCH_STEPS)

	for i in leaves:
		var dir: float = 1.0
		var hx: float = -half

		if leaves == 1 or i == 1:
			dir = -1.0
			hx = half

		var d: Dictionary = {"hx": hx, "dir": dir, "lw": gap / float(leaves), "gap": gap, "arched": arched, "t": t}
		var leaf: Node3D = Node3D.new()
		leaf.position = Vector3(hx + (dir * t * 0.5 if open else 0.0), 0.0, 0.0)

		if open:
			leaf.rotation = Vector3(0.0, -dir * PI * 0.5, 0.0)

		root.add_child(leaf)

		match tier:
			"crude":
				_leaf_crude(leaf, d)
			"rustic":
				_leaf_rustic(leaf, d)
			"refined":
				_leaf_refined(leaf, d)
			"sturdy":
				_leaf_sturdy(leaf, d)
			"superior":
				_leaf_superior(leaf, d)
			"engineered":
				_leaf_engineered(leaf, d)
			_:
				_leaf_fortified(leaf, d)

		var low: float = ARCH_SPRING if arched else 2.0

		if open:
			_solid(leaf, Vector3(d["lw"], low, t), Vector3(dir * d["lw"] * 0.5, low * 0.5, 0.0))       # the swung leaf's own small solid, against the jamb
			continue

		var xl: float = minf(hx, hx + dir * d["lw"])
		var xr: float = maxf(hx, hx + dir * d["lw"])
		_solid(root, Vector3(xr - xl, low, 0.1), Vector3((xl + xr) * 0.5, low * 0.5, 0.0))

		if arched:
			for k in ARCH_STEPS:      # steps that follow the arch: each as wide as the opening at its head, so none stands outside it
				var w: float = _arch_half(gap, ARCH_SPRING + rise * float(k + 1))
				var lo: float = maxf(xl, -w)
				var hi: float = minf(xr, w)

				if hi - lo > 0.01:
					_solid(root, Vector3(hi - lo, rise, 0.1), Vector3((lo + hi) * 0.5, ARCH_SPRING + rise * (float(k) + 0.5), 0.0))

	return root
