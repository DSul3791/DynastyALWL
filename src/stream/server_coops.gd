extends RefCounted

# Chicken coops (Dave 2 Dec 2026: "you can put them in your chicken coop and as long as you keep seeds of any type in your chicken coop to
# feed them, they will stay within 10 m of your chicken coop. Something simple like that and overtime each chicken will produce eggs and we
# can a chicken coop for each building tier"). data/animals/coops.json; a coop is a structures.json row with "coop" (its hens).
# A coop is a store like a chest. Its hens are the Live chickens in it (up to the row's hens; the rest wait in it, laying nothing). Its game
# hours since struct.rolled_s are worked out when someone opens it or a player is near (no server work while nobody is there, like the fish
# trap; saved with the coop, so a restart or a night slept through is caught up): each hen eats feed_kg_day of seed a game day, taken by
# weight from the seeds in it, and lays eggs_per_day eggs into it. A coop with no seed for leave_h game hours running is left: its hens go
# wild (their Live chickens leave the store). While a player is within wake_m its fed hens walk about it as chickens, kept within keep_m
# of it (ServerAnimals' tether, the same as Hob's horses: tame, a blow sends them off a while and they come back); far off they are
# taken away and made again on the next visit.

const CarryRules := preload("res://src/shared/carry_rules.gd")

var host = null                   # ServerItems
var animals = null                # ServerAnimals (terrain_server sets it; none in the items tests, which need no birds)
var ground_ready: Callable        # (x, z) -> bool: the ground there is loaded (never read a tile on the main thread here)
var cfg: Dictionary = {}
var coops: Dictionary = {}        # world id -> true: every coop built (note, from server_items _grid_add)
var birds: Dictionary = {}        # world id -> Array of the animal ids walking about it
var _wait: float = 0.0


func _init() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/coops.json"))
	cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func is_coop(kind: String) -> bool:
	return host != null and host._structures.get(kind, {}).has("coop")


func note(id: int) -> void:
	coops[id] = true


# How many hens a coop keeps: its Live chickens, up to the row's room.
func hens(id: int) -> int:
	var it: Dictionary = host._items.get(id, {})
	var box = _box(it)

	if box == null:
		return 0

	return mini(box.count_of(host.table.number_of(str(cfg.get("hen_item", "live_chicken")))), int(host._structures[str(it["struct"]["kind"])]["coop"].get("hens", 0)))


func _box(it: Dictionary):
	if it.is_empty() or not it.has("struct") or not is_coop(str(it["struct"].get("kind", ""))):
		return null

	return host._chests.get(int(it["struct"].get("uid", -1)))


# Whether an item key is feed: any seed (Dave: "seeds of any type"): the grains in coops.json feed and every *_seed or *_seeds item.
func is_feed(key: String) -> bool:
	return (cfg.get("feed", []) as Array).has(key) or key.ends_with("_seed") or key.ends_with("_seeds")


# The game hours of coop `id` since it was last worked out, at most catch_up_h of them: feed eaten, eggs laid, or the hens gone after
# leave_h hours with no seed. True when its store changed (the caller sends it to whoever has it open).
func catch_up(id: int) -> bool:
	var it: Dictionary = host._items.get(id, {})
	var box = _box(it)

	if box == null:
		return false

	var st: Dictionary = it["struct"]
	var now_s: float = host._now_game_s()

	if not st.has("rolled_s"):
		st["rolled_s"] = now_s   # a new coop (or one saved before its hours were kept): its hours start now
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
	var egg: int = host.table.number_of(str(cfg.get("egg_item", "egg")))

	for _h in mini(whole_h, int(cfg.get("catch_up_h", 240))):
		var n: int = hens(id)

		if n <= 0:
			st.erase("hungry_h")
			st.erase("owed_kg")
			break

		if not _eat(st, box, float(n) * float(cfg.get("feed_kg_day", 0.12)) / 24.0):
			st["hungry_h"] = int(st.get("hungry_h", 0)) + 1

			if int(st["hungry_h"]) >= int(cfg.get("leave_h", 24)):
				_leave(id, box)
				return true

			continue

		st.erase("hungry_h")
		changed = true

		for _k in n:
			if host._fate_rng.randf() < float(cfg.get("eggs_per_day", 0.8)) / 24.0 and egg > 0 and box.add(egg, 1) == 0:   # luck-exempt: nobody stands at a coop while its hens lay; a full store takes no more
				laid += 1

	if laid > 0 and host._traps != null and host._traps._owner_peer(st) >= 0:
		host._goal_event(host._traps._owner_peer(st), "coop_egg")   # the goal "Keep hens for eggs" (Dave: every new thing gets a goal)

	return changed


# One game hour's feed for the hens, `kg`, from the seeds in the store by weight (a wheat grain bag covers more than a few rowan seeds):
# what is owed is carried to the next hour, so small seeds are taken a whole one at a time. False when the store holds no seed at all.
func _eat(st: Dictionary, box, kg: float) -> bool:
	var owed: float = float(st.get("owed_kg", 0.0)) + kg

	for i in box.slot_count:
		if owed <= 0.0:
			break

		var number: int = int(box.numbers[i])

		if number == 0 or not is_feed(str(host.table.id_of(number))):
			continue

		var each: float = maxf(CarryRules.weight_of(str(host.table.id_of(number)), host._carry_cfg), 0.000001)
		var take: int = mini(int(box.counts[i]), ceili(owed / each))
		box.take_from_slot(i, take)
		owed -= float(take) * each

	if owed > 0.0 and owed >= kg:
		st["owed_kg"] = minf(owed, kg)   # nothing to eat this hour: hungry (owes no more than the hour)
		return false

	st["owed_kg"] = owed   # below 0: the last seed taken covers part of the next hour
	return true


# A coop left unfed (Dave: the chickens stay "as long as you keep seeds"): its hens go wild. Their Live chickens leave the store and the
# birds walking about it are let go, ordinary chickens now.
func _leave(id: int, box) -> void:
	var st: Dictionary = host._items[id]["struct"]
	var hen: int = host.table.number_of(str(cfg.get("hen_item", "live_chicken")))
	box.remove(hen, box.count_of(hen))
	st.erase("hungry_h")
	st.erase("owed_kg")
	_let_go(id, true)


# Once a second: each coop near a player has its fed hens walking about it; a coop far from everyone has none. Its hours are worked out
# while a player is near.
func tick(delta: float, players: Array) -> void:
	_wait -= delta

	if _wait > 0.0 or host == null:
		return

	_wait = 1.0

	for id in coops.keys():
		var it: Dictionary = host._items.get(id, {})

		if _box(it) == null or it["struct"].has("site"):
			_let_go(id, false)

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

		_keep_birds(id, it, mini(hens(id), int(cfg.get("birds_max", 6))))   # a big coop shows a few of its hens: each counts against the animals' server cap


# The birds about coop `id` made up to `want`: missing ones made inside the circle, extra ones (a Live chicken taken out) taken away.
func _keep_birds(id: int, it: Dictionary, want: int) -> void:
	if animals == null:
		return

	var have: Array = (birds.get(id, []) as Array).filter(func(a): return animals.animals.has(a) and int(animals.animals[a].get("coop", 0)) == id)

	while have.size() > want:
		animals.animals.erase(int(have.pop_back()))

	var c: Vector3 = it["pos"]

	for k in range(have.size(), want):
		var ang: float = TAU * float(k) / float(maxi(want, 1)) + 0.7
		var r: float = float(cfg.get("spawn_m", 3.0))
		var x: float = c.x + cos(ang) * r
		var z: float = c.z + sin(ang) * r

		if ground_ready.is_valid() and not bool(ground_ready.call(x, z)):
			break   # its ground is still being read: the next second tries again

		var a: int = int(animals.spawn(str(cfg.get("species", "chicken")), x, z, true))

		if a == 0:
			break

		tether(animals.animals[a], id, c)
		have.append(a)

	birds[id] = have


# Ties a chicken to its coop with the animals' circle (the one Hob's horses keep to): within keep_m, off the coop itself, short pecking
# steps, tame and friendly (it never runs from its keeper), never despawned while tied.
func tether(a: Dictionary, id: int, at: Vector3) -> void:
	a["coop"] = id
	a["hob"] = Vector3(at.x, 0.0, at.z)
	a["hob_m"] = float(cfg.get("keep_m", 10.0))
	a["hob_avoid"] = [[Vector2(at.x, at.z), float(cfg.get("off_coop_m", 1.2))]]
	a["hob_graze_s"] = cfg.get("graze_s", [3.0, 10.0])
	a["hob_step_m"] = cfg.get("step_m", [0.5, 2.5])
	a["hob_back_s"] = cfg.get("back_s", [20.0, 60.0])
	a["tame"] = 1.0
	a["temper"] = "friendly"
	a["protective"] = false


# The birds about coop `id` are taken away (nobody near: they are made again on the next visit), or let go wild (`wild`: the coop was
# left unfed): untied, ordinary chickens that wander off and leave like any animal.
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

		for key in ["coop", "hob", "hob_m", "hob_avoid", "hob_graze_s", "hob_step_m", "hob_back_s", "hob_away"]:
			animals.animals[a].erase(key)

		animals.animals[a]["tame"] = 0.0

	birds.erase(id)


# Dave 2 Dec 2026: "you can throw that item down if you build a chicken coop": Live chickens set down within keep_m of a coop with room go
# into it (the nearest such coop); anywhere else they run off wild. Always true (nothing lies on the ground).
func set_down(number: int, count: int, at: Vector3) -> bool:
	var left: int = count
	var best: int = 0
	var best_d: float = float(cfg.get("keep_m", 10.0))
	var hen: bool = number == host.table.number_of(str(cfg.get("hen_item", "live_chicken")))   # only hens go into a coop; any other live animal is let go

	for id in (coops if hen else {}):
		var it: Dictionary = host._items.get(id, {})

		if _box(it) == null or it["struct"].has("site"):
			continue

		var d: float = Vector2(it["pos"].x - at.x, it["pos"].z - at.z).length()

		if d <= best_d and hens(id) < int(host._structures[str(it["struct"]["kind"])]["coop"].get("hens", 0)):
			best_d = d
			best = id

	if best != 0:
		var box = _box(host._items[best])
		catch_up(best)   # the hours before it came are not laid for
		box.usable = host._store_usable(str(host._items[best]["struct"]["kind"]), box)
		var room: int = int(host._structures[str(host._items[best]["struct"]["kind"])]["coop"].get("hens", 0)) - hens(best)
		var put: int = mini(left, room)
		left = left - put + box.add(number, put)   # what the store had no slot for runs off too
		host._push_box(best, box)
		host._dirty = true

	if animals != null:
		var sp: String = str(cfg.get("species", "chicken")) if hen else str(host.table.entry(host.table.id_of(number)).get("live_of", ""))

		for n in left:
			animals.spawn(sp, at.x + 0.3 * float(n), at.z, true)   # let go: it runs off like any of its kind (a Live rabbit a rabbit, R-HUNT-STICK-LIVE)

	return true
