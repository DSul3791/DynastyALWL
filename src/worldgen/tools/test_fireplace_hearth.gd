extends SceneTree

# The Fireplace works as a campfire (Dave 1 Jan 2027: "the fireplace should act exactly the same as a campfire but it cant take logs. it can only
# take kindling, sticks and firewood. it should also have the same inventory type interface and can be used to make clay items like a campfire";
# plan FIREPLACE_CAMPFIRE_PLAN.md), through the real ServerItems:
#   1. a finished Fireplace gets its hearth fire (a fire record marked by the Fireplace's item number), cold, sent with "hearth";
#   2. its store takes kindling, sticks, firewood and food, never logs, blocks, driftwood or tinder (the put rule and F from the pack);
#   3. it lights as a campfire and the Fireplace's lit follows; it serves the campfire recipes; it roasts raw food in its store;
#   4. rain never puts it out, and it cannot be picked up;
#   5. one pot over a fireplace: the campfire pot or the cooking crane;
#   6. the town's winter fire (crew_light_fuel) feeds and lights it;
#   7. an older save's lit Fireplace (lights.json fuel_left) gets its fuel back as whole firewood, lit, and the part-made charcoal; save and load keep
#      one hearth fire with its store, lit;
#   8. the Fireplace taken down: its hearth fire goes and its store lies on the ground;
#   9. (run before 7) the hearth is no campfire for the camp cook, the Map, placement gaps or burns; it keeps its world time; Load from piles refuses
#      logs; a fire arrow lights the hearth; E in the rain lights it under its hood.
#   godot --headless --path . --script res://src/worldgen/tools/test_fireplace_hearth.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const StoreRules := preload("res://src/shared/store_rules.gd")
const PlacementRules := preload("res://src/shared/placement_rules.gd")
const WalkWorld := preload("res://src/stream/npc_walk_world.gd")

const DIR := "user://test_fireplace_hearth"
const HOME := Vector3(100.0, 5.0, 100.0)

var failures: int = 0
var rain: float = 0.0
var said: Array = []


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += 0 if ok else 1


func make():
	var f = ItemsScript.new()
	f.send_full = func(_p, _b): pass
	f.send_slots = func(_p, _b): pass
	f.send_world_items = func(_p, _a, _r): pass
	f.send_notice = func(_p, t): said.append(str(t))
	f.setup(ItemTableScript.load_default(), DIR)
	f.ground_height = func(_x, _z): return HOME.y
	f.weather_at = func(_pos): return {"rain": rain, "snow": 0.0, "wind": 0.0, "temp_c": 0.0}
	f.weather_now = func(): return {"rain": rain, "snow": 0.0, "wind": 0.0, "temp_c": 0.0}
	f.rain_now = func(): return rain
	f.cover_at = func(_p): return 0.0   # no roof anywhere: the hearth must not care
	f.peer_connected_hello(1, "hearth001")
	f._characters[f._peer_key[1]]["grace_s"] = 0.0
	f.report_position(1, HOME)
	return f


func hearth_of(f, fireplace: int) -> int:
	var spot: Vector3 = f._hearth_spot(f._items[fireplace])
	var found: int = -1
	var count: int = 0

	for id in f._items:
		if f._is_hearth(f._items[id]) and (f._items[id]["pos"] as Vector3).distance_to(spot) <= 0.3:
			found = int(id)
			count += 1

	return found if count == 1 else (-2 if count > 1 else -1)


func store_of(f, hid: int):
	return f._fire_store(f._items[hid]["fire"])


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var f = make()
	var inv = f.inventory_of(1)
	var n: Callable = func(id: String) -> int: return f.table.number_of(id)

	# 1. The hearth fire.
	var fp: int = f.dev_place("fireplace@%f,%f,0" % [HOME.x + 1.0, HOME.z])
	var hid: int = hearth_of(f, fp)
	check(fp != 0 and hid >= 0, "a finished Fireplace has one hearth fire at its hearth (%d)" % hid)
	check(hid >= 0 and int(f._items[hid]["fire"]["state"]) == 8 and not bool(f._items[fp]["struct"].get("lit", false)), "it starts cold and the Fireplace is not lit")
	check(hid >= 0 and bool(f._fire_extra(f._items[hid]).get("hearth", false)), "its row tells the client it is a hearth fire")
	f._lights_tick(0.25)
	check(hearth_of(f, fp) == hid, "the slow tick finds the same hearth fire, it lays no second one")
	var site: int = f._next_id
	f._items[site] = {"number": n.call("fireplace"), "count": 1, "pos": HOME + Vector3(-6.0, 0.0, 0.0), "left": 1.0e9, "struct": {"kind": "fireplace", "yaw": 0.0, "site": {"need": {}}}}
	f._next_id += 1
	f._lights_tick(0.25)
	check(hearth_of(f, site) == -1, "a Fireplace still a blueprint site has no hearth fire")
	f._items.erase(site)

	# 2. What its store takes.
	var cooking: Dictionary = f._cooking

	for wood in ["kindling", "stick", "firewood"]:
		check(StoreRules.fire_takes(wood, cooking, true) and f._fire_takes(wood, f._items[hid]), "the hearth takes %s" % wood)

	for wood in ["log", "log_oak", "wooden_block", "driftwood", "tree_roots", "tinder"]:
		check(not StoreRules.fire_takes(wood, cooking, true) and not f._fire_takes(wood, f._items[hid]) and StoreRules.fire_takes(wood, cooking), "the hearth refuses %s (a campfire takes it)" % wood)

	check(f._fire_takes("raw_meat", f._items[hid]) and not f._fire_takes("stone", f._items[hid]), "it takes raw meat to roast, never stone")
	inv.add(n.call("log"), 1)
	said.clear()
	f._fuel(1, inv, hid)
	check(inv.count_of(n.call("log")) == 1 and store_of(f, hid).count_of(n.call("log")) == 0 and said.has(ItemsScript.HEARTH_REFUSE_SAY), "F with only a log: the log stays in the pack, the player is told why (%s)" % str(said))
	inv.add(n.call("firewood"), 4)
	f._fuel(1, inv, hid)
	check(store_of(f, hid).count_of(n.call("firewood")) == 1 and inv.count_of(n.call("log")) == 1, "F with a log and firewood: one firewood goes in, the log stays")

	for _k in 3:
		f._fuel(1, inv, hid)

	check(store_of(f, hid).count_of(n.call("firewood")) == 4 and int(f._items[hid]["fire"]["state"]) == 9, "four firewood in: a laid fire")

	# 3. Lit as a campfire; the Fireplace follows; campfire recipes; roasting.
	check(not f.station_near(1, "campfire"), "cold: it serves no campfire recipe")
	f._light(1, inv, hid)
	check(ItemsScript.fire_is_lit(int(f._items[hid]["fire"]["state"])), "E lights it as a campfire")
	check(f._fire_class_of_state(int(f._items[hid]["fire"]["state"])) == "firewood", "three or more firewood: the medium (firewood) fire")
	f._lights_tick(0.25)
	check(bool(f._items[fp]["struct"].get("lit", false)), "the Fireplace is lit with it (its flames, smoke, comfort and crane)")
	check(f.station_near(1, "campfire"), "lit: it serves the campfire recipes (clay pot, bricks, dishes)")
	store_of(f, hid).add(n.call("raw_meat"), 2)
	var raw_before: int = store_of(f, hid).count_of(n.call("raw_meat"))

	for _k in 40:
		f._fires(1.0)

	check(store_of(f, hid).count_of(n.call("raw_meat")) < raw_before, "raw meat in its store roasts (%d of %d left)" % [store_of(f, hid).count_of(n.call("raw_meat")), raw_before])

	# 4. Rain and pick up.
	rain = 1.0
	f._items[hid]["fire"]["covered"] = false

	for _k in 10:
		f._fires(1.0)

	check(ItemsScript.fire_is_lit(int(f._items[hid]["fire"]["state"])), "heavy rain with no roof: the hearth burns on (under its breast and chimney)")
	rain = 0.0
	f._put_out_fire(1, hid)
	said.clear()
	f._pick_up_fire(1, inv, hid)
	check(f._items.has(hid) and not said.is_empty(), "a hearth fire cannot be picked up (%s)" % str(said))
	f._lights_tick(0.25)
	check(not bool(f._items[fp]["struct"].get("lit", false)), "put out: the Fireplace is out too")

	# 5. One pot over a fireplace.
	var at: Vector3 = f._items[hid]["pos"]
	check(not is_nan(f._snap_to_fire(1, at + Vector3(0.1, 0.0, 0.0)).y), "a campfire pot may hang over the hearth fire")
	var crane: int = f._next_id
	f._items[crane] = {"number": n.call("fireplace_cooking_crane"), "count": 1, "pos": at + Vector3(1.2, 0.0, 0.3), "left": 1.0e9, "struct": {"kind": "fireplace_cooking_crane", "yaw": 0.0}}
	f._next_id += 1
	check(is_nan(f._snap_to_fire(1, at).y), "not while a cooking crane stands by the fireplace")
	f._items.erase(crane)
	var pot: int = f._next_id
	f._items[pot] = {"number": n.call("campfire_pot"), "count": 1, "pos": at, "left": 1.0e9, "struct": {"kind": "campfire_pot", "yaw": 0.0}}
	f._next_id += 1
	f._refresh_pots()
	check(f._hearth_pot_near(at + Vector3(1.2, 0.0, 0.3), 2.5), "a crane set down by a fireplace with a campfire pot in it is refused")
	f._items.erase(pot)
	f._refresh_pots()

	# 6. The town's winter fire.
	f._fire_clear_wood(store_of(f, hid))
	f._fire_apply_store(f._items[hid]["fire"], store_of(f, hid))
	check(f.crew_light_left(fp) == 0.0, "out: no light left")
	check(f.crew_light_fuel(fp, "tt") == 1 and f.crew_light_left(fp) > 0.0, "a household's firewood goes into the hearth and lights it (%.0f s)" % f.crew_light_left(fp))
	f._lights_tick(0.25)
	check(bool(f._items[fp]["struct"].get("lit", false)), "and the Fireplace shows lit")

	# 9. The hearth is not a campfire where that would be wrong (review 1 Jan 2027).
	var hat: Vector3 = f._items[hid]["pos"]
	check(f.crew_fire_near(hat, 5.0) == -1, "the town's camp cook does not take the hearth fire for a campfire")
	var walk = WalkWorld.new()
	walk.items = f
	walk.ground = func(_x, _z): return HOME.y
	walk.cost_print_s = 0.0
	var out_dir: Vector3 = Vector3(hat.x - f._items[fp]["pos"].x, 0.0, hat.z - f._items[fp]["pos"].z).normalized()
	var cook_at: Vector3 = Vector3(hat.x, HOME.y, hat.z) + out_dir * 1.05   # the inn cook's fire_at stands 1.05 m out from the hearth (town.json kitchen)
	check(walk._item_shapes(hid, f._items[hid]).is_empty(), "NPC walking: the hearth fire adds no never-walk ring in front of the fireplace")
	check(not walk.solid(walk.gather(cook_at, 4.0), cook_at.x, cook_at.z, HOME.y, Vector3.INF, true, false), "an NPC can stand at the inn cook's fire spot in front of the fireplace")
	var marks: Array = f.map_marks_near(hat, 5.0)
	check(marks.filter(func(m): return str(m[0]) == "campfire").is_empty(), "the Map shows no campfire at the fireplace")
	var hearth_rows: Array = f._lit_rows().filter(func(r): return (r[0] as Vector3).distance_to(hat) < 0.01)
	check(hearth_rows.size() == 1 and hearth_rows[0].size() > 3 and bool(hearth_rows[0][3]), "its lit row is marked a hearth, so it burns nobody through the Fireplace")
	f._fire_expire(f._items[hid])
	check(float(f._items[hid].get("left", 0.0)) >= 1.0e8, "a lit hearth fire never runs out of world time")
	var hrow: Dictionary = {"state": int(f._items[hid]["fire"]["state"]), "pos": hat, "yaw": 0.0}
	var bench: Dictionary = f._structures["workbench"]
	var gap: float = float(f._structures_cfg.get("gap_m", 2.5))   # structures.json gap_m (1 m now)
	var near: Vector3 = hat + Vector3(gap * 0.6, 0.0, 0.0)
	check(PlacementRules.keeps_off(f._structures_cfg, bench, near, 0.0, hrow) != "", "a campfire keeps a workbench %.1f m off" % gap)
	hrow["hearth"] = true
	check(PlacementRules.keeps_off(f._structures_cfg, bench, near, 0.0, hrow) == "", "the hearth fire keeps nothing off (the Fireplace is the piece in the way)")
	said.clear()
	f._autoload_fire(1, hid, store_of(f, hid), n.call("log"))
	check(store_of(f, hid).count_of(n.call("log")) == 0 and said.has(ItemsScript.HEARTH_REFUSE_SAY), "Load from nearby piles refuses logs at the hearth (%s)" % str(said))
	f._put_out_fire(1, hid)
	store_of(f, hid).add(n.call("firewood"), 3)
	f._fire_apply_store(f._items[hid]["fire"], store_of(f, hid))
	f._lights_tick(0.25)
	check(int(f._items[hid]["fire"]["state"]) == 9 and not bool(f._items[fp]["struct"].get("lit", false)), "put out with firewood in: a laid, cold hearth")
	var arrow: String = f._arrow_ignite(hat)
	check(arrow == "fire" and ItemsScript.fire_is_lit(int(f._items[hid]["fire"]["state"])), "a fire arrow lights the hearth fire, not the Fireplace alone (%s)" % arrow)
	f._lights_tick(0.25)
	check(bool(f._items[fp]["struct"].get("lit", false)), "and the Fireplace follows it")
	f._put_out_fire(1, hid)
	f._fire_apply_store(f._items[hid]["fire"], store_of(f, hid))
	rain = 1.0
	inv.add(n.call("firewood"), 2)
	said.clear()
	f._light(1, inv, hid)
	check(bool(f._items[hid]["fire"]["covered"]) and ItemsScript.fire_is_lit(int(f._items[hid]["fire"]["state"])), "E in heavy rain with no roof: the hearth is covered and lights (%s)" % str(said))

	for _k in 3:
		f._fires(60.0)   # night-skip steps pass the 30 s roof recheck

	check(ItemsScript.fire_is_lit(int(f._items[hid]["fire"]["state"])) and bool(f._items[hid]["fire"]["covered"]), "60 s steps in heavy rain: the roof recheck keeps the hearth covered and it burns on")
	rain = 0.0
	f._peer_pos[1] = hat
	f._in_fire_s.erase(1)
	f._fire_burn_tick(1, {}, 5.0)
	check(not f._in_fire_s.has(1), "a player at the hearth spot is not burned (the Fireplace's box is in the way)")
	f._peer_pos[1] = HOME

	# 7. An older save's lit Fireplace.
	var old: int = f._next_id
	f._items[old] = {"number": n.call("fireplace"), "count": 1, "pos": HOME + Vector3(8.0, 0.0, 0.0), "left": 1.0e9, "struct": {"kind": "fireplace", "yaw": 90.0, "lit": true, "fuel_left": 10000.0, "char": 0.4}}
	f._next_id += 1
	var fuel_s: float = f.light_burn_s(f._structures["fireplace"])
	f._lights_tick(0.25)
	var old_h: int = hearth_of(f, old)
	var want: int = ceili(10000.0 / fuel_s - 0.0001)
	check(old_h >= 0 and store_of(f, old_h).count_of(n.call("firewood")) == want, "its 10000 s of fuel comes back as %d whole firewood (%d)" % [want, store_of(f, old_h).count_of(n.call("firewood")) if old_h >= 0 else -1])
	check(old_h >= 0 and ItemsScript.fire_is_lit(int(f._items[old_h]["fire"]["state"])) and bool(f._items[old]["struct"].get("lit", false)), "and it burns on")
	check(old_h >= 0 and absf(float(f._items[old_h]["fire"].get("char", 0.0)) - 0.4) < 0.001 and not f._items[old]["struct"].has("fuel_left"), "the part-made charcoal goes on in the fire; fuel_left is gone")
	store_of(f, old_h).add(n.call("raw_meat"), 3)
	var kept_wood: int = store_of(f, old_h).count_of(n.call("firewood"))
	var spot: Vector3 = f._hearth_spot(f._items[old])
	f._dirty = true
	f.save()
	f._finish_writer()
	f = make()
	var old2: int = -1

	for id in f._items:
		if f._items[id].has("struct") and str(f._items[id]["struct"].get("kind", "")) == "fireplace" and (f._items[id]["pos"] as Vector3).distance_to(HOME + Vector3(8.0, 0.0, 0.0)) < 0.1:
			old2 = int(id)

	f._lights_tick(0.25)
	var h2: int = hearth_of(f, old2) if old2 >= 0 else -1
	check(h2 >= 0, "after a restart the Fireplace has exactly one hearth fire (%d)" % h2)
	check(h2 >= 0 and (f._items[h2]["pos"] as Vector3).distance_to(spot) < 0.01 and store_of(f, h2).count_of(n.call("firewood")) == kept_wood and store_of(f, h2).count_of(n.call("raw_meat")) == 3, "its store is kept: %d firewood, 3 raw meat" % kept_wood)
	check(h2 >= 0 and ItemsScript.fire_is_lit(int(f._items[h2]["fire"]["state"])) and bool(f._items[old2]["struct"].get("lit", false)), "and it still burns")

	# 8. Taken down.
	f._items.erase(old2)
	f._fires(ItemsScript.HEARTH_CHECK_S + 1.0)
	var lying: int = 0

	for id in f._items:
		if not f._items[id].has("fire") and not f._items[id].has("struct") and int(f._items[id]["number"]) == n.call("raw_meat") and (f._items[id]["pos"] as Vector3).distance_to(spot) < 2.0:
			lying += int(f._items[id]["count"])

	check(not f._items.has(h2) and lying == 3, "the Fireplace taken down: its fire goes and its store lies on the ground (%d raw meat)" % lying)

	print("test_fireplace_hearth: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
