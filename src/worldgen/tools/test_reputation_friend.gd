extends SceneTree

# The town on a good player's side (R-SOCIAL-REPUTATION, TODO.md G7 slice 4; plan fun-stuff/G7_SLICE4_PLAN.md), on the real ServerItems,
# ServerNpcs and StaticProvider: Friend and Trusted greetings; a Friend's gift once a game day, paid from the town funds (none: kind
# words); guards come from defend_m for a Friend of the town who is attacked and fight the real foe; Trusted is said to the players near.
#   godot --headless --path . --script res://src/worldgen/tools/test_reputation_friend.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")
const StaticProvider := preload("res://src/stream/static_provider.gd")
const TownStanding := preload("res://src/stream/town_standing.gd")

var failures: int = 0
var game_s: float = 100.0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var dir: String = "user://test_reputation_friend"
	DirAccess.make_dir_recursive_absolute(dir)

	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + f)

	var items = ItemsScript.new()
	var heard: Array = []
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_reputation = func(_p, _i, _n, _pts): pass
	items.send_notice = func(p, text): heard.append([p, text])
	items.game_seconds = func(): return game_s
	items.rep_town = func(id): return "town_1" if id in ["tom", "ann"] else ""
	items.npc_name = func(id): return id
	items.maker_name = func(p): return "Mara" if p == 1 else "Ann"
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "friend1234")
	items.peer_connected_hello(2, "friend5678")
	items._rep_cfg["w_max"] = 1.0

	# Greetings: a Friend and a Trusted player get the warm default pool, a Stranger the plain one.
	var provider = StaticProvider.new()
	provider.role_pools = {"default": {"greeting": ["Hello there."], "greeting_friend": ["Good to see you again, friend."], "greeting_trusted": ["My trusted friend."]}}
	check(provider.bark("tom", "greeting", {"rank": "Friend"}) == "Good to see you again, friend.", "a Friend gets a warm greeting")
	check(provider.bark("tom", "greeting", {"rank": "Trusted"}) == "My trusted friend.", "a Trusted player gets the Trusted greeting")
	check(provider.bark("tom", "greeting", {"rank": "Stranger"}) == "Hello there.", "a Stranger gets the plain one")

	# The gift: Friend view only, once a game day, from the town funds.
	var town: Dictionary = {"id": "town_1", "name": "Elmford", "funds_copper": 10}
	check(not TownStanding.gift_ready(items, 1, "tom", town, 1), "a Stranger gets no gift")
	items.set_rep_own(1, "tom", 6)
	check(TownStanding.gift_ready(items, 1, "tom", town, 1), "a Friend has a gift ready")
	check(not TownStanding.gift_ready(items, 1, "wren", town, 1), "an NPC with no town gives none")
	items.set_rep_own(1, "town:town_1", 10)
	check(items.rank_reached(items.rep_points(1, "ann"), "Friend") and not TownStanding.gift_ready(items, 1, "ann", town, 1), "town standing alone makes a Friend view, but no deed with her: no gift")
	items.set_rep_own(1, "town:town_1", 0)
	var bread: int = items.count_fill_for(1, "trail_bread")
	check(TownStanding.gift(items, 1, "tom", town, 1) == TownStanding.GIFT_SAY, "the Friend gives")
	check(items.count_fill_for(1, "trail_bread") == bread + 1 and int(town["funds_copper"]) == 7, "one bread, paid 3 copper from the funds (%d)" % int(town["funds_copper"]))
	check(not TownStanding.gift_ready(items, 1, "tom", town, 1) and TownStanding.gift(items, 1, "tom", town, 1) == TownStanding.GIVEN_SAY, "once a game day")
	check(TownStanding.gift_ready(items, 1, "tom", town, 2), "ready again the next day")
	town["funds_copper"] = 20
	check(TownStanding.gift(items, 1, "tom", town, 2, 18) == TownStanding.NO_GIFT_SAY and int(town["funds_copper"]) == 20, "the funds keep a day of wages: kind words only")
	town["funds_copper"] = 2
	check(TownStanding.gift(items, 1, "tom", town, 3) == TownStanding.NO_GIFT_SAY and items.count_fill_for(1, "trail_bread") == bread + 1, "empty funds: kind words, no bread")
	check(int(town["funds_copper"]) == 2, "and nothing taken from the funds")

	var talk = StaticProvider.new()
	check(talk.test({"friend_gift_ready": true}, {"friend_gift_ready": func() -> bool: return true}), "ready: the choice shows")
	check(not talk.test({"friend_gift_ready": true}, {}), "no hook: hidden")
	check(not talk.test({"friend_gift_ready": true, "amends_owed": false}, {"friend_gift_ready": func() -> bool: return true, "amends_owed": func() -> bool: return true}),
		"Tom: a Friend who owes amends gets no gift choice (it never shows beside the amends choice, so his first page stays at 9)")

	# Guards: only for a Friend of the town, and they fight the real foe.
	check(not TownStanding.defends(items, 1, town), "town standing below Friend: no call")
	items.set_rep_own(1, "town:town_1", 5)
	check(TownStanding.defends(items, 1, town), "a Friend of the town calls the guards")
	check(not TownStanding.defends(items, 1, {}), "outside every town: no call")
	var npcs = NpcsScript.new()
	npcs.cfg = {"camp_defence": {"raid_m": 25.0, "alarm_m": 80.0, "look_s": 0.5, "stand_m": 1.6, "reach_m": 3.0, "hp": 100.0, "damage": 15.0, "hostile": ["wolf"]}}
	var wolf: Dictionary = {"id": 7, "sp": "wolf", "pos": Vector3.ZERO}
	npcs.threats = func(at: Vector3, reach: float) -> Array: return [wolf] if Vector2(at.x, at.z).distance_to(Vector2.ZERO) <= reach else []
	var struck: Array = []
	npcs.strike = func(id, amount): struck.append([id, amount])
	var guard: Dictionary = {"id": "bram", "role": "guard", "pos": Vector3(50.0, 0.0, 0.0), "heading": 0.0, "state": 0}
	npcs.npcs = {"bram": guard}
	npcs.warn(Vector3.ZERO, 30.0)
	check(not npcs._guard_fight(guard, 0.25), "a plain warning does not reach a guard 50 m off")
	npcs.warn(Vector3.ZERO, 15.0, 60.0)
	guard["look_t"] = 0.0

	for i in 200:
		npcs._guard_fight(guard, 0.25)

	check(Vector2(guard["pos"].x, guard["pos"].z).length() < 3.5, "the guard came from 50 m to the attack (%s)" % str(guard["pos"]))
	check(not struck.is_empty() and int(struck[0][0]) == 7, "and struck the wolf (%s)" % str(struck))

	# hurt_player calls the hook for a blow with a known origin, never for bees.
	var attacks: Array = []
	items.player_attacked = func(p, from): attacks.append([p, from])
	items.hurt_player(1, 1.0, false, "wolf", 25.0, "", 0.0, Vector3(3.0, 0.0, 0.0))
	items.hurt_player(1, 1.0, false, "bees", 25.0, "", 0.0, Vector3(3.0, 0.0, 0.0))
	items.hurt_player(1, 1.0, false, "fall")
	check(attacks.size() == 1 and attacks[0][1] == Vector3(3.0, 0.0, 0.0), "a wolf's bite calls the hook; bees and a fall do not (%s)" % str(attacks))

	# Trusted: said to every player near, the player too.
	items._peer_pos[1] = Vector3.ZERO
	items._peer_pos[2] = Vector3(10.0, 0.0, 0.0)
	heard.clear()
	TownStanding.trusted_say(items, 1, "Friend", "Elmford")
	check(heard.is_empty(), "a Friend rank is not said aloud")
	TownStanding.trusted_say(items, 1, "Trusted", "Elmford")
	check(heard.size() == 2 and str(heard[1][1]) == "Mara is now Trusted in Elmford.", "both players hear it (%s)" % str(heard))
	var ranks: Array = []
	items.town_rank_changed = func(p, t, r): ranks.append([p, t, r])
	items.add_rep(1, "tom", 5)
	check(ranks.size() == 1 and str(ranks[0][2]) == "Trusted", "a deed that lifts the town to Trusted calls the hook (%s)" % str(ranks))
	ranks.clear()
	items.set_rep_own(1, "town:town_1", 4)
	ranks.clear()
	items.add_rep(1, "town:town_1", 6)
	check(ranks.size() == 1 and str(ranks[0][1]) == "town_1" and str(ranks[0][2]) == "Trusted", "a job board deed on the town itself calls it too (%s)" % str(ranks))

	print("test_reputation_friend: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)
