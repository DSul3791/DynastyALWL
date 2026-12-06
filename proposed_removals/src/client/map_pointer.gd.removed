extends Control

# The pointer to the one map mark the player picked (tester idea QA #36, protocol 173; map_knowledge.pointed): a small borderless arrow
# with the distance beside it, low on the screen just right of the hotbar (Dave's HUD rule R-HUD-LOW, "symbols in a row", no borders).
# The arrow turns with the view: straight up is the way you are looking. Nothing is drawn while no mark is picked. View only.

const ArtKit := preload("res://src/client/ui/art_kit.gd")
const GAP := 12.0
const SIZE := Vector2(110.0, 76.0)
const ARROW := [Vector2(0.0, -11.0), Vector2(8.0, 8.0), Vector2(0.0, 3.5), Vector2(-8.0, 8.0)]   # an arrowhead pointing up, about 19 px tall
const TEXT_PX := 18

var knowledge = null        # MapKnowledge (map_knowledge.gd): pins and pointed
var where: Callable         # () -> Vector3, the body's position
var _turn: float = 0.0      # radians clockwise from straight ahead
var _metres: int = -1       # -1: nothing drawn


func setup(store, position_of: Callable, layer: CanvasLayer) -> void:
	knowledge = store
	where = position_of
	size = SIZE
	position = Vector2(ArtKit.HOTBAR_TRAY.end.x + GAP, ArtKit.HOTBAR_STRIP.position.y)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(self)


# The arrow's turn (radians, clockwise on screen) from the view's flat forward and right to the mark, and the flat distance.
static func bearing(from: Vector3, to: Vector2, forward: Vector3, right: Vector3) -> Array:
	var d: Vector2 = to - Vector2(from.x, from.z)
	var ahead: float = d.dot(Vector2(forward.x, forward.z).normalized())
	var side: float = d.dot(Vector2(right.x, right.z).normalized())
	return [atan2(side, ahead), d.length()]


func _process(_delta: float) -> void:
	var metres: int = -1
	var turn: float = _turn
	var pin: Array = knowledge.pin_by_id(knowledge.pointed) if knowledge != null and knowledge.pointed >= 0 else []
	var cam: Camera3D = get_viewport().get_camera_3d()

	if not pin.is_empty() and where.is_valid() and cam != null:
		var basis: Basis = cam.global_transform.basis
		var found: Array = bearing(where.call(), pin[1], -basis.z, basis.x)
		turn = float(found[0])
		metres = int(round(float(found[1])))

	if metres != _metres or absf(turn - _turn) > 0.01:
		_metres = metres
		_turn = turn
		queue_redraw()


func _draw() -> void:
	if _metres < 0:
		return

	var middle: Vector2 = Vector2(18.0, size.y * 0.5)
	var head: PackedVector2Array = PackedVector2Array()
	var shade: PackedVector2Array = PackedVector2Array()

	for p in ARROW:
		head.append(middle + (p as Vector2).rotated(_turn))
		shade.append(middle + (p as Vector2).rotated(_turn) + Vector2(1.5, 1.5))

	draw_colored_polygon(shade, Color(0.0, 0.0, 0.0, 0.5))
	draw_colored_polygon(head, Color(ArtKit.CREAM, 0.9))
	var font: Font = get_theme_default_font()
	var text: String = "%d m" % _metres if _metres < 1000 else "%.1f km" % (_metres / 1000.0)
	var at: Vector2 = Vector2(34.0, middle.y + TEXT_PX * 0.35)
	draw_string(font, at + Vector2(1.5, 1.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_PX, Color(0.0, 0.0, 0.0, 0.5))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_PX, Color(ArtKit.CREAM, 0.9))
