extends RefCounted

# Towns (Dave 19 Dec 2026, thread "Build the town and NPC worker system"; design plan "Town planner and worker system", stage 1).
# An admin plants a town flag where they aim (Ctrl+Shift+T). The flag reserves land out to a grand city (reserve_m), so no two town
# circles ever overlap (Design_Ideas_Unapproved.md "Towns cannot overlap"). Planting hires the manager (Tom) at the flag; the manager then
# hires the planner (Pax), and after him the workers, hire_after_h game hours apart (Dave: marker -> manager -> planner -> 3 workers).
# Pax sets the town hall at his own hall site once he has the centre (Dave 24 Dec 2026); an admin press before that sets it where they aim. Each hire is a saved record with role-weighted traits and skills that
# never reroll. Wages come from the town funds at each dawn; staff nobody could pay do not work that day.
# Job board (plan stage 1): once the planner is hired and the hall is set, Pax sets orders (road, yard, haul). Each order has a state
# (open, claimed, working, stopped, done), its workers and its work front (i, row): a paid worker on shift takes the open order with the
# lowest prio whose "after" orders are done, or helps the busiest one; at the end of the shift every order stops and keeps its front.
# Everything is game rules: no LLM in this build. Saved whole in town.json beside the other server store files.

const NpcCamp := preload("res://src/shared/npc_camp.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")   # _write_file: whole-file writes
const TownGrowth := preload("res://src/stream/town_growth.gd")   # growth stages, side streets, house lots
const TownTrades := preload("res://src/stream/town_trades.gd")   # the trades: vendors move in, purse with overdraft, ledger (Town_Trades_Design.md T2)
const TownRestock := preload("res://src/stream/town_restock.gd")   # town shopkeepers stock their shelves in person (NPC same rules item 9)
const TownTemple := preload("res://src/stream/town_temple.gd")   # the town temple, its keeper and her talk (G6)
const TownCaravan := preload("res://src/stream/town_caravan.gd")   # Caravan guard: the ore wagon watched by bandits
const TownHealer := preload("res://src/stream/town_healer.gd")   # the healer's rounds: sick staff, their cures (HEALER_PLAN.md)
const TownBoard := preload("res://src/stream/town_board.gd")   # the Work Bulletin: the town's job board, its page and its jobs
const TownNotice := preload("res://src/stream/town_notice.gd")   # the town notice every player reads (founding review F3)
const TownDevSeed := preload("res://src/stream/town_dev_seed.gd")   # testing only: --dev-town-hamlet (Lane A growth job G4)
const TownAdminTalk := preload("res://src/stream/town_admin_talk.gd")   # Tom shows an admin the ledger and the work list
const TownFamily := preload("res://src/stream/town_family.gd")   # NPC families: houses paid off from savings, town news (H1)
const TownHire := preload("res://src/stream/town_hire.gd")   # G14: players hire a town worker (town_hire.gd)
const TownWalls := preload("res://src/stream/town_walls.gd")   # the town wall and its gates (G4 slice 2)
const SurveyLine := preload("res://src/shared/survey_line.gd")   # the log section's planting grid: distance from the road
const HuntScript := preload("res://src/stream/town_hunt.gd")   # the town hunter (Town trades design T4a)
const ButcherScript := preload("res://src/stream/town_butcher.gd")   # the town butcher (Town trades design T4b)
const TownEvening := preload("res://src/stream/town_evening.gd")   # the evening out at the inn, free seats, a drink (G3 plan stage E1)
const FreeTime := preload("res://src/stream/town_free_time.gd")   # off-shift inn or fire, by traits (R0, NPC_AI_TALK_PLAN)
const CFG_PATH := "res://data/npcs/town.json"
const TALK_PATH := "res://data/npcs/town_talk.json"   # the staff's talk by role (Dave 21 Dec 2026: "Hello Friend", simple scripts for their roles)
const FLORA_PATH := "res://data/tables/flora.json"   # the tree species: what the loggers may cut (_may_cut)
const FILE := "town.json"
const DAY_S := 86400.0

var cfg: Dictionary = {}
var growth = TownGrowth.new(self)   # Tom's stage check and Pax's side streets (town_growth.gd)
var temple = TownTemple.new(self)   # the town temple (town_temple.gd)
var healer = TownHealer.new(self)   # the healer's rounds (town_healer.gd)
var board = TownBoard.new(self)   # the town's job board (town_board.gd)
var admin_talk = TownAdminTalk.new(self)   # Tom's ledger and work list pages for an admin (town_admin_talk.gd; Dave 24 Dec 2026)
var dev_seed = TownDevSeed.new(self)   # testing only (town_dev_seed.gd)
var dev_hamlet: bool = false   # testing only (--dev-town-hamlet, terrain_server): each settlement (new or saved) becomes a hamlet with a real hall and inn (town_dev_seed.gd)
var caravan = TownCaravan.new(self)   # the ore wagon's guard job and its bandit toll (town_caravan.gd)
var family = TownFamily.new(self)   # NPC families (town_family.gd)
var hire = TownHire.new(self)   # G14: a worker a player hired (town_hire.gd)
var walls = TownWalls.new(self)   # the town wall and its gates (town_walls.gd)
var store_dir: String = ""
var towns: Array = []                # [{id, name, x, z, reserve_m, radius_m, founded_by, founded_s, founded_unix, funds_copper, hall, staff, paid_day, log}]
var _at_stalls: bool = false          # Tom stands at the vendors' stalls on his round: _arm_guard buys there (buy_in_person)
var staff: Dictionary = {}           # npc id -> {id, town, name, role, outfit, traits, skills, wage_copper, hired_s, paid_day, slot}
var game_seconds: Callable           # () -> game seconds (game_clock.seconds)
var ground_height: Callable          # (x, z) -> height
var npcs                             # ServerNpcs: the hired staff walk as its NPCs (add_town_npc)
var roster_changed: Callable         # () -> every client hears the NPC roster again (new staff)
var dialogue                         # ServerDialogue: each staff NPC gets its role's talk (add_talk_all, _add_talk); may be null
var _talk: Dictionary = {}           # role -> talk tree (town_talk.json), read once
var sunrise_now: Callable            # (z) -> today's sunrise hour there (weather.gd sunrise_hour; NAN z: the starter row); invalid: work_hours
var _spots: Dictionary = {}          # "<town>_<work>_<try>" -> _plan_spot's answer, kept while its lot is levelled (not saved)
var trade                            # ServerTrade: the manager sells the town's goods to the traders (town_sell)
var _route_cross: Array = []         # the crossings of the last _route call: [{"k": piece index, "a", "b", "span", "deep", "flow"}]
var _detour_left: int = 0            # the cells the running _route call may still look at in its way-round searches (_detour)
var items                            # ServerItems: the crews' road stations, tree clearing and levelling (crew_road_station, crew_clear_trees, crew_level)
var water_depth: Callable            # (Vector3) -> metres of water there (may be invalid)
var _bed_rows: Dictionary = {}       # plan file -> its beds [x, z, dy] (_plan_beds, read once)
var _home_maps: Dictionary = {}      # town id -> {"n": a count of homes, residents and built houses, "map": staff id -> house} (_home_of; not saved)
var _flora: Dictionary = {}          # flora species name -> its flora.json entry (read once, by _may_cut)
var _ways: Dictionary = {}           # npc id -> {"to": Vector2, "pts": [Vector2]}: the road way to its goal (not saved: worked out again)
var _graphs: Dictionary = {}         # town id -> the road graph (_road_graph), with the count of finished pieces it was made from
var _plans: Dictionary = {}          # plan file -> its pieces (a town building's blueprint, _plan_pieces)
var _segs: Dictionary = {}           # job id -> the crew's live line {"a", "b", "n", "trees", "chunks"} (not saved: rebuilt from the job)
var _work_s: float = -1.0            # game seconds of the last work step
var _dirty: bool = false
var _roster_due: bool = false        # a worker's held tool changed (plan): the roster goes to every client at the next tick
var _roster_ms: int = -1000000       # Time.get_ticks_msec() of the last roster push for held tools
var _in_set: bool = false   # town.json is written by the world save's file set (_load; building audit finding 17)
var _saved_ms: int = -1000000   # Time.get_ticks_msec() of the last save (_save_soon)
var _done_map: Dictionary = {}     # order id -> done, for one take_order call (_done)
var dev_mine: String = ""      # testing only (--dev-town-mine[=adit|pit]): each town with a yard opens a mine at the nearest vein once the resources load
var _in_take: bool = false         # inside take_order: _roads_done and the carts out are read once a call (_board_memo)
var _board_memo: Dictionary = {}   # "roads" / "carts" -> the answer, for one take_order call (a mature board: each land order scanned the whole board)
var _holders: Dictionary = {}      # town id -> {worker id -> the order he holds}, for one _work pass (order_of; _at_work read the board per worker)
var evening_seats: Dictionary = {}   # town id -> {seat index: staff id}: the inn seats held this evening (TownEvening; not saved)
var free_time = FreeTime.new(self)   # R0: which place an off-shift staff member picks (data/npcs/free_time.json)
var _find_frame: int = -1       # the process frame of the last gather search (one search a frame, all towns: _gather_hand)
# Perf audit 22 Dec 2026 (cloud, a town of 16 staff, no players): _hire_next took about 1 ms every server frame (144 ms a second at 145 fps,
# 70% of the town's tick); it holds the hires and Pax's planning ladder, which need no more than the NPCs' own 10 to 20 Hz. Its "a tick"
# paces (one spot a tick, seek_every_ticks) are then paced by this rate. 0 (tests that call tick in a loop): every tick plans. The server sets 50.
var plan_every_ms: int = 0
var _plan_next_ms: int = 0


var hunt = HuntScript.new()
var butcher = ButcherScript.new()
var run_watch: Dictionary = {}   # hunter id -> where he is on his round: ServerRanges works the animal runs out round him (terrain_server)


func setup(dir: String) -> void:
	butcher.town_ref = weakref(self)
	hunt.town_ref = weakref(self)   # weak: the town and its hunt object do not hold each other
	store_dir = dir
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CFG_PATH)) if FileAccess.file_exists(CFG_PATH) else null
	cfg = parsed if parsed is Dictionary else {}
	_apply_town_list()

	if cfg.has("houses") and cfg.has("works"):   # the houses' works rows, house_1 .. house_<max> (one plan, one order each)
		var most: int = int(cfg["houses"].get("max", 0))

		for s in cfg.get("expand", {}).get("stages", []):   # growth past the hamlet: a stage may allow more houses (gate review: house_13 had no row)
			most = maxi(most, int(s.get("houses", 0)))

		for n in range(1, most + 1):
			cfg["works"]["house_%d" % n] = cfg["houses"].get("works", {})

	_load()


# The starter-town list (Dave 24 Dec 2026, TOWN_PLAN_REVIEW.md problem 8, pick D4; coordinator 24 Dec: Dave's R-NPC-TOWN-BUILD-ORDER ladder kept
# for its 8 works, the gatherer's shop right after the warehouse): town_list.rows [works, prio, trigger, why] in build order. Each row's prio
# becomes its works' prio ("houses": houses.works, "farm": the farm block), so the ladder is read from one list.
func _apply_town_list() -> void:
	for row in cfg.get("town_list", {}).get("rows", []):
		var w: String = str(row[0])

		if w == "houses" and cfg.has("houses"):
			var hw: Dictionary = cfg["houses"].get("works", {})
			hw["prio"] = int(row[1])
			cfg["houses"]["works"] = hw
		elif w == "farm" and cfg.has("farm"):
			cfg["farm"]["prio"] = int(row[1])
		elif cfg.get("works", {}).has(w):
			cfg["works"][w]["prio"] = int(row[1])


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
		return set_hall(t, pos)   # an admin press before Pax has his centre: the hall where they aim (staff stand spots, yard survey; the hall plan still goes on centre.hall_site); after it Pax has set the hall himself (_pax_sets_hall)

	if bool(t.get("survey_failed", false)):
		t.erase("survey_failed")   # a failed yard survey is tried again at the next step
		_dirty = true

	var lines: Array = []
	var kinds: Array = []
	var counts: Dictionary = {}   # kind -> state -> orders; the workers on it (Dave 21 Dec 2026: the list of every order filled the screen)

	for job in t.get("jobs", []):
		_order_ready(job)
		var kind: String = str(job["kind"])

		if not counts.has(kind):
			kinds.append(kind)
			counts[kind] = {"workers": 0}

		counts[kind][str(job["state"])] = int(counts[kind].get(str(job["state"]), 0)) + 1
		counts[kind]["workers"] = int(counts[kind]["workers"]) + (job["workers"] as Array).size()

	for kind in kinds:
		var parts: Array = []

		var states: Array = ["working", "claimed", "open", "stopped", "done"]

		for state in counts[kind]:
			if state != "workers" and not states.has(state):
				states.append(state)   # any other state (held, ...) too (Lane A #2744: "clear ;" showed no count)

		for state in states:
			if int(counts[kind].get(state, 0)) > 0:
				parts.append("%d %s" % [int(counts[kind][state]), state])

		var hands: int = int(counts[kind]["workers"])
		lines.append("%s %s%s" % [kind, " ".join(parts), " (%d on it)" % hands if hands > 0 else ""])

	return "%s: %s%d staff, funds %d copper. Stage %s, circle %d m, land reserved %d m. Orders: %s.%s" % [t["name"], _centre_said(t) + " " if t.has("centre") else "town hall set, ", (t["staff"] as Array).size(), int(t["funds_copper"]), growth.stage_said(t), int(t["radius_m"]), int(t["reserve_m"]), "; ".join(lines) if not lines.is_empty() else "none yet", _ledger(t) + _ledger_said(t) + TownTrades.said(self, t) + _finds_said(t) + _checks_said(t) + family.ages_said(t) + family.homes_said(t)]


# --- Tom checks the crew (town founding review S8; Dave 23 Dec 2026: "maybe once every game hour he checks to see if they are doing whatever
# command they have. if they are not he can call them back for another job and try that one again next"; "then we can see what jobs don't
# get done"). Plan /mnt/project-files/design/TOWN_FOUNDING_AUTOBUILD_PLAN.md section 11. Once a game hour on shift, for each staff member who
# holds an order: progress is a step of that order since the last check (the step loop's work mark job.step_s), or the worker 10 m or more
# nearer his work spot. Known waits are no failure (crew_check.skip_kinds; a carried delivery). No progress: Tom calls him back (he puts the
# order down and keeps off it till the next check; others may take it). check_fails failed checks of one order in a day: held for all till
# tomorrow; park_days held days in a row: parked (Pax logs it; a parked road piece counts as done for roads_first). Each failed check is a
# row in t.checks (kept pay.ledger_days days); the admin report lists them. Thread picks, open to Dave: 1 game hour, 10 m, 3 fails, 3 days.
# Known gap: a step that runs but changes nothing counts as progress (a per-kind mark is a later slice). ---

func _crew_check(t: Dictionary, now: float) -> void:
	var cc: Dictionary = cfg.get("crew_check", {})

	if bool(cc.get("off", false)) or not on_shift(now, t):
		return

	if now - float(t.get("check_s", -1.0e12)) < float(cc.get("every_s", 3600.0)):
		return

	t["check_s"] = now
	var today: int = _day(now)
	_unpark(t, today)
	var skip: Array = cc.get("skip_kinds", ["tools", "wagon", "fuel", "forage", "farm", "hunt", "fish", "gather"])

	for id in t.get("staff", []):
		var rec: Dictionary = staff.get(str(id), {})

		if rec.is_empty():
			continue

		var job: Dictionary = order_of(rec)

		if job.is_empty() or str(job.get("state", "")) == "done" or skip.has(str(job.get("kind", ""))) or bool(job.get("deliver", false)) or _meal_now(rec, now) != "" or (str(job.get("kind", "")) in ["saw", "smith", "bake"] and _at_work(rec, job)):   # a station hand at his station works or waits by rule (review: saw steps leave the order unchanged)
			rec.erase("chk")
			continue

		var dist: float = _work_dist(rec)
		var was: Dictionary = rec.get("chk", {})
		rec["chk"] = {"job": str(job.get("id", "")), "s": now, "d": dist if dist != INF else -1.0}   # -1: no work spot (INF does not save in JSON)

		if str(was.get("job", "")) != str(job.get("id", "")) or now - float(was.get("s", now)) > 1.5 * float(cc.get("every_s", 3600.0)):
			continue   # a new order, a new shift or an old save: this check only sets the baseline

		var was_d: float = float(was.get("d", -1.0))

		if (float(job.get("step_s", -1.0e12)) >= float(was.get("s", now)) and float(rec.get("at_s", -1.0e12)) >= float(was.get("s", now))) or (was_d >= 0.0 and dist != INF and was_d - dist >= float(cc.get("nearer_m", 10.0))):   # his own work (a crewmate's step is not his), or walking to it
			continue   # work done, or walking to it

		_call_back(t, rec, job, today, now, float(cc.get("every_s", 3600.0)))

	_dirty = true


# R-NPC-TOWN-ROADS (Dave 24 Dec 2026): "the Fresh water road and the road to the nearest boulders/dig site becomes the priority after the town
# square/circle". Road prio rank: this order (River Rd, Mountain Rd, then Sea Lane).
const ROAD_ORDER := ["fresh", "mountain", "sea"]
const DIG_WEAR_KINDS := ["shaft", "pit", "mine"]   # orders whose steps are not all blows (lay, timber, pack off, finish): their tool wears only on a dig, as a player's (#3018 review)


# Whether _work wears the order's tool at each step: not for DIG_WEAR_KINDS, which wear in their own step on a dig.
static func _wears_a_step(job: Dictionary) -> bool:
	return not str(job.get("kind", "")) in DIG_WEAR_KINDS


# The order's progress fields, as one number (S8 gap 1): a step that changes none of them did nothing. Left out: the step counters and the
# waits (acc, tries, wait_ms, wait_said, step_s), who holds it, and long lists (their size only: a site list shrinks as sites stand).
const SIG_SKIP := ["acc", "tries", "wait_ms", "wait_said", "step_s", "workers", "hitched", "last", "chk", "fails", "fails_day", "blow_tool"]


func _job_sig(job: Dictionary) -> int:
	var parts: Array = []

	for k in job:
		if SIG_SKIP.has(k):
			continue

		var v: Variant = job[k]
		parts.append([k, (v as Array).size() if v is Array and (v as Array).size() > 8 else v])

	return hash(parts)


# S8 gap 2: a parked order is tried again after crew_check.unpark_days days, or at once when the staff count changed since it was parked
# (a new hand may get through). Its hold run starts again: three more held days park it again.
func _unpark(t: Dictionary, today: int) -> void:
	var days: int = int(cfg.get("crew_check", {}).get("unpark_days", 3))
	var crew: int = (t.get("staff", []) as Array).size()

	for job in t.get("jobs", []):
		if not bool(job.get("parked", false)):
			continue

		if today - int(job.get("parked_day", today)) < days and int(job.get("parked_crew", crew)) == crew:
			continue

		var why: String = "the crew changed" if int(job.get("parked_crew", crew)) != crew else "%d days parked" % days
		job.erase("parked")
		job.erase("parked_day")
		job.erase("parked_crew")
		job["hold_run"] = 0
		job["fails"] = 0
		_log(t, "Pax tries %s again (%s)" % [str(job.get("name", job.get("id", ""))), why])
		_dirty = true


func _work_dist(rec: Dictionary) -> float:
	if npcs == null or not (npcs.npcs as Dictionary).has(str(rec.get("id", ""))):
		return INF   # no body to measure (tests): the step mark alone decides

	var spot: Vector3 = work_spot(rec)

	if spot == Vector3.INF:
		return INF

	var pos: Vector3 = npcs.npcs[str(rec["id"])]["pos"]
	return Vector2(spot.x - pos.x, spot.z - pos.z).length()


func _call_back(t: Dictionary, rec: Dictionary, job: Dictionary, today: int, now: float, every_s: float) -> void:
	var cc: Dictionary = cfg.get("crew_check", {})
	var jid: String = str(job.get("id", ""))
	var name: String = str(rec.get("name", rec.get("id", "")))
	var hold: Dictionary = rec.get("chk_hold", {})

	for k in hold.keys():
		if float(hold[k]) <= now:
			hold.erase(k)   # only the live holds are kept

	hold[jid] = now + every_s
	rec["chk_hold"] = hold
	rec.erase("chk")
	var pos: Vector3 = npcs.npcs[str(rec["id"])]["pos"] if npcs != null and (npcs.npcs as Dictionary).has(str(rec["id"])) else Vector3.INF
	var ws: Vector3 = work_spot(rec)   # before he puts it down
	_put_down(t, job, str(rec["id"]), "Tom called %s back: no progress" % name)
	var spot: Vector3 = _job_point(job)
	var rows: Array = t.get("checks", [])
	rows.append([today, floori(fposmod(now, DAY_S) / 3600.0), jid, str(job.get("kind", "")), name, snappedf(spot.x, 1.0), snappedf(spot.z, 1.0), "no progress in an hour"])
	t["checks"] = rows
	_trim_checks(t)
	_log(t, "Tom called %s back from %s: no progress in an hour (he stood at %d, %d; the work spot %d, %d)" % [name, str(job.get("name", jid)),   # where he got stuck (Lane A #2768 run 5)
		int(pos.x) if pos != Vector3.INF else -1, int(pos.z) if pos != Vector3.INF else -1, int(ws.x) if ws != Vector3.INF else -1, int(ws.z) if ws != Vector3.INF else -1])
	var fails: int = 1

	if int(job.get("fails_day", -1)) == today:
		fails = int(job.get("fails", 0)) + 1
	job["fails"] = fails
	job["fails_day"] = today

	if fails < int(cc.get("check_fails", 3)) or int(job.get("day_hold", -1)) >= today:
		return

	job["hold_run"] = int(job.get("hold_run", 0)) + 1 if int(job.get("day_hold", -10)) == today - 1 else 1
	job["day_hold"] = today

	for wid in (job.get("workers", []) as Array).duplicate():
		_put_down(t, job, str(wid), "held for today: %d failed checks" % fails)

	if int(job["hold_run"]) >= int(cc.get("park_days", 3)):
		job["parked"] = true
		job["parked_day"] = today
		job["parked_crew"] = (t.get("staff", []) as Array).size()
		_log(t, "Pax parked %s: no progress for %d days; it stays on the board for a later plan" % [str(job.get("name", jid)), int(job["hold_run"])])
	else:
		_log(t, "Tom held %s for today: %d failed checks" % [str(job.get("name", jid)), fails])


# Where an order's work is (for the check rows): its front point, else its first stop or the site's spot; INF when none.
func _job_point(job: Dictionary) -> Vector3:
	for key in ["at", "a"]:
		if job.has(key) and typeof(job[key]) == TYPE_ARRAY and (job[key] as Array).size() >= 2:
			return Vector3(float(job[key][0]), 0.0, float(job[key][1]))

	if job.has("rect"):
		return Vector3(float(job["rect"].get("x", 0.0)), 0.0, float(job["rect"].get("z", 0.0)))

	return Vector3.ZERO


func _trim_checks(t: Dictionary) -> void:
	var days: int = int(cfg.get("pay", {}).get("ledger_days", 3))
	var rows: Array = t.get("checks", [])

	while rows.size() > 0 and int(rows[0][0]) < _day(_now()) - days:
		rows.pop_front()


# The admin report's "Jobs not getting done": each order with failed checks in the kept days, its count, its last reason, held or parked.
func _checks_said(t: Dictionary) -> String:
	_trim_checks(t)
	var by: Dictionary = {}
	var order: Array = []

	for row in t.get("checks", []):
		var jid: String = str(row[2])

		if not by.has(jid):
			by[jid] = {"n": 0, "row": row}
			order.append(jid)

		by[jid]["n"] = int(by[jid]["n"]) + 1
		by[jid]["row"] = row

	if order.is_empty():
		return ""

	var lines: Array = []
	var jobs: Dictionary = {}

	for job in t.get("jobs", []):
		jobs[str(job.get("id", ""))] = job

	for jid in order:
		var j: Dictionary = jobs.get(jid, {})
		var row: Array = by[jid]["row"]
		var state: String = "parked" if bool(j.get("parked", false)) else ("held today" if int(j.get("day_hold", -1)) >= _day(_now()) else "open")
		lines.append("%s (%s) | %d | %s, last %s at %d, %d, day %d %d:00 | %s" % [str(j.get("name", jid)), str(row[3]), int(by[jid]["n"]), str(row[7]), str(row[4]), int(row[5]), int(row[6]), int(row[0]) + 1, int(row[1]), state])

	return "\nJobs not getting done (Order | Failed checks | Last | State):\n" + "\n".join(lines)


# Tom's pay ledger (Dave 20 Dec 2026: he cannot see the NPCs' pay in play): in the town report (the admin press at the town), a row a
# worker a day for the last pay.ledger_days days: Day (game days since the server's world began, day 1 first), Worker, Value of resources
# (copper, the items.json value of the logs and stone he brought in), Salary (the base day wage), Bonus (output pay). No total column.
func _ledger(t: Dictionary) -> String:
	var rows: Array = []
	_trim_ledger(t)

	for row in t.get("ledger", []):
		rows.append("%d | %s | %d | %d | %d" % [int(row[0]) + 1, str(row[1]), int(row[2]), int(row[3]), int(row[4])])

	return "\nPay ledger (Day | Worker | Value of resources | Salary | Bonus):\n" + "\n".join(rows) if not rows.is_empty() else "\nPay ledger: no pay day yet."


# --- Tom's ledger (Dave 24 Dec 2026: "a ledger kept by tom... accounts page... town inventory page"; "a page listing all the building with a
# status column"; TOWN_PLAN_REVIEW.md problem 7, slice 4). The data side: ledger_pages(t) gives four pages as plain rows, for the admin
# town report now (_ledger_said) and for the client book in the hall later (dice thread; format in design/TOM_LEDGER_DATA.md in the project
# files). t.book holds the coin rows (sales, buys, outside meals, cash-outs, and one daily "other" row so the book balances to the funds) for
# pay.book_days days; t.book_totals the sums by kind since the founding. ---

func _book(t: Dictionary, kind: String, item: String, n: int, who: String, copper: int) -> void:
	if not t.has("book_funds"):
		t["book_funds"] = int(t.get("funds_copper", 0)) - copper   # the first row: the book starts from the funds before it

	var rows: Array = t.get("book", [])
	rows.append([_day(_now()), kind, item, n, who, copper])
	var days: int = int(cfg.get("pay", {}).get("book_days", 7))

	while rows.size() > 0 and int(rows[0][0]) < _day(_now()) - days:
		rows.pop_front()

	t["book"] = rows
	t["book_run"] = int(t.get("book_run", 0)) + copper
	var totals: Dictionary = t.get("book_totals", {})
	totals[kind] = int(totals.get(kind, 0)) + copper   # totals since the founding (or since the book began)
	t["book_totals"] = totals


# Each pay day before the wages: one "other" row for every coin change the book has no row for (tool sales, the trades' goods, inn rooms,
# player crew hires, cash wages, ...), so the book always balances to the change in funds (review #3070).
func _book_balance(t: Dictionary) -> void:
	if not t.has("book_funds"):
		t["book_funds"] = int(t.get("funds_copper", 0))
		t["book_run"] = 0
		return

	var other: int = int(t.get("funds_copper", 0)) - int(t["book_funds"]) - int(t.get("book_run", 0))

	if other != 0:
		_book(t, "other", "", 0, "", other)

	t["book_funds"] = int(t.get("funds_copper", 0))
	t["book_run"] = 0


# The four pages. accounts: {"funds", "town_cost", "accounts_total", "book": [[day, kind, item, n, who, copper]], "staff": [[name, role,
# balance, credited, spent, cashed]]}; inventory: [[good, have, quota, "short"|"enough"|"over"]]; buildings: [[name, status, done steps,
# all steps]]; staff: [[name, role, order, home, balance]].
func ledger_pages(t: Dictionary) -> Dictionary:
	var accts: Array = []
	var people: Array = []
	var total: int = 0

	for id in t.get("staff", []):
		var rec: Dictionary = staff.get(str(id), {})

		if rec.is_empty():
			continue

		var bal: int = int(rec.get("account_copper", 0))
		total += bal

		if _on_account(rec):
			accts.append([str(rec.get("name", id)), str(rec.get("role", "")), bal, int(rec.get("account_in", 0)), int(rec.get("account_out", 0)), int(rec.get("cashed_out", 0))])

		var job: Dictionary = order_of(rec)
		var home: String = _home_of(t, str(id))
		people.append([str(rec.get("name", id)), str(rec.get("role", "")), str(job.get("name", "")), str(cfg.get("works", {}).get(home, {}).get("name", home)) if home != "" else ("inn" if (t.get("works", []) as Array).has("inn") else "camp"), bal])

	var inv: Array = []
	var counted: Dictionary = t.get("inventory", {})
	var over: float = float(cfg.get("quota", {}).get("over_x", 1.5))

	for good in counted:   # the quota goods first, from the morning count
		var row: Array = counted[good]
		inv.append([str(good), int(row[0]), int(row[1]), "short" if int(row[0]) < int(row[1]) else ("over" if float(row[0]) > float(row[1]) * over else "enough")])

	var stock: Dictionary = _stock_now(t)   # then every other pile and crate, now, with no quota (review #3070)
	var names: Array = stock.keys()
	names.sort()

	for good in names:
		if not counted.has(good) and int(stock[good]) > 0:
			inv.append([str(good), int(stock[good]), -1, ""])

	return {"accounts": {"funds": int(t.get("funds_copper", 0)), "town_cost": int(t.get("town_cost", 0)), "accounts_total": total, "book": (t.get("book", []) as Array).duplicate(),
			"totals": (t.get("book_totals", {}) as Dictionary).duplicate(), "staff": accts},
		"inventory": inv, "buildings": _ledger_buildings(t), "staff": people}


# Every good the town holds now, by item id: the yard's goods piles and log piles (each log kind), the warehouse crates, the piles by the fire.
func _stock_now(t: Dictionary) -> Dictionary:
	var out: Dictionary = {}

	if items == null:
		return out

	var y: Dictionary = t.get("yard", {})

	for kind in (y.get("goods", []) as Array) + (y.get("pile_order", []) as Array):
		var item: String = items.town_item_id(int(kind))
		out[item] = int(out.get(item, 0)) + maxi(int(items.crew_pile_count(int(y.get("piles", {}).get(kind, -1)), str(t["id"]))), 0)

	for item in t.get("crates", {}):
		out[str(item)] = int(out.get(str(item), 0)) + _crate_count(t, str(item))

	for item in t.get("camp_piles", {}):
		out[str(item)] = int(out.get(str(item), 0)) + _camp_has(t, str(item))

	return out


# The buildings page (Dave 24 Dec 2026 statuses: planned, blueprinted, under construction, built, leased, owned, mortgaged, damaged,
# abandoned): each build order as planned (no site laid), blueprinted (site laid, nothing built), under construction, waiting for goods,
# built; a built house as mortgaged (owed) or owned (paid off); the farm field as leased while its lease is open. Then each main road with
# its pieces done of all. Damaged and abandoned come with the wear and repair slice.
func _ledger_buildings(t: Dictionary) -> Array:
	var rows: Array = []
	var homes: Dictionary = t.get("homes", {})

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) != "build" or bool(job.get("camp", false)):
			continue

		var left: int = (job.get("sites", []) as Array).size() + (job.get("waiting", []) as Array).size() + (0 if str(job.get("state", "")) == "done" else 1)
		var all: int = maxi(int(job.get("all_sites", 0)), left)
		job["all_sites"] = all   # the site count when first seen: the "n of m" base
		var w: String = str(job.get("works", ""))
		var status: String = "planned" if int(job.get("site", -1)) < 0 else ("blueprinted" if all == left and str(job.get("state", "")) == "open" else "under construction")

		if int(job.get("blocked_day", -1)) >= _day(_now()):
			status = "waiting for goods"

		if str(job.get("state", "")) == "done":
			status = "built"

			if homes.has(w):
				status = "mortgaged" if int(homes[w].get("owed", 0)) > 0 else "owned"
			elif w == "farmhouse" and (t.get("staff", []) as Array).any(func(id): return int(staff.get(str(id), {}).get("ledger_extra", {}).get("lease_left", 0)) > 0):
				status = "leased"

		rows.append([str(job.get("name", job.get("id", ""))), status, all - left, all])

	var seen: Array = (t.get("jobs", []) as Array).map(func(j): return str(j.get("works", "")))

	for row in cfg.get("town_list", {}).get("rows", []):   # the starter list's works with no order yet: planned
		var w: String = str(row[0])

		if cfg.get("works", {}).has(w) and not seen.has(w) and not (t.get("works", []) as Array).has(w):
			rows.append([str(cfg["works"][w].get("name", w)), "planned", 0, 0])

	for road in t.get("roads", []):
		if not road is Dictionary:
			continue

		var pre: String = "%s_%s_" % [t["id"], str(road.get("to", ""))]
		var pieces: Array = (t.get("jobs", []) as Array).filter(func(j): return str(j.get("kind", "")) == "road" and str(j.get("id", "")).begins_with(pre))
		var done: int = pieces.filter(func(j): return str(j.get("state", "")) == "done").size()
		rows.append([str(road.get("name", road.get("to", "road"))), "planned" if done == 0 else ("built" if done == pieces.size() else "under construction"), done, pieces.size()])

	return rows


# The pages as text for the admin town report.
func _ledger_said(t: Dictionary) -> String:
	var p: Dictionary = ledger_pages(t)
	var a: Dictionary = p["accounts"]
	var out: String = "\nTom's ledger, accounts: funds %d copper; staff accounts %d copper; town cost %d copper." % [int(a["funds"]), int(a["accounts_total"]), int(a["town_cost"])]

	for r in a["book"]:
		out += "\n  day %d | %s | %d %s | %s | %+d" % [int(r[0]) + 1, str(r[1]), int(r[3]), str(r[2]), str(r[4]), int(r[5])]

	if not (a["totals"] as Dictionary).is_empty():
		out += "\n  Since the founding: " + ", ".join((a["totals"] as Dictionary).keys().map(func(k): return "%s %+d" % [str(k), int(a["totals"][k])]))

	if not (a["staff"] as Array).is_empty():
		out += "\n  Accounts (Name | Role | Balance | Credited | Spent | Cashed out): " + "; ".join((a["staff"] as Array).map(func(r): return "%s | %s | %d | %d | %d | %d" % r))

	if not (p["inventory"] as Array).is_empty():
		out += "\nTom's ledger, inventory (Good | Have | Quota | State): " + "; ".join((p["inventory"] as Array).map(func(r): return ("%s | %d | %d | %s" % r) if int(r[2]) >= 0 else "%s | %d | - | -" % [r[0], r[1]]))

	if not (p["buildings"] as Array).is_empty():
		out += "\nTom's ledger, buildings (Name | Status | Steps): " + "; ".join((p["buildings"] as Array).map(func(r): return "%s | %s | %d of %d" % r))

	out += "\nTom's ledger, staff (Name | Role | Order | Home | Account): " + "; ".join((p["staff"] as Array).map(func(r): return "%s | %s | %s | %s | %d" % r))
	return out


# The ledger keeps only its last pay.ledger_days days. Trimmed at every pay day, not only when an admin reads the report: the ledger grew
# by a row a worker a day in town.json (save growth check, 22 Dec 2026).
func _trim_ledger(t: Dictionary) -> void:
	var days: int = int(cfg.get("pay", {}).get("ledger_days", 3))
	var book: Array = t.get("ledger", [])

	while book.size() > 0 and int(book[0][0]) < _day(_now()) - days:
		book.pop_front()


func plant(key: String, pos: Vector3) -> String:
	var reserve: float = float(cfg.get("reserve_m", 1500.0))

	for other in towns:
		if Vector2(pos.x - float(other["x"]), pos.z - float(other["z"])).length() < reserve + float(other["reserve_m"]):
			return "No town flag here: %s's land is too near (towns need %d m between flags)." % [other["name"], int(reserve + float(other["reserve_m"]))]

	var n: int = towns.size() + 1
	var t: Dictionary = {"id": "town_%d" % n, "name": "Town %d" % n, "x": pos.x, "z": pos.z, "reserve_m": reserve, "radius_m": float(cfg.get("radius_m", 200.0)),
		"founded_by": key, "founded_s": _now(), "founded_unix": int(Time.get_unix_time_from_system()), "funds_copper": start_funds(), "paydays": 0,
		"hall": null, "staff": [], "paid_day": _day(_now()), "log": []}
	towns.append(t)
	_log(t, "flag planted by %s at %d, %d; funds %d copper" % [key, int(pos.x), int(pos.z), int(t["funds_copper"])])
	var manager: Dictionary = _hire_role(t, "manager")   # the founder hires the manager at the flag (plan: priority list item 2)
	save()

	if roster_changed.is_valid():
		roster_changed.call()

	return "Town flag planted: %s. Circle %d m, land reserved %d m. %s is hired as manager; he hires the planner and the workers. Pax picks the town hall site when he has scanned the land (a press before that sets the hall where you aim; after it, a press gives the town report)." % [t["name"], int(t["radius_m"]), int(reserve), str(manager.get("name", "Nobody"))]


# Dave 24 Dec 2026 (cmsg_01CXrz1MQazDDtx9aw4upYFpXbdAiavMHVe31mGSrnGp1u): "the town planner [decides] where town hall goes". Once Pax has
# his centre (plan_centre: the hall site on the mountain side of the square) and no hall is set, he sets it there: the same set_hall as the
# admin press (staff stand spots, the yard survey). An admin-set hall is never moved. Plan: /mnt/project-files/design/TOWN_PLANNER_HALL_SITE_PLAN.md.
func _pax_sets_hall(t: Dictionary) -> void:
	var site: Array = t["centre"]["hall_site"]
	set_hall(t, Vector3(float(site[0]), 0.0, float(site[1])))

	if t["hall"] != null:
		_log(t, "Pax set the town hall at %d, %d" % [int(float(site[0])), int(float(site[1]))])
		_dirty = true


func set_hall(t: Dictionary, pos: Vector3) -> String:
	if Vector2(pos.x - float(t["x"]), pos.z - float(t["z"])).length() > float(t["radius_m"]):
		return "The town hall must stand inside %s's %d m circle." % [t["name"], int(t["radius_m"])]

	t["hall"] = {"x": pos.x, "z": pos.z}
	_log(t, "town hall set at %d, %d" % [int(pos.x), int(pos.z)])
	t.erase("survey_failed")
	var plan_said: String = ""

	if not _has_role(t, "planner"):
		plan_said = "Pax plans the work when the manager has hired him."
	elif not t.has("centre"):
		plan_said = "Pax is still scanning the map; he plans the work when he is done."   # _hire_next runs the survey after the centre
	elif not t.has("yard"):
		plan_said = survey(t)

	save()

	if npcs != null:
		for id in t["staff"]:
			if npcs.npcs.has(str(id)):
				npcs.npcs[str(id)]["home"] = stand_spot(staff[str(id)])   # the staff now stand by the hall, not the flag

	return "%s town hall set. %s" % [t["name"], plan_said]


# Town names (town founding review S6, 23 Dec 2026; plan /mnt/project-files/design/TOWN_NAME_PLAN.md): every town was "Town N". In chat,
# "/townname <name>" inside a town's circle: the founder names it once; an admin may rename any town. 3 to 24 letters (as a clan name),
# letters, digits, spaces, ' and - only; no two towns share a name. The staff's talk ({town}) is made again. What the player is told.
const TOWN_NAME_MIN := 3
const TOWN_NAME_MAX := 24


func rename(key: String, pos: Variant, raw: String, is_admin: bool) -> String:
	if pos == null:
		return ""

	var t: Dictionary = town_at((pos as Vector3).x, (pos as Vector3).z)

	if t.is_empty():
		return "Stand inside a town's circle to name it."

	if not is_admin and str(t.get("founded_by", "")) != key:
		return "Only the founder of %s can name it." % str(t["name"])

	if not is_admin and bool(t.get("named", false)):
		return "%s already has its name." % str(t["name"])

	var name: String = clean_town_name(raw)

	if name.length() < TOWN_NAME_MIN:
		return "A town's name needs %d to %d letters: letters, digits, spaces, ' and -. Say: /townname Riverholt" % [TOWN_NAME_MIN, TOWN_NAME_MAX]

	for other in towns:
		if other != t and str(other["name"]).to_lower() == name.to_lower():
			return "There is already a town called %s." % name

	var was: String = str(t["name"])
	t["name"] = name
	t["named"] = true
	add_talk_all()   # the staff say the new name ({town})
	_log(t, "the town is named %s (was %s)" % [name, was])
	_dirty = true
	return "%s is now called %s." % [was, name]


# The kept characters of a town name, spaces made single, at most TOWN_NAME_MAX.
static func clean_town_name(raw: String) -> String:
	var out: String = ""

	for i in raw.length():
		var c: int = raw.unicode_at(i)
		var ok: bool = (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 39 or c == 45 or (c >= 192 and c != 215 and c != 247 and c < 0x2000)

		if c == 32 and not out.ends_with(" ") and out != "":
			out += " "
		elif ok:
			out += raw[i]

	return out.strip_edges().left(TOWN_NAME_MAX).strip_edges()


# The founding funds (coordinator 22 Dec 2026, cloud town sim: 390 copper fell to 251 at the first pay day with no income before the first
# log sale, days away): start_funds.days of the wages of the crew hired before that sale (the staff rows of start_funds.roles; of the
# guards only guards.min), times pay_margin for the output pay over wage_copper (the sim's first pay day: 139 paid for 110 listed).
func start_funds() -> int:
	var sf: Dictionary = cfg.get("start_funds", {})
	var roles: Array = sf.get("roles", ["manager", "planner", "worker"])
	var guards: int = int(cfg.get("guards", {}).get("min", 2))
	var day: int = 0

	for row in cfg.get("staff", []):
		var role: String = str(row.get("role", "worker"))

		if role == "guard":
			if guards <= 0:
				continue

			guards -= 1

		if roles.has(role):
			day += int(row.get("wage_copper", 0))

	return ceili(float(day) * float(sf.get("pay_margin", 1.0)) * float(sf.get("days", 6)))


# What the town keeps back when Tom buys (tools, site goods, the horse, a guard's weapon): tools.tool_reserve_days of the staff's wages; but
# until the first sale of yard goods (goods_sold), the pay days left of start_funds.days, times pay_margin, so the founding funds pay
# the wages up to that sale (review of #2829: pay days, not calendar days, as a day off pays no wages). A town from before this
# change (no "paydays") keeps the old reserve.
func _buy_reserve(t: Dictionary) -> int:
	var sf: Dictionary = cfg.get("start_funds", {})
	var days: int = int(cfg.get("tools", {}).get("tool_reserve_days", 1))

	if bool(t.get("goods_sold", false)) or not t.has("paydays"):
		return _wages_a_day(t) * days

	var left: int = maxi(days, int(sf.get("days", 6)) - int(t["paydays"]))
	return ceili(float(_wages_a_day(t)) * float(sf.get("pay_margin", 1.0)) * float(left))


# The staff rows of town.json with this role (in order).


func _rows_of(role: String) -> Array:
	return (cfg.get("staff", []) as Array).filter(func(row): return str(row.get("role", "worker")) == role)


func _has_role(t: Dictionary, role: String) -> bool:
	for id in t["staff"]:
		if str(staff.get(str(id), {}).get("role", "")) == role:
			return true

	return false


# The town grows with its work (Dave 22 Dec 2026: "everything required to make the town run itself and grow"; thread picks, open to Dave): at
# the wage pay Tom counts, for each role in growth.roles, the claimable orders (not growth.skip_kinds; the pay comes before the shift's claims,
# so none is held then). When they were at least growth.backlog more than the role's hands on two pay days in a row, a bed is free (_beds_free)
# and the funds hold growth.hire_days days of wages with the new one, he hires one more of that role (its last staff row, a new name). One hire
# a day at most. No miner while the miners build (the wagon, not the hands, holds the digs back).
func _grow_staff(t: Dictionary) -> void:
	var gc: Dictionary = cfg.get("growth", {})

	if gc.is_empty() or not _has_role(t, "planner"):
		return

	var free: Dictionary = {}

	for r in gc.get("roles", ["worker", "miner"]):
		free[str(r)] = 0

	for job in t.get("jobs", []):
		_order_ready(job)
		var job_role: String = _job_role(str(job.get("kind", "")))

		if free.has(job_role) and not (gc.get("skip_kinds", []) as Array).has(str(job.get("kind", ""))) \
				and _claimable(t, job) and not _waits_for_roads(t, job):
			free[job_role] = int(free[job_role]) + 1

	var was: Dictionary = t.get("free_orders", {})
	t["free_orders"] = free

	if _beds_free(t) <= 0:
		growth.settled(t)   # no free bed today: the settler wait starts again
		return

	for role in free:
		var rows: Array = _rows_of(role)

		if rows.is_empty() or not _has_role(t, role) or mini(int(free[role]), int(was.get(role, 0))) - (_role_count(t, role) - hire.hired_count(t, role)) < int(gc.get("backlog", 3)):   # G14: a hired worker takes no town order
			continue   # orders beyond the hands (gate review #2798: off shift no order is held, so "nobody holds it" counted them all). The first miners come with the mining stage (_hire_next)

		if role == "miner" and t.has("miners_build"):
			continue   # the miners build while the digs wait for the wagon: more miners do not help

		var row: Dictionary = (rows.back() as Dictionary).duplicate()
		row.erase("name")   # a new face: a name from worker_names

		if int(t["funds_copper"]) < (_wages_paid_a_day(t) + _day_wage(row)) * int(gc.get("hire_days", 5)):
			return

		var rec: Dictionary = _hire(t, row)
		t["last_hire_s"] = _now()
		_log(t, "Tom hired %s: %d %s orders waited for %d hands two days" % [str(rec.get("name", "")), int(free[role]), role, _role_count(t, role) - 1])

		if roster_changed.is_valid():
			roster_changed.call()

		return

	_settler_hire(t)


# Growth past the hamlet (TOWN_GROWTH_PAST_HAMLET_PLAN.md rule 7): no backlog hire today, but a bed was free on expand.settler_days pay days
# and the next stage needs residents: Tom hires one worker for the room alone, when the funds hold growth.hire_days of wages with him.
func _settler_hire(t: Dictionary) -> void:
	if not growth.settler_due(t, _beds_free(t) > 0):
		return

	var rows: Array = _rows_of("worker")

	if rows.is_empty():
		return

	var row: Dictionary = (rows.back() as Dictionary).duplicate()
	row.erase("name")   # a new face

	if int(t["funds_copper"]) < (_wages_paid_a_day(t) + _day_wage(row)) * int(cfg.get("growth", {}).get("hire_days", 5)):
		return

	var rec: Dictionary = _hire(t, row)
	t["last_hire_s"] = _now()
	growth.settled(t)
	_log(t, "Tom hired %s: a free bed, and the town needs residents (%d of %d)" % [str(rec.get("name", "")), growth.residents(t), growth.residents_needed(t)])

	if roster_changed.is_valid():
		roster_changed.call()


# A day's pay of a staff row as paid (gate review #2798): on output, base_copper and about piece_day_copper of pieces; else its wage.
func _day_wage(rec: Dictionary) -> int:
	if _on_output(rec):
		return int(cfg["pay"].get("base_copper", 16)) + int(cfg["pay"].get("piece_day_copper", 0))

	return int(rec.get("wage_copper", 0))


func _wages_paid_a_day(t: Dictionary) -> int:
	var n: int = 0

	for id in t.get("staff", []):
		n += _day_wage(staff.get(str(id), {}))

	return n


# The beds the town has for its staff: the inn plan's beds (growth.bed_bps) once the inn stands, else the camp's (camp.beds); less the staff
# who sleep there (those with a home that stands sleep in it).
func _beds_free(t: Dictionary) -> int:
	var beds: int = int(cfg.get("camp", {}).get("beds", 12))

	if (t.get("works", []) as Array).has("inn"):
		beds = _plan_beds(str(cfg.get("works", {}).get("inn", {}).get("plan", ""))).size()

	return beds - (t.get("staff", []) as Array).filter(func(sid): return _home_of(t, str(sid)) == "").size()


# A tradesperson of the town (Town trades design T4: the hunter, the butcher): Tom hires one once the works in cfg[key].after_works stand
# and the funds hold cfg[key].hire_days of wages.
func _hire_trade(t: Dictionary, role: String, key: String) -> void:
	var hc: Dictionary = cfg.get(key, {})
	var ready: bool = not hc.is_empty() and not _has_role(t, role) and int(t.get("funds_copper", 0)) >= _wages_a_day(t) * int(hc.get("hire_days", 3)) and _larder_holds(t)

	for w in hc.get("after_works", []):
		ready = ready and (t.get("works", []) as Array).has(str(w))

	if not ready:
		return

	if not _hire_role(t, role).is_empty() and roster_changed.is_valid():
		roster_changed.call()


# Dave 24 Dec 2026 (TOWN_PLAN_REVIEW.md problem 9 step 4): before a trade is hired, the larder holds forage.trade_larder_days of meals for
# the whole staff (forage.meal_items each a day). No forage block: no check.
func _larder_holds(t: Dictionary) -> bool:
	var fc: Dictionary = cfg.get("forage", {})

	if fc.is_empty():
		return true

	return _larder_count(t) >= int(fc.get("meal_items", 4)) * (t.get("staff", []) as Array).size() * int(fc.get("trade_larder_days", 3))


# Hires the first not yet hired row of this role ({} when all are hired).
func _hire_role(t: Dictionary, role: String) -> Dictionary:
	var have: int = 0

	for id in t["staff"]:
		if str(staff.get(str(id), {}).get("role", "")) == role:
			have += 1

	var rows: Array = _rows_of(role)

	if have >= rows.size():
		return {}

	t["last_hire_s"] = _now()
	return _hire(t, rows[have])


# The manager's hiring (plan: priority list items 3 and 4): the planner hire_after_h.planner game hours after the manager, then every worker
# row hire_after_h.workers game hours after the planner. Then, once the hall is set, Pax sets the orders.
# The town's decisions, Tom's and Pax's (TOWN_WORK_SYSTEM.md "Who makes the orders", Dave 20 Dec 2026): the hires and the orders on the board.
# Rules now; later an AI Tom and Pax replace them one decision at a time. The workers' side (take_order, plan, the step functions) only carries orders out.
func _hire_next(t: Dictionary, now: float) -> void:
	_crew_check(t, now)   # Tom's hourly look at the crew (S8)
	var gaps: Dictionary = cfg.get("hire_after_h", {})
	var since_h: float = (now - float(t.get("last_hire_s", t.get("founded_s", 0.0)))) / 3600.0
	var hired: Dictionary = {}

	if not _has_role(t, "manager"):
		return

	if not _has_role(t, "planner"):
		if since_h >= float(gaps.get("planner", 1.0)):
			hired = _hire_role(t, "planner")
	elif not _has_role(t, "keeper") and not _rows_of("keeper").is_empty():
		# The Store Master (Dave 25 Dec 2026: "a store master who stands with tom and pax who is responsible for keeping track of stores and
		# where they are stored. This way players can buy and sell stuff to him also"): hired right after Pax.
		hired = _hire_role(t, "keeper")

		if not hired.is_empty():
			_log(t, "Tom hired %s as the Store Master" % str(hired.get("name", "")))
	elif since_h >= float(gaps.get("workers", 1.0)):
		var row: Dictionary = _hire_role(t, "worker")

		while not row.is_empty():
			hired = row
			row = _hire_role(t, "worker")

		if hired.is_empty() and _yard_done(t) and since_h >= float(gaps.get("miners", 1.0)) and not _mountain_road(t).is_empty():   # stage 5: the miners once the yard is ready for their goods (none without a road to the mountains)
			row = _hire_role(t, "miner")

			while not row.is_empty():
				hired = row
				row = _hire_role(t, "miner")

	if not hired.is_empty():
		_dirty = true

		if roster_changed.is_valid():
			roster_changed.call()

	if _has_role(t, "planner") and not t.has("centre"):
		if t.has("places") and not t.has("scan_run"):
			plan_centre(t)   # Pax's first work, the tick after the scan's last part: the hall site and the town centre (plan: priority list items 5 to 7)
			_dirty = true
		else:
			_scan_some(t)
	elif plan_next_road(t):   # then one main road a tick, then the logging
		_dirty = true

	if t.has("rock_fix") and _has_role(t, "planner") and _rock_seek(t):
		_quarry_fix(t)   # the live repair's rock survey ended (_repair_live)

	if t["hall"] == null and t.has("centre") and (t["centre"] as Dictionary).has("hall_site") and _has_role(t, "planner"):
		_pax_sets_hall(t)   # the town planner picks the hall site (Dave 24 Dec 2026); no admin press needed

	if t.has("centre") and not t.has("startup") and cfg.has("startup"):
		_plan_startup(t)   # the first days' orders (Dave 21 Dec 2026): stone tools to sell, then the centre cleared
		_dirty = true

	if t["hall"] != null and t.has("centre") and not t.has("yard") and not bool(t.get("survey_failed", false)) and _has_role(t, "planner"):
		survey(t)
		_dirty = true

	if _has_role(t, "miner") and not t.has("mining") and t.has("roads") and not t.has("roads_todo"):
		plan_mining(t)
		_dirty = true

	if t.has("carting") and not t.has("sawmill") and _has_role(t, "planner"):
		t["sawmill"] = {"state": "seek"}   # stage 8: Pax looks for the sawmill's spot at the water
		_dirty = true

	if str(t.get("sawmill", {}).get("state", "")) == "none" and _day(_now()) >= int(t["sawmill"].get("retry_day", 0)):
		t["sawmill"] = {"state": "seek"}   # Pax looks again
		_dirty = true

	if str(t.get("sawmill", {}).get("state", "")) == "seek":
		t["sawmill"]["tick"] = int(t["sawmill"].get("tick", 0)) + 1

		if posmod(int(t["sawmill"]["tick"]), maxi(int(cfg.get("works", {}).get("sawmill", {}).get("seek_every_ticks", 3)), 1)) == 0:
			_seek_sawmill(t)   # one tick in three (Lane A #2716: a seek tick is about 15 ms)

	var guard: Dictionary = _hire_role(t, "guard") if _yard_done(t) and _role_count(t, "guard") < _guards_needed(t) \
			and int(t.get("funds_copper", 0)) >= _wages_a_day(t) * int(cfg.get("guards", {}).get("hire_days", 3)) else {}

	_hire_trade(t, "hunter", "hunt")
	_hire_trade(t, "butcher", "butcher")

	if str(t.get("inn", {}).get("state", "")) == "built" and _role_count(t, "innkeeper") < _rows_of("innkeeper").size() and int(t.get("funds_copper", 0)) >= _wages_a_day(t):
		var host: Dictionary = _hire_role(t, "innkeeper")   # the inn's keeper and helper, one at a time (inn_staff)

		if not host.is_empty():
			_log(t, "Tom hired %s for the inn" % str(host.get("name", "")))

			if roster_changed.is_valid():
				roster_changed.call()

	temple.hire(t)   # the temple keeper, once the temple stands

	if not guard.is_empty():   # guards (Dave 20 Dec 2026: "guards to maintain the peace and patrol the roads")
		_arm_new_guard(t, guard)
		_log(t, "Tom: the town has %d guards for %d staff" % [_role_count(t, "guard"), (t["staff"] as Array).size()])

		if roster_changed.is_valid():
			roster_changed.call()

	if t.has("centre") and cfg.has("forage") and _role_count(t, "gatherer") < int(cfg["forage"].get("day1", 1)) and _role_count(t, "gatherer") < _rows_of("gatherer").size():
		_hire_gatherer(t)   # the town's foragers from day 1 (Dave 24 Dec 2026: "probably the most important first thing"), food to the larder by the fire

	_forage_home(t)   # the yard stands: the gathering order moves there

	if _has_role(t, "gatherer") and _yard_done(t) and not t.has("handcart") and cfg.get("works", {}).has("handcart"):
		t["handcart"] = {"state": "site"}   # his handcart (Dave 22 Dec 2026: "gatherers probably use hand wagons"), built in the yard like the wagon
		_dirty = true

	if (t.get("works", []) as Array).has("sawmill") and not _has_role(t, "sawyer") and not _rows_of("sawyer").is_empty():
		_hire_role(t, "sawyer")   # the town's sawyer, once the mill stands

		if roster_changed.is_valid():
			roster_changed.call()

		t["jobs"].append({"id": "%s_saw" % t["id"], "kind": "saw", "name": "sawing", "at": t["sawmill"]["at"], "prio": 0, "after": []})
		_order_ready(t["jobs"].back())
		_dirty = true

	if (t.get("works", []) as Array).has("sawmill") and t.has("mining") and t.has("yard") and not t.has("wagon"):
		t["wagon"] = {"state": "site"}   # the wagon hauler (Dave 20 Dec 2026), once the town saws its own lumber
		_lift_drops(t)
		_dirty = true

	var placed: bool = false   # one site try a tick (Lane A #2720: the wagon's and the smithy's in one tick made a 32 ms tick)

	if str(t.get("wagon", {}).get("state", "")) == "site" and _day(_now()) >= int(t["wagon"].get("retry_day", 0)):
		_place_in_yard(t, "wagon")   # one spot a tick
		placed = true
		_dirty = true

	if not placed and str(t.get("handcart", {}).get("state", "")) == "site" and _day(_now()) >= int(t["handcart"].get("retry_day", 0)):
		_place_in_yard(t, "handcart")   # the gatherer's handcart: one spot a tick
		placed = true
		_dirty = true

	if (t.get("works", []) as Array).has("wagon") and int(t.get("horses", 0)) > 0 and not _has_role(t, "carter") and not _rows_of("carter").is_empty():
		_start_carter(t)

	if (t.get("works", []) as Array).has("sawmill") and t.has("yard") and not t.has("blacksmith") and _near_lot_ready(t, "blacksmith"):
		t["blacksmith"] = {"state": "site"}   # the town's own smithy (Dave 19 Dec 2026: the blacksmith and the sawmill), after the sawmill
		_dirty = true

	if not placed and str(t.get("blacksmith", {}).get("state", "")) in ["site", "placing"] and str(t.get("wagon", {}).get("state", "")) != "site" and _day(_now()) >= int(t["blacksmith"].get("retry_day", 0)):
		if cfg.get("works", {}).get("blacksmith", {}).has("plan"):
			placed = _place_plan(t, "blacksmith")   # the Blacksmith shop plan (Dave 20 Dec 2026: every town building a blueprint): shop, forge shed, house, yard
		else:
			_place_in_yard(t, "blacksmith")   # one spot a tick, never in the same tick as the wagon's
			placed = true
		_dirty = true

	if (t.get("works", []) as Array).has("blacksmith") and not _has_role(t, "smith") and not _rows_of("smith").is_empty():
		_start_smith(t)

	# The smith's smelter and kiln (Dave 20 Dec 2026: the smith smelts the mines' copper; make before buy): once the smithy stands, Pax lays the
	# Primitive smelter, then the Primitive kiln, at the shop's free yard spots; the workers build them like the smithy; the smith works them.
	# Then the second tier (Dave 20 Dec 2026: "The second tier Forge and smelter can make iron stuff"): the Improved smithy and the Improved
	# smelter, once the works in after_works stand and the funds hold upgrade_days of wages (Dave 20 Dec 2026, upgrades: money first; no
	# guards in the town yet).
	for w in STATIONS + _trade_stations():   # and each trade shop's stations (works rows with "station"; Town_Trades_Design.md 3.2)
		var wc: Dictionary = cfg.get("works", {}).get(w, {})
		var ready: bool = t.get(str(wc.get("near", "blacksmith")), {}).has("yaw") and not t.has(w) and int(t.get("funds_copper", 0)) >= _wages_a_day(t) * int(wc.get("upgrade_days", 0)) \
			and (int(wc.get("upgrade_days", 0)) == 0 or _upgrade_ok(t))   # an upgrade stage: money, staff and guards first

		for need in wc.get("after_works", ["blacksmith"]):
			ready = ready and (t.get("works", []) as Array).has(str(need))

		if ready:
			t[w] = {"state": "site"}
			_dirty = true

		if not placed and str(t.get(w, {}).get("state", "")) == "site" and _day(_now()) >= int(t[w].get("retry_day", 0)):
			_place_beside(t, w)
			placed = true
			_dirty = true

	_reopen_left_out(t)
	_farm_tick(t)   # trade stage T3a: Pax's farm and its farmer

	# The town's buildings from blueprints (Dave 20 Dec 2026: the town hall and the inn first; every town building is a blueprint): once the yard
	# holds stock, Pax lays the town hall's plan at the hall site, then the inn's beside the centre, then the pavilion's over the founding stone
	# (Dave 20 Dec 2026); the workers build them from the ground up. Dave 21 Dec 2026: "roads first then we need pax to place the Blue prints
	# for our buildings as he plans them": Pax lays the plans once the town's roads are done (no longer after the yard).
	var after: Dictionary = {"inn": "town_hall", "warehouse": "inn", "pavilion": "warehouse", "job_board": "pavilion", "temple": "pavilion"}   # each laid out after this one is

	for w in ["town_hall", "inn", "warehouse", "pavilion", "job_board", "temple"]:   # built by the ladder (Dave 22 Dec 2026: hall, inn, sawmill, warehouse, smithy, kiln, smelter, pavilion)
		var prev: String = str(after.get(w, ""))

		if w == "temple" and not temple.due(t):
			continue   # the temple waits for its stage (town_temple.gd)

		if not t.has(w) and t.has("centre") and _road_stage(t) == "town" and (prev == "" or str(t.get(prev, {}).get("state", "site")) not in ["site", "placing"]):
			t[w] = {"state": "site"}
			_dirty = true

		if not placed and str(t.get(w, {}).get("state", "")) in ["site", "placing"] and _day(_now()) >= int(t[w].get("retry_day", 0)):
			placed = _place_plan(t, w)   # a lot that is still being levelled lets the next building's step run (Lane A #2724)

	board.tick(t)   # the job board's sign carries its name (after a restart too)
	walls.tick(t)   # the town wall: laid once the town is rich enough to draw a raid; its gates shut at night (town_walls.gd)
	# The trade shops (Dave 22 Dec 2026: each trade gets a shop; Town_Trades_Design.md): the works rows with "trade", in prio order, each laid
	# out once the smithy (then the shop before it) is laid out, beside the warehouse (near_lot). Built by the ladder.
	var before: String = "blacksmith"

	for w in _trade_works():
		if not t.has(w) and _shop_may_follow(t, before) and _near_lot_ready(t, w):
			t[w] = {"state": "site"}
			_dirty = true

		if not placed and str(t.get(w, {}).get("state", "")) in ["site", "placing"] and _day(_now()) >= int(t[w].get("retry_day", 0)):
			placed = _place_plan(t, w)

		before = w

	_houses_step(t, placed)
	_trades_move_in(t)
	_miners_switch(t)
	growth.plan_streets(t)   # Pax: one more side street when the free house lots run low (town_growth.gd)

	if not t.has("carting") and _yard_done(t) and t.get("jobs", []).any(func(j): return str(j.get("kind", "")) == "log"):
		plan_carting(t)
		_dirty = true


# The trade's tradesperson, once its shop stands and the funds hold hire_days of wages (Town_Trades_Design.md 3.3 and 6): the works row's
# "staff" vendor moves in from the beach (TownTrades.move_vendor_to_staff); no such vendor: the server makes a new NPC (Dave 22 Dec 2026).
func _trades_move_in(t: Dictionary) -> void:
	for w in _trade_works():
		var row: Dictionary = cfg["works"][w].get("staff", {})

		if row.is_empty() or str(t.get(w, {}).get("state", "")) != "built" or int(t.get("funds_copper", 0)) < _wages_a_day(t) * int(row.get("hire_days", 3)) \
				or (t["staff"] as Array).any(func(id): return str(staff.get(str(id), {}).get("shop", "")) == w):
			continue

		var rec: Dictionary = TownTrades.move_vendor_to_staff(self, t, str(row.get("vendor", "")), str(row["role"]), row)

		if rec.is_empty():
			rec = _hire(t, row)

		rec["shop"] = w
		_shelves_set.erase(str(t["id"]))   # the moved vendor's shelf switches off at the next tick, not at the next wage pay (review: refill from nothing till then)
		_dirty = true

		if row.has("order"):   # the trade's one order at its shop (the baker's "bake": TownTrades.bake_step)
			t["jobs"].append({"id": "%s_%s_order" % [t["id"], w], "kind": str(row["order"]), "name": str(row.get("order_name", row["order"])), "at": t[w].get("at", [0.0, 0.0]),
				"prio": 0, "after": [], "stock": {}, "spare": {}})
			_order_ready(t["jobs"].back())

		if roster_changed.is_valid():
			roster_changed.call()


# Tom's offers with the moved vendors' shops (the town's own) left out while an outside seller offers the item (Town_Trades_Design.md 3.3;
# Dave 20 Dec 2026: the 20% share from outside sellers). No outside seller (the flour only Marga stocked): hers stay, so the baker is not stuck.
func _outside_first(offers: Array) -> Array:
	var outside: Array = offers.filter(func(o): return not staff.has(str(o[0])))
	return outside if not outside.is_empty() else offers


# The trade shops' stations (works rows with "station", near their shop), placed and built like the smith's (_place_beside).
func _trade_stations() -> Array:
	var works: Dictionary = cfg.get("works", {})
	return works.keys().filter(func(w): return (works[w] as Dictionary).has("station"))


# The trade shop works (rows with "trade"), the lowest prio first.
func _trade_works() -> Array:
	var works: Dictionary = cfg.get("works", {})
	var out: Array = works.keys().filter(func(w): return (works[w] as Dictionary).has("trade"))
	out.sort_custom(func(a, b): return int(works[a].get("prio", 0)) < int(works[b].get("prio", 0)))
	return out


# The town's smith, once the smithy stands, and his one order.
func _start_smith(t: Dictionary) -> void:
	_hire_role(t, "smith")

	if roster_changed.is_valid():
		roster_changed.call()

	t["jobs"].append({"id": "%s_smith" % t["id"], "kind": "smith", "name": "smithing", "at": t["blacksmith"]["at"], "prio": 0, "after": [], "stock": {}, "spare": {}})
	_order_ready(t["jobs"].back())
	_dirty = true


# The town's driver, once it has the wagon and the horse, and his one order.
func _start_carter(t: Dictionary) -> void:
	_hire_role(t, "carter")

	if roster_changed.is_valid():
		roster_changed.call()

	t["jobs"].append({"id": "%s_wagon" % t["id"], "kind": "wagon", "name": "the wagon", "prio": 0, "after": [], "cargo": {}})
	_order_ready(t["jobs"].back())
	_dirty = true


func _yard_done(t: Dictionary) -> bool:
	for job in t.get("jobs", []):
		if str(job["id"]) == "%s_yard1" % t["id"]:
			return str(job.get("state", "")) == "done"

	return false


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

	var woman: bool = bool(row["woman"]) if row.has("woman") else _next_is_woman(t, rng)
	var names_key: String = "worker_names_women" if woman else "worker_names"
	var used: Array = (t["staff"] as Array).map(func(sid): return str(staff.get(str(sid), {}).get("name", "")))
	var pool: Array = (cfg.get(names_key, ["Worker"]) as Array).filter(func(n): return not used.has(str(n)))   # Lane A #2732: no two staff share a name

	if pool.is_empty():
		pool = cfg.get(names_key, ["Worker"])

	var name: String = str(row["name"]) if row.has("name") else str(pool[rng.randi() % pool.size()])   # luck-exempt: the creation roll of a town NPC
	var rec: Dictionary = {"id": id, "town": t["id"], "name": name, "role": role, "outfit": str(row.get("outfit", "")), "traits": traits, "skills": skills,
		"wage_copper": int(row.get("wage_copper", 0)), "hired_s": _now(), "paid_day": _day(_now()), "slot": slot}

	if woman:   # drawn on the women's body with a hair style from town.json women_hair (Dave 20 Dec 2026: "even men/women")
		var hairs: Array = cfg.get("women_hair", [""])
		rec["body"] = str(cfg.get("women_body", "body_2"))
		rec["hair"] = str(hairs[rng.randi() % hairs.size()])   # luck-exempt: a look, no player roll
	_start_tools(rec)
	staff[id] = rec
	(t["staff"] as Array).append(id)
	_log(t, "hired %s (%s), wage %d copper a day" % [name, role, rec["wage_copper"]])
	_add_to_npcs(rec)
	return rec


# Even men and women in each town (Dave 20 Dec 2026): a hire with no fixed row "woman" is the one the staff has fewer of; a tie is the town's
# own coin (rng, so the record never rerolls). Older staff records with no "body" count as men.
func _next_is_woman(t: Dictionary, rng: RandomNumberGenerator) -> bool:
	var women: int = 0

	for sid in t["staff"]:
		women += 1 if is_woman(staff.get(str(sid), {})) else 0

	var men: int = (t["staff"] as Array).size() - women
	return rng.randf() < 0.5 if women == men else women < men   # luck-exempt: who the town hires, no player roll


static func is_woman(rec: Dictionary) -> bool:
	return rec.has("body")


# 0..100 around 50, moved by the role's weight; two dice so most land near the middle and every worker still differs.
static func _rolled(rng: RandomNumberGenerator, weight: int) -> int:
	return clampi(int(round((rng.randf_range(20.0, 80.0) + rng.randf_range(20.0, 80.0)) * 0.5)) + weight, 0, 100)   # luck-exempt: the creation roll of a town NPC


func _add_to_npcs(rec: Dictionary) -> void:
	if npcs == null:
		return

	if rec.has("vendor"):
		npcs.make_town_npc(str(rec["id"]), stand_spot(rec))   # a vendor who moved in keeps the NPC, its talk and its shop (TownTrades)
		return

	npcs.add_town_npc(str(rec["id"]), str(rec["name"]), str(rec["role"]), str(rec["outfit"]), stand_spot(rec), str(rec.get("body", "")), str(rec.get("hair", "")))
	_add_talk(rec)
	family.tag(town_of(str(rec.get("town", ""))), rec)   # NPC families F1: the talk header "Bryn Miller, 27, young adult" (town_family.gd said_name)


# Every staff NPC's talk (after the dialogue server is set up; a hire adds its own).
func add_talk_all() -> void:
	for id in staff:
		if not staff[id].has("vendor"):
			_add_talk(staff[id])


# The role's talk tree from town_talk.json, {name} and {town} filled in, given to the dialogue server under the NPC's id.
func _add_talk(rec: Dictionary) -> void:
	if str(rec.get("role", "")) == "innkeeper" and trade != null and trade.has_method("add_shop"):
		trade.add_shop(str(rec["id"]), cfg.get("inn_staff", {}).get("shop", {}))   # the inn's kitchen: meals and drinks to buy

	if str(rec.get("role", "")) == "keeper" and trade != null and trade.has_method("add_shop"):
		trade.add_shop(str(rec["id"]), cfg.get("works", {}).get("warehouse", {}).get("shop", {}))   # the warehouse's goods to buy (keeper_stock)
		trade.warehouse = keeper_stock
		trade.warehouse_take = keeper_take
		trade.warehouse_paid = keeper_paid
		trade.warehouse_wants = keeper_wants
		trade.warehouse_till = keeper_till
		trade.warehouse_bought = keeper_bought

	if dialogue == null:
		return

	if _talk.is_empty() and FileAccess.file_exists(TALK_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TALK_PATH))
		_talk = parsed.get("roles", {}) if typeof(parsed) == TYPE_DICTIONARY else {}

	var tree: Variant = _talk.get(str(rec.get("role", "")), _talk.get("worker", {}))

	if typeof(tree) != TYPE_DICTIONARY or (tree as Dictionary).is_empty():
		return

	var t: Dictionary = town_of(str(rec.get("town", "")))
	var filled: Dictionary = _fill_talk(tree, str(rec.get("name", "")), str(t.get("name", "the town")))
	filled["npc"] = str(rec["id"])
	board.add_choices(str(rec.get("role", "")), filled)   # "I bring word from the job board." (and the keeper's hand-in)
	TownNotice.add_choices(str(rec.get("role", "")), filled)   # Pax: "What is the town working on?" (F3); Tom's follows "What does the town need?"
	admin_talk.add_choices(str(rec.get("role", "")), filled)   # Tom: "Show me the town books." (the ledger and the work list), an admin only
	var post: Dictionary = filled.get("nodes", {}).get("post", {})

	if bool(t.get("in_debt", false)) and filled.get("nodes", {}).has("funds") and post.has("choices"):   # a town in debt: Tom and the keeper say so (S5)
		var ask: Dictionary = {"text": "How is %s doing?" % str(t.get("name", "the town")), "goto": "funds"}
		var need: Dictionary = filled.get("nodes", {}).get("yard_need", {})

		if need.has("choices"):   # Tom: after "What does the town need?" (his first page is at the client's 9 choices)
			need["choices"] = [ask] + (need["choices"] as Array)   # a new array: yard_give shares the old one
		else:
			(post["choices"] as Array).insert(maxi((post["choices"] as Array).size() - 1, 0), ask)
	dialogue.add_tree(str(rec["id"]), filled)


static func _fill_talk(v: Variant, name: String, town: String) -> Variant:
	if typeof(v) == TYPE_STRING:
		return (v as String).replace("{name}", name).replace("{town}", town)

	if typeof(v) == TYPE_ARRAY:
		return (v as Array).map(func(x): return _fill_talk(x, name, town))

	if typeof(v) == TYPE_DICTIONARY:
		var out: Dictionary = {}

		for k in v:
			out[k] = _fill_talk(v[k], name, town)

		return out

	return v


# --- Where things are ---

func town_at(x: float, z: float) -> Dictionary:
	for t in towns:
		if Vector2(x - float(t["x"]), z - float(t["z"])).length() <= float(t["radius_m"]):
			return t

	return {}


# Goblin raids on the town (TODO.md G4, server_raiders.gd _maybe_town_band): every town with a founding stone, where it stands, and its funds.
func raid_targets() -> Array:
	var out: Array = []

	for t in towns:
		if t.has("centre"):
			var x: float = float(t["centre"]["stone"][0])
			var z: float = float(t["centre"]["stone"][1])
			out.append({"id": str(t["id"]), "pos": Vector3(x, float(ground_height.call(x, z)) if ground_height.is_valid() else 0.0, z), "funds": int(t.get("funds_copper", 0)), "wall": walls.raid_info(t)})

	return out


# A town raid is over: "won" (routed, or half the band killed or hurt) pays raids.loot_per_goblin copper a goblin as loot where the band
# broke; "lost" takes raids.loss_share of the funds (at most loss_max) to the band's den, where a player who tracks them can take it back.
# Returns the copper to drop (the caller lays it as coin_copper); the town log says what happened.
func raid_end(id: String, result: String, n: int) -> int:
	var t: Dictionary = town_of(id)
	var rc: Dictionary = cfg.get("raids", {})

	if t.is_empty():
		return 0

	_dirty = true

	if result == "held":
		return walls.held(t, n)   # the town wall held: nothing lost, nothing left behind (town_walls.gd)

	if result == "won":
		if items != null:
			walls.defence.thank(t, n, true)   # Defend the town: Tom thanks the defenders (town_defence.gd); no world in some tests
		_log(t, "the guards and the folk drove off a band of %d goblins; they left loot behind" % n)
		return n * int(rc.get("loot_per_goblin", 5))

	var lost: int = mini(floori(float(t.get("funds_copper", 0)) * float(rc.get("loss_share", 0.1))), int(rc.get("loss_max", 300)))
	t["funds_copper"] = int(t.get("funds_copper", 0)) - lost
	_log(t, "a band of %d goblins raided the town and got away with %d copper; funds %d copper" % [n, lost, int(t["funds_copper"])])
	return lost


func town_of(id: String) -> Dictionary:
	for t in towns:
		if str(t["id"]) == id:
			return t

	return {}


# G13 clan land: true when at lies on a clan's kept land outside every town circle (server_clans.land_why for a town, wired by terrain_server).
# Pax skips such spots in his site searches before a costly look; a crew placement there is refused as a player's would be (_others_near).
var clan_land: Callable   # (Vector3) -> String: why a town may not build at the spot ("" free); unset: no clan land


func _on_clan_land(at: Vector2) -> bool:
	return clan_land.is_valid() and str(clan_land.call(_v3(at))) != ""


# G13 clan land upkeep (server_clans PAY, slice 4 item 4): land that lies on a town's reserved land pays its upkeep into that town's funds.
# The nearest town whose reserve_m holds x, z takes the copper; its name comes back, "" when no town's land holds it.
func pay_in(x: float, z: float, copper: int, line: String) -> String:
	var best: Dictionary = {}
	var best_d: float = INF

	for t in towns:
		var d: float = Vector2(x - float(t["x"]), z - float(t["z"])).length()

		if d <= float(t.get("reserve_m", 0.0)) and d < best_d:
			best = t
			best_d = d

	if best.is_empty() or copper <= 0:
		return ""

	best["funds_copper"] = int(best.get("funds_copper", 0)) + copper
	_log(best, line)
	_dirty = true
	return str(best.get("name", ""))


# A staff member's own place by the hall: its role's offset, workers side by side.
func stand_spot(rec: Dictionary) -> Vector3:
	var t: Dictionary = town_of(str(rec["town"]))

	if t.is_empty():
		return Vector3.INF

	var base: Vector2 = Vector2(float(t["hall"]["x"]), float(t["hall"]["z"])) if t["hall"] != null else Vector2(float(t["x"]), float(t["z"]))   # by the flag until the hall is set
	var off: Array = cfg.get("stand_offsets", {}).get(str(rec["role"]), [0.0, 4.0])
	var side: float = (float(int(rec.get("slot", 0)) % 5) - 2.0) * 1.5 if str(rec["role"]) in ["worker", "miner", "sawyer"] else 0.0
	var x: float = base.x + float(off[0]) + side
	var z: float = base.y + float(off[1])
	return Vector3(x, float(ground_height.call(x, z)) if ground_height.is_valid() else 0.0, z)


# --- The day ---

func on_shift(seconds: float, t: Dictionary = {}) -> bool:
	var hour: float = fposmod(seconds, DAY_S) / 3600.0
	var hours: Array = shift_hours(t)

	if hour < float(hours[0]) or hour >= float(hours[1]):
		return false

	return _work_day(seconds, t)


# A day-off role (days_off_work: the temple keeper; the inn and the guards keep their own plans) works the usual shift hours on a day off too.
func _day_off_shift(rec: Dictionary) -> bool:
	if not str(rec.get("role", "")) in cfg.get("days_off_work", []):
		return false

	var hour: float = fposmod(_now(), DAY_S) / 3600.0
	var hours: Array = shift_hours(town_of(str(rec.get("town", ""))))
	return hour >= float(hours[0]) and hour < float(hours[1])


# The work shift, [start hour, end hour] (Dave 21 Dec 2026: "Workers only work from an hour after sun up until an hour before sundown"):
# sunrise + work_sun_margin_h to sunset - work_sun_margin_h (sunset is as far after noon as sunrise is before it), so the shift follows the
# seasons. No sun (tests): work_hours.
func shift_hours(t: Dictionary = {}) -> Array:
	if not sunrise_now.is_valid() or not cfg.has("work_sun_margin_h"):
		return cfg.get("work_hours", [7, 18])

	var z: float = float(t["centre"]["stone"][1]) if t.has("centre") else (float(t["z"]) if t.has("z") else NAN)   # the town's own sun (survival audit 22 Dec 2026: a town north of the equator kept the southern starter's sun, half a year out)
	var rise: float = clampf(float(sunrise_now.call(z)), 4.0, 8.0)   # a polar day or night still gives a working shift
	var margin: float = float(cfg["work_sun_margin_h"])
	return [rise + margin, 24.0 - rise - margin]


# The town's week counts from its founding (Dave 21 Dec 2026: "set the marker thats day 1. get to work for 5 days, then take 2 days off"):
# day 1 is the day the flag went in, days_off are the week's days counted from 0 there. No town: the world's own day count.
func _work_day(seconds: float, t: Dictionary = {}) -> bool:
	var day: int = _day(seconds) - (_day(float(t["founded_s"])) if t.has("founded_s") and bool(cfg.get("week_from_founding", true)) else 0)
	var week_day: int = posmod(day, int(cfg.get("week_days", 7)))

	for d in cfg.get("days_off", []):
		if int(d) == week_day:
			return false   # JSON numbers are floats: compared as ints (Lane A #2709: [5.0, 6.0].has(5) is false, the town had no days off)

	return true


# The worker day (design plan stage 6, "Worker day cycle"): on a work day the staff eat breakfast (day.breakfast hours) before the shift and
# dinner (day.dinner hours) after it, at the town fire. No inn and no fire yet: round the founding stone (else by the hall). Dinner only for
# staff paid today (and the unpaid founding crew who worked the tools, S5): the other unpaid stay home. "" when it is not a meal time for this record.
func _meal_now(rec: Dictionary, seconds: float) -> String:
	if not _work_day(seconds, town_of(str(rec.get("town", "")))):
		return ""

	var hour: float = fposmod(seconds, DAY_S) / 3600.0
	var shift: Array = shift_hours(town_of(str(rec.get("town", ""))))   # breakfast the hour before the shift, dinner day.dinner_h hours after it
	var breakfast: Array = [float(shift[0]) - 1.0, float(shift[0])]
	var dinner: Array = [float(shift[1]), float(shift[1]) + float(cfg.get("day", {}).get("dinner_h", 4.0))]

	if hour >= float(breakfast[0]) and hour < float(breakfast[1]):
		return "breakfast"

	if hour >= float(dinner[0]) and hour < float(dinner[1]) and _working_today(rec):   # the unpaid founding crew (S5) eats at the fire too
		return "dinner"

	return ""


# A staff member's bed roll before the inn stands: a ring day.camp_ring_m round the founding stone, by slot (outside the fire ring).
func _camp_spot(t: Dictionary, rec: Dictionary) -> Vector3:
	var n: int = maxi(int(cfg.get("camp", {}).get("beds", 9)), 1)
	var slot: int = posmod(int(rec.get("slot", 0)), n)
	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	return _v3(stone + Vector2.from_angle(float(slot) * TAU / float(n) + 0.35) * float(cfg.get("day", {}).get("camp_ring_m", 8.0)))


# Off shift with no inn (Dave 21 Dec 2026: "they just vanished"): to the staff member's spot round the founding stone; the first night there he
# lays out his own Bedroll (the game's Bedroll item, Dave 21 Dec 2026: "yes make a real bedroll item"; each hire brings one, thread pick) as
# the town's, and sleeps on it. It stays laid out until the inn opens (_camp_pack_up).
func _camp_night(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var bed: Vector3 = _camp_spot(t, rec)

	if Vector2(bed.x - npc["pos"].x, bed.z - npc["pos"].z).length() > 0.6:
		return {"goal": _via_road(rec, npc, bed), "mps": 1.3}

	var rolls: Dictionary = t.get("camp_rolls", {})
	var item: String = str(cfg.get("camp", {}).get("bed_item", "bedroll"))

	if not rolls.has(str(rec["id"])) and items != null and items.town_item_number(item) > 0:
		rolls[str(rec["id"])] = items.crew_pile_goods(-1, bed, items.town_item_number(item), 1, str(t["id"]))   # one roll: a pile of one
		t["camp_rolls"] = rolls
		_dirty = true

	return {"sleep": true}


# The inn stands (Dave 21 Dec 2026: "then pick up the bedrolls and keep the bonfire"): before he goes to the inn, a staff member walks to his
# laid-out bedroll and rolls it up (taken off the ground; it goes with him). {} when he has none laid out.
func _camp_pack_up(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var rolls: Dictionary = t.get("camp_rolls", {})

	if not rolls.has(str(rec["id"])) or items == null:
		return {}

	var bed: Vector3 = _camp_spot(t, rec)

	if Vector2(bed.x - npc["pos"].x, bed.z - npc["pos"].z).length() > 0.6:
		return {"goal": _via_road(rec, npc, bed), "mps": 1.3}

	items.crew_pile_take(int(rolls[str(rec["id"])]), str(t["id"]), 1)   # gone already (a player took it): nothing to roll up
	rolls.erase(str(rec["id"]))
	_dirty = true
	return {"work": true}


# A staff member's seat at the town fire: a ring round the founding stone, by slot.
func fire_spot(rec: Dictionary) -> Vector3:
	var t: Dictionary = town_of(str(rec["town"]))

	if t.is_empty() or not t.has("centre"):
		return stand_spot(rec)

	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var slot: int = int(rec.get("slot", 0))
	var seat: Vector2 = stone + Vector2.from_angle((float(slot % 9) + 0.5 * float(floori(slot / 9.0))) * TAU / 9.0) * (float(cfg.get("day", {}).get("fire_ring_m", 4.0)) + 1.2 * float(floori(slot / 9.0)))   # nine a ring; the next ring 1.2 m out, turned half a seat
	return _v3(seat)


# ServerNpcs.town_plan: where a hired NPC goes and what it does now ({} = stand; "away" = home, not drawn).
func plan(npc: Dictionary) -> Dictionary:
	npc["want_hold"] = []
	var rec: Dictionary = staff.get(str(npc["id"]), {})
	var out: Dictionary = _plan_of(npc)

	if not rec.is_empty() and int(rec.get("storey", 0)) != 0 and not bool(out.get("upstairs", false)):
		out = _climb(town_of(str(rec["town"])), rec, npc, false, str(rec.get("indoor", "inn")))   # upstairs, and his plan is elsewhere: he comes down the stairs first

	var fy: float = _floor_y(town_of(str(rec.get("town", ""))), rec, npc["pos"]) if not rec.is_empty() else NAN

	if is_nan(fy) and not rec.is_empty():
		fy = temple.floor_y(town_of(str(rec.get("town", ""))), rec, npc["pos"])   # the temple keeper on the temple's floor

	if not is_nan(fy):
		out["floor_y"] = fy   # inside the inn: he walks on its floor, not the ground under it (server_npcs)

	if npc.get("hold", []) != npc["want_hold"]:
		npc["hold"] = npc["want_hold"]
		_roster_due = true   # every client hears the roster again (tick, at most every roster_push_s)

	return out


func _plan_of(npc: Dictionary) -> Dictionary:
	var rec: Dictionary = staff.get(str(npc["id"]), {})

	if rec.is_empty():
		return {"away": true}

	if healer.sick_kind(str(npc["id"])) != "":   # sick: on their bed, awake, so a healer can talk to them (town_healer.gd)
		var t_sick: Dictionary = town_of(str(rec["town"]))
		TownEvening.leave_seat(self, t_sick, str(rec["id"]))   # an inn seat held this evening is let go
		var rest: Dictionary = _night(t_sick, rec, npc) if str(t_sick.get("inn", {}).get("state", "")) == "built" or not t_sick.has("centre") else _camp_night(t_sick, rec, npc)   # no inn yet: their camp bed round the founding stone, never away

		if bool(rest.get("sleep", false)):
			rest.erase("sleep")
			rest["sit"] = true

		return rest

	var leave: bool = family.on_leave(rec)   # NPC families F2c: a mother on leave keeps a day off, a guard or innkeeper too (the other shift covers)

	if str(rec["role"]) == "guard" and not leave:
		return _guard_plan(rec, npc)

	if str(rec["role"]) == "innkeeper" and not leave:
		return _innkeeper_plan(rec, npc)

	if (not on_shift(_now(), town_of(str(rec["town"]))) and not _day_off_shift(rec)) or leave:   # NPC families F2: a mother on leave keeps a day off
		var camp: Dictionary = _front_camp(town_of(str(rec["town"])), rec, npc) if not leave else {}

		if not camp.is_empty():
			return camp   # a far front: the work week at its camp

		var hour_now: float = fposmod(_now(), DAY_S) / 3600.0
		var sh: Array = shift_hours(town_of(str(rec["town"])))
		var daylight: bool = hour_now >= float(sh[0]) and hour_now < float(sh[1])   # a day off (Dave 21 Dec 2026: they all slept on into the day)

		var t_home: Dictionary = town_of(str(rec["town"]))
		var meal: String = _meal_now(rec, _now())
		var evening: bool = TownEvening.out_now(self, t_home, rec) if cfg.has("evening") else meal == "dinner"   # an hour or two out after work (Dave 22 Dec 2026)
		var inn_built: bool = str(t_home.get("inn", {}).get("state", "")) == "built"
		var block: String = "%d:%s" % [_day(_now()), "evening" if evening else ("day" if daylight else meal)]
		var to_fire: bool = inn_built and t_home.has("centre") and (evening or daylight) and meal != "breakfast" and free_time.pick(rec, block, ["inn", "fire"]) == "fire"   # R0: shy or civic staff may keep to the fire
		var inn_seat: Array = TownEvening.take_seat(self, t_home, rec, npc["pos"]) if (evening or daylight or meal == "breakfast") and inn_built and not to_fire else []

		if to_fire:
			TownEvening.leave_seat(self, t_home, str(rec["id"]))

		if not (evening or daylight or meal == "breakfast") or (inn_built and inn_seat.is_empty() and not to_fire):   # bed time, or the inn has no free seat: home
			TownEvening.leave_seat(self, t_home, str(rec["id"]))

			if inn_built or not t_home.has("centre"):
				var pack: Dictionary = _camp_pack_up(t_home, rec, npc) if t_home.has("centre") else {}
				return pack if not pack.is_empty() else _night(t_home, rec, npc)   # off shift: asleep at home, else in the inn

			return _camp_night(t_home, rec, npc)   # no inn yet: they camp round the founding stone

		if not inn_seat.is_empty():   # once the inn stands, meals, evenings and days off are spent at its tables: the nearest free seat
			if Vector2(inn_seat[0].x - npc["pos"].x, inn_seat[0].z - npc["pos"].z).length() > 0.6:
				return {"goal": _via_road(rec, npc, inn_seat[0]), "mps": 1.3}

			TownEvening.sat_down(self, t_home, rec)
			return {"face": inn_seat[1], "sit": true}

		var seat: Vector3 = fire_spot(rec)

		if seat == Vector3.INF:
			return {"away": true}

		if Vector2(seat.x - npc["pos"].x, seat.z - npc["pos"].z).length() > 0.6:
			return {"goal": _via_road(rec, npc, seat), "mps": 1.3}

		TownEvening.sat_down(self, t_home, rec, false)   # no inn yet, or a fire pick (R0): the evening at the town fire, no drink from the inn shelf
		var tt: Dictionary = town_of(str(rec["town"]))
		var mid: Vector2 = Vector2(float(tt["centre"]["stone"][0]), float(tt["centre"]["stone"][1])) if tt.has("centre") else Vector2(float(tt["x"]), float(tt["z"]))
		return {"face": Vector3(mid.x, seat.y, mid.y), "work": false}   # a meal at the fire, or a day off spent awake by it

	if not evening_seats.is_empty():
		TownEvening.leave_seat(self, town_of(str(rec["town"])), str(rec["id"]))   # on shift: the inn seat is free again

	if hire.hired(rec) and not rec.has("store_due"):
		return hire.plan(town_of(str(rec["town"])), rec, npc)   # G14: he works for the player who hired him, not the order board (a tool fetch first)

	if rec.has("vendor") and _working_today(rec):   # a vendor who moved into the town stocks her shop's shelf in person (town_restock.gd)
		var t_shop: Dictionary = town_of(str(rec["town"]))
		var stocking_v: Dictionary = TownRestock.plan(self, t_shop, rec, npc)   # her shop counter is looked up only when there is work

		if not stocking_v.is_empty():
			return stocking_v

	if str(rec["role"]) == "fisher" and _working_today(rec):   # unpaid on a short-funds day: no trap round (as the order roles)
		return _fisher_plan(town_of(str(rec["town"])), rec, npc)   # his trap round (T6), not the order board

	var spot: Vector3 = stand_spot(rec)

	if str(rec["role"]) == "hunter" and _working_today(rec):
		var hunting: Dictionary = hunt.plan(town_of(str(rec["town"])), rec, npc)

		if not hunting.is_empty():
			return hunting   # his snare line (town_hunt.gd)

	if str(rec["role"]) == "butcher" and _working_today(rec):
		var cutting: Dictionary = butcher.plan(town_of(str(rec["town"])), rec, npc)

		if not cutting.is_empty():
			return cutting   # the hunter's game dressed and roasted (town_butcher.gd)

	if str(rec["role"]) == "temple_keeper":
		var altar: Vector3 = temple.keeper_spot(town_of(str(rec["town"])))
		spot = altar if altar != Vector3.INF else spot   # behind the altar in the temple

	if spot == Vector3.INF:
		return {}

	if str(rec["role"]) in TOOL_ROLES and rec.has("store_due") and _working_today(rec):
		var fetch: Dictionary = _store_walk(town_of(str(rec["town"])), rec, npc)

		if not fetch.is_empty():
			return fetch   # to the smithy's store for a tool, or to hand in a worn one, before work

	_tools_now(rec)

	if str(rec["role"]) in TOOL_ROLES and (rec.has("own_fetch") or (rec.get("own_kit", {}).get("trips", {}) as Dictionary).has(str(rec["id"]))) \
			and town_of(str(rec["town"])).has("centre") and items != null and items.has_method("crew_gather_find"):
		var own: Dictionary = _own_gather(town_of(str(rec["town"])), rec, npc)

		if not own.is_empty():
			return own   # out for a stone, a stick or plant fibre for his own stone tool, before work

	if str(rec["role"]) == "tanner" and _working_today(rec):
		var tan_step: Dictionary = _tanner_plan(town_of(str(rec["town"])), rec, npc)

		if not tan_step.is_empty():
			return tan_step   # at his racks, the water or the warehouse yard; nothing to do: at his stand spot

	if str(rec["role"]) in ["worker", "miner"] and rec.has("shop_due") and paid_today(str(rec["id"])):
		var shop: Dictionary = _shop_walk(town_of(str(rec["town"])), rec, npc)

		if not shop.is_empty():
			return shop   # to the vendors with his savings, before work

	if str(rec["role"]) == "manager" and _working_today(rec):
		var sale: Dictionary = _sell_round(town_of(str(rec["town"])), rec, npc)

		if not sale.is_empty():
			return sale   # Tom carries the tools to the vendors

	var order: Dictionary = take_order(rec) if str(rec["role"]) in ["worker", "miner", "sawyer", "carter", "smith", "manager", "planner", "farmer", "gatherer", "baker"] and _working_today(rec) else {}

	npc["want_hold"] = _hold_for(rec, order) if not order.is_empty() else []

	if str(order.get("kind", "")) == "wagon":
		return _drive(town_of(str(rec["town"])), npc, order)   # the carter drives the town's wagon (his own plan: the wagon follows him)

	var home_t: Dictionary = town_of(str(rec["town"]))

	if str(order.get("kind", "")) == "forage" and items != null and items.has_method("crew_forage_find"):
		var food_plan: Dictionary = _forage_hand(home_t, rec, npc, order)   # out for food plants and back to the yard with them

		if not food_plan.is_empty():
			return food_plan

	if not order.is_empty() and str(order.get("kind", "")) != "forage" and home_t.has("centre") and items != null and items.has_method("crew_gather_find"):
		if str(order.get("kind", "")) == "tools":
			return _tools_hand(home_t, rec, npc, order)   # out for stone, sticks and plant fibre, or at a bench making tools

		if str(order.get("kind", "")) == "gather" and not order.has("fetch") and not (order.get("trips", {}) as Dictionary).has(str(rec["id"])):
			order["fetch"] = _gather_pick(home_t, order)   # the shortest ground good under its quota; "" = none left today

			if str(order["fetch"]) == "":
				order.erase("fetch")
				order["day_hold"] = _day(_now())   # nothing to gather today: the order waits for tomorrow's count
				_put_down(home_t, order, str(rec["id"]), "nothing to gather today")   # he takes another order, not a wait at the fire (review #3069)
				_dirty = true
				return {"work": false}

		if order.has("fetch") or (order.get("trips", {}) as Dictionary).has(str(rec["id"])):
			var trip_plan: Dictionary = _gather_hand(home_t, rec, npc, order, str(order.get("fetch", "")))

			if not trip_plan.is_empty():
				return trip_plan   # the camp's stones and sticks, the fire's sticks: gathered by hand, not out of the air

	var job_at: Vector3 = work_spot(rec) if not order.is_empty() else Vector3.INF

	if job_at != Vector3.INF:
		if Vector2(job_at.x - npc["pos"].x, job_at.z - npc["pos"].z).length() > 1.5:
			return {"goal": _via_road(rec, npc, job_at), "mps": 1.6}

		if bool(order.get("deliver", false)) and order.has("turn"):
			order.erase("turn")   # round the loop: on to the yard
			_dirty = true
			return {"work": true}

		if bool(order.get("deliver", false)):
			_deliver(town_of(str(rec["town"])), order)   # a miner at the yard with the pack: back to the rock next
			return {"work": true}

		order["state"] = "working"   # at the work front
		return {"work": true}

	if Vector2(spot.x - npc["pos"].x, spot.z - npc["pos"].z).length() > 0.6:
		return {"goal": _via_road(rec, npc, spot), "mps": 1.3}

	var t: Dictionary = town_of(str(rec["town"]))

	if str(rec["role"]) == "temple_keeper" and temple.keeper_spot(t) != Vector3.INF:
		return {"face": temple.keeper_face(t, spot), "work": false}   # behind the altar, facing the door

	var face: Vector2 = Vector2(float(t["hall"]["x"]), float(t["hall"]["z"])) if t["hall"] != null else Vector2(float(t["x"]), float(t["z"]))
	return {"face": Vector3(face.x, spot.y, face.y), "work": false}


# The tool in a worker's right hand while he has an order (Dave 21 Dec 2026: "the path maker needs a wooden hoe in his hand. the guy that cuts
# down the trees in the way and clears the stumps needs an axe"): [item id, tool class], or [] for empty hands. The main tool of the order;
# on a road or path the first worker holds the hoe and the others the axe (thread pick: the road steps clear trees and make ground in turn).
func _hold_for(rec: Dictionary, order: Dictionary) -> Array:
	var kind: String = str(order.get("kind", ""))
	var cls: String = _tool_class(_tool_kind(rec, order))   # a dig pit: the shovel

	if kind in ["road", "path"] and tools_of(rec, "axe") > 0:
		var ws: Array = order.get("workers", [])

		if not ws.is_empty() and str(ws[0]) != str(rec.get("id", "")):
			cls = "axe"

	if cls == "":
		return []

	for tool in rec.get("tools", []):
		if str(tool["class"]) == cls and float(tool["uses"]) > 0.0:
			return [str(tool["id"]), cls]

	return []


# A guard's duty (thread picks, open to Dave): guards take turns, the first a day shift (work_hours), the next a night shift, and so on. On a
# day shift he walks the main roads: from the founding stone to the far end of each finished road and back (on the roads, keep right). On a
# night shift he stands by the founding stone. Off his shift, or unpaid, he is away. A fight near him comes first (server_npcs, the guards'
# defence).
func _guard_plan(rec: Dictionary, npc: Dictionary) -> Dictionary:
	var t: Dictionary = town_of(str(rec["town"]))
	var hour: float = fposmod(_now(), DAY_S) / 3600.0
	var hours: Array = shift_hours(t)
	var day: bool = hour >= float(hours[0]) and hour < float(hours[1])
	var k: int = _guard_index(t, str(rec["id"]))

	var pay_day: int = _day(_now()) - (1 if hour < float(hours[0]) else 0)   # the night after midnight belongs to the day he was paid (wages come at 7:00)

	for _i in int(cfg.get("week_days", 7)):   # no wages on a day off, but the guards work it (Dave 22 Dec 2026): the last work day's pay holds
		if _work_day((float(pay_day) + 0.5) * DAY_S, t):
			break

		pay_day -= 1

	var paid: bool = int(rec.get("paid_day", -1)) >= pay_day

	if t.is_empty() or not t.has("centre"):
		return {"away": true}

	if not paid or day != (k % 2 == 0):   # off duty (Lane A #2738: an off-duty guard went "away" 64 m out and vanished): the camp, as the others
		if str(t.get("inn", {}).get("state", "")) == "built":
			var pack: Dictionary = _camp_pack_up(t, rec, npc)
			return pack if not pack.is_empty() else _night(t, rec, npc)

		return _camp_night(t, rec, npc)

	if rec.has("store_due"):
		var fetch: Dictionary = _store_walk(t, rec, npc)

		if not fetch.is_empty():
			return fetch   # on duty: to the smithy's store for the weapon the smith made him first

	var bought: Dictionary = _guard_fetch(t, rec, npc)

	if not bought.is_empty():
		return bought   # on duty: to the yard's goods end for the weapon Tom bought him

	var make: Dictionary = _guard_make_weapon(t, rec, npc)

	if not make.is_empty():
		return make

	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var stops: Array = _patrol_stops(t, stone) if day else []

	var gate: Dictionary = {} if day else walls.gate_post(t, k)

	if not gate.is_empty():   # night, the wall built: inside a gate, facing out (gate guards plan, town_walls.gd gate_post)
		if Vector2(gate["pos"].x - npc["pos"].x, gate["pos"].z - npc["pos"].z).length() > 0.8:
			return {"goal": _via_road(rec, npc, gate["pos"]), "mps": 1.3}

		return {"face": gate["face"], "work": false}

	if stops.is_empty():   # night, or no finished road yet: by the stone, a few metres out by turn
		var post: Vector3 = _v3(stone + Vector2.from_angle(float(k) * TAU / 4.0) * float(cfg.get("guards", {}).get("post_m", 6.0)))

		if Vector2(post.x - npc["pos"].x, post.z - npc["pos"].z).length() > 0.8:
			return {"goal": _via_road(rec, npc, post), "mps": 1.3}

		return {"face": _v3(stone + (Vector2(post.x, post.z) - stone) * 3.0), "work": false}   # watching outward

	var i: int = posmod(int(rec.get("patrol", 0)), stops.size())
	var at: Vector3 = _v3(stops[i])

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() <= float(cfg.get("guards", {}).get("stop_m", 3.0)):
		rec["patrol"] = i + 1
		_dirty = true
		at = _v3(stops[posmod(i + 1, stops.size())])

	return {"goal": _via_road(rec, npc, at), "mps": float(cfg.get("guards", {}).get("patrol_mps", 1.3))}


# A guard with no weapon before the town's first yard sale makes his own (coordinator 22 Dec 2026: the founding funds are kept back for the
# wages then, so Tom buys none): on duty, when the piles by the fire hold the goods of guards.make (stone, stick above the tools' share,
# twine made or its fibre), he walks to his bench seat, works there guards.make_s game seconds and takes the goods: he has the weapon. {} otherwise.
func _guard_make_weapon(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var gc: Dictionary = cfg.get("guards", {})
	var item: String = str(gc.get("make", ""))

	if item == "" or str(rec.get("weapon", "")) != "" or bool(t.get("goods_sold", false)) or items == null or not t.has("camp"):
		rec.erase("make_s")
		return {}

	var needs: Array = items.crew_recipe(item).get("needs", [])
	var fibre: int = 0

	if needs.is_empty():
		return {}   # no such recipe: no weapon out of the air

	for need in needs:
		var n: int = int(need[1])
		var have: int = _tool_have(t, str(need[0]))

		if str(need[0]) == "stick":
			have -= _sticks_kept(t)

		if str(need[0]) == "twine" and have < n:
			fibre = (n - have) * _twine_fibre()   # twisted at the bench from the fibre on its pile
			have = n if _camp_has(t, "plant_fibre") >= fibre else have

		if have < n:
			rec.erase("make_s")
			return {}   # not enough by the fire: Tom buys one when the money allows (_arm_guard)

	var seat: Vector3 = _bench_seat(t, rec)

	if Vector2(seat.x - npc["pos"].x, seat.z - npc["pos"].z).length() > 0.8:
		rec.erase("make_s")
		return {"goal": _via_road(rec, npc, seat), "mps": 1.3}

	if not rec.has("make_s"):
		rec["make_s"] = _now()

	if _now() - float(rec["make_s"]) < float(gc.get("make_s", 600.0)):
		return {"face": _v3(Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))), "work": true}

	rec.erase("make_s")

	if fibre > 0:
		_camp_take(t, "plant_fibre", fibre)
		var kit: Dictionary = t.get("kit", {})
		kit["twine"] = int(kit.get("twine", 0)) + floori(float(fibre) / float(_twine_fibre()))
		t["kit"] = kit

	for need in needs:
		if RAW.has(str(need[0])):
			_camp_take(t, str(need[0]), int(need[1]))
		else:
			t["kit"][str(need[0])] = int(t["kit"].get(str(need[0]), 0)) - int(need[1])

	rec["weapon"] = item
	_dirty = true
	_log(t, "%s made himself a %s at the fire from the town's stock" % [str(rec.get("name", rec["id"])), item.replace("_", " ")])
	return {"face": _v3(Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))), "work": false}


func _guard_index(t: Dictionary, id: String) -> int:
	var k: int = 0

	for sid in t.get("staff", []):
		if str(sid) == id:
			return k

		if str(staff.get(str(sid), {}).get("role", "")) == "guard":
			k += 1

	return k


# --- The inn (Dave 21 Dec 2026: "the inn should always be open and available to enter, eat, buy a room to sleep. talk to the bartender/inn
# keeper of the day. talk to patrons"; "the inn keeper will need a wife or a helper") ---

# The innkeeper and the helper take turns (inn_staff.shifts, the first row the first shift), every day: the inn has no days off. On his shift
# he stands at the counter by the kitchen door (inn_staff.work_at in the inn plan's frame); off it he is away, asleep in the inn.
func _innkeeper_plan(rec: Dictionary, npc: Dictionary) -> Dictionary:
	var t: Dictionary = town_of(str(rec["town"]))
	var ic: Dictionary = cfg.get("inn_staff", {})
	var counter: Vector3 = _inn_spot(t, ic.get("work_at", [0.0, 0.0]))

	if counter == Vector3.INF:
		return {"away": true}

	if not inn_shift_now(t, str(rec["id"]), _now()):
		if _home_of(t, str(rec["id"])) != "":
			return _night(t, rec, npc)   # NPC families H2: a married innkeeper sleeps at home and walks to the inn for the shift

		var rest: Vector3 = _inn_spot(t, ic.get("rest_at", [0.0, 0.0]))   # off shift he walks off to the stairs (the rooms upstairs), then is away there

		if Vector2(rest.x - npc["pos"].x, rest.z - npc["pos"].z).length() > 0.8 and Vector2(counter.x - npc["pos"].x, counter.z - npc["pos"].z).length() < 20.0:
			return {"goal": rest, "mps": 1.1}

		return {"away": true}

	var cooking: Dictionary = _inn_cook_plan(t, rec, npc)   # a batch due: he cooks it in person in the inn's kitchen (T5)

	if not cooking.is_empty():
		return cooking

	var stocking: Dictionary = TownRestock.plan(self, t, rec, npc, counter)   # the shelf's rows the town does not cook: from the yard, or bought outside, in person

	if not stocking.is_empty():
		return stocking

	if Vector2(counter.x - npc["pos"].x, counter.z - npc["pos"].z).length() > 0.6:
		return {"goal": _via_road(rec, npc, counter), "mps": 1.3}

	return {"face": _inn_spot(t, ic.get("face_at", [0.0, 0.0])), "work": false}


# T5 inn rows from the trades (Town_Trades_Design.md 7.2, Dave approved the build 22 Dec 2026). Once a game hour: an inn row
# (inn_staff.rows) is town-made when the town has staff of its trade and the larder (the yard piles and the warehouse crates) holds a batch
# (a "fire" row also needs fuel: _inn_fuel_ok). In an hour when an innkeeper is on shift in the inn, a town-made row gets rows_a_hour batches
# due. No row of his shelf refills from nothing (NPC same rules item 9): the others get only what he carries in from the yard or buys at an
# outside seller's stall (town_restock.gd), and stand empty without them. The innkeeper cooks the due batches in person (Dave's rule: NPCs act in person; _inn_cook_plan): he walks to
# the row's station in the inn's kitchen (the food preparation table or the fireplace with its cooking crane), takes the needs and the fuel
# from the town's stock there, works the row's craft time (the player recipe's craft_s on the game clock) and puts the batch on his shelf.
# Thread picks, open to Dave: the innkeeper cooks (the design names the trade; T2 and T4 can move that), the inn fireplace also bakes the bread
# and the pie, water is free, the walk to the yard is not drawn, and no money moves for the cooked rows (the larder and the inn are both the
# town's; an outside buy is paid from the inn's purse).
var _inn_rows_hour: Dictionary = {}   # town id -> the game hour of its last feed_inn_rows
var _shelves_set: Dictionary = {}   # town id -> true once its moved vendors' shelf switches are set since start (not saved; review #2832)


func feed_inn_rows(t: Dictionary) -> void:
	var ic: Dictionary = cfg.get("inn_staff", {})
	var rows: Dictionary = ic.get("rows", {})
	var hour: int = floori(_now() / 3600.0)

	if rows.is_empty() or trade == null or not trade.has_method("shelf_add") or items == null or str(t.get("inn", {}).get("state", "")) != "built" \
			or int(_inn_rows_hour.get(str(t["id"]), -1)) == hour:
		return

	_inn_rows_hour[str(t["id"])] = hour   # not saved: the shelves' switches (not saved either) are set again on the first tick after a restart
	var keepers: Array = (t.get("staff", []) as Array).filter(func(id): return str(staff.get(str(id), {}).get("role", "")) == "innkeeper")
	var cook: bool = false

	for id in keepers:
		if inn_shift_now(t, str(id), _now()) and not family.on_leave(staff.get(str(id), {})) and (_at_counter(t, str(id)) or not (staff.get(str(id), {}).get("inn_cook", {}) as Dictionary).is_empty()):   # NPC families F2c: a keeper on leave cooks nothing
			cook = true   # an innkeeper on shift in the inn (at his counter or at a station in the kitchen)

	var due: Dictionary = {}

	for id in keepers:
		if "_shops" in trade and trade.has_method("has_shop") and trade.has_shop(str(id)):
			for item in trade._shops[str(id)].get("stock", []):
				trade.set_refill(str(id), str(item), false)   # NPC same rules item 9: no row refills from nothing; cooked here, or carried in from the yard or bought outside by the innkeeper (town_restock.gd)

	for item in rows:
		var made: bool = cook and _role_count(t, str(rows[item].get("trade", ""))) > 0 and _inn_batch_ok(t, rows[item]["needs"]) \
				and (str(rows[item].get("station", "fire")) != "fire" or _inn_fuel_ok(t))


		if made:
			due[str(item)] = int(ic.get("rows_a_hour", 2))

	t["inn_due"] = due   # the batches the innkeeper cooks this hour (_inn_cook_plan)
	_dirty = true


# The innkeeper's cooking in person (T5): with a batch due and room on his shelf, he walks to the row's station in the inn's kitchen
# (inn_staff.kitchen), takes the needs and the fuel from the town's stock there, works craft_s x game_s_a_craft_s game seconds, then puts the
# batch on his shelf. {} when he has nothing to cook (he stands at his counter).
func _inn_cook_plan(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var ic: Dictionary = cfg.get("inn_staff", {})
	var kc: Dictionary = ic.get("kitchen", {})
	var rows: Dictionary = ic.get("rows", {})

	if kc.is_empty() or trade == null or not trade.has_method("shelf_add") or items == null:
		return {}

	var ck: Dictionary = rec.get("inn_cook", {})

	if ck.is_empty():
		var due: Dictionary = t.get("inn_due", {})

		for item in due:
			var due_row: Dictionary = rows.get(item, {})

			if int(due[item]) > 0 and not due_row.is_empty() and trade.shelf_room(str(rec["id"]), str(item)) >= int(due_row.get("gives", 1)) \
					and _inn_batch_ok(t, due_row["needs"]) and (str(due_row.get("station", "fire")) != "fire" or _inn_fuel_ok(t)):
				ck = {"item": str(item), "state": "walk"}
				rec["inn_cook"] = ck
				_dirty = true
				break

		if ck.is_empty():
			return {}

	var row: Dictionary = rows.get(str(ck["item"]), {})
	var station: String = str(row.get("station", "fire"))
	var at: Vector3 = _inn_spot(t, kc.get(station + "_at", [0.0, 0.0]))

	if row.is_empty() or at == Vector3.INF:
		rec.erase("inn_cook")
		return {}

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 0.6:
		return {"goal": _via_road(rec, npc, at), "mps": 1.3}

	if str(ck["state"]) == "walk":
		if not _inn_batch_ok(t, row["needs"]) or (station == "fire" and not _inn_fuel_take(t)):
			rec.erase("inn_cook")   # the stock went while he walked: back to the counter
			_dirty = true
			return {}

		for need in row["needs"]:
			_inn_take(t, str(need[0]), int(need[1]))

		ck["state"] = "cook"
		ck["until"] = _now() + float(row.get("craft_s", 10.0)) * float(kc.get("game_s_a_craft_s", 24.0))
		_dirty = true

	if _now() >= float(ck.get("until", 0.0)):
		var put: int = trade.shelf_add(str(rec["id"]), str(ck["item"]), int(row.get("gives", 1)))
		var due: Dictionary = t.get("inn_due", {})
		due[str(ck["item"])] = int(due.get(str(ck["item"]), 1)) - 1
		rec.erase("inn_cook")
		_dirty = true
		_log(t, "%s cooked %d %s in the inn's kitchen from the town's larder" % [str(rec.get("name", rec["id"])), put, str(ck["item"])])
		return {}

	return {"face": _inn_spot(t, kc.get(station + "_face", [0.0, 0.0])), "work": true}


# True when the inn's fire has fuel for one more batch: its fuel left (t.inn.fuel_batches), a yard log or a spare stick.
func _inn_fuel_ok(t: Dictionary) -> bool:
	return int(t.get("inn", {}).get("fuel_batches", 0)) > 0 or _inn_yard_log(t) != "" or _camp_has(t, "stick") > _sticks_kept(t)


# Fuel for one batch at the inn's fire: from its fuel left, else one yard log (log_batches batches), else one spare stick (one batch).
func _inn_fuel_take(t: Dictionary) -> bool:
	var inn: Dictionary = t["inn"]

	if int(inn.get("fuel_batches", 0)) > 0:
		inn["fuel_batches"] = int(inn["fuel_batches"]) - 1
		return true

	var kind: String = _inn_yard_log(t)

	if kind != "" and int((items.crew_pile_take(int(t["yard"]["piles"][kind]), str(t["id"]), 1) as Array)[1]) > 0:
		inn["fuel_batches"] = int(cfg.get("inn_staff", {}).get("kitchen", {}).get("log_batches", 4)) - 1
		return true

	return _camp_has(t, "stick") > _sticks_kept(t) and _camp_take(t, "stick", 1) > 0


# The first yard log pile kind with a log on it, or "".
func _inn_yard_log(t: Dictionary) -> String:
	for kind in t.get("yard", {}).get("pile_order", []):
		var pile: int = int(t["yard"]["piles"].get(kind, -1))

		if pile >= 0 and items.crew_pile_count(pile, str(t["id"])) > 0:
			return str(kind)

	return ""


# True when the larder holds one batch of these needs (an ingredient group counts all its members).
func _inn_batch_ok(t: Dictionary, needs: Array) -> bool:
	for need in needs:
		var have: int = 0

		for id in items.town_fills(str(need[0])):
			have += _yard_count(t, str(id))

		if have < int(need[1]):
			return false

	return true


# Takes n of a need from the larder, member by member of its group.
func _inn_take(t: Dictionary, item: String, n: int) -> void:
	for id in items.town_fills(item):
		if n <= 0:
			return

		n -= _yard_take(t, str(id), n)


# True when this staff NPC stands at the inn's counter.
func _at_counter(t: Dictionary, id: String) -> bool:
	var counter: Vector3 = _inn_spot(t, cfg.get("inn_staff", {}).get("work_at", [0.0, 0.0]))
	var npc: Dictionary = npcs.npcs.get(id, {}) if npcs != null else {}
	return counter != Vector3.INF and npc.has("pos") and Vector2(counter.x - npc["pos"].x, counter.z - npc["pos"].z).length() < 2.0


# True when this inn staff member's shift is on at `seconds` (a shift past midnight wraps: [18, 6]).
func inn_shift_now(t: Dictionary, id: String, seconds: float) -> bool:
	var shifts: Array = cfg.get("inn_staff", {}).get("shifts", [[6.0, 18.0], [18.0, 6.0]])
	var k: int = 0
	var n: int = 0

	for sid in t.get("staff", []):
		if str(sid) == id:
			k = n

		if str(staff.get(str(sid), {}).get("role", "")) == "innkeeper":
			n += 1

	if n <= 1:
		return true   # one keeper alone (the helper not hired yet): he keeps it open day and night

	var s: Array = shifts[k % shifts.size()]
	var hour: float = fposmod(seconds, DAY_S) / 3600.0
	return (hour >= float(s[0]) and hour < float(s[1])) if float(s[0]) < float(s[1]) else (hour >= float(s[0]) or hour < float(s[1]))


# A staff member's night once the inn stands (Dave 22 Dec 2026: the NPCs act in person): at home when his house stands (_home_of), else in
# the inn. He walks in to his bed, up the stairs for a bed upstairs, and sleeps in it. No bed spot: away where he is.
func _night(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var home: String = _home_of(t, str(rec.get("id", "")))

	if home != "":
		return _night_in(t, rec, npc, home, _home_bed(t, rec, home))

	return _night_in(t, rec, npc, "inn", _inn_bed(t, rec))


func _night_in(t: Dictionary, rec: Dictionary, npc: Dictionary, w: String, bed: Array) -> Dictionary:
	if bed.is_empty():
		return {"away": true}

	var spot: Vector3 = bed[0]
	var up: bool = int(bed[1]) == 1

	if int(rec.get("storey", 0)) != 0 and (str(rec.get("indoor", "inn")) != w or not up):
		return _climb(t, rec, npc, false, str(rec.get("indoor", "inn")))   # upstairs in another building, or his bed is now downstairs: down the stairs first

	if up and int(rec.get("storey", 0)) != 1:
		return _climb(t, rec, npc, true, w)

	if Vector2(spot.x - npc["pos"].x, spot.z - npc["pos"].z).length() > 0.4:
		return {"goal": _via_road(rec, npc, spot) if not up else spot, "mps": 1.1, "upstairs": up}

	return {"sleep": true, "upstairs": up}


# A building's stairs, as a walk (its _indoor stairs: [bottom x, z], [top x, z] in the plan's frame; floors floor_dy and upper_dy over the
# plan's first piece). Going up: to the bottom, then up the run (the floor rises with him, server_npcs floor_y), then rec storey 1. Down the
# same way. rec "indoor" names the building while he is off its ground floor.
func _climb(t: Dictionary, rec: Dictionary, npc: Dictionary, going_up: bool, w: String) -> Dictionary:
	var st: Array = _indoor(w).get("stairs", [])
	var low: Vector3 = _spot_in(t, w, st[0]) if st.size() == 2 else Vector3.INF
	var high: Vector3 = _spot_in(t, w, st[1]) if st.size() == 2 else Vector3.INF

	if low == Vector3.INF:
		rec["storey"] = 0
		rec.erase("indoor")
		return {"away": true}

	var at: Vector2 = Vector2(npc["pos"].x, npc["pos"].z)
	var storey: int = int(rec.get("storey", 0))

	if storey == 0:
		if not going_up:
			return {"away": true}

		if at.distance_to(Vector2(low.x, low.z)) > 0.45:
			return {"goal": _via_road(rec, npc, low), "mps": 1.1}

		rec["storey"] = 2   # on the stairs
		rec["indoor"] = w
		_dirty = true

	if int(rec["storey"]) == 1 and going_up:
		return {"upstairs": true}

	if int(rec["storey"]) == 1:
		if at.distance_to(Vector2(high.x, high.z)) > 0.45:
			return {"goal": high, "mps": 1.1, "upstairs": true}

		rec["storey"] = 2
		_dirty = true

	var end: Vector3 = high if going_up else low   # on the stairs: on to the end he is going to

	if at.distance_to(Vector2(end.x, end.z)) > 0.45:   # the walk stops at npcs arrive_m 0.4 (gate review #2799: 0.3 held him on the stairs)
		return {"goal": end, "mps": 0.7, "upstairs": true}

	rec["storey"] = 1 if going_up else 0

	if not going_up:
		rec.erase("indoor")

	_dirty = true
	return {"upstairs": going_up}


# Staff member rec's bed in the inn: [spot, storey 0 or 1], or [] before the inn stands. The beds go in turn to the staff with no home (by
# their order in the staff list), the ground floor's first.
func _inn_bed(t: Dictionary, rec: Dictionary) -> Array:
	var beds: Array = _plan_beds(str(cfg.get("works", {}).get("inn", {}).get("plan", "")))

	if beds.is_empty() or _spot_in(t, "inn", [0.0, 0.0]) == Vector3.INF:
		return []

	var k: int = 0

	for sid in t.get("staff", []):
		if str(sid) == str(rec.get("id", "")):
			break

		if _home_of(t, str(sid)) == "":
			k += 1

	return _bed_at(t, "inn", beds[posmod(k, beds.size())])


# Resident rec's bed in house w: the owner the plan's first bed, the partner the next.
func _home_bed(t: Dictionary, rec: Dictionary, w: String) -> Array:
	var beds: Array = _plan_beds(family.plan_path(t, w))   # NPC families F2: each house's own plan (an old house 2 beds, a family house child beds too)
	var ids: Array = t.get("homes", {}).get(w, {}).get("ids", [])

	if beds.is_empty() or _spot_in(t, w, [0.0, 0.0]) == Vector3.INF:
		return []

	return _bed_at(t, w, beds[posmod(maxi(ids.find(str(rec.get("id", ""))), 0), beds.size())])


func _bed_at(t: Dictionary, w: String, b: Array) -> Array:
	var spot: Vector3 = _spot_in(t, w, [b[0], b[1]])
	var up: int = 1 if float(b[2]) > 2.0 else 0
	return [spot + Vector3(0.0, _upper_dy(w) - float(_indoor(w).get("floor_dy", 0.6)), 0.0) * float(up), up]


# A plan's beds (growth.bed_bps) as [x, z, dy] in the plan's frame, the ground floor's first (read once a plan).
func _plan_beds(path: String) -> Array:
	if not _bed_rows.has(path):
		var bps: Array = (cfg.get("growth", {}).get("bed_bps", [24, 46, 47, 48]) as Array).map(func(n): return int(n))   # JSON numbers are floats: has() takes no int for them
		var rows: Array = []

		for pc in _plan_pieces(path):
			if bps.has(int(pc.get("bp", -1))):
				rows.append([float(pc["dx"]), float(pc["dz"]), float(pc.get("dy", 0.0))])

		rows.sort_custom(func(x, y): return float(x[2]) < float(y[2]) or (float(x[2]) == float(y[2]) and (float(x[0]) < float(y[0]) or (float(x[0]) == float(y[0]) and float(x[1]) < float(y[1])))))
		_bed_rows[path] = rows

	return _bed_rows[path]


# The indoor numbers of building w (floor_dy, upper_dy, stairs, box): the inn's inn_staff, a house's houses.
func _indoor(w: String) -> Dictionary:
	return cfg.get("inn_staff", {}) if w == "inn" else cfg.get("houses", {})


func _upper_dy(w: String = "inn") -> float:
	return float(_indoor(w).get("upper_dy", 4.72))


# The floor height where a staff member stands inside a built building (his home, else the inn; its box): the ground floor, the upper floor
# (rec storey 1), or on the stairs between them by how far up the run he is. NAN outside.
func _floor_y(t: Dictionary, rec: Dictionary, pos: Vector3) -> float:
	if int(rec.get("storey", 0)) != 0:
		return _floor_in(t, str(rec.get("indoor", "inn")), rec, pos)

	var home: String = _home_of(t, str(rec.get("id", "")))
	var fy: float = _floor_in(t, home, rec, pos) if home != "" else NAN
	return fy if not is_nan(fy) else _floor_in(t, "inn", rec, pos)


func _floor_in(t: Dictionary, w: String, rec: Dictionary, pos: Vector3) -> float:
	var ic: Dictionary = _indoor(w)
	var b: Dictionary = t.get(w, {})

	if str(b.get("state", "")) != "built" or not b.has("anchor"):
		return NAN

	var base: Vector3 = Vector3(float(b["anchor"][0]), float(b["anchor"][1]), float(b["anchor"][2]))
	var local: Vector3 = (pos - base).rotated(Vector3.UP, -deg_to_rad(float(b.get("yaw", 0.0))))
	var box: Array = ic.get("box", [])
	var storey: int = int(rec.get("storey", 0))

	if box.size() == 4 and storey == 0 and (local.x < float(box[0]) or local.x > float(box[2]) or local.z < float(box[1]) or local.z > float(box[3])):
		return NAN

	var y0: float = base.y + float(ic.get("floor_dy", 0.6))
	var y1: float = base.y + _upper_dy(w)

	if storey == 1:
		return y1

	if storey == 2:
		var st: Array = ic.get("stairs", [])
		var lo: Vector2 = Vector2(float(st[0][0]), float(st[0][1]))
		var hi: Vector2 = Vector2(float(st[1][0]), float(st[1][1]))
		var k: float = clampf((Vector2(local.x, local.z) - lo).dot(hi - lo) / maxf((hi - lo).length_squared(), 0.01), 0.0, 1.0)
		return lerpf(y0, y1, k)

	return y0


# A point of the built inn, given in the inn plan's frame [x, z] (on its ground floor, inn_staff.floor_dy over the plan's first piece);
# Vector3.INF before the inn stands.
func _inn_spot(t: Dictionary, local: Array) -> Vector3:
	return _spot_in(t, "inn", local)


# The same for any built building w from a plan (the inn, a house).
func _spot_in(t: Dictionary, w: String, local: Array) -> Vector3:
	var b: Dictionary = t.get(w, {})

	if str(b.get("state", "")) != "built" or not b.has("anchor") or local.size() < 2:
		return Vector3.INF

	var base: Vector3 = Vector3(float(b["anchor"][0]), float(b["anchor"][1]), float(b["anchor"][2]))
	var dy: float = float(_indoor(w).get("floor_dy", 0.6))
	return base + Vector3(float(local[0]), dy, float(local[1])).rotated(Vector3.UP, deg_to_rad(float(b.get("yaw", 0.0))))


# Seat `slot` of the inn's tables (four a table, in table order): [seat, the table's middle to face], or [] (no such table, no inn site).
func seat_spot(t: Dictionary, slot: int) -> Array:
	var tables: Array = cfg.get("inn_staff", {}).get("tables", [])

	if slot < 0 or (slot >> 2) >= tables.size():
		return []

	var table: Array = tables[slot >> 2]
	var k: int = slot % 4
	var seat: Vector3 = _inn_spot(t, [float(table[0]) + (0.3 if k % 2 == 0 else -0.3), float(table[1]) + (0.65 if k < 2 else -0.65)])
	return [] if seat == Vector3.INF else [seat, _inn_spot(t, table)]


# The innkeeper's "A room for the night" (town_talk.json innkeeper, dialogue effect inn_room): inn_staff.room_copper into the town funds, and
# the guest may sleep in the inn's beds until inn_staff.checkout_h the next morning (ServerItems.rent_inn). What the innkeeper says back.
func inn_room(peer: int, npc_id: String) -> String:
	var rec: Dictionary = staff.get(npc_id, {})
	var t: Dictionary = town_of(str(rec.get("town", "")))
	var ic: Dictionary = cfg.get("inn_staff", {})

	if t.is_empty() or items == null or str(t.get("inn", {}).get("state", "")) != "built":
		return "We have no rooms yet."

	if items.inn_rented(peer, str(t["id"])):
		return "Your bed is ready. Take any free bed upstairs."

	var price: int = int(ic.get("room_copper", 5))

	if not items.take_coins(peer, price):
		return "A bed for the night is %d copper." % price

	var checkout: float = floorf(_now() / DAY_S) * DAY_S + float(ic.get("checkout_h", 10.0)) * 3600.0

	if checkout - _now() < 6.0 * 3600.0:
		checkout += DAY_S   # until the next morning (a room taken in the small hours runs to this morning's check-out)

	items.rent_inn(peer, str(t["id"]), checkout)
	t["funds_copper"] = int(t.get("funds_copper", 0)) + price
	_book(t, "sale", "inn room", 1, "a guest", price)   # Tom's ledger (#3070); no player id in the book
	_log(t, "a guest took a room at the inn for %d copper" % price)
	_dirty = true
	return "That is %d copper, thank you. Take any free bed upstairs. Sleep well." % price


# The patrol: the stone, then the far end of each main road's finished pieces (from the stone out, unbroken), the stone again between roads.
func _patrol_stops(t: Dictionary, stone: Vector2) -> Array:
	var done: Dictionary = {}

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "road" and bool(job.get("done", false)):
			done[str(job["id"])] = true

	var stops: Array = []

	for road in t.get("roads", []):
		var pts: Array = road.get("points", [])
		var far: int = -1

		for k in range(pts.size() - 1):
			if not done.has("%s_%s_%d" % [t["id"], str(road["to"]), k + 1]):
				break

			far = k + 1

		if far > 0:
			stops.append(stone)
			stops.append(Vector2(float(pts[far][0]), float(pts[far][1])))

	return stops


# A guard's weapon (thread pick, open to Dave; Dave 20 Dec 2026 make before buy, and the 20% from outside sellers only): the best of
# guards.weapons the town's smiths make (the Improved smithy's iron mace, the Primitive smithy's bronze mace), from the smith's weapon store; a
# guard with none gets one bought from an outside seller (guards.buy, the best first), so nobody stands unarmed.
# A guard just hired is armed at once (Lane A #2730: a guard hired by day stood his first night unarmed), from the funds above the same
# reserve as every buy (review of #2829: it passed one day of wages and so let Tom spend the founding wages).
func _arm_new_guard(t: Dictionary, rec: Dictionary) -> void:
	_arm_guard(t, rec, _buy_reserve(t))


func _arm_guard(t: Dictionary, rec: Dictionary, reserve: int, store_only: bool = false) -> void:   # store_only: from the store, never a buy
	if str(rec.get("role", "")) != "guard":
		return

	var store: Array = t.get("weapon_store", [])
	var best: int = _weapon_rank(str(rec.get("weapon", "")))
	var better: int = store.filter(func(x): return _weapon_rank(str(x)) > best).size()

	if better > 0 and not _at_store(t, rec) and _store_claims(t, rec, "") < better:
		rec["store_due"] = _day(_now())   # NPC same rules (Dave 23 Dec 2026): he fetches it at the smithy in person (_store_walk)
		_dirty = true
		return

	for n in store.size():
		if not _at_store(t, rec):
			break   # the store's weapons are for the guards already on their way

		if _weapon_rank(str(store[n])) > best:
			if str(rec.get("weapon", "")) != "":
				store.append(str(rec["weapon"]))   # the old one back in the store for the next guard

			rec["weapon"] = str(store[n])
			store.remove_at(n)
			t["weapon_store"] = store
			_log(t, "gave %s a %s from the smithy" % [str(rec["name"]), str(rec["weapon"])])
			_dirty = true
			return

	if str(rec.get("weapon", "")) != "" or trade == null or store_only or _guard_buy_of(t, rec) != "":
		return   # armed, no trade, from the store only, or one Tom bought him waits at the yard's goods end (_guard_fetch)

	if bool(cfg.get("buy_in_person", false)) and not _at_stalls:
		t["buy_due"] = _day(_now())   # Tom buys it at the vendors' stalls on his round (Lane A #2750: spears were bought from afar)
		t["buy_reserve"] = reserve
		_dirty = true
		return

	for item in cfg.get("guards", {}).get("buy", []):
		for offer in _outside_first(trade.town_item_offers(str(item))):
			if int(offer[2]) > int(t["funds_copper"]) - reserve or not bool(trade.town_buy(str(offer[0]), str(offer[1]), int(offer[2]), int(offer[3]))):
				continue

			t["funds_copper"] = int(t["funds_copper"]) - int(offer[2])
			_book(t, "buy", str(offer[1]), int(offer[3]), str(offer[0]), -int(offer[2]))
			_dirty = true

			if _at_stalls and t.get("yard", {}).has("half_l"):   # NPC same rules (Dave 23 Dec 2026): it waits at the yard's goods end with Tom's other buys; the guard fetches it there. Shortcut: it is there as Tom buys it (as all his buys)
				var waiting: Array = t.get("guard_buys", [])
				waiting.append([str(rec["id"]), str(item)])
				t["guard_buys"] = waiting
				_log(t, "Tom bought %s a %s from %s at the stalls for %d copper; it waits at the yard; funds %d copper" % [str(rec["name"]), str(item), str(offer[0]).capitalize(), int(offer[2]), int(t["funds_copper"])])
				return

			rec["weapon"] = str(item)   # shortcut: no yard yet (or buy_in_person off): straight into his hands
			_log(t, "bought %s a %s from %s%s for %d copper; funds %d copper" % [str(rec["name"]), str(item), str(offer[0]).capitalize(), " at the stalls" if _at_stalls else "", int(offer[2]), int(t["funds_copper"])])
			return

	_log(t, "%s has no weapon: none for sale or no money" % str(rec["name"]))


# The weapon Tom bought guard `rec` that waits for him at the yard's goods end, "" none.
func _guard_buy_of(t: Dictionary, rec: Dictionary) -> String:
	for row in t.get("guard_buys", []):
		if str(row[0]) == str(rec.get("id", "")):
			return str(row[1])

	return ""


# A guard whose bought weapon waits at the yard's goods end walks there on duty and takes it (NPC same rules, Dave 23 Dec 2026: nothing
# handed over from afar). {} when none waits for him, or he gave up the walk today (tools.store_walk_s, as _store_walk).
func _guard_fetch(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var item: String = _guard_buy_of(t, rec)
	var y: Dictionary = t.get("yard", {})

	if item == "" or not y.has("half_l") or int(rec.get("buy_skip", -1)) == _day(_now()):
		return {}

	var at: Vector3 = _goods_spot(y, 0)

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > float(cfg.get("tools", {}).get("store_reach_m", 3.0)) - 0.5:
		var since: float = float(rec.get("buy_from", _now()))

		if _day(since) != _day(_now()):
			since = _now()   # a walk cut off on an earlier day: the time starts again

		rec["buy_from"] = since

		if _now() - since > float(cfg.get("tools", {}).get("store_walk_s", 14400.0)):
			_log(t, "%s could not reach the yard for the %s Tom bought him; he tries again tomorrow" % [str(rec.get("name", rec.get("id", ""))), item])
			rec.erase("buy_from")
			rec["buy_skip"] = _day(_now())
			_dirty = true
			return {}

		return {"goal": _via_road(rec, npc, at), "mps": 1.6}

	rec.erase("buy_from")
	rec.erase("buy_skip")

	var waiting: Array = t.get("guard_buys", [])

	for k in waiting.size():
		if str(waiting[k][0]) == str(rec["id"]):
			waiting.remove_at(k)
			break

	if _weapon_rank(item) > _weapon_rank(str(rec.get("weapon", ""))):
		if str(rec.get("weapon", "")) != "":
			var old: Array = t.get("weapon_store", [])
			old.append(str(rec["weapon"]))   # the lesser one he took meanwhile goes into the store, as at the forge
			t["weapon_store"] = old

		rec["weapon"] = item
	else:
		var ws: Array = t.get("weapon_store", [])
		ws.append(item)   # he got a better one meanwhile: this one into the store
		t["weapon_store"] = ws

	_log(t, "%s took the %s Tom bought him at the yard" % [str(rec["name"]), item])
	_dirty = true
	return {"work": true, "face": at}


# The weapon's place in guards.buy (the best first): higher is better; -1 none.
func _weapon_rank(item: String) -> int:
	var order: Array = cfg.get("guards", {}).get("buy", [])
	return -1 if item == "" or not order.has(item) else order.size() - order.find(item)


# The weapon the smith makes next for a guard who has less than the best he can make ("" none): works.blacksmithy.weapon with the Improved
# smithy, else works.blacksmith.weapon.
func _weapon_wanted(t: Dictionary) -> String:
	var works: Array = t.get("works", [])
	var item: String = ""

	for w in ["blacksmith", "blacksmithy"]:
		if works.has(w) and str(cfg.get("works", {}).get(w, {}).get("weapon", "")) != "":
			item = str(cfg["works"][w]["weapon"])

	if item == "":
		return ""

	var have: int = (t.get("weapon_store", []) as Array).filter(func(x): return str(x) == item).size()

	for id in t["staff"]:
		var rec: Dictionary = staff.get(str(id), {})

		if str(rec.get("role", "")) == "guard" and maxi(_weapon_rank(str(rec.get("weapon", ""))), _weapon_rank(_guard_buy_of(t, rec))) < _weapon_rank(item):
			have -= 1   # a weapon Tom bought him that waits at the yard counts as his

	return item if have < 0 else ""


# The moved vendors' shelf switches (set_refill) are not saved: set them again on the first tick after a start (review #2832).
func _shelves_first(t: Dictionary) -> void:
	if not _shelves_set.has(str(t["id"])):
		_shelves_set[str(t["id"])] = true
		TownTrades.stock_shelves(self, t)


# True when Tom and Pax plan this tick (at ms, Time.get_ticks_msec()): always with plan_every_ms 0, else once each plan_every_ms.
func plan_gate(ms: int) -> bool:
	if plan_every_ms <= 0:
		return true

	if ms < _plan_next_ms:
		return false

	_plan_next_ms = ms + plan_every_ms
	return true


# Pays the day's wages once per game day, at the start of the shift. Staff nobody could pay keep their old paid_day (they stay at the hall).
func tick(_delta: float) -> void:
	var now: float = _now()
	var today: int = _day(now)

	if dev_mine != "" and items != null and items._resources_ready():
		var want: String = dev_mine
		dev_mine = ""

		for t in towns:
			if t.has("yard") and not t.has("mine"):
				_dev_force_mine(t, want)

	var plan_now: bool = plan_gate(Time.get_ticks_msec())   # Tom's and Pax's decisions every plan_every_ms, not every frame

	for t in towns:
		if plan_now:
			_hire_next(t, now)
			if dev_hamlet:
				dev_seed.tick(t)   # testing only
		feed_inn_rows(t)   # the inn keeps no days off

		_shelves_first(t)

	var working: Array = []   # each town keeps its own week (_work_day)

	for t in towns:
		if on_shift(now, t):
			working.append(t)
		else:
			_stop_orders(t)

	if working.is_empty():
		_save_soon()
		_push_holds()
		return

	for t in working:
		if int(t["paid_day"]) >= today:
			continue

		_book_balance(t)   # Tom's ledger: the day's coin the book has no row for
		t["paid_day"] = today
		_measure_pace(t)
		var unpaid: Array = []

		if not t.has("ledger"):
			t["ledger"] = []

		_trim_ledger(t)   # the rows older than pay.ledger_days go before today's are added

		for id in t["staff"]:
			var rec: Dictionary = staff.get(str(id), {})
			var wage: int = _wage_due(rec)
			var on_account: bool = _on_account(rec)

			if on_account or int(t["funds_copper"]) >= wage:
				if not on_account:
					t["funds_copper"] = int(t["funds_copper"]) - wage

				rec["paid_day"] = today
				rec["earned"] = float(rec.get("earned", 0.0)) - float(wage - int(cfg["pay"].get("base_copper", 16))) if _on_output(rec) else 0.0
				rec["last_wage"] = wage

				if _on_output(rec):   # the ledger row for the day worked (Dave 20 Dec 2026: Day, Worker, Value of resources, Salary, Bonus)
					var base: int = int(cfg["pay"].get("base_copper", 16))
					(t["ledger"] as Array).append([today - 1, str(rec.get("name", id)), floori(float(rec.get("value_day", 0.0))), base, wage - base])
					rec["value_day"] = 0.0
				if on_account:
					_account_day(t, rec, wage)   # the town account (Dave 24 Dec 2026): the wage is credit; meals and bed come off it
				else:
					_buy_meals(rec, wage)
					_pay_inn(t, rec)
			else:
				unpaid.append(str(rec.get("name", id)))

				if _crew_can_go_unpaid(t, rec):
					rec["broke_day"] = today   # Dave 24 Dec 2026: "they should never be without jobs": he works on today, his wage owed (_broke_crew)
					rec["owed_copper"] = int(rec.get("owed_copper", 0)) + wage

		if t.has("paydays"):
			t["paydays"] = int(t["paydays"]) + 1   # pay days since the founding (_buy_reserve); an old town has none
		TownTrades.ledger_day(self, t, today - 1)
		TownTrades.stock_shelves(self, t)   # the moved vendors' shelves: town-made goods only   # the trades ledger: a row a tradesperson for the day worked
		healer.day(t)   # the long sick get well alone; new sickness up to the town's most (town_healer.gd), before the day's wage line
		_log(t, "day %d wages paid; funds %d copper%s" % [today, int(t["funds_copper"]), "; unpaid: " + ", ".join(unpaid) if not unpaid.is_empty() else ""])

		var broke: bool = (t["staff"] as Array).any(func(sid): return _broke_crew(staff.get(str(sid), {})))

		if broke:
			_log(t, "Tom: no coin for wages; the unpaid crew works on today and the town owes the wages")

		_debt_notice(t, broke)
		_pay_owed(t)
		_cash_outs(t)   # town account cash-outs from the coin above the reserve
		family.pay_day(t)   # a house paid off from savings, before the tool and shop step (town_family.gd)
		_reopen_tools(t)
		_routines(t)
		_vein_day(t, _ore_need(t))   # Tom: mine a found vein or not (ore vein plan stage 1)
		_grow_staff(t)   # Tom: one more worker or miner when the work waits for hands (Dave 22 Dec 2026: the town grows)
		growth.day(t)   # Tom: the next growth stage when nothing is short; the circle grows (town_growth.gd)
		temple.day(t)   # a temple site with no spot left looks again (town_temple.gd)
		board.day(t)   # the job board: old word jobs end, a new one every word_days
		_dig_pit_day(t)   # Pax: a clay pit or a beach sand dig when the yard runs low (Dave 22 Dec 2026)
		_dirty = true
		var reserve: int = _buy_reserve(t)   # tools come after all the wages, and only from the funds above the reserve (coordinator 20 Dec 2026: 3 copper axes took the funds from 408 to 89)

		for id in t["staff"]:
			if paid_today(str(id)):
				_check_tools(t, staff[str(id)], reserve)
				if bool(cfg.get("buy_in_person", true)) and str(staff[str(id)].get("role", "")) in ["worker", "miner"]:
					if _savings(staff[str(id)]) >= int(cfg.get("pay", {}).get("shop_min", 40)) and not family.saving(t, staff[str(id)]):   # an enterprising owner saves for the house
						staff[str(id)]["shop_due"] = today   # he walks to the vendors' stalls to spend it (_shop_walk)
				else:
					_spend_savings(t, staff[str(id)])
				_arm_guard(t, staff[str(id)], reserve)

		if bool(cfg.get("buy_in_person", true)):
			t["buy_due"] = today   # Tom buys at the vendors' stalls, on his walk (_sell_round; Dave 21 Dec 2026: the NPCs do the actions)
			t["buy_reserve"] = reserve
		else:
			_buy_for_builds(t, reserve)   # then the works' materials, from what is left above the reserve
			_buy_horse(t, reserve)

	for t in working:
		if t.has("carting"):
			_make_sleigh(t)

	_work(now, working)

	for t in working:
		_keep_warehouse(t)
		_tend_fire(t)

	_sell(now, working)
	_save_soon()
	_push_holds()


# The held tools reach the clients with the roster (rare: when a worker's order kind changes), at most every roster_push_s seconds.
func _push_holds() -> void:
	if not _roster_due or not roster_changed.is_valid() or Time.get_ticks_msec() - _roster_ms < int(float(cfg.get("roster_push_s", 2.0)) * 1000.0):
		return

	_roster_due = false
	_roster_ms = Time.get_ticks_msec()
	roster_changed.call()


# The town file at most every save_every_s (Lane A #2724: a save cost about 10 ms, and work marks the town changed nearly every tick).
func _save_soon() -> void:
	if _dirty and Time.get_ticks_msec() - _saved_ms >= int(float(cfg.get("save_every_s", 10.0)) * 1000.0):
		save()


# A night at the inn (Dave 20 Dec 2026: the pay covers two meals, a bed for the night and a little pocket money; TOWN_ECONOMY.md inn bed 5 a
# night): once the town's inn stands, each staff on output pay pays pay.inn_night_copper from his wage into the town funds (the town owns
# the inn). Until then he sleeps at no cost and keeps it.
func _pay_inn(t: Dictionary, rec: Dictionary) -> void:
	var night: int = int(cfg.get("pay", {}).get("inn_night_copper", 5))
	var home: String = _home_of(t, str(rec.get("id", "")))

	if home != "":   # at home: the mortgage instead (houses.day_copper, less than the inn night), until the house is paid
		var hh: Dictionary = t["homes"][home]
		var due: int = mini(int(cfg.get("houses", {}).get("day_copper", 3)), int(hh.get("owed", 0)))

		if due > 0 and family.relief(t, home):   # NPC families F2: a household in relief pauses its mortgage
			due = 0

		if due > 0 and _on_account(rec):
			due = _account_take(t, rec, due, false)   # the mortgage off his town account: credit, no coin moves; a shortfall stays on the house (review #3068: counted once)

		elif due > 0:   # every resident pays (gate review #2807: Tom and Pax lived free); a wage covers it after meals
			rec["purse"] = int(rec.get("purse", 0)) - due
			t["funds_copper"] = int(t["funds_copper"]) + due

		if due > 0:
			hh["owed"] = int(hh["owed"]) - due

			if int(hh["owed"]) <= 0:
				_log(t, "%s's house is paid off" % str(staff.get(str(hh["ids"][0]), {}).get("name", "")))
				family.paid_by_days(t, hh)   # the board's Notices say so (town_family.gd)

		return

	if not _on_output(rec) or not (t.get("works", []) as Array).has("inn") or night <= 0:
		return

	if _on_account(rec):
		_account_take(t, rec, night)   # the inn night off his town account (the town owns the inn): no coin moves
		return

	rec["purse"] = int(rec.get("purse", 0)) - night
	t["funds_copper"] = int(t["funds_copper"]) + night


# The day's two meals come out of the wage (design plan "Money": wage = breakfast + dinner + pocket money), paid to the meal vendor
# (day.meal_vendor, Marga's kitchen) as coin into her purse; the rest is the worker's pocket money (rec "purse", kept for later stages).
func _buy_meals(rec: Dictionary, wage: int) -> void:
	var dc: Dictionary = cfg.get("day", {})
	var meals: int = int(dc.get("meals_copper", 16)) if TownTrades.is_trade(self, rec) else mini(int(dc.get("meals_copper", 16)), wage)   # a tradesperson pays his meals from his purse, on the overdraft if need be (the farmer has no wage, T3b)
	var from_town: int = _larder_meals(town_of(str(rec.get("town", ""))), meals)   # the town's own food first (forage), Marga the outside share
	var outside: int = meals - from_town

	if outside > 0 and staff.has(str(dc.get("meal_vendor", "marga"))):
		if str(staff[str(dc.get("meal_vendor", "marga"))].get("town", "")) == str(rec.get("town", "")):
			var home_t: Dictionary = town_of(str(rec.get("town", "")))   # the meal vendor moved into this town as its baker (Town_Trades_Design.md 9): her kitchen is the town's
			home_t["funds_copper"] = int(home_t.get("funds_copper", 0)) + outside
		else:
			outside = 0   # she moved into another town: no kitchen here, the copper stays in the purse
	elif outside > 0 and trade != null and trade.has_shop(str(dc.get("meal_vendor", "marga"))):
		trade.pay_in(str(dc.get("meal_vendor", "marga")), outside)
	else:
		outside = 0   # no kitchen: the copper stays in the purse

	rec["purse"] = int(rec.get("purse", 0)) + wage - from_town - outside



# --- Tools (design plan stage 6, "Tool rule") ---
# A worker always has two of the main tool for the job (tools.main: order kind -> items.json tool_class; hauling needs none). A tool is
# {"id", "class", "uses"}: uses start at the item's durability, each work step takes tools.uses_a_step[kind] off the first one (a road
# or path: tools.uses_a_station a finished station), and at 0 it
# breaks (the worker goes on with the second), unless he hands it in for mending first (_hand_in). A new hire brings tools.start (thread pick, open to Dave: TOWN_ECONOMY.md "a new worker
# starts with ... stone tools"). After the wage pay the town buys the missing ones (_check_tools).

const TOOL_ROLES := ["worker", "miner", "farmer"]   # the roles that keep tools (tools.main by _job_role): the farmer's hoe and sickle (T3a)


func _tool_class(kind: String) -> String:
	return str(cfg.get("tools", {}).get("main", {}).get(kind, ""))


# The tool classes a role works with: the miners the pickaxe (class pick), the shovel (dig pits), the hammer and, last, the hoe (their mine's road); the other workers the axe, the hoe (roads), the
# shovel (lots, the yard, the drop-off sites; T2) and the hammer (building sites; NPC same rules, Dave 23 Dec 2026).
func _role_classes(role: String) -> Array:
	var out: Array = []
	var main: Dictionary = cfg.get("tools", {}).get("main", {})

	for kind in main:
		if (_job_role(str(kind)) == role or (role in ["miner", "farmer"] and str(kind) == "build")) and not out.has(str(main[kind])):
			out.append(str(main[kind]))   # the miners build too when the digs are backed up (Dave 20 Dec 2026, _miners_switch): their own hammer; the farmer builds his beehives (NPC same rules: a hammer in hand)

	if role == "miner" and str(main.get("road", "")) != "" and not out.has(str(main["road"])):
		out.append(str(main["road"]))   # last (the pick is bought first): the miners lay their mine's road with a hoe in hand, as a player

	return out


func _start_tools(rec: Dictionary) -> void:
	if rec.has("tools") or not str(rec.get("role", "")) in TOOL_ROLES:
		return

	rec["tools"] = []   # an older save's staff get the starter tools once, too
	var start: Dictionary = cfg.get("tools", {}).get("start", {})

	for cls in _role_classes(str(rec["role"])):
		for _n in int(cfg.get("tools", {}).get("keep", 2)):
			if str(start.get(cls, "")) != "":   # no start tool of a class (the farmer's sickle: the smith makes it)
				(rec["tools"] as Array).append({"id": str(start.get(cls, "")), "class": cls, "uses": float(start.get(cls + "_uses", 0))})


func tools_of(rec: Dictionary, cls: String) -> int:
	_start_tools(rec)
	var n: int = 0

	for tool in rec.get("tools", []):
		if str(tool["class"]) == "pickaxe":
			tool["class"] = "pick"   # #2711 saved the pickaxes under the wrong class name (items.json tool_class is "pick")

		if str(tool["class"]) == cls and float(tool["uses"]) > 0.0:
			n += 1

	return n


# The hand whose work this step is: the worker _wear wore a tool of last (the same turn order), {} for none.
func _step_hand(job: Dictionary) -> Dictionary:
	var ws: Array = job.get("workers", [])
	return {} if ws.is_empty() else staff.get(str(ws[(int(job.get("wear_i", 1)) - 1 + ws.size()) % ws.size()]), {})


# The item id of the tool this step's blow is struck with: the one _wear wore (blow_tool, even when it broke on it), else the worker's own.
func _blow_tool_id(job: Dictionary) -> String:
	var id: String = str(job.get("blow_tool", "")) if job.has("blow_tool") else _hand_tool(_step_hand(job), str(job["kind"]))
	job.erase("blow_tool")
	return id


# The item id of the tool `rec` works an order of `kind` with: his first unbroken tool of its class (the one _wear wears), "" for none.
func _hand_tool(rec: Dictionary, kind: String) -> String:
	var cls: String = _tool_class(kind)

	for tool in rec.get("tools", []):
		if str(tool.get("class", "")) == cls and float(tool.get("uses", 0.0)) > 0.0:
			return str(tool.get("id", ""))

	return ""


# True when the record can do an order of this kind: it needs no tool, or the worker has one that is not broken.
# The tool kind a worker uses on `job`: its kind, but "dig" (the shovel) for a dig pit's layer. A mine's own road is laid by the miners too
# (Lane A #2768 runs 3-4: its pieces stood open, the miners idle), with a hoe in hand as a player (NPC same rules; _role_classes).
func _tool_kind(_rec: Dictionary, job: Dictionary) -> String:   # a dig pit's layer is dug with a shovel, as a player digs soil and sand (NPC same rules; review of the ore refresh)
	return "dig" if str(job.get("kind", "")) == "pit" and job.has("dig") else str(job.get("kind", ""))


# A piece of a mine's own road (_mine_road): the flag, or on an older save its id "<town>_mine<n>_<k>" on a spur road.
static func _is_mine_road(job: Dictionary) -> bool:
	if bool(job.get("mine_road", false)):
		return true

	if str(job.get("kind", "")) != "road" or not bool(job.get("spur", false)):
		return false

	var parts: PackedStringArray = str(job.get("id", "")).rsplit("_", true, 2)
	return parts.size() == 3 and parts[1].begins_with("mine") and parts[1].trim_prefix("mine").is_valid_int() and parts[2].is_valid_int()


func has_tool(rec: Dictionary, kind: String) -> bool:
	var cls: String = _tool_class(kind)
	return cls == "" or rec.is_empty() or tools_of(rec, cls) > 0


# At the start of the shift (the wage pay): fewer than tools.keep of a main tool. The town smithy's store first; else the worker buys the
# highest tier for sale that his savings pay for (pay by output, Dave 20 Dec 2026), from the traders (no player sales stands yet); else he
# makes his own stone tool (_make_own).
func _check_tools(t: Dictionary, rec: Dictionary, _reserve: int = 0) -> void:   # _reserve: the town no longer buys tools (pay by output)
	if not str(rec.get("role", "")) in TOOL_ROLES:
		return

	var near: bool = _at_store(t, rec)   # NPC same rules (Dave 23 Dec 2026): the store lies at the smithy; he hands in and takes there, in person

	for cls in _role_classes(str(rec["role"])):
		if near:
			_hand_in(t, rec, cls)
		elif _hand_in(t, rec, cls, true):
			rec["store_due"] = _day(_now())   # a worn tool to hand in: he walks to the smithy before work (_store_walk)

		while tools_of(rec, cls) < int(cfg.get("tools", {}).get("keep", 2)):
			if not near and _store_count(t, cls) > _store_claims(t, rec, cls):
				rec["store_due"] = _day(_now())   # one for him in the store (not one another worker walks for): he fetches it before work (_store_walk)
				break

			var made: Dictionary = _from_smithy(t, cls) if near else {}   # the store's tools are taken at the forge only (another walks for this one)

			if not made.is_empty():
				(rec["tools"] as Array).append(made)   # the town's own works first (TOWN_ECONOMY.md town works rule 3)
				_log(t, "gave %s a %s from the smithy" % [str(rec["name"]), str(made["id"])])
				continue

			if (t.get("works", []) as Array).has("blacksmith") and tools_of(rec, cls) > 0:
				break   # the smith makes the second one; Tom buys only so that nobody stands without a tool

			var got: bool = false
			var offers: Array = []

			if trade != null and not bool(cfg.get("buy_in_person", true)):
				offers = trade.town_tool_offers(cls)   # with buy_in_person he makes his own now and buys a better one at the stalls (_shop_walk)

			var start: Dictionary = cfg.get("tools", {}).get("start", {})

			for offer in offers:
				if str(offer[1]) == str(start.get(cls, "")):
					continue   # a stone tool: the worker makes his own below (Dave 20 Dec 2026)

				if int(offer[2]) > _savings(rec) or not bool(trade.town_buy(str(offer[0]), str(offer[1]), int(offer[2]))):
					continue   # pay by output (Dave 20 Dec 2026): the worker buys his tools from his own savings, never the town

				rec["purse"] = int(rec.get("purse", 0)) - int(offer[2])
				(rec["tools"] as Array).append({"id": str(offer[1]), "class": cls, "uses": float(offer[3])})
				_log(t, "%s bought a %s from %s for %d copper; purse %d copper" % [str(rec["name"]), str(offer[1]), str(offer[0]), int(offer[2]), int(rec["purse"])])
				got = true
				break

			if got:
				continue

			if str(start.get(cls, "")) == "":
				_log(t, "%s has %d %s of %d: none for sale or no money" % [str(rec["name"]), tools_of(rec, cls), cls, int(cfg.get("tools", {}).get("keep", 2))])
				break

			var lack: String = _make_own(t, rec, cls, str(start[cls]))

			if lack != "":
				_own_want(t, rec, lack)   # short of the goods: he gathers them first (_own_gather)
				break

	_dirty = true


# Dave 21 Dec 2026: "they should just make their own basic tools if they don't have any when they are assigned a job". A worker or miner
# with no tool of a class his work needs makes his own stone one at once (the dawn check, _check_tools, fills him up to tools.keep).
func _tools_now(rec: Dictionary) -> void:
	if not str(rec.get("role", "")) in TOOL_ROLES:
		return

	var start: Dictionary = cfg.get("tools", {}).get("start", {})

	for cls in _role_classes(str(rec["role"])):
		if tools_of(rec, cls) == 0 and str(start.get(cls, "")) != "":
			var t_own: Dictionary = town_of(str(rec["town"]))
			_own_want(t_own, rec, _make_own(t_own, rec, cls, str(start[cls])))   # short: he gathers it first (_own_gather)


# Dave 20 Dec 2026: "workers can make their own stone tools". No better tool for sale or no money: the worker makes the stone tool (tools.start)
# by its recipe from the stone, sticks and twine (twisted from plant fibre, recipes.json: 3) on the yard's goods piles and the gathered piles by
# the fire. NPC same rules (Dave 23 Dec 2026: no free materials): short of one, he makes none. Returns "" when made, else the good he is short
# of; the callers send him to gather it by hand (_own_want, _own_gather). Tom never buys one.
# shortcut: he takes the goods off their piles from afar and makes the tool at once (no bench, no craft time).
func _make_own(t: Dictionary, rec: Dictionary, cls: String, tool_id: String) -> String:
	var took: Array = []
	var stock: Dictionary = t.get("tool_stock", {})

	if int(stock.get(tool_id, 0)) > 0:   # one the crew made and Tom did not sell: real, not made from nothing (Dave 21 Dec 2026)
		stock[tool_id] = int(stock[tool_id]) - 1
		(rec["tools"] as Array).append({"id": tool_id, "class": cls, "uses": float(cfg.get("tools", {}).get("start", {}).get(cls + "_uses", 0))})
		_log(t, "%s took a %s the crew made" % [str(rec["name"]), tool_id])
		_dirty = true
		return ""

	var needs: Array = items.crew_recipe(tool_id).get("needs", []) if items != null else []

	for need in needs:
		if _town_has(t, str(need[0])) < int(need[1]):
			return "plant_fibre" if str(need[0]) == "twine" else str(need[0])

	for need in needs:
		var item: String = str(need[0])
		var n: int = _town_take(t, item, int(need[1]))   # the yard, the fire piles, twine twisted from fibre

		if n > 0:
			took.append("%d %s" % [n, item])

	(rec["tools"] as Array).append({"id": tool_id, "class": cls, "uses": float(cfg.get("tools", {}).get("start", {}).get(cls + "_uses", 0))})
	_dirty = true
	_log(t, "%s made %s own %s%s" % [str(rec["name"]), "her" if is_woman(rec) else "his", tool_id, (" (took %s)" % ", ".join(took)) if not took.is_empty() else ""])
	return ""


# How many of `item` the town has to hand: the yard (piles, crates) and, for a raw good, the gathered piles by the fire; twine also counts
# what the plant fibre there twists into (recipes.json: 3 fibre a twine).
func _town_has(t: Dictionary, item: String) -> int:
	var camp: bool = t.has("centre")
	var n: int = _yard_count(t, item) + (_camp_has(t, item) if camp and RAW.has(item) else 0)

	if item == "twine":
		n += floori(float(_yard_count(t, "plant_fibre") + (_camp_has(t, "plant_fibre") if camp else 0)) / float(_twine_fibre()))

	return n


# Takes `n` of `item` as _town_has counts it: the yard first, then the fire piles, the rest of a twine twisted from fibre. How many it took.
func _town_take(t: Dictionary, item: String, n: int) -> int:
	var camp: bool = t.has("centre")
	var got: int = _yard_take(t, item, n)

	if got < n and camp and RAW.has(item):
		got += _camp_take(t, item, n - got)

	if item == "twine" and got < n:
		var fibre: int = (n - got) * _twine_fibre()
		var f: int = _yard_take(t, "plant_fibre", fibre)
		f += _camp_take(t, "plant_fibre", fibre - f) if camp else 0
		got += floori(float(f) / float(_twine_fibre()))

	return got


# The first good worker `rec` is short of for a stone tool below tools.keep (each class he can, he makes now): "" when none is short.
func _own_short(t: Dictionary, rec: Dictionary) -> String:
	var start: Dictionary = cfg.get("tools", {}).get("start", {})
	var short: String = ""

	var smithy: bool = (t.get("works", []) as Array).has("blacksmith")

	for cls in _role_classes(str(rec["role"])):
		while tools_of(rec, cls) < int(cfg.get("tools", {}).get("keep", 2)) and str(start.get(cls, "")) != "" and not (smithy and tools_of(rec, cls) > 0):   # with a smithy the second comes from the smith (_check_tools)
			var lack: String = _make_own(t, rec, cls, str(start[cls]))

			if lack != "":
				short = lack if short == "" else short
				break   # this class waits for the goods; the next class may be made now

	return short


# A good a worker is short of for his stone tool: he goes to gather it by hand (rec.own_fetch), if it is one he can gather (a stone, a stick,
# plant fibre) round the town's centre and none was out of reach today. Otherwise he waits for the town's stock (logged once a day).
func _own_want(t: Dictionary, rec: Dictionary, lack: String) -> void:
	if lack == "" or rec.has("own_fetch"):
		return

	if t.has("centre") and RAW.has(lack) and int(rec.get("own_none_day", -1)) < _day(_now()):
		rec["own_fetch"] = lack
		_dirty = true
	elif int(rec.get("own_wait_day", -1)) < _day(_now()):
		rec["own_wait_day"] = _day(_now())
		_log(t, "%s has no %s for a stone tool and cannot gather it today" % [str(rec["name"]), lack])


# A worker short of a stone tool's goods (rec.own_fetch) gathers it by hand, one load a trip, round the centre out to startup.fuel_gather_m,
# onto its pile by the fire (_gather_hand, as the camp's workers). Between loads he makes every stone tool he can (_own_short); the first
# good still short is the next trip's. None within reach: he stops for the day (rec.own_none_day). {} when he has nothing to gather.
func _own_gather(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var kit: Dictionary = rec.get("own_kit", {})
	kit["reach_m"] = float(cfg.get("startup", {}).get("fuel_gather_m", 150.0))   # sticks near the centre go fast (coordinator 22 Dec 2026)
	rec["own_kit"] = kit
	var on_trip: bool = (kit.get("trips", {}) as Dictionary).has(str(rec["id"]))
	var want: String = ""

	if not on_trip:
		var was: String = str(kit.get("logged", ""))
		rec.erase("own_fetch")
		_own_want(t, rec, _own_short(t, rec))

		if not rec.has("own_fetch"):
			kit.erase("logged")
			return {}   # made, or nothing he can gather: on to work

		want = str(rec["own_fetch"])

		if want != was:
			kit["logged"] = want
			_log(t, "%s goes to gather %s for %s stone tools" % [str(rec["name"]), want, "her" if is_woman(rec) else "his"])

	var trip: Dictionary = _gather_hand(t, rec, npc, kit, want)

	if want != "" and str(kit.get("none", "")) == want:
		kit.erase("none")
		rec.erase("own_fetch")
		rec["own_none_day"] = _day(_now())
		_log(t, "%s finds no %s within reach today" % [str(rec["name"]), want])

	return trip


# --- Pay by output (Dave 20 Dec 2026: paid for what they bring in, workers want the best tools; over time better clothing, a bigger backpack
# and a cart to carry more). Workers and miners get pay.base_copper a day (the two meals) plus pay.piece_day_copper for a day's work at stone
# tool pace, more with better tools (pay.speed_per_tier a tool tier over 2: each step comes sooner). The pay rows' wage_copper is the average
# day. With his savings (the purse above pay.purse_keep) a worker buys, one thing a pay: a better tool in place of a stone tool, then (a miner)
# the next backpack (items.json carry_bonus_kg; a bigger pack a trip to the yard), then a handcart (pay.cart: the town's carpenters make it for
# its copper, thread pick). Clothing gives no carry in the game's data yet: not bought (open to Dave).

func _on_output(rec: Dictionary) -> bool:
	return (cfg.get("pay", {}).get("roles", []) as Array).has(str(rec.get("role", "")))


func _wage_due(rec: Dictionary) -> int:
	if not _on_output(rec):
		return int(rec.get("wage_copper", 0))

	return int(cfg["pay"].get("base_copper", 16)) + floori(float(rec.get("earned", 0.0)))


func _savings(rec: Dictionary) -> int:
	return int(rec.get("purse", 0)) - int(cfg.get("pay", {}).get("purse_keep", 0))


# A worker's work pace for an order kind: 1 with a stone-tier tool, pay.speed_per_tier more for each tier of his best working tool over 2.
func _speed(rec: Dictionary, kind: String) -> float:
	var cls: String = _tool_class(kind)

	if cls == "" or cls == "hammer" or items == null or not ("table" in items) or items.table == null:
		return 1.0   # a player's better hammer gives reach and durability, not speed (server_items _hammer_x)

	var tier: int = 2

	for tool in rec.get("tools", []):
		if str(tool["class"]) == cls and float(tool["uses"]) > 0.0:
			tier = maxi(tier, int(items.table.entry(str(tool["id"])).get("tier", 2)))

	return 1.0 + float(cfg.get("pay", {}).get("speed_per_tier", 0.25)) * float(tier - 2)


# One step's output pay to the order's working hands, each by his own pace. Lane A #2730: a rate from the full work day at the step rate paid
# about 1 copper in 4, because walking, meals and deliveries take much of the day. So the town measures each order kind's real steps a
# stone-pace worker-day (t "pace", eased at each pay by pay.pace_ease) and pays piece_day_copper for that: an average stone-tool worker earns
# about piece_day_copper, one who does more (better tools, a bigger pack) earns more.
func _credit(t: Dictionary, job: Dictionary) -> void:
	var kind: String = str(job["kind"])
	var hands: Array = []
	var sum: float = 0.0

	for id in job.get("workers", []):
		var rec: Dictionary = staff.get(str(id), {})

		if _on_output(rec) and _working_today(rec) and has_tool(rec, _tool_kind(rec, job)):   # a dig pit's miner is paid with his shovel
			hands.append(rec)
			sum += _speed(rec, kind)

	var pay_a_step: float = float(cfg.get("pay", {}).get("piece_day_copper", 4)) / _pace(t, kind)

	for rec in hands:
		var share: float = _speed(rec, kind) / sum   # his part of this step
		rec["earned"] = float(rec.get("earned", 0.0)) + pay_a_step * share
		var done: Dictionary = rec.get("steps_day", {})
		done[kind] = float(done.get(kind, 0.0)) + share / _speed(rec, kind)   # at stone pace, for the town's measure
		rec["steps_day"] = done


# The value of the goods an order brought in (items.json value), shared by its working hands by pace: the ledger's "Value of resources".
func _credit_value(job: Dictionary, item: String, count: int) -> void:
	if count <= 0 or items == null or not ("table" in items) or items.table == null:
		return

	job["value_in"] = int(job.get("value_in", 0)) + _lot_value(item, count)   # the goods' W built in (a farmstead's goes into the farmer's lease, T3c)

	var each: float = float(items.table.entry(item).get("value", 0))
	var hands: Array = []
	var sum: float = 0.0

	for id in job.get("workers", []):
		var rec: Dictionary = staff.get(str(id), {})

		if _on_output(rec):
			hands.append(rec)
			sum += _speed(rec, str(job["kind"]))

	for rec in hands:
		rec["value_day"] = float(rec.get("value_day", 0.0)) + each * float(count) * _speed(rec, str(job["kind"])) / sum


# The steps of this order kind in a stone-pace worker-day: the town's measure, else pay.pace_start of the full day at the step rate.
func _pace(t: Dictionary, kind: String) -> float:
	var wh: Array = shift_hours(t)
	var full: float = float(cfg.get(kind + "_steps_per_hour", 30.0)) * maxf(float(wh[1]) - float(wh[0]), 1.0)
	return maxf(float(t.get("pace", {}).get(kind, full * float(cfg.get("pay", {}).get("pace_start", 0.25)))), 1.0)


# At the pay: yesterday's steps a worker-day of each order kind move the town's measure by pay.pace_ease.
func _measure_pace(t: Dictionary) -> void:
	var sums: Dictionary = {}
	var counts: Dictionary = {}

	for id in t["staff"]:
		var rec: Dictionary = staff.get(str(id), {})
		var done: Dictionary = rec.get("steps_day", {})

		for kind in done:
			sums[kind] = float(sums.get(kind, 0.0)) + float(done[kind])
			counts[kind] = int(counts.get(kind, 0)) + 1

		rec["steps_day"] = {}

	var pace: Dictionary = t.get("pace", {})
	var pace_ease: float = float(cfg.get("pay", {}).get("pace_ease", 0.3))

	for kind in sums:
		pace[kind] = lerpf(_pace(t, str(kind)), float(sums[kind]) / float(counts[kind]), pace_ease)

	t["pace"] = pace


# One buy a pay from the worker's savings (see above).
func _spend_savings(t: Dictionary, rec: Dictionary) -> void:
	if trade == null or not _on_output(rec):
		return

	for cls in _role_classes(str(rec["role"])):
		if _buy_better_tool(t, rec, cls):
			return

	if str(rec["role"]) != "miner":
		return

	var pc: Dictionary = cfg.get("pay", {})

	for pack_id in pc.get("backpacks", []):
		var kg: float = float(items.table.entry(str(pack_id)).get("carry_bonus_kg", 0)) if items != null and "table" in items and items.table != null else float(pc.get("backpack_kg", {}).get(str(pack_id), 0))

		if kg <= float(rec.get("pack_kg", 0.0)):
			continue

		var offers: Array = trade.town_item_offers(str(pack_id))

		for offer in offers:
			if int(offer[2]) > _savings(rec) or not bool(trade.town_buy(str(offer[0]), str(pack_id), int(offer[2]))):
				continue

			rec["purse"] = int(rec.get("purse", 0)) - int(offer[2])
			rec["pack_kg"] = kg
			rec["backpack"] = str(pack_id)
			_log(t, "%s bought a %s (+%d kg) from %s for %d copper; purse %d copper" % [str(rec["name"]), str(pack_id), int(kg), str(offer[0]), int(offer[2]), int(rec["purse"])])
			return

		if not offers.is_empty():
			return   # the next backpack on sale first: he saves for it

	var cart: Dictionary = pc.get("cart", {})

	if not cart.is_empty() and not rec.has("cart") and _savings(rec) >= int(cart.get("copper", 120)):
		rec["purse"] = int(rec.get("purse", 0)) - int(cart.get("copper", 120))
		t["funds_copper"] = int(t["funds_copper"]) + int(cart.get("copper", 120))
		rec["cart"] = str(cart.get("item", "handcart"))
		_log(t, "%s bought a %s from the town for %d copper (+%d kg); purse %d copper" % [str(rec["name"]), rec["cart"], int(cart.get("copper", 120)), int(cart.get("kg", 120)), int(rec["purse"])])


# A better tool in place of the stone tool of this class with the fewest uses left, from the worker's savings. True when bought.
func _buy_better_tool(t: Dictionary, rec: Dictionary, cls: String) -> bool:
	var stone: String = str(cfg.get("tools", {}).get("start", {}).get(cls, ""))
	var worst: int = -1
	var tools: Array = rec.get("tools", [])

	for k in tools.size():
		if str(tools[k]["class"]) == cls and str(tools[k]["id"]) == stone and float(tools[k]["uses"]) > 0.0 and (worst < 0 or float(tools[k]["uses"]) < float(tools[worst]["uses"])):
			worst = k

	if worst < 0 or stone == "":
		return false

	for offer in trade.town_tool_offers(cls):   # the highest tier first
		if str(offer[1]) == stone or int(offer[2]) > _savings(rec) or not bool(trade.town_buy(str(offer[0]), str(offer[1]), int(offer[2]))):
			continue

		rec["purse"] = int(rec.get("purse", 0)) - int(offer[2])
		tools[worst] = {"id": str(offer[1]), "class": cls, "uses": float(offer[3])}
		_log(t, "%s bought a %s from %s for %d copper in place of a %s; purse %d copper" % [str(rec["name"]), str(offer[1]), str(offer[0]), int(offer[2]), stone, int(rec["purse"])])
		return true

	return false


# The miners' pack: mining.pack stones, more by the order's miners' average extra carry (backpack, cart) over a stone's kilograms.
func _pack_size(job: Dictionary) -> int:
	var pc: Dictionary = cfg.get("pay", {})
	var extra: float = 0.0
	var n: int = 0

	for id in job.get("workers", []):
		var rec: Dictionary = staff.get(str(id), {})
		extra += float(rec.get("pack_kg", 0.0)) + (float(pc.get("cart", {}).get("kg", 120)) if rec.has("cart") else 0.0)
		n += 1

	return int(cfg.get("mining", {}).get("pack", 20)) + (floori(extra / float(n) / float(pc.get("stone_kg", 2.0))) if n > 0 else 0)


# The best tool of class `cls` in the town's smithy store (taken out), {} none.
func _from_smithy(t: Dictionary, cls: String) -> Dictionary:
	var store: Array = t.get("tool_store", [])
	var best: int = -1

	for k in store.size():
		if str(store[k]["class"]) == cls and (best < 0 or float(store[k]["uses"]) > float(store[best]["uses"])):
			best = k

	if best < 0:
		return {}

	var tool: Dictionary = store[best]
	store.remove_at(best)
	_dirty = true
	return tool


# Where the town's tool and weapon store lies: by the smith's forge (t.blacksmith.at), where he lays what he makes and mends. INF before the
# smithy stands (the store is empty then: only the smith fills it).
func _store_at(t: Dictionary) -> Vector3:
	if not (t.get("works", []) as Array).has("blacksmith") or not t.get("blacksmith", {}).has("at"):
		return Vector3.INF

	return _v3(Vector2(float(t["blacksmith"]["at"][0]), float(t["blacksmith"]["at"][1])))


# Whether worker `rec` stands at the store (tools.store_reach_m of it); true with no store place (nothing to fetch) or no body.
func _at_store(t: Dictionary, rec: Dictionary) -> bool:
	var at: Vector3 = _store_at(t)

	if at == Vector3.INF or npcs == null or not npcs.npcs.has(str(rec.get("id", ""))):
		return true

	var pos: Vector3 = npcs.npcs[str(rec["id"])]["pos"]
	return Vector2(at.x - pos.x, at.z - pos.z).length() <= float(cfg.get("tools", {}).get("store_reach_m", 3.0))


# The tools of class `cls` in the tool store.
func _store_count(t: Dictionary, cls: String) -> int:
	return (t.get("tool_store", []) as Array).filter(func(x): return str(x.get("class", "")) == cls).size()


# How many others of the town already walk to the store for a tool of class `cls` (short of tools.keep), or ("") for a weapon (the guards).
func _store_claims(t: Dictionary, rec: Dictionary, cls: String) -> int:
	var n: int = 0

	for id in t.get("staff", []):
		var other: Dictionary = staff.get(str(id), {})

		if str(id) == str(rec.get("id", "")) or int(other.get("store_due", -1)) < (0 if str(other.get("role", "")) == "guard" else _day(_now())):
			continue   # a worker's errand from an earlier day has lapsed (_store_walk); a guard's holds

		if cls == "":
			n += 1 if str(other.get("role", "")) == "guard" else 0
		elif cls in _role_classes(str(other.get("role", ""))) and tools_of(other, cls) < int(cfg.get("tools", {}).get("keep", 2)):   # only a role that uses that class (a miner is no claim on an axe)
			n += 1

	return n


# A worker or guard with store_due today walks to the store (the smithy's forge) before work and there hands in his worn tools and takes
# what the store holds for him (_check_tools), or a guard his weapon (_arm_guard, from the store only). Nothing is handed over from afar
# (NPC same rules, Dave 23 Dec 2026). {} when he has nothing to fetch. Shortcut: what he carries is not drawn.
func _store_walk(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var at: Vector3 = _store_at(t)
	var is_guard: bool = str(rec.get("role", "")) == "guard"   # a guard keeps his errand over days off (no pay sets it again)

	if (int(rec.get("store_due", -1)) < _day(_now()) and not is_guard) or at == Vector3.INF:
		rec.erase("store_due")
		rec.erase("store_from")
		return {}

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > float(cfg.get("tools", {}).get("store_reach_m", 3.0)) - 0.5:
		var since: float = float(rec.get("store_from", _now()))

		if _day(since) != _day(_now()):
			since = _now()   # a walk cut off on an earlier day (his shift ended, a fight, sickness): the time starts again

		rec["store_from"] = since

		if _now() - since > float(cfg.get("tools", {}).get("store_walk_s", 14400.0)):
			_log(t, "%s could not reach the smithy's store; he works on with what he has" % str(rec.get("name", rec.get("id", ""))))
			rec.erase("store_due")   # the forge out of reach: he gives up for today, as Tom's round (walk_s)
			rec.erase("store_from")
			return {}

		return {"goal": _via_road(rec, npc, at), "mps": 1.6}

	rec.erase("store_due")
	rec.erase("store_from")

	if is_guard:
		_arm_guard(t, rec, 0, true)   # from the store only: no buy
	else:
		_check_tools(t, rec)

	_dirty = true
	return {"work": true, "face": at}


# The tools the town's workers still miss (class -> count): each worker's and miner's tools.keep of each main tool, less what the smithy store holds.
func _tools_wanted(t: Dictionary) -> Dictionary:
	var want: Dictionary = {}
	var keep: int = int(cfg.get("tools", {}).get("keep", 2))

	for id in t.get("staff", []):
		var rec: Dictionary = staff.get(str(id), {})

		if not str(rec.get("role", "")) in TOOL_ROLES:
			continue

		for cls in _role_classes(str(rec["role"])):
			want[cls] = int(want.get(cls, 0)) + maxi(keep - tools_of(rec, cls), 0)

	for tool in t.get("tool_store", []) + t.get("tool_repair", []):   # a tool at the smith for mending comes back
		want[str(tool["class"])] = int(want.get(str(tool["class"]), 0)) - 1

	for cls in want.keys():
		if int(want[cls]) <= 0:
			want.erase(cls)

	return want


# The smith's step (TOWN_ECONOMY.md town works; Dave 20 Dec 2026: "the minute we had a smithy he should've been making everything the town
# needs"). In this order, the first he can do:
# 0. mend one tool a worker handed in (_mend_step), into the tool store;
# 1. one tool a worker misses, by its recipe (works.blacksmithy.tools, the iron tier, once the Improved smithy stands and he has its inputs;
#    else works.blacksmith.tools_better, then works.blacksmith.tools: class -> item); it goes into the town's tool store (_check_tools). Tools
#    and mends use only the town's own metal (Dave 23 Dec 2026: the miners' copper and tin ore, smelted here); Tom buys none for them, and
#    until there is enough the workers make their own stone tools (_make_own);
# 2. one batch of a part the building sites wait for (works.blacksmith.makes: nails, hinges, the bronze for them), onto the yard's goods piles;
# 3. with the smelter: smelt_a_step ore off the yard's piles into ingots (works.smelter.smelt: 1 ore and 1 fuel an ingot, as the smelter's jobs)
#    while the yard holds fewer than keep_ingots of them;
# 4. with the kiln: one yard log to charcoal (works.kiln.charcoal_a_log) while the yard holds fewer than keep_charcoal.
# His ingots, fuel and the rest come off the yard's piles, then his order's stock (Tom buys them, _buy_for_builds); the sticks he gathers
# himself onto the pile by the fire (gather_goods, _gather_hand; NPC same rules, Dave 23 Dec 2026). Nothing to do with what he has: the order lists what he lacks for Tom ("needs") and waits for the day.
# NPC same rules (Dave 23 Dec 2026: no goods out of the air): he works only from what he holds (job "hold"). An input that is in the town's
# stock but not in his hands is a fetch (job "smith_fetch"; "fetch" is the camp gatherer's key): he walks to the spot of each (Tom's stock at the yard's goods end, the warehouse crate,
# the yard's goods pile, a log pile) and takes it there. What he makes (job "made") he carries to the yard's goods end and lays it there.
# The tools and weapons go into the town's stores as before.
# shortcut: a hand-gathered input (gather_goods: sticks) is taken at the make with no walk, from his stock, a crate, a yard pile or the pile
# by the fire, as the builders take theirs (_build_take).
# shortcut: inputs he fetched for a recipe that is no longer wanted (the ingots reached keep_ingots meanwhile) stay in his hands until a
# recipe uses them; Tom, the builders and the keeper do not see them. Each make is a fetch walk, the make and a lay walk, so the smith
# makes about a third as much an hour as before (smith_steps_per_hour 4 unchanged).
func _smith_step(t: Dictionary, job: Dictionary) -> bool:
	if job.has("go"):   # at the spot he walked to
		_smith_arrive(t, job)
		return false

	_smith_work(t, job)
	_smith_go(t, job)
	return false


# At the walked-to spot: the made goods down at the goods end, or the fetch item taken from that one place; then the next walk.
func _smith_arrive(t: Dictionary, job: Dictionary) -> void:
	var go: Dictionary = job["go"]
	job.erase("go")

	if str(go.get("to", "")) == "lay":
		_smith_lay(t, job, str(go.get("item", "")))
	else:
		var item: String = str(go.get("item", ""))
		var fetch: Dictionary = job.get("smith_fetch", {})
		_smith_hold(job, item, _smith_take_at(t, job, item, int(fetch.get(item, 0)), str(go.get("from", "")), str(go.get("kind", ""))))
		fetch.erase(item)   # one stop an item: a short take (a player bought some) is decided again at the forge

	_smith_go(t, job)


# The smith's next walk: the made goods to the yard's goods end first, then the spot of the next fetch item. A spot the server cannot place
# (no yard yet, a test fake): taken in place, as the builders' carry (_fetch_spot). Nothing left: back to the forge (no "go").
func _smith_go(t: Dictionary, job: Dictionary) -> void:
	var y: Dictionary = t.get("yard", {})

	var made: Dictionary = job.get("made", {})

	if not made.is_empty():
		if not y.has("half_l"):
			_smith_lay(t, job, "")
		else:
			var item: String = str(made.keys()[0])   # each kind at its own goods pile (_yard_goods lays kind k at _goods_spot k)
			var goods: Array = y.get("goods", [])
			var k: int = goods.find(str(items.town_item_number(item)))
			var g: Vector3 = _goods_spot(y, k if k >= 0 else goods.size())
			job["go"] = {"to": "lay", "item": item, "at": [g.x, g.y, g.z]}
			_dirty = true
			return

	var fetch: Dictionary = job.get("smith_fetch", {})

	for item in fetch.keys():
		var sp: Dictionary = _smith_spot(t, job, str(item))

		if sp.is_empty():
			fetch.erase(item)   # gone from the town's stock meanwhile
			continue

		if sp["at"] == Vector3.INF:
			_smith_hold(job, str(item), _smith_take_at(t, job, str(item), int(fetch[item]), str(sp["from"]), str(sp["kind"])))
			fetch.erase(item)
			continue

		var at: Vector3 = sp["at"]
		job["go"] = {"to": "take", "item": str(item), "from": str(sp["from"]), "kind": str(sp["kind"]), "at": [at.x, at.y, at.z]}
		_dirty = true
		return

	job.erase("smith_fetch")


# Where the smith takes `item`, in the order _smith_take_at reads: {from, kind, at}; {} when the town has none.
func _smith_spot(t: Dictionary, job: Dictionary, item: String) -> Dictionary:
	var y: Dictionary = t.get("yard", {})
	var placed: bool = items.has_method("crew_item_pos")

	if item == "log":
		for kind in y.get("pile_order", []):
			var id: int = int(y.get("piles", {}).get(kind, -1))

			if int(items.crew_pile_count(id, str(t["id"]))) > 0:
				return {"from": "log", "kind": str(kind), "at": items.crew_item_pos(id) if placed else Vector3.INF}

		return {}

	if int(job.get("stock", {}).get(item, 0)) > 0:   # Tom's buys wait at the yard's goods end (carry limit a)
		return {"from": "stock", "kind": "", "at": _goods_spot(y, 0) if y.has("half_l") else Vector3.INF}

	if _crate_count(t, item) > 0:
		return {"from": "crate", "kind": "", "at": items.crew_item_pos(_crate_of(t, item, false)) if placed else Vector3.INF}

	for kind in y.get("goods", []):
		if items.town_item_id(int(kind)) == item and int(items.crew_pile_count(int(y["piles"].get(kind, -1)), str(t["id"]))) > 0:
			return {"from": "pile", "kind": str(kind), "at": items.crew_item_pos(int(y["piles"][kind])) if placed else Vector3.INF}

	return {}


# Takes up to n of item from that one place only: how many it took.
func _smith_take_at(t: Dictionary, job: Dictionary, item: String, n: int, from: String, kind: String) -> int:
	if n <= 0:
		return 0

	match from:
		"stock":
			return _stock_take(job, item, n)
		"crate":
			return _crate_take(t, item, n)
		"pile":
			return int(items.crew_pile_take(int(t.get("yard", {}).get("piles", {}).get(kind, -1)), str(t["id"]), n)[1])
		"log":
			return int(items.crew_pile_take(int(t.get("yard", {}).get("piles", {}).get(kind, -1)), str(t["id"]), n)[1])

	return 0


static func _smith_hold(job: Dictionary, item: String, n: int) -> void:
	if n > 0:
		var hold: Dictionary = job.get("hold", {})
		hold[item] = int(hold.get(item, 0)) + n
		job["hold"] = hold


# What the smith made goes into his hands (job "made") until he lays it at the yard's goods end.
static func _smith_out(job: Dictionary, item: String, n: int) -> void:
	var made: Dictionary = job.get("made", {})
	made[item] = int(made.get(item, 0)) + n
	job["made"] = made


# Lays the made `item` (all made goods when ""; no yard spot) on the yard's goods piles.
func _smith_lay(t: Dictionary, job: Dictionary, item: String) -> void:
	var made: Dictionary = job.get("made", {})

	for it in made.keys():
		if item == "" or str(it) == item:
			_yard_goods(t, str(items.town_item_number(str(it))), int(made[it]))
			made.erase(it)

	if made.is_empty():
		job.erase("made")


func _smith_work(t: Dictionary, job: Dictionary) -> void:
	var want: Dictionary = _tools_wanted(t)
	var needs: Array = []

	if _mend_step(t, job, []):   # tools: from the town's own ore only, nothing on Tom's buy list (Dave 23 Dec 2026)
		job.erase("needs")
		return

	for cls in want:
		var ids: Array = _smith_tool_ids(t, cls)

		for k in ids.size():
			var item: String = str(ids[k])
			var r: Dictionary = items.crew_recipe(item)

			if r.is_empty():
				continue

			if _smith_part_first(t, job, r, []):
				job.erase("needs")
				return   # this step made the bronze for it; the tool is the next step

			if not _smith_craft(t, job, r, [], 1):
				continue   # the best tier he has the town's own metal for (Dave 23 Dec 2026: the miners' copper and tin, smelted here; Tom buys none)

			var tool: Dictionary = items.town_tool(item)
			var store: Array = t.get("tool_store", [])
			store.append({"id": item, "class": cls, "uses": float(tool.get("uses", 0))})
			t["tool_store"] = store
			t["tools_made"] = int(t.get("tools_made", 0)) + 1

			job.erase("needs")

			_log(t, "the smith made a %s (%d in the store)" % [item, store.size()])
			return

	var weapon: String = _weapon_wanted(t)   # a guard's weapon, after the workers' tools
	var wr: Dictionary = items.crew_recipe(weapon) if weapon != "" else {}

	for need in wr.get("needs", []):   # a part of his own in it (the bronze for a bronze mace): that first
		var part: Dictionary = _part_recipe(str(need[0])) if _smith_makes(t, str(need[0])) and _yard_count(t, str(need[0])) + int(job.get("hold", {}).get(str(need[0]), 0)) < int(need[1]) else {}

		if not part.is_empty() and _smith_craft(t, job, part, needs, 1):
			_smith_out(job, str(need[0]), int(part["gives"]))
			job.erase("needs")
			_log(t, "the smith made %d %s for a guard's weapon" % [int(part["gives"]), str(need[0])])
			return

	if not wr.is_empty() and _smith_craft(t, job, wr, needs, 1):
		var ws: Array = t.get("weapon_store", [])
		ws.append(weapon)
		t["weapon_store"] = ws
		job.erase("needs")
		_log(t, "the smith made a %s for the guards" % weapon)

		for id in t["staff"]:   # straight to a guard who has none, not at the next pay
			if str(staff.get(str(id), {}).get("role", "")) == "guard" and str(staff[str(id)].get("weapon", "")) == "" and not staff[str(id)].has("store_due") and _guard_buy_of(t, staff[str(id)]) == "":
				_arm_guard(t, staff[str(id)], 0, true)   # from the store only: no buy
				break

		return

	for item in _smith_parts_wanted(t, job.get("hold", {})):
		var r: Dictionary = _part_recipe(item)

		if r.is_empty() or not _smith_craft(t, job, r, needs, 1):
			continue

		_smith_out(job, item, int(r["gives"]))
		t["parts_made"] = int(t.get("parts_made", 0)) + int(r["gives"])
		job.erase("needs")
		_log(t, "the smith made %d %s for the building sites" % [int(r["gives"]), item])
		return

	if _smelt_step(t, job, needs) or _kiln_step(t, job):
		job.erase("needs")
		return

	if not (job.get("smith_fetch", {}) as Dictionary).is_empty():
		job.erase("needs")   # on his way to fetch: nothing for Tom
		return

	job["needs"] = needs

	if not needs.is_empty() and str(job.get("fetch", "")) == "":
		job["blocked_day"] = _day(_now())   # nothing to make it from until Tom's next buy (not while he is out gathering sticks)

	return


# The tools of class `cls` the town's smiths make now, the best tier first: works.blacksmithy.tools (iron) once the Improved smithy stands,
# then works.blacksmith.tools_better (bronze, from the smith's own bronze), then works.blacksmith.tools (copper). NPC same rules (Dave
# 23 Dec 2026): iron ore needs a bronze or better pick, as a player's, so the smithy makes bronze picks.
func _smith_tool_ids(t: Dictionary, cls: String) -> Array:
	var out: Array = []

	for wk in [["blacksmithy", "tools"], ["blacksmith", "tools_better"], ["blacksmith", "tools"]]:
		var item: String = str(cfg.get("works", {}).get(wk[0], {}).get(wk[1], {}).get(cls, ""))

		if item != "" and (t.get("works", []) as Array).has(wk[0]) and not out.has(item):
			out.append(item)

	return out


# A part of the smith's own in tool recipe `r` (the bronze for a bronze pick) that he lacks: one batch of it, by its recipe, into his
# order's stock. True when he made it. What the part needs and nobody holds goes on `needs` (Tom's buy list), for `times` of recipe `r`.
func _smith_part_first(t: Dictionary, job: Dictionary, r: Dictionary, needs: Array, times: int = 1) -> bool:
	for need in r.get("needs", []):
		var nid: String = str(need[0])

		if not _smith_makes(t, nid) or int(job.get("hold", {}).get(nid, 0)) + int(job.get("stock", {}).get(nid, 0)) + _yard_count(t, nid) >= int(need[1]):
			continue

		var part: Dictionary = _part_recipe(nid)

		if part.is_empty() or not _smith_craft(t, job, part, needs, ceili(float(int(need[1]) * maxi(times, 1)) / float(maxi(int(part["gives"]), 1)))):
			return false

		var stock: Dictionary = job.get("stock", {})
		stock[nid] = int(stock.get(nid, 0)) + int(part["gives"])
		job["stock"] = stock
		_log(t, "the smith made %d %s for a tool" % [int(part["gives"]), nid])
		return true

	return false


# T2 tool care (Dave 5 Dec 2026: a copper or better tool is mended at the smithy; a stone or wooden tool is "held together with twine", it
# breaks and is made anew). At the pay a worker hands in his most worn tool of `cls` that has items.json repair costs, at or under
# tools.repair_at of its durability, when the town has a works for its repair_station (tools.repair_works). He keeps one to work with: only
# when he has another working one of the class or the tool store has one for him. The smith mends it (_mend_step).
func _hand_in(t: Dictionary, rec: Dictionary, cls: String, look_only: bool = false) -> bool:   # look_only: only whether he has one to hand in (true), nothing moves
	var tools: Array = rec.get("tools", [])
	var worst: int = -1

	for k in tools.size():
		var tool: Dictionary = tools[k]

		if str(tool["class"]) != cls or float(tool["uses"]) <= 0.0 or (worst >= 0 and float(tool["uses"]) >= float(tools[worst]["uses"])):
			continue

		var info: Dictionary = items.town_tool(str(tool["id"])) if items != null else {}

		if not (info.get("repair", []) as Array).is_empty() and _can_mend(t, str(info.get("station", ""))) \
				and float(tool["uses"]) <= float(cfg.get("tools", {}).get("repair_at", 0.25)) * float(info.get("uses", 0)):
			worst = k

	if worst < 0:
		return false

	var spare: bool = tools_of(rec, cls) > 1

	for s in t.get("tool_store", []):
		spare = spare or str(s["class"]) == cls

	if not spare:
		return false   # his only working tool of the class: he works on with it

	if look_only:
		return true

	var bin: Array = t.get("tool_repair", [])
	bin.append(tools[worst])
	t["tool_repair"] = bin
	tools.remove_at(worst)
	_dirty = true
	_log(t, "%s handed in a worn %s for mending (%d at the smith)" % [str(rec.get("name", rec.get("id", ""))), str(bin.back()["id"]), bin.size()])
	return true


# Whether the town has a works that mends at `station` (tools.repair_works: items.json repair_station -> the works with that station).
func _can_mend(t: Dictionary, station: String) -> bool:
	for w in cfg.get("tools", {}).get("repair_works", {}).get(station, []):
		if (t.get("works", []) as Array).has(str(w)):
			return true

	return false


# The smith mends the first handed-in tool he has the repair costs for (as the player's repair: items.json repair at its station; the sticks
# he gathers himself, gather_goods): its uses go back to its durability and it goes into the tool store. What he lacks goes on `needs` for Tom.
func _mend_step(t: Dictionary, job: Dictionary, needs: Array) -> bool:
	var bin: Array = t.get("tool_repair", [])

	for k in bin.size():
		var info: Dictionary = items.town_tool(str(bin[k]["id"]))

		var fix: Dictionary = {"needs": info.get("repair", [])}

		if not _can_mend(t, str(info.get("station", ""))):
			continue

		if _smith_part_first(t, job, fix, needs):
			return true   # the bronze for a bronze tool's mend first; the mend is the next step

		if not _smith_craft(t, job, fix, needs, 1):
			continue

		var tool: Dictionary = bin[k]
		bin.remove_at(k)
		tool["uses"] = float(info.get("uses", 0))
		var store: Array = t.get("tool_store", [])
		store.append(tool)
		t["tool_store"] = store
		t["tools_mended"] = int(t.get("tools_mended", 0)) + 1
		_log(t, "the smith mended a %s (%d in the store)" % [str(tool["id"]), store.size()])
		return true

	return false


# Whether the town's smith makes `item` for the building sites (works.blacksmith.makes once the smithy stands; works.blacksmithy.makes, the
# iron goods, once the Improved smithy stands).
func _smith_makes(t: Dictionary, item: String) -> bool:
	for w in ["blacksmith", "blacksmithy"]:
		if (t.get("works", []) as Array).has(w) and (cfg.get("works", {}).get(w, {}).get("makes", []) as Array).has(item):
			return true

	return false


# Every part the town's smiths make now: works.blacksmith.makes, and works.blacksmithy.makes (iron goods) once the Improved smithy stands
# (Lane A #2728: the iron list was not read, so the smith saw no demand for hinges or windows).
func _smith_makes_list(t: Dictionary) -> Array:
	var out: Array = []

	for w in ["blacksmith", "blacksmithy"]:
		if (t.get("works", []) as Array).has(w):
			out.append_array(cfg.get("works", {}).get(w, {}).get("makes", []))

	return out


# The town's stations by the smithy, in the order Pax lays them (_place_beside).
const STATIONS: Array = ["smelter", "kiln", "blacksmithy", "improved_smelter", "drying_rack", "smoker", "butcher_fire", "butcher_pot"]   # the last four by the butcher's shop (T4b slice 2)
const SMELTERS: Array = ["smelter", "improved_smelter"]


# How `item` is smelted (works[w].smelt[item]: ore, per (ore a unit, 1), fuel (an ore, 1)) by a smelter the town has (any configured one when
# built_only is false), with "work": w. {} when none smelts it.
func _smelt_cfg(t: Dictionary, item: String, built_only: bool = true) -> Dictionary:
	for w in SMELTERS:
		var sm: Dictionary = cfg.get("works", {}).get(w, {}).get("smelt", {})

		if sm.has(item) and (not built_only or (t.get("works", []) as Array).has(w)):
			var out: Dictionary = (sm[item] as Dictionary).duplicate()
			out["work"] = w
			return out

	return {}


# How many of the town's staff have this role.
func _role_count(t: Dictionary, role: String) -> int:
	var n: int = 0

	for id in t["staff"]:
		if str(staff.get(str(id), {}).get("role", "")) == role:
			n += 1

	return n


# The guards the town needs (thread pick, open to Dave: guards.per_staff working staff a guard, at least guards.min).
func _guards_needed(t: Dictionary) -> int:
	var gc: Dictionary = cfg.get("guards", {})
	var working: int = 0

	for id in t["staff"]:
		if not str(staff.get(str(id), {}).get("role", "")) in ["manager", "planner", "guard"]:
			working += 1

	return mini(maxi(int(gc.get("min", 2)), ceili(float(working) / float(maxi(int(gc.get("per_staff", 4)), 1)))), _rows_of("guard").size())


# Before each upgrade stage (Dave 20 Dec 2026, cmsg_01CXrz1MQazDDtx9aw4upYFpCRBKsS58NGeGPE4PX2qCCY: "make sure it has the finances ... the staff
# ... the guards to maintain the peace and patrol the roads"): each built work has its worker, and the town has the guards it needs. The money
# check is the stage's upgrade_days.
func _upgrade_ok(t: Dictionary) -> bool:
	var works: Array = t.get("works", [])

	var worker_of: Dictionary = {"sawmill": "sawyer", "wagon": "carter", "blacksmith": "smith"}

	for w in worker_of:
		var role: String = str(worker_of[w])

		if works.has(w) and not _has_role(t, role) and not _rows_of(role).is_empty():
			return false

	return _role_count(t, "guard") >= _guards_needed(t)


# The day's wages of the town's staff.
func _wages_a_day(t: Dictionary) -> int:
	var n: int = 0

	for id in t.get("staff", []):
		n += int(staff.get(str(id), {}).get("wage_copper", 0))

	return n


# Whether the town makes `item` itself (Dave 20 Dec 2026, make before buy): a smith's part, an ingot the smelter smelts from ore on the yard's
# piles, charcoal from the kiln. Tom buys only buy_share of such a good.
func _town_makes(t: Dictionary, item: String) -> bool:
	var works: Array = t.get("works", [])

	if _smith_makes(t, item) or (item == "charcoal" and works.has("kiln")):
		return true

	var sm: Dictionary = _smelt_cfg(t, item)
	var ore: String = str(sm.get("ore", ""))
	return (ore != "" and ((cfg.get("free_goods", []) as Array).has(ore) or _yard_count(t, ore) > 0 or _dig_open(t, ore))) or _dig_open(t, item)   # sand for glass: the yard's or a sand pit's


# One craft of recipe r (times `times` for the needs list) from the smith's stock and the yard's piles: true when made (its needs taken). Short:
# what he lacks goes on `needs` for Tom (not a part he makes himself: that he makes first, _smith_parts_wanted).
func _smith_craft(t: Dictionary, job: Dictionary, r: Dictionary, needs: Array, times: int) -> bool:
	if not (job.get("smith_fetch", {}) as Dictionary).is_empty():
		return false   # a fetch for an earlier recipe is under way: that recipe first

	var short: bool = false
	var hold: Dictionary = job.get("hold", {})
	var away: Dictionary = {}

	for need in r["needs"]:
		var nid: String = str(need[0])
		var by_hand: bool = _hand_gathered(job, nid)
		var held: int = int(hold.get(nid, 0))
		var have: int = held + int(job.get("stock", {}).get(nid, 0)) + _yard_count(t, nid) + (maxi(_camp_has(t, nid), 0) if by_hand else 0)

		if have < int(need[1]):
			short = true

			if by_hand and t.has("centre") and not _none_today(job, nid):
				job["fetch"] = nid   # he goes for the sticks himself (_gather_hand; NPC same rules, Dave 23 Dec 2026)
			elif by_hand:
				needs.append([nid, int(need[1])])   # none in reach today: he waits for the day (Tom buys no gathered goods)
			elif not _smith_makes(t, nid):
				needs.append([nid, int(need[1]) * maxi(times, 1) - _yard_count(t, nid) - held])   # T2 review: Tom takes the order's stock off himself (_buy_for_builds)
		elif held < int(need[1]) and not by_hand:
			away[nid] = int(need[1]) - held

	if short:
		return false

	if not away.is_empty():
		job["smith_fetch"] = away   # NPC same rules: he walks for it (_smith_go)
		return false

	for need in r["needs"]:
		var nid2: String = str(need[0])
		var from_hold: int = mini(maxi(int(hold.get(nid2, 0)), 0), int(need[1]))
		hold[nid2] = int(hold.get(nid2, 0)) - from_hold

		if from_hold < int(need[1]):
			_smith_take(t, job, nid2, int(need[1]) - from_hold)   # a hand-gathered input: his stock, then the pile by the fire

	job["hold"] = hold
	return true


# Takes n of a hand-gathered item for the smith: his order's stock, then the yard's pile, then the pile by the fire.
func _smith_take(t: Dictionary, job: Dictionary, item: String, n: int) -> void:
	var stock: Dictionary = job.get("stock", {})
	var from_stock: int = mini(int(stock.get(item, 0)), n)

	if from_stock > 0:
		stock[item] = int(stock[item]) - from_stock

	job["stock"] = stock
	var rest: int = n - from_stock - _yard_take(t, item, n - from_stock)

	if rest > 0:
		_camp_take(t, item, rest)   # the sticks he gathered, off their pile by the fire


# The smith's parts the building sites wait for, a part he makes from (the bronze for bronze nails) before it: each order's site, its waiting
# sites and the next look_ahead, less what the yard's piles hold.
func _smith_parts_wanted(t: Dictionary, hold: Dictionary = {}) -> Array:   # hold: what the smith carries (counts as his)
	var makes: Array = _smith_makes_list(t)
	var demand: Dictionary = _smith_parts_demand(t)
	var out: Array = []

	for item in demand:
		if int(demand[item]) <= _yard_count(t, item):
			continue

		for need in _part_recipe(item).get("needs", []):   # its bronze first
			if makes.has(str(need[0])) and _yard_count(t, str(need[0])) + int(hold.get(str(need[0]), 0)) < int(need[1]) and not out.has(str(need[0])):
				out.append(str(need[0]))

		if not out.has(item):
			out.append(item)

	return out


# How many of each smith part (works.blacksmith.makes) the open building orders wait for: each order's site, its waiting sites and the next
# look_ahead sites.
func _smith_parts_demand(t: Dictionary) -> Dictionary:
	var makes: Array = _smith_makes_list(t)
	var demand: Dictionary = {}

	if makes.is_empty():
		return demand

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) != "build" or str(job.get("state", "")) == "done" or not job.has("site"):
			continue

		var ids: Array = [int(job["site"])]

		for r in job.get("waiting", []):
			ids.append(int(r[0]))

		for r in (job.get("sites", []) as Array).slice(0, int(cfg.get("works", {}).get(str(job.get("works", "")), {}).get("look_ahead", 20))):
			ids.append(int(r[0]))

		for id in ids:
			for row in items.crew_site_needs(id).get("needs", []):
				if makes.has(str(row[0])):
					demand[str(row[0])] = int(demand.get(str(row[0]), 0)) + int(row[1])

	return demand


# The ingots the smith needs for the parts the open building orders wait for (_smith_parts_demand, less the yard's parts), a part he makes
# from (bronze) opened into its own ingots, less the ingots on the yard's piles. Tom buys the ore for them (coordinator 20 Dec 2026, Lane A
# #2726: the smith's order asked for 1 ingot, so Tom bought 1 ore).
func _smith_ingot_demand(t: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var demand: Dictionary = _smith_parts_demand(t)

	for item in demand:
		_part_ingots(t, item, int(demand[item]) - _yard_count(t, item), out, 0)

	for ingot in out.keys():
		out[ingot] = maxi(int(out[ingot]) - _yard_count(t, ingot), 0)

	return out


func _part_ingots(t: Dictionary, item: String, count: int, out: Dictionary, depth: int) -> void:
	var r: Dictionary = _part_recipe(item)

	if count <= 0 or r.is_empty() or depth > 3:
		return

	var times: int = ceili(float(count) / float(maxi(int(r["gives"]), 1)))

	for need in r["needs"]:
		var nid: String = str(need[0])

		if _smith_makes(t, nid):
			_part_ingots(t, nid, int(need[1]) * times, out, depth + 1)
		elif not _smelt_cfg(t, nid, false).is_empty():
			out[nid] = int(out.get(nid, 0)) + int(need[1]) * times


# The smelters' step: up to smelt_a_step of one ore (works[w].smelt[out].per of it a unit out; a free_goods item at no cost) off the
# yard's piles, then the ore Tom bought, into its ingots or panes while the yard holds fewer than keep_ingots of them, burning fuel (charcoal,
# else coal) an ore. Without fuel the order lists charcoal for Tom (the kiln's comes first, off the yard).
func _smelt_step(t: Dictionary, job: Dictionary, needs: Array) -> bool:
	if not (job.get("smith_fetch", {}) as Dictionary).is_empty():
		return false

	var hold: Dictionary = job.get("hold", {})

	for w in SMELTERS:
		var mc: Dictionary = cfg.get("works", {}).get(w, {})

		if not (t.get("works", []) as Array).has(w):
			continue

		for out in mc.get("smelt", {}):
			var sm: Dictionary = mc["smelt"][out]
			var ore: String = str(sm.get("ore", ""))
			var per: int = maxi(int(sm.get("per", 1)), 1)
			var free: bool = (cfg.get("free_goods", []) as Array).has(ore)
			var have: int = int(mc.get("smelt_a_step", 4)) if free else int(hold.get(ore, 0)) + _yard_count(t, ore) + int(job.get("stock", {}).get(ore, 0))
			var ore_n: int = mini(have, int(mc.get("smelt_a_step", 4)))
			var n: int = floori(float(ore_n) / float(per))

			if n <= 0 or _yard_count(t, out) >= int(mc.get("keep_ingots", 20)):
				continue

			ore_n = n * per
			var fuel_n: int = ore_n * int(sm.get("fuel", 1))
			var fuel: String = ""

			for f in mc.get("fuel", ["charcoal", "coal"]):
				if int(hold.get(str(f), 0)) + int(job.get("stock", {}).get(str(f), 0)) + _yard_count(t, str(f)) >= fuel_n:
					fuel = str(f)
					break

			if fuel == "":
				needs.append(["charcoal", fuel_n])
				continue

			var away: Dictionary = {}

			if not free and int(hold.get(ore, 0)) < ore_n:
				away[ore] = ore_n - int(hold.get(ore, 0))

			if int(hold.get(fuel, 0)) < fuel_n:
				away[fuel] = fuel_n - int(hold.get(fuel, 0))

			if not away.is_empty():
				job["smith_fetch"] = away   # NPC same rules: he walks for the ore and the fuel (_smith_go), then smelts back at his works
				return true

			hold[fuel] = int(hold.get(fuel, 0)) - fuel_n

			if not free:
				hold[ore] = int(hold.get(ore, 0)) - ore_n

			job["hold"] = hold
			_smith_out(job, out, n)
			t["ingots_smelted"] = int(t.get("ingots_smelted", 0)) + n
			_log(t, "the smith smelted %d %s into %d %s" % [ore_n, ore, n, out])
			return true

	return false


# The kiln's step: one log burnt to charcoal (works.kiln.charcoal_a_log, the kiln's yield) while the yard holds fewer than keep_charcoal.
# NPC same rules: he fetches the log from a yard log pile first (_smith_go) and carries the charcoal back.
func _kiln_step(t: Dictionary, job: Dictionary) -> bool:
	var kc: Dictionary = cfg.get("works", {}).get("kiln", {})

	if not (t.get("works", []) as Array).has("kiln") or _yard_count(t, "charcoal") >= int(kc.get("keep_charcoal", 40)) or not (job.get("smith_fetch", {}) as Dictionary).is_empty():
		return false

	var hold: Dictionary = job.get("hold", {})

	if int(hold.get("log", 0)) > 0:
		hold["log"] = int(hold["log"]) - 1
		_smith_out(job, "charcoal", int(kc.get("charcoal_a_log", 100)))
		_log(t, "the smith burnt a log to %d charcoal" % int(kc.get("charcoal_a_log", 100)))
		return true

	if not _smith_spot(t, job, "log").is_empty():
		job["smith_fetch"] = {"log": 1}
		return true

	return false


# Takes up to n of item from the order's stock: how many it took.
static func _stock_take(job: Dictionary, item: String, n: int) -> int:
	var stock: Dictionary = job.get("stock", {})
	var got: int = mini(int(stock.get(item, 0)), n)

	if got > 0:
		stock[item] = int(stock[item]) - got

	return got


# How many of `item` the yard's goods piles hold.
func _yard_count(t: Dictionary, item: String) -> int:
	return _pile_count(t, item) + _crate_count(t, item)   # the warehouse crates count as the town's stock too


func _pile_count(t: Dictionary, item: String) -> int:
	var y: Dictionary = t.get("yard", {})

	for kind in y.get("goods", []):
		if items.town_item_id(int(kind)) == item:
			return int(items.crew_pile_count(int(y["piles"].get(kind, -1)), str(t["id"])))

	return 0


# Takes up to n of `item` off the yard's goods pile: how many it took.
func _yard_take(t: Dictionary, item: String, n: int) -> int:
	var got: int = _crate_take(t, item, n)   # the warehouse crates first
	return got + _pile_take(t, item, n - got)


func _pile_take(t: Dictionary, item: String, n: int) -> int:
	var y: Dictionary = t.get("yard", {})

	if n <= 0:
		return 0

	for kind in y.get("goods", []):
		if items.town_item_id(int(kind)) == item:
			return int(items.crew_pile_take(int(y["piles"].get(kind, -1)), str(t["id"]), n)[1])

	return 0


# One work step wears the main tool of one of the order's workers, in turn.
func _wear(t: Dictionary, job: Dictionary, uses: float = -1.0, tool_cls: String = "") -> void:   # uses: this wear, else tools.uses_a_step of the job kind; tool_cls: another class than the kind's main tool (the farmer's sickle)
	job.erase("blow_tool")   # only this step's wear names the blow's tool
	var ws: Array = job.get("workers", [])

	if ws.is_empty():
		return

	var rec: Dictionary = staff.get(str(ws[int(job.get("wear_i", 0)) % ws.size()]), {})
	var amount: float = uses if uses >= 0.0 else float(cfg.get("tools", {}).get("uses_a_step", {}).get(_tool_kind(rec, job), 1.0))

	if amount <= 0.0:
		return   # no wear this step (a road wears by the station): the turn stays with the same worker

	var cls: String = tool_cls if tool_cls != "" else _tool_class(_tool_kind(rec, job))   # a dig pit wears the shovel

	if cls == "":
		return   # no tool for this kind: the turn stays with the same worker

	job["wear_i"] = int(job.get("wear_i", 0)) + 1

	for tool in rec.get("tools", []):
		if str(tool["class"]) != cls or float(tool["uses"]) <= 0.0:
			continue

		job["blow_tool"] = str(tool.get("id", ""))   # the tool this step's blow is struck with, even when it breaks on it (as a player's)
		tool["uses"] = float(tool["uses"]) - amount

		if float(tool["uses"]) <= 0.0:
			(rec["tools"] as Array).erase(tool)
			_log(t, "%s broke a %s (%d left)" % [str(rec["name"]), str(tool["id"]), tools_of(rec, cls)])

		return

func paid_today(id: String) -> bool:
	return int(staff.get(id, {}).get("paid_day", -1)) >= _day(_now())


# Town founding review S5 (23 Dec 2026, F5: "a broke town has no way back"; plan /mnt/project-files/design/TOWN_BROKE_CREW_PLAN.md): on a pay
# day with no coin for his wage, a staff member of startup.roles (Tom, Pax, the workers) works the morning's stone tools order unpaid, and Tom
# sells them, so the funds come back. Only that order; when it ends for the day he goes home as the unpaid do. Thread pick, open to Dave.
# The town in debt is told (S5): on the first pay day the crew works unpaid, a line in the job board's Notices (town news) and a "How is
# the town doing?" choice for Tom and the warehouse keeper (town_talk.json "funds" node); on the first pay day with no unpaid crew again, a
# news line and the choice goes. t.in_debt holds the state between pay days. Thread pick: the debt is shown, never its sum.
func _debt_notice(t: Dictionary, in_debt: bool) -> void:
	if in_debt == bool(t.get("in_debt", false)):
		return

	t["in_debt"] = in_debt
	var name: String = str(t.get("name", "the town"))
	family.add_news(t, ("%s cannot pay wages. The crew works unpaid and sells stone tools." if in_debt else "%s pays its wages again.") % name)

	for id in t.get("staff", []):
		var rec: Dictionary = staff.get(str(id), {})

		if str(rec.get("role", "")) in ["manager", "keeper"] and not rec.has("vendor"):
			_add_talk(rec)   # the "funds" choice in or out

	_dirty = true


# Dave's play test 24 Dec 2026 (live 15208: "everyone is standing around doing nothing"; "they should never be without jobs"): on a pay day
# with no coin for his wage, every staff member works on (all his orders and rounds, not only the stone tools), and the town owes him that
# wage (rec owed_copper, paid back by _pay_owed). startup.broke_crew false: the old rule (the unpaid stay home). The town account plan
# (Dave 24 Dec 2026) replaces this with an account later.
func _crew_can_go_unpaid(_t: Dictionary, _rec: Dictionary) -> bool:
	return bool(cfg.get("startup", {}).get("broke_crew", true))


# The wages owed (_crew_can_go_unpaid) paid back on a pay day from the funds above the tools reserve (_buy_reserve), the oldest debt first
# (the most owed), at most pay.owed_days_a_day of his wage a day, so the funds never fall to nothing.
func _pay_owed(t: Dictionary) -> void:
	var spare: int = int(t.get("funds_copper", 0)) - _buy_reserve(t)
	var owed: Array = (t.get("staff", []) as Array).filter(func(id): return int(staff.get(str(id), {}).get("owed_copper", 0)) > 0)
	owed.sort_custom(func(x, y): return int(staff[str(x)]["owed_copper"]) > int(staff[str(y)]["owed_copper"]))

	for id in owed:
		if spare <= 0:
			return

		var rec: Dictionary = staff[str(id)]
		var pay: int = mini(mini(int(rec["owed_copper"]), spare), maxi(_wage_due(rec), 1) * int(cfg.get("pay", {}).get("owed_days_a_day", 1)))
		rec["owed_copper"] = int(rec["owed_copper"]) - pay
		rec["purse"] = int(rec.get("purse", 0)) + pay
		t["funds_copper"] = int(t["funds_copper"]) - pay
		spare -= pay
		_log(t, "Tom paid %s %d copper of the wages owed (%d still owed)" % [str(rec.get("name", id)), pay, int(rec["owed_copper"])])
		_dirty = true


func _broke_crew(rec: Dictionary) -> bool:
	return not rec.is_empty() and int(rec.get("broke_day", -1)) >= _day(_now()) and not paid_today(str(rec.get("id", "")))


# --- The town account (Dave 24 Dec 2026, cmsg_01CXrz1MQazDDtx9aw4upYFpUj91UJz4pQqDZjj1wCmdLg; TOWN_PLAN_REVIEW.md problem 1, slice 1, picks
# D1 and Q6-Q7). pay.account true: each staff member's wage goes into his town account (rec account_copper, credit in Tom's ledger) each
# work day; no coin moves. His meals (the larder at the town price day.meals_copper; Marga's kitchen only when the larder is empty, paid
# in coin from the funds) and his bed (the inn night, the house mortgage) come off the account. The account never goes below zero (Q7): the
# town feeds and beds its people, and the part he cannot cover is the town's cost (t.town_cost). Cash-out (D1): a staff member whose
# account holds pay.cashout_min and whose purse is below pay.shop_min asks Tom for coin to buy what the town does not sell; Tom pays up to
# one day's wage a day, only from the funds above the tools reserve, the largest account first. No interest (Q6). Tradespeople keep their
# purse and overdraft (TownTrades); the foragers on a wage (gatherers with no shop) are on the account. Wages owed from #3064 (owed_copper) move onto the account. The coin box now gets coin from sales and
# pays only outside buys and cash-outs. ---

func _on_account(rec: Dictionary) -> bool:
	var yard_hand: bool = str(rec.get("role", "")) == "gatherer" and not rec.has("vendor") and not rec.has("shop")   # a forager on a wage, not the shop's tradesperson
	return bool(cfg.get("pay", {}).get("account", false)) and not rec.is_empty() and (yard_hand or not TownTrades.is_trade(self, rec))


# The day's wage onto the account, then the day's meals and the bed off it.
func _account_day(t: Dictionary, rec: Dictionary, wage: int) -> void:
	rec["account_copper"] = int(rec.get("account_copper", 0)) + wage + int(rec.get("owed_copper", 0))
	rec.erase("owed_copper")
	rec["account_in"] = int(rec.get("account_in", 0)) + wage   # the wages credited since he was hired (the ledger's accounts page, later slice)
	var dc: Dictionary = cfg.get("day", {})
	var meals: int = int(dc.get("meals_copper", 16))

	if _larder_eat(t):
		_account_take(t, rec, meals)   # the town's own food at the town price: credit back to the town
	elif _outside_meals(t, rec, meals):
		_account_take(t, rec, meals)   # Marga's kitchen, paid in coin by the town for him
	else:
		t["unfed_days"] = int(t.get("unfed_days", 0)) + 1   # no larder food and no coin for the kitchen

	_pay_inn(t, rec)
	_dirty = true


# Takes up to n off his account (never below zero): what it took; the rest is the town's cost (cost false: the caller keeps the rest owed).
func _account_take(t: Dictionary, rec: Dictionary, n: int, cost: bool = true) -> int:
	var took: int = mini(maxi(int(rec.get("account_copper", 0)), 0), n)
	rec["account_copper"] = int(rec.get("account_copper", 0)) - took
	rec["account_out"] = int(rec.get("account_out", 0)) + took
	if cost:
		t["town_cost"] = int(t.get("town_cost", 0)) + (n - took)

	return took


# The day's meals from the meal vendor: her kitchen in this town (on account, no coin), else her beach shop paid in coin from the funds (an
# outside buy). False when there is no kitchen or no coin for the beach shop.
func _outside_meals(t: Dictionary, rec: Dictionary, meals: int) -> bool:
	var vendor: String = str(cfg.get("day", {}).get("meal_vendor", "marga"))

	if meals <= 0:
		return false

	if staff.has(vendor):
		return str(staff[vendor].get("town", "")) == str(rec.get("town", ""))   # she cooks in this town as its baker: the town's kitchen, on account, no coin (review #3068); in another town: no kitchen here

	if int(t.get("funds_copper", 0)) < meals or trade == null or not trade.has_shop(vendor):
		return false

	t["funds_copper"] = int(t["funds_copper"]) - meals
	_book(t, "meals", "meals", 1, vendor, -meals)
	trade.pay_in(vendor, meals)
	return true


# A staff member on the account asks for a cash-out: pay.cashout_min or more on the account and a purse below pay.shop_min.
func _asks_cash_out(rec: Dictionary) -> bool:
	var pc: Dictionary = cfg.get("pay", {})
	return _on_account(rec) and int(rec.get("account_copper", 0)) >= int(pc.get("cashout_min", 40)) and _savings(rec) < int(pc.get("shop_min", 40))


# Cash-outs (D1) on a pay day: coin from the funds above the tools reserve, at most one day's wage each, the largest account first.
func _cash_outs(t: Dictionary) -> void:
	var spare: int = int(t.get("funds_copper", 0)) - _buy_reserve(t)
	var ask: Array = (t.get("staff", []) as Array).filter(func(id): return _asks_cash_out(staff.get(str(id), {})))
	ask.sort_custom(func(x, y): return int(staff[str(x)]["account_copper"]) > int(staff[str(y)]["account_copper"]))

	for id in ask:
		if spare <= 0:
			return

		var rec: Dictionary = staff[str(id)]
		var pay: int = mini(mini(int(rec["account_copper"]), spare), maxi(_wage_due(rec), 1))
		rec["account_copper"] = int(rec["account_copper"]) - pay
		rec["cashed_out"] = int(rec.get("cashed_out", 0)) + pay
		rec["purse"] = int(rec.get("purse", 0)) + pay
		t["funds_copper"] = int(t["funds_copper"]) - pay
		_book(t, "cash-out", "copper", pay, str(rec.get("name", id)), -pay)
		spare -= pay
		_log(t, "%s cashed out %d copper from the town account (%d left)" % [str(rec.get("name", id)), pay, int(rec["account_copper"])])
		_dirty = true


# Paid today, or working on with his wage owed (_crew_can_go_unpaid).
func _working_today(rec: Dictionary) -> bool:
	return paid_today(str(rec.get("id", ""))) or _broke_crew(rec)


# A hand on this order's work: paid today, or working on with his wage owed (Dave 24 Dec 2026: never without a job).
func _counts_as_hand(rec: Dictionary, _job: Dictionary) -> bool:
	return _working_today(rec)


# Days off (Dave 22 Dec 2026: "on days off the stalls are closed", "only the inn, the temples and the guards work on days off"): on a town's
# day off its staff do not trade, except the roles in days_off_work. What the staff member says instead, or "" (open, or not town staff).
func trade_closed(npc_id: String) -> String:
	var rec: Dictionary = staff.get(npc_id, {})

	if not rec.is_empty() and healer.sick_kind(npc_id) != "":
		return "I am sick in bed. Come back when I am well."

	if rec.is_empty() or str(rec.get("role", "")) in cfg.get("days_off_work", []) or _work_day(_now(), town_of(str(rec.get("town", "")))):
		return ""

	return str(cfg.get("say_day_off", "The shop is closed today. Come back on a work day."))


# --- Pax's plan: the storage yard and the road to it (Dave 19 Dec 2026: at the edge of the town, on the road toward the mountains) ---

# The yard's level patches (yard_patch_m squares) over a length x width box at `centre`, its length along `dir`.
func _yard_patches(centre: Vector2, dir: Vector2, half_l: float, half_w: float) -> Array:
	var side: Vector2 = dir.orthogonal()
	var patches: Array = []
	var step: float = float(cfg.get("yard_patch_m", 4.0))
	var u: float = -half_l + step * 0.5

	while u < half_l:
		var v: float = -half_w + step * 0.5

		while v < half_w:
			var corner: Vector2 = centre + dir * u + side * v
			patches.append([corner.x, corner.y])
			v += step

		u += step

	return patches


# The yard's spot (Dave 21 Dec 2026 play test: the yard leveller dug "a giant hole" down by the water: the yard lay on a slope to the water, so
# levelling to its mean height cut metres into the high side). Dave's rule (19 Dec 2026) stays: at the edge of the town, toward the mountains.
# So Pax tries the mountain heading at the edge, then 22.5 and 45 degrees either side, then the same 20 m and 40 m further in. He takes the
# first spot with no patch in water and at most yard.max_spread_m between its highest and lowest patch; none that flat: the flattest dry one.
# [heading, distance from the flag]; heading Vector2.ZERO: no dry spot at all.
func _yard_dir(from: Vector2, first: Vector2, dist: float, half_l: float, half_w: float) -> Array:
	if first == Vector2.ZERO or not ground_height.is_valid():
		return [first, dist]

	var flattest: Array = [Vector2.ZERO, dist]
	var least: float = INF
	var limit: float = float(cfg.get("yard", {}).get("max_spread_m", 2.0))

	for back in [0.0, 20.0, 40.0]:
		for k in [0, 1, -1, 2, -2]:
			var dir: Vector2 = first.rotated(TAU * float(k) / 16.0)
			var lo: float = INF
			var hi: float = -INF
			var wet: bool = false

			for p in _yard_patches(from + dir * (dist - back), dir, half_l, half_w):
				var y: float = float(ground_height.call(float(p[0]), float(p[1])))
				lo = minf(lo, y)
				hi = maxf(hi, y)

				if water_depth.is_valid() and float(water_depth.call(Vector3(float(p[0]), y, float(p[1])))) > 0.05:
					wet = true
					break

			if wet:
				continue

			if hi - lo <= limit:
				return [dir, dist - back]

			if hi - lo < least:
				least = hi - lo
				flattest = [dir, dist - back]

	return flattest


# Pax looks over the town's land for the high ground (mining and logging lie that way) and sets two jobs: the road from the town hall, then
# the yard levelled at the edge of the circle. Picks, open to Dave: 16 headings, the land's mean height out to the reserve, a dry yard spot.
func survey(t: Dictionary) -> String:
	if not ground_height.is_valid():
		t["survey_failed"] = true   # no survey now; the next hall press tries again (never every frame)
		return ""

	var yard: Dictionary = cfg.get("yard", {})
	var half_l: float = float(yard.get("length_m", 40.0)) * 0.5
	var half_w: float = float(yard.get("width_m", 30.0)) * 0.5
	var from: Vector2 = Vector2(float(t["x"]), float(t["z"]))
	var best: float = -INF
	var best_dir: Vector2 = Vector2.ZERO

	for k in 16:
		var dir: Vector2 = Vector2.from_angle(TAU * float(k) / 16.0)
		var spot: Vector2 = from + dir * (float(t["radius_m"]) - half_l - 5.0)

		if water_depth.is_valid() and float(water_depth.call(Vector3(spot.x, float(ground_height.call(spot.x, spot.y)), spot.y))) > 0.05:
			continue   # no yard in a lake or a river

		var total: float = 0.0
		var count: int = 0
		var d: float = 300.0

		while d <= float(t["reserve_m"]):
			var at: Vector2 = from + dir * d
			total += float(ground_height.call(at.x, at.y))
			count += 1
			d += 150.0

		if count > 0 and total / float(count) > best:
			best = total / float(count)
			best_dir = dir

	if t.has("centre"):
		var mdir: Vector2 = Vector2.from_angle(float(t["centre"]["dir"]))
		var at_yard: Vector2 = from + mdir * (float(t["radius_m"]) - half_l - 5.0)

		if not water_depth.is_valid() or float(water_depth.call(_v3(at_yard))) <= 0.05:
			best_dir = mdir   # the yard on the mountain side, the same way as Pax's hall site (the road from the hall goes outward)

	var fit: Array = _yard_dir(from, best_dir, float(t["radius_m"]) - half_l - 5.0, half_l, half_w)
	best_dir = fit[0]

	if best_dir == Vector2.ZERO:
		t["survey_failed"] = true   # the next hall press tries again (never every frame)
		_log(t, "Pax found no dry yard spot")
		return "Pax found no dry spot for the yard."

	var centre: Vector2 = from + best_dir * float(fit[1])
	var hall: Vector2 = Vector2(float(t["hall"]["x"]), float(t["hall"]["z"]))
	var road_end: Vector2 = centre - best_dir * half_l
	var road_from: Vector2 = hall

	# The road starts where the hall's building no longer stands in its way (survey_blocked: the hoe road's building check).
	while items != null and road_from.distance_to(road_end) > 4.0 and items.survey_blocked(_v3(road_from), _v3(road_end)):
		road_from = road_from.move_toward(road_end, 2.0)

	t["yard"] = {"x": centre.x, "z": centre.y, "dir": best_dir.angle(), "half_l": half_l, "half_w": half_w}
	var jobs: Array = []

	if road_from.distance_to(road_end) > 2.0:
		var n: int = int(ceil(road_from.distance_to(road_end) / float(cfg.get("road_station_m", 0.7)))) + 1
		jobs.append({"id": "%s_road1" % t["id"], "kind": "road", "a": [road_from.x, road_from.y], "b": [road_end.x, road_end.y], "n": n, "i": 0, "prio": 401})

	var rows: int = int(ceil(half_w * 2.0 / 2.0)) + 1   # tree rows 2 m apart: a road's tree reach either side
	var grid: Array = _yard_patches(centre, best_dir, half_l, half_w)
	var level_y: float = 0.0

	for patch in grid:
		level_y += float(ground_height.call(float(patch[0]), float(patch[1])))

	level_y /= float(maxi(grid.size(), 1))
	# The yard is not levelled (Dave 21 Dec 2026: "I would not have leveled it"): its trees are cleared, and only the one-way wagon loop round
	# its middle (yard.loop_r) is smoothed (_loop_patches).
	var patches: Array = _loop_patches(centre, float(yard.get("loop_r", 14.0)))
	jobs.append({"id": "%s_yard1" % t["id"], "kind": "yard", "rows": rows, "row": 0, "patches": patches, "i": 0, "y": level_y, "tries": 0, "prio": 402})
	var stops: Array = []   # where the haulers look for logs: along the road every 5 m, then over the yard

	if road_from.distance_to(road_end) > 2.0:
		var d: float = 0.0

		while d <= road_from.distance_to(road_end):
			var at: Vector2 = road_from.move_toward(road_end, d)
			stops.append([at.x, at.y])
			d += 5.0

	stops.append_array(grid)
	jobs.append({"id": "%s_haul1" % t["id"], "kind": "haul", "stops": stops, "i": 0, "prio": 403, "after": jobs.map(func(j): return str(j["id"])).filter(func(id): return id in ["%s_road1" % t["id"], "%s_yard1" % t["id"]])})   # the logs are hauled once the yard's road and the yard have left them (not the main roads or the logging)
	t.erase("survey_failed")

	for job in jobs:
		_order_ready(job)

	t["jobs"] = (t.get("jobs", []) as Array) + jobs   # after the town centre's paths
	_log(t, "Pax: yard at %d, %d toward the high ground, road %d m from the hall" % [int(centre.x), int(centre.y), int(road_from.distance_to(road_end))])
	return "Pax put the storage yard at %d, %d, at the town's edge toward the high ground. The workers build the road from the hall to it, then level it." % [int(centre.x), int(centre.y)]


# --- Pax's map scan, the hall site and the town centre (design plan stage 2) ---

# The nearest sea shore, the nearest fresh water deep enough to fish in, and the nearest mountain foot, from the flag along scan_headings
# headings every scan_step_m out to scan_m: {"sea": [x, z, m], "fresh": [...], "mountain": [...]} (a place not found is left out).
# Sea and fresh water read ServerItems.water_kind_at (server_fish_water.gd kinds); the mountain foot is the first point mountain_rise_m above the flag.
func scan_places(t: Dictionary) -> Dictionary:
	var found: Dictionary = {}

	for k in int(cfg.get("scan", {}).get("headings", 32)):
		_scan_heading(t, k, found, {}, 0)

	return found


# The same scan in parts: headings until ms_per_tick is spent (at least one), then the rest on the next ticks. True when all are done;
# t["places"] then holds the result. Progress is in t["scan_run"]; a restart resumes from the last save, or from the start. The whole scan in one tick
# stopped the server for about 0.36 s (Lane A, 19 Dec 2026).
func _scan_some(t: Dictionary) -> bool:
	var sc: Dictionary = cfg.get("scan", {})
	var run: Dictionary = t.get("scan_run", {"k": 0, "found": {}})
	var part: Dictionary = run.get("part", {})
	var k: int = int(run["k"])
	var headings: int = int(sc.get("headings", 32))
	var stop_at: int = Time.get_ticks_usec() + int(float(sc.get("ms_per_tick", 8.0)) * 1000.0)

	while k < headings:
		if not _scan_heading(t, k, run["found"], part, stop_at):
			break   # the time is spent inside this heading: it goes on from part next tick

		k += 1

		if Time.get_ticks_usec() >= stop_at:
			break

	run["k"] = k
	run["part"] = part

	if k < headings:
		t["scan_run"] = run
		return false

	t.erase("scan_run")
	t["places"] = run["found"]
	return true


# One scan heading: out from the flag in step_m steps to reach_m; the nearest sea, fresh water and mountain on it go into found when nearer.
# With stop_at (usec, 0 = never) it looks at the clock every 8 steps: when the time is spent it keeps its place in `part` and returns false.
func _scan_heading(t: Dictionary, k: int, found: Dictionary, part: Dictionary, stop_at: int) -> bool:
	var sc: Dictionary = cfg.get("scan", {})
	var from: Vector2 = Vector2(float(t["x"]), float(t["z"]))
	var base_y: float = float(ground_height.call(from.x, from.y)) if ground_height.is_valid() else 0.0
	var kind_at: Callable = items.water_kind_at if items != null and "water_kind_at" in items else Callable()
	var headings: int = int(sc.get("headings", 32))
	var step: float = float(sc.get("step_m", 20.0))
	var reach: float = float(sc.get("reach_m", 2500.0))
	var dir: Vector2 = Vector2.from_angle(TAU * float(k) / float(headings))
	var d: float = float(part.get("d", step))
	var hit: Dictionary = part.get("hit", {})   # kind -> true once this heading found it: the nearest on each heading only
	var looked: int = 0

	while d <= reach:
		if stop_at > 0 and looked > 0 and looked % 8 == 0 and Time.get_ticks_usec() >= stop_at:
			part["d"] = d
			part["hit"] = hit
			return false

		looked += 1
		var at: Vector2 = from + dir * d

		if kind_at.is_valid() and not (hit.has("sea") and hit.has("fresh")):
			var w: Dictionary = kind_at.call(at.x, at.y)
			var kind: String = str(w.get("kind", ""))
			var what: String = "sea" if kind.begins_with("sea") else ("fresh" if kind in ["river", "lake"] and float(w.get("depth", 0.0)) >= float(sc.get("fish_depth_m", 1.5)) else "")

			if what != "" and not hit.has(what):
				hit[what] = true

				if not found.has(what) or d < float(found[what][2]):
					found[what] = [at.x, at.y, d]

		if not hit.has("mountain") and ground_height.is_valid() and float(ground_height.call(at.x, at.y)) - base_y >= float(sc.get("mountain_rise_m", 60.0)):
			hit["mountain"] = true

			if not found.has("mountain") or d < float(found["mountain"][2]):
				found["mountain"] = [at.x, at.y, d]

		if hit.size() >= 3:
			break

		d += step

	part.clear()
	return true


# Pax's first work once hired: the map scan, the town centre layout from the ground at the flag, the well, the hall site on the mountain side,
# and the orders for the centre's paths (hoe road stations, kind "path", before everything else on the board).
func plan_centre(t: Dictionary) -> void:
	var cc: Dictionary = cfg.get("centre", {})
	var places: Dictionary = t["places"] if t.has("places") else scan_places(t)   # _scan_some fills it over several ticks
	t["places"] = places
	var from: Vector2 = Vector2(float(t["x"]), float(t["z"]))
	var toward: Vector2 = Vector2(float(places["mountain"][0]), float(places["mountain"][1])) - from if places.has("mountain") else Vector2.RIGHT
	var mdir: Vector2 = toward.normalized() if toward.length() > 0.1 else Vector2.RIGHT
	var layout: String = _layout_of(t)
	var half: float = float(cc.get(layout, {}).get("half_m", 20.0))
	var well: Vector2 = from - mdir * float(cc.get("well_from_stone_m", 8.0))   # the founding stone under its pavilion holds the exact centre (Dave 19 Dec); the well stands off it, away from the hall

	if layout == "courtyard":
		well = from - mdir * (half + float(cc.get("courtyard", {}).get("well_out_m", 20.0)))   # the well in its own small area, off the work yard's far side

	var hall: Vector2 = from + mdir * (half + float(cc.get("hall_back_m", 14.0)))   # the hall faces the centre from the mountain side
	t["centre"] = {"layout": layout, "half_m": half, "dir": mdir.angle(), "stone": [from.x, from.y], "well": [well.x, well.y], "hall_site": [hall.x, hall.y]}
	var corners: Array = _centre_ring(from, mdir, layout, half)
	var jobs: Array = t.get("jobs", [])

	for n in corners.size():
		var a: Vector2 = corners[n]
		var b: Vector2 = corners[(n + 1) % corners.size()]
		jobs.append({"id": "%s_path%d" % [t["id"], n + 1], "kind": "path", "name": "town centre path %d" % (n + 1), "a": [a.x, a.y], "b": [b.x, b.y],
			"n": int(ceil(a.distance_to(b) / float(cfg.get("road_station_m", 0.7)))) + 1, "i": 0, "prio": 0})
		_order_ready(jobs.back())

	t["jobs"] = jobs
	_log(t, "Pax: %s; %s centre, well at %d, %d; hall site at %d, %d" % [_places_said(places), layout, int(well.x), int(well.y), int(hall.x), int(hall.y)])
	t["roads"] = []
	t["roads_todo"] = ROAD_ORDER.duplicate()   # plan_next_road: one a tick, then the logging


# --- Pax's rock survey (R-NPC-TOWN-ROADS, Dave 24 Dec 2026: "the road to the nearest boulders/dig site becomes the priority after the town
# square/circle"; "its ok to have pax survey the potential road first"; coordinator pick: the rock road goes to the NEAREST stone source even
# when a mountain exists; TOWN_PLAN_REVIEW.md problem 4). Before the second main road, Pax looks out from the flag in rings quarry.ring_m
# apart up to quarry.max_m, a probe every quarry.probe_m round each ring, nearest ring first: a probe asks the world for a boulder within
# quarry.field_m for a rock field: quarry.field_min boulders or more within quarry.cluster_m of one boulder (review of #3072: one boulder
# is not a quarry; crew_rock_field lays the scatter cells there as for a miner; a cell not laid yet makes him wait). The first field's
# boulder nearest the flag is places.rock and the road there is Quarry Rd (roads.names.quarry). The survey stops when its ring passes the
# high ground (places.mountain), so the nearest stone source wins, and at max_m: then the high ground as before. One probe a tick. A probe
# in water is skipped. Dig sites (clay, sand) as a fallback: a later slice.
# Dave 25 Dec 2026 replaces the nearest-stone pick: "what is quarry rd when we have mountain rd that is suppose to go to the boulders and the
# dig sites"; "the nearest boulders should be up near the mountains"; "I don't just mean a rock or two I mean a real pile of boulders"; "do not
# divide it into a quarry rd unless its a branch off the mountain rd very close to the mountains and wherever the quarry is". So with high
# ground found, Pax rings out from places.mountain (ring 0 = that spot), out to quarry.mountain_m, for a pile of quarry.field_min boulders
# (a real pile, not a few); Mountain Rd goes to the mountains and Quarry Rd is only a short branch off the nearest main road to that pile
# (_plan_road "quarry"). No pile there: Mountain Rd only. No high ground: rings from the flag out to max_m as before, and the rock road is
# Quarry Rd. A finished survey under these rules sets rock_v2 (the live repair re-runs older ones). ---

func _rock_seek(t: Dictionary) -> bool:
	var qc: Dictionary = cfg.get("quarry", {})
	var places: Dictionary = t.get("places", {})

	if qc.is_empty() or items == null or not items.has_method("crew_rock_field") or places.has("rock") or bool(t.get("rock_done", false)):
		return true

	var mtn: bool = places.has("mountain")
	var from: Vector2 = Vector2(float(t["x"]), float(t["z"]))
	var centre: Vector2 = Vector2(float(places["mountain"][0]), float(places["mountain"][1])) if mtn else from
	var run: Dictionary = t.get("rock_run", {"ring": 0 if mtn else 1, "k": 0})
	var ring_m: float = float(qc.get("ring_m", 100.0))
	var r: float = ring_m * float(run["ring"])
	var top: float = float(qc.get("mountain_m", 400.0)) if mtn else float(qc.get("max_m", 1500.0))

	if r > top:
		t["rock_done"] = true
		t["rock_v2"] = true
		t.erase("rock_run")
		_log(t, ("Pax found no pile of boulders within %d m of the mountains; Mountain Rd goes to the high ground" if mtn else "Pax found no pile of boulders within %d m; no rock road") % int(top))
		return true

	var n: int = 1 if r <= 0.0 else maxi(ceili(TAU * r / float(qc.get("probe_m", 150.0))), 6)
	var at: Vector2 = centre + Vector2.from_angle(TAU * float(run["k"]) / float(n)) * r
	var wet: bool = water_depth.is_valid() and float(water_depth.call(_v3(at))) > 0.05
	var found: Dictionary = {} if wet else items.crew_rock_field(_v3(at), float(qc.get("field_m", 40.0)), float(qc.get("cluster_m", 16.0)), int(qc.get("field_min", 6)), _v3(from))

	if found.has("wait"):
		t["rock_run"] = run
		return false   # the ground there is being laid out: the same probe next tick

	if found.has("pos"):
		var p: Vector3 = found["pos"]
		places["rock"] = [p.x, p.z, from.distance_to(Vector2(p.x, p.z))]
		t["places"] = places
		t["rock_done"] = true
		t["rock_v2"] = true
		t.erase("rock_run")
		_log(t, "Pax found a pile of %d boulders %d m out at %d, %d: %s" % [int(found.get("n", 0)), int(places["rock"][2]), int(p.x), int(p.z),
				"Quarry Rd branches off near the mountains to it" if mtn else "the rock road goes there (Quarry Rd)"])
		_dirty = true
		return true

	run["k"] = int(run["k"]) + 1

	if int(run["k"]) >= n:
		run["k"] = 0
		run["ring"] = int(run["ring"]) + 1

	t["rock_run"] = run
	_dirty = true
	return false


# --- The main roads (design plan stage 3) ---

# River Rd, Mountain Rd and Sea Lane, in ROAD_ORDER (R-NPC-TOWN-ROADS, Dave 24 Dec 2026), each from the centre's edge toward its place, as road orders of
# section_m each (prio 100, 200, 300 + section: the nearest section first, the roads in order). A place within same_way_deg of an earlier
# road's heading shares that road. t["roads"]: [{name, to, points}] for the street signs later.
# The next main road on Pax's list (one a tick: a road's route is up to thousands of height reads); with the list done, the logging orders.
# False when nothing is left to plan.
# A main road key's rank in ROAD_ORDER (1 first; 0 for none). A live town's Quarry Rd ("quarry", _quarry_fix) takes the rock road's rank.
static func _road_rank(key: String) -> int:
	return ROAD_ORDER.find("mountain" if key == "quarry" else key) + 1


# --- The live repair (TOWN_PLAN_REVIEW.md problem 12; Dave's play test 24 Dec 2026 on live 15208; coordinator pick D2: repair in place, which
# keeps his month and the testers' trades). Once a saved town (repair_v1 on the record), on its first morning with this code: the wages owed
# (#3064 owed_copper) go onto the staff accounts now, not at the next pay; with no rock survey yet, Pax runs it (rock_fix, one probe a tick)
# and, with a rock field found and no road to it, plans Quarry Rd to it (_quarry_fix). The rest needs no repair step: the never-idle staff,
# the road hauls and the road ranks (#3064) and the quotas from the count (_quota_day) run each morning for every town. ---
func _repair_live(t: Dictionary) -> void:
	if not t.has("roads") or t.has("roads_todo"):
		return   # a new town: it plans the roads with the survey

	_repair_quarry(t)

	if t.has("repair_v1"):
		return   # done

	t["repair_v1"] = _day(_now())
	var moved: int = 0

	for id in t.get("staff", []):
		var rec: Dictionary = staff.get(str(id), {})

		if _on_account(rec) and int(rec.get("owed_copper", 0)) > 0:
			moved += int(rec["owed_copper"])
			rec["account_copper"] = int(rec.get("account_copper", 0)) + int(rec["owed_copper"])
			rec.erase("owed_copper")

	if moved > 0:
		_log(t, "Tom put %d copper of wages owed onto the staff accounts" % moved)

	_dirty = true


# Live repair 2 (Dave 25 Dec 2026, one road: the _rock_seek notes). Once, a saved town whose rock survey ran under the old rules (no rock_v2):
# its old Quarry Rd comes off the plan (its road orders, log hauls and mine orders, done or not: the track already laid stays on the ground),
# the old road's mine orders lose their fallback wait, and Pax surveys again near the mountains (rock_fix, then _quarry_fix).
func _repair_quarry(t: Dictionary) -> void:
	if t.has("repair_v2") or bool(t.get("rock_v2", false)) or not cfg.has("quarry"):
		return

	t["repair_v2"] = _day(_now())
	var later: int = int(cfg.get("mining", {}).get("fallback_add", 100))
	var old: String = "%s_quarry" % t["id"]
	var dropped: int = (t["jobs"] as Array).size()
	t["jobs"] = (t["jobs"] as Array).filter(_not_old_quarry.bind(old))
	dropped -= (t["jobs"] as Array).size()
	t["roads"] = (t["roads"] as Array).filter(_not_quarry_road)

	for job in t["jobs"]:
		if bool(job.get("fallback", false)):
			job["prio"] = int(job["prio"]) - later
			job.erase("fallback")

	t.get("places", {}).erase("rock")
	t.erase("rock_done")
	t.erase("rock_run")
	t["rock_fix"] = true
	_log(t, "Pax goes out to look for a pile of boulders near the mountains (%d old Quarry Rd orders off the plan)" % dropped)
	_dirty = true


func _not_old_quarry(job: Dictionary, old: String) -> bool:
	return not str(job.get("id", "")).begins_with(old + "_") and not str(job.get("id", "")).begins_with(old + "mine")


func _not_quarry_road(road: Dictionary) -> bool:
	return str(road.get("to", "")) != "quarry"


# After the live repair's rock survey (rock_fix): Mountain Rd, where it ended short of the high ground (at an old rock field), goes on to the
# mountains (_extend_crossing, extend_any); then a pile found and no road passing it gets the Quarry Rd branch (key "quarry", the rock road's
# rank). The miners mine along it (_mountain_road gives Quarry Rd first); the other open mine orders move mining.fallback_add (100) later,
# so they wait behind Quarry Rd's (review #3074).
func _quarry_fix(t: Dictionary) -> void:
	t.erase("rock_fix")
	_dirty = true
	var places: Dictionary = t.get("places", {})
	var near: float = float(cfg.get("roads", {}).get("step_m", 25.0)) * 3.0

	for r in t.get("roads", []):
		var pts: Array = r.get("points", [])

		if str(r.get("to", "")) == "mountain" and places.has("mountain") and pts.size() >= 2 \
				and Vector2(float(pts.back()[0]), float(pts.back()[1])).distance_to(Vector2(float(places["mountain"][0]), float(places["mountain"][1]))) > near:
			r["cross_tried"] = false
			r["extend_any"] = true   # it went to an old rock field: on to the mountains

	for _k in (t.get("roads", []) as Array).size():
		_extend_crossing(t)   # one road a call

	_mark_beyond(t)

	if not places.has("rock") or not t.has("centre") or not _plan_road(t, "quarry"):
		return

	var road: Dictionary = t["roads"].back()
	_log(t, "Pax: %s to the rock field, %d pieces" % [str(road["name"]), (road["points"] as Array).size() - 1])

	if t.has("mining"):
		_plan_mining_on(t, road, 0)
		var later: int = int(cfg.get("mining", {}).get("fallback_add", 100))

		for job in t["jobs"]:   # review #3074: the miners work Quarry Rd first; the old rock road's open mine orders wait behind it as a fallback
			if str(job.get("kind", "")) == "mine" and not str(job["id"]).begins_with("%s_quarrymine" % t["id"]) and str(job.get("state", "")) != "done" and not bool(job.get("fallback", false)):
				job["prio"] = int(job["prio"]) + later
				job["fallback"] = true


func plan_next_road(t: Dictionary) -> bool:
	if not t.has("roads_todo"):
		return false

	var todo: Array = t["roads_todo"]

	if not todo.is_empty() and str(todo[0]) == "mountain" and not _rock_seek(t):
		return false   # Pax still looks for the nearest boulders (R-NPC-TOWN-ROADS: the rock road goes to the nearest stone source)

	while not todo.is_empty():
		if _plan_road(t, str(todo.pop_front())):
			return true

	if t.get("places", {}).has("mountain"):
		_plan_road(t, "quarry")   # Quarry Rd: only a branch near the mountains to the pile of boulders (Dave 25 Dec 2026)
		_mark_beyond(t)

	t.erase("roads_todo")
	_log(t, "Pax: main roads %s" % ", ".join((t["roads"] as Array).map(func(r): return "%s (%d points)" % [r["name"], (r["points"] as Array).size()])))
	plan_logging(t)
	return true


# One main road to the place `key` (fresh, mountain, sea: its rank 1 to 3, ROAD_ORDER); false when there is no such place or an earlier road serves it.
func _plan_road(t: Dictionary, key: String) -> bool:
	var rc: Dictionary = cfg.get("roads", {})
	var places: Dictionary = t.get("places", {})
	var from: Vector2 = Vector2(float(t["x"]), float(t["z"]))
	var half: float = float(t["centre"]["half_m"])
	var roads: Array = t.get("roads", [])
	t["roads"] = roads
	var jobs: Array = t["jobs"]
	var rank: int = _road_rank(key)
	var path_ids: Array = jobs.filter(func(j): return str(j["kind"]) == "path").map(func(j): return str(j["id"]))

	var begin: Vector2 = Vector2.INF   # where the route starts: the centre's edge, or a branch's main road point
	var stem_ids: Array = []   # a branch waits for the main road piece it leaves from

	if key == "mountain" and places.has("rock") and not places.has("mountain"):
		places = places.duplicate()
		places[key] = places["rock"]   # no high ground: the rock road goes to the boulders Pax found (Quarry Rd)
	elif key == "quarry":
		var stem: Dictionary = _branch_point(t)

		if stem.is_empty():
			return false   # no pile, no main road yet, or a main road already passes the pile

		places = places.duplicate()
		places[key] = places["rock"]
		begin = stem["at"]
		stem_ids = stem["after"]

	if not places.has(key):
		return false

	var to: Vector2 = Vector2(float(places[key][0]), float(places[key][1]))

	if begin == Vector2.INF:
		begin = from + (to - from).normalized() * half

	var heading: float = (to - begin).angle()
	var shared: String = ""

	for road in roads:
		if absf(angle_difference(heading, float(road["heading"]))) <= deg_to_rad(float(rc.get("same_way_deg", 30.0))):
			shared = str(road["name"])

	if shared != "" and key != "quarry":   # a live town's own Quarry Rd (_quarry_fix) goes to the rock field whatever lies that way
		_log(t, "Pax: the %s lies the same way as %s; that road serves both" % [key, shared])
		return false

	var name: String = str(rc.get("names", {}).get("quarry" if key == "mountain" and t.get("places", {}).has("rock") and not t.get("places", {}).has("mountain") else key, key))
	var points: Array = _route(begin, to, key != "mountain" and key != "quarry", true)
	var cross: Dictionary = {}   # piece index -> the crossing there (_crossing)

	for c in _route_cross:
		cross[int(c["k"])] = c

	roads.append({"name": name, "to": key, "heading": heading, "points": points.map(func(p): return [snappedf(p.x, 0.1), snappedf(p.y, 0.1)])})
	var bridge_ids: Array = []   # the road past a bridge waits for it (its builders cross on it)
	var section: int = 0
	var start: int = 0
	var per: int = maxi(int(round(float(rc.get("section_m", 50.0)) / float(rc.get("step_m", 25.0)))), 1)

	while start < points.size() - 1:
		var stop: int = mini(start + per, points.size() - 1)

		for k in range(start, stop):   # one order per straight piece; the section shares one prio so its pieces go together
			var a: Vector2 = points[k]
			var b: Vector2 = points[k + 1]

			if cross.has(k):
				jobs.append(_bridge_order(t, "%s_%s_%d" % [t["id"], key, k + 1], name, a, b, cross[k], rank * 100 + section, path_ids + stem_ids + bridge_ids + (["%s_%s_%d" % [t["id"], key, k]] if k > 0 else [])))
				bridge_ids.append(str(jobs.back()["id"]))
				continue

			jobs.append({"id": "%s_%s_%d" % [t["id"], key, k + 1], "kind": "road", "name": "%s section %d" % [name, section + 1], "a": [a.x, a.y], "b": [b.x, b.y],
				"n": int(ceil(a.distance_to(b) / float(cfg.get("road_station_m", 0.7)))) + 1, "i": 0, "prio": rank * 100 + section, "after": path_ids + stem_ids + bridge_ids, "lanes": rc.get("lanes_m", [0.0])})

			if _far_piece(t, jobs.back()):
				jobs.back()["prio"] = int(jobs.back()["prio"]) + int(rc.get("far_prio", 700))   # past the town: after the yard, hall, logging and mining

			_order_ready(jobs.back())

		section += 1
		start = stop

	_road_hauls(t)
	return true


# Where Quarry Rd leaves the main roads: the main road point nearest the pile of boulders (places.rock), with the id of the piece that ends
# there. {} with no pile, no main road, or a main road within 3 road steps of the pile (it passes the pile: no branch).
func _branch_point(t: Dictionary) -> Dictionary:
	var places: Dictionary = t.get("places", {})

	if not places.has("rock"):
		return {}

	var rock: Vector2 = Vector2(float(places["rock"][0]), float(places["rock"][1]))
	var best: Dictionary = {}
	var best_d: float = INF

	for road in t.get("roads", []):
		if str(road.get("to", "")) == "quarry":
			continue

		var pts: Array = road.get("points", [])

		for k in pts.size():
			var p: Vector2 = Vector2(float(pts[k][0]), float(pts[k][1]))

			if p.distance_to(rock) < best_d:
				best_d = p.distance_to(rock)
				best = {"at": p, "after": ["%s_%s_%d" % [t["id"], str(road["to"]), k]] if k > 0 else []}

	if best.is_empty() or best_d <= float(cfg.get("roads", {}).get("step_m", 25.0)) * 3.0:
		return {}

	return best


# A river crossing's bridge order (R-NPC-TOWN-ROADS, Dave 24 Dec 2026: "preferably they build a bridge to cover the river"; plan
# design/TOWN_ROADS_BRIDGES_PLAN.md D2 in the project files). The players' bridge blueprint: rustic logs when the water is slow enough for
# them (roads.cross_log_flow), else sturdy stone; the shortest deck (5, 10 or 20 m) that reaches the far bank; one 2 m bridge, so the road
# narrows to one lane there (coordinator pick). Its site goes down when the order starts (_bridge_place), as a player's hammer lays it; the
# builders then carry its materials from the yard and hammer it as any town site (_build_step). Prio: the road piece's (a far one after the
# town's work, as #3063).
func _bridge_order(t: Dictionary, id: String, road_name: String, a: Vector2, b: Vector2, c: Dictionary, prio: int, after: Array) -> Dictionary:
	var rc: Dictionary = cfg.get("roads", {})
	var length: float = a.distance_to(b)
	var deck: int = 5 if length <= 5.0 else (10 if length <= 10.0 else 20)
	var tier: String = "rustic_log_bridge" if float(c.get("flow", 0.0)) <= float(rc.get("cross_log_flow", 3.0)) else "sturdy_stone_bridge"
	var dir: Vector2 = (b - a).normalized()
	var job: Dictionary = {"id": id, "kind": "build", "bridge": true, "works": "bridge", "name": "%s bridge" % road_name, "site": -1, "a": [a.x, a.y], "b": [b.x, b.y],
		"at": [a.x, a.y], "bp": "%s_%d" % [tier, deck], "yaw": posmod(int(round(rad_to_deg(atan2(-dir.x, -dir.y)) / 15.0) * 15), 360), "span": snappedf(float(c.get("span", 0.0)), 0.1),
		"prio": prio, "after": after, "tries": 0}

	if _far_piece(t, {"kind": "road", "a": job["a"]}):
		job["prio"] = prio + int(rc.get("far_prio", 700))

	_order_ready(job)
	return job


# A saved town's main road that ended at a shore short of its place (planned before crossings, R-NPC-TOWN-ROADS): once, Pax plans on from
# its last point with crossings (_route), the bridge orders and the road pieces past them (plan D5). One road a morning.
func _extend_crossing(t: Dictionary) -> void:
	var places: Dictionary = t.get("places", {})
	var step: float = float(cfg.get("roads", {}).get("step_m", 25.0))

	if t.has("roads_todo"):
		return

	for road in t.get("roads", []):
		var key: String = str(road.get("to", ""))

		var goal: String = "rock" if key == "quarry" or (key == "mountain" and places.has("rock") and not places.has("mountain")) else key   # Quarry Rd (or, with no high ground, the rock road) ends at the boulders

		if bool(road.get("cross_tried", false)) or not places.has(goal) or (road.get("points", []) as Array).size() < 2:
			continue

		road["cross_tried"] = true
		_dirty = true
		var pts: Array = road["points"]
		var last: Vector2 = Vector2(float(pts.back()[0]), float(pts.back()[1]))
		var to: Vector2 = Vector2(float(places[goal][0]), float(places[goal][1]))

		if last.distance_to(to) <= step * 3.0:
			continue   # it reached its place

		var more: Array = _route(last, to, key != "mountain" and key != "quarry", true)

		var any: bool = bool(road.get("extend_any", false))   # live repair 2: Mountain Rd goes on to the mountains, water or not
		road.erase("extend_any")

		if (_route_cross.is_empty() and not any) or more.size() < 2:
			continue

		var cross: Dictionary = {}

		for c in _route_cross:
			cross[int(c["k"])] = c

		var rank: int = _road_rank(key)
		var base: int = pts.size() - 1   # the new pieces' numbers go on from the road's last
		var after: Array = ["%s_%s_%d" % [t["id"], key, base]]
		var bridge_ids: Array = []   # every piece past a bridge waits for it, so a given-up bridge parks them all (review #3073)
		var rc: Dictionary = cfg.get("roads", {})

		for k in more.size() - 1:
			var a: Vector2 = more[k]
			var b: Vector2 = more[k + 1]
			var id: String = "%s_%s_%d" % [t["id"], key, base + k + 1]
			var prio: int = rank * 100 + mini(99, floori(float(base + k) / 2.0))

			if cross.has(k):
				t["jobs"].append(_bridge_order(t, id, str(road["name"]), a, b, cross[k], prio, after + bridge_ids))
				bridge_ids.append(id)
			else:
				t["jobs"].append({"id": id, "kind": "road", "name": "%s section %d" % [str(road["name"]), floori(float(base + k) / 2.0) + 1], "a": [a.x, a.y], "b": [b.x, b.y],
					"n": int(ceil(a.distance_to(b) / float(cfg.get("road_station_m", 0.7)))) + 1, "i": 0, "prio": prio, "after": after + bridge_ids, "lanes": rc.get("lanes_m", [0.0])})

				if _far_piece(t, t["jobs"].back()):
					t["jobs"].back()["prio"] = prio + int(rc.get("far_prio", 700))

				_order_ready(t["jobs"].back())

			after = [id]   # each piece after the one before it (the bridge first)
			pts.append([snappedf(b.x, 0.1), snappedf(b.y, 0.1)])

		_log(t, "Pax: %s goes on %s (%d crossing%s)" % [str(road["name"]), "to the mountains" if any else "over the water", _route_cross.size(), "" if _route_cross.size() == 1 else "s"])
		_road_hauls(t)
		return   # one road a morning


# The bridge order's site, laid when the order is first worked: the same placing a player's hammer does (crew_place_site: server_items _place,
# server_bridges.place, its ramps from the ground). Refused: logged, tried again the next day; after roads.cross_tries refusals the bridge is
# given up, its road past it parked (the crew cannot reach it). True when the order ends.
func _bridge_place(t: Dictionary, job: Dictionary) -> bool:
	if int(job.get("blocked_day", -1)) >= _day(_now()):
		return false

	var at: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1]))
	var got: Dictionary = items.crew_place_site(str(job["bp"]), _v3(at), int(job["yaw"]), str(t["id"]))

	if got.has("id"):
		job["site"] = int(got["id"])
		job["site_kind"] = items.crew_bp_kind(str(job["bp"]))
		var g: Vector3 = _v3(at)
		job["site_pos"] = [g.x, g.y, g.z]
		_log(t, "Pax laid %s over the water (%s, %.0f m of water)" % [str(job["name"]), str(job["bp"]), float(job.get("span", 0.0))])
		_dirty = true
		return false

	job["tries"] = int(job.get("tries", 0)) + 1
	job["blocked_day"] = _day(_now())
	_log(t, "Pax could not lay %s: %s" % [str(job["name"]), str(got.get("why", "refused"))])

	if int(job["tries"]) < int(cfg.get("roads", {}).get("cross_tries", 3)):
		return false

	for other in t.get("jobs", []):
		if (other.get("after", []) as Array).has(str(job["id"])) and str(other.get("kind", "")) == "road" and str(other.get("state", "")) != "done":
			other["parked"] = true
			other["state"] = "done"

	return _finish(t, job, "%s given up: the crossing would not take a bridge" % str(job["name"]))


# Dave's play test 24 Dec 2026 (live 15208): "they piled the logs up all over the place where ever they laid. they did not bring them to a
# central storage yard and build long log piles". A main road station drops each tree it clears beside the road (server_items _road_drop),
# and no order carried them on. Now each main road piece gets a haul order, after the piece and the yard: the haulers walk its stops (every
# 5 m along, roads.haul_side_m out each side) and lay the logs on the yard's long piles (_haul_step, _yard_logs), as the yard road's haul
# does. A piece past the town (_far_piece) is hauled after the town's own work. A saved town gets them the next morning (_routines).
func _road_hauls(t: Dictionary) -> void:
	var rc: Dictionary = cfg.get("roads", {})
	var jobs: Array = t.get("jobs", [])
	var have: Dictionary = {}

	for job in jobs:
		if str(job.get("kind", "")) == "haul":
			have[str(job["id"])] = true

	var add: Array = []

	for job in jobs:
		if str(job.get("kind", "")) != "road" or not job.has("lanes") or bool(job.get("street", false)) or bool(job.get("spur", false)) or have.has(str(job["id"]) + "_haul"):
			continue

		var a: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1]))
		var b: Vector2 = Vector2(float(job["b"][0]), float(job["b"][1]))
		var side: Vector2 = (b - a).normalized().orthogonal()
		var stops: Array = []
		var d: float = 0.0

		while d <= a.distance_to(b):
			for off in rc.get("haul_side_m", [-6.0, 6.0]):
				var at: Vector2 = a.move_toward(b, d) + side * float(off)
				stops.append([snappedf(at.x, 0.1), snappedf(at.y, 0.1)])

			d += 5.0

		var prio: int = int(rc.get("haul_prio", 404)) + (int(rc.get("far_prio", 700)) if _far_piece(t, job) else 0)
		add.append({"id": str(job["id"]) + "_haul", "kind": "haul", "name": "%s logs to the yard" % str(job.get("name", "road")), "stops": stops, "i": 0, "prio": prio,
			"after": [str(job["id"]), "%s_yard1" % t["id"]]})
		_order_ready(add.back())

	if not add.is_empty():
		jobs.append_array(add)
		t["jobs"] = jobs
		_dirty = true


# --- Logging on Mountain Rd (design plan stage 4) ---

# One log order for each Mountain Rd piece, both sides, the town's end first, each after its own road piece (the road comes first). The road
# to the mountains is the one Pax planned there, or the road that serves that way. Its loggers fell the trees out to water or sand (_in_strip) from the
# piece that _may_cut allows, the nearest the road first, and pile the logs beside the road (_log_step).
func plan_logging(t: Dictionary) -> void:
	var road: Dictionary = _mountain_road(t)

	if road.is_empty():
		return

	_plan_logging_on(t, road, "_log")


# The log orders along one road, from point `from` (an extension's first piece), ids "<town><tag><piece>".
func _plan_logging_on(t: Dictionary, road: Dictionary, tag: String, from: int = 0) -> void:
	var lc: Dictionary = cfg.get("logging", {})
	var points: Array = road["points"]
	var jobs: Array = t["jobs"]
	var done_roads: Array = t.get("logged_roads", [])

	if not done_roads.has(str(road["name"])):
		done_roads.append(str(road["name"]))

	t["logged_roads"] = done_roads
	var base: int = int(lc.get("prio", 500)) + 100 * (done_roads.find(str(road["name"])))   # later roads after the earlier ones

	for k in range(from, points.size() - 1):
		jobs.append({"id": "%s%s%d" % [t["id"], tag, k + 1], "kind": "log", "name": "%s logging %d" % [road["name"], k + 1], "a": points[k], "b": points[k + 1], "n": 2,
			"prio": base + k, "after": ["%s_%s_%d" % [t["id"], road["to"], k + 1]], "felled": 0, "empty": 0, "piles": {}, "pile_order": []})
		_order_ready(jobs.back())

	_far_roads_later(t)   # the far road pieces these orders wait on go just before them
	_log(t, "Pax: logging along %s in %d pieces, the town's end first" % [road["name"], points.size() - 1 - from])


# The road toward the mountains: Mountain Rd, or the main road nearest its heading when another road serves it. {} with no mountains.
func _mountain_road(t: Dictionary) -> Dictionary:
	var places: Dictionary = t.get("places", {})

	if not places.has("mountain") and not places.has("rock"):
		return {}

	var from: Vector2 = Vector2(float(t["x"]), float(t["z"]))
	var target: Array = places["rock"] if places.has("rock") else places["mountain"]   # Quarry Rd when Pax found boulders
	var heading: float = (Vector2(float(target[0]), float(target[1])) - from).angle()
	var road: Dictionary = {}

	for r in t.get("roads", []):
		if str(r["to"]) == "quarry":
			return r   # a live town's Quarry Rd (_quarry_fix): the miners' road

	for r in t.get("roads", []):
		if str(r["to"]) == "mountain" or road.is_empty() or absf(angle_difference(heading, float(r["heading"]))) < absf(angle_difference(heading, float(road["heading"]))):
			road = r

			if str(r["to"]) == "mountain":
				break

	return road


# Stage 5 (Dave 19 Dec 2026: 3 more workers mine along Mountain Rd, stone, flint, copper, iron, tin; piles in the work yard sold to the vendors
# daily): one "mine" order a piece of Mountain Rd, the town's end first, after that piece is built and the yard is ready. Only miners take them.
func plan_mining(t: Dictionary) -> void:
	t["mining"] = true
	var road: Dictionary = _mountain_road(t)

	if road.is_empty():
		_log(t, "Pax: no road to the mountains, no mining")
		return

	_plan_mining_on(t, road, 0)
	_log(t, "Pax: mining along %s in %d pieces, the town's end first" % [road["name"], (road["points"] as Array).size() - 1])


# The mine orders for the road's pieces from `from` on. With mining.area_pieces, the pieces are cut into areas (Dave 21 Dec 2026: "clear all the
# bowlers in one area and put them into a stockpile... then they can go to the next set of boulders... It should be very systematic"); the
# road goes on only once an area is cleared (_next_mining_area). Each area gets one drop-off site (_plan_drop) where its miners pile their
# goods for the wagon.
func _plan_mining_on(t: Dictionary, road: Dictionary, from: int) -> void:
	var mc: Dictionary = cfg.get("mining", {})
	var points: Array = road["points"]
	var jobs: Array = t["jobs"]
	var per: int = int(mc.get("area_pieces", 0))
	var area: int = int(t.get("mine_areas", 0))

	for k in range(from, points.size() - 1):
		if per > 0 and (k - from) % per == 0:
			area += 1
			t["mine_areas"] = area
			_plan_drop(t, road, k, mini(k + per, points.size() - 1), area)

		var job: Dictionary = {"id": "%s_%smine%d" % [t["id"], "" if str(road["to"]) == "mountain" else str(road["to"]), k + 1], "kind": "mine", "name": "%s mining %d" % [road["name"], k + 1], "a": points[k], "b": points[k + 1], "n": 2,
			"prio": int(mc.get("prio", 600)) + k, "after": ["%s_%s_%d" % [t["id"], road["to"], k + 1], "%s_yard1" % t["id"]], "empty": 0, "pack": {}}

		if per > 0:
			job["area"] = area

		jobs.append(job)
		_order_ready(job)

	_far_roads_later(t)   # the far road pieces these orders wait on go just before them


# --- Drop-off sites (coordinator and Dave 21 Dec 2026, project chat: the miners need a place near the dig sites to pile rock, copper, iron, tin
# and misc, where the horse-drawn wagons turn and load; no wagon on steep ground unless a large level area is there) ---

# A drop-off site for the mining area of road pieces k0 to k1: the first level, dry spot beside the road, the town's end first, either side.
# Level: drops.flat_m at most between the highest and lowest ground over the loop. The site is a one-way wagon loop (drops.loop_r), its two
# loading spots on the far side, the goods piles inside the loop by them, and a waiting place on the road shoulder before the way in. The
# workers clear its trees and smooth only the loop's track (_loop_patches). None level: the area has no site; its miners use the nearest one
# (_drop_for), else the yard. Picks (coordinator, open to Dave): loop 12 m, 2 spots, flat 1.5 m.
func _plan_drop(t: Dictionary, road: Dictionary, k0: int, k1: int, area: int) -> void:
	var dc: Dictionary = cfg.get("drops", {})
	var r: float = float(dc.get("loop_r", 12.0))
	var points: Array = road["points"]

	for k in range(k0, k1):
		var a: Vector2 = Vector2(float(points[k][0]), float(points[k][1]))
		var b: Vector2 = Vector2(float(points[k + 1][0]), float(points[k + 1][1]))
		var along: Vector2 = (b - a).normalized()

		for side in [1.0, -1.0]:
			var c: Vector2 = a.lerp(b, 0.5) + along.orthogonal() * side * (r + float(dc.get("off_road_m", 4.0)))

			if _drop_flat(c, r, float(dc.get("flat_m", 1.5))):
				_drop_site(t, road, k, c, along, side, r, area)
				return

	_log(t, "Pax: no level ground for a drop-off site in mining area %d; its miners use the nearest site" % area)


# Level and dry over the loop: the ground at its middle and 16 points round it.
func _drop_flat(c: Vector2, r: float, flat: float) -> bool:
	if not ground_height.is_valid():
		return true   # (tests with no ground)

	var lo: float = INF
	var hi: float = -INF

	for i in 17:
		var p: Vector2 = c if i == 16 else c + Vector2.from_angle(TAU * float(i % 8) / 8.0) * (r if i < 8 else r * 0.5)

		if _wet(p):
			return false

		var y: float = float(ground_height.call(p.x, p.y))
		lo = minf(lo, y)
		hi = maxf(hi, y)

	return hi - lo <= flat


func _drop_site(t: Dictionary, road: Dictionary, k: int, c: Vector2, along: Vector2, side: float, r: float, area: int) -> void:
	var drops: Array = t.get("drops", [])
	var id: int = drops.size() + 1
	var to_road: Vector2 = -along.orthogonal() * side
	var far: float = (-to_road).angle()
	var spots: Array = []

	for d in [-0.6, 0.6]:
		var sp: Vector2 = c + Vector2.from_angle(far + d) * r
		spots.append([snappedf(sp.x, 0.1), snappedf(sp.y, 0.1)])

	var road_at: Vector2 = c + to_road * (r + float(cfg.get("drops", {}).get("off_road_m", 4.0)))
	var lane: Vector2 = road_at - to_road * 2.5 - along * (r + 6.0)   # on the shoulder, on the town side of the way in
	drops.append({"id": id, "area": area, "x": c.x, "z": c.y, "far": far, "r": r, "spots": spots, "lane": [snappedf(lane.x, 0.1), snappedf(lane.y, 0.1)],
		"held": {}, "piles": {}, "slots": [], "res": {}})
	t["drops"] = drops
	var patches: Array = _loop_patches(c, r)
	var job: Dictionary = {"id": "%s_drop%d" % [t["id"], id], "kind": "drop", "name": "the drop-off site %d" % id, "drop": id,
		"rect": {"x": c.x, "z": c.y, "dir": along.angle(), "half_l": r + 2.5, "half_w": r + 2.5}, "rows": int(ceil(r + 2.5)) + 1, "row": 0,
		"patches": patches, "i": 0, "tries": 0, "y": 0.0, "prio": _drop_prio(t, k),
		"after": ["%s_%s_%d" % [t["id"], road["to"], k + 1], "%s_yard1" % t["id"]]}
	(t["jobs"] as Array).append(job)
	_order_ready(job)
	_log(t, "Pax: drop-off site %d for mining area %d by %s at %d, %d" % [id, area, road["name"], int(c.x), int(c.y)])


# The patches of a one-way wagon loop: one each yard_patch_m round the circle, each smoothed toward its neighbours' ground (the mean of three).
# Only the track is smoothed (Dave 21 Dec 2026: the yard is not levelled).
func _loop_patches(c: Vector2, r: float) -> Array:
	var n: int = maxi(int(round(TAU * r / float(cfg.get("yard_patch_m", 4.0)))), 8)
	var pts: Array = []
	var ys: Array = []

	for i in n:
		var p: Vector2 = c + Vector2.from_angle(TAU * float(i) / float(n)) * r
		pts.append(p)
		ys.append(float(ground_height.call(p.x, p.y)) if ground_height.is_valid() else 0.0)

	var patches: Array = []

	for i in n:
		var y: float = (float(ys[i - 1]) + float(ys[i]) + float(ys[(i + 1) % n])) / 3.0
		patches.append([snappedf((pts[i] as Vector2).x, 0.1), snappedf((pts[i] as Vector2).y, 0.1), snappedf(y, 0.01)])

	return patches


# A drop-off site order's prio: with the wagon planned, right after the wagon's build order and before the town buildings; before that, among
# the mining orders. Lane A #2761 seeded run: at prio 591 the logging (500s) and the town buildings always came first, no worker made a site in
# over 100 game days, and the built wagon had nowhere to load.
func _drop_prio(t: Dictionary, k: int) -> int:
	if t.has("wagon"):
		return int(cfg.get("works", {}).get("wagon", {}).get("prio", 420)) + 1

	return int(cfg.get("mining", {}).get("prio", 600)) + k - 10


# Once the wagon is planned, every drop-off site order not yet done comes right after the wagon's build order (_drop_prio).
func _lift_drops(t: Dictionary) -> void:
	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "drop" and str(job.get("state", "")) != "done":
			job["prio"] = _drop_prio(t, 0)


# The drop-off site a mining order uses: its area's, else the nearest one (the miners carry or cart the goods down to it). Only a site whose
# loop the workers have made (the wagon fetches only from those: Lane A #2761, packs piled on an unmade site stayed there). {} none.
func _drop_for(t: Dictionary, job: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	var at: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1]))

	for d in t.get("drops", []):
		if not _done(t, "%s_drop%d" % [t["id"], int(d["id"])]):
			continue

		if int(d["area"]) == int(job.get("area", -1)):
			return d

		var dist: float = at.distance_to(Vector2(float(d["x"]), float(d["z"])))

		if dist < best_d:
			best_d = dist
			best = d

	return best


func _drop_of(t: Dictionary, id: int) -> Dictionary:
	for d in t.get("drops", []):
		if int(d["id"]) == id:
			return d

	return {}


# Goods pile slot k inside the loop, by the loading spots: 4 m in from the track, 0.2 rad apart round the far side.
static func _drop_pile_spot(d: Dictionary, k: int) -> Vector2:
	var ang: float = float(d["far"]) + (float(k) - 2.0) * 0.2
	return Vector2(float(d["x"]), float(d["z"])) + Vector2.from_angle(ang) * (float(d["r"]) - 4.0)


# A miner lays his pack on the site's piles, one pile a kind.
func _drop_goods(t: Dictionary, d: Dictionary, pack: Dictionary) -> Array:
	var said: Array = []
	var slots: Array = d["slots"]

	for kind in pack:
		if not slots.has(str(kind)):
			slots.append(str(kind))

		var at: Vector2 = _drop_pile_spot(d, slots.find(str(kind)))
		d["piles"][str(kind)] = items.crew_pile_goods(int(d["piles"].get(str(kind), -1)), _v3(at), int(kind), int(pack[kind]), str(t["id"]))
		d["held"][str(kind)] = int(d["held"].get(str(kind), 0)) + int(pack[kind])
		said.append("%d %s" % [int(pack[kind]), items.town_item_id(int(kind))])

	_dirty = true
	return said


func _drop_kg(d: Dictionary) -> float:
	var kg: float = 0.0

	for kind in d.get("held", {}):
		kg += float(d["held"][kind]) * items.crew_item_kg(items.town_item_id(int(kind)))

	return kg


# A mining order whose rocks wait for their ground to load: one log line after mining.wait_log_s real seconds (Lane A #2740: a miner stood
# 600 s at his first step with no line saying why).
func _ground_wait(t: Dictionary, job: Dictionary) -> void:
	var now_ms: int = Time.get_ticks_msec()

	if not job.has("wait_ms") or now_ms < int(job["wait_ms"]):
		job["wait_ms"] = now_ms
	elif now_ms - int(job["wait_ms"]) > int(float(cfg.get("mining", {}).get("wait_log_s", 120.0)) * 1000.0) and not bool(job.get("wait_said", false)):
		job["wait_said"] = true
		_log(t, "%s waits for its ground to load (%d s); the rocks round it are not laid out yet" % [str(job.get("name", "mining")), int((now_ms - int(job["wait_ms"])) / 1000.0)])


# The goods of one pick step into the order's pack (and its count for the area: _next_mining_area).
func _mine_goods(job: Dictionary, got: Dictionary) -> void:
	var pack: Dictionary = job.get("pack", {})
	job["at"] = [got["pos"].x, got["pos"].z]

	for row in got["goods"]:
		pack[str(int(row[0]))] = int(pack.get(str(int(row[0])), 0)) + int(row[1])
		job["got"] = int(job.get("got", 0)) + int(row[1])
		_credit_value(job, items.town_item_id(int(row[0])), int(row[1]))

	job["pack"] = pack


func _pack_total(job: Dictionary) -> int:
	var total: int = 0

	for kind in job.get("pack", {}):
		total += int(job["pack"][kind])

	return total


# Each morning (_routines): every mine order done, and the last area gave rock: the town's road goes on toward the mountains
# (Dave 21 Dec 2026: "They can continue the road further in towards the mountains or up the hillside as long as it's traversable by wagon then
# they can go to the next set of boulders"). mining.extend_pieces more pieces, each step the most uphill of the turns no steeper than the
# wagon's grade (roads.max_slope_in) and dry; with its logging, its haul orders, a drop-off site and mine orders. An area that gave no rock, a grade
# too steep, water, or mining.max_areas areas: the road ends there.
func _next_mining_area(t: Dictionary) -> void:
	var mc: Dictionary = cfg.get("mining", {})

	if not bool(t.get("mining", false)) or bool(t.get("mining_end", false)) or int(mc.get("area_pieces", 0)) <= 0:
		return

	var got: int = 0
	var area: int = int(t.get("mine_areas", 0))

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "mine":
			if str(job["state"]) != "done":
				return   # the area is not cleared yet

			if int(job.get("area", 0)) == area:
				got += int(job.get("got", 0))

	var road: Dictionary = _mountain_road(t)

	if got <= 0 or area >= int(mc.get("max_areas", 6)) or road.is_empty():
		t["mining_end"] = true
		_log(t, "Pax: no more rock this way; the miners' road ends here" if got <= 0 or road.is_empty() else "Pax: the miners have cleared %d areas; the road ends here" % area)
		return

	var points: Array = road["points"]
	var from: int = points.size() - 1
	var added: int = _extend_road(t, road, int(mc.get("extend_pieces", 8)))

	if added == 0:
		t["mining_end"] = true
		_log(t, "Pax: the ground past %s is too steep or wet for a wagon; the road ends here" % road["name"])
		return

	var before: int = (t["jobs"] as Array).size()
	_plan_logging_on(t, road, "_log", from)

	if bool(t.get("carting", false)):
		_add_carts(t, (t["jobs"] as Array).slice(before))

	_plan_mining_on(t, road, from)
	_log(t, "Pax: %s goes on %d pieces toward the mountains: the next mining area" % [road["name"], added])


# Up to `n` more pieces on the road's far end at the wagon's grade; their road orders. Returns the pieces added.
func _extend_road(t: Dictionary, road: Dictionary, n: int) -> int:
	var rc: Dictionary = cfg.get("roads", {})
	var step: float = float(rc.get("step_m", 25.0))
	var grade: float = 1.0 / float(rc.get("max_slope_in", 8.0))
	var points: Array = road["points"]

	if points.size() < 2 or not ground_height.is_valid():
		return 0

	var at: Vector2 = Vector2(float(points[-1][0]), float(points[-1][1]))
	var heading: float = (at - Vector2(float(points[-2][0]), float(points[-2][1]))).angle()
	var jobs: Array = t["jobs"]
	var rank: int = _road_rank(str(road["to"]))
	var added: int = 0

	for _n in n:
		var y0: float = float(ground_height.call(at.x, at.y))
		var best: Vector2 = Vector2.INF
		var best_rise: float = -INF

		for k in range(-3, 4):
			var next: Vector2 = at + Vector2.from_angle(heading + deg_to_rad(float(rc.get("turn_deg", 30.0))) * float(k) / 3.0) * step
			var rise: float = (float(ground_height.call(next.x, next.y)) - y0) / step

			if absf(rise) <= grade and not _wet(next) and rise - absf(float(k)) * 0.001 > best_rise:
				best_rise = rise - absf(float(k)) * 0.001   # up the hill; straight on wins a tie
				best = next

		if best == Vector2.INF:
			break

		var k1: int = points.size()
		points.append([snappedf(best.x, 0.1), snappedf(best.y, 0.1)])
		jobs.append({"id": "%s_%s_%d" % [t["id"], road["to"], k1], "kind": "road", "name": "%s piece %d" % [road["name"], k1], "a": [at.x, at.y], "b": points[-1],
			"n": int(ceil(at.distance_to(best) / float(cfg.get("road_station_m", 0.7)))) + 1, "i": 0, "prio": rank * 100 + 50 + k1, "after": [], "lanes": rc.get("lanes_m", [0.0]),
			"spur": true})   # the town's other work goes on; the new area's mine and drop orders wait for their own piece ("after")
		_order_ready(jobs.back())
		heading = (best - at).angle()
		at = best
		added += 1

	return added


# Stage 7 (design plan "Hauling"): once the yard is ready, one haul order a logging piece, after that piece's logging: a worker drags the town's
# log sleigh to the piece's roadside piles, loads hauling.load logs (a log sleigh holds 7, structures.json max_units) and lays them on the
# yard's piles. No tool. The town's sleigh: the workers make one from hauling.sleigh_logs of the town's own logs (log sleigh: 4 logs; thread
# pick, open to Dave: no trader sells a sleigh) and hauling.sleigh_goods (the player's 12 sticks and 8 twine, items.json log_sleigh) off the
# yard and the piles by the fire, twine twisted from plant fibre (NPC same rules, Dave 23 Dec 2026: no free materials).
# shortcut: the logs and goods are taken off their piles from afar; the sleigh is not drawn: the logs move with the hauler.
func plan_carting(t: Dictionary) -> void:
	t["carting"] = true
	_add_carts(t, t["jobs"])


# One haul order for each log order in `logs`.
func _add_carts(t: Dictionary, logs: Array) -> void:
	var jobs: Array = t["jobs"]
	var add: Array = []

	for job in logs:
		if str(job.get("kind", "")) != "log":
			continue

		add.append({"id": str(job["id"]).replace("_log", "_cart"), "kind": "cart", "name": str(job["name"]).replace("logging", "hauling"), "a": job["a"], "src": str(job["id"]),
			"prio": int(job["prio"]), "after": [str(job["id"]), "%s_yard1" % t["id"]], "load": {}})

	for job in add:
		jobs.append(job)
		_order_ready(job)

	_log(t, "Pax: %d haul orders, the roadside log piles to the yard" % add.size())


# The workers make the town's log sleigh (hauling.sleighs) from its own logs: the yard's piles first, then the roadside piles.
func _make_sleigh(t: Dictionary) -> void:
	var hc: Dictionary = cfg.get("hauling", {})

	if int(t.get("sleighs", 0)) >= int(hc.get("sleighs", 1)) or items == null:
		return

	if int(t.get("sleigh_day", -1)) >= _day(_now()):
		return   # one try a game day

	t["sleigh_day"] = _day(_now())
	var goods: Array = hc.get("sleigh_goods", [])   # NPC same rules (Dave 23 Dec 2026): the player's sticks and twine too, off the yard and the fire piles

	for g in goods:
		if _town_has(t, str(g[0])) < int(g[1]):
			_log(t, "the log sleigh waits for %s" % str(g[0]))
			return   # checked before any log is moved

	var need: int = int(hc.get("sleigh_logs", 4))
	var have: Array = []   # [[pile id, logs on it]] the town's piles, the yard's first
	var ids: Array = []
	var yard: Dictionary = t.get("yard", {})

	for kind in yard.get("pile_order", []):   # the yard's log piles only (its goods piles share the "piles" record)
		ids.append(yard.get("piles", {}).get(kind, -1))

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "log":
			ids.append_array((job.get("piles", {}) as Dictionary).values())

	var took: int = 0

	for id in ids:
		if took >= need:
			break

		var got: Array = items.crew_pile_take(int(id), str(t["id"]), need - took)
		took += int(got[1])
		have.append(got)

	if took < need:
		for got in have:
			if int(got[1]) > 0:
				_yard_logs(t, int(got[0]), int(got[1]))   # not enough logs yet: they go to the yard and wait there

		return

	for g in goods:
		_town_take(t, str(g[0]), int(g[1]))

	t["sleighs"] = int(t.get("sleighs", 0)) + 1
	_dirty = true
	_log(t, "the workers made a %s from %d town logs" % [str(hc.get("sleigh", "log_sleigh")), need])


static func _load_size(cargo: Dictionary) -> int:
	var n: int = 0

	for kind in cargo:
		n += int(cargo[kind])

	return n


# One hauler step at the roadside: logs off the piece's next pile onto the sleigh. A full sleigh, or a part load with no pile left, goes to the
# yard (work_spot; plan() unloads it on arrival). No pile and an empty sleigh: done.
# A loaded sleigh (or wagon) at the roadside log piles turns round at the nearest drop-off site loop, not on the road (coordinator 21 Dec 2026,
# keeping Dave's 19 Dec roadside piles as the loggers' drop-off): with a site whose loop is made within hauling.turn_m, the hauler goes round
# its far side first, then to the yard.
func _cart_off(t: Dictionary, job: Dictionary) -> void:
	_to_yard(job)
	job.erase("turn")
	var at: Vector2 = Vector2(float(job["at"][0]), float(job["at"][1])) if job.has("at") else Vector2(float(job["a"][0]), float(job["a"][1]))
	var best: float = float(cfg.get("hauling", {}).get("turn_m", 150.0))

	for d in t.get("drops", []):
		var c: Vector2 = Vector2(float(d["x"]), float(d["z"]))

		if c.distance_to(at) < best and _done(t, "%s_drop%d" % [t["id"], int(d["id"])]):
			best = c.distance_to(at)
			var far: Vector2 = c + Vector2.from_angle(float(d["far"])) * float(d["r"])
			job["turn"] = [snappedf(far.x, 0.1), snappedf(far.y, 0.1)]


func _cart_step(t: Dictionary, job: Dictionary) -> bool:
	if bool(job.get("deliver", false)):
		return false

	var cap: int = int(cfg.get("hauling", {}).get("load", 7))
	var cargo: Dictionary = job.get("load", {})
	var src: Dictionary = {}

	for j in t.get("jobs", []):
		if str(j["id"]) == str(job.get("src", "")):
			src = j

	var piles: Dictionary = src.get("piles", {})

	for key in src.get("pile_order", []):
		var spot: Variant = src.get("spots", {}).get(key)

		if spot == null:
			continue   # a pile from before the haulers (no spot saved)

		var number: int = int(str(key).substr(1).split("_")[0])
		var id: int = items.crew_pile_find(int(piles.get(key, -1)), _v3(Vector2(float(spot[0]), float(spot[1]))), number, str(t["id"]))

		if id < 0:
			continue

		piles[key] = id
		var got: Array = items.crew_pile_take(id, str(t["id"]), cap - _load_size(cargo))

		if int(got[1]) <= 0:
			continue

		cargo[str(int(got[0]))] = int(cargo.get(str(int(got[0])), 0)) + int(got[1])
		job["load"] = cargo
		job["at"] = spot

		if _load_size(cargo) >= cap:
			_cart_off(t, job)

		return false

	if not cargo.is_empty():
		_cart_off(t, job)
		return false

	return _finish(t, job, "%s done: the roadside piles are in the yard" % str(job.get("name", "hauling")))


# A hauler at the yard lays the sleigh's logs on the yard's piles.
func _unload(t: Dictionary, job: Dictionary) -> void:
	var n: int = 0

	for kind in job.get("load", {}):
		_yard_logs(t, int(kind), int(job["load"][kind]))
		n += int(job["load"][kind])

	t["logs_hauled"] = int(t.get("logs_hauled", 0)) + n
	job["load"] = {}
	job["deliver"] = false
	_dirty = true

# --- Stage 8: the town works (TOWN_ECONOMY.md "Town works"; Dave 19 Dec 2026: the town sells everything until it can set up its own blacksmith
# and sawmill). Part 1, the sawmill: Pax finds a spot at the water at River Rd's end where the game's own placement rules take the Sawmill
# blueprint (its wheel over running water), the workers build it from town stock (lumber sawn by hand from yard logs, stone from the yard, the
# rest bought by Tom from the traders after the wages and tools), then a town sawyer saws yard logs into lumber on the yard's goods piles.

static func _job_role(kind: String) -> String:
	return str({"mine": "miner", "shaft": "miner", "pit": "miner", "dig": "miner", "saw": "sawyer", "wagon": "carter", "smith": "smith", "farm": "farmer", "reap": "farmer", "forage": "gatherer", "bake": "baker"}.get(kind, "worker"))


# --- The town fisher (Town_Trades_Design.md v1.21 T6, s8 "Fisher": "Makes fish traps at his workbench. Sets them in River Rd's water. Checks
# them each morning. Smokes the catch."). Tobin moves in at the trades' T2 (move_vendor_to_staff); until then no staff row has the role.
# On shift, the first he can do: (1) a trap short of fisher.traps: he makes a Primitive fish trap from the yard's sticks and twine (or fibre)
# and sets it at the next trap spot; (2) a trap not looked at today: he walks to its shore spot and takes the catch out (the trap's hours
# are rolled as when a player opens it); (3) at the town smoker (t.fisher_smoker, laid by the stage that builds the shop's shed), each fish
# with one sea salt from the yard becomes smoked fish; (4) the rest to the yard's goods piles (the town larder). Thread picks, open to Dave:
# the trap's goods are taken at the yard and the trap made at a bench in fisher.make_s; each fish smoked in fisher.smoke_s (NPC same rules,
# Dave 23 Dec 2026); no bait. ---

# Trap spots in the fresh water River Rd leads to (places.fresh): rings round it, fisher.depth_m deep at the spot itself (items.water_depth_at,
# else the water kind's cell depth), fisher.spacing_m apart, each with a dry shore spot within fisher.shore_m where the fisher stands.
# [[water x, z, shore x, z], ...], up to fisher.traps. Kept once found; none found: looked for again the next day.
func _trap_spots(t: Dictionary) -> Array:
	if t.has("trap_spots") and (not (t["trap_spots"] as Array).is_empty() or int(t.get("trap_spots_day", -1)) >= _day(_now())):
		return t["trap_spots"]

	var fc: Dictionary = cfg.get("fisher", {})
	var kind_at: Callable = items.water_kind_at if items != null and "water_kind_at" in items else Callable()
	var out: Array = []

	if not kind_at.is_valid() or not t.get("places", {}).has("fresh"):
		return out

	var mid: Vector2 = Vector2(float(t["places"]["fresh"][0]), float(t["places"]["fresh"][1]))
	var rings: Array = fc.get("rings_m", [0.0, 30.0, 3.0])
	var depth: Array = fc.get("depth_m", [0.4, 2.5])
	var r: float = float(rings[0])

	while r <= float(rings[1]) and out.size() < int(fc.get("traps", 4)):
		var n: int = 1 if r <= 0.0 else int(fc.get("angles", 16))

		for k in n:
			var at: Vector2 = (mid + Vector2.from_angle(TAU * float(k) / float(n)) * r).snapped(Vector2(0.1, 0.1))   # spaced as stored
			var d: float = _water_m(kind_at, at, true)

			if d < float(depth[0]) or d > float(depth[1]) or out.any(func(o): return at.distance_to(Vector2(float(o[0]), float(o[1]))) < float(fc.get("spacing_m", 6.0))):
				continue

			var shore: Vector2 = _dry_beside(kind_at, at, float(fc.get("shore_m", 4.0)))

			if shore != Vector2.INF and out.size() < int(fc.get("traps", 4)):
				out.append([at.x, at.y, snappedf(shore.x, 0.1), snappedf(shore.y, 0.1)])

		r += float(rings[2])

	t["trap_spots"] = out
	t["trap_spots_day"] = _day(_now())
	return out


# Metres of water at `at`: the point's own depth when the items have water_depth_at, else the water kind's (fresh: river and lake only).
func _water_m(kind_at: Callable, at: Vector2, fresh: bool) -> float:
	var w: Dictionary = kind_at.call(at.x, at.y)

	var kind: String = str(w.get("kind", ""))
	var point: bool = "water_depth_at" in items and (items.water_depth_at as Callable).is_valid()

	if not fresh and point:
		return maxf(float(items.water_depth_at.call(_v3(at))), 0.0)   # the shore: any water at the point itself (a brook or pond too)

	if not (kind in ["river", "lake"] or (not fresh and kind.begins_with("sea"))):
		return 0.0

	if point:
		return maxf(float(items.water_depth_at.call(_v3(at))), 0.0)

	return float(w.get("depth", 0.0))


# The nearest dry point to `at` within `reach` (8 headings, 1 m steps), Vector2.INF when all is water.
func _dry_beside(kind_at: Callable, at: Vector2, reach: float) -> Vector2:
	var d: float = 1.0

	while d <= reach:
		for k in 8:
			var p: Vector2 = at + Vector2.from_angle(TAU * float(k) / 8.0) * d

			if _water_m(kind_at, p, false) <= 0.0:
				return p

		d += 1.0

	return Vector2.INF


# The fisher's shift, the first he can do, each in person: (1) a trap short: with no trap in hand he walks to the yard for its goods and makes
# it at a bench; with one he walks to the next free spot's shore and sets it; (2) a trap not looked at today: he walks to its shore and takes the
# catch; (3) with fish and salt in hand, at the town smoker he smokes them; (4) with a catch, at the yard he takes salt for the fish (when the
# town has a smoker) and puts down the rest.
func _fisher_plan(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var traps: Array = (rec.get("traps", []) as Array).filter(func(trap): return items.crew_item_pos(int(trap["id"])) != Vector3.INF)   # one a player took or broke is set again
	rec["traps"] = traps
	var spots: Array = _trap_spots(t)
	var yard_at: Vector3 = _goods_spot(t["yard"], 0) if t.has("yard") else Vector3.INF

	if traps.size() < spots.size() and int(rec.get("trap_fail_day", -1)) < _day(_now()):
		if int(rec.get("kits", 0)) <= 0 and bool(rec.get("trap_goods", false)):   # NPC same rules: the trap's goods in hand, made at a bench (a workbench recipe)
			var bench: Vector3 = _bench_seat(t, rec) if t.has("centre") else yard_at

			if _fisher_far(npc, bench):
				return {"goal": _via_road(rec, npc, bench), "mps": 1.3}

			if not rec.has("trap_until"):
				rec["trap_until"] = _now() + float(cfg.get("fisher", {}).get("make_s", 1200.0))
				_dirty = true
			elif _now() >= float(rec["trap_until"]):
				rec.erase("trap_until")
				rec.erase("trap_goods")
				rec["kits"] = int(rec.get("kits", 0)) + 1
				_dirty = true
				_log(t, "%s made a fish trap at the bench" % str(rec.get("name", "")))

			return {"face": bench, "work": true}

		if int(rec.get("kits", 0)) <= 0 and yard_at != Vector3.INF:
			if _fisher_far(npc, yard_at):
				return {"goal": _via_road(rec, npc, yard_at), "mps": 1.3}

			_fisher_make(t, rec)
			return {"face": yard_at, "work": true}

		for sp in spots:
			if int(rec.get("kits", 0)) <= 0 or traps.any(func(trap): return str(trap["spot"]) == str(sp)):
				continue

			var shore: Vector3 = _v3(Vector2(float(sp[2]), float(sp[3])))

			if _fisher_far(npc, shore):
				return {"goal": _via_road(rec, npc, shore), "mps": 1.3}

			_fisher_set(t, rec, sp)
			return {"face": _v3(Vector2(float(sp[0]), float(sp[1]))), "work": true}

	for trap in traps:
		if int(trap.get("day", -1)) >= _day(_now()):
			continue

		var sp: Array = trap["spot"]
		var shore: Vector3 = _v3(Vector2(float(sp[2]), float(sp[3])))

		if _fisher_far(npc, shore):
			return {"goal": _via_road(rec, npc, shore), "mps": 1.3}

		_fisher_check(t, rec, trap)
		return {"face": _v3(Vector2(float(sp[0]), float(sp[1]))), "work": true}

	var smoker: Vector3 = items.crew_item_pos(int(t.get("fisher_smoker", -1))) if t.has("fisher_smoker") else Vector3.INF

	if smoker != Vector3.INF and _fisher_fish(rec) > 0 and int(rec.get("salt", 0)) > 0:
		if _fisher_far(npc, smoker):
			return {"goal": _via_road(rec, npc, smoker), "mps": 1.3}

		if not rec.has("smoke_until"):   # NPC same rules: the smoker's recipe time, each fish (fisher.smoke_s)
			rec["smoke_until"] = _now() + float(cfg.get("fisher", {}).get("smoke_s", 300.0)) * float(mini(_fisher_fish(rec), int(rec.get("salt", 0))))
			_dirty = true
		elif _now() >= float(rec["smoke_until"]):
			rec.erase("smoke_until")
			_fisher_smoke(t, rec)

		return {"face": smoker, "work": true}

	if not (rec.get("catch", {}) as Dictionary).is_empty() and yard_at != Vector3.INF:
		if _fisher_far(npc, yard_at):
			return {"goal": _via_road(rec, npc, yard_at), "mps": 1.3}

		_fisher_drop(t, rec, smoker != Vector3.INF)
		return {"face": yard_at, "work": true}

	return {}


func _fisher_far(npc: Dictionary, at: Vector3) -> bool:
	return Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > float(cfg.get("fisher", {}).get("stand_m", 2.0))


# At the yard: one trap's goods (fisher.trap_kit's recipe: its twine, else twisted from plant fibre) from the yard's goods, into his hands
# (rec.trap_goods); he makes it at a bench in fisher.make_s (_fisher_plan).
# Short of the goods, he tries again the next day.
func _fisher_make(t: Dictionary, rec: Dictionary) -> void:
	var needs: Array = items.crew_recipe(str(cfg.get("fisher", {}).get("trap_kit", "fish_trap"))).get("needs", [])

	for need in needs:
		var have: int = _yard_count(t, str(need[0])) + (floori(float(_yard_count(t, "plant_fibre")) / float(_twine_fibre())) if str(need[0]) == "twine" else 0)

		if have < int(need[1]):
			rec["trap_fail_day"] = _day(_now())
			_log(t, "%s cannot make a fish trap: the yard is short of %s" % [str(rec.get("name", "")), str(need[0])])
			return

	for need in needs:
		var n: int = _yard_take(t, str(need[0]), int(need[1]))

		if str(need[0]) == "twine" and n < int(need[1]):
			_yard_take(t, "plant_fibre", (int(need[1]) - n) * _twine_fibre())   # he twists the rest from fibre

	rec["trap_goods"] = true   # in his hands: he makes the trap at a bench (_fisher_plan)
	_dirty = true


# At the shore: the trap in his hands goes in at spot `sp` (the player's placing rules). Refused (the water there is too shallow, something
# stands there): the spot is dropped from the town's list and he keeps the trap for the next one; the ground not ready: tried again later.
func _fisher_set(t: Dictionary, rec: Dictionary, sp: Array) -> void:
	var got: Dictionary = items.crew_fish_trap_set(str(cfg.get("fisher", {}).get("trap_kit", "fish_trap")), Vector3(float(sp[0]), NAN, float(sp[1])), 0, str(t["id"]))

	if not got.has("id"):
		if not str(got.get("why", "")).contains("not ready"):
			(t["trap_spots"] as Array).erase(sp)   # shortcut: a dropped spot is replaced only when the list is empty and looked for again
		else:
			rec["trap_fail_day"] = _day(_now())

		_log(t, "%s could not set a fish trap at %d, %d: %s" % [str(rec.get("name", "")), int(sp[0]), int(sp[1]), str(got.get("why", ""))])
		return

	rec["kits"] = int(rec.get("kits", 0)) - 1
	var traps: Array = rec.get("traps", [])
	traps.append({"id": int(got["id"]), "spot": sp, "day": _day(_now())})   # set today: first looked at tomorrow morning
	rec["traps"] = traps
	_dirty = true
	_log(t, "%s set a fish trap at %d, %d" % [str(rec.get("name", "")), int(sp[0]), int(sp[1])])


# The morning look at one trap: its catch goes into his basket (rec.catch: item id -> count). Shortcut: a fish's own weight is not kept in
# the basket or on the yard's piles (counts only, as all yard goods).
func _fisher_check(t: Dictionary, rec: Dictionary, trap: Dictionary) -> void:
	trap["day"] = _day(_now())
	var catch: Dictionary = rec.get("catch", {})
	var n: int = 0

	for row in items.crew_fish_trap_check(int(trap["id"])):
		catch[str(row[0])] = int(catch.get(str(row[0]), 0)) + int(row[1])
		n += int(row[1])

	rec["catch"] = catch
	_dirty = true

	if n > 0:
		_log(t, "%s took %d from a fish trap" % [str(rec.get("name", "")), n])


# The fish in his basket (the ingredient group "fish"; a crab or lobster is not smoked).
func _fisher_fish(rec: Dictionary) -> int:
	var n: int = 0

	for id in rec.get("catch", {}):
		if items.crew_in_group("fish", str(id)):
			n += int(rec["catch"][id])

	return n


# At the smoker: each fish with one sea salt he carries becomes fisher.smoke_item (recipes.json smoked_fish: 1 fish, 1 sea salt).
func _fisher_smoke(t: Dictionary, rec: Dictionary) -> void:
	var catch: Dictionary = rec["catch"]
	var made: int = 0

	for id in catch.keys():
		if not items.crew_in_group("fish", str(id)):
			continue

		var n: int = mini(int(catch[id]), int(rec.get("salt", 0)) - made)
		catch[id] = int(catch[id]) - n
		made += n

		if int(catch[id]) <= 0:
			catch.erase(id)

	rec["salt"] = int(rec.get("salt", 0)) - made

	if made > 0:
		var item: String = str(cfg.get("fisher", {}).get("smoke_item", "smoked_fish"))
		catch[item] = int(catch.get(item, 0)) + made
		_dirty = true
		_log(t, "%s smoked %d fish" % [str(rec.get("name", "")), made])


# At the yard: with a town smoker he keeps the fish and takes a sea salt for each that the yard has; the rest of the basket goes onto the
# goods piles (all of it when there is no smoker or no salt).
func _fisher_drop(t: Dictionary, rec: Dictionary, smoker: bool) -> void:
	rec.erase("smoke_until")   # a smoke left unfinished (the smoker gone) starts again from the beginning
	var salt_id: String = str(cfg.get("fisher", {}).get("salt", "sea_salt"))
	var keep_fish: bool = smoker and int(rec.get("salt", 0)) == 0 and _fisher_fish(rec) > 0 and _yard_count(t, salt_id) > 0

	if keep_fish:
		rec["salt"] = _yard_take(t, salt_id, _fisher_fish(rec))

	var catch: Dictionary = rec.get("catch", {})

	for id in catch.keys():
		if keep_fish and items.crew_in_group("fish", str(id)):
			continue

		_yard_goods(t, str(items.town_item_number(str(id))), int(catch[id]))
		catch.erase(id)

	rec["catch"] = catch
	_dirty = true


func _fresh_road(t: Dictionary) -> Dictionary:
	for r in t.get("roads", []):
		if str(r["to"]) == "fresh":
			return r

	return {}


# A few spots a tick round River Rd's end (works.sawmill rings_m [from, to, step], angles, yaws) until the blueprint takes one.
func _seek_sawmill(t: Dictionary) -> void:
	var sc: Dictionary = cfg.get("works", {}).get("sawmill", {})
	var st: Dictionary = t["sawmill"]
	var road: Dictionary = _fresh_road(t)

	if road.is_empty() or items == null:
		st["state"] = "none"
		st["retry_day"] = _day(_now()) + int(sc.get("retry_days", 3))
		_log(t, "Pax: no road to fresh water, so no sawmill")
		return

	var end: Vector2 = Vector2(float(road["points"].back()[0]), float(road["points"].back()[1]))
	var rings: Array = sc.get("rings_m", [3, 90, 3])
	var yaws: int = int(sc.get("yaws", 8))
	var tries: int = 0
	var stop_at: int = Time.get_ticks_usec() + int(float(sc.get("seek_ms", 6.0)) * 1000.0)   # Lane A #2716: a wheel look or a try is about 12 ms each

	for _n in int(sc.get("looks_a_tick", 40)):   # cheap looks: only a spot over water costs a placement try (Lane A: a try is about 10 ms)
		var ri: int = int(st.get("ring", 0))
		var r: float = float(rings[0]) + float(rings[2]) * float(ri)

		if r > float(rings[1]):
			st["state"] = "none"
			st["retry_day"] = _day(_now()) + int(sc.get("retry_days", 3))   # Pax looks again later (the ground may be ready then)
			_log(t, "Pax: no spot by %s takes the sawmill (its wheel needs running water); he looks again in %d days" % [str(road["name"]), int(sc.get("retry_days", 3))])
			return

		var n_a: int = maxi(6, ceili(TAU * r / float(sc.get("spacing_m", 3.0))))
		var ai: int = int(st.get("a", 0))
		var yi: int = int(st.get("y", 0))
		var at: Vector2 = end + Vector2.from_angle(TAU * float(ai) / float(n_a)) * r
		var wet: bool = (not water_depth.is_valid() or float(water_depth.call(_v3(at))) >= float(sc.get("wet_m", 0.3))) and not _on_clan_land(at)   # a clan's paid land: Pax looks on (G13)

		if wet:
			if tries > 0 and Time.get_ticks_usec() >= stop_at:
				return   # the rest next time: at most one costly look over the budget

			var yaw: int = floori(360.0 * float(yi) / float(yaws))
			var got: Dictionary = {}
			tries += 1   # a wheel look costs as much as a try

			if bool(st.get("turns", false)) or items.crew_wheel_ok(str(sc.get("kind", "saw_mill")), _v3(at), yaw):   # the wheel first; only a turning wheel gets the full placement
				if not bool(st.get("turns", false)) and Time.get_ticks_usec() >= stop_at:
					st["turns"] = true   # the placement next time, on this same spot and turn, without a second wheel look
					return

				st.erase("turns")
				got = items.crew_place_site(str(sc.get("bp", "saw_mill")), _v3(at), yaw, str(t["id"]))

			if got.has("id"):
				var bank: Vector2 = _bank_spot(at, end)
				st["state"] = "build"
				st["site"] = int(got["id"])
				st["site_at"] = [snappedf(at.x, 0.1), snappedf(at.y, 0.1)]
				st["at"] = [snappedf(bank.x, 0.1), snappedf(bank.y, 0.1)]   # the workers and the sawyer stand on the bank (Lane A: the site stood in 2.8 m of water)
				t["jobs"].append({"id": "%s_sawmill" % t["id"], "kind": "build", "name": "the sawmill", "site": int(got["id"]), "at": st["at"], "prio": int(sc.get("prio", 438)), "after": [], "stock": {}, "spare": {}})
				_order_ready(t["jobs"].back())
				_mark_site(t["jobs"].back())   # its kind and place: found again after a restart (_site_live)
				_log(t, "Pax: the sawmill site at the water by %s" % str(road["name"]))
				return

			yi += 1

		if not wet or yi >= yaws:
			yi = 0
			ai += 1

		if ai >= n_a:
			ai = 0
			st["ring"] = ri + 1

		st["a"] = ai
		st["y"] = yi



# The nearest dry ground round `wet` (16 ways, 1 m steps out to the road end's distance): where the builders stand, a metre in from the water's
# edge. `dry` when none is nearer (Lane A #2716: a bank found only on the line to the road end stood 37 m from the mill).
func _bank_spot(wet: Vector2, dry: Vector2) -> Vector2:
	if not water_depth.is_valid():
		return dry

	var best: Vector2 = dry
	var wet_m: float = float(cfg.get("works", {}).get("sawmill", {}).get("wet_m", 0.3))

	for i in 16:
		var way: Vector2 = Vector2.from_angle(TAU * float(i) / 16.0)
		var d: float = 1.0

		while d + 1.0 < wet.distance_to(best):
			if float(water_depth.call(_v3(wet + way * d))) < wet_m:
				best = wet + way * (d + 1.0)
				break

			d += 1.0

	return best


# One builder step: the first need the town has stock for goes into the site (works.sawmill.carry at most). Nothing to put in: the order waits
# for Tom's next buy (blocked for the day). The last need in: the sawmill stands, and the town has its first works.
func _build_step(t: Dictionary, job: Dictionary) -> bool:
	if int(job.get("blocked_day", -1)) >= _day(_now()):
		return false   # nothing to build with until Tom's next buy (the order is put down)

	var w: String = str(job.get("works", "sawmill"))   # the work the site is for: "sawmill", "wagon"
	var sc: Dictionary = cfg.get("works", {}).get(w, {})
	var site: int = _site_live(t, job, w)
	var need: Dictionary = items.crew_site_needs(site)

	var skip: bool = int(job.get("skip", -1)) == site   # left out for a good with no source (below)
	job.erase("skip")
	var going_back: bool = bool(job.get("go", {}).get("back", false))

	if going_back:
		need = {"built": true}   # it stood when they set off with the leftovers: it stays done (a left-out last site would ask again)

	if job.has("sites") and not going_back and (need.is_empty() or need.has("built") or skip):   # a building from a plan: the next site up
		job["built_n"] = int(job.get("built_n", 0)) + (1 if need.has("built") else 0)

		if not (job.get("waiting", []) as Array).is_empty():   # a site went in: those that waited for goods are tried again first
			job["sites"] = (job["waiting"] as Array) + (job["sites"] as Array)
			job["waiting"] = []

		if not (job["sites"] as Array).is_empty():
			_next_site(job, (job["sites"] as Array).pop_front())

			if t.has(w):
				t[w]["id"] = job["site"]

			_dirty = true
			return false

		if int(job["built_n"]) > 0:
			need = {"built": true}   # the last site is in: the building stands
		elif skip:
			need = {}

	if need.is_empty() and bool(sc.get("fire", false)) and t.has(w) and items.has_method("crew_fire_near"):
		var spot: Array = t[w].get("spot", [])

		if spot.size() >= 2 and items.crew_fire_near(_v3(Vector2(float(spot[0]), float(spot[1]))), 2.0) >= 0:
			need = {"built": true}   # a fire's site, once laid, is a fire, not a site (gate review #2830): it stands

	if need.is_empty() and t.has("yard"):
		for item in job.get("load", {}):   # the goods the builders carried here go back to the yard (the site is gone or left out)
			if int(job["load"][item]) > 0:
				_yard_goods(t, str(items.town_item_number(str(item))), int(job["load"][item]))

		job["load"] = {}

	if need.is_empty() and job.has("rest"):   # a reopened building's last sites: gone, or left out again
		if not (job.get("left_out", []) as Array).is_empty():
			t[w]["left_out"] = job["left_out"]

		return _finish(t, job, "%s: the left-out sites are done for now" % str(job.get("name", "the building")))

	if need.is_empty() and bool(job.get("bridge", false)):
		job["site"] = -1   # a bridge site taken down: Pax lays it again (_bridge_place)
		job.erase("site_kind")
		return false

	if need.is_empty():
		if w in ["sawmill", "farm_fence", "root_cellar"]:
			t.erase(w)   # the site was taken down: Pax looks again (the farm's fence and root cellar are laid by _farmstead_tick, T3c)
		else:
			t[w] = {"state": "site"}

		return _finish(t, job, "%s site is gone" % str(job.get("name", "the sawmill")))

	if need.has("built"):
		var over: int = 0

		for store in ["spare", "load"]:
			for item in job.get(store, {}):
				over += maxi(int(job[store][item]), 0)

		if over > 0 and t.has("yard") and t["yard"].has("half_l") and not going_back:
			var back: Vector3 = _goods_spot(t["yard"], 0)   # what is left over at the site is carried back to the yard (carry limit c, 23 Dec 2026)
			job["go"] = {"back": true, "item": "", "n": 0, "at": [back.x, back.y, back.z]}
			_dirty = true
			return false

		job.erase("go")   # at the yard with it (or nothing to carry back)
		var works: Array = t.get("works", [])

		if not works.has(w) and not bool(job.get("bridge", false)):   # a road's bridge is not a town works (one order a crossing)
			works.append(w)

		t["works"] = works

		if t.get(w) is Dictionary:
			t[w]["state"] = "built"

		if not (job.get("left_out", []) as Array).is_empty() and t.get(w) is Dictionary:
			t[w]["left_out"] = job["left_out"]   # sites still to fill when the town can get their goods (a later stage)

		for store in ["stock", "spare", "load"]:   # what is left over (a lot of 20 clay for a need of 10) goes on the yard's goods piles, for the next order
			for item in job.get(store, {}):
				if int(job[store][item]) > 0 and t.has("yard"):
					_yard_goods(t, str(items.town_item_number(str(item))), int(job[store][item]))

			job[store] = {}

		return _finish(t, job, "%s stands" % str(job.get("name", "the sawmill")))

	var bench_was: int = _bench_size(job)
	var carried: Dictionary = job.get("load", {})   # what the builders carried here from the yard or the warehouse (NPC same rules, Dave 23 Dec 2026)
	var go: Dictionary = job.get("go", {})

	if not go.is_empty():   # the builders stand at the pile or crate now (_at_work, work_spot): they take a load and walk back
		job.erase("go")
		var took: int = 0

		while took < int(go["n"]):   # a full load: several logs off the pile, as many goods as the carry allows
			var src_now: Vector3 = _fetch_spot(t, job, str(go["item"]))

			if src_now == Vector3.INF or Vector2(src_now.x - float(go["at"][0]), src_now.z - float(go["at"][2])).length() > 0.5:
				break   # this place holds no more (someone took it first): nothing from another store unwalked; the next step looks again

			var more: int = _build_take(t, job, str(go["item"]), int(go["n"]) - took)

			if more <= 0:
				break

			took += more

		if took > 0:
			carried[str(go["item"])] = int(carried.get(str(go["item"]), 0)) + took
			job["load"] = carried

		return false

	for row in need["needs"]:
		var item: String = str(row[0])
		var want: int = mini(int(row[1]), int(sc.get("carry", 20)))
		var got: int = 0

		if int(carried.get(item, 0)) > 0:
			got = mini(int(carried[item]), want)   # off the load they carried here
			carried[item] = int(carried[item]) - got
		else:
			var src: Vector3 = _fetch_spot(t, job, item)

			if src != Vector3.INF:
				job["go"] = {"item": item, "n": want, "at": [src.x, src.y, src.z]}   # in person, as a player: walk to it, carry it back
				_dirty = true
				return false

			got = _build_take(t, job, item, want)

			if job.has("go"):
				return false   # a part made here wants an input from the yard: they walk for it first (_build_make)

		if got <= 0:
			continue

		var put: int = items.crew_site_add(site, item, got)   # a hammer hit on the site: a player's hit does not wear the hammer (_gather_site), so neither does this
		_credit_value(job, item, put)   # the ledger: a builder's value is the goods he builds in
		var spare: Dictionary = job.get("spare", {})

		if got > put:
			spare[item] = int(spare.get(item, 0)) + got - put   # a log's lumber over the need waits for the next need

		job["spare"] = spare
		return false

	if _bench_size(job) != bench_was:
		return false   # parts gathered for something the workers make (_build_make): more next step

	if str(job.get("fetch", "")) != "":
		return false   # the worker is out for it (_gather_hand); the site waits for him, not for a buy

	var none: String = _no_source(t, need["needs"], job) if job.has("sites") else ""

	if none != "":   # no part blocks a building (coordinator 20 Dec 2026, Dave's make-before-buy rule): a site whose good nobody sells and the town cannot make is left out
		var out: Array = job.get("left_out", [])
		out.append([site, float(job["at"][0]), float(job["at"][1]), float(job.get("y", 0.0)), none])
		job["left_out"] = out
		job["skip"] = site
		_log(t, "%s: a site is left out for now; it needs %s, which nobody sells and the town cannot make" % [str(job.get("name", "the building")), none])
		_dirty = true
		return false

	if job.has("sites"):   # a building from a plan: this site waits; the next goes on if it is no higher than layer_m over the lowest waiting site
		var waiting: Array = job.get("waiting", [])   # (Lane A #2724: sent to the back, roofs went in before the walls under them)
		waiting.append([site, float(job["at"][0]), float(job["at"][1]), float(job.get("y", 0.0))])
		job["waiting"] = waiting
		var low: float = INF

		for r in waiting:
			low = minf(low, float(r[3]))

		var sites: Array = job["sites"]

		if not sites.is_empty() and float(sites[0][3]) <= low + float(sc.get("layer_m", 1.0)):
			_next_site(job, sites.pop_front())
			return false

		job["sites"] = waiting + sites   # every site that may go in now waits: all wait for Tom's next buy, the lowest first
		job["waiting"] = []
		_next_site(job, (job["sites"] as Array).pop_front())

	job["blocked_day"] = _day(_now())
	_log(t, "%s waits for %s" % [str(job.get("name", "the sawmill")), ", ".join((need["needs"] as Array).map(func(r): return "%d %s" % [int(r[1]), str(r[0])]))])
	return false


# Where the builders must walk for `item` (NPC same rules, Dave 23 Dec 2026: no goods out of the air): the warehouse crate that holds it, else
# the yard's goods pile of it, else (logs, lumber sawn by hand) a yard log pile. INF: no such place holds it (the job's own stock, bought and
# delivered to the site, or a good made or gathered by hand: _build_take as before).
func _fetch_spot(t: Dictionary, job: Dictionary, item: String) -> Vector3:
	if int(job.get("spare", {}).get(item, 0)) > 0 or not items.has_method("crew_item_pos"):
		return Vector3.INF   # left over at the site already

	if int(job.get("stock", {}).get(item, 0)) > 0:   # what Tom bought for the order waits at the yard's goods end (carry limit a, 23 Dec 2026)
		return _goods_spot(t["yard"], 0) if t.has("yard") and t["yard"].has("half_l") else Vector3.INF   # no yard yet (the camp): delivered to the site

	if _crate_count(t, item) > 0:
		return items.crew_item_pos(_crate_of(t, item, false))

	var y: Dictionary = t.get("yard", {})

	for kind in y.get("goods", []):
		if items.town_item_id(int(kind)) == item and int(items.crew_pile_count(int(y["piles"].get(kind, -1)), str(t["id"]))) > 0:
			return items.crew_item_pos(int(y["piles"][kind]))

	if item in ["lumber", "log"] or item.begins_with("log_"):
		for kind in y.get("pile_order", []):
			if (item in ["lumber", "log"] or items.town_item_id(int(kind)) == item) and int(items.crew_pile_count(int(y["piles"].get(kind, -1)), str(t["id"]))) > 0:
				return items.crew_item_pos(int(y["piles"][kind]))

	return Vector3.INF


# A plan building's order moves to site row r ([id, x, z, height]).
static func _next_site(job: Dictionary, r: Array) -> void:
	job["site"] = int(r[0])
	job["at"] = [float(r[1]), float(r[2])]
	job["y"] = float(r[3]) if r.size() > 3 else 0.0


# Up to `want` of `item` for the site from town stock: spare, what Tom bought, the yard's goods pile of that item (the sawyer's lumber too),
# lumber sawn by hand from one yard log (the "Planks by hand" rate works.sawmill.lumber_a_log), then a part the workers make (_build_make).
# A good the town does not buy: free_goods, the hand-gathered goods (_hand_gathered) and the farmer's own.
func _gathered(job: Dictionary, item: String) -> bool:
	return (cfg.get("free_goods", []) as Array).has(item) or _hand_gathered(job, item) \
		or (str(job.get("kind", "")) == "farm" and (cfg.get("farm", {}).get("bees", {}).get("gather", []) as Array).has(item))   # the farmer's own bark and fibre (T3d)


# A good a worker gathers by hand in the world, as a player does, onto its pile by the town fire (_gather_hand): gather_goods (sticks, straw,
# plant fibre: NPC same rules, Dave 23 Dec 2026: no goods from nothing), and for the camp (Lane A #2738) camp.gather, the loose stone.
# The farmer's own bark and fibre (farm.bees.gather) keep their path until the farming row (NPC_SAME_RULES_AUDIT.md in the project files).
func _hand_gathered(job: Dictionary, item: String) -> bool:
	if str(job.get("kind", "")) == "farm" and (cfg.get("farm", {}).get("bees", {}).get("gather", []) as Array).has(item):
		return false

	return (cfg.get("gather_goods", []) as Array).has(item) or (bool(job.get("camp", false)) and (cfg.get("camp", {}).get("gather", []) as Array).has(item))


# Whether a worker on `job` found no `item` within reach today (_gather_hand): then nobody is sent again until tomorrow.
func _none_today(job: Dictionary, item: String) -> bool:
	return int(job.get("none_days", {}).get(item, -1)) >= _day(_now())


func _build_take(t: Dictionary, job: Dictionary, item: String, want: int, depth: int = 0) -> int:
	for store in ["spare", "stock"]:
		var held: Dictionary = job.get(store, {})

		if int(held.get(item, 0)) > 0:
			var n: int = mini(int(held[item]), want)
			held[item] = int(held[item]) - n
			return n

	var in_crate: int = _crate_take(t, item, want)

	if in_crate > 0:
		return in_crate

	var y: Dictionary = t.get("yard", {})

	for kind in y.get("goods", []):
		if items.town_item_id(int(kind)) == item:
			var got: int = int(items.crew_pile_take(int(y["piles"].get(kind, -1)), str(t["id"]), want)[1])

			if got > 0:
				return got

	if _hand_gathered(job, item):
		var got_here: int = _camp_take(t, item, want)   # off the piles by the fire (Dave 21 Dec 2026: no goods out of the air; 23 Dec: same rules)

		if got_here <= 0 and str(job.get("none", "")) == item:
			job.erase("none")   # none within gather_m: the site waits (blocked for the day) as for a good nobody sells
		elif got_here <= 0 and t.has("centre") and not _none_today(job, item):
			job["fetch"] = item   # a worker on the order goes for it (_gather_hand)
			_dirty = true

		return got_here

	if _gathered(job, item):
		return want   # free_goods: none now (sand is dug at the beach, dig_pits); the farmer's own bark and fibre (later rows, NPC_SAME_RULES_AUDIT.md in the project files)

	if item.begins_with("log_"):   # one kind of log (oak for hardwood boards) off the yard's pile of that kind
		for kind in y.get("pile_order", []):
			if items.town_item_id(int(kind)) == item and int(items.crew_pile_take(int(y["piles"].get(kind, -1)), str(t["id"]), 1)[1]) > 0:
				return 1

	if item in ["lumber", "log"]:
		for kind in y.get("pile_order", []):
			if int(items.crew_pile_take(int(y["piles"].get(kind, -1)), str(t["id"]), 1)[1]) > 0:
				return int(cfg.get("works", {}).get("sawmill", {}).get("lumber_a_log", 6)) if item == "lumber" else 1   # a log of any kind off the yard's piles

		if item == "log" and bool(job.get("camp", false)) and t.has("centre"):   # the camp before the haul: a log the centre clearing felled (Lane A #2738)
			var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
			var loose: Array = items.crew_take_logs(_v3(stone), float(cfg.get("startup", {}).get("clear_m", 40.0)), 1)

			if not loose.is_empty():
				return 1

		return 0

	return _build_make(t, job, item, depth)


# A part the workers make for a site (town.json make_parts: the wagon's wheels, axles, pins and iron bands; thread pick, open to Dave: made by
# hand at the site, no workbench or forge; the iron bands from bought iron ingots until the town has its smithy) by its first recipe. Its needs
# come from town stock (_build_take) onto the job's "bench" one at a time over the steps; all there: they are used up and it gives the
# recipe's count. 0 until then.
func _build_make(t: Dictionary, job: Dictionary, item: String, depth: int) -> int:
	var own: bool = str(job.get("kind", "")) == "farm" and (cfg.get("farm", {}).get("bees", {}).get("make", []) as Array).has(item)   # the farmer's smoker and its pot (T3d)

	if depth > 3 or not ((cfg.get("make_parts", []) as Array).has(item) or own) or _smith_makes(t, item):
		return 0   # once the town has its smith, he makes the nails and hinges (Dave 20 Dec 2026): the site waits for his pile

	var r: Dictionary = _part_recipe(item)

	if r.is_empty():
		return 0

	var benches: Dictionary = job.get("bench", {})   # one bench a part: part -> {need -> count gathered}
	var bench: Dictionary = benches.get(item, {})
	benches[item] = bench
	job["bench"] = benches

	for need in r["needs"]:
		var nid: String = str(need[0])

		if int(bench.get(nid, 0)) < int(need[1]):
			var lack: int = int(need[1]) - int(bench.get(nid, 0))

			if str(job.get("kind", "")) == "build":   # an input carried in person (carry limit b, 23 Dec 2026): off the load, else a walk for it
				var carried: Dictionary = job.get("load", {})
				var off: int = mini(int(carried.get(nid, 0)), lack)

				if off > 0:
					carried[nid] = int(carried[nid]) - off
					bench[nid] = int(bench.get(nid, 0)) + off
					lack -= off

				if lack > 0 and not job.has("go"):
					var src: Vector3 = _fetch_spot(t, job, nid)

					if src != Vector3.INF:
						job["go"] = {"item": nid, "n": mini(lack, int(cfg.get("works", {}).get(str(job.get("works", "sawmill")), {}).get("carry", 20))), "at": [src.x, src.y, src.z]}
						_dirty = true
						return 0

			if lack > 0 and not job.has("go"):
				bench[nid] = int(bench.get(nid, 0)) + _build_take(t, job, nid, lack, depth + 1)

			if int(bench[nid]) < int(need[1]):
				return 0

	for need in r["needs"]:
		bench[str(need[0])] = int(bench[str(need[0])]) - int(need[1])   # what is over (20 pins from a board) waits there for the next one

	return int(r["gives"])


# The recipe the workers make a part by: town.json part_recipes (a part the game makes only at a station, as bronze at a smelter), else the
# item's first recipe.
func _part_recipe(item: String) -> Dictionary:
	var own: Dictionary = cfg.get("part_recipes", {}).get(item, {})

	if not own.is_empty():
		return {"needs": own.get("needs", []), "gives": int(own.get("gives", 1))}

	return items.crew_recipe(item)


# Everything gathered on the job's benches (`item`: of that item only).
static func _bench_size(job: Dictionary, item: String = "") -> int:
	var n: int = 0
	var benches: Dictionary = job.get("bench", {})

	for part in benches:
		for nid in benches[part]:
			if item == "" or str(nid) == item:
				n += int(benches[part][nid])

	return n


# What `count` of `item` comes down to for buying: a part the workers make (make_parts) is its recipe's needs, the rest is itself. Into `out`.
func _raw_needs(item: String, count: int, out: Dictionary, depth: int = 0, t: Dictionary = {}) -> void:
	var r: Dictionary = _part_recipe(item) if depth <= 3 and (cfg.get("make_parts", []) as Array).has(item) and not _smith_makes(t, item) else {}

	if r.is_empty():
		out[item] = int(out.get(item, 0)) + count
		return

	var times: int = ceili(float(count) / float(maxi(int(r["gives"]), 1)))

	for need in r["needs"]:
		_raw_needs(str(need[0]), int(need[1]) * times, out, depth + 1, t)


# The first good in rows (or a good it is made from) that the town cannot get: not lumber or logs, not free, not on the yard's goods piles,
# not made by the workers, and on no trader's shelf list. "" when the town can get them all (sold out for now still counts as a source).
func _no_source(t: Dictionary, rows: Array, job: Dictionary = {}) -> String:
	for row in rows:
		var raw: Dictionary = {}
		_raw_needs(str(row[0]), int(row[1]), raw, 0, t)

		for item in raw:
			if item in ["lumber", "log"] or str(item).begins_with("log_") or _gathered(job, item) or _yard_has(t, item) or _town_makes(t, item):
				continue

			if trade == null or not trade.town_item_stocked(item):
				return item

	return ""


# Tom buys what the town's sites still need and cannot make (not lumber, not what the yard has), order by order in prio order (the order
# the workers build in), the cheapest lot first, from the funds above the reserve (after the wages and the tools). Nobody sells it: the town log says so.
func _buy_for_builds(t: Dictionary, reserve: int) -> void:
	if trade == null or items == null:
		return

	var orders: Array = (t.get("jobs", []) as Array).filter(func(j): return str(j.get("kind", "")) in ["build", "smith", "bake"] and str(j.get("state", "")) != "done")
	orders.sort_custom(func(x, y): return int(x.get("prio", 9)) < int(y.get("prio", 9)))   # low prio first, the order the workers build in (build-order review: not the list order)
	var short: Array = []   # [item, units, order id]: what no trader offers (the job board posts them)

	for job in orders:
		var need: Dictionary = items.crew_site_needs(int(job["site"])) if str(job["kind"]) == "build" else {"needs": job.get("needs", [])}   # the smith: the ingots for the tools he must make

		if job.has("sites"):   # a building from a plan: the next look_ahead sites' needs too, so one buy covers a day's work
			var rows: Array = (need.get("needs", []) as Array).duplicate()

			for r in (job["sites"] as Array).slice(0, int(cfg.get("works", {}).get(str(job.get("works", "")), {}).get("look_ahead", 20))):
				rows.append_array(items.crew_site_needs(int(r[0])).get("needs", []))

			need = {"needs": rows}
		var raw: Dictionary = {}

		for row in need.get("needs", []):
			_raw_needs(str(row[0]), int(row[1]), raw, 0, t)

		if str(job["kind"]) == "smith" and not _smelt_cfg(t, "copper_ingot").is_empty():   # the ore for all the parts the sites wait for, not only the next one
			var ingots: Dictionary = _smith_ingot_demand(t)

			for ingot in ingots:
				raw[ingot] = maxi(int(raw.get(ingot, 0)), int(ingots[ingot]))

		for item in raw:
			var stock: Dictionary = job.get("stock", {})
			var left: int = int(raw[item]) - int(stock.get(item, 0)) - int(job.get("spare", {}).get(item, 0)) - int(job.get("load", {}).get(item, 0)) - _bench_size(job, item)   # load: carried, not yet put in

			if item in ["lumber", "log"] or item.begins_with("log_") or _gathered(job, item) or left <= 0 or (str(job["kind"]) == "build" and _yard_has(t, item)):
				continue   # the smith's ingots and fuel: bought even when the yard has a pile of that kind (it may be empty: ore ran short)

			if _town_makes(t, item):   # made in town (Dave 20 Dec 2026): Tom buys only about buy_share of it, from outside sellers only (the traders; never the town's own stock)
				left = mini(left, ceili(float(raw[item]) * float(cfg.get("buy_share", 0.2))) - int(stock.get(item, 0)))

				if left <= 0:
					continue

			var buy: String = item   # the smith's ingot with a smelter: Tom buys its ore if a trader offers it (coordinator 20 Dec 2026), the ingot only if not
			var sm: Dictionary = _smelt_cfg(t, item) if str(job["kind"]) == "smith" else {}
			var ore: String = str(sm.get("ore", ""))

			if ore != "" and not (cfg.get("free_goods", []) as Array).has(ore) and not trade.town_item_offers(ore).is_empty():
				buy = ore
				left = left * maxi(int(sm.get("per", 1)), 1) - int(stock.get(ore, 0))

			var bought: int = 0
			var store: Dictionary = t.get("store", {})   # Tom's goods bought in a bigger lot than an order needed: the next order takes them first
			var from_store: int = mini(int(store.get(buy, 0)), maxi(left, 0))

			if from_store > 0:
				store[buy] = int(store[buy]) - from_store
				stock[buy] = int(stock.get(buy, 0)) + from_store
				left -= from_store

			for _n in 50:
				if left <= 0:
					break

				var took: bool = false

				for offer in _outside_first(trade.town_item_offers(buy)):
					if int(offer[2]) > int(t["funds_copper"]) - reserve or not bool(trade.town_buy(str(offer[0]), buy, int(offer[2]), int(offer[3]))):
						continue

					t["funds_copper"] = int(t["funds_copper"]) - int(offer[2])
					_book(t, "buy", buy, int(offer[3]), str(offer[0]), -int(offer[2]))
					stock[buy] = int(stock.get(buy, 0)) + int(offer[3])
					left -= int(offer[3])
					bought += int(offer[3])
					took = true
					break

				if not took:
					break

			if left < 0:   # the last lot held more than this order needs (Lane A #2726: the smelter kept all 40 clay, the kiln waited a day)
				stock[buy] = int(stock[buy]) + left
				store[buy] = int(store.get(buy, 0)) - left
				left = 0

			t["store"] = store
			job["stock"] = stock

			if bought > 0:
				_log(t, "Tom bought %d %s for %s; funds %d copper" % [bought, buy, str(job.get("name", "a site")), int(t["funds_copper"])])
				job.erase("blocked_day")

			if left > 0:
				_log(t, "Tom: %d %s still to buy for %s (none for sale, or no money above the wages kept back)" % [left, buy, str(job.get("name", "a site"))])

				if trade.town_item_offers(buy).is_empty():
					short.append([buy, left, str(job.get("id", ""))])

		_dirty = true

	board.post(t, short)   # the job board: a delivery job for each good no trader sells


# Tom buys the wagon's horse (Dave 20 Dec 2026, his card pick "Tom buys one"): from a trader who has one on the shelf (works.wagon.horse: the
# beast master's Horse), after the wages, tools and site buys, from the funds above the reserve. It comes to the wagon (crew_horse).
func _buy_horse(t: Dictionary, reserve: int) -> void:
	var wc: Dictionary = cfg.get("works", {}).get("wagon", {})

	if trade == null or not (t.get("works", []) as Array).has("wagon") or int(t.get("horses", 0)) >= int(wc.get("horses", 1)):
		return

	for offer in _outside_first(trade.town_item_offers(str(wc.get("horse", "beast_horse")))):
		if int(offer[2]) > int(t["funds_copper"]) - reserve or not bool(trade.town_buy(str(offer[0]), str(offer[1]), int(offer[2]), int(offer[3]))):
			continue

		t["funds_copper"] = int(t["funds_copper"]) - int(offer[2])
		_book(t, "buy", str(offer[1]), int(offer[3]), str(offer[0]), -int(offer[2]))
		t["horses"] = int(t.get("horses", 0)) + 1
		_dirty = true
		_log(t, "Tom bought a horse from %s for %d copper; funds %d copper" % [str(offer[0]).capitalize(), int(offer[2]), int(t["funds_copper"])])
		return

	_log(t, "Tom: no horse for sale, or no money for one above the wages kept back")


# Pax lays a town work's blueprint site in the yard (works.<w>.yard_spots_m: across the yard from its middle, or [across, along]; one try a
# tick): the wagon between the log piles and the goods piles, the smithy beside them. None takes it: again after retry_days.
func _place_in_yard(t: Dictionary, w: String) -> void:
	var wc: Dictionary = cfg.get("works", {}).get(w, {})
	var y: Dictionary = t["yard"]
	var dir: Vector2 = Vector2.from_angle(float(y["dir"]))
	var k: int = int(t[w].get("try", 0))
	var offs: Array = wc.get("yard_spots_m", [0.0, 6.0, -6.0])
	var what: String = str(wc.get("name", "the " + w))

	if k >= offs.size():
		t[w] = {"state": "site", "retry_day": _day(_now()) + int(wc.get("retry_days", 1))}
		_log(t, "Pax: no spot in the yard takes %s; he tries again later" % what)
		return

	var off: Array = offs[k] if offs[k] is Array else [offs[k], 0.0]
	var at: Vector2 = Vector2(float(y["x"]), float(y["z"])) + dir.orthogonal() * float(off[0]) + dir * float(off[1])
	var got: Dictionary = items.crew_place_site(str(wc.get("bp", "")), _v3(at), int(round(rad_to_deg(atan2(dir.x, dir.y)))), str(t["id"]))

	if not got.has("id"):
		t[w]["try"] = k + 1
		return

	var stand: Vector2 = at + dir.orthogonal() * float(wc.get("stand_m", 2.5))
	t[w] = {"state": "build", "id": int(got["id"]), "home": [snappedf(at.x, 0.1), snappedf(at.y, 0.1)], "at": [snappedf(stand.x, 0.1), snappedf(stand.y, 0.1)]}
	t["jobs"].append({"id": "%s_%s_build" % [t["id"], w], "kind": "build", "works": w, "name": what, "site": int(got["id"]), "at": t[w]["at"],
		"prio": int(wc.get("prio", 460)), "after": [], "stock": {}, "spare": {}})
	_order_ready(t["jobs"].back())
	_mark_site(t["jobs"].back())   # its kind and place: found again after a restart (_site_live)
	_log(t, "Pax: %s to be built in the yard" % what)


# A plan building's left-out sites (a good nobody sold and the town could not make, _build_step) go back to the builders once one of them has a
# source now (the Improved smithy's iron hinges, the Improved smelter's glass): one build order for all of them; a site still without a
# source is left out again.
func _reopen_left_out(t: Dictionary) -> void:
	for w in t.get("works", []):
		var rows: Array = t.get(w, {}).get("left_out", []) if t.get(w) is Dictionary else []

		if rows.is_empty() or not rows.any(func(r): return _no_source(t, items.crew_site_needs(int(r[0])).get("needs", [[str(r[4]), 1]])) == ""):   # the site's needs now: a cost changed since (horn panes to glass, Dave 20 Dec 2026) counts
			continue

		var n: int = int(t[w].get("reopened", 0)) + 1
		t[w]["reopened"] = n
		t[w].erase("left_out")
		var first: Array = rows.pop_front()
		t["jobs"].append({"id": "%s_%s_rest%d" % [t["id"], w, n], "kind": "build", "works": w, "rest": true, "name": str(cfg.get("works", {}).get(w, {}).get("name", "the " + w)),
			"site": int(first[0]), "at": [float(first[1]), float(first[2])], "y": float(first[3]), "sites": rows.map(func(r): return [int(r[0]), float(r[1]), float(r[2]), float(r[3])]),
			"built_n": 0, "prio": int(cfg.get("works", {}).get(w, {}).get("prio", 430)), "after": [], "stock": {}, "spare": {}})
		_order_ready(t["jobs"].back())
		_dirty = true
		_log(t, "Pax: the %d sites of %s left out for want of goods go back to the builders" % [rows.size() + 1, str(t["jobs"].back()["name"])])


# A station by a plan building (works[w]: bp_n, near, spots [[dx, dy, dz], ...] in that building's plan, as its pieces): one spot a tick,
# as a plan piece on its floor. Then one build order, its workers at the near building's work spot.
func _place_beside(t: Dictionary, w: String) -> void:
	var wc: Dictionary = cfg.get("works", {}).get(w, {})
	var near: Dictionary = t.get(str(wc.get("near", "")), {})
	var k: int = int(t[w].get("try", 0))
	var spots: Array = wc.get("spots", [])
	var what: String = str(wc.get("name", "the " + w))

	if not near.has("anchor") and near.has("home") and near.has("yaw"):   # a town saved before the anchor was kept: the plan's first piece stands on its levelled lot
		var home: Vector3 = _v3(Vector2(float(near["home"][0]), float(near["home"][1])))
		near["anchor"] = [home.x, home.y, home.z]

	if k >= spots.size() or not near.has("anchor"):
		t[w] = {"state": "site", "retry_day": _day(_now()) + int(wc.get("retry_days", 1))}
		_log(t, "Pax: no spot takes %s; he tries again later" % what)
		return

	var base: Vector3 = Vector3(float(near["anchor"][0]), float(near["anchor"][1]), float(near["anchor"][2]))
	var off: Array = spots[k]
	var at: Vector3 = base + Vector3(float(off[0]), float(off[1]), float(off[2])).rotated(Vector3.UP, deg_to_rad(float(near["yaw"])))

	if bool(wc.get("on_ground", false)):
		at.y = NAN   # beside the building, off its floor: on the ground there (crew_place_piece)

	var on: Array = t.get(str(wc.get("on", "")), {}).get("spot", [])

	if on.size() >= 2:
		at = Vector3(float(on[0]), NAN, float(on[1]))   # on another station's spot (the butcher's pot over his fire): the server snaps it there
	var got: Dictionary = items.crew_place_piece(int(wc.get("bp_n", 0)), at, (int(near["yaw"]) + (int(off[3]) if off.size() > 3 else 0)) % 360, 0, str(t["id"]))

	if not got.has("id"):
		t[w]["try"] = k + 1
		_log(t, "Pax: %s does not go there (%s)" % [what, str(got.get("why", ""))])
		return

	t[w] = {"state": "build", "id": int(got["id"]), "at": near.get("at", [at.x, at.z]), "spot": [at.x, at.z]}   # spot: where the station itself stands
	t["jobs"].append({"id": "%s_%s_build" % [t["id"], w], "kind": "build", "works": w, "name": what, "site": int(got["id"]), "at": t[w]["at"],
		"prio": int(wc.get("prio", 475)), "after": [], "stock": {}, "spare": {}})
	_order_ready(t["jobs"].back())
	_mark_site(t["jobs"].back())   # its kind and place: found again after a restart (_site_live)
	_log(t, "Pax: %s to be built by %s" % [what, str(cfg.get("works", {}).get(str(wc.get("near", "")), {}).get("name", "the smithy"))])


# A town building from its plan (works[w].plan, a saved building plan's file: {"name", "pieces": [{bp, dx, dy, dz, yaw, lift}]}). State "site":
# Pax tries a spot (_plan_spot) by its first piece (the anchor, on the ground); taken, the rest follow at the anchor site's height ("placing"), about
# place_ms of pieces a tick, in the plan's order (the server snaps each to those down). Then one build order takes the sites from the ground up.
func _place_plan(t: Dictionary, w: String) -> bool:   # true when it laid or tried a piece this tick
	var wc: Dictionary = cfg.get("works", {}).get(w, {})
	var pieces: Array = _plan_pieces(str(wc.get("plan", "")))
	var what: String = str(wc.get("name", "the " + w))
	var b: Dictionary = t[w]

	if pieces.is_empty():
		t[w] = {"state": "site", "retry_day": _day(_now()) + 1000}
		_log(t, "Pax: no plan for %s" % what)
		_dirty = true
		return false

	if str(b["state"]) == "site":
		var key: String = "%s_%s_%d_%d" % [t["id"], w, int(b.get("try", 0)), (t.get("lots", []) as Array).size()]   # a new street adds lots: the spot list changed

		if not _spots.has(key):
			_spots[key] = _plan_spot(t, w, int(b.get("try", 0)))   # Lane A #2733: the search took 18.5 ms a tick while the lot was levelled

		var spot: Dictionary = _spots[key]

		if spot.is_empty():
			t[w] = {"state": "site", "retry_day": _day(_now()) + int(wc.get("retry_days", 1))}
			growth.free_lot(t, w)   # the street lot of a dropped spot is free again

			for k in _spots.keys().filter(func(k): return str(k).begins_with("%s_%s_" % [t["id"], w])):
				_spots.erase(k)   # a fresh look at the next try (gate review #2807)

			_log(t, "Pax: no spot takes %s; he tries again later" % what)
			_dirty = true
			return false

		if bool(spot.get("taken", false)):
			b["try"] = int(b.get("try", 0)) + 1
			_log(t, "Pax: %s; %s goes to the next spot" % [str(spot.get("why", "another building's lot is there")), what])
			_dirty = true
			return false

		var lot: Dictionary = {}   # the lot is cleared of trees and levelled first (Lane A inn check: on a 5.5 to 7.5 m slope the walls gapped)

		for j in t["jobs"]:
			if str(j["id"]) == "%s_%s_lot%d" % [t["id"], w, int(b.get("try", 0))]:
				lot = j

		if lot.is_empty():
			if w.begins_with("house_"):
				growth.take_lot(t, spot["rect"], w)   # a street lot is this house's now (false for a roadside spot)

			_level_lot(t, w, int(b.get("try", 0)), spot["rect"], what)
			return false

		if str(lot.get("state", "")) != "done":
			return false   # the workers clear and level it

		var yaw: int = int(spot["yaw"])
		var anchor: Vector2 = spot["anchor"]
		var first: Dictionary = pieces[0]
		var got: Dictionary = items.crew_place_piece(int(first["bp"]), Vector3(anchor.x, NAN, anchor.y), (int(round(float(first["yaw"]))) + yaw) % 360, int(first.get("lift", 0)), str(t["id"]))

		if not got.has("id"):
			b["try"] = int(b.get("try", 0)) + 1
			growth.free_lot(t, w)   # the street lot of this spot is free again (bug hunt #2807)
			_log(t, "Pax: %s does not go there (%s)" % [what, str(got.get("why", ""))])
			_dirty = true
			return true

		t[w] = {"state": "placing", "anchor": [anchor.x, float(got["y"]), anchor.y], "yaw": yaw, "i": 1, "sites": [[int(got["id"]), anchor.x, anchor.y, float(got["y"]), 0]], "refused": 0}
		_log(t, "Pax lays out %s (%d pieces)" % [what, pieces.size()])
		_dirty = true
		return true

	var base: Vector3 = Vector3(float(b["anchor"][0]), float(b["anchor"][1]), float(b["anchor"][2]))
	var turn: float = deg_to_rad(float(b["yaw"]))
	var start: int = Time.get_ticks_usec()
	items.crew_batch(true, base, float(wc.get("rows_reach_m", 60.0)))   # the rows near the building, kept between ticks (read again now and then)
	var rows_us: int = Time.get_ticks_usec() - start
	var until: int = Time.get_ticks_usec() + int(float(wc.get("place_ms", 4.0)) * 1000.0)   # after the row read (Lane A #2724: a read over 4 ms laid nothing)
	var laid: int = 0
	var worst: Array = [0, 0]   # the slowest piece this tick: [usec, blueprint]

	while int(b["i"]) < pieces.size() and (laid == 0 or Time.get_ticks_usec() < until):   # at least one piece a tick
		var piece: Dictionary = pieces[int(b["i"])]
		var at: Vector3 = base + Vector3(float(piece["dx"]), float(piece["dy"]), float(piece["dz"])).rotated(Vector3.UP, turn)
		var piece_t: int = Time.get_ticks_usec()
		var got: Dictionary = items.crew_place_piece(int(piece["bp"]), at, int(round(fposmod(float(piece["yaw"]) + float(b["yaw"]), 360.0))) % 360, int(piece.get("lift", 0)), str(t["id"]))

		if Time.get_ticks_usec() - piece_t > int(worst[0]):
			worst = [Time.get_ticks_usec() - piece_t, int(piece["bp"])]

		if got.has("id"):
			b["sites"].append([int(got["id"]), at.x, at.z, float(got["y"]), int(b["i"])])
		else:
			b["refused"] = int(b["refused"]) + 1
			b["why"] = str(got.get("why", ""))

		b["i"] = int(b["i"]) + 1
		laid += 1

	items.crew_batch(false)
	_dirty = true
	var took_ms: float = float(Time.get_ticks_usec() - start) / 1000.0

	if took_ms >= float(cfg.get("slow_log_ms", 40.0)):   # where a slow placing tick went (Lane A, PR #2758: "place plan inn" up to 120 ms)
		items._log_off_main("town place slow: %s %.0f ms: rows read %.1f ms, %d pieces, slowest %.1f ms (blueprint %d)" % [w, took_ms, float(rows_us) / 1000.0, laid,
				float(worst[0]) / 1000.0, int(worst[1])])

	if int(b["i"]) < pieces.size():
		return true

	var sites: Array = b["sites"]
	sites.sort_custom(func(p, q): return snappedf(float(p[3]), 0.1) < snappedf(float(q[3]), 0.1) or (snappedf(float(p[3]), 0.1) == snappedf(float(q[3]), 0.1) and int(p[4]) < int(q[4])))   # from the ground up; at one height, in the plan's order
	var keep: Dictionary = {}   # the plan pieces the town uses later, by blueprint (the warehouse's crates and desk; Lane A #2735: the sites list lost them)

	for bp in wc.get("keep_bps", []):
		keep[str(int(bp))] = sites.filter(func(r): return int(pieces[int(r[4])]["bp"]) == int(bp)).map(func(r): return int(r[0]))

	var first_site: Array = sites.pop_front()
	var work: Vector3 = base + Vector3(float(wc.get("work_at", [0.0, 0.0])[0]), 0.0, float(wc.get("work_at", [0.0, 0.0])[1])).rotated(Vector3.UP, turn)   # where its worker stands (the smith at the forge)
	t[w] = {"state": "build", "id": int(first_site[0]), "home": [snappedf(base.x, 0.1), snappedf(base.z, 0.1)], "at": [snappedf(work.x, 0.1), snappedf(work.z, 0.1)], "yaw": b["yaw"], "anchor": b["anchor"], "keep": keep}   # anchor: stations by it (_place_beside)
	t["jobs"].append({"id": "%s_%s_build" % [t["id"], w], "kind": "build", "works": w, "name": what, "site": int(first_site[0]), "at": [snappedf(float(first_site[1]), 0.1), snappedf(float(first_site[2]), 0.1)],
		"sites": sites.map(func(r): return [int(r[0]), snappedf(float(r[1]), 0.1), snappedf(float(r[2]), 0.1), snappedf(float(r[3]), 0.1)]), "y": snappedf(float(first_site[3]), 0.1), "built_n": 0,
		"prio": int(wc.get("prio", 430)), "after": [], "stock": {}, "spare": {}})
	_order_ready(t["jobs"].back())
	_log(t, "Pax: %s laid out, %d sites%s; the workers build it from the ground up" % [what, sites.size() + 1, " (%d pieces refused: %s)" % [int(b["refused"]), str(b.get("why", ""))] if int(b["refused"]) > 0 else ""])
	return true


# NPC families F2c (town_family.gd child_beds_step): Pax lays extra plan pieces (the family plan's child beds) in built house w's own frame,
# and the workers build them as an order of works key `key` (t[key]: build, then built). False when no piece goes there.
func lay_extra(t: Dictionary, key: String, w: String, pieces: Array, what: String) -> bool:
	var b: Dictionary = t.get(w, {})

	if items == null or pieces.is_empty() or not b.has("anchor"):
		return false

	var base: Vector3 = Vector3(float(b["anchor"][0]), float(b["anchor"][1]), float(b["anchor"][2]))
	var turn: float = deg_to_rad(float(b.get("yaw", 0.0)))
	var sites: Array = []

	for piece in pieces:
		var at: Vector3 = base + Vector3(float(piece["dx"]), float(piece["dy"]), float(piece["dz"])).rotated(Vector3.UP, turn)
		var got: Dictionary = items.crew_place_piece(int(piece["bp"]), at, int(round(fposmod(float(piece["yaw"]) + float(b.get("yaw", 0.0)), 360.0))) % 360, int(piece.get("lift", 0)), str(t["id"]))

		if got.has("id"):
			sites.append([int(got["id"]), snappedf(at.x, 0.1), snappedf(at.z, 0.1), snappedf(float(got["y"]), 0.1)])

	if sites.is_empty():
		_log(t, "Pax: %s do not go in" % what)
		return false

	var first: Array = sites.pop_front()
	t[key] = {"state": "build", "id": int(first[0])}
	t["jobs"].append({"id": "%s_%s_build" % [t["id"], key], "kind": "build", "works": key, "name": what, "site": int(first[0]), "at": [first[1], first[2]], "sites": sites,
		"y": first[3], "built_n": 0, "prio": int(cfg.get("houses", {}).get("works", {}).get("prio", 470)) + 1, "after": [], "stock": {}, "spare": {}})
	_order_ready(t["jobs"].back())
	_log(t, "Pax lays out %s; the workers build them" % what)
	_dirty = true
	return true


# Spot k for building w: {"anchor": Vector2 (the plan's first piece), "yaw": degrees}, the front (the plan's +z) toward the founding stone. The
# town hall: Pax's hall site, then spots_m further back. The pavilion: its middle on the founding stone. Others: round the centre at spots_deg from the hall's side, dist_m out, none within
# road_clear_m of a road or path piece. {} when no spot k is left.
func _plan_spot(t: Dictionary, w: String, k: int) -> Dictionary:
	var wc: Dictionary = cfg.get("works", {}).get(w, {})
	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var mdir: Vector2 = Vector2.from_angle(float(t["centre"]["dir"]))
	var mids: Array = []
	var yaws: Array = []   # the warehouse: its own turn a spot

	if w == "warehouse":
		_warehouse_spots(t, wc, stone, mids, yaws)
	elif w.begins_with("house_"):
		growth.house_spots(t, mids, yaws)   # the side streets' house lots first (town_growth.gd), then the roadside spots
		_house_spots(t, cfg.get("houses", {}), stone, mids, yaws)
	elif w == "pavilion":
		mids.append(stone)   # right over the founding stone
	elif w == "job_board":
		for deg in wc.get("spots_deg", [45.0, -45.0]):
			var by_stone: Vector2 = stone + mdir.rotated(deg_to_rad(float(deg))) * float(wc.get("dist_m", 11.0))   # beside the founding stone, clear of the pavilion

			if not _near_road(t, by_stone, float(wc.get("road_clear_m", 4.0))):
				mids.append(by_stone)
	elif w == "town_hall":
		var hall: Vector2 = Vector2(float(t["centre"]["hall_site"][0]), float(t["centre"]["hall_site"][1]))

		for back in wc.get("spots_m", [0.0, 6.0, 12.0]):
			mids.append(hall + mdir * float(back))
	elif wc.has("near_farm"):
		_farm_house_spots(t, wc, mids, yaws)   # the farmhouse beside the town's field (T3c)
	else:
		_near_spots(t, wc, mids, yaws)   # a trade beside the warehouse (Dave 22 Dec 2026): first

		for deg in wc.get("spots_deg", [90.0, -90.0]):
			var round_at: Vector2 = stone + mdir.rotated(deg_to_rad(float(deg))) * (float(t["centre"]["half_m"]) + float(wc.get("dist_m", 16.0)))

			if not _near_road(t, round_at, float(wc.get("road_clear_m", 14.0))):
				mids.append(round_at)

	if k >= mids.size():
		return {}

	var mid: Vector2 = mids[k]
	var face: Vector2 = (stone - mid).normalized() if mid.distance_to(stone) > 1.0 else -mdir   # the pavilion: its front away from the hall
	var yaw: int = int(yaws[k]) if k < yaws.size() else posmod(int(round(rad_to_deg(atan2(face.x, face.y)) / 90.0)) * 90, 360)   # on the square's lines (a quarter turn)
	var pieces: Array = _plan_pieces(str(wc.get("plan", "")))
	var lo: Vector2 = Vector2(INF, INF)
	var hi: Vector2 = Vector2(-INF, -INF)

	for p in pieces:
		lo = Vector2(minf(lo.x, float(p["dx"])), minf(lo.y, float(p["dz"])))
		hi = Vector2(maxf(hi.x, float(p["dx"])), maxf(hi.y, float(p["dz"])))

	var mid_at: Array = wc.get("middle", [(lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5])   # the plan's own middle (the pavilion's hexagon), else its box's
	var middle: Vector3 = Vector3(float(mid_at[0]), 0.0, float(mid_at[1])).rotated(Vector3.UP, deg_to_rad(float(yaw)))
	var anchor: Vector2 = mid - Vector2(middle.x, middle.z)
	var box: Vector3 = Vector3((lo.x + hi.x) * 0.5, 0.0, (lo.y + hi.y) * 0.5).rotated(Vector3.UP, deg_to_rad(float(yaw)))
	var margin: float = float(cfg.get("lot_margin_m", 2.0))
	var across: Vector3 = Vector3.RIGHT.rotated(Vector3.UP, deg_to_rad(float(yaw)))   # the plan's x
	var rect: Dictionary = {"x": anchor.x + box.x, "z": anchor.y + box.z, "dir": Vector2(across.x, across.z).angle(),
		"half_l": (hi.x - lo.x) * 0.5 + margin, "half_w": (hi.y - lo.y) * 0.5 + margin}

	if (w == "warehouse" or w.begins_with("house_") or wc.has("edge_clear_m")) and _lot_on_road(t, rect, float(wc.get("edge_clear_m", 3.0))):   # a house or a trade shop: none over another road
		return {"anchor": anchor, "yaw": yaw, "rect": rect, "taken": true, "why": "its lot reaches the road"}   # a corner of the lot (on a quarter turn) reaches over the road

	if wc.has("near_farm"):
		var why: String = _wet_or_built(t, rect)   # beside the field, out of town: the field's own tests (gate review #2841)

		if why != "":
			return {"anchor": anchor, "yaw": yaw, "rect": rect, "taken": true, "why": "its lot is in water" if why == "water" else "a player's building is near"}

	if not bool(wc.get("lot_free", false)) and _lot_taken(t, w, rect):
		return {"anchor": anchor, "yaw": yaw, "rect": rect, "taken": true}   # another building's lot is there (Lane A #2724: two lots levelled 0.55 m apart overlapped)

	return {"anchor": anchor, "yaw": yaw, "rect": rect}


# A trade shop by the warehouse (Dave 22 Dec 2026: "the trades shops like the smithy should be close to the warehouse so they don't have to go
# far to buy supplies from the town"; Town_Trades_Design.md section 5, the trade quarter; works near_lot): beside the warehouse's own main road,
# both sides, the lot edge near_edge_m from the road's centre line and its front to the road, the nearest the warehouse's front door first;
# those within near_max_m of the door, then the next ones along the road. Shortcut: the 60 m is a straight line, not along the road and path.
# None while that lot is not laid.
func _near_spots(t: Dictionary, wc: Dictionary, mids: Array, yaws: Array) -> void:
	var near: String = str(wc.get("near_lot", ""))
	var rect: Dictionary = _lot_rect(t, near)

	if rect.is_empty() or not t.has(near) or not t[near].has("yaw"):
		return

	var c: Vector2 = Vector2(float(rect["x"]), float(rect["z"]))
	var front: Vector3 = Vector3.BACK.rotated(Vector3.UP, deg_to_rad(float(t[near]["yaw"])))   # the plan's +z: its front
	var door: Vector2 = c + Vector2(front.x, front.z) * float(rect["half_w"])
	var road: Dictionary = {}
	var best: float = INF

	for r in t.get("roads", []):
		for pt in r.get("points", []):
			var d: float = c.distance_to(Vector2(float(pt[0]), float(pt[1])))

			if d < best:
				best = d
				road = r

	var lo: Vector2 = Vector2(INF, INF)
	var hi: Vector2 = Vector2(-INF, -INF)

	for pc in _plan_pieces(str(wc.get("plan", ""))):
		lo = Vector2(minf(lo.x, float(pc["dx"])), minf(lo.y, float(pc["dz"])))
		hi = Vector2(maxf(hi.x, float(pc["dx"])), maxf(hi.y, float(pc["dz"])))

	var margin: float = float(cfg.get("lot_margin_m", 2.0))
	var half_x: float = (hi.x - lo.x) * 0.5 + margin   # the lot along the road (the plan's x)
	var half_z: float = (hi.y - lo.y) * 0.5 + margin   # the lot's depth (the plan's z: its front to the road)
	var pts: Array = road.get("points", [])
	var found: Array = []

	for k in range(1, pts.size()):
		var a: Vector2 = Vector2(float(pts[k - 1][0]), float(pts[k - 1][1]))
		var b: Vector2 = Vector2(float(pts[k][0]), float(pts[k][1]))
		var along: Vector2 = (b - a).normalized()

		for q in 4:   # four spots a road piece, each side
			var on: Vector2 = a.lerp(b, (float(q) + 0.5) / 4.0)

			for side in [1.0, -1.0]:
				var face: Vector2 = -along.orthogonal() * side   # from the lot to the road
				var yaw: int = posmod(int(round(rad_to_deg(atan2(face.x, face.y)) / 90.0)) * 90, 360)   # on the square's lines (a quarter turn)
				var turn: float = absf(angle_difference(deg_to_rad(float(yaw)), atan2(face.x, face.y)))   # the road's slant to the lot's front (0..45 degrees)
				var off: float = float(wc.get("near_edge_m", 6.0)) + half_z * cos(turn) + half_x * sin(turn)   # the lot's nearest corner near_edge_m off the centre line (Lane A: a slant road met the corner)
				var mid: Vector2 = on - face * off
				var d: float = mid.distance_to(door)
				found.append([d + (0.0 if d <= float(wc.get("near_max_m", 60.0)) else 1000.0), mid, yaw])

	found.sort_custom(func(x, y): return float(x[0]) < float(y[0]))

	for f in found:
		mids.append(f[1])
		yaws.append(f[2])


# The lot rect of building w ({} when its lot is not laid): its newest lot order, the current try (Lane F #2812: a failed try leaves its
# old lot order behind).
func _lot_rect(t: Dictionary, w: String) -> Dictionary:
	if w == "":
		return {}

	var rect: Dictionary = {}

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "lot" and job.has("rect") and str(job.get("id", "")).begins_with("%s_%s_lot" % [t["id"], w]):
			rect = job["rect"]   # the orders are in the order they were made: the last is the newest try

	return rect


# Building w may be laid out: it has no near_lot, its near lot is laid, or that building found no spot (it looks again later: w goes round the
# centre as before, not wait for ever).
# Whether the next trade shop may be ordered after works `before`: it is laid out, or no spot took it (it waits for its retry day; Lane A
# #2830: the gatherer's shop found no spot for 7 days and held the butcher's shop).
func _shop_may_follow(t: Dictionary, before: String) -> bool:
	if not t.has(before):
		return false

	var state: String = str(t[before].get("state", ""))
	return state not in ["site", "placing"] or (state == "site" and t[before].has("retry_day"))


func _near_lot_ready(t: Dictionary, w: String) -> bool:
	var near: String = str(cfg.get("works", {}).get(w, {}).get("near_lot", ""))

	if near == "" or not cfg.get("works", {}).has(near) or not _lot_rect(t, near).is_empty():
		return true

	return t.has(near) and int(t[near].get("retry_day", -1)) > _day(_now())


# The warehouse's spots (Dave 20 Dec 2026: Pax surveys for the best place: room for the town to grow to a city, on a main road for the
# wagons, near enough the centre for the guards' patrols): beside each main road's points from min_m to max_m from the founding stone
# (the nearest first, both sides), side_m off the road, its long side along the road and its front (the wagon doors) toward the town, on
# a quarter turn. Thread picks, open to Dave: the distances; the road the town's own (the first main road with the most points).
func _warehouse_spots(t: Dictionary, wc: Dictionary, stone: Vector2, mids: Array, yaws: Array) -> void:
	var found: Array = []

	for road in t.get("roads", []):
		var pts: Array = road.get("points", [])

		for k in range(1, pts.size()):
			var p: Vector2 = Vector2(float(pts[k][0]), float(pts[k][1]))
			var d: float = p.distance_to(stone)

			if d < float(wc.get("min_m", 40.0)) or d > float(wc.get("max_m", 160.0)):
				continue

			var along: Vector2 = (Vector2(float(pts[k - 1][0]), float(pts[k - 1][1])) - p).normalized()   # toward the town
			var yaw: int = posmod(int(round(rad_to_deg(atan2(along.x, along.y)) / 90.0)) * 90, 360)

			for side in [1.0, -1.0]:
				for off in wc.get("side_m", [13.0, 17.0, 21.0]):   # Lane A #2733: on a diagonal road a quarter-turned lot needs about 19 m
					var mid: Vector2 = p + along.orthogonal() * side * float(off)

					if not _near_road(t, mid, float(wc.get("road_clear_m", 10.0))):
						found.append([d + float(off) * 0.01, mid, yaw])   # the nearest road point first, then the nearest offset

	found.sort_custom(func(a, b): return float(a[0]) < float(b[0]))

	for f in found:
		mids.append(f[1])
		yaws.append(f[2])


# --- Houses (Dave 20 Dec 2026, cmsg_01CXrz1MQazDDtx9aw4upYFpAUrqBAyYtFp3yUrJ1ju1WL: once the inn is full the town gives houses, by seniority;
# Pax places the house blueprint, the builders build it; the worker pays a town mortgage from the wages, less a day than an inn night) ---

# Once a tick, after the town's buildings: the open house's plan (one site try, not in a tick that tried another), else the next house when
# the inn is near full (houses.start_free beds or fewer). NPC families H2 (town_family.gd): an empty built house goes first; then a new house
# goes to the most senior couple with no home, else the most senior single (hired first; not houses.skip_roles unless married). Funds first.
func _houses_step(t: Dictionary, placed: bool) -> void:
	var hc: Dictionary = cfg.get("houses", {})

	if hc.is_empty() or not (t.get("works", []) as Array).has("inn"):
		return

	var homes: Dictionary = t.get("homes", {})
	var last: String = "house_%d" % homes.size()

	for w in homes:   # the first house not yet standing (gate review #2807: an earlier one can lose its site and go back to "site")
		if str(t.get(w, {}).get("state", "")) != "built":
			last = w
			break

	if not homes.is_empty() and str(t.get(last, {}).get("state", "")) in ["site", "placing"]:
		if str(t[last]["state"]) == "site":
			t["house_try"] = int(t[last].get("try", 0))   # the next house starts at this one's spot (no walk past the taken ones)

		if not placed and _day(_now()) >= int(t[last].get("retry_day", 0)):
			_place_plan(t, last)

		return

	if not homes.is_empty() and str(t.get(last, {}).get("state", "")) != "built":
		return   # the workers build it

	var hour: int = floori(_now() / 3600.0)

	if int(t.get("house_check_h", -1)) == hour:
		return   # Tom looks once a game hour

	t["house_check_h"] = hour

	if _beds_free(t) > int(hc.get("start_free", 2)):
		return

	var homeless: Array = []

	for sid in t.get("staff", []):
		var rec: Dictionary = staff.get(str(sid), {})

		if not rec.is_empty() and not family.skips_house(t, rec) and not homes.values().any(func(h): return (h["ids"] as Array).has(str(sid))):   # a married innkeeper gets a house
			homeless.append(rec)

	if homeless.is_empty():
		return

	homeless.sort_custom(func(a, b): return float(a.get("hired_s", 0.0)) < float(b.get("hired_s", 0.0)))

	if family.take_empty(t, homeless):   # NPC families H2: an empty built house goes first
		return

	var pair: Array = family.next_household(t, homeless)   # the senior couple with no house, else the senior single (no strangers paired)

	if pair.is_empty() or homes.size() >= growth.houses_max(t) or int(t["funds_copper"]) < _wages_a_day(t) * int(hc.get("funds_days", 5)):
		return

	var first: Dictionary = staff.get(pair[0], {})
	var w: String = "house_%d" % (homes.size() + 1)
	homes[w] = {"ids": pair, "owed": int(hc.get("price_copper", 600)), "plan": "family"}   # NPC families F2: laid from the family plan (works.plan), so a family house even before the town's first F2 day (#3030 review)
	t["homes"] = homes
	t[w] = {"state": "site", "try": int(t.get("house_try", 0))}
	_log(t, "Tom: the inn is full; %s gets the next house%s, on a town mortgage of %d copper" % [str(first.get("name", "")),
		" with " + str(staff.get(pair[1], {}).get("name", "")) if pair.size() > 1 else "", int(homes[w]["owed"])])
	_dirty = true


# House w's lot spots (the growth stages replace this with streets and lots): beside each main road's points from min_m to max_m from the
# founding stone, side_m off the road on both sides, the nearest first; the front (the plan's +z) toward the road, on a quarter turn.
func _house_spots(t: Dictionary, wc: Dictionary, stone: Vector2, mids: Array, yaws: Array) -> void:
	var found: Array = []

	for road in t.get("roads", []):
		var pts: Array = road.get("points", [])

		for k in range(1, pts.size()):
			var p: Vector2 = Vector2(float(pts[k][0]), float(pts[k][1]))
			var d: float = p.distance_to(stone)

			if d < float(wc.get("min_m", 30.0)) or d > float(wc.get("max_m", 200.0)):
				continue

			var along: Vector2 = (Vector2(float(pts[k - 1][0]), float(pts[k - 1][1])) - p).normalized()

			for side in [1.0, -1.0]:
				for off in wc.get("side_m", [10.0, 13.0]):
					var mid: Vector2 = p + along.orthogonal() * side * float(off)

					if not _near_road(t, mid, float(wc.get("road_clear_m", 7.0))):
						var face: Vector2 = -along.orthogonal() * side
						found.append([d + float(off) * 0.01, mid, posmod(int(round(rad_to_deg(atan2(face.x, face.y)) / 90.0)) * 90, 360)])

	found.sort_custom(func(a, b): return float(a[0]) < float(b[0]))

	for f in found:
		mids.append(f[1])
		yaws.append(f[2])


# The house staff member id lives in, once it stands ("" when none). From a map made again when a house stands or someone moves in.
func _home_of(t: Dictionary, id: String) -> String:
	var homes: Dictionary = t.get("homes", {})

	if homes.is_empty():
		return ""

	var n: int = 0

	for w in homes:
		n += (homes[w]["ids"] as Array).size() * 100 + (1 if str(t.get(w, {}).get("state", "")) == "built" else 0)

	var kept: Dictionary = _home_maps.get(str(t["id"]), {})

	if int(kept.get("n", -1)) != n:
		kept = {"n": n, "map": {}}

		for w in homes:
			if str(t.get(w, {}).get("state", "")) == "built":
				for sid in homes[w]["ids"]:
					kept["map"][str(sid)] = str(w)

		_home_maps[str(t["id"])] = kept

	return str(kept["map"].get(id, ""))


func _sex(rec: Dictionary) -> String:
	return str(rec.get("sex", "f" if is_woman(rec) else "m"))   # "sex": set by family.fill (NPC families H2; a moved-in vendor from family.json); else the women's body (is_woman)

# Whether a corner or an edge middle of the lot comes within r of a road or path piece.
func _lot_on_road(t: Dictionary, rect: Dictionary, r: float) -> bool:
	var c: Vector2 = Vector2(float(rect["x"]), float(rect["z"]))
	var l: Vector2 = Vector2.from_angle(float(rect["dir"])) * float(rect["half_l"])
	var w: Vector2 = Vector2.from_angle(float(rect["dir"])).orthogonal() * float(rect["half_w"])

	for p in [c + l + w, c + l - w, c - l + w, c - l - w, c + l, c - l, c + w, c - w]:
		if _near_road(t, p, r):
			return true

	return false


# Whether rect comes within lot_gap_m of the lot of another building (their boxes on the ground; the lots lie on the square's lines).
func _lot_taken(t: Dictionary, w: String, rect: Dictionary) -> bool:
	var gap: float = float(cfg.get("lot_gap_m", 1.0))
	var mine: Rect2 = _lot_box(rect).grow(gap)

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) != "lot" or not job.has("rect") or str(job.get("id", "")).begins_with("%s_%s_lot" % [t["id"], w]):
			continue

		var other: String = str(job["id"]).trim_prefix("%s_" % t["id"]).get_slice("_lot", 0)

		if not bool(cfg.get("works", {}).get(other, {}).get("lot_free", false)) and mine.intersects(_lot_box(job["rect"])):
			return true

	if w.begins_with("house_"):   # a roadside house: not on the yard, a drop-off site or wet ground (gate review #2807; as town_growth.lot_fits)
		if t.has("yard") and mine.intersects(_lot_box(t["yard"])):
			return true

		for d in t.get("drops", []):
			var r: float = float(d.get("r", 10.0))

			if mine.intersects(Rect2(float(d["x"]) - r, float(d["z"]) - r, r * 2.0, r * 2.0)):
				return true

		var c: Vector2 = Vector2(float(rect["x"]), float(rect["z"]))
		var lv: Vector2 = Vector2.from_angle(float(rect["dir"])) * float(rect["half_l"])
		var wv: Vector2 = Vector2.from_angle(float(rect["dir"])).orthogonal() * float(rect["half_w"])

		for q in [c, c + lv + wv, c + lv - wv, c - lv + wv, c - lv - wv]:
			if _wet(q):
				return true

	var own: Dictionary = growth.lot_under(t, rect)   # a house on its street lot (town_growth.gd house_spots)

	for l in t.get("lots", []):
		if l != own and mine.intersects(_lot_box(l["rect"])):
			return true   # a side street's house lot is kept for a house


	for pit in t.get("pits", []):   # a pit (ore or dig pit): no building is levelled over it
		var b: Array = pit["box"]

		if mine.intersects(Rect2(float(b[0]), float(b[2]), float(b[1]) - float(b[0]), float(b[3]) - float(b[2]))):
			return true

	return false


static func _lot_box(rect: Dictionary) -> Rect2:
	var dir: Vector2 = Vector2.from_angle(float(rect["dir"]))
	var half: Vector2 = Vector2(absf(dir.x) * float(rect["half_l"]) + absf(dir.y) * float(rect["half_w"]), absf(dir.y) * float(rect["half_l"]) + absf(dir.x) * float(rect["half_w"]))
	return Rect2(Vector2(float(rect["x"]), float(rect["z"])) - half, half * 2.0)


# The lot job for building w at spot k: tree rows 2 m apart, then yard_patch_m patches levelled to the lot's mean ground (as the yard).
func _level_lot(t: Dictionary, w: String, k: int, rect: Dictionary, what: String) -> void:
	var dir: Vector2 = Vector2.from_angle(float(rect["dir"]))
	var side: Vector2 = dir.orthogonal()
	var centre: Vector2 = Vector2(float(rect["x"]), float(rect["z"]))
	var step: float = float(cfg.get("yard_patch_m", 4.0))
	var patches: Array = []
	var level_y: float = 0.0
	var u: float = -float(rect["half_l"]) + step * 0.5

	while u < float(rect["half_l"]):
		var v: float = -float(rect["half_w"]) + step * 0.5

		while v < float(rect["half_w"]):
			var at: Vector2 = centre + dir * u + side * v
			patches.append([at.x, at.y])
			level_y += float(ground_height.call(at.x, at.y)) if ground_height.is_valid() else 0.0
			v += step

		u += step

	level_y /= float(maxi(patches.size(), 1))
	t["jobs"].append({"id": "%s_%s_lot%d" % [t["id"], w, k], "kind": "lot", "name": "%s's lot" % what, "rect": rect, "rows": int(ceil(float(rect["half_w"]))) + 1, "row": 0,
		"patches": patches, "i": 0, "y": level_y, "tries": 0, "prio": int(cfg.get("works", {}).get(w, {}).get("prio", 430)) - 5, "after": []})
	_order_ready(t["jobs"].back())
	_dirty = true
	_log(t, "Pax: %s's lot to be cleared and levelled first" % what)


func _near_road(t: Dictionary, p: Vector2, r: float) -> bool:
	for job in t.get("jobs", []):
		if str(job.get("kind", "")) in ["road", "path"] and job.has("a"):
			var a: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1]))
			var b: Vector2 = Vector2(float(job["b"][0]), float(job["b"][1]))

			if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) < r:
				return true

	return false


func _plan_pieces(path: String) -> Array:
	if path == "":
		return []

	if not _plans.has(path):
		var text: String = FileAccess.get_file_as_string(path)
		var data = JSON.parse_string(text) if text != "" else null
		_plans[path] = data.get("pieces", []) if data is Dictionary else []

	return _plans[path]


func _yard_has(t: Dictionary, item: String) -> bool:
	for kind in t.get("yard", {}).get("goods", []):
		if items.town_item_id(int(kind)) == item:
			return true

	return false


# The sawyer's step (NPC same rules, Dave 23 Dec 2026: no goods out of the air): he walks to a yard log pile, takes one log of that pile's kind,
# carries it to the mill and saws it there (works.sawmill.lumber_a_log, the Sawmill's lumber recipe yield); with lumber in hand he walks to the
# yard's goods end first and lays it there, then on to a log pile for the next log. No log in the yard and no lumber in hand: he waits at the mill.
# Each log is three steps and three walks (saw_steps_per_hour 10: at most about 3 logs a game hour, fewer the farther the mill).
func _saw_step(t: Dictionary, job: Dictionary) -> bool:
	var y: Dictionary = t.get("yard", {})
	var yield_n: int = int(cfg.get("works", {}).get("sawmill", {}).get("lumber_a_log", 6))
	var go: Dictionary = job.get("go", {})
	job.erase("go")

	if str(go.get("to", "")) == "goods":   # at the goods end: the lumber down, then on to a log pile
		if int(job.get("lumber", 0)) > 0:
			_yard_goods(t, str(items.town_item_number("lumber")), int(job["lumber"]))
			job["lumber"] = 0

		_saw_go_pile(t, job)
		_dirty = true
		return false

	if str(go.get("to", "")) == "pile":   # at that pile: one log of its kind (none left: back to the mill empty-handed)
		var kind: String = str(go.get("kind", ""))

		if int(items.crew_pile_take(int(y.get("piles", {}).get(kind, -1)), str(t["id"]), 1)[1]) > 0:
			job["log"] = 1

		_dirty = true
		return false

	if int(job.get("log", 0)) > 0:   # at the mill with a log: sawn
		job["log"] = 0
		job["lumber"] = int(job.get("lumber", 0)) + yield_n
		t["lumber_sawn"] = int(t.get("lumber_sawn", 0)) + yield_n

	if int(job.get("lumber", 0)) > 0 and y.has("half_l"):
		var g: Vector3 = _goods_spot(y, 0)
		job["go"] = {"to": "goods", "at": [g.x, g.y, g.z]}
		_dirty = true
	else:
		_saw_go_pile(t, job)

	return false


# Sends the sawyer to the first yard log pile (pile_order) that holds a log; none: no walk.
func _saw_go_pile(t: Dictionary, job: Dictionary) -> void:
	var y: Dictionary = t.get("yard", {})
	var order: Array = y.get("pile_order", [])

	for k in order.size():
		if int(items.crew_pile_count(int(y["piles"].get(order[k], -1)), str(t["id"]))) > 0:
			var p: Vector3 = _pile_spot(y, k)
			job["go"] = {"to": "pile", "kind": str(order[k]), "at": [p.x, p.y, p.z]}
			_dirty = true
			return


# One miner's step: stones (now and then flint or ore) off the rock nearest the road piece into the job's pack. A full pack, or no rock left
# with a part pack, goes to the yard (work_spot; plan() lays it on the piles on arrival). No rock and an empty pack empty_tries times: done.
func _mine_step(t: Dictionary, job: Dictionary) -> bool:
	if bool(job.get("deliver", false)):
		return false   # the pack is on its way to the yard (more steps of this tick wait)

	var mc: Dictionary = cfg.get("mining", {})
	var tool_id: String = _blow_tool_id(job)

	# NPC same rules (coordinator 24 Dec 2026, review #3062): no blow from afar. A step with no rock chosen looks for the nearest rock within
	# mining.reach_m of the piece (crew_mine_find) and sends the miner to it (job.at: work_spot; _at_work counts his steps only there); the
	# next steps strike that rock where he stands (crew_mine within mining.hit_m of it). The pick wears only on a blow (DIG_WEAR_KINDS).
	if not job.has("rock"):
		var found: Dictionary = items.crew_mine_find(_seg(job), float(mc.get("reach_m", 30.0)), tool_id)

		if found.has("pos"):
			job["rock"] = [found["pos"].x, found["pos"].y, found["pos"].z]
			job["at"] = [found["pos"].x, found["pos"].z]
			job.erase("wait_ms")
			job["empty"] = 0
			return false

		if found.has("wait"):
			_ground_wait(t, job)
			return false

		job.erase("wait_ms")
		return _mine_empty(t, job, mc) if not found.has("no_tool") else false

	var rock: Vector3 = Vector3(float(job["rock"][0]), float(job["rock"][1]), float(job["rock"][2]))
	var got: Dictionary = items.crew_mine({"a": rock, "b": rock}, float(mc.get("hit_m", 0.5)), tool_id)   # one blow with the miner's own pick, by the player's rules (Dave 23 Dec 2026)

	if got.has("wait"):
		_ground_wait(t, job)
		return false   # no player near the piece: its rocks are not laid out

	job.erase("wait_ms")

	if got.has("no_tool"):
		return false   # no tool that breaks rock (a hand counts only with a pick, so this is rare)

	if got.is_empty():
		job.erase("rock")   # that rock is gone: the next step looks for another
		return false

	job["empty"] = 0
	_wear(t, job)   # the blow landed: only it wears the pick

	if (got.get("goods", []) as Array).is_empty():
		return false   # the blow cracked the rock but broke nothing off yet (a soft pick: the fraction carries over)

	_mine_goods(job, got)
	_note_vein(t, job, got)

	if _pack_total(job) >= _pack_size(job):
		_pack_off(t, job)

	return false


# No rock near the piece: a full pack goes to the yard first; mining.empty_tries looks with none end the piece.
func _mine_empty(t: Dictionary, job: Dictionary, mc: Dictionary) -> bool:
	if not (job.get("pack", {}) as Dictionary).is_empty():
		_pack_off(t, job)
		return false

	job["empty"] = int(job.get("empty", 0)) + 1

	if int(job["empty"]) >= int(mc.get("empty_tries", 3)):
		return _finish(t, job, "%s done: no rock left near the road" % str(job.get("name", "mining")))

	return false


# Ore vein plan stage 1 (Dave 21 Dec 2026, cmsg_01CXrz1MQazDDtx9aw4upYFpPP4CwxPEE2ZRFWg4YJ6vePg "make it so"; plan
# /mnt/project-files/mine-standards/Ore_Vein_Plan_v1.md sections 5 and 6). A miner who breaks a rock within veins.find_m of a mine vein's line
# (resource_context metal_veins: the source veins of copper, tin and iron) finds that vein. The town keeps the find (t["finds"]: its metal,
# the spot on the line nearest the rock, the distance from the flag, the day, the miner). Each ore rock broken is counted by its ore
# (t["ore_rocks"]). One distance test per vein near the rock: no scan.
func _note_vein(t: Dictionary, job: Dictionary, got: Dictionary) -> void:
	var vc: Dictionary = cfg.get("veins", {})

	if vc.is_empty() or not got.has("pos"):
		return

	var ore: String = str(got.get("ore", ""))

	if ore != "":
		var rocks: Dictionary = t.get("ore_rocks", {})
		rocks[ore] = int(rocks.get(ore, 0)) + 1
		t["ore_rocks"] = rocks

	var pos: Vector3 = got["pos"]
	var finds: Array = t.get("finds", [])

	for v in items.crew_veins_near(pos, float(vc.get("find_m", 15.0))):
		if finds.any(func(f): return int(f["id"]) == int(v["id"])):
			continue   # found before

		var head: Vector2 = Vector2(float(v["x"]), float(v["z"]))
		var dir: Vector2 = v.get("dir", Vector2.RIGHT)
		var spot: Vector2 = head + dir * clampf((Vector2(pos.x, pos.z) - head).dot(dir), 0.0, float(v.get("length", 0.0)))   # a deposit: its middle
		var who: String = "a miner"

		for id in job.get("workers", []):
			who = str(staff.get(str(id), {}).get("name", who))
			break

		var dist: int = int(round(spot.distance_to(Vector2(float(t["x"]), float(t["z"])))))
		var kind: String = str(v.get("kind", "vein"))
		var found: Dictionary = {"id": int(v["id"]), "metal": str(v["metal"]), "kind": kind, "x": snappedf(spot.x, 0.1), "z": snappedf(spot.y, 0.1),
			"head": [snappedf(head.x, 0.1), snappedf(head.y, 0.1)], "dir": [snappedf(dir.x, 0.001), snappedf(dir.y, 0.001)], "length": snappedf(float(v.get("length", 0.0)), 0.1),
			"dist_m": dist, "day": _day(_now()), "by": who, "state": "found"}

		for key in ["a", "b", "yaw", "top", "thick"]:   # a deposit's shape (Pax lays the pit over it)
			if v.has(key):
				found[key] = snappedf(float(v[key]), 0.001)

		finds.append(found)
		t["finds"] = finds
		_dirty = true
		_log(t, "%s found the signs of a %s %s %d m from the flag, at %d, %d; Tom puts it on the town map" % [who, str(v["metal"]), "deposit" if kind == "deposit" else "vein", dist, int(spot.x), int(spot.y)])


# What ore the town's smith still needs for the parts the sites wait for (_smith_ingot_demand, by works[w].smelt ore and per): ore -> count.
# Empty before the smithy stands. A free good (sand) is not ore.
func _ore_need(t: Dictionary) -> Dictionary:
	var out: Dictionary = {}

	if not (t.get("works", []) as Array).has("blacksmith"):
		return out

	var ingots: Dictionary = _smith_ingot_demand(t)

	for ingot in ingots:
		var sm: Dictionary = _smelt_cfg(t, str(ingot), false)
		var ore: String = str(sm.get("ore", ""))

		if ore != "" and not (cfg.get("free_goods", []) as Array).has(ore) and int(ingots[ingot]) > 0:
			out[ore] = int(out.get(ore, 0)) + int(ingots[ingot]) * int(sm.get("per", 1))

	return out


# Tom's daily mine choice (plan section 6; Dave 21 Dec 2026: the Town Manager decides; game code now, the AI manager later). `need`: ore -> count
# (_ore_need). A metal is short on a day when the yard and the ore Tom bought for the smith hold less than its need. Tom mines a found vein
# only when all are true: its metal was short veins.short_days days in a row, the funds pay the miners veins.pay_days days, and no other mine
# is being opened (t["mine"]). He takes the nearest such find. Kind: an adit when the ground rises more than veins.adit_rise_m over the first
# veins.rise_look_m of the vein (it goes into a hill), else a small pit along its line. The mine itself (road, drop-off site, Mine shaft
# sections) is stage 2: the choice waits in t["mine"] until then.
func _vein_day(t: Dictionary, need: Dictionary) -> void:
	var vc: Dictionary = cfg.get("veins", {})

	if vc.is_empty():
		return

	var short: Dictionary = t.get("ore_short", {})
	var stock: Dictionary = {}

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "smith":
			stock = job.get("stock", {})

	for metal in vc.get("metals", ["copper", "tin", "iron"]):
		var ore: String = "%s_ore" % metal
		var lacking: bool = int(need.get(ore, 0)) > _yard_count(t, ore) + int(stock.get(ore, 0))
		short[metal] = int(short.get(metal, 0)) + 1 if lacking else 0

	t["ore_short"] = short
	_dirty = true

	if t.has("mine") or (t.get("finds", []) as Array).is_empty():
		return

	var crew_day: int = 0

	for id in t.get("staff", []):
		if str(staff.get(str(id), {}).get("role", "")) == "miner":
			crew_day += int(staff[str(id)].get("wage_copper", 0))

	if crew_day <= 0 or int(t.get("funds_copper", 0)) < crew_day * int(vc.get("pay_days", 5)):
		return

	var best: Dictionary = {}

	for f in t["finds"]:   # stage 2: only the mine kinds the town can work (veins.kinds_built), a day mine's distance from a road, a pick that takes the ore
		if str(f.get("state", "")) != "found" or int(short.get(str(f["metal"]), 0)) < int(vc.get("short_days", 3)) or (not best.is_empty() and int(f["dist_m"]) >= int(best["dist_m"])):
			continue

		var spot: Vector2 = Vector2(float(f["x"]), float(f["z"]))

		var mk: String = _mine_kind(f)

		if not (vc.get("kinds_built", ["adit", "pit"]) as Array).has(mk) or (mk == "pit" and str(f.get("kind", "vein")) != "deposit" and not bool(vc.get("vein_pits", false))) or spot.distance_to(_nearest_road_point(t, spot)) > float(vc.get("day_mine_m", 800.0)) \
			or not _miners_take(t, str(f["metal"])):
			continue

		best = f

	if best.is_empty():
		return

	best["state"] = "chosen"
	best["mine"] = _mine_kind(best)
	t["mine"] = {"find": int(best["id"]), "kind": str(best["mine"]), "day": _day(_now())}
	_log(t, "Tom: the town will mine the %s vein %d m from the flag (%s); %s ore was short %d days" % [str(best["metal"]), int(best["dist_m"]),
		"an adit into the hill" if str(best["mine"]) == "adit" else "a small pit along its line", str(best["metal"]), int(short[str(best["metal"])])])

	if str(best["mine"]) == "adit" and not cfg.get("mine", {}).is_empty():
		_plan_mine(t, best)   # stage 2: Pax lays the tunnel out
	elif str(best.get("kind", "")) == "deposit" and not cfg.get("pit", {}).is_empty():
		_plan_pit(t, best)   # stage 4: Pax lays the pit out


# A town's chosen mine with no layout (saved by stage 1): the choice is gone and its find is "found" again.
func _unchoose_mine(t: Dictionary) -> void:
	var id: int = int((t["mine"] as Dictionary).get("find", -1))

	for f in t.get("finds", []):
		if int(f.get("id", -2)) == id and str(f.get("state", "")) == "chosen":
			f["state"] = "found"
			f.erase("mine")

	t.erase("mine")


func _mine_kind(f: Dictionary) -> String:
	var vc: Dictionary = cfg.get("veins", {})

	if str(f.get("kind", "vein")) == "deposit":
		return "pit"   # an ore pod under open ground (stage 4)

	if not ground_height.is_valid():
		return "adit"

	var head: Vector2 = Vector2(float(f["head"][0]), float(f["head"][1]))
	var far: Vector2 = head + Vector2(float(f["dir"][0]), float(f["dir"][1])) * minf(float(f["length"]), float(vc.get("rise_look_m", 40.0)))
	var rise: float = float(ground_height.call(far.x, far.y)) - float(ground_height.call(head.x, head.y))
	return "adit" if rise > float(vc.get("adit_rise_m", 3.0)) else "pit"


# The town mines round `point` as map marks (server_map look_round via terrain_server _map_landmarks): a vein shows on a player's map only after
# the player visits the town mine at it (Dave 21 Dec 2026). [kind, x, z, label] rows, "mine:<metal>". A few finds a town: read straight through.
func mine_marks_near(point: Vector3, radius: float) -> Array:
	var out: Array = []

	for t in towns:
		for f in t.get("finds", []):
			if str(f.get("state", "")) == "chosen" and Vector2(float(f["x"]) - point.x, float(f["z"]) - point.z).length() <= radius:
				out.append(["mine:" + str(f["metal"]), float(f["x"]), float(f["z"]), "%s mine" % str(f["metal"]).capitalize()])

	return out


# The town's vein finds for the town report.
func _finds_said(t: Dictionary) -> String:
	var rows: Array = []

	for f in t.get("finds", []):
		rows.append("%s %s %d m (day %d, %s)%s" % [str(f["metal"]), str(f["kind"]), int(f["dist_m"]), int(f["day"]) + 1, str(f["by"]),
			", to be mined: " + str(f.get("mine", "")) if str(f.get("state", "")) == "chosen" else ""])

	return "\nVein finds: " + "; ".join(rows) if not rows.is_empty() else ""


# --- Ore vein plan stage 2: the town's adit mine (Dave 21 Dec 2026, stages 1-4 approved; plan /mnt/project-files/mine-standards/
# Ore_Vein_Stage2_Plan.md; Resource Workforce and Mine Standards v1.4 sections 5, 7, 8). Pax lays it out once, when Tom chooses a vein: game
# Mine shaft sections from dry ground down to the vein and along it, a road from the nearest finished road to the mouth, a drop-off site by
# that road, and one "shaft" order a section. The miners lay each section, fill its timbers from town stock, dig it on a fixed grid (ore where
# it cuts the vein and their pick takes it, stone in rock) and carry full packs to the site or the yard. The tunnel stops at mine.air_m
# (the standards' air limit; no second adit yet), at the vein's end, near water or under sea level. Thread picks, open to Dave: the numbers
# in town.json "mine". ---

# Testing only (--dev-town-mine[=adit|pit], Lane A): the nearest adit vein or deposit (want "adit": only an adit vein; "pit": only a deposit;
# "any": either) within 2 km of the flag is found and chosen at once (no shortage, funds, road or pick check), and Pax lays the mine or pit
# out. Normal play never passes the argument.
func _dev_force_mine(t: Dictionary, want: String = "any") -> void:
	var flag: Vector2 = Vector2(float(t["x"]), float(t["z"]))
	var picks: Array = []

	for v in items.crew_veins_near(Vector3(flag.x, 0.0, flag.y), 2000.0):
		var head: Vector2 = Vector2(float(v["x"]), float(v["z"]))
		var dir: Vector2 = v.get("dir", Vector2.RIGHT)
		var f: Dictionary = {"id": int(v["id"]), "metal": str(v["metal"]), "kind": str(v.get("kind", "vein")), "x": head.x, "z": head.y, "head": [head.x, head.y], "dir": [dir.x, dir.y],
			"length": float(v.get("length", 0.0)), "dist_m": int(head.distance_to(flag)), "day": _day(_now()), "by": "test", "state": "chosen"}

		for key in ["a", "b", "yaw", "top", "thick"]:
			if v.has(key):
				f[key] = float(v[key])

		f["mine"] = _mine_kind(f)

		var is_pit: bool = str(f["kind"]) == "deposit"

		if not (str(f["mine"]) == "adit" or is_pit) or (want == "adit" and is_pit) or (want == "pit" and not is_pit):
			continue

		picks.append(f)

	picks.sort_custom(func(p, q): return int(p["dist_m"]) < int(q["dist_m"]))

	for best in picks.slice(0, 8):   # the nearest that Pax can lay out (Lane A #2768 adit run: the nearest adit vein had no section above sea level)
		var finds: Array = t.get("finds", [])
		finds.append(best)
		t["finds"] = finds
		t["mine"] = {"find": int(best["id"]), "kind": str(best["mine"]), "day": _day(_now())}
		_log(t, "Test: the town mines the %s %s %d m from the flag (at %d, %d)" % [str(best["metal"]), str(best["kind"]), int(best["dist_m"]), int(best["x"]), int(best["z"])])

		if (_plan_pit(t, best) if str(best["kind"]) == "deposit" else _plan_mine(t, best)):
			return

	_log(t, "Test: no %s within 2 km of the flag that can be mined" % {"adit": "adit vein", "pit": "deposit"}.get(want, "adit vein or deposit"))


# Pax's layout. False (the find is "unminable", with the reason in the log) when no section fits.
func _plan_mine(t: Dictionary, f: Dictionary) -> bool:
	var mc: Dictionary = cfg.get("mine", {})
	var size: Array = items.crew_shaft_size()
	var sec_l: float = float(size[0])
	var head: Vector2 = Vector2(float(f["head"][0]), float(f["head"][1]))
	var dir: Vector2 = Vector2(float(f["dir"][0]), float(f["dir"][1])).normalized()
	var row: Dictionary = {}

	for v in items.crew_veins_near(Vector3(head.x, 0.0, head.y), 1.0):
		if int(v["id"]) == int(f["id"]):
			row = v

	var dip: float = float(row.get("dip", 0.1))
	var y0: float = _ground_at(head) - float(row.get("top", 2.0))
	var clear: float = float(mc.get("water_clear_m", 12.0))
	var start: float = -1.0
	var u: float = 0.0

	while u <= float(f["length"]):   # the entry: the first dry point along the vein, no water within water_clear_m (standards 7.5)
		if _dry_round(head + dir * u, clear):
			start = u
			break

		u += float(mc.get("entry_step_m", 2.0))

	if start < 0.0:
		return _no_mine(t, f, "no dry ground along it")

	var yaw: int = int(round(rad_to_deg(atan2(-dir.y, dir.x))))
	var fwd: Vector2 = Vector2(cos(deg_to_rad(float(yaw))), -sin(deg_to_rad(float(yaw))))
	var mouth: Vector2 = head + dir * start
	var o: Vector3 = Vector3(mouth.x, _ground_at(mouth) - float(mc.get("mouth_cut_m", 1.0)), mouth.y)
	var secs: Array = []
	var prev: float = NAN
	var stop: String = "the air limit"
	var ramp: float = float(mc.get("ramp_deg", 25.0))
	var turn: float = float(mc.get("turn_deg", 5.0))

	while float(secs.size() + 1) * sec_l <= float(mc.get("air_m", 60.0)) + 0.01:
		var along: float = (Vector2(o.x, o.z) - head).dot(dir)

		if along >= float(f["length"]):
			stop = "the vein's end"
			break

		var want: float = y0 - dip * (along + sec_l) - float(mc.get("vein_floor_m", 1.2))   # the floor this far under the vein line at the end
		var pd: float = clampf(rad_to_deg(atan((want - o.y) / sec_l)), -ramp, ramp)

		if not is_nan(prev):
			pd = clampf(pd, prev - turn, prev + turn)   # the Mine shaft snap: 5 degrees a section at most

		var pitch: int = int(round(pd))
		var end: Vector3 = o + Vector3(fwd.x * cos(deg_to_rad(float(pitch))), sin(deg_to_rad(float(pitch))), fwd.y * cos(deg_to_rad(float(pitch)))) * sec_l

		if minf(o.y, end.y) < float(mc.get("floor_min_m", 1.0)):
			stop = "sea level"
			break

		var wet: bool = false

		for s in [0.0, 0.5, 1.0]:
			var q: Vector2 = Vector2(o.x, o.z).lerp(Vector2(end.x, end.z), s)
			wet = wet or not _dry_round(q, clear)

		if wet:
			stop = "water near"
			break

		secs.append({"o": [snappedf(o.x, 0.01), snappedf(o.y, 0.01), snappedf(o.z, 0.01)], "yaw": yaw, "pitch": pitch})
		prev = float(pitch)
		o = end

	if secs.is_empty():
		return _no_mine(t, f, "no section fits (%s)" % stop)

	var n: int = int(t.get("mines_n", 0)) + 1
	t["mines_n"] = n
	var key: String = "mine%d" % n
	var road_end: Vector2 = mouth - fwd * float(mc.get("road_off_m", 10.0))
	var near: Vector2 = _nearest_road_point(t, road_end)
	var last_road: String = _mine_road(t, f, key, near, road_end)
	var area: int = 100 + n
	var jobs: Array = t["jobs"]

	for i in secs.size():
		var after: Array = [last_road] if last_road != "" else []

		if i > 0:
			after.append("%s_%s_s%d" % [t["id"], key, i])

		jobs.append({"id": "%s_%s_s%d" % [t["id"], key, i + 1], "kind": "shaft", "name": "the %s mine section %d" % [str(f["metal"]), i + 1], "sec": i,
			"o": secs[i]["o"], "yaw": int(secs[i]["yaw"]), "pitch": int(secs[i]["pitch"]), "phase": "lay", "k": 0, "site": -1, "pack": {}, "area": area,
			"a": [mouth.x, mouth.y], "final": i == secs.size() - 1, "prio": int(cfg.get("mining", {}).get("prio", 600)) + int(mc.get("prio_off", -100)) + i, "after": after,
			"stock": {}, "spare": {}})
		_order_ready(jobs.back())

	t["mine"]["n"] = n
	t["mine"]["key"] = key
	t["mine"]["sections"] = secs.size()
	t["mine"]["mouth"] = [snappedf(mouth.x, 0.1), snappedf(mouth.y, 0.1)]
	_dirty = true
	_log(t, "Pax: the %s mine: %d sections (%d m, to %s) from %d, %d; its road %d m; the miners lay, timber and dig each section" % [str(f["metal"]), secs.size(),
		int(float(secs.size()) * sec_l), stop, int(mouth.x), int(mouth.y), int(near.distance_to(road_end))])
	return true


func _no_mine(t: Dictionary, f: Dictionary, why: String) -> bool:
	f["state"] = "unminable"
	f["why"] = why
	t.erase("mine")
	_dirty = true
	_log(t, "Pax: the %s vein %d m from the flag cannot be mined: %s" % [str(f["metal"]), int(f["dist_m"]), why])
	return false


func _ground_at(p: Vector2) -> float:
	return float(ground_height.call(p.x, p.y)) if ground_height.is_valid() else 0.0


# Dry at `p` and at 8 points r round it.
func _dry_round(p: Vector2, r: float) -> bool:
	if _wet(p):
		return false

	for i in 8:
		if _wet(p + Vector2.from_angle(TAU * float(i) / 8.0) * r):
			return false

	return true


# The nearest end of a finished road or path piece to `p`; the flag when there is none.
func _nearest_road_point(t: Dictionary, p: Vector2) -> Vector2:
	var best: Vector2 = Vector2(float(t["x"]), float(t["z"]))
	var best_d: float = INF

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) in ["road", "path"] and str(job.get("state", "")) == "done" and job.has("a"):
			for e in [job["a"], job["b"]]:
				var q: Vector2 = Vector2(float(e[0]), float(e[1]))

				if q.distance_to(p) < best_d:
					best_d = q.distance_to(p)
					best = q

	return best


# One miner's step on a section: lay it, carry its timbers from the yard and put them in, dig the next grid point, or finish it.
func _shaft_step(t: Dictionary, job: Dictionary) -> bool:
	if bool(job.get("deliver", false)) or int(job.get("blocked_day", -1)) >= _day(_now()):
		return false   # the pack is on its way, or no timbers in town until Tom's next buy

	if str(job["phase"]) == "lay":
		var o: Array = job["o"]
		var got: Dictionary = items.crew_shaft_lay(Vector3(float(o[0]), float(o[1]), float(o[2])), int(job["yaw"]), int(job["pitch"]), str(t["id"]))

		if not got.has("id"):
			return _mine_close(t, job, "section %d was refused (%s)" % [int(job["sec"]) + 1, str(got.get("why", "refused"))])

		job["site"] = int(got["id"])
		job["phase"] = "timber"
		_dirty = true
		_log(t, "%s is laid out" % str(job["name"]))
		return false

	if str(job["phase"]) == "timber":
		var need: Dictionary = items.crew_site_needs(int(job["site"]))

		if need.is_empty():
			return _mine_close(t, job, "section %d is gone" % (int(job["sec"]) + 1))

		if need.has("built"):
			job["phase"] = "dig"

			for store in ["carry", "spare"]:   # timbers left over (a player put some in) go in the pack, back to the yard with the ore
				for item in job.get(store, {}):
					var num: String = str(items.town_item_number(str(item)))
					job["pack"][num] = int(job["pack"].get(num, 0)) + int(job[store][item])

				job[store] = {}

			_dirty = true
			return false

		var carry: Dictionary = job.get("carry", {})

		if not carry.is_empty():   # back at the section with the timbers: they go in
			for item in carry:
				var put: int = items.crew_site_add(int(job["site"]), str(item), int(carry[item]))

				if int(carry[item]) > put:
					var spare: Dictionary = job.get("spare", {})
					spare[item] = int(spare.get(item, 0)) + int(carry[item]) - put
					job["spare"] = spare

			job["carry"] = {}
			_dirty = true
			return false

		if not bool(job.get("fetching", false)):
			job["fetching"] = true   # the miner walks to the yard for them (work_spot): no goods out of the air
			return false

		var room: int = int(cfg.get("mine", {}).get("carry", 20))

		for r in need["needs"]:   # at the yard: as much as he carries, from town stock
			var took: int = _build_take(t, job, str(r[0]), mini(int(r[1]), room))

			if took > 0:
				carry[str(r[0])] = int(carry.get(str(r[0]), 0)) + took
				room -= took

			if room <= 0:
				break

		if carry.is_empty():
			job["blocked_day"] = _day(_now())
			_log(t, "%s waits for its timbers: %s" % [str(job["name"]), ", ".join((need["needs"] as Array).map(func(r): return "%d %s" % [int(r[1]), str(r[0])]))])
			return false

		job["carry"] = carry
		job.erase("fetching")
		_dirty = true
		return false

	var grid: int = items.crew_shaft_grid()

	if int(job["k"]) >= grid:
		if not (job.get("pack", {}) as Dictionary).is_empty():
			_pack_off(t, job)
			return false

		if not items.crew_shaft_finish(int(job["site"])):
			job["finish_tries"] = int(job.get("finish_tries", 0)) + 1

			if int(job["finish_tries"]) > 3:
				return _mine_close(t, job, "%s will not finish" % str(job["name"]))

			job["phase"] = "timber"   # its timbers came out (a player): in again first
			return false

		_tunnel_add(t, job, float(items.crew_shaft_size()[0]))

		if bool(job.get("final", false)):
			_finish(t, job, "%s is dug and timbered" % str(job["name"]))
			_mine_close(t, job, "it is worked to %s" % "its last section")
			return true

		return _finish(t, job, "%s is dug and timbered" % str(job["name"]))

	var dug: Dictionary = items.crew_shaft_dig(int(job["site"]), int(job["k"]), _pick_material(job))

	if dug.has("goods") and not dug.has("open"):
		_wear(t, job)   # the dig was a blow: only it wears the pick (a wait, a refusal or open ground does not, as a player's)

	if dug.has("wait"):
		_ground_wait(t, job)
		return false

	job.erase("wait_ms")

	if dug.has("why"):
		if not (job.get("pack", {}) as Dictionary).is_empty():
			_pack_off(t, job)   # what is in hand goes to the site or the yard first (no goods vanish)
			return false

		return _mine_close(t, job, "%s: %s" % [str(job["name"]), str(dug["why"])])

	var rows: int = maxi(floori(float(items.crew_shaft_grid()) / 3.0), 1)
	_tunnel_add(t, job, float(items.crew_shaft_size()[0]) * float(mini(int(job["k"]) + 1, rows)) / float(rows))   # the grid's first row runs the length
	job["k"] = int(job["k"]) + 1
	var face: Vector2 = _shaft_face(job)
	var goods: Dictionary = dug.get("goods", {})
	_mine_goods(job, {"pos": Vector3(face.x, 0.0, face.y), "goods": goods.keys().map(func(kind): return [int(kind), int(goods[kind])])})
	_dirty = true

	if _pack_total(job) >= _pack_size(job):
		_pack_off(t, job)

	return false


# Where the miner of a section stands: at the dig face, the grid row he digs, in the open part of the tunnel.
func _shaft_face(job: Dictionary) -> Vector2:
	var o: Array = job["o"]
	var size: Array = items.crew_shaft_size()
	var rows: int = maxi(floori(float(items.crew_shaft_grid()) / 3.0), 1)
	var dug_m: float = float(size[0]) * float(int(job["k"]) % rows) / float(rows) * cos(deg_to_rad(float(job["pitch"])))
	var fwd: Vector2 = Vector2(cos(deg_to_rad(float(job["yaw"]))), -sin(deg_to_rad(float(job["yaw"]))))
	return Vector2(float(o[0]), float(o[2])) + fwd * maxf(dug_m - 1.0, 0.0)


# The best pick material among the order's miners ("stone" when none is known).
func _pick_material(job: Dictionary) -> String:   # the pick this step's blow is struck with (the one _wear wears after the dig), as a player's own pick (review of the ore refresh)
	var tool_id: String = _next_tool(job)
	var m: String = items.crew_tool_material(tool_id) if tool_id != "" else ""
	return m if m != "" else "stone"


# The tool a shaft or pit step's dig is struck with: the first unbroken one of its class held by the worker whose turn _wear takes next.
func _next_tool(job: Dictionary) -> String:
	var ws: Array = job.get("workers", [])
	var rec: Dictionary = {} if ws.is_empty() else staff.get(str(ws[int(job.get("wear_i", 0)) % ws.size()]), {})
	return _hand_tool(rec, _tool_kind(rec, job))


# Whether any of the town's miners holds a pick that takes `metal`'s ore.
func _miners_take(t: Dictionary, metal: String) -> bool:
	for id in t.get("staff", []):
		var rec: Dictionary = staff.get(str(id), {})

		if str(rec.get("role", "")) != "miner":
			continue

		tools_of(rec, "pick")   # a hire's start kit

		for tool in rec.get("tools", []):
			if str(tool.get("class", "")) == "pick" and items.crew_pick_takes(metal, items.crew_tool_material(str(tool.get("id", "")))):
				return true

	return false


# A section's dug length joins the town's tunnel (the NPCs' feet follow its floor: tunnel_floor), so the miner walks in to the face as it moves.
func _tunnel_add(t: Dictionary, job: Dictionary, dug_m: float) -> void:
	var tunnel: Array = t.get("tunnel", [])

	for s in tunnel:
		if str(s.get("job", "")) == str(job["id"]):
			s["dug"] = maxf(float(s["dug"]), dug_m)
			_dirty = true
			return

	tunnel.append({"job": str(job["id"]), "o": job["o"], "yaw": int(job["yaw"]), "pitch": int(job["pitch"]), "mouth": int(job["sec"]) == 0, "dug": dug_m})
	t["tunnel"] = tunnel
	var size: Array = items.crew_shaft_size()
	var o: Vector2 = Vector2(float(job["o"][0]), float(job["o"][2]))
	var reach: float = float(size[0]) + float(size[1])
	var box: Array = t.get("tunnel_box", [o.x - reach, o.x + reach, o.y - reach, o.y + reach])
	t["tunnel_box"] = [minf(float(box[0]), o.x - reach), maxf(float(box[1]), o.x + reach), minf(float(box[2]), o.y - reach), maxf(float(box[3]), o.y + reach)]
	t["tunnel_size"] = size
	_dirty = true


# The town mine closes: its find is "mined" (or what stopped it is logged), the rest of its sections are dropped, and the miners go back to the
# boulders. True (the order is done).
func _mine_close(t: Dictionary, job: Dictionary, why: String) -> bool:
	var m: Dictionary = t.get("mine", {})

	for f in t.get("finds", []):
		if int(f["id"]) == int(m.get("find", -1)):
			f["state"] = "mined"

	for j in t.get("jobs", []):
		if str(j.get("kind", "")) in ["shaft", "pit"] and str(j["id"]).begins_with("%s_%s_" % [t["id"], str(m.get("key", "-"))]) and str(j.get("state", "")) != "done":
			if not (j.get("pack", {}) as Dictionary).is_empty() and j != job:
				continue   # (a pack is carried off first: _shaft_step)

			j["done"] = true
			j["state"] = "done"
			j["workers"] = []

	var done_list: Array = t.get("mines_done", [])
	done_list.append({"n": int(m.get("n", 0)), "find": int(m.get("find", -1)), "day": _day(_now())})
	t["mines_done"] = done_list
	t.erase("mine")
	_dirty = true
	_log(t, "Tom: the town's mine closes: %s; the miners go back to the boulders" % why)
	return true


# --- Ore vein plan stage 4: the town's pit over a deposit (Dave 21 Dec 2026, stages 1-4 approved; plan
# /mnt/project-files/mine-standards/Ore_Vein_Stage4_Plan.md; Standards v1.4 section 6). Pax lays it out once: a rectangle over the oval, down to the
# deposit's bottom, its walls sloped at pit.wall_slope (NPCs walk them: Steering takes 0.9) and one short end at pit.ramp_slope (the handcarts'
# ramp), dug in layers of pit.layer_m; a road to the ramp's top and a drop-off site by it; one "pit" order a layer. All deposit pits are small
# (12 m deep at most): no wagon road into the pit yet (thread pick, open to Dave). Numbers in town.json "pit" are the thread's picks. ---

func _plan_pit(t: Dictionary, f: Dictionary, dig: String = "") -> bool:
	var pc: Dictionary = (cfg.get("pit", {}) as Dictionary).merged(cfg.get("dig_pits", {}).get(dig, {}), true) if dig != "" else cfg.get("pit", {})
	var c: Vector2 = Vector2(float(f["x"]), float(f["z"]))
	var yaw: float = float(f.get("yaw", 0.0))
	var axis: Vector2 = Vector2.from_angle(yaw)   # the long way (the oval's a)
	var depth: float = minf(float(f.get("top", 2.0)) + float(f.get("thick", 4.0)), float(pc.get("max_depth_m", 12.0)))
	var layer: float = float(pc.get("layer_m", 2.0))
	var wall: float = float(pc.get("wall_slope", 0.8))
	var ramp: float = float(pc.get("ramp_slope", 0.33))
	var half_l: float = float(f.get("a", 10.0)) + float(pc.get("margin_m", 2.0))
	var half_w: float = float(f.get("b", 7.0)) + float(pc.get("margin_m", 2.0))
	var u0: float = -half_l - (depth / ramp - depth / wall)   # the ramp end reaches out so the floor keeps its size
	var u1: float = half_l
	var clear: float = float(pc.get("water_clear_m", cfg.get("mine", {}).get("water_clear_m", 12.0)))

	for q in [Vector2(u0, -half_w), Vector2(u0, half_w), Vector2(u1, -half_w), Vector2(u1, half_w), Vector2.ZERO]:
		if not _dry_round(c + q.rotated(yaw), clear):
			return _no_mine(t, f, "water near") if dig == "" else false

	var n: int = int(t.get("mines_n", 0)) + 1
	t["mines_n"] = n
	var key: String = "mine%d" % n
	var road_end: Vector2 = c + axis * (u0 - float(cfg.get("mine", {}).get("road_off_m", 10.0)))
	var near: Vector2 = _nearest_road_point(t, road_end)
	var last_road: String = _mine_road(t, f, key, near, road_end)
	var area: int = 100 + n
	var spacing: float = float(pc.get("dig_r_m", 1.2)) * 1.33
	var layers: Array = []

	for k in int(ceil(depth / layer)):
		var d: float = float(k) * layer   # the layer's top: its wall is cut back from here (the sphere's edge rounds the rest)
		var lu0: float = u0 + d / ramp
		var lu1: float = u1 - d / wall
		var lw: float = half_w - d / wall

		if lu1 - lu0 < spacing or lw < spacing * 0.5:
			break

		layers.append({"u0": lu0, "u1": lu1, "w": lw, "nu": int(ceil((lu1 - lu0) / spacing)), "nv": int(ceil(2.0 * lw / spacing))})

	if layers.is_empty():
		return _no_mine(t, f, "too small to dig") if dig == "" else false

	var jobs: Array = t["jobs"]

	for i in layers.size():
		var after: Array = [last_road] if last_road != "" else []

		if i > 0:
			after.append("%s_%s_p%d" % [t["id"], key, i])

		var ly: Dictionary = layers[i]
		jobs.append({"id": "%s_%s_p%d" % [t["id"], key, i + 1], "kind": "pit", "name": "the %s pit layer %d" % [str(f["metal"]), i + 1], "layer": i, "layer_m": layer,
			"c": [c.x, c.y], "yaw": yaw, "u0": ly["u0"], "u1": ly["u1"], "w": ly["w"], "nu": int(ly["nu"]), "nv": int(ly["nv"]), "k": 0, "pack": {}, "area": area,
			"a": [c.x, c.y], "final": i == layers.size() - 1, "prio": int(cfg.get("mining", {}).get("prio", 600)) + int(pc.get("prio_off", -100)) + i, "after": after})
		if dig != "":
			jobs.back()["dig"] = dig   # a dig pit (clay, sand): its soil gives the ground's yield; no vein find, no t["mine"]

		_order_ready(jobs.back())

	var pits: Array = t.get("pits", [])
	var reach: float = maxf(-u0, half_w) + 2.0
	pits.append({"key": key, "c": [c.x, c.y], "yaw": yaw, "u0": u0, "u1": u1, "w": half_w, "wall": wall, "ramp": ramp, "layer": layer, "done": 0, "rows": 0,
		"box": [c.x - reach, c.x + reach, c.y - reach, c.y + reach]})
	t["pits"] = pits
	_dirty = true

	if dig != "":
		pits.back()["dig"] = dig
		_log(t, "Pax: a %s pit at %d, %d: %d layers of %s m, %d x %d m at the top; the miners dig it while the yard runs low" % [dig, int(c.x), int(c.y), layers.size(),
			str(snappedf(layer, 0.1)), int(u1 - u0), int(2.0 * half_w)])
		return true

	t["mine"]["n"] = n
	t["mine"]["key"] = key
	t["mine"]["sections"] = layers.size()
	_log(t, "Pax: the %s pit at %d, %d: %d layers of %d m (%d m deep), %d x %d m at the top, the ramp at its %s end; the miners dig it layer by layer" % [str(f["metal"]),
		int(c.x), int(c.y), layers.size(), int(layer), int(depth), int(u1 - u0), int(2.0 * half_w), "west" if axis.x < 0.0 else "east"])
	return true


# The mine's road (stage 2 and 4): from the nearest finished road point to `road_end`, one road order a piece, and a drop-off site by its last
# pieces (mining area 100 + n). The id of its last piece, "" when the mine is next to a road.
func _mine_road(t: Dictionary, f: Dictionary, key: String, near: Vector2, road_end: Vector2) -> String:
	var mc: Dictionary = cfg.get("mine", {})
	var step: float = float(cfg.get("roads", {}).get("step_m", 25.0))
	var pts: Array = [near, road_end]

	if near.distance_to(road_end) > step:
		pts = _route(near, road_end, false)

		if (pts.back() as Vector2).distance_to(road_end) > 1.0:
			pts.append(road_end)

	var cuts: Array = [pts[0]]   # pieces of at most roads.step_m (Lane A #2768: one 630 m piece), each after the last: one worker on the spur

	for k in pts.size() - 1:
		var parts: int = maxi(ceili((pts[k] as Vector2).distance_to(pts[k + 1]) / step), 1)

		for q in range(1, parts + 1):
			cuts.append((pts[k] as Vector2).lerp(pts[k + 1], float(q) / float(parts)))

	var road: Dictionary = {"name": "%s Mine Rd" % str(f["metal"]).capitalize(), "to": key, "points": cuts.map(func(p): return [snappedf(p.x, 0.1), snappedf(p.y, 0.1)])}
	var last_road: String = ""

	if near.distance_to(road_end) > float(mc.get("road_min_m", 6.0)):
		for k in cuts.size() - 1:
			var a: Vector2 = cuts[k]
			var b: Vector2 = cuts[k + 1]
			var after: Array = [last_road] if last_road != "" else []
			last_road = "%s_%s_%d" % [t["id"], key, k + 1]   # piece k + 1 ends at road point k + 1 (the drop site's "after", _plan_drop)
			(t["jobs"] as Array).append({"id": last_road, "kind": "road", "name": "%s piece %d" % [road["name"], k + 1], "a": [a.x, a.y], "b": [b.x, b.y],
				"n": int(ceil(a.distance_to(b) / float(cfg.get("road_station_m", 0.7)))) + 1, "i": 0, "prio": int(mc.get("road_prio", 390)), "after": after,
				"lanes": mc.get("road_lanes_m", [0.0]), "spur": true, "mine_road": true})   # the mine's own miners may lay it (_tool_kind)
			_order_ready((t["jobs"] as Array).back())

	var k_last: int = (road["points"] as Array).size() - 1
	_plan_drop(t, road, maxi(k_last - 3, 0), k_last, 100 + int(key.trim_prefix("mine")))
	return last_road


# A layer's grid point k: [x, z] (row by row along the long way).
static func _pit_point(job: Dictionary, k: int) -> Vector2:
	var nu: int = maxi(int(job["nu"]), 1)
	var nv: int = maxi(int(job["nv"]), 1)
	var u: float = lerpf(float(job["u0"]), float(job["u1"]), (float(k % nu) + 0.5) / float(nu))
	var v: float = lerpf(-float(job["w"]), float(job["w"]), (float(floori(float(k) / float(nu))) + 0.5) / float(nv))
	return Vector2(float(job["c"][0]), float(job["c"][1])) + Vector2(u, v).rotated(float(job["yaw"]))


# One miner's step on a pit layer: dig its next grid point (ore in the deposit, stone in rock, nothing from soil), or carry the pack off, or
# finish the layer. The floor the NPCs walk follows the rows dug (tunnel_floor).
func _pit_step(t: Dictionary, job: Dictionary) -> bool:
	if bool(job.get("deliver", false)):
		return false

	var grid: int = int(job["nu"]) * int(job["nv"])

	if int(job["k"]) >= grid:
		if not (job.get("pack", {}) as Dictionary).is_empty():
			_pack_off(t, job)
			return false

		_pit_done(t, job, int(job["layer"]) + 1, 0)

		if bool(job.get("final", false)) and job.has("dig"):
			return _finish(t, job, "%s is dug; the %s pit is done" % [str(job["name"]), str(job["dig"])])

		if bool(job.get("final", false)):
			_finish(t, job, "%s is dug" % str(job["name"]))
			_mine_close(t, job, "the pit is dug to the deposit's bottom")
			return true

		return _finish(t, job, "%s is dug" % str(job["name"]))

	var p: Vector2 = _pit_point(job, int(job["k"]))
	var layer_m: float = float(job.get("layer_m", cfg.get("pit", {}).get("layer_m", 2.0)))
	var y: float = _ground_at(p) - float(job["layer"]) * layer_m - layer_m * 0.5
	var tier: int = items.crew_tool_tier(_next_tool(job)) if job.has("dig") else 1   # the shovel's tier adds to the soil yield, as a player's (digging.json tier_extra)
	var dug: Dictionary = items.crew_pit_dig(Vector3(p.x, y, p.y), _pick_material(job), int(cfg.get("dig_pits", {}).get("digs_a_sphere", 3)) if job.has("dig") else 0, tier)   # a dig pit: shovel digs (server_mines takes no ore with a shovel)

	if dug.has("goods") and not dug.has("open"):
		_wear(t, job)   # the dig was a blow: only it wears the pick or shovel (a wait, a refusal or open ground does not, as a player's)

	if dug.has("wait"):
		_ground_wait(t, job)
		return false

	job.erase("wait_ms")

	if dug.has("why"):
		if not (job.get("pack", {}) as Dictionary).is_empty():
			_pack_off(t, job)
			return false

		if job.has("dig"):
			return _dig_pit_close(t, job, str(dug["why"]))

		return _mine_close(t, job, "%s: %s" % [str(job["name"]), str(dug["why"])])

	job["k"] = int(job["k"]) + 1
	_pit_done(t, job, int(job["layer"]), floori(float(job["k"]) / float(maxi(int(job["nu"]), 1))))
	var goods: Dictionary = dug.get("goods", {})
	_mine_goods(job, {"pos": Vector3(p.x, 0.0, p.y), "goods": goods.keys().map(func(kind): return [int(kind), int(goods[kind])])})
	_dirty = true

	if _pack_total(job) >= _pack_size(job):
		_pack_off(t, job)

	return false


# The pit's floor for the walkers: `done` layers dug, and `rows` rows of the next.
func _pit_done(t: Dictionary, job: Dictionary, done: int, rows: int) -> void:
	for pit in t.get("pits", []):
		if str(job["id"]).begins_with("%s_%s_p" % [t["id"], str(pit["key"])]):
			pit["done"] = done
			pit["rows"] = rows
			pit["cur"] = {"u0": job["u0"], "u1": job["u1"], "w": job["w"], "nu": job["nu"], "nv": job["nv"]}


# A pit's dug depth at (x, z) (0 outside it): the sloped walls from the top edge, the layers done, and the rows of the layer being dug.
static func _pit_depth(pit: Dictionary, x: float, z: float) -> float:
	var rel: Vector2 = (Vector2(x, z) - Vector2(float(pit["c"][0]), float(pit["c"][1]))).rotated(-float(pit["yaw"]))

	if rel.x < float(pit["u0"]) or rel.x > float(pit["u1"]) or absf(rel.y) > float(pit["w"]):
		return 0.0

	var by_wall: float = minf(minf((rel.x - float(pit["u0"])) * float(pit["ramp"]), (float(pit["u1"]) - rel.x) * float(pit["wall"])), (float(pit["w"]) - absf(rel.y)) * float(pit["wall"]))
	var done: float = float(pit["done"]) * float(pit["layer"])
	var cur: Dictionary = pit.get("cur", {})

	if int(pit.get("rows", 0)) > 0 and not cur.is_empty() and rel.x >= float(cur["u0"]) and rel.x <= float(cur["u1"]):
		var row_w: float = 2.0 * float(cur["w"]) / float(maxi(int(cur["nv"]), 1))

		if rel.y + float(cur["w"]) <= row_w * float(pit["rows"]):
			done += float(pit["layer"])   # in a row of the layer already dug

	return maxf(minf(by_wall, done), 0.0)


# --- Dig pits (Dave 22 Dec 2026, cmsg_01CXrz1MQazDDtx9aw4upYFp4xggDWz7E2Uxr1aEgsQvNG: "the miners can always start a simple open pit mine to gather
# clay, and rocks and dirt and worms. they can also establish a place to dig on the beach for sand. if needed."). Once a game day (the wage pay)
# Pax looks at each dig_pits kind: with a miner on the staff, no open pit of that kind and fewer than keep of its item on the yard, he seeks
# ground of that kind (grounds: ground_material names; clay also under loam, silt and alluvium, digging.json "under") on rings round the yard
# (sand: round the sea place first), dry, off the roads and lots, and lays a small pit there with the ore pit's code (_plan_pit, layers,
# road, drop-off site). Its soil gives the player's shovel yield (crew_pit_dig ground): soil, clay, a worm now and then; stone deeper down.
# The goods go to the yard by the miners' packs. Numbers in town.json "dig_pits" are the thread's picks, open to Dave. ---

# Whether the town has an open pit that digs `item` (dig_pits kind).
func _dig_open(t: Dictionary, item: String) -> bool:
	if not (cfg.get("dig_pits", {}) as Dictionary).has(item):
		return false

	for job in t.get("jobs", []):
		if str(job.get("dig", "")) == item and str(job.get("state", "")) != "done":
			return true

	return false


func _dig_pit_day(t: Dictionary) -> void:
	var dc: Dictionary = cfg.get("dig_pits", {})

	if dc.is_empty() or not t.has("yard") or items == null or not "ground_material" in items or not (items.ground_material as Callable).is_valid() or not (t.get("staff", []) as Array).any(func(id): return str(staff.get(str(id), {}).get("role", "")) == "miner"):
		return

	for kind in dc:
		if not dc[kind] is Dictionary or _dig_open(t, str(kind)) or _yard_count(t, str(kind)) >= int(dc[kind].get("keep", 40)):
			continue

		var spot: Dictionary = _dig_spot(t, str(kind))

		if spot.is_empty():
			if int(t.get("dig_none_day", -1)) != _day(_now()):
				_log(t, "Pax: no dry %s ground for a pit near the town" % kind)
				t["dig_none_day"] = _day(_now())

			continue

		var pc: Dictionary = dc[kind]
		var f: Dictionary = {"metal": kind, "x": spot["x"], "z": spot["z"], "yaw": float(spot["yaw"]), "a": float(pc.get("half_l_m", 4.0)), "b": float(pc.get("half_w_m", 3.0)),
			"top": 0.0, "thick": float(pc.get("depth_m", 2.0))}
		_plan_pit(t, f, str(kind))


# A spot for a `kind` pit: the first ring point (rings_m [from, to, step], angles a ring) round the yard (sand: round the sea place, then the
# yard) whose ground is one of the kind's grounds, dry for its water_clear_m, at least road_clear_m off a road, off the building lots and
# pit_gap_m from another pit. {"x", "z", "yaw"} (the pit's long way along the ring), or {}.
func _dig_spot(t: Dictionary, kind: String) -> Dictionary:
	var pc: Dictionary = (cfg.get("pit", {}) as Dictionary).merged(cfg.get("dig_pits", {}).get(kind, {}), true)
	var stuff: Callable = items.ground_material if items != null and "ground_material" in items and (items.ground_material as Callable).is_valid() else Callable()

	if not stuff.is_valid():
		return {}

	var ready: Callable = items.ground_ready if "ground_ready" in items and (items.ground_ready as Callable).is_valid() else Callable()

	if ready.is_valid():   # a tile not in memory is read in the background (a read on the main thread takes seconds): its points wait for another day
		var look: Callable = stuff
		stuff = func(x, z): return str(look.call(x, z)) if bool(ready.call(x, z)) else ""

	var tiers: Array = pc.get("grounds", [[kind]])   # the kind's own ground first (clay), then the soils that lie on it
	var rings: Array = pc.get("rings_m", [60.0, 600.0, 20.0])
	var froms: Array = [Vector2(float(t["yard"]["x"]), float(t["yard"]["z"]))]

	var places: Array = pc.get("from", []) if pc.get("from", []) is Array else [pc["from"]]

	for k in range(places.size() - 1, -1, -1):   # sand: the beach by the sea place, then the fresh water's banks, before any sandy ground by the yard
		if t.get("places", {}).has(str(places[k])):
			var at: Array = t["places"][str(places[k])]
			froms.push_front(Vector2(float(at[0]), float(at[1])))

	for from in froms:
		for tier in tiers:
			var spot: Dictionary = _dig_ring_spot(t, pc, tier, from, rings, stuff)

			if not spot.is_empty():
				return spot

	return {}


# The pit's top outline along its long way (u, the ramp end reaching out at u0) and across (w), as _plan_pit lays it: Vector3(u0, u1, w).
static func _pit_extent(pc: Dictionary, half_l: float, half_w: float, depth: float) -> Vector3:
	var u0: float = -half_l - (depth / float(pc.get("ramp_slope", 0.33)) - depth / float(pc.get("wall_slope", 0.8)))
	return Vector3(u0, half_l, half_w)


func _dig_ring_spot(t: Dictionary, pc: Dictionary, grounds: Array, from: Vector2, rings: Array, stuff: Callable) -> Dictionary:
	if grounds.is_empty():
		return {}

	var n: int = maxi(int(pc.get("angles", 12)), 1)
	var margin: float = float(pc.get("margin_m", 2.0))
	var ext: Vector3 = _pit_extent(pc, float(pc.get("half_l_m", 4.0)) + margin, float(pc.get("half_w_m", 3.0)) + margin, minf(float(pc.get("depth_m", 2.0)), float(pc.get("max_depth_m", 12.0))))
	var clear: float = float(pc.get("water_clear_m", 8.0))
	var road: float = float(pc.get("road_clear_m", 8.0))
	var yard: Rect2 = _lot_box(t["yard"]).grow(road)
	var r: float = float(rings[0])

	while r <= float(rings[1]):
		for i in n:
			var ang: float = TAU * float(i) / float(n)
			var p: Vector2 = from + Vector2.from_angle(ang) * r
			var yaw: float = ang + PI * 0.5

			if not grounds.has(str(stuff.call(p.x, p.y))) or (t.get("pits", []) as Array).any(func(q): return Vector2(float(q["c"][0]), float(q["c"][1])).distance_to(p) < float(pc.get("pit_gap_m", 30.0))):
				continue

			var mid: Vector2 = p + Vector2((ext.x + ext.y) * 0.5, 0.0).rotated(yaw)   # the whole outline with its ramp: the yard, lots, roads and water round it
			var rect: Dictionary = {"x": mid.x, "z": mid.y, "dir": yaw, "half_l": (ext.y - ext.x) * 0.5, "half_w": ext.z}

			var reach: float = maxf(-ext.x, ext.z) + 2.0   # the square box _plan_pit keeps for the pit (no lot meets it later, _lot_taken)
			var square: Dictionary = {"x": p.x, "z": p.y, "dir": 0.0, "half_l": reach, "half_w": reach}

			if _lot_box(rect).intersects(yard) or _lot_taken(t, "dig", square):
				continue

			var ok: bool = true

			for q in [Vector2(ext.x, -ext.z), Vector2(ext.x, ext.z), Vector2(ext.y, -ext.z), Vector2(ext.y, ext.z), Vector2.ZERO]:   # the corners _plan_pit checks
				var c: Vector2 = p + q.rotated(yaw)

				if not _dry_round(c, clear) or _near_road(t, c, road):
					ok = false
					break

			if ok:
				return {"x": p.x, "z": p.y, "yaw": yaw}

		r += maxf(float(rings[2]), 1.0)

	return {}


# A dig pit that cannot go on (a building or a kept place in the way): its open layers end; the next day may lay another pit.
func _dig_pit_close(t: Dictionary, job: Dictionary, why: String) -> bool:
	var key: String = str(job["id"]).substr(0, str(job["id"]).rfind("_p"))   # the later layers wait on this one ("after"): their packs are empty

	for j in t.get("jobs", []):
		if str(j.get("kind", "")) == "pit" and str(j["id"]).substr(0, str(j["id"]).rfind("_p")) == key and str(j.get("state", "")) != "done":
			j["done"] = true
			j["state"] = "done"
			j["workers"] = []

	_dirty = true
	_log(t, "Pax: %s stops: %s" % [str(job["name"]), why])
	return true


# NPC feet in a town's finished tunnel: the floor of the section over (x, z), else `surface` (terrain_server wraps npcs.ground_height).
# The first section's mouth blends from the ground to its floor over mine.mouth_ramp_m, so a walker steps down into it. A box round each
# town's tunnel first: no cost elsewhere.
# shortcut: the floor goes by (x, z) only, so over a tunnel a walker on the hill above reads the floor far down; Steering then takes that step as
# too steep and he walks round the strip (6 m wide, mine.air_m long). Proper fix: the walker's own height (a 3-value ground) when one is in the way.
func tunnel_floor(x: float, z: float, surface: float) -> float:
	for t in towns:
		for pit in t.get("pits", []):   # a town pit (stage 4): its sloped walls and dug layers
			var pb: Array = pit["box"]

			if x >= float(pb[0]) and x <= float(pb[1]) and z >= float(pb[2]) and z <= float(pb[3]):
				var deep: float = _pit_depth(pit, x, z)

				if deep > 0.0:
					return surface - deep

		var box: Array = t.get("tunnel_box", [])

		if box.is_empty() or x < float(box[0]) or x > float(box[1]) or z < float(box[2]) or z > float(box[3]):
			continue

		var size: Array = t.get("tunnel_size", [20.0, 6.0, 2.4])

		for s in t.get("tunnel", []):
			var o: Vector3 = Vector3(float(s["o"][0]), float(s["o"][1]), float(s["o"][2]))
			var yaw: float = deg_to_rad(float(s["yaw"]))
			var pitch: float = deg_to_rad(float(s["pitch"]))
			var fwd: Vector2 = Vector2(cos(yaw), -sin(yaw))
			var rel: Vector2 = Vector2(x - o.x, z - o.z)
			var u: float = rel.dot(fwd)

			if u < 0.0 or u > float(s.get("dug", size[0])) * cos(pitch) or absf(rel.dot(fwd.orthogonal())) > float(size[1]) * 0.5:
				continue

			var floor_y: float = o.y + u * tan(pitch)

			if floor_y > surface:
				continue   # the floor is in the open air (the mouth's cut)

			if bool(s.get("mouth", false)):
				floor_y = lerpf(surface, floor_y, clampf(u / float(cfg.get("mine", {}).get("mouth_ramp_m", 3.0)), 0.0, 1.0))

			return floor_y

	return surface


# The miners carry the pack to the yard: no more steps until they are back at the rock (plan() sets "working" again).
func _to_yard(job: Dictionary) -> void:
	job["deliver"] = true
	job["state"] = "claimed"


# A full pack goes on foot (or on the miner's hand cart: _pack_size) to the yard, or, once the town's wagon runs (_wagon_runs), to the area's
# drop-off site (_drop_for) for the wagon. plan() lays it there on arrival (_deliver). No site anywhere: the yard.
func _pack_off(t: Dictionary, job: Dictionary) -> void:
	_to_yard(job)
	var d: Dictionary = _drop_for(t, job) if _wagon_runs(t) else {}

	if d.is_empty():
		job.erase("deliver_to")
	else:
		job["deliver_to"] = int(d["id"])


# The miners build when the digs are backed up (Dave 20 Dec 2026: "If they get say three days worth of material backed up they should switch to
# building town buildings"): more than miners_build.backlog_days of the wagon's day (its last day's kilograms, else day_kg) piled at the digs,
# and a town building to build: the miners take the build orders. Below resume_days they mine again.
func _miners_switch(t: Dictionary) -> void:
	var mc: Dictionary = cfg.get("miners_build", {})

	if not _wagon_runs(t):
		t.erase("miners_build")
		return

	var piled: float = 0.0

	for d in t.get("drops", []):
		piled += _drop_kg(d)

	var day_kg: float = maxf(float(t.get("haul_day_kg", mc.get("day_kg", 1200.0))), 100.0)
	var building: bool = t.get("jobs", []).any(func(j): return str(j.get("kind", "")) == "build" and str(j.get("state", "")) != "done")
	var was: bool = bool(t.get("miners_build", false))
	var now_on: bool = building and (piled > day_kg * float(mc.get("backlog_days", 3.0)) or (was and piled > day_kg * float(mc.get("resume_days", 1.0))))

	if now_on != was:
		t["miners_build"] = now_on
		_dirty = true
		_log(t, "the digs hold %d kg (%.1f days of hauling): the miners %s" % [int(piled), piled / day_kg, "build the town's buildings" if now_on else "go back to mining"])


func _wagon_runs(t: Dictionary) -> bool:
	return (t.get("works", []) as Array).has("wagon") and int(t.get("horses", 0)) > 0 and _has_role(t, "carter")


# The carter's plan (Dave 20 Dec 2026: "one worker who can drive a horse and waggon out to the dig site and then he can fill his waggon with a
# mix of resources to haul back to town"). He walks to the wagon; then he leads it (the horse in front, the wagon behind: crew_wagon_follow) to
# the dig with the most goods piled, fills it with a mix up to works.wagon.load_kg, drives it to the yard and lays the load on the goods piles.
# Too little piled (min_kg): the wagon waits at home. The load rides in the order, not in the wagon's own store (thread pick, open to Dave).
func _drive(t: Dictionary, npc: Dictionary, job: Dictionary) -> Dictionary:
	var wc: Dictionary = cfg.get("works", {}).get("wagon", {})
	var w: Dictionary = t["wagon"]
	var wid: int = _vehicle_live(t, "wagon")
	var cart: Vector3 = items.crew_item_pos(wid) if wid >= 0 else Vector3.INF
	var me: Vector3 = npc["pos"]

	if cart == Vector3.INF:
		(t["works"] as Array).erase("wagon")
		t["wagon"] = {"state": "site"}   # taken down: Pax plans a new one
		job["state"] = "done"
		_dirty = true
		_log(t, "the wagon is gone; Pax plans a new one")
		return {"work": false}

	var horse: int = items.crew_horse(int(w.get("horse", 0)), str(wc.get("horse_sp", "horse")), wid, str(t["id"]))

	if horse != int(w.get("horse", 0)):
		w["horse"] = horse
		_dirty = true

	var gap: float = Vector2(cart.x - me.x, cart.z - me.z).length()

	if gap > float(wc.get("lost_m", 20.0)):
		job.erase("hitched")   # the wagon left behind

	if not bool(job.get("hitched", false)):
		if gap > float(wc.get("hitch_m", 4.8)) + float(wc.get("reach_m", 2.5)):
			return {"goal": _via_road(staff.get(str(npc["id"]), {}), npc, cart), "mps": 1.6}   # he walks up to the wagon first (the morning): it never comes to him (no teleporting or sliding)

		job["hitched"] = true

	items.crew_wagon_follow(wid, me, horse, maxf(float(wc.get("follow_step_m", 4.0)), float(wc.get("drive_mps", 1.6)) * 2.5))   # up behind him, at most follow_step_m a step (Lane A #2718: with no player near he steps 3.2 m every 2 s)
	var moved: Vector3 = items.crew_item_pos(wid)

	if moved != Vector3.INF:
		w["pos"] = [snappedf(moved.x, 0.1), snappedf(moved.y, 0.1), snappedf(moved.z, 0.1)]   # where to look for it after a restart (_vehicle_live)
	var cargo: Dictionary = job.get("cargo", {})
	var dest: Vector2
	var d: Dictionary = {}
	var at_lane: bool = false

	if bool(job.get("full", false)):
		dest = _yard_unload_spot(t["yard"])

		if caravan.step(t, job, cart):
			return {"work": false}   # bandits stop the wagon on its way home (town_caravan.gd)
	else:
		d = _drop_of(t, int(job.get("site", 0)))

		if d.is_empty():
			d = _drop_to_fetch(t)

			if not d.is_empty():
				job["site"] = int(d["id"])

		if d.is_empty():
			if not cargo.is_empty():
				job["full"] = true   # no site left to fill it at: home with what it holds
				return {"work": true}

			var y: Dictionary = t["yard"]
			dest = Vector2(float(w["home"][0]), float(w["home"][1])) + Vector2.from_angle(float(y["dir"])) * float(wc.get("hitch_m", 4.8))   # the wagon stands at home
		else:
			var k: int = _drop_reserve(d, wid)   # a loading spot held before it drives in; both held: it waits on the road shoulder

			if k < 0:
				at_lane = true
				dest = Vector2(float(d["lane"][0]), float(d["lane"][1]))
			else:
				dest = Vector2(float(d["spots"][k][0]), float(d["spots"][k][1]))

			var home: Vector2 = Vector2(float(w["home"][0]), float(w["home"][1]))

			if cargo.is_empty() and Vector2(cart.x, cart.z).distance_to(home) <= 30.0 and caravan.hold(t, Vector2(float(d["lane"][0]), float(d["lane"][1])), home, cart):
				return {"work": false}   # a watched trip: the carter waits at the yard for a guard (town_caravan.gd)

	if Vector2(dest.x - me.x, dest.y - me.z).length() > float(wc.get("reach_m", 2.5)):
		if _wagon_yields(t, job, wid, cart, dest):
			return {"work": false}   # another wagon close ahead, with the right of way: he holds the horse

		var next: Vector3 = _via_road(staff.get(str(npc["id"]), {}), npc, _v3(dest))   # the road's next point first, so the loop faces where it really goes (review #2795)
		var way: Vector2 = _loop_way(_wagon_loops(t), Vector2(me.x, me.z), Vector2(next.x, next.z), float(wc.get("loop_step_m", 8.0)))   # round the loop one way, never across it
		return {"goal": _v3(way), "mps": float(wc.get("drive_mps", 1.6))}

	if bool(job.get("full", false)):
		_log(t, "the carter is at the yard; the wagon is %.1f m behind him" % gap)   # live proof that the wagon came along (#2785)
		caravan.home(t, job)   # the guards are paid by the trip's end, before the load is counted
		_wagon_unload(t, job)
		job.erase("full")
		job.erase("site")
		return {"work": true}

	if d.is_empty() or at_lane:
		return {"work": false}   # nothing to fetch, or waiting for a loading spot: he waits by the wagon

	if _wagon_load(t, job, d) or not _drop_fed(t, d):
		job["full"] = true   # full (or the site gets no more): it leaves, and its loading spot is free
		job.erase("waiting")
		_drop_release(d, wid)
		_log(t, "the carter leaves drop-off site %d, the wagon %.1f m behind him: %s" % [int(d["id"]), gap, ", ".join((job["cargo"] as Dictionary).keys().map(func(kk): return "%d %s" % [int(job["cargo"][kk]), items.town_item_id(int(kk))]))])
		return {"work": true}

	if not bool(job.get("waiting", false)):
		job["waiting"] = true   # once a load: the town log says why the wagon stands (#2785: the run ended while he waited, and no line said so)
		_log(t, "the carter waits at drop-off site %d for a full load, the wagon %.1f m behind him" % [int(d["id"]), gap])

	return {"work": false}   # he waits at the spot until the wagon is full (Dave 21 Dec 2026: "he would show up and wait")


# The wagon loops (Dave's staging design, 21 Dec 2026: one-way traffic): the yard's and each drop-off site's, [centre, radius].
func _wagon_loops(t: Dictionary) -> Array:
	var out: Array = []

	if t.has("yard"):
		out.append([Vector2(float(t["yard"]["x"]), float(t["yard"]["z"])), float(cfg.get("yard", {}).get("loop_r", 14.0))])

	for d in t.get("drops", []):
		out.append([Vector2(float(d["x"]), float(d["z"])), float(d["r"])])

	return out


# The wagon's next point on its way from `at` to `dest` with one-way loops: a goal on (or in) a loop is reached on the loop's ring, entered at
# the ring point nearest the wagon and driven round counter-clockwise (angle up) ahead_m at a time; a wagon on a ring with its goal elsewhere
# drives round until it faces the goal, then leaves. Anything else: straight to dest.
static func _loop_way(loops: Array, at: Vector2, dest: Vector2, ahead_m: float) -> Vector2:
	for loop in loops:   # on a ring first: it drives round it (to its goal on it, or out toward a goal elsewhere)
		var c: Vector2 = loop[0]
		var r: float = float(loop[1])

		if absf(at.distance_to(c) - r) > 2.0:   # 2 m: a wagon passing in the road's right lane (r + 4 - 1 m) is not pulled in (review #2795)
			continue

		var left: float = fposmod((dest - c).angle() - (at - c).angle(), TAU)   # how far round to go, one way
		var step: float = ahead_m / maxf(r, 1.0)

		if left <= step or TAU - left <= 0.05:
			return dest   # facing the goal: to it (on the ring), or out of the loop toward it

		return c + Vector2.from_angle((at - c).angle() + step) * (r / cos(minf(step, 1.0)))   # on the ring's tangent: the wagon settles on r, never spirals in (review #2795)

	for loop in loops:   # a goal on or in a loop: in at the ring point nearest the wagon
		var c: Vector2 = loop[0]
		var r: float = float(loop[1])

		if dest.distance_to(c) <= r + 1.0 and at.distance_to(c) > r + 2.0:
			return c + (at - c).normalized() * r

	return dest   # elsewhere, or inside a loop already (a site's piles, the yard's middle): straight on


# A town vehicle's world id now (works "wagon" or "handcart"). World ids are given again at each server start (in the saved rows' order), so
# after a restart the saved id names another item or none (Lane A #2785: "the wagon is gone" after each restart, and the town built a new
# one). The town's own vehicle of that kind is found again near where it last stood (works.<w>.refind_m); -1: the town has none there.
func _vehicle_live(t: Dictionary, w: String) -> int:
	var wd: Dictionary = t[w]
	var wc: Dictionary = cfg.get("works", {}).get(w, {})
	var old: int = int(wd.get("id", 0))
	var last: Array = wd.get("pos", wd.get("home", []))
	var near: Vector3 = Vector3(float(last[0]), float(last[1]), float(last[2])) if last.size() == 3 else (_v3(Vector2(float(last[0]), float(last[1]))) if last.size() == 2 else Vector3(float(t["x"]), 0.0, float(t["z"])))
	var live: int = items.crew_refind(old, _vehicle_kind(w, wc), str(t["id"]), near, float(wc.get("refind_m", 400.0)), 1)   # a standing vehicle, never a left-over site of one

	if live >= 0 and live != old:
		wd["id"] = live
		_dirty = true
		_log(t, "the town's %s found again after a restart (world id %d, was %d)" % [w, live, old])

		for d in t.get("drops", []):
			_drop_release(d, old)   # the loading spots it held under its old id are free (the wagon holds one again as it drives in)

	return live


func _vehicle_kind(w: String, wc: Dictionary) -> String:
	var kind: String = items.crew_bp_kind(str(wc.get("bp", w)))
	return kind if kind != "" else str(wc.get("bp", w))


# A works site's kind and place, kept when the site is laid (its id is new then): _site_live finds it again after a restart.
func _mark_site(job: Dictionary) -> void:
	var site: int = int(job["site"])
	var kind: String = items.crew_item_kind(site)

	if kind != "":
		var p: Vector3 = items.crew_item_pos(site)
		job["site_kind"] = kind
		job["site_pos"] = [snappedf(p.x, 0.1), snappedf(p.y, 0.1), snappedf(p.z, 0.1)]


# A works site's world id now (as _vehicle_live): the town's own piece of the site's kind within works_refind_m of its place. A site laid before
# its kind was kept (an older save): the kind from the works' blueprint, the place where Pax laid it (the sawmill's site_at, a yard work's home,
# a station's spot), never from the old id, which may name another item. Shortcut: a plan building's sites (job "sites") are not found again.
func _site_live(t: Dictionary, job: Dictionary, w: String) -> int:
	var site: int = int(job["site"])

	if job.has("sites"):
		return site

	if not job.has("site_kind"):
		var wc: Dictionary = cfg.get("works", {}).get(w, {})
		var kind: String = items.crew_bp_kind(str(wc.get("bp", int(wc.get("bp_n", 0)))))
		var wd: Dictionary = t.get(w, {}) if t.get(w) is Dictionary else {}
		var spot: Array = wd.get("site_at", wd.get("home", wd.get("spot", [])))

		if kind == "" or spot.size() < 2:
			return site

		var g: Vector3 = _v3(Vector2(float(spot[0]), float(spot[1])))
		job["site_kind"] = kind
		job["site_pos"] = [g.x, g.y, g.z]

	var sp: Array = job["site_pos"]
	var live: int = items.crew_refind(site, str(job["site_kind"]), str(t["id"]), Vector3(float(sp[0]), float(sp[1]), float(sp[2])), float(cfg.get("works_refind_m", 2.0)))

	if live < 0 or live == site:
		return site

	job["site"] = live

	if t.get(w) is Dictionary and int(t[w].get("id", -1)) == site:
		t[w]["id"] = live

	_dirty = true
	_log(t, "%s: its site found again after a restart (world id %d, was %d)" % [str(job.get("name", w)), live, site])
	return live


# Traffic between the town's wagons (coordinator 21 Dec 2026, from Dave's many-wagons design): a wagon keeps works.wagon.gap_m from any other
# wagon ahead of it on its way (within 60 degrees of its heading). Right of way: a full wagon (leaving a site) goes first; between two alike,
# the one with the lower item id. The other waits where it is. Each wagon is a "wagon" order with its own "wid" (the first: t["wagon"]["id"]).
func _wagon_yields(t: Dictionary, job: Dictionary, wid: int, at: Vector3, dest: Vector2) -> bool:
	var heading: Vector2 = (dest - Vector2(at.x, at.z)).normalized()
	var gap: float = float(cfg.get("works", {}).get("wagon", {}).get("gap_m", 8.0))
	var full: bool = bool(job.get("full", false))

	for other in t.get("jobs", []):
		if str(other.get("kind", "")) != "wagon" or other == job:
			continue

		var oid: int = int(other.get("wid", t.get("wagon", {}).get("id", 0)))

		if oid == wid or oid == 0:
			continue

		var op: Vector3 = items.crew_item_pos(oid)

		if op == Vector3.INF:
			continue

		var to: Vector2 = Vector2(op.x - at.x, op.z - at.z)

		if to.length() > gap or to.length() < 0.01 or heading.dot(to.normalized()) < 0.5:
			continue   # not close, or not ahead on its way

		var o_full: bool = bool(other.get("full", false))

		if o_full != full:
			return o_full   # the full one goes first

		if oid < wid:
			return true

	return false


# The site the wagon goes to: the one with the most kilograms piled, else the site of the first mine order still open (the driver does not know
# how much there will be: he shows up and waits). A site whose loop the workers have not made yet is not used. {} none.
func _drop_to_fetch(t: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var best_kg: float = 0.0

	for d in t.get("drops", []):
		if not _done(t, "%s_drop%d" % [t["id"], int(d["id"])]):
			continue

		var kg: float = _drop_kg(d)

		if kg > best_kg:
			best_kg = kg
			best = d

	if not best.is_empty():
		return best

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) in ["mine", "shaft", "pit"] and str(job.get("state", "")) != "done":
			var d: Dictionary = _drop_for(t, job)

			if not d.is_empty() and _done(t, "%s_drop%d" % [t["id"], int(d["id"])]):
				return d

	return {}


# A loading spot of the site held for wagon `wid` (its own, else a free one); -1: both held by other wagons (it waits in the lane; on the road
# _wagon_yields keeps the gap and the right of way).
static func _drop_reserve(d: Dictionary, wid: int) -> int:
	var res: Dictionary = d.get("res", {})

	for k in (d["spots"] as Array).size():
		if int(res.get(str(k), 0)) == wid:
			return k

	for k in (d["spots"] as Array).size():
		if not res.has(str(k)):
			res[str(k)] = wid
			d["res"] = res
			return k

	return -1


static func _drop_release(d: Dictionary, wid: int) -> void:
	var res: Dictionary = d.get("res", {})

	for key in res.keys():
		if int(res[key]) == wid:
			res.erase(key)


# A mine order still open puts goods on this site.
func _drop_fed(t: Dictionary, d: Dictionary) -> bool:
	for job in t.get("jobs", []):
		if str(job.get("kind", "")) in ["mine", "shaft", "pit"] and str(job.get("state", "")) != "done" and int(_drop_for(t, job).get("id", -1)) == int(d["id"]):
			return true

	return false


# The driver loads with the wagon's autoload, one material a load (Dave 21 Dec 2026: "its ok to have 100% stone as long as the next is 100%
# copper then iron, then tin, etc. if there is not enough of one thing then they must fill it up with another. the wagon must always be empty
# when arriving and full when leaving"): the load starts with the material after the last load's (works.wagon.rotation; "misc" is every other
# item), and is filled up with the next ones. True when full (less than full_share of load_kg left).
func _wagon_load(t: Dictionary, job: Dictionary, d: Dictionary) -> bool:
	var wc: Dictionary = cfg.get("works", {}).get("wagon", {})
	var rot: Array = wc.get("rotation", ["stone", "copper_ore", "iron_ore", "tin_ore", "misc"])
	var cargo: Dictionary = job.get("cargo", {})
	var load_kg: float = float(wc.get("load_kg", 300.0))
	var room: float = load_kg

	for kind in cargo:
		room -= float(cargo[kind]) * items.crew_item_kg(items.town_item_id(int(kind)))

	var start: int = int(t["wagon"].get("next_mat", 0)) % rot.size()
	var held: Dictionary = d["held"]

	for step in rot.size():
		var m: int = (start + step) % rot.size()

		for kind in held.keys():
			var id_s: String = items.town_item_id(int(kind))

			if (id_s if rot.has(id_s) else "misc") != str(rot[m]):
				continue

			var kg: float = maxf(items.crew_item_kg(id_s), 0.01)
			var n: int = mini(int(held[kind]), floori(room / kg))

			if n <= 0:
				continue

			var pile: int = items.crew_pile_find(int(d["piles"].get(kind, -1)), _v3(_drop_pile_spot(d, (d["slots"] as Array).find(kind))), int(kind), str(t["id"]))
			var got: int = int(items.crew_pile_take(pile, str(t["id"]), n)[1]) if pile >= 0 else 0
			held[kind] = int(held[kind]) - got if got >= n else 0   # short: the pile is gone or a player took some

			if got > 0:
				d["piles"][kind] = pile
				cargo[kind] = int(cargo.get(kind, 0)) + got
				room -= float(got) * kg

				if not job.has("first_mat"):
					job["first_mat"] = m
					t["wagon"]["next_mat"] = m + 1   # the next load starts with the next material

	job["cargo"] = cargo
	_dirty = true
	return room < load_kg * float(wc.get("full_share", 0.05))


# The wagon's load onto the yard's goods piles.
func _wagon_unload(t: Dictionary, job: Dictionary) -> void:
	var cargo: Dictionary = job["cargo"]
	var n: int = 0

	var kg: float = 0.0

	for kind in cargo:
		_yard_goods(t, str(kind), int(cargo[kind]))
		n += int(cargo[kind])
		kg += float(cargo[kind]) * items.crew_item_kg(items.town_item_id(int(kind)))

	var today: int = _day(_now())

	if int(t.get("haul_day", -1)) != today:   # a new day: yesterday's kilograms are the wagon's day (_miners_switch)
		if int(t.get("haul_day", -1)) >= 0:
			t["haul_day_kg"] = float(t.get("hauled_kg", 0.0))

		t["haul_day"] = today
		t["hauled_kg"] = 0.0

	t["hauled_kg"] = float(t.get("hauled_kg", 0.0)) + kg

	t["wagon_loads"] = int(t.get("wagon_loads", 0)) + 1
	job["cargo"] = {}
	job.erase("first_mat")
	_dirty = true
	_log(t, "the wagon brought %d goods to the yard (load %d)" % [n, int(t["wagon_loads"])])


# A miner at the yard lays the pack on the yard's goods piles, one pile per item in a row along the yard's near end.
func _deliver(t: Dictionary, job: Dictionary) -> void:
	if str(job.get("kind", "")) == "cart":
		_unload(t, job)
		return

	if str(job.get("kind", "")) == "farm" and not _farm_holder(job).is_empty():
		_farm_sell(t, job)   # the farmer sells his harvest to the town (T3b)
		return

	var said: Array = []
	var d: Dictionary = _drop_of(t, int(job.get("deliver_to", 0)))

	if not d.is_empty():
		said = _drop_goods(t, d, job.get("pack", {}))
	else:
		for kind in job.get("pack", {}):
			_yard_goods(t, str(kind), int(job["pack"][kind]))
			said.append("%d %s" % [int(job["pack"][kind]), items.town_item_id(int(kind))])

	job["pack"] = {}
	job["deliver"] = false
	job.erase("deliver_to")
	_dirty = true
	_log(t, "%s: %s to %s" % [str(job.get("name", "mining")), ", ".join(said), "the yard" if d.is_empty() else "drop-off site %d" % int(d["id"])])

	if job.has("phase_next"):   # a logger's litter or left-over seeds: the section's next step
		var next: String = str(job["phase_next"])
		job.erase("phase_next")

		if next == "rest":
			_rest(t, job)
		else:
			job["phase"] = next


# Lays `count` of item number `kind` (a string) on the yard's goods pile of that kind (one pile per item along the yard's near end).
func _yard_goods(t: Dictionary, kind: String, count: int) -> void:
	var y: Dictionary = t["yard"]
	var piles: Dictionary = y.get("piles", {})
	var goods: Array = y.get("goods", [])

	if not goods.has(kind):
		goods.append(kind)

	piles[kind] = items.crew_pile_goods(int(piles.get(kind, -1)), _goods_spot(y, goods.find(kind)), int(kind), count, str(t["id"]))
	t["goods_piled"] = int(t.get("goods_piled", 0)) + count
	y["piles"] = piles
	y["goods"] = goods
	_wake_smith(t)


# --- The warehouse, part 2 (Dave 20 Dec 2026: crates inside, a warehouse manager sorts the goods into the proper crates; coordinator 20 Dec:
# small goods in crates, logs and bulk outside). Thread picks, open to Dave: the keeper (wage 30) moves up to keeper_a_hour units a game
# hour on his shift from the yard's goods piles into the crates, one kind a crate, each kind up to keep_ore (the stock the town keeps; the
# rest stays on the yard for Tom to sell); bulk goods (works.warehouse.bulk) and logs stay on the yard. The town's stock reads the crates
# first (_yard_take, _yard_count, _build_take). The wagon still unloads at the yard (it carries only bulk dig goods).

func _crate_ids(t: Dictionary, bp: int) -> Array:
	if not (t.get("works", []) as Array).has("warehouse"):
		return []

	var wh: Dictionary = t.get("warehouse", {})

	if not wh.has("keep") and wh.has("home"):   # a warehouse laid out before the kept list (#2733): look once round its anchor
		var at: Vector3 = _v3(Vector2(float(wh["home"][0]), float(wh["home"][1])))
		var wc: Dictionary = cfg.get("works", {}).get("warehouse", {})
		var r: float = float(wc.get("find_m", 25.0))
		var lot: Rect2 = Rect2(at.x - r, at.z - r, r * 2.0, r * 2.0)

		for job in t.get("jobs", []):   # Lane A #2735: the search found the town hall's desk 7.4 m away; only the warehouse's own lot counts
			if str(job.get("id", "")).begins_with("%s_warehouse_lot" % t["id"]) and job.has("rect"):
				lot = _lot_box(job["rect"])

		wh["keep"] = {str(int(wc.get("crate_bp", 234))): _ids_in(items.crew_find_kind(at, r, "warehouse_crate"), lot), str(int(wc.get("desk_bp", 235))): _ids_in(items.crew_find_kind(at, r, "warehouse_desk"), lot)}
		_dirty = true

	return wh.get("keep", {}).get(str(bp), [])


func _ids_in(ids: Array, box: Rect2) -> Array:
	var out: Array = []

	for id in ids:
		var p: Vector3 = items.crew_item_pos(int(id))

		if box.has_point(Vector2(p.x, p.z)):
			out.append(int(id))

	return out


func _desk_at(t: Dictionary) -> Vector3:
	for id in _crate_ids(t, int(cfg.get("works", {}).get("warehouse", {}).get("desk_bp", 235))):
		var at: Vector3 = items.crew_item_pos(int(id))

		if at != Vector3.INF:
			return at + Vector3(0.0, 0.0, 1.0)   # beside it (thread pick)

	return Vector3.INF


# The crate that holds item (one kind a crate), a free one when `make`; -1 none.
func _crate_of(t: Dictionary, item: String, make: bool) -> int:
	var crates: Dictionary = t.get("crates", {})

	if crates.has(item) and items.crew_store_count(int(crates[item]), item) >= 0:
		return int(crates[item])

	if not make:
		return -1

	var used: Array = crates.values()

	for id in _crate_ids(t, int(cfg.get("works", {}).get("warehouse", {}).get("crate_bp", 234))):
		if not used.has(int(id)) and items.crew_store_count(int(id), item) >= 0:
			crates[item] = int(id)
			t["crates"] = crates
			return int(id)

	return -1


func _crate_count(t: Dictionary, item: String) -> int:
	var id: int = _crate_of(t, item, false) if t.has("crates") else -1
	return maxi(items.crew_store_count(id, item), 0) if id >= 0 else 0


func _crate_take(t: Dictionary, item: String, n: int) -> int:
	var id: int = _crate_of(t, item, false) if t.has("crates") and n > 0 else -1
	return items.crew_store_take(id, item, n) if id >= 0 else 0


# --- The keeper sells (Dave 22 Dec 2026: "players may not take stuff from town stores. they may talk to The warehouse manager if they want to buy
# stuff"; "he will have a complete list of whats in the warehouse with prices"). His list is every good in the crates and on the yard's goods
# piles; logs stay Tom's to sell. Thread pick, open to Dave: he sells only what is over the stock the town keeps for its own works (_keep_ore,
# and at least works.warehouse.sell_keep of every good: stone, lumber, charcoal), so a player's buy never stops a build or the smith
# (R-NPC-TOWN-GROWTH). Price: the trader rules at supply 1.0 (ServerTrade); the coin goes
# into the town's funds.

# {item id: units for sale} of the keeper's town; every good it holds is listed, at 0 when the town keeps all of it.
func keeper_stock(npc_id: String) -> Dictionary:
	var out: Dictionary = {}
	var t: Dictionary = town_of(str(staff.get(npc_id, {}).get("town", "")))

	if t.is_empty():
		return out

	var kinds: Array = (t.get("crates", {}) as Dictionary).keys()
	var floor_keep: int = int(cfg.get("works", {}).get("warehouse", {}).get("sell_keep", 50))

	for kind in t.get("yard", {}).get("goods", []):
		kinds.append(items.town_item_id(int(kind)))

	for item in (t.get("camp_piles", {}) as Dictionary).keys():
		kinds.append(str(item))   # the piles by the camp fire too (Dave 25 Dec 2026: apples there he could not buy)

	for item in kinds:
		if str(item) != "" and not out.has(str(item)):
			out[str(item)] = maxi(_yard_count(t, str(item)) + _camp_has(t, str(item)) - maxi(_keep_ore(t, str(item)), floor_keep), 0)

	return out


# --- The Store Master buys (Dave 25 Dec 2026: "players can buy and sell stuff to him also"). Thread picks, open to Dave: he buys the town's
# ground goods (quota.gather) and the forage foods (works.warehouse.buys overrides), each only up to the town's quota for it (t.inventory),
# else works.warehouse.buy_keep, counting the piles and crates now; he pays from the funds over buy_reserve_days of wages, at the trader's
# buy price (ServerTrade: never over max_buy, so no loop with his sale price). The goods go onto the yard's goods pile of that kind (the
# camp piles before the yard is done). shortcut: the goods appear on the pile; nobody carries them from his stand. ---

# {item id: units he buys now}.
func keeper_wants(npc_id: String) -> Dictionary:
	var out: Dictionary = {}
	var t: Dictionary = town_of(str(staff.get(npc_id, {}).get("town", "")))

	if t.is_empty():
		return out

	var wc: Dictionary = cfg.get("works", {}).get("warehouse", {})
	var kinds: Array = wc.get("buys", (cfg.get("quota", {}).get("gather", []) as Array) + (cfg.get("forage", {}).get("foods", []) as Array))
	var inv: Dictionary = t.get("inventory", {})

	for item in kinds:
		var row: Array = inv.get(str(item), [])
		var want: int = int(row[1]) if row.size() >= 2 and int(row[1]) > 0 else int(wc.get("buy_keep", 100))
		out[str(item)] = maxi(want - _yard_count(t, str(item)) - _camp_has(t, str(item)), 0)

	return out


# The copper he may spend: the funds over buy_reserve_days of wages.
func keeper_till(npc_id: String) -> int:
	var t: Dictionary = town_of(str(staff.get(npc_id, {}).get("town", "")))

	if t.is_empty():
		return 0

	return maxi(int(t.get("funds_copper", 0)) - _wages_a_day(t) * int(cfg.get("works", {}).get("warehouse", {}).get("buy_reserve_days", 3)), 0)


func keeper_bought(npc_id: String, item: String, n: int, copper: int) -> void:
	var t: Dictionary = town_of(str(staff.get(npc_id, {}).get("town", "")))

	if t.is_empty() or n <= 0:
		return

	t["funds_copper"] = int(t.get("funds_copper", 0)) - copper

	if t.has("yard") and _yard_done(t):
		_yard_goods(t, str(items.town_item_number(item)), n)
	else:
		_camp_put(t, item, n)

	_log(t, "%s bought %d %s from a player for %d copper." % [str(staff[npc_id].get("name", "the Store Master")), n, item.replace("_", " "), copper])
	_dirty = true


# His answer to "Where are the town's goods?": each place and what lies there, with the way from him.
func keeper_where(npc_id: String) -> String:
	var t: Dictionary = town_of(str(staff.get(npc_id, {}).get("town", "")))

	if t.is_empty() or items == null:
		return "I have nothing to keep yet."

	var me: Vector3 = stand_spot(staff[npc_id])
	var parts: Array = []
	var yard: Array = []

	for kind in t.get("yard", {}).get("goods", []):
		var item: String = items.town_item_id(int(kind))
		var n: int = _pile_count(t, item)

		if n > 0:
			yard.append("%d %s" % [n, item.replace("_", " ")])

	if not yard.is_empty():
		parts.append("On the work yard's goods piles, %s: %s." % [_way_words(me, _v3(Vector2(float(t["yard"]["x"]), float(t["yard"]["z"])))), ", ".join(yard)])

	var camp: Array = []

	for item in (t.get("camp_piles", {}) as Dictionary).keys():
		if _camp_has(t, str(item)) > 0:
			camp.append("%d %s" % [_camp_has(t, str(item)), str(item).replace("_", " ")])

	if not camp.is_empty():
		parts.append("By the camp fire, %s: %s." % [_way_words(me, _camp_pile_spot(t, str((t["camp_piles"] as Dictionary).keys()[0]))), ", ".join(camp)])

	var crates: Array = []

	for item in (t.get("crates", {}) as Dictionary).keys():
		if _crate_count(t, str(item)) > 0:
			crates.append("%d %s" % [_crate_count(t, str(item)), str(item).replace("_", " ")])

	if not crates.is_empty():
		parts.append("In the warehouse crates: %s." % ", ".join(crates))

	return "The town holds nothing yet." if parts.is_empty() else " ".join(parts)


# "40 m north-east of here", or "right here" within 5 m.
func _way_words(from: Vector3, to: Vector3) -> String:
	var d: Vector2 = Vector2(to.x - from.x, to.z - from.z)

	if d.length() < 5.0:
		return "right here"

	var names: Array = ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]   # +z is south (Godot: -z north)
	return "%d m %s of here" % [int(round(d.length())), names[posmod(int(round(d.angle() / (PI / 4.0))), 8)]]


func keeper_take(npc_id: String, item: String, n: int) -> int:
	var t: Dictionary = town_of(str(staff.get(npc_id, {}).get("town", "")))

	if t.is_empty():
		return 0

	var want: int = mini(n, int(keeper_stock(npc_id).get(item, 0)))
	var got: int = _yard_take(t, item, want)
	got += _camp_take(t, item, want - got)   # then the camp piles

	if got > 0:
		_dirty = true

	return got


func keeper_paid(npc_id: String, copper: int) -> void:
	var t: Dictionary = town_of(str(staff.get(npc_id, {}).get("town", "")))

	if t.is_empty() or copper <= 0:
		return

	t["funds_copper"] = int(t.get("funds_copper", 0)) + copper
	_log(t, "%s sold town goods to a player for %d copper." % [str(staff[npc_id].get("name", "the keeper")), copper])
	_dirty = true


# One game hour of the keeper's sorting (on his shift, paid today).
func _keep_warehouse(t: Dictionary) -> void:
	var wc: Dictionary = cfg.get("works", {}).get("warehouse", {})
	var hour: int = floori(_now() / 3600.0)

	if int(t.get("keeper_hour", -1)) == hour or not on_shift(_now(), t):
		return

	var keeper: String = ""

	for id in t["staff"]:
		if str(staff.get(str(id), {}).get("role", "")) == "keeper" and _working_today(staff.get(str(id), {})) and not family.on_leave(staff.get(str(id), {})) and not (npcs != null and float((npcs.npcs as Dictionary).get(str(id), {}).get("out_s", 0.0)) > 0.0):
			keeper = str(id)   # a knocked-out keeper sorts nothing until he wakes

	if keeper == "":
		return

	t["keeper_hour"] = hour
	var left: int = int(wc.get("keeper_a_hour", 200))
	var moved: Array = []

	for kind in t.get("yard", {}).get("goods", []):
		var item: String = items.town_item_id(int(kind))

		if left <= 0 or (wc.get("bulk", []) as Array).has(item):
			continue

		var want: int = mini(left, int(cfg.get("keep_ore", 200)) - _crate_count(t, item))
		var crate: int = _crate_of(t, item, want > 0 and _pile_count(t, item) > 0)

		if want <= 0 or crate < 0:
			continue

		var got: int = _pile_take(t, item, want)
		var put: int = items.crew_store_add(crate, item, got) if got > 0 else 0

		if got > put:
			_yard_goods(t, str(int(kind)), got - put)   # the crate is full: back on the pile

		if put > 0:
			left -= put
			moved.append("%d %s" % [put, item])

	if not moved.is_empty():
		_log(t, "%s put %s in the warehouse crates" % [str(staff[keeper].get("name", "")), ", ".join(moved)])
		_dirty = true


# Something came onto the yard's piles (ore, a log, goods): a smith who waits for the day tries again (Lane A #2726: ore that came after he
# had waited sat until the next morning).
func _wake_smith(t: Dictionary) -> void:   # and the build orders (Lane A #2728: the inn waited a day for metal windows already on the yard)
	for job in t.get("jobs", []):
		if str(job.get("kind", "")) in ["smith", "build"]:
			job.erase("blocked_day")


# The slot of item number `num` on the yard's goods end: its pile's, else the next free one.
static func _goods_slot(y: Dictionary, num: String) -> int:
	var goods: Array = y.get("goods", [])
	return goods.find(num) if goods.has(num) else goods.size()


# Goods pile slot k along the yard's near end (the logs are at the far end), 4 m apart.
func _goods_spot(y: Dictionary, k: int) -> Vector3:
	var dir: Vector2 = Vector2.from_angle(float(y["dir"]))
	return _v3(Vector2(float(y["x"]), float(y["z"])) - dir * (float(y["half_l"]) - 4.0) + dir.orthogonal() * (-float(y["half_w"]) + 4.0 + 4.0 * float(k)))


# The trees the loggers may cut (Dave 19 Dec 2026): no tree that gives fruit, nuts or other food, no magical (fantasy) tree, none standing in
# water. A species the flora table does not know stays.
func _may_cut(info: Dictionary) -> bool:
	if _flora.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FLORA_PATH)) if FileAccess.file_exists(FLORA_PATH) else null

		for e in (parsed.get("entries", []) if parsed is Dictionary else []):
			_flora[str(e.get("name", ""))] = e

	var f: Dictionary = _flora.get(str(info.get("name", "")), {})

	if f.is_empty() or bool(f.get("fantasy", false)) or (f.get("uses", []) as Array).has("food"):
		return false

	return not (water_depth.is_valid() and float(water_depth.call(info["position"])) > 0.05)


# Dave 19 Dec 2026: the loggers go out from the road to the sides "until they reach water or sand". A tree is in the strip when the ground from
# the road to it has no water and no sand (looked at every logging.look_m). strip_m is only a cap: the flora lists round a piece reach 128 m.
func _in_strip(a: Vector2, b: Vector2, p: Vector2) -> bool:
	var ab: Vector2 = b - a
	var foot: Vector2 = a + ab * clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	var look: float = float(cfg.get("logging", {}).get("look_m", 4.0))
	var stuff: Callable = items.ground_material if items != null and "ground_material" in items and (items.ground_material as Callable).is_valid() else Callable()
	var d: float = look

	while d < foot.distance_to(p):
		var at: Vector2 = foot.move_toward(p, d)

		if _wet(at) or (stuff.is_valid() and str(stuff.call(at.x, at.y)) == "sand"):
			return false

		d += look

	return true


# One logger step: the next tree down, then its logs on this piece's roadside pile on the tree's side (logging.pile_out_m from the middle
# line, one pile per log kind, each a long run along the road; a full pile or another kind starts a row further out). The piece is done after logging.empty_tries steps find no tree.
func _log_step(t: Dictionary, job: Dictionary) -> bool:
	var lc: Dictionary = cfg.get("logging", {})

	if str(job.get("phase", "fell")) == "clean":
		return _clean_step(t, job)

	if str(job.get("phase", "fell")) == "plant":
		return _plant_step(t, job)

	if job.has("carry") and bool(items.crew_log_drop(_seg(job))):
		return false   # the felled tree's logs come down: a step of its own (Lane A #2706: fell and lay took up to 103 ms)

	if job.has("carry"):
		var c: Array = job["carry"]
		job.erase("carry")
		_log_carry(t, job, Vector3(float(c[0]), float(c[1]), float(c[2])), float(c[3]))   # the last tree's logs: a step of its own
		return false

	var seg: Dictionary = _seg(job)
	var a2: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1]))
	var b2: Vector2 = Vector2(float(job["b"][0]), float(job["b"][1]))
	var may: Callable = func(info: Dictionary) -> bool: return _may_cut(info) and _in_strip(a2, b2, Vector2(info["position"].x, info["position"].z))
	var tree: Dictionary = items.crew_log_fell(seg, float(lc.get("strip_m", 120.0)), may, _blow_tool_id(job), float(lc.get("blows_a_step", 3.0)))   # his own axe, by the player's chop (NPC same rules, Dave 23 Dec 2026)

	if tree.has("listed") or tree.has("no_tool"):
		return false   # this step listed the trees round the piece, or looked at many it may not cut: the felling goes on next step

	if tree.has("chopping"):
		var at_tree: Vector3 = tree["pos"]
		job["at"] = [snappedf(at_tree.x, 0.1), snappedf(at_tree.z, 0.1)]   # he stands at the tree he chops
		job["chop"] = float(tree.get("work", 0.0))   # the work on it so far: each blow is progress for Tom's crew check (S8)
		return false

	if tree.is_empty():
		if (seg.get("chunks", {}) as Dictionary).is_empty():
			return false   # no flora chunk here is made yet (no player near): not counted, the piece waits

		job["empty"] = int(job.get("empty", 0)) + 1   # a flora chunk made later lists its trees on a later step

		if int(job["empty"]) >= int(lc.get("empty_tries", 3)):
			if bool(lc.get("cycle", false)) and int(job["felled"]) > 0:
				job["phase"] = "clean"   # the section's routine (Dave 21 Dec 2026): stumps out, the litter up, the seeds in
				_log(t, "%s: %d trees felled; the stumps and the litter next" % [job["name"], int(job["felled"])])
				return false

			return _finish(t, job, "%s done: %d trees felled" % [job["name"], int(job["felled"])])

		return false

	job["empty"] = 0
	job.erase("chop")
	job["felled"] = int(job["felled"]) + 1
	var at: Vector3 = tree["pos"]
	job["at"] = [snappedf(at.x, 0.1), snappedf(at.z, 0.1)]
	var stood: Array = job.get("stood", [])
	stood.append(job["at"])   # the replanting grid covers where the trees stood
	job["stood"] = stood
	job["carry"] = [at.x, at.y, at.z, float(tree["height"])]   # Lane A 19 Dec 2026: felling and piling in one step took up to 71 ms
	return false


# --- The loggers' section routine (Dave 21 Dec 2026: "the loggers work in sections. they cut down all the trees they are allowed to cut. then
# they remove the stumps. then they clean up all the branches sticks seeds and leaves and take them to the storage yard. then they plant the
# seeds in a tight grid. then they move to the next section. when the trees grow back they recut the first section... when there are no more
# sections Pax assigns them a new area"). A section is one log order (a road piece, both sides). Thread picks, open to Dave: the grid is
# logging.plant_grid_m (4 m) round each spot a tree stood, out of the road's clear strip; the seeds the litter held go in first, the rest go to the
# yard; the order rests until logging.regrow_days, then reopens (its haul order too). ---

# The stumps out, then the litter picked up: the tree seeds kept for the planting, the rest carried to the yard's goods piles.
func _clean_step(t: Dictionary, job: Dictionary) -> bool:
	var lc: Dictionary = cfg.get("logging", {})

	if bool(job.get("deliver", false)):
		return false   # on the way to the yard with the litter

	var rows: Array = items.crew_pick_litter(_seg(job), float(lc.get("strip_m", 120.0)), int(lc.get("litter_a_step", 4)))
	var pack: Dictionary = job.get("pack", {})
	var seeds: Dictionary = job.get("seeds", {})

	for row in rows:
		if int(row[0]) <= 0:
			continue

		var id: String = items.town_item_id(int(row[0]))

		if items.tree_seed_species(id) != "":
			seeds[id] = int(seeds.get(id, 0)) + int(row[1])
		else:
			pack[str(int(row[0]))] = int(pack.get(str(int(row[0])), 0)) + int(row[1])

	job["pack"] = pack
	job["seeds"] = seeds

	if not rows.is_empty():
		return false

	if not t.has("yard"):
		pack.clear()   # no yard to carry it to: it stays where it lay (taken off the ground already; thread pick)

	if not pack.is_empty():
		job["phase_next"] = "plant"
		_to_yard(job)   # plan() lays the pack on the goods piles on arrival
		return false

	job["phase"] = "plant"
	return false


# Up to logging.plant_a_step seeds go in on the grid round the spots the trees stood; the order rests once the seeds or the spots run out.
func _plant_step(t: Dictionary, job: Dictionary) -> bool:
	var lc: Dictionary = cfg.get("logging", {})

	if not job.has("grid"):
		job["grid"] = _plant_grid(t, job)

	var grid: Array = job["grid"]
	var seeds: Dictionary = job.get("seeds", {})
	var n: int = int(lc.get("plant_a_step", 4))

	while n > 0 and not grid.is_empty() and not seeds.is_empty():
		var kind: String = str(seeds.keys()[0])
		var p: Array = grid.pop_back()

		if items.crew_plant_tree(kind, Vector2(float(p[0]), float(p[1]))):
			job["planted"] = int(job.get("planted", 0)) + 1
			job["at"] = p

		seeds[kind] = int(seeds[kind]) - 1

		if int(seeds[kind]) <= 0:
			seeds.erase(kind)

		n -= 1

	if not grid.is_empty() and not seeds.is_empty():
		return false

	job.erase("grid")
	job.erase("stood")

	if not seeds.is_empty() and t.has("yard"):
		var pack: Dictionary = {}

		for kind in seeds:
			pack[str(items.town_item_number(kind))] = int(seeds[kind])   # the seeds left over go to the yard

		job.erase("seeds")
		job["pack"] = pack
		job["phase_next"] = "rest"
		_to_yard(job)
		return false

	return _rest(t, job)


# The section is done: it rests until its trees grow back (_routines reopens it).
func _rest(t: Dictionary, job: Dictionary) -> bool:
	var lc: Dictionary = cfg.get("logging", {})
	job.erase("seeds")
	job["phase"] = "fell"
	job["regrow_at"] = _now() + float(lc.get("regrow_days", 6.0)) * DAY_S
	_segs.erase(str(job["id"]))   # the recut lists the piece afresh (the grown planted trees too)
	return _finish(t, job, "%s done: %d trees felled, %d seeds planted; it grows back by day %d" % [job["name"], int(job["felled"]), int(job.get("planted", 0)), _day(float(job["regrow_at"]))])


# The 4 m grid spots round the spots the trees stood (logging.plant_grid_m), outside the road's clear strip and on dry, non-sand ground.
func _plant_grid(t: Dictionary, job: Dictionary) -> Array:
	var lc: Dictionary = cfg.get("logging", {})
	var g: float = float(lc.get("plant_grid_m", 4.0))
	var keep_off: float = float(lc.get("plant_off_road_m", 6.0))
	var a: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1]))
	var b: Vector2 = Vector2(float(job["b"][0]), float(job["b"][1]))
	var seen: Dictionary = {}
	var out: Array = []

	for s in job.get("stood", []):
		for i in range(-1, 2):
			for j in range(-1, 2):
				var p: Vector2 = Vector2(snappedf(float(s[0]), g) + float(i) * g, snappedf(float(s[1]), g) + float(j) * g)

				if seen.has(p):
					continue

				seen[p] = true

				if SurveyLine.offset(a, b, p).x >= keep_off and not _wet(p) and _in_strip(a, b, p) and not growth.built_up(t, p):   # never on a street, a lot or a building's lot
					out.append([p.x, p.y])

	return out


# Each morning (Dave 21 Dec 2026): the rested log orders whose trees grew back open again (their haul orders too); with no log order left to
# work, Pax gives the loggers the next main road (_more_logging). Then the miners' next area (_next_mining_area).
func _routines(t: Dictionary) -> void:
	var now: float = _now()
	var open: bool = false
	_repair_live(t)   # once, a saved town (TOWN_PLAN_REVIEW.md problem 12)
	_rerank_roads(t)
	_far_roads_later(t)
	_extend_crossing(t)
	_road_hauls(t)
	_quota_day(t)   # Tom's morning count, the quotas and the day's mode (Dave 24 Dec 2026)

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) != "log":
			continue

		if str(job["state"]) != "done":
			open = true
			continue

		if job.has("regrow_at") and now >= float(job["regrow_at"]):
			job.erase("regrow_at")
			job.erase("done")
			job["state"] = "open"
			job["felled"] = 0
			job["empty"] = 0
			job["planted"] = 0
			open = true
			_reopen_cart(t, str(job["id"]))
			_log(t, "Pax: %s has grown back; the loggers cut it again" % job["name"])

	if not open and t.has("logged_roads"):   # the logging started (plan_logging), and no order is left to work
		_more_logging(t)

	_next_mining_area(t)
	_dirty = true


func _reopen_cart(t: Dictionary, log_id: String) -> void:
	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "cart" and str(job.get("src", "")) == log_id and str(job["state"]) == "done":
			job.erase("done")
			job["state"] = "open"
			job["load"] = {}
			job["deliver"] = false


# No log order left to work: Pax plans the logging along the next main road not logged yet (Mountain Rd first, then the others in their
# order). None left: the loggers wait for the regrowth.
func _more_logging(t: Dictionary) -> void:
	var done_roads: Array = t.get("logged_roads", [])

	for road in t.get("roads", []):
		if done_roads.has(str(road["name"])):
			continue

		var before: int = (t["jobs"] as Array).size()
		_plan_logging_on(t, road, "_log_%s" % str(road["to"]))

		if bool(t.get("carting", false)):
			_add_carts(t, (t["jobs"] as Array).slice(before))

		return


# The logs of a tree felled at `at` (its height `height`) onto this piece's roadside pile on the tree's side.
func _log_carry(t: Dictionary, job: Dictionary, at: Vector3, height: float) -> void:
	var lc: Dictionary = cfg.get("logging", {})
	var a: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1]))
	var b: Vector2 = Vector2(float(job["b"][0]), float(job["b"][1]))
	var along: Vector2 = (b - a).normalized()
	var left: bool = along.orthogonal().dot(Vector2(at.x, at.z) - a) >= 0.0
	var out: Vector2 = along.orthogonal() * (1.0 if left else -1.0)
	var side: String = "L" if left else "R"
	var piles: Dictionary = job["piles"]
	var order: Array = job["pile_order"]
	var counts: Dictionary = job.get("counts", {})
	job["counts"] = counts
	var spots: Dictionary = job.get("spots", {})   # pile key -> [x, z]: the haulers find the pile again (world ids change over a restart)
	job["spots"] = spots
	var cap: int = int(lc.get("pile_logs", 200))
	var rot: float = _pile_rot(along, out)

	for row in items.crew_take_logs(at, height + float(lc.get("take_extra_m", 3.0)), int(lc.get("logs_a_tree", 60))):
		var left_n: int = int(row[1])
		_credit_value(job, items.town_item_id(int(row[0])), left_n)

		while left_n > 0:
			var n: int = 0

			while int(counts.get("%s%d_%d" % [side, int(row[0]), n], 0)) >= cap:
				n += 1   # that pile is full (about 21 m long): the next row out

			var key: String = "%s%d_%d" % [side, int(row[0]), n]

			if not order.has(key):
				order.append(key)

			var put: int = mini(left_n, cap - int(counts.get(key, 0)))
			var slot: int = order.filter(func(o): return str(o).begins_with(side)).find(key)
			var spot: Vector2 = a + along * 0.5 + out * (float(lc.get("pile_out_m", 4.5)) + float(lc.get("row_m", 4.0)) * float(slot))
			piles[key] = items.crew_pile_logs(int(piles.get(key, -1)), _v3(spot), int(row[0]), put, rot, str(t["id"]))
			spots[key] = [spot.x, spot.y]
			counts[key] = int(counts.get(key, 0)) + put
			left_n -= put
			t["logs_piled"] = int(t.get("logs_piled", 0)) + put


# A roadside pile's rot_y (lying_logs.gd: the logs' axis is (cos, -sin) in x, z; the run grows to the pile's +z, (sin, cos)): the logs lie
# across the road, pointing `out`, and the run grows along the road away from the town, so a long pile never reaches onto the road
# (Lane A 19 Dec 2026: a pile growing to +z across the road blocked it).
static func _pile_rot(along: Vector2, out: Vector2) -> float:
	var rot: float = atan2(-out.y, out.x)

	if Vector2(sin(rot), cos(rot)).dot(along) < 0.0:
		rot += PI   # the same line of logs, turned end for end: the run now grows along `along`

	return rot


# A road's way from a to b in step_m pieces: each step turns up to turn_deg either side of the straight line to take the gentlest ground
# (slope over 1 in max_slope_in counts double), never into water but at the end of a road to the water; it stops where the water starts,
# or within one step of b. At most reach_m / step_m steps.
func _route(a: Vector2, b: Vector2, to_water: bool, crossings: bool = false) -> Array:
	var rc: Dictionary = cfg.get("roads", {})
	_route_cross = []
	_detour_left = int(rc.get("detour_cells", 2000))
	var step: float = float(rc.get("step_m", 25.0))
	var out: Array = [a]
	var at: Vector2 = a
	var limit: int = int(float(cfg.get("scan", {}).get("reach_m", 2500.0)) * 1.5 / step)
	var clear: float = float(rc.get("water_clear_m", 15.0))

	for _n in limit:
		if at.distance_to(b) <= step:
			if not (to_water and _wet(b)):
				out.append(b)

			break

		var straight: float = (b - at).angle()
		var best: Vector2 = Vector2.INF
		var best_cost: float = INF
		var y0: float = float(ground_height.call(at.x, at.y)) if ground_height.is_valid() else 0.0
		var gap_at: float = _water_gap(at, clear)
		var at_shore: bool = gap_at < clear

		for k in range(-3, 4):
			var turn: float = deg_to_rad(float(rc.get("turn_deg", 30.0))) * float(k) / 3.0
			var next: Vector2 = at + Vector2.from_angle(straight + turn) * step

			if _wet(next):
				continue

			if not (to_water and next.distance_to(b) <= clear + step):
				var gap_next: float = _water_gap(next, clear)

				if gap_next < clear and (not at_shore or gap_next <= gap_at):
					continue   # Dave 24 Dec 2026: a road keeps roads.water_clear_m from the water's edge; on a shore it only moves away (review #3064); a water road's last piece to its shore excepted

			var rise: float = absf((float(ground_height.call(next.x, next.y)) if ground_height.is_valid() else 0.0) - y0) / step
			var cost: float = rise * (2.0 if rise > 1.0 / float(rc.get("max_slope_in", 8.0)) else 1.0) + absf(turn) * 0.05
			cost += next.distance_to(b) / step * 0.001   # ties go to the nearer point

			if cost < best_cost:
				best_cost = cost
				best = next

		if best == Vector2.INF:
			# Water ahead on every way. R-NPC-TOWN-ROADS (Dave 24 Dec 2026; coordinator: a bridge at every river the route cannot go round):
			# Pax looks for the best crossing (_crossing) and the road goes on past it; none (or a water road at its own shore): it ends here.
			if not crossings or (to_water and at.distance_to(b) <= step * 3.0):
				break

			# Review #3073 (Dave: Pax surveys "to help avoid river crossings"; pick: the fewest crossings): first a way round on dry ground,
			# no longer than roads.detour_x times the straight way (_detour). It goes all the way to b.
			var way_round: Array = _detour(at, b, to_water)

			if not way_round.is_empty():
				out.append_array(way_round)
				break

			if _route_cross.size() >= int(rc.get("cross_most", 6)):
				break

			var c: Dictionary = _crossing(at, b)

			if c.is_empty():
				break

			if at.distance_to(c["a"]) > 0.5:
				out.append(c["a"])

			c["k"] = out.size() - 1   # piece k (out[k] to out[k + 1]) is the crossing
			_route_cross.append(c)
			out.append(c["b"])
			at = c["b"]
			continue

		out.append(best)
		at = best

	return out


# A way round the water from `at` to `b` on dry ground (review #3073: the route with the fewest crossings wins): A* on a grid of step_m
# cells from `at` (8 neighbours, a binary heap; a cell is dry and keeps water_clear_m from the water, looked at on 8 headings; a step is dry
# every 5 m along, so a narrow stream does not slip through; the cells by `at`, and by `b` for a water road, are excepted), only inside the
# ellipse where the way is at most roads.detour_x times the straight line. One _route call looks at roads.detour_cells cells at most in
# all its searches (_detour_left: the tick's cost). A step's cost: its length, x 2 over the 1 in max_slope_in slope. The points after `at`
# up to `b`, or [] (no way round: the road crosses).
func _detour(at: Vector2, b: Vector2, to_water: bool) -> Array:
	var rc: Dictionary = cfg.get("roads", {})
	var step: float = float(rc.get("step_m", 25.0))
	var clear: float = float(rc.get("water_clear_m", 15.0))
	var most: float = at.distance_to(b) * float(rc.get("detour_x", 2.0)) + step
	var slope_most: float = 1.0 / float(rc.get("max_slope_in", 8.0))
	var ok: Dictionary = {}     # Vector2i -> bool (dry and clear of the water)
	var cost: Dictionary = {Vector2i.ZERO: 0.0}
	var came: Dictionary = {}
	var shut: Dictionary = {}   # cells taken off the heap
	var heap: Array = []        # [f, Vector2i], the lowest f first (_heap_push, _heap_pop)
	_heap_push(heap, at.distance_to(b), Vector2i.ZERO)

	while not heap.is_empty() and _detour_left > 0:
		var c: Vector2i = _heap_pop(heap)

		if shut.has(c):
			continue

		shut[c] = true
		var cp: Vector2 = at + Vector2(c) * step

		if cp.distance_to(b) <= step:
			var way: Array = [b]

			while came.has(c):
				c = came[c]

				if c != Vector2i.ZERO:
					way.push_front(at + Vector2(c) * step)

			return way

		var y0: float = float(ground_height.call(cp.x, cp.y)) if ground_height.is_valid() else 0.0

		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				var n: Vector2i = c + Vector2i(dx, dz)

				if (dx == 0 and dz == 0) or shut.has(n):
					continue

				var np: Vector2 = at + Vector2(n) * step

				if at.distance_to(np) + np.distance_to(b) > most:
					continue

				if not ok.has(n):
					_detour_left -= 1
					var free: bool = not _wet(np)
					var by_end: bool = np.distance_to(at) <= clear + step or (to_water and np.distance_to(b) <= clear + step)

					if free and not by_end:
						for k in 8:
							free = free and not _wet(np + Vector2.from_angle(TAU * float(k) / 8.0) * clear)

					ok[n] = free

				if not bool(ok[n]) or not _dry_way(cp, np):
					continue

				var seg_m: float = cp.distance_to(np)
				var rise: float = absf((float(ground_height.call(np.x, np.y)) if ground_height.is_valid() else 0.0) - y0) / seg_m
				var g: float = float(cost[c]) + seg_m * (2.0 if rise > slope_most else 1.0)

				if not cost.has(n) or g < float(cost[n]):
					cost[n] = g
					came[n] = c
					_heap_push(heap, g + np.distance_to(b), n)

	return []


# Dry every 5 m from a to b (the ends are looked at by the caller).
func _dry_way(a: Vector2, b: Vector2) -> bool:
	var n: int = maxi(ceili(a.distance_to(b) / 5.0), 1)

	for i in range(1, n):
		if _wet(a.lerp(b, float(i) / float(n))):
			return false

	return true


# A binary min-heap of [f, value] pairs in an Array (_detour).
static func _heap_push(heap: Array, f: float, v: Variant) -> void:
	heap.append([f, v])
	var i: int = heap.size() - 1

	while i > 0:
		var up: int = (i - 1) >> 1

		if float(heap[up][0]) <= f:
			break

		var tmp: Array = heap[up]
		heap[up] = heap[i]
		heap[i] = tmp
		i = up


static func _heap_pop(heap: Array) -> Variant:
	var top: Variant = heap[0][1]
	var last: Array = heap.pop_back()

	if heap.is_empty():
		return top

	heap[0] = last
	var i: int = 0

	while true:
		var l: int = i * 2 + 1
		var m: int = i

		if l < heap.size() and float(heap[l][0]) < float(heap[m][0]):
			m = l

		if l + 1 < heap.size() and float(heap[l + 1][0]) < float(heap[m][0]):
			m = l + 1

		if m == i:
			break

		var tmp: Array = heap[m]
		heap[m] = heap[i]
		heap[i] = tmp
		i = m

	return top


# The best crossing of the water ahead of `at` toward `b` (R-NPC-TOWN-ROADS: "only cross at the nearest shallowest shortest crossing"). Pax
# looks along the bank: on each heading within 90 degrees of the way to b (every 15), he walks out to the water, up to roads.cross_search_m;
# from 2 m short of it (the near bank) he tries the headings within 45 degrees of the way on to b and measures the wet span (1 m steps). A
# crossing holds a bridge: the span at most roads.cross_span_m (the 20 m deck less roads.cross_land_m of bank each side), the far bank dry for
# water_clear_m, the water no faster than the stone bridge takes. Score: span + 2 x deepest + 0.2 x the walk along the bank; lowest wins.
# {"a": near bank, "b": far bank, "span", "deep", "flow"} or {}.
func _crossing(at: Vector2, b: Vector2) -> Dictionary:
	var rc: Dictionary = cfg.get("roads", {})
	var search: float = float(rc.get("cross_search_m", 150.0))
	var span_most: float = float(rc.get("cross_span_m", 16.0))
	var land: float = float(rc.get("cross_land_m", 2.0))
	var clear: float = float(rc.get("water_clear_m", 15.0))
	var flow_most: float = float(rc.get("cross_flow_max", 5.0))
	var straight: float = (b - at).angle()
	var best: Dictionary = {}
	var best_score: float = INF

	for i in range(-6, 7):
		var dir: Vector2 = Vector2.from_angle(straight + deg_to_rad(15.0 * float(i)))
		var shore: float = -1.0
		var d: float = 1.0

		while d <= search:
			if _wet(at + dir * d):
				shore = d
				break

			d += 1.0

		if shore < 0.0:
			continue

		var near: Vector2 = at + dir * maxf(shore - land, 0.0)

		for j in range(-3, 4):
			var cdir: Vector2 = Vector2.from_angle(snappedf((b - near).angle(), deg_to_rad(15.0)) + deg_to_rad(15.0 * float(j)))   # on the bridge's 15 degree turns (BridgeRules.yaw_of_look)
			var wet_from: float = -1.0
			var wet_to: float = -1.0
			var deep: float = 0.0
			var flow: float = 0.0
			var e: float = 0.0

			while e <= land * 2.0 + span_most + 1.0:
				var p: Vector2 = near + cdir * e

				if _wet(p):
					if wet_from < 0.0:
						wet_from = e

					deep = maxf(deep, float(water_depth.call(_v3(p))))

					if items != null and "water_flow_at" in items and (items.water_flow_at as Callable).is_valid():
						flow = maxf(flow, float(items.water_flow_at.call(_v3(p))))
				elif wet_from >= 0.0:
					wet_to = e
					break

				e += 1.0

			if wet_from < 0.0 or wet_to < 0.0:
				continue

			# The banks to 1/16 m (review #3073 lane: on 1 m steps a 15 degree span read as short as the square one, and the bridge went
			# across at a slant; the shortest crossing is square to the bank).
			wet_from = _bank_edge(near, cdir, wet_from - 1.0, wet_from, true)
			wet_to = _bank_edge(near, cdir, wet_to - 1.0, wet_to, false)

			if wet_to - wet_from > span_most or flow > flow_most:
				continue

			var far: Vector2 = near + cdir * (wet_to + land)
			var dry: bool = true

			for s in [clear / 3.0, clear * 2.0 / 3.0, clear]:
				dry = dry and not _wet(far + cdir * s)

			if not dry or near.distance_to(far) > float(rc.get("cross_deck_most", 20.0)):
				continue

			var score: float = (wet_to - wet_from) + 2.0 * deep + 0.2 * maxf(shore - land, 0.0)

			if score < best_score:
				best_score = score
				best = {"a": near, "b": far, "span": wet_to - wet_from, "deep": deep, "flow": flow}

	return best


# Where the water starts (into_wet: dry at lo, wet at hi) or ends (wet at lo, dry at hi) between lo and hi m along dir from `from`: 4 halvings.
func _bank_edge(from: Vector2, dir: Vector2, lo: float, hi: float, into_wet: bool) -> float:
	for _n in 4:
		var mid: float = (lo + hi) * 0.5

		if _wet(from + dir * mid) == into_wet:
			hi = mid
		else:
			lo = mid

	return hi


func _wet(p: Vector2) -> bool:
	return water_depth.is_valid() and float(water_depth.call(_v3(p))) > 0.05


# How far the nearest water is from p, looked at on 8 headings at a quarter, half, three quarters and all of `r`; `r` + 1 with none that near.
# A road point on a shore already (the town by a river) goes on only to a point farther from the water (_route: at_shore).
func _water_gap(p: Vector2, r: float) -> float:
	if not water_depth.is_valid() or r <= 0.0:
		return r + 1.0

	var near: float = r + 1.0

	for part in [0.25, 0.5, 0.75, 1.0]:
		for k in 8:
			if _wet(p + Vector2.from_angle(TAU * float(k) / 8.0) * r * float(part)):
				return r * float(part)

	return near


# The centre's path ring: the square's four sides, the roundabout's circle in 12 straight pieces, or the courtyard's long rectangle (along mdir).
static func _centre_ring(from: Vector2, mdir: Vector2, layout: String, half: float) -> Array:
	var out: Array = []
	var side: Vector2 = mdir.orthogonal()

	if layout == "roundabout":
		for n in 12:
			out.append(from + Vector2.from_angle(mdir.angle() + TAU * float(n) / 12.0) * half)

		return out

	var across: float = half if layout == "square" else half * 2.0 / 3.0   # the courtyard: 30 x 20 m
	out.append(from + mdir * half + side * across)
	out.append(from + mdir * half - side * across)
	out.append(from - mdir * half - side * across)
	out.append(from - mdir * half + side * across)
	return out


# The plan's layout rule from the ground at the flag: flat (height change 2 m or less across 60 m) = square park; near water or steep = work
# courtyard; else (uneven, 4 m or less across 30 m) = roundabout.
func _layout_of(t: Dictionary) -> String:
	var cc: Dictionary = cfg.get("centre", {})
	var from: Vector2 = Vector2(float(t["x"]), float(t["z"]))
	var wide: Array = _height_range(from, 30.0)
	var near: Array = _height_range(from, 15.0)

	for k in 16:   # 16 headings at half and full water_near_m: a narrow river near the flag is not missed between samples
		for part in [0.5, 1.0]:
			var at: Vector2 = from + Vector2.from_angle(TAU * float(k) / 16.0) * float(cc.get("water_near_m", 40.0)) * float(part)

			if water_depth.is_valid() and float(water_depth.call(_v3(at))) > 0.05:
				return "courtyard"

	if float(wide[1]) - float(wide[0]) <= float(cc.get("flat_m", 2.0)):
		return "square"

	if float(near[1]) - float(near[0]) <= float(cc.get("uneven_m", 4.0)):
		return "roundabout"

	return "courtyard"


# [lowest, highest] ground within r of p (a 5 x 5 grid).
func _height_range(p: Vector2, r: float) -> Array:
	var lo: float = INF
	var hi: float = -INF

	for i in range(-2, 3):
		for j in range(-2, 3):
			var y: float = float(ground_height.call(p.x + float(i) * r * 0.5, p.y + float(j) * r * 0.5)) if ground_height.is_valid() else 0.0
			lo = minf(lo, y)
			hi = maxf(hi, y)

	return [lo, hi]


static func _places_said(places: Dictionary) -> String:
	var said: Array = []

	for key in ["sea", "fresh", "mountain"] + (["rock"] if places.has("rock") else []):
		said.append("%s %s" % [{"sea": "sea", "fresh": "fresh water", "mountain": "mountains", "rock": "boulders"}[key], "%d m" % int(places[key][2]) if places.has(key) else "not found"])

	return ", ".join(said)


func _centre_said(t: Dictionary) -> String:
	var c: Dictionary = t["centre"]
	return "%s centre, hall site %d, %d (%s);" % [c["layout"], int(c["hall_site"][0]), int(c["hall_site"][1]), _places_said(t.get("places", {}))]


func _v3(p: Vector2) -> Vector3:
	return Vector3(p.x, float(ground_height.call(p.x, p.y)) if ground_height.is_valid() else 0.0, p.y)


# --- The job board (plan: order system) ---

# An order's board fields, also for a town saved before the board (its jobs had only "done").
static func _order_ready(job: Dictionary) -> void:
	if not job.has("state"):
		job["state"] = "done" if bool(job.get("done", false)) else "open"

	if not job.has("workers"):
		job["workers"] = []

	if not job.has("prio"):
		job["prio"] = {"path": 0, "road": 1, "yard": 2, "haul": 3}.get(str(job.get("kind", "")), 9)


func _done(t: Dictionary, id: String) -> bool:
	if not _done_map.is_empty():
		return bool(_done_map.get(id, true))   # inside take_order: one pass over the board, not one per "after" of every order

	for job in t.get("jobs", []):
		if str(job["id"]) == id:
			return str(job["state"]) == "done"

	return true


# Open (or stopped) and every "after" order done.
func _claimable(t: Dictionary, job: Dictionary) -> bool:
	if not str(job["state"]) in ["open", "stopped", "claimed", "working"]:
		return false

	for id in job.get("after", []):
		if not _done(t, str(id)):
			return false

	if int(job.get("blocked_day", -1)) >= _day(_now()):
		return false   # a site with nothing to build with until Tom's next buy

	if bool(job.get("parked", false)) or int(job.get("day_hold", -1)) >= _day(_now()):
		return false   # Tom's crew check (S8): held for today after check_fails failed checks, or parked after park_days held days

	if _quota_held(t, job):
		return false   # the wood is at its quota (gather or builders' day), or a builders' day holds the gathering

	if str(job.get("kind", "")) == "haul" and not t.has("yard"):
		return false   # the logs go to the yard: none set yet

	if str(job.get("kind", "")) == "cart":   # one hauler a sleigh, and no more sleighs out than the town has
		if not (job["workers"] as Array).is_empty():
			return false

		if _in_take and _board_memo.has("carts"):
			return int(_board_memo["carts"]) < int(t.get("sleighs", 0))

		var out: int = 0

		for j in t.get("jobs", []):
			if str(j.get("kind", "")) == "cart" and not (j.get("workers", []) as Array).is_empty():
				out += 1

		if _in_take:
			_board_memo["carts"] = out

		return out < int(t.get("sleighs", 0))

	return true


# --- The first days (Dave 21 Dec 2026: "the first worker gathers sticks and plant fiber to make twine. the second worker gathers rocks that are
# loose on the ground. they bring them back to a pile. when there is enough material the third guy makes 3 stone pick axes. one for each of
# them then they all start gathering sticks and twine and breaking the nearest stones to make stone pickaxes and stone axes for the town to
# sell to the vendors... since pax and Tom are available they can do it too. once they have sold so much that the vendors all stop buying for
# the day they should clear the trees around the town area first so they have room to put down buildings. one worker can make the town
# center path, one worker can cut down the trees and the other can move them to the storage yard area."). Thread plan, posted to Dave:
# every morning the "tools" order (all hands, startup.roles) until no vendor buys a town tool that day; then the centre paths, the clearing of
# the startup.clear_m circle round the founding stone and the haul of its logs to the yard; then the main roads (roads first).
# Thread picks, open to Dave: the gathering is shown as work at a spot startup.spread_m from the stone; no plant or stone is taken off the
# ground. The stock (sticks, fibre, twine, stone) is the town's "kit" (a count, no items in the world). ---

func _plan_startup(t: Dictionary) -> void:
	var sc: Dictionary = cfg["startup"]
	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var r: float = float(sc.get("clear_m", 40.0))
	t["startup"] = true
	t["kit"] = {}
	var jobs: Array = t.get("jobs", [])
	jobs.push_front({"id": "%s_tools" % t["id"], "kind": "tools", "name": "stone tools to sell", "state": "open", "workers": [], "after": [], "prio": -10, "picks_made": 0})
	jobs.append({"id": "%s_clear0" % t["id"], "kind": "clear", "name": "the town centre cleared", "rect": {"x": stone.x, "z": stone.y, "dir": 0.0, "half_l": r, "half_w": r},
		"rows": int(ceil(r)) + 1, "row": 0, "patches": [], "i": 0, "tries": 0, "prio": 1})
	_order_ready(jobs.back())
	var stops: Array = []
	var u: float = -r

	while u <= r:   # the haul goes over the circle in rows 10 m apart, back and forth
		var v: float = -r

		while v <= r:
			var at: Vector2 = stone + Vector2(u, v if int(round((u + r) / 10.0)) % 2 == 0 else -v)

			if at.distance_to(stone) <= r:
				stops.append([at.x, at.y])

			v += 10.0

		u += 10.0

	jobs.append({"id": "%s_haul0" % t["id"], "kind": "haul", "name": "the centre's logs to the yard", "stops": stops, "i": 0, "prio": 2, "after": ["%s_clear0" % t["id"]]})
	_order_ready(jobs.back())
	t["jobs"] = jobs
	_plan_camp(t)
	_log(t, "Pax: first the stone tools to sell, then the centre paths, the trees cleared %d m round the founding stone and their logs hauled to the yard" % int(r))


# The town camp (Dave 21 Dec 2026: "Start by placing a campfire and have the workers put firewood and sticks and logs in the campfire and always
# keep enough fuel in the fire to keep it going for a couple of days Then build some seats chairs and benches around the fire and in the beginning
# before they have an in they can put bedrolls around the fire... Once they get INN set up they can pick up the bedrolls but leave the bonfire
# And they could put the pavilion over top of the bonfire"; "then when we are ready we can put a founding stone right next to the pavilion").
# The fire at the centre point (where the pavilion goes) and camp.benches Log benches round it; the beds are each staff member's own Bedroll,
# laid out at his camp ring spot (_camp_night). One build order (works "camp") fills the sites from town stock; it does not wait for the
# roads. Thread picks, open to Dave: the counts, the distances.
func _plan_camp(t: Dictionary) -> void:
	var cc: Dictionary = cfg.get("camp", {})

	if cc.is_empty() or items == null:
		return

	var mid: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var rows: Array = []
	var want: Array = [["campfire", mid, 0]]
	var n_b: int = int(cc.get("benches", 4))

	for k in n_b:
		var a: float = TAU * float(k) / float(maxi(n_b, 1)) + 0.4
		want.append(["log_bench", mid + Vector2.from_angle(a) * float(cc.get("bench_m", 3.5)), int(round(rad_to_deg(-a - PI * 0.5)))])   # each bench side-on to the fire

	for w in want:
		var got: Dictionary = {}
		var at: Vector2 = w[1]

		for nudge in [Vector2.ZERO, Vector2(1.5, 0.0), Vector2(-1.5, 0.0), Vector2(0.0, 1.5), Vector2(0.0, -1.5)]:   # a tree in the way (Lane A #2738): a step aside
			at = (w[1] as Vector2) + nudge
			got = items.crew_place_site(str(w[0]), _v3(at), int(w[2]), str(t["id"]))

			if got.has("id") or str(w[0]) == "campfire":
				break

		if got.has("id"):
			rows.append([int(got["id"]), at.x, at.y, float(got.get("y", 0.0))])
		else:
			_log(t, "Pax could not lay the camp's %s: %s" % [str(w[0]), str(got.get("why", "refused"))])

	if rows.is_empty():
		return

	var first: Array = rows.pop_front()
	t["camp"] = {"state": "placing"}
	t["jobs"].append({"id": "%s_camp" % t["id"], "kind": "build", "works": "camp", "camp": true, "name": "the town camp", "state": "open", "workers": [], "after": [],
		"prio": -20, "site": int(first[0]), "at": [float(first[1]), float(first[2])], "y": float(first[3]), "sites": rows, "stock": {}, "spare": {}})


# The town fire's fuel (Dave 21 Dec 2026: "always keep enough fuel in the fire to keep it going for a couple of days"): when the fire near the
# centre holds less than camp.keep_s, a "fuel" order opens; its worker puts yard logs (else sticks he gathers) on it until it holds keep_s or
# its store is full. A laid fire is lit.
func _tend_fire(t: Dictionary) -> void:
	if items == null or not t.has("centre") or not t.has("camp") or not items.has_method("crew_fire_near"):
		return

	var mid: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var fire: int = int(t.get("fire_id", -1))

	if items.crew_fire_left(fire) < 0.0:
		if _now() - float(t.get("fire_look_s", -1.0e9)) < 600.0:
			return   # looked less than 10 game minutes ago (the fire may still be a site): not a search every frame

		t["fire_look_s"] = _now()
		fire = items.crew_fire_near(_v3(mid), 3.0)
		t["fire_id"] = fire

	if fire < 0 or items.crew_fire_left(fire) >= float(cfg["camp"].get("keep_s", 7200.0)) * 0.5:
		return

	if _now() - float(t.get("fuel_wait_s", -1.0e9)) < 3600.0:
		return   # nothing to burn was found within reach an hour ago

	for job in t["jobs"]:
		if str(job.get("kind", "")) == "fuel":
			if str(job.get("state", "")) == "done":
				job["state"] = "open"
				job["done"] = false
				job["workers"] = []
				job.erase("bad")   # sticks missed on a long trip last time may be reached now (as _reopen_tools)

			return

	t["jobs"].append({"id": "%s_fuel" % t["id"], "kind": "fuel", "name": "the town fire's fuel", "state": "open", "workers": [], "after": [], "prio": -30, "at": [mid.x, mid.y]})


func _fuel_step(t: Dictionary, job: Dictionary) -> bool:
	var fire: int = int(t.get("fire_id", -1))

	if items.crew_fire_left(fire) < 0.0:
		return _finish(t, job, "the town fire is gone")

	var wood: String = ""

	for kind in t.get("yard", {}).get("pile_order", []):
		var pile: int = int(t["yard"]["piles"].get(kind, -1))

		if pile >= 0 and items.crew_pile_count(pile, str(t["id"])) > 0:
			wood = items.town_item_id(int(kind))
			break

	var stick: bool = wood == "" and items.has_method("crew_gather_find")

	if stick and _camp_has(t, "stick") > _sticks_kept(t) and _camp_take(t, "stick", 1) > 0:
		wood = "stick"   # one off the pile above the tools' share (Lane A #2749: the fire ate every stick, the pile stayed at 0-1)

	if wood == "" and stick:
		if str(job.get("none", "")) == "stick":
			job.erase("none")
			t["fuel_wait_s"] = _now()   # not opened again for an hour (Lane A #2749: it opened, found nothing and ended 12 times)
			return _finish(t, job, "no yard log and no loose stick within %d m of the fire; the fire waits an hour" % int(_gather_reach(job)))

		job["fetch"] = "stick"   # no yard log and no stick by the fire: he gathers sticks (_gather_hand), none out of the air
		_dirty = true
		return false

	var put: int = items.crew_fire_tend(fire, wood if wood != "" else "stick", 1, str(t["id"]))   # "" only with no gather code (old tests)

	if wood == "stick" and put <= 0:
		_camp_put(t, "stick", 1)   # the fire took none: back on the pile

	if put > 0 and wood != "" and wood != "stick":
		for kind in t["yard"]["pile_order"]:
			if items.town_item_id(int(kind)) == wood:
				items.crew_pile_take(int(t["yard"]["piles"][kind]), str(t["id"]), 1)
				break

	if put <= 0 or items.crew_fire_left(fire) >= float(cfg["camp"].get("keep_s", 7200.0)):
		return _finish(t, job, "the town fire holds %d minutes of fuel" % int(items.crew_fire_left(fire) / 60.0))

	return false


# A new day: the tools order opens again (every morning until the vendors are full; startup.daily).
func _reopen_tools(t: Dictionary) -> void:
	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "tools" and str(job.get("state", "")) == "done" and bool(cfg.get("startup", {}).get("daily", true)):
			job["state"] = "open"
			job["done"] = false
			job["workers"] = []
			job["phase"] = "gather"
			job["trips"] = {}
			job.erase("bad")   # a new day: the old misses may be reachable now


# One step of the tools order: the next thing the next tool needs. First startup.crew_picks stone pickaxes for the crew (they break stones with
# them), then stone axes and stone pickaxes in turn, each sold at once (Tom's sale, ServerTrade.town_sell, to startup.buyers). When no buyer
# takes either tool, the order is done for the day.
func _tools_step(t: Dictionary, job: Dictionary) -> bool:
	var sc: Dictionary = cfg["startup"]
	var kit: Dictionary = t.get("kit", {})
	t["kit"] = kit
	var crew_done: bool = int(job.get("picks_made", 0)) >= int(sc.get("crew_picks", 3))

	if _tools_over(t, job):
		return true

	if crew_done and int(t.get("vendors_full_day", -1)) >= _day(_now()):
		return _finish(t, job, "the vendors buy no more town tools today (%d sold in all); the crew goes to the centre" % int(t.get("tools_sold", 0)))

	if str(job.get("phase", "gather")) != "make":
		return false   # the crew is out gathering (_tools_hand): nothing is made until the piles by the fire hold a batch

	var made: int = int(job.get("made", 0))
	var tool_id: String = "stone_pickaxe" if not crew_done or made % 2 == 1 else "stone_axe"
	var needs: Array = items.crew_recipe(tool_id).get("needs", []) if items != null else []
	var short: String = ""

	for need in needs:
		if _tool_have(t, str(need[0])) < int(need[1]):
			short = str(need[0])
			break

	if short == "":
		for need in needs:
			if RAW.has(str(need[0])):
				_camp_take(t, str(need[0]), int(need[1]))   # off the piles by the fire
			else:
				kit[str(need[0])] = int(kit[str(need[0])]) - int(need[1])

		if not crew_done:
			job["picks_made"] = int(job.get("picks_made", 0)) + 1
			_log(t, "the crew made a stone pickaxe for its own work (%d of %d)" % [int(job["picks_made"]), int(sc.get("crew_picks", 3))])
			return false

		job["made"] = made + 1
		return _sell_tool(t, job, tool_id)

	if short == "twine" and _camp_has(t, "plant_fibre") >= _twine_fibre():
		_camp_take(t, "plant_fibre", _twine_fibre())
		kit["twine"] = int(kit.get("twine", 0)) + 1   # twisted at the bench from the fibre they brought (recipe twine: 3 plant fibre)
		return false

	job["phase"] = "gather"   # the piles ran short: out for more (Dave 21 Dec 2026: "they actually have to go get the materials")
	_dirty = true
	return false


# True (and the order done) when the morning's tool making is over: the crew's picks made and startup.tools_hours past the shift start or
# sell_day_most sold (Lane A #2740: the vendors kept buying and it held the crew all day).
func _tools_over(t: Dictionary, job: Dictionary) -> bool:
	var sc: Dictionary = cfg["startup"]
	var hour: float = fposmod(_now(), DAY_S) / 3600.0

	if int(job.get("picks_made", 0)) < int(sc.get("crew_picks", 3)):
		return false

	if int(job.get("sold_day", 0)) < int(sc.get("sell_day_most", 30)) and hour < float(shift_hours(t)[0]) + float(sc.get("tools_hours", 3.0)):
		return false

	job["sold_day"] = 0
	_drop_loads(t, job)
	return _finish(t, job, "the morning's tools are done (%d sold in all); the crew goes to its other orders" % int(t.get("tools_sold", 0)))


# The raw goods of the tools order: gathered by hand and dropped on piles by the town fire (Dave 21 Dec 2026).
const RAW: Array = ["stone", "stick", "plant_fibre"]


static func _twine_fibre() -> int:
	return 3   # recipes.json twine: 3 plant fibre


# How many of `item` the bench has to hand: a raw good on its pile by the fire, twine made already in the town's kit.
func _tool_have(t: Dictionary, item: String) -> int:
	return _camp_has(t, item) if RAW.has(item) else int(t.get("kit", {}).get(item, 0))


# Where the gathered `item` lies by the town fire: a pile of its own, between two benches (thread pick: pile_m out from the stone).
func _camp_pile_spot(t: Dictionary, item: String) -> Vector3:
	if not (RAW + ["straw"]).has(item):   # food (and the wild seeds of a pick): the camp larder's arc, one pile a kind (foragers from day 1)
		var foods: Array = t.get("camp_foods", [])

		if not foods.has(item):
			foods.append(item)

		t["camp_foods"] = foods
		return _camp_larder_spot(t, foods.find(item))

	var mid: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var n_b: int = maxi(int(cfg.get("camp", {}).get("benches", 4)), 1)
	var k: int = maxi((RAW + ["straw"]).find(item), 0)
	var a: float = TAU * (float(k) + 0.5) / float(n_b) + 0.4   # half way between bench k and bench k + 1
	return _v3(mid + Vector2.from_angle(a) * float(cfg.get("startup", {}).get("pile_m", 6.0)))


# The sticks the open tools order still wants on the pile: the fire takes only the sticks above this.
func _sticks_kept(t: Dictionary) -> int:
	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "tools" and str(job.get("state", "")) != "done":
			return int(_tools_want(t, job).get("stick", 0))

	return 0


func _camp_has(t: Dictionary, item: String) -> int:
	var pile: int = int(t.get("camp_piles", {}).get(item, -1))
	return items.crew_pile_count(pile, str(t["id"])) if pile >= 0 and items != null else 0


func _camp_take(t: Dictionary, item: String, n: int) -> int:
	var pile: int = int(t.get("camp_piles", {}).get(item, -1))
	return int(items.crew_pile_take(pile, str(t["id"]), n)[1]) if pile >= 0 and items != null and n > 0 else 0


# `n` of `item` dropped on its pile by the fire (a real pile in the world, which anyone sees grow).
func _camp_put(t: Dictionary, item: String, n: int) -> void:
	var piles: Dictionary = t.get("camp_piles", {})
	piles[item] = items.crew_pile_goods(int(piles.get(item, -1)), _camp_pile_spot(t, item), items.town_item_number(item), n, str(t["id"]))
	t["camp_piles"] = piles
	_dirty = true


# A worker's seat on a camp bench, by his place on the staff list: bench k (as _plan_camp lays them), two seats a bench.
func _bench_seat(t: Dictionary, rec: Dictionary) -> Vector3:
	var mid: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var cc: Dictionary = cfg.get("camp", {})
	var n_b: int = maxi(int(cc.get("benches", 4)), 1)
	var k: int = maxi((t.get("staff", []) as Array).find(str(rec.get("id", ""))), 0)
	var a: float = TAU * float(k % n_b) / float(n_b) + 0.4
	var along: float = 0.5 if posmod(floori(float(k) / float(n_b)), 2) == 0 else -0.5
	return _v3(mid + Vector2.from_angle(a) * float(cc.get("bench_m", 3.5)) + Vector2.from_angle(a + PI * 0.5) * along)


# The raw goods the next batch of tools needs (startup.batch_tools), the twine already made counted off its fibre.
func _tools_want(t: Dictionary, job: Dictionary) -> Dictionary:
	var sc: Dictionary = cfg.get("startup", {})
	var picks: int = int(job.get("picks_made", 0))
	var made: int = int(job.get("made", 0))
	var twine: int = int(t.get("kit", {}).get("twine", 0))
	var out: Dictionary = {}

	for _i in int(sc.get("batch_tools", 3)):
		var crew_done: bool = picks >= int(sc.get("crew_picks", 3))
		var tool_id: String = "stone_pickaxe" if not crew_done or made % 2 == 1 else "stone_axe"

		if crew_done:
			made += 1
		else:
			picks += 1

		for need in items.crew_recipe(tool_id).get("needs", []):
			var n: int = int(need[1])

			if str(need[0]) == "twine":
				var held: int = mini(twine, n)
				twine -= held
				out["plant_fibre"] = int(out.get("plant_fibre", 0)) + (n - held) * _twine_fibre()
			else:
				out[str(need[0])] = int(out.get(str(need[0]), 0)) + n

	return out


# The raw good the batch is shortest of (piles by the fire and the loads on the way counted), "" when the piles hold a batch.
func _tools_short(t: Dictionary, job: Dictionary) -> String:
	var want: Dictionary = _tools_want(t, job)
	var best: String = ""
	var best_gap: float = 0.0

	for item in want:
		var have: int = _camp_has(t, item)

		for trip in (job.get("trips", {}) as Dictionary).values():
			if str(trip.get("kind", "")) == item:
				have += int(trip.get("carry", _carry_most(item)))   # a load on its way counts

		var gap: float = float(int(want[item]) - have) / float(maxi(int(want[item]), 1))

		if gap > best_gap:
			best = str(item)
			best_gap = gap

	return best


func _carry_most(item: String) -> int:
	return int(cfg.get("startup", {}).get("carry", {}).get(item, 1))


# A tools hand's plan (Dave 21 Dec 2026: "they actually have to go get the materials then they should come back and drop them near the fire. then
# when they have a bunch everyone can sit on the beches and make tools"): while the piles by the fire hold less than a batch, out for the good
# they are shortest of and back with it; then all sit on the benches, where the order's steps (_tools_step) make the tools.
func _tools_hand(t: Dictionary, rec: Dictionary, npc: Dictionary, job: Dictionary) -> Dictionary:
	var id: String = str(rec["id"])
	var trips: Dictionary = job.get("trips", {})

	if _tools_over(t, job):
		return {}

	if trips.has(id) or str(job.get("phase", "gather")) == "gather":
		var want: String = "" if trips.has(id) else _tools_short(t, job)

		if want == "" and not trips.has(id):
			job["phase"] = "make"   # a batch by the fire: to the benches
			_dirty = true
		else:
			var trip_plan: Dictionary = _gather_hand(t, rec, npc, job, want)

			if not trip_plan.is_empty():
				return trip_plan

			if str(job.get("none", "")) != "":
				var none: String = str(job["none"])
				job.erase("none")
				_drop_loads(t, job)
				_finish(t, job, "no more loose %s within %d m of the fire; the crew goes to its other orders" % [none.replace("_", " "), int(cfg["startup"].get("gather_m", 60.0))])
				return {}

	var seat: Vector3 = _bench_seat(t, rec)

	if Vector2(seat.x - npc["pos"].x, seat.z - npc["pos"].z).length() > 1.5:
		return {"goal": _via_road(rec, npc, seat), "mps": 1.6}

	job["state"] = "working"
	var mid: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	return {"sit": true, "work": true, "face": Vector3(mid.x, seat.y, mid.y)}   # on the bench, making tools


# How far from the centre a worker looks for what he gathers: startup.gather_m for the first tools, else startup.fuel_gather_m
# (coordinator 22 Dec 2026, cloud town sim: the sticks within 60 m were gone by the first evening and the fire waited, unfed).
func _gather_reach(job: Dictionary) -> float:
	if job.has("reach_m"):
		return float(job["reach_m"])   # its own reach (a worker's own stone tool goods, _own_gather)

	var sc: Dictionary = cfg.get("startup", {})
	return float(sc.get("gather_m", 60.0)) if str(job.get("kind", "")) == "tools" else float(sc.get("fuel_gather_m", 150.0))   # sites and the smith too (23 Dec 2026)


# One gathering trip of a worker on `job`: find the nearest `want` near the fire (one search a frame), walk to it, take it, carry it to its pile
# by the fire and drop it there. {} when he has no trip and nothing is wanted; job "none" = want when there is none within _gather_reach.
func _gather_hand(t: Dictionary, rec: Dictionary, npc: Dictionary, job: Dictionary, want: String) -> Dictionary:
	var id: String = str(rec["id"])
	var sc: Dictionary = cfg.get("startup", {})
	var trips: Dictionary = job.get("trips", {})
	job["trips"] = trips
	var trip: Dictionary = trips.get(id, {})
	var now_ms: int = Time.get_ticks_msec()

	if trip.is_empty():
		if want == "":
			return {}

		if _find_frame == Engine.get_process_frames():
			return {"work": false}   # another worker searched this frame: next frame

		_find_frame = Engine.get_process_frames()
		var skip: Array = (job.get("bad", []) as Array).duplicate()

		for other in trips.values():
			skip.append(other["key"] if other.has("key") else int(other.get("id", -1)))

		var mid: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
		var found: Dictionary = items.crew_gather_find(_v3(mid), _gather_reach(job), want, skip)

		if found.has("wait"):
			return {"work": false}

		if found.is_empty():
			job["none"] = want
			var none_days: Dictionary = job.get("none_days", {})
			none_days[want] = _day(_now())   # not sent for it again today (a site waiting on two goods, the smith's sticks)
			job["none_days"] = none_days
			job.erase("fetch")
			return {}

		var p: Vector3 = found["pos"]
		trip = {"kind": want, "pos": [p.x, p.y, p.z], "ms": now_ms}

		if found.has("plant"):
			trip["plant"] = [int(found["plant"][0].x), int(found["plant"][0].y), int(found["plant"][1])]
			trip["name"] = str(found["name"])
			trip["key"] = str(found["key"])
		else:
			trip["id"] = int(found["id"])

		trips[id] = trip
		_dirty = true
		return {"work": false}

	if not trip.has("carry"):
		var at: Vector3 = Vector3(float(trip["pos"][0]), float(trip["pos"][1]), float(trip["pos"][2]))

		if now_ms < int(trip.get("ms", 0)):
			trip["ms"] = now_ms   # a server restart: the clock starts again

		if now_ms - int(trip.get("ms", now_ms)) > int(float(sc.get("trip_s", 120.0)) * maxf(1.0, _gather_reach(job) / float(sc.get("gather_m", 60.0))) * 1000.0):   # a farther reach: more time
			var bad: Array = job.get("bad", [])
			bad.append(trip["key"] if trip.has("key") else int(trip.get("id", -1)))   # he cannot get to it (water, a cliff): never sent there again
			job["bad"] = bad
			trips.erase(id)
			return {"work": false}

		if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 1.2:
			return {"goal": _via_road(rec, npc, at), "mps": 1.6}

		var what: Dictionary = {"plant": [Vector2i(int(trip["plant"][0]), int(trip["plant"][1])), int(trip["plant"][2])], "name": str(trip["name"]), "kind": str(trip["kind"])} if trip.has("plant") else {"id": int(trip["id"])}
		var n: int = items.crew_gather_take(what, _carry_most(str(trip["kind"])))

		if n <= 0:
			trips.erase(id)   # someone took it first
			return {"work": false}

		trip["carry"] = n
		_dirty = true
		return {"work": true}   # he bends and picks it up

	var to_yard: bool = str(job.get("kind", "")) == "gather" and t.has("yard") and _yard_done(t)   # the gather order's goods go to the yard's goods piles (quota counts, sale, builds)
	var num: String = str(items.town_item_number(str(trip["kind"]))) if to_yard else ""
	var spot: Vector3 = _goods_spot(t["yard"], _goods_slot(t["yard"], num)) if to_yard else _camp_pile_spot(t, str(trip["kind"]))

	if Vector2(spot.x - npc["pos"].x, spot.z - npc["pos"].z).length() > 1.2:
		return {"goal": _via_road(rec, npc, spot), "mps": 1.6}

	if to_yard:
		_yard_goods(t, num, int(trip["carry"]))
	else:
		_camp_put(t, str(trip["kind"]), int(trip["carry"]))   # dropped on the pile by the fire
	trips.erase(id)

	if str(job.get("fetch", "")) == str(trip["kind"]):
		job.erase("fetch")   # the build or fuel step takes it from the pile; it asks again when it needs more

	return {"work": true}


# --- Quotas and the day's mode (Dave 24 Dec 2026: "there has to become a point where the town recognizes they have too much wood ... wood
# quota ... gathering ... builders for the day"; TOWN_PLAN_REVIEW.md problem 6, pick D3: computed). Each pay-day morning (_routines) Tom
# (later the warehouse keeper) counts the town's stock of each quota.a_day good: logs on the yard and the loggers' roadside piles; the other
# goods on the yard, in the crates and on the piles by the fire. A good's quota = what the next quota.next_builds open build orders still
# need of it (their sites' needs, parts as raw goods, lumber as logs) + quota.days days of quota.a_day. t.inventory = {good: [have, quota]}.
# The day's mode (t.quota_mode): "work" while the logs are under quota; "gather" when the logs are at quota: the log orders wait and the
# workers take the gather order (quota.gather: sticks, stones, leaves, straw, plant fibre, the furthest under quota first, by hand onto the yard's goods piles: _gather_hand,
# NPC same rules; seeds wait for the seed slice); "build" when the logs and every gathered good are at quota and a build order is open: a builders' day, the log and
# gather orders wait and every worker takes the build orders. Logs over quota go on Tom's daily sale on top of sell_logs_a_day. ---

func _quota_day(t: Dictionary) -> void:
	var qc: Dictionary = cfg.get("quota", {})

	if qc.is_empty() or items == null or not t.has("yard") or not _yard_done(t):
		return   # no count before the yard is done (the gather order lays its goods on the yard)

	var need: Dictionary = _builds_need(t, int(qc.get("next_builds", 3)))
	var inv: Dictionary = {}
	var short: Array = []

	for item in (qc.get("a_day", {}) as Dictionary):
		var have: int = _log_stock(t) if str(item) == "log" else _yard_count(t, str(item)) + _camp_has(t, str(item))
		var quota: int = int(need.get(str(item), 0)) + int(qc.get("days", 7)) * int(qc["a_day"][item])
		inv[str(item)] = [have, quota]

		if have < quota:
			short.append(str(item))

	var logs_full: bool = not short.has("log")
	var builds_open: bool = not _next_builds(t, 1).is_empty()
	# Lane A 40-day run (86907d6e): leaves 0 of 420 and straw 0 of 70 kept the town in "gather" for good, so no builders' day came. After
	# quota.gather_days_most gather days in a row, a builders' day comes when the open builds have the goods they need (thread pick).
	var builds_have: bool = short.all(func(k): return int(need.get(str(k), 0)) <= int(inv[str(k)][0]))
	var gather_long: bool = int(t.get("gather_run", 0)) >= int(qc.get("gather_days_most", 2))
	var mode: String = "work" if not logs_full else ("build" if builds_open and (short.is_empty() or (gather_long and builds_have)) else "gather")
	t["gather_run"] = int(t.get("gather_run", 0)) + 1 if mode == "gather" else 0
	t["inventory"] = inv
	t["quota_day"] = _day(_now())

	if mode != str(t.get("quota_mode", "work")):
		_log(t, "Tom's count: %s; %s" % [", ".join(inv.keys().map(func(k): return "%s %d/%d" % [k, int(inv[k][0]), int(inv[k][1])])),
			{"work": "the loggers cut again", "gather": "wood at its quota: the loggers gather ground goods", "build": "all at quota: a builders' day"}[mode]])

	t["quota_mode"] = mode

	if mode == "gather":
		_open_gather(t)

	for job in t.get("jobs", []):   # the mode holds these orders now: their workers put them down and take others (review #3069)
		if _quota_held(t, job):
			for wid in (job.get("workers", []) as Array).duplicate():
				_put_down(t, job, str(wid), "the day's mode")

	_dirty = true


# The open build orders by prio, at most n (the camp's own and the done ones not counted).
func _next_builds(t: Dictionary, n: int) -> Array:
	var open: Array = (t.get("jobs", []) as Array).filter(func(j): return str(j.get("kind", "")) == "build" and str(j.get("state", "")) != "done" and not bool(j.get("camp", false)))
	open.sort_custom(func(a, b): return int(a.get("prio", 0)) < int(b.get("prio", 0)))
	return open.slice(0, n)


# What the next n build orders still need, as raw goods (parts by their recipes, lumber as logs).
func _builds_need(t: Dictionary, n: int) -> Dictionary:
	var out: Dictionary = {}
	var per_log: int = maxi(int(cfg.get("works", {}).get("sawmill", {}).get("lumber_a_log", 6)), 1)

	for job in _next_builds(t, n):
		var ids: Array = [int(job.get("site", -1))]

		for r in (job.get("sites", []) as Array).slice(0, int(cfg.get("works", {}).get(str(job.get("works", "")), {}).get("look_ahead", 20))):
			ids.append(int(r[0]))

		for id in ids:
			if id < 0:
				continue

			for row in items.crew_site_needs(id).get("needs", []):
				_raw_needs(str(row[0]), int(row[1]), out, 0, t)

	if out.has("lumber"):
		out["log"] = int(out.get("log", 0)) + ceili(float(out["lumber"]) / float(per_log))

	return out


# The logs the town holds: the yard's log piles and the loggers' roadside piles.
func _log_stock(t: Dictionary) -> int:
	var n: int = 0
	var y: Dictionary = t.get("yard", {})

	for kind in y.get("pile_order", []):
		n += maxi(int(items.crew_pile_count(int(y.get("piles", {}).get(kind, -1)), str(t["id"]))), 0)

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "log":
			for id in (job.get("piles", {}) as Dictionary).values():
				n += maxi(int(items.crew_pile_count(int(id), str(t["id"]))), 0)

	return n


# The stock of a good over its quota at the last count (0 before a count).
func _over_quota(t: Dictionary, item: String) -> int:
	var row: Array = t.get("inventory", {}).get(item, [])
	return maxi(int(row[0]) - int(row[1]), 0) if row.size() >= 2 else 0


# True when the day's mode holds this order: logging in a gather or builders' day; the gather order in a builders' day or the work mode.
func _quota_held(t: Dictionary, job: Dictionary) -> bool:
	var mode: String = str(t.get("quota_mode", "work"))
	var kind: String = str(job.get("kind", ""))
	return (kind == "log" and mode != "work") or (kind == "gather" and mode != "gather")


# The gather order (one a town), opened or reopened for a gather day at the centre.
func _open_gather(t: Dictionary) -> void:
	if not t.has("centre"):
		return

	for job in t.get("jobs", []):
		if str(job.get("id", "")) == "%s_gather" % t["id"]:
			job["state"] = "open" if str(job.get("state", "")) == "done" else str(job["state"])
			job.erase("day_hold")
			return

	var mid: Array = t["centre"]["stone"]
	(t["jobs"] as Array).append({"id": "%s_gather" % t["id"], "kind": "gather", "name": "gathering ground goods", "at": [float(mid[0]), float(mid[1])],
		"prio": int(cfg.get("quota", {}).get("gather_prio", 500)), "state": "open", "workers": [], "after": []})
	_order_ready((t["jobs"] as Array).back())


# The ground good the gather order goes for next: the one furthest under its quota (by share), not found today; "" when all are at quota.
func _gather_pick(t: Dictionary, job: Dictionary) -> String:
	var inv: Dictionary = t.get("inventory", {})
	var best: String = ""
	var best_share: float = 1.0

	for item in cfg.get("quota", {}).get("gather", []):
		var row: Array = inv.get(str(item), [])

		if row.size() < 2 or int(row[1]) <= 0 or _none_today(job, str(item)):
			continue

		var have: int = _yard_count(t, str(item)) + _camp_has(t, str(item))   # the piles now, not the morning's count
		var share: float = float(have) / float(row[1])

		if share < best_share:
			best = str(item)
			best_share = share

	return best


# --- The town's food (Dave 22 Dec 2026, cmsg_01CXrz1MQazDDtx9aw4upYFpH8WQCpxKjB5TVWin2T6eNb: "everything required to make the town run itself and grow
# and to build an economy must get built ... resource gathering"). Tom hires forage.day1 gatherers once the centre is set (Dave 24 Dec
# 2026: foragers first; food to the camp larder until the yard is done), and Pax lays the handcart in the done yard. On shift he gathers (_forage_hand): food plants in season (picked as a
# player picks them: the plant stays, bare this season), loose stones and sticks, fibre and straw plants, onto the yard's goods piles; the
# food piles are the larder. At the wage pay each staff
# member's two meals come first from the larder (forage.meal_items a day): the meal copper then goes to the town funds, all but the buy_share
# that Marga's kitchen keeps (the outside share). Nothing in season: he waits at the yard till the next day. Thread picks, open to Dave. ---

func _hire_gatherer(t: Dictionary) -> void:
	var rec: Dictionary = _hire_role(t, "gatherer")

	if rec.is_empty():
		return

	var home: Vector2 = _forage_base(t)

	if _forage_job(t).is_empty():   # one gathering order; each forager has his own trip on it
		(t["jobs"] as Array).append({"id": "%s_forage" % t["id"], "kind": "forage", "name": "gathering food", "at": [home.x, home.y], "prio": 0, "after": []})
		_order_ready((t["jobs"] as Array).back())

	_dirty = true
	_log(t, "Tom hired %s to gather the town's food" % str(rec.get("name", "")))

	if roster_changed.is_valid():
		roster_changed.call()


func _forage_job(t: Dictionary) -> Dictionary:
	for job in t.get("jobs", []):
		if str(job.get("id", "")) == "%s_forage" % t["id"]:
			return job

	return {}


# Where the foragers start and end each trip: the yard's goods piles once the yard is done, else the camp larder by the fire.
func _forage_base(t: Dictionary) -> Vector2:
	if _yard_done(t) and t.has("yard"):
		return Vector2(float(t["yard"]["x"]), float(t["yard"]["z"]))

	var at: Vector3 = _camp_larder_spot(t, 0)
	return Vector2(at.x, at.z)


# The yard is done: the gathering order's place moves from the camp larder to the yard (the camp piles stay and are eaten first).
func _forage_home(t: Dictionary) -> void:
	var job: Dictionary = _forage_job(t)

	if job.is_empty() or not _yard_done(t) or not t.has("yard"):
		return

	var y: Vector2 = Vector2(float(t["yard"]["x"]), float(t["yard"]["z"]))

	if Vector2(float(job["at"][0]), float(job["at"][1])).distance_to(y) > 0.5:
		job["at"] = [y.x, y.y]
		_dirty = true


# --- The camp larder (Dave 24 Dec 2026, TOWN_PLAN_REVIEW.md problem 9: foragers from day 1, "a larder pile by the fire"). Before the yard
# is done, the foragers lay their food on piles by the camp fire: an arc forage.larder_m from the founding stone, on the side away from the
# hall and the well, one pile a kind, forage.larder_gap_m apart (camp_piles, as the tools goods; _camp_pile_spot). The staff meals take from
# these piles first, then from the yard's larder. The piles stay when the yard is done; the staff eat them first, and no new food goes there. ---

func _camp_larder_spot(t: Dictionary, k: int) -> Vector3:
	var fc: Dictionary = cfg.get("forage", {})
	var c: Dictionary = t.get("centre", {})
	var stone: Vector2 = Vector2(float(c.get("stone", [t["x"], t["z"]])[0]), float(c.get("stone", [t["x"], t["z"]])[1]))
	var r: float = float(fc.get("larder_m", 10.0))
	var step: float = float(fc.get("larder_gap_m", 2.0)) / r
	var a: float = float(c.get("dir", 0.0)) + PI * 0.5 + float(ceili(k * 0.5)) * step * (1.0 if k % 2 == 0 else -1.0)
	return _v3(stone + Vector2.from_angle(a) * r)


# Food on the larder: the camp larder's piles and the yard's food piles.
func _larder_count(t: Dictionary) -> int:
	var n: int = 0

	for item in _larder_foods():
		n += _yard_count(t, str(item)) + _camp_has(t, str(item))

	return n


# The foods the staff eat from the yard: forage.foods and the town food store's eat list (T3c).
func _larder_foods() -> Array:
	return (cfg.get("forage", {}).get("foods", []) as Array) + (cfg.get("farm", {}).get("food_store", {}).get("eat", []) as Array)


# The meal copper that stays in town for one staff member's day: when the larder holds forage.meal_items, they are eaten (the fullest pile
# first) and all but buy_share of `meals` goes to the funds. 0: no larder food, all to the meal vendor as before.
func _larder_meals(t: Dictionary, meals: int) -> int:
	if meals <= 0 or not _larder_eat(t):
		return 0

	var home: int = meals - ceili(float(meals) * float(cfg.get("buy_share", 0.2)))
	t["funds_copper"] = int(t["funds_copper"]) + home
	return home


# One staff member's day of meals off the larder (forage.meal_items, the camp piles first, then the fullest yard pile): false when the larder
# holds too little.
func _larder_eat(t: Dictionary) -> bool:
	var need: int = int(cfg.get("forage", {}).get("meal_items", 0))

	if t.is_empty() or need <= 0 or _larder_count(t) < need:
		return false

	while need > 0:
		var best: String = ""
		var camp: bool = false

		for item in _larder_foods():   # the camp larder's piles first (the older food), then the yard's
			if _camp_has(t, str(item)) > 0 and (not camp or _camp_has(t, str(item)) > _camp_has(t, best)):
				best = str(item)
				camp = true

		for item in ([] if camp else _larder_foods()):
			if best == "" or _yard_count(t, str(item)) > _yard_count(t, best):
				best = str(item)

		var took: int = _camp_take(t, best, need) if camp else _yard_take(t, best, need)

		if took <= 0:
			break

		need -= took

	t["larder_meals"] = int(t.get("larder_meals", 0)) + 1
	_dirty = true
	return true


# The gatherer's plan on his forage order (Dave 22 Dec 2026: "gatherers probably use hand wagons to walk around and gather up sticks, rocks, ores,
# reeds, grasses, fibers, seeds etc. everything on the ground that is useful"): a trip out from the yard, one search a frame (all towns), the
# kinds of forage.kinds in turn ("food": harvest plants of forage.foods; else crew_gather_find's loose stones, sticks, fibre and straw plants),
# picking on near him until his load is full (the town's handcart's cart_kg once it stands and follows him, else carry_kg in his arms) or
# no kind is near, then back to the yard's goods piles. {} when there is nothing to pick today (he works at the yard).
# The road piece the gatherers clear now (Dave 25 Dec 2026: "the gathereres clear all the debris from the roads like sticks, leaves, seeds
# etc. everything that fell along side the road from the trees that were knocked down"): from the harvest stage on, the built pieces of
# River Rd, Mountain Rd and Quarry Rd in turn (t.clear_i), each searched within roads.clear_m for roads.clear_kinds; INF when all are clear
# (then the usual foraging). Thread picks: sticks and leaves (seeds come beside a pick as now), 15 m, the town's end first.
func _clear_spot(t: Dictionary) -> Vector3:
	if bool(t.get("roads_clear", false)) or not _road_stage(t) in ["harvest", "town"]:
		return Vector3.INF

	var spots: Array = []

	for job in t.get("jobs", []):
		if str(job.get("state", "")) == "done" and str(job.get("kind", "")) == "road" and _piece_key(t, job) in ["fresh", "mountain", "quarry"] and job.has("a") and job.has("b"):
			spots.append((Vector2(float(job["a"][0]), float(job["a"][1])) + Vector2(float(job["b"][0]), float(job["b"][1]))) * 0.5)

	if int(t.get("clear_i", 0)) >= spots.size():
		if not spots.is_empty():
			t["roads_clear"] = true
			_log(t, "The gatherers cleared the roads of the felling debris")
			_dirty = true

		return Vector3.INF

	return _v3(spots[int(t.get("clear_i", 0))])


func _forage_hand(t: Dictionary, rec: Dictionary, npc: Dictionary, job: Dictionary) -> Dictionary:
	var fc: Dictionary = cfg.get("forage", {})
	var foods: Array = fc.get("foods", [])
	var kinds: Array = fc.get("kinds", ["food"])
	var id: String = str(rec["id"])
	var trips: Dictionary = job.get("trips", {})
	job["trips"] = trips
	var trip: Dictionary = trips.get(id, {})
	var bag: Dictionary = trip.get("bag", {})
	var now_ms: int = Time.get_ticks_msec()

	var at_yard: bool = _yard_done(t) and t.has("yard")

	if not at_yard:
		kinds = ["food"]   # before the yard: food only, to the camp larder by the fire (Dave 24 Dec 2026)

	if kinds.is_empty() or not (at_yard or t.has("centre")):
		return {}

	_cart_follow(t, npc)
	var yard: Vector2 = _forage_base(t)
	var room: float = _forage_room(t, bag)

	if bool(trip.get("home", false)):
		var spot: Vector3 = _goods_spot(t["yard"], 0) if at_yard else _camp_larder_spot(t, 0)

		if Vector2(spot.x - npc["pos"].x, spot.z - npc["pos"].z).length() > 1.5:
			return {"goal": _via_road(rec, npc, spot), "mps": 1.6}

		var n: int = 0

		for item in bag:
			if at_yard:
				_yard_goods(t, str(items.town_item_number(str(item))), int(bag[item]))   # on the yard's goods piles: food on the larder piles
			else:
				_camp_put(t, str(item), int(bag[item]))   # on the camp larder by the fire

			n += int(bag[item])

		t["forage_gathered"] = int(t.get("forage_gathered", 0)) + n
		trips.erase(id)
		_dirty = true
		return {"work": true}

	if trip.has("pos"):
		var at: Vector3 = Vector3(float(trip["pos"][0]), float(trip["pos"][1]), float(trip["pos"][2]))

		if now_ms < int(trip.get("ms", 0)) or int(trip.get("day", -1)) != _day(_now()):
			trip["ms"] = now_ms   # a restart, or a trip that slept over his time off: the clock starts again
			trip["day"] = _day(_now())

		if now_ms - int(trip["ms"]) > int(float(fc.get("trip_s", 180.0)) * 1000.0):
			var bad: Array = job.get("bad", [])
			bad.append(trip["key"] if trip.has("key") else int(trip.get("id", -1)))   # he cannot get to it (water, a cliff): never sent there again
			job["bad"] = bad.slice(-200)
			_forage_drop_target(trip)
			return {"work": false}

		if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > 1.2:
			return {"goal": _via_road(rec, npc, at), "mps": 1.6}

		var got: Array = _forage_take(trip, foods, room)
		_forage_drop_target(trip)

		if not got.is_empty() and int(got[1]) > 0:
			bag[str(got[0])] = int(bag.get(str(got[0]), 0)) + int(got[1])

			for sd in (items.get("crew_seeds") if items.get("crew_seeds") is Array else []):
				bag[str(sd[0])] = int(bag.get(str(sd[0]), 0)) + int(sd[1])   # the wild seeds beside the pick (grain from tall grass), as a player's pick: the larder

			trip["bag"] = bag

			if _forage_room(t, bag) <= 0.0:
				trip["home"] = true

		_dirty = true
		return {"work": true}   # he bends and picks it up

	if bag.is_empty() and int(job.get("none_day", -1)) == _day(_now()):
		trips.erase(id)
		return {}   # nothing near the town today

	if _find_frame == Engine.get_process_frames():
		return {"work": false}

	_find_frame = Engine.get_process_frames()
	var skip: Array = (job.get("bad", []) as Array).duplicate()

	for other in trips.values():
		if other.has("key"):
			skip.append(str(other["key"]))
		elif other.has("id"):
			skip.append(int(other["id"]))

	var clear: Vector3 = _clear_spot(t) if at_yard else Vector3.INF   # Dave 25 Dec 2026: after Mountain Rd the gatherers clear the roads' debris

	if clear != Vector3.INF:
		kinds = cfg.get("roads", {}).get("clear_kinds", ["stick", "leaves"])

	var k: int = int(trip.get("kind_i", 0))
	var kind: String = str(kinds[k % kinds.size()])
	var from: Vector3 = (_v3(yard) if clear == Vector3.INF else clear) if bag.is_empty() else npc["pos"]
	var r: float = ((float(fc.get("gather_m", 150.0)) if kind == "food" else float(fc.get("loose_m", 60.0))) if clear == Vector3.INF else float(cfg.get("roads", {}).get("clear_m", 15.0))) if bag.is_empty() else float(fc.get("near_m", 30.0))   # loose things: fewer scatter cells laid out
	var found: Dictionary = items.crew_forage_find(from, r, foods, skip) if kind == "food" else (items.crew_gather_find(from, r, kind, skip) if items.has_method("crew_gather_find") else {})

	if found.has("wait"):
		return {"work": false}   # the loose stones and sticks there are being laid out

	if found.is_empty():
		trip["kind_i"] = k + 1   # the next kind next frame
		trip["misses"] = int(trip.get("misses", 0)) + 1

		if int(trip["misses"]) < kinds.size():
			trips[id] = trip
			return {"work": false}

		trip["misses"] = 0

		if clear != Vector3.INF:
			t["clear_i"] = int(t.get("clear_i", 0)) + 1   # this piece of road is clear: the next one
			_dirty = true

			if not bag.is_empty():
				trip["home"] = true

			trips[id] = trip
			return {"work": false}

		if not bag.is_empty():
			trip["home"] = true   # none near: back with what he has
			trips[id] = trip
			return {"work": false}

		trips.erase(id)

		if int(job.get("none_day", -1)) != _day(_now()):
			job["none_day"] = _day(_now())
			_log(t, "%s finds nothing to gather within %d m of the %s today" % [str(rec.get("name", "The gatherer")), int(fc.get("gather_m", 150.0)), "yard" if at_yard else "camp"])

		return {}

	var p: Vector3 = found["pos"]
	trip["misses"] = 0
	trip["kind"] = kind
	trip["pos"] = [p.x, p.y, p.z]
	trip["ms"] = now_ms
	trip["day"] = _day(_now())

	if found.has("plant"):
		trip["plant"] = [int(found["plant"][0].x), int(found["plant"][0].y), int(found["plant"][1])]
		trip["name"] = str(found.get("name", ""))
		trip["key"] = str(found["key"])
		trip["h"] = float(found.get("h", -1.0))   # a fruit tree's height: its store
	else:
		trip["id"] = int(found["id"])

	trips[id] = trip
	_dirty = true
	return {"work": false}


static func _forage_drop_target(trip: Dictionary) -> void:
	for key in ["pos", "plant", "name", "key", "id", "kind"]:
		trip.erase(key)


# What the gatherer picks at his target: [item id, count], [] when it is gone. Food: the harvest row (crew_forage_take); a loose stone or stick,
# or a fibre or straw plant: crew_gather_take, at most what still fits (`room` kg). The pick's wild seeds come in items.crew_seeds.
func _forage_take(trip: Dictionary, foods: Array, room: float) -> Array:
	var kind: String = str(trip.get("kind", "food"))

	if kind == "food":
		return items.crew_forage_take({"plant": [Vector2i(int(trip["plant"][0]), int(trip["plant"][1])), int(trip["plant"][2])], "name": str(trip.get("name", "")),
			"key": str(trip.get("key", "")), "h": float(trip.get("h", -1.0))}, foods)

	var what: Dictionary = {"plant": [Vector2i(int(trip["plant"][0]), int(trip["plant"][1])), int(trip["plant"][2])], "name": str(trip.get("name", "")), "kind": kind,
		"key": str(trip.get("key", ""))} if trip.has("plant") else {"id": int(trip.get("id", -1))}
	var most: int = maxi(1, floori(room / maxf(_item_kg(kind), 0.01)))
	return [kind, int(items.crew_gather_take(what, most))]


func _item_kg(item: String) -> float:
	return float(items.crew_item_kg(item)) if items.has_method("crew_item_kg") else 0.5


# The kilograms the gatherer can still load: the town's handcart's forage.cart_kg once it stands, else forage.carry_kg in his arms.
func _forage_room(t: Dictionary, bag: Dictionary) -> float:
	var fc: Dictionary = cfg.get("forage", {})
	var cap: float = float(fc.get("cart_kg", 120.0)) if (t.get("works", []) as Array).has("handcart") else float(fc.get("carry_kg", 20.0))

	for item in bag:
		cap -= _item_kg(str(item)) * float(bag[item])

	return cap


# The town's handcart (works.handcart, built in the yard like the wagon) follows the gatherer, a hitch behind him (crew_wagon_follow, no
# horse). Gone (taken down): Pax plans a new one.
func _cart_follow(t: Dictionary, npc: Dictionary) -> void:
	if not (t.get("works", []) as Array).has("handcart") or not items.has_method("crew_wagon_follow"):
		return

	var cid: int = _vehicle_live(t, "handcart")

	if cid < 0 or not bool(items.crew_wagon_follow(cid, npc["pos"], -1, float(cfg.get("forage", {}).get("cart_step_m", 2.0)))):
		(t["works"] as Array).erase("handcart")
		t["handcart"] = {"state": "site"}
		_dirty = true
		_log(t, "the town's handcart is gone; Pax plans a new one")
		return

	var at: Vector3 = items.crew_item_pos(cid)
	t["handcart"]["pos"] = [snappedf(at.x, 0.1), snappedf(at.y, 0.1), snappedf(at.z, 0.1)]   # where to look for it after a restart (_vehicle_live)


# The order ends with loads still carried: each is put on its pile by the fire (they are near it), none is lost.
func _drop_loads(t: Dictionary, job: Dictionary) -> void:
	for trip in (job.get("trips", {}) as Dictionary).values():
		if trip.has("carry"):
			_camp_put(t, str(trip["kind"]), int(trip["carry"]))

	job["trips"] = {}


# A tool made for sale (Dave 21 Dec 2026: "tom should actually take the tools minus what the workers are going to use today and walk to the
# vendors and sell them"): one a worker misses today goes into the town's tool store (_tools_wanted, as the smith's); the rest into Tom's
# sale bag, which he carries to the vendors himself (_sell_round). Once the vendors took no more today, the order is done.
func _sell_tool(t: Dictionary, job: Dictionary, tool_id: String) -> bool:
	var cls: String = str(items.town_tool(tool_id).get("class", ""))
	cls = "pick" if cls == "pickaxe" else cls

	if _tools_wanted(t).has(cls):
		var store: Array = t.get("tool_store", [])
		store.append({"id": tool_id, "class": cls, "uses": float(items.town_tool(tool_id).get("uses", 0))})
		t["tool_store"] = store
		_log(t, "the crew kept a %s for a worker who needs one today" % tool_id)
		return false

	var bag: Dictionary = t.get("sell_bag", {})
	bag[tool_id] = int(bag.get(tool_id, 0)) + 1
	t["sell_bag"] = bag
	_dirty = true

	if int(t.get("vendors_full_day", -1)) >= _day(_now()):
		return _finish(t, job, "the vendors buy no more town tools today (%d sold in all); the crew goes to the centre" % int(t.get("tools_sold", 0)))

	return false


static func _bag_size(t: Dictionary) -> int:
	var n: int = 0

	for tool_id in t.get("sell_bag", {}):
		n += int(t["sell_bag"][tool_id])

	return n


# Where vendor `npc_id` stands now: his record's place when a player is near (placed), else his stall: by his wagon's door in the vendors'
# camp (camp.json caravan), or his package's marker when that is within camp_m of the camp fire (Hob). INF: away, or none in the camp
# (Lane A #2750: unplaced records read 0, 0, and a marker 360 m out held Tom there all afternoon).
func _stall_of(npc_id: String) -> Vector3:
	var vendor: Dictionary = (npcs.npcs as Dictionary).get(npc_id, {}) if npcs != null else {}

	if vendor.is_empty() or bool(vendor.get("away", false)):
		return Vector3.INF

	if bool(vendor.get("placed", true)):
		return _v3(Vector2(vendor["pos"].x, vendor["pos"].z))

	var wagon: Dictionary = NpcCamp.wagon_of(npc_id)

	if not wagon.is_empty():
		return _v3(NpcCamp.wagon_door(wagon))

	var stall: Vector3 = npcs._anchor(vendor)
	var fire: Vector2 = NpcCamp.fire_spot()

	if not fire.is_finite() or Vector2(stall.x, stall.z).distance_to(fire) > float(cfg.get("startup", {}).get("camp_m", 60.0)):
		return Vector3.INF

	return _v3(Vector2(stall.x, stall.z))


# A worker with savings walks to the vendors' camp before work (the first seller's stall) and buys there (_spend_savings: a better tool, a
# bigger pack, a cart). Nothing is bought from afar (Dave 21 Dec 2026). {} when he has no shopping to do.
func _shop_walk(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	if int(rec.get("shop_due", -1)) < _day(_now()) or trade == null:
		return {}

	for seller in cfg.get("sell_to", []):
		if staff.has(str(seller)):
			continue   # a vendor who moved into the town is no outside seller (Town_Trades_Design.md 9)

		var at: Vector3 = _stall_of(str(seller))

		if at == Vector3.INF or Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > float(cfg.get("startup", {}).get("sell_reach_m", 1500.0)):
			continue

		if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > float(cfg.get("startup", {}).get("sell_near_m", 3.0)) + 2.0:
			return {"goal": _via_road(rec, npc, at), "mps": 1.6}

		rec.erase("shop_due")
		_spend_savings(t, rec)
		_dirty = true
		return {"work": true, "face": at}

	rec.erase("shop_due")   # no seller at his stall today
	return {}


# Tom's sale round (Dave 21 Dec 2026: "the npcs will actually have to do the actions on the server to accomplish the goals this way the town
# feels alive"): no sale from afar. With startup.sell_load tools in his bag (or any once the tools order is done), or the day's yard lot due
# (_sell, from sell_hour), he walks: to the yard first for the lot (_load_lot), then to each vendor (sell_to and startup.buyers) in turn,
# where that vendor buys what he takes, then back to the yard with what is left of the lot. Tools left at the end: the vendors are full
# today and the town keeps them. Shortcut: what he carries is not drawn. {} when he has no round to walk.
func _sell_round(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var sc: Dictionary = cfg.get("startup", {})
	var bag: Dictionary = t.get("sell_bag", {})
	var walk: Dictionary = t.get("sell_round", {})
	var today: int = _day(_now())
	var near_m: float = float(sc.get("sell_near_m", 3.0))

	if walk.is_empty():
		if trade == null or npcs == null:
			return {}

		var tools_on: bool = false

		for j in t.get("jobs", []):
			tools_on = tools_on or (str(j.get("kind", "")) == "tools" and str(j.get("state", "")) != "done")

		var tools_go: bool = _bag_size(t) > 0 and int(t.get("vendors_full_day", -1)) < today and (not tools_on or _bag_size(t) >= int(sc.get("sell_load", 4)))
		var lot_go: bool = int(t.get("lot_due", -1)) >= today and t.has("yard")
		var buy_go: bool = int(t.get("buy_due", -1)) >= today

		if not tools_go and not lot_go and not buy_go:
			return {}

		var buyers: Array = (cfg.get("sell_to", []) as Array).duplicate()

		for b in sc.get("buyers", []):
			if not buyers.has(b):
				buyers.append(b)

		buyers = buyers.filter(func(b): return not staff.has(str(b)))   # a vendor who moved in is the town's own, no outside buyer

		walk = {"left": buyers, "yard": lot_go, "buy": buy_go}
		t["sell_round"] = walk
		t.erase("lot_due")
		t.erase("buy_due")
		_log(t, "Tom sets out for the vendors%s%s%s" % [" with the yard's lot" if lot_go else "", " and %d tools" % _bag_size(t) if _bag_size(t) > 0 else "", " to buy for the works" if buy_go else ""])

	if bool(walk.get("yard", false)):   # to the yard for the lot
		var y: Dictionary = t["yard"]
		var at_yard: Vector3 = _goods_spot(y, 0)

		if Vector2(at_yard.x - npc["pos"].x, at_yard.z - npc["pos"].z).length() > near_m + 1.0:
			return {"goal": _via_road(rec, npc, at_yard), "mps": 1.6}

		walk["lot"] = _load_lot(t, y.get("pile_order", []), false, int(cfg.get("sell_logs_a_day", 20)) + _over_quota(t, "log")) + _load_lot(t, y.get("goods", []), true, int(cfg.get("sell_goods_a_day", 60)))
		walk["yard"] = false
		_dirty = true
		return {"work": true}   # he loads the lot

	var left: Array = walk["left"]
	var lot: Array = walk.get("lot", [])

	while not left.is_empty():
		var at: Vector3 = _stall_of(str(left[0]))

		if at == Vector3.INF:
			left.pop_front()   # not at his stall now: the next
			continue

		if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > float(sc.get("sell_reach_m", 1500.0)):
			left.pop_front()   # no stall within reach of the town: never a walk across the world
			continue

		if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > near_m:
			var now_ms: int = Time.get_ticks_msec()

			if str(walk.get("to", "")) != str(left[0]) or now_ms < int(walk.get("ms", 0)):
				walk["to"] = str(left[0])
				walk["ms"] = now_ms

			if now_ms - int(walk["ms"]) > int(float(sc.get("walk_s", 600.0)) * 1000.0):
				_log(t, "Tom cannot get to %s at %d, %d; he goes on to the next" % [str(left[0]), int(at.x), int(at.z)])
				left.pop_front()   # no way there (water, a cliff): the next
				return {"work": false}

			return {"goal": _via_road(rec, npc, at), "mps": 1.6}   # he walks there with the goods

		for tool_id in bag.keys():
			if int(bag[tool_id]) <= 0:
				continue

			var got: Array = trade.town_sell(str(left[0]), str(tool_id), int(bag[tool_id]))

			if int(got[0]) <= 0:
				continue

			bag[tool_id] = int(bag[tool_id]) - int(got[0])
			t["funds_copper"] = int(t["funds_copper"]) + int(got[1])
			_book(t, "sale", str(tool_id), int(got[0]), str(left[0]), int(got[1]))   # Tom's ledger: the town's stone tools sold (#3070)
			t["tools_sold"] = int(t.get("tools_sold", 0)) + int(got[0])

			for j in t.get("jobs", []):
				if str(j.get("kind", "")) == "tools":
					j["sold_day"] = int(j.get("sold_day", 0)) + int(got[0])

			_log(t, "Tom sold %d %s to %s at %d, %d for %d copper; funds %d copper" % [int(got[0]), tool_id, str(left[0]), int(at.x), int(at.z), int(got[1]), int(t["funds_copper"])])

		_sell_lot_to(t, lot, str(left[0]), str(rec.get("name", "Tom")))

		if bool(walk.get("buy", false)):   # at the vendors' camp: the day's buys for the works and the horse (the sellers stand together)
			walk["buy"] = false
			_log(t, "Tom buys for the works at %s's stall, %d, %d" % [str(left[0]), int(at.x), int(at.z)])
			_at_stalls = true   # an unarmed guard's weapon bought here, in person

			for id in t.get("staff", []):
				_arm_guard(t, staff.get(str(id), {}), int(t.get("buy_reserve", 0)))

			_at_stalls = false
			_buy_for_builds(t, int(t.get("buy_reserve", 0)))
			_buy_horse(t, int(t.get("buy_reserve", 0)))

		left.pop_front()
		_dirty = true
		return {"work": true, "face": at}   # one vendor a step: the next on his next plan

	var lot_left: int = 0

	for row in lot:
		lot_left += int(row[2])

	if lot_left > 0 and t.has("yard"):   # back to the yard with what nobody bought
		var back: Vector3 = _goods_spot(t["yard"], 0)

		if Vector2(back.x - npc["pos"].x, back.z - npc["pos"].z).length() > near_m + 1.0:
			return {"goal": _via_road(rec, npc, back), "mps": 1.6}

		_unload_lot(t, lot)

	t.erase("sell_round")

	if _bag_size(t) > 0:   # nobody took the rest: the vendors are full today; the town keeps them
		t["vendors_full_day"] = today
		t["tool_stock"] = t.get("tool_stock", {})

		for tool_id in bag:
			t["tool_stock"][tool_id] = int(t["tool_stock"].get(tool_id, 0)) + int(bag[tool_id])

		t["sell_bag"] = {}
		_log(t, "Tom is back: the vendors buy no more town tools today (%d sold in all)" % int(t.get("tools_sold", 0)))

	_dirty = true
	return {}


# True when the camp build or the fire's fuel order is open with no worker on it.
func _camp_wants_hand(t: Dictionary) -> bool:
	for j in t.get("jobs", []):
		if (bool(j.get("camp", false)) or str(j.get("kind", "")) == "fuel") and (j.get("workers", []) as Array).is_empty() and _claimable(t, j):
			return true

	return false


# True when worker `id` holds a camp or fuel order that is not done (the tools order must not take him off it).
func _holds_camp(t: Dictionary, id: String) -> bool:
	for j in t.get("jobs", []):
		if (bool(j.get("camp", false)) or str(j.get("kind", "")) == "fuel") and str(j.get("state", "")) != "done" and (j.get("workers", []) as Array).has(id):
			return true

	return false


# Roads first (Dave 21 Dec 2026: "the roads keep us from getting lost and allow us to shape and design the town. so roads first"), one road at
# a time (Dave 25 Dec 2026: "roads should be build one at a time. for example prioritize the River road first. All workers work on that until
# its done. then they all make the mountain rd until it reaches the nearest boulder field. then the miners start harvesting boulders. the
# loggers go back and gather the logs that were felled when road building. the gathereres clear all the debris from the roads ... once we
# have a log stockpile of say 100 logs then the loggers can go build the road to the ocean. then someone can build town hall, and everything
# else"). _road_stage: plan (Pax plans), fresh (River Rd open), mountain (Mountain Rd up to the boulders, and the Quarry Rd branch, open),
# harvest (until roads.sea_logs logs are in stock: sea_go), town. What waits: Mountain Rd and Quarry Rd for River Rd; Sea Lane for town;
# Mountain Rd past the boulders (beyond) for town and Sea Lane; the road log hauls, logging, mining and drop sites for harvest; lots and
# building sites for harvest, and with Sea Lane still open for town. Thread picks, open to Dave: the work yard is laid with River Rd (the
# logs and goods need it); a parked piece counts as done; camp orders, bridges and the dev seed never wait; a town with no Sea Lane builds
# from harvest on. Foragers (day 1) work through all of it (their order is not a land order).
func _waits_for_roads(t: Dictionary, job: Dictionary) -> bool:
	if bool(job.get("camp", false)) or bool(job.get("dev_seed", false)):   # dev_seed: testing only (town_dev_seed.gd)
		return false

	var stage: String = _road_stage(t)
	var key: String = _piece_key(t, job)

	if key != "":
		match key:
			"mountain", "quarry":
				return stage in ["plan", "fresh"]
			"sea":
				return stage != "town"
			"beyond":
				return stage != "town" or _open_roads(t).has("sea")

		return false   # River Rd: first

	var kind: String = str(job.get("kind", ""))

	if (kind == "haul" and str(job.get("id", "")).ends_with("_haul")) or kind == "gather":
		return stage in ["plan", "fresh", "mountain"]   # the logs felled for the roads, and the ground goods: after Mountain Rd (all hands on the road)

	if not (cfg.get("roads_first", []) as Array).has(kind) or bool(job.get("bridge", false)):
		return false

	if kind == "yard":
		return stage == "plan"

	if kind in ["lot", "build"]:
		return stage in ["plan", "fresh", "mountain"] or (stage == "harvest" and _open_roads(t).has("sea"))

	return stage in ["plan", "fresh", "mountain"]   # logging, mining, drop sites


# A main road piece's road ("fresh", "mountain", "quarry", "sea", or "beyond": Mountain Rd past the boulders); "" for any other order. Its id
# is "<town>_<key>_<n>"; a bridge order is a piece too.
func _piece_key(t: Dictionary, job: Dictionary) -> String:
	var kind: String = str(job.get("kind", ""))

	if not ((kind == "road" and job.has("lanes") and not bool(job.get("street", false)) and not bool(job.get("spur", false))) or (kind == "build" and bool(job.get("bridge", false)))):
		return ""

	var head: String = str(t.get("id", "")) + "_"
	var id: String = str(job.get("id", ""))

	if not id.begins_with(head):
		return ""

	var key: String = id.trim_prefix(head).get_slice("_", 0)

	if not key in ["fresh", "mountain", "quarry", "sea"]:
		return ""

	return "beyond" if key == "mountain" and bool(job.get("beyond", false)) else key


# {road key: true} for each main road with a piece not done (parked pieces count as done); read once a take_order call.
func _open_roads(t: Dictionary) -> Dictionary:
	if _in_take and _board_memo.has("open_roads"):
		return _board_memo["open_roads"]

	var open: Dictionary = {}

	for j in t.get("jobs", []):
		if str(j.get("state", "")) != "done" and not bool(j.get("parked", false)):
			var key: String = _piece_key(t, j)

			if key != "":
				open[key] = true

	if _in_take:
		_board_memo["open_roads"] = open

	return open


func _road_stage(t: Dictionary) -> String:
	if t.has("roads_todo"):
		return "plan"

	var open: Dictionary = _open_roads(t)

	if open.has("fresh"):
		return "fresh"

	if open.has("mountain") or open.has("quarry"):
		return "mountain"

	if not bool(t.get("sea_go", false)):
		if _in_take and _board_memo.has("harvest"):
			return "harvest"

		if _log_stock(t) < int(cfg.get("roads", {}).get("sea_logs", 100)):
			if _in_take:
				_board_memo["harvest"] = true   # the log count once a take_order call

			return "harvest"

		t["sea_go"] = true   # once: the stock may fall again as the town builds
		_log(t, "Tom: %d logs in stock; the loggers start Sea Lane, and the town can build" % _log_stock(t))
		_dirty = true

	return "town"


# Mountain Rd past the main road point nearest the boulders (places.rock) is "beyond": it waits for the town and Sea Lane (Dave 25 Dec 2026:
# Mountain Rd "until it reaches the nearest boulder field"). No boulders found: the whole road counts.
func _mark_beyond(t: Dictionary) -> void:
	var places: Dictionary = t.get("places", {})

	if not places.has("rock"):
		return

	var rock: Vector2 = Vector2(float(places["rock"][0]), float(places["rock"][1]))

	for road in t.get("roads", []):
		if str(road.get("to", "")) != "mountain":
			continue

		var pts: Array = road.get("points", [])
		var near_k: int = -1
		var near_d: float = INF

		for k in pts.size():
			var d: float = Vector2(float(pts[k][0]), float(pts[k][1])).distance_to(rock)

			if d < near_d:
				near_d = d
				near_k = k

		var head: String = "%s_mountain_" % t["id"]

		for job in t.get("jobs", []):
			var id: String = str(job.get("id", ""))

			if id.begins_with(head) and id.trim_prefix(head).is_valid_int() and int(id.trim_prefix(head)) > near_k:
				job["beyond"] = true   # piece n ends at point n


# True when Pax has planned the main roads and every road and path order of the town is done (spurs not counted).
func _roads_done(t: Dictionary) -> bool:
	if t.has("roads_todo"):
		return false   # Pax is still planning the main roads

	if _in_take and _board_memo.has("roads"):
		return bool(_board_memo["roads"])

	var done: bool = true

	for j in t.get("jobs", []):
		if str(j.get("kind", "")) in ["road", "path"] and str(j.get("state", "")) != "done" and not bool(j.get("spur", false)) and not bool(j.get("street", false)) and not bool(j.get("parked", false)) and not _far_piece(t, j):
			done = false   # a spur (a mine's road; Lane A #2768: 36 days of town work waited on it), a side street (town_growth.gd, R-NPC-TOWN-BUILD-ORDER) or a parked piece never holds the land orders
			break

	if _in_take:
		_board_memo["roads"] = done

	return done


# Dave's play test 24 Dec 2026 (live 15208: a month in, no yard, no hall, the funds gone, the crew idle): a main road runs out to the sea, the
# fresh water and the mountains, up to scan.reach_m (2.5 km), two lanes at a hoe's pace, so all three took longer than the start funds last, and
# roads first held the yard (the first income), the hall and the logging till then. Now only a road piece that starts within roads.town_m
# (else the town's radius_m) of the flag holds the land orders; a farther piece goes after the town's own work (_plan_road: roads.far_prio on
# its prio). The town's shape still comes first; the long ways out are built as the town earns.
func _far_piece(t: Dictionary, job: Dictionary) -> bool:
	if str(job.get("kind", "")) != "road" or not job.has("a"):
		return false

	var town_m: float = float(cfg.get("roads", {}).get("town_m", t.get("radius_m", cfg.get("radius_m", 200.0))))
	return Vector2(float(job["a"][0]) - float(t.get("x", 0.0)), float(job["a"][1]) - float(t.get("z", 0.0))).length() > town_m


# A live town's road pieces not yet built take the rank of ROAD_ORDER (Dave 24 Dec 2026: the fresh water and the rock roads first; review
# #3064: Dave's running town planned Sea Lane first). A piece's id is "<town>_<key>_<n>"; its section stays (prio % 100). A far piece that a
# log or mine order waits on is left to _far_roads_later.
func _rerank_roads(t: Dictionary) -> void:
	var add: int = int(cfg.get("roads", {}).get("far_prio", 700))
	var head: String = str(t.get("id", "")) + "_"

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) != "road" or not job.has("lanes") or str(job.get("state", "")) == "done" or bool(job.get("street", false)) or bool(job.get("spur", false)):
			continue

		var id: String = str(job["id"])
		var rank: int = _road_rank(id.trim_prefix(head).get_slice("_", 0))

		if not id.begins_with(head) or rank <= 0:
			continue

		var prio: int = int(job["prio"])
		var far: bool = _far_piece(t, job)

		if far and prio < add:
			continue   # just before a log or mine order (_far_roads_later)

		var want: int = (add if far else 0) + rank * 100 + (prio - (add if far else 0)) % 100

		if want != prio:
			job["prio"] = want
			_dirty = true


# An older save's far road pieces keep their early prio: once a morning they move after the town's own work (_far_piece). A far piece that an
# open log or mine order waits on goes just before that order instead (review #3063: else the mines past the town wait for the sea and river
# roads). Also after new log or mine orders (_plan_logging_on, _plan_mining_on).
func _far_roads_later(t: Dictionary) -> void:
	var add: int = int(cfg.get("roads", {}).get("far_prio", 700))
	var waits: Dictionary = {}   # road piece id: the lowest prio of an open log or mine order after it

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) in ["log", "mine"] and str(job.get("state", "")) != "done":
			for id in job.get("after", []):
				waits[str(id)] = mini(int(waits.get(str(id), int(job["prio"]))), int(job["prio"]))

	for job in t.get("jobs", []):
		if str(job.get("state", "")) == "done" or bool(job.get("street", false)) or bool(job.get("spur", false)) or not _far_piece(t, job):
			continue

		var want: int = int(waits[str(job["id"])]) - 1 if waits.has(str(job["id"])) else (int(job["prio"]) + add if int(job["prio"]) < add else int(job["prio"]))

		if want != int(job["prio"]):
			job["prio"] = want
			_dirty = true


# The order this worker holds, or the one it takes now: the free order with the lowest prio (the one it held yesterday first), else it helps
# the claimable order with the fewest hands (a worker never stands idle while the board has work). {} when the board has nothing for it.
func take_order(rec: Dictionary) -> Dictionary:
	var tt: Dictionary = town_of(str(rec["town"]))
	_done_map = {}

	for job in tt.get("jobs", []):
		_done_map[str(job.get("id", ""))] = str(job.get("state", "")) == "done"   # each NPC plans up to 10 times a second: the board's done list once a call

	_in_take = true
	_board_memo = {}
	var got: Dictionary = _take_order(rec)
	_in_take = false
	_board_memo = {}
	_done_map = {}
	return got


func _take_order(rec: Dictionary) -> Dictionary:
	var t: Dictionary = town_of(str(rec["town"]))

	if t.is_empty() or hire.hired(rec):
		return {}   # G14: a worker a player hired takes no town order

	var id: String = str(rec["id"])
	var free: Dictionary = {}
	var help: Dictionary = {}

	for job in t.get("jobs", []):
		_order_ready(job)

		if float((rec.get("chk_hold", {}) as Dictionary).get(str(job.get("id", "")), -1.0)) > _now():
			continue   # Tom called him back from it (S8): another order until the next check

		if str(job["state"]) == "done" and not (job["workers"] as Array).has(id):
			continue   # a done order he is not on changes nothing below (a grown board is mostly done orders: Lane B #2765 3.3 ms a call)

		var miner_builds: bool = bool(t.get("miners_build", false)) and str(rec.get("role", "")) == "miner"   # the digs are backed up (_miners_switch)

		if str(job.get("kind", "")) == "tools":   # the morning's tool making takes every hand, Tom and Pax too (Dave 21 Dec 2026)
			if str(rec.get("role", "")) == "worker" and not (job["workers"] as Array).has(id) and not _broke_crew(rec) and (_camp_wants_hand(t) or _holds_camp(t, id)):
				continue   # the camp (or the fire's fuel) wants a worker first, or he holds it already: he keeps that (Lane A 21 Dec 2026)

			if str(rec.get("role", "")) in (cfg.get("startup", {}).get("roles", ["worker"]) as Array) and _claimable(t, job):
				if not (job["workers"] as Array).has(id):
					(job["workers"] as Array).append(id)

					if str(job["state"]) in ["open", "stopped"]:
						job["state"] = "claimed"

					_dirty = true

				for other in t.get("jobs", []):
					if other != job and (other.get("workers", []) as Array).has(id):
						_put_down(t, other, id, "the tools order")   # he puts down any other order

				return job

			continue

		if _job_role(str(job.get("kind", ""))) != str(rec.get("role", "worker")) and not (miner_builds and str(job.get("kind", "")) == "build") and not (_is_mine_road(job) and str(rec.get("role", "")) == "miner"):
			continue   # the miners mine, the sawyer saws; the other workers do the rest

		if miner_builds and str(job.get("kind", "")) in ["mine", "shaft", "pit"] and not bool(job.get("deliver", false)):
			if (job["workers"] as Array).has(id):
				_put_down(t, job, id, "the digs are backed up")

			continue

		if (not has_tool(rec, _tool_kind(rec, job)) and not bool(job.get("deliver", false))) or int(job.get("blocked_day", -1)) >= _day(_now()):
			if (job["workers"] as Array).has(id):   # both tools broke during the shift: the worker puts the order down
				_put_down(t, job, id, "no goods for the site today" if int(job.get("blocked_day", -1)) >= _day(_now()) else "no main tool")

			continue   # no main tool for this order, or a site with nothing to build with today: another order

		if (job["workers"] as Array).has(id) and str(job["state"]) != "done":
			if _quota_held(t, job):
				_put_down(t, job, id, "the day's mode")   # the wood at its quota, or a builders' day (review #3069): another order
				continue

			if not _waits_for_roads(t, job):
				return job

			_put_down(t, job, id, "roads first")   # he puts the order down and takes a road
			continue

		if _waits_for_roads(t, job):
			continue

		if not _claimable(t, job):
			continue

		if (job["workers"] as Array).is_empty():
			if free.is_empty() or int(job["prio"]) < int(free["prio"]) or (int(job["prio"]) == int(free["prio"]) and str(job.get("last", "")) == id):
				free = job
		elif help.is_empty() or (job["workers"] as Array).size() < (help["workers"] as Array).size():
			help = job

	var pick: Dictionary = free if not free.is_empty() else help

	if pick.is_empty():
		return {}

	(pick["workers"] as Array).append(id)

	if str(pick["state"]) in ["open", "stopped"]:
		pick["state"] = "claimed"

	_dirty = true
	return pick


# Worker `id` puts `job` down; the last one out stops it, with the reason in the town log (Lane A #2738: no line said why).
func _put_down(t: Dictionary, job: Dictionary, id: String, why: String) -> void:
	(job["workers"] as Array).erase(id)
	_dirty = true
	_board_memo.erase("carts")   # one hand fewer on a sleigh: counted again

	if (job["workers"] as Array).is_empty() and str(job.get("state", "")) in ["claimed", "working"]:
		job["state"] = "stopped"
		_log(t, "%s stopped: %s" % [str(job.get("id", job.get("kind", ""))), why])


# The order a worker holds now ({} with none).
func order_of(rec: Dictionary) -> Dictionary:
	if _holders.has(str(rec["town"])):
		return (_holders[str(rec["town"])] as Dictionary).get(str(rec["id"]), {})

	for job in town_of(str(rec["town"])).get("jobs", []):
		if (job.get("workers", []) as Array).has(str(rec["id"])) and str(job.get("state", "")) != "done":
			return job

	return {}


# End of the shift: every order with workers stops; its work front (i, row) stays, and each worker takes it again first tomorrow.
func _stop_orders(t: Dictionary) -> void:
	for job in t.get("jobs", []):
		if str(job.get("state", "")) in ["claimed", "working"]:
			_note_front(t, job)
			job["last"] = str((job["workers"] as Array)[0]) if not (job["workers"] as Array).is_empty() else ""
			job["state"] = "stopped"
			job["workers"] = []
			job.erase("hitched")   # the carter walks back up to the wagon next shift
			_dirty = true


# --- The far-front camp (Dave 21 Dec 2026, mine standards v1.4: "distance decides day mine vs camp (travel only before/after the work
# week)"; Lane A #2768 pit run: a front 450 m out took longer to walk to than the shift lasted). At the shift's end each worker whose front
# lies more than front_camp.far_m from the founding stone keeps that spot (rec camp_at). Off shift he stays there: his meals and his night
# at the camp, a few metres off the front, when the next shift is on a work day. The last evening of the week he walks home; the first
# morning he walks out. Thread picks, open to Dave: far_m 300 (about 1.3 game hours' walk each way), the meals from his pack (paid as now). ---

# At the shift's end (_stop_orders): each worker on job notes its front when it is far, else forgets his camp.
func _note_front(t: Dictionary, job: Dictionary) -> void:
	var fc: Dictionary = cfg.get("front_camp", {})

	if fc.is_empty() or not t.has("centre") or bool(job.get("deliver", false)):
		return

	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))

	for id in job.get("workers", []):
		var rec: Dictionary = staff.get(str(id), {})

		if rec.is_empty() or not (fc.get("roles", ["worker", "miner"]) as Array).has(str(rec.get("role", ""))):
			continue

		var at: Vector3 = work_spot(rec)

		if at != Vector3.INF and Vector2(at.x, at.z).distance_to(stone) > float(fc.get("far_m", 300.0)):
			rec["camp_at"] = [snappedf(at.x, 0.1), snappedf(at.z, 0.1)]
		else:
			rec.erase("camp_at")

		_dirty = true


# Off shift at a far front: to his camp spot, then a meal there (sitting by it) or the night (asleep in the open). {} when he has no camp, or
# the next shift is not on a work day (he goes home; the camp is forgotten).
func _front_camp(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	if not rec.has("camp_at") or t.is_empty():
		return {}

	var hour: float = fposmod(_now(), DAY_S) / 3600.0
	var next_shift: float = _now() + (DAY_S if hour >= float(shift_hours()[0]) else 0.0)   # after the shift: tomorrow's; before it: today's

	if not _work_day(next_shift, t):
		rec.erase("camp_at")   # the week is over: home
		_dirty = true
		return {}

	var front: Vector2 = Vector2(float(rec["camp_at"][0]), float(rec["camp_at"][1]))
	var spot: Vector3 = _v3(front + Vector2.from_angle(float(int(rec.get("slot", 0))) * 2.1) * float(cfg.get("front_camp", {}).get("ring_m", 4.0)))

	if Vector2(spot.x - npc["pos"].x, spot.z - npc["pos"].z).length() > 0.6:
		return {"goal": _via_road(rec, npc, spot), "mps": 1.3}

	if _meal_now(rec, _now()) != "":
		return {"face": _v3(front), "work": false}   # his meal by the camp

	return {"sleep": true}

# --- Walking on the roads (Dave 20 Dec 2026: "I do want them to follow the road"; "walk on the right side of the road like just slightly right
# of centre so they can pass each other"). A walker whose goal is more than roads.walk_direct_m away goes to the nearest point of the town's
# finished roads and paths, along them, and off at the point nearest the goal, keeping roads.keep_right_m right of the centre line (the right
# lane's middle). Straight there when no road serves (the road way over roads.detour_x times the straight line). ---

# The next point for the walker `npc` (record `rec`) on its way to `goal`: a road point, or the goal itself.
func _via_road(rec: Dictionary, npc: Dictionary, goal: Vector3) -> Vector3:
	if rec.is_empty():
		return goal

	var id: String = str(rec["id"])
	var me: Vector2 = Vector2(npc["pos"].x, npc["pos"].z)
	var to: Vector2 = Vector2(goal.x, goal.z)
	var way: Dictionary = _ways.get(id, {})

	if way.is_empty() or (way["to"] as Vector2).distance_to(to) > 1.0:
		way = {"to": to, "pts": _road_way(town_of(str(rec["town"])), me, to)}
		_ways[id] = way

	var pts: Array = way["pts"]

	while not pts.is_empty() and me.distance_to(pts[0]) < float(cfg.get("roads", {}).get("reached_m", 1.5)):
		pts.pop_front()

	return goal if pts.is_empty() else _v3(pts[0])


# The road way from `from` to `to`: the points to walk through (the goal not among them), [] for straight there.
func _road_way(t: Dictionary, from: Vector2, to: Vector2) -> Array:
	var rc: Dictionary = cfg.get("roads", {})
	var direct: float = from.distance_to(to)

	if t.is_empty() or direct < float(rc.get("walk_direct_m", 30.0)):
		return []

	var g: Dictionary = _road_graph(t)
	var nodes: Array = g["nodes"]

	if nodes.size() < 2:
		return []

	var ea: int = _nearest_node(nodes, from)
	var eb: int = _nearest_node(nodes, to)

	if ea == eb:
		return []

	var dist: Array = []
	var prev: Array = []
	var done: Array = []
	dist.resize(nodes.size())
	prev.resize(nodes.size())
	done.resize(nodes.size())
	dist.fill(INF)
	prev.fill(-1)
	done.fill(false)
	dist[ea] = 0.0

	for _n in nodes.size():   # Dijkstra over a few dozen road ends
		var u: int = -1

		for k in nodes.size():
			if not bool(done[k]) and float(dist[k]) < INF and (u < 0 or float(dist[k]) < float(dist[u])):
				u = k

		if u < 0 or u == eb:
			break

		done[u] = true

		for e in g["adj"][u]:
			var alt: float = float(dist[u]) + float(e[1])

			if alt < float(dist[int(e[0])]):
				dist[int(e[0])] = alt
				prev[int(e[0])] = u

	if float(dist[eb]) == INF or from.distance_to(nodes[ea]) + float(dist[eb]) + (nodes[eb] as Vector2).distance_to(to) > direct * float(rc.get("detour_x", 2.0)):
		return []

	var path: Array = [eb]

	while int(path[0]) != ea:
		path.push_front(prev[int(path[0])])

	var keep: float = float(rc.get("keep_right_m", 1.0))
	var pts: Array = []

	for k in range(path.size() - 1):   # each piece's two ends, the right lane's middle
		var u2: Vector2 = nodes[int(path[k])]
		var v2: Vector2 = nodes[int(path[k + 1])]
		var side: Vector2 = _right_of(v2 - u2) * keep
		pts.append(u2 + side)
		pts.append(v2 + side)

	# On and off where the way passes nearest (Lane A #2721: the loaded carter went on to the road's end past the yard, then back): the first
	# piece is joined at the point nearest `from`, the last left at the point nearest `to`, when that point lies inside the piece.
	var cut_a: float = _along(nodes[int(path[0])], nodes[int(path[1])], from)
	var cut_b: float = _along(nodes[int(path[path.size() - 2])], nodes[int(path[path.size() - 1])], to)

	if path.size() == 2 and cut_a >= cut_b:
		return pts

	if cut_a > 0.0 and cut_a < 1.0:
		pts[0] = (pts[0] as Vector2).lerp(pts[1], cut_a)

	if cut_b > 0.0 and cut_b < 1.0:
		pts[pts.size() - 1] = (pts[pts.size() - 2] as Vector2).lerp(pts[pts.size() - 1], cut_b)

	return pts


# How far along a to b (0 at a, 1 at b) the point nearest p lies.
static func _along(a: Vector2, b: Vector2, p: Vector2) -> float:
	var ab: Vector2 = b - a
	return (p - a).dot(ab) / maxf(ab.length_squared(), 0.0001)


static func _nearest_node(nodes: Array, p: Vector2) -> int:
	var best: int = 0

	for k in nodes.size():
		if p.distance_to(nodes[k]) < p.distance_to(nodes[best]):
			best = k

	return best


# The town's road graph: the ends of its finished road and path pieces (ends within roads.join_m are one), joined by the pieces. Made again
# only when another piece is finished.
func _road_graph(t: Dictionary) -> Dictionary:
	var pieces: Array = (t.get("jobs", []) as Array).filter(func(j): return str(j.get("kind", "")) in ["road", "path"] and str(j.get("state", "")) == "done" and j.has("a"))
	var g: Dictionary = _graphs.get(str(t["id"]), {})

	if int(g.get("made_of", -1)) == pieces.size():
		return g

	var nodes: Array = []
	var adj: Array = []
	var join: float = float(cfg.get("roads", {}).get("join_m", 3.0))

	for j in pieces:
		var ends: Array = []

		for p in [j["a"], j["b"]]:
			var v: Vector2 = Vector2(float(p[0]), float(p[1]))
			var k: int = -1

			for n in nodes.size():
				if v.distance_to(nodes[n]) <= join:
					k = n
					break

			if k < 0:
				nodes.append(v)
				adj.append([])
				k = nodes.size() - 1

			ends.append(k)

		if int(ends[0]) != int(ends[1]):
			var length: float = (nodes[int(ends[0])] as Vector2).distance_to(nodes[int(ends[1])])
			adj[int(ends[0])].append([int(ends[1]), length])
			adj[int(ends[1])].append([int(ends[0]), length])

	var link: float = float(cfg.get("roads", {}).get("link_m", 12.0))

	for k in nodes.size():   # ends this near are joined by a short walk (a main road's start and the centre's ring paths)
		for n in range(k + 1, nodes.size()):
			var d: float = (nodes[k] as Vector2).distance_to(nodes[n])

			if d <= link and not (adj[k] as Array).any(func(e): return int(e[0]) == n):
				adj[k].append([n, d])
				adj[n].append([k, d])

	g = {"made_of": pieces.size(), "nodes": nodes, "adj": adj}
	_graphs[str(t["id"])] = g
	return g


func _seg(job: Dictionary, side_m: float = 0.0) -> Dictionary:
	var key: String = str(job["id"]) if side_m == 0.0 else "%s@%.1f" % [str(job["id"]), side_m]

	if not _segs.has(key):
		var a: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1]))
		var b: Vector2 = Vector2(float(job["b"][0]), float(job["b"][1]))
		var side: Vector2 = _right_of(b - a) * side_m   # a lane: the line side_m right of the centre line (left when negative)
		_segs[key] = {"a": _v3(a + side), "b": _v3(b + side), "n": int(job["n"])}

	return _segs[key]


# The right-hand side of a way going `along` (x east, z south, seen from above): facing north (-z) it is east (+x).
static func _right_of(along: Vector2) -> Vector2:
	var f: Vector2 = along.normalized()
	return Vector2(-f.y, f.x)


# The yard's tree row k: a line along the yard's length, rows 2 m apart across it.
func _row_seg(t: Dictionary, job: Dictionary, k: int) -> Dictionary:
	var key: String = "%s_row%d" % [job["id"], k]

	if not _segs.has(key):
		var y: Dictionary = job.get("rect", t.get("yard", {}))   # a building's lot (_level_lot), else the yard
		var dir: Vector2 = Vector2.from_angle(float(y["dir"]))
		var c: Vector2 = Vector2(float(y["x"]), float(y["z"])) + dir.orthogonal() * (-float(y["half_w"]) + 2.0 * float(k))
		_segs[key] = {"a": _v3(c - dir * float(y["half_l"])), "b": _v3(c + dir * float(y["half_l"])), "n": 2}

	return _segs[key]


# Where a worker is working now: the job's work face, each worker a little apart. INF with no job.
func work_spot(rec: Dictionary) -> Vector3:
	var t: Dictionary = town_of(str(rec["town"]))
	var job: Dictionary = order_of(rec) if not t.is_empty() else {}

	if job.is_empty():
		return Vector3.INF

	var at: Vector2

	if str(job["kind"]) in ["road", "path"]:
		var a: Vector2 = Vector2(float(job["a"][0]), float(job["a"][1]))
		var b: Vector2 = Vector2(float(job["b"][0]), float(job["b"][1]))
		at = a.lerp(b, clampf(floorf(float(job["i"]) / float((job.get("lanes", [0.0]) as Array).size())) / float(maxi(int(job["n"]) - 1, 1)), 0.0, 1.0))
	elif str(job["kind"]) in ["mine", "log", "shaft", "pit", "farm"] and bool(job.get("deliver", false)):
		var dd: Dictionary = _drop_of(t, int(job.get("deliver_to", 0)))
		var g: Vector3 = _goods_spot(t["yard"], 0) if dd.is_empty() else _v3(_drop_pile_spot(dd, maxi((dd["slots"] as Array).size() - 1, 0)))
		at = Vector2(g.x, g.z)
	elif str(job["kind"]) in ["build", "saw", "smith", "bake"] and job.has("go"):
		return Vector3(float(job["go"]["at"][0]), float(job["go"]["at"][1]), float(job["go"]["at"][2]))   # out to the pile or crate for the next load
	elif str(job["kind"]) in ["build", "saw", "smith", "fuel", "forage", "bake", "gather"]:
		at = Vector2(float(job["at"][0]), float(job["at"][1]))
	elif str(job["kind"]) == "farm":
		var fa: Array = job.get("spot", job["at"])   # the field cell the farmer works now (_farm_step), else the field's middle
		at = Vector2(float(fa[0]), float(fa[1]))
	elif str(job["kind"]) == "wagon":
		at = Vector2(float(t["wagon"]["home"][0]), float(t["wagon"]["home"][1]))   # (the carter's own plan is _drive)
	elif str(job["kind"]) == "cart":
		var p1: Array = job.get("at", job["a"])

		if bool(job.get("deliver", false)) and job.has("turn"):
			p1 = job["turn"]   # round the drop-off site's loop first
		elif bool(job.get("deliver", false)):
			var yp: Vector3 = _pile_spot(t["yard"], 0)
			p1 = [yp.x, yp.z]

		at = Vector2(float(p1[0]), float(p1[1]))
	elif str(job["kind"]) == "shaft" and bool(job.get("fetching", false)):
		var gy: Vector3 = _goods_spot(t["yard"], 0)   # for the section's timbers
		at = Vector2(gy.x, gy.z)
	elif str(job["kind"]) == "pit":
		var pp: Array = job["at"] if job.has("at") else job["a"]   # by the grid point he digs
		at = Vector2(float(pp[0]), float(pp[1]))
	elif str(job["kind"]) == "shaft":
		var ps: Array = job["at"] if job.has("at") else [job["o"][0], job["o"][2]]   # at the dig face (_shaft_face), else the section's open end
		at = Vector2(float(ps[0]), float(ps[1]))
	elif str(job["kind"]) in ["log", "mine"]:
		var p0: Array = job["at"] if job.has("at") else job["a"]   # by the last tree felled, or at the piece's town end
		at = Vector2(float(p0[0]), float(p0[1]))

		if str(job["kind"]) == "log" and str(job.get("phase", "fell")) == "fell" and job.has("at") and job.has("a") and job.has("b"):
			var safe: Vector2 = _fell_stand(at, Vector2(float(job["a"][0]), float(job["a"][1])), Vector2(float(job["b"][0]), float(job["b"][1])), int(rec.get("slot", 0)))   # a record with no slot (tests, an old save): slot 0

			if safe.is_finite():
				return _v3(safe)
	elif str(job["kind"]) == "haul":
		var stop: Array = job["stops"][mini(int(job["i"]), (job["stops"] as Array).size() - 1)]
		at = Vector2(float(stop[0]), float(stop[1]))
	elif str(job["kind"]) == "tools":
		var trip: Dictionary = (job.get("trips", {}) as Dictionary).get(str(rec.get("id", "")), {})

		if trip.has("carry"):
			return _camp_pile_spot(t, str(trip["kind"]))   # back to the fire with his load

		if not trip.is_empty():
			return Vector3(float(trip["pos"][0]), float(trip["pos"][1]), float(trip["pos"][2]))   # out to the stone, stick or plant

		return _bench_seat(t, rec)   # each on his own bench seat (Dave 21 Dec 2026 picture: slots 0 and 3 stood on one spot, the names on top of each other)
	elif int(job["row"]) < int(job["rows"]):
		var row: Dictionary = _row_seg(t, job, int(job["row"]))
		at = Vector2(row["a"].x, row["a"].z).lerp(Vector2(row["b"].x, row["b"].z), 0.5)
	elif job.has("go") and not (job.get("patches", []) as Array).is_empty():
		return Vector3(float(job["go"]["at"][0]), float(job["go"]["at"][1]), float(job["go"]["at"][2]))   # to the yard's soil for a load
	elif not (job.get("patches", []) as Array).is_empty():
		var p: Array = job["patches"][mini(int(job["i"]), (job["patches"] as Array).size() - 1)]
		at = Vector2(float(p[0]), float(p[1]))
	elif job.has("rect"):
		at = Vector2(float(job["rect"]["x"]), float(job["rect"]["z"]))   # no patch to level (Lane A #2740, #2749: index -1 on an empty list)
	else:
		return Vector3.INF

	var off: Vector2 = Vector2.from_angle(float(int(rec.get("slot", 0))) * 2.1) * 2.5
	return _v3(at + off)


# Where a logger stands at the tree at `tree`: on the road's side of it (the line a-b), logging.stand_m off, each slot a little apart sideways.
# The tree is aimed away from the road (crew_log_fell), so away from him, as a player's tree is aimed away from the player (NPC same rules,
# Dave 23 Dec 2026: a falling tree hurts an NPC under it). A clumsy fall (drops.json felling.aim) can still go any way and hit him, as a
# player. INF for a tree on the line itself (no side: the usual spot).
func _fell_stand(tree: Vector2, a: Vector2, b: Vector2, slot: int) -> Vector2:
	var run: Vector2 = b - a
	var on: Vector2 = a if run.length_squared() < 1e-6 else a + run * clampf((tree - a).dot(run) / run.length_squared(), 0.0, 1.0)
	var back: Vector2 = on - tree

	if back.length() < 0.5:
		return Vector2.INF

	back = back.normalized()
	var stand_m: float = float(cfg.get("logging", {}).get("stand_m", 3.0))
	return tree + back * stand_m + back.orthogonal() * float(posmod(slot, 3) - 1) * 1.2


# The crews' work since the last step: each paid worker on shift adds its share (town.json rates, per game hour), done a little at a time.
func _work(now: float, working: Array = []) -> void:   # working: the towns on shift now (tick); [] = every town
	var dt_h: float = clampf((now - _work_s) / 3600.0, 0.0, 0.25) if _work_s >= 0.0 else 0.0   # a long stop is not made up all at once
	_work_s = now

	if dt_h <= 0.0 or items == null:
		return

	hire.work(dt_h)   # G14: the hired workers' felling, at each tree
	_holders = {}

	for t in (working if not working.is_empty() else towns):   # who holds which order, one board read a town (order_of, as it reads it)
		var held: Dictionary = {}

		for job in t.get("jobs", []):
			if str(job.get("state", "")) != "done":
				for id in job.get("workers", []):
					if not held.has(str(id)):
						held[str(id)] = job

		_holders[str(t["id"])] = held

	for t in (working if not working.is_empty() else towns):
		for job in t.get("jobs", []):
			if str(job.get("state", "")) != "working":
				continue   # only an order whose workers reached its front moves

			var hands: float = 0.0

			for id in job["workers"]:
				if _counts_as_hand(staff.get(str(id), {}), job) and has_tool(staff.get(str(id), {}), _tool_kind(staff.get(str(id), {}), job)) and _at_work(staff.get(str(id), {}), job):
					hands += _speed(staff.get(str(id), {}), str(job["kind"]))
					staff[str(id)]["at_s"] = now   # he worked at the spot this hour (crew check: the spot moves on delivery trips)

			if hands > 0.0:
				job["acc"] = minf(float(job.get("acc", 0.0)) + dt_h * float(hands) * float(cfg.get(str(job["kind"]) + "_steps_per_hour", 30.0)), 2.0 * float(cfg.get("steps_a_tick", 4)))   # no long backlog

	_holders = {}   # the steps below change the board

	# The steps due, until work_ms_per_tick is spent (at least one): the rest stay in "acc" for the next ticks (Lane A 19 Dec 2026: several
	# road stations and logger steps in one tick stopped the server up to 0.1 s).
	var stop_at: int = Time.get_ticks_usec() + int(float(cfg.get("work_ms_per_tick", 6.0)) * 1000.0)
	var stepped: bool = false

	for t in towns:
		for job in t.get("jobs", []):
			if str(job.get("state", "")) != "working":
				continue

			for _n in mini(int(floor(float(job.get("acc", 0.0)))), int(cfg.get("steps_a_tick", 4))):
				if stepped and Time.get_ticks_usec() >= stop_at:
					return

				stepped = true
				_dirty = true   # saved when work was done, never every frame
				job["acc"] = float(job["acc"]) - 1.0
				if _wears_a_step(job):
					_wear(t, job)   # a shaft or pit wears its tool in its step, only on a dig

				_credit(t, job)
				var sig: int = _job_sig(job)
				var went: String = str(job.get("go", "")) + str(job.get("spot", "")) + str(job.get("fetching", false)) + str(job.get("carry", "")) + str(job.get("rock", ""))
				var finished: bool = _step_job(t, job)

				if str(job.get("kind", "")) in ["build", "yard", "lot", "drop", "saw", "smith", "farm", "bake", "shaft", "mine"] \
						and str(job.get("go", "")) + str(job.get("spot", "")) + str(job.get("fetching", false)) + str(job.get("carry", "")) + str(job.get("rock", "")) != went:   # shaft: off for the timbers, or back with them; mine: to the next rock
					job["acc"] = 0.0   # the builders walk now (to the pile, or back to the site): no more steps until they stand there
					job["step_s"] = _now()   # a trip is work: Tom's crew check does not call them back for it
					break

				if finished or _job_sig(job) != sig:
					job["step_s"] = _now()   # the work mark Tom's crew check reads (S8): only a step that changed the order (and so the world)

				if finished:
					break


# True when the worker stands at his work spot (Dave 21 Dec 2026: "stuff was getting built without anyone going near it"): only a worker within
# work_near_m of it adds steps. No NPC or no spot (tests, the wagon): true.
func _at_work(rec: Dictionary, job: Dictionary) -> bool:
	if rec.is_empty() or npcs == null or not (npcs.npcs as Dictionary).has(str(rec.get("id", ""))):
		return true

	if float(npcs.npcs[str(rec["id"])].get("out_s", 0.0)) > 0.0:
		return false   # knocked out (ServerNpcs.knock_out): he lies there and adds no work (NPC same rules)

	if bool(job.get("deliver", false)):
		return true

	var spot: Vector3 = work_spot(rec)

	if spot == Vector3.INF:
		return true

	var pos: Vector3 = npcs.npcs[str(rec["id"])]["pos"]
	return Vector2(spot.x - pos.x, spot.z - pos.z).length() <= float(cfg.get("work_near_m", 3.0))


# One step of a job; true when the job is done.
func _step_job(t: Dictionary, job: Dictionary) -> bool:
	if str(job["kind"]) in ["road", "path"]:
		var lanes: Array = job.get("lanes", [0.0])   # a main road: two lanes side by side (Dave 20 Dec 2026: two wagons pass), station by station
		var seg: Dictionary = _seg(job, float(lanes[int(job["i"]) % lanes.size()]))
		job["tries"] = int(job.get("tries", 0)) + 1

		if bool(items.crew_road_station(seg, floori(float(job["i"]) / float(lanes.size())))) or int(job["tries"]) >= int(cfg.get("station_tries", 6)):
			job["i"] = int(job["i"]) + 1   # the station is done (one tree or one ground edit a step), or ground that will not take more: the next
			job["tries"] = 0
			_wear(t, job, float(cfg.get("tools", {}).get("uses_a_station", {}).get(str(job["kind"]), 0.0)))   # the hoe wears by the station, as a player's road (NPC same rules, Dave 23 Dec 2026)

		if int(job["i"]) >= int(job["n"]) * lanes.size() and (seg.get("trees", []) as Array).is_empty():
			return _finish(t, job, _built_said(t, job))

		return false

	if str(job["kind"]) == "haul":
		return _haul_step(t, job)

	if str(job["kind"]) == "farm":
		return _farm_step(t, job)

	if str(job["kind"]) == "tools":
		return _tools_step(t, job)

	if str(job["kind"]) == "fuel":
		return _fuel_step(t, job)

	if str(job["kind"]) == "log":
		return _log_step(t, job)

	if str(job["kind"]) == "mine":
		return _mine_step(t, job)

	if str(job["kind"]) == "shaft":
		return _shaft_step(t, job)

	if str(job["kind"]) == "pit":
		return _pit_step(t, job)

	if str(job["kind"]) == "cart":
		return _cart_step(t, job)

	if str(job["kind"]) == "build" and bool(job.get("bridge", false)) and int(job.get("site", -1)) < 0:
		return _bridge_place(t, job)   # the bridge's site goes down first (R-NPC-TOWN-ROADS)

	if str(job["kind"]) == "build":
		return _build_step(t, job)

	if str(job["kind"]) == "saw":
		return _saw_step(t, job)

	if str(job["kind"]) in ["wagon", "forage", "gather"]:
		return false   # the carter's and the gatherer's work is their plan (_drive, _forage_hand, _gather_hand), not steps

	if str(job["kind"]) == "smith":
		return _smith_step(t, job)

	if str(job["kind"]) == "bake":
		return TownTrades.bake_step(self, t, job)

	if int(job["row"]) < int(job["rows"]):
		var row: Dictionary = _row_seg(t, job, int(job["row"]))

		var look: int = int(job.get("look", 0))   # the row's ends and middle in turn, one a step: the flora chunks round each list their trees (trees_along)

		var blows: float = float(cfg.get("tools", {}).get("clear_blows_a_step", 3.0))
		var ws: Array = job.get("workers", [])
		var hand: Dictionary = {} if ws.is_empty() else staff.get(str(ws[int(job.get("wear_i", 0)) % ws.size()]), {})   # the worker the blow's _wear below wears
		var axe: String = _hand_tool(hand, "clear")   # NPC same rules (Dave 23 Dec 2026): the row's trees take a player's axe blows, his own axe
		var cut: int = int(items.crew_clear_trees(row, [0.0, 0.5, 1.0][look], axe if axe != "" else "no_axe", blows))

		if cut < 0:
			job["wear_i"] = int(job.get("wear_i", 0)) + 1   # no axe in his hands: no blow; the next worker's turn (Tom buys axes at the pay)
			return false

		if cut > 0 or row.has("chop"):
			_wear(t, job, blows, "axe")   # each blow wears the axe one use, as a player's chop

		if cut > 0:
			job.erase("chop")

			if str(job.get("kind", "")) == "clear":
				_wake_smith(t)   # a felled log at the centre: the camp's benches may wait for one (Lane A #2738)

			return false   # one tree a step

		if row.has("chop"):
			job["chop"] = float(row["chop"][2])   # the work on it so far: each blow is progress for Tom's crew check (S8)
			return false   # the same tree next step

		job["look"] = (look + 1) % 3

		if look == 2 and (row.get("trees", []) as Array).is_empty():
			job["row"] = int(job["row"]) + 1

		return false

	var patches: Array = job["patches"]

	if int(job["i"]) >= patches.size():
		if int(job.get("soil", 0)) > 0 and t.has("yard") and items.town_item_number("soil") > 0:
			_yard_goods(t, str(items.town_item_number("soil")), int(job["soil"]))   # the soil left over goes to the yard, not into the air
			job["soil"] = 0

		for kind in job.get("dug", {}):   # the sand, gravel or clay its cuts gave
			if int(job["dug"][kind]) > 0 and t.has("yard"):
				_yard_goods(t, str(kind), int(job["dug"][kind]))

		job.erase("dug")
		return _finish(t, job, "%s levelled" % str(job.get("name", "yard")))

	var p: Array = patches[int(job["i"])]
	var spots: Array = []
	var half: int = int(float(cfg.get("yard_patch_m", 4.0)) * 0.5)

	for i in range(-half, half + 1):
		for j in range(-half, half + 1):
			spots.append(Vector2(float(i), float(j)))

	if float(job["tries"]) == 0.0 or not job.has("patch_y"):
		var want: float = float(p[2]) if p.size() > 2 else float(job["y"])   # a wagon loop's patch: its own smoothed height (_loop_patches)
		var g: float = float(ground_height.call(float(p[0]), float(p[1]))) if ground_height.is_valid() else want
		var cut: float = float(cfg.get("yard", {}).get("max_cut_m", 1.5))
		job["patch_y"] = clampf(want, g - cut, g + cut)   # never a pit or a mound more than max_cut_m from the ground (Dave 21 Dec 2026: "a giant hole")

	if job.has("go"):   # the crew stands at the yard's soil (work_spot): a load, then back to the patch (NPC same rules, Dave 23 Dec 2026)
		var go: Dictionary = job["go"]
		job.erase("go")
		var src_now: Vector3 = _fetch_spot(t, job, "soil")

		if src_now != Vector3.INF and Vector2(src_now.x - float(go["at"][0]), src_now.z - float(go["at"][2])).length() <= 0.5:
			job["soil"] = int(job.get("soil", 0)) + (_crate_take(t, "soil", int(go["n"])) if _crate_count(t, "soil") > 0 else _pile_take(t, "soil", int(go["n"])))   # from that place only

		return false

	var soil: Dictionary = {"have": int(job.get("soil", 0))}   # the soil his shovel cut, carried to the low spots (NPC same rules, Dave 23 Dec 2026)
	var made: int = items.crew_level(Vector3(float(p[0]), float(job["patch_y"]), float(p[1])), spots, float(job["patch_y"]), int(cfg.get("level_ops", 4)), soil)
	job["soil"] = int(soil["have"])

	if soil.has("got"):   # cut sand, gravel or clay: not soil, kept to lay on the yard at the end
		var dug: Dictionary = job.get("dug", {})
		dug[str(soil["got"][0])] = int(dug.get(str(soil["got"][0]), 0)) + int(soil["got"][1])
		job["dug"] = dug

	if made > 0 and _tool_class(str(job["kind"])) == "shovel":
		_wear(t, job, float(made) * float(cfg.get("tools", {}).get("uses_an_edit", 0.25)))   # a player's Level stroke: up to 4 edits (LEVEL_MAX_OPS) for 1 wear
	job["tries"] = float(job["tries"]) + maxf(float(made), 1.0) / float(maxi(int(cfg.get("level_ops", 4)), 1))   # in full steps of level_ops edits: a step cut short by crew_level's time takes as many edits from the patch as before

	if bool(soil.get("short", false)) and (made == 0 or int(job["soil"]) <= 0) and t.has("yard"):
		var src: Vector3 = _fetch_spot(t, job, "soil")

		if src != Vector3.INF:   # too little soil for the next fill: the crew walks to the yard's soil and carries a load back, as a player would
			job["go"] = {"n": int(cfg.get("yard", {}).get("soil_carry", 20)), "at": [src.x, src.y, src.z]}
			_dirty = true
			return false   # the patch stays: they fill on when back (patch_tries bounds the trips a patch)

	if bool(soil.get("short", false)):
		job["short"] = true   # this patch has low ground the crew had no soil for

	if made == 0 or float(job["tries"]) >= float(cfg.get("patch_tries", 12)):
		# A patch left low for want of soil goes to the back of the list once: the cuts of the patches after it may pay for it. Soil still
		# short after that, and none in the yard to carry: the low ground stays.
		var first: int = int(job.get("first", patches.size()))   # the patches before any went to the back

		if bool(job.get("short", false)) and int(job["i"]) < first:
			job["first"] = first
			patches.append(p)

		job.erase("short")
		job["i"] = int(job["i"]) + 1   # level (or taking no more): the next patch
		job["tries"] = 0

	return false


# The haulers pick up the logs the road and the yard's clearing left lying near this stop and lay them on the yard's piles, one pile per log kind
# in a row along the yard's far end (Dave 19 Dec 2026: "the logs can be piled up along outside the building on the warehouse lot").
func _haul_step(t: Dictionary, job: Dictionary) -> bool:
	var stops: Array = job["stops"]

	if int(job["i"]) >= stops.size():
		return _finish(t, job, "logs hauled to the yard")

	var stop: Array = stops[int(job["i"])]
	var taken: Array = items.crew_take_logs(_v3(Vector2(float(stop[0]), float(stop[1]))), float(cfg.get("haul_reach_m", 8.0)), int(cfg.get("haul_logs_a_step", 4)))

	if taken.is_empty():
		job["i"] = int(job["i"]) + 1   # nothing left here: the next stop
		return false

	for row in taken:
		_yard_logs(t, int(row[0]), int(row[1]))

	return false


# Lays `count` logs of item `number` on the yard's pile of that kind (one pile per kind along the yard's far end).
func _yard_logs(t: Dictionary, number: int, count: int) -> void:
	var y: Dictionary = t["yard"]
	var piles: Dictionary = y.get("piles", {})
	var dir: Vector2 = Vector2.from_angle(float(y["dir"]))
	var kind: String = str(number)

	if not piles.has(kind):
		piles[kind] = -1

	var order: Array = y.get("pile_order", [])

	if not order.has(kind):
		order.append(kind)   # each kind keeps its slot along the yard's end (the saved piles Dictionary comes back sorted)
		y["pile_order"] = order

		if items.crew_log_hardwood(number):
			var hard: Array = y.get("hard", [])
			hard.append(kind)
			y["hard"] = hard

	piles[kind] = items.crew_pile_logs(int(piles[kind]), _pile_spot(y, order.find(kind)), number, count, -dir.orthogonal().angle(), str(t["id"]))
	t["logs_piled"] = int(t.get("logs_piled", 0)) + count
	y["piles"] = piles
	_wake_smith(t)


# Log pile slot k along the yard's far end, 4 m apart. With the yard's kinds known (_yard_logs: y["hard"]), the hardwood piles fill the far
# end from one side and the softwood piles from the other (Dave 21 Dec 2026: "different areas for hardwood vs softwood"), one pile a kind.
func _pile_spot(y: Dictionary, k: int) -> Vector3:
	var dir: Vector2 = Vector2.from_angle(float(y["dir"]))
	var order: Array = y.get("pile_order", [])
	var hard: Array = y.get("hard", [])
	var across: float = -float(y["half_w"]) + 4.0 + 4.0 * float(k)

	if k >= 0 and k < order.size():
		var mine: Array = order.filter(func(kind): return hard.has(kind) == hard.has(order[k]))
		var n: int = mine.find(order[k])
		across = (float(y["half_w"]) - 4.0 - 4.0 * float(n)) if hard.has(order[k]) else (-float(y["half_w"]) + 4.0 + 4.0 * float(n))

	return _v3(Vector2(float(y["x"]), float(y["z"])) + dir * (float(y["half_l"]) - 4.0) + dir.orthogonal() * across)


# Where the wagon stands to unload in the yard: on its loop, on the goods side (the near end).
func _yard_unload_spot(y: Dictionary) -> Vector2:
	var dir: Vector2 = Vector2.from_angle(float(y["dir"]))
	return Vector2(float(y["x"]), float(y["z"])) - dir * float(cfg.get("yard", {}).get("loop_r", 14.0))


# The manager's sale (Dave 19 Dec 2026: the manager sells to the vendors, to keep them stocked and fill the town's coffers; the coffers pay the
# workers). Once a game day from sell_hour, if the manager is paid: up to sell_logs_a_day logs off the yard's piles to the trader with the
# fullest purse, at the price a trader pays anyone. Logs he will not take go back on their pile.
func _sell(now: float, working: Array = []) -> void:   # working: the towns on shift now (tick); [] = every town
	if trade == null or items == null or fposmod(now, DAY_S) / 3600.0 < float(cfg.get("sell_hour", 10.0)):
		return

	for t in (working if not working.is_empty() else towns):
		if int(t.get("sold_day", -1)) >= _day(now) or not t.has("yard"):
			continue

		var manager: String = ""

		for id in t["staff"]:
			if str(staff.get(str(id), {}).get("role", "")) == "manager":
				manager = str(id)

		if manager == "" or not _working_today(staff.get(manager, {})):
			continue

		t["sold_day"] = _day(now)
		t["lot_due"] = _day(now)   # Tom walks it (Dave 21 Dec 2026: "the npcs will actually have to do the actions on the server"): _sell_round
		_dirty = true


# The share of the yard's goods Tom sells (Dave 19 Dec 2026: "In the beginning, they sell anything to make money. Until they can afford to set
# up their own Blacksmith and sawmill. After that, they don't have to sell stuff off anymore. But they [sell] a little bit like 10% or 20%
# for the sake of the economy."; "...a number that Tom has to decide every month"): all until the town has both works (t "works": blacksmith and
# sawmill, a later stage). Then Tom sets the share once a game month (works_sell.month_days) from the town's needs: works_sell.most when the
# funds hold works_sell.low_days of wages or less, works_sell.least at works_sell.high_days or more, in a straight line between.
func _sell_part(t: Dictionary) -> float:
	var works: Array = t.get("works", [])

	if not (works.has("blacksmith") and works.has("sawmill")):
		return 1.0

	var ws: Dictionary = cfg.get("works_sell", {})
	var month: int = floori(float(_day(_now())) / float(maxi(int(ws.get("month_days", 30)), 1)))

	if int(t.get("sell_month", -1)) != month or not t.has("sell_part"):
		var wages: int = 0

		for id in t["staff"]:
			wages += int(staff.get(str(id), {}).get("wage_copper", 0))

		var days: float = float(t["funds_copper"]) / float(maxi(wages, 1))
		var w: float = clampf(inverse_lerp(float(ws.get("low_days", 7.0)), float(ws.get("high_days", 30.0)), days), 0.0, 1.0)
		t["sell_part"] = lerpf(float(ws.get("most", 0.2)), float(ws.get("least", 0.1)), w)
		t["sell_month"] = month
		_dirty = true
		_log(t, "Tom: this month the town sells %d percent of its goods (funds hold %.0f days of wages)" % [int(round(float(t["sell_part"]) * 100.0)), days])

	return float(t["sell_part"])


# The whole deal in one call (tests; Tom's own sale walks it: _sell_round): load the lot at the yard, sell it to `sell_to`, put the rest back.
func _sell_kinds(t: Dictionary, manager: String, kinds: Array, goods: bool, left: int) -> void:
	var lot: Array = _load_lot(t, kinds, goods, left)
	var buyers: Array = (cfg.get("sell_to", trade.traders()) as Array).filter(func(b): return not staff.has(str(b)))
	buyers.sort_custom(func(a, b) -> bool: return trade.town_budget(str(a)) > trade.town_budget(str(b)))   # the most to spend on town goods first (E7)

	for npc_id in buyers:
		_sell_lot_to(t, lot, str(npc_id), str(staff.get(manager, {}).get("name", "Tom")))

	_unload_lot(t, lot)


# Tom at the yard takes the day's sale lot off the piles of these kinds (log piles, or the goods piles when `goods`): up to `left` items, the
# goods the town keeps for its works left on their piles, only the month's share (_sell_part) of the rest. Rows [kind, item number, count, goods].
func _load_lot(t: Dictionary, kinds: Array, goods: bool, left: int) -> Array:
	var y: Dictionary = t["yard"]
	var piles: Dictionary = y.get("piles", {})
	var lot: Array = []

	for kind in kinds:
		if left <= 0:
			break

		var at: Vector3 = _goods_spot(y, kinds.find(kind)) if goods else _pile_spot(y, kinds.find(kind))
		var pile: int = items.crew_pile_find(int(piles.get(kind, -1)), at, int(kind), str(t["id"]))
		var keep: int = _keep_ore(t, items.town_item_id(int(kind))) if goods else 0
		var took: Array = items.crew_pile_take(pile, str(t["id"]), mini(left, items.crew_pile_count(pile, str(t["id"])) - keep)) if keep > 0 else items.crew_pile_take(pile, str(t["id"]), left)

		if int(took[1]) <= 0:
			continue

		var offer: int = int(ceil(float(took[1]) * _sell_part(t)))

		if offer < int(took[1]):   # the share he does not sell stays on the pile
			_put_back(t, str(kind), int(took[0]), int(took[1]) - offer, goods)

		lot.append([str(kind), int(took[0]), offer, goods])
		left -= offer

	return lot


# Tom at vendor `npc_id`: that vendor buys what he will of the lot (a vendor out of coin or at his day's limit takes less: Dave 20 Dec 2026).
func _sell_lot_to(t: Dictionary, lot: Array, npc_id: String, who: String) -> void:
	for row in lot:
		var item: String = items.town_item_id(int(row[1]))

		if int(row[2]) <= 0 or not trade.town_buys(npc_id, item):
			continue

		var deal: Array = trade.town_sell(npc_id, item, int(row[2]))

		if int(deal[0]) > 0:
			row[2] = int(row[2]) - int(deal[0])
			t["funds_copper"] = int(t["funds_copper"]) + int(deal[1])
			_book(t, "sale", item, int(deal[0]), npc_id, int(deal[1]))
			t["goods_sold"] = true   # the first yard sale: Tom's buys keep back only tools.tool_reserve_days from now (_buy_reserve)
			_dirty = true
			_log(t, "%s sold %d %s to %s for %d copper; funds %d copper" % [who, int(deal[0]), item, npc_id, int(deal[1]), int(t["funds_copper"])])


# What is left of the lot goes back on its yard piles.
func _unload_lot(t: Dictionary, lot: Array) -> void:
	for row in lot:
		if int(row[2]) > 0:
			_put_back(t, str(row[0]), int(row[1]), int(row[2]), bool(row[3]))
			row[2] = 0


func _put_back(t: Dictionary, kind: String, number: int, n: int, goods: bool) -> void:
	var y: Dictionary = t["yard"]
	var piles: Dictionary = y.get("piles", {})
	var k: int = maxi((y.get("goods" if goods else "pile_order", []) as Array).find(kind), 0)
	var at: Vector3 = _goods_spot(y, k) if goods else _pile_spot(y, k)
	var pile: int = items.crew_pile_find(int(piles.get(kind, -1)), at, number, str(t["id"]))

	if goods:
		piles[kind] = items.crew_pile_goods(pile, at, number, n, str(t["id"]))
	else:
		piles[kind] = items.crew_pile_logs(pile, at, number, n, -Vector2.from_angle(float(y["dir"])).orthogonal().angle(), str(t["id"]))

	y["piles"] = piles


# Goods the town keeps for its own works (make before buy, Dave 20 Dec 2026; Lane A #2728: Tom sold the miners' iron ore before the Improved
# smelter stood, then iron ingots and glass panes the sites waited for): once the smithy stands, Tom sells only what a pile holds over keep_ore
# of an ore a smelter uses, of what a smelter makes (ingots, glass), or of a part a smith makes. 0: not such a good.
func _keep_ore(t: Dictionary, item: String) -> int:
	var hc: Dictionary = cfg.get("hauling", {})

	if bool(t.get("carting", false)) and int(t.get("sleighs", 0)) < int(hc.get("sleighs", 1)):   # the log sleigh's goods stay in town until it is made
		for g in hc.get("sleigh_goods", []):
			if str(g[0]) == item or (str(g[0]) == "twine" and item == "plant_fibre"):
				return int(g[1]) * (_twine_fibre() if item == "plant_fibre" else 1)

	if (cfg.get("fisher", {}).get("keep", []) as Array).has(item):
		return int(cfg.get("keep_ore", 200))   # the larder's fish and the tanner's bark stay in town (T6)

	if str(t.get("tanner_shop", {}).get("state", "")) == "built" and (cfg.get("tanner", {}).get("keep", []) as Array).has(item):
		return int(cfg.get("keep_ore", 200))   # the tanner's hides and bark stay in town once his shop stands

	var store: Dictionary = cfg.get("farm", {}).get("food_store", {})

	if (cfg.get("forage", {}).get("foods", []) as Array).has(item) or (store.get("foods", []) as Array).has(item):
		var season: String = str(items._season_of(Vector3(float(t.get("x", 0.0)), 0.0, float(t.get("z", 0.0))))) if items != null and items.has_method("_season_of") else ""   # the town's own season (half a year off across the equator)
		return int(store.get("winter_keep", 200)) if (store.get("seasons", []) as Array).has(season) else int(cfg.get("forage", {}).get("larder_keep", 200))   # the town's food store: Tom sells only what is over it, more kept for the winter (T3c)

	if not (t.get("works", []) as Array).has("blacksmith") or (cfg.get("free_goods", []) as Array).has(item):
		return 0

	if _smith_makes_list(t).has(item) or (cfg.get("keep_goods", []) as Array).has(item):   # keep_goods: iron chunks work as iron ingots
		return int(cfg.get("keep_ore", 200))

	for w in SMELTERS:
		var sm: Dictionary = cfg.get("works", {}).get(w, {}).get("smelt", {})

		for out in sm:
			if str(out) == item or str(sm[out].get("ore", "")) == item:
				return int(cfg.get("keep_ore", 200))

	return 0


func _finish(t: Dictionary, job: Dictionary, what: String) -> bool:
	job["done"] = true
	job["state"] = "done"
	job["workers"] = []   # each takes the next order on its next step

	if what != "":
		_log(t, what)

	return true


# The town log line for a road or path order done: a road section is several straight pieces under one name, so it says "built" once, when
# its last piece is done ("" for the others; the cloud town sim, 22 Dec 2026, logged each Sea Lane section two times).
func _built_said(t: Dictionary, job: Dictionary) -> String:
	var name: String = str(job.get("name", "road to the yard"))

	for other in t.get("jobs", []):
		if str(other.get("id", "")) != str(job.get("id", "")) and str(other.get("kind", "")) == str(job.get("kind", "")) and str(other.get("name", "")) == name and str(other.get("state", "")) != "done":
			return ""

	return "%s built" % name


# --- The farm (trade stage T3a, Town_Trades_Design.md 3.4; Dave 22 Dec 2026: "farmers once told by pax where to build their farms and how
# much land they can use ... grow large gardens planted and rotating crops from each season appropriately ... when they harvest they should use
# the right tools"). Build plan: /mnt/project-files/town-trades/T3_Farm_Plan.md (T3a: no money yet; T3b the lease and sales, T3c the
# farmstead and the food store, T3d bees). ---

# Pax's farm and its farmer, from _hire_next (settings: town.json farm): once farm.after_works stand, Pax looks for a field (a few spots a tick); the workers clear
# and level it as a building's lot; then Tom hires the farmer, who brings his start seed (the town pays its value from the funds).
func _farm_tick(t: Dictionary) -> void:
	var fc: Dictionary = cfg.get("farm", {})

	if fc.is_empty() or not _has_role(t, "planner") or _rows_of("farmer").is_empty() or items == null or not items.has_method("crew_till_block"):
		return   # (a test's fake item server without the field calls: no farm)

	for need in fc.get("after_works", ["blacksmith"]):
		if not (t.get("works", []) as Array).has(str(need)):
			return

	var farms: Array = t.get("farms", [])

	if farms.is_empty():
		var seek: Dictionary = t.get("farm_seek", {})

		if _day(_now()) < int(seek.get("retry_day", 0)):
			return

		seek["tick"] = int(seek.get("tick", 0)) + 1
		t["farm_seek"] = seek

		if posmod(int(seek["tick"]), maxi(int(fc.get("seek_every_ticks", 3)), 1)) == 0:
			_seek_farm(t, fc)

		return

	if not _has_role(t, "farmer") and _done(t, "%s_farm_lot0" % t["id"]):
		_start_farmer(t, fc)

	if _has_role(t, "farmer"):
		_farmstead_tick(t, fc)

	for k in farms.size():   # a bee errand he never reached in a day (a hive across water): dropped, so the field is worked again
		var job: Dictionary = _farm_job(t, k)

		if job.has("bee_go") and _day(_now()) > int(job.get("bee_go_day", 0)) + 1:
			if job.has("bee_hive"):
				job["bee_skip"] = ((job.get("bee_skip", []) as Array) + [int(job["bee_hive"][0])]).slice(-8)   # not that hive again

			if str(job["bee_go"]) == "honey":
				job["honey_day"] = _day(_now()) + int(cfg.get("farm", {}).get("bees", {}).get("collect_days", 2))

			for key in ["bee_go", "bee_go_day", "bee_hive", "spot"]:
				job.erase(key)

			job["bee_day"] = _day(_now())
			_log(t, "the farmer could not reach his bee errand; he leaves the bees till tomorrow")


# The field's spots: beside each main road's points belt_m from the founding stone (River Rd first: water for a trench later), side_m off the
# road, its long side along the road on a quarter turn (axis-aligned, as a tilled block). First fit, looks_a_tick a tick; none: again after retry_days.
func _seek_farm(t: Dictionary, fc: Dictionary) -> void:
	var seek: Dictionary = t["farm_seek"]

	if not seek.has("spots"):
		var spots: Array = []
		var stone: Vector2 = Vector2(float(t["x"]), float(t["z"]))
		var roads: Array = (t.get("roads", []) as Array).duplicate()
		roads.sort_custom(func(a, b): return str(a.get("to", "")) == "fresh" and str(b.get("to", "")) != "fresh")

		for road in roads:
			var pts: Array = road.get("points", [])

			for k in range(1, pts.size()):
				var p: Vector2 = Vector2(float(pts[k][0]), float(pts[k][1]))
				var d: float = p.distance_to(stone)

				if d < float((fc.get("belt_m", [120, 250]) as Array)[0]) or d > float((fc.get("belt_m", [120, 250]) as Array)[1]):
					continue

				var along: Vector2 = (p - Vector2(float(pts[k - 1][0]), float(pts[k - 1][1]))).normalized()
				var dir: float = 0.0 if absf(along.x) >= absf(along.y) else PI * 0.5   # the long side along the road, on a quarter turn

				for side in [1.0, -1.0]:
					for off in fc.get("side_m", [15.0, 22.0, 30.0]):
						var mid: Vector2 = p + along.orthogonal() * side * float(off)
						spots.append([mid.x, mid.y, dir])

		seek["spots"] = spots
		seek["i"] = 0

	var spots_all: Array = seek["spots"]
	var size: Array = fc.get("field_m", [20, 10])

	for _n in int(fc.get("looks_a_tick", 3)):
		if int(seek["i"]) >= spots_all.size():
			seek.erase("spots")
			seek["retry_day"] = _day(_now()) + int(fc.get("retry_days", 2))
			_log(t, "Pax found no place for the farm's field (%d spots looked at); he looks again on day %d" % [spots_all.size(), int(seek["retry_day"]) + 1])
			return

		var sp: Array = spots_all[int(seek["i"])]
		seek["i"] = int(seek["i"]) + 1
		var rect: Dictionary = {"x": float(sp[0]), "z": float(sp[1]), "dir": float(sp[2]), "half_l": float(size[0]) * 0.5, "half_w": float(size[1]) * 0.5}
		var why: String = _farm_spot_refusal(t, fc, rect)

		if why != "":
			continue

		var k: int = (t.get("farms", []) as Array).size()
		var farms: Array = t.get("farms", [])
		farms.append({"rect": rect, "blocks": [], "last": {}})
		t["farms"] = farms
		_level_lot(t, "farm", k, rect, "the farm's field")
		t["jobs"].back()["prio"] = int(fc.get("prio", 485)) - 5   # the field is no town works: its lot takes the farm's own prio
		t["jobs"].append({"id": "%s_farm%d" % [t["id"], k], "kind": "farm", "name": "the farm", "farm": k, "at": [rect["x"], rect["z"]], "prio": int(fc.get("prio", 485)),
			"after": ["%s_farm_lot%d" % [t["id"], k]], "stock": {}, "pack": {}})
		_order_ready(t["jobs"].back())
		t.erase("farm_seek")
		_dirty = true
		_log(t, "Pax laid out the farm's field at %d, %d (%d x %d m)" % [int(rect["x"]), int(rect["z"]), int(size[0]), int(size[1])])
		return


# Why a field rect will not do ("" when it does): the cheap tests first.
func _farm_spot_refusal(t: Dictionary, fc: Dictionary, rect: Dictionary) -> String:
	if _lot_on_road(t, rect, float(fc.get("road_clear_m", 4.0))):
		return "road"

	var mine: Rect2 = _lot_box(rect).grow(float(fc.get("clear_m", 30.0)))   # 30 m from the other lots, the yard and the other farms

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) == "lot" and job.has("rect") and mine.intersects(_lot_box(job["rect"])):
			return "lot"

	for l in t.get("lots", []):
		if mine.intersects(_lot_box(l["rect"])):
			return "house lot"

	if t.has("yard") and mine.intersects(_lot_box(t["yard"])):
		return "yard"

	var c: Vector2 = Vector2(float(rect["x"]), float(rect["z"]))

	if c.distance_to(Vector2(float(t["x"]), float(t["z"]))) < float(t.get("radius_m", cfg.get("radius_m", 100.0))) + maxf(float(rect["half_l"]), float(rect["half_w"])):
		return "in town"

	var hr: Array = _height_range(c, maxf(float(rect["half_l"]), float(rect["half_w"])))

	if float(hr[1]) - float(hr[0]) > float(fc.get("max_slope_m", 1.5)):
		return "steep"

	return _wet_or_built(t, rect)


# "water" when the rect's middle or a corner is wet, "built" when a player's building is near it, else "".
func _wet_or_built(t: Dictionary, rect: Dictionary) -> String:
	var c: Vector2 = Vector2(float(rect["x"]), float(rect["z"]))
	var l2: Vector2 = Vector2.from_angle(float(rect["dir"])) * float(rect["half_l"])
	var w2: Vector2 = Vector2.from_angle(float(rect["dir"])).orthogonal() * float(rect["half_w"])

	for p in [c, c + l2 + w2, c + l2 - w2, c - l2 + w2, c - l2 - w2]:
		if _wet(p):
			return "water"

	if items != null and items.has_method("crew_built_near") and items.crew_built_near(_v3(c), maxf(float(rect["half_l"]), float(rect["half_w"])) + 2.0, str(t["id"])):
		return "built"

	return ""


# Tom hires the farmer once the field is cleared and level. He brings his start seed (farm.start_seed); the town pays its value from the
# funds (bought from outside sellers, not free: no vendor shelf holds a sale lot of seed; T3b puts it on his lease).
func _start_farmer(t: Dictionary, fc: Dictionary) -> void:
	var cost: int = 0
	var bag: Dictionary = cfg.get("farm", {}).get("start_seed", {})

	for item in bag:
		cost += _lot_value(str(item), int(bag[item]))

	if int(t.get("funds_copper", 0)) < cost + _wages_a_day(t) * int(fc.get("hire_days", 1)):
		return

	var rec: Dictionary = _hire_role(t, "farmer")

	if rec.is_empty():
		return

	t["funds_copper"] = int(t.get("funds_copper", 0)) - cost
	var job: Dictionary = _farm_job(t, 0)
	var lc: Dictionary = fc.get("lease", {})
	var price: int = int(lc.get("field_copper", 0)) + cost   # T3b (Dave 22 Dec 2026: "they get a lease for the land from the town"): the land and the start seed
	rec["ledger_extra"] = {"lease_price": price, "lease_paid": 0, "lease_left": price}

	for item in bag:
		job["stock"][str(item)] = int(job["stock"].get(str(item), 0)) + int(bag[item])

	if roster_changed.is_valid():
		roster_changed.call()

	_dirty = true
	_log(t, "%s brought his start seed (%s) for %d copper from the funds; his lease is %d copper" % [str(rec["name"]), ", ".join(bag.keys().map(func(k): return "%d %s" % [int(bag[k]), str(k)])), cost, price])


# The value (W) of n of an item: items.json value is the price of one sell_lot.
func _lot_value(item: String, n: int) -> int:
	if items == null or not ("table" in items) or items.table == null:
		return 0

	var e: Dictionary = items.table.entry(item)
	return ceili(float(e.get("value", 0)) * float(n) / float(maxi(int(e.get("sell_lot", 1)), 1)))


func _farm_job(t: Dictionary, k: int) -> Dictionary:
	for job in t.get("jobs", []):
		if str(job["id"]) == "%s_farm%d" % [t["id"], k]:
			return job

	return {}


# The field's two 10 x 10 m blocks: their middles along the field's long side.
static func _farm_centres(f: Dictionary) -> Array:
	var r: Dictionary = f["rect"]
	var dir: Vector2 = Vector2.from_angle(float(r["dir"]))
	var c: Vector2 = Vector2(float(r["x"]), float(r["z"]))
	var n: int = maxi(int(round(float(r["half_l"]) * 2.0 / 10.0)), 1)
	var out: Array = []

	for i in n:
		out.append(c + dir * (-float(r["half_l"]) + 5.0 + 10.0 * float(i)))

	return out


# One step of the farmer (no saved phases: each step reads the field and his pack, so a restart, a night or a day off changes nothing). The
# first that applies: till a missing block; thresh the sheaves in his pack; carry a full pack to the yard; harvest up to cells_a_step ripe
# square metres; sow empty ones in season; carry what is left. Nothing to do: the order waits for the next day. The step is never "done".
func _farm_step(t: Dictionary, job: Dictionary) -> bool:
	var farms: Array = t.get("farms", [])
	var k: int = int(job.get("farm", 0))

	if items == null or k >= farms.size() or bool(job.get("deliver", false)) or int(job.get("blocked_day", -1)) >= _day(_now()):
		return false   # the pack is on its way to the yard, or nothing to do today (more steps of this tick wait)

	for num in job.get("held", {}):   # back from the yard: the sheaves he kept to thresh
		job["pack"][num] = int(job["pack"].get(num, 0)) + int(job["held"][num])

	job.erase("held")
	var f: Dictionary = farms[k]
	var fc: Dictionary = cfg.get("farm", {})
	var tid: String = str(t["id"])
	var most: int = int(fc.get("cells_a_step", 10))
	var blocks: Array = f.get("blocks", [])
	var centres: Array = _farm_centres(f)

	for i in centres.size():   # 1. till
		while blocks.size() <= i:
			blocks.append(0)

		f["blocks"] = blocks

		if (int(blocks[i]) != 0 and not items.crew_cells(int(blocks[i]), tid).is_empty()) or int(job.get("till_day", -1)) >= _day(_now()):
			continue   # tilled, or it could not be tilled today: the other block's work goes on

		var c: Vector2 = centres[i]
		job["spot"] = [c.x, c.y]
		var id: int = items.crew_till_block(c, float(ground_height.call(c.x, c.y)) if ground_height.is_valid() else 0.0, 0, tid)

		if id != 0:
			_wear(t, job, float(fc.get("till_wear", 1.0)))   # NPC same rules: a player's block till wears the hoe once (_till_block, "dig")

		for found in (items.crew_find_kind(_v3(c), 1.0, "tilled_block") if id == 0 else []):   # tilled before a restart that lost the town's record
			if not items.crew_cells(int(found), tid).is_empty():
				id = int(found)

		if id == 0:
			job["till_day"] = _day(_now())
			_log(t, "the farm's field block %d cannot be tilled (a bed or building in the way, or the ground); the farmer tries again tomorrow" % (i + 1))
			return false

		blocks[i] = id
		_dirty = true
		_log(t, "the farmer tilled the farm's field block %d" % (i + 1))
		return false

	if _farm_thresh(t, job):   # 2. thresh the sheaves he cut
		return false

	if _farm_pack_kg(job) >= float(fc.get("carry_kg", 40.0)):   # 3. a full pack to the yard
		if _farm_to_yard(job):
			return false

	var did: int = 0
	var tools: Array = _farmer_tools(job)
	var stand: Vector2 = _farm_stand(job)   # NPC same rules: he works only the square metres within a player's reach (farm.reach_m) of where he stands
	var reach: float = float(fc.get("reach_m", 4.5))
	var walk_to: Array = []
	var swung: String = ""

	for i in blocks.size():   # 4. harvest
		var cells: Array = items.crew_cells(int(blocks[i]), tid)

		for c in cells.size():
			if did >= most:
				break

			if str(cells[c][0]) != "" and int(cells[c][1]) >= 3:
				if Vector2(cells[c][2].x, cells[c][2].z).distance_to(stand) > reach:
					if walk_to.is_empty():
						walk_to = [cells[c][2].x, cells[c][2].z]

					continue

				var tool_cls: String = str(items.crew_harvest_tool(str(cells[c][0]))) if items.has_method("crew_harvest_tool") else "hand"

				for got in items.crew_harvest(int(blocks[i]), c, tools, tid):
					_farm_keep(t, job, str(got[0]), int(got[1]))

				if tool_cls != "hand" and swung == "":
					swung = tool_cls if tools.has(tool_cls) else ("scythe" if tool_cls == "sickle" and tools.has("scythe") else "")

				did += 1

	if did > 0:
		job["harvested"] = int(job.get("harvested", 0)) + did

		if swung != "":
			_wear(t, job, 1.0, swung)   # one sickle or scythe swing for the step's square metres, as a player's swath swing (harvest: once for the circle)

		return false

	if not walk_to.is_empty():
		job["spot"] = walk_to   # he walks to the next ripe square metre
		_dirty = true
		return false

	var waits: String = "the crops grow"

	for i in blocks.size():   # 5. sow
		var cells: Array = items.crew_cells(int(blocks[i]), tid)
		var empty: int = cells.filter(func(cell): return str(cell[0]) == "").size()

		if empty == 0:
			continue

		var at: Vector3 = _v3(centres[mini(i, centres.size() - 1)])
		var pick: Array = _farm_seed(job, f, i, empty == cells.size(), at)
		var sow_id: String = str(pick[1]) if not pick.is_empty() else ""

		if sow_id == "":
			if _farm_buy_seed(t, job, f, i, empty, empty == cells.size(), at):
				return false   # to the yard for seed, or bought it

			waits = "not the season to sow" if not _farm_seed(job, f, i, empty == cells.size(), Vector3.INF).is_empty() else "no seed for the empty ground"
			continue

		var need: int = maxi(int(items.crew_sow_count(sow_id)), 1)
		var walk_here: bool = false

		for c in cells.size():
			if did >= most or int(job["stock"].get(sow_id, 0)) < need:
				break

			if str(cells[c][0]) != "":
				continue

			if Vector2(cells[c][2].x, cells[c][2].z).distance_to(stand) > reach:
				if walk_to.is_empty():
					walk_to = [cells[c][2].x, cells[c][2].z]
					walk_here = true

				continue

			var why: String = items.crew_sow(int(blocks[i]), c, sow_id, tid)

			if why == "season":
				waits = "not the season to sow"

				if walk_here:
					walk_to = []   # this block cannot be sown now: no walk for it

				break

			if why == "":
				job["stock"][sow_id] = int(job["stock"][sow_id]) - need
				f["last"][str(i)] = str(pick[0])   # the block's crop now (the next empty block turns to another)
				did += 1

		if did > 0 or not walk_to.is_empty():
			break   # one block at a time: its own crop on all of it before the next block takes its turn

	if did > 0:
		job["sown"] = int(job.get("sown", 0)) + did
		_wear(t, job, 1.0)   # NPC same rules: a player's Plant grid click wears the hoe once (plant_grid)
		return false

	if not walk_to.is_empty():
		job["spot"] = walk_to   # he walks to the next empty square metre
		_dirty = true
		return false

	if _farm_bees(t, job, f):   # 6. the bees: a smoker, wild hives, Wooden beehives at the field's edge, their honey (T3d)
		return false

	if not (job.get("pack", {}) as Dictionary).is_empty():   # 7. nothing else to do: the rest of the pack to the yard
		if _farm_to_yard(job):
			return false

	job["blocked_day"] = _day(_now())   # 8. nothing to do today: the crop grows, the season is wrong, or no seed
	job.erase("spot")
	_log(t, "the farm waits: %s" % waits)
	return false


# The farmer's bees (trade stage T3d; Dave 22 Dec 2026: "if they can find any be hives around they should gather them up using the smoker and
# build some be hives around their gardens to improve yeilds"), when the field has no other work. In order: he makes his Bee smoker by hand
# (its recipe: a clay pot from the town's clay, bark and twine he gathers); he looks for a wild hive within reach (bees.seek_m of the field),
# walks there and takes it with the lit smoker (a plant fibre burnt); he builds a Wooden beehive at the field's edge (its blueprint: the wild
# hive, lumber and twine from the town's stock) until bees.hives stand. Every bees.collect_days he takes their honey and wax to the yard.
# Nothing of it to do today (no clay, no wild hive near): false, and bees wait till tomorrow. -> true when he did a bee step.
func _farm_bees(t: Dictionary, job: Dictionary, f: Dictionary) -> bool:
	var bc: Dictionary = cfg.get("farm", {}).get("bees", {})
	var today: int = _day(_now())

	if bc.is_empty() or not items.has_method("crew_find_wild_hive"):
		return false

	var hives: Array = (f.get("hives", []) as Array).filter(func(id): return items.crew_site_needs(int(id)).has("built"))
	f["hives"] = hives

	if not hives.is_empty() and today >= int(job.get("honey_day", 0)):   # the honey
		if not _farm_go(job, "honey", items.crew_item_pos(int(hives[0]))):
			return true

		var got: Array = []

		for id in hives:
			for row in items.crew_hive_collect(int(id), str(t["id"])):
				job["pack"][str(items.town_item_number(str(row[0])))] = int(job["pack"].get(str(items.town_item_number(str(row[0]))), 0)) + int(row[1])
				got.append("%d %s" % [int(row[1]), str(row[0])])

		job["honey_day"] = today + int(bc.get("collect_days", 2))
		_log(t, "the farmer took %s from the beehives" % (", ".join(got) if not got.is_empty() else "nothing (no honey yet)"))
		return true

	if hives.size() >= int(bc.get("hives", 2)) or int(job.get("bee_day", -1)) >= today:
		return false

	var farmer: Dictionary = staff.get(str((job.get("workers", []) as Array).front()) if not (job.get("workers", []) as Array).is_empty() else "", {})

	if tools_of(farmer, "smoker") <= 0:   # 1. his smoker, made by hand
		var was: int = _bench_size(job)
		var made: int = _build_make(t, job, str(bc.get("smoker", "bee_smoker_dark")), 0)

		if made > 0 and not farmer.is_empty():
			(farmer["tools"] as Array).append({"id": str(bc.get("smoker", "bee_smoker_dark")), "class": "smoker", "uses": 1.0e6})
			_log(t, "%s made a Bee smoker" % str(farmer.get("name", "the farmer")))
			return true

		if made <= 0 and _bench_size(job) == was:
			job["bee_day"] = today
			_log(t, "the farmer cannot make a Bee smoker yet (no clay pot or clay in the town's stock)")
			return false

		return true

	if int(job["stock"].get("wild_beehive", 0)) <= 0:   # 2. a wild hive
		if not job.has("bee_hive"):
			var c: Dictionary = f["rect"]
			var found: Array = items.crew_find_wild_hive(_v3(Vector2(float(c["x"]), float(c["z"]))), float(bc.get("seek_m", 250.0)), float(bc.get("reach_m", 2.5)), job.get("bee_skip", []))

			if found.is_empty():
				job["bee_day"] = today
				_log(t, "the farmer found no wild hive within reach (%d m); he looks again tomorrow" % int(bc.get("seek_m", 250.0)))
				return false

			job["bee_hive"] = [int(found[0]), found[1].x, found[1].y, found[1].z]

		var h: Array = job["bee_hive"]

		if not _farm_go(job, "hive", Vector3(float(h[1]), float(h[2]), float(h[3]))):
			return true

		job.erase("bee_hive")

		if _build_take(t, job, "plant_fibre", 1) > 0 and items.crew_take_hive(int(h[0])):   # the smoker's fill
			job["stock"]["wild_beehive"] = int(job["stock"].get("wild_beehive", 0)) + 1
			_log(t, "the farmer smoked a wild hive calm and took it")

		return true

	if tools_of(farmer, "hammer") <= 0 and not farmer.is_empty():   # NPC same rules: a blueprint is built with a hammer in hand
		job["bee_day"] = today
		_log(t, "the farmer has no hammer to build a beehive")
		return false

	for row in bc.get("cost", [["lumber", 4], ["twine", 2]]):   # 3. the beehive's goods: in his hands before he goes to its spot
		var item: String = str(row[0])
		var have: int = int(job["stock"].get(item, 0))

		if have >= int(row[1]):
			continue

		if (cfg.get("free_goods", []) as Array).has(item):
			job["stock"][item] = int(row[1])   # a free good (row 19 of the same-rules audit, its own fix)
			continue

		var sp: Dictionary = _smith_spot(t, {}, item)   # NPC same rules: fetched in person from its place (a crate or a goods pile)

		if sp.is_empty():
			var made: int = _build_make(t, job, item, 0)   # none in store: a part made by its recipe (twine from his own fibre, farm.bees.gather)

			if made > 0:
				job["stock"][item] = have + made
				return true

			job["bee_day"] = today
			_log(t, "the farmer waits for %s to build a beehive" % item)
			return false

		if sp["at"] != Vector3.INF and not _farm_go(job, "get_" + item, sp["at"]):
			return true

		job["stock"][item] = have + _smith_take_at(t, {}, item, int(row[1]) - have, str(sp["from"]), str(sp["kind"]))
		return true

	var spot: Vector2 = _farm_hive_spot(f, int(f.get("hive_try", 0)))   # 4. a Wooden beehive at the field's edge

	if not _farm_go(job, "build", _v3(spot)):
		return true

	var placed: Dictionary = items.crew_place_site("wooden_beehive", _v3(spot), 0, str(t["id"]))

	if not placed.has("id"):
		f["hive_try"] = int(f.get("hive_try", 0)) + 1

		if int(f["hive_try"]) >= 8:
			f["hive_try"] = 0
			job["bee_day"] = today

		return true

	for row in [["wild_beehive", 1]] + (bc.get("cost", [["lumber", 4], ["twine", 2]]) as Array):
		var put: int = items.crew_site_add(int(placed["id"]), str(row[0]), int(row[1]))
		job["stock"][str(row[0])] = int(job["stock"].get(str(row[0]), 0)) - put

	if items.crew_site_needs(int(placed["id"])).has("built"):
		hives.append(int(placed["id"]))
		f["hives"] = hives
		f["hive_try"] = int(f.get("hive_try", 0)) + 1

		if hives.size() == 1:
			job["honey_day"] = today + int(bc.get("collect_days", 2))   # the first hive's first honey

		_log(t, "the farmer built a Wooden beehive by the field (%d of %d)" % [hives.size(), int(bc.get("hives", 2))])

	return true


# Where a farm errand takes the farmer: the first step sets the spot and he walks there (steps add only at his work spot, _at_work); the next
# step, with him there, does it. -> true when he is there.
func _farm_go(job: Dictionary, what: String, at: Vector3) -> bool:
	if str(job.get("bee_go", "")) == what and job.get("spot", []) == [at.x, at.z] and _farmer_at(job):
		job.erase("bee_go")
		return true

	if str(job.get("bee_go", "")) != what:
		job["bee_go_day"] = _day(_now())

	job["bee_go"] = what
	job["spot"] = [at.x, at.z]
	return false


# Where the farmer stands for his field work: his work spot (job.spot, where work_spot sends him), else the field's middle. Not there yet
# (a walk under way): a spot no square metre is near.
func _farm_stand(job: Dictionary) -> Vector2:
	if not _farmer_at(job):
		return Vector2(INF, INF)

	for id in job.get("workers", []):   # his body where it is (work_spot puts him a little off the spot)
		if npcs != null and (npcs.npcs as Dictionary).has(str(id)):
			var pos: Vector3 = npcs.npcs[str(id)]["pos"]
			return Vector2(pos.x, pos.z)

	var at: Array = job.get("spot", job.get("at", [0.0, 0.0]))
	return Vector2(float(at[0]), float(at[1]))


func _farmer_at(job: Dictionary) -> bool:
	for id in job.get("workers", []):
		if _at_work(staff.get(str(id), {}), job):
			return true

	return (job.get("workers", []) as Array).is_empty()


# The beehive spots: outside the field's long sides (bees.edge_m out), at a quarter and three quarters of its length; n wraps round them.
func _farm_hive_spot(f: Dictionary, n: int) -> Vector2:
	var r: Dictionary = f["rect"]
	var dir: Vector2 = Vector2.from_angle(float(r["dir"]))
	var c: Vector2 = Vector2(float(r["x"]), float(r["z"]))
	var edge: float = float(r["half_w"]) + float(cfg.get("farm", {}).get("bees", {}).get("edge_m", 2.0))
	var k: int = posmod(n, 8)
	var along: float = float(r["half_l"]) * [-0.5, 0.5, -0.5, 0.5, -0.25, 0.25, -0.75, 0.75][k]
	var side: float = 1.0 if k % 4 < 2 else -1.0
	return c + dir * along + dir.orthogonal() * side * edge


# --- The farm's money (trade stage T3b; Dave 22 Dec 2026: "they get a lease for the land from the town and after each harvest they can sell
# what they will to the town and then they can make payments towards the lease"; "all trades people including hunters, farmers etc get an
# unlimited overdraft limit"). His purse is a trades purse (town_trades.gd): his meals come out of it, below zero if need be. ---

# The farmer who holds the farm order ({} when none).
func _farm_holder(job: Dictionary) -> Dictionary:
	for id in job.get("workers", []):
		var rec: Dictionary = staff.get(str(id), {})

		if str(rec.get("role", "")) == "farmer":
			return rec

	return {}


# At the yard: first his own winter store (farm.lease.own_keep, kept in job.own; T3c moves it to his root cellar), then the rest sold to the
# town at W (TownTrades.town_sell: onto the yard's piles, the copper from the funds), then a lease payment from his purse.
func _farm_sell(t: Dictionary, job: Dictionary) -> void:
	var rec: Dictionary = _farm_holder(job)
	var lc: Dictionary = cfg.get("farm", {}).get("lease", {})
	var own: Dictionary = job.get("own", {})
	var said: Array = []
	var paid_in: int = 0

	for num in job.get("pack", {}):
		var item: String = items.town_item_id(int(num))
		var n: int = int(job["pack"][num])
		var keep: int = clampi(int(lc.get("own_keep", {}).get(item, 0)) - int(own.get(item, 0)) - _cellar_count(t, item), 0, n)   # in his pack or his root cellar (T3c)

		if keep > 0:
			own[item] = int(own.get(item, 0)) + keep
			n -= keep

		if n > 0:
			paid_in += TownTrades.town_sell(self, t, rec, item, n)
			said.append("%d %s" % [n, item])

	job["own"] = own
	job["pack"] = {}
	job["deliver"] = false
	job.erase("deliver_to")
	_dirty = true
	var ex: Dictionary = rec.get("ledger_extra", {})
	var pay: int = 0

	if int(ex.get("lease_left", 0)) > 0:
		pay = mini(int(ex["lease_left"]), floori(float(maxi(int(rec.get("purse", 0)) - int(lc.get("purse_keep", 20)), 0)) * float(lc.get("pay_share", 0.5))))

	if pay > 0:
		TownTrades.purse_add(rec, -pay)
		t["funds_copper"] = int(t.get("funds_copper", 0)) + pay
		ex["lease_paid"] = int(ex.get("lease_paid", 0)) + pay
		ex["lease_left"] = int(ex["lease_left"]) - pay

	_log(t, "%s sold %s to the town for %d copper%s; purse %d copper" % [str(rec.get("name", "the farmer")), ", ".join(said) if not said.is_empty() else "nothing", paid_in,
		"; %d paid on the lease (%d left)" % [pay, int(ex.get("lease_left", 0))] if pay > 0 else "", int(rec.get("purse", 0))])


# No seed for block i's `empty` square metres in season: he walks to the yard and buys their sowing of a crop the block may take (_farm_seed's
# list: a block with a crop on it, more of that crop; an empty one, farm.crops, its last crop last) that the town holds seed for
# (TownTrades.town_buy, at the town price, on the overdraft if need be; Dave: "will buy seeds from the warehouse"). -> true when it is a step.
func _farm_buy_seed(t: Dictionary, job: Dictionary, f: Dictionary, i: int, empty: int, all_empty: bool, at: Vector3) -> bool:
	var rec: Dictionary = _farm_holder(job)

	var seed_days: Dictionary = job.get("seed_days", {})   # one a block (gate review #2838: one day for all held back an empty block)

	if rec.is_empty() or not t.has("yard") or int(seed_days.get(str(i), -1)) >= _day(_now()):
		return false

	var want: Array = []
	var last: String = str(f.get("last", {}).get(str(i), ""))
	var crops: Array = (cfg.get("farm", {}).get("crops", []) as Array).filter(func(c): return str(c) != last) + ([last] if last != "" else [])

	for crop in ([last] if not all_empty and last != "" else crops):
		for sow_id in items.crew_crop_seeds(str(crop)):
			var need: int = maxi(int(items.crew_sow_count(str(sow_id))), 1)

			if items.crew_sowable_now(str(sow_id), at) and _yard_count(t, str(sow_id)) >= need:
				want = [str(sow_id), need * empty]
				break

		if not want.is_empty():
			break

	if want.is_empty():
		seed_days[str(i)] = _day(_now())
		job["seed_days"] = seed_days
		return false

	if not _farm_go(job, "seed", _goods_spot(t["yard"], 0)):
		return true

	var got: int = TownTrades.town_buy(self, t, rec, str(want[0]), int(want[1]))
	job["stock"][str(want[0])] = int(job["stock"].get(str(want[0]), 0)) + got
	_log(t, "%s bought %d %s from the town; purse %d copper" % [str(rec.get("name", "the farmer")), got, str(want[0]), int(rec.get("purse", 0))])
	return true


# --- The farmstead (trade stage T3c; Dave 22 Dec 2026: "the town will build their houses, barns and fences for them. this is all calculated
# into the price of the lease"; "they can also keep enough for their own stores for the winter"). Once the farmer is hired, Pax lays out the
# farmhouse (works.farmhouse, a plan, beside the field), then the field's fence (farm.farmstead.fence: one piece a fence_m round the field,
# a gap for the way in on the road's side), then the root cellar by the farmhouse (farm.farmstead.cellar_bp). The workers build them as any
# town building. Once the farmhouse stands, the barn (works.barn, Barn (rustic), T3e) beside the field. Each one's goods' W, when it stands,
# goes onto the lease. The farmer's winter store goes into the root cellar. ---
func _farmstead_tick(t: Dictionary, fc: Dictionary) -> void:
	var sc: Dictionary = fc.get("farmstead", {})

	if sc.is_empty() or t.get("farms", []).is_empty() or not t.has("centre"):
		return

	_farmstead_lease(t, sc)   # first: placing below may end the tick

	if not t.has("farmhouse"):
		t["farmhouse"] = {"state": "site"}
		_dirty = true

	if str(t["farmhouse"].get("state", "")) in ["site", "placing"] and _day(_now()) >= int(t["farmhouse"].get("retry_day", 0)):
		_place_plan(t, "farmhouse")
		return

	if (t.get("works", []) as Array).has("farmhouse") and cfg.get("works", {}).has("barn"):
		if not t.has("barn"):
			t["barn"] = {"state": "site"}   # the barn once the farmhouse stands (T3e)
			_dirty = true

		if str(t["barn"].get("state", "")) in ["site", "placing"] and _day(_now()) >= int(t["barn"].get("retry_day", 0)):
			if _place_plan(t, "barn"):   # a lot being levelled lets the fence and cellar be laid
				return

	if (not t.has("farm_fence") or str(t["farm_fence"].get("state", "")) == "laying") and str(t["farmhouse"].get("state", "")) in ["build", "built"]:
		_lay_farm_fence(t, sc)

	if not t.has("root_cellar") and (t.get("works", []) as Array).has("farmhouse"):
		_lay_root_cellar(t, sc)


# Each farmstead building that stands puts its goods' W onto the farmer's lease (once); then his winter store into the root cellar.
func _farmstead_lease(t: Dictionary, sc: Dictionary) -> void:
	var f: Dictionary = t["farms"][0]
	var leased: Array = f.get("leased", [])
	var rec: Dictionary = _farm_holder(_farm_job(t, 0)) if not _farm_job(t, 0).is_empty() else {}

	for id in t["staff"]:
		if rec.is_empty() and str(staff.get(str(id), {}).get("role", "")) == "farmer":
			rec = staff[str(id)]

	for w in ["farmhouse", "barn", "farm_fence", "root_cellar"]:
		if leased.has(w) or not (t.get("works", []) as Array).has(w) or rec.is_empty():
			continue

		var built: Dictionary = {}

		for job in t["jobs"]:
			if str(job["id"]) == "%s_%s_build" % [t["id"], w]:
				built = job

		var ex: Dictionary = rec.get("ledger_extra", {"lease_price": 0, "lease_paid": 0, "lease_left": 0})
		var add: int = int(built.get("value_in", 0))
		ex["lease_price"] = int(ex.get("lease_price", 0)) + add
		ex["lease_left"] = int(ex.get("lease_left", 0)) + add
		rec["ledger_extra"] = ex
		leased.append(w)
		f["leased"] = leased
		_dirty = true
		_log(t, "%s stands; its %d copper of goods go onto %s's lease (now %d copper, %d left)" % [str(cfg.get("works", {}).get(w, {}).get("name", sc.get("names", {}).get(w, w))), add, str(rec.get("name", "the farmer")), int(ex["lease_price"]), int(ex["lease_left"])])

	_cellar_store(t)


# Spots for the farmhouse or the barn (works.farmhouse / works.barn farm_off_m: [along, across] from the field's middle in the field's own axes; the plan's middle
# there), its front to the field.
func _farm_house_spots(t: Dictionary, wc: Dictionary, mids: Array, yaws: Array) -> void:
	var farms: Array = t.get("farms", [])

	if farms.is_empty():
		return

	var r: Dictionary = farms[0]["rect"]
	var dir: Vector2 = Vector2.from_angle(float(r["dir"]))
	var c: Vector2 = Vector2(float(r["x"]), float(r["z"]))

	for off in wc.get("farm_off_m", [[22.0, 0.0], [-22.0, 0.0], [0.0, 17.0], [0.0, -17.0]]):
		var mid: Vector2 = c + dir * float(off[0]) + dir.orthogonal() * float(off[1])
		var face: Vector2 = (c - mid).normalized()
		mids.append(mid)
		yaws.append(posmod(int(round(rad_to_deg(atan2(face.x, face.y)) / 90.0)) * 90, 360))


# The field's fence: log fence pieces (fence_bp, fence_m long) along a rect fence_out_m outside the field, laid as one build order of sites
# (as a plan building). The middle piece of the side nearest a road is left out: the way in. The spots are worked out once; Pax places
# fence_a_tick of them a tick (gate review #2846: all 33 in one tick was a lag risk), then the order is made.
func _lay_farm_fence(t: Dictionary, sc: Dictionary) -> void:
	if not t.has("farm_fence"):
		t["farm_fence"] = {"state": "laying", "todo": _farm_fence_spots(t, sc), "sites": []}
		_dirty = true

	var ff: Dictionary = t["farm_fence"]
	var todo: Array = ff["todo"]
	var sites: Array = ff["sites"]
	var n: int = mini(maxi(int(sc.get("fence_a_tick", 6)), 1), todo.size())

	if n > 0:
		var r: Dictionary = t["farms"][0]["rect"]
		items.crew_batch(true, _v3(Vector2(float(r["x"]), float(r["z"]))), maxf(float(r["half_l"]), float(r["half_w"])) + 10.0)   # the rows near the field read once (Lane A #2724)

		for k in n:
			var sp: Array = todo.pop_front()
			var at: Vector2 = Vector2(float(sp[0]), float(sp[1]))
			var got: Dictionary = items.crew_place_site(str(sc.get("fence_bp", "log_fence")), _v3(at), int(sp[2]), str(t["id"]))

			if got.has("id"):
				sites.append([int(got["id"]), snappedf(at.x, 0.1), snappedf(at.y, 0.1), snappedf(_v3(at).y, 0.1)])

		items.crew_batch(false)
		_dirty = true

	if not todo.is_empty():
		return

	if sites.is_empty():
		t["farm_fence"] = {"state": "built"}
		_log(t, "Pax: no fence piece goes round the field")
		return

	var first: Array = sites.pop_front()
	t["farm_fence"] = {"state": "build", "id": int(first[0]), "home": [first[1], first[2]], "at": [first[1], first[2]]}
	t["jobs"].append({"id": "%s_farm_fence_build" % t["id"], "kind": "build", "works": "farm_fence", "name": "the field's fence", "site": int(first[0]), "at": [first[1], first[2]],
		"sites": sites, "y": float(first[3]), "built_n": 0, "prio": int(sc.get("prio", 495)), "after": [], "stock": {}, "spare": {}})
	_order_ready(t["jobs"].back())
	_dirty = true
	_log(t, "Pax: a fence round the field, %d pieces; the workers build it" % (sites.size() + 1))


# The fence's piece spots round the field: [x, z, yaw] each, the way in left out.
func _farm_fence_spots(t: Dictionary, sc: Dictionary) -> Array:
	var r: Dictionary = t["farms"][0]["rect"]
	var dir: Vector2 = Vector2.from_angle(float(r["dir"]))
	var side: Vector2 = dir.orthogonal()
	var c: Vector2 = Vector2(float(r["x"]), float(r["z"]))
	var out: float = float(sc.get("fence_out_m", 1.0))
	var piece: float = float(sc.get("fence_m", 2.0))
	var hl: float = float(r["half_l"]) + out
	var hw: float = float(r["half_w"]) + out
	var gate: float = 1.0 if _near_road_d(t, c + side * hw) < _near_road_d(t, c - side * hw) else -1.0   # the long side toward the road
	var yaw_l: int = posmod(int(round(rad_to_deg(atan2(dir.x, dir.y)))) - 90, 360)   # a piece's long side (its x) along the field's length
	var spots: Array = []

	for s in [1.0, -1.0]:
		var n: int = maxi(int(round(2.0 * hl / piece)), 1)

		for i in n:
			if s == gate and i == n >> 1:
				continue   # the way in

			var at: Vector2 = c + dir * (-hl + piece * (float(i) + 0.5)) + side * s * hw
			spots.append([snappedf(at.x, 0.01), snappedf(at.y, 0.01), yaw_l])

		var m: int = maxi(int(round(2.0 * hw / piece)), 1)

		for i in m:
			var at2: Vector2 = c + dir * s * hl + side * (-hw + piece * (float(i) + 0.5))
			spots.append([snappedf(at2.x, 0.01), snappedf(at2.y, 0.01), posmod(yaw_l + 90, 360)])

	return spots


func _near_road_d(t: Dictionary, p: Vector2) -> float:
	var best: float = INF

	for job in t.get("jobs", []):
		if str(job.get("kind", "")) in ["road", "path"] and job.has("a"):
			best = minf(best, Geometry2D.get_closest_point_to_segment(p, Vector2(float(job["a"][0]), float(job["a"][1])), Vector2(float(job["b"][0]), float(job["b"][1]))).distance_to(p))

	return best


# The root cellar (cellar_bp) cellar_m beside the farmhouse, on its side away from the field; one site, built as any town works.
func _lay_root_cellar(t: Dictionary, sc: Dictionary) -> void:
	if _day(_now()) < int(t.get("cellar_day", 0)):
		return

	var lot: Dictionary = _lot_rect(t, "farmhouse")
	var home: Vector2 = Vector2(float(lot["x"]), float(lot["z"])) if not lot.is_empty() else Vector2(float(t["farmhouse"]["home"][0]), float(t["farmhouse"]["home"][1]))
	var r: Dictionary = t["farms"][0]["rect"]
	var away: Vector2 = (home - Vector2(float(r["x"]), float(r["z"]))).normalized()
	var k: int = int(t.get("cellar_try", 0))
	var a: float = [0.0, 90.0, -90.0][k % 3]   # behind the house or to a side, never toward the field
	var at: Vector2 = home + away.rotated(deg_to_rad(a)) * float(sc.get("cellar_m", 14.0))
	var got: Dictionary = items.crew_place_site(str(sc.get("cellar_bp", "root_cellar")), _v3(at), 0, str(t["id"]))   # one try a tick (about 10 ms, Lane A #2716)

	if got.has("id"):
		t["root_cellar"] = {"state": "build", "id": int(got["id"]), "home": [snappedf(at.x, 0.1), snappedf(at.y, 0.1)], "at": [snappedf(at.x, 0.1), snappedf(at.y, 0.1)]}
		t["jobs"].append({"id": "%s_root_cellar_build" % t["id"], "kind": "build", "works": "root_cellar", "name": "the farm's root cellar", "site": int(got["id"]),
			"at": t["root_cellar"]["at"], "prio": int(sc.get("prio", 495)), "after": [], "stock": {}, "spare": {}})
		_order_ready(t["jobs"].back())
		_dirty = true
		_log(t, "Pax: the root cellar by the farmhouse; the workers build it")
		return

	t["cellar_try"] = k + 1

	if (k + 1) % 3 == 0:
		t["cellar_day"] = _day(_now()) + 1   # all spots refused: look again tomorrow
		_dirty = true


# The farmer's winter store (job.own, T3b) into the root cellar once it stands.
func _cellar_store(t: Dictionary) -> void:
	if not (t.get("works", []) as Array).has("root_cellar"):
		return

	var job: Dictionary = _farm_job(t, 0)

	for item in (job.get("own", {}) as Dictionary).keys():
		var put: int = items.crew_store_add(int(t["root_cellar"]["id"]), str(item), int(job["own"][item]))
		job["own"][item] = int(job["own"][item]) - put

		if int(job["own"][item]) <= 0:
			job["own"].erase(item)


# How many of item are in the farm's root cellar now (0 before it stands).
func _cellar_count(t: Dictionary, item: String) -> int:
	if not (t.get("works", []) as Array).has("root_cellar") or not t.has("root_cellar"):
		return 0

	return maxi(items.crew_store_count(int(t["root_cellar"]["id"]), item), 0)


# The farmer's tool classes that are not broken (a harvest without its tool gives half, as for a player).
func _farmer_tools(job: Dictionary) -> Array:
	var out: Array = []

	for id in job.get("workers", []):
		var rec: Dictionary = staff.get(str(id), {})

		for cls in _role_classes("farmer"):
			if tools_of(rec, cls) > 0 and not out.has(cls):
				out.append(cls)

	return out


# The crop and seed the farmer sows on block i, at `at` (Vector3.INF: in any season). A block with a crop on it: more of that crop. An empty
# block (rotation, for variety: the game has no soil fertility): the first crop of farm.crops he holds seed for (enough for one square metre)
# that can be sown there now and differs from the block's last crop, else that same crop again. -> [crop, seed], [] for none.
func _farm_seed(job: Dictionary, f: Dictionary, i: int, empty: bool, at: Vector3) -> Array:
	var last: String = str(f.get("last", {}).get(str(i), ""))
	var again: Array = []

	for crop in ([last] if not empty and last != "" else cfg.get("farm", {}).get("crops", [])):
		for sow_id in items.crew_crop_seeds(str(crop)):
			if int(job["stock"].get(str(sow_id), 0)) < maxi(int(items.crew_sow_count(str(sow_id))), 1):
				continue

			if at != Vector3.INF and not items.crew_sowable_now(str(sow_id), at):
				continue   # out of season here (autumn: wheat or turnips, not carrots)

			if str(crop) != last:
				return [str(crop), str(sow_id)]

			if again.is_empty():
				again = [str(crop), str(sow_id)]

	return again


# A harvest's goods: seed and grain the field needs for its next sowing stay in the order's stock (farm.keep_cells square metres of each);
# the rest goes in the pack for the yard.
func _farm_keep(_t: Dictionary, job: Dictionary, item: String, n: int) -> void:
	var per: int = int(items.crew_sow_count(item))
	var keep: int = maxi(per * int(cfg.get("farm", {}).get("keep_cells", 200)) - int(job["stock"].get(item, 0)), 0) if per > 0 else 0
	var kept: int = mini(keep, n)

	if kept > 0:
		job["stock"][item] = int(job["stock"].get(item, 0)) + kept

	if n - kept > 0:
		var num: String = str(items.town_item_number(item))
		job["pack"][num] = int(job["pack"].get(num, 0)) + n - kept


# Threshing by hand (recipes thresh_*: farm.thresh {sheaf: [grain, sheaves, grain out]}): up to thresh_a_step a step. -> true when any.
func _farm_thresh(t: Dictionary, job: Dictionary) -> bool:
	var left: int = int(cfg.get("farm", {}).get("thresh_a_step", 20))
	var did: bool = false

	for sheaf in cfg.get("farm", {}).get("thresh", {}):
		var row: Array = cfg["farm"]["thresh"][sheaf]
		var num: String = str(items.town_item_number(str(sheaf)))

		while left > 0 and int(job["pack"].get(num, 0)) >= int(row[1]):
			job["pack"][num] = int(job["pack"][num]) - int(row[1])

			if int(job["pack"][num]) <= 0:
				job["pack"].erase(num)

			_farm_keep(t, job, str(row[0]), int(row[2]))
			left -= 1
			did = true

	return did


# The pack to the yard. Sheaves short of a threshing lot stay with him (job.held, back in the pack when he returns): he threshes them by hand
# later, never sells them (Lane C #2833: 11 sheaves carried in small rests).
func _farm_to_yard(job: Dictionary) -> bool:
	for sheaf in cfg.get("farm", {}).get("thresh", {}):
		var num: String = str(items.town_item_number(str(sheaf)))

		if job["pack"].has(num):
			job["held"] = job.get("held", {})
			job["held"][num] = int(job["held"].get(num, 0)) + int(job["pack"][num])
			job["pack"].erase(num)

	job.erase("spot")

	if (job["pack"] as Dictionary).is_empty():
		return false   # only sheaves: nothing to carry

	_to_yard(job)
	return true


# The weight of the farmer's pack (kg).
func _farm_pack_kg(job: Dictionary) -> float:
	var kg: float = 0.0

	for num in job.get("pack", {}):
		kg += float(items.crew_item_kg(items.town_item_id(int(num)))) * float(job["pack"][num])

	return kg


# --- Records ---

func _log(t: Dictionary, text: String) -> void:
	var log_rows: Array = t["log"]
	log_rows.append([int(Time.get_unix_time_from_system()), int(_now()), text])
	var keep: int = int(cfg.get("log_keep", 500))

	if log_rows.size() > keep:
		t["log"] = log_rows.slice(log_rows.size() - keep)

	print("town: %s %s" % [t["id"], text])


# The admin world or terrain reset (Dave 21 Dec 2026: "when I reset the terrain it did not reset the npcs"): every town, its staff and their
# NPCs are gone, and town.json is written empty. The town's roads, levelling and piles were on the reset ground and items, so nothing is left.
func reset_all() -> int:
	var n: int = towns.size()

	for id in staff:
		if npcs != null and staff[id].has("vendor"):
			TownTrades.shelves_refill_on(self, str(id))   # her shelves restock from nothing again, as before the move (review #2832)
			npcs.release_town_npc(str(id))   # a vendor who moved in goes back to the beach, with its shop and trainer
		elif npcs != null and (npcs.npcs as Dictionary).has(str(id)):
			(npcs.npcs as Dictionary).erase(str(id))

	towns = []
	staff = {}
	evening_seats.clear()   # town ids are given again: no old staff holds a seat in the new town

	if items != null and items.has_method("clear_group_rep"):
		items.clear_group_rep()   # G7: the next town planted reuses the ids

	_shelves_set.clear()
	_spots.clear()
	_ways.clear()
	_graphs.clear()
	_segs.clear()
	save()

	if roster_changed.is_valid():
		roster_changed.call()   # every client drops the town people

	return n


func save() -> void:
	_dirty = false
	_saved_ms = Time.get_ticks_msec()

	if _in_set:
		items._dirty = true   # written by the world's next save, in its file set (set_extras), with the piles it took from
		return

	if store_dir != "":
		# Compact (no indent): a busy town's file was about 202 KB on disk for about 120 KB of data, all tabs and line breaks. A pretty older
		# file loads the same (_load parses either).
		ItemsScript._write_file(store_dir + "/" + FILE, JSON.stringify({"version": 1, "towns": towns, "staff": staff}))


# A town's build or lot order for one of its works, saved before the build order ladder changed (Dave 22 Dec 2026, R-NPC-TOWN-BUILD-ORDER): it
# takes its prio from works.<w>.prio again (a lot 5 less, as _level_lot), so a saved town builds in the new order too. The sawmill's order has
# no "works" key and a lot none either: their ids name the works.
func _works_prio(t: Dictionary, job: Dictionary) -> void:
	var kind: String = str(job.get("kind", ""))

	if not kind in ["build", "lot"] or str(job.get("state", "")) == "done":
		return

	var id: String = str(job.get("id", ""))
	var w: String = str(job.get("works", ""))

	if kind == "lot":
		w = id.trim_prefix("%s_" % t["id"]).get_slice("_lot", 0)
	elif id == "%s_sawmill" % t["id"]:
		w = "sawmill"

	var wc: Dictionary = cfg.get("works", {}).get(w, {})

	if wc.has("prio"):
		job["prio"] = int(wc["prio"]) - (5 if kind == "lot" else 0)


func _load() -> void:
	towns = []
	staff = {}

	if store_dir == "":
		return

	var parsed: Variant = null

	if items != null and typeof(items) == TYPE_OBJECT and items.has_method("read_set_file") and str(items.get("_dir")) == store_dir:
		# town.json joins the world save's file set (building audit finding 17, 22 Dec 2026): a hard stop never keeps a wagon load or a pile
		# take from one save and the world piles from another. Read the way the set reads its files (a save that never finished: its .prev).
		parsed = items.read_set_file(FILE, 1)

		if parsed == null and FileAccess.file_exists(store_dir + "/" + FILE):
			DirAccess.copy_absolute(store_dir + "/" + FILE, store_dir + "/" + FILE + ".bad")   # damaged or from a newer server: kept aside before the set writes over it

		_in_set = true
		items.set_extras[FILE] = func(): return {"version": 1, "towns": towns, "staff": staff}   # the set copies it on the main thread (_write_atomic)
	else:
		var path: String = store_dir + "/" + FILE
		ItemsScript.restore_missing(path)

		if not FileAccess.file_exists(path):
			return

		parsed = JSON.parse_string(FileAccess.get_file_as_string(path))

	if not parsed is Dictionary:
		return

	towns = (parsed as Dictionary).get("towns", [])
	staff = (parsed as Dictionary).get("staff", {})

	for t in towns:
		# The landing orders (removed 21 Dec 2026: Dave made no landing rule) of a town saved before: gone, and nothing waits for them.
		t["jobs"] = (t.get("jobs", []) as Array).filter(func(j): return str(j.get("kind", "")) != "landing")

		for job in t["jobs"]:
			job["after"] = (job.get("after", []) as Array).filter(func(id): return not str(id).contains("_landing"))

		if t.has("wagon"):
			_lift_drops(t)   # a town saved before #2761's fix: its drop-off sites still wait behind the logging

		if t.has("mine") and not (t["mine"] as Dictionary).has("n"):
			_unchoose_mine(t)   # a mine chosen by ore vein stage 1 (no layout): chosen again, and laid out, at the next day's check (gate review #3018)

		for job in t.get("jobs", []):
			_order_ready(job)
			_works_prio(t, job)

			if str(job["state"]) in ["claimed", "working"]:
				job["state"] = "stopped"   # nobody holds an order across a restart: the workers take them again at their next step
				job["workers"] = []

	for id in staff:
		(staff[id] as Dictionary).erase("storey")   # positions are not saved: everyone wakes on the ground (gate review #2807)
		(staff[id] as Dictionary).erase("indoor")
		if str(staff[id].get("name", "")) == "Wynn" and not staff[id].has("body"):   # Wynn saved before she was a woman (Dave 20 Dec 2026: even men/women)
			staff[id]["body"] = str(cfg.get("women_body", "body_2"))
			staff[id]["hair"] = str((cfg.get("women_hair", [""]) as Array)[0])

		_add_to_npcs(staff[id])


# --- The town tanner (Town_Trades_Design.md 8 and T6; Dave 22 Dec 2026: "everything required to make the town run itself and grow and to build
# an economy must get built"). Once his shop stands he is hired (works.tanner_shop.staff, a new NPC) and Pax lays his stations beside it
# (tan_table, tan_rack, tan_dry). On shift, in person, in this order: at the warehouse desk (the yard's goods piles before it stands) he sells his leather and straps to the town and
# buys hides (scraped ones first) and tannin bark (TownTrades: his purse, the ledger); at the drying rack he scrapes the hides (recipe
# processed_hide); at the town well (centre.well) he draws a water for each hide he can tan; at the tanning rack a scraped hide, 2
# bark and a water become Leather; at the leatherworking table he cuts 1 leather a batch into 2 straps while the yard holds fewer than strap_keep.
# A station not built yet: he keeps the goods until it stands. Each step takes tanner.craft_s (the recipes') x count x time_x of game time. Thread
# picks, open to Dave: his own knife and hide scraper (no tool store draw yet); the nearest free lot in the trade quarter (the design's
# farthest-lot rule waits); heavy leather and leather goods later. ---
func _tanner_plan(t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var tc: Dictionary = cfg.get("tanner", {})

	if float(rec.get("busy_until", 0.0)) > _now() and rec.has("busy_at"):
		return {"face": _v3(Vector2(float(rec["busy_at"][0]), float(rec["busy_at"][1]))), "work": true}

	var bag: Dictionary = rec.get("bag", {})
	rec["bag"] = bag
	var hides: int = int(bag.get("hide", 0))
	var scraped: int = int(bag.get("processed_hide", 0))
	var bark_a: int = int(tc.get("bark_a_leather", 2))
	var water_a: int = int(tc.get("water_a_leather", 1))
	var dry: Vector3 = _station_at(t, "tan_dry")
	var rack: Vector3 = _station_at(t, "tan_rack")
	var table: Vector3 = _station_at(t, "tan_table")
	var fresh: Vector3 = _v3(Vector2(float(t["centre"]["well"][0]), float(t["centre"]["well"][1]))) if t.get("centre", {}).has("well") else Vector3.INF   # the town well (design 8)
	var yard_at: Vector3 = _desk_at(t) if t.has("warehouse") else Vector3.INF   # the warehouse is the counter (design 9): at the keeper's desk
	yard_at = _goods_spot(t["yard"], 0) if yard_at == Vector3.INF and t.has("yard") else yard_at   # no warehouse yet: at the yard's goods piles
	var tan_n: int = mini(scraped, floori(float(bag.get("tannin_bark", 0)) / float(bark_a)))

	if hides > 0 and dry != Vector3.INF:
		return _tanner_at(t, rec, npc, dry, "processed_hide", hides)

	if tan_n > 0 and rack != Vector3.INF and int(bag.get("water", 0)) < tan_n * water_a and fresh != Vector3.INF:
		return _tanner_at(t, rec, npc, fresh, "water", tan_n * water_a - int(bag.get("water", 0)))

	if tan_n > 0 and rack != Vector3.INF and int(bag.get("water", 0)) >= tan_n * water_a:
		return _tanner_at(t, rec, npc, rack, "leather", tan_n)

	if int(bag.get("leather", 0)) > 0 and table != Vector3.INF and not bool(rec.get("cut", false)) and _yard_count(t, "leather_strap") + int(bag.get("leather_strap", 0)) < int(tc.get("strap_keep", 10)):
		return _tanner_at(t, rec, npc, table, "leather_strap", 1)

	var room: int = int(tc.get("batch", 4)) - hides - scraped
	var want: bool = int(bag.get("leather", 0)) + int(bag.get("leather_strap", 0)) > 0 \
		or (room > 0 and _yard_count(t, "processed_hide") + _yard_count(t, "hide") > 0) \
		or (scraped > tan_n and _yard_count(t, "tannin_bark") > 0)

	var goods: bool = int(bag.get("leather", 0)) + int(bag.get("leather_strap", 0)) > 0

	if yard_at != Vector3.INF and want and (goods or int(rec.get("yard_hour", -1)) != floori(_now() / 3600.0)):
		return _tanner_at(t, rec, npc, yard_at, "yard", 0)

	return {}


# He walks to `at`; there he does `what` for n (a recipe, the water or the yard) and stays there its time.
func _tanner_at(t: Dictionary, rec: Dictionary, npc: Dictionary, at: Vector3, what: String, n: int) -> Dictionary:
	var tc: Dictionary = cfg.get("tanner", {})

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > float(tc.get("water_m" if what == "water" else "stand_m", 2.0)):
		return {"goal": _via_road(rec, npc, at), "mps": 1.3}

	var bag: Dictionary = rec["bag"]
	var name: String = str(rec.get("name", ""))
	var secs: float = 0.0

	if what == "yard":
		rec["yard_hour"] = floori(_now() / 3600.0)   # once a game hour, so an empty yard is not walked to again and again
		rec.erase("cut")
		var paid: int = 0

		for item in ["leather", "leather_strap"]:
			paid += TownTrades.town_sell(self, t, rec, item, int(bag.get(item, 0)))
			bag.erase(item)

		var room: int = int(tc.get("batch", 4)) - int(bag.get("hide", 0)) - int(bag.get("processed_hide", 0))

		for item in ["processed_hide", "hide"]:   # the scraped ones first: they wait for bark
			var got: int = TownTrades.town_buy(self, t, rec, item, room)
			bag[item] = int(bag.get(item, 0)) + got
			room -= got

		var bark_want: int = (int(bag.get("hide", 0)) + int(bag.get("processed_hide", 0))) * int(tc.get("bark_a_leather", 2)) - int(bag.get("tannin_bark", 0))
		bag["tannin_bark"] = int(bag.get("tannin_bark", 0)) + (TownTrades.town_buy(self, t, rec, "tannin_bark", bark_want) if bark_want > 0 else 0)
		_log(t, "%s at the warehouse yard: sold leather for %d copper; carries %d hides, %d scraped, %d bark" % [name, paid, int(bag.get("hide", 0)), int(bag.get("processed_hide", 0)), int(bag["tannin_bark"])])
	elif what == "water":
		bag["water"] = int(bag.get("water", 0)) + n
		secs = float(tc.get("water_s", 30.0))
	elif what == "processed_hide":
		bag["hide"] = int(bag["hide"]) - n
		bag["processed_hide"] = int(bag.get("processed_hide", 0)) + n
		secs = _tan_secs("processed_hide", n)
		_log(t, "%s scraped %d hides" % [name, n])
	elif what == "leather":
		bag["processed_hide"] = int(bag["processed_hide"]) - n
		bag["tannin_bark"] = int(bag["tannin_bark"]) - n * int(tc.get("bark_a_leather", 2))
		bag["water"] = int(bag["water"]) - n * int(tc.get("water_a_leather", 1))
		bag["leather"] = int(bag.get("leather", 0)) + n
		secs = _tan_secs("leather", n)
		_log(t, "%s tanned %d leather" % [name, n])
	elif what == "leather_strap":
		bag["leather"] = int(bag["leather"]) - 1
		rec["cut"] = true   # one leather a batch into straps; the rest is sold as leather
		bag["leather_strap"] = int(bag.get("leather_strap", 0)) + int((items.crew_recipe("leather_strap") if items != null else {}).get("gives", 2))
		secs = _tan_secs("leather_strap", 1)
		_log(t, "%s cut leather straps" % name)

	for item in bag.keys():
		if int(bag[item]) <= 0:
			bag.erase(item)

	rec["busy_until"] = _now() + secs
	rec["busy_at"] = [at.x, at.z]
	_dirty = true
	return {"face": at, "work": true}


func _tan_secs(item: String, n: int) -> float:
	var tc: Dictionary = cfg.get("tanner", {})
	return float(tc.get("craft_s", {}).get(item, 20.0)) * float(n) * float(tc.get("time_x", 6.0))   # craft_s: the recipes' own (recipes.json)


# Where a trade station stands once built (Vector3.INF before).
func _station_at(t: Dictionary, w: String) -> Vector3:
	if str(t.get(w, {}).get("state", "")) != "built" or items == null:
		return Vector3.INF

	return items.crew_item_pos(int(t[w].get("id", -1)))


# The town an NPC belongs to for reputation (R-SOCIAL-REPUTATION, TODO.md G7): a staff member's town; else the town whose reserved
# land holds the NPC's home or its own camp spot (Hob, Edda and the other vendors); else "". Ghosts and beasts belong to no town.
func rep_town(npc_id: String) -> String:
	if staff.has(npc_id):
		return str(staff[npc_id].get("town", ""))

	if npcs == null or not (npcs.npcs as Dictionary).has(npc_id):
		return ""

	var npc: Dictionary = npcs.npcs[npc_id]

	if npc.has("ghost") or npc.has("beast"):
		return ""

	var at: Vector3 = npc.get("home", Vector3.INF)

	if at == Vector3.INF:
		for m in (npcs.markers as Dictionary).values():
			if str(m.get("npc", "")) == npc_id:
				at = Vector3(float(m["x"]), 0.0, float(m["z"]))
				break

	if at == Vector3.INF:
		return ""

	for t in towns:
		if Vector2(at.x - float(t["x"]), at.z - float(t["z"])).length() <= float(t["reserve_m"]):
			return str(t["id"])

	return ""


# "town:<id>" -> the town's name; "temple:<id>" -> "<name> temple"; else "".
func rep_group_name(key: String) -> String:
	var parts: PackedStringArray = key.split(":", true, 1)

	if parts.size() != 2 or not parts[0] in ["town", "temple"]:
		return ""

	var t: Dictionary = town_of(parts[1])

	if t.is_empty():
		return ""

	return str(t["name"]) if parts[0] == "town" else "%s temple" % str(t["name"])
