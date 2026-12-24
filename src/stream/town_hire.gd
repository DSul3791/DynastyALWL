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

	if str(rec.get("role", "")) != "worker":
		return "I have my own work here."

	var key: String = str(town.items.key_of(peer))
	var mine: bool = hired(rec) and str(rec["hired"].get("key", "")) == key
	var price: int = int(_hc().get("log_copper", 3))

	if what == "ask":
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
		return _cut_here(peer, key, rec)

	if what == "home":
		end(rec, "")
		return "Then I go back to the town's work. The logs I did not cut are paid back."

	return "..."


func _pay(peer: int, key: String, rec: Dictionary, logs: int, price: int) -> String:
	var id: String = str(rec["id"])
	var t: Dictionary = town.town_of(str(rec.get("town", "")))

	if t.is_empty() or not _orders().has(logs):
		return "I can't."

	if hired(rec) and str(rec["hired"].get("key", "")) != key:
		return "I already work for someone else."

	var mine: bool = hired(rec)

	if not mine:
		for other in town.staff.values():
			if hired(other) and str(other["hired"].get("key", "")) == key:
				return "You already have a worker: %s." % str(other.get("name", ""))

		if hired_count(t, "worker") + 1 > floori(float(town._role_count(t, "worker")) * float(_hc().get("most_share", 0.5))):
			return "All the free hands are out. Try tomorrow."

		if not town.paid_today(id):
			return "Tom did not pay me today. I can't work for you."

		if str(t.get("founded_by", "")) == key:
			return "You founded this town; its workers already work for it. Hire a hand from another town."   # no hire paid into funds the hirer runs (G14 plan review 2)

	var cost: int = logs * price

	if not town.items.take_coins(peer, cost):
		return "That is %d copper for %d logs." % [cost, logs]

	t["funds_copper"] = int(t.get("funds_copper", 0)) + cost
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

	if str(hire.get("mode", "")) == "cut" and hire.has("strip"):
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

		if town._now() - float(hire.get("since", town._now())) > float(_hc().get("days", 3)) * town.DAY_S:
			end(rec, "My time for you is up. I go back to the town's work. The logs I did not cut are paid back.")
			continue

		if str(hire.get("mode", "")) != "cut" and _peer_of(str(hire.get("key", ""))) < 0:   # following a hirer who went off line
			hire["away_s"] = float(hire.get("away_s", town._now()))

			if town._now() - float(hire["away_s"]) > float(_hc().get("away_h", 2.0)) * 3600.0:
				end(rec, "")
				continue

		var t: Dictionary = town.town_of(str(rec.get("town", "")))

		if str(hire.get("mode", "")) != "cut" or not hire.has("strip") or t.is_empty() or not town.on_shift(town._now(), t) or not town.has_tool(rec, "log"):
			continue

		if town.npcs == null or not (town.npcs.npcs as Dictionary).has(str(id)):
			continue

		var npc: Dictionary = town.npcs.npcs[str(id)]

		if float(npc.get("out_s", 0.0)) > 0.0 or Vector2(npc["pos"].x, npc["pos"].z).distance_to(_spot(hire)) > float(_hc().get("work_near_m", 3.0)):
			continue   # in person: no work while he walks or lies knocked out

		hire["acc"] = minf(float(hire.get("acc", 0.0)) + dt_h * town._speed(rec, "log") * float(town.cfg.get("log_steps_per_hour", 6.0)), 2.0)

		if float(hire["acc"]) < 1.0:
			continue

		hire["acc"] = float(hire["acc"]) - 1.0
		town._dirty = true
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
	var back: int = clampi(int(hire.get("paid", 0)) - mini(int(hire.get("cut", 0)), int(hire.get("ordered", 0))) * int(_hc().get("log_copper", 3)), 0, int(hire.get("paid", 0)))

	if back > 0 and not t.is_empty():
		var owed: int = back
		back = mini(back, maxi(int(t.get("funds_copper", 0)), 0))

		if back < owed:
			_say(rec, "The town has only %d copper of the %d it owes you for the logs not cut." % [back, owed])   # review #3051 nit 3: a short refund is said
			town._log(t, "paid back only %d of %d copper to a hirer (funds short)" % [back, owed])

		t["funds_copper"] = int(t.get("funds_copper", 0)) - back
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
			town.items._say(peer, "%d copper back from %s for the logs not cut." % [int(credit[key]), str(t.get("name", "the town"))])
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
