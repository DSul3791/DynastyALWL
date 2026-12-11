extends Control

# The health bar (Dave 2 Dec 2026, R-HUD-HEALTH-BAR, QA #25): "add it as a red bar directly underneath our beating heart bar make it the same
# size as the beating heart bar, but it goes all the way across matches the same width as our hot bar". A thin red line just under the pulse
# line (heart_pulse.gd), as thick as it (heartbeat.json bar thickness_px), as wide as the hotbar (ArtKit.HOTBAR_STRIP), filled from the left
# by health over vitals.json health_max; the empty part a faint dark track. Gap and colours: data/ui/health_bar.json.

const ArtKit := preload("res://src/client/ui/art_kit.gd")
const Breath := preload("res://src/client/breath_sounds.gd")
const SPEC_PATH := "res://data/ui/health_bar.json"
const VITALS_PATH := "res://data/items/vitals.json"

var read_health: Callable = Callable()   # () -> the player's health now (inventory_view.gd health)
var health_max: float = 100.0
var share: float = 1.0                   # 0..1, what is drawn
var _fill: Color = Color(0.8, 0.1, 0.08)
var _track: Color = Color(0.0, 0.0, 0.0, 0.65)


func setup(read: Callable, layer: CanvasLayer, heart_bar: Dictionary = {}) -> void:
	read_health = read
	configure(heart_bar if not heart_bar.is_empty() else Breath.load_heart().get("bar", {}), _load(SPEC_PATH), float(_load(VITALS_PATH).get("health_max", 100)))
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_meta(&"ui_anchor", Vector2(960.0, 1080.0))   # grows with the hotbar, as one group about the canvas's bottom middle (ui_scale.gd)
	layer.add_child(self)


func configure(heart_bar: Dictionary, spec: Dictionary, max_health: float) -> void:
	var at: Rect2 = bar_rect(heart_bar, spec)
	position = at.position
	size = at.size
	health_max = maxf(max_health, 1.0)
	_fill = Color.html(str(spec.get("fill", "#c8201a")))
	_track = Color.html(str(spec.get("track", "#000000a6")))


# Where the bar sits on the 1920 x 1080 HUD canvas: the hotbar's x and width, as thick as the pulse line, gap_px under it.
static func bar_rect(heart_bar: Dictionary, spec: Dictionary) -> Rect2:
	var centre: Array = heart_bar.get("centre", [960.0, 940.0])
	var thick: float = float(heart_bar.get("thickness_px", 3.0))
	var top: float = float(centre[1]) + thick * 0.5 + float(spec.get("gap_px", 2.0))
	return Rect2(ArtKit.HOTBAR_STRIP.position.x, top, ArtKit.HOTBAR_STRIP.size.x, thick)


func _process(_delta: float) -> void:
	if not read_health.is_valid():
		return

	var now: float = clampf(float(read_health.call()) / health_max, 0.0, 1.0)

	if not is_equal_approx(now, share):
		share = now
		queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), _track)
	draw_rect(Rect2(Vector2.ZERO, Vector2(size.x * share, size.y)), _fill)


static func _load(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}
