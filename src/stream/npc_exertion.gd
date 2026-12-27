extends RefCounted

# Town staff exertion (Dave 26 Dec 2026: "workers should not be waiting unless their exertion is in the orange then they should laydown. they
# should also work at a medium pace to not over exert too fast."). A player's strain rule (data/items/exertion.json, server_items.gd; NPC same
# rules, R-NPC-SAME-RULES): strain moves by (effort - rest_effort) x rise_per_s (above rest) or fall_per_s (below), per real second; lying
# recovers lie_fall_mult times faster. A worker at his work spot works at town.json npc_exertion.pace_effort (medium: between walking, 0.4,
# and a held-down axe, 1.05). At over_on (the orange heart bar, about 140 bpm) he lies down where he is (plan: {"sleep": true}) and is no
# hand; he gets up at up_at (the green bar, under 100 bpm) and works on. Walking and standing (walk_effort) rest him slowly.
# Times: with RATIO 24 a game hour is real_s_a_game_h real seconds. Pace 0.56: about 417 real s (2.8 game h) of work to the orange, about 7 s lying
# to the green, so a worker rests about 3 times a shift (review #3121: rest rarely).

const EXERTION := "res://data/items/exertion.json"

static var _ex: Dictionary = {}


static func ex() -> Dictionary:
	if _ex.is_empty():
		var f := FileAccess.open(EXERTION, FileAccess.READ)
		_ex = JSON.parse_string(f.get_as_text()) if f != null else {}
		_ex = _ex if _ex != null else {}
	return _ex


static func cfg(town) -> Dictionary:
	return town.cfg.get("npc_exertion", {})


# Whether the staff member lies down to rest now (strain reached the orange; not up again till the green).
static func lying(rec: Dictionary) -> bool:
	return bool(rec.get("lie_down", false))


# One step of strain for every staff member: worked (a hand at his spot this tick: at_s == now), lying, or on his feet.
static func tick(town, now: float, dt_h: float) -> void:
	if bool(cfg(town).get("off", false)) or dt_h <= 0.0:
		return

	var e: Dictionary = ex()
	var c: Dictionary = cfg(town)
	var real_s: float = dt_h * float(c.get("real_s_a_game_h", 150.0))
	var rest: float = float(e.get("rest_effort", 0.52))

	for id in town.staff:
		var rec: Dictionary = town.staff[id]
		var effort: float = 0.0 if lying(rec) else (float(c.get("pace_effort", 0.56)) if float(rec.get("at_s", -1.0)) == now else float(c.get("walk_effort", 0.4)))
		var diff: float = effort - rest
		var rate: float = float(e.get("rise_per_s", 0.06)) if diff > 0.0 else float(e.get("fall_per_s", 0.05)) * (float(e.get("lie_fall_mult", 3.0)) if lying(rec) else 1.0)
		var strain: float = maxf(float(rec.get("strain", 0.0)) + diff * rate * real_s, 0.0)
		rec["strain"] = strain   # not rounded: one frame's rise (about 0.0002 at 60 fps) is under 0.001 (review #3121)

		if not lying(rec) and strain >= float(e.get("over_on", 1.0)):
			rec["lie_down"] = true   # orange: he lies down where he is
			var home: Dictionary = town.town_of(str(rec.get("town", "")))

			if home.has("log"):
				town._log(home, "%s lies down to rest (exertion in the orange)" % str(rec.get("name", id)))   # Lane A counts the rests
		elif lying(rec) and strain <= float(c.get("up_at", 0.52)):
			rec.erase("lie_down")   # green: up and on with the work
