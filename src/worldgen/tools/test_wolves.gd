extends SceneTree

# Wolves (Radar, 2026-10-21; Dave's wolf rules): stalk and leave a healthy lone player, maim a weak one then retreat and return to
# kill, never step into firelight, ignore groups, leave for prey, braver near the den, howl for other packs, play when calm.
#   godot --headless --path . --script res://src/worldgen/tools/test_wolves.gd

const AnimalsScript := preload("res://src/stream/server_animals.gd")

var failures: int = 0
var players: Array = []      # dictionaries as wolf_info gives
var fires_at: Array = []
var health: Dictionary = {}
var log_bites: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make():
	var a = AnimalsScript.new()
	a.ground_height = func(x, z): return 10.0
	a.blocked = func(x, z): return false
	a.player_positions = func(): return players.map(func(p): return p["pos"])
	a.player_stances = func(): return players.map(func(p): return 0)
	a.setup()
	a.traits = false   # seeded checks from before temperaments and young (test_big_game covers those)
	a.rng.seed = 3
	a.cfg["species"]["rabbit"]["target_per_player"] = 0
	a.cfg["species"]["moose"]["target_per_player"] = 0
	a.cfg["species"]["fox"]["target_per_player"] = 0
	a.cfg["species"]["duck"]["target_per_player"] = 0
	a.cfg["species"]["horse"]["target_per_player"] = 0
	a.cfg["species"]["deer"]["target_per_player"] = 0

	for sp in ["boar", "songbirds", "frog", "grouse", "seal", "seabird", "bear", "donkey", "goblin", "lynx", "black_bear", "elk", "bighorn", "mountain_goat", "beaver", "chamois", "mink", "raccoon", "rat", "crow", "pheasant", "goose", "cow", "goat", "chicken", "cat", "dog", "buffalo", "puma", "pronghorn", "warthog", "hyena", "wildebeest", "lion", "leopard", "rhino", "elephant", "camel", "guineafowl", "honey_badger", "kangaroo", "mammoth", "tiger", "alligator", "tawny_owl", "hill_giant", "giant_goat", "giant_sheep", "sheep", "lumicervus", "testudo", "caligofelis", "monoceros", "lapidivorax", "gold_dragon", "silver_dragon", "megaparrot", "missilis", "cygnus", "aquila", "parvidraco", "vespertilio", "loligo", "chelonia", "hippocampus", "anguilla", "sardine", "anchovy", "whiting", "mullet", "garfish", "flounder", "sea_bream", "sea_bass", "haddock", "pollock", "red_snapper", "bonito", "skate", "conger_eel", "lobster", "crab", "halibut", "sturgeon", "mahi_mahi", "blue_shark", "bluefin_tuna", "swordfish", "marlin", "great_white_shark", "hammerhead_shark", "ocean_sunfish", "minke_whale", "humpback_whale"]:
		a.cfg["species"][sp]["target_per_player"] = 0   # newer species have their own checks (test_animal_spawn_wiring)

	a.cfg["senses"] = {}
	a.cfg["wolves"]["cell_share"] = 0.0   # no wild packs here (they are always on): each check makes its own; section 9 sets 1.0
	var w = a.wolves
	w.player_info = func(): return players
	w.fires = func(): return fires_at
	w.notice = func(_p, _t): pass
	w.hurt_player = func(peer, dmg, lethal, _cause, _from):
		log_bites += 1
		health[peer] = float(health.get(peer, 100.0)) - dmg
		if lethal and health[peer] <= 0.0:
			return "dead"
		if not lethal and health[peer] <= 25.0:
			health[peer] = 25.0
			return "maimed"
		return "hurt"
	return a


func player(peer: int, x: float, z: float, hp: float = 1.0, meat: bool = false) -> Dictionary:
	return {"peer": peer, "pos": Vector3(x, 10.0, z), "stance": 0, "hp": hp, "meat": meat, "spear": false, "torch": false}


func run(a, seconds: float) -> void:
	for n in int(seconds / 0.1):
		a.tick(0.1)


func phase_of(a, pid: int) -> String:
	return a.wolves.packs[pid]["phase"] if a.wolves.packs.has(pid) else ""


func _init() -> void:
	# 1. A healthy lone player is stalked and left alone.
	var a = make()
	players = [player(1, 0.0, 0.0)]
	var pid: int = a.wolves.spawn_pack(100.0, 0.0)
	check(pid != 0 and a.wolves.packs[pid]["ids"].size() >= 3, "a pack of 3 to 5 spawns")
	a.wolves.packs[pid]["den"] = Vector3(100.0, 0.0, 0.0) + Vector3(5000.0, 0, 0)   # far den: no boldness
	run(a, 40.0)
	check(log_bites == 0, "a healthy lone player is never bitten")
	check(phase_of(a, pid) != "rush", "they stalk and leave a healthy player")

	# 2. A player carrying raw meat is rushed, maimed, left, and killed on the pack's return.
	a = make()
	log_bites = 0
	health = {1: 100.0}
	players = [player(1, 0.0, 0.0, 1.0, true)]
	pid = a.wolves.spawn_pack(30.0, 0.0)
	a.wolves.packs[pid]["den"] = Vector3(9000.0, 0.0, 0.0)
	var maimed_seen: bool = false
	var retreated_far: bool = false

	for n in 4500:
		a.tick(0.1)
		var ph: String = phase_of(a, pid)
		maimed_seen = maimed_seen or ph == "wait"

		if ph == "wait":
			players[0]["pos"] = Vector3(0.0, 10.0, 0.0)
			var c: Vector3 = a.wolves._centre(a.wolves._members(a.wolves.packs[pid]))
			retreated_far = retreated_far or c.distance_to(players[0]["pos"]) > 100.0

		if health[1] <= 0.0:
			break

	check(maimed_seen and retreated_far, "the player is maimed first and the pack backs off about 120 m")
	check(health[1] <= 0.0 or not a.wolves.packs.has(pid), "when the player stays, the pack comes back and kills")

	# 2b. Maim leaves health at the floor, then a player who leaves is not hunted.
	a = make()
	health = {1: 100.0}
	players = [player(1, 0.0, 0.0, 1.0, true)]
	pid = a.wolves.spawn_pack(30.0, 0.0)
	a.wolves.packs[pid]["den"] = Vector3(9000.0, 0.0, 0.0)

	for n in 800:
		a.tick(0.1)

		if phase_of(a, pid) == "wait":
			break

	check(health[1] == 25.0, "maim stops health at 25 (%s)" % str(health[1]))
	a.cfg["wolves"]["return_m"] = 150.0
	players[0]["pos"] = a.wolves._centre(a.wolves._members(a.wolves.packs[pid])) + Vector3(190.0, 0.0, 0.0)
	a.wolves.packs[pid]["timer"] = 0.0
	run(a, 5.0)
	check(phase_of(a, pid) == "prowl" and health[1] == 25.0, "a maimed player who got away is forgotten")

	# 2c. The town keep-out (coordinator for Dave, 22 Nov 2026): a meat-carrying player inside town_keep_m of the town markers is not
	# stalked or rushed, and a rush breaks off when the player runs into town. host.town is the markers' middle, never the spawn.
	a = make()
	log_bites = 0
	health = {1: 100.0}
	a.town = Vector2(0.0, 0.0)
	players = [player(1, 0.0, 0.0, 1.0, true)]
	pid = a.wolves.spawn_pack(30.0, 0.0)
	a.wolves.packs[pid]["den"] = Vector3(9000.0, 0.0, 0.0)
	var town_phases: Dictionary = {}

	for n in 400:
		a.tick(0.1)
		town_phases[phase_of(a, pid)] = true

	check(log_bites == 0 and not town_phases.has("rush") and not town_phases.has("stalk"), "a player in town is not stalked or rushed (%s)" % str(town_phases.keys()))
	var keep: float = float(a.cfg["wolves"].get("town_keep_m", 300.0))
	players[0]["pos"] = Vector3(keep + 10.0, 10.0, 0.0)
	a.wolves.packs[pid]["ids"].map(func(id): a.animals[id]["pos"] = Vector3(keep + 40.0, 10.0, 0.0))
	var rushed: bool = false

	for n in 400:
		a.tick(0.1)

		if phase_of(a, pid) == "rush":
			rushed = true
			break

	check(rushed, "outside the keep-out the same player is rushed")
	players[0]["pos"] = Vector3(keep - 20.0, 10.0, 0.0)
	run(a, 2.0)
	check(phase_of(a, pid) != "rush", "a rush breaks off when the player is in town (%s)" % phase_of(a, pid))

	# 3. Fire: wolves never step into the light; they circle outside it.
	a = make()
	log_bites = 0
	players = [player(1, 0.0, 0.0, 0.3, true)]
	fires_at = [Vector3(0.0, 10.0, 0.0)]
	pid = a.wolves.spawn_pack(50.0, 0.0)
	a.wolves.packs[pid]["den"] = Vector3(9000.0, 0.0, 0.0)
	var closest: float = INF
	var ring_seen: float = 0.0

	for n in 900:
		a.tick(0.1)
		a.wolves._fire_age = 99.0

		for m in a.wolves._members(a.wolves.packs[pid]):
			var d: float = Vector2(m["pos"].x, m["pos"].z).length()
			closest = minf(closest, d)
			ring_seen = maxf(ring_seen, 1.0 if d < 16.0 else 0.0)

	check(closest >= 9.5, "no wolf steps into the firelight (closest %.1f m)" % closest)
	check(ring_seen > 0.0 and log_bites == 0, "they come close and circle, but never bite")
	fires_at = []

	# 4. A group is left alone.
	a = make()
	log_bites = 0
	players = [player(1, 0.0, 0.0, 0.3, true), player(2, 4.0, 0.0)]
	pid = a.wolves.spawn_pack(30.0, 0.0)
	a.wolves.packs[pid]["den"] = Vector3(9000.0, 0.0, 0.0)
	run(a, 60.0)
	check(log_bites == 0, "two players together are not attacked")

	# 5. Prey draws a waiting pack away.
	a = make()
	players = [player(1, 0.0, 0.0, 0.3, true)]
	pid = a.wolves.spawn_pack(30.0, 0.0)
	a.wolves.packs[pid]["den"] = Vector3(9000.0, 0.0, 0.0)
	a.wolves.packs[pid]["phase"] = "wait"
	a.wolves.packs[pid]["target"] = 1
	a.wolves.packs[pid]["timer"] = 200.0
	a.wolves.packs[pid]["point"] = Vector3(100.0, 10.0, 0.0)
	var deer: int = a.spawn("deer", 100.0, 20.0)
	run(a, 30.0)
	check(not a.animals.has(deer) and phase_of(a, pid) in ["feed", "prowl"], "a deer near a waiting pack draws it off and is taken")
	run(a, 70.0)
	check(phase_of(a, pid) == "prowl", "after feeding the pack goes back to prowling and forgets the player")

	# 5b. A hunt ends at the town keep-out: a deer already chosen that is in town is let go and lives (with no town, 5 above, it is taken).
	a = make()
	players = [player(1, 0.0, 0.0)]
	pid = a.wolves.spawn_pack(30.0, 0.0)
	a.wolves.packs[pid]["den"] = Vector3(9000.0, 0.0, 0.0)
	deer = a.spawn("deer", 60.0, 20.0)
	a.wolves.packs[pid]["phase"] = "feed"
	a.wolves.packs[pid]["prey"] = deer
	a.wolves.packs[pid]["timer"] = 60.0
	a.town = Vector2(60.0, 20.0)
	run(a, 2.0)
	check(a.animals.has(deer) and phase_of(a, pid) != "feed" and int(a.wolves.packs[pid]["prey"]) == 0, "a deer in town is not hunted (%s)" % phase_of(a, pid))

	# 5c. Nor a kill through a wall (a deer, or a player's dog in its pen): a wall on every line from a wolf to it (wall_between, no margin)
	# but none in their way (crosses_wall has a body margin); without it the same hunt takes the deer.
	for walled in [true, false]:
		a = make()

		if walled:
			a.walls = func(_x0, _z0, _x1, _z1, margin): return margin == 0.0

		players = [player(1, 0.0, 0.0)]
		pid = a.wolves.spawn_pack(30.0, 0.0)
		a.wolves.packs[pid]["den"] = Vector3(9000.0, 0.0, 0.0)
		deer = a.spawn("deer", 60.0, 20.0)
		a.wolves.packs[pid]["phase"] = "feed"
		a.wolves.packs[pid]["prey"] = deer
		a.wolves.packs[pid]["timer"] = 60.0
		run(a, 30.0)
		check(a.animals.has(deer) == walled, "%s, the hunted deer is %s" % ["with a wall between them" if walled else "with no wall", "alive" if a.animals.has(deer) else "taken"])

		if walled:
			run(a, 40.0)      # past the 60 s feed time
			check(a.animals.has(deer) and phase_of(a, pid) != "feed", "walled off for the whole feed time, the pack gives the deer up (%s)" % phase_of(a, pid))

	# 6. Boldness: at the den a healthy lone player is attacked; far away not.
	a = make()
	log_bites = 0
	health = {1: 100.0}
	players = [player(1, 0.0, 0.0, 0.9)]
	pid = a.wolves.spawn_pack(40.0, 0.0)
	a.wolves.packs[pid]["den"] = Vector3(0.0, 10.0, 0.0)
	run(a, 40.0)
	check(log_bites > 0, "near the den even a healthy lone player is attacked")

	# 6b. Never through a wall (coordinator's fight walk, 23 Nov 2026: wolves bit through walls). A wall here stands on every line from a
	# wolf to the player (wall_between, no margin) but blocks no step (crosses_wall has a body margin): the ring wolves come round and
	# lunge, and bite nothing; without it the same rush bites. The den guard's bite: test_wolf_pups section 5b.
	for walled in [true, false]:
		a = make()

		if walled:
			a.walls = func(_x0, _z0, _x1, _z1, margin): return margin == 0.0

		log_bites = 0
		health = {1: 100000.0}
		players = [player(1, 0.0, 0.0)]
		pid = a.wolves.spawn_pack(20.0, 0.0)
		a.wolves.packs[pid]["den"] = Vector3(9000.0, 0.0, 0.0)    # the battle ring's lunges (section 12)
		a.wolves.packs[pid]["phase"] = "rush"
		a.wolves.packs[pid]["target"] = 1
		a.wolves.packs[pid]["sprint"] = 0.0
		a.wolves.packs[pid]["bite"] = {}
		run(a, 20.0)
		check(log_bites == 0 if walled else log_bites > 0, "%s, the ring wolves' lunges land %d bites" % ["with a wall between them" if walled else "with no wall", log_bites])

	# 7. Howl: a second pack within range joins the stalk.
	a = make()
	players = [player(1, 0.0, 0.0)]
	a.cfg["wolves"]["howl_chance"] = 1.0
	var p1: int = a.wolves.spawn_pack(30.0, 0.0)
	var p2: int = a.wolves.spawn_pack(250.0, 0.0)
	a.wolves.packs[p1]["den"] = Vector3(9000.0, 0.0, 0.0)
	a.wolves.packs[p2]["den"] = Vector3(9000.0, 0.0, 0.0)
	run(a, 2.0)
	check(phase_of(a, p2) == "stalk" and int(a.wolves.packs[p2]["target"]) == 1, "a howl pulls the other pack in")
	check(a.wolves.events.any(func(e): return e["kind"] == "howl"), "the howl is logged for the sound")

	# 8. A calm pack by day plays; the notice is reported as growl at the stalk.
	a = make()
	players = [player(1, 600.0, 0.0)]   # beyond notice
	pid = a.wolves.spawn_pack(550.0, 0.0)
	a.cfg["wolves"]["play_chance"] = 1.0
	a.wolves.packs[pid]["den"] = Vector3(9000.0, 0.0, 0.0)
	var states: Dictionary = {}

	for n in 600:
		a.tick(0.1)

		for m in a.wolves._members(a.wolves.packs[pid]):
			states[int(m["state"])] = true

	check(states.has(8) and states.has(9), "a calm pack rolls and plays (states %s)" % str(states.keys()))

	# 9. Natural packs: always on (no switch); a cell share of 0 makes none; at 1, a pack appears at a hashed home once.
	a = make()
	players = [player(1, 1000.0, 1000.0)]
	check(not a.cfg["wolves"].has("natural"), "no natural switch: wild packs are always on")
	run(a, 20.0)
	check(a.wolves.wolf_count() == 0, "a cell share of 0 makes no wild pack")
	a.cfg["wolves"]["cell_share"] = 1.0
	a.cfg["wolves"]["exclude"] = [0.0, 0.0, 0.0]
	run(a, 20.0)
	var count1: int = a.wolves.wolf_count()
	run(a, 20.0)
	check(count1 == a.wolves.wolf_count(), "a natural cell holds one pack (%d)" % count1)

	# 9b. A server restart: animals are not saved, they come back around the players; a natural pack comes back at the same home.
	var homes: Array = []

	for round in 2:
		a = make()
		a.cfg["wolves"]["cell_m"] = 300.0
		a.cfg["wolves"]["cell_share"] = 1.0
		var hh: int = hash("3,3" + str(a.cfg["wolves"].get("seed", 7)))
		var cell_home := Vector2((3.0 + float(absi(hh) % 1000) / 1000.0) * 300.0, (3.0 + float(absi(hh / 1000) % 1000) / 1000.0) * 300.0)
		players = [player(1, cell_home.x + 170.0, cell_home.y)]
		a.cfg["wolves"]["exclude"] = [0.0, 0.0, 0.0]
		a.cfg["species"]["deer"]["target_per_player"] = 5
		a.cfg["species"]["deer"]["herd"] = [3, 3]
		run(a, 20.0)
		var deer_n: int = 0

		for id in a.animals:
			deer_n += 1 if a.animals[id]["sp"] == "deer" else 0

		check(deer_n >= 3, "after a restart the deer herd forms again around the player (%d)" % deer_n)

		for pid2 in a.wolves.packs:
			homes.append(a.wolves.packs[pid2]["den"])

	homes.sort_custom(func(l, r): return l.x < r.x)
	check(homes.size() >= 2 and homes.size() % 2 == 0 and homes[0].distance_to(homes[1]) < 0.1, "a natural pack's den is the same after a restart (%s)" % str(homes))

	# 10. Killing wolves: spear jabs reach a wolf; the last one ends the pack.
	a = make()
	players = [player(1, 0.0, 0.0)]
	pid = a.wolves.spawn_pack(100.0, 0.0)
	var ids: Array = a.wolves.packs[pid]["ids"].duplicate()

	for id in ids:
		a.damage(id, 50.0, 1)

	check(not a.wolves.packs.has(pid) and a.wolves.wolf_count() == 0, "killing every wolf ends the pack")

	# 11. Meat (Dave 2026-10-21): a pack tears meat out of the pack and runs; hungry packs want cooked meat too; light always wins.
	var stolen: Array = [0]
	var meat_on: Array = [true]
	var meat_pack = func(hunger: float, cooked: bool, lit_by_fire: bool):
		var b = make()
		health = {1: 100.0}
		log_bites = 0
		fires_at = [Vector3(0.0, 10.0, 0.0)] if lit_by_fire else []
		var who: Dictionary = player(1, 0.0, 0.0, 1.0, false)
		who["meat"] = not cooked
		who["meat_cooked"] = cooked
		players = [who]
		b.wolves.take_meat = func(_peer):
			stolen[0] += 1
			who["meat"] = false
			who["meat_cooked"] = false
			return 2
		var q: int = b.wolves.spawn_pack(30.0, 0.0)
		b.wolves.packs[q]["den"] = Vector3(9000.0, 0.0, 0.0)
		b.wolves.packs[q]["hunger"] = hunger
		return [b, q]

	var run_pack = func(pair: Array, seconds: float) -> void:
		for n in int(seconds / 0.1):
			pair[0].tick(0.1)

	var pr: Array = meat_pack.call(0.5, false, false)
	run_pack.call(pr, 80.0)
	check(stolen[0] == 1 and health[1] > 25.0, "raw meat is torn away after a few bites and the player is not crippled (%d, %.0f)" % [stolen[0], health[1]])
	check(pr[0].wolves.packs[pr[1]]["ignore"].has(1) and phase_of(pr[0], pr[1]) != "rush", "the pack runs off and forgets the player")
	check(pr[0].wolves.packs[pr[1]]["hunger"] < 0.1, "a pack that fed on stolen meat is not hungry")

	stolen[0] = 0
	pr = meat_pack.call(0.1, true, false)
	run_pack.call(pr, 60.0)
	check(log_bites == 0 and stolen[0] == 0, "a fed pack ignores cooked meat")
	pr = meat_pack.call(0.8, true, false)
	run_pack.call(pr, 80.0)
	check(stolen[0] == 1, "a hungry pack takes cooked meat too (%d)" % stolen[0])

	stolen[0] = 0
	pr = meat_pack.call(0.8, false, false)

	for n in 1200:
		pr[0].tick(0.1)

		if phase_of(pr[0], pr[1]) == "rush":
			players[0]["meat"] = false   # the player drops the meat
			break

	var bites_then: int = log_bites
	run_pack.call(pr, 20.0)
	check(phase_of(pr[0], pr[1]) != "rush" and log_bites - bites_then <= 3 and health[1] > 25.0, "dropping the meat ends the attack (%s)" % phase_of(pr[0], pr[1]))

	stolen[0] = 0
	pr = meat_pack.call(1.0, false, true)
	run_pack.call(pr, 90.0)
	check(stolen[0] == 0 and log_bites == 0, "a starving pack with meat never enters a fire's light (%d bites)" % log_bites)
	fires_at = []

	# 10. Pacing: a pack wolf's row carries the server time the pack brain moved it (moved_ms), and once it stops it counts as standing
	# (moving false), so its row carries the send time (protocol 154), as every other animal's row does.
	a = make()
	players = [player(1, 0.0, 0.0)]
	pid = a.wolves.spawn_pack(60.0, 0.0)
	a.wolves.packs[pid]["den"] = Vector3(9000.0, 0.0, 0.0)
	var pace_wolf: Dictionary = a.wolves._members(a.wolves.packs[pid])[0]
	var stamped_moves: int = 0
	var rows_on_move_time: int = 0

	for n in 100:
		var before: Vector3 = pace_wolf["pos"]
		var stamp_before: int = int(pace_wolf.get("moved_ms", -1))
		a.tick(0.1)

		if pace_wolf["pos"] != before:
			stamped_moves += 1 if int(pace_wolf.get("moved_ms", -1)) >= stamp_before and pace_wolf.has("moved_ms") else 0
			OS.delay_msec(2)   # the row is sent a little after the move: it must carry the move's time, not the send time

			for row in a.rows_near(players[0]["pos"], 500.0, 50):
				if int(row[0]) == int(pace_wolf["id"]):
					rows_on_move_time += 1 if int(row[5]) == int(pace_wolf["moved_ms"]) else 0

	check(stamped_moves > 0 and rows_on_move_time == stamped_moves, "a pack wolf's row carries the time it moved (%d moves, %d rows on time)" % [stamped_moves, rows_on_move_time])
	var still: Dictionary = {"pos": Vector3(1.0, 10.0, 1.0)}
	a.wolves.pace(still, 1000)
	a.wolves.pace(still, 1100)
	check(int(still["moved_ms"]) == 1000 and not bool(still["moving"]), "a pack wolf that stops keeps its move time and stands (%s)" % str(still))
	still["pos"] = Vector3(2.0, 10.0, 1.0)
	a.wolves.pace(still, 1300)
	check(int(still["moved_ms"]) == 1300 and bool(still["moving"]), "and a new move stamps again")
	# 12. The battle ring (Dave 23 Nov 2026: animals "so robotic"): in a rush the wolves keep places round the player and take turns; each
	# turn is a still wind-up (the tell), one lunge and a back-off. Never more than lunge_at_once (+1 per extra_lunge_per wolves) lunge together.
	var ra = make()
	health = {1: 100000.0}   # no maim here: the rush runs on
	log_bites = 0
	players = [player(1, 0.0, 0.0)]
	var rid: int = ra.wolves.spawn_pack(20.0, 0.0)
	var rp: Dictionary = ra.wolves.packs[rid]
	rp["den"] = Vector3(9000.0, 0.0, 0.0)
	rp["phase"] = "rush"
	rp["target"] = 1
	rp["sprint"] = 0.0
	rp["bite"] = {}
	var rw: Dictionary = ra.cfg["wolves"]
	var allowed: int = mini(int(rw.get("lunge_at_once", 1)) + int(rp["ids"].size() / maxf(float(rw.get("extra_lunge_per", 6)), 1.0)), rp["ids"].size())
	var stood: Dictionary = {}   # id -> seconds a wolf stood in reach after its bite (recover_s, the opening)
	var stood_least: float = INF
	var most: int = 0
	var wound_up: Dictionary = {}
	var lunge_unwound: int = 0
	var backed: int = 0
	var bitten_by: Dictionary = {}
	var spread_ok: bool = true
	var spread_seen: int = 0

	for n in 300:
		var bites_was: int = log_bites
		ra.tick(0.1)

		if phase_of(ra, rid) != "rush":
			break

		var lunging: int = 0
		var on_ring: Array = []

		for id in rp["ids"]:
			var wm: Dictionary = ra.animals[id]
			var turn: Dictionary = rp.get("turn", {}).get(id, {})
			var d: float = Vector2(wm["pos"].x, wm["pos"].z).length()

			if str(turn.get("step", "")) == "windup":
				wound_up[id] = float(turn["t"])
				check(not bool(wm["moving"]) and int(wm["state"]) == 6, "a winding-up wolf stands crouched (state 6) facing in")
			elif str(turn.get("step", "")) == "lunge":
				lunging += 1
				lunge_unwound += 0 if float(wound_up.get(id, 0.0)) >= float(rw.get("windup_s", 0.6)) - 0.11 else 1
				check(int(wm["state"]) == 7, "a lunging wolf is in the attack state (7)")
			else:
				wound_up.erase(id)

				if turn.is_empty() and d > 3.5:
					on_ring.append(wm["pos"])

			if str(turn.get("step", "")) == "recover":
				stood[id] = float(turn["t"])
				check(float(turn["t"]) <= 0.0 or (not bool(wm["moving"]) and d <= float(rw.get("lunge_reach_m", 2.0)) + 0.1), "after its bite a wolf stands well inside a spear's reach (%.2f m)" % d)   # t 0: the bite's own step, it lunged
			elif stood.has(id):
				stood_least = minf(stood_least, float(stood[id]))
				stood.erase(id)

			if bitten_by.has(id) and d > float(rw.get("reach_m", 3.0)) + 0.5:
				backed += 1
				bitten_by.erase(id)

		if log_bites > bites_was:
			for id in rp["ids"]:
				if str(rp.get("turn", {}).get(id, {}).get("step", "")) in ["recover", "back"]:
					bitten_by[id] = true

		most = maxi(most, lunging)

		if n > 60 and on_ring.size() >= 2:
			spread_seen += 1

			for i in on_ring.size():
				for j in range(i + 1, on_ring.size()):
					spread_ok = spread_ok and (on_ring[i] as Vector3).distance_to(on_ring[j]) > 1.5

	check(log_bites > 0 and most >= 1 and most <= allowed, "the wolves take turns: %d bites, at most %d lunging at once (allowed %d)" % [log_bites, most, allowed])
	check(lunge_unwound == 0, "every lunge comes after a full wind-up (%d did not)" % lunge_unwound)
	check(backed > 0, "after a bite the wolf backs off out of reach (%d times)" % backed)
	check(stood_least < INF and stood_least >= float(rw.get("recover_s", 0.9)) - 0.21, "and first stands in reach about recover_s, the opening to strike it (shortest %.2f s)" % stood_least)
	check(spread_seen > 0 and spread_ok, "the circling wolves keep apart on the ring (%d looks)" % spread_seen)
	# A lone player can win it: the gap after the tell is the time to strike, and a wolf hit while it lunges drives the pack off.
	ra = make()
	health = {1: 100000.0}
	players = [player(1, 0.0, 0.0)]
	rid = ra.wolves.spawn_pack(20.0, 0.0)
	rp = ra.wolves.packs[rid]
	rp["den"] = Vector3(9000.0, 0.0, 0.0)
	rp["phase"] = "rush"
	rp["target"] = 1
	rp["sprint"] = 0.0
	rp["bite"] = {}
	var struck_wolf: bool = false

	for _n in 300:
		ra.tick(0.1)

		for id in rp["ids"]:
			if not struck_wolf and str(rp.get("turn", {}).get(id, {}).get("step", "")) == "lunge":
				ra.damage(id, 5.0, 1)   # the player's jab as it comes in
				struck_wolf = true

		if struck_wolf:
			ra.tick(0.1)
			break

	check(struck_wolf and phase_of(ra, rid) == "wait", "a lunging wolf struck by the player drives the pack off (%s)" % phase_of(ra, rid))
	# And the opening after a bite: a wolf struck while it stands where it bit (recover) drives the pack off too.
	ra = make()
	health = {1: 100000.0}
	players = [player(1, 0.0, 0.0)]
	rid = ra.wolves.spawn_pack(20.0, 0.0)
	rp = ra.wolves.packs[rid]
	rp["den"] = Vector3(9000.0, 0.0, 0.0)
	rp["phase"] = "rush"
	rp["target"] = 1
	rp["sprint"] = 0.0
	rp["bite"] = {}
	var struck_open: bool = false

	for _n in 300:
		ra.tick(0.1)

		for id in rp["ids"]:
			var opening: Dictionary = rp.get("turn", {}).get(id, {})

			if not struck_open and str(opening.get("step", "")) == "recover" and float(opening.get("t", 0.0)) > 0.0:
				ra.damage(id, 5.0, 1)   # the player's jab in the opening
				struck_open = true

		if struck_open:
			ra.tick(0.1)
			break

	check(struck_open and phase_of(ra, rid) == "wait", "a wolf struck in the opening after its bite drives the pack off (%s)" % phase_of(ra, rid))

	print("wolves: %d failures" % failures)
	quit(failures)
