extends RefCounted

# Roving goblin bands (Dave 6 Dec 2026, docs/design/categories/FANTASY_CREATURES.md "Roving goblin bands"; R-ANIMAL-GOBLIN-RAIDERS):
# "roving bands of bad goblins ... raid smaller towns or travelers at night. They don't like the light and they won't come into the
# firelight zones but they will be mischievous anywhere the light doesnt reach. They will be really quiet until they attack then they
# will be noisy and disruptive, jumping around like little monkeys ... If you kill a couple the rest will lose heart and run away. Often
# if you just damage them the individual will probably hiss and flee screaming into the night. They are cowards one on one but in packs
# they get a little braver. the more in the pack the braver they are." Coordinator picks (6 Dec 2026): a band may raid a player's own
# camp too, never steps into firelight, and harasses and steals rather than kills (R-CORE-NO-DEATH: a blow never takes a player below
# the wolves' maim floor).
#
# A band goblin is an ordinary goblin record (species goblin: health, blood, carcass and sounds rows are shared) carrying "pack" (a
# NEGATIVE band id, so never a wolf pack's) and "raider". Like a pack wolf, the per-animal tick leaves it alone and this brain moves it.
# It is sent as look number LOOK_NUM, which the client draws from the goblin_raider row (models.json: shorter, greener, dirtier).
# Pure server code: reads the players, fires, blows and notices through the wolves' wiring, and stealing through the den goblins'.
#
# Home dens (Dave 12 Dec 2026, "they show up and run around making noise ... do they have a camp in the day where do they go"; he said yes
# to the coordinator's proposal): each band lives in a den, a goblin cave mouth (lair_mouths) den_m from the player, or else the highest
# hillside spot found there. By day they are inside it. At night they walk out from it to their player, and go back with what they took;
# the loot lies at the den, so a player can track them and take it back. A band killed or routed leaves its den quiet for quiet_s. A
# player is raided only some nights (raid_chance a check, raid_gap_s between). Dens are kept in memory only (shortcut: a server restart
# forgets them; loot piles are world items and stay).

const GRAZE := 0
const HOP := 1
const FLEE := 2
const ALERT := 3
const STALK := 6
const ATTACK := 7
const WARN := 10   # the warn pose: jabbing (silent since Dave 12 Dec 2026: "they should just sound like quiet foot steps")
const SNEAK := 13
const LOOK_NUM := 80   # animal_view.gd KIND_OF_SPECIES 80: goblin_raider (54-79 are the fantasy creatures' numbers, PR #2337)

var host                          # ServerAnimals
var on_raid: Callable             # (band centre Vector3, target peer) when a band breaks cover and raids: how NPCs react (the skill trainers' thread wires it; may be unset)
var bands: Dictionary = {}        # band id (negative) -> {id, ids, target peer, phase, timer, kills, lunge_t, steal_t, hop_t, angle, den key}
var dens: Dictionary = {}         # den key ("x,z" of a cave mouth, as ServerAnimals' lair keys, or "hill:x,z") -> {pos, quiet_until (_clock), band}
var _next: int = -1
var _check_acc: float = 0.0
var _clock: float = 0.0
var _last_raid: Dictionary = {}   # character key -> _clock when a band last came for them (by character: a reconnect gets a new peer id and must not bring the next band sooner)
var town_targets: Callable        # () -> [{id, pos (the founding stone), funds}]: the towns a band may raid (ServerTown.raid_targets; may be unset)
var town_raid_end: Callable       # (town id, "won" or "lost", band size, where the band broke, its den): a town raid is over (ServerTown.raid_end)
var _last_town_raid: Dictionary = {}   # town id -> _clock when a band last came for it


func cfgr() -> Dictionary:
	return host.cfg.get("raiders", {})


func _infos() -> Array:
	return host.wolves.player_info.call() if host.wolves != null and host.wolves.player_info.is_valid() else []


# Night as the goblins keep it (their "active" row: 1 at night, 0.5 at dusk, 0 by day).
func night() -> bool:
	if not host.hour_now.is_valid():
		return false   # no game clock (tests and tools): never night, so no band comes uninvited

	return host.activity_chance(host.species_def("goblin")) >= float(cfgr().get("night_from", 0.9))


func lit(p: Vector3, infos: Array) -> bool:
	return host.wolves != null and host.wolves.lit(p.x, p.z, infos)


func tick(delta: float) -> void:
	_clock += delta

	if cfgr().is_empty():
		return

	var infos: Array = _infos()
	_check_acc += delta

	if _check_acc >= float(cfgr().get("check_s", 60.0)):
		_check_acc = 0.0
		_maybe_band(infos)

	for bid in bands.keys():
		if bands.has(bid):
			_think(bands[bid], delta, infos)


# --- a band comes ---

# Once a check at night: each player not raided within raid_gap_s, with no band already near, draws raid_chance; a band of band_size
# goblins is put down spawn_m from them, out of every player's view, outside every light.
func _maybe_band(infos: Array) -> void:
	var r: Dictionary = cfgr()

	if not night() or bands.size() >= int(r.get("max_bands", 2)):
		return

	var feet: Array = infos.map(func(i): return i["pos"])

	for info in infos:
		var peer: int = int(info["peer"])

		if not raid_due(info, float(r.get("raid_gap_s", 1800.0))) or _band_near(info["pos"], float(r.get("apart_m", 400.0))):
			continue

		if host.rng.randf() >= float(r.get("raid_chance", 0.15)):   # luck-exempt: whether a band comes tonight, not a player outcome
			continue

		var key: String = den_for(info["pos"])

		if key == "":
			continue

		var at: Vector3 = dens[key]["pos"]

		if lit(at, infos) or host.in_any_view(at, "goblin", feet):
			continue   # someone is at the den or watching it: not tonight from there

		if spawn_band(at.x, at.z, peer, 0, key) != 0:
			note_raid(info)
			return

	_maybe_town_band(infos)


# Goblin raids on the town (TODO.md G4; Dave 22 Dec 2026: "start on the new fun stuff ... you make all decisions for me"): at night a town
# whose funds hold town_raid.wealth_min, with a player within near_m of its stone, draws raid_chance a check (raid_gap_s between); the band
# is band_size[0] + funds / wealth_per_goblin strong, at most band_max. It comes out of a den as for a player (den_for) and goes for an
# unlit spot by the town (_town_info). Thread picks, open to Dave.
func _maybe_town_band(infos: Array) -> void:
	var trc: Dictionary = cfgr().get("town_raid", {})

	if trc.is_empty() or not town_targets.is_valid():
		return

	var feet: Array = infos.map(func(i): return i["pos"])

	for town in town_targets.call():
		var id: String = str(town["id"])
		var pos: Vector3 = town["pos"]
		var funds: int = int(town.get("funds", 0))

		if funds < int(trc.get("wealth_min", 600)) or _clock - float(_last_town_raid.get(id, -1.0e9)) < float(trc.get("raid_gap_s", 7200.0)):
			continue

		if not _player_near(pos, float(trc.get("near_m", 120.0)), infos) or _band_near(pos, float(cfgr().get("apart_m", 400.0))):
			continue

		if host.rng.randf() >= float(trc.get("raid_chance", 0.05)):   # luck-exempt: whether a band comes for the town tonight, not a player outcome
			continue

		var key: String = den_for(pos)

		if key == "":
			continue

		var at: Vector3 = dens[key]["pos"]

		if lit(at, infos) or host.in_any_view(at, "goblin", feet):
			continue

		var span: Array = cfgr().get("band_size", [3, 7])
		var n: int = mini(int(span[0]) + floori(float(funds) / maxf(float(trc.get("wealth_per_goblin", 400.0)), 1.0)), int(trc.get("band_max", 10)))
		var bid: int = spawn_band(at.x, at.z, 0, n, key)

		if bid != 0:
			_last_town_raid[id] = _clock
			bands[bid]["town"] = id
			bands[bid]["town_pos"] = pos
			bands[bid]["size"] = bands[bid]["ids"].size()
			bands[bid]["wall"] = town.get("wall", {})   # the town wall (town_walls.gd raid_info): {} with none
			print("raiders: the band goes for the town %s (funds %d)" % [id, funds])
			return


func _player_near(p: Vector3, m: float, infos: Array) -> bool:
	for info in infos:
		if _flat(info["pos"], p) <= m:
			return true

	return false


# What a town band goes for: the first spot out from the town's stone toward its den that no light reaches (the town fire lights the stone,
# and a band never steps into a light), or an unlit player within take_player_m of that spot (so the blows land on a defender). {} when no
# player is within near_m of the town any more: the band calls the raid off.
func _town_info(band: Dictionary, infos: Array) -> Dictionary:
	var trc: Dictionary = cfgr().get("town_raid", {})
	var stone: Vector3 = band["town_pos"]

	if not _player_near(stone, float(trc.get("near_m", 120.0)), infos):
		return {}

	if float(band.get("aim_t", 0.0)) <= _clock:   # the spot again every aim_s (a fire lit or put out)
		band["aim_t"] = _clock + float(trc.get("aim_s", 5.0))
		var den: Vector3 = dens.get(str(band.get("den", "")), {}).get("pos", stone + Vector3(1.0, 0.0, 0.0))
		var out: Vector2 = Vector2(den.x - stone.x, den.z - stone.z)
		out = out.normalized() if out.length() > 0.1 else Vector2.RIGHT
		var d: float = _light_edge(stone) + float(cfgr().get("ring_m", 3.0))
		var aim: Vector3 = stone + Vector3(out.x, 0.0, out.y) * d

		for _k in 10:
			if not lit(aim, infos):
				break

			d += 3.0
			aim = stone + Vector3(out.x, 0.0, out.y) * d

		band["aim"] = aim

	var spot: Vector3 = band.get("aim", stone)
	var wall: Dictionary = band.get("wall", {})
	var walled: bool = not wall.is_empty() and not bool(band.get("got_in", false))

	if walled:
		spot = _gate_aim(band, spot)

	var best: Dictionary = {}

	for info in infos:
		if walled and _inside(wall, info["pos"]):
			continue   # behind the wall: out of their reach (the gate takes the blows)

		if _flat(info["pos"], spot) <= float(trc.get("take_player_m", 25.0)) and not lit(info["pos"], infos) and (best.is_empty() or _flat(info["pos"], spot) < _flat(best["pos"], spot)):
			best = info

	return best if not best.is_empty() else {"peer": 0, "pos": spot}


# The town wall (TODO.md G4 slice 2, town_walls.gd): a band outside it goes for the gate nearest its den. Open: through it, to the spot
# inside. Shut: its outer face, which it batters (_raid_step, band "gate"). No gate left standing: the spot inside.
func _gate_aim(band: Dictionary, inside_spot: Vector3) -> Vector3:
	var wall: Dictionary = band["wall"]
	var gs: Array = (wall["gates"] as Callable).call() if wall.get("gates") is Callable and (wall["gates"] as Callable).is_valid() else []
	var den: Vector3 = dens.get(str(band.get("den", "")), {}).get("pos", band["town_pos"])
	var best: Dictionary = {}

	for g in gs:
		if best.is_empty() or _flat(g["pos"], den) < _flat(best["pos"], den):
			best = g

	band.erase("gate")

	if best.is_empty():
		return inside_spot

	if not bool(best["shut"]):
		return best["pos"] - Vector3(best["out"].x, 0.0, best["out"].y) * 2.5   # open: just inside it, through, then they are in (got_in)

	band["gate"] = int(best["id"])
	return best["pos"] + Vector3(best["out"].x, 0.0, best["out"].y) * 1.0


func _inside(wall: Dictionary, p: Vector3) -> bool:
	return not wall.is_empty() and _flat(p, wall["c"]) < float(wall["r"])


# A goblin inside the town wall on its way out: to the nearest open gate, through it and on; a shut one it batters open (a player shut it
# behind them). Any other goal as it was.
func _out_gate(m: Dictionary, goal: Vector3) -> Vector3:
	var band: Dictionary = bands.get(int(m.get("pack", 0)), {})
	var wall: Dictionary = band.get("wall", {})

	if wall.is_empty():
		return goal

	var d: float = _flat(m["pos"], wall["c"])

	if bool(m.get("gone_out", false)) or not bool(band.get("got_in", false)) or not (wall.get("gates") is Callable) or not (wall["gates"] as Callable).is_valid() \
			or d >= float(wall["r"]) + 2.5 or (d >= float(wall["r"]) and not m.has("in_wall")):
		if m.has("in_wall") and d >= float(wall["r"]) + 2.5:
			m["gone_out"] = true   # out past the wall: home from here

		return _round_wall(wall, m["pos"], goal) if d >= float(wall["r"]) else goal

	m["in_wall"] = true   # inside, or in the gateway on its way out

	var near: Dictionary = {}

	for g in (wall["gates"] as Callable).call():
		if near.is_empty() or (bool(near["shut"]) and not bool(g["shut"])) or (bool(near["shut"]) == bool(g["shut"]) and _flat(g["pos"], m["pos"]) < _flat(near["pos"], m["pos"])):
			near = g

	if near.is_empty():
		return goal

	var out: Vector3 = Vector3(near["out"].x, 0.0, near["out"].y)

	if bool(near["shut"]) and _flat(near["pos"], m["pos"]) <= 1.6 and wall.get("hit") is Callable and _clock >= float(band.get("bash_t", 0.0)):
		band["bash_t"] = _clock + float(cfgr().get("lunge_every_s", 1.6))   # one blow a lunge's time, as from outside
		(wall["hit"] as Callable).call(int(near["id"]))

	if _flat(near["pos"], m["pos"]) > 3.0:
		return near["pos"] - out * 1.0   # to the gate's inner face

	return near["pos"] + out * 4.0   # through it


# Outside a town wall on the way home: a den on the far side is reached round the wall, not through it (back in at the open gate).
func _round_wall(wall: Dictionary, p: Vector3, goal: Vector3) -> Vector3:
	var c: Vector3 = wall["c"]
	var r: float = float(wall["r"]) + 4.0
	var a: Vector2 = Vector2(p.x - c.x, p.z - c.z)
	var to: Vector2 = Vector2(goal.x - p.x, goal.z - p.z)

	if Geometry2D.get_closest_point_to_segment(Vector2.ZERO, a, a + to).length() > r - 2.0:
		return goal   # its way home does not cross the town

	var turn: float = clampf(wrapf(Vector2(goal.x - c.x, goal.z - c.z).angle() - a.angle(), -PI, PI), -0.5, 0.5)
	var at: Vector2 = Vector2.from_angle(a.angle() + turn) * maxf(r, a.length())
	return Vector3(c.x + at.x, goal.y, c.z + at.y)


# A town raid is over (the band all gone): nothing when it never broke cover; won when it was routed or at least half of it was killed or
# hurt; held when the town has a wall and no goblin got inside it (town_walls.gd: no loss, no loot); lost otherwise (it raided and went
# home with its strength). ServerTown pays the loot or takes the loss (town_raid_end).
func _town_end(band: Dictionary) -> void:
	if not bool(band.get("raided", false)) or not town_raid_end.is_valid():
		return

	var n: int = maxi(int(band.get("size", 1)), 1)
	var won: bool = str(band["phase"]) == "rout" or bool(band.get("routed", false)) or int(band["kills"]) + int(band.get("hurt", 0)) >= ceili(float(n) * 0.5)
	var den: Vector3 = dens.get(str(band.get("den", "")), {}).get("pos", band.get("broke_at", band["town_pos"]))
	var held: bool = not (band.get("wall", {}) as Dictionary).is_empty() and not bool(band.get("got_in", false))
	town_raid_end.call(str(band["town"]), "won" if won else ("held" if held else "lost"), n, band.get("broke_at", band["town_pos"]), den)


# The den a band comes out of for a player at `p`: a free den already known den_m from them, else the nearest free goblin cave mouth there
# (no wild goblin group within den_claim_m), else a new one on the highest of a few hillside spots. "" when every one there is quiet.
func den_for(p: Vector3) -> String:
	var r: Dictionary = cfgr()
	var span: Array = r.get("den_m", [180.0, 280.0])
	var best: String = ""
	var best_d: float = INF
	var quiet_near: bool = false

	for key in dens:
		var d: float = _flat(dens[key]["pos"], p)

		if d < float(span[0]) or d > float(span[1]):
			continue

		if not _den_free(key):
			quiet_near = true
			continue

		if d < best_d:
			best_d = d
			best = key

	if best != "":
		return best

	if host.lair_mouths.is_valid():
		for mouth in host.lair_mouths.call(p.x, p.z):
			var m: Vector2 = mouth
			var key: String = "%d,%d" % [int(m.x), int(m.y)]
			var d: float = Vector2(m.x - p.x, m.y - p.z).length()

			if d < float(span[0]) or d > float(span[1]) or dens.has(key) or host.no_spawn_at(m.x, m.y) or _wild_goblins_at(m, float(r.get("den_claim_m", 40.0))):
				continue

			if d < best_d:
				best_d = d
				best = key

		if best != "":
			var mp: PackedStringArray = best.split(",")
			_add_den(best, Vector3(float(mp[0]), _ground(float(mp[0]), float(mp[1])), float(mp[1])))
			return best

	if quiet_near:
		return ""   # its den is quiet after a band was beaten: no new den takes its place at once

	# No cave there: the highest of a few hillside spots, out of the way.
	var top: Vector3 = Vector3.INF

	for _try in 12:
		var ang: float = host.rng.randf() * TAU   # luck-exempt: where a den is
		var d: float = host.rng.randf_range(float(span[0]), float(span[1]))   # luck-exempt: how far out a den is
		var at: Vector3 = p + Vector3(cos(ang), 0.0, sin(ang)) * d
		at.y = _ground(at.x, at.z)

		if is_nan(at.y) or host.no_spawn_at(at.x, at.z) or (host.blocked.is_valid() and bool(host.blocked.call(at.x, at.z))):
			continue

		if top == Vector3.INF or at.y > top.y:
			top = at

	if top == Vector3.INF:
		return ""

	var hill: String = "hill:%d,%d" % [int(top.x), int(top.z)]
	_add_den(hill, top)
	return hill


func _add_den(key: String, at: Vector3) -> void:
	if dens.size() >= 64:   # a long-running server: forget the oldest den that is neither quiet nor in use
		for old in dens.keys():
			if _den_free(old):
				dens.erase(old)
				break

	dens[key] = {"pos": at, "quiet_until": -1.0, "band": 0}


func _den_free(key: String) -> bool:
	var den: Dictionary = dens[key]
	return _clock >= float(den["quiet_until"]) and not bands.has(int(den["band"]))


# A cave mouth a raider den holds (ServerAnimals' lair key "x,z"): no wild goblin group is made there while a band is out of it or it is
# quiet after a beaten band. A free den gives the mouth back, so a wild group can come back to it.
func holds(key: String) -> bool:
	return dens.has(key) and not _den_free(key)


func _wild_goblins_at(m: Vector2, claim_m: float) -> bool:
	for id in host.animals:
		var o: Dictionary = host.animals[id]

		if str(o["sp"]) == "goblin" and not o.has("raider") and (str(o.get("lair", "")) == "%d,%d" % [int(m.x), int(m.y)] or Vector2(o["pos"].x - m.x, o["pos"].z - m.y).length() <= claim_m):   # its group, even out ranging
			return true

	return false


func _ground(x: float, z: float) -> float:
	return float(host.ground_height.call(x, z)) if host.ground_height.is_valid() else 0.0


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _band_near(p: Vector3, m: float) -> bool:
	for bid in bands:
		for m_rec in _members(bands[bid]):
			if Vector2(m_rec["pos"].x - p.x, m_rec["pos"].z - p.z).length() < m:
				return true

	return false


# Admin and tests too: a band at (x, z) coming for player `target`, out of den `den_key` (none: (x, z) becomes its den). Returns the band id (negative) or 0.
func spawn_band(x: float, z: float, target: int, count: int = 0, den_key: String = "") -> int:
	var r: Dictionary = cfgr()

	if den_key == "" or not dens.has(den_key):
		den_key = "at:%d,%d" % [int(x), int(z)]
		_add_den(den_key, Vector3(x, _ground(x, z), z))

	var span: Array = r.get("band_size", [3, 7])
	var n: int = count if count > 0 else host.rng.randi_range(int(span[0]), int(span[1]))   # luck-exempt: how many in a band
	var bid: int = _next
	_next -= 1
	var band: Dictionary = {"id": bid, "ids": [], "target": target, "phase": "out", "timer": float(r.get("out_s", 600.0)), "kills": 0,
		"lunge_t": 0.0, "steal_t": 0.0, "hop_t": 0.0, "angle": host.rng.randf() * TAU, "den": den_key}   # luck-exempt: which side they circle from
	var den_at: Vector3 = dens[den_key]["pos"]

	for k in n:
		var ang: float = TAU * float(k) / float(n)
		var id: int = host.spawn("goblin", x + cos(ang) * 2.5, z + sin(ang) * 2.5)

		if id == 0:
			continue

		var a: Dictionary = host.animals[id]
		a["pack"] = bid
		a["raider"] = true
		a["num"] = LOOK_NUM
		a["hp"] = float(r.get("health", 18.0))
		a["state"] = SNEAK
		a["den"] = den_at    # what it carries off ends up there (ServerGoblins.stash, _maybe_gone)
		a["home"] = den_at
		band["ids"].append(id)

	if band["ids"].is_empty():
		return 0

	bands[bid] = band
	dens[den_key]["band"] = bid
	print("raiders: a band of %d roving goblins at %.0f,%.0f for player %d" % [band["ids"].size(), x, z, target])
	return bid


# --- hits ---

# A hurt band goblin flees into the night (silently: Dave 12 Dec 2026, footsteps only);
# it is out of the band for good. What it carried it dropped already (ServerAnimals.damage).
func on_hit(a: Dictionary) -> void:
	var bid: int = int(a.get("pack", 0))

	if bands.has(bid) and not bool(a.get("fleeing", false)):
		bands[bid]["hurt"] = int(bands[bid].get("hurt", 0)) + 1   # a town raid's outcome counts them (_town_end)
		_credit(bands[bid], int(a.get("hurt_by", -1)), false)

	a["fleeing"] = true
	a["state"] = FLEE


# A killed band goblin: kill_break of them and the rest lose heart and run. `peer` killed it (-1: the one who hurt it before, if any).
func on_death(_id: int, a: Dictionary, peer: int = -1) -> void:
	var bid: int = int(a.get("pack", 0))

	if not bands.has(bid):
		return

	var band: Dictionary = bands[bid]
	band["kills"] = int(band["kills"]) + 1
	_credit(band, peer if peer >= 0 else int(a.get("hurt_by", -1)), true)

	if bool(a.get("fleeing", false)):
		band["hurt"] = maxi(int(band.get("hurt", 0)) - 1, 0)   # hurt, then killed: counted once (_town_end)

	if int(band["kills"]) >= int(cfgr().get("kill_break", 2)) and str(band["phase"]) != "rout":
		_rout(band)


# Defend the town (town_walls.gd raid_info "credit"): a player who hurt or killed a goblin of a band at a walled town gets the points.
func _credit(band: Dictionary, peer: int, kill: bool) -> void:
	var wall: Dictionary = band.get("wall", {})

	if peer >= 0 and wall.get("credit") is Callable and (wall["credit"] as Callable).is_valid():
		(wall["credit"] as Callable).call(peer, kill)


func _rout(band: Dictionary) -> void:
	band["phase"] = "rout"
	band["routed"] = true
	_quiet(band)

	for m in _members(band):
		m["fleeing"] = true
		m["state"] = FLEE


# A beaten band's den stays quiet for quiet_s (Dave 12 Dec 2026: kill a band, and that den stays quiet for some nights).
func _quiet(band: Dictionary) -> void:
	var key: String = str(band.get("den", ""))

	if dens.has(key):
		dens[key]["quiet_until"] = _clock + float(cfgr().get("quiet_s", 10800.0))


# --- the band brain ---

func _members(band: Dictionary) -> Array:
	var out: Array = []

	for id in band["ids"]:
		if host.animals.has(id):
			out.append(host.animals[id])

	return out


func _info_of(infos: Array, peer: int) -> Dictionary:
	for info in infos:
		if int(info["peer"]) == peer:
			return info

	return {}


# Courage: the more in the band still standing with it, the braver. Under brave_at they never close in; they skulk and steal.
func brave(band: Dictionary) -> bool:
	var n: int = 0

	for m in _members(band):
		n += 0 if bool(m.get("fleeing", false)) else 1

	return n >= int(cfgr().get("brave_at", 3))


func _think(band: Dictionary, dt: float, infos: Array) -> void:
	var members: Array = _members(band)
	band["ids"] = members.map(func(m): return int(m["id"]))

	if members.is_empty():
		if band["phase"] != "leave" or int(band["kills"]) > 0:
			_quiet(band)   # all killed or run off hurt (a band that only went home is not beaten)

		if band.has("town"):
			_town_end(band)   # once, here: the band is gone

		bands.erase(band["id"])
		return

	var r: Dictionary = cfgr()
	var info: Dictionary = _town_info(band, infos) if band.has("town") else _info_of(infos, int(band["target"]))
	var feet: Array = infos.map(func(i): return i["pos"])
	var now_ms: int = SimTime.msec()
	band["timer"] = float(band["timer"]) - dt

	if band["phase"] != "rout" and (info.is_empty() or not night() or float(band["timer"]) <= 0.0):
		band["phase"] = "leave"

	# On the way out from the den: a quiet walk until creep_m from the player, then the creep.
	if band["phase"] == "out" and not info.is_empty() and _flat(_centre(members), info["pos"]) <= float(r.get("creep_m", 70.0)):
		_set_phase(band, "creep", float(r.get("creep_s", 240.0)))

	var p: Vector3 = info["pos"] if not info.is_empty() else band.get("town_pos", members[0]["pos"])   # no target: they run from where it was (a town's stone), home
	var active: Array = members.filter(func(m): return not bool(m.get("fleeing", false)))

	if not (band.get("wall", {}) as Dictionary).is_empty() and not bool(band.get("got_in", false)) and active.any(func(m): return _inside(band["wall"], m["pos"])):
		band["got_in"] = true   # inside the town wall: the raid goes on as at an open town
		band["aim_t"] = 0.0

	if band["phase"] in ["creep", "raid", "skulk", "jeer"] and not active.is_empty():
		var c: Vector3 = _centre(active)
		var near: bool = Vector2(c.x - p.x, c.z - p.z).length() <= float(r.get("strike_m", 14.0))

		if lit(p, infos):
			if band["phase"] != "jeer" and (near or band["phase"] == "raid"):
				_set_phase(band, "jeer", float(r.get("jeer_s", 40.0)))   # the target stands in the light: they hold at its edge and jeer
		elif band["phase"] == "creep" and near:
			_set_phase(band, "raid" if brave(band) else "skulk", float(r.get("raid_s", 60.0)))
		elif band["phase"] == "jeer" and brave(band):
			_set_phase(band, "raid", float(r.get("raid_s", 60.0)))   # out of the light again
		elif band["phase"] == "raid" and not brave(band):
			_set_phase(band, "skulk", float(r.get("skulk_s", 40.0)))

	band["hop_t"] = float(band["hop_t"]) - dt

	if float(band["hop_t"]) <= 0.0:
		band["hop_t"] = host.rng.randf_range(1.5, 3.0)   # luck-exempt: when the ring drifts (slow, so every screen draws them where the server has them)
		var turn: float = float(r.get("drift_rad", 0.35))
		band["angle"] = float(band["angle"]) + host.rng.randf_range(-turn, turn)   # luck-exempt: which way the ring drifts

	_steal(band, active, p, dt, infos)

	for k in members.size():
		var m: Dictionary = members[k]

		if bool(m.get("fleeing", false)) or band["phase"] in ["leave", "rout"]:
			m.erase("steal_at")
			m.erase("lunge")
			m.erase("wind")
			m.erase("linger")
			_flee(m, band["town_pos"] if not (band.get("wall", {}) as Dictionary).is_empty() else p, dt, infos, feet)   # at a town wall: away from the town, not into it from its gate
			host.wolves.pace(m, now_ms)
			continue

		if m.has("steal_at") and _step_steal(m, dt, infos):
			host.wolves.pace(m, now_ms)
			continue

		if str(band["phase"]) != "raid":
			m.erase("wind")   # a wind-up does not carry over to the next raid

		match str(band["phase"]):
			"out":
				m["state"] = SNEAK   # a quiet walk in a little herd
				_walk(m, _ring(band, k, members.size(), p, float(r.get("creep_m", 70.0)) * 0.5), float(r.get("travel_mps", 2.5)), dt, infos)
			"creep":
				m["state"] = SNEAK   # silent: the creep pose has no call
				_walk(m, _ring(band, k, members.size(), p, float(r.get("hold_m", 8.0))), float(r.get("sneak_mps", 1.4)), dt, infos)
			"raid":
				_raid_step(band, m, k, members.size(), info, dt, infos)
			"skulk":
				m["state"] = STALK
				_walk(m, _ring(band, k, members.size(), p, float(r.get("skulk_m", 18.0))), float(r.get("run_mps", 4.5)), dt, infos)
			"jeer":
				m["state"] = WARN if (k + int(_clock * 2.0)) % 3 == 0 else STALK   # jabbing at the light's edge
				_walk(m, _ring(band, k, members.size(), p, _light_edge(p)), float(r.get("run_mps", 4.5)), dt, infos)

		host.wolves.pace(m, now_ms)



func _set_phase(band: Dictionary, phase: String, s: float) -> void:
	band["phase"] = phase
	band["timer"] = s

	if band.has("town") and phase in ["raid", "jeer", "skulk"]:
		band["timer"] = maxf(s, float(cfgr().get("town_raid", {}).get("hold_s", 180.0)))   # a town takes longer to rob: time for the guards and players to come

	if phase == "raid" or (phase == "jeer" and band.has("town")):   # at a town the jeering at the light's edge raises the alarm too
		var ms: Array = _members(band)

		if not ms.is_empty():
			band["raided"] = true
			band["broke_at"] = _centre(ms)

			if on_raid.is_valid():
				on_raid.call(band["broke_at"], int(band["target"]))


# One raid step: the band circles the target, jumping about; one at a time lunges in for a blow and springs back.
func _raid_step(band: Dictionary, m: Dictionary, k: int, n: int, info: Dictionary, dt: float, infos: Array) -> void:
	var r: Dictionary = cfgr()

	if info.is_empty():
		return

	var p: Vector3 = info["pos"]
	band["lunge_t"] = float(band["lunge_t"]) - dt / float(maxi(n, 1))

	if not m.has("lunge") and float(band["lunge_t"]) <= 0.0:
		m["lunge"] = true
		band["lunge_t"] = float(r.get("lunge_every_s", 1.6))

	# After its blow it stands in close a moment, face to face (Dave 12 Dec 2026: only every 4th swing hit them; a goblin in reach only for
	# the instant of its blow was drawn there on the player's screen after the server had it springing back), then goes back to its place.
	if float(m.get("linger", 0.0)) > 0.0:
		m["linger"] = float(m["linger"]) - dt
		m["state"] = STALK
		m["moving"] = false
		m["heading"] = atan2(p.z - m["pos"].z, p.x - m["pos"].x)

		if float(m["linger"]) <= 0.0:
			m.erase("linger")
			m.erase("lunge")
		return

	if bool(m.get("lunge", false)):
		m["state"] = ATTACK
		var at_player: bool = int(info.get("peer", 0)) != 0

		if not at_player:
			m.erase("wind")   # the target turned into the gate (the player went behind the wall or away): no blow wound up at him lands on it

		if m.has("wind"):   # wound up in reach: it stands, facing the player, so the blow can be seen coming and stepped from or parried
			m["moving"] = false
			m["heading"] = atan2(p.z - m["pos"].z, p.x - m["pos"].x)
		else:
			_walk(m, p, float(r.get("run_mps", 4.5)) * 1.2, dt, infos)

		var gap: float = Vector2(m["pos"].x - p.x, m["pos"].z - p.z).length()

		if gap > float(r.get("strike_m", 14.0)):
			m.erase("lunge")   # the player ran off: back to its place, another takes a turn
			m.erase("wind")
		elif gap <= float(r.get("reach_m", 1.6)) and ((at_player and absf(m["pos"].y - p.y) > float(r.get("reach_up_m", 2.0))) or host.blow_blocked(m["pos"], p)):
			m.erase("lunge")   # in reach but the blow cannot land (a player on a deck or rock high over it, or a wall): it springs back, the next takes a turn (animals audit 2-9)
			m.erase("wind")
		elif gap <= float(r.get("reach_m", 1.6)) or m.has("wind"):
			if at_player:   # a blow at a player comes after a wind-up (animals audit 4: it landed before the player's screen showed the lunge)
				if not m.has("wind"):
					m["wind"] = float(r.get("windup_s", 0.6))
					return

				m["wind"] = float(m["wind"]) - dt

				if float(m["wind"]) > 0.0:
					return

				m.erase("wind")

				if gap > float(r.get("reach_m", 1.6)):
					m["linger"] = float(r.get("linger_s", 1.2))   # the player stepped out of reach: a miss, it springs back after
					return

			m["linger"] = float(r.get("linger_s", 1.2))

			if int(info.get("peer", 0)) == 0 and band.has("gate") and (band["wall"].get("hit") is Callable):
				if bool((band["wall"]["hit"] as Callable).call(int(band["gate"]))):   # the town wall's gate takes the blow; forced open: in they go
					band.erase("gate")
					band["aim_t"] = 0.0
			elif host.wolves.hurt_player.is_valid() and int(info.get("peer", 0)) != 0:   # a town band at its spot with no player there: no blow
				var said: String = str(host.wolves.hurt_player.call(int(info["peer"]), float(r.get("damage", 5.0)), false, "goblins", m["pos"]))

				if said == "maimed":
					band["phase"] = "leave"   # they have had their fun: off into the night with what they took
		return

	m["state"] = WARN if (k + int(_clock * 2.0)) % 2 == 0 else STALK   # circling and jabbing, in silence
	_walk(m, _ring(band, k, n, p, float(r.get("ring_m", 4.0))), float(r.get("run_mps", 4.5)), dt, infos)


# A thief in the band: one at a time, a goblin with empty hands goes for one small loose thing outside every light within steal_m of
# the target (the den goblins' own pick: server_items.stealable_near), creeping there, and takes one piece (take_one).
func _steal(band: Dictionary, active: Array, p: Vector3, dt: float, infos: Array) -> void:
	var g = host.goblins
	band["steal_t"] = float(band["steal_t"]) - dt

	if not (band["phase"] in ["raid", "skulk", "jeer"]) or float(band["steal_t"]) > 0.0 or g == null or not g.stealable.is_valid() or not g.take_one.is_valid():
		return

	band["steal_t"] = float(cfgr().get("steal_every_s", 15.0))

	for m in active:
		if m.has("loot") or m.has("steal_at") or m.has("lunge"):
			continue

		for hit in g.stealable.call(p, float(cfgr().get("steal_m", 25.0))):
			if not lit(hit[1], infos):
				m["steal_at"] = [hit[0], hit[1], float(cfgr().get("steal_give_up_s", 20.0))]
				return

		return


# Creep to the thing and take one piece; light reaching it, the thing gone or too long and it gives up. True while it is on the job.
func _step_steal(m: Dictionary, dt: float, infos: Array) -> bool:
	var job: Array = m["steal_at"]
	job[2] = float(job[2]) - dt

	if float(job[2]) <= 0.0 or lit(job[1], infos):
		m.erase("steal_at")
		return false

	m["state"] = SNEAK

	if _walk(m, job[1], float(cfgr().get("run_mps", 4.5)), dt, infos) or Vector2(job[1].x - m["pos"].x, job[1].z - m["pos"].z).length() <= 1.2:
		if host.wall_between(m["pos"], job[1]):
			m.erase("steal_at")   # stopped at a wall with the thing just behind it: never taken through the wall (animals audit 2-7)
			return false

		var got: Array = host.goblins.take_one.call(job[0])
		m.erase("steal_at")

		if not got.is_empty():
			m["loot"] = got

	return true


# Off home to the den: first away from `from` (the player) until clear_m off, then straight for the den. A hurt one or a routed band
# runs (state FLEE); a band that only leaves walks off quietly.
func _flee(m: Dictionary, from: Vector3, dt: float, infos: Array, feet: Array) -> void:
	var r: Dictionary = cfgr()
	var den: Vector3 = m.get("den", m["pos"])
	var away: Vector2 = Vector2(m["pos"].x - from.x, m["pos"].z - from.z)
	var goal: Vector3 = den

	if away.length() < float(r.get("clear_m", 25.0)):
		away = away.normalized() if away.length() > 0.1 else Vector2.RIGHT
		goal = m["pos"] + Vector3(away.x, 0.0, away.y) * 20.0

	goal = _out_gate(m, goal)   # inside a town wall: out through a gate
	m["state"] = FLEE if bool(m.get("fleeing", false)) else HOP
	var speed: float = float(r.get("flee_mps", 6.0)) if bool(m.get("fleeing", false)) else float(r.get("run_mps", 4.5))
	_walk(m, goal, speed, dt, infos)
	_maybe_gone(m, feet)


# Home: at its den, or out of every player's sight and gone_m from the nearest (it goes on to the den unseen). What it carried goes on
# the den's pile (ServerGoblins.stash, at its "den"), where a player who tracks the band can take it back.
func _maybe_gone(m: Dictionary, feet: Array) -> void:
	var home: bool = _flat(m["pos"], m.get("den", Vector3.INF)) <= float(cfgr().get("home_m", 3.0))

	if not home:
		for q in feet:
			if Vector2(q.x - m["pos"].x, q.z - m["pos"].z).length() < float(cfgr().get("gone_m", 120.0)):
				return

		if host.in_any_view(m["pos"], "goblin", feet):
			return

	if m.has("loot") and host.goblins != null:
		host.goblins.stash(m)

	host.animals.erase(int(m["id"]))


func _centre(members: Array) -> Vector3:
	var c: Vector3 = Vector3.ZERO

	for m in members:
		c += m["pos"]

	return c / float(maxi(members.size(), 1))


# A goblin's place on the ring round the target (the ring drifts as they jump about).
func _ring(band: Dictionary, k: int, n: int, p: Vector3, radius: float) -> Vector3:
	var ang: float = float(band["angle"]) + TAU * float(k) / float(maxi(n, 1))
	return p + Vector3(cos(ang), 0.0, sin(ang)) * radius


# Just outside the light round the target: the nearest fire's keep-off radius (or a torch's) plus a step.
func _light_edge(p: Vector3) -> float:
	var w = host.wolves
	var edge: float = float(w.cfgw().get("torch_light_m", 9.0)) + 1.5
	var f: Vector3 = w.fire_near(p, 60.0)

	if f != Vector3.INF:
		edge = maxf(edge, Vector2(f.x - p.x, f.z - p.z).length() + w._fire_m(f) + 1.5)

	return edge


# The middle of the light a goblin stands in (a fire, or a torch bearer), Vector3.INF when it stands in none.
func _light_source(p: Vector3, infos: Array) -> Vector3:
	if not lit(p, infos):
		return Vector3.INF

	var w = host.wolves
	var f: Vector3 = w.fire_near(p, 80.0)

	if f != Vector3.INF and Vector2(f.x - p.x, f.z - p.z).length() < w._fire_m(f):
		return f

	for info in infos:
		if bool(info.get("torch", false)):
			return info["pos"]

	return p


# A step that never enters a light (fires and torches: the wolves' keep-out) and keeps off the players' bodies.
func _walk(m: Dictionary, goal: Vector3, speed: float, dt: float, infos: Array) -> bool:
	var me = self
	var blocked: Callable = host.blocked
	var shy: Callable = func(x, z): return (blocked.is_valid() and bool(blocked.call(x, z))) or me.lit(Vector3(x, 0.0, z), infos)

	# Caught in a light (a torch bearer walked up to it, a fire was lit by it): it heads straight out, away from the light's middle, at a run.
	var source: Vector3 = _light_source(m["pos"], infos)

	if source != Vector3.INF:
		var out: Vector2 = Vector2(m["pos"].x - source.x, m["pos"].z - source.z)
		out = out.normalized() if out.length() > 0.1 else Vector2.RIGHT
		goal = m["pos"] + Vector3(out.x, 0.0, out.y) * 15.0
		speed = maxf(speed, float(cfgr().get("run_mps", 4.5)))
		shy = func(x, z): return blocked.is_valid() and bool(blocked.call(x, z))
	host.plan(m, goal)
	var res: Dictionary = host.walk_step(m["pos"], goal, speed, dt, host.ground_height, shy, 0.5, m["heading"], host.crossing)
	m["moving"] = bool(res["moved"])

	if res["moved"]:
		var was: Vector3 = m["pos"]
		m["pos"] = res["pos"]
		m["heading"] = res["heading"]
		host.bend_plan(m, was, dt)

		if host.keep_off_players(m, was, infos) and m["pos"] == was:
			m["moving"] = false

	return bool(res["arrived"])


# The raid gap is kept by character, not by connection: a reconnect gets a new peer id and must not bring the next band sooner (perf thread
# 1 Jan 2027). A player row without a character key (tests) falls back to its peer.
static func _raid_key(info: Dictionary) -> String:
	var key: String = str(info.get("key", ""))
	return key if key != "" else "peer %d" % int(info.get("peer", 0))


func raid_due(info: Dictionary, gap_s: float) -> bool:
	return _clock - float(_last_raid.get(_raid_key(info), -1.0e9)) >= gap_s


func note_raid(info: Dictionary) -> void:
	_last_raid[_raid_key(info)] = _clock
