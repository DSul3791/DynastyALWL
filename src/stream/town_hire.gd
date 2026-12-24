extends RefCounted
# G14 Hire your own NPC workers, slice 1 (plan /mnt/project-files/design/G14_HIRE_WORKERS_PLAN.md; docs/TODO.md G14: "Pay an NPC to log or
# farm for you. Uses the town worker system"). Thread picks, open to Dave.
# - A player hires one of a town's own workers (staff role worker) by talking to him (town_talk.json worker, dialogue effect {"hire": what}):
#   hire.log_copper a log, an order of one of hire.orders logs, paid up front into the town funds. He stays town staff; the town pays his wage.
# - One worker a player. A town lends at most floor(its workers x hire.most_share), so a town with one worker lends none. Unpaid today: no.
# - On the town's shift he follows the hirer ("Follow me") or fells the trees he may cut in a strip ("Cut trees here": from where the player
#   stands, hire.strip_m the way they face, hire.reach_m each side), as the town loggers do (_log_step: crew_log_fell with his own axe,
#   blows_a_step, log_steps_per_hour, the may-cut rules; no planted tree), standing at each tree (hire.work_near_m). Each tree's logs go onto
#   a pile by the tree, owned by the hirer (crew_pile_logs by = her key; no long carry without trips, NPC same rules).
# - Not from a town the hirer founded (no hire paid into funds she runs). Off shift he goes home as the town's staff do and comes back to the
#   same strip next shift. A hirer off line: he keeps cutting the strip; following, he waits hire.away_h game hours, then the contract ends.
# - Refused: a strip within hire.clear_m of a building another player owns, or outside the town's reserve_m.
# - The contract ends when the logs he cut reach the order (hire.cut: felled logs, never a pile's count) (the last tree's extra logs are hers), after hire.days game days, or by "Go back to
#   town"; the logs not cut are paid back from the town funds (a player not on line is paid when next on line: t.hire_credit).
# The contract lives on his staff record (rec.hired, plain numbers: saved with the staff). The felling list is memory only (rebuilt after a
# restart, as the town loggers'; shortcut: a restart between a fell and its logs loses that tree's logs, as for them).
# Slice 2 (plan /mnt/project-files/design/G14_S2_FARM_HIRE_PLAN.md; thread picks, open to Dave): "Work my garden". hire.garden_day_copper a game
# day, an order of one of hire.garden_days days, paid up front. "Work my garden here": her beds (owner = her key) and her nearest store (a
# hire.garden_stores kind she owns) within hire.garden_m of where she stands. On the shift, at the town farmer's pace (farm_steps_per_hour,
# farm.cells_a_step within farm.reach_m), he harvests her ripe square metres with his own tools (a crop whose tool he lacks is left, with one
# line), sows each again from its own returned seed in season, and carries the crops to her store at hire.carry_kg. A full store: he keeps
# the carry and waits. The contract ends after its days or by "Go back to town" (whole days not begun are paid back); carry that does not fit
# goes on goods piles by the store, kept for her as the log piles. Bed and store ids are never saved (they change over a restart).
# Slice 3 (plan /mnt/project-files/design/G14_S3_GARDEN_WATER_PLAN.md): he also waters. With no ripe crop to pick and nothing to carry, he takes
# a water container (hire.water_containers) from her store, fills it at fresh open water within hire.water_m of the garden (found once, saved by
# place), and pours it on her driest bed below the damp line (crops.json wet_min_pct) until it is damp, as a player pours. The container goes
# back to her store at the end.
# Slice 4 (plan /mnt/project-files/design/G14_S4_SICKLE_GATHER_PLAN.md): a ripe crop that needs a tool class he lacks (a sickle for grain)
# sends him to her store for the best such tool there (hire.reap_tools); her tool keeps its inst and gains a use of wear each harvest step,
# stops at its durability, and goes back at the end. And "Bring stones / sticks": his time (hire.garden_day_copper a work day, by the game hour; review #3060), an order of hire.gather_orders,
# paid up front; "Bring them here" from where she stands: armfuls (startup.carry) of the world's own loose stones or sticks within
# hire.gather_m (crew_gather_find / crew_gather_take, as the town gatherers), each walked to a pile at her spot kept for her.
# Slice 5 (plan /mnt/project-files/design/G14_S5_HAUL_PLAN.md): "Haul my piles", his time by hire.haul_hours: her kept piles (t.hire_piles by
# "hire:<key>") within hire.haul_m carried to the spot where she stands, a load a trip (2 shoulder logs, weights.json shoulder_logs_max; an armful
# of goods, startup.carry), every trip walked.
# Slice 6 (plan /mnt/project-files/design/G14_S6_MINE_HIRE_PLAN.md): a town miner (role miner) is hired for his time (hire.mine_hours) to mine
# a strip from where she stands (hire.mine_strip_m long) with his own pick (crew_mine, the player's rules). He finds the nearest rock within
# hire.mine_reach_m of the strip (crew_mine_find), walks to it, and strikes only that rock (no blow from afar: Dave's NPC same rules,
# coordinator 24 Dec 2026, review #3062). The goods go on her piles beside each rock, kept for her.
# Read by src/stream/server_town.gd.

var _host: WeakRef   # ServerTown holds this helper: a weak link back, so the two never keep each other alive
var town:   # ServerTown
	get:
		return _host.get_ref()

var _segs: Dictionary = {}   # npc id -> the felling list of his strip (crew_log_fell); rebuilt after a restart


func _init(host) -> void:
	_host = weakref(host)


func _hc() -> Dictionary:
	return town.cfg.get("hire", {})


func _orders() -> Array:
	return (_hc().get("orders", [25, 50]) as Array).map(func(n): return int(n))


# True while `rec` works for a player.
func hired(rec: Dictionary) -> bool:
	return rec.has("hired")


# The town's workers of `role` hired out now.
func hired_count(t: Dictionary, role: String) -> int:
	var n: int = 0

	for id in t.get("staff", []):
		var rec: Dictionary = town.staff.get(str(id), {})

		if str(rec.get("role", "")) == role and hired(rec):
			n += 1

	return n


# The talk effect {"hire": what} (server_dialogue.gd, the dice thread's talk part): what the worker says back. what: ask, pay_<logs>, follow,
# cut, home.
func talk(peer: int, npc_id: String, what: String) -> String:
	var rec: Dictionary = town.staff.get(npc_id, {})

	if rec.is_empty() or town.items == null:
		return "I can't."

	var role: String = str(rec.get("role", ""))

	if role != "worker" and role != "miner":
		return "I have my own work here."

	if role == "miner" and not (what in ["mask", "mine", "follow", "home"] or what.begins_with("mpay_")):
		return "I mine for the town. I can mine for you, nothing else."   # slice 6: a miner takes the mine order only

	if role == "worker" and (what == "mask" or what == "mine" or what.begins_with("mpay_")):
		return "I have no pick. Ask a miner."

	var key: String = str(town.items.key_of(peer))
	var mine: bool = hired(rec) and str(rec["hired"].get("key", "")) == key
	var price: int = int(_hc().get("log_copper", 3))

	if what == "ask_garden":
		var dp: int = int(_hc().get("garden_day_copper", 20))
		return "I work a garden for %d copper a game day: %s. I pick what is ripe, sow it again from its own seed, and put the crops in your chest. Your coins go to the town." % [dp, " or ".join(_garden_days().map(func(n): return "%d %s for %d copper" % [n, "day" if n == 1 else "days", n * dp]))]

	if what.begins_with("gpay_"):
		return _pay_garden(peer, key, rec, int(what.trim_prefix("gpay_")))

	if what.begins_with("bask_"):
		var item: String = what.trim_prefix("bask_")
		if not _gather_item(item):
			return "I can't."

		return "I bring %s for my time, %d copper a work day: %s. You pay before; the hours I do not use are paid back. I pick up the loose %s on the ground near where you show me and put them on a pile there that is yours. Your coins go to the town." % [_plural(item), int(_hc().get("garden_day_copper", 20)), " or ".join(_gather_orders().map(func(n): return "%d take about %d hours, %d copper" % [n, _gather_hours(item, n), _gather_cost(item, n)])), _plural(item)]

	if what == "mask":
		if mine and _mine(rec):
			return "I have broken %d from the rock for you. %d of my %d paid hours are used." % [int(rec["hired"].get("mined", 0)), floori(float(rec["hired"].get("work_h", 0.0))), int(rec["hired"]["hours"])]

		return "I mine rock for my time, %d copper a work day, with my own pick: %s. You pay before; the hours I do not use are paid back. I break the rocks where you show me; what I break goes on piles by each rock, and they are yours. Your coins go to the town." % [int(_hc().get("garden_day_copper", 20)), " or ".join(_mine_hours().map(func(h): return "%d hours for %d copper" % [h, ceili(float(h) * _hour_copper())]))]

	if what.begins_with("mpay_"):
		return _pay_mine(peer, key, rec, int(what.trim_prefix("mpay_")))

	if what == "hask":
		return "I carry the piles kept for you to one place you show me: %d logs a trip on my shoulder, or an armful of stones or sticks, as anyone carries. My time is %d copper a work day: %s. You pay before; the hours I do not use are paid back. Your coins go to the town." % [_shoulder_most(), int(_hc().get("garden_day_copper", 20)), " or ".join(_haul_hours().map(func(h): return "%d hours for %d copper" % [h, ceili(float(h) * _hour_copper())]))]

	if what.begins_with("hpay_"):
		return _pay_haul(peer, key, rec, int(what.trim_prefix("hpay_")))

	if what.begins_with("bpay_"):
		var parts: PackedStringArray = what.trim_prefix("bpay_").split("_")
		return _pay_gather(peer, key, rec, parts[0], int(parts[1])) if parts.size() == 2 else "I can't."

	if what == "ask":
		if mine and _gather(rec):
			return "%d of your %d %s are brought." % [int(rec["hired"]["got"]), int(rec["hired"]["ordered"]), _plural(str(rec["hired"]["item"]))]

		if mine and _haul(rec):
			return "I have carried %d to your place. %d of my %d paid hours are used." % [int(rec["hired"].get("moved", 0)), floori(float(rec["hired"].get("work_h", 0.0))), int(rec["hired"]["hours"])]

		if mine and _garden(rec):
			return "I work your garden until my %d paid days are up." % int(rec["hired"]["days"])

		if mine:
			return "%d of your %d logs are cut. More logs are %d copper each." % [int(rec["hired"]["cut"]), int(rec["hired"]["ordered"]), price]

		var sizes: Array = _orders().map(func(n): return "%d logs for %d copper" % [n, n * price])
		return "I cut logs for %d copper a log: %s. I follow you and fell the trees I may cut where you show me; each tree's logs go on a pile by it that is yours. Your coins go to the town." % [price, " or ".join(sizes)]

	if what.begins_with("pay_"):
		return _pay(peer, key, rec, int(what.trim_prefix("pay_")), price)

	if not mine:
		return "I work for the town today."

	if what == "follow":
		rec["hired"]["mode"] = "follow"
		town._dirty = true
		return "I follow you."

	if what == "cut":
		if _haul(rec):
			return "I haul your piles for you, not trees."

		return "I work your garden for these days, not trees." if _garden(rec) else ("I bring %s for you, not trees." % _plural(str(rec["hired"]["item"])) if _gather(rec) else _cut_here(peer, key, rec))

	if what == "garden":
		return _garden_here(peer, key, rec) if _garden(rec) else "I work for you on another order. Finish it first, or send me back to town."

	if what == "bring":
		return _bring_here(peer, key, rec) if _gather(rec) else "I work for you on another order. Finish it first, or send me back to town."

	if what == "haul":
		return _haul_here(peer, key, rec) if _haul(rec) else "I work for you on another order. Finish it first, or send me back to town."

	if what == "mine":
		return _mine_here(peer, key, rec) if _mine(rec) else "I work for you on another order. Finish it first, or send me back to town."

	if what == "home":
		if _garden(rec):
			end(rec, "")
			return "Then I go back to the town's work. The days I did not begin are paid back."

		if _gather(rec):
			var item: String = str(rec["hired"]["item"])
			end(rec, "")
			return "Then I go back to the town's work. The hours I did not work for the %s are paid back." % _plural(item)

		if _haul(rec) or _mine(rec):
			end(rec, "")
			return "Then I go back to the town's work. The hours I did not work are paid back."

		end(rec, "")
		return "Then I go back to the town's work. The logs I did not cut are paid back."

	return "..."


func _pay(peer: int, key: String, rec: Dictionary, logs: int, price: int) -> String:
	var id: String = str(rec["id"])
	var t: Dictionary = town.town_of(str(rec.get("town", "")))

	if t.is_empty() or not _orders().has(logs):
		return "I can't."

	var why: String = _may_hire(key, rec, t)

	if why != "":
		return why

	var mine: bool = hired(rec)

	if mine and (_garden(rec) or _gather(rec) or _haul(rec)):
		return ("I work your garden on another order." if _garden(rec) else ("I haul your piles on another order." if _haul(rec) else "I bring %s for you on another order." % _plural(str(rec["hired"]["item"])))) + " Send me back to town first."   # Lane B #3060: the garden words stay

	var cost: int = logs * price

	if not town.items.take_coins(peer, cost):
		return "That is %d copper for %d logs." % [cost, logs]

	t["funds_copper"] = int(t.get("funds_copper", 0)) + cost
	town._book(t, "sale", "hire: " + "felling, %d logs" % logs, 1, "a player", cost)   # Tom's ledger: a player's crew hire (#3070)
	town._dirty = true

	if mine:
		rec["hired"]["ordered"] = int(rec["hired"]["ordered"]) + logs
		rec["hired"]["paid"] = int(rec["hired"]["paid"]) + cost
		town._log(t, "%s cuts %d more logs for a player (%d copper)" % [str(rec.get("name", "")), logs, cost])
		return "%d more logs, then. Thank you." % logs

	for job in t.get("jobs", []):
		if (job.get("workers", []) as Array).has(id):
			town._put_down(t, job, id, "hired by a player")   # every order he is on: no order counts him as a hand

	rec["hired"] = {"key": key, "ordered": logs, "cut": 0, "paid": cost, "mode": "follow", "since": town._now()}
	_segs.erase(id)
	town._log(t, "%s is hired by a player for %d logs (%d copper to the funds)" % [str(rec.get("name", "")), logs, cost])
	return "Done. I follow you. Tell me where to cut trees."


# Why `key` may not hire `rec` now ("" when she may): someone else's man, one worker a player, the lend limit, unpaid today, her own town.
func _may_hire(key: String, rec: Dictionary, t: Dictionary) -> String:
	if hired(rec) and str(rec["hired"].get("key", "")) != key:
		return "I already work for someone else."

	if hired(rec):
		return ""

	for other in town.staff.values():
		if hired(other) and str(other["hired"].get("key", "")) == key:
			return "You already have a worker: %s." % str(other.get("name", ""))

	var role: String = str(rec.get("role", "worker"))   # slice 6: a miner counts against the town's miners

	if hired_count(t, role) + 1 > floori(float(town._role_count(t, role)) * float(_hc().get("most_share", 0.5))):
		return "All the free hands are out. Try tomorrow."

	if not town._working_today(rec):
		return "Tom did not pay me today. I can't work for you."

	if str(t.get("founded_by", "")) == key:
		return "You founded this town; its workers already work for it. Hire a hand from another town."   # no hire paid into funds the hirer runs (G14 plan review 2)

	return ""


# --- Slice 2: "Work my garden" (G14_S2_FARM_HIRE_PLAN.md) ---

func _garden_days() -> Array:
	return (_hc().get("garden_days", [1, 3]) as Array).map(func(n): return int(n))


func _garden(rec: Dictionary) -> bool:
	return hired(rec) and str(rec["hired"].get("kind", "")) == "garden"


# Pays for `days` game days of garden work up front into the town funds.
func _pay_garden(peer: int, key: String, rec: Dictionary, days: int) -> String:
	var t: Dictionary = town.town_of(str(rec.get("town", "")))

	if t.is_empty() or not _garden_days().has(days):
		return "I can't."

	var why: String = _may_hire(key, rec, t)

	if why != "":
		return why

	if hired(rec):
		return "I already work your garden. Send me back to town first, then hire me again." if _garden(rec) else "I work for you on another order. Finish it first, or send me back to town."

	var cost: int = days * int(_hc().get("garden_day_copper", 20))

	if not town.items.take_coins(peer, cost):
		return "That is %d copper for %d %s." % [cost, days, "day" if days == 1 else "days"]

	t["funds_copper"] = int(t.get("funds_copper", 0)) + cost
	town._book(t, "sale", "hire: " + "garden, %d days" % days, 1, "a player", cost)   # Tom's ledger: a player's crew hire (#3070)
	var id: String = str(rec["id"])

	for job in t.get("jobs", []):
		if (job.get("workers", []) as Array).has(id):
			town._put_down(t, job, id, "hired by a player")

	rec["hired"] = {"key": key, "kind": "garden", "days": days, "paid": cost, "mode": "follow", "since": town._now(), "carry": []}
	town._log(t, "%s is hired by a player to work a garden for %d days (%d copper to the funds)" % [str(rec.get("name", "")), days, cost])
	town._dirty = true
	return "Done. I follow you. Show me your garden and tell me to work it."


# Her beds (any plot kind she owns: crew_cells answers only for its owner) within r of `at`: [[world id, position], ...].
func _beds(key: String, at: Vector3, r: float) -> Array:
	var out: Array = []

	for kind in _hc().get("garden_beds", ["tilled_block", "tilled_bed"]):
		for id in town.items.crew_find_kind(at, r, str(kind)):
			if not town.items.crew_cells(int(id), key).is_empty():
				out.append([int(id), town.items.crew_item_pos(int(id))])

	return out


# Her nearest built store within r of `at` (a hire.garden_stores kind she owns), -1 for none. `id` first while it still stands there.
func _store(key: String, at: Vector3, r: float, id: int = -1) -> int:
	var best: int = -1
	var best_d: float = INF

	for kind in _hc().get("garden_stores", ["chest"]):
		var found: int = town.items.crew_refind(id, str(kind), key, at, r, 1)

		if found >= 0:
			var p: Vector3 = town.items.crew_item_pos(found)
			var d: float = Vector2(p.x - at.x, p.z - at.z).length()

			if d < best_d:
				best = found
				best_d = d

	return best


# "Work my garden here": her beds and store within hire.garden_m of where she stands, on the town's land.
func _garden_here(peer: int, key: String, rec: Dictionary) -> String:
	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	var at: Vector3 = town.items._peer_pos.get(peer, Vector3.INF)

	if t.is_empty() or at == Vector3.INF:
		return "Where?"

	if Vector2(at.x - float(t.get("x", 0.0)), at.z - float(t.get("z", 0.0))).length() > float(t.get("reserve_m", 1500.0)):
		return "That is too far from the town. I work on the town's land."

	var r: float = float(_hc().get("garden_m", 12.0))
	var beds: Array = _beds(key, at, r)

	if beds.is_empty():
		return "I see no beds of yours here."

	var box: int = _store(key, at, r)

	if box < 0:
		return "Put a chest of yours by the beds for the crops."

	var p: Vector3 = town.items.crew_item_pos(box)
	var hire: Dictionary = rec["hired"]
	hire["mode"] = "garden"
	hire["garden"] = [snappedf(at.x, 0.1), snappedf(at.z, 0.1)]
	hire["store"] = [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)]

	for k in ["at", "deliver", "full", "wgo", "wbed", "water", "no_water"]:
		hire.erase(k)

	var w: Vector3 = town.items.crew_fresh_water_near(at, float(_hc().get("water_m", 60.0)))

	if w != Vector3.INF:
		hire["water"] = [snappedf(w.x, 0.1), snappedf(w.z, 0.1)]

	town._dirty = true
	return "I work your %d %s here and put the crops in your chest.%s" % [beds.size(), "bed" if beds.size() == 1 else "beds", " I water them from the water nearby when they are dry." if w != Vector3.INF else ""]


# The tool classes he has, not broken.
func _classes(rec: Dictionary) -> Array:
	var out: Array = []

	for tool in rec.get("tools", []):
		if float(tool.get("uses", 0.0)) > 0.0 and not out.has(str(tool.get("class", ""))):
			out.append(str(tool.get("class", "")))

	return out


func _can_pick(crop_id: String, classes: Array) -> bool:
	var cls: String = str(town.items.crew_harvest_tool(crop_id))
	return cls == "hand" or classes.has(cls) or (cls == "sickle" and classes.has("scythe"))


func _carry_kg(hire: Dictionary) -> float:
	var kg: float = 0.0

	for row in hire.get("carry", []):
		kg += float(town.items.crew_item_kg(str(row[0]))) * float(row[1])

	return kg


func _carry_add(hire: Dictionary, item_id: String, n: int) -> void:
	for row in hire["carry"]:
		if str(row[0]) == item_id:
			row[1] = int(row[1]) + n
			return

	hire["carry"].append([item_id, n])


func _carry_take(hire: Dictionary, item_id: String, n: int) -> bool:
	for row in hire["carry"]:
		if str(row[0]) == item_id and int(row[1]) >= n:
			row[1] = int(row[1]) - n

			if int(row[1]) <= 0:
				hire["carry"].erase(row)

			return true

	return false


# Puts his carry into her store: true when all of it went in.
func _deliver(hire: Dictionary) -> bool:
	var at: Vector3 = Vector3(float(hire["store"][0]), float(hire["store"][1]), float(hire["store"][2]))
	var box: int = _store(str(hire["key"]), at, 1.5)

	if box < 0:
		return false

	for row in hire["carry"].duplicate():
		var put: int = int(town.items.crew_store_add(box, str(row[0]), int(row[1])))

		if put > 0:
			_carry_take(hire, str(row[0]), put)

	return (hire["carry"] as Array).is_empty()


# One garden step (work()): at the store, put the carry in; else harvest and sow again up to farm.cells_a_step ripe square metres within
# farm.reach_m of where he stands; none there: the next ripe square metre is his new spot; none at all, or a full basket: to the store.
func garden_step(t: Dictionary, rec: Dictionary) -> void:
	var hire: Dictionary = rec["hired"]
	var key: String = str(hire["key"])
	var fc: Dictionary = town.cfg.get("farm", {})

	if bool(hire.get("deliver", false)):
		if _deliver(hire):
			hire.erase("deliver")
			hire.erase("full")
			hire.erase("at")
		elif not bool(hire.get("full", false)):
			hire["full"] = true
			_say(rec, "Your chest is full. I wait until it has room.")

		return

	if str(hire.get("wgo", "")) == "tool":
		_take_tool(rec)   # slice 4: at her store for the tool (the step runs only once he stands there)
		return

	var reach: float = float(fc.get("reach_m", 4.5))
	var own: Array = _classes(rec)
	var classes: Array = own.duplicate()
	var held: String = _held_class(hire)

	if held != "" and not classes.has(held):
		classes.append(held)   # slice 4: her sickle or scythe from her chest, not broken

	var lack: String = ""
	var here: Vector2 = _spot(hire)
	var garden: Vector3 = town._v3(Vector2(float(hire["garden"][0]), float(hire["garden"][1])))
	var next: Vector2 = Vector2.INF
	var done: int = 0
	var most: int = int(fc.get("cells_a_step", 10))
	var worn: Array = []

	for bed in _beds(key, garden, float(_hc().get("garden_m", 12.0))):
		var cells: Array = town.items.crew_cells(int(bed[0]), key)

		for i in cells.size():
			var row: Array = cells[i]

			if str(row[0]) == "" or int(row[1]) < 3:
				continue

			if not _can_pick(str(row[0]), classes):
				if lack == "":
					lack = str(town.items.crew_harvest_tool(str(row[0])))

				continue

			var cell: Vector3 = row[2]

			if Vector2(cell.x, cell.z).distance_to(here) > reach:
				if next == Vector2.INF:
					next = Vector2(cell.x, cell.z)

				continue

			if done >= most:
				continue

			var crop: String = str(row[0])
			var cls: String = str(town.items.crew_harvest_tool(crop))

			for got in town.items.crew_harvest(int(bed[0]), i, classes, key):
				_carry_add(hire, str(got[0]), int(got[1]))

			if cls != "hand" and not worn.has(cls):
				worn.append(cls)   # one wear a step for each tool used, as the town farmer's harvest step (a player's swath swing)

			done += 1

			for sow_id in town.items.crew_crop_seeds(crop):
				var need_n: int = int(town.items.crew_sow_count(str(sow_id)))

				if need_n > 0 and bool(town.items.crew_sowable_now(str(sow_id), cell)) and _carry_take(hire, str(sow_id), need_n):
					if str(town.items.crew_sow(int(bed[0]), i, str(sow_id), key)) != "":
						_carry_add(hire, str(sow_id), need_n)   # refused (the square metre is a bush that stays): the seed stays in the basket

					break

	for wcls in worn:
		if own.has(wcls) or (wcls == "sickle" and own.has("scythe")):
			town._wear(t, {"kind": "farm", "workers": [str(rec["id"])]}, 1.0, str(wcls))
		else:
			hire["tool_row"][2] = int(hire["tool_row"][2]) + 1   # her tool wears a use a step, as hers in her hands (tool_wear per_use 1)

	if done > 0 or next != Vector2.INF or not (hire["carry"] as Array).is_empty():
		hire.erase("wgo")   # ripe crops first (slice 3 rule 5): a water errand starts again after them

	if done > 0:
		town._dirty = true

		if _carry_kg(hire) >= float(_hc().get("carry_kg", 20.0)):
			_to_store(hire)

		return

	if next != Vector2.INF:
		hire["at"] = [snappedf(next.x, 0.1), snappedf(next.y, 0.1)]
		town._dirty = true
	elif not (hire["carry"] as Array).is_empty():
		_to_store(hire)
	elif lack != "" and not hire.has("tool_row") and town._now() - float(hire.get("tool_try", -1.0e12)) >= 3600.0:
		hire["wgo"] = "tool"   # slice 4: to her store for a tool of that class
		hire["tool_need"] = lack
		hire["at"] = [float(hire["store"][0]), float(hire["store"][2])]
		town._dirty = true
	else:
		_water_step(rec, garden)


# The tool class of her tool he holds (slice 4), "" for none or broken (its wear at its durability: inst max_d, else items.json durability).
func _held_class(hire: Dictionary) -> String:
	if not hire.has("tool_row"):
		return ""

	var row: Array = hire["tool_row"]
	var entry: Dictionary = town.items.table.entry(str(row[0]))
	var most: int = int((row[1] as Dictionary).get("max_d", entry.get("durability", 0)))
	return str(entry.get("tool_class", "")) if most <= 0 or int(row[2]) < most else ""


# Slice 4: at her store, the best tool there of class `need` (a scythe also for a sickle crop): taken with its slot data.
func _take_tool(rec: Dictionary) -> void:
	var hire: Dictionary = rec["hired"]
	var need: String = str(hire.get("tool_need", ""))
	var box: int = _store(str(hire["key"]), Vector3(float(hire["store"][0]), float(hire["store"][1]), float(hire["store"][2])), 1.5)

	for item in _hc().get("reap_tools", []):
		var cls: String = str(town.items.table.entry(str(item)).get("tool_class", ""))

		if box < 0 or not (cls == need or (need == "sickle" and cls == "scythe")):
			continue

		var row: Array = town.items.crew_store_take_one(box, str(item))

		if not row.is_empty():
			hire["tool_row"] = row
			break

	if not hire.has("tool_row"):
		hire["tool_try"] = town._now()   # looked again a game hour later

		if not bool(hire.get("said_tool", false)):
			hire["said_tool"] = true
			_say(rec, "I have no %s. Put one in your chest and I cut the %s too." % [need, "grain" if need in ["sickle", "scythe"] else "crops that need it"])

	for k in ["wgo", "at", "tool_need"]:
		hire.erase(k)

	town._dirty = true


# Slice 3: one watering step, at his spot. wgo: "get" (at her store: take a container), "fill" (at the water), "pour" (at bed wbed).
func _water_step(rec: Dictionary, garden: Vector3) -> void:
	var hire: Dictionary = rec["hired"]
	var key: String = str(hire["key"])
	var go: String = str(hire.get("wgo", ""))

	if go == "get":
		var box: int = _store(key, Vector3(float(hire["store"][0]), float(hire["store"][1]), float(hire["store"][2])), 1.5)

		for item in _hc().get("water_containers", ["bucket"]):
			var row: Array = town.items.crew_store_take_one(box, str(item)) if box >= 0 else []

			if not row.is_empty():
				hire["vessel"] = str(item)
				hire["vessel_row"] = row   # [item id, inst, wear]: the same container goes back (review #3057: its quality and maker stay)
				hire["ml"] = mini(int(row[2]), int(town.items.crew_container_ml(str(item))))   # a container's wear is the water in it
				break

		hire.erase("wgo")
		hire.erase("at")

		if not hire.has("vessel"):
			hire["vessel_try"] = town._now()   # looked again a game hour later (review #3057 nit 1)

			if not bool(hire.get("said_vessel", false)):
				hire["said_vessel"] = true
				_say(rec, "Put a bucket in your chest and I water your beds too.")

		town._dirty = true
		return

	if go == "fill":
		hire["ml"] = int(town.items.crew_container_ml(str(hire["vessel"])))
		hire.erase("wgo")
		hire.erase("at")
		town._dirty = true
		return

	if go == "pour":
		var target: Vector2 = Vector2(float(hire["wbed"][0]), float(hire["wbed"][1]))

		for bed in _beds(key, garden, float(_hc().get("garden_m", 12.0))):
			if Vector2(bed[1].x, bed[1].z).distance_to(target) < 0.5:
				hire["ml"] = maxi(int(hire.get("ml", 0)) - int(town.items.crew_water_bed(int(bed[0]), int(hire.get("ml", 0)), key)), 0)
				break

		hire.erase("wgo")
		hire.erase("at")
		town._dirty = true
		return

	# Not on an errand: the next one, if a bed is dry.
	var dry: Array = _driest_dry(key, garden)

	if dry.is_empty():
		return

	if not hire.has("water"):
		if not bool(hire.get("no_water", false)):
			hire["no_water"] = true
			_say(rec, "No fresh water near your garden. The rain must water it.")

		return

	if not hire.has("vessel"):
		if town._now() - float(hire.get("vessel_try", -1.0e12)) >= 3600.0:
			hire["wgo"] = "get"
			hire["at"] = [float(hire["store"][0]), float(hire["store"][2])]
			town._dirty = true

		return

	if int(hire.get("ml", 0)) <= 0:
		hire["wgo"] = "fill"
		hire["at"] = [float(hire["water"][0]), float(hire["water"][1])]
	else:
		hire["wgo"] = "pour"
		hire["wbed"] = [snappedf(dry[1].x, 0.1), snappedf(dry[1].z, 0.1)]
		hire["at"] = hire["wbed"].duplicate()

	town._dirty = true


# Her driest bed with a crop below the damp line: [world id, position], [] for none.
func _driest_dry(key: String, garden: Vector3) -> Array:
	var best: Array = []
	var low: float = INF

	for bed in _beds(key, garden, float(_hc().get("garden_m", 12.0))):
		var wet: Array = town.items.crew_bed_water(int(bed[0]), key)

		if wet.size() >= 2 and float(wet[0]) < float(wet[1]) and float(wet[0]) < low:
			low = float(wet[0])
			best = bed

	return best


func _to_store(hire: Dictionary) -> void:
	hire["deliver"] = true
	hire["at"] = [float(hire["store"][0]), float(hire["store"][2])]
	town._dirty = true


# At the contract's end: the carry into her store; what does not fit onto goods piles by it, kept for her (as the log piles: t.hire_piles).
func _garden_leave(rec: Dictionary) -> void:
	var hire: Dictionary = rec["hired"]

	if hire.has("vessel"):   # slice 3: her own container goes back, as it was, with the water left in it
		var row: Array = (hire.get("vessel_row", [str(hire["vessel"]), {}, 0]) as Array).duplicate(true)
		row[2] = int(hire.get("ml", 0))
		var back_at: Vector3 = Vector3(float(hire["store"][0]), float(hire["store"][1]), float(hire["store"][2])) if hire.has("store") else town._v3(_spot(hire))
		var box: int = _store(str(hire["key"]), back_at, 1.5) if hire.has("store") else -1

		if not (box >= 0 and bool(town.items.crew_store_put_one(box, row))):
			town.items.crew_drop_one(row, back_at + Vector3(1.2, 0.0, 0.6), "hire:" + str(hire["key"]))

		hire.erase("vessel")
		hire.erase("vessel_row")

	if hire.has("tool_row"):   # slice 4: her tool goes back as it was, plus its wear
		var trow: Array = (hire["tool_row"] as Array).duplicate(true)
		var tat: Vector3 = Vector3(float(hire["store"][0]), float(hire["store"][1]), float(hire["store"][2])) if hire.has("store") else town._v3(_spot(hire))
		var tbox: int = _store(str(hire["key"]), tat, 1.5) if hire.has("store") else -1

		if not (tbox >= 0 and bool(town.items.crew_store_put_one(tbox, trow))):
			town.items.crew_drop_one(trow, tat + Vector3(-1.2, 0.0, 0.6), "hire:" + str(hire["key"]))

		hire.erase("tool_row")

	if (hire.get("carry", []) as Array).is_empty() or not hire.has("store"):
		return

	if _deliver(hire):
		return

	var at: Vector3 = Vector3(float(hire["store"][0]), float(hire["store"][1]), float(hire["store"][2])) + Vector3(1.2, 0.0, 0.0)
	var by: String = "hire:" + str(hire["key"])

	for row in hire["carry"]:
		var number: int = int(town.items.table.number_of(str(row[0])))

		if number > 0:
			var pid: int = int(town.items.crew_pile_goods(-1, at, number, int(row[1]), by))
			_keep_pile(rec, pid, by, at, number)

	hire["carry"] = []


# --- Slice 4: "Bring stones / sticks here" (G14_S4_SICKLE_GATHER_PLAN.md) ---

func _gather_orders() -> Array:
	return (_hc().get("gather_orders", [20, 50]) as Array).map(func(n): return int(n))


func _gather(rec: Dictionary) -> bool:
	return hired(rec) and str(rec["hired"].get("kind", "")) == "gather"


func _gather_item(item: String) -> bool:
	return (_hc().get("gather_items", ["stone", "stick"]) as Array).has(item)


# His time is the price (review #3060: a stone lot of 60 is worth 1 copper): the town wage by the game hour of a work day.
func _hour_copper() -> float:
	var wh: Array = town.cfg.get("work_hours", [7, 18])
	return float(_hc().get("garden_day_copper", 20)) / maxf(float(wh[1]) - float(wh[0]), 1.0)


# A fair guess of the hours an order takes: hire.gather_trip_h a trip, an armful (startup.carry) a trip; 1 at least.
func _gather_hours(item: String, n: int) -> int:
	return maxi(ceili(ceilf(float(n) / float(maxi(town._carry_most(item), 1))) * float(_hc().get("gather_trip_h", 0.5))), 1)


func _gather_cost(item: String, n: int) -> int:
	return ceili(float(_gather_hours(item, n)) * _hour_copper())


func _haul(rec: Dictionary) -> bool:
	return hired(rec) and str(rec["hired"].get("kind", "")) == "haul"


func _timed(rec: Dictionary) -> bool:
	return _gather(rec) or _haul(rec) or _mine(rec)


func _mine(rec: Dictionary) -> bool:
	return hired(rec) and str(rec["hired"].get("kind", "")) == "mine"


func _mine_hours() -> Array:
	return (_hc().get("mine_hours", [3, 11]) as Array).map(func(h): return int(h))


func _pay_mine(peer: int, key: String, rec: Dictionary, hours: int) -> String:
	var t: Dictionary = town.town_of(str(rec.get("town", "")))

	if t.is_empty() or not _mine_hours().has(hours):
		return "I can't."

	var why: String = _may_hire(key, rec, t)

	if why != "":
		return why

	if hired(rec):
		return "I work for you on another order. Finish it first, or send me back to town."

	if not town.has_tool(rec, "mine"):
		return "My pick is broken. Ask another miner."

	var cost: int = ceili(float(hours) * _hour_copper())

	if not town.items.take_coins(peer, cost):
		return "That is %d copper for %d hours." % [cost, hours]

	t["funds_copper"] = int(t.get("funds_copper", 0)) + cost
	town._book(t, "sale", "hire: " + "mining, %d hours" % hours, 1, "a player", cost)   # Tom's ledger: a player's crew hire (#3070)
	var id: String = str(rec["id"])

	for job in t.get("jobs", []):
		if (job.get("workers", []) as Array).has(id):
			town._put_down(t, job, id, "hired by a player")

	rec["hired"] = {"key": key, "kind": "mine", "hours": hours, "work_h": 0.0, "paid": cost, "mined": 0, "mode": "follow", "since": town._now()}
	town._log(t, "%s is hired by a player to mine for %d hours (%d copper to the funds)" % [str(rec.get("name", "")), hours, cost])
	town._dirty = true
	return "Done. I follow you. Show me the rock."


# "Mine here": a strip from where she stands, the way she faces (the "Cut trees here" checks).
func _mine_here(peer: int, key: String, rec: Dictionary) -> String:
	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	var at: Vector3 = town.items._peer_pos.get(peer, Vector3.INF)

	if t.is_empty() or at == Vector3.INF:
		return "Where?"

	if Vector2(at.x - float(t.get("x", 0.0)), at.z - float(t.get("z", 0.0))).length() > float(t.get("reserve_m", 1500.0)):
		return "That is too far from the town. I work on the town's land."

	var length: float = float(_hc().get("mine_strip_m", 20.0))
	var yaw: float = float(town.items.yaw_of.call(peer)) if town.items.yaw_of.is_valid() else 0.0
	var fwd: Vector2 = Vector2(-sin(yaw), -cos(yaw))   # a body faces -Z
	var b: Vector2 = Vector2(at.x, at.z) + fwd * length
	var mid: Vector3 = Vector3(at.x + fwd.x * length * 0.5, at.y, at.z + fwd.y * length * 0.5)

	var side: float = float(_hc().get("mine_reach_m", 6.0))

	if bool(town.items.crew_others_build_near(mid, length * 0.5 + side + float(_hc().get("clear_m", 8.0)), key)):
		return "Someone else has built near here. I won't mine there."

	var hire: Dictionary = rec["hired"]
	hire["mode"] = "mine"
	hire["strip"] = [snappedf(at.x, 0.1), snappedf(at.z, 0.1), snappedf(b.x, 0.1), snappedf(b.y, 0.1)]
	hire["at"] = [snappedf(at.x, 0.1), snappedf(at.z, 0.1)]   # he walks to the strip's start and looks for the first rock from there
	hire.erase("rock")
	town._dirty = true
	return "I break the rocks here, %d metres that way. What I break goes on piles by each rock; they are yours." % int(length)


# One step at her strip. With no rock chosen: he looks for the nearest rock within hire.mine_reach_m of the strip that his pick may break
# (crew_mine_find, the town miner's rules) and walks to it (hire.at, hire.mine_stand_m from it; work() steps only when he stands there).
# With one: a blow with his own pick on that rock only (crew_mine within hire.mine_hit_m of its spot), the goods onto her piles beside it,
# kept for her; his pick wears a use only when a blow lands. The rock gone: the next step looks again. No rock left: he follows her.
# NPC same rules (coordinator 24 Dec 2026, review #3062): find, walk, then strike; no blow from afar.
func mine_step(t: Dictionary, rec: Dictionary) -> void:
	var hire: Dictionary = rec["hired"]
	var by: String = "hire:" + str(hire["key"])
	var tool_id: String = town._hand_tool(rec, "mine")
	town._dirty = true

	if not hire.has("rock"):
		var a: Vector2 = Vector2(float(hire["strip"][0]), float(hire["strip"][1]))
		var b: Vector2 = Vector2(float(hire["strip"][2]), float(hire["strip"][3]))
		var found: Dictionary = town.items.crew_mine_find({"a": town._v3(a), "b": town._v3(b)}, float(_hc().get("mine_reach_m", 6.0)), tool_id)

		if found.has("wait"):
			return   # the ground there is not laid out yet

		if found.has("no_tool"):
			_mine_stop(rec, "My pick is broken. I follow you; I can't mine until I have one.")
			return

		if not found.has("pos"):
			_mine_stop(rec, "No rock left here that I can break. I follow you; show me another place.")
			return

		var pos: Vector3 = found["pos"]
		var was: Vector2 = _spot(hire)
		var away: Vector2 = was - Vector2(pos.x, pos.z)
		var stand: Vector2 = Vector2(pos.x, pos.z) + (away.normalized() if away.length() > 0.1 else Vector2.RIGHT) * float(_hc().get("mine_stand_m", 1.5))
		hire["rock"] = [snappedf(pos.x, 0.01), snappedf(pos.y, 0.01), snappedf(pos.z, 0.01)]
		hire["at"] = [snappedf(stand.x, 0.1), snappedf(stand.y, 0.1)]   # he walks to the rock first
		return

	var rock: Vector3 = Vector3(float(hire["rock"][0]), float(hire["rock"][1]), float(hire["rock"][2]))
	var got: Dictionary = town.items.crew_mine({"a": rock, "b": rock}, float(_hc().get("mine_hit_m", 0.5)), tool_id)

	if got.has("wait"):
		return

	if got.has("no_tool"):
		_mine_stop(rec, "My pick is broken. I follow you; I can't mine until I have one.")
		return

	if got.is_empty():
		hire.erase("rock")   # that rock is gone: the next step looks for another
		return

	var job: Dictionary = {"kind": "mine", "workers": [str(rec["id"])]}
	town._wear(t, job)   # the blow landed: his pick wears a use, as a town miner's
	var here: Vector2 = _spot(hire)
	var pos2: Vector3 = got["pos"]
	var toward: Vector2 = Vector2(here.x - pos2.x, here.y - pos2.z)
	var off: Vector2 = toward.normalized() * 1.5 if toward.length() > 0.1 else Vector2(1.5, 0.0)
	var pile_at: Vector3 = Vector3(pos2.x + off.x, pos2.y, pos2.z + off.y)

	for g in got.get("goods", []):
		var pid: int = int(town.items.crew_pile_goods(-1, pile_at, int(g[0]), int(g[1]), by))
		_keep_pile(rec, pid, by, pile_at, int(g[0]))
		hire["mined"] = int(hire.get("mined", 0)) + int(g[1])


func _mine_stop(rec: Dictionary, line: String) -> void:
	var hire: Dictionary = rec["hired"]
	hire["mode"] = "follow"

	for k in ["strip", "at", "rock"]:
		hire.erase(k)

	_say(rec, line)


func _haul_hours() -> Array:
	return (_hc().get("haul_hours", [3, 11]) as Array).map(func(h): return int(h))


# The shoulder logs one body carries (weights.json shoulder_logs_max, the player's limit; server_items CarryRules.shoulder_max).
func _shoulder_most() -> int:
	var cc = town.items.get("_carry_cfg")
	return maxi(int((cc as Dictionary).get("shoulder_logs_max", 2)) if cc is Dictionary else 2, 1)


# A log (a shoulder log, or the plain "log"): 2 a trip; else an armful (startup.carry).
func _is_log(number: int) -> bool:
	var id: String = str(town.items.table.id_of(number))
	return id == "log" or str(town.items.table.entry(id).get("carry", "")) == "shoulder"


func _haul_most(number: int) -> int:
	return _shoulder_most() if _is_log(number) else maxi(town._carry_most(str(town.items.table.id_of(number))), 1)


# Her kept piles (t.hire_piles by "hire:<key>": slice 1 logs, slice 4 goods) that he may haul to `spot`.
# Never his own drop piles (review #3061 must-fix: a third kind lies 4.5 m out, past haul_skip_m): hire.dest, by id or place (ids change on restart).
func _haul_rows(t: Dictionary, key: String, spot: Vector3, skip: Array, dest: Dictionary = {}) -> Array:
	var out: Array = []

	for p in t.get("hire_piles", []):
		if (p as Array).size() < 7 or str(p[1]) != "hire:" + key or skip.has(int(p[0])):
			continue

		if dest.values().any(func(v): return int(v[0]) == int(p[0]) or ((v as Array).size() >= 5 and Vector2(float(p[3]) - float(v[3]), float(p[5]) - float(v[4])).length() < 2.0)):
			continue

		var d: float = Vector2(float(p[3]) - spot.x, float(p[5]) - spot.z).length()

		if d > float(_hc().get("haul_skip_m", 4.0)) and d <= float(_hc().get("haul_m", 150.0)):
			out.append(p)

	out.sort_custom(func(a, b): return Vector2(float(a[3]) - spot.x, float(a[5]) - spot.z).length() < Vector2(float(b[3]) - spot.x, float(b[5]) - spot.z).length())
	return out


func _pay_haul(peer: int, key: String, rec: Dictionary, hours: int) -> String:
	var t: Dictionary = town.town_of(str(rec.get("town", "")))

	if t.is_empty() or not _haul_hours().has(hours):
		return "I can't."

	var why: String = _may_hire(key, rec, t)

	if why != "":
		return why

	if hired(rec):
		return "I work for you on another order. Finish it first, or send me back to town."

	if not (t.get("hire_piles", []) as Array).any(func(p): return (p as Array).size() >= 7 and str(p[1]) == "hire:" + key):
		return "No piles are kept for you. A worker of this town lays them when he cuts or brings for you."

	var cost: int = ceili(float(hours) * _hour_copper())

	if not town.items.take_coins(peer, cost):
		return "That is %d copper for %d hours." % [cost, hours]

	t["funds_copper"] = int(t.get("funds_copper", 0)) + cost
	town._book(t, "sale", "hire: " + "hauling, %d hours" % hours, 1, "a player", cost)   # Tom's ledger: a player's crew hire (#3070)
	var id: String = str(rec["id"])

	for job in t.get("jobs", []):
		if (job.get("workers", []) as Array).has(id):
			town._put_down(t, job, id, "hired by a player")

	rec["hired"] = {"key": key, "kind": "haul", "hours": hours, "work_h": 0.0, "paid": cost, "moved": 0, "mode": "follow", "since": town._now(), "bad": []}
	town._log(t, "%s is hired by a player to haul for %d hours (%d copper to the funds)" % [str(rec.get("name", "")), hours, cost])
	town._dirty = true
	return "Done. I follow you. Show me where you want your piles."


# "Haul them here": the drop spot where she stands (the "Bring them here" checks).
func _haul_here(peer: int, key: String, rec: Dictionary) -> String:
	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	var at: Vector3 = town.items._peer_pos.get(peer, Vector3.INF)

	if t.is_empty() or at == Vector3.INF:
		return "Where?"

	if Vector2(at.x - float(t.get("x", 0.0)), at.z - float(t.get("z", 0.0))).length() > float(t.get("reserve_m", 1500.0)):
		return "That is too far from the town. I work on the town's land."

	if bool(town.items.crew_others_build_near(at, float(_hc().get("clear_m", 8.0)), key)):
		return "Someone else has built here. Show me a place of your own."

	var hire: Dictionary = rec["hired"]
	hire["mode"] = "haul"
	hire["spot"] = [snappedf(at.x, 0.1), snappedf(at.y, 0.1), snappedf(at.z, 0.1)]
	hire["dest"] = {}

	for k in ["at", "trip"]:
		hire.erase(k)

	town._dirty = true
	return "I carry your piles from near here to where you stand."


# One haul step at his spot: lay the load he carries on her pile at the drop spot; else take a load off the pile he walked to; else the next pile.
func haul_step(t: Dictionary, rec: Dictionary) -> void:
	var hire: Dictionary = rec["hired"]
	var by: String = "hire:" + str(hire["key"])
	var spot: Vector3 = Vector3(float(hire["spot"][0]), float(hire["spot"][1]), float(hire["spot"][2]))
	town._dirty = true

	if not (hire.get("load", []) as Array).is_empty():
		_haul_lay(rec, spot)
		hire.erase("at")
		return

	var trip: Dictionary = hire.get("trip", {})

	if trip.is_empty():
		var bad: Array = (hire.get("bad", []) as Array).map(func(b): return int(b))   # ids load as floats (review #3060)
		hire["bad"] = bad
		var rows: Array = _haul_rows(t, str(hire["key"]), spot, bad, hire.get("dest", {}))

		if rows.is_empty():
			end(rec, "All your piles in reach are here. I go back to town.")
			return

		var p: Array = rows[0]
		hire["trip"] = {"pos": [float(p[3]), float(p[4]), float(p[5])], "since": town._now(), "id": int(p[0]), "number": int(p[6]), "skip": int(p[0])}
		hire["at"] = [float(p[3]), float(p[5])]
		return

	var at: Vector3 = Vector3(float(trip["pos"][0]), float(trip["pos"][1]), float(trip["pos"][2]))
	var pid: int = int(town.items.crew_pile_find(int(trip["id"]), at, int(trip["number"]), by))
	hire.erase("trip")
	hire.erase("at")

	if pid < 0:
		_unkeep(t, int(trip["id"]))   # gone: she took it, or it went public
		return

	var got: Array = town.items.crew_pile_take(pid, by, _haul_most(int(trip["number"])))

	if int(got[1]) > 0:
		hire["load"] = [int(got[0]), int(got[1])]

	if int(town.items.crew_pile_count(pid, by)) <= 0:
		_unkeep(t, int(trip["id"]))


func _unkeep(t: Dictionary, row_id: int) -> void:
	t["hire_piles"] = (t.get("hire_piles", []) as Array).filter(func(p): return int(p[0]) != row_id)


# The load onto her pile of that kind at the drop spot: logs side by side 1.5 m along +x, goods along -x; kept for her (_keep_pile).
func _haul_lay(rec: Dictionary, spot: Vector3) -> void:
	var hire: Dictionary = rec["hired"]
	var carried: Array = hire.get("load", [])
	var by: String = "hire:" + str(hire["key"])
	var number: int = int(carried[0])
	var log_kind: bool = _is_log(number)
	var dest: Dictionary = hire.get("dest", {})
	var row: Array = dest.get(str(number), [-1, dest.values().filter(func(v): return bool(v[2]) == log_kind).size(), log_kind])   # [pile id, slot on its side, a log]
	var at: Vector3 = spot + Vector3((1.5 if log_kind else -1.5) * float(int(row[1]) + 1), 0.0, 0.0)
	var pid: int = int(town.items.crew_pile_logs(int(row[0]), at, number, int(carried[1]), 0.0, by)) if log_kind else int(town.items.crew_pile_goods(int(row[0]), at, number, int(carried[1]), by))
	dest[str(number)] = [pid, int(row[1]), log_kind, snappedf(at.x, 0.01), snappedf(at.z, 0.01)]   # [pile id, slot, a log, x, z]
	hire["dest"] = dest
	_keep_pile(rec, pid, by, at, number)
	hire["moved"] = int(hire.get("moved", 0)) + int(carried[1])
	hire.erase("load")


func _plural(item: String) -> String:
	return {"stone": "stones", "stick": "sticks"}.get(item, item)


func _pay_gather(peer: int, key: String, rec: Dictionary, item: String, n: int) -> String:
	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	if t.is_empty() or not _gather_item(item) or not _gather_orders().has(n):
		return "I can't."

	var why: String = _may_hire(key, rec, t)

	if why != "":
		return why

	if hired(rec):
		return "I work for you on another order. Finish it first, or send me back to town."

	var cost: int = _gather_cost(item, n)

	if not town.items.take_coins(peer, cost):
		return "That is %d copper for %d %s." % [cost, n, _plural(item)]

	t["funds_copper"] = int(t.get("funds_copper", 0)) + cost
	town._book(t, "sale", "hire: " + "gathering, %d %s" % [n, _plural(item)], 1, "a player", cost)   # Tom's ledger: a player's crew hire (#3070)
	var id: String = str(rec["id"])

	for job in t.get("jobs", []):
		if (job.get("workers", []) as Array).has(id):
			town._put_down(t, job, id, "hired by a player")

	rec["hired"] = {"key": key, "kind": "gather", "item": item, "ordered": n, "got": 0, "hours": _gather_hours(item, n), "work_h": 0.0, "paid": cost, "mode": "follow", "since": town._now(), "bad": []}
	town._log(t, "%s is hired by a player to bring %d %s (%d copper to the funds)" % [str(rec.get("name", "")), n, _plural(item), cost])
	town._dirty = true
	return "Done. I follow you. Show me where you want them."


# "Bring them here": the pile spot where she stands, on the town's land, not by another player's building.
func _bring_here(peer: int, key: String, rec: Dictionary) -> String:
	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	var at: Vector3 = town.items._peer_pos.get(peer, Vector3.INF)

	if t.is_empty() or at == Vector3.INF:
		return "Where?"

	if Vector2(at.x - float(t.get("x", 0.0)), at.z - float(t.get("z", 0.0))).length() > float(t.get("reserve_m", 1500.0)):
		return "That is too far from the town. I work on the town's land."

	if bool(town.items.crew_others_build_near(at, float(_hc().get("clear_m", 8.0)), key)):
		return "Someone else has built here. Show me a place of your own."

	var hire: Dictionary = rec["hired"]
	hire["mode"] = "gather"
	hire["spot"] = [snappedf(at.x, 0.1), snappedf(at.y, 0.1), snappedf(at.z, 0.1)]

	for k in ["at", "trip"]:
		hire.erase(k)

	town._dirty = true
	return "I bring the loose %s from near here and pile them where you stand." % _plural(str(hire["item"]))


# One gather step at his spot: lay the armful he carries on her pile; else take the armful he walked to; else find the next.
func gather_step(rec: Dictionary) -> void:
	var hire: Dictionary = rec["hired"]
	var item: String = str(hire["item"])
	var spot: Vector3 = Vector3(float(hire["spot"][0]), float(hire["spot"][1]), float(hire["spot"][2]))
	town._dirty = true

	if int(hire.get("carry_n", 0)) > 0:
		var number: int = int(town.items.table.number_of(item))
		var by: String = "hire:" + str(hire["key"])
		var pid: int = int(town.items.crew_pile_goods(-1, spot, number, int(hire["carry_n"]), by))
		_keep_pile(rec, pid, by, spot, number)
		hire["got"] = int(hire["got"]) + int(hire["carry_n"])
		hire["carry_n"] = 0
		hire.erase("at")

		if int(hire["got"]) >= int(hire["ordered"]):
			end(rec, "Your %d %s are brought. I go back to town." % [int(hire["got"]), _plural(item)])

		return

	var trip: Dictionary = hire.get("trip", {})

	if trip.is_empty():
		var bad: Array = (hire.get("bad", []) as Array).map(func(b): return b if b is String else int(b))   # review #3060 nit: ids load as floats
		hire["bad"] = bad
		var found: Dictionary = town.items.crew_gather_find(spot, float(_hc().get("gather_m", 60.0)), item, bad)

		if found.has("wait"):
			return

		if found.is_empty():
			hire["mode"] = "follow"
			hire.erase("spot")
			hire.erase("at")
			_say(rec, "No more loose %s near here. Show me another place." % _plural(item))
			return

		var p: Vector3 = found["pos"]
		trip = {"pos": [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)], "since": town._now()}

		if found.has("plant"):
			trip["plant"] = [int(found["plant"][0].x), int(found["plant"][0].y), int(found["plant"][1])]
			trip["name"] = str(found["name"])
			trip["skip"] = str(found["key"])
		else:
			trip["id"] = int(found["id"])
			trip["skip"] = int(found["id"])

		hire["trip"] = trip
		hire["at"] = [trip["pos"][0], trip["pos"][2]]
		return

	var what: Dictionary = {"plant": [Vector2i(int(trip["plant"][0]), int(trip["plant"][1])), int(trip["plant"][2])], "name": str(trip["name"]), "kind": item} if trip.has("plant") else {"id": int(trip["id"])}
	var n: int = int(town.items.crew_gather_take(what, mini(town._carry_most(item), int(hire["ordered"]) - int(hire["got"]))))   # review #3060 nit: no more than the order
	hire.erase("trip")
	hire.erase("at")

	if n > 0:
		hire["carry_n"] = n   # back to her spot with the armful (_spot: no "at")


# A target he could not reach in hire.trip_h game hours is skipped for the contract (work(): checked before the in-person test).
func _trip_timeout(hire: Dictionary) -> void:
	var trip: Dictionary = hire.get("trip", {})

	if not trip.is_empty() and town._now() - float(trip.get("since", town._now())) > float(_hc().get("trip_h", 1.0)) * 3600.0:
		(hire["bad"] as Array).append(trip["skip"])
		hire.erase("trip")
		hire.erase("at")
		town._dirty = true


# "Cut trees here": the strip from where the player stands, the way they face.
func _cut_here(peer: int, key: String, rec: Dictionary) -> String:
	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	var at: Vector3 = town.items._peer_pos.get(peer, Vector3.INF)

	if t.is_empty() or at == Vector3.INF:
		return "Where?"

	if Vector2(at.x - float(t.get("x", 0.0)), at.z - float(t.get("z", 0.0))).length() > float(t.get("reserve_m", 1500.0)):
		return "That is too far from the town. I work on the town's land."

	var hc: Dictionary = _hc()
	var length: float = float(hc.get("strip_m", 30.0))
	var yaw: float = float(town.items.yaw_of.call(peer)) if town.items.yaw_of.is_valid() else 0.0
	var fwd: Vector2 = Vector2(-sin(yaw), -cos(yaw))   # a body faces -Z
	var b: Vector2 = Vector2(at.x, at.z) + fwd * length
	var mid: Vector3 = Vector3(at.x + fwd.x * length * 0.5, at.y, at.z + fwd.y * length * 0.5)

	if bool(town.items.crew_others_build_near(mid, length * 0.5 + float(hc.get("reach_m", 12.0)) + float(hc.get("clear_m", 8.0)), key)):
		return "Someone else has built near here. I won't cut trees there."

	var hire: Dictionary = rec["hired"]
	hire["mode"] = "cut"
	hire["strip"] = [snappedf(at.x, 0.1), snappedf(at.z, 0.1), snappedf(b.x, 0.1), snappedf(b.y, 0.1)]

	for k in ["at", "carry", "empty"]:
		hire.erase(k)   # a new strip

	_segs.erase(str(rec["id"]))
	town._dirty = true
	return "I cut the trees I may cut here, %d metres that way. Each tree's logs go on a pile by it; they are yours." % int(length)


# His plan on the town's shift while hired (ServerTown._plan_of): where he walks, or works.
func plan(_t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	npc["want_hold"] = []
	var hire: Dictionary = rec["hired"]
	var me: Vector2 = Vector2(npc["pos"].x, npc["pos"].z)

	if (str(hire.get("mode", "")) == "cut" and hire.has("strip")) or (str(hire.get("mode", "")) == "garden" and hire.has("garden")) or (str(hire.get("mode", "")) in ["gather", "haul"] and hire.has("spot")) or (str(hire.get("mode", "")) == "mine" and hire.has("strip")):
		var goal: Vector2 = _spot(hire)

		if me.distance_to(goal) > float(_hc().get("work_near_m", 3.0)) * 0.8:
			return {"goal": town._via_road(rec, npc, town._v3(goal)), "mps": 1.3}

		return {"face": town._v3(goal), "work": true}

	var peer: int = _peer_of(str(hire.get("key", "")))

	if peer < 0:
		return {"face": npc["pos"] + Vector3(0.0, 0.0, 1.0), "work": false}   # the hirer is away: he waits where he is (work() ends it after hire.away_h)

	hire.erase("away_s")

	var at: Vector3 = town.items._peer_pos[peer]

	if me.distance_to(Vector2(at.x, at.z)) > float(_hc().get("follow_m", 3.0)):
		return {"goal": at, "mps": 1.6}

	return {"face": at, "work": false}


# Where he stands to work: the tree he chops (hire.at), else the strip's start.
func _spot(hire: Dictionary) -> Vector2:
	if hire.has("at"):
		return Vector2(float(hire["at"][0]), float(hire["at"][1]))

	if hire.has("garden"):
		return Vector2(float(hire["garden"][0]), float(hire["garden"][1]))

	if hire.has("spot"):
		return Vector2(float(hire["spot"][0]), float(hire["spot"][2]))

	return Vector2(float(hire["strip"][0]), float(hire["strip"][1]))


# The felling steps (ServerTown._work): each hired worker on his strip, at his spot, at log_steps_per_hour x his speed. Also the time limit
# and the refunds owed to players now on line.
func work(dt_h: float) -> void:
	for t in town.towns:
		_pay_credit(t)
		_release_piles(t)

	for id in town.staff.keys():
		var rec: Dictionary = town.staff[id]

		if not hired(rec):
			continue

		var hire: Dictionary = rec["hired"]

		if _garden(rec) and town._now() - float(hire.get("since", town._now())) >= float(hire.get("days", 1)) * town.DAY_S:
			end(rec, "My paid days are up. Your crops are in your chest. I go back to the town's work.")
			continue

		if not _garden(rec) and town._now() - float(hire.get("since", town._now())) > float(_hc().get("days", 3)) * town.DAY_S:
			end(rec, "My time for you is up. I go back to the town's work. " + ("The hours I did not work are paid back." if _timed(rec) else "The logs I did not cut are paid back."))
			continue

		if not (str(hire.get("mode", "")) in ["cut", "garden", "gather", "haul", "mine"]) and _peer_of(str(hire.get("key", ""))) < 0:   # following a hirer who went off line
			hire["away_s"] = float(hire.get("away_s", town._now()))

			if town._now() - float(hire["away_s"]) > float(_hc().get("away_h", 2.0)) * 3600.0:
				end(rec, "")
				continue

		var t: Dictionary = town.town_of(str(rec.get("town", "")))

		var gardening: bool = str(hire.get("mode", "")) == "garden" and hire.has("garden")
		var gathering: bool = str(hire.get("mode", "")) in ["gather", "haul"] and hire.has("spot")   # slice 5: a haul runs on the gather pace and time
		var mining: bool = str(hire.get("mode", "")) == "mine" and hire.has("strip")   # slice 6

		if t.is_empty() or not town.on_shift(town._now(), t) or not (gardening or gathering or mining or (str(hire.get("mode", "")) == "cut" and hire.has("strip") and town.has_tool(rec, "log"))):
			continue

		if gathering or mining:
			if gathering:
				_trip_timeout(hire)

			hire["work_h"] = float(hire.get("work_h", 0.0)) + dt_h   # his paid time runs while he works the order on shift

			if float(hire["work_h"]) >= float(hire.get("hours", 1)):
				end(rec, "The hours you paid are used. I go back to town." if _haul(rec) or _mine(rec) else "The hours you paid are used. %d of your %d %s are brought. I go back to town." % [int(hire["got"]), int(hire["ordered"]), _plural(str(hire["item"]))])
				continue

		if town.npcs == null or not (town.npcs.npcs as Dictionary).has(str(id)):
			continue

		var npc: Dictionary = town.npcs.npcs[str(id)]

		if float(npc.get("out_s", 0.0)) > 0.0 or Vector2(npc["pos"].x, npc["pos"].z).distance_to(_spot(hire)) > float(_hc().get("work_near_m", 3.0)):
			continue   # in person: no work while he walks or lies knocked out

		var pace: float = town._speed(rec, "mine") * float(town.cfg.get("mine_steps_per_hour", 30.0)) if mining else town._speed(rec, "farm") * float(town.cfg.get("farm_steps_per_hour", 30.0)) if gardening else (float(_hc().get("gather_steps_per_hour", 60.0)) if gathering else town._speed(rec, "log") * float(town.cfg.get("log_steps_per_hour", 6.0)))
		hire["acc"] = minf(float(hire.get("acc", 0.0)) + dt_h * pace, 2.0)

		if float(hire["acc"]) < 1.0:
			continue

		hire["acc"] = float(hire["acc"]) - 1.0
		town._dirty = true

		if gardening:
			garden_step(t, rec)
		elif mining:
			mine_step(t, rec)
		elif gathering and _haul(rec):
			haul_step(t, rec)
		elif gathering:
			gather_step(rec)
		else:
			step(t, rec)
		return   # one felling step a tick at most (a step can list a flora chunk or lay a tree's logs)


# One felling step, as the town loggers' _log_step: the logs of the last tree down, onto her pile; else a blow on the next tree.
func step(t: Dictionary, rec: Dictionary) -> void:
	var hire: Dictionary = rec["hired"]
	var seg: Dictionary = _seg_of(rec)
	var lc: Dictionary = town.cfg.get("logging", {})

	if hire.has("carry") and bool(town.items.crew_log_drop(seg)):
		return   # the felled tree's logs come down: a step of its own

	if hire.has("carry"):
		var c: Array = hire["carry"]
		hire.erase("carry")
		_pile(rec, Vector3(float(c[0]), float(c[1]), float(c[2])), float(c[3]))

		if int(hire["cut"]) >= int(hire["ordered"]):
			end(rec, "Your %d logs are cut and piled. I go back to town." % int(hire["cut"]))

		return

	var job: Dictionary = {"kind": "log", "workers": [str(rec["id"])]}
	town._wear(t, job)   # his axe wears a step, as a town logger's
	var tool_id: String = str(job.get("blow_tool", town._hand_tool(rec, "log")))
	var may: Callable = func(info: Dictionary) -> bool: return town._may_cut(info)
	var tree: Dictionary = town.items.crew_log_fell(seg, float(_hc().get("reach_m", 12.0)), may, tool_id, float(lc.get("blows_a_step", 3.0)))

	if tree.has("listed") or tree.has("no_tool"):
		return

	if tree.has("chopping"):
		hire["at"] = [snappedf(tree["pos"].x, 0.1), snappedf(tree["pos"].z, 0.1)]   # he stands at the tree he chops
		return

	if tree.is_empty():
		if (seg.get("chunks", {}) as Dictionary).is_empty():
			return   # no flora chunk here is made yet: the strip waits

		hire["empty"] = int(hire.get("empty", 0)) + 1

		if int(hire["empty"]) >= int(lc.get("empty_tries", 3)):
			hire["mode"] = "follow"
			hire.erase("strip")
			hire.erase("empty")
			hire.erase("at")
			_say(rec, "No trees left here that I may cut. I follow you; show me another place.")

		return

	hire["empty"] = 0
	hire["at"] = [snappedf(tree["pos"].x, 0.1), snappedf(tree["pos"].z, 0.1)]
	hire["carry"] = [tree["pos"].x, tree["pos"].y, tree["pos"].z, float(tree["height"])]
	town._log(t, "%s felled a tree for a player" % str(rec.get("name", "")))


# The fallen tree's logs onto a pile at the tree, the hirer's (NPC same rules: no log moves far without a carry trip; G14 plan review 3).
# hire.cut counts the logs he brought down, never what is left on a pile: the hirer taking from a pile does not make him cut on.
func _pile(rec: Dictionary, at: Vector3, height: float) -> void:
	var hire: Dictionary = rec["hired"]
	var lc: Dictionary = town.cfg.get("logging", {})
	var a: Vector2 = Vector2(float(hire["strip"][0]), float(hire["strip"][1]))
	var b: Vector2 = Vector2(float(hire["strip"][2]), float(hire["strip"][3]))
	var along: Vector2 = (b - a).normalized()
	var slot: int = 0

	# shortcut: crew_take_logs takes every loose log with no owner within the tree height + take_extra_m, as the town loggers do; a neighbour's
	# loose logs lying in that circle go on her pile too (review #3051 nit 2). A fall-line test would close it.
	for row in town.items.crew_take_logs(at, height + float(lc.get("take_extra_m", 3.0)), int(lc.get("logs_a_tree", 60))):
		var pid: int = town.items.crew_pile_logs(-1, town._v3(Vector2(at.x, at.z) + along.orthogonal() * 1.5 * float(slot)), int(row[0]), int(row[1]), town._pile_rot(along, along.orthogonal()), "hire:" + str(hire["key"]))   # by "hire:<her key>" (server_items HIRE_BY): kept for her alone, as a town keeps its piles (_keeper); others hear "Those logs were cut for another player."
		hire["cut"] = int(hire["cut"]) + int(row[1])
		_keep_pile(rec, pid, "hire:" + str(hire["key"]), town._v3(Vector2(at.x, at.z) + along.orthogonal() * 1.5 * float(slot)), int(row[0]))
		slot += 1


# A hire pile is kept for the hirer hire.pile_days game days, then it is a common pile (review #3051 recheck nit 2: a hirer who never comes
# back leaves no pile kept for ever). The list is saved with the town (t.hire_piles [[pile id, by, laid seconds, x, y, z, log number], ...]):
# the place and kind find the pile again after a restart, when its world id changed (review #3051 recheck 2).
func _keep_pile(rec: Dictionary, pid: int, by: String, at: Vector3, number: int) -> void:
	var t: Dictionary = town.town_of(str(rec.get("town", "")))

	if pid < 0 or t.is_empty():
		return

	var piles: Array = t.get("hire_piles", [])

	for p in piles:
		if int(p[0]) == pid:
			return

	piles.append([pid, by, town._now(), snappedf(at.x, 0.01), snappedf(at.y, 0.01), snappedf(at.z, 0.01), number])
	t["hire_piles"] = piles


func _release_piles(t: Dictionary) -> void:
	var piles: Array = t.get("hire_piles", [])
	var keep_s: float = float(_hc().get("pile_days", 3)) * town.DAY_S

	for p in piles.duplicate():
		if town._now() - float(p[2]) >= keep_s:
			if p.size() >= 7:
				town.items.crew_pile_release(int(p[0]), Vector3(float(p[3]), float(p[4]), float(p[5])), int(p[6]), str(p[1]))

			piles.erase(p)
			town._dirty = true


func _seg_of(rec: Dictionary) -> Dictionary:
	var id: String = str(rec["id"])
	var strip: Array = rec["hired"]["strip"]

	if not _segs.has(id):
		_segs[id] = {"a": town._v3(Vector2(float(strip[0]), float(strip[1]))), "b": town._v3(Vector2(float(strip[2]), float(strip[3]))), "grown": true}   # grown: no planted tree is listed (a player's or the town's)

	return _segs[id]


# The contract ends: the logs not cut are paid back from the town funds (at most what was paid), to the hirer now, or when next on line.
func end(rec: Dictionary, say: String) -> void:
	var hire: Dictionary = rec.get("hired", {})

	if hire.is_empty():
		return

	if say != "":
		_say(rec, say)

	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	var garden: bool = str(hire.get("kind", "")) == "garden"

	if garden:
		_garden_leave(rec)

	var begun: int = floori((town._now() - float(hire.get("since", town._now()))) / town.DAY_S) + 1   # a garden: the whole days not begun are paid back, on every end (review #3056)
	if str(hire.get("kind", "")) == "haul" and not (hire.get("load", []) as Array).is_empty():
		var npc: Dictionary = town.npcs.npcs.get(str(rec["id"]), {}) if town.npcs != null else {}
		var put: Vector3 = Vector3(float(hire["spot"][0]), float(hire["spot"][1]), float(hire["spot"][2])) if hire.has("spot") else Vector3(npc.get("pos", Vector3.INF))

		if put != Vector3.INF:
			_haul_lay(rec, put)   # the load he carries is laid down, kept for her (no logs lost)

	var gather: bool = str(hire.get("kind", "")) in ["gather", "haul", "mine"]   # an order of his time (slices 4 to 6)
	var used: int = ceili(minf(float(hire.get("work_h", 0.0)), float(hire.get("hours", 0))) * _hour_copper())   # a gather order: the hours he worked
	var back: int = clampi(maxi(int(hire.get("days", 0)) - begun, 0) * int(_hc().get("garden_day_copper", 20)) if garden else (int(hire.get("paid", 0)) - used if gather else int(hire.get("paid", 0)) - mini(int(hire.get("cut", 0)), int(hire.get("ordered", 0))) * int(_hc().get("log_copper", 3))), 0, int(hire.get("paid", 0)))

	if back > 0 and not t.is_empty():
		var owed: int = back
		back = mini(back, maxi(int(t.get("funds_copper", 0)), 0))

		if back < owed:
			_say(rec, "The town has only %d copper of the %d it owes you for the %s." % [back, owed, "days not begun" if garden else ("hours not worked" if gather else "logs not cut")])   # review #3051 nit 3: a short refund is said
			town._log(t, "paid back only %d of %d copper to a hirer (funds short)" % [back, owed])

		t["funds_copper"] = int(t.get("funds_copper", 0)) - back
		town._book(t, "sale", "hire refund", 1, "a player", -back)   # Tom's ledger: money paid back for work not done (#3070)
		var credit: Dictionary = t.get("hire_credit", {})
		credit[str(hire["key"])] = int(credit.get(str(hire["key"]), 0)) + back
		t["hire_credit"] = credit
		_pay_credit(t)

	rec.erase("hired")
	_segs.erase(str(rec["id"]))
	town._dirty = true


# The refunds owed to players who are on line now.
func _pay_credit(t: Dictionary) -> void:
	var credit: Dictionary = t.get("hire_credit", {})

	for key in credit.keys():
		var peer: int = _peer_of(str(key))

		if peer >= 0:
			town.items.add_coins(peer, int(credit[key]), "hire")
			town.items._say(peer, "%d copper back from %s for the work not done." % [int(credit[key]), str(t.get("name", "the town"))])
			credit.erase(key)
			town._dirty = true


func _say(rec: Dictionary, text: String) -> void:
	var peer: int = _peer_of(str(rec.get("hired", {}).get("key", "")))

	if peer >= 0:
		town.items._say(peer, "%s: %s" % [str(rec.get("name", "")), text])


# The peer of the player `key` online now, with a known place; -1 when none.
func _peer_of(key: String) -> int:
	if town.items == null:
		return -1

	for peer in town.items._peer_key:
		if str(town.items._peer_key[peer]) == key and (town.items._peer_pos as Dictionary).has(peer):
			return int(peer)

	return -1
