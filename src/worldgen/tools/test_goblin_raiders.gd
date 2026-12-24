extends SceneTree

# Roving goblin bands (Dave 6 Dec 2026, R-ANIMAL-GOBLIN-RAIDERS; src/stream/server_raiders.gd): a band creeps up silently, raids a player
# out of the light (blows never lethal), never steps into a fire's light and jeers at its edge, skulks without closing in when too few,
# a hurt goblin flees, two killed and the rest run, and at dawn they leave. The client draws them from the goblin_raider row.
# Home dens (Dave 12 Dec 2026, R-ANIMAL-GOBLIN-RAIDERS): a band walks out from its den, goes home with its loot to the den's pile, and a
# beaten band's den stays quiet. Size just under the clan goblins, no voice, a blow reaches a raider a little past its body.
#   godot --headless --path . --script res://src/worldgen/tools/test_goblin_raiders.gd

const AnimalsScript := preload("res://src/stream/server_animals.gd")
const RaidersScript := preload("res://src/stream/server_raiders.gd")
const AnimalView := preload("res://src/client/animal_view.gd")
const CreatureSounds := preload("res://src/client/creature_sounds.gd")

const GROUND := 10.0

var failures: int = 0
var players: Array = []
var blows: Array = []
var hour: float = 0.0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make():
	var a = AnimalsScript.new()
	a.ground_height = func(_x, _z): return GROUND
	a.blocked = func(_x, _z): return false
	a.player_positions = func(): return players.map(func(p): return p["pos"])
	a.player_stances = func(): return players.map(func(p): return int(p["stance"]))
	a.hour_now = func(): return hour
	a.setup()
	a.traits = false
	a.rng.seed = 11
	a.cfg["wolves"]["cell_share"] = 0.0
	a.cfg["raiders"]["raid_chance"] = 0.0   # no band of its own: each check makes its own
	a.big_game.player_info = func(): return players
	a.wolves.player_info = func(): return players
	a.wolves.fires = func(): return []
	a.wolves.notice = func(_p, _t): pass
	a.wolves.hurt_player = func(peer, dmg, lethal, _cause, _from):
		blows.append([peer, dmg, lethal])
		return "hurt"
	a.wolves.game_seconds = func(): return 200.0 * 86400.0
	return a


func player(x: float, z: float) -> void:
	players = [{"peer": 1, "pos": Vector3(x, GROUND, z), "stance": 0, "hp": 1.0, "meat": false, "meat_cooked": false, "spear": false, "torch": false}]


func run(a, seconds: float, dt: float = 0.25) -> void:
	for _k in int(seconds / dt):
		a.raiders.tick(dt)


func members(a, bid: int) -> Array:
	return a.raiders._members(a.raiders.bands[bid]) if a.raiders.bands.has(bid) else []


func flat(p: Vector3, q: Vector3) -> float:
	return Vector2(p.x - q.x, p.z - q.z).length()


func _init() -> void:
	# 1. A band is goblins drawn as roving goblins, moved by the band brain; it creeps up silently, then raids.
	var a = make()
	player(0.0, 0.0)
	var bid: int = a.raiders.spawn_band(60.0, 0.0, 1, 5)
	check(bid < 0, "a band id is negative, never a wolf pack's (%d)" % bid)
	var ms: Array = members(a, bid)
	check(ms.size() == 5, "a band of 5 (%d)" % ms.size())
	check(ms.all(func(m): return m["sp"] == "goblin" and int(m["num"]) == RaidersScript.LOOK_NUM and bool(m.get("raider", false))), "each one a goblin record sent as the roving look")
	check(AnimalView.KIND_OF_SPECIES.get(RaidersScript.LOOK_NUM, "") == "goblin_raider", "the client draws look 80 as goblin_raider")
	var models: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/models.json")) as Dictionary)["species"]
	var tall: float = float(models["goblin_raider"]["height_m"])
	check(tall < float(models["goblin"]["height_m"]) and tall >= 0.85 * float(models["goblin"]["height_m"]) and float(models["goblin_raider"]["height_variation_m"]) <= 0.15, "roving goblins are just under the clan goblins' height, not tiny (Dave 12 Dec 2026)")
	run(a, 3.0)
	check(members(a, bid).all(func(m): return int(m["state"]) == RaidersScript.SNEAK), "creeping, silent (state 13)")
	run(a, 60.0)
	check(str(a.raiders.bands[bid]["phase"]) == "raid", "close in, it raids (phase %s)" % str(a.raiders.bands[bid]["phase"]))
	check(blows.size() > 0, "blows land (%d)" % blows.size())
	check(blows.all(func(blow): return not bool(blow[2])), "never a lethal blow (R-CORE-NO-DEATH)")
	var sounds = CreatureSounds.new()
	check(not CreatureSounds.KINDS.has("goblin_raider") and not CreatureSounds.PAIN.has("goblin_raider") and sounds.mood_for("goblin_raider", 2) == "", "no voice: no chatter, cry or scream (Dave 12 Dec 2026)")
	sounds.free()

	# 1b. A blow comes after a wind-up in reach (animals audit 4: it landed before the player's screen showed the lunge): a player who steps
	# out of reach during it is not hit; one who stays is.
	blows.clear()
	var wa = make()
	player(0.0, 0.0)
	var wbid: int = wa.raiders.spawn_band(60.0, 0.0, 1, 5)
	var winder: Dictionary = {}

	for _k in 1200:
		wa.raiders.tick(0.05)

		for m in members(wa, wbid):
			if m.has("wind"):
				winder = m

		if not winder.is_empty():
			break

	check(not winder.is_empty() and blows.is_empty(), "a goblin in reach winds up before its blow (%d blows before)" % blows.size())
	players[0]["pos"] = Vector3(players[0]["pos"].x + (players[0]["pos"].x - winder.get("pos", Vector3.ZERO).x) * 3.0, GROUND, players[0]["pos"].z + (players[0]["pos"].z - winder.get("pos", Vector3.ZERO).z) * 3.0)
	run(wa, 0.7, 0.05)
	check(blows.is_empty(), "stepping out of reach during the wind-up: no blow (%d)" % blows.size())
	run(wa, 20.0, 0.05)
	check(blows.size() > 0, "standing in reach, the blows still land (%d)" % blows.size())
	blows.clear()

	# 2. A hurt one flees; two killed and the rest run; out of sight they are gone.
	var one: Dictionary = members(a, bid)[0]
	a.damage(int(one["id"]), 3.0, 1)
	check(bool(one.get("fleeing", false)), "a hurt goblin flees")
	var left: Array = members(a, bid)
	a.damage(int(left[1]["id"]), 100.0, 1)
	check(str(a.raiders.bands[bid]["phase"]) != "rout", "one killed: they fight on")
	a.damage(int(left[2]["id"]), 100.0, 1)
	check(str(a.raiders.bands[bid]["phase"]) == "rout", "two killed: the rest lose heart and run")
	run(a, 40.0)
	check(not a.raiders.bands.has(bid) or members(a, bid).all(func(m): return flat(m["pos"], players[0]["pos"]) > 20.0), "they run off into the night")

	# 3. A fire at the player: they never step into its light; they jeer at its edge.
	blows.clear()
	var b = make()
	player(0.0, 0.0)
	b.wolves._fire_cache = [Vector3(0.0, GROUND, 0.0)]
	var fire_m: float = b.wolves._fire_m(Vector3(0.0, GROUND, 0.0))
	var bid2: int = b.raiders.spawn_band(50.0, 0.0, 1, 5)
	var closest: float = INF

	for _k in 320:
		b.raiders.tick(0.25)

		for m in members(b, bid2):
			closest = minf(closest, flat(m["pos"], Vector3.ZERO))

	check(closest >= fire_m - 0.6, "never into the fire's light (closest %.1f m, light %.1f m)" % [closest, fire_m])
	check(blows.is_empty(), "no blow on a player in the light")
	check(b.raiders.bands.has(bid2) and str(b.raiders.bands[bid2]["phase"]) in ["jeer", "leave"], "they jeer at the light's edge")

	# 4. Too few to be brave: two goblins skulk and never close in.
	blows.clear()
	var c = make()
	player(0.0, 0.0)
	var bid3: int = c.raiders.spawn_band(40.0, 0.0, 1, 2)
	run(c, 60.0)
	check(str(c.raiders.bands[bid3]["phase"]) in ["skulk", "leave"], "two goblins skulk (phase %s)" % str(c.raiders.bands[bid3]["phase"]))
	check(blows.is_empty(), "cowards one on one: no blows")

	# 5. Dawn: a band leaves.
	var d = make()
	player(0.0, 0.0)
	var bid4: int = d.raiders.spawn_band(60.0, 0.0, 1, 4)
	hour = 12.0
	run(d, 2.0)
	check(not d.raiders.bands.has(bid4) or str(d.raiders.bands[bid4]["phase"]) == "leave", "by day they leave")
	hour = 0.0

	# 6. A thief: one goblin creeps to a small unlit thing near the player and takes one piece; killed, it drops it.
	var e = make()
	player(0.0, 0.0)
	var taken: Array = []
	var dropped: Array = []
	e.goblins.stealable = func(_c, _r): return [] if not taken.is_empty() else [[7, Vector3(6.0, GROUND, 6.0)]]
	e.goblins.take_one = func(id):
		taken.append(id)
		return [99, 1]
	e.drop_loot = func(number, count, _pos): dropped.append([number, count])
	var bid5: int = e.raiders.spawn_band(40.0, 0.0, 1, 4)
	var thief: Dictionary = {}

	for _k in 400:
		e.raiders.tick(0.25)

		for m in members(e, bid5):
			if m.has("loot"):
				thief = m

		if not thief.is_empty():
			break

	check(taken == [7], "one piece taken (%s)" % str(taken))
	check(not thief.is_empty() and flat(thief["pos"], Vector3(6.0, GROUND, 6.0)) < 3.0, "by a goblin that walked to it")

	if not thief.is_empty():
		e.damage(int(thief["id"]), 100.0, 1)
		check(dropped == [[99, 1]], "killed, it drops what it stole (%s)" % str(dropped))

	# 6b. A thing just behind a wall (animals audit 2-7): the thief reaches the wall and gives up; nothing is taken through it.
	var ew = make()
	player(0.0, 0.0)
	var taken_w: Array = []
	var prize: Vector3 = Vector3(6.0, GROUND, 6.0)
	ew.walls = func(x0, z0, x1, z1, _m): return (Vector2(x0 - prize.x, z0 - prize.z).length() < 0.5) != (Vector2(x1 - prize.x, z1 - prize.z).length() < 0.5)   # a small walled box round the thing
	ew.goblins.stealable = func(_c, _r): return [[7, prize]]
	ew.goblins.take_one = func(id):
		taken_w.append(id)
		return [99, 1]
	var bid5w: int = ew.raiders.spawn_band(40.0, 0.0, 1, 4)
	var nearest: float = INF   # how close a thief on the job came

	for _k in 400:
		ew.raiders.tick(0.25)

		for m in members(ew, bid5w):
			if m.has("steal_at"):
				nearest = minf(nearest, flat(m["pos"], prize))

	check(nearest < 2.0 and taken_w.is_empty(), "a thing behind a wall is never taken through it (came to %.1f m, taken %s)" % [nearest, str(taken_w)])

	# 6c. A player on a deck 3 m over the band (animals audit 2-9): the raid comes, but no blow reaches up.
	blows.clear()
	var eh = make()
	player(0.0, 0.0)
	players[0]["pos"].y = GROUND + 3.0
	var bidh: int = eh.raiders.spawn_band(60.0, 0.0, 1, 5)
	run(eh, 63.0)
	check(eh.raiders.bands.has(bidh) and str(eh.raiders.bands[bidh]["phase"]) == "raid" and blows.is_empty(), "a player 3 m up: raided, but no blow lands (phase %s, %d blows)" % [str(eh.raiders.bands[bidh]["phase"]) if eh.raiders.bands.has(bidh) else "gone", blows.size()])
	check(members(eh, bidh).filter(func(m): return m.has("lunge")).size() <= 1, "under the deck no pile of lunging goblins (%d lunging)" % members(eh, bidh).filter(func(m): return m.has("lunge")).size())
	players[0]["pos"].y = GROUND
	run(eh, 0.25)
	check(blows.size() <= 1, "stepping down, no burst of blows at once (%d)" % blows.size())
	run(eh, 10.0)
	check(blows.size() > 0, "back on the ground, the blows land (%d)" % blows.size())

	# 7. Home dens: a band walks out from its den to the player, goes home with its loot to the den's pile; a routed band's den stays quiet.
	var f = make()
	player(0.0, 0.0)
	var piled: Array = []
	f.goblins.hoard_drop = func(number, count, pos, _life):
		piled.append([number, count, pos])
		return true
	var key: String = f.raiders.den_for(players[0]["pos"])
	check(key != "" and flat(f.raiders.dens[key]["pos"], Vector3.ZERO) >= 180.0, "a den is found out of the way (%s)" % key)
	var den_at: Vector3 = f.raiders.dens[key]["pos"]
	var bid6: int = f.raiders.spawn_band(den_at.x, den_at.z, 1, 4, key)
	check(str(f.raiders.bands[bid6]["phase"]) == "out", "it starts out from its den")
	run(f, 120.0)
	check(f.raiders.bands.has(bid6) and members(f, bid6).all(func(m): return flat(m["pos"], Vector3.ZERO) < flat(den_at, Vector3.ZERO) - 100.0), "they walk out toward the player")
	var carrier: Dictionary = members(f, bid6)[0]
	carrier["loot"] = [55, 1]
	f.raiders._rout(f.raiders.bands[bid6])
	check(f.raiders.den_for(players[0]["pos"]) != key, "a routed band's den is quiet")
	run(f, 120.0)
	check(piled.size() == 1 and flat(piled[0][2], den_at) < 1.0, "what they took lies at the den (%s)" % str(piled))
	var hit_body: float = float(f.cfg["raiders"].get("hit_slack_m", 0.0))
	check(hit_body > 0.0, "a blow reaches a darting raider a little past its body")

	# 8. Hits on a running raider (Dave 12 Dec 2026, live server: "chase on across the field beating it repeatedly and nothing"): a blow
	# reaches it at a place it stood in the kept past, not only where the server judges it now; an ordinary goblin keeps the old rule.
	var g = make()
	player(0.0, 0.0)
	var bid7: int = g.raiders.spawn_band(6.0, 0.0, 1, 1)
	var runner: Dictionary = members(g, bid7)[0]
	var now_ms: int = Time.get_ticks_msec()
	runner["pos"] = Vector3(6.0, GROUND, 0.0)   # out of a mace's reach now
	runner["past"] = [[now_ms - 300, Vector3(1.6, GROUND, 0.0)], [now_ms, runner["pos"]]]   # in reach a moment ago, where the screen drew it
	var eye: Vector3 = Vector3(0.0, GROUND + 1.4, 0.0)
	check(g.target_along(eye, Vector3(1.0, 0.0, 0.0), 2.5) == int(runner["id"]), "a blow lands on a running raider where it just was")
	check(g.target_along(eye, Vector3(0.0, 0.0, 1.0), 2.5) == 0, "a blow the other way still misses")
	var plain: int = g.spawn("goblin", 6.0, 3.0)

	if plain != 0:
		g.animals[plain]["pos"] = Vector3(6.0, GROUND, 3.0)
		g.animals[plain]["past"] = [[now_ms - 300, Vector3(1.6, GROUND, 0.3)], [now_ms, g.animals[plain]["pos"]]]
		g.animals.erase(int(runner["id"]))
		check(g.target_along(eye, Vector3(1.0, 0.0, 0.0), 2.5) == 0, "an ordinary goblin is judged as before")

	# 9. Goblin raids on the town (TODO.md G4, 22 Dec 2026): a rich town with a player near draws a band sized by its funds; the town fire
	# lights its stone, so the band goes for an unlit spot by it, raids there and calls the alarm; driven off it is won once (loot), and a
	# band that raided and went home strong is lost.
	var ends: Array = []
	var alarms: Array = []
	var tw = make()
	player(0.0, 0.0)
	blows.clear()
	var stone: Vector3 = Vector3(0.0, GROUND, 0.0)
	tw.wolves._fire_cache = [stone]
	var town_funds: Array = [2000]
	tw.cfg["raiders"]["town_raid"]["raid_chance"] = 1.0
	tw.raiders.town_targets = func(): return [{"id": "tw", "pos": stone, "funds": town_funds[0]}]
	tw.raiders.town_raid_end = func(id, result, n, _at, _den): ends.append([id, result, n])
	tw.raiders.on_raid = func(at, _peer): alarms.append(at)
	town_funds[0] = 100
	tw.raiders._maybe_town_band(players)
	check(tw.raiders.bands.is_empty(), "a poor town: no band")
	town_funds[0] = 2000
	player(500.0, 0.0)
	tw.raiders._maybe_town_band(players)
	check(tw.raiders.bands.is_empty(), "nobody near the town: no band")
	player(0.0, 0.0)
	tw.raiders._maybe_town_band(players)
	var tb: int = tw.raiders.bands.keys()[0] if not tw.raiders.bands.is_empty() else 0
	var trc: Dictionary = tw.cfg["raiders"]["town_raid"]
	var want_n: int = mini(int(tw.cfg["raiders"]["band_size"][0]) + floori(2000.0 / float(trc["wealth_per_goblin"])), int(trc["band_max"]))
	check(tb != 0 and str(tw.raiders.bands[tb].get("town", "")) == "tw" and members(tw, tb).size() == want_n, "a rich town: a band of %d for it (%d)" % [want_n, members(tw, tb).size()])
	var phases: Dictionary = {}

	for _k in 2400:
		tw.raiders.tick(0.25)

		if tw.raiders.bands.has(tb):
			phases[str(tw.raiders.bands[tb]["phase"])] = true

		if phases.has("raid"):
			break

	run(tw, 15.0)   # a while in the raid: lunges, but no blow lands with no player at the spot
	check(phases.has("raid") and not alarms.is_empty(), "the lit stone: the band raids at an unlit spot by the town and the alarm goes up (%s)" % str(phases.keys()))
	check(blows.is_empty(), "no blow on the player by the fire")
	check(tw.raiders.bands.has(tb) and not tw.wolves.lit(tw.raiders.bands[tb]["aim"].x, tw.raiders.bands[tb]["aim"].z, players), "the band's spot is out of the light")
	var hurt_ms: Array = members(tw, tb)

	for k in hurt_ms.size():
		if k < ceili(float(hurt_ms.size()) * 0.5):
			tw.raiders.on_hit(hurt_ms[k])   # the guards and the player hurt half of them

	for k in 3:
		if k < hurt_ms.size():
			tw.raiders.on_death(int(hurt_ms[k]["id"]), hurt_ms[k])   # and kill three: one rout only
			tw.animals.erase(int(hurt_ms[k]["id"]))

	hour = 12.0
	run(tw, 600.0)
	check(not tw.raiders.bands.has(tb) and ends == [["tw", "won", want_n]], "driven off: the town raid is won, once (%s)" % str(ends))
	hour = 0.0
	ends.clear()
	tw.raiders._last_town_raid.clear()
	tw.raiders.dens.clear()   # the routed band's den is quiet now: a fresh one for the next band
	tw.raiders._maybe_town_band(players)
	var tb2: int = tw.raiders.bands.keys()[0] if not tw.raiders.bands.is_empty() else 0

	for _k in 2400:
		tw.raiders.tick(0.25)

		if tw.raiders.bands.has(tb2) and bool(tw.raiders.bands[tb2].get("raided", false)):
			break

	hour = 12.0
	run(tw, 600.0)
	check(tb2 != 0 and not tw.raiders.bands.has(tb2) and ends.size() == 1 and str(ends[0][1]) == "lost", "a band that raided and went home strong: lost (%s)" % str(ends))
	# Called off: the only player walks away before it breaks cover; and nothing is paid or taken.
	ends.clear()
	tw.raiders._last_town_raid.clear()
	tw.raiders.dens.clear()
	tw.raiders._maybe_town_band(players)
	var tb3: int = tw.raiders.bands.keys()[0] if not tw.raiders.bands.is_empty() else 0
	player(400.0, 0.0)
	run(tw, 1.0)
	check(tb3 != 0 and (not tw.raiders.bands.has(tb3) or str(tw.raiders.bands[tb3]["phase"]) == "leave"), "nobody near the town any more: the band calls it off")
	run(tw, 900.0)
	check(not tw.raiders.bands.has(tb3) and ends.is_empty(), "a band that never broke cover: no loot and no loss (%s)" % str(ends))
	player(0.0, 0.0)

	# 10. The town wall (TODO.md G4 slice 2, town_walls.gd; here a stand-in wall, no pieces: test_animal_gates has a shut gate stop animals):
	# a band at a walled town goes for the outer face of the shut gate and batters it, not the player behind the wall; the gate held to
	# the end: "held"; forced open, the band goes in through it and the raid is lost as at an open town.
	var gate: Dictionary = {"id": 7, "pos": Vector3(29.0, GROUND, 0.0), "out": Vector2(1.0, 0.0), "shut": true}
	tw.blocked = func(x, z):   # the stand-in wall: a ring 28 to 30 m out (thicker than a run step) that stops walkers, but at the gate while it stands open
		var dw: float = Vector2(x, z).length()
		return dw > 28.0 and dw < 30.0 and not (absf(z) < 1.2 and not bool(gate["shut"]))
	var hits: Array = [0]
	var force_at: Array = [1000000]
	var wall: Dictionary = {"c": stone, "r": 27.9, "gates": func() -> Array: return [gate],
		"hit": func(_g: int) -> bool:
			hits[0] += 1

			if hits[0] >= force_at[0]:
				gate["shut"] = false

			return not bool(gate["shut"])}
	tw.raiders.town_targets = func(): return [{"id": "tw", "pos": stone, "funds": 2000, "wall": wall}]

	for case in ["held", "forced"]:
		ends.clear()
		blows.clear()
		hits[0] = 0
		gate["shut"] = true
		force_at[0] = 1000000 if case == "held" else 8
		hour = 0.0
		tw.raiders._last_town_raid.clear()
		tw.raiders.dens.clear()
		tw.raiders._maybe_town_band(players)
		var wb: int = tw.raiders.bands.keys()[0] if not tw.raiders.bands.is_empty() else 0
		var at_gate: bool = false

		for _k in 4800:
			tw.raiders.tick(0.25)

			if not tw.raiders.bands.has(wb):
				break

			var bw: Dictionary = tw.raiders.bands[wb]
			at_gate = at_gate or (int(bw.get("gate", 0)) == 7 and str(bw["phase"]) == "raid")

			if (case == "held" and hits[0] >= 6) or (case == "forced" and bool(bw.get("got_in", false)) and not bool(gate["shut"])):
				break

		check(wb != 0 and at_gate and hits[0] > 0, "%s: the band raids at the shut gate and batters it (%d blows)" % [case, hits[0]])
		check(blows.is_empty(), "%s: no blow on the player behind the wall" % case)

		if case == "forced":
			check(tw.raiders.bands.has(wb) and bool(tw.raiders.bands[wb].get("got_in", false)) and not bool(gate["shut"]), "forced: the gate gives and the band goes in through it")
			gate["shut"] = true   # a player shuts it behind them: on their way out they batter it from inside, a blow a lunge's time
			hits[0] = 0
			force_at[0] = 6
			hour = 12.0
			run(tw, 5.0)
			check(hits[0] <= 4 and bool(gate["shut"]), "shut in: their blows from inside are paced, the gate holds a while (%d blows in 5 s)" % hits[0])

		hour = 12.0
		run(tw, 900.0)
		check(not tw.raiders.bands.has(wb) and ends.size() == 1 and str(ends[0][1]) == ("held" if case == "held" else "lost"), "%s: the end is %s (%s)" % [case, "held" if case == "held" else "lost", str(ends)])

	# 11. Defend the town: a player's hit or kill on a goblin of the band at a walled town goes to the town (raid_info "credit").
	var credits: Array = []
	wall["credit"] = func(peer: int, kill: bool) -> void: credits.append([peer, kill])
	gate["shut"] = true
	force_at[0] = 1000000
	hour = 0.0
	tw.raiders._last_town_raid.clear()
	tw.raiders.dens.clear()
	tw.raiders._maybe_town_band(players)
	var cb: int = tw.raiders.bands.keys()[0] if not tw.raiders.bands.is_empty() else 0
	var cm: Array = members(tw, cb)
	check(cm.size() >= 3, "a band at the walled town (%d)" % cm.size())

	if cm.size() >= 4:   # a wind-up at a player who then goes behind the wall: the target is the gate now; the wound-up blow is dropped
		var wm: Dictionary = cm[3]
		wm["lunge"] = true
		wm["wind"] = 0.3
		wm.erase("linger")
		tw.raiders._raid_step(tw.raiders.bands[cb], wm, 3, cm.size(), {"peer": 0, "pos": (wm["pos"] as Vector3) + Vector3(3.0, 0.0, 0.0)}, 0.1, players)   # within strike_m, out of reach
		check(not wm.has("wind"), "a wind-up at a player does not carry over to a blow on the gate")
		wm.erase("lunge")

	if cm.size() >= 3:
		tw.damage(int(cm[0]["id"]), 3.0, 4)
		check(credits == [[4, false]], "a hurt goblin: a hit for the player who hurt it (%s)" % str(credits))
		tw.damage(int(cm[0]["id"]), 0.5, 4)
		check(credits.size() == 1, "a second wound on the fleeing goblin earns nothing more (no farming) (%s)" % str(credits))
		tw.damage(int(cm[0]["id"]), 100.0, 4)
		check(credits.size() == 2 and credits[1] == [4, true], "hurt, then killed: a kill for him too (%s)" % str(credits))
		tw.damage(int(cm[1]["id"]), 100.0, 5)   # one blow (server_animals.damage passes the killer)
		check(credits.size() == 3 and credits[2] == [5, true], "killed at one blow: the killer gets it (%s)" % str(credits))
		tw.damage(int(cm[2]["id"]), 1.0, 6)
		var bled: Dictionary = cm[2]
		bled["hp"] = 0.0001
		bled["bleed"] = 10.0
		tw.bleed(bled, 1.0)
		check(credits.size() == 4 and credits[3] == [6, true], "hurt (the band already routed by two kills: no hit), then bled out: the one who hurt it gets the kill (%s)" % str(credits))

	print("test_goblin_raiders: ", "PASS" if failures == 0 else "%d FAILURES" % failures)
	quit(1 if failures > 0 else 0)
