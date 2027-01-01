extends RefCounted

# Logs carried by hand to the yard's log piles (NPC same rules, Dave 23 Dec 2026; NPC_RATES.md R3). The road-log haul (ServerTown._haul_step)
# and the centre piles' move (town_centre_logs.gd carry_step) laid up to 4 logs (72 kg) a step on the yard's pile with no walk: up to 120
# logs a game hour, far more than a player. Now each hand at the logs takes a player's free load by weight (store_master.by_kg.hand_kg
# 42 kg: 2 logs of 18 kg) and the crew walks them to the yard's pile of that kind (work_spot: job.go.at); there each hand who came lays
# his own (town_haul_kg.gd take_n: the crew waits up to by_kg.wait_h for the rest). The log sleigh runs (town_sleigh_run.gd) are unchanged.
# job["carry"]: [[number, count], ...] in their hands; job["go"]: {"at", "n", "per", "hands", "s"}.

const Haul := preload("res://src/stream/town_haul_kg.gd")

const BUSY: Array = [[-1, 0]]   # carrying or waiting: nothing to lay, and the stop is not done


# Logs one hand carries: a player's free load by the log's weight, at least 1.
static func per_hand(town) -> int:
	var kg: float = float(town.items.crew_item_kg("log")) if town.items != null and town.items.has_method("crew_item_kg") else 18.0
	return maxi(floori(float(town.cfg.get("store_master", {}).get("by_kg", {}).get("hand_kg", 42.0)) / maxf(kg, 0.1)), 1)


# The spot of the yard's pile for log kind `number` (ServerTown._yard_logs lays it there).
static func drop_at(town, t: Dictionary, number: int) -> Vector3:
	var y: Dictionary = t["yard"]
	var order: Array = y.get("pile_order", [])
	var k: int = order.find(str(number))
	return town._pile_spot(y, k if k >= 0 else order.size())


# One step. take(n) -> [[number, count], ...] picks up to n logs where the crew stands. Returns the rows to lay on the yard now, BUSY while
# they carry or wait, or [] when take found none (the stop is done).
static func step(town, t: Dictionary, job: Dictionary, take: Callable) -> Array:
	if job.has("carry"):
		var n: int = Haul.take_n(town, job, job.get("go", {})) if job.has("go") else 1 << 30

		if n < 0:
			return BUSY   # the rest of the crew is still on the way

		var rows: Array = job["carry"]
		var out: Array = []

		while n > 0 and not rows.is_empty():
			var got: int = mini(int(rows[0][1]), n)
			out.append([int(rows[0][0]), got])
			n -= got
			rows[0][1] = int(rows[0][1]) - got

			if int(rows[0][1]) <= 0:
				rows.pop_front()

		if rows.is_empty():
			job.erase("carry")
			job.erase("go")   # back to the logs
		else:
			job["go"]["hands"] = 0   # the ones who came laid theirs; the next step lays the rest for whoever is there (a straggler's load may land a little early)

		return out if not out.is_empty() else BUSY

	var hands: int = maxi(Haul._here(town, job), 1)
	var per: int = per_hand(town)
	var taken: Array = take.call(per * hands)

	if taken.is_empty():
		return []

	var count: int = 0

	for row in taken:
		count += int(row[1])

	var at: Vector3 = drop_at(town, t, int(taken[0][0]))
	job["carry"] = taken.map(func(r): return [int(r[0]), int(r[1])])   # [number, count] only: crew_take_logs adds a girth (NAN for a plain log), and the job is saved
	job["go"] = {"at": [at.x, at.y, at.z], "n": count, "per": per, "hands": hands, "s": town._now()}
	town._dirty = true
	return BUSY
