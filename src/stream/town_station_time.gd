extends RefCounted

# A town station's own working time (NPC same rules, Dave 23 Dec 2026): a player's smelter makes an ingot every smelt.ingot_s real seconds
# (the Improved smelter with its bellows worked smelt.bellows_speed faster) and a kiln a Charcoal every kilns.piece_s (a log: its yield of
# pieces). The town's smith put the whole batch out in one step (up to 4 ingots, or a log's 100 Charcoal, a smith step 12 a game hour), so
# his smelter ran about 6 times and his kiln about 24 times faster than a player's. Each station banks game time since it last delivered,
# at most a full load (the smelter's input, the kiln's batch_logs); a step makes only what that time allows. A station idle a long while
# starts with a full bank, as one a player filled and left.
# t["station_s"][key]: the game time the bank counts from.

const GAME_S_A_REAL_S_DEFAULT := 24.0   # 3600 / npc_exertion.real_s_a_game_h 150


static func _game_s_a_real_s(town) -> float:
	return 3600.0 / maxf(float(town.cfg.get("npc_exertion", {}).get("real_s_a_game_h", 150.0)), 1.0)


static func _struct(town, id: String) -> Dictionary:
	if town.items == null or not ("_structures_cfg" in town.items):
		return {}

	return (town.items._structures_cfg.get("structures", {}) as Dictionary).get(id, {})


static func _kilns(town) -> Dictionary:
	if town.items == null or not ("_structures_cfg" in town.items):
		return {}

	return town.items._structures_cfg.get("kilns", {})


# Game seconds one unit takes and the most units a load holds: the smelter's ingot, the kiln's log.
static func unit(town, works: String) -> Array:
	if works == "kiln":
		var kc: Dictionary = _kilns(town)
		var real_s: float = float(kc.get("piece_s", 3.0)) * float(kc.get("yield", {}).get("log", 100))
		return [real_s * _game_s_a_real_s(town), maxi(int(_struct(town, "kiln").get("batch_logs", 2)), 1)]

	var sm: Dictionary = _struct(town, works).get("smelt", {})
	var speed: float = float(sm.get("bellows_speed", 1.0)) if bool(sm.get("bellows", false)) else 1.0   # the smith works the bellows himself
	var most: int = int(sm.get("input", 20))
	return [float(sm.get("ingot_s", 20.0)) / maxf(speed, 0.01) * _game_s_a_real_s(town), maxi(most, 1)]


# Units the station's time allows now.
static func due(town, t: Dictionary, works: String) -> int:
	var u: Array = unit(town, works)
	var from: float = float(t.get("station_s", {}).get(works, -1.0))

	if from < 0.0:
		return int(u[1])

	return clampi(floori((town._now() - from) / maxf(float(u[0]), 1.0)), 0, int(u[1]))


# want units wanted now: the units the time allows. None allowed while some are wanted: job["station_busy"] (the smith waits for the
# station; not a missing good, so no blocked day and no buy: town_smith.gd).
static func cap(town, t: Dictionary, job: Dictionary, works: String, want: int) -> int:
	var n: int = mini(want, due(town, t, works))

	if want > 0 and n <= 0:
		job["station_busy"] = true

	return n


# The mill sawyer at the mill with his logs (ServerTown._saw_step): true while he still cuts. works.sawmill.cuts_a_log steps a log at
# saw_steps_per_hour (3 at 75 = 144 game s, a player's Lumber recipe at the saw mill, 6 real s); the last cut saws them all. Before, one
# step sawed every log he carried (2 on the shoulder: 72 s a log; a sleigh load of 12: 12 s a log).
static func saw_more(town, job: Dictionary) -> bool:
	var need: int = int(town.cfg.get("works", {}).get("sawmill", {}).get("cuts_a_log", 3)) * int(job.get("log", 0))
	var cuts: int = int(job.get("cuts", 0)) + 1

	if cuts < need:
		job["cuts"] = cuts
		return true

	job.erase("cuts")
	return false


# n units delivered: their time comes off the bank.
static func used(town, t: Dictionary, works: String, n: int) -> void:
	var u: Array = unit(town, works)
	var st: Dictionary = t.get("station_s", {})
	var from: float = maxf(float(st.get(works, -1.0)), town._now() - float(u[0]) * float(u[1]))
	st[works] = from + float(u[0]) * float(maxi(n, 0))
	t["station_s"] = st
