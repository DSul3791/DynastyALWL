extends RefCounted

# Chicken coops (Dave 2 Dec 2026: "you can put them in your chicken coop and as long as you keep seeds of any type in your chicken coop to
# feed them, they will stay within 10 m of your chicken coop. Something simple like that and overtime each chicken will produce eggs and we
# can a chicken coop for each building tier") and cages (Dave 4 Dec 2026: "there should be some sort of a cage to put them in until they are
# tamed ... a large rabbit cage you can put a few rabbits in. you need to keep berries and or vegetables or leaves in the cages/pens inventory
# to feed them. the bird cage will be similar ... it will show up as a bird in the cage. there can be different sizes and qulities of bird
# cages. they can also go in chicken coops"). data/animals/coops.json. A pen is a structures.json row with "coop" (its hens) or "cage" (room,
# takes, feed): a store like a chest whose animals are the live items in it (up to its room; the rest wait in it, doing nothing).
# Its game hours since struct.rolled_s are worked out when someone opens it or a player is near (no server work while nobody is there, like
# the fish trap; saved with it, so a restart or a night slept through is caught up): each animal eats its eat_kg_day of the pen's food a game
# day, taken by weight; a coop's birds lay eggs into it (a coop for each building tier holds 5 to 35 birds and is bigger by the bird count:
# Dave 4 Dec 2026, R-ANIMAL-COOP-TIERS). Each game hour they ate is a trust hour for each kind with untamed ones in the pen;
# at the kind's taming.json days of fed hours they are tame (pen_tame), and a new wild one added restarts the count for the untamed ones only. A pen with
# no food stops laying and taming; after starve_h hungry hours one animal starves every die_every_h, its carcass left in the store. While a player is within wake_m,
# a coop's hens and every tame animal walk about it within keep_m (ServerAnimals' tether, the same as Hob's horses), and a cage's untamed
# ones are shown in it, held in place (penned); far off they are taken away and made again on the next visit.

const CarryRules := preload("res://src/shared/carry_rules.gd")


var host = null                   # ServerItems
var animals = null                # ServerAnimals (terrain_server sets it; none in the items tests, which need no birds)
var ground_ready: Callable        # (x, z) -> bool: the ground there is loaded (never read a tile on the main thread here)
var cfg: Dictionary = {}
var tame_days: Dictionary = {}    # species -> fed game days to tame (data/animals/taming.json kinds)
var gathered: Dictionary = {}     # every plant yield's key (data/items/gathered.json): the coops' "any plant material" food (R-ANIMAL-COOP-TIERS)
var coops: Dictionary = {}        # world id -> true: every pen built (note, from server_items _grid_add)
var birds: Dictionary = {}        # world id -> Array of the animal ids shown at it (walking about it, or penned in it)
var _wait: float = 0.0


func _init() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/coops.json"))
	cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	var tame: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/taming.json"))

	if typeof(tame) == TYPE_DICTIONARY:
		for sp in tame.get("kinds", {}):
			tame_days[sp] = int(tame["kinds"][sp].get("days", 1))

	var yields: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/gathered.json"))

	if typeof(yields) == TYPE_DICTIONARY:
		for key in yields.get("items", {}):
			gathered[str(key)] = true


# A coop or a cage.
func is_coop(kind: String) -> bool:
	if host == null:
		return false

	var row: Dictionary = host._structures.get(kind, {})
	return row.has("coop") or row.has("cage")


# The coop tier a coop of `kind` is built up to with the hammer (coops.json tiers, lowest first); "" at the top or for anything else.
func next_tier(kind: String) -> String:
	var tiers: Array = cfg.get("tiers", [])
	var at: int = tiers.find(kind)
	return str(tiers[at + 1]) if at >= 0 and at + 1 < tiers.size() else ""


func note(id: int) -> void:
	coops[id] = true


# What a pen of structure `kind` is: {room, takes (live item keys), feed (group), coop (true for a chicken coop)}.
func pen(kind: String) -> Dictionary:
	var row: Dictionary = host._structures.get(kind, {})

	if row.has("coop"):
		return {"room": int(row["coop"].get("hens", 0)), "takes": cfg.get("live", {}).get("birds", [str(cfg.get("hen_item", "live_chicken"))]), "feed": str(cfg.get("coop_feed", "seed")), "coop": true, "scale": float(row["coop"].get("scale", 1.0))}

	var cage: Dictionary = row.get("cage", {})
	return {"room": int(cage.get("room", 0)), "takes": cfg.get("live", {}).get(str(cage.get("takes", "")), []), "feed": str(cage.get("feed", "seed")), "coop": false, "scale": 1.0}


# The animals a pen holds: {live item key: count}, in its takes order, up to its room in all.
func held(id: int) -> Dictionary:
	var it: Dictionary = host._items.get(id, {})
	var box = _box(it)
	var out: Dictionary = {}

	if box == null:
		return out

	var p: Dictionary = pen(str(it["struct"]["kind"]))
	var left: int = int(p["room"])

	for key in p["takes"]:
		var n: int = mini(box.count_of(host.table.number_of(str(key))), left)

		if n > 0:
			out[str(key)] = n
			left -= n

	return out


# How many hens a coop keeps: its Live chickens, up to its room.
func hens(id: int) -> int:
	return int(held(id).get(str(cfg.get("hen_item", "live_chicken")), 0))


func _all(h: Dictionary) -> int:
	var n: int = 0

	for k in h:
		n += int(h[k])

	return n


func _species_of(key: String) -> String:
	return str(host.table.entry(key).get("live_of", ""))


func _box(it: Dictionary):
	if it.is_empty() or not it.has("struct") or not is_coop(str(it["struct"].get("kind", ""))):
		return null

	return host._chests.get(int(it["struct"].get("uid", -1)))


# Whether item `key` is in food group `group` (coops.json feeds: its ids, an id starting or ending as listed, or with "gathered" any plant
# yield but its not_ids and not_suffix ones).
func is_food(group: String, key: String) -> bool:
	var g: Dictionary = cfg.get("feeds", {}).get(group, {})

	if (g.get("ids", []) as Array).has(key):
		return true

	for s in g.get("not_suffix", []):
		if key.ends_with(str(s)):
			return false

	if (g.get("not_ids", []) as Array).has(key):
		return false

	if bool(g.get("gathered", false)) and gathered.has(key):
		return true

	for s in g.get("prefix", []):
		if key.begins_with(str(s)):
			return true

	for s in g.get("suffix", []):
		if key.ends_with(str(s)):
			return true

	return false


# Whether an item key is coop food (Dave 4 Dec 2026: "worms, any seeds, grasses, plant fibers, plant materials of any kind, fruits, vegetables").
func is_feed(key: String) -> bool:
	return is_food(str(cfg.get("coop_feed", "seed")), key)


# shortcut: an animal put in through the store window is seen at the next catch_up (the next second while a player is near); if nobody is near
# by then, the hours between are credited to it too.
# How many of each kind are tame, and the fed hours the untamed ones have: kept on the struct (pen_tame, pen_trust {key: hours}, pen_seen
# {key: count last seen}). A new one of a kind restarts that kind's steps; ones taken out leave the untamed first.
func _sync(st: Dictionary, h: Dictionary) -> void:
	var tame: Dictionary = st.get("pen_tame", {})
	var trust: Dictionary = st.get("pen_trust", {})
	var seen: Dictionary = st.get("pen_seen", {})

	for k in seen.keys() + h.keys():
		var n: int = int(h.get(k, 0))

		if n > int(seen.get(k, 0)):
			trust[k] = 0   # a new wild one: the untamed ones start again; the tame ones stay tame

			if not bool(pen(str(st["kind"]))["coop"]):
				_goal(st, "caged", _species_of(str(k)))   # the goal "Keep a caught animal in a cage"

		if int(tame.get(k, 0)) > n:
			tame[k] = n

		if n <= 0:
			tame.erase(k)
			trust.erase(k)
			seen.erase(k)
		else:
			seen[k] = n

	st["pen_tame"] = tame
	st["pen_trust"] = trust
	st["pen_seen"] = seen


# After a coop is built up a tier (ServerItems._upgrade_coop): birds that waited in its store and now have room are noted as seen, so the
# untamed ones' taming hours do not start again (R-ANIMAL-COOP-FORGIVING).
func settle(id: int) -> void:
	var st: Dictionary = host._items[id]["struct"]
	var h: Dictionary = held(id)
	var seen: Dictionary = st.get("pen_seen", {})

	for k in h:
		seen[k] = int(h[k])

	st["pen_seen"] = seen
	_sync(st, h)


# A goal event for the pen's owner, its done line naming the animal.
func _goal(st: Dictionary, event: String, sp: String) -> void:
	var peer: int = host._traps._owner_peer(st) if host._traps != null else -1

	if peer >= 0:
		host._goal_what[peer] = sp.replace("_", " ")
		host._goal_event(peer, event, sp)


# One fed game hour: a trust hour for every kind with untamed ones; at its taming days (in fed hours) they are tame.
func _fed_hour(st: Dictionary, h: Dictionary) -> void:
	var coop: bool = bool(pen(str(st["kind"]))["coop"])

	for k in h:
		var tame: int = int(st["pen_tame"].get(k, 0))

		if int(h[k]) <= tame or (coop and str(k) == str(cfg.get("hen_item", "live_chicken"))):
			continue   # a coop's hens are kept tame already

		st["pen_trust"][k] = int(st["pen_trust"].get(k, 0)) + 1

		if int(st["pen_trust"][k]) >= 24 * int(tame_days.get(_species_of(str(k)), 1)):
			st["pen_tame"][k] = int(h[k])
			st["pen_trust"][k] = 0

			_goal(st, "pen_tamed", _species_of(str(k)))   # the goal "Tame a caged animal"


# The game hours of pen `id` since it was last worked out, at most catch_up_h of them: food eaten, eggs laid, trust grown, or animals
# starved after starve_h hours with no food. True when its store changed (the caller sends it to whoever has it open).
func catch_up(id: int) -> bool:
	var it: Dictionary = host._items.get(id, {})
	var box = _box(it)

	if box == null:
		return false

	var st: Dictionary = it["struct"]
	var p: Dictionary = pen(str(st["kind"]))
	var now_s: float = host._now_game_s()
	_sync(st, held(id))

	if not st.has("rolled_s"):
		st["rolled_s"] = now_s   # a new pen (or one saved before its hours were kept): its hours start now
		host._dirty = true
		return false

	var whole_h: int = floori((now_s - float(st["rolled_s"])) / 3600.0)

	if whole_h <= 0:
		return false

	st["rolled_s"] = float(st["rolled_s"]) + float(whole_h) * 3600.0
	host._dirty = true
	box.usable = host._store_usable(str(st["kind"]), box)
	var changed: bool = false
	var laid: int = 0
	var skip: int = maxi(whole_h - int(cfg.get("catch_up_h", 240)), 0)

	for hour in range(skip, whole_h):
		var h: Dictionary = held(id)

		if h.is_empty():
			st.erase("hungry_h")
			st.erase("owed_kg")
			break

		var kg: float = 0.0

		for k in h:
			kg += float(h[k]) * float(cfg.get("eat_kg_day", {}).get(_species_of(str(k)), cfg.get("feed_kg_day", 0.12))) / 24.0

		if not _eat(st, box, kg, str(p["feed"])):
			# Dave 4 Dec 2026: "there must also be some food in there or the birds stop laying eggs for a few days then they start dying": no
			# laying and no taming while hungry; from starve_h hungry hours on, one animal dies each die_every_h, its carcass left in the pen.
			st["hungry_h"] = int(st.get("hungry_h", 0)) + 1
			var starve: int = int(cfg.get("starve_h", 72))

			if int(st["hungry_h"]) == 1:
				_tell(st, "The %s has no food left. Its animals stop %s until you put food in it; after %d game days without food they start to die." % [_pen_name(st), "laying" if bool(p["coop"]) else "taming", int(starve / 24.0)])

			if int(st["hungry_h"]) >= starve and (int(st["hungry_h"]) - starve) % maxi(int(cfg.get("die_every_h", 24)), 1) == 0:
				_starve_one(id, box)
				changed = true

			continue

		st.erase("hungry_h")
		changed = true
		_fed_hour(st, h)

		if bool(p["coop"]):
			laid += _lay(box, h)

	if changed and not held(id).is_empty() and not st.has("hungry_h"):
		_low_food_check(st, box, held(id), str(p["feed"]))

	if laid > 0 and host._traps != null and host._traps._owner_peer(st) >= 0:
		host._goal_event(host._traps._owner_peer(st), "coop_egg")   # the goal "Keep hens for eggs" (Dave: every new thing gets a goal)

	return changed


# One game hour's food, `kg`, from the store's items of food group `group` by weight (a wheat grain bag covers more than a few rowan seeds):
# what is owed is carried to the next hour, so small items are taken a whole one at a time. False when the store holds none at all.
func _eat(st: Dictionary, box, kg: float, group: String = "seed") -> bool:
	var owed: float = float(st.get("owed_kg", 0.0)) + kg

	for i in box.slot_count:
		if owed <= 0.0:
			break

		var number: int = int(box.numbers[i])

		if number == 0:
			continue

		var key: String = str(host.table.id_of(number))

		if not is_food(group, key):
			continue

		var each: float = maxf(CarryRules.weight_of(key, host._carry_cfg), 0.000001)
		var take: int = mini(int(box.counts[i]), ceili(owed / each))
		box.take_from_slot(i, take)
		owed -= float(take) * each

	if owed > 0.0 and owed >= kg:
		st["owed_kg"] = minf(owed, kg)   # nothing to eat this hour: hungry (owes no more than the hour)
		return false

	st["owed_kg"] = owed   # below 0: the last item taken covers part of the next hour
	return true


# One game hour's laying in a fed coop: each bird of a laying kind (coops.json lay: its egg and eggs a game day) may lay one into the store.
func _lay(box, h: Dictionary) -> int:
	var laid: int = 0

	for k in h:
		var row: Array = cfg.get("lay", {}).get(str(k), [])
		var egg: int = host.table.number_of(str(row[0])) if row.size() == 2 else 0

		if egg <= 0:
			continue

		for _n in int(h[k]):
			if host._fate_rng.randf() < float(row[1]) / 24.0 and box.add(egg, 1) == 0:   # luck-exempt: nobody stands at a coop while its birds lay; a full store takes no more
				laid += 1

	return laid


# One animal of a pen left without food starves (R-ANIMAL-COOP-TIERS): one of the kind with the most in the pen (the tame count follows, _sync); its
# live item leaves the store and its carcass (items.json kill_to) lies in it in its place. The owner is told.
func _starve_one(id: int, box) -> void:
	var st: Dictionary = host._items[id]["struct"]
	var h: Dictionary = held(id)
	var key: String = ""

	for k in h:
		if key == "" or int(h[k]) > int(h[key]):
			key = str(k)

	if key == "":
		return

	var number: int = host.table.number_of(key)
	box.remove(number, 1)
	var carcass: int = host.table.number_of(str(host.table.entry(key).get("kill_to", "")))

	if carcass > 0 and box.add(carcass, 1) > 0:
		host.drop_in_world(carcass, 1, host._items[id]["pos"])   # a full store: the carcass lies by the pen

	_sync(st, held(id))
	_tell(st, "A %s in your %s died of hunger. Put food in it." % [_species_of(key).replace("_", " "), _pen_name(st)])


# Dave 4 Dec 2026: "it should be a very forgiving and fun system": the owner is told once when a fed pen has less than low_food_h of food
# left (told again after it is topped up and runs low again).
func _low_food_check(st: Dictionary, box, h: Dictionary, group: String) -> void:
	var need: float = 0.0

	for k in h:
		need += float(h[k]) * float(cfg.get("eat_kg_day", {}).get(_species_of(str(k)), cfg.get("feed_kg_day", 0.12))) / 24.0

	var have: float = 0.0

	for i in box.slot_count:
		var number: int = int(box.numbers[i])

		if number != 0 and is_food(group, str(host.table.id_of(number))):
			have += float(box.counts[i]) * CarryRules.weight_of(str(host.table.id_of(number)), host._carry_cfg)

	var low: bool = have < need * float(cfg.get("low_food_h", 24))

	if low and not st.has("warned_low"):
		st["warned_low"] = true
		_tell(st, "The %s is low on food: less than a game day left." % _pen_name(st))
	elif not low:
		st.erase("warned_low")


# A notice to the pen's owner, when online.
func _tell(st: Dictionary, text: String) -> void:
	var peer: int = host._traps._owner_peer(st) if host._traps != null else -1

	if peer >= 0:
		host._say(peer, text)


func _pen_name(st: Dictionary) -> String:
	var kind: String = str(st.get("kind", ""))
	return str(host.table.in_sentence(host.table.name_of(host.table.number_of(str(host._structures.get(kind, {}).get("item", kind))))))


# Once a second: each pen near a player has its animals shown at it; a pen far from everyone has none. Its hours are worked out while a
# player is near.
func tick(delta: float, players: Array) -> void:
	_wait -= delta

	if _wait > 0.0 or host == null:
		return

	_wait = 1.0

	for id in coops.keys():
		var it: Dictionary = host._items.get(id, {})

		if _box(it) == null or it["struct"].has("site"):
			_let_go(id, _box(it) == null and not it.is_empty())

			if _box(it) == null:
				coops.erase(id)

			continue

		var near: bool = false

		for p in players:
			if Vector2(p.x - it["pos"].x, p.z - it["pos"].z).length() <= float(cfg.get("wake_m", 150.0)):
				near = true
				break

		if not near:
			_let_go(id, false)
			continue

		if catch_up(id):
			host._push_box(id, _box(it))

		_keep_birds(id, it)


# Who is shown at pen `id`: [[live item key, penned], ...]. A coop's hens and every tame animal walk about it; a cage's untamed ones sit in
# it. At most birds_max in all (each counts against the animals' server cap); a coop's untamed wild birds stay in the house, unseen.
func _wanted(it: Dictionary, h: Dictionary) -> Array:
	var st: Dictionary = it["struct"]
	var p: Dictionary = pen(str(st["kind"]))
	var out: Array = []

	for k in h:
		var tame: int = int(h[k]) if bool(p["coop"]) and str(k) == str(cfg.get("hen_item", "live_chicken")) else mini(int(st.get("pen_tame", {}).get(k, 0)), int(h[k]))

		for _n in tame:
			out.append([str(k), false])

		if not bool(p["coop"]):
			for _n in int(h[k]) - tame:
				out.append([str(k), true])

	return out.slice(0, int(cfg.get("birds_max", 6)))


# The animals at pen `id` made up to what is wanted: missing ones made (walkers in the circle, penned ones in the cage), extra ones taken
# away (an animal taken out, or one now tame that sat penned).
func _keep_birds(id: int, it: Dictionary, _want: int = -1) -> void:
	if animals == null:
		return

	var want: Array = _wanted(it, held(id))
	var have: Array = (birds.get(id, []) as Array).filter(func(a): return animals.animals.has(a) and int(animals.animals[a].get("coop", 0)) == id)
	var kept: Array = []

	for a in have:
		var row: Dictionary = animals.animals[a]
		var match_at: int = -1

		for i in want.size():
			if str(want[i][0]) == str(row.get("pen_item", "")) and bool(want[i][1]) == row.has("penned"):
				match_at = i
				break

		if match_at < 0:
			animals.animals.erase(int(a))
			continue

		want.remove_at(match_at)
		kept.append(a)

	var c: Vector3 = it["pos"]
	var by: String = str(it["struct"].get("owner", ""))

	for k in want.size():
		var penned: bool = bool(want[k][1])
		var ang: float = TAU * float(kept.size()) / float(maxi(int(cfg.get("birds_max", 6)), 1)) + 0.7
		var r: float = float(cfg.get("pen_spread_m", 0.25)) if penned else float(cfg.get("spawn_m", 3.0)) * float(pen(str(it["struct"]["kind"]))["scale"])   # outside a bigger coop
		var x: float = c.x + cos(ang) * r
		var z: float = c.z + sin(ang) * r

		if ground_ready.is_valid() and not bool(ground_ready.call(x, z)):
			break   # its ground is still being read: the next second tries again

		var sp: String = _species_of(str(want[k][0]))
		animals._spawning_young = true   # made as one grown animal: no young of its own along
		var a: int = int(animals.spawn(sp, x, z, true))
		animals._spawning_young = false

		if a == 0:
			break

		var row: Dictionary = animals.animals[a]
		row["pen_item"] = str(want[k][0])

		if penned:
			pen_in(row, id, Vector3(x, c.y, z))
		else:
			tether(row, id, c)

			if not bool(pen(str(it["struct"]["kind"]))["coop"]) or sp != str(cfg.get("species", "chicken")):
				row["tamed_by"] = by   # tamed in its pen: it never runs from or attacks its tamer (ServerAnimals._tamer_seen, may_attack)
				row["hand_tamed"] = true

		kept.append(a)

	birds[id] = kept


# Ties an animal to its pen with the animals' circle (the one Hob's horses keep to): within keep_m, off the pen itself, short pecking
# steps, tame and friendly (it never runs from its keeper), never despawned while tied.
func tether(a: Dictionary, id: int, at: Vector3) -> void:
	a["coop"] = id
	a["hob"] = Vector3(at.x, 0.0, at.z)
	a["hob_m"] = float(cfg.get("keep_m", 10.0))
	var scale: float = float(pen(str(host._items[id]["struct"]["kind"]))["scale"]) if host != null and host._items.has(id) else 1.0
	a["hob_avoid"] = [[Vector2(at.x, at.z), float(cfg.get("off_coop_m", 1.2)) * scale]]   # off the coop itself, however big its tier
	a["hob_graze_s"] = cfg.get("graze_s", [3.0, 10.0])
	a["hob_step_m"] = cfg.get("step_m", [0.5, 2.5])
	a["hob_back_s"] = cfg.get("back_s", [20.0, 60.0])
	a["tame"] = 1.0
	a["temper"] = "friendly"
	a["protective"] = false


# An untamed animal shown in its cage: held where it sits (ServerAnimals._step: penned, it only turns its head and pecks or nibbles; no
# flight, no fear, no harm from a blow), never despawned while there.
func pen_in(a: Dictionary, id: int, at: Vector3) -> void:
	a["coop"] = id
	a["penned"] = true
	a["hob"] = Vector3(at.x, 0.0, at.z)
	a["hob_m"] = 0.5
	a["temper"] = "friendly"
	a["protective"] = false


# The animals at pen `id` are taken away (nobody near: they are made again on the next visit), or let go wild (`wild`: the pen was
# taken down): untied, ordinary animals that wander off and leave like any animal.
func _let_go(id: int, wild: bool) -> void:
	if animals == null:
		birds.erase(id)
		return

	for a in birds.get(id, []):
		if not animals.animals.has(a) or int(animals.animals[a].get("coop", 0)) != id:
			continue

		if not wild:
			animals.animals.erase(a)
			continue

		for key in ["coop", "penned", "pen_item", "tamed_by", "hand_tamed", "temper", "protective", "hob", "hob_m", "hob_avoid", "hob_graze_s", "hob_step_m", "hob_back_s", "hob_away"]:
			animals.animals[a].erase(key)

		animals.animals[a]["tame"] = 0.0

	birds.erase(id)


# Dave 2 Dec 2026: "you can throw that item down if you build a chicken coop": live animals set down within keep_m of a pen that takes them
# and has room go into it (the nearest such pen); anywhere else they run off wild. Always true (nothing lies on the ground).
func set_down(number: int, count: int, at: Vector3) -> bool:
	var key: String = str(host.table.id_of(number))
	var left: int = count
	var best: int = 0
	var best_d: float = float(cfg.get("keep_m", 10.0))

	for id in coops:
		var it: Dictionary = host._items.get(id, {})

		if _box(it) == null or it["struct"].has("site"):
			continue

		var p: Dictionary = pen(str(it["struct"]["kind"]))
		var d: float = Vector2(it["pos"].x - at.x, it["pos"].z - at.z).length()

		if d <= best_d and (p["takes"] as Array).has(key) and _all(held(id)) < int(p["room"]):
			best_d = d
			best = id

	if best != 0:
		var box = _box(host._items[best])
		catch_up(best)   # the hours before it came are not counted for it
		box.usable = host._store_usable(str(host._items[best]["struct"]["kind"]), box)
		var room: int = int(pen(str(host._items[best]["struct"]["kind"]))["room"]) - _all(held(best))
		var put: int = mini(left, room)
		left = left - put + box.add(number, put)   # what the store had no slot for runs off too
		_sync(host._items[best]["struct"], held(best))
		host._push_box(best, box)
		host._dirty = true

	if animals != null:
		for n in left:
			animals.spawn(_species_of(key) if _species_of(key) != "" else str(cfg.get("species", "chicken")), at.x + 0.3 * float(n), at.z, true)   # let go: it runs off like any of its kind

	return true
