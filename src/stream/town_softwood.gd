extends RefCounted

# The softwood crew (coordinator pick 28 Dec 2026 under Dave's goal "let the town grow, and build the buildings it needs by itself"; plan
# SOFTWOOD_ORDER_PLAN.md in the project files, town/). Lumber comes only from softwood logs (recipes.json lumber_by_hand: log_spruce, the
# group of scots pine, spruce and the plain log; a player's rule), and the town's road logging fells every tree on its lines, about 18% softwood
# (Lane A 7873c876: the hall needs 1,181 softwood logs, the town had about 50 by day 7, and the sawyer stood idle from day 5).
# Each morning (ServerTown._routines), while the lumber the builds keep (StoreMaster.build_keep) is more than the yard's lumber and 6 a
# softwood log on the yard's log piles, Pax keeps softwood.open softwood log orders open: one a spoke from the yard out along a heading,
# softwood.spoke_m long (ring 1; ring 2 and 3 go on past it). The order is a normal log order (town_logger.gd, the worker's own axe) that
# fells only softwood (log_ok), skips the roads hold ("early", as the early mining crew) and gets the town sleigh's haul order (_add_carts, or plan_carting once).
# Static, no state of its own: t.softwood {"heads", "next", "n", "none", "look_h"} records the plan. Numbers are thread picks (town.json softwood).

const SPECIES_PATH := "res://data/items/wood_species.json"
const StoreMaster := preload("res://src/stream/town_store_master.gd")
const BuildOrder := preload("res://src/stream/build_order.gd")

static var _soft: Dictionary = {}   # flora species name -> true for a softwood species (wood_species.json class)


static func _cfg(town) -> Dictionary:
	return town.cfg.get("softwood", {})


# True when a tree of flora species `name` may be felled by order `job`: any tree for a road log order, softwood only for a softwood spoke.
static func log_ok(job: Dictionary, name: String) -> bool:
	return not bool(job.get("softwood", false)) or is_softwood(name)


static func is_softwood(name: String) -> bool:
	if _soft.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SPECIES_PATH)) if FileAccess.file_exists(SPECIES_PATH) else null
		var species: Dictionary = parsed.get("species", {}) if parsed is Dictionary else {}

		for k in species:
			if species[k] is Dictionary and str(species[k].get("class", "")) == "softwood":
				_soft[str(k)] = true

		_soft[""] = false   # loaded once, even with no softwood listed

	return bool(_soft.get(name, false))


# The softwood logs on the yard's log piles.
static func yard_softwood(town, t: Dictionary) -> int:
	var y: Dictionary = t.get("yard", {})
	var n: int = 0

	if town.items == null or not ("table" in town.items) or town.items.table == null:
		return 0

	for kind in y.get("pile_order", []):
		if town.items.table.is_softwood_log(int(kind)):
			n += maxi(int(town.items.crew_pile_count(int(y.get("piles", {}).get(kind, -1)), str(t["id"]))), 0)

	return n


# The lumber the builds still lack: build_keep's lumber, less the yard's lumber and 6 a softwood log in the yard (works.sawmill.lumber_a_log).
static func short(town, t: Dictionary) -> int:
	var per: int = int(town.cfg.get("works", {}).get("sawmill", {}).get("lumber_a_log", 6))
	var keep: int = StoreMaster.build_keep(town, t, "lumber")
	return keep - town._yard_count(t, "lumber") - per * yard_softwood(town, t)


# The morning look (ServerTown._routines). How many spokes it opened.
# Each game hour from the plan tick (ServerTown, after the harvest's orders): morning() once an hour, so a spoke opens the hour River Rd is
# done or the lumber falls short, not the next morning (Lane A 37bcd57a). True when it looked.
static func hourly(town, t: Dictionary) -> bool:
	var hour: int = floori(town._now() / 3600.0)
	var sw: Dictionary = t.get("softwood", {})

	if int(sw.get("look_h", -1)) == hour:
		return false

	sw["look_h"] = hour
	t["softwood"] = sw
	var day: int = town._day(town._now())

	if int(sw.get("day", -1)) != day:   # once a day: the felling rate (coordinator 28 Dec 2026: Lane A logs softwood logs felled a day)
		if int(sw.get("day", -1)) >= 0:
			town._log(t, "softwood day %d: %d softwood logs felled (%d in all); %d logs hauled to the yard, %d lumber sawn, %d at the mill, in all" % [int(sw["day"]),
					int(t.get("soft_logs", 0)) - int(sw.get("day_logs", 0)), int(t.get("soft_logs", 0)), int(t.get("logs_hauled", 0)), int(t.get("lumber_sawn", 0)), int(t.get("mill_sawn", 0))])

		sw["day"] = day
		sw["day_logs"] = int(t.get("soft_logs", 0))
	morning(town, t)
	return true


static func morning(town, t: Dictionary) -> int:
	var sc: Dictionary = _cfg(town)

	if not bool(sc.get("on", false)) or not (t.get("yard", {}) as Dictionary).has("half_l") or not BuildOrder.river_done(town, t):
		return 0   # the yard laid out, not yet levelled (Lane A 37bcd57a: the yard levelled d3 10.01, the first spoke d4 05.89, the sawyers idle from d2 13.33)

	var open: int = 0

	for job in t.get("jobs", []):
		if bool(job.get("softwood", false)) and str(job.get("state", "")) != "done":
			open += 1

	if open >= int(sc.get("open", 2)):
		return 0

	var lack: int = short(town, t)

	if lack <= 0:
		return 0

	var made: int = 0

	while open + made < int(sc.get("open", 2)):
		if not _spoke(town, t, lack):
			break

		made += 1

	return made


# The headings, once a town: the first from the town's flag to the yard (away from the town), then round it on both sides by turns.
static func heads(town, t: Dictionary) -> Array:
	var sw: Dictionary = t.get("softwood", {})

	if sw.has("heads"):
		return sw["heads"]

	var y: Dictionary = t["yard"]
	var away: Vector2 = Vector2(float(y["x"]) - float(t.get("x", 0.0)), float(y["z"]) - float(t.get("z", 0.0)))
	var first: float = away.angle() if away.length() > 1.0 else 0.0
	var n: int = maxi(int(_cfg(town).get("spokes", 8)), 1)
	var out: Array = [snappedf(first, 0.001)]

	for k in range(1, n):
		var side: float = 1.0 if k % 2 == 1 else -1.0
		var a: float = first + side * TAU / float(n) * float(ceili(k / 2.0))
		out.append(snappedf(wrapf(a, -PI, PI), 0.001))

	sw["heads"] = out
	t["softwood"] = sw
	return out


# One spoke log order (and its sleigh haul). False when every heading of every ring is used.
static func _spoke(town, t: Dictionary, lack: int) -> bool:
	var sc: Dictionary = _cfg(town)
	var hs: Array = heads(town, t)
	var sw: Dictionary = t["softwood"]

	if float(sw.get("spoke_m", 150.0)) != float(sc.get("spoke_m", 150.0)):   # a save from another spoke length (none saved: the old 150 m) (review 0e4cbcf0: 150 m -> 50 m): the rings start again
		sw["next"] = 0
		sw.erase("none")

	sw["spoke_m"] = float(sc.get("spoke_m", 150.0))
	var k: int = int(sw.get("next", 0))

	if k >= hs.size() * int(sc.get("rings", 3)):
		if not bool(sw.get("none", false)):
			sw["none"] = true
			town._log(t, "Pax: no softwood spoke left within %d m of the yard" % int(float(sc.get("spoke_m", 150.0)) * float(sc.get("rings", 3))))
			town._dirty = true

		return false

	var ring: int = floori(float(k) / float(hs.size()))
	var head: float = float(hs[k % hs.size()])
	var len_m: float = float(sc.get("spoke_m", 150.0))
	var y: Dictionary = t["yard"]
	var from: Vector2 = Vector2(float(y["x"]), float(y["z"]))
	var dir: Vector2 = Vector2.from_angle(head)
	var a: Vector2 = from + dir * len_m * float(ring)
	var b: Vector2 = from + dir * len_m * float(ring + 1)
	var n: int = int(sw.get("n", 0)) + 1
	var job: Dictionary = {"id": "%s_soft_log%d" % [t["id"], n], "kind": "log", "name": "softwood logging %d" % n,
		"a": [snappedf(a.x, 0.1), snappedf(a.y, 0.1)], "b": [snappedf(b.x, 0.1), snappedf(b.y, 0.1)], "n": 2, "prio": int(sc.get("prio", 45)),
		"after": [], "felled": 0, "empty": 0, "piles": {}, "pile_order": [], "softwood": true, "early": true}
	t["jobs"].append(job)
	town._order_ready(job)

	if t.has("carting"):
		town._add_carts(t, [job])   # else plan_carting (ServerTown, the next tick) gives every log order its haul, this one too

	sw["next"] = k + 1
	sw["n"] = n
	town._log(t, "Pax: a softwood crew for the builds' lumber: spoke %d toward %s (short %d lumber); pine, spruce and fir only" % [n, _way(head), lack])
	town._dirty = true
	return true


static func _way(head: float) -> String:
	var names: Array = ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]   # +x east, +z south
	return str(names[posmod(roundi(head / (TAU / 8.0)), 8)])
