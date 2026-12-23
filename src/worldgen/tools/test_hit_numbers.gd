extends SceneTree

# Floating damage numbers (Dave 2 Nov 2026): a landed hit sends hit_number to the hitter with the damage, a miss sends nothing; the client
# draws the number and the Gameplay toggle (display_settings damage_numbers) is on by default and saved; protocol 86 is wired both ways.
#   godot --headless --path . --script res://src/worldgen/tools/test_hit_numbers.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const SkillWebScript := preload("res://src/shared/skill_web.gd")
const DisplayScript := preload("res://src/client/display_settings.gd")
const HitNumbers := preload("res://src/client/hit_numbers.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const MeleeRules := preload("res://src/shared/melee_rules.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var dir: String = "user://test_hit_numbers"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _t): pass
	var sent: Array = []
	items.send_hit_number = func(peer, at, amount): sent.append([peer, at, amount])
	var lands: Array = [true]
	items.hit_animal = func(_peer, _origin, _aim, _reach, _amount) -> bool: return lands[0]
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "hit-numbers-key-01")
	items.report_position(1, Vector3(10.0, 0.0, 10.0))
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("spear"), 0, 1, Vector3.ZERO)
	var slot: int = items.inventory_of(1).numbers.find(items.table.number_of("spear"))
	var damage: float = float(items.table.entry("spear").get("damage", 0.0))

	# A jab that lands: one number, the spear's damage, in front of the player.
	items.action(1, Net.ACT_STRIKE, slot, 0, 0, Vector3(0.0, 0.0, 1.0))
	check(sent.size() == 1 and int(sent[0][0]) == 1 and int(sent[0][2]) == int(round(damage)), "a landed jab sends the spear's damage to the hitter (%s)" % str(sent))
	check(sent.size() == 1 and (sent[0][1] as Vector3).z > 10.0, "the number is in front of the player")

	# A miss: nothing.
	lands[0] = false
	items._last_strike.clear()
	items.action(1, Net.ACT_STRIKE, slot, 0, 0, Vector3(0.0, 0.0, 1.0))
	check(sent.size() == 1, "a miss sends no number")

	# Anything in hand is a weapon (Dave 19 Nov 2026 play test: an axe did nothing to a pig): a tool or food strikes for its data/items/melee.json row.
	lands[0] = true
	var melee: Dictionary = MeleeRules.load_config()
	var struck: Array = []
	items.hit_animal = func(_peer, _origin, _aim, reach, amount) -> bool:
		struck.append([reach, amount])
		return true

	items._skill_records(1).clear()   # the jabs above trained a little; the melee rows are checked at skill 1 (factor 1.0)

	for id in ["stone_axe", "steel_axe", "berries"]:
		items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of(id), 0, 1, Vector3.ZERO)
		items._last_strike.clear()
		items.action(1, Net.ACT_STRIKE, items.inventory_of(1).numbers.find(items.table.number_of(id)), 0, 0, Vector3(0.0, 0.0, 1.0))
		items._skill_records(1).clear()

	var axe_row: Dictionary = melee["tool"]["tool_axe"]
	check(struck.size() == 3 and is_equal_approx(float(struck[0][1]), float(axe_row["damage"])) and is_equal_approx(float(struck[1][1]), float(axe_row["damage"]) + 3.0 * float(melee["tier_step"])),
			"a Stone axe strikes an animal for its melee damage and a Steel axe three tiers harder (%s)" % str(struck))
	check(struck.size() == 3 and is_equal_approx(float(struck[2][1]), float(melee["other"]["damage"])) and float(struck[2][0]) < float(struck[0][0]), "berries in hand strike weakly and at a shorter reach (%s)" % str(struck))
	check(float(MeleeRules.blow(items.table.entry("spear"), melee)["reach_m"]) == 3.0 and float(MeleeRules.blow(items.table.entry("spear"), melee)["damage"]) == 0.0, "a spear keeps its own damage and 3 m reach")
	# The server's hook answers where the blow struck: the number floats just above that point, not in front of the eye (Dave 19 Nov 2026).
	sent.clear()
	items.hit_animal = func(_peer, _origin, _aim, _reach, _amount) -> Dictionary: return {"at": Vector3(10.0, 0.6, 12.0)}
	items._last_strike.clear()
	items.action(1, Net.ACT_STRIKE, slot, 0, 0, Vector3(0.0, 0.0, 1.0))
	check(sent.size() == 1 and (sent[0][1] as Vector3).is_equal_approx(Vector3(10.0, 0.9, 12.0)), "the number floats where the blow struck the animal (%s)" % str(sent))
	items.hit_animal = func(_peer, _origin, _aim, _reach, _amount) -> Dictionary: return {}
	items._last_strike.clear()
	items.action(1, Net.ACT_STRIKE, slot, 0, 0, Vector3(0.0, 0.0, 1.0))
	check(sent.size() == 1, "an empty answer is a miss: no number")

	# Bare hands punch (Dave 23 Nov 2026): slot -1 (nothing in hand) or an empty slot strikes for melee.json bare_hand times the Hand to hand
	# skill factor, at its short reach, and a punch that lands trains Hand to hand.
	var punched: Array = []
	items.hit_animal = func(_peer, _origin, _aim, reach, amount) -> Dictionary:
		punched.append([reach, amount])
		return {"at": Vector3(10.0, 1.0, 11.0)}
	for strength in [0, 100, 50]:   # at skill 1 a blow is exactly as before whatever the attributes
		items.set_attribute(1, "strength", strength)
		check(is_equal_approx(items.skill_effect_mult(1, "punch"), 1.0) and is_equal_approx(items.skill_effect_mult(1, "strike_sword"), 1.0), "at skill 1 the blow multiplier is 1.0 with strength %d" % strength)

	var skill_before: float = items.working_level(1, "hand_to_hand")
	items._last_strike.clear()
	items._last_practice.clear()
	items.action(1, Net.ACT_STRIKE, -1, 0, 0, Vector3(0.0, 0.0, 1.0))
	var bare: Dictionary = melee["bare_hand"]
	var want: float = float(bare["damage"]) * items.skill_effect_mult(1, "punch")
	check(punched.size() == 1 and is_equal_approx(float(punched[0][0]), float(bare["reach_m"])) and absf(float(punched[0][1]) - want) < 0.5 and float(punched[0][1]) > 0.0,
			"an empty hand punches for bare_hand times the skill (%s, want about %.2f)" % [str(punched), want])
	# Everyone starts at 1 in every skill and gains by doing (Dave 23 Nov 2026); no skill but magic is locked (Dave 1 Dec 2026, R-SKILLS-OPEN),
	# so a new player's first punch trains Hand to hand itself.
	var records: Dictionary = items._skill_records(1)
	check(float(records.get("hand_to_hand", {}).get("p", 0.0)) > 0.0, "a new player's punch trains Hand to hand itself (%s)" % str(records.keys()))
	check(items.working_level(1, "hand_to_hand") >= skill_before, "and never lowers Hand to hand")
	punched.clear()
	items._last_strike.clear()
	items._last_practice.clear()
	items.action(1, Net.ACT_STRIKE, slot, 0, 0, Vector3(0.0, 0.0, 1.0))
	check(float(records.get("spear", {}).get("p", 0.0)) > 0.0, "a spear blow that lands trains Spear")
	check(ItemsScript._blow_action("steel_rapier", items.table.entry("steel_rapier")) == "strike_rapier" and ItemsScript._blow_action("iron_sword", items.table.entry("iron_sword")) == "strike_sword"
		and ItemsScript._blow_action("stone_axe", items.table.entry("stone_axe")) == "strike_fighting" and ItemsScript._blow_action("stone_knife", items.table.entry("stone_knife")) == "strike_knife", "each weapon trains its skill")
	# A landed rapier blow also trains the Strike move (TODO item 5), open from 1 like every non-magic skill (R-SKILLS-OPEN).
	items._last_practice.clear()
	check(str(ItemsScript.TECHNIQUE_OF.get("strike_rapier", "")) == "rapier_strike_move" and items.practice(1, "rapier_strike_move") > 0.0 and records.has("strike"), "a rapier blow trains the Strike move (%s)" % str(records.keys()))
	records.erase("hand_to_hand")
	records.erase("spear")
	records.erase("fighting")
	records["athletics"] = {"p": 0.0}
	items.action(1, Net.ACT_STRIKE, -1, 0, 0, Vector3(0.0, 0.0, 1.0))
	check(punched.size() == 1, "punches keep bare_hand's pace (recover_ms)")

	# Sweep, block and parry (R-COMBAT-SWORD, 13 Dec 2026): the side swings of a sword's chain sweep the front arc, each animal once, paced by the
	# sword's recover_ms; right click with a sword and no shield blocks a blow from the front, and a block raised just in time may parry it whole.
	# With a rapier they train Sweep, Parry and Rapier master moves.
	var rapier: int = items.table.number_of("steel_rapier")
	items.action(1, Net.ACT_ADMIN_GIVE, rapier, 0, 1, Vector3.ZERO)
	var rapier_slot: int = items.inventory_of(1).numbers.find(rapier)
	var swept: Array = []
	items.sweep_hit = func(_peer, _origin, ways, reach, amount) -> Array:
		swept.append([(ways as Array).size(), reach, amount])
		return [Vector3(10.0, 1.0, 12.0), Vector3(11.0, 1.0, 12.0)]
	sent.clear()
	items._last_strike.clear()
	items._last_practice.clear()
	items.action(1, Net.ACT_SWEEP, rapier_slot, 0, 0, Vector3(0.0, 0.0, 1.0))
	check(swept.size() == 1 and int(swept[0][0]) == ItemsScript.SWEEP_RAYS and sent.size() == 2, "a rapier sweep goes out in its rays and numbers each animal struck (%s, %s)" % [str(swept), str(sent)])
	check(records.has("sweep") and records.has("rapier_master"), "a rapier sweep trains Sweep and Rapier master moves (%s)" % str(records.keys()))
	items.action(1, Net.ACT_SWEEP, rapier_slot, 0, 0, Vector3(0.0, 0.0, 1.0))
	check(swept.size() == 1, "a second sweep inside the recover does nothing")
	items._last_strike[1] = Time.get_ticks_msec() - int(items.table.entry("steel_rapier").get("recover_ms", 600)) - 1
	items.action(1, Net.ACT_SWEEP, rapier_slot, 0, 0, Vector3(0.0, 0.0, 1.0))
	check(swept.size() == 2, "the next swing of the chain sweeps once the rapier's recover_ms has passed")
	swept.resize(1)
	items._last_strike.clear()
	items.action(1, Net.ACT_SWEEP, slot, 0, 0, Vector3(0.0, 0.0, 1.0))
	check(swept.size() == 1, "a spear does not sweep")
	items.yaw_of = func(_p): return PI   # facing +Z
	items.report_held(1, rapier, 0, ItemsScript.HAND_SHIELD_UP)
	items._last_practice.clear()
	items.parry_roll = func() -> float: return 0.0   # the chance always met
	check(items._parry_share(1, Vector3(10.0, 0.0, 12.0)) == 1.0 and records.has("parry"), "a block just raised parries a blow from the front whole and trains Parry (%s)" % str(records.keys()))
	var heard: Array = []
	items.parried = func(peer, from): heard.append([peer, from])
	var health: float = float(items.vitals_of(1).get("health", 0.0))
	var parried_said: String = items.hurt_player(1, 10.0, false, "wolves", 25.0, "", 0.0, Vector3(10.0, 0.0, 12.0))
	check(float(items.vitals_of(1).get("health", 0.0)) == health and heard.size() == 1, "a parried blow does no harm and the player hears the parry (%.1f -> %.1f, %s)" % [health, float(items.vitals_of(1).get("health", 0.0)), str(heard)])
	check(parried_said == "parried", "a parried blow reports \"parried\", not \"hurt\": a wolf pack counts no meat bite from it (animals audit 4) (%s)" % parried_said)
	items.parry_roll = func() -> float: return 0.99   # the chance missed: a plain block
	var front: float = items._parry_share(1, Vector3(10.0, 0.0, 12.0))
	check(front >= ItemsScript.PARRY_SHARE - 0.001 and front <= ItemsScript.PARRY_MAX, "a block whose parry roll fails still blocks its share (%.2f)" % front)
	items.parry_roll = func() -> float: return 0.0
	items._block_since[1] = Time.get_ticks_msec() - ItemsScript.PARRY_WINDOW_MS - 50
	front = items._parry_share(1, Vector3(10.0, 0.0, 12.0))
	check(front < 1.0 and front >= ItemsScript.PARRY_SHARE - 0.001, "a block held since before the window blocks, never parries (%.2f)" % front)
	items.report_held(1, rapier, 0, 0)
	items.report_held(1, rapier, 0, ItemsScript.HAND_SHIELD_UP)   # raised again inside PARRY_REARM_MS of the last window: no new window
	check(items._parry_share(1, Vector3(10.0, 0.0, 12.0)) < 1.0, "tapping the block cannot reopen the parry window inside PARRY_REARM_MS")
	check(items._parry_share(1, Vector3(10.0, 0.0, 8.0)) == 0.0, "a blow from behind is not parried")
	items.report_held(1, rapier, 0, 0)
	check(items._parry_share(1, Vector3(10.0, 0.0, 12.0)) == 0.0, "no block or parry without the block raised")
	items.report_held(1, 0, 0, 0)

	# Archery and Cooking (R-SKILLS, Dave 5 Dec 2026): both open at 1 and trained by their own actions; Cooking quickens a dish at a heat station.
	items._last_practice.clear()
	check(items.practice(1, "shoot") > 0.0 and records.has("archery") and items.practice(1, "cook") > 0.0 and records.has("cooking"), "an arrow's hit trains Archery and a cook trains Cooking, from 1")
	var dish: Dictionary = {"craft_s": 10.0, "station": "campfire_pot", "gives": [items.table.number_of("roast_forage"), 1]}
	var plank: Dictionary = {"craft_s": 10.0, "station": "workbench", "gives": [items.table.number_of("rough_plank"), 1]}
	check(items._is_dish(dish) and not items._is_dish(plank), "food made at a heat station is a dish; a plank at the workbench is not")
	var cooking_index: int = (items._skills_cfg["skills"] as Dictionary).keys().find("cooking")
	items.admin_set_skill(1, cooking_index, 1)
	var dish_s1: float = items._need_now(1, dish, 0)
	var plank_s1: float = items._need_now(1, plank, 0)
	items.admin_set_skill(1, cooking_index, 24)
	check(items.skill_effect_mult(1, "cook") > 1.0 and items._need_now(1, dish, 0) < dish_s1 and is_equal_approx(items._need_now(1, plank, 0), plank_s1),
		"Cooking 24 makes a dish quicker (%.2f s against %.2f s at 1) and leaves other crafts alone" % [items._need_now(1, dish, 0), dish_s1])
	var empty_slot: int = items.inventory_of(1).numbers.find(0)
	items._last_strike.clear()
	items.action(1, Net.ACT_STRIKE, empty_slot, 0, 0, Vector3(0.0, 0.0, 1.0))
	check(empty_slot >= 0 and punched.size() == 2, "an empty slot in hand punches too")
	sent.clear()
	sent.clear()
	items.hit_animal = func(_peer, _origin, _aim, _reach, _amount) -> bool: return lands[0]

	# A blow is judged from where the striker is now (robots 23 Nov 2026, 120 ms and 3% loss: a player who walked up to a bandit and jabbed at
	# once was judged from their last report, a metre back, and missed 5 of 5): the last report carried on its velocity for the time since it
	# came (at most STRIKE_LEAD_S and STRIKE_LEAD_M), never through a wall.
	var origins: Array = []
	items.hit_animal = func(_peer, origin, _aim, _reach, _amount) -> bool:
		origins.append(origin)
		return true
	var walking: Array = [[Vector3(0.0, 0.0, 4.0), 200, 10.8, "walking up at 4 m/s, the report 0.2 s old: from 0.8 m on"],
		[Vector3(0.0, 0.0, 4.0), 5000, 10.0 + 4.0 * ItemsScript.STRIKE_LEAD_S, "a stale report is carried on STRIKE_LEAD_S at most"],
		[Vector3(0.0, 0.0, 20.0), 1000, 10.0 + ItemsScript.STRIKE_LEAD_M, "and STRIKE_LEAD_M at most"],
		[Vector3.ZERO, 200, 10.0, "standing: from where they stand"],
		[Vector3(0.0, 9.0, 0.0), 200, 10.0, "only on the ground (a fall is not a reach)"]]

	for row in walking:
		items.report_position(1, Vector3(10.0, 0.0, 10.0), row[0])
		items._peer_move[1][1] = Time.get_ticks_msec() - int(row[1])
		items._last_strike.clear()
		origins.clear()
		items.action(1, Net.ACT_STRIKE, slot, 0, 0, Vector3(0.0, 0.0, 1.0))
		check(origins.size() == 1 and absf(float(origins[0].z) - float(row[2])) < 0.15 and is_equal_approx(float(origins[0].y), 1.4) and is_equal_approx(float(origins[0].x), 10.0), "%s (origin %s)" % [row[3], str(origins)])

	items.report_position(1, Vector3(10.0, 0.0, 10.0))
	check(items._peer_move[1][0] == Vector3.ZERO, "a report without a velocity (the tests', a bot's) carries nothing on")
	items.ground_height = func(_x, _z): return 0.0
	var wall: int = items.dev_place("log_wall@10.0,10.5,0")   # across the way, 0.5 m ahead
	items.report_position(1, Vector3(10.0, 0.0, 10.0), Vector3(0.0, 0.0, 4.0))
	items._peer_move[1][1] = Time.get_ticks_msec() - 200
	items._last_strike.clear()
	origins.clear()
	items.action(1, Net.ACT_STRIKE, slot, 0, 0, Vector3(0.0, 0.0, 1.0))
	check(wall != 0 and origins.size() == 1 and is_equal_approx(float(origins[0].z), 10.0), "never carried on through a wall: from the report itself (%s)" % str(origins))
	var client_src: String = FileAccess.get_file_as_string("res://src/client/held_item.gd")
	check(client_src.count("report_now.call()") == 3 and FileAccess.get_file_as_string("res://scenes/terrain_client/terrain_client.gd").contains("held.report_now = send_position_now"), "the client sends a fresh report just before each blow (the strike, the jab and the sweep)")
	check(FileAccess.get_file_as_string("res://scenes/terrain_server/terrain_server.gd").contains("items.report_position(peer_id, position, velocity)"), "the server keeps the reported velocity")

	# A tree or a boulder shows its share of 100 a blow; tiny shares still show 1.
	sent.clear()
	items.hit_number(1, Vector3.ZERO, ItemsScript.HIT_POINTS / 40.0)
	items.hit_number(1, Vector3.ZERO, ItemsScript.HIT_POINTS / 400.0)
	items.hit_number(1, Vector3.ZERO, 0.0)
	check(sent.size() == 2 and int(sent[0][2]) == 3 and int(sent[1][2]) == 1, "shares round, never below 1, and zero sends nothing (%s)" % str(sent))

	# The client draws it.
	var holder: Node3D = Node3D.new()
	root.add_child(holder)
	var label: Label3D = HitNumbers.spawn(holder, Vector3(1.0, 2.0, 3.0), 8)
	check(label.get_parent() == holder and label.text == "8" and label.position.y == 2.0, "the client shows the number where the hit landed")
	check(HitNumbers.text_for(0) == "1", "never shows 0")

	# The Gameplay toggle: on by default, saved, reset turns it back on.
	var settings = DisplayScript.new()
	check(settings.damage_numbers, "damage numbers are on by default")
	settings.path = "user://test_hit_numbers_display.cfg"
	settings.damage_numbers = false
	settings.save()
	var back = DisplayScript.new()
	back.path = settings.path
	back.load_saved()
	check(not back.damage_numbers, "turning them off is saved")
	back.reset()
	check(back.damage_numbers, "reset turns them back on")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(settings.path))

	# Wire: the message, the server send, the client receive and the menu switch.
	var net_text: String = FileAccess.get_file_as_string("res://src/stream/terrain_net.gd")
	check(net_text.contains("func hit_number(at: Vector3, amount: int)") and net_text.contains("signal hit_number_received(at: Vector3, amount: int)"), "terrain_net declares hit_number")
	check(FileAccess.get_file_as_string("res://scenes/terrain_server/terrain_server.gd").contains("net.hit_number.rpc_id(peer, at, amount)"), "the server sends it")
	check(FileAccess.get_file_as_string("res://scenes/terrain_client/terrain_client.gd").contains("net.hit_number_received.connect"), "the client receives it")
	var client_text: String = FileAccess.get_file_as_string("res://scenes/terrain_client/terrain_client.gd")
	check(client_text.contains("net.animal_hit_point_received.connect") and client_text.contains("animal_view.flinch(id)") and client_text.contains("sound.spear.hit(\"flesh\", at, 1.0)"), "a landed blow on an animal thuds and the body flinches")
	var server_text: String = FileAccess.get_file_as_string("res://scenes/terrain_server/terrain_server.gd")
	check(server_text.contains("return {\"at\": point}"), "the server's hook answers where it struck")
	check(FileAccess.get_file_as_string("res://src/client/game_menu.gd").contains("\"Damage numbers\""), "Gameplay has the Damage numbers switch")

	items._finish_writer()
	holder.free()
	print("test_hit_numbers: ", "FAIL (%d)" % failures if failures > 0 else "ok")
	quit(1 if failures > 0 else 0)
