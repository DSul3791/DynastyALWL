extends SceneTree

# Bandit camp sites, stage 1 (Dave 19 Nov 2026; docs/design/BANDIT_CAMPS.md, data/npcs/bandits.json, src/stream/server_bandits.gd). Checks:
# - candidates are fixed by the seed (the same twice, inside their cell, about share of the cells, another seed moves them);
# - trip points: a stretch counts once per entry, by kind (road, path, cart), leaving every path forgets the mover, points halve each half life;
# - a candidate wakes once a game hour when the road near it is busy, and is refused when quiet, in the start area, near another camp, on
#   steep or wet ground, too near or far from a road, or near a building; the busiest wakes first and the spacing keeps the next one asleep;
# - awake sites and trip points are saved and read back;
# - stage 3, the warnings: a woken site shows a cold pit and boot prints, then a lookout who walks back to camp, then the camp; a quiet
#   road puts it back to sleep;
# - stage 5, clearing: a beaten bandit gives up, is tied with Rope or Twine, led to a guard for a bounty or slips free; the last one gone
#   clears the camp, which dissolves and stays dormant;
# - the server's hooks: road distance and buildings near read the world items, a player on a road, a hand path or off every path counts so.
# - a raid at night: watchmen out on their posts, the rest asleep; a sleeper is tied with rope and nobody wakes; a watchman who senses a
#   player wakes the camp and a woken one cannot be tied asleep; by day a blow brings the camp-mates at the striker;
# - camps a guard names: Edda names the nearest standing camp or a candidate clear of the start area, saved; it wakes as a camp with no road
#   when a player comes near, slides to a spot that fits, or is forgotten when none does;
#   godot --headless --path . --script res://src/worldgen/tools/test_bandit_sites.gd

const BanditsScript := preload("res://src/stream/server_bandits.gd")
const ItemScript := preload("res://src/stream/server_items.gd")
const CartsScript := preload("res://src/stream/server_carts.gd")
const AnimalsScript := preload("res://src/stream/server_animals.gd")
const CompanionsScript := preload("res://src/stream/server_companions.gd")
const TribesScript := preload("res://src/stream/server_tribes.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const TrackLookScript := preload("res://src/client/track_look.gd")

var failures: int = 0
var clock: Array = [0.0]


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	_seeded()
	_points()
	_waking()
	_saved()
	_server_hooks()
	_camp_levels()
	_camp_life()
	_camp_clear_of_trees()
	_camp_items()
	_warnings_stages()
	_warning_items()
	_clearing_camp()
	_tying_strike()
	_surrender_kept()
	_night_raid()
	_captives_restart()
	_claimed_horses()
	_toll_switch()
	_toll_at_fire()
	_robbery()
	_wagon_toll()
	_guard_names()
	print("bandit sites: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _sites(store_dir: String = "") -> BanditsScript:
	var b: BanditsScript = BanditsScript.new()
	b.world_seed = 4242
	b.game_seconds = func(): return clock[0]
	b.ground_height = func(_x, _z): return 50.0
	b.in_water = func(_x, _z): return false
	b.building_near = func(_at, _r): return false
	b.road_distance = func(_at, _r): return 200.0
	b.setup(store_dir)
	b.cfg["robbery"]["enabled"] = false   # the shipped switch is on (Dave, 2 Dec 2026); each check turns it on where it tests the toll
	return b


# The first cell with a candidate, scanning out from cell (cx, 0), whose neighbours' candidates all lie over lonely_m away (so a road laid
# through it is busiest there and no neighbour wakes first).
func _cell_with_site(b: BanditsScript, cx: int, lonely_m: float = 1100.0) -> Vector2i:
	for n in 200:
		var cell: Vector2i = Vector2i(cx + n, 0)
		var spot: Vector2 = b.candidate(cell)

		if spot.x == INF:
			continue

		var alone: bool = true

		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				var other: Vector2 = b.candidate(cell + Vector2i(dx, dz))

				if (dx != 0 or dz != 0) and other.x != INF and other.distance_to(spot) <= lonely_m:
					alone = false

		if alone:
			return cell

	return Vector2i(2147483647, 0)


func _seeded() -> void:
	var b: BanditsScript = _sites()
	var size: float = float(b.cfg["cell_m"])
	var with_site: int = 0
	var moved: int = 0
	var other: BanditsScript = _sites()
	other.world_seed = 7

	for cx in 40:
		for cz in 10:
			var cell: Vector2i = Vector2i(cx - 20, cz - 5)
			var spot: Vector2 = b.candidate(cell)

			if spot.x == INF:
				continue

			with_site += 1
			check(spot == b.candidate(cell), "a candidate is the same every time (%s)" % str(cell))
			check(spot.x >= float(cell.x) * size and spot.x < float(cell.x + 1) * size and spot.y >= float(cell.y) * size and spot.y < float(cell.y + 1) * size, "a candidate lies in its cell (%s %s)" % [str(cell), str(spot)])

			if other.candidate(cell) != spot:
				moved += 1

	check(with_site > 120 and with_site < 280, "about half the cells have a candidate (%d of 400)" % with_site)
	check(moved * 2 > with_site, "another world seed moves the candidates (%d of %d)" % [moved, with_site])


func _points() -> void:
	clock[0] = 0.0
	var b: BanditsScript = _sites()
	var w: Dictionary = b.cfg["weights"]
	var stretch: Vector2i = Vector2i(0, 0)
	b.note(1, Vector3(10.0, 0.0, 10.0), "road")
	b.note(1, Vector3(60.0, 0.0, 40.0), "road")
	check(absf(b.points_at(stretch, 0.0) - float(w["road"])) < 0.001, "walking inside one stretch counts once (%.2f)" % b.points_at(stretch, 0.0))
	b.note(1, Vector3(150.0, 0.0, 10.0), "road")
	b.note(1, Vector3(50.0, 0.0, 10.0), "road")
	check(absf(b.points_at(stretch, 0.0) - float(w["road"])) < 0.001, "pacing one stretch boundary counts once")

	for step in range(2, BanditsScript.RECENT_STRETCHES + 1):
		b.note(1, Vector3(float(step) * 100.0 + 50.0, 0.0, 10.0), "road")

	b.note(1, Vector3(50.0, 0.0, 10.0), "road")
	check(absf(b.points_at(stretch, 0.0) - 2.0 * float(w["road"])) < 0.001, "coming back into a stretch after a walk counts again")
	b.note(2, Vector3(50.0, 0.0, 10.0), "path")
	b.note(3, Vector3(50.0, 0.0, 10.0), "cart")
	check(absf(b.points_at(stretch, 0.0) - (2.0 * float(w["road"]) + float(w["path"]) + float(w["cart"]))) < 0.001, "a hand path and a loaded cart count their own weights")
	var before: float = b.points_at(stretch, 0.0)
	b.note(2, Vector3(50.0, 0.0, 10.0), "")
	b.note(2, Vector3(50.0, 0.0, 10.0), "path")
	check(absf(b.points_at(stretch, 0.0) - before - float(w["path"])) < 0.001, "stepping off every path and back counts again")
	b.note(4, Vector3(50.0, 0.0, 10.0), "")
	check(absf(b.points_at(stretch, 0.0) - before - float(w["path"])) < 0.001, "off every path adds nothing")
	var half: float = float(b.cfg["half_life_days"]) * BanditsScript.GAME_DAY_S
	check(absf(b.points_at(stretch, half) - b.points_at(stretch, 0.0) * 0.5) < 0.001, "points halve every half life")


# Walk a mover along a road line through the spot until the road near it holds `points`.
func _traffic(b: BanditsScript, spot: Vector2, points: float) -> void:
	var trips: int = 0

	while b.points_near(spot, clock[0]) < points and trips < 400:
		for step in 11:
			b.note(trips, Vector3(spot.x - 500.0 + float(step) * 100.0 + 1.0, 0.0, spot.y + 1.0), "road")

		trips += 1


func _waking() -> void:
	clock[0] = 100000.0
	var b: BanditsScript = _sites()
	var cell: Vector2i = _cell_with_site(b, 20)
	var spot: Vector2 = b.candidate(cell)
	var need: float = float(b.cfg["wake_points"])
	_traffic(b, spot, need * 0.5)
	check(b.refusal(cell, spot, clock[0]) == "quiet road", "a quiet road wakes nothing (%s)" % b.refusal(cell, spot, clock[0]))
	check(b.tick().is_empty(), "a quiet road's tick wakes nothing")
	_traffic(b, spot, need + 1.0)
	check(b.tick().is_empty(), "nothing is tried again within the hour")
	clock[0] += float(b.cfg["check_s"])
	var woke: Array = b.tick()
	check(woke == [cell] and b.sites.has(cell), "a busy road wakes its candidate, and only it (%s)" % str(woke))
	check(b.refusal(cell, spot, clock[0]) == "awake", "an awake site is not woken twice")
	check(b.tick().is_empty(), "no new traffic, nothing tried")

	# The next candidate along: near the awake one it stays asleep.
	var near_cell: Vector2i = _cell_with_site(b, cell.x + 1, 0.0)
	var near_spot: Vector2 = b.candidate(near_cell)

	if near_spot.distance_to(spot) < float(b.cfg["spacing_m"]):
		_traffic(b, near_spot, need + 1.0)
		check(b.refusal(near_cell, near_spot, clock[0]) == "another camp near", "a camp keeps the candidates within spacing_m asleep")

	# Each refusal on its own, on a fresh world.
	var fresh: BanditsScript = _sites()
	_traffic(fresh, spot, need + 1.0)
	check(fresh.refusal(cell, spot, clock[0]) == "", "the busy candidate may wake (%s)" % fresh.refusal(cell, spot, clock[0]))
	fresh.trees_at = func(_at, _r): return null
	check(fresh.refusal(cell, spot, clock[0]) == "unloaded", "a candidate whose trees are not made waits (%s)" % fresh.refusal(cell, spot, clock[0]))
	fresh.trees_at = func(_at, _r): return []
	check(fresh.refusal(cell, spot, clock[0]) == "", "and wakes once they are, in the open")
	fresh.trees_at = Callable()
	fresh.town = spot + Vector2(100.0, 0.0)
	check(fresh.refusal(cell, spot, clock[0]) == "start area", "none near the starter town")
	fresh.town = Vector2(INF, INF)
	fresh.spawn = spot - Vector2(0.0, 1000.0)
	check(fresh.refusal(cell, spot, clock[0]) == "start area", "none near the spawn")
	fresh.spawn = Vector2(INF, INF)
	fresh.in_water = func(_x, _z): return true
	check(fresh.refusal(cell, spot, clock[0]) == "water", "none in water")
	fresh.in_water = func(_x, _z): return false
	fresh.ground_height = func(x, _z): return x * 0.5
	check(fresh.refusal(cell, spot, clock[0]) == "steep", "none on steep ground")
	fresh.ground_height = func(x, _z): return x * 0.1
	check(fresh.refusal(cell, spot, clock[0]) == "", "a gentle slope is fine")
	fresh.road_distance = func(_at, _r): return 30.0
	check(fresh.refusal(cell, spot, clock[0]) == "not off a road", "none right beside the road")
	fresh.road_distance = func(_at, _r): return INF
	check(fresh.refusal(cell, spot, clock[0]) == "not off a road", "none far from any road")
	fresh.road_distance = func(_at, _r): return 200.0
	fresh.building_near = func(_at, _r): return true
	check(fresh.refusal(cell, spot, clock[0]) == "buildings near", "none near a building")
	fresh.building_near = func(_at, _r): return false

	# A goblin tribe's ground (server_tribes.gd camp_spots): no bandit site within tribe_clear_m of a tribe camp.
	var clear_m: float = float(fresh.cfg["tribe_clear_m"])
	fresh.tribe_camps = func(): return [spot + Vector2(clear_m - 10.0, 0.0)]
	check(fresh.refusal(cell, spot, clock[0]) == "goblin camp near", "none near a goblin tribe's camp")
	fresh.tribe_camps = func(): return [spot + Vector2(clear_m + 10.0, 0.0)]
	check(fresh.refusal(cell, spot, clock[0]) == "", "a goblin camp further off is no bar (%s)" % fresh.refusal(cell, spot, clock[0]))

	# A cave, den or mine mouth (the tile's cave_mouths, mines among them): none within cave_clear_m of one; an unloaded tile is not read.
	var cave_m: float = float(fresh.cfg["cave_clear_m"])
	fresh.cave_mouths_at = func(_x, _z): return [spot + Vector2(0.0, cave_m - 10.0)]
	check(fresh.refusal(cell, spot, clock[0]) == "cave near", "none by a cave or mine mouth")
	fresh.cave_mouths_at = func(_x, _z): return [spot + Vector2(0.0, cave_m + 10.0)]
	check(fresh.refusal(cell, spot, clock[0]) == "", "a mouth further off is no bar")
	fresh.cave_mouths_at = func(mouth_x, _z):
		if mouth_x > spot.x:
			return null

		return []
	check(fresh.refusal(cell, spot, clock[0]) == "unloaded", "a neighbouring tile not loaded is waited for, not read")
	fresh.cave_mouths_at = Callable()
	var tribes: TribesScript = TribesScript.new()
	tribes.setup()
	var camps: Array = tribes.camp_spots()
	check(camps.size() == tribes.tribes().size() and camps.size() > 0, "every goblin tribe camp is listed (%d)" % camps.size())
	var fire: Dictionary = (tribes.tribes()["ragtooth"] as Dictionary)["camp"]["fire"]
	check(camps.has(Vector2(float(fire["x"]), float(fire["z"]))), "the Ragtooth camp is listed at its fire")

	# Ground not loaded: no tile is read, the candidate is tried again at the next check and wakes once it is.
	var later: BanditsScript = _sites()
	var loaded: Array = [false]
	later.ground_ready = func(_x, _z): return loaded[0]
	_traffic(later, spot, need + 1.0)
	check(later.refusal(cell, spot, clock[0]) == "unloaded", "unloaded ground is not read")
	check(later.tick().is_empty() and later._retry.has(cell), "an unloaded candidate waits for the next check")
	loaded[0] = true
	clock[0] += float(later.cfg["check_s"])
	check(later.tick() == [cell], "it wakes at the next check once its ground is loaded, with no new traffic")


func _saved() -> void:
	var dir: String = "user://test_bandit_sites"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	clock[0] = 200000.0
	var b: BanditsScript = _sites(dir)
	var cell: Vector2i = _cell_with_site(b, -30)
	var spot: Vector2 = b.candidate(cell)
	_traffic(b, spot, float(b.cfg["wake_points"]) + 1.0)
	check(b.tick().has(cell), "a site wakes to be saved")
	b.save()
	var again: BanditsScript = _sites(dir)
	check(again.sites.has(cell) and absf(float(again.sites[cell]["x"]) - spot.x) < 0.01, "an awake site is read back")
	check(again.stretches.size() == b.stretches.size() and absf(again.points_near(spot, clock[0]) - b.points_near(spot, clock[0])) < 0.01, "trip points are read back")
	check(again.report().size() == 1, "the log lists the awake site")


func _server_hooks() -> void:
	var items: ItemScript = ItemScript.new()
	items._carts = CartsScript.new()
	items._carts.host = items
	items._items[1] = {"number": 1, "count": 1, "pos": Vector3(0.0, 0.0, 0.0), "left": 1.0e9, "struct": {"kind": "path_patch", "yaw": 0.0, "road": true}}
	items._items[2] = {"number": 1, "count": 1, "pos": Vector3(500.0, 0.0, 0.0), "left": 1.0e9, "struct": {"kind": "path_patch", "yaw": 0.0}}
	items._items[3] = {"number": 1, "count": 1, "pos": Vector3(0.0, 0.0, 400.0), "left": 1.0e9, "struct": {"kind": "foundation", "yaw": 0.0}}
	items._items[4] = {"number": 1, "count": 1, "pos": Vector3(0.0, 0.0, -400.0), "left": 1.0e9, "struct": {"kind": "remains", "yaw": 0.0}}
	check(absf(items.road_distance(Vector3(0.0, 0.0, 200.0), 300.0) - 200.0) < 0.01, "road distance is to the nearest road patch")
	check(items.road_distance(Vector3(500.0, 0.0, 200.0), 300.0) == INF, "a hand path is not a road for the distance")
	check(items.building_near(Vector3(0.0, 0.0, 300.0), 150.0), "a building within reach counts")
	check(not items.building_near(Vector3(0.0, 0.0, -300.0), 150.0), "remains are not a building")
	items._items[5] = {"number": 1, "count": 1, "pos": Vector3(900.0, 0.0, 0.0), "left": 1.0e9, "fire": {}}
	check(items.building_near(Vector3(900.0, 0.0, 100.0), 150.0), "a campfire counts as a building, as on the survey line")
	var seen: Array = []
	items.road_trip = func(peer, _at, kind): seen.append([peer, kind])
	items._note_road_trip(7, Vector3(1.0, 0.0, 0.0))
	items._on_path_cache.clear()
	items._note_road_trip(8, Vector3(501.0, 0.0, 0.0))
	items._on_path_cache.clear()
	items._note_road_trip(9, Vector3(250.0, 0.0, 0.0))
	items._on_path_cache.clear()
	items._carts.puller_of[10] = 77
	items._carts.pulls[77] = {"peer": 10, "share": 0.0, "riders": []}
	items._note_road_trip(10, Vector3(1.0, 0.0, 0.0))
	items._carts.pulls[77]["share"] = 0.4
	items._on_path_cache.clear()
	items._note_road_trip(10, Vector3(1.0, 0.0, 0.0))
	check(seen == [[7, "road"], [8, "path"], [9, ""], [10, "road"], [10, "cart"]], "a player counts road, hand path, off every path, an empty cart as road and a loaded cart as cart (%s)" % str(seen))


# Stage 2: a camp's bandits by its distance band from the town (Dave: near the town "mostly level 1 with maybe 1 guy at level 2").
func _camp_levels() -> void:
	var b: BanditsScript = _sites()
	b.town = Vector2(0.0, 0.0)
	var bands: Array = b.cfg["camp"]["bands"]
	var ups: int = 0

	for n in 200:
		var cell: Vector2i = Vector2i(n, 3)
		var levels: Array = b.camp_levels(cell, Vector2(1000.0, 0.0))
		check(levels == b.camp_levels(cell, Vector2(1000.0, 0.0)), "a camp's levels are the same every time")
		check(levels.size() >= int(bands[0]["bandits"][0]) and levels.size() <= int(bands[0]["bandits"][1]), "a camp near the town has its band's count (%s)" % str(levels))
		check(levels.slice(1).all(func(l): return int(l) == 1), "near the town the rest are level 1 (%s)" % str(levels))
		ups += 1 if int(levels[0]) == 2 else 0

	check(ups > 20 and ups < 80, "about a quarter have one at level 2 (%d of 200)" % ups)
	var far: Array = b.camp_levels(Vector2i(5, 3), Vector2(20000.0, 0.0))
	var last: Dictionary = bands[bands.size() - 1]
	check(far.size() >= int(last["bandits"][0]) and far.size() <= int(last["bandits"][1]) and far.all(func(l): return int(l) >= int(last["level"][0])), "a far camp is bigger and stronger (%s)" % str(far))
	check(b.gear_of(1)[0] == "wooden_club" and b.gear_of(5)[0] == "iron_sword", "gear follows the level")


# Stage 2: a woken site is laid (fire, Lean-tos), its bandits sit round the fire and its horses stand tethered while a player is near;
# a fallen bandit leaves the site's row and drops its gear.
func _camp_life() -> void:
	clock[0] = 300000.0
	var b: BanditsScript = _sites()
	var animals = AnimalsScript.new()
	animals.ground_height = func(_x, _z): return 50.0
	animals.blocked = func(_x, _z): return false
	animals.player_positions = func(): return []
	animals.setup()
	animals.traits = false
	b.animals = animals
	animals.bandit_camps = b
	var cell: Vector2i = _cell_with_site(b, 60)
	var spot: Vector2 = b.candidate(cell)
	b.sites[cell] = {"x": spot.x, "z": spot.y, "woke": clock[0], "points": 40.0, "levels": [2, 1, 1], "horses": 2}
	var laid: Array = []
	var dropped: Array = []
	b.lay_camp = func(camp_key, camp_fire, camp_lean_tos, _camp_old, _camp_tracks, _camp_tracks_at):
		laid.append([camp_key, camp_fire, camp_lean_tos])
		return [100 + laid.size()]
	b.laid_still = func(_ids): return true
	b.drop_gear = func(gear_key, gear_at): dropped.append([gear_key, gear_at])
	var plan: Dictionary = b.layout(cell)
	check(plan == b.layout(cell), "a camp's layout is the same every time")
	check(plan["seats"].size() == 3 and plan["lean_tos"].size() == 2, "three bandits get three seats and two Lean-tos")

	for seat in plan["seats"]:
		check(absf((seat as Vector2).distance_to(spot) - float(b.cfg["camp"]["sit_m"])) < 0.01, "a seat is on the ring round the fire")

	b.camp_tick(1.0, [])
	check(laid.size() == 1 and laid[0][0] == "%d,%d" % [cell.x, cell.y] and (laid[0][1] as Vector3).is_equal_approx(Vector3(spot.x, 50.0, spot.y)), "an awake site lays its fire on the ground")
	check(animals.animals.is_empty(), "nobody is made while no player is near")
	b.camp_tick(1.0, [Vector3(spot.x + 100.0, 50.0, spot.y)])
	check(laid.size() == 1, "a laid camp is not laid again")
	var bandits: Array = animals.animals.values().filter(func(a): return a["sp"] == "bandit")
	var horses: Array = animals.animals.values().filter(func(a): return a["sp"] == "horse")
	check(bandits.size() == 3 and horses.size() == 2, "a player near: three bandits and two horses (%d, %d)" % [bandits.size(), horses.size()])
	check(bandits.filter(func(a): return int(a["level"]) == 2).size() == 1, "the bandits carry the camp's levels")
	check(horses.all(func(a): return int(a["state"]) == BanditsScript.TETHERED), "the horses stand tethered")
	b.camp_tick(1.0, [Vector3(spot.x + 100.0, 50.0, spot.y)])
	check(animals.animals.size() == 5, "made once while they live")

	for a in bandits:
		a["pos"] += Vector3(3.0, 0.0, 0.0)   # wandered off its seat

	for n in 40:
		for a in bandits + horses:
			b.step(a, 0.25)

	check(bandits.all(func(a): return (a["pos"] as Vector3).distance_to(a["seat"]) <= 0.5), "a bandit walks back to its seat")
	check(bandits.filter(func(a): return int(a["state"]) == AnimalsScript.ALERT).size() == 1, "one keeps watch")
	check(bandits.filter(func(a): return int(a["state"]) == BanditsScript.SIT or int(a["state"]) == BanditsScript.LIE).size() == 2, "the rest sit (or lie at night) by the fire")
	var watcher: Dictionary = bandits.filter(func(a): return bool(a["lookout"]))[0]
	var fire: Vector3 = watcher["camp_fire"]
	check(absf(wrapf(float(watcher["heading"]) - atan2(fire.z - watcher["pos"].z, fire.x - watcher["pos"].x), -PI, PI)) < 0.01, "they face the fire")

	# Badly hurt: it runs from whoever hurt it, inside flee_m.
	var hurt: Dictionary = bandits.filter(func(a): return not bool(a["lookout"]))[0]
	hurt["hp_max"] = float(hurt["hp"])
	hurt["hp"] = float(hurt["hp"]) * 0.1
	hurt["wound"] = true
	hurt["hurt_by"] = 5
	animals.big_game.player_info = func(): return [{"peer": 5, "pos": Vector3(spot.x + 10.0, 50.0, spot.y)}]
	var was: Vector3 = hurt["pos"]
	b.step(hurt, 0.25)
	check(int(hurt["state"]) == AnimalsScript.FLEE and (hurt["pos"] as Vector3).distance_to(was) > 0.5, "a badly hurt bandit runs")

	# One falls: it leaves the row (the camp is smaller when it is made again) and drops its gear.
	var level: int = int(hurt["level"])
	b.camp_tick(1.0, [Vector3(spot.x + 100.0, 50.0, spot.y)])   # the members' spots are read
	hurt["pos"] += Vector3(6.0, 0.0, 0.0)   # it ran on before it fell, past where it was last read
	animals.animals.erase(int(hurt["id"]))   # the animal code erases the dead one before its died hook
	check(b.fallen("bandit", hurt["pos"]) == cell, "a fallen bandit is its camp's, though it ran on after its spot was last read")
	check(b.sites[cell]["levels"].size() == 2 and dropped.size() == b.gear_of(level).size() and dropped[0][0] == b.gear_of(level)[0], "it leaves the row and drops its gear (%s)" % str(dropped))
	check(b.fallen("bandit", Vector3(spot.x + 500.0, 50.0, spot.y)) == Vector2i(2147483647, 0), "a bandit far from any camp member is no camp's")
	check(b.fallen("horse", horses[0]["pos"]) == Vector2i(2147483647, 0) and int(b.sites[cell]["horses"]) == 2, "a horse that is not gone is no camp's that died")
	animals.animals.erase(int(horses[0]["id"]))
	check(b.fallen("horse", horses[0]["pos"]) == cell and int(b.sites[cell]["horses"]) == 1, "a camp horse that dies leaves the row")
	check(b.layout(cell)["seats"].size() == 2, "the smaller camp has fewer seats")


# Stage 2, the world side (server_items.gd): the camp's fire and Lean-tos are laid, refuse a player, are never saved, and a camp laid again
# over what a world reset left leaves no doubles. Edda and Hob's camp fire is laid beside it as before.
# The camp is turned until its Lean-tos, seats and tether miss the trunks and its Lean-tos stand on level enough ground (world audit 23 Nov 2026);
# each Lean-to's open side faces the fire; nothing is turned while the trees round it are unknown.
func _camp_clear_of_trees() -> void:
	var structures: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))
	var lean: Dictionary = (structures as Dictionary).get("structures", structures)["lean_to"]
	check(is_equal_approx(BanditsScript.LEAN_TO_HALF_X * 2.0, float(lean["footprint_x"])) and is_equal_approx(BanditsScript.LEAN_TO_HALF_Z * 2.0, float(lean["footprint_z"])), "the Lean-to size is structures.json's")
	var b: BanditsScript = _sites()
	var cell: Vector2i = _cell_with_site(b, 60)
	var spot: Vector2 = b.candidate(cell)
	b.sites[cell] = {"x": spot.x, "z": spot.y, "woke": clock[0], "points": 40.0, "levels": [2, 1, 1], "horses": 2}
	var seeded: Dictionary = b.layout(cell)

	for row in seeded["lean_tos"]:
		var front: Vector2 = Vector2(sin(deg_to_rad(float(row[1]))), cos(deg_to_rad(float(row[1]))))   # a yaw turns the Lean-to's +z (its open side) to (sin, cos)
		check(front.dot((row[0] as Vector2).direction_to(spot)) > 0.99, "a Lean-to's open side faces the fire (%s)" % str(row))

	var unknown: Array = [null]
	b.trees_at = func(_at, _r): return unknown[0]
	check(b.layout(cell)["lean_tos"] == seeded["lean_tos"] and not b._turns.has(cell), "while the trees round it are not made the seed's turn is used and not kept")
	var lean_at: Vector2 = seeded["lean_tos"][0][0]
	unknown[0] = [[lean_at, 0.3]]   # a trunk in the middle of the seed's first Lean-to
	var turned: Dictionary = b.layout(cell)
	check(b._turns.has(cell) and turned["lean_tos"] != seeded["lean_tos"], "a trunk in a Lean-to turns the camp")
	check(b._camp_fits(turned, unknown[0], Vector2(BanditsScript.LEAN_TO_HALF_X, BanditsScript.LEAN_TO_HALF_Z), 1.0), "the turned camp misses the trunk")
	check(b.layout(cell) == turned, "the turn is kept for the run")
	var slope: BanditsScript = _sites()
	slope.ground_height = func(x, _z): return 0.5 * x   # 0.5 m a metre: every Lean-to rises over 1 m across it, so no turn fits
	slope.trees_at = func(_at, _r): return []
	slope.sites[cell] = b.sites[cell].duplicate()
	check(slope.layout(cell)["lean_tos"] == seeded["lean_tos"], "where no turn fits, the seed's turn")
	var half: Vector2 = Vector2(BanditsScript.LEAN_TO_HALF_X, BanditsScript.LEAN_TO_HALF_Z)
	var one: Dictionary = b._plan(spot, 0.0, 1, 1)
	var one_lean: Array = one["lean_tos"][0]
	var one_front: Vector2 = Vector2(sin(deg_to_rad(float(one_lean[1]))), cos(deg_to_rad(float(one_lean[1]))))
	check(not b._camp_fits(one, [[(one_lean[0] as Vector2) - one_front * 2.0, 0.2]], half, 0.0), "a trunk 2 m behind a Lean-to's middle is under its roof")
	check(b._camp_fits(one, [[(one_lean[0] as Vector2) + one_front * 2.0, 0.2]], half, 0.0), "a trunk 2 m in front of it is in the open front strip")
	var kept: float = float(b._turns[cell])
	check(b._camp_fits(b._plan(spot, kept, 1, 2), unknown[0], half, 1.0) and b._camp_fits(b._plan(spot, kept, 1, 1), unknown[0], half, 1.0), "the kept turn fits the smaller camps the kills leave")
	var waits: BanditsScript = _sites()
	var laid: Array = []
	waits.lay_camp = func(_camp_key, _camp_fire, camp_lean_tos, _camp_old, _camp_tracks, _camp_tracks_at):
		laid.append(camp_lean_tos)
		return [900]
	waits.laid_still = func(_ids): return true
	waits.sites[cell] = b.sites[cell].duplicate()
	var made: Array = [null]
	waits.trees_at = func(_at, _r): return made[0]
	waits.camp_tick(1.0, [])
	check(laid.is_empty(), "a camp is not laid while the trees round it are not made")
	made[0] = unknown[0]
	waits.camp_tick(1.0, [])
	check(laid.size() == 1 and waits._turns.has(cell) and laid[0].size() == turned["lean_tos"].size() and (laid[0][0][0] as Vector3).is_equal_approx(Vector3(turned["lean_tos"][0][0].x, (laid[0][0][0] as Vector3).y, turned["lean_tos"][0][0].y)), "once they are, it is laid at the turn that misses them (%s)" % str(laid))


func _camp_items() -> void:
	var dir: String = "user://test_bandit_camp_items"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var said: Array = []
	var items: ItemScript = ItemScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(str(text))
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items._goals_loaded = true
	items.peer_connected_hello(1, "bandit-test-key1")
	var at: Vector3 = Vector3(9000.0, 10.0, 9000.0)
	var ids: Array = items.lay_bandit_camp("4,5", at, [[at + Vector3(5.0, 0.0, 0.0), 180], [at + Vector3(0.0, 0.0, 5.0), 270]])
	check(ids.size() == 3 and items.bandit_camp_there(ids), "a camp lays its fire and two Lean-tos")
	var fire_id: int = int(ids[0])
	var lean_id: int = int(ids[1])
	check(items._fire_extra(items._items[fire_id]) == {"camp": 2}, "clients see it as a bandit camp fire")
	check(ItemScript._not_in_area(items._items[fire_id]) and ItemScript._not_in_area(items._items[lean_id]), "neither the fire nor a Lean-to is saved")
	items.report_position(1, at + Vector3(1.5, 0.0, 0.0))
	said.clear()
	items.action(1, Net.ACT_FUEL, fire_id, 0, 0, Vector3.ZERO)
	check(said.any(func(t): return str(t).contains("bandits")), "a use of the fire is refused (%s)" % str(said))
	items.report_position(1, at + Vector3(5.0, 0.0, 1.5))
	said.clear()
	items._take_down(1, null, lean_id)
	check(items._items.has(lean_id) and said.has("That belongs to the bandits' camp."), "a Lean-to is not taken down (%s)" % str(said))
	items.camp_fire_on = true
	items._camp_fire_tick()
	check(items._items.has(int(items._camp_fire_ids.get(0, 0))) and items._items.has(fire_id), "Edda and Hob's fire is laid beside a bandit camp's")

	# A world reset takes the fire and keeps the Lean-tos: the camp is laid whole again, with no doubles.
	items._items.erase(fire_id)
	check(not items.bandit_camp_there(ids), "a camp missing its fire is not there")
	var again: Array = items.lay_bandit_camp("4,5", at, [[at + Vector3(5.0, 0.0, 0.0), 180], [at + Vector3(0.0, 0.0, 5.0), 270]], ids)
	var lean_tos: int = 0

	for id in items._items:
		if str(items._items[id].get("struct", {}).get("bandit", "")) == "4,5":
			lean_tos += 1

	check(items.bandit_camp_there(again) and lean_tos == 2, "laid again over what was left: one fire, two Lean-tos (%d)" % lean_tos)


# Stage 3, the warnings: a woken site shows signs (a cold pit and boot prints from the road), then a lookout off the road who walks back to
# camp when a player comes near, then the camp; a road gone quiet before the camp puts the site back to sleep.
func _warnings_stages() -> void:
	clock[0] = 600000.0
	var b: BanditsScript = _sites()
	var animals = AnimalsScript.new()
	animals.ground_height = func(_x, _z): return 50.0
	animals.blocked = func(_x, _z): return false
	animals.player_positions = func(): return []
	animals.setup()
	animals.traits = false
	b.animals = animals
	animals.bandit_camps = b
	var players: Array = []
	animals.big_game.player_info = func(): return players
	var row: Dictionary = b.cfg["warnings"]
	var days: float = float(row["stage_game_days"]) * BanditsScript.GAME_DAY_S
	var cell: Vector2i = _cell_with_site(b, 90)
	var spot: Vector2 = b.candidate(cell)
	b.town = spot + Vector2(20000.0, 0.0)   # a far camp: three or more bandits, so the lookout can fall and leave others
	var road_at: Vector3 = Vector3(spot.x + 200.0, 0.0, spot.y)
	b.road_point = func(_at, _r): return road_at
	var laid: Array = []
	var cleared: Array = []
	b.lay_camp = func(camp_key, _camp_fire, camp_lean_tos, camp_old, camp_tracks, camp_tracks_at):
		laid.append([camp_key, camp_lean_tos, camp_old, camp_tracks, camp_tracks_at])
		return [300 + laid.size()]
	b.laid_still = func(_ids): return true
	b.clear_camp = func(camp_key, camp_ids): cleared.append([camp_key, camp_ids])
	var need: float = float(b.cfg["wake_points"])
	_traffic(b, spot, need + 1.0)
	clock[0] += float(b.cfg["check_s"])
	check(b.tick() == [cell] and int(b.sites[cell]["stage"]) == BanditsScript.SIGNS, "a site wakes showing signs only")

	# Signs: the pit's boot prints lead from the road toward it.
	var plan: Dictionary = b.layout(cell)
	var fire: Vector2 = plan["fire"]
	var road: Vector2 = Vector2(road_at.x, road_at.z)
	check((plan["road"] as Vector2).is_equal_approx(road), "the road point is found once and kept (%s)" % str(plan.get("road")))
	check(absf((plan["post"] as Vector2).distance_to(road) - float(row["lookout_m"])) < 0.01 and absf((plan["post"] as Vector2).distance_to(fire) + float(row["lookout_m"]) - road.distance_to(fire)) < 0.01, "the lookout post is lookout_m off the road toward the camp")
	var tracks: Array = b.tracks_of(plan)
	var count: int = mini(int(float(row["track_m"]) / float(row["track_step_m"])), int(row["track_max"]))
	check(tracks.size() == count and tracks.size() <= int(row["track_max"]), "the prints are track_m long and at most track_max (%d)" % tracks.size())
	var first: Vector2 = road + Vector2(float(tracks[0][0]), float(tracks[0][2]))   # offsets from the road point, where the mark carrying them lies
	var last: Vector2 = road + Vector2(float(tracks[count - 1][0]), float(tracks[count - 1][2]))
	check(first.distance_to(road) < 1.2 and last.distance_to(road) > float(row["track_m"]) - 1.0 and last.distance_to(fire) < first.distance_to(fire), "they leave the road and run toward the pit")
	var line: Vector2 = road.direction_to(fire)
	var sides: Array = tracks.map(func(t): return snappedf(line.cross(Vector2(float(t[0]), float(t[2]))), 0.01))
	check(absf(float(sides[0]) + float(sides[1])) < 0.02 and absf(absf(float(sides[0])) - float(row["track_gap_m"])) < 0.02, "left and right of the line in turn (%s)" % str(sides.slice(0, 2)))
	check(tracks.all(func(t): return (t as Array).size() == 4 and float(t[1]) == 0.0), "each print is [dx, dy, dz, yaw] on the ground (%s)" % str(tracks[0]))
	b.ground_ready = func(_x, _z): return false
	check(b.tracks_of(plan).is_empty(), "no prints while the ground under them is not loaded")
	b.ground_ready = Callable()

	var near: Array = [Vector3(fire.x + 50.0, 50.0, fire.y)]
	b.camp_tick(1.0, near)
	check(laid.size() == 1 and (laid[0][1] as Array).is_empty() and (laid[0][3] as Array).size() == count, "the signs lay a pit with its prints and no Lean-tos")
	check((laid[0][4] as Vector3).is_equal_approx(Vector3(road.x, 50.0, road.y)), "the prints hang at the road point, within reach of travellers (%s)" % str(laid[0][4]))
	check(animals.animals.is_empty(), "nobody is at the site while it shows signs")
	clock[0] += days - 1.0
	_traffic(b, spot, need + 1.0)
	b.tick()
	check(int(b.sites[cell]["stage"]) == BanditsScript.SIGNS, "signs last stage_game_days")

	# The lookout: one bandit at his post facing the road, who walks back to camp when a player comes near.
	clock[0] += float(b.cfg["check_s"]) + 1.0
	b.tick()
	check(int(b.sites[cell]["stage"]) == BanditsScript.LOOKOUT, "a busy road brings a lookout")
	b.camp_tick(1.0, [Vector3(spot.x + 500.0, 50.0, spot.y)])
	check(animals.animals.is_empty(), "no lookout while nobody is near the camp or his post")
	b.camp_tick(1.0, near)
	var post: Vector2 = b.layout(cell)["post"]
	var guards: Array = animals.animals.values().filter(func(a): return a["sp"] == "bandit")
	check(laid.size() == 1 and guards.size() == 1 and animals.animals.size() == 1, "one bandit and no horses, the pit not laid again (%d)" % animals.animals.size())
	var guard: Dictionary = guards[0]
	check(Vector2(guard["pos"].x, guard["pos"].z).distance_to(post) < 0.01, "he stands at his post")

	for n in 4:
		b.step(guard, 0.25)

	check(Vector2(guard["pos"].x, guard["pos"].z).distance_to(post) < 0.5 and int(guard["state"]) == AnimalsScript.ALERT, "he stays, watching")
	check(absf(wrapf(float(guard["heading"]) - atan2(road.y - guard["pos"].z, road.x - guard["pos"].x), -PI, PI)) < 0.01, "he faces the road")
	players.append({"peer": 3, "pos": Vector3(post.x + float(row["lookout_leave_m"]) + 5.0, 50.0, post.y)})
	b.step(guard, 0.25)
	check(not bool(guard.get("going_back", false)), "a player beyond lookout_leave_m is not seen")
	players[0]["pos"] = Vector3(post.x + 5.0, 50.0, post.y)
	var was: float = Vector2(guard["pos"].x, guard["pos"].z).distance_to(fire)

	for n in 2:
		b.step(guard, 0.25)

	var gone: float = Vector2(guard["pos"].x, guard["pos"].z).distance_to(fire)
	check(bool(guard.get("going_back", false)) and gone < was and was - gone < float(b.cfg["camp"].get("walk_mps", 1.3)) * 0.5 + 0.15, "a player near: he walks (not runs) toward the camp")

	for n in 600:
		b.step(guard, 0.25)

	# A killed lookout leaves the post empty until the camp (the next bandit does not take his place).
	var levels_before: int = (b.sites[cell]["levels"] as Array).size()
	check(levels_before >= 2, "this site's camp has two or more bandits (%d), so one can fall as lookout" % levels_before)

	if levels_before >= 2:
		b.camp_tick(1.0, near)   # the members' spots are read (he walked 140 m since)
		animals.animals.erase(int(guard["id"]))
		check(b.fallen("bandit", guard["pos"]) == cell and (b.sites[cell]["levels"] as Array).size() == levels_before - 1 and bool(b.sites[cell]["lookout_down"]), "a killed lookout leaves the row")
		b.camp_tick(1.0, near)
		check(animals.animals.is_empty(), "no other bandit takes his post")

	check((guard["pos"] as Vector3).distance_to(guard["seat"]) <= 0.5, "he walks all the way back to the camp")

	# The camp: the lookout goes, the pit is laid again as the camp, the people come.
	clock[0] += days
	_traffic(b, spot, need + 1.0)
	b.tick()
	check(int(b.sites[cell]["stage"]) == BanditsScript.CAMP and animals.animals.is_empty(), "a busy road brings the camp and the lookout goes")
	b.camp_tick(1.0, near)
	check(laid.size() == 2 and (laid[1][4] as Vector3) == Vector3.INF and (laid[1][1] as Array).size() == (b.layout(cell)["lean_tos"] as Array).size() and (laid[1][1] as Array).size() > 0 and (laid[1][3] as Array).is_empty() and laid[1][2] == [301], "the camp is laid over the pit, with its Lean-tos")
	check(animals.animals.size() == b.sites[cell]["levels"].size() + int(b.sites[cell]["horses"]), "the whole camp is there (%d)" % animals.animals.size())
	clock[0] += days * 10.0
	b.tick()
	check(b.sites.has(cell) and int(b.sites[cell]["stage"]) == BanditsScript.CAMP, "a camp stays, however quiet the road")

	# A quiet road before the camp: the site sleeps, its pit and people go, and it can wake again.
	var quiet: BanditsScript = _sites()
	quiet.animals = animals
	quiet.clear_camp = func(camp_key, camp_ids): cleared.append([camp_key, camp_ids])
	var q_cell: Vector2i = _cell_with_site(quiet, 120)
	var q_spot: Vector2 = quiet.candidate(q_cell)
	_traffic(quiet, q_spot, need + 1.0)
	clock[0] += float(quiet.cfg["check_s"])
	check(quiet.tick() == [q_cell], "another site wakes")
	quiet.sites[q_cell]["stage"] = BanditsScript.LOOKOUT
	quiet._laid[q_cell] = [77]
	quiet._laid_stage[q_cell] = BanditsScript.SIGNS
	var lookout_id: int = animals.spawn("bandit", q_spot.x, q_spot.y)
	quiet._members[q_cell] = {lookout_id: {"level": 1, "pos": Vector3(q_spot.x, 50.0, q_spot.y), "horse": false}}
	cleared.clear()
	clock[0] += days * 4.0
	animals.animals[lookout_id]["gave_up"] = clock[0]   # the lookout gave up and is held: the site waits
	quiet.tick()
	check(quiet.sites.has(q_cell) and animals.animals.has(lookout_id), "a quiet road, a captive still held: the site does not sleep yet")
	animals.animals[lookout_id].erase("gave_up")
	clock[0] += float(quiet.cfg["check_s"])
	quiet.tick()
	check(not quiet.sites.has(q_cell) and cleared == [["%d,%d" % [q_cell.x, q_cell.y], [77]]] and not animals.animals.has(lookout_id), "a quiet road puts the site to sleep, its pit and lookout gone (%s)" % str(cleared))
	check(quiet.refusal(q_cell, q_spot, clock[0]) == "quiet road", "it sleeps like any candidate (%s)" % quiet.refusal(q_cell, q_spot, clock[0]))
	_traffic(quiet, q_spot, need + 1.0)
	clock[0] += float(quiet.cfg["check_s"])
	check(quiet.tick() == [q_cell] and int(quiet.sites[q_cell]["stage"]) == BanditsScript.SIGNS, "and wakes again, with signs first")

	# A site saved before the warnings (no stage) is read back as a camp.
	var dir: String = "user://test_bandit_warnings"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var old: FileAccess = FileAccess.open(dir + "/bandit_sites.json", FileAccess.WRITE)
	old.store_string(JSON.stringify({"version": 1, "stretches": {}, "sites": {"%d,%d" % [q_cell.x, q_cell.y]: {"x": q_spot.x, "z": q_spot.y, "woke": 5.0, "points": 40.0}}}))
	old.close()
	var read: BanditsScript = _sites(dir)
	check(read.sites.has(q_cell) and int(read.sites[q_cell]["stage"]) == BanditsScript.CAMP, "an older saved site is already a camp")


# Stage 3, the world side: the signs' pit is a cold fire pit carrying its prints to the client (a short list), and only a camp's pieces are
# taken away when it sleeps.
func _warning_items() -> void:
	var dir: String = "user://test_bandit_warning_items"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items: ItemScript = ItemScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _text): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items._goals_loaded = true
	var at: Vector3 = Vector3(9000.0, 10.0, 9000.0)
	var print_marks: Array = []

	for n in 40:
		print_marks.append([0.1 * n, 0.0, 1.0, 90.0])

	var road: Vector3 = at + Vector3(200.0, 0.0, 0.0)
	var ids: Array = items.lay_bandit_camp("6,6", at, [], [], print_marks, road)
	var pit: Dictionary = items._items[int(ids[0])]["fire"]
	check(ids.size() == 2 and int(pit["state"]) == ItemScript.FIRE_STATE_COLD and float(pit["burn_left"]) == 0.0 and not pit.has("tracks"), "the signs are a cold fire pit and a mark")
	var mark: Dictionary = items._items[int(ids[1])]
	var extra: Dictionary = items._fire_extra(mark)
	check((mark["pos"] as Vector3).is_equal_approx(road) and bool(extra["marks"]) and int(extra["camp"]) == 2 and (extra["tracks"] as Array).size() == ItemScript.BANDIT_TRACKS_MAX and extra["tracks"][0] == print_marks[0], "the mark at the road carries at most BANDIT_TRACKS_MAX prints")
	check(items._fire_extra(items._items[int(ids[0])]) == {"camp": 2}, "the pit's row is a bandit fire's")
	check(ItemScript._not_in_area(items._items[int(ids[0])]) and ItemScript._not_in_area(mark), "neither the pit nor the mark is saved")
	check(not items.building_near(road, 5.0) and items.building_near(at, 5.0), "the prints are not a building, the pit is")
	check(items._fire_under_pot(road) == -1, "no pot hangs on the prints")
	var camp: Array = items.lay_bandit_camp("6,6", at, [[at + Vector3(5.0, 0.0, 0.0), 180]], ids)
	check(not items._items.has(int(ids[0])) and not items._items.has(int(ids[1])) and camp.size() == 2 and not items._fire_extra(items._items[int(camp[0])]).has("tracks"), "the camp is laid over the pit, lit, without print_marks")
	items._items[999] = {"number": 1, "count": 1, "pos": at, "left": 1.0e9, "struct": {"kind": "foundation", "yaw": 0.0}}
	items.clear_bandit_camp("6,7", camp)
	check(items._items.has(int(camp[0])), "another camp's key takes nothing")
	items.clear_bandit_camp("6,6", camp + [999])
	check(not items._items.has(int(camp[0])) and not items._items.has(int(camp[1])) and items._items.has(999), "only the camp's own pieces are taken away")
	# A lost traveller's prints (server_lost.gd, lay_marks): marks like the bandit road mark, sent with "lost", never saved, cleared by key.
	items.lay_marks("lost_1", [[road, print_marks], [road + Vector3(30.0, 0.0, 0.0), print_marks.slice(0, 3)]])
	var lost_ids: Array = items._lost_marks.get("lost_1", [])
	var lost_extra: Dictionary = items._fire_extra(items._items[int(lost_ids[0])]) if lost_ids.size() == 2 else {}
	check(lost_ids.size() == 2 and bool(lost_extra.get("lost", false)) and bool(lost_extra.get("marks", false)) and (lost_extra.get("tracks", []) as Array).size() == ItemScript.BANDIT_TRACKS_MAX
		and ItemScript._not_in_area(items._items[int(lost_ids[0])]), "a lost traveller's marks: sent with lost and their prints, never saved")
	items.lay_marks("lost_1", [[road, print_marks.slice(0, 2)]])
	check(not items._items.has(int(lost_ids[0])) and not items._items.has(int(lost_ids[1])) and (items._lost_marks["lost_1"] as Array).size() == 1, "laid again: the old marks go")
	var last_mark: int = int(items._lost_marks["lost_1"][0])
	items.clear_marks("lost_1")
	check(not items._items.has(last_mark) and not items._lost_marks.has("lost_1"), "cleared by key")

	# The client draws the prints under the pit, one mesh for them all.
	var look: Node3D = TrackLookScript.make(print_marks.slice(0, 3))
	var mmi: MultiMeshInstance3D = look as MultiMeshInstance3D
	check(mmi != null and mmi.multimesh.instance_count == 3 and mmi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "the client draws each print once")
	look.free()


# Stage 5, clearing a camp: a bandit beaten under surrender_share gives up and drops his weapon, is tied, follows, slips free past the slack or
# after a game hour, and is handed to a guard for a bounty by level; the last bandit gone clears the camp, which dissolves and stays dormant.
func _clearing_camp() -> void:
	var dir: String = "user://test_bandit_clearing"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	clock[0] = 900000.0
	var b: BanditsScript = _sites(dir)
	var animals = AnimalsScript.new()
	animals.ground_height = func(_x, _z): return 50.0
	animals.blocked = func(_x, _z): return false
	animals.player_positions = func(): return []
	animals.setup()
	animals.traits = false

	for sp in animals.cfg["species"]:
		animals.cfg["species"][sp]["target_per_player"] = 0   # the animals' tick below spawns nothing: only the camp's own people and horses

	animals.cfg["wolves"]["cell_share"] = 0.0
	b.animals = animals
	animals.bandit_camps = b
	var players: Array = []
	animals.big_game.player_info = func(): return players
	var c: Dictionary = b.cfg["clearing"]
	var cell: Vector2i = _cell_with_site(b, 150)
	var spot: Vector2 = b.candidate(cell)
	b.sites[cell] = {"x": spot.x, "z": spot.y, "woke": clock[0], "points": 40.0, "levels": [1, 2], "horses": 2}
	var dropped: Array = []
	var said: Array = []
	var paid: Array = []
	var cleared: Array = []
	b.lay_camp = func(_camp_key, _camp_fire, _camp_lean_tos, _camp_old, _camp_tracks, _camp_tracks_at): return [400]
	b.laid_still = func(_ids): return true
	b.clear_camp = func(camp_key, camp_ids): cleared.append([camp_key, camp_ids])
	b.drop_gear = func(gear_key, _gear_at): dropped.append(gear_key)
	b.tell = func(_peer, text): said.append(str(text))
	b.pay_bounty = func(peer, copper): paid.append([peer, copper])
	var guard: Vector3 = Vector3(spot.x + 60.0, 50.0, spot.y)
	b.guards_at = func(): return [guard]
	var near: Array = [Vector3(spot.x + 20.0, 50.0, spot.y)]
	b.camp_tick(1.0, near)
	var bandits: Array = animals.animals.values().filter(func(a): return a["sp"] == "bandit")
	check(bandits.size() == 2, "the camp's two bandits are there (%d)" % bandits.size())
	var low: Dictionary = bandits.filter(func(a): return int(a["level"]) == 1)[0]
	var high: Dictionary = bandits.filter(func(a): return int(a["level"]) == 2)[0]
	var low_id: int = int(low["id"])

	# Giving up: not at half health, at under surrender_share.
	animals.damage(low_id, float(low["hp"]) * 0.5, 7)
	check(not low.has("gave_up") and dropped.is_empty(), "a bandit at half health fights on")
	animals.damage(low_id, float(low["hp_max"]) * (0.5 - float(c["surrender_share"]) + 0.05), 7)
	check(low.has("gave_up") and int(low["state"]) == BanditsScript.SIT, "under surrender_share he gives up and sits")
	check(dropped == [b.gear_of(1)[0]], "he throws down his weapon, only it (%s)" % str(dropped))
	check(said.any(func(t): return str(t).contains("gives up")), "the player is told how to tie him")
	var sat: Vector3 = low["pos"]

	for n in 8:
		b.step(low, 0.25)

	animals.damage(low_id, 0.5, 7)
	check(low.has("gave_up") and int(low["state"]) == BanditsScript.SIT and (low["pos"] as Vector3).distance_to(sat) < 0.01, "he stays sitting, a blow more and he does not fight back")

	# Tying and leading.
	check(not b.bind(int(high["id"]), 7), "a bandit still fighting cannot be tied")
	check(b.bind(low_id, 7) and not b.bind(low_id, 8), "one who gave up is tied, once")
	players.append({"peer": 7, "pos": low["pos"] + Vector3(10.0, 0.0, 0.0)})

	for n in 80:
		b.step(low, 0.25)

	var lead: float = Vector2(players[0]["pos"].x - low["pos"].x, players[0]["pos"].z - low["pos"].z).length()
	check(lead <= float(c["follow_m"]) + 0.5 and lead >= float(c["follow_m"]) - 0.5, "he follows his captor and stops behind him (%.2f m)" % lead)
	players[0]["pos"] = low["pos"] + Vector3(float(c["lead_slack_m"]) + 5.0, 0.0, 0.0)
	said.clear()
	b.step(low, 0.25)
	check(not low.has("gave_up") and not low.has("bound_by") and said.any(func(t): return str(t).contains("pulled free")), "led past lead_slack_m he pulls free (%s)" % str(said))
	b.step(low, 0.25)
	check(int(low["state"]) == AnimalsScript.HOP, "and walks back to his camp")
	animals.damage(low_id, 0.5, 7)
	check(low.has("gave_up") and dropped.size() == 1, "badly hurt still: one more blow and he gives up again, with no second weapon")

	# Led, his time to slip free does not run (coordinator 22 Dec 2026: a camp is 1500 m+ from Edda); not led, he slips free after a game hour.
	b.bind(low_id, 7)
	players[0]["pos"] = low["pos"] + Vector3(1.0, 0.0, 0.0)
	clock[0] += float(c["escape_game_hours"]) * 3600.0 - 10.0
	b.step(low, 0.25)
	check(low.has("bound_by"), "tied for under a game hour he stays")
	said.clear()
	clock[0] += 20.0
	b.step(low, 0.25)
	check(low.has("bound_by") and said.is_empty(), "led by his captor, he is still tied after a game hour (%s)" % str(said))
	clock[0] += float(c["escape_game_hours"]) * 3600.0 * 3.0
	b.step(low, 0.25)
	check(low.has("bound_by"), "and after four game hours of leading")
	b._set_free(low, -1, "")
	animals.damage(low_id, 0.5, 7)
	check(low.has("gave_up") and not low.has("bound_by"), "beaten again, he gives up and is not tied")
	said.clear()
	clock[0] += float(c["escape_game_hours"]) * 3600.0 + 10.0
	b.step(low, 0.25)
	check(not low.has("gave_up"), "not tied and not led: after a game hour he gets up and goes")

	# His captor's line drops (parked): he waits, tied where he stands, however far off they were parked, up to a game day (below); his time
	# to slip free runs again only once they are back (coordinator's ruling, 23 Nov 2026).
	animals.damage(low_id, 0.5, 7)
	b.bind(low_id, 7)
	var parked: Array = [true]
	b.captor_absent = func(peer): return int(peer) == 7 and parked[0]
	var kept: Array = players.duplicate()
	players.clear()   # a parked player is out of the players' list
	low["pos"] = high["pos"] + Vector3(400.0, 0.0, 0.0)   # led off before the line dropped: over despawn_m from the one other player
	var tied_at: Vector3 = low["pos"]
	var other_player: Vector3 = high["pos"] - Vector3(250.0, 0.0, 0.0)   # near enough that his camp mate stays, 650 m from him
	animals.player_positions = func(): return [other_player]
	said.clear()

	for n in 12:   # the game clock runs on while they are away, three game hours in all
		for t in 4:
			animals.tick(0.25)

		b.step(low, 0.25)
		clock[0] += float(c["escape_game_hours"]) * 3600.0 * 0.25

	check(animals.animals.has(low_id) and animals.animals.has(int(high["id"])), "no player within despawn_m of him: still kept for his parked captor")
	check(low.has("bound_by") and int(low["bound_by"]) == 7 and (low["pos"] as Vector3).distance_to(tied_at) < 0.01 and said.is_empty(), "his captor's line dropped: he waits, tied where he stands, three game hours on (%s)" % str(said))
	animals.player_positions = func(): return []
	b.captor_back(7, 9)   # rejoined on a new connection before the old line timed out: that is the captor back
	check(int(low["bound_by"]) == 9, "a rejoin on a new connection takes the captive over (%d)" % int(low["bound_by"]))
	b.captor_back(9, 7)
	parked[0] = false
	players.append_array(kept)
	players[0]["pos"] = low["pos"] + Vector3(1.0, 0.0, 0.0)
	b.step(low, 0.25)
	check(low.has("bound_by") and not low.has("held_at"), "the captor back: still his captive, the time away not counted")
	clock[0] += float(c["escape_game_hours"]) * 3600.0 + 10.0
	b.step(low, 0.25)
	check(low.has("bound_by"), "and a game hour more with them back, leading him: still tied")
	b._set_free(low, -1, "")

	# A captor away a whole game day (one real hour): he waits no longer and goes free (coordinator, 19 Dec 2026, TODO Other work 9).
	animals.damage(low_id, 0.5, 7)
	b.bind(low_id, 7)
	parked[0] = true
	b.step(low, 0.25)
	clock[0] += float(c["absent_captor_game_hours"]) * 3600.0 - 60.0
	b.step(low, 0.25)
	check(low.has("bound_by") and b.is_held(low), "a captor away just under a game day: still waited for")
	clock[0] += 120.0
	b.step(low, 0.25)
	check(not low.has("bound_by") and not low.has("held_from"), "a captor away a full game day: he goes free")
	parked[0] = false
	b.captor_absent = Callable()

	# The bounty: led to the guard.
	animals.damage(low_id, 0.5, 7)
	b.bind(low_id, 7)
	low["pos"] = guard + Vector3(float(c["guard_m"]) - 1.0, 0.0, 0.0)
	players[0]["pos"] = guard + Vector3(float(c["guard_m"]) - 2.0, 0.0, 0.0)
	b.step(low, 0.25)
	check(not animals.animals.has(low_id) and paid == [[7, int(c["bounty_copper_per_level"])]], "by the guard he is taken and his captor paid by level (%s)" % str(paid))
	check(b.sites[cell]["levels"] == [2] and not b.sites[cell].has("cleared_at"), "he leaves his camp's row; the camp is not cleared while one is left")

	# The last one killed: the camp is cleared, dissolves dissolve_game_days later and stays dormant quiet_game_days.
	var high_pos: Vector3 = high["pos"]
	animals.damage(int(high["id"]), float(high["hp"]) * 10.0, 7)
	check(not animals.animals.has(int(high["id"])), "the last bandit is killed")
	dropped.clear()
	check(b.fallen("bandit", high_pos) == cell and dropped == b.gear_of(2), "an armed bandit killed drops all his gear (%s)" % str(dropped))
	check(b.sites[cell].has("cleared_at") and (b.sites[cell]["levels"] as Array).is_empty(), "no bandit left: the camp is cleared")
	var read: BanditsScript = _sites(dir)
	check(read.sites.has(cell) and read.sites[cell].has("cleared_at"), "a cleared camp is saved so")
	var cleared_at: float = float(b.sites[cell]["cleared_at"])
	var days: float = float(c["dissolve_game_days"]) * BanditsScript.GAME_DAY_S
	clock[0] = cleared_at + days - 10.0
	b.tick()
	check(b.sites.has(cell), "it stands until dissolve_game_days")
	clock[0] = cleared_at + days + float(b.cfg["check_s"])
	b.tick()
	var horses_left: int = animals.animals.values().filter(func(a): return a["sp"] == "horse").size()
	check(not b.sites.has(cell) and cleared == [["%d,%d" % [cell.x, cell.y], [400]]] and horses_left == 0, "then it dissolves: pieces and horses gone (%s, %d horses)" % [str(cleared), horses_left])
	_traffic(b, spot, float(b.cfg["wake_points"]) + 1.0)
	check(b.refusal(cell, spot, clock[0]) == "dormant", "a dissolved site stays dormant, however busy the road")
	check(_sites(dir).dormant.has(cell), "the quiet time is saved")
	clock[0] += float(c["quiet_game_days"]) * BanditsScript.GAME_DAY_S
	_traffic(b, spot, float(b.cfg["wake_points"]) + 1.0)
	check(b.refusal(cell, spot, clock[0]) == "", "after quiet_game_days it may wake again (%s)" % b.refusal(cell, spot, clock[0]))


# Stage 5, the world side: a strike with Rope or Twine in hand ties a bandit who gave up (one is used, no blow lands); any other item strikes.
func _tying_strike() -> void:
	var dir: String = "user://test_bandit_tying"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items: ItemScript = ItemScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _text): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items._goals_loaded = true
	items.peer_connected_hello(1, "bandit-test-key2")
	items.report_position(1, Vector3(100.0, 10.0, 100.0))
	var struck: Array = []
	var tie: Array = [true]
	items.hit_animal = func(_peer, _origin, _dir, _reach, _amount):
		struck.append(1)
		return {}
	items.bind_animal = func(_peer, _origin, _dir, _reach): return tie[0]
	var inv = items.inventory_of(1)
	var rope: int = items.table.number_of("rope")
	inv.add(rope, 2)
	var slot: int = inv.numbers.find(rope)
	items._strike(1, inv, slot, Vector3(1.0, 0.0, 0.0))
	check(inv.count_of(rope) == 1 and struck.is_empty(), "a rope strike at a bandit who gave up ties him: one rope used, no blow")
	tie[0] = false
	items._last_strike.clear()
	items._strike(1, inv, slot, Vector3(1.0, 0.0, 0.0))
	check(inv.count_of(rope) == 1 and struck.size() == 1, "at anything else the rope strikes as any item")


# Stage 5: a bandit who gave up mid-warning stops at once; one who threw down his weapon is remembered with the camp (saved), so the bandit
# made again after a despawn drops no second weapon, and a kill then drops only his clothes.
func _surrender_kept() -> void:
	clock[0] = 950000.0
	var b: BanditsScript = _sites()
	var animals = AnimalsScript.new()
	animals.ground_height = func(_x, _z): return 50.0
	animals.blocked = func(_x, _z): return false
	animals.player_positions = func(): return []
	animals.setup()
	animals.traits = false
	b.animals = animals
	animals.bandit_camps = b
	var players: Array = []
	animals.big_game.player_info = func(): return players
	var cell: Vector2i = _cell_with_site(b, 180)
	var spot: Vector2 = b.candidate(cell)
	b.sites[cell] = {"x": spot.x, "z": spot.y, "woke": clock[0], "points": 40.0, "levels": [1], "horses": 0}
	var dropped: Array = []
	b.lay_camp = func(_camp_key, _camp_fire, _camp_lean_tos, _camp_old, _camp_tracks, _camp_tracks_at): return [500]
	b.laid_still = func(_ids): return true
	b.drop_gear = func(gear_key, _gear_at): dropped.append(gear_key)
	var near: Array = [Vector3(spot.x + 20.0, 50.0, spot.y)]
	b.camp_tick(1.0, near)
	var one: Dictionary = animals.animals.values()[0]
	players.append({"peer": 9, "pos": one["pos"] + Vector3(2.0, 0.0, 0.0)})
	animals.big_game.warn(one, players[0]["pos"], -1.0, true)
	check(animals.big_game.handles(one), "he is warning the player off")
	animals.damage(int(one["id"]), float(one["hp"]) * 0.9, 9)
	check(one.has("gave_up") and int(one["state"]) == BanditsScript.SIT and not animals.big_game.handles(one), "beaten down mid-warning he gives up at once, no charge")
	check(dropped.size() == 1 and b.sites[cell]["disarmed"] == [1], "his weapon is down and the camp remembers it")

	# He slips free, goes with the animals (no player near) and is made again on return at his seat: no weapon to drop a second time.
	b._set_free(one, 9, "")
	animals.animals.clear()
	b.camp_tick(1.0, near)
	var again: Dictionary = animals.animals.values()[0]
	animals.damage(int(again["id"]), float(again["hp"]) * 0.9, 9)
	check(again.has("gave_up") and dropped.size() == 1, "made again, he gives up with no second weapon (%s)" % str(dropped))
	var at: Vector3 = again["pos"]
	animals.damage(int(again["id"]), float(again["hp"]) * 10.0, 9)
	dropped.clear()
	check(b.fallen("bandit", at) == cell and dropped == b.gear_of(1).slice(1) and (b.sites[cell]["disarmed"] as Array).is_empty(), "killed, he drops only his clothes (%s)" % str(dropped))


# A raid at night (BANDIT-39..42): four bandits keep two on watch out on their posts and two asleep by the fire; one sleeper struck with rope
# is tied with no fight, drops his weapon and counts for the goal, and nobody wakes; a watchman who senses a player wakes the camp, told to the
# players near, and a woken bandit cannot be tied asleep; by day a blow at one brings his free camp-mates at the striker.
func _night_raid() -> void:
	clock[0] = 960000.0
	var b: BanditsScript = _sites()
	var animals = AnimalsScript.new()
	animals.ground_height = func(_x, _z): return 50.0
	animals.blocked = func(_x, _z): return false
	animals.player_positions = func(): return []
	animals.setup()
	animals.traits = false
	var hour: Array = [23.0]
	animals.hour_now = func(): return hour[0]
	b.animals = animals
	animals.bandit_camps = b
	var players: Array = []
	animals.big_game.player_info = func(): return players
	var cell: Vector2i = _cell_with_site(b, 190)
	var spot: Vector2 = b.candidate(cell)
	b.sites[cell] = {"x": spot.x, "z": spot.y, "woke": clock[0], "points": 40.0, "levels": [1, 1, 1, 1], "horses": 0}
	var dropped: Array = []
	var said: Array = []
	var goals: Array = []
	b.lay_camp = func(_camp_key, _camp_fire, _camp_lean_tos, _camp_old, _camp_tracks, _camp_tracks_at): return [600]
	b.laid_still = func(_ids): return true
	b.drop_gear = func(gear_key, _gear_at): dropped.append(gear_key)
	b.tell = func(_peer, text): said.append(str(text))
	b.goal_event = func(peer, event): goals.append([peer, event])
	b.camp_tick(1.0, [Vector3(spot.x + 100.0, 50.0, spot.y)])
	var bandits: Array = animals.animals.values().filter(func(a): return a["sp"] == "bandit")
	check(bandits.size() == 4, "the camp's four bandits are there (%d)" % bandits.size())

	for n in 80:
		for a in bandits:
			b.step(a, 0.25)

	var watch: Array = bandits.filter(func(a): return a.has("night_post"))
	var asleep: Array = bandits.filter(func(a): return int(a["state"]) == BanditsScript.LIE)
	check(watch.size() == 2 and watch.all(func(a): return int(a["state"]) == AnimalsScript.ALERT and (a["pos"] as Vector3).distance_to(a["night_post"]) <= 0.5), "four bandits: two stand watch out on their posts at night")
	check(watch.all(func(a): return Vector2(a["pos"].x, a["pos"].z).distance_to(spot) > float(b.cfg["camp"]["night"]["watch_m"]) - 0.6), "the posts are watch_m out from the fire")
	check(asleep.size() == 2, "the other two sleep by the fire (%d)" % asleep.size())
	check(not b.bind(int(watch[0]["id"]), 7), "a watchman cannot be tied: he is awake")

	# A sleeper tied with rope: no fight, his weapon down, the goal counted, the other sleeper sleeps on.
	var first: Dictionary = asleep[0]
	var second: Dictionary = asleep[1]
	check(b.bind(int(first["id"]), 7) and first.has("gave_up") and int(first["bound_by"]) == 7, "a sleeper struck with rope is tied")
	check(dropped == [b.gear_of(1)[0]] and goals == [[7, "bandit_night"]], "his weapon lies where he slept and the goal counts (%s, %s)" % [str(dropped), str(goals)])
	said.clear()   # "You tie the bandit..." to the one who tied him
	b.step(second, 0.25)
	check(int(second["state"]) == BanditsScript.LIE and said.is_empty(), "nobody else wakes")

	# A player the watch senses: the camp wakes, the players near are told, and a woken one cannot be tied asleep.
	players.append({"peer": 7, "pos": watch[0]["pos"] + Vector3(15.0, 0.0, 0.0)})
	b.step(watch[0], 0.25, 15.0)
	b.step(second, 0.25)
	check(int(second["state"]) == BanditsScript.SIT and said.any(func(t): return str(t).contains("camp is awake")), "a watchman who senses a player wakes the camp (%s)" % str(said))
	check(not b.bind(int(second["id"]), 7), "a woken bandit cannot be tied asleep")
	b.step(second, 0.25, 30.0)
	check(int(second["state"]) == BanditsScript.SIT, "and he stays up")
	clock[0] += float(b.cfg["camp"]["night"]["roused_game_hours"]) * 3600.0 + 10.0
	b.step(second, 0.25)
	check(int(second["state"]) == BanditsScript.LIE, "after roused_game_hours he sleeps again")
	b.step(second, 0.25, 3.0)
	check(int(second["state"]) == BanditsScript.SIT, "a player sensed within sleeper_wake_m wakes him")

	# By day a blow at one brings his free camp-mates at the striker; the tied one stays out of it.
	hour[0] = 12.0
	players[0]["pos"] = second["pos"] + Vector3(3.0, 0.0, 0.0)
	animals.damage(int(second["id"]), 1.0, 7)
	check(watch.all(func(a): return animals.big_game.handles(a)), "by day a blow brings his camp-mates at the striker")
	check(not animals.big_game.handles(first), "the tied one does not join")


# A restart keeps the bandits who gave up (the coordinator, 23 Nov 2026: every restart lost them): one tied and led off, one sitting where he
# gave up. Each is made again where he was once a player comes near him, given up still and his time to slip free part spent; the tied one
# waits for his captor (never despawned, his time not running) until that character joins, then follows them. The camp's others come again
# at their seats, no level made twice. An old file has no captives and loads as ever.
func _captive_world(dir: String, players: Array, near_at: Array) -> Array:
	var b: BanditsScript = _sites(dir)
	var animals = AnimalsScript.new()
	animals.ground_height = func(_x, _z): return 50.0
	animals.blocked = func(_x, _z): return false
	animals.player_positions = func(): return near_at
	animals.setup()
	animals.traits = false

	for sp in animals.cfg["species"]:
		animals.cfg["species"][sp]["target_per_player"] = 0

	animals.cfg["wolves"]["cell_share"] = 0.0
	b.animals = animals
	animals.bandit_camps = b
	animals.big_game.player_info = func(): return players
	b.key_of = func(peer): return {7: "captorkey007", 8: "otherkey008"}.get(int(peer), "")
	b.lay_camp = func(_camp_key, _camp_fire, _camp_lean_tos, _camp_old, _camp_tracks, _camp_tracks_at): return [600]
	b.laid_still = func(_ids): return true
	b.drop_gear = func(_gear_key, _gear_at): pass
	b.tell = func(_peer, _text): pass
	b.guards_at = func(): return []
	return [b, animals]


func _captives_restart() -> void:
	var dir: String = "user://test_bandit_captives"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	clock[0] = 990000.0
	var players: Array = []
	var near_at: Array = []
	var made: Array = _captive_world(dir, players, near_at)
	var b: BanditsScript = made[0]
	var animals = made[1]
	var c: Dictionary = b.cfg["clearing"]
	var escape: float = float(c["escape_game_hours"]) * 3600.0
	var cell: Vector2i = _cell_with_site(b, 210)
	var spot: Vector2 = b.candidate(cell)
	b.sites[cell] = {"x": spot.x, "z": spot.y, "woke": clock[0], "points": 40.0, "levels": [1, 1, 2], "horses": 0}   # two of level 1
	var camp_near: Vector3 = Vector3(spot.x + 20.0, 50.0, spot.y)
	b.camp_tick(1.0, [camp_near])
	var men: Array = animals.animals.values()
	var tied: Dictionary = men.filter(func(a): return int(a["level"]) == 1)[0]
	var sitter: Dictionary = men.filter(func(a): return int(a["level"]) == 2)[0]
	animals.damage(int(tied["id"]), float(tied["hp"]) * 0.9, 7)
	animals.damage(int(sitter["id"]), float(sitter["hp"]) * 0.9, 7)
	check(tied.has("gave_up") and sitter.has("gave_up") and b.bind(int(tied["id"]), 7), "two give up; one is tied by player 7")
	var led_to: Vector3 = Vector3(spot.x + 600.0, 50.0, spot.y)   # led well away from the camp (over spawn_m)
	tied["pos"] = led_to
	players.append({"peer": 7, "pos": led_to + Vector3(2.0, 0.0, 0.0)})
	var sat_at: Vector3 = sitter["pos"]
	var hurt_hp: float = float(tied["hp"])
	var spent_s: float = escape * 0.4
	clock[0] += spent_s
	b.save()   # the shutdown save

	# The restart: a new server reads the file.
	players.clear()
	var players2: Array = []
	var near2: Array = []
	made = _captive_world(dir, players2, near2)
	var b2: BanditsScript = made[0]
	var animals2 = made[1]
	var saved: Array = b2.sites.get(cell, {}).get("captives", [])
	check(saved.size() == 2, "both who gave up are saved (%d)" % saved.size())
	var row1: Array = saved.filter(func(m): return int(m["level"]) == 1)
	check(row1.size() == 1 and str(row1[0]["captor"]) == "captorkey007" and absf(float(row1[0]["spent"]) - spent_s) < 2.0 and Vector2(float(row1[0]["x"]), float(row1[0]["z"])).distance_to(Vector2(led_to.x, led_to.z)) < 0.01,
		"the tied one with his captor's character, where he was led and his time spent (%s)" % str(row1))
	check(saved.filter(func(m): return int(m["level"]) == 2 and str(m["captor"]) == "").size() == 1, "the sitter, untied")
	b2.save()
	check(_sites(dir).sites[cell].get("captives", []).size() == 2, "saved again before anyone comes near: still both")

	# Someone comes to the camp: its others at their seats, the sitter where he sat; the led-off one is far from them and waits unmade.
	b2.camp_tick(1.0, [camp_near])
	b2.camp_tick(1.0, [camp_near])   # and again: nothing made twice
	var at_camp: Array = animals2.animals.values()
	check(at_camp.size() == 2 and at_camp.filter(func(a): return int(a["level"]) == 1 and not a.has("gave_up")).size() == 1,
		"the camp: one level 1 at his seat (the other is the captive) and the sitter (%s)" % str(at_camp.map(func(a): return int(a["level"]))))
	var sitter2: Dictionary = at_camp.filter(func(a): return int(a["level"]) == 2)[0]
	check(sitter2.has("gave_up") and not sitter2.has("bound_by") and Vector2(sitter2["pos"].x, sitter2["pos"].z).distance_to(Vector2(sat_at.x, sat_at.z)) < 0.01, "the sitter is made where he sat, given up still")
	var spare: Dictionary = at_camp.filter(func(a): return int(a["level"]) == 1)[0]
	var drops: Array = []
	b2.drop_gear = func(gear_key, _gear_at): drops.append(gear_key)
	animals2.damage(int(sitter2["id"]), 0.5, 8)
	check(sitter2.has("gave_up") and drops.is_empty(), "a blow at the sitter: given up still, no second weapon")
	var spare_hp: float = float(spare["hp"])
	animals2.damage(int(spare["id"]), spare_hp * 0.9, 8)
	check(spare.has("gave_up") and drops == [b2.gear_of(1)[0]], "the other level 1 still has his weapon to throw down (%s)" % str(drops))
	b2._set_free(spare, -1, "")   # (he is let go again for the rest of the walk)

	# The sitter goes with the animals (nobody near): kept, and in the next save.
	near2.clear()

	for t in 4:
		animals2.tick(0.25)

	b2.camp_tick(1.0, [])
	check(not animals2.animals.has(int(sitter2["id"])) and b2.sites[cell].get("captives", []).filter(func(m): return int(m["level"]) == 2).size() == 1, "the sitter goes with the animals and is kept")
	check(not animals2.animals.has(int(spare["id"])) and b2.sites[cell].get("captives", []).filter(func(m): return int(m["level"]) == 1).size() == 1, "the one let go is not kept as a captive (only the led-off one is)")
	b2.save()
	check(_sites(dir).sites[cell].get("captives", []).filter(func(m): return int(m["level"]) == 2).size() == 1, "and saved")

	# Player 8 (not the captor) walks by where he was led: he is made there, tied and waiting for his captor.
	b2.camp_tick(1.0, [led_to + Vector3(30.0, 0.0, 0.0)])
	var tied2: Array = animals2.animals.values().filter(func(a): return int(a["level"]) == 1 and a.has("gave_up"))
	check(tied2.size() == 1, "the led-off one is made once a player is near him")
	var t2: Dictionary = tied2[0]
	check(int(t2.get("bound_by", 0)) == -1 and str(t2.get("bound_key", "")) == "captorkey007" and b2.is_held(t2) and is_equal_approx(float(t2["hp"]), hurt_hp), "tied, waiting for his captor, as hurt as he was")
	check(not b2.bind(int(t2["id"]), 8), "player 8 cannot tie him to themselves")

	for n in 8:
		for t in 4:
			animals2.tick(0.25)

		b2.step(t2, 0.25)
		clock[0] += escape * 0.25

	b2.step(t2, 0.25)   # the server steps him every frame: the last of the time away counted as held too
	check(animals2.animals.has(int(t2["id"])) and t2.has("bound_by") and Vector2(t2["pos"].x, t2["pos"].z).distance_to(Vector2(led_to.x, led_to.z)) < 0.01, "two game hours with his captor away: he waits, tied where he was, and is not despawned")
	b2.save()
	check(_sites(dir).sites[cell].get("captives", []).filter(func(m): return int(m["level"]) == 1 and str(m["captor"]) == "captorkey007").size() == 1, "saved again while he waits: still tied to his captor")

	# The captor joins far off: he is not pulled free, he waits on; once they are near him he is theirs and follows.
	players2.append({"peer": 7, "pos": t2["pos"] + Vector3(float(c["lead_slack_m"]) + 20.0, 0.0, 0.0)})
	b2.step(t2, 0.25)
	check(int(t2["bound_by"]) == -1 and b2.is_held(t2), "his captor on but %.0f m off: he waits on" % (float(c["lead_slack_m"]) + 20.0))
	players2[0]["pos"] = t2["pos"] + Vector3(6.0, 0.0, 0.0)
	b2.step(t2, 0.25)
	check(int(t2["bound_by"]) == 7 and not b2.is_held(t2), "they come near: tied to them again")

	for n in 40:
		b2.step(t2, 0.25)

	var lead: float = Vector2(players2[0]["pos"].x - t2["pos"].x, players2[0]["pos"].z - t2["pos"].z).length()
	check(t2.has("bound_by") and lead <= float(c["follow_m"]) + 0.5, "and he follows them (%.2f m)" % lead)
	clock[0] += escape - spent_s - 30.0
	b2.step(t2, 0.25)
	check(t2.has("bound_by"), "the time away not counted: tied until his game hour is spent")

	# The sitter's time ran on while he was not made: past his hour he is let go, and his level comes back at a seat with the camp.
	b2.camp_tick(1.0, [])
	check(b2.sites[cell].get("captives", []).is_empty(), "the untied sitter's hour is over: no longer kept")

	# Handed to the guard: out of the camp and out of the file.
	var guard: Vector3 = t2["pos"] + Vector3(float(c["guard_m"]) - 1.0, 0.0, 0.0)
	var paid: Array = []
	b2.guards_at = func(): return [guard]
	b2.pay_bounty = func(peer, copper): paid.append([peer, copper])
	players2[0]["pos"] = guard + Vector3(1.0, 0.0, 0.0)
	b2.step(t2, 0.25)
	check(paid == [[7, int(c["bounty_copper_per_level"])]] and b2.sites[cell]["levels"] == [1, 2], "the restored captive handed over: his captor paid, one level 1 gone (%s)" % str(b2.sites[cell]["levels"]))
	var after: BanditsScript = _sites(dir)
	check(not after.sites[cell].has("captives") and after.sites[cell]["levels"] == [1, 2], "the file: no captive left, the levels as they are")

	# A captor who quits (no longer on) while nobody else is near: he goes with the animals untied, and his hour runs on.
	var quit_dir: String = "user://test_bandit_captives_quit"
	DirAccess.make_dir_recursive_absolute(quit_dir)

	for file in DirAccess.get_files_at(quit_dir):
		DirAccess.remove_absolute(quit_dir + "/" + file)

	var qp: Array = []
	var qn: Array = []
	made = _captive_world(quit_dir, qp, qn)
	var qb: BanditsScript = made[0]
	var qa = made[1]
	var on_now: Dictionary = {7: "captorkey007"}
	qb.key_of = func(peer): return str(on_now.get(int(peer), ""))
	qb.sites[cell] = {"x": spot.x, "z": spot.y, "woke": clock[0], "points": 40.0, "levels": [1], "horses": 0}
	qb.camp_tick(1.0, [camp_near])
	var q: Dictionary = qa.animals.values()[0]
	qa.damage(int(q["id"]), float(q["hp"]) * 0.9, 7)
	qb.bind(int(q["id"]), 7)
	qb.camp_tick(1.0, [camp_near])
	on_now.clear()   # the captor quit
	for t in 4:
		qa.tick(0.25)   # nobody near: he goes with the animals
	qb.camp_tick(1.0, [])
	var kept_q: Array = qb.sites[cell].get("captives", [])
	check(not qa.animals.has(int(q["id"])) and kept_q.size() == 1 and str(kept_q[0]["captor"]) == "", "his captor quit: kept untied, not waiting for a player who left (%s)" % str(kept_q))
	clock[0] += escape + 10.0
	qb.camp_tick(1.0, [camp_near])
	check(not qb.sites[cell].has("captives") and qa.animals.values().size() == 1 and not (qa.animals.values()[0] as Dictionary).has("gave_up"), "his hour over, he is back at his seat as one of the camp")

	# An old file (no captives) loads with none, and the camp is made whole.
	var old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/bandit_sites.json"))
	var f: FileAccess = FileAccess.open(dir + "/bandit_sites.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(old))
	f.close()
	made = _captive_world(dir, [], [])
	check(not (made[0] as BanditsScript).sites[cell].has("captives"), "a file from before has no captives")
	(made[0] as BanditsScript).camp_tick(1.0, [camp_near])
	check((made[1].animals.values() as Array).size() == 2 and (made[1].animals.values() as Array).all(func(a): return not a.has("gave_up")), "and its camp is made whole, as ever (%d)" % (made[1].animals.values() as Array).size())


# Stage 5b: a camp horse is claimed with Rope or Twine only once its camp has no bandit left; it is then that player's companion (saved in
# companions.json, made again beside them on return), no longer in the camp's row, so the camp's dissolving does not take it.
func _claimed_horses() -> void:
	var dir: String = "user://test_bandit_horses"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	clock[0] = 990000.0
	var b: BanditsScript = _sites(dir)
	var animals = AnimalsScript.new()
	animals.ground_height = func(_x, _z): return 50.0
	animals.blocked = func(_x, _z): return false
	animals.player_positions = func(): return []
	animals.setup()
	animals.traits = false
	b.animals = animals
	animals.bandit_camps = b
	var players: Array = []
	animals.big_game.player_info = func(): return players
	animals.companions.peer_key = func(peer): return "rider" if int(peer) == 4 else ""
	animals.companions.game_seconds = func(): return clock[0]
	animals.companions.store_dir = dir
	var said: Array = []
	var cell: Vector2i = _cell_with_site(b, 210)
	var spot: Vector2 = b.candidate(cell)
	b.sites[cell] = {"x": spot.x, "z": spot.y, "woke": clock[0], "points": 40.0, "levels": [1], "horses": 2}
	b.lay_camp = func(_camp_key, _camp_fire, _camp_lean_tos, _camp_old, _camp_tracks, _camp_tracks_at): return [600]
	b.laid_still = func(_ids): return true
	b.clear_camp = func(_camp_key, _camp_ids): pass
	b.drop_gear = func(_gear_key, _gear_at): pass
	b.tell = func(_peer, text): said.append(str(text))
	var near: Array = [Vector3(spot.x + 20.0, 50.0, spot.y)]
	b.camp_tick(1.0, near)
	var horses: Array = animals.animals.values().filter(func(h): return h["sp"] == "horse")
	var man: Dictionary = animals.animals.values().filter(func(m): return m["sp"] == "bandit")[0]
	check(horses.size() == 2, "the camp has its two horses")
	var first: int = int(horses[0]["id"])
	var second: int = int(horses[1]["id"])
	check(not b.claim_horse(first, 4), "a horse is not claimed while a bandit of its camp is left")
	check(not b.claim_horse(int(man["id"]), 4), "a bandit is not a horse to claim")
	animals.damage(int(man["id"]), float(man["hp"]) * 10.0, 4)
	b.fallen("bandit", man["pos"])
	check((b.sites[cell]["levels"] as Array).is_empty(), "the last bandit killed: the camp is empty")
	check(not b.claim_horse(first, 5), "a player with no character cannot claim one")
	check(b.claim_horse(first, 4) and said.any(func(t): return str(t).contains("lead on the horse")), "an empty camp's horse is claimed")
	var led: Dictionary = animals.animals[first]
	check(led.has("companion_id") and not led.has("camp") and int(b.sites[cell]["horses"]) == 1, "it is a companion and leaves the camp's row")
	check(not b.claim_horse(first, 4), "a claimed horse is not claimed twice")
	check(b.fallen("horse", animals.animals[second]["pos"]) == Vector2i(2147483647, 0) and int(b.sites[cell]["horses"]) == 1, "a claimed horse that dies by the tether is no camp's")
	check(b.claim_horse(second, 4), "the second horse can be claimed too")
	b.save()
	animals.companions.save()

	# It follows its owner, never warns or goes hungry, and is saved.
	players.append({"peer": 4, "pos": led["pos"] + Vector3(15.0, 0.0, 0.0)})

	for n in 60:
		animals.companions.step(led, 0.25)

	var gap: float = Vector2(players[0]["pos"].x - led["pos"].x, players[0]["pos"].z - led["pos"].z).length()
	check(gap <= 4.0 + 1.5, "it follows its owner (%.2f m)" % gap)

	for n in 40:
		animals.companions.step(led, 0.25)

	check(int(led["state"]) == AnimalsScript.GRAZE, "at heel it stands grazing, it does not lie down like a dog (%d)" % int(led["state"]))
	var c2 = CompanionsScript.new()
	c2.store_dir = dir
	c2.load_records()
	var mine: Array = c2.records.values().filter(func(r): return r["owner_key"] == "rider" and r["species"] == "horse")
	check(mine.size() == 2 and mine.all(func(r): return float(r["bond"]) == 1.0), "both claimed horses are saved to their owner, bond full")

	# Its owner leaves and returns: the horses are made again beside them, not in one spot; the camp dissolving does not take them.
	players.clear()
	clock[0] += BanditsScript.GAME_DAY_S
	animals.companions.tick(CompanionsScript.LOOK_EVERY_S + 1.0)
	check(not animals.animals.has(first) and not animals.animals.has(second), "its owner gone, the horses go with them")
	players.append({"peer": 4, "pos": Vector3(spot.x + 300.0, 50.0, spot.y)})
	animals.companions.tick(CompanionsScript.LOOK_EVERY_S + 1.0)
	var back: Array = animals.animals.values().filter(func(h): return h["sp"] == "horse" and h.has("companion_id"))
	check(back.size() == 2 and (back[0]["pos"] as Vector3).distance_to(back[1]["pos"]) > 1.0, "on return both are made again beside the owner, apart")
	clock[0] += float(b.cfg["clearing"]["dissolve_game_days"]) * BanditsScript.GAME_DAY_S + float(b.cfg["check_s"])
	b.tick()
	check(not b.sites.has(cell) and animals.animals.values().filter(func(h): return h["sp"] == "horse" and h.has("companion_id")).size() == 2, "the camp dissolves; the claimed horses stay")


# Stage 4, the toll: with robbery.enabled false (the default) nothing is asked or taken; on, a player by the camp's road is met, asked once a
# game day, and pays or is charged.
func _toll_switch() -> void:
	clock[0] = 1200000.0
	var b: BanditsScript = _sites()
	var shipped: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/bandits.json"))
	check(bool(shipped["robbery"]["enabled"]), "the stage 4 switch ships on (Dave, 2 Dec 2026)")
	var animals = AnimalsScript.new()
	animals.ground_height = func(_x, _z): return 50.0
	animals.blocked = func(_x, _z): return false
	animals.player_positions = func(): return []
	animals.setup()
	animals.traits = false
	b.animals = animals
	animals.bandit_camps = b
	var cell: Vector2i = _cell_with_site(b, 240)
	var spot: Vector2 = b.candidate(cell)
	b.sites[cell] = {"x": spot.x, "z": spot.y, "woke": clock[0], "points": 40.0, "levels": [1, 2], "horses": 0, "road": [spot.x + 40.0, spot.y]}
	b.lay_camp = func(_camp_key, _camp_fire, _camp_lean_tos, _camp_old, _camp_tracks, _camp_tracks_at): return [700]
	b.laid_still = func(_ids): return true
	var asked: Array = []
	var said: Array = []
	var taken: Array = []
	var purse: Array = [100]
	b.ask = func(peer, talk_id, _name, text, choices): asked.append([peer, talk_id, text, choices])
	b.tell = func(_peer, text): said.append(str(text))
	b.key_of = func(peer): return "walker" if int(peer) == 3 else ""
	var goals: Array = []
	b.goal_event = func(goal_peer, goal_name): goals.append([goal_peer, goal_name])
	b.take_coins = func(payer, want):
		if purse[0] < want:
			return false
		purse[0] -= want
		taken.append([payer, want])
		return true
	var road: Vector3 = Vector3(spot.x + 40.0, 50.0, spot.y)
	var players: Array = [{"peer": 3, "pos": road}]
	animals.big_game.player_info = func(): return players
	var walk: Callable = func(seconds: int) -> void:
		for n in seconds:
			b.camp_tick(1.0, [road])

			for a in animals.animals.values():
				for q in 4:
					b.step(a, 0.25)

	walk.call(60)
	var bandits: Array = animals.animals.values().filter(func(m): return m["sp"] == "bandit")
	check(bandits.size() == 2, "the camp's bandits are there")
	check(asked.is_empty() and taken.is_empty() and bandits.all(func(m): return not m.has("toll_peer")), "switched off: no toll is asked and nothing is taken")
	check(b.toll_answer(3, "bandit:%d" % int(bandits[0]["id"]), 0) and taken.is_empty(), "switched off: a pay answer takes nothing")
	check(not b.toll_answer(3, "edda", 0), "an NPC's talk is not a toll")

	# Switched on: met on the road, asked once, pays.
	b.cfg["robbery"]["enabled"] = true
	walk.call(30)
	var copper: int = int(b.cfg["toll"]["copper_per_level"]) * 2
	check(asked.size() == 1 and int(asked[0][0]) == 3 and str(asked[0][1]).begins_with("bandit:") and (asked[0][3] as Array).size() == 2, "on: the player is asked once (%s)" % str(asked))
	var met: Array = bandits.filter(func(m): return m.has("toll_peer"))
	check(not met.is_empty() and met.all(func(m): return Vector2(m["pos"].x - road.x, m["pos"].z - road.z).length() <= float(b.cfg["toll"]["stop_m"]) + 1.0), "the bandits walk up and stop short of him")
	check(b.toll_answer(3, str(asked[0][1]), 0) and taken == [[3, copper]] and said.any(func(t): return str(t).contains("You pay")), "paying takes the toll by the top level (%s)" % str(taken))
	check(bandits.all(func(m): return not m.has("toll_peer")) and (asked.back()[2] as String) == "", "paid: they go back and the window closes")
	check(goals == [[3, "bandit_toll"]], "paying counts the goal \"Pay a bandit's toll\" (%s)" % str(goals))
	walk.call(30)
	check(asked.size() == 2, "not asked again that game day")

	# The next day: refused, they charge; with no coins, the same.
	clock[0] += BanditsScript.GAME_DAY_S
	walk.call(30)
	check(asked.size() == 3, "asked again the next game day")
	b.toll_answer(3, str(asked[2][1]), 1)
	check(taken.size() == 1 and bandits.any(func(m): return animals.big_game.handles(m)), "refused: nothing is taken and they come at him")

	for m in bandits:
		m["state"] = AnimalsScript.GRAZE
		m["cool"] = 0.0

	clock[0] += BanditsScript.GAME_DAY_S
	purse[0] = 1
	walk.call(30)
	b.toll_answer(3, str(asked.back()[1]), 0)
	check(taken.size() == 1 and said.any(func(t): return str(t).contains("cannot pay")), "without the coins it is a refusal")

	# No answer within answer_s.
	for m in bandits:
		m["state"] = AnimalsScript.GRAZE
		m["cool"] = 0.0

	clock[0] += BanditsScript.GAME_DAY_S
	said.clear()
	walk.call(30 + int(b.cfg["toll"]["answer_s"]) + 2)
	check(said.any(func(t): return str(t).contains("do not pay")) and taken.size() == 1, "no answer in answer_s: refused (%s)" % str(said))

	# A bandit on the toll killed while the window is open: it closes, and a late answer takes nothing.
	for m in bandits:
		m["state"] = AnimalsScript.GRAZE
		m["cool"] = 0.0

	clock[0] += BanditsScript.GAME_DAY_S
	walk.call(30)
	var open_at: int = asked.size()
	check(str(asked.back()[2]) != "", "asked once more")
	var late: String = str(asked.back()[1])
	check(b.toll_answer(3, late, -1) and taken.size() == 1 and asked.size() == open_at, "a talk start is no answer")

	for m in bandits.filter(func(w): return w.has("toll_peer")):
		animals.animals.erase(int(m["id"]))

	walk.call(2)
	check(asked.size() == open_at + 1 and str(asked.back()[2]) == "", "the toll's bandits gone: his window closes")
	check(b.toll_answer(3, late, 0) and taken.size() == 1, "a late answer takes nothing")


# The town ore wagon (town_caravan.gd, Caravan guard): a camp near the wagon's line is found; its walkers ask the wagon's guard a toll the
# town purse pays; refused, they charge him, and a blow to the floor loses the fight without robbing him; the charge over, he won.
func _wagon_toll() -> void:
	clock[0] = 1800000.0
	var b: BanditsScript = _sites()
	b.cfg["robbery"]["enabled"] = true
	var animals = AnimalsScript.new()
	animals.ground_height = func(_x, _z): return 50.0
	animals.blocked = func(_x, _z): return false
	animals.player_positions = func(): return []
	animals.setup()
	animals.traits = false
	b.animals = animals
	animals.bandit_camps = b
	var cell: Vector2i = _cell_with_site(b, 300)
	var spot: Vector2 = b.candidate(cell)
	b.sites[cell] = {"x": spot.x, "z": spot.y, "woke": clock[0], "points": 40.0, "levels": [1, 2], "horses": 0, "road": [spot.x + 40.0, spot.y]}
	b.lay_camp = func(_camp_key, _camp_fire, _camp_lean_tos, _camp_old, _camp_tracks, _camp_tracks_at): return [900]
	b.laid_still = func(_ids): return true
	var asked: Array = []
	var said: Array = []
	var taken: Array = []
	var robbed: Array = []
	var ends: Array = []
	b.ask = func(peer, talk_id, _name, text, choices): asked.append([peer, talk_id, text, choices])
	b.tell = func(_peer, text): said.append(str(text))
	b.key_of = func(_peer): return "guard"
	b.take_coins = func(payer, want):
		taken.append([payer, want])
		return true
	b.rob_player = func(victim, stacks):
		robbed.append([victim, stacks])
		return []
	var fire: Vector2 = b.layout(cell)["fire"]
	var w: Dictionary = b.wagon_watch(fire + Vector2(-500.0, 100.0), fire + Vector2(500.0, 100.0), 150.0)
	check(w.get("cell", []) == [cell.x, cell.y] and int(w.get("copper", 0)) == int(b.cfg["toll"]["copper_per_level"]) * 2, "wagon_watch: a camp by the wagon's line, its walker toll by the top level (%s)" % str(w))
	check(b.wagon_watch(fire + Vector2(-500.0, 400.0), fire + Vector2(500.0, 400.0), 150.0).is_empty(), "wagon_watch: no camp near the line")
	var guard: Vector3 = Vector3(fire.x, 50.0, fire.y + 100.0)   # off the camp's road point: no walker's toll of his own
	var players: Array = [{"peer": 5, "pos": guard}]
	animals.big_game.player_info = func(): return players
	var walk: Callable = func(seconds: int) -> void:
		for n in seconds:
			b.camp_tick(1.0, [players[0]["pos"]])

			for a in animals.animals.values():
				for q in 4:
					b.step(a, 0.25)

	walk.call(5)
	var bandits: Array = animals.animals.values().filter(func(m): return m["sp"] == "bandit")
	check(bandits.size() == 2 and asked.is_empty(), "the camp's bandits are there; the guard off the road is asked nothing")
	var done: Callable = func(result): ends.append(result)
	var until_asked: Callable = func() -> void:
		var n0: int = asked.size()

		for k in 40:
			if asked.size() > n0:
				return

			walk.call(1)
	var calm: Callable = func() -> void:
		for m in bandits:
			m["state"] = AnimalsScript.GRAZE
			m["cool"] = 0.0
			m.erase("guard_fight")

	# Paid from the town purse.
	check(b.wagon_toll(5, [cell.x, cell.y], 40, done), "wagon_toll sends the walkers")
	check(not b.wagon_toll(5, [cell.x, cell.y], 40, done), "not a second toll on the same guard")
	walk.call(40)
	check(asked.size() == 1 and str(asked[0][2]).contains("wagon") and str(asked[0][3][0]).contains("town purse"), "the guard is asked the wagon toll (%s)" % str(asked))
	b.toll_answer(5, str(asked[0][1]), 0)
	check(ends == ["paid"] and taken.is_empty(), "paid: the town's purse, not his (%s)" % str(ends))

	# Refused and lost: no robbery.
	b.wagon_toll(5, [cell.x, cell.y], 40, done)
	until_asked.call()
	b.toll_answer(5, str(asked.filter(func(q): return str(q[2]) != "").back()[1]), 1)
	var fighters: Array = bandits.filter(func(m): return m.has("guard_fight"))
	check(not fighters.is_empty() and bandits.all(func(m): return not m.has("robbing")), "refused: they charge the guard, not to rob him")
	b.struck(fighters[0], 5, "maimed")
	check(ends == ["paid", "lost"] and robbed.is_empty(), "the guard at the floor: the fight is lost, his pack untouched (%s)" % str(ends))

	# Refused: a charge over with them still standing is no win; badly hurt, they flee: won.
	calm.call()
	b.wagon_toll(5, [cell.x, cell.y], 40, done)
	until_asked.call()
	b.toll_answer(5, str(asked.filter(func(q): return str(q[2]) != "").back()[1]), 1)
	calm.call()
	walk.call(3)
	check(ends == ["paid", "lost"], "a charge over, the bandits still standing: the fight goes on (%s)" % str(ends))

	for m in bandits:
		m["hp_max"] = float(m.get("hp_max", m["hp"]))
		m["wound"] = true
		m["hp"] = 1.0

	walk.call(2)
	check(ends == ["paid", "lost", "won"], "badly hurt, they flee: won (%s)" % str(ends))

	# The guard strikes first, after the ask: the fight is on (not a free win); the guard at the floor loses it.
	for m in bandits:
		m["wound"] = false
		m["hp"] = float(m["hp_max"])

	calm.call()
	b.wagon_toll(5, [cell.x, cell.y], 40, done)
	until_asked.call()
	var first: Dictionary = bandits.filter(func(m): return m.has("toll_peer"))[0]
	animals.big_game.warn(first, guard, 0.8, true)
	walk.call(1)
	check(ends.size() == 3, "struck first: no free win (%s)" % str(ends))
	b.struck(first, 5, "maimed")
	check(ends.back() == "lost", "the fight he started, lost (%s)" % str(ends))

	# Refused, then he runs from the fight: left (not a win when the bandits are unmade behind him).
	calm.call()
	b.wagon_toll(5, [cell.x, cell.y], 40, done)
	until_asked.call()
	b.toll_answer(5, str(asked.filter(func(q): return str(q[2]) != "").back()[1]), 1)
	players[0]["pos"] = guard + Vector3(0.0, 0.0, float(b.cfg["toll"]["fight_leave_m"]) + 20.0)
	walk.call(2)
	check(ends.back() == "left", "he ran from the fight: left (%s)" % str(ends))
	players[0]["pos"] = guard

	# A guard with the wagon is asked no toll of his own by the camp's road.
	calm.call()
	b.wagon_guards([5], true)
	var asked_n: int = asked.size()
	players[0]["pos"] = Vector3(spot.x + 40.0, 50.0, spot.y)
	walk.call(20)
	check(asked.size() == asked_n, "a wagon guard by the camp road: no toll of his own")
	b.wagon_guards([5], false)

	# The lost cargo into the stash.
	b.wagon_stash([cell.x, cell.y], [{"id": "copper_ore", "count": 10}])
	check((b.sites[cell]["stash"] as Array).any(func(p): return str(p["id"]) == "copper_ore" and int(p["count"]) == 10), "wagon_stash: the cargo goes into the camp stash")


# A camp with no player road near (one Edda names): the toll is asked of a player within camp_watch_m of its fire, by day only.
func _toll_at_fire() -> void:
	clock[0] = 1300000.0
	var b: BanditsScript = _sites()
	b.cfg["robbery"]["enabled"] = true
	var hour: Array = [2.0]
	var animals = AnimalsScript.new()
	animals.ground_height = func(_x, _z): return 50.0
	animals.blocked = func(_x, _z): return false
	animals.player_positions = func(): return []
	animals.hour_now = func(): return hour[0]
	animals.setup()
	animals.traits = false
	b.animals = animals
	animals.bandit_camps = b
	var cell: Vector2i = _cell_with_site(b, 260)
	var spot: Vector2 = b.candidate(cell)
	b.sites[cell] = {"x": spot.x, "z": spot.y, "woke": clock[0], "points": 40.0, "levels": [1, 1], "horses": 0}
	b.lay_camp = func(_camp_key, _camp_fire, _camp_lean_tos, _camp_old, _camp_tracks, _camp_tracks_at): return [710]
	b.laid_still = func(_ids): return true
	var asked: Array = []
	b.ask = func(peer, talk_id, _name, text, choices): asked.append([peer, talk_id, text, choices])
	b.tell = func(_peer, _text): pass
	b.key_of = func(peer): return "visitor" if int(peer) == 4 else ""
	var near: Vector3 = Vector3(spot.x + float(b.cfg["toll"]["camp_watch_m"]) - 10.0, 50.0, spot.y)
	animals.big_game.player_info = func(): return [{"peer": 4, "pos": near}]
	var walk: Callable = func(seconds: int) -> void:
		for n in seconds:
			b.camp_tick(1.0, [near])

			for a in animals.animals.values():
				for q in 4:
					b.step(a, 0.25)

	walk.call(30)
	check(asked.is_empty() and animals.animals.values().all(func(m): return not m.has("toll_peer")), "at night no toll is asked (%s)" % str(asked))
	hour[0] = 12.0
	walk.call(40)
	check(asked.size() == 1 and int(asked[0][0]) == 4, "by day, no road: a player near the fire is asked the toll (%s)" % str(asked))


# Stage 4b, robbery (behind robbery.enabled, on since 2 Dec 2026): only a bandit sent on this player's refused toll, whose charge leaves him at the floor, takes
# his stacks into the camp's stash; switched off a blow changes nothing. The stash is saved and drops at the fire however the camp ends.
func _robbery() -> void:
	var dir: String = "user://test_bandit_robbery"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	clock[0] = 1500000.0
	var b: BanditsScript = _sites(dir)
	var animals = AnimalsScript.new()
	animals.ground_height = func(_x, _z): return 50.0
	var walls: Array = [false]
	animals.blocked = func(_x, _z): return walls[0]
	animals.player_positions = func(): return []
	animals.setup()
	animals.traits = false
	b.animals = animals
	animals.bandit_camps = b
	var cell: Vector2i = _cell_with_site(b, 270)
	var spot: Vector2 = b.candidate(cell)
	b.sites[cell] = {"x": spot.x, "z": spot.y, "woke": clock[0], "points": 40.0, "levels": [1, 2], "horses": 0, "road": [spot.x + 40.0, spot.y]}
	b.lay_camp = func(_camp_key, _camp_fire, _camp_lean_tos, _camp_old, _camp_tracks, _camp_tracks_at): return [800]
	b.laid_still = func(_ids): return true
	b.clear_camp = func(_camp_key, _camp_ids): pass
	b.drop_gear = func(_gear_key, _gear_at): pass
	var asked: Array = []
	var said: Array = []
	var robbed: Array = []
	var dropped: Array = []
	var scans: Array = [0]
	b.ask = func(peer, talk_id, _name, text, _choices): asked.append([peer, talk_id, text])
	b.tell = func(_peer, text): said.append(str(text))
	b.key_of = func(peer): return "rider" if int(peer) == 6 else ""
	b.take_coins = func(_payer, _want): return false
	b.rob_player = func(victim, stacks):
		robbed.append([victim, stacks])
		return [{"id": "iron_axe", "count": 1, "wear": 7, "inst": {"plus": 1}}, {"id": "trail_bread", "count": 4, "wear": 0, "inst": {}}]
	var flushes: Array = [0]
	b.flush_world = func(): flushes[0] += 1
	b.drop_stash = func(stash_id, stash_count, stash_wear, stash_inst, stash_at):
		dropped.append([stash_id, stash_count, stash_wear, stash_inst, stash_at])
		return stash_id != "lost_kind"   # an id no longer in the catalog is not laid
	var road: Vector3 = Vector3(spot.x + 40.0, 50.0, spot.y)
	var players: Array = [{"peer": 6, "pos": road}]
	animals.big_game.player_info = func():
		scans[0] += 1
		return players
	var where: Array = [road]
	var walk: Callable = func(seconds: int) -> void:
		for n in seconds:
			b.camp_tick(1.0, where)

			for a in animals.animals.values():
				for q in 4:
					b.step(a, 0.25)

	walk.call(5)
	var bandits: Array = animals.animals.values().filter(func(m): return m["sp"] == "bandit")
	check(bandits.size() == 2, "the camp's bandits are there")

	# Switched off: a landed charge, even marked, robs nothing.
	bandits[0]["robbing"] = 6
	var kept: Array = [int(bandits[0]["state"]), float(bandits[0]["hp"]), bandits[0]["pos"], int(bandits[1]["state"]), float(bandits[1]["hp"])]
	b.struck(bandits[0], 6, "maimed")
	b.struck(bandits[1], 6, "maimed")
	check(robbed.is_empty() and not b.sites[cell].has("stash") and not bandits[0].has("robbing") and said.is_empty(), "switched off: a blow to the floor takes nothing")
	check(kept == [int(bandits[0]["state"]), float(bandits[0]["hp"]), bandits[0]["pos"], int(bandits[1]["state"]), float(bandits[1]["hp"])], "switched off: the struck hook changes nothing about the bandit or the blow")

	b.cfg["robbery"]["enabled"] = true
	var scans_before: int = scans[0]
	where[0] = Vector3(spot.x + 2000.0, 50.0, spot.y)
	b.camp_tick(1.0, where)
	check(scans[0] == scans_before, "nobody by a camp's road: the player list is not read")
	where[0] = road

	# On: refused, a blow that does not floor him takes nothing; one that does takes rob_stacks into the stash.
	walk.call(20)
	check(asked.size() == 1, "asked the toll")
	b.toll_answer(6, str(asked[0][1]), 1)
	var robbers: Array = bandits.filter(func(m): return m.has("robbing"))
	check(not robbers.is_empty(), "refused: the bandits who charge are marked to rob")
	b.struck(robbers[0], 7, "maimed")
	check(robbed.is_empty(), "a blow on another player robs nobody")
	robbers[0]["robbing"] = 6
	var calm_state: int = int(robbers[0]["state"])
	robbers[0]["state"] = AnimalsScript.GRAZE
	b.step(robbers[0], 0.25)
	check(not robbers[0].has("robbing"), "a charge that is over (missed or calmed) leaves no mark to rob later")
	robbers[0]["state"] = calm_state
	robbers[0]["robbing"] = 6
	b.struck(robbers[0], 6, "hurt")
	check(robbed.is_empty() and not robbers[0].has("robbing"), "a blow that does not floor him robs nothing, and that charge is spent")
	robbers[0]["robbing"] = 6
	b.struck(robbers[0], 6, "maimed")
	check(robbed == [[6, int(b.cfg["robbery"]["rob_stacks"])]] and (b.sites[cell]["stash"] as Array).size() == 2 and bandits.all(func(m): return not m.has("robbing")), "at the floor they take rob_stacks into the stash and stop")
	check(said.any(func(t): return str(t).contains("Clear their camp")) , "he is told how to get it back")
	check(said.any(func(t): return str(t).contains("Clear their camp") and not str(t).contains("_")), "the notice names what was taken in words, not item ids (%s)" % str(said.filter(func(t): return str(t).contains("Clear their camp"))))
	var reread: BanditsScript = _sites(dir)
	check(reread.sites.has(cell) and (reread.sites[cell]["stash"] as Array).size() == 2 and int(reread.sites[cell]["stash"][0]["wear"]) == 7 and int(reread.sites[cell]["stash"][0]["inst"]["plus"]) == 1, "the stash is saved at once, wear and make kept")

	# Cleared: it drops at the fire.
	for m in bandits:
		var at: Vector3 = m["pos"]
		animals.animals.erase(int(m["id"]))
		b.fallen("bandit", at)

	check(b.sites[cell].has("cleared_at") and dropped.size() == 2 and str(dropped[0][0]) == "iron_axe" and int(dropped[0][2]) == 7 and not b.sites[cell].has("stash"), "the camp cleared: the stash lies by the fire (%s)" % str(dropped))
	check(flushes[0] >= 1, "the laid items are written before the stash goes (%d)" % flushes[0])
	b.sites[cell]["stash"] = [{"id": "lost_kind", "count": 1, "wear": 0, "inst": {}}, {"id": "bread", "count": 1, "wear": 0, "inst": {}}]
	b._drop_stash(cell)
	check(not b.sites[cell].has("stash") and (b.stash_left[cell] as Array).size() == 1 and str(b.stash_left[cell][0]["id"]) == "lost_kind", "a piece that cannot be laid is kept apart, never thrown away")
	check((_sites(dir).stash_left.get(cell, []) as Array).size() == 1, "and it is saved")

	# A camp that ends without being cleared (a site going back to sleep) drops its stash too, and a reloaded stash drops the same.
	var other: Vector2i = _cell_with_site(b, cell.x + 1)
	check(other != cell, "a second site")
	var there: Vector2 = b.candidate(other)
	b.sites[other] = {"x": there.x, "z": there.y, "woke": clock[0], "points": 0.0, "levels": [1], "horses": 0, "stage": BanditsScript.LOOKOUT, "staged": clock[0] - 10.0 * BanditsScript.GAME_DAY_S,
		"stash": [{"id": "bread", "count": 2, "wear": 0, "inst": {}}]}
	b.save()
	var later: BanditsScript = _sites(dir)
	var later_dropped: Array = []
	later.clear_camp = func(_camp_key, _camp_ids): pass
	later.drop_stash = func(stash_id, stash_count, _stash_wear, _stash_inst, _stash_at):
		later_dropped.append([stash_id, stash_count])
		return true
	clock[0] += float(later.cfg["check_s"]) + 1.0
	later.tick()
	check(not later.sites.has(other) and later_dropped == [["bread", 2]], "a site gone back to sleep with a stash drops it (%s)" % str(later_dropped))

	# The toll's other ends: walking on, the leash, leaving, an unreachable player, one who gave up.
	b.cfg["robbery"]["enabled"] = true
	var spare: Vector2i = _cell_with_site(b, other.x + 1)
	check(spare != cell and spare != other, "a third site")
	var spare_spot: Vector2 = b.candidate(spare)
	var spare_road: Vector3 = Vector3(spare_spot.x + 40.0, 50.0, spare_spot.y)
	b.sites[spare] = {"x": spare_spot.x, "z": spare_spot.y, "woke": clock[0], "points": 40.0, "levels": [1, 1], "horses": 0, "road": [spare_road.x, spare_road.z]}
	where[0] = spare_road
	players[0]["pos"] = spare_road
	var ends: Array = [["walks on", Vector3(25.0, 0.0, 0.0), "do not pay"], ["past the leash", Vector3(600.0, 0.0, 0.0), ""], ["leaves", Vector3.INF, ""]]

	for end in ends:
		clock[0] += BanditsScript.GAME_DAY_S
		players.clear()
		players.append({"peer": 6, "pos": spare_road})
		said.clear()
		walk.call(20)
		var opened: int = asked.size()
		check(str(asked.back()[2]) != "", "%s: asked first" % str(end[0]))

		if end[1] == Vector3.INF:
			players.clear()
		else:
			players[0]["pos"] = spare_road + end[1]

		walk.call(2)
		var walkers: Array = animals.animals.values().filter(func(m): return m.has("toll_peer"))

		if str(end[2]) != "":
			check(said.any(func(t): return str(t).contains(str(end[2]))), "%s: refused (%s)" % [str(end[0]), str(said)])
		else:
			check(walkers.is_empty() and said.is_empty(), "%s: the toll ends, nothing is taken" % str(end[0]))

		check(end[1] == Vector3.INF or asked.size() == opened + 1 and str(asked.back()[2]) == "", "%s: his window closes" % str(end[0]))

		for m in animals.animals.values():
			m["state"] = AnimalsScript.GRAZE
			m["cool"] = 0.0
			m.erase("robbing")

	# One who gives up mid-toll: the window closes. A player the bandits cannot reach: they go back after the reach time, asking nothing.
	clock[0] += BanditsScript.GAME_DAY_S
	players.clear()
	players.append({"peer": 6, "pos": spare_road})
	walk.call(20)
	var before_give: int = asked.size()

	for m in animals.animals.values().filter(func(w): return w.has("toll_peer")):
		m["gave_up"] = clock[0]

	walk.call(1)
	check(asked.size() == before_give + 1 and str(asked.back()[2]) == "", "the bandits on the toll gave up: his window closes")

	for m in animals.animals.values():
		m.erase("gave_up")

	clock[0] += BanditsScript.GAME_DAY_S

	for m in animals.animals.values():
		m["pos"] = m["seat"]   # back at the fire, about 40 m off, before the way is blocked

	walls[0] = true
	var before_wall: int = asked.size()
	walk.call(5)
	var stuck: int = animals.animals.values().filter(func(w): return w.has("toll_peer")).size()
	walk.call(150)
	check(stuck > 0 and asked.size() == before_wall and animals.animals.values().all(func(w): return not w.has("toll_peer")), "bandits that cannot reach him go back without asking")


# Camps a guard names (the coordinator 30 Nov 2026: a camp a player can find without road traffic).
func _guard_names() -> void:
	var dir: String = "user://test_bandit_named"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	clock[0] = 300000.0
	var b: BanditsScript = _sites(dir)
	b.town = Vector2.ZERO
	b.road_distance = func(_at, _r): return INF   # no road anywhere: a road-woken camp never comes
	var post: Vector2 = Vector2(30.0, -20.0)
	var spot: Vector2 = b.point_out(post)
	var far: float = float(b.cfg["seek"]["far_m"])
	check(spot.x != INF and spot.distance_to(Vector2.ZERO) >= float(b.cfg["start_clear_m"]) and spot.distance_to(post) <= far, "the guard names a candidate outside the start area within reach (%s)" % str(spot))
	check(b.sought.size() == 1 and b.candidate(b.sought.keys()[0]) == spot, "the named candidate is remembered")
	check(b.point_out(post) == spot and b.sought.size() == 1, "asked again, the same camp")
	var nearer: bool = true

	for cx in range(-7, 8):
		for cz in range(-7, 8):
			var other: Vector2 = b.candidate(Vector2i(cx, cz))

			if other.x != INF and other.distance_to(Vector2.ZERO) >= float(b.cfg["start_clear_m"]) and other.distance_to(post) < spot.distance_to(post) - 0.01:
				nearer = false

	check(nearer, "it is the nearest candidate outside the start area")
	var cell: Vector2i = b.sought.keys()[0]
	check(b.refusal(cell, spot, clock[0]) == "quiet road" and b.refusal(cell, spot, clock[0], true) == "", "a named site needs no busy road or road within reach")
	var near_cell: Vector2i = Vector2i(2147483647, 0)

	for cx in range(cell.x - 2, cell.x + 3):
		for cz in range(cell.y - 2, cell.y + 3):
			var other: Vector2 = b.candidate(Vector2i(cx, cz))

			if Vector2i(cx, cz) != cell and other.x != INF and other.distance_to(spot) < float(b.cfg["spacing_m"]):
				near_cell = Vector2i(cx, cz)

	check(near_cell.x == 2147483647 or b.refusal(near_cell, b.candidate(near_cell), clock[0]) in ["another camp near", "start area"], "no road-woken site wakes within the spacing of a named one")
	var again: BanditsScript = _sites(dir)
	check(again.sought.has(cell) and again.sites.is_empty(), "the named site is saved and read back, still asleep")
	var line: String = b.where_line(Vector3(post.x, 0.0, post.y))
	check(line.begins_with("A bandit camp lies about ") and line.contains(" km "), "the guard says which way and how far (%s)" % line)

	b.camp_tick(1.0, [Vector3(spot.x + 1000.0, 0.0, spot.y)])
	check(b.sites.is_empty() and b.sought.has(cell), "nobody near: the named site sleeps on")
	b.camp_tick(1.0, [Vector3(spot.x + 300.0, 0.0, spot.y)])
	check(b.sites.has(cell) and int(b.sites[cell]["stage"]) == b.CAMP and b.sought.is_empty(), "a player within wake_m: it wakes as a camp at once")
	check(Vector2(float(b.sites[cell]["x"]), float(b.sites[cell]["z"])) == spot and not (b.sites[cell]["levels"] as Array).is_empty(), "at its own spot, with its bandits")
	check(b.point_out(post) == spot and b.sought.is_empty(), "the standing camp is the one named after")

	var standing: BanditsScript = _sites()
	standing.town = Vector2.ZERO
	standing.sites[Vector2i(0, -3)] = {"x": 0.0, "z": -2600.0, "woke": 0.0, "points": 0.0, "levels": [1], "horses": 2, "stage": standing.CAMP, "staged": 0.0}
	check(standing.where_line(Vector3.ZERO) == "A bandit camp lies about 2.5 km north of here. Look for their fire and their horses.", "a camp 2.6 km to -z is about 2.5 km north (%s)" % standing.where_line(Vector3.ZERO))
	standing.sites[Vector2i(0, -3)]["stage"] = standing.SIGNS
	check(standing.point_out(Vector2.ZERO) != Vector2(0.0, -2600.0) and standing.sought.size() == 1, "only a standing camp is named; a cold pit is not")

	var wet: BanditsScript = _sites()
	wet.town = Vector2.ZERO
	var wet_spot: Vector2 = wet.point_out(post)
	wet.in_water = func(x, z): return Vector2(x, z).distance_to(wet_spot) < 50.0
	var wet_cell: Vector2i = wet.sought.keys()[0]

	for _n in 6:
		wet.camp_tick(1.0, [Vector3(wet_spot.x, 0.0, wet_spot.y)])

	check(wet.sites.has(wet_cell) and Vector2(float(wet.sites[wet_cell]["x"]), float(wet.sites[wet_cell]["z"])).distance_to(wet_spot) >= 50.0
		and Vector2(float(wet.sites[wet_cell]["x"]), float(wet.sites[wet_cell]["z"])).distance_to(wet_spot) <= 160.01, "a named spot in water slides to dry ground near it")

	var drowned: BanditsScript = _sites()
	drowned.town = Vector2.ZERO
	var drowned_spot: Vector2 = drowned.point_out(post)
	drowned.in_water = func(_x, _z): return true

	for _n in 6:
		drowned.camp_tick(1.0, [Vector3(drowned_spot.x, 0.0, drowned_spot.y)])

	check(drowned.sites.is_empty() and drowned.sought.is_empty(), "with no spot that fits the named site is forgotten")
	var renamed: Vector2 = drowned.point_out(post)
	check(renamed.x != INF and renamed != drowned_spot, "and the guard names another one")
