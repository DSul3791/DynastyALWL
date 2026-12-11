extends Node3D
# A sawmill at work (Dave 11 Dec 2026: "a water wheel that moves and it should have a saw", "we can actually put logs on the saw and have them go
# through"). The wheel over the running water always turns about its axle; while a craft is worked there (the world row's "saw", set as the piece's
# meta "saw" by inventory_view) the saw's sash strokes up and down and a log slides along the rails through it. Works on the code-built look
# (PieceLook.saw_mill: "Wheel", "Sash", "SawLog") and on the models (ModelFiles: the frame saw's "saw_sash", the wheel model under "Wheel").

const ModelFilesScript := preload("res://src/client/model_files.gd")
const WHEEL_RAD_S := 1.0     # about 10 turns a minute: an undershot wheel in a brook
const STROKE_M := 0.15       # the sash's travel either way (the model's hand-off: about +-0.15 m)
const STROKE_HZ := 1.2       # strokes a second
const FEED_M_S := 0.3        # how fast the log goes through
const RUN_M := 4.0           # the log comes in at one end of the shed and leaves at the other

var _sash: Node3D = null
var _rest: Vector3 = Vector3.ZERO
var _looked: bool = false
var _time: float = 0.0


func _process(delta: float) -> void:
	var piece: Node3D = get_parent() as Node3D

	if piece == null:
		return

	if not _looked:   # the models are added after this node (ModelFiles.dress): looked up on the first frame
		_looked = true
		_sash = ModelFilesScript.find_part(piece, "saw_sash")
		_sash = _sash if _sash != null else piece.get_node_or_null("Sash") as Node3D
		_rest = _sash.position if _sash != null else Vector3.ZERO

	var wheel: Node3D = piece.get_node_or_null("Wheel") as Node3D

	if wheel != null:
		wheel.rotate_object_local(Vector3.BACK, WHEEL_RAD_S * delta)

	var sawing: bool = bool(piece.get_meta("saw", false))
	var log_node: Node3D = piece.get_node_or_null("SawLog") as Node3D

	if log_node != null:
		log_node.visible = sawing

	if not sawing:
		if _sash != null:
			_sash.position = _rest

		return

	_time += delta

	if _sash != null:
		_sash.position = _rest + Vector3(0.0, sin(_time * TAU * STROKE_HZ) * STROKE_M, 0.0)

	if log_node != null:
		log_node.position.x = fposmod(_time * FEED_M_S, RUN_M) - RUN_M * 0.5

