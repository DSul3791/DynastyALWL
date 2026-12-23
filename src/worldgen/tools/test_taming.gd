extends SceneTree

# Taming by feeding (Dave 2 Dec 2026, R-ANIMAL-TAME-FEEDING): "Taming for wild animals will probably have to be done by giving them food to
# eat or leaving it out for them to eat ... I don't want to use violent taming"; "all the animals should be tame[able], but based on the type
# of animal should strongly affect the difficulty". On the real items and animals modules and data (server_taming.gd, taming.json):
# every kind has a row and the kind sets the days; food in a Food bowl draws a wild one to walk up (no jumps) and eat once players are off;
# one step a game day; at its days it is tame, tied within 30 m of the bowl, never flees from or attacks its tamer, and records who tamed it;
# fed and not yet tame it stays about the bowl, and one lost is made again out of view; a player near keeps them off; a blow near the bowl
# ends the trust; an unfed day costs a step once the bowl's food for it is gone; its tamer's blow makes it wild; a dog
# becomes a companion; the bowl's trust survives a restart.
#   godot --headless --path . --script res://src/worldgen/tools/test_taming.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const AnimalsScript := preload("res://src/stream/server_animals.gd")
const DIR := "user://test_taming"
const KEY := "tame-key-00000001"
const GROUND := 10.0
const DAY := 86400.0

var passes: int = 0
var failures: int = 0
var clock: Array = [10.0 * 3600.0 + 50.0 * DAY]
var infos: Array = []


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func make_items(wipe: bool):
	DirAccess.make_dir_recursive_absolute(DIR)

	if wipe:
		for file in DirAccess.get_files_at(DIR):
			DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return GROUND
	items.cover_at = func(_p): return 1.0
	items.game_seconds = func(): return clock[0]
	items.rain_now = func(): return 0.0
	items.setup(ItemTableScript.load_default(), DIR)
	items.peer_connected_hello(1, KEY)
	return items


func make_animals(items):
	var a = AnimalsScript.new()
	a.ground_height = func(_x, _z): return GROUND
	a.blocked = func(_x, _z): return false
	a.player_positions = func():
		var out: Array = []

		for info in infos:
			out.append(info["pos"])

		return out
	a.setup()
	a.traits = false
	a.hour_now = func(): return 12.0
	a.big_game.player_info = func(): return infos
	a.companions.peer_key = func(peer): return KEY if int(peer) == 1 else "other"
	a.companions.game_seconds = func(): return clock[0]
	a.rng.seed = 31
	items.taming.animals = a
	a.taming = items.taming
	return a


func stand(items, at: Vector3) -> void:
	infos = [{"peer": 1, "pos": at}]
	items.report_position(1, at)


func lay_bowl(items, at: Vector3) -> int:
	var id: int = items._next_id
	items._next_id += 1
	var entry: Dictionary = {"number": items.table.number_of("food_bowl"), "count": 1, "pos": at, "left": 1.0e9, "struct": {"kind": "food_bowl", "yaw": 0.0, "owner": KEY, "uid": items._next_uid}}
	items._chests[items._next_uid] = items._new_store("food_bowl")
	items._next_uid += 1
	items._items[id] = entry
	items._grid_add(id, entry)
	return id


func box_of(items, id: int):
	return items._chests[int(items._items[id]["struct"]["uid"])]


func flat(p: Vector3, q: Vector3) -> float:
	return Vector2(p.x - q.x, p.z - q.z).length()


# Ticks the bowls and steps animal `aid` until it has eaten at the bowl (or `steps` run out). Returns the largest single step it moved.
func walk_to_eat(items, animals, aid: int, steps: int = 1200) -> float:
	var biggest: float = 0.0
	items.taming.tick(1.1, items.peer_positions())

	for _k in steps:
		if not animals.animals.has(aid) or not animals.animals[aid].has("bowl_lure"):
			break

		var a: Dictionary = animals.animals[aid]
		var was: Vector3 = a["pos"]
		var p: Vector3 = infos[0]["pos"]
		animals._step(a, 0.25, flat(p, a["pos"]), p, flat(p, a["pos"]), p)
		biggest = maxf(biggest, flat(was, a["pos"]))

	return biggest


func _init() -> void:
	var items = make_items(true)
	var animals = make_animals(items)
	var taming = items.taming
	var species: Dictionary = animals.cfg.get("species", {})

	# The data: every kind has a row (people excepted), fed by food it eats; the kind sets the days.
	var missing: Array = species.keys().filter(func(sp): return not taming.cfg["kinds"].has(sp) and not taming.cfg.get("never", {}).has(sp))
	check(missing.is_empty(), "every animal kind has a taming row (missing %s)" % [missing])
	var days: Dictionary = {}

	for sp in ["chicken", "dog", "deer", "horse", "elk", "moose", "bear"]:
		days[sp] = int(taming.row(sp)["days"])

	check(days["chicken"] == 1 and days["chicken"] < days["dog"] and days["dog"] < days["deer"] and days["deer"] < days["horse"] and days["horse"] < days["elk"] and days["elk"] < days["moose"] and days["moose"] < days["bear"], "the kind sets the difficulty: chicken < dog < deer < horse < elk < moose < bear (%s)" % [days])
	check(taming.is_food("chicken", "suet_cake") and taming.is_food("chicken", "wheat") and taming.is_food("chicken", "oak_seed") and not taming.is_food("chicken", "raw_meat"), "birds eat seed and suet cake, not meat")
	check(taming.is_food("deer", "carrot") and not taming.is_food("deer", "raw_meat") and taming.is_food("dog", "raw_meat") and taming.is_food("bear", "berries"), "deer eat roots and grain, a dog meat, a bear berries")
	check(items.table.number_of("suet_cake") > 0 and not items.recipes.makers_of(items.table.number_of("suet_cake")).is_empty(), "a Suet cake is made from seed and animal fat")

	# A Food bowl at the origin, the player 40 m off: a chicken 10 m from it walks up and eats (a chicken's one day: tame).
	var bowl: int = lay_bowl(items, Vector3(0.0, GROUND, 0.0))
	check(taming.bowls.has(bowl), "a built Food bowl is noted")
	var box = box_of(items, bowl)
	box.add(items.table.number_of("suet_cake"), 2)
	stand(items, Vector3(0.0, GROUND, -40.0))
	var hen: int = animals.spawn("chicken", 10.0, 0.0)
	var jump: float = walk_to_eat(items, animals, hen)
	var bird: Dictionary = animals.animals.get(hen, {})
	check(jump <= 1.5 * 0.25 * 1.05 and jump > 0.0, "it walks to the bowl, never jumps (largest step %.2f m)" % jump)
	check(box.count_of(items.table.number_of("suet_cake")) == 1, "it ate one suet cake")
	check(str(bird.get("tamed_by", "")) == KEY and bool(bird.get("hand_tamed", false)) and int(bird.get("tame_bowl", 0)) == bowl and float(bird.get("hob_m", 0.0)) == 30.0, "fed once, the chicken is tame: tamed by the bowl's owner, by hand, kept within 30 m")
	var goals: Dictionary = items._goal_state_of(1)
	check(not goals.is_empty() and int(goals["goal_counts"].get(items._goal_count_key("animal_tamed", "chicken"), 0)) == 1, "it counts for the goal \"Tame an animal by feeding it\"")

	# Its tamer walks right up to it: it does not run.
	stand(items, bird["pos"] + Vector3(1.0, 0.0, 0.0))

	for _k in 20:
		animals._step(bird, 0.25, 1.0, infos[0]["pos"], 1.0, infos[0]["pos"])

	check(int(bird["state"]) != animals.FLEE and not animals.may_attack(bird, true), "it never flees from or attacks its tamer")

	# Bait taming (Dave 10 Dec 2026, R-ANIMAL-TAME-BAIT): newly tame it shows a green 100 and walks up to its tamer; the inner voice says
	# "I think it likes you."; then the number is gone and its owner may name it, once, from close by.
	bird.erase("greet_peer")
	taming.state(bowl)["tame"]["chicken"]["greet"] = true
	stand(items, Vector3(0.0, GROUND, -12.0))
	taming.tick(1.1, items.peer_positions())
	var tag: Array = taming.tags_for(1, infos[0]["pos"]).filter(func(r): return int(r[0]) == hen)
	check(not tag.is_empty() and int(tag[0][1]) == 100 and bool(tag[0][6]) and str(tag[0][4]) in ["m", "f"], "a newly tame one is tagged 100 (neon green), its sex drawn, and is the tamer's")
	var heard: Array = []
	items.send_thought = func(_p, _id, text, _k): heard.append(text)

	for _k in 400:
		if not bird.has("greet_peer"):
			break

		animals._step(bird, 0.25, flat(infos[0]["pos"], bird["pos"]), infos[0]["pos"], flat(infos[0]["pos"], bird["pos"]), infos[0]["pos"])

	check(flat(bird["pos"], infos[0]["pos"]) <= 2.5 and heard.has("I think it likes you."), "it walks right up to its tamer and the inner voice says it likes you (%.1f m)" % flat(bird["pos"], infos[0]["pos"]))
	taming.tick(1.1, items.peer_positions())
	tag = taming.tags_for(1, infos[0]["pos"]).filter(func(r): return int(r[0]) == hen)
	check(not tag.is_empty() and int(tag[0][1]) == -1, "greeted, its number is gone")
	items.peer_connected_hello(2, "stranger-key-0002")
	items.report_position(2, bird["pos"])
	check(taming.name_animal(2, hen, "Thief") == "It is not yours to name.", "a stranger cannot name it")
	check(taming.name_animal(1, hen, "  Henrietta\n") == "You named it Henrietta." and taming.state(bowl)["tame"]["chicken"]["name"] == "Henrietta", "its tamer names it")
	check(taming.name_animal(1, hen, "Other") == "It already has a name.", "named once")
	items.same_clan = func(x: String, y: String) -> bool: return x != "" and y != ""
	check(taming.is_owner(bird, "stranger-key-0002"), "a clan mate of its tamer owns it too")
	items.same_clan = Callable()
	items.peer_left(2)

	# Commands (slice 2): follow me, come, stay, back to its bowl; a posture is kept; food in hand, a tap feeds it once a game day.
	stand(items, Vector3(0.0, GROUND, -25.0))
	check(taming.act(1, "order", hen, "follow") == "Henrietta follows you." and bird.has("order_peer"), "Follow me: it answers its owner")
	stand(items, Vector3(40.0, GROUND, -40.0))

	for _k in 600:
		animals._step(bird, 0.25, INF, Vector3.INF, INF, Vector3.INF)

	check(flat(bird["pos"], infos[0]["pos"]) <= 3.5, "it follows its owner away from the bowl (%.1f m)" % flat(bird["pos"], infos[0]["pos"]))
	taming.tick(1.1, items.peer_positions())
	check(animals.animals.has(hen), "a follower far from its bowl is kept, not taken away")
	check(taming.act(1, "order", hen, "stay") == "Henrietta stays here." and float(bird["hob_m"]) == 8.0 and flat(bird["hob"], bird["pos"]) < 0.01, "Stay here: it keeps within 8 m of the spot")
	check(taming.act(1, "posture", hen, "aggressive") == "Henrietta is aggressive." and taming.state(bowl)["tame"]["chicken"]["posture"] == "aggressive", "a posture is kept")
	check(taming.act(2, "order", hen, "follow") == "It does not answer to you.", "it does not answer to anyone else")
	var wheat: int = items.table.number_of("wheat")
	items.inventory_of(1).add(wheat, 2)
	items.report_held(1, wheat)
	taming.state(bowl)["trust"]["chicken"] = [1.0, int(clock[0] / DAY) - 1]
	check(taming.act(1, "feed", hen, "") == "Henrietta eats from your hand." and items.inventory_of(1).count_of(wheat) == 1, "food in hand: it eats one piece")
	check(taming.act(1, "feed", hen, "") == "Henrietta has eaten today.", "once a game day")
	stand(items, bird["pos"] + Vector3(20.0, 0.0, 0.0))
	check(taming.act(1, "feed", hen, "") == "Get closer to feed it.", "feeding needs you beside it")
	# TODO W4 (13 Dec 2026): a tame sheep is shorn with a knife once a season. The tame chicken stands in for a sheep (the rows are per kind).
	stand(items, bird["pos"] + Vector3(1.0, 0.0, 0.0))
	check(taming.act(1, "feed", hen, "shear") == "Only a sheep gives wool.", "only a sheep is shorn")
	bird["sp"] = "sheep"
	taming.state(bowl)["tame"]["sheep"] = {"name": "Henrietta"}
	var wool: int = items.table.number_of("wool")
	items.report_held(1, wheat)
	check(taming.act(1, "feed", hen, "shear") == "Hold a knife to shear it.", "shearing needs a knife in hand")
	var knife: int = items.table.number_of("stone_knife")
	items.inventory_of(1).add(knife, 1)
	items.report_held(1, knife)
	check(taming.act(1, "feed", hen, "shear") == "You shear Henrietta: 8 wool." and items.inventory_of(1).count_of(wool) == 8, "a knife in hand: 8 wool")
	check(taming.act(1, "feed", hen, "").begins_with("Henrietta was shorn this season") and items.inventory_of(1).count_of(wool) == 8, "E with a knife: once a season")
	clock[0] += 92.0 * DAY
	check(taming.act(1, "feed", hen, "") == "You shear Henrietta: 8 wool." and items.inventory_of(1).count_of(wool) == 16, "the next season it is shorn again")
	clock[0] -= 92.0 * DAY   # back to the day the steps below expect
	bird["sp"] = "chicken"
	taming.state(bowl)["tame"].erase("sheep")
	items.report_held(1, wheat)
	# Thirsty, it drinks at water 6 m off (a fake pond east of it) and is then not thirsty.
	var pond_x: float = bird["pos"].x + 5.0
	animals.water_level = func(x, _z): return GROUND + 1.0 if x > pond_x else NAN
	bird["thirst"] = 1.0e6
	var drank: bool = false

	for _k in 400:
		animals._step(bird, 0.25, INF, Vector3.INF, INF, Vector3.INF)

		if float(bird.get("thirst", 1.0e6)) == 0.0:
			drank = true
			break

	check(drank and bird["pos"].x > pond_x - 3.0, "a thirsty tame one walks to water within 10 m and drinks its fill")
	animals.water_level = Callable()
	check(taming.act(1, "order", hen, "home") == "Henrietta goes back to its bowl." and float(bird["hob_m"]) == 30.0 and flat(bird["hob"], items._items[bowl]["pos"]) < 0.01, "Go back to its bowl")
	# Animals audit 3-1: one sent home (order home) far from its bowl (a sleigh horse unhitched 500 m off) is kept while a player is near it, not taken away.
	var stay_at: Vector3 = bird["pos"]
	bird["pos"] = items._items[bowl]["pos"] + Vector3(200.0, 0.0, 0.0)
	taming.tick(1.1, [bird["pos"] + Vector3(3.0, 0.0, 0.0)])   # the only player is beside it, 200 m from the bowl
	check(animals.animals.has(hen), "200 m from its bowl with its owner beside it: it is kept, not taken away")
	bird["pos"] = stay_at
	items.report_held(1, 0)

	# Slice 3. Hungry (its bowl empty, not fed by hand today): it will not take orders, and goes to stand by an owner who carries its food.
	var suet: int = items.table.number_of("suet_cake")
	var suet_had: int = box.count_of(suet)
	box.remove(suet, suet_had)
	taming.state(bowl)["tame"]["chicken"].erase("fed_day")
	clock[0] += DAY
	taming.cfg["fend_return"] = 1.0
	taming.catch_up(bowl)   # a new day with an empty bowl: catch_up marks the day, it has not eaten (and it came back)
	taming.cfg["fend_return"] = 0.75
	check(taming.hungry(bird) and taming.act(1, "order", hen, "follow") == "Henrietta is too hungry to listen.", "hungry, it will not listen")
	stand(items, bird["pos"] + Vector3(12.0, 0.0, 0.0))
	items.inventory_of(1).add(wheat, 1)

	for _k in 200:
		animals._step(bird, 0.25, INF, Vector3.INF, INF, Vector3.INF)

	check(flat(bird["pos"], infos[0]["pos"]) <= 2.5, "hungry, it comes to stand by its owner who carries its food (%.1f m)" % flat(bird["pos"], infos[0]["pos"]))
	# A Feedbag in hand feeds it from the pack.
	var bag: int = items.table.number_of("feedbag")
	items.inventory_of(1).add(bag, 1)
	items.report_held(1, bag)
	check(bag > 0 and taming.act(1, "feed", hen, "") == "Henrietta eats from your hand." and not taming.hungry(bird), "a Feedbag in hand: it eats from the food in the pack and is no longer hungry")
	items.report_held(1, 0)
	# Animals audit 3-2: a meal from its bowl feeds it for the day (the bowl's last meal eaten, it was "too hungry" all day).
	taming.state(bowl)["tame"]["chicken"].erase("fed_day")
	box.add(suet, 1)
	clock[0] += DAY
	taming.catch_up(bowl)
	check(box.count_of(suet) == 0 and not taming.hungry(bird), "it ate the bowl's last meal: fed, it listens all day")
	box.add(suet, suet_had)
	# Attack my target: the animal its owner last struck; it runs at it and bites.
	var foe: int = animals.spawn("deer", bird["pos"].x + 8.0, bird["pos"].z)
	taming.struck(animals.animals[foe], 1)
	var foe_hp: float = float(animals.animals[foe]["hp"])
	check(taming.act(1, "attack", hen, "") == "Henrietta goes for it." and int(bird.get("attack_id", 0)) == foe, "Attack my target: it goes for what its owner struck")

	for _k in 120:
		if not animals.animals.has(foe):
			break

		animals._step(bird, 0.25, INF, Vector3.INF, INF, Vector3.INF)

	check(not animals.animals.has(foe) or float(animals.animals[foe]["hp"]) < foe_hp, "it bites its target")
	animals.animals.erase(foe)
	bird.erase("attack_id")
	# Defend me: an animal hurts its owner; defensive, it goes for it; passive, it does not.
	var biter: int = animals.spawn("deer", bird["pos"].x + 5.0, bird["pos"].z)
	taming.state(bowl)["tame"]["chicken"]["posture"] = "passive"
	taming.owner_hurt(1, biter)
	check(not bird.has("attack_id"), "passive: it leaves its owner's attacker be")
	taming.state(bowl)["tame"]["chicken"]["posture"] = "defensive"
	taming.owner_hurt(1, biter)
	check(int(bird.get("attack_id", 0)) == biter, "defensive: it goes for its owner's attacker")
	animals.animals.erase(biter)
	bird.erase("attack_id")
	taming.state(bowl)["tame"]["chicken"]["posture"] = "passive"
	check(taming.act(1, "hitch", hen, "") == "Take the handle of a sleigh or wagon first.", "Hitch needs a sleigh or wagon in hand")

	# A deer: one step a game day; a player within 15 m of the bowl keeps it off.
	stand(items, Vector3(0.0, GROUND, -40.0))
	box.add(items.table.number_of("carrot"), 10)
	var deer: int = animals.spawn("deer", -12.0, 5.0)
	walk_to_eat(items, animals, deer)
	check(int(taming.state(bowl)["trust"].get("deer", [0, 0])[0]) == 1 and not animals.animals[deer].has("tamed_by"), "a deer fed once has one step of its 6 days")
	check(taming.gap(bowl, "deer") < 15.0 and taming.gap(bowl, "deer") > 3.0 and taming.gap(bowl, "chicken") == 3.0, "the gap it keeps from a player shrinks as it tames (%.1f m)" % taming.gap(bowl, "deer"))
	taming.tick(1.1, items.peer_positions())
	tag = taming.tags_for(1, infos[0]["pos"]).filter(func(r): return int(r[0]) == deer)
	check(not tag.is_empty() and int(tag[0][1]) == 16, "a deer being won shows its trust over it (%s)" % [tag])
	taming.tick(1.1, items.peer_positions())
	check(not animals.animals[deer].has("bowl_lure"), "it eats once a game day")
	clock[0] += DAY
	stand(items, Vector3(0.0, GROUND, -8.0))
	taming.tick(1.1, items.peer_positions())
	check(not animals.animals[deer].has("bowl_lure"), "a player within 15 m of the bowl keeps it off")
	stand(items, Vector3(0.0, GROUND, -40.0))
	walk_to_eat(items, animals, deer)
	check(int(taming.state(bowl)["trust"]["deer"][0]) == 2, "the next game day it eats again: two steps")

	# Bowl home (Dave 16 Dec 2026, "I thought the animal taming would hang around the bowl"): fed and not yet tame, it stays about the bowl.
	var doe: Dictionary = animals.animals[deer]
	check(int(doe.get("bowl_home", 0)) == bowl and int(taming.visitors.get(bowl, {}).get("deer", 0)) == deer, "fed, the deer keeps a home at the bowl")
	doe["pos"] = Vector3(70.0, GROUND, 0.0)
	doe["state"] = animals.GRAZE
	var far_p: Vector3 = Vector3(0.0, GROUND, -400.0)

	for _k in 600:
		animals._step(doe, 0.25, flat(far_p, doe["pos"]), far_p, flat(far_p, doe["pos"]), far_p)

	check(flat(doe["pos"], Vector3.ZERO) <= 26.0, "wandered 70 m off and calm, it walks back within 25 m of the bowl (%.1f m)" % flat(doe["pos"], Vector3.ZERO))
	var keep_d: float = flat(doe["pos"], Vector3.ZERO)
	doe["pos"] = Vector3(40.0, GROUND, 0.0)
	doe["state"] = animals.GRAZE
	animals._step(doe, 0.25, 5.0, Vector3(40.0, GROUND, -5.0), 5.0, Vector3(40.0, GROUND, -5.0))
	check(not doe.has("bowl_home_back"), "a player near: it does not walk to the bowl past them")
	animals.animals.erase(deer)   # a restart: the animal is gone, its kind's trust stays on the bowl
	stand(items, Vector3(0.0, GROUND, -40.0))
	taming.cfg["come_m"] = [400.0, 400.0]
	taming.tick(1.1, items.peer_positions())
	var back: int = int(taming.visitors.get(bowl, {}).get("deer", 0))
	check(back != 0 and animals.animals.has(back) and int(animals.animals[back].get("bowl_home", 0)) == bowl and flat(animals.animals[back]["pos"], Vector3.ZERO) >= 390.0, "gone, another deer is made out of view and comes in (kept %.1f m)" % keep_d)
	taming.cfg.erase("come_m")
	deer = back
	animals.animals[deer]["pos"] = Vector3(-12.0, GROUND, 5.0)

	# Food left in the bowl: days nobody saw it eat cost no trust.
	clock[0] += 3.0 * DAY
	taming.cfg["fend_return"] = 1.0   # the tame chicken's empty-bowl days: it comes back (the 75% is checked below)
	taming.catch_up(bowl)
	taming.cfg["fend_return"] = 0.75
	check(int(taming.state(bowl)["trust"].get("deer", [0, 0])[0]) == 2, "three game days with carrots in the bowl and the deer keeps its two steps")
	box.remove(items.table.number_of("carrot"), box.count_of(items.table.number_of("carrot")))
	taming.state(bowl)["trust"]["deer"][1] = int(clock[0] / DAY)

	# Three days the deer is not fed cost its two steps (the first day is its day off); the tame chicken eats a suet cake from the bowl each day.
	box.add(items.table.number_of("suet_cake"), 3 - box.count_of(items.table.number_of("suet_cake")))
	clock[0] += 3.0 * DAY
	taming.catch_up(bowl)
	check(not taming.state(bowl)["trust"].has("deer"), "three game days unfed and the deer's two steps are gone")
	check(taming.state(bowl)["tame"].has("chicken") and bird.has("tamed_by") and box.count_of(items.table.number_of("suet_cake")) == 0, "the tame chicken ate a suet cake from the bowl each of those days and stays tame")
	taming.state(bowl)["trust"]["deer"] = [4.0, int(clock[0] / DAY) - 1]

	# A blow to a deer near the bowl ends the deer's trust there.
	animals.damage(deer, 0.1, 1)
	check(not taming.state(bowl)["trust"].has("deer"), "a blow to a deer near the bowl and its trust is gone")

	# The tame chicken: a day with no suet cake costs its one step and it goes wild.
	box.remove(items.table.number_of("suet_cake"), box.count_of(items.table.number_of("suet_cake")))
	clock[0] += DAY
	taming.cfg["fend_return"] = 1.0
	taming.catch_up(bowl)
	check(taming.state(bowl)["tame"].has("chicken"), "a day with an empty bowl: it fed itself and came back (the 75%)")
	clock[0] += DAY
	taming.cfg["fend_return"] = 0.0
	taming.catch_up(bowl)
	taming.cfg["fend_return"] = 0.75
	check(not taming.state(bowl)["tame"].has("chicken") and not bird.has("tamed_by") and not bird.has("hob"), "a day with an empty bowl and it did not come back: wild again (the 25%)")

	# Nothing in the bowl (Dave 10 Dec; coordinator 11 Dec): a grazer eats the grass about, a bear the bushes while they bear, a hunter must go off;
	# food for it in a wagon near the bowl comes first.
	check(taming._fend(bowl, "horse", []), "a hungry tame horse grazes nearby and is fed")
	items.season_now = func(): return "summer"
	check(taming._fend(bowl, "bear", []), "a hungry tame bear eats from the bushes in summer")
	items.season_now = func(): return "winter"
	check(not taming._fend(bowl, "bear", []) and not taming._fend(bowl, "wolf", []), "in winter the bear, and a wolf any time, go off to hunt")
	items.season_now = Callable()
	var wagon: int = items._next_id
	items._next_id += 1
	items._items[wagon] = {"number": items.table.number_of("small_wagon"), "count": 1, "pos": items._items[bowl]["pos"] + Vector3(10.0, 0.0, 0.0), "left": 1.0e9, "struct": {"kind": "small_wagon", "yaw": 0.0, "uid": items._next_uid}}
	items._chests[items._next_uid] = items._new_store("small_wagon")
	var cart_box = items._chests[items._next_uid]
	items._next_uid += 1
	var meat: int = items.table.number_of("raw_meat")
	cart_box.add(meat, 2)
	check(taming._fend(bowl, "wolf", []) and cart_box.count_of(meat) == 1, "a hungry wolf eats meat from the wagon 10 m from its bowl")
	items._items.erase(wagon)

	# Log skidding (QA #106): a tame horse with a Logging bridle hooks the nearest two loose logs, pulls them behind it, and lets go on E.
	var horse_id: int = animals.spawn("horse", 20.0, 20.0)
	var horse: Dictionary = animals.animals[horse_id]
	taming.tether(horse, bowl, items._items[bowl]["pos"], KEY)
	taming.state(bowl)["tame"]["horse"] = {"by": KEY, "fed_day": taming._today()}
	horse["heading"] = 0.0   # facing +x
	stand(items, Vector3(22.0, GROUND, 20.0))
	var log_n: int = items.table.number_of("log")
	var logs: Array = []

	for k in 3:
		logs.append(items._next_id)
		items._items[items._next_id] = {"number": log_n, "count": 1, "pos": Vector3(21.0 + float(k) * 2.5, GROUND, 22.0), "left": 1.0e9}
		items._next_id += 1

	check(taming.act(1, "skid", horse_id, "attach").begins_with("Put a Logging bridle"), "no bridle, no hooking")
	items.inventory_of(1).add(items.table.number_of("logging_bridle"), 1)
	check(taming.act(1, "skid", horse_id, "bridle") == "It wears the logging bridle." and items.inventory_of(1).count_of(items.table.number_of("logging_bridle")) == 0, "the bridle goes on from the pack")
	check(taming.act(1, "skid", horse_id, "attach") == "It is hooked to 2 logs." and items._items[logs[0]].has("skid") and items._items[logs[1]].has("skid") and not items._items[logs[2]].has("skid"), "it hooks the nearest two logs")
	horse["pos"] = Vector3(40.0, GROUND, 20.0)
	taming.drag(horse)
	var bundle: Vector3 = (items._items[logs[0]]["pos"] + items._items[logs[1]]["pos"]) * 0.5
	check(absf(bundle.x - 37.0) < 0.1 and absf(bundle.z - 20.0) < 0.1 and (items._items[logs[0]]["pos"] as Vector3).distance_to(items._items[logs[1]]["pos"]) < 1.0, "the two logs follow in a tight bundle behind it (%s)" % str(bundle))
	check(not items._loose_log(items._items[logs[0]]), "a hooked log is not a loose log")
	stand(items, Vector3(37.0, GROUND, 21.0))
	items._pickup(1, items.inventory_of(1), logs[0])
	check(not items._items[logs[0]].has("skid") and not items._items[logs[1]].has("skid") and not horse.has("skid") and items._items.has(logs[0]), "E on a hooked log lets the bundle go, and nothing is picked up")
	check(taming.act(1, "skid", horse_id, "unbridle").begins_with("You take the logging bridle off") and items.inventory_of(1).count_of(items.table.number_of("logging_bridle")) == 1, "the bridle comes off back into the pack")
	# G1 riding slice 1: a Riding saddle and a Leather - Bridle go on as one set, come off as one, never with a logging bridle, and drop
	# beside the horse when it goes wild.
	var saddle_n: int = items.table.number_of("riding_saddle")
	var rein_n: int = items.table.number_of("leather_bridle")
	check(taming.act(1, "ride", horse_id, "saddle").begins_with("You need a saddle and a Leather - Bridle"), "no tack in the pack, no saddle")
	items.inventory_of(1).add(saddle_n, 1)
	items.inventory_of(1).add(rein_n, 1)
	check(taming.act(1, "ride", horse_id, "saddle") == "It wears the saddle and bridle." and items.inventory_of(1).count_of(saddle_n) == 0 and items.inventory_of(1).count_of(rein_n) == 0 and bool(horse.get("saddled", false)) and bool(taming.state(bowl)["tame"]["horse"].get("saddle", false)), "the saddle and bridle go on from the pack")
	check(taming.act(1, "skid", horse_id, "bridle").begins_with("Take the saddle off"), "no logging bridle over a saddle")
	check(taming.act(1, "ride", horse_id, "unsaddle").begins_with("You take the saddle and bridle off") and items.inventory_of(1).count_of(saddle_n) == 1 and items.inventory_of(1).count_of(rein_n) == 1 and not horse.has("saddled"), "both come off back into the pack")
	check(taming.act(1, "skid", horse_id, "bridle") == "It wears the logging bridle." and taming.act(1, "ride", horse_id, "saddle").begins_with("Take the logging bridle off"), "no saddle over a logging bridle")
	taming.act(1, "skid", horse_id, "unbridle")
	# G1 riding 2 S2: three saddles. The one in hand goes on, else the first in ride.saddles order in the pack; each comes off as itself.
	var trav_n: int = items.table.number_of("travellers_saddle")
	var war_n: int = items.table.number_of("war_saddle")
	items.inventory_of(1).add(trav_n, 1)
	items.inventory_of(1).add(war_n, 1)
	items._held[1] = war_n
	check(taming.act(1, "ride", horse_id, "saddle") == "It wears the saddle and bridle." and str(taming.state(bowl)["tame"]["horse"].get("saddle_kind", "")) == "war_saddle" and str(horse.get("saddle_kind", "")) == "war_saddle" and items.inventory_of(1).count_of(war_n) == 0 and items.inventory_of(1).count_of(saddle_n) == 1, "the War saddle in hand goes on")
	var off_before: int = items._items.size()
	check(taming.act(1, "ride", horse_id, "unsaddle").begins_with("You take the saddle") and items.inventory_of(1).count_of(war_n) == 1 and not taming.state(bowl)["tame"]["horse"].has("saddle_kind") and not horse.has("saddle_kind"), "the War saddle comes off as itself")
	check(items._items.size() == off_before, "unsaddled into the pack: nothing drops (no copy at the feet)")
	var full_n: int = items.table.number_of("stone")
	var full_inv = items.inventory_of(1)
	var full_saved: Array = [Array(full_inv.numbers), Array(full_inv.counts)]
	items.give(1, full_n, 100000)   # a full pack (what does not fit lies at the feet and stays; no later check counts stone)
	var full_before: Array = items._items.keys()
	taming.give_tack(1, war_n)
	var full_new: Array = items._items.keys().filter(func(k): return not full_before.has(k))
	check(full_new.size() == 1 and int(items._items[full_new[0]]["number"]) == war_n and float(items._items[full_new[0]].get("left", 0.0)) >= float(items.CLEARED_LIFETIME_S) - 1.0, "a full pack: the tack lies at the feet, one copy, and never despawns")
	for k in full_new:
		items._items.erase(k)
	for i in full_inv.numbers.size():
		full_inv.numbers[i] = int(full_saved[0][i]) if i < full_saved[0].size() else 0
		full_inv.counts[i] = int(full_saved[1][i]) if i < full_saved[1].size() else 0
	items._held.erase(1)
	taming.act(1, "ride", horse_id, "saddle")
	check(str(taming.state(bowl)["tame"]["horse"].get("saddle_kind", "")) == "riding_saddle" and items.inventory_of(1).count_of(saddle_n) == 0, "nothing in hand: the first saddle in order (Riding saddle) goes on")
	taming.act(1, "ride", horse_id, "unsaddle")
	items.inventory_of(1).remove(saddle_n, 1)
	taming.act(1, "ride", horse_id, "saddle")
	check(str(taming.state(bowl)["tame"]["horse"].get("saddle_kind", "")) == "travellers_saddle" and items.inventory_of(1).count_of(trav_n) == 0, "no Riding saddle: the Traveller's saddle goes on")
	taming.state(bowl)["tame"]["horse"].erase("saddle_kind")   # a record saved before S2: saddled, no kind
	horse.erase("saddle_kind")
	taming.act(1, "ride", horse_id, "unsaddle")
	check(items.inventory_of(1).count_of(saddle_n) == 1 and items.inventory_of(1).count_of(trav_n) == 0, "an old record with no saddle kind gives back a Riding saddle")
	items.inventory_of(1).add(trav_n, 1)   # the Traveller's saddle the old record "lost" in this test
	var war_drop: int = items._items.size()
	var war_count: int = items._items.values().filter(func(it): return int(it.get("number", 0)) == war_n).size()
	taming._drop_tack({"saddled": true, "saddle_kind": "war_saddle", "pos": Vector3(5.0, GROUND, 5.0)})
	check(items._items.size() == war_drop + 2 and items._items.values().filter(func(it): return int(it.get("number", 0)) == war_n).size() == war_count + 1, "dropped tack is its own saddle (War saddle)")
	items.inventory_of(1).remove(trav_n, 1)
	items.inventory_of(1).remove(war_n, 1)
	taming.act(1, "ride", horse_id, "saddle")
	var tack_before: int = items._items.size()
	taming.untie(horse)
	var tack_found: Array = []

	for tid in items._items:
		if int(items._items[tid].get("number", 0)) in [saddle_n, rein_n] and flat(items._items[tid]["pos"], horse["pos"]) < 1.5:
			tack_found.append(int(items._items[tid]["number"]))

	check(items._items.size() == tack_before + 2 and tack_found.has(saddle_n) and tack_found.has(rein_n) and not horse.has("saddled"), "a saddled horse gone wild drops its saddle and bridle beside it (%s)" % str(tack_found))
	var bowl_before: int = items._items.size()
	taming.state(bowl)["tame"]["horse"]["saddle_kind"] = "travellers_saddle"
	var trav_before: int = items._items.values().filter(func(it): return int(it.get("number", 0)) == trav_n).size()
	taming.bowl_gone(bowl, items._items[bowl])   # its record still says saddled, and no animal of it is about
	check(items._items.size() == bowl_before + 2, "a Food bowl that goes drops the riding tack its record kept (%d new)" % (items._items.size() - bowl_before))
	check(items._items.values().filter(func(it): return int(it.get("number", 0)) == trav_n).size() == trav_before + 1, "the bowl's tack is the record's own saddle (Traveller's saddle)")
	taming.state(bowl)["tame"]["horse"].erase("saddle")
	taming.state(bowl)["tame"]["horse"].erase("saddle_kind")
	# G1 riding slice 2: a saddled tame horse of yours carries you; it follows your reported spot, stays where you get off, and refuses
	# orders while ridden; you are off when you go far from it (a respawn, an admin move) or it is hurt.
	taming.tether(horse, bowl, items._items[bowl]["pos"], KEY)
	horse["pos"] = Vector3(20.0, GROUND, 20.0)
	horse["hp"] = 10.0
	stand(items, Vector3(21.0, GROUND, 20.0))
	check(taming.act(1, "ride", horse_id, "mount").begins_with("Put the saddle and bridle on"), "no saddle, no riding")
	taming.state(bowl)["tame"]["horse"]["saddle"] = true
	horse["saddled"] = true
	var sent: Array = []
	taming.send_riding = func(p: int, id: int) -> void: sent.append([p, id])
	check(taming.act(1, "ride", horse_id, "mount").begins_with("You ride") and int(horse.get("rider", 0)) == 1 and int(taming.rider_of.get(1, 0)) == horse_id and str(horse.get("order", "")) == "stay" and sent.back() == [1, horse_id], "a saddled tame horse of yours carries you (%s)" % str(sent))
	check(taming.act(1, "order", horse_id, "follow") == "It has a rider." and taming.act(1, "ride", horse_id, "unsaddle") == "It has a rider.", "no orders and no unsaddling under a rider")
	stand(items, Vector3(26.0, GROUND + 0.9, 20.0))   # a reported position is the body's middle
	taming.ridden_step(horse)
	check(flat(horse["pos"], Vector3(26.0, GROUND, 20.0)) < 0.01 and absf(float(horse["pos"].y) - GROUND) < 0.01 and bool(horse.get("moving", false)), "the horse goes where its rider goes, at their feet (%s)" % str(horse["pos"]))
	taming.act(1, "ride", horse_id, "dismount")
	check(not horse.has("rider") and not taming.rider_of.has(1) and sent.back() == [1, 0] and str(horse.get("order", "")) == "stay" and flat(horse.get("hob", Vector3.INF), Vector3(26.0, 0.0, 20.0)) < 0.01, "getting off: it stays where you got off")
	taming.act(1, "ride", horse_id, "mount")
	stand(items, Vector3(60.0, GROUND, 20.0))
	taming.ridden_step(horse)
	check(not taming.rider_of.has(1) and not horse.has("rider"), "a rider far from the horse (a respawn, an admin move) is off")
	stand(items, Vector3(27.0, GROUND, 20.0))
	taming.act(1, "ride", horse_id, "mount")
	horse["hp"] = 8.0
	taming._check_riders()
	check(not taming.rider_of.has(1), "a hurt horse throws its rider")
	horse["hp"] = 10.0
	horse["saddle_kind"] = "war_saddle"   # G1 riding 2 S2: a War saddle holds its rider fast
	taming.act(1, "ride", horse_id, "mount")
	horse["hp"] = 8.0
	taming._check_riders()
	check(taming.rider_of.has(1), "a War saddle rider stays on when the horse is hit")
	taming.dismount(1, "")
	horse.erase("saddle_kind")
	horse["hp"] = 10.0
	check(taming.act(1, "ride", horse_id, "mount").begins_with("You ride") and int(horse.get("state", -1)) == 0, "mounted: it stands under its rider (GRAZE, never lying)")
	items.kill(1, "test")
	check(not taming.rider_of.has(1) and not horse.has("rider"), "a rider who dies is off, even if they respawn near")
	stand(items, Vector3(26.5, GROUND, 20.0))
	check(taming.act(1, "ride", horse_id, "mount").begins_with("You ride"), "back in the saddle")
	taming.untie(horse)
	check(not taming.rider_of.has(1) and not horse.has("rider"), "a horse gone wild has no rider")

	taming.state(bowl)["tame"]["horse"]["bridle"] = true   # a Logging bridle on (animals audit 3-3): kept only with the bowl's record
	var logging_n: int = items.table.number_of("logging_bridle")
	var skid_before: int = items._items.values().filter(func(it): return int(it.get("number", 0)) == logging_n).size()   # counts Logging bridles only (a riding saddle drops too)
	taming.bowl_gone(bowl, items._items[bowl])
	check(items._items.values().filter(func(it): return int(it.get("number", 0)) == logging_n).size() == skid_before + 1, "a Food bowl that goes drops the Logging bridle its record kept")
	taming.state(bowl)["tame"]["horse"].erase("bridle")

	for lid in logs:
		items._items.erase(lid)

	animals.animals.erase(horse_id)
	# Slice 2 (QA #106): a Logging axe's tree falls as one Felled trunk; a saw cuts 8 ft or 12 ft logs off its nearest end.
	var whole_rows: Array = items._fall_pieces(999999, {"species": "oak", "yaw": 0.0, "pitch": 0.0, "length": 16.0, "radius": 0.4, "whole": true}, Vector3(30.0, GROUND, 30.0))
	var trunk_rows: Array = whole_rows.filter(func(r): return int(r[0]) == items.table.number_of("felled_trunk"))
	check(trunk_rows.size() == 1 and is_equal_approx(float(trunk_rows[0][5]), 15.0) and whole_rows.filter(func(r): return items._rolls_item(int(r[0]))).is_empty(), "a whole tree falls as one 15 m trunk, no logs (%d rows)" % whole_rows.size())
	var trunk: int = items._next_id
	items._items[trunk] = {"number": items.table.number_of("felled_trunk"), "count": 1, "pos": Vector3(30.0, GROUND, 30.0), "left": 1.0e9, "rot_y": 0.0, "trunk_m": 6.0, "of": log_n}
	items._next_id += 1
	stand(items, Vector3(32.0, GROUND, 31.0))
	items._pickup(1, items.inventory_of(1), trunk, 8)
	check(items._items.has(trunk) and is_equal_approx(float(items._items[trunk]["trunk_m"]), 6.0), "no saw on the hotbar, no cut")
	items.inventory_of(1).numbers[9] = items.table.number_of("copper_saw")   # on the hotbar
	items.inventory_of(1).counts[9] = 1
	var logs_before: int = items._items.values().filter(func(i): return int(i["number"]) == log_n).size()
	items._pickup(1, items.inventory_of(1), trunk, 12)
	check(absf(float(items._items[trunk]["trunk_m"]) - 2.34) < 0.01 and (items._items[trunk]["pos"] as Vector3).x < 30.0 and items._items.values().filter(func(i): return int(i["number"]) == log_n).size() == logs_before + 1, "held E saws a 12 ft log off the near end (%s m left)" % str(items._items[trunk]["trunk_m"]))
	items._pickup(1, items.inventory_of(1), trunk, 8)
	check(not items._items.has(trunk) and items._items.values().filter(func(i): return int(i["number"]) == log_n).size() >= logs_before + 1, "the last short piece is the last log")

	# Tamed again, its tamer's blow makes it wild (the first chicken and the deer taken away: the nearest one with food comes first).
	animals.animals.erase(hen)
	animals.animals.erase(deer)
	box.add(items.table.number_of("wheat"), 1000)   # a few handfuls of grain at real weight (taming.json meal_kg)
	var hen2: int = animals.spawn("chicken", 8.0, 2.0)
	walk_to_eat(items, animals, hen2)
	check(animals.animals.has(hen2) and animals.animals[hen2].has("tamed_by"), "a second chicken tamed on wheat")
	animals.damage(hen2, 0.1, 1)
	check(animals.animals.has(hen2) and not animals.animals[hen2].has("tamed_by") and not taming.state(bowl)["tame"].has("chicken"), "its tamer's blow and it is wild again")

	animals.animals.erase(hen2)

	# A dog fed on its days follows as a companion, recorded as hand-tamed by the player.
	box.add(items.table.number_of("raw_meat"), 3)
	var dog: int = animals.spawn("dog", -6.0, -6.0)
	taming.state(bowl)["trust"]["dog"] = [float(days["dog"]) - 1.0, int(clock[0] / DAY) - 1]
	walk_to_eat(items, animals, dog)
	var rid: String = str(animals.animals.get(dog, {}).get("companion_id", ""))
	var rec: Dictionary = animals.companions.records.get(rid, {})
	check(rid != "" and str(rec.get("owner_key", "")) == KEY and str(rec.get("tamed_by", "")) == KEY and bool(rec.get("hand_tamed", false)), "a dog fed on its days becomes its tamer's companion, hand-tamed")

	# Restart: the bowl's trust comes back with it.
	taming.state(bowl)["trust"]["horse"] = [5.0, int(clock[0] / DAY)]
	items._dirty = true
	items.save()
	items._finish_writer()
	var again = make_items(false)
	var found: int = 0

	for id in again._items:
		if str(again._items[id].get("struct", {}).get("kind", "")) == "food_bowl":
			found = int(id)

	check(found != 0 and again.taming.bowls.has(found), "the bowl is there after a restart and noted again")
	check(found != 0 and int(again.taming.state(found)["trust"].get("horse", [0, 0])[0]) == 5, "its trust survives the restart")

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)
