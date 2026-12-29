extends RefCounted
# Ore first for the town's miners (coordinator 28 Dec 2026: the hall's nails need 205 copper ore by day 7 from the town's own miners;
# HALL_COPPER.md in the project files). Lane A 7873c876: the river bank crews mined stone, flint and iron chunks, never copper. Two causes here:
# - a miner took the nearest rock of any kind (ServerItems._crew_rock), and the plain stone rocks by a river far outnumber its ore rocks;
# - a share of the ore by a river lies as loose pieces picked up by hand (boulders.json ore_rocks hand_share; near the sea most of them),
#   and no town worker picked those up.
# With mining.ore_first (a list of ores) a miner with no rock chosen first picks up the nearest loose piece of those ores within
# mining.reach_m of his piece (crew_gather_find, as a player picks it up), then takes the nearest rock of those ores, then any rock. The same
# rules as a player: he walks to each piece and rock. Static, no state of its own: job.loose holds the piece he walks to.


const WET_M := 0.7   # as ServerItems.CREW_ROCK_WET_M: no piece under more water than this


# The piece's segment for crew_mine_find, with the ores to take first (job.ore_first, else mining.ore_first). The segment is
# ServerTown._seg's own cached dict, so the key stays with it.
static func seg(town, job: Dictionary) -> Dictionary:
	var s: Dictionary = town._seg(job)
	var ores: Array = job.get("ore_first", town.cfg.get("mining", {}).get("ore_first", []))

	if not ores.is_empty():
		s["ore_first"] = ores

	return s


# One step for a loose ore piece. True when the step was used: he took the piece he walked to (into the pack; a full pack goes to the
# yard), or he chose a piece and walks to it (job.at). False when there is none to pick up (the caller looks for a rock).
static func loose_step(town, t: Dictionary, job: Dictionary, reach: float) -> bool:
	var ores: Array = seg(town, job).get("ore_first", [])

	if ores.is_empty() or not town.items.has_method("crew_gather_find"):
		return false

	if job.has("loose"):
		var piece: Dictionary = job["loose"]
		job.erase("loose")
		var n: int = town.items.crew_gather_take({"id": int(piece["id"])}, 99)

		if n > 0:
			var at: Vector3 = Vector3(float(piece["pos"][0]), float(piece["pos"][1]), float(piece["pos"][2]))
			town._mine_goods(job, {"pos": at, "goods": [[town.items.table.number_of(str(piece["item"])), n]]})
			job["empty"] = 0
			town._dirty = true

			if town._pack_total(job) >= town._pack_size(job):
				town._pack_off(t, job)

		return true   # taken, or gone before he came: the next step looks again

	var s: Dictionary = town._seg(job)
	var mid: Vector3 = (s["a"] as Vector3).lerp(s["b"], 0.5)
	var r: float = reach + (s["a"] as Vector3).distance_to(s["b"]) * 0.5

	var skip: Array = job.get("loose_skip", [])   # pieces under more water than a miner stands in (review #3143)
	var deep: Callable = town.items.water_depth_at if "water_depth_at" in town.items else Callable()

	for ore in ores:
		var item: String = "%s_ore" % str(ore)
		var found: Dictionary = town.items.crew_gather_find(mid, r, item, skip)

		if found.has("pos") and found.has("id") and deep.is_valid() and float(deep.call(found["pos"])) > WET_M:
			skip.append(int(found["id"]))
			job["loose_skip"] = skip
			return true   # passed over; the next step looks again

		if found.has("pos") and found.has("id"):
			job["loose"] = {"id": int(found["id"]), "item": item, "pos": [found["pos"].x, found["pos"].y, found["pos"].z]}
			job["at"] = [found["pos"].x, found["pos"].z]
			return true

	return false
