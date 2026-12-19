extends RefCounted

# Towns, first build (Dave 19 Dec 2026, thread "Build the town and NPC worker system"; handoff Dynasty_Town_Work_System_Claude_Handoff.md).
# An admin plants a town flag where they aim (Ctrl+Shift+T). The flag reserves land out to a grand city (reserve_m), so no two town
# circles ever overlap (Design_Ideas_Unapproved.md "Towns cannot overlap"). A second press inside the town sets the town hall where they
# aim and hires the first staff there: the manager (Tom), the planner (Pax) and the workers. Each hire is a saved record with role-weighted
# traits and skills that never reroll. Wages come from the town funds at each dawn; staff nobody could pay do not work that day.
# Everything is game rules: no LLM in this build. Saved whole in town.json beside the other server store files.

const ItemsScript := preload("res://src/stream/server_items.gd")   # _write_file: whole-file writes
const CFG_PATH := "res://data/npcs/town.json"
const FILE := "town.json"
const DAY_S := 86400.0

var cfg: Dictionary = {}
var store_dir: String = ""
var towns: Array = []                # [{id, name, x, z, reserve_m, radius_m, founded_by, founded_s, founded_unix, funds_copper, hall, staff, paid_day, log}]
var staff: Dictionary = {}           # npc id -> {id, town, name, role, outfit, traits, skills, wage_copper, hired_s, paid_day, slot}
var game_seconds: Callable           # () -> game seconds (game_clock.seconds)
var ground_height: Callable          # (x, z) -> height
var npcs                             # ServerNpcs: the hired staff walk as its NPCs (add_town_npc)
var roster_changed: Callable         # () -> every client hears the NPC roster again (new staff)
var _dirty: bool = false


func setup(dir: String) -> void:
	store_dir = dir
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CFG_PATH)) if FileAccess.file_exists(CFG_PATH) else null
	cfg = parsed if parsed is Dictionary else {}
	_load()


func _now() -> float:
	return float(game_seconds.call()) if game_seconds.is_valid() else 0.0


func _day(seconds: float) -> int:
	return int(floor(seconds / DAY_S))


# --- The admin's one key: plant a flag, or (inside a town with no hall) set the hall and hire the staff ---

# Returns the notice the admin sees.
func admin_act(key: String, pos: Vector3) -> String:
	if not pos.is_finite():
		return "No town flag: that spot is not on the ground."

	var t: Dictionary = town_at(pos.x, pos.z)

	if t.is_empty():
		return plant(key, pos)

	if t["hall"] == null:
		return set_hall(t, pos)

	return "%s: town hall set, %d staff, funds %d copper. Circle %d m, land reserved %d m." % [t["name"], (t["staff"] as Array).size(), int(t["funds_copper"]), int(t["radius_m"]), int(t["reserve_m"])]


func plant(key: String, pos: Vector3) -> String:
	var reserve: float = float(cfg.get("reserve_m", 1500.0))

	for other in towns:
		if Vector2(pos.x - float(other["x"]), pos.z - float(other["z"])).length() < reserve + float(other["reserve_m"]):
			return "No town flag here: %s's land is too near (towns need %d m between flags)." % [other["name"], int(reserve + float(other["reserve_m"]))]

	var n: int = towns.size() + 1
	var t: Dictionary = {"id": "town_%d" % n, "name": "Town %d" % n, "x": pos.x, "z": pos.z, "reserve_m": reserve, "radius_m": float(cfg.get("radius_m", 200.0)),
		"founded_by": key, "founded_s": _now(), "founded_unix": int(Time.get_unix_time_from_system()), "funds_copper": int(cfg.get("start_funds_copper", 0)),
		"hall": null, "staff": [], "paid_day": _day(_now()), "log": []}
	towns.append(t)
	_log(t, "flag planted by %s at %d, %d; funds %d copper" % [key, int(pos.x), int(pos.z), int(t["funds_copper"])])
	save()
	return "Town flag planted: %s. Circle %d m, land reserved %d m. Level the ground and build the town hall, then press again inside it." % [t["name"], int(t["radius_m"]), int(reserve)]


func set_hall(t: Dictionary, pos: Vector3) -> String:
	if Vector2(pos.x - float(t["x"]), pos.z - float(t["z"])).length() > float(t["radius_m"]):
		return "The town hall must stand inside %s's %d m circle." % [t["name"], int(t["radius_m"])]

	t["hall"] = {"x": pos.x, "z": pos.z}
	_log(t, "town hall set at %d, %d" % [int(pos.x), int(pos.z)])
	var names: Array = []

	for row in cfg.get("staff", []):
		names.append(str(_hire(t, row)["name"]))

	t["paid_day"] = _day(_now())   # the first day is paid by the hiring
	save()

	if roster_changed.is_valid():
		roster_changed.call()

	return "%s town hall set. Hired: %s." % [t["name"], ", ".join(names)]


func _hire(t: Dictionary, row: Dictionary) -> Dictionary:
	var role: String = str(row.get("role", "worker"))
	var slot: int = (t["staff"] as Array).size()
	var id: String = "%s_npc%d" % [t["id"], slot + 1]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([id, int(t["founded_unix"])])   # stable for this town; a record never rerolls after it is saved
	var weights: Dictionary = cfg.get("role_weights", {}).get(role, {})
	var traits: Dictionary = {}

	for trait_id in cfg.get("traits", []):
		traits[str(trait_id)] = _rolled(rng, int(weights.get("traits", {}).get(str(trait_id), 0)))

	var skills: Dictionary = {}

	for skill_id in weights.get("skills", {}):
		skills[str(skill_id)] = _rolled(rng, int(weights["skills"][skill_id]))

	var pool: Array = cfg.get("worker_names", ["Worker"])
	var name: String = str(row["name"]) if row.has("name") else str(pool[rng.randi() % pool.size()])
	var rec: Dictionary = {"id": id, "town": t["id"], "name": name, "role": role, "outfit": str(row.get("outfit", "")), "traits": traits, "skills": skills,
		"wage_copper": int(row.get("wage_copper", 0)), "hired_s": _now(), "paid_day": _day(_now()), "slot": slot}
	staff[id] = rec
	(t["staff"] as Array).append(id)
	_log(t, "hired %s (%s), wage %d copper a day" % [name, role, rec["wage_copper"]])
	_add_to_npcs(rec)
	return rec


# 0..100 around 50, moved by the role's weight; two dice so most land near the middle and every worker still differs.
static func _rolled(rng: RandomNumberGenerator, weight: int) -> int:
	return clampi(int(round((rng.randf_range(20.0, 80.0) + rng.randf_range(20.0, 80.0)) * 0.5)) + weight, 0, 100)


func _add_to_npcs(rec: Dictionary) -> void:
	if npcs == null:
		return

	npcs.add_town_npc(str(rec["id"]), str(rec["name"]), str(rec["role"]), str(rec["outfit"]), stand_spot(rec))


# --- Where things are ---

func town_at(x: float, z: float) -> Dictionary:
	for t in towns:
		if Vector2(x - float(t["x"]), z - float(t["z"])).length() <= float(t["radius_m"]):
			return t

	return {}


func town_of(id: String) -> Dictionary:
	for t in towns:
		if str(t["id"]) == id:
			return t

	return {}


# A staff member's own place by the hall: its role's offset, workers side by side.
func stand_spot(rec: Dictionary) -> Vector3:
	var t: Dictionary = town_of(str(rec["town"]))

	if t.is_empty() or t["hall"] == null:
		return Vector3.INF

	var off: Array = cfg.get("stand_offsets", {}).get(str(rec["role"]), [0.0, 4.0])
	var side: float = (float(int(rec["slot"]) % 5) - 2.0) * 1.5 if str(rec["role"]) == "worker" else 0.0
	var x: float = float(t["hall"]["x"]) + float(off[0]) + side
	var z: float = float(t["hall"]["z"]) + float(off[1])
	return Vector3(x, float(ground_height.call(x, z)) if ground_height.is_valid() else 0.0, z)


# --- The day ---

func on_shift(seconds: float) -> bool:
	var hour: float = fposmod(seconds, DAY_S) / 3600.0
	var hours: Array = cfg.get("work_hours", [7, 18])

	if hour < float(hours[0]) or hour >= float(hours[1]):
		return false

	return not (cfg.get("days_off", []) as Array).has(posmod(_day(seconds), int(cfg.get("week_days", 7))))


# ServerNpcs.town_plan: where a hired NPC goes and what it does now ({} = stand; "away" = home, not drawn).
func plan(npc: Dictionary) -> Dictionary:
	var rec: Dictionary = staff.get(str(npc["id"]), {})

	if rec.is_empty() or not on_shift(_now()):
		return {"away": true}   # off shift: at home or at the inn (no houses yet), so nobody stands in the dark

	var spot: Vector3 = stand_spot(rec)

	if spot == Vector3.INF:
		return {}

	if Vector2(spot.x - npc["pos"].x, spot.z - npc["pos"].z).length() > 0.6:
		return {"goal": spot, "mps": 1.3}

	var t: Dictionary = town_of(str(rec["town"]))
	return {"face": Vector3(float(t["hall"]["x"]), spot.y, float(t["hall"]["z"])), "work": false}


# Pays the day's wages once per game day, at the start of the shift. Staff nobody could pay keep their old paid_day (they stay at the hall).
func tick(_delta: float) -> void:
	var now: float = _now()
	var today: int = _day(now)

	if not on_shift(now):
		return

	for t in towns:
		if int(t["paid_day"]) >= today:
			continue

		t["paid_day"] = today
		var unpaid: Array = []

		for id in t["staff"]:
			var rec: Dictionary = staff.get(str(id), {})
			var wage: int = int(rec.get("wage_copper", 0))

			if int(t["funds_copper"]) >= wage:
				t["funds_copper"] = int(t["funds_copper"]) - wage
				rec["paid_day"] = today
			else:
				unpaid.append(str(rec.get("name", id)))

		_log(t, "day %d wages paid; funds %d copper%s" % [today, int(t["funds_copper"]), "; unpaid: " + ", ".join(unpaid) if not unpaid.is_empty() else ""])
		_dirty = true

	if _dirty:
		save()


func paid_today(id: String) -> bool:
	return int(staff.get(id, {}).get("paid_day", -1)) >= _day(_now())


# --- Records ---

func _log(t: Dictionary, text: String) -> void:
	var log_rows: Array = t["log"]
	log_rows.append([int(Time.get_unix_time_from_system()), int(_now()), text])
	var keep: int = int(cfg.get("log_keep", 500))

	if log_rows.size() > keep:
		t["log"] = log_rows.slice(log_rows.size() - keep)

	print("town: %s %s" % [t["id"], text])


func save() -> void:
	_dirty = false

	if store_dir != "":
		ItemsScript._write_file(store_dir + "/" + FILE, JSON.stringify({"version": 1, "towns": towns, "staff": staff}, "\t"))


func _load() -> void:
	towns = []
	staff = {}

	if store_dir == "":
		return

	var path: String = store_dir + "/" + FILE
	ItemsScript.restore_missing(path)

	if not FileAccess.file_exists(path):
		return

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))

	if not parsed is Dictionary:
		return

	towns = (parsed as Dictionary).get("towns", [])
	staff = (parsed as Dictionary).get("staff", {})

	for id in staff:
		_add_to_npcs(staff[id])
