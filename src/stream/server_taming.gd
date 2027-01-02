extends RefCounted

# Taming by feeding (Dave 2 Dec 2026, R-ANIMAL-TAME-FEEDING): "Taming for wild animals will probably have to be done by giving them food to
# eat or leaving it out for them to eat ... some sort of a food bowl that you leave out for the foxes or the dogs and overtime you might gain
# the loyalty ... I don't want to use violent taming"; "all the animals should be tame[able], but based on the type of animal should strongly
# affect the difficulty". data/animals/taming.json (every number; a row for every kind).
# A Food bowl (structures.json "feeder") is a store like a chest and the feeding spot. While a player is within wake_m of it and every player
# is gap_m or more from it, a wild animal of a kind whose food is in it, within smell_m, walks up to it (ServerAnimals._step hands it to
# step_lure: it walks, never jumps) and eats one piece: one trust step for that kind at that bowl, at most one a game day. At the kind's
# days it is tame. A tame one is tied within keep_m of the bowl (ServerAnimals' circle, the one Hob's horses and the coop hens keep to),
# never flees from or attacks its tamer, and records who tamed it and that it was hand-tamed (for later bonuses, none now); a dog or a
# wolf (follows) becomes its tamer's companion instead (server_companions.gd). Each game day a tame one eats from the bowl; a day with no
# food for it costs a step and at 0 it goes wild. Trust and tame kinds live on the bowl (struct "taming"), saved with it, so they survive
# despawns and restarts. A player's blow to that kind within break_m of the bowl sets its trust to 0; its tamer's blow makes a tame one wild.
# Bait taming (Dave 10 Dec 2026, R-ANIMAL-TAME-BAIT): the gap a player must keep shrinks from gap_m to near_m as trust grows (it runs to a
# safe distance and watches, nearer each day); an animal being won shows its trust as a coloured number over it (tags_for, protocol 176),
# gone once tame. When it is tame it walks up to its tamer the next time they come (step_greet) and the inner voice says "I think it likes
# you."; then E names it (animal_act NAME). It belongs to its tamer, or to the tamer's clan: clan mates count as its owner (is_owner).

const DAY_S := 86400.0
const CarryRules := preload("res://src/shared/carry_rules.gd")
const RideRules := preload("res://src/shared/ride_rules.gd")
const BagRules := preload("res://src/shared/bag_rules.gd")

var host = null                   # ServerItems
var animals = null                # ServerAnimals (terrain_server sets it)
var ground_ready: Callable        # (x, z) -> bool: the ground there is loaded
var cfg: Dictionary = {}
var bowls: Dictionary = {}        # world id -> true: every bowl built (note, from server_items _grid_add)
var kept: Dictionary = {}         # world id -> {kind: animal id}: the tame ones walking about it
var lured: Dictionary = {}        # world id -> animal id walking up to it to eat
var visitors: Dictionary = {}     # world id -> {kind: animal id}: the one of each kind being won that stays about it (bowl_home)
const NAMED_TAG_M := 30.0   # G16 slice 2a: a named beast's name shows within this of a player (plan fun-stuff/G16_S2_NAME_TAG_PLAN.md; no farther than the eye finds it)
var tagged: Dictionary = {}       # animal id -> [share 0..100 (100 tame, waiting to greet; -1 tame, no number), name, kind name, sex, level, owner key, order, posture]

# Commands (slice 2, Dave 10 Dec 2026: hold E on a tame animal you control opens a list; "come, stay, attack, backup"; postures "passive,
# defensive, aggressive"; "stay and defend where it will graze or just investigate its surroundings a little but it wont wander to far").
const ORDERS := ["follow", "stay", "come", "home"]
const POSTURES := ["passive", "defensive", "aggressive"]
var _wait: float = 0.0
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var last_hit: Dictionary = {}     # peer -> [animal id, msec]: the animal that player last struck ("Attack my target")
var rider_of: Dictionary = {}     # peer -> the animal id they ride (G1 riding slice 2; a["rider"] is the peer), never saved: a restart leaves them on foot
var send_riding: Callable         # (peer, animal id or 0): the riding rpc (terrain_server), sent on mount and dismount
var clock_ms: Callable           # () -> int msec for horse wind (tests drive it); unset: Time.get_ticks_msec
var bag_animal: Dictionary = {}   # peer -> the animal whose saddlebags they opened last (G1 riding 2 S3), never saved
var send_ride_wind: Callable      # (peer, may canter): the ride_wind rpc (protocol 200, G1 riding 2), sent on mount and when the animal is blown or has its wind back


func _init() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/taming.json"))
	cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func is_bowl(kind: String) -> bool:
	return host != null and bool(host._structures.get(kind, {}).get("feeder", false))


func note(id: int) -> void:
	bowls[id] = true


func row(sp: String) -> Dictionary:
	return cfg.get("kinds", {}).get(sp, {})


func _today() -> int:
	return int(floorf(host._now_game_s() / DAY_S))


func _box(it: Dictionary):
	if it.is_empty() or not it.has("struct") or not is_bowl(str(it["struct"].get("kind", ""))) or it["struct"].has("site"):
		return null

	return host._chests.get(int(it["struct"].get("uid", -1)))


# The bowl's taming state: {"trust": {kind: [steps, last fed day]}, "tame": {kind: {"by": key, "hand": true}}}.
func state(id: int) -> Dictionary:
	if not host._items.has(id):
		return {"trust": {}, "tame": {}}   # the bowl was taken down: nothing kept

	var st: Dictionary = host._items[id]["struct"]

	if not st.has("taming"):
		st["taming"] = {"trust": {}, "tame": {}}

	return st["taming"]


# Whether item `key` is food for kind `sp` (its row's food groups; any *_seed or *_seeds item is seed).
func is_food(sp: String, key: String) -> bool:
	for group in row(sp).get("eats", []):
		if (cfg.get("foods", {}).get(group, []) as Array).has(key) or (str(group) == "seed" and (key.ends_with("_seed") or key.ends_with("_seeds"))):
			return true

	return false


# The store slot holding food for `sp`, or -1.
func _food_slot(box, sp: String) -> int:
	for i in box.slot_count:
		if int(box.numbers[i]) != 0 and int(box.counts[i]) > 0 and is_food(sp, str(host.table.id_of(int(box.numbers[i])))):
			return i

	return -1


func _eat(id: int, sp: String) -> bool:
	var box = _box(host._items.get(id, {}))

	if box == null:
		return false

	var i: int = _food_slot(box, sp)

	if i < 0:
		return false

	box.take_from_slot(i, _meal(box, i))
	host._push_box(id, box)
	return true


# One meal from a slot: a handful by weight (taming.json meal_kg, 5 g: about 110 wheat or 140 oat grains at real weight, Dave 18 Dec 2026
# R-FARM-GRAIN-LOOP), at least one item (a carrot, a fish), at most what the slot holds.
func _meal(box, i: int) -> int:
	var each: float = maxf(CarryRules.weight_of(str(host.table.id_of(int(box.numbers[i]))), host._carry_cfg), 0.000001)
	return clampi(ceili(float(cfg.get("meal_kg", 0.005)) / each - 0.000001), 1, maxi(int(box.counts[i]), 1))


# The game days since each kind's last meal at bowl `id`: a tame kind eats one piece of its food a day from the bowl (back up to its days),
# a day with none costs a step; a kind still being won loses a step for each day it was not fed after the first, but only once its food in
# the bowl is gone. At 0 a kind is forgotten and a tame one goes wild. Runs when someone opens the bowl or a player is near (no work while nobody is there), at most catch_up_days.
func catch_up(id: int) -> void:
	if _box(host._items.get(id, {})) == null:
		return

	var t: Dictionary = state(id)
	var today: int = _today()
	var wagons: Array = []   # [the vehicles near], filled on the first day a kind has nothing in the bowl (one pass over the items)

	for sp in (t["trust"] as Dictionary).keys():
		var rec: Array = t["trust"][sp]
		var last: int = int(rec[1])

		if today - last < 2 and not (t["tame"].has(sp) and today > last):
			continue

		host._dirty = true

		if t["tame"].has(sp):
			for d in range(maxi(last + 1, today - int(cfg.get("catch_up_days", 60))), today + 1):
				if _eat(id, sp):
					rec[0] = minf(float(rec[0]) + 1.0, float(row(sp).get("days", 1)))
					t["tame"][sp]["fed_day"] = d   # it ate from its bowl: fed, so it listens (animals audit 3: one carrot left it "too hungry" all day)
				elif _fend(id, str(sp), wagons):
					t["tame"][sp]["fed_day"] = d   # it found its own meal near: fed, so it listens again
				elif rng.randf() >= float(cfg.get("fend_return", 0.75)):   # luck-exempt: Dave's odds
					rec[0] = 0.0   # no food: it went off to feed itself and did not come back (Dave: "75% they return 25% chance they go wild again")

				if float(rec[0]) <= 0.0:
					break

			rec[1] = today
		else:
			if _food_slot(_box(host._items[id]), str(sp)) < 0:
				rec[0] = float(rec[0]) - float(today - last - 1)   # its food ran out: a step for each day it found none
			# Food still in the bowl (Dave 16 Dec 2026, "I thought the animal taming would hang around the bowl"): the days nobody was near
			# to see it eat cost nothing; its trust waits.

			rec[1] = today - 1   # today's meal may still come

		if float(rec[0]) <= 0.0:
			forget(id, str(sp))


# A tame kind with nothing for it in its bowl feeds itself without going off (Dave 10 Dec 2026; coordinator 11 Dec: kept simple): from a wagon
# or other vehicle with its food within keep_m of the bowl or of the animal; a grazer (eats grain or roots, no meat) on the grass and grain about;
# an omnivore (berries, fruit or nuts) at the bushes while they bear (summer and autumn). False: a hunter, or nothing near, so it goes off to
# hunt and comes back fend_return of the time.
func _fend(id: int, sp: String, wagons: Array) -> bool:
	var it: Dictionary = host._items.get(id, {})

	if it.is_empty():
		return false

	if wagons.is_empty():
		wagons.append(_wagons_near(id, it["pos"]))

	for w in wagons[0]:
		var slot: int = _food_slot(w[1], sp)

		if slot >= 0:
			w[1].take_from_slot(slot, _meal(w[1], slot))
			host._push_box(int(w[0]), w[1])
			return true

	var eats: Array = row(sp).get("eats", [])

	if (eats.has("grain") or eats.has("roots")) and not eats.has("meat"):
		return true

	return (eats.has("berries") or eats.has("fruit") or eats.has("nuts")) and str(host._season_of(it["pos"])) in ["summer", "autumn"]


# The vehicles with a store within keep_m of bowl `id` or of one of its tame ones: [[item id, store], ...].
func _wagons_near(id: int, at: Vector3) -> Array:
	var spots: Array = [at]

	for aid in kept.get(id, {}).values():
		if animals != null and animals.animals.has(int(aid)):
			spots.append(animals.animals[int(aid)]["pos"])

	var reach: float = float(cfg.get("keep_m", 30.0))
	var out: Array = []

	for wid in host._items:
		var w: Dictionary = host._items[wid]

		if not w.has("struct") or not host._structures.get(str(w["struct"].get("kind", "")), {}).has("vehicle"):
			continue

		var box = host._chests.get(int(w["struct"].get("uid", -1)))

		if box != null and spots.any(func(p): return (p as Vector3).distance_to(w["pos"]) <= reach):
			out.append([int(wid), box])

	return out


# Kind `sp` at bowl `id` is forgotten: its trust is gone and a tame one goes wild (untied, an ordinary animal again).
func forget(id: int, sp: String) -> void:
	var t: Dictionary = state(id)
	var was: Dictionary = t["tame"].get(sp, {})
	var gone_aid: int = int(kept.get(id, {}).get(sp, 0))
	_drop_bags(was, animals.animals[gone_aid]["pos"] if animals != null and animals.animals.has(gone_aid) else (host._items[id]["pos"] if host._items.has(id) else Vector3.INF), id)   # G1 riding 2 S3: never lost
	t["trust"].erase(sp)
	t["tame"].erase(sp)
	host._dirty = true
	var aid: int = int(kept.get(id, {}).get(sp, 0))

	if bool(was.get("bridle", false)):   # its Logging bridle is kept only with this record: it drops beside it, or at the bowl (animals audit 3-3)
		_drop_logging_bridle(animals.animals[aid]["pos"] if animals != null and animals.animals.has(aid) else (host._items[id]["pos"] if host._items.has(id) else Vector3.INF))

	if animals != null and animals.animals.has(aid):
		untie(animals.animals[aid])
	elif bool(was.get("saddle", false)) and host._items.has(id):
		_drop_tack({"saddled": true, "saddle_kind": saddle_kind_of(was), "pos": host._items[id]["pos"]})   # not about just now: its saddle and bridle drop at the bowl

	if kept.has(id):
		kept[id].erase(sp)

	_unhome(id, sp)


# Once a second: each bowl near a player has its days worked out, its tame ones walking about it, and a wild one drawn to eat; a bowl far
# from everyone has none about it.
func tick(delta: float, players: Array) -> void:
	_wait -= delta

	if _wait > 0.0 or host == null:
		return

	_check_riders()

	_wait = 1.0
	var now_tags: Dictionary = {}

	for id in bowls.keys():
		var it: Dictionary = host._items.get(id, {})

		if _box(it) == null:
			_let_go(id, true)   # taken down: its tame ones go wild where they stand (none vanish in front of anyone)

			for sp in visitors.get(id, {}).keys():
				_unhome(id, str(sp))

			visitors.erase(id)

			if not host._items.has(id):
				bowls.erase(id)

			continue

		var nearest: float = INF

		for p in players:
			nearest = minf(nearest, Vector2(p.x - it["pos"].x, p.z - it["pos"].z).length())

		var awake: float = nearest   # a player near the bowl or near one of its tame ones (a horse let go from a sleigh far off walks home in sight)

		for aid in kept.get(id, {}).values():
			if animals != null and animals.animals.has(int(aid)):
				var q: Vector3 = animals.animals[int(aid)]["pos"]

				for p in players:
					awake = minf(awake, Vector2(p.x - q.x, p.z - q.z).length())

		if awake > float(cfg.get("wake_m", 150.0)) and not _hitched_here(id):   # one pulling a Horse log sleigh far off keeps its bowl's animals
			_let_go(id, false)
			continue

		catch_up(id)
		_keep(id, it)
		_visit(id, it, players)
		_greet_check(id, it)
		_guard(id)
		_draw(id, it, nearest)
		_tag(id, it, now_tags)

	tagged = now_tags


# A wild animal of a kind with food in the bowl, not yet fed today and not tame here, within smell_m: it comes to eat (one at a time).
func _draw(id: int, it: Dictionary, nearest: float) -> void:
	if animals == null or (lured.has(id) and animals.animals.has(int(lured[id])) and int(animals.animals[int(lured[id])].get("bowl_lure", 0)) == id):
		return

	lured.erase(id)
	var box = _box(it)
	var t: Dictionary = state(id)
	var c: Vector3 = it["pos"]
	var today: int = _today()
	var best: int = 0
	var best_d: float = float(cfg.get("smell_m", 60.0))

	for aid in animals.animals:
		var a: Dictionary = animals.animals[aid]
		var sp: String = str(a["sp"])
		var r: Dictionary = row(sp)

		if r.is_empty() or t["tame"].has(sp) or not wild(a) or int(t["trust"].get(sp, [0.0, -1])[1]) == today or animals.species_def(sp).has("flock") or nearest < gap(id, sp):
			continue   # a flock on the water is one record for many birds: it is not drawn to a bowl (taming.json note)

		if int(a.get("bowl_shy_ms", 0)) > SimTime.msec():
			continue   # it could not get to a bowl a moment ago (in water, walled off): others come first

		if bool(r.get("not_starving", false)) and bool(a.get("starving", false)):
			continue   # a starving bear is after more than a bowl

		var d: float = Vector2(a["pos"].x - c.x, a["pos"].z - c.z).length()

		if d < best_d and _food_slot(box, sp) >= 0:
			best_d = d
			best = aid

	if best == 0:
		return

	var comer: Dictionary = animals.animals[best]
	comer["bowl_lure"] = id
	comer["bowl_lure_at"] = Vector3(c.x, c.y, c.z)
	comer["bowl_lure_s"] = 0.0
	lured[id] = best


# An animal no one has a hold on: not tame, nobody's companion or stray, not in a trap, a camp, a den's care or Hob's circle, not flying.
func wild(a: Dictionary) -> bool:
	for k in ["tamed_by", "companion_id", "stray_for", "orphan", "held", "camp", "hob", "bowl_lure", "mother", "pup_of", "fly", "pack", "lair"]:
		if a.has(k):
			return false

	return not bool(a.get("perched", false)) and not bool(a.get("in_cave", false))   # one asleep in its cave den (R-ANIMAL-CAVES) comes once it is out


# ServerAnimals._step, for an animal walking up to a bowl: true while this step moved it (or it ate). A player within gap_m of it or of the
# bowl, the bowl gone, or too long on the way, and it gives up (false: its own wild step runs, which takes fright as usual).
func step_lure(a: Dictionary, dt: float, seen_d: float) -> bool:
	var id: int = int(a["bowl_lure"])
	var at: Vector3 = a["bowl_lure_at"]
	a["bowl_lure_s"] = float(a.get("bowl_lure_s", 0.0)) + dt

	var keep_off: float = gap(id, str(a["sp"]))

	if seen_d < keep_off or _box(host._items.get(id, {})) == null or float(a["bowl_lure_s"]) > float(cfg.get("lure_give_up_s", 120.0)) or _gap_broken(at, keep_off):
		_unlure(a)
		return false

	var d: float = Vector2(at.x - a["pos"].x, at.z - a["pos"].z).length()

	if d > float(cfg.get("eat_m", 1.2)):
		animals.plan(a, at)   # where it is going: sent with its row (protocol 168, rows_near)
		var s: Dictionary = animals.walk_step(a["pos"], at, float(animals.species_def(a["sp"]).get("walk_mps", 1.3)), dt, animals.ground_height, animals.blocked, float(cfg.get("arrive_m", 1.0)), a["heading"], animals.crossing)

		if s["moved"]:
			a["pos"] = s["pos"]
			a["heading"] = s["heading"]
			a["state"] = animals.HOP
			return true

		_unlure(a)   # it cannot get there
		a["bowl_shy_ms"] = SimTime.msec() + int(float(cfg.get("shy_s", 60.0)) * 1000.0)
		return false

	a["state"] = animals.GRAZE   # head down at the bowl
	a["heading"] = atan2(at.z - a["pos"].z, at.x - a["pos"].x)
	a["bowl_eat_s"] = float(a.get("bowl_eat_s", 0.0)) + dt

	if float(a["bowl_eat_s"]) >= float(cfg.get("eat_s", 6.0)):
		_unlure(a)
		_fed(id, a)

	return true


func _gap_broken(at: Vector3, keep_off: float) -> bool:
	for p in host.peer_positions():
		if Vector2(p.x - at.x, p.z - at.z).length() < keep_off:
			return true

	return false


func _unlure(a: Dictionary) -> void:
	if lured.get(int(a.get("bowl_lure", 0)), -1) == int(a["id"]):
		lured.erase(int(a["bowl_lure"]))

	for k in ["bowl_lure", "bowl_lure_at", "bowl_lure_s", "bowl_eat_s"]:
		a.erase(k)


# Animal `a` ate at bowl `id` (one piece of its food): a trust step for its kind, at most one a game day; at the kind's days it is tame.
func _fed(id: int, a: Dictionary) -> void:
	var sp: String = str(a["sp"])
	var t: Dictionary = state(id)
	var rec: Array = t["trust"].get(sp, [0.0, -1])

	if int(rec[1]) == _today() or not _eat(id, sp):
		return

	rec = [float(rec[0]) + 1.0, _today()]
	t["trust"][sp] = rec
	host._dirty = true
	var by: String = str(host._items[id]["struct"].get("owner", ""))

	if float(rec[0]) >= float(row(sp).get("days", 1)) and by != "":
		_tame(id, a, by)
	else:
		_home(id, a)   # it stays about the bowl and comes back each day to eat (Dave 16 Dec 2026)


func _tame(id: int, a: Dictionary, by: String) -> void:
	var sp: String = str(a["sp"])
	var t: Dictionary = state(id)
	_unhome(id, sp)
	a.erase("bowl_home")   # a home at another bowl too
	a.erase("bowl_home_back")

	if bool(row(sp).get("follows", false)) and animals.companions != null and not animals.companions.has_companion(by, sp):
		var comp = animals.companions
		comp._adopt(a, by, comp._cfg(sp))   # a dog or a wolf follows its tamer as a companion (server_companions.gd)
		var r: Dictionary = comp.records.get(str(a.get("companion_id", "")), {})
		r["tamed_by"] = by
		r["hand_tamed"] = true
		r.erase("young")   # a grown wolf won by the bowl is grown already (an orphan pup's record grows up)
		r.erase("grow_until_s")
		comp._dirty = true
		t["trust"].erase(sp)   # spent: the next one of its kind starts again
	else:
		t["tame"][sp] = {"by": by, "hand": true, "greet": true, "sex": "m" if randi() % 2 == 0 else "f"}   # luck-exempt: its sex
		tether(a, id, host._items[id]["pos"], by)

		if not kept.has(id):
			kept[id] = {}

		kept[id][sp] = int(a["id"])

	for peer in host._peer_key:
		if str(host._peer_key[peer]) == by:
			host._goal_what[peer] = sp.replace("_", " ")   # the done line names the animal

	host.goal_event_of_key(by, "animal_tamed", sp)   # the goals "Tame an animal by feeding it" and "Tame a horse"


# Ties a tame animal to its bowl with the animals' circle: within keep_m, off the bowl, short grazing steps, friendly, never despawned
# while tied; tamed_by and hand_tamed say who won it and how (Dave: a horse "you tame yourself" may get bonuses later; none now).
func tether(a: Dictionary, id: int, at: Vector3, by: String) -> void:
	if not a.has("tame_bowl"):
		a["wild_temper"] = str(a.get("temper", ""))   # given back if it goes wild again (untie)
		a["wild_protective"] = bool(a.get("protective", false))

	a["tame_bowl"] = id
	a["tamed_by"] = by
	a["hand_tamed"] = true
	a["hob"] = Vector3(at.x, 0.0, at.z)
	a["hob_m"] = float(cfg.get("keep_m", 30.0))
	a["hob_avoid"] = [[Vector2(at.x, at.z), float(cfg.get("off_bowl_m", 1.0))]]
	a["hob_graze_s"] = cfg.get("graze_s", [4.0, 14.0])
	a["hob_step_m"] = cfg.get("step_m", [1.0, 4.0])
	a["hob_back_s"] = cfg.get("back_s", [30.0, 90.0])
	a["tame"] = 1.0
	a["temper"] = "friendly"
	a["protective"] = false


func untie(a: Dictionary) -> void:
	unhook(a)   # gone wild or let go: its logs stay where they lie

	if a.has("rider"):
		dismount(int(a["rider"]), "")
	if a.has("tame_bowl"):
		_drop_bags(state(int(a["tame_bowl"]))["tame"].get(str(a["sp"]), {}), a["pos"], int(a["tame_bowl"]))   # its saddlebags too, with what they hold
	_drop_tack(a)   # and its saddle and bridle drop beside it

	if a.has("wild_temper"):
		if str(a["wild_temper"]) == "":
			a.erase("temper")
		else:
			a["temper"] = str(a["wild_temper"])

		a["protective"] = bool(a.get("wild_protective", false))

	for k in ["tame_bowl", "tamed_by", "hand_tamed", "hob", "hob_m", "hob_avoid", "hob_graze_s", "hob_step_m", "hob_back_s", "hob_away", "wild_temper", "wild_protective", "order", "order_peer", "tame_drink", "drinking", "thirst", "greet_peer", "attack_id", "bite_s", "beg_peer", "beg_look_s"]:
		a.erase(k)

	a["tame"] = 0.0


# The tame ones about bowl `id` made up: one of each tame kind, made by the bowl when missing.
func _keep(id: int, it: Dictionary) -> void:
	if animals == null:
		return

	var t: Dictionary = state(id)
	var have: Dictionary = kept.get(id, {})
	var c: Vector3 = it["pos"]

	for sp in t["tame"]:
		var aid: int = int(have.get(sp, 0))

		if animals.animals.has(aid) and int(animals.animals[aid].get("tame_bowl", 0)) == id:
			continue

		have.erase(sp)
		var ang: float = TAU * float(have.size()) / float(cfg.get("spawn_ring", 6)) + float(cfg.get("spawn_turn", 0.4))
		var x: float = c.x + cos(ang) * float(cfg.get("spawn_m", 4.0))
		var z: float = c.z + sin(ang) * float(cfg.get("spawn_m", 4.0))

		if ground_ready.is_valid() and not bool(ground_ready.call(x, z)):
			continue   # its ground is still being read: the next second tries again

		animals._spawning_young = true   # made as one grown animal: no young of its own along, no temperament drawn
		var made: int = int(animals.spawn(str(sp), x, z, true))
		animals._spawning_young = false

		if made != 0:
			tether(animals.animals[made], id, c, str(t["tame"][sp].get("by", "")))

			if bool(t["tame"][sp].get("saddle", false)):
				animals.animals[made]["saddled"] = true   # made again (a restart, a visit): still saddled
				animals.animals[made]["saddle_kind"] = saddle_kind_of(t["tame"][sp])
			have[sp] = made

	kept[id] = have


# True when one of bowl `id`'s tame ones is pulling a sleigh (server_carts "hitched").
func _hitched_here(id: int) -> bool:
	if animals == null:
		return false

	for sp in kept.get(id, {}):
		var a: Dictionary = animals.animals.get(int(kept[id][sp]), {})

		if a.has("hitched") or str(a.get("order", "home")) != "home":   # pulling a sleigh, or following or staying away from its bowl
			return true

	return false


# Bowl `id`'s tame ones: nobody near, they are taken away (made again on the next visit); the bowl taken down (`wild`), they are untied
# where they stand, ordinary animals again.
func _let_go(id: int, wild_now: bool) -> void:
	if animals != null:
		for sp in kept.get(id, {}):
			var aid: int = int(kept[id][sp])

			if animals.animals.has(aid) and int(animals.animals[aid].get("tame_bowl", 0)) == id:
				if wild_now:
					untie(animals.animals[aid])
				else:
					unhook(animals.animals[aid])   # taken away while nobody is near: its logs stay where they lie
					animals.animals.erase(aid)

	kept.erase(id)
	lured.erase(id)


# Bowl home (Dave 16 Dec 2026: "a horse came in and went straight to the bowl but never came back again. I thought the animal taming would
# hang around the bowl"). An animal that ate at a bowl and is not yet tame keeps a home about it: still wild (it keeps its distance and runs
# as before), but once it is calm and more than home_m off, it walks back. It is never despawned while it has that home, so it is there to
# come and eat again the next game day. One for each kind at each bowl; its kind's trust lives on the bowl, so if it is gone (a restart, a
# wolf) another of its kind comes in to take its place (_visit).
func _home(id: int, a: Dictionary) -> void:
	var sp: String = str(a["sp"])
	var was: int = int(visitors.get(id, {}).get(sp, 0))

	if was != int(a["id"]) and animals != null and animals.animals.has(was):
		animals.animals[was].erase("bowl_home")   # one of a kind about each bowl: the one fed last

	a["bowl_home"] = id

	if not visitors.has(id):
		visitors[id] = {}

	visitors[id][sp] = int(a["id"])


func _unhome(id: int, sp: String) -> void:
	var aid: int = int(visitors.get(id, {}).get(sp, 0))

	if animals != null and animals.animals.has(aid) and int(animals.animals[aid].get("bowl_home", 0)) == id:
		animals.animals[aid].erase("bowl_home")
		animals.animals[aid].erase("bowl_home_back")

	if visitors.has(id):
		visitors[id].erase(sp)


# Each kind being won at bowl `id` with no animal about it (a server restart took it): one of its kind is made out of every player's view,
# come_m out from the bowl, and walks in (step_home). Tries a few spots a second; all in view, it waits.
func _visit(id: int, it: Dictionary, players: Array) -> void:
	if animals == null:
		return

	var t: Dictionary = state(id)
	var have: Dictionary = visitors.get(id, {})
	var c: Vector3 = it["pos"]

	for sp in t["trust"].keys():
		if t["tame"].has(sp) or animals.species_def(str(sp)).is_empty() or animals.species_def(str(sp)).has("flock"):
			continue

		var aid: int = int(have.get(sp, 0))

		if animals.animals.has(aid) and int(animals.animals[aid].get("bowl_home", 0)) == id:
			continue

		have.erase(sp)
		var span: Array = cfg.get("come_m", [60.0, 160.0])

		for _k in 4:
			var ang: float = rng.randf() * TAU   # luck-exempt: which side it comes in from
			var r: float = rng.randf_range(float(span[0]), float(span[1]))   # luck-exempt: how far out
			var x: float = c.x + cos(ang) * r
			var z: float = c.z + sin(ang) * r

			if (ground_ready.is_valid() and not bool(ground_ready.call(x, z))) or animals.no_spawn_at(x, z) or (animals.blocked.is_valid() and bool(animals.blocked.call(x, z))) or animals.crosses_wall(x, z, x, z):
				continue   # in water, walled in or in a no-spawn zone: as for any spawn

			if animals.in_any_view(animals._spawn_feet(x, z), str(sp), players):
				continue

			animals._spawning_young = true   # one grown animal, no young along
			var made: int = int(animals.spawn(str(sp), x, z, true))
			animals._spawning_young = false

			if made != 0:
				have[sp] = made
				animals.animals[made]["bowl_home"] = id

			break

	visitors[id] = have


# ServerAnimals._step for an animal with a bowl home: true while it walks back to the bowl. It goes once it is calm (not fleeing, no player
# within its gap) and more than home_m off, and walks until it is within half that; then its own wild step grazes and wanders as usual.
func step_home(a: Dictionary, dt: float, seen_d: float) -> bool:
	var id: int = int(a["bowl_home"])
	var sp: String = str(a["sp"])
	var it: Dictionary = host._items.get(id, {}) if host != null else {}

	if _box(it) == null or not state(id)["trust"].has(sp) or state(id)["tame"].has(sp) or a.has("tame_bowl"):
		a.erase("bowl_home")
		a.erase("bowl_home_back")
		return false

	if a.has("held") or int(a.get("state", 0)) > animals.HOP or seen_d < gap(id, sp):   # trapped, running, alert, hidden or standing its ground
		a.erase("bowl_home_back")
		return false

	var c: Vector3 = it["pos"]
	var d: float = Vector2(c.x - a["pos"].x, c.z - a["pos"].z).length()
	var home: float = float(cfg.get("home_m", 25.0))

	if d > home:
		a["bowl_home_back"] = true
	elif d <= home * 0.5:
		a.erase("bowl_home_back")

	if not a.has("bowl_home_back"):
		return false

	var to: Vector3 = Vector3(c.x, a["pos"].y, c.z)
	animals.plan(a, to)
	var s: Dictionary = animals.walk_step(a["pos"], to, float(animals.species_def(sp).get("walk_mps", 1.3)), dt, animals.ground_height, animals.blocked, home * 0.5, a["heading"], animals.crossing)

	if not s["moved"]:
		a.erase("bowl_home_back")
		return false

	a["pos"] = s["pos"]
	a["heading"] = s["heading"]
	a["state"] = animals.HOP
	return true


# ServerAnimals.damage: a player's blow to an animal. Its kind's trust at every bowl within break_m is gone; a tame one struck by its tamer
# goes wild (its bowl forgets its kind). True when the blow is to go on as on any wild animal.
func struck(a: Dictionary, peer: int) -> bool:
	if peer < 0 or host == null:
		return false

	if not a.has("tame_bowl"):
		last_hit[peer] = [int(a["id"]), SimTime.msec()]   # "Attack my target"

	var sp: String = str(a["sp"])

	for id in bowls:
		var it: Dictionary = host._items.get(id, {})

		if it.is_empty() or Vector2(it["pos"].x - a["pos"].x, it["pos"].z - a["pos"].z).length() > float(cfg.get("break_m", 40.0)):
			continue

		var t: Dictionary = state(id)

		if t["trust"].has(sp) and not t["tame"].has(sp):
			t["trust"].erase(sp)
			host._dirty = true
			_unhome(id, sp)   # the one that stayed about the bowl is an ordinary wild animal again

	if a.has("tame_bowl") and str(a.get("tamed_by", "")) == host.key_of(peer):
		forget(int(a["tame_bowl"]), sp)   # its tamer's blow: wild again
		untie(a)   # this one, whatever the bowl last kept
		return true

	return false


# How near a player may be while kind `sp` comes to bowl `id` (Dave 10 Dec 2026: "as it tames that distance will get shorter"): gap_m with
# no trust, down to near_m at the kind's days.
func gap(id: int, sp: String) -> float:
	return lerpf(float(cfg.get("gap_m", 15.0)), float(cfg.get("near_m", 3.0)), share(id, sp))


# Kind `sp`'s trust at bowl `id`, 0..1 (1 tame).
func share(id: int, sp: String) -> float:
	var t: Dictionary = state(id)

	if t["tame"].has(sp):
		return 1.0

	return clampf(float(t["trust"].get(sp, [0.0, -1])[0]) / maxf(float(row(sp).get("days", 1)), 1.0), 0.0, 1.0)


# Whether the character `key` owns tame animal `a`: its tamer, or one of the tamer's clan (Dave: "they will belong to individuals unless
# they join a clan or are in a clan then the animals belong to the clan").
func is_owner(a: Dictionary, key: String) -> bool:
	var by: String = str(a.get("tamed_by", ""))
	return key != "" and by != "" and (by == key or (host != null and host.same_clan.is_valid() and bool(host.same_clan.call(by, key))))


func _peer_owner(a: Dictionary) -> int:
	for peer in host._peer_key:
		if is_owner(a, str(host._peer_key[peer])) and host._peer_pos.has(peer):
			return int(peer)

	return -1


# A kind tamed at bowl `id` and not yet greeted: once an owner is within greet_m, its animal walks up to them (step_greet).
func _greet_check(id: int, it: Dictionary) -> void:
	if animals == null:
		return

	var t: Dictionary = state(id)

	for sp in t["tame"]:
		var aid: int = int(kept.get(id, {}).get(sp, 0))

		if not bool(t["tame"][sp].get("greet", false)) or not animals.animals.has(aid) or animals.animals[aid].has("greet_peer"):
			continue

		var a: Dictionary = animals.animals[aid]

		for peer in host._peer_key:
			var p: Vector3 = host._peer_pos.get(peer, Vector3.INF)

			if p != Vector3.INF and is_owner(a, str(host._peer_key[peer])) and Vector2(p.x - it["pos"].x, p.z - it["pos"].z).length() <= float(cfg.get("greet_m", 45.0)):
				a["greet_peer"] = int(peer)
				break


# ServerAnimals._step for a newly tame animal walking up to its owner: true while it walks. Beside them the inner voice says "I think it
# likes you." and it is done; the owner gone or far, it waits for the next visit.
func step_greet(a: Dictionary, dt: float) -> bool:
	var peer: int = int(a["greet_peer"])
	var p: Vector3 = host._peer_pos.get(peer, Vector3.INF)

	if p == Vector3.INF or not a.has("tame_bowl") or Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length() > float(cfg.get("greet_m", 45.0)) * 1.5:
		a.erase("greet_peer")
		return false

	if Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length() > 2.0:
		var to: Vector3 = Vector3(p.x, a["pos"].y, p.z)
		animals.plan(a, to)
		var s: Dictionary = animals.walk_step(a["pos"], to, float(animals.species_def(a["sp"]).get("walk_mps", 1.3)), dt, animals.ground_height, animals.blocked, 1.8, a["heading"], animals.crossing)

		if s["moved"]:
			a["pos"] = s["pos"]
			a["heading"] = s["heading"]
			a["state"] = animals.HOP
			return true

	a.erase("greet_peer")
	a["state"] = animals.GRAZE
	a["heading"] = atan2(p.z - a["pos"].z, p.x - a["pos"].x)
	var rec: Dictionary = state(int(a["tame_bowl"]))["tame"].get(str(a["sp"]), {})
	rec.erase("greet")
	host._dirty = true
	host.think(peer, "tame_likes")
	return true


# The tags of bowl `id`'s animals (tagged): each wild one of a kind being won there, within smell_m, with its kind's trust; its tame ones
# with their name, sex and level.
func _tag(id: int, it: Dictionary, out: Dictionary) -> void:
	if animals == null:
		return

	var t: Dictionary = state(id)
	var c: Vector3 = it["pos"]

	for aid in animals.animals:
		var a: Dictionary = animals.animals[aid]
		var sp: String = str(a["sp"])
		var kind_name: String = str(animals.species_def(sp).get("name", sp))

		if int(a.get("tame_bowl", 0)) == id and t["tame"].has(sp):
			var rec: Dictionary = t["tame"][sp]
			out[aid] = [100 if bool(rec.get("greet", false)) else -1, str(rec.get("name", "")), kind_name, str(rec.get("sex", "")), int(a.get("level", 0)), str(rec.get("by", "")), str(a.get("order", "home")), str(rec.get("posture", "passive"))]
		elif t["trust"].has(sp) and not t["tame"].has(sp) and (wild(a) or int(a.get("bowl_lure", 0)) == id) and Vector2(a["pos"].x - c.x, a["pos"].z - c.z).length() <= float(cfg.get("smell_m", 60.0)):
			var pct: int = clampi(int(share(id, sp) * 100.0), 1, 99)

			if not out.has(aid) or int(out[aid][0]) < pct:
				out[aid] = [pct, "", kind_name, "", int(a.get("level", 0)), "", "", ""]


# The tags sent to `peer` at `at` (protocol 177, animal_tags): [[animal id, share, name, kind name, sex, level, mine, order, posture], ...] within tag_m.
func tags_for(peer: int, at: Vector3) -> Array:
	var out: Array = []
	var key: String = host.key_of(peer) if host != null else ""

	if animals == null:
		return out

	for aid in tagged:
		if not animals.animals.has(aid):
			continue

		var p: Vector3 = animals.animals[aid]["pos"]

		if Vector2(p.x - at.x, p.z - at.z).length() > float(cfg.get("tag_m", 120.0)):
			continue

		var r: Array = tagged[aid]
		out.append([int(aid), int(r[0]), str(r[1]), str(r[2]), str(r[3]), int(r[4]), is_owner(animals.animals[aid], key), str(r[6]), str(r[7])])

	for aid in animals.animals:   # G16 slice 2a: a named beast near shows its name (share 0: named, not tame; an older client draws share > 0 only)
		var a: Dictionary = animals.animals[aid]
		var named: String = str(a.get("named", ""))

		if named == "" or named.begins_with("mine_guard:") or tagged.has(aid):   # a mine guardian has no name for players
			continue

		var q: Vector3 = a["pos"]

		if Vector2(q.x - at.x, q.z - at.z).length() <= NAMED_TAG_M:
			out.append([int(aid), 0, named, str(animals.species_def(str(a["sp"])).get("name", a["sp"])), "", int(a.get("level", 0)), false, "", ""])

	return out


# animal_act NAME (protocol 176): `peer` names tame animal `aid` (Dave: E on it the first time opens a window with a name box). Only its
# owner (tamer or clan), within name_reach_m, once. Returns what the player is told.
func name_animal(peer: int, aid: int, text: String) -> String:
	if animals == null or not animals.animals.has(aid):
		return ""

	var a: Dictionary = animals.animals[aid]

	if not a.has("tame_bowl") or not is_owner(a, host.key_of(peer)):
		return "It is not yours to name."

	var p: Vector3 = host._peer_pos.get(peer, Vector3.INF)

	if p == Vector3.INF or Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length() > float(cfg.get("name_reach_m", 5.0)):
		return "Get closer to name it."

	var rec: Dictionary = state(int(a["tame_bowl"]))["tame"].get(str(a["sp"]), {})

	if str(rec.get("name", "")) != "":
		return "It already has a name."

	var clean: String = ""

	for ch in text.left(int(cfg.get("name_max", 24)) * 4):
		clean += ch if ch.unicode_at(0) >= 32 and ch.unicode_at(0) != 127 else " "

	clean = clean.strip_edges().left(int(cfg.get("name_max", 24)))

	if clean == "":
		return "Give it a name."

	rec["name"] = clean
	host._dirty = true

	if tagged.has(aid):
		tagged[aid][1] = clean

	return "You named it %s." % clean


# animal_act ORDER / POSTURE / FEED (protocol 177) from `peer` on tame animal `aid`. Returns what the player is told ("" nothing).
func act(peer: int, kind: String, aid: int, text: String) -> String:
	if kind == "ride" and text == "open_bags":
		bag_animal.erase(peer)   # a refused open never leaves an older animal's saddlebags to open in its place (the client asks right after)

	if animals == null or not animals.animals.has(aid):
		return ""

	var a: Dictionary = animals.animals[aid]

	if not a.has("tame_bowl") or not is_owner(a, host.key_of(peer)):
		return "It does not answer to you."

	var rec: Dictionary = state(int(a["tame_bowl"]))["tame"].get(str(a["sp"]), {})
	var who: String = str(rec.get("name", "")) if str(rec.get("name", "")) != "" else "It"

	if a.has("rider") and kind in ["order", "attack", "hitch", "skid"]:
		return "%s has a rider." % who   # get off first (G1 riding)

	if (kind in ["order", "attack", "hitch"] or (kind == "skid" and text == "attach") or (kind == "ride" and text == "mount")) and hungry(a):
		return "%s is too hungry to listen." % who   # restless and not listening (Dave)

	if kind == "attack":
		var hit: Array = last_hit.get(peer, [])

		if hit.is_empty() or SimTime.msec() - int(hit[1]) > int(float(cfg.get("target_s", 30.0)) * 1000.0) or not animals.animals.has(int(hit[0])):
			return "Strike something first, then send it."

		a["attack_id"] = int(hit[0])
		return "%s goes for it." % who

	if kind == "hitch":
		return host._carts.hitch_to_held(peer, int(a["id"])) if host._carts != null else ""

	if kind == "order" and text in ORDERS:
		_order(a, text, peer)
		return {"follow": "%s follows you.", "stay": "%s stays here.", "come": "%s comes to you.", "home": "%s goes back to its bowl."}[text] % who

	if kind == "posture" and text in POSTURES:
		rec["posture"] = text
		host._dirty = true
		return "%s is %s." % [who, text]

	if kind == "skid":
		return _skid_act(peer, a, rec, who, text)

	if kind == "ride":
		return _ride_act(peer, a, rec, who, text)

	if kind == "feed":
		var p: Vector3 = host._peer_pos.get(peer, Vector3.INF)

		if p == Vector3.INF or Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length() > float(cfg.get("name_reach_m", 5.0)):
			return "Get closer to feed it." if text != "shear" else "Get closer to shear it."

		if text == "shear" or (shears(str(a["sp"])) > 0 and _knife_in_hand(peer)):
			return _shear(peer, a, who)   # "Shear it for wool" in the list, or E with a knife in hand

		return _hand_feed(peer, a, who)

	return ""


# Log skidding (QA #106, Dave 11 Dec 2026, R-ANIMAL-LOG-SKID): a tame horse or donkey wearing a Logging bridle ("you could set up a logging bridal
# ... to put on your horse or your [donkey]") hooks the nearest two loose logs and pulls them in a tight bundle behind it ("it would immediately grab
# the nearest two logs pull them into a bundle, and you could drag them out with the horse"); "Drop the logs", or E on a hooked log, lets them go.
# text: bridle (put it on, from the pack), attach, drop, unbridle (back to the pack). The bridle is kept with the bowl's record, so it stays on.
func _skid_act(peer: int, a: Dictionary, rec: Dictionary, who: String, text: String) -> String:
	var sk: Dictionary = cfg.get("skid", {})

	if not (sk.get("kinds", ["horse", "donkey"]) as Array).has(str(a["sp"])):
		return "Only a horse or a donkey skids logs."

	var p: Vector3 = host._peer_pos.get(peer, Vector3.INF)

	if p == Vector3.INF or Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length() > float(cfg.get("name_reach_m", 5.0)):
		return "Get closer to %s." % ("it" if who == "It" else who)

	var bridle: int = host.table.number_of(str(sk.get("item", "logging_bridle")))

	if text == "bridle":
		if bool(rec.get("bridle", false)):
			return "%s already wears a logging bridle." % who

		if bool(rec.get("saddle", false)):
			return "Take the saddle off %s first." % ("it" if who == "It" else who)

		var inv = host.inventory_of(peer)

		if inv == null or inv.count_of(bridle) <= 0:
			return "You need a Logging bridle in your pack."

		var before: Array = host._snapshot(inv)
		inv.remove(bridle, 1)
		host._send_changes(peer, inv, before)
		rec["bridle"] = true
		host._dirty = true
		return "%s wears the logging bridle." % who

	if not bool(rec.get("bridle", false)):
		return "Put a Logging bridle on %s first." % ("it" if who == "It" else who)

	if text == "attach":
		if a.has("skid"):
			return "%s is already pulling logs." % who

		var found: Array = []

		for id in host._items:
			var it: Dictionary = host._items[id]

			if host._free_log(it) and host._keeper(it) in ["", host.key_of(peer)] and Vector2(it["pos"].x - a["pos"].x, it["pos"].z - a["pos"].z).length() <= float(sk.get("reach_m", 6.0)):
				found.append([Vector2(it["pos"].x - a["pos"].x, it["pos"].z - a["pos"].z).length(), int(id)])

		if found.is_empty():
			return "There is no loose log near %s." % ("it" if who == "It" else who)

		found.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
		var hooked: Array = []

		for pair in found.slice(0, int(sk.get("logs", 2))):
			var lid: int = int(pair[1])

			if host._logs.has(lid):
				host._logs.remove(lid)   # out of the log physics while it is pulled

			host._log_quiet.erase(lid)
			host._items[lid]["skid"] = int(a["id"])
			hooked.append(lid)

		a["skid"] = hooked
		drag(a)
		return "%s is hooked to %d log%s." % [who, hooked.size(), "" if hooked.size() == 1 else "s"]

	if text == "drop":
		return "%s drops the logs." % who if unhook(a) else "%s is pulling nothing." % who

	if text == "unbridle":
		unhook(a)
		rec.erase("bridle")
		host._dirty = true
		host.give(peer, bridle, 1)
		return "You take the logging bridle off %s." % ("it" if who == "It" else who)

	return ""


# Riding tack (G1 slice 1, 22 Dec 2026; data/animals/taming.json "ride"): a tame horse or donkey of yours takes a Riding saddle and a
# Leather - Bridle from your pack as one set (master items s3.10: a saddle with a compatible bridle). text: saddle, unsaddle. The set is kept
# with the bowl's record (rec.saddle), as the logging bridle is, and never goes on with a logging bridle.
func _ride_act(peer: int, a: Dictionary, rec: Dictionary, who: String, text: String) -> String:
	var rc: Dictionary = cfg.get("ride", {})
	var it_name: String = "it" if who == "It" else who

	if not (rc.get("kinds", ["horse", "donkey"]) as Array).has(str(a["sp"])):
		return "Only a horse or a donkey takes a saddle."

	var p: Vector3 = host._peer_pos.get(peer, Vector3.INF)

	if p == Vector3.INF or Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length() > float(cfg.get("name_reach_m", 5.0)):
		return "Get closer to %s." % it_name

	var bridle: int = host.table.number_of(str(rc.get("bridle", "leather_bridle")))
	var inv = host.inventory_of(peer)

	if text == "saddle":
		if bool(rec.get("saddle", false)):
			return "%s is saddled already." % who

		if bool(rec.get("bridle", false)):
			return "Take the logging bridle off %s first." % it_name

		var kind: String = _saddle_in_pack(peer, inv)

		if kind == "" or inv.count_of(bridle) <= 0:
			return "You need a saddle and a Leather - Bridle in your pack."

		var saddle: int = host.table.number_of(kind)

		var before: Array = host._snapshot(inv)
		inv.remove(saddle, 1)
		inv.remove(bridle, 1)
		host._send_changes(peer, inv, before)
		rec["saddle"] = true   # stays a bool: many places read it with bool()
		rec["saddle_kind"] = kind   # G1 riding 2 S2: which saddle (missing in old saves = the Riding saddle)
		a["saddled"] = true   # the row shows it (server_animals rows_near); the record keeps it over a restart (_keep)
		a["saddle_kind"] = kind
		host._dirty = true
		return "%s wears the saddle and bridle." % who

	if text == "mount":
		return _mount(peer, a, rec, who)

	if text in ["hang_bags", "take_bags", "open_bags"]:
		return _bags_act(peer, a, rec, who, text)

	if text == "dismount":
		return "" if dismount(peer, "") else "You are not riding."

	if text == "unsaddle":
		if a.has("rider"):
			return "%s has a rider." % who

		if not bool(rec.get("saddle", false)):
			return "%s wears no saddle." % who

		if rec.has("bags"):
			return "Take the saddlebags off first."

		var off: String = saddle_kind_of(rec)
		rec.erase("saddle")
		rec.erase("saddle_kind")
		a.erase("saddled")
		a.erase("saddle_kind")
		host._dirty = true
		give_tack(peer, host.table.number_of(off))
		give_tack(peer, bridle)
		return "You take the saddle and bridle off %s." % it_name

	return ""


# A Food bowl taken out of the world (server_items _remove_struct: taken down or fallen apart): the saddle and bridle of a saddled tame
# one that is not about just now drop at the bowl; one about is untied by the next tick (_let_go) and drops its own.
func bowl_gone(id: int, it: Dictionary) -> void:
	var tame: Dictionary = it.get("struct", {}).get("taming", {}).get("tame", {})

	for sp in tame:
		var aid: int = int(kept.get(id, {}).get(sp, 0))
		var about: bool = animals != null and animals.animals.has(aid)

		if bool(tame[sp].get("bridle", false)):
			_drop_logging_bridle(animals.animals[aid]["pos"] if about else it["pos"])   # the record goes with the bowl (animals audit 3-3)

		_drop_bags(tame[sp], animals.animals[aid]["pos"] if about else it["pos"])   # G1 riding 2 S3: the saddlebags, with what they hold

		if bool(tame[sp].get("saddle", false)) and not about:
			_drop_tack({"saddled": true, "saddle_kind": saddle_kind_of(tame[sp]), "pos": it["pos"]})


# G1 riding 2 S2 (fun-stuff/G1_RIDING_2_PLAN.md rules 7-12; taming.json ride.saddles): the saddle a bowl record or a live animal wears,
# by item id. A record saved before S2 has no saddle_kind: it wears a Riding saddle.
func saddle_kind_of(rec: Dictionary) -> String:
	return str(rec.get("saddle_kind", cfg.get("ride", {}).get("saddle", "riding_saddle")))


# The saddle that goes on: the one in the player's hand if it is a saddle, else the first in ride.saddles order that the pack holds. "" none.
func _saddle_in_pack(peer: int, inv) -> String:
	if inv == null:
		return ""

	var kinds: Array = (cfg.get("ride", {}).get("saddles", {"riding_saddle": {}}) as Dictionary).keys().filter(func(k): return str(k) != "note")
	var held: int = int(host.held_number(peer)) if host.has_method("held_number") else 0

	for k in kinds:
		if held != 0 and host.table.number_of(str(k)) == held:
			return str(k)

	for k in kinds:
		if inv.count_of(host.table.number_of(str(k))) > 0:
			return str(k)

	return ""


# Tack is never lost (rule 16): one piece to the player's pack; with no room give() drops it at their feet, and _keep_drops makes it stay.
func give_tack(peer: int, number: int, item_inst: Dictionary = {}) -> void:
	var was: bool = host._keep_drops
	host._keep_drops = true
	host.give(peer, number, 1, item_inst)
	host._keep_drops = was


# G1 riding 2 S3 saddlebags (fun-stuff/G1_RIDING_2_PLAN.md rules 13-18; taming.json ride.saddlebags). The bag hangs on the bowl's record
# (rec.bags = the bag's instance data, its contents in "bag" as in a pack). text: hang_bags, take_bags, open_bags. Each move takes from one
# place before it writes the other, in one server call (no copy).
func _bags_act(peer: int, a: Dictionary, rec: Dictionary, who: String, text: String) -> String:
	var bc: Dictionary = cfg.get("ride", {}).get("saddlebags", {})
	var number: int = host.table.number_of(str(bc.get("item", "leather_saddlebags")))
	var it_name: String = "it" if who == "It" else who
	var p: Vector3 = host._peer_pos.get(peer, Vector3.INF)

	if p == Vector3.INF or Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length() > float(bc.get("reach_m", 2.5)):
		return "Stand right beside %s." % it_name

	if rider_of.has(peer):
		return "Get off first."

	if text == "hang_bags":
		if rec.has("bags"):
			return "%s has saddlebags on." % who

		if not bool(rec.get("saddle", false)):
			return "Put a saddle on %s first." % it_name

		if not (bc.get("hang_on", ["riding_saddle", "travellers_saddle"]) as Array).has(saddle_kind_of(rec)):
			return "Saddlebags do not hang on a War saddle."

		var inv = host.inventory_of(peer)
		var slot: int = Array(inv.numbers).find(number) if inv != null else -1

		if slot < 0:
			return "You need Leather - Saddlebags in your pack."

		var bag_inst: Dictionary = (inv.inst[slot] as Dictionary).duplicate(true) if inv.inst[slot] is Dictionary else {}
		var before: Array = host._snapshot(inv)
		inv.clear_slot(slot)
		host._send_changes(peer, inv, before)
		rec["bags"] = bag_inst
		_note_bowl(int(a["tame_bowl"]))
		return "The saddlebags hang on %s." % it_name

	if not rec.has("bags"):
		return "%s has no saddlebags." % who

	if text == "take_bags":
		if host.chest_viewer_of_bags(int(a["id"]), peer):
			return "Someone is in the saddlebags."

		var inv2 = host.inventory_of(peer)
		var bag_inst2: Dictionary = rec["bags"]

		if inv2 == null or int(host._fit(peer, inv2, number, 1, bag_inst2)) < 1:
			return "No room in your pack."

		rec.erase("bags")
		_note_bowl(int(a["tame_bowl"]))
		give_tack(peer, number, bag_inst2)
		return "You take the saddlebags off %s." % it_name

	bag_animal[peer] = int(a["id"])   # open_bags: the client asks for container SADDLEBAG_ID next (server_items _chest_of)
	return ""


# The saddlebags `peer` opened (SADDLEBAG_ID), as an inventory of their slots, or null: the animal is gone or not tame, the player is not its
# owner or a clan mate, is out of reach, rides, or another player has them open (rule 15). Checked on every open, put and take.
func saddlebag_box(peer: int):
	var aid: int = int(bag_animal.get(peer, 0))
	var a: Dictionary = animals.animals.get(aid, {}) if animals != null else {}

	if a.is_empty() or not a.has("tame_bowl") or not is_owner(a, host.key_of(peer)) or rider_of.has(peer):
		return null

	var rec: Dictionary = state(int(a["tame_bowl"]))["tame"].get(str(a["sp"]), {})
	var p: Vector3 = host._peer_pos.get(peer, Vector3.INF)

	if not rec.has("bags") or p == Vector3.INF or Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length() > float(cfg.get("ride", {}).get("saddlebags", {}).get("reach_m", 2.5)):
		return null

	if host.chest_viewer_of_bags(aid, peer):
		host._say(peer, "Someone is in the saddlebags.")
		return null

	return BagRules.open(host.table, saddlebags_number(), rec["bags"])


# Writes an edited saddlebag inventory back on its record (server_items _end_bag_edit).
func saddlebag_store(peer: int, bag) -> void:
	var a: Dictionary = animals.animals.get(int(bag_animal.get(peer, 0)), {}) if animals != null else {}

	if a.is_empty() or not a.has("tame_bowl"):
		return

	var rec: Dictionary = state(int(a["tame_bowl"]))["tame"].get(str(a["sp"]), {})

	if rec.has("bags"):
		var stored: Dictionary = BagRules.store(bag, rec["bags"])

		if stored != rec["bags"]:
			rec["bags"] = stored
			_note_bowl(int(a["tame_bowl"]))


func saddlebags_number() -> int:
	return host.table.number_of(str(cfg.get("ride", {}).get("saddlebags", {}).get("item", "leather_saddlebags")))


# The saddlebags on a record drop at `at` with what they hold, and never despawn (tack is never lost). Vector3.INF: nowhere known, kept.
func _drop_bags(rec: Dictionary, at: Vector3, bowl: int = 0) -> void:
	if not rec.has("bags") or at == Vector3.INF:
		return

	var inst: Dictionary = rec["bags"]
	rec.erase("bags")
	host.drop_in_world(saddlebags_number(), 1, at + Vector3(0.0, 0.0, -0.6), 0, host.CLEARED_LIFETIME_S, NAN, NAN, "", inst)
	_note_bowl(bowl)


# A bowl's record changed (saddlebags hung, taken, edited, dropped or aged): its area is written with the next save, as the pack is, so a hard
# stop never keeps the bags in two places or in none.
func _note_bowl(bowl: int) -> void:
	host._dirty = true

	if host._items.has(bowl):
		host._save_note(bowl)


# Every record's saddlebags age their food as a pack does at the bowl (rule 18; server_items spoil pass). units_at: (place, at) -> units.
func spoil_saddlebags(units_at: Callable) -> bool:
	var any: bool = false

	for id in bowls:
		if not host._items.has(id) or not host._items[id].get("struct", {}).has("taming"):
			continue

		var tame: Dictionary = host._items[id]["struct"]["taming"].get("tame", {})

		for sp in tame:
			if tame[sp].has("bags"):
				var holder: Array = []
				var units: int = int(units_at.call("pack", host._items[id]["pos"]))

				if units > 0 and host._spoil_bag(saddlebags_number(), tame[sp]["bags"], units, holder):
					tame[sp]["bags"] = holder[0]
					_note_bowl(int(id))
					any = true

	return any


# A rule of the saddle `a` wears (ride.saddles[kind][key]), `default` when it has none.
func saddle_rule(a: Dictionary, key: String, default: Variant) -> Variant:
	return (cfg.get("ride", {}).get("saddles", {}) as Dictionary).get(saddle_kind_of(a), {}).get(key, default)


# Riding (G1 slice 2; PLAN.md rules 1, 4, 6): a saddled tame horse or donkey of yours carries you. Its order becomes "stay", so it never walks
# home or is lost far from its bowl while ridden, and stands where you got off. The rider's client moves the body at the animal's pace and
# the animal follows the rider's reported spot (ridden_step).
func _mount(peer: int, a: Dictionary, rec: Dictionary, who: String) -> String:
	if not bool(rec.get("saddle", false)):
		return "Put the saddle and bridle on %s first." % ("it" if who == "It" else who)

	if a.has("rider"):
		return "%s has a rider." % who

	if a.has("hitched") or a.has("skid"):
		return "%s is working." % who

	if rider_of.has(peer) or host._rafts.raft_of.has(peer) or int(host._carts.puller_of.get(peer, 0)) != 0 or host.shoulder_count(peer) > 0:
		return "Your hands are full."

	if Vector2(host._peer_pos.get(peer, Vector3.INF).x - a["pos"].x, host._peer_pos.get(peer, Vector3.INF).z - a["pos"].z).length() > float(cfg.get("ride", {}).get("mount_m", 2.5)) or absf(host._peer_pos.get(peer, Vector3.INF).y - 0.9 - float(a["pos"].y)) > 1.0:
		return "Stand right beside %s." % ("it" if who == "It" else who)   # no long snap onto it (R-CORE: no teleporting or sliding)

	a["rider"] = peer
	a["rider_hp"] = float(a.get("hp", 0.0))
	a["state"] = 0   # GRAZE: standing or walking under its rider, never lying, drinking or hunched
	for k in ["drinking", "tame_drink", "bedded", "hunch", "sheltered", "greet_peer", "beg_peer", "attack_id"]:
		a.erase(k)
	rider_of[peer] = int(a["id"])
	_order(a, "stay", peer)
	_send_riding(peer, int(a["id"]))
	_rest_wind(a)
	_send_wind(peer, not bool(a.get("blown", false)))   # every mount: a client that rejoined with a stale flag is put right
	host.goal_event_of_key(host.key_of(peer), "animal_ridden", str(a["sp"]))   # the goal "Ride a horse or donkey" (G1 riding 2 S4)
	return "You ride %s." % ("it" if who == "It" else who)


# Gets `peer` off the animal they ride: it stays where it is, saddled. why: what they are told ("" none). True when they were riding.
func dismount(peer: int, why: String) -> bool:
	if not rider_of.has(peer):
		return false

	var aid: int = int(rider_of[peer])
	rider_of.erase(peer)

	if animals != null and animals.animals.has(aid):
		var a: Dictionary = animals.animals[aid]
		a.erase("rider")
		a.erase("rider_hp")
		a.erase("wind_at")
		a["wind_ms"] = _ms()   # it rests from here (_rest_wind at the next mount)
		a["moving"] = false

		if a.has("tame_bowl"):
			_order(a, "stay", peer)   # stands where you got off

	_send_riding(peer, 0)

	if why != "":
		host._say(peer, why)

	return true


# The look rig's ride (ACT_ADMIN_RIDE, admin only, --shot-ride): a `sp` spawned at `at`, tamed to `peer` at a new Food bowl beside it by
# the real _tame, fed today, given a Riding saddle and a Leather - Bridle, saddled and mounted by the real _ride_act. Returns what happened.
func admin_ride(peer: int, at: Vector3, sp: String) -> String:
	if animals == null:
		return "admin ride: no animals"

	animals._spawning_young = true   # one grown animal, no young along (as _keep)
	var aid: int = int(animals.spawn(sp, at.x, at.z, true))
	animals._spawning_young = false

	if aid == 0 or not animals.animals.has(aid):
		return "admin ride: no %s spawned at %s" % [sp, str(at)]

	var bowl: int = host._next_id
	host._next_id += 1
	var uid: int = host._next_uid
	host._next_uid += 1
	host._chests[uid] = host._new_store("food_bowl")
	var bowl_at: Vector3 = at + Vector3(28.0, 0.0, 0.0)
	var bowl_y: float = float(host.ground_height.call(bowl_at.x, bowl_at.z)) if host.ground_height.is_valid() else NAN
	bowl_at.y = bowl_y if not is_nan(bowl_y) else at.y   # on the ground there, not at the rider's height
	var entry: Dictionary = {"number": host.table.number_of("food_bowl"), "count": 1, "pos": bowl_at, "left": 1.0e9, "struct": {"kind": "food_bowl", "yaw": 0.0, "owner": host.key_of(peer), "uid": uid}}
	host._items[bowl] = entry   # 28 m off: out of the riding pictures (Lane B on #2842 took the bowl at 3 m for a loose saddle), inside its 30 m roam
	host._grid_add(bowl, entry)   # notes the feeder
	var a: Dictionary = animals.animals[aid]
	_tame(bowl, a, host.key_of(peer))
	var rec: Dictionary = state(bowl)["tame"].get(sp, {})
	rec["fed_day"] = _today()
	host.give(peer, host.table.number_of(str(cfg.get("ride", {}).get("saddle", "riding_saddle"))), 1)
	host.give(peer, host.table.number_of(str(cfg.get("ride", {}).get("bridle", "leather_bridle"))), 1)
	var saddled: String = _ride_act(peer, a, rec, "It", "saddle")
	var mounted: String = _ride_act(peer, a, rec, "It", "mount")
	return "admin ride: %s %d at %s: %s / %s" % [sp, aid, str(a["pos"]), saddled, mounted]


# Horse wind (G1 riding 2; fun-stuff/G1_RIDING_2_PLAN.md rules 1-6, 19-20; taming.json ride.wind). A ridden animal has wind 0..100. Once a
# second (_check_riders) the server measures the ground it covered: above canter_over x its walk pace it canters and loses 100 / canter_s
# (/ the rider's Riding factor); standing it gains stand_gain, walking walk_gain. At 0 it is blown: ride_wind(false), and the client's pace
# (RideRules) gives the walk until back_at. The client moves the rider, so a changed client could canter on: that is logged, as on foot.
func _wind_step(peer: int, a: Dictionary) -> void:
	var wc: Dictionary = cfg.get("ride", {}).get("wind", {})
	var sp: String = str(a["sp"])
	var at: Vector3 = a["pos"]
	var now: int = _ms()
	var was: Vector3 = a.get("wind_at", at)
	var dt: float = clampf(float(now - int(a.get("wind_t", now - 1000))) / 1000.0, 0.5, 3.0)   # the real time since the last check (a server hitch is not a canter)
	a["wind_at"] = at
	a["wind_t"] = now
	var d: float = Vector2(at.x - was.x, at.z - was.z).length()
	var pace: Array = RideRules.PACE.get(sp, RideRules.PACE["horse"])
	var wind: float = float(a.get("wind", 100.0))
	var cantering: bool = d > float(pace[0]) * float(wc.get("canter_over", 1.25)) * dt

	if cantering:
		var skill: float = maxf(float(host.skill_factor(peer, "ride")), 1.0) if host.has_method("skill_factor") else 1.0
		wind -= 100.0 / maxf(float(wc.get("canter_s", {}).get(sp, 180.0)), 1.0) * dt / skill * float(saddle_rule(a, "wind_cost", 1.0))   # Traveller's x0.75, War x1.15
	elif d < float(wc.get("stand_m", 0.5)) * dt:
		wind += float(wc.get("stand_gain", 2.0)) * dt
	else:
		wind += float(wc.get("walk_gain", 1.0)) * dt

	wind = clampf(wind, 0.0, float(wc.get("hungry_max", 50.0)) if hungry(a) else 100.0)
	a["wind"] = wind
	var noun: String = "donkey" if sp == "donkey" else "horse"

	if wind >= float(wc.get("back_at", 30.0)):
		a.erase("tired_said")
	elif wind <= float(wc.get("tired_at", 20.0)) and wind > 0.0 and not a.has("tired_said") and not bool(a.get("blown", false)):
		a["tired_said"] = true
		host._say(peer, str(wc.get("say_tired", "Your %s is tiring.")) % noun)

	if wind <= 0.0 and not bool(a.get("blown", false)):
		a["blown"] = true
		a["blown_ms"] = now   # the rider's client hears of it a moment later: no log in the first 2 s
		a["tired_said"] = true
		_send_wind(peer, false)
		host._say(peer, str(wc.get("say_blown", "Your %s is blown. It can only walk.")) % noun)
	elif bool(a.get("blown", false)) and wind >= float(wc.get("back_at", 30.0)):
		a.erase("blown")
		a.erase("blown_logged")
		_send_wind(peer, true)
		host._say(peer, str(wc.get("say_back", "Your %s has its wind back.")) % noun)
	elif bool(a.get("blown", false)) and cantering and not a.has("blown_logged") and now - int(a.get("blown_ms", 0)) > 2000:
		a["blown_logged"] = true
		print("[ride] peer %d cantered a blown %s (%.1f m in %.1f s)" % [peer, sp, d, dt])   # log only (the client moves the rider; speed_watch logs above 13.5 m/s only)

	_ride_practice(peer, a, minf(d, float(pace[1]) * float(wc.get("km_cap", 1.5)) * dt), dt)


# Riding practice (skills.json system.riding): every every_s seconds in the saddle that covered min_m is one practice of actions.ride.
func _ride_practice(peer: int, a: Dictionary, d: float, dt: float) -> void:
	var rs: Dictionary = host._skills_cfg.get("system", {}).get("riding", {}) if "_skills_cfg" in host else {}
	a["ride_s"] = float(a.get("ride_s", 0.0)) + dt
	a["ride_m"] = float(a.get("ride_m", 0.0)) + d
	_ride_km(peer, a, d)

	if float(a["ride_s"]) < float(rs.get("every_s", 20.0)):
		return

	if float(a["ride_m"]) >= float(rs.get("min_m", 20.0)) and host.has_method("practice"):
		host.practice(peer, "ride")

	a["ride_s"] = 0.0
	a["ride_m"] = 0.0


# G1 riding 2 S4: the goal event ride_km once for each whole km ridden (the Mission "Ride far"). `d` is capped already (km_cap x canter
# pace a second), so an admin move or a lag catch-up never counts. The part km stays on the animal for the next ride.
func _ride_km(peer: int, a: Dictionary, d: float) -> void:
	a["km_m"] = float(a.get("km_m", 0.0)) + d

	while float(a["km_m"]) >= 1000.0:
		a["km_m"] = float(a["km_m"]) - 1000.0

		if host.has_method("_goal_event"):
			host._goal_event(peer, "ride_km", str(a.get("sp", "")))


# At mount: an animal nobody rode rested at stand_gain a second since it was got off (no tick runs for animals nobody rides).
func _rest_wind(a: Dictionary) -> void:
	var wc: Dictionary = cfg.get("ride", {}).get("wind", {})

	if a.has("wind_ms"):
		var rested: float = float(_ms() - int(a["wind_ms"])) / 1000.0
		a["wind"] = minf(float(a.get("wind", 100.0)) + rested * float(wc.get("stand_gain", 2.0)), 100.0)
		a.erase("wind_ms")

	if float(a.get("wind", 100.0)) >= float(wc.get("back_at", 30.0)):
		a.erase("blown")

	a.erase("blown_logged")
	a["wind_at"] = a["pos"]   # the first check measures from the mount, not from nothing
	a["wind_t"] = _ms()


func _ms() -> int:
	return int(clock_ms.call()) if clock_ms.is_valid() else SimTime.msec()


func _send_wind(peer: int, ok: bool) -> void:
	if send_ride_wind.is_valid():
		send_ride_wind.call(peer, ok)


# A rider who left the game: off, with nothing sent to them (server_items peer_left).
func rider_left(peer: int) -> void:
	var keep: Callable = send_riding
	send_riding = Callable()
	dismount(peer, "")
	send_riding = keep


func _send_riding(peer: int, aid: int) -> void:
	if send_riding.is_valid():
		send_riding.call(peer, aid)


const FEET_BELOW_MIDDLE_M := 0.9   # a reported player position is the standing body's middle (stance.gd SHAPE_HEIGHT STAND / 2)


# Each tick (server_animals): a ridden animal stands on the ground under its rider's reported spot and faces the way the rider's body faces
# (players' yaw: rotation.y, a node faces -Z). No AI step. Too far from it (a respawn, an admin move): the rider is off.
func ridden_step(a: Dictionary) -> void:
	var peer: int = int(a["rider"])
	var p: Vector3 = host._peer_pos.get(peer, Vector3.INF)
	a["acc"] = 0.0

	if p == Vector3.INF or Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length() > float(cfg.get("ride", {}).get("leave_m", 15.0)):
		dismount(peer, "")
		return

	var was: Vector3 = a["pos"]
	a["pos"] = Vector3(p.x, p.y - FEET_BELOW_MIDDLE_M, p.z)   # the rider's feet: on a floor or a bridge as on the ground
	a["heading"] = -float(host.yaw_of.call(peer)) - PI * 0.5 if host.yaw_of.is_valid() else float(a["heading"])
	var moved: bool = Vector2(p.x - was.x, p.z - was.z).length() > 0.01

	if moved:
		a["moved_ms"] = SimTime.msec()

	a["moving"] = moved


# Once a second: riders who left, fainted or were knocked down, whose animal is gone, wild, struck or in deep water, get off (PLAN.md rule 5).
func _check_riders() -> void:
	var rc: Dictionary = cfg.get("ride", {})

	for peer in rider_of.keys():
		var aid: int = int(rider_of[peer])
		var a: Dictionary = animals.animals.get(aid, {}) if animals != null else {}

		if a.is_empty() or not a.has("tame_bowl") or int(a.get("rider", 0)) != int(peer) or not host._peer_key.has(peer):
			dismount(peer, "")
			continue

		if int(host._strain.get(peer, {}).get("state", 0)) >= 2 or host.knock.down(peer):
			dismount(peer, "You fall off.")
			continue

		if float(a.get("hp", 0.0)) < float(a.get("rider_hp", 0.0)) - 0.01 and not bool(saddle_rule(a, "keeps_on_hit", false)):
			dismount(peer, "It shies and throws you off.")   # a War saddle holds its rider fast
			continue

		a["rider_hp"] = float(a.get("hp", 0.0))   # healed since: the next hit counts from here
		_wind_step(peer, a)

		var deep: float = float(rc.get("deep_m", {}).get(str(a["sp"]), 1.0))
		var depth: float = float(host.water_depth_at.call(a["pos"])) if host.water_depth_at.is_valid() else 0.0
		var gy: float = float(host.ground_height.call(a["pos"].x, a["pos"].z)) if host.ground_height.is_valid() else NAN

		if depth > deep and (is_nan(gy) or float(a["pos"].y) < gy + depth - 0.2):   # in the water, not on a bridge or a deck over it
			dismount(peer, "The water is too deep to ride.")

# A Logging bridle drops at `at` and never despawns (Vector3.INF: nowhere known, nothing drops).
func _drop_logging_bridle(at: Vector3) -> void:
	if at == Vector3.INF:
		return

	host.drop_in_world(host.table.number_of(str(cfg.get("skid", {}).get("item", "logging_bridle"))), 1, at + Vector3(0.0, 0.0, 0.6), 0, host.CLEARED_LIFETIME_S)
	host._dirty = true


# Tack is never lost (master items s3.10): the saddle and bridle of a tame one that goes wild, or whose bowl goes, drop beside it (untie).
func _drop_tack(a: Dictionary) -> void:
	if not bool(a.get("saddled", false)):
		return

	var rc: Dictionary = cfg.get("ride", {})
	var kind: String = saddle_kind_of(a)
	a.erase("saddled")
	a.erase("saddle_kind")
	host.drop_in_world(host.table.number_of(kind), 1, a["pos"] + Vector3(0.6, 0.0, 0.0), 0, host.CLEARED_LIFETIME_S)   # never despawns
	host.drop_in_world(host.table.number_of(str(rc.get("bridle", "leather_bridle"))), 1, a["pos"] + Vector3(-0.6, 0.0, 0.0), 0, host.CLEARED_LIFETIME_S)
	host._dirty = true


# The logs `a` pulls lie side by side, a tight bundle, skid_m behind it and along its way (a log is drawn along its x: rot_y = its yaw - 90 degrees).
func drag(a: Dictionary) -> void:
	var ids: Array = (a.get("skid", []) as Array).filter(func(lid): return host._items.has(int(lid)) and int(host._items[int(lid)].get("skid", -1)) == int(a["id"]))

	if ids.is_empty():
		a.erase("skid")
		return

	a["skid"] = ids
	var sk: Dictionary = cfg.get("skid", {})
	var ahead: Vector3 = Vector3(cos(float(a["heading"])), 0.0, sin(float(a["heading"])))
	var side: Vector3 = Vector3(-ahead.z, 0.0, ahead.x)
	var yaw: float = atan2(ahead.x, ahead.z)

	for k in ids.size():
		var it: Dictionary = host._items[int(ids[k])]
		var r: float = host._log_r(it)
		var spot: Vector3 = a["pos"] - ahead * float(sk.get("behind_m", 3.0)) + side * (float(k) - float(ids.size() - 1) * 0.5) * r * 2.05
		var ground: float = float(host._ground_top(spot.x, spot.z))
		var at: Vector3 = Vector3(spot.x, (ground if not is_nan(ground) else a["pos"].y), spot.z)

		if (it["pos"] as Vector3).distance_to(at) < 0.05 and absf(float(it.get("rot_y", 0.0)) - (yaw - PI * 0.5)) < 0.02:
			continue

		it["pos"] = at
		it["rot_y"] = yaw - PI * 0.5
		it["pitch"] = 0.0
		it["spin"] = 0.0
		host._roll_moved[int(ids[k])] = true
		host._dirty = true


# Lets go of the logs `a` pulls, where they lie (loose logs again; they join a log run as any dropped log). False when it pulled none.
func unhook(a: Dictionary) -> bool:
	var ids: Array = a.get("skid", [])
	a.erase("skid")

	for lid in ids:
		if host._items.has(int(lid)):
			host._items[int(lid)].erase("skid")
			host._wake_log(int(lid))

	return not ids.is_empty()


func _order(a: Dictionary, order: String, peer: int) -> void:
	a["order"] = order
	a.erase("order_peer")
	a.erase("tame_drink")   # an order ends a drink under way
	a.erase("drinking")
	var bowl: Vector3 = host._items.get(int(a["tame_bowl"]), {}).get("pos", a["pos"])

	if order == "home":
		a["hob"] = Vector3(bowl.x, 0.0, bowl.z)
		a["hob_m"] = float(cfg.get("keep_m", 30.0))
	elif order == "stay":
		a["hob"] = Vector3(a["pos"].x, 0.0, a["pos"].z)   # grazes and looks about round this spot, never far (Dave)
		a["hob_m"] = float(cfg.get("stay_m", 8.0))
	else:
		a["order_peer"] = peer   # follow, or come and then stay where it reached you


# Wool from a tame sheep (TODO W4, 13 Dec 2026): a knife in hand shears it once a season (a quarter of the game year) for taming.json
# "shear_wool" of its kind. A sheep killed for its carcass still gives wool. No new item: the knife does the shearing.
# shortcut: the shorn season is kept per kind with the bowl's record, as fed_day is, so two sheep of one bowl share it.
func shears(sp: String) -> int:
	return int(cfg.get("shear_wool", {}).get(sp, 0))


func _knife_in_hand(peer: int) -> bool:
	var number: int = host.held_number(peer)
	return number != 0 and str(host.table.entry(host.table.id_of(number)).get("tool_class", "")) == "knife"


func _shear(peer: int, a: Dictionary, who: String) -> String:
	var sp: String = str(a["sp"])
	var wool: int = shears(sp)

	if wool <= 0:
		return "Only a sheep gives wool."

	if not _knife_in_hand(peer):
		return "Hold a knife to shear it."

	var t: Dictionary = state(int(a["tame_bowl"]))
	var rec: Dictionary = t["tame"].get(sp, {})
	var season: int = int(floorf(host._now_game_s() / (DAY_S * 365.0 / 4.0)))

	if int(rec.get("shorn", -1)) == season:
		return "%s was shorn this season. The wool grows back by the next." % who

	rec["shorn"] = season
	t["tame"][sp] = rec
	host._dirty = true
	host.give(peer, host.table.number_of("wool"), wool)
	return "You shear %s: %d wool." % [who if who != "It" else "it", wool]


# Food in hand that it eats, E on it: it eats one piece, today's meal (Dave: "if you have a feed bag in your hand pressing e will feed
# them"; the Feedbag item is not in the game yet, so the food itself in hand does it).
func _hand_feed(peer: int, a: Dictionary, who: String) -> String:
	var number: int = host.held_number(peer)
	var sp: String = str(a["sp"])

	if number != 0 and str(host.table.id_of(number)) == "feedbag":
		number = _pack_food(peer, sp)   # a Feedbag in hand: it is fed from food in the pack (Dave: "if you have a feed bag in your hand pressing e will feed them")

		if number == 0:
			return "You carry nothing it eats."

	if number == 0 or not is_food(sp, str(host.table.id_of(number))):
		return "Hold food it eats, or a Feedbag, then press E."

	var t: Dictionary = state(int(a["tame_bowl"]))
	var rec: Array = t["trust"].get(sp, [float(row(sp).get("days", 1)), -1])
	var tame_rec: Dictionary = t["tame"].get(sp, {})

	if int(tame_rec.get("fed_day", -1)) == _today():
		return "%s has eaten today." % who

	var inv = host.inventory_of(peer)
	var before: Array = host._snapshot(inv)
	inv.remove(number, 1)
	host._send_changes(peer, inv, before)
	t["trust"][sp] = [minf(float(rec[0]) + 1.0, float(row(sp).get("days", 1))), _today()]
	tame_rec["fed_day"] = _today()   # kept with the bowl, so a respawn the same day is not hungry again
	host._dirty = true
	return "%s eats from your hand." % who


# ServerAnimals._step for a tame bowl animal: following or coming to its owner, or off to drink. True while this step moved it.
func step_tame(a: Dictionary, dt: float) -> bool:
	if a.has("skid"):
		drag(a)   # its hooked logs follow it, whatever it does this step (the pose is from its last step)

	if a.has("attack_id") and _fight_step(a, dt):
		return true

	if hungry(a) and _beg_step(a, dt):
		return true

	if a.has("order_peer"):
		var p: Vector3 = host._peer_pos.get(int(a["order_peer"]), Vector3.INF)
		var d: float = Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length() if p != Vector3.INF else INF

		if d > float(cfg.get("follow_lost_m", 150.0)):
			_order(a, "stay", -1)   # its owner gone or far off: it stays where it is
			return false

		if d > float(cfg.get("follow_m", 3.0)):
			var def: Dictionary = animals.species_def(a["sp"])
			var speed: float = float(def.get("walk_mps", 1.3)) if d < 12.0 else maxf(float(def.get("lope_mps", 0.0)), float(def.get("walk_mps", 1.3)) * 2.5)
			var to: Vector3 = Vector3(p.x, a["pos"].y, p.z)
			animals.plan(a, to)
			var s: Dictionary = animals.walk_step(a["pos"], to, speed, dt, animals.ground_height, animals.blocked, float(cfg.get("follow_m", 3.0)), a["heading"], animals.crossing)

			if s["moved"]:
				a["pos"] = s["pos"]
				a["heading"] = s["heading"]
				a["state"] = animals.HOP
				return true

		if str(a.get("order", "")) == "come":
			_order(a, "stay", -1)   # it came: it stays by you

		a["state"] = animals.GRAZE
		return true

	return _drink_step(a, dt)


# Fresh water within drink_m of `at`: rings 2.5 m apart in 12 directions, nearest first; [the spot on the ring before it, the water point],
# or [] for none.
func _water_near(at: Vector3) -> Array:
	if not animals.water_level.is_valid():
		return []

	var reach: float = float(cfg.get("drink_m", 10.0))
	var r: float = 2.5

	while r <= reach + 0.01:
		for k in 12:
			var ang: float = TAU * float(k) / 12.0
			var x: float = at.x + cos(ang) * r
			var z: float = at.z + sin(ang) * r

			if animals._fresh_wet(x, z):
				var back: float = maxf(r - 2.5, 0.0)   # the last dry ring
				var sx: float = at.x + cos(ang) * back
				var sz: float = at.z + sin(ang) * back
				return [Vector3(sx, float(animals.ground_height.call(sx, sz)), sz), Vector3(x, at.y, z)]

		r += 2.5

	return []


# A tame animal gets thirsty (thirst_s) and drinks at water within drink_m of where it is (Dave: "at the nearest source unless its further
# away than say 10m. but if they get close to water and are thirsty they should stray to the water and drink until full").
func _drink_step(a: Dictionary, dt: float) -> bool:
	a["thirst"] = float(a.get("thirst", 0.0)) + dt

	if float(a["thirst"]) < float(cfg.get("thirst_s", 1800.0)):
		return false

	if not a.has("tame_drink"):
		if float(a.get("drink_look_s", 0.0)) > 0.0:
			a["drink_look_s"] = float(a["drink_look_s"]) - dt
			return false

		a["drink_look_s"] = 10.0
		var found: Array = _water_near(a["pos"])

		if found.is_empty():
			return false   # no water within drink_m: it stays thirsty and looks again as it goes

		a["tame_drink"] = [found[0], found[1], 0.0]

	var spot: Vector3 = a["tame_drink"][0]

	if Vector2(spot.x - a["pos"].x, spot.z - a["pos"].z).length() > 1.0:
		var s: Dictionary = animals.walk_step(a["pos"], spot, float(animals.species_def(a["sp"]).get("walk_mps", 1.3)), dt, animals.ground_height, animals.blocked, 0.8, a["heading"], animals.crossing)

		if s["moved"]:
			animals.plan(a, spot)
			a["pos"] = s["pos"]
			a["heading"] = s["heading"]
			a["state"] = animals.HOP
			return true

	var water: Vector3 = a["tame_drink"][1]
	a["state"] = animals.GRAZE
	a["drinking"] = true   # drawn drinking (_wire_state)
	a["heading"] = atan2(water.z - a["pos"].z, water.x - a["pos"].x)
	a["tame_drink"][2] = float(a["tame_drink"][2]) + dt

	if float(a["tame_drink"][2]) >= float(cfg.get("drink_s", 20.0)):
		a.erase("tame_drink")
		a.erase("drinking")
		a["thirst"] = 0.0   # drunk its fill

	return true


# The first item number in `peer`'s pack that kind `sp` eats, 0 none.
func _pack_food(peer: int, sp: String) -> int:
	var inv = host.inventory_of(peer)

	if inv == null:
		return 0

	for i in inv.slot_count:
		if int(inv.numbers[i]) != 0 and int(inv.counts[i]) > 0 and is_food(sp, str(host.table.id_of(int(inv.numbers[i])))):
			return int(inv.numbers[i])

	return 0


# Hungry: no food for it in its bowl and not fed by hand today (Dave 10 Dec 2026: "it should start become restless and not listening").
func hungry(a: Dictionary) -> bool:
	if not a.has("tame_bowl") or int(state(int(a["tame_bowl"]))["tame"].get(str(a["sp"]), {}).get("fed_day", -1)) == _today():
		return false

	var box = _box(host._items.get(int(a["tame_bowl"]), {}))
	return box != null and _food_slot(box, str(a["sp"])) < 0


# Hungry, it goes to an owner near who carries food it eats and stands by them (Dave: "if the owner has food they should come up to the
# owner and stand there annoyingly"). True while it does.
func _beg_step(a: Dictionary, dt: float) -> bool:
	a["beg_look_s"] = float(a.get("beg_look_s", 0.0)) - dt

	if float(a["beg_look_s"]) <= 0.0:
		a["beg_look_s"] = 5.0
		a.erase("beg_peer")

		for peer in host._peer_key:
			var p: Vector3 = host._peer_pos.get(peer, Vector3.INF)

			if p != Vector3.INF and is_owner(a, str(host._peer_key[peer])) and Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length() <= float(cfg.get("beg_m", 45.0)) and _pack_food(int(peer), str(a["sp"])) != 0:
				a["beg_peer"] = int(peer)
				break

	if not a.has("beg_peer"):
		return false

	var to: Vector3 = host._peer_pos.get(int(a["beg_peer"]), a["pos"])
	return _walk_to(a, Vector3(to.x, a["pos"].y, to.z), 2.0, dt, false) or _stand(a)


# Its owner's foe (Attack my target, or one that hurt its owner under a defensive or aggressive posture): it runs at it and bites every
# fight_hit_s. Gone, dead, or far from its owner, and it stops.
func _fight_step(a: Dictionary, dt: float) -> bool:
	var tid: int = int(a["attack_id"])
	var foe: Dictionary = animals.animals.get(tid, {})
	var owner: int = _peer_owner(a)
	var op: Vector3 = host._peer_pos.get(owner, a["pos"])

	if foe.is_empty() or float(foe.get("hp", 1.0)) <= 0.0 or Vector2(op.x - a["pos"].x, op.z - a["pos"].z).length() > float(cfg.get("fight_lost_m", 60.0)):
		a.erase("attack_id")
		return false

	var reach: float = float(cfg.get("fight_reach_m", 2.0))

	if _walk_to(a, foe["pos"], reach, dt, true):
		return true

	if Vector2(foe["pos"].x - a["pos"].x, foe["pos"].z - a["pos"].z).length() > reach + 0.5:
		a.erase("attack_id")   # it cannot get to it (water, a wall): it gives up, no bite from afar
		return false

	a["state"] = animals.GRAZE
	a["heading"] = atan2(foe["pos"].z - a["pos"].z, foe["pos"].x - a["pos"].x)
	a["bite_s"] = float(a.get("bite_s", 0.0)) - dt

	if float(a["bite_s"]) <= 0.0:
		a["bite_s"] = float(cfg.get("fight_hit_s", 1.2))
		var def: Dictionary = animals.species_def(str(a["sp"]))
		animals.damage(tid, float(def.get("defend", {}).get("damage", cfg.get("fight_damage", 10.0))), -1, "bite")

	return true


func _walk_to(a: Dictionary, to: Vector3, near_m: float, dt: float, fast: bool) -> bool:
	if Vector2(to.x - a["pos"].x, to.z - a["pos"].z).length() <= near_m:
		return false

	var def: Dictionary = animals.species_def(a["sp"])
	var speed: float = maxf(float(def.get("lope_mps", 0.0)), float(def.get("walk_mps", 1.3)) * 2.5) if fast else float(def.get("walk_mps", 1.3))
	animals.plan(a, to)
	var s: Dictionary = animals.walk_step(a["pos"], to, speed, dt, animals.ground_height, animals.blocked, near_m, a["heading"], animals.crossing)

	if not s["moved"]:
		return false

	a["pos"] = s["pos"]
	a["heading"] = s["heading"]
	a["state"] = animals.HOP
	return true


func _stand(a: Dictionary) -> bool:
	a["state"] = animals.GRAZE
	return true


# An animal hurt `peer` (server_big_game _land): each tame one of theirs near, defensive or aggressive and not hungry, goes for it (Dave:
# "defend me").
func owner_hurt(peer: int, foe_id: int) -> void:
	if animals == null or host == null:
		return

	var key: String = host.key_of(peer)
	var p: Vector3 = host._peer_pos.get(peer, Vector3.INF)

	for aid in animals.animals:
		var a: Dictionary = animals.animals[aid]

		if int(aid) == foe_id or not a.has("tame_bowl") or not is_owner(a, key) or hungry(a) or p == Vector3.INF:
			continue

		if posture_of(a) != "passive" and Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length() <= float(cfg.get("defend_m", 40.0)):
			a["attack_id"] = foe_id


func posture_of(a: Dictionary) -> String:
	if not a.has("tame_bowl"):
		return "passive"

	return str(state(int(a["tame_bowl"]))["tame"].get(str(a["sp"]), {}).get("posture", "passive"))


# Aggressive and following: an aggressive wild animal within guard_m of its owner is gone for before it strikes (once a second, tick).
func _guard(id: int) -> void:
	for sp in kept.get(id, {}):
		var a: Dictionary = animals.animals.get(int(kept[id][sp]), {})

		if a.is_empty() or a.has("attack_id") or posture_of(a) != "aggressive" or not a.has("order_peer") or hungry(a):
			continue

		var p: Vector3 = host._peer_pos.get(int(a["order_peer"]), Vector3.INF)

		if p == Vector3.INF:
			continue

		for oid in animals.animals:
			var o: Dictionary = animals.animals[oid]

			if str(o.get("temper", "")) == "aggressive" and wild(o) and Vector2(o["pos"].x - p.x, o["pos"].z - p.z).length() <= float(cfg.get("guard_m", 15.0)):
				a["attack_id"] = int(oid)
				break


# A player's connection left: its "Attack my target" mark goes (a new connection has a new peer id).
func forget_peer(peer: int) -> void:
	last_hit.erase(peer)
