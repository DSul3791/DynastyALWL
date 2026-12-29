extends SceneTree

# Town logistics slice L1a (src/stream/town_logistics.gd; plan /mnt/project-files/design/TOWN_LOGISTICS_PLAN.md 3.1, 3.3.8): town staff walk
# between places at the player walk (3.2 m/s); short moves, stairs, floors, the wagon lead and the handcart gatherer keep their pace; the
# far-front camp follows the worker's own staggered week (fault F-a: the town's week kept him at the camp on his days off).
#   godot --headless --path . --script res://src/worldgen/tools/test_town_logistics.gd

const TownScript := preload("res://src/stream/server_town.gd")
const Logistics := preload("res://src/stream/town_logistics.gd")
const DIR := "user://test_town_logistics"
const DAY := 86400.0
const H := 3600.0

var failures: int = 0
var clock: float = 0.0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _walk(town, rec: Dictionary, npc: Dictionary, out: Dictionary) -> float:
	Logistics.commute(town, rec, npc, out)
	return float(out.get("mps", -1.0))


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR.path_join(f))

	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.setup(DIR)
	town.cfg["work_hours"] = [7, 18]
	town.cfg.erase("work_sun_margin_h")
	town.cfg["commute"] = {"mps": 3.2, "walk_mps": [1.3, 1.6], "min_m": 20.0, "cart_roles": ["gatherer"]}
	var t: Dictionary = {"id": "lg", "name": "Ashby", "staff": ["lg_w", "lg_g"], "funds_copper": 1000, "log": [], "hall": null, "x": 0.0, "z": 0.0, "jobs": [], "works": []}
	town.towns = [t]
	town.staff = {"lg_w": {"id": "lg_w", "town": "lg", "name": "Bran", "role": "worker", "wage_copper": 20, "slot": 2},
		"lg_g": {"id": "lg_g", "town": "lg", "name": "Ivo", "role": "gatherer", "wage_copper": 20, "slot": 3}}
	var w: Dictionary = town.staff["lg_w"]
	var g: Dictionary = town.staff["lg_g"]
	var npc: Dictionary = {"id": "lg_w", "pos": Vector3.ZERO}

	# 1. Commute gait.
	check(is_equal_approx(_walk(town, w, npc, {"goal": Vector3(100, 0, 0), "mps": 1.6}), 3.2), "a 100 m walk out: the player walk 3.2 m/s (was 1.6)")
	check(is_equal_approx(_walk(town, w, npc, {"goal": Vector3(0, 0, -80), "mps": 1.3}), 3.2), "an 80 m walk home: 3.2 m/s (was 1.3)")
	check(is_equal_approx(_walk(town, w, npc, {"goal": Vector3(10, 0, 0), "mps": 1.6}), 1.6), "a 10 m move round the work spot keeps 1.6")
	check(is_equal_approx(_walk(town, w, npc, {"goal": Vector3(100, 0, 0), "mps": 1.1}), 1.1), "a speed that is not an old walk speed (1.1, indoors) is not changed")
	check(is_equal_approx(_walk(town, w, npc, {"goal": Vector3(100, 0, 0), "mps": 1.6, "upstairs": true}), 1.6), "upstairs: no change")
	check(is_equal_approx(_walk(town, w, npc, {"goal": Vector3(100, 0, 0), "mps": 1.6, "floor_y": 2.0}), 1.6), "on a floor: no change")
	check(is_equal_approx(_walk(town, w, npc, {"goal": Vector3(100, 0, 0), "mps": 1.6, "lead": true}), 1.6), "leading the wagon: its pace, no change")
	var sleep: Dictionary = {"sleep": true}
	Logistics.commute(town, w, npc, sleep)
	check(not sleep.has("mps"), "a plan with no goal is not changed")
	check(is_equal_approx(_walk(town, {}, npc, {"goal": Vector3(100, 0, 0), "mps": 1.6}), 1.6), "no staff record: no change")
	var gn: Dictionary = {"id": "lg_g", "pos": Vector3.ZERO}
	check(is_equal_approx(_walk(town, g, gn, {"goal": Vector3(100, 0, 0), "mps": 1.6}), 3.2), "a gatherer with no handcart walks at 3.2")
	t["works"] = ["handcart"]
	check(is_equal_approx(_walk(town, g, gn, {"goal": Vector3(100, 0, 0), "mps": 1.6}), 1.6), "a gatherer who pulls the town handcart keeps 1.6 (the cart's pace is slice L2)")
	check(is_equal_approx(_walk(town, w, npc, {"goal": Vector3(100, 0, 0), "mps": 1.6}), 3.2), "the handcart does not slow a worker")
	town._ways["lg_w"] = {"to": Vector2(200, 0), "pts": [Vector2(5, 0), Vector2(150, 0)]}
	check(is_equal_approx(Logistics.walk_left(town, w, npc, Vector3(5, 0, 0)), 200.0), "the walk's end is the road way's end, not its next road point (%.1f m)" % Logistics.walk_left(town, w, npc, Vector3(5, 0, 0)))
	check(is_equal_approx(_walk(town, w, npc, {"goal": Vector3(5, 0, 0), "mps": 1.6}), 3.2), "a road point 5 m ahead on a 200 m way: 3.2")
	town._ways.erase("lg_w")
	var off: Dictionary = town.cfg["commute"]
	town.cfg.erase("commute")
	check(is_equal_approx(_walk(town, w, npc, {"goal": Vector3(100, 0, 0), "mps": 1.6}), 1.6), "no commute block in town.json: no change")
	town.cfg["commute"] = off

	# 2. Far-front camp: his own week (fault F-a).
	town.cfg["stagger_days_off"] = true
	town.cfg["days_off"] = [5, 6]
	town.cfg["split_days_off"] = []
	town.cfg["buy_backup"] = []
	t["founded_s"] = 100.0 * DAY
	w["hired_s"] = 100.0 * DAY
	var last_work: int = -1
	var back_day: int = -1

	for d in range(120, 140):
		if last_work < 0 and town._work_day(float(d) * DAY + 12.0 * H, t, w) and not town._work_day(float(d + 1) * DAY + 12.0 * H, t, w):
			last_work = d

		if last_work >= 0 and d > last_work and not town._work_day(float(d) * DAY + 12.0 * H, t, w) and town._work_day(float(d + 1) * DAY + 12.0 * H, t, w):
			back_day = d
			break

	check(last_work >= 0 and back_day > last_work, "his staggered week has a last work day (%d) and a last day off (%d)" % [last_work, back_day])
	clock = float(last_work) * DAY + 20.0 * H
	check(town._work_day(clock + DAY, t, {}), "the town itself works tomorrow (staggered: open every day), so the old check kept him at the camp")
	check(not Logistics.camp_tonight(town, t, w), "the evening before his days off: he goes home")
	clock = float(last_work) * DAY + 5.0 * H
	check(Logistics.camp_tonight(town, t, w), "the morning of his last work day (before the shift): he stays at the camp")
	clock = float(last_work - 1) * DAY + 20.0 * H
	check(Logistics.camp_tonight(town, t, w), "the evening before a work day: he stays at the camp")
	clock = float(back_day) * DAY + 20.0 * H
	check(Logistics.camp_tonight(town, t, w), "the evening before his first work day back: his next shift is a work day again")
	clock = float(last_work + 1) * DAY + 5.0 * H
	check(not Logistics.camp_tonight(town, t, w), "the morning of a day off: not at the camp")

	print("test_town_logistics: %s (%d failed)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
