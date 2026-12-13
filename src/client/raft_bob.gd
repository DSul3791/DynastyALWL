extends Node3D

# The Log raft riding the waves (Dave 13 Dec 2026: "it should still ride up and down with the waves", also at anchor): a slow rise and fall and a
# small roll and pitch of the drawn hull. Look only; the server's raft stays level at the waterline.
# shortcut: a fixed gentle swell, not the weather's wave size (LOG_RAFT.md A-22 caps a storm at 4 degrees); revisit with the wave look.

const RISE_M := 0.04
const TILT_DEG := 1.5

var _t: float = 0.0


func _ready() -> void:
	_t = randf() * TAU   # rafts side by side do not bob in step


func _process(delta: float) -> void:
	_t += delta
	position.y = sin(_t * 0.9) * RISE_M
	rotation.x = deg_to_rad(sin(_t * 0.7) * TILT_DEG)
	rotation.z = deg_to_rad(sin(_t * 0.55 + 1.3) * TILT_DEG)
