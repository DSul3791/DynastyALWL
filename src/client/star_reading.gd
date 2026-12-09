extends RefCounted

# Finding south by the stars (Dave 30 Nov 2026, the night worth staying up for; docs/design/STARS.md). On a clear night a player who looks at the
# Southern Cross (day_cycle.gd NAMED_STARS, drawn by sky_clouds.gd) for READ_S is told how it shows south, once a game night, and the server is
# asked to count it (ACT_STARS: it checks the night, the sky and that the player is out under it). Client only but for that one action.
# Cost: one dot product a second (weather_look.gd's day step).

const ACT_STARS := 88           # terrain_net.gd ACT_STARS (test_stars checks they match); preloading terrain_net here gave the editor error "Cannot infer the type of NetScript constant" (Dave 9 Dec 2026)
const READ_S := 2.0              # how long the Cross must be looked at
const LOOK_DEG := 10.0           # how near the middle of the view it must be
const MIN_UP := 0.08             # and how high above the horizon (sin of its height)
const SEEN_STARS := 0.5          # how bright the stars must be through the cloud (weather_look stars_through)
const CLOUD_MAX := 0.5           # and the cloud under this (the server counts under 0.55: server_items STARS_CLOUD_MAX)
const TEXT := "The Southern Cross. Follow its long arm four and a half times its length to the dark pole of the sky, then straight down to the ground: that way is south. North is behind you."

var _looked_s: float = 0.0
var _read_night: int = -1        # the game day (counted from noon, so one night is one number) it was last read


# True when this look counts: bright enough stars, the Cross up, the view on it.
static func looking_at_cross(forward: Vector3, cross: Vector3, stars_seen: float) -> bool:
	return stars_seen >= SEEN_STARS and cross.y >= MIN_UP and forward.normalized().dot(cross) >= cos(deg_to_rad(LOOK_DEG))


# One step of `dt` seconds: true once when the Cross has been read this night (the caller tells the player and the server).
func step(dt: float, forward: Vector3, cross: Vector3, stars_seen: float, game_days: float) -> bool:
	var night_no: int = int(floor(game_days + 0.5))   # noon to noon

	if not looking_at_cross(forward, cross, stars_seen) or night_no == _read_night:
		_looked_s = 0.0
		return false

	_looked_s += dt

	if _looked_s < READ_S:
		return false

	_looked_s = 0.0
	_read_night = night_no
	return true
